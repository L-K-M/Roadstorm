extends SceneTree
## Real intent-v2 validation matrix runner for the committed M4B v2 manifest.
##
## This performs no optimization. It reuses LearningEvalLab.run_episode for every
## full Classic, Surge and Switch episode, then applies the exact midpoint/final
## identity, personality, recovery, intervention and matched-Classic pace gates.
##
## Classic rows exist only for the final matrix's matched-pace gate. A midpoint
## matrix runs none. A final matrix either runs Classic once and writes it with
## --classic-out, or reuses such a file with --classic-reference plus its
## SHA-256 after the manifest, engine and code identity are verified.

const EvalLab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const Contract := preload("res://tools/demonstration_lab/corpus_contract.gd")
const PolicyScript := preload("res://src/learning/roadstormer_policy.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")

const MANIFEST_PATH := "res://tools/learning_pilot/m4b_validation_v2.json"
const SOURCE_PATH := "res://tools/demonstration_lab/classic_demonstrations.jsonl.validation.jsonl"
const METADATA_PATH := "res://tools/demonstration_lab/classic_demonstrations.jsonl.meta.json"
const SUMMARY_SCHEMA := "roadstorm.learning_intent_matrix.v1"
const CLASSIC_SCHEMA := "roadstorm.learning_intent_matrix.classic.v1"
const PROBE_SCHEMA := "roadstorm.learning_intent_matrix.personality_probe.v1"
const FAMILIES := ["slower_lead", "faster_pursuer", "off_line_recovery"]
const DIFFICULTIES := ["rookie", "racer", "expert"]
const PERSONALITIES := ["cautious", "balanced", "assertive"]
const CLEAN_PASS_TOLERANCE := 1.0e-6
# Every file whose bytes can change a Classic validation row. A reused Classic
# result is accepted only when all of these hashes are identical.
const CLASSIC_IDENTITY_PATHS := [
	"res://tools/learning_eval_lab/learning_eval_lab.gd",
	"res://tools/learning_eval_lab/validate_intent_matrix.gd",
	"res://tools/learning_bridge_lab/learning_bridge_fixture.gd",
	"res://tools/demonstration_lab/corpus_contract.gd",
	"res://src/learning/race_training_bridge.gd",
	"res://src/race/race_simulation.gd",
	"res://src/race/classic_planner.gd",
	"res://src/race/classic_calibration.gd",
	"res://src/race/race_state.gd",
	"res://src/race/race_rules.gd",
	"res://src/calibration/calibration_driver.gd",
	"res://src/simulation/arcade_motor.gd",
	"res://src/simulation/car_state.gd",
	"res://src/simulation/driver_command.gd",
	"res://src/course/course_progress.gd",
	"res://src/course/road_source.gd",
	"res://src/course/road_arc_sampler.gd",
	"res://src/course/road_transport_frame.gd",
	"res://content/courses/riviera_run.json",
	"res://content/cars/starter/sparrow.json",
	"res://content/cars/starter/comet.json",
	"res://content/cars/starter/slidewinder.json",
]

var actor_path := ""
var matrix := ""
var summary_path := ""
var source_commit := ""
var source_archive_sha256 := ""
var source_overlay_dirty: Array[String] = []
var classic_out_path := ""
var classic_reference_path := ""
var classic_reference_sha256 := ""
var self_test := false
var personality_probe := false
var checks := 0
var failures: Array[String] = []


func _init() -> void:
	for argument_value in OS.get_cmdline_user_args():
		var argument := str(argument_value)
		if argument.begins_with("--intent-actor="):
			actor_path = argument.trim_prefix("--intent-actor=")
		elif argument.begins_with("--matrix="):
			matrix = argument.trim_prefix("--matrix=")
		elif argument.begins_with("--summary-out="):
			summary_path = argument.trim_prefix("--summary-out=")
		elif argument.begins_with("--source-commit="):
			source_commit = argument.trim_prefix("--source-commit=")
		elif argument.begins_with("--source-archive-sha256="):
			source_archive_sha256 = argument.trim_prefix("--source-archive-sha256=")
		elif argument.begins_with("--source-overlay-dirty="):
			for path in argument.trim_prefix("--source-overlay-dirty=").split(",", false):
				source_overlay_dirty.append(str(path))
		elif argument.begins_with("--classic-out="):
			classic_out_path = argument.trim_prefix("--classic-out=")
		elif argument.begins_with("--classic-reference="):
			classic_reference_path = argument.trim_prefix("--classic-reference=")
		elif argument.begins_with("--classic-reference-sha256="):
			classic_reference_sha256 = argument.trim_prefix("--classic-reference-sha256=")
		elif argument == "--self-test":
			self_test = true
		elif argument == "--personality-probe":
			personality_probe = true
		else:
			_fail("unknown_argument:%s" % argument)
			return
	if self_test:
		_run_self_test()
		return
	if personality_probe:
		if actor_path.is_empty() or not matrix.is_empty() or not classic_out_path.is_empty() \
				or not classic_reference_path.is_empty():
			_fail("usage: --personality-probe --intent-actor FILE [--summary-out FILE] [--source-commit SHA]")
			return
		_run_personality_probe()
		return
	if actor_path.is_empty() or matrix not in ["midpoint", "final"]:
		_fail("usage: --intent-actor FILE --matrix midpoint|final --source-commit SHA [--summary-out FILE] "
			+ "[--classic-out FILE | --classic-reference FILE --classic-reference-sha256 HEX]")
		return
	if not valid_commit(source_commit):
		_fail("source_commit: a real matrix requires --source-commit with a 40-character lowercase commit SHA")
		return
	var plan_error := classic_plan_error(matrix, classic_out_path, classic_reference_path, classic_reference_sha256)
	if not plan_error.is_empty():
		_fail(plan_error)
		return
	_run_matrix()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _fail(message: String) -> void:
	checks += 1
	failures.append(message)
	_emit({"pass": false, "fatal_error": message, "checks": checks,
		"checks_failed": failures.size(), "failures": failures.duplicate()})
	quit(2)


