extends RefCounted
## Headless CourseLook / CourseSceneInstance look checks. Nothing is added to
## the SceneTree, so no rendering or physics registration happens here; the
## real-renderer gate is capture_course_look.gd.

const Common := preload("res://tools/course_look_lab/course_look_lab_common.gd")
const CourseLook := preload("res://src/course/course_look.gd")
const CourseSceneInstance := preload("res://src/course/course_scene_instance.gd")
const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")

const SUMMARY_SCHEMA := "roadstorm.course_look_lab.summary.v1"
const MAX_MATERIALS_PER_COURSE := 16

class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(p_condition: bool, p_message: String) -> void:
		checks += 1
		if not p_condition and failures.size() < 40:
			failures.append(p_message)
		elif not p_condition:
			failures.append("...")

	func equal(p_actual: Variant, p_expected: Variant, p_message: String) -> void:
		check(p_actual == p_expected, "%s (got %s expected %s)" % [p_message, str(p_actual), str(p_expected)])

	func result() -> Dictionary:
		return {"case": name, "pass": failures.is_empty(), "checks": checks,
			"checks_failed": failures.size(), "failures": failures.duplicate(),
			"measurements": measurements.duplicate(true)}


func run_all() -> Dictionary:
	var results: Array[Dictionary] = []
	results.append(_base_palette())
	results.append(_looks())
	results.append(_refusals())
	results.append(_pairwise_palettes())
	for course_id in Common.COURSE_IDS:
		results.append(_course(course_id))
	results.append(_default_fallback())
	var checks := 0
	var failed := 0
	var passed := 0
	for result in results:
		checks += int(result["checks"])
		failed += int(result["checks_failed"])
		if bool(result["pass"]):
			passed += 1
		print("COURSE_LOOK_LAB_CASE ", JSON.stringify(result))
	return {
		"schema": SUMMARY_SCHEMA,
		"pass": failed == 0,
		"cases": results.size(),
		"cases_passed": passed,
		"checks": checks,
		"checks_failed": failed,
		"case_results": results,
	}


func _read_json(p_path: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(p_path))


func _base_document() -> Dictionary:
	return _read_json(CourseLook.PALETTE_DIR.path_join(CourseLook.BASE_PALETTE_FILE))


func _look_document(p_palette_id: String) -> Dictionary:
	return _read_json(CourseLook.PALETTE_DIR.path_join(p_palette_id + ".json"))


func _base_palette() -> Dictionary:
	var c := Case.new()
	c.name = "base_palette_budget"
	var base := _base_document()
	c.equal(base.get("schema"), CourseLook.BASE_PALETTE_SCHEMA, "base palette schema")
	var colors: Dictionary = base.get("colors", {})
	c.check(colors.size() >= 1 and colors.size() <= CourseLook.MAX_BASE_COLORS, "base palette holds 1..32 colours")
	c.equal(CourseLook.MAX_BASE_COLORS, 32, "budget constant is 32")
	var hexes := {}
	for name in colors:
		hexes[str(colors[name]).to_lower()] = true
	c.equal(hexes.size(), colors.size(), "base colours are distinct")
	c.measurements = {"base_color_count": colors.size()}
	return c.result()


