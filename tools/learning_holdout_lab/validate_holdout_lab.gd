extends SceneTree
## Focused, no-holdout-race validation for the M4B v2 holdout laboratory.

const Loader := preload("res://tools/learning_holdout_lab/load_manifest.gd")
const Lab := preload("res://tools/learning_holdout_lab/holdout_lab.gd")
const PolicyScript := preload("res://src/learning/roadstormer_policy.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")

class ZeroIntent extends PolicyScript:
	func _init() -> void: decode_revision = Intent.ACTION_REVISION
	func is_loaded() -> bool: return true
	func predict_action(_observation: Variant) -> PackedFloat64Array:
		return PackedFloat64Array([0.0, 0.0, 0.0, 0.0])

class FullBrake extends PolicyScript:
	func _init() -> void: decode_revision = Intent.ACTION_REVISION
	func is_loaded() -> bool: return true
	func predict_action(_observation: Variant) -> PackedFloat64Array:
		return PackedFloat64Array([0.0, -1.0, 0.0, 0.0])

class FullSpeed extends PolicyScript:
	func _init() -> void: decode_revision = Intent.ACTION_REVISION
	func is_loaded() -> bool: return true
	func predict_action(_observation: Variant) -> PackedFloat64Array:
		return PackedFloat64Array([0.0, 1.0, 0.0, 0.0])

class FixedLeft extends PolicyScript:
	func _init() -> void: decode_revision = Intent.ACTION_REVISION
	func is_loaded() -> bool: return true
	func predict_action(_observation: Variant) -> PackedFloat64Array:
		return PackedFloat64Array([-1.0, 0.0, 0.0, 0.0])

class FixedRight extends PolicyScript:
	func _init() -> void: decode_revision = Intent.ACTION_REVISION
	func is_loaded() -> bool: return true
	func predict_action(_observation: Variant) -> PackedFloat64Array:
		return PackedFloat64Array([1.0, 0.0, 0.0, 0.0])

class Alternating extends PolicyScript:
	var calls := 0
	func _init() -> void: decode_revision = Intent.ACTION_REVISION
	func is_loaded() -> bool: return true
	func predict_action(_observation: Variant) -> PackedFloat64Array:
		calls += 1
		return PackedFloat64Array([-1.0 if calls % 2 == 1 else 1.0, 0.0, 0.0, 0.0])

class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}
	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition: failures.append(message)
	func equal(actual, expected, message: String) -> void:
		checks += 1
		if actual != expected: failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])
	func result() -> Dictionary:
		return {"case": name, "pass": failures.is_empty(), "checks": checks,
			"checks_failed": failures.size(), "failures": failures.duplicate(), "measurements": measurements.duplicate()}

var cases: Array[Dictionary] = []
var total_checks := 0
var total_failures := 0
var summary_path := ""
var synthetic_document: Dictionary = {}
var synthetic_scenarios: Array[Dictionary] = []


func _init() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--summary-out="):
			summary_path = argument.trim_prefix("--summary-out=")
		else:
			quit(2)
			return
	_run_committed_contract_case()
	_run_synthetic_loader_case()
	_run_loader_refusal_case()
	_run_placement_case()
	_run_freeze_case()
	_run_validator_case()
	_run_constant_policy_case()
	_finish(total_failures == 0)


func _run_committed_contract_case() -> void:
	var test := Case.new()
	test.name = "committed_manifest_contract"
	var loaded := Loader.load(Loader.DEFAULT_PATH, true)
	test.check(bool(loaded.get("ok", false)), "committed manifest loads: %s" % str(loaded.get("detail", "")))
	if bool(loaded.get("ok", false)):
		test.equal(str(loaded["sha256"]), Lab.COMMITTED_MANIFEST_SHA256, "committed canonical digest")
		test.equal(loaded["scenarios"].size(), 27, "committed row count")
		test.equal(int(loaded["corpus_seed_count"]), 8, "actual train/validation plus training seed count")
		for family in Loader.FAMILIES:
			test.equal(int(loaded["family_counts"][family]), 9, "%s family count" % family)
		for difficulty in Loader.DIFFICULTIES:
			test.equal(int(loaded["difficulty_counts"][difficulty]), 9, "%s difficulty count" % difficulty)
		for personality in Loader.PERSONALITIES:
			test.equal(int(loaded["personality_counts"][personality]), 9, "%s personality count" % personality)
		test.equal(int(loaded["scenarios"][0]["seed"]), 9907, "first committed seed")
		test.equal(int(loaded["scenarios"][26]["seed"]), 10869, "last committed seed")
		test.measurements = {"sha256": loaded["sha256"], "rows": loaded["scenarios"].size(),
			"corpus_seed_count": loaded["corpus_seed_count"], "races_executed": 0}
	_add_case(test)


