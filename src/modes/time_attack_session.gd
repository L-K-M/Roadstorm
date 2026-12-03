class_name TimeAttackSession
extends RefCounted
## Pure deterministic Time Attack rules. The caller supplies accepted route
## sweeps and absolute race microseconds; this component owns no scene, physics,
## persistence, ghost storage or rewards. Route gate indices are physical IDs,
## while next_route_ordinal is the separate ordered timing position.

const SCHEMA := "roadstorm.time_attack_session.v1"
const REFERENCE_SCHEMA := "roadstorm.time_attack_reference.v1"
const CONFIG_FIELDS := [
	"mode", "car_id", "configuration", "configuration_hash", "assists",
	"course_id", "course_revision", "handling_revision", "engine_revision",
]
const STANDARD_CAR := "car.balanced_starter"
const STANDARD_ASSISTS := "standard"
const MEDAL_FACTOR_HUNDREDTHS := {"bronze": 125, "silver": 112, "gold": 105}
const MAX_CROSSING_SAMPLES := 64
# Stormpeak's authored progress route includes more than 64 gates.
const MAX_GATES := 128
const MAX_DURATION_US := 86_400_000_000
const CREDITS := 0

enum State {
	RUN_UP,
	RUNNING,
	COMPLETED,
	INVALID,
}

enum Rejection {
	MALFORMED,
	NON_TRAVEL,
	OUTSIDE_TICK,
	REVERSED_TIME,
}

const REJECTION_NAMES := ["malformed", "non_travel", "outside_tick", "reversed_time"]

var state: State = State.RUN_UP
var _config: Dictionary = {}
var _route_gate_indices: Array[int] = []
var _reference: Dictionary = {}
var _thresholds_us: Dictionary = {}
var _clock_us := 0
var _lap_start_us := -1
var _lap_time_us := -1
var _next_route_ordinal := 0
var _accepted_gate_indices: Array[int] = []
var _last_invalidation := ""
var _medal := "none"
var _identity_hash := ""


## p_route_gate_indices is in crossing order and starts/ends with the same
## physical finish gate. p_reference may be null, which reports pending medals;
## a supplied reference must be an explicit, measured, exactly matching record.
static func from_dictionary(
	p_config: Variant,
	p_route_gate_indices: Variant,
	p_reference: Variant = null
) -> Dictionary:
	var config_error := _validate_config(p_config)
	if not str(config_error.get("code", "")).is_empty():
		return config_error
	var route_error := _validate_route(p_route_gate_indices)
	if not str(route_error.get("code", "")).is_empty():
		return route_error
	var reference_error := _validate_reference(p_reference, p_config)
	if not str(reference_error.get("code", "")).is_empty():
		return reference_error
	var session := new()
	session._config = (p_config as Dictionary).duplicate(true)
	session._route_gate_indices.assign(p_route_gate_indices)
	if p_reference != null:
		session._reference = (p_reference as Dictionary).duplicate(true)
		session._thresholds_us = _thresholds_for(int(p_reference["flying_lap_median_us"]))
	session._identity_hash = _hash_dictionary(session._config)
	return {"ok": true, "session": session}


