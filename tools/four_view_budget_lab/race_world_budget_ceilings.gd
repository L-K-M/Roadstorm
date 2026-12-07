extends RefCounted
## Frozen four-view rendering ceilings (PLAN M3.5) and their check.
##
## `budget_ceilings.json` holds, per layout (`RaceWorldBudgetLab.LAYOUTS`):
## the run settings the ceilings were measured with (`run`), the panel size,
## and per course the highest value each frame metric may reach in a measured
## RaceWorld lap. The design caps from docs/TECHNICAL_DESIGN.md are constants
## here; the file repeats them and must agree. Counts are renderer-specific:
## a result from another rendering method than the file's is a violation.
##
## A check judges one whole layout and fails closed. It is a violation when:
## - the file lacks the layout, its run block or panel size, a course entry
##   lacks one of REQUIRED_METRICS, or its design caps differ from DESIGN_CAPS;
## - a course the layout freezes has no result, a result is for a course the
##   layout does not freeze, or a result belongs to another layout;
## - a result did not pass (a seat did not complete its lap, the lap hit
##   max_ticks, frames went unpaired, setup failed) or lacks a metric;
## - a result was measured with run settings other than the frozen ones, or
##   on panels of another size or count;
## - a measured maximum exceeds its frozen ceiling or a design cap.

const SCHEMA := "roadstorm.race_world_budget.ceilings.v1"
const DEFAULT_PATH := "res://tools/four_view_budget_lab/budget_ceilings.json"
## Every frozen course entry must carry these, and every result must
## measure them. Deleting one from the file is a violation, not a pass.
const REQUIRED_METRICS: Array[String] = [
	"sum_draws", "sum_triangles", "max_view_draws", "max_view_triangles",
	"sum_draws_with_shadows", "max_view_draws_with_shadows", "sum_shadow_triangles", "sum_canvas_draws",
]
## docs/TECHNICAL_DESIGN.md "Rendering budget": 350k visible triangles and
## 250 draw calls per view; 900k and 650 aggregated over four views. Shadow
## work and overdraw are recorded separately, so the caps apply to the main
## pass. Keyed by seat count.
const DESIGN_CAPS := {
	4: {"sum_draws": 650, "sum_triangles": 900000, "max_view_draws": 250, "max_view_triangles": 350000},
	1: {"max_view_draws": 250, "max_view_triangles": 350000},
}
## Run settings that exist only after RaceWorld setup; a planned run cannot
## state them, so the pre-run comparison skips them.
const POST_SETUP_SETTINGS: Array[String] = ["effective_camera_modes", "backend", "cosmetic_debris_enabled"]


static func load_file(p_path: String) -> Dictionary:
	if not FileAccess.file_exists(p_path):
		return {"ok": false, "error": "ceiling file not found: " + p_path}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p_path))
	if not parsed is Dictionary or str(parsed.get("schema", "")) != SCHEMA:
		return {"ok": false, "error": "ceiling file is not " + SCHEMA}
	for key in ["renderer", "design_caps", "layouts"]:
		if not parsed.has(key):
			return {"ok": false, "error": "ceiling file lacks " + key}
	return {"ok": true, "ceilings": parsed}


## The frozen layout entry and any errors. A usable entry has a run block, a
## panel size, at least one course and every REQUIRED_METRIC per course, and
## the file's design caps for it equal DESIGN_CAPS.
static func frozen_layout(p_ceilings: Dictionary, p_layout: String) -> Dictionary:
	var layouts: Dictionary = p_ceilings["layouts"]
	if not RaceWorldBudgetLab.LAYOUTS.has(p_layout):
		return {"ok": false, "errors": ["%s is not a lab layout" % p_layout]}
	if not layouts.get(p_layout) is Dictionary:
		return {"ok": false, "errors": ["the ceiling file has no %s layout" % p_layout]}
	var entry: Dictionary = layouts[p_layout]
	var errors: Array[String] = []
	if not entry.get("run") is Dictionary or (entry["run"] as Dictionary).is_empty():
		errors.append("%s: the ceiling file has no frozen run settings" % p_layout)
	if not entry.get("panel_size") is Array or (entry["panel_size"] as Array).size() != 2:
		errors.append("%s: the ceiling file has no panel size" % p_layout)
	if not entry.get("courses") is Dictionary or (entry["courses"] as Dictionary).is_empty():
		errors.append("%s: the ceiling file freezes no course" % p_layout)
	else:
		for course: String in entry["courses"]:
			for metric in REQUIRED_METRICS:
				if not (entry["courses"][course] as Dictionary).has(metric):
					errors.append("%s %s: the ceiling file has no %s ceiling" % [course, p_layout, metric])
	var players := int(RaceWorldBudgetLab.LAYOUTS[p_layout]["players"])
	var file_caps: Variant = (p_ceilings["design_caps"] as Dictionary).get(p_layout)
	if not file_caps is Dictionary or _canonical(file_caps) != _canonical(DESIGN_CAPS[players]):
		errors.append("%s: the file's design caps %s differ from TECHNICAL_DESIGN's %s" % [p_layout, str(file_caps), str(DESIGN_CAPS[players])])
	return {"ok": errors.is_empty(), "errors": errors, "entry": entry}


