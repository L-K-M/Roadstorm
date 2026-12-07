extends Node
## Scripted self-test journey run inside an EXPORTED package (PLAN M9.2 path,
## hosted subset). Official Godot 4.7.2 export templates refuse --script,
## --main-pack and scene overrides, so the only way to script the shipped
## binary is through its own main scene: BootScene hands off to this node
## instead of the menu when, and only when, the user arguments after `--`
## start with JOURNEY_FLAG. Nothing else in the game reaches this file.
##
## tools/export_smoke/launch_native_package.py --journey runs the exported
## binary three times with `--headless -- --roadstorm-journey <phase> ...`,
## sharing one sandboxed user-data directory:
##
##   race-save   build a one-lap, eight-car Riviera race from the packed
##               catalog, course and car recipes with the packed race code,
##               run it to its finish, then save a profile recording the race
##               through the game's own ProfileSession. It never writes when a
##               journey profile already exists.
##   readback    a fresh process loads that profile through ProfileSession and
##               checks the values the first process saved.
##   licenses    instantiate the packed Licenses scene, require every notice
##               document to load from the package and the footer to show the
##               build identity of the packed stamp. Writes nothing.
##
## Every profile file, backup, lock and recovery marker the journey can cause
## lives under JOURNEY_DIR, which the game never reads. The player's profile
## (user://roadstorm-profile.json and its siblings) is never opened, recovered,
## created or written; the launcher plants a canary profile there and checks
## that it is byte-identical after the journey.
##
## What this proves: the exported binary and its packed data can run the race
## rules to a finish, persist a profile across a process restart and show the
## offline Licenses screen on the host OS. What it does NOT prove: the player
## journey through the menus and lobby, the rendered 3D race world, Jolt
## physics in a race, input devices, audio, a GPU, or anything about a
## desktop OS other than the one it ran on. Original project code under the
## Unlicense.
##
## Output: `[journey] PASS|FAIL <check> <detail>` lines, then one
## `JOURNEY_RESULT <json>` line. Exit 0 only when every check passed, 2 on a
## usage error.

const JOURNEY_FLAG := "--roadstorm-journey"

