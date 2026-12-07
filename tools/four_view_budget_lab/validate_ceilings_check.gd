extends SceneTree
## ci-timeout: 120
## Headless regression check of RaceWorldBudgetCeilings (J53 round 1): the
## ceiling check must fail closed.
##
## For every layout of budget_ceilings.json it builds one synthetic lab
## result per frozen course that sits exactly at the frozen ceilings with the
## frozen run settings, and checks that this control passes. Each case then
## changes one thing, in the results or in a copy of the ceiling file, and
## the check must fail, naming the expected violation: a course missing from
## the run, a course the layout does not freeze, a metric missing from the
## file or the result, an unmeasured metric, design caps that differ from
## TECHNICAL_DESIGN, a missing run block, run settings that change what is
## measured (scene mode, shadows off, other shadow splits, ticks per frame, a
## tick cap, other cameras or rear-view panels, an unknown setting), a lap
## that a seat did not complete, max_ticks, another renderer, panel size or
## panel count, a result of another layout, a duplicate result, and a
## maximum one above its ceiling. It also checks the entry's planned-run
## comparison. Prints RACE_WORLD_BUDGET_CEILINGS_CHECK {...}; exits 1 on any
## failed check.

const Ceilings := preload("res://tools/four_view_budget_lab/race_world_budget_ceilings.gd")
const CASE_PATH := "user://race_world_budget_ceilings_case.json"

var _checks := 0
var _failures: Array[String] = []
var _cases := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var loaded := Ceilings.load_file(Ceilings.DEFAULT_PATH)
	_check(bool(loaded["ok"]), "frozen ceiling file: " + str(loaded.get("error", "")))
	if not bool(loaded["ok"]):
		_finish()
		return
	var frozen: Dictionary = loaded["ceilings"]
	for layout: String in RaceWorldBudgetLab.LAYOUTS:
		_check(frozen["layouts"].has(layout), "the frozen file has no %s layout" % layout)
		if frozen["layouts"].has(layout):
			_check_layout(frozen, layout)
	_check_planned_runs()
	_finish()


