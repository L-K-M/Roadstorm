extends SceneTree
## Opt-in lifecycle validator for JoltTrainingHost on real Riviera geometry.

const Host := preload("res://src/learning/jolt_training_host.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")

const SEED := 73
const ACTION := [0.0, 1.0, -1.0, -1.0]
const CAR_IDS := ["car.sparrow", "car.comet", "car.slidewinder"]

var checks := 0
var failures: Array[String] = []
var metrics: Dictionary = {}
var control := ""


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--control="):
			control = argument.trim_prefix("--control=")
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("JOLT_HOST_FAIL ", label)


func _run() -> void:
	var course := _build_course()
	if not bool(course.get("ok", false)):
		check(false, "real Riviera course build: " + str(course.get("error", "")))
		_finish()
		return
	var configured := _configure_bridge(course["scene"].progress)
	if not bool(configured.get("ok", false)):
		check(false, "configure eight-body bridge: " + str(configured.get("error", "")))
		_finish()
		return
	var bridge: RaceTrainingBridge = configured["bridge"]
	check(course["scene"].course_id == "course.riviera_run", "lab uses the real committed Riviera course")
	check(course["scene"].progress.to_dictionary() == bridge.progress.to_dictionary(), "bridge uses the baked Riviera progress data")

	# Invalid setup must fail before resetting or attaching to the caller bridge.
	var before_invalid := bridge.state_digest()
	var mismatched := _mismatched_scene(course["scene"])
	var invalid_host := Host.new()
	var invalid_setup: Dictionary = await invalid_host.setup(self, bridge, mismatched, SEED)
	check(not bool(invalid_setup.get("ok", false)), "mismatched baked scene is rejected")
	check(str(invalid_setup.get("error", "")) == "course_mismatch", "mismatched scene returns explicit course_mismatch")
	check(invalid_host.status().get("state", "") == "FAILED", "invalid setup exposes FAILED state")
	check(bridge.state_digest() == before_invalid, "invalid setup does not mutate the caller bridge")
	check(bridge.simulation.jolt_backend == null, "invalid setup leaves no backend attachment")
	check(_no_host_nodes(), "invalid setup leaves no host nodes")
	invalid_host.shutdown()

	# A structurally valid but collisionless baked scene reaches real deferred
	# placement and must fail there, after partial backend/body allocation.
	var collisionless_host := Host.new()
	var placement_failure: Dictionary = await collisionless_host.setup(self, bridge, _without_collision(course["scene"]), SEED)
	check(not bool(placement_failure.get("ok", false)), "collisionless course fails real deferred placement")
	check(str(placement_failure.get("error", "")) == "deferred_placement_failed", "placement failure returns an explicit host error")
	check(collisionless_host.status().get("state", "") == "FAILED", "placement failure exposes FAILED state")
	check(bridge.simulation.jolt_backend == null, "placement failure detaches the partial backend")
	check(_no_host_nodes(), "placement failure leaves no partial host or hull nodes")
	collisionless_host.shutdown()

	var host := Host.new()
	var early := host.decide(ACTION)
	check(not bool(early.get("ok", false)) and str(early.get("error", "")) == "not_ready", "decision before setup is refused")
	var setup_started := host.start_setup(self, bridge, course["scene"], SEED)
	check(bool(setup_started.get("started", false)), "setup enters pending state")
	var overlapping_setup := host.start_setup(self, bridge, course["scene"], SEED)
	check(str(overlapping_setup.get("error", "")) == "busy", "overlapping setup is refused")
	var overlapping_reset := host.start_reset(SEED)
	check(str(overlapping_reset.get("error", "")) == "busy", "reset during setup is refused")
	var during_setup := host.decide(ACTION)
	check(not bool(during_setup.get("ok", false)) and str(during_setup.get("error", "")) == "not_ready", "decision during setup is refused")
	var setup_pending = setup_started["operation"]
	await setup_pending.finished
	var setup: Dictionary = setup_pending.result
	check(bool(setup.get("ok", false)), "host setup: " + str(setup.get("detail", setup.get("error", ""))))
	if not bool(setup.get("ok", false)):
		host.shutdown()
		_finish()
		return
	check(host.is_ready() and host.status().get("ready", false), "host exposes READY only after placement")
	check(host.status().get("placement_awaited", false), "deferred placement was awaited")
	check(int(setup.get("body_count", 0)) == 8, "setup installs eight real production hulls")
	check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics", "pinned Jolt project setting")
	var backend: RaceJoltBackend = bridge.simulation.jolt_backend
	check(backend.BACKEND_ID == "roadstorm.race_jolt.v1", "production backend identity")
	check(backend.get_script().resource_path == "res://src/race/race_jolt_backend.gd", "production backend script identity")
	check(bridge.get_script().resource_path == "res://src/learning/race_training_bridge.gd", "production bridge script identity")
	var host_node: Node3D = root.find_child("JoltTrainingHostWorld", true, false)
	check(host_node != null and host_node.get_world_3d() != root.world_3d, "host owns a private World3D")
	check(host_node != null and not host_node.is_physics_processing() and not host_node.is_processing(), "host has no automatic processing")
	check(backend.owner_simulation() == bridge.simulation, "backend belongs to the caller bridge simulation")
	check(backend.bodies.size() == bridge.simulation.cars.size(), "hull count derives from configured participants")
	check(int(host.snapshot().get("course_summary", {}).get("collision_body_count", 0)) > 0, "real baked course collision is present")
	metrics["course_digest"] = course["scene"].digest
	metrics["backend_id"] = backend.BACKEND_ID
	metrics["body_count"] = backend.bodies.size()

	var initial_one := host.snapshot()
	check(initial_one.get("ok", false), "initial snapshot is available while READY")
	check(int(initial_one.get("logical_ticks", -1)) == 0 and int(initial_one.get("race_ticks", -1)) == 0, "first generation starts at zero clocks")
	for _index in range(3):
		await physics_frame
	var idle := host.snapshot()
	check(idle.get("state_digest", "") == initial_one.get("state_digest", ""), "idle physics frames do not advance logical state")
	check(idle.get("bodies", {}) == initial_one.get("bodies", {}), "idle physics frames do not move hulls")
	var decision_one: Dictionary = host.decide(ACTION)
	var after_one := host.snapshot()
	check(bool(decision_one.get("ok", false)), "first decision: " + str(decision_one.get("detail", decision_one.get("error", ""))))
	check(int(decision_one.get("consumed_ticks", -1)) == 12, "first decision consumes exactly 12 ticks")
	check(int(after_one.get("logical_ticks", -1)) == 12 and int(after_one.get("race_ticks", -1)) == 12, "first decision advances both clocks by 12")
	check(after_one.get("bodies", {}) != initial_one.get("bodies", {}), "first decision moves real hulls")
	check(backend.last_result != null and int(backend.last_result.tick_index) == 11, "production motion result covers the final tick")
	check(bridge.simulation.diagnostic.is_empty(), "simulation diagnostic remains empty")
	metrics["epoch1_state_digest"] = after_one.get("state_digest", "")

	var ownership_ok := await _ownership_regressions(course["scene"], host, bridge)
	if not ownership_ok:
		host.shutdown()
		_finish()
		return

	# Drop all strong old-engine references before the host reset. The negative
	# retention control deliberately keeps the real old RefCounted backend.
	backend = null
	host_node = null
	var retained_backend: RaceJoltBackend = null
	if control == "stale-retained-backend":
		retained_backend = bridge.simulation.jolt_backend
	var reset_result: Dictionary = await host.reset(SEED)
	check(bool(reset_result.get("ok", false)), "same-seed host reset: " + str(reset_result.get("detail", reset_result.get("error", ""))))
	if not bool(reset_result.get("ok", false)):
		retained_backend = null
		host.shutdown()
		_finish()
		return
	check(int(reset_result.get("generation", 0)) == 2, "reset creates a second host generation")
	await process_frame
	var released_ok := _released(reset_result.get("released", {}), 8)
	check(released_ok, "reset releases old backend/world/host/course/all hull references")
	check(_no_host_nodes() == false, "reset installed a new live host generation")
	backend = bridge.simulation.jolt_backend
	check(backend.bodies.size() == 8, "reset installs eight new real hulls")
	check(host.status().get("placement_awaited", false), "reset awaits deferred placement before decisions")
	var initial_two := host.snapshot()
	check(initial_two.get("state_digest", "") == initial_one.get("state_digest", ""), "same-seed reset restores initial logical digest")
	check(initial_two.get("bodies", {}) == initial_one.get("bodies", {}), "same-seed reset restores all eight actual initial body transforms")
	if control == "changed-body-transform":
		var changed_id: String = initial_two["bodies"].keys()[0]
		var changed_body: CharacterBody3D = backend.body_for(changed_id).body
		changed_body.global_transform.origin.x += 0.25
		var changed_snapshot := host.snapshot()
		check(changed_snapshot.get("bodies", {}) != initial_one.get("bodies", {}), "control changes a real installed hull")
		initial_two = changed_snapshot
		check(initial_two.get("state_digest", "") == initial_one.get("state_digest", ""), "changed-body control preserves logical state")
		check(initial_two.get("bodies", {}) == initial_one.get("bodies", {}), "same-seed reset restores all eight actual initial body transforms")
	metrics["initial_state_digest"] = initial_two.get("state_digest", "")

	for _index in range(2):
		await physics_frame
	var decision_two: Dictionary = host.decide(ACTION)
	var after_two := host.snapshot()
	check(bool(decision_two.get("ok", false)), "second decision: " + str(decision_two.get("detail", decision_two.get("error", ""))))
	check(decision_two == decision_one, "same-seed first decision exactly replays response/observation/reward")
	check(after_two.get("state_digest", "") == after_one.get("state_digest", ""), "same-seed first decision restores logical digest")
	check(after_two.get("bodies", {}) == after_one.get("bodies", {}), "same-seed first decision restores all eight hull transforms")
	check(int(decision_two.get("consumed_ticks", -1)) == 12, "second decision consumes exactly 12 ticks")
	check(backend.last_result != null and int(backend.last_result.tick_index) == 11, "second production result covers the final tick")
	metrics["epoch2_state_digest"] = after_two.get("state_digest", "")
	retained_backend = null
	backend = null

	# Cancel a reset while it is awaiting real placement. shutdown() owns the
	# synchronous cleanup; the pending coroutine must resume with interrupted.
	var pending_reset := host.start_reset(SEED)
	check(bool(pending_reset.get("started", false)), "interruption reset enters pending state")
	var overlapping_pending_reset := host.start_reset(SEED)
	check(str(overlapping_pending_reset.get("error", "")) == "busy", "overlapping reset is refused")
	var overlapping_pending_setup := host.start_setup(self, bridge, course["scene"], SEED)
	check(str(overlapping_pending_setup.get("error", "")) == "busy", "setup during reset is refused")
	var shutdown_result: Dictionary = host.shutdown()
	var interrupted_pending = pending_reset["operation"]
	await interrupted_pending.finished
	var interrupted_result: Dictionary = interrupted_pending.result
	check(bool(shutdown_result.get("interrupted", false)), "shutdown reports interruption of pending reset")
	check(not bool(interrupted_result.get("ok", false)) and str(interrupted_result.get("error", "")) == "interrupted", "pending reset resumes with explicit interruption")
	check(host.status().get("state", "") == "SHUTDOWN" and not host.is_ready(), "interrupted host ends SHUTDOWN")
	check(bridge.simulation.jolt_backend == null, "interruption detaches the production backend")
	await process_frame
	await physics_frame
	await physics_frame
	check(_released(shutdown_result.get("released", {}), 8), "interruption releases partial world/course/backend/all hulls")
	check(_no_host_nodes(), "interruption leaves no host or racer nodes in the tree")
	var after_shutdown := host.decide(ACTION)
	check(not bool(after_shutdown.get("ok", false)) and str(after_shutdown.get("error", "")) == "not_ready", "decision after shutdown is refused")
	var reset_after_shutdown := host.start_reset(SEED)
	check(not bool(reset_after_shutdown.get("ok", false)) and str(reset_after_shutdown.get("error", "")) == "not_ready", "reset after shutdown is refused")
	check(bridge != null and bridge.simulation != null, "caller retains the configured bridge after host shutdown")
	metrics.merge({"control": control, "training": false, "parity_claim": false,
		"same_seed_host_reset": true, "interruption_cleanup": true})
	_finish()


