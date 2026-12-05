extends SceneTree
## Real pinned-Godot/Jolt validation for the opt-in host preparation seam.

const Host := preload("res://src/learning/jolt_training_host.gd")
const EvalLab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const SEED := 73
const ACTION := [0.0, 1.0, -1.0, -1.0]
const PLANAR_TOLERANCE_M := 0.01
const CAR_IDS := ["car.sparrow", "car.comet", "car.slidewinder"]

var checks := 0
var failures: Array[String] = []
var metrics: Dictionary = {}
var control := ""
var preparation_calls := 0
var requested: Dictionary = {}
var foreign_viewport: SubViewport

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--control="):
			control = argument.trim_prefix("--control=")
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("JOLT_PREPARATION_FAIL ", label)

func _run() -> void:
	if control not in ["", "changed-actual-body", "accept-off-line", "pending-actual-body"]:
		check(false, "unknown control: " + control)
		_finish()
		return
	var course := _build_course()
	if not bool(course.get("ok", false)):
		check(false, "build actual baked Riviera course: " + str(course.get("error", "")))
		_finish()
		return
	var scene: Baker.SceneDescription = course["scene"]
	check(scene.course_id == "course.riviera_run", "actual committed Riviera course is used")
	check(scene.digest.length() == 64, "actual baked course digest is present")

	var configured := _configure_bridge(scene.progress)
	if not bool(configured.get("ok", false)):
		check(false, "configure eight-participant bridge: " + str(configured.get("error", "")))
		_finish()
		return
	var bridge: RaceTrainingBridge = configured["bridge"]
	check(scene.progress.to_dictionary() == bridge.progress.to_dictionary(), "bridge and baked scene use matching course data")

	# Legacy callers omit preparation and must retain the old reset/attach path.
	var legacy_expected := _configure_bridge(scene.progress)
	check(bool(legacy_expected.get("ok", false)), "configure independent legacy expectation bridge")
	if not bool(legacy_expected.get("ok", false)):
		_finish()
		return
	var expected_bridge: RaceTrainingBridge = legacy_expected["bridge"]
	var expected_reset := expected_bridge.reset(SEED)
	check(bool(expected_reset.get("ok", false)), "legacy expectation reset succeeds")
	var legacy_host := Host.new()
	var legacy_setup := await legacy_host.setup(self, bridge, scene, SEED)
	check(bool(legacy_setup.get("ok", false)), "legacy setup without preparation succeeds")
	if bool(legacy_setup.get("ok", false)):
		check(bridge.state_digest() == expected_bridge.state_digest(), "legacy setup preserves bridge reset digest")
		check(bridge.observation() == expected_bridge.observation(), "legacy setup preserves reset observation")
		check(bridge.simulation.jolt_backend.bodies.size() == 8, "legacy setup installs eight real Jolt bodies")
		check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics", "pinned project uses Jolt Physics")
		var legacy_backend: RaceJoltBackend = bridge.simulation.jolt_backend
		check(legacy_backend.BACKEND_ID == "roadstorm.race_jolt.v1", "legacy setup uses production Jolt backend")
		check(legacy_backend.get_script().resource_path == "res://src/race/race_jolt_backend.gd", "legacy backend script is unpatched production code")
		requested = _logical_positions(bridge)
		var legacy_actual := _compare_actual(bridge, "legacy generation")
		check(bool(legacy_actual.get("ok", false)), "legacy actual planar anchors match reset logical poses within 0.01 m planar tolerance")
		metrics["legacy_max_planar_error_m"] = legacy_actual.get("max_planar_error_m", NAN)
		var legacy_decision := legacy_host.decide(ACTION)
		check(bool(legacy_decision.get("ok", false)) and int(legacy_decision.get("consumed_ticks", -1)) == 12, "legacy caller can execute one real twelve-tick decision")
	legacy_host.shutdown()
	await process_frame
	check(_no_host_nodes(), "legacy shutdown releases host nodes")

	# Explicit refusal and malformed return fail before backend/body allocation.
	var refusal_bridge := _new_bridge(scene)
	var refusal_host := Host.new()
	var refusal := refusal_host.start_setup(self, refusal_bridge, scene, SEED, Callable(self, "_prepare_refusal"))
	check(str(refusal.get("error", "")) == "preparation_refused", "preparation refusal is propagated")
	check(str(refusal.get("detail", "")) == "scenario refused by caller", "preparation refusal detail is preserved")
	check(refusal_bridge.simulation.jolt_backend == null and _no_host_nodes(), "preparation refusal allocates no backend or host nodes")
	refusal_host.shutdown()

	var invalid_bridge := _new_bridge(scene)
	var invalid_host := Host.new()
	var invalid_return := invalid_host.start_setup(self, invalid_bridge, scene, SEED, Callable(self, "_prepare_invalid_return"))
	check(str(invalid_return.get("error", "")) == "invalid_preparation_return", "invalid preparation return is rejected")
	check(invalid_bridge.simulation.jolt_backend == null and _no_host_nodes(), "invalid preparation return leaves no host resources")
	invalid_host.shutdown()

	# The unresolved off-line physical clamp is explicitly refused, never accepted.
	var offline_bridge := _new_bridge(scene)
	var offline_host := Host.new()
	var offline := await offline_host.setup(self, offline_bridge, scene, SEED, Callable(self, "_prepare_off_line"))
	if control == "accept-off-line":
		check(bool(offline.get("ok", false)), "negative control: off-line preparation was not refused")
	else:
		check(str(offline.get("error", "")) == "preparation_outside_corridor", "off_line_recovery preparation is explicitly refused")
		check(offline_bridge.simulation.jolt_backend == null and _no_host_nodes(), "off-line refusal occurs before backend/body allocation")
	offline_host.shutdown()

	# Reentrant shutdown from caller preparation is cancellation, not success.
	var reentrant_bridge := _new_bridge(scene)
	var reentrant_host := Host.new()
	var reentrant_callback := func(_bridge):
		reentrant_host.shutdown()
		return {"ok": true}
	var reentrant := reentrant_host.start_setup(self, reentrant_bridge, scene, SEED, reentrant_callback)
	check(str(reentrant.get("error", "")) == "interrupted", "reentrant shutdown interrupts preparation")
	check(reentrant_host.status().get("state", "") == "SHUTDOWN" and not reentrant_host.is_ready(), "reentrant cancellation cannot become READY")
	check(reentrant_bridge.simulation.jolt_backend == null and _no_host_nodes(), "reentrant cancellation leaves no host resources")

	# Replacing the simulation during preparation preserves the replacement.
	var changed_bridge := _new_bridge(scene)
	var replacement_bridge := _new_bridge(scene)
	var replacement_simulation: RaceSimulation = replacement_bridge.simulation
	var replacement_state := replacement_bridge.state_digest()
	var changed_host := Host.new()
	var changed_callback := func(bridge):
		bridge.simulation = replacement_simulation
		return {"ok": true}
	var changed := changed_host.start_setup(self, changed_bridge, scene, SEED, changed_callback)
	check(str(changed.get("error", "")) == "ownership_changed", "preparation detects changed simulation ownership")
	check(changed_bridge.simulation == replacement_simulation, "changed-simulation failure preserves caller replacement")
	check(replacement_simulation.initial_state() == replacement_bridge.initial_capture, "changed-simulation failure does not reset replacement")
	check(replacement_bridge.state_digest() == replacement_state and _no_host_nodes(), "changed-simulation failure preserves replacement state and cleans host resources")
	changed_host.shutdown()

	# A foreign backend attached by preparation is foreign property and survives.
	var foreign_host := Host.new()
	var foreign_bridge := _new_bridge(scene)
	var foreign_setup := await foreign_host.setup(self, foreign_bridge, scene, SEED + 1)
	check(bool(foreign_setup.get("ok", false)), "real foreign generation setup for ownership control")
	if not bool(foreign_setup.get("ok", false)):
		foreign_host.shutdown()
		_finish()
		return
	var foreign_backend: RaceJoltBackend = foreign_bridge.simulation.jolt_backend
	foreign_viewport = foreign_backend.body_for(foreign_bridge.training_id).body.get_parent().get_parent().get_parent() as SubViewport
	check(foreign_viewport != null and foreign_viewport.is_inside_tree(), "foreign ownership control has a live private viewport")
	var foreign_state := foreign_bridge.state_digest()
	var foreign_bodies := _body_transforms(foreign_backend)
	var attached_bridge := _new_bridge(scene)
	var attached_host := Host.new()
	var attached_callback := func(bridge):
		bridge.simulation.jolt_backend = foreign_backend
		return {"ok": true}
	var attached := attached_host.start_setup(self, attached_bridge, scene, SEED, attached_callback)
	check(str(attached.get("error", "")) == "preparation_backend_attached", "preparation backend attachment is refused")
	check(attached_bridge.simulation.jolt_backend == foreign_backend, "backend-attachment refusal preserves foreign backend attachment")
	check(foreign_bridge.state_digest() == foreign_state and _body_transforms(foreign_backend) == foreign_bodies, "backend-attachment refusal preserves foreign logical and body state")
	check(_no_host_nodes() and is_instance_valid(foreign_viewport), "backend-attachment refusal cleans only host-owned resources")
	attached_host.shutdown()

	# Ownership can also change after construction while placement is pending.
	var pending_bridge := _new_bridge(scene)
	var pending_host := Host.new()
	var pending_started := pending_host.start_setup(self, pending_bridge, scene, SEED, Callable(self, "_prepare_slower_lead"))
	check(bool(pending_started.get("started", false)), "prepared setup reaches deferred placement")
	if not bool(pending_started.get("started", false)):
		pending_host.shutdown()
		foreign_host.shutdown()
		_finish()
		return
	pending_bridge.simulation.jolt_backend = foreign_backend
	var pending_operation = pending_started["operation"]
	await pending_operation.finished
	var pending_result: Dictionary = pending_operation.result
	check(str(pending_result.get("error", "")) == "ownership_changed", "pending prepared setup detects foreign backend replacement")
	check(pending_bridge.simulation.jolt_backend == foreign_backend, "pending ownership failure preserves foreign backend attachment")
	check(foreign_bridge.state_digest() == foreign_state and _body_transforms(foreign_backend) == foreign_bodies, "pending ownership failure preserves foreign state")
	await process_frame
	check(_no_host_nodes(), "pending ownership failure releases host-owned nodes")
	pending_host.shutdown()

	# Cancellation after construction but before deferred placement completes.
	var cancel_bridge := _new_bridge(scene)
	var cancel_host := Host.new()
	var cancel_started := cancel_host.start_setup(self, cancel_bridge, scene, SEED, Callable(self, "_prepare_slower_lead"))
	check(bool(cancel_started.get("started", false)), "cancellable prepared setup starts")
	var cancel_operation = cancel_started["operation"]
	var cancel_shutdown := cancel_host.shutdown()
	await cancel_operation.finished
	check(bool(cancel_shutdown.get("interrupted", false)), "shutdown reports pending preparation cancellation")
	check(str(cancel_operation.result.get("error", "")) == "interrupted", "cancelled prepared setup resumes interrupted")
	check(cancel_bridge.simulation.jolt_backend == null, "cancellation detaches only the host backend")
	await process_frame
	await physics_frame
	await physics_frame
	check(_no_host_nodes(), "cancellation releases host world/course/eight hulls")
	check(foreign_bridge.state_digest() == foreign_state and _body_transforms(foreign_backend) == foreign_bodies, "cancellation never touches the foreign generation")
	foreign_host.shutdown()
	await process_frame

	# Bounded preparation-integrity controls. Each mutation is applied by trusted
	# caller code after reset and must be rejected before host allocation. The
	# checks deliberately allow the intended traffic-arrangement changes to
	# distance, progress, gates and velocity; they only assert unchanged episode
	# identity/phase and finite, self-consistent car state.
	var integrity_cases := [
		{"name": "episode-id", "prepare": Callable(self, "_prepare_changed_episode_id"), "error": "preparation_changed_episode_identity"},
		{"name": "reset-generation", "prepare": Callable(self, "_prepare_changed_reset_generation"), "error": "preparation_changed_episode_identity"},
		{"name": "phase", "prepare": Callable(self, "_prepare_changed_phase"), "error": "preparation_changed_phase"},
		{"name": "nonfinite-distance", "prepare": Callable(self, "_prepare_nonfinite_distance"), "error": "invalid_preparation_car_state"},
		{"name": "nonfinite-position", "prepare": Callable(self, "_prepare_nonfinite_position"), "error": "invalid_preparation_car_state"},
		{"name": "nonfinite-velocity", "prepare": Callable(self, "_prepare_nonfinite_velocity"), "error": "invalid_preparation_car_state"},
		{"name": "nonfinite-heading", "prepare": Callable(self, "_prepare_nonfinite_heading"), "error": "invalid_preparation_car_state"},
		{"name": "contradictory-position", "prepare": Callable(self, "_prepare_contradictory_position"), "error": "preparation_inconsistent_car_position"},
	]
	for integrity_case in integrity_cases:
		var integrity_bridge := _new_bridge(scene)
		var integrity_host := Host.new()
		var integrity_prepare: Callable = integrity_case["prepare"]
		var integrity := integrity_host.start_setup(self, integrity_bridge, scene, SEED, integrity_prepare)
		check(str(integrity.get("error", "")) == str(integrity_case["error"]), "preparation rejects changed " + str(integrity_case["name"]))
		check(integrity_bridge.simulation.jolt_backend == null and _no_host_nodes(), "preparation " + str(integrity_case["name"]) + " refusal allocates no host resources")
		integrity_host.shutdown()

	# Positive prepared generation: eight actual bodies. The enforced predicate is
	# the planar world anchor against the requested logical route coordinates at
	# the required 0.01 m planar tolerance. Projection station/lateral values are
	# diagnostics only: RouteProjection uses cached chords, so the committed
	# Riviera case has a 0.0217927 m station-420 lateral discrepancy and a maximum
	# 0.0434505 m lateral discrepancy. The backend writes projected station/lateral
	# back after a step; no route-coordinate parity or training claim is made.
	var prepared_bridge := _new_bridge(scene)
	var prepared_host := Host.new()
	preparation_calls = 0
	var prepared_setup: Dictionary
	if control == "pending-actual-body":
		var started := prepared_host.start_setup(self, prepared_bridge, scene, SEED, Callable(self, "_prepare_slower_lead"))
		check(bool(started.get("started", false)), "pending physical-mismatch control starts")
		if not bool(started.get("started", false)):
			prepared_setup = started
		else:
			var pending_backend: RaceJoltBackend = prepared_bridge.simulation.jolt_backend
			var pending_body := pending_backend.body_for(prepared_bridge.training_id).body
			var mutate := func():
				pending_body.global_position.x += 0.25
				metrics["pending_mutation_offset_m"] = 0.25
			physics_frame.connect(mutate, CONNECT_ONE_SHOT)
			var pending: Host.PendingOperation = started["operation"]
			await pending.finished
			prepared_setup = pending.result
	else:
		prepared_setup = await prepared_host.setup(self, prepared_bridge, scene, SEED, Callable(self, "_prepare_slower_lead"))
	if control == "pending-actual-body":
		check(str(prepared_setup.get("error", "")) == "preparation_planar_mismatch", "host rejects actual pending body displacement")
		check(prepared_bridge.simulation.jolt_backend == null, "pending physical-mismatch refusal detaches host backend")
		await process_frame
		check(_no_host_nodes(), "pending physical-mismatch refusal releases host nodes")
		prepared_host.shutdown()
		metrics.merge({"control": control, "training": false, "transport_integration": false,
			"parity_claim": false, "full_parity_claim": false, "planar_only": true,
			"body_count": 8, "planar_tolerance_m": PLANAR_TOLERANCE_M})
		_finish()
		return
	check(bool(prepared_setup.get("ok", false)), "prepared setup succeeds: " + str(prepared_setup.get("detail", prepared_setup.get("error", ""))))
	if not bool(prepared_setup.get("ok", false)):
		prepared_host.shutdown()
		_finish()
		return
	check(preparation_calls == 1, "preparation runs once after reset and before construction")
	check(requested.size() == 8, "preparation records all eight logical requests")
	var recorded_traffic: Dictionary = prepared_bridge._traffic_history.back()["snapshot"]
	var current_traffic: Dictionary = prepared_bridge._snapshot_now()
	var history_matches := recorded_traffic.size() == current_traffic.size()
	for traffic_id in current_traffic:
		if not recorded_traffic.has(traffic_id) \
				or recorded_traffic[traffic_id]["distance"] != current_traffic[traffic_id]["distance"] \
				or recorded_traffic[traffic_id]["lateral"] != current_traffic[traffic_id]["lateral"] \
				or recorded_traffic[traffic_id]["speed"] != current_traffic[traffic_id]["speed"]:
			history_matches = false
	check(history_matches, "prepared zero-tick traffic history reflects arranged cars")
	check(prepared_bridge._last_observation == prepared_bridge.observation(), "prepared cached observation reflects arranged cars")
	var moving := 0
	for id in requested:
		if float(requested[id]["speed_m_s"]) > 0.0:
			moving += 1
	check(moving >= 2, "multiple prepared participants have nonzero velocities")
	var prepared_backend: RaceJoltBackend = prepared_bridge.simulation.jolt_backend
	check(prepared_backend.bodies.size() == 8, "prepared setup installs eight real Jolt hulls")
	check(prepared_backend.owner_simulation() == prepared_bridge.simulation, "prepared backend belongs to captured simulation")
	check(prepared_host.snapshot().get("course_summary", {}).get("collision_body_count", 0) > 0, "prepared setup uses actual baked collision course")
	var actual: Dictionary
	if control == "changed-actual-body":
		var ego_item := prepared_backend.body_for(prepared_bridge.training_id)
		var original_transform := ego_item.body.global_transform
		ego_item.body.global_position.x += 0.25
		actual = _compare_actual(prepared_bridge, "prepared generation")
		ego_item.body.global_transform = original_transform
	else:
		actual = _compare_actual(prepared_bridge, "prepared generation")
	check(bool(actual.get("ok", false)), "all eight actual planar anchors match requested logical poses within 0.01 m planar tolerance")
	metrics["prepared_max_planar_error_m"] = actual.get("max_planar_error_m", NAN)
	metrics["prepared_max_station_error_m"] = actual.get("max_station_error_m", NAN)
	metrics["prepared_max_lateral_error_m"] = actual.get("max_lateral_error_m", NAN)
	metrics["prepared_nonzero_velocity_count"] = moving

	# No kinematic fallback: removing the backend revokes readiness and cannot
	# advance the logical simulation through decide().
	var before_detach_ticks := prepared_bridge.simulation._logical_ticks()
	var detached_backend := prepared_bridge.simulation.jolt_backend
	prepared_bridge.simulation.jolt_backend = null
	var detached_decision := prepared_host.decide(ACTION)
	check(str(detached_decision.get("error", "")) == "not_ready", "missing backend refuses decision without kinematic fallback")
	check(prepared_bridge.simulation._logical_ticks() == before_detach_ticks, "backend refusal advances no logical ticks")
	prepared_bridge.simulation.jolt_backend = detached_backend

	# Reset restores and repeats the same prepared logical and physical state.
	var initial_one := prepared_host.snapshot()
	var requested_one := requested.duplicate(true)
	var decision_one := prepared_host.decide(ACTION)
	var after_one := prepared_host.snapshot()
	check(bool(decision_one.get("ok", false)) and int(decision_one.get("consumed_ticks", -1)) == 12, "prepared generation executes real twelve-tick decision")
	var reset_result := await prepared_host.reset(SEED)
	check(bool(reset_result.get("ok", false)), "same-seed prepared reset succeeds")
	check(preparation_calls == 2, "same-seed reset re-runs deterministic preparation")
	prepared_backend = prepared_bridge.simulation.jolt_backend
	var initial_two := prepared_host.snapshot()
	check(initial_two.get("state_digest", "") == initial_one.get("state_digest", ""), "same-seed reset restores prepared logical digest")
	check(initial_two.get("bodies", {}) == initial_one.get("bodies", {}), "same-seed reset restores all eight actual prepared body transforms")
	check(requested == requested_one, "same-seed reset repeats all eight logical requests")
	var decision_two := prepared_host.decide(ACTION)
	var after_two := prepared_host.snapshot()
	check(decision_two == decision_one, "same-seed prepared decision exactly replays response/observation/reward")
	check(after_two.get("state_digest", "") == after_one.get("state_digest", ""), "same-seed prepared decision restores logical digest")
	check(after_two.get("bodies", {}) == after_one.get("bodies", {}), "same-seed prepared decision restores all eight body transforms")
	check(int(after_two.get("logical_ticks", -1)) == 12 and int(after_two.get("race_ticks", -1)) == 12, "prepared decision advances both clocks by twelve")
	check(prepared_backend.last_result != null and int(prepared_backend.last_result.tick_index) == 11, "prepared decision uses production Jolt result for final tick")
	check(prepared_bridge.simulation.diagnostic.is_empty(), "prepared decision leaves simulation diagnostic empty")
	metrics["initial_state_digest"] = initial_one.get("state_digest", "")
	metrics["after_decision_state_digest"] = after_one.get("state_digest", "")
	prepared_host.shutdown()
	await process_frame
	check(_no_host_nodes(), "prepared shutdown releases all host nodes")

	metrics.merge({"control": control, "training": false, "transport_integration": false,
		"parity_claim": false, "full_parity_claim": false, "planar_only": true,
		"preparation_calls": preparation_calls, "body_count": 8,
		"planar_tolerance_m": PLANAR_TOLERANCE_M, "off_line_recovery_supported": false,
		"projection_writeback_documented": true})
	_finish()