func _check_layout(p_frozen: Dictionary, p_layout: String) -> void:
	var courses: Array = (p_frozen["layouts"][p_layout]["courses"] as Dictionary).keys()
	courses.sort()
	_check(courses.size() == RaceWorldBudgetLab.COURSE_IDS.size(), "%s freezes %d courses, the lab has %d" % [p_layout, courses.size(), RaceWorldBudgetLab.COURSE_IDS.size()])
	var first := str(courses[0])
	var other_layout := "four_view_alt" if p_layout == "four_view" else "four_view"
	var unchanged := func(_c: Dictionary, _r: Array) -> void: pass
	_expect(p_frozen, p_layout, "control at the ceilings", unchanged, true, "")
	var drop_last := func(_c: Dictionary, r: Array) -> void: r.pop_back()
	_expect(p_frozen, p_layout, "a frozen course was not run", drop_last, false, "frozen for this layout but not measured")
	_expect(p_frozen, p_layout, "a course the layout does not freeze", _add_unfrozen_course, false, "no frozen ceiling for this course")
	var duplicate_first := func(_c: Dictionary, r: Array) -> void: r.append((r[0] as Dictionary).duplicate(true))
	_expect(p_frozen, p_layout, "a duplicate result", duplicate_first, false, "more than one result")
	var delete_ceiling := func(c: Dictionary, _r: Array) -> void: (c["layouts"][p_layout]["courses"][first] as Dictionary).erase("sum_shadow_triangles")
	_expect(p_frozen, p_layout, "a metric deleted from the file", delete_ceiling, false, "has no sum_shadow_triangles ceiling")
	var delete_maximum := func(_c: Dictionary, r: Array) -> void: (r[0]["maxima"] as Dictionary).erase("sum_draws")
	_expect(p_frozen, p_layout, "a metric missing from a result", delete_maximum, false, "sum_draws was not measured")
	var unmeasured := func(_c: Dictionary, r: Array) -> void: r[0]["maxima"]["max_view_draws"] = -1
	_expect(p_frozen, p_layout, "an unmeasured metric", unmeasured, false, "max_view_draws was not measured")
	var raise_cap := func(c: Dictionary, _r: Array) -> void: c["design_caps"][p_layout]["max_view_draws"] = 400
	_expect(p_frozen, p_layout, "a design cap raised in the file", raise_cap, false, "differ from TECHNICAL_DESIGN")
	var delete_cap := func(c: Dictionary, _r: Array) -> void: (c["design_caps"][p_layout] as Dictionary).erase("max_view_triangles")
	_expect(p_frozen, p_layout, "a design cap deleted from the file", delete_cap, false, "differ from TECHNICAL_DESIGN")
	var delete_run := func(c: Dictionary, _r: Array) -> void: (c["layouts"][p_layout] as Dictionary).erase("run")
	_expect(p_frozen, p_layout, "no run block in the file", delete_run, false, "no frozen run settings")
	var setting_cases := [
		["scene mode", "mode", "scene"], ["shadows off", "shadows_enabled", false], ["unpaired shadows", "shadow_pairs", false],
		["two shadow splits", "shadow_splits_override", 2], ["two ticks per frame", "ticks_per_frame", 2],
		["a tick cap", "max_ticks", 1500], ["hood cameras", "effective_camera_modes", ["hood", "hood", "hood", "hood"]],
		["other rear-view panels", "rear_seats", [1]], ["the Jolt backend", "backend", "jolt"],
	]
	for setting: Array in setting_cases:
		var change_setting := func(_c: Dictionary, r: Array) -> void: r[0]["settings"]["run"][setting[1]] = setting[2]
		_expect(p_frozen, p_layout, "run setting: " + str(setting[0]), change_setting, false, "run setting %s=" % setting[1])
	var unknown_setting := func(_c: Dictionary, r: Array) -> void: r[0]["settings"]["run"]["fog"] = true
	_expect(p_frozen, p_layout, "an unknown run setting", unknown_setting, false, "was not part of the frozen measurement")
	_expect(p_frozen, p_layout, "a truncated lap", _truncate_first, false, "no valid measurement")
	var max_ticks_pass := func(_c: Dictionary, r: Array) -> void: r[0]["race"]["finished_reason"] = "max_ticks"
	_expect(p_frozen, p_layout, "max_ticks reported as a pass", max_ticks_pass, false, "the lap ended by max_ticks")
	var seat_short := func(_c: Dictionary, r: Array) -> void: r[0]["race"]["seats"][-1]["completed_lap"] = false
	_expect(p_frozen, p_layout, "a seat that did not complete its lap", seat_short, false, "did not complete its lap")
	var other_renderer := func(_c: Dictionary, r: Array) -> void: r[0]["renderer"]["method"] = "forward_plus"
	_expect(p_frozen, p_layout, "another renderer", other_renderer, false, "measured with renderer forward_plus")
	var other_panel := func(_c: Dictionary, r: Array) -> void: r[0]["renderer"]["panel_sizes"][0] = [1117, 540]
	_expect(p_frozen, p_layout, "another panel size", other_panel, false, "measured on [1117, 540] panels")
	var extra_panel := func(_c: Dictionary, r: Array) -> void: (r[0]["renderer"]["panel_sizes"] as Array).append([1, 1])
	_expect(p_frozen, p_layout, "another panel count", extra_panel, false, "panels measured, the layout has")
	var other_case := func(_c: Dictionary, r: Array) -> void: r[0]["case"] = other_layout
	_expect(p_frozen, p_layout, "a result of another layout", other_case, false, "the result is for layout " + other_layout)
	for metric in Ceilings.REQUIRED_METRICS:
		var limit := int(p_frozen["layouts"][p_layout]["courses"][first][metric])
		var exceed := func(_c: Dictionary, r: Array) -> void: r[0]["maxima"][metric] = limit + 1
		_expect(p_frozen, p_layout, "%s one above its ceiling" % metric, exceed, false, "%s %d exceeds the frozen ceiling %d" % [metric, limit + 1, limit])

func _add_unfrozen_course(_ceilings: Dictionary, p_results: Array) -> void:
	var extra: Dictionary = (p_results[0] as Dictionary).duplicate(true)
	extra["course_id"] = "course.unfrozen"
	p_results.append(extra)


