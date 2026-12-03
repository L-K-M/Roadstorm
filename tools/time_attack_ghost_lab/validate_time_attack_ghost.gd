extends SceneTree
## Focused deterministic checks for the pure Time Attack ghost format/playback.

const Ghost := preload("res://src/modes/time_attack_ghost.gd")
const Playback := preload("res://src/modes/time_attack_ghost_playback.gd")

const IDENTITY := {
	"mode": "time_attack",
	"course_id": "course.riviera_run",
	"course_revision": "course-r1",
	"car_id": "car.balanced_starter",
	"configuration": "stock",
	"configuration_hash": "loadout-stock-000",
	"assists": "standard",
	"handling_revision": "handling-r1",
	"engine_revision": "engine-r1",
}

var _checks := 0
var _failures: Array[String] = []
var _captured: Dictionary = {}


func _initialize() -> void:
	_capture_and_determinism()
	_identity_contract()
	_transform_contract()
	_bounds_and_serialization()
	_corruption_contract()
	_playback_contract()
	print("TIME_ATTACK_GHOST_LAB_SUMMARY ", JSON.stringify({
		"schema": "roadstorm.time_attack_ghost_lab.summary.v1",
		"pass": _failures.is_empty(),
		"checks": _checks,
		"checks_failed": _failures.size(),
		"failures": _failures,
		"fixture_byte_count": int(_captured.get("byte_count", 0)),
		"fixture_sha256": str(_captured.get("sha256", "")),
	}))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check(p_condition: bool, p_label: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_label)
		printerr("FAIL: " + p_label)


func _capture_and_determinism() -> void:
	_captured = Ghost.capture(IDENTITY, 120, _transforms())
	_check(bool(_captured.get("ok", false)), "capture accepts committed transforms: %s" % _captured.get("error", ""))
	if not bool(_captured.get("ok", false)):
		return
	var record: Dictionary = _captured["record"]
	_check(str(record["schema"]) == Ghost.SCHEMA and int(record["version"]) == 1, "versioned ghost schema")
	_check(int(record["tick_rate_hz"]) == 20 and int(record["start_frame"]) == 120, "fixed 20 Hz start frame")
	_check(record["identity"] == IDENTITY, "exact run identity retained")
	_check(str(record["identity_sha256"]) == Ghost.identity_digest(IDENTITY), "canonical identity hash")
	_check(str(_captured["sha256"]).length() == 64 and str(_captured["sha256"]) == Ghost.content_digest(_captured["bytes"].slice(0, _captured["bytes"].size() - Ghost.HASH_BYTES)), "exact SHA-256 over persistence bytes")
	var times: Array = []
	var frames: Array = []
	for sample in record["samples"]:
		frames.append(sample["frame"])
		times.append(sample["time_us"])
	_check(frames == [120, 121, 122, 123], "committed frames are consecutive")
	_check(times == [6_000_000, 6_050_000, 6_100_000, 6_150_000], "integer 20 Hz microsecond sequence")
	_check(Ghost.frame_time_us(0) == 0 and Ghost.frame_time_us(1) == 50_000 and Ghost.frame_time_us(3) == 150_000, "20 Hz time conversion is exact at every sample")
	var again := Ghost.capture(IDENTITY, 120, _transforms())
	_check(bool(again.get("ok", false)) and again["bytes"] == _captured["bytes"], "repeated capture is byte-identical")
	var decoded := Ghost.deserialize(_captured["bytes"])
	_check(bool(decoded.get("ok", false)), "persistence bytes decode: %s" % decoded.get("error", ""))
	if bool(decoded.get("ok", false)):
		_check(decoded["record"] == record, "binary round trip preserves every record field")
		_check(decoded["bytes"] == _captured["bytes"], "binary round trip preserves exact bytes")
		var canonical := Ghost.encode(decoded["record"])
		_check(bool(canonical.get("ok", false)) and canonical["bytes"] == _captured["bytes"], "canonical re-encoding is byte-identical")
	var expected_size := Ghost.HEADER_BYTES + Ghost.IDENTITY_FIELDS.size() * 4 + _identity_byte_count() + 8 + 4 * Ghost.SAMPLE_BYTES + Ghost.HASH_BYTES
	_check(int(_captured["byte_count"]) == expected_size, "binary size matches exact structural layout")
	_check(int(_captured["byte_count"]) <= Ghost.MAX_SERIALIZED_BYTES, "capture obeys byte bound")