## Consume one tick. Samples must be in nondecreasing absolute race time. A
## legal finish-line crossing starts the flying clock at that exact crossing;
## a later finish without every intermediate gate invalidates the attempt.
func consume_tick(p_crossings: Array, p_tick_end_us: int) -> Dictionary:
	if state in [State.COMPLETED, State.INVALID]:
		return snapshot()
	if typeof(p_tick_end_us) != TYPE_INT or p_tick_end_us < _clock_us or p_tick_end_us > MAX_DURATION_US:
		return _tick_refusal("bad_tick_time", "Tick end must be a nondecreasing bounded integer race time.")
	if p_crossings.size() > MAX_CROSSING_SAMPLES:
		return _tick_refusal("too_many_crossings", "Crossing sample count exceeds the limit.")
	var rejected: Array[Dictionary] = []
	var tick_start_us := _clock_us
	for index in range(p_crossings.size()):
		var sample := _decode_crossing(p_crossings[index])
		if not bool(sample.get("ok", false)):
			rejected.append(_rejection(index, Rejection.MALFORMED, str(sample["error"])))
			continue
		var gate_index: int = sample["gate_index"]
		var crossing_time_us: int = sample["crossing_time_us"]
		var motion_kind: int = sample["motion_kind"]
		if motion_kind != 0:
			rejected.append(_rejection(index, Rejection.NON_TRAVEL, "Only legal TRAVEL sweeps can cross gates."))
			if motion_kind == 3:
				_invalidate("reset")
				break
			continue
		if not bool(sample.get("forward", true)):
			_invalidate("reversed_crossing")
			break
		if crossing_time_us < tick_start_us or crossing_time_us > p_tick_end_us:
			rejected.append(_rejection(index, Rejection.OUTSIDE_TICK, "Crossing lies outside this tick."))
			continue
		if crossing_time_us < _clock_us:
			_invalidate("reversed_crossing")
			break
		_clock_us = crossing_time_us
		if state == State.RUN_UP:
			if gate_index != _route_gate_indices[0]:
				_invalidate("missed_start")
				break
			state = State.RUNNING
			_last_invalidation = ""
			_lap_start_us = crossing_time_us
			_accepted_gate_indices.append(gate_index)
			_next_route_ordinal = 1
			continue
		var expected_gate: int = _route_gate_indices[_next_route_ordinal]
		if gate_index != expected_gate:
			var skipped_finish := gate_index == _route_gate_indices[0] and _next_route_ordinal != _route_gate_indices.size() - 1
			_invalidate("skipped_gate" if skipped_finish or gate_index not in _accepted_gate_indices else "reversed_crossing")
			break
		_accepted_gate_indices.append(gate_index)
		_next_route_ordinal += 1
		if _next_route_ordinal == _route_gate_indices.size():
			_lap_time_us = crossing_time_us - _lap_start_us
			_medal = _medal_for(_lap_time_us)
			state = State.COMPLETED
			break
	if state == State.RUNNING or state == State.RUN_UP:
		_clock_us = p_tick_end_us
	return snapshot(rejected)


## A reset immediately discards the active attempt and returns to a fresh run-up.
func reset() -> Dictionary:
	_last_invalidation = "reset"
	state = State.RUN_UP
	_lap_start_us = -1
	_lap_time_us = -1
	_next_route_ordinal = 0
	_accepted_gate_indices.clear()
	_medal = "none"
	return snapshot()


func invalidate_missed_gate() -> void:
	if state == State.RUNNING or state == State.RUN_UP:
		_invalidate("missed_gate")


## Configuration changes cannot silently keep an active lap. The new identity
## invalidates the current attempt; reset() then begins its fresh run-up.
func reconfigure(p_config: Variant, p_reference: Variant = null) -> Dictionary:
	if state in [State.COMPLETED, State.INVALID]:
		return _tick_refusal("terminal_state", "Start a new session after a terminal attempt.")
	var config_error := _validate_config(p_config)
	if not str(config_error.get("code", "")).is_empty():
		return config_error
	var reference_error := _validate_reference(p_reference, p_config)
	if not str(reference_error.get("code", "")).is_empty():
		return reference_error
	var next_reference: Dictionary = {} if p_reference == null else p_reference
	if p_config == _config and next_reference == _reference:
		return snapshot()
	_config = (p_config as Dictionary).duplicate(true)
	_reference = next_reference.duplicate(true)
	_thresholds_us = {} if p_reference == null else _thresholds_for(int(p_reference["flying_lap_median_us"]))
	_identity_hash = _hash_dictionary(_config)
	_invalidate("config_changed")
	return snapshot()


func flying_elapsed_us() -> int:
	return _clock_us - _lap_start_us if _lap_start_us >= 0 else 0


