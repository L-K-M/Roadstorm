extends SceneTree

const GAME := "res://scenes/game.tscn"
const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")
const PracticeKeyboardPresetScript := preload("res://src/input/practice_keyboard_preset.gd")
const KEYBOARD_FINGERPRINT := "device:keyboard:"

var checks := 0
var failures: Array[String] = []
var records: Array = []
var negative_mode := false


func _initialize() -> void:
	negative_mode = "--expect-failure" in OS.get_cmdline_user_args()
	_run.call_deferred()


func _run() -> void:
	_check(String(Engine.get_version_info()["hash"]).begins_with("ed1daf0bf"), "pinned engine")
	_check(ResourceLoader.exists(GAME), "real game scene exists")
	_resolver_cases()
	if negative_mode:
		_check(false, "deliberate failure proof")
		_finish()
		return
	var default_profile := ProfileSchemaV2.default_profile()
	var default_game := await _start_game(default_profile, false, true)
	await _default_case(default_game)
	await _stop_game(default_game)
	var custom := _custom_preset()
	var custom_game := await _start_game(_profile_with_preset(custom), true, true)
	await _remapped_case(custom_game, custom)
	await _stop_game(custom_game)
	var invalid_profile := _profile_with_preset(custom)
	invalid_profile["checksum"] = "0".repeat(64)
	var invalid_game := await _start_game(invalid_profile, true, true)
	await _invalid_case(invalid_game)
	await _stop_game(invalid_game)
	records.append({"case": "invalid", "checks": checks})
	_finish()


func _resolver_cases() -> void:
	var defaults := BindingPreset.keyboard_default()
	var missing := PracticeKeyboardPresetScript.from_profile_snapshot({}, false)
	_check(missing.ok and missing.used_default and missing.code == "missing_snapshot", "missing snapshot explicitly uses defaults")
	_check(missing.preset.to_dictionary() == defaults.to_dictionary(), "missing snapshot preserves default bindings")
	var inconsistent := PracticeKeyboardPresetScript.from_profile_snapshot({}, true)
	_check(not inconsistent.ok and inconsistent.code == "invalid_profile", "valid flag with missing snapshot fails closed")
	var unvalidated := PracticeKeyboardPresetScript.from_profile_snapshot(_profile_with_preset(_custom_preset()), false)
	_check(unvalidated.ok and unvalidated.used_default and unvalidated.code == "unvalidated_snapshot", "unvalidated snapshot cannot install saved bindings")
	_check(unvalidated.preset.to_dictionary() == defaults.to_dictionary(), "unvalidated snapshot keeps default bindings")
	var no_preset := PracticeKeyboardPresetScript.from_profile_snapshot(ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile, true)
	_check(no_preset.ok and no_preset.used_default and no_preset.code == "missing_preset", "validated profile without keyboard preset explicitly uses defaults")
	var custom := _custom_preset()
	var restored := PracticeKeyboardPresetScript.from_profile_snapshot(_profile_with_preset(custom), true)
	_check(restored.ok and not restored.used_default and restored.code == "profile", "validated keyboard preset is consumed")
	_check(restored.preset.to_dictionary() == custom.to_dictionary(), "saved preset survives validation and reconstruction")
	var invalid_preset_profile := ProfileSchemaV2.default_profile()
	var invalid_stored := custom.to_dictionary()
	invalid_stored["bindings"]["throttle"] = [Key.KEY_H]
	invalid_preset_profile["control_presets"][KEYBOARD_FINGERPRINT] = invalid_stored
	invalid_preset_profile["checksum"] = ProfileSchemaV2.checksum_for(invalid_preset_profile)
	var invalid_preset := PracticeKeyboardPresetScript.from_profile_snapshot(invalid_preset_profile, true)
	_check(not invalid_preset.ok and invalid_preset.code == "invalid_profile", "invalid stored preset is refused by ProfileSchemaV2")
	_check(invalid_preset.preset == null, "invalid stored preset never reaches DriveLab")
	records.append({"case": "resolver", "checks": checks})


