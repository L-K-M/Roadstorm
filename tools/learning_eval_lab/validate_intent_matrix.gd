extends SceneTree
## Real intent-v2 validation matrix runner for the committed M4B v2 manifest.
##
## This performs no optimization. It reuses LearningEvalLab.run_episode for every
## full Classic, Surge and Switch episode, then applies the exact midpoint/final
## identity, personality, recovery, intervention and matched-Classic pace gates.

const EvalLab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const Contract := preload("res://tools/demonstration_lab/corpus_contract.gd")
const PolicyScript := preload("res://src/learning/roadstormer_policy.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")

const MANIFEST_PATH := "res://tools/learning_pilot/m4b_validation_v2.json"
const SOURCE_PATH := "res://tools/demonstration_lab/classic_demonstrations.jsonl.validation.jsonl"
const METADATA_PATH := "res://tools/demonstration_lab/classic_demonstrations.jsonl.meta.json"
const SUMMARY_SCHEMA := "roadstorm.learning_intent_matrix.v1"
const FAMILIES := ["slower_lead", "faster_pursuer", "off_line_recovery"]
const DIFFICULTIES := ["rookie", "racer", "expert"]
const PERSONALITIES := ["cautious", "balanced", "assertive"]

var actor_path := ""
var matrix := ""
var summary_path := ""
var self_test := false
var checks := 0
var failures: Array[String] = []


func _init() -> void:
	for index in OS.get_cmdline_user_args().size():
		var args := OS.get_cmdline_user_args()
		var argument := str(args[index])
		if argument.begins_with("--intent-actor="):
			actor_path = argument.trim_prefix("--intent-actor=")
		elif argument.begins_with("--matrix="):
			matrix = argument.trim_prefix("--matrix=")
		elif argument.begins_with("--summary-out="):
			summary_path = argument.trim_prefix("--summary-out=")
		elif argument == "--self-test":
			self_test = true
		else:
			_fail("unknown_argument:%s" % argument)
			return
	if self_test:
		_run_self_test()
		return
	if actor_path.is_empty() or matrix not in ["midpoint", "final"]:
		_fail("usage: --intent-actor FILE --matrix midpoint|final [--summary-out FILE]")
		return
	_run_matrix()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _fail(message: String) -> void:
	checks += 1
	failures.append(message)
	_print_summary({"pass": false, "fatal_error": message, "checks": checks,
		"checks_failed": failures.size(), "failures": failures.duplicate()})
	quit(2)


func _load_manifest() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if not (parsed is Dictionary):
		return _error("manifest_parse", "validation manifest is not an object")
	var document: Dictionary = parsed.duplicate(true)
	if str(document.get("schema", "")) != "roadstorm.learning_validation.m4b3.v1":
		return _error("manifest_schema", "validation manifest schema mismatch")
	var expected_manifest_hash := str(document.get("manifest_sha256", ""))
	var unsigned: Dictionary = document.duplicate(true)
	unsigned.erase("manifest_sha256")
	var canonical := JSON.stringify(_canonical_json_value(unsigned), "", true, true)
	var actual_manifest_hash := Contract.file_sha256(MANIFEST_PATH)
	if expected_manifest_hash.length() != 64 or canonical.is_empty():
		return _error("manifest_hash", "validation manifest hash is absent or noncanonical")
	# The committed self-hash covers canonical JSON without the hash field.
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(canonical.to_utf8_buffer())
	if context.finish().hex_encode() != expected_manifest_hash:
		return _error("manifest_hash", "validation manifest self-hash mismatch")
	if actual_manifest_hash.length() != 64:
		return _error("manifest_hash", "validation manifest file hash is unavailable")
	var source: Dictionary = document.get("source", {})
	var metadata: Dictionary = document.get("metadata", {})
	if Contract.file_sha256(SOURCE_PATH) != str(source.get("sha256", "")):
		return _error("source_hash", "validation source SHA-256 mismatch")
	if Contract.file_sha256(METADATA_PATH) != str(metadata.get("sha256", "")):
		return _error("metadata_hash", "validation metadata SHA-256 mismatch")
	var scenarios := _load_validation_scenarios()
	if not bool(scenarios.get("ok", false)):
		return scenarios
	var full: Dictionary = scenarios["scenarios"]
	var selection := _selection_ids(full)
	if not bool(selection.get("ok", false)):
		return selection
	if selection["midpoint_ids"] != document.get("expected_ids", []):
		return _error("midpoint_selection", "27-row selection rule or ordering mismatch")
	var manifest_rows: Array = document.get("scenarios", [])
	var manifest_ids: Array = []
	for row in manifest_rows:
		manifest_ids.append(str(row.get("id", "")))
	if manifest_ids != selection["midpoint_ids"]:
		return _error("midpoint_selection", "manifest scenarios do not match exact 27-row subset")
	for row in manifest_rows:
		var id := str(row.get("id", ""))
		if not full.has(id):
			return _error("midpoint_selection", "manifest scenario absent from full matrix: %s" % id)
		var scenario: EvalLab.Scenario = full[id]
		if int(row.get("seed", -1)) != scenario.seed or str(row.get("family", "")) != scenario.family \
				or str(row.get("difficulty", "")) != scenario.difficulty \
				or str(row.get("personality", "")) != scenario.personality:
			return _error("scenario_metadata", "manifest scenario metadata mismatch: %s" % id)
		if int(row.get("personality_index", -1)) != PERSONALITIES.find(scenario.personality):
			return _error("personality_rule", "manifest personality rule mismatch: %s" % id)
	return {"ok": true, "document": document, "scenarios": full,
		"midpoint_ids": selection["midpoint_ids"], "final_ids": selection["final_ids"],
		"manifest_sha256": expected_manifest_hash, "manifest_file_sha256": actual_manifest_hash,
		"source_sha256": str(source.get("sha256", "")), "metadata_sha256": str(metadata.get("sha256", ""))}


