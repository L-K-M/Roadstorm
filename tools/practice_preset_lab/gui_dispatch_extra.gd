extends "res://tools/practice_preset_lab/practice_preset_lab.gd"

func _run() -> void:
	var game := await _start_game(_profile_with_preset(_custom_preset()), true, true)
	var lab := game._drive_lab
	game._tutorial.skip_button.grab_focus()
	_check(game._tutorial.skip_button.has_focus(), "tutorial button focused")
	var before := lab.camera_mode_cycles
	var camera := _key_event(Key.KEY_Z, true)
	camera.physical_keycode = Key.KEY_Y
	Input.parse_input_event(camera)
	await process_frame
	_check(lab.camera_mode_cycles == before + 1, "physical camera key is delivered once through focused GUI")
	camera = _key_event(Key.KEY_Z, true)
	camera.physical_keycode = Key.KEY_Y
	camera.echo = true
	Input.parse_input_event(camera)
	await process_frame
	_check(lab.camera_mode_cycles == before + 1, "camera auto-repeat does not cycle")
	var steer := _key_event(Key.KEY_Z, true)
	steer.physical_keycode = Key.KEY_H
	Input.parse_input_event(steer)
	await process_frame
	_check(bool(lab._keys.get(Key.KEY_H, false)), "physical steering press reaches DriveLab through focused GUI")
	steer = _key_event(Key.KEY_Z, false)
	steer.physical_keycode = Key.KEY_H
	Input.parse_input_event(steer)
	await process_frame
	_check(not bool(lab._keys.get(Key.KEY_H, false)), "physical steering release reaches DriveLab through focused GUI")
	var pause := _key_event(Key.KEY_O, true)
	pause.physical_keycode = Key.KEY_P
	Input.parse_input_event(pause)
	await process_frame
	_check(game._paused and game._resume_button.has_focus(), "physical pause opens and focuses overlay")
	pause = _key_event(Key.KEY_O, false)
	pause.physical_keycode = Key.KEY_P
	Input.parse_input_event(pause)
	pause = _key_event(Key.KEY_O, true)
	pause.physical_keycode = Key.KEY_P
	Input.parse_input_event(pause)
	await process_frame
	_check(not game._paused, "physical pause resumes through focused overlay")
	_check(not game._tutorial.skipped, "driving input did not activate tutorial button")
	await _stop_game(game)
	_finish()
