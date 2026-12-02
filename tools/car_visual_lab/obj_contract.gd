extends RefCounted
## Strict, engine-side OBJ reader used for source-contract checks and deliberate
## missing/corrupt refusal probes. The real assets are also imported by Godot.

const MAX_MATERIALS := 4
const WINDING_EPSILON := 0.000001


static func sha256_file(path: String) -> String:
	return FileAccess.get_sha256(path)


static func read_and_parse(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "code": "missing_asset", "path": path}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "code": "unreadable_asset", "path": path}
	var text := file.get_as_text()
	file.close()
	var result := parse_obj(text)
	result["path"] = path
	return result


static func parse_obj(text: String) -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var faces := []
	var material_counts := {}
	var current_material := ""
	var line_number := 0
	for raw_line in text.split("\n"):
		line_number += 1
		var line := raw_line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var tokens := line.split(" ", false)
		var directive := tokens[0]
		match directive:
			"v":
				if tokens.size() != 4 or not _valid_float(tokens[1]) or not _valid_float(tokens[2]) or not _valid_float(tokens[3]):
					return _failure("invalid_vertex", line_number)
				var point := Vector3(tokens[1].to_float(), tokens[2].to_float(), tokens[3].to_float())
				if not _finite_vector(point):
					return _failure("nonfinite_vertex", line_number)
				vertices.append(point)
			"vn":
				if tokens.size() != 4 or not _valid_float(tokens[1]) or not _valid_float(tokens[2]) or not _valid_float(tokens[3]):
					return _failure("invalid_normal", line_number)
				var normal := Vector3(tokens[1].to_float(), tokens[2].to_float(), tokens[3].to_float())
				if not _finite_vector(normal) or absf(normal.length() - 1.0) > 0.001:
					return _failure("nonunit_normal", line_number)
				normals.append(normal)
			"usemtl":
				if tokens.size() != 2:
					return _failure("invalid_material", line_number)
				current_material = tokens[1]
				if not material_counts.has(current_material):
					material_counts[current_material] = 0
			"f":
				if tokens.size() != 4:
					return _failure("face_must_be_triangle", line_number)
				if current_material.is_empty():
					return _failure("face_without_material", line_number)
				var indices: Array[int] = []
				var face_normal_index := -1
				for token in tokens.slice(1):
					var parts := token.split("//", false)
					if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
						return _failure("unsupported_face_reference", line_number)
					var vertex_index := parts[0].to_int() - 1
					var normal_index := parts[1].to_int() - 1
					if vertex_index < 0 or vertex_index >= vertices.size() or normal_index < 0 or normal_index >= normals.size():
						return _failure("face_reference_out_of_range", line_number)
					indices.append(vertex_index)
					face_normal_index = normal_index
				var a := vertices[indices[0]]
				var b := vertices[indices[1]]
				var c := vertices[indices[2]]
				var cross := (b - a).cross(c - a)
				if cross.length() <= WINDING_EPSILON:
					return _failure("degenerate_triangle", line_number)
				# OBJ is authored CCW outward. Godot's importer reverses it to
				# clockwise front faces, so source cross and normal must agree.
				if cross.dot(normals[face_normal_index]) <= WINDING_EPSILON:
					return _failure("inconsistent_winding", line_number)
				faces.append(indices)
				material_counts[current_material] = int(material_counts[current_material]) + 1
			"o", "mtllib", "s":
				if tokens.size() < 2:
					return _failure("invalid_metadata_directive", line_number)
			_:
				return _failure("unknown_directive", line_number)
	if vertices.is_empty() or normals.is_empty() or faces.is_empty():
		return _failure("empty_mesh", line_number)
	if material_counts.size() > MAX_MATERIALS:
		return _failure("too_many_materials", line_number)
	var minimum := vertices[0]
	var maximum := vertices[0]
	for point in vertices:
		minimum = minimum.min(point)
		maximum = maximum.max(point)
	return {
		"ok": true,
		"vertex_count": vertices.size(),
		"normal_count": normals.size(),
		"triangle_count": faces.size(),
		"material_triangle_counts": material_counts,
		"bounds": {"min": [minimum.x, minimum.y, minimum.z], "max": [maximum.x, maximum.y, maximum.z], "size": [maximum.x - minimum.x, maximum.y - minimum.y, maximum.z - minimum.z]},
	}


static func _failure(code: String, line_number: int) -> Dictionary:
	return {"ok": false, "code": code, "line": line_number}


static func _valid_float(text: String) -> bool:
	return text.is_valid_float()


static func _finite_vector(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)
