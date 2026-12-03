class_name ArcadeRushRace
extends RefCounted
## Feeds the four quarter-lap timing stations from solo kinematic travel.
## The clock begins at GO and uses the same physics ticks as the race.

const TIMING_GATE_COUNT := 4

var timer: ArcadeRushTimer
var last_crossings: Array[Dictionary] = []
var _race: RaceSimulation
var _participant_id := ""
var _stations: Array[float] = []
var _half_widths: Array[float] = []
var _previous_distance_m := 0.0
var _previous_lateral_m := 0.0
var _previous_recoveries := 0
var _last_tick := 0


static func start(race: RaceSimulation, participant_id: String, config: Dictionary, reference: Dictionary) -> Dictionary:
	if race == null or race.jolt_backend != null or race.cars.size() != 1 \
			or not race.cars.has(participant_id) or not race.progress.closed \
			or race.state.phase != RaceState.Phase.GRID or race.state.laps != 1:
		return {"ok": false, "error": "Arcade Rush requires a fresh solo one-lap kinematic race."}
	var opened := ArcadeRushTimer.from_dictionary(config, reference)
	if not opened["ok"]:
		return opened
	var run := ArcadeRushRace.new()
	run.timer = opened["timer"]
	run._race = race
	run._participant_id = participant_id
	for index in range(1, TIMING_GATE_COUNT + 1):
		var station := race.progress.lap_length_m * float(index) / TIMING_GATE_COUNT
		run._stations.append(station)
		run._half_widths.append(float(race._frame_at(station)["width_m"]) * 0.5)
	var runtime: RaceSimulation.CarRuntime = race.cars[participant_id]
	runtime.distance_m = 0.0
	runtime.station_m = 0.0
	runtime.lateral_m = 0.0
	runtime.car.position_m = Vector2.ZERO
	run._previous_recoveries = runtime.recovery_count
	return {"ok": true, "drive": run}


func timing_stations() -> Array[float]:
	return _stations.duplicate()


func consume_committed_tick() -> Dictionary:
	last_crossings.clear()
	var tick := _race.state.race_ticks
	if tick == _last_tick or timer.state != ArcadeRushTimer.State.RUNNING:
		return timer.snapshot()
	if tick != _last_tick + 1 or _race.telemetry.is_empty() or int(_race.telemetry.back()["tick"]) != tick:
		return {"ok": false, "error": "Arcade Rush missed a committed racing tick."}
	var runtime: RaceSimulation.CarRuntime = _race.cars[_participant_id]
	var tick_start_us := roundi(float(_last_tick) * 1000000.0 / _race.state.tick_rate_hz)
	var tick_end_us := roundi(float(tick) * 1000000.0 / _race.state.tick_rate_hz)
	if runtime.recovery_count == _previous_recoveries and runtime.distance_m > _previous_distance_m:
		for gate in TIMING_GATE_COUNT:
			var station := _stations[gate]
			if _previous_distance_m >= station or runtime.distance_m < station:
				continue
			var fraction := (station - _previous_distance_m) / (runtime.distance_m - _previous_distance_m)
			var lateral := lerpf(_previous_lateral_m, runtime.lateral_m, fraction)
			if absf(lateral) <= _half_widths[gate]:
				last_crossings.append({
					"gate_index": gate,
					"motion_kind": RaceRouteMotion.MotionKind.TRAVEL,
					"crossing_time_us": tick_start_us + roundi(float(tick_end_us - tick_start_us) * fraction),
				})
	_previous_distance_m = runtime.distance_m
	_previous_lateral_m = runtime.lateral_m
	_previous_recoveries = runtime.recovery_count
	_last_tick = tick
	return timer.consume_tick(last_crossings, tick_end_us)
