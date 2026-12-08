extends SceneTree
## ci-timeout: 180
## Real production Jolt tick across a real gate, including multiple cast
## substeps and the pre-increment tick-7 event boundary at 60 Hz.
## Baseline fails on absent accessor behavior, not on parsing new APIs.

const RaceScene := preload("res://scenes/race.tscn")
const MotionTick := preload("res://src/race/race_motion_tick.gd")
const TICK_RATE_HZ := 60
const TICK_INDEX := 7
const TICK_START_US := 116_667
const TICK_END_US := 133_333

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	FlowScene.selected_course_id = "course.riviera_run"
	var world := RaceScene.instantiate() as RaceWorld
	world.backend_mode = RaceWorld.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await physics_frame
	await physics_frame
	var sim := world.simulation
	var backend := sim.jolt_backend if sim != null else null
	_check(sim != null and backend != null, "production Jolt backend attaches")
	if backend == null:
		_finish()
		return
	# 180 countdown ticks, GO, then seven committed running ticks.
	for _tick in 187:
		world.advance_fixed_tick()
	_check(sim.state.phase == RaceState.Phase.RUNNING and sim.state.race_ticks == TICK_INDEX,
		"fixture reaches running tick 7")
	_check(sim.state.tick_rate_hz == TICK_RATE_HZ, "fixture uses the established 60 Hz clock")
	_prepare_crossing(sim, backend)
	world.advance_fixed_tick(DriverCommand.create(0.0, 1.0))
	_check(world.last_step_error.is_empty(), "real Jolt crossing tick commits: " + world.last_step_error)
	_check(sim.state.race_ticks == TICK_INDEX + 1, "RaceState increments after the running tick")
	var events: Array = sim.telemetry.back()["events"] if not sim.telemetry.is_empty() else []
	var accepted: Array = []
	for event in events:
		if event.get("type") == "gate_accepted" and event.get("participant_id") == RaceWorld.HUMAN_ID:
			accepted.append(event)
	_check(accepted.size() == 1 and int(accepted[0].get("tick", -1)) == TICK_INDEX,
		"the actual gate_accepted event carries pre-increment tick 7")
	var result: MotionTick.CarResult = backend.result_for(RaceWorld.HUMAN_ID)
	_check(result != null and result.ordered_segments.size() > 1,
		"the real crossing spans multiple committed cast substeps")
	var has_accessor: bool = backend.has_method("forward_witnesses")
	_check(has_accessor, "backend exposes the passive forward-witness accessor")
	var witnesses: Array = backend.call("forward_witnesses") if has_accessor else []
	_check(witnesses.size() == 1, "commit publishes exactly the accepted gate witness")
	if witnesses.size() == 1 and accepted.size() == 1 and result != null:
		var witness: Dictionary = witnesses[0]
		_check(int(witness.get("tick_index", -1)) == TICK_INDEX
			and int(witness.get("gate_index", -1)) == int(accepted[0]["gate_index"]),
			"witness identity comes from the committed gate_accepted event")
		var expected := _expected_crossing_us(result, int(witness.get("segment_index", -1)),
			float(witness.get("within_segment_fraction", -1.0)))
		_check(expected >= TICK_START_US and expected <= TICK_END_US,
			"witness lies in tick 7 interval [116667,133333]: %d" % expected)
		_check(int(witness.get("crossing_time_us", -1)) == expected,
			"cumulative linear-travel fraction gives the crossing time: %d" % expected)
		print("JOLT_FORWARD_TIMING_EVIDENCE ", JSON.stringify({
			"tick": TICK_INDEX, "interval_us": [TICK_START_US, TICK_END_US],
			"segments": result.ordered_segments.size(),
			"accepted_travel_m": result.accepted_travel_m.length(), "witness": witness,
		}))
	# A refused production step must not leave the just-published witness live.
	var tick_before := sim.state.race_ticks
	var refused := sim._step_tick({RaceWorld.HUMAN_ID: true})
	_check(not bool(refused.get("ok", false)) and sim.state.race_ticks == tick_before,
		"the stale-witness control is a refused, non-advancing tick")
	var after_refusal: Array = backend.call("forward_witnesses") if has_accessor else []
	_check(after_refusal.is_empty(), "refusal clears the previous committed witness")
	_finish()


func _prepare_crossing(sim: RaceSimulation, backend: RaceJoltBackend) -> void:
	var id := RaceWorld.HUMAN_ID
	var runtime: RaceSimulation.CarRuntime = sim.cars[id]
	var participant := sim.state.participant(id)
	var gate: CourseProgress.Gate = null
	for candidate in sim.progress.gates:
		if candidate.station_s > runtime.distance_m + 1.0:
			gate = candidate
			break
	_check(gate != null, "fixture finds a real gate ahead")
	if gate == null:
		return
	var station := gate.station_s - 0.12
	runtime.distance_m = station
	var error := backend.place_on_route(id, station, 0.0)
	_check(error.is_empty(), "real Jolt body is placed on the authored route: " + error)
	participant._progress_m = sim._lap_progress(runtime.distance_m, participant.lap_index)
	participant._next_gate_index = gate.gate_index
	for previous in sim.progress.gates:
		if previous.gate_index >= gate.gate_index:
			break
		participant._crossed_gates[previous.gate_index] = true
	if sim.rules._car_states.has(id):
		sim.rules._car_states[id].has_last_progress = false
	runtime.car.velocity_m_s = Vector2(0.0, 18.0)
	runtime.previous_forward_speed_m_s = 18.0
	runtime.car.heading_rad = 0.0


func _expected_crossing_us(result: MotionTick.CarResult, segment_index: int, fraction: float) -> int:
	var total := 0.0
	var before := 0.0
	for index in range(result.ordered_segments.size()):
		var segment: MotionTick.TravelSegment = result.ordered_segments[index]
		var length := segment.from_transform.origin.distance_to(segment.to_transform.origin)
		total += length
		if index < segment_index:
			before += length
	var crossing: MotionTick.TravelSegment = result.ordered_segments[segment_index]
	before += crossing.from_transform.origin.distance_to(crossing.to_transform.origin) * fraction
	return TICK_START_US + roundi(float(TICK_END_US - TICK_START_US) * before / total)


func _check(condition: bool, detail: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(detail)
		printerr("JOLT_FORWARD_TIMING_FAIL ", detail)


func _finish() -> void:
	print("JOLT_FORWARD_TIMING_TEST ", JSON.stringify({"checks": _checks, "failures": _failures}))
	AppQuit.request(self, 0 if _failures.is_empty() else 1)
