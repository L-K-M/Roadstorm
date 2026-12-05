extends SceneTree
## J40 live-session acceptance checks. Real files, real leases, no mocked I/O.

const Store = preload("res://src/save/profile_store.gd")
const Recovery = preload("res://src/save/snapshot_recovery.gd")
const Lock = preload("res://src/save/profile_lock.gd")
const Session = preload("res://src/save/profile_session.gd")
const MENU := preload("res://scenes/main_menu.tscn")
const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")
const ID := "player_one"
const CHILD_WAIT_MS := 10_000
const HOLDER_TIMEOUT_MS := 30_000
const POLL_MS := 5

var scratch := ""
var checks := 0
var failures: Array[String] = []
var serial := 0
var child_pids: Array[int] = []

class InjectedFileSystem extends Recovery.FileSystem:
	var injection := ""
	func write_bundle(primary: String, backup: String, new_text: String, old_text: String, _ignored := "") -> Error:
		return super.write_bundle(primary, backup, new_text, old_text, injection)

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		print("[j40-runtime] FAIL: ", message)

func _folder(name: String) -> String:
	serial += 1
	var path := scratch.path_join("%02d-%s" % [serial, name])
	DirAccess.make_dir_recursive_absolute(path)
	return path

func _profile(generation: int, credits := 0) -> Dictionary:
	var value := ProfileSchemaV2.default_profile(ID, "Racer %d" % generation, generation)
	value["credits"] = credits
	return Store.serialize_profile(value).profile

func _text(profile: Dictionary) -> String:
	return Store.serialize_profile(profile).message

func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.flush()
	file.close()

func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path)

func _bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)

func _session(folder: String, name := "a", fs: Variant = null) -> Session:
	return Session.new(folder.path_join(name + ".json"), folder.path_join(name + ".json.bak"), ID, "test-" + name, fs)

func _run() -> void:
	if "--intentional-failure" in OS.get_cmdline_user_args():
		_check(false, "deliberate failure control: this check must fail")
		print("J40_RUNTIME_SUMMARY ", JSON.stringify({"pass": false, "checks": checks, "failed": failures.size(), "failures": failures}))
		quit(1)
		return
	if "--hold-lock" in OS.get_cmdline_user_args():
		await _hold_child()
		return
	if "--contend" in OS.get_cmdline_user_args():
		await _contend_child()
		return
	scratch = ProjectSettings.globalize_path("res://../j40-private-data")
	_remove_tree(scratch)
	DirAccess.make_dir_recursive_absolute(scratch)
	_fresh_and_v1()
	_newer_temp_and_bytes()
	_interleaved_and_same_generation()
	await _contested_and_processes()
	_conflict_with_older_save_refusal()
	await _conflict_and_menu_selection()
	await _interrupted_choice_in_menu()
	await _deleted_profile_reload()
	_corruption_and_failure()
	_interrupted_invalid_temp()
	await _settle_children()
	var passed := failures.is_empty()
	print("J40_RUNTIME_SUMMARY ", JSON.stringify({"pass": passed, "checks": checks, "failed": failures.size(), "failures": failures}))
	_remove_tree(scratch)
	quit(0 if passed else 1)