func _ownership_regressions(scene: Baker.SceneDescription, host: JoltTrainingHost, bridge: RaceTrainingBridge) -> bool:
	var ownership_configured := _configure_bridge(scene.progress)
	if not bool(ownership_configured.get("ok", false)):
		check(false, "configure ownership bridge")
		return false
	var ownership_bridge: RaceTrainingBridge = ownership_configured["bridge"]
	var ownership_host := Host.new()
	var ownership_setup: Dictionary = await ownership_host.setup(self, ownership_bridge, scene, SEED)
	if not bool(ownership_setup.get("ok", false)):
		check(false, "set up ownership host")
		ownership_host.shutdown()
		return false
	var foreign_host := Host.new()
	var foreign_configured := _configure_bridge(scene.progress)
	if not bool(foreign_configured.get("ok", false)):
		check(false, "configure foreign ownership bridge")
		return false
	var foreign_bridge: RaceTrainingBridge = foreign_configured["bridge"]
	var foreign_setup: Dictionary = await foreign_host.setup(self, foreign_bridge, scene, SEED + 1)
	if not bool(foreign_setup.get("ok", false)):
		check(false, "set up real foreign ownership generation")
		foreign_host.shutdown()
		return false
	var foreign_backend: RaceJoltBackend = foreign_bridge.simulation.jolt_backend
	var foreign_simulation: RaceSimulation = foreign_bridge.simulation
	var foreign_state := foreign_bridge.state_digest()
	var foreign_bodies := _raw_bodies(foreign_backend)
	var foreign_result: WeakRef = weakref(foreign_backend.last_result)
	check(foreign_bodies.size() == 8, "foreign generation has eight real installed hulls")

	# A replacement backend is still fully functional foreign property, not a
	# new attachment belonging to this host.
	var host_backend_weak: WeakRef = weakref(ownership_bridge.simulation.jolt_backend)
	ownership_bridge.simulation.jolt_backend = foreign_backend
	check(not ownership_host.is_ready() and not ownership_host.status().get("ready", false), "foreign backend replacement revokes READY")
	var backend_decision := ownership_host.decide(ACTION)
	check(str(backend_decision.get("error", "")) == "not_ready", "foreign backend replacement refuses decide")
	var backend_intent := ownership_host.decide_intent(ACTION)
	check(str(backend_intent.get("error", "")) == "not_ready", "foreign backend replacement refuses decide_intent")
	check(str(ownership_host.snapshot().get("error", "")) == "not_ready", "foreign backend replacement refuses snapshot")
	check(str(ownership_host.start_reset(SEED).get("error", "")) == "not_ready", "foreign backend replacement refuses reset")
	check(_foreign_preserved(foreign_bridge, foreign_backend, foreign_simulation, foreign_state, foreign_bodies, foreign_result), "foreign backend identity and state survive host refusal")
	var backend_shutdown := ownership_host.shutdown()
	await process_frame
	await physics_frame
	check(_released(backend_shutdown.get("released", {}), 8), "backend replacement shutdown releases host backend/world/host/course/all hulls")
	check(host_backend_weak.get_ref() == null, "backend replacement shutdown releases captured host backend")
	check(ownership_bridge.simulation.jolt_backend == foreign_backend, "backend replacement shutdown preserves foreign attachment")
	check(_foreign_preserved(foreign_bridge, foreign_backend, foreign_simulation, foreign_state, foreign_bodies, foreign_result), "backend replacement shutdown preserves foreign state")
	foreign_host.shutdown()
	await process_frame
	ownership_bridge.simulation.jolt_backend = null

	# Replacing the simulation also replaces the location of any attachment.
	# Host cleanup must not detach or reset this caller-owned simulation.
	var simulation_host := Host.new()
	var simulation_configured := _configure_bridge(scene.progress)
	if not bool(simulation_configured.get("ok", false)):
		check(false, "configure simulation ownership bridge")
		return false
	var simulation_bridge: RaceTrainingBridge = simulation_configured["bridge"]
	var simulation_setup: Dictionary = await simulation_host.setup(self, simulation_bridge, scene, SEED)
	if not bool(simulation_setup.get("ok", false)):
		check(false, "set up simulation ownership host")
		simulation_host.shutdown()
		return false
	var replacement_simulation := foreign_simulation
	var replacement_state := replacement_simulation.initial_state()
	var replacement_backend: RaceJoltBackend = null
	simulation_bridge.simulation = replacement_simulation
	check(not simulation_host.is_ready(), "foreign simulation replacement revokes READY")
	check(str(simulation_host.decide(ACTION).get("error", "")) == "not_ready", "foreign simulation replacement refuses decide")
	check(str(simulation_host.snapshot().get("error", "")) == "not_ready", "foreign simulation replacement refuses snapshot")
	check(str(simulation_host.start_reset(SEED).get("error", "")) == "not_ready", "foreign simulation replacement refuses reset")
	var simulation_shutdown := simulation_host.shutdown()
	await process_frame
	check(_released(simulation_shutdown.get("released", {}), 8), "simulation replacement shutdown releases host objects")
	check(simulation_bridge.simulation == replacement_simulation and replacement_backend == null, "simulation replacement shutdown preserves caller simulation and attachment")
	check(replacement_simulation.initial_state() == replacement_state, "simulation replacement shutdown preserves foreign logical state")
	simulation_bridge.simulation = null

	# Swap ownership after construction but before deferred setup completes.
	var pending_host := Host.new()
	var pending_configured := _configure_bridge(scene.progress)
	if not bool(pending_configured.get("ok", false)):
		check(false, "configure pending ownership bridge")
		return false
	var pending_bridge: RaceTrainingBridge = pending_configured["bridge"]
	var pending_foreign := await _foreign_generation(scene, SEED + 3)
	if pending_foreign.is_empty():
		check(false, "set up pending foreign generation")
		return false
	var pending_started := pending_host.start_setup(self, pending_bridge, scene, SEED + 2)
	if not bool(pending_started.get("started", false)):
		check(false, "pending ownership setup starts")
		pending_host.shutdown()
		return false
	var pending_proof := _host_proof(pending_host)
	var pending_owned_weak: WeakRef = weakref(pending_bridge.simulation.jolt_backend)
	pending_bridge.simulation.jolt_backend = pending_foreign["backend"]
	var pending_operation = pending_started["operation"]
	await pending_operation.finished
	var pending_result: Dictionary = pending_operation.result
	check(str(pending_result.get("error", "")) == "ownership_changed", "pending setup detects foreign backend replacement")
	check(pending_host.status().get("state", "") == "FAILED" and not pending_host.is_ready(), "pending setup ownership failure cannot become READY")
	await process_frame
	check(_released(pending_proof, 8), "pending setup ownership failure releases host objects")
	pending_host.shutdown()
	check(pending_owned_weak.get_ref() == null, "pending setup ownership failure releases captured host backend")
	check(_foreign_preserved(pending_foreign["bridge"], pending_foreign["backend"], pending_foreign["simulation"], pending_foreign["state"], pending_foreign["bodies"], pending_foreign["result"]), "pending setup failure preserves foreign generation")
	pending_foreign["host"].shutdown()
	pending_bridge.simulation.jolt_backend = null

	# Reset has the same asynchronous ownership boundary as setup.
	var reset_host := Host.new()
	var reset_configured := _configure_bridge(scene.progress)
	if not bool(reset_configured.get("ok", false)):
		check(false, "configure reset ownership bridge")
		return false
	var reset_bridge: RaceTrainingBridge = reset_configured["bridge"]
	var reset_setup: Dictionary = await reset_host.setup(self, reset_bridge, scene, SEED + 4)
	if not bool(reset_setup.get("ok", false)):
		check(false, "set up reset ownership host")
		reset_host.shutdown()
		return false
	var reset_foreign := await _foreign_generation(scene, SEED + 6)
	if reset_foreign.is_empty():
		check(false, "set up reset foreign generation")
		reset_host.shutdown()
		return false
	var reset_started := reset_host.start_reset(SEED + 5)
	if not bool(reset_started.get("started", false)):
		check(false, "reset ownership replacement starts")
		reset_host.shutdown()
		return false
	var reset_proof := _host_proof(reset_host)
	var reset_owned_weak: WeakRef = weakref(reset_bridge.simulation.jolt_backend)
	reset_bridge.simulation = reset_foreign["simulation"]
	var reset_operation = reset_started["operation"]
	await reset_operation.finished
	var reset_ownership: Dictionary = reset_operation.result
	check(str(reset_ownership.get("error", "")) == "ownership_changed", "pending reset detects foreign simulation replacement")
	check(reset_host.status().get("state", "") == "FAILED" and not reset_host.is_ready(), "pending reset ownership failure cannot become READY")
	await process_frame
	check(_released(reset_proof, 8), "pending reset ownership failure releases host objects")
	reset_host.shutdown()
	check(reset_owned_weak.get_ref() == null, "pending reset ownership failure releases captured host backend")
	check(reset_bridge.simulation == reset_foreign["simulation"] and reset_foreign["simulation"].jolt_backend == reset_foreign["backend"], "pending reset failure preserves foreign simulation attachment")
	check(reset_foreign["bridge"].state_digest() == reset_foreign["state"] and _raw_bodies(reset_foreign["backend"]) == reset_foreign["bodies"], "pending reset failure preserves foreign logical and body state")
	reset_foreign["host"].shutdown()
	reset_bridge.simulation = null
	metrics["ownership_regressions"] = true
	return failures.is_empty()