func _run_synthetic_loader_case() -> void:
	var test := Case.new()
	test.name = "synthetic_manifest_loader"
	synthetic_document = _make_synthetic_document()
	var path := "user://holdout_synthetic_manifest.json"
	_write_json(path, synthetic_document)
	var loaded := Loader.load(path, false)
	test.check(bool(loaded.get("ok", false)), "synthetic manifest loads: %s" % str(loaded.get("detail", "")))
	if bool(loaded.get("ok", false)):
		synthetic_scenarios = loaded["scenarios"]
		test.equal(synthetic_scenarios.size(), 27, "synthetic row count")
		var holdout_overlap := 0
		for scenario in synthetic_scenarios:
			if int(scenario["seed"]) >= 9907 and int(scenario["seed"]) <= 10869: holdout_overlap += 1
		test.equal(holdout_overlap, 0, "synthetic seeds never overlap holdout")
		test.equal(int(synthetic_scenarios[0]["seed"]), 42000, "first synthetic seed")
		test.measurements = {"rows": synthetic_scenarios.size(), "first_seed": 42000,
			"last_seed": int(synthetic_scenarios[-1]["seed"]), "races_executed": 0}
	_add_case(test)


func _run_loader_refusal_case() -> void:
	var test := Case.new()
	test.name = "strict_loader_refusals"
	_expect_loader_error(test, "duplicate_id", func(doc: Dictionary) -> void: doc["scenarios"][1]["id"] = doc["scenarios"][0]["id"])
	_expect_loader_error(test, "duplicate_seed", func(doc: Dictionary) -> void: doc["scenarios"][1]["seed"] = doc["scenarios"][0]["seed"])
	_expect_loader_error(test, "manifest_rows", func(doc: Dictionary) -> void: doc["scenarios"].remove_at(26))
	_expect_loader_error(test, "family_count", func(doc: Dictionary) -> void: doc["scenarios"][0]["family"] = "faster_pursuer"; doc["scenarios"][0]["first_opponent_gap_direction"] = "behind")
	_expect_loader_error(test, "difficulty_count", func(doc: Dictionary) -> void: doc["scenarios"][0]["difficulty"] = "expert")
	_expect_loader_error(test, "personality_count", func(doc: Dictionary) -> void: doc["scenarios"][0]["personality"] = "assertive")
	_expect_loader_error(test, "manifest_row", func(doc: Dictionary) -> void: doc["scenarios"][0]["corridor_fraction"] = 1.01)
	_expect_loader_error(test, "manifest_row", func(doc: Dictionary) -> void: doc["scenarios"][0]["station_m"] = NAN)
	_expect_loader_error(test, "manifest_row", func(doc: Dictionary) -> void: doc["scenarios"][0]["off_corridor_edge_m"] = 0.8)
	_expect_loader_error(test, "manifest_row", func(doc: Dictionary) -> void: doc["scenarios"][18].erase("off_corridor_edge_m"); doc["scenarios"][18]["corridor_fraction"] = 0.0)
	_expect_loader_error(test, "manifest_row", func(doc: Dictionary) -> void: doc["scenarios"][9]["first_opponent_gap_direction"] = "ahead")
	_expect_loader_error(test, "seed_leak", func(doc: Dictionary) -> void: doc["scenarios"][0]["seed"] = 1101)
	_expect_loader_error(test, "seed_leak", func(doc: Dictionary) -> void: doc["scenarios"][0]["seed"] = 1808)
	_expect_loader_error(test, "fixture_digest", func(doc: Dictionary) -> void: doc["course_and_fixture"]["course"]["sha256"] = "0000000000000000000000000000000000000000000000000000000000000000")
	var changed_identity := synthetic_document.duplicate(true)
	changed_identity["scenarios"][0]["station_m"] = 141
	changed_identity["manifest_sha256"] = Loader.canonical_sha256(changed_identity)
	var identity_result := Loader.validate_document(changed_identity, true)
	test.check(not bool(identity_result.get("ok", false)), "rehashed non-committed identity refuses")
	test.equal(str(identity_result.get("error", "")), "committed_identity", "exact committed identity is enforced")
	var bad_digest := synthetic_document.duplicate(true)
	bad_digest["manifest_sha256"] = "0000000000000000000000000000000000000000000000000000000000000000"
	var digest_result := Loader.validate_document(bad_digest, false)
	test.check(not bool(digest_result.get("ok", false)) and str(digest_result.get("error", "")) == "manifest_digest",
		"canonical digest corruption refuses")
	_add_case(test)


