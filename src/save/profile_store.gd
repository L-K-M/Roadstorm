class_name ProfileStore
extends RefCounted
## Bounded one-writer profile persistence (M6.4/J28).
##
## Existing load/save signatures are preserved. On-disk writes are v2; v1 is
## accepted only as a deterministic migration input. Locking and multi-slot
## generation recovery belong to J40; reward transactions belong to J45.

const Schema = preload("res://src/save/profile_schema_v2.gd")
const SCHEMA_VERSION := Schema.SCHEMA_VERSION
const SCHEMA_ID := Schema.SCHEMA_ID
const MAX_TEXT_LENGTH := Schema.MAX_FILE_BYTES
const MAX_GENERATION := Schema.MAX_SAFE_INT
const ID_PATTERN := Schema.ID_PATTERN

const OK := "ok"
const NOT_FOUND := "not_found"
const INVALID_JSON := "invalid_json"
const INVALID_SCHEMA := "invalid_schema"
const UNSUPPORTED_VERSION := "unsupported_version"
const CHECKSUM_MISMATCH := "checksum_mismatch"
const GENERATION_REGRESSION := "generation_regression"
const PRIMARY_CORRUPT := "primary_corrupt"
const RECOVERY_FAILED := "recovery_failed"
const QUARANTINE_FAILED := "quarantine_failed"
const WRITE_FAILED := "write_failed"
const READ_FAILED := "read_failed"
const FILE_TOO_LARGE := "file_too_large"
const CONFLICT := "conflict"
const IDENTITY_MISMATCH := "identity_mismatch"
## Same-directory working name that write_bundle() creates and deletes beside
## both the primary and the backup.
const STAGING_SUFFIX := ".tmp"


class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var profile: Dictionary = {}
	var recovered := false
	var migrated := false
	var quarantined_paths: Array[String] = []


class FileSystem extends RefCounted:
	## Narrow real-filesystem seam. No default path, retry or hidden fallback.
	func read_file(path: String) -> Dictionary:
		if not FileAccess.file_exists(path):
			return {"code": NOT_FOUND, "text": ""}
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			return {"code": READ_FAILED, "text": ""}
		if file.get_length() > MAX_TEXT_LENGTH:
			file.close()
			return {"code": FILE_TOO_LARGE, "text": ""}
		var text := file.get_as_text()
		file.close()
		return {"code": OK, "text": text}

	func write_bundle(primary_path: String, backup_path: String, new_text: String, old_text: String, injected_failure_stage := "") -> Error:
		# Same-directory temporary files; backup closes before primary rename.
		# This is atomic publication, not a power-loss durability guarantee.
		var primary_tmp := primary_path + ".tmp"
		var backup_tmp := backup_path + ".tmp"
		_remove_if_present(primary_tmp)
		_remove_if_present(backup_tmp)
		if not old_text.is_empty():
			if _write_temp(backup_tmp, old_text, "backup", injected_failure_stage) != 0:
				_remove_if_present(primary_tmp)
				_remove_if_present(backup_tmp)
				return ERR_CANT_CREATE
			if injected_failure_stage == "backup_rename":
				_remove_if_present(primary_tmp)
				_remove_if_present(backup_tmp)
				return ERR_CANT_CREATE
			var backup_dir := DirAccess.open(backup_path.get_base_dir())
			if backup_dir == null or backup_dir.rename(backup_tmp, backup_path) != 0:
				_remove_if_present(primary_tmp)
				_remove_if_present(backup_tmp)
				return ERR_CANT_CREATE
		var primary_created := _write_temp(primary_tmp, new_text, "primary", injected_failure_stage)
		if primary_created != 0:
			_remove_if_present(backup_tmp)
			_remove_if_present(primary_tmp)
			return primary_created
		if injected_failure_stage == "primary_rename":
			_remove_if_present(primary_tmp)
			return ERR_CANT_CREATE
		var primary_dir := DirAccess.open(primary_path.get_base_dir())
		if primary_dir == null or primary_dir.rename(primary_tmp, primary_path) != 0:
			_remove_if_present(primary_tmp)
			return ERR_CANT_CREATE
		return 0

	func _write_temp(path: String, text: String, prefix: String, injected: String) -> Error:
		if injected == prefix + "_temp_write":
			return ERR_CANT_CREATE
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return ERR_CANT_CREATE
		file.store_string(text)
		if file.get_error() != 0:
			file.close()
			return ERR_CANT_CREATE
		if injected == prefix + "_flush":
			file.close()
			return ERR_CANT_CREATE
		file.flush()
		if file.get_error() != 0:
			file.close()
			return ERR_CANT_CREATE
		if injected == prefix + "_close":
			file.close()
			return ERR_CANT_CREATE
		file.close()
		if file.get_error() != 0:
			return ERR_CANT_CREATE
		return 0

	func _remove_if_present(path: String) -> void:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


