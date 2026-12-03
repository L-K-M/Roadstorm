class_name TimeAttackRecords
extends RefCounted
## Pure Time Attack record-book reduction. No files, clocks, scenes, ghosts,
## rewards or progression are touched. The caller publishes the returned
## ProfileSchemaV2 candidate through the normal optimistic profile session.
##
## A key is SHA-256 over sorted JSON of the complete record binding below.
## Dictionary insertion order cannot affect it. Records are never evicted:
## when all 32 slots are occupied, a new distinct key is refused explicitly.
## Equal and slower times leave the book and its transaction budget intact.

const Schema = preload("res://src/save/profile_schema_v2.gd")
const SessionCode = preload("res://src/modes/time_attack_session.gd")
const SCHEMA := "roadstorm.time_attack_records.v1"
const KEY_PREFIX := "ta1."
const STYLE_RULE_REVISION := "roadstorm.time_attack.style.v1"
const MAX_EVENT_SEQUENCE := 999_999_999_999
const BINDING_FIELDS := [
	"course_id", "car_id", "configuration", "configuration_hash", "assists",
	"course_revision", "handling_revision", "timer_rule_revision", "style_rule_revision",
]
const SNAPSHOT_KEYS := [
	"schema", "state", "clock_us", "identity", "identity_hash", "route_gate_indices",
	"next_route_ordinal", "accepted_gate_indices", "lap_start_us", "lap_time_us",
	"last_invalidation", "reference_revision", "medal_status", "thresholds_us",
	"medal", "rejected", "credits",
]


## p_event_id is the profile's global `event-NNNNNNNNNNNN` transaction ID and
## must equal next_event_sequence for a new attempt. An already-applied ID is
## an idempotent no-op. Other stale or future IDs are refused without writes.
## Returns {ok, code, message, disposition, record_key, profile?}. `profile`
## is present when a record changes and is already
## validated and sealed. An idempotent duplicate returns no candidate.
static func record_attempt(p_profile: Variant, p_snapshot: Variant, p_event_id: Variant) -> Dictionary:
	var checked := Schema.validate(p_profile)
	if not checked.ok:
		return _result(false, checked.code, checked.message, "refused")
	var profile: Dictionary = checked.profile
	var event_error := _validate_event(profile, p_event_id)
	if not str(event_error.get("code", "")).is_empty():
		return _result(false, event_error["code"], event_error["error"], "refused")
	if profile["applied_transaction_ids"].has(p_event_id):
		return _result(true, "already_applied", "Event was already applied.", "duplicate")
	var snapshot_error := _validate_snapshot(p_snapshot)
	if not str(snapshot_error.get("code", "")).is_empty():
		return _result(false, snapshot_error["code"], snapshot_error["error"], "refused")
	var snapshot: Dictionary = p_snapshot
	var identity: Dictionary = snapshot["identity"]
	if not profile["unlocked_car_ids"].has(identity["car_id"]):
		return _result(false, "car_not_unlocked", "Time Attack records require an unlocked car.", "refused")
	var binding := _binding_for(identity)
	var record_key := _key_for(binding)
	var records: Dictionary = profile["records"]
	if records.has(record_key) and not _same_binding(records[record_key], binding):
		# A hash collision or semantically foreign entry must not be overwritten.
		return _result(false, "record_key_conflict", "Existing key has a different record binding.", "refused")
	var time_ms := milliseconds_for(int(snapshot["lap_time_us"]))
	if records.has(record_key) and time_ms >= int(records[record_key]["time_ms"]):
		var unchanged := _result(true, "not_faster", "Existing personal best retained.", "no_op")
		unchanged["record_key"] = record_key
		return unchanged
	if not records.has(record_key) and records.size() >= Schema.MAX_RECORDS:
		return _result(false, "record_capacity", "Record book is full; no record was evicted.", "refused")
	if profile["applied_transaction_ids"].size() >= Schema.MAX_APPLIED_TRANSACTIONS:
		return _result(false, "transaction_capacity", "Applied transaction limit reached; no event was consumed.", "refused")
	var next := profile.duplicate(true)
	next["records"][record_key] = _record_for(binding, time_ms, int(profile["next_event_sequence"]))
	next["ghost_index"].erase(record_key)
	next["applied_transaction_ids"].append(str(p_event_id))
	next["next_event_sequence"] = int(profile["next_event_sequence"]) + 1
	next["checksum"] = ""
	var sealed := Schema.seal(next)
	if not sealed.ok:
		return _result(false, sealed.code, sealed.message, "refused")
	var accepted := _result(true, "recorded", "Personal best saved.", "recorded")
	accepted["record_key"] = record_key
	accepted["profile"] = sealed.profile
	return accepted


@warning_ignore("integer_division")
static func milliseconds_for(lap_time_us: int) -> int:
	return maxi(1, (lap_time_us + 500) / 1000)


static func key_for_validated_identity(identity: Dictionary) -> String:
	return _key_for(_binding_for(identity))


