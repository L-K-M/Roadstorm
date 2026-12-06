extends SceneTree
## Race start laboratory (wave-1 J01). Entry point:
##   godot --headless --fixed-fps 60 --path <frozen source> \
##     --script res://tools/race_start_lab/validate_race_start_lab.gd
##
## Covers the six catalog courses (closed loops, RaceWorld construction) and
## the committed 1 km open Riviera slice. Per course: the grid, 600 running
## ticks after GO with the Classic AI ("classic", no overrides) and a scripted
## full-throttle lab driver ("lab"), both continued to the finish for finish
## ticks; an all-idle field; and a pole car stopped in segment 0. The wrong-way
## frame runs on each catalog course facing all four cardinal directions, and
## curvature units run on synthetic 100 m and 1 km arcs. Prints
## RACE_START_LAB_CASE per case, RACE_START_LAB_SUMMARY and CHECKS_TOTAL.

const Lab := preload("res://tools/race_start_lab/race_start_lab.gd")
const Planner := preload("res://src/race/classic_planner.gd")

const ARC_RADIUS_M := 100.0
const SWEEPER_RADIUS_M := 1000.0
const CURVATURE_RELATIVE_TOLERANCE := 0.02
## Observation schema `road_curvature_scale_m`: feature 17 is curvature x 100 m.
const FEATURE_CURVATURE_SCALE_M := 100.0

var checks_total := 0
var checks_failed := 0
var case_results: Array = []
var measurements := {}
var tuning := {}
var courses: Array = []


func _initialize() -> void:
	var loaded_tuning := Lab.load_tuning()
	var catalog := Lab.load_catalog_courses()
	var open_slice := Lab.load_open_slice()
	_case("committed_inputs", func(case: Dictionary) -> void:
		_check(case, bool(loaded_tuning.get("ok", false)), "starter recipes resolve: %s" % loaded_tuning.get("error", ""))
		_check(case, bool(catalog.get("ok", false)), "catalog courses build like RaceWorld: %s" % catalog.get("error", ""))
		_check(case, bool(catalog.get("ok", false)) and catalog["courses"].size() == 6, "six catalog courses")
		_check(case, bool(open_slice.get("ok", false)), "open 1 km slice builds: %s" % open_slice.get("error", ""))
	)
	if not bool(loaded_tuning.get("ok", false)) or not bool(catalog.get("ok", false)) or not bool(open_slice.get("ok", false)):
		_finish()
		return
	tuning = loaded_tuning["tuning"]
	courses = catalog["courses"].duplicate()
	_case("course_topology", func(case: Dictionary) -> void:
		for course in courses:
			_check(case, bool(course["progress"].closed), "%s is a closed loop" % course["course_id"])
		_check(case, not bool(open_slice["progress"].closed), "open slice is an open table")
	)
	courses.append(open_slice)
	for course in courses:
		var course_id := str(course["course_id"])
		var progress: CourseProgress.Progress = course["progress"]
		_case("start_%s" % course_id, func(case: Dictionary) -> void: _case_start(case, course_id, progress))
		_case("idle_recovery_%s" % course_id, func(case: Dictionary) -> void: _case_idle(case, course_id, progress))
		_case("segment0_stop_%s" % course_id, func(case: Dictionary) -> void: _case_segment0(case, course_id, progress))
	for course in catalog["courses"]:
		var course_id := str(course["course_id"])
		var progress: CourseProgress.Progress = course["progress"]
		_case("wrong_way_%s" % course_id, func(case: Dictionary) -> void: _case_wrong_way(case, course_id, progress))
	_case("curvature_units", _case_curvature)
	_finish()