static func valid_commit(value: String) -> bool:
	return value.length() == 40 and _lower_hex(value)


static func valid_sha256(value: String) -> bool:
	return value.length() == 64 and _lower_hex(value)


static func _lower_hex(value: String) -> bool:
	for character in value:
		if not "0123456789abcdef".contains(character):
			return false
	return not value.is_empty()


## Enforces the Classic reuse contract before any episode runs. Midpoint
## matrices have no Classic rows; a final matrix needs exactly one source.
static func classic_plan_error(p_matrix: String, p_out: String, p_reference: String, p_reference_sha256: String) -> String:
	if p_matrix == "midpoint":
		if not p_out.is_empty() or not p_reference.is_empty() or not p_reference_sha256.is_empty():
			return "classic_plan: a midpoint matrix runs no Classic rows and accepts no Classic flags"
		return ""
	if p_matrix != "final":
		return "classic_plan: unknown matrix %s" % p_matrix
	if p_out.is_empty() == p_reference.is_empty():
		return "classic_plan: a final matrix requires exactly one of --classic-out or --classic-reference"
	if not p_reference.is_empty() and not valid_sha256(p_reference_sha256):
		return "classic_plan: --classic-reference requires --classic-reference-sha256 with 64 lowercase hex digits"
	if p_reference.is_empty() and not p_reference_sha256.is_empty():
		return "classic_plan: --classic-reference-sha256 requires --classic-reference"
	return ""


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
	var started_usec := Time.get_ticks_usec()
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
	var rows_executed := 0
	var classic_rows_executed := 0
	var classic_rows: Array[Dictionary] = []
	var classic_source := {"mode": "not_run_midpoint"}
	if matrix == "final" and not classic_reference_path.is_empty():
		var reused := load_classic_reference(classic_reference_path, classic_reference_sha256, loaded)
		if not bool(reused.get("ok", false)):
			_fail("%s: %s" % [str(reused.get("error", "classic_reference")), str(reused.get("detail", ""))])
			return
		classic_rows = reused["rows"]
		classic_source = {"mode": "reused_reference", "path": classic_reference_path,
			"sha256": classic_reference_sha256, "source_commit": reused["source_commit"]}
	elif matrix == "final":
		var classic_started_usec := Time.get_ticks_usec()
		for id in expected_ids:
			var scenario: EvalLab.Scenario = scenarios[id]
			classic_rows.append(EvalLab.run_episode(scenario, "classic", null, 0, "surge",
				EvalLab.PersonalityMode.APPLY_SCENARIO))
			rows_executed += 1
			classic_rows_executed += 1
		var document := classic_document(classic_rows, loaded,
			float(Time.get_ticks_usec() - classic_started_usec) / 1000000.0)
		var write_error := write_text_checked(classic_out_path, JSON.stringify(document, "", true, true))
		if not write_error.is_empty():
			_fail("classic_out_write: %s" % write_error)
			return
		classic_source = {"mode": "executed", "path": classic_out_path,
			"sha256": FileAccess.get_sha256(classic_out_path), "source_commit": source_commit}
	var classic_by_id := {}
	for row in classic_rows:
		classic_by_id[str(row.get("scenario", ""))] = row
	var styles: Array[Dictionary] = []
	for style in ["surge", "switch"]:
		var rows: Array[Dictionary] = []
		for id in expected_ids:
			var scenario: EvalLab.Scenario = scenarios[id]
			var episode := EvalLab.run_episode(scenario, "loaded_intent_actor", policy, 0, style,
				EvalLab.PersonalityMode.APPLY_SCENARIO)
			rows_executed += 1
			rows.append(_matrix_row(episode, scenario, style))
		var result := _style_result(style, rows, classic_by_id, matrix)
		result["identity_failures"] = _identity_failures(rows, expected_ids, style)
		result["failures"] = _style_failures(style, rows, result, matrix)
		result["pass"] = result["identity_failures"].is_empty() and result["failures"].is_empty()
		styles.append(result)
	var summary := {"schema": SUMMARY_SCHEMA, "pass": true, "matrix": matrix,
		"decision_steps": 4096 if matrix == "midpoint" else 8192,
		"actor_path": actor_path, "actor_sha256": Contract.file_sha256(actor_path),
		"source_commit": source_commit, "source_archive_sha256": source_archive_sha256,
		"source_overlay_dirty": source_overlay_dirty, "source_tree_clean": source_overlay_dirty.is_empty(),
		"engine_version": str(Engine.get_version_info().get("string", "")),
		"manifest_sha256": loaded["manifest_sha256"], "manifest_file_sha256": loaded["manifest_file_sha256"],
		"source_sha256": loaded["source_sha256"], "metadata_sha256": loaded["metadata_sha256"],
		"validator_sha256": Contract.file_sha256("res://tools/learning_eval_lab/validate_intent_matrix.gd"),
		"runner_sha256": Contract.file_sha256("res://tools/learning_eval_lab/run_intent_matrix.sh"),
		"evaluator_sha256": Contract.file_sha256("res://tools/learning_eval_lab/learning_eval_lab.gd"),
		"expected_ids": expected_ids, "classic": classic_rows, "classic_source": classic_source,
		"styles": styles, "rows_executed": rows_executed, "classic_rows_executed": classic_rows_executed,
		"learned_rows_executed": rows_executed - classic_rows_executed,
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
	summary["wall_seconds"] = float(Time.get_ticks_usec() - started_usec) / 1000000.0
	if not _emit(summary):
		quit(2)
		return
	quit(0 if bool(summary["pass"]) else 1)


## Three real validation episodes, one per personality, through the same
## run_episode, _matrix_row and per-row gate code as the real matrix. Outcome
## gates (finish, recoveries) are reported but not required of a fixture actor.
func _run_personality_probe() -> void:
	var started_usec := Time.get_ticks_usec()
	var loaded := _load_manifest()
	if not bool(loaded.get("ok", false)):
		_fail(str(loaded.get("detail", loaded.get("error", "manifest load failed"))))
		return
	var policy := PolicyScript.new()
	var actor_error := policy.load_from_file(actor_path)
	if not actor_error.is_empty() or not policy.is_loaded() or str(policy.decode_revision) != Intent.ACTION_REVISION:
		_fail("actor_load: probe actor is not a valid intent-v2 actor: %s" % actor_error)
		return
	var styles := {"cautious": "surge", "balanced": "switch", "assertive": "surge"}
	var rows: Array[Dictionary] = []
	for personality in PERSONALITIES:
		var chosen := ""
		for id in loaded["midpoint_ids"]:
			if str(id).ends_with("/" + personality):
				chosen = str(id)
				break
		_check(not chosen.is_empty(), "probe_row_available:%s" % personality)
		if chosen.is_empty():
			continue
		var scenario: EvalLab.Scenario = loaded["scenarios"][chosen]
		var style: String = styles[personality]
		var episode := EvalLab.run_episode(scenario, "loaded_intent_actor", policy, 0, style,
			EvalLab.PersonalityMode.APPLY_SCENARIO)
		var row := _matrix_row(episode, scenario, style)
		var row_failures := _row_failures(style, row)
		row["row_gate_failures"] = row_failures
		rows.append(row)
		_check(typeof(row.get("personality_realized")) == TYPE_INT, "personality_realized_int:%s" % chosen)
		_check(bool(row.get("personality_valid", false)), "personality_valid:%s" % chosen)
		_check(int(row.get("decisions", 0)) > 0, "real_decisions:%s" % chosen)
		_check(row_failures.is_empty(), "row_gates:%s:%s" % [chosen, ",".join(row_failures)])
	var summary := {"schema": PROBE_SCHEMA, "pass": failures.is_empty(), "probe": "personality",
		"actor_path": actor_path, "actor_sha256": Contract.file_sha256(actor_path),
		"source_commit": source_commit, "source_overlay_dirty": source_overlay_dirty,
		"manifest_sha256": loaded["manifest_sha256"], "rows": rows, "rows_executed": rows.size(),
		"checks": checks, "checks_failed": failures.size(), "failures": failures.duplicate(),
		"wall_seconds": float(Time.get_ticks_usec() - started_usec) / 1000000.0,
		"note": "fixture actor; outcome gates are reported, not required; not a validation matrix"}
	if not _emit(summary):
		quit(2)
		return
	quit(0 if failures.is_empty() else 1)


func classic_identity() -> Dictionary:
	var hashes := {}
	for path in CLASSIC_IDENTITY_PATHS:
		hashes[path] = Contract.file_sha256(path)
	return hashes


func classic_document(p_rows: Array[Dictionary], p_loaded: Dictionary, p_wall_seconds: float) -> Dictionary:
	return {"schema": CLASSIC_SCHEMA, "matrix": "final", "policy": "classic",
		"personality_mode": "apply_scenario", "expected_ids": p_loaded["final_ids"], "rows": p_rows,
		"rows_executed": p_rows.size(), "wall_seconds": p_wall_seconds,
		"manifest_sha256": p_loaded["manifest_sha256"], "manifest_file_sha256": p_loaded["manifest_file_sha256"],
		"source_sha256": p_loaded["source_sha256"], "metadata_sha256": p_loaded["metadata_sha256"],
		"engine_version": str(Engine.get_version_info().get("string", "")),
		"code_identity": classic_identity(), "source_commit": source_commit}


## Accepts a previously written Classic result only when its bytes, manifest,
## engine, code identity and exact 81-row order all match this run.
func load_classic_reference(p_path: String, p_sha256: String, p_loaded: Dictionary) -> Dictionary:
	if not valid_sha256(p_sha256):
		return _error("classic_reference_hash", "expected SHA-256 is not 64 lowercase hex digits")
	if not FileAccess.file_exists(p_path):
		return _error("classic_reference_missing", "Classic reference does not exist: %s" % p_path)
	if FileAccess.get_sha256(p_path) != p_sha256:
		return _error("classic_reference_hash", "Classic reference bytes do not match the supplied SHA-256")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p_path))
	if not (parsed is Dictionary):
		return _error("classic_reference_schema", "Classic reference root must be an object")
	var document: Dictionary = parsed
	if str(document.get("schema", "")) != CLASSIC_SCHEMA or str(document.get("matrix", "")) != "final" \
			or str(document.get("personality_mode", "")) != "apply_scenario":
		return _error("classic_reference_schema", "Classic reference schema, matrix or personality mode mismatch")
	for key in ["manifest_sha256", "manifest_file_sha256", "source_sha256", "metadata_sha256"]:
		if str(document.get(key, "")) != str(p_loaded[key]):
			return _error("classic_reference_manifest", "Classic reference %s does not match this run" % key)
	if str(document.get("engine_version", "")) != str(Engine.get_version_info().get("string", "")):
		return _error("classic_reference_engine", "Classic reference engine version does not match this run")
	var identity: Variant = document.get("code_identity")
	if not (identity is Dictionary) or (identity as Dictionary) != classic_identity():
		return _error("classic_reference_code", "Classic reference code identity does not match this run")
	if document.get("expected_ids", []) != p_loaded["final_ids"]:
		return _error("classic_reference_rows", "Classic reference IDs do not match the final 81-row order")
	var raw_rows: Variant = document.get("rows")
	if not (raw_rows is Array) or (raw_rows as Array).size() != p_loaded["final_ids"].size():
		return _error("classic_reference_rows", "Classic reference requires exactly 81 rows")
	var rows: Array[Dictionary] = []
	for index in (raw_rows as Array).size():
		var row: Variant = raw_rows[index]
		if not (row is Dictionary) or str(row.get("scenario", "")) != str(p_loaded["final_ids"][index]) \
				or str(row.get("policy", "")) != "classic" or not (row.get("participant_finished") is bool) \
				or not (row.get("termination_reason") is String) or not _nonnegative_number(row.get("consumed_seconds")):
			return _error("classic_reference_rows", "Classic reference row %d is malformed or out of order" % index)
		var scenario: EvalLab.Scenario = p_loaded["scenarios"][p_loaded["final_ids"][index]]
		var realized: Variant = row.get("personality_realized")
		if not _nonnegative_number(realized) or float(realized) != float(EvalLab.personality_index(scenario.personality)):
			return _error("classic_reference_rows", "Classic reference row %d did not apply its personality" % index)
		rows.append(row)
	return {"ok": true, "rows": rows, "source_commit": str(document.get("source_commit", ""))}


