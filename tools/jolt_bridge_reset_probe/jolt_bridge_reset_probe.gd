class_name JoltBridgeResetProbe
extends RefCounted
## Private lab-only full host lifecycle. This does not extend bridge.reset().

const BridgeFixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")
const Progress := preload("res://src/course/course_progress.gd")

const SEED := 73
const ACTION := [0.0, 1.0, -1.0, -1.0]

var tree: SceneTree
var host: Node3D
var viewport: SubViewport
var bridge: RaceTrainingBridge
var scene
var course: Node3D
var course_summary: Dictionary = {}
var placement_awaited := false
var generation := 0
## Only controls retain a stale backend here. Positive runs must stay empty.
var retained_old_backends: Array = []
var retain_released_backend := false

static func create(p_tree: SceneTree) -> JoltBridgeResetProbe:
	var probe := JoltBridgeResetProbe.new()
	probe.tree = p_tree
	return probe

func setup(p_seed: int = SEED) -> Dictionary:
	if bridge != null or viewport != null or host != null:
		return _error("setup_requires_empty_host")
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return _error("course_parse")
	var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return _error("course_sample")
	var framed: Dictionary = RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return _error("course_frames")
	var table = framed["frame_table"]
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
	var configured: Dictionary = RaceTrainingBridge.configure(progress_result["progress"],
		BridgeFixture.participants(), recipes["tuning"], "sparrow.0", {
			"laps": 1, "difficulty": "racer", "max_ticks": 36000,
			"countdown_seconds": 0.0, "safety_cap_seconds": 600.0, "tick_rate_hz": 60.0,
		})
	if not bool(configured.get("ok", false)):
		return _error("bridge_configure_full:" + str(configured.get("error", "")))
	bridge = configured["bridge"]
	var reset: Dictionary = bridge.reset(p_seed)
	if not bool(reset.get("ok", false)):
		return _error("bridge_seed_reset:" + str(reset.get("error", "")))
	viewport = SubViewport.new()
	viewport.name = "JoltBridgeResetProbeViewport"
	viewport.world_3d = World3D.new()
	viewport.own_world_3d = true
	tree.root.add_child(viewport)
	host = Node3D.new()
	host.name = "JoltBridgeResetProbeWorld"
	host.set_physics_process(false)
	host.set_process(false)
	viewport.add_child(host)
	var built: Dictionary = Instance.instantiate(scene)
	if not bool(built.get("ok", false)):
		return _error("course_instantiate")
	course_summary = built["summary"]
	course = built["root"]
	host.add_child(course)
	for body in course.find_children("*", "StaticBody3D", true, false):
		body.collision_layer = 1
	var attached: Dictionary = bridge.simulation.attach_jolt_backend(host.get_world_3d())
	if not bool(attached.get("ok", false)):
		return _error("backend_attach:" + str(attached.get("error", "")))
	bridge.simulation.jolt_backend.install_bodies(course)
	await tree.process_frame
	await tree.physics_frame
	await tree.physics_frame
	placement_awaited = true
	var backend := bridge.simulation.jolt_backend
	if not backend.setup_error.is_empty():
		return _error("deferred_placement:" + backend.setup_error)
	if backend.bodies.size() != 8:
		return _error("body_count:" + str(backend.bodies.size()))
	for id in backend.bodies:
		var item = backend.body_for(id)
		if item.last_safe_transform == Transform3D():
			return _error("placement_not_ready:" + str(id))
		if item.body.get_world_3d() != host.get_world_3d():
			return _error("wrong_world:" + str(id))
	generation += 1
	return {"ok": true, "generation": generation}

## Intentionally does not call bridge.reset(). The caller must release the old
## simulation/backend, construct a new same-seed bridge, and rebuild attachment.
func snapshot() -> Dictionary:
	var backend := bridge.simulation.jolt_backend
	var bodies := {}
	for id in backend.bodies:
		var pose: Transform3D = backend.body_for(id).body.global_transform
		bodies[id] = [pose.basis.x.x, pose.basis.x.y, pose.basis.x.z,
			pose.basis.y.x, pose.basis.y.y, pose.basis.y.z,
			pose.basis.z.x, pose.basis.z.y, pose.basis.z.z,
			pose.origin.x, pose.origin.y, pose.origin.z]
	return {
		"state_digest": bridge.state_digest(), "initial_digest": RaceSimulation.digest(bridge.initial_capture),
		"logical_ticks": bridge.simulation._logical_ticks(), "race_ticks": bridge.simulation.state.race_ticks,
		"episode_steps": bridge.episode_steps, "observation": bridge.observation(), "bodies": bodies,
		"backend_setup_error": backend.setup_error, "backend_id": backend.BACKEND_ID,
		"generation": generation,
	}

func decide(p_action: Array = ACTION) -> Dictionary:
	return bridge.step(p_action)

## Releases the production attachment before its course/body owners. Returns
## weak handles so the validator can prove actual engine/reference cleanup.
func release() -> Dictionary:
	if bridge == null or bridge.simulation == null or bridge.simulation.jolt_backend == null:
		return {"old_backend": null, "old_simulation": null, "old_host": null,
			"old_viewport": null, "old_world": null, "old_course": null, "old_bodies": {}}
	var proof := {"old_backend": weakref(bridge.simulation.jolt_backend),
		"old_simulation": weakref(bridge.simulation), "old_host": weakref(host),
		"old_viewport": weakref(viewport), "old_world": weakref(host.get_world_3d()),
		"old_course": weakref(course), "old_bodies": {}}
	var old_backend := bridge.simulation.jolt_backend
	for id in old_backend.bodies:
		proof["old_bodies"][id] = weakref(old_backend.body_for(id).body)
	old_backend.shutdown()
	if retain_released_backend:
		# Negative control only: keep the real old backend object alive.
		retained_old_backends.append(old_backend)
	bridge.simulation.jolt_backend = null
	bridge.simulation = null
	bridge = null
	if is_instance_valid(course):
		course.free()
	course = null
	if is_instance_valid(host):
		host.free()
	host = null
	if is_instance_valid(viewport):
		viewport.free()
	viewport = null
	scene = null
	return proof

func shutdown() -> Dictionary:
	if retained_old_backends.is_empty():
		return release()
	# A negative control deliberately retains stale production backends. The
	# validator must fail its no-retained-backend assertion before this cleanup.
	var proof := release()
	for backend in retained_old_backends:
		backend.shutdown()
	retained_old_backends.clear()
	return proof

func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}