static func _validate_event(p_profile: Dictionary, p_event_id: Variant) -> Dictionary:
	if not p_event_id is String or not RegEx.create_from_string("^event-[0-9]{12}$").search(p_event_id):
		return _failure("bad_event_id", "event_id must be event-NNNNNNNNNNNN.")
	if p_profile["applied_transaction_ids"].has(p_event_id):
		return {}
	# The v2 transaction ID grammar has exactly twelve decimal digits.
	if int(p_profile["next_event_sequence"]) >= MAX_EVENT_SEQUENCE:
		return _failure("event_sequence_exhausted", "No representable event sequence remains.")
	if p_event_id != "event-%012d" % int(p_profile["next_event_sequence"]):
		return _failure("event_sequence_mismatch", "New event_id must equal the profile's next_event_sequence.")
	return {}


static func _validate_snapshot(p_value: Variant) -> Dictionary:
	if not p_value is Dictionary:
		return _failure("bad_snapshot", "snapshot must be a dictionary.")
	var snapshot: Dictionary = p_value
	if snapshot.size() != SNAPSHOT_KEYS.size():
		return _failure("bad_snapshot", "snapshot must contain exactly the TimeAttackSession fields.")
	for field in SNAPSHOT_KEYS:
		if not snapshot.has(field):
			return _failure("bad_snapshot", "Missing snapshot field: " + field + ".")
	if snapshot["schema"] != SessionCode.SCHEMA or snapshot["state"] != "completed":
		return _failure("attempt_not_completed", "Only completed TimeAttackSession snapshots are recordable.")
	if not snapshot["credits"] is int or snapshot["credits"] != 0:
		return _failure("bad_snapshot", "Time Attack snapshots must grant zero credits.")
	if snapshot["last_invalidation"] != "":
		return _failure("attempt_not_completed", "Invalidated attempts cannot set records.")
	var loaded := SessionCode.from_dictionary(snapshot["identity"], snapshot["route_gate_indices"])
	if not loaded["ok"]:
		return _failure("bad_snapshot", "Snapshot identity or route is invalid.")
	if snapshot["identity_hash"] != loaded["session"].snapshot()["identity_hash"]:
		return _failure("bad_snapshot", "Snapshot identity_hash does not match its identity.")
	var route: Array = snapshot["route_gate_indices"]
	if snapshot["accepted_gate_indices"] != route or snapshot["next_route_ordinal"] != route.size():
		return _failure("bad_snapshot", "Completed snapshot must contain the entire ordered route exactly once.")
	for field in ["clock_us", "lap_start_us", "lap_time_us", "next_route_ordinal"]:
		if not snapshot[field] is int:
			return _failure("bad_snapshot", field + " must be an integer.")
	if snapshot["lap_start_us"] < 0 or snapshot["clock_us"] < snapshot["lap_start_us"]:
		return _failure("bad_snapshot", "Snapshot clock is inconsistent with its flying start.")
	if snapshot["lap_time_us"] <= 0 or snapshot["lap_time_us"] != snapshot["clock_us"] - snapshot["lap_start_us"] \
			or snapshot["lap_time_us"] > SessionCode.MAX_DURATION_US:
		return _failure("bad_snapshot", "lap_time_us must be the positive bounded crossing interval.")
	return {}


static func _binding_for(p_identity: Dictionary) -> Dictionary:
	return {
		"course_id": p_identity["course_id"],
		"car_id": p_identity["car_id"],
		"configuration": p_identity["configuration"],
		"configuration_hash": p_identity["configuration_hash"],
		"assists": p_identity["assists"],
		"course_revision": p_identity["course_revision"],
		"handling_revision": p_identity["handling_revision"],
		"timer_rule_revision": Schema.sha256_text(SessionCode.SCHEMA + "\n" + p_identity["engine_revision"]),
		"style_rule_revision": STYLE_RULE_REVISION,
	}


static func _record_for(p_binding: Dictionary, time_ms: int, p_event_sequence: int) -> Dictionary:
	var record := p_binding.duplicate(true)
	record.erase("course_id")
	record.erase("configuration")
	record["time_ms"] = time_ms
	record["event_sequence"] = p_event_sequence
	return record


static func _same_binding(p_record: Dictionary, p_binding: Dictionary) -> bool:
	for field in BINDING_FIELDS:
		if not Schema.RECORD_KEYS.has(field):
			continue
		if p_record[field] != p_binding[field]:
			return false
	return true


static func _key_for(p_binding: Dictionary) -> String:
	return KEY_PREFIX + Schema.sha256_text(JSON.stringify(p_binding, "", true, true))


static func _failure(p_code: String, p_message: String) -> Dictionary:
	return {"code": p_code, "error": p_message}


static func _result(p_ok: bool, p_code: String, p_message: String, p_disposition: String) -> Dictionary:
	return {"ok": p_ok, "code": p_code, "message": p_message, "disposition": p_disposition}