## Grid layout, then the Classic AI and the lab driver for 600 running ticks
## after GO and on to the finish.
func _case_start(p_case: Dictionary, p_course_id: String, p_progress: CourseProgress.Progress) -> void:
	var course_measure := {}
	for driver in [Lab.Driver.CLASSIC, Lab.Driver.LAB]:
		var name: String = Lab.DRIVER_NAMES[driver]
		var report := Lab.run_field(p_progress, tuning, driver, true)
		_check(p_case, bool(report.get("ok", false)), "%s %s run completes: %s" % [p_course_id, name, report.get("error", "")])
		if not bool(report.get("ok", false)):
			continue
		var label := "%s %s" % [p_course_id, name]
		_check(p_case, report["grid_coincident"].is_empty(), "%s grid stations and laterals are distinct: %s" % [label, report["grid_coincident"]])
		_check(p_case, report["grid_ahead_of_line"].is_empty(), "%s every grid slot is behind the start line: %s" % [label, report["grid_ahead_of_line"]])
		_check(p_case, report["countdown_moved"].is_empty(), "%s countdown leaves the grid in place: %s" % [label, report["countdown_moved"]])
		_check(p_case, report["first_tick_jumps"].is_empty(), "%s first tick after GO moves no car more than %.1f m: %s" % [label, Lab.MAX_TICK_STEP_M, report["first_tick_jumps"]])
		_check(p_case, report["first_tick_coincident"].is_empty(), "%s grid stations and laterals stay distinct after GO: %s" % [label, report["first_tick_coincident"]])
		_check(p_case, int(report["recoveries_in_window"]) == 0, "%s zero recoveries in %d running ticks (got %d: %s)" % [label, Lab.RUNNING_TICKS, report["recoveries_in_window"], _event_summary(report["recovery_events"])])
		_check(p_case, report["continuity"].is_empty(), "%s route position is continuous every tick: %s" % [label, report["continuity"]])
		_check(p_case, int(report["running_ticks"]) >= Lab.RUNNING_TICKS, "%s ran at least %d ticks after GO" % [label, Lab.RUNNING_TICKS])
		_check(p_case, bool(report.get("finished_race", false)), "%s race reaches its end" % label)
		_check(p_case, int(report["finish_count"]) == Lab.FIELD_SIZE, "%s all eight cars finish (got %d)" % [label, report["finish_count"]])
		# A shared finish tick is legal: RaceState ranks same-tick finishers by
		# laps, next gate, progress and participant ID, never as a shared place,
		# and tools/race_state_lab checks those exact tie groups. Which cars tie
		# depends on floating-point detail that differs between hosts (hosted
		# Linux x86-64 tied two Canyon AI at tick 6491 where macOS arm64 did
		# not), so shared ticks are recorded, not failed.
		var shared := Lab.unique_finish_violations(report["finish_ticks"])
		course_measure[name] = {
			"shared_finish_ticks": shared,
			"recoveries_in_window": report["recoveries_in_window"],
			"recoveries_total": report["recovery_events"].size(),
			"running_ticks": report["running_ticks"], "finish_count": report["finish_count"],
			"finish_ticks": report["finish_ticks"], "results_digest": report["results_digest"],
		}
	measurements[p_course_id] = measurements.get(p_course_id, {})
	measurements[p_course_id]["start"] = course_measure


## All eight cars idle from GO: each becomes stuck on the grid, which is the
## approach to gate 1 (segment 0), and must recover in place or behind.
func _case_idle(p_case: Dictionary, p_course_id: String, p_progress: CourseProgress.Progress) -> void:
	var report := Lab.run_field(p_progress, tuning, Lab.Driver.IDLE, false)
	_check(p_case, bool(report.get("ok", false)), "%s idle run completes: %s" % [p_course_id, report.get("error", "")])
	if not bool(report.get("ok", false)):
		return
	var recovered := {}
	var problems: Array = []
	var segment0 := true
	for event in report["recovery_events"]:
		recovered[event["id"]] = true
		segment0 = segment0 and int(event["next_gate"]) == 1
		problems.append_array(Lab.recovery_violations(event))
	_check(p_case, recovered.size() == Lab.FIELD_SIZE, "%s every idle car is recovered within %d ticks (got %d)" % [p_course_id, Lab.RUNNING_TICKS, recovered.size()])
	_check(p_case, segment0, "%s idle recoveries happen in segment 0" % p_course_id)
	_check(p_case, problems.is_empty(), "%s idle recoveries are at or behind the car and keep neighbour gaps within %.1f m: %s" % [p_course_id, Lab.GAP_TOLERANCE_M, problems.slice(0, 6)])
	_check(p_case, report["running_coincident"].is_empty(), "%s idle grid stations and laterals stay distinct: %s" % [p_course_id, report["running_coincident"].slice(0, 4)])
	_check(p_case, report["continuity"].is_empty(), "%s idle route positions never jump: %s" % [p_course_id, report["continuity"]])
	measurements[p_course_id] = measurements.get(p_course_id, {})
	measurements[p_course_id]["idle"] = {"recoveries": report["recovery_events"].size(), "first_recovery_tick": report["recovery_events"][0]["tick"] if not report["recovery_events"].is_empty() else -1}


