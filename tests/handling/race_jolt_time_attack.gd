extends SceneTree
## Bounded opt-in Jolt Time Attack integration fixture. Backend implementation is
## read-only; an unsupported baseline fails gracefully and is reported explicitly.
const RaceScene := preload("res://scenes/race.tscn")
const TICK_INDEX := 7
const ENTRY_STATION_M := -0.12
const RUN_UP_DISTANCE_M := 90.0

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	FlowScene.selected_course_id = "course.riviera_run"
	var config := EventConfig.default_config()
	config.mode = "time_attack"
	config.car_id = "car.balanced_starter"
	config.participant_count = 1
	config.seeded_grid = false
	config.laps = 1
	var world := RaceScene.instantiate() as RaceWorld
	world.event_config = config
	world.backend_mode = RaceWorld.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await physics_frame
	await physics_frame
	_check(world._initialized and world._time_attack != null,
		"Jolt fresh solo GRID Time Attack initializes")
	if not world._initialized or world._time_attack == null:
		_check(not world.setup_error.is_empty(), "unsupported baseline reports setup failure")
		world.free()
		_finish()
		return
	var sim := world.simulation
	var backend := sim.jolt_backend as RaceJoltBackend
	_check(backend != null and backend.setup_error.is_empty(), "production Jolt backend attaches")
	var identity := world._time_attack_identity()
	_check(str(identity.get("handling_revision", "")).ends_with(".jolt-v1"),
		"Jolt records use the caller-supplied .jolt-v1 identity")
	var runtime: RaceSimulation.CarRuntime = sim.cars[RaceWorld.HUMAN_ID]
	var participant := sim.state.participant(RaceWorld.HUMAN_ID)
	_check(participant.next_gate_index == 1 and participant.lap_index == 0,
		"initial setup gate is gate one")
	_check(is_equal_approx(runtime.distance_m, -RUN_UP_DISTANCE_M),
		"runtime preserves negative unwrapped 90m run-up distance")
	_check(is_equal_approx(runtime.station_m, sim.progress.lap_length_m - RUN_UP_DISTANCE_M)
		and is_equal_approx(runtime.car.position_m.y, runtime.station_m),
		"runtime uses the wrapped authored run-up station")
	if backend != null:
		var item := backend.body_for(RaceWorld.HUMAN_ID)
		var expected := backend._route_transform(runtime.station_m, 0.0, backend._route_heading(runtime.station_m)).origin
		var actual := item.body.global_position
		_check(Vector2(actual.x, actual.z).distance_to(Vector2(expected.x, expected.z)) < 0.01,
			"physical hull is placed on the authored run-up station")
	for _tick in 187:
		world.advance_fixed_tick()
	_check(world.last_step_error.is_empty() and sim.state.race_ticks == TICK_INDEX
		and sim.state.phase == RaceState.Phase.RUNNING, "seven ordinary empty ticks advance the clock")
	var before_seam := world._time_attack.session.snapshot()
	_check(before_seam["state"] == "run_up" and before_seam["clock_us"] == 116_667,
		"ordinary empty ticks keep the run-up and advance its clock")
	_check(before_seam["medal_status"] == "pending", "Jolt does not inherit kinematic medal targets")
	_prepare_seam(sim, backend)
	# This placement is a controlled setup for the next physical crossing.
	world._time_attack._previous_distance_m = ENTRY_STATION_M
	world.advance_fixed_tick(DriverCommand.create(0.0, 1.0))
	_check(world.last_step_error.is_empty() and sim.state.race_ticks == TICK_INDEX + 1,
		"actual committed launch tick advances")
	var snapshot := world._time_attack.session.snapshot()
	_check(snapshot["state"] == "running" and snapshot["accepted_gate_indices"].size() == 1
		and snapshot["accepted_gate_indices"][0] == 0, "actual seam witness accepts only initial gate")
	var witness := backend.forward_start_seam_witness(RaceWorld.HUMAN_ID, ENTRY_STATION_M, TICK_INDEX)
	var measured_us := int(witness.get("crossing_time_us", -1))
	_check(measured_us > 116_667 and measured_us < 133_333
		and snapshot["lap_start_us"] == measured_us,
		"flying clock uses the real car's committed sub-tick crossing")
	_check(world._time_attack.session.flying_elapsed_us() == 133_333 - measured_us,
		"elapsed time starts at the measured seam")
	print("JOLT_TIME_ATTACK_SEAM ", JSON.stringify({"committed_us": measured_us,
		"medals": before_seam["medal_status"], "launch": snapshot["lap_start_us"],
		"elapsed_us": world._time_attack.session.flying_elapsed_us()}))
	var repeated := world._time_attack.consume_committed_tick()
	_check(repeated == snapshot, "reconsuming the same committed tick is idempotent")
	_check_stale_seam_is_invalid(world)
	world.free()
	_finish()