func _prepare_slower_lead(bridge: RaceTrainingBridge) -> Dictionary:
	preparation_calls += 1
	check(bridge.simulation.jolt_backend == null, "preparation observes no attached backend")
	check(_no_host_nodes(), "preparation observes no newly constructed host nodes")
	# A valid caller may arrange cars without refreshing private bridge caches.
	# Restore the original sample after the existing helper arranges the cars,
	# which deliberately models that caller without duplicating its geometry.
	var old_sample: Dictionary = bridge._traffic_history.back()["snapshot"].duplicate(true)
	EvalLab._arrange_traffic(bridge, SEED, "slower_lead")
	bridge._traffic_history.back()["snapshot"] = old_sample
	requested = _logical_positions(bridge)
	return {"ok": true}

func _prepare_refusal(_bridge: RaceTrainingBridge) -> Dictionary:
	return {"ok": false, "detail": "scenario refused by caller"}

func _prepare_invalid_return(_bridge: RaceTrainingBridge) -> Variant:
	return {"accepted": true}

func _prepare_off_line(bridge: RaceTrainingBridge) -> Dictionary:
	EvalLab._arrange_traffic(bridge, SEED, "off_line_recovery")
	bridge._last_observation = bridge.observation()
	return {"ok": true}

func _prepare_changed_episode_id(bridge: RaceTrainingBridge) -> Dictionary:
	bridge._episode_id = str(bridge._episode_id) + ":changed"
	return {"ok": true}