func _foreign_generation(scene: Baker.SceneDescription, seed: int) -> Dictionary:
	var configured := _configure_bridge(scene.progress)
	if not bool(configured.get("ok", false)):
		return {}
	var foreign_bridge: RaceTrainingBridge = configured["bridge"]
	var foreign_host := Host.new()
	var setup: Dictionary = await foreign_host.setup(self, foreign_bridge, scene, seed)
	if not bool(setup.get("ok", false)):
		foreign_host.shutdown()
		return {}
	var backend: RaceJoltBackend = foreign_bridge.simulation.jolt_backend
	return {"host": foreign_host, "bridge": foreign_bridge, "simulation": foreign_bridge.simulation,
		"backend": backend, "state": foreign_bridge.state_digest(), "bodies": _raw_bodies(backend),
		"result": weakref(backend.last_result)}


func _raw_bodies(backend: RaceJoltBackend) -> Dictionary:
	var result := {}
	for id in backend.bodies:
		result[str(id)] = backend.body_for(str(id)).body.global_transform
	return result


func _foreign_preserved(foreign_bridge: RaceTrainingBridge, backend: RaceJoltBackend, simulation: RaceSimulation, state: String, bodies: Dictionary, result: WeakRef) -> bool:
	return foreign_bridge.simulation == simulation and simulation.jolt_backend == backend \
		and backend.owner_simulation() == simulation and foreign_bridge.state_digest() == state \
		and _raw_bodies(backend) == bodies and result.get_ref() == backend.last_result \
		and backend.setup_error.is_empty()