func _fresh_and_v1() -> void:
	var folder := _folder("fresh")
	var service := _session(folder)
	var loaded := service.load()
	_check(not loaded.ok and loaded.code == Store.NOT_FOUND, "fresh load is not_found")
	_check(not DirAccess.dir_exists_absolute(folder.path_join("a.json.lock")), "fresh failure releases lease")
	var first := service.save(_profile(1))
	_check(first.ok and first.generation == 1 and first.writable, "fresh save generation 1")
	_check(not DirAccess.dir_exists_absolute(folder.path_join("a.json.lock")), "fresh save releases lease")
	var reloaded := service.load()
	_check(reloaded.ok and reloaded.profile["display_name"] == "Racer 1", "same session reload baseline")
	_check(reloaded.profile["credits"] == 0 and reloaded.profile["unlocked_car_ids"] == ProfileSchemaV2.STARTER_CAR_IDS, "fresh defaults preserve zero progression")
	var v1 := {"schema_version": 1, "profile_id": ID, "display_name": "Legacy", "generation": 4, "settings": {"music_volume": 0.1, "effects_volume": 0.2, "units": "imperial"}, "progress": {"races_completed": 2, "wins": 1, "best_lap_ms": 1234}}
	var legacy_folder := _folder("v1")
	_write(legacy_folder.path_join("a.json"), JSON.stringify(v1) + "\n")
	var legacy := _session(legacy_folder).load()
	_check(legacy.ok and legacy.migrated and legacy.profile["schema_version"] == 2, "v1 migration exposed by session")
	_check(legacy.profile["generation"] == 4 and legacy.profile["progress"]["races_completed"] == 2, "v1 generation and progress retained")
	_check(legacy.profile["credits"] == 0 and legacy.profile["unlocked_car_ids"] == ProfileSchemaV2.STARTER_CAR_IDS, "v1 migration invents no progression")
	var migrated_service := _session(legacy_folder)
	migrated_service.load()
	var migrated_save := migrated_service.save(_profile(5))
	_check(migrated_save.ok, "migrated profile saves as v2")
	_check(JSON.parse_string(_read(legacy_folder.path_join("a.json")))["schema_version"] == 2, "v2 publication")

func _newer_temp_and_bytes() -> void:
	var folder := _folder("temp")
	var primary := folder.path_join("a.json")
	var backup := primary + ".bak"
	var old_primary := "{broken primary bytes\n"
	var old_backup := "{broken backup bytes\n"
	_write(primary, old_primary)
	_write(backup, old_backup)
	_write(primary + ".tmp", _text(_profile(3, 300)))
	var service := _session(folder)
	var loaded := service.load()
	_check(loaded.ok and loaded.promoted and loaded.generation == 3 and loaded.selected_slot == "temp", "complete newer temp wins before startup publication")
	_check(loaded.profile["credits"] == 300, "newer temp progression used")
	_check(_read(primary) == _text(loaded.profile), "canonical v2 primary published")
	var preserved_primary := false
	var preserved_backup := false
	for name in DirAccess.get_files_at(folder):
		if name.begins_with("a.json.recovery-"):
			preserved_primary = preserved_primary or _bytes(folder.path_join(name)) == old_primary.to_utf8_buffer()
		if name.begins_with("a.json.bak.recovery-"):
			preserved_backup = preserved_backup or _bytes(folder.path_join(name)) == old_backup.to_utf8_buffer()
	_check(preserved_primary and preserved_backup, "invalid primary and backup preserved byte-for-byte")
	_check(_read(primary + ".tmp") == _text(_profile(3, 300)), "selected temp retained after promotion")
	var saved := service.save(_profile(4, 400))
	_check(saved.ok and saved.generation == 4, "optimistic save follows promoted generation")
	_check(_read(backup) == _text(_profile(3, 300)), "promoted generation becomes byte-exact backup")
	_check(not DirAccess.dir_exists_absolute(primary + ".lock"), "temp promotion and save release lease")

func _interleaved_and_same_generation() -> void:
	var folder := _folder("writers")
	var primary := folder.path_join("a.json")
	_write(primary, _text(_profile(1)))
	var a := _session(folder, "a")
	var b := _session(folder, "a")
	var al := a.load()
	var bl := b.load()
	_check(al.ok and bl.ok, "two sessions load same baseline")
	_check(a.save(_profile(2)).ok, "first interleaved writer commits generation 2")
	var before := _bytes(primary)
	var stale := b.save(_profile(2))
	_check(not stale.ok and stale.code == Session.STALE_WRITER and stale.read_only, "stale generation writer refused read-only")
	_check(_bytes(primary) == before, "stale writer preserves primary")
	_check(not DirAccess.dir_exists_absolute(primary + ".lock"), "stale writer releases lease")
	var fresh := _session(folder, "a")
	var fresh_load := fresh.load()
	_check(fresh_load.ok, "reload accepts generation 2")
	# Simulate an old writer that does not honor leases, changing the same
	# generation's payload without advancing it.
	_write(primary, _text(_profile(2, 999)))
	var changed := fresh.save(_profile(3))
	_check(not changed.ok and changed.code == Session.CONFLICT and changed.read_only, "same-generation payload change refused")
	_check(_read(primary) == _text(_profile(2, 999)), "same-generation conflict preserves changed bytes")
	_check(not DirAccess.dir_exists_absolute(primary + ".lock"), "same-generation conflict releases lease")