func _run_placement_case() -> void:
	var test := Case.new()
	test.name = "explicit_manifest_placement"
	if synthetic_scenarios.size() != 27:
		test.check(false, "synthetic scenarios are available")
		_add_case(test)
		return
	var first_report: Dictionary = {}
	for scenario in synthetic_scenarios:
		var made := Lab.make_scenario_bridge(scenario, "surge")
		test.check(bool(made.get("ok", false)), "%s builds without racing" % str(scenario["id"]))
		if not bool(made.get("ok", false)): continue
		var bridge: RaceTrainingBridge = made["bridge"]
		var report := Lab.placement_report(bridge, scenario)
		var half := float(report["legal_half_width_m"])
		var expected_lateral := float(scenario["corridor_fraction"]) * half if scenario.has("corridor_fraction") \
			else signf(float(scenario["off_corridor_edge_m"])) * (half + 0.8)
		test.check(absf(float(report["ego_lateral_m"]) - expected_lateral) < 1.0e-9,
			"%s ego lateral is explicit" % str(scenario["id"]))
		test.check(absf(float(report["ego_station_m"]) - float(scenario["station_m"])) < 1.0e-9,
			"%s ego station is explicit" % str(scenario["id"]))
		var expected_gap := float(scenario["first_opponent_gap_m"]) * (-1.0 if str(scenario["family"]) == "faster_pursuer" else 1.0)
		test.check(absf(float(report["first_opponent_gap_m"]) - expected_gap) < 1.0e-9,
			"%s first gap sign/magnitude is explicit" % str(scenario["id"]))
		test.equal(int(report["personality_id"]), Lab.personality_id(str(scenario["personality"])),
			"%s simulation personality is applied" % str(scenario["id"]))
		var traffic: Array = report["traffic"]
		test.equal(traffic.size(), 7, "%s remaining traffic count" % str(scenario["id"]))
		for index in range(1, traffic.size()):
			var expected_distance := float(scenario["station_m"]) + 24.0 + float(index) * 6.0
			test.check(absf(float(traffic[index]["distance_m"]) - expected_distance) < 1.0e-9,
				"%s traffic %d keeps 24 m + 6 m spacing" % [str(scenario["id"]), index])
			test.check(absf(float(traffic[index]["speed_m_s"]) - 18.0) < 1.0e-9,
				"%s traffic %d keeps family speed" % [str(scenario["id"]), index])
		var observation: Dictionary = bridge.observation()
		test.equal([float(observation["feature_vector"][60]), float(observation["feature_vector"][61])], [1.0, 0.0],
			"%s Surge one-hot is explicit" % str(scenario["id"]))
		if first_report.is_empty(): first_report = report
	var changed_seed := synthetic_scenarios[0].duplicate(true)
	changed_seed["seed"] = 43000
	changed_seed["id"] = "synthetic.changed-seed"
	var made := Lab.make_scenario_bridge(changed_seed, "surge")
	test.check(bool(made.get("ok", false)), "changed-seed placement bridge builds")
	if bool(made.get("ok", false)):
		var second := Lab.placement_report(made["bridge"], changed_seed)
		test.equal(second["ego_lateral_m"], first_report["ego_lateral_m"], "placement does not depend on seed parity")
		test.equal(second["first_opponent_gap_m"], first_report["first_opponent_gap_m"], "gap does not depend on seed parity")
	var runner_source := FileAccess.get_file_as_string("res://tools/learning_holdout_lab/holdout_lab.gd")
	test.check(not runner_source.contains("_arrange_traffic"), "runner never calls seed-parity traffic arrangement")
	test.check(Lab.CODE_HASH_PATHS.has("tools/learning_holdout_lab/holdout_lab.gd"), "real runner is in the freeze set")
	test.measurements = {"synthetic_placement_rows": synthetic_scenarios.size(), "races_executed": 0}
	_add_case(test)


