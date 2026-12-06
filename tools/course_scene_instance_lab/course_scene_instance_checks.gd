class_name CourseSceneInstanceLabChecks
extends RefCounted
## Headless validation of off-tree CourseSceneInstance construction. The root is
## never added to SceneTree, so no physics registration or rendering occurs.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")
const CourseSceneInstance := preload("res://src/course/course_scene_instance.gd")
const CourseLook := preload("res://src/course/course_look.gd")

const RIVIERA_PATH := "res://content/courses/riviera_run.json"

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
	func vector_close(actual: Vector3, expected: Vector3, message: String) -> void:
		close(actual.distance_to(expected), 0.0, message)
	func result() -> Dictionary:
		return {"case": name, "pass": failures.is_empty(), "checks": checks,
			"checks_failed": failures.size(), "failures": failures.duplicate(),
			"measurements": measurements.duplicate()}

var total_checks := 0
var total_failures := 0
var results: Array[Dictionary] = []

func run_all() -> Dictionary:
	var loaded := _load_riviera()
	var case_results: Array[Dictionary] = []
	if not bool(loaded["ok"]):
		var failed := Case.new()
		failed.name = "riviera_input"
		failed.check(false, str(loaded["error"]))
		case_results.append(failed.result())
	else:
		var scene: CourseSceneBaker.SceneDescription = loaded["scene"]
		case_results.append(_riviera(scene))
		case_results.append(_determinism(scene))
		case_results.append(_refusals(scene))
		case_results.append(_look_application(scene))
		case_results.append(_scenery_multimeshes(scene))
	for result in case_results:
		results.append(result)
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print("COURSE_SCENE_INSTANCE_LAB_CASE ", JSON.stringify(result))
	return {
		"schema": "roadstorm.course_scene_instance_lab.summary.v1",
		"pass": total_failures == 0,
		"cases": case_results.size(),
		"cases_passed": case_results.size() - _failed_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"inputs": [RIVIERA_PATH, CourseLook.PALETTE_DIR],
		"case_results": case_results.duplicate(),
	}

func _failed_count() -> int:
	var count := 0
	for result in results:
		if not bool(result["pass"]):
			count += 1
	return count

func _load_riviera() -> Dictionary:
	var text := FileAccess.get_file_as_string(RIVIERA_PATH)
	var parsed: Dictionary = RoadSourceDocument.parse_json(text)
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "Riviera JSON parse failed"}
	var sampled: Dictionary = RoadArcSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "Riviera sampling failed"}
	var built: Dictionary = RoadTransportFrame.build_closed_frame_table(sampled["table"])
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "Riviera frame table failed"}
	var baked := CourseSceneBaker.bake(built["frame_table"])
	if not bool(baked.get("ok", false)):
		return {"ok": false, "error": "Riviera scene bake failed: %s" % baked["error"]}
	return {"ok": true, "scene": baked["scene"]}

