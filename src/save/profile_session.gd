class_name ProfileSession
extends RefCounted
## Application-owned J40 profile lifecycle for one identity and one path pair.
##
## Every operation owns a fresh atomic lease, resolves all three slots before
## progression is read or written, then releases that lease on every return.
## A loaded generation is an optimistic baseline: another same-generation
## payload, a newer generation, a lost lease or a conflict never gets overwritten.

const Store = preload("res://src/save/profile_store.gd")
const Lock = preload("res://src/save/profile_lock.gd")
const Recovery = preload("res://src/save/snapshot_recovery.gd")
const OK := "ok"
const CONTESTED := "contested"
const READ_ONLY := "read_only"
const STALE_WRITER := "stale_writer"
const CONFLICT := "conflict"
const NO_VALID_SNAPSHOT := "no_valid_snapshot"

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var profile: Dictionary = {}
	var generation := 0
	var selected_slot := ""
	var recovered := false
	var migrated := false
	var promoted := false
	var quarantined_paths: Array[String] = []
	var writable := false
	var read_only := false
	var conflicts: Array[Dictionary] = []
	var slots: Array[Dictionary] = []

var primary_path: String
var backup_path: String
var profile_id := "player_one"
var session_id := ""
var filesystem: Variant
var verifier := Callable()
var baseline_generation := 0
var baseline_text := ""

func _init(primary := "user://roadstorm-profile.json", backup := "", identity := "player_one", session := "", filesystem_seam: Variant = null) -> void:
	primary_path = primary
	backup_path = backup if not backup.is_empty() else primary + ".bak"
	profile_id = identity
	session_id = session if not session.is_empty() else "menu-%d" % OS.get_process_id()
	filesystem = filesystem_seam if filesystem_seam != null else Recovery.FileSystem.new()

func load() -> Result:
	var acquired := _acquire()
	if acquired.code != OK:
		return _failure(acquired.code, acquired.message)
	var lease: ProfileLock.Lease = acquired.lease
	var recovery := Recovery.new().recover(primary_path, profile_id, lease, backup_path, filesystem)
	var release := _finish(lease, acquired)
	if not release.ok:
		return _failure(release.code, release.message)
	if recovery.code == Recovery.NOT_FOUND:
		return _failure(Store.NOT_FOUND, recovery.message)
	if not recovery.ok:
		return _copy_failure(recovery, true)
	if not recovery.writable:
		var result := _from_recovery(recovery)
		result.code = CONFLICT if not recovery.conflicts.is_empty() else READ_ONLY
		result.message = recovery.message + "; progression writes disabled"
		return result
	_remember(recovery)
	return _from_recovery(recovery)

## The caller has already serialized/sealed its optimistic candidate.
func save(profile: Variant, accept_recovered_primary := false) -> Result:
	var checked := Store.serialize_profile(profile)
	if not checked.ok:
		return _failure(checked.code, checked.message)
	if str(checked.profile.get("profile_id", "")) != profile_id:
		return _failure(Store.INVALID_SCHEMA, "candidate profile identity differs from this session")
	var acquired := _acquire()
	if acquired.code != OK:
		return _failure(acquired.code, acquired.message)
	var lease: ProfileLock.Lease = acquired.lease
	var recovery := Recovery.new().recover(primary_path, profile_id, lease, backup_path, filesystem)
	if not recovery.ok or not recovery.writable:
		if recovery.code != Recovery.NOT_FOUND or baseline_generation != 0:
			var refused := _copy_failure(recovery, true) if not recovery.ok else _from_recovery(recovery)
			if recovery.code == Recovery.NOT_FOUND:
				refused = _failure(STALE_WRITER, "Saved profile was removed. Reload before saving.")
			refused.ok = false
			refused.writable = false
			var release := _finish(lease, acquired)
			if not release.ok:
				return _failure(release.code, release.message)
			return refused
	var changed := Result.new()
	if recovery.code == Recovery.NOT_FOUND:
		changed = _result(true, OK, "new profile")
	else:
		changed = _compare_baseline(recovery)
	if not changed.ok:
		var release := _finish(lease, acquired)
		if not release.ok:
			return _failure(release.code, release.message)
		return changed
	var preserved := _preserve_invalid_temp(recovery, lease)
	if not preserved.ok:
		var release := _finish(lease, acquired)
		return preserved if release.ok else release
	var saved := Store.new().save(checked.profile, primary_path, backup_path, filesystem, accept_recovered_primary)
	var release := _finish(lease, acquired)
	if not release.ok:
		return _failure(release.code, release.message)
	if not saved.ok:
		var failure := _failure(saved.code, saved.message)
		failure.quarantined_paths = recovery.quarantined_paths + preserved.quarantined_paths
		return failure
	_remember_profile(saved.profile)
	var result := _result(true, saved.code, saved.message)
	result.profile = saved.profile
	result.generation = int(saved.profile["generation"])
	result.writable = true
	result.migrated = saved.migrated
	result.quarantined_paths = recovery.quarantined_paths + preserved.quarantined_paths + saved.quarantined_paths
	return result

