extends "res://tools/practice_preset_lab/practice_preset_lab.gd"

func _run() -> void:
	var custom := _custom_preset()
	custom.bindings["throttle"] = [Key.KEY_ESCAPE]
	custom.bindings["pause"] = [Key.KEY_P, Key.KEY_O]
	var game := await _start_game(_profile_with_preset(custom), true, false)
	_check(game._controls_ready, "custom profile installed")
	game._input(_key_event(Key.KEY_ESCAPE, true))
	_check(not game._paused, "Escape assigned to throttle must not pause")
	if game._paused:
		game._resume()
	game._input(_key_event(Key.KEY_P, true))
	_check(game._paused, "remapped pause reaches the host input seam")
	if not game._paused:
		game._open_pause()
	_check(game._resume_button.has_focus(), "pause menu has focused button")
	game._input(_key_event(Key.KEY_P, true))
	_check(not game._paused, "remapped pause resumes with GUI focused")
	Input.parse_input_event(_key_event(Key.KEY_P, false))
	Input.parse_input_event(_key_event(Key.KEY_P, true))
	await process_frame
	_check(game._paused, "synthetic dispatched pause opens overlay")
	_check(game._resume_button.has_focus(), "dispatched pause focuses resume button")
	Input.parse_input_event(_key_event(Key.KEY_P, false))
	Input.parse_input_event(_key_event(Key.KEY_P, true))
	await process_frame
	_check(not game._paused, "synthetic dispatched pause resumes through focused GUI")
	game._input(_key_event(Key.KEY_O, true))
	_check(game._paused, "second pause alias opens pause")
	var repeat := _key_event(Key.KEY_O, true)
	repeat.echo = true
	game._input(repeat)
	_check(game._paused, "pause auto-repeat cannot toggle the overlay")
	game._input(_key_event(Key.KEY_O, false))
	game._input(_key_event(Key.KEY_O, true))
	_check(not game._paused, "second pause alias resumes after release")
	await _stop_game(game)
	_finish()