func _default_case(game: GamePlaceholder) -> void:
	var lab := game._drive_lab
	_check(game._controls_ready, "default Practice controls become ready")
	_check(lab.command_mode == DriveLab.CommandMode.KEYBOARD, "default Practice keeps keyboard mode")
	_check(lab.keyboard_preset().to_dictionary() == BindingPreset.keyboard_default().to_dictionary(), "default Practice uses BindingPreset keyboard defaults")
	_check(game.get_node("GameOverlay/BackHint").text == "Esc - pause / confirm", "default pause hint is unchanged")
	var expected_prompts := [
		"1/6  Accelerate: hold W or Up",
		"2/6  Brake: hold S or Down",
		"3/6  Take a bend: steer with A / D",
		"4/6  Initiate drift above 12 m/s: steer and tap Space (handbrake) or brake",
		"5/6  Recover: let the car return to grip",
		"6/6  Reset: hold R for one second, or choose Reset Car from Escape",
	]
	for step in range(expected_prompts.size()):
		_check(_prompt(game._tutorial, step) == expected_prompts[step], "default tutorial prompt %d is unchanged" % step)
	for code in [Key.KEY_W, Key.KEY_UP]:
		var command := _command_for_key(lab, code)
		_check(command.throttle == 1.0, "default throttle key %d" % code)
	for code in [Key.KEY_S, Key.KEY_DOWN]:
		var command := _command_for_key(lab, code)
		_check(command.brake == 1.0, "default brake key %d" % code)
	var handbrake := _command_for_key(lab, Key.KEY_SPACE)
	_check(handbrake.handbrake == 1.0 and handbrake.brake == 0.0, "default Space remains handbrake only")
	for code in [Key.KEY_A, Key.KEY_LEFT]:
		var command := _command_for_key(lab, code)
		_check(command.steer < 0.0, "default left key %d" % code)
	for code in [Key.KEY_D, Key.KEY_RIGHT]:
		var command := _command_for_key(lab, code)
		_check(command.steer > 0.0, "default right key %d" % code)
	lab._clear_keyboard_lifecycle_state()
	lab._keys[Key.KEY_A] = true
	var first: DriverCommand = lab._sample_keyboard_command()
	_check(absf(first.steer + DriveLab.DT * 4.0) < 1e-9, "default keyboard steering still ramps at 4 units per second")
	game._input(_key_event(Key.KEY_ESCAPE, true))
	_check(game._paused, "default Escape still opens pause")
	game._input(_key_event(Key.KEY_ESCAPE, true))
	_check(not game._paused, "default Escape still resumes pause")
	records.append({"case": "default", "checks": checks})