static func _nonnegative_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= 0.0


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
	# The simulation stores ClassicPlanner.Personality as an int. Compare the
	# typed enum value with the manifest name's index, never their strings.
	var personality_realized: Variant = episode.get("personality_realized", null)
	var personality_expected := EvalLab.personality_index(scenario.personality)
	var personality_valid := typeof(personality_realized) == TYPE_INT and personality_expected >= 0 \
		and int(personality_realized) == personality_expected
	# The realized one-hot is read from the bridge observations, not the request.
	var realized_inputs: Array = []
	for value in episode.get("style_inputs_realized", []):
		realized_inputs.append(int(value) if (value is int or value is float) and float(value) in [0.0, 1.0] else -1)
	if not bool(episode.get("style_inputs_consistent", false)):
		realized_inputs = []
	var zero_recovery_finish := valid_finish and int(episode.get("recovery_count", -1)) == 0 and refusals == 0 \
		and environment_errors == 0 and int(episode.get("decisions", 0)) <= 300 \
		and reason != "safety_cap"
	var clean_successes := int(episode.get("clean_pass_successes", -1))
	var clean_opportunities := int(episode.get("clean_pass_opportunities", -1))
	var clean_reward := float(episode.get("clean_pass_reward_total", NAN))
	var clean_keys: Variant = episode.get("clean_pass_event_keys", null)
	var clean_counters_valid := str(episode.get("clean_pass_detector", "")) == EvalLab.CLEAN_PASS_DETECTOR \
		and clean_successes >= 0 and clean_opportunities >= clean_successes \
		and clean_keys is Array and (clean_keys as Array).size() == clean_successes \
		and is_finite(clean_reward) and absf(clean_reward - EvalLab.CLEAN_PASS_REWARD * clean_successes) <= CLEAN_PASS_TOLERANCE
	var additions := {"id": scenario.id, "scenario": scenario.id, "style": style, "style_inputs": realized_inputs,
		"style_inputs_expected": expected_inputs,
		"personality_realized": personality_realized, "personality_expected": personality_expected,
		"personality_valid": personality_valid,
		"placement": {"method": "committed_validation_seed_parity", "initial_station_m": station,
			"initial_lateral_m": lateral, "valid": placement_valid},
		"placement_valid": placement_valid, "valid_finish": valid_finish,
		"safety_cap": reason == "safety_cap", "refusal": refusals != 0, "refusals": refusals,
		"environment_error": environment_errors != 0, "environment_errors": environment_errors,
		"over_300": int(episode.get("decisions", 0)) > 300,
		"recoveries": int(episode.get("recovery_count", -1)), "recovery_gates": gates,
		"zero_recovery_finish": zero_recovery_finish,
		"clean_pass_successes": clean_successes, "clean_pass_opportunities": clean_opportunities,
		"clean_pass_success": clean_successes > 0, "clean_pass_counters_valid": clean_counters_valid,
		"material_proposals": int(episode.get("material_proposals", -1)),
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
	var zero_recovery_finishes := 0
	var clean_successes := 0
	var clean_opportunities := 0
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
		zero_recovery_finishes += int(bool(row["zero_recovery_finish"]))
		clean_successes += maxi(int(row["clean_pass_successes"]), 0)
		clean_opportunities += maxi(int(row["clean_pass_opportunities"]), 0)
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
	var ratios := _matched_classic_ratios(rows, classic_by_id) if matrix_name == "final" else {}
	var clean_rate := float(clean_successes) / float(clean_opportunities) if clean_opportunities > 0 else 0.0
	return {"style": style, "rows": rows, "episodes": rows.size(),
		"participant_finishes": finishes, "valid_finishes": finishes,
		"safety_caps": safety_caps, "refusals": refusals, "environment_errors": environment_errors,
		"over_300": over_300, "recoveries": recoveries,
		"mean_recoveries": float(recoveries) / float(maxi(rows.size(), 1)),
		"max_recoveries": max_recoveries, "recovery_clusters": clusters,
		"recovery_gate_counts": gates,
		"clean_pass_detector": EvalLab.CLEAN_PASS_DETECTOR,
		"clean_pass_successes": clean_successes, "clean_pass_opportunities": clean_opportunities,
		"clean_pass_rate": clean_rate, "clean_pass_success": clean_rate,
		"zero_recovery_finishes": zero_recovery_finishes,
		"zero_recovery_finish_rate": float(zero_recovery_finishes) / float(maxi(rows.size(), 1)),
		"emergency_replacements": emergency,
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


## Identity and counter-integrity gates for one row. These never depend on
## policy quality; outcome gates are aggregated in _style_failures.
func _row_failures(style: String, row: Dictionary) -> Array[String]:
	var reasons: Array[String] = []
	var prefix := "%s:%s" % [style, str(row.get("id", "missing"))]
	var expected_inputs := [1, 0] if style == "surge" else [0, 1]
	if str(row.get("style", "")) != style or row.get("style_inputs", []) != expected_inputs:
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
	if not bool(row.get("clean_pass_counters_valid", false)):
		reasons.append("clean_pass_counters:%s" % prefix)
	return reasons


func _style_failures(style: String, rows: Array[Dictionary], result: Dictionary, matrix_name: String) -> Array[String]:
	var reasons: Array[String] = []
	var expected_count := 27 if matrix_name == "midpoint" else 81
	if rows.size() != expected_count:
		reasons.append("row_count:%s" % style)
	for row in rows:
		reasons.append_array(_row_failures(style, row))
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
		_emit({"pass": false, "checks": checks, "checks_failed": failures.size(),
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
	var scenarios: Dictionary = loaded["scenarios"]
	# Every control row goes through the real _matrix_row with the int
	# ClassicPlanner.Personality value that run_episode reports.
	var rows := _episode_rows(loaded["midpoint_ids"], scenarios, "surge")
	var result := _style_result("surge", rows, {}, "midpoint")
	_check(_identity_failures(rows, loaded["midpoint_ids"], "surge").is_empty(), "identity_pass_control")
	_check(_style_failures("surge", rows, result, "midpoint").is_empty(), "style_pass_control")
	for personality in PERSONALITIES:
		var id := _first_id_with_personality(loaded["midpoint_ids"], personality)
		var row := _matrix_row(_synthetic_episode(id, scenarios[id], "surge"), scenarios[id], "surge")
		_check(typeof(row["personality_realized"]) == TYPE_INT and bool(row["personality_valid"]),
			"int_personality_row_valid:%s" % personality)
		_check(_row_failures("surge", row).is_empty(), "int_personality_row_gates_pass:%s" % personality)
	var wrong_count := rows.duplicate(true)
	wrong_count.pop_back()
	_check(not _identity_failures(wrong_count, loaded["midpoint_ids"], "surge").is_empty(), "wrong_count_refused")
	var first_id: String = loaded["midpoint_ids"][0]
	var first_scenario: EvalLab.Scenario = scenarios[first_id]
	# Guard the actual receipt contract: Godot JSON turns integer tokens into
	# floats but preserves booleans. Python validates this transported shape.
	var transported_row: Dictionary = JSON.parse_string(JSON.stringify(
		_matrix_row(_synthetic_episode(first_id, first_scenario, "surge"), first_scenario, "surge")))
	for key in ["personality_realized", "personality_expected", "recoveries", "refusals", "decisions",
			"material_proposals", "material_corrections", "emergency_replacements",
			"clean_pass_successes", "clean_pass_opportunities"]:
		_check(typeof(transported_row[key]) == TYPE_FLOAT, "json_counter_float:%s" % key)
	for key in ["valid_finish", "personality_valid", "clean_pass_counters_valid", "refusal", "over_300"]:
		_check(typeof(transported_row[key]) == TYPE_BOOL, "json_bool_preserved:%s" % key)
	_check(transported_row["scenario"] == first_id and transported_row["style"] == "surge"
		and transported_row["style_inputs"] == [1.0, 0.0], "json_row_binding_preserved")
	var expected_index := EvalLab.personality_index(first_scenario.personality)
	var personality_controls := {"wrong_int": (expected_index + 1) % 3, "name_string": first_scenario.personality,
		"decimal_string": str(expected_index), "float_value": float(expected_index), "absent": null}
	for control in personality_controls:
		var episode := _synthetic_episode(first_id, first_scenario, "surge")
		episode["personality_realized"] = personality_controls[control]
		var changed := rows.duplicate(true)
		changed[0] = _matrix_row(episode, first_scenario, "surge")
		var reasons := _style_failures("surge", changed, _style_result("surge", changed, {}, "midpoint"), "midpoint")
		_check(reasons.has("personality:surge:%s" % first_id), "personality_%s_refused" % control)
	var wrong_style := _synthetic_episode(first_id, first_scenario, "surge")
	wrong_style["style_inputs_realized"] = [0.0, 1.0]
	_check(_row_failures("surge", _matrix_row(wrong_style, first_scenario, "surge")).has("style_one_hot:surge:%s" % first_id),
		"realized_one_hot_mismatch_refused")
	var inconsistent_style := _synthetic_episode(first_id, first_scenario, "surge")
	inconsistent_style["style_inputs_consistent"] = false
	_check(_row_failures("surge", _matrix_row(inconsistent_style, first_scenario, "surge")).has("style_one_hot:surge:%s" % first_id),
		"inconsistent_one_hot_refused")
	_run_clean_pass_controls(first_id, first_scenario, rows)
	var final_rows := _episode_rows(loaded["final_ids"], scenarios, "surge")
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
	_run_classic_plan_controls()
	_run_classic_reference_controls(loaded)
	if not _emit({"pass": failures.is_empty(), "self_test": true, "checks": checks,
			"checks_failed": failures.size(), "failures": failures.duplicate(),
			"midpoint_rows": loaded["midpoint_ids"].size(), "final_rows": loaded["final_ids"].size(),
			"real_episodes_executed": 0}):
		quit(2)
		return
	quit(0 if failures.is_empty() else 1)


func _run_clean_pass_controls(first_id: String, first_scenario: EvalLab.Scenario, rows: Array[Dictionary]) -> void:
	# Aggregate rate is successes over opportunities, never zero-recovery finishes.
	var no_pass := rows.duplicate(true)
	for index in no_pass.size():
		var row: Dictionary = no_pass[index]
		row["clean_pass_successes"] = 0
		row["clean_pass_opportunities"] = 0
	var no_pass_result := _style_result("surge", no_pass, {}, "midpoint")
	_check(float(no_pass_result["clean_pass_rate"]) == 0.0 and int(no_pass_result["zero_recovery_finishes"]) == 27,
		"zero_recovery_finishes_are_not_clean_passes")
	var result := _style_result("surge", rows, {}, "midpoint")
	_check(int(result["clean_pass_successes"]) == 27 and int(result["clean_pass_opportunities"]) == 54
		and is_equal_approx(float(result["clean_pass_rate"]), 0.5)
		and float(result["clean_pass_success"]) == float(result["clean_pass_rate"]), "clean_pass_rate_from_actual_passes")
	var controls := {
		"reward_mismatch": func(episode: Dictionary) -> void: episode["clean_pass_reward_total"] = 1.0,
		"key_count_mismatch": func(episode: Dictionary) -> void: episode["clean_pass_event_keys"] = [],
		"success_over_opportunity": func(episode: Dictionary) -> void: episode["clean_pass_opportunities"] = 0,
		"negative_success": func(episode: Dictionary) -> void: episode["clean_pass_successes"] = -1,
		"wrong_detector": func(episode: Dictionary) -> void: episode["clean_pass_detector"] = "zero_recovery_finish",
	}
	for control in controls:
		var episode := _synthetic_episode(first_id, first_scenario, "surge")
		controls[control].call(episode)
		var reasons := _row_failures("surge", _matrix_row(episode, first_scenario, "surge"))
		_check(reasons.has("clean_pass_counters:surge:%s" % first_id), "clean_pass_%s_refused" % control)


func _run_classic_plan_controls() -> void:
	var digest := "0".repeat(64)
	_check(classic_plan_error("midpoint", "", "", "").is_empty(), "midpoint_without_classic_accepted")
	_check(not classic_plan_error("midpoint", "classic.json", "", "").is_empty(), "midpoint_classic_out_refused")
	_check(not classic_plan_error("midpoint", "", "classic.json", digest).is_empty(), "midpoint_classic_reference_refused")
	_check(not classic_plan_error("final", "", "", "").is_empty(), "final_without_classic_refused")
	_check(not classic_plan_error("final", "a.json", "b.json", digest).is_empty(), "final_with_both_refused")
	_check(not classic_plan_error("final", "", "b.json", "").is_empty(), "final_reference_without_hash_refused")
	_check(not classic_plan_error("final", "", "b.json", "ABC").is_empty(), "final_reference_bad_hash_refused")
	_check(not classic_plan_error("final", "a.json", "", digest).is_empty(), "final_orphan_hash_refused")
	_check(classic_plan_error("final", "a.json", "", "").is_empty(), "final_classic_out_accepted")
	_check(classic_plan_error("final", "", "b.json", digest).is_empty(), "final_classic_reference_accepted")
	_check(not valid_commit("") and not valid_commit("abc") and not valid_commit("G".repeat(40)), "invalid_source_commit_refused")
	_check(valid_commit("0123456789abcdef0123456789abcdef01234567"), "valid_source_commit_accepted")


## Exercises the real reference loader against files written by the real
## classic_document writer. No Classic episode runs in the self-test.
func _run_classic_reference_controls(loaded: Dictionary) -> void:
	var rows: Array[Dictionary] = []
	for id in loaded["final_ids"]:
		var scenario: EvalLab.Scenario = loaded["scenarios"][id]
		rows.append({"scenario": id, "policy": "classic", "participant_finished": true,
			"termination_reason": "participant_finished", "consumed_seconds": 20.0,
			"personality_realized": EvalLab.personality_index(scenario.personality)})
	var valid := classic_document(rows, loaded, 0.0)
	var valid_path := "user://intent_matrix_classic_reference.json"
	var write_error := write_text_checked(valid_path, JSON.stringify(valid, "", true, true))
	_check(write_error.is_empty(), "classic_reference_written:%s" % write_error)
	var valid_sha := FileAccess.get_sha256(valid_path)
	var accepted := load_classic_reference(valid_path, valid_sha, loaded)
	_check(bool(accepted.get("ok", false)) and accepted.get("rows", []).size() == 81,
		"classic_reference_accepted:%s" % str(accepted.get("detail", "")))
	_check(str(load_classic_reference(valid_path, "f".repeat(64), loaded).get("error", "")) == "classic_reference_hash",
		"classic_reference_hash_mismatch_refused")
	var mutations := {
		"classic_reference_manifest": func(document: Dictionary) -> void: document["manifest_sha256"] = "0".repeat(64),
		"classic_reference_code": func(document: Dictionary) -> void: document["code_identity"]["res://src/race/race_simulation.gd"] = "0".repeat(64),
		"classic_reference_engine": func(document: Dictionary) -> void: document["engine_version"] = "4.7.1.stable",
		"classic_reference_schema": func(document: Dictionary) -> void: document["schema"] = "roadstorm.other.v1",
		"classic_reference_rows": func(document: Dictionary) -> void: document["rows"].pop_back(),
	}
	for code in mutations:
		var changed: Dictionary = valid.duplicate(true)
		mutations[code].call(changed)
		var path := "user://intent_matrix_classic_%s.json" % code
		_check(write_text_checked(path, JSON.stringify(changed, "", true, true)).is_empty(), "%s_written" % code)
		var refused := load_classic_reference(path, FileAccess.get_sha256(path), loaded)
		_check(str(refused.get("error", "")) == code, "%s_refused:%s" % [code, str(refused.get("error", ""))])
	var unapplied: Dictionary = valid.duplicate(true)
	unapplied["rows"][0]["personality_realized"] = (int(unapplied["rows"][0]["personality_realized"]) + 1) % 3
	var unapplied_path := "user://intent_matrix_classic_unapplied.json"
	_check(write_text_checked(unapplied_path, JSON.stringify(unapplied, "", true, true)).is_empty(), "unapplied_written")
	_check(str(load_classic_reference(unapplied_path, FileAccess.get_sha256(unapplied_path), loaded).get("error", "")) \
		== "classic_reference_rows", "classic_reference_unapplied_personality_refused")
	_check(not write_text_checked("user://intent_matrix_classic_reference.json/child.json", "{}").is_empty(),
		"unwritable_classic_out_reported")


func _episode_rows(ids: Array, scenarios: Dictionary, style: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id in ids:
		rows.append(_matrix_row(_synthetic_episode(str(id), scenarios[id], style), scenarios[id], style))
	return rows


func _first_id_with_personality(ids: Array, personality: String) -> String:
	for id in ids:
		if str(id).ends_with("/" + personality):
			return str(id)
	return ""


## A finished run_episode-shaped result with the field types run_episode emits:
## an int personality, realized one-hot floats from the observation and one
## realized clean pass out of two opportunities.
func _synthetic_episode(id: String, scenario: EvalLab.Scenario, style: String) -> Dictionary:
	return {"ok": true, "scenario": id, "policy": "loaded_intent_actor", "seed": scenario.seed,
		"family": scenario.family, "difficulty": scenario.difficulty, "personality": scenario.personality,
		"style": style, "personality_realized": EvalLab.personality_index(scenario.personality),
		"style_inputs_realized": [1.0, 0.0] if style == "surge" else [0.0, 1.0], "style_inputs_consistent": true,
		"participant_finished": true, "termination_reason": "participant_finished",
		"bridge_truncated": false, "guard_exhausted": false, "test_decision_limit_reached": false,
		"decisions": 100, "consumed_seconds": 20.0, "recovery_count": 0, "recovery_events": [],
		"refusals": 0, "safety_interventions": 0, "initial_station_m": 180.0, "initial_lateral_m": 1.2,
		"material_proposals": 100, "material_corrections": 0, "emergency_replacements": 0,
		"intervention_event_count": 0, "intervention_events": [],
		"clean_pass_detector": EvalLab.CLEAN_PASS_DETECTOR, "clean_pass_reward_total": EvalLab.CLEAN_PASS_REWARD,
		"clean_pass_successes": 1, "clean_pass_event_keys": ["episode|ego|rival|0"],
		"clean_pass_opportunities": 2}


func _count_checks(summary: Dictionary) -> int:
	var total := 0
	for result in summary["styles"]:
		total += int(result["episodes"]) * 13 + 20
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


## Writes text and verifies the persisted bytes. Returns an empty string on
## success or an actionable error; a failed write is never reported as success.
static func write_text_checked(path: String, text: String) -> String:
	var absolute := ProjectSettings.globalize_path(path)
	var directory := absolute.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		var made := DirAccess.make_dir_recursive_absolute(directory)
		if made != OK:
			return "cannot create %s (error %d)" % [directory, made]
	var file := FileAccess.open(absolute, FileAccess.WRITE)
	if file == null:
		return "cannot open %s (error %d)" % [absolute, FileAccess.get_open_error()]
	var stored := file.store_string(text)
	var error := file.get_error()
	file.close()
	if not stored or error != OK:
		return "cannot write %s (error %d)" % [absolute, error]
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(text.to_utf8_buffer())
	if FileAccess.get_sha256(absolute) != context.finish().hex_encode():
		return "persisted bytes differ from the intended content: %s" % absolute
	return ""


## Prints the summary and writes it when requested. Returns false when the
## requested summary could not be persisted.
func _emit(summary: Dictionary) -> bool:
	print("INTENT_MATRIX_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", int(summary.get("checks", checks)), " CHECKS_FAILED=", int(summary.get("checks_failed", failures.size())))
	if summary_path.is_empty():
		return true
	var error := write_text_checked(summary_path, JSON.stringify(summary, "", true, true))
	if not error.is_empty():
		push_error("cannot write intent matrix summary: %s" % error)
		return false
	return true
