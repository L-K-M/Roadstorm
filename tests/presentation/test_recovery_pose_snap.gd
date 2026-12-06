extends SceneTree
## ci-timeout: 180
## A recovery moves a car within one fixed tick. RaceWorld draws each car by
## interpolating between its previous and current committed poses, and the
## chase camera follows that pose exactly (no smoothing, no engine
## interpolation), so a recovered car must start its interpolation at the new
## pose; otherwise the frames before the next tick show the car and camera
## part-way along the jump. Opens Practice through the real menu, applies the
## simulation's own shortcut-reset recovery and runs one tick through
## RaceWorld.advance_fixed_tick().

const Rules := preload("res://src/race/race_rules.gd")
const GRID_TICKS := 181
const DRIVE_TICKS := 600
## The reset must move the car far enough to matter.
const MIN_JUMP_M := 50.0
const RESET_ANCHOR_STATION_M := 5.0
const SNAP_TOLERANCE_M := 1.0e-4
const MOVING_GAP_M := 0.05

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://scenes/main_menu.tscn")
	await process_frame
	await process_frame
	current_scene.get_node("%JoinButton").pressed.emit()
	await process_frame
	await process_frame
	var race := current_scene as RaceWorld
	_check(race != null and race._initialized, "Practice opens through the menu")
	if race == null or not race._initialized:
		_finish()
		return
	race.set_physics_process(false)
	race.set_process(false)
	for _tick in GRID_TICKS:
		race.advance_fixed_tick()
	Input.action_press("race_throttle")
	for _tick in DRIVE_TICKS:
		race.advance_fixed_tick()
	Input.action_release("race_throttle")
	var id: String = race.HUMAN_ID
	var moving := _gap(race, id)
	_check(moving > MOVING_GAP_M, "a moving car interpolates between ticks (%.3f m per tick)" % moving)
	var runtime: RaceSimulation.CarRuntime = race.simulation.cars[id]
	var decision := Rules.Decision.new()
	decision.shortcut_penalty = Rules.PENALTY_RESET
	decision.reset_anchor_index = 0
	decision.reset_anchor_station_s = RESET_ANCHOR_STATION_M
	var before: Transform3D = race._current_poses[id]
	var count := runtime.recovery_count
	race.simulation._recover(race.simulation.state.participant(id), runtime, decision)
	race.advance_fixed_tick()
	var jump := before.origin.distance_to((race._current_poses[id] as Transform3D).origin)
	_check(race.last_step_error.is_empty() and runtime.recovery_count == count + 1 and jump > MIN_JUMP_M,
		"the reset recovery moves the car back (%.1f m)" % jump)
	_check(_gap(race, id) <= SNAP_TOLERANCE_M,
		"the recovered car's interpolation starts at its new pose (gap %.3f m)" % _gap(race, id))
	Input.action_press("race_throttle")
	race.advance_fixed_tick()
	Input.action_release("race_throttle")
	_check(_gap(race, id) > 0.0, "the next tick interpolates again (%.4f m)" % _gap(race, id))
	race.return_to_menu()
	for _frame in 12:
		await process_frame
	_finish()


func _gap(p_race: RaceWorld, p_id: String) -> float:
	return (p_race._previous_poses[p_id] as Transform3D).origin.distance_to((p_race._current_poses[p_id] as Transform3D).origin)


func _check(p_condition: bool, p_message: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_message)


func _finish() -> void:
	print("RACE_RECOVERY_POSE_SNAP ", JSON.stringify({"pass": _failures.is_empty(), "checks": _checks, "failed": _failures.size(), "failures": _failures}))
	quit(0 if _failures.is_empty() else 1)