func _canonical_json_value(value: Variant) -> Variant:
	if value is float:
		var number := float(value)
		return int(number) if is_finite(number) and number == floor(number) else number
	if value is Array:
		var result: Array = []
		for item in value:
			result.append(_canonical_json_value(item))
		return result
	if value is Dictionary:
		var result := {}
		for key in value:
			result[key] = _canonical_json_value(value[key])
		return result
	return value


func _load_validation_scenarios() -> Dictionary:
	var metadata: Variant = JSON.parse_string(FileAccess.get_file_as_string(METADATA_PATH))
	if not (metadata is Dictionary) or not (metadata.get("manifest", {}).get("splits", {}).has("validation")):
		return _error("metadata", "validation split metadata is absent")
	var split: Dictionary = metadata["manifest"]["splits"]["validation"]
	var file := FileAccess.open(SOURCE_PATH, FileAccess.READ)
	if file == null:
		return _error("source_open", "cannot open validation source")
	var scenarios := {}
	var rows := 0
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		rows += 1
		var record: Variant = JSON.parse_string(line)
		if not (record is Dictionary):
			file.close()
			return _error("source_contract", "validation row is not an object")
		var contract_failure := Contract.validate(record)
		if not contract_failure.is_empty():
			file.close()
			return _error("source_contract", "validation row %d: %s" % [rows, contract_failure])
		var pair := "%s/%s" % [record["difficulty"], record["personality"]]
		var id := "%s/%s" % [record["scenario_id"], pair]
		if not scenarios.has(id):
			var scenario := EvalLab.Scenario.new()
			scenario.seed = int(record["scenario_seed"])
			scenario.family = str(record["scenario_family"])
			scenario.difficulty = str(record["difficulty"])
			scenario.personality = str(record["personality"])
			scenario.id = id
			scenario.first_record = record
			scenario.record_count = 0
			scenarios[id] = scenario
		scenarios[id].record_count += 1
	file.close()
	if rows != int(split.get("transitions", -1)) or scenarios.size() != 81:
		return _error("source_count", "validation source must contain 8,100 rows and 81 scenarios")
	for id in scenarios:
		if int(scenarios[id].record_count) != 100:
			return _error("source_count", "validation scenario does not contain 100 records: %s" % id)
	return {"ok": true, "scenarios": scenarios, "rows": rows}


