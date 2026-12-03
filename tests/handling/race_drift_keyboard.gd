extends SceneTree

var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://scenes/main_menu.tscn")
	await process_frame
	await process_frame
	var menu := current_scene
	menu.get_node("%JoinButton").pressed.emit()
	await process_frame
	await process_frame
	var race := current_scene as RaceWorld
	if race == null or not race._initialized:
		failures.append("Practice did not open through the actual menu.")
		_finish()
		return
	race.set_physics_process(false)
	for tick in 181:
		race.advance_fixed_tick()
	Input.action_press("race_throttle")
	var car: RaceSimulation.CarRuntime = race.simulation.cars[race.HUMAN_ID]
	for tick in 360:
		if car.car.forward_speed_m_s() >= 24.0:
			break
		race.advance_fixed_tick()
	Input.action_press("race_right")
	for tick in 12:
		race.advance_fixed_tick()
	var speed_at_entry := car.car.forward_speed_m_s()
	Input.action_press("race_handbrake")
	race.advance_fixed_tick()
	var sampled := car.executed_command.handbrake
	Input.action_release("race_handbrake")
	var peak := car.drift_blend
	for tick in 30:
		race.advance_fixed_tick()
		peak = maxf(peak, car.drift_blend)
	Input.action_release("race_right")
	Input.action_release("race_throttle")
	if race.simulation.drift_phase_revision != RaceDriftPhase.RULE_REVISION:
		failures.append("Practice did not activate the current drift phase rule.")
	if sampled < 0.9 or speed_at_entry < 12.0 or peak <= 0.0:
		failures.append("Handbrake from the ordinary keyboard adapter did not initiate drift.")
	if not race.last_step_error.is_empty():
		failures.append(race.last_step_error)
	print("RACE_KEYBOARD_DRIFT speed_m_s=%.3f handbrake=%.2f blend=%.3f" % [speed_at_entry, sampled, peak])
	if not race.return_to_menu():
		failures.append("Practice could not return through its ordinary menu path.")
	for frame in range(12):
		await process_frame
	_finish()


func _finish() -> void:
	print("RACE_KEYBOARD_DRIFT_RESULT " + JSON.stringify({"failures": failures}))
	quit(0 if failures.is_empty() else 1)
