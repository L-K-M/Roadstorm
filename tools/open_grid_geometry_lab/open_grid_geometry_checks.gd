class_name OpenGridGeometryLabChecks
extends RefCounted
## Focused descriptor/tree/static-ray checks. No driving or readiness claims.

const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")
const Progress := preload("res://src/course/course_progress.gd")
const Source := preload("res://src/course/road_source.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const Look := preload("res://src/course/course_look.gd")

const OPEN_FIXTURE := "res://tools/course_progress_lab/fixtures/course_progress_open_straight.json"
const CLOSED_FIXTURE := "res://content/courses/riviera_run.json"

class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}
	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)
	func equal(actual: Variant, expected: Variant, message: String) -> void:
		check(actual == expected, "%s (got %s expected %s)" % [message, str(actual), str(expected)])
	func close(actual: float, expected: float, message: String) -> void:
		check(absf(actual - expected) <= 1.0e-6, "%s (got %.9f expected %.9f)" % [message, actual, expected])
	func result() -> Dictionary:
		return {"case": name, "pass": failures.is_empty(), "checks": checks,
			"checks_failed": failures.size(), "failures": failures.duplicate(),
			"measurements": measurements.duplicate(true)}

func _non_idempotent_frame() -> Dictionary:
	var c := Case.new()
	c.name = "non_idempotent_frame_normalization"
	var baked := _bake(OPEN_FIXTURE, false)
	c.check(bool(baked.get("ok", false)), "independent open fixture bakes")
	if not bool(baked.get("ok", false)):
		return c.result()
	var scene: Baker.SceneDescription = baked["scene"]
	var sample: Progress.ProgressSample = scene.progress.progress_sample(0)
	var selected := Vector3.ZERO
	var random := RandomNumberGenerator.new()
	random.seed = 291
	for index in range(10000):
		var candidate := Vector3(random.randf_range(-1.0, 1.0),
			random.randf_range(-0.25, 0.25), random.randf_range(-1.0, 1.0))
		var once := candidate.normalized()
		var twice := once.normalized()
		if twice != twice.normalized():
			selected = once
			break
	c.check(selected != Vector3.ZERO, "fixture has a valid non-idempotent float32 direction")
	if selected == Vector3.ZERO:
		return c.result()
	sample._forward = selected
	sample._right = Vector3(-selected.z, 0.0, selected.x).normalized()
	sample._up = sample._right.cross(selected).normalized()
	var approach := Baker._build_open_grid_approach(scene.progress)
	c.check(approach.has("mesh"), "arbitrary normalized frame produces an approach")
	if not approach.has("mesh"):
		return c.result()
	var node: Baker.SceneNode = scene.node(Baker.OPEN_GRID_NODE_NAME)
	node._metadata = {"open_grid_approach": approach["descriptor"]}
	scene._meshes[Baker.OPEN_GRID_MESH_ID] = approach["mesh"]
	scene._shapes[Baker.OPEN_GRID_MESH_ID] = Baker._shape_from_mesh(approach["mesh"])
	var validated: Dictionary = Instance._validated_open_grid_mesh(node, scene)
	c.check(bool(validated.get("ok", false)), "baker-produced mesh passes validation: " + str(validated.get("error", "")))
	return c.result()


func _bake(path: String, closed: bool) -> Dictionary:
	var parsed: Dictionary = Source.parse_json(FileAccess.get_file_as_string(path))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "parse"}
	var sampled: Dictionary = Sampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "sample"}
	var framed: Dictionary = Frames.build_closed_frame_table(sampled["table"]) if closed \
		else Frames.build_open_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return {"ok": false, "error": "frames"}
	var baked := Baker.bake(framed["frame_table"], {
		"strip": {"max_segments_per_chunk": 1024},
		"progress": {"grid_columns": 3, "grid_rows": 2, "grid_column_spacing_m": 2.5,
			"grid_row_spacing_m": 3.0, "grid_max_slots": 6},
	})
	if not bool(baked.get("ok", false)):
		return {"ok": false, "error": "bake: %s %s" % [baked.get("error", ""), str(baked.get("diagnostic", {}))]}
	return baked

