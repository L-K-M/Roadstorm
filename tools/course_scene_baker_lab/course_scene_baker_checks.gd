class_name CourseSceneBakerLabChecks
extends RefCounted
## Focused checks for the bounded M2.1/M2.4 course scene baker slice. The
## committed Riviera Run graybox route is the primary closed input; the
## committed open straight fixture exercises the open path. These checks prove
## a scene description only: node/element counts against the committed
## generators, transforms, LOD metadata, collision ownership, markers, bounds
## and deterministic rebuilds. They build no scene, run no physics, time no
## clock, use no RNG, write no course file and claim neither M2.1 nor milestone
## acceptance.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const RoadStripBaker := preload("res://src/course/road_strip_baker.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseTerrainGenerator := preload("res://src/course/generators/course_terrain_generator.gd")
const CourseTunnelGenerator := preload("res://src/course/generators/course_tunnel_generator.gd")
const CourseBarrierGenerator := preload("res://src/course/generators/course_barrier_generator.gd")
const CourseBridgeGenerator := preload("res://src/course/generators/course_bridge_generator.gd")
const CourseTreeGenerator := preload("res://src/course/generators/course_tree_generator.gd")
const CourseCliffGenerator := preload("res://src/course/generators/course_cliff_generator.gd")
const CourseSignGenerator := preload("res://src/course/generators/course_sign_generator.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")

const RIVIERA_PATH := "res://content/courses/riviera_run.json"
const OPEN_STRAIGHT_PATH := "res://tools/course_generators_lab/fixtures/course_generators_open_straight.json"

const RIVIERA_SPACING_M := 2.0
const OPEN_SPACING_M := 2.0
const RIVIERA_FRAME_COUNT := 1802
const RIVIERA_UNIQUE_ROW_COUNT := 1801
const RIVIERA_CHUNK_COUNT := 57
const RIVIERA_TERRAIN_MEDIUM_VERTICES := 12607
const RIVIERA_TERRAIN_MEDIUM_TRIANGLES := 21612
const RIVIERA_TUNNEL_RUNS := 1
const RIVIERA_TUNNEL_VERTICES := 6292
const RIVIERA_BARRIER_POST_STATIONS := 601
const RIVIERA_BARRIER_POST_INSTANCES := 1202
const RIVIERA_BARRIER_WALL_VERTICES := 21612
const RIVIERA_BARRIER_WALL_TRIANGLES := 21612
const RIVIERA_BRIDGE_SPANS := 1
const RIVIERA_BRIDGE_PIER_STATIONS := 47
const RIVIERA_TREE_STATIONS := 301
const RIVIERA_TREE_INSTANCES := 602
const RIVIERA_CLIFF_SPANS := 1
const RIVIERA_GATES := 38
const RIVIERA_RESET_ANCHORS := 74
const RIVIERA_GRID_SLOTS := 8
const RIVIERA_SECTORS := 4
const RIVIERA_SHOULDER_WIDTH_M := CourseSceneBaker.DEFAULT_SHOULDER_WIDTH_M
const RIVIERA_SHOULDER_DROP_M := CourseSceneBaker.DEFAULT_SHOULDER_DROP_M

const POSE_TOLERANCE := 1.0e-6
const GEOMETRY_TOLERANCE := 1.0e-4
const BOUNDS_TOLERANCE_M := 1.0e-6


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
		checks += 1
		if actual != expected:
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func close(actual: float, expected: float, tolerance: float, message: String) -> void:
		checks += 1
		if absf(actual - expected) > tolerance:
			failures.append(
				"%s (got %.9f expected %.9f tol %.9f)" % [message, actual, expected, tolerance]
			)

	func vector_close(
		actual: Vector3, expected: Vector3, tolerance: float, message: String
	) -> void:
		checks += 1
		if actual.distance_to(expected) > tolerance:
			failures.append(
				"%s (got %s expected %s tol %.9f)" % [message, str(actual), str(expected), tolerance]
			)

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}


var cases_run := 0
var total_checks := 0
var total_failures := 0
var case_results: Array[Dictionary] = []