func _identity_contract() -> void:
	for field in Ghost.IDENTITY_FIELDS:
		var missing := IDENTITY.duplicate(true)
		missing.erase(field)
		_check(not Ghost.valid_identity(missing), "missing identity field refused: " + field)
		var empty := IDENTITY.duplicate(true)
		empty[field] = ""
		_check(not Ghost.valid_identity(empty), "empty identity field refused: " + field)
		var nonfinite_type := IDENTITY.duplicate(true)
		nonfinite_type[field] = 7
		_check(not Ghost.valid_identity(nonfinite_type), "non-string identity field refused: " + field)
	var extra := IDENTITY.duplicate(true)
	extra["unexpected"] = "value"
	_check(not Ghost.valid_identity(extra), "unknown identity field refused")
	var nul := IDENTITY.duplicate(true)
	nul["course_id"] = "course\nhidden"
	_check(not Ghost.valid_identity(nul), "control-character identity text refused")
	var overlong := IDENTITY.duplicate(true)
	overlong["configuration_hash"] = "x".repeat(Ghost.MAX_IDENTITY_BYTES + 1)
	_check(not Ghost.valid_identity(overlong), "overlong identity text refused")
	var wrong_mode := IDENTITY.duplicate(true)
	wrong_mode["mode"] = "quick_race"
	_check(not Ghost.valid_identity(wrong_mode), "non-Time-Attack identity refused")
	var wrong_configuration := IDENTITY.duplicate(true)
	wrong_configuration["configuration"] = "modified"
	_check(not Ghost.valid_identity(wrong_configuration), "unknown loadout configuration refused")
	_check(Ghost.valid_identity(_garage_identity()), "garage loadout identity accepted")


func _transform_contract() -> void:
	var valid := _transforms()
	var one_bad: Array = valid.duplicate()
	one_bad[1] = Transform3D(Basis.IDENTITY, Vector3(INF, 0, 0))
	_check(Ghost.capture(IDENTITY, 0, one_bad).get("code") == Ghost.Refusal.BAD_SHAPE, "infinite origin refused")
	one_bad[1] = Transform3D(Basis.IDENTITY, Vector3(NAN, 0, 0))
	_check(Ghost.capture(IDENTITY, 0, one_bad).get("code") == Ghost.Refusal.BAD_SHAPE, "NaN origin refused")
	one_bad[1] = Transform3D(Basis.IDENTITY.scaled(Vector3(2, 1, 1)), Vector3.ZERO)
	_check(Ghost.capture(IDENTITY, 0, one_bad).get("code") == Ghost.Refusal.BAD_SHAPE, "non-unit scale refused")
	one_bad[1] = Transform3D(Basis(Vector3.RIGHT, Vector3(1, 1, 0), Vector3.BACK), Vector3.ZERO)
	_check(Ghost.capture(IDENTITY, 0, one_bad).get("code") == Ghost.Refusal.BAD_SHAPE, "sheared basis refused")
	one_bad[1] = Transform3D(Basis(Vector3.LEFT, Vector3.UP, Vector3.BACK), Vector3.ZERO)
	_check(Ghost.capture(IDENTITY, 0, one_bad).get("code") == Ghost.Refusal.BAD_SHAPE, "mirrored basis refused")
	one_bad[1] = "not a transform"
	_check(Ghost.capture(IDENTITY, 0, one_bad).get("code") == Ghost.Refusal.BAD_SHAPE, "non-transform sample refused")
	var huge := valid.duplicate()
	huge[0] = Transform3D(Basis.IDENTITY, Vector3(Ghost.MAX_COORDINATE + 1, 0, 0))
	_check(Ghost.capture(IDENTITY, 0, huge).get("code") == Ghost.Refusal.BAD_SHAPE, "out-of-bounds coordinate refused")
	var captured := Ghost.capture(IDENTITY, 0, valid)
	if bool(captured.get("ok", false)):
		for sample in captured["record"]["samples"]:
			_check(absf(sample["orientation"].length_squared() - 1.0) <= Ghost.ORIENTATION_NORM_TOLERANCE, "captured orientation remains normalized")


