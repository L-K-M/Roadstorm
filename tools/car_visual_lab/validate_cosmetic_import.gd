extends SceneTree

var checks := 0
var failures := 0
var meshes_checked := 0
var triangles_checked := 0


func _initialize() -> void:
	var info: Dictionary = Engine.get_version_info()
	if info.major != 4 or info.minor != 7 or info.patch != 2 or info.status != "stable" or not String(info.hash).begins_with("ed1daf0bf"):
		push_error("Unexpected engine: %s" % str(info))
		quit(2)
		return
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cars/cosmetic_prep/manifest.json"))
	if not manifest is Dictionary:
		push_error("Cannot parse cosmetic manifest")
		quit(2)
		return
	for car: Dictionary in manifest.cars:
		for lod_record: Dictionary in car.lods:
			check_mesh(lod_record.body_path, -1, lod_record.assembly.triangle_count - _part_triangles(lod_record))
			for part: Dictionary in lod_record.parts:
				check_mesh(part.path, part.triangle_count, -1)
	print("COSMETIC_IMPORT_CHECKS=%d FAILURES=%d MESHES=%d TRIANGLES=%d" % [checks, failures, meshes_checked, triangles_checked])
	quit(1 if failures else 0)


func _part_triangles(lod_record: Dictionary) -> int:
	var total := 0
	for part: Dictionary in lod_record.parts:
		total += int(part.triangle_count)
	return total


func check_mesh(path: String, expected_triangles: int, body_triangles: int) -> void:
	checks += 1
	var resolved := "res://assets/cars/cosmetic_prep/" + path
	if not ResourceLoader.exists(resolved):
		fail("%s missing" % path)
		return
	var mesh := load(resolved) as ArrayMesh
	if mesh == null:
		fail("%s not an ArrayMesh" % path)
		return
	meshes_checked += 1
	var triangles := 0
	for surface in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var surface_triangles := int(indices.size() / 3.0) if not indices.is_empty() else int(vertices.size() / 3.0)
		triangles += surface_triangles
		if normals.size() != vertices.size():
			fail("%s normal count mismatch" % path)
			return
		for vertex in vertices:
			if not vertex.is_finite():
				fail("%s nonfinite vertex" % path)
				return
		for normal in normals:
			if not normal.is_finite() or absf(normal.length() - 1.0) > 0.002:
				fail("%s invalid unit normal" % path)
				return
		for triangle in range(surface_triangles):
			var i0 := indices[triangle * 3] if not indices.is_empty() else triangle * 3
			var i1 := indices[triangle * 3 + 1] if not indices.is_empty() else triangle * 3 + 1
			var i2 := indices[triangle * 3 + 2] if not indices.is_empty() else triangle * 3 + 2
			if i0 >= vertices.size() or i1 >= vertices.size() or i2 >= vertices.size() or i0 >= normals.size():
				fail("%s invalid triangle index" % path)
				return
			var cross := (vertices[i1] - vertices[i0]).cross(vertices[i2] - vertices[i0])
			if cross.length() <= 0.000001 or cross.dot(normals[i0]) >= -0.000001:
				fail("%s degenerate triangle or winding/normal mismatch" % path)
				return
		var bounds: AABB = mesh.get_aabb()
		if not bounds.position.is_finite() or not bounds.size.is_finite() or bounds.size.x <= 0.0 or bounds.size.y <= 0.0 or bounds.size.z <= 0.0:
			fail("%s invalid AABB" % path)
			return
	triangles_checked += triangles
	if expected_triangles >= 0 and triangles != expected_triangles:
		fail("%s triangles %d != %d" % [path, triangles, expected_triangles])
	if body_triangles >= 0 and triangles != body_triangles:
		fail("%s body triangles %d != %d" % [path, triangles, body_triangles])


func fail(message: String) -> void:
	failures += 1
	push_error(message)
