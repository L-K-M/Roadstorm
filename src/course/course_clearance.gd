class_name CourseClearance
extends RefCounted

## Pure car/grid clearance envelopes over a committed course scene description.
##
## This is the M2.7 car-envelope companion to CourseValidator. It consumes the
## CourseProgress output and element bounds already owned by CourseSceneBaker;
## it does not rebuild the route, scene or physics. Every actual car recipe is
## checked independently at every start-grid slot, reset anchor and ordered gate.
##
## Footprints are the four ground corners of the declared rounded-box envelope,
## posed in the transported road basis. Grid/anchor corners must fit inside the
## road width plus runoff_m on both sides and leave the documented minimum
## edge clearance (0.5 m). Gate corners must fit the gate's road-width-plus-runoff
## corridor with clearance_margin_m. A gate is a lateral corridor at its
## transported pose, not a new obstacle or physics body. This is a static pose
## envelope, not a swept-curvature or dynamic handling proof.
## Anchor recovery direction must be "backward" with a positive backward search.
##
## Authored tree, cliff and sign element LOD0 geometry is screened against
## transported road corridor boxes. Coarse instance bounds are refined to a
## 13-axis triangle/box test, and route-wide meshes are screened per triangle.
## Shoulders, terrain, barriers, bridge decks/piers and tunnel shells are not
## scenery obstructions. Scenery uses the road width (not runoff) and a vertical
## driving volume from 0.5 m below to 3 m above the road plane.
##
## Output is deterministic. Success returns ok=true and a Clearance report;
## clearance findings return ok=false while retaining the complete report. Bad
## inputs are refused with stable refusal codes and clearance:null.

const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")
const RESULT_SCHEMA := "roadstorm.course_clearance.v1"
const SCENE_SCHEMA := CourseSceneBaker.RESULT_SCHEMA
const TOLERANCE_M := 1.0e-6

const DEFAULT_RUNOFF_M := 2.0
const DEFAULT_CLEARANCE_MARGIN_M := 1.0
const OPTION_RUNOFF_M := "runoff_m"
const OPTION_CLEARANCE_MARGIN_M := "clearance_margin_m"
## Static negative-control seam. Keys are anchor_index; values replace only the
## recovery_direction and search_backward_m fields of the consumed anchor copy.
const OPTION_ANCHOR_RECOVERY_OVERRIDES := "anchor_recovery_overrides"
const OPTION_KEYS: Array = [
	OPTION_RUNOFF_M,
	OPTION_CLEARANCE_MARGIN_M,
	OPTION_ANCHOR_RECOVERY_OVERRIDES,
]
const SCENERY_KEYS: Array = ["tree", "cliff", "sign"]
const ENVELOPE_KEYS: Array = ["length", "width", "height"]

const CHECK_GRID := "grid_footprint"
const CHECK_ANCHOR_FIT := "anchor_footprint"
const CHECK_ANCHOR_RECOVERY := "anchor_recovery"
const CHECK_GATE := "gate_corridor"
const CHECK_SCENERY := "scenery_bounds"
const FINDING_GRID_OUTSIDE_CORRIDOR := "grid_outside_corridor"
const FINDING_GRID_EDGE_CLEARANCE := "grid_edge_clearance"
const FINDING_GRID_OFF_TABLE := "grid_off_table"
const FINDING_ANCHOR_OUTSIDE_CORRIDOR := "anchor_outside_corridor"
const FINDING_ANCHOR_EDGE_CLEARANCE := "anchor_edge_clearance"
const FINDING_ANCHOR_RECOVERY_DIRECTION := "anchor_recovery_direction"
const FINDING_ANCHOR_RECOVERY_SEARCH := "anchor_recovery_search"
const FINDING_GATE_OUTSIDE_CORRIDOR := "gate_outside_corridor"
const FINDING_GATE_EDGE_CLEARANCE := "gate_edge_clearance"
const FINDING_SCENERY_INTRUSION := "scenery_intrusion"

const POLICY := (
	"declared rounded-box ground corners at transported grid, anchor and gate "
	+ "poses fit road width plus runoff with documented edge clearance; gates "
	+ "use clearance_margin_m; anchors recover backward with positive search; "
	+ "tree/cliff/sign LOD0 triangles do not intersect sampled transported road "
	+ "corridor boxes"
)

