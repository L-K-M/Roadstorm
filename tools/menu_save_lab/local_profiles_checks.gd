extends SceneTree
## Real-filesystem local profile selection fixture, including a real RaceWorld binding.

const Store = preload("res://src/save/profile_store.gd")
const Schema = preload("res://src/save/profile_schema_v2.gd")
const Session = preload("res://src/save/profile_session.gd")
const MenuScene = preload("res://scenes/main_menu.tscn")
const RaceScene = preload("res://scenes/race.tscn")
const Flow = preload("res://src/presentation/flow_scene.gd")

var checks := 0
var failures: Array[String] = []
var scratch := ""

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		print("[local-profiles] FAIL: ", message)

func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func _path(slot: int) -> String:
	if slot == 1:
		return ProjectSettings.globalize_path("user://roadstorm-profile.json")
	return ProjectSettings.globalize_path("user://roadstorm-profile-slot-%d.json" % slot)

func _snapshot() -> PackedByteArray:
	var result := {}
	for name in DirAccess.get_files_at(ProjectSettings.globalize_path("user://")):
		var path := ProjectSettings.globalize_path("user://").path_join(name)
		result[name] = FileAccess.get_file_as_bytes(path)
	for directory in DirAccess.get_directories_at(ProjectSettings.globalize_path("user://")):
		result[directory + "/"] = PackedByteArray()
	return var_to_bytes(result)

func _spawn() -> Control:
	var menu := MenuScene.instantiate()
	root.add_child(menu)
	return menu