func snapshot(p_rejected: Array[Dictionary] = []) -> Dictionary:
	var medal_status := "ineligible" if not _is_standard(_config) else ("pending" if _reference.is_empty() else "ready")
	return {
		"schema": SCHEMA,
		"state": _state_name(),
		"clock_us": _clock_us,
		"identity": _config.duplicate(true),
		"identity_hash": _identity_hash,
		"route_gate_indices": _route_gate_indices.duplicate(),
		"next_route_ordinal": _next_route_ordinal,
		"accepted_gate_indices": _accepted_gate_indices.duplicate(),
		"lap_start_us": _lap_start_us,
		"lap_time_us": _lap_time_us,
		"last_invalidation": _last_invalidation,
		"reference_revision": str(_reference.get("revision", "")),
		"medal_status": medal_status,
		"thresholds_us": _thresholds_us.duplicate(true),
		"medal": _medal,
		"rejected": p_rejected,
		"credits": CREDITS,
	}


func _decode_crossing(p_raw: Variant) -> Dictionary:
	if p_raw is Dictionary:
		var sample: Dictionary = p_raw
		for key in sample:
			if key not in ["gate_index", "crossing_time_us", "motion_kind", "forward"]:
				return {"ok": false, "error": "Unrecognized crossing field."}
		if typeof(sample.get("gate_index")) != TYPE_INT or typeof(sample.get("crossing_time_us")) != TYPE_INT:
			return {"ok": false, "error": "gate_index and crossing_time_us must be integers."}
		if sample.has("motion_kind") and typeof(sample["motion_kind"]) != TYPE_INT:
			return {"ok": false, "error": "motion_kind must be an integer."}
		if sample.has("forward") and typeof(sample["forward"]) != TYPE_BOOL:
			return {"ok": false, "error": "forward must be boolean."}
		return {
			"ok": true,
			"gate_index": sample["gate_index"],
			"crossing_time_us": sample["crossing_time_us"],
			"motion_kind": sample.get("motion_kind", 0),
			"forward": sample.get("forward", true),
		}
	if p_raw is Object and "gate_index" in p_raw and "crossing_time_us" in p_raw:
		if typeof(p_raw.gate_index) != TYPE_INT or typeof(p_raw.crossing_time_us) != TYPE_INT:
			return {"ok": false, "error": "Object crossing fields must be integers."}
		var motion_kind := 0
		if "motion_kind" in p_raw:
			if typeof(p_raw.motion_kind) != TYPE_INT:
				return {"ok": false, "error": "Object motion_kind must be an integer."}
			motion_kind = p_raw.motion_kind
		return {
			"ok": true, "gate_index": p_raw.gate_index,
			"crossing_time_us": p_raw.crossing_time_us, "motion_kind": motion_kind, "forward": true,
		}
	return {"ok": false, "error": "Crossing must be a dictionary or GateCrossing-shaped object."}


func _invalidate(p_reason: String) -> void:
	state = State.INVALID
	_last_invalidation = p_reason
	_lap_start_us = -1
	_lap_time_us = -1
	_next_route_ordinal = 0
	_accepted_gate_indices.clear()
	_medal = "none"


func _state_name() -> String:
	match state:
		State.RUN_UP:
			return "run_up"
		State.RUNNING:
			return "running"
		State.COMPLETED:
			return "completed"
		_:
			return "invalid"


func _medal_for(p_lap_time_us: int) -> String:
	if _thresholds_us.is_empty():
		return "pending" if _is_standard(_config) else "none"
	for medal in ["gold", "silver", "bronze"]:
		if p_lap_time_us <= int(_thresholds_us[medal]):
			return medal
	return "none"


static func _thresholds_for(p_median_us: int) -> Dictionary:
	var result := {}
	for medal in MEDAL_FACTOR_HUNDREDTHS:
		var factor: int = MEDAL_FACTOR_HUNDREDTHS[medal]
		# Exact integer round-half-up from 1.25/1.12/1.05, with no float clock.
		result[medal] = (p_median_us * factor + 50) / 100
	return result


