class_name TimeAttackRace
extends RefCounted
## Feeds the solo kinematic race's committed gate events into a flying lap.
## Timing interpolates the accepted forward distance within one fixed tick.

const RUN_UP_DISTANCE_M := 90.0

var session: TimeAttackSession
var _race: RaceSimulation
var _participant_id := ""
var _previous_distance_m := 0.0
var _previous_lateral_m := 0.0
var _previous_recoveries := 0
var _last_tick := 0


static func start(race: RaceSimulation, participant_id: String, identity: Dictionary, reference: Variant = null) -> Dictionary:
	if race == null or race.jolt_backend != null or race.cars.size() != 1 \
			or not race.cars.has(participant_id) or not race.progress.closed \
			or race.state.phase != RaceState.Phase.GRID:
		return {"ok": false, "error": "Time Attack requires a fresh one-car closed kinematic race"}
	var gates := race.progress.gates
	var route: Array[int] = [0]
	for index in range(1, gates.size() - 1):
		route.append(index)
	route.append(0)
	var opened := TimeAttackSession.from_dictionary(identity, route, reference)
	if not bool(opened.get("ok", false)):
		return opened
	var runtime: RaceSimulation.CarRuntime = race.cars[participant_id]
	runtime.distance_m = -minf(RUN_UP_DISTANCE_M, race.progress.lap_length_m * 0.25)
	runtime.station_m = RaceSimulation._station_for(race.progress, runtime.distance_m)
	runtime.lateral_m = 0.0
	runtime.car.position_m = Vector2(0.0, runtime.station_m)
	var drive := TimeAttackRace.new()
	drive.session = opened["session"]
	drive._race = race
	drive._participant_id = participant_id
	drive._previous_distance_m = runtime.distance_m
	drive._previous_recoveries = runtime.recovery_count
	return {"ok": true, "drive": drive}


func consume_committed_tick() -> Dictionary:
	var tick := _race.state.race_ticks
	if tick == _last_tick:
		return session.snapshot()
	if tick != _last_tick + 1 or _race.telemetry.is_empty() or int(_race.telemetry.back()["tick"]) != tick:
		return {"ok": false, "error": "Time Attack missed a committed racing tick"}
	var runtime: RaceSimulation.CarRuntime = _race.cars[_participant_id]
	var tick_start_us := roundi(float(_last_tick) * 1000000.0 / _race.state.tick_rate_hz)
	var tick_end_us := roundi(float(tick) * 1000000.0 / _race.state.tick_rate_hz)
	var crossings: Array[Dictionary] = []
	if runtime.recovery_count != _previous_recoveries:
		crossings.append({"gate_index": 0, "crossing_time_us": tick_end_us, "motion_kind": RaceRouteMotion.MotionKind.RESET})
	elif runtime.distance_m > _previous_distance_m:
		if _previous_distance_m < 0.0 and runtime.distance_m >= 0.0:
			_append_crossing(crossings, 0, _race.progress.gate(0), runtime, tick_start_us, tick_end_us)
		for event: Dictionary in _race.telemetry.back()["events"]:
			if event.get("type") != "gate_accepted" or event.get("participant_id") != _participant_id:
				continue
			var gate_index: int = event["gate_index"]
			var gate := _race.progress.gate(gate_index)
			var physical_id := 0 if gate_index == _race.progress.gates.size() - 1 else gate_index
			_append_crossing(crossings, physical_id, gate, runtime, tick_start_us, tick_end_us)
	elif _previous_distance_m >= 0.0 and runtime.distance_m < 0.0:
		# A reverse seam crossing must never start or finish a flying lap.
		crossings.append({"gate_index": 0, "crossing_time_us": tick_end_us, "forward": false})
	_previous_distance_m = runtime.distance_m
	_previous_lateral_m = runtime.lateral_m
	_previous_recoveries = runtime.recovery_count
	_last_tick = tick
	return session.consume_tick(crossings, tick_end_us)


func _append_crossing(
	crossings: Array[Dictionary],
	physical_id: int,
	gate: CourseProgress.Gate,
	runtime: RaceSimulation.CarRuntime,
	start_us: int,
	end_us: int
) -> void:
	if gate.station_s < _previous_distance_m or gate.station_s > runtime.distance_m:
		session.invalidate_missed_gate()
		return
	var fraction := (gate.station_s - _previous_distance_m) / (runtime.distance_m - _previous_distance_m)
	if absf(lerpf(_previous_lateral_m, runtime.lateral_m, fraction)) > gate.width_m * 0.5:
		session.invalidate_missed_gate()
		return
	crossings.append({"gate_index": physical_id, "crossing_time_us": start_us + roundi(float(end_us - start_us) * fraction)})