func _remapped_case(game: GamePlaceholder, custom: BindingPreset) -> void:
	var lab := game._drive_lab
	_check(game._controls_ready, "remapped Practice controls become ready")
	_check(lab.keyboard_preset().to_dictionary() == custom.to_dictionary(), "DriveLab receives the saved remapped preset")
	_check(game._tutorial.preset.to_dictionary() == custom.to_dictionary(), "tutorial receives the same remapped preset")
	_check(game.get_node("GameOverlay/BackHint").text == "P - pause / confirm", "pause hint follows the saved pause binding")
	var old_throttle := _command_for_key(lab, Key.KEY_W)
	_check(old_throttle.throttle == 0.0, "default throttle no longer drives a remapped Practice")
	var throttle := _command_for_key(lab, Key.KEY_I)
	_check(throttle.throttle == 1.0, "remapped throttle drives Practice")
	var old_brake := _command_for_key(lab, Key.KEY_S)
	_check(old_brake.brake == 0.0, "default brake no longer drives a remapped Practice")
	var brake := _command_for_key(lab, Key.KEY_K)
	_check(brake.brake == 1.0, "remapped brake drives Practice")
	var old_handbrake := _command_for_key(lab, Key.KEY_SPACE)
	_check(old_handbrake.handbrake == 0.0, "default handbrake no longer drives a remapped Practice")
	var handbrake := _command_for_key(lab, Key.KEY_J)
	_check(handbrake.handbrake == 1.0 and handbrake.brake == 0.0, "remapped handbrake drives Practice")
	var old_left := _command_for_key(lab, Key.KEY_A)
	_check(old_left.steer == 0.0, "default left no longer steers a remapped Practice")
	var left := _command_for_key(lab, Key.KEY_H)
	_check(left.steer < 0.0, "remapped left steers Practice")
	var old_right := _command_for_key(lab, Key.KEY_D)
	_check(old_right.steer == 0.0, "default right no longer steers a remapped Practice")
	var right := _command_for_key(lab, Key.KEY_L)
	_check(right.steer > 0.0, "remapped right steers Practice")
	lab._clear_keyboard_lifecycle_state()
	lab._keys[Key.KEY_H] = true
	var first: DriverCommand = lab._sample_keyboard_command()
	_check(absf(first.steer + DriveLab.DT * 4.0) < 1e-9, "remapped keyboard preserves the digital steering ramp")
	for index in range(14):
		lab._sample_keyboard_command()
	_check(absf(lab._sample_keyboard_command().steer + 1.0) < 1e-9, "remapped keyboard reaches full left lock through the ramp")
	lab._keys[Key.KEY_H] = false
	var release: DriverCommand = lab._sample_keyboard_command()
	_check(release.steer > -1.0 and release.steer < 0.0, "remapped keyboard release still ramps back to center")
	lab._clear_keyboard_lifecycle_state()
	lab._keyboard_controls.clear_lifecycle_state()
	lab._keys[Key.KEY_H] = true
	lab._keys[Key.KEY_L] = true
	_check(lab._sample_keyboard_command().steer == 0.0, "simultaneous remapped steering inputs still cancel")
	var camera_before := lab.camera_mode_cycles
	lab._unhandled_input(_key_event(Key.KEY_C, true))
	_check(lab.camera_mode_cycles == camera_before, "default camera key is inactive after remapping")
	lab._unhandled_input(_key_event(Key.KEY_Y, true))
	_check(lab.camera_mode_cycles == camera_before + 1, "remapped camera key cycles the existing camera")
	lab._unhandled_input(_key_event(Key.KEY_SHIFT, true))
	_check(not lab.is_rear_view_held(), "default rear-view key is inactive after remapping")
	lab._unhandled_input(_key_event(Key.KEY_T, true))
	_check(lab.is_rear_view_held(), "remapped rear-view key holds the existing camera")
	lab._unhandled_input(_key_event(Key.KEY_T, false))
	_check(not lab.is_rear_view_held(), "remapped rear-view release restores the camera")
	game._input(_key_event(Key.KEY_P, false))
	game._input(_key_event(Key.KEY_P, true))
	_check(game._paused, "remapped pause key opens the existing pause overlay")
	game._input(_key_event(Key.KEY_P, false))
	game._input(_key_event(Key.KEY_P, true))
	_check(not game._paused, "remapped pause key resumes the existing pause overlay")
	var expected_prompts := [
		"1/6  Accelerate: hold I",
		"2/6  Brake: hold K",
		"3/6  Take a bend: steer with H / L",
		"4/6  Initiate drift above 12 m/s: steer and tap J (handbrake) or brake",
		"5/6  Recover: let the car return to grip",
		"6/6  Reset: hold U for one second, or choose Reset Car from P",
	]
	for step in range(expected_prompts.size()):
		_check(_prompt(game._tutorial, step) == expected_prompts[step], "remapped tutorial prompt %d matches DriveLab bindings" % step)
	_check(_prompt(game._tutorial, 0).contains("I") and not _prompt(game._tutorial, 0).contains("W or Up"), "throttle prompt does not retain the default key")
	_check(_prompt(game._tutorial, 3).contains("J") and not _prompt(game._tutorial, 3).contains("Space"), "handbrake prompt does not retain the default key")
	_check(_prompt(game._tutorial, 5).contains("hold U") and not _prompt(game._tutorial, 5).contains("hold R"), "reset prompt does not retain the default key")
	await _reset_and_focus_case(lab)
	var before_preset := lab.keyboard_preset().to_dictionary()
	var bad := BindingPreset.keyboard_default()
	bad.bindings["throttle"] = [Key.KEY_A]
	_check(not lab.set_keyboard_preset(bad), "DriveLab refuses a conflicting mutable preset")
	_check(lab.keyboard_preset().to_dictionary() == before_preset, "failed preset replacement is atomic")
	FlowSceneScript.profile_snapshot["control_presets"][KEYBOARD_FINGERPRINT]["bindings"]["throttle"] = [Key.KEY_W]
	FlowSceneScript.has_valid_profile = false
	_check(lab.keyboard_preset().to_dictionary() == custom.to_dictionary(), "later profile snapshot mutation cannot change active Practice input")
	_check(_prompt(game._tutorial, 0).contains("I"), "later profile snapshot mutation cannot change active tutorial labels")
	await _scripted_case(lab)
	records.append({"case": "remapped", "checks": checks})


