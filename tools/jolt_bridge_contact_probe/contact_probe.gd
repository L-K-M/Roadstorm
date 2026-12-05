class_name JoltContactProbe
extends RefCounted
## Private optional wall-contact host. Production code is only consumed.
## One hull avoids unrelated AI car-car feed refusals during measurement.

const BridgeFixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")
const Progress := preload("res://src/course/course_progress.gd")
const ACTION: Array[float] = [0.0, 1.0, -1.0, -1.0]
const PRE_ROLL_DECISIONS := 12
const WALL_HALF_EXTENTS := Vector3(3.0, 1.5, 0.25)

var tree: SceneTree
var host: Node3D
var viewport: SubViewport
var bridge: RaceTrainingBridge
var course_summary: Dictionary = {}
var wall: StaticBody3D
var wall_shape: BoxShape3D
var wall_collider_id := -1
var wall_enabled := true
var pre_roll_responses: Array[Dictionary] = []

static func create(p_tree: SceneTree) -> JoltContactProbe:
	var probe := JoltContactProbe.new()
	probe.tree = p_tree
	return probe

func setup(p_wall_enabled: bool) -> Dictionary:
	wall_enabled = p_wall_enabled
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return _error("course_parse")
	var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return _error("course_sample")
	var framed: Dictionary = RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return _error("course_frames")
	var baked: Dictionary = Baker.bake(framed["frame_table"], {"strip": {"max_segments_per_chunk": 1024}})
	if not bool(baked.get("ok", false)):
		return _error("course_bake:" + str(baked.get("error", "")))
	var built_progress: Dictionary = Progress.build_progress(framed["frame_table"])
	if not bool(built_progress.get("ok", false)):
		return _error("course_progress")
	var recipes: Dictionary = BridgeFixture.load_tuning()
	if not bool(recipes.get("ok", false)):
		return _error("bridge_tuning")
	var participants: Array = BridgeFixture.participants().slice(0, 1)
	var configured: Dictionary = RaceTrainingBridge.configure(built_progress["progress"], participants,
		recipes["tuning"], "sparrow.0", {"laps": 1, "difficulty": "racer", "max_ticks": 36000,
			"countdown_seconds": 0.0, "safety_cap_seconds": 600.0, "tick_rate_hz": 60.0})
	if not bool(configured.get("ok", false)):
		return _error("bridge_configure:" + str(configured.get("error", "")))
	bridge = configured["bridge"]
	viewport = SubViewport.new()
	viewport.name = "JoltContactProbeViewport"
	viewport.world_3d = World3D.new()
	viewport.own_world_3d = true
	tree.root.add_child(viewport)
	host = Node3D.new()
	host.name = "JoltContactProbeWorld"
	host.set_physics_process(false)
	host.set_process(false)
	viewport.add_child(host)
	var built: Dictionary = Instance.instantiate(baked["scene"])
	if not bool(built.get("ok", false)):
		return _error("course_instantiate")
	course_summary = built["summary"]
	var course: Node3D = built["root"]
	host.add_child(course)
	for body in course.find_children("*", "StaticBody3D", true, false):
		body.collision_layer = 1
	var attached: Dictionary = bridge.simulation.attach_jolt_backend(host.get_world_3d())
	if not bool(attached.get("ok", false)):
		return _error("backend_attach:" + str(attached.get("error", "")))
	backend().install_bodies(course)
	await tree.process_frame
	await tree.physics_frame
	await tree.physics_frame
	if not backend().setup_error.is_empty():
		return _error("deferred_placement:" + backend().setup_error)
	for id in backend().bodies:
		var item := backend().body_for(id)
		if item.last_safe_transform == Transform3D():
			return _error("placement_not_ready:" + str(id))
		if item.body.get_world_3d() != host.get_world_3d():
			return _error("wrong_world:" + str(id))
	for _index in range(PRE_ROLL_DECISIONS):
		var response: Dictionary = decide(ACTION)
		if not bool(response.get("ok", false)):
			return _error("pre_roll:" + str(response.get("detail", response.get("error", ""))))
		if int(response.get("consumed_ticks", -1)) != 12:
			return _error("pre_roll_tick_count:" + str(response.get("consumed_ticks", -1)))
		pre_roll_responses.append({"consumed_ticks": response["consumed_ticks"],
			"logical_ticks": response.get("logical_ticks", -1), "race_ticks": response.get("race_ticks", -1)})
	return await _place_wall()

func decide(p_action: Array[float] = ACTION) -> Dictionary:
	return bridge.step(p_action)

func backend() -> RaceJoltBackend:
	return bridge.simulation.jolt_backend

func wall_transform() -> Transform3D:
	return wall.global_transform

func wall_half_extents() -> Vector3:
	return WALL_HALF_EXTENTS

func body() -> CharacterBody3D:
	return backend().body_for("sparrow.0").body as CharacterBody3D

func snapshot() -> Dictionary:
	var bodies := {}
	for id in backend().bodies:
		var pose: Transform3D = backend().body_for(id).body.global_transform
		bodies[id] = [pose.basis.x.x, pose.basis.x.y, pose.basis.x.z,
			pose.basis.y.x, pose.basis.y.y, pose.basis.y.z,
			pose.basis.z.x, pose.basis.z.y, pose.basis.z.z,
			pose.origin.x, pose.origin.y, pose.origin.z]
	return {"state_digest": bridge.state_digest(), "logical_ticks": bridge.simulation._logical_ticks(),
		"race_ticks": bridge.simulation.state.race_ticks, "episode_steps": bridge.episode_steps, "bodies": bodies}

func _place_wall() -> Dictionary:
	var car := body()
	if car == null:
		return _error("missing_target_hull")
	var forward := (-car.global_basis.z).normalized()
	var speed := float(bridge.simulation.cars["sparrow.0"].car.velocity_m_s.length())
	var gap := 0.35
	var center := car.global_position + forward * (0.5 * backend().body_for("sparrow.0").shape.size.z + gap)
	center.y += 0.325
	wall = StaticBody3D.new()
	wall.name = "JoltContactProbeWall"
	wall.collision_layer = 1 if wall_enabled else 0
	wall.collision_mask = 0
	host.add_child(wall)
	wall.global_transform = Transform3D(car.global_basis, center)
	wall_shape = BoxShape3D.new()
	wall_shape.size = WALL_HALF_EXTENTS * 2.0
	var collision := CollisionShape3D.new()
	collision.shape = wall_shape
	wall.add_child(collision)
	await tree.physics_frame
	await tree.physics_frame
	wall_collider_id = wall.get_instance_id()
	return {"ok": true, "gap_m": gap, "speed_m_s": speed,
		"wall_collider_id": wall_collider_id, "collision_layer": wall.collision_layer}

func shutdown() -> void:
	if is_instance_valid(wall):
		wall.free()
	wall = null
	if bridge != null and bridge.simulation != null and bridge.simulation.jolt_backend != null:
		bridge.simulation.jolt_backend.shutdown()
		bridge.simulation.jolt_backend = null
	bridge = null
	if is_instance_valid(host):
		host.free()
	host = null
	if is_instance_valid(viewport):
		viewport.free()
	viewport = null

func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}
