extends "res://tools/practice_preset_lab/practice_preset_lab.gd"

func _run() -> void:
	var game := await _start_game(_profile_with_preset(_custom_preset()), true, false)
	var lab := game._drive_lab
	_check(game._controls_ready, "preset installed")
	var steer := _key_event(Key.KEY_Z, true)
	steer.physical_keycode = Key.KEY_H
	lab._unhandled_input(steer)
	var command: DriverCommand = lab._sample_keyboard_command()
	_check(command.steer < 0.0, "saved physical H steers left even when logical key is Z")
	var steer_release := _key_event(Key.KEY_Z, false)
	steer_release.physical_keycode = Key.KEY_H
	lab._unhandled_input(steer_release)
	_check(not bool(lab._keys.get(Key.KEY_H, false)), "physical steering release clears the held key")
	var camera_before := lab.camera_mode_cycles
	var camera := _key_event(Key.KEY_Z, true)
	camera.physical_keycode = Key.KEY_Y
	lab._unhandled_input(camera)
	_check(lab.camera_mode_cycles == camera_before + 1, "physical camera key cycles regardless of logical label")
	var rear := _key_event(Key.KEY_Z, true)
	rear.physical_keycode = Key.KEY_T
	lab._unhandled_input(rear)
	_check(lab.is_rear_view_held(), "physical rear-view key holds the camera")
	rear = _key_event(Key.KEY_Z, false)
	rear.physical_keycode = Key.KEY_T
	lab._unhandled_input(rear)
	_check(not lab.is_rear_view_held(), "physical rear-view release restores the camera")
	var pause := _key_event(Key.KEY_O, true)
	pause.physical_keycode = Key.KEY_P
	game._input(pause)
	_check(game._paused, "saved physical P opens pause when logical key is O")
	await _stop_game(game)
	_finish()
