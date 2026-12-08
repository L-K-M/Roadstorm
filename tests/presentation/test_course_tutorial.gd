extends SceneTree
## ci-timeout: 300
## The opening tutorial on a real course (docs/GAME_DESIGN.md:238, PLAN.md
## M5.3 and M6.5): a solo Practice session on Riviera Run in RaceWorld, the
## production race host, on its kinematic backend.
## - all five steps are driven with synthetic key events through RaceWorld's
##   own keyboard sampling and fixed tick; each step completes on the car's
##   committed state and not on a wrong action:
##   1 accelerate (not reversing, not handbrake and steering) and brake (not
##     coasting, not the handbrake, not a reset, not the throttle);
##   2 a bend driven through on the road (not after a reset in the bend, not
##     after leaving the road in it);
##   3 a drift (not steering alone, not the handbrake alone, not below the
##     entry speed);
##   4 recovery: letting go of the steering ends the drift, then grip (not
##     while the drift is held; a reset, an impact or too little speed with
##     the steering held sends the player back to the drift step);
##   5 a manual reset, held or from the pause menu (not a short tap, not an
##     automatic recovery);
## - prompts name the keyboard keys or the controller buttons of the device
##   used last, switch in place, follow saved remapped presets, and the
##   remapped keys drive every step; the panel follows the HUD scale;
## - completion pauses on Replay Tutorial; Replay restarts at step 1 on the
##   grid in a new attempt; Skip hides the steps; Return to Menu leaves;
## - the main menu's Tutorial entry opens it, and no result is saved.
## Synthetic events only: no hardware, no human.
## Run with: godot --headless --fixed-fps 60 --path <checkout> --script res://tests/presentation/test_course_tutorial.gd
##
## The tutorial node and the RaceWorld property are looked up at run time,
## so the tree before the change fails on behaviour rather than on a parse
## error.

const RACE := preload("res://scenes/race.tscn")
const MENU := preload("res://scenes/main_menu.tscn")
const TUTORIAL_SCRIPT := "res://src/presentation/course_tutorial.gd"
const COURSE := "course.riviera_run"
const CAR := "car.sparrow"
const AUDIO_SETTLE_S := 0.5
## Upper bound for one wait on the course; every wait stops at its condition.
const MAX_WAIT_TICKS := 2400
const RESET_HOLD_TICKS := 75
## DriftPhaseModel.Phase
const GRIP := 0
const ENTRY := 1
const SUSTAINED := 2
const TARGET_M_S := 50.0 / 3.6
const DRIFT_MIN_M_S := 12.0

var checks := 0
var failures: Array[String] = []
var world: RaceWorld
var _serial := 0
## Keys this test holds down, as the last `hold()` left them.
var _held: Array[Key] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	var started := Time.get_ticks_msec()
	_pure_recover_rules()
	FlowScene.selected_profile_slot = 1
	if await _start({}):
		await _drive_every_step()
	await _close()
	if await _start(_remapped_profile()):
		_remapped()
	await _close()
	await _menu_entry()
	FlowScene.profile_snapshot = {}
	FlowScene.selected_profile_slot = 1
	await create_timer(AUDIO_SETTLE_S).timeout
	print("COURSE_TUTORIAL_TEST ", JSON.stringify({"checks": checks, "failures": failures,
		"elapsed_ms": Time.get_ticks_msec() - started}))
	quit(0 if failures.is_empty() and checks > 0 else 1)


# --- The five steps, driven ---------------------------------------------------

