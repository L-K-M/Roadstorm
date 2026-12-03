extends SceneTree
## Deliberate invalid-actor and invalid-observation refusal proof.
## Exit 74 is expected by run_validation.sh only when both refusals occur.

const Lab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const PolicyScript := preload("res://src/learning/roadstormer_policy.gd")


func _init() -> void:
	var v2_actor_path := ""
	var v2_decode_path := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--intent-actor="):
			v2_actor_path = argument.trim_prefix("--intent-actor=")
		elif argument.begins_with("--decode-reference="):
			v2_decode_path = argument.trim_prefix("--decode-reference=")
	var line := ""
	var input := FileAccess.open(Lab.EVALUATION_PATH, FileAccess.READ)
	if input == null:
		quit(2)
		return
	while not input.eof_reached():
		line = input.get_line()
		if not line.is_empty():
			break
	input.close()
	var record: Variant = JSON.parse_string(line)
	if not (record is Dictionary):
		quit(2)
		return
	var observation: Dictionary = record["observation"]
	var control := PolicyScript.new()
	var control_error := control.load_from_file(Lab.PPO_ACTOR_PATH)
	var control_command := control.predict(observation) if control_error.is_empty() else null

	var actor: Variant = JSON.parse_string(FileAccess.get_file_as_string(Lab.PPO_ACTOR_PATH))
	if not (actor is Dictionary):
		quit(2)
		return
	actor["checksum"] = "0000000000000000000000000000000000000000000000000000000000000000"
	var bad_path := "user://learning_eval_corrupt_actor.json"
	var file := FileAccess.open(bad_path, FileAccess.WRITE)
	if file == null:
		quit(2)
		return
	file.store_string(JSON.stringify(actor, "  ", true, true))
	file.close()
	var corrupt := PolicyScript.new()
	var corrupt_error := corrupt.load_from_file(bad_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bad_path))
	var corrupt_command := corrupt.predict(observation)

	var invalid_observation: Dictionary = observation.duplicate(true)
	invalid_observation["feature_count"] = 63
	var invalid_command := control.predict(invalid_observation)
	var checksum_refused := corrupt_error.contains("checksum mismatch")
	var observation_refused := control.last_error.begins_with("invalid_observation:")
	var probe_passed := control_error.is_empty() and control_command != null \
		and checksum_refused and corrupt_command == null \
		and invalid_command == null and observation_refused
	var v2_checksum_refused := false
	var v2_normalization_refused := false
	var v2_observation_refused := false
	var v2_predict_calls := 0
	if not v2_actor_path.is_empty() and not v2_decode_path.is_empty():
		var decode_rows: Variant = JSON.parse_string(FileAccess.get_file_as_string(v2_decode_path))
		var v2_policy := PolicyScript.new()
		var v2_error := v2_policy.load_from_file(v2_actor_path)
		if v2_error.is_empty() and decode_rows is Array and not decode_rows.is_empty():
			var v2_observation: Dictionary = decode_rows[0]["observation"]
			v2_predict_calls += int(v2_policy.predict_action(v2_observation).size() == 4)
			var invalid_v2: Dictionary = v2_observation.duplicate(true)
			invalid_v2["feature_vector"][4] = 0.5
			v2_observation_refused = v2_policy.predict_action(invalid_v2).is_empty() \
				and v2_policy.last_error.contains("lateral feature")
			var bad_v2: Variant = JSON.parse_string(FileAccess.get_file_as_string(v2_actor_path))
			bad_v2["checksum"] = "0000000000000000000000000000000000000000000000000000000000000000"
			var corrupt_v2 := PolicyScript.new()
			v2_checksum_refused = corrupt_v2.load_from_file(_write_v2_control(bad_v2, "checksum")).contains("checksum mismatch")
			bad_v2 = JSON.parse_string(FileAccess.get_file_as_string(v2_actor_path))
			bad_v2["normalization"]["revision"] = "ai_shared_v1_norm"
			var bad_norm := PolicyScript.new()
			v2_normalization_refused = bad_norm.load_from_file(_write_v2_control(bad_v2, "normalization")).contains("normalization.revision mismatch")
	var report := {"schema": "roadstorm.learning_eval_lab.failure_probe.v1",
		"pass": probe_passed, "control_actor_loaded": control_error.is_empty(),
		"control_prediction_accepted": control_command != null,
		"corrupt_actor_refused": checksum_refused and corrupt_command == null,
		"corrupt_actor_error": corrupt_error,
		"invalid_observation_refused": invalid_command == null and observation_refused,
		"invalid_observation_error": control.last_error,
		"expected_exit_code": 74, "v2_checksum_refused": v2_checksum_refused,
		"v2_normalization_refused": v2_normalization_refused,
		"v2_observation_refused": v2_observation_refused, "v2_prediction_accepted": v2_predict_calls == 1}
	probe_passed = probe_passed and (v2_actor_path.is_empty() or (v2_checksum_refused and v2_normalization_refused
		and v2_observation_refused and v2_predict_calls == 1))
	report["pass"] = probe_passed
	print("LEARNING_EVAL_FAILURE_PROBE ", JSON.stringify(report))
	quit(74 if probe_passed else 1)


func _write_v2_control(document: Dictionary, label: String) -> String:
	var path := "user://learning_eval_v2_%s.json" % label
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(document))
	file.close()
	return path
