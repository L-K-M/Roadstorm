class_name PendingResultReconcileChecks
extends RefCounted

const Reconcile = preload("res://src/save/pending_result_reconcile.gd")
const Schema = preload("res://src/save/profile_schema_v2.gd")
const Store = preload("res://src/save/profile_store.gd")
const BindingPreset = preload("res://src/input/binding_preset.gd")

var checks := 0
var failures: Array[String] = []
var cases: Array[Dictionary] = []


func run(intentional_failure := false) -> Dictionary:
	checks = 0
	failures.clear()
	cases.clear()
	if intentional_failure:
		_record_case("intentional_failure", func() -> void: _check(false, "deliberate failure proof"))
	else:
		var calls := [
			Callable(self, "_already_applied"),
			Callable(self, "_retry"),
			Callable(self, "_duplicate_calls"),
			Callable(self, "_record_not_created"),
			Callable(self, "_default_recovery_fails_closed"),
			Callable(self, "_recovery_prerequisites"),
			Callable(self, "_transaction_id_not_enough"),
			Callable(self, "_changed_candidate"),
			Callable(self, "_frozen_record"),
			Callable(self, "_non_v2_refused"),
			Callable(self, "_stale_current"),
			Callable(self, "_newer_current"),
			Callable(self, "_same_generation_conflicts"),
			Callable(self, "_identity_mismatch"),
			Callable(self, "_invalid_transition"),
			Callable(self, "_invalid_values"),
			Callable(self, "_integrity_before_canonicalization"),
			Callable(self, "_nested_key_order"),
			Callable(self, "_container_changes_hold"),
			Callable(self, "_array_order_matters"),
			Callable(self, "_generation_limits"),
			Callable(self, "_volume_normalization"),
			Callable(self, "_derivation_not_proven"),
			Callable(self, "_canonical_key_order"),
			Callable(self, "_immutable_inputs"),
		]
		for call in calls:
			_record_case(str(call.get_method()), call)
	var summary := {
		"schema": "roadstorm.pending_result_reconcile.summary.v1",
		"pass": failures.is_empty(),
		"cases": cases.size(),
		"checks": checks,
		"checks_failed": failures.size(),
		"results": cases,
	}
	print("PENDING_RECONCILE_SUMMARY ", JSON.stringify(summary))
	return summary


func _record_case(case_name: String, call: Callable) -> void:
	var before := checks
	var before_failures := failures.size()
	call.call()
	var result := {"case": case_name, "checks": checks - before, "checks_failed": 0, "pass": true}
	if failures.size() > before_failures:
		result["checks_failed"] = failures.size() - before_failures
		result["pass"] = false
		result["failures"] = failures.slice(before_failures)
	cases.append(result)
	print("PENDING_RECONCILE_CASE ", JSON.stringify(result))


func _already_applied() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var result := _decide(pending, pending.candidate())
	_expect(result, Reconcile.ALREADY_APPLIED, true, "already_applied", "exact candidate is already applied")


func _retry() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var result := _decide(pending, pending.baseline())
	_expect(result, Reconcile.RETRY, true, "retry", "exact baseline permits retry")


func _duplicate_calls() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var first_applied := _decide(pending, pending.candidate())
	var second_applied := _decide(pending, pending.candidate())
	_expect(first_applied, Reconcile.ALREADY_APPLIED, true, "already_applied", "first applied call")
	_expect(second_applied, Reconcile.ALREADY_APPLIED, true, "already_applied", "duplicate applied call")
	var first_retry := _decide(pending, pending.baseline())
	var second_retry := _decide(pending, pending.baseline())
	_expect(first_retry, Reconcile.RETRY, true, "retry", "first retry call")
	_expect(second_retry, Reconcile.RETRY, true, "retry", "duplicate retry call")


func _record_not_created() -> void:
	var pending := Reconcile.new()
	var result := pending.reconcile(_profile(8, true))
	_expect(result, Reconcile.HOLD, false, Reconcile.RECORD_NOT_CREATED, "reconciliation before creation refuses")
	_check(pending.baseline().is_empty(), "uncreated record exposes no baseline")
	_check(pending.candidate().is_empty(), "uncreated record exposes no candidate")