func _drive_every_step() -> void:
	check(stage() == "accelerate" and int(tut().get("step", 0)) == 1 and int(tut().get("steps", 0)) == 5,
		"the tutorial starts at step 1 of 5, accelerate: %s" % [tut()])
	check(header().contains("Step 1 of 5") and prompt().contains("hold W or Up") and prompt().contains("50 km/h"),
		"the accelerate prompt names W or Up and the target: %s / %s" % [header(), prompt()])
	check(hint().contains("Pause (Esc)"), "the hint names the pause key: " + hint())
	check(is_equal_approx(float(tut().get("hud_scale", 0.0)), 1.0) and _prompt_font_size() == 30,
		"the default HUD scale shows the prompt at 30 px: %d" % _prompt_font_size())
	_pad_prompt_switch("RT", "the accelerate prompt names RT")
	check(_bends_are_riviera(), "the bends are Riviera's corners: %s" % [tut().get("bends", [])])
	# The countdown: no step can complete before GO.
	run(200)
	check(world.simulation.state.phase == RaceSimulation.RaceState.Phase.RUNNING and stage() == "accelerate",
		"after the countdown the car is racing and still on step 1")

	# 1a Accelerate. Wrong: reversing, the handbrake with steering.
	hold([KEY_S])
	run(90)
	release()
	check(stage() == "accelerate" and runtime().car.forward_speed_m_s() < 0.0,
		"reversing does not complete accelerate (%.2f m/s)" % runtime().car.forward_speed_m_s())
	hold([KEY_SPACE, KEY_A])
	run(30)
	release()
	check(stage() == "accelerate", "handbrake and steering do not complete accelerate")
	hold([KEY_W])
	run(MAX_WAIT_TICKS, func() -> bool: return stage() != "accelerate")
	release()
	check(stage() == "brake" and runtime().car.forward_speed_m_s() >= TARGET_M_S - 0.01,
		"accelerate completes at 50 km/h (%.2f m/s): %s" % [runtime().car.forward_speed_m_s(), stage()])

	# 1b Brake. Wrong: coasting, the handbrake, a reset, the throttle.
	check(header().contains("Step 1 of 5") and prompt().contains("hold S or Down"),
		"the brake prompt names S or Down: " + prompt())
	_pad_prompt_switch("LT", "the brake prompt names LT")
	var coast_from := runtime().car.forward_speed_m_s()
	run(60)
	check(stage() == "brake" and runtime().car.forward_speed_m_s() < coast_from,
		"coasting slows the car but does not complete brake")
	hold([KEY_SPACE])
	run(20)
	release()
	check(stage() == "brake" and runtime().drift_phase == GRIP, "the handbrake alone does not complete brake")
	_hold_reset()
	check(world.simulation.manual_reset_count == 1 and stage() == "brake",
		"a manual reset (speed to 2 m/s) does not complete brake")
	hold([KEY_W])
	run(240)
	release()
	check(stage() == "brake" and runtime().car.forward_speed_m_s() > 8.0, "the throttle does not complete brake")
	hold([KEY_S])
	run(120, func() -> bool: return stage() != "brake")
	release()
	check(stage() == "bend", "holding S completes brake: " + stage())

	# 2 Take a bend. Wrong: a reset in the bend, leaving the road in it.
	check(header().contains("Step 2 of 5") and prompt().contains("stay on the road") and prompt().contains("A / D"),
		"the bend prompt names A / D: " + prompt())
	_pad_prompt_switch("left stick", "the bend prompt names the left stick")
	hold([KEY_W])
	run(MAX_WAIT_TICKS, func() -> bool: return int(tut().get("active_bend", -1)) >= 0)
	var first := int(tut().get("active_bend", -1))
	check(first >= 0, "the car enters a bend on the road")
	run(20)
	_hold_reset()
	check(int(tut().get("active_bend", -1)) == -1, "a reset in the bend voids its traversal")
	run(MAX_WAIT_TICKS, func() -> bool: return _past_bend(first))
	check(stage() == "bend", "finishing a bend after a reset in it does not complete the step")
	run(MAX_WAIT_TICKS, func() -> bool: return int(tut().get("active_bend", -1)) >= 0)
	var second := int(tut().get("active_bend", -1))
	var recoveries := runtime().recovery_count
	hold([KEY_W, KEY_D])
	run(MAX_WAIT_TICKS, func() -> bool: return not bool(runtime().last_rules.get("on_corridor", true)))
	release()
	check(not bool(runtime().last_rules.get("on_corridor", true)) and int(tut().get("active_bend", -1)) == -1,
		"leaving the road in a bend voids its traversal")
	hold([KEY_W])
	run(MAX_WAIT_TICKS, func() -> bool: return _past_bend(second) or runtime().recovery_count != recoveries)
	check(stage() == "bend", "a bend left off the road does not complete the step")
	run(MAX_WAIT_TICKS, func() -> bool: return stage() != "bend")
	release()
	check(stage() == "drift" and int(tut().get("last_bend", -1)) >= 0,
		"driving a whole bend on the road completes the step: %s" % [tut()])

	# 3 Drift. Wrong: steering alone, the handbrake alone, below entry speed.
	check(header().contains("Step 3 of 5") and prompt().contains("Space (handbrake)") and prompt().contains("S (brake)")
		and prompt().contains("44 km/h"), "the drift prompt names Space and S: " + prompt())
	_pad_prompt_switch("A (handbrake)", "the drift prompt names A")
	_settle_on_road()
	_speed_up(18.0)
	hold([KEY_W, KEY_A])
	run(20)
	hold([KEY_W, KEY_D])
	run(20)
	release()
	check(stage() == "drift" and runtime().drift_phase == GRIP, "steering alone does not drift")
	hold([KEY_W])
	_tap(KEY_SPACE)
	run(5)
	check(stage() == "drift" and runtime().drift_phase == GRIP, "the handbrake alone does not drift")
	release()
	hold([KEY_S])
	run(MAX_WAIT_TICKS, func() -> bool: return runtime().car.forward_speed_m_s() < 9.0)
	release()
	hold([KEY_D])
	run(12)
	_tap(KEY_SPACE)
	run(3)
	release()
	check(stage() == "drift" and runtime().drift_phase == GRIP,
		"below the entry speed steering and the handbrake do not drift")
	_drift()
	check(stage() == "recover" and runtime().drift_phase in [ENTRY, SUSTAINED],
		"steering and tapping Space above the entry speed completes the drift step: %s" % stage())

	# 4 Recover. Wrong: holding the drift; a reset sends the player back.
	check(header().contains("Step 4 of 5") and prompt().contains("let go of the steering"), "the recover prompt: " + prompt())
	_pad_prompt_switch("center the left stick", "the recover prompt names the left stick")
	hold([KEY_W, KEY_D])
	run(20)
	check(stage() == "recover" and runtime().drift_phase == SUSTAINED, "a held drift does not complete recover")
	# The pause menu's Reset Car applies on the next tick.
	world.toggle_pause()
	release()
	check(world._flow_button_texts().has("Reset Car"), "the pause menu offers Reset Car: %s" % [world._flow_button_texts()])
	world._on_button("reset_car")
	run(1)
	check(not world.paused and stage() == "drift" and runtime().drift_phase == GRIP,
		"a reset during recover sends the player back to the drift step: %s" % stage())
	_settle_on_road()
	_drift()
	check(stage() == "recover", "a second drift returns to recover")
	# A crash with the steering held. The kinematic backend has no walls, so
	# the test takes 12 m/s off the committed car between two ticks, the
	# speed loss a wall hit gives in the Jolt backend: DriftPhaseModel ends
	# the drift with MAJOR_IMPACT_RECOVERY and then restores grip while D is
	# still held. Before round 2 this completed the step.
	hold([KEY_W, KEY_D])
	run(10)
	var resets := _reset_counts()
	var car := runtime().car
	car.velocity_m_s *= maxf(0.0, car.forward_speed_m_s() - 12.0) / car.forward_speed_m_s()
	var event := _run_to_drift_exit()
	check(event == DriftPhaseModel.Event.MAJOR_IMPACT_RECOVERY, "the speed loss ends the drift as a major impact: event %d" % event)
	run(MAX_WAIT_TICKS, func() -> bool: return runtime().drift_phase == GRIP)
	check(stage() == "drift" and runtime().drift_phase == GRIP and _held.has(KEY_D) and _reset_counts() == resets,
		"an impact that ends the drift with the steering held sends the player back to the drift step: %s" % stage())
	# Too little speed with the steering held: LOW_SPEED_RECOVERY, then grip.
	_settle_on_road()
	_drift(15.0)
	check(stage() == "recover", "a drift just above the entry speed returns to recover")
	resets = _reset_counts()
	hold([KEY_S, KEY_D])
	event = _run_to_drift_exit()
	check(event == DriftPhaseModel.Event.LOW_SPEED_RECOVERY, "braking ends the drift for low speed: event %d" % event)
	run(MAX_WAIT_TICKS, func() -> bool: return runtime().drift_phase == GRIP)
	check(stage() == "drift" and _held.has(KEY_D) and _reset_counts() == resets,
		"a drift that ends for low speed with the steering held sends the player back to the drift step: %s" % stage())
	release()
	# The taught action: letting go of the steering ends the drift, then grip.
	_settle_on_road()
	_drift()
	check(stage() == "recover", "a fourth drift returns to recover")
	hold([KEY_W])
	event = _run_to_drift_exit()
	check(event == DriftPhaseModel.Event.STEERING_UNWIND_RECOVERY and stage() == "recover" and bool(tut().get("unwound", false)),
		"letting go of the steering ends the drift by unwinding: event %d, %s" % [event, stage()])
	run(MAX_WAIT_TICKS, func() -> bool: return stage() != "recover")
	release()
	check(stage() == "reset" and runtime().drift_phase == GRIP, "grip after the unwind completes recover: " + stage())

	# 5 Reset. Wrong: a short tap, an automatic recovery.
	check(header().contains("Step 5 of 5") and prompt().contains("hold R for one second") and prompt().contains("pause (Esc)"),
		"the reset prompt names R and Esc: " + prompt())
	_pad_prompt_switch("hold Y for one second, or pause (Start)", "the reset prompt names Y and Start")
	var manual := world.simulation.manual_reset_count
	hold([KEY_R])
	run(30)
	release()
	run(5)
	check(stage() == "reset" and world.simulation.manual_reset_count == manual, "a short tap of R does not reset")
	recoveries = runtime().recovery_count
	hold([KEY_W, KEY_D])
	run(MAX_WAIT_TICKS, func() -> bool: return not bool(runtime().last_rules.get("on_corridor", true)))
	hold([KEY_W])
	run(MAX_WAIT_TICKS, func() -> bool: return runtime().recovery_count != recoveries)
	release()
	check(runtime().recovery_count == recoveries + 1 and world.simulation.manual_reset_count == manual and stage() == "reset",
		"an automatic recovery off the road does not complete reset")
	hold([KEY_R])
	run(RESET_HOLD_TICKS, func() -> bool: return stage() != "reset")
	release()
	check(stage() == "complete" and world.simulation.manual_reset_count == manual + 1, "a held R completes reset: " + stage())

	# Completion: Replay Tutorial at once, from the pause menu.
	var focus := world.get_viewport().gui_get_focus_owner() as Button
	check(world.paused and focus != null and focus.text == "Replay Tutorial",
		"completion pauses with Replay Tutorial focused: %s" % [world._flow_button_texts()])
	check(header().contains("COMPLETE") and hint().contains("Replay Tutorial"), "the panel says the tutorial is complete: %s / %s" % [prompt(), hint()])
	check(world._flow_button_texts().has("Return to Menu") and not world._flow_button_texts().has("Skip Tutorial"),
		"the completed tutorial offers Return to Menu: %s" % [world._flow_button_texts()])
	var attempt := world.attempt_id
	if focus != null:
		focus.pressed.emit()
	check(stage() == "accelerate" and world.attempt_id == attempt + 1 and not world.paused
		and runtime().distance_m < 0.0 and world.simulation.state.phase != RaceSimulation.RaceState.Phase.RUNNING,
		"Replay restarts step 1 on the grid in a new attempt (attempt %d)" % world.attempt_id)
	check(world.flow.accepted_result().is_empty() and not world._owns_pending_result(), "the tutorial records no result")

	# Skip: the steps stop; Replay brings them back.
	run(200)
	world.toggle_pause()
	check(world._flow_button_texts().has("Skip Tutorial"), "the pause menu offers Skip Tutorial: %s" % [world._flow_button_texts()])
	world._on_button("skip_tutorial")
	hold([KEY_W])
	run(300)
	release()
	check(stage() == "skipped" and not world.paused and header().contains("SKIPPED"),
		"Skip resumes driving and no step completes: %s" % stage())
	world._on_button("restart_practice")
	check(stage() == "accelerate", "Replay after Skip starts at step 1 again")

	# Return to Menu: the real deferred scene change. Guest keeps the menu
	# scene away from the default profile paths.
	world.toggle_pause()
	world._on_button("menu")
	check(bool(world.ownership_report()["abandon_confirm_open"]), "Return to Menu asks first")
	FlowScene.selected_profile_slot = 0
	world._on_button("confirm_abandon")
	check(world.flow.snapshot()["state"] == GameFlow.State.MENU and world.flow.accepted_result().is_empty(),
		"leaving records no result")
	var menu := await _await_menu()
	check(menu != null, "Return to Menu opens the main menu")
	world = null
	await _close()


