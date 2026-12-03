class_name RoadstormerPolicy
extends RefCounted
## Runtime seam from a committed shared observation record to DriverCommand.
##
## Load one versioned actor with load_from_file(), then pass each fresh
## RaceTrainingBridge.observation() dictionary to predict(). The actor is fully
## schema/checksum validated by RoadstormerInference before it can be used. The
## observation is independently checked against the explicit v1 or v2 shape.
##
## Refusal contract: predict() returns null and sets last_error for an unloaded
## actor, malformed/inconsistent observation, active observation fallback,
## inference failure, or invalid command. It never substitutes Classic, zero
## input, or a previous command. Callers must handle the refusal explicitly.
## Reset flags are always false because the actor action contract has no reset
## channels. Steer is bipolar; the other three actor channels use the bridge's
## bipolar transport encoding and are decoded into DriverCommand's [0,1] range.

const Inference := preload("res://src/learning/roadstormer_inference.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")
const DriverCommand := preload("res://src/simulation/driver_command.gd")

const OBSERVATION_SCHEMA := "1.0.0"
const OBSERVATION_LAYOUT := "ai_shared_v1"
const NORMALIZATION_REVISION := "ai_shared_v1_norm"
const OBSERVATION_LAYOUT_V2 := "ai_shared_v2"
const NORMALIZATION_REVISION_V2 := "ai_shared_v2_norm"
const FEATURE_COUNT := 64
const DIFFICULTIES := ["rookie", "racer", "expert"]
const STYLES := ["none", "surge", "switch"]

var inference := Inference.new()
var actor_path := ""
var last_error := ""
var decode_revision := ""
var last_plan: ClassicPlanner.PlanResult
var _intent := Intent.new()


## Loads an actor document. Returns an empty string on success. A failed load
## clears the previously loaded actor and returns the actionable inference error.
func load_from_file(path: String) -> String:
	last_error = ""
	actor_path = ""
	decode_revision = ""
	last_plan = null
	_intent.reset()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		last_error = "actor_open: cannot open actor file: %s" % path
		return last_error
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		last_error = "invalid_actor: actor root must be a JSON object"
		return last_error
	# The v2 export declares action.order as an array. Inference validates that
	# complete contract; the historical helper accepts the older string form.
	var contract_error := "" if str(parsed.get("schema", "")) == Inference.INTENT_SCHEMA \
		else Intent.validate_actor_document(parsed)
	if not contract_error.is_empty():
		last_error = "invalid_action_contract: %s" % contract_error
		return last_error
	decode_revision = str(parsed.get("decode_revision", ""))
	var error := inference.load_from_file(path)
	if not error.is_empty():
		last_error = error
		return error
	actor_path = path
	return ""


## True only after a complete actor document has passed inference validation.
func is_loaded() -> bool:
	return inference.is_loaded


## The validated actor tensor checksum, or an empty string when unloaded.
func actor_checksum() -> String:
	return inference.checksum


## Returns the validated four-value actor action without intent/raw decoding.
## Invalid or unloaded input returns an empty array and sets last_error.
func predict_action(observation: Variant) -> PackedFloat64Array:
	last_error = ""
	last_plan = null
	if not inference.is_loaded:
		last_error = "actor_not_loaded: load and validate an actor before prediction"
		return PackedFloat64Array()
	var validation_error := validate_observation(observation)
	if not validation_error.is_empty():
		last_error = "invalid_observation: %s" % validation_error
		return PackedFloat64Array()
	if str(observation["observation_layout_revision"]) != inference.observation_layout_revision:
		last_error = "invalid_observation: observation layout does not match actor %s" % inference.observation_layout_revision
		return PackedFloat64Array()
	var features := PackedFloat64Array()
	features.resize(FEATURE_COUNT)
	for index in FEATURE_COUNT:
		features[index] = float(observation["feature_vector"][index])
	var action := inference.predict(features)
	if action.size() != 4:
		last_error = "inference_refused: %s" % inference.last_error
		return PackedFloat64Array()
	return action


## Produces one normalized command or refuses with null and last_error.
func predict(observation: Variant, context: Dictionary = {}) -> DriverCommand:
	last_error = ""
	last_plan = null
	if not inference.is_loaded:
		return _refuse("actor_not_loaded", "load and validate an actor before prediction")
	var validation_error := validate_observation(observation)
	if not validation_error.is_empty():
		return _refuse("invalid_observation", validation_error)
	if str(observation.get("observation_layout_revision", "")) != inference.observation_layout_revision:
		return _refuse("invalid_observation", "observation layout does not match actor %s" % inference.observation_layout_revision)
	var action := predict_action(observation)
	if action.size() != 4:
		# predict_action already classified actor/observation/inference refusal.
		return null
	if decode_revision == Intent.ACTION_REVISION:
		var decoded := _intent.decode(observation, Array(action), context)
		if not bool(decoded.get("ok", false)):
			return _refuse("invalid_intent", str(decoded.get("error", "intent decode refused")))
		last_plan = decoded["plan"]
		return decoded["command"]
	var command := DriverCommand.create(
		action[0],
		(action[1] + 1.0) * 0.5,
		(action[2] + 1.0) * 0.5,
		(action[3] + 1.0) * 0.5,
		false,
		false
	)
	if command == null or not command.is_normalized():
		return _refuse("invalid_command", "actor output could not form a normalized DriverCommand")
	return command