func _build_course() -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "course_parse"}
	var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "course_sample"}
	var framed: Dictionary = RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return {"ok": false, "error": "course_frames"}
	var baked: Dictionary = Baker.bake(framed["frame_table"], {"strip": {"max_segments_per_chunk": 1024}})
	if not bool(baked.get("ok", false)):
		return {"ok": false, "error": "course_bake:" + str(baked.get("error", ""))}
	return {"ok": true, "scene": baked["scene"]}


func _configure_bridge(progress) -> Dictionary:
	var tuning := _load_tuning()
	if not bool(tuning.get("ok", false)):
		return tuning
	var participants: Array = []
	for slot in range(8):
		var car_id: String = CAR_IDS[slot % CAR_IDS.size()]
		participants.append({"participant_id": "%s.%d" % [car_id.trim_prefix("car."), slot / CAR_IDS.size()],
			"display_name": car_id.trim_prefix("car."), "is_human": false, "grid_slot": slot})
	var configured := RaceTrainingBridge.configure(progress, participants, tuning["tuning"], "sparrow.0", {
		"laps": 1, "difficulty": "racer", "max_ticks": 36000,
		"countdown_seconds": 0.0, "safety_cap_seconds": 600.0, "tick_rate_hz": 60.0,
	})
	if not bool(configured.get("ok", false)):
		return {"ok": false, "error": "bridge_configure:" + str(configured.get("error", ""))}
	return configured