enum Refusal {
	NONE = 0,
	BAD_SCENE = 1,
	SCENE_INCONSISTENT = 2,
	BAD_CARS = 3,
	BAD_OPTIONS = 4,
}
const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_SCENE: "bad_scene",
	Refusal.SCENE_INCONSISTENT: "scene_inconsistent",
	Refusal.BAD_CARS: "bad_cars",
	Refusal.BAD_OPTIONS: "bad_options",
}


class Clearance extends RefCounted:
	var _course_id := ""
	var _revision := ""
	var _closed := false
	var _checks: Array[Dictionary] = []
	var _unchecked: Array[String] = []
	var _options: Dictionary = {}

	var schema: String: get = _get_schema
	var course_id: String: get = _get_course_id
	var revision: String: get = _get_revision
	var closed: bool: get = _get_closed
	var checks: Array[Dictionary]: get = _get_checks
	var passed: bool: get = _get_passed
	var check_count: int: get = _get_check_count
	var failure_count: int: get = _get_failure_count
	var unchecked: Array[String]: get = _get_unchecked
	var options: Dictionary: get = _get_options

	static func make(
		p_course_id: String, p_revision: String, p_closed: bool,
		p_checks: Array[Dictionary], p_unchecked: Array[String], p_options: Dictionary
	) -> Clearance:
		var report := Clearance.new()
		report._course_id = p_course_id
		report._revision = p_revision
		report._closed = p_closed
		for check in p_checks:
			report._checks.append(check.duplicate(true))
		report._unchecked = p_unchecked.duplicate()
		report._options = p_options.duplicate(true)
		return report

	func _get_schema() -> String: return RESULT_SCHEMA
	func _get_course_id() -> String: return _course_id
	func _get_revision() -> String: return _revision
	func _get_closed() -> bool: return _closed
	func _get_checks() -> Array[Dictionary]: return _checks.duplicate(true)
	func _get_passed() -> bool: return _failure_count() == 0
	func _get_check_count() -> int: return _checks.size()
	func _get_failure_count() -> int: return _failure_count()
	func _get_unchecked() -> Array[String]: return _unchecked.duplicate()
	func _get_options() -> Dictionary: return _options.duplicate(true)

	func _failure_count() -> int:
		var count := 0
		for check in _checks:
			if not bool(check["pass"]):
				count += 1
		return count

	func _unique_car_count() -> int:
		var ids := {}
		for check in _checks:
			var id := str(check.get("car_id", ""))
			if not id.is_empty():
				ids[id] = true
		return ids.size()

	func summary() -> Dictionary:
		var by_kind := {}
		var by_code := {}
		var failures: Array[Dictionary] = []
		for check in _checks:
			var kind := str(check["kind"])
			var group: Dictionary = by_kind.get(kind, {"checks": 0, "failed": 0})
			group["checks"] += 1
			if not bool(check["pass"]):
				group["failed"] += 1
				by_code[str(check["code"])] = int(by_code.get(str(check["code"]), 0)) + 1
				failures.append(check.duplicate(true))
			by_kind[kind] = group
		return {
			"schema": RESULT_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"pass": passed,
			"check_count": _checks.size(),
			"failure_count": _failure_count(),
			"car_count": _unique_car_count(),
			"by_kind": by_kind,
			"failures_by_code": by_code,
			"failures": failures,
			"unchecked": _unchecked.duplicate(),
			"policy": POLICY,
		}

	func to_dictionary() -> Dictionary:
		return summary().merged({"checks": _get_checks()}, true)