static func validate_profile(value: Variant) -> Result:
	var migrated: bool = value is Dictionary and value.get("schema_version") == 1
	var checked: Schema.Result = Schema.migrate_v1(value) if migrated else Schema.validate(value)
	var result := Result.new()
	result.ok = checked.ok
	result.code = checked.code
	result.message = checked.message
	result.profile = checked.profile
	result.migrated = checked.migrated
	return result


static func serialize_profile(value: Variant) -> Result:
	# Serialization seals caller-mutated candidates. Disk parsing and direct
	# validate_profile() remain integrity-checked and refuse stale checksums.
	var was_migrated: bool = value is Dictionary and value.get("schema_version") == 1
	var candidate: Schema.Result
	if value is Dictionary and value.get("schema_version") == SCHEMA_VERSION:
		var body := (value as Dictionary).duplicate(true)
		body["checksum"] = ""
		candidate = Schema.seal(body)
	else:
		candidate = Schema.migrate_v1(value)
	if not candidate.ok:
		return _failure(Result.new(), candidate.code, candidate.message)
	var encoded := JSON.stringify(candidate.profile, "", true, true) + "\n"
	if encoded.to_utf8_buffer().size() > MAX_TEXT_LENGTH:
		return _failure(Result.new(), FILE_TOO_LARGE, "serialized profile exceeds %d bytes" % MAX_TEXT_LENGTH)
	var result := Result.new()
	result.ok = true
	result.profile = candidate.profile
	result.migrated = was_migrated
	result.message = encoded
	return result


static func parse_profile(text: String) -> Result:
	var result := Result.new()
	if text.length() > MAX_TEXT_LENGTH or text.to_utf8_buffer().size() > MAX_TEXT_LENGTH:
		return _failure(result, FILE_TOO_LARGE, "profile text exceeds %d bytes" % MAX_TEXT_LENGTH)
	var parser := _StrictJson.new()
	var parsed: Variant = parser.parse(text)
	if not parser.ok:
		return _failure(result, INVALID_JSON, "invalid JSON at character %d: %s" % [parser.error_offset, parser.error])
	return validate_profile(parsed)


func load(primary_path: String, backup_path: String, filesystem: Variant = null) -> Result:
	var fs: Variant = filesystem if filesystem != null else FileSystem.new()
	if not _valid_seam(fs):
		return _failure(Result.new(), INVALID_SCHEMA, "filesystem seam must provide read_file() and write_bundle()")
	var primary: Dictionary = fs.read_file(primary_path)
	if primary["code"] == OK or primary["code"] == FILE_TOO_LARGE:
		var checked := _parse_read(primary)
		if checked.ok:
			return checked
		var backup: Dictionary = fs.read_file(backup_path)
		if backup["code"] == OK:
			var recovered := parse_profile(backup["text"])
			if recovered.ok:
				recovered.recovered = true
				recovered.message = "primary invalid (%s); recovered valid backup; save requires explicit recovery acceptance" % checked.message
				return recovered
			return _failure(recovered, RECOVERY_FAILED, "primary invalid (%s); backup invalid (%s)" % [checked.message, recovered.message])
		if backup["code"] == NOT_FOUND:
			return _failure(checked, RECOVERY_FAILED, "primary invalid (%s); no backup available; create a new profile only by explicitly quarantining the old bytes" % checked.message)
		return _failure(checked, RECOVERY_FAILED, "primary invalid (%s); backup read failed" % checked.message)
	if primary["code"] == NOT_FOUND:
		var backup: Dictionary = fs.read_file(backup_path)
		if backup["code"] == OK:
			var recovered := parse_profile(backup["text"])
			if recovered.ok:
				recovered.recovered = true
				recovered.message = "primary absent; recovered valid backup; save requires explicit recovery acceptance"
				return recovered
			return _failure(recovered, RECOVERY_FAILED, "primary absent; backup invalid (%s)" % recovered.message)
		if backup["code"] == NOT_FOUND:
			return _failure(Result.new(), NOT_FOUND, "no primary or backup profile exists")
		return _failure(Result.new(), READ_FAILED, "backup read failed")
	return _failure(Result.new(), READ_FAILED, "primary read failed")


