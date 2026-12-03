extends SceneTree
## Focused synthetic M4B v2 actor export, inference, decode and evaluator checks.
## The supplied actor/reference must live in the agent-owned scratch directory.

const InferenceScript := preload("res://src/learning/roadstormer_inference.gd")
const PolicyScript := preload("res://src/learning/roadstormer_policy.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")
const Lab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")

class RealActorPolicy extends PolicyScript:
	var predict_calls := 0

	func predict(observation: Variant, context: Dictionary = {}) -> DriverCommand:
		predict_calls += 1
		return _refuse("forbidden_historical_predict", "v2 evaluator must call predict_action")

var checks := 0
var failures: Array[String] = []
var max_abs_error := 0.0
var cases := 0
var categorical_compared := 0
var categorical_agree := 0
var boundary_excluded := 0
var decode_compared := 0
var decode_agree := 0


func _initialize() -> void:
	var summary := _run()
	print("M4B_V2_INFERENCE_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size(), " CASES=", cases)
	quit(0 if bool(summary["pass"]) else 1)


func _run() -> Dictionary:
	var directory := _argument("--fixtures=")
	if directory.is_empty():
		return _summary(false, "missing --fixtures=agent-owned-directory")
	var actor_path := directory.path_join("synthetic_intent_actor.json")
	var metadata: Variant = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("synthetic_reference_metadata.json")))
	_check(metadata is Dictionary, "reference metadata is an object")
	if not (metadata is Dictionary):
		return _summary(false, "invalid metadata")
	_check(str(metadata.get("schema", "")) == "roadstorm.learning_inference_lab.reference.v2", "v2 metadata schema")
	_check(int(metadata.get("cases", -1)) == 10000, "at least 10,000 observations")
	_check(int(metadata.get("parameter_count", -1)) == 3268, "3268 parameters")
	_check(bool(metadata.get("synthetic_not_trained", false)), "fixture is declared synthetic")
	_check(_sha(actor_path) == str(metadata.get("actor_sha256", "")), "actor hash")
	var reference_path := directory.path_join("synthetic_actor_reference.jsonl")
	_check(_sha(reference_path) == str(metadata.get("reference_sha256", "")), "reference hash")
	var actor: Variant = JSON.parse_string(FileAccess.get_file_as_string(actor_path))
	_check(actor is Dictionary, "actor root")
	if not (actor is Dictionary):
		return _summary(false, "invalid actor root")
	_check(str(actor["schema"]) == "roadstorm.learning_pilot.actor.intent.v2", "intent actor schema")
	_check(str(actor["decode_revision"]) == Intent.ACTION_REVISION, "decode revision")
	_check(str(actor["observation_layout_revision"]) == "ai_shared_v2", "observation layout")
	_check(str(actor["pace_parameterization"]) == "roadstorm.classic_planner.top_speed_envelope.v1", "pace parameterization")
	var layers: Array = actor["architecture"]["layers"]
	_check(layers.size() == 4 and float(layers[0]) == 64.0 and float(layers[1]) == 32.0 \
		and float(layers[2]) == 32.0 and float(layers[3]) == 4.0, "architecture")
	_check(actor["architecture"]["parameter_count"] == 3268, "parameter count")
	_check(actor["action"]["order"] == ["lateral_target", "desired_speed_fraction", "commitment", "drift_preference"], "action order")

	for control in ["checksum", "shape", "normalization", "action_order", "architecture", "decode_revision", "pace_parameterization", "float32_overflow", "malformed"]:
		var inference: RefCounted = InferenceScript.new()
		var error: String = inference.load_from_file(directory.path_join("bad_%s.json" % control))
		_check(not error.is_empty() and not inference.is_loaded, "%s control refuses: %s" % [control, error])
		_check(not error.is_empty() and error != "", "%s control has distinct error" % control)
		_check(inference.predict(PackedFloat64Array()).is_empty(), "%s control cannot predict" % control)

	var inference: RefCounted = InferenceScript.new()
	var load_error: String = inference.load_from_file(actor_path)
	_check(load_error.is_empty() and inference.is_loaded, "valid actor loads: %s" % load_error)
	if not load_error.is_empty():
		return _summary(false, load_error)
	_check(inference.checksum == str(actor["checksum"]), "loaded tensor checksum")
	var reference := FileAccess.open(reference_path, FileAccess.READ)
	while not reference.eof_reached():
		var line := reference.get_line()
		if line.is_empty():
			continue
		var row: Variant = JSON.parse_string(line)
		var observation := PackedFloat64Array()
		for value in row["observation"]:
			observation.push_back(float(value))
		var actual: PackedFloat64Array = inference.predict(observation)
		_check(actual.size() == 4, "case %d output shape" % cases)
		if actual.size() != 4:
			break
		for index in 4:
			var error := absf(actual[index] - float(row["expected"][index]))
			max_abs_error = maxf(max_abs_error, error)
			_check(is_finite(actual[index]) and error <= 1.0e-4,
				"case %d action %d parity %.12f" % [cases, index, error])
		cases += 1
	reference.close()
	_check(cases == 10000, "exactly 10,000 actor-output observations")

	var policy := RealActorPolicy.new()
	var policy_error := policy.load_from_file(actor_path)
	_check(policy_error.is_empty() and policy.is_loaded(), "policy loads real actor: %s" % policy_error)
	var decode_rows: Variant = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("synthetic_decode_reference.json")))
	_check(decode_rows is Array and decode_rows.size() == 32, "32 Python decode cases")
	for row in decode_rows:
		var observation: Dictionary = row["observation"]
		var action: Array = row["action"]
		var decoder := Intent.new()
		var decoded := decoder.decode(observation, action, row["context"])
		_check(bool(decoded.get("ok", false)), "GDScript decode accepts synthetic case")
		if not bool(decoded.get("ok", false)):
			continue
		var actual := decoder.telemetry()
		var expected: Dictionary = row["expected"]
		decode_compared += 1
		var numeric_match := is_equal_approx(float(actual["ordinary_decode"]["lateral_offset_m"]), float(expected["decoded_offset_m"])) \
			and is_equal_approx(float(actual["ordinary_decode"]["target_speed_m_s"]), float(expected["target_speed_m_s"]))
		var labels_match := str(actual["ordinary_decode"]["commitment_label"]) == str(expected["commitment_label"]) \
			and str(actual["ordinary_decode"]["drift_label"]) == str(expected["drift_label"])
		decode_agree += int(numeric_match and labels_match)
		_check(numeric_match, "Python/GDScript numeric decode parity")
		_check(labels_match, "Python/GDScript categorical decode parity")
		var boundary := false
		for raw in [float(action[2]) + 1.0 / 3.0, float(action[2]) - 1.0 / 3.0, float(action[3]) - 0.25, float(action[3]) + 0.25]:
			boundary = boundary or absf(raw) <= 1.0e-3
		if boundary:
			boundary_excluded += 1
		else:
			categorical_compared += 2
			categorical_agree += int(str(actual["ordinary_decode"]["commitment_label"]) == str(expected["commitment_label"]))
			categorical_agree += int(str(actual["ordinary_decode"]["drift_label"]) == str(expected["drift_label"]))

	var loaded := Lab.load_heldout()
	_check(bool(loaded.get("ok", false)), "held-out scenario loader")
	if not bool(loaded.get("ok", false)):
		return _summary(false, "scenario loader failed")
	var scenarios: Dictionary = loaded["scenarios"]
	var scenario: Lab.Scenario = scenarios["2202/slower_lead/racer/balanced"]
	var episode := Lab.run_episode(scenario, "synthetic_intent_actor", policy, 3, "switch")
	_check(int(episode.get("decisions", -1)) == 3, "real actor executes three decisions: %s" % episode.get("last_refusal", ""))
	_check(policy.predict_calls == 0, "v2 evaluator never calls historical predict")
	_check(int(episode.get("refusals", -1)) == 0, "real actor has no refusals")
	_check(str(episode.get("style", "")) == "switch", "requested style reaches evaluator")
	_check(str(episode.get("action_decode_revision", "")) == Intent.ACTION_REVISION, "evaluation decode revision")
	var made := Lab.make_scenario_bridge(scenario, "switch", "ai_shared_v2")
	_check(bool(made.get("ok", false)), "single-decode reference bridge")
	if bool(made.get("ok", false)):
		var bridge: RaceTrainingBridge = made["bridge"]
		bridge.action_decode_revision = Intent.ACTION_REVISION
		var reference_decisions := 0
		var reference_command: Array = []
		var reference_sample: Dictionary = {}
		for index in 3:
			var observation: Dictionary = bridge.observation()
			var action := Array(policy.predict_action(observation))
			_check(action.size() == 4, "predict_action returns four values at decision %d" % index)
			_check(policy.predict_calls == 0, "predict_action does not call predict")
			var result := bridge.step_intent(action)
			_check(bool(result.get("ok", false)), "single decode executes decision %d" % index)
			if not bool(result.get("ok", false)):
				break
			reference_decisions += 1
			reference_command = [result["executed_command"]["steer"], result["executed_command"]["throttle"],
				result["executed_command"]["brake"], result["executed_command"]["handbrake"]]
			if index == 0:
				reference_sample = {"final_command": reference_command,
					"proposed": {"kind": "learned_intent", "action": action,
						"decode": result["intent_telemetry"]["ordinary_decode"]},
					"corrected": {"command": reference_command,
						"intent": result["intent_telemetry"]["safety_corrected"],
						"safety": result["intent_telemetry"]["safety_corrected"].get("safety", {}),
						"category": result["intent_telemetry"]["category"],
						"magnitude": result["intent_telemetry"]["magnitude"]},
					"category": result["intent_telemetry"]["category"],
					"magnitude": result["intent_telemetry"]["magnitude"]}
		_check(reference_decisions == 3, "reference executes exactly three decisions")
		_check(str(episode.get("state_digest", "")) == bridge.state_digest(), "real-actor row matches single-decode state digest")
		if not episode.has("command_instrumentation"):
			return _summary(false, "real actor evaluation failed: %s / %s" % [episode.get("error", ""), episode.get("last_refusal", "")])
		var sample: Dictionary = episode["command_instrumentation"]["first_instrumentation_sample"]
		_check(sample["final_command"] == reference_sample["final_command"], "executed command matches single decode")
		_check(sample["proposed"] == reference_sample["proposed"], "proposal instrumentation matches single decode")
		_check(sample["corrected"] == reference_sample["corrected"], "corrected instrumentation matches single decode")
		_check(sample["category"] == reference_sample["category"], "category matches single decode")
		_check(is_equal_approx(float(sample["magnitude"]), float(reference_sample["magnitude"])), "magnitude matches single decode")

	var switch_episode := Lab.run_episode(scenario, "synthetic_intent_actor", policy, 1, "surge")
	_check(str(switch_episode.get("style", "")) == "surge", "second requested style is honored")
	_check(Lab.run_episode(scenario, "bad_style", policy, 1, "none").get("error") == "invalid_style", "zero one-hot style refuses")
	_check(categorical_compared > 0 and categorical_agree == categorical_compared, "categorical agreement outside boundary band")
	return _summary(failures.is_empty(), "")


func _summary(passed: bool, error: String) -> Dictionary:
	return {"schema": "roadstorm.learning_inference_lab.m4b_v2.summary.v1", "pass": passed,
		"checks": checks, "checks_failed": failures.size(), "cases": cases,
		"max_abs_error": max_abs_error, "tolerance": 1.0e-4,
		"decode_cases_compared": decode_compared, "decode_cases_agree": decode_agree,
		"categorical_values_compared": categorical_compared, "categorical_values_agree": categorical_agree,
		"boundary_cases_excluded": boundary_excluded, "boundary_band": 1.0e-3,
		"synthetic_not_trained": true, "error": error, "failures": failures}


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _argument(prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(prefix):
			return argument.substr(prefix.length())
	return ""


func _sha(path: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(FileAccess.get_file_as_bytes(path))
	return context.finish().hex_encode()
