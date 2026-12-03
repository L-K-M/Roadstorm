extends SceneTree

const MENU := "res://scenes/main_menu.tscn"
const RACE := "res://scenes/race.tscn"

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	change_scene_to_file(MENU)
	var menu := (await _await_scene(MENU)) as MainMenuPlaceholder
	_check(menu != null and menu._race_graybox_button.text == "Quick Race", "Quick Race is exposed by the actual menu")
	if menu == null:
		_finish()
		return
	var original_generation := ProfileSession.new().load().generation
	menu._quick_race_laps.select(1)
	menu._quick_race_difficulty.select(2)
	menu._race_graybox_button.pressed.emit()
	var abandoned := (await _await_scene(RACE)) as RaceWorld
	_check(abandoned != null and abandoned._initialized, "configured Quick Race starts")
	if abandoned == null or not abandoned._initialized:
		_finish()
		return
	_check(abandoned.simulation.state.laps == 3 and abandoned.simulation.difficulty == "expert",
		"menu carries default-schema lap count and Expert to the real race")
	_check(abandoned.return_to_menu(), "abandon through the real flow")
	menu = (await _await_scene(MENU)) as MainMenuPlaceholder
	_check(menu != null and ProfileSession.new().load().generation == original_generation, "abandon leaves the stored profile untouched")
	if menu == null:
		_finish()
		return
	var before := menu._profile.duplicate(true)
	menu._quick_race_laps.select(0)
	menu._quick_race_difficulty.select(0)
	menu._race_graybox_button.pressed.emit()
	var race := (await _await_scene(RACE)) as RaceWorld
	if race == null or not race._initialized:
		_check(false, "normal one-lap Quick Race starts")
		_finish()
		return
	race.set_lab_driver(true)
	for _frame in 39000:
		await process_frame
		if race.simulation.state.is_finished or not race.last_step_error.is_empty():
			break
	var result := race.flow.accepted_result()
	_check(result.get("outcome") == GameFlow.Outcome.COMPLETED and result.get("reward_eligible") == true,
		"the shared simulation produces an eligible Quick Race finish")
	var expected := RewardRules.race_credits(RewardRules.Mode.QUICK_RACE_SOLO, RewardRules.Outcome.FINISHED,
		int(result.get("finish_position", 0)), 1, 0.0)
	var saved := ProfileSession.new().load()
	_check(saved.ok and saved.profile["credits"] == before["credits"] + expected["credits"],
		"one-lap credit payout is scaled once and reaches the profile")
	if saved.ok:
		_check(saved.profile["progress"]["races_completed"] == before["progress"]["races_completed"] + 1
			and saved.profile["progress"]["best_lap_ms"] > 0, "counts and best standing lap are applied once")
		var event_id := "event-%012d" % int(before["next_event_sequence"])
		var duplicate := RaceProgress.complete(saved.profile, result, event_id, 1, 1_000_000, 0.0)
		_check(duplicate.get("already_applied", false) and not duplicate.has("profile"), "same finish event cannot pay again")
		_check(race._results.text.contains("%d credits earned" % expected["credits"]), "result shows the actual saved payout")
	_check(race.return_to_menu(), "results return to the real menu")
	menu = (await _await_scene(MENU)) as MainMenuPlaceholder
	_check(menu != null and menu._credits.text == "%d credits" % (before["credits"] + expected["credits"]), "menu shows the stored wallet")
	_finish()


func _await_scene(path: String) -> Node:
	for _frame in 180:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("QUICK_RACE_PROGRESS_FAIL ", message)


func _finish() -> void:
	print("QUICK_RACE_PROGRESS_RESULT ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)
