extends SceneTree
## ci-timeout: 300
## The main menu's Controls panel end to end, through the real input path
## (`Input.parse_input_event` and a flush) and real profile files:
## - controller only: the D-pad reaches Controls, A opens it, the D-pad moves
##   between bindings, A listens, a pad button binds and saves, a used button
##   swaps, Back cancels, the D-pad is refused, Restore Defaults asks twice,
##   B closes;
## - keyboard only: Enter opens, arrows move, Enter listens, a key binds and
##   saves, a used key swaps, Esc cancels (and binds on the Pause row),
##   Enter is refused, Clear removes an alternate, a five-second wait
##   cancels, Esc closes;
## - Guest, an unsaved profile and a read-only profile show the bindings and
##   write nothing;
## - round trip: a fresh menu reloads the saved presets, and a Time Attack
##   race started from it drives with the remapped keys and pad buttons and
##   names them in its prompts, following the device used last;
## - round 2: saved controls a race cannot use (tools-written) refuse Quick
##   Race, Time Attack, Arcade Rush, Practice, Career, the Tutorial (a
##   RaceWorld Practice session since the course tutorial; it was the
##   Driving Lab's "Join" before) and the lobby in the menu, with a message
##   naming the entry and
##   the repair; the panel offers only Repair Saved Controls (two presses,
##   controller only here), which a profile made read-only by another
##   writer's save cannot use; after it, races start;
## - round 3: a refused Tutorial click leaves tutorial mode off, so the next
##   plain Join opens the Driving Lab without it, as it does after a
##   Tutorial session; the repair also works keyboard only (Enter twice).
## Synthetic events only: this is not hardware verification, and no person
## has used the panel.
## Run with: godot --headless --path <checkout> --script tests/presentation/test_controls_panel.gd
##
## Nodes and methods added by the change are looked up at run time, so the
## tree before the change fails on behaviour rather than on a parse error.

const MENU := preload("res://scenes/main_menu.tscn")
const Session := preload("res://src/save/profile_session.gd")
const ID := "player_one"
const GAMEPAD_KEY := "kind:gamepad"
const KEYBOARD_KEY := "device:keyboard:"
const KEYBOARD := PlayerRoster.Device.DeviceKind.KEYBOARD
const GAMEPAD := PlayerRoster.Device.DeviceKind.GAMEPAD
const PRIMARY := 0
const ALTERNATE := 1
const PAST_GO_TICKS := 240
const AUDIO_SETTLE_S := 0.5

