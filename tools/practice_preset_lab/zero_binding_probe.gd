extends "res://tools/practice_preset_lab/practice_preset_lab.gd"

func _run() -> void:
	var invalid := _custom_preset()
	invalid.bindings["pause"] = [0]
	var game := await _start_game(_profile_with_preset(invalid), true, false)
	_check(not game._controls_ready, "unusable zero-key saved preset is refused")
	game._input(_key_event(Key.KEY_NONE, true))
	_check(not game._paused, "unidentified key event cannot toggle pause")
	var before := game._drive_lab.keyboard_preset().to_dictionary()
	var invalid_drive := _custom_preset()
	invalid_drive.bindings["throttle"] = [0]
	_check(not game._drive_lab.set_keyboard_preset(invalid_drive), "zero driving key is refused")
	_check(game._drive_lab.keyboard_preset().to_dictionary() == before, "rejected preset leaves previous controls intact")
	await _stop_game(game)
	_finish()
