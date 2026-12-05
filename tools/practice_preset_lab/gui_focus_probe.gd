extends "res://tools/practice_preset_lab/practice_preset_lab.gd"

func _run() -> void:
	var game := await _start_game(ProfileSchemaV2.default_profile(), false, true)
	var lab := game._drive_lab
	game._tutorial.skip_button.grab_focus()
	_check(game._tutorial.skip_button.has_focus(), "tutorial skip button is focused")
	Input.parse_input_event(_key_event(Key.KEY_SPACE, true))
	await process_frame
	_check(bool(lab._keys.get(Key.KEY_SPACE, false)), "handbrake press reaches DriveLab through focused GUI")
	Input.parse_input_event(_key_event(Key.KEY_SPACE, false))
	await process_frame
	_check(not bool(lab._keys.get(Key.KEY_SPACE, false)), "handbrake release reaches DriveLab through focused GUI")
	_check(not game._tutorial.skipped, "handbrake does not activate focused tutorial button")
	Input.parse_input_event(_key_event(Key.KEY_LEFT, true))
	await process_frame
	_check(bool(lab._keys.get(Key.KEY_LEFT, false)), "steering press reaches DriveLab through focused GUI")
	Input.parse_input_event(_key_event(Key.KEY_LEFT, false))
	await process_frame
	_check(not bool(lab._keys.get(Key.KEY_LEFT, false)), "steering release reaches DriveLab through focused GUI")
	Input.parse_input_event(_key_event(Key.KEY_ENTER, true))
	Input.parse_input_event(_key_event(Key.KEY_ENTER, false))
	await process_frame
	_check(game._tutorial.skipped, "unbound Enter can still activate the focused tutorial button")
	await _stop_game(game)
	_finish()
