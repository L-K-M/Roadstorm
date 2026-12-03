class_name TimeAttackGhost
extends RefCounted
## Pure, bounded Time Attack transform ghosts.
##
## The format stores committed world transforms, not inputs or simulation state.
## It has no scene, physics, collision, race-rule, progression or persistence
## dependencies. Each 20 Hz sample holds an origin and a unit orientation
## quaternion derived from committed poses. The binary data uses little-endian
## ordering and is sealed
## by an exact SHA-256 digest for accidental-corruption detection.

const SCHEMA := "roadstorm.time_attack_ghost.v1"
const VERSION := 1
const TICK_RATE_HZ := 20
const MAGIC := "RSTAGH01"
const IDENTITY_FIELDS := [
	"mode", "course_id", "course_revision", "car_id", "configuration",
	"configuration_hash", "assists", "handling_revision", "engine_revision",
]
const SAMPLE_KEYS := ["frame", "time_us", "origin", "orientation"]
const RECORD_KEYS := [
	"schema", "version", "tick_rate_hz", "identity", "identity_sha256",
	"start_frame", "samples", "sha256",
]
const MIN_FRAMES := 2
const MAX_FRAMES := 6_000
const MAX_FRAME := 1_728_000
const MAX_SERIALIZED_BYTES := 1_048_576
const MAX_IDENTITY_BYTES := 200
const MAX_COORDINATE := 1_000_000.0
const ORIENTATION_NORM_TOLERANCE := 0.00001
const BASIS_ORTHONORMAL_TOLERANCE := 0.0001
const HASH_BYTES := 32
const SAMPLE_BYTES := 40
const HEADER_BYTES := 20

enum Refusal {
	NONE,
	BAD_RECORD,
	BAD_SCHEMA,
	BAD_SHAPE,
	BAD_RANGE,
	BAD_HASH,
	BAD_SLOT,
}

const REFUSAL_NAMES := {
	Refusal.BAD_RECORD: "bad_record",
	Refusal.BAD_SCHEMA: "bad_schema",
	Refusal.BAD_SHAPE: "bad_shape",
	Refusal.BAD_RANGE: "bad_range",
	Refusal.BAD_HASH: "bad_hash",
	Refusal.BAD_SLOT: "bad_slot",
}


## Capture consecutive committed transforms beginning at p_start_frame. The
## caller owns commit ordering; this function never reads a body or scene.
static func capture(
	p_identity: Dictionary,
	p_start_frame: int,
	p_transforms: Array
) -> Dictionary:
	var identity_error := _validate_identity(p_identity)
	if not bool(identity_error.get("ok", false)):
		return identity_error
	if typeof(p_start_frame) != TYPE_INT or p_start_frame < 0 or p_start_frame > MAX_FRAME:
		return _refuse(Refusal.BAD_RANGE, "start frame is outside the bounded frame range")
	if typeof(p_transforms) != TYPE_ARRAY or p_transforms.size() < MIN_FRAMES or p_transforms.size() > MAX_FRAMES:
		return _refuse(Refusal.BAD_RANGE, "ghost requires %d..%d committed samples" % [MIN_FRAMES, MAX_FRAMES])
	if p_start_frame + p_transforms.size() - 1 > MAX_FRAME:
		return _refuse(Refusal.BAD_RANGE, "ghost frames exceed the bounded frame range")
	var samples: Array = []
	for index in range(p_transforms.size()):
		var snapshot := _snapshot_transform(p_transforms[index])
		if not bool(snapshot.get("ok", false)):
			return snapshot
		var frame := p_start_frame + index
		samples.append({
			"frame": frame,
			"time_us": frame_time_us(frame),
			"origin": snapshot["origin"],
			"orientation": snapshot["orientation"],
		})
	var record := {
		"schema": SCHEMA,
		"version": VERSION,
		"tick_rate_hz": TICK_RATE_HZ,
		"identity": p_identity.duplicate(true),
		"identity_sha256": identity_digest(p_identity),
		"start_frame": p_start_frame,
		"samples": samples,
		"sha256": "",
	}
	return encode(record)


