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
	_case("deterministic_replay", _case_replay)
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


func _case_replay(case: Dictionary) -> void:
	var a := Simulation.build(progress, Lab.participants(), tuning, {"seed": 42, "difficulty": "racer", "laps": 1, "max_ticks": 6000})
	var b := Simulation.build(progress, Lab.participants(), tuning, {"seed": 42, "difficulty": "racer", "laps": 1, "max_ticks": 6000})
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
	var changed := Simulation.build(progress, Lab.participants(), tuning, {"seed": 43, "difficulty": "racer", "laps": 1, "max_ticks": 6000})
	_check(case, bool(changed["ok"]), "different-seed control builds")
	if bool(changed.get("ok", false)):
		var other: Dictionary = changed["simulation"].run()
		_check(case, other.get("digest") != first.get("digest"), "different seed changes digest")


func _case_capture(case: Dictionary) -> void:
	var capture: Dictionary = first.get("initial_state", {})
	var restored := Simulation.restore_initial(capture, progress, tuning)
	_check(case, bool(restored["ok"]), "recorded initial state restores")
	if bool(restored.get("ok", false)):
		var replay: Dictionary = restored["simulation"].run()
		_check(case, replay.get("digest") == first.get("digest"), "capture replay digest is identical")
		_check(case, replay.get("results") == first.get("results"), "capture replay results are identical")


func _case_multi_lap(case: Dictionary) -> void:
	var built := Simulation.build(progress, Lab.participants(), tuning, {"seed": 7, "difficulty": "expert", "laps": 1, "max_ticks": 6000})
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
	_check(case, batch["difficulties"].size() == 3, "three difficulties")
	for row in batch["difficulties"]:
		_check(case, int(row["seeds"]) == seeds, "%s seed count" % row["difficulty"])
		_check(case, int(row["completed"]) + int(row["deadlocks"]) == seeds, "%s completion accounting" % row["difficulty"])
		_check(case, float(row["finish_rate"]) >= 0.0 and float(row["finish_rate"]) <= 1.0, "%s finish rate bounds" % row["difficulty"])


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