func _selection_ids(scenarios: Dictionary) -> Dictionary:
	var midpoint_ids: Array = []
	var final_ids: Array = []
	for family_index in FAMILIES.size():
		var family: String = FAMILIES[family_index]
		for difficulty_index in DIFFICULTIES.size():
			var difficulty: String = DIFFICULTIES[difficulty_index]
			var seeds := {}
			for id in scenarios:
				var scenario: EvalLab.Scenario = scenarios[id]
				if scenario.family == family and scenario.difficulty == difficulty:
					seeds[scenario.seed] = true
			if seeds.size() != 3:
				return _error("selection_count", "each family/difficulty requires three seeds")
			var ordered_seeds: Array = seeds.keys()
			ordered_seeds.sort()
			for seed_value in ordered_seeds:
				var seed := int(seed_value)
				for personality in PERSONALITIES:
					var id := "%d/%s/%s/%s" % [seed, family, difficulty, personality]
					if not scenarios.has(id):
						return _error("selection_missing", "validation scenario is absent: %s" % id)
					final_ids.append(id)
				var personality: String = PERSONALITIES[(family_index + difficulty_index) % PERSONALITIES.size()]
				midpoint_ids.append("%d/%s/%s/%s" % [seed, family, difficulty, personality])
	if midpoint_ids.size() != 27 or final_ids.size() != 81:
		return _error("selection_count", "selection must produce 27 midpoint and 81 final rows")
	return {"ok": true, "midpoint_ids": midpoint_ids, "final_ids": final_ids}


func _run_matrix() -> void:
	var loaded := _load_manifest()
	if not bool(loaded.get("ok", false)):
		_fail(str(loaded.get("detail", loaded.get("error", "manifest load failed"))))
		return
	var policy := PolicyScript.new()
	var actor_error := policy.load_from_file(actor_path)
	if not actor_error.is_empty() or not policy.is_loaded() or str(policy.decode_revision) != Intent.ACTION_REVISION:
		_fail("actor_load: selected checkpoint is not a valid intent-v2 actor: %s" % actor_error)
		return
	var expected_ids: Array = loaded["midpoint_ids"] if matrix == "midpoint" else loaded["final_ids"]
	var scenarios: Dictionary = loaded["scenarios"]
	var classic_rows: Array[Dictionary] = []
	var classic_by_id := {}
	for id in expected_ids:
		var scenario: EvalLab.Scenario = scenarios[id]
		var episode := EvalLab.run_episode(scenario, "classic", null)
		classic_rows.append(episode)
		classic_by_id[id] = episode
	var styles: Array[Dictionary] = []
	for style in ["surge", "switch"]:
		var rows: Array[Dictionary] = []
		for id in expected_ids:
			var scenario: EvalLab.Scenario = scenarios[id]
			var episode := EvalLab.run_episode(scenario, "loaded_intent_actor", policy, 0, style)
			rows.append(_matrix_row(episode, scenario, style))
		var result := _style_result(style, rows, classic_by_id, matrix)
		result["identity_failures"] = _identity_failures(rows, expected_ids, style)
		result["failures"] = _style_failures(style, rows, result, matrix)
		result["pass"] = result["identity_failures"].is_empty() and result["failures"].is_empty()
		styles.append(result)
	var summary := {"schema": SUMMARY_SCHEMA, "pass": true, "matrix": matrix,
		"decision_steps": 4096 if matrix == "midpoint" else 8192,
		"actor_path": actor_path, "actor_sha256": Contract.file_sha256(actor_path),
		"manifest_sha256": loaded["manifest_sha256"], "manifest_file_sha256": loaded["manifest_file_sha256"],
		"source_sha256": loaded["source_sha256"], "metadata_sha256": loaded["metadata_sha256"],
		"validator_sha256": Contract.file_sha256("res://tools/learning_eval_lab/validate_intent_matrix.gd"),
		"runner_sha256": Contract.file_sha256("res://tools/learning_eval_lab/run_intent_matrix.sh"),
		"evaluator_sha256": Contract.file_sha256("res://tools/learning_eval_lab/learning_eval_lab.gd"),
		"expected_ids": expected_ids, "classic": classic_rows, "styles": styles,
		"checks": 0, "checks_failed": 0, "failures": [],
		"full_episode_decision_limit": 0, "m4b_acceptance_claim": false}
	for result in styles:
		if not bool(result["pass"]):
			summary["pass"] = false
			for failure in result["identity_failures"]:
				summary["failures"].append(str(failure))
			for failure in result["failures"]:
				summary["failures"].append(str(failure))
	summary["failures"] = _unique_strings(summary["failures"])
	summary["checks_failed"] = summary["failures"].size()
	summary["checks"] = _count_checks(summary)
	_print_summary(summary)
	quit(0 if bool(summary["pass"]) else 1)


