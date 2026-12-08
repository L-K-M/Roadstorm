extends SceneTree
## ci-timeout: 300
## Course scenery fit (docs/evidence/scenery-fit-20261207.md), built as the
## horizon test builds it: 8 m frames, the baked description, the course look
## and the authored landmarks.
##
## 1. Bridges, every course: terrain ribbon vertices at stations strictly
##    inside a bridge run lie on the plane the piers stand on, and every cliff
##    face base inside a run reaches `depth_m` below that plane.
## 2. Riviera, one sea: the horizon sea, every water-coloured upward face of
##    the beach, marina and sea vista, and the sailboats' waterline share one
##    level; the beach sand and the marina quay reach below it and the moored
##    hulls straddle it.
## 3. Metro Sunset: seaward of the container docks the visible ground (land
##    or water) stays within DOCKS_LEVEL_M of the docks' road datum.
##
## Headless; the windowed captures are in the evidence. Pass
## `-- inject-failure` to prove a failing check exits nonzero.

const Common := preload("res://tools/course_look_lab/course_look_lab_common.gd")
const Checks := preload("res://tools/course_landmarks_common/horizon_checks.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const CourseLook := preload("res://src/course/course_look.gd")
const CourseHorizon := preload("res://src/course/course_horizon.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const RivieraGeometry := preload("res://src/course/riviera_landmark_geometry.gd")
const MetroGeometry := preload("res://src/course/metro_landmark_geometry.gd")

const SCENERY_DIR := "res://content/courses/scenery/"
const TOLERANCE_M := 0.01
## Rows within this of a run end are abutments and stay with the road.
const ABUTMENT_MARGIN_M := 0.5
const RIVIERA_WATER_IDS: Array = ["riviera.lm.beach", "riviera.lm.marina", "riviera.lm.sea_vista"]
## Every albedo a Riviera landmark has drawn water with: the shared sea
## palette and the marina basin's former colour.
const RIVIERA_WATER_COLORS: Array = [RivieraGeometry.SHALLOWS, RivieraGeometry.SEA, RivieraGeometry.DEEP_SEA, Color("#366b81")]
const SAILBOATS_ID := "riviera.sp.offshore_sailboats"
const DOCKS_ID := "metro_sunset.lm.container_cranes"
const DOCKS_LEVEL_M := 3.0
## Seaward probe distances past the docks footprint's far edge.
const DOCKS_PROBES_M: Array = [20.0, 60.0, 100.0, 140.0]
const UPWARD_NORMAL_Y := 0.3
const MIN_CHECKS := 20

var _checks := 0
var _failures: Array[String] = []
var _report := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for course_id in Common.COURSE_IDS:
		_check_bridges(course_id)
	_check_riviera()
	_check_metro()
	if OS.get_cmdline_user_args().has("inject-failure"):
		_check(false, "deliberate failure probe")
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("COURSE_SCENERY_FIT ", JSON.stringify({"pass": passed, "checks": _checks, "failed": _failures.size(),
		"report": _report, "failures": _failures.slice(0, 40)}))
	quit(0 if passed else 1)


func _check(p_condition: bool, p_message: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_message)


func _check_bridges(p_course_id: String) -> void:
	var course := Common.build_course(p_course_id)
	_check(bool(course["ok"]), "%s builds: %s" % [p_course_id, str(course.get("error", ""))])
	if not bool(course["ok"]):
		return
	var scene: CourseSceneBaker.SceneDescription = course["scene"]
	var bridge: Dictionary = scene.generator_results["bridge"]["bridge"].summary()
	var ground := float(bridge["terrain_reference_y_m"])
	var spans: Array = bridge["spans"]
	var record := {"bridge_runs": spans.size()}
	_report[p_course_id] = record
	if spans.is_empty():
		return
	var ribbon := _inside_heights(scene.elements[CourseSceneBaker.ELEMENT_KEY_TERRAIN].lod(0), spans, -1.0)
	_check(int(ribbon["count"]) > 0 and float(ribbon["highest"]) <= ground + TOLERANCE_M,
		"%s: terrain ribbon on the ground under bridge runs (%d vertices, highest %.2f m over the %.2f m plane)" % [
			p_course_id, int(ribbon["count"]), float(ribbon["highest"]) - ground, ground])
	record["ribbon_vertices_inside"] = ribbon["count"]
	record["ribbon_highest_above_ground_m"] = snappedf(float(ribbon["highest"]) - ground, 0.001)
	var cliff_element: Variant = scene.elements.get("cliff")
	if cliff_element == null:
		return
	var cliff: Dictionary = scene.generator_results["cliff"]["cliff"].summary()
	var bases := _inside_heights(cliff_element.lod(0), spans, 0.25)
	if int(bases["count"]) == 0:
		return
	var floor_y := ground - float(cliff["depth_m"])
	_check(float(bases["highest"]) <= floor_y + TOLERANCE_M,
		"%s: cliff bases reach %.1f m under the ground beside bridge runs (%d bases, highest %.2f m over that)" % [
			p_course_id, float(cliff["depth_m"]), int(bases["count"]), float(bases["highest"]) - floor_y])
	record["cliff_bases_inside"] = bases["count"]
	record["cliff_base_highest_above_floor_m"] = snappedf(float(bases["highest"]) - floor_y, 0.001)


## Count and highest y of the vertices whose UV station lies strictly inside
## a bridge run, optionally only those with UV x under `p_max_u`.
func _inside_heights(p_mesh: Variant, p_spans: Array, p_max_u: float) -> Dictionary:
	var vertices: PackedVector3Array = p_mesh.vertices()
	var uvs: PackedVector2Array = p_mesh.uvs()
	var count := 0
	var highest := -INF
	for index in vertices.size():
		var uv := uvs[index]
		if p_max_u >= 0.0 and uv.x > p_max_u:
			continue
		for span: Dictionary in p_spans:
			if uv.y > float(span["start_s"]) + ABUTMENT_MARGIN_M and uv.y < float(span["end_s"]) - ABUTMENT_MARGIN_M:
				count += 1
				highest = maxf(highest, vertices[index].y)
				break
	return {"count": count, "highest": highest}


func _check_riviera() -> void:
	var built := _build_with_horizon("course.riviera_run")
	_check(bool(built["ok"]), "Riviera horizon builds: " + str(built.get("error", "")))
	if not bool(built["ok"]):
		return
	var horizon: Node3D = built["horizon"]
	var landmarks: Node3D = built["landmarks"]
	var record := {}
	var sea := Checks.HeightField.new(horizon.get_node_or_null("Sea") as MeshInstance3D)
	_check(not sea.vertices.is_empty(), "Riviera: horizon sea exists")
	if sea.vertices.is_empty():
		_free(built)
		return
	var level := sea.vertices[0].y
	var levels := {"horizon_sea": level}
	for landmark_id: String in RIVIERA_WATER_IDS:
		var group := _group(landmarks, landmark_id)
		_check(group != null, "Riviera: %s built" % landmark_id)
		if group == null:
			continue
		for y: float in _upward_levels(group, RIVIERA_WATER_COLORS):
			levels["%s water" % landmark_id] = y
	var waterline := _sailboat_waterline(built)
	_check(not is_nan(waterline), "Riviera: sailboats report a waterline")
	levels["sailboats"] = waterline
	var spread := 0.0
	for key: String in levels:
		spread = maxf(spread, absf(float(levels[key]) - level))
	_check(spread <= TOLERANCE_M, "Riviera: one water level (%s)" % str(levels))
	record["levels"] = levels
	record["level_spread_m"] = snappedf(spread, 0.001)

	var beach := _group(landmarks, "riviera.lm.beach")
	if beach != null:
		var sand := _upward_range(beach, [RivieraGeometry.SAND, RivieraGeometry.WET_SAND])
		_check(sand.x < level - TOLERANCE_M and sand.y > level, "Riviera: beach sand runs down into the sea (sand %s, sea %.2f)" % [str(sand), level])
		record["beach_sand_y"] = [snappedf(sand.x, 0.001), snappedf(sand.y, 0.001)]
	var marina := _group(landmarks, "riviera.lm.marina")
	if marina != null:
		var quay := _vertex_range(marina, [Landmarks.STONE])
		var hulls := _vertex_range(marina, [Landmarks.CORAL])
		_check(quay.x < level and quay.y > level, "Riviera: marina quay stands from under the sea (%s, sea %.2f)" % [str(quay), level])
		_check(hulls.x < level and hulls.y > level, "Riviera: moored hulls float in the sea (%s, sea %.2f)" % [str(hulls), level])
		record["marina_quay_y"] = [snappedf(quay.x, 0.001), snappedf(quay.y, 0.001)]
		record["marina_hull_y"] = [snappedf(hulls.x, 0.001), snappedf(hulls.y, 0.001)]
	_report["riviera_sea"] = record
	_free(built)


func _check_metro() -> void:
	var built := _build_with_horizon("course.metro_sunset")
	_check(bool(built["ok"]), "Metro horizon builds: " + str(built.get("error", "")))
	if not bool(built["ok"]):
		return
	var horizon: Node3D = built["horizon"]
	var docks := _group(built["landmarks"], DOCKS_ID)
	_check(docks != null, "Metro: container docks built")
	if docks == null:
		_free(built)
		return
	var datum := docks.transform.origin.y
	var land := Checks.HeightField.new(horizon.get_node_or_null("Land") as MeshInstance3D)
	var sea := Checks.HeightField.new(horizon.get_node_or_null("Sea") as MeshInstance3D)
	var footprint := _authored_footprint("metro_sunset", DOCKS_ID)
	var half_across := float(footprint.get("across_m", 0.0)) * 0.5
	var half_along := float(footprint.get("along_m", 0.0)) * 0.5
	_check(half_across > 0.0 and half_along > 0.0, "Metro: docks footprint authored")
	var pose := docks.transform.orthonormalized()
	var worst := 0.0
	var samples := 0
	var wet := 0
	for out: float in DOCKS_PROBES_M:
		for fraction in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			# Local +X faces the road, so seaward is -X.
			var point := pose * Vector3(-half_across - out, 0.0, half_along * fraction)
			var ground := land.height(point.x, point.z)
			var water := NAN if sea.vertices.is_empty() else sea.height(point.x, point.z)
			var surface := ground if is_nan(water) else (water if is_nan(ground) else maxf(ground, water))
			samples += 1
			if not is_nan(water) and (is_nan(ground) or water >= ground):
				wet += 1
			worst = maxf(worst, INF if is_nan(surface) else absf(surface - datum))
	_check(worst <= DOCKS_LEVEL_M, "Metro: ground or water seaward of the docks within %.1f m of their %.2f m datum (worst %.2f m)" % [
		DOCKS_LEVEL_M, datum, worst])
	var record := {"datum_y": snappedf(datum, 0.001), "samples": samples, "wet_samples": wet, "worst_offset_m": snappedf(worst, 0.001)}
	if not sea.vertices.is_empty():
		var level := sea.vertices[0].y
		var quay := _vertex_range(docks, [MetroGeometry.CONCRETE])
		var hull := _vertex_range(docks, [MetroGeometry.DEEP_VIOLET])
		_check(quay.x < level and quay.y > level, "Metro: the quay wall stands from under the harbour water (%s, water %.2f)" % [str(quay), level])
		_check(hull.x < level and hull.y > level, "Metro: the ship's hull floats in the harbour water (%s, water %.2f)" % [str(hull), level])
		record["water_y"] = snappedf(level, 0.001)
	else:
		_check(false, "Metro: harbour water exists")
	_report["metro_docks"] = record
	_free(built)


func _build_with_horizon(p_course_id: String) -> Dictionary:
	var course := Common.build_course(p_course_id)
	if not bool(course["ok"]):
		return {"ok": false, "error": str(course["error"])}
	var entry := Common.catalog_entry(p_course_id)
	var parsed := RoadSource.parse_json(FileAccess.get_file_as_string("res://" + str(entry["source_path"])))
	var text := FileAccess.get_file_as_string(SCENERY_DIR + p_course_id.trim_prefix("course.") + ".json")
	var landmarks := Landmarks.build_for_course(text, parsed["document"])
	if not bool(landmarks["ok"]):
		return {"ok": false, "error": "landmarks: " + str(landmarks["error"])}
	var look := CourseLook.load_look(p_course_id)
	var horizon := CourseHorizon.build(course["table"], course["scene"], look["look"], landmarks["root"])
	if not bool(horizon["ok"]):
		(landmarks["root"] as Node).free()
		return {"ok": false, "error": str(horizon["error"])}
	return {"ok": true, "horizon": horizon["root"], "landmarks": landmarks["root"], "landmark_build": landmarks}


func _free(p_built: Dictionary) -> void:
	(p_built["horizon"] as Node).free()
	(p_built["landmarks"] as Node).free()


func _sailboat_waterline(p_built: Dictionary) -> float:
	var landmarks: Dictionary = p_built["landmark_build"]
	var view := RivieraSpectacles.build(landmarks["resolution"], landmarks["frame_table"], landmarks["recipe_spectacles"])
	if not bool(view["ok"]):
		return NAN
	var waterline := NAN
	for record: Dictionary in view["summary"]["spectacles"]:
		if str(record["spectacle_id"]) == SAILBOATS_ID:
			waterline = float(record["waterline_y"])
	(view["root"] as Node).free()
	return waterline


func _group(p_root: Node3D, p_id: String) -> Node3D:
	for child in p_root.get_children():
		if child is Node3D and str(child.get_meta(&"authored_landmark_id", "")) == p_id:
			return child
	return null


## World corners of the triangles of a landmark group's surfaces drawn in
## one of `p_colors`, with their world normals.
func _triangles(p_group: Node3D, p_colors: Array) -> Dictionary:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	for node in p_group.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		var to_world := p_group.transform * instance.transform
		for surface in instance.mesh.get_surface_count():
			var material := instance.mesh.surface_get_material(surface) as StandardMaterial3D
			if material == null:
				material = instance.material_override as StandardMaterial3D
			if material == null or not p_colors.has(material.albedo_color):
				continue
			var arrays := instance.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var vertex_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if indices.is_empty():
				indices = PackedInt32Array(range(vertices.size()))
			for index in indices:
				points.append(to_world * vertices[index])
				normals.append((to_world.basis * vertex_normals[index]).normalized())
	return {"points": points, "normals": normals}


## Upward faces (every corner normal at least UPWARD_NORMAL_Y up) drawn in
## `p_colors`, as flat triangle corner lists.
func _upward(p_group: Node3D, p_colors: Array) -> PackedVector3Array:
	var triangles := _triangles(p_group, p_colors)
	var points: PackedVector3Array = triangles["points"]
	var normals: PackedVector3Array = triangles["normals"]
	var out := PackedVector3Array()
	for start in range(0, points.size(), 3):
		if normals[start].y >= UPWARD_NORMAL_Y and normals[start + 1].y >= UPWARD_NORMAL_Y and normals[start + 2].y >= UPWARD_NORMAL_Y:
			out.append_array(points.slice(start, start + 3))
	return out


## Distinct heights (to the centimetre) of flat upward faces drawn in `p_colors`.
func _upward_levels(p_group: Node3D, p_colors: Array) -> Array:
	var levels := {}
	var faces := _upward(p_group, p_colors)
	for start in range(0, faces.size(), 3):
		var low := minf(faces[start].y, minf(faces[start + 1].y, faces[start + 2].y))
		var high := maxf(faces[start].y, maxf(faces[start + 1].y, faces[start + 2].y))
		if high - low < TOLERANCE_M:
			levels[snappedf(high, TOLERANCE_M)] = true
	return levels.keys()


## Lowest and highest point of the upward faces drawn in `p_colors`.
func _upward_range(p_group: Node3D, p_colors: Array) -> Vector2:
	var low := INF
	var high := -INF
	for point in _upward(p_group, p_colors):
		low = minf(low, point.y)
		high = maxf(high, point.y)
	return Vector2(low, high)


func _vertex_range(p_group: Node3D, p_colors: Array) -> Vector2:
	var low := INF
	var high := -INF
	for vertex: Vector3 in _triangles(p_group, p_colors)["points"]:
		low = minf(low, vertex.y)
		high = maxf(high, vertex.y)
	return Vector2(low, high)


func _authored_footprint(p_slug: String, p_id: String) -> Dictionary:
	var parsed := Scenery.parse_json(FileAccess.get_file_as_string(SCENERY_DIR + p_slug + ".json"))
	for record: Dictionary in parsed["recipe"].to_dictionary()["landmarks"]:
		if str(record["landmark_id"]) == p_id:
			return record["footprint_m"]
	return {}