## Explicit last-resort path after a RECOVERY_FAILED load. Every existing
## primary/backup byte is renamed, never deleted. Refuses valid backups: those
## must use the normal recovered-profile save path instead.
func create_new_profile_after_quarantine(new_profile: Variant, primary_path: String, backup_path: String, filesystem: Variant = null) -> Result:
	var checked := serialize_profile(new_profile)
	if not checked.ok:
		return checked
	var path_error := path_pair_error(primary_path, backup_path)
	if not path_error.is_empty():
		return _failure(Result.new(), INVALID_SCHEMA, path_error)
	var fs: Variant = filesystem if filesystem != null else FileSystem.new()
	if not _valid_seam(fs):
		return _failure(Result.new(), INVALID_SCHEMA, "filesystem seam must provide read_file() and write_bundle()")
	var loader := ProfileStore.new()
	var existing := loader.load(primary_path, backup_path, fs)
	if existing.code != RECOVERY_FAILED:
		return _failure(Result.new(), PRIMARY_CORRUPT, "quarantine fallback requires an explicitly observed corrupt-no-backup state, got %s" % existing.code)
	var primary: Dictionary = fs.read_file(primary_path)
	var backup: Dictionary = fs.read_file(backup_path)
	if backup["code"] == OK:
		var readable_backup := parse_profile(backup["text"])
		if readable_backup.ok:
			return _failure(Result.new(), PRIMARY_CORRUPT, "refusing to quarantine a valid backup; use normal recovery")
	if backup["code"] not in [NOT_FOUND, OK, FILE_TOO_LARGE]:
		return _failure(Result.new(), READ_FAILED, "cannot safely inspect backup")
	var staging_refusal := _staging_refusal(fs, primary_path, backup_path, checked.profile, {})
	if staging_refusal != null:
		return staging_refusal
	var paths := [primary_path, backup_path]
	var moved: Array[Dictionary] = []
	for index in range(paths.size()):
		var path: String = paths[index]
		var read_result: Dictionary = primary if index == 0 else backup
		if read_result["code"] == NOT_FOUND:
			continue
		var destination := _quarantine_path(path, read_result, fs)
		if destination.is_empty():
			return _rollback_quarantine(moved)
		var dir := DirAccess.open(path.get_base_dir())
		if dir == null or dir.rename(path, destination) != 0:
			return _rollback_quarantine(moved)
		moved.append({"source": path, "destination": destination})
		checked.quarantined_paths.append(destination)
	var write_error: int = fs.write_bundle(primary_path, backup_path, checked.message, "")
	if write_error != 0:
		var rollback := _rollback_quarantine(moved)
		return _failure(Result.new(), WRITE_FAILED, "new profile publication failed after quarantine (%s); %s" % [error_string(write_error), rollback.message])
	checked.message = "created new profile generation %d; quarantined: %s" % [checked.profile["generation"], ", ".join(checked.quarantined_paths)]
	return checked


func _quarantine_path(path: String, read_result: Dictionary, _fs: Variant) -> String:
	var digest_source: String = str(read_result["text"]) if read_result["code"] == OK else path
	var digest := Schema.sha256_text(digest_source)
	var base := path + ".corrupt-" + digest.substr(0, 16)
	var candidate := base
	var index := 1
	while FileAccess.file_exists(candidate):
		candidate = base + "-" + str(index)
		index += 1
	return candidate


func _rollback_quarantine(moved: Array[Dictionary]) -> Result:
	# Reverse completed moves only. Never overwrite or delete a retained file.
	var restored := true
	for index in range(moved.size() - 1, -1, -1):
		var source: String = moved[index]["source"]
		var destination: String = moved[index]["destination"]
		if FileAccess.file_exists(source):
			restored = false
			continue
		if DirAccess.rename_absolute(destination, source) != 0:
			restored = false
	if restored:
		return _failure(Result.new(), QUARANTINE_FAILED, "quarantine/publication failed; old bytes restored")
	return _failure(Result.new(), QUARANTINE_FAILED, "quarantine/publication failed; inspect retained corrupt quarantine files beside the profile")



