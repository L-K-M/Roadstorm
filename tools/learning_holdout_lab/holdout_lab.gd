class_name HoldoutLab
extends SceneTree
## Explicit-placement M4B v2 holdout runner.
##
## This laboratory reuses the committed bridge fixture and evaluation helpers,
## but never uses the evaluation lab's seed-parity arrangement helper.
## Every initial pose comes from the manifest row. The real 81-row matrix is intentionally not executed
## by the focused validator.

const Loader := preload("res://tools/learning_holdout_lab/load_manifest.gd")
const EvalLab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const Planner := preload("res://src/race/classic_planner.gd")
const PolicyScript := preload("res://src/learning/roadstormer_policy.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")

const FREEZE_SCHEMA := "roadstorm.learning_holdout.freeze.v1"
const SELECTION_RECEIPT_SCHEMA := "roadstorm.m4b3.selection_receipt.v1"
const INTENT_MATRIX_SCHEMA := "roadstorm.learning_intent_matrix.v1"
const VALIDATION_MANIFEST_PATH := "res://tools/learning_pilot/m4b_validation_v2.json"
const PREREGISTERED_TRAINING_SEEDS := [1811, 1812]
## Distinct exit codes: 73 refuses before any scenario opens; 75 means a result
## or freeze record could not be persisted and verified.
const EXIT_REFUSED := 73
const EXIT_WRITE_FAILED := 75
const COMMITTED_MANIFEST_SHA256 := Loader.COMMITTED_SHA256
const EPISODE_MAX_TICKS := 36000
const STANDARD_DEADLINE_SECONDS := 1000000000.0
const SAFETY_CAP_SECONDS := 600.0
const FULL_EPISODE_DECISION_GUARD := 3001
const STYLES := ["classic", "surge", "switch"]
const CODE_HASH_PATHS := [
	"tools/learning_holdout_lab/load_manifest.gd",
	"tools/learning_holdout_lab/holdout_lab.gd",
	"tools/learning_holdout_lab/validate_holdout_lab.gd",
	"tools/learning_holdout_lab/failure_probe.gd",
	"tools/learning_holdout_lab/run_validation.sh",
	"tools/learning_holdout_lab/m4b_holdout_v2.json",
	"docs/evidence/m4b-experiment-plan-v2-20261203.md",
	"content/courses/riviera_run.json",
	"content/cars/starter/sparrow.json",
	"content/cars/starter/comet.json",
	"content/cars/starter/slidewinder.json",
	"src/learning/race_training_bridge.gd",
	"src/learning/roadstormer_intent.gd",
	"src/learning/roadstormer_policy.gd",
	"src/learning/roadstormer_inference.gd",
	"src/race/classic_planner.gd",
	"src/race/race_simulation.gd",
	"src/race/race_state.gd",
	"src/race/race_rules.gd",
	"src/simulation/arcade_motor.gd",
	"src/simulation/car_state.gd",
	"src/simulation/driver_command.gd",
	"src/course/course_progress.gd",
	"src/course/road_source.gd",
	"src/course/road_arc_sampler.gd",
	"src/course/road_transport_frame.gd",
	"src/calibration/calibration_driver.gd",
	"src/race/classic_calibration.gd",
	"tools/learning_bridge_lab/learning_bridge_fixture.gd",
	"tools/learning_eval_lab/learning_eval_lab.gd",
	"tools/learning_pilot/pilot.py",
	"tools/learning_pilot/ppo_pilot.py",
	"tools/learning_pilot/curriculum.py",
	"tools/learning_pilot/training_callbacks.py",
	"tools/learning_pilot/bridge_env.py",
	"tools/learning_pilot/style_env.py",
	"tools/learning_pilot/bridge_transport.gd",
	"tools/learning_pilot/m4b_validation_v2.json",
	"tools/learning_eval_lab/validate_intent_matrix.gd",
	"tools/learning_eval_lab/run_intent_matrix.sh",
]


static func personality_id(name: String) -> int:
	match name:
		"cautious": return Planner.Personality.CAUTIOUS
		"assertive": return Planner.Personality.ASSERTIVE
		"balanced": return Planner.Personality.BALANCED
	return -1


static func legal_half_width(bridge: RaceTrainingBridge, station: float) -> float:
	var width := float(bridge.simulation._frame_at(station)["width_m"])
	return (width - 1.8) * 0.5 - 0.5


static func lateral_for(bridge: RaceTrainingBridge, scenario: Dictionary) -> float:
	var station := float(scenario["station_m"])
	var half_width := legal_half_width(bridge, station)
	if scenario.has("corridor_fraction"):
		return float(scenario["corridor_fraction"]) * half_width
	var edge := float(scenario["off_corridor_edge_m"])
	return signf(edge) * (half_width + absf(edge))


