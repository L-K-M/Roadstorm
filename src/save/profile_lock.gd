class_name ProfileLock
## Atomic per-profile lock directory with fail-closed stale reclamation.
##
## No platform-specific death detector is assumed. A caller may inject a
## verifier returning alive, dead, unknown, reused or invalid. Only dead permits
## reclamation, and the moved directory's owner token is rechecked before removal.

const Store = preload("res://src/save/profile_store.gd")
const OWNER_FILE := "owner.json"
const MAX_OWNER_BYTES := 4096
const OK := "ok"
const CONTESTED := "contested"
const INVALID_OWNER := "invalid_owner"
const STALE_NOT_VERIFIED := "stale_not_verified"
const RECLAIM_FAILED := "reclaim_failed"
const LEASE_LOST := "lease_lost"
const RELEASE_FAILED := "release_failed"
const INVALID_ARGUMENT := "invalid_argument"

class Lease extends RefCounted:
	var ok := false
	var code := ""
	var path := ""
	var token := ""
	var identity := ""
	var message := ""

	func _init(lock_path := "", owner_token := "", profile_identity := "") -> void:
		path = lock_path
		token = owner_token
		identity = profile_identity
		ok = not token.is_empty()

	func is_valid() -> bool:
		if not ok:
			return false
		var owner := ProfileLock._read_owner(path)
		return owner.get("ok", false) and owner.get("record", {}).get("token") == token

	func release() -> Dictionary:
		if not ok:
			return ProfileLock._result(false, RELEASE_FAILED, "lease is not held")
		if not is_valid():
			ok = false
			return ProfileLock._result(false, LEASE_LOST, "owner record changed; lock retained")
		# Remove only our record, then remove the directory only if empty. A
		# concurrent reclaimer can race the rename but cannot delete a new owner.
		if DirAccess.remove_absolute(path.path_join(OWNER_FILE)) != 0:
			return ProfileLock._result(false, RELEASE_FAILED, "could not remove owner record; lock retained")
		var directory := DirAccess.remove_absolute(path)
		if directory != 0 and DirAccess.dir_exists_absolute(path):
			return ProfileLock._result(false, RELEASE_FAILED, "owner record removed but nonempty lock retained")
		ok = false
		return ProfileLock._result(true, OK, "released")

class Result extends RefCounted:
	var lease: Lease
	var code := ""
	var message := ""

	func _init() -> void:
		lease = Lease.new()

static func lock_path_for(primary_path: String) -> String:
	return primary_path + ".lock"

## identity is the schema profile_id. session_id should identify one game
## session. Without a verifier an existing lock is never reclaimed.
static func acquire(primary_path: String, identity: String, session_id := "", verifier: Callable = Callable(), pid_override := 0) -> Result:
	var result := Result.new()
	if primary_path.is_empty() or not RegEx.create_from_string(Store.ID_PATTERN).search(identity):
		result.code = INVALID_ARGUMENT
		result.message = "nonempty primary path and valid profile identity required"
		return result
	var path := lock_path_for(primary_path)
	var token := _random_token()
	var record := {
		"version": 1, "token": token, "profile_id": identity,
		"session_id": session_id, "pid": pid_override if pid_override > 0 else OS.get_process_id(),
	}
	var parent := DirAccess.open(primary_path.get_base_dir())
	if parent == null:
		result.code = RECLAIM_FAILED
		result.message = "profile parent directory is unavailable"
		return result
	# Non-recursive make_dir is the atomic create-if-absent operation.
	# make_dir_recursive_absolute reports success for existing directories.
	var created := parent.make_dir(path.get_file())
	if created == 0:
		if not _write_owner(path, record):
			DirAccess.remove_absolute(path.path_join(OWNER_FILE))
			DirAccess.remove_absolute(path)
			result.code = RECLAIM_FAILED
			result.message = "new lock owner record could not be written"
			return result
		result.code = OK
		result.lease = Lease.new(path, token, identity)
		return result
	if not DirAccess.dir_exists_absolute(path):
		result.code = RECLAIM_FAILED
		result.message = "lock path exists but is not a directory; retained"
		return result
	var owner := _read_owner(path)
	if not owner.get("ok", false):
		result.code = INVALID_OWNER
		result.message = "unreadable or malformed lock owner; read-only refusal"
		return result
	var old: Dictionary = owner["record"]
	if str(old.get("profile_id", "")) != identity:
		result.code = CONTESTED
		result.message = "lock belongs to another profile identity"
		return result
	if verifier.is_valid():
		var verdict: Variant = verifier.call(old)
		if verdict is String and verdict == "dead":
			var reclaimed := _reclaim(primary_path, str(old.get("token", "")), identity, session_id, pid_override)
			result.code = reclaimed["code"]
			result.message = reclaimed["message"]
			if reclaimed.has("lease"):
				result.lease = reclaimed["lease"]
			return result
	result.code = CONTESTED
	result.message = "lock owner is alive, unknown, reused, invalid, or unverified; read-only refusal"
	return result