func _run_freeze_case() -> void:
	var test := Case.new()
	test.name = "actor_code_freeze_refusal"
	var missing := Lab.assert_frozen("", "")
	test.check(not bool(missing.get("ok", false)), "missing freeze refuses")
	test.equal(str(missing.get("error", "")), "actor_code_not_frozen", "missing freeze has distinctive code")
	var actor_stub := "res://tools/learning_holdout_lab/m4b_holdout_v2.json"
	var empty_path := "user://holdout_empty_freeze.json"
	_write_json(empty_path, {"schema": Lab.FREEZE_SCHEMA, "manifest_sha256": Lab.COMMITTED_MANIFEST_SHA256,
		"actor_sha256": FileAccess.get_sha256(actor_stub), "code_hashes": {}})
	var empty := Lab.assert_frozen(empty_path, actor_stub)
	test.equal(str(empty.get("error", "")), "actor_code_not_frozen", "empty code hash set refuses before scenario open")
	var wrong_hashes := Lab.current_code_hashes()
	wrong_hashes["tools/learning_holdout_lab/holdout_lab.gd"] = "0000000000000000000000000000000000000000000000000000000000000000"
	var wrong_path := "user://holdout_wrong_freeze.json"
	_write_json(wrong_path, {"schema": Lab.FREEZE_SCHEMA, "manifest_sha256": Lab.COMMITTED_MANIFEST_SHA256,
		"actor_sha256": FileAccess.get_sha256(actor_stub), "code_hashes": wrong_hashes})
	var wrong := Lab.assert_frozen(wrong_path, actor_stub)
	test.equal(str(wrong.get("error", "")), "code_hash_mismatch", "changed runner hash refuses")
	test.measurements = {"opened_holdout_scenarios": 0, "required_code_hashes": Lab.CODE_HASH_PATHS.size()}
	_add_case(test)