static func make_scenario_bridge(scenario: Dictionary, style: String = "surge") -> Dictionary:
	var learned := style in ["surge", "switch"]
	var options := {
		"difficulty": str(scenario["difficulty"]),
		"personality": personality_id(str(scenario["personality"])),
		"max_ticks": EPISODE_MAX_TICKS,
		"observation_layout_revision": "ai_shared_v2" if learned else "ai_shared_v1",
		"normalization_revision": "ai_shared_v2_norm" if learned else "ai_shared_v1_norm",
		"reward_revision": "roadstorm.reward.m4b3_conditioned.v1" if learned else "roadstorm.reward.m4b2_spike.v1",
		"countdown_seconds": 0.0,
		"standard_deadline_seconds": STANDARD_DEADLINE_SECONDS,
		"safety_cap_seconds": SAFETY_CAP_SECONDS,
	}
	var made := Fixture.make_bridge(1000.0, options)
	if not bool(made.get("ok", false)):
		return made
	var bridge: RaceTrainingBridge = made["bridge"]
	bridge.style = style
	var reset := bridge.reset(int(scenario["seed"]))
	if not bool(reset.get("ok", false)):
		return reset
	place_traffic(bridge, scenario)
	return {"ok": true, "bridge": bridge}


static func place_traffic(bridge: RaceTrainingBridge, scenario: Dictionary) -> void:
	var station := float(scenario["station_m"])
	var lateral := lateral_for(bridge, scenario)
	var family := str(scenario["family"])
	EvalLab._place_participant(bridge, bridge.training_id, station, station, lateral, 22.0)
	var others: Array = bridge.simulation.cars.keys()
	others.erase(bridge.training_id)
	others.sort()
	var first := str(others[0])
	var gap := float(scenario["first_opponent_gap_m"])
	var signed_gap := -gap if family == "faster_pursuer" else gap
	var first_speed := 10.0 if family == "slower_lead" else (32.0 if family == "faster_pursuer" else 18.0)
	var first_lateral := 0.0 if family == "off_line_recovery" else -lateral
	EvalLab._place_participant(bridge, first, fmod(station + signed_gap, 1000.0),
		station + signed_gap, first_lateral, first_speed)
	for index in range(1, others.size()):
		var other_gap := 24.0 + float(index) * 6.0
		EvalLab._place_participant(bridge, str(others[index]), fmod(station + other_gap, 1000.0),
			station + other_gap, 0.0, 18.0)
	bridge._record_traffic()
	bridge._last_observation = bridge.observation()


static func placement_report(bridge: RaceTrainingBridge, scenario: Dictionary) -> Dictionary:
	var others: Array = bridge.simulation.cars.keys()
	others.erase(bridge.training_id)
	others.sort()
	var ego: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	var first: RaceSimulation.CarRuntime = bridge.simulation.cars[str(others[0])]
	var half_width := legal_half_width(bridge, float(scenario["station_m"]))
	var actual_gap := first.distance_m - ego.distance_m
	var traffic := []
	for index in others.size():
		var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[str(others[index])]
		traffic.append({"id": str(others[index]), "distance_m": runtime.distance_m,
			"station_m": runtime.station_m, "lateral_m": runtime.lateral_m,
			"speed_m_s": runtime.car.forward_speed_m_s()})
	return {"seed": int(scenario["seed"]), "family": str(scenario["family"]),
		"difficulty": str(scenario["difficulty"]), "personality": str(scenario["personality"]),
		"personality_id": bridge.simulation.personality, "style": bridge.style,
		"legal_half_width_m": half_width, "ego_lateral_m": ego.lateral_m,
		"ego_station_m": ego.station_m, "first_opponent_id": str(others[0]),
		"first_opponent_gap_m": actual_gap, "traffic": traffic}


static func current_code_hashes() -> Dictionary:
	var hashes := {}
	for path in CODE_HASH_PATHS:
		hashes[path] = FileAccess.get_sha256(path)
	return hashes


static func _is_lower_hex(value: String, length: int) -> bool:
	if value.length() != length:
		return false
	for character in value:
		if not "0123456789abcdef".contains(character):
			return false
	return true


static func _resolve_beside(base_file: String, path: String) -> String:
	if path.is_absolute_path():
		return path
	return ProjectSettings.globalize_path(base_file).get_base_dir().path_join(path)


static func _validation_manifest_sha256() -> String:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(VALIDATION_MANIFEST_PATH))
	return str(parsed.get("manifest_sha256", "")) if parsed is Dictionary else ""


