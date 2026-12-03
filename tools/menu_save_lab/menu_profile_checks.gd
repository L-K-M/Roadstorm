extends SceneTree
## Headless integration proof for main-menu profile settings and persistence.

const Store = preload("res://src/save/profile_store.gd")
const Recovery = preload("res://src/save/snapshot_recovery.gd")
const Schema = preload("res://src/save/profile_schema_v2.gd")
const MENU := preload("res://scenes/main_menu.tscn")
const PROFILE_PATH := "user://roadstorm-profile.json"
const BACKUP_PATH := "user://roadstorm-profile.json.bak"

var checks := 0
var failures: Array[String] = []
var primary := ""
var backup_file := ""


class InjectedFileSystem extends Recovery.FileSystem:
	var injection := ""
	var inner := Store.FileSystem.new()

	func read_file(path: String) -> Dictionary:
		return inner.read_file(path)

	func write_bundle(primary_path: String, backup_path: String, new_text: String, old_text: String, _ignored := "") -> Error:
		return inner.write_bundle(primary_path, backup_path, new_text, old_text, injection)


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		print("[menu-save-lab] FAIL: ", message)


func _run() -> void:
	if "--intentional-failure" in OS.get_cmdline_user_args():
		_check(false, "deliberate failure control: this check must fail")
		print("MENU_PROFILE_SUMMARY ", JSON.stringify({"pass": false, "checks": checks, "checks_failed": 1, "failures": failures}))
		quit(1)
		return
	primary = ProjectSettings.globalize_path(PROFILE_PATH)
	backup_file = primary + ".bak"
	for path in [primary, backup_file, primary + ".tmp", backup_file + ".tmp"]:
		DirAccess.remove_absolute(path)
	root.content_scale_size = Vector2i(960, 540)
	var menu := _spawn()
	_check(menu._name_edit.text == "Racer One", "default display name")
	_check(is_equal_approx(menu._music_slider.value, 0.75), "default music volume")
	_check(is_equal_approx(menu._effects_slider.value, 0.5), "default effects volume")
	_check(menu._units_option.selected == 0, "default units")
	_check(menu._profile_status.text.contains("No saved profile"), "missing profile is friendly")
	_check(not menu.theme.default_font.allow_system_fallback, "system font fallback disabled")
	_check(menu.get_node("Center/Panel/PracticeButton") is Button and menu.get_node("Center/Panel/QuitButton") is Button, "existing actions retained")
	_check_layout(menu)
	menu._name_edit.text = "Racer Two"
	menu._music_slider.value = 0.25
	menu._effects_slider.value = 0.9
	menu._units_option.select(1)
	menu._on_save_pressed()
	_check(menu._profile_status.text.contains("Profile saved"), "valid save reports success")
	var first := Store.parse_profile(FileAccess.get_file_as_string(primary))
	_check(first.ok and first.profile["generation"] == 1 and first.profile["schema_version"] == 2, "first save is generation 1 schema v2")
	_check(first.ok and first.profile["credits"] == 0 and first.profile["unlocked_car_ids"] == Schema.STARTER_CAR_IDS, "new profile invents no progression")
	if not first.ok:
		_finish_failed(menu)
		return
	_check(first.profile["display_name"] == "Racer Two", "display name persisted")
	_check(first.profile["settings"] == {"music_volume": 0.25, "effects_volume": 0.9, "units": "imperial"}, "settings persisted")
	_destroy(menu)
	menu = _spawn()
	_check(menu._name_edit.text == "Racer Two", "name survives scene reinstantiation")
	_check(is_equal_approx(menu._music_slider.value, 0.25), "music survives scene reinstantiation")
	_check(is_equal_approx(menu._effects_slider.value, 0.9), "effects survives scene reinstantiation")
	_check(menu._units_option.selected == 1, "units survive scene reinstantiation")
	menu._name_edit.text = " padded "
	menu._on_save_pressed()
	_check(menu._profile_status.text.begins_with("Settings not saved"), "invalid name refuses save")
	_check(FileAccess.get_file_as_string(primary).contains('"generation":1'), "invalid refusal preserves primary")
	_check(menu._name_edit.text == " padded ", "invalid controls retained for correction")
	menu._name_edit.text = "Racer Three"
	var fs := InjectedFileSystem.new()
	fs.injection = "primary_flush"
	menu._filesystem = fs
	menu._on_save_pressed()
	_check(menu._profile_status.text.begins_with("Profile not saved"), "write failure never claims success")
	_check(menu._profile.get("generation") == 1, "failed save does not advance in-memory generation")
	_check(FileAccess.get_file_as_string(primary).contains('"generation":1'), "failed save preserves previous primary")
	menu._filesystem = null
	menu._on_save_pressed()
	_check(menu._profile_status.text.contains("Profile saved. Generation 2"), "retry increments only last valid generation")
	_destroy(menu)
	menu = _spawn()
	_check(menu._profile["generation"] == 2 and menu._name_edit.text == "Racer Three", "saved generation reloads")
	menu._name_edit.text = "Unsaved"
	var corrupt_file := FileAccess.open(primary, FileAccess.WRITE)
	corrupt_file.store_string("{broken")
	corrupt_file.close()
	menu._on_save_pressed()
	_check(menu._profile_status.text.contains("read-only (stale_writer)"), "newly corrupt primary with older backup refuses generation regression")
	_check(menu._profile.get("generation") == 2 and menu._profile["display_name"] == "Racer Three", "stale refusal retains last usable in-memory baseline")
	_check(menu._name_edit.text == "Unsaved", "stale refusal preserves editable control values")
	_check(menu._reload_button.visible and menu._save_button.disabled, "stale refusal offers explicit reload and disables writes")
	var retained_corrupt := false
	for name in DirAccess.get_files_at(primary.get_base_dir()):
		if name.begins_with("roadstorm-profile.json.recovery-"):
			retained_corrupt = retained_corrupt or FileAccess.get_file_as_string(primary.get_base_dir().path_join(name)) == "{broken"
	_check(retained_corrupt, "newly corrupt primary bytes retained before recovery publication")
	_destroy(menu)
	menu = _spawn()
	_check(menu._name_edit.text == "Racer Two", "promoted backup survives menu reinstantiation")
	_check(menu._profile["generation"] == 1, "recovered backup generation is the save baseline")
	_check(menu._profile_status.text.contains("Loaded profile generation 1"), "promotion result is disclosed on next startup")
	menu._on_save_pressed()
	_check(menu._profile_status.text.contains("Profile saved. Generation 2"), "explicit save repairs corrupt primary")
	var corrupt_again := FileAccess.open(primary, FileAccess.WRITE)
	corrupt_again.store_string("{broken")
	corrupt_again.close()
	DirAccess.remove_absolute(backup_file)
	menu = _spawn()
	_check(menu._name_edit.text == "Racer One", "corrupt primary without backup keeps defaults")
	_check(menu._profile_status.text.begins_with("Profile refused"), "corrupt primary explicit refusal")
	menu._on_save_pressed()
	_check(menu._profile_status.text.begins_with("Profile not saved"), "corrupt primary cannot be silently overwritten")
	_check(FileAccess.get_file_as_string(primary) == "{broken", "corrupt primary preserved for diagnosis")
	_check(menu._save_button.text.begins_with("Create new profile"), "UI offers explicit quarantine/new-profile choice")
	menu._on_save_pressed()
	_check(menu._profile_status.text.contains("Old bytes quarantined"), "second explicit choice creates new profile")
	_check(menu._profile_status.text.contains("New profile saved"), "quarantine result disclosed")
	_check(menu._profile["credits"] == 0 and menu._profile["unlocked_car_ids"] == Schema.STARTER_CAR_IDS, "fresh profile contains no invented purchases")
	var quarantined := false
	for name in DirAccess.get_files_at(primary.get_base_dir()):
		if name.begins_with("roadstorm-profile.json.corrupt-"):
			quarantined = quarantined or FileAccess.get_file_as_string(primary.get_base_dir().path_join(name)) == "{broken"
	_check(quarantined, "exact corrupt bytes retained in quarantine")
	var before_retry := FileAccess.get_file_as_string(primary)
	menu._on_save_pressed()
	_check(FileAccess.get_file_as_string(primary).contains('"generation":2'), "post-quarantine save is an ordinary idempotent generation advance")
	_check(before_retry.contains('"generation":1'), "prior new profile existed before retry")
	_destroy(menu)
	DirAccess.remove_absolute(primary)
	DirAccess.remove_absolute(backup_file)
	var passed := failures.is_empty()
	print("MENU_PROFILE_SUMMARY ", JSON.stringify({"pass": passed, "checks": checks, "checks_failed": failures.size(), "failures": failures}))
	quit(0 if passed else 1)


func _finish_failed(menu: Control) -> void:
	_destroy(menu)
	print("MENU_PROFILE_SUMMARY ", JSON.stringify({"pass": false, "checks": checks, "checks_failed": failures.size(), "failures": failures}))
	quit(1)


func _spawn() -> Control:
	var menu := MENU.instantiate()
	root.add_child(menu)
	return menu


func _destroy(menu: Control) -> void:
	root.remove_child(menu)
	menu.queue_free()
	await process_frame
	await process_frame


func _check_layout(menu: Control) -> void:
	# 960x540 at 150% scale uses the same 640x360 logical viewport as this
	# headless 960x540 window. All controls must fit inside its usable bounds.
	menu.size = Vector2(960, 540)
	await process_frame
	await process_frame
	var panel: Control = menu.get_node("Center/Panel")
	_check(panel.size.x <= 640.0 and panel.size.y <= 360.0, "panel fits 640x360 logical viewport")
	for child in panel.get_children():
		if child is Control and not child is Container:
			var rect: Rect2 = child.get_global_rect()
			_check(rect.position.x >= -0.5 and rect.position.y >= -0.5 and rect.end.x <= 960.5 and rect.end.y <= 540.5, child.name.to_lower() + " stays inside 960x540")
