extends "res://tools/practice_preset_lab/practice_preset_lab.gd"

func _run() -> void:
	var game := await _start_game(ProfileSchemaV2.default_profile(), false, false)
	var lab := game._drive_lab
	lab._unhandled_input(_key_event(Key.KEY_D, true))
	for index in range(8):
		lab._sample_keyboard_command()
	_check(lab._keyboard_controls._digital_steer > 0.0, "steering ramp was active before pause")
	game._input(_key_event(Key.KEY_ESCAPE, true))
	_check(game._paused, "pause opened")
	lab._unhandled_input(_key_event(Key.KEY_W, true))
	_check(lab._keys.is_empty(), "driving input is ignored while paused")
	var camera_before := lab.camera_mode_cycles
	lab._unhandled_input(_key_event(Key.KEY_C, true))
	_check(lab.camera_mode_cycles == camera_before, "camera input is ignored while paused")
	game._input(_key_event(Key.KEY_ESCAPE, true))
	_check(not game._paused, "pause resumed")
	_check(lab._keys.is_empty(), "keys pressed during pause are cleared on resume")
	_check(lab._keyboard_controls._digital_steer == 0.0, "steering ramp is cleared on resume")
	var command: DriverCommand = lab._sample_keyboard_command()
	_check(command.throttle == 0.0 and command.steer == 0.0, "first resumed command is neutral")
	lab._unhandled_input(_key_event(Key.KEY_W, true))
	command = lab._sample_keyboard_command()
	_check(command.throttle == 1.0, "fresh throttle press after resume works")
	await _stop_game(game)
	_finish()
