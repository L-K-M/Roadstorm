extends SceneTree
## Bounded real-menu smoke: enters Practice through JoinButton for every course,
## drives one complete ordered-gate lap, then checks pause and instant restart.

const MENU_SCENE := "res://scenes/main_menu.tscn"
const Presentation := preload("res://src/presentation/flow_scene.gd")
const Flow := preload("res://src/presentation/game_flow.gd")
const MAX_TICKS_PER_COURSE := 30000
var failures: Array[String] = []
var evidence: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)


func _settle(frames: int = 3) -> void:
	for frame in range(frames):
		await process_frame


func _make_menu(packed: PackedScene) -> Node:
	var menu := packed.instantiate()
	var profile_base := OS.get_environment("PRACTICE_TMP")
	if not profile_base.is_empty():
		# Use the menu's existing filesystem seam with an absolute isolated
		# path so the ordinary Save button also exercises real profile I/O.
		menu._primary_path = profile_base.path_join("practice-profile.json")
		menu._backup_path = menu._primary_path + ".bak"
	return menu


func _check_restart_boundary() -> void:
	var quick_race := Flow.new()
	quick_race.apply_event(Flow.Event.JOIN)
	quick_race.apply_event(Flow.Event.SELECT_PROFILE, {"profile_id": "driver", "car_id": "car.sparrow"})
	quick_race.apply_event(Flow.Event.SET_READY, {"ready_state": Flow.ReadyState.READY})
	quick_race.apply_event(Flow.Event.START_RACE)
	var before := quick_race.snapshot()
	var restart := quick_race.apply_event(Flow.Event.RESTART_PRACTICE)
	_check(not restart["ok"] and quick_race.snapshot() == before, "Practice restart modified a live Quick Race")
	var rematch := quick_race.apply_event(Flow.Event.REMATCH, {"practice_restart": true})
	_check(not rematch["ok"] and quick_race.snapshot() == before, "live Quick Race accepted a rematch")
	var invalid_config := EventConfig.from_dictionary({"finish_policy": "free_run"})
	_check(not invalid_config["ok"], "Quick Race accepted Practice finish policy")


