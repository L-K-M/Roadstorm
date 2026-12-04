class_name CosmeticDamageVisualLabSupport
extends RefCounted

const Livery := preload("res://src/presentation/car_livery.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const Reducer := preload("res://src/presentation/cosmetic_damage_state.gd")
const MANIFEST_PATH := "res://assets/cars/cosmetic_prep/manifest.json"
const ASSET_ROOT := "res://assets/cars/cosmetic_prep"


static func manifest() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	return parsed as Dictionary if parsed is Dictionary else {}


static func asset_record(asset_id: String) -> Dictionary:
	for car in manifest().get("cars", []):
		if car is Dictionary and str(car.get("asset_id", "")) == asset_id:
			return car
	return {}


static func lod_record(asset_id: String, lod_index: int = 0) -> Dictionary:
	var car := asset_record(asset_id)
	for record in car.get("lods", []):
		if record is Dictionary and int(record.get("lod", -1)) == lod_index:
			return record
	return {}


static func part_record(asset_id: String, slot_name: String, lod_index: int = 0) -> Dictionary:
	for record in lod_record(asset_id, lod_index).get("parts", []):
		if record is Dictionary and str(record.get("slot", "")) == slot_name:
			return record
	return {}


static func part_local_point(record: Dictionary) -> Vector3:
	var bounds := record.get("impact_region_local", {}) as Dictionary
	var minimum := _vector_from_array(bounds.get("min", []))
	var maximum := _vector_from_array(bounds.get("max", []))
	var attachment := _vector_from_array((record.get("attachment", {}) as Dictionary).get("translation_m", []))
	return attachment + (minimum + maximum) * 0.5


static func make_event(
	event_id: String,
	car_id: String,
	tick_index: int,
	severity_m_s: float,
	local_point: Vector3,
	region: int,
	contact_id: String = "",
	other_car_id: String = "",
	post_contact_velocity_world_m_s := Vector3.ZERO,
	car_root: Node3D = null,
) -> Impact:
	var builder := Impact.Builder.new()
	builder.event_id = event_id
	builder.tick_index = tick_index
	builder.primary_car_id = car_id
	builder.other_car_id = other_car_id
	builder.contact_id = contact_id
	builder.contact_point_local_m = local_point
	builder.contact_point_world_m = local_point if car_root == null else car_root.global_transform * local_point
	var local_normal := Vector3(0.0, 0.0, -1.0)
	match region:
		Impact.ContactRegion.REAR:
			local_normal = Vector3(0.0, 0.0, 1.0)
		Impact.ContactRegion.LEFT:
			local_normal = Vector3(-1.0, 0.0, 0.0)
		Impact.ContactRegion.RIGHT:
			local_normal = Vector3(1.0, 0.0, 0.0)
	builder.contact_normal_world_m = local_normal if car_root == null else car_root.global_basis * local_normal
	builder.normal_mode = Impact.NormalMode.NORMALIZE
	builder.severity_m_s = severity_m_s
	builder.post_contact_velocity_world_m_s = post_contact_velocity_world_m_s
	builder.imparted_motion_m = Vector3.ZERO
	builder.region = region
	builder.source_committed = true
	return builder.build()


static func make_car(
	parent: Node3D,
	car_id: String,
	asset_id: String,
	slug: String,
	paint_index: int,
	position: Vector3,
	yaw_radians: float = 0.0,
) -> Dictionary:
	var root := Node3D.new()
	root.name = "CarRoot_" + car_id
	root.position = position
	root.rotation.y = yaw_radians
	parent.add_child(root)
	var mesh_path := "res://assets/cars/starter/%s/%s_lod0.obj" % [slug, slug]
	var mesh := load(mesh_path) as ArrayMesh
	if mesh == null:
		root.free()
		return {"ok": false, "error": "missing intact mesh: " + mesh_path}
	var intact := MeshInstance3D.new()
	intact.name = "Intact_" + car_id
	intact.mesh = mesh
	root.add_child(intact)
	var paint := Livery.apply_body_paint(intact, asset_id, paint_index)
	if not bool(paint.get("ok", false)):
		root.free()
		return {"ok": false, "error": str(paint.get("error", "paint failed"))}
	intact.set_meta(&"mesh_path", mesh_path)
	return {
		"ok": true,
		"root": root,
		"intact": intact,
		"intact_mesh": intact.mesh,
		"body_material": _body_material(intact.mesh),
		"asset_id": asset_id,
		"slug": slug,
	}


static func configure_car(
	controller: CosmeticDamageController,
	parent: Node3D,
	car_id: String,
	asset_id: String,
	slug: String,
	paint_index: int,
	position: Vector3,
	yaw_radians: float = 0.0,
) -> Dictionary:
	var car := make_car(parent, car_id, asset_id, slug, paint_index, position, yaw_radians)
	if not bool(car.get("ok", false)):
		return car
	var configured := controller.configure_car(car_id, car["intact"] as MeshInstance3D, asset_id)
	if not bool(configured.get("ok", false)):
		(car["root"] as Node3D).free()
		return configured
	car["configuration"] = configured
	return car


static func vector_close(left: Vector3, right: Vector3, tolerance: float = 0.00001) -> bool:
	return (left - right).length() <= tolerance


static func transform_close(left: Transform3D, right: Transform3D, tolerance: float = 0.00001) -> bool:
	return vector_close(left.origin, right.origin, tolerance) and left.basis.is_equal_approx(right.basis)


static func source_hashes() -> Dictionary:
	return {
		"controller": _hash("res://src/presentation/cosmetic_damage_controller.gd"),
		"reducer": _hash("res://src/presentation/cosmetic_damage_state.gd"),
		"impact_event": _hash("res://src/simulation/impact_event.gd"),
		"support": _hash("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd"),
		"checks": _hash("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_checks.gd"),
		"entry": _hash("res://tools/cosmetic_damage_visual_lab/validate_cosmetic_damage_visual_lab.gd"),
		"render": _hash("res://tools/cosmetic_damage_visual_lab/render_cosmetic_damage_proof.gd"),
		"cosmetic_manifest": _hash(MANIFEST_PATH),
	}


static func _body_material(mesh: ArrayMesh) -> Material:
	for surface in range(mesh.get_surface_count()):
		if mesh.surface_get_name(surface) == "body":
			return mesh.surface_get_material(surface)
	return null


static func _vector_from_array(value: Variant) -> Vector3:
	if not value is Array or value.size() != 3:
		return Vector3.ZERO
	return Vector3(float(value[0]), float(value[1]), float(value[2]))


static func _hash(path: String) -> String:
	return "sha256:" + FileAccess.get_sha256(path) if FileAccess.file_exists(path) else "missing"