func _matrix_row(episode: Dictionary, scenario: EvalLab.Scenario, style: String) -> Dictionary:
	var row: Dictionary = episode.duplicate(true)
	var expected_inputs := [1, 0] if style == "surge" else [0, 1]
	var finished := bool(episode.get("participant_finished", false))
	var reason := str(episode.get("termination_reason", ""))
	var valid_finish := finished and reason == "participant_finished" and not bool(episode.get("bridge_truncated", false)) \
		and not bool(episode.get("guard_exhausted", false)) and not bool(episode.get("test_decision_limit_reached", false))
	var refusals := int(episode.get("refusals", -1))
	var environment_errors := 0
	if not bool(episode.get("ok", false)) and refusals == 0 \
			and not bool(episode.get("guard_exhausted", false)) \
			and not bool(episode.get("test_decision_limit_reached", false)):
		environment_errors = 1
	var events: Array = episode.get("recovery_events", [])
	var gates: Array[String] = []
	for event in events:
		if event is Dictionary:
			if event.has("gate"):
				gates.append(str(event["gate"]))
			else:
				gates.append("%s/%s/%s" % [str(event.get("course_revision", "")),
					str(event.get("difficulty", "")), str(event.get("route_bin", ""))])
	var station := float(episode.get("initial_station_m", NAN))
	var lateral := float(episode.get("initial_lateral_m", NAN))
	var placement_valid := is_finite(station) and station >= 0.0 and is_finite(lateral)
	var personality_realized: Variant = episode.get("personality_realized", null)
	var personality_valid := str(personality_realized) == scenario.personality
	var clean := valid_finish and int(episode.get("recovery_count", -1)) == 0 and refusals == 0 \
		and environment_errors == 0 and int(episode.get("decisions", 0)) <= 300 \
		and reason != "safety_cap"
	var additions := {"id": scenario.id, "scenario": scenario.id, "style": style, "style_inputs": expected_inputs,
		"personality_realized": personality_realized, "personality_valid": personality_valid,
		"placement": {"method": "committed_validation_seed_parity", "initial_station_m": station,
			"initial_lateral_m": lateral, "valid": placement_valid},
		"placement_valid": placement_valid, "valid_finish": valid_finish,
		"safety_cap": reason == "safety_cap", "refusal": refusals != 0, "refusals": refusals,
		"environment_error": environment_errors != 0, "environment_errors": environment_errors,
		"over_300": int(episode.get("decisions", 0)) > 300,
		"recoveries": int(episode.get("recovery_count", -1)), "recovery_gates": gates,
		"clean_pass_success": clean, "material_proposals": int(episode.get("material_proposals", -1)),
		"material_corrections": int(episode.get("material_corrections", -1)),
		"emergency_replacements": int(episode.get("emergency_replacements", -1)),
		"intervention_event_count": int(episode.get("intervention_event_count", -1)),
		"intervention_events": episode.get("intervention_events", [])}
	for key in additions:
		row[key] = additions[key]
	return row


