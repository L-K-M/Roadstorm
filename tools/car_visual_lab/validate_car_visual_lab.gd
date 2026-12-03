extends SceneTree
## Pinned-Godot headless validation and proof renderer for starter-car visuals.

const ObjContract := preload("res://tools/car_visual_lab/obj_contract.gd")
const ProofRenderer := preload("res://tools/car_visual_lab/proof_renderer.gd")
const EXPECTED_ENGINE := "4.7.2.stable.official.ed1daf0bf"
const SUMMARY_SCHEMA := "roadstorm.starter_car_visual_lab.summary.v1"
const MATERIALS := ["body", "glass", "tire", "trim"]
const VIEWS := [
	{"name": "front_three_quarter", "eye": Vector3(-4.8, 2.6, -5.5), "target": Vector3(0.0, 0.65, 0.0)},
	{"name": "side", "eye": Vector3(-6.2, 1.8, 0.0), "target": Vector3(0.0, 0.65, 0.0)},
	{"name": "rear_three_quarter", "eye": Vector3(4.8, 2.6, 5.5), "target": Vector3(0.0, 0.65, 0.0)},
	{"name": "top", "eye": Vector3(0.0, 7.0, 0.001), "target": Vector3(0.0, 0.0, 0.0)},
]

var _checks := 0
var _failed := 0
var _cases: Array[Dictionary] = []
var _proof_records: Array[Dictionary] = []
var _summary_out := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var proof_dir := "work/car_visual_lab/proof"
	var arguments := OS.get_cmdline_user_args()
	var argument_index := 0
	while argument_index < arguments.size():
		var argument := arguments[argument_index]
		if argument == "--proof-dir" and argument_index + 1 < arguments.size():
			proof_dir = arguments[argument_index + 1]
			argument_index += 1
		elif argument.begins_with("--proof-dir="):
			proof_dir = argument.trim_prefix("--proof-dir=")
		elif argument == "--summary-out" and argument_index + 1 < arguments.size():
			_summary_out = arguments[argument_index + 1]
			argument_index += 1
		elif argument.begins_with("--summary-out="):
			_summary_out = argument.trim_prefix("--summary-out=")
		argument_index += 1
	var version := Engine.get_version_info()
	_check(version.get("major", 0) == 4 and version.get("minor", 0) == 7 and version.get("patch", 0) == 2 and version.get("status", "") == "stable" and str(version.get("hash", "")).begins_with("ed1daf0bf"), "pinned Godot version")
	if DirAccess.make_dir_recursive_absolute(proof_dir) != OK:
		_check(false, "proof directory can be created")
		_finish()
		return

	var manifest := _read_json("res://assets/cars/starter/manifest.json")
	if manifest.is_empty():
		_finish()
		return
	_check(manifest.get("schema_version", "") == "roadstorm.starter_car_visual_manifest.v1", "manifest schema")
	_check(manifest.get("origin", "") == "llm_script_generated", "manifest origin")
	_check(manifest.get("provenance", {}).get("external_creative_inputs", []) == [], "manifest has no external creative inputs")
	_check(manifest.get("review", {}).get("visual", "") == "pending_coordinator_review", "manifest does not claim visual approval")
	_check(manifest.get("review", {}).get("release_inclusion", true) == false, "manifest does not claim release inclusion")
	var generator: Dictionary = manifest.get("generator", {})
	_check(generator.get("path", "") == "tools/car_visual_lab/generate.py", "manifest generator path")
	_check(generator.get("sha256", "") == _hash("res://tools/car_visual_lab/generate.py"), "generator source hash")

	var cars: Array = manifest.get("cars", [])
	_check(cars.size() == 12, "twelve playable car candidates")
	var imported_by_car := {}
	var contact_images: Array[Image] = []
	var car_order: Array[String] = []
	var tolerance := float(manifest.get("cars", [{}])[0].get("bounds_tolerance_m", -1.0)) if not cars.is_empty() else -1.0
	_check(is_equal_approx(tolerance, 0.01), "documented bounds tolerance is 0.01 m")
	for car_value in cars:
		var car: Dictionary = car_value
		var case_checks_before := _checks
		var case_failures_before := _failed
		var car_id := str(car.get("asset_id", ""))
		var display_name := str(car.get("display_name", ""))
		car_order.append(car_id)
		_check(car.get("status", "") == "visual_candidate", display_name + " candidate status")
		var frame: Dictionary = car.get("coordinate_frame", {})
		_check(frame.get("forward", "") == "-Z" and frame.get("up", "") == "+Y" and frame.get("origin", "") == "ground_projection_of_axle_midpoint", display_name + " coordinate frame")
		var handling_record: Dictionary = car.get("handling_recipe", {})
		var visual_record: Dictionary = car.get("visual_recipe", {})
		var handling_path := "res://" + str(handling_record.get("path", ""))
		var visual_path := "res://" + str(visual_record.get("path", ""))
		_check(_hash(handling_path) == str(handling_record.get("sha256", "")), display_name + " handling source hash")
		_check(_hash(visual_path) == str(visual_record.get("sha256", "")), display_name + " visual recipe hash")
		var handling := _read_json(handling_path)
		var visual := _read_json(visual_path)
		if handling.is_empty() or visual.is_empty():
			_cases.append({"name": car_id, "checks": _checks - case_checks_before, "failed": _failed - case_failures_before})
			continue
		_check(handling.get("car_id", "") == car_id, display_name + " handling car id")
		_check(visual.get("car_id", "") == car_id, display_name + " visual car id")
		_check(visual.get("handling_recipe", "") == str(handling_record.get("path", "")), display_name + " visual handling link")
		var dims: Dictionary = car.get("declared_dimensions", {})
		for key in ["length_m", "width_m", "height_m", "wheelbase_m"]:
			_check(is_equal_approx(float(dims.get(key, -1.0)), float(handling.get("dimensions", {}).get(key, -2.0))), display_name + " declared " + key)
			_check(is_equal_approx(float(dims.get(key, -1.0)), float(visual.get("dimensions", {}).get(key, -2.0))), display_name + " visual " + key)
		var material_record: Dictionary = car.get("material_file", {})
		_check(_hash("res://" + str(material_record.get("path", ""))) == str(material_record.get("sha256", "")), display_name + " material file hash")
		var material_colors := {}
		for material in visual.get("materials", []):
			var color: Array = material.get("color_linear", [])
			if color.size() == 3:
				material_colors[str(material.get("name", ""))] = Color(float(color[0]), float(color[1]), float(color[2]), 1.0)
		_check(material_colors.size() == 4, display_name + " four proof materials")

		var lods: Array = car.get("lods", [])
		_check(lods.size() == 3, display_name + " three LOD records")
		var imported_meshes: Array[ArrayMesh] = []
		var triangle_counts: Array[int] = []
		for lod_value in lods:
			var lod_record: Dictionary = lod_value
			var lod := int(lod_record.get("lod", -1))
			var label := "%s LOD%d" % [display_name, lod]
			_check(lod >= 0 and lod <= 2, label + " index")
			var obj_path := "res://" + str(lod_record.get("path", ""))
			_check(_hash(obj_path) == str(lod_record.get("sha256", "")), label + " output hash")
			var parsed := ObjContract.read_and_parse(obj_path)
			_check(bool(parsed.get("ok", false)), label + " strict OBJ parse: " + str(parsed.get("code", "")))
			if not bool(parsed.get("ok", false)):
				continue
			_check(int(parsed.get("triangle_count", -1)) == int(lod_record.get("triangle_count", -2)), label + " source triangle count")
			_check(_dictionary_equal(parsed.get("material_triangle_counts", {}), lod_record.get("material_triangle_counts", {})), label + " source material counts")
			_check(_bounds_match(parsed.get("bounds", {}), dims, tolerance), label + " source bounds and origin")
			var loaded := load(obj_path)
			_check(loaded is ArrayMesh, label + " Godot imports real OBJ as ArrayMesh")
			if not loaded is ArrayMesh:
				continue
			var mesh := loaded as ArrayMesh
			imported_meshes.append(mesh)
			var imported := _inspect_imported_mesh(mesh, label)
			_check(imported["triangle_count"] == int(lod_record.get("triangle_count", -1)), label + " imported triangle count")
			_check(_dictionary_equal(imported["material_triangle_counts"], lod_record.get("material_triangle_counts", {})), label + " imported material counts")
			_check(imported["material_count"] == int(lod_record.get("material_count", -1)), label + " imported material count")
			_check(_bounds_match(imported["bounds"], dims, tolerance), label + " imported bounds and origin")
			var target: Array = lod_record.get("target_triangle_range", [])
			_check(target.size() == 2 and imported["triangle_count"] >= int(target[0]) and imported["triangle_count"] <= int(target[1]), label + " triangle target")
			_check(bool(lod_record.get("target_met", false)), label + " manifest target flag")
			triangle_counts.append(int(imported["triangle_count"]))
		if imported_meshes.size() == 3:
			imported_by_car[car_id] = imported_meshes
			_check(triangle_counts[0] > triangle_counts[1] and triangle_counts[1] > triangle_counts[2], display_name + " LOD triangle monotonicity")
			_check_imported_axles(imported_meshes[0], car, display_name)
			for view_index in range(VIEWS.size()):
				var view: Dictionary = VIEWS[view_index]
				var image := ProofRenderer.render_mesh(imported_meshes[0], material_colors, view["eye"], view["target"], Vector2i(360, 240))
				contact_images.append(image)
				_check(_image_has_content(image), display_name + " " + str(view["name"]) + " proof image")
		_cases.append({"name": car_id, "checks": _checks - case_checks_before, "failed": _failed - case_failures_before})

	var missing := ObjContract.read_and_parse("res://assets/cars/starter/__deliberately_missing__.obj")
	_check(not bool(missing.get("ok", true)) and missing.get("code", "") == "missing_asset", "deliberate missing asset refusal")
	var corrupt := ObjContract.parse_obj("v 0 0 0\nusemtl body\nf 1//1 2//2 3//3\n")
	_check(not bool(corrupt.get("ok", true)) and corrupt.get("code", "") == "face_reference_out_of_range", "deliberate corrupt asset refusal")
	var wrong_winding := ObjContract.parse_obj("v 0 0 0\nv 0 1 0\nv 0 0 1\nvn -1 0 0\nusemtl body\nf 1//1 2//1 3//1\n")
	_check(not bool(wrong_winding.get("ok", true)) and wrong_winding.get("code", "") == "inconsistent_winding", "deliberate wrong-winding refusal")

	var proof_ok := true
	if contact_images.size() == cars.size() * VIEWS.size():
		var sheet := ProofRenderer.make_contact_sheet(contact_images, 4, Vector2i(360, 240))
		var sheet_path := proof_dir.path_join("contact_sheet.png")
		proof_ok = _write_png(sheet, sheet_path) and proof_ok
		_check(_image_has_content(sheet), "contact sheet has rendered content")
		_proof_records.append({"kind": "contact_sheet", "path": sheet_path, "sha256": _hash(sheet_path), "columns": VIEWS, "rows": car_order})
	else:
		_check(false, "each car has all contact-sheet views")
	for car_id in car_order:
		if not imported_by_car.has(car_id):
			continue
		var meshes: Array = imported_by_car[car_id]
		var colors := _colors_for_car(car_id, manifest)
		var frame_paths: Array[String] = []
		for frame in range(8):
			var yaw := TAU * float(frame) / 8.0
			var image := ProofRenderer.render_mesh(meshes[0], colors, VIEWS[0]["eye"], VIEWS[0]["target"], Vector2i(420, 280), yaw)
			var frame_path := proof_dir.path_join("%s_turntable_%02d.png" % [car_id.replace(".", "_"), frame])
			proof_ok = _write_png(image, frame_path) and proof_ok
			_check(_image_has_content(image), "%s turntable frame %d" % [car_id, frame])
			frame_paths.append(frame_path)
		_proof_records.append({"kind": "turntable", "car_id": car_id, "frame_paths": frame_paths, "pose_count": 8, "lod": 0})
	_check(proof_ok, "all proof PNG writes succeeded")
	var proof_manifest := {
		"schema_version": "roadstorm.starter_car_visual_proof.v1",
		"engine_version": Engine.get_version_info()["string"],
		"source": "Godot-imported LOD0 OBJ ArrayMesh surfaces",
		"lighting": "fixed directional light plus ambient; flat color; no textures",
		"limitations": ["Software-rasterized proof only; no visual approval or in-engine scene review."],
		"artifacts": _proof_records,
	}
	var proof_manifest_path := proof_dir.path_join("proof_manifest.json")
	var proof_file := FileAccess.open(proof_manifest_path, FileAccess.WRITE)
	_check(proof_file != null, "proof manifest opens for writing")
	if proof_file != null:
		proof_file.store_string(JSON.stringify(proof_manifest, "\t") + "\n")
		proof_file.close()
		_check(FileAccess.file_exists(proof_manifest_path), "proof manifest written")
	_finish()


