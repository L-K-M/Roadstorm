extends SceneTree
## ci-timeout: 600
## Race prompts name the active device's remapped bindings
## (docs/GAME_DESIGN.md:9 "prompts follow the active device"):
## - a local race whose keyboard host has pause on P and reset on T shows P
##   and T in the pause, leave-confirm and results prompts, and P pauses;
## - a pad host with pause on B and reset on X shows B, X and Back;
## - a solo race with no saved preset shows the old default prompts, and
##   switches them in place, keeping focus, between Esc / R (keyboard) and
##   Start / Y / Back (pad) as the player changes device;
## - Practice, Quick Race and Arcade Rush read the published profile's saved
##   keyboard and controller presets: P pauses, and the prompts name P and B.
## Synthetic events only: no hardware, no human.
## Run with: godot --headless --path <checkout> --script tests/presentation/test_remap_prompts.gd

const RACE := preload("res://scenes/race.tscn")
const AUDIO_SETTLE_S := 0.5
const HOST := 0
const GUEST := 2
## Solo modes beyond the Time Attack round trip in test_controls_panel.gd.
const SOLO_MODES: Array[String] = ["practice", "quick_race", "arcade_rush"]

var checks := 0
var failures: Array[String] = []
var world: RaceWorld


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	var keys := BindingPreset.keyboard_default().to_dictionary()
	keys["bindings"]["pause"] = [KEY_P]
	keys["bindings"]["reset"] = [KEY_T]
	if await _start_local(keys, {}):
		_keyboard_host()
	await _close()
	var buttons := BindingPreset.gamepad_default().to_dictionary()
	buttons["bindings"]["pause"] = [JOY_BUTTON_B]
	buttons["bindings"]["reset"] = [JOY_BUTTON_X]
	buttons["bindings"]["camera"] = [JOY_BUTTON_Y]
	if await _start_local({}, buttons):
		_pad_host()
	await _close()
	if await _start_solo():
		await _solo_defaults()
	await _close()
	var profile := ProfileSchemaV2.default_profile()
	profile["control_presets"] = {"device:keyboard:": keys, "kind:gamepad": buttons}
	for mode in SOLO_MODES:
		if await _start_solo(mode, profile):
			_solo_saved(mode)
		await _close()
	FlowScene.profile_snapshot = {}
	await create_timer(AUDIO_SETTLE_S).timeout
	print("REMAP_PROMPTS_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() and checks > 0 else 1)


func _keyboard_host() -> void:
	check(texts() == ["Pause / Resume (P)", "Return to Menu"], "the racing prompt names the host's P: %s" % [texts()])
	tap(KEY_ESCAPE)
	check(not world.paused, "the host's Esc no longer pauses")
	tap(KEY_P)
	check(world.paused, "the host's P pauses")
	world._on_button("menu")
	check(world._confirm_keep.text == "Back to Pause Menu (P)", "the leave confirm names P: " + world._confirm_keep.text)
	tap(KEY_P)
	check(not bool(world.ownership_report()["abandon_confirm_open"]) and world.paused, "P closes the confirm")
	world._rebuild_buttons(RaceWorld.ButtonSet.RESULTS)
	check(texts() == ["Rematch (T)", "Return to Menu (P)"], "results name the host's T and P: %s" % [texts()])


func _pad_host() -> void:
	check(texts() == ["Pause / Resume (B)", "Return to Menu (Back)"], "the racing prompt names the pad host's B: %s" % [texts()])
	world._local_controls.request_pause()
	world._apply_local_pause()
	world._on_button("menu")
	check(world._confirm_keep.text == "Back to Pause Menu (Back)", "the pad host's confirm names Back: " + world._confirm_keep.text)
	world._cancel_abandon_confirm()
	world._rebuild_buttons(RaceWorld.ButtonSet.RESULTS)
	check(texts() == ["Rematch (X)", "Return to Menu (Back)"], "results name the pad host's X and Back: %s" % [texts()])


func _solo_defaults() -> void:
	check(texts() == ["Pause / Resume (Esc)", "Restart Run", "Return to Menu"], "solo defaults are unchanged: %s" % [texts()])
	tap(KEY_ESCAPE)
	check(world.paused and texts()[0] == "Pause / Resume (Esc)", "Esc pauses")
	# Let the rebuilt pause menu lay out before moving focus through it.
	await process_frame
	var focus := world.get_viewport().gui_get_focus_owner()
	pad(JOY_BUTTON_DPAD_DOWN, true)
	pad(JOY_BUTTON_DPAD_DOWN, false)
	var moved := world.get_viewport().gui_get_focus_owner()
	check(moved != focus and moved is Button, "the D-pad moves through the pause menu")
	check(texts() == ["Pause / Resume (Start)", "Restart Run", "Return to Menu (Back)"], "a pad press renames the prompts for the pad: %s" % [texts()])
	check(world.get_viewport().gui_get_focus_owner() == moved, "renaming keeps focus")
	world._on_button("menu")
	check(world._confirm_keep.text == "Back to Pause Menu (Back)", "the confirm names Back for the pad")
	key(KEY_SHIFT, true)
	key(KEY_SHIFT, false)
	check(world._confirm_keep.text == "Back to Pause Menu (Esc)", "a key press renames the open confirm for the keyboard: " + world._confirm_keep.text)
	tap(KEY_ESCAPE)
	tap(KEY_ESCAPE)
	check(not world.paused, "Esc closes the confirm and resumes")
	world._rebuild_buttons(RaceWorld.ButtonSet.RESULTS)
	check(texts() == ["Retry (R)", "Return to Menu (Esc)"], "solo default results prompts are unchanged: %s" % [texts()])
	pad(JOY_BUTTON_START, false)
	trigger(0.3)
	check(texts()[0] == "Retry (R)", "a light trigger touch or a release does not switch prompts")
	trigger(0.9)
	check(texts() == ["Retry (Y)", "Return to Menu (Back)"], "a deliberate trigger press does: %s" % [texts()])
	trigger(0.0)


func _solo_saved(mode: String) -> void:
	var pause_keys: Array[int] = []
	for event: InputEvent in InputMap.action_get_events("race_pause"):
		if event is InputEventKey:
			pause_keys.append(int((event as InputEventKey).physical_keycode))
	check(pause_keys == [KEY_P], "%s: the race's pause key is the saved P: %s" % [mode, pause_keys])
	check(texts()[0] == "Pause / Resume (P)", "%s: the pause prompt names P: %s" % [mode, texts()])
	tap(KEY_P)
	check(world.paused, mode + ": P pauses")
	tap(KEY_P)
	check(not world.paused, mode + ": P resumes")
	trigger(0.9)
	trigger(0.0)
	check(texts()[0] == "Pause / Resume (B)", "%s: after the pad, the prompt names the saved B: %s" % [mode, texts()])


func trigger(value: float) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.device = 0
	motion.axis = JOY_AXIS_TRIGGER_RIGHT
	motion.axis_value = value
	Input.parse_input_event(motion)
	Input.flush_buffered_events()


func texts() -> Array[String]:
	return world._flow_button_texts()


func _start_local(p_keyboard: Dictionary, p_pad: Dictionary) -> bool:
	FlowScene.profile_snapshot = {}
	var course_revision := ""
	for entry: Dictionary in CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")["entries"]:
		if entry["course_id"] == "course.riviera_run":
			course_revision = entry["revision"]
	var car_revision := ""
	for entry: Dictionary in CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")["entries"]:
		if entry["car_id"] == "car.sparrow":
			car_revision = entry["revision"]
	var pad_device := PlayerRoster.Device.gamepad(1, "prompts-guid", "Prompts Pad")
	var keyboard := PlayerRoster.Device.keyboard()
	var pad_host := p_keyboard.is_empty()
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run", "course_revision": course_revision,
		"host_slot": HOST, "players": [
			_player(HOST, pad_device if pad_host else keyboard, p_pad if pad_host else p_keyboard, car_revision),
			_player(GUEST, keyboard if pad_host else pad_device, {}, car_revision)],
		"stock_loaners": true, "career_rewards": false,
	})
	check(checked.ok, "local lineup validates: " + checked.message)
	if not checked.ok:
		return false
	world = RACE.instantiate() as RaceWorld
	world.local_config = checked.config
	return await _enter()


