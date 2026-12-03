class_name LearningEvalLab
extends RefCounted
## Shared held-out scenario loader and full-episode policy runner for M4B.7.
##
## This laboratory replays the committed evaluation split's exact scenario
## setups through RaceTrainingBridge. It is not an integrated game driver and
## does not modify the bridge or product code.

const Contract := preload("res://tools/demonstration_lab/corpus_contract.gd")
const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const Planner := preload("res://src/race/classic_planner.gd")
const Policy := preload("res://src/learning/roadstormer_policy.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")

const PACE_PARAMETERIZATION := "roadstorm.classic_planner.top_speed_envelope.v1"
const EVALUATION_PATH := "res://tools/demonstration_lab/classic_demonstrations.jsonl.evaluation.jsonl"
const METADATA_PATH := "res://tools/demonstration_lab/classic_demonstrations.jsonl.meta.json"
const PPO_ACTOR_PATH := "res://tools/learning_pilot/artifacts/ppo/actor.json"
const BC_ACTOR_PATH := "res://tools/learning_pilot/artifacts/actor.json"
const PPO_MODEL_CARD_PATH := "res://tools/learning_pilot/artifacts/ppo/model_card.json"
const BC_MODEL_CARD_PATH := "res://tools/learning_pilot/artifacts/model_card.json"
const DEMONSTRATION_DECISIONS_PER_EPISODE := 100
const EPISODE_MAX_TICKS := 36000
# Mechanical completion disables the production finish deadline, as in the
# seeded mechanical lab. The separate safety cap still bounds evaluation.
const STANDARD_DEADLINE_SECONDS := 1000000000.0
const SAFETY_CAP_SECONDS := 600.0
# The bridge commits twelve ticks per decision and can stop early on a cap or
# finish tick. This is an invariant guard, never an evaluation outcome limit.
const FULL_EPISODE_DECISION_GUARD := 3001
const FAMILIES := ["slower_lead", "faster_pursuer", "off_line_recovery"]
const DIFFICULTIES := ["rookie", "racer", "expert"]
const PERSONALITIES := ["cautious", "balanced", "assertive"]
# An opponent 0-25 m ahead in the same ego lap opens a clean-pass opportunity.
const PASS_OPPORTUNITY_RANGE_M := 25.0
# The v2 reward pays exactly this amount once per realized clean pass key.
const CLEAN_PASS_REWARD := 0.5
const CLEAN_PASS_DETECTOR := "roadstorm.reward.m4b3_conditioned.v1:clean_pass"

## Historical evaluations leave simulation opponents at the fixture default
## (balanced); the external Classic planner alone uses the scenario personality.
## The M4B v2 intent matrix applies the scenario personality to every simulation
## opponent for Classic and learned rows alike.
enum PersonalityMode { HISTORICAL_DEFAULT, APPLY_SCENARIO }

class Scenario:
	var seed: int
	var family: String
	var difficulty: String
	var personality: String
	var id: String
	var first_record: Dictionary
	var record_count := 0


