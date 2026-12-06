extends SceneTree
## ci-timeout: 120
## Real-file regression checks: a save must never replace or delete a profile
## slot it could not inspect, a newer or conflicting retained snapshot, or a
## path that aliases another slot's working file. Controls prove that ordinary
## saves, promotion follow-ups and disposable leftovers still work.

const Store = preload("res://src/save/profile_store.gd")
const Recovery = preload("res://src/save/snapshot_recovery.gd")
const Session = preload("res://src/save/profile_session.gd")
const MENU := preload("res://scenes/main_menu.tscn")
const ID := "player_one"
const MIN_CHECKS := 100


## Real filesystem with per-path read failures and write accounting.
class Seam extends Recovery.FileSystem:
	var blocked: Dictionary = {}
	## Path -> read number from which reads fail; models an intermittent error.
	var fail_from: Dictionary = {}
	var reads: Dictionary = {}
	var writes := 0
	var fail_writes := false

	func read_file(path: String) -> Dictionary:
		reads[path] = int(reads.get(path, 0)) + 1
		if blocked.has(path) or (fail_from.has(path) and int(reads[path]) >= int(fail_from[path])):
			return {"code": Store.READ_FAILED, "text": ""}
		return super.read_file(path)

	func write_bundle(primary_path: String, backup_path: String, new_text: String, old_text: String, stage := "") -> Error:
		writes += 1
		if fail_writes:
			return ERR_CANT_CREATE
		return super.write_bundle(primary_path, backup_path, new_text, old_text, stage)

	func publish_recovered(primary_path: String, backup_path: String, temp_path: String, new_text: String, old_text: String, stage := "") -> Error:
		writes += 1
		return super.publish_recovered(primary_path, backup_path, temp_path, new_text, old_text, stage)