func _default_recovery_fails_closed() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var result := pending.reconcile(pending.candidate())
	_expect(result, Reconcile.HOLD, false, Reconcile.RECOVERY_NOT_PROVEN, "missing recovery proof fails closed")


func _recovery_prerequisites() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	_expect(pending.reconcile(pending.candidate(), Reconcile.RecoveryStatus.UNVERIFIED), Reconcile.HOLD, false, Reconcile.RECOVERY_NOT_PROVEN, "unverified candidate cannot be acknowledged")
	_expect(pending.reconcile(pending.candidate(), Reconcile.RecoveryStatus.INCOMPLETE), Reconcile.HOLD, false, Reconcile.RECOVERY_INCOMPLETE, "incomplete candidate cannot be acknowledged")
	_expect(pending.reconcile(pending.candidate(), Reconcile.RecoveryStatus.CONFLICTED), Reconcile.HOLD, false, Reconcile.RECOVERY_CONFLICTED, "conflicted candidate cannot be acknowledged")
	_expect(pending.reconcile(pending.baseline(), Reconcile.RecoveryStatus.CONFLICTED), Reconcile.HOLD, false, Reconcile.RECOVERY_CONFLICTED, "older readable conflict snapshot cannot authorize retry")


func _transaction_id_not_enough() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var receipt_only := _profile(7)
	receipt_only["applied_transaction_ids"] = ["event-000000000001"]
	receipt_only["next_event_sequence"] = 2
	var result := _decide(pending, _reseal(receipt_only))
	_expect(result, Reconcile.HOLD, false, Reconcile.HOLD_CURRENT_CONFLICTING, "transaction ID alone never proves publication")


func _changed_candidate() -> void:
	var baseline := _profile(7)
	var candidate := _profile(8, true)
	var pending := _create(baseline, candidate)
	_expect(_decide(pending, baseline), Reconcile.RETRY, true, "retry", "initial baseline retry")
	var changed := _profile(8, true)
	changed["credits"] += 1
	changed = _reseal(changed)
	var substitution := pending.create_from_trusted_derivation(baseline, changed)
	_expect_creation(substitution, false, Reconcile.RECORD_ALREADY_CREATED, "changed candidate cannot replace the pending record")
	_expect(_decide(pending, changed), Reconcile.HOLD, false, Reconcile.HOLD_CURRENT_CONFLICTING, "changed candidate cannot be substituted on retry")
	_expect(_decide(pending, baseline), Reconcile.RETRY, true, "retry", "original baseline still permits retry after substitution refusal")
	_expect(_decide(pending, candidate), Reconcile.ALREADY_APPLIED, true, "already_applied", "original candidate still matches after substitution refusal")
	_check(pending.candidate() == candidate, "substitution refusal retains the original candidate")