## Settings of a run that differ from the layout's frozen run block, as
## [{key, message}]. `p_planned` true skips POST_SETUP_SETTINGS that a
## planned run cannot know yet. A file or layout that cannot be used is
## reported as one entry with key "ceilings".
static func differing_run_settings(p_path: String, p_layout: String, p_settings: Dictionary, p_planned: bool = true) -> Array[Dictionary]:
	var loaded := load_file(p_path)
	if not bool(loaded["ok"]):
		return [{"key": "ceilings", "message": str(loaded["error"])}]
	var frozen := frozen_layout(loaded["ceilings"], p_layout)
	if not bool(frozen["ok"]):
		return [{"key": "ceilings", "message": "; ".join(frozen["errors"])}]
	return compare_run(frozen["entry"]["run"], p_settings, p_planned)


## Compares run settings key by key, in both directions: a setting the
## frozen block lacks is as much a difference as one with another value.
static func compare_run(p_frozen: Dictionary, p_settings: Dictionary, p_planned: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var keys: Array = p_frozen.keys()
	for key: String in p_settings:
		if not keys.has(key):
			keys.append(key)
	keys.sort()
	for key: String in keys:
		if p_planned and POST_SETUP_SETTINGS.has(key) and not p_settings.has(key):
			continue
		if not p_frozen.has(key):
			out.append({"key": key, "message": "run setting %s=%s was not part of the frozen measurement" % [key, _canonical(p_settings[key])]})
		elif not p_settings.has(key):
			out.append({"key": key, "message": "run setting %s is missing; the frozen measurement used %s" % [key, _canonical(p_frozen[key])]})
		elif _canonical(p_settings[key]) != _canonical(p_frozen[key]):
			out.append({"key": key, "message": "run setting %s=%s changes what is measured; the ceilings were frozen with %s"
				% [key, _canonical(p_settings[key]), _canonical(p_frozen[key])]})
	return out


## Judges lab results (RaceWorldBudgetLab.result()) of one layout against a
## ceiling file. Every course the layout freezes must be among the results.
static func check_results(p_path: String, p_layout: String, p_results: Array) -> Dictionary:
	var out := {"checked": 0, "courses": 0, "layout": p_layout, "pass": false, "path": p_path, "violations": []}
	var violations: Array[String] = []
	var loaded := load_file(p_path)
	if not bool(loaded["ok"]):
		violations.append(str(loaded["error"]))
		out["violations"] = violations
		return out
	var ceilings: Dictionary = loaded["ceilings"]
	var frozen := frozen_layout(ceilings, p_layout)
	violations.append_array(frozen["errors"])
	if not bool(frozen["ok"]):
		out["violations"] = violations
		return out
	var frozen_courses: Dictionary = frozen["entry"]["courses"]
	var by_course := {}
	for result: Dictionary in p_results:
		var course := str(result.get("course_id", "?"))
		if by_course.has(course):
			violations.append("%s %s: more than one result" % [course, p_layout])
			continue
		by_course[course] = result
		if not frozen_courses.has(course):
			violations.append("%s %s: no frozen ceiling for this course" % [course, p_layout])
	var checked := 0
	var courses_passed := 0
	var course_ids: Array = frozen_courses.keys()
	course_ids.sort()
	for course: String in course_ids:
		if not by_course.has(course):
			violations.append("%s %s: frozen for this layout but not measured by the run" % [course, p_layout])
			continue
		var outcome := check_one(ceilings, p_layout, by_course[course])
		checked += int(outcome["checked"])
		violations.append_array(outcome["violations"])
		if (outcome["violations"] as Array).is_empty():
			courses_passed += 1
	out["checked"] = checked
	out["courses"] = courses_passed
	out["violations"] = violations
	out["pass"] = violations.is_empty() and checked > 0 and courses_passed == course_ids.size()
	return out


static func check_one(p_ceilings: Dictionary, p_layout: String, p_result: Dictionary) -> Dictionary:
	var violations: Array[String] = []
	var checked := 0
	var course := str(p_result.get("course_id", ""))
	var label := "%s %s" % [course, p_layout]
	if str(p_result.get("case", "")) != p_layout:
		violations.append("%s: the result is for layout %s" % [label, str(p_result.get("case", ""))])
		return {"checked": 0, "violations": violations}
	if not bool(p_result.get("pass", false)) or not p_result.get("maxima") is Dictionary:
		violations.append("%s: no valid measurement (%s)" % [label, str(p_result.get("diagnostic", ""))])
		return {"checked": 0, "violations": violations}
	var method := str(p_result.get("renderer", {}).get("method", ""))
	if method != str(p_ceilings["renderer"]):
		violations.append("%s: measured with renderer %s, ceilings are for %s" % [label, method, p_ceilings["renderer"]])
		return {"checked": 0, "violations": violations}
	var entry: Dictionary = p_ceilings["layouts"][p_layout]
	# Counts depend on the panel size (a wider panel sees more), so a run on
	# other panels is not comparable with the frozen values.
	var expected_panel: Array = entry["panel_size"]
	var panels: Array = p_result.get("renderer", {}).get("panel_sizes", [])
	var players := int(RaceWorldBudgetLab.LAYOUTS[p_layout]["players"])
	if panels.size() != players:
		violations.append("%s: %d panels measured, the layout has %d" % [label, panels.size(), players])
	for panel: Array in panels:
		if panel.size() != 2 or int(panel[0]) != int(expected_panel[0]) or int(panel[1]) != int(expected_panel[1]):
			violations.append("%s: measured on %s panels, ceilings are for %s (run fullscreen on a 1920x1080 display)"
				% [label, str(panel), str(expected_panel)])
			break
	for difference: Dictionary in compare_run(entry["run"], p_result.get("settings", {}).get("run", {}), false):
		violations.append("%s: %s" % [label, str(difference["message"])])
	# The lab already fails such a run; a result from elsewhere is judged too.
	var race: Dictionary = p_result.get("race", {})
	if str(race.get("finished_reason", "")) != "every_seat_lapped":
		violations.append("%s: the lap ended by %s, not with every seat lapped" % [label, str(race.get("finished_reason", "none"))])
	var seats: Array = race.get("seats", [])
	if seats.size() != players:
		violations.append("%s: %d seats reported, the layout has %d" % [label, seats.size(), players])
	for seat: Dictionary in seats:
		if not bool(seat.get("completed_lap", false)):
			violations.append("%s: seat %s did not complete its lap" % [label, str(seat.get("slot", "?"))])
	if not violations.is_empty():
		return {"checked": 0, "violations": violations}
	var maxima: Dictionary = p_result["maxima"]
	var limits: Dictionary = entry["courses"][course]
	for metric in REQUIRED_METRICS:
		# -1 marks a figure the run could not separate (unpaired frames).
		if not maxima.has(metric) or int(maxima[metric]) < 0:
			violations.append("%s: %s was not measured" % [label, metric])
			continue
		checked += 1
		if int(maxima[metric]) > int(limits[metric]):
			violations.append("%s: %s %d exceeds the frozen ceiling %d" % [label, metric, int(maxima[metric]), int(limits[metric])])
	var caps: Dictionary = DESIGN_CAPS[players]
	for metric: String in caps:
		if not maxima.has(metric) or int(maxima[metric]) < 0:
			violations.append("%s: design-cap metric %s was not measured" % [label, metric])
			continue
		checked += 1
		if int(maxima[metric]) > int(caps[metric]):
			violations.append("%s: %s %d exceeds the design cap %d" % [label, metric, int(maxima[metric]), int(caps[metric])])
	return {"checked": checked, "violations": violations}


## One text form for values that went through JSON (numbers become floats).
static func _canonical(p_value: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(p_value)), "", true)