func save(profile: Variant, primary_path: String, backup_path: String, filesystem: Variant = null, accept_recovered_primary := false) -> Result:
	var checked := serialize_profile(profile)
	if not checked.ok:
		return checked
	var path_error := path_pair_error(primary_path, backup_path)
	if not path_error.is_empty():
		return _failure(Result.new(), INVALID_SCHEMA, path_error)
	var fs: Variant = filesystem if filesystem != null else FileSystem.new()
	if not _valid_seam(fs):
		return _failure(Result.new(), INVALID_SCHEMA, "filesystem seam must provide read_file() and write_bundle()")
	var primary: Dictionary = fs.read_file(primary_path)
	var old_text := ""
	# The valid profile this candidate supersedes; empty for a first save.
	var superseded: Dictionary = {}
	# Invalid or oversized backup bytes that rotation would otherwise destroy.
	var displace_backup := false
	if primary["code"] == OK or primary["code"] == FILE_TOO_LARGE:
		var existing := _parse_read(primary)
		if not existing.ok:
			if not accept_recovered_primary:
				return _failure(Result.new(), PRIMARY_CORRUPT, "refusing to replace invalid primary (%s); load and explicitly accept recovery" % existing.message)
			var backup: Dictionary = fs.read_file(backup_path)
			if backup["code"] != OK:
				return _failure(Result.new(), RECOVERY_FAILED, "explicit recovery requires a readable backup; corrupt-no-backup requires quarantine")
			var recovered := parse_profile(backup["text"])
			if not recovered.ok:
				return _failure(Result.new(), RECOVERY_FAILED, "explicit recovery backup invalid (%s)" % recovered.message)
			if int(checked.profile["generation"]) <= int(recovered.profile["generation"]):
				return _failure(Result.new(), GENERATION_REGRESSION, "generation %d must exceed recovered backup generation %d" % [checked.profile["generation"], recovered.profile["generation"]])
			superseded = recovered.profile
		if existing.ok:
			if existing.profile["profile_id"] != checked.profile["profile_id"]:
				return _failure(Result.new(), IDENTITY_MISMATCH, "saved primary belongs to profile %s; save refused" % existing.profile["profile_id"])
			if int(checked.profile["generation"]) <= int(existing.profile["generation"]):
				return _failure(Result.new(), GENERATION_REGRESSION, "generation %d must exceed saved generation %d" % [checked.profile["generation"], existing.profile["generation"]])
			# Rotation replaces the backup with this primary. Inspect it first.
			var backup_read: Dictionary = fs.read_file(backup_path)
			displace_backup = _is_invalid_evidence(backup_read)
			if not displace_backup:
				var backup_refusal := _replaceable_slot_refusal(backup_read, "backup", checked.profile, existing.profile)
				if backup_refusal != null:
					return backup_refusal
			old_text = primary["text"]
			superseded = existing.profile
	elif primary["code"] == NOT_FOUND:
		var backup: Dictionary = fs.read_file(backup_path)
		if backup["code"] == OK:
			var existing := parse_profile(backup["text"])
			if not existing.ok:
				return _failure(Result.new(), PRIMARY_CORRUPT, "refusing save with invalid backup and absent primary; use quarantine fallback")
			if int(checked.profile["generation"]) <= int(existing.profile["generation"]):
				return _failure(Result.new(), GENERATION_REGRESSION, "generation %d must exceed backup generation %d" % [checked.profile["generation"], existing.profile["generation"]])
			superseded = existing.profile
		elif backup["code"] != NOT_FOUND:
			return _failure(Result.new(), READ_FAILED, "backup read failed")
	else:
		return _failure(Result.new(), READ_FAILED, "primary read failed")
	# Callers that hold a lease still re-read the staging files here, because
	# their state can change after the caller's own recovery pass.
	var staging_refusal := _staging_refusal(fs, primary_path, backup_path, checked.profile, superseded)
	if staging_refusal != null:
		return staging_refusal
	var displaced := ""
	if displace_backup:
		displaced = _move_aside(backup_path)
		if displaced.is_empty():
			return _failure(Result.new(), QUARANTINE_FAILED, "could not move the invalid backup aside; save refused and its bytes kept")
	var write_error: int = fs.write_bundle(primary_path, backup_path, checked.message, old_text)
	if write_error != 0:
		# The moved bytes stay where they are. Renaming them back could replace
		# a backup that another program created meanwhile.
		var failed := _failure(Result.new(), WRITE_FAILED, "atomic write failed (%s); previous primary preserved" % error_string(write_error))
		if not displaced.is_empty():
			failed.message += "; invalid backup kept at " + displaced
			failed.quarantined_paths.append(displaced)
		return failed
	if not displaced.is_empty():
		checked.quarantined_paths.append(displaced)
	checked.message = "saved generation %d" % checked.profile["generation"]
	return checked


