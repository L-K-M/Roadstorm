extends SceneTree
## ci-timeout: 180
## CarShadowProxy (J53, PLAN M3.5) on every catalogued car's starter LOD0
## mesh, as RaceWorld._make_visual uses it (body paint applied, then the
## proxy attached):
## - the merged shadow mesh holds exactly the source surfaces' vertices,
##   normals (within the engine's normal compression) and triangles, in
##   order, at full detail and at every automatic
##   LOD threshold, where each surface contributes its own last level whose
##   threshold is reached (the level Godot would draw for that surface);
## - the visual stops casting and the proxy casts shadows only, as an
##   identity-transform child with one surface of the source cull mode;
## - the 16-bit and 32-bit index decoding agrees with what Godot stores, on
##   both sides of the 65,536-vertex boundary;
## - a transparent surface, mixed cull modes, a material override, a
##   non-ArrayMesh and an unindexed surface leave the visual casting by
##   itself.
## The headless dummy renderer keeps mesh surface and LOD data, so all of
## this runs under `ci.sh test`.

const Livery := preload("res://src/presentation/car_livery.gd")
const MANIFEST_PATH := "res://assets/cars/starter/manifest.json"
const CATALOG_PATH := "res://content/cars/catalog.json"
const EXPECTED_CARS := 12
## Godot stores normals compressed, so a merged copy of decoded normals reads
## back within this per-component difference, not bit for bit.
const NORMAL_TOLERANCE := 1.0e-3

var _checks := 0
var _failures: Array[String] = []
var _report := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	_check(catalog is Dictionary and manifest is Dictionary, "car catalog and starter manifest parse")
	if not catalog is Dictionary or not manifest is Dictionary:
		_finish()
		return
	var paths := {}
	for record: Dictionary in manifest.get("cars", []):
		paths[str(record.get("asset_id", ""))] = "res://" + str(record["lods"][0]["path"])
	var car_ids: Array[String] = []
	for entry: Dictionary in catalog.get("entries", []):
		car_ids.append(str(entry["car_id"]))
	_check(car_ids.size() == EXPECTED_CARS, "the catalog lists %d cars, expected %d" % [car_ids.size(), EXPECTED_CARS])
	var merged_bytes := 0
	for car_id in car_ids:
		_check(paths.has(car_id), "%s: no starter LOD0 in the manifest" % car_id)
		if paths.has(car_id):
			merged_bytes += _check_car(car_id, str(paths[car_id]))
	_report["merged_mesh_bytes_all_cars"] = merged_bytes
	_check_index_decoding()
	_check_refusals(str(paths.get("car.sparrow", "")))
	_finish()