## Cars are recipe dictionaries (committed JSON) or dictionaries with car_id and
## a dimensions dictionary using length_m/width_m/height_m. Duplicate car_ids are
## refused. Each check identifies car_id, slot/anchor/gate index and station.
static func validate(p_scene: Variant, p_cars: Variant, p_options: Variant = {}) -> Dictionary:
	if typeof(p_scene) != TYPE_OBJECT or not (p_scene is CourseSceneBaker.SceneDescription):
		return _refuse(Refusal.BAD_SCENE, "input must be a CourseSceneBaker.SceneDescription")
	var scene: CourseSceneBaker.SceneDescription = p_scene
	if scene.schema != SCENE_SCHEMA or scene.progress == null or scene.strip_bake == null:
		return _refuse(Refusal.SCENE_INCONSISTENT, "scene lacks its schema, progress or strip bake")
	if scene.course_id != scene.progress.course_id or scene.revision != scene.progress.revision \
			or scene.course_id != scene.strip_bake.course_id or scene.revision != scene.strip_bake.revision \
			or scene.closed != scene.progress.closed or scene.closed != scene.strip_bake.closed:
		return _refuse(Refusal.SCENE_INCONSISTENT, "scene, progress and strip identities disagree")
	var cars := _resolve_cars(p_cars)
	if not bool(cars["ok"]):
		return cars["refusal"]
	var options := _resolve_options(p_options)
	if not bool(options["ok"]):
		return options["refusal"]
	var resolved: Dictionary = options["options"]
	var checks: Array[Dictionary] = []
	var progress: CourseSceneBaker.CourseProgress.Progress = scene.progress
	for car in cars["cars"]:
		var car_id := str(car["car_id"])
		var envelope: Dictionary = car["envelope"]
		for slot in progress.start_grid.slots:
			_check_pose(checks, CHECK_GRID, "car/" + car_id, car_id, "slot", slot,
				slot.station_s, slot.width_m, envelope, CourseSceneBaker.CourseProgress.MIN_GRID_EDGE_CLEARANCE_M,
				resolved[OPTION_RUNOFF_M], scene)
		for anchor in progress.reset_anchors:
			_check_pose(checks, CHECK_ANCHOR_FIT, "car/" + car_id, car_id, "anchor", anchor,
				anchor.station_s, anchor.width_m, envelope, CourseSceneBaker.CourseProgress.MIN_ANCHOR_EDGE_CLEARANCE_M,
				resolved[OPTION_RUNOFF_M], scene)
			_check_recovery(checks, anchor, car_id, resolved[OPTION_ANCHOR_RECOVERY_OVERRIDES])
		for gate in progress.gates:
			_check_pose(checks, CHECK_GATE, "car/" + car_id, car_id, "gate", gate,
				gate.station_s, gate.width_m, envelope,
				resolved[OPTION_CLEARANCE_MARGIN_M], resolved[OPTION_RUNOFF_M], scene)
	for key in SCENERY_KEYS:
		var element: CourseSceneBaker.CourseGeneratorElement = scene.elements.get(key)
		if element == null:
			continue
		var bounds := element.bounds_for_lod(0)
		checks.append(_scenery_check(key, bounds, scene, resolved[OPTION_RUNOFF_M]))
	var report := Clearance.make(scene.course_id, scene.revision, scene.closed, checks,
		[
			"static clearance only: live car occupancy and runtime recovery search are not evaluated",
			"scenery uses triangle/refined bounds and sampled road boxes; between-sample gaps and vertical limits remain approximations",
			"tunnel, bridge and barrier geometry is outside this scenery check",
			"ordered gate spacing, runoff after finish and course rhythm remain CourseValidator/M2.7 concerns",
		], resolved)
	return {
		"ok": report.passed,
		"code": Refusal.NONE,
		"code_name": "none" if report.passed else "clearance_failed",
		"error": "" if report.passed else "one or more car/grid clearance checks failed",
		"diagnostic": report.summary(),
		"clearance": report,
	}


static func _check_pose(
	p_checks: Array[Dictionary], p_kind: String, p_group: String, p_car_id: String,
	p_target_kind: String, p_pose: Variant, p_station: float, p_width: float,
	p_envelope: Dictionary, p_clearance: float, p_runoff: float, p_scene: Variant
) -> void:
	var kind := "car/" + p_kind
	var base := {
		"kind": kind, "group": p_group, "car_id": p_car_id,
		"target_kind": p_target_kind, "target_index": int(p_pose.slot_index if p_target_kind == "slot" else (p_pose.anchor_index if p_target_kind == "anchor" else p_pose.gate_index)),
		"station_s": p_station,
	}
	var half_width := float(p_width) * 0.5
	var half_length := float(p_envelope["length"]) * 0.5
	var half_car_width := float(p_envelope["width"]) * 0.5
	var maximum_lateral := 0.0
	var minimum_edge := INF
	for lateral_sign in [-1.0, 1.0]:
		for longitudinal_sign in [-1.0, 1.0]:
			var lateral: float = lateral_sign * half_car_width
			var corner: Vector3 = (
				(p_pose.position as Vector3)
				+ (p_pose.right as Vector3) * lateral
				+ (p_pose.forward as Vector3) * (longitudinal_sign * half_length)
			)
			var road_lateral: float = (corner - (p_pose.position as Vector3)).dot(p_pose.right as Vector3)
			maximum_lateral = maxf(maximum_lateral, absf(road_lateral))
			minimum_edge = minf(minimum_edge, half_width - absf(road_lateral))
	var outside := maximum_lateral > half_width + p_runoff + TOLERANCE_M
	var edge_short := minimum_edge < p_clearance - TOLERANCE_M
	var off_table := p_target_kind == "slot" and not bool(p_pose.on_table)
	var code := p_kind.to_lower()
	if off_table:
		code = FINDING_GRID_OFF_TABLE
	elif outside:
		code = FINDING_GRID_OUTSIDE_CORRIDOR if p_kind == CHECK_GRID else (FINDING_ANCHOR_OUTSIDE_CORRIDOR if p_kind == CHECK_ANCHOR_FIT else FINDING_GATE_OUTSIDE_CORRIDOR)
	elif edge_short:
		code = FINDING_GRID_EDGE_CLEARANCE if p_kind == CHECK_GRID else (FINDING_ANCHOR_EDGE_CLEARANCE if p_kind == CHECK_ANCHOR_FIT else FINDING_GATE_EDGE_CLEARANCE)
	base.merge({
		"pass": not outside and not edge_short and not off_table,
		"code": code,
		"road_width_m": p_width, "runoff_m": p_runoff,
		"car_half_width_m": half_car_width, "required_edge_clearance_m": p_clearance,
		"minimum_edge_clearance_m": minimum_edge, "on_table": not off_table,
	}, true)
	p_checks.append(base)


