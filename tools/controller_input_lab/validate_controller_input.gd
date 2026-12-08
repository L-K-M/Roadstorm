extends SceneTree
## Synthetic-device-only controller seam proof against the real RaceWorld.
## No hardware discovery, physical-controller, tuning or M5 acceptance claim.
const RaceScene := preload("res://scenes/race.tscn")
const ControllerMap := preload("res://src/input/controller_map.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const FramePacer := preload("res://tools/race_lab_common/race_frame_pacer.gd")

var checks := 0
var failures: Array[String] = []
var world: RaceWorld
## Hands the engine a frame during long tick loops; see race_frame_pacer.gd.
var pacer: FramePacer


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("[controller-input] FAIL: ", label)


func _near(actual: float, expected: float) -> bool:
	return absf(actual - expected) <= 1.0e-6


func _run() -> void:
	_pure_checks()
	world = RaceScene.instantiate() as RaceWorld
	root.add_child(world)
	# Only after add_child: NOTIFICATION_READY enables physics processing for a
	# script that overrides _physics_process, so an earlier call has no effect
	# and every frame the lab awaits would advance the race by a
	# pacing-dependent number of ticks
	# (docs/evidence/lab-pacing-nan-gate-20261208.md).
	world.set_physics_process(false)
	current_scene = world
	await process_frame
	await process_frame
	_check(world.setup_error.is_empty(), "real RaceWorld setup")
	_check(world._ticks_advanced == 0, "settle frames advance no race tick")
	pacer = FramePacer.new(self)
	pacer.watch(world)
	if not world.setup_error.is_empty():
		_finish()
		return
	await _runtime_checks()
	await _disconnect_checks()
	# On a revision where Back abandons a live race, the world is gone; the
	# remaining checks would only cascade, so they are skipped as failed.
	if await _back_confirm_checks():
		await _finish_and_menu_checks()
	# Regression guard for the hosted Linux timeouts
	# (docs/evidence/hosted-hang-20261207.md).
	var most := pacer.max_ticks_between_frames()
	_check(most <= FramePacer.CHECK_LIMIT,
		"at most %d ticks between engine frames (got %d)" % [FramePacer.CHECK_LIMIT, most])
	_finish()


func _pure_checks() -> void:
	var dz: float = ControllerMap.DEADZONE
	_check(_near(dz, 0.15), "documented radial deadzone is 0.15")
	_check(_near(ControllerMap.command_for_raw(0, 0.1, 0.1, 0.2, 0.3, false).steer, 0.0), "inside radial deadzone neutral")
	_check(_near(ControllerMap.command_for_raw(0, dz, 0.0, 0.2, 0.3, false).steer, 0.0), "exact radial deadzone neutral")
	_check(_near(ControllerMap.command_for_raw(0, -0.8, 0.0, 0.2, 0.3, false).steer, -(0.8 - dz) / (1.0 - dz)), "negative radial normalization")
	_check(_near(ControllerMap.command_for_raw(0, 0.6, 0.8, 0.2, 0.3, false).steer, 0.6), "radial vector reaches unit circle")
	_check(_near(ControllerMap.command_for_raw(0, -0.6, 0.8, 0.2, 0.3, false).steer, -0.6), "radial sign preserved")
	_check(_near(ControllerMap.command_for_raw(0, 0.0, 1.0, 0.0, 0.0, false).steer, 0.0), "pure vertical stick does not steer")
	var triggers := ControllerMap.command_for_raw(0, 0.0, 0.0, 0.75, 0.25, true)
	_check(_near(triggers.throttle, 0.75) and _near(triggers.brake, 0.25) and _near(triggers.handbrake, 1.0), "triggers and A mapped")
	_check(ControllerMap.action_for_button(ControllerMap.JOY_BUTTON_A) == "race_handbrake", "A maps existing handbrake action")
	_check(ControllerMap.action_for_button(ControllerMap.JOY_BUTTON_START) == "race_pause", "Start maps pause action")
	_check(ControllerMap.action_for_button(ControllerMap.JOY_BUTTON_BACK) == "race_menu", "Back maps menu action")
	_check(ControllerMap.action_for_button(ControllerMap.JOY_BUTTON_Y) == "race_reset", "Y (north) maps the reset hold, racing again on results")
	_check(ControllerMap.action_for_button(ControllerMap.JOY_BUTTON_X) == "race_camera", "X (west) maps camera")
	_check(ControllerMap.action_for_button(ControllerMap.JOY_BUTTON_RIGHT_SHOULDER) == "race_rear_view", "RB maps rear view")
	_check(ControllerMap.action_for_button(JOY_BUTTON_B).is_empty(), "unknown button refused")
	for bad in [NAN, INF, -INF]:
		_check(ControllerMap.command_for_raw(0, bad, 0.0, 0.0, 0.0, false) == null, "nonfinite X refused " + str(bad))
		_check(ControllerMap.command_for_raw(0, 0.0, bad, 0.0, 0.0, false) == null, "nonfinite Y refused " + str(bad))
		_check(ControllerMap.command_for_raw(0, 0.0, 0.0, bad, 0.0, false) == null, "nonfinite RT refused " + str(bad))
		_check(ControllerMap.command_for_raw(0, 0.0, 0.0, 0.0, bad, false) == null, "nonfinite LT refused " + str(bad))
	for args in [[-1.01, 0.0, 0.0, 0.0], [1.01, 0.0, 0.0, 0.0], [0.0, -1.01, 0.0, 0.0], [0.0, 1.01, 0.0, 0.0], [0.0, 0.0, -0.01, 0.0], [0.0, 0.0, 1.01, 0.0], [0.0, 0.0, 0.0, -0.01], [0.0, 0.0, 0.0, 1.01]]:
		_check(ControllerMap.command_for_raw(0, args[0], args[1], args[2], args[3], false) == null, "out-of-range raw refused " + str(args))
	_check(ControllerMap.command_for_raw(-1, 0.0, 0.0, 0.0, 0.0, false) == null, "unknown device refused")
	_check(ControllerMap.command_for_raw(1, 0.0, 0.0, 0.0, 0.0, false) == null, "second device refused")
	_check(ControllerMap.command_for_raw(0, 0.2, 0.0, 0.5, 0.0, false) != null, "known device accepted")


func _runtime_checks() -> void:
	# Reach RUNNING deterministically; controller samples are read once per tick.
	for _i in range(180):
		world.advance_fixed_tick()
		await pacer.after_tick()
	# Exact: the lab advances every tick, so the 180th ends the countdown.
	_check(world.simulation.state.phase == Simulation.RaceState.Phase.RUNNING \
		and world.simulation.state.race_ticks == 0, "runtime race is running at race tick 0")
	await _motion(JOY_AXIS_LEFT_X, 0.0)
	await _motion(JOY_AXIS_LEFT_Y, 0.0)
	await _motion(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _motion(JOY_AXIS_TRIGGER_LEFT, 0.0)
	_check(world._controller_command().is_normalized(), "neutral synthetic sample normalized")
	await _motion(JOY_AXIS_LEFT_X, 0.1)
	_check(_near(world._controller_command().steer, 0.0), "synthetic stick deadzone")
	await _motion(JOY_AXIS_LEFT_X, 0.8)
	await _motion(JOY_AXIS_LEFT_Y, 0.0)
	await _motion(JOY_AXIS_TRIGGER_RIGHT, 0.7)
	await _motion(JOY_AXIS_TRIGGER_LEFT, 0.2)
	var sample := world._controller_command()
	_check(_near(sample.steer, (0.8 - 0.15) / 0.85), "synthetic normalized steering")
	_check(_near(sample.throttle, 0.7) and _near(sample.brake, 0.2), "synthetic trigger levels")
	var before_station: float = world.simulation.cars[world.HUMAN_ID].station_m
	world.advance_fixed_tick()
	_check(world.simulation.cars[world.HUMAN_ID].station_m != before_station, "mapped command advances real simulation")
	_check(world.last_step_error.is_empty(), "mapped step has no error")
	# Keyboard remains functional when the controller is neutral.
	await _motion(JOY_AXIS_LEFT_X, 0.0)
	await _motion(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _motion(JOY_AXIS_TRIGGER_LEFT, 0.0)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_W
	key.pressed = true
	Input.parse_input_event(key)
	await process_frame
	_check(_near(world._keyboard_command().throttle, 1.0), "keyboard W preserved with neutral controller")
	key.pressed = false
	Input.parse_input_event(key)
	await process_frame
	await _motion(JOY_AXIS_LEFT_X, -0.8)
	_check(_near(world._keyboard_command().steer, -(0.8 - 0.15) / 0.85), "active controller wins keyboard")
	await _motion(JOY_AXIS_LEFT_X, 0.0)
	await _button(ControllerMap.JOY_BUTTON_A, true)
	await process_frame
	_check(_near(world._controller_command().handbrake, 1.0), "synthetic A applies handbrake")
	await _button(ControllerMap.JOY_BUTTON_A, false)
	await process_frame
	_check(_near(world._controller_command().handbrake, 0.0), "synthetic A release clears handbrake")
	await _button(99, true)
	await process_frame
	_check(world._controller_buttons.is_empty(), "unknown synthetic button ignored")
	var other := InputEventJoypadButton.new()
	other.device = 1
	other.button_index = ControllerMap.JOY_BUTTON_START
	other.pressed = true
	Input.parse_input_event(other)
	await process_frame
	_check(not world.paused, "unknown device button ignored")
	await _button(ControllerMap.JOY_BUTTON_START, true)
	await process_frame
	_check(world.paused, "synthetic Start pauses")
	_check(world._held.steer == 0.0 and world._held.throttle == 0.0 and world._held.handbrake == 0.0, "pause clears held command")
	await _button(ControllerMap.JOY_BUTTON_START, false)
	# A on the focused pause menu presses its button; with no focus it is the
	# held handbrake this focus-loss check needs.
	world.get_viewport().gui_release_focus()
	await _button(ControllerMap.JOY_BUTTON_A, true)
	world._held = world._controller_command()
	world._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(world._held.handbrake == 0.0, "focus loss clears held controller command")
	await _button(ControllerMap.JOY_BUTTON_A, false)
	world._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await _button(ControllerMap.JOY_BUTTON_START, true)
	await process_frame
	_check(not world.paused, "synthetic Start resumes")
	await _button(ControllerMap.JOY_BUTTON_START, false)
	await _button(ControllerMap.JOY_BUTTON_Y, true)
	_check(world.attempt_id == 1, "Y during racing does not rematch")
	await _button(ControllerMap.JOY_BUTTON_Y, false)


func _confirm_open() -> bool:
	return bool(world.ownership_report().get("abandon_confirm_open", false))


## J03 regression: a device-0 disconnect clears held pad state and pauses.
func _disconnect_checks() -> void:
	if world.paused:
		world.toggle_pause()
	world.set_lab_driver(false)
	await _motion(JOY_AXIS_LEFT_X, 0.8)
	await _button(ControllerMap.JOY_BUTTON_A, true)
	world.advance_fixed_tick()
	_check(_near(world._held.handbrake, 1.0) and world._held.steer > 0.0, "held A and stick drive the race before disconnect")
	var ticks: int = world._ticks_advanced
	Input.joy_connection_changed.emit(0, false)
	_check(_near(world._held.handbrake, 0.0), "pad disconnect while A is held clears the handbrake")
	_check(world._controller_buttons.is_empty(), "pad disconnect clears held pad buttons")
	_check(world.paused, "pad disconnect pauses the race")
	world.advance_fixed_tick()
	_check(world._ticks_advanced == ticks, "disconnect pause refuses simulation ticks")
	Input.joy_connection_changed.emit(0, true)
	_check(world.paused, "pad reconnect does not auto-resume")
	Input.joy_connection_changed.emit(0, false)
	if world.paused:
		world.toggle_pause()
	world.advance_fixed_tick()
	_check(not world.paused and _near(world._held.steer, 0.0) and _near(world._held.handbrake, 0.0), "stale axes of a disconnected pad are not sampled")
	Input.joy_connection_changed.emit(0, true)
	world.advance_fixed_tick()
	_check(world._held.steer > 0.0 and _near(world._held.handbrake, 0.0), "reconnected pad is sampled again without its pre-disconnect A")
	Input.joy_connection_changed.emit(1, false)
	_check(not world.paused, "another device's disconnect is ignored")
	await _button(ControllerMap.JOY_BUTTON_A, false)
	await _motion(JOY_AXIS_LEFT_X, 0.0)
	if world.paused:
		world.toggle_pause()


## J03 regression: Back during a live race asks for confirmation.
func _back_confirm_checks() -> bool:
	await _button(ControllerMap.JOY_BUTTON_BACK, true)
	await _button(ControllerMap.JOY_BUTTON_BACK, false)
	var racing: bool = is_instance_valid(world) and world.flow.snapshot()["state_name"] == "racing"
	_check(racing, "synthetic Back during racing does not abandon")
	if not racing:
		return false
	_check(_confirm_open(), "synthetic Back during racing opens the abandon confirm")
	_check(world.paused, "abandon confirm pauses the race")
	await _button(ControllerMap.JOY_BUTTON_START, true)
	await _button(ControllerMap.JOY_BUTTON_START, false)
	_check(world.paused and _confirm_open(), "Start cannot resume behind the confirm")
	await _button(ControllerMap.JOY_BUTTON_A, true)
	await _button(ControllerMap.JOY_BUTTON_A, false)
	_check(not _confirm_open() and not world.paused, "A on the focused Keep Racing resumes")
	_check(world._controller_buttons.is_empty(), "confirm A press is not a held handbrake")
	await _button(ControllerMap.JOY_BUTTON_BACK, true)
	await _button(ControllerMap.JOY_BUTTON_BACK, false)
	await _button(ControllerMap.JOY_BUTTON_BACK, true)
	await _button(ControllerMap.JOY_BUTTON_BACK, false)
	_check(not _confirm_open() and not world.paused, "second Back keeps racing")
	return world.flow.snapshot()["state_name"] == "racing"


func _finish_and_menu_checks() -> void:
	world.set_lab_driver(true)
	var guard := 0
	while not world.simulation.state.is_finished and guard < 18000:
		world.advance_fixed_tick()
		guard += 1
		await pacer.after_tick()
	_check(world.simulation.state.is_finished and guard < 18000, "bounded race reaches results")
	_check(world.flow.snapshot()["state_name"] == "results", "real results state reached")
	var old_attempt: int = world.attempt_id
	await _button(ControllerMap.JOY_BUTTON_Y, true)
	_check(world.attempt_id == old_attempt + 1, "synthetic Y rematches from results")
	_check(world.simulation.state.race_ticks == 0 and not world.paused, "Y rematch resets simulation")
	await _button(ControllerMap.JOY_BUTTON_Y, false)
	# The rematch is a live race, so Back now asks first (J03); D-pad down then
	# A selects "Abandon Race" through real GUI focus navigation.
	await _button(ControllerMap.JOY_BUTTON_BACK, true)
	await _button(ControllerMap.JOY_BUTTON_BACK, false)
	_check(_confirm_open() and world.flow.snapshot()["state_name"] == "racing", "synthetic Back on the rematch race asks to confirm")
	await _button(JOY_BUTTON_DPAD_DOWN, true)
	await _button(JOY_BUTTON_DPAD_DOWN, false)
	await _button(ControllerMap.JOY_BUTTON_A, true)
	# A acts on press; the deferred scene change frees the world after this frame.
	_check(world.flow.snapshot()["state_name"] == "menu", "synthetic Back returns to menu")
	_check(world._menu_transition_pending, "Back requests real menu scene")
	await _button(ControllerMap.JOY_BUTTON_A, false)
	await process_frame
	await process_frame
	_check(current_scene.scene_file_path == "res://scenes/main_menu.tscn", "real main menu loaded after Back")


func _motion(axis: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	await process_frame


func _button(index: int, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = index
	event.pressed = pressed
	Input.parse_input_event(event)
	await process_frame


func _finish() -> void:
	var result := {"schema": "roadstorm.controller_input.summary.v1", "pass": failures.is_empty(),
		"checks": checks, "checks_failed": failures.size(), "failures": failures,
		"evidence_kind": "synthetic_device_only", "physical_controller_verified": false,
		"m5_acceptance": false}
	print("CONTROLLER_INPUT_SUMMARY ", JSON.stringify(result))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--summary-out="):
			var file := FileAccess.open(arg.trim_prefix("--summary-out="), FileAccess.WRITE)
			if file != null:
				file.store_string(JSON.stringify(result, "  ", false, true))
				file.close()
	quit(0 if failures.is_empty() else 1)