func _run() -> void:
	_check_restart_boundary()
	var packed := load(MENU_SCENE) as PackedScene
	_check(packed != null, "main menu scene did not load")
	if packed == null:
		finish()
		return
	var menu := _make_menu(packed)
	root.add_child(menu)
	current_scene = menu
	await _settle()
	_check(menu.get_node("Center/Panel/JoinButton").text == "Practice", "normal menu Practice entry label changed")
	var save_button := menu.get_node("Center/Panel/SaveButton") as Button
	save_button.emit_signal("pressed")
	await _settle()
	_check(menu._has_valid_profile, "ordinary menu could not create the isolated test profile: %s" % menu._profile_status.text)
	var tutorial_button := menu.get_node("Center/Panel/TutorialButton") as Button
	_check(tutorial_button != null, "separate Tutorial button is missing")
	if tutorial_button != null:
		# The Tutorial is solo Practice on Riviera Run with the course
		# tutorial over it (tests/presentation/test_course_tutorial.gd).
		tutorial_button.emit_signal("pressed")
		await _settle()
		var tutorial_world := current_scene as RaceWorld
		_check(tutorial_world != null and tutorial_world._initialized, "Tutorial button did not open RaceWorld")
		if tutorial_world != null and tutorial_world._initialized:
			_check(tutorial_world.tutorial_enabled and tutorial_world._tutorial != null and tutorial_world._tutorial.is_active(), "Tutorial button did not attach the course tutorial")
			_check(tutorial_world._active_event.mode == "practice" and tutorial_world._active_event.course_id == "course.riviera_run" and tutorial_world._active_event.participant_count == 1, "Tutorial is not solo Practice on Riviera Run")
			_check(not Presentation.tutorial_enabled, "Tutorial button enabled the Driving Lab tutorial")
		current_scene.queue_free()
		menu = _make_menu(packed)
		root.add_child(menu)
		current_scene = menu
		await _settle()
	var course_option := menu.get_node("Center/Panel/Content/RaceCourses/Course") as OptionButton
	_check(course_option.item_count == 6, "expected all six courses in the ordinary menu")
	for index in range(course_option.item_count):
		if not is_instance_valid(menu):
			menu = _make_menu(packed)
			root.add_child(menu)
			current_scene = menu
			await _settle()
		course_option = menu.get_node("Center/Panel/Content/RaceCourses/Course") as OptionButton
		var course_id := str(course_option.get_item_metadata(index))
		course_option.select(index)
		var practice_button := menu.get_node("Center/Panel/JoinButton") as Button
		practice_button.emit_signal("pressed")
		await _settle()
		var world := current_scene as RaceWorld
		_check(world != null, "%s did not enter RaceWorld" % course_id)
		if world == null:
			finish()
			return
		_check(world._active_event.mode == "practice", "%s mode is not practice" % course_id)
		_check(world._active_event.course_id == course_id, "%s selected course mismatch" % course_id)
		_check(world._active_event.participant_count == 1, "%s is not solo" % course_id)
		_check(world.simulation.state.safety_cap_tick == -1, "%s retained a safety cap" % course_id)
		_check(world.simulation.state.deadline_tick == -1, "%s retained a deadline" % course_id)
		_check(world.simulation.state.finish_policy_name == "free_run", "%s lacks free-run policy" % course_id)
		world.set_physics_process(false)
		world.set_process(false)
		world.set_lab_driver(true)
		var ticks := 0
		while world.simulation.state.participant(world.HUMAN_ID).lap_index < 1 and ticks < MAX_TICKS_PER_COURSE:
			world.advance_fixed_tick()
			ticks += 1
			if not world.last_step_error.is_empty():
				break
		var participant := world.simulation.state.participant(world.HUMAN_ID)
		_check(participant.lap_index >= 1, "%s did not complete a real lap" % course_id)
		_check(world.flow.snapshot()["state"] == world.Flow.State.RACING, "%s left RACING after a lap" % course_id)
		_check(not world.simulation.state.is_finished, "%s finished after a lap" % course_id)
		_check(participant.status == world.Simulation.RaceState.ParticipantStatus.ACTIVE, "%s participant is not active" % course_id)
		_check(participant.lap_times_us.is_empty(), "%s retained lap-time history" % course_id)
		_check(world.simulation.telemetry.size() <= world.Simulation.PRACTICE_TELEMETRY_LIMIT, "%s telemetry is unbounded" % course_id)
		var telemetry_before_restart := world.simulation.telemetry.size()
		var first_lap_ticks := ticks
		if index == 0:
			var second_lap_start := ticks
			while participant.lap_index < 2 and ticks < MAX_TICKS_PER_COURSE:
				world.advance_fixed_tick()
				ticks += 1
				if not world.last_step_error.is_empty():
					break
			_check(participant.lap_index >= 2, "%s did not continue into a second free lap" % course_id)
			_check(participant.next_gate_index >= 1 and participant.next_gate_index < world.simulation.state.gates.size(), "%s ordered gates did not reset for lap two" % course_id)

		_check(world._results.text.is_empty(), "%s displayed a result" % course_id)
		_check(world._solo_profile.get("credits", 0) == 0, "%s changed credits" % course_id)
		world.toggle_pause()
		var paused_ticks := world.simulation.state.race_ticks
		world.advance_fixed_tick()
		_check(world.paused and world.simulation.state.race_ticks == paused_ticks, "%s pause did not freeze ticks" % course_id)
		world.toggle_pause()
		world.advance_fixed_tick()
		_check(not world.paused and world.simulation.state.race_ticks == paused_ticks + 1, "%s resume did not advance one tick" % course_id)
		var reset_button: Button = null
		var has_reset_car := false
		for child in world._buttons.get_children():
			if child is Button and child.text == "Restart Practice":
				reset_button = child
			has_reset_car = has_reset_car or (child is Button and child.text == "Reset Car")
		_check(has_reset_car, "%s pause menu has no immediate reset action" % course_id)
		_check(reset_button != null, "%s pause menu has no restart action" % course_id)
		var previous_attempt := world.attempt_id
		if reset_button != null:
			reset_button.emit_signal("pressed")
		_check(world.attempt_id == previous_attempt + 1, "%s restart did not create the next attempt" % course_id)
		_check(world.simulation.state.race_ticks == 0, "%s restart did not reset ticks" % course_id)
		_check(world.simulation.state.participant(world.HUMAN_ID).lap_index == 0, "%s restart did not reset lap count" % course_id)
		_check(world.last_step_error.is_empty(), "%s restart error: %s" % [course_id, world.last_step_error])
		evidence.append({"course_id": course_id, "first_lap_ticks": first_lap_ticks, "total_ticks": ticks, "telemetry_before_restart": telemetry_before_restart,
			"lap_times": participant.lap_times_us.size(), "flow": world.flow.snapshot()["state"],
			"attempt_after_restart": world.attempt_id})
		world.return_to_menu()
		await _settle(8)
		if is_instance_valid(menu):
			menu.queue_free()
		menu = _make_menu(packed)
		root.add_child(menu)
		current_scene = menu
		await _settle()
	print("COURSE_PRACTICE_SMOKE " + JSON.stringify({"ok": failures.is_empty(), "failures": failures, "evidence": evidence}))
	finish()


func finish() -> void:
	quit(0 if failures.is_empty() else 1)