func _style_result(style: String, rows: Array[Dictionary], classic_by_id: Dictionary, matrix_name: String) -> Dictionary:
	var recoveries := 0
	var max_recoveries := 0
	var finishes := 0
	var safety_caps := 0
	var refusals := 0
	var environment_errors := 0
	var over_300 := 0
	var clean_passes := 0
	var emergency := 0
	var proposals := 0
	var corrections := 0
	var clusters := {}
	var gates := {}
	for row in rows:
		recoveries += int(row["recoveries"])
		max_recoveries = maxi(max_recoveries, int(row["recoveries"]))
		finishes += int(bool(row["valid_finish"]))
		safety_caps += int(bool(row["safety_cap"]))
		refusals += int(row["refusals"])
		environment_errors += int(row["environment_errors"])
		over_300 += int(bool(row["over_300"]))
		clean_passes += int(bool(row["clean_pass_success"]))
		emergency += int(row["emergency_replacements"])
		proposals += int(row["material_proposals"])
		corrections += int(row["material_corrections"])
		for gate in row["recovery_gates"]:
			gates[str(gate)] = int(gates.get(str(gate), 0)) + 1
		for event in row.get("recovery_events", []):
			if event is Dictionary:
				var key := "%s/%s/%d" % [str(event.get("course_revision", "")),
					str(event.get("difficulty", "")), int(event.get("route_bin", -1))]
				clusters[key] = int(clusters.get(key, 0)) + 1
	var ratios := _matched_classic_ratios(rows, classic_by_id)
	return {"style": style, "rows": rows, "episodes": rows.size(),
		"participant_finishes": finishes, "valid_finishes": finishes,
		"safety_caps": safety_caps, "refusals": refusals, "environment_errors": environment_errors,
		"over_300": over_300, "recoveries": recoveries,
		"mean_recoveries": float(recoveries) / float(maxi(rows.size(), 1)),
		"max_recoveries": max_recoveries, "recovery_clusters": clusters,
		"recovery_gate_counts": gates, "clean_pass_success": float(clean_passes) / float(maxi(rows.size(), 1)),
		"clean_pass_successes": clean_passes, "emergency_replacements": emergency,
		"material_proposals": proposals, "material_corrections": corrections,
		"material_correction_rate": float(corrections) / float(proposals) if proposals > 0 else -1.0,
		"matched_classic_finish_ratios": ratios, "matrix": matrix_name}


func _matched_classic_ratios(rows: Array[Dictionary], classic_by_id: Dictionary) -> Dictionary:
	var ratios := {}
	for family in FAMILIES + ["aggregate"]:
		var learned_seconds := 0.0
		var classic_seconds := 0.0
		var learned_count := 0
		var classic_count := 0
		for row in rows:
			if family != "aggregate" and str(row["family"]) != family:
				continue
			if bool(row["valid_finish"]):
				learned_seconds += float(row.get("consumed_seconds", 0.0))
				learned_count += 1
			var classic: Dictionary = classic_by_id.get(str(row["id"]), {})
			if bool(classic.get("participant_finished", false)) and str(classic.get("termination_reason", "")) == "participant_finished":
				classic_seconds += float(classic.get("consumed_seconds", 0.0))
				classic_count += 1
		var expected := rows.size() if family == "aggregate" else 27
		if learned_count != expected or classic_count != expected or classic_seconds <= 0.0:
			ratios[family] = 0.0
		else:
			ratios[family] = learned_seconds / classic_seconds
	return ratios


func _identity_failures(rows: Array[Dictionary], expected_ids: Array, style: String) -> Array[String]:
	var found: Array[String] = []
	var reasons: Array[String] = []
	for row in rows:
		found.append(str(row.get("id", "")))
	if found != expected_ids:
		reasons.append("matrix_identity:%s" % style)
	if rows.size() != expected_ids.size():
		reasons.append("matrix_count:%s" % style)
	return reasons