static func _check_recovery(
	p_checks: Array[Dictionary], p_anchor: Variant, p_car_id: String, p_overrides: Dictionary
) -> void:
	var direction: String = p_anchor.recovery_direction
	var search: float = p_anchor.search_backward_m
	if p_overrides.has(p_anchor.anchor_index):
		var override: Dictionary = p_overrides[p_anchor.anchor_index]
		direction = str(override.get("recovery_direction", direction))
		search = float(override.get("search_backward_m", search))
	var passed := direction == "backward" and is_finite(search) and search > 0.0
	p_checks.append({
		"kind": "car/" + CHECK_ANCHOR_RECOVERY, "group": "car/" + p_car_id, "car_id": p_car_id,
		"target_kind": "anchor", "target_index": p_anchor.anchor_index,
		"station_s": p_anchor.station_s, "pass": passed,
		"code": FINDING_ANCHOR_RECOVERY_DIRECTION if direction != "backward" else FINDING_ANCHOR_RECOVERY_SEARCH,
		"recovery_direction": direction, "search_backward_m": search,
	})


static func _scenery_check(
	p_key: String, p_bounds: AABB, p_scene: Variant, p_runoff: float
) -> Dictionary:
	var corridor := AABB()
	var has_corridor := false
	var first_station := -1.0
	# Strip chunk meshes are world-space. Their AABBs already include the
	# banked/graded road edges; expand horizontally by the configured runoff.
	# Each instance is screened separately so distant pieces of a route-wide
	# element cannot form one enormous false-positive aggregate bound.
	for chunk in p_scene.strip_bake.chunks:
		var box: AABB = (chunk as CourseSceneBaker.RoadStripBaker.Chunk).mesh.get_aabb()
		box.position.x -= p_runoff
		box.position.z -= p_runoff
		box.size.x += p_runoff * 2.0
		box.size.z += p_runoff * 2.0
		corridor = box if not has_corridor else corridor.merge(box)
		has_corridor = true
		if first_station < 0.0:
			first_station = float((chunk as CourseSceneBaker.RoadStripBaker.Chunk).s_start)
	var intersects := false
	var instance_count := 0
	var checked_instances := 0
	var mesh: CourseSceneBaker.CourseGeneratorMesh = p_scene.elements[p_key].lod(0)
	var samples: Array = p_scene.progress.progress_samples
	if mesh != null:
		for instance_index in range(p_scene.elements[p_key].instance_count):
			instance_count += 1
			var transform: Transform3D = p_scene.elements[p_key].instance(instance_index)["transform"]
			var instance_bounds: AABB = transform * mesh.bounds
			# Route-wide cliff meshes have one identity instance. Their aggregate
			# bound is not a local obstacle, so screen their baked triangles.
			if instance_bounds.size.length() > 20.0:
				if _mesh_corridor_hit(mesh, transform, samples, p_runoff):
					intersects = true
				break
			var radius := instance_bounds.size.length() * 0.5
			for sample in samples:
				var center: Vector3 = sample.position
				# Cheap world-space rejection before the oriented-box test.
				if center.distance_squared_to(instance_bounds.get_center()) > pow(radius + float(sample.width_m) * 0.5 + p_runoff + 3.0, 2.0):
					continue
				checked_instances += 1
				if _oriented_corridor_hit(instance_bounds, center,
						sample.forward, sample.right, sample.up, float(sample.width_m) * 0.5,
						p_scene.source.sample_spacing_m * 0.5):
					# Refine a coarse instance-box hit against the actual triangles.
					if _mesh_corridor_hit(mesh, transform, samples, p_runoff):
						intersects = true
						break
			if intersects:
				break
	return {
		"kind": CHECK_SCENERY, "group": "scenery/" + p_key, "car_id": "",
		"target_kind": "element", "target_index": -1, "station_s": first_station,
		"pass": not intersects, "code": FINDING_SCENERY_INTRUSION,
		"element_key": p_key, "bounds": _aabb_array(p_bounds),
		"instance_count": instance_count, "oriented_tests": checked_instances,
		"corridor_bounds": _aabb_array(corridor),
	}


