class_name RoadstormerInference
extends RefCounted
## Deterministic CPU inference for the exported Roadstormer actor.
##
## The actor format is the M4B learning pilot's versioned JSON export. Loading
## validates the complete schema, tensor names/shapes, finite float32 values,
## normalization/action contracts, and the SHA-256 tensor checksum before any
## prediction is accepted. This class has no engine, network, or training
## dependency.

const MODEL_SCHEMAS := [
	"roadstorm.learning_pilot.actor.v1",
	"roadstorm.learning_pilot.actor.ppo.v1",
	"roadstorm.learning_pilot.actor.intent.v2",
]
const EXPECTED_LAYERS := [64, 32, 32, 4]
const EXPECTED_ACTIVATIONS := ["tanh", "tanh", "linear"]
const ACTION_NAMES := ["steer", "throttle", "brake", "handbrake"]
const INTENT_SCHEMA := "roadstorm.learning_pilot.actor.intent.v2"
const INTENT_DECODE_REVISION := "roadstorm.intent_action.v2"
const INTENT_ACTION_ORDER := ["lateral_target", "desired_speed_fraction", "commitment", "drift_preference"]
const INTENT_PACE_PARAMETERIZATION := "roadstorm.classic_planner.top_speed_envelope.v1"
const NORMALIZATION_REVISION := "ai_shared_v1_norm"
const NORMALIZATION_FORMULA := "clip((feature - mean) / scale, -1, 1)"
const CHECKSUM_ALGORITHM := "sha256(canonical_tensors_json)"
const TENSOR_NAMES := [
	"layers.0.weight",
	"layers.0.bias",
	"layers.2.weight",
	"layers.2.bias",
	"layers.4.weight",
	"layers.4.bias",
]

var last_error := ""
var is_loaded := false
var checksum := ""
var observation_layout_revision := "ai_shared_v1"

var _mean := PackedFloat32Array()
var _scale := PackedFloat32Array()
var _weights: Array[PackedFloat32Array] = []
var _biases: Array[PackedFloat32Array] = []
var _clip_min := -1.0
var _clip_max := 1.0
var _output_tanh := false


## Loads and validates an actor file. Returns an empty string on success or an
## actionable error string. A failed load clears any previously loaded actor.
func load_from_file(path: String) -> String:
	clear()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("cannot open actor file: %s" % path)
	var raw := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return _fail("actor root must be a JSON object")
	return _load_document(parsed, raw)


## Returns four finite actions in the actor's declared order. Historical actors
## use steer/throttle/brake/handbrake; intent actors use the v2 intent order.
## An invalid or unloaded actor returns an empty array and sets last_error.
func predict(observation: PackedFloat64Array) -> PackedFloat64Array:
	last_error = ""
	if not is_loaded:
		last_error = "actor is not loaded"
		return PackedFloat64Array()
	if observation.size() != EXPECTED_LAYERS[0]:
		last_error = "observation must contain exactly 64 features"
		return PackedFloat64Array()
	for index in observation.size():
		if not is_finite(observation[index]):
			last_error = "observation feature %d is not finite" % index
			return PackedFloat64Array()

	var current := PackedFloat32Array()
	current.resize(EXPECTED_LAYERS[0])
	for index in current.size():
		# Assignment to PackedFloat32Array performs the export dtype conversion.
		current[index] = clampf(
			(float(observation[index]) - _mean[index]) / _scale[index],
			-1.0,
			1.0
		)

	for layer_index in _weights.size():
		var next := PackedFloat32Array()
		next.resize(_biases[layer_index].size())
		for output_index in next.size():
			var offset := output_index * current.size()
			var sum := _biases[layer_index][output_index]
			for input_index in current.size():
				sum += current[input_index] * _weights[layer_index][offset + input_index]
			if layer_index < _weights.size() - 1:
				# The exported architecture uses tanh on both hidden layers.
				sum = tanh(sum)
			next[output_index] = sum
		current = next

	var result := PackedFloat64Array()
	result.resize(ACTION_NAMES.size())
	for index in result.size():
		var value := current[index]
		if _output_tanh:
			value = tanh(value)
		else:
			value = clampf(value, _clip_min, _clip_max)
		if not is_finite(value):
			last_error = "inference produced a nonfinite action at index %d" % index
			return PackedFloat64Array()
		result[index] = value
	return result