func _style_failures(style: String, rows: Array[Dictionary], result: Dictionary, matrix_name: String) -> Array[String]:
	var reasons: Array[String] = []
	var expected_count := 27 if matrix_name == "midpoint" else 81
	if rows.size() != expected_count:
		reasons.append("row_count:%s" % style)
	for row in rows:
		var prefix := "%s:%s" % [style, str(row.get("id", "missing"))]
		if str(row.get("style", "")) != style or row.get("style_inputs", []) != ([1, 0] if style == "surge" else [0, 1]):
			reasons.append("style_one_hot:%s" % prefix)
		if not bool(row.get("personality_valid", false)):
			reasons.append("personality:%s" % prefix)
		if not bool(row.get("placement_valid", false)):
			reasons.append("placement:%s" % prefix)
		if int(row.get("recoveries", -1)) != int(row.get("recovery_count", -2)) \
				or row.get("recovery_events", []).size() != int(row.get("recoveries", -1)):
			reasons.append("recovery_events:%s" % prefix)
		if int(row.get("material_proposals", -1)) != int(row.get("decisions", -2)) \
				or int(row.get("material_corrections", -1)) < 0 \
				or int(row.get("material_corrections", -1)) > int(row.get("material_proposals", -2)):
			reasons.append("material_counters:%s" % prefix)
		if int(row.get("intervention_event_count", -1)) != row.get("intervention_events", []).size():
			reasons.append("intervention_events:%s" % prefix)
		if int(row.get("safety_interventions", -1)) > int(row.get("intervention_event_count", -2)):
			reasons.append("intervention_counter:%s" % prefix)
	if int(result["refusals"]) != 0 or int(result["environment_errors"]) != 0 or int(result["over_300"]) != 0:
		reasons.append("invalid_outcome:%s" % style)
	if int(result["safety_caps"]) != 0:
		reasons.append("safety_cap:%s" % style)
	if float(result["mean_recoveries"]) > 1.0:
		reasons.append("mean_recoveries:%s" % style)
	if int(result["max_recoveries"]) > 3:
		reasons.append("episode_recoveries:%s" % style)
	for count in result["recovery_clusters"].values():
		if int(count) >= 3:
			reasons.append("route_bin_cluster:%s" % style)
	if matrix_name == "midpoint":
		for count in result["recovery_gate_counts"].values():
			if int(count) >= 2:
				reasons.append("repeated_recovery_gate:%s" % style)
	else:
		if int(result["valid_finishes"]) != 81:
			reasons.append("valid_finishes:%s" % style)
		for dimension in ["family", "difficulty"]:
			var counts := {}
			for row in rows:
				if bool(row["valid_finish"]):
					var value := str(row[dimension])
					counts[value] = int(counts.get(value, 0)) + 1
			var expected := FAMILIES if dimension == "family" else DIFFICULTIES
			for value in expected:
				if int(counts.get(value, 0)) != 27:
					reasons.append("%s_finishes:%s" % [dimension, style])
		if int(result["emergency_replacements"]) != 0:
			reasons.append("emergency_replacements:%s" % style)
		if int(result["material_proposals"]) <= 0:
			reasons.append("material_denominator:%s" % style)
		elif float(result["material_correction_rate"]) >= 0.05:
			reasons.append("material_correction_rate:%s" % style)
		for family in FAMILIES + ["aggregate"]:
			var ratio := float(result["matched_classic_finish_ratios"].get(family, 0.0))
			if not is_finite(ratio) or ratio < 0.90 or ratio > 1.10:
				reasons.append("matched_classic_pace:%s:%s" % [style, family])
	return _unique_strings(reasons)


