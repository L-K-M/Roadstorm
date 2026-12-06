extends SceneTree
## ci-timeout: 300
## Regression: the race safety cap must follow GAME_DESIGN "An independent
## GO-based safety cap is max(600 seconds, 3 * authored reference event
## duration)". Before the fix nothing set EventConfig.reference_event_seconds,
## so every Quick Race and Career event got a flat 600 s and five-lap races on
## Alpine, Canyon and Stormpeak could not finish at the measured reference pace.
##
## Checks:
## - EventConfig derives a reference duration for every catalog course and
##   offered lap count from the committed stock Comet flying-lap median bound to
##   the course source hash, and the resulting cap exceeds that reference;
## - the standing-start allowance covers the measured standing-lap cost;
## - a measurement bound to another course hash or to another engine, a game
##   running another engine, and an unknown course each keep the 600 s floor
##   and return a distinct refusal code;
## - the real menu Quick Race (five laps, Stormpeak) and Career (round one)
##   paths hand RaceWorld that reference, and RaceState uses the derived cap.
## The derivation API is looked up dynamically so this file also runs, and
## fails for the behavior, on a revision without it.
## `--intentional-failure` adds one failed check and must exit 1.

const EventConfigScript := preload("res://src/modes/event_config.gd")
const Courses := preload("res://src/course/course_catalog.gd")
const Rush := preload("res://src/modes/arcade_rush_references.gd")
const State := preload("res://src/race/race_state.gd")
const MENU := preload("res://scenes/main_menu.tscn")

const MIN_CHECKS := 68
const MEDALS_PATH := "res://content/progression/time_attack_medals.json"
const COURSE_CATALOG_PATH := "res://content/courses/catalog.json"
const REFERENCE_CAR := "car.balanced_starter"
const LONG_COURSE := "course.stormpeak_finale"
const SCENE_WAIT_FRAMES := 240
const API := ["reference_event_duration", "reference_event_duration_from", "apply_reference_duration"]
## Any engine string other than the one the medians were measured on.
const OTHER_ENGINE := "4.7.1-stable (official)"

var _checks := 0
var _failures: Array[String] = []
var _root := ""
var _api := false
## Loaded as a Script so a missing static method is a failed check, not a
## parse error, on revisions without the derivation.
var _event: Script = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var intentional := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional = true
		else:
			printerr("unknown safety cap test argument: " + argument)
			quit(2)
			return
	_root = "user://event-safety-cap-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_root))
	_event = load("res://src/modes/event_config.gd")
	var methods := {}
	for method: Dictionary in _event.get_script_method_list():
		methods[method["name"]] = true
	_api = true
	for name: String in API:
		_api = _api and methods.has(name)
	_check(_api, "EventConfig exposes the reference-duration derivation %s" % str(API))
	var catalog := Courses.load_catalog(FileAccess.get_file_as_string(COURSE_CATALOG_PATH), "res://")
	_check(bool(catalog.get("ok", false)), "production course catalog loads with verified source hashes")
	if _api and bool(catalog.get("ok", false)):
		_derivation(catalog["entries"])
		_stale_and_missing(catalog["entries"])
	await _menu_quick_race()
	await _menu_career()
	if intentional:
		_check(false, "deliberate failure probe")
	_remove_tree(ProjectSettings.globalize_path(_root))
	await create_timer(0.5).timeout
	await process_frame
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("EVENT_SAFETY_CAP_TEST ", JSON.stringify({"pass": passed, "checks": _checks, "min_checks": MIN_CHECKS,
		"failed": _failures.size(), "failures": _failures}))
	quit(0 if passed else 1)