## Verifies the orchestration selection receipt (I3) and binds it to the actor
## file and to the final validation matrix it names. Nothing here opens a
## holdout scenario. Relative receipt paths resolve beside the receipt file.
static func verify_selection_receipt(receipt_path: String, receipt_sha256: String, actor_path: String) -> Dictionary:
	if receipt_path.is_empty() or receipt_sha256.is_empty():
		return _error("selection_receipt_missing", "--selection-receipt and --selection-receipt-sha256 are required")
	if not _is_lower_hex(receipt_sha256, 64):
		return _error("selection_receipt_hash_mismatch", "receipt SHA-256 must be 64 lowercase hex digits")
	if not FileAccess.file_exists(receipt_path):
		return _error("selection_receipt_missing", "selection receipt does not exist")
	if FileAccess.get_sha256(receipt_path) != receipt_sha256:
		return _error("selection_receipt_hash_mismatch", "selection receipt bytes do not match the supplied SHA-256")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(receipt_path))
	if not (parsed is Dictionary):
		return _error("selection_receipt_schema", "selection receipt root must be an object")
	var receipt: Dictionary = parsed
	if str(receipt.get("schema", "")) != SELECTION_RECEIPT_SCHEMA:
		return _error("selection_receipt_schema", "unsupported selection receipt schema")
	for field in ["selected_actor_sha256", "selected_checkpoint_sha256", "final_matrix_sha256", "validation_manifest_sha256"]:
		if not _is_lower_hex(str(receipt.get(field, "")), 64):
			return _error("selection_receipt_schema", "%s must be 64 lowercase hex digits" % field)
	if not _is_lower_hex(str(receipt.get("source_commit", "")), 40):
		return _error("selection_receipt_schema", "source_commit must be a 40-character lowercase SHA")
	for field in ["selected_actor_path", "final_matrix_path", "created_utc"]:
		if not (receipt.get(field) is String) or str(receipt[field]).is_empty():
			return _error("selection_receipt_schema", "%s must be a non-empty string" % field)
	var seed: Variant = receipt.get("selected_seed")
	if not (seed is int or seed is float) or float(seed) != floorf(float(seed)) \
			or not PREREGISTERED_TRAINING_SEEDS.has(int(seed)):
		return _error("selection_receipt_seed", "selected_seed must be a preregistered training seed 1811 or 1812")
	var seeds: Variant = receipt.get("seeds")
	if not (seeds is Dictionary) or (seeds as Dictionary).size() != PREREGISTERED_TRAINING_SEEDS.size():
		return _error("selection_receipt_seed", "seeds must preserve exactly the 1811 and 1812 summaries")
	for expected_seed in PREREGISTERED_TRAINING_SEEDS:
		var summary: Variant = seeds.get(str(expected_seed))
		if not (summary is Dictionary) or not summary.has("status") or not summary.has("stop_reason"):
			return _error("selection_receipt_seed", "seed %d summary must preserve status and stop_reason" % expected_seed)
	var selected_actor := str(receipt["selected_actor_sha256"])
	if actor_path.is_empty() or not FileAccess.file_exists(actor_path) or FileAccess.get_sha256(actor_path) != selected_actor:
		return _error("selection_receipt_actor_mismatch", "actor file SHA-256 does not equal selected_actor_sha256")
	if str(receipt["validation_manifest_sha256"]) != _validation_manifest_sha256():
		return _error("selection_receipt_manifest", "receipt validation manifest does not match the committed manifest")
	var matrix_path := _resolve_beside(receipt_path, str(receipt["final_matrix_path"]))
	if not FileAccess.file_exists(matrix_path) or FileAccess.get_sha256(matrix_path) != str(receipt["final_matrix_sha256"]):
		return _error("selection_receipt_matrix", "final matrix is absent or does not match final_matrix_sha256")
	var matrix: Variant = JSON.parse_string(FileAccess.get_file_as_string(matrix_path))
	if not (matrix is Dictionary) or str(matrix.get("schema", "")) != INTENT_MATRIX_SCHEMA \
			or str(matrix.get("matrix", "")) != "final" or not (matrix.get("pass") is bool) or not bool(matrix["pass"]):
		return _error("selection_receipt_matrix", "selected seed's final matrix is not a passing final intent matrix")
	if str(matrix.get("actor_sha256", "")) != selected_actor:
		return _error("selection_receipt_matrix", "final matrix validated a different actor than the selected actor")
	if str(matrix.get("manifest_sha256", "")) != str(receipt["validation_manifest_sha256"]):
		return _error("selection_receipt_matrix", "final matrix manifest does not match the receipt")
	return {"ok": true, "receipt": receipt, "selection_receipt_sha256": receipt_sha256,
		"selected_seed": int(seed), "selected_actor_sha256": selected_actor}


