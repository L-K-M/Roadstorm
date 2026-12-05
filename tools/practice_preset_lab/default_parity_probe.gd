extends SceneTree

const GAME := "res://scenes/game.tscn"
const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	FlowSceneScript.flow = GameFlow.new(GameFlow.Mode.PRACTICE)
	FlowSceneScript.flow.apply_event(GameFlow.Event.JOIN)
	FlowSceneScript.flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "player_one", "car_id": "car.sparrow"})
	FlowSceneScript.flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
	FlowSceneScript.flow.apply_event(GameFlow.Event.START_RACE)
	FlowSceneScript.profile_snapshot = ProfileSchemaV2.default_profile()
	FlowSceneScript.has_valid_profile = false
	FlowSceneScript.tutorial_enabled = true
	FlowSceneScript.selected_car_id = "car.sparrow"
	var game := load(GAME).instantiate() as GamePlaceholder
	root.add_child(game)
	var lab := game._drive_lab
	lab.set_auto_tick(false)
	var result := {"command_mode": lab.command_mode, "prompts": [], "commands": {}}
	for step in range(6):
		game._tutorial.step = step
		game._tutorial.refresh()
		result["prompts"].append(game._tutorial.status_label.text)
	for entry in [
		["W", Key.KEY_W], ["Up", Key.KEY_UP], ["S", Key.KEY_S], ["Down", Key.KEY_DOWN],
		["A", Key.KEY_A], ["Left", Key.KEY_LEFT], ["D", Key.KEY_D], ["Right", Key.KEY_RIGHT],
		["Space", Key.KEY_SPACE],
	]:
		lab._clear_keyboard_lifecycle_state()
		lab._keys[int(entry[1])] = true
		var command: DriverCommand = lab._sample_keyboard_command()
		result["commands"][String(entry[0])] = {
			"steer": command.steer, "throttle": command.throttle, "brake": command.brake,
			"handbrake": command.handbrake, "reset_requested": command.reset_requested,
			"reset_held": command.reset_held,
		}
		lab._keys.clear()
		lab._keyboard_controls.clear_lifecycle_state()
	lab._clear_keyboard_lifecycle_state()
	lab._keys[Key.KEY_A] = true
	var ramp: Array[float] = []
	for index in range(16):
		ramp.append(lab._sample_keyboard_command().steer)
	result["steer_ramp"] = ramp
	lab._keys.clear()
	lab._keyboard_controls.clear_lifecycle_state()
	var camera_before := lab.camera_mode_cycles
	lab._unhandled_input(_key_event(Key.KEY_C, true))
	result["camera_cycles"] = lab.camera_mode_cycles - camera_before
	lab._unhandled_input(_key_event(Key.KEY_SHIFT, true))
	result["rear_view"] = lab.is_rear_view_held()
	lab._unhandled_input(_key_event(Key.KEY_SHIFT, false))
	result["back_hint"] = game.get_node("GameOverlay/BackHint").text
	game._input(_key_event(Key.KEY_ESCAPE, true))
	result["escape_paused"] = game._paused
	game._input(_key_event(Key.KEY_ESCAPE, true))
	result["escape_resumed"] = not game._paused
	lab._keys[Key.KEY_R] = true
	for index in range(61):
		lab._sample_keyboard_command()
	result["reset_count"] = lab.reset_count
	print("PARITY_PROBE " + JSON.stringify(result))
	game.queue_free()
	await process_frame
	await process_frame
	await process_frame
	quit(0)


func _key_event(p_code: Key, p_pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = p_code
	event.pressed = p_pressed
	return event