static func load_heldout() -> Dictionary:
	var metadata_raw := FileAccess.get_file_as_string(METADATA_PATH)
	var metadata: Variant = JSON.parse_string(metadata_raw)
	if not (metadata is Dictionary):
		return _error("invalid_metadata", "metadata root must be an object")
	var manifest: Variant = metadata.get("manifest")
	if not (manifest is Dictionary):
		return _error("invalid_metadata", "metadata.manifest must be an object")
	var splits: Variant = manifest.get("splits")
	if not (splits is Dictionary) or not (splits.get("evaluation") is Dictionary):
		return _error("invalid_metadata", "evaluation split manifest is absent")
	var evaluation: Dictionary = splits["evaluation"]
	var actual_hash := Contract.file_sha256(EVALUATION_PATH)
	if actual_hash != str(evaluation.get("corpus_sha256", "")):
		return _error("heldout_checksum", "evaluation SHA-256 does not match committed metadata")
	var file := FileAccess.open(EVALUATION_PATH, FileAccess.READ)
	if file == null:
		return _error("heldout_open", "cannot open held-out evaluation split")
	var scenarios := {}
	var row_count := 0
	var contract_failures: Array[String] = []
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		row_count += 1
		var record: Variant = JSON.parse_string(line)
		if not (record is Dictionary):
			contract_failures.append("row %d is not an object" % row_count)
			break
		var failure := Contract.validate(record)
		if not failure.is_empty():
			contract_failures.append("row %d: %s" % [row_count, failure])
			break
		var pair_key := "%s/%s" % [record["difficulty"], record["personality"]]
		var id := "%s/%s" % [record["scenario_id"], pair_key]
		if scenarios.has(id):
			scenarios[id].record_count += 1
		if not scenarios.has(id):
			scenarios[id] = Scenario.new()
			scenarios[id].seed = int(record["scenario_seed"])
			scenarios[id].family = str(record["scenario_family"])
			scenarios[id].difficulty = str(record["difficulty"])
			scenarios[id].personality = str(record["personality"])
			scenarios[id].id = id
			scenarios[id].first_record = record
			scenarios[id].record_count = 1
	file.close()
	if not contract_failures.is_empty():
		return _error("heldout_contract", contract_failures[0])
	if row_count != int(evaluation.get("transitions", -1)):
		return _error("heldout_count", "evaluation row count does not match metadata")
	var expected_ids := {}
	for group in evaluation.get("groups", []):
		for difficulty in DIFFICULTIES:
			for personality in PERSONALITIES:
				expected_ids["%s/%s/%s" % [group, difficulty, personality]] = true
	if scenarios.size() != expected_ids.size():
		return _error("heldout_scenarios", "evaluation scenario count does not match manifest")
	for id in expected_ids:
		if not scenarios.has(id):
			return _error("heldout_scenarios", "manifest scenario is absent: %s" % id)
	return {
		"ok": true, "scenarios": scenarios, "rows": row_count,
		"sha256": actual_hash, "manifest": evaluation.duplicate(true),
	}


static func actor_digest(path: String) -> String:
	return Contract.file_sha256(path)


static func validate_actor_model_card(actor_path: String, card_path: String) -> String:
	var card: Variant = JSON.parse_string(FileAccess.get_file_as_string(card_path))
	if not (card is Dictionary):
		return "model card is not an object"
	var expected := str(card.get("model_sha256", ""))
	if expected.length() != 64:
		return "model card has no valid model_sha256"
	var actual := actor_digest(actor_path)
	if actual != expected:
		return "actor SHA-256 does not match model card"
	return ""


static func command_to_action(command: DriverCommand) -> Array:
	return [command.steer, command.throttle * 2.0 - 1.0,
		command.brake * 2.0 - 1.0, command.handbrake * 2.0 - 1.0]


static func make_scenario_bridge(scenario: Scenario, p_style: String = "none", p_layout: String = "ai_shared_v1") -> Dictionary:
	var options := {"difficulty": scenario.difficulty, "max_ticks": EPISODE_MAX_TICKS,
		"observation_layout_revision": p_layout,
		"countdown_seconds": 0.0, "standard_finish_deadline_seconds": STANDARD_DEADLINE_SECONDS,
		"safety_cap_seconds": SAFETY_CAP_SECONDS}
	var made := Fixture.make_bridge(1000.0, options)
	if not bool(made.get("ok", false)):
		return made
	var bridge: RaceTrainingBridge = made["bridge"]
	bridge.style = p_style
	var reset := bridge.reset(scenario.seed)
	if not bool(reset.get("ok", false)):
		return reset
	_arrange_traffic(bridge, scenario.seed, scenario.family)
	return {"ok": true, "bridge": bridge}


static func _arrange_traffic(bridge: RaceTrainingBridge, seed: int, family: String) -> void:
	var station: float = [180.0, 420.0, 650.0][seed % 3]
	var width := float(bridge.simulation._frame_at(station)["width_m"])
	var lateral := 0.0
	match family:
		"slower_lead", "faster_pursuer":
			lateral = -1.2 if seed % 2 == 0 else 1.2
		"off_line_recovery":
			lateral = (width - 1.8) * 0.5 - 0.5 + 0.8
	_place_participant(bridge, bridge.training_id, station, station, lateral, 22.0)
	var others: Array = bridge.simulation.cars.keys()
	others.erase(bridge.training_id)
	others.sort()
	var traffic_index := 0
	for id in others:
		var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[id]
		var gap := 24.0 + traffic_index * 6.0
		var speed := 18.0
		var other_lateral := 0.0
		if traffic_index == 0 and family == "slower_lead":
			gap = 18.0
			speed = 10.0
			other_lateral = -lateral
		elif family == "faster_pursuer":
			gap = -12.0 - traffic_index * 8.0
			speed = 32.0 if traffic_index == 0 else 24.0
			other_lateral = -lateral if traffic_index == 0 else 0.0
		_place_participant(bridge, str(id), fmod(station + gap, 1000.0), station + gap, other_lateral, speed)
		traffic_index += 1
	bridge._record_traffic()