var checks := 0
var failures: Array[String] = []
var _root := ""
var _serial := 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	_root = ProjectSettings.globalize_path("user://controls-panel-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(_root)
	var primary := _folder("saved")
	var menu := await _open_menu(primary)
	menu._on_save_pressed()
	check(menu._has_valid_profile and FileAccess.file_exists(primary), "setup: the profile is saved")
	if await _controller_only(menu, primary):
		await _keyboard_only(menu, primary)
		await _read_only(menu, primary)
	await _close_menu(menu)
	await _unsaved_profile()
	await _round_trip(primary)
	await _unusable_controls()
	FlowScene.profile_snapshot = {}
	FlowScene.has_valid_profile = false
	_remove_tree(_root)
	await create_timer(AUDIO_SETTLE_S).timeout
	print("CONTROLS_PANEL_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() and checks > 0 else 1)


# --- Controller only --------------------------------------------------------

func _controller_only(menu: MainMenuPlaceholder, primary: String) -> bool:
	var button := menu.find_child("ControlsButton", true, false) as Button
	check(button != null, "the profile settings have a Controls button")
	if button == null:
		return false
	menu._profile_slot.grab_focus()
	pad_tap(JOY_BUTTON_DPAD_RIGHT)
	check(button.has_focus(), "the D-pad reaches Controls from the menu's first focus, the profile slot")
	pad_tap(JOY_BUTTON_A)
	await process_frame
	var panel = menu.get_node_or_null("Controls")
	check(panel != null and panel.visible and not menu.get_node("Center").visible, "A opens the Controls panel in place of the menu")
	if panel == null or not panel.visible:
		return false
	var focus := _focus()
	check(focus == panel.slot_button(KEYBOARD, "steer_left", PRIMARY), "the first binding takes focus")
	var handbrake: Button = panel.slot_button(GAMEPAD, "handbrake", PRIMARY)
	check(handbrake.text == "A" and panel.slot_button(GAMEPAD, "pause", PRIMARY).text == "Start", "the controller column shows the defaults")
	check(await _walk(handbrake, true), "the D-pad moves across to the controller column")

	pad_tap(JOY_BUTTON_A)
	check(panel.is_listening() and handbrake.text == "Press a button", "A on a binding listens for a button")
	pad_tap(JOY_BUTTON_LEFT_SHOULDER)
	check(not panel.is_listening() and handbrake.text == "LB", "LB becomes the handbrake: %s" % handbrake.text)
	check(panel.status_text().begins_with("Saved."), "the change is saved: " + panel.status_text())
	check(_stored(primary, GAMEPAD_KEY, "handbrake") == [JOY_BUTTON_LEFT_SHOULDER], "the profile file holds the controller preset")
	check(_focus() == handbrake, "focus stays on the binding")

	var camera: Button = panel.slot_button(GAMEPAD, "camera", PRIMARY)
	check(await _walk(camera, true), "the D-pad reaches Camera")
	pad_tap(JOY_BUTTON_A)
	pad_tap(JOY_BUTTON_Y)
	check(camera.text == "Y" and panel.slot_button(GAMEPAD, "reset", PRIMARY).text == "X", "a used button swaps: camera Y, reset X")
	check(panel.status_text().contains("Reset (hold) takes X"), "the swap is explained: " + panel.status_text())
	check(_stored(primary, GAMEPAD_KEY, "camera") == [JOY_BUTTON_Y] and _stored(primary, GAMEPAD_KEY, "reset") == [JOY_BUTTON_X], "the swap is saved")

	var rear: Button = panel.slot_button(GAMEPAD, "rear_view", PRIMARY)
	check(await _walk(rear, true), "the D-pad reaches Look Behind")
	var generation := _generation(primary)
	pad_tap(JOY_BUTTON_A)
	pad_tap(JOY_BUTTON_BACK)
	check(not panel.is_listening() and rear.text == "RB" and panel.status_text().begins_with("Cancelled"), "Back cancels listening")
	pad_tap(JOY_BUTTON_A)
	pad_tap(JOY_BUTTON_DPAD_UP)
	check(not panel.is_listening() and rear.text == "RB" and panel.status_text().contains("D-pad is kept"), "the D-pad is refused as a binding: " + panel.status_text())
	check(_focus() == rear, "a refused D-pad press does not move focus")
	check(_generation(primary) == generation, "cancelling and refusing write nothing")

	var restore: Button = panel.restore_button(GAMEPAD)
	check(await _walk(restore, true), "the D-pad reaches Restore Defaults")
	pad_tap(JOY_BUTTON_A)
	check(restore.text == "Confirm Restore Defaults" and _generation(primary) == generation, "the first press only arms the restore")
	pad_tap(JOY_BUTTON_A)
	check(handbrake.text == "A" and camera.text == "X" and _stored(primary, GAMEPAD_KEY, "handbrake") == [JOY_BUTTON_A], "the second press restores and saves the defaults")

	check(await _walk(handbrake, true), "back to the handbrake")
	pad_tap(JOY_BUTTON_A)
	pad_tap(JOY_BUTTON_LEFT_SHOULDER)
	var pause: Button = panel.slot_button(GAMEPAD, "pause", PRIMARY)
	check(await _walk(pause, true), "the D-pad reaches Pause")
	pad_tap(JOY_BUTTON_A)
	pad_tap(JOY_BUTTON_A)
	check(pause.text == "Start" and panel.status_text().contains("Pause cannot use A"), "pause refuses A: " + panel.status_text())
	pad_tap(JOY_BUTTON_A)
	pad_tap(JOY_BUTTON_B)
	check(pause.text == "B" and _stored(primary, GAMEPAD_KEY, "pause") == [JOY_BUTTON_B], "pause moves to B and is saved")

	pad_tap(JOY_BUTTON_B)
	await process_frame
	check(not panel.visible and menu.get_node("Center").visible and button.has_focus(), "B closes the panel and returns to Controls")
	return true


# --- Keyboard only ----------------------------------------------------------

func _keyboard_only(menu: MainMenuPlaceholder, primary: String) -> void:
	var button := menu.find_child("ControlsButton", true, false) as Button
	button.grab_focus()
	tap(KEY_ENTER)
	await process_frame
	var panel = menu.get_node_or_null("Controls")
	check(panel.visible and _focus() == panel.slot_button(KEYBOARD, "steer_left", PRIMARY), "Enter opens the panel on the first binding")
	var throttle: Button = panel.slot_button(KEYBOARD, "throttle", PRIMARY)
	check(await _walk(throttle, false), "the arrows reach Accelerate")
	tap(KEY_ENTER)
	check(panel.is_listening() and throttle.text == "Press a key", "Enter on a binding listens for a key")
	tap(KEY_I)
	check(throttle.text == "I" and panel.slot_button(KEYBOARD, "throttle", ALTERNATE).text == "Up", "I becomes Accelerate, Up stays the alternate")
	check(_stored(primary, KEYBOARD_KEY, "throttle") == [KEY_I, KEY_UP], "the keyboard preset is saved")

	var camera: Button = panel.slot_button(KEYBOARD, "camera", PRIMARY)
	check(await _walk(camera, false), "the arrows reach Camera")
	tap(KEY_ENTER)
	tap(KEY_R)
	check(camera.text == "R" and panel.slot_button(KEYBOARD, "reset", PRIMARY).text == "C", "a used key swaps: camera R, reset C")
	check(_stored(primary, KEYBOARD_KEY, "reset") == [KEY_C], "the swap is saved")

	var brake: Button = panel.slot_button(KEYBOARD, "brake", PRIMARY)
	check(await _walk(brake, false), "the arrows reach Brake")
	var generation := _generation(primary)
	tap(KEY_ENTER)
	tap(KEY_ESCAPE)
	check(not panel.is_listening() and brake.text == "S" and panel.visible, "Esc cancels listening and keeps the panel open")
	tap(KEY_ENTER)
	tap(KEY_ENTER)
	check(not panel.is_listening() and brake.text == "S" and panel.status_text().contains("Enter is kept"), "Enter is refused: " + panel.status_text())
	tap(KEY_ENTER)
	panel._process(5.1)
	check(not panel.is_listening() and panel.status_text().contains("5 seconds"), "a five-second wait cancels: " + panel.status_text())
	check(_generation(primary) == generation, "cancelling and refusing write nothing")

	var pause: Button = panel.slot_button(KEYBOARD, "pause", PRIMARY)
	check(await _walk(pause, false), "the arrows reach Pause")
	tap(KEY_ENTER)
	tap(KEY_P)
	check(pause.text == "P", "pause moves to P")
	tap(KEY_ENTER)
	tap(KEY_ESCAPE)
	check(pause.text == "Esc" and panel.visible, "Esc binds on the Pause row")
	tap(KEY_ENTER)
	tap(KEY_P)
	check(_stored(primary, KEYBOARD_KEY, "pause") == [KEY_P], "pause P is saved")

	var clear: Button = panel.clear_button(KEYBOARD, "throttle")
	check(await _walk(clear, false), "the arrows reach Clear on Accelerate")
	tap(KEY_ENTER)
	check(panel.slot_button(KEYBOARD, "throttle", ALTERNATE).text == "-" and clear.disabled, "Clear removes the alternate")
	check(_stored(primary, KEYBOARD_KEY, "throttle") == [KEY_I], "the cleared alternate is saved")
	menu.get_viewport().gui_release_focus()
	panel.focus_first()
	tap(KEY_ESCAPE)
	await process_frame
	check(not panel.visible and menu.get_node("Center").visible and button.has_focus(), "Esc closes the panel")
	check(menu._profile_status.text.begins_with("Controls saved"), "the menu reports the save: " + menu._profile_status.text)


# --- Read-only profiles -----------------------------------------------------

func _read_only(menu: MainMenuPlaceholder, primary: String) -> void:
	var before := _read(primary)
	menu._select_profile_slot(0)
	var panel = await _open_panel(menu)
	check(_note(panel).begins_with("Guest"), "Guest sees why nothing is saved: " + _note(panel))
	check(panel.slot_button(KEYBOARD, "throttle", PRIMARY).text == "W", "Guest sees the default keyboard its races use")
	_check_inert(panel, "Guest")
	check(_read(primary) == before, "Guest writes nothing")
	panel.close_requested.emit()
	# Another slot that reaches these test paths has the wrong identity: the
	# menu makes it read-only.
	menu._select_profile_slot(2)
	panel = await _open_panel(menu)
	check(menu._profile_write_refused and _note(panel).contains("read-only"), "a read-only profile says so")
	_check_inert(panel, "a read-only profile")
	check(_read(primary) == before, "a read-only profile writes nothing")
	panel.close_requested.emit()


func _unsaved_profile() -> void:
	var primary := _folder("unsaved")
	var menu := await _open_menu(primary)
	var panel = await _open_panel(menu)
	if panel != null:
		check(_note(panel).contains("not saved yet"), "an unsaved profile says it uses the defaults")
		_check_inert(panel, "an unsaved profile")
	check(not FileAccess.file_exists(primary), "an unsaved profile stays unsaved")
	await _close_menu(menu)


func _check_inert(panel, label: String) -> void:
	var slot: Button = panel.slot_button(KEYBOARD, "throttle", PRIMARY)
	check(slot.disabled and panel.restore_button(GAMEPAD).disabled, "%s: bindings are disabled" % label)
	slot.pressed.emit()
	check(not panel.is_listening(), "%s: a binding never listens" % label)
	check(panel.close_button().has_focus(), "%s: focus starts on Close" % label)


# --- Round trip into a race ---------------------------------------------------

func _round_trip(primary: String) -> void:
	var menu := await _open_menu(primary)
	check(menu._has_valid_profile, "a fresh menu reloads the profile")
	var panel = await _open_panel(menu)
	if panel != null:
		check(panel.slot_button(KEYBOARD, "throttle", PRIMARY).text == "I" and panel.slot_button(GAMEPAD, "handbrake", PRIMARY).text == "LB", "the reloaded panel shows the saved bindings")
		panel.close_requested.emit()
	var snapshot: Dictionary = FlowScene.profile_snapshot
	check(snapshot.get("control_presets", {}).has(KEYBOARD_KEY) and snapshot["control_presets"].has(GAMEPAD_KEY), "the menu publishes the saved presets")
	var practice := PracticeKeyboardPreset.from_profile_snapshot(snapshot, FlowScene.has_valid_profile)
	check(practice.ok and practice.preset.bindings["throttle"] == [KEY_I], "the DriveLab tutorial reads the saved keyboard preset")
	menu._time_attack_button.pressed.emit()
	await process_frame
	await process_frame
	var world := current_scene as RaceWorld
	check(world != null and world._initialized, "Time Attack starts from the reloaded menu")
	if world == null or not world._initialized:
		return
	world.set_physics_process(false)
	if world.paused:
		world.toggle_pause()
	for _tick in PAST_GO_TICKS:
		world.advance_fixed_tick()
	check(world.simulation.state.phase == RaceState.Phase.RUNNING, "the race reaches GO")
	key(KEY_I, true)
	check(world._keyboard_command().throttle == 1.0, "I accelerates")
	key(KEY_I, false)
	key(KEY_W, true)
	check(world._keyboard_command().throttle == 0.0, "W no longer accelerates")
	key(KEY_W, false)
	pad(JOY_BUTTON_LEFT_SHOULDER, true)
	check(world._controller_command().handbrake == 1.0, "LB is the pad handbrake")
	pad(JOY_BUTTON_LEFT_SHOULDER, false)
	pad(JOY_BUTTON_A, true)
	check(world._controller_command().handbrake == 0.0, "A is no longer the pad handbrake")
	pad(JOY_BUTTON_A, false)

	tap(KEY_ESCAPE)
	check(not world.paused, "Esc no longer pauses")
	tap(KEY_P)
	check(world.paused, "P pauses")
	check(world._flow_button_texts().has("Pause / Resume (P)"), "the pause prompt names P: %s" % [world._flow_button_texts()])
	world._on_button("menu")
	check(world._confirm_keep.text == "Back to Pause Menu (P)", "the leave confirm names P: " + world._confirm_keep.text)
	tap(KEY_P)
	tap(KEY_P)
	check(not world.paused, "P closes the confirm and resumes")
	pad_tap(JOY_BUTTON_START)
	check(not world.paused, "Start no longer pauses")
	pad_tap(JOY_BUTTON_B)
	check(world.paused and world._flow_button_texts().has("Pause / Resume (B)"), "B pauses and the prompt follows the pad: %s" % [world._flow_button_texts()])
	pad_tap(JOY_BUTTON_BACK)
	check(world._confirm_keep.text == "Back to Pause Menu (Back)", "a pad-opened confirm names Back: " + world._confirm_keep.text)
	pad_tap(JOY_BUTTON_BACK)
	pad_tap(JOY_BUTTON_B)
	check(not world.paused, "B resumes")
	world._rebuild_buttons(RaceWorld.ButtonSet.RESULTS)
	check(world._flow_button_texts() == ["Retry (Y)", "Return to Menu (Back)"], "results name the pad bindings: %s" % [world._flow_button_texts()])
	var retry := world._buttons.get_child(world._buttons.get_child_count() - 2) as Button
	retry.grab_focus()
	key(KEY_I, true)
	key(KEY_I, false)
	check(world._flow_button_texts() == ["Retry (C)", "Return to Menu (P)"], "a key press renames them for the keyboard: %s" % [world._flow_button_texts()])
	check(retry.has_focus(), "renaming keeps focus")
	world._rebuild_buttons(RaceWorld.ButtonSet.RACING)
	current_scene = null
	world.queue_free()
	await process_frame


# --- Unusable saved controls (round 2) ---------------------------------------

## Menu entries that leave for a race, by refusal title.
const ENTRIES := [
	["Quick Race", "_on_race_graybox_pressed"], ["Time Attack", "_on_time_attack_pressed"],
	["Arcade Rush", "_on_arcade_rush_pressed"], ["Practice", "_on_practice_pressed"],
	["Career", "_on_career_pressed"], ["Tutorial", "_on_tutorial_pressed"],
	["Local lobby", "_on_local_lobby_pressed"],
]
const BROKEN_PAD_KEY := "device:gamepad:0:tools-guid"
const KEPT_PAD_KEY := "device:gamepad:3:kept-guid"


func _unusable_controls() -> void:
	var primary := _folder("unusable")
	var menu := await _open_menu(primary)
	menu._on_save_pressed()
	await _close_menu(menu)
	# Tools write: a keyboard entry made for a controller, a controller preset
	# whose pause no pad can send, a broken entry for one controller and a
	# usable one for another.
	var session := Session.new(primary, primary + ".bak", ID, "controls-check", null)
	var loaded := session.load()
	var tools: Dictionary = loaded.profile.duplicate(true)
	var no_pause := BindingPreset.gamepad_default().to_dictionary()
	no_pause["bindings"]["pause"] = [JOY_BUTTON_MAX]
	var kept := BindingPreset.gamepad_default().to_dictionary()
	kept["deadzone"] = 0.3
	tools["control_presets"] = {
		KEYBOARD_KEY: BindingPreset.gamepad_default().to_dictionary(), GAMEPAD_KEY: no_pause,
		BROKEN_PAD_KEY: BindingPreset.keyboard_default().to_dictionary(), KEPT_PAD_KEY: kept,
	}
	tools["generation"] = int(tools["generation"]) + 1
	var written := session.save(tools)
	check(loaded.ok and written.ok, "setup: tools write unusable presets: " + written.message)
	menu = await _open_menu(primary)
	check(menu._has_valid_profile and not menu._profile_write_refused, "a profile with unusable saved controls still loads")
	var before := _read(primary)
	FlowScene.tutorial_enabled = false
	for entry: Array in ENTRIES:
		menu._profile_status.text = ""
		menu.call(entry[1])
		await process_frame
		if current_scene != menu:
			check(false, "%s stays in the menu when the saved controls cannot be used" % entry[0])
			await _leave_started_scene()
			return
		var text: String = menu._profile_status.text
		check(text.begins_with(entry[0] + " refused") and text.contains("keyboard") and text.contains("Repair Saved Controls"), "%s refuses in the menu, naming the controls and the repair: %s" % [entry[0], text])
	check(_read(primary) == before, "the refusals write nothing")
	check(not FlowScene.tutorial_enabled, "a refused Tutorial click leaves tutorial mode off")

	# Keyboard only, and read-only after a session conflict: another writer
	# saves first, so Enter twice asks for the repair and it is refused.
	var other := Session.new(primary, primary + ".bak", ID, "other-writer", null)
	var advanced: Dictionary = menu._profile.duplicate(true)
	advanced["generation"] = int(advanced["generation"]) + 1
	check(other.load().ok and other.save(advanced).ok, "setup: another writer saves the profile first")
	before = _read(primary)
	var controls := menu.find_child("ControlsButton", true, false) as Button
	controls.grab_focus()
	tap(KEY_ENTER)
	await process_frame
	var panel = menu.get_node_or_null("Controls")
	var repair: Button = panel.repair_button() if panel != null and panel.has_method("repair_button") else null
	check(repair != null and repair.visible and not repair.disabled and _focus() == repair, "Enter opens Controls on Repair Saved Controls")
	if repair == null:
		await _close_menu(menu)
		return
	tap(KEY_ENTER)
	check(repair.text == "Confirm Repair" and _read(primary) == before, "the first Enter only arms the repair")
	tap(KEY_ENTER)
	check(_read(primary) == before and menu._profile_write_refused, "the second Enter asks for the repair; over a newer save it is refused and writes nothing")
	check(repair.visible and repair.disabled and panel.status_text().begins_with("Not saved") and _note(panel).contains("read-only"), "the read-only profile can no longer repair, and says so: " + panel.status_text())
	tap(KEY_ESCAPE)
	await process_frame
	menu._load_profile()
	check(not menu._profile_write_refused, "reloading makes the profile writable again")

	# Controller only: the repair is the one thing the panel offers.
	panel = await _open_panel(menu)
	var status: String = panel.status_text()
	check(repair.visible and not repair.disabled and _focus() == repair, "Repair Saved Controls is offered and takes focus")
	check(status.contains("The saved keyboard controls cannot be used") and status.contains("The saved controller controls cannot be used: Pause is bound to button code %d" % JOY_BUTTON_MAX) and status.contains(BROKEN_PAD_KEY) and not status.contains(KEPT_PAD_KEY), "every unusable entry is named, and only those: " + status)
	check(panel.slot_button(KEYBOARD, "throttle", PRIMARY).disabled and panel.slot_button(GAMEPAD, "pause", PRIMARY).disabled and panel.restore_button(KEYBOARD).disabled, "bindings and Restore Defaults wait for the repair")
	var generation := _generation(primary)
	pad_tap(JOY_BUTTON_A)
	check(repair.text == "Confirm Repair" and _generation(primary) == generation, "the first A only arms the repair")
	pad_tap(JOY_BUTTON_A)
	check(_generation(primary) == generation + 1 and panel.status_text().begins_with("Saved. Repaired:"), "the second A saves the repair: " + panel.status_text())
	var presets: Dictionary = _loaded(primary).get("control_presets", {})
	check(String(presets.get(KEYBOARD_KEY, {}).get("device_kind", "")) == "keyboard" and _stored(primary, KEYBOARD_KEY, "pause") == [KEY_ESCAPE] and _stored(primary, KEYBOARD_KEY, "throttle") == [KEY_W, KEY_UP], "the keyboard entry holds the default keys")
	check(_stored(primary, GAMEPAD_KEY, "pause") == [JOY_BUTTON_START], "the controller preset pauses on Start again")
	check(not presets.has(BROKEN_PAD_KEY) and presets.has(KEPT_PAD_KEY) and is_equal_approx(float(presets[KEPT_PAD_KEY].get("deadzone", 0.0)), 0.3), "the broken single-controller entry is gone; the usable one is kept")
	check(not repair.visible and not panel.slot_button(KEYBOARD, "throttle", PRIMARY).disabled and _focus() == panel.slot_button(KEYBOARD, "steer_left", PRIMARY), "bindings work again and focus moves to the first one")
	check(menu._profile_status.text.begins_with("Controls saved"), "the menu reports the save: " + menu._profile_status.text)
	pad_tap(JOY_BUTTON_B)
	await process_frame

	# Join proceeds now and opens the Driving Lab without its tutorial; the
	# same with the Driving Lab tutorial flag left on (labs set it).
	for stale: bool in [false, true]:
		# Each Join starts from a fresh game flow, as from the title screen.
		FlowScene.flow = GameFlow.new()
		if stale:
			FlowScene.tutorial_enabled = true
			menu = await _open_menu(primary)
		menu._on_join_pressed()
		await process_frame
		var label := "after a Tutorial session" if stale else "after the refused Tutorial click"
		check(current_scene != menu and current_scene is FlowScene and not FlowScene.tutorial_enabled, "%s, a plain Join opens the Driving Lab without the tutorial" % label)
		await _leave_started_scene()
	FlowScene.flow = GameFlow.new()
	menu = await _open_menu(primary)
	menu._on_time_attack_pressed()
	await process_frame
	await process_frame
	var world := current_scene as RaceWorld
	check(world != null and world._initialized, "after the repair, Time Attack starts")
	await _leave_started_scene()


## A race or screen that replaced the menu goes; the menu is already freed.
func _leave_started_scene() -> void:
	await process_frame
	var started := current_scene
	current_scene = null
	if is_instance_valid(started):
		started.queue_free()
	await process_frame


# --- Helpers ----------------------------------------------------------------

func _open_menu(primary: String) -> MainMenuPlaceholder:
	FlowScene.selected_profile_slot = 1
	var menu := MENU.instantiate() as MainMenuPlaceholder
	menu._primary_path = primary
	menu._backup_path = primary + ".bak"
	root.add_child(menu)
	current_scene = menu
	await process_frame
	return menu


func _close_menu(menu: MainMenuPlaceholder) -> void:
	if current_scene == menu:
		current_scene = null
	if is_instance_valid(menu):
		menu.queue_free()
	await process_frame


func _open_panel(menu: MainMenuPlaceholder):
	var button := menu.find_child("ControlsButton", true, false) as Button
	check(button != null, "the menu has a Controls button")
	if button == null:
		return null
	button.grab_focus()
	pad_tap(JOY_BUTTON_A)
	await process_frame
	return menu.get_node_or_null("Controls")


func _note(panel) -> String:
	var label := panel.find_child("Note", true, false) as Label if panel != null else null
	return label.text if label != null else ""


func _focus() -> Control:
	return root.gui_get_focus_owner()


## Move focus to `target` with the D-pad (`gamepad`) or the arrow keys,
## one press at a time towards it, as a player would.
func _walk(target: Control, gamepad: bool) -> bool:
	await process_frame
	for _step in 40:
		var focus := _focus()
		if focus == target:
			return true
		if focus == null:
			return false
		var delta := target.get_global_rect().get_center() - focus.get_global_rect().get_center()
		var down := delta.y > 0.0
		var right := delta.x > 0.0
		if absf(delta.y) > 4.0:
			if gamepad:
				pad_tap(JOY_BUTTON_DPAD_DOWN if down else JOY_BUTTON_DPAD_UP)
			else:
				tap(KEY_DOWN if down else KEY_UP)
		elif gamepad:
			pad_tap(JOY_BUTTON_DPAD_RIGHT if right else JOY_BUTTON_DPAD_LEFT)
		else:
			tap(KEY_RIGHT if right else KEY_LEFT)
	return _focus() == target


func _loaded(primary: String) -> Dictionary:
	var loaded := Session.new(primary, primary + ".bak", ID, "controls-check", null).load()
	return loaded.profile if loaded.ok else {}


func _generation(primary: String) -> int:
	return int(_loaded(primary).get("generation", -1))


func _stored(primary: String, key: String, action: String) -> Array:
	var presets: Dictionary = _loaded(primary).get("control_presets", {})
	var codes: Array = []
	for code: Variant in presets.get(key, {}).get("bindings", {}).get(action, []):
		codes.append(int(code))
	return codes


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tap(code: Key) -> void:
	key(code, true)
	key(code, false)


func pad(button: int, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func pad_tap(button: int) -> void:
	pad(button, true)
	pad(button, false)


func _folder(label: String) -> String:
	_serial += 1
	var folder := _root.path_join("%02d-%s" % [_serial, label])
	DirAccess.make_dir_recursive_absolute(folder)
	return folder.path_join("profile.json")


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "<absent>"


func _remove_tree(path: String) -> void:
	if not path.begins_with(ProjectSettings.globalize_path("user://")):
		return
	for directory in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(directory))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