func run_all(tree: SceneTree) -> Dictionary:
	var results: Array[Dictionary] = []
	var open := _bake(OPEN_FIXTURE, false)
	if not bool(open.get("ok", false)):
		var c := Case.new()
		c.name = "open_setup"
		c.check(false, str(open["error"]))
		results.append(c.result())
	else:
		var scene: Baker.SceneDescription = open["scene"]
		results.append(_descriptor(scene))
		results.append(_non_idempotent_frame())
		results.append(_instance(scene))
		results.append(_validation(scene))
		results.append(_look(scene))
		results.append(await _ray(tree, scene))
		var closed := _bake(CLOSED_FIXTURE, true)
		if bool(closed.get("ok", false)):
			results.append(_closed(closed["scene"]))
		else:
			var c := Case.new()
			c.name = "closed_setup"
			c.check(false, str(closed["error"]))
			results.append(c.result())
	var checks := 0
	var failures := 0
	for result in results:
		checks += int(result["checks"])
		failures += int(result["checks_failed"])
		print("OPEN_GRID_GEOMETRY_LAB_CASE ", JSON.stringify(result))
	return {"schema": "roadstorm.open_grid_geometry_lab.summary.v1", "pass": failures == 0,
		"cases": results.size(), "checks": checks, "checks_failed": failures,
		"case_results": results.duplicate(true)}