# --- Step 4's rule on synthetic ticks ----------------------------------------

## The ends of a drift the kinematic backend cannot produce in this test
## (leaving the ground, contact, a change the tutorial cannot classify), and
## an impact inside the recovery window after the unwind, on the pure rules.
func _pure_recover_rules() -> void:
	var script: GDScript = load(TUTORIAL_SCRIPT) as GDScript if ResourceLoader.exists(TUTORIAL_SCRIPT) else null
	var constants: Dictionary = script.get_script_constant_map() if script != null else {}
	if not constants.has("Steps") or not constants.has("Tick"):
		check(false, "the tutorial's step rules load")
		return
	var stages: Dictionary = constants["STAGE_BY_NAME"]
	var phase := DriftPhaseModel.Phase
	var event := DriftPhaseModel.Event
	var cases := {
		"leaving the ground": [[phase.AIRBORNE, event.AIRBORNE]],
		"a contact reset": [[phase.GRIP, event.NONE]],
		"an unclassified change": [[phase.RECOVERY, -1]],
		"leaving the ground after the unwind": [[phase.RECOVERY, event.STEERING_UNWIND_RECOVERY], [phase.AIRBORNE, event.AIRBORNE]],
	}
	for label: String in cases:
		var steps: Object = _recover_steps(constants)
		for change: Array in cases[label]:
			steps.advance(_tick(constants, change[0], change[1]))
		check(steps.stage == stages["drift"], "%s sends the player back to the drift step" % label)
	var steps: Object = _recover_steps(constants)
	steps.advance(_tick(constants, phase.RECOVERY, event.STEERING_UNWIND_RECOVERY))
	steps.advance(_tick(constants, phase.RECOVERY, event.NONE))
	check(steps.stage == stages["recover"] and steps.unwound, "an impact inside the recovery window keeps the unwind")
	steps.advance(_tick(constants, phase.GRIP, event.GRIP_RESTORED))
	check(steps.stage == stages["reset"], "grip restored after the unwind completes recover")


