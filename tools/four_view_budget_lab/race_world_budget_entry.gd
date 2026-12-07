extends SceneTree
## Windowed entry point of the RaceWorld four-view budget lab (PLAN M3.5).
##
## godot --path <project> --rendering-method gl_compatibility --fullscreen \
##   --audio-driver Dummy --disable-vsync \
##   --script res://tools/four_view_budget_lab/race_world_budget_entry.gd -- [options]
##
## Options:
##   --courses=all|<id>[,<id>...]   courses, each built and freed in turn
##   --layout=four_view|four_view_alt|one_view
##                                   seats, camera modes and rear-view seats
##                                   (RaceWorldBudgetLab.LAYOUTS)
##   --players=4|1                   shorthand for four_view or one_view
##   --mode=lap|scene                lap sweep, or one frozen scene
##   --tpf=N                         lap: committed ticks per rendered frame (0 = real pace)
##   --max-ticks=N                   lap: tick cap per course
##   --scene-tick=N                  scene: tick to replay to and freeze
##   --frames=N                      scene: measured frames after warm-up
##   --shadows=paired|on|off         paired (default) also draws every pinned lap
##                                   state, or a second scene block, without the
##                                   sun's shadows; on: shadows only; off: none
##   --shadow-splits=1|2|4           experiment: override the sun's split count
##   --camera-modes=chase,chase,...  experiment: override the layout's per-seat cameras
##   --rear-seats=2,3                experiment: override the layout's rear-view panels
##   --output-dir=DIR                result JSON, per-frame JSONL and captures
##   --ceilings=PATH                 judge the lap maxima against a ceiling file
##   --no-overdraw                   skip the overdraw debug probe in scene mode
##
## Prints one `RACE_WORLD_BUDGET_COURSE {...}` line per course and a final
## `RACE_WORLD_BUDGET_RESULT {...}` summary. The process exits 1 when a course
## did not produce a valid measurement (for example a seat did not complete
## its lap), and with a headless run.
##
## With --ceilings the run is judged against the layout's frozen ceilings
## (RaceWorldBudgetCeilings). Before anything is built, the planned run
## settings are compared with the layout's frozen `run` block: a run whose
## options change what is measured (scene mode, shadows on or off, a shadow
## split override, other cameras, ticks per frame, a tick cap, ...) is
## refused with exit 1 and nothing is measured. This refusal needs no
## renderer, so it is also checked headless. After the run, every course the
## layout freezes must have passed and stayed within its ceilings; any
## violation exits 1.

const Ceilings := preload("res://tools/four_view_budget_lab/race_world_budget_ceilings.gd")

var _options := {
	"courses": "all", "layout": "", "players": 0, "mode": "lap", "tpf": 3, "max_ticks": RaceWorldBudgetLab.DEFAULT_MAX_TICKS,
	"scene_tick": -1, "frames": RaceWorldBudgetLab.DEFAULT_SCENE_FRAMES, "shadows": "paired",
	"camera_modes": [], "rear_seats": [], "output_dir": "", "ceilings": "", "overdraw": true, "shadow_splits": 0,
}
## Options given on the command line that override the layout.
var _explicit := {}


func _initialize() -> void:
	var parse_error := _parse(OS.get_cmdline_user_args())
	if not parse_error.is_empty():
		push_error("race world budget lab: " + parse_error)
		quit(2)
		return
	if not str(_options["ceilings"]).is_empty():
		var refusal := _refuse_unlike_frozen_run()
		if not refusal.is_empty():
			print("RACE_WORLD_BUDGET_RESULT " + JSON.stringify({
				"ceiling_check": refusal, "courses": 0, "layout": _options["layout"], "m3_5_acceptance": false,
				"pass": false, "schema": RaceWorldBudgetLab.SCHEMA,
			}))
			quit(1)
			return
	if DisplayServer.get_name() == "headless":
		print("RACE_WORLD_BUDGET_RESULT " + JSON.stringify({
			"schema": RaceWorldBudgetLab.SCHEMA, "real_renderer": false, "pass": false,
			"diagnostic": "no_real_renderer: --headless uses Godot's dummy renderer; nothing was measured",
			"m3_5_acceptance": false,
		}))
		quit(1)
		return
	_run.call_deferred()


