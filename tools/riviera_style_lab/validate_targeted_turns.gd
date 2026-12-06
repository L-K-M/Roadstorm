extends SceneTree
## Drive the production Sparrow to an authored turn on each added circuit.
## Replay the resulting commands on the same course with scoring disabled.

const RoadSource := preload("res://src/course/road_source.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const Progress := preload("res://src/course/course_progress.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const Zones := preload("res://src/course/course_drift_zones.gd")
const RecipeTuning := preload("res://src/race/race_recipe_tuning.gd")
const DRIVER := "sparrow.human"
const MAX_TICKS := 24000
const TURNS := {
	"course.alpine_switchback": ["alpine.valley_sweeper", 2900.0],
	"course.emerald_rally": ["emerald.forest_return", 3110.0],
	"course.canyon_voltage": ["canyon.gorge_left", 1085.0],
	"course.metro_sunset": ["metro.bridge_return", 2965.0],
	"course.stormpeak_finale": ["stormpeak.storm_sweeper", 2100.0],
}
var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/sparrow.json"))
	var tuning := RecipeTuning.from_handling(HandlingRecipeMapper.map_handling(recipe).handling)
	var riviera: RoadSourceDocument = RoadSource.parse_json(
		FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))["document"]
	var riviera_table: RoadArcSampler.Table = Sampler.build_uniform_table(riviera, 8.0)["table"]
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/courses/drift_zones/riviera_run.json"))
	var foreign: Zones = Zones.resolve(riviera, riviera_table, config)["policy"]
	for course: String in TURNS:
		_drive(course, tuning, foreign)
	print("ADDITIONAL_COURSE_STYLE ", JSON.stringify({"checks": _checks, "failures": _failures}))
	quit(0 if _failures.is_empty() else 1)


func _drive(course: String, tuning: ArcadeMotor.MotorTuning, foreign: Zones) -> void:
	var name := course.trim_prefix("course.")
	var parsed := RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/%s.json" % name))
	var road: RoadSourceDocument = parsed["document"]
	var table: RoadArcSampler.Table = Sampler.build_uniform_table(road, 8.0)["table"]
	var frames: RoadTransportFrame.FrameTable = Frames.build_closed_frame_table(table)["frame_table"]
	var progress: CourseProgress.Progress = Progress.build_progress(frames, _gate_stations(table.total_length_m))["progress"]
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/courses/drift_zones/%s.json" % name))
	var zone_result := Zones.resolve(road, table, config)
	_check(zone_result["ok"], course + " authored zones resolve")
	if not zone_result["ok"]:
		return
	var zones: Zones = zone_result["policy"]
	var race := _race(progress, tuning)
	var control := _race(progress, tuning)
	_check(race != null and control != null, course + " paired simulations initialize")
	if race == null or control == null:
		return
	_check(not control.enable_style_scoring(DRIVER, foreign), course + " refuses another course's zones")
	var initial := race.initial_state()
	_check(race.enable_style_scoring(DRIVER, zones) and initial == race.initial_state(), course + " binds zones without changing the replay identity")
	_start(race)
	_start(control)
	var turn: Array = TURNS[course]
	var attempted := false
	var earned_clean := false
	var identical := true
	var car: Simulation.CarRuntime = race.cars[DRIVER]
	for _tick in MAX_TICKS:
		if race.state.is_finished or control.state.is_finished:
			break
		var command := {"steer": car.command.steer, "throttle": car.command.throttle, "brake": car.command.brake, "handbrake": false}
		var zone: Zones.Zone = zones.lookup(car.station_m)
		if zone != null and zone.turn_id == turn[0] and car.car.forward_speed_m_s() > 13.0:
			if not attempted and car.station_m >= float(turn[1]):
				command.steer = float(zone.turn_sign) * 0.57
				command.handbrake = true
				attempted = true
			elif attempted and car.drift_phase in [Simulation.DriftPhase.DriftPhaseModel.Phase.ENTRY, Simulation.DriftPhase.DriftPhaseModel.Phase.SUSTAINED]:
				var slip := -car.car.slip_deg() * float(zone.turn_sign)
				command.steer = float(zone.turn_sign) * (0.46 if slip < 14.0 else (0.23 if slip < 26.0 else -0.23))
				command.throttle = 0.55
				command.brake = 0.0
				if race.style_points(DRIVER) > 0:
					command.steer = 0.0
		var input := {DRIVER: command}
		var stepped := race._step_tick(input)
		var baseline := control._step_tick(input)
		if not stepped["ok"] or not baseline["ok"]:
			identical = false
			break
		earned_clean = earned_clean or (race.style_points(DRIVER) > 0 and car.recovery_count == 0 and not car.drift_contact)
		identical = identical and _drive_sample(car) == _drive_sample(control.cars[DRIVER])
	_check(attempted and earned_clean and race.style_points(DRIVER) > 0, course + " earns style from an actual clean drift")
	_check(race.state.participant(DRIVER).status == Simulation.RaceState.ParticipantStatus.FINISHED, course + " completes an ordered-gate lap")
	_check(identical and race.state.results() == control.state.results(), course + " has exact no-style driving and classification parity")
	_check(control.style_points(DRIVER) == 0, course + " scores zero when disabled")
	print("ADDITIONAL_COURSE_DRIVE ", JSON.stringify({
		"course": course, "turn": turn[0], "points": race.style_points(DRIVER),
		"ticks": race.state.race_ticks, "recoveries": car.recovery_count,
	}))


func _gate_stations(length: float) -> Dictionary:
	var stations: Array[float] = [0.0]
	var next := 80.0
	while next < length - 80.0:
		stations.append(next)
		next += 80.0
	if length - stations[-1] > 100.0:
		stations.append((stations[-1] + length) * 0.5)
	stations.append(length)
	return {Progress.OPTION_GATE_STATIONS_M: stations}


func _race(progress: CourseProgress.Progress, tuning: ArcadeMotor.MotorTuning) -> Simulation:
	var options := {"seed": 7, "laps": 1, "drift_phase_revision": 1,
		"standard_deadline_seconds": 300.0, "safety_cap_seconds": 300.0, "max_ticks": MAX_TICKS}
	return Simulation.build(progress, [{"participant_id": DRIVER, "is_human": true, "grid_slot": 0}],
		{DRIVER: tuning}, options).get("simulation") as Simulation


func _start(race: Simulation) -> void:
	race.state.begin_countdown()
	while race.state.phase == Simulation.RaceState.Phase.COUNTDOWN:
		race._step_tick({})


func _drive_sample(car: Simulation.CarRuntime) -> Array:
	return [car.distance_m, car.station_m, car.lateral_m, car.car.heading_rad, car.car.velocity_m_s, car.drift_phase, car.recovery_count]


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		printerr("STYLE_CHECK_FAILED ", message)