func _frozen_record() -> void:
	var baseline := _profile(7)
	var candidate := _profile(8, true)
	var baseline_before := baseline.duplicate(true)
	var candidate_before := candidate.duplicate(true)
	var pending := Reconcile.new()
	var created := pending.create_from_trusted_derivation(baseline, candidate)
	_check(created.ok, "frozen pending record creation succeeds")
	_check(created.baseline == baseline_before, "creation returns a detached baseline copy")
	_check(created.candidate == candidate_before, "creation returns a detached candidate copy")

	baseline["settings"]["music_volume"] = 0.1
	baseline["generation"] = 99
	candidate["credits"] = 999
	candidate["settings"]["units"] = "imperial"
	baseline = _profile(1, false, "replacement")
	candidate = _profile(2, true, "replacement")
	_check(pending.baseline() == baseline_before, "mutating and replacing original baseline cannot change stored baseline")
	_check(pending.candidate() == candidate_before, "mutating and replacing original candidate cannot change stored candidate")

	created.baseline["display_name"] = "Mutated Creation Copy"
	created.candidate["credits"] = -1
	var baseline_copy := pending.baseline()
	baseline_copy["generation"] = 0
	var candidate_copy := pending.candidate()
	candidate_copy["credits"] = -1
	var applied := _decide(pending, candidate_before)
	_expect(applied, Reconcile.ALREADY_APPLIED, true, "already_applied", "frozen candidate still matches after caller mutations")
	_check(applied.baseline == baseline_before, "applied result returns detached frozen baseline")
	_check(applied.candidate == candidate_before, "applied result returns detached frozen candidate")
	var recovered_before := _snapshot(candidate_before)
	applied.recovered["credits"] = -1
	_check(_snapshot(candidate_before) == recovered_before, "applied result returns detached recovered copy")
	applied.baseline["display_name"] = "Mutated Result Copy"
	applied.candidate["credits"] = -1
	var retry := _decide(pending, baseline_before)
	_expect(retry, Reconcile.RETRY, true, "retry", "frozen baseline still matches after caller mutations")
	_check(retry.baseline == baseline_before, "retry result returns detached frozen baseline")
	_check(retry.candidate == candidate_before, "retry result returns detached frozen candidate")
	_check(pending.candidate() == candidate_before, "mutating returned copies cannot change later candidate copies")


func _non_v2_refused() -> void:
	var baseline := _profile(7)
	var candidate := _profile(8, true)
	var v1 := _v1_profile()
	var creation := _creation(v1, candidate)
	_expect_creation(creation, false, Store.UNSUPPORTED_VERSION, "v1 baseline is not migrated for equality")
	creation = _creation(baseline, v1)
	_expect_creation(creation, false, Store.UNSUPPORTED_VERSION, "v1 candidate is not migrated for equality")
	var pending := _create(baseline, candidate)
	_expect(pending.reconcile(v1), Reconcile.HOLD, false, Store.UNSUPPORTED_VERSION, "v1 recovered profile is not migrated for equality")
	var markers := [
		["missing", _version_marker(candidate, null, true), Store.INVALID_SCHEMA],
		["string", _version_marker(candidate, "2"), Store.INVALID_SCHEMA],
		["boolean", _version_marker(candidate, true), Store.INVALID_SCHEMA],
		["null", _version_marker(candidate, null), Store.INVALID_SCHEMA],
		["float", _version_marker(candidate, 2.0), Store.INVALID_SCHEMA],
		["unsupported", _version_marker(candidate, 3), Store.UNSUPPORTED_VERSION],
	]
	for entry in markers:
		var marked: Dictionary = entry[1]
		var label := str(entry[0]) + " version marker"
		creation = _creation(baseline, marked)
		_expect_creation(creation, false, entry[2], label + " candidate refuses")
		_expect(pending.reconcile(marked), Reconcile.HOLD, false, entry[2], label + " recovered profile refuses")
	creation = _creation(_version_marker(baseline, null, true), candidate)
	_expect_creation(creation, false, Store.INVALID_SCHEMA, "missing baseline version marker refuses")


func _stale_current() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var result := _decide(pending, _profile(6))
	_expect(result, Reconcile.HOLD, false, Reconcile.HOLD_CURRENT_STALE, "older current profile holds")


func _newer_current() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var result := _decide(pending, _profile(9, true))
	_expect(result, Reconcile.HOLD, false, Reconcile.HOLD_CURRENT_NEWER, "newer current profile holds")


func _same_generation_conflicts() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var baseline_conflict := _profile(7)
	baseline_conflict["display_name"] = "Other Racer"
	var result := _decide(pending, _reseal(baseline_conflict))
	_expect(result, Reconcile.HOLD, false, Reconcile.HOLD_CURRENT_CONFLICTING, "same baseline generation conflict holds")
	var candidate_conflict := _profile(8, true)
	candidate_conflict["progress"]["best_lap_ms"] = 40000
	result = _decide(pending, _reseal(candidate_conflict))
	_expect(result, Reconcile.HOLD, false, Reconcile.HOLD_CURRENT_CONFLICTING, "same candidate generation conflict holds")