func _recover_steps(p_constants: Dictionary) -> Object:
	var steps: Object = (p_constants["Steps"] as GDScript).new()
	steps.restart(_tick(p_constants, DriftPhaseModel.Phase.SUSTAINED, DriftPhaseModel.Event.NONE))
	steps.stage = p_constants["STAGE_BY_NAME"]["recover"]
	return steps


func _tick(p_constants: Dictionary, p_phase: int, p_event: int) -> Object:
	var tick: Object = (p_constants["Tick"] as GDScript).new()
	tick.drift_phase = p_phase
	tick.drift_event = p_event
	tick.forward_speed_m_s = 20.0
	return tick


# --- Remapped presets ---------------------------------------------------------

func _remapped_profile() -> Dictionary:
	var keys := BindingPreset.from_bindings(PlayerRoster.Device.DeviceKind.KEYBOARD, {
		"steer_left": [KEY_J], "steer_right": [KEY_L], "throttle": [KEY_I], "brake": [KEY_K],
		"handbrake": [KEY_U], "camera": [KEY_Y], "reset": [KEY_T], "rear_view": [KEY_SHIFT],
		"pause": [KEY_P],
	})
	var buttons := BindingPreset.from_bindings(PlayerRoster.Device.DeviceKind.GAMEPAD, {
		"handbrake": [JOY_BUTTON_B], "camera": [JOY_BUTTON_Y], "reset": [JOY_BUTTON_X],
		"rear_view": [JOY_BUTTON_LEFT_SHOULDER], "pause": [JOY_BUTTON_START],
	})
	var profile := ProfileSchemaV2.default_profile()
	profile["control_presets"] = {"device:keyboard:": keys.to_dictionary(), "kind:gamepad": buttons.to_dictionary()}
	# The largest solo HUD scale, which the tutorial panel follows.
	var settings := ProfileSchemaV2.host_slot_settings(profile)
	settings.hud_scale = PlayerRoster.MAX_HUD_SCALE
	return ProfileSchemaV2.with_host_slot_settings(profile, settings)