static func _place_participant(bridge: RaceTrainingBridge, id: String, station: float, distance: float, lateral: float, speed: float) -> void:
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[id]
	runtime.station_m = station
	runtime.distance_m = distance
	runtime.lateral_m = lateral
	runtime.car.position_m = Vector2(lateral, station)
	runtime.car.velocity_m_s = Vector2(0.0, speed)
	runtime.car.heading_rad = 0.0
	runtime.car.valid_progress_m = distance
	var participant := bridge.simulation.state.participant(id)
	participant._progress_m = station
	participant._next_gate_index = 1
	participant._crossed_gates = {0: true}
	while true:
		var gate: CourseProgress.Gate = bridge.simulation.progress.gate(participant.next_gate_index)
		if gate == null or float(gate.station_s) > station:
			break
		participant._crossed_gates[participant.next_gate_index] = true
		participant._next_gate_index += 1


static func observation_matches(actual: Dictionary, expected: Dictionary) -> bool:
	for key in ["schema_version", "observation_layout_revision", "feature_count",
		"observation_id", "participant_id", "difficulty", "style", "sampled_tick",
		"traffic_snapshot_tick", "traffic_age_ticks"]:
		if actual.get(key) != expected.get(key):
			return false
	var actual_features: Array = actual.get("feature_vector", [])
	var expected_features: Array = expected.get("feature_vector", [])
	if actual_features.size() != 64 or expected_features.size() != 64:
		return false
	for index in 64:
		if absf(float(actual_features[index]) - float(expected_features[index])) > 1.0e-12:
			return false
	if actual.get("neighbor_ids", []) != expected.get("neighbor_ids", []):
		return false
	var actual_masks: Dictionary = actual.get("masks", {})
	var expected_masks: Dictionary = expected.get("masks", {})
	if actual_masks.get("neighbor_slots", []) != expected_masks.get("neighbor_slots", []):
		return false
	var actual_raw: Dictionary = actual.get("raw_inputs", {})
	var expected_raw: Dictionary = expected.get("raw_inputs", {})
	for key in expected_raw:
		if not actual_raw.has(key):
			return false
		if absf(float(actual_raw[key]) - float(expected_raw[key])) > 1.0e-12:
			return false
	return true


static func personality_index(name: String) -> int:
	match name:
		"cautious": return Planner.Personality.CAUTIOUS
		"balanced": return Planner.Personality.BALANCED
		"assertive": return Planner.Personality.ASSERTIVE
	return -1


