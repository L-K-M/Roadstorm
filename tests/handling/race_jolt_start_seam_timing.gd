extends SceneTree
## Focused opt-in initial launch-seam witness check. The absent API is a
## graceful baseline failure; no mode is enabled and no normal gate is changed.
const RaceScene := preload("res://scenes/race.tscn")
const TICK_INDEX := 7
const ENTRY_STATION_M := -0.12
const START_US := 116_667
const END_US := 133_333

var _checks := 0
var _failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	FlowScene.selected_course_id = "course.riviera_run"
	var config := EventConfig.default_config()
	config.mode = "practice"
	config.participant_count = 1
	config.seeded_grid = false
	config.finish_policy = "free_run"
	var world := RaceScene.instantiate() as RaceWorld
	world.event_config = config
	world.backend_mode = RaceWorld.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await physics_frame
	await physics_frame
	var sim := world.simulation
	var backend := sim.jolt_backend if sim != null else null
	_check(backend != null and backend.setup_error.is_empty(), "production Jolt backend attaches")
	var has_api: bool = backend != null and backend.has_method("forward_start_seam_witness")
	_check(has_api, "backend exposes optional launch-seam witness API")
	if backend == null:
		world.free()
		_finish()
		return
	for _tick in 187:
		world.advance_fixed_tick()
	_check(sim.state.race_ticks == TICK_INDEX, "fixture reaches running tick 7")
	_prepare_seam(sim, backend)
	world.advance_fixed_tick(DriverCommand.create(0.0, 1.0))
	_check(world.last_step_error.is_empty() and sim.state.race_ticks == TICK_INDEX + 1,
		"real launch tick commits")
	var participant := sim.state.participant(RaceWorld.HUMAN_ID)
	var runtime: RaceSimulation.CarRuntime = sim.cars[RaceWorld.HUMAN_ID]
	_check(participant.lap_index == 0 and participant.next_gate_index == 1,
		"initial lap gate state remains gate one")
	_check(is_equal_approx(runtime.station_m, 0.180708072292764),
		"accepted travel reaches the measured seam station")
	var official: Array = backend.call("forward_witnesses") if backend.has_method("forward_witnesses") else []
	_check(official.is_empty(), "launch seam publishes no official accepted-race-gate witness")
	var progress_before := participant.progress_m
	var gates_before := participant.next_gate_index
	var witness: Dictionary = backend.call("forward_start_seam_witness", RaceWorld.HUMAN_ID,
		ENTRY_STATION_M, TICK_INDEX) if has_api else {}
	_check(not witness.is_empty(), "subsequent accessor returns the opt-in mode-only witness")
	if not witness.is_empty():
		_check(int(witness.get("tick_index", -1)) == TICK_INDEX
			and int(witness.get("gate_index", -1)) == 0, "witness names initial seam and explicit commit tick")
		_check(int(witness.get("crossing_time_us", -1)) == 123_318,
			"two committed cast substeps give 123318us")
		_check(absf(float(witness.get("lateral_m", INF))) < 0.00001,
			"mode-only witness includes crossing lateral width evidence")
		_check(participant.progress_m == progress_before and participant.next_gate_index == gates_before
			and sim.state.race_ticks == TICK_INDEX + 1, "accessor does not mutate RaceState")
		_check(official.is_empty(), "accessor does not feed normal driving timing")
	# A restored last_result after refusal is not evidence of this tick's commit.
	var refused := sim._step_tick({RaceWorld.HUMAN_ID: true})
	_check(not bool(refused.get("ok", false)) and sim.state.race_ticks == TICK_INDEX + 1,
		"stale control refuses without advancing")
	if has_api:
		_check(backend.call("forward_start_seam_witness", RaceWorld.HUMAN_ID,
			ENTRY_STATION_M, TICK_INDEX).is_empty(), "refused tick excludes the stale witness")
		_check(backend.call("forward_start_seam_witness", RaceWorld.HUMAN_ID,
			ENTRY_STATION_M, TICK_INDEX + 1).is_empty(), "future tick cannot borrow last_result")
	if has_api:
		# Establish a fresh live witness before checking relocation invalidation.
		_prepare_seam(sim, backend)
		world.advance_fixed_tick(DriverCommand.create(0.0, 1.0))
		var second_tick := TICK_INDEX + 1
		var fresh: Dictionary = backend.call("forward_start_seam_witness", RaceWorld.HUMAN_ID,
			ENTRY_STATION_M, second_tick)
		_check(sim.state.race_ticks == second_tick + 1 and not fresh.is_empty(),
			"the next committed tick has a fresh witness")
		var reset := backend.place_on_route(RaceWorld.HUMAN_ID, runtime.station_m, runtime.lateral_m)
		_check(reset.is_empty(), "reset control relocates the real body")
		_check(backend.call("forward_start_seam_witness", RaceWorld.HUMAN_ID,
			ENTRY_STATION_M, second_tick).is_empty(), "relocation clears the live witness")

	world.free()
	_finish()

func _prepare_seam(sim: RaceSimulation, backend: RaceJoltBackend) -> void:
	var id := RaceWorld.HUMAN_ID
	var runtime: RaceSimulation.CarRuntime = sim.cars[id]
	var participant := sim.state.participant(id)
	runtime.distance_m = ENTRY_STATION_M
	var error := backend.place_on_route(id, ENTRY_STATION_M, 0.0)
	_check(error.is_empty(), "place on real Riviera route: " + error)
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
		printerr("JOLT_START_SEAM_FAIL ", detail)

func _finish() -> void:
	print("JOLT_START_SEAM_TEST ", JSON.stringify({"checks": _checks, "failures": _failures}))
	AppQuit.request(self, 0 if _failures.is_empty() else 1)
