extends SceneTree
## ci-timeout: 900
## Solo race controls through the real input path (`Input.parse_input_event`
## and a flush), against the design defaults in docs/GAME_DESIGN.md:9.
## Escape / Start pause in every race, with leave and restart in the pause
## menu; C / X change the camera; Shift / RB hold the rear view; a one-second
## R / Y hold resets the car through the simulation's rule recovery. Mode
## rules (docs/GAME_DESIGN.md:49, 105, 107): Quick Race keeps racing, Arcade
## Rush keeps its timer running, Time Attack invalidates the lap and starts a
## fresh run-up after a manual or an automatic reset (:125), Practice also
## resets from its pause menu once racing. A reset is never ahead of the car
## and never moves an AI car. On the results screen a fresh R / Y press races
## again and a reset hold carried over does not. The leave confirm's safe
## choice names where it returns to.
## Run with: godot --headless --path <checkout> --script tests/input/test_race_controls_solo.gd
##
## Only APIs that exist on debfeaa are used, so the unmodified tree fails on
## behaviour rather than on a parse error.

const RACE := preload("res://scenes/race.tscn")
const MENU := "res://scenes/main_menu.tscn"
## The design's explicit one-second hold at the fixed 60 Hz tick.
const HOLD_TICKS := 60
## Countdown ticks plus margin, so input reaches the running race.
const PAST_GO_TICKS := 200
const DRIVE_TICKS := 120
const TICK_US := 1000000.0 / 60.0
const AUDIO_SETTLE_S := 0.5
## Countdown plus the rules' three-second stuck timer, with margin.
const STUCK_LIMIT_TICKS := 900

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	await _quick_race()
	await _time_attack()
	await _arcade_rush()
	await _practice()
	FlowScene.profile_snapshot = {}
	# The engine releases stopped audio playbacks on its audio thread; let it
	# finish before exit so they are not reported as leaks.
	await create_timer(AUDIO_SETTLE_S).timeout
	print("RACE_CONTROLS_SOLO_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func solo_config(mode: String) -> EventConfig.Config:
	var config := EventConfig.default_config()
	config.mode = mode
	config.course_id = "course.riviera_run"
	config.car_id = "car.balanced_starter"
	config.participant_count = 8 if mode == "quick_race" else 1
	config.seeded_grid = false
	if mode == "practice":
		config.finish_policy = "free_run"
	return config


func start(mode: String) -> RaceWorld:
	FlowScene.profile_snapshot = {}
	var world := RACE.instantiate() as RaceWorld
	world.event_config = solo_config(mode)
	root.add_child(world)
	current_scene = world
	await process_frame
	await process_frame
	check(world._initialized, "%s initializes: %s" % [mode, world.setup_error])
	if not world._initialized:
		await finish(world)
		return null
	world.set_physics_process(false)
	if world.paused:
		world.toggle_pause()
	run(world, PAST_GO_TICKS)
	check(world.simulation.state.phase == RaceState.Phase.RUNNING, "%s reaches GO" % mode)
	return world


func finish(world: RaceWorld) -> void:
	for code: Key in [KEY_W, KEY_R, KEY_SHIFT]:
		key(code, false)
	for button: int in [JOY_BUTTON_Y, JOY_BUTTON_RIGHT_SHOULDER]:
		pad(button, false)
	current_scene = null
	if is_instance_valid(world):
		world.queue_free()
	await process_frame


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tap(code: Key) -> void:
	key(code, true)
	key(code, false)


func pad(button: int, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func pad_tap(button: int) -> void:
	pad(button, true)
	pad(button, false)


func run(world: RaceWorld, ticks: int) -> void:
	for _tick in ticks:
		world.advance_fixed_tick()


func human(world: RaceWorld) -> RaceSimulation.CarRuntime:
	return world.simulation.cars[RaceWorld.HUMAN_ID]


func confirm_open(world: RaceWorld) -> bool:
	return bool(world.ownership_report().get("abandon_confirm_open", false))


func ai_recoveries(world: RaceWorld) -> Dictionary:
	var counts := {}
	for id: String in world.simulation.cars:
		if id != RaceWorld.HUMAN_ID:
			counts[id] = world.simulation.cars[id].recovery_count
	return counts


func buttons(world: RaceWorld) -> Array[String]:
	return world._flow_button_texts()


func _quick_race() -> void:
	var world := await start("quick_race")
	if world == null:
		return
	# Escape pauses; leaving is in the pause menu and still asks first.
	var ticks := world._ticks_advanced
	tap(KEY_ESCAPE)
	check(world.paused and not confirm_open(world), "Escape pauses a solo race without the leave confirm")
	world.advance_fixed_tick()
	check(world._ticks_advanced == ticks, "a paused race does not tick")
	var focus := world.get_viewport().gui_get_focus_owner()
	check(focus is Button and (focus as Button).text.begins_with("Pause / Resume"), "the pause menu takes focus")
	check(buttons(world).has("Return to Menu"), "the pause menu offers leaving the race: %s" % [buttons(world)])
	world._on_button("menu")
	check(confirm_open(world), "leaving from the pause menu asks first")
	check(world._confirm_keep.text == "Back to Pause Menu (Esc)", "the confirm's safe choice returns to the pause menu: %s" % world._confirm_keep.text)
	tap(KEY_ESCAPE)
	check(not confirm_open(world) and world.paused, "Escape on the confirm goes back to the pause menu")
	tap(KEY_ESCAPE)
	check(not world.paused, "Escape resumes")
	check(world.get_viewport().gui_get_focus_owner() == null, "racing leaves no focused button for Space to press")
	pad_tap(JOY_BUTTON_START)
	check(world.paused, "Start pauses")
	pad_tap(JOY_BUTTON_A)
	check(not world.paused, "A on the focused Resume resumes")
	check(world._controller_buttons.is_empty(), "the pause menu's A is not a held handbrake")
	pad_tap(JOY_BUTTON_BACK)
	# Prompts follow the device used last (docs/GAME_DESIGN.md:9): the pad.
	check(confirm_open(world) and world._confirm_keep.text == "Keep Racing (Back)", "Back in a live race asks to leave and offers Keep Racing: %s" % world._confirm_keep.text)
	pad_tap(JOY_BUTTON_BACK)
	check(not confirm_open(world) and not world.paused, "Back again keeps racing")

	# Camera and rear view.
	var mode := world.camera_rig.get_mode()
	tap(KEY_C)
	check(world.camera_rig.get_mode() != mode, "C changes the camera")
	mode = world.camera_rig.get_mode()
	pad_tap(JOY_BUTTON_X)
	check(world.camera_rig.get_mode() != mode, "X changes the camera")
	key(KEY_SHIFT, true)
	world.advance_fixed_tick()
	check(world.camera_rig.is_rear_held(), "holding Shift shows the rear view")
	key(KEY_SHIFT, false)
	world.advance_fixed_tick()
	check(not world.camera_rig.is_rear_held(), "releasing Shift ends the rear view")
	pad(JOY_BUTTON_RIGHT_SHOULDER, true)
	world.advance_fixed_tick()
	check(world.camera_rig.is_rear_held(), "holding RB shows the rear view")
	pad(JOY_BUTTON_RIGHT_SHOULDER, false)
	world.advance_fixed_tick()
	check(not world.camera_rig.is_rear_held(), "releasing RB ends the rear view")

	# Reset hold: one second of R resets once, in place or behind.
	key(KEY_W, true)
	run(world, DRIVE_TICKS)
	var ai_before := ai_recoveries(world)
	var count := human(world).recovery_count
	var attempt := world.attempt_id
	key(KEY_R, true)
	run(world, HOLD_TICKS - 1)
	check(human(world).recovery_count == count, "R held for less than one second does not reset")
	var distance := human(world).distance_m
	var participant := world.simulation.state.participant(RaceWorld.HUMAN_ID)
	var lap := participant.lap_index
	var next_gate := participant.next_gate_index
	world.advance_fixed_tick()
	check(human(world).recovery_count == count + 1, "R held for one second resets the car once")
	check(human(world).distance_m <= distance, "the reset is never ahead: %s after %s" % [human(world).distance_m, distance])
	participant = world.simulation.state.participant(RaceWorld.HUMAN_ID)
	check(participant.lap_index == lap and participant.next_gate_index == next_gate, "the reset keeps lap and gate progress")
	run(world, HOLD_TICKS * 2)
	check(human(world).recovery_count == count + 1, "holding on does not repeat the reset")
	key(KEY_R, false)
	world.advance_fixed_tick()
	key(KEY_R, true)
	run(world, HOLD_TICKS / 2)
	key(KEY_R, false)
	world.advance_fixed_tick()
	key(KEY_R, true)
	run(world, HOLD_TICKS / 2)
	key(KEY_R, false)
	world.advance_fixed_tick()
	check(human(world).recovery_count == count + 1, "two half-second holds are not one reset")
	pad(JOY_BUTTON_Y, true)
	run(world, HOLD_TICKS)
	pad(JOY_BUTTON_Y, false)
	check(human(world).recovery_count == count + 2, "Y held for one second resets the car")

	# A pause cancels a hold in progress; the held key must be pressed again.
	key(KEY_R, true)
	run(world, HOLD_TICKS * 2 / 3)
	tap(KEY_ESCAPE)
	tap(KEY_ESCAPE)
	check(not world.paused, "the race resumes for the rest of the hold")
	run(world, HOLD_TICKS * 2 / 3)
	check(human(world).recovery_count == count + 2, "a pause cancels a reset hold in progress")
	key(KEY_R, false)
	key(KEY_W, false)

	check(world.attempt_id == attempt and world.flow.snapshot()["state"] == GameFlow.State.RACING, "Quick Race keeps the same live attempt after resets")
	participant = world.simulation.state.participant(RaceWorld.HUMAN_ID)
	check(participant.status == RaceState.ParticipantStatus.ACTIVE and world.last_step_error.is_empty(), "the reset car stays a classified racer")
	check(ai_recoveries(world) == ai_before, "AI cars never reset with the human: %s" % [ai_recoveries(world)])
	await finish(world)


func _time_attack() -> void:
	var world := await start("time_attack")
	if world == null:
		return
	check(buttons(world).has("Restart Run"), "Time Attack keeps Restart Run in its menu: %s" % [buttons(world)])
	key(KEY_W, true)
	for _tick in 1800:
		if world._time_attack.session.state == TimeAttackSession.State.RUNNING:
			break
		world.advance_fixed_tick()
	check(world._time_attack.session.state == TimeAttackSession.State.RUNNING, "the flying lap starts")
	run(world, DRIVE_TICKS)
	var attempt := world.attempt_id
	key(KEY_R, true)
	run(world, HOLD_TICKS - 1)
	check(world.attempt_id == attempt and world._time_attack.session.state == TimeAttackSession.State.RUNNING,
		"R held for less than one second keeps the flying lap")
	world.advance_fixed_tick()
	check(world.attempt_id == attempt + 1, "a one-second hold ends the lap as a reset")
	check(world.flow.snapshot()["state"] == GameFlow.State.RACING and world._time_attack.session.state == TimeAttackSession.State.RUN_UP,
		"and a fresh run-up begins at once")
	check(human(world).distance_m <= -80.0, "the fresh run-up starts behind the line: %s" % human(world).distance_m)
	run(world, HOLD_TICKS)
	check(world.attempt_id == attempt + 1, "holding on does not reset again")
	key(KEY_R, false)
	key(KEY_W, false)

	# Automatic recovery is the same reset: a car left standing is put back,
	# and that lap also ends as a reset with a fresh run-up, not on results.
	attempt = world.attempt_id
	for _tick in STUCK_LIMIT_TICKS:
		world.advance_fixed_tick()
		if world.attempt_id != attempt or world.flow.snapshot()["state"] != GameFlow.State.RACING:
			break
	check(world.attempt_id == attempt + 1 and world.flow.snapshot()["state"] == GameFlow.State.RACING \
		and world._time_attack.session.state == TimeAttackSession.State.RUN_UP,
		"an automatic recovery ends the lap and begins a fresh run-up: attempt %d, flow %s" % [world.attempt_id - attempt, world.flow.snapshot()["state"]])
	check(human(world).distance_m <= -80.0, "that run-up also starts behind the line: %s" % human(world).distance_m)
	await finish(world)


func _arcade_rush() -> void:
	var world := await start("arcade_rush")
	if world == null:
		return
	check(buttons(world).has("Restart Run"), "Arcade Rush keeps Restart Run in its menu: %s" % [buttons(world)])
	key(KEY_W, true)
	run(world, DRIVE_TICKS)
	var timer: ArcadeRushTimer = world._arcade_rush.timer
	var attempt := world.attempt_id
	var count := human(world).recovery_count
	var clock := timer.clock_us
	var distance := human(world).distance_m
	key(KEY_R, true)
	run(world, HOLD_TICKS - 1)
	distance = human(world).distance_m
	world.advance_fixed_tick()
	check(human(world).recovery_count == count + 1, "Arcade Rush resets the car after a one-second hold")
	check(human(world).distance_m <= distance, "the Arcade Rush reset is never ahead")
	check(world.attempt_id == attempt, "a reset does not restart the run")
	check(timer.state == ArcadeRushTimer.State.RUNNING, "the timer keeps running")
	check(absf(float(timer.clock_us - clock) - HOLD_TICKS * TICK_US) <= 2.0, "the hold consumes ordinary time: %d us" % (timer.clock_us - clock))
	key(KEY_W, false)

	# Results: a hold carried over never races again; a fresh press does.
	world._submit_arcade_rush_result("time_limit")
	check(world.flow.snapshot()["state"] == GameFlow.State.RESULTS, "the run reaches results")
	check(buttons(world).has("Retry (R)"), "results offer a retry on R: %s" % [buttons(world)])
	await process_frame
	check(world.attempt_id == attempt, "a reset hold carried into the results does not race again")
	key(KEY_R, false)
	tap(KEY_R)
	check(world.attempt_id == attempt + 1 and world.flow.snapshot()["state"] == GameFlow.State.RACING, "a fresh R press races again")
	world._submit_arcade_rush_result("time_limit")
	pad_tap(JOY_BUTTON_Y)
	check(world.attempt_id == attempt + 2, "a fresh Y press races again")
	world._submit_arcade_rush_result("time_limit")
	# Solo results focus their first enabled action so the pad's A confirms it,
	# as the pause menu's A does (docs/GAME_DESIGN.md:9).
	var focused := world.get_viewport().gui_get_focus_owner() as Button
	check(focused != null and focused.text.begins_with("Retry"),
		"solo results focus Retry for the pad: %s" % [buttons(world)])
	pad_tap(JOY_BUTTON_A)
	check(world.attempt_id == attempt + 3 and world.flow.snapshot()["state"] == GameFlow.State.RACING,
		"pad A accepts the focused results button")
	check(world._controller_buttons.is_empty(), "the results screen's A is not a held handbrake")
	world._submit_arcade_rush_result("time_limit")
	tap(KEY_ESCAPE)
	check(world.flow.snapshot()["state"] == GameFlow.State.MENU, "Escape on the results screen returns to the menu")
	for _frame in 120:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == MENU:
			break
	check(current_scene != null and current_scene.scene_file_path == MENU, "the real menu loads")
	var menu := current_scene
	current_scene = null
	if is_instance_valid(menu):
		menu.queue_free()
	await process_frame


func _practice() -> void:
	var world := await start("practice")
	if world == null:
		return
	key(KEY_W, true)
	run(world, DRIVE_TICKS)
	var attempt := world.attempt_id
	var count := human(world).recovery_count
	key(KEY_R, true)
	run(world, HOLD_TICKS)
	key(KEY_R, false)
	key(KEY_W, false)
	check(human(world).recovery_count == count + 1 and world.attempt_id == attempt, "Practice resets the car in place without restarting")
	tap(KEY_ESCAPE)
	check(world.paused and buttons(world).has("Reset Car") and buttons(world).has("Restart Practice"),
		"the Practice pause menu offers Reset Car and Restart: %s" % [buttons(world)])
	world._on_button("reset_car")
	check(not world.paused, "Reset Car resumes the drive")
	world.advance_fixed_tick()
	check(human(world).recovery_count == count + 2 and world.attempt_id == attempt, "Reset Car resets at once, with no hold")

	# Before GO the simulation refuses a reset, so Reset Car is not offered.
	world._on_button("restart_practice")
	if world.paused:
		world.toggle_pause()
	world.advance_fixed_tick()
	check(world.simulation.state.phase == RaceState.Phase.COUNTDOWN, "Restart Practice begins a new countdown")
	check(not buttons(world).has("Reset Car"), "the countdown offers no Reset Car: %s" % [buttons(world)])
	tap(KEY_ESCAPE)
	check(world.paused and not buttons(world).has("Reset Car") and buttons(world).has("Restart Practice"),
		"the countdown's pause menu offers no Reset Car: %s" % [buttons(world)])
	tap(KEY_ESCAPE)
	run(world, PAST_GO_TICKS)
	check(world.simulation.state.phase == RaceState.Phase.RUNNING and buttons(world).has("Reset Car"),
		"Reset Car is offered from GO: %s" % [buttons(world)])
	await finish(world)