const CourseCatalog := preload("res://src/course/course_catalog.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const Progress := preload("res://src/course/course_progress.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const RaceSimulation := preload("res://src/race/race_simulation.gd")
const ProfileSchema := preload("res://src/save/profile_schema_v2.gd")
const ProfileStoreScript := preload("res://src/save/profile_store.gd")
const ProfileSessionScript := preload("res://src/save/profile_session.gd")
const Licenses := preload("res://src/presentation/licenses_screen.gd")

const CATALOG_PATH := "res://content/courses/catalog.json"
const COURSE_ID := "course.riviera_run"
const RECIPES: Array[String] = ["sparrow", "comet", "slidewinder"]
const FIELD_SIZE := 8
## RaceWorld samples the committed source at 8 m and authors gates every 80 m.
const SPACING_M := 8.0
const GATE_SPACING_M := 80.0
const SIM_OPTIONS := {
	"seed": 20261207, "laps": 1, "tick_rate_hz": 60.0, "countdown_seconds": 3.0,
	"difficulty": "rookie", "standard_deadline_seconds": 180.0,
	"safety_cap_seconds": 300.0, "max_ticks": 18000,
}
const JOURNEY_DIR := "user://native-journey"
const PROFILE_PATH := "user://native-journey/roadstorm-profile.json"
const PROFILE_ID := "player_one"
const DISPLAY_NAME := "Journey Racer"
const LICENSES_SCENE := "res://scenes/licenses.tscn"

var _checks := 0
var _failures := 0
var _result := {}


func _ready() -> void:
	var options := _parse(OS.get_cmdline_user_args())
	if options.has("error"):
		printerr("[journey] usage error: %s" % options["error"])
		AppQuit.request(get_tree(), 2)
		return
	_result = {"schema": "roadstorm.native_journey.v1", "phase": options["phase"],
		"engine": Engine.get_version_info()["string"], "os": OS.get_name(),
		"user_data_dir": OS.get_user_data_dir()}
	match options["phase"]:
		"race-save":
			_race_and_save()
		"readback":
			_read_back(options)
		"licenses":
			await _licenses(options)
	_result["checks"] = _checks
	_result["failed"] = _failures
	print("JOURNEY_RESULT %s" % JSON.stringify(_result))
	AppQuit.request(get_tree(), 0 if _failures == 0 else 1)


func _parse(args: PackedStringArray) -> Dictionary:
	var options := {"phase": "", "expect_races": -1, "expect_best_lap_ms": -1, "expect_stamped": false}
	if args.is_empty() or args[0] != JOURNEY_FLAG:
		return {"error": "the first user argument must be %s" % JOURNEY_FLAG}
	var index := 1
	if index < args.size():
		options["phase"] = args[index]
		index += 1
	while index < args.size():
		var arg := args[index]
		if arg == "--expect-stamped":
			options["expect_stamped"] = true
		elif arg in ["--expect-races", "--expect-best-lap-ms"] and index + 1 < args.size() and args[index + 1].is_valid_int():
			index += 1
			options[arg.trim_prefix("--").replace("-", "_")] = int(args[index])
		else:
			return {"error": "unknown argument %s" % arg}
		index += 1
	if not options["phase"] in ["race-save", "readback", "licenses"]:
		return {"error": "%s needs race-save, readback or licenses" % JOURNEY_FLAG}
	return options


func _check(ok: bool, name: String, detail := "") -> bool:
	_checks += 1
	if ok:
		print("[journey] PASS %s %s" % [name, detail])
	else:
		_failures += 1
		printerr("[journey] FAIL %s %s" % [name, detail])
	return ok


# --- race and save -----------------------------------------------------------


func _race_and_save() -> void:
	var progress: Variant = _riviera_progress()
	if not _check(progress != null, "course_progress_from_packed_catalog"):
		return
	var tuning := _tuning()
	if not _check(tuning.size() == RECIPES.size(), "car_recipes_from_package", str(tuning.keys())):
		return
	var participants: Array = []
	var tuning_by_id := {}
	for slot in range(FIELD_SIZE):
		var recipe: String = RECIPES[0] if slot == 0 else RECIPES[slot % RECIPES.size()]
		var id := "%s.ai%d" % [recipe, slot]
		participants.append({"participant_id": id, "display_name": id, "is_human": false, "grid_slot": slot})
		tuning_by_id[id] = tuning[recipe]
	var built: Dictionary = RaceSimulation.build(progress, participants, tuning_by_id, SIM_OPTIONS)
	if not _check(bool(built.get("ok", false)), "race_builds", str(built.get("error", ""))):
		return
	var sim: RaceSimulation = built["simulation"]
	var run: Dictionary = sim.run()
	var results: Dictionary = run.get("results", {})
	_check(bool(run.get("ok", false)) and bool(run.get("completed", false)), "race_reaches_finish",
		"ok=%s completed=%s" % [run.get("ok"), run.get("completed")])
	_check(int(run.get("finish_count", 0)) >= 1, "race_has_finishers", "finish_count=%s dnf=%s" % [run.get("finish_count"), run.get("dnf_count")])
	# The winner's one lap stands in for the player's best lap: a real value
	# from this race that the read-back phase can compare exactly.
	var entries: Array = results.get("entries", [])
	var winner: Dictionary = entries[0] if not entries.is_empty() else {}
	var laps: Array = winner.get("lap_times_us", [])
	var lap_ms := int(laps[0]) / 1000 if laps.size() == 1 else 0
	_check(lap_ms > 0, "winner_lap_time_recorded", "%s lap_ms=%d" % [winner.get("participant_id", ""), lap_ms])
	_result["race"] = {"course": COURSE_ID, "laps": 1, "cars": FIELD_SIZE, "race_ticks": results.get("race_ticks"),
		"finish_count": run.get("finish_count"), "digest": run.get("digest"), "ranking": results.get("ranking", [])}

	var directory := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(JOURNEY_DIR))
	if not _check(directory == OK, "journey_directory_ready", ProjectSettings.globalize_path(JOURNEY_DIR)):
		return
	var candidate := ProfileSchema.default_profile(PROFILE_ID, DISPLAY_NAME, 1)
	candidate["progress"] = {"races_completed": 1, "wins": 0, "best_lap_ms": lap_ms}
	var session = ProfileSessionScript.new(PROFILE_PATH)
	var loaded = session.load()
	# An earlier journey's profile is never overwritten: anything but "not found" stops here.
	if not _check(not loaded.ok and loaded.code == ProfileStoreScript.NOT_FOUND, "no_earlier_journey_profile", "code=%s" % loaded.code):
		return
	var saved = session.save(candidate)
	_check(saved.ok and saved.generation == 1, "profile_saved_through_profile_session", "code=%s message=%s" % [saved.code, saved.message])
	_check(FileAccess.file_exists(PROFILE_PATH), "profile_file_written", ProjectSettings.globalize_path(PROFILE_PATH))
	_result["saved"] = {"races_completed": 1, "best_lap_ms": lap_ms, "generation": saved.generation,
		"path": ProjectSettings.globalize_path(PROFILE_PATH)}


func _riviera_progress() -> Variant:
	var catalog: Dictionary = CourseCatalog.load_catalog(FileAccess.get_file_as_string(CATALOG_PATH), "res://")
	if not bool(catalog.get("ok", false)):
		printerr("[journey] course catalog: %s" % catalog.get("error", ""))
		return null
	for entry in catalog["entries"]:
		if str(entry["course_id"]) != COURSE_ID:
			continue
		var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://" + str(entry["source_path"])))
		if not bool(parsed.get("ok", false)):
			return null
		var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], SPACING_M)
		if not bool(sampled.get("ok", false)):
			return null
		var frames: Dictionary = RoadFrames.build_closed_frame_table(sampled["table"])
		if not bool(frames.get("ok", false)):
			return null
		var table: RoadFrames.FrameTable = frames["frame_table"]
		var progress: Dictionary = Progress.build_progress(table, {Progress.OPTION_GATE_STATIONS_M: _gate_stations(table.total_length_m)})
		return progress["progress"] if bool(progress.get("ok", false)) else null
	return null