func _remapped() -> void:
	check(prompt().contains("hold I until") and hint().contains("Pause (P)"), "remapped: accelerate names I and P: %s / %s" % [prompt(), hint()])
	check(is_equal_approx(float(tut().get("hud_scale", 0.0)), PlayerRoster.MAX_HUD_SCALE) and _prompt_font_size() == 45,
		"the panel follows the profile's HUD scale 1.5: prompt at %d px" % _prompt_font_size())
	var script: GDScript = load(TUTORIAL_SCRIPT) as GDScript if ResourceLoader.exists(TUTORIAL_SCRIPT) else null
	var keyboard: BindingPreset = world._solo_bindings.preset_for(false)
	var pad: BindingPreset = world._solo_bindings.preset_for(true)
	# Every step's text, keyboard and controller, from the presets in use.
	var expected := {
		"brake": [["hold K"], ["hold LT"]],
		"bend": [["J / L"], ["left stick"]],
		"drift": [["U (handbrake)", "K (brake)"], ["B (handbrake)", "LT (brake)"]],
		"recover": [["let go of the steering"], ["center the left stick"]],
		"reset": [["hold T for one second", "pause (P)"], ["hold X for one second", "pause (Start)"]],
	}
	for stage_name: String in expected:
		var stage_value := int(script.get_script_constant_map().get("STAGE_BY_NAME", {}).get(stage_name, -1)) if script != null else -1
		for index in 2:
			var preset: BindingPreset = keyboard if index == 0 else pad
			var lines: PackedStringArray = script.call("prompt_lines", stage_value, preset, false) if script != null else PackedStringArray()
			var text := " ".join(lines)
			var ok := not lines.is_empty()
			for part: String in expected[stage_name][index]:
				ok = ok and text.contains(part)
			check(ok, "remapped %s %s: %s" % ["keyboard" if index == 0 else "controller", stage_name, text])
	var imperial: PackedStringArray = script.call("prompt_lines", 0, keyboard, true) if script != null else PackedStringArray()
	check(" ".join(imperial).contains("32 mph"), "imperial units name 32 mph: %s" % [imperial])
	# The remapped keys drive the steps.
	run(200)
	hold([KEY_W])
	run(120)
	release()
	check(stage() == "accelerate" and runtime().car.forward_speed_m_s() < 0.5, "the old W no longer accelerates")
	hold([KEY_I])
	run(MAX_WAIT_TICKS, func() -> bool: return stage() != "accelerate")
	release()
	check(stage() == "brake", "the remapped I completes accelerate")
	_pad_prompt_switch("hold LT", "remapped: the pad brake prompt")
	hold([KEY_K])
	run(120, func() -> bool: return stage() != "brake")
	release()
	check(stage() == "bend" and prompt().contains("J / L"), "the remapped K completes brake; the bend prompt names J / L: " + prompt())
	# The rest with the remapped keys, and step 5 through the pause menu.
	hold([KEY_I])
	run(MAX_WAIT_TICKS, func() -> bool: return stage() != "bend")
	check(stage() == "drift", "the remapped I drives a bend: " + stage())
	_speed_up_with(KEY_I, 30.0)
	hold([KEY_I, KEY_L])
	run(12)
	_tap(KEY_U)
	run(2)
	check(stage() == "recover", "the remapped L and U drift: " + stage())
	hold([KEY_I])
	run(MAX_WAIT_TICKS, func() -> bool: return stage() != "recover")
	release()
	check(stage() == "reset" and prompt().contains("hold T for one second"), "letting go of L recovers; the reset prompt names T: " + prompt())
	var manual := world.simulation.manual_reset_count
	world.toggle_pause()
	release()
	world._on_button("reset_car")
	run(1)
	check(stage() == "complete" and world.simulation.manual_reset_count == manual + 1 and world.paused,
		"Reset Car in the pause menu completes reset and pauses on completion: %s" % stage())