## Empty when the pair is usable. Each path plus each reserved suffix must name
## a distinct file, or one slot's staging could replace or delete another slot.
## Names are compared after simplify_path() and lowercasing, since the default
## macOS and Windows filesystems ignore case. Links and different spellings of
## one directory (for example user:// and its global path) are not detected.
static func path_pair_error(primary_path: String, backup_path: String, reserved_suffixes: Array = [STAGING_SUFFIX]) -> String:
	if primary_path.is_empty() or backup_path.is_empty():
		return "primary and backup paths must be nonempty"
	var suffixes: Array = [""]
	suffixes.append_array(reserved_suffixes)
	var seen := {}
	for path in [primary_path, backup_path]:
		for suffix in suffixes:
			var key: String = (path + suffix).simplify_path().to_lower()
			if seen.has(key):
				return "primary, backup and their working files must use distinct paths"
			seen[key] = true
	return ""


## write_bundle() deletes both staging files. The primary one may hold a complete
## interrupted save; an interrupted rotation leaves a copy of the primary in the
## backup one, which the superseded profile already contains.
static func _staging_refusal(fs: Variant, primary_path: String, backup_path: String, candidate: Dictionary, superseded: Dictionary) -> Result:
	for path in [primary_path + STAGING_SUFFIX, backup_path + STAGING_SUFFIX]:
		var refusal := _replaceable_slot_refusal(fs.read_file(path), "staging file " + path.get_file(), candidate, superseded)
		if refusal != null:
			return refusal
	return null


## True for a readable slot that is not a valid profile, or one over the size
## bound. Such bytes cannot be a newer generation, but they are still evidence.
## A failed read is not included: its content is unknown.
static func _is_invalid_evidence(read_result: Dictionary) -> bool:
	var code: String = read_result.get("code", "")
	if code == FILE_TOO_LARGE:
		return true
	return code == OK and not parse_profile(read_result["text"]).ok


## Renames path to a new unique sibling without reading it. Empty on failure.
static func _move_aside(path: String) -> String:
	for _attempt in range(8):
		var destination := path + ".corrupt-" + Crypto.new().generate_random_bytes(8).hex_encode()
		if FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(destination):
			continue
		return destination if DirAccess.rename_absolute(path, destination) == 0 else ""
	return ""


## Null when publication may replace or delete the slot: it is absent, an
## invalid leftover, or a valid copy of this identity that the superseded
## profile already contains. Unreadable or oversized bytes cannot be judged and
## a newer or different same-generation snapshot is not ours to discard.
static func _replaceable_slot_refusal(read_result: Dictionary, label: String, candidate: Dictionary, superseded: Dictionary) -> Result:
	var code: String = read_result.get("code", "")
	if code == NOT_FOUND:
		return null
	if code == FILE_TOO_LARGE:
		return _failure(Result.new(), FILE_TOO_LARGE, "%s exceeds %d bytes; save refused and its bytes kept" % [label, MAX_TEXT_LENGTH])
	if code != OK:
		return _failure(Result.new(), READ_FAILED, "%s could not be read (%s); save refused and its bytes kept" % [label, code])
	var retained := parse_profile(read_result["text"])
	if not retained.ok:
		return null
	if retained.profile["profile_id"] != candidate["profile_id"]:
		return _failure(Result.new(), IDENTITY_MISMATCH, "%s belongs to profile %s; save refused" % [label, retained.profile["profile_id"]])
	var generation := int(retained.profile["generation"])
	var baseline := int(superseded.get("generation", 0))
	if generation > baseline:
		return _failure(Result.new(), GENERATION_REGRESSION, "%s holds generation %d, newer than saved generation %d; recover it before saving" % [label, generation, baseline])
	if generation == baseline and serialize_profile(retained.profile).message != serialize_profile(superseded).message:
		return _failure(Result.new(), CONFLICT, "%s holds different data at generation %d; resolve the conflict before saving" % [label, generation])
	return null


static func _valid_seam(fs: Variant) -> bool:
	return fs is RefCounted and fs.has_method("read_file") and fs.has_method("write_bundle")


static func settings_error(value: Variant) -> String:
	return Schema._settings_error(value)


static func progress_error(value: Variant) -> String:
	return Schema._progress_error(value)


static func is_int(value: Variant) -> bool:
	return value is int


static func has_control(text: String) -> bool:
	return Schema._has_control(text)


