extends "res://tools/practice_preset_lab/practice_preset_lab.gd"

func _run() -> void:
	var custom := _custom_preset()
	custom.bindings["rear_view"] = [Key.KEY_T, Key.KEY_V]
	var game := await _start_game(_profile_with_preset(custom), true, false)
	var lab := game._drive_lab
	_check(game._controls_ready, "two-key rear view preset installed")
	lab._unhandled_input(_key_event(Key.KEY_T, true))
	lab._unhandled_input(_key_event(Key.KEY_V, true))
	lab._unhandled_input(_key_event(Key.KEY_T, false))
	_check(lab.is_rear_view_held(), "rear view remains held while another bound key is held")
	lab._unhandled_input(_key_event(Key.KEY_V, false))
	_check(not lab.is_rear_view_held(), "rear view releases when last bound key releases")
	await _stop_game(game)
	_finish()