func _contested_and_processes() -> void:
	var folder := _folder("processes")
	var primary := folder.path_join("a.json")
	_write(primary, _text(_profile(7)))
	var service := _session(folder)
	var held := Lock.acquire(primary, ID, "observed-holder")
	_check(held.code == Lock.OK, "holder acquires real lock")
	var before := _bytes(primary)
	var contested := service.load()
	_check(not contested.ok and contested.code == Session.CONTESTED and contested.read_only, "live lock is actionable read-only refusal")
	_check(_bytes(primary) == before, "contested startup writes nothing")
	_check(held.lease.is_valid(), "contested startup does not release another owner's lease")
	var release := held.lease.release()
	_check(release.ok, "holder releases lock")
	var ready := folder.path_join("ready.json")
	var go := folder.path_join("go")
	var release_file := folder.path_join("release")
	var result_path := folder.path_join("result.json")
	var pid := _spawn_child(["--hold-lock", primary, ready, release_file])
	var holder_ready := pid > 0 and await _wait_file(ready)
	_check(holder_ready, "lock-holder process observed ready")
	if not holder_ready:
		return
	var record := _read_object(ready)
	_check(record.get("code") == Lock.OK and int(record.get("pid", 0)) == pid and OS.is_process_running(pid), "holder PID observed in owner record")
	var contender := _spawn_child(["--contend", primary, go, result_path])
	_check(contender > 0, "contender process started")
	_write(go, "go")
	var contender_exited := contender > 0 and await _wait_process(contender)
	_check(contender_exited, "contender process exits")
	var result := _read_object(result_path)
	_check(result.get("code") == Session.CONTESTED and result.get("writable") == false, "two-instance process contention observed")
	_check(_bytes(primary) == before and DirAccess.dir_exists_absolute(primary + ".lock"), "process contention preserves bytes and live lease")
	_write(release_file, "release")
	var holder_exited := await _wait_process(pid)
	_check(holder_exited and not DirAccess.dir_exists_absolute(primary + ".lock"), "holder normal completion releases process lease")
	if not contender_exited or not holder_exited:
		return

	# The holder exits while keeping the lock record. The test parent is
	# responsible for observing its exact child PID exit before reclamation.
	var dead_ready := folder.path_join("dead-ready.json")
	var dead_release := folder.path_join("dead-release")
	var dead_result := folder.path_join("dead-result.json")
	pid = _spawn_child(["--hold-lock", primary, dead_ready, dead_release, "--retain-lock-on-exit"])
	holder_ready = pid > 0 and await _wait_file(dead_ready)
	_check(holder_ready, "second holder observed ready")
	if not holder_ready:
		return
	record = _read_object(dead_ready)
	var owner := _read_object(primary + ".lock/owner.json")
	var authenticated: bool = int(record.get("pid", 0)) == pid and int(owner.get("pid", 0)) == pid and owner.get("token") == record.get("token") and record.get("code") == Lock.OK
	_check(authenticated, "exact dead-candidate owner token observed")
	if not authenticated:
		return
	_write(dead_release, "exit")
	var stopped := await _wait_process(pid)
	_check(stopped and DirAccess.dir_exists_absolute(primary + ".lock"), "observed holder exited with its owner record retained")
	if not stopped:
		return
	contender = _spawn_child(["--contend", primary, go, dead_result, str(pid), str(owner["token"])])
	_check(contender > 0 and await _wait_process(contender), "verified-dead contender exits")
	result = _read_object(dead_result)
	_check(result.get("ok") == true and result.get("reclaimed") == true, "only observed dead owner reclaimed")
	_check(not DirAccess.dir_exists_absolute(primary + ".lock"), "reclaim operation releases new lease")