static func _parse_read(read_result: Dictionary) -> Result:
	if read_result["code"] == FILE_TOO_LARGE:
		return _failure(Result.new(), FILE_TOO_LARGE, "profile file exceeds %d bytes" % MAX_TEXT_LENGTH)
	return parse_profile(read_result["text"])


static func _failure(result: Result, code: String, message: String) -> Result:
	result.ok = false
	result.code = code
	result.message = message
	result.profile = {}
	return result


## Small strict JSON decoder: rejects duplicate members at every depth and
## nonfinite numbers before Godot's permissive JSON parser can discard them.
class _StrictJson extends RefCounted:
	var ok := false
	var error := ""
	var error_offset := 0
	var text := ""
	var pos := 0

	func parse(source: String) -> Variant:
		text = source
		pos = 0
		error = ""
		ok = true
		var value: Variant = _value(0)
		if not ok:
			return null
		_whitespace()
		if pos != text.length():
			return _fail("trailing content")
		ok = true
		return value

	func _value(depth: int) -> Variant:
		if depth > 32:
			return _fail("nesting exceeds 32")
		_whitespace()
		if pos >= text.length():
			return _fail("expected value")
		var c := text[pos]
		if c == "{":
			return _object(depth + 1)
		if c == "[":
			return _array(depth + 1)
		if c == '"':
			var string: Variant = _string()
			return string if ok else null
		if text.substr(pos, 4) == "true":
			pos += 4
			return true
		if text.substr(pos, 5) == "false":
			pos += 5
			return false
		if text.substr(pos, 4) == "null":
			pos += 4
			return null
		return _number()

	func _object(depth: int) -> Variant:
		pos += 1
		var object := {}
		_whitespace()
		if _take("}"):
			return object
		while ok:
			_whitespace()
			if pos >= text.length() or text[pos] != '"':
				return _fail("expected object member name")
			var key: Variant = _string()
			if not ok:
				return null
			if object.has(key):
				return _fail("duplicate object member: " + key)
			_whitespace()
			if not _take(":"):
				return _fail("expected colon")
			object[key] = _value(depth)
			if not ok:
				return null
			_whitespace()
			if _take("}"):
				return object
			if not _take(","):
				return _fail("expected comma or closing brace")
		return null

	func _array(depth: int) -> Variant:
		pos += 1
		var array := []
		_whitespace()
		if _take("]"):
			return array
		while ok:
			array.append(_value(depth))
			if not ok:
				return null
			_whitespace()
			if _take("]"):
				return array
			if not _take(","):
				return _fail("expected comma or closing bracket")
		return null

	func _string() -> Variant:
		var start := pos
		pos += 1
		while pos < text.length():
			var code := text.unicode_at(pos)
			pos += 1
			if code == 34:
				var parsed = JSON.parse_string(text.substr(start, pos - start))
				if parsed is String:
					return parsed
				return _fail("invalid string escape")
			if code < 32:
				return _fail("unescaped control character")
			if code == 92:
				if pos >= text.length():
					return _fail("unterminated escape")
				var escape := text[pos]
				pos += 1
				if escape == "u":
					if pos + 4 > text.length() or not text.substr(pos, 4).is_valid_hex_number(false):
						return _fail("invalid unicode escape")
					pos += 4
		return _fail("unterminated string")

	func _number() -> Variant:
		var start := pos
		_take("-")
		if _take("0"):
			pass
		else:
			if not _digits():
				return _fail("invalid number")
		if _take("."):
			if not _digits():
				return _fail("invalid fraction")
		if _take("e") or _take("E"):
			_take("+")
			_take("-")
			if not _digits():
				return _fail("invalid exponent")
		var token := text.substr(start, pos - start)
		if not token.is_valid_float():
			return _fail("invalid number")
		if not token.contains(".") and not token.contains("e") and not token.contains("E"):
			var integer := token.to_int()
			if str(integer) != token and not (token == "-0" and integer == 0):
				return _fail("integer exceeds signed 64-bit range")
			return integer
		var number: float = token.to_float()
		if not is_finite(number):
			return _fail("nonfinite number")
		return number

	func _digits() -> bool:
		var start := pos
		while pos < text.length() and text[pos] >= "0" and text[pos] <= "9":
			pos += 1
		return pos > start

	func _whitespace() -> void:
		while pos < text.length() and text[pos] in [" ", "\t", "\n", "\r"]:
			pos += 1

	func _take(token: String) -> bool:
		if text.substr(pos, token.length()) == token:
			pos += token.length()
			return true
		return false

	func _fail(message: String) -> Variant:
		ok = false
		error = message
		error_offset = pos
		return null