## The pole car drives past the line, stops short of gate 1 and is declared
## stuck there.
func _case_segment0(p_case: Dictionary, p_course_id: String, p_progress: CourseProgress.Progress) -> void:
	var report := Lab.run_segment0_stop(p_progress, tuning)
	_check(p_case, bool(report.get("ok", false)), "%s segment-0 stop run completes: %s" % [p_course_id, report.get("error", "")])
	if not bool(report.get("ok", false)):
		return
	_check(p_case, not report["stopper_events"].is_empty(), "%s stopped pole car is recovered within %d ticks" % [p_course_id, Lab.STOP_TICK_LIMIT])
	if report["stopper_events"].is_empty():
		return
	var event: Dictionary = report["stopper_events"][0]
	var pre := float(event["pre_route"])
	_check(p_case, int(event["next_gate"]) == 1 and pre > 0.0 and pre < float(report["first_gate_station_m"]), "%s stop is past the line and short of gate 1 (route %.2f m, gate 1 at %.1f m)" % [p_course_id, pre, report["first_gate_station_m"]])
	var problems: Array = []
	for each in report["events"]:
		problems.append_array(Lab.recovery_violations(each))
	_check(p_case, problems.is_empty(), "%s segment-0 recoveries are at or behind and keep neighbour gaps: %s" % [p_course_id, problems.slice(0, 6)])
	measurements[p_course_id] = measurements.get(p_course_id, {})
	measurements[p_course_id]["segment0_stop"] = {"pre_route_m": pre, "post_route_m": event["post_route"], "tick": event["tick"]}


func _case_wrong_way(p_case: Dictionary, p_course_id: String, p_progress: CourseProgress.Progress) -> void:
	var stations := Lab.cardinal_stations(p_progress)
	var measure := {}
	for name in Lab.CARDINALS:
		var entry: Dictionary = stations[name]
		var label := "%s %s" % [p_course_id, name]
		_check(p_case, float(entry["alignment"]) >= Lab.WRONG_WAY_MIN_ALIGNMENT, "%s has a section facing the direction (alignment %.3f)" % [label, entry["alignment"]])
		if float(entry["alignment"]) < Lab.WRONG_WAY_MIN_ALIGNMENT:
			continue
		var reversed := Lab.probe_wrong_way(p_progress, tuning, float(entry["station"]), true)
		var forward := Lab.probe_wrong_way(p_progress, tuning, float(entry["station"]), false)
		_check(p_case, bool(reversed.get("ok", false)) and bool(forward.get("ok", false)), "%s probes run" % label)
		if not bool(reversed.get("ok", false)) or not bool(forward.get("ok", false)):
			continue
		_check(p_case, int(reversed["first_wrong_way_tick"]) > 0, "%s reversing raises wrong_way at station %.1f" % [label, entry["station"]])
		_check(p_case, int(reversed["gates_accepted"]) == 0 and not bool(reversed["race_finished"]), "%s reversing accepts no gate (accepted %d, race finished %s)" % [label, reversed["gates_accepted"], reversed["race_finished"]])
		_check(p_case, int(forward["ticks"]) == Lab.WRONG_WAY_TICK_LIMIT and int(reversed["ticks"]) == Lab.WRONG_WAY_TICK_LIMIT, "%s probes run the full %d ticks" % [label, Lab.WRONG_WAY_TICK_LIMIT])
		_check(p_case, int(forward["first_wrong_way_tick"]) < 0, "%s driving the route direction never raises wrong_way" % label)
		_check(p_case, int(reversed["recoveries"]) == 0 and int(forward["recoveries"]) == 0, "%s probes cause no recovery" % label)
		measure[name] = {"station": entry["station"], "alignment": entry["alignment"], "first_wrong_way_tick": reversed["first_wrong_way_tick"]}
	measurements[p_course_id] = measurements.get(p_course_id, {})
	measurements[p_course_id]["wrong_way"] = measure