static func assert_frozen(freeze_path: String, actor_path: String, receipt_path: String = "",
		receipt_sha256: String = "") -> Dictionary:
	if freeze_path.is_empty() or actor_path.is_empty():
		return _error("actor_code_not_frozen", "actor and code hashes must be frozen before any holdout scenario opens")
	if not FileAccess.file_exists(freeze_path):
		return _error("actor_code_not_frozen", "freeze record does not exist")
	if not FileAccess.file_exists(actor_path):
		return _error("actor_hash_mismatch", "selected actor does not exist")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(freeze_path))
	if not (parsed is Dictionary):
		return _error("invalid_freeze_record", "freeze record root must be an object")
	var record: Dictionary = parsed
	if str(record.get("schema", "")) != FREEZE_SCHEMA:
		return _error("invalid_freeze_record", "unsupported freeze schema")
	if str(record.get("manifest_sha256", "")) != COMMITTED_MANIFEST_SHA256:
		return _error("manifest_freeze_mismatch", "freeze record is not for the committed holdout manifest")
	var actor_hash := str(record.get("actor_sha256", ""))
	if actor_hash.length() != 64 or actor_hash != FileAccess.get_sha256(actor_path):
		return _error("actor_hash_mismatch", "selected actor SHA-256 does not match the freeze record")
	var frozen_hashes: Variant = record.get("code_hashes")
	if not (frozen_hashes is Dictionary) or frozen_hashes.is_empty():
		return _error("actor_code_not_frozen", "freeze record has no code hashes")
	for path in CODE_HASH_PATHS:
		if not frozen_hashes.has(path):
			return _error("actor_code_not_frozen", "freeze record is missing code hash: %s" % path)
		if not FileAccess.file_exists(path):
			return _error("code_hash_mismatch", "frozen code path is absent: %s" % path)
		var expected := str(frozen_hashes[path])
		var actual := FileAccess.get_sha256(path)
		if expected.length() != 64 or expected != actual:
			return _error("code_hash_mismatch", "code changed after freeze: %s" % path)
	var selection := verify_selection_receipt(receipt_path, receipt_sha256, actor_path)
	if not bool(selection.get("ok", false)):
		return selection
	if actor_hash != str(selection["selected_actor_sha256"]):
		return _error("selection_receipt_freeze_mismatch", "freeze actor does not equal the receipt's selected actor")
	if str(record.get("selection_receipt_sha256", "")) != receipt_sha256:
		return _error("selection_receipt_freeze_mismatch", "freeze record is not bound to this selection receipt")
	return {"ok": true, "actor_sha256": actor_hash, "code_hashes": frozen_hashes.duplicate(true),
		"selection_receipt_sha256": receipt_sha256, "selected_seed": selection["selected_seed"]}


## Builds a freeze record for a verified selection. It hashes the current code
## and opens no scenario; it must be written before the holdout runs.
static func freeze_record(actor_path: String, receipt_path: String, receipt_sha256: String) -> Dictionary:
	var selection := verify_selection_receipt(receipt_path, receipt_sha256, actor_path)
	if not bool(selection.get("ok", false)):
		return selection
	return {"ok": true, "record": {"schema": FREEZE_SCHEMA, "manifest_sha256": COMMITTED_MANIFEST_SHA256,
		"actor_sha256": selection["selected_actor_sha256"], "selection_receipt_sha256": receipt_sha256,
		"selected_seed": selection["selected_seed"], "code_hashes": current_code_hashes(),
		"created_utc": Time.get_datetime_string_from_system(true) + "Z"}}


static func run_episode(scenario: Dictionary, policy_name: String, policy: Variant,
		requested_style: String = "surge", decision_limit: int = 0) -> Dictionary:
	return _run_episode_impl(scenario, policy_name, policy, requested_style, decision_limit)


