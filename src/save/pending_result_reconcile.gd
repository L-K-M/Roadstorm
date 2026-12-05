class_name PendingResultReconcile
extends RefCounted
## In-memory, single-threaded comparison of a frozen profile pair.
## Creation requires a candidate already derived by a trusted caller. A
## COMPLETE_WRITABLE status is only a caller assertion, not a lease or recovery
## proof. RETRY and ALREADY_APPLIED are advisory and never authorize a write or
## acknowledgement; HOLD always fails. A process exit loses this record.
## Valid content-conflict results include a detached recovered profile. Holds
## caused by absent or failed recovery proof omit it.

const Store = preload("res://src/save/profile_store.gd")

const HOLD := "HOLD"
const RETRY := "RETRY"
const ALREADY_APPLIED := "ALREADY_APPLIED"

const RECORD_NOT_CREATED := "record_not_created"
const RECORD_ALREADY_CREATED := "record_already_created"
const IDENTITY_MISMATCH := "identity_mismatch"
const INVALID_TRANSITION := "invalid_transition"
const RECOVERY_NOT_PROVEN := "recovery_not_proven"
const RECOVERY_INCOMPLETE := "recovery_incomplete"
const RECOVERY_CONFLICTED := "recovery_conflicted"
const HOLD_CURRENT_STALE := "hold_current_stale"
const HOLD_CURRENT_NEWER := "hold_current_newer"
const HOLD_CURRENT_CONFLICTING := "hold_current_conflicting"

enum RecoveryStatus {
	UNVERIFIED,
	INCOMPLETE,
	CONFLICTED,
	COMPLETE_WRITABLE,
}

class CreationResult extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var baseline: Dictionary = {}
	var candidate: Dictionary = {}

class Result extends RefCounted:
	var ok := false
	var authorized := false
	var decision := HOLD
	var code := ""
	var message := ""
	var baseline: Dictionary = {}
	var candidate: Dictionary = {}
	var recovered: Dictionary = {}

var _created := false
var _baseline_canonical := ""
var _candidate_canonical := ""
var _identity := ""
var _baseline_generation := 0
var _candidate_generation := 0


func create_from_trusted_derivation(baseline: Variant, candidate: Variant) -> CreationResult:
	if _created:
		return _creation_failure(RECORD_ALREADY_CREATED, "pending record already retains a frozen baseline and candidate")
	var baseline_checked := _canonical_v2_profile(baseline, "baseline")
	if not baseline_checked["ok"]:
		return _creation_failure(baseline_checked["code"], baseline_checked["message"])
	var candidate_checked := _canonical_v2_profile(candidate, "candidate")
	if not candidate_checked["ok"]:
		return _creation_failure(candidate_checked["code"], candidate_checked["message"])

	var baseline_profile: Dictionary = baseline_checked["profile"]
	var candidate_profile: Dictionary = candidate_checked["profile"]
	var identity := str(baseline_profile["profile_id"])
	if str(candidate_profile["profile_id"]) != identity:
		return _creation_failure(IDENTITY_MISMATCH, "baseline and candidate must share one profile identity")

	var baseline_generation := int(baseline_profile["generation"])
	var candidate_generation := int(candidate_profile["generation"])
	if candidate_generation != baseline_generation + 1:
		return _creation_failure(INVALID_TRANSITION, "candidate generation must be exactly baseline generation plus one")

	_baseline_canonical = baseline_checked["canonical"]
	_candidate_canonical = candidate_checked["canonical"]
	_identity = identity
	_baseline_generation = baseline_generation
	_candidate_generation = candidate_generation
	_created = true

	var result := CreationResult.new()
	result.ok = true
	result.code = "created"
	result.message = "pending record created from caller-trusted derivation"
	result.baseline = baseline()
	result.candidate = candidate()
	return result


