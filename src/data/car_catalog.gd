class_name CarCatalog
extends RefCounted

## Strict, deterministic catalog for current provisional car source files.
## Launch roles are the design-table starter roles or documented classifications
## of its reward silhouettes. Recipe garage roles, when present, must agree.
## This loader does not discover files, import assets, or imply release approval.
## `status` and `release_included` gate no build or menu: every entry is
## offered and packed whatever they say, so the v0.1.0-dev.1 development
## pre-release shipped every car with `release_included` false. The only rule
## is that a provisional entry cannot be release-included; see
## tools/course_catalog_lab/README.md ("Status and release inclusion").

const SCHEMA := "roadstorm.car_catalog.v1"
const STATUS_PROVISIONAL := "provisional"
const STATUS_RELEASE_READY := "release_ready"
const ENTRY_KEYS: Array[String] = [
	"car_id", "display_name", "role", "source_path", "revision", "file_sha256",
	"status", "release_included",
]
const CURRENT_IDS: Array[String] = [
	"car.sparrow",
	"car.balanced_starter",
	"car.slidewinder",
	"car.trailbox",
	"car.longshot",
	"car.meridian",
	"car.prism",
	"car.rook",
	"car.sandhammer",
	"car.arrowhead",
	"car.thunderbrick",
	"car.vortex",
]
const CURRENT_PATHS: Array[String] = [
	"content/cars/starter/sparrow.json", "content/cars/starter/comet.json",
	"content/cars/starter/slidewinder.json",
	"content/cars/rewards_a/trailbox.json", "content/cars/rewards_a/longshot.json",
	"content/cars/rewards_a/meridian.json", "content/cars/rewards_b/prism.json",
	"content/cars/rewards_b/rook.json", "content/cars/rewards_b/sandhammer.json",
	"content/cars/rewards_c/arrowhead.json", "content/cars/rewards_c/thunderbrick.json",
	"content/cars/rewards_c/vortex.json",
]
const CURRENT_ROLES: Array[String] = [
	"starter", "starter", "starter", "rally", "muscle", "exotic",
	"exotic", "rally", "muscle", "exotic", "balanced", "exotic",
]

class StrictJson extends RefCounted:
	var text: String
	var pos := 0
	var failure := ""

	func _init(value: String) -> void:
		text = value

	func parse() -> Variant:
		var result: Variant = _value(0)
		if failure.is_empty():
			_whitespace()
			if pos != text.length():
				failure = "trailing-json-content at %d" % pos
		return result

	func _whitespace() -> void:
		while pos < text.length() and text[pos] in " \t\r\n":
			pos += 1

	func _take(token: String) -> bool:
		_whitespace()
		if text.substr(pos, token.length()) == token:
			pos += token.length()
			return true
		return false

	func _value(depth: int) -> Variant:
		if depth > 64:
			failure = "json-depth-exceeded at %d" % pos
			return null
		_whitespace()
		if pos >= text.length():
			failure = "unexpected-json-end at %d" % pos
			return null
		var c := text[pos]
		if c == "{":
			return _object(depth + 1)
		if c == "[":
			return _array(depth + 1)
		if c == "\"":
			return _string()
		for token in ["true", "false", "null"]:
			if _take(token):
				return JSON.parse_string(token)
		return _number()

	func _object(depth: int) -> Variant:
		pos += 1
		var result: Dictionary = {}
		if _take("}"):
			return result
		while failure.is_empty():
			_whitespace()
			if pos >= text.length() or text[pos] != "\"":
				failure = "object-key-expected at %d" % pos
				return null
			var key: Variant = _string()
			if failure.is_empty() and result.has(key):
				failure = "duplicate-json-key: %s" % key
			if not _take(":"):
				failure = "colon-expected at %d" % pos
				return null
			var child: Variant = _value(depth)
			if not failure.is_empty():
				return null
			result[key] = child
			if _take("}"):
				return result
			if not _take(","):
				failure = "comma-expected at %d" % pos
				return null
		return null

	func _array(depth: int) -> Variant:
		pos += 1
		var result: Array = []
		if _take("]"):
			return result
		while failure.is_empty():
			result.append(_value(depth))
			if not failure.is_empty():
				return null
			if _take("]"):
				return result
			if not _take(","):
				failure = "comma-expected at %d" % pos
				return null
		return null

	func _string() -> Variant:
		var start := pos
		pos += 1
		while pos < text.length():
			var c := text[pos]
			pos += 1
			if c == "\"":
				var token := text.substr(start, pos - start)
				var decoded: Variant = JSON.parse_string(token)
				if not decoded is String:
					failure = "invalid-json-string at %d" % start
					return null
				return decoded
			if c == "\\":
				pos += 1
			elif ord(c) < 32:
				failure = "control-character-in-string at %d" % start
				return null
		failure = "unterminated-json-string at %d" % start
		return null

	func _number() -> Variant:
		var start := pos
		if pos < text.length() and text[pos] == "-":
			pos += 1
		if pos >= text.length():
			failure = "invalid-number at %d" % start
			return null
		if text[pos] == "0":
			pos += 1
		elif text[pos] >= "1" and text[pos] <= "9":
			while pos < text.length() and text[pos].is_valid_int():
				pos += 1
		else:
			failure = "invalid-number at %d" % start
			return null
		if pos < text.length() and text[pos] == ".":
			pos += 1
			var digits := pos
			while pos < text.length() and text[pos].is_valid_int():
				pos += 1
			if digits == pos:
				failure = "invalid-number-fraction at %d" % start
				return null
		if pos < text.length() and text[pos] in "eE":
			pos += 1
			if pos < text.length() and text[pos] in "+-":
				pos += 1
			var digits := pos
			while pos < text.length() and text[pos].is_valid_int():
				pos += 1
			if digits == pos:
				failure = "invalid-number-exponent at %d" % start
				return null
		var number: Variant = JSON.parse_string(text.substr(start, pos - start))
		if not (number is float or number is int) or not is_finite(float(number)):
			failure = "non-finite-number at %d" % start
			return null
		return number


