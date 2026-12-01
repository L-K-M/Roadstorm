extends SceneTree
## Deliberate corrupted-checksum and corrupted-shape refusal probe.

const InferenceScript := preload("res://src/learning/roadstormer_inference.gd")

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	var actor_path := _argument("--actor=")
	var output_dir := _argument("--output-dir=")
	if actor_path.is_empty() or output_dir.is_empty():
		print("FAILURE_PROBE_ERROR missing required path argument")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(output_dir)
	var raw := FileAccess.get_file_as_string(actor_path)
	var document: Variant = JSON.parse_string(raw)
	if not (document is Dictionary):
		print("FAILURE_PROBE_ERROR actor root is not an object")
		quit(1)
		return

	var bad_checksum: Dictionary = document.duplicate(true)
	bad_checksum["checksum"] = "0".repeat(64)
	var checksum_path := output_dir.path_join("actor_bad_checksum.json")
	_write_document(checksum_path, bad_checksum)
	var checksum_actor: RefCounted = InferenceScript.new()
	var checksum_error: String = checksum_actor.load_from_file(checksum_path)
	_check(
		not checksum_error.is_empty() and "checksum" in checksum_error.to_lower(),
		"corrupted checksum refusal: %s" % checksum_error
	)

	var bad_shape: Dictionary = document.duplicate(true)
	var tensors: Variant = bad_shape.get("tensors")
	if not (tensors is Array) or tensors.is_empty() or not (tensors[0] is Dictionary):
		print("FAILURE_PROBE_ERROR cannot construct shape mutation")
		quit(1)
		return
	var shape: Variant = tensors[0].get("shape")
	if not (shape is Array) or shape.is_empty():
		print("FAILURE_PROBE_ERROR cannot construct shape mutation")
		quit(1)
		return
	shape[0] = int(shape[0]) - 1
	var shape_path := output_dir.path_join("actor_bad_shape.json")
	_write_document(shape_path, bad_shape)
	var shape_actor: RefCounted = InferenceScript.new()
	var shape_error: String = shape_actor.load_from_file(shape_path)
	_check(
		not shape_error.is_empty() and "shape" in shape_error.to_lower(),
		"corrupted shape refusal: %s" % shape_error
	)

	print("FAILURE_PROBE_CHECKS=", checks, " FAILURE_PROBE_FAILED=", failures.size())
	for failure in failures:
		print("FAILURE_PROBE_FAILURE ", failure)
	if failures.is_empty():
		print("GDSCRIPT_INFERENCE_FAILURE_PROBE_PASS checksum_refused=true shape_refused=true")
		quit(75)
		return
	quit(1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _argument(prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(prefix):
			return argument.substr(prefix.length())
	return ""


func _write_document(path: String, document: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write failure probe document: %s" % path)
		return
	file.store_string(JSON.stringify(document, "", true, true))
	file.close()