static func _run_episode_impl(scenario: Dictionary, policy_name: String, policy: Variant,
		requested_style: String, decision_limit: int) -> Dictionary:
	var learned := policy != null
	if learned:
		if str(policy.decode_revision) != Intent.ACTION_REVISION:
			return {"ok": false, "scenario": str(scenario["id"]), "policy": policy_name,
				"error": "actor_revision", "detail": "holdout requires a v2 intent actor"}
		if requested_style not in ["surge", "switch"]:
			return {"ok": false, "scenario": str(scenario["id"]), "policy": policy_name,
				"error": "invalid_style", "detail": "learned rows require an explicit Surge or Switch one-hot"}
		if not bool(policy.is_loaded()):
			return {"ok": false, "scenario": str(scenario["id"]), "policy": policy_name,
				"error": "actor_not_loaded", "detail": str(policy.last_error)}
	elif requested_style != "none":
		return {"ok": false, "scenario": str(scenario["id"]), "policy": policy_name,
			"error": "invalid_style", "detail": "Classic rows do not carry a learned style one-hot"}
	var made := make_scenario_bridge(scenario, requested_style)
	if not bool(made.get("ok", false)):
		return {"ok": false, "scenario": str(scenario["id"]), "policy": policy_name,
			"error": str(made.get("error", "scenario_build")), "detail": str(made.get("detail", ""))}
	var bridge: RaceTrainingBridge = made["bridge"]
	if learned:
		bridge.action_decode_revision = Intent.ACTION_REVISION
	var planner := Planner.new()
	var personality := personality_id(str(scenario["personality"]))
	var top_speed := float(bridge.tuning_by_id[bridge.training_id].acceleration_curve.back().speed_m_s)
	var initial := placement_report(bridge, scenario)
	var decisions := 0
	var refusals := 0
	var environment_errors := 0
	var last_refusal := ""
	var last_environment_error := ""
	var intervention_event_count := 0
	var intervention_telemetry: Array[Dictionary] = []
	var recovery_events: Array[Dictionary] = []
	var pass_events: Array[Dictionary] = []
	var clean_pass_reward_total := 0.0
	var previous_recovery_count := 0
	var previous_paid_passes := {}
	var guard_exhausted := false
	var test_limit_reached := false
	while not bridge.terminal and decisions < FULL_EPISODE_DECISION_GUARD \
			and (decision_limit == 0 or decisions < decision_limit):
		var participant := bridge.simulation.state.participant(bridge.training_id)
		if participant.status == RaceState.ParticipantStatus.FINISHED:
			break
		var observation: Dictionary = bridge.observation()
		var proposal: Dictionary = {}
		var corrected: Dictionary = {}
		var final_command: Variant = {}
		var category := "none"
		var magnitude := 0.0
		var intervention := false
		var result: Dictionary = {}
		var decision_tick := bridge.simulation._logical_ticks()
		var telemetry_start := bridge.simulation.telemetry.size()
		if learned:
			var action := Array(policy.predict_action(observation))
			if action.size() != 4:
				refusals += 1
				last_refusal = str(policy.last_error)
				break
			proposal = {"kind": "learned_intent", "action": action}
			result = bridge.step_intent(action)
			if not bool(result.get("ok", false)):
				var failure_code := str(result.get("error", "intent_refused"))
				if failure_code in ["intent_refused", "invalid_action", "unknown_action_contract", "invalid_style"]:
					refusals += 1
					last_refusal = str(result.get("detail", failure_code))
				else:
					environment_errors += 1
					last_environment_error = str(result.get("detail", failure_code))
				break
			var telemetry: Dictionary = result.get("intent_telemetry", {})
			var safety: Dictionary = telemetry.get("safety_corrected", {}).get("safety", {})
			var corrections: Array = safety.get("corrections", [])
			intervention = not corrections.is_empty() or bool(safety.get("emergency", {}).get("substituted", false))
			category = str(telemetry.get("category", "none"))
			magnitude = float(telemetry.get("magnitude", 0.0))
			corrected = {"command": result.get("executed_command", {}).duplicate(true),
				"intent": telemetry.get("safety_corrected", {}).duplicate(true),
				"safety": safety.duplicate(true), "category": category, "magnitude": magnitude}
			final_command = result.get("executed_command", {}).duplicate(true)
		else:
			var context := {"road_width_m": float(observation["raw_inputs"]["14"]),
				"car_width_m": 1.8, "top_speed_m_s": top_speed,
				"usable_half_width_m": float(observation["raw_inputs"]["14"]) * 0.5}
			var classic := Planner.ClassicObservation.from_record(observation, context)
			var plan := planner.plan(classic, personality)
			if plan.command == null:
				refusals += 1
				last_refusal = "%s: %s" % [plan.refusal_label, plan.refusal_detail]
				break
			var telemetry: Dictionary = plan.telemetry
			var safety: Dictionary = telemetry.get("safety", {})
			var corrections: Array = safety.get("corrections", [])
			intervention = plan.refusal_label != "none" or not corrections.is_empty()
			category = "classic_safety" if intervention else "none"
			proposal = {"kind": "classic_intent", "intent": plan.intent.duplicate(true),
				"decision": str(plan.decision)}
			var classic_command := EvalLab.command_to_action(plan.command)
			corrected = {"command": classic_command,
				"intent": plan.intent.duplicate(true), "safety": safety.duplicate(true),
				"category": category}
			final_command = classic_command
			result = bridge.step(classic_command)
			if not bool(result.get("ok", false)):
				environment_errors += 1
				last_environment_error = str(result.get("detail", result.get("error", "step failed")))
				break
		decisions += 1
		if intervention:
			intervention_event_count += 1
		intervention_telemetry.append({"decision": decisions, "tick": decision_tick,
			"proposed": proposal.duplicate(true), "corrected": corrected.duplicate(true),
			"final_command": final_command.duplicate(true), "category": category,
			"magnitude": magnitude, "intervention": intervention})
		for tick in bridge.simulation.telemetry.slice(telemetry_start):
			var car: Dictionary = tick["cars"][bridge.training_id]
			var count := int(car.get("recovery_count", previous_recovery_count))
			while previous_recovery_count < count:
				previous_recovery_count += 1
				var station := float(car.get("station_m", 0.0))
				var distance := float(car.get("distance_m", 0.0))
				recovery_events.append({"episode_id": str(scenario["id"]),
					"participant_id": bridge.training_id, "recovery_count": previous_recovery_count,
					"tick": int(tick.get("tick", 0)), "lap_index": int(floor(distance / 1000.0)),
					"station_m": station, "route_bin": int(floor(station / 100.0)),
					"difficulty": str(scenario["difficulty"])})
		for key in bridge._paid_passes:
			if not previous_paid_passes.has(key):
				pass_events.append({"episode_id": str(scenario["id"]), "payment_key": str(key),
					"decision": decisions})
		previous_paid_passes = bridge._paid_passes.duplicate(true)
		clean_pass_reward_total += float(bridge._last_reward.get("components", {}).get("clean_pass", 0.0))
	guard_exhausted = decisions >= FULL_EPISODE_DECISION_GUARD and not bridge.terminal
	test_limit_reached = decision_limit > 0 and decisions >= decision_limit and not bridge.terminal
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	var participant := bridge.simulation.state.participant(bridge.training_id)
	var finished := participant.status == RaceState.ParticipantStatus.FINISHED
	var cluster_counts := {}
	for event in recovery_events:
		var key := "%s/%d" % [str(event["difficulty"]), int(event["route_bin"])]
		cluster_counts[key] = int(cluster_counts.get(key, 0)) + 1
	var termination_reason := "participant_finished" if finished else bridge.termination_reason
	var safety_cap := termination_reason == "safety_cap"
	return {"ok": refusals == 0 and environment_errors == 0 and not guard_exhausted and not test_limit_reached,
		"scenario": str(scenario["id"]), "policy": policy_name, "seed": int(scenario["seed"]),
		"family": str(scenario["family"]), "difficulty": str(scenario["difficulty"]),
		"personality": str(scenario["personality"]), "personality_realized": bridge.simulation.personality,
		"style": requested_style, "style_inputs": [] if not learned else ([1, 0] if requested_style == "surge" else [0, 1]),
		"action_decode_revision": Intent.ACTION_REVISION if learned else "roadstorm.raw_controls.v1",
		"observation_layout_revision": "ai_shared_v2" if learned else "ai_shared_v1", "decisions": decisions,
		"consumed_ticks": bridge.simulation._logical_ticks(), "participant_finished": finished,
		"participant_status": participant.status, "termination_reason": termination_reason,
		"bridge_truncated": bridge.truncated, "safety_cap": safety_cap,
		"refusals": refusals, "last_refusal": last_refusal,
		"environment_errors": environment_errors, "last_environment_error": last_environment_error,
		"recovery_count": runtime.recovery_count, "recovery_event_count": recovery_events.size(),
		"recovery_events": recovery_events, "cluster_counts": cluster_counts,
		"realized_passes": bridge._paid_passes.size(), "pass_event_count": pass_events.size(),
		"pass_events": pass_events, "clean_pass_reward_total": clean_pass_reward_total,
		"safety_interventions": intervention_event_count, "intervention_event_count": intervention_event_count,
		"intervention_telemetry": intervention_telemetry,
		"guard_exhausted": guard_exhausted, "test_decision_limit_reached": test_limit_reached,
		"initial_placement": initial, "final_station_m": runtime.station_m,
		"final_distance_m": runtime.distance_m, "state_digest": bridge.state_digest()}


