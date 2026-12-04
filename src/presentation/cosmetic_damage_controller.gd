class_name CosmeticDamageController
extends Node3D

const Reducer := preload("res://src/presentation/cosmetic_damage_state.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const SparkPool := preload("res://src/presentation/sliding_spark_pool.gd")
const SurfaceSampler := preload("res://src/presentation/jolt_cosmetic_surface_sampler.gd")
const DEFAULT_MANIFEST_PATH := "res://assets/cars/cosmetic_prep/manifest.json"
const DEFAULT_ASSET_ROOT := "res://assets/cars/cosmetic_prep"
const MAX_DEBRIS := 24
const DEBRIS_LIFETIME_SECONDS := 6.0
const DEBRIS_FADE_SECONDS := 1.0
const DEBRIS_OFFSCREEN_FADE_SECONDS := 1.0
const MAX_CAMERA_VIEWS := 4
const DEBRIS_GRAVITY_M_S2 := 9.81
## Presentational sliding sparks share one global pool on this single shared
## controller; see `SlidingSparkPool`. These caps are additive to MAX_DEBRIS
## and create no per-camera copies, collision bodies, simulation mutations or
## race RNG. Flat mode uses the visual-only flat-ground approximation. Terrain
## mode passes the accepted support normal and full tangent slide velocity to
## the spark pool without changing debris physics or collision queries.
const MAX_SPARKS_GLOBAL := SparkPool.MAX_SPARKS_GLOBAL
const MAX_SLIDING_SOURCES := SparkPool.MAX_SLIDING_SOURCES
const SLIDE_MIN_SPEED_M_S := SparkPool.SLIDE_MIN_SPEED_M_S
const SPARK_GROUND_EPSILON_M := 0.02
const SPARK_END_MARGIN_SECONDS := 0.05
const BODY_SURFACES: Array[String] = ["body", "glass", "tire", "trim"]
const PART_SURFACES: Array[String] = ["body"]
const SLOT_BY_NAME := {
	"front_bumper": Reducer.PartSlot.FRONT_BUMPER,
	"rear_bumper": Reducer.PartSlot.REAR_BUMPER,
	"rear_wing": Reducer.PartSlot.WING,
}
const REGIONS_BY_SLOT := {
	Reducer.PartSlot.FRONT_BUMPER: [
		Impact.ContactRegion.FRONT,
		Impact.ContactRegion.LEFT,
		Impact.ContactRegion.RIGHT,
	],
	Reducer.PartSlot.REAR_BUMPER: [
		Impact.ContactRegion.REAR,
		Impact.ContactRegion.LEFT,
		Impact.ContactRegion.RIGHT,
	],
	Reducer.PartSlot.WING: [Impact.ContactRegion.REAR],
}
const SPIN_BY_SLOT := {
	Reducer.PartSlot.FRONT_BUMPER: Vector3(1.3, -1.7, 0.9),
	Reducer.PartSlot.REAR_BUMPER: Vector3(-1.1, 1.9, -0.7),
	Reducer.PartSlot.WING: Vector3(1.7, 1.2, -1.4),
}

class DebrisRecord:
	var car_id := ""
	var slot: int = Reducer.PartSlot.FRONT_BUMPER
	var node: MeshInstance3D
	var velocity := Vector3.ZERO
	var angular_velocity := Vector3.ZERO
	var age_seconds := 0.0
	var rest_height_m := 0.0
	var materials: Array[StandardMaterial3D] = []
	var serial := 0
	var visible_in_any_view := true
	var visibility_input := "missing"
	var offscreen_seconds := 0.0
	## Set by advance_visuals once the piece rests on the flat visual ground.
	var grounded := false
	var support_normal := Vector3.UP
	var support_collider_id := 0
	var support_state := "uninitialized"
	var support_reason := ""
	var last_ground_position := Vector3.ZERO
	var has_ground_sample := false

class PartBinding:
	var slot: int = Reducer.PartSlot.FRONT_BUMPER
	var source_path := ""
	var attachment := Transform3D.IDENTITY
	var loose_offset := Vector3.ZERO
	var attached: MeshInstance3D
	var debris: DebrisRecord = null
	var detachment_handled := false

class CarBinding:
	var car_id := ""
	var asset_id := ""
	var intact_visual: MeshInstance3D
	var intact_source_path := ""
	var intact_was_visible := true
	var assembly: Node3D
	var body: MeshInstance3D
	var body_source_path := ""
	var parts: Dictionary = {}

var _reducer := Reducer.new()
var _cars: Dictionary = {}
var _debris: Array[DebrisRecord] = []
var _debris_root: Node3D
var _ground_y_m := 0.0
var _last_error := ""
var _debris_serial := 0
var _visibility_frame_current := false
var _visibility_camera_count := 0
var _visibility_error := ""
var _visibility_resample_required := false
## Single shared presentational spark pool; never per camera.
var _spark_pool: SlidingSparkPool
var _reduced_sparks := false
## Presentational pause for this controller only; never touches simulation.
var _paused := false
## Null preserves the historical render-frame flat approximation exactly.
var _terrain_sampler: SurfaceSampler = null
var _terrain_query_count := 0
var _terrain_no_hit_count := 0
var _terrain_refusal_count := 0


func _ready() -> void:
	_ensure_debris_root()
	_ensure_spark_pool()


func _exit_tree() -> void:
	if is_instance_valid(_spark_pool):
		_spark_pool.clear()
	_spark_pool = null


func _process(delta: float) -> void:
	sync_to_car_transforms()
	if _paused:
		return
	advance_visuals(delta)


func configure_car(
	car_id: String,
	intact_visual: MeshInstance3D,
	asset_id: String,
	lod_index: int = 0,
	manifest_path: String = DEFAULT_MANIFEST_PATH,
	asset_root: String = DEFAULT_ASSET_ROOT,
) -> Dictionary:
	_last_error = ""
	if not is_inside_tree() or intact_visual == null or not intact_visual.is_inside_tree():
		return _failure("invalid_car_visual", "controller and intact visual must be inside the tree")
	if car_id.is_empty():
		return _failure("empty_car_id", "car id is required")
	if _cars.has(car_id):
		return _failure("duplicate_car_id", "car is already configured: " + car_id)
	if asset_id.is_empty():
		return _failure("empty_asset_id", "asset id is required")
	if lod_index < 0 or lod_index > 2:
		return _failure("invalid_lod", "lod index must be 0, 1 or 2")
	if intact_visual.mesh == null or not intact_visual.mesh is ArrayMesh:
		return _failure("invalid_intact_mesh", "intact visual must use an ArrayMesh")
	if intact_visual.material_override != null:
		return _failure("intact_material_override", "whole-car material override prevents part paint matching")
	var surface_error := _validate_surfaces(intact_visual.mesh, BODY_SURFACES)
	if not surface_error.is_empty():
		return _failure("invalid_intact_surfaces", surface_error)
	var paint_material := _body_material(intact_visual.mesh)
	if paint_material == null:
		return _failure("missing_intact_body_material", "intact body surface has no material")
	var car_root := intact_visual.get_parent() as Node3D
	if car_root == null:
		return _failure("missing_car_root", "intact visual must have a Node3D parent")

	var prepared := _prepare_assets(asset_id, lod_index, manifest_path, asset_root, paint_material)
	if not bool(prepared.get("ok", false)):
		return prepared

	var binding := CarBinding.new()
	binding.car_id = car_id
	binding.asset_id = asset_id
	binding.intact_visual = intact_visual
	binding.intact_source_path = str(intact_visual.get_meta(&"mesh_path", intact_visual.mesh.resource_path))
	binding.intact_was_visible = intact_visual.visible
	binding.body_source_path = str(prepared["body_path"])
	binding.assembly = Node3D.new()
	binding.assembly.name = "CosmeticAssembly_" + car_id
	binding.assembly.transform = intact_visual.transform
	binding.assembly.visible = false
	binding.assembly.set_meta(&"asset_id", asset_id)
	binding.assembly.set_meta(&"release_inclusion", false)
	car_root.add_child(binding.assembly)

	binding.body = MeshInstance3D.new()
	binding.body.name = "Body_" + car_id
	binding.body.mesh = prepared["body_mesh"] as ArrayMesh
	binding.body.set_meta(&"source_path", binding.body_source_path)
	binding.assembly.add_child(binding.body)

	for part_data in prepared["parts"] as Array:
		var part := PartBinding.new()
		part.slot = int(part_data["slot"])
		part.source_path = str(part_data["source_path"])
		part.attachment = part_data["attachment"] as Transform3D
		part.loose_offset = part_data["loose_offset"] as Vector3
		part.attached = MeshInstance3D.new()
		part.attached.name = _part_node_name(car_id, part.slot)
		part.attached.mesh = part_data["mesh"] as ArrayMesh
		part.attached.transform = part.attachment
		part.attached.set_meta(&"slot", Reducer.PART_SLOT_NAMES[part.slot])
		part.attached.set_meta(&"source_path", part.source_path)
		binding.assembly.add_child(part.attached)
		binding.parts[part.slot] = part

	if not _reducer.configure_car(car_id, bool(prepared["has_wing"]), prepared["regions"]):
		binding.assembly.queue_free()
		return _failure("reducer_configuration_failed", _reducer.configuration_error())
	_cars[car_id] = binding
	return {
		"ok": true,
		"code": "configured",
		"car_id": car_id,
		"asset_id": asset_id,
		"has_wing": bool(prepared["has_wing"]),
		"part_count": binding.parts.size(),
	}


func consume_committed_event(event: Impact) -> Dictionary:
	if event == null:
		return _failure("null_event", "impact event is required")
	var outcome := _reducer.consume(event)
	if outcome.is_accepted():
		var binding := _cars.get(event.primary_car_id) as CarBinding
		if binding != null:
			_sync_binding(binding, event)
	return {
		"ok": not outcome.is_refused(),
		"outcome": outcome.to_dictionary(),
		"snapshot": snapshot(),
	}


func reset_car(car_id: String) -> bool:
	if not _cars.has(car_id) or not _reducer.reset_car(car_id):
		return false
	var binding := _cars[car_id] as CarBinding
	_restore_binding(binding)
	return true


func reset_all() -> void:
	_reducer.reset()
	for car_id in _cars:
		_restore_binding(_cars[car_id] as CarBinding)


func clear_debris() -> void:
	_clear_all_debris()
	_visibility_frame_current = false
	_visibility_camera_count = 0
	_visibility_error = ""
	_visibility_resample_required = false
	for car_id in _cars:
		var binding := _cars[car_id] as CarBinding
		for slot in binding.parts:
			var part := binding.parts[slot] as PartBinding
			part.debris = null
	# Hard visual reset/teardown also clears any presentational sparks; sliding
	# sources are gone, so no sparks may survive or spawn from removed pieces.
	if is_instance_valid(_spark_pool):
		_spark_pool.clear()


func teardown() -> void:
	clear_debris()
	for car_id in _cars:
		var binding := _cars[car_id] as CarBinding
		_restore_binding(binding)
		if is_instance_valid(binding.assembly):
			var assembly_parent := binding.assembly.get_parent()
			if assembly_parent != null:
				assembly_parent.remove_child(binding.assembly)
			binding.assembly.queue_free()
	_cars.clear()
	if is_instance_valid(_debris_root):
		var debris_parent := _debris_root.get_parent()
		if debris_parent != null:
			debris_parent.remove_child(_debris_root)
		_debris_root.queue_free()
	_debris_root = null
	if is_instance_valid(_spark_pool):
		# Retain and reuse the single pool node; clearing avoids orphan nodes and
		# repeated teardown/reconfigure cannot create a second pool.
		_spark_pool.clear()
	_reducer = Reducer.new()
	# Reducer was replaced with fresh defaults; re-sync retained pool settings
	# (effects default-enabled, reduced/paused retained) so they cannot diverge.
	_sync_spark_pool_settings()


func sync_to_car_transforms() -> void:
	for car_id in _cars:
		var binding := _cars[car_id] as CarBinding
		binding.assembly.global_transform = binding.intact_visual.global_transform


func set_effects_enabled(enabled: bool) -> void:
	_reducer.set_effects_enabled(enabled)
	_ensure_spark_pool()
	_spark_pool.set_effects_enabled(enabled)


func effects_enabled() -> bool:
	return _reducer.effects_enabled()


## Reduced-sparks comfort/performance setting for the presentational sliding
## spark slice. Never changes part state, debris, rules, rewards, or race
## behavior in any way. Source control.
func set_reduced_sparks(reduced: bool) -> void:
	_reduced_sparks = reduced
	_ensure_spark_pool()
	_spark_pool.set_reduced_sparks(reduced)


func reduced_sparks() -> bool:
	return _reduced_sparks


## Presentational pause for this controller's visuals. While paused,
## `advance_visuals` is a no-op, `_process` does not advance, no sparks spawn
## or age, and no visibility freshness is consumed. Source control; does not
## pause or mutate the race simulation.
func set_paused(paused: bool) -> void:
	_paused = paused
	_ensure_spark_pool()
	_spark_pool.set_paused(paused)


func is_paused() -> bool:
	return _paused


func spark_count() -> int:
	if not is_instance_valid(_spark_pool):
		return 0
	return _spark_pool.spark_count()


func sliding_spark_source_count() -> int:
	if not is_instance_valid(_spark_pool):
		return 0
	return _spark_pool.sliding_source_count()


func sliding_spark_source_serials() -> Array[int]:
	if not is_instance_valid(_spark_pool):
		return []
	return _spark_pool.sliding_source_serials()


func spark_snapshot() -> Dictionary:
	if not is_instance_valid(_spark_pool):
		return {"spark_count": 0, "sliding_source_count": 0}
	return _spark_pool.snapshot()


func clear_sparks() -> void:
	if is_instance_valid(_spark_pool):
		_spark_pool.clear()


## Development-only opt-in. The sampler owns the shared physics-frame query
## budget; this controller never creates a fallback floor or collider.
func set_terrain_aware_sampler(sampler: SurfaceSampler) -> bool:
	if sampler == null:
		_terrain_sampler = null
		for record in _debris:
			record.support_state = "flat"
			record.support_reason = ""
		return true
	if not is_inside_tree() or not (sampler is SurfaceSampler):
		return false
	_terrain_sampler = sampler
	for record in _debris:
		record.support_state = "uninitialized"
		record.support_reason = ""
	return true


func terrain_aware_enabled() -> bool:
	return _terrain_sampler != null


func set_ground_y(height_m: float) -> bool:
	if not is_finite(height_m):
		return false
	_ground_y_m = height_m
	return true


func update_debris_visibility(camera_count: int, visibility_by_serial: Variant) -> bool:
	var validation_error := _visibility_batch_error(camera_count, visibility_by_serial)
	if not validation_error.is_empty():
		_set_all_debris_visibility("invalid", validation_error)
		return false
	var input := visibility_by_serial as Dictionary
	for record in _debris:
		var camera_visibility: Variant = input[record.serial]
		record.visibility_input = "valid"
		record.visible_in_any_view = false
		for visible in camera_visibility as Array:
			if bool(visible):
				record.visible_in_any_view = true
				break
		if record.visible_in_any_view:
			record.offscreen_seconds = 0.0
		_apply_debris_alpha(record)
	_visibility_frame_current = true
	_visibility_camera_count = camera_count
	_visibility_error = ""
	_visibility_resample_required = false
	return true


func debris_visibility_is_current() -> bool:
	return _visibility_frame_current


func debris_visibility_requires_resample() -> bool:
	return _visibility_resample_required


func visibility_error() -> String:
	return _visibility_error


## Called by RaceWorld only after a committed fixed tick and cosmetic impact
## consumption. No render-frame sampling or simulation writes occur here.
func advance_physics_visuals(delta_seconds: float) -> void:
	if _paused or _terrain_sampler == null:
		return
	if not is_finite(delta_seconds) or delta_seconds <= 0.0:
		return
	var step := minf(delta_seconds, 0.1)
	if not _visibility_frame_current and not _debris.is_empty():
		_set_all_debris_visibility("stale", "stale_visibility_frame")
	for index in range(_debris.size() - 1, -1, -1):
		var record := _debris[index]
		record.age_seconds += step
		if record.age_seconds >= DEBRIS_LIFETIME_SECONDS:
			_remove_debris(index)
			continue
		if record.visible_in_any_view:
			record.offscreen_seconds = 0.0
		else:
			record.offscreen_seconds += step
		_advance_terrain_record(record, step)
		_apply_debris_alpha(record)
	_update_sliding_sparks(step)
	_visibility_frame_current = false
	_visibility_resample_required = true


func _advance_terrain_record(record: DebrisRecord, step: float) -> void:
	var origin := record.node.global_position
	if not origin.is_finite() or not record.velocity.is_finite() or not record.angular_velocity.is_finite():
		record.support_state = "invalid_input"
		record.support_reason = "non_finite_debris_state"
		_terrain_refusal_count += 1
		return
	var prior_velocity := record.velocity
	record.velocity.y -= DEBRIS_GRAVITY_M_S2 * step
	var up := Vector3.UP if not record.support_normal.is_finite() or record.support_normal.length_squared() < 0.5 else record.support_normal.normalized()
	var predicted := origin + record.velocity * step
	var rest_offset := maxf(0.04, _support_offset(record, up))
	# Start above the lowest point so repeated resting queries do not begin
	# exactly on the collider boundary (where hit_from_inside=false can refuse).
	var from := origin - up * maxf(0.0, rest_offset - 0.1)
	var to := predicted - up * (rest_offset + 0.05)
	var query := _terrain_sampler.sample_segment(from, to, record.velocity)
	if query.query_performed:
		_terrain_query_count += 1
	if query.refused:
		# Exhaustion, an over-long sweep or a bad payload freezes this piece for
		# this tick. Never replace refusal with a flat floor or a guessed hit.
		record.support_state = "refused"
		record.support_reason = query.reason
		record.velocity = prior_velocity
		record.grounded = false
		_terrain_refusal_count += 1
		return
	if not query.hit:
		record.support_state = "airborne"
		record.support_reason = query.reason
		record.grounded = false
		if query.reason in ["animatable_collider", "non_static_collider", "unsupported_normal"]:
			# Dynamic/animatable geometry is explicitly unsupported, not a floor.
			record.support_state = "refused"
			record.velocity = prior_velocity
			_terrain_refusal_count += 1
			return
		_terrain_no_hit_count += 1
		record.node.global_position = predicted
		record.node.global_basis = (record.node.global_basis * Basis.from_euler(record.angular_velocity * step)).orthonormalized()
		return
	if not query.position.is_finite() or not query.normal.is_finite():
		record.support_state = "refused"
		record.support_reason = "non_finite_hit"
		record.velocity = prior_velocity
		_terrain_refusal_count += 1
		return
	var normal := query.normal.normalized()
	if normal.length_squared() < 0.5:
		record.support_state = "refused"
		record.support_reason = "degenerate_hit_normal"
		record.velocity = prior_velocity
		_terrain_refusal_count += 1
		return
	# Correct from the current visual up axis, not world up. Reapplying a
	# fixed world-up-to-normal rotation would compound the tilt every contact.
	var current_up := record.node.global_basis.y.normalized()
	var alignment := Basis.IDENTITY if current_up.is_equal_approx(normal) else Basis(Quaternion(current_up, normal))
	var rotated_basis := (alignment * record.node.global_basis).orthonormalized()
	# Measure support extent in the landed orientation, not the pre-alignment
	# orientation of a tilted asymmetric fragment.
	record.node.global_basis = rotated_basis
	var offset := maxf(0.0001, _support_offset(record, normal))
	record.node.global_position = query.position + normal * offset
	var normal_speed := record.velocity.dot(normal)
	if normal_speed < 0.0:
		record.velocity -= normal * normal_speed * 1.22
	if absf(record.velocity.dot(normal)) < 0.5:
		record.velocity -= normal * record.velocity.dot(normal)
	var friction := pow(0.28, step)
	var normal_component := record.velocity.dot(normal)
	var tangent_velocity := record.velocity - normal * normal_component
	record.velocity = tangent_velocity * friction + normal * normal_component
	record.angular_velocity *= pow(0.45, step)
	record.support_normal = normal
	record.support_collider_id = query.collider_id
	record.support_state = "grounded"
	record.support_reason = "hit"
	record.last_ground_position = query.position
	record.has_ground_sample = true
	record.grounded = true


func _support_offset(record: DebrisRecord, normal: Vector3) -> float:
	var bounds := record.node.get_aabb()
	var minimum := INF
	for corner in range(8):
		var point := bounds.position + Vector3(
			bounds.size.x if corner & 1 else 0.0,
			bounds.size.y if corner & 2 else 0.0,
			bounds.size.z if corner & 4 else 0.0)
		minimum = minf(minimum, (record.node.global_basis * point).dot(normal))
	return -minimum if is_finite(minimum) else 0.04


func advance_visuals(delta_seconds: float) -> void:
	## Presentational pause: no aging, no motion, no sparks, no visibility
	## freshness is consumed while paused. Pausing never touches simulation.
	if _paused or _terrain_sampler != null:
		return
	if not is_finite(delta_seconds) or delta_seconds <= 0.0:
		return
	if not _visibility_frame_current and not _debris.is_empty():
		_set_all_debris_visibility("stale", "stale_visibility_frame")
	for index in range(_debris.size() - 1, -1, -1):
		var record := _debris[index]
		record.age_seconds += delta_seconds
		if record.age_seconds >= DEBRIS_LIFETIME_SECONDS:
			_remove_debris(index)
			continue
		if record.visible_in_any_view:
			record.offscreen_seconds = 0.0
		else:
			record.offscreen_seconds += delta_seconds
		record.velocity.y -= DEBRIS_GRAVITY_M_S2 * delta_seconds
		var position := record.node.global_position
		position += record.velocity * delta_seconds
		record.node.global_position = position
		record.node.global_basis = (record.node.global_basis * Basis.from_euler(record.angular_velocity * delta_seconds)).orthonormalized()
		var minimum_y := _ground_y_m + record.rest_height_m
		if position.y < minimum_y:
			position.y = minimum_y
			record.node.global_position = position
			if record.velocity.y < 0.0:
				record.velocity.y = -record.velocity.y * 0.22
			if absf(record.velocity.y) < 0.5:
				record.velocity.y = 0.0
			var friction := pow(0.28, delta_seconds)
			record.velocity.x *= friction
			record.velocity.z *= friction
			record.angular_velocity *= pow(0.45, delta_seconds)
		# Grounded only reflects resting on the flat visual ground, not
		# road/terrain; used solely to gate presentational sliding sparks.
		record.grounded = absf(position.y - minimum_y) <= SPARK_GROUND_EPSILON_M
		_apply_debris_alpha(record)
	_update_sliding_sparks(delta_seconds)
	_visibility_frame_current = false
	_visibility_resample_required = true


func debris_count() -> int:
	return _debris.size()


func debris_global_bounds() -> Array[Dictionary]:
	var bounds: Array[Dictionary] = []
	for record in _debris:
		if is_instance_valid(record.node):
			bounds.append({
				"serial": record.serial,
				"global_aabb": record.node.global_transform * record.node.get_aabb(),
			})
	return bounds


func configuration_error() -> String:
	return _last_error


func snapshot() -> Dictionary:
	var cars := {}
	for car_id in _cars:
		var binding := _cars[car_id] as CarBinding
		var parts := {}
		for slot in binding.parts:
			var part := binding.parts[slot] as PartBinding
			parts[Reducer.PART_SLOT_NAMES[slot]] = {
				"condition": Reducer.PART_CONDITION_NAMES[_reducer.part_condition(car_id, slot)],
				"source_path": part.source_path,
				"attachment_local_transform": _transform_record(part.attachment),
				"attached_local_transform": _transform_record(part.attached.transform),
				"attached_global_transform": _transform_record(part.attached.global_transform),
				"attached_visible": part.attached.visible,
				"loose_offset_m": _vector_record(part.loose_offset),
				"has_debris": part.debris != null,
			}
		cars[car_id] = {
			"asset_id": binding.asset_id,
			"intact_visible": binding.intact_visual.visible,
			"intact_mesh_path": binding.intact_source_path,
			"assembly_visible": binding.assembly.visible,
			"body_source_path": binding.body_source_path,
			"parts": parts,
			"reducer": _reducer.snapshot(car_id),
		}
	var debris := []
	for record in _debris:
		debris.append({
			"car_id": record.car_id,
			"slot": Reducer.PART_SLOT_NAMES[record.slot],
			"age_seconds": record.age_seconds,
			"serial": record.serial,
			"visible_in_any_view": record.visible_in_any_view,
			"visibility_input": record.visibility_input,
			"offscreen_seconds": record.offscreen_seconds,
			"velocity_m_s": _vector_record(record.velocity),
			"global_transform": _transform_record(record.node.global_transform),
			"grounded": record.grounded,
			"support_state": record.support_state,
			"support_reason": record.support_reason,
			"support_normal": _vector_record(record.support_normal),
			"support_collider_id": record.support_collider_id,
			"last_ground_position": _vector_record(record.last_ground_position),
			"alpha": record.materials[0].albedo_color.a if not record.materials.is_empty() else 1.0,
		})
	return {
		"cars": cars,
		"debris_count": _debris.size(),
		"terrain_aware": terrain_aware_enabled(),
		"terrain_queries": _terrain_query_count,
		"terrain_no_hits": _terrain_no_hit_count,
		"terrain_refusals": _terrain_refusal_count,
		"debris": debris,
		"visibility_frame_current": _visibility_frame_current,
		"visibility_camera_count": _visibility_camera_count,
		"visibility_error": _visibility_error,
		"visibility_resample_required": _visibility_resample_required,
	}


func _prepare_assets(
	asset_id: String,
	lod_index: int,
	manifest_path: String,
	asset_root: String,
	paint_material: Material,
) -> Dictionary:
	if not FileAccess.file_exists(manifest_path):
		return _failure("missing_manifest", "cosmetic manifest is missing: " + manifest_path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not parsed is Dictionary:
		return _failure("invalid_manifest", "cosmetic manifest root must be an object")
	var manifest := parsed as Dictionary
	var cars: Variant = manifest.get("cars", [])
	if not cars is Array:
		return _failure("invalid_manifest", "cosmetic manifest cars must be an array")
	var car: Dictionary = {}
	for candidate in cars as Array:
		if candidate is Dictionary and str(candidate.get("asset_id", "")) == asset_id:
			car = candidate
			break
	if car.is_empty():
		return _failure("unknown_asset_id", "asset id is absent from cosmetic manifest: " + asset_id)
	var lods: Variant = car.get("lods", [])
	if not lods is Array:
		return _failure("invalid_manifest", "asset lods must be an array")
	var lod_record: Dictionary = {}
	for candidate in lods as Array:
		if candidate is Dictionary and int(candidate.get("lod", -1)) == lod_index:
			lod_record = candidate
			break
	if lod_record.is_empty():
		return _failure("missing_lod", "asset has no LOD%d" % lod_index)

	var body_path := _safe_relative_path(str(lod_record.get("body_path", "")))
	if body_path.is_empty():
		return _failure("invalid_body_path", "body path must be output-root relative")
	var body_loaded := _load_mesh(asset_root.path_join(body_path), "body")
	if not bool(body_loaded.get("ok", false)):
		return body_loaded
	var body_source := body_loaded["mesh"] as ArrayMesh
	var body_error := _validate_surfaces(body_source, BODY_SURFACES)
	if not body_error.is_empty():
		return _failure("invalid_body_surfaces", body_error)
	var body_mesh := _mesh_with_body_material(body_source, paint_material)

	var declared_slots: Variant = car.get("part_slots", [])
	if not declared_slots is Array:
		return _failure("invalid_manifest", "part_slots must be an array")
	var expected_slots: Array[String] = ["front_bumper", "rear_bumper"]
	if declared_slots.has("rear_wing"):
		expected_slots.append("rear_wing")
	if declared_slots.size() != expected_slots.size():
		return _failure("invalid_part_slots", "part slots must be front, rear and optional wing")
	for slot_name in expected_slots:
		if not declared_slots.has(slot_name):
			return _failure("invalid_part_slots", "missing declared slot: " + slot_name)

	var lod_parts: Variant = lod_record.get("parts", [])
	if not lod_parts is Array:
		return _failure("invalid_manifest", "lod parts must be an array")
	var parts: Array[Dictionary] = []
	var seen_slots := {}
	for candidate in lod_parts as Array:
		if not candidate is Dictionary:
			return _failure("invalid_manifest", "part record must be an object")
		var part_record := candidate as Dictionary
		var slot_name := str(part_record.get("slot", ""))
		if not SLOT_BY_NAME.has(slot_name) or seen_slots.has(slot_name):
			return _failure("invalid_part_slot", "unknown or duplicate part slot: " + slot_name)
		var slot: int = SLOT_BY_NAME[slot_name]
		if str(part_record.get("part_id", "")) != asset_id + "." + slot_name:
			return _failure("invalid_part_id", "part id does not match asset and slot")
		var part_path := _safe_relative_path(str(part_record.get("path", "")))
		if part_path.is_empty():
			return _failure("invalid_part_path", "part path must be output-root relative")
		var part_loaded := _load_mesh(asset_root.path_join(part_path), slot_name)
		if not bool(part_loaded.get("ok", false)):
			return part_loaded
		var part_source := part_loaded["mesh"] as ArrayMesh
		var part_error := _validate_surfaces(part_source, PART_SURFACES)
		if not part_error.is_empty():
			return _failure("invalid_part_surfaces", part_error)
		var attachment := _parse_attachment(part_record.get("attachment", {}))
		if not bool(attachment.get("ok", false)):
			return attachment
		var loose_offset := _parse_vector3(part_record.get("loose_offset_m", []), "loose offset")
		if not bool(loose_offset.get("ok", false)):
			return loose_offset
		var impact_bounds := _parse_impact_bounds(part_record.get("impact_region_local", {}))
		if not bool(impact_bounds.get("ok", false)):
			return impact_bounds
		var region := Reducer.PartRegion.new()
		region.slot = slot
		region.local_min = (attachment["transform"] as Transform3D).origin + impact_bounds["minimum"] as Vector3
		region.local_max = (attachment["transform"] as Transform3D).origin + impact_bounds["maximum"] as Vector3
		var allowed_regions: Array[int] = []
		for region_value in REGIONS_BY_SLOT[slot] as Array:
			allowed_regions.append(int(region_value))
		region.allowed_regions = allowed_regions
		seen_slots[slot_name] = true
		parts.append({
			"slot": slot,
			"source_path": part_path,
			"mesh": _mesh_with_body_material(part_source, paint_material),
			"attachment": attachment["transform"] as Transform3D,
			"loose_offset": loose_offset["value"] as Vector3,
			"region": region,
		})
	for slot_name in expected_slots:
		if not seen_slots.has(slot_name):
			return _failure("missing_part_asset", "declared part has no LOD record: " + slot_name)
	parts.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return _slot_priority(int(left["slot"])) < _slot_priority(int(right["slot"]))
	)
	var regions: Array[Reducer.PartRegion] = []
	for part in parts:
		regions.append(part["region"] as Reducer.PartRegion)
	return {
		"ok": true,
		"body_mesh": body_mesh,
		"body_path": body_path,
		"parts": parts,
		"regions": regions,
		"has_wing": seen_slots.has("rear_wing"),
	}


func _sync_binding(binding: CarBinding, event: Impact) -> void:
	binding.assembly.global_transform = binding.intact_visual.global_transform
	var damaged := false
	for slot in binding.parts:
		var part := binding.parts[slot] as PartBinding
		var condition := _reducer.part_condition(binding.car_id, slot)
		if condition == Reducer.PartCondition.INTACT:
			part.attached.show()
			part.attached.transform = part.attachment
			continue
		damaged = true
		binding.assembly.show()
		binding.intact_visual.hide()
		if condition == Reducer.PartCondition.LOOSE:
			part.attached.show()
			part.attached.transform = part.attachment
			part.attached.position += part.loose_offset
		elif condition == Reducer.PartCondition.DETACHED:
			if not part.detachment_handled:
				_spawn_debris(binding, part, event)
				part.detachment_handled = true
			part.attached.hide()
	if not damaged:
		binding.assembly.hide()
		binding.intact_visual.visible = binding.intact_was_visible


func _spawn_debris(binding: CarBinding, part: PartBinding, event: Impact) -> void:
	if part.attached.mesh == null:
		return
	var mesh := part.attached.mesh.duplicate() as ArrayMesh
	if mesh == null:
		return
	var materials: Array[StandardMaterial3D] = []
	for surface in range(mesh.get_surface_count()):
		var source_material := mesh.surface_get_material(surface)
		var material := source_material.duplicate() as StandardMaterial3D
		if material == null:
			material = StandardMaterial3D.new()
			material.albedo_color = Color(0.7, 0.72, 0.78)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color.a = 1.0
		mesh.surface_set_material(surface, material)
		materials.append(material)
	if _debris.size() >= MAX_DEBRIS:
		var recycle_index := _oldest_offscreen_debris_index()
		if recycle_index < 0:
			return
		_remove_debris(recycle_index)
	_ensure_debris_root()
	var node := MeshInstance3D.new()
	_debris_serial += 1
	node.name = "Debris_%s_%s_%d" % [binding.car_id, Reducer.PART_SLOT_NAMES[part.slot], _debris_serial]
	node.mesh = mesh
	_debris_root.add_child(node)
	node.global_transform = part.attached.global_transform
	var record := DebrisRecord.new()
	record.car_id = binding.car_id
	record.slot = part.slot
	record.serial = _debris_serial
	record.node = node
	if not event.post_contact_velocity_world_m_s.is_finite() or not node.global_position.is_finite():
		node.get_parent().remove_child(node)
		node.queue_free()
		return
	record.velocity = event.post_contact_velocity_world_m_s.limit_length(100.0)
	record.angular_velocity = SPIN_BY_SLOT[part.slot] as Vector3
	record.rest_height_m = maxf(0.04, mesh.get_aabb().size.y * 0.5)
	record.materials = materials
	part.debris = record
	_debris.append(record)
	_visibility_resample_required = true


func _visibility_batch_error(camera_count: int, visibility_by_serial: Variant) -> String:
	if camera_count < 1 or camera_count > MAX_CAMERA_VIEWS:
		return "invalid_camera_count"
	if not visibility_by_serial is Dictionary:
		return "invalid_visibility_root"
	var input := visibility_by_serial as Dictionary
	if input.size() != _debris.size():
		return "incomplete_visibility_batch"
	for key in input.keys():
		if not key is int:
			return "invalid_visibility_serial"
	for record in _debris:
		if not input.has(record.serial):
			return "incomplete_visibility_batch"
		if not _valid_camera_visibility(input[record.serial], camera_count):
			return "invalid_camera_visibility"
	return ""


func _valid_camera_visibility(value: Variant, camera_count: int) -> bool:
	if not value is Array or value.size() != camera_count:
		return false
	for camera_visible in value:
		if not camera_visible is bool:
			return false
	return true


func _set_all_debris_visibility(input_state: String, error: String) -> void:
	_visibility_frame_current = false
	_visibility_camera_count = 0
	_visibility_error = error
	_visibility_resample_required = true
	for record in _debris:
		_set_debris_conservatively_visible(record, input_state)


func _set_debris_conservatively_visible(record: DebrisRecord, input_state: String) -> void:
	record.visibility_input = input_state
	record.visible_in_any_view = true
	record.offscreen_seconds = 0.0
	_apply_debris_alpha(record)


func _apply_debris_alpha(record: DebrisRecord) -> void:
	var lifetime_alpha := clampf((DEBRIS_LIFETIME_SECONDS - record.age_seconds) / DEBRIS_FADE_SECONDS, 0.0, 1.0)
	var visibility_alpha := 1.0
	if not record.visible_in_any_view:
		visibility_alpha = clampf(1.0 - record.offscreen_seconds / DEBRIS_OFFSCREEN_FADE_SECONDS, 0.0, 1.0)
	var alpha := minf(lifetime_alpha, visibility_alpha)
	for material in record.materials:
		var color := material.albedo_color
		color.a = alpha
		material.albedo_color = color


func _oldest_offscreen_debris_index() -> int:
	if not _visibility_frame_current:
		return -1
	for index in range(_debris.size()):
		var record := _debris[index]
		if record.visibility_input == "valid" and not record.visible_in_any_view:
			return index
	return -1


func _restore_binding(binding: CarBinding) -> void:
	binding.assembly.global_transform = binding.intact_visual.global_transform
	for slot in binding.parts:
		var part := binding.parts[slot] as PartBinding
		part.debris = null
		part.detachment_handled = false
		part.attached.show()
		part.attached.transform = part.attachment
	binding.assembly.hide()
	binding.intact_visual.visible = binding.intact_was_visible


func _clear_all_debris() -> void:
	for _index in _debris.size():
		_remove_debris(_debris.size() - 1)


func _remove_debris(index: int) -> void:
	var record := _debris[index]
	var binding := _cars.get(record.car_id) as CarBinding
	if binding != null:
		var part := binding.parts.get(record.slot) as PartBinding
		if part != null and part.debris == record:
			part.debris = null
	if is_instance_valid(_spark_pool):
		# A removed source stops emitting; in-flight sparks keep their own clock.
		_spark_pool.forget_source(record.serial)
	if record.node.get_parent() != null:
		record.node.get_parent().remove_child(record.node)
	record.node.queue_free()
	_debris.remove_at(index)


func _ensure_debris_root() -> void:
	if _debris_root != null:
		return
	_debris_root = Node3D.new()
	_debris_root.name = "VisualDebris"
	_debris_root.set_meta(&"physics_enabled", false)
	_debris_root.set_meta(&"release_inclusion", false)
	add_child(_debris_root)


func _ensure_spark_pool() -> void:
	if is_instance_valid(_spark_pool):
		return
	_spark_pool = SparkPool.new()
	_spark_pool.name = "VisualSparks"
	_spark_pool.set_meta(&"physics_enabled", false)
	_spark_pool.set_meta(&"release_inclusion", false)
	add_child(_spark_pool)
	_spark_pool.set_effects_enabled(_reducer.effects_enabled())
	_spark_pool.set_reduced_sparks(_reduced_sparks)
	_spark_pool.set_paused(_paused)


## Presentational sliding sparks. Conservative: a source must have fresh,
## valid, complete visibility this frame and be reported visible in at least one
## view; invalid or stale visibility never spawns. Only grounded sliding debris
## counts. Terrain mode measures the full velocity tangent to the grounded
## support plane; flat mode retains the historical world-X/Z approximation.
## Effects disabled and paused suppress spawning. No per-camera duplication.
## Deterministic; no race RNG; no simulation writes.
func _update_sliding_sparks(delta_seconds: float) -> void:
	_ensure_spark_pool()
	# Re-sync the single pool's settings every advance so it can never diverge
	# (e.g. after teardown resets the reducer or effects are toggled).
	_sync_spark_pool_settings()
	if _paused or not _reducer.effects_enabled():
		return
	var sources := _sliding_spark_sources()
	_spark_pool.feed_sources(sources, delta_seconds, _reduced_sparks)
	_spark_pool.advance(delta_seconds)


func _sync_spark_pool_settings() -> void:
	if not is_instance_valid(_spark_pool):
		return
	_spark_pool.set_effects_enabled(_reducer.effects_enabled())
	_spark_pool.set_reduced_sparks(_reduced_sparks)
	_spark_pool.set_paused(_paused)


func _sliding_spark_sources() -> Array:
	var sources := []
	if _paused or not _reducer.effects_enabled():
		return sources
	for record in _debris:
		if not _spark_source_eligible(record):
			continue
		var position := record.node.global_position
		var slide := _spark_slide_velocity(record)
		var slide_speed := slide.length()
		var minimum_y := _ground_y_m + record.rest_height_m
		var spark_origin := Vector3(position.x, minimum_y, position.z)
		var source := {
			"source_serial": record.serial,
			# Last accepted support point, or the flat approximation. No query.
			"origin": spark_origin,
			"slide_direction": slide / slide_speed,
			"slide_speed_m_s": slide_speed,
		}
		if _terrain_sampler != null:
			var normal := record.support_normal
			if not normal.is_finite() or normal.length_squared() < 0.5:
				continue
			normal = normal.normalized()
			spark_origin = record.last_ground_position + normal * 0.02
			source["origin"] = spark_origin
			source["support_normal"] = normal
		sources.append(source)
	sources.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return int(left["source_serial"]) < int(right["source_serial"])
	)
	return sources