## Triangle-level refinement for scenery whose coarse instance bound overlaps.
static func _mesh_corridor_hit(
	p_mesh: CourseSceneBaker.CourseGeneratorMesh, p_transform: Transform3D,
	p_samples: Array, p_runoff: float
) -> bool:
	var vertices := p_mesh.vertices()
	var indices := p_mesh.indices()
	for triangle in range(0, indices.size(), 3):
		var a: Vector3 = p_transform * vertices[indices[triangle]]
		var b: Vector3 = p_transform * vertices[indices[triangle + 1]]
		var c: Vector3 = p_transform * vertices[indices[triangle + 2]]
		for sample in p_samples:
			var center: Vector3 = sample.position
			var reach := maxf(a.distance_to(center), maxf(b.distance_to(center), c.distance_to(center)))
			if reach > float(sample.width_m) * 0.5 + p_runoff + 3.0:
				continue
			if _triangle_box_hit(a, b, c, center, sample.forward, sample.right, sample.up,
					float(sample.width_m) * 0.5, 2.0):
				return true
	return false


## 13-axis separating-axis test for a triangle and a transported corridor box.
static func _triangle_box_hit(
	p_a: Vector3, p_b: Vector3, p_c: Vector3, p_center: Vector3,
	p_forward: Vector3, p_right: Vector3, p_up: Vector3,
	p_half_width: float, p_half_length: float
) -> bool:
	var box_center := p_center + p_up * 1.25
	var box_half := Vector3(p_half_width, 1.75, p_half_length)
	var axes: Array[Vector3] = [p_right, p_up, p_forward]
	var ab := p_b - p_a
	var bc := p_c - p_b
	var ca := p_a - p_c
	var normal := ab.cross(bc)
	if normal.length_squared() < 1.0e-12:
		return false
	axes.append(normal.normalized())
	for edge in [ab, bc, ca]:
		for box_axis in [p_right, p_up, p_forward]:
			var axis: Vector3 = edge.cross(box_axis)
			if axis.length_squared() > 1.0e-12:
				axes.append(axis.normalized())
	var box_corners: Array[Vector3] = []
	for x in [-1.0, 1.0]:
		for y in [-1.0, 1.0]:
			for z in [-1.0, 1.0]:
				box_corners.append(box_center + p_right * (x * box_half.x) + p_up * (y * box_half.y) + p_forward * (z * box_half.z))
	for axis in axes:
		var tri_min := minf(p_a.dot(axis), minf(p_b.dot(axis), p_c.dot(axis)))
		var tri_max := maxf(p_a.dot(axis), maxf(p_b.dot(axis), p_c.dot(axis)))
		var box_min := INF
		var box_max := -INF
		for corner in box_corners:
			var projection := corner.dot(axis)
			box_min = minf(box_min, projection)
			box_max = maxf(box_max, projection)
		if tri_max < box_min - 1.0e-6 or box_max < tri_min - 1.0e-6:
			return false
	return true


## Separating-axis test between a world AABB (expressed in its own instance
## basis) and a transported road corridor box [-half_width,half_width] x
## [-0.5,3] up x [-half_length,half_length]. Testing corners in both directions
## handles the general box/box intersection without triangle queries.
static func _oriented_corridor_hit(
	p_bounds: AABB, p_center: Vector3,
	p_forward: Vector3, p_right: Vector3, p_up: Vector3,
	p_half_width: float, p_half_length: float
) -> bool:
	var box_center := p_bounds.get_center()
	var box_half := p_bounds.size * 0.5
	for x in [-1.0, 1.0]:
		for y in [-1.0, 1.0]:
			for z in [-1.0, 1.0]:
				var world: Vector3 = box_center + Vector3(x, y, z) * box_half
				var delta: Vector3 = world - p_center
				var local := Vector3(delta.dot(p_right), delta.dot(p_up), delta.dot(p_forward))
				if absf(local.x) <= p_half_width and local.y >= -0.5 and local.y <= 3.0 and absf(local.z) <= p_half_length:
					return true
	for x in [-p_half_width, p_half_width]:
		for y in [-0.5, 3.0]:
			for z in [-p_half_length, p_half_length]:
				var world: Vector3 = p_center + p_right * x + p_up * y + p_forward * z
				if p_bounds.has_point(world):
					return true
	return false


