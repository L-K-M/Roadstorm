extends SceneTree
## Real RaceWorld scene, actual CourseSceneInstance collision and explicit Jolt.
const RACE_PATH := "res://scenes/race.tscn"
const WorldScript := preload("res://src/presentation/race_world.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const Replay := preload("res://src/race/race_replay.gd")
const MotionTick := preload("res://src/race/race_motion_tick.gd")
const WorldPhysics := preload("res://src/race/race_world_physics.gd")
const MotorBody := preload("res://src/simulation/motor_body_adapter.gd")
const Motor := preload("res://src/simulation/arcade_motor.gd")
const Command := preload("res://src/simulation/driver_command.gd")
const SEQUENTIAL_TICKS := 1500
const P99_BUDGET_MS := 4.0

var checks := 0
var failures: Array[String] = []
var metrics: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func human_forward(sim, id: String) -> Vector3:
	return -sim.jolt_backend.body_for(id).body.global_basis.z

func world_heading(sim, id: String) -> float:
	var forward := human_forward(sim, id)
	return atan2(forward.x, -forward.z)

func sim_setup_ok(world: WorldScript) -> bool:
	return world.simulation.jolt_backend == null or world.simulation.jolt_backend.setup_error.is_empty()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("J24_RUNTIME_FAIL ", label)

func _shutdown_world(world: WorldScript) -> void:
	if world == null:
		return
	if world.simulation != null and world.simulation.jolt_backend != null:
		world.simulation.jolt_backend.shutdown()
		world.simulation.jolt_backend = null
	world.simulation = null
	if is_instance_valid(world.camera_rig):
		world.camera_rig.clear_target()
	world.queue_free()

func _instantiate() -> WorldScript:
	var world := load(RACE_PATH).instantiate() as WorldScript
	world.backend_mode = WorldScript.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	return world

func _overlap_target(world: WorldScript) -> Vector3:
	for node in world._course.find_children("*", "StaticBody3D", true, false):
		for owner in node.get_shape_owners():
			var shape = node.shape_owner_get_shape(owner, 0)
			var owner_transform = node.global_transform * node.shape_owner_get_transform(owner)
			if shape is BoxShape3D:
				return owner_transform.origin
			if shape is ConcavePolygonShape3D:
				var faces: PackedVector3Array = shape.get_faces()
				if faces.size() >= 3:
					var bounds := AABB(faces[0], Vector3.ZERO)
					for point in faces:
						bounds = bounds.expand(point)
					return (owner_transform * Transform3D(Basis(), bounds.get_center())).origin
		for child in node.find_children("*", "CollisionShape3D", true, false):
			if child.shape is BoxShape3D:
				return child.global_position
	return Vector3.INF

func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if str(argument).begins_with("--fail-case"):
			_check(false, "deliberate failure control")
			_finish()
			return
	var world := _instantiate()
	await process_frame
	await physics_frame
	await physics_frame
	var setup_ok := world._initialized and sim_setup_ok(world)
	_check(setup_ok, "real playable scene initialized: " + world.setup_error)
	if not setup_ok:
		print("SETUP_STATE ", world.setup_error, " ", world.simulation.jolt_backend.setup_error if world.simulation.jolt_backend != null else "none")
		_shutdown_world(world)
		_finish()
		return
	var sim = world.simulation
	var yaw_witnesses: Array[Dictionary] = []
	sim.jolt_backend._yaw_retry_observer = func(witness: Dictionary) -> void:
		if witness["id"] == "comet.ai1":
			yaw_witnesses.append(witness)
	_check(sim._telemetry_limit == Simulation.PRACTICE_TELEMETRY_LIMIT, "RaceWorld opts into live telemetry bound")
	_check(sim.jolt_backend != null, "explicit Jolt backend attached")
	_check(Replay.capture(sim, {}).get("code") == Replay.Refusal.BAD_SCHEMA, "kinematic replay capture refuses attached Jolt")
	_check(not sim.attach_jolt_backend(world.get_world_3d()).get("ok", false), "duplicate Jolt attachment refuses")
	_check(sim.jolt_backend.bodies.size() == 8, "eight authoritative Jolt hulls")
	for station in [50.0, 260.0, 511.0, 777.0, 950.0]:
		var center: Vector3 = sim.jolt_backend._route_transform(station, 0.0, 0.0).origin
		var placed: Vector3 = sim.jolt_backend._route_transform(station, 1.5, 0.0).origin
		var right: Vector3 = sim.jolt_backend._frame_at_station(station)["right"]
		_check(absf((placed - center).dot(right) - 1.5) < 0.001, "grid lateral at station %.0f follows route right" % station)
	_check(world.ownership_report()["physics_objects"] >= 8, "course collision retained")
	var statics := 0
	for node in world._course.find_children("*", "StaticBody3D", true, false):
		if node.collision_layer == 1:
			statics += 1
	_check(statics > 0, "actual CourseSceneInstance static colliders on layer 1")
	# Countdown consumes only the common state clock.
	for _i in range(181):
		world.advance_fixed_tick()
	_check(sim.state.phase == sim.RaceState.Phase.RUNNING, "common countdown reached running")
	_check(world.last_step_error.is_empty(), "countdown has no step error")

	var grounded_ticks := 0
	var airborne_ticks := 0
	var wall_seen := false
	var correction_seen := false
	var start: float = sim.cars[world.HUMAN_ID].distance_m
	var zero_steer_distance := start
	var durations: Array[float] = []
	var completed_ticks := 0
	var stopped_reason := ""
	var max_tick_forward_gain := 0.0
	var recovery_ticks := 0
	var max_recovery_gain := 0.0
	var invalid_target := _overlap_target(world)
	var invalid_injected := false
	var invalid_recovered := false
	var invalid_before_distance := 0.0
	var invalid_tick := -1
	var early_comet_recovery := false
	for tick in range(SEQUENTIAL_TICKS):
		if sim.state.is_finished:
			stopped_reason = "race finished before scripted tick cap"
			break
		if tick == 500:
			_check(not early_comet_recovery, "comet wall contact avoids invalid-world recovery in the first 500 ticks")
			_check(not yaw_witnesses.is_empty(), "comet wall contact exercised the yaw retry")
			var comet = sim.jolt_backend.body_for("comet.ai1")
			_check(comet != null and comet.projection_valid and comet.recovery_hold_ticks == 0,
				"comet remains on a validated route pose without a recovery hold")
		if tick == 750:
			invalid_target = _overlap_target(world)
			_check(is_finite(invalid_target.x), "deterministic static overlap target available")
			if is_finite(invalid_target.x):
				var item = sim.jolt_backend.body_for(world.HUMAN_ID)
				var displaced = item.body.global_transform
				displaced.origin = invalid_target
				item.body.global_transform = displaced
				invalid_injected = true
				invalid_before_distance = sim.cars[world.HUMAN_ID].distance_m
				invalid_tick = sim.state.race_ticks
		var steer := 0.0
		var throttle := 1.0
		if tick >= 240 and tick < 360:
			steer = 1.0
		elif tick >= 720 and tick < 960:
			steer = 1.0
		elif tick >= 960 and tick < 1020:
			steer = -1.0
			throttle = 0.7
		elif tick >= 1020:
			throttle = 0.8
		var before_distance: float = sim.cars[world.HUMAN_ID].distance_m
		var before_recoveries: int = sim.cars[world.HUMAN_ID].recovery_count
		var before_ticks = sim.state.race_ticks
		var witnesses_before := yaw_witnesses.size()
		var comet_recoveries_before: int = sim.cars["comet.ai1"].recovery_count
		var started_us := Time.get_ticks_usec()
		world.advance_fixed_tick(DriverCommand.create(steer, throttle))
		durations.append(float(Time.get_ticks_usec() - started_us) / 1000.0)
		if not world.last_step_error.is_empty():
			stopped_reason = "tick %d: %s" % [tick, world.last_step_error]
			printerr("STEP_ERROR ", tick, " ", world.last_step_error)
			break
		if sim.state.race_ticks != before_ticks + 1:
			stopped_reason = "tick %d did not advance the common race clock" % tick
			break
		completed_ticks += 1
		if tick == 1408 and OS.get_environment("ROADSTORM_STATIC_CLIP_REGRESSION") == "1":
			_check(not sim.jolt_backend.last_invalid_world_recoveries.has("slidewinder.ai1"),
				"witnessed clear-start wall contact avoids automatic recovery")
			var racer = sim.jolt_backend.last_result.car_for("slidewinder.ai1")
			var matched_shape_witness := false
			if racer != null:
				for witness in racer.wall_witnesses:
					if witness.collider_id >= 0 and witness.shape_index >= 0:
						matched_shape_witness = true
			_check(matched_shape_witness, "clipped contact retains its collider and shape witness")
			var body = sim.jolt_backend.body_for("slidewinder.ai1")
			var clearance := WorldPhysics.Session.new(body.body, body.shape, sim.jolt_backend.motion.world_config)
			_check(clearance.plan(body.body.global_transform).status == WorldPhysics.Status.PLANNED,
				"clipped committed body remains static-clear")
		if tick == 750 and invalid_injected:
			_check(sim.jolt_backend.last_invalid_world_recoveries.has(world.HUMAN_ID),
				"injected human overlap is recovered on the same tick")
		for index in range(witnesses_before, yaw_witnesses.size() if tick < 500 else witnesses_before):
			var witness: Dictionary = yaw_witnesses[index]
			var original = witness["command"]
			var neutral = Command.create(0.0, original.throttle, original.brake, original.handbrake,
				original.reset_requested, original.reset_held)
			var expected = Motor.propose(witness["state"], neutral, sim.tuning_by_id["comet.ai1"],
				witness["duration_s"], witness["blend"], witness["stability"])
			_check(expected != null, "yaw retry has an independently reproducible neutral motor proposal")
			if expected != null:
				var frame: Dictionary = witness["frame"]
				var expected_velocity: Vector3 = frame["right"] * expected.state.velocity_m_s.x + frame["forward"] * expected.state.velocity_m_s.y
				var expected_displacement: Vector3 = frame["right"] * expected.displacement_m.x + frame["forward"] * expected.displacement_m.y
				var proposed: Transform3D = witness["proposed_transform"]
				var initial: Transform3D = witness["start_transform"]
				var actual_displacement := proposed.origin - initial.origin
				_check((witness["velocity_world"] as Vector3).distance_to(expected_velocity) < 0.00001,
					"yaw retry uses velocity from the neutral motor")
				_check(Vector2(actual_displacement.x, actual_displacement.z).distance_to(Vector2(expected_displacement.x, expected_displacement.z)) < 0.00001,
					"yaw retry uses travel from the neutral motor")
				var comet = sim.jolt_backend.body_for("comet.ai1")
				_check(sim.jolt_backend.last_result.ok and comet.last_result != null,
					"yaw retry commits in the same successful race tick")
				if comet.last_result != null:
					var committed: Transform3D = comet.last_result.final_transform
					_check(committed.basis.is_equal_approx(initial.basis), "yaw retry commits the original heading")
					_check(comet.body.global_transform.is_equal_approx(committed) and comet.last_safe_transform.is_equal_approx(committed),
						"yaw retry body and saved safe pose match its committed result")
					_check(not sim.jolt_backend.last_invalid_world_recoveries.has("comet.ai1")
						and sim.cars["comet.ai1"].recovery_count == comet_recoveries_before,
						"yaw retry commits without an invalid-world or rules recovery")
					var clearance_session := WorldPhysics.Session.new(comet.body, comet.shape, sim.jolt_backend.motion.world_config)
					var clearance = clearance_session.plan(committed)
					_check(clearance.status == WorldPhysics.Status.PLANNED, "yaw retry commits a static-clear hull")
		if tick < 500 and sim.jolt_backend.last_invalid_world_recoveries.has("comet.ai1"):
			early_comet_recovery = true
		var after_distance: float = sim.cars[world.HUMAN_ID].distance_m
		max_tick_forward_gain = maxf(max_tick_forward_gain, after_distance - before_distance)
		if tick == 719:
			zero_steer_distance = after_distance
		if sim.cars[world.HUMAN_ID].recovery_count > before_recoveries:
			recovery_ticks += 1
			max_recovery_gain = maxf(max_recovery_gain, after_distance - before_distance)
		if invalid_injected and not invalid_recovered and sim.jolt_backend.last_invalid_world_recoveries.has(world.HUMAN_ID):
			invalid_recovered = true
			_check(after_distance <= invalid_before_distance + 0.01, "invalid-world recovery earns no forward gain")
		grounded_ticks += 1 if sim.cars[world.HUMAN_ID].car.grounded else 0
		airborne_ticks += 0 if sim.cars[world.HUMAN_ID].car.grounded else 1
		for car in sim.jolt_backend.last_result.cars:
			wall_seen = wall_seen or not car.wall_witnesses.is_empty()
			correction_seen = correction_seen or car.accepted_correction_m.length() > 0.0
		if OS.get_environment("J24_TRACE") == "1" and (tick % 60 == 0 or not sim.jolt_backend.last_invalid_world_recoveries.is_empty()):
			print("TRACE ", tick, " d=", sim.cars[world.HUMAN_ID].distance_m, " lat=", sim.cars[world.HUMAN_ID].lateral_m, " grounded=", sim.cars[world.HUMAN_ID].car.grounded, " rec=", sim.cars[world.HUMAN_ID].recovery_count, " invalid=", sim.jolt_backend.last_invalid_world_recoveries, " total_invalid=", sim.jolt_backend.invalid_world_recoveries)
	_check(completed_ticks == SEQUENTIAL_TICKS and stopped_reason.is_empty(), "1500 sequential eight-car ticks without silent stop: " + stopped_reason)
	var rival_min_distance := INF
	for rival: String in sim.cars:
		if rival != world.HUMAN_ID:
			rival_min_distance = minf(rival_min_distance, sim.cars[rival].distance_m)
	_check(rival_min_distance > 450.0, "every rival clears the previously blocked road footprint near 399 m")
	metrics["minimum_rival_distance_m"] = rival_min_distance
	_check(zero_steer_distance > start + 50.0, "zero-steer car advances on real static road")
	_check(grounded_ticks > 1000, "five-point ground support exercised")
	_check(sim.state.participant(world.HUMAN_ID).next_gate_index >= 3, "ordered gates progressed on accepted travel")
	_check(max_tick_forward_gain <= 4.0 + 0.001, "no tick exceeds the unchanged 4 m motion envelope")
	_check(correction_seen, "real Jolt correction witness")
	_check(recovery_ticks > 0, "scripted zero-steer off-road recovery exercised")
	_check(max_recovery_gain <= 0.01, "rules recovery earns no forward gain")
	_check(invalid_injected and invalid_recovered, "one-car static overlap uses bounded safe-anchor recovery")
	_check(not invalid_injected or sim.state.race_ticks >= invalid_tick + 100, "scene keeps advancing after invalid-world recovery")
	var active := 0
	for id in sim.state.ranking():
		if sim.state.participant(id).status == sim.RaceState.ParticipantStatus.ACTIVE:
			active += 1
	_check(active == 8, "eight racers remain active through the scripted case")
	_check(sim.telemetry.all(func(record: Dictionary) -> bool: return record.get("backend", "") == sim.jolt_backend.BACKEND_ID), "telemetry identifies new backend")
	_check(sim.telemetry.size() == Simulation.PRACTICE_TELEMETRY_LIMIT, "1500-tick Jolt live trace remains bounded")
	_check(int(sim.telemetry.front()["tick"]) == sim.state.race_ticks - Simulation.PRACTICE_TELEMETRY_LIMIT + 1
		and int(sim.telemetry.back()["tick"]) == sim.state.race_ticks, "Jolt bound retains newest committed tick witness")
	metrics["telemetry_records"] = sim.telemetry.size()
	metrics["telemetry_first_tick"] = int(sim.telemetry.front()["tick"])
	metrics["telemetry_last_tick"] = int(sim.telemetry.back()["tick"])
	durations.sort()
	var p99 := durations[int(ceil(durations.size() * 0.99)) - 1] if not durations.is_empty() else INF
	metrics["sequential_ticks"] = completed_ticks
	metrics["eight_car_tick_p99_ms"] = p99
	metrics["eight_car_tick_budget_ms"] = P99_BUDGET_MS
	metrics["eight_car_tick_budget_pass"] = p99 <= P99_BUDGET_MS
	metrics["human_distance_m"] = sim.cars[world.HUMAN_ID].distance_m
	metrics["recoveries"] = sim.cars[world.HUMAN_ID].recovery_count
	metrics["recovery_ticks"] = recovery_ticks
	metrics["max_recovery_gain_m"] = max_recovery_gain
	metrics["max_tick_forward_gain_m"] = max_tick_forward_gain
	metrics["grounded_ticks"] = grounded_ticks
	metrics["airborne_ticks"] = airborne_ticks
	metrics["wall_seen"] = wall_seen
	metrics["correction_seen"] = correction_seen
	metrics["invalid_world_recoveries"] = sim.jolt_backend.invalid_world_recoveries
	metrics["physics_objects"] = world.ownership_report()["physics_objects"]
	_check_elevated_anchors(world)
	_shutdown_world(world)
	sim = null
	await process_frame
	await process_frame
	await _control_case()
	await _wall_case()
	await _rematch_case()
	_finish()

func _check_elevated_anchors(world: WorldScript) -> void:
	var backend := world.simulation.jolt_backend
	var item := backend.body_for(world.HUMAN_ID)
	for lateral in [-3.0, 0.0, 3.0]:
		var label := "Riviera elevated 2120 m anchor at lateral %.1f m" % lateral
		var error := backend.place_on_route(world.HUMAN_ID, 2120.0, lateral)
		_check(error.is_empty(), label + ": " + error)
		var position: Vector3 = item.body.global_position
		var expected: Vector3 = backend._route_transform(2120.0, lateral, 0.0).origin
		_check(position.y > 34.0 and position.y < 38.0, label + " uses the high road surface")
		# A prior elevated anchor is still a fallback if it occupies another lane.
		_check(Vector2(position.x, position.z).distance_to(Vector2(expected.x, expected.z)) < 0.01,
			label + " lands on the requested lateral anchor")


func _control_case() -> void:
	var world := _instantiate()
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or not sim_setup_ok(world):
		_check(false, "control case scene initialized")
		_shutdown_world(world)
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var item = sim.jolt_backend.body_for(world.HUMAN_ID)
	var lifted = item.body.global_transform
	lifted.origin.y += 1.2
	item.body.global_transform = lifted
	var air_start_y = item.body.global_position.y
	var air_ticks := 0
	var control_valid := true
	for _i in range(20):
		world.advance_fixed_tick(DriverCommand.create(0.5, 0.5))
		if not world.last_step_error.is_empty():
			control_valid = false
			break
		air_ticks += 0 if sim.cars[world.HUMAN_ID].car.grounded else 1
		var command: Dictionary = sim.telemetry.back()["cars"][world.HUMAN_ID]["command"]
		control_valid = control_valid and is_finite(float(command["steer"])) and is_finite(float(command["throttle"]))
		control_valid = control_valid and is_finite(sim.cars[world.HUMAN_ID].car.heading_rad)
		if OS.get_environment("J24_TRACE") == "1":
			print("AIR ", _i, " y=", item.body.global_position.y, " d=", sim.cars[world.HUMAN_ID].distance_m, " lat=", sim.cars[world.HUMAN_ID].lateral_m, " rec=", sim.cars[world.HUMAN_ID].recovery_count, " invalid=", sim.jolt_backend.last_invalid_world_recoveries)
	_check(control_valid, "human command and heading remain valid during intentional air")
	_check(air_ticks > 0, "intentional airborne ticks observed")
	_check(item.body.global_position.y < air_start_y, "airborne hull integrates bounded gravity")
	var before := world_heading(sim, world.HUMAN_ID)
	var max_heading_delta := 0.0
	for _i in range(120):
		world.advance_fixed_tick(DriverCommand.create(1.0, 1.0))
		if not world.last_step_error.is_empty():
			break
		max_heading_delta = maxf(max_heading_delta, absf(wrapf(world_heading(sim, world.HUMAN_ID) - before, -PI, PI)))
		if OS.get_environment("J24_TRACE") == "1" and _i % 20 == 0:
			print("STEER ", _i, " y=", item.body.global_position.y, " d=", sim.cars[world.HUMAN_ID].distance_m, " lat=", sim.cars[world.HUMAN_ID].lateral_m, " heading=", world_heading(sim, world.HUMAN_ID), " rec=", sim.cars[world.HUMAN_ID].recovery_count, " invalid=", sim.jolt_backend.last_invalid_world_recoveries)
	var after := world_heading(sim, world.HUMAN_ID)
	if OS.get_environment("J24_TRACE") == "1":
		print("CONTROL before=", before, " after=", after, " error=", world.last_step_error, " grounded=", sim.cars[world.HUMAN_ID].car.grounded, " lat=", sim.cars[world.HUMAN_ID].lateral_m)
	_check(world.last_step_error.is_empty(), "steering case has no step error")
	_check(max_heading_delta > 0.05, "steering changes committed world heading")
	_shutdown_world(world)
	sim = null
	await process_frame
	await process_frame

func _wall_case() -> void:
	var world := _instantiate()
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or not sim_setup_ok(world):
		_check(false, "wall case scene initialized")
		_shutdown_world(world)
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var item = sim.jolt_backend.body_for(world.HUMAN_ID)
	var start := Transform3D(MotorBody.basis_from_heading(PI * 0.5), Vector3(6.0, 0.53, -30.0))
	item.body.global_transform = start
	var input := MotionTick.CarInput.new()
	input.id = world.HUMAN_ID
	input.body = item.body
	input.hull_shape = item.shape
	input.tick_start_transform = start
	input.proposed_transform = Transform3D(start.basis, start.origin + Vector3.RIGHT * 2.0)
	input.proposed_velocity_m_s = Vector3.RIGHT * 10.0
	input.mass_kg = 1200.0
	input.start_heading_rad = PI * 0.5
	input.proposed_heading_rad = PI * 0.5
	var inputs: Array[MotionTick.CarInput] = [input]
	var result = sim.jolt_backend.motion.tick(inputs, sim.state.race_ticks)
	var car = result.car_for(world.HUMAN_ID) if result.ok else null
	var witnessed = car != null and not car.wall_witnesses.is_empty()
	metrics["wall_seen"] = witnessed
	_check(result.ok, "real static wall motion tick commits")
	_check(witnessed, "real static wall witness")
	_shutdown_world(world)
	sim = null
	await process_frame
	await process_frame

func _rematch_case() -> void:
	var world := _instantiate()
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or not sim_setup_ok(world):
		_check(false, "rematch fixture initializes")
		_shutdown_world(world)
		return
	for _tick in range(182):
		if world.simulation.state.phase == WorldScript.Simulation.RaceState.Phase.RUNNING:
			break
		world.advance_fixed_tick()
		if not world.last_step_error.is_empty():
			break
	var original := world.simulation.jolt_backend
	var first_body := original.body_for(world.HUMAN_ID).body
	var rivals := world.simulation.cars.keys()
	rivals.erase(world.HUMAN_ID)
	var rival: String = rivals[0]
	var driven := world.simulation._step_tick({rival: {"throttle": 0.25}})
	_check(bool(driven.get("ok", false)) and is_equal_approx(world.simulation.cars[rival].executed_command.throttle, 0.25),
		"optional backend applies explicit rival command overrides")
	var submitted := world.flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {
		"attempt_id": world.attempt_id, "mode": GameFlow.Mode.QUICK_RACE,
		"outcome": GameFlow.Outcome.COMPLETED, "finish_position": 1, "elapsed_ms": 1000,
	})
	_check(bool(submitted.get("ok", false)) and world.rematch(), "actual scene rematch restores the configured race")
	await process_frame
	await physics_frame
	_check(not is_instance_valid(first_body) and original.setup_error == "superseded", "rematch shuts down the old solver and frees its hulls")
	_check(world.attempt_id == 2 and world.simulation.jolt_backend != original and sim_setup_ok(world), "rematch installs a fresh backend")
	var backend := world.simulation.jolt_backend
	var center: Vector3 = backend._route_transform(100.0, 0.0, 0.0).origin
	var edge: Vector3 = backend._route_transform(100.0, 7.0, 0.0).origin
	var projected := backend.route.project(100.0, edge + Vector3.UP * 0.5)
	_check(projected.get_ok() and center.distance_to(edge) > 6.9 and absf(projected.lateral_m) > 6.9,
		"legal seven-metre lateral position projects on the actual road")
	world.advance_fixed_tick()
	_check(world.last_step_error.is_empty() and world._ticks_advanced == 1, "fresh backend accepts its first fixed tick")
	_shutdown_world(world)
	await process_frame


func _finish() -> void:
	print("J24_RUNTIME_SUMMARY ", JSON.stringify({"checks": checks, "failed": failures.size(), "pass": failures.is_empty(), "metrics": metrics, "performance_claim": false}))
	quit(0 if failures.is_empty() else 1)