func _spark_source_eligible(record: DebrisRecord) -> bool:
	if record == null or not is_instance_valid(record.node):
		return false
	# Conservative visibility: require a fresh, valid, complete sample this
	# frame that reports the piece visible in at least one active camera. A
	# missing, invalid, or stale sample never spawns sparks.
	if not _visibility_frame_current:
		return false
	if record.visibility_input != "valid":
		return false
	if not record.visible_in_any_view:
		return false
	if record.age_seconds >= DEBRIS_LIFETIME_SECONDS - SPARK_END_MARGIN_SECONDS:
		return false
	if not record.grounded:
		return false
	if not record.node.global_position.is_finite() or not record.velocity.is_finite():
		return false
	var slide_speed := _spark_slide_velocity(record).length()
	if slide_speed < SLIDE_MIN_SPEED_M_S:
		return false
	return true


func _spark_slide_velocity(record: DebrisRecord) -> Vector3:
	if _terrain_sampler == null:
		return Vector3(record.velocity.x, 0.0, record.velocity.z)
	var normal := record.support_normal
	if not normal.is_finite() or normal.length_squared() < 0.5:
		return Vector3.ZERO
	normal = normal.normalized()
	return record.velocity - normal * record.velocity.dot(normal)


func _load_mesh(path: String, label: String) -> Dictionary:
	if not ResourceLoader.exists(path, "ArrayMesh"):
		return _failure("missing_asset", label + " mesh is missing: " + path)
	var mesh := load(path) as ArrayMesh
	if mesh == null:
		return _failure("invalid_asset", label + " mesh is not an ArrayMesh: " + path)
	return {"ok": true, "mesh": mesh}