# --- The main menu's Tutorial entry -------------------------------------------

func _menu_entry() -> void:
	FlowScene.selected_profile_slot = 1
	var primary := _folder("menu")
	var menu := MENU.instantiate() as MainMenuPlaceholder
	menu._primary_path = primary
	menu._backup_path = primary + ".bak"
	root.add_child(menu)
	current_scene = menu
	await process_frame
	menu._on_save_pressed()
	var saved := _read(primary)
	check(saved != "<absent>", "setup: a saved profile")
	(menu.get_node("Center/Panel/TutorialButton") as Button).pressed.emit()
	await process_frame
	await process_frame
	world = current_scene as RaceWorld
	check(world != null and world._initialized, "the menu's Tutorial entry opens RaceWorld")
	if world == null or not world._initialized:
		await _close()
		return
	var event: Dictionary = world._active_event.to_dictionary()
	check(bool(world.get("tutorial_enabled")) and stage() == "accelerate", "with the tutorial at step 1")
	check(event.get("mode") == "practice" and event.get("course_id") == COURSE and int(event.get("participant_count", 0)) == 1
		and world.simulation.cars.size() == 1, "on solo Practice at Riviera Run with no opponents: %s" % [event])
	check(world.simulation.state.safety_cap_tick == -1 and world.simulation.state.deadline_tick == -1,
		"with no timer or deadline")
	check(not world._writes_profile() and not FlowScene.tutorial_enabled, "Practice writes no profile; the Driving Lab flag stays off")
	world.set_physics_process(false)
	run(200)
	hold([KEY_W])
	run(MAX_WAIT_TICKS, func() -> bool: return stage() != "accelerate")
	release()
	check(stage() == "brake", "the menu's tutorial advances on the course")
	await _close()
	check(_read(primary) == saved, "the tutorial saved nothing to the profile")
	_remove_folder(primary.get_base_dir())