## Validate and encode a record. A nonempty stale record hash is refused rather
## than silently replaced after callers mutate an already captured record.
static func encode(p_record: Dictionary) -> Dictionary:
	var validated := _validate_record(p_record)
	if not bool(validated.get("ok", false)):
		return validated
	var record: Dictionary = validated["record"]
	var encoded := _encode_body(record)
	var actual_hash_bytes := _sha256_bytes(encoded)
	var actual_hash := actual_hash_bytes.hex_encode()
	var supplied_hash := str(p_record.get("sha256", ""))
	if not supplied_hash.is_empty() and supplied_hash != actual_hash:
		return _refuse(Refusal.BAD_HASH, "ghost record hash does not match its content")
	encoded.append_array(actual_hash_bytes)
	if encoded.size() > MAX_SERIALIZED_BYTES:
		return _refuse(Refusal.BAD_RANGE, "ghost exceeds %d serialized bytes" % MAX_SERIALIZED_BYTES)
	record["sha256"] = actual_hash
	return {
		"ok": true,
		"record": record,
		"bytes": encoded,
		"byte_count": encoded.size(),
		"sha256": actual_hash,
		"identity_sha256": str(record["identity_sha256"]),
	}


## Decode exact persistence-ready bytes. Size is bounded before parsing. The
## digest, canonical re-encoding, lengths, fields, frame/time sequence, finite
## coordinates and normalized orientations are all checked before success.
static func deserialize(p_bytes: PackedByteArray) -> Dictionary:
	if typeof(p_bytes) != TYPE_PACKED_BYTE_ARRAY:
		return _refuse(Refusal.BAD_RECORD, "ghost bytes must be a PackedByteArray")
	if p_bytes.size() > MAX_SERIALIZED_BYTES:
		return _refuse(Refusal.BAD_RANGE, "ghost exceeds %d serialized bytes" % MAX_SERIALIZED_BYTES)
	if p_bytes.size() < HEADER_BYTES + HASH_BYTES:
		return _refuse(Refusal.BAD_RECORD, "ghost bytes are truncated")
	if p_bytes.slice(0, MAGIC.length()) != MAGIC.to_ascii_buffer():
		return _refuse(Refusal.BAD_SCHEMA, "ghost magic does not match schema %s" % SCHEMA)
	if _decode_u32(p_bytes, 8) != VERSION:
		return _refuse(Refusal.BAD_SCHEMA, "unsupported ghost version")
	if _decode_u32(p_bytes, 12) != TICK_RATE_HZ:
		return _refuse(Refusal.BAD_SCHEMA, "ghost tick rate must be 20 Hz")
	if _decode_u32(p_bytes, 16) != IDENTITY_FIELDS.size():
		return _refuse(Refusal.BAD_SHAPE, "ghost identity field count is invalid")
	var body_end := p_bytes.size() - HASH_BYTES
	var offset := HEADER_BYTES
	var identity := {}
	for field in IDENTITY_FIELDS:
		if offset + 4 > body_end:
			return _refuse(Refusal.BAD_RECORD, "ghost identity is truncated")
		var length := _decode_u32(p_bytes, offset)
		offset += 4
		if length == 0 or length > MAX_IDENTITY_BYTES or offset + length > body_end:
			return _refuse(Refusal.BAD_SHAPE, "ghost identity field length is invalid")
		var text := p_bytes.slice(offset, offset + length).get_string_from_utf8()
		offset += length
		if not _valid_identity_text(text):
			return _refuse(Refusal.BAD_SHAPE, "ghost identity field '%s' is invalid" % field)
		identity[field] = text
	var identity_check := _validate_identity(identity)
	if not bool(identity_check.get("ok", false)):
		return identity_check
	if offset + 8 > body_end:
		return _refuse(Refusal.BAD_RECORD, "ghost frame header is truncated")
	var start_frame := _decode_u32(p_bytes, offset)
	offset += 4
	var frame_count := _decode_u32(p_bytes, offset)
	offset += 4
	if start_frame > MAX_FRAME or frame_count < MIN_FRAMES or frame_count > MAX_FRAMES:
		return _refuse(Refusal.BAD_RANGE, "ghost frame bounds are invalid")
	if start_frame + frame_count - 1 > MAX_FRAME:
		return _refuse(Refusal.BAD_RANGE, "ghost frames exceed the bounded frame range")
	var expected_size := offset + frame_count * SAMPLE_BYTES + HASH_BYTES
	if p_bytes.size() != expected_size:
		return _refuse(Refusal.BAD_SHAPE, "ghost length does not match its frame count")
	var actual_hash := content_digest(p_bytes.slice(0, body_end))
	var supplied_hash := _bytes_to_hex(p_bytes.slice(body_end, p_bytes.size()))
	if supplied_hash != actual_hash:
		return _refuse(Refusal.BAD_HASH, "ghost content hash does not match")
	var samples: Array = []
	for index in range(frame_count):
		var sample_offset := offset + index * SAMPLE_BYTES
		var frame := _decode_u32(p_bytes, sample_offset)
		var time_us := _decode_u64(p_bytes, sample_offset + 4)
		var origin := Vector3(
			_decode_float(p_bytes, sample_offset + 12),
			_decode_float(p_bytes, sample_offset + 16),
			_decode_float(p_bytes, sample_offset + 20)
		)
		var orientation := Quaternion(
			_decode_float(p_bytes, sample_offset + 24),
			_decode_float(p_bytes, sample_offset + 28),
			_decode_float(p_bytes, sample_offset + 32),
			_decode_float(p_bytes, sample_offset + 36)
		)
		var expected_frame := start_frame + index
		if frame != expected_frame or time_us != frame_time_us(expected_frame):
			return _refuse(Refusal.BAD_SHAPE, "ghost frame/time sequence is not consecutive 20 Hz data")
		if not _valid_origin(origin) or not _valid_orientation(orientation):
			return _refuse(Refusal.BAD_SHAPE, "ghost transform contains invalid coordinates or orientation")
		samples.append({
			"frame": frame,
			"time_us": time_us,
			"origin": origin,
			"orientation": _canonical_orientation(orientation),
		})
	var record := {
		"schema": SCHEMA,
		"version": VERSION,
		"tick_rate_hz": TICK_RATE_HZ,
		"identity": identity,
		"identity_sha256": identity_digest(identity),
		"start_frame": start_frame,
		"samples": samples,
		"sha256": actual_hash,
	}
	var canonical := encode(record)
	if not bool(canonical.get("ok", false)):
		return canonical
	if canonical["bytes"] != p_bytes:
		return _refuse(Refusal.BAD_SHAPE, "ghost bytes are not the canonical encoding")
	return {
		"ok": true,
		"record": record,
		"bytes": p_bytes,
		"byte_count": p_bytes.size(),
		"sha256": actual_hash,
		"identity_sha256": str(record["identity_sha256"]),
	}


