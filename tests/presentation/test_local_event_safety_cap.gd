extends SceneTree
## ci-timeout: 300
## Regression: lobby-built races must get the GAME_DESIGN safety cap
## max(600 s, 3 x authored reference event duration), as menu-built Quick Race
## and Career events do. RaceWorld builds local exhibitions and Local Cup rounds
## itself from the lobby handoff, and before this fix it never derived their
## reference, so a three-lap Local Cup round on Alpine got a flat 600 s and cut
## off players slower than about 1.48 times the measured reference pace.
##
## Checks, through the real lobby scene and RaceWorld:
## - Highlands Local Cup round one (Alpine, three laps) reaches RaceWorld with
##   EventConfig's derived reference, a cap above 600 s, and RaceState's
##   safety cap tick equal to that cap; the started race then steps cleanly;
## - a one-lap Stormpeak exhibition carries its derived reference and keeps
##   the 600 s cap, which equals the design value for one lap;
## - menu-built Time Attack and Arcade Rush keep no reference and the 600 s
##   floor, and Practice keeps no cap at all.
## `--intentional-failure` adds one failed check and must exit 1.

const EventConfigScript := preload("res://src/modes/event_config.gd")
const State := preload("res://src/race/race_state.gd")
const MENU := preload("res://scenes/main_menu.tscn")

const LOBBY := "res://scenes/lobby.tscn"
const RACE := "res://scenes/race.tscn"
const MIN_CHECKS := 36
const LOCAL_CUP := "cup.highlands"
const CUP_COURSE := "course.alpine_switchback"
const CUP_LAPS := 3
## Local Cup needs at least two human seats; an exhibition runs with one.
const CUP_SEATS := [0, 2]
const EXHIBITION_COURSE := "course.stormpeak_finale"
const SCENE_WAIT_FRAMES := 240
## Fixed ticks the started Local Cup round runs before the test stops it.
const STEP_TICKS := 30

var _checks := 0
var _failures: Array[String] = []
var _root := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var intentional := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional = true
		else:
			printerr("unknown local safety cap test argument: " + argument)
			quit(2)
			return
	_root = "user://local-event-safety-cap-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_root))
	FlowScene.profile_snapshot = ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
	await _local_cup_round()
	await _exhibition()
	await _menu_modes_unchanged()
	if intentional:
		_check(false, "deliberate failure probe")
	LocalLobbyScreen.reset_cup()
	_remove_tree(ProjectSettings.globalize_path(_root))
	await create_timer(0.5).timeout
	await process_frame
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("LOCAL_EVENT_SAFETY_CAP_TEST ", JSON.stringify({"pass": passed, "checks": _checks, "min_checks": MIN_CHECKS,
		"failed": _failures.size(), "failures": _failures}))
	quit(0 if passed else 1)


## Highlands round one through the real lobby: Alpine, three laps.
func _local_cup_round() -> void:
	LocalLobbyScreen.reset_cup()
	var lobby := await _open_lobby()
	if lobby == null:
		return
	_seat(lobby, CUP_SEATS)
	_check(lobby.select_cup(LOCAL_CUP)["ok"], "the host selects %s as a Local Cup" % LOCAL_CUP)
	_ready(lobby, CUP_SEATS)
	var race := await _start(lobby)
	if race == null:
		return
	var active := race._active_event
	_check(active.mode == "local_exhibition" and active.course_id == CUP_COURSE and active.laps == CUP_LAPS and race._cup_session != null,
		"Local Cup round one runs %s for %d laps (got %s, %d)" % [CUP_COURSE, CUP_LAPS, active.course_id, active.laps])
	_check_cap(race, CUP_COURSE, CUP_LAPS, "local cup")
	_check(active.safety_cap_seconds() > State.DEFAULT_SAFETY_CAP_SECONDS,
		"local cup: the three-lap cap %.0f s is above the 600 s floor" % active.safety_cap_seconds())
	var samples := {}
	for slot: int in CUP_SEATS:
		samples[slot] = InputRouter.neutral_frame()
	for _tick in STEP_TICKS:
		race.advance_fixed_tick(null, samples)
	_check(race.last_step_error.is_empty() and not race.simulation.state.is_finished,
		"local cup: the round steps on the derived cap: %s" % race.last_step_error)
	_check_seat_clocks(race)
	await _close_scene()
	LocalLobbyScreen.reset_cup()


## Exercise the actual seat labels at the boundaries without simulating ten minutes.
func _check_seat_clocks(race: RaceWorld) -> void:
	var state := race.simulation.state
	state._phase = State.Phase.RUNNING
	var hz := state.tick_rate_hz
	state._race_ticks = state.safety_cap_tick - 60 * hz
	race._update_local_status()
	_check_seat_clock(race, "", "ordinary lap clock")
	state._deadline_tick = state.race_ticks + 45 * hz
	race._update_local_status()
	_check_seat_clock(race, "FINISH IN 0:45", "first finisher starts the countdown")
	state._race_ticks = state.safety_cap_tick - 30 * hz
	state._deadline_tick = state.race_ticks + 40 * hz
	race._update_local_status()
	_check_seat_clock(race, "FINISH IN 0:30", "the earlier safety cap takes precedence")
	state._deadline_tick = -1
	state._race_ticks = state.safety_cap_tick - 1
	race._update_local_status()
	_check_seat_clock(race, "FINISH IN 0:01", "the last live tick still has time left")


func _check_seat_clock(race: RaceWorld, warning: String, description: String) -> void:
	for slot: int in CUP_SEATS:
		var seat_hud := race._local_view.get_hud_for_slot(slot)
		var label := seat_hud.get_node("../Status") as Label
		var expected := label.text.ends_with(warning) if not warning.is_empty() else not label.text.contains("FINISH IN")
		_check(label.is_visible_in_tree() and label.text.contains("LAP 1/") and expected,
			"seat %d: %s (%s)" % [slot + 1, description, label.text])