func _conflict_with_older_save_refusal() -> void:
	var folder := _folder("conflict-older-save")
	var primary := folder.path_join("a.json")
	var backup := primary + ".bak"
	_write(primary, _text(_profile(3, 30)))
	var service := _session(folder)
	var baseline := service.load()
	_check(baseline.ok and baseline.writable and baseline.generation == 3, "conflict regression starts from a loaded session baseline")
	var advanced := _profile(4, 40)
	var saved := service.save(advanced)
	_check(saved.ok and saved.writable and saved.generation == 4, "legitimate writable save still advances the session baseline")
	_check(_read(primary) == _text(advanced), "legitimate writable save publishes exact candidate bytes")
	var conflicting_primary := _profile(5, 100)
	var conflicting_temp := _profile(5, 200)
	_write(primary, _text(conflicting_primary))
	_write(primary + ".tmp", _text(conflicting_temp))
	var before_primary := _bytes(primary)
	var before_temp := _bytes(primary + ".tmp")
	var before_backup := _bytes(backup)
	var refused := service.save(_profile(6, 600))
	_check(not refused.ok and not refused.writable and refused.read_only and refused.code == Session.CONFLICT, "conflict with older snapshot is not acknowledged by save")
	_check(refused.generation == 3 and refused.selected_slot == "backup" and refused.profile.get("credits", -1) == 30, "failed save preserves usable older snapshot diagnostics")
	_check(refused.conflicts.size() == 1 and refused.conflicts[0]["generation"] == 5 and refused.conflicts[0]["slots"].size() == 2, "failed save preserves exact conflict generation and slots")
	_check(refused.slots.size() == 3 and refused.quarantined_paths.size() == 2, "failed save preserves slot and evidence diagnostics")
	var evidence_matches := refused.quarantined_paths.size() == 2
	for path in refused.quarantined_paths:
		evidence_matches = evidence_matches and (_bytes(str(path)) == before_primary or _bytes(str(path)) == before_temp)
	_check(evidence_matches, "failed save retains byte-exact conflict evidence")
	_check(FileAccess.file_exists(primary + Recovery.MARKER_SUFFIX), "failed save retains the conflict marker")
	_check(_bytes(primary) == before_primary and _bytes(primary + ".tmp") == before_temp and _bytes(backup) == before_backup, "conflicted save leaves every original slot byte unchanged")
	_check(not DirAccess.dir_exists_absolute(primary + ".lock"), "conflicted save releases lease")
	var loaded := service.load()
	_check(loaded.ok and not loaded.writable and loaded.read_only and loaded.code == Session.CONFLICT, "conflict with older snapshot remains a usable read-only load")
	_check(loaded.generation == 3 and loaded.selected_slot == "backup" and loaded.profile.get("credits", -1) == 30, "read-only load exposes only the older unambiguous snapshot")
	_check(loaded.conflicts.size() == 1 and loaded.conflicts[0]["generation"] == 5, "read-only load preserves conflict diagnostics")
	_check(_bytes(primary) == before_primary and _bytes(primary + ".tmp") == before_temp and _bytes(backup) == before_backup, "read-only load leaves conflict evidence slots unchanged")
	_check(not DirAccess.dir_exists_absolute(primary + ".lock"), "read-only load releases lease")