func _descriptor(scene: Baker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "deterministic_descriptor"
	var progress_before := scene.progress.to_dictionary()
	var source_before := scene.source
	var node := scene.node(Baker.OPEN_GRID_NODE_NAME)
	c.check(node != null, "approach node exists under Road")
	if node == null:
		return c.result()
	c.equal(node.parent, "Road", "existing Road group parent")
	c.equal(node.node_kind, "mesh", "visible mesh role")
	c.equal(node.mesh_ref["kind"], "open_grid_approach", "distinct mesh kind")
	c.equal(node.collision["owner"], "road", "road collision owner")
	c.equal(node.collision["shape_ref"]["kind"], "scene_shape", "scene shape ref")
	c.equal(node.collision["shape_ref"]["shape_id"], "open_grid_approach", "distinct shape ref")
	c.check(scene.nodes_with_owner("road").has(Baker.OPEN_GRID_NODE_NAME), "road owner registration")
	var mesh: Baker.CourseGeneratorMesh = scene.meshes[Baker.OPEN_GRID_MESH_ID]
	c.equal(mesh.vertex_count, 4, "four approach vertices")
	c.equal(mesh.triangle_count, 2, "two approach triangles")
	var sample := scene.progress.progress_sample(0)
	var rear := INF
	for slot in scene.progress.start_grid.slots:
		rear = minf(rear, slot.station_s)
	rear -= Progress.OPEN_GRID_REAR_MARGIN_M
	var half := sample.width_m * 0.5
	var fl := sample.position - sample.right.normalized() * half
	var fr := sample.position + sample.right.normalized() * half
	var expected := PackedVector3Array([
		fl - sample.forward.normalized() * (sample.station_s - rear),
		fr - sample.forward.normalized() * (sample.station_s - rear), fl, fr,
	])
	c.check(mesh.vertices() == expected, "vertices use first sample frame, width and rearmost grid station minus margin")
	c.check(mesh.vertex(2) == fl and mesh.vertex(3) == fr, "seam vertices join road frame zero")
	c.equal(mesh.normal(0), sample.up.normalized(), "stored road up normal")
	var contained := true
	for vertex in mesh.vertices():
		contained = contained and scene.bounds.grow(0.001).has_point(vertex)
	c.check(contained, "scene bounds expand to include approach")
	var encoded := scene.to_dictionary()
	c.check(encoded["scene_meshes"].has("open_grid_approach"), "serialization includes scene mesh")
	c.equal(encoded["nodes"][scene.nodes.find(node)]["mesh_ref"]["kind"], "open_grid_approach", "serialization includes node ref")
	c.equal(scene.digest, Baker.sha256_hex(JSON.stringify(encoded)), "digest covers serialized approach")
	var repeat := _bake(OPEN_FIXTURE, false)
	c.check(bool(repeat.get("ok", false)), "repeat bake succeeds")
	if bool(repeat.get("ok", false)):
		c.equal(repeat["scene"].digest, scene.digest, "repeat digest deterministic")
		c.equal(repeat["scene"].to_dictionary(), encoded, "repeat serialization deterministic")
	c.check(scene.progress.to_dictionary() == progress_before, "progress source remains immutable")
	c.equal(scene.source, source_before, "scene source remains immutable")
	var copy := scene.source
	copy["frame_count"] = -1
	c.check(scene.source["frame_count"] > 0, "source getter is copy-safe")
	c.measurements = {"rear_station_s": rear, "seam_station_s": sample.station_s,
		"width_m": sample.width_m, "digest": scene.digest}
	return c.result()

func _instance(scene: Baker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "visible_mesh_and_collision"
	var built := Instance.instantiate(scene)
	c.check(bool(built["ok"]), "instantiate: %s" % built.get("error", ""))
	if not bool(built["ok"]):
		return c.result()
	var root: Node3D = built["root"]
	var node := root.get_node_or_null("Road/OpenGridApproach")
	c.check(node != null, "visible approach node instantiated")
	if node == null:
		root.free()
		return c.result()
	var render := node.get_node_or_null("LOD_0/Instance_0000") as MeshInstance3D
	var body := node.get_node_or_null("Collision_road") as StaticBody3D
	var shape_node: CollisionShape3D = null
	if body != null:
		for child in body.get_children():
			if child is CollisionShape3D:
				shape_node = child
				break
	c.check(render != null and render.visible, "visible mesh instance exists")
	c.check(body != null and shape_node != null, "static road collision exists")
	var mesh: Baker.CourseGeneratorMesh = scene.meshes[Baker.OPEN_GRID_MESH_ID]
	var faces := PackedVector3Array()
	for triangle in range(mesh.triangle_count):
		for corner in range(3):
			faces.append(mesh.vertex(mesh.index(triangle * 3 + corner)))
	c.check(shape_node != null and shape_node.shape is ConcavePolygonShape3D, "concave static shape")
	if render != null and shape_node != null:
		var arrays := render.mesh.surface_get_arrays(0)
		c.check(arrays[Mesh.ARRAY_VERTEX] == mesh.vertices(), "rendered vertices equal descriptor")
		c.check(arrays[Mesh.ARRAY_INDEX] == mesh.indices(), "rendered indices equal descriptor")
		c.check(shape_node.shape.get_faces() == faces, "collision faces equal rendered indexed triangles")
		c.check(built["summary"]["bounds"]["position"][1] <= mesh.bounds.position.y, "instance summary preserves expanded bounds")
	c.equal(node.get_parent().name, "Road", "actual parent is Road")
	root.free()
	return c.result()

func _validation(scene: Baker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "descriptor_validation"
	var original := scene.node(Baker.OPEN_GRID_NODE_NAME)
	var metadata := original.metadata
	metadata["open_grid_approach"]["width_m"] = float(metadata["open_grid_approach"]["width_m"]) + 1.0
	var replacement := Baker.SceneNode.make(original.name, original.parent, original.node_kind,
		original.transform, original.mesh_ref, original.lod, original.instances,
		original.collision, original.surface_ids, metadata)
	var nodes: Array[Baker.SceneNode] = []
	for node in scene.nodes:
		nodes.append(replacement if node.name == original.name else node)
	var changed := Baker.SceneDescription.make(scene.course_id, scene.revision, scene.closed,
		scene.source, nodes, scene.to_dictionary()["collision"], scene.markers, scene.bounds,
		scene.elements, scene.shapes, scene.strip_bake, scene.progress,
		{"open_grid_test": true}, {"collision": "test"}, scene.meshes)
	var built := Instance.instantiate(changed)
	c.check(not bool(built["ok"]), "tampered approach width is refused before tree creation")
	c.equal(built.get("code_name", ""), "bad_mesh_reference", "validation refusal code")
	var mesh: Baker.CourseGeneratorMesh = scene.meshes[Baker.OPEN_GRID_MESH_ID]
	var bad_mesh := Baker.CourseGeneratorMesh.make(mesh.vertices(), mesh.normals(), mesh.uvs(),
		PackedInt32Array([0, 2, 1, 0, 3, 2]), mesh.surface_ids(), mesh.surface_names)
	c.check(bad_mesh != null, "overlapping two-triangle control is structurally valid")
	if bad_mesh != null:
		var bad_meshes := scene.meshes
		bad_meshes[Baker.OPEN_GRID_MESH_ID] = bad_mesh
		var bad_shapes := scene.shapes
		bad_shapes[Baker.OPEN_GRID_MESH_ID] = Baker._shape_from_mesh(bad_mesh)
		var bad_scene := Baker.SceneDescription.make(scene.course_id, scene.revision, scene.closed,
			scene.source, scene.nodes, scene.to_dictionary()["collision"], scene.markers, scene.bounds,
			scene.elements, bad_shapes, scene.strip_bake, scene.progress,
			{"open_grid_test": true}, {"collision": "test"}, bad_meshes)
		var bad_built := Instance.instantiate(bad_scene)
		c.check(not bool(bad_built["ok"]), "overlapping approach triangles are refused")
		if bool(bad_built["ok"]):
			bad_built["root"].free()
	return c.result()

func _look(scene: Baker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "bound_road_material"
	var loaded := Look.load_look("")
	c.check(bool(loaded.get("ok", false)), "default look loads")
	if not bool(loaded.get("ok", false)):
		return c.result()
	var built := Instance.instantiate(scene, loaded["look"])
	c.check(bool(built["ok"]), "look instantiate: %s" % built.get("error", ""))
	if not bool(built["ok"]):
		return c.result()
	var root: Node3D = built["root"]
	var render := root.get_node_or_null("Road/OpenGridApproach/LOD_0/Instance_0000") as MeshInstance3D
	var chunk := root.get_node_or_null("Road/Chunk_000/LOD_0/Instance_0000") as MeshInstance3D
	c.check(render != null and chunk != null, "both road meshes exist")
	if render != null and chunk != null:
		c.check(render.material_override != null, "approach has bound material")
		c.check(render.material_override == chunk.material_override, "approach reuses road material")
	root.free()
	return c.result()

func _ray(tree: SceneTree, scene: Baker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "downward_static_ray"
	var viewport := SubViewport.new()
	viewport.world_3d = World3D.new()
	viewport.own_world_3d = true
	tree.root.add_child(viewport)
	var built := Instance.instantiate(scene)
	c.check(bool(built["ok"]), "ray scene instantiates")
	if not bool(built["ok"]):
		viewport.queue_free()
		return c.result()
	viewport.add_child(built["root"])
	for body in built["root"].find_children("*", "StaticBody3D", true, false):
		body.collision_layer = 1
		body.collision_mask = 1
	await tree.process_frame
	await tree.physics_frame
	await tree.physics_frame
	await tree.physics_frame
	var sample := scene.progress.progress_sample(0)
	var midpoint: Vector3 = sample.position - sample.forward.normalized() * 2.0
	midpoint += sample.up.normalized() * 5.0
	var query := PhysicsRayQueryParameters3D.create(midpoint, midpoint - sample.up.normalized() * 10.0, 1)
	var hit: Dictionary = (built["root"] as Node3D).get_world_3d().direct_space_state.intersect_ray(query)
	c.check(not hit.is_empty(), "downward ray hits static approach behind frame zero")
	if not hit.is_empty():
		c.check(hit["collider"] is StaticBody3D, "ray collider is a StaticBody3D")
		c.equal(hit["collider"].get_meta(&"course_collision_owner"), "road", "ray collider owned by road")
		c.equal(hit["collider"].get_meta(&"course_description_name"), Baker.OPEN_GRID_NODE_NAME, "ray hits approach node")
		c.close(hit["position"].distance_to(midpoint - sample.up.normalized() * 5.0), 0.0, "ray hits road elevation")
	c.measurements = {"engine": ProjectSettings.get_setting("physics/3d/physics_engine"),
		"hit": not hit.is_empty()}
	built["root"].free()
	viewport.queue_free()
	return c.result()

func _closed(scene: Baker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "closed_course_absence"
	c.check(scene.closed, "fixture is closed")
	c.check(scene.node(Baker.OPEN_GRID_NODE_NAME) == null, "no approach node on closed course")
	c.check(not scene.meshes.has(Baker.OPEN_GRID_MESH_ID), "no approach scene mesh on closed course")
	c.check(not scene.shapes.has(Baker.OPEN_GRID_MESH_ID), "no approach shape on closed course")
	c.check(not scene.to_dictionary().get("scene_meshes", {}).has(Baker.OPEN_GRID_MESH_ID), "closed serialization omits approach")
	c.check(not scene.nodes_with_owner("road").has(Baker.OPEN_GRID_NODE_NAME), "closed road owner unchanged")
	var built := Instance.instantiate(scene)
	c.check(bool(built["ok"]), "closed course still instantiates")
	if bool(built["ok"]):
		c.check(not built["root"].has_node("Road/OpenGridApproach"), "closed tree has no approach")
		built["root"].free()
	return c.result()
