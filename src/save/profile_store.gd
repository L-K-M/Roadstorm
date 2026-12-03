class_name ProfileStore
extends RefCounted
## Bounded, one-writer versioned profile persistence.
##
## The caller owns concurrency and must keep the profile in memory only after a
## successful save. Loading never rewrites files. A recovered result explicitly
## reports whether the primary was absent or invalid. Saving over a corrupt
## primary requires accept_recovered_primary=true after the caller has observed
## that recovery result. No gameplay, reward acknowledgement or locking is here.

const SCHEMA_VERSION := 1
const SCHEMA_ID := "roadstorm.profile.v1"
const MAX_TEXT_LENGTH := 65536
const MAX_GENERATION := 9007199254740991
const ID_PATTERN := "^[a-z][a-z0-9_]{0,31}$"

const OK := "ok"
const NOT_FOUND := "not_found"
const INVALID_JSON := "invalid_json"
const INVALID_SCHEMA := "invalid_schema"
const UNSUPPORTED_VERSION := "unsupported_version"
const GENERATION_REGRESSION := "generation_regression"
const PRIMARY_CORRUPT := "primary_corrupt"
const RECOVERY_FAILED := "recovery_failed"
const WRITE_FAILED := "write_failed"
const READ_FAILED := "read_failed"
const FILE_TOO_LARGE := "file_too_large"


class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var profile: Dictionary = {}
	var recovered := false


class FileSystem extends RefCounted:
	## Narrow real-filesystem seam. All paths are explicit; there is no default
	## save location, process-global state, retry or hidden fallback.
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

	func write_bundle(
		primary_path: String,
		backup_path: String,
		new_text: String,
		old_text: String,
		injected_failure_stage := ""
	) -> Error:
		# Both temporary files live beside their destinations (same filesystem).
		# Backup is written and closed before primary replacement. This is not an
		# fsync or hardware-durability guarantee. Every failure before the final
		# rename leaves the previous primary untouched.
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
	var result := Result.new()
	if not value is Dictionary:
		return _failure(result, INVALID_SCHEMA, "profile must be a JSON object")
	var data: Dictionary = value
	var expected := [
		"schema_version", "profile_id", "display_name", "generation",
		"settings", "progress",
	]
	var keys := data.keys()
	if keys.size() != expected.size():
		return _failure(result, INVALID_SCHEMA, "profile must contain exactly the six v1 fields")
	for key in expected:
		if not data.has(key):
			return _failure(result, INVALID_SCHEMA, "missing profile field: " + key)
	if not _is_int(data["schema_version"]):
		return _failure(result, INVALID_SCHEMA, "schema_version must be an integer")
	if int(data["schema_version"]) != SCHEMA_VERSION:
		return _failure(result, UNSUPPORTED_VERSION, "unsupported schema_version %d; expected %d" % [data["schema_version"], SCHEMA_VERSION])
	if not data["profile_id"] is String or not RegEx.create_from_string(ID_PATTERN).search(data["profile_id"]):
		return _failure(result, INVALID_SCHEMA, "profile_id must match " + ID_PATTERN)
	if not data["display_name"] is String:
		return _failure(result, INVALID_SCHEMA, "display_name must be a string")
	var display_name: String = data["display_name"]
	if display_name != display_name.strip_edges() or display_name.length() < 1 or display_name.length() > 32 or _has_control(display_name):
		return _failure(result, INVALID_SCHEMA, "display_name must be 1-32 printable characters without surrounding whitespace")
	if not _is_int(data["generation"]) or int(data["generation"]) < 1 or int(data["generation"]) > MAX_GENERATION:
		return _failure(result, INVALID_SCHEMA, "generation must be an integer in 1..%d" % MAX_GENERATION)
	var settings_error := _validate_settings(data["settings"])
	if settings_error != "":
		return _failure(result, INVALID_SCHEMA, settings_error)
	var progress_error := _validate_progress(data["progress"])
	if progress_error != "":
		return _failure(result, INVALID_SCHEMA, progress_error)
	result.ok = true
	result.profile = data.duplicate(true)
	result.profile["settings"] = data["settings"].duplicate(true)
	for key in ["music_volume", "effects_volume"]:
		result.profile["settings"][key] = float(data["settings"][key])
	return result


static func serialize_profile(value: Variant) -> Result:
	var checked := validate_profile(value)
	if not checked.ok:
		return checked
	var result := Result.new()
	result.ok = true
	result.profile = checked.profile
	var encoded := JSON.stringify(checked.profile, "", true, true)
	result.message = encoded + "\n"
	return result


static func parse_profile(text: String) -> Result:
	var result := Result.new()
	if text.length() > MAX_TEXT_LENGTH:
		return _failure(result, INVALID_JSON, "profile text exceeds 65536 characters")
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
			return _failure(checked, RECOVERY_FAILED, "primary invalid (%s); no backup available" % checked.message)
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