func _derivation(entries: Array) -> void:
	var medians := _medians()
	var allowance := float(_event.get_script_constant_map().get("STANDING_START_ALLOWANCE_SECONDS", -1.0))
	for entry: Dictionary in entries:
		var course_id: String = entry["course_id"]
		var flying_s := float(medians.get(course_id, 0)) / 1_000_000.0
		var rush := Rush.lookup(course_id, REFERENCE_CAR)
		var standing_us := 0
		for sector: Variant in rush.get("sector_us", []):
			standing_us += int(sector)
		_check(rush.get("course_sha256", "") == entry["file_sha256"] and standing_us > 0,
			"%s has a current measured standing lap" % course_id)
		var standing_cost := float(standing_us) / 1_000_000.0 - flying_s
		_check(standing_cost >= 0.0 and standing_cost <= allowance,
			"%s standing-start cost %.2f s is within the %.2f s allowance" % [course_id, standing_cost, allowance])
		for laps: int in EventConfigScript.LAP_OPTIONS:
			var reference: Dictionary = _event.call("reference_event_duration", course_id, laps)
			var seconds := float(reference.get("seconds", 0.0))
			_check(bool(reference.get("ok", false)) and seconds >= laps * flying_s and seconds <= laps * flying_s + allowance + 0.001,
				"%s/%d: reference %.1f s is laps x the %.1f s measured flying lap plus the allowance" % [course_id, laps, seconds, flying_s])
			var config := EventConfigScript.default_config()
			config.course_id = course_id
			config.laps = laps
			var applied: Dictionary = _event.call("apply_reference_duration", config)
			var cap := config.safety_cap_seconds()
			_check(bool(applied.get("ok", false)) and is_equal_approx(config.reference_event_seconds, seconds)
				and is_equal_approx(cap, maxf(State.DEFAULT_SAFETY_CAP_SECONDS, 3.0 * seconds)) and cap > seconds,
				"%s/%d: Quick Race cap %.0f s follows max(600, 3 x reference) and exceeds the reference" % [course_id, laps, cap])


func _stale_and_missing(entries: Array) -> void:
	var medals: Variant = JSON.parse_string(FileAccess.get_file_as_string(MEDALS_PATH))
	var engine := str(Engine.get_version_info()["string"])
	var codes := _event.get_script_constant_map()
	var entry: Dictionary = (entries[0] as Dictionary).duplicate()
	var good: Dictionary = _event.call("reference_event_duration_from", entry, medals, 5, engine)
	_check(bool(good.get("ok", false)), "the pure derivation accepts the committed course entry on this engine (%s)" % str(good.get("message", "")))
	var hashed := entry.duplicate()
	hashed["file_sha256"] = "0".repeat(64)
	var stale: Dictionary = _event.call("reference_event_duration_from", hashed, medals, 5, engine)
	_check(not bool(stale.get("ok", true)) and float(stale.get("seconds", -1.0)) == 0.0 and stale.get("code") == codes.get("REFERENCE_STALE"),
		"a measurement bound to another course hash is ignored (%s)" % str(stale.get("code", "")))
	# The medal catalog must name the engine TimeAttackMedalCatalog binds.
	var other_engine: Dictionary = (medals as Dictionary).duplicate(true)
	other_engine["engine_revision"] = OTHER_ENGINE
	var measured_elsewhere: Dictionary = _event.call("reference_event_duration_from", entry, other_engine, 5, engine)
	_check(not bool(measured_elsewhere.get("ok", true)) and float(measured_elsewhere.get("seconds", -1.0)) == 0.0
		and measured_elsewhere.get("code") == codes.get("REFERENCE_ENGINE_MISMATCH") and measured_elsewhere.get("code") != codes.get("REFERENCE_STALE")
		and not str(measured_elsewhere.get("message", "")).is_empty(),
		"medians measured on another engine are refused with their own code (%s)" % str(measured_elsewhere.get("code", "")))
	var floor_config := EventConfigScript.default_config()
	floor_config.reference_event_seconds = float(measured_elsewhere.get("seconds", -1.0))
	_check(is_equal_approx(floor_config.safety_cap_seconds(), State.DEFAULT_SAFETY_CAP_SECONDS),
		"that refusal leaves the 600 s floor")
	var running_elsewhere: Dictionary = _event.call("reference_event_duration_from", entry, medals, 5, OTHER_ENGINE)
	_check(not bool(running_elsewhere.get("ok", true)) and float(running_elsewhere.get("seconds", -1.0)) == 0.0
		and running_elsewhere.get("code") == codes.get("REFERENCE_ENGINE_MISMATCH"),
		"a game running another engine is refused (%s)" % str(running_elsewhere.get("code", "")))
	var missing: Dictionary = _event.call("reference_event_duration", "course.not_a_course", 3)
	_check(not bool(missing.get("ok", true)) and not str(missing.get("message", "")).is_empty(), "an unknown course reports why it has no reference")
	var config := EventConfigScript.default_config()
	config.course_id = "course.not_a_course"
	config.laps = 5
	var applied: Dictionary = _event.call("apply_reference_duration", config)
	_check(not bool(applied.get("ok", true)) and config.reference_event_seconds == 0.0
		and is_equal_approx(config.safety_cap_seconds(), State.DEFAULT_SAFETY_CAP_SECONDS),
		"without a valid reference the config keeps the explicit 600 s floor")