var _root := ""
var _serial := 0
var _checks := 0
var _failures: Array[String] = []
var _intentional_failure := false


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			_intentional_failure = true
		else:
			printerr("unknown profile slot guard argument: " + argument)
			quit(2)
			return
	_root = ProjectSettings.globalize_path("user://slot-guard-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if DirAccess.make_dir_recursive_absolute(_root) != OK:
		printerr("PROFILE_SLOT_GUARD cannot create scratch " + _root)
		quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	_session_unreadable_backup()
	_session_displaced_backup()
	_session_unreadable_temp()
	_session_read_fails_after_recovery()
	_store_newer_or_conflicting_backup()
	_store_unreadable_backup()
	_store_displaced_backup()
	_store_unpublished_temp()
	_store_backup_staging()
	_store_foreign_primary()
	_path_aliases()
	_controls()
	await _menu_unreadable_backup()
	if _intentional_failure:
		_check(false, "deliberate failure probe")
	_remove_tree(_root)
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("PROFILE_SLOT_GUARD ", JSON.stringify({"pass": passed, "checks": _checks, "failed": _failures.size(), "failures": _failures}))
	quit(0 if passed else 1)


func _session_unreadable_backup() -> void:
	# The reported data loss: a valid primary was writable while the backup,
	# holding a newer generation, could not be read; the save then replaced it.
	var primary := _folder("session-unreadable-backup")
	var backup := primary + ".bak"
	_write(primary, _text(1, 10))
	_write(backup, _text(2, 200))
	var before := _snapshot([primary, backup])
	var seam := Seam.new()
	seam.blocked[backup] = true
	var session := Session.new(primary, backup, ID, "slot-guard", seam)
	var loaded := session.load()
	_check(not loaded.ok and loaded.code == Recovery.SLOT_UNREADABLE and loaded.read_only, "unreadable backup: load refused as unreadable")
	var saved := session.save(_profile(2, 20))
	_check(not saved.ok and not saved.writable and saved.code == Recovery.SLOT_UNREADABLE, "unreadable backup: save refused as unreadable")
	_check(seam.writes == 0, "unreadable backup: no publication attempted")
	_check(_snapshot([primary, backup]) == before, "unreadable backup: primary and backup bytes unchanged")
	_check(_siblings(primary) == ["profile.json", "profile.json.bak"], "unreadable backup: no side files created")


func _session_displaced_backup() -> void:
	# Oversized or invalid backup bytes are not a usable profile, but they are
	# evidence: the save moves them aside before rotation replaces the backup.
	for mode in ["oversized", "invalid"]:
		var primary := _folder("session-%s-backup" % mode)
		var backup := primary + ".bak"
		var junk := "x".repeat(Store.MAX_TEXT_LENGTH + 1) if mode == "oversized" else "{\"generation\": 9, broken"
		_write(primary, _text(1, 10))
		_write(backup, junk)
		var seam := Seam.new()
		var session := Session.new(primary, backup, ID, "slot-guard", seam)
		var loaded := session.load()
		_check(loaded.ok and loaded.writable and loaded.generation == 1, "%s backup: valid primary loads writable" % mode)
		var saved := session.save(_profile(2, 20))
		_check(saved.ok and saved.generation == 2, "%s backup: save succeeds" % mode)
		_check(_read(primary) == _text(2, 20) and _read(backup) == _text(1, 10), "%s backup: rotation keeps the previous primary" % mode)
		_check(saved.quarantined_paths.size() == 1 and _read(saved.quarantined_paths[0]) == junk, "%s backup: old bytes kept beside the profile" % mode)


func _session_unreadable_temp() -> void:
	# An unreadable staging file may be a complete, newer interrupted save.
	var primary := _folder("session-unreadable-temp")
	var backup := primary + ".bak"
	var temp := primary + ".tmp"
	_write(primary, _text(1, 10))
	_write(temp, _text(2, 300))
	var before := _snapshot([primary, temp])
	var seam := Seam.new()
	seam.blocked[temp] = true
	var session := Session.new(primary, backup, ID, "slot-guard", seam)
	var loaded := session.load()
	_check(not loaded.ok and loaded.code == Recovery.SLOT_UNREADABLE and loaded.read_only, "unreadable temp: load refused as unreadable")
	var saved := session.save(_profile(2, 20))
	_check(not saved.ok and saved.code == Recovery.SLOT_UNREADABLE, "unreadable temp: save refused as unreadable")
	_check(seam.writes == 0, "unreadable temp: no publication attempted")
	_check(_snapshot([primary, temp]) == before, "unreadable temp: stays in place byte for byte")
	_check(not FileAccess.file_exists(backup), "unreadable temp: no backup invented")
	_check(_siblings(primary) == ["profile.json", "profile.json.tmp"], "unreadable temp: not moved aside")


func _session_read_fails_after_recovery() -> void:
	# Recovery inspects every slot, then publication reads again. A slot that
	# becomes unreadable in between must still stop the write.
	for slot in ["backup", "temp"]:
		var primary := _folder("session-late-%s" % slot)
		var backup := primary + ".bak"
		var target := backup if slot == "backup" else primary + ".tmp"
		_write(primary, _text(2, 20))
		_write(backup, _text(1, 10))
		if slot == "temp":
			_write(target, _text(1, 10))
		var seam := Seam.new()
		var session := Session.new(primary, backup, ID, "slot-guard", seam)
		var loaded := session.load()
		_check(loaded.ok and loaded.writable and loaded.generation == 2, "late %s: baseline load writable" % slot)
		var before := _snapshot([primary, backup, target])
		seam.reads.clear()
		seam.fail_from[target] = 2
		var saved := session.save(_profile(3, 30))
		_check(int(seam.reads.get(target, 0)) >= 2, "late %s: publication re-read the slot" % slot)
		_check(not saved.ok and saved.code == Store.READ_FAILED, "late %s: save refused as a read failure" % slot)
		_check(seam.writes == 0, "late %s: no publication attempted" % slot)
		_check(_snapshot([primary, backup, target]) == before, "late %s: all bytes unchanged" % slot)


func _store_newer_or_conflicting_backup() -> void:
	var cases := [
		["newer", _text(1, 10), _text(2, 200), _profile(2, 20), Store.GENERATION_REGRESSION],
		["same-generation", _text(2, 20), _text(2, 999), _profile(3, 30), Store.CONFLICT],
		["other-identity", _text(1, 10), _text(1, 10, "player_two"), _profile(2, 20), Store.IDENTITY_MISMATCH],
	]
	for entry in cases:
		var primary := _folder("store-backup-%s" % entry[0])
		var backup := primary + ".bak"
		_write(primary, entry[1])
		_write(backup, entry[2])
		var before := _snapshot([primary, backup])
		var seam := Seam.new()
		var saved := Store.new().save(entry[3], primary, backup, seam)
		_check(not saved.ok and saved.code == entry[4], "direct %s backup: refused with %s" % [entry[0], entry[4]])
		_check(seam.writes == 0, "direct %s backup: no write attempted" % entry[0])
		_check(_snapshot([primary, backup]) == before, "direct %s backup: bytes unchanged" % entry[0])


func _store_unreadable_backup() -> void:
	var primary := _folder("store-backup-unreadable")
	var backup := primary + ".bak"
	_write(primary, _text(1, 10))
	_write(backup, _text(2, 200))
	var before := _snapshot([primary, backup])
	var seam := Seam.new()
	seam.blocked[backup] = true
	var saved := Store.new().save(_profile(2, 20), primary, backup, seam)
	_check(not saved.ok and saved.code == Store.READ_FAILED, "direct unreadable backup: refused with %s" % Store.READ_FAILED)
	_check(seam.writes == 0, "direct unreadable backup: no write attempted")
	_check(_snapshot([primary, backup]) == before and _siblings(primary) == ["profile.json", "profile.json.bak"], "direct unreadable backup: bytes unchanged and nothing moved")


func _store_displaced_backup() -> void:
	for mode in ["oversized", "invalid"]:
		var primary := _folder("store-%s-backup" % mode)
		var backup := primary + ".bak"
		var junk := "x".repeat(Store.MAX_TEXT_LENGTH + 1) if mode == "oversized" else "not json"
		_write(primary, _text(1, 10))
		_write(backup, junk)
		var saved := Store.new().save(_profile(2, 20), primary, backup, Seam.new())
		_check(saved.ok and _read(backup) == _text(1, 10), "direct %s backup: rotation succeeds" % mode)
		_check(saved.quarantined_paths.size() == 1 and _read(saved.quarantined_paths[0]) == junk, "direct %s backup: old bytes kept" % mode)
	# A failed publication leaves the moved bytes in place and reports them;
	# moving them back could replace a backup someone else created meanwhile.
	var primary := _folder("store-displaced-backup-write-failure")
	var backup := primary + ".bak"
	_write(primary, _text(1, 10))
	_write(backup, "not json")
	var primary_before := _snapshot([primary])
	var seam := Seam.new()
	seam.fail_writes = true
	var failed := Store.new().save(_profile(2, 20), primary, backup, seam)
	_check(not failed.ok and failed.code == Store.WRITE_FAILED and seam.writes == 1, "displaced backup: write failure reported")
	_check(failed.quarantined_paths.size() == 1 and _read(failed.quarantined_paths[0]) == "not json" and failed.message.contains(failed.quarantined_paths[0].get_file()), "displaced backup: kept bytes reported after write failure")
	_check(_snapshot([primary]) == primary_before and not FileAccess.file_exists(backup), "displaced backup: primary unchanged and nothing recreated")
	var reloaded := Session.new(primary, backup, ID, "slot-guard", Seam.new()).load()
	_check(reloaded.ok and reloaded.writable and reloaded.generation == 1, "displaced backup: profile still loads writable after the failure")


func _store_unpublished_temp() -> void:
	# write_bundle discards the primary staging file; it may only discard what
	# it could inspect and what the candidate already supersedes.
	var cases := [
		["newer", _text(2, 200), Store.GENERATION_REGRESSION],
		["conflicting", _text(1, 999), Store.CONFLICT],
		["other-identity", _text(1, 10, "player_two"), Store.IDENTITY_MISMATCH],
		["unreadable", _text(2, 200), Store.READ_FAILED],
		["oversized", "x".repeat(Store.MAX_TEXT_LENGTH + 1), Store.FILE_TOO_LARGE],
	]
	for entry in cases:
		var primary := _folder("store-temp-%s" % entry[0])
		var backup := primary + ".bak"
		var temp := primary + ".tmp"
		_write(primary, _text(1, 10))
		_write(temp, entry[1])
		var before := _snapshot([primary, temp])
		var seam := Seam.new()
		if entry[0] == "unreadable":
			seam.blocked[temp] = true
		var saved := Store.new().save(_profile(2, 20), primary, backup, seam)
		_check(not saved.ok and saved.code == entry[2], "direct %s temp: refused with %s" % [entry[0], entry[2]])
		_check(seam.writes == 0, "direct %s temp: no write attempted" % entry[0])
		_check(_snapshot([primary, temp]) == before, "direct %s temp: bytes unchanged" % entry[0])
	var fresh := _folder("store-temp-fresh")
	_write(fresh + ".tmp", _text(1, 10))
	var fresh_before := _snapshot([fresh + ".tmp"])
	var fresh_seam := Seam.new()
	var fresh_saved := Store.new().save(_profile(1, 1), fresh, fresh + ".bak", fresh_seam)
	_check(not fresh_saved.ok and fresh_saved.code == Store.GENERATION_REGRESSION and fresh_seam.writes == 0, "direct first save beside a valid temp refused")
	_check(_snapshot([fresh + ".tmp"]) == fresh_before, "direct first save keeps the valid temp")


func _store_backup_staging() -> void:
	# write_bundle() also deletes backup + ".tmp". Only an interrupted rotation's
	# copy of the current primary may go.
	for mode in ["newer", "unreadable"]:
		var primary := _folder("store-backup-staging-%s" % mode)
		var backup := primary + ".bak"
		var staging := backup + ".tmp"
		_write(primary, _text(2, 20))
		_write(backup, _text(1, 10))
		_write(staging, _text(3, 300))
		var before := _snapshot([primary, backup, staging])
		var seam := Seam.new()
		if mode == "unreadable":
			seam.blocked[staging] = true
		var saved := Store.new().save(_profile(3, 30), primary, backup, seam)
		var expected := Store.GENERATION_REGRESSION if mode == "newer" else Store.READ_FAILED
		_check(not saved.ok and saved.code == expected, "direct %s backup staging: refused with %s" % [mode, expected])
		_check(seam.writes == 0, "direct %s backup staging: no write attempted" % mode)
		_check(_snapshot([primary, backup, staging]) == before, "direct %s backup staging: bytes unchanged" % mode)
	var primary := _folder("store-backup-staging-quarantine")
	_write(primary, "{bad")
	_write(primary + ".bak.tmp", _text(3, 300))
	var quarantine_before := _snapshot([primary, primary + ".bak.tmp"])
	var created := Store.new().create_new_profile_after_quarantine(_profile(1, 1), primary, primary + ".bak", Seam.new())
	_check(not created.ok and created.code == Store.GENERATION_REGRESSION, "quarantine refuses a valid backup staging file")
	_check(_snapshot([primary, primary + ".bak.tmp"]) == quarantine_before and _siblings(primary) == ["profile.json", "profile.json.bak.tmp"], "quarantine moved and wrote nothing")


func _store_foreign_primary() -> void:
	var primary := _folder("store-foreign-primary")
	var backup := primary + ".bak"
	_write(primary, _text(1, 10, "player_two"))
	var before := _snapshot([primary, backup])
	var seam := Seam.new()
	var saved := Store.new().save(_profile(2, 20), primary, backup, seam)
	_check(not saved.ok and saved.code == Store.IDENTITY_MISMATCH, "direct save refuses another profile's primary")
	_check(seam.writes == 0 and _snapshot([primary, backup]) == before, "another profile's primary is unchanged")


func _path_aliases() -> void:
	var primary := _folder("aliases")
	var temp := primary + ".tmp"
	_write(primary, _text(1, 10))
	_write(temp, _text(1, 10))
	var before := _snapshot([primary, temp])
	var aliases := {
		"backup is primary staging": [primary, temp],
		"backup is primary staging, other case": [primary, primary + ".TMP"],
		"primary is backup staging": [temp, primary],
		"backup via dot segment": [primary, primary.get_base_dir().path_join(".").path_join(temp.get_file())],
	}
	for label in aliases:
		var pair: Array = aliases[label]
		var seam := Seam.new()
		var saved := Store.new().save(_profile(2, 20), pair[0], pair[1], seam)
		_check(not saved.ok and saved.code == Store.INVALID_SCHEMA, "store refuses %s" % label)
		_check(seam.writes == 0, "store writes nothing for %s" % label)
		var session := Session.new(pair[0], pair[1], ID, "slot-guard", Seam.new())
		var loaded := session.load()
		_check(not loaded.ok, "session refuses %s" % label)
	var promotion := Session.new(primary, primary + ".publish.tmp", ID, "slot-guard", Seam.new())
	_check(not promotion.load().ok, "session refuses a backup on the promotion staging path")
	var marker := Session.new(primary, primary + Recovery.MARKER_SUFFIX, ID, "slot-guard", Seam.new())
	_check(not marker.load().ok, "session refuses a backup on the conflict marker path")
	var lock := ProfileLock.acquire(primary, ID, "slot-guard")
	_check(lock.code == ProfileLock.OK, "alias recovery lease acquired")
	if lock.code == ProfileLock.OK:
		var recovered := Recovery.new().recover(primary, ID, lock.lease, temp, Seam.new())
		_check(not recovered.ok and recovered.code == Recovery.INVALID_ARGUMENT, "recovery refuses a backup on the primary staging path")
		var resolved := Recovery.new().resolve_conflict(primary, ID, 1, Recovery.BACKUP, lock.lease, temp, Seam.new())
		_check(not resolved.ok and resolved.code == Recovery.INVALID_ARGUMENT, "conflict resolution refuses a backup on the primary staging path")
		lock.lease.release()
	_check(_snapshot([primary, temp]) == before, "aliases: bytes unchanged")
	_check(_siblings(primary) == ["profile.json", "profile.json.tmp"], "aliases: no side files left")


func _controls() -> void:
	# Ordinary rotation through the session.
	var primary := _folder("control-session")
	var backup := primary + ".bak"
	_write(primary, _text(2, 20))
	_write(backup, _text(1, 10))
	var session := Session.new(primary, backup, ID, "slot-guard", Seam.new())
	var loaded := session.load()
	_check(loaded.ok and loaded.writable and loaded.generation == 2, "control: valid pair loads writable")
	var saved := session.save(_profile(3, 30))
	_check(saved.ok and saved.generation == 3, "control: session save succeeds")
	_check(_read(primary) == _text(3, 30) and _read(backup) == _text(2, 20), "control: rotation keeps previous primary as backup")
	# Promotion from a complete temp leaves an identical staging copy behind.
	primary = _folder("control-temp-promotion")
	backup = primary + ".bak"
	_write(primary, _text(1, 10))
	_write(primary + ".tmp", _text(2, 20))
	session = Session.new(primary, backup, ID, "slot-guard", Seam.new())
	loaded = session.load()
	_check(loaded.ok and loaded.writable and loaded.promoted and loaded.generation == 2, "control: newer temp promoted")
	saved = session.save(_profile(3, 30))
	_check(saved.ok and _read(primary) == _text(3, 30), "control: save after temp promotion succeeds")
	# Promotion from the backup leaves the backup at the same generation.
	primary = _folder("control-backup-promotion")
	backup = primary + ".bak"
	_write(primary, "{bad")
	_write(backup, _text(2, 20))
	session = Session.new(primary, backup, ID, "slot-guard", Seam.new())
	loaded = session.load()
	_check(loaded.ok and loaded.writable and loaded.promoted and loaded.generation == 2, "control: backup promoted over corrupt primary")
	saved = session.save(_profile(3, 30))
	_check(saved.ok and _read(primary) == _text(3, 30) and _read(backup) == _text(2, 20), "control: save after backup promotion rotates normally")
	# An oversized staging file is moved aside, not deleted, then saving works.
	primary = _folder("control-oversized-temp")
	backup = primary + ".bak"
	var oversized := "x".repeat(Store.MAX_TEXT_LENGTH + 1)
	_write(primary, _text(1, 10))
	_write(primary + ".tmp", oversized)
	session = Session.new(primary, backup, ID, "slot-guard", Seam.new())
	loaded = session.load()
	_check(loaded.ok and loaded.writable, "control: oversized temp does not block load")
	saved = session.save(_profile(2, 20))
	_check(saved.ok and saved.quarantined_paths.size() == 1, "control: oversized temp preserved before save")
	_check(saved.quarantined_paths.size() == 1 and _read(saved.quarantined_paths[0]) == oversized, "control: preserved temp bytes are exact")
	# Direct store: rotation, stale staging copy and a partial staging leftover.
	primary = _folder("control-store")
	backup = primary + ".bak"
	_write(primary, _text(2, 20))
	_write(backup, _text(1, 10))
	_write(primary + ".tmp", _text(1, 10))
	var direct := Store.new().save(_profile(3, 30), primary, backup, Seam.new())
	_check(direct.ok and _read(primary) == _text(3, 30) and _read(backup) == _text(2, 20), "control: direct save discards a superseded temp")
	_write(primary + ".tmp", "{\"partial")
	direct = Store.new().save(_profile(4, 40), primary, backup, Seam.new())
	_check(direct.ok and not FileAccess.file_exists(primary + ".tmp"), "control: direct save replaces a partial temp")
	_write(backup, _text(4, 40))
	direct = Store.new().save(_profile(5, 50), primary, backup, Seam.new())
	_check(direct.ok and _read(backup) == _text(4, 40), "control: identical same-generation backup rotates")
	_write(backup + ".tmp", _text(5, 50))
	direct = Store.new().save(_profile(6, 60), primary, backup, Seam.new())
	_check(direct.ok and _read(backup) == _text(5, 50) and not FileAccess.file_exists(backup + ".tmp"), "control: interrupted rotation copy of the primary is replaced")


func _menu_unreadable_backup() -> void:
	# End to end through the menu: read-only with the unreadable-slot code, the
	# backup untouched, and writable again once the backup reads and is reloaded.
	var primary := _folder("menu-unreadable-backup")
	var backup := primary + ".bak"
	_write(primary, _text(1, 10))
	_write(backup, _text(2, 200))
	var before := _snapshot([primary, backup])
	var seam := Seam.new()
	seam.blocked[backup] = true
	FlowScene.selected_profile_slot = 1
	var menu := MENU.instantiate() as MainMenuPlaceholder
	menu._primary_path = primary
	menu._backup_path = backup
	menu._filesystem = seam
	root.add_child(menu)
	current_scene = menu
	await process_frame
	_check(menu._profile_write_refused and menu._save_button.disabled, "menu: unreadable backup leaves the profile read-only")
	_check(menu._profile_status.text.begins_with("Profile read-only (%s)" % Recovery.SLOT_UNREADABLE), "menu: status names the unreadable slot")
	menu._on_save_pressed()
	_check(_snapshot([primary, backup]) == before and seam.writes == 0, "menu: save press changes no bytes")
	seam.blocked.clear()
	menu._load_profile()
	_check(not menu._profile_write_refused and not menu._save_button.disabled and menu._has_valid_profile, "menu: reload after the backup reads is writable")
	current_scene = null
	menu.queue_free()
	await process_frame
	await create_timer(0.5).timeout


func _profile(generation: int, credits: int, identity := ID) -> Dictionary:
	var value := ProfileSchemaV2.default_profile(identity, "Slot Guard", generation)
	value["credits"] = credits
	return Store.serialize_profile(value).profile


func _text(generation: int, credits: int, identity := ID) -> String:
	return Store.serialize_profile(_profile(generation, credits, identity)).message


func _folder(label: String) -> String:
	_serial += 1
	var folder := _root.path_join("%02d-%s" % [_serial, label])
	DirAccess.make_dir_recursive_absolute(folder)
	return folder.path_join("profile.json")


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_check(false, "setup write failed: " + path.get_file())
		return
	file.store_string(text)
	file.close()


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "<absent>"
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "<unreadable>"
	var text := file.get_buffer(file.get_length()).get_string_from_utf8()
	file.close()
	return text


func _snapshot(paths: Array) -> Array:
	var values := []
	for path in paths:
		values.append(FileAccess.get_sha256(path) if FileAccess.file_exists(path) else "<absent>")
	return values


func _siblings(primary: String) -> Array:
	var names := Array(DirAccess.get_files_at(primary.get_base_dir()))
	names.sort()
	return names


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _remove_tree(path: String) -> void:
	if not path.begins_with(ProjectSettings.globalize_path("user://")):
		return
	for directory in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(directory))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
