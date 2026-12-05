class_name RecoveryAnchorPlanner
extends RefCounted
## Pure recovery-anchor selection from explicit caller evidence.
##
## Candidates must already be lap-expanded. `static_clear` and `occupied` are
## caller-supplied facts, not inferences made here. This component does not
## establish real-world safety, move a car, or integrate with live gameplay.
## Equal total distances select the lexicographically smallest stable id.

const MAX_EXACT_FLOAT_INTEGER := 9007199254740992
const CANDIDATE_KEYS: Array[String] = [
	"id",
	"total_distance_m",
	"station_m",
	"position",
	"static_clear",
	"occupied",
]


class Result extends RefCounted:
	enum Status { HOLD, ANCHOR, INVALID }
	enum Refusal {
		NONE,
		BAD_COMMITTED_TOTAL_DISTANCE,
		BAD_MISSED_GATE_TOTAL_CAP,
		BAD_CANDIDATES,
		BAD_CANDIDATE,
		DUPLICATE_CANDIDATE_ID,
	}

	const RESULT_SCHEMA := "roadstorm.recovery_anchor_planner.v1"
	const ID_TIE_BREAK_POLICY := "lexicographically_smallest_stable_id"
	const HOLD_REASON := "no_safe_unoccupied_candidate_at_or_behind_limits"
	const STATUS_NAMES := {
		Status.HOLD: "hold",
		Status.ANCHOR: "anchor",
		Status.INVALID: "invalid",
	}
	const REFUSAL_NAMES := {
		Refusal.NONE: "none",
		Refusal.BAD_COMMITTED_TOTAL_DISTANCE: "bad_committed_total_distance",
		Refusal.BAD_MISSED_GATE_TOTAL_CAP: "bad_missed_gate_total_cap",
		Refusal.BAD_CANDIDATES: "bad_candidates",
		Refusal.BAD_CANDIDATE: "bad_candidate",
		Refusal.DUPLICATE_CANDIDATE_ID: "duplicate_candidate_id",
	}

	var _status: int = Status.INVALID
	var _refusal: int = Refusal.NONE
	var _candidate: Dictionary = {}
	var _limit_total_distance_m := 0.0
	var _error := ""
	var _diagnostic: Dictionary = {}

	var status: int: get = _get_status
	var refusal: int: get = _get_refusal
	var candidate: Dictionary: get = _get_candidate
	var limit_total_distance_m: float: get = _get_limit_total_distance_m
	var error: String: get = _get_error
	var diagnostic: Dictionary: get = _get_diagnostic

	static func hold(p_limit_total_distance_m: float) -> Result:
		var result := Result.new()
		result._status = Status.HOLD
		result._limit_total_distance_m = p_limit_total_distance_m
		result._diagnostic = {"reason": HOLD_REASON}
		return result

	static func anchor(p_candidate: Dictionary, p_limit_total_distance_m: float) -> Result:
		var result := Result.new()
		result._status = Status.ANCHOR
		result._candidate = p_candidate.duplicate(true)
		result._limit_total_distance_m = p_limit_total_distance_m
		return result

	static func invalid(
		p_refusal: int,
		p_error: String,
		p_diagnostic: Dictionary,
		p_limit_total_distance_m: float
	) -> Result:
		var result := Result.new()
		result._status = Status.INVALID
		result._refusal = p_refusal
		result._error = p_error
		result._diagnostic = p_diagnostic.duplicate(true)
		result._limit_total_distance_m = p_limit_total_distance_m
		return result

	func is_hold() -> bool:
		return _status == Status.HOLD

	func is_anchor() -> bool:
		return _status == Status.ANCHOR

	func is_invalid() -> bool:
		return _status == Status.INVALID

	func has_candidate() -> bool:
		return not _candidate.is_empty()

	func status_name() -> String:
		return str(STATUS_NAMES[_status])

	func refusal_name() -> String:
		return str(REFUSAL_NAMES[_refusal])

	func to_dictionary() -> Dictionary:
		return {
			"schema": RESULT_SCHEMA,
			"status": status_name(),
			"refusal": refusal_name(),
			"candidate": _get_candidate(),
			"limit_total_distance_m": _limit_total_distance_m,
			"id_tie_break": ID_TIE_BREAK_POLICY,
			"error": _error,
			"diagnostic": _get_diagnostic(),
		}

	func _get_status() -> int:
		return _status

	func _get_refusal() -> int:
		return _refusal

	func _get_candidate() -> Dictionary:
		return _candidate.duplicate(true)

	func _get_limit_total_distance_m() -> float:
		return _limit_total_distance_m

	func _get_error() -> String:
		return _error

	func _get_diagnostic() -> Dictionary:
		return _diagnostic.duplicate(true)