static func validate_observation(observation: Variant) -> String:
	if not (observation is Dictionary):
		return "observation must be a bridge record object"
	if observation.is_empty():
		return "observation must be a non-empty bridge record"
	if str(observation.get("schema_version", "")) != OBSERVATION_SCHEMA:
		return "schema_version must be 1.0.0"
	var layout := str(observation.get("observation_layout_revision", ""))
	if layout not in [OBSERVATION_LAYOUT, OBSERVATION_LAYOUT_V2]:
		return "observation_layout_revision must be ai_shared_v1 or ai_shared_v2"
	if not _integer(observation.get("feature_count"), FEATURE_COUNT):
		return "feature_count must be 64"
	if str(observation.get("observation_id", "")).is_empty():
		return "observation_id must be non-empty"
	if str(observation.get("participant_id", "")).is_empty():
		return "participant_id must be non-empty"
	if str(observation.get("difficulty", "")) not in DIFFICULTIES:
		return "difficulty must be rookie, racer or expert"
	if str(observation.get("style", "")) not in STYLES:
		return "style must be none, surge or switch"
	if not _nonnegative_integer(observation.get("sampled_tick")):
		return "sampled_tick must be a non-negative integer"
	if not _nonnegative_integer(observation.get("traffic_snapshot_tick")):
		return "traffic_snapshot_tick must be a non-negative integer"
	var sampled_tick := int(observation["sampled_tick"])
	var snapshot_tick := int(observation["traffic_snapshot_tick"])
	if snapshot_tick > sampled_tick:
		return "traffic_snapshot_tick cannot exceed sampled_tick"
	if not _nonnegative_integer(observation.get("traffic_age_ticks")):
		return "traffic_age_ticks must be a non-negative integer"
	if int(observation["traffic_age_ticks"]) != sampled_tick - snapshot_tick:
		return "traffic_age_ticks does not match sampled and snapshot ticks"

	var road_frame: Variant = observation.get("road_frame")
	if not (road_frame is Dictionary):
		return "road_frame must be an object"
	if str(road_frame.get("forward", "")) != "route_forward_tangent":
		return "road_frame.forward is unsupported"
	if str(road_frame.get("right", "")) != "route_right_lateral":
		return "road_frame.right is unsupported"
	if str(road_frame.get("up", "")) != "route_up_normal":
		return "road_frame.up is unsupported"
	var sampling: Variant = observation.get("sampling")
	if not (sampling is Dictionary):
		return "sampling must be an object"
	if not _integer(sampling.get("tactical_rate_hz"), 5):
		return "sampling.tactical_rate_hz must be 5"
	if not _integer(sampling.get("period_ticks"), 12):
		return "sampling.period_ticks must be 12"
	if not _number(sampling.get("period_s"), 0.2):
		return "sampling.period_s must be 0.2"

	var features: Variant = observation.get("feature_vector")
	if not (features is Array):
		return "feature_vector must be an array"
	if features.size() != FEATURE_COUNT:
		return "feature_vector must contain exactly 64 features"
	for index in features.size():
		if not _unit_number(features[index]):
			return "feature_vector[%d] must be a finite number in [-1,1]" % index
	if layout == OBSERVATION_LAYOUT_V2:
		if str(observation.get("action_decode_revision", "")) != Intent.ACTION_REVISION:
			return "v2 observation requires roadstorm.intent_action.v2 decode revision"
		if str(observation["style"]) not in ["surge", "switch"]:
			return "v2 observation requires Surge or Switch style"
		var expected_style := [1.0, 0.0] if str(observation["style"]) == "surge" else [0.0, 1.0]
		if float(features[60]) != expected_style[0] or float(features[61]) != expected_style[1]:
			return "v2 observation style one-hot mismatch"

	var raw_inputs: Variant = observation.get("raw_inputs")
	if not (raw_inputs is Dictionary) or raw_inputs.is_empty():
		return "raw_inputs must be a non-empty object"
	for key in ["0", "1", "2", "3", "4", "14", "17", "19", "24"]:
		if not raw_inputs.has(key):
			return "raw_inputs is missing bridge feature %s" % key
	for key in raw_inputs:
		if not _finite_number(raw_inputs[key]):
			return "raw_inputs[%s] must be finite" % key
	if not observation.has("occupancy_encounter_gap_m") or observation["occupancy_encounter_gap_m"] != null:
		return "occupancy_encounter_gap_m must be present and null in bridge v1"

	var neighbor_ids: Variant = observation.get("neighbor_ids")
	if not (neighbor_ids is Array):
		return "neighbor_ids must be an array"
	var masks: Variant = observation.get("masks")
	if not (masks is Dictionary):
		return "masks must be an object"
	var slots: Variant = masks.get("neighbor_slots")
	if not (slots is Array) or slots.size() != 4:
		return "masks.neighbor_slots must contain four values"
	var present_count := 0
	for slot in slots.size():
		if not _unit_number(slots[slot]) or float(slots[slot]) not in [0.0, 1.0]:
			return "masks.neighbor_slots[%d] must be 0 or 1" % slot
		present_count += int(float(slots[slot]))
	if neighbor_ids.size() != present_count:
		return "neighbor_ids count does not match present neighbor slots"
	for slot in 4:
		var base := 27 + slot * 6
		var present := float(slots[slot]) == 1.0
		if present:
			if float(features[base + 5]) != 1.0:
				return "present neighbor slot %d lacks presence feature" % slot
			if slot >= neighbor_ids.size() or str(neighbor_ids[slot]).is_empty():
				return "present neighbor slot %d lacks identity" % slot
		else:
			for offset in 6:
				if float(features[base + offset]) != 0.0:
					return "absent neighbor slot %d feature %d is nonzero" % [slot, offset]
	if not _binary_number(masks.get("history_valid")):
		return "masks.history_valid must be 0 or 1"

	var reset: Variant = observation.get("reset")
	if not (reset is Dictionary):
		return "reset must be an object"
	if not _nonnegative_integer(reset.get("reset_generation")):
		return "reset.reset_generation must be a non-negative integer"
	if typeof(reset.get("post_reset_defaults_applied")) != TYPE_BOOL:
		return "reset.post_reset_defaults_applied must be boolean"
	var defaults: Variant = reset.get("defaults_applied")
	if not (defaults is Array):
		return "reset.defaults_applied must be an array"
	for value in defaults:
		if typeof(value) != TYPE_STRING:
			return "reset.defaults_applied entries must be strings"

	var normalization: Variant = observation.get("normalization")
	if observation.has("style_inputs"):
		var style_inputs: Variant = observation["style_inputs"]
		if not (style_inputs is Array) or style_inputs.size() != 2:
			return "style_inputs must contain two values"
		for value in style_inputs:
			if not _binary_number(value):
				return "style_inputs values must be 0 or 1"
		if float(style_inputs[0]) + float(style_inputs[1]) != 1.0:
			return "style_inputs must be an exact one-hot"
		var expected_inputs := [1.0, 0.0] if str(observation["style"]) == "surge" else [0.0, 1.0]
		if layout == OBSERVATION_LAYOUT_V2 and (float(style_inputs[0]) != expected_inputs[0] or float(style_inputs[1]) != expected_inputs[1]):
			return "style_inputs does not match observation style"
	if not (normalization is Dictionary):
		return "normalization must be an object"
	var expected_normalization := NORMALIZATION_REVISION_V2 if layout == OBSERVATION_LAYOUT_V2 else NORMALIZATION_REVISION
	if str(normalization.get("coefficients_revision", "")) != expected_normalization:
		return "normalization.coefficients_revision mismatch"
	if not _number(normalization.get("clip_min"), -1.0):
		return "normalization.clip_min must be -1"
	if not _number(normalization.get("clip_max"), 1.0):
		return "normalization.clip_max must be 1"
	if layout == OBSERVATION_LAYOUT_V2:
		if not _number(normalization.get("clip_min"), -1.0) or not _number(normalization.get("clip_max"), 1.0):
			return "v2 normalization clipping must be [-1,1]"
		if absf(float(features[4]) - clampf(float(raw_inputs["4"]) / float(normalization["legal_corridor_half_width_m"]), -1.0, 1.0)) > 1.0e-6:
			return "v2 lateral feature does not match legal-corridor normalization"
		if not _finite_number(normalization.get("legal_corridor_half_width_m")) \
				or typeof(normalization.get("legal_corridor_valid")) != TYPE_BOOL \
				or not bool(normalization["legal_corridor_valid"]):
			return "v2 observation legal corridor is invalid"
	var fallback: Variant = observation.get("fallback")
	if not (fallback is Dictionary) or typeof(fallback.get("active")) != TYPE_BOOL:
		return "fallback.active must be boolean"
	if bool(fallback["active"]):
		return "observation fallback is active; learned control is refused"
	return ""


func _refuse(code: String, detail: String) -> DriverCommand:
	last_error = "%s: %s" % [code, detail]
	return null


func reset() -> void:
	_intent.reset()
	last_plan = null
	last_error = ""


static func _finite_number(value: Variant) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	return is_finite(float(value))


static func _number(value: Variant, expected: float) -> bool:
	return _finite_number(value) and float(value) == expected


static func _unit_number(value: Variant) -> bool:
	return _finite_number(value) and absf(float(value)) <= 1.0


static func _binary_number(value: Variant) -> bool:
	return _number(value, 0.0) or _number(value, 1.0)


static func _integer(value: Variant, expected: int) -> bool:
	if not _finite_number(value):
		return false
	var number := float(value)
	return number == floor(number) and int(number) == expected


static func _nonnegative_integer(value: Variant) -> bool:
	if not _finite_number(value):
		return false
	var number := float(value)
	return number >= 0.0 and number == floor(number)
