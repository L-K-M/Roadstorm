class_name TimeAttackGhostStore
extends RefCounted
## Bounded content-addressed persistence for verified Time Attack ghosts.
##
## This store owns ghost blobs only. It never reads or writes a profile. A
## successful call returns a ProfileSchemaV2 ghost_index entry that RaceWorld
## may publish later through ProfileSession. Blob publication is intentionally
## independent of that profile transaction: a later profile failure preserves
## the immutable blob for a retry.

const Ghost := preload("res://src/modes/time_attack_ghost.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const ROOT_PATH := "user://ghosts/"
const BLOB_SUFFIX := ".ghost"
const DIGEST_PATTERN := "^[0-9a-f]{64}$"
const BLOB_PATH_PATTERN := "^user://ghosts/[0-9a-f]{64}\\.ghost$"
const LOCK_WAIT_MS := 5_000
const LOCK_POLL_MS := 10

const CODE_OK := "ok"
const INVALID_ARGUMENT := "invalid_argument"
const BAD_GHOST := "bad_ghost"
const CHECKSUM_MISMATCH := "checksum_mismatch"
const IDENTITY_MISMATCH := "identity_mismatch"
const ENTRY_MISMATCH := "entry_mismatch"
const INCOMPATIBLE_ENTRY := "incompatible_entry"
const NOT_FOUND := "not_found"
const FILE_TOO_LARGE := "file_too_large"
const READ_FAILED := "read_failed"
const WRITE_FAILED := "write_failed"
const BUSY := "busy"

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var path := ""
	var sha256 := ""
	var identity_sha256 := ""
	var duration_ms := 0
	var ghost_index: Dictionary = {}
	var bytes := PackedByteArray()
	var record: Dictionary = {}


## Real filesystem seam. All paths passed by TimeAttackGhostStore are derived
## from a validated digest, never supplied by a caller. The injection point is
## for focused failure tests and delegates to the same real operations.
class FileSystem extends RefCounted:
	var injected_failure_stage := ""

	func read_bounded(p_path: String, p_max_bytes: int) -> Dictionary:
		var file := FileAccess.open(p_path, FileAccess.READ)
		if file == null:
			var open_error := FileAccess.get_open_error()
			if open_error == ERR_FILE_NOT_FOUND:
				return {"code": NOT_FOUND, "bytes": PackedByteArray()}
			return {"code": READ_FAILED, "bytes": PackedByteArray(), "error": open_error}
		var length := file.get_length()
		var length_error := file.get_error()
		if length_error != OK:
			file.close()
			return {"code": READ_FAILED, "bytes": PackedByteArray(), "error": length_error}
		if length > p_max_bytes:
			file.close()
			return {"code": FILE_TOO_LARGE, "bytes": PackedByteArray(), "length": length}
		var bytes := file.get_buffer(length)
		var read_error := file.get_error()
		var current_length := file.get_length()
		file.close()
		if current_length > p_max_bytes:
			return {"code": FILE_TOO_LARGE, "bytes": PackedByteArray(), "length": current_length}
		if read_error != OK or bytes.size() != length or current_length != length:
			return {"code": READ_FAILED, "bytes": PackedByteArray(), "error": read_error}
		return {"code": CODE_OK, "bytes": bytes, "length": bytes.size()}

	## Publish without replacing an existing path. A same-directory lock
	## serializes cooperating writers; a unique staging file is closed before
	## the atomic rename. Existing blobs are never removed or overwritten.
	func publish(p_path: String, p_bytes: PackedByteArray) -> Dictionary:
		if injected_failure_stage == "before_lock":
			return _failure(WRITE_FAILED, "injected failure before lock acquisition")
		var absolute_path := ProjectSettings.globalize_path(p_path)
		var directory := absolute_path.get_base_dir()
		var make_error := DirAccess.make_dir_recursive_absolute(directory)
		if make_error != OK:
			return _failure(WRITE_FAILED, "could not create ghost directory (%s)" % error_string(make_error))
		var lock_path := directory.path_join(absolute_path.get_file() + ".lock")
		var waited := 0
		while DirAccess.make_dir_absolute(lock_path) != OK:
			if FileAccess.file_exists(p_path):
				return {"code": "already_exists", "path": p_path}
			if waited >= LOCK_WAIT_MS:
				return _failure(BUSY, "ghost publication lock remained busy for %d ms" % LOCK_WAIT_MS)
			OS.delay_msec(LOCK_POLL_MS)
			waited += LOCK_POLL_MS
		var publish_result := _publish_locked(p_path, absolute_path, directory, p_bytes)
		var release_error := DirAccess.remove_absolute(lock_path)
		if release_error != OK and publish_result["code"] == "published":
			return _failure(WRITE_FAILED, "ghost published but its private lock could not be removed; retry will verify the blob")
		return publish_result

	func _publish_locked(p_path: String, p_absolute_path: String, p_directory: String, p_bytes: PackedByteArray) -> Dictionary:
		if FileAccess.file_exists(p_path):
			return {"code": "already_exists", "path": p_path}
		if injected_failure_stage == "before_stage":
			return _failure(WRITE_FAILED, "injected failure before staging")
		var random_name := Crypto.new().generate_random_bytes(16).hex_encode()
		var staging_path := p_directory.path_join(".%s.stage-%s" % [p_absolute_path.get_file(), random_name])
		if injected_failure_stage == "stage_open":
			return _failure(WRITE_FAILED, "injected staging open failure")
		var file := FileAccess.open(staging_path, FileAccess.WRITE)
		if file == null:
			return _failure(WRITE_FAILED, "could not create private ghost staging file (%s)" % error_string(FileAccess.get_open_error()))
		file.store_buffer(p_bytes)
		if file.get_error() != OK:
			file.close()
			_remove_staging(staging_path)
			return _failure(WRITE_FAILED, "could not write ghost staging file")
		if injected_failure_stage == "stage_flush":
			file.close()
			_remove_staging(staging_path)
			return _failure(WRITE_FAILED, "injected staging flush failure")
		file.flush()
		if file.get_error() != OK:
			file.close()
			_remove_staging(staging_path)
			return _failure(WRITE_FAILED, "could not flush ghost staging file")
		file.close()
		if file.get_error() != OK:
			_remove_staging(staging_path)
			return _failure(WRITE_FAILED, "could not close ghost staging file")
		if injected_failure_stage == "before_publish":
			_remove_staging(staging_path)
			return _failure(WRITE_FAILED, "injected failure before atomic publication")
		# A non-cooperating writer may have appeared after the locked check.
		# Refuse it rather than replacing unknown bytes.
		if FileAccess.file_exists(p_path):
			_remove_staging(staging_path)
			return {"code": "already_exists", "path": p_path}
		var rename_error := DirAccess.rename_absolute(staging_path, p_absolute_path)
		if rename_error != OK:
			_remove_staging(staging_path)
			return _failure(WRITE_FAILED, "atomic ghost publication failed (%s)" % error_string(rename_error))
		if injected_failure_stage == "after_publish":
			return _failure(WRITE_FAILED, "injected failure after immutable ghost publication")
		return {"code": "published", "path": p_path}

	func _remove_staging(p_path: String) -> void:
		# Only a uniquely named staging file created by this call is removed.
		if FileAccess.file_exists(p_path):
			DirAccess.remove_absolute(p_path)

	func _failure(p_code: String, p_message: String) -> Dictionary:
		return {"code": p_code, "error": p_message}


var filesystem: FileSystem


func _init(p_filesystem: Variant = null) -> void:
	if p_filesystem == null:
		filesystem = FileSystem.new()
	elif p_filesystem is FileSystem:
		filesystem = p_filesystem
	else:
		filesystem = null


## Verify and publish exact bytes under their SHA-256 content address. The
## returned entry is detached and compatible with ProfileSchemaV2.
func save(p_bytes: PackedByteArray, p_identity: Dictionary) -> Result:
	if filesystem == null:
		return _failure(INVALID_ARGUMENT, "ghost filesystem dependency is invalid")
	var checked := _verify_bytes(p_bytes, p_identity, "")
	if not checked.ok:
		return checked
	var entry := _entry_for(checked.record, checked.path)
	if not Schema._valid_ghosts({"candidate": entry}):
		return _failure(INCOMPATIBLE_ENTRY, "verified ghost cannot be represented by ProfileSchemaV2 ghost_index")
	var published: Dictionary = filesystem.publish(checked.path, p_bytes)
	if published["code"] not in ["published", "already_exists"]:
		return _failure(str(published["code"]), str(published.get("error", "ghost publication failed")))
	# Always read the published path back. This verifies retries, concurrent
	# identical publication and any bytes that appeared at the content address.
	return _load_verified_path(checked.path, checked.sha256, p_identity, {})


## Load by a 64-character lowercase SHA-256 reference or by an exact
## ProfileSchemaV2 ghost_index entry. No caller-supplied filesystem path is
## accepted. Entry metadata, path digest, content checksum and run identity
## must all agree before bytes are returned.
func load(p_reference: Variant, p_identity: Dictionary) -> Result:
	if filesystem == null:
		return _failure(INVALID_ARGUMENT, "ghost filesystem dependency is invalid")
	if not Ghost.valid_identity(p_identity):
		return _failure(INVALID_ARGUMENT, "current run identity is invalid")
	var expected_digest := ""
	var expected_entry: Dictionary = {}
	if p_reference is String:
		expected_digest = p_reference
		if not _valid_digest(expected_digest):
			return _failure(INVALID_ARGUMENT, "ghost reference must be 64 lowercase hexadecimal digits")
	elif p_reference is Dictionary:
		expected_entry = p_reference
		if not _exact_entry_keys(expected_entry):
			return _failure(INVALID_ARGUMENT, "ghost_index entry has invalid fields")
		var path := str(expected_entry.get("path", ""))
		var matched := RegEx.create_from_string(BLOB_PATH_PATTERN).search(path)
		if matched == null:
			return _failure(INVALID_ARGUMENT, "ghost entry path is not a content-addressed user://ghosts/ path")
		expected_digest = path.get_file().trim_suffix(BLOB_SUFFIX)
	else:
		return _failure(INVALID_ARGUMENT, "ghost reference must be a digest string or ghost_index entry")
	var path := ROOT_PATH + expected_digest + BLOB_SUFFIX
	return _load_verified_path(path, expected_digest, p_identity, expected_entry)


func _load_verified_path(p_path: String, p_expected_digest: String, p_identity: Dictionary, p_expected_entry: Dictionary) -> Result:
	var read_result: Dictionary = filesystem.read_bounded(p_path, Ghost.MAX_SERIALIZED_BYTES)
	if read_result["code"] == NOT_FOUND:
		return _failure(NOT_FOUND, "verified ghost blob is absent")
	if read_result["code"] == FILE_TOO_LARGE:
		return _failure(FILE_TOO_LARGE, "ghost blob exceeds %d bytes" % Ghost.MAX_SERIALIZED_BYTES)
	if read_result["code"] != CODE_OK:
		return _failure(READ_FAILED, "ghost blob is unreadable (%s)" % str(read_result.get("error", "read failed")))
	var checked := _verify_bytes(read_result["bytes"], p_identity, p_expected_digest)
	if not checked.ok:
		return checked
	var entry := _entry_for(checked.record, checked.path)
	if not p_expected_entry.is_empty() and p_expected_entry != entry:
		return _failure(ENTRY_MISMATCH, "ghost_index metadata does not match the verified blob")
	checked.ghost_index = entry
	checked.duration_ms = int(entry["duration_ms"])
	return checked


func _verify_bytes(p_bytes: PackedByteArray, p_identity: Dictionary, p_expected_digest: String) -> Result:
	if typeof(p_bytes) != TYPE_PACKED_BYTE_ARRAY:
		return _failure(INVALID_ARGUMENT, "ghost content must be a PackedByteArray")
	if not Ghost.valid_identity(p_identity):
		return _failure(INVALID_ARGUMENT, "current run identity is invalid")
	var decoded := Ghost.deserialize(p_bytes)
	if not bool(decoded.get("ok", false)):
		return _failure(BAD_GHOST, "%s: %s" % [str(decoded.get("code_name", "invalid_ghost")), str(decoded.get("error", "ghost verification failed"))])
	var record: Dictionary = decoded["record"]
	# The codec verifies the body hash stored in the trailer. The file address
	# covers the whole published blob, including that verified trailer.
	var actual_digest := Ghost.content_digest(p_bytes)
	if not p_expected_digest.is_empty() and actual_digest != p_expected_digest:
		return _failure(CHECKSUM_MISMATCH, "ghost content digest does not match its content-addressed path")
	if record["identity"] != p_identity:
		return _failure(IDENTITY_MISMATCH, "ghost identity does not match the current run dependency")
	if str(record["identity_sha256"]) != Ghost.identity_digest(p_identity):
		return _failure(IDENTITY_MISMATCH, "ghost identity checksum does not match the current run dependency")
	var result := Result.new()
	result.ok = true
	result.code = CODE_OK
	result.message = "verified ghost"
	result.path = ROOT_PATH + actual_digest + BLOB_SUFFIX
	result.sha256 = actual_digest
	result.identity_sha256 = str(record["identity_sha256"])
	result.bytes = p_bytes.duplicate()
	result.record = record.duplicate(true)
	return result


func _entry_for(p_record: Dictionary, p_path: String) -> Dictionary:
	var identity: Dictionary = p_record["identity"]
	var samples: Array = p_record["samples"]
	var first: Dictionary = samples[0]
	var last: Dictionary = samples[samples.size() - 1]
	var duration_us := int(last["time_us"]) - int(first["time_us"])
	var duration_ms := (duration_us + 500) / 1_000
	return {
		"path": p_path,
		"course_id": str(identity["course_id"]),
		"car_id": str(identity["car_id"]),
		"configuration_hash": str(identity["configuration_hash"]),
		"assists": str(identity["assists"]),
		"duration_ms": duration_ms,
	}


func _valid_digest(p_value: String) -> bool:
	return RegEx.create_from_string(DIGEST_PATTERN).search(p_value) != null


func _exact_entry_keys(p_entry: Dictionary) -> bool:
	if p_entry.size() != Schema.GHOST_KEYS.size():
		return false
	for key in Schema.GHOST_KEYS:
		if not p_entry.has(key):
			return false
	return true


func _failure(p_code: String, p_message: String) -> Result:
	var result := Result.new()
	result.code = p_code
	result.message = p_message
	return result
