extends SceneTree
## Emits plain regeneration artifacts. The runner owns canonicalization, hashing,
## stage isolation and acceptance gates. No wall clock, RNG or live checkout cache.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")
const CourseSceneInstance := preload("res://src/course/course_scene_instance.gd")
const CourseClearance := preload("res://src/course/course_clearance.gd")

const COURSE_PATH := "res://content/courses/riviera_run.json"
const CAR_PATHS: Array[String] = [
	"res://content/cars/starter/comet.json",
	"res://content/cars/starter/slidewinder.json",
	"res://content/cars/starter/sparrow.json",
]


func _initialize() -> void:
	var output_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			output_path = arg.substr("--out=".length())
	if output_path.is_empty():
		_push_failure("missing --out path")
		quit(2)
		return
	var result := _collect()
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	if file == null:
		_push_failure("cannot open output " + output_path)
		quit(2)
		return
	file.store_string(JSON.stringify(result, "  ", false, true))
	file.close()
	print("REGENERATION_HASH_ARTIFACT ", output_path)
	quit(0 if bool(result.get("ok", false)) else 1)


func _push_failure(message: String) -> void:
	push_error("regeneration hash collection: " + message)
	print("REGENERATION_HASH_ERROR ", message)


func _collect() -> Dictionary:
	var parsed: Dictionary = RoadSourceDocument.parse_json(
		FileAccess.get_file_as_string(COURSE_PATH)
	)
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "course parse failed"}
	var sampled: Dictionary = RoadArcSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "arc sampling failed"}
	var framed: Dictionary = RoadTransportFrame.build_closed_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return {"ok": false, "error": "closed frame construction failed"}
	var table: RoadTransportFrame.FrameTable = framed["frame_table"]
	var baked: Dictionary = CourseSceneBaker.bake(table, {})
	if not bool(baked.get("ok", false)):
		return {"ok": false, "error": str(baked.get("error", "scene bake failed"))}
	var scene: CourseSceneBaker.SceneDescription = baked["scene"]
	var instantiated: Dictionary = CourseSceneInstance.instantiate(scene)
	if not bool(instantiated.get("ok", false)):
		return {"ok": false, "error": str(instantiated.get("error", "instantiation failed"))}
	var cars: Array = []
	for path in CAR_PATHS:
		var car_parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(car_parsed) != TYPE_DICTIONARY:
			return {"ok": false, "error": "car parse failed: " + path}
		cars.append(car_parsed)
	var clearance: Dictionary = CourseClearance.validate(scene, cars, {
		"runoff_m": 2.0,
		"clearance_margin_m": 1.0,
	})
	if not bool(clearance.get("ok", false)):
		return {"ok": false, "error": str(clearance.get("error", "clearance failed"))}

	var elements: Dictionary = {}
	for key in scene.elements:
		var element: CourseSceneBaker.CourseGeneratorElement = scene.elements[key]
		elements[str(key)] = _element_data(element)
	var strip: Array = []
	for chunk in scene.strip_bake.chunks:
		strip.append(_chunk_data(chunk))
	var root: Node3D = instantiated["root"]
	var tree: Dictionary = _node_data(root)
	root.free()
	return {
		"ok": true,
		"route": _route_data(table),
		"scene_description": scene.to_dictionary(),
		"built_tree": tree,
		"strip_chunks": strip,
		"generator_elements": elements,
		"clearance": clearance["clearance"].to_dictionary(),
		"instance_summary": instantiated["summary"],
	}


func _route_data(p_table: RoadTransportFrame.FrameTable) -> Dictionary:
	var rows: Array = []
	for index in range(p_table.frame_count):
		var frame: Dictionary = p_table.frame(index)
		rows.append(frame.duplicate(true))
	return {
		"schema": p_table.schema,
		"closed": p_table.closed,
		"frame_count": p_table.frame_count,
		"unique_row_count": p_table.frame_count - (1 if p_table.closed else 0),
		"total_length_m": p_table.total_length_m,
		"frames": rows,
	}