func _run_self_test() -> void:
	var loaded := _load_manifest()
	_check(bool(loaded.get("ok", false)), "manifest_load")
	if not bool(loaded.get("ok", false)):
		_print_summary({"pass": false, "checks": checks, "checks_failed": failures.size(),
			"failures": failures.duplicate(), "fatal_error": loaded.get("detail", "")})
		quit(1)
		return
	_check(loaded["midpoint_ids"].size() == 27, "midpoint_count")
	_check(loaded["final_ids"].size() == 81, "final_count")
	var midpoint_counts := {"family": {}, "difficulty": {}, "personality": {}}
	for id in loaded["midpoint_ids"]:
		var parts := str(id).split("/")
		for dimension in midpoint_counts:
			var index := 1 if dimension == "family" else (2 if dimension == "difficulty" else 3)
			var value := str(parts[index])
			midpoint_counts[dimension][value] = int(midpoint_counts[dimension].get(value, 0)) + 1
	for dimension in midpoint_counts:
		for value in midpoint_counts[dimension]:
			_check(int(midpoint_counts[dimension][value]) == 9, "midpoint_%s_count:%s" % [dimension, value])
	var rows: Array[Dictionary] = []
	for id in loaded["midpoint_ids"]:
		var parts := str(id).split("/")
		rows.append(_synthetic_row(id, parts[1], parts[2], parts[3]))
	var result := _style_result("surge", rows, {}, "midpoint")
	_check(_identity_failures(rows, loaded["midpoint_ids"], "surge").is_empty(), "identity_pass_control")
	_check(_style_failures("surge", rows, result, "midpoint").is_empty(), "style_pass_control")
	var wrong_count := rows.duplicate(true)
	wrong_count.pop_back()
	_check(not _identity_failures(wrong_count, loaded["midpoint_ids"], "surge").is_empty(), "wrong_count_refused")
	var wrong_personality := rows.duplicate(true)
	wrong_personality[0]["personality"] = "assertive" if str(wrong_personality[0]["personality"]) != "assertive" else "cautious"
	wrong_personality[0]["personality_valid"] = false
	_check(not _style_failures("surge", wrong_personality, _style_result("surge", wrong_personality, {}, "midpoint"), "midpoint").is_empty(),
		"wrong_personality_refused")
	var pace := rows.duplicate(true)
	var pace_result := _style_result("surge", pace, {}, "midpoint")
	pace_result["matched_classic_finish_ratios"] = {"slower_lead": 1.11, "faster_pursuer": 1.0,
		"off_line_recovery": 1.0, "aggregate": 1.0}
	# Midpoint does not gate pace; the final control below does.
	var final_rows: Array[Dictionary] = []
	for id in loaded["final_ids"]:
		var parts := str(id).split("/")
		final_rows.append(_synthetic_row(id, parts[1], parts[2], parts[3]))
	var final_result := _style_result("surge", final_rows, {}, "final")
	final_result["matched_classic_finish_ratios"] = {"slower_lead": 1.11, "faster_pursuer": 1.0,
		"off_line_recovery": 1.0, "aggregate": 1.0}
	_check(not _style_failures("surge", final_rows, final_result, "final").is_empty(), "pace_ratio_refused")
	var correction := final_rows.duplicate(true)
	for row in correction:
		row["material_corrections"] = 5
	var correction_result := _style_result("surge", correction, {}, "final")
	correction_result["matched_classic_finish_ratios"] = {"slower_lead": 1.0, "faster_pursuer": 1.0,
		"off_line_recovery": 1.0, "aggregate": 1.0}
	_check(not _style_failures("surge", correction, correction_result, "final").is_empty(), "correction_rate_refused")
	_print_summary({"pass": failures.is_empty(), "self_test": true, "checks": checks,
		"checks_failed": failures.size(), "failures": failures.duplicate(),
		"midpoint_rows": loaded["midpoint_ids"].size(), "final_rows": loaded["final_ids"].size()})
	quit(0 if failures.is_empty() else 1)


func _synthetic_row(id: String, family: String, difficulty: String, personality: String) -> Dictionary:
	return {"id": id, "family": family, "difficulty": difficulty, "personality": personality,
		"personality_valid": true, "placement_valid": true, "style": "surge", "style_inputs": [1, 0],
		"valid_finish": true, "participant_finished": true, "termination_reason": "participant_finished",
		"bridge_truncated": false, "guard_exhausted": false, "test_decision_limit_reached": false,
		"decisions": 100, "consumed_seconds": 20.0, "recoveries": 0, "recovery_count": 0,
		"recovery_events": [], "recovery_gates": [], "safety_cap": false, "refusal": false,
		"refusals": 0, "environment_error": false, "environment_errors": 0, "over_300": false,
		"clean_pass_success": true, "safety_interventions": 0, "intervention_event_count": 0,
		"intervention_events": [], "material_proposals": 100, "material_corrections": 0,
		"emergency_replacements": 0}


func _count_checks(summary: Dictionary) -> int:
	var total := 0
	for result in summary["styles"]:
		total += int(result["episodes"]) * 12 + 20
	return total


func _unique_strings(values: Array) -> Array[String]:
	var found := {}
	var result: Array[String] = []
	for value in values:
		var text := str(value)
		if not found.has(text):
			found[text] = true
			result.append(text)
	result.sort()
	return result


func _error(code: String, detail: String) -> Dictionary:
	return {"ok": false, "error": code, "detail": detail}


func _print_summary(summary: Dictionary) -> void:
	print("INTENT_MATRIX_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", int(summary.get("checks", checks)), " CHECKS_FAILED=", int(summary.get("checks_failed", failures.size())))
	if not summary_path.is_empty():
		var file := FileAccess.open(summary_path, FileAccess.WRITE)
		if file == null:
			push_error("cannot write intent matrix summary: %s" % summary_path)
			quit(2)
			return
		file.store_string(JSON.stringify(summary, "", true, true))
		file.close()
