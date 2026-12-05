extends "res://tools/practice_preset_lab/practice_preset_lab.gd"

func _run() -> void:
	var game := await _start_game(ProfileSchemaV2.default_profile(), false, false)
	var lab := game._drive_lab
	lab.set_auto_tick(true)
	lab.start()
	lab._unhandled_input(_key_event(Key.KEY_W, true))
	_check(lab.is_auto_tick() and lab._running, "Practice is active before focus loss")
	var elapsed := game._elapsed_ticks
	root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_check(game._paused, "window focus loss opens pause")
	_check(not lab.is_auto_tick() and not lab._running, "focus pause stops automatic ticking and running state")
	_check(lab._keys.is_empty(), "focus pause clears held inputs")
	game._physics_process(DriveLab.DT)
	_check(game._elapsed_ticks == elapsed, "attempt clock does not advance while focus-paused")
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(game._paused, "repeated focus-loss notification keeps pause open")
	root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_check(game._paused, "regaining focus does not resume automatically")
	game._input(_key_event(Key.KEY_ESCAPE, true))
	_check(not game._paused and lab.is_auto_tick() and lab._running, "explicit resume restores the prior running state")
	if game._paused:
		game._input(_key_event(Key.KEY_ESCAPE, true))
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(game._paused, "application focus loss also opens pause")
	await _stop_game(game)
	_finish()