func _looks() -> Dictionary:
	var c := Case.new()
	c.name = "look_documents_build"
	var ids: Array[String] = [""]
	ids.append_array(Common.COURSE_IDS)
	var digests := {}
	for course_id in ids:
		var first := CourseLook.load_look(course_id)
		var second := CourseLook.load_look(course_id)
		c.check(bool(first["ok"]), "look builds for '%s': %s" % [course_id, first.get("error", "")])
		if not bool(first["ok"]):
			continue
		var look: CourseLook.Look = first["look"]
		var expected_palette := CourseLook.DEFAULT_PALETTE_ID if course_id.is_empty() else course_id.trim_prefix("course.")
		c.equal(look.palette_id, expected_palette, "palette id for '%s'" % course_id)
		c.equal(look.course_id, course_id, "course id round trip")
		c.equal(look.digest.length(), 64, "look digest is SHA-256")
		c.equal(look.digest, (second["look"] as CourseLook.Look).digest, "look digest deterministic")
		c.check(look.used_base_colors().size() <= CourseLook.MAX_BASE_COLORS, "look uses at most 32 base colours")
		c.check(look.road_luminance_band.y < CourseLook.ROAD_LUMINANCE_CEILING, "authored road band below 0.6")
		for group in CourseLook.SURFACE_KEYS:
			for surface in CourseLook.SURFACE_KEYS[group]:
				c.check(look.has_surface(str(group), str(surface)), "%s maps %s.%s" % [expected_palette, group, surface])
		var nodes := CourseLook.make_environment_nodes(look)
		var world_environment: WorldEnvironment = nodes["world_environment"]
		var sun: DirectionalLight3D = nodes["sun"]
		var environment := world_environment.environment
		c.check(environment != null and environment.sky != null, "environment has a sky")
		c.check(environment.sky.sky_material is ProceduralSkyMaterial, "procedural sky")
		c.equal(environment.fog_enabled, float(look.environment_value("fog_density")) > 0.0, "fog enabled from density")
		c.equal(environment.tonemap_mode, CourseLook.TONEMAP_MODES[str(look.environment_value("tonemap"))], "tonemapper")
		c.check(is_equal_approx(environment.tonemap_exposure, float(look.environment_value("exposure"))), "exposure")
		c.check(sun.shadow_enabled == bool(look.environment_value("sun_shadows")), "sun shadows")
		c.check(is_equal_approx(sun.light_energy, float(look.environment_value("sun_energy"))), "sun energy")
		c.check(world_environment.get_parent() == null and sun.get_parent() == null, "environment nodes detached")
		world_environment.free()
		sun.free()
		digests[expected_palette] = look.digest
	c.equal(digests.size(), 7, "seven distinct palette ids")
	var unique := {}
	for key in digests:
		unique[digests[key]] = true
	c.equal(unique.size(), digests.size(), "every look digest differs")
	c.measurements = {"look_digests": digests}
	return c.result()


func _refusals() -> Dictionary:
	var c := Case.new()
	c.name = "refusal_controls"
	var base := _base_document()
	var riviera := _look_document("riviera_run")
	_expect(c, CourseLook.load_look("course.no_such_course"), "unknown_course", "unknown course id")
	_expect(c, CourseLook.load_look("riviera_run"), "bad_course_id", "course id without prefix")
	_expect(c, CourseLook.load_look("course.default"), "bad_course_id", "default is not a course")
	_expect(c, CourseLook.load_look("course.../base_palette"), "bad_course_id", "path traversal id")
	_expect(c, CourseLook.build(base, riviera, "course.alpine_switchback"), "course_mismatch", "mismatched course id")
	_expect(c, CourseLook.build(base, 42, "course.riviera_run"), "bad_look_document", "non-object look")
	_expect(c, CourseLook.build(null, riviera, "course.riviera_run"), "bad_base_palette", "non-object base")

	var extra := riviera.duplicate(true)
	extra["sparkle"] = true
	_expect(c, CourseLook.build(base, extra, "course.riviera_run"), "unknown_key", "unknown top-level key")
	var missing := riviera.duplicate(true)
	(missing["surfaces"] as Dictionary).erase("tree")
	_expect(c, CourseLook.build(base, missing, "course.riviera_run"), "missing_key", "missing surface group")
	var missing_surface := riviera.duplicate(true)
	(missing_surface["surfaces"]["tree"] as Dictionary).erase("tree_canopy")
	_expect(c, CourseLook.build(base, missing_surface, "course.riviera_run"), "missing_key", "missing surface key")
	var extra_surface := riviera.duplicate(true)
	extra_surface["surfaces"]["tree"]["tree_leaf"] = "pine"
	_expect(c, CourseLook.build(base, extra_surface, "course.riviera_run"), "unknown_key", "unknown surface key")
	var off_palette := riviera.duplicate(true)
	off_palette["surfaces"]["road"]["asphalt"] = "#333333"
	_expect(c, CourseLook.build(base, off_palette, "course.riviera_run"), "unknown_color", "hex instead of base colour")
	var bright_band := riviera.duplicate(true)
	bright_band["road_luminance_band"] = [0.2, 0.65]
	_expect(c, CourseLook.build(base, bright_band, "course.riviera_run"), "bad_value", "band above 0.6")
	var bad_fog := riviera.duplicate(true)
	bad_fog["environment"]["fog_density"] = 0.5
	_expect(c, CourseLook.build(base, bad_fog, "course.riviera_run"), "bad_value", "fog density out of range")
	var bad_tone := riviera.duplicate(true)
	bad_tone["environment"]["tonemap"] = "vivid"
	_expect(c, CourseLook.build(base, bad_tone, "course.riviera_run"), "bad_value", "unknown tonemapper")
	var bad_hex := riviera.duplicate(true)
	bad_hex["environment"]["sky_top"] = "blue"
	_expect(c, CourseLook.build(base, bad_hex, "course.riviera_run"), "bad_value", "malformed environment colour")

	var too_many := base.duplicate(true)
	too_many["colors"]["extra_colour"] = "#010203"
	_expect(c, CourseLook.build(too_many, riviera, "course.riviera_run"), "bad_base_palette", "33 base colours")
	var duplicate_hex := base.duplicate(true)
	var first_name := str((duplicate_hex["colors"] as Dictionary).keys()[0])
	var second_name := str((duplicate_hex["colors"] as Dictionary).keys()[1])
	duplicate_hex["colors"][second_name] = duplicate_hex["colors"][first_name]
	_expect(c, CourseLook.build(duplicate_hex, riviera, "course.riviera_run"), "bad_base_palette", "duplicate base colour")
	var wrong_budget := base.duplicate(true)
	wrong_budget["max_colors"] = 64
	_expect(c, CourseLook.build(wrong_budget, riviera, "course.riviera_run"), "bad_base_palette", "budget other than 32")

	_expect(c, CourseLook.bind(null, null), "bad_look", "bind without look")
	var look: CourseLook.Look = CourseLook.load_look("course.riviera_run")["look"]
	_expect(c, CourseLook.bind(look, {}), "bad_description", "bind without description")
	var bad := CourseSceneInstance.instantiate(null, look)
	c.equal(bad["code_name"], "bad_description", "instantiate(null, look) code")
	return c.result()