## One-lap Stormpeak exhibition: the reference is set, the cap stays 600 s.
func _exhibition() -> void:
	var lobby := await _open_lobby()
	if lobby == null:
		return
	_check(lobby.select_exhibition()["ok"], "the lobby is in Exhibition mode")
	_seat(lobby, [0])
	_check(lobby.select_course(0, EXHIBITION_COURSE)["ok"], "the host selects %s" % EXHIBITION_COURSE)
	_ready(lobby, [0])
	var race := await _start(lobby)
	if race == null:
		return
	var active := race._active_event
	_check(active.mode == "local_exhibition" and active.course_id == EXHIBITION_COURSE and race._cup_session == null,
		"the exhibition runs %s (got %s)" % [EXHIBITION_COURSE, active.course_id])
	_check_cap(race, EXHIBITION_COURSE, active.laps, "exhibition")
	_check(active.laps == 1 and is_equal_approx(active.safety_cap_seconds(), State.DEFAULT_SAFETY_CAP_SECONDS),
		"exhibition: one lap keeps the 600 s cap, the design value for one lap (laps %d, cap %.0f s)" % [active.laps, active.safety_cap_seconds()])
	await _close_scene()


## Menu-built single-car modes are not lobby events and must not change.
func _menu_modes_unchanged() -> void:
	for mode: String in ["time_attack", "arcade_rush", "practice"]:
		var menu := await _open_menu(mode)
		menu._on_save_pressed()
		match mode:
			"time_attack":
				menu._on_time_attack_pressed()
			"arcade_rush":
				menu._on_arcade_rush_pressed()
			"practice":
				menu._on_practice_pressed()
		var world := await _await_race()
		_check(world != null and world._initialized and world._active_event.mode == mode,
			"%s starts from the menu: %s" % [mode, world.setup_error if world != null else "no world"])
		if world == null or not world._initialized or world.simulation == null:
			await _close_scene()
			continue
		var tick := world.simulation.state.safety_cap_tick
		_check(world._active_event.reference_event_seconds == 0.0, "%s carries no reference event duration" % mode)
		if mode == "practice":
			_check(tick < 0, "practice keeps no safety cap (tick %d)" % tick)
		else:
			_check(tick == roundi(State.DEFAULT_SAFETY_CAP_SECONDS * world.simulation.state.tick_rate_hz),
				"%s keeps the 600 s floor (tick %d)" % [mode, tick])
		await _close_scene()


func _check_cap(race: RaceWorld, course_id: String, laps: int, label: String) -> void:
	var active := race._active_event
	var reference := EventConfigScript.reference_event_duration(course_id, laps)
	var expected := float(reference.get("seconds", 0.0))
	_check(bool(reference.get("ok", false)) and expected > 0.0 and is_equal_approx(active.reference_event_seconds, expected),
		"%s: RaceWorld derives the reference (%.1f s, expected %.1f s)" % [label, active.reference_event_seconds, expected])
	var cap := active.safety_cap_seconds()
	_check(is_equal_approx(cap, maxf(State.DEFAULT_SAFETY_CAP_SECONDS, 3.0 * expected)),
		"%s: cap %.0f s is max(600, 3 x reference)" % [label, cap])
	if race.simulation == null:
		_check(false, "%s: RaceWorld built a simulation" % label)
		return
	var tick := race.simulation.state.safety_cap_tick
	_check(tick == roundi(cap * race.simulation.state.tick_rate_hz), "%s: RaceState's safety cap tick %d matches %.0f s" % [label, tick, cap])


## Slot 0 joins on the keyboard (the host), later slots on test gamepads.
func _seat(lobby: LocalLobbyScreen, slots: Array) -> void:
	lobby._test_emit_only = true
	for slot: int in slots:
		var device := PlayerRoster.Device.keyboard() if slot == 0 else PlayerRoster.Device.gamepad(slot, "cap-guid-%d" % slot, "Cap pad %d" % slot)
		_check(lobby.attach_test_device(device)["ok"] and lobby.router.accept_join(device, slot) == InputRouter.Refusal.NONE,
			"seat %d joins" % slot)
		lobby._apply_profile_slot(slot)
		_check(lobby.select_car(slot, "car.sparrow")["ok"], "seat %d picks a stock car" % slot)


func _ready(lobby: LocalLobbyScreen, slots: Array) -> void:
	for slot: int in slots:
		_check(lobby.set_ready(slot, true)["ok"], "seat %d readies" % slot)


func _start(lobby: LocalLobbyScreen) -> RaceWorld:
	lobby._test_emit_only = false
	lobby._start_button.pressed.emit()
	var race := await _scene(RACE) as RaceWorld
	_check(race != null and race._initialized, "the lobby starts a real RaceWorld: %s" % (race.setup_error if race != null else "no scene"))
	if race == null or not race._initialized:
		await _close_scene()
		return null
	race.set_physics_process(false)
	race._local_controls.focus_gained()
	if race.paused:
		race.toggle_pause()
	return race


func _open_lobby() -> LocalLobbyScreen:
	change_scene_to_file(LOBBY)
	var lobby := await _scene(LOBBY) as LocalLobbyScreen
	_check(lobby != null and lobby.model != null, "the real lobby loads")
	return lobby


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


func _await_race() -> RaceWorld:
	for _frame in SCENE_WAIT_FRAMES:
		await process_frame
		var world := current_scene as RaceWorld
		if world != null and world.is_inside_tree():
			return world
	return null


func _scene(path: String) -> Node:
	for _frame in SCENE_WAIT_FRAMES:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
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