func _conflict_and_menu_selection() -> void:
	var folder := _folder("conflict")
	var primary := folder.path_join("a.json")
	_write(primary, _text(_profile(5, 100)))
	_write(primary + ".tmp", _text(_profile(5, 200)))
	var service := _session(folder)
	var conflict := service.load()
	_check(not conflict.ok and conflict.read_only and not conflict.writable and conflict.code == Session.CONFLICT, "same-generation conflict is read-only")
	_check(conflict.profile.is_empty() and conflict.conflicts.size() == 1, "no older fallback means no progression exposed")
	var before_primary := _bytes(primary)
	var before_temp := _bytes(primary + ".tmp")
	var refused := service.save(_profile(6))
	_check(not refused.ok and refused.read_only, "conflict cannot be overwritten by save")
	_check(_bytes(primary) == before_primary and _bytes(primary + ".tmp") == before_temp, "conflict save writes no progression")
	var wrong := service.resolve_conflict(5, "backup")
	_check(not wrong.ok and wrong.code == Recovery.INVALID_ARGUMENT, "invalid explicit slot refused")
	var resolved := service.resolve_conflict(5, "temp")
	_check(resolved.ok and resolved.profile["credits"] == 200 and resolved.generation == 5, "explicit generation and slot selected")
	_check(_read(primary) == _text(_profile(5, 200)), "explicit selection published")
	_check(not FileAccess.file_exists(primary + Recovery.MARKER_SUFFIX), "resolved marker removed")
	_check(not DirAccess.dir_exists_absolute(primary + ".lock"), "explicit selection releases lease")
	# Exercise the real menu's dynamically added conflict controls.
	var menu_folder := _folder("menu-conflict")
	var menu_primary := menu_folder.path_join("a.json")
	_write(menu_primary, _text(_profile(2, 10)))
	_write(menu_primary + ".tmp", _text(_profile(2, 20)))
	var menu := MENU.instantiate()
	menu._primary_path = menu_primary
	menu._backup_path = menu_primary + ".bak"
	root.add_child(menu)
	await process_frame
	_check(menu._profile_write_refused and menu._save_button.disabled and menu._resolve_button.visible, "menu exposes read-only conflict controls")
	_check(menu._conflict_choices.item_count == 2, "menu lists both explicit slots")
	var menu_primary_before := _bytes(menu_primary)
	var menu_temp_before := _bytes(menu_primary + ".tmp")
	var menu_scene_before := current_scene
	menu._on_save_pressed()
	menu._on_local_lobby_pressed()
	menu._on_practice_pressed()
	menu._on_race_graybox_pressed()
	await process_frame
	_check(current_scene == menu_scene_before, "read-only conflict Quick Race does not change scenes")
	_check(menu._profile_status.text.contains("Quick Race refused") and menu._profile_status.text.contains("Resolve or reload"), "read-only conflict Quick Race gives an actionable profile refusal")
	if current_scene != menu_scene_before and current_scene != null:
		current_scene.queue_free()
		await process_frame
		await process_frame
	_check(_bytes(menu_primary) == menu_primary_before and _bytes(menu_primary + ".tmp") == menu_temp_before, "read-only menu save and navigation write no progression")
	_check(not FlowSceneScript.has_valid_profile, "read-only menu publishes no valid progression snapshot")
	menu._conflict_choices.select(1)
	menu._on_resolve_conflict()
	_check(not menu._profile_write_refused and not menu._save_button.disabled, "menu explicit selection restores writes")
	_check(menu._profile["generation"] == 2 and menu._profile["credits"] == 20, "menu publishes selected conflicting progression")
	root.remove_child(menu)
	menu.queue_free()
	await process_frame

func _interrupted_choice_in_menu() -> void:
	var folder := _folder("resume-choice-in-menu")
	var primary := folder.path_join("profile.json")
	_write(primary, _text(_profile(4, 20)))
	_write(primary + ".tmp", _text(_profile(4, 40)))
	var held := Lock.acquire(primary, ID, "simulate-interruption")
	var recovery := Recovery.new()
	_check(recovery.recover(primary, ID, held.lease).read_only, "conflict detected before interrupted choice")
	var pending := recovery.resolve_conflict(primary, ID, 4, Recovery.TEMP, held.lease, "", null, "marker_remove")
	_check(not pending.ok and _bytes(primary) == _text(_profile(4, 40)).to_utf8_buffer(), "chosen bytes published before marker cleanup failure")
	_check(held.lease.release().ok, "release the interrupted operation lease")
	var menu = MENU.instantiate()
	menu._primary_path = primary
	menu._backup_path = primary + ".bak"
	root.add_child(menu)
	await process_frame
	_check(menu._save_button.disabled and menu._resolve_button.visible, "menu reopen exposes a retry while writes remain blocked")
	_check(menu._conflict_choices.item_count == 1, "interrupted choice exposes only the original snapshot")
	menu._on_resolve_conflict()
	_check(not menu._save_button.disabled and menu._profile["credits"] == 40, "retry completes and restores only explicitly chosen progression")
	_check(not FileAccess.file_exists(primary + Recovery.MARKER_SUFFIX), "successful retry clears the interrupted marker")
	menu.queue_free()
	await process_frame