func reconcile(recovered: Variant, recovery_status: RecoveryStatus = RecoveryStatus.UNVERIFIED) -> Result:
	if not _created:
		return _failure(RECORD_NOT_CREATED, "create the pending record from a trusted derivation before reconciliation")
	var recovered_checked := _canonical_v2_profile(recovered, "recovered")
	if not recovered_checked["ok"]:
		return _failure(recovered_checked["code"], recovered_checked["message"])

	var recovered_profile: Dictionary = recovered_checked["profile"]
	if str(recovered_profile["profile_id"]) != _identity:
		return _failure(IDENTITY_MISMATCH, "recovered profile identity differs from the frozen pending record")

	match recovery_status:
		RecoveryStatus.COMPLETE_WRITABLE:
			pass
		RecoveryStatus.CONFLICTED:
			return _failure(RECOVERY_CONFLICTED, "conflicted recovery cannot authorize retry or acknowledgement")
		RecoveryStatus.INCOMPLETE:
			return _failure(RECOVERY_INCOMPLETE, "incomplete recovery cannot authorize retry or acknowledgement")
		_:
			return _failure(RECOVERY_NOT_PROVEN, "complete, unambiguous writable recovery is required")

	if recovered_checked["canonical"] == _candidate_canonical:
		return _result(true, ALREADY_APPLIED, "already_applied", "advisory: recovered canonical profile exactly matches the frozen candidate", recovered_profile)
	if recovered_checked["canonical"] == _baseline_canonical:
		return _result(true, RETRY, "retry", "advisory: recovered canonical profile exactly matches the frozen baseline", recovered_profile)

	var recovered_generation := int(recovered_profile["generation"])
	if recovered_generation < _baseline_generation:
		return _result(false, HOLD, HOLD_CURRENT_STALE, "recovered profile is older than the baseline", recovered_profile)
	if recovered_generation > _candidate_generation:
		return _result(false, HOLD, HOLD_CURRENT_NEWER, "recovered profile is newer than the frozen candidate", recovered_profile)
	return _result(false, HOLD, HOLD_CURRENT_CONFLICTING, "recovered profile conflicts with both baseline and candidate", recovered_profile)


func baseline() -> Dictionary:
	if not _created:
		return {}
	return _profile_from_canonical(_baseline_canonical)


func candidate() -> Dictionary:
	if not _created:
		return {}
	return _profile_from_canonical(_candidate_canonical)


static func _canonical_v2_profile(value: Variant, role: String) -> Dictionary:
	if not value is Dictionary:
		return {"ok": false, "code": Store.INVALID_SCHEMA, "message": "%s profile must be a v2 JSON object" % role}
	var data: Dictionary = value
	if not data.has("schema_version") or not Store.is_int(data["schema_version"]):
		return {"ok": false, "code": Store.INVALID_SCHEMA, "message": "%s schema_version must be the integer %d" % [role, Store.SCHEMA_VERSION]}
	if data["schema_version"] != Store.SCHEMA_VERSION:
		return {"ok": false, "code": Store.UNSUPPORTED_VERSION, "message": "%s schema_version %d is not supported; pending reconciliation requires v2" % [role, data["schema_version"]]}
	var validated := Store.validate_profile(value)
	if not validated.ok:
		return {"ok": false, "code": validated.code, "message": "%s profile is invalid: %s" % [role, validated.message]}
	var serialized := Store.serialize_profile(validated.profile)
	if not serialized.ok:
		return {"ok": false, "code": serialized.code, "message": "%s profile cannot be canonicalized: %s" % [role, serialized.message]}
	return {"ok": true, "profile": serialized.profile, "canonical": serialized.message}


static func _profile_from_canonical(canonical: String) -> Dictionary:
	var parsed := Store.parse_profile(canonical)
	if not parsed.ok:
		push_error("internal pending-record canonical profile is invalid: " + parsed.message)
		assert(false, "stored pending-record canonical profile must remain parseable")
		return {}
	return parsed.profile.duplicate(true)


func _result(ok: bool, decision: String, code: String, message: String, recovered_profile: Dictionary) -> Result:
	var result := Result.new()
	result.ok = ok
	result.authorized = false
	result.decision = decision
	result.code = code
	result.message = message
	result.baseline = baseline()
	result.candidate = candidate()
	result.recovered = recovered_profile.duplicate(true)
	return result


func _failure(code: String, message: String) -> Result:
	return _result(false, HOLD, code, message, {})


func _creation_failure(code: String, message: String) -> CreationResult:
	var result := CreationResult.new()
	result.code = code
	result.message = message
	return result