## RaceWorld's gates: every 80 m, a midpoint gate when the last interval would
## exceed 100 m, and the finish at the lap length.
func _gate_stations(total_m: float) -> Array[float]:
	var stations: Array[float] = [0.0]
	var station := GATE_SPACING_M
	while station < total_m - GATE_SPACING_M:
		stations.append(station)
		station += GATE_SPACING_M
	if total_m - stations[-1] > 100.0:
		stations.append((stations[-1] + total_m) * 0.5)
	stations.append(total_m)
	return stations


func _tuning() -> Dictionary:
	var tuning := {}
	for recipe_name in RECIPES:
		var recipe: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % recipe_name))
		if typeof(recipe) != TYPE_DICTIONARY or not (recipe as Dictionary).has("handling"):
			continue
		var h: Dictionary = recipe["handling"]
		var curve: Array = []
		for point in h["acceleration_curve"]:
			curve.append(ArcadeMotor.SpeedAccelerationPoint.make(float(point["speed_m_s"]), float(point["acceleration_m_s2"])))
		tuning[recipe_name] = ArcadeMotor.MotorTuning.make(curve,
			float(h["braking_acceleration_m_s2"]), float(h["drag"]["aerodynamic"]), float(h["drag"]["rolling"]),
			float(h["yaw_gain"]["grip"]), float(h["max_yaw_rate_rad_s"]), float(h["lateral_damping"]["grip_per_s"]),
			float(h["reverse_trigger_speed_m_s"]), float(h["reverse_hold_time_s"]), float(h["reverse_acceleration_m_s2"]),
			float(h["reverse_top_speed_m_s"]), float(h["yaw_gain"]["drift"]), float(h["lateral_damping"]["drift_per_s"]))
	return tuning


# --- read back ----------------------------------------------------------------


func _read_back(options: Dictionary) -> void:
	_check(FileAccess.file_exists(PROFILE_PATH), "profile_file_survives_restart", ProjectSettings.globalize_path(PROFILE_PATH))
	var session = ProfileSessionScript.new(PROFILE_PATH)
	var loaded = session.load()
	if not _check(loaded.ok, "profile_loads_through_profile_session", "code=%s message=%s" % [loaded.code, loaded.message]):
		return
	var profile: Dictionary = loaded.profile
	var progress: Dictionary = profile.get("progress", {})
	_check(str(profile.get("display_name", "")) == DISPLAY_NAME, "saved_name_read_back", str(profile.get("display_name")))
	_check(int(progress.get("races_completed", -1)) == int(options["expect_races"]), "saved_race_count_read_back",
		"read=%s expected=%s" % [progress.get("races_completed"), options["expect_races"]])
	_check(int(progress.get("best_lap_ms", -1)) == int(options["expect_best_lap_ms"]), "saved_race_time_read_back",
		"read=%s expected=%s" % [progress.get("best_lap_ms"), options["expect_best_lap_ms"]])
	_result["loaded"] = {"generation": loaded.generation, "races_completed": progress.get("races_completed"),
		"best_lap_ms": progress.get("best_lap_ms")}


# --- licenses -----------------------------------------------------------------


func _licenses(options: Dictionary) -> void:
	var packed := load(LICENSES_SCENE) as PackedScene
	if not _check(packed != null, "licenses_scene_loads_from_package"):
		return
	var stamp_text := FileAccess.get_file_as_string(Licenses.BUILD_STAMP_PATH)
	var version := str(ProjectSettings.get_setting(Licenses.VERSION_SETTING, ""))
	var expected: Dictionary = Licenses.describe_build(version, stamp_text)
	if options["expect_stamped"]:
		_check(expected["state"] == "stamped", "packed_stamp_names_a_commit", str(expected["state"]))
	var index: Variant = JSON.parse_string(FileAccess.get_file_as_string(Licenses.INDEX_PATH))
	var indexed := int(index.get("record_count", -1)) if index is Dictionary else -1
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	add_child(viewport)
	var screen := packed.instantiate()
	viewport.add_child(screen)
	await get_tree().process_frame
	await get_tree().process_frame
	var label := screen.get_node_or_null("Margin/Column/BuildIdentity") as Label
	if _check(label != null, "footer_present"):
		_check(label.text == str(expected["text"]), "footer_shows_packed_build_identity", label.text)
	var statuses: Array = screen.get("_entry_statuses")
	var failed := statuses.filter(func(entry: Dictionary) -> bool: return not entry["ok"])
	_check(indexed > 0 and statuses.size() == indexed + 5 and failed.is_empty(), "every_notice_document_loads_offline",
		"rows=%d indexed=%d failed=%d" % [statuses.size(), indexed, failed.size()])
	_result["licenses"] = {"documents": statuses.size(), "failed": failed.size(), "stamp_state": expected["state"],
		"build_id": expected["build_id"]}
	viewport.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
