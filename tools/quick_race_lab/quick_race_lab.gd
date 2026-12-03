extends SceneTree
## Numeric EventConfig acceptance checks. No scene, viewport, audio or rendering.

const EventConfig := preload("res://src/modes/event_config.gd")
const RaceStart := preload("res://tools/race_start_lab/race_start_lab.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const RaceState := preload("res://src/race/race_state.gd")
const Planner := preload("res://src/race/classic_planner.gd")
const CourseCatalog := preload("res://src/course/course_catalog.gd")
const CarCatalog := preload("res://src/data/car_catalog.gd")

var checks := 0
var failures: Array[String] = []
var cases: Array[Dictionary] = []
var _case_start_failures := 0
var _observed_telemetry_personalities := {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_config_cases()
	var loaded := RaceStart.load_catalog_courses()
	if not bool(loaded.get("ok", false)):
		_fail("course_load", str(loaded.get("error", "")))
	else:
		var riviera: Dictionary = {}
		for course in loaded["courses"]:
			if course["course_id"] == "course.riviera_run":
				riviera = course
		_grid_cases(riviera["progress"])
		_three_lap_case(riviera["progress"])
		_wait_for_humans_case(riviera["progress"])
	var summary := {"schema": "roadstorm.quick_race_lab.summary.v1", "pass": failures.is_empty(),
		"cases": cases, "checks": checks, "checks_failed": failures.size(), "failures": failures}
	print("QUICK_RACE_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)


func _config_cases() -> void:
	var start := checks
	_case_start_failures = failures.size()
	_valid({"laps": 3, "seed": 17}, "three laps accepted")
	_valid({"laps": 5, "difficulty": "expert", "configuration": "garage", "finish_policy": "wait_for_humans"}, "full settings accepted")
	_invalid({"laps": 2}, "bad_laps")
	_invalid({"difficulty": "elite"}, "bad_difficulty")
	_invalid({"configuration": "upgraded"}, "bad_configuration")
	_invalid({"finish_policy": "last_man"}, "bad_finish_policy")
	_invalid({"course_id": "riviera_run"}, "bad_course")
	_invalid({"participant_count": 9}, "bad_participants")
	_invalid({"participant_count": 2}, "bad_participants")
	_invalid({"reference_event_seconds": -1.0}, "bad_reference")
	var courses := CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")
	var cars := CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")
	var unknown_car: EventConfig.Config = EventConfig.from_dictionary({"car_id": "car.unknown"})["config"]
	var refused := EventConfig.validate_catalog(unknown_car, courses["entries"], cars["entries"])
	_check(not bool(refused.get("ok", false)) and str(refused.get("code", "")) == "unknown_car", "unknown car is refused by catalog validation")
	_end("event_config_validation", start)


func _grid_cases(p_progress: CourseProgress.Progress) -> void:
	var start := checks
	_case_start_failures = failures.size()
	var a := _build(p_progress, 11, 1)
	var b := _build(p_progress, 12, 1)
	var repeat := _build(p_progress, 11, 1)
	_check(bool(a.get("ok", false)) and bool(b.get("ok", false)) and bool(repeat.get("ok", false)), "seeded simulations build")
	var first: Dictionary = a["simulation"].initial_state()["grid"]
	var second: Dictionary = b["simulation"].initial_state()["grid"]
	var again: Dictionary = repeat["simulation"].initial_state()["grid"]
	_check(first == again, "same seed reproduces grid exactly")
	_check(first != second, "different seeds produce different grids")
	var slots := {}
	for row in first.values():
		_check(not slots.has(row["grid_slot"]), "seeded grid slots are unique")
		slots[row["grid_slot"]] = true
	_end("seeded_grid_reproducibility", start)


func _three_lap_case(p_progress: CourseProgress.Progress) -> void:
	var start := checks
	_case_start_failures = failures.size()
	var config := EventConfig.from_dictionary({"laps": 3, "seed": 20261203, "finish_policy": "standard"})
	var built := _build(p_progress, int(config["config"].seed), 3)
	_check(bool(built.get("ok", false)), "three-lap Riviera builds")
	if not bool(built.get("ok", false)):
		_end("three_lap_riviera", start)
		return
	var sim: Simulation = built["simulation"]
	_check(sim.state.laps == 3, "RaceState receives three laps")
	var started := sim.state.begin_countdown()
	_check(bool(started.get("ok", false)), "countdown begins")
	var running := 0
	var max_lap_display := 0
	while sim.state.phase == RaceState.Phase.COUNTDOWN:
		_step(sim, {})
	while not sim.state.is_finished and running < 50000:
		var overrides := _full_throttle_overrides(sim)
		_step(sim, overrides)
		running += 1
		for id in sim.cars:
			var participant := sim.state.participant(id)
			if participant.status == RaceState.ParticipantStatus.FINISHED:
				max_lap_display = maxi(max_lap_display, mini(3, int(participant.lap_index) + 1))
	_check(sim.state.is_finished, "three-lap race reaches bounded terminal state")
	_check(running < 50000, "three-lap race finishes inside explicit tick bound")
	_check(max_lap_display == 3, "lap display reaches exactly LAP 3 / 3")
	var results := sim.state.results()
	_check(int(results["laps"]) == 3, "results retain three laps")
	var human: Dictionary = {}
	var personalities := {}
	for id in sim.cars:
		personalities[sim.cars[id].personality_name] = true
	for entry in results["entries"]:
		if bool(entry["is_human"]):
			human = entry
	_check(str(human.get("status", "")) == "finished", "human finishes three laps")
	_check(personalities.size() == 3, "all three Classic personalities are present")
	_check(_observed_telemetry_personalities.size() == 3, "per-personality telemetry is emitted")
	_check(not sim.last_refusal.has("code") or int(sim.last_refusal.get("code", 0)) == 0, "no simulation refusal")
	_end("three_lap_riviera", start)


func _wait_for_humans_case(p_progress: CourseProgress.Progress) -> void:
	var start := checks
	_case_start_failures = failures.size()
	var config := EventConfig.from_dictionary({"finish_policy": "wait_for_humans", "laps": 1, "seed": 19})
	var built := _build(p_progress, int(config["config"].seed), 1, 2, "wait_for_humans")
	_check(bool(built.get("ok", false)), "wait-for-humans simulation builds")
	if not bool(built.get("ok", false)):
		_end("wait_for_humans_deadline", start)
		return
	var sim: Simulation = built["simulation"]
	_check(sim.state.finish_policy_name == "wait_for_humans", "RaceState receives wait-for-humans")
	sim.state.begin_countdown()
	while sim.state.phase == RaceState.Phase.COUNTDOWN:
		_step(sim, {})
	var ai := ""
	for participant in sim.state.participants:
		if not participant.is_human:
			ai = participant.participant_id
	var ticks := 0
	while sim.state.deadline_tick < 0 and ticks < 30000:
		var overrides := {ai: {"steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": false}}
		_step(sim, overrides)
		ticks += 1
	_check(sim.state.deadline_tick >= 0, "first AI finish activates a visible deadline")
	_check(sim.state.participant(ai).status == RaceState.ParticipantStatus.FINISHED, "AI finished before idle human")
	_check(sim.state.snapshot()["participants"].any(func(row: Dictionary) -> bool: return bool(row["is_human"]) and int(row["status"]) == RaceState.ParticipantStatus.ACTIVE), "human remains active while waiting")
	var deadline := sim.deadline_status()
	_check(float(deadline["seconds_remaining"]) > 250.0, "wait-for-humans exposes the 300-second window")
	_check(str(deadline["deadline_reason"]) == "wait_for_humans_deadline", "deadline reason identifies the policy")
	_end("wait_for_humans_deadline", start)


func _build(p_progress: CourseProgress.Progress, p_seed: int, p_laps: int, p_count: int = 8, p_policy: String = "standard") -> Dictionary:
	var tuning := RaceStart.load_tuning()
	if not bool(tuning.get("ok", false)):
		return tuning
	var participants: Array = []
	var tuning_by_id := {}
	for slot in range(p_count):
		var human := slot == 0
		var recipe: String = "sparrow" if human else RaceStart.RECIPES[slot % RaceStart.RECIPES.size()]
		var id := "human" if human else "ai%d" % slot
		participants.append({"participant_id": id, "display_name": id, "is_human": human, "grid_slot": slot,
			"personality": [Planner.Personality.CAUTIOUS, Planner.Personality.BALANCED, Planner.Personality.ASSERTIVE][slot % 3]})
		tuning_by_id[id] = tuning["tuning"][recipe]
	return Simulation.build(p_progress, participants, tuning_by_id, {
		"seed": p_seed, "laps": p_laps, "tick_rate_hz": 60.0, "countdown_seconds": 3.0,
		"difficulty": "rookie", "finish_policy": p_policy, "seeded_grid": p_seed != 0,
		"standard_finish_deadline_seconds": 45.0, "wait_for_humans_deadline_seconds": 300.0,
		"safety_cap_seconds": 600.0, "max_ticks": 40000,
	})


func _full_throttle_overrides(p_sim: Simulation) -> Dictionary:
	var out := {}
	for id in p_sim.cars:
		var runtime: Simulation.CarRuntime = p_sim.cars[id]
		out[id] = {"steer": runtime.command.steer, "throttle": 1.0, "brake": 0.0, "handbrake": false}
	return out


func _step(p_sim: Simulation, p_overrides: Dictionary) -> void:
	var result := p_sim._step_tick(p_overrides)
	for row in p_sim.telemetry:
		for car in row["cars"].values():
			_observed_telemetry_personalities[String(car["personality"])] = true
	# Full-lap numeric verification must not retain thousands of telemetry rows.
	p_sim.telemetry.clear()
	if not bool(result.get("ok", false)):
		_fail("simulation_step", str(result.get("error", "")))


func _valid(p_raw: Dictionary, p_name: String) -> void:
	var result := EventConfig.from_dictionary(p_raw)
	_check(bool(result.get("ok", false)), p_name + ": " + str(result.get("error", "")))


func _invalid(p_raw: Dictionary, p_name: String) -> void:
	var result := EventConfig.from_dictionary(p_raw)
	_check(not bool(result.get("ok", false)), p_name + " refused")
	if p_name == "unknown_car_catalog":
		# Shape validation intentionally accepts catalog-looking IDs. RaceWorld
		# resolves them against CarCatalog before constructing any scene.
		_check(bool(result.get("ok", false)), "catalog existence is resolved by RaceWorld")
	else:
		_check(str(result.get("code", "")) == p_name, p_name + " has stable refusal code")


func _check(p_condition: bool, p_message: String) -> void:
	checks += 1
	if not p_condition:
		failures.append(p_message)


func _fail(p_case: String, p_message: String) -> void:
	checks += 1
	failures.append(p_case + ": " + p_message)


func _end(p_name: String, p_start: int) -> void:
	cases.append({"case": p_name, "checks": checks - p_start, "pass": failures.size() == _case_start_failures})