func _reset_and_focus_case(lab: DriveLab) -> void:
	lab.reset_to_authored_start()
	var reset_before := lab.reset_count
	lab._keys[Key.KEY_U] = true
	for index in range(59):
		lab._sample_keyboard_command()
	_check(lab.reset_count == reset_before, "remapped reset does not fire before one second")
	for index in range(2):
		lab._sample_keyboard_command()
	_check(lab.reset_count == reset_before + 1, "remapped reset fires after the existing one-second hold")
	for index in range(10):
		lab._sample_keyboard_command()
	_check(lab.reset_count == reset_before + 1, "remapped reset does not repeat while the key remains down")
	lab._keys[Key.KEY_U] = true
	for index in range(61):
		lab._sample_keyboard_command()
	_check(lab.reset_count == reset_before + 2, "remapped reset rearms after release and a fresh hold")
	lab.reset_to_authored_start()
	reset_before = lab.reset_count
	lab._keys[Key.KEY_U] = true
	for index in range(30):
		lab._sample_keyboard_command()
	lab._clear_keyboard_lifecycle_state()
	lab._keyboard_controls.clear_lifecycle_state()
	lab._keys[Key.KEY_U] = true
	for index in range(61):
		lab._sample_keyboard_command()
	_check(lab.reset_count == reset_before, "focus clear suppresses a continuing remapped reset hold")
	lab._keys[Key.KEY_U] = false
	lab._sample_keyboard_command()
	lab._keys[Key.KEY_U] = true
	for index in range(61):
		lab._sample_keyboard_command()
	_check(lab.reset_count == reset_before + 1, "fresh remapped reset press after focus clear works normally")


func _scripted_case(lab: DriveLab) -> void:
	lab.set_auto_tick(false)
	lab.command_mode = DriveLab.CommandMode.SCRIPTED
	lab.configure(lab.tuning, lab.adapter_config, [DriverCommand.create(0.0, 1.0, 0.0, 0.0)])
	lab.start()
	lab._keys.clear()
	lab._unhandled_input(_key_event(Key.KEY_I, true))
	_check(lab._keys.is_empty(), "scripted mode still ignores keyboard events")
	var script_index := lab._script_index
	lab.set_auto_tick(true)
	lab._physics_process(DriveLab.DT)
	lab.set_auto_tick(false)
	_check(lab._script_index == script_index + 1, "scripted mode still consumes its command schedule")
	lab.stop()