static func run_episode(scenario: Scenario, policy_name: String, policy: RoadstormerPolicy, decision_limit: int = 0,
		requested_style: String = "surge", personality_mode: PersonalityMode = PersonalityMode.HISTORICAL_DEFAULT) -> Dictionary:
	var intent_v2 := policy != null and policy.decode_revision == Intent.ACTION_REVISION
	if intent_v2 and requested_style not in ["surge", "switch"]:
		return {"ok": false, "scenario": scenario.id, "policy": policy_name,
			"error": "invalid_style", "detail": "v2 requires requested Surge or Switch one-hot"}
	if not intent_v2 and requested_style != "surge":
		return {"ok": false, "scenario": scenario.id, "policy": policy_name,
			"error": "invalid_style", "detail": "historical paths use the default style"}
	var made := make_scenario_bridge(scenario, requested_style if intent_v2 else "none",
		"ai_shared_v2" if intent_v2 else "ai_shared_v1")
	if not bool(made.get("ok", false)):
		return {"ok": false, "scenario": scenario.id, "policy": policy_name,
			"error": str(made.get("error", "scenario build failed"))}
	var bridge: RaceTrainingBridge = made["bridge"]
	if intent_v2:
		bridge.action_decode_revision = Intent.ACTION_REVISION
	var initial_distance := float(bridge.simulation.cars[bridge.training_id].distance_m)
	var initial_lateral_m := float(bridge.simulation.cars[bridge.training_id].lateral_m)
	var planner := Planner.new()
	var personality := Planner.Personality.BALANCED
	match scenario.personality:
		"cautious": personality = Planner.Personality.CAUTIOUS
		"assertive": personality = Planner.Personality.ASSERTIVE
	if personality_mode == PersonalityMode.APPLY_SCENARIO:
		var requested_personality := personality_index(scenario.personality)
		if requested_personality < 0:
			return {"ok": false, "scenario": scenario.id, "policy": policy_name,
				"error": "invalid_personality", "detail": "unknown scenario personality: %s" % scenario.personality}
		bridge.simulation.personality = requested_personality
	var top_speed := float(bridge.tuning_by_id[bridge.training_id].acceleration_curve.back().speed_m_s)
	var initial_station := float(bridge.simulation.cars[bridge.training_id].station_m)
	var initial_progress := float(bridge.simulation.state.participant(bridge.training_id).progress_m)
	var configured_options: Dictionary = bridge.simulation.initial_state()["options"]
	var decisions := 0
	var peak_speed := 0.0
	var speed_sum := 0.0
	var peak_distance := initial_distance
	var speed_samples := 0
	var refusal_count := 0
	var last_refusal := ""
	var intervention_count := 0
	var last_intervention := ""
	var proposal_count := 0
	var correction_magnitude_sum := 0.0
	var correction_categories := {}
	var last_proposal: Dictionary = {}
	var last_corrected: Dictionary = {}
	var safety_layer_available := policy_name == "classic" or intent_v2
	var first_instrumentation_sample: Dictionary = {}
	var consumed_ticks := 0
	var command_abs_sum := 0.0
	var material_proposals := 0
	var material_corrections := 0
	var emergency_replacements := 0
	var intervention_events: Array[Dictionary] = []
	# Clean passes come from the bridge's v2 detector: each newly paid key is one
	# realized clean pass, cross-checked against the per-decision reward.
	var clean_pass_reward_total := 0.0
	var clean_pass_keys: Array[String] = []
	var opportunity_keys := {}
	var paid_before: Dictionary = bridge._paid_passes.duplicate()
	var telemetry_recovery_events: Array[Dictionary] = []
	var previous_recovery_count := int(bridge.simulation.cars[bridge.training_id].recovery_count)
	# The one-hot is read back from every observation the actor receives.
	var style_inputs_realized: Array = []
	var style_inputs_consistent := intent_v2
	while not bridge.terminal and decisions < FULL_EPISODE_DECISION_GUARD and (decision_limit == 0 or decisions < decision_limit):
		var participant := bridge.simulation.state.participant(bridge.training_id)
		if participant.status == RaceState.ParticipantStatus.FINISHED:
			break
		var observation: Dictionary = bridge.observation()
		if intent_v2:
			var features: Array = observation.get("feature_vector", [])
			var observed_inputs: Array = [features[60], features[61]] if features.size() == 64 else []
			if style_inputs_realized.is_empty() and decisions == 0:
				style_inputs_realized = observed_inputs
			elif observed_inputs != style_inputs_realized:
				style_inputs_consistent = false
		var decision_tick := bridge.simulation._logical_ticks()
		var telemetry_start := bridge.simulation.telemetry.size()
		proposal_count += 1
		var command: DriverCommand
		var classic_plan: Variant = null
		var intent_action: Array = []
		var v2_result: Dictionary = {}
		if intent_v2:
			# Inference is separate from the bridge's single decode. Execute and
			# instrument only the command returned by this step_intent call.
			intent_action = Array(policy.predict_action(observation))
			if intent_action.size() != 4:
				refusal_count += 1
				last_refusal = policy.last_error
				break
			v2_result = bridge.step_intent(intent_action)
			if not bool(v2_result.get("ok", false)):
				refusal_count += 1
				last_refusal = str(v2_result.get("detail", v2_result.get("error", "intent refused")))
				break
			var executed: Dictionary = v2_result["executed_command"]
			command = DriverCommand.create(executed["steer"], executed["throttle"],
				executed["brake"], executed["handbrake"])
		elif policy_name == "classic":
			var context: Dictionary = {"road_width_m": float(observation["raw_inputs"]["14"]),
				"car_width_m": 1.8, "top_speed_m_s": top_speed,
				"usable_half_width_m": float(observation["raw_inputs"]["14"]) * 0.5}
			var classic := Planner.ClassicObservation.from_record(observation, context)
			var plan := planner.plan(classic, personality)
			classic_plan = plan
			if plan.command == null:
				refusal_count += 1
				last_refusal = "%s: %s" % [plan.refusal_label, plan.refusal_detail]
				break
			command = plan.command
			if plan.refusal_label != "none":
				# Safety substitutions are non-null executable commands, not
				# evaluator refusals. Execute them and expose their frequency.
				intervention_count += 1
				last_intervention = "%s: %s" % [plan.refusal_label, plan.refusal_detail]
		else:
			command = policy.predict(observation)
			if command == null:
				refusal_count += 1
				last_refusal = policy.last_error
				break
		var telemetry: Dictionary = v2_result.get("intent_telemetry", {})
		var safety: Dictionary = {}
		if intent_v2:
			safety = telemetry.get("safety_corrected", {}).get("safety", {})
		elif policy_name == "classic":
			telemetry = classic_plan.telemetry
			safety = telemetry.get("safety", {})
		var corrections: Array = safety.get("corrections", [])
		var emergency := bool(safety.get("emergency", {}).get("substituted", false)) \
			or bool(safety.get("emergency_substituted", false))
		if intent_v2:
			material_proposals += 1
			if bool(telemetry.get("material", false)):
				material_corrections += 1
			if emergency or Array(telemetry.get("categories", [])).has("emergency"):
				emergency_replacements += 1
		if not corrections.is_empty() or bool(safety.get("emergency", {}).get("substituted", false)):
			intervention_count += 1
			last_intervention = str(telemetry.get("category", "unknown"))
		for correction_index in corrections.size():
			var correction: Dictionary = corrections[correction_index]
			correction_categories[str(correction.get("category", "unknown"))] = int(correction_categories.get(str(correction.get("category", "unknown")), 0)) + 1
			correction_magnitude_sum += _correction_magnitude(correction)
		last_proposal = {"kind": "learned_intent", "action": intent_action, "decode": telemetry.get("ordinary_decode", {})}
		last_corrected = {"command": [command.steer, command.throttle, command.brake, command.handbrake],
			"intent": telemetry.get("safety_corrected", {}), "safety": safety.duplicate(true),
			"category": telemetry.get("category", "none"), "magnitude": telemetry.get("magnitude", 0.0)}
		if policy_name == "classic":
			last_proposal = {"kind": "classic_intent", "intent": classic_plan.intent.duplicate(true),
				"decision": str(classic_plan.decision)}
			last_corrected = {"command": [command.steer, command.throttle, command.brake, command.handbrake],
				"safety": safety.duplicate(true), "intent": classic_plan.intent.duplicate(true),
				"category": "classic_safety" if not corrections.is_empty() else "none"}
		elif not intent_v2:
			last_proposal = {"command": [command.steer, command.throttle, command.brake, command.handbrake],
				"kind": "raw_controls_not_intent", "safety_layer_available": false}
			last_corrected = last_proposal.duplicate(true)
		var intervened := not corrections.is_empty() or emergency \
			or (policy_name == "classic" and str(classic_plan.refusal_label) != "none")
		intervention_events.append({"decision": decisions + 1, "tick": decision_tick,
			"proposed": last_proposal.duplicate(true), "corrected": last_corrected.duplicate(true),
			"final_command": [command.steer, command.throttle, command.brake, command.handbrake],
			"category": str(telemetry.get("category", "none")), "magnitude": float(telemetry.get("magnitude", 0.0)),
			"intervention": intervened})
		if first_instrumentation_sample.is_empty():
			first_instrumentation_sample = {"tick": decision_tick,
				"proposed": last_proposal.duplicate(true), "corrected": last_corrected.duplicate(true),
				"final_command": [command.steer, command.throttle, command.brake, command.handbrake],
				"category": telemetry.get("category", "none"), "magnitude": telemetry.get("magnitude", 0.0)}
		var result: Dictionary = v2_result if intent_v2 else bridge.step(command_to_action(command))
		if not bool(result.get("ok", false)):
			return {"ok": false, "scenario": scenario.id, "policy": policy_name,
				"error": str(result.get("detail", result.get("error", "step failed")))}
		decisions += 1
		consumed_ticks += int(result.get("consumed_ticks", 0))
		command_abs_sum += absf(command.steer) + command.throttle + command.brake + command.handbrake
		if intent_v2:
			clean_pass_reward_total += float(bridge._last_reward.get("components", {}).get("clean_pass", 0.0))
			for key in bridge._paid_passes:
				if not paid_before.has(key):
					clean_pass_keys.append(str(key))
			paid_before = bridge._paid_passes.duplicate()
		# Per-tick car telemetry has no lap field; the decision-end lap is exact for
		# this one-lap fixture and matches the bridge's payment-key convention.
		var ego_lap := int(bridge.simulation.state.participant(bridge.training_id).lap_index)
		for tick in bridge.simulation.telemetry.slice(telemetry_start):
			var tick_cars: Dictionary = tick["cars"]
			var ego_tick: Dictionary = tick_cars[bridge.training_id]
			var tick_speed := float(ego_tick["speed_m_s"])
			speed_sum += tick_speed
			peak_speed = maxf(peak_speed, tick_speed)
			speed_samples += 1
			_observe_pass_opportunities(tick_cars, bridge.training_id, int(ego_tick.get("lap_index", ego_lap)), opportunity_keys)
			var tick_recoveries := int(ego_tick.get("recovery_count", previous_recovery_count))
			while previous_recovery_count < tick_recoveries:
				previous_recovery_count += 1
				var recovery_station := float(ego_tick.get("station_m", NAN))
				telemetry_recovery_events.append({"episode_id": scenario.id, "participant_id": bridge.training_id,
					"recovery_count": previous_recovery_count, "tick": int(tick.get("tick", -1)),
					"lap_index": int(ego_tick.get("lap_index", ego_lap)), "station_m": recovery_station,
					"route_bin": int(floor(recovery_station / 100.0)) if is_finite(recovery_station) else -1,
					"course_revision": str(bridge.progress.revision), "difficulty": scenario.difficulty})
		var stepped_runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
		peak_distance = maxf(peak_distance, stepped_runtime.distance_m)
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	var participant := bridge.simulation.state.participant(bridge.training_id)
	var finished := participant.status == RaceState.ParticipantStatus.FINISHED
	var lap_length := float(bridge.simulation.progress.lap_length_m)
	var mean_speed := speed_sum / float(maxi(speed_samples, 1))
	var final_progress := float(participant.progress_m) / lap_length
	var truncated := bridge.truncated
	var guard_exhausted := decisions >= FULL_EPISODE_DECISION_GUARD and not bridge.terminal
	var test_limit_reached := decision_limit > 0 and decisions >= decision_limit and not bridge.terminal
	# Every realized clean pass closes an encounter with an opponent that was just
	# ahead, so its key always belongs to the opportunity denominator.
	for key in clean_pass_keys:
		var suffix := pass_key_opportunity(key)
		if not suffix.is_empty():
			opportunity_keys[suffix] = true
	var opportunity_list: Array = opportunity_keys.keys()
	opportunity_list.sort()
	return {
		"personality_realized": bridge.simulation.personality,
		"personality_mode": "apply_scenario" if personality_mode == PersonalityMode.APPLY_SCENARIO else "historical_default",
		"initial_lateral_m": initial_lateral_m,
		"style_inputs": [] if not intent_v2 else ([1, 0] if requested_style == "surge" else [0, 1]),
		"style_inputs_realized": style_inputs_realized, "style_inputs_consistent": style_inputs_consistent \
			and not style_inputs_realized.is_empty(),
		"recovery_events": bridge._recovery_events.duplicate(true) if intent_v2 else telemetry_recovery_events,
		"telemetry_recovery_events": telemetry_recovery_events,
		"material_proposals": material_proposals, "material_corrections": material_corrections,
		"emergency_replacements": emergency_replacements,
		"intervention_event_count": intervention_events.size(), "intervention_events": intervention_events,
		"clean_pass_detector": CLEAN_PASS_DETECTOR if intent_v2 else "unavailable_without_v2_reward",
		"clean_pass_reward_total": clean_pass_reward_total,
		"clean_pass_successes": clean_pass_keys.size(), "clean_pass_event_keys": clean_pass_keys,
		"clean_pass_opportunities": opportunity_list.size(), "clean_pass_opportunity_keys": opportunity_list,
		"ok": refusal_count == 0 and not guard_exhausted and not test_limit_reached, "scenario": scenario.id, "policy": policy_name,
		"seed": scenario.seed, "family": scenario.family, "difficulty": scenario.difficulty,
		"personality": scenario.personality, "style": requested_style if intent_v2 else "none",
		"observation_layout_revision": "ai_shared_v2" if intent_v2 else "ai_shared_v1",
		"pace_parameterization": PACE_PARAMETERIZATION if intent_v2 else null,
		"decisions": decisions,
		"consumed_ticks": consumed_ticks, "consumed_seconds": consumed_ticks / 60.0,
		"logical_ticks": bridge.simulation._logical_ticks(),
		"episode_max_ticks": EPISODE_MAX_TICKS, "decision_guard": FULL_EPISODE_DECISION_GUARD,
		"standard_deadline_seconds": float(configured_options["standard_finish_deadline_seconds"]),
		"safety_cap_seconds": float(configured_options["safety_cap_seconds"]),
		"participant_finished": finished, "participant_status": participant.status,
		"bridge_truncated": truncated, "truncated": truncated, "guard_exhausted": guard_exhausted,
		"test_decision_limit_reached": test_limit_reached,
		"bridge_terminated": bridge.terminal,
		"termination_reason": "participant_finished" if finished else bridge.termination_reason,
		"initial_station_m": initial_station, "final_station_m": runtime.station_m,
		"initial_distance_m": initial_distance,
		"final_distance_m": runtime.distance_m, "distance_gained_m": runtime.distance_m - initial_distance,
		"initial_course_progress_fraction": initial_progress / lap_length,
		"course_progress_fraction": final_progress,
		"peak_distance_fraction": peak_distance / lap_length,
		"course_progress_gained_fraction": final_progress - initial_progress / lap_length,
		"final_course_progress_note": "participant lap progress resets to zero at the finish line",
		"mean_speed_m_s": mean_speed, "mean_top_speed_fraction": mean_speed / top_speed,
		"peak_speed_m_s": peak_speed, "peak_top_speed_fraction": peak_speed / top_speed,
		"route_local_proximity_ticks": runtime.proximity_ticks,
		"route_local_proximity_seconds": float(runtime.proximity_ticks) / 60.0,
		"route_local_proximity_tick_fraction": float(runtime.proximity_ticks) / float(maxi(speed_samples, 1)),
		"contact_channel": "route_local_proximity_only", "physical_contact_available": false,
		"action_decode_revision": Intent.ACTION_REVISION if intent_v2 else "roadstorm.raw_controls.v1",
		"recovery_count": runtime.recovery_count, "refusals": refusal_count,
		"last_refusal": last_refusal, "safety_interventions": intervention_count,
		"last_safety_intervention": last_intervention, "state_digest": bridge.state_digest(),
		"command_instrumentation": {"proposals": proposal_count, "safety_layer_available": safety_layer_available,
			"uninstrumented_safety_absence_decisions": 0 if safety_layer_available else proposal_count,
			"correction_categories": correction_categories, "correction_magnitude_sum": correction_magnitude_sum,
			"last_proposed": last_proposal, "last_corrected": last_corrected,
			"first_instrumentation_sample": first_instrumentation_sample},
		"mean_command_magnitude": command_abs_sum / float(maxi(decisions * 4, 1)),
	}