# --- Helpers -------------------------------------------------------------------

func _start(profile: Dictionary) -> bool:
	FlowScene.profile_snapshot = profile
	var config := EventConfig.default_config()
	config.mode = "practice"
	config.course_id = COURSE
	config.car_id = CAR
	config.participant_count = 1
	config.seeded_grid = false
	config.finish_policy = "free_run"
	world = RACE.instantiate() as RaceWorld
	world.event_config = config
	world.set("tutorial_enabled", true)
	root.add_child(world)
	current_scene = world
	await process_frame
	await process_frame
	check(world._initialized, "race initializes: " + world.setup_error)
	if not world._initialized:
		return false
	world.set_physics_process(false)
	check(world.get("_tutorial") != null, "the tutorial is attached to the Practice session")
	return world.get("_tutorial") != null


func _close() -> void:
	release()
	var scene := current_scene
	current_scene = null
	if is_instance_valid(scene):
		scene.queue_free()
	if is_instance_valid(world):
		world.queue_free()
	world = null
	await process_frame
	await process_frame


func _await_menu() -> MainMenuPlaceholder:
	for _frame in 30:
		await process_frame
		if current_scene is MainMenuPlaceholder:
			return current_scene as MainMenuPlaceholder
	return null


func tut() -> Dictionary:
	var node: Variant = world.get("_tutorial") if world != null else null
	return node.report() if node != null and node.has_method("report") else {}


func stage() -> String:
	return str(tut().get("stage", ""))


func header() -> String:
	return str(tut().get("header", ""))


func prompt() -> String:
	return str(tut().get("prompt", ""))


func hint() -> String:
	return str(tut().get("hint", ""))


func runtime() -> RaceSimulation.CarRuntime:
	return world.simulation.cars[world.HUMAN_ID]


## Advance up to `ticks` committed ticks, stopping early when `until` holds.
func run(ticks: int, until := Callable()) -> int:
	for index in ticks:
		if until.is_valid() and until.call():
			return index
		world.advance_fixed_tick()
		if not world.last_step_error.is_empty():
			check(false, "tick refused: " + world.last_step_error)
			return index
	return ticks


func hold(codes: Array[Key]) -> void:
	for code in _held:
		if not codes.has(code):
			key(code, false)
	for code in codes:
		if not _held.has(code):
			key(code, true)
	_held = codes.duplicate()


func release() -> void:
	hold([])