func _mesh_with_body_material(source: ArrayMesh, material: Material) -> ArrayMesh:
	var mesh := source.duplicate() as ArrayMesh
	for surface in range(mesh.get_surface_count()):
		if mesh.surface_get_name(surface) == "body":
			mesh.surface_set_material(surface, material)
	return mesh


func _body_material(mesh: ArrayMesh) -> Material:
	for surface in range(mesh.get_surface_count()):
		if mesh.surface_get_name(surface) == "body":
			return mesh.surface_get_material(surface)
	return null


func _validate_surfaces(mesh: ArrayMesh, expected: Array[String]) -> String:
	if mesh.get_surface_count() != expected.size():
		return "expected %d surfaces, got %d" % [expected.size(), mesh.get_surface_count()]
	var names: Array[String] = []
	for surface in range(mesh.get_surface_count()):
		names.append(mesh.surface_get_name(surface))
	names.sort()
	var sorted_expected := expected.duplicate()
	sorted_expected.sort()
	if names != sorted_expected:
		return "surface names must be %s, got %s" % [str(sorted_expected), str(names)]
	var bounds := mesh.get_aabb()
	if not bounds.position.is_finite() or not bounds.size.is_finite() or bounds.size.length() <= 0.000001:
		return "mesh bounds must be finite and nonempty"
	return ""