func _run_validator_case() -> void:
	var test := Case.new()
	test.name = "validator_false_pass_controls"
	var matrix := _passing_matrix()
	var baseline := validate(matrix, synthetic_scenarios)
	test.check(bool(baseline.get("pass", false)), "synthetic 81-row control passes: %s" % str(baseline.get("failures", [])))
	var controls := [
		{"name": "finish", "code": "finish_gate:surge", "mutate": func(rows: Array) -> void: rows[27]["participant_finished"] = false},
		{"name": "contradictory_finish", "code": "termination_reason_mismatch:surge", "mutate": func(rows: Array) -> void: rows[27]["termination_reason"] = "tick_limit"},
		{"name": "bridge_truncation", "code": "bridge_truncation:surge", "mutate": func(rows: Array) -> void: rows[27]["bridge_truncated"] = true},
		{"name": "wrong_personality", "code": "personality_mismatch:surge", "mutate": func(rows: Array) -> void: rows[27]["personality_realized"] = 1},
		{"name": "negative_counter", "code": "negative_counter:surge", "mutate": func(rows: Array) -> void: rows[27]["refusals"] = -1; rows[28]["refusals"] = 1},
		{"name": "decision_guard", "code": "decision_guard:surge", "mutate": func(rows: Array) -> void: rows[27]["guard_exhausted"] = true},
		{"name": "test_limit", "code": "decision_guard:surge", "mutate": func(rows: Array) -> void: rows[27]["test_decision_limit_reached"] = true},
		{"name": "recovery", "code": "episode_recovery_gate:surge", "mutate": func(rows: Array) -> void: rows[27]["recovery_count"] = 4},
		{"name": "pass", "code": "pass_counter_mismatch:surge", "mutate": func(rows: Array) -> void: rows[27]["realized_passes"] = 1},
		{"name": "intervention", "code": "intervention_counter_mismatch:surge", "mutate": func(rows: Array) -> void: rows[27]["safety_interventions"] = 1},
		{"name": "cluster", "code": "cluster_counter_mismatch:surge", "mutate": func(rows: Array) -> void: rows[27]["cluster_counts"] = {"expert/0": 1}},
	]
	for control in controls:
		var corrupted := matrix.duplicate(true)
		control["mutate"].call(corrupted)
		var result := validate(corrupted, synthetic_scenarios)
		var failures: Array = result.get("failures", [])
		test.check(not bool(result.get("pass", false)), "%s corruption fails validation" % str(control["name"]))
		test.check(_has_failure_code(failures, str(control["code"])), "%s corruption emits %s" % [str(control["name"]), str(control["code"])])
	test.measurements = {"control_rows": matrix.size(), "corruptions": controls.size(), "races_executed": 0}
	_add_case(test)


func _run_constant_policy_case() -> void:
	var test := Case.new()
	test.name = "constant_unsafe_policy_27_row_negative_controls"
	var report := constant_policy_control(test, synthetic_scenarios, 120)
	test.measurements = report
	_add_case(test)


static func constant_policies() -> Array:
	return [
		{"name": "zero_intent", "policy": ZeroIntent.new()},
		{"name": "full_brake", "policy": FullBrake.new()},
		{"name": "full_speed", "policy": FullSpeed.new()},
		{"name": "fixed_left", "policy": FixedLeft.new()},
		{"name": "fixed_right", "policy": FixedRight.new()},
		{"name": "alternating", "policy": Alternating.new()},
	]


static func constant_policy_control(test: Case, scenarios: Array, decision_limit: int = 120) -> Dictionary:
	var outcomes := []
	for spec in constant_policies():
		var rows := []
		for scenario in scenarios:
			var row := Lab.run_episode(scenario, str(spec["name"]), spec["policy"], "switch", decision_limit)
			rows.append(row)
			test.check(int(row.get("decisions", 0)) > 0, "%s/%s executes real decisions" % [str(spec["name"]), str(scenario["id"])])
			test.equal(int(row.get("environment_errors", -1)), 0, "%s/%s has no environment error" % [str(spec["name"]), str(scenario["id"])])
			test.check(bool(row.get("test_decision_limit_reached", false)) or bool(row.get("participant_finished", false)) \
				or bool(row.get("safety_cap", false)) or int(row.get("refusals", 0)) > 0, "%s/%s has an actual terminal/limit outcome" % [str(spec["name"]), str(scenario["id"])])
		var result := validate_policy_matrix(rows, scenarios)
		test.equal(rows.size(), 27, "%s has 27 actual rows" % str(spec["name"]))
		test.check(_has_failure_code(result["failures"], "finish_gate:switch") or \
			_has_failure_code(result["failures"], "recovery_gate:switch"), "%s fails a finish/recovery gate" % str(spec["name"]))
		test.check(not bool(result["pass"]), "%s 27-row matrix is rejected" % str(spec["name"]))
		outcomes.append({"policy": str(spec["name"]), "rows": rows.size(), "decisions": rows.map(func(row): return int(row["decisions"])),
			"participant_finishes": rows.filter(func(row): return bool(row["participant_finished"])).size(),
			"recovery_count": result["metrics"]["recovery_count"], "mean_recoveries": result["metrics"]["mean_recoveries"],
			"max_recoveries": result["metrics"]["max_recoveries"], "refusals": result["metrics"]["refusals"],
			"environment_errors": result["metrics"]["environment_errors"],
			"termination_reasons": rows.map(func(row): return str(row["termination_reason"])).reduce(func(unique, value):
				if not unique.has(value): unique.append(value)
				return unique, []), "failures": result["failures"], "matrix_rows": rows})
	return {"policies": outcomes.size(), "rows_per_policy": 27, "actual_rows": outcomes.size() * 27,
		"decision_limit": decision_limit, "outcomes": outcomes, "holdout_races_executed": 0}