func _run() -> void:
	if "--intentional-failure" in OS.get_cmdline_user_args():
		_check(false, "deliberate failure control: this check must fail")
		print("LOCAL_PROFILES_SUMMARY ", JSON.stringify({"pass": false, "checks": checks, "failed": failures.size(), "failures": failures}))
		quit(1)
		return
	scratch = ProjectSettings.globalize_path("res://../local-profiles-private-data")
	DirAccess.make_dir_recursive_absolute(scratch)
	Flow.selected_profile_slot = 1
	for slot in [1, 2, 3, 4]:
		for suffix in ["", ".bak", ".tmp", ".lock"]:
			DirAccess.remove_absolute(_path(slot) + suffix)
	var legacy := {"schema_version": 1, "profile_id": "player_one", "display_name": "Legacy One", "generation": 4, "settings": {"music_volume": 0.123, "effects_volume": 0.456, "units": "imperial"}, "progress": {"races_completed": 2, "wins": 1, "best_lap_ms": 1234}}
	var legacy_text := JSON.stringify(legacy) + "\n"
	_write(_path(1), legacy_text)
	var menu := _spawn()
	_check(menu._profile_slot.selected == 1 and menu._profile_slot.has_focus(), "slot one selected and focused on return")
	_check(menu._profile["display_name"] == "Legacy One" and menu._profile["progress"]["races_completed"] == 2, "slot one legacy migration retained")
	_check(FileAccess.get_file_as_string(_path(1)) == legacy_text, "legacy primary bytes untouched by load")
	_check(menu._primary_path == "user://roadstorm-profile.json" and menu._backup_path == "user://roadstorm-profile.json.bak", "slot one exact legacy paths")
	menu._select_profile_slot(2)
	_check(menu._primary_path == "user://roadstorm-profile-slot-2.json", "slot two predictable path")
	_check(not menu._has_valid_profile and menu._name_edit.text == "Racer 2", "new slot defaults have independent identity")
	menu._name_edit.text = "Second Racer"
	menu._profile["credits"] = 250
	menu._on_save_pressed()
	var second := Store.parse_profile(FileAccess.get_file_as_string(_path(2)))
	_check(second.ok and second.profile["profile_id"] == "local_profile_two" and second.profile["credits"] == 250, "slot two saved independent name and credits")
	menu._select_profile_slot(3)
	menu._name_edit.text = "Third Racer"
	menu._profile["credits"] = 900
	menu._on_save_pressed()
	_check(Store.parse_profile(FileAccess.get_file_as_string(_path(3))).profile["credits"] == 900, "slot three independent credits")
	menu._select_profile_slot(2)
	_check(menu._name_edit.text == "Second Racer" and menu._credits.text == "250 credits", "returning to slot two restores only its values")
	menu._name_edit.text = "Unsaved edit"
	menu._on_profile_slot_selected(3)
	_check(menu._selected_slot == 2 and menu._profile_status.text.contains("discarded"), "unsaved switch requires explicit confirmation")
	menu._on_profile_slot_selected(3)
	_check(menu._selected_slot == 3 and menu._name_edit.text == "Third Racer", "confirmed switch discards only unsaved menu edits")
	menu._select_profile_slot(2)
	var stale := Session.new(_path(2), _path(2) + ".bak", "local_profile_two", "stale-test")
	_check(stale.load().ok, "stale writer loads baseline")
	# Bind the actual race scene, then use its existing publication path for a finish reward.
	menu._quick_race_laps.select(0)
	menu._on_race_graybox_pressed()
	for frame in 5:
		await process_frame
	var world := current_scene as RaceWorld
	if world == null:
		_check(false, "real race scene entered")
		_finish_failed()
		return
	_check(world._solo_profile_session != null and world._solo_profile_session.profile_id == "local_profile_two", "real race bound to selected slot two")
	var rewarded := world._solo_profile.duplicate(true)
	rewarded["credits"] += 800
	var published := world._publish_solo_profile(rewarded)
	_check(published.ok and published.profile["credits"] == 1050, "real RaceWorld finish publication uses bound slot")
	current_scene.queue_free()
	for frame in 5:
		await process_frame
	menu = _spawn()
	for frame in 3:
		await process_frame
	_check(menu._selected_slot == 2 and menu._profile_slot.selected == 2 and menu._profile_slot.has_focus(), "race return preserves slot selection and focus")
	_check(menu._credits.text == "1050 credits", "race return shows slot two reward")
	# Stale same-slot writer must not overwrite the newer race reward.
	var candidate: Dictionary = menu._profile.duplicate(true)
	candidate["credits"] = 9999
	menu._session.save(candidate)
	var before := FileAccess.get_file_as_bytes(_path(2))
	var refused := stale.save(candidate)
	_check(not refused.ok and refused.code == Session.STALE_WRITER and refused.read_only, "stale same-slot writer refused read-only")
	_check(FileAccess.get_file_as_bytes(_path(2)) == before, "stale refusal preserves newer slot bytes")
	# A profile copied from another slot must never be accepted in this session.
	var foreign: Dictionary = menu._profile.duplicate(true)
	foreign["profile_id"] = "local_profile_three"
	var identity_refusal: ProfileSession.Result = menu._session.save(foreign)
	_check(not identity_refusal.ok, "foreign profile identity refused by selected slot session")
	var fresh := Session.new(_path(2), _path(2) + ".bak", "local_profile_two", "fresh-test")
	_check(fresh.load().ok, "fresh same-slot writer loads")
	var advanced: Dictionary = menu._profile.duplicate(true)
	advanced["generation"] = int(advanced["generation"]) + 1
	advanced["credits"] = 1100
	_check(fresh.save(advanced).ok, "fresh same-slot writer advances generation")
	menu._name_edit.text = "Stale menu edit"
	menu._on_save_pressed()
	_check(menu._profile_write_refused and menu._save_button.disabled, "stale menu save becomes explicitly read-only")
	_check(Store.parse_profile(FileAccess.get_file_as_string(_path(2))).profile["credits"] == 1100, "stale menu refusal preserves fresh same-slot bytes")
	var refused_bytes := FileAccess.get_file_as_bytes(_path(2))
	var scene_before := current_scene
	menu._on_race_graybox_pressed()
	await process_frame
	_check(current_scene == scene_before, "write-refused Quick Race does not change scenes")
	_check(menu._profile_status.text.contains("Quick Race refused") and menu._profile_status.text.contains("Resolve or reload"), "write-refused Quick Race gives an actionable profile refusal")
	_check(FileAccess.get_file_as_bytes(_path(2)) == refused_bytes, "write-refused Quick Race preserves saved bytes")
	if current_scene != scene_before and current_scene != null:
		current_scene.queue_free()
		await process_frame
		await process_frame
	menu._load_profile()
	_check(not menu._profile_write_refused and menu._credits.text == "1100 credits", "explicit reload clears stale refusal")
	var corrupt_path := _path(4)
	var corrupt := FileAccess.open(corrupt_path, FileAccess.WRITE)
	corrupt.store_string("bad profile for slot four")
	corrupt.close()
	menu._select_profile_slot(4)
	_check(menu._profile_load_refused, "corrupt requested slot is refused")
	_check(menu._profile["profile_id"] == "local_profile_four" and menu._credits.text == "0 credits", "corrupt slot cannot retain another profile's data")
	_check(Flow.profile_snapshot["profile_id"] == "local_profile_four" and not Flow.has_valid_profile, "publication cannot expose another slot's profile")
	var corrupt_bytes := FileAccess.get_file_as_bytes(corrupt_path)
	var corrupt_scene_before := current_scene
	menu._on_race_graybox_pressed()
	await process_frame
	_check(current_scene == corrupt_scene_before, "load-refused Quick Race does not change scenes")
	_check(menu._profile_status.text.contains("Quick Race refused") and menu._profile_status.text.contains("restore"), "load-refused Quick Race gives a recovery instruction")
	_check(FileAccess.get_file_as_bytes(corrupt_path) == corrupt_bytes, "load-refused Quick Race preserves corrupt bytes")
	if current_scene != corrupt_scene_before and current_scene != null:
		current_scene.queue_free()
		await process_frame
		await process_frame
	menu._select_profile_slot(2)
	var saved_snapshot := _snapshot()
	menu._select_profile_slot(0)
	_check(menu._guest and menu._save_button.disabled and not menu._name_edit.editable, "Guest clearly read-only")
	_check(menu._career_button.disabled, "Guest career disabled")
	_check(Schema.validate(Flow.profile_snapshot).ok, "Guest publishes a sealed memory-only snapshot for the local lobby")
	menu._on_save_pressed()
	menu._quick_race_laps.select(0)
	menu._on_race_graybox_pressed()
	for frame in 8:
		await process_frame
	var guest_race := current_scene as RaceWorld
	if guest_race == null:
		_check(false, "Guest enters the real Quick Race scene")
		_finish_failed()
		return
	_check(guest_race._initialized and guest_race._active_event.mode == "quick_race" and guest_race._solo_profile_session == null, "Guest can run stock Quick Race without a writable binding")
	_check(_snapshot() == saved_snapshot, "Guest Quick Race leaves top-level saved files untouched")
	_check(guest_race.return_to_menu(), "Guest Quick Race can return to the ordinary menu")
	for frame in 8:
		await process_frame
	menu = current_scene as MainMenuPlaceholder
	if menu == null:
		_check(false, "Guest returns to the ordinary menu after Quick Race")
		_finish_failed()
		return
	_check(menu._guest and menu._profile_slot.selected == 0, "Guest selection survives Quick Race return")
	menu._on_time_attack_pressed()
	for frame in 8:
		await process_frame
	world = current_scene as RaceWorld
	if world == null:
		_check(false, "Guest enters the real Time Attack scene")
		_finish_failed()
		return
	_check(world._initialized and world._time_attack != null and world._solo_profile_session == null, "Guest can run Time Attack without a writable binding")
	_check(world._save_time_attack_record({"state": "completed"}).contains("Personal best not saved"), "Guest record and ghost publisher refuses persistence")
	_check(world.return_to_menu(), "Guest time trial can return to the ordinary menu")
	for frame in 8:
		await process_frame
	menu = current_scene as MainMenuPlaceholder
	if menu == null:
		_check(false, "Guest returns to the ordinary menu")
		_finish_failed()
		return
	_check(menu._guest and menu._profile_slot.selected == 0 and menu._profile_slot.has_focus(), "Guest selection and focus survive menu return")
	menu._on_practice_pressed()
	for frame in 8:
		await process_frame
	var guest_practice := current_scene as RaceWorld
	if guest_practice == null:
		_check(false, "Guest enters the real Practice scene")
		_finish_failed()
		return
	_check(guest_practice._initialized and guest_practice._active_event.mode == "practice" and guest_practice._solo_profile_session == null, "Guest can run Practice without a writable binding")
	_check(_snapshot() == saved_snapshot, "Guest Practice leaves top-level saved files untouched")
	_check(guest_practice.return_to_menu(), "Guest Practice can return to the ordinary menu")
	for frame in 8:
		await process_frame
	menu = current_scene as MainMenuPlaceholder
	if menu == null:
		_check(false, "Guest returns to the ordinary menu after Practice")
		_finish_failed()
		return
	_check(menu._guest and menu._profile_slot.selected == 0, "Guest selection survives Practice return")
	menu._on_local_lobby_pressed()
	for frame in 8:
		await process_frame
	var lobby := current_scene as LocalLobbyScreen
	if lobby == null:
		_check(false, "Guest enters the ordinary local lobby")
		_finish_failed()
		return
	_check(lobby.model != null and str(lobby.profile.get("profile_id", "")) == "guest", "Guest local lobby uses its own valid temporary profile")
	_check(_snapshot() == saved_snapshot, "Guest mode transitions leave every saved byte untouched")
	change_scene_to_file("res://scenes/main_menu.tscn")
	for frame in 8:
		await process_frame
	menu = current_scene as MainMenuPlaceholder
	if menu == null:
		_finish_failed()
		return
	menu._select_profile_slot(1)
	_check(menu._name_edit.text == "Legacy One" and FileAccess.get_file_as_string(_path(1)) == legacy_text, "Guest exit preserves legacy slot exactly")
	_check(not menu._has_unsaved_changes(), "off-step legacy volumes load cleanly")
	var displayed_music: float = menu._music_slider.value
	menu._music_slider.value += menu._music_slider.step
	_check(menu._has_unsaved_changes(), "one volume step is an edit")
	menu._music_slider.value = displayed_music
	_check(not menu._has_unsaved_changes(), "returning to the displayed volume clears the edit")
	menu._on_profile_slot_selected(2)
	_check(menu._selected_slot == 2, "untouched legacy sliders allow switching on first selection")
	menu._select_profile_slot(1)
	menu._name_edit.text = "New name"
	menu._on_save_pressed()
	var settings: Dictionary = Store.parse_profile(FileAccess.get_file_as_string(_path(1))).profile["settings"]
	_check(settings == legacy["settings"], "unrelated save preserves both exact legacy volumes")
	menu._effects_slider.value = 0.5
	menu._on_save_pressed()
	settings = Store.parse_profile(FileAccess.get_file_as_string(_path(1))).profile["settings"]
	_check(settings["effects_volume"] == 0.5 and settings["music_volume"] == 0.123, "volume save changes only the edited slider")
	var passed := failures.is_empty()
	print("LOCAL_PROFILES_SUMMARY ", JSON.stringify({"pass": passed, "checks": checks, "failed": failures.size(), "failures": failures}))
	quit(0 if passed else 1)

func _finish_failed() -> void:
	print("LOCAL_PROFILES_SUMMARY ", JSON.stringify({"pass": false, "checks": checks, "failed": failures.size(), "failures": failures}))
	quit(1)
