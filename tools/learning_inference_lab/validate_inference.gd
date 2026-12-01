extends SceneTree
## Headless GDScript-versus-NumPy parity check for the exported Roadstormer.

const InferenceScript := preload("res://src/learning/roadstormer_inference.gd")
const EXPECTED_CASES := 10800
const TOLERANCE := 1.0e-4
const ACTION_NAMES := ["steer", "throttle", "brake", "handbrake"]

var checks := 0
var failures: Array[String] = []
var max_abs_error := 0.0


func _initialize() -> void:
	var summary := _run()
	print("LEARNING_INFERENCE_LAB_SUMMARY ", JSON.stringify(summary))
	print(
		"CHECKS_TOTAL=", summary["checks"],
		" CHECKS_FAILED=", summary["checks_failed"],
		" CASES=", summary["cases"],
		" MAX_ABS_ERROR=", summary["max_abs_error"]
	)
	var output_path := _argument("--summary-out=")
	if not output_path.is_empty() and bool(summary["pass"]):
		_write_summary(output_path, summary)
	quit(0 if bool(summary["pass"]) else 1)


func _run() -> Dictionary:
	var actor_path := _argument("--actor=")
	var corpus_path := _argument("--corpus=")
	var reference_path := _argument("--reference=")
	var metadata_path := _argument("--metadata=")
	if actor_path.is_empty() or corpus_path.is_empty() or reference_path.is_empty() or metadata_path.is_empty():
		return _summary(0, false, "missing required path argument")

	var inference: RefCounted = InferenceScript.new()
	var load_error: String = inference.load_from_file(actor_path)
	_check(load_error.is_empty(), "actor load: %s" % load_error)
	if not load_error.is_empty():
		return _summary(0, false, load_error)

	var metadata: Variant = JSON.parse_string(FileAccess.get_file_as_string(metadata_path))
	var metadata_ok := metadata is Dictionary
	if metadata_ok:
		metadata_ok = (
			str(metadata.get("schema", "")) == "roadstorm.learning_inference_lab.reference.v1"
			and float(metadata.get("tolerance", -1.0)) == TOLERANCE
			and int(metadata.get("cases", -1)) == EXPECTED_CASES
			and int(metadata.get("features", -1)) == 64
			and int(metadata.get("actions", -1)) == 4
			and str(metadata.get("reference_implementation", ""))
				== "tools/learning_pilot/pilot.py:numpy_inference"
		)
		var order: Variant = metadata.get("action_order")
		metadata_ok = metadata_ok and order is Array and order.size() == ACTION_NAMES.size()
		if metadata_ok:
			for index in ACTION_NAMES.size():
				metadata_ok = metadata_ok and str(order[index]) == ACTION_NAMES[index]
	_check(metadata_ok, "reference metadata contract")
	if not metadata_ok:
		return _summary(0, false, "invalid reference metadata")

	_check(
		_sha256_file(actor_path) == str(metadata["actor_sha256"]),
		"actor file SHA-256"
	)
	_check(
		_sha256_file(corpus_path) == str(metadata["corpus_sha256"]),
		"corpus file SHA-256"
	)
	_check(
		_sha256_file(reference_path) == str(metadata["reference_sha256"]),
		"reference file SHA-256"
	)

	var reference := FileAccess.open(reference_path, FileAccess.READ)
	if reference == null:
		_check(false, "open reference JSONL")
		return _summary(0, false, "cannot open reference JSONL")
	var cases := 0
	var action_checks := 0
	var determinism_checks := 0
	var contract_checks := 0
	while not reference.eof_reached():
		var line := reference.get_line()
		if line.is_empty():
			continue
		var row: Variant = JSON.parse_string(line)
		if not (row is Dictionary):
			_check(false, "case %d is not a JSON object" % cases)
			break
		var observation_values: Variant = row.get("observation")
		var expected_values: Variant = row.get("expected")
		if not (observation_values is Array) or observation_values.size() != 64:
			_check(false, "case %d observation shape" % cases)
			break
		if not (expected_values is Array) or expected_values.size() != 4:
			_check(false, "case %d expected shape" % cases)
			break
		var observation := PackedFloat64Array()
		for value in observation_values:
			observation.push_back(float(value))
		var actual: PackedFloat64Array = inference.predict(observation)
		var repeated: PackedFloat64Array = inference.predict(observation)
		if actual.size() != 4 or repeated.size() != 4:
			_check(false, "case %d output shape" % cases)
			break
		for action_index in 4:
			var actual_value := actual[action_index]
			var expected_value := float(expected_values[action_index])
			contract_checks += 1
			_check(
				is_finite(actual_value) and actual_value >= -1.0 and actual_value <= 1.0,
				"case %d action %s finite/range" % [cases, ACTION_NAMES[action_index]]
			)
			var error := absf(actual_value - expected_value)
			max_abs_error = maxf(max_abs_error, error)
			action_checks += 1
			_check(
				is_finite(expected_value) and error <= TOLERANCE,
				"case %d action %s parity error %.12f" % [cases, ACTION_NAMES[action_index], error]
			)
		determinism_checks += 1
		_check(
			_packed_equal(actual, repeated),
			"case %d deterministic repeat" % cases
		)
		cases += 1
	reference.close()
	_check(cases == EXPECTED_CASES, "case count %d" % cases)
	var summary := _summary(cases, failures.is_empty(), "")
	summary["action_checks"] = action_checks
	summary["contract_checks"] = contract_checks
	summary["determinism_checks"] = determinism_checks
	return summary


func _packed_equal(left: PackedFloat64Array, right: PackedFloat64Array) -> bool:
	if left.size() != right.size():
		return false
	for index in left.size():
		if left[index] != right[index]:
			return false
	return true


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _summary(cases: int, passed: bool, error: String) -> Dictionary:
	return {
		"schema": "roadstorm.learning_inference_lab.summary.v1",
		"pass": passed and failures.is_empty() and checks_failed() == 0,
		"cases": cases,
		"checks": checks,
		"checks_failed": checks_failed(),
		"max_abs_error": max_abs_error,
		"tolerance": TOLERANCE,
		"error": error,
		"failures": failures,
	}


func checks_failed() -> int:
	return failures.size()


func _argument(prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(prefix):
			return argument.substr(prefix.length())
	return ""


func _sha256_file(path: String) -> String:
	var bytes := FileAccess.get_file_as_bytes(path)
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


func _write_summary(path: String, summary: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write inference lab summary to %s" % path)
		return
	file.store_string(JSON.stringify(summary, "  ", false, true))
	file.close()
	print("LEARNING_INFERENCE_SUMMARY_WRITTEN ", path)
