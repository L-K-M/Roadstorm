extends SceneTree
## Distinctive false-PASS negative controls. The constant-policy controls run at
## full length in validate_holdout_lab.gd.
## Exit 74 is expected by run_validation.sh only when every control behaves.

const Loader := preload("res://tools/learning_holdout_lab/load_manifest.gd")
const Lab := preload("res://tools/learning_holdout_lab/holdout_lab.gd")
const Validator := preload("res://tools/learning_holdout_lab/validate_holdout_lab.gd")


func _init() -> void:
	var loaded := Loader.load(Loader.DEFAULT_PATH, true)
	if not bool(loaded.get("ok", false)):
		quit(1)
		return
	var document: Dictionary = loaded["manifest"].duplicate(true)
	for index in document["scenarios"].size():
		var row: Dictionary = document["scenarios"][index]
		var seed: int = 51000 + index * 17
		row["seed"] = seed
		row["id"] = "synthetic.probe.%d" % seed
	document["manifest_sha256"] = Loader.canonical_sha256(document)
	var synthetic := Loader.validate_document(document, false)
	if not bool(synthetic.get("ok", false)):
		quit(1)
		return
	var scenarios: Array[Dictionary] = synthetic["scenarios"]
	var matrix := _passing_matrix(scenarios)
	var baseline := Validator.validate(matrix, scenarios)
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
	var control_reports := []
	var passed := bool(baseline.get("pass", false))
	for control in controls:
		var corrupted := matrix.duplicate(true)
		control["mutate"].call(corrupted)
		var result := Validator.validate(corrupted, scenarios)
		var failures: Array = result.get("failures", [])
		var detected := not bool(result.get("pass", false)) and _has_failure_code(failures, str(control["code"]))
		passed = passed and detected
		control_reports.append({"corruption": str(control["name"]), "expected_code": str(control["code"]),
			"detected": detected, "failures": failures.duplicate()})
	var freeze := Lab.assert_frozen("", "")
	passed = passed and str(freeze.get("error", "")) == "actor_code_not_frozen"
	var report := {"schema": "roadstorm.learning_holdout_lab.failure_probe.v1", "pass": passed,
		"baseline_passed": bool(baseline.get("pass", false)), "false_pass_controls": control_reports,
		"freeze_refusal_code": str(freeze.get("error", "")),
		"synthetic_first_seed": int(scenarios[0]["seed"]), "synthetic_last_seed": int(scenarios[-1]["seed"]),
		"constant_policy_controls": "full-length 27-row matrices run in validate_holdout_lab.gd",
		"holdout_races_executed": 0, "real_81_row_matrix": "deferred", "expected_exit_code": 74}
	print("HOLDOUT_LAB_FAILURE_PROBE " + JSON.stringify(report))
	quit(74 if passed else 1)


func _has_failure_code(failures: Array, code: String) -> bool:
	for failure in failures:
		if str(failure) == code or str(failure).begins_with(code + "/"):
			return true
	return false


func _passing_matrix(scenarios: Array) -> Array:
	var matrix := []
	for style in ["classic", "surge", "switch"]:
		for scenario in scenarios:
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