func _deleted_profile_reload() -> void:
	var folder := _folder("deleted-reload")
	var primary := folder.path_join("profile.json")
	var menu = MENU.instantiate()
	menu._primary_path = primary
	menu._backup_path = primary + ".bak"
	_write(primary, _text(_profile(6, 123)))
	_write(primary + ".bak", _text(_profile(5, 88)))
	root.add_child(menu)
	await process_frame
	_check(menu._profile["generation"] == 6 and FlowSceneScript.has_valid_profile, "menu begins with existing progression")
	DirAccess.remove_absolute(primary)
	DirAccess.remove_absolute(primary + ".bak")
	menu._on_save_pressed()
	_check(menu._profile_write_refused and menu._save_button.disabled, "external deletion makes existing session read-only")
	_check(not FileAccess.file_exists(primary), "stale save does not resurrect either snapshot")
	menu._reload_button.pressed.emit()
	_check(not menu._has_valid_profile and not FlowSceneScript.has_valid_profile, "explicit reload clears deleted profile validity")
	_check(menu._profile["generation"] == ProfileSchemaV2.default_profile()["generation"] and menu._profile["credits"] == 0, "explicit reload shows a genuinely fresh profile")
	_check(not menu._profile_write_refused and not menu._recovered_primary, "fresh defaults remain editable after reload")
	menu._on_save_pressed()
	var created := Store.new().load(primary, primary + ".bak")
	_check(created.ok and created.profile["generation"] == 1 and created.profile["credits"] == 0, "next save creates a fresh generation 1")
	menu.queue_free()
	await process_frame


func _corruption_and_failure() -> void:
	var folder := _folder("corrupt")
	var primary := folder.path_join("a.json")
	_write(primary, "{corrupt exact bytes\n")
	var service := _session(folder)
	var refused := service.create_new_profile_after_quarantine(_profile(1))
	_check(refused.ok and refused.generation == 1, "explicit quarantine creates fresh generation")
	var preserved := false
	for name in DirAccess.get_files_at(folder):
		if name.begins_with("a.json.corrupt-"):
			preserved = preserved or _read(folder.path_join(name)) == "{corrupt exact bytes\n"
	_check(preserved, "explicit corrupt quarantine preserves exact bytes")
	_check(not DirAccess.dir_exists_absolute(primary + ".lock"), "quarantine releases lease")
	var fs := InjectedFileSystem.new()
	fs.injection = "primary_flush"
	var injected := _session(_folder("failure"), "f", fs)
	_check(injected.load().code == Store.NOT_FOUND, "failure case starts empty")
	var failed := injected.save(_profile(1))
	_check(not failed.ok and failed.code == Store.WRITE_FAILED, "old-save failure injection reaches legacy write failure")
	_check(not FileAccess.file_exists(injected.primary_path), "failure case does not invent a primary")
	_check(not DirAccess.dir_exists_absolute(injected.primary_path + ".lock"), "write failure releases lease")

func _interrupted_invalid_temp() -> void:
	var raw := PackedByteArray([0xff, 0x00, 0x3f, 0x05])
	var with_primary := _folder("invalid-temp-with-primary")
	var running := _session(with_primary)
	_write(running.primary_path, _text(_profile(1, 123)))
	_write_bytes(running.primary_path + ".tmp", raw)
	_check(running.load().ok, "valid primary survives an incomplete temp")
	var saved := running.save(_profile(2, 123))
	_check(saved.ok and saved.generation == 2, "valid primary can advance after an incomplete temp")
	_check(_has_preserved_temp(running.primary_path, raw), "normal save preserves invalid temp raw bytes")

	var temp_only := _folder("invalid-temp-only")
	var fresh := _session(temp_only)
	_write_bytes(fresh.primary_path + ".tmp", raw)
	_check(fresh.load().code == Recovery.NO_VALID_SNAPSHOT, "incomplete temp without snapshots is recoverable")
	var fs := InjectedFileSystem.new()
	fs.injection = "primary_flush"
	running.filesystem = fs
	_write_bytes(running.primary_path + ".tmp", raw)
	var failed := running.save(_profile(3, 123))
	_check(not failed.ok and failed.quarantined_paths.size() == 1, "failed save reports retained incomplete temp")
	if failed.quarantined_paths.size() == 1:
		_check(_bytes(failed.quarantined_paths[0]) == raw, "reported evidence holds original raw bytes")
	var exists := running.create_new_profile_after_quarantine(_profile(1))
	_check(not exists.ok and exists.code == Session.STALE_WRITER, "quarantine command refuses if a valid profile appeared")

	var created := fresh.create_new_profile_after_quarantine(_profile(1))
	_check(created.ok and created.generation == 1, "explicit create recovers a temp-only crash")
	_check(_has_preserved_temp(fresh.primary_path, raw), "explicit create preserves invalid temp raw bytes")