static func run_matrix(actor_path: String, freeze_path: String, receipt_path: String, receipt_sha256: String) -> Dictionary:
	var started_usec := Time.get_ticks_usec()
	var frozen := assert_frozen(freeze_path, actor_path, receipt_path, receipt_sha256)
	if not bool(frozen.get("ok", false)):
		return frozen
	var loaded := Loader.load(Loader.DEFAULT_PATH, true)
	if not bool(loaded.get("ok", false)):
		return loaded
	var policy := PolicyScript.new()
	var actor_error := policy.load_from_file(actor_path)
	if not actor_error.is_empty() or str(policy.decode_revision) != Intent.ACTION_REVISION:
		return _error("actor_load", "selected actor is not a valid v2 intent actor: %s" % actor_error)
	var scenarios: Array[Dictionary] = loaded["scenarios"]
	var first_pass: Array[Dictionary] = []
	var failures: Array[String] = []
	for style in STYLES:
		for scenario in scenarios:
			var row := run_episode(scenario, style, null if style == "classic" else policy,
				"none" if style == "classic" else style)
			first_pass.append(row)
			if not bool(row.get("ok", false)):
				failures.append("%s/%s episode incomplete" % [style, str(scenario["id"])])
	# Plan 13.7 repeats the frozen evaluation in-process. These rows are real
	# executions and are counted, but they are never result rows.
	var second_pass: Array[Dictionary] = []
	for index in first_pass.size():
		var first: Dictionary = first_pass[index]
		var style := str(first["policy"])
		var scenario := scenarios[index % scenarios.size()]
		var row := run_episode(scenario, style, null if style == "classic" else policy,
			"none" if style == "classic" else style)
		second_pass.append(row)
		first["repeat_state_digest"] = str(row.get("state_digest", ""))
		first["repeat_state_digest_match"] = str(row.get("state_digest", "")) == str(first.get("state_digest", ""))
		if not bool(first["repeat_state_digest_match"]):
			failures.append("repeat digest mismatch: %s/%s" % [style, str(scenario["id"])])
	return {"ok": failures.is_empty(), "matrix": first_pass, "repeat_rows": second_pass,
		"manifest_sha256": loaded["sha256"], "freeze": frozen, "failures": failures,
		"accounting": row_accounting(first_pass.size(), second_pass.size(), scenarios.size()),
		"wall_seconds": float(Time.get_ticks_usec() - started_usec) / 1000000.0}


