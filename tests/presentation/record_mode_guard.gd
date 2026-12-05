extends SceneTree
## ci-timeout: 120
const MENU := preload("res://scenes/main_menu.tscn")
var failures: Array[String] = []
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	FlowScene.selected_profile_slot = 1
	var menu := MENU.instantiate() as MainMenuPlaceholder
	var folder := "user://record-guard-ci-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	menu._primary_path = folder.path_join("profile.json")
	menu._backup_path = folder.path_join("profile.json.bak")
	root.add_child(menu)
	current_scene = menu
	await process_frame
	for mode in ["time_attack", "arcade_rush"]:
		for refusal in ["load", "write"]:
			menu._guest = false
			menu._profile_load_refused = refusal == "load"
			menu._profile_write_refused = refusal == "write"
			if mode == "time_attack":
				menu._on_time_attack_pressed()
			else:
				menu._on_arcade_rush_pressed()
			var prefix := "Time Attack refused:" if mode == "time_attack" else "Arcade Rush refused:"
			var detail := "restore or recover" if refusal == "load" else "read-only"
			if current_scene != menu or not menu._profile_status.text.begins_with(prefix) or not menu._profile_status.text.contains(detail):
				failures.append(mode + "/" + refusal)
	current_scene = null
	menu.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
	print("RECORD_MODE_GUARD_TEST ", JSON.stringify({"pass": failures.is_empty(), "failures": failures}))
	quit(0 if failures.is_empty() else 1)