func _identity_mismatch() -> void:
	var baseline := _profile(7)
	var candidate := _profile(8, true)
	var other_candidate := _profile(8, true, "player_two")
	var creation := _creation(baseline, other_candidate)
	_expect_creation(creation, false, Reconcile.IDENTITY_MISMATCH, "candidate identity mismatch refuses")
	var pending := _create(baseline, candidate)
	var other_current := _profile(8, true, "player_two")
	var result := pending.reconcile(other_current)
	_expect(result, Reconcile.HOLD, false, Reconcile.IDENTITY_MISMATCH, "recovered identity mismatch refuses")


func _invalid_transition() -> void:
	var baseline := _profile(7)
	var same_generation := _profile(7, true)
	var creation := _creation(baseline, same_generation)
	_expect_creation(creation, false, Reconcile.INVALID_TRANSITION, "same-generation candidate refuses at creation")
	var skipped_generation := _profile(9, true)
	creation = _creation(baseline, skipped_generation)
	_expect_creation(creation, false, Reconcile.INVALID_TRANSITION, "skipped-generation candidate refuses at creation")


func _invalid_values() -> void:
	var baseline := _profile(7)
	var candidate := _profile(8, true)
	var bad_baseline := _profile(7)
	bad_baseline["settings"]["music_volume"] = 2.0
	bad_baseline["checksum"] = ""
	var creation := _creation(bad_baseline, candidate)
	_expect_creation(creation, false, Store.INVALID_SCHEMA, "invalid baseline value refuses")
	var bad_candidate := _profile(8, true)
	bad_candidate["generation"] = 0
	bad_candidate["checksum"] = ""
	creation = _creation(baseline, bad_candidate)
	_expect_creation(creation, false, Store.INVALID_SCHEMA, "invalid candidate value refuses")
	var pending := _create(baseline, candidate)
	var bad_current := _profile(8, true)
	bad_current["progress"]["races_completed"] = -1
	bad_current["checksum"] = ""
	var result := pending.reconcile(bad_current)
	_expect(result, Reconcile.HOLD, false, Store.INVALID_SCHEMA, "invalid recovered value refuses")
	creation = _creation([], candidate)
	_expect_creation(creation, false, Store.INVALID_SCHEMA, "non-object baseline refuses")
	creation = _creation(baseline, [])
	_expect_creation(creation, false, Store.INVALID_SCHEMA, "non-object candidate refuses")
	result = pending.reconcile([])
	_expect(result, Reconcile.HOLD, false, Store.INVALID_SCHEMA, "non-object recovered profile refuses")


func _integrity_before_canonicalization() -> void:
	var baseline := _profile(7)
	var candidate := _profile(8, true)
	var bad_baseline := baseline.duplicate(true)
	bad_baseline["credits"] += 1
	var creation := _creation(bad_baseline, candidate)
	_expect_creation(creation, false, Store.CHECKSUM_MISMATCH, "stale baseline checksum is validated before resealing")
	var bad_candidate := candidate.duplicate(true)
	bad_candidate["checksum"] = "0".repeat(64)
	creation = _creation(baseline, bad_candidate)
	_expect_creation(creation, false, Store.CHECKSUM_MISMATCH, "corrupt candidate checksum is validated before resealing")
	var pending := _create(baseline, candidate)
	var corrupt_current := pending.candidate()
	corrupt_current["checksum"] = "0".repeat(64)
	var result := pending.reconcile(corrupt_current)
	_expect(result, Reconcile.HOLD, false, Store.CHECKSUM_MISMATCH, "recovered checksum is validated before serializer can reseal it")


func _nested_key_order() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var reordered: Variant = _reverse_object_keys(pending.candidate())
	var checked := Store.validate_profile(reordered)
	_check(checked.ok, "recursively reordered candidate remains schema-valid: " + checked.message)
	var result := _decide(pending, reordered)
	_expect(result, Reconcile.ALREADY_APPLIED, true, "already_applied", "canonical equality ignores nested object member order")