func save(
	profile: Variant,
	primary_path: String,
	backup_path: String,
	filesystem: Variant = null,
	accept_recovered_primary := false
) -> Result:
	var checked := serialize_profile(profile)
	if not checked.ok:
		return checked
	if primary_path.is_empty() or backup_path.is_empty() or primary_path == backup_path:
		return _failure(Result.new(), INVALID_SCHEMA, "primary and backup paths must be nonempty and distinct")
	var fs: Variant = filesystem if filesystem != null else FileSystem.new()
	if not _valid_seam(fs):
		return _failure(Result.new(), INVALID_SCHEMA, "filesystem seam must provide read_file() and write_bundle()")
	var primary: Dictionary = fs.read_file(primary_path)
	var old_text := ""
	if primary["code"] == OK or primary["code"] == FILE_TOO_LARGE:
		var existing := _parse_read(primary)
		if not existing.ok:
			if not accept_recovered_primary:
				return _failure(Result.new(), PRIMARY_CORRUPT, "refusing to replace invalid primary (%s); load and explicitly accept recovery" % existing.message)
			var backup: Dictionary = fs.read_file(backup_path)
			if backup["code"] != OK:
				return _failure(Result.new(), RECOVERY_FAILED, "explicit recovery requires a readable backup")
			var recovered := parse_profile(backup["text"])
			if not recovered.ok:
				return _failure(Result.new(), RECOVERY_FAILED, "explicit recovery backup invalid (%s)" % recovered.message)
			if int(checked.profile["generation"]) <= int(recovered.profile["generation"]):
				return _failure(Result.new(), GENERATION_REGRESSION, "generation %d must exceed recovered backup generation %d" % [checked.profile["generation"], recovered.profile["generation"]])
		if existing.ok:
			if int(checked.profile["generation"]) <= int(existing.profile["generation"]):
				return _failure(Result.new(), GENERATION_REGRESSION, "generation %d must exceed saved generation %d" % [checked.profile["generation"], existing.profile["generation"]])
			old_text = primary["text"]
	elif primary["code"] == NOT_FOUND:
		var backup: Dictionary = fs.read_file(backup_path)
		if backup["code"] == OK:
			var existing := parse_profile(backup["text"])
			if not existing.ok:
				return _failure(Result.new(), PRIMARY_CORRUPT, "refusing save with invalid backup and absent primary")
			if int(checked.profile["generation"]) <= int(existing.profile["generation"]):
				return _failure(Result.new(), GENERATION_REGRESSION, "generation %d must exceed backup generation %d" % [checked.profile["generation"], existing.profile["generation"]])
	else:
		return _failure(Result.new(), READ_FAILED, "primary read failed")
	var write_error: int = fs.write_bundle(primary_path, backup_path, checked.message, old_text)
	if write_error != 0:
		return _failure(Result.new(), WRITE_FAILED, "atomic write failed (%s); previous primary preserved" % error_string(write_error))
	checked.message = "saved generation %d" % checked.profile["generation"]
	return checked


static func _valid_seam(fs: Variant) -> bool:
	return fs is RefCounted and fs.has_method("read_file") and fs.has_method("write_bundle")


static func _validate_settings(value: Variant) -> String:
	if not value is Dictionary or value.size() != 3:
		return "settings must contain exactly music_volume, effects_volume and units"
	for key in ["music_volume", "effects_volume"]:
		if not value.has(key) or not (value[key] is int or value[key] is float) or not is_finite(value[key]) or value[key] < 0 or value[key] > 1:
			return "settings.%s must be a finite number in 0..1" % key
	if not value.has("units") or not value["units"] is String or not value["units"] in ["metric", "imperial"]:
		return "settings.units must be metric or imperial"
	return ""


static func _validate_progress(value: Variant) -> String:
	if not value is Dictionary or value.size() != 3:
		return "progress must contain exactly races_completed, wins and best_lap_ms"
	for key in ["races_completed", "wins"]:
		if not value.has(key) or not _is_int(value[key]) or int(value[key]) < 0 or int(value[key]) > MAX_GENERATION:
			return "progress.%s must be a nonnegative integer" % key
	if not value.has("best_lap_ms") or not _is_int(value["best_lap_ms"]) or int(value["best_lap_ms"]) < 0 or int(value["best_lap_ms"]) > MAX_GENERATION:
		return "progress.best_lap_ms must be a nonnegative integer"
	if int(value["wins"]) > int(value["races_completed"]):
		return "progress.wins cannot exceed races_completed"
	return ""


static func _parse_read(read_result: Dictionary) -> Result:
	if read_result["code"] == FILE_TOO_LARGE:
		return _failure(Result.new(), FILE_TOO_LARGE, "profile file exceeds %d bytes" % MAX_TEXT_LENGTH)
	return parse_profile(read_result["text"])


static func _is_int(value: Variant) -> bool:
	# JSON integer tokens decode to int; integral floats are still the wrong
	# type for schema versions, generations and counters.
	return value is int


static func _has_control(text: String) -> bool:
	for index in range(text.length()):
		var code := text.unicode_at(index)
		if code < 32 or code == 127:
			return true
	return false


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