static func valid_identity(p_identity: Variant) -> bool:
	return bool(_validate_identity(p_identity).get("ok", false))


static func identity_digest(p_identity: Dictionary) -> String:
	if not valid_identity(p_identity):
		return ""
	return content_digest(_identity_bytes(p_identity))


static func content_digest(p_bytes: PackedByteArray) -> String:
	return _sha256_bytes(p_bytes).hex_encode()


static func _sha256_bytes(p_bytes: PackedByteArray) -> PackedByteArray:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(p_bytes)
	return context.finish()


## Exact integer microseconds for a captured 20 Hz frame.
static func frame_time_us(p_frame: int) -> int:
	return p_frame * 1_000_000 / TICK_RATE_HZ


static func _validate_record(p_record: Variant) -> Dictionary:
	if typeof(p_record) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_RECORD, "ghost record must be a dictionary")
	if not _exact_keys(p_record, RECORD_KEYS):
		return _refuse(Refusal.BAD_SHAPE, "ghost record keys do not match the schema")
	if p_record["schema"] != SCHEMA or typeof(p_record["version"]) != TYPE_INT or p_record["version"] != VERSION or typeof(p_record["tick_rate_hz"]) != TYPE_INT or p_record["tick_rate_hz"] != TICK_RATE_HZ:
		return _refuse(Refusal.BAD_SCHEMA, "ghost record schema, version or tick rate is unsupported")
	var identity_check := _validate_identity(p_record["identity"])
	if not bool(identity_check.get("ok", false)):
		return identity_check
	var expected_identity_hash := identity_digest(p_record["identity"])
	if typeof(p_record["identity_sha256"]) != TYPE_STRING or p_record["identity_sha256"] != expected_identity_hash:
		return _refuse(Refusal.BAD_HASH, "ghost identity hash does not match")
	if typeof(p_record["start_frame"]) != TYPE_INT or p_record["start_frame"] < 0 or p_record["start_frame"] > MAX_FRAME:
		return _refuse(Refusal.BAD_RANGE, "ghost start frame is invalid")
	if typeof(p_record["samples"]) != TYPE_ARRAY or p_record["samples"].size() < MIN_FRAMES or p_record["samples"].size() > MAX_FRAMES:
		return _refuse(Refusal.BAD_RANGE, "ghost sample count is outside bounds")
	if p_record["start_frame"] + p_record["samples"].size() - 1 > MAX_FRAME:
		return _refuse(Refusal.BAD_RANGE, "ghost frames exceed the bounded frame range")
	var samples: Array = []
	for index in range(p_record["samples"].size()):
		var raw: Variant = p_record["samples"][index]
		if typeof(raw) != TYPE_DICTIONARY or not _exact_keys(raw, SAMPLE_KEYS):
			return _refuse(Refusal.BAD_SHAPE, "ghost sample has an invalid shape")
		var sample: Dictionary = raw
		var expected_frame: int = p_record["start_frame"] + index
		if typeof(sample["frame"]) != TYPE_INT or sample["frame"] != expected_frame:
			return _refuse(Refusal.BAD_SHAPE, "ghost frames must be consecutive at 20 Hz")
		if typeof(sample["time_us"]) != TYPE_INT or sample["time_us"] != frame_time_us(expected_frame):
			return _refuse(Refusal.BAD_SHAPE, "ghost times must match the consecutive 20 Hz frame sequence")
		if not _valid_origin(sample["origin"]):
			return _refuse(Refusal.BAD_SHAPE, "ghost origin must be finite and bounded")
		if not _valid_orientation(sample["orientation"]):
			return _refuse(Refusal.BAD_SHAPE, "ghost orientation must be finite and normalized")
		samples.append({
			"frame": expected_frame,
			"time_us": sample["time_us"],
			"origin": sample["origin"],
			"orientation": _canonical_orientation(sample["orientation"]),
		})
	var record: Dictionary = p_record.duplicate(true)
	record["identity"] = p_record["identity"].duplicate(true)
	record["samples"] = samples
	record["identity_sha256"] = expected_identity_hash
	return {"ok": true, "record": record}