## Every executed episode is counted: 81 result rows plus the 81-row in-process
## determinism repeat, of which 27 + 27 are Classic.
static func row_accounting(result_rows: int, repeat_rows: int, scenario_count: int) -> Dictionary:
	var classic_share := scenario_count if result_rows > 0 else 0
	var classic_repeat := scenario_count if repeat_rows > 0 else 0
	return {"result_rows": result_rows, "repeat_rows_executed": repeat_rows,
		"rows_executed": result_rows + repeat_rows, "classic_rows_executed": classic_share + classic_repeat,
		"learned_rows_executed": result_rows + repeat_rows - classic_share - classic_repeat}


static func _error(code: String, detail: String) -> Dictionary:
	return {"ok": false, "error": code, "detail": detail}


## Writes JSON and verifies the persisted bytes. Returns "" or an error.
static func write_json_checked(path: String, document: Dictionary) -> String:
	var text := JSON.stringify(document, "  ", true, true)
	var absolute := ProjectSettings.globalize_path(path)
	var directory := absolute.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		var made := DirAccess.make_dir_recursive_absolute(directory)
		if made != OK:
			return "cannot create %s (error %d)" % [directory, made]
	var file := FileAccess.open(absolute, FileAccess.WRITE)
	if file == null:
		return "cannot open %s (error %d)" % [absolute, FileAccess.get_open_error()]
	var stored := file.store_string(text)
	var error := file.get_error()
	file.close()
	if not stored or error != OK:
		return "cannot write %s (error %d)" % [absolute, error]
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(text.to_utf8_buffer())
	if FileAccess.get_sha256(absolute) != context.finish().hex_encode():
		return "persisted bytes differ from the intended content: %s" % absolute
	return ""


## Persists every requested result. Any failure is returned, never ignored.
static func persist_results(outputs: Array) -> Array[String]:
	var write_failures: Array[String] = []
	for output in outputs:
		var error := write_json_checked(str(output["path"]), output["document"])
		if not error.is_empty():
			write_failures.append("%s: %s" % [str(output["name"]), error])
	return write_failures


