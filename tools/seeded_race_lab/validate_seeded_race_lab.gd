extends SceneTree
## Entry point: godot --headless --fixed-fps 60 --path <archive> --script
## res://tools/seeded_race_lab/validate_seeded_race_lab.gd -- --seeds=10

const Lab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const Simulation := preload("res://src/race/race_simulation.gd")

var seeds := 10
var course: Dictionary = {}
var recipes: Dictionary = {}
var progress: CourseProgress.Progress
var tuning: Dictionary = {}
var first: Dictionary = {}
var cases_run := 0
var cases_passed := 0
var checks_total := 0
var checks_failed := 0
var case_results: Array = []
var summary: Dictionary = {}


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seeds="):
			seeds = int(argument.trim_prefix("--seeds="))
	if seeds < 10:
		printerr("SEEDED_RACE_LAB requires at least ten seeds per difficulty")
		quit(2)
		return
	course = Lab.load_course()
	_case("committed_inputs", func(case: Dictionary) -> void:
		_check(case, bool(course["ok"]), "committed Riviera frame table/progress builds: %s" % course.get("error", ""))
		_check(case, course.get("progress") != null, "CourseProgress present")
	)
	if not bool(course.get("ok", false)):
		_finish()
		return
	recipes = Lab.load_recipes()
	_case("committed_recipes", func(case: Dictionary) -> void:
		_check(case, bool(recipes["ok"]), "three starter recipes resolve to motor tuning")
		_check(case, not bool(recipes.get("ok", false)) or recipes["tuning"].size() == 8, "eight-car recipe field")
	)
	if not bool(recipes.get("ok", false)):
		_finish()
		return
	progress = course["progress"]
	tuning = recipes["tuning"]
	_case("curvature_sampling", _case_curvature)
	_case("deterministic_replay", _case_replay)
	_case("seeded_scenarios", _case_seeded_scenarios)
	_case("override_refusal_atomicity", _case_override_atomicity)
	_case("mechanical_gate", _case_mechanical_gate)
	_case("recorded_initial_replay", _case_capture)
	_case("ordered_lap_results", _case_multi_lap)
	_case("invalid_input_refusals", func(case: Dictionary) -> void:
		var missing := Simulation.build(progress, Lab.participants(), {}, {})
		_check(case, not bool(missing["ok"]), "missing recipe tuning refused")
		var built := Simulation.build(progress, Lab.participants(), tuning, {"difficulty": "invalid"})
		_check(case, not bool(built["ok"]), "unknown difficulty refused")
		_check(case, Lab.participants().size() == 8, "field has eight cars")
	)
	_case("bounded_matrix", _case_matrix)
	_finish()


func _case_curvature(case: Dictionary) -> void:
	var built := Simulation.build(progress, Lab.participants(42), tuning, {"seed": 42})
	_check(case, bool(built["ok"]), "curvature probe simulation builds")
	if not bool(built.get("ok", false)):
		return
	var sim: RaceSimulation = built["simulation"]
	var exact := _expected_curvature(sim, 352.0)
	_check(case, absf(exact) > 0.01, "known curved sample has nonzero centred curvature")
	_check(case, absf(sim._curvature_at(352.0) - exact) < 1.0e-9, "exact sample matches neighbouring-heading curvature")
	var between := _expected_curvature(sim, 348.1)
	_check(case, absf(between) > 0.01 and absf(sim._curvature_at(348.1) - between) < 1.0e-9, "348.1 interpolates adjacent segment curvatures")
	_check(case, absf(sim._curvature_at(349.0) - _expected_curvature(sim, 349.0)) < 1.0e-9, "349.0 interpolates between samples")
	for lookahead in [20.0, 50.0, 100.0]:
		var station := 352.0 + float(lookahead)
		var expected := _expected_curvature(sim, station)
		_check(case, absf(expected) > 0.01, "%sm lookahead remains on known curve" % lookahead)
		_check(case, absf(sim._curvature_at(station) - expected) < 1.0e-9, "%sm lookahead curvature is continuous" % lookahead)
	var runtime: RaceSimulation.CarRuntime = sim.cars.values()[0]
	runtime.station_m = 352.0
	var observation := sim._observation(sim.state.participants[0], runtime)
	var expected_curvature_per_m := _expected_curvature(sim, 402.0) / 100.0
	_check(case, absf(observation.road_curvature_50m - expected_curvature_per_m) < 1.0e-9,
		"planner observation samples 50m ahead in inverse metres")


func _expected_curvature(p_sim: Simulation, p_station: float) -> float:
	var samples := p_sim.progress.progress_samples
	var lo := 0
	for index in range(samples.size() - 1):
		if samples[index].station_s <= p_station:
			lo = index
	var exact := absf(samples[lo].station_s - p_station) <= 1.0e-6
	var first: CourseProgress.ProgressSample = samples[maxi(0, lo - 1)] if exact else samples[lo]
	var second: CourseProgress.ProgressSample = samples[lo] if exact else samples[lo + 1]
	var start := _expected_segment(first, second)
	if exact:
		return start
	var end := _expected_segment(samples[lo], samples[mini(samples.size() - 1, lo + 2)])
	return lerpf(start, end, (p_station - samples[lo].station_s) / (samples[lo + 1].station_s - samples[lo].station_s))


