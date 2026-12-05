extends SceneTree
const MENU := "res://scenes/main_menu.tscn"
const RACE := "res://scenes/race.tscn"
func _initialize() -> void:
	_run.call_deferred()
func _await_scene(scene_path: String) -> Node:
	for _i in range(180):
		if current_scene != null and current_scene.scene_file_path == scene_path:
			return current_scene
		await process_frame
	return null
func _run() -> void:
	var menu := (load(MENU) as PackedScene).instantiate() as MainMenuPlaceholder
	var folder := "user://career-token-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	menu._primary_path = folder.path_join("profile.json")
	menu._backup_path = folder.path_join("profile.json.bak")
	root.add_child(menu)
	current_scene = menu
	await process_frame
	menu._save_button.pressed.emit()
	menu._career_button.pressed.emit()
	var world := (await _await_scene(RACE)) as RaceWorld
	if world == null or not world._initialized:
		printerr("WRONG_TOKEN_SETUP_FAIL career scene")
		quit(2)
		return
	world.set_physics_process(false)
	var original_token := str(world.career_context["pending_token"])
	var components := original_token.split(":")
	if components.size() != 3:
		printerr("WRONG_TOKEN_SETUP_FAIL bad fixture token")
		quit(2)
		return
	world.flow = GameFlow.new(GameFlow.Mode.CAREER)
	world.flow.apply_event(GameFlow.Event.JOIN)
	world.flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "player_one", "car_id": "car.balanced_starter"})
	world.flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
	world.attempt_id = 0
	world.career_context["pending_token"] = "cup.foreign:%s:%s" % [components[1], components[2]]
	var before := world.flow.snapshot()
	var previous := world.simulation
	var old_event := world._solo_event_id
	world._begin_attempt()
	var refused: bool = world.last_step_error.contains("career pending token is stale")
	var unchanged: bool = world.flow.snapshot() == before and world.attempt_id == 0 and world.simulation == previous and world._solo_event_id == old_event
	world.career_context["pending_token"] = "%s:event-999999999999:%s" % [components[0], components[2]]
	world._begin_attempt()
	var wrong_event: bool = world.last_step_error.contains("career pending token is stale") and world.flow.snapshot() == before and world.simulation == previous and world.attempt_id == 0
	world.career_context["pending_token"] = "%s:%s:%d" % [components[0], components[1], int(components[2]) + 1]
	world._begin_attempt()
	var wrong_round: bool = world.last_step_error.contains("career pending token is stale") and world.flow.snapshot() == before and world.simulation == previous and world.attempt_id == 0
	world.career_context["pending_token"] = original_token
	var saved_profile := world._solo_profile.duplicate(true)
	world._solo_profile["cups"].erase(components[0])
	world._begin_attempt()
	var missing_cup: bool = world.last_step_error.contains("career pending token is stale") and world.flow.snapshot() == before and world.simulation == previous and world.attempt_id == 0
	world._solo_profile = saved_profile
	world._solo_profile["cups"][components[0]]["pending_token"] = "cup.foreign:%s:%s" % [components[1], components[2]]
	world._begin_attempt()
	var saved_mismatch: bool = world.last_step_error.contains("career pending token is stale") and world.flow.snapshot() == before and world.simulation == previous and world.attempt_id == 0
	world._solo_profile["cups"][components[0]]["pending_token"] = original_token
	world._begin_attempt()
	var matching: bool = world.last_step_error.is_empty() and world.attempt_id == 1 and world.flow.snapshot()["state"] == GameFlow.State.RACING and world.simulation != previous and world._solo_event_id == components[1]
	var submission := world.flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": 1, "outcome": GameFlow.Outcome.DNF, "elapsed_ms": 1000, "finish_position": 1, "dnf_reason": "test", "mode": GameFlow.Mode.CAREER})
	var result_snapshot := world.flow.snapshot()
	var prior_rematch_simulation := world.simulation
	world.career_context["pending_token"] = "cup.foreign:%s:%s" % [components[1], components[2]]
	world._begin_attempt()
	var stale_rematch: bool = submission.ok and world.last_step_error.contains("career pending token is stale") and world.flow.snapshot() == result_snapshot and world.attempt_id == 1 and world.simulation == prior_rematch_simulation
	world.career_context["pending_token"] = original_token
	world._begin_attempt()
	var valid_rematch: bool = world.last_step_error.is_empty() and world.attempt_id == 2 and world.flow.snapshot()["state"] == GameFlow.State.RACING and world.simulation != prior_rematch_simulation
	var ok := refused and unchanged and wrong_event and wrong_round and missing_cup and saved_mismatch and matching and stale_rematch and valid_rematch
	print("WRONG_CAREER_TOKEN ", JSON.stringify({"pass": ok, "refused": refused, "unchanged": unchanged, "wrong_event": wrong_event, "wrong_round": wrong_round, "missing_cup": missing_cup, "saved_mismatch": saved_mismatch, "matching_started": matching, "stale_rematch": stale_rematch, "valid_rematch": valid_rematch}))
	world.free()
	await create_timer(0.5).timeout
	await process_frame
	quit(0 if ok else 1)