static func _aabb_array(p_bounds: AABB) -> Array:
	return [p_bounds.position.x, p_bounds.position.y, p_bounds.position.z,
		p_bounds.size.x, p_bounds.size.y, p_bounds.size.z]


static func _resolve_cars(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_ARRAY:
		return _bad_cars("cars must be an array of recipe dictionaries")
	if (p_value as Array).is_empty():
		return _bad_cars("cars must not be empty")
	var cars: Array[Dictionary] = []
	var ids := {}
	for value in p_value:
		if typeof(value) != TYPE_DICTIONARY:
			return _bad_cars("each car must be a dictionary")
		var raw: Dictionary = value
		var car_id := str(raw.get("car_id", ""))
		if car_id.is_empty():
			return _bad_cars("car_id must be non-empty")
		if ids.has(car_id):
			return _bad_cars("duplicate car_id '%s'" % car_id)
		ids[car_id] = true
		var dimensions: Dictionary = raw.get("dimensions", {})
		var envelope := {}
		if dimensions.is_empty():
			for short in ENVELOPE_KEYS:
				envelope[short] = raw.get(short)
		else:
			for short in ENVELOPE_KEYS:
				envelope[short] = dimensions.get(short + "_m")
		for short in ENVELOPE_KEYS:
			var number: Variant = envelope[short]
			if (typeof(number) != TYPE_INT and typeof(number) != TYPE_FLOAT) or not is_finite(float(number)) or float(number) <= 0.0:
				return _bad_cars("car '%s' has invalid %s" % [car_id, short])
			envelope[short] = float(number)
		cars.append({"car_id": car_id, "envelope": envelope})
	return {"ok": true, "cars": cars}


static func _bad_cars(p_error: String) -> Dictionary:
	return {"ok": false, "refusal": _refuse(Refusal.BAD_CARS, p_error)}


static func _resolve_options(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_DICTIONARY:
		return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, "options must be a dictionary")}
	for key in p_value:
		if not OPTION_KEYS.has(key):
			return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, "unknown option '%s'" % str(key))}
	var resolved := {
		OPTION_RUNOFF_M: DEFAULT_RUNOFF_M,
		OPTION_CLEARANCE_MARGIN_M: DEFAULT_CLEARANCE_MARGIN_M,
		OPTION_ANCHOR_RECOVERY_OVERRIDES: {},
	}
	for key in [OPTION_RUNOFF_M, OPTION_CLEARANCE_MARGIN_M]:
		if not p_value.has(key):
			continue
		var number: Variant = p_value[key]
		if (typeof(number) != TYPE_INT and typeof(number) != TYPE_FLOAT) or not is_finite(float(number)) or float(number) < 0.0:
			return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, "%s must be non-negative and finite" % key)}
		resolved[key] = float(number)
	if p_value.has(OPTION_ANCHOR_RECOVERY_OVERRIDES):
		var overrides: Variant = p_value[OPTION_ANCHOR_RECOVERY_OVERRIDES]
		if typeof(overrides) != TYPE_DICTIONARY:
			return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, "anchor recovery overrides must be a dictionary")}
		for key in overrides:
			if typeof(key) != TYPE_INT or typeof(overrides[key]) != TYPE_DICTIONARY:
				return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, "invalid anchor recovery override")}
			var override: Dictionary = overrides[key]
			for field in override:
				if field != "recovery_direction" and field != "search_backward_m":
					return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, "unknown anchor override field")}
		resolved[OPTION_ANCHOR_RECOVERY_OVERRIDES] = (overrides as Dictionary).duplicate(true)
	return {"ok": true, "options": resolved}


static func _refuse(p_code: Refusal, p_error: String) -> Dictionary:
	return {
		"ok": false, "code": p_code,
		"code_name": str(REFUSAL_NAMES[p_code]), "error": p_error,
		"diagnostic": {}, "clearance": null,
	}