func _load_tuning() -> Dictionary:
	var by_car := {}
	for id in CAR_IDS:
		var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % id.trim_prefix("car.")))
		if typeof(recipe) != TYPE_DICTIONARY:
			return {"ok": false, "error": "invalid recipe " + id}
		var handling: Dictionary = recipe["handling"]
		var curve: Array = []
		for point in handling["acceleration_curve"]:
			curve.append(ArcadeMotor.SpeedAccelerationPoint.make(float(point["speed_m_s"]), float(point["acceleration_m_s2"])))
		by_car[id] = ArcadeMotor.MotorTuning.make(curve,
			float(handling["braking_acceleration_m_s2"]), float(handling["drag"]["aerodynamic"]),
			float(handling["drag"]["rolling"]), float(handling["yaw_gain"]["grip"]),
			float(handling["max_yaw_rate_rad_s"]), float(handling["lateral_damping"]["grip_per_s"]),
			float(handling["reverse_trigger_speed_m_s"]), float(handling["reverse_hold_time_s"]),
			float(handling["reverse_acceleration_m_s2"]), float(handling["reverse_top_speed_m_s"]),
			float(handling["yaw_gain"]["drift"]), float(handling["lateral_damping"]["drift_per_s"]))
	var tuning := {}
	for slot in range(8):
		var id: String = CAR_IDS[slot % CAR_IDS.size()]
		tuning["%s.%d" % [id.trim_prefix("car."), slot / CAR_IDS.size()]] = by_car[id]
	return {"ok": true, "tuning": tuning}