func _prepare_changed_reset_generation(bridge: RaceTrainingBridge) -> Dictionary:
	bridge._reset_generation = int(bridge._reset_generation) + 1
	return {"ok": true}

func _prepare_changed_phase(bridge: RaceTrainingBridge) -> Dictionary:
	bridge.simulation.state._phase = RaceState.Phase.RUNNING
	return {"ok": true}

func _prepare_nonfinite_distance(bridge: RaceTrainingBridge) -> Dictionary:
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	runtime.distance_m = NAN
	return {"ok": true}

func _prepare_nonfinite_position(bridge: RaceTrainingBridge) -> Dictionary:
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	runtime.car.position_m = Vector2(NAN, 0.0)
	return {"ok": true}

func _prepare_nonfinite_velocity(bridge: RaceTrainingBridge) -> Dictionary:
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	runtime.car.velocity_m_s = Vector2(0.0, INF)
	return {"ok": true}

func _prepare_nonfinite_heading(bridge: RaceTrainingBridge) -> Dictionary:
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	runtime.car.heading_rad = NAN
	return {"ok": true}

func _prepare_contradictory_position(bridge: RaceTrainingBridge) -> Dictionary:
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	runtime.car.position_m = Vector2(runtime.lateral_m + 1.0, runtime.station_m)
	return {"ok": true}