func run_all() -> Dictionary:
	for call in [
		Callable(self, "_case_riviera_closed_primary"),
		Callable(self, "_case_open_straight"),
		Callable(self, "_case_negative_controls"),
		Callable(self, "_case_determinism_and_copy_safety"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"COURSE_SCENE_BAKER_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": "roadstorm.course_scene_baker_lab.summary.v1",
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"inputs": [RIVIERA_PATH, OPEN_STRAIGHT_PATH],
		"case_results": case_results.duplicate(),
	}


func _failed_case_count() -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


static func load_table(
	p_path: String, p_spacing: float, p_closed: bool
) -> RoadTransportFrame.FrameTable:
	if not FileAccess.file_exists(p_path):
		return null
	var text := FileAccess.get_file_as_string(p_path)
	if text.strip_edges().is_empty():
		return null
	var parsed: Dictionary = RoadSourceDocument.parse_json(text)
	if not bool(parsed.get("ok", false)):
		return null
	var sampled: Dictionary = RoadArcSampler.build_uniform_table(parsed["document"], p_spacing)
	if not bool(sampled.get("ok", false)):
		return null
	var built: Dictionary
	if p_closed:
		built = RoadTransportFrame.build_closed_frame_table(sampled["table"])
	else:
		built = RoadTransportFrame.build_open_frame_table(sampled["table"])
	if not bool(built.get("ok", false)):
		return null
	return built["frame_table"]


# --- Case 1: Riviera Run closed primary input ---------------------------------


func _case_riviera_closed_primary() -> Dictionary:
	var case := Case.new()
	case.name = "riviera_closed_primary"
	var table := load_table(RIVIERA_PATH, RIVIERA_SPACING_M, true)
	case.check(table != null, "riviera builds a closed frame table")
	if table == null:
		return case.result()
	case.check(table.closed, "riviera table is closed")
	case.equal(table.frame_count, RIVIERA_FRAME_COUNT, "riviera frame count")

	var bake_result: Dictionary = CourseSceneBaker.bake(table)
	case.check(bool(bake_result.get("ok", false)), "riviera scene bake is accepted")
	if not bool(bake_result.get("ok", false)):
		case.measurements["error"] = str(bake_result.get("error", ""))
		return case.result()
	var scene: CourseSceneBaker.SceneDescription = bake_result["scene"]
	case.check(scene != null, "riviera scene description exists")
	if scene == null:
		return case.result()

	_check_identity(case, scene, table)
	_check_node_tree(case, scene)
	_check_road_nodes(case, scene)
	_check_shoulder_node(case, scene, table)
	_check_shoulder_winding(case, scene, table)
	_check_terrain_node(case, scene, table)
	_check_tunnel_node(case, scene, table)
	_check_barrier_nodes(case, scene, table)
	_check_bridge_nodes(case, scene, table)
	_check_scenery_nodes(case, scene, table)
	_check_progress_markers(case, scene, table)
	_check_collision_ownership(case, scene)
	_check_bounds(case, scene, table)
	_check_deterministic_rebuild(case, scene, table)

	case.measurements["digest"] = scene.digest
	case.measurements["node_count"] = scene.node_count
	case.measurements["mesh_node_count"] = scene.summary()["mesh_node_count"]
	case.measurements["marker_node_count"] = scene.summary()["marker_node_count"]
	return case.result()


func _check_identity(
	case: Case, scene: CourseSceneBaker.SceneDescription, table: RoadTransportFrame.FrameTable
) -> void:
	case.equal(scene.schema, CourseSceneBaker.RESULT_SCHEMA, "scene schema")
	case.equal(scene.course_id, table.course_id, "scene course id")
	case.equal(scene.revision, table.revision, "scene revision")
	case.equal(scene.closed, table.closed, "scene closed flag")
	case.equal(scene.source.get("frame_count", -1), table.frame_count, "scene source frame count")
	case.close(
		float(scene.source.get("total_length_m", 0.0)),
		table.total_length_m,
		POSE_TOLERANCE,
		"scene source total length"
	)


func _check_node_tree(case: Case, scene: CourseSceneBaker.SceneDescription) -> void:
	case.check(scene.node_count > 0, "scene has nodes")
	var names := {}
	for node in scene.nodes:
		case.check(not names.has(node.name), "node name '%s' is unique" % node.name)
		names[node.name] = true
		if node.name != CourseSceneBaker.ROOT_NODE_NAME:
			case.check(
				node.parent == CourseSceneBaker.ROOT_NODE_NAME
				or scene.node(node.parent) != null,
				"node '%s' parent '%s' exists" % [node.name, node.parent]
			)
	case.check(
		scene.node(CourseSceneBaker.ROOT_NODE_NAME) != null,
		"root Course node exists"
	)
	var kinds := {}
	for node in scene.nodes:
		kinds[node.node_kind] = true
	for kind in ["group", "mesh", "marker"]:
		case.check(kinds.has(kind), "scene has a '%s' node kind" % kind)


func _check_road_nodes(
	case: Case, scene: CourseSceneBaker.SceneDescription
) -> void:
	var bake: RoadStripBaker.Bake = scene.strip_bake
	case.check(bake != null, "scene references the road strip bake")
	if bake == null:
		return
	case.equal(bake.chunk_count, RIVIERA_CHUNK_COUNT, "riviera strip chunk count")
	case.equal(bake.segment_count, RIVIERA_UNIQUE_ROW_COUNT, "riviera strip segment count")
	var road_nodes: Array = scene.nodes_with_owner(CourseSceneBaker.COLLISION_OWNER_ROAD)
	case.equal(road_nodes.size(), bake.chunk_count, "road owner node count matches strip chunks")

	var total_vertices := 0
	var total_triangles := 0
	for chunk_index in range(bake.chunk_count):
		var chunk: RoadStripBaker.Chunk = bake.chunks[chunk_index]
		var node := scene.node("%s/Chunk_%03d" % [CourseSceneBaker.ROAD_GROUP_NAME, chunk_index])
		case.check(node != null, "road chunk node %d exists" % chunk_index)
		if node == null:
			continue
		case.equal(
			int(node.mesh_ref.get("chunk_index", -1)),
			chunk_index,
			"road chunk %d mesh reference" % chunk_index
		)
		case.equal(
			str(node.collision.get("owner", "")),
			CourseSceneBaker.COLLISION_OWNER_ROAD,
			"road chunk %d collision owner" % chunk_index
		)
		case.equal(
			int(node.collision.get("shape_ref", {}).get("chunk_index", -1)),
			chunk_index,
			"road chunk %d shape reference" % chunk_index
		)
		case.equal(
			int(node.metadata.get("vertex_count", -1)),
			chunk.vertex_count(),
			"road chunk %d vertex count" % chunk_index
		)
		case.equal(
			int(node.metadata.get("triangle_count", -1)),
			chunk.triangle_count(),
			"road chunk %d triangle count" % chunk_index
		)
		case.equal(
			int(node.metadata.get("collision_triangle_count", -1)),
			chunk.collision_triangle_count(),
			"road chunk %d collision triangle count" % chunk_index
		)
		total_vertices += chunk.vertex_count()
		total_triangles += chunk.triangle_count()
	case.equal(total_vertices, bake.vertex_count(), "riviera strip total vertices")
	case.equal(total_triangles, bake.triangle_count(), "riviera strip total triangles")
	case.equal(
		scene.strip_digest,
		CourseSceneBaker.strip_digest(bake),
		"riviera strip geometry digest"
	)


func _check_shoulder_node(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var node := scene.node("%s/Ribbon" % CourseSceneBaker.SHOULDER_GROUP_NAME)
	case.check(node != null, "shoulder ribbon node exists")
	var element: CourseGeneratorElement = scene.elements.get(
		CourseSceneBaker.ELEMENT_KEY_SHOULDER, null
	)
	case.check(element != null, "shoulder element exists")
	if node == null or element == null:
		return
	case.equal(
		str(node.collision.get("owner", "")),
		CourseSceneBaker.COLLISION_OWNER_SHOULDER,
		"shoulder collision owner"
	)
	case.equal(
		str(node.collision.get("shape_ref", {}).get("shape_id", "")),
		CourseSceneBaker.ELEMENT_KEY_SHOULDER,
		"shoulder shape reference"
	)
	case.equal(element.lod_count, 1, "shoulder LOD count")
	case.equal(element.instance_count, 1, "shoulder instance count")
	case.equal(
		element.lod(0).vertex_count,
		RIVIERA_UNIQUE_ROW_COUNT * 4,
		"shoulder vertex count"
	)
	case.equal(
		element.lod(0).triangle_count,
		RIVIERA_UNIQUE_ROW_COUNT * 4,
		"shoulder triangle count"
	)
	case.check(
		element.lod(0).surface_names.has("shoulder_left")
		and element.lod(0).surface_names.has("shoulder_right"),
		"shoulder surface names"
	)
	var shape: ConcavePolygonShape3D = scene.shapes.get(
		CourseSceneBaker.ELEMENT_KEY_SHOULDER, null
	)
	case.check(shape != null, "shoulder collision shape exists")
	if shape != null:
		case.equal(
			shape.get_faces().size(),
			element.lod(0).triangle_count * 3,
			"shoulder collision face count"
		)
	var mesh := element.lod(0)
	for frame_index in [0, 900, RIVIERA_UNIQUE_ROW_COUNT - 1]:
		var frame: Dictionary = table.frame(frame_index)
		var position: Vector3 = frame["position"]
		var right: Vector3 = frame["right"]
		var up: Vector3 = frame["up"]
		var half_width := float(frame["width_m"]) * 0.5
		var vertex_base: int = int(frame_index) * 4
		case.vector_close(
			mesh.vertex(vertex_base),
			position - right * (half_width + RIVIERA_SHOULDER_WIDTH_M) - up * RIVIERA_SHOULDER_DROP_M,
			GEOMETRY_TOLERANCE,
			"shoulder left outer vertex %d" % frame_index
		)
		case.vector_close(
			mesh.vertex(vertex_base + 1),
			position - right * half_width - up * RIVIERA_SHOULDER_DROP_M,
			GEOMETRY_TOLERANCE,
			"shoulder left inner vertex %d" % frame_index
		)
		case.vector_close(
			mesh.vertex(vertex_base + 2),
			position + right * half_width - up * RIVIERA_SHOULDER_DROP_M,
			GEOMETRY_TOLERANCE,
			"shoulder right inner vertex %d" % frame_index
		)
		case.vector_close(
			mesh.vertex(vertex_base + 3),
			position + right * (half_width + RIVIERA_SHOULDER_WIDTH_M) - up * RIVIERA_SHOULDER_DROP_M,
			GEOMETRY_TOLERANCE,
			"shoulder right outer vertex %d" % frame_index
		)


func _check_shoulder_winding(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var element: CourseGeneratorElement = scene.elements.get(
		CourseSceneBaker.ELEMENT_KEY_SHOULDER, null
	)
	case.check(element != null, "shoulder winding check has an element")
	if element == null:
		return
	var mesh: CourseSceneBaker.CourseGeneratorMesh = element.lod(0)
	case.check(mesh.triangle_count > 0, "shoulder winding check has triangles")
	var checked := {"shoulder_left": 0, "shoulder_right": 0}
	var bad := {"shoulder_left": 0, "shoulder_right": 0}
	var first_bad := {}
	for triangle in range(mesh.triangle_count):
		var segment := triangle / 4
		var i0 := mesh.index(triangle * 3)
		var i1 := mesh.index(triangle * 3 + 1)
		var i2 := mesh.index(triangle * 3 + 2)
		var cross := (mesh.vertex(i1) - mesh.vertex(i0)).cross(
			mesh.vertex(i2) - mesh.vertex(i0)
		)
		var surface := mesh.surface_name(mesh.surface_id(i0))
		if not checked.has(surface):
			continue
		checked[surface] = int(checked[surface]) + 1
		var route_up: Vector3 = table.frame(segment)["up"]
		var dot := cross.dot(route_up)
		if dot >= 0.0:
			bad[surface] = int(bad[surface]) + 1
			if not first_bad.has(surface):
				first_bad[surface] = (
					"shoulder %s triangle %d (segment %d) cross=%.9f dot_up=%.9f "
					+ "does not face the road top under Godot's clockwise convention"
					% [surface, triangle, segment, cross.length(), dot]
				)
	for surface in ["shoulder_left", "shoulder_right"]:
		case.check(
			int(checked[surface]) > 0,
			"shoulder ribbon '%s' has winding-checked triangles" % surface
		)
		case.check(
			int(bad[surface]) == 0,
			"shoulder ribbon '%s' front faces point up under Godot's clockwise convention (%d triangles)"
			% [surface, int(checked[surface])]
		)
		if first_bad.has(surface):
			case.check(false, first_bad[surface])
	case.measurements["shoulder_winding_checked_triangles"] = mesh.triangle_count
	case.measurements["shoulder_winding_left_triangles"] = int(checked["shoulder_left"])
	case.measurements["shoulder_winding_right_triangles"] = int(checked["shoulder_right"])


## The `bridge_ground` option CourseSceneBaker derives from the bridge
## generator and hands the terrain, cliff and tree generators.
func _bridge_ground_options(table: RoadTransportFrame.FrameTable) -> Dictionary:
	var bridge: Dictionary = CourseBridgeGenerator.generate(table)
	if not bool(bridge.get("ok", false)):
		return {}
	return {
		CourseTerrainGenerator.OPTION_BRIDGE_GROUND:
			CourseSceneBaker.bridge_ground_option(bridge["bridge"], table)
	}


func _check_terrain_node(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var generated: Dictionary = CourseTerrainGenerator.generate(table, _bridge_ground_options(table))
	case.check(bool(generated.get("ok", false)), "terrain generator accepts riviera")
	if not bool(generated.get("ok", false)):
		return
	var terrain: CourseTerrainGenerator.TerrainResult = generated["terrain"]
	var node := scene.node("%s/Ribbon" % CourseSceneBaker.TERRAIN_GROUP_NAME)
	_compare_element_node(case, node, terrain.element, "terrain", "terrain")
	case.equal(
		terrain.element.lod(0).vertex_count,
		RIVIERA_TERRAIN_MEDIUM_VERTICES,
		"riviera terrain medium vertices"
	)
	case.equal(
		terrain.element.lod(0).triangle_count,
		RIVIERA_TERRAIN_MEDIUM_TRIANGLES,
		"riviera terrain medium triangles"
	)
	case.equal(
		str(node.collision.get("owner", "")),
		CourseSceneBaker.COLLISION_OWNER_TERRAIN,
		"terrain collision owner"
	)
	var shape: ConcavePolygonShape3D = scene.shapes.get(
		CourseSceneBaker.ELEMENT_KEY_TERRAIN, null
	)
	case.check(shape != null, "terrain collision shape exists")
	if shape != null:
		case.equal(
			shape.get_faces().size(),
			terrain.element.lod(0).triangle_count * 3,
			"terrain collision face count"
		)
		# Collision keeps following the road under bridges: its faces are the
		# ribbon generated without the bridge ground.
		var road_following: Dictionary = CourseTerrainGenerator.generate(table)
		case.check(
			bool(road_following.get("ok", false))
			and shape.get_faces() == _faces(road_following["terrain"].element.lod(0)),
			"terrain collision faces are the road-following ribbon"
		)


func _check_tunnel_node(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var generated: Dictionary = CourseTunnelGenerator.generate(table)
	case.check(bool(generated.get("ok", false)), "tunnel generator accepts riviera")
	if not bool(generated.get("ok", false)):
		return
	var tunnel: CourseTunnelGenerator.TunnelResult = generated["tunnel"]
	case.equal(tunnel.run_count, RIVIERA_TUNNEL_RUNS, "riviera tunnel run count")
	case.check(tunnel.element != null, "riviera tunnel element exists")
	var node := scene.node("%s/Shell" % CourseSceneBaker.TUNNEL_GROUP_NAME)
	_compare_element_node(case, node, tunnel.element, "tunnel", "tunnel")
	case.equal(
		tunnel.element.lod(0).vertex_count,
		RIVIERA_TUNNEL_VERTICES,
		"riviera tunnel shell vertices"
	)
	case.check(
		str(node.collision.get("owner", "")) == "",
		"tunnel shell is visual-only (no collision owner)"
	)


func _check_barrier_nodes(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var generated: Dictionary = CourseBarrierGenerator.generate(table)
	case.check(bool(generated.get("ok", false)), "barrier generator accepts riviera")
	if not bool(generated.get("ok", false)):
		return
	var barrier: CourseBarrierGenerator.BarrierResult = generated["barrier"]
	case.equal(barrier.post_count, RIVIERA_BARRIER_POST_STATIONS, "riviera barrier post stations")
	case.equal(
		barrier.posts.instance_count,
		RIVIERA_BARRIER_POST_INSTANCES,
		"riviera barrier post instances"
	)
	case.equal(
		barrier.wall.lod(0).vertex_count,
		RIVIERA_BARRIER_WALL_VERTICES,
		"riviera barrier wall vertices"
	)
	case.equal(
		barrier.wall.lod(0).triangle_count,
		RIVIERA_BARRIER_WALL_TRIANGLES,
		"riviera barrier wall triangles"
	)
	var wall_node := scene.node("%s/Wall" % CourseSceneBaker.BARRIER_GROUP_NAME)
	var posts_node := scene.node("%s/Posts" % CourseSceneBaker.BARRIER_GROUP_NAME)
	_compare_element_node(case, wall_node, barrier.wall, "barrier", "barrier_wall")
	_compare_element_node(case, posts_node, barrier.posts, "barrier", "barrier_posts")
	case.equal(
		str(wall_node.collision.get("owner", "")),
		CourseSceneBaker.COLLISION_OWNER_BARRIER,
		"barrier wall collision owner"
	)
	case.equal(
		str(posts_node.collision.get("owner", "")),
		CourseSceneBaker.COLLISION_OWNER_BARRIER,
		"barrier posts collision owner"
	)
	var shape: ConcavePolygonShape3D = scene.shapes.get(
		CourseSceneBaker.ELEMENT_KEY_BARRIER_WALL, null
	)
	case.check(shape != null, "barrier wall collision shape exists")
	if shape != null:
		case.equal(
			shape.get_faces().size(),
			barrier.wall.lod(0).triangle_count * 3,
			"barrier wall collision face count"
		)
	var stations: Array = barrier.post_stations
	case.equal(stations.size(), RIVIERA_BARRIER_POST_STATIONS, "barrier station list size")
	for index in range(1, mini(stations.size(), 12)):
		case.close(
			float(stations[index]) - float(stations[index - 1]),
			CourseBarrierGenerator.DEFAULT_POST_SPACING_M,
			POSE_TOLERANCE,
			"barrier post spacing %d" % index
		)


func _check_bridge_nodes(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var generated: Dictionary = CourseBridgeGenerator.generate(table)
	case.check(bool(generated.get("ok", false)), "bridge generator accepts riviera")
	if not bool(generated.get("ok", false)):
		return
	var bridge: CourseBridgeGenerator.BridgeResult = generated["bridge"]
	case.equal(bridge.span_count, RIVIERA_BRIDGE_SPANS, "riviera bridge span count")
	case.equal(
		bridge.pier_station_count,
		RIVIERA_BRIDGE_PIER_STATIONS,
		"riviera bridge pier stations"
	)
	case.check(bridge.deck != null, "riviera bridge deck exists")
	case.check(bridge.piers != null, "riviera bridge piers exist")
	var deck_node := scene.node("%s/Deck" % CourseSceneBaker.BRIDGE_GROUP_NAME)
	var piers_node := scene.node("%s/Piers" % CourseSceneBaker.BRIDGE_GROUP_NAME)
	_compare_element_node(case, deck_node, bridge.deck, "bridge", "bridge_deck")
	_compare_element_node(case, piers_node, bridge.piers, "bridge", "bridge_piers")


func _check_scenery_nodes(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var bridge_ground := _bridge_ground_options(table)
	var tree_generated: Dictionary = CourseTreeGenerator.generate(table, bridge_ground)
	case.check(bool(tree_generated.get("ok", false)), "tree generator accepts riviera")
	if bool(tree_generated.get("ok", false)):
		var tree: CourseTreeGenerator.TreeResult = tree_generated["tree"]
		case.equal(tree.station_count, RIVIERA_TREE_STATIONS, "riviera tree stations")
		case.equal(tree.instance_count, RIVIERA_TREE_INSTANCES, "riviera tree instances")
		_compare_element_node(
			case,
			scene.node("%s/Trees" % CourseSceneBaker.SCENERY_GROUP_NAME),
			tree.element,
			"tree",
			"tree"
		)

	var cliff_generated: Dictionary = CourseCliffGenerator.generate(table, bridge_ground)
	case.check(bool(cliff_generated.get("ok", false)), "cliff generator accepts riviera")
	if bool(cliff_generated.get("ok", false)):
		var cliff: CourseCliffGenerator.CliffResult = cliff_generated["cliff"]
		case.equal(cliff.span_count, RIVIERA_CLIFF_SPANS, "riviera cliff span count")
		case.check(cliff.element != null, "riviera cliff element exists")
		_compare_element_node(
			case,
			scene.node("%s/Cliffs" % CourseSceneBaker.SCENERY_GROUP_NAME),
			cliff.element,
			"cliff",
			"cliff"
		)

	var sign_generated: Dictionary = CourseSignGenerator.generate(table)
	case.check(bool(sign_generated.get("ok", false)), "sign generator accepts riviera")
	if bool(sign_generated.get("ok", false)):
		var sign: CourseSignGenerator.SignResult = sign_generated["sign"]
		case.equal(sign.station_count, 0, "riviera authored sign stations")
		case.check(sign.element == null, "riviera sign element is null")
		case.check(
			scene.node("%s/Signs" % CourseSceneBaker.SCENERY_GROUP_NAME) == null,
			"riviera scene has no sign node"
		)


func _check_progress_markers(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var generated: Dictionary = CourseProgress.build_progress(table)
	case.check(bool(generated.get("ok", false)), "progress builder accepts riviera")
	if not bool(generated.get("ok", false)):
		return
	var progress: CourseProgress.Progress = generated["progress"]
	case.equal(progress.gate_count, RIVIERA_GATES, "riviera gate count")
	case.equal(progress.reset_anchor_count, RIVIERA_RESET_ANCHORS, "riviera reset anchor count")
	case.equal(progress.start_grid.slot_count, RIVIERA_GRID_SLOTS, "riviera grid slot count")
	case.equal(progress.sector_count, RIVIERA_SECTORS, "riviera sector count")

	var counts := scene.marker_counts()
	case.equal(int(counts.get("gates", -1)), progress.gate_count, "scene gate marker count")
	case.equal(
		int(counts.get("reset_anchors", -1)),
		progress.reset_anchor_count,
		"scene anchor marker count"
	)
	case.equal(
		int(counts.get("grid_slots", -1)),
		progress.start_grid.slot_count,
		"scene grid marker count"
	)
	case.equal(int(counts.get("sectors", -1)), progress.sector_count, "scene sector count")

	var grid_marker_count := 0
	var gate_marker_count := 0
	var anchor_marker_count := 0
	for node in scene.nodes:
		if node.node_kind != "marker":
			continue
		match str(node.metadata.get("marker_kind", "")):
			"grid_slot":
				grid_marker_count += 1
			"gate":
				gate_marker_count += 1
			"reset_anchor":
				anchor_marker_count += 1
	case.equal(grid_marker_count, progress.start_grid.slot_count, "grid marker node count")
	case.equal(gate_marker_count, progress.gate_count, "gate marker node count")
	case.equal(anchor_marker_count, progress.reset_anchor_count, "anchor marker node count")

	_check_marker_pose(
		case,
		scene.node("%s/Slot_00" % CourseSceneBaker.GRID_GROUP_NAME),
		progress.start_grid.slots[0].position,
		progress.start_grid.slots[0].forward,
		progress.start_grid.slots[0].right,
		progress.start_grid.slots[0].up,
		"grid slot 0"
	)
	_check_marker_pose(
		case,
		scene.node("%s/Gate_000" % CourseSceneBaker.GATE_GROUP_NAME),
		progress.gates[0].position,
		progress.gates[0].forward,
		progress.gates[0].right,
		progress.gates[0].up,
		"gate 0"
	)
	_check_marker_pose(
		case,
		scene.node("%s/Anchor_000" % CourseSceneBaker.ANCHOR_GROUP_NAME),
		progress.reset_anchors[0].position,
		progress.reset_anchors[0].forward,
		progress.reset_anchors[0].right,
		progress.reset_anchors[0].up,
		"anchor 0"
	)
	var markers: Dictionary = scene.markers
	case.equal(
		int((markers.get("start_grid", {}) as Dictionary).get("slot_count", -1)),
		progress.start_grid.slot_count,
		"marker summary grid slot count"
	)
	case.equal(
		(markers.get("gates", []) as Array).size(),
		progress.gate_count,
		"marker summary gate count"
	)
	case.equal(
		(markers.get("reset_anchors", []) as Array).size(),
		progress.reset_anchor_count,
		"marker summary anchor count"
	)


func _check_marker_pose(
	case: Case,
	node: CourseSceneBaker.SceneNode,
	position: Vector3,
	forward: Vector3,
	right: Vector3,
	up: Vector3,
	label: String
) -> void:
	case.check(node != null, "%s marker node exists" % label)
	if node == null:
		return
	case.vector_close(node.transform.origin, position, POSE_TOLERANCE, "%s marker origin" % label)
	case.vector_close(node.transform.basis.x, right, POSE_TOLERANCE, "%s marker basis x" % label)
	case.vector_close(node.transform.basis.y, up, POSE_TOLERANCE, "%s marker basis y" % label)
	case.vector_close(node.transform.basis.z, -forward, POSE_TOLERANCE, "%s marker basis z" % label)


func _check_collision_ownership(
	case: Case, scene: CourseSceneBaker.SceneDescription
) -> void:
	var owners: Array = scene.collision_owners
	case.equal(owners.size(), 4, "scene declares four collision owners")
	for owner in [
		CourseSceneBaker.COLLISION_OWNER_ROAD,
		CourseSceneBaker.COLLISION_OWNER_SHOULDER,
		CourseSceneBaker.COLLISION_OWNER_BARRIER,
		CourseSceneBaker.COLLISION_OWNER_TERRAIN,
	]:
		case.check(owners.has(owner), "collision owner '%s' is declared" % owner)
		var names: Array = scene.nodes_by_owner.get(owner, [])
		case.check(names.size() > 0, "collision owner '%s' has nodes" % owner)
		for name in names:
			var node := scene.node(str(name))
			case.check(node != null, "owned node '%s' exists" % str(name))
			if node == null:
				continue
			case.equal(
				str(node.collision.get("owner", "")),
				owner,
				"node '%s' declares owner '%s'" % [str(name), owner]
			)
			case.check(
				node.collision.has("shape_ref") and not (node.collision["shape_ref"] as Dictionary).is_empty(),
				"node '%s' has a collision shape reference" % str(name)
			)
	for owner in ["road", "shoulder", "barrier"]:
		case.check(owners.has(owner), "required collision owner '%s' present" % owner)


func _check_bounds(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var bounds := scene.bounds
	case.check(_aabb_finite(bounds), "scene bounds are finite")
	if not _aabb_finite(bounds):
		return
	var min := bounds.position
	var max := bounds.position + bounds.size
	for index in range(0, table.frame_count, 50):
		var position: Vector3 = table.frame(index)["position"]
		case.check(
			position.x >= min.x - BOUNDS_TOLERANCE_M
			and position.x <= max.x + BOUNDS_TOLERANCE_M
			and position.y >= min.y - BOUNDS_TOLERANCE_M
			and position.y <= max.y + BOUNDS_TOLERANCE_M
			and position.z >= min.z - BOUNDS_TOLERANCE_M
			and position.z <= max.z + BOUNDS_TOLERANCE_M,
			"scene bounds contain route frame %d" % index
		)
	var last_position: Vector3 = table.frame(table.frame_count - 1)["position"]
	case.check(
		last_position.x >= min.x - BOUNDS_TOLERANCE_M
		and last_position.x <= max.x + BOUNDS_TOLERANCE_M
		and last_position.y >= min.y - BOUNDS_TOLERANCE_M
		and last_position.y <= max.y + BOUNDS_TOLERANCE_M
		and last_position.z >= min.z - BOUNDS_TOLERANCE_M
		and last_position.z <= max.z + BOUNDS_TOLERANCE_M,
		"scene bounds contain the final route frame"
	)
	case.measurements["bounds_position"] = bounds.position
	case.measurements["bounds_size"] = bounds.size


func _check_deterministic_rebuild(
	case: Case,
	scene: CourseSceneBaker.SceneDescription,
	table: RoadTransportFrame.FrameTable
) -> void:
	var rebuilt: Dictionary = CourseSceneBaker.bake(table)
	case.check(bool(rebuilt.get("ok", false)), "riviera scene rebuild is accepted")
	if not bool(rebuilt.get("ok", false)):
		return
	var second: CourseSceneBaker.SceneDescription = rebuilt["scene"]
	case.equal(second.digest, scene.digest, "riviera scene digest is stable")
	case.equal(
		JSON.stringify(second.to_dictionary()),
		JSON.stringify(scene.to_dictionary()),
		"riviera scene canonical JSON is stable"
	)


# --- Element node comparison -------------------------------------------------


func _compare_element_node(
	case: Case,
	node: CourseSceneBaker.SceneNode,
	element: CourseGeneratorElement,
	p_generator: String,
	p_element_key: String
) -> void:
	case.check(node != null, "%s element node exists" % p_generator)
	case.check(element != null, "%s generator element exists" % p_generator)
	if node == null or element == null:
		return
	case.equal(
		str(node.mesh_ref.get("kind", "")),
		"generator_element",
		"%s node mesh reference kind" % p_generator
	)
	case.equal(
		str(node.mesh_ref.get("generator", "")),
		p_generator,
		"%s node generator reference" % p_generator
	)
	case.equal(
		str(node.mesh_ref.get("element_key", "")),
		p_element_key,
		"%s node element key" % p_generator
	)
	case.equal(
		int(node.lod.get("lod_count", -1)),
		element.lod_count,
		"%s node LOD count" % p_generator
	)
	case.equal(
		node.lod.get("lod_names", []),
		element.lod_names,
		"%s node LOD names" % p_generator
	)
	case.equal(
		int(node.instances.size()),
		element.instance_count,
		"%s node instance count" % p_generator
	)
	case.equal(
		str(node.metadata.get("element_digest", "")),
		CourseSceneBaker.element_digest(element),
		"%s node element digest" % p_generator
	)
	case.equal(
		int(node.metadata.get("instance_count", -1)),
		element.instance_count,
		"%s node metadata instance count" % p_generator
	)
	case.equal(
		int(node.metadata.get("lod_count", -1)),
		element.lod_count,
		"%s node metadata LOD count" % p_generator
	)
	var lod_summaries: Array = node.metadata.get("lod_summaries", [])
	case.equal(
		lod_summaries.size(),
		element.lod_count,
		"%s node LOD summary count" % p_generator
	)
	for level in range(element.lod_count):
		var mesh := element.lod(level)
		var summary: Dictionary = {}
		if level < lod_summaries.size():
			summary = lod_summaries[level]
		case.equal(
			int(summary.get("vertex_count", -1)),
			mesh.vertex_count,
			"%s LOD %d vertex count" % [p_generator, level]
		)
		case.equal(
			int(summary.get("triangle_count", -1)),
			mesh.triangle_count,
			"%s LOD %d triangle count" % [p_generator, level]
		)
	_compare_instance_samples(case, node, element, p_generator)


func _compare_instance_samples(
	case: Case,
	node: CourseSceneBaker.SceneNode,
	element: CourseGeneratorElement,
	p_generator: String
) -> void:
	var count := element.instance_count
	if count <= 0:
		return
	var samples: Array = [0, count - 1]
	var step := maxi(count / 6, 1)
	var index := step
	while index < count - 1:
		samples.append(index)
		index += step
	var node_instances: Array = node.instances
	for sample in samples:
		if sample >= node_instances.size():
			continue
		var actual: Dictionary = node_instances[sample]
		var expected: Dictionary = element.instance(int(sample))
		case.equal(
			int(actual.get("variation", -1)),
			int(expected.get("variation", -2)),
			"%s instance %d variation" % [p_generator, int(sample)]
		)
		var actual_transform := _dictionary_to_transform(actual.get("transform", {}))
		var expected_transform: Transform3D = expected.get("transform", Transform3D())
		case.vector_close(
			actual_transform.origin,
			expected_transform.origin,
			POSE_TOLERANCE,
			"%s instance %d origin" % [p_generator, int(sample)]
		)
		case.vector_close(
			actual_transform.basis.x,
			expected_transform.basis.x,
			POSE_TOLERANCE,
			"%s instance %d basis x" % [p_generator, int(sample)]
		)
		case.vector_close(
			actual_transform.basis.y,
			expected_transform.basis.y,
			POSE_TOLERANCE,
			"%s instance %d basis y" % [p_generator, int(sample)]
		)
		case.vector_close(
			actual_transform.basis.z,
			expected_transform.basis.z,
			POSE_TOLERANCE,
			"%s instance %d basis z" % [p_generator, int(sample)]
		)


static func _dictionary_to_transform(p_dictionary: Dictionary) -> Transform3D:
	if not p_dictionary.has("basis") or not p_dictionary.has("origin"):
		return Transform3D()
	var basis: Array = p_dictionary["basis"]
	var origin: Array = p_dictionary["origin"]
	var x_axis := Vector3(float(basis[0][0]), float(basis[0][1]), float(basis[0][2]))
	var y_axis := Vector3(float(basis[1][0]), float(basis[1][1]), float(basis[1][2]))
	var z_axis := Vector3(float(basis[2][0]), float(basis[2][1]), float(basis[2][2]))
	return Transform3D(Basis(x_axis, y_axis, z_axis), Vector3(
		float(origin[0]),
		float(origin[1]),
		float(origin[2])
	))


# --- Case 2: open straight ---------------------------------------------------


func _case_open_straight() -> Dictionary:
	var case := Case.new()
	case.name = "open_straight"
	var table := load_table(OPEN_STRAIGHT_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "open straight builds a frame table")
	if table == null:
		return case.result()
	case.check(not table.closed, "open straight table is open")

	var bake_result: Dictionary = CourseSceneBaker.bake(table)
	case.check(bool(bake_result.get("ok", false)), "open scene bake is accepted")
	if not bool(bake_result.get("ok", false)):
		case.measurements["error"] = str(bake_result.get("error", ""))
		return case.result()
	var scene: CourseSceneBaker.SceneDescription = bake_result["scene"]
	case.check(scene != null, "open scene description exists")
	if scene == null:
		return case.result()

	_check_identity(case, scene, table)
	_check_node_tree(case, scene)
	case.equal(scene.closed, false, "open scene closed flag")

	var bake: RoadStripBaker.Bake = scene.strip_bake
	case.check(bake != null, "open scene references the strip bake")
	if bake != null:
		case.check(bake.chunk_count > 0, "open scene has road chunks")
		case.equal(
			scene.nodes_with_owner(CourseSceneBaker.COLLISION_OWNER_ROAD).size(),
			bake.chunk_count + 1,
			"open road owner node count includes grid approach"
		)

	var terrain_generated: Dictionary = CourseTerrainGenerator.generate(table)
	case.check(bool(terrain_generated.get("ok", false)), "open terrain generator accepts")
	if bool(terrain_generated.get("ok", false)):
		var terrain: CourseTerrainGenerator.TerrainResult = terrain_generated["terrain"]
		_compare_element_node(
			case,
			scene.node("%s/Ribbon" % CourseSceneBaker.TERRAIN_GROUP_NAME),
			terrain.element,
			"terrain",
			"terrain"
		)

	var tunnel_generated: Dictionary = CourseTunnelGenerator.generate(table)
	case.check(bool(tunnel_generated.get("ok", false)), "open tunnel generator accepts")
	if bool(tunnel_generated.get("ok", false)):
		var tunnel: CourseTunnelGenerator.TunnelResult = tunnel_generated["tunnel"]
		case.equal(tunnel.run_count, 0, "open straight has no tunnel runs")
		case.check(tunnel.element == null, "open straight tunnel element is null")
		case.check(
			scene.node("%s/Shell" % CourseSceneBaker.TUNNEL_GROUP_NAME) == null,
			"open straight scene has no tunnel node"
		)

	var barrier_generated: Dictionary = CourseBarrierGenerator.generate(table)
	case.check(bool(barrier_generated.get("ok", false)), "open barrier generator accepts")
	if bool(barrier_generated.get("ok", false)):
		var barrier: CourseBarrierGenerator.BarrierResult = barrier_generated["barrier"]
		_compare_element_node(
			case,
			scene.node("%s/Wall" % CourseSceneBaker.BARRIER_GROUP_NAME),
			barrier.wall,
			"barrier",
			"barrier_wall"
		)
		_compare_element_node(
			case,
			scene.node("%s/Posts" % CourseSceneBaker.BARRIER_GROUP_NAME),
			barrier.posts,
			"barrier",
			"barrier_posts"
		)

	var progress_generated: Dictionary = CourseProgress.build_progress(table)
	case.check(bool(progress_generated.get("ok", false)), "open progress builder accepts")
	if bool(progress_generated.get("ok", false)):
		var progress: CourseProgress.Progress = progress_generated["progress"]
		case.equal(
			scene.marker_counts().get("gates", -1),
			progress.gate_count,
			"open scene gate marker count"
		)
		case.equal(
			scene.marker_counts().get("reset_anchors", -1),
			progress.reset_anchor_count,
			"open scene anchor marker count"
		)
		case.equal(
			scene.marker_counts().get("grid_slots", -1),
			progress.start_grid.slot_count,
			"open scene grid marker count"
		)

	_check_collision_ownership(case, scene)
	_check_shoulder_winding(case, scene, table)
	_check_bounds(case, scene, table)
	_check_deterministic_rebuild(case, scene, table)
	return case.result()


# --- Case 3: negative controls ------------------------------------------------


func _case_negative_controls() -> Dictionary:
	var case := Case.new()
	case.name = "negative_controls"
	var table := load_table(OPEN_STRAIGHT_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "negative controls have an open table")
	if table == null:
		return case.result()

	var null_result: Dictionary = CourseSceneBaker.bake(null)
	case.check(not bool(null_result.get("ok", true)), "null table is refused")
	case.equal(
		str(null_result.get("code_name", "")),
		"bad_table",
		"null table refusal code"
	)
	case.check(null_result.get("scene", null) == null, "null table returns no scene")

	var bad_type: Dictionary = CourseSceneBaker.bake(table, [])
	case.check(not bool(bad_type.get("ok", true)), "non-dictionary options are refused")
	case.equal(str(bad_type.get("code_name", "")), "bad_options", "options type refusal code")

	var unknown: Dictionary = CourseSceneBaker.bake(table, {"unknown": {}})
	case.check(not bool(unknown.get("ok", true)), "unknown option is refused")
	case.equal(str(unknown.get("code_name", "")), "bad_options", "unknown option refusal code")

	var namespace_type: Dictionary = CourseSceneBaker.bake(table, {"terrain": 5})
	case.check(not bool(namespace_type.get("ok", true)), "non-dictionary namespace is refused")
	case.equal(
		str(namespace_type.get("code_name", "")),
		"bad_options",
		"namespace type refusal code"
	)

	# The no-collision control: a scene with no collision owner is refused.
	var no_collision: Dictionary = CourseSceneBaker.bake(table, {"collision_owners": []})
	case.check(
		not bool(no_collision.get("ok", true)),
		"a scene with no collision owner is refused"
	)
	case.equal(
		str(no_collision.get("code_name", "")),
		"missing_collision_owner",
		"no-collision refusal code"
	)
	case.check(
		no_collision.get("scene", null) == null,
		"no-collision refusal returns no scene"
	)

	var unknown_owner: Dictionary = CourseSceneBaker.bake(
		table, {"collision_owners": ["road", "bogus"]}
	)
	case.check(not bool(unknown_owner.get("ok", true)), "unknown collision owner is refused")
	case.equal(
		str(unknown_owner.get("code_name", "")),
		"bad_options",
		"unknown collision owner refusal code"
	)

	var bad_terrain: Dictionary = CourseSceneBaker.bake(
		table, {"terrain": {"margin_m": -1.0}}
	)
	case.check(not bool(bad_terrain.get("ok", true)), "bad terrain option is refused")
	case.equal(
		str(bad_terrain.get("code_name", "")),
		"generator_refused",
		"bad terrain option refusal code"
	)
	case.equal(
		str((bad_terrain.get("diagnostic", {}) as Dictionary).get("upstream_code_name", "")),
		"bad_options",
		"bad terrain option upstream code"
	)

	# The baker derives the bridge ground; a caller may not set it.
	for generator in CourseSceneBaker.BRIDGE_GROUND_CONSUMERS:
		var caller_ground: Dictionary = CourseSceneBaker.bake(
			table, {generator: {CourseTerrainGenerator.OPTION_BRIDGE_GROUND: {}}}
		)
		case.check(
			not bool(caller_ground.get("ok", true))
			and str(caller_ground.get("code_name", "")) == "bad_options",
			"caller-set %s bridge ground is refused" % generator
		)

	var bad_shoulder: Dictionary = CourseSceneBaker.bake(
		table, {"shoulder": {"width_m": 0.0}}
	)
	case.check(not bool(bad_shoulder.get("ok", true)), "zero shoulder width is refused")
	case.equal(
		str(bad_shoulder.get("code_name", "")),
		"bad_options",
		"zero shoulder width refusal code"
	)

	var bad_strip: Dictionary = CourseSceneBaker.bake(
		table, {"strip": {"max_segments_per_chunk": 0}}
	)
	case.check(not bool(bad_strip.get("ok", true)), "bad strip option is refused")
	case.equal(
		str(bad_strip.get("code_name", "")),
		"strip_refused",
		"bad strip option refusal code"
	)

	var bad_progress: Dictionary = CourseSceneBaker.bake(
		table, {"progress": {"gate_stations_m": [0.0, 5.0]}}
	)
	case.check(not bool(bad_progress.get("ok", true)), "bad progress option is refused")
	case.equal(
		str(bad_progress.get("code_name", "")),
		"progress_refused",
		"bad progress option refusal code"
	)

	return case.result()


# --- Case 4: determinism and copy safety --------------------------------------


func _case_determinism_and_copy_safety() -> Dictionary:
	var case := Case.new()
	case.name = "determinism_and_copy_safety"
	var table := load_table(RIVIERA_PATH, RIVIERA_SPACING_M, true)
	case.check(table != null, "determinism case builds a riviera table")
	if table == null:
		return case.result()

	var first: Dictionary = CourseSceneBaker.bake(table)
	case.check(bool(first.get("ok", false)), "determinism first bake is accepted")
	if not bool(first.get("ok", false)):
		return case.result()
	var scene: CourseSceneBaker.SceneDescription = first["scene"]
	var digest_before := scene.digest
	var json_before := JSON.stringify(scene.to_dictionary())

	var second: Dictionary = CourseSceneBaker.bake(table)
	case.check(bool(second.get("ok", false)), "determinism second bake is accepted")
	if bool(second.get("ok", false)):
		var other: CourseSceneBaker.SceneDescription = second["scene"]
		case.equal(other.digest, digest_before, "rebuild digest is identical")
		case.equal(
			JSON.stringify(other.to_dictionary()),
			json_before,
			"rebuild canonical JSON is identical"
		)

	# Mutating a returned node dictionary must not change the scene digest.
	var copy: Dictionary = scene.to_dictionary()
	var first_node: Dictionary = copy["nodes"][0]
	first_node["name"] = "Mutated"
	case.equal(scene.digest, digest_before, "mutating a returned node copy leaves the digest")

	# Mutating a returned instance copy must not change the referenced element.
	var terrain_generated: Dictionary = CourseTerrainGenerator.generate(table, _bridge_ground_options(table))
	case.check(bool(terrain_generated.get("ok", false)), "copy-safety terrain generator accepts")
	var terrain: CourseTerrainGenerator.TerrainResult = (
		terrain_generated["terrain"] if bool(terrain_generated.get("ok", false)) else null
	)
	if terrain != null:
		var original: Dictionary = terrain.element.instance(0)
		var original_origin: Vector3 = (original["transform"] as Transform3D).origin
		var mutated: Dictionary = terrain.element.instance(0)
		mutated["transform"] = Transform3D(Basis(), Vector3(123.0, 456.0, 789.0))
		var reread: Dictionary = terrain.element.instance(0)
		case.vector_close(
			(reread["transform"] as Transform3D).origin,
			original_origin,
			POSE_TOLERANCE,
			"element instance copies cannot rewrite the stored element"
		)

	# The scene stores the committed generator element by reference.
	var stored_terrain_result: Variant = (
		scene.generator_results.get("terrain", {}) as Dictionary
	).get("terrain", null)
	case.check(
		stored_terrain_result != null
		and scene.elements.get("terrain", null) == stored_terrain_result.element,
		"scene references its own committed terrain result element"
	)
	case.check(
		terrain != null
		and CourseSceneBaker.element_digest(scene.elements["terrain"])
		== CourseSceneBaker.element_digest(terrain.element),
		"scene terrain element digest matches the committed generator output"
	)
	case.check(
		scene.strip_bake != null and scene.progress != null,
		"scene references the committed strip bake and progress result"
	)
	return case.result()


# --- Small utilities ---------------------------------------------------------


static func _aabb_finite(p_bounds: AABB) -> bool:
	return (
		is_finite(p_bounds.position.x)
		and is_finite(p_bounds.position.y)
		and is_finite(p_bounds.position.z)
		and is_finite(p_bounds.size.x)
		and is_finite(p_bounds.size.y)
		and is_finite(p_bounds.size.z)
	)


## Triangle corners of a generator mesh in index order, as the baker lays
## out collision faces.
func _faces(p_mesh: CourseSceneBaker.CourseGeneratorMesh) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for index in range(p_mesh.triangle_count * 3):
		faces.append(p_mesh.vertex(p_mesh.index(index)))
	return faces