func _tap(code: Key) -> void:
	key(code, true)
	run(1)
	key(code, false)


func _hold_reset() -> void:
	var count := runtime().recovery_count
	var keep := _held.duplicate()
	keep.append(KEY_R)
	hold(keep)
	run(RESET_HOLD_TICKS, func() -> bool: return runtime().recovery_count != count)
	keep.erase(KEY_R)
	hold(keep)


## Back on the road, pointing along it: a manual reset when it is not.
func _settle_on_road() -> void:
	if not bool(runtime().last_rules.get("on_corridor", true)) or absf(runtime().car.heading_rad) > 0.05:
		var keep := _held.duplicate()
		_hold_reset()
		hold(keep)


func _speed_up(target: float) -> void:
	_speed_up_with(KEY_W, target)


func _speed_up_with(p_throttle: Key, target: float) -> void:
	hold([p_throttle])
	run(MAX_WAIT_TICKS, func() -> bool: return runtime().car.forward_speed_m_s() >= target)


## Steer right above the entry speed and tap Space.
func _drift(p_speed_m_s := 30.0) -> void:
	_speed_up(p_speed_m_s)
	hold([KEY_W, KEY_D])
	run(12)
	_tap(KEY_SPACE)
	run(2)
	check(runtime().car.forward_speed_m_s() > DRIFT_MIN_M_S, "the drift starts above the entry speed")


## Advance until the drift (entry or sustained) ends; the tutorial's reading
## of why it ended (DriftPhaseModel.Event), or -1 without one.
func _run_to_drift_exit() -> int:
	run(MAX_WAIT_TICKS, func() -> bool: return runtime().drift_phase not in [ENTRY, SUSTAINED])
	var reported := int(tut().get("drift_event", -1))
	var committed = runtime().get("drift_event")
	check(typeof(committed) == TYPE_INT and reported == committed,
		"the tutorial reads the simulation's committed drift event: %s / %d" % [committed, reported])
	return reported


func _prompt_font_size() -> int:
	var node: Variant = world.get("_tutorial") if world != null else null
	var label := (node as Node).find_child("Prompt", true, false) as Label if node != null else null
	return label.get_theme_font_size("font_size") if label != null else 0


func _reset_counts() -> Array:
	return [runtime().recovery_count, world.simulation.manual_reset_count]


func _past_bend(index: int) -> bool:
	var bends: Array = tut().get("bends", [])
	if index < 0 or index >= bends.size():
		return true
	var station := runtime().station_m
	return station >= float(bends[index][1]) and station < float(bends[index][1]) + 50.0


## Riviera Run's corners of at least 30 degrees, by station (sections 02,
## 04, 05, 06, 08, 11, 13, 14, 15 and 17 of content/courses/riviera_run.json).
func _bends_are_riviera() -> bool:
	var bends: Array = tut().get("bends", [])
	if bends.size() != 10:
		return false
	var first: Array = bends[0]
	return absf(float(first[0]) - 350.0) < 1.0 and absf(float(first[1]) - 554.2) < 1.0


## A pad button with no race action (LS) switches the prompts to the pad in
## place; the next key press switches them back.
func _pad_prompt_switch(part: String, label: String) -> void:
	var keyboard := prompt()
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = JOY_BUTTON_LEFT_STICK
	event.pressed = true
	Input.parse_input_event(event)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	check(prompt().contains(part) and hint().contains("Pause (Start)"), "%s: %s / %s" % [label, prompt(), hint()])
	key(KEY_SHIFT, true)
	key(KEY_SHIFT, false)
	check(prompt() == keyboard, "a key press switches the prompt back to the keyboard: " + prompt())


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _folder(label: String) -> String:
	_serial += 1
	var folder := ProjectSettings.globalize_path("user://").path_join("course-tutorial-test").path_join("%d-%02d-%s" % [OS.get_process_id(), _serial, label])
	DirAccess.make_dir_recursive_absolute(folder)
	return folder.path_join("profile.json")


func _remove_folder(path: String) -> void:
	if not path.begins_with(ProjectSettings.globalize_path("user://")):
		return
	for directory in DirAccess.get_directories_at(path):
		_remove_folder(path.path_join(directory))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "<absent>"