func clear() -> void:
	last_error = ""
	is_loaded = false
	checksum = ""
	observation_layout_revision = "ai_shared_v1"
	_mean = PackedFloat32Array()
	_scale = PackedFloat32Array()
	_weights.clear()
	_biases.clear()
	_clip_min = -1.0
	_clip_max = 1.0
	_output_tanh = false


func _load_document(document: Dictionary, raw: String) -> String:
	if not MODEL_SCHEMAS.has(str(document.get("schema", ""))):
		return _fail("unsupported actor schema")
	var intent_v2 := str(document["schema"]) == INTENT_SCHEMA
	var expected_layout := "ai_shared_v2" if intent_v2 else "ai_shared_v1"
	var expected_normalization := "ai_shared_v2_norm" if intent_v2 else NORMALIZATION_REVISION
	var expected_order: Array = INTENT_ACTION_ORDER if intent_v2 else ACTION_NAMES
	if str(document.get("observation_layout_revision", expected_layout)) != expected_layout:
		return _fail("observation_layout_revision mismatch")
	if intent_v2:
		if str(document.get("decode_revision", "")) != INTENT_DECODE_REVISION:
			return _fail("decode_revision mismatch")
		if str(document.get("pace_parameterization", "")) != INTENT_PACE_PARAMETERIZATION:
			return _fail("pace_parameterization mismatch")
	var architecture: Variant = document.get("architecture")
	if not (architecture is Dictionary):
		return _fail("architecture must be an object")
	if str(architecture.get("dtype", "")) != "float32":
		return _fail("architecture.dtype must be float32")
	if not _int_array_equals(architecture.get("layers"), EXPECTED_LAYERS, "architecture.layers"):
		return _fail("architecture.layers must be [64, 32, 32, 4]")
	if not _string_array_equals(
		architecture.get("activations"), EXPECTED_ACTIVATIONS, "architecture.activations"
	):
		return _fail("architecture.activations must be [tanh, tanh, linear]")

	var normalization: Variant = document.get("normalization")
	if not (normalization is Dictionary):
		return _fail("normalization must be an object")
	if str(normalization.get("revision", "")) != expected_normalization:
		return _fail("normalization.revision mismatch")
	if str(normalization.get("formula", "")) != NORMALIZATION_FORMULA:
		return _fail("normalization.formula mismatch")
	if not _number_equals(normalization.get("clip_min"), -1.0):
		return _fail("normalization.clip_min must be -1")
	if not _number_equals(normalization.get("clip_max"), 1.0):
		return _fail("normalization.clip_max must be 1")
	var mean_result := _float32_array(normalization.get("mean"), 64, "normalization.mean")
	if mean_result[0] != "":
		return _fail(str(mean_result[1]))
	var scale_result := _float32_array(normalization.get("scale"), 64, "normalization.scale")
	if scale_result[0] != "":
		return _fail(str(scale_result[1]))
	var scale: PackedFloat32Array = scale_result[1]
	for index in scale.size():
		if scale[index] <= 0.0:
			return _fail("normalization.scale[%d] must be positive" % index)

	var action: Variant = document.get("action")
	if not (action is Dictionary):
		return _fail("action must be an object")
	if not _int_exact(action.get("count"), 4, "action.count"):
		return _fail("action.count must be 4")
	if not _string_array_equals(action.get("order"), expected_order, "action.order"):
		return _fail("action.order mismatch")
	if intent_v2 and str(action.get("decode_revision", "")) != INTENT_DECODE_REVISION:
		return _fail("action.decode_revision mismatch")
	if not _number_equals(action.get("clip_min"), -1.0):
		return _fail("action.clip_min must be -1")
	if not _number_equals(action.get("clip_max"), 1.0):
		return _fail("action.clip_max must be 1")
	var postprocessing := str(action.get("postprocessing", ""))
	if postprocessing != "clip(linear_output)" and postprocessing != "tanh(linear_output)":
		return _fail("action.postprocessing is unsupported")
	if intent_v2 and postprocessing != "tanh(linear_output)":
		return _fail("intent v2 requires tanh postprocessing")

	var tensors: Variant = document.get("tensors")
	if not (tensors is Array):
		return _fail("tensors must be an array")
	var parsed_tensors := _parse_tensors(tensors)
	if parsed_tensors[0] != "":
		return _fail(str(parsed_tensors[0]))
	var parameter_count := int(parsed_tensors[2])
	if intent_v2 and parameter_count != 3268:
		return _fail("intent v2 requires exactly 3268 parameters")
	if not _int_exact(architecture.get("parameter_count"), parameter_count, "architecture.parameter_count"):
		return _fail("architecture.parameter_count does not match tensor values")

	if str(document.get("checksum_algorithm", "")) != CHECKSUM_ALGORITHM:
		return _fail("checksum_algorithm is unsupported")
	var expected_checksum := str(document.get("checksum", "")).to_lower()
	if expected_checksum.length() != 64 or not _is_hex_digest(expected_checksum):
		return _fail("checksum must be a lowercase SHA-256 hex digest")
	var canonical := _canonical_tensors_json(raw)
	if canonical.is_empty():
		return _fail("cannot locate canonical tensors JSON")
	var observed_checksum := _sha256_text(canonical)
	if observed_checksum != expected_checksum:
		return _fail("actor tensor checksum mismatch")

	_mean = mean_result[1]
	_scale = scale
	_weights.clear()
	_biases.clear()
	for layer_index in 3:
		var weight_values: PackedFloat32Array = parsed_tensors[1]["layers.%d.weight" % (layer_index * 2)]
		var bias_values: PackedFloat32Array = parsed_tensors[1]["layers.%d.bias" % (layer_index * 2)]
		_weights.append(weight_values)
		_biases.append(bias_values)
	_clip_min = float(action["clip_min"])
	_clip_max = float(action["clip_max"])
	_output_tanh = postprocessing == "tanh(linear_output)"
	observation_layout_revision = expected_layout
	checksum = expected_checksum
	is_loaded = true
	return ""


