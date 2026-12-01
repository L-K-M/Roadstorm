extends SceneTree
## Deliberate invalid-actor and invalid-observation refusal proof.
## Exit 74 is expected by run_validation.sh only when both refusals occur.

const Lab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const PolicyScript := preload("res://src/learning/roadstormer_policy.gd")


func _init() -> void:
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
	var report := {"schema": "roadstorm.learning_eval_lab.failure_probe.v1",
		"pass": probe_passed, "control_actor_loaded": control_error.is_empty(),
		"control_prediction_accepted": control_command != null,
		"corrupt_actor_refused": checksum_refused and corrupt_command == null,
		"corrupt_actor_error": corrupt_error,
		"invalid_observation_refused": invalid_command == null and observation_refused,
		"invalid_observation_error": control.last_error,
		"expected_exit_code": 74}
	print("LEARNING_EVAL_FAILURE_PROBE ", JSON.stringify(report))
	quit(74 if probe_passed else 1)
