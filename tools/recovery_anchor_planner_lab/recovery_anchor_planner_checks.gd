class_name RecoveryAnchorPlannerLabChecks
extends RefCounted

const Planner := preload("res://src/race/recovery_anchor_planner.gd")


class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []

	func _init(p_name: String) -> void:
		name = p_name

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual: Variant, expected: Variant, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func close(actual: float, expected: float, tolerance: float, message: String) -> void:
		checks += 1
		if not is_finite(actual) or not is_finite(expected) or absf(actual - expected) > tolerance:
			failures.append(
				"%s (got %.9f expected %.9f tol %.9f)" % [
					message, actual, expected, tolerance
				]
			)

	func vector_close(actual: Vector3, expected: Vector3, tolerance: float, message: String) -> void:
		checks += 1
		if not actual.is_finite() or not expected.is_finite() or actual.distance_to(expected) > tolerance:
			failures.append(
				"%s (got %s expected %s tol %.9f)" % [
					message, str(actual), str(expected), tolerance
				]
			)

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
		}


var cases_run := 0
var total_checks := 0
var total_failures := 0
var case_results: Array[Dictionary] = []


func run_all() -> Dictionary:
	for call in [
		Callable(self, "_case_no_candidates_hold"),
		Callable(self, "_case_all_blocked_hold"),
		Callable(self, "_case_ahead_and_cap_rejection"),
		Callable(self, "_case_lap_expanded_total_distances"),
		Callable(self, "_case_deterministic_ties_and_order"),
		Callable(self, "_case_malformed_requests_rejected_atomically"),
		Callable(self, "_case_input_immutability_and_result_copy"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"RECOVERY_ANCHOR_PLANNER_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": "roadstorm.recovery_anchor_planner_lab.summary.v1",
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"case_results": case_results.duplicate(true),
	}


func _failed_case_count() -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


func _case_no_candidates_hold() -> Dictionary:
	var test := Case.new("no_candidates_hold")
	var result := Planner.select(120.0, [])
	test.check(result.is_hold(), "empty candidates must return HOLD")
	test.check(not result.is_anchor(), "empty candidates must not return ANCHOR")
	test.check(not result.is_invalid(), "empty candidates are valid input")
	test.check(not result.has_candidate(), "HOLD must not carry a candidate")
	test.equal(result.status_name(), "hold", "HOLD status name")
	test.equal(result.refusal_name(), "none", "HOLD is not a refusal")
	test.close(result.limit_total_distance_m, 120.0, 0.0, "uncapped limit")
	test.equal(
		result.diagnostic.get("reason", ""),
		Planner.Result.HOLD_REASON,
		"HOLD reason"
	)

	var capped := Planner.select(120.0, [], 80.0)
	test.check(capped.is_hold(), "empty capped candidates must return HOLD")
	test.close(capped.limit_total_distance_m, 80.0, 0.0, "capped limit")
	return test.result()


func _case_all_blocked_hold() -> Dictionary:
	var test := Case.new("all_blocked_hold")
	var blocked := [
		_candidate("static_blocked", 90.0, 90.0, Vector3.ZERO, false, false),
		_candidate("occupied", 80.0, 80.0, Vector3.ZERO, true, true),
		_candidate("both_blocked", 70.0, 70.0, Vector3.ZERO, false, true),
	]
	var result := Planner.select(100.0, blocked)
	test.check(result.is_hold(), "all blocked candidates must return HOLD")
	test.check(not result.has_candidate(), "all blocked HOLD must not carry a candidate")

	var mixed := [
		blocked[0],
		_candidate("safe", 60.0, 60.0),
		blocked[1],
	]
	var selected := Planner.select(100.0, mixed)
	test.check(selected.is_anchor(), "blocked candidates must be skipped")
	test.equal(selected.candidate.get("id", ""), "safe", "safe candidate selected")
	return test.result()


func _case_ahead_and_cap_rejection() -> Dictionary:
	var test := Case.new("ahead_and_cap_rejection")
	var candidates := [
		_candidate("ahead", 101.0, 101.0),
		_candidate("at_committed", 100.0, 100.0),
		_candidate("behind", 99.0, 99.0),
	]
	var uncapped := Planner.select(100.0, candidates)
	test.check(uncapped.is_anchor(), "uncapped request must select an anchor")
	test.equal(
		uncapped.candidate.get("id", ""),
		"at_committed",
		"candidate ahead of committed distance rejected; boundary accepted"
	)

	var capped_candidates := [
		_candidate("at_committed", 100.0, 100.0),
		_candidate("behind_committed", 90.0, 90.0),
		_candidate("at_cap", 75.0, 75.0),
		_candidate("behind_cap", 74.0, 74.0),
	]
	var capped := Planner.select(100.0, capped_candidates, 75.0)
	test.check(capped.is_anchor(), "capped request must select an anchor")
	test.equal(
		capped.candidate.get("id", ""),
		"at_cap",
		"candidate ahead of cap rejected; cap boundary accepted"
	)
	test.close(capped.limit_total_distance_m, 75.0, 0.0, "effective cap")

	var loose_cap := Planner.select(100.0, capped_candidates, 150.0)
	test.equal(
		loose_cap.candidate.get("id", ""),
		"at_committed",
		"cap above committed distance does not loosen committed limit"
	)

	var below_all := Planner.select(100.0, capped_candidates, 50.0)
	test.check(below_all.is_hold(), "cap below every candidate must HOLD")

	var zero := Planner.select(10.0, [_candidate("zero", 0.0, 0.0)], 0.0)
	test.check(zero.is_anchor(), "zero distance and zero cap are valid")
	test.equal(zero.candidate.get("id", ""), "zero", "zero-distance candidate selected")
	return test.result()


func _case_lap_expanded_total_distances() -> Dictionary:
	var test := Case.new("lap_expanded_total_distances")
	var candidates := [
		_candidate("lap1_last", 399.0, 399.0),
		_candidate("lap2_start", 400.0, 0.0),
		_candidate("lap2_mid", 650.0, 250.0),
		_candidate("lap2_late", 850.0, 450.0),
		_candidate("lap3_mid", 1050.0, 250.0),
	]
	var capped := Planner.select(900.0, candidates, 800.0)
	test.check(capped.is_anchor(), "lap-expanded capped request must select an anchor")
	test.equal(
		capped.candidate.get("id", ""),
		"lap2_mid",
		"selection uses lap-expanded total distance rather than station"
	)
	test.close(
		float(capped.candidate.get("total_distance_m", -1.0)),
		650.0,
		0.0,
		"selected lap-expanded total distance"
	)

	var later_lap := Planner.select(1100.0, candidates)
	test.check(later_lap.is_anchor(), "later-lap request must select an anchor")
	test.equal(
		later_lap.candidate.get("id", ""),
		"lap3_mid",
		"later lap wins by total distance despite repeated route station"
	)
	test.close(
		float(later_lap.candidate.get("station_m", -1.0)),
		250.0,
		0.0,
		"route station remains lap-local"
	)
	return test.result()


func _case_deterministic_ties_and_order() -> Dictionary:
	var test := Case.new("deterministic_ties_and_order")
	var a := _candidate("a", 500.0, 10.0, Vector3(1.0, 2.0, 3.0))
	var b := _candidate("b", 500.0, 11.0, Vector3(4.0, 5.0, 6.0))
	var z := _candidate("z", 500.0, 12.0, Vector3(7.0, 8.0, 9.0))
	var lower := _candidate("m", 499.0, 13.0)
	var orders := [
		[z, a, lower, b],
		[b, lower, a, z],
		[a, z, b, lower],
		[lower, b, z, a],
	]
	for index in range(orders.size()):
		var result := Planner.select(600.0, orders[index])
		test.check(result.is_anchor(), "tie order %d must select an anchor" % index)
		test.equal(
			result.candidate.get("id", ""),
			"a",
			"tie order %d must use lexicographically smallest id" % index
		)
		var selected_position: Vector3 = result.candidate.get("position", Vector3.ZERO)
		test.vector_close(
			selected_position,
			Vector3(1.0, 2.0, 3.0),
			0.0,
			"tie order %d must preserve selected candidate data" % index
		)
	return test.result()


func _case_malformed_requests_rejected_atomically() -> Dictionary:
	var test := Case.new("malformed_requests_rejected_atomically")
	var exact_limit := 9007199254740992
	var rounded_integer := 9007199254740993
	test.check(not Planner.select(exact_limit, []).is_invalid(), "exact float integer boundary is accepted")
	test.check(Planner.select(rounded_integer, []).is_invalid(), "inexact committed integer is refused")
	test.check(Planner.select(exact_limit, [], rounded_integer).is_invalid(), "inexact cap integer is refused")
	var rounded_candidate := _candidate("rounded", 1.0)
	rounded_candidate["total_distance_m"] = rounded_integer
	test.check(Planner.select(exact_limit, [rounded_candidate]).is_invalid(), "inexact candidate distance is refused")
	rounded_candidate["total_distance_m"] = 1
	rounded_candidate["station_m"] = rounded_integer
	test.check(Planner.select(exact_limit, [rounded_candidate]).is_invalid(), "inexact station integer is refused")
	for value in [NAN, INF, -1.0, "100", null, true]:
		_expect_invalid(
			test,
			"committed_%s" % type_string(typeof(value)),
			value,
			[],
			null,
			"bad_committed_total_distance"
		)

	for value in [NAN, INF, -1.0, "75", false]:
		_expect_invalid(
			test,
			"cap_%s" % type_string(typeof(value)),
			100.0,
			[],
			value,
			"bad_missed_gate_total_cap"
		)

	for value in [null, {}, "candidates", 1]:
		_expect_invalid(
			test,
			"candidates_%s" % type_string(typeof(value)),
			100.0,
			value,
			null,
			"bad_candidates"
		)

	for value in [null, [], "candidate", 1]:
		_expect_invalid(
			test,
			"candidate_%s" % type_string(typeof(value)),
			100.0,
			[value],
			null,
			"bad_candidate"
		)

	for field in Planner.CANDIDATE_KEYS:
		var missing := _candidate("missing", 10.0)
		missing.erase(field)
		var result := _expect_invalid(
			test,
			"missing_%s" % field,
			100.0,
			[missing],
			null,
			"bad_candidate"
		)
		test.equal(
			result.diagnostic.get("field", ""),
			field,
			"missing field diagnostic for %s" % field
		)

	for value in ["", "   ", 1, true, null]:
		var record := _candidate("valid", 10.0)
		record["id"] = value
		_expect_invalid(
			test,
			"id_%s" % type_string(typeof(value)),
			100.0,
			[record],
			null,
			"bad_candidate"
		)

	for field in ["total_distance_m", "station_m"]:
		for value in [NAN, INF, -1.0, "1", true, null]:
			var record := _candidate("valid", 10.0)
			record[field] = value
			var result := _expect_invalid(
				test,
				"%s_%s" % [field, type_string(typeof(value))],
				100.0,
				[record],
				null,
				"bad_candidate"
			)
			test.equal(
				result.diagnostic.get("field", ""),
				field,
				"numeric field diagnostic for %s" % field
			)

	for value in [Vector2.ZERO, Vector3(NAN, 0.0, 0.0), Vector3(0.0, INF, 0.0), "position", null]:
		var record := _candidate("valid", 10.0)
		record["position"] = value
		var result := _expect_invalid(
			test,
			"position_%s" % type_string(typeof(value)),
			100.0,
			[record],
			null,
			"bad_candidate"
		)
		test.equal(result.diagnostic.get("field", ""), "position", "position diagnostic")

	for field in ["static_clear", "occupied"]:
		for value in [1, 0, "true", null]:
			var record := _candidate("valid", 10.0)
			record[field] = value
			var result := _expect_invalid(
				test,
				"%s_%s" % [field, type_string(typeof(value))],
				100.0,
				[record],
				null,
				"bad_candidate"
			)
			test.equal(result.diagnostic.get("field", ""), field, "bool field diagnostic")

	var duplicate := _expect_invalid(
		test,
		"duplicate_ids",
		100.0,
		[_candidate("duplicate", 90.0), _candidate("duplicate", 10.0)],
		null,
		"duplicate_candidate_id"
	)
	test.equal(duplicate.diagnostic.get("candidate_index", -1), 1, "duplicate index diagnostic")

	var malformed_ahead := _candidate("malformed_ahead", 200.0)
	malformed_ahead["position"] = Vector3(NAN, 0.0, 0.0)
	_expect_invalid(
		test,
		"malformed_ahead_not_ignored",
		100.0,
		[_candidate("safe", 50.0), malformed_ahead],
		null,
		"bad_candidate"
	)

	var malformed_blocked := _candidate("malformed_blocked", 90.0, 90.0, Vector3.ZERO, false, false)
	malformed_blocked["station_m"] = -1.0
	_expect_invalid(
		test,
		"malformed_blocked_not_ignored",
		100.0,
		[_candidate("safe", 50.0), malformed_blocked],
		null,
		"bad_candidate"
	)
	return test.result()


func _case_input_immutability_and_result_copy() -> Dictionary:
	var test := Case.new("input_immutability_and_result_copy")
	var candidates := [
		_candidate("b", 80.0, 20.0, Vector3(1.0, 2.0, 3.0)),
		_candidate("a", 80.0, 21.0, Vector3(4.0, 5.0, 6.0)),
	]
	candidates[0]["metadata"] = {"nested": [1, 2, 3]}
	var before := candidates.duplicate(true)
	var result := Planner.select(100.0, candidates)
	test.check(result.is_anchor(), "immutability fixture must select an anchor")
	test.equal(result.candidate.get("id", ""), "a", "tie selects a")
	test.check(candidates == before, "selection must not mutate or reorder input")

	var exported := result.candidate
	exported["id"] = "changed"
	exported["position"] = Vector3.ZERO
	test.equal(result.candidate.get("id", ""), "a", "candidate getter must return a copy")
	test.check(candidates == before, "mutating exported candidate must not mutate input")

	var serialized := result.to_dictionary()
	var serialized_candidate: Dictionary = serialized["candidate"]
	serialized_candidate["id"] = "serialized_change"
	test.equal(result.candidate.get("id", ""), "a", "serialized candidate must be a copy")

	candidates[1]["total_distance_m"] = 1.0
	test.close(
		float(result.candidate.get("total_distance_m", -1.0)),
		80.0,
		0.0,
		"later input mutation must not change selected result"
	)

	var duplicates := [_candidate("duplicate", 1.0), _candidate("duplicate", 2.0)]
	var duplicates_before := duplicates.duplicate(true)
	var invalid := Planner.select(10.0, duplicates)
	test.check(invalid.is_invalid(), "duplicate fixture must be invalid")
	test.check(duplicates == duplicates_before, "invalid request must not mutate input")
	test.check(not invalid.has_candidate(), "invalid request must not return a partial candidate")
	return test.result()


func _expect_invalid(
	p_test: Case,
	p_label: String,
	p_committed_total_distance_m: Variant,
	p_candidates: Variant,
	p_missed_gate_total_cap_m: Variant,
	p_expected_refusal: String
) -> Planner.Result:
	var result := Planner.select(
		p_committed_total_distance_m,
		p_candidates,
		p_missed_gate_total_cap_m
	)
	p_test.check(result.is_invalid(), p_label + " must return INVALID")
	p_test.check(not result.has_candidate(), p_label + " must not return a candidate")
	p_test.equal(result.refusal_name(), p_expected_refusal, p_label + " refusal")
	p_test.check(not result.error.strip_edges().is_empty(), p_label + " must carry an error")
	p_test.check(not result.diagnostic.is_empty(), p_label + " must carry a diagnostic")
	return result


static func _candidate(
	p_id: String,
	p_total_distance_m: float,
	p_station_m: float = 0.0,
	p_position: Vector3 = Vector3.ZERO,
	p_static_clear: bool = true,
	p_occupied: bool = false
) -> Dictionary:
	return {
		"id": p_id,
		"total_distance_m": p_total_distance_m,
		"station_m": p_station_m,
		"position": p_position,
		"static_clear": p_static_clear,
		"occupied": p_occupied,
	}