func _container_changes_hold() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var changed := pending.candidate()
	changed["cups"]["cup.coastal"] = {"completed_event_ids": ["event-000000000001"], "points": 0, "roster": []}
	_expect_valid_changed_current(pending, changed, "cups")
	changed = pending.candidate()
	changed["records"]["pending_reconcile_record"] = {"car_id": "car.sparrow", "configuration_hash": "c".repeat(64), "assists": "a".repeat(64), "course_revision": "c".repeat(64), "handling_revision": "h".repeat(64), "timer_rule_revision": "t".repeat(64), "style_rule_revision": "s".repeat(64), "time_ms": 40000, "event_sequence": 1}
	_expect_valid_changed_current(pending, changed, "records")
	changed = pending.candidate()
	changed["ghost_index"]["pending_reconcile_ghost"] = {"path": "user://ghosts/pending_reconcile.ghost", "course_id": "course", "car_id": "car.sparrow", "configuration_hash": "c".repeat(64), "assists": "a".repeat(64), "duration_ms": 40000}
	_expect_valid_changed_current(pending, changed, "ghost_index")
	changed = pending.candidate()
	changed["upgrades"]["car.sparrow"]["paint_index"] = 1
	_expect_valid_changed_current(pending, changed, "upgrades")
	changed = pending.candidate()
	var unlocked: Array = changed["unlocked_car_ids"]
	unlocked.reverse()
	changed["unlocked_car_ids"] = unlocked
	_expect_valid_changed_current(pending, changed, "unlocked_car_ids")
	changed = pending.candidate()
	changed["applied_transaction_ids"] = ["event-000000000001", "event-000000000002"]
	changed["next_event_sequence"] = 3
	_expect_valid_changed_current(pending, changed, "applied_transaction_ids")
	changed = pending.candidate()
	changed["control_presets"]["fingerprint_pending_reconcile"] = BindingPreset.keyboard_default().to_dictionary()
	_expect_valid_changed_current(pending, changed, "control_presets")
	changed = pending.candidate()
	changed["slot_preferences"][0]["settings"]["hud_scale"] = 1.25
	_expect_valid_changed_current(pending, changed, "slot_preferences")


func _array_order_matters() -> void:
	var baseline := _profile(7)
	var candidate := _profile(8, true)
	candidate["applied_transaction_ids"] = ["event-000000000001", "event-000000000002"]
	candidate["next_event_sequence"] = 3
	candidate["progress"]["races_completed"] = 6
	candidate = _reseal(candidate)
	var pending := _create(baseline, candidate)
	var reordered := pending.candidate()
	var receipts: Array = reordered["applied_transaction_ids"]
	receipts.reverse()
	reordered["applied_transaction_ids"] = receipts
	reordered = _reseal(reordered)
	var checked := Store.validate_profile(reordered)
	_check(checked.ok, "schema permits reordered applied transaction receipts: " + checked.message)
	_expect(_decide(pending, reordered), Reconcile.HOLD, false, Reconcile.HOLD_CURRENT_CONFLICTING, "array order remains part of full canonical identity")


func _generation_limits() -> void:
	var baseline := _profile(7)
	var creation := _creation(baseline, _profile(6, true))
	_expect_creation(creation, false, Reconcile.INVALID_TRANSITION, "lower candidate generation refuses")
	var max_baseline := _profile(Store.MAX_GENERATION)
	creation = _creation(max_baseline, _profile(Store.MAX_GENERATION, true))
	_expect_creation(creation, false, Reconcile.INVALID_TRANSITION, "maximum baseline cannot advance without overflow")
	var pending := _create(_profile(Store.MAX_GENERATION - 1), _profile(Store.MAX_GENERATION, true))
	_check(pending.candidate()["generation"] == Store.MAX_GENERATION, "maximum safe candidate generation is retained")
	_expect(_decide(pending, _profile(Store.MAX_GENERATION, true)), Reconcile.ALREADY_APPLIED, true, "already_applied", "maximum safe candidate generation reconciles")


