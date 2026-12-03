extends SceneTree
## GDScript side of Python reference parity for intent decode/safety only.
const Intent := preload("res://src/learning/roadstormer_intent.gd")
const Planner := preload("res://src/race/classic_planner.gd")

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var input_path := _argument(args, "--input=")
	var output_path := _argument(args, "--output=")
	if input_path.is_empty() or output_path.is_empty():
		quit(2)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(input_path))
	if not (parsed is Dictionary):
		quit(2)
		return
	var decoder := Intent.new()
	var actor_errors := [
		Intent.validate_actor_document(null), Intent.validate_actor_document([]),
		Intent.validate_actor_document({"decode_revision": 2}),
		Intent.validate_actor_document({"decode_revision": Intent.ACTION_REVISION, "action": {
			"decode_revision": Intent.ACTION_REVISION,
			"order": "lateral_target,desired_speed_fraction,commitment,drift_preference", "count": true}}),
	]
	_check(not actor_errors.has(""), "malformed actor documents refuse without crashing")
	var results: Array[Dictionary] = []
	var states := {}
	for row in parsed["cases"]:
		var id := str(row["id"])
		var sequence := str(row.get("sequence", "default"))
		if row.has("state"):
			states[sequence] = row["state"]
		var state: Planner.PlannerState = states.get(sequence, Planner.PlannerState.new())
		decoder.planner.state = state
		var decoded: Dictionary = decoder.decode(row["observation"], row["action"], row["context"])
		states[sequence] = state
		var telemetry: Dictionary = decoder.telemetry()
		var result := {"id": id, "ok": decoded.get("ok", false)}
		if bool(result["ok"]):
			var plan: Planner.PlanResult = decoded["plan"]
			var proposed: Dictionary = telemetry["proposed"]
			var corrected: Dictionary = plan.intent
			result["actual"] = {
				"proposed": proposed,
				"corrected": {
					"lateral_target_norm": proposed["lateral_target_norm"],
					"decoded_offset_m": corrected.lateral.decoded_offset_m,
					"pace_norm": corrected.pace.pace_norm,
					"target_speed_m_s": corrected.pace.target_speed_m_s,
					"commitment_raw": proposed["commitment_raw"],
					"commitment_label": corrected.commitment.label,
					"drift_raw": proposed["drift_raw"],
					"drift_label": corrected.drift.label,
					"executed_label": corrected.commitment.executed_label,
					"commit_started_tick": corrected.commitment.commit_started_tick,
					"drift_preference": corrected.drift.executed_preference,
					"interrupted": corrected.commitment.interrupted,
					"interruption_reason": corrected.commitment.interruption_reason,
					"emergency": corrected.safety.emergency.reason,
				},
				"corrections": corrected.safety.corrections,
				"intervened": telemetry["intervened"],
				"material": telemetry["material"],
				"category": telemetry["category"],
				"magnitude": telemetry["magnitude"],
				"command": telemetry["final_command"],
				"state": {
					"reset_generation": state.reset_generation,
					"history_valid": state.history_valid,
					"post_reset_defaults_applied": state.post_reset_defaults_applied,
					"executed_drift_preference": state.executed_drift_preference,
					"executed_label": state.executed_label,
					"commit_started_tick": state.commit_started_tick,
				},
			}
			_check(plan.command != null and plan.command.is_normalized(), id + " normalized follower command")
			if id == "follow":
				var classic := Planner.ClassicObservation.from_record(row["observation"], row["context"])
				var classic_result: Planner.PlanResult = Planner.new().plan(classic)
				var classic_intent: Dictionary = classic_result.intent
				_check(is_equal_approx(plan.intent.lateral.lateral_target_norm, 0.0)
					and is_equal_approx(plan.intent.pace.pace_norm, 0.5)
					and plan.intent.commitment.label == "follow" and plan.intent.drift.label == "retain",
					"proposed lateral/pace/commit/drift reach learned intent")
				_check(classic_intent.lateral.lateral_target_norm != plan.intent.lateral.lateral_target_norm
					or classic_intent.pace.pace_norm != plan.intent.pace.pace_norm
					or classic_intent.commitment.label != plan.intent.commitment.label
					or classic_intent.drift.label != plan.intent.drift.label,
					"learned intent differs from Classic tactics")
		else:
			result["error"] = str(decoded.get("error", ""))
		results.append(result)
	var summary := {"schema": "roadstorm.intent_decode.gdscript.v1", "pass": failures.is_empty(),
		"checks": checks, "failures": failures, "results": results}
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(summary))
	file.close()
	print("INTENT_DECODE_GDSCRIPT ", JSON.stringify({"pass": summary["pass"], "checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func _argument(args: Array, prefix: String) -> String:
	for arg in args:
		if str(arg).begins_with(prefix):
			return str(arg).trim_prefix(prefix)
	return ""


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
