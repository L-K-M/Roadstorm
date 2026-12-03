extends SceneTree
## Headless contract checks for the real standalone showcase scene.

var checks := 0
var failed := 0
var summary: Dictionary = {}
var summary_path := "res://summary.json"


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--summary-out="):
			summary_path = argument.trim_prefix("--summary-out=")
	_run.call_deferred()


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failed += 1
		printerr("CHECK_FAIL ", label)


func _run() -> void:
	var scene := load("res://scenes/car_showcase.tscn") as PackedScene
	_check(scene != null, "showcase scene loads")
	if scene == null:
		quit(1)
		return
	var showcase := scene.instantiate()
	root.add_child(showcase)
	await process_frame
	showcase.set_auto_rotate(false)
	_check(showcase.cars.size() == 3, "three cars instantiated")
	_check(root.find_children("*", "CollisionShape3D", true, false).is_empty(), "no collision shapes")
	_check(root.find_children("*", "CollisionObject3D", true, false).is_empty(), "no collision objects")
	_check(root.find_children("*", "Camera3D", true, false).size() == 1, "one presentation camera")
	var lod_data: Array = []
	for index in showcase.cars.size():
		var car: Dictionary = showcase.cars[index]
		_check(car["meshes"].size() == 3, "car %d has three explicit meshes" % index)
		for lod in 3:
			var node: MeshInstance3D = car["meshes"][lod]
			var expected: Dictionary = car["record"]["lods"][lod]
			var mesh := node.mesh as ArrayMesh
			_check(mesh != null, "LOD%d car%d imported ArrayMesh" % [lod, index])
			_check(node.mesh.resource_path == "res://" + String(expected["path"]), "LOD%d car%d identity path" % [lod, index])
			_check(mesh.get_surface_count() == 4, "LOD%d car%d four MTL surfaces" % [lod, index])
			var triangles := 0
			var material_names: Array[String] = []
			var all_finite := true
			for surface in mesh.get_surface_count():
				var arrays: Array = mesh.surface_get_arrays(surface)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				triangles += indices.size() / 3 if not indices.is_empty() else vertices.size() / 3
				material_names.append(mesh.surface_get_material(surface).resource_name)
				for vertex in vertices:
					all_finite = all_finite and vertex.is_finite()
			_check(triangles == int(expected["triangle_count"]), "LOD%d car%d triangle count" % [lod, index])
			_check(material_names == ["body", "glass", "tire", "trim"], "LOD%d car%d MTL material identity" % [lod, index])
			_check(all_finite, "LOD%d car%d finite vertices" % [lod, index])
			showcase.set_lod(lod)
			var box: AABB = showcase._mesh_aabb(node)
			var expected_box: Dictionary = expected["bounds"]
			_check(box.position.is_equal_approx(Vector3(expected_box["min"][0], expected_box["min"][1], expected_box["min"][2])), "LOD%d car%d bounds min" % [lod, index])
			_check(box.end.is_equal_approx(Vector3(expected_box["max"][0], expected_box["max"][1], expected_box["max"][2])), "LOD%d car%d bounds max" % [lod, index])
			var visible_count := 0
			for candidate in car["meshes"]:
				if candidate.visible:
					visible_count += 1
			_check(visible_count == 1, "LOD%d car%d exactly one visible mesh" % [lod, index])
			lod_data.append({"car": index, "lod": lod, "triangles": triangles, "bounds_min": [box.position.x, box.position.y, box.position.z], "bounds_max": [box.end.x, box.end.y, box.end.z], "path": node.mesh.resource_path})
	showcase.set_lod(0)
	var triangle_by_car := [[], [], []]
	for entry in lod_data:
		triangle_by_car[entry["car"]].append(entry["triangles"])
	for values in triangle_by_car:
		_check(values[0] > values[1] and values[1] > values[2], "strict LOD monotonicity")
	_check(is_equal_approx(showcase.rotation_at(0.0), showcase.rotation_at(showcase.TURN_SECONDS)), "rotation period wraps exactly")
	_check(is_equal_approx(showcase.rotation_at(6.0), showcase.rotation_at(30.0)), "rotation deterministic across periods")
	_check(not is_equal_approx(showcase.rotation_at(6.0), showcase.rotation_at(0.0)), "rotation advances with time")
	showcase.set_rotation_seconds(6.0)
	var first_angles: Array[float] = []
	for car in showcase.cars:
		first_angles.append(car["pivot"].rotation.y)
	showcase.set_rotation_seconds(6.0)
	var same_angles := true
	for index in showcase.cars.size():
		same_angles = same_angles and first_angles[index] == showcase.cars[index]["pivot"].rotation.y
	_check(same_angles, "repeated pose assignment is identical")
	showcase.toggle_bounds()
	var bounds_hidden := true
	for car in showcase.cars:
		bounds_hidden = bounds_hidden and not car["bounds"].visible
	_check(bounds_hidden, "bounds toggle hides all bounds")
	showcase.toggle_bounds()
	var labels := root.find_children("*", "Label", true, false)
	_check(labels.size() == 4, "four separate title/bounds/status/control labels")
	_check(showcase.title_label.text == "Real imported OBJ meshes", "showcase title visible")
	_check(showcase.lod_label.text.contains("visible triangles"), "triangle telemetry visible")
	_check(showcase.lod_label.text.contains("nodes"), "node telemetry visible")
	_check(showcase.bounds_label.text.contains("min"), "bounds telemetry visible")
	_check(showcase.bounds_label.text.contains("Comet") and showcase.bounds_label.text.contains("Slidewinder") and showcase.bounds_label.text.contains("Sparrow"), "all names in telemetry")
	_check(showcase.help_label.text.contains("LOD0") and showcase.help_label.text.contains("Space: pause"), "controls visible")
	summary = {"schema_version": "roadstorm.car_showcase_lab.v1", "pass": failed == 0, "checks": checks, "failed": failed, "lods": lod_data, "node_count": _count_nodes(showcase), "proof_limit": "One fixed in-engine graphical still, not visual approval or M5 acceptance."}
	var summary_file := FileAccess.open(summary_path, FileAccess.WRITE)
	if summary_file == null:
		printerr("Cannot write summary: ", summary_path)
		quit(1)
		return
	summary_file.store_string(JSON.stringify(summary, "  ") + "\n")
	print("SHOWCASE_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [checks, failed])
	quit(0 if failed == 0 else 1)


func _count_nodes(node: Node) -> int:
	var count := 1
	for child in node.get_children():
		count += _count_nodes(child)
	return count