func _volume_normalization() -> void:
	var baseline := _int_volume_profile(7, false)
	var candidate := _int_volume_profile(8, true)
	var pending := _create(baseline, candidate)
	var checked := Store.validate_profile(candidate)
	_check(checked.ok, "integer volume fixture validates before normalization: " + checked.message)
	var canonical := Store.serialize_profile(checked.profile)
	_check(canonical.ok, "normalized candidate canonicalizes")
	_check(canonical.profile["settings"]["music_volume"] is float, "integer volume normalizes to float")
	_check(candidate["checksum"] != canonical.profile["checksum"], "normalization reseals the canonical checksum")
	_expect(_decide(pending, canonical.profile), Reconcile.ALREADY_APPLIED, true, "already_applied", "normalized candidate matches stored canonical candidate")
	var baseline_checked := Store.validate_profile(baseline)
	var baseline_canonical := Store.serialize_profile(baseline_checked.profile)
	_expect(_decide(pending, baseline_canonical.profile), Reconcile.RETRY, true, "retry", "normalized baseline matches stored canonical baseline")


func _derivation_not_proven() -> void:
	var baseline := _profile(7)
	var candidate := _profile(8, true)
	candidate["applied_transaction_ids"] = []
	candidate["next_event_sequence"] = 1
	candidate["credits"] = 100
	candidate = _reseal(candidate)
	var pending := _create(baseline, candidate)
	_check(candidate["applied_transaction_ids"].is_empty(), "derivation control candidate has no applied receipt")
	var result := _decide(pending, candidate)
	_expect(result, Reconcile.ALREADY_APPLIED, true, "already_applied", "schema validity and generation do not prove event derivation")
	_check(not result.authorized, "already-applied without event binding remains unauthorized")


func _canonical_key_order() -> void:
	var pending := _create(_profile(7), _profile(8, true))
	var candidate := pending.candidate()
	var reordered := {}
	var keys := candidate.keys()
	keys.reverse()
	for key in keys:
		reordered[key] = candidate[key]
	var result := _decide(pending, reordered)
	_expect(result, Reconcile.ALREADY_APPLIED, true, "already_applied", "canonical equality ignores top-level object member order")


func _immutable_inputs() -> void:
	var baseline := _profile(7)
	var candidate := _profile(8, true)
	var current := candidate.duplicate(true)
	var baseline_before := _snapshot(baseline)
	var candidate_before := _snapshot(candidate)
	var current_before := _snapshot(current)
	var pending := _create(baseline, candidate)
	_check(_snapshot(baseline) == baseline_before, "creation leaves baseline immutable")
	_check(_snapshot(candidate) == candidate_before, "creation leaves candidate immutable")
	_decide(pending, current)
	_check(_snapshot(baseline) == baseline_before, "already-applied call leaves baseline immutable")
	_check(_snapshot(candidate) == candidate_before, "already-applied call leaves candidate immutable")
	_check(_snapshot(current) == current_before, "already-applied call leaves recovered immutable")
	current = baseline.duplicate(true)
	current_before = _snapshot(current)
	_decide(pending, current)
	_check(_snapshot(baseline) == baseline_before, "retry call leaves baseline immutable")
	_check(_snapshot(candidate) == candidate_before, "retry call leaves candidate immutable")
	_check(_snapshot(current) == current_before, "retry call leaves recovered immutable")
	var invalid := candidate.duplicate(true)
	invalid["checksum"] = "0".repeat(64)
	var invalid_before := _snapshot(invalid)
	_decide(pending, invalid)
	_check(_snapshot(invalid) == invalid_before, "refusal leaves invalid recovered input immutable")


func _profile(generation: int, applied := false, identity := "player_one") -> Dictionary:
	var value := Schema.default_profile(identity, "Racer One", generation)
	value["progress"] = {"races_completed": 4, "wins": 2, "best_lap_ms": 41234}
	value["credits"] = 100
	if applied:
		value["progress"]["races_completed"] = 5
		value["credits"] = 150
		value["next_event_sequence"] = 2
		value["applied_transaction_ids"] = ["event-000000000001"]
	var sealed := Schema.seal(value)
	if not sealed.ok:
		push_error("fixture seal failed: " + sealed.message)
		return {}
	return sealed.profile