func _write_bytes(path: String, raw: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(raw)
	file.close()


func _has_preserved_temp(path: String, raw: PackedByteArray) -> bool:
	var folder := path.get_base_dir()
	for name in DirAccess.get_files_at(folder):
		if name.begins_with(path.get_file() + ".tmp.corrupt-") and _bytes(folder.path_join(name)) == raw:
			return true
	return false


func _hold_child() -> void:
	var args := OS.get_cmdline_user_args()
	var index := args.find("--hold-lock")
	var primary: String = args[index + 1]
	var ready: String = args[index + 2]
	var release_path: String = args[index + 3]
	var acquired := Lock.acquire(primary, ID, "observed-child")
	var reported := _publish_object(ready, {"pid": OS.get_process_id(), "code": acquired.code, "token": acquired.lease.token})
	var requested_release := false
	if reported and acquired.code == Lock.OK:
		requested_release = await _wait_file(release_path, HOLDER_TIMEOUT_MS)
		if not requested_release or "--retain-lock-on-exit" not in args:
			var released := acquired.lease.release()
			requested_release = requested_release and released.ok
	quit(0 if requested_release else 1)

func _contend_child() -> void:
	var args := OS.get_cmdline_user_args()
	var index := args.find("--contend")
	var primary: String = args[index + 1]
	var go: String = args[index + 2]
	var output: String = args[index + 3]
	if not await _wait_file(go):
		quit(1)
		return
	var service := Session.new(primary, primary + ".bak", ID, "observed-contender")
	var state := {"reclaimed": false}
	if args.size() > index + 5:
		var dead_pid := int(args[index + 4])
		var dead_token: String = args[index + 5]
		service.verifier = func(owner: Dictionary) -> String:
			var current := _read_object(Lock.lock_path_for(primary).path_join(Lock.OWNER_FILE))
			state["reclaimed"] = int(owner.get("pid", 0)) == dead_pid and str(owner.get("token", "")) == dead_token and current.get("token") == dead_token
			return "dead" if state["reclaimed"] else "unknown"
	var result := service.load()
	var published := _publish_object(output, {"ok": result.ok, "code": result.code, "writable": result.writable, "reclaimed": state["reclaimed"]})
	quit(0 if published else 1)

func _spawn_child(user_args: Array[String]) -> int:
	var args: PackedStringArray = ["--headless", "--fixed-fps", "60", "--path",
		ProjectSettings.globalize_path("res://"), "--script",
		"res://tools/menu_save_lab/profile_runtime_checks.gd", "--"]
	args.append_array(user_args)
	var pid := OS.create_process(OS.get_executable_path(), args, false)
	if pid > 0:
		child_pids.append(pid)
	return pid

func _publish_object(path: String, value: Dictionary) -> bool:
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(value))
	var wrote := file.get_error() == OK
	file.close()
	return wrote and DirAccess.rename_absolute(temporary, path) == OK

func _read_object(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(_read(path))
	return parsed if parsed is Dictionary else {}

func _wait_file(path: String, limit_ms := CHILD_WAIT_MS) -> bool:
	var deadline := Time.get_ticks_msec() + limit_ms
	while Time.get_ticks_msec() < deadline:
		if FileAccess.file_exists(path):
			return true
		OS.delay_msec(POLL_MS)
		await process_frame
	return FileAccess.file_exists(path)

func _wait_process(pid: int) -> bool:
	var deadline := Time.get_ticks_msec() + CHILD_WAIT_MS
	while Time.get_ticks_msec() < deadline:
		if not OS.is_process_running(pid):
			child_pids.erase(pid)
			return true
		OS.delay_msec(POLL_MS)
		await process_frame
	return false

func _settle_children() -> void:
	for pid in child_pids.duplicate():
		if OS.is_process_running(pid):
			var stopped := OS.kill(pid)
			_check(false, "child %d missed its handshake and needed cleanup (status %d)" % [pid, stopped])
			if stopped != OK:
				continue
		child_pids.erase(pid)
	_check(child_pids.is_empty(), "all process witnesses settled before summary")


func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(name))
	for name in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(name))
	DirAccess.remove_absolute(path)