## Records "opponent|ego_lap" for every opponent 0-25 m ahead on this tick.
static func _observe_pass_opportunities(p_cars: Dictionary, p_ego_id: String, p_ego_lap: int, p_keys: Dictionary) -> void:
	var ego: Variant = p_cars.get(p_ego_id)
	if not (ego is Dictionary):
		return
	var ego_distance := float(ego.get("distance_m", NAN))
	if not is_finite(ego_distance):
		return
	for id in p_cars:
		if str(id) == p_ego_id or not (p_cars[id] is Dictionary):
			continue
		var gap := float(p_cars[id].get("distance_m", NAN)) - ego_distance
		if is_finite(gap) and gap >= 0.0 and gap <= PASS_OPPORTUNITY_RANGE_M:
			p_keys["%s|%d" % [str(id), p_ego_lap]] = true


## Maps a bridge payment key "<episode>|<ego>|<opponent>|<lap>" to "opponent|lap".
## The episode identifier is opaque, so only the two trailing fields are read.
static func pass_key_opportunity(p_key: String) -> String:
	var parts := p_key.split("|")
	if parts.size() < 4 or not parts[parts.size() - 1].is_valid_int():
		return ""
	return "%s|%s" % [parts[parts.size() - 2], parts[parts.size() - 1]]