## Returns the merged mesh's stored size in bytes.
func _check_car(p_car_id: String, p_path: String) -> int:
	var source := load(p_path) as ArrayMesh
	_check(source != null, "%s: %s is not an imported ArrayMesh" % [p_car_id, p_path])
	if source == null:
		return 0
	var visual := MeshInstance3D.new()
	visual.mesh = source
	var paint := Livery.apply_body_paint(visual, p_car_id, 0)
	_check(bool(paint["ok"]), "%s: body paint: %s" % [p_car_id, str(paint.get("error", ""))])
	var mesh := visual.mesh as ArrayMesh
	var cull_mode := (visual.get_active_material(0) as BaseMaterial3D).cull_mode
	var proxy := CarShadowProxy.attach(visual, p_path)
	_check(proxy != null, "%s: the proxy was refused" % p_car_id)
	if proxy == null:
		visual.free()
		return 0
	_check(visual.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s: the visual still casts" % p_car_id)
	_check(proxy.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "%s: the proxy is not shadows-only" % p_car_id)
	_check(proxy.get_parent() == visual and proxy.transform == Transform3D.IDENTITY and proxy.visible,
		"%s: the proxy is not a visible identity child of the visual" % p_car_id)
	var merged := proxy.mesh as ArrayMesh
	_check(merged != null and merged.get_surface_count() == 1, "%s: the proxy mesh is not one surface" % p_car_id)
	if merged == null or merged.get_surface_count() != 1:
		visual.free()
		return 0
	_check((merged.surface_get_material(0) as BaseMaterial3D).cull_mode == cull_mode, "%s: the proxy cull mode differs" % p_car_id)
	var again := MeshInstance3D.new()
	again.mesh = mesh
	var shared := CarShadowProxy.attach(again, p_path)
	_check(shared != null and shared.mesh == merged, "%s: a second car of the model does not share the merged mesh" % p_car_id)
	again.free()

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var full := PackedInt32Array()
	var surfaces: Array[Dictionary] = []
	var thresholds: Array[float] = []
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var base := vertices.size()
		vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		var surface_full := _offset(arrays[Mesh.ARRAY_INDEX], base)
		full.append_array(surface_full)
		var levels: Array[Dictionary] = []
		for lod: Dictionary in RenderingServer.mesh_get_surface(mesh.get_rid(), surface).get("lods", []):
			var edge := float(lod["edge_length"])
			levels.append({"edge": edge, "indices": _offset(_engine_decode(lod["index_data"], (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()), base)})
			if not thresholds.has(edge):
				thresholds.append(edge)
		surfaces.append({"full": surface_full, "levels": levels})
	thresholds.sort()
	_check(not thresholds.is_empty(), "%s: the source mesh has no automatic LODs, so the LOD merge is untested" % p_car_id)
	var merged_arrays := merged.surface_get_arrays(0)
	_check(merged_arrays[Mesh.ARRAY_VERTEX] == vertices, "%s: merged vertices differ from the surfaces' vertices" % p_car_id)
	var merged_normals: PackedVector3Array = merged_arrays[Mesh.ARRAY_NORMAL]
	var normal_error := INF if merged_normals.size() != normals.size() else 0.0
	for index in mini(merged_normals.size(), normals.size()):
		var difference := (merged_normals[index] - normals[index]).abs()
		normal_error = maxf(normal_error, maxf(difference.x, maxf(difference.y, difference.z)))
	_check(normal_error <= NORMAL_TOLERANCE, "%s: merged normals differ from the surfaces' normals by up to %f" % [p_car_id, normal_error])
	_check(merged_arrays[Mesh.ARRAY_INDEX] == full, "%s: merged full-detail triangles differ (%d against %d indices)"
		% [p_car_id, (merged_arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size(), full.size()])
	var stored: Dictionary = RenderingServer.mesh_get_surface(merged.get_rid(), 0)
	var merged_levels: Array = stored.get("lods", [])
	_check(merged_levels.size() == thresholds.size(), "%s: %d merged LOD levels for %d source thresholds" % [p_car_id, merged_levels.size(), thresholds.size()])
	var triangles_per_level: Array[int] = [full.size() / 3]
	for index in mini(merged_levels.size(), thresholds.size()):
		var threshold := thresholds[index]
		var expected := PackedInt32Array()
		for surface: Dictionary in surfaces:
			var chosen: PackedInt32Array = surface["full"]
			for level: Dictionary in surface["levels"]:
				if float(level["edge"]) <= threshold:
					chosen = level["indices"]
			expected.append_array(chosen)
		var level_data: Dictionary = merged_levels[index]
		var got := _engine_decode(level_data["index_data"], vertices.size())
		_check(is_equal_approx(float(level_data["edge_length"]), threshold), "%s: merged LOD %d threshold %f, expected %f" % [p_car_id, index, float(level_data["edge_length"]), threshold])
		_check(got.size() == expected.size(), "%s: merged LOD %d has %d triangles, the surfaces draw %d there" % [p_car_id, index, got.size() / 3, expected.size() / 3])
		_check(got == expected, "%s: merged LOD %d triangles differ from the surfaces' own levels" % [p_car_id, index])
		triangles_per_level.append(got.size() / 3)
	var bytes := (stored["vertex_data"] as PackedByteArray).size() + (stored["index_data"] as PackedByteArray).size()
	for level: Dictionary in merged_levels:
		bytes += (level["index_data"] as PackedByteArray).size()
	_report[p_car_id] = {"triangles_per_level": triangles_per_level, "merged_bytes": bytes, "normal_error": snappedf(normal_error, 1.0e-6)}
	visual.free()
	return bytes


## Round trips through Godot's own surface storage: the proxy's decoder must
## read back exactly the indices given, with 16-bit storage up to 65,536
## vertices and 32-bit storage above.
func _check_index_decoding() -> void:
	for vertex_count: int in [300, 65536, 65537, 70000]:
		var vertices := PackedVector3Array()
		vertices.resize(vertex_count)
		for index in vertex_count:
			vertices[index] = Vector3(float(index % 97), float(index / 97), 0.0)
		var top := vertex_count - 1
		var indices := PackedInt32Array([0, 1, 2, top, top - 1, top - 2, 2, 1, top])
		var level := PackedInt32Array([top, top - 1, top - 2])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {0.5: level})
		var stored: Dictionary = RenderingServer.mesh_get_surface(mesh.get_rid(), 0)
		var lods: Array = stored.get("lods", [])
		_check(lods.size() == 1, "%d vertices: the engine kept %d LOD levels" % [vertex_count, lods.size()])
		if lods.size() != 1:
			continue
		var bytes: PackedByteArray = lods[0]["index_data"]
		var width := 2 if vertex_count <= 65536 else 4
		_check(bytes.size() == level.size() * width, "%d vertices: Godot stored %d bytes for %d indices, the decoder assumes %d-bit"
			% [vertex_count, bytes.size(), level.size(), width * 8])
		_check(CarShadowProxy._decode_indices(bytes, vertex_count) == level, "%d vertices: decoded LOD indices differ" % vertex_count)
		_check(CarShadowProxy._decode_indices(stored["index_data"], vertex_count) == indices, "%d vertices: decoded surface indices differ" % vertex_count)


func _check_refusals(p_path: String) -> void:
	var source := load(p_path) as ArrayMesh
	_check(source != null, "refusals: no sparrow mesh at %s" % p_path)
	if source == null:
		return
	var transparent := StandardMaterial3D.new()
	transparent.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_expect_refused("a transparent surface", source, func(visual: MeshInstance3D) -> void:
		visual.set_surface_override_material(1, transparent))
	var front := StandardMaterial3D.new()
	front.cull_mode = BaseMaterial3D.CULL_FRONT
	_expect_refused("mixed cull modes", source, func(visual: MeshInstance3D) -> void:
		visual.set_surface_override_material(2, front))
	_expect_refused("a material override", source, func(visual: MeshInstance3D) -> void:
		visual.material_override = StandardMaterial3D.new())
	var shader := ShaderMaterial.new()
	shader.shader = Shader.new()
	shader.shader.code = "shader_type spatial;\nvoid fragment() { ALBEDO = vec3(1.0); }\n"
	_expect_refused("a ShaderMaterial surface", source, func(visual: MeshInstance3D) -> void:
		visual.set_surface_override_material(0, shader))
	_expect_refused("a non-ArrayMesh", BoxMesh.new(), func(_visual: MeshInstance3D) -> void: pass)
	var unindexed := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	unindexed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	unindexed.surface_set_material(0, StandardMaterial3D.new())
	_expect_refused("an unindexed surface", unindexed, func(_visual: MeshInstance3D) -> void: pass)
	_check(CarShadowProxy.attach(null, "none") == null, "a null visual is refused")


func _expect_refused(p_case: String, p_mesh: Mesh, p_prepare: Callable) -> void:
	var visual := MeshInstance3D.new()
	visual.mesh = p_mesh
	p_prepare.call(visual)
	var proxy := CarShadowProxy.attach(visual, "refusal:" + p_case)
	_check(proxy == null, "%s: the proxy was attached" % p_case)
	_check(visual.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON and visual.get_child_count() == 0,
		"%s: the refused visual no longer casts by itself" % p_case)
	visual.free()


static func _offset(p_indices: PackedInt32Array, p_base: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(p_indices.size())
	for position in p_indices.size():
		out[position] = p_indices[position] + p_base
	return out


## Reference decoder, independent of the proxy's: Godot's index width rule.
static func _engine_decode(p_bytes: PackedByteArray, p_vertex_count: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if p_vertex_count > 65536:
		out.resize(p_bytes.size() / 4)
		for position in out.size():
			out[position] = p_bytes.decode_u32(position * 4)
		return out
	out.resize(p_bytes.size() / 2)
	for position in out.size():
		out[position] = p_bytes.decode_u16(position * 2)
	return out


func _check(p_condition: bool, p_message: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_message)


func _finish() -> void:
	print("CAR_SHADOW_PROXY_TEST ", JSON.stringify({"pass": _failures.is_empty() and _checks > 0, "checks": _checks,
		"failed": _failures.size(), "failures": _failures, "report": _report}))
	quit(0 if _failures.is_empty() and _checks > 0 else 1)