func _without_collision(scene: Baker.SceneDescription) -> Baker.SceneDescription:
	var nodes: Array[Baker.SceneNode] = []
	for described in scene.nodes:
		nodes.append(Baker.SceneNode.make(described.name, described.parent, described.node_kind,
			described.transform, described.mesh_ref, described.lod, described.instances, {},
			described.surface_ids, described.metadata))
	return Baker.SceneDescription.make(scene.course_id, scene.revision, scene.closed, scene.source,
		nodes, {}, scene.markers, scene.bounds, scene.elements, scene.shapes, scene.strip_bake,
		scene.progress, scene.generator_results, scene.to_dictionary()["policies"])


func _mismatched_scene(scene: Baker.SceneDescription) -> Baker.SceneDescription:
	return Baker.SceneDescription.make(scene.course_id + ".mismatch", scene.revision, scene.closed,
		scene.source, scene.nodes, scene.to_dictionary()["collision"], scene.markers, scene.bounds,
		scene.elements, scene.shapes, scene.strip_bake, scene.progress, scene.generator_results,
		scene.to_dictionary()["policies"])


func _host_proof(host: JoltTrainingHost) -> Dictionary:
	var backend := host._backend
	var proof := {"backend": weakref(backend), "host": weakref(host._host),
		"viewport": weakref(host._viewport), "world": weakref(host._world),
		"course": weakref(host._course), "bodies": {}}
	for id in backend.bodies:
		proof["bodies"][str(id)] = weakref(backend.body_for(str(id)).body)
	return proof


func _released(proof: Dictionary, expected_bodies: int) -> bool:
	for key in ["backend", "host", "viewport", "world", "course"]:
		if proof.get(key) != null and proof[key].get_ref() != null:
			return false
	var bodies: Dictionary = proof.get("bodies", {})
	if bodies.size() != expected_bodies:
		return false
	for id in bodies:
		if bodies[id] == null or bodies[id].get_ref() != null:
			return false
	return true


func _no_host_nodes() -> bool:
	return root.find_children("JoltTrainingHost*", "", true, false).is_empty() \
		and root.find_children("JoltRacer_*", "", true, false).is_empty()


func _finish() -> void:
	print("JOLT_HOST_SUMMARY ", JSON.stringify({"schema": "roadstorm.jolt_training_host.validator.v1",
		"checks": checks, "failed": failures.size(), "pass": failures.is_empty(),
		"failures": failures, "metrics": metrics, "training": false, "parity_claim": false,
		"control": control, "deliberate_violation": not control.is_empty()}))
	quit(0 if failures.is_empty() else 1)