static func _validate_config(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_DICTIONARY:
		return _refusal("bad_type", "config must be a dictionary")
	var config: Dictionary = p_value
	if config.size() != CONFIG_FIELDS.size():
		return _refusal("bad_config_fields", "config must contain exactly the identity fields")
	for key in CONFIG_FIELDS:
		if not config.has(key) or typeof(config[key]) != TYPE_STRING or str(config[key]).is_empty() or str(config[key]).length() > 200:
			return _refusal("bad_config", "%s must be a nonempty bounded string" % key)
	if config["mode"] != "time_attack":
		return _refusal("bad_mode", "mode must be time_attack")
	if config["configuration"] not in ["stock", "garage"]:
		return _refusal("bad_configuration", "configuration must be stock or garage")
	return {"ok": true}


static func _validate_route(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_ARRAY:
		return _refusal("bad_route", "route_gate_indices must be an integer array")
	if p_value.size() < 2 or p_value.size() > MAX_GATES:
		return _refusal("bad_route", "route needs a start/finish pair and at most %d gates" % MAX_GATES)
	var route: Array = p_value
	for value in route:
		if typeof(value) != TYPE_INT or value < 0:
			return _refusal("bad_route", "route gate indices must be nonnegative integers")
	if route[0] != route[-1]:
		return _refusal("bad_route", "first and last physical route gates must be the finish gate")
	for index in range(1, route.size() - 1):
		if route[index] == route[0]:
			return _refusal("bad_route", "intermediate gates cannot repeat the finish gate")
		if route.slice(1, index).has(route[index]):
			return _refusal("bad_route", "intermediate physical gates must be unique")
	return {"ok": true}


static func _validate_reference(p_value: Variant, p_config: Variant) -> Dictionary:
	if p_value == null:
		return {"ok": true}
	if typeof(p_value) != TYPE_DICTIONARY:
		return _refusal("bad_reference_type", "reference must be a dictionary or null")
	var reference: Dictionary = p_value
	if reference.get("schema", "") != REFERENCE_SCHEMA:
		return _refusal("bad_reference_schema", "unrecognized reference schema")
	if reference.get("measured", false) != true:
		return _refusal("unmeasured_reference", "reference must explicitly be measured")
	for field in ["revision", "provenance"]:
		if typeof(reference.get(field)) != TYPE_STRING or str(reference[field]).is_empty() or str(reference[field]).length() > 500:
			return _refusal("bad_reference_metadata", "%s must be a nonempty bounded string" % field)
	if typeof(reference.get("flying_lap_median_us")) != TYPE_INT or int(reference["flying_lap_median_us"]) <= 0 or int(reference["flying_lap_median_us"]) > MAX_DURATION_US:
		return _refusal("bad_reference_median", "flying_lap_median_us must be a positive bounded integer")
	if typeof(reference.get("binding")) != TYPE_DICTIONARY:
		return _refusal("bad_binding", "reference binding must be a dictionary")
	var binding: Dictionary = reference["binding"]
	if binding.size() != CONFIG_FIELDS.size():
		return _refusal("bad_binding", "reference binding is incomplete")
	for key in CONFIG_FIELDS:
		if not binding.has(key) or binding[key] != p_config[key]:
			return _refusal("binding_mismatch", "reference binding differs at " + key)
	if not _is_standard(p_config):
		return _refusal("standard_medals_only", "Only the stock balanced starter with Standard assists has a standard medal reference.")
	return {"ok": true}


static func _is_standard(p_config: Dictionary) -> bool:
	return p_config.get("car_id") == STANDARD_CAR and p_config.get("configuration") == "stock" \
		and p_config.get("assists") == STANDARD_ASSISTS


static func _hash_dictionary(p_value: Dictionary) -> String:
	return JSON.stringify(p_value, "", true, true).sha256_text()


static func _rejection(p_index: int, p_code: Rejection, p_detail: String) -> Dictionary:
	return {"sample_index": p_index, "code": REJECTION_NAMES[p_code], "detail": p_detail}


static func _refusal(p_code: String, p_error: String) -> Dictionary:
	return {"ok": false, "code": p_code, "error": p_error}


func _tick_refusal(p_code: String, p_error: String) -> Dictionary:
	var result := snapshot()
	result["ok"] = false
	result["code"] = p_code
	result["error"] = p_error
	return result