static func _encode_body(p_record: Dictionary) -> PackedByteArray:
	var identity_bytes := _identity_bytes(p_record["identity"])
	var sample_count: int = p_record["samples"].size()
	var bytes := PackedByteArray()
	bytes.resize(HEADER_BYTES + identity_bytes.size() + 8 + sample_count * SAMPLE_BYTES)
	var offset := 0
	offset = _write_ascii(bytes, offset, MAGIC)
	_write_u32(bytes, offset, VERSION)
	offset += 4
	_write_u32(bytes, offset, TICK_RATE_HZ)
	offset += 4
	_write_u32(bytes, offset, IDENTITY_FIELDS.size())
	offset += 4
	for field in IDENTITY_FIELDS:
		var field_bytes := str(p_record["identity"][field]).to_utf8_buffer()
		_write_u32(bytes, offset, field_bytes.size())
		offset += 4
		offset = _write_bytes(bytes, offset, field_bytes)
	_write_u32(bytes, offset, p_record["start_frame"])
	offset += 4
	_write_u32(bytes, offset, sample_count)
	offset += 4
	for sample in p_record["samples"]:
		_write_u32(bytes, offset, sample["frame"])
		offset += 4
		_write_u64(bytes, offset, sample["time_us"])
		offset += 8
		var origin: Vector3 = sample["origin"]
		_write_float(bytes, offset, origin.x)
		offset += 4
		_write_float(bytes, offset, origin.y)
		offset += 4
		_write_float(bytes, offset, origin.z)
		offset += 4
		var orientation: Quaternion = sample["orientation"]
		_write_float(bytes, offset, orientation.x)
		offset += 4
		_write_float(bytes, offset, orientation.y)
		offset += 4
		_write_float(bytes, offset, orientation.z)
		offset += 4
		_write_float(bytes, offset, orientation.w)
		offset += 4
	return bytes