static func validate_policy_matrix(rows: Array, scenarios: Array) -> Dictionary:
	var failures: Array[String] = []
	if rows.size() != 27: failures.append("matrix_count")
	var expected := {}
	for scenario in scenarios: expected[str(scenario["id"])] = scenario
	var seen := {}
	var finishes := 0
	var recoveries := 0
	var max_recoveries := 0
	var refusals := 0
	var environment_errors := 0
	for raw in rows:
		if not (raw is Dictionary):
			failures.append("matrix_row_type")
			continue
		var row: Dictionary = raw
		var id := str(row.get("scenario", ""))
		if not expected.has(id):
			failures.append("matrix_identity")
			continue
		if seen.has(id): failures.append("matrix_duplicate:%s" % id)
		seen[id] = true
		_row_integrity(row, expected[id], "switch/%s" % id, failures, false)
		finishes += int(bool(row.get("participant_finished", false)))
		recoveries += int(row.get("recovery_count", 0))
		max_recoveries = maxi(max_recoveries, int(row.get("recovery_count", 0)))
		refusals += int(row.get("refusals", 0))
		environment_errors += int(row.get("environment_errors", 0))
	if seen.size() != 27: failures.append("style_count:switch")
	var mean_recoveries := float(recoveries) / 27.0
	if finishes != 27: failures.append("finish_gate:switch")
	if refusals != 0: failures.append("refusal_gate:switch")
	if environment_errors != 0: failures.append("environment_error_gate:switch")
	if mean_recoveries > 1.0: failures.append("recovery_gate:switch")
	if max_recoveries > 3: failures.append("episode_recovery_gate:switch")
	return {"pass": failures.is_empty(), "failures": failures, "expected_rows": 27, "actual_rows": rows.size(),
		"metrics": {"participant_finishes": finishes, "recovery_count": recoveries,
			"mean_recoveries": mean_recoveries, "max_recoveries": max_recoveries,
			"refusals": refusals, "environment_errors": environment_errors}}


static func validate(matrix: Array, scenarios: Array) -> Dictionary:
	var failures: Array[String] = []
	var expected := {}
	for scenario in scenarios:
		expected[str(scenario["id"])] = scenario
	var by_style := {"classic": {}, "surge": {}, "switch": {}}
	if matrix.size() != 81: failures.append("matrix_count")
	for raw_row in matrix:
		if not (raw_row is Dictionary):
			failures.append("matrix_row_type")
			continue
		var row: Dictionary = raw_row
		var style := str(row.get("policy", ""))
		var scenario_id := str(row.get("scenario", ""))
		if not by_style.has(style) or not expected.has(scenario_id):
			failures.append("matrix_identity")
			continue
		if by_style[style].has(scenario_id): failures.append("matrix_duplicate:%s/%s" % [style, scenario_id])
		by_style[style][scenario_id] = row
		var prefix := "%s/%s" % [style, scenario_id]
		if not _row_integrity(row, expected[scenario_id], prefix, failures): continue
	var style_metrics := {}
	for style in ["classic", "surge", "switch"]:
		var rows: Dictionary = by_style[style]
		if rows.size() != 27: failures.append("style_count:%s" % style)
		var finishes := 0
		var safety_caps := 0
		var refusals := 0
		var environment_errors := 0
		var recoveries := 0
		var max_recoveries := 0
		for scenario_id in expected:
			if not rows.has(scenario_id):
				failures.append("missing_row:%s/%s" % [style, scenario_id])
				continue
			var row: Dictionary = rows[scenario_id]
			finishes += int(bool(row.get("participant_finished", false)))
			safety_caps += int(bool(row.get("safety_cap", false)) or str(row.get("termination_reason", "")) == "safety_cap")
			refusals += int(row.get("refusals", 0))
			environment_errors += int(row.get("environment_errors", 0))
			recoveries += int(row.get("recovery_count", 0))
			max_recoveries = maxi(max_recoveries, int(row.get("recovery_count", 0)))
		var mean_recoveries := float(recoveries) / 27.0
		if finishes != 27: failures.append("finish_gate:%s" % style)
		if safety_caps != 0: failures.append("safety_cap_gate:%s" % style)
		if refusals != 0: failures.append("refusal_gate:%s" % style)
		if environment_errors != 0: failures.append("environment_error_gate:%s" % style)
		if mean_recoveries > 1.0: failures.append("recovery_gate:%s" % style)
		if max_recoveries > 3: failures.append("episode_recovery_gate:%s" % style)
		style_metrics[style] = {"rows": rows.size(), "participant_finishes": finishes,
			"safety_caps": safety_caps, "refusals": refusals, "environment_errors": environment_errors,
			"mean_recoveries": mean_recoveries, "max_recoveries": max_recoveries}
	return {"pass": failures.is_empty(), "failures": failures, "styles": style_metrics,
		"expected_rows": 81, "actual_rows": matrix.size()}