static func _reclaim(primary_path: String, old_token: String, identity: String, session_id: String, pid_override: int) -> Dictionary:
	if old_token.is_empty():
		return _result(false, STALE_NOT_VERIFIED, "missing owner token")
	var path := lock_path_for(primary_path)
	var guard := path + ".reclaiming"
	var parent := DirAccess.open(primary_path.get_base_dir())
	if parent == null or parent.make_dir(guard.get_file()) != 0:
		return _result(false, CONTESTED, "another stale lock operation owns the reclaim guard")
	var current := _read_owner(path)
	var outcome: Dictionary
	if not current.get("ok", false) or current["record"].get("token") != old_token:
		outcome = _result(false, STALE_NOT_VERIFIED, "lock owner changed during verification")
	else:
		outcome = _replace_verified_owner(primary_path, path, old_token, identity, session_id, pid_override)
	DirAccess.remove_absolute(guard)
	return outcome


static func _replace_verified_owner(primary_path: String, path: String, old_token: String, identity: String, session_id: String, pid_override: int) -> Dictionary:
	var tomb := path + ".stale-" + _random_token()
	if DirAccess.rename_absolute(path, tomb) != 0:
		return _result(false, RECLAIM_FAILED, "stale lock rename failed; retained")
	var moved := _read_owner(tomb)
	if not moved.get("ok", false) or moved["record"].get("token") != old_token or moved["record"].get("profile_id") != identity:
		# Never delete a replacement owner. Restore only into an empty path.
		if not DirAccess.dir_exists_absolute(path):
			DirAccess.rename_absolute(tomb, path)
		return _result(false, STALE_NOT_VERIFIED, "lock changed during reclaim; replacement retained")
	var fresh := acquire(primary_path, identity, session_id, Callable(), pid_override)
	if DirAccess.remove_absolute(tomb.path_join(OWNER_FILE)) != 0 or DirAccess.remove_absolute(tomb) != 0:
		# Keep the new lease held. Releasing it would open an unprotected
		# path while retained stale evidence still needs operator attention.
		return {"ok": false, "code": RECLAIM_FAILED, "message": "verified stale record could not be removed; new lease held and evidence retained", "lease": fresh.lease}
	return {"ok": true, "code": OK, "message": "verified stale lock reclaimed", "lease": fresh.lease} if fresh.code == OK else _result(false, fresh.code, fresh.message)

static func _read_owner(path: String) -> Dictionary:
	var file := FileAccess.open(path.path_join(OWNER_FILE), FileAccess.READ)
	if file == null or file.get_length() > MAX_OWNER_BYTES:
		if file != null:
			file.close()
		return {"ok": false}
	var text := file.get_as_text()
	file.close()
	if text.to_utf8_buffer().size() > MAX_OWNER_BYTES:
		return {"ok": false}
	var keys := RegEx.create_from_string("(^|[^\\\\])\"((?:\\\\.|[^\"\\\\])*)\"\\s*:").search_all(text)
	var seen := {}
	for match in keys:
		var key := match.get_string(2)
		if seen.has(key):
			return {"ok": false}
		seen[key] = true
	var parser := JSON.new()
	if parser.parse(text) != 0:
		return {"ok": false}
	var parsed: Variant = parser.data
	if not parsed is Dictionary:
		return {"ok": false}
	var record: Dictionary = parsed
	if record.size() != 5 or not (record.get("version") is int or record.get("version") is float) or float(record["version"]) != 1.0:
		return {"ok": false}
	for key in ["token", "profile_id", "session_id"]:
		if not record.get(key) is String:
			return {"ok": false}
	if record["token"].length() != 32 or not record["token"].is_valid_hex_number(false):
		return {"ok": false}
	if not RegEx.create_from_string(Store.ID_PATTERN).search(record["profile_id"]):
		return {"ok": false}
	if not (record["pid"] is int or record["pid"] is float) or float(record["pid"]) != floor(float(record["pid"])) or float(record["pid"]) < 1:
		return {"ok": false}
	return {"ok": true, "record": record}

static func _write_owner(path: String, record: Dictionary) -> bool:
	var file := FileAccess.open(path.path_join(OWNER_FILE), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(record, "\t") + "\n")
	file.flush()
	var failed := file.get_error() != 0
	file.close()
	return not failed

static func _random_token() -> String:
	var bytes := PackedByteArray()
	for _index in range(16):
		bytes.append(randi() % 256)
	return bytes.hex_encode()

static func _result(ok: bool, code: String, message: String) -> Dictionary:
	return {"ok": ok, "code": code, "message": message}