func _bounds_and_serialization() -> void:
	var valid := _transforms()
	_check(Ghost.capture(IDENTITY, 0, [valid[0]]).get("code") == Ghost.Refusal.BAD_RANGE, "single sample refused")
	var too_many: Array = []
	too_many.resize(Ghost.MAX_FRAMES + 1)
	for index in range(too_many.size()):
		too_many[index] = Transform3D.IDENTITY
	_check(Ghost.capture(IDENTITY, 0, too_many).get("code") == Ghost.Refusal.BAD_RANGE, "excess frame count refused before encoding")
	_check(Ghost.capture(IDENTITY, -1, valid).get("code") == Ghost.Refusal.BAD_RANGE, "negative start frame refused")
	_check(Ghost.capture(IDENTITY, Ghost.MAX_FRAME, valid).get("code") == Ghost.Refusal.BAD_RANGE, "frame overflow refused")
	_check(Ghost.capture(IDENTITY, 0, []).get("code") == Ghost.Refusal.BAD_RANGE, "empty capture refused")
	var oversized := PackedByteArray()
	oversized.resize(Ghost.MAX_SERIALIZED_BYTES + 1)
	_check(Ghost.deserialize(oversized).get("code") == Ghost.Refusal.BAD_RANGE, "oversized bytes refused before parsing")
	_check(Ghost.deserialize(PackedByteArray()).get("code") == Ghost.Refusal.BAD_RECORD, "empty bytes refused")
	var wrong_type := Ghost.capture(IDENTITY, 0, valid)
	if bool(wrong_type.get("ok", false)):
		var stale_record: Dictionary = wrong_type["record"].duplicate(true)
		stale_record["samples"][0]["origin"] = Vector3(9, 9, 9)
		_check(Ghost.encode(stale_record).get("code") == Ghost.Refusal.BAD_HASH, "mutated record with stale hash refused")
		var float_version: Dictionary = wrong_type["record"].duplicate(true)
		float_version["version"] = 1.0
		_check(Ghost.encode(float_version).get("code") == Ghost.Refusal.BAD_SCHEMA, "float schema version refused")
		var float_rate: Dictionary = wrong_type["record"].duplicate(true)
		float_rate["tick_rate_hz"] = 20.0
		_check(Ghost.encode(float_rate).get("code") == Ghost.Refusal.BAD_SCHEMA, "float tick rate refused")