func create_new_profile_after_quarantine(profile: Variant) -> Result:
	var checked := Store.serialize_profile(profile)
	if not checked.ok:
		return _failure(checked.code, checked.message)
	if str(checked.profile.get("profile_id", "")) != profile_id:
		return _failure(Store.INVALID_SCHEMA, "candidate profile identity differs from this session")
	var acquired := _acquire()
	if acquired.code != OK:
		return _failure(acquired.code, acquired.message)
	var lease: ProfileLock.Lease = acquired.lease
	# Refuse conflicts, valid snapshots and ambiguous identity evidence. Only an
	# observed no-valid-snapshot state may reach the legacy explicit quarantine.
	var recovery := Recovery.new().recover(primary_path, profile_id, lease, backup_path, filesystem)
	if recovery.code not in [Recovery.NO_VALID_SNAPSHOT, Recovery.NOT_FOUND]:
		var refused := _copy_failure(recovery, true)
		if recovery.ok and recovery.writable:
			refused = _failure(STALE_WRITER, "A valid profile is available. Reload it before changing progression.")
		refused.ok = false
		var release := _finish(lease, acquired)
		if not release.ok:
			return _failure(release.code, release.message)
		return refused
	var preserved := _preserve_invalid_temp(recovery, lease)
	if not preserved.ok:
		var release := _finish(lease, acquired)
		return preserved if release.ok else release
	var store := Store.new()
	var created: Store.Result
	if FileAccess.file_exists(primary_path) or FileAccess.file_exists(backup_path):
		created = store.create_new_profile_after_quarantine(checked.profile, primary_path, backup_path, filesystem)
	else:
		created = store.save(checked.profile, primary_path, backup_path, filesystem)
	var release := _finish(lease, acquired)
	if not release.ok:
		return _failure(release.code, release.message)
	if not created.ok:
		return _failure(created.code, created.message)
	_remember_profile(created.profile)
	var result := _result(true, created.code, created.message)
	result.profile = created.profile
	result.generation = int(created.profile["generation"])
	result.writable = true
	result.quarantined_paths = preserved.quarantined_paths + created.quarantined_paths
	return result

func resolve_conflict(generation: int, selected_slot: String) -> Result:
	var acquired := _acquire()
	if acquired.code != OK:
		return _failure(acquired.code, acquired.message)
	var lease: ProfileLock.Lease = acquired.lease
	var resolved := Recovery.new().resolve_conflict(primary_path, profile_id, generation, selected_slot, lease, backup_path, filesystem)
	var release := _finish(lease, acquired)
	if not release.ok:
		return _failure(release.code, release.message)
	if not resolved.ok:
		return _failure(resolved.code, resolved.message)
	_remember(resolved)
	return _from_recovery(resolved)

## ProfileStore uses the active temp for its next write. Move invalid evidence
## out first without decoding, resizing or replacing another retained file.
func _preserve_invalid_temp(recovery: Recovery.Result, lease: ProfileLock.Lease) -> Result:
	if not lease.is_valid():
		return _failure(Lock.LEASE_LOST, "profile lease changed before publication")
	var result := _result(true, OK, "ready to publish")
	for entry in recovery.slots:
		if entry["slot"] != Recovery.TEMP or entry["valid"] or entry["read_code"] == Store.NOT_FOUND:
			continue
		var path: String = entry["path"]
		var destination := path + ".corrupt-" + Crypto.new().generate_random_bytes(16).hex_encode()
		if FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(destination) or DirAccess.rename_absolute(path, destination) != 0:
			return _failure(Recovery.QUARANTINE_FAILED, "could not preserve incomplete profile snapshot; publication refused")
		result.quarantined_paths.append(destination)
	return result


