extends SceneTree
## M4B v2 plan prerequisite 2: evaluation-only re-baseline of the existing v1
## Surge and Switch actors on the current repaired ai_shared_v1 bridge.
##
## Each actor runs every one of the 81 committed held-out episodes (the episodes
## behind the historical Surge 81/81 and Switch 63/81 results) through the
## unchanged LearningEvalLab.run_episode raw-control path: 162 rows, full length,
## no optimization. Every actor output is recorded with its exact styled input
## features so Python can recompute it with pilot.numpy_inference for parity.

const EvalLab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const Tactics := preload("res://tools/learning_pilot/style_tactics.gd")

const SCHEMA := "roadstorm.learning_rebaseline.v1_styles.v1"
const STYLES := ["surge", "switch"]
const EXPECTED_ROWS_PER_STYLE := 81
const ACTOR_PATHS := {"surge": "res://tools/learning_pilot/artifacts/styles/surge/actor.json",
	"switch": "res://tools/learning_pilot/artifacts/styles/switch/actor.json"}
const CARD_PATHS := {"surge": "res://tools/learning_pilot/artifacts/styles/surge/model_card.json",
	"switch": "res://tools/learning_pilot/artifacts/styles/switch/model_card.json"}
# Historical results under the same deadline-disabled protocol, for comparison only.
const HISTORICAL := {"surge": {"finishes": 81, "safety_caps": 0}, "switch": {"finishes": 63, "safety_caps": 18,
	"safety_caps_by_difficulty": {"expert": 15, "racer": 3}}}


## Records every validated actor output with the exact styled features that
## produced it. Inference itself is the unmodified RoadstormerPolicy path.
class RecordingStyledPolicy extends Tactics.StyledPolicy:
	var sample_file: FileAccess
	var samples := 0
	var write_failed := false

	func predict_action(observation: Variant) -> PackedFloat64Array:
		var action := super.predict_action(observation)
		if action.size() == 4 and sample_file != null:
			var line := JSON.stringify({"style": style_name, "features": observation["feature_vector"],
				"action": Array(action)}, "", false, true)
			if not sample_file.store_line(line) or sample_file.get_error() != OK:
				write_failed = true
			samples += 1
		return action


var summary_path := ""
var parity_path := ""


func _init() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--summary-out="):
			summary_path = argument.trim_prefix("--summary-out=")
		elif argument.begins_with("--parity-samples-out="):
			parity_path = argument.trim_prefix("--parity-samples-out=")
		else:
			_finish({"ok": false, "error": "unknown_argument:%s" % argument}, 2)
			return
	if summary_path.is_empty() or parity_path.is_empty():
		_finish({"ok": false, "error": "usage: --summary-out=FILE --parity-samples-out=FILE"}, 2)
		return
	_run()


func _run() -> void:
	var started_usec := Time.get_ticks_usec()
	var loaded := EvalLab.load_heldout()
	if not bool(loaded.get("ok", false)):
		_finish({"ok": false, "error": "heldout_load", "detail": str(loaded.get("detail", ""))}, 1)
		return
	var sample_file := FileAccess.open(ProjectSettings.globalize_path(parity_path), FileAccess.WRITE)
	if sample_file == null:
		_finish({"ok": false, "error": "parity_samples_open", "detail": parity_path}, 1)
		return
	var scenarios: Dictionary = loaded["scenarios"]
	var ids: Array = scenarios.keys()
	ids.sort()
	var failures: Array[String] = []
	var styles := {}
	var actors := {}
	for style in STYLES:
		var policy := RecordingStyledPolicy.new()
		var load_error := policy.load_style(ACTOR_PATHS[style], CARD_PATHS[style], style)
		if not load_error.is_empty():
			_finish({"ok": false, "error": "style_load:%s" % style, "detail": load_error}, 1)
			return
		policy.sample_file = sample_file
		actors[style] = {"actor_path": ACTOR_PATHS[style], "actor_sha256": policy.actor_sha256,
			"card_sha256": policy.card_sha256, "style_inputs": policy.style_inputs, "tensor_checksum": policy.actor_checksum()}
		var style_started_usec := Time.get_ticks_usec()
		var rows: Array[Dictionary] = []
		for id in ids:
			var episode := EvalLab.run_episode(scenarios[id], style, policy)
			rows.append(_row(episode))
			if episode.has("error"):
				failures.append("%s/%s: %s" % [style, id, str(episode["error"])])
		if policy.write_failed:
			failures.append("%s: parity sample write failed" % style)
		var result := _aggregate(rows)
		result["parity_samples"] = policy.samples
		result["wall_seconds"] = float(Time.get_ticks_usec() - style_started_usec) / 1000000.0
		result["historical"] = HISTORICAL[style]
		result["rows"] = rows
		styles[style] = result
		if rows.size() != EXPECTED_ROWS_PER_STYLE:
			failures.append("%s: expected 81 rows, got %d" % [style, rows.size()])
	sample_file.close()
	var document := {"schema": SCHEMA, "ok": failures.is_empty(), "failures": failures,
		"engine_version": str(Engine.get_version_info().get("string", "")),
		"heldout_sha256": loaded["sha256"], "heldout_seeds": _seeds(scenarios),
		"observation_layout_revision": "ai_shared_v1", "action_mode": "roadstorm.raw_controls.v1",
		"personality_mode": "historical_default", "full_episode_decision_limit": 0,
		"safety_cap_seconds": EvalLab.SAFETY_CAP_SECONDS,
		"standard_deadline_seconds": EvalLab.STANDARD_DEADLINE_SECONDS,
		"evaluator_sha256": FileAccess.get_sha256("res://tools/learning_eval_lab/learning_eval_lab.gd"),
		"bridge_sha256": FileAccess.get_sha256("res://src/learning/race_training_bridge.gd"),
		"simulation_sha256": FileAccess.get_sha256("res://src/race/race_simulation.gd"),
		"runner_sha256": FileAccess.get_sha256("res://tools/learning_eval_lab/rebaseline_v1_styles.gd"),
		"actors": actors, "styles": styles, "rows_executed": 0,
		"optimization": "none", "m4b_acceptance_claim": false}
	for style in styles:
		document["rows_executed"] += int(styles[style]["episodes"])
	document["wall_seconds"] = float(Time.get_ticks_usec() - started_usec) / 1000000.0
	_finish(document, 0 if failures.is_empty() else 1)