func _parse_tensors(tensors: Array) -> Array:
	var by_name := {}
	var parameter_count := 0
	for tensor_index in tensors.size():
		var tensor: Variant = tensors[tensor_index]
		if not (tensor is Dictionary):
			return ["tensors[%d] must be an object" % tensor_index, {}, 0]
		var name := str(tensor.get("name", ""))
		if not TENSOR_NAMES.has(name):
			return ["tensors[%d] has an unsupported name" % tensor_index, {}, 0]
		if by_name.has(name):
			return ["duplicate tensor name: %s" % name, {}, 0]
		var is_weight := name.ends_with(".weight")
		var layer_index := int(name.substr(7, 1)) >> 1
		var expected_shape: Array = (
			[EXPECTED_LAYERS[layer_index + 1], EXPECTED_LAYERS[layer_index]]
			if is_weight else [EXPECTED_LAYERS[layer_index + 1]]
		)
		if not _int_array_equals(tensor.get("shape"), expected_shape, "%s.shape" % name):
			return ["%s.shape must be %s" % [name, str(expected_shape)], {}, 0]
		var expected_values := int(expected_shape[0]) if not is_weight else int(expected_shape[0]) * int(expected_shape[1])
		var values_result := _float32_array(tensor.get("values"), expected_values, "%s.values" % name)
		if values_result[0] != "":
			return [str(values_result[1]), {}, 0]
		by_name[name] = values_result[1]
		parameter_count += expected_values
	for name in TENSOR_NAMES:
		if not by_name.has(name):
			return ["missing tensor: %s" % name, {}, 0]
	return ["", by_name, parameter_count]