func _expect(p_case: Case, p_result: Dictionary, p_code: String, p_label: String) -> void:
	p_case.check(not bool(p_result.get("ok", true)), "%s is refused" % p_label)
	p_case.equal(p_result.get("code_name", ""), p_code, "%s refusal code" % p_label)
	p_case.check(not str(p_result.get("error", "")).is_empty(), "%s has an error message" % p_label)
	p_case.check(not p_result.has("look") and not p_result.has("binding"), "%s returns no partial result" % p_label)


func _pairwise_palettes() -> Dictionary:
	var c := Case.new()
	c.name = "pairwise_palette_distance"
	var signatures := {}
	for course_id in Common.COURSE_IDS:
		var loaded := CourseLook.load_look(course_id)
		if bool(loaded["ok"]):
			signatures[course_id] = Common.palette_signature((loaded["look"] as CourseLook.Look).to_dictionary())
	c.equal(signatures.size(), Common.COURSE_IDS.size(), "every course look loads")
	var distances := {}
	var minimum := INF
	for i in range(Common.COURSE_IDS.size()):
		for j in range(i + 1, Common.COURSE_IDS.size()):
			var a := Common.COURSE_IDS[i]
			var b := Common.COURSE_IDS[j]
			if not signatures.has(a) or not signatures.has(b):
				continue
			var distance := Common.palette_distance(signatures[a], signatures[b])
			distances["%s|%s" % [a, b]] = distance
			minimum = minf(minimum, distance)
			c.check(distance >= Common.MIN_PALETTE_DISTANCE, "%s vs %s palette distance %.4f" % [a, b, distance])
	c.equal(distances.size(), 15, "fifteen course pairs")
	c.measurements = {"minimum": minimum, "threshold": Common.MIN_PALETTE_DISTANCE, "distances": distances}
	return c.result()


func _course(p_course_id: String) -> Dictionary:
	var c := Case.new()
	c.name = "course_look_" + p_course_id.trim_prefix("course.")
	var built := Common.build_course(p_course_id)
	c.check(bool(built["ok"]), "course builds: %s" % built.get("error", ""))
	if not bool(built["ok"]):
		return c.result()
	var scene: CourseSceneBaker.SceneDescription = built["scene"]
	var description_digest := scene.digest
	var plain := CourseSceneInstance.instantiate(scene)
	var looked := CourseSceneInstance.instantiate_with_look(scene, p_course_id)
	c.check(bool(plain["ok"]) and bool(looked["ok"]), "plain and looked instantiation succeed: %s" % looked.get("error", ""))
	if not bool(plain["ok"]) or not bool(looked["ok"]):
		_free_result(plain)
		_free_result(looked)
		return c.result()
	c.equal(looked["summary"]["digest"], plain["summary"]["digest"], "scene instance digest unchanged by the look")
	c.equal(JSON.stringify(looked["summary"]), JSON.stringify(plain["summary"]), "summary identical with and without look")
	c.equal(scene.digest, description_digest, "description digest unchanged")
	c.equal(plain["look"], {}, "plain instantiation reports no look")
	var report: Dictionary = looked["look"]
	c.equal(report.get("palette_id"), p_course_id.trim_prefix("course."), "binding palette id")
	c.check(int(report.get("base_color_count", 99)) <= CourseLook.MAX_BASE_COLORS, "binding uses at most 32 base colours")
	c.check(int(report.get("material_count", 99)) <= MAX_MATERIALS_PER_COURSE, "small shared material set")
	var road: Dictionary = report.get("road", {})
	c.equal((road.get("closure_chunks", []) as Array).size(), 1, "one closure chunk on a closed course")
	c.check((road.get("spans", []) as Array).size() >= 1 and (road.get("spans", []) as Array).size() <= CourseLook.MAX_ROAD_SPANS, "road span table fits the shader")
	c.check(absf(float(road.get("course_length_m", 0.0)) - float(built["length_m"])) < 1.0e-3, "road course length matches the table")
	var root: Node3D = looked["root"]
	c.equal(root.get_meta(CourseSceneInstance.LOOK_PALETTE_META, ""), report.get("palette_id"), "root palette meta")
	c.check(looked["environment"] is WorldEnvironment and looked["sun"] is DirectionalLight3D, "environment and sun returned")
	var comparison := _compare_trees(c, plain["root"], root, scene)
	c.measurements = {
		"scene_digest": plain["summary"]["digest"],
		"look_digest": report.get("look_digest"),
		"material_count": report.get("material_count"),
		"base_color_count": report.get("base_color_count"),
		"road": road,
		"comparison": comparison,
	}
	_free_result(plain)
	_free_result(looked)
	return c.result()