func _int_volume_profile(generation: int, applied := false) -> Dictionary:
	var value := _profile(generation, applied)
	value["settings"]["music_volume"] = 0
	value["checksum"] = ""
	var sealed := Schema.seal(value)
	if not sealed.ok:
		push_error("integer volume fixture seal failed: " + sealed.message)
		return {}
	value["checksum"] = sealed.profile["checksum"]
	return value


func _v1_profile() -> Dictionary:
	return {"schema_version": 1, "profile_id": "player_one", "display_name": "Racer One", "generation": 7,
		"settings": {"music_volume": 0.75, "effects_volume": 0.5, "units": "metric"},
		"progress": {"races_completed": 4, "wins": 2, "best_lap_ms": 41234}}


func _version_marker(value: Dictionary, version: Variant, remove := false) -> Dictionary:
	var marked := value.duplicate(true)
	if remove:
		marked.erase("schema_version")
	else:
		marked["schema_version"] = version
	return marked


func _reverse_object_keys(value: Variant) -> Variant:
	if value is Dictionary:
		var reordered := {}
		var keys := (value as Dictionary).keys()
		keys.reverse()
		for key in keys:
			reordered[key] = _reverse_object_keys((value as Dictionary)[key])
		return reordered
	if value is Array:
		var reordered_array := []
		for item in value:
			reordered_array.append(_reverse_object_keys(item))
		return reordered_array
	return value


func _reseal(value: Dictionary) -> Dictionary:
	var detached := value.duplicate(true)
	detached["checksum"] = ""
	var sealed := Schema.seal(detached)
	if not sealed.ok:
		push_error("fixture reseal failed: " + sealed.message)
		return {}
	return sealed.profile


func _expect_valid_changed_current(pending: Reconcile, changed: Dictionary, label: String) -> void:
	var sealed := _reseal(changed)
	var checked := Store.validate_profile(sealed)
	_check(checked.ok, label + " fixture is schema-valid: " + checked.message)
	if not checked.ok:
		return
	_expect(_decide(pending, sealed), Reconcile.HOLD, false, Reconcile.HOLD_CURRENT_CONFLICTING, label + " changes full canonical identity")


func _create(baseline: Dictionary, candidate: Dictionary) -> Reconcile:
	var pending := Reconcile.new()
	var created := pending.create_from_trusted_derivation(baseline, candidate)
	_check(created.ok, "pending record creation succeeds: " + created.message)
	return pending


func _creation(baseline: Variant, candidate: Variant) -> Reconcile.CreationResult:
	return Reconcile.new().create_from_trusted_derivation(baseline, candidate)


func _decide(pending: Reconcile, current: Variant, status := Reconcile.RecoveryStatus.COMPLETE_WRITABLE) -> Reconcile.Result:
	return pending.reconcile(current, status)


func _expect_creation(result: Reconcile.CreationResult, ok: bool, code: String, label: String) -> void:
	_check(result != null, label + ": result exists")
	if result == null:
		return
	_check(result.ok == ok, label + ": ok " + str(ok))
	_check(result.code == code, label + ": code " + code)
	_check(not result.message.is_empty(), label + ": actionable message")


func _expect(result: Reconcile.Result, decision: String, ok: bool, code: String, label: String) -> void:
	_check(result != null, label + ": result exists")
	if result == null:
		return
	_check(result.decision == decision, label + ": decision " + decision + " (actual " + str(result.decision) + ")")
	_check(result.ok == ok, label + ": ok " + str(ok) + " (actual " + str(result.ok) + ")")
	_check(not result.authorized, label + ": pure decision never authorizes live action")
	_check(result.code == code, label + ": code " + code + " (actual " + str(result.code) + ")")
	_check(not result.message.is_empty(), label + ": actionable message")


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)


func _snapshot(value: Dictionary) -> String:
	return JSON.stringify(value, "", true, true)
