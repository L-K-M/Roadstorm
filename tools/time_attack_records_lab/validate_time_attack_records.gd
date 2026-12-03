extends SceneTree
## Pure record-book checks against real pinned headless Godot. All timings,
## identities and profile transactions are synthetic contract fixtures.

const Records := preload("res://src/modes/time_attack_records.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const Session := preload("res://src/modes/time_attack_session.gd")
const Fixture := preload("res://tools/time_attack_records_lab/fixture.gd")

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_fastest_ties_and_rounding()
	_invalid_attempts_and_snapshots()
	_distinct_bindings_and_order_independence()
	_events_idempotence_and_capacity()
	_detachment_and_preservation()
	_replacing_best_detaches_previous_ghost()
	print("TIME_ATTACK_RECORDS_LAB_SUMMARY ", JSON.stringify({
		"schema": "roadstorm.time_attack_records_lab.summary.v1",
		"pass": _failures.is_empty(), "checks": _checks,
		"checks_failed": _failures.size(), "failures": _failures,
	}))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check(p_condition: bool, p_label: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_label)
		printerr("FAIL: " + p_label)


func _fastest_ties_and_rounding() -> void:
	var profile := Fixture.profile()
	var slow := Records.record_attempt(profile, Fixture.complete(60_500), Fixture.event(1))
	_check(slow.ok and slow["disposition"] == "recorded", "first completed attempt recorded")
	_check(slow["profile"]["records"][slow["record_key"]]["time_ms"] == 61, "half a millisecond rounds up")
	_check(Schema.validate(slow["profile"]).ok, "recorded candidate is schema-valid and sealed")
	var fast := Records.record_attempt(slow["profile"], Fixture.complete(59_999), Fixture.event(2))
	_check(fast.ok and fast["profile"]["records"][fast["record_key"]]["time_ms"] == 60, "strictly faster attempt replaces record")
	_check(fast["profile"]["records"][fast["record_key"]]["event_sequence"] == 2, "record stores accepted event sequence")
	var tie := Records.record_attempt(fast["profile"], Fixture.complete(60_000), Fixture.event(3))
	_check(tie.ok and tie["disposition"] == "no_op" and not tie.has("profile"), "equal time is a no-op without a profile write")
	var slower := Records.record_attempt(fast["profile"], Fixture.complete(60_600), Fixture.event(3))
	_check(slower.ok and slower["code"] == "not_faster" and not slower.has("profile"), "slower attempt cannot consume a transaction slot")
	_check(fast["profile"]["next_event_sequence"] == 3 and Schema.validate(fast["profile"]).ok, "no-ops preserve the saved sequence and seal")
	var within_ms := Records.record_attempt(fast["profile"], Fixture.complete(59_550), Fixture.event(3))
	_check(within_ms["disposition"] == "no_op", "sub-millisecond gain cannot beat equal rounded record")
	var both_zero := Records.record_attempt(profile, Fixture.complete(1), Fixture.event(1))
	_check(both_zero["profile"]["records"][both_zero["record_key"]]["time_ms"] == 1, "positive sub-millisecond lap remains a positive record")
	_check(profile["records"].is_empty() and profile["next_event_sequence"] == 1, "input profile never mutated by successful reduction")


func _invalid_attempts_and_snapshots() -> void:
	var profile := Fixture.profile()
	for state in ["run_up", "running", "invalid"]:
		var refused := Records.record_attempt(profile, Fixture.session_state(state), Fixture.event(1))
		_check(not refused.ok and refused["code"] == "attempt_not_completed", state + " snapshot refused")
	var completed := Fixture.complete(50_000)
	var mutations := [
		["credits", 1], ["credits", false], ["lap_time_us", 0], ["lap_time_us", -1],
		["lap_time_us", 49_999], ["lap_time_us", 1.5], ["clock_us", 49_999],
		["identity_hash", "0".repeat(64)], ["last_invalidation", "reset"],
		["accepted_gate_indices", [41, 7, 41]], ["next_route_ordinal", 3],
		["schema", "roadstorm.time_attack_session.v0"], ["lap_start_us", -1],
	]
	for mutation in mutations:
		var bad := completed.duplicate(true)
		bad[mutation[0]] = mutation[1]
		var refused := Records.record_attempt(profile, bad, Fixture.event(1))
		_check(not refused.ok and refused["disposition"] == "refused", "tampered " + str(mutation[0]) + "=" + str(mutation[1]) + " refused")
	for field in Records.SNAPSHOT_KEYS:
		var missing := completed.duplicate(true)
		missing.erase(field)
		_check(not Records.record_attempt(profile, missing, Fixture.event(1)).ok, "missing snapshot field " + field + " refused")
	var extra := completed.duplicate(true)
	extra["extra"] = 1
	_check(not Records.record_attempt(profile, extra, Fixture.event(1)).ok, "extra snapshot field refused")
	var forged_identity := completed.duplicate(true)
	forged_identity["identity"]["course_revision"] = "forged"
	_check(Records.record_attempt(profile, forged_identity, Fixture.event(1))["code"] == "bad_snapshot", "forged identity hash refused")
	_check(Records.record_attempt(profile, null, Fixture.event(1))["code"] == "bad_snapshot", "null snapshot refused")
	_check(Records.record_attempt({}, completed, Fixture.event(1))["code"] == "invalid_schema", "invalid profile refused")
	var locked := Fixture.profile()
	locked.erase("car.balanced_starter")
	locked["unlocked_car_ids"].erase("car.balanced_starter")
	locked["upgrades"].erase("car.balanced_starter")
	locked["checksum"] = ""
	_check(not Schema.seal(locked).ok, "locked fixture must remain schema-valid")
	# Use a valid locked-car profile: Sparrow is unlocked, Trailbox is not.
	var locked_profile := Fixture.profile()
	locked_profile["unlocked_car_ids"].erase("car.trailbox")
	locked_profile["checksum"] = ""
	var locked_sealed := Schema.seal(locked_profile)
	_check(locked_sealed.ok, "schema accepts starter-only profile")
	var locked_attempt := Fixture.complete_with_config(50_000, {"car_id": "car.trailbox"})
	_check(Records.record_attempt(locked_sealed.profile, locked_attempt, Fixture.event(1))["code"] == "car_not_unlocked", "locked car record refused")
	_check(profile["next_event_sequence"] == 1 and profile["records"].is_empty(), "all refusals leave profile unchanged")


func _distinct_bindings_and_order_independence() -> void:
	var base := Fixture.profile()
	var snapshot := Fixture.complete(50_000)
	var reversed_identity := {}
	var keys: Array = snapshot["identity"].keys()
	keys.reverse()
	for key in keys:
		reversed_identity[key] = snapshot["identity"][key]
	var reordered := snapshot.duplicate(true)
	reordered["identity"] = reversed_identity
	var first := Records.record_attempt(base, snapshot, Fixture.event(1))
	var second := Records.record_attempt(base, reordered, Fixture.event(1))
	_check(first["record_key"] == second["record_key"], "same identity has order-independent key")
	_check(first["record_key"].length() == 68 and first["record_key"].begins_with("ta1."), "bounded prefixed SHA-256 key")
	_check(Schema.validate(first["profile"]).ok, "canonical candidate schema-valid")
	var variations := [
		{"course_id": "course.other"}, {"car_id": "car.sparrow"},
		{"configuration": "garage"}, {"configuration_hash": "other-loadout"},
		{"assists": "strong"}, {"course_revision": "course-r2"},
		{"handling_revision": "handling-r2"}, {"engine_revision": "engine-r2"},
	]
	var all_keys := [first["record_key"]]
	for variation in variations:
		var result := Records.record_attempt(first["profile"], Fixture.complete_with_config(50_000, variation), Fixture.event(2))
		_check(result.ok and not all_keys.has(result.get("record_key", "")), "distinct binding " + str(variation))
		if result.ok:
			all_keys.append(result["record_key"])
	_check(first["profile"]["records"].size() + variations.size() == 9, "different bindings never overwrite one another")
	var wrong_mode := Fixture.complete(50_000).duplicate(true)
	wrong_mode["identity"]["mode"] = "quick_race"
	_check(Records.record_attempt(first["profile"], wrong_mode, Fixture.event(2))["code"] == "bad_snapshot", "non-Time-Attack identity refused")
	var foreign: Dictionary = first["profile"].duplicate(true)
	foreign["records"][first["record_key"]]["configuration_hash"] = "foreign"
	foreign["checksum"] = Schema.checksum_for(foreign)
	_check(Records.record_attempt(foreign, snapshot, Fixture.event(2))["code"] == "record_key_conflict", "foreign same-key entry never overwritten")
	var long_identity := Fixture.complete_with_config(50_000, {"configuration_hash": "x".repeat(65)})
	_check(not Records.record_attempt(base, long_identity, Fixture.event(1)).ok, "identity that cannot fit v2 record refused")


func _events_idempotence_and_capacity() -> void:
	var profile := Fixture.profile()
	var first := Records.record_attempt(profile, Fixture.complete(50_000), Fixture.event(1))
	var duplicate := Records.record_attempt(first["profile"], {"malformed": true}, Fixture.event(1))
	_check(duplicate.ok and duplicate["disposition"] == "duplicate" and not duplicate.has("profile"), "already-applied event is idempotent before snapshot use")
	_check(first["profile"]["applied_transaction_ids"] == ["event-000000000001"], "accepted event appended once")
	_check(first["profile"]["next_event_sequence"] == 2, "accepted event advances sequence exactly once")
	for event_id in ["event-000000000003", "event-000000000000", "event-1", "event-00000000001x", 2]:
		_check(not Records.record_attempt(first["profile"], Fixture.complete(40_000), event_id).ok, "bad event " + str(event_id) + " refused")
	var stale: Dictionary = first["profile"].duplicate(true)
	stale["applied_transaction_ids"].clear()
	stale["checksum"] = Schema.checksum_for(stale)
	_check(Records.record_attempt(stale, Fixture.complete(40_000), Fixture.event(1))["code"] == "event_sequence_mismatch", "unlisted stale event refused")
	var exhausted := Fixture.profile()
	exhausted["next_event_sequence"] = 999_999_999_999
	exhausted["checksum"] = Schema.checksum_for(exhausted)
	var overflow_result := Records.record_attempt(exhausted, Fixture.complete(40_000), Fixture.event(999_999_999_999))
	_check(overflow_result["code"] == "event_sequence_exhausted", "event overflow refused: " + str(overflow_result))
	var full := Fixture.full_profile()
	var new_key := Records.record_attempt(full, Fixture.complete_with_config(40_000, {"course_id": "course.new"}), Fixture.event(1))
	_check(not new_key.ok and new_key["code"] == "record_capacity", "full book refuses distinct key without eviction")
	_check(full["records"].size() == Schema.MAX_RECORDS, "capacity refusal retains every record")
	var existing_fast := Records.record_attempt(full, Fixture.complete_with_config(40_000, {"course_id": "course.fixture"}), Fixture.event(1))
	_check(existing_fast.ok and existing_fast["disposition"] == "recorded", "full book can still improve existing record: " + str(existing_fast))
	var transaction_full := Fixture.profile()
	transaction_full["next_event_sequence"] = 129
	for index in range(128):
		transaction_full["applied_transaction_ids"].append(Fixture.event(index + 1))
	transaction_full["checksum"] = Schema.checksum_for(transaction_full)
	_check(Schema.validate(transaction_full).ok, "full recent-receipt fixture schema-valid")
	var beyond_window := Records.record_attempt(transaction_full, Fixture.complete(40_000), Fixture.event(129))
	_check(beyond_window.ok and beyond_window["disposition"] == "recorded", "full receipt window does not block a real record")
	_check(beyond_window["profile"]["applied_transaction_ids"].size() == Schema.MAX_APPLIED_TRANSACTIONS, "receipt window stays bounded")
	_check(beyond_window["profile"]["applied_transaction_ids"].front() == Fixture.event(2), "only oldest actual receipt pruned")
	_check(Records.record_attempt(beyond_window["profile"], {"malformed": true}, Fixture.event(129)).get("disposition") == "duplicate", "newest receipt remains idempotent")
	_check(not Records.record_attempt(beyond_window["profile"], Fixture.complete(40_000), Fixture.event(1)).ok, "pruned receipt cannot be replayed")


func _detachment_and_preservation() -> void:
	var profile := Fixture.profile()
	profile["credits"] = 420
	profile["progress"]["races_completed"] = 7
	profile["progress"]["best_lap_ms"] = 123
	profile["ghost_index"]["fixture-ghost"] = {
		"path": "user://ghosts/fixture.bin", "course_id": "course.fixture",
		"car_id": "car.balanced_starter", "configuration_hash": "fixture-stock-000",
		"assists": "standard", "duration_ms": 50,
	}
	profile["checksum"] = ""
	var sealed := Schema.seal(profile)
	_check(sealed.ok, "preservation fixture schema-valid")
	var before := sealed.profile.duplicate(true)
	var result := Records.record_attempt(before, Fixture.complete(50_000), Fixture.event(1))
	_check(before == sealed.profile, "caller profile unchanged")
	_check(result["profile"] != before, "returned profile is a distinct object")
	for field in before:
		if field not in ["records", "applied_transaction_ids", "next_event_sequence", "checksum"]:
			_check(result["profile"][field] == before[field], "unrelated field preserved: " + field)
	_check(result["profile"]["ghost_index"] == before["ghost_index"], "previous ghosts preserved")
	_check(result["profile"]["credits"] == 420 and result["profile"]["progress"] == before["progress"], "no credits or progression credited")
	result["profile"]["ghost_index"].clear()
	result["profile"]["settings"]["units"] = "imperial"
	_check(before["ghost_index"].size() == 1 and before["settings"]["units"] == "metric", "deep detachment protects caller nested state")
	var snapshot := Fixture.complete(40_000)
	var snapshot_before := snapshot.duplicate(true)
	Records.record_attempt(before, snapshot, Fixture.event(1))
	_check(snapshot == snapshot_before, "snapshot never mutated")
	var record: Dictionary = result["profile"]["records"].values()[0]
	_check(record["timer_rule_revision"] == Schema.sha256_text(TimeAttackSession.SCHEMA + "\n" + Fixture.CONFIG["engine_revision"]),
		"timer and engine revisions are jointly bound")
	_check(record["style_rule_revision"] == Records.STYLE_RULE_REVISION, "style revision explicit and fixed")
	_check(record.has("course_id") == false and record.has("configuration") == false, "v2 record shape preserved without new fields")

func _replacing_best_detaches_previous_ghost() -> void:
	var first := Records.record_attempt(Fixture.profile(), Fixture.complete(60_000), Fixture.event(1))
	var previous: Dictionary = first["profile"]
	var key: String = first["record_key"]
	previous["ghost_index"][key] = {
		"path": "user://ghosts/fixture.bin", "course_id": "course.fixture",
		"car_id": "car.balanced_starter", "configuration_hash": "fixture-stock-000",
		"assists": "standard", "duration_ms": 60,
	}
	previous["checksum"] = Schema.checksum_for(previous)
	var equal := Records.record_attempt(previous, Fixture.complete(60_000), Fixture.event(2))
	_check(equal["disposition"] == "no_op" and previous["ghost_index"].has(key),
		"an equal best preserves the ghost already saved for that time")
	var faster := Records.record_attempt(previous, Fixture.complete(50_000), Fixture.event(2))
	_check(faster.ok and not faster["profile"]["ghost_index"].has(key) and previous["ghost_index"].has(key),
		"a faster record detaches the older ghost if a replacement cannot be published")