func _parse_attachment(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("invalid_attachment", "attachment must be an object")
	var record := value as Dictionary
	var translation := _parse_vector3(record.get("translation_m", []), "attachment translation")
	if not bool(translation.get("ok", false)):
		return translation
	var rotation := _parse_vector3(record.get("rotation_degrees", []), "attachment rotation")
	if not bool(rotation.get("ok", false)):
		return rotation
	var scale := _parse_vector3(record.get("scale", []), "attachment scale")
	if not bool(scale.get("ok", false)):
		return scale
	var rotation_value := rotation["value"] as Vector3
	var scale_value := scale["value"] as Vector3
	if absf(rotation_value.x) > 0.000001 or absf(rotation_value.y) > 0.000001 or absf(rotation_value.z) > 0.000001:
		return _failure("unsupported_attachment_rotation", "preparatory assets require identity rotation")
	if not scale_value.is_equal_approx(Vector3.ONE):
		return _failure("unsupported_attachment_scale", "preparatory assets require unit scale")
	return {"ok": true, "transform": Transform3D(Basis.IDENTITY, translation["value"] as Vector3)}


func _parse_impact_bounds(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("invalid_impact_region", "impact region must be an object")
	var record := value as Dictionary
	var minimum := _parse_vector3(record.get("min", []), "impact minimum")
	if not bool(minimum.get("ok", false)):
		return minimum
	var maximum := _parse_vector3(record.get("max", []), "impact maximum")
	if not bool(maximum.get("ok", false)):
		return maximum
	var minimum_value := minimum["value"] as Vector3
	var maximum_value := maximum["value"] as Vector3
	if minimum_value.x > maximum_value.x or minimum_value.y > maximum_value.y or minimum_value.z > maximum_value.z:
		return _failure("invalid_impact_region", "impact bounds are inverted")
	return {"ok": true, "minimum": minimum_value, "maximum": maximum_value}


func _parse_vector3(value: Variant, label: String) -> Dictionary:
	if not value is Array or value.size() != 3:
		return _failure("invalid_vector", label + " must contain three numbers")
	for component in value:
		if not component is float and not component is int:
			return _failure("invalid_vector", label + " must contain three numbers")
		if not is_finite(float(component)):
			return _failure("invalid_vector", label + " must be finite")
	return {"ok": true, "value": Vector3(float(value[0]), float(value[1]), float(value[2]))}


func _safe_relative_path(value: String) -> String:
	if value.is_empty() or value.begins_with("/") or value.contains("\\"):
		return ""
	for segment in value.split("/"):
		if segment.is_empty() or segment == "." or segment == "..":
			return ""
	return value


func _slot_priority(slot: int) -> int:
	if slot == Reducer.PartSlot.WING:
		return 0
	if slot == Reducer.PartSlot.FRONT_BUMPER:
		return 1
	return 2


func _part_node_name(car_id: String, slot: int) -> String:
	match slot:
		Reducer.PartSlot.FRONT_BUMPER:
			return "FrontBumper_" + car_id
		Reducer.PartSlot.REAR_BUMPER:
			return "RearBumper_" + car_id
		Reducer.PartSlot.WING:
			return "RearWing_" + car_id
	return "Part_" + car_id


func _vector_record(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


func _transform_record(value: Transform3D) -> Dictionary:
	var basis := value.basis
	return {
		"origin": _vector_record(value.origin),
		"basis": [
			_vector_record(basis.x),
			_vector_record(basis.y),
			_vector_record(basis.z),
		],
	}


func _failure(code: String, error: String) -> Dictionary:
	_last_error = error
	return {"ok": false, "code": code, "error": error}