## Five-lap Stormpeak Quick Race started from the real menu.
func _menu_quick_race() -> void:
	var menu := await _open_menu("quick")
	menu._on_save_pressed()
	var course_index := -1
	for index in menu._course_option.item_count:
		if str(menu._course_option.get_item_metadata(index)) == LONG_COURSE:
			course_index = index
	var laps_index := menu._quick_race_laps.get_item_index(5)
	_check(course_index >= 0 and laps_index >= 0, "menu offers Stormpeak and five laps")
	if course_index < 0 or laps_index < 0:
		await _close_scene()
		return
	menu._course_option.select(course_index)
	menu._quick_race_laps.select(laps_index)
	menu._on_race_graybox_pressed()
	var world := await _await_world()
	_check(world != null and world._initialized, "five-lap Stormpeak Quick Race starts from the menu: %s" % (world.setup_error if world != null else "no world"))
	if world != null and world._initialized:
		_check_world(world, LONG_COURSE, 5, "quick race")
	await _close_scene()


## Career round one started from the real menu.
func _menu_career() -> void:
	var menu := await _open_menu("career")
	menu._on_save_pressed()
	menu._on_career_pressed()
	var world := await _await_world()
	_check(world != null and world._initialized and world._active_event.mode == "career",
		"Career round one starts from the menu: %s" % (world.setup_error if world != null else "no world"))
	if world != null and world._initialized:
		_check_world(world, world._active_event.course_id, 3, "career")
	await _close_scene()


func _check_world(world: RaceWorld, course_id: String, laps: int, label: String) -> void:
	var active := world._active_event
	_check(active.course_id == course_id and active.laps == laps, "%s: RaceWorld runs %s for %d laps" % [label, course_id, laps])
	var expected := 0.0
	if _api:
		var reference: Dictionary = _event.call("reference_event_duration", course_id, laps)
		expected = float(reference.get("seconds", 0.0))
	_check(expected > 0.0 and is_equal_approx(active.reference_event_seconds, expected),
		"%s: the menu hands RaceWorld the derived reference (%.1f s, expected %.1f s)" % [label, active.reference_event_seconds, expected])
	var cap := active.safety_cap_seconds()
	_check(cap > State.DEFAULT_SAFETY_CAP_SECONDS and cap > active.reference_event_seconds,
		"%s: RaceWorld's cap %.0f s exceeds the 600 s floor and the reference" % [label, cap])
	if world.simulation == null:
		_check(false, "%s: RaceWorld built a simulation" % label)
		return
	var tick := world.simulation.state.safety_cap_tick
	_check(tick == roundi(cap * world.simulation.state.tick_rate_hz), "%s: RaceState's safety cap tick %d matches %.0f s" % [label, tick, cap])


func _medians() -> Dictionary:
	var out := {}
	var medals: Variant = JSON.parse_string(FileAccess.get_file_as_string(MEDALS_PATH))
	if medals is Dictionary and medals.get("entries") is Array:
		for entry: Variant in medals["entries"]:
			if entry is Dictionary:
				out[str(entry.get("course_id", ""))] = int(entry.get("flying_lap_median_us", 0))
	return out


func _open_menu(label: String) -> MainMenuPlaceholder:
	var folder := _root.path_join(label)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	FlowScene.selected_profile_slot = 1
	var menu := MENU.instantiate() as MainMenuPlaceholder
	menu._primary_path = folder.path_join("profile.json")
	menu._backup_path = folder.path_join("profile.json.bak")
	root.add_child(menu)
	current_scene = menu
	await process_frame
	return menu


func _await_world() -> RaceWorld:
	for _frame in SCENE_WAIT_FRAMES:
		await process_frame
		var world := current_scene as RaceWorld
		if world != null and world.is_inside_tree():
			return world
	return null


func _close_scene() -> void:
	var scene := current_scene
	current_scene = null
	if scene != null:
		scene.free()
	await process_frame


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _remove_tree(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for file in directory.get_files():
		directory.remove(file)
	for child in directory.get_directories():
		_remove_tree(path.path_join(child))
	DirAccess.remove_absolute(path)