func _invalid_case(game: GamePlaceholder) -> void:
	var lab := game._drive_lab
	_check(not game._controls_ready, "invalid profile snapshot does not enable Practice keyboard input")
	_check(lab.command_mode == DriveLab.CommandMode.SCRIPTED, "invalid profile snapshot leaves DriveLab in scripted mode")
	_check(not lab.is_auto_tick(), "invalid profile snapshot stops automatic driving")
	_check(game._diagnostic_label.visible, "invalid profile snapshot shows an explicit diagnostic")
	_check(game._diagnostic_label.text.contains("invalid"), "invalid profile diagnostic names the failure")
	_check(game._tutorial == null, "invalid profile snapshot does not attach misleading tutorial prompts")
	lab._unhandled_input(_key_event(Key.KEY_I, true))
	_check(lab._keys.is_empty(), "invalid profile snapshot cannot inject keyboard state")
	await process_frame
	await process_frame
	_check(game._diagnostic_label.visible and game._diagnostic_label.text.contains("invalid"), "invalid profile diagnostic remains visible")


func _start_game(p_profile: Dictionary, p_valid: bool, p_tutorial: bool) -> GamePlaceholder:
	FlowSceneScript.flow = GameFlow.new(GameFlow.Mode.PRACTICE)
	FlowSceneScript.flow.apply_event(GameFlow.Event.JOIN)
	FlowSceneScript.flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "player_one", "car_id": "car.sparrow"})
	FlowSceneScript.flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
	FlowSceneScript.flow.apply_event(GameFlow.Event.START_RACE)
	FlowSceneScript.profile_snapshot = p_profile.duplicate(true)
	FlowSceneScript.has_valid_profile = p_valid
	FlowSceneScript.tutorial_enabled = p_tutorial
	FlowSceneScript.selected_car_id = "car.sparrow"
	var game := load(GAME).instantiate() as GamePlaceholder
	root.add_child(game)
	game._drive_lab.set_auto_tick(false)
	await process_frame
	return game


func _stop_game(p_game: Node) -> void:
	if is_instance_valid(p_game):
		p_game.queue_free()
	await process_frame
	await process_frame
	await process_frame


func _custom_preset() -> BindingPreset:
	return BindingPreset.from_bindings(PlayerRoster.Device.DeviceKind.KEYBOARD, {
		"steer_left": [Key.KEY_H], "steer_right": [Key.KEY_L],
		"throttle": [Key.KEY_I], "brake": [Key.KEY_K],
		"handbrake": [Key.KEY_J], "camera": [Key.KEY_Y],
		"reset": [Key.KEY_U], "rear_view": [Key.KEY_T], "pause": [Key.KEY_P],
	}, 0.2, 1.5)


func _profile_with_preset(p_preset: BindingPreset) -> Dictionary:
	var profile := ProfileSchemaV2.default_profile()
	profile["control_presets"][KEYBOARD_FINGERPRINT] = p_preset.to_dictionary()
	return ProfileSchemaV2.seal(profile).profile


func _command_for_key(lab: DriveLab, p_code: Key) -> DriverCommand:
	lab._clear_keyboard_lifecycle_state()
	lab._keys[int(p_code)] = true
	var command: DriverCommand = lab._sample_keyboard_command()
	lab._keys.clear()
	lab._keyboard_controls.clear_lifecycle_state()
	return command


func _prompt(p_tutorial: TutorialPrompts, p_step: int) -> String:
	p_tutorial.step = p_step
	p_tutorial.refresh()
	return p_tutorial.status_label.text


func _key_event(p_code: Key, p_pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = p_code
	event.pressed = p_pressed
	return event


func _check(p_condition: bool, p_name: String) -> void:
	checks += 1
	if not p_condition:
		failures.append(p_name)
		print("[practice-preset] FAIL " + p_name)


func _finish() -> void:
	for record in records:
		print("PRACTICE_PRESET_CASE " + JSON.stringify(record))
	print("PRACTICE_PRESET_RESULT checks=%d checks_failed=%d pass=%s" % [checks, failures.size(), str(failures.is_empty())])
	quit(0 if failures.is_empty() else 1)