func _check_imported_axles(mesh: ArrayMesh, car: Dictionary, label: String) -> void:
	var quadrants := {}
	for surface in range(mesh.get_surface_count()):
		if mesh.surface_get_name(surface) != "tire":
			continue
		var vertices: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			var key := "%d,%d" % [1 if vertex.x > 0.0 else -1, 1 if vertex.z > 0.0 else -1]
			if not quadrants.has(key):
				quadrants[key] = {"min": vertex, "max": vertex}
			var bounds: Dictionary = quadrants[key]
			bounds["min"] = bounds["min"].min(vertex)
			bounds["max"] = bounds["max"].max(vertex)
	_check(quadrants.size() == 4, label + " four imported tire quadrants")
	var axle: Dictionary = car.get("axle_geometry", {})
	for key in quadrants:
		var bounds: Dictionary = quadrants[key]
		var minimum: Vector3 = bounds["min"]
		var maximum: Vector3 = bounds["max"]
		var center := (minimum + maximum) * 0.5
		var expected_z := float(axle.get("front_axle_z_m", -999.0)) if center.z < 0.0 else float(axle.get("rear_axle_z_m", 999.0))
		_check(absf(center.z - expected_z) <= 0.001, label + " tire " + key + " axle center Z")
		_check(absf(center.y - float(axle.get("wheel_center_y_m", -999.0))) <= 0.001, label + " tire " + key + " axle center Y")
		_check(absf(maximum.y - float(axle.get("wheel_center_y_m", -999.0)) * 2.0) <= 0.001, label + " tire " + key + " diameter")
		_check(absf(minimum.y) <= 0.001, label + " tire " + key + " ground contact")
		_check(absf(maxf(absf(minimum.x), absf(maximum.x)) - float(axle.get("wheel_outer_x_m", -999.0))) <= 0.001, label + " tire " + key + " outer X")