## What the lab reports for a lap cut off by max_ticks.
func _truncate_first(_ceilings: Dictionary, p_results: Array) -> void:
	p_results[0]["pass"] = false
	p_results[0]["diagnostic"] = "the lap ended by max_ticks at tick 1500; seat 0 did not complete its lap"


## Writes the (changed) ceiling file, runs the check and compares.
func _expect(p_frozen: Dictionary, p_layout: String, p_case: String, p_change: Callable, p_pass: bool, p_violation: String) -> void:
	_cases += 1
	var ceilings: Dictionary = p_frozen.duplicate(true)
	var results := _results(p_frozen, p_layout)
	p_change.call(ceilings, results)
	var file := FileAccess.open(CASE_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(ceilings))
	file.close()
	var check := Ceilings.check_results(CASE_PATH, p_layout, results)
	var violations: Array = check["violations"]
	_check(bool(check["pass"]) == p_pass, "%s %s: pass is %s, expected %s (%s)" % [p_layout, p_case, str(check["pass"]), str(p_pass), str(violations.slice(0, 2))])
	if p_violation.is_empty():
		_check(violations.is_empty(), "%s %s: unexpected violations %s" % [p_layout, p_case, str(violations.slice(0, 2))])
		return
	var named := false
	for violation: String in violations:
		named = named or violation.contains(p_violation)
	_check(named, "%s %s: no violation names \"%s\" (%s)" % [p_layout, p_case, p_violation, str(violations.slice(0, 2))])


## One synthetic result per frozen course, exactly at its ceilings, measured
## with the frozen run settings by a complete lap.
func _results(p_frozen: Dictionary, p_layout: String) -> Array:
	var entry: Dictionary = p_frozen["layouts"][p_layout]
	var players := int(RaceWorldBudgetLab.LAYOUTS[p_layout]["players"])
	var out: Array = []
	var courses: Array = (entry["courses"] as Dictionary).keys()
	courses.sort()
	for course: String in courses:
		var panels: Array = []
		var seats: Array = []
		for seat in players:
			panels.append((entry["panel_size"] as Array).duplicate())
			seats.append({"slot": seat, "completed_lap": true})
		out.append({
			"course_id": course, "case": p_layout, "pass": true, "diagnostic": "",
			"maxima": (entry["courses"][course] as Dictionary).duplicate(),
			"renderer": {"method": p_frozen["renderer"], "panel_sizes": panels},
			"settings": {"run": (entry["run"] as Dictionary).duplicate(true)},
			"race": {"finished_reason": "every_seat_lapped", "seats": seats},
		})
	return out


## The entry's pre-run refusal: a planned run equal to the frozen block
## passes (post-setup settings are not known yet), each changed option is
## named.
func _check_planned_runs() -> void:
	for layout: String in RaceWorldBudgetLab.LAYOUTS:
		var lab := RaceWorldBudgetLab.new()
		lab.apply_layout(layout)
		var planned := lab.run_settings()
		var differing := Ceilings.differing_run_settings(Ceilings.DEFAULT_PATH, layout, planned)
		_check(differing.is_empty(), "%s: the default planned run is refused: %s" % [layout, str(differing)])
		lab.shadows_enabled = false
		lab.shadow_splits = 2
		lab.max_ticks = 1500
		var keys: Array = Ceilings.differing_run_settings(Ceilings.DEFAULT_PATH, layout, lab.run_settings()).map(func(entry: Dictionary) -> String: return entry["key"])
		_check(keys == ["max_ticks", "shadow_pairs", "shadow_splits_override", "shadows_enabled"],
			"%s: a changed planned run names %s" % [layout, str(keys)])
	var missing := Ceilings.differing_run_settings("res://tools/four_view_budget_lab/no_such_file.json", "four_view", {})
	_check(missing.size() == 1 and str(missing[0]["key"]) == "ceilings", "a missing ceiling file refuses the run")


func _check(p_ok: bool, p_message: String) -> void:
	_checks += 1
	if not p_ok:
		_failures.append(p_message)


func _finish() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CASE_PATH))
	var passed := _failures.is_empty() and _checks > 0
	print("RACE_WORLD_BUDGET_CEILINGS_CHECK " + JSON.stringify({"cases": _cases, "checks": _checks, "failed": _failures.size(),
		"failures": _failures, "pass": passed}))
	quit(0 if passed else 1)