static func _identity_bytes(p_identity: Dictionary) -> PackedByteArray:
	var bytes := PackedByteArray()
	var offset := 0
	for field in IDENTITY_FIELDS:
		var field_bytes := str(p_identity[field]).to_utf8_buffer()
		bytes.resize(offset + 4 + field_bytes.size())
		_write_u32(bytes, offset, field_bytes.size())
		offset += 4
		offset = _write_bytes(bytes, offset, field_bytes)
	return bytes


static func _validate_identity(p_identity: Variant) -> Dictionary:
	if typeof(p_identity) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_SHAPE, "ghost identity must be a dictionary")
	if not _exact_keys(p_identity, IDENTITY_FIELDS):
		return _refuse(Refusal.BAD_SHAPE, "ghost identity fields do not match the schema")
	for field in IDENTITY_FIELDS:
		if not _valid_identity_text(p_identity[field]):
			return _refuse(Refusal.BAD_SHAPE, "ghost identity field '%s' must be nonempty bounded text" % field)
	if p_identity["mode"] != "time_attack":
		return _refuse(Refusal.BAD_SHAPE, "ghost identity mode must be time_attack")
	if p_identity["configuration"] not in ["stock", "garage"]:
		return _refuse(Refusal.BAD_SHAPE, "ghost configuration must be stock or garage")
	return {"ok": true}


static func _valid_identity_text(p_value: Variant) -> bool:
	if typeof(p_value) != TYPE_STRING or p_value.is_empty():
		return false
	var bytes: PackedByteArray = p_value.to_utf8_buffer()
	if bytes.size() > MAX_IDENTITY_BYTES:
		return false
	for index in range(p_value.length()):
		var codepoint: int = p_value.unicode_at(index)
		if codepoint < 32 or codepoint == 127:
			return false
	return true


static func _snapshot_transform(p_transform: Variant) -> Dictionary:
	if typeof(p_transform) != TYPE_TRANSFORM3D:
		return _refuse(Refusal.BAD_SHAPE, "ghost samples must be Transform3D values")
	var transform: Transform3D = p_transform
	if not _valid_origin(transform.origin):
		return _refuse(Refusal.BAD_SHAPE, "ghost transform origin must be finite and bounded")
	var basis := transform.basis
	if basis.determinant() <= 0.0 or not _orthonormal_basis(basis):
		return _refuse(Refusal.BAD_SHAPE, "ghost transform basis must be a finite proper rotation")
	var orientation := basis.get_rotation_quaternion()
	if not _valid_orientation(orientation):
		return _refuse(Refusal.BAD_SHAPE, "ghost transform orientation must be finite and normalized")
	return {"ok": true, "origin": transform.origin, "orientation": _canonical_orientation(orientation)}