func _corruption_contract() -> void:
	var bytes: PackedByteArray = _captured["bytes"]
	var truncated := bytes.duplicate()
	truncated.resize(bytes.size() - 1)
	_check(Ghost.deserialize(truncated).get("code") == Ghost.Refusal.BAD_SHAPE, "truncated bytes refused")
	var trailing := bytes.duplicate()
	trailing.append(0)
	_check(Ghost.deserialize(trailing).get("code") == Ghost.Refusal.BAD_SHAPE, "trailing byte refused")
	var bad_magic := bytes.duplicate()
	bad_magic[0] = 88
	_check(Ghost.deserialize(bad_magic).get("code") == Ghost.Refusal.BAD_SCHEMA, "bad magic refused")
	var bad_version := bytes.duplicate()
	bad_version.encode_u32(8, 99)
	_check(Ghost.deserialize(bad_version).get("code") == Ghost.Refusal.BAD_SCHEMA, "bad version refused")
	var bad_rate := bytes.duplicate()
	bad_rate.encode_u32(12, 60)
	_check(Ghost.deserialize(bad_rate).get("code") == Ghost.Refusal.BAD_SCHEMA, "bad tick rate refused")
	var bad_fields := bytes.duplicate()
	bad_fields.encode_u32(16, 8)
	_check(Ghost.deserialize(bad_fields).get("code") == Ghost.Refusal.BAD_SHAPE, "bad identity field count refused")
	var corrupt_payload := bytes.duplicate()
	corrupt_payload[_sample_offset()] ^= 1
	_check(Ghost.deserialize(corrupt_payload).get("code") == Ghost.Refusal.BAD_HASH, "payload corruption refused by exact hash")
	var corrupt_hash := bytes.duplicate()
	corrupt_hash[bytes.size() - 1] ^= 1
	_check(Ghost.deserialize(corrupt_hash).get("code") == Ghost.Refusal.BAD_HASH, "hash corruption refused")
	var bad_frame := bytes.duplicate()
	bad_frame.encode_u32(_sample_offset(), 121)
	bad_frame = _reseal(bad_frame)
	_check(Ghost.deserialize(bad_frame).get("code") == Ghost.Refusal.BAD_SHAPE, "validly sealed skipped frame refused")
	var bad_time := bytes.duplicate()
	bad_time.encode_u64(_sample_offset() + 4, 6_050_001)
	bad_time = _reseal(bad_time)
	_check(Ghost.deserialize(bad_time).get("code") == Ghost.Refusal.BAD_SHAPE, "validly sealed off-grid time refused")
	var bad_origin := bytes.duplicate()
	bad_origin.encode_float(_sample_offset() + 12, INF)
	bad_origin = _reseal(bad_origin)
	_check(Ghost.deserialize(bad_origin).get("code") == Ghost.Refusal.BAD_SHAPE, "validly sealed infinite origin refused")
	var bad_orientation := bytes.duplicate()
	bad_orientation.encode_float(_sample_offset() + 24, 0)
	bad_orientation.encode_float(_sample_offset() + 28, 0)
	bad_orientation.encode_float(_sample_offset() + 32, 0)
	bad_orientation.encode_float(_sample_offset() + 36, 0)
	bad_orientation = _reseal(bad_orientation)
	_check(Ghost.deserialize(bad_orientation).get("code") == Ghost.Refusal.BAD_SHAPE, "validly sealed zero orientation refused")
	var bad_norm := bytes.duplicate()
	bad_norm.encode_float(_sample_offset() + 36, 2.0)
	bad_norm = _reseal(bad_norm)
	_check(Ghost.deserialize(bad_norm).get("code") == Ghost.Refusal.BAD_SHAPE, "validly sealed non-normalized orientation refused")
	var bad_count := bytes.duplicate()
	bad_count.encode_u32(_count_offset(), 99)
	_check(Ghost.deserialize(bad_count).get("code") == Ghost.Refusal.BAD_SHAPE, "corrupt frame count refused")