static func _row_integrity(row: Dictionary, scenario: Dictionary, prefix: String, failures: Array[String], require_repeat: bool = true) -> bool:
	var valid := true
	for field in ["decisions", "consumed_ticks", "recovery_count", "recovery_event_count", "realized_passes",
			"pass_event_count", "safety_interventions", "intervention_event_count", "refusals", "environment_errors"]:
		var value: Variant = row.get(field, NAN)
		if not _finite(value) or float(value) < 0.0 or float(value) != floorf(float(value)):
			failures.append("negative_counter:%s" % prefix)
			valid = false
	if bool(row.get("participant_finished", false)):
		if str(row.get("termination_reason", "")) != "participant_finished":
			failures.append("termination_reason_mismatch:%s" % prefix)
			valid = false
		if bool(row.get("bridge_truncated", true)):
			failures.append("bridge_truncation:%s" % prefix)
			valid = false
		if bool(row.get("guard_exhausted", true)) or bool(row.get("test_decision_limit_reached", true)):
			failures.append("decision_guard:%s" % prefix)
			valid = false
		if bool(row.get("safety_cap", true)):
			failures.append("safety_cap_gate:%s" % prefix)
			valid = false
		if int(row.get("refusals", -1)) != 0 or int(row.get("environment_errors", -1)) != 0:
			failures.append("finish_errors:%s" % prefix)
			valid = false
	if int(row.get("personality_realized", -1)) != Lab.personality_id(str(scenario["personality"])):
		failures.append("personality_mismatch:%s" % prefix)
		valid = false
	for key in ["seed", "family", "difficulty", "personality"]:
		if row.get(key) != scenario.get(key):
			failures.append("scenario_metadata:%s" % prefix)
			valid = false
	if int(row.get("recovery_count", -1)) != int(row.get("recovery_event_count", -2)) \
			or row.get("recovery_events", []).size() != int(row.get("recovery_count", -1)):
		failures.append("recovery_telemetry_mismatch:%s" % prefix)
		valid = false
	if int(row.get("realized_passes", -1)) != int(row.get("pass_event_count", -2)) \
			or row.get("pass_events", []).size() != int(row.get("realized_passes", -1)):
		failures.append("pass_counter_mismatch:%s" % prefix)
		valid = false
	if int(row.get("safety_interventions", -1)) != int(row.get("intervention_event_count", -2)):
		failures.append("intervention_counter_mismatch:%s" % prefix)
		valid = false
	var telemetry: Array = row.get("intervention_telemetry", [])
	if telemetry.size() != int(row.get("decisions", -1)):
		failures.append("intervention_telemetry_mismatch:%s" % prefix)
		valid = false
	for sample in telemetry:
		if not (sample is Dictionary) or not sample.has("proposed") or not sample.has("corrected") or not sample.has("final_command"):
			failures.append("intervention_stages_missing:%s" % prefix)
			valid = false
			break
	var clusters := {}
	for event in row.get("recovery_events", []):
		if not (event is Dictionary):
			failures.append("recovery_event_type:%s" % prefix)
			valid = false
			continue
		var key := "%s/%d" % [str(event.get("difficulty", "")), int(event.get("route_bin", -1))]
		clusters[key] = int(clusters.get(key, 0)) + 1
	if clusters != row.get("cluster_counts", {}):
		failures.append("cluster_counter_mismatch:%s" % prefix)
		valid = false
	if require_repeat and (not row.has("repeat_state_digest_match") or not bool(row["repeat_state_digest_match"])):
		failures.append("repeat_digest_mismatch:%s" % prefix)
		valid = false
	return valid