func _chunk_data(p_chunk: CourseSceneBaker.RoadStripBaker.Chunk) -> Dictionary:
	var result: Dictionary = p_chunk.summary()
	result["mesh_arrays"] = _mesh_arrays(p_chunk.mesh)
	result["collision_faces"] = _packed_vectors(p_chunk.shape.get_faces())
	return result


func _element_data(p_element: CourseSceneBaker.CourseGeneratorElement) -> Variant:
	if p_element == null:
		return null
	var result: Dictionary = p_element.summary()
	var meshes: Array = []
	for level in range(p_element.lod_count):
		var mesh: CourseSceneBaker.CourseGeneratorMesh = p_element.lod(level)
		meshes.append({
			"level": level,
			"vertices": _packed_vectors(mesh.vertices()),
			"normals": _packed_vectors(mesh.normals()),
			"uvs": _packed_vector2s(mesh.uvs()),
			"indices": _packed_ints(mesh.indices()),
			"surface_ids": _packed_ints(mesh.surface_ids()),
		})
	result["meshes"] = meshes
	return result


func _node_data(p_node: Node) -> Dictionary:
	var metadata: Dictionary = {}
	for key in p_node.get_meta_list():
		metadata[str(key)] = _plain(p_node.get_meta(key))
	var result: Dictionary = {
		"name": str(p_node.name),
		"class": p_node.get_class(),
		"transform": CourseSceneBaker.transform_to_dictionary(
			p_node.transform if p_node is Node3D else Transform3D()
		),
		"visible": p_node.is_visible_in_tree(),
		"metadata": metadata,
		"children": [],
	}
	if p_node is MeshInstance3D and p_node.mesh != null:
		result["mesh"] = _mesh_arrays(p_node.mesh)
	if p_node is CollisionShape3D and p_node.shape != null:
		var shape: Shape3D = p_node.shape
		if shape is ConcavePolygonShape3D:
			result["collision_faces"] = _packed_vectors(shape.get_faces())
		else:
			result["collision_class"] = shape.get_class()
	for child in p_node.get_children():
		result["children"].append(_node_data(child))
	return result


func _mesh_arrays(p_mesh: Mesh) -> Dictionary:
	var surfaces: Array = []
	for surface in range(p_mesh.get_surface_count()):
		var arrays: Array = p_mesh.surface_get_arrays(surface)
		var item: Dictionary = {
			"vertex": _packed_vectors(arrays[Mesh.ARRAY_VERTEX]),
			"normal": _packed_vectors(arrays[Mesh.ARRAY_NORMAL]),
			"tangent": _plain_packed(arrays[Mesh.ARRAY_TANGENT]),
			"uv": _packed_vector2s(arrays[Mesh.ARRAY_TEX_UV]),
			"index": _packed_ints(arrays[Mesh.ARRAY_INDEX]),
		}
		surfaces.append(item)
	return {"surfaces": surfaces}


func _plain_packed(p_values: PackedFloat32Array) -> Array:
	var values: Array = []
	for value in p_values:
		values.append(value)
	return values


func _packed_vectors(p_values: PackedVector3Array) -> Array:
	var values: Array = []
	for value in p_values:
		values.append([value.x, value.y, value.z])
	return values


func _packed_vector2s(p_values: PackedVector2Array) -> Array:
	var values: Array = []
	for value in p_values:
		values.append([value.x, value.y])
	return values


func _packed_ints(p_values: PackedInt32Array) -> Array:
	var values: Array = []
	for value in p_values:
		values.append(value)
	return values


func _plain(p_value: Variant) -> Variant:
	if p_value is Transform3D:
		return CourseSceneBaker.transform_to_dictionary(p_value)
	if p_value is Vector3:
		return [p_value.x, p_value.y, p_value.z]
	if p_value is Dictionary or p_value is Array:
		return JSON.parse_string(JSON.stringify(p_value))
	return p_value