func _playback_contract() -> void:
	var playback := Playback.new()
	var empty := playback.sample_at_frame(120.5)
	_check(bool(empty.get("ok", false)) and not bool(empty.get("visible", true)), "empty slot 0 ignores sampling")
	var selected := playback.select_ghost(_captured["bytes"], IDENTITY, 0)
	_check(bool(selected.get("ok", false)) and bool(selected.get("loaded", false)), "compatible ghost loads in slot 0")
	_check(playback.is_visible(), "selected ghost is visible")
	var exact := playback.sample_at_frame(121.0, 0)
	_check(bool(exact.get("visible", false)) and exact["transform"].origin.is_equal_approx(Vector3(10, 0, 0)), "exact sample position")
	var midpoint := playback.sample_at_frame(121.5, 0)
	var expected := Transform3D(Basis(Vector3.UP, PI * 0.75), Vector3(15, 0, 0))
	_check(bool(midpoint.get("visible", false)) and midpoint["transform"].origin.is_equal_approx(expected.origin), "position interpolates between committed samples")
	_check(midpoint["transform"].basis.is_equal_approx(expected.basis), "orientation uses shortest-arc interpolation")
	_check(not bool(midpoint.get("clamped", true)) and is_equal_approx(float(midpoint["weight"]), 0.5), "interior sample reports interpolation weight")
	var before := playback.sample_at_frame(119.0)
	var after := playback.sample_at_frame(124.0)
	_check(bool(before.get("clamped", false)) and before["transform"].origin.is_equal_approx(Vector3.ZERO), "playback clamps before first sample")
	_check(bool(after.get("clamped", false)) and after["transform"].origin.is_equal_approx(Vector3(30, 0, 0)), "playback clamps after last sample")
	_check(playback.sample_at_frame(INF).get("code") == Ghost.Refusal.BAD_RANGE, "nonfinite playback time refused")
	_check(playback.sample_at_frame(121.0, 1).get("code") == Ghost.Refusal.BAD_SLOT, "nonzero ghost slot refused")
	_check(playback.select_ghost(_captured["bytes"], IDENTITY, 1).get("code") == Ghost.Refusal.BAD_SLOT, "nonzero selection slot refused")
	_check(playback.is_visible(), "unsupported slot does not disturb slot 0")
	var corrupt: PackedByteArray = _captured["bytes"].duplicate()
	corrupt[_sample_offset()] ^= 1
	_check(playback.select_ghost(corrupt, IDENTITY, 0).get("code") == Ghost.Refusal.BAD_HASH, "corrupt reselection refused")
	_check(playback.is_visible(), "corrupt reselection is atomic")
	for field in ["course_id", "course_revision", "car_id", "configuration", "configuration_hash", "assists", "handling_revision", "engine_revision"]:
		var stale := IDENTITY.duplicate(true)
		stale[field] = "garage" if field == "configuration" else "stale-" + field
		var ignored := playback.select_ghost(_captured["bytes"], stale, 0)
		_check(bool(ignored.get("ok", false)) and not bool(ignored.get("loaded", true)) and ignored.get("reason") == "incompatible_identity", "slot 0 ignores stale identity: " + field)
		_check(not playback.is_visible(), "stale identity clears prior ghost: " + field)
		var invisible := playback.sample_at_frame(121.0)
		_check(not bool(invisible.get("visible", true)), "stale identity cannot play old ghost: " + field)
		_check(playback.select_ghost(_captured["bytes"], IDENTITY, 0).get("loaded", false), "compatible ghost can be selected again")
	playback.clear()
	_check(not playback.is_visible() and not playback.sample_at_frame(121.0).get("visible", true), "clear removes only ghost")


func _transforms() -> Array:
	var yaws := [0.0, PI * 0.5, PI, PI * 1.5]
	var transforms: Array = []
	for index in range(4):
		transforms.append(Transform3D(Basis(Vector3.UP, yaws[index]), Vector3(index * 10.0, 0, 0)))
	return transforms


func _garage_identity() -> Dictionary:
	var identity := IDENTITY.duplicate(true)
	identity["configuration"] = "garage"
	identity["configuration_hash"] = "garage-preset-001"
	return identity


func _identity_byte_count() -> int:
	var total := 0
	for field in Ghost.IDENTITY_FIELDS:
		total += str(IDENTITY[field]).to_utf8_buffer().size()
	return total


func _sample_offset() -> int:
	return Ghost.HEADER_BYTES + Ghost.IDENTITY_FIELDS.size() * 4 + _identity_byte_count() + 8


func _count_offset() -> int:
	return _sample_offset() - 4


func _reseal(p_bytes: PackedByteArray) -> PackedByteArray:
	var body := p_bytes.duplicate()
	body.resize(p_bytes.size() - Ghost.HASH_BYTES)
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(body)
	body.append_array(context.finish())
	return body