## Walks the plain and looked trees in lockstep. Geometry, transforms,
## visibility, metadata and collision must match; only material overrides and
## element vertex colours may differ.
func _compare_trees(p_case: Case, p_plain: Node, p_looked: Node, p_scene: CourseSceneBaker.SceneDescription) -> Dictionary:
	var stats := {"mesh_instances": 0, "materialed": 0, "plain_materialed": 0, "meshes_compared": 0, "shapes_compared": 0}
	var compared_meshes := {}
	var stack: Array = [[p_plain, p_looked]]
	var look: CourseLook.Look = CourseLook.load_look(p_scene.course_id)["look"]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var a: Node = pair[0]
		var b: Node = pair[1]
		# Unnamed children get engine-generated "@Class@N" names that differ
		# between any two instantiations; compare explicit names only.
		var explicit_name := not str(a.name).begins_with("@")
		if a.get_class() != b.get_class() or (explicit_name and a.name != b.name) \
				or a.get_child_count() != b.get_child_count():
			p_case.check(false, "tree shape differs at %s" % str(a.name))
			continue
		if a is Node3D:
			if not (a as Node3D).transform.is_equal_approx((b as Node3D).transform) or (a as Node3D).visible != (b as Node3D).visible:
				p_case.check(false, "transform/visibility differs at %s" % str(a.name))
		for key in a.get_meta_list():
			if not b.has_meta(key) or b.get_meta(key) != a.get_meta(key):
				p_case.check(false, "metadata %s differs at %s" % [key, str(a.name)])
		if a is MeshInstance3D:
			stats["mesh_instances"] += 1
			var plain_mesh := a as MeshInstance3D
			var looked_mesh := b as MeshInstance3D
			if plain_mesh.material_override != null:
				stats["plain_materialed"] += 1
			if looked_mesh.material_override != null:
				stats["materialed"] += 1
			var key := "%d:%d" % [plain_mesh.mesh.get_instance_id(), looked_mesh.mesh.get_instance_id()]
			if not compared_meshes.has(key):
				compared_meshes[key] = true
				stats["meshes_compared"] += 1
				_compare_mesh(p_case, plain_mesh, looked_mesh, look, p_scene)
		if a is CollisionShape3D:
			stats["shapes_compared"] += 1
			var shape_a := (a as CollisionShape3D).shape as ConcavePolygonShape3D
			var shape_b := (b as CollisionShape3D).shape as ConcavePolygonShape3D
			if shape_a != shape_b and (shape_a == null or shape_b == null or shape_a.get_faces() != shape_b.get_faces()):
				p_case.check(false, "collision faces differ at %s" % str(a.get_parent().name))
		for index in range(a.get_child_count()):
			stack.append([a.get_child(index), b.get_child(index)])
	p_case.check(int(stats["mesh_instances"]) > 0, "trees contain mesh instances")
	p_case.equal(stats["materialed"], stats["mesh_instances"], "every looked MeshInstance3D has a material")
	p_case.equal(stats["plain_materialed"], 0, "plain instantiation assigns no material")
	p_case.check(int(stats["shapes_compared"]) > 0, "collision shapes compared")
	return stats


