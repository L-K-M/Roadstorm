extends SceneTree
const MENU := preload("res://scenes/main_menu.tscn")
var failures: Array[String] = []
var serial := 0
var folder := ""
func _initialize() -> void:
	folder = "user://record-guard-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_run.call_deferred()
func _menu() -> MainMenuPlaceholder:
	serial += 1
	FlowScene.selected_profile_slot = 1
	var menu := MENU.instantiate() as MainMenuPlaceholder
	var path := folder.path_join("profile-%d.json" % serial)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	menu._primary_path = path
	menu._backup_path = path + ".bak"
	root.add_child(menu)
	current_scene = menu
	return menu
func _clear() -> void:
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
func _run() -> void:
	for mode in ["time_attack", "arcade_rush"]:
		for refusal in ["load", "write"]:
			var menu := _menu()
			await process_frame
			menu._guest = false
			menu._profile_load_refused = refusal == "load"
			menu._profile_write_refused = refusal == "write"
			var primary := menu._primary_path
			var before_exists := FileAccess.file_exists(primary)
			if mode == "time_attack":
				menu._on_time_attack_pressed()
			else:
				menu._on_arcade_rush_pressed()
			for _frame in 3:
				await process_frame
			var prefix := "Time Attack refused:" if mode == "time_attack" else "Arcade Rush refused:"
			var detail := "restore or recover" if refusal == "load" else "read-only"
			if current_scene != menu:
				failures.append(mode + "/" + refusal + ": changed scene")
			elif not menu._profile_status.visible or not menu._profile_status.text.begins_with(prefix) or not menu._profile_status.text.contains(detail):
				failures.append(mode + "/" + refusal + ": wrong refusal message")
			if FileAccess.file_exists(primary) != before_exists:
				failures.append(mode + "/" + refusal + ": changed primary existence")
			await _clear()
	for mode in ["time_attack", "arcade_rush"]:
		for owner in ["guest", "saved"]:
			var menu := _menu()
			await process_frame
			if owner == "guest":
				menu._select_profile_slot(0)
			else:
				menu._on_save_pressed()
				if not menu._has_valid_profile or menu._profile_write_refused or menu._profile_load_refused or not FileAccess.file_exists(menu._primary_path):
					failures.append(mode + "/saved: profile setup failed")
			var expected_session := menu._session
			if mode == "time_attack":
				menu._on_time_attack_pressed()
			else:
				menu._on_arcade_rush_pressed()
			for _frame in 3:
				await process_frame
			var world := current_scene as RaceWorld
			if world == null or not world._initialized or world._active_event.mode != mode:
				failures.append(mode + "/" + owner + ": did not start")
			elif owner == "guest" and (world._solo_profile_session != null or world._solo_profile_persistence != GameFlow.ProfilePersistence.MEMORY_ONLY):
				failures.append(mode + "/guest: wrong ownership")
			elif owner == "saved" and (world._solo_profile_session != expected_session or world._solo_profile_persistence != GameFlow.ProfilePersistence.SAVED or world._solo_profile.get("profile_id") != "player_one" or world._solo_event_id.is_empty()):
				failures.append(mode + "/saved: wrong ownership")
			await _clear()
	await create_timer(0.5).timeout
	await process_frame
	print("RECORD_GUARD_PROBE ", JSON.stringify({"pass": failures.is_empty(), "failures": failures, "cases": 8, "user_data": folder}))
	quit(0 if failures.is_empty() else 1)