func _row(episode: Dictionary) -> Dictionary:
	var stations: Array = []
	for event in episode.get("recovery_events", []):
		stations.append(event.get("station_m"))
	return {"scenario": episode.get("scenario"), "seed": episode.get("seed"), "family": episode.get("family"),
		"difficulty": episode.get("difficulty"), "personality": episode.get("personality"),
		"ok": episode.get("ok"), "error": episode.get("error", ""),
		"participant_finished": episode.get("participant_finished", false),
		"termination_reason": episode.get("termination_reason", "environment_error"),
		"safety_cap": str(episode.get("termination_reason", "")) == "safety_cap",
		"bridge_truncated": episode.get("bridge_truncated", false), "guard_exhausted": episode.get("guard_exhausted", false),
		"decisions": episode.get("decisions", 0), "consumed_seconds": episode.get("consumed_seconds", 0.0),
		"recovery_count": episode.get("recovery_count", -1), "recovery_events": episode.get("recovery_events", []),
		"recovery_stations_m": stations, "refusals": episode.get("refusals", -1),
		"last_refusal": episode.get("last_refusal", ""), "mean_speed_m_s": episode.get("mean_speed_m_s", 0.0),
		"initial_station_m": episode.get("initial_station_m"), "final_station_m": episode.get("final_station_m"),
		"state_digest": episode.get("state_digest", "")}


func _aggregate(rows: Array[Dictionary]) -> Dictionary:
	var finishes := 0
	var safety_caps := 0
	var errors := 0
	var refusals := 0
	var recoveries := 0
	var max_recoveries := 0
	var reasons := {}
	var caps_by_difficulty := {}
	var finishes_by_difficulty := {}
	var recovery_rows := 0
	var event_count := 0
	var recovery_bins := {}
	for row in rows:
		var finished := bool(row["participant_finished"])
		finishes += int(finished)
		var reason := str(row["termination_reason"])
		reasons[reason] = int(reasons.get(reason, 0)) + 1
		var difficulty := str(row["difficulty"])
		if finished:
			finishes_by_difficulty[difficulty] = int(finishes_by_difficulty.get(difficulty, 0)) + 1
		if bool(row["safety_cap"]):
			safety_caps += 1
			caps_by_difficulty[difficulty] = int(caps_by_difficulty.get(difficulty, 0)) + 1
		errors += int(not str(row["error"]).is_empty())
		refusals += int(row["refusals"])
		var count := int(row["recovery_count"])
		recoveries += count
		max_recoveries = maxi(max_recoveries, count)
		recovery_rows += int(count > 0)
		event_count += row["recovery_events"].size()
		for event in row["recovery_events"]:
			var key := "%s/%d" % [difficulty, int(event.get("route_bin", -1))]
			recovery_bins[key] = int(recovery_bins.get(key, 0)) + 1
	return {"episodes": rows.size(), "participant_finishes": finishes, "safety_caps": safety_caps,
		"safety_caps_by_difficulty": caps_by_difficulty, "finishes_by_difficulty": finishes_by_difficulty,
		"termination_reasons": reasons, "environment_errors": errors, "refusals": refusals,
		"recoveries": recoveries, "mean_recoveries": float(recoveries) / float(maxi(rows.size(), 1)),
		"max_recoveries": max_recoveries, "episodes_with_recovery": recovery_rows,
		"recovery_events": event_count, "recovery_events_match_counts": event_count == recoveries,
		"recovery_route_bins": recovery_bins}


func _seeds(scenarios: Dictionary) -> Array:
	var seeds := {}
	for id in scenarios:
		seeds[int(scenarios[id].seed)] = true
	var result: Array = seeds.keys()
	result.sort()
	return result


func _finish(document: Dictionary, code: int) -> void:
	var exit_code := code
	if not summary_path.is_empty():
		var text := JSON.stringify(document, "", true, true)
		var file := FileAccess.open(ProjectSettings.globalize_path(summary_path), FileAccess.WRITE)
		if file == null or not file.store_string(text) or file.get_error() != OK:
			push_error("cannot write re-baseline summary: %s" % summary_path)
			exit_code = 75
		if file != null:
			file.close()
	var printable := document.duplicate(true)
	for style in printable.get("styles", {}):
		printable["styles"][style].erase("rows")
	print("REBASELINE_SUMMARY " + JSON.stringify(printable))
	quit(exit_code)