func _float32_array(value: Variant, expected_size: int, label: String) -> Array:
	if not (value is Array):
		return ["%s must be an array" % label, PackedFloat32Array()]
	if value.size() != expected_size:
		return ["%s must contain %d values" % [label, expected_size], PackedFloat32Array()]
	var result := PackedFloat32Array()
	result.resize(expected_size)
	for index in value.size():
		if not _is_finite_number(value[index]):
			return ["%s[%d] must be finite" % [label, index], PackedFloat32Array()]
		result[index] = float(value[index])
		if not is_finite(result[index]):
			return ["%s[%d] is outside float32 range" % [label, index], PackedFloat32Array()]
	return ["", result]


func _is_finite_number(value: Variant) -> bool:
	if not (value is float or value is int):
		return false
	return is_finite(float(value))


func _number_equals(value: Variant, expected: float) -> bool:
	return _is_finite_number(value) and float(value) == expected


func _int_exact(value: Variant, expected: int, label: String) -> bool:
	if not _is_finite_number(value):
		return false
	var number := float(value)
	return number == floor(number) and int(number) == expected


func _int_array_equals(value: Variant, expected: Array, label: String) -> bool:
	if not (value is Array) or value.size() != expected.size():
		return false
	for index in expected.size():
		if not _int_exact(value[index], int(expected[index]), label):
			return false
	return true


func _string_array_equals(value: Variant, expected: Array, label: String) -> bool:
	if not (value is Array) or value.size() != expected.size():
		return false
	for index in expected.size():
		if str(value[index]) != str(expected[index]):
			return false
	return true


func _is_hex_digest(value: String) -> bool:
	for index in value.length():
		if not ("0123456789abcdef".contains(value[index])):
			return false
	return true


func _sha256_text(value: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(value.to_utf8_buffer())
	return context.finish().hex_encode()


## The pilot writes sorted-key JSON. Removing whitespace outside strings from
## the raw tensors value therefore recreates Python's compact canonical JSON
## while preserving every original decimal token exactly. Re-stringifying the
## parsed floats would lose bits on some values and produce a false mismatch.
func _canonical_tensors_json(raw: String) -> String:
	var marker := "\"tensors\""
	var marker_index := raw.find(marker)
	if marker_index < 0:
		return ""
	var value_start := raw.find(":", marker_index + marker.length())
	if value_start < 0:
		return ""
	value_start += 1
	while value_start < raw.length() and _is_json_whitespace(raw[value_start]):
		value_start += 1
	var value_end := _json_value_end(raw, value_start)
	if value_end <= value_start:
		return ""
	return _strip_json_whitespace(raw.substr(value_start, value_end - value_start))


func _json_value_end(raw: String, start: int) -> int:
	if start >= raw.length() or raw[start] != "[":
		return -1
	var depth := 0
	var in_string := false
	var escaped := false
	for index in range(start, raw.length()):
		var character := raw[index]
		if in_string:
			if escaped:
				escaped = false
			elif character == "\\":
				escaped = true
			elif character == "\"":
				in_string = false
			continue
		if character == "\"":
			in_string = true
		elif character == "[" or character == "{":
			depth += 1
		elif character == "]" or character == "}":
			depth -= 1
			if depth == 0:
				return index + 1
	return -1


func _strip_json_whitespace(value: String) -> String:
	var result := ""
	var in_string := false
	var escaped := false
	for index in value.length():
		var character := value[index]
		if in_string:
			result += character
			if escaped:
				escaped = false
			elif character == "\\":
				escaped = true
			elif character == "\"":
				in_string = false
		elif character == "\"":
			in_string = true
			result += character
		elif not _is_json_whitespace(character):
			result += character
	return result


func _is_json_whitespace(character: String) -> bool:
	return character == " " or character == "\t" or character == "\r" or character == "\n"


func _fail(message: String) -> String:
	clear()
	last_error = message
	return message