func _case_curvature(p_case: Dictionary) -> void:
	var arc := Lab.build_arc(ARC_RADIUS_M)
	var sweeper := Lab.build_arc(SWEEPER_RADIUS_M)
	_check(p_case, bool(arc.get("ok", false)) and bool(sweeper.get("ok", false)), "synthetic arcs build: %s %s" % [arc.get("error", ""), sweeper.get("error", "")])
	if not bool(arc.get("ok", false)) or not bool(sweeper.get("ok", false)):
		return
	var tight := Lab.probe_curvature(arc["progress"], tuning)
	var wide := Lab.probe_curvature(sweeper["progress"], tuning)
	_check(p_case, bool(tight.get("ok", false)) and bool(wide.get("ok", false)), "curvature probes run")
	if not bool(tight.get("ok", false)) or not bool(wide.get("ok", false)):
		return
	var expected := 1.0 / ARC_RADIUS_M
	_check(p_case, _near(absf(float(tight["direct_1_per_m"])), expected), "100 m radius direct observation is about 0.01 1/m (got %.6f)" % tight["direct_1_per_m"])
	_check(p_case, _near(absf(float(tight["decoded_1_per_m"])), expected), "100 m radius feature path decodes to about 0.01 1/m (got %.6f)" % tight["decoded_1_per_m"])
	_check(p_case, signf(float(tight["direct_1_per_m"])) == signf(float(tight["decoded_1_per_m"])), "direct and feature paths agree in sign")
	_check(p_case, _near(absf(float(tight["feature_17"])), expected * FEATURE_CURVATURE_SCALE_M), "_curvature_at keeps the feature unit, signed curvature x 100 m (got %.6f)" % tight["feature_17"])
	var sweep_expected := 1.0 / SWEEPER_RADIUS_M
	_check(p_case, _near(absf(float(wide["direct_1_per_m"])), sweep_expected), "1 km sweeper direct observation is about 0.001 1/m (got %.6f)" % wide["direct_1_per_m"])
	_check(p_case, _near(absf(float(wide["decoded_1_per_m"])), sweep_expected), "1 km sweeper feature path decodes to about 0.001 1/m (got %.6f)" % wide["decoded_1_per_m"])
	var pace_scale := Planner.PersonalityProfile.preset(Planner.Personality.BALANCED).pace_scale
	var floor_pace := 0.85 * Planner.CORNER_PACE_MIN * pace_scale
	_check(p_case, bool(wide["plan_accepted"]) and str(wide["decision"]) == "follow_line", "1 km sweeper plan follows the line (%s)" % wide["decision"])
	_check(p_case, float(wide["pace_norm"]) > floor_pace + 0.1, "1 km sweeper does not hit CORNER_PACE_MIN (pace %.4f, floor %.4f)" % [wide["pace_norm"], floor_pace])
	measurements["curvature"] = {"arc_100m": tight, "sweeper_1000m": wide, "corner_floor_pace": floor_pace}


func _near(p_value: float, p_expected: float) -> bool:
	return absf(p_value - p_expected) <= absf(p_expected) * CURVATURE_RELATIVE_TOLERANCE


func _event_summary(p_events: Array) -> Array:
	var out: Array = []
	for event in p_events.slice(0, 4):
		out.append("%s@%d %.2f->%.2f" % [event["id"], event["tick"], event["pre_route"], event["post_route"]])
	return out


func _case(p_name: String, p_body: Callable) -> void:
	var case := {"failures": 0, "checks": 0}
	var before_total := checks_total
	var before_failed := checks_failed
	p_body.call(case)
	var result := {"name": p_name, "pass": checks_failed == before_failed, "checks": checks_total - before_total, "failures": checks_failed - before_failed}
	case_results.append(result)
	print("RACE_START_LAB_CASE ", JSON.stringify(result))


func _check(_p_case: Dictionary, p_condition: bool, p_message: String) -> void:
	checks_total += 1
	if not p_condition:
		checks_failed += 1
		printerr("FAIL: ", p_message)


func _finish() -> void:
	var cases_passed := 0
	for result in case_results:
		if bool(result["pass"]):
			cases_passed += 1
	var summary := {
		"schema": "roadstorm.race_start_lab.summary.v1",
		"pass": checks_failed == 0 and checks_total > 0 and cases_passed == case_results.size(),
		"cases": case_results.size(), "cases_passed": cases_passed,
		"checks": checks_total, "checks_failed": checks_failed,
		"case_results": case_results, "measurements": measurements,
	}
	print("RACE_START_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", checks_total, " CHECKS_FAILED=", checks_failed)
	quit(0 if bool(summary["pass"]) else 1)