func _compare_mesh(
	p_case: Case, p_plain: MeshInstance3D, p_looked: MeshInstance3D, p_look: CourseLook.Look,
	p_scene: CourseSceneBaker.SceneDescription
) -> void:
	var arrays_a: Array = p_plain.mesh.surface_get_arrays(0)
	var arrays_b: Array = p_looked.mesh.surface_get_arrays(0)
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
		if arrays_a[slot] != arrays_b[slot]:
			p_case.check(false, "geometry array %d differs at %s" % [slot, str(p_plain.get_parent().get_parent().name)])
	p_case.check(arrays_a[Mesh.ARRAY_COLOR] == null, "plain mesh has no colour array")
	var described := _described_name(p_plain)
	if described.begins_with("Road/"):
		p_case.check(p_plain.mesh == p_looked.mesh, "road chunk mesh reused, not rebuilt")
		p_case.check(p_looked.material_override is ShaderMaterial, "road uses the road shader")
		return
	var colors: Variant = arrays_b[Mesh.ARRAY_COLOR]
	var vertices: PackedVector3Array = arrays_b[Mesh.ARRAY_VERTEX]
	p_case.check(colors is PackedColorArray and (colors as PackedColorArray).size() == vertices.size(), "element mesh has one colour per vertex")
	if described.begins_with("Shoulders/"):
		p_case.check(p_looked.material_override is ShaderMaterial, "shoulder uses the shoulder shader")
		return
	var node := p_scene.node(described)
	if node == null or not (colors is PackedColorArray):
		p_case.check(false, "described element node for %s" % described)
		return
	var element_key := str(node.mesh_ref.get("element_key", ""))
	var element: CourseSceneBaker.CourseGeneratorElement = p_scene.elements[element_key]
	var level := int(p_plain.get_parent().get_meta(&"course_lod_level", -1))
	var mesh_data: CourseSceneBaker.CourseGeneratorMesh = element.lod(level)
	var ids := mesh_data.surface_ids()
	var names: Array[String] = mesh_data.surface_names
	var packed: PackedColorArray = colors
	var mismatches := 0
	for index in range(ids.size()):
		var expected := p_look.color(element_key, names[ids[index]])
		if not packed[index].is_equal_approx(expected):
			mismatches += 1
	p_case.equal(mismatches, 0, "%s LOD %d vertex colours match the look" % [element_key, level])
	p_case.check(p_looked.material_override is StandardMaterial3D \
		and (p_looked.material_override as StandardMaterial3D).vertex_color_use_as_albedo, "%s uses vertex-colour albedo" % element_key)


func _described_name(p_node: Node) -> String:
	var node := p_node
	while node != null:
		if node.has_meta(&"course_description_name"):
			return str(node.get_meta(&"course_description_name"))
		node = node.get_parent()
	return ""


func _default_fallback() -> Dictionary:
	var c := Case.new()
	c.name = "default_palette_fallback"
	var built := Common.build_course("course.riviera_run")
	if not bool(built["ok"]):
		c.check(false, "Riviera builds")
		return c.result()
	var scene: CourseSceneBaker.SceneDescription = built["scene"]
	var fallback := CourseSceneInstance.instantiate_with_look(scene)
	c.check(bool(fallback["ok"]), "no course id instantiates: %s" % fallback.get("error", ""))
	if bool(fallback["ok"]):
		c.equal(fallback["look"]["palette_id"], CourseLook.DEFAULT_PALETTE_ID, "default palette used without a course id")
		c.equal((fallback["root"] as Node).get_meta(CourseSceneInstance.LOOK_PALETTE_META), CourseLook.DEFAULT_PALETTE_ID, "root records the default palette")
		c.equal((fallback["environment"] as WorldEnvironment).get_meta(&"course_look_palette_id"), CourseLook.DEFAULT_PALETTE_ID, "default environment")
	_free_result(fallback)
	var mismatch := CourseSceneInstance.instantiate_with_look(scene, "course.alpine_switchback")
	c.equal(mismatch["code_name"], "look_refused", "course id that disagrees with the scene is refused")
	c.check(mismatch["root"] == null and mismatch["environment"] == null and mismatch["sun"] == null, "refusal leaks no nodes")
	var unknown := CourseSceneInstance.instantiate_with_look(scene, "course.no_such_course")
	c.equal(unknown["code_name"], "look_refused", "unknown course id is refused, not defaulted")
	var bad_look := CourseSceneInstance.instantiate(scene, 42)
	c.equal(bad_look["code_name"], "bad_look", "non-look argument refused")
	c.equal(bad_look["root"], null, "bad look leaks no root")
	return c.result()


func _free_result(p_result: Dictionary) -> void:
	for key in ["root", "environment", "sun"]:
		var node: Variant = p_result.get(key)
		if node is Node and is_instance_valid(node) and (node as Node).get_parent() == null:
			(node as Node).free()