func _new_bridge(scene: Baker.SceneDescription) -> RaceTrainingBridge:
	var configured := _configure_bridge(scene.progress)
	if not bool(configured.get("ok", false)):
		return null
	return configured["bridge"]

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
	return RaceTrainingBridge.configure(progress, participants, tuning["tuning"], "sparrow.0", {
		"laps": 1, "difficulty": "racer", "max_ticks": 36000,
		"countdown_seconds": 0.0, "safety_cap_seconds": 600.0, "tick_rate_hz": 60.0})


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


func _logical_positions(bridge: RaceTrainingBridge) -> Dictionary:
	var result := {}
	for raw_id in bridge.simulation.cars:
		var id := str(raw_id)
		var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[id]
		result[id] = {"station_m": runtime.station_m, "lateral_m": runtime.lateral_m,
			"speed_m_s": runtime.car.velocity_m_s.y}
	return result

func _compare_actual(bridge: RaceTrainingBridge, label: String) -> Dictionary:
	var backend: RaceJoltBackend = bridge.simulation.jolt_backend
	var max_station := 0.0
	var max_lateral := 0.0
	var max_planar := 0.0
	var ok := requested.size() == 8 and backend.bodies.size() == 8
	var details := {}
	for id in requested:
		if not backend.bodies.has(id):
			ok = false
			continue
		var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[id]
		var item := backend.body_for(id)
		var projection := backend.route.project(float(runtime.station_m), item.body.global_transform.origin)
		if not projection.get_ok():
			ok = false
			continue
		var station_error := absf(float(projection.station_s) - float(requested[id]["station_m"]))
		var lateral_error := absf(float(projection.lateral_m) - float(requested[id]["lateral_m"]))
		max_station = maxf(max_station, station_error)
		max_lateral = maxf(max_lateral, lateral_error)
		var station := float(requested[id]["station_m"])
		var lateral := bridge.simulation._road_lateral(station, float(requested[id]["lateral_m"]))
		var expected := backend._route_transform(station, lateral, backend._route_heading(station))
		var planar_error := Vector2(item.body.global_position.x - expected.origin.x, item.body.global_position.z - expected.origin.z).length()
		max_planar = maxf(max_planar, planar_error)
		details[id] = {"expected_origin": [expected.origin.x, expected.origin.y, expected.origin.z],
			"planar_error_m": planar_error,"requested_station_m": requested[id]["station_m"],
			"requested_lateral_m": requested[id]["lateral_m"],
			"runtime_station_m": runtime.station_m, "runtime_lateral_m": runtime.lateral_m,
			"actual_station_m": projection.station_s, "actual_lateral_m": projection.lateral_m,
			"station_error_m": station_error, "lateral_error_m": lateral_error,
			"actual_origin": [item.body.global_position.x, item.body.global_position.y, item.body.global_position.z]}
		if planar_error > PLANAR_TOLERANCE_M:
			ok = false
	metrics[label + "_bodies"] = details
	if not ok:
		printerr("JOLT_PREPARATION_METRIC ", label, " planar=", max_planar, " station=", max_station, " lateral=", max_lateral)
	return {"ok": ok, "max_planar_error_m": max_planar, "max_station_error_m": max_station, "max_lateral_error_m": max_lateral}

func _body_transforms(backend: RaceJoltBackend) -> Dictionary:
	var result := {}
	for id in backend.bodies:
		result[str(id)] = backend.body_for(str(id)).body.global_transform
	return result

func _no_host_nodes() -> bool:
	# The foreign generation is intentionally live through ownership/cancel
	# controls. A global empty-tree assertion measures the wrong condition.
	for node in root.find_children("JoltTrainingHost*", "", true, false) + root.find_children("JoltRacer_*", "", true, false):
		if is_instance_valid(foreign_viewport) and (node == foreign_viewport or foreign_viewport.is_ancestor_of(node)):
			continue
		return false
	return true

func _finish() -> void:
	print("JOLT_PREPARATION_SUMMARY ", JSON.stringify({"schema": "roadstorm.jolt_host_preparation.validator.v1",
		"checks": checks, "failed": failures.size(), "pass": failures.is_empty(), "failures": failures,
		"metrics": metrics, "training": false, "transport_integration": false, "parity_claim": false,
		"full_parity_claim": false, "planar_only": true,
		"control": control, "deliberate_violation": not control.is_empty()}))
	quit(0 if failures.is_empty() else 1)
