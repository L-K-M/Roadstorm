extends SceneTree
const MENU := "res://scenes/main_menu.tscn"
const RACE := "res://scenes/race.tscn"
var failures: Array[String] = []
func _initialize() -> void:
	_run.call_deferred()
func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
func _run() -> void:
	change_scene_to_file(MENU)
	for _i in range(30):
		if current_scene != null and current_scene.scene_file_path == MENU:
			break
		await process_frame
	var menu := current_scene as MainMenuPlaceholder
	if menu == null:
		printerr("GUEST_RESULT_SETUP_FAIL menu")
		quit(2)
		return
	menu._select_profile_slot(0)
	var before := _storage()
	menu._quick_race_laps.select(0)
	menu._on_race_graybox_pressed()
	for _i in range(30):
		if current_scene != null and current_scene.scene_file_path == RACE:
			break
		await process_frame
	var race := current_scene as RaceWorld
	if race == null or not race._initialized:
		printerr("GUEST_RESULT_SETUP_FAIL race")
		quit(2)
		return
	race.set_physics_process(false)
	var state := race.simulation.state
	if state.phase == RaceState.Phase.GRID:
		_check(state.begin_countdown()["ok"], "countdown begins")
	_check(state.phase in [RaceState.Phase.COUNTDOWN, RaceState.Phase.RUNNING], "race reaches countdown or running")
	while state.phase == RaceState.Phase.COUNTDOWN:
		_check(state.advance_tick()["ok"], "countdown advances")
	var inputs := {}
	var ordered: Array[int] = []
	for gate_index in range(1, state.gates.size()):
		ordered.append(gate_index)
	for participant in state.participants:
		inputs[participant.participant_id] = {"progress_m": 0.0, "gate_indices": ordered}
	_check(state.advance_tick(inputs)["ok"] and state.is_finished, "synthetic ordered gates finish the race")
	race._submit_results()
	var result: Dictionary = race.flow.accepted_result()
	_check(result.get("outcome") == GameFlow.Outcome.COMPLETED, "Guest completion is classified")
	_check(result.get("reward_eligible") == false, "Guest completion has no reward eligibility")
	_check(result.get("profile_persistence_name", "") == "memory_only", "Guest persistence is explicit")
	_check(race._results.text.contains("Guest result: no credits, records or ghosts saved."), "Guest result explains memory-only behavior")
	_check(not race._results.text.contains("could not be saved"), "Guest result does not report a failed credit save")
	_check(_storage() == before, "Guest result does not change profile or ghost files")
	_check(race.rematch(), "Guest can start a rematch")
	_check(race._solo_event_id.is_empty() and race.flow.snapshot().get("profile_persistence_name", "") == "memory_only", "rematch retains Guest ownership without a save event")
	_check(_storage() == before, "Guest rematch does not change profile or ghost files")
	print("GUEST_RESULT_PROBE ", JSON.stringify({"pass": failures.is_empty(), "failures": failures, "evidence": "synthetic_ordered_gates"}))
	race.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
func _storage() -> Dictionary:
	var result := {}
	for slot in range(1, 5):
		var stem := "user://roadstorm-profile.json" if slot == 1 else "user://roadstorm-profile-slot-%d.json" % slot
		for suffix in ["", ".bak", ".tmp"]:
			var path := ProjectSettings.globalize_path(stem + suffix)
			if FileAccess.file_exists(path):
				result[path] = FileAccess.get_sha256(path)
	var ghost_root := ProjectSettings.globalize_path("user://ghosts")
	if DirAccess.dir_exists_absolute(ghost_root):
		for name in DirAccess.get_files_at(ghost_root):
			var path := ghost_root.path_join(name)
			result[path] = FileAccess.get_sha256(path)
	return result