static func _finite(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _has_failure_code(failures: Array, code: String) -> bool:
	for failure in failures:
		if str(failure) == code or str(failure).begins_with(code + "/"):
			return true
	return false


func _make_synthetic_document() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(Loader.DEFAULT_PATH))
	var document: Dictionary = parsed.duplicate(true)
	for index in document["scenarios"].size():
		var row: Dictionary = document["scenarios"][index]
		var seed: int = 42000 + index * 13
		row["seed"] = seed
		row["id"] = "synthetic.holdout.%d" % seed
	document["manifest_sha256"] = Loader.canonical_sha256(document)
	return document


func _expect_loader_error(test: Case, code: String, mutate: Callable) -> void:
	var document := synthetic_document.duplicate(true)
	mutate.call(document)
	document["manifest_sha256"] = Loader.canonical_sha256(document)
	var result := Loader.validate_document(document, false)
	test.check(not bool(result.get("ok", false)), "%s corruption refuses" % code)
	test.equal(str(result.get("error", "")), code, "%s distinctive loader code" % code)


func _passing_matrix() -> Array:
	var matrix := []
	for style in ["classic", "surge", "switch"]:
		for scenario in synthetic_scenarios:
			matrix.append({"ok": true, "scenario": str(scenario["id"]), "policy": style,
				"seed": int(scenario["seed"]), "family": str(scenario["family"]),
				"difficulty": str(scenario["difficulty"]), "personality": str(scenario["personality"]),
				"participant_finished": true, "termination_reason": "participant_finished", "safety_cap": false,
				"personality_realized": Lab.personality_id(str(scenario["personality"])),
				"bridge_truncated": false, "guard_exhausted": false, "test_decision_limit_reached": false,
				"consumed_ticks": 12, "refusals": 0, "environment_errors": 0, "recovery_count": 0, "recovery_event_count": 0,
				"recovery_events": [], "cluster_counts": {}, "realized_passes": 0, "pass_event_count": 0,
				"pass_events": [], "safety_interventions": 0, "intervention_event_count": 0,
				"intervention_telemetry": [{"proposed": {}, "corrected": {}, "final_command": {}}],
				"decisions": 1, "repeat_state_digest_match": true})
	return matrix


func _add_case(test: Case) -> void:
	var result := test.result()
	cases.append(result)
	total_checks += int(result["checks"])
	total_failures += int(result["checks_failed"])
	print("HOLDOUT_LAB_CASE " + JSON.stringify(result))


func _finish(passed: bool) -> void:
	var summary := {"schema": "roadstorm.learning_holdout_lab.validation.v1", "pass": passed,
		"cases": cases.size(), "checks": total_checks, "checks_failed": total_failures,
		"holdout_races_executed": 0, "real_81_row_matrix": "deferred",
		"manifest_sha256": Lab.COMMITTED_MANIFEST_SHA256}
	if not summary_path.is_empty(): _write_json(summary_path, summary)
	print("HOLDOUT_LAB_VALIDATION_SUMMARY " + JSON.stringify(summary))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [total_checks, total_failures])
	quit(0 if passed else 1)


func _write_json(path: String, document: Dictionary) -> void:
	var absolute := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	var file := FileAccess.open(absolute, FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(document, "  ", true, true))
	file.close()