func _inspect_imported_mesh(mesh: ArrayMesh, label: String) -> Dictionary:
	var triangle_count := 0
	var material_counts := {}
	var minimum := Vector3(INF, INF, INF)
	var maximum := Vector3(-INF, -INF, -INF)
	var finite := true
	var normals_finite_unit := true
	var winding_ok := true
	var nondegenerate := true
	_check(mesh.get_surface_count() == 4, label + " four imported surfaces")
	for surface in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var material_name := mesh.surface_get_name(surface)
		_check(MATERIALS.has(material_name), label + " known surface material " + material_name)
		_check(normals.size() == vertices.size(), label + " normal count matches vertices")
		for vertex in vertices:
			finite = finite and is_finite(vertex.x) and is_finite(vertex.y) and is_finite(vertex.z)
			minimum = minimum.min(vertex)
			maximum = maximum.max(vertex)
		for normal in normals:
			normals_finite_unit = normals_finite_unit and is_finite(normal.x) and is_finite(normal.y) and is_finite(normal.z) and absf(normal.length() - 1.0) <= 0.002
		var surface_triangles := indices.size() / 3 if not indices.is_empty() else vertices.size() / 3
		triangle_count += surface_triangles
		material_counts[material_name] = int(material_counts.get(material_name, 0)) + surface_triangles
		for triangle in range(surface_triangles):
			var i0 := indices[triangle * 3] if not indices.is_empty() else triangle * 3
			var i1 := indices[triangle * 3 + 1] if not indices.is_empty() else triangle * 3 + 1
			var i2 := indices[triangle * 3 + 2] if not indices.is_empty() else triangle * 3 + 2
			if i0 >= vertices.size() or i1 >= vertices.size() or i2 >= vertices.size():
				winding_ok = false
				continue
			var cross := (vertices[i1] - vertices[i0]).cross(vertices[i2] - vertices[i0])
			nondegenerate = nondegenerate and cross.length() > 0.000001
			if i0 >= normals.size():
				winding_ok = false
			else:
				winding_ok = winding_ok and cross.dot(normals[i0]) < -0.000001
	_check(finite, label + " finite imported vertices")
	_check(normals_finite_unit, label + " finite unit imported normals")
	_check(nondegenerate, label + " nondegenerate imported triangles")
	_check(winding_ok, label + " Godot clockwise winding agrees with outward normals")
	return {
		"triangle_count": triangle_count,
		"material_count": material_counts.size(),
		"material_triangle_counts": material_counts,
		"bounds": {"min": [minimum.x, minimum.y, minimum.z], "max": [maximum.x, maximum.y, maximum.z], "size": [maximum.x - minimum.x, maximum.y - minimum.y, maximum.z - minimum.z]},
	}


