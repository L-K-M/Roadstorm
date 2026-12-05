extends "res://tools/practice_preset_lab/practice_preset_lab.gd"

func _run() -> void:
	await create_timer(1.0).timeout
	print("OS_BEFORE_SCENE ", JSON.stringify({"focused": root.has_focus()}))
	var game := await _start_game(ProfileSchemaV2.default_profile(), false, false)
	var lab := game._drive_lab
	lab.set_auto_tick(true)
	lab.start()
	await create_timer(0.5).timeout
	var initially_paused := game._paused
	if root.has_focus() and game._paused:
		game._resume()
	var started_focused := root.has_focus() and not game._paused
	print("OS_FOCUS_READY ", JSON.stringify({"focused": root.has_focus(), "paused": game._paused, "initially_paused": initially_paused}))
	await create_timer(8.0).timeout
	var unfocused := not root.has_focus()
	var paused := game._paused and not lab.is_auto_tick() and not lab._running
	var elapsed := game._elapsed_ticks
	await create_timer(0.5).timeout
	var clock_stopped := game._elapsed_ticks == elapsed
	root.grab_focus()
	await create_timer(1.0).timeout
	var focused_again := root.has_focus()
	var remained_paused := game._paused and not lab.is_auto_tick() and not lab._running
	Input.parse_input_event(_key_event(Key.KEY_ESCAPE, true))
	Input.parse_input_event(_key_event(Key.KEY_ESCAPE, false))
	await create_timer(0.25).timeout
	var resumed := not game._paused and lab.is_auto_tick() and lab._running
	var resume_ticks := game._elapsed_ticks
	await create_timer(0.5).timeout
	var clock_resumed := game._elapsed_ticks > resume_ticks
	var passed := started_focused and unfocused and paused and clock_stopped and focused_again and remained_paused and resumed and clock_resumed
	print("OS_FOCUS_RESULT ", JSON.stringify({"started_focused": started_focused, "unfocused": unfocused, "paused": paused, "clock_stopped": clock_stopped, "focused_again": focused_again, "remained_paused": remained_paused, "resumed_by_synthetic_escape": resumed, "clock_resumed": clock_resumed, "pass": passed}))
	await _stop_game(game)
	quit(0 if passed else 1)