func _parse(arguments: PackedStringArray) -> String:
	for argument in arguments:
		var parts := argument.split("=", true, 1)
		var key := parts[0]
		var value := parts[1] if parts.size() > 1 else ""
		match key:
			"--courses":
				_options["courses"] = value
			"--layout":
				if not RaceWorldBudgetLab.LAYOUTS.has(value):
					return "--layout must be one of " + ", ".join(RaceWorldBudgetLab.LAYOUTS.keys())
				_options["layout"] = value
			"--players":
				if value not in ["1", "4"]:
					return "--players must be 1 or 4"
				_options["players"] = int(value)
			"--mode":
				if value not in ["lap", "scene"]:
					return "--mode must be lap or scene"
				_options["mode"] = value
			"--tpf":
				_options["tpf"] = int(value)
			"--max-ticks":
				_options["max_ticks"] = int(value)
			"--scene-tick":
				_options["scene_tick"] = int(value)
			"--frames":
				_options["frames"] = clampi(int(value), 1, 5000)
			"--shadows":
				if value not in ["paired", "on", "off"]:
					return "--shadows must be paired, on or off"
				_options["shadows"] = value
			"--shadow-splits":
				_options["shadow_splits"] = int(value)
			"--camera-modes":
				_options["camera_modes"] = Array(value.split(",", false))
				_explicit["camera_modes"] = true
			"--rear-seats":
				var seats: Array = []
				for item in value.split(",", false):
					seats.append(int(item))
				_options["rear_seats"] = seats
				_explicit["rear_seats"] = true
			"--output-dir":
				_options["output_dir"] = value
			"--ceilings":
				_options["ceilings"] = value
			"--no-overdraw":
				_options["overdraw"] = false
			_:
				return "unknown option " + argument
	# --players is shorthand for the default layout of that seat count.
	var by_players := "one_view" if int(_options["players"]) == 1 else "four_view"
	if str(_options["layout"]).is_empty():
		_options["layout"] = by_players
	elif int(_options["players"]) != 0 and int(RaceWorldBudgetLab.LAYOUTS[_options["layout"]]["players"]) != int(_options["players"]):
		return "--players=%d contradicts --layout=%s" % [int(_options["players"]), _options["layout"]]
	return ""


func _course_list() -> Array[String]:
	var courses: Array[String] = []
	if str(_options["courses"]) == "all":
		courses.assign(RaceWorldBudgetLab.COURSE_IDS)
		return courses
	for item in str(_options["courses"]).split(",", false):
		courses.append(item if item.begins_with("course.") else "course." + item)
	return courses


## A lab configured from the options for one course (setup not yet run).
func _make_lab(p_course_id: String) -> RaceWorldBudgetLab:
	var lab := RaceWorldBudgetLab.new()
	lab.course_id = p_course_id
	lab.apply_layout(str(_options["layout"]))
	if _explicit.has("camera_modes"):
		lab.camera_modes = _options["camera_modes"]
	if _explicit.has("rear_seats"):
		lab.autopilot.rear_seats.assign((_options["rear_seats"] as Array).filter(func(seat: int) -> bool: return seat < lab.players))
	lab.mode = RaceWorldBudgetLab.Mode.SCENE if _options["mode"] == "scene" else RaceWorldBudgetLab.Mode.LAP
	lab.ticks_per_frame = int(_options["tpf"])
	lab.max_ticks = int(_options["max_ticks"])
	lab.scene_tick = int(_options["scene_tick"])
	lab.scene_frames = int(_options["frames"])
	lab.shadows_enabled = _options["shadows"] != "off"
	lab.shadow_pairs = _options["shadows"] == "paired"
	lab.overdraw_probe = bool(_options["overdraw"])
	lab.shadow_splits = int(_options["shadow_splits"])
	return lab