func _start_solo(mode := "time_attack", profile := {}) -> bool:
	FlowScene.profile_snapshot = profile
	var config := EventConfig.default_config()
	config.mode = mode
	config.course_id = "course.riviera_run"
	config.car_id = "car.balanced_starter"
	if mode != "quick_race":
		config.participant_count = 1
		config.seeded_grid = false
	if mode == "practice":
		config.finish_policy = "free_run"
	check(bool(EventConfig.validate(config)["ok"]), mode + " config validates")
	world = RACE.instantiate() as RaceWorld
	world.event_config = config
	return await _enter()


func _enter() -> bool:
	root.add_child(world)
	current_scene = world
	await process_frame
	await process_frame
	check(world._initialized, "race initializes: " + world.setup_error)
	if not world._initialized:
		return false
	world.set_physics_process(false)
	if world.paused:
		world.toggle_pause()
	return true


func _player(slot: int, device: PlayerRoster.Device, preset: Dictionary, car_revision: String) -> Dictionary:
	var kind := "keyboard" if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad"
	return {
		"slot": slot, "device_id": device.id(), "device_kind": kind,
		"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
		"car_id": "car.sparrow", "car_revision": car_revision, "ready": true,
		"settings": PlayerRoster.SlotSettings.new().to_dictionary(),
		"binding_preset": preset if not preset.is_empty() else BindingPreset.for_device(device.kind).to_dictionary(),
		"control_preference": {"mapping_id": device.default_mapping_id(), "deadzone": 0.15},
	}


func _close() -> void:
	current_scene = null
	if is_instance_valid(world):
		world.queue_free()
	await process_frame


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