## Select the highest safe unoccupied candidate at or behind committed valid
## total distance and, when supplied, the missed-gate total-distance cap.
## A null cap means no additional cap. Invalid requests return INVALID without
## a candidate; valid requests with no eligible candidate return HOLD.
static func select(
	p_committed_total_distance_m: Variant,
	p_candidates: Variant,
	p_missed_gate_total_cap_m: Variant = null
) -> Result:
	if not _is_nonnegative_finite_number(p_committed_total_distance_m):
		return Result.invalid(
			Result.Refusal.BAD_COMMITTED_TOTAL_DISTANCE,
			"committed total distance must be a finite nonnegative number",
			{
				"field": "committed_total_distance_m",
				"received_type": type_string(typeof(p_committed_total_distance_m)),
			},
			0.0
		)

	var committed_total_distance_m := float(p_committed_total_distance_m)
	var limit_total_distance_m := committed_total_distance_m
	if p_missed_gate_total_cap_m != null:
		if not _is_nonnegative_finite_number(p_missed_gate_total_cap_m):
			return Result.invalid(
				Result.Refusal.BAD_MISSED_GATE_TOTAL_CAP,
				"missed-gate total-distance cap must be a finite nonnegative number",
				{
					"field": "missed_gate_total_cap_m",
					"received_type": type_string(typeof(p_missed_gate_total_cap_m)),
				},
				committed_total_distance_m
			)
		limit_total_distance_m = minf(
			committed_total_distance_m, float(p_missed_gate_total_cap_m)
		)

	if not p_candidates is Array:
		return Result.invalid(
			Result.Refusal.BAD_CANDIDATES,
			"candidates must be an Array",
			{"received_type": type_string(typeof(p_candidates))},
			limit_total_distance_m
		)

	var candidates: Array = p_candidates
	var validated_candidates: Array[Dictionary] = []
	var seen_ids: Dictionary = {}
	for index in range(candidates.size()):
		var validation := _validate_candidate(candidates[index], index)
		if not bool(validation["ok"]):
			var diagnostic: Dictionary = validation["diagnostic"]
			return Result.invalid(
				int(validation["refusal"]),
				str(validation["error"]),
				diagnostic,
				limit_total_distance_m
			)
		var candidate: Dictionary = validation["candidate"]
		var candidate_id := str(candidate["id"])
		if seen_ids.has(candidate_id):
			return Result.invalid(
				Result.Refusal.DUPLICATE_CANDIDATE_ID,
				"candidate id must be unique: %s" % candidate_id,
				{"candidate_index": index, "id": candidate_id},
				limit_total_distance_m
			)
		seen_ids[candidate_id] = true
		validated_candidates.append(candidate)

	var best_candidate: Dictionary = {}
	var best_id := ""
	var best_total_distance_m := -1.0
	for candidate in validated_candidates:
		var total_distance_m := float(candidate["total_distance_m"])
		if total_distance_m > limit_total_distance_m:
			continue
		if not bool(candidate["static_clear"]) or bool(candidate["occupied"]):
			continue
		var candidate_id := str(candidate["id"])
		if (
			best_candidate.is_empty()
			or total_distance_m > best_total_distance_m
			or (
				total_distance_m == best_total_distance_m
				and candidate_id < best_id
			)
		):
			best_candidate = candidate
			best_id = candidate_id
			best_total_distance_m = total_distance_m

	if best_candidate.is_empty():
		return Result.hold(limit_total_distance_m)
	return Result.anchor(best_candidate, limit_total_distance_m)


static func _validate_candidate(p_value: Variant, p_index: int) -> Dictionary:
	if not p_value is Dictionary:
		return _bad_candidate(p_index, "", "candidate must be a Dictionary")

	var record: Dictionary = p_value
	for field in CANDIDATE_KEYS:
		if not record.has(field):
			return _bad_candidate(p_index, str(field), "candidate is missing required field")

	var id_value: Variant = record["id"]
	if typeof(id_value) != TYPE_STRING:
		return _bad_candidate(p_index, "id", "candidate id must be a String")
	var id: String = id_value
	if id.strip_edges().is_empty():
		return _bad_candidate(p_index, "id", "candidate id must not be empty")

	if not _is_nonnegative_finite_number(record["total_distance_m"]):
		return _bad_candidate(
			p_index,
			"total_distance_m",
			"candidate total distance must be a finite nonnegative number"
		)
	if not _is_nonnegative_finite_number(record["station_m"]):
		return _bad_candidate(
			p_index,
			"station_m",
			"candidate route station must be a finite nonnegative number"
		)

	var position_value: Variant = record["position"]
	if typeof(position_value) != TYPE_VECTOR3:
		return _bad_candidate(p_index, "position", "candidate position must be a Vector3")
	var position: Vector3 = position_value
	if not position.is_finite():
		return _bad_candidate(p_index, "position", "candidate position must be finite")

	if typeof(record["static_clear"]) != TYPE_BOOL:
		return _bad_candidate(p_index, "static_clear", "static_clear must be a bool")
	if typeof(record["occupied"]) != TYPE_BOOL:
		return _bad_candidate(p_index, "occupied", "occupied must be a bool")

	return {
		"ok": true,
		"candidate": {
			"id": id,
			"total_distance_m": float(record["total_distance_m"]),
			"station_m": float(record["station_m"]),
			"position": position,
			"static_clear": record["static_clear"],
			"occupied": record["occupied"],
		},
	}


static func _bad_candidate(p_index: int, p_field: String, p_error: String) -> Dictionary:
	return {
		"ok": false,
		"refusal": Result.Refusal.BAD_CANDIDATE,
		"error": p_error,
		"diagnostic": {
			"candidate_index": p_index,
			"field": p_field,
		},
	}


static func _is_nonnegative_finite_number(p_value: Variant) -> bool:
	if typeof(p_value) != TYPE_INT and typeof(p_value) != TYPE_FLOAT:
		return false
	# Integers beyond 2^53 may round when converted to float, changing ordering
	# against the progress cap. Refuse them before conversion.
	if typeof(p_value) == TYPE_INT and int(p_value) > MAX_EXACT_FLOAT_INTEGER:
		return false
	var number := float(p_value)
	return is_finite(number) and number >= 0.0