## Compares the planned run with the layout's frozen `run` block. Returns {}
## when they agree, else a failed ceiling check naming the differing
## settings. Settings known only after setup (backend, debris) are compared
## by the ceiling check after the run.
func _refuse_unlike_frozen_run() -> Dictionary:
	var path := str(_options["ceilings"])
	var layout := str(_options["layout"])
	var planned := _make_lab(RaceWorldBudgetLab.COURSE_IDS[0]).run_settings()
	var differing := Ceilings.differing_run_settings(path, layout, planned)
	if differing.is_empty():
		return {}
	var violations: Array[String] = []
	for entry: Dictionary in differing:
		violations.append("refused before measuring: %s" % str(entry["message"]))
	var keys: Array[String] = []
	for entry: Dictionary in differing:
		keys.append(str(entry["key"]))
	return {"checked": 0, "courses": 0, "layout": layout, "pass": false, "path": path,
		"refused_settings": keys, "violations": violations}


func _run() -> void:
	var output_dir := str(_options["output_dir"])
	if not output_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(output_dir)
	var results: Array = []
	var all_ok := true
	for course_id in _course_list():
		var lab := _make_lab(course_id)
		var stem := "%s_%s_%s_%s%s" % [course_id.trim_prefix("course."), _options["mode"], lab.layout, _options["shadows"],
			("" if lab.mode == RaceWorldBudgetLab.Mode.LAP else "_t%d" % lab.scene_tick)
			+ ("" if lab.shadow_splits == 0 else "_splits%d" % lab.shadow_splits)]
		if not output_dir.is_empty():
			lab.frames_path = "%s/%s_frames.jsonl" % [output_dir, stem]
			lab.capture_dir = output_dir + "/captures"
		if lab.setup(self):
			await lab.run()
		var result := lab.result()
		lab.teardown()
		for _frame in range(4):
			await process_frame
		all_ok = all_ok and bool(result.get("pass", false))
		print("RACE_WORLD_BUDGET_COURSE " + JSON.stringify(_compact(result)))
		if not output_dir.is_empty():
			var file := FileAccess.open("%s/%s_result.json" % [output_dir, stem], FileAccess.WRITE)
			if file != null:
				file.store_string(JSON.stringify(result, "  "))
				file.close()
		results.append(result)
	var summary := {
		"schema": RaceWorldBudgetLab.SCHEMA, "real_renderer": true, "courses": results.size(),
		"layout": _options["layout"], "mode": _options["mode"], "pass": all_ok,
		"worst_overall": _worst_overall(results), "m3_5_acceptance": false, "reference_hardware": false,
	}
	var exit_code := 0 if all_ok else 1
	if not str(_options["ceilings"]).is_empty():
		var check := Ceilings.check_results(str(_options["ceilings"]), str(_options["layout"]), results)
		summary["ceiling_check"] = check
		summary["pass"] = all_ok and bool(check["pass"])
		if not bool(check["pass"]):
			exit_code = 1
	print("RACE_WORLD_BUDGET_RESULT " + JSON.stringify(summary))
	quit(exit_code)


## The per-course line without per-frame bulk, for logs and markers.
static func _compact(result: Dictionary) -> Dictionary:
	var out := {}
	for key in ["schema", "course_id", "case", "mode", "pass", "diagnostic", "load", "frame_time_ms", "maxima", "audio", "frames", "race"]:
		if result.has(key):
			out[key] = result[key]
	if result.has("renderer"):
		out["renderer"] = {"method": result["renderer"]["method"], "driver": result["renderer"]["driver"], "vsync_mode": result["renderer"]["vsync_mode"]}
	if result.has("worst"):
		out["worst_sum_triangles_tick"] = result["worst"]["sum_triangles"].get("tick", -1)
		out["worst_sum_draws_tick"] = result["worst"]["sum_draws"].get("tick", -1)
	return out


static func _worst_overall(results: Array) -> Dictionary:
	var out := {}
	for metric in RaceWorldBudgetLab.METRICS:
		var best := {}
		for result: Dictionary in results:
			if not result.has("maxima"):
				continue
			var value := int(result["maxima"][metric])
			if best.is_empty() or value > int(best["value"]):
				best = {"value": value, "course_id": result["course_id"], "tick": result["worst"][metric].get("tick", -1)}
		out[metric] = best
	return out