static func _orthonormal_basis(p_basis: Basis) -> bool:
	var axes := [p_basis.x, p_basis.y, p_basis.z]
	for axis in axes:
		if not axis.is_finite() or absf(axis.length_squared() - 1.0) > BASIS_ORTHONORMAL_TOLERANCE:
			return false
	for first in range(3):
		for second in range(first + 1, 3):
			if absf(axes[first].dot(axes[second])) > BASIS_ORTHONORMAL_TOLERANCE:
				return false
	return true


static func _valid_origin(p_origin: Variant) -> bool:
	if typeof(p_origin) != TYPE_VECTOR3:
		return false
	var origin: Vector3 = p_origin
	return origin.is_finite() and absf(origin.x) <= MAX_COORDINATE and absf(origin.y) <= MAX_COORDINATE and absf(origin.z) <= MAX_COORDINATE


static func _valid_orientation(p_orientation: Variant) -> bool:
	if typeof(p_orientation) != TYPE_QUATERNION:
		return false
	var orientation: Quaternion = p_orientation
	if not orientation.is_finite():
		return false
	return absf(orientation.length_squared() - 1.0) <= ORIENTATION_NORM_TOLERANCE


static func _canonical_orientation(p_orientation: Quaternion) -> Quaternion:
	var orientation := p_orientation
	if orientation.w < 0.0 or (orientation.w == 0.0 and _orientation_is_negative(orientation)):
		return -orientation
	return orientation


static func _orientation_is_negative(p_orientation: Quaternion) -> bool:
	if p_orientation.x != 0.0:
		return p_orientation.x < 0.0
	if p_orientation.y != 0.0:
		return p_orientation.y < 0.0
	return p_orientation.z < 0.0


static func _exact_keys(p_value: Dictionary, p_keys: Array) -> bool:
	if p_value.size() != p_keys.size():
		return false
	for key in p_keys:
		if not p_value.has(key):
			return false
	return true


static func _refuse(p_code: Refusal, p_error: String) -> Dictionary:
	return {"ok": false, "code": p_code, "error": p_error, "code_name": REFUSAL_NAMES[p_code]}


static func _write_ascii(p_bytes: PackedByteArray, p_offset: int, p_text: String) -> int:
	return _write_bytes(p_bytes, p_offset, p_text.to_ascii_buffer())


static func _write_bytes(p_bytes: PackedByteArray, p_offset: int, p_source: PackedByteArray) -> int:
	for index in range(p_source.size()):
		p_bytes[p_offset + index] = p_source[index]
	return p_offset + p_source.size()


static func _write_u32(p_bytes: PackedByteArray, p_offset: int, p_value: int) -> void:
	p_bytes.encode_u32(p_offset, p_value)


static func _write_u64(p_bytes: PackedByteArray, p_offset: int, p_value: int) -> void:
	p_bytes.encode_u64(p_offset, p_value)


static func _write_float(p_bytes: PackedByteArray, p_offset: int, p_value: float) -> void:
	p_bytes.encode_float(p_offset, p_value)


static func _decode_u32(p_bytes: PackedByteArray, p_offset: int) -> int:
	return p_bytes.decode_u32(p_offset)


static func _decode_u64(p_bytes: PackedByteArray, p_offset: int) -> int:
	return p_bytes.decode_u64(p_offset)


static func _decode_float(p_bytes: PackedByteArray, p_offset: int) -> float:
	return p_bytes.decode_float(p_offset)


static func _bytes_to_hex(p_bytes: PackedByteArray) -> String:
	return p_bytes.hex_encode()