func _expected_segment(p_first: CourseProgress.ProgressSample, p_second: CourseProgress.ProgressSample) -> float:
	return p_first.forward.signed_angle_to(p_second.forward, Vector3.UP) / (p_second.station_s - p_first.station_s) * 100.0


func _case_replay(case: Dictionary) -> void:
	var a := Simulation.build(progress, Lab.participants(42), tuning, {"seed": 42, "difficulty": "racer", "laps": 1, "max_ticks": 6000})
	var b := Simulation.build(progress, Lab.participants(42), tuning, {"seed": 42, "difficulty": "racer", "laps": 1, "max_ticks": 6000})
	_check(case, bool(a["ok"]) and bool(b["ok"]), "simulation builds")
	if not bool(a.get("ok", false)) or not bool(b.get("ok", false)):
		return
	first = a["simulation"].run()
	var second: Dictionary = b["simulation"].run()
	_check(case, bool(first["ok"]) and bool(second["ok"]), "both seeded runs succeed")
	_check(case, first.get("digest") == second.get("digest"), "same seed has identical results/telemetry digest")
	_check(case, first.get("results") == second.get("results"), "same seed has identical results")
	_check(case, first.get("telemetry") == second.get("telemetry"), "same seed has identical telemetry")
	_check(case, not first.get("telemetry", []).is_empty(), "per-tick telemetry captured")


func _case_seeded_scenarios(case: Dictionary) -> void:
	var field_a := Lab.participants(42)
	var field_b := Lab.participants(43)
	_check(case, field_a == Lab.participants(42), "same seed reproduces participant scenario")
	_check(case, field_a != field_b, "different seeds produce different grid scenarios")
	var a := Simulation.build(progress, field_a, tuning, {"seed": 42, "difficulty": "racer", "laps": 1, "max_ticks": 6000})
	var b := Simulation.build(progress, field_b, tuning, {"seed": 43, "difficulty": "racer", "laps": 1, "max_ticks": 6000})
	_check(case, bool(a["ok"]) and bool(b["ok"]), "seeded scenario simulations build")
	if not bool(a.get("ok", false)) or not bool(b.get("ok", false)):
		return
	_check(case, a["simulation"].initial_state()["grid"] != b["simulation"].initial_state()["grid"], "different seeds change captured initial grid")
	var first: Dictionary = a["simulation"].run()
	var second: Dictionary = b["simulation"].run()
	_check(case, first.get("results") != second.get("results"), "different seeds change real race results")
	_check(case, first.get("telemetry") != second.get("telemetry"), "different seeds change real telemetry")


func _case_override_atomicity(case: Dictionary) -> void:
	var built := Simulation.build(progress, Lab.participants(42), tuning, {"seed": 42, "countdown_seconds": 3.0})
	_check(case, bool(built["ok"]), "override refusal simulation builds")
	if not bool(built.get("ok", false)):
		return
	var sim: RaceSimulation = built["simulation"]
	var id: String = sim.cars.keys()[0]
	var before := sim.state.snapshot()
	var initial := sim.initial_state()
	var overrides := {
		3: {id: {"throttle": 1.0}},
		4: {id: {"throttle": 1.0}},
		5: {id: {"throttle": NAN}},
	}
	var refused: Dictionary = sim.run(overrides)
	_check(case, not bool(refused.get("ok", true)), "invalid override after valid ticks is refused")
	_check(case, refused.get("code") == Simulation.Refusal.TICK_REFUSED, "override refusal retains stable refusal code")
	_check(case, sim.state.snapshot() == before, "override refusal leaves countdown and race ticks untouched")
	_check(case, sim.initial_state() == initial and sim.telemetry.is_empty(), "override refusal leaves capture and telemetry untouched")
	for car_id in sim.cars:
		var runtime: RaceSimulation.CarRuntime = sim.cars[car_id]
		_check(case, runtime.distance_m == sim._initial["grid"][car_id]["distance_m"] and runtime.planner.state.last_decision_tick == -1, "%s runtime is untouched after refusal" % car_id)
	var malformed: Dictionary = sim.run({8: {id: 7}})
	_check(case, not bool(malformed.get("ok", true)) and sim.state.snapshot() == before and sim.telemetry.is_empty(), "malformed override shape also refuses before mutation")