static func _correction_magnitude(p_correction: Dictionary) -> float:
	if p_correction.has("proposed") and p_correction.has("applied"):
		return absf(float(p_correction["applied"]) - float(p_correction["proposed"]))
	return absf(float(p_correction.get("magnitude", 0.0)))


static func aggregate(episodes: Array[Dictionary]) -> Dictionary:
	var count := episodes.size()
	var sum := {"distance_gained_m": 0.0, "mean_speed_m_s": 0.0,
		"mean_top_speed_fraction": 0.0, "course_progress_fraction": 0.0,
		"course_progress_gained_fraction": 0.0, "peak_distance_fraction": 0.0,
		"peak_speed_m_s": 0.0,
		"peak_top_speed_fraction": 0.0,
		"route_local_proximity_ticks": 0.0, "route_local_proximity_seconds": 0.0,
		"route_local_proximity_tick_fraction": 0.0, "recovery_count": 0.0,
		"decisions": 0.0, "consumed_ticks": 0.0, "consumed_seconds": 0.0,
		"logical_ticks": 0.0, "safety_interventions": 0.0}
	var finishes := 0
	var truncations := 0
	var errors := 0
	var refusals := 0
	var intervention_episodes := 0
	var uninstrumented_safety_absence_decisions := 0
	var correction_magnitude_sum := 0.0
	var correction_categories := {}
	var proximity_episodes := 0
	var seeds := {}
	var termination_reasons := {}
	for episode in episodes:
		for key in sum:
			sum[key] += float(episode[key])
		finishes += int(bool(episode.get("participant_finished", false)))
		truncations += int(bool(episode.get("bridge_truncated", false)))
		errors += int(not bool(episode.get("ok", false)))
		refusals += int(episode.get("refusals", 0))
		intervention_episodes += int(int(episode.get("safety_interventions", 0)) > 0)
		var instrumentation: Dictionary = episode.get("command_instrumentation", {})
		uninstrumented_safety_absence_decisions += int(instrumentation.get("uninstrumented_safety_absence_decisions", 0))
		correction_magnitude_sum += float(instrumentation.get("correction_magnitude_sum", 0.0))
		for category in instrumentation.get("correction_categories", {}):
			correction_categories[category] = int(correction_categories.get(category, 0)) + int(instrumentation["correction_categories"][category])
		proximity_episodes += int(int(episode.get("route_local_proximity_ticks", 0)) > 0)
		seeds[int(episode["seed"])] = true
		var reason := str(episode.get("termination_reason", ""))
		termination_reasons[reason] = int(termination_reasons.get(reason, 0)) + 1
	var seed_list: Array = seeds.keys()
	seed_list.sort()
	var result := {"episodes": count, "seeds": seed_list,
		"participant_finishes": finishes, "bridge_truncations": truncations,
		"unfinished_not_truncated": count - finishes - truncations - errors,
		"errors": errors, "episode_max_ticks": EPISODE_MAX_TICKS,
		"standard_deadline_seconds": STANDARD_DEADLINE_SECONDS,
		"safety_cap_seconds": SAFETY_CAP_SECONDS,
		"completion_rate": float(finishes) / float(maxi(count, 1)),
		"truncation_rate": float(truncations) / float(maxi(count, 1)),
		"termination_reasons": termination_reasons,
		"route_local_proximity_episodes": proximity_episodes,
		"route_local_proximity_episode_rate": float(proximity_episodes) / float(maxi(count, 1)),
		"refusals": refusals, "safety_intervention_episodes": intervention_episodes,
		"uninstrumented_safety_absence_decisions": uninstrumented_safety_absence_decisions,
		"correction_magnitude_sum": correction_magnitude_sum, "correction_categories": correction_categories,
		"contact_channel": "route_local_proximity_only_not_jolt_collision_count",
		"physical_contact_available": false}
	for key in sum:
		result["mean_" + key] = sum[key] / float(maxi(count, 1))
	result["total_route_local_proximity_ticks"] = sum["route_local_proximity_ticks"]
	result["total_route_local_proximity_seconds"] = sum["route_local_proximity_seconds"]
	return result


static func _error(code: String, detail: String) -> Dictionary:
	return {"ok": false, "error": code, "detail": detail}
