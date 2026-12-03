class_name RoadstormerIntent
extends RefCounted
## Versioned learned intent decode, shared safety and follower seam.
##
## Actor tensors and inference remain unchanged. This class gates the new
## action contract, preserves planner state for commitment/drift, and reports
## each decode/safety/command stage. It never chooses Classic tactics.

const Planner := preload("res://src/race/classic_planner.gd")
const Policy := preload("res://src/learning/roadstormer_policy.gd")
const DriverCommand := preload("res://src/simulation/driver_command.gd")

const ACTION_REVISION := "roadstorm.intent_action.v2"
const ACTION_ORDER := ["lateral_target", "desired_speed_fraction", "commitment", "drift_preference"]
const V1_REVISIONS := ["", "roadstorm.raw_controls.v1"]

var planner := Planner.new()
var last_plan: Planner.PlanResult
var last_error := ""


static func validate_actor_document(document: Variant) -> String:
	if not (document is Dictionary):
		return "actor_document_required"
	var revision_value: Variant = document.get("decode_revision", "")
	if typeof(revision_value) != TYPE_STRING:
		return "decode_revision_must_be_string"
	var revision: String = revision_value
	if revision in V1_REVISIONS:
		return ""
	if revision != ACTION_REVISION:
		return "unknown_decode_revision"
	var action: Variant = document.get("action")
	if not (action is Dictionary):
		return "action_contract_required"
	if typeof(action.get("decode_revision")) != TYPE_STRING or str(action.get("decode_revision")) != ACTION_REVISION:
		return "action.decode_revision_mismatch"
	if typeof(action.get("order")) != TYPE_STRING or str(action.get("order")) != "lateral_target,desired_speed_fraction,commitment,drift_preference":
		return "action.order_mismatch"
	if typeof(action.get("count")) != TYPE_INT or int(action.get("count")) != 4:
		return "action.count_must_be_4"
	return ""


## Accepts the explicit v1 or v2 bridge observation contract. V2 training uses
## the legal-corridor normalization and exact Surge/Switch one-hot; action
## decoding remains roadstorm.intent_action.v2 in both cases.
func decode(observation: Dictionary, action: Array, context_value: Variant = {}) -> Dictionary:
	last_error = ""
	last_plan = null
	if not (context_value is Dictionary):
		return _refuse("invalid_context", "context must be an object")
	var context: Dictionary = context_value
	var validation := Policy.validate_observation(observation)
	if not validation.is_empty():
		return _refuse("invalid_observation", validation)
	if not Planner._valid_intent_action(action):
		return _refuse("invalid_action", "intent action must contain four finite values in [-1,1]")
	var style := str(observation["style"])
	if style not in ["surge", "switch"]:
		return _refuse("invalid_style", "v2 requires exactly one Surge/Switch style one-hot")
	var features: Array = observation["feature_vector"]
	if float(features[60]) + float(features[61]) != 1.0:
		return _refuse("invalid_style", "v2 requires exactly one Surge/Switch style one-hot")
	if (style == "surge" and float(features[60]) != 1.0) or (style == "switch" and float(features[61]) != 1.0):
		return _refuse("invalid_style", "style metadata does not match style one-hot")
	for key in ["road_width_m", "car_width_m", "top_speed_m_s"]:
		if not Planner._finite(float(context.get(key, NAN))) or float(context.get(key, 0.0)) <= 0.0:
			return _refuse("invalid_context", "%s must be finite and positive" % key)
	var classic := Planner.ClassicObservation.from_record(observation, context)
	last_plan = planner.plan_proposed(classic, action)
	if last_plan.command == null or last_plan.intent.is_empty():
		return _refuse("decode_refused", "%s: %s" % [last_plan.refusal_label, last_plan.refusal_detail])
	var safety: Dictionary = last_plan.telemetry.get("safety", {})
	if last_plan.refusal_label != "none" and not bool(safety.get("emergency_substituted", false)):
		return _refuse("decode_refused", "%s: %s" % [last_plan.refusal_label, last_plan.refusal_detail])
	return {"ok": true, "command": last_plan.command, "plan": last_plan,
		"decode_revision": ACTION_REVISION}


func reset() -> void:
	planner.reset()
	last_plan = null
	last_error = ""


func telemetry() -> Dictionary:
	if last_plan == null:
		return {}
	var plan := last_plan
	var proposed: Dictionary = plan.telemetry.get("proposed", {})
	var safety: Dictionary = plan.telemetry.get("safety", {})
	var categories: Array[String] = []
	var magnitude := 0.0
	var material := false
	for correction in safety.get("corrections", []):
		var category := str(correction.get("category", "unknown"))
		if not categories.has(category):
			categories.append(category)
		magnitude += absf(float(correction.get("applied", 0.0)) - float(correction.get("proposed", 0.0)))
		material = material or bool(correction.get("material", false))
	var emergency := bool(safety.get("emergency_substituted", false))
	var intervened: bool = not safety.get("corrections", []).is_empty() or emergency
	if emergency:
		categories.append("emergency")
		# Emergency corrections replace the proposal with a stop command. Measure
		# that command change rather than reporting an artificial zero magnitude.
		var final_command := Planner._command_dictionary(plan.command)
		magnitude += absf(float(final_command.get("steer", 0.0)) - float(proposed.get("lateral_target_norm", 0.0)))
		magnitude += absf(float(final_command.get("throttle", 0.0)) - float(proposed.get("pace_norm", 0.0)))
		magnitude += absf(float(final_command.get("brake", 0.0))) + absf(float(final_command.get("handbrake", 0.0)))
		material = material or magnitude > 0.0
	return {
		"decode_revision": ACTION_REVISION,
		"proposed": proposed.duplicate(true),
		"ordinary_decode": {
			"lateral_offset_m": proposed.get("decoded_offset_m", 0.0),
			"target_speed_m_s": proposed.get("target_speed_m_s", 0.0),
			"commitment_label": proposed.get("commitment_label", ""),
			"drift_label": proposed.get("drift_label", ""),
		},
		"safety_corrected": plan.intent.duplicate(true),
		"final_command": Planner._command_dictionary(plan.command),
		"categories": categories,
		"category": "none" if categories.is_empty() else "+".join(categories),
		"magnitude": magnitude,
		"material": material,
		"intervened": intervened,
		"executed": plan.telemetry.get("executed", {}).duplicate(true),
	}


func _refuse(code: String, detail: String) -> Dictionary:
	last_error = "%s: %s" % [code, detail]
	return {"ok": false, "error": last_error, "command": null, "plan": null}
