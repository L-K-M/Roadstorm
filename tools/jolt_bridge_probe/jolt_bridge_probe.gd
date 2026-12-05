class_name JoltBridgeProbe
extends RefCounted
## Lab-only host for the existing logical bridge and production Jolt backend.
## This is not a training environment: one setup and one decision per run.

const BridgeFixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")
const Progress := preload("res://src/course/course_progress.gd")

var tree: SceneTree
var host: Node3D
var viewport: SubViewport
var bridge: RaceTrainingBridge
var table
var scene
var course_summary: Dictionary = {}
var placement_awaited := false

static func create(p_tree: SceneTree) -> JoltBridgeProbe:
	var probe := JoltBridgeProbe.new()
	probe.tree = p_tree
	return probe

## Builds the real baked course and bridge, then installs production hulls.
## Callers must await this before deciding; it deliberately waits out deferred
## placement and two physics synchronizations with no logical ticks.
func setup() -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return _error("course_parse")
	var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return _error("course_sample")
	var framed: Dictionary = RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return _error("course_frames")
	table = framed["frame_table"]
	var baked: Dictionary = Baker.bake(table, {"strip": {"max_segments_per_chunk": 1024}})
	if not bool(baked.get("ok", false)):
		return _error("course_bake:" + str(baked.get("error", "")))
	scene = baked["scene"]
	var progress_result: Dictionary = Progress.build_progress(table)
	if not bool(progress_result.get("ok", false)):
		return _error("course_progress")
	var recipes: Dictionary = BridgeFixture.load_tuning()
	if not bool(recipes.get("ok", false)):
		return _error("bridge_tuning")
	var configured: Dictionary = RaceTrainingBridge.configure(progress_result["progress"], BridgeFixture.participants(),
		recipes["tuning"], "sparrow.0", {
			"laps": 1, "difficulty": "racer", "max_ticks": 36000,
			"countdown_seconds": 0.0, "safety_cap_seconds": 600.0, "tick_rate_hz": 60.0,
		})
	if not bool(configured.get("ok", false)):
		return _error("bridge_configure_full:" + str(configured.get("error", "")))
	bridge = configured["bridge"]

	# Use a private live World3D; no playable scene or default backend is
	# involved. Nothing on the host advances logical state.
	viewport = SubViewport.new()
	viewport.name = "JoltBridgeProbeViewport"
	viewport.world_3d = World3D.new()
	viewport.own_world_3d = true
	tree.root.add_child(viewport)
	host = Node3D.new()
	host.name = "JoltBridgeProbeWorld"
	# No script or process callback on this host advances the simulation.
	host.set_physics_process(false)
	host.set_process(false)
	viewport.add_child(host)
	var built: Dictionary = Instance.instantiate(scene)
	if not bool(built.get("ok", false)):
		return _error("course_instantiate")
	course_summary = built["summary"]
	var course: Node3D = built["root"]
	host.add_child(course)
	# Match RaceWorld's static ownership convention for the baked course.
	for body in course.find_children("*", "StaticBody3D", true, false):
		body.collision_layer = 1
	var attached: Dictionary = bridge.simulation.attach_jolt_backend(host.get_world_3d())
	if not bool(attached.get("ok", false)):
		return _error("backend_attach:" + str(attached.get("error", "")))
	bridge.simulation.jolt_backend.install_bodies(course)
	# install_bodies() defers _place_all(). One process frame drains deferred
	# calls; physics frames synchronize the newly registered Jolt world.
	await tree.process_frame
	await tree.physics_frame
	await tree.physics_frame
	placement_awaited = true
	var backend := bridge.simulation.jolt_backend
	if not backend.setup_error.is_empty():
		return _error("deferred_placement:" + backend.setup_error)
	for id in backend.bodies:
		var item = backend.body_for(id)
		if item.last_safe_transform == Transform3D():
			return _error("placement_not_ready:" + str(id))
		if item.body.get_world_3d() != host.get_world_3d():
			return _error("wrong_world:" + str(id))
	return {"ok": true}

func idle_physics_frames(count: int = 3) -> void:
	for _index in range(count):
		await tree.physics_frame

func snapshot() -> Dictionary:
	var backend := bridge.simulation.jolt_backend
	var bodies := {}
	for id in backend.bodies:
		var item = backend.body_for(id)
		var pose: Transform3D = item.body.global_transform
		bodies[id] = [pose.basis.x.x, pose.basis.x.y, pose.basis.x.z,
			pose.basis.y.x, pose.basis.y.y, pose.basis.y.z,
			pose.basis.z.x, pose.basis.z.y, pose.basis.z.z,
			pose.origin.x, pose.origin.y, pose.origin.z]
	return {
		"state_digest": bridge.state_digest(), "logical_ticks": bridge.simulation._logical_ticks(),
		"race_ticks": bridge.simulation.state.race_ticks, "episode_steps": bridge.episode_steps,
		"observation": bridge.observation(), "bodies": bodies,
	}

func decide() -> Dictionary:
	return bridge.step([0.0, 1.0, -1.0, -1.0])

func shutdown() -> void:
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