func _check_stale_seam_is_invalid(world: RaceWorld) -> void:
	var prior_attempt := world.attempt_id
	_check(world._request_manual_reset(RaceWorld.HUMAN_ID), "manual reset queues during the flying lap")
	world.advance_fixed_tick(DriverCommand.create())
	_check(world.attempt_id == prior_attempt + 1 and world._time_attack.session.snapshot()["state"] == "run_up",
		"manual reset starts a fresh physical run-up")
	var sim := world.simulation
	var backend := sim.jolt_backend as RaceJoltBackend
	if backend == null or not world.last_step_error.is_empty():
		_check(false, "negative control opens a fresh Jolt attempt: " + world.last_step_error)
		return
	for _tick in 187:
		world.advance_fixed_tick()
	_prepare_seam(sim, backend)
	var drive := world._time_attack
	drive._previous_distance_m = ENTRY_STATION_M
	# Commit through simulation first so we can remove the witness before the
	# mode consumes this tick. The real forward distance still spans the seam.
	var input := world._command_record(DriverCommand.create(0.0, 1.0))
	var step := sim._step_tick({RaceWorld.HUMAN_ID: input})
	var runtime: RaceSimulation.CarRuntime = sim.cars[RaceWorld.HUMAN_ID]
	var precheck := backend.forward_start_seam_witness(RaceWorld.HUMAN_ID, ENTRY_STATION_M, TICK_INDEX)
	_check(bool(step.get("ok", false)) and sim.state.race_ticks == TICK_INDEX + 1
		and runtime.distance_m > 0.0 and not precheck.is_empty(),
		"negative control begins with a real committed crossing")
	var relocated := backend.place_on_route(RaceWorld.HUMAN_ID, runtime.station_m, runtime.lateral_m)
	_check(relocated.is_empty() and runtime.distance_m > 0.0, "clearing the witness preserves a positive distance")
	var consumed := drive.consume_committed_tick()
	_check(consumed["state"] == "invalid" and consumed["last_invalidation"] == "missed_gate"
		and consumed["accepted_gate_indices"].is_empty(),
		"missing committed witness invalidates instead of interpolating a seam")

func _prepare_seam(sim: RaceSimulation, backend: RaceJoltBackend) -> void:
	var id := RaceWorld.HUMAN_ID
	var runtime: RaceSimulation.CarRuntime = sim.cars[id]
	var participant := sim.state.participant(id)
	runtime.distance_m = ENTRY_STATION_M
	var error := backend.place_on_route(id, ENTRY_STATION_M, 0.0)
	_check(error.is_empty(), "fixture places real hull at the launch seam")
	participant._progress_m = 0.0
	participant._next_gate_index = 1
	participant._crossed_gates[0] = true
	if sim.rules._car_states.has(id):
		sim.rules._car_states[id].has_last_progress = false
	runtime.car.velocity_m_s = Vector2(0.0, 18.0)
	runtime.previous_forward_speed_m_s = 18.0
	runtime.car.heading_rad = 0.0


func _check(condition: bool, detail: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(detail)
		printerr("JOLT_TIME_ATTACK_FAIL ", detail)


func _finish() -> void:
	print("JOLT_TIME_ATTACK_TEST ", JSON.stringify({"checks": _checks, "failures": _failures}))
	AppQuit.request(self, 0 if _failures.is_empty() else 1)