func _init() -> void:
	var actor_path := ""
	var freeze_path := ""
	var summary_path := ""
	var matrix_path := ""
	var receipt_path := ""
	var receipt_sha256 := ""
	var write_freeze_path := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--actor="):
			actor_path = argument.trim_prefix("--actor=")
		elif argument.begins_with("--freeze-record="):
			freeze_path = argument.trim_prefix("--freeze-record=")
		elif argument.begins_with("--summary-out="):
			summary_path = argument.trim_prefix("--summary-out=")
		elif argument.begins_with("--matrix-out="):
			matrix_path = argument.trim_prefix("--matrix-out=")
		elif argument.begins_with("--selection-receipt="):
			receipt_path = argument.trim_prefix("--selection-receipt=")
		elif argument.begins_with("--selection-receipt-sha256="):
			receipt_sha256 = argument.trim_prefix("--selection-receipt-sha256=")
		elif argument.begins_with("--write-freeze="):
			write_freeze_path = argument.trim_prefix("--write-freeze=")
		else:
			_refuse("invalid_argument", str(argument))
			return
	if not write_freeze_path.is_empty():
		_write_freeze(write_freeze_path, actor_path, receipt_path, receipt_sha256,
			not (freeze_path.is_empty() and summary_path.is_empty() and matrix_path.is_empty()))
		return
	if summary_path.is_empty() or matrix_path.is_empty():
		_refuse("invalid_argument", "--summary-out and --matrix-out are required")
		return
	var frozen := assert_frozen(freeze_path, actor_path, receipt_path, receipt_sha256)
	if not bool(frozen.get("ok", false)):
		_refuse(str(frozen.get("error", "actor_code_not_frozen")), str(frozen.get("detail", "")))
		return
	var result := run_matrix(actor_path, freeze_path, receipt_path, receipt_sha256)
	if not bool(result.get("ok", false)) and not result.has("matrix"):
		_refuse(str(result.get("error", "holdout_failed")), str(result.get("detail", "")))
		return
	var validation: Dictionary = {}
	if result.has("matrix"):
		var validator = load("res://tools/learning_holdout_lab/validate_holdout_lab.gd")
		if validator == null:
			_refuse("validator_load", "cannot load holdout validator")
			return
		validation = validator.validate(result["matrix"], Loader.load(Loader.DEFAULT_PATH, true).get("scenarios", []))
	var accounting: Dictionary = result.get("accounting", row_accounting(0, 0, 0))
	var summary := {"schema": "roadstorm.learning_holdout.summary.v1", "ok": bool(result.get("ok", false)) \
			and bool(validation.get("pass", false)), "manifest_sha256": result.get("manifest_sha256", ""),
		"actor_sha256": frozen.get("actor_sha256", ""), "code_hashes": frozen.get("code_hashes", {}),
		"selection_receipt_sha256": frozen.get("selection_receipt_sha256", ""),
		"selected_seed": frozen.get("selected_seed", -1),
		"rows": result.get("matrix", []).size(), "repeat_rows": result.get("repeat_rows", []).size(),
		"result_rows": accounting["result_rows"], "repeat_rows_executed": accounting["repeat_rows_executed"],
		"rows_executed": accounting["rows_executed"], "classic_rows_executed": accounting["classic_rows_executed"],
		"learned_rows_executed": accounting["learned_rows_executed"],
		"wall_seconds": float(result.get("wall_seconds", 0.0)),
		"failures": result.get("failures", []), "validation": validation,
		"real_holdout_executed": result.has("matrix")}
	var write_failures := persist_results([
		{"name": "summary", "path": summary_path, "document": summary},
		{"name": "matrix", "path": matrix_path, "document": {"schema": "roadstorm.learning_holdout.matrix.v1",
			"rows": result.get("matrix", []), "repeat_rows": result.get("repeat_rows", [])}}])
	summary["result_write_failures"] = write_failures
	print("HOLDOUT_LAB_SUMMARY " + JSON.stringify(summary))
	if not write_failures.is_empty():
		push_error("holdout results were not persisted: %s" % "; ".join(write_failures))
		quit(EXIT_WRITE_FAILED)
		return
	quit(0 if bool(summary["ok"]) else 1)


func _write_freeze(path: String, actor_path: String, receipt_path: String, receipt_sha256: String,
		has_run_arguments: bool) -> void:
	if has_run_arguments:
		_refuse("invalid_argument", "--write-freeze cannot be combined with run arguments")
		return
	var made := freeze_record(actor_path, receipt_path, receipt_sha256)
	if not bool(made.get("ok", false)):
		_refuse(str(made.get("error", "selection_receipt_invalid")), str(made.get("detail", "")))
		return
	var error := write_json_checked(path, made["record"])
	print("HOLDOUT_LAB_FREEZE " + JSON.stringify({"ok": error.is_empty(), "path": path, "error": error,
		"actor_sha256": made["record"]["actor_sha256"],
		"selection_receipt_sha256": made["record"]["selection_receipt_sha256"],
		"code_hashes": made["record"]["code_hashes"].size(), "opened_holdout_scenarios": 0}))
	quit(0 if error.is_empty() else EXIT_WRITE_FAILED)


func _refuse(code: String, detail: String) -> void:
	print("HOLDOUT_LAB_REFUSAL " + JSON.stringify({"ok": false, "error": code, "detail": detail,
		"opened_holdout_scenarios": 0}))
	quit(EXIT_REFUSED)