func _riviera(p_scene: CourseSceneBaker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "riviera_closed_instantiation"
	var built := CourseSceneInstance.instantiate(p_scene)
	c.check(bool(built["ok"]), "Riviera instantiation succeeds: %s %s" % [built.get("error", ""), str(built.get("diagnostic", {}))])
	if not bool(built["ok"]):
		return c.result()
	var root: Node3D = built["root"]
	var summary: Dictionary = built["summary"]
	c.equal(root.get_parent(), null, "returned root is detached")
	c.equal(root.name, "Course", "root Godot name")
	c.equal(root.get_meta(&"course_description_name"), "Course", "root logical name")
	c.equal(summary["node_count"], p_scene.node_count, "summary described node count")
	c.check(summary["digest"].length() == 64, "tree digest is SHA-256")
	c.check(not summary["bounds"]["position"].has(NAN) and not summary["bounds"]["size"].has(NAN), "summary bounds finite")
	for key in ["position", "size"]:
		for component in summary["bounds"][key]:
			c.check(is_finite(component), "finite bound component")
	var described_nodes: Dictionary = {}
	for node in p_scene.nodes:
		described_nodes[node.name] = node
	var actual_nodes := _described_nodes(root)
	c.equal(actual_nodes.size(), p_scene.node_count, "one actual node per description")
	var mesh_node_count := 0
	var mesh_instance_count := 0
	var body_count := 0
	var shape_count := 0
	for described in p_scene.nodes:
		var path := _tree_path(described, described_nodes)
		var actual := root.get_node_or_null(NodePath(path))
		c.check(actual != null, "node exists: %s" % described.name)
		if actual == null:
			continue
		c.equal(actual.get_meta(&"course_description_name"), described.name, "logical name preserved")
		c.equal(actual.get_meta(&"course_node_kind"), described.node_kind, "role preserved")
		c.check(actual is Node3D, "described node is Node3D")
		c.check(actual.transform.is_equal_approx(described.transform), "local transform preserved")
		var expected_parent: Node = null if described.parent.is_empty() else root.get_node_or_null(NodePath(_tree_path(described_nodes[described.parent], described_nodes)))
		c.equal(actual.get_parent(), expected_parent, "explicit parent preserved")
		if described.node_kind == "mesh":
			mesh_node_count += 1
			var lod_count := 1 if described.mesh_ref.get("kind") == "strip_chunk" else int(described.lod.get("lod_count", 0))
			c.equal(actual.get_child_count(), lod_count + (0 if described.collision.is_empty() else 1), "LOD/collision child count")
			var expected_node_instances := 1 if described.mesh_ref.get("kind") == "strip_chunk" else described.instances.size()
			mesh_instance_count += expected_node_instances
			var visible_count := 0
			for level in range(lod_count):
				var lod_path := path + "/LOD_%d" % level
				c.check(root.has_node(lod_path), "LOD child exists")
				if not root.has_node(lod_path):
					continue
				var lod_node := root.get_node(lod_path)
				c.check(lod_node is Node3D, "LOD render group is Node3D")
				c.equal(lod_node.get_meta(&"course_lod_level"), level, "LOD level metadata")
				if lod_node.visible:
					visible_count += 1
				var expected_children := 1 if described.mesh_ref.get("kind") == "strip_chunk" else described.instances.size()
				c.equal(lod_node.get_child_count(), expected_children, "instance child count")
				for index in range(mini(expected_children, lod_node.get_child_count())):
					var render_node := lod_node.get_child(index)
					c.check(render_node is MeshInstance3D, "instance is MeshInstance3D")
					var render_mesh: Mesh = (render_node as MeshInstance3D).mesh
					c.check(render_mesh != null and render_mesh.get_surface_count() == 1, "one geometry surface")
					if described.mesh_ref.get("kind") == "strip_chunk":
						var chunk: CourseSceneBaker.RoadStripBaker.Chunk = p_scene.strip_bake.chunks[int(described.mesh_ref["chunk_index"])]
						c.equal(render_mesh, chunk.mesh, "strip mesh reused without rebaking")
						c.equal((render_mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size(), chunk.vertex_count(), "strip vertex count preserved")
						c.equal((render_mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3, chunk.triangle_count(), "strip triangle count preserved")
					else:
						var element: CourseSceneBaker.CourseGeneratorElement = p_scene.elements[described.mesh_ref["element_key"]]
						var mesh_data: CourseSceneBaker.CourseGeneratorMesh = element.lod(level)
						c.equal((render_mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size(), mesh_data.vertex_count, "LOD vertex count preserved")
						c.equal((render_mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3, mesh_data.triangle_count, "LOD triangle count preserved")
						c.equal(render_node.get_meta(&"course_instance_index"), index, "instance index preserved")
						c.equal(render_node.get_meta(&"course_instance_variation"), int(described.instances[index].get("variation", 0)), "variation preserved")
						c.check(_transforms_close(render_node.transform, _descriptor_transform(described.instances[index])), "instance transform preserved")
			# Compact repeated elements draw every level inside its distance
			# band; course-spanning elements keep only LOD 0.
			var expected_visible := 1
			for record in summary["lod_visibility"]["elements"]:
				if record["description_name"] == described.name and bool(record["banded"]):
					expected_visible = lod_count
			c.equal(visible_count, expected_visible, "banded elements show every LOD, others only LOD 0")
		if not described.collision.is_empty():
			body_count += 1
			var bodies := _children_of_type(actual, "StaticBody3D")
			c.equal(bodies.size(), 1, "one collision body per owning node")
			for body in bodies:
				c.equal(body.get_meta(&"course_collision_owner"), described.collision["owner"], "owner recorded on body")
				var shapes := _children_of_type(body, "CollisionShape3D")
				var expected_shapes := 1
				if described.collision.get("shape_kind") == "instanced_concave_polygon":
					expected_shapes = described.instances.size()
				c.equal(shapes.size(), expected_shapes, "collision shape count")
				for shape_node in shapes:
					shape_count += 1
					c.check(shape_node.shape is ConcavePolygonShape3D, "concave collision shape")
					c.check((shape_node.shape as ConcavePolygonShape3D).get_faces().size() > 0, "collision shape has faces")
				var ref_kind: String = described.collision["shape_ref"].get("kind", "")
				if ref_kind == "scene_shape" and not shapes.is_empty():
					c.equal(shapes[0].shape, p_scene.shapes[described.collision["shape_ref"]["shape_id"]], "described scene shape reused")
	c.equal(summary["mesh_node_count"], mesh_node_count, "summary mesh node count")
	c.equal(summary["mesh_instance_count"], mesh_instance_count, "summary mesh instance count")
	c.equal(summary["collision_body_count"], body_count, "summary collision body count")
	c.equal(summary["collision_shape_count"], shape_count, "summary collision shape count")
	for owner in p_scene.collision_owners:
		c.equal(summary["collision_bodies_by_owner"][owner], p_scene.nodes_by_owner[owner].size(), "owner body count: %s" % owner)
	c.measurements = summary.duplicate(true)
	root.free()
	return c.result()

func _determinism(p_scene: CourseSceneBaker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "deterministic_rebuild"
	var first := CourseSceneInstance.instantiate(p_scene)
	var second := CourseSceneInstance.instantiate(p_scene)
	c.equal(bool(first["ok"]), bool(second["ok"]), "both rebuilds accepted")
	if bool(first["ok"]) and bool(second["ok"]):
		c.equal(first["summary"]["digest"], second["summary"]["digest"], "tree digest deterministic")
		c.equal(JSON.stringify(first["summary"]), JSON.stringify(second["summary"]), "summary deterministic")
		c.equal(first["summary"]["node_count"], second["summary"]["node_count"], "node count deterministic")
		var digest: String = first["summary"]["digest"]
		var copy := p_scene.node("Shoulders/Ribbon")
		c.check(copy != null, "mesh node available for copy-safety probe")
		if copy != null:
			var changed := CourseSceneBaker.SceneNode.make(copy.name, copy.parent, copy.node_kind,
				Transform3D(Basis.IDENTITY, Vector3.RIGHT * 10.0), copy.mesh_ref, copy.lod,
				copy.instances, copy.collision, copy.surface_ids, copy.metadata)
			c.check(not changed.transform.is_equal_approx(copy.transform), "node copy mutation stays local")
		var rebuilt := CourseSceneInstance.instantiate(p_scene)
		c.equal(rebuilt["summary"]["digest"], digest, "description unchanged by copy probe")
		(first["root"] as Node).free()
		(second["root"] as Node).free()
		(rebuilt["root"] as Node).free()
	c.equal(CourseSceneInstance.Refusal.BAD_DESCRIPTION, 1, "stable bad-description code")
	return c.result()

func _refusals(p_scene: CourseSceneBaker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "refusal_controls"
	for value in [null, {}, 42]:
		var result := CourseSceneInstance.instantiate(value)
		c.check(not bool(result["ok"]), "invalid description refused")
		c.equal(result["code_name"], "bad_description", "invalid description code")
		c.equal(result["root"], null, "invalid description has no root")
	var no_collision := CourseSceneBaker.bake(
		_load_table_frame(), {CourseSceneBaker.OPTION_COLLISION_OWNERS: []}
	)
	c.check(not bool(no_collision.get("ok", false)), "no-collision bake refused")
	c.equal(no_collision.get("code_name", ""), "missing_collision_owner", "no-collision stable code")
	c.equal(no_collision.get("scene", {}), null, "no-collision has no description")
	return c.result()

## Applying a CourseLook changes materials and element vertex colours only:
## same summary digest, same tree, same geometry arrays, same collision.
func _look_application(p_scene: CourseSceneBaker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "look_application"
	c.equal(CourseSceneInstance.Refusal.BAD_COLLISION_REFERENCE, 4, "existing refusal codes unchanged")
	c.equal(CourseSceneInstance.Refusal.BAD_LOOK, 5, "stable bad-look code")
	c.equal(CourseSceneInstance.Refusal.LOOK_REFUSED, 6, "stable look-refused code")
	var loaded := CourseLook.load_look("course.riviera_run")
	c.check(bool(loaded["ok"]), "Riviera look loads: %s" % loaded.get("error", ""))
	if not bool(loaded["ok"]):
		return c.result()
	var plain := CourseSceneInstance.instantiate(p_scene)
	var looked := CourseSceneInstance.instantiate(p_scene, loaded["look"])
	c.check(bool(plain["ok"]) and bool(looked["ok"]), "plain and looked instantiation succeed")
	if not bool(plain["ok"]) or not bool(looked["ok"]):
		return c.result()
	c.equal(looked["summary"]["digest"], plain["summary"]["digest"], "summary digest unchanged by the look")
	c.equal(JSON.stringify(looked["summary"]), JSON.stringify(plain["summary"]), "summary identical")
	c.equal(plain["look"], {}, "plain result reports no look")
	c.equal(looked["look"]["palette_id"], "riviera_run", "binding palette id")
	c.check(int(looked["look"]["base_color_count"]) <= CourseLook.MAX_BASE_COLORS, "at most 32 base colours")
	c.check(looked.get("environment") == null, "instantiate() itself builds no environment")
	var plain_meshes := _mesh_instances(plain["root"])
	var looked_meshes := _mesh_instances(looked["root"])
	c.equal(looked_meshes.size(), plain_meshes.size(), "same mesh instance count")
	var compared := {}
	var materialed := 0
	var plain_materialed := 0
	var plain_colored := 0
	for index in range(mini(plain_meshes.size(), looked_meshes.size())):
		var a: MeshInstance3D = plain_meshes[index]
		var b: MeshInstance3D = looked_meshes[index]
		if a.material_override != null:
			plain_materialed += 1
		if b.material_override != null:
			materialed += 1
		if not a.transform.is_equal_approx(b.transform) or a.is_visible_in_tree() != b.is_visible_in_tree():
			c.check(false, "mesh instance transform/visibility differs: %s" % a.get_path())
		var key := "%d:%d" % [a.mesh.get_instance_id(), b.mesh.get_instance_id()]
		if compared.has(key):
			continue
		compared[key] = true
		var arrays_a: Array = a.mesh.surface_get_arrays(0)
		var arrays_b: Array = b.mesh.surface_get_arrays(0)
		for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
			c.check(arrays_a[slot] == arrays_b[slot], "geometry array %d identical" % slot)
		if arrays_a[Mesh.ARRAY_COLOR] != null:
			plain_colored += 1
		var described := str(a.get_parent().get_parent().get_meta(&"course_description_name", ""))
		if described.begins_with("Road/"):
			c.check(b.mesh == a.mesh, "road chunk mesh reused under the look")
		else:
			c.check(arrays_b[Mesh.ARRAY_COLOR] is PackedColorArray \
				and (arrays_b[Mesh.ARRAY_COLOR] as PackedColorArray).size() == (arrays_b[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(),
				"element mesh carries one look colour per vertex")
	c.equal(plain_materialed, 0, "plain instantiation assigns no material")
	c.equal(plain_colored, 0, "plain meshes carry no colour array")
	c.equal(materialed, looked_meshes.size(), "every looked mesh instance has a material")
	var plain_shapes := _children_of_class(plain["root"], "CollisionShape3D")
	var looked_shapes := _children_of_class(looked["root"], "CollisionShape3D")
	c.equal(looked_shapes.size(), plain_shapes.size(), "same collision shape count")
	var shape_mismatch := 0
	for index in range(mini(plain_shapes.size(), looked_shapes.size())):
		var shape_a := (plain_shapes[index] as CollisionShape3D).shape as ConcavePolygonShape3D
		var shape_b := (looked_shapes[index] as CollisionShape3D).shape as ConcavePolygonShape3D
		if shape_a != shape_b and shape_a.get_faces() != shape_b.get_faces():
			shape_mismatch += 1
	c.equal(shape_mismatch, 0, "collision faces identical")
	(plain["root"] as Node).free()
	(looked["root"] as Node).free()

	var fallback := CourseSceneInstance.instantiate_with_look(p_scene)
	c.check(bool(fallback["ok"]), "instantiate_with_look without a course id succeeds")
	if bool(fallback["ok"]):
		c.equal(fallback["look"]["palette_id"], CourseLook.DEFAULT_PALETTE_ID, "default palette without a course id")
		c.check(fallback["environment"] is WorldEnvironment and (fallback["environment"] as Node).get_parent() == null, "detached WorldEnvironment")
		c.check(fallback["sun"] is DirectionalLight3D and (fallback["sun"] as Node).get_parent() == null, "detached sun")
		c.equal(fallback["summary"]["digest"], plain["summary"]["digest"], "fallback digest unchanged")
		(fallback["root"] as Node).free()
		(fallback["environment"] as Node).free()
		(fallback["sun"] as Node).free()
	var matched := CourseSceneInstance.instantiate_with_look(p_scene, "course.riviera_run")
	c.check(bool(matched["ok"]), "instantiate_with_look with the matching course id succeeds")
	if bool(matched["ok"]):
		c.equal(matched["look"]["palette_id"], "riviera_run", "course palette with a course id")
		(matched["root"] as Node).free()
		(matched["environment"] as Node).free()
		(matched["sun"] as Node).free()
	var mismatch := CourseSceneInstance.instantiate_with_look(p_scene, "course.alpine_switchback")
	c.equal(mismatch["code_name"], "look_refused", "mismatched course id refused")
	c.check(mismatch["root"] == null and mismatch["environment"] == null and mismatch["sun"] == null, "refusal leaks no nodes")
	var bad := CourseSceneInstance.instantiate(p_scene, "riviera")
	c.equal(bad["code_name"], "bad_look", "non-look argument refused")
	c.equal(bad["root"], null, "bad look has no root")
	c.measurements = {
		"meshes_compared": compared.size(),
		"mesh_instances": looked_meshes.size(),
		"collision_shapes": looked_shapes.size(),
		"look_digest": loaded["look"].digest,
	}
	return c.result()

func _scenery_multimeshes(p_scene: CourseSceneBaker.SceneDescription) -> Dictionary:
	var c := Case.new()
	c.name = "scenery_multimeshes"
	var built := CourseSceneInstance.instantiate_with_scenery_multimeshes(p_scene)
	c.check(bool(built["ok"]), "scenery instantiation succeeds: %s" % built.get("error", ""))
	if not bool(built["ok"]):
		return c.result()
	var plain := CourseSceneInstance.instantiate(p_scene)
	c.check(bool(plain["ok"]), "legacy instantiation still succeeds")
	var root: Node3D = built["root"]
	var report: Dictionary = built["summary"]["scenery_multimeshes"]
	c.check(int(report["multimesh_count"]) > 0, "actual repeated scenery uses MultiMesh")
	c.check(int(report["individual_fallback_count"]) == 0, "identity baked scenery needs no fallback")
	c.equal(built["summary"]["collision_shape_count"], plain["summary"]["collision_shape_count"], "collision shape count unchanged")
	c.equal(built["summary"]["collision_bodies_by_owner"], plain["summary"]["collision_bodies_by_owner"], "native collision ownership unchanged")
	var by_name := {}
	for node in p_scene.nodes:
		by_name[node.name] = node
	var validated_instances := 0
	var near_count := 0
	var far_count := 0
	var max_origin_error := 0.0
	var roundtrip_cells := 0
	var camera := Vector3.ZERO
	for described in p_scene.nodes:
		if CourseSceneInstance._is_repeated_scenery(described):
			camera = _descriptor_transform(described.instances[0]).origin
			break
	var groups: Array = report["groups"]
	c.equal(groups.size(), int(report["multimesh_count"]), "every MultiMesh reported once")
	var banded_names := {}
	for record in built["summary"]["lod_visibility"]["elements"]:
		banded_names[record["description_name"]] = bool(record["banded"])
	# Bridge piers: one merged mesh per spatial cell, unbanded under the deck.
	var merged_groups: Array = report["merged_groups"]
	c.equal(merged_groups.size(), int(report["merged_mesh_count"]), "every merged cell reported once")
	c.check(not merged_groups.is_empty(), "bridge piers are merged per spatial cell")
	c.equal(banded_names.get("Bridge/Piers", true), false, "bridge piers stay unbanded under the course-spanning deck")
	var merged_instances := 0
	for group in merged_groups:
		c.equal(group["description_name"], "Bridge/Piers", "only bridge piers are merged")
		var described: CourseSceneBaker.SceneNode = by_name[group["description_name"]]
		var level := int(group["lod_level"])
		var found: MeshInstance3D = null
		for child in _described_nodes(root)[described.name].get_node("LOD_%d" % level).get_children():
			if child is MeshInstance3D and child.get_meta(&"course_scenery_cell", null) == Vector3i(group["cell"][0], group["cell"][1], group["cell"][2]):
				found = child
		c.check(found != null, "reported merged cell exists")
		if found == null:
			continue
		var mesh_data: CourseSceneBaker.CourseGeneratorMesh = p_scene.elements[described.mesh_ref["element_key"]].lod(level)
		var arrays: Array = found.mesh.surface_get_arrays(0)
		c.equal((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), int(group["count"]) * mesh_data.vertex_count, "merged cell holds each pier's vertices once")
		c.equal((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, int(group["count"]) * mesh_data.triangle_count, "merged cell holds each pier's triangles once")
		c.check((group["visibility_band"] as Dictionary).is_empty() and found.visibility_range_end == 0.0 and found.visibility_parent.is_empty(), "merged pier cell has no distance range")
		c.check(found.custom_aabb.grow(1.0e-3).encloses(found.mesh.get_aabb()), "merged cell bounds enclose its mesh")
		merged_instances += int(group["count"])
	c.equal(merged_instances, int(report["merged_instance_count"]), "merged instance count reported")
	c.equal(merged_instances, (p_scene.elements["bridge_piers"] as CourseSceneBaker.CourseGeneratorElement).instance_count, "every bridge pier merged once")
	for group in groups:
		var described: CourseSceneBaker.SceneNode = by_name[group["description_name"]]
		var node: Node3D = _described_nodes(root)[described.name]
		var found: MultiMeshInstance3D = null
		for child in node.get_node("LOD_%d" % int(group["lod_level"])).get_children():
			if child is MultiMeshInstance3D and (child as MultiMeshInstance3D).get_meta(&"course_scenery_cell") == Vector3i(group["cell"][0], group["cell"][1], group["cell"][2]):
				found = child
		c.check(found != null, "reported spatial cell exists")
		if found == null:
			continue
		var multi := found.multimesh
		c.equal(multi.instance_count, group["count"], "spatial cell instance count")
		c.check(multi.mesh != null and multi.mesh.get_surface_count() == 1, "one baked surface per MultiMesh")
		c.check(found.get_meta(&"course_lod_level") == int(group["lod_level"]), "LOD level recorded on MultiMesh")
		var band: Dictionary = group["visibility_band"]
		c.equal(not band.is_empty(), bool(banded_names.get(described.name, false)), "cell band follows the element's LOD decision")
		c.equal(found.get_parent().visible, not band.is_empty() or int(group["lod_level"]) == 0, "banded LOD groups visible")
		if band.is_empty():
			c.check(found.visibility_range_begin == 0.0 and found.visibility_range_end == 0.0 and found.visibility_parent.is_empty(), "unbanded cell has no distance range")
		else:
			c.check(is_equal_approx(float(found.visibility_range_begin), float(band["begin_m"])), "cell starts at its LOD band")
			if int(group["lod_level"]) == int(described.lod["lod_count"]) - 1:
				c.check(is_equal_approx(float(found.visibility_range_end), float(band["end_m"])), "last LOD cell culls at its band end")
				c.check(is_equal_approx(float(band["end_m"]), float(group["max_draw_distance_m"])), "baked draw distance reused, not invented")
			else:
				var next := found.get_node_or_null(found.visibility_parent)
				c.check(next is MultiMeshInstance3D and next.name == found.name and next.get_meta(&"course_lod_level") == int(group["lod_level"]) + 1, "nearer LOD cell hands over to the same cell at the next LOD")
		var cell_size := float(group["cell_size_m"])
		for local_index in range(multi.instance_count):
			var descriptor_index: int = group["indices"][local_index]
			var expected := _descriptor_transform(described.instances[descriptor_index])
			if multi.buffer.is_empty():
				var retained: Transform3D = found.get_meta(&"course_instance_transforms")[local_index]
				max_origin_error = maxf(max_origin_error, retained.origin.distance_to(expected.origin))
				c.check(_transforms_close(retained, expected), "retained MultiMesh input transform preserves descriptor order")
			else:
				roundtrip_cells += 1
				c.check(_transforms_close(multi.get_instance_transform(local_index), expected), "MultiMesh transform round-trip preserves descriptor order")
			c.equal(found.get_meta(&"course_instance_variations")[local_index], described.instances[descriptor_index]["variation"], "variation retained")
			var distance := expected.origin.distance_to(camera)
			if distance <= cell_size:
				near_count += 1
			else:
				far_count += 1
			validated_instances += 1
	c.equal(validated_instances, int(report["instance_count"]), "all grouped instances validated")
	var expected_total := 0
	for described in p_scene.nodes:
		if CourseSceneInstance._is_repeated_scenery(described):
			expected_total += described.instances.size() * int(described.lod.get("lod_count", 0))
	c.equal(validated_instances, expected_total, "all and only repeated tree/post/sign instances grouped")
	var loaded := CourseLook.load_look("course.riviera_run")
	c.check(bool(loaded["ok"]), "Riviera look loads for grouped scenery")
	if bool(loaded["ok"]):
		var looked := CourseSceneInstance.instantiate_with_scenery_multimeshes(p_scene, loaded["look"])
		c.check(bool(looked["ok"]), "looked grouped instantiation succeeds")
		if bool(looked["ok"]):
			c.equal(looked["summary"]["scenery_multimeshes"], report, "look does not change grouping or distance records")
			var plain_nodes := _described_nodes(root)
			var looked_nodes := _described_nodes(looked["root"])
			var compared := 0
			for group in groups:
				var described: CourseSceneBaker.SceneNode = by_name[group["description_name"]]
				var lod_name := "LOD_%d" % int(group["lod_level"])
				var plain_lod: Node3D = plain_nodes[described.name].get_node(lod_name)
				var looked_lod: Node3D = looked_nodes[described.name].get_node(lod_name)
				for child in looked_lod.get_children():
					if child is not MultiMeshInstance3D:
						continue
					var mesh_instance := child as MultiMeshInstance3D
					var cell: Vector3i = mesh_instance.get_meta(&"course_scenery_cell")
					if [cell.x, cell.y, cell.z] != group["cell"]:
						continue
					c.check(mesh_instance.material_override != null, "look material assigned to MultiMeshInstance3D")
					var matching: MultiMeshInstance3D = null
					for candidate in plain_lod.get_children():
						if candidate is MultiMeshInstance3D and (candidate as MultiMeshInstance3D).get_meta(&"course_scenery_cell") == mesh_instance.get_meta(&"course_scenery_cell"):
							matching = candidate
					c.check(matching != null, "look keeps spatial cell identity")
					if matching != null:
						var a: Array = matching.multimesh.mesh.surface_get_arrays(0)
						var b: Array = mesh_instance.multimesh.mesh.surface_get_arrays(0)
						for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
							c.check(a[slot] == b[slot], "look keeps grouped geometry array %d" % slot)
						c.check((b[Mesh.ARRAY_COLOR] as PackedColorArray).size() == (b[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "look keeps one vertex colour per grouped vertex")
						compared += 1
			c.equal(compared, groups.size(), "every grouped cell compared under look")
			(looked["root"] as Node).free()
	var legacy_multimeshes := _children_of_class(plain["root"], "MultiMeshInstance3D")
	c.equal(legacy_multimeshes.size(), 0, "legacy callers retain individual instances")
	var unchanged := CourseSceneInstance.instantiate_with_scenery_multimeshes(p_scene)
	c.equal(unchanged["summary"]["digest"], built["summary"]["digest"], "grouping and digest deterministic")
	(unchanged["root"] as Node).free()
	var invalid := CourseSceneInstance.instantiate_with_scenery_multimeshes(p_scene, null, {"cell_size_m": 0})
	c.equal(invalid["code_name"], "bad_scenery_options", "invalid cell size has stable refusal")
	var nonnumeric := CourseSceneInstance.instantiate_with_scenery_multimeshes(p_scene, null, {"cell_size_m": "32"})
	c.equal(nonnumeric["code_name"], "bad_scenery_options", "cell size must be numeric")
	var scene_nodes: Array[CourseSceneBaker.SceneNode] = []
	for described in p_scene.nodes:
		if described.name == "Scenery/Trees":
			described = CourseSceneBaker.SceneNode.make(described.name, described.parent, described.node_kind, described.transform, described.mesh_ref, {}, described.instances, described.collision, described.surface_ids, described.metadata)
		scene_nodes.append(described)
	var missing := CourseSceneBaker.SceneDescription.make(p_scene.course_id, p_scene.revision, p_scene.closed, p_scene.source, scene_nodes, p_scene.to_dictionary()["collision"], p_scene.markers, p_scene.bounds, p_scene.elements, p_scene.shapes, p_scene.strip_bake, p_scene.progress, p_scene.generator_results, p_scene.to_dictionary()["policies"])
	var refused := CourseSceneInstance.instantiate_with_scenery_multimeshes(missing)
	c.equal(refused["code_name"], "bad_mesh_reference", "missing LOD descriptor refuses instead of inventing distance")
	c.equal(refused["root"], null, "missing LOD refusal leaks no root")
	if DisplayServer.get_name() != "headless":
		c.equal(roundtrip_cells, validated_instances, "renderer reads back every instance transform")
	c.measurements = {"groups": groups.size(), "instances": validated_instances, "near_count": near_count, "far_count": far_count, "camera": [camera.x, camera.y, camera.z], "near_distance_m": 1024.0, "max_retained_origin_error": max_origin_error,
		"renderer": DisplayServer.get_name(), "multimesh_transform_readbacks": roundtrip_cells}
	root.free()
	(plain["root"] as Node).free()
	return c.result()

func _mesh_instances(p_root: Node) -> Array[Node]:
	return p_root.find_children("*", "MeshInstance3D", true, false)

func _children_of_class(p_root: Node, p_class: String) -> Array[Node]:
	return p_root.find_children("*", p_class, true, false)

func _load_table_frame() -> Variant:
	var parsed: Dictionary = RoadSourceDocument.parse_json(FileAccess.get_file_as_string(RIVIERA_PATH))
	var sampled: Dictionary = RoadArcSampler.build_uniform_table(parsed["document"], 2.0)
	return RoadTransportFrame.build_closed_frame_table(sampled["table"])["frame_table"]

func _described_nodes(p_root: Node) -> Dictionary:
	var out := {}
	if p_root.has_meta(&"course_node_kind"):
		out[p_root.get_meta(&"course_description_name")] = p_root
	for child in p_root.get_children():
		out.merge(_described_nodes(child))
	return out

func _transforms_close(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_to(b.origin) <= 1.0e-4 and a.basis.x.distance_to(b.basis.x) <= 1.0e-4 \
		and a.basis.y.distance_to(b.basis.y) <= 1.0e-4 and a.basis.z.distance_to(b.basis.z) <= 1.0e-4

func _tree_path(p_node: CourseSceneBaker.SceneNode, p_nodes: Dictionary) -> String:
	var parts: Array[String] = [p_node.name.get_file()]
	var parent_name := p_node.parent
	while not parent_name.is_empty() and not p_nodes[parent_name].parent.is_empty():
		parts.push_front(p_nodes[parent_name].name.get_file())
		parent_name = p_nodes[parent_name].parent
	return "." if parts.size() == 1 and p_node.parent.is_empty() else "/".join(parts)

func _children_of_type(p_node: Node, p_class: String) -> Array[Node]:
	var out: Array[Node] = []
	for child in p_node.get_children():
		if child.is_class(p_class):
			out.append(child)
	return out

func _descriptor_transform(p_instance: Dictionary) -> Transform3D:
	var value: Variant = p_instance.get("transform", Transform3D())
	if typeof(value) == TYPE_TRANSFORM3D:
		return value
	var rows: Array = value["basis"]
	var origin: Array = value["origin"]
	return Transform3D(Basis(Vector3(rows[0][0], rows[0][1], rows[0][2]),
		Vector3(rows[1][0], rows[1][1], rows[1][2]), Vector3(rows[2][0], rows[2][1], rows[2][2])),
		Vector3(origin[0], origin[1], origin[2]))