static func load_catalog(text: String, source_root: String) -> Dictionary:
	var parser := StrictJson.new(text)
	var parsed: Variant = parser.parse()
	if not parser.failure.is_empty():
		return _fail("invalid-json", parser.failure)
	if not parsed is Dictionary:
		return _fail("catalog-type", "catalog must be an object")
	var root: Dictionary = parsed
	if root.size() != 2 or not root.has("schema") or not root.has("entries"):
		return _fail("catalog-fields", "catalog requires exactly schema and entries")
	if root["schema"] != SCHEMA:
		return _fail("catalog-schema", "unsupported catalog schema")
	if not root["entries"] is Array:
		return _fail("catalog-fields", "entries must be an array")
	var entries: Array = root["entries"]
	if entries.size() == CURRENT_IDS.size():
		var ordered_ids: Dictionary = {}
		for index in entries.size():
			var item: Variant = entries[index]
			if item is Dictionary:
				var item_id: Variant = item.get("car_id")
				if ordered_ids.has(item_id):
					return _fail("duplicate-id", "entries[%d].duplicate car_id %s" % [index, item_id])
				ordered_ids[item_id] = index
				if item_id != CURRENT_IDS[index]:
					return _fail("catalog-order", "catalog cohort or declared order mismatch")
	var ids: Dictionary = {}
	var paths: Dictionary = {}
	for index in entries.size():
		var entry: Variant = entries[index]
		var prefix := "entries[%d]." % index
		if not entry is Dictionary:
			return _fail("entry-fields", prefix + "must be an object")
		var record: Dictionary = entry
		if record.size() != ENTRY_KEYS.size():
			return _fail("entry-fields", prefix + "requires exactly eight fields")
		for key in ENTRY_KEYS:
			if not record.has(key):
				return _fail("entry-fields", prefix + "missing " + key)
		for key in ["car_id", "display_name", "role", "source_path", "revision", "file_sha256", "status"]:
			if not record[key] is String or String(record[key]).strip_edges() != record[key] or String(record[key]).is_empty():
				return _fail("entry-type", prefix + key + " must be a nonempty string")
		if typeof(record["release_included"]) != TYPE_BOOL:
			return _fail("entry-type", prefix + "release_included must be boolean")
		var car_id: String = record["car_id"]
		var slug := car_id.trim_prefix("car.")
		if not car_id.begins_with("car.") or slug.is_empty() or _valid_slug(slug) != slug:
			return _fail("car-id", prefix + "car_id is not a stable car ID")
		if ids.has(car_id):
			return _fail("duplicate-id", prefix + "duplicate car_id " + car_id)
		if paths.has(record["source_path"]):
			return _fail("duplicate-path", prefix + "duplicate source_path")
		ids[car_id] = index
		paths[record["source_path"]] = index
		var expected_path := ""
		if index < CURRENT_PATHS.size():
			expected_path = CURRENT_PATHS[index]
		if expected_path.is_empty() or record["source_path"] != expected_path:
			return _fail("source-path", prefix + "source_path traversal, mismatch or noncanonical path")
		if record["role"] not in ["starter", "balanced", "drift", "high-speed", "rally", "muscle", "exotic"]:
			return _fail("role", prefix + "unknown role")
		if not _valid_version(record["revision"]):
			return _fail("entry-type", prefix + "revision must be a dotted numeric version")
		if not _valid_sha(record["file_sha256"]):
			return _fail("entry-type", prefix + "file_sha256 must be lowercase SHA-256")
		if not record["status"] in [STATUS_PROVISIONAL, STATUS_RELEASE_READY]:
			return _fail("status", prefix + "unknown status")
		if record["status"] == STATUS_PROVISIONAL and record["release_included"]:
			return _fail("release-included", prefix + "provisional source cannot be release-included")
		var absolute := source_root.path_join(record["source_path"])
		if not FileAccess.file_exists(absolute):
			return _fail("source-missing", prefix + "source file is missing")
		var bytes := FileAccess.get_file_as_bytes(absolute)
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(bytes)
		if digest.finish().hex_encode() != record["file_sha256"]:
			return _fail("stale-hash", prefix + "file SHA-256 does not match source bytes")
		var source_parser := StrictJson.new(bytes.get_string_from_utf8())
		var source: Variant = source_parser.parse()
		if not source_parser.failure.is_empty():
			return _fail("source-invalid", prefix + source_parser.failure)
		if not source is Dictionary:
			return _fail("source-invalid", prefix + "source must be a JSON object")
		if source.get("schema_version") != "1.1.0" or source.get("car_id") != car_id or source.get("display_name") != record["display_name"] or source.get("revision") != record["revision"]:
			return _fail("source-identity", prefix + "source schema, car_id, display name or revision mismatch")
		if source.get("status") != STATUS_PROVISIONAL:
			return _fail("source-status", prefix + "source must remain provisional")
		var garage: Variant = source.get("presentation", {}).get("garage")
		var expected_role := CURRENT_ROLES[index]
		if record["role"] != expected_role or (garage is Dictionary and garage.get("role") != expected_role):
			return _fail("role", prefix + "role does not match launch role or source garage metadata")
		if not _finite_tree(source):
			return _fail("source-nonfinite", prefix + "source contains nonfinite numbers")
	if entries.size() != CURRENT_IDS.size():
		return _fail("catalog-cohort", "expected exactly the twelve current source IDs in declared order")
	for index in entries.size():
		if entries[index]["car_id"] != CURRENT_IDS[index] or entries[index]["source_path"] != CURRENT_PATHS[index] or entries[index]["role"] != CURRENT_ROLES[index]:
			return _fail("catalog-order", "catalog cohort or declared order mismatch")
	return _ok(entries)


static func _valid_slug(value: String) -> String:
	var result := ""
	for c in value:
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c in "._-":
			result += c
		else:
			result += "!"
	return result


static func _valid_version(value: String) -> bool:
	var parts := value.split(".")
	if parts.size() < 3:
		return false
	for part in parts:
		if part.is_empty():
			return false
		for c in part:
			if c < "0" or c > "9":
				return false
	return true


static func _valid_sha(value: String) -> bool:
	if value.length() != 64:
		return false
	for c in value:
		if not ((c >= "0" and c <= "9") or (c >= "a" and c <= "f")):
			return false
	return true


static func _finite_tree(value: Variant) -> bool:
	if value is float:
		return is_finite(value)
	if value is Dictionary:
		for child in value.values():
			if not _finite_tree(child):
				return false
	elif value is Array:
		for child in value:
			if not _finite_tree(child):
				return false
	return true


static func entry_by_id(catalog: Array, car_id: String) -> Dictionary:
	for entry in catalog:
		if entry["car_id"] == car_id:
			return entry
	return {}


static func _ok(entries: Array) -> Dictionary:
	return {"ok": true, "code": "none", "error": "", "entries": entries}


static func _fail(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error, "entries": []}