func _bounds_match(bounds: Dictionary, dims: Dictionary, tolerance: float) -> bool:
	var expected_min := [-float(dims.get("width_m", 0.0)) * 0.5, 0.0, -float(dims.get("length_m", 0.0)) * 0.5]
	var expected_max := [float(dims.get("width_m", 0.0)) * 0.5, float(dims.get("height_m", 0.0)), float(dims.get("length_m", 0.0)) * 0.5]
	var minimum: Array = bounds.get("min", [])
	var maximum: Array = bounds.get("max", [])
	var size: Array = bounds.get("size", [])
	if minimum.size() != 3 or maximum.size() != 3 or size.size() != 3:
		return false
	for axis in range(3):
		if absf(float(minimum[axis]) - expected_min[axis]) > tolerance:
			return false
		if absf(float(maximum[axis]) - expected_max[axis]) > tolerance:
			return false
		if absf(float(size[axis]) - (expected_max[axis] - expected_min[axis])) > tolerance:
			return false
	return true


func _dictionary_equal(left: Dictionary, right: Dictionary) -> bool:
	if left.size() != right.size():
		return false
	for key in left:
		if not right.has(key) or int(left[key]) != int(right[key]):
			return false
	return true


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		_check(false, "JSON exists: " + path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parser := JSON.new()
	if parser.parse(text) != OK:
		_check(false, "JSON parses: " + path + " " + str(parser.get_error_message()))
		return {}
	if not parser.data is Dictionary:
		_check(false, "JSON root is object: " + path)
		return {}
	return parser.data


func _colors_for_car(car_id: String, manifest: Dictionary) -> Dictionary:
	for car in manifest.get("cars", []):
		if str(car.get("asset_id", "")) != car_id:
			continue
		var visual := _read_json("res://" + str(car.get("visual_recipe", {}).get("path", "")))
		var colors := {}
		for material in visual.get("materials", []):
			var color: Array = material.get("color_linear", [])
			if color.size() == 3:
				colors[str(material.get("name", ""))] = Color(float(color[0]), float(color[1]), float(color[2]), 1.0)
		return colors
	return {}


func _image_has_content(image: Image) -> bool:
	var background := image.get_pixel(0, 0)
	for y in range(0, image.get_height(), 4):
		for x in range(0, image.get_width(), 4):
			if not image.get_pixel(x, y).is_equal_approx(background):
				return true
	return false


func _write_png(image: Image, path: String) -> bool:
	var result := image.save_png(path)
	_check(result == OK, "PNG write " + path)
	return result == OK


func _hash(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return "sha256:" + FileAccess.get_sha256(path)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[car-visual-lab] PASS: ", description)
	else:
		_failed += 1
		print("[car-visual-lab] FAIL: ", description)


func _finish() -> void:
	for case_record in _cases:
		print("CAR_VISUAL_CASE ", JSON.stringify(case_record))
	var summary := {
		"schema_version": SUMMARY_SCHEMA,
		"pass": _failed == 0,
		"engine_version": Engine.get_version_info(),
		"checks": _checks,
		"checks_failed": _failed,
		"cases": _cases,
		"proof_artifacts": _proof_records.size(),
		"limitations": ["Technical mesh/import evidence only; coordinator visual review remains pending."],
	}
	print("CAR_VISUAL_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failed)
	if not _summary_out.is_empty():
		var file := FileAccess.open(_summary_out, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(summary, "\t") + "\n")
			file.close()
	quit(0 if _failed == 0 else 3)