func _case_mechanical_gate(case: Dictionary) -> void:
	var passing := {"seeds": 100, "completed": 100, "deadlocks": 0, "finishers": 799, "finish_rate": 0.9975}
	_check(case, Lab.mechanical_pass(passing), "100% completion and 99.75% finishers passes mechanical gate")
	_check(case, Lab.mechanical_pass({"seeds": 100, "completed": 100, "deadlocks": 0, "finishers": 792, "finish_rate": 0.99}), "exactly 99% finishers passes mechanical gate")
	_check(case, not Lab.mechanical_pass({"seeds": 100, "completed": 0, "deadlocks": 100, "finishers": 0, "finish_rate": 0.0}), "zero completed races cannot pass")
	_check(case, not Lab.mechanical_pass({"seeds": 100, "completed": 100, "deadlocks": 0, "finishers": 0, "finish_rate": 0.0}), "zero finishers cannot pass")
	_check(case, not Lab.mechanical_pass({"seeds": 100, "completed": 100, "deadlocks": 0, "finishers": 791, "finish_rate": 0.98875}), "sub-99% finishers cannot pass")
	_check(case, not Lab.mechanical_pass({"seeds": 0, "completed": 0, "deadlocks": 0, "finishers": 0, "finish_rate": 1.0}), "empty batch cannot pass")


func _case_capture(case: Dictionary) -> void:
	var capture: Dictionary = first.get("initial_state", {})
	var restored := Simulation.restore_initial(capture, progress, tuning)
	_check(case, bool(restored["ok"]), "recorded initial state restores")
	if bool(restored.get("ok", false)):
		var replay: Dictionary = restored["simulation"].run()
		_check(case, replay.get("digest") == first.get("digest"), "capture replay digest is identical")
		_check(case, replay.get("results") == first.get("results"), "capture replay results are identical")


func _case_multi_lap(case: Dictionary) -> void:
	var built := Simulation.build(progress, Lab.participants(7), tuning, {"seed": 7, "difficulty": "expert", "laps": 1, "max_ticks": 6000})
	_check(case, bool(built["ok"]), "expert simulation builds")
	if not bool(built.get("ok", false)):
		return
	var result: Dictionary = built["simulation"].run()
	_check(case, result.get("completed", false), "expert race completes")
	_check(case, int(result.get("finish_count", 0)) == 8, "expert race has eight finishers")
	for entry in result.get("results", {}).get("entries", []):
		_check(case, entry["lap_times_us"].size() == 1, "%s has one validated lap time" % entry["participant_id"])


func _case_matrix(case: Dictionary) -> void:
	var batch := Lab.run_batch(progress, tuning, seeds)
	_check(case, bool(batch.get("ok", false)), "bounded matrix runs: %s" % batch.get("error", ""))
	summary["batch"] = batch
	if not bool(batch.get("ok", false)):
		return
	_check(case, bool(batch.get("mechanical_pass", false)), "bounded matrix meets mechanical thresholds")
	_check(case, batch["difficulties"].size() == 3, "three difficulties")
	for row in batch["difficulties"]:
		_check(case, int(row["seeds"]) == seeds, "%s seed count" % row["difficulty"])
		_check(case, int(row["completed"]) + int(row["deadlocks"]) == seeds, "%s completion accounting" % row["difficulty"])
		_check(case, int(row["completed"]) == seeds and int(row["deadlocks"]) == 0, "%s has zero deadlocks and all races completed" % row["difficulty"])
		_check(case, int(row["finishers"]) >= 1, "%s has at least one finisher" % row["difficulty"])
		_check(case, float(row["finish_rate"]) >= Lab.MIN_MECHANICAL_FINISH_RATE and float(row["finish_rate"]) <= 1.0, "%s meets 99%% mechanical finish rate" % row["difficulty"])
		_check(case, bool(row.get("mechanical_pass", false)), "%s mechanical gate passes" % row["difficulty"])


func _case(p_name: String, p_body: Callable) -> void:
	cases_run += 1
	var before_checks := checks_total
	var before_failures := checks_failed
	p_body.call({})
	var passed := checks_failed == before_failures
	if passed:
		cases_passed += 1
	var result := {"name": p_name, "pass": passed, "checks": checks_total - before_checks, "failures": checks_failed - before_failures}
	case_results.append(result)
	print("SEEDED_RACE_LAB_CASE ", JSON.stringify(result))


func _check(p_case: Dictionary, p_condition: bool, p_message: String) -> void:
	checks_total += 1
	if not p_condition:
		checks_failed += 1
		printerr("FAIL: ", p_message)


func _finish() -> void:
	summary = {
		"schema": "roadstorm.seeded_race_lab.summary.v1",
		"pass": checks_failed == 0 and cases_run == cases_passed,
		"cases": cases_run, "cases_passed": cases_passed,
		"checks": checks_total, "checks_failed": checks_failed,
		"case_results": case_results,
		"batch": summary.get("batch", {}),
	}
	print("SEEDED_RACE_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", checks_total, " CHECKS_FAILED=", checks_failed)
	quit(0 if bool(summary["pass"]) else 1)