func _acquire() -> ProfileLock.Result:
	var fs_ok: bool = filesystem is Recovery.FileSystem
	if not fs_ok:
		var result := ProfileLock.Result.new()
		result.code = Store.INVALID_SCHEMA
		result.message = "profile session filesystem must extend SnapshotRecovery.FileSystem"
		return result
	var path_error := Store.path_pair_error(primary_path, backup_path, Recovery.RESERVED_SUFFIXES)
	if not path_error.is_empty():
		var result := ProfileLock.Result.new()
		result.code = Store.INVALID_SCHEMA
		result.message = path_error
		return result
	return Lock.acquire(primary_path, profile_id, session_id, verifier)

func _finish(lease: ProfileLock.Lease, acquired: ProfileLock.Result) -> Result:
	var released := lease.release()
	if released.ok:
		return _result(true, OK, released.message)
	# A failed release may leave an owned lock behind. It must never become an
	# implicit stale reclamation opportunity in this process.
	acquired.code = released["code"]
	return _failure(released["code"], released["message"])

func _compare_baseline(recovery: Recovery.Result) -> Result:
	if recovery.generation != baseline_generation:
		return _failure(STALE_WRITER, "another writer advanced generation %d to %d; reload before saving" % [baseline_generation, recovery.generation])
	var text := Store.serialize_profile(recovery.profile).message
	if text != baseline_text:
		return _failure(CONFLICT, "generation %d changed since load; read-only until explicit reload or conflict resolution" % baseline_generation)
	return _result(true, OK, "baseline unchanged")

func _remember(recovery: Recovery.Result) -> void:
	baseline_generation = recovery.generation
	baseline_text = Store.serialize_profile(recovery.profile).message

func _remember_profile(profile: Dictionary) -> void:
	baseline_generation = int(profile["generation"])
	baseline_text = Store.serialize_profile(profile).message

func _from_recovery(recovery: Recovery.Result) -> Result:
	var result := Result.new()
	result.ok = recovery.ok
	result.code = recovery.code
	result.message = recovery.message
	result.profile = recovery.profile
	result.generation = recovery.generation
	result.selected_slot = recovery.selected_slot
	result.recovered = recovery.selected_slot != Recovery.PRIMARY
	result.migrated = _selected_was_v1(recovery)
	result.promoted = recovery.promoted
	result.writable = recovery.writable
	result.read_only = recovery.read_only or not recovery.writable
	result.conflicts = recovery.conflicts
	result.slots = recovery.slots
	result.quarantined_paths = recovery.quarantined_paths
	return result

func _selected_was_v1(recovery: Recovery.Result) -> bool:
	for entry in recovery.slots:
		if str(entry.get("slot", "")) != recovery.selected_slot:
			continue
		var parsed: Variant = JSON.parse_string(str(entry.get("text", "")))
		return parsed is Dictionary and parsed.get("schema_version") == 1
	return false

func _copy_failure(recovery: Recovery.Result, read_only: bool) -> Result:
	var result := _from_recovery(recovery)
	result.read_only = read_only
	result.code = recovery.code
	result.message = recovery.message
	result.conflicts = recovery.conflicts
	result.slots = recovery.slots
	result.quarantined_paths = recovery.quarantined_paths
	return result

func _result(ok: bool, code: String, message: String) -> Result:
	var result := Result.new()
	result.ok = ok
	result.code = code
	result.message = message
	return result

func _failure(code: String, message: String) -> Result:
	var result := _result(false, code, message)
	result.read_only = code in [CONTESTED, READ_ONLY, STALE_WRITER, CONFLICT, Recovery.IDENTITY_MISMATCH, Recovery.NO_VALID_SNAPSHOT, Recovery.SLOT_UNREADABLE]
	return result
