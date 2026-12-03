extends SceneTree
## Headless held-out PPO/BC/Classic comparison and runtime-policy checks.

const Lab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const PolicyScript := preload("res://src/learning/roadstormer_policy.gd")
const Planner := preload("res://src/race/classic_planner.gd")
const DriverCommand := preload("res://src/simulation/driver_command.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")

class SlowValidPolicy extends PolicyScript:
	# Follow the route with Classic while governing forward speed near 3 m/s.
	# Commands remain normalized and non-refusing throughout the episode.
	var predictions := 0

	func predict(observation: Variant, context: Dictionary = {}) -> DriverCommand:
		var classic_context := {"road_width_m": float(observation["raw_inputs"]["14"]),
			"car_width_m": 1.8, "top_speed_m_s": 50.0,
			"usable_half_width_m": float(observation["raw_inputs"]["14"]) * 0.5}
		var classic := Planner.ClassicObservation.from_record(observation, classic_context)
		var plan := Planner.new().plan(classic, Planner.Personality.BALANCED)
		if plan.command == null:
			return _refuse(plan.refusal_label, plan.refusal_detail)
		predictions += 1
		var speed := absf(float(observation["raw_inputs"]["0"]))
		if speed > 3.5:
			return DriverCommand.create(plan.command.steer, 0.0, clampf((speed - 3.0) * 0.1, 0.05, 0.2), 0.0)
		return DriverCommand.create(plan.command.steer, 0.1, 0.0, 0.0)

const SUMMARY_SCHEMA := "roadstorm.learning_eval_lab.summary.v2"
const POLICY_NAMES := ["classic", "ppo", "bc"]

class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual, expected, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func result() -> Dictionary:
		return {"case": name, "pass": failures.is_empty(), "checks": checks,
			"checks_failed": failures.size(), "failures": failures.duplicate(),
			"measurements": measurements.duplicate()}

var cases: Array[Dictionary] = []
var total_checks := 0
var total_failures := 0
var policy_metrics: Dictionary = {}
var episode_rows: Array[Dictionary] = []
var heldout_summary: Dictionary = {}
var actor_summary: Dictionary = {}
var summary_path := ""
var selected_seeds: Array[int] = []
var evaluation_ids: Array[String] = []
var regressions_only := false
var intent_actor_path := ""


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for index in range(args.size()):
		if args[index].begins_with("--summary-out="):
			summary_path = args[index].trim_prefix("--summary-out=")
		elif args[index] == "--summary-out" and index + 1 < args.size():
			summary_path = args[index + 1]
		elif args[index].begins_with("--intent-actor="):
			intent_actor_path = args[index].trim_prefix("--intent-actor=")
		elif args[index] == "--regressions-only":
			regressions_only = true
		elif args[index].begins_with("--seeds="):
			selected_seeds.clear()
			for value in args[index].trim_prefix("--seeds=").split(",", true):
				selected_seeds.append(int(value.strip_edges()))
		else:
			push_error("unknown argument: %s" % args[index])
			quit(2)
			return
	var loaded := Lab.load_heldout()
	if not bool(loaded.get("ok", false)):
		_finish(false, str(loaded.get("detail", "held-out load failed")))
		return
	var scenarios: Dictionary = loaded["scenarios"]
	var available_seeds := {}
	for id in scenarios:
		available_seeds[int(scenarios[id].seed)] = true
	if selected_seeds.is_empty():
		for seed in available_seeds:
			selected_seeds.append(int(seed))
		selected_seeds.sort()
	for seed in selected_seeds:
		if not available_seeds.has(seed):
			_finish(false, "requested evaluation seed is absent from held-out split: %d" % seed)
			return
	var id: String = scenarios.keys()[0]
	for seed in selected_seeds:
		for family in Lab.FAMILIES:
			for difficulty in Lab.DIFFICULTIES:
				for personality in Lab.PERSONALITIES:
					id = "%s/%s/%s/%s" % [seed, family, difficulty, personality]
					if scenarios.has(id):
						evaluation_ids.append(id)
	evaluation_ids.sort()
	heldout_summary = {"rows": loaded["rows"], "scenarios": scenarios.size(),
		"sha256": loaded["sha256"], "manifest": loaded["manifest"],
		"evaluated_scenarios": evaluation_ids.size(), "evaluated_seeds": selected_seeds,
		"episode_max_ticks": Lab.EPISODE_MAX_TICKS,
		"standard_deadline_seconds": Lab.STANDARD_DEADLINE_SECONDS,
		"safety_cap_seconds": Lab.SAFETY_CAP_SECONDS,
		"decision_limit_seconds": Lab.DEMONSTRATION_DECISIONS_PER_EPISODE * 12 / 60.0,
		"full_episode_cap_seconds": Lab.EPISODE_MAX_TICKS / 60.0,
		"subset_reason": "all held-out seeds" if evaluation_ids.size() == scenarios.size() else "explicit --seeds representative subset"}
	_run_contract_case(scenarios)
	_run_arrangement_case(scenarios)
	_run_recovery_case(scenarios)
	_run_safety_case(scenarios)
	if not intent_actor_path.is_empty():
		_run_intent_v2_case(scenarios)
	_run_deadline_case(scenarios)
	if not regressions_only:
		_run_runtime_cases(scenarios)
		_run_replay_case(scenarios)
		_run_policy_cases(scenarios)
	_finish(total_failures == 0, "")


func _run_contract_case(scenarios: Dictionary) -> void:
	var test := Case.new()
	test.name = "heldout_contract"
	test.equal(heldout_summary["rows"], 8100, "held-out transition count")
	test.equal(scenarios.size(), 81, "held-out episode count")
	var evaluation_seeds := {}
	for seed in heldout_summary["manifest"].get("scenario_seeds", []):
		evaluation_seeds[int(seed)] = true
	test.equal(evaluation_seeds.size(), 3, "held-out seed count")
	var metadata: Variant = JSON.parse_string(FileAccess.get_file_as_string(Lab.METADATA_PATH))
	if metadata is Dictionary:
		var groups: Dictionary = metadata.get("manifest", {}).get("groups", {})
		var leak_count := 0
		for id in groups:
			var group: Dictionary = groups[id]
			if str(group.get("split", "")) != "evaluation" and evaluation_seeds.has(int(group.get("scenario_seed", -1))):
				leak_count += 1
		test.equal(leak_count, 0, "held-out seeds leaking into another split")
	else:
		test.check(false, "metadata remains parseable")
	var complete := true
	var initial_steps_valid := true
	var family_counts := {}
	var pair_counts := {}
	for id in scenarios:
		var scenario = scenarios[id]
		complete = complete and scenario.record_count == Lab.DEMONSTRATION_DECISIONS_PER_EPISODE
		initial_steps_valid = initial_steps_valid and int(scenario.first_record["episode_step"]) == 0
		family_counts[scenario.family] = int(family_counts.get(scenario.family, 0)) + 1
		var pair := "%s/%s" % [scenario.difficulty, scenario.personality]
		pair_counts[pair] = int(pair_counts.get(pair, 0)) + 1
	test.check(complete, "every held-out episode has exactly 100 records")
	test.check(initial_steps_valid, "every held-out episode begins at step zero")
	for family in Lab.FAMILIES:
		test.equal(int(family_counts.get(family, 0)), 27, "episode coverage for %s" % family)
	for difficulty in Lab.DIFFICULTIES:
		for personality in Lab.PERSONALITIES:
			test.equal(int(pair_counts.get("%s/%s" % [difficulty, personality], 0)), 9,
				"episode coverage for %s/%s" % [difficulty, personality])
	test.measurements = {"rows": heldout_summary["rows"], "episodes": scenarios.size(),
		"family_counts": family_counts, "difficulty_personality_counts": pair_counts}
	_add_case(test)


func _run_runtime_cases(scenarios: Dictionary) -> void:
	var unloaded := PolicyScript.new()
	var first_id: String = scenarios.keys()[0]
	var observation: Dictionary = scenarios[first_id].first_record["observation"]
	var unloaded_test := Case.new()
	unloaded_test.name = "runtime_unloaded_refusal"
	unloaded_test.check(unloaded.predict(observation) == null, "unloaded policy refuses prediction")
	unloaded_test.check(unloaded.last_error.begins_with("actor_not_loaded:"),
		"unloaded refusal has documented error code")
	_add_case(unloaded_test)
	var specs := [
		{"name": "ppo", "actor": Lab.PPO_ACTOR_PATH, "card": Lab.PPO_MODEL_CARD_PATH},
		{"name": "bc", "actor": Lab.BC_ACTOR_PATH, "card": Lab.BC_MODEL_CARD_PATH},
	]
	for spec in specs:
		var test := Case.new()
		test.name = "runtime_%s_actor" % spec["name"]
		var policy := PolicyScript.new()
		var card_error := Lab.validate_actor_model_card(spec["actor"], spec["card"])
		test.check(card_error.is_empty(), "actor matches model card: %s" % card_error)
		var load_error := policy.load_from_file(spec["actor"])
		test.check(load_error.is_empty(), "actor loads: %s" % load_error)
		test.check(policy.is_loaded(), "actor reports loaded")
		test.equal(policy.actor_checksum().length(), 64, "validated tensor checksum length")
		test.check(policy.predict(null) == null, "null observation is refused without a script error")
		var command := policy.predict(observation)
		test.check(command != null, "valid held-out observation produces a command: %s" % policy.last_error)
		if command != null:
			test.check(command.is_normalized(), "command is normalized")
			test.check(not command.reset_requested and not command.reset_held,
				"actor cannot request reset")
			var repeat := policy.predict(observation)
			test.check(repeat != null, "repeat prediction succeeds")
			if repeat != null:
				test.equal([repeat.steer, repeat.throttle, repeat.brake, repeat.handbrake],
					[command.steer, command.throttle, command.brake, command.handbrake],
					"prediction is deterministic")
		var wrong_count: Dictionary = observation.duplicate(true)
		wrong_count["feature_count"] = 63
		test.check(policy.predict(wrong_count) == null, "wrong feature count is refused")
		var wrong_schema: Dictionary = observation.duplicate(true)
		wrong_schema["schema_version"] = "0.0.0"
		test.check(policy.predict(wrong_schema) == null, "wrong observation schema is refused")
		var nonfinite: Dictionary = observation.duplicate(true)
		var nonfinite_features: Array = nonfinite["feature_vector"].duplicate()
		nonfinite_features[0] = INF
		nonfinite["feature_vector"] = nonfinite_features
		test.check(policy.predict(nonfinite) == null, "nonfinite feature is refused")
		var missing_raw: Dictionary = observation.duplicate(true)
		var raw_inputs: Dictionary = missing_raw["raw_inputs"].duplicate()
		raw_inputs.erase("14")
		missing_raw["raw_inputs"] = raw_inputs
		test.check(policy.predict(missing_raw) == null, "missing bridge raw input is refused")
		var bad_mask: Dictionary = observation.duplicate(true)
		var masks: Dictionary = bad_mask["masks"].duplicate()
		var slots: Array = masks["neighbor_slots"].duplicate()
		slots[0] = 1.0 - float(slots[0])
		masks["neighbor_slots"] = slots
		bad_mask["masks"] = masks
		test.check(policy.predict(bad_mask) == null, "inconsistent neighbor mask is refused")
		var fallback: Dictionary = observation.duplicate(true)
		fallback["fallback"] = {"active": true, "reason": "probe"}
		test.check(policy.predict(fallback) == null, "active observation fallback is refused")
		test.check(policy.last_error.begins_with("invalid_observation:"),
			"invalid observation has documented error code")
		actor_summary[spec["name"]] = {"path": spec["actor"],
			"sha256": Lab.actor_digest(spec["actor"]), "tensor_checksum": policy.actor_checksum(),
			"model_card_sha256": Lab.actor_digest(spec["card"])}
		_add_case(test)


func _run_replay_case(scenarios: Dictionary) -> void:
	var test := Case.new()
	test.name = "heldout_initial_state_replay"
	for id in scenarios:
		var scenario = scenarios[id]
		var made := Lab.make_scenario_bridge(scenario)
		test.check(bool(made.get("ok", false)), "%s builds" % id)
		if not bool(made.get("ok", false)):
			continue
		var bridge: RaceTrainingBridge = made["bridge"]
		_check_gate_alignment(test, bridge, id)
		test.check(Lab.observation_matches(bridge.observation(), scenario.first_record["observation"]),
			"%s initial observation matches committed record" % id)
	_add_case(test)


func _check_gate_alignment(test: Case, bridge: RaceTrainingBridge, label: String) -> void:
	for id in bridge.simulation.cars:
		var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[id]
		var participant := bridge.simulation.state.participant(id)
		var next_gate: CourseProgress.Gate = bridge.simulation.progress.gate(participant.next_gate_index)
		test.check(next_gate == null or float(next_gate.station_s) > runtime.station_m,
			"%s %s next gate is ahead of placed station" % [label, id])
		test.check(is_equal_approx(participant.progress_m, runtime.station_m),
			"%s %s participant progress matches placed station" % [label, id])
		var expected_indices: Array = [0]
		for index in range(1, participant.next_gate_index):
			expected_indices.append(index)
		test.equal(participant.crossed_gate_indices, expected_indices,
			"%s %s accepted history matches next-gate cursor" % [label, id])


func _run_arrangement_case(scenarios: Dictionary) -> void:
	var test := Case.new()
	test.name = "arranged_traffic_first_tick"
	for id in scenarios:
		var scenario = scenarios[id]
		if scenario.seed != 2202:
			continue
		var made := Lab.make_scenario_bridge(scenario)
		test.check(bool(made.get("ok", false)), "%s builds" % id)
		if not bool(made.get("ok", false)):
			continue
		var bridge: RaceTrainingBridge = made["bridge"]
		_check_gate_alignment(test, bridge, id)
		var before := {}
		for car_id in bridge.simulation.cars:
			before[car_id] = float(bridge.simulation.cars[car_id].distance_m)
		var result := bridge.step([0.0, 1.0, 0.0, 0.0])
		test.check(bool(result.get("ok", false)), "%s first decision steps" % id)
		for tick in bridge.simulation.telemetry.slice(-int(result.get("consumed_ticks", 0))):
			for car_id in tick["cars"]:
				test.equal(int(tick["cars"][car_id].get("recovery_count", -1)), 0,
					"%s %s has no first-decision recovery: %s" % [id, car_id, str(tick["cars"][car_id].get("rules", {}).get("shortcut_reason", ""))])
				if car_id != bridge.training_id:
					test.check(float(bridge.simulation.cars[car_id].distance_m) > float(before[car_id]),
						"%s %s does not teleport backwards" % [id, car_id])
	_add_case(test)


func _run_recovery_case(scenarios: Dictionary) -> void:
	var test := Case.new()
	test.name = "genuine_missed_gate_recovery_commit"
	var made := Lab.make_scenario_bridge(scenarios.values()[0])
	test.check(bool(made.get("ok", false)), "recovery fixture builds")
	if bool(made.get("ok", false)):
		var bridge: RaceTrainingBridge = made["bridge"]
		var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
		var participant := bridge.simulation.state.participant(bridge.training_id)
		# Coherent gate history and progress, but genuinely 120 m beyond gate 2.
		runtime.station_m = 320.0
		runtime.distance_m = 320.0
		runtime.car.position_m = Vector2(0.0, 320.0)
		runtime.car.valid_progress_m = 320.0
		participant._progress_m = 320.0
		participant._next_gate_index = 2
		participant._crossed_gates = {0: true, 1: true}
		test.equal(int(bridge.simulation.progress.gate(participant.next_gate_index).station_s), 200,
			"missed-gate probe next gate is at 200 m")
		var first := bridge.step([0.0, 1.0, 0.0, 0.0])
		test.check(bool(first.get("ok", false)), "first recovery decision succeeds")
		test.equal(runtime.recovery_count, 1, "genuine missed gate recovers exactly once")
		test.equal(participant.progress_m, runtime.station_m, "recovery commits participant/runtime station together")
		var anchor_station := 148.0
		var reset_tick: Dictionary = bridge.simulation.telemetry[-int(first["consumed_ticks"])]["cars"][bridge.training_id]
		test.equal(float(reset_tick["station_m"]), anchor_station, "missed gate commits the current fixture anchor without travel")
		test.equal(float(reset_tick["rules"]["reset_anchor_station_s"]), anchor_station, "rules select the anchor before the missed gate")
		test.check(runtime.station_m > anchor_station and runtime.station_m < anchor_station + 1.0,
			"only the following ticks advance within the recovery decision")
		var second := bridge.step([0.0, 1.0, 0.0, 0.0])
		test.check(bool(second.get("ok", false)), "second decision succeeds")
		test.equal(runtime.recovery_count, 1, "second decision does not recover again")
		test.equal(participant.progress_m, runtime.station_m, "normal advancement keeps progress coherent")
		test.check(runtime.distance_m > anchor_station, "car advances after recovery")
		for tick in bridge.simulation.telemetry:
			for id in tick["cars"]:
				test.check(is_equal_approx(float(tick["cars"][id]["progress_m"]), float(tick["cars"][id]["station_m"])),
					"postcondition: participant/runtime progress coherent after tick %d for %s" % [tick["tick"], id])
	_add_case(test)


func _run_safety_case(scenarios: Dictionary) -> void:
	var test := Case.new()
	test.name = "classic_command_instrumentation_execution"
	# Observation semantics changed, so the historical emergency fixture is not
	# assumed to reproduce. Measure the available Classic safety seam directly.
	var id := "2202/slower_lead/racer/balanced"
	if scenarios.has(id):
		var episode := Lab.run_episode(scenarios[id], "classic", null)
		test.check(bool(episode.get("ok", false)), "episode with safety substitution completes: %s" % episode.get("last_refusal", ""))
		test.equal(int(episode.get("refusals", -1)), 0, "executable Classic commands are not refusals")
		var instrumentation: Dictionary = episode.get("command_instrumentation", {})
		test.check(bool(instrumentation.get("safety_layer_available", false)), "Classic safety seam is available")
		test.equal(int(instrumentation.get("proposals", 0)), int(episode.get("decisions", -1)),
			"Classic intent proposals and final commands are counted")
		test.check(instrumentation.has("correction_categories") and instrumentation.has("correction_magnitude_sum"),
			"Classic correction category and magnitude are recorded")
		var corrupted: Array[Dictionary] = [episode.duplicate(true)]
		corrupted[0]["safety_interventions"] = int(episode.get("safety_interventions", 0)) + 999
		test.check(float(Lab.aggregate(corrupted)["mean_safety_interventions"]) > float(Lab.aggregate([episode])["mean_safety_interventions"]),
			"negative Classic intervention counter corruption changes aggregate")
		test.check(int(episode.get("decisions", 0)) > 9,
			"execution continues beyond the first emergency command")
		test.check(bool(episode.get("participant_finished", false)),
			"episode executes substitutions through to completion")
	else:
		test.check(false, "seed-2202 safety regression scenario is present")
	_add_case(test)


func _run_intent_v2_case(scenarios: Dictionary) -> void:
	var test := Case.new()
	test.name = "learned_v2_intent_safety_instrumentation"
	var scenario: Lab.Scenario = scenarios["2202/slower_lead/racer/balanced"]
	var actor_policy := PolicyScript.new()
	var load_error := actor_policy.load_from_file(intent_actor_path)
	test.check(load_error.is_empty(), "real v2 actor loads: %s" % load_error)
	if not load_error.is_empty():
		_add_case(test)
		return
	var episode := Lab.run_episode(scenario, "loaded_intent_actor", actor_policy, 2)
	var instrumentation: Dictionary = episode.get("command_instrumentation", {})
	test.check(bool(instrumentation.get("safety_layer_available", false)), "v2 shared safety is available")
	test.check(int(episode.get("safety_interventions", 0)) > 0, "unsafe learned proposal is counted as an intervention")
	test.check(not instrumentation.get("correction_categories", {}).is_empty(), "v2 correction categories recorded")
	test.check(float(instrumentation.get("correction_magnitude_sum", 0.0)) > 0.0, "v2 correction magnitude recorded")
	test.check(float(episode.get("mean_speed_m_s", 0.0)) > 0.0, "v2 execution telemetry contributes pace samples")
	test.equal(str(episode.get("action_decode_revision", "")), Intent.ACTION_REVISION, "v2 decode revision reported")
	var sample: Dictionary = instrumentation.get("first_instrumentation_sample", {})
	test.check(sample.has("proposed") and sample.has("corrected") and sample.has("final_command"), "v2 records all required stages")
	test.equal(int(sample.get("tick", -1)), 0, "v2 instrumentation records the pre-decision tick")
	var corrected: Dictionary = sample.get("corrected", {})
	test.equal(corrected.get("command", []), sample.get("final_command", []),
		"v2 final instrumentation command matches the executed command")
	test.equal(str(corrected.get("category", "")), str(sample.get("category", "")),
		"v2 category comes from the executed decode")
	test.equal(float(corrected.get("magnitude", -1.0)), float(sample.get("magnitude", -2.0)),
		"v2 magnitude comes from the executed decode")
	var corrupted: Array[Dictionary] = [episode.duplicate(true)]
	corrupted[0]["safety_interventions"] = 0
	test.check(float(Lab.aggregate(corrupted)["mean_safety_interventions"]) < float(Lab.aggregate([episode])["mean_safety_interventions"]),
		"negative v2 counter corruption is observable")
	test.measurements = instrumentation
	_add_case(test)


func _run_deadline_case(scenarios: Dictionary) -> void:
	var test := Case.new()
	test.name = "mechanical_completion_disables_production_deadline"
	var id := "2202/slower_lead/racer/balanced"
	if not scenarios.has(id):
		test.check(false, "slow-policy deadline regression scenario is present")
		_add_case(test)
		return
	var made := Lab.make_scenario_bridge(scenarios[id])
	test.check(bool(made.get("ok", false)), "deadline regression bridge builds")
	if not bool(made.get("ok", false)):
		_add_case(test)
		return
	var bridge: RaceTrainingBridge = made["bridge"]
	var options: Dictionary = bridge.simulation.initial_state()["options"]
	test.equal(float(options["standard_finish_deadline_seconds"]), 1000000000.0,
		"standard finish deadline matches seeded mechanical lab")
	test.check(float(options["standard_finish_deadline_seconds"]) > Lab.EPISODE_MAX_TICKS / 60.0,
		"standard finish deadline is beyond the episode cap")
	test.equal(float(options["safety_cap_seconds"]), 600.0, "safety cap remains enabled")
	test.equal(int(options["max_ticks"]), Lab.EPISODE_MAX_TICKS, "episode cap remains unchanged")
	var policy := SlowValidPolicy.new()
	var episode := Lab.run_episode(scenarios[id], "slow_valid", policy)
	test.check(bool(episode.get("ok", false)), "slow valid policy completes without refusal or error")
	test.check(policy.predictions > 0, "slow valid policy supplies normalized commands")
	test.check(float(episode.get("consumed_seconds", 0.0)) > 120.0,
		"slow valid policy runs beyond the production finish deadline")
	test.check(float(episode.get("consumed_seconds", 0.0)) < Lab.SAFETY_CAP_SECONDS,
		"slow valid policy finishes before the safety cap")
	test.check(bool(episode.get("participant_finished", false)),
		"slow valid policy is not DNFed by the production deadline")
	test.equal(str(episode.get("termination_reason", "")), "participant_finished",
		"slow valid policy termination is participant finish")
	test.equal(int(episode.get("bridge_truncated", -1)), 0, "slow valid policy is not truncated")
	test.equal(int(episode.get("refusals", -1)), 0, "slow valid policy refusal count")
	var instrumentation: Dictionary = episode.get("command_instrumentation", {})
	test.equal(int(instrumentation.get("proposals", 0)), int(episode.get("decisions", -1)),
		"learned proposals are recorded on every decision")
	test.check(not bool(instrumentation.get("safety_layer_available", true)),
		"learned raw-command path explicitly has no safety layer")
	test.equal(int(instrumentation.get("uninstrumented_safety_absence_decisions", -1)), int(episode.get("decisions", -2)),
		"learned safety absence is counted instead of hard-coded zero interventions")
	test.check(instrumentation.has("last_proposed") and instrumentation.has("last_corrected")
		and instrumentation.has("first_instrumentation_sample"), "proposed corrected and final command records exist")
	var corrupted: Array[Dictionary] = [episode.duplicate(true)]
	corrupted[0]["safety_interventions"] = 999
	test.check(int(Lab.aggregate(corrupted)["mean_safety_interventions"]) > int(Lab.aggregate([episode])["mean_safety_interventions"]),
		"negative intervention counter corruption changes aggregate")
	test.measurements = {"scenario": id, "consumed_seconds": episode.get("consumed_seconds"),
		"decisions": episode.get("decisions"), "standard_deadline_seconds": episode.get("standard_deadline_seconds"),
		"safety_cap_seconds": episode.get("safety_cap_seconds"),
		"termination_reason": episode.get("termination_reason"), "participant_status": episode.get("participant_status"),
		"command_instrumentation": instrumentation}
	_add_case(test)


func _run_policy_cases(scenarios: Dictionary) -> void:
	var policies := {"classic": null, "ppo": PolicyScript.new(), "bc": PolicyScript.new()}
	policies["ppo"].load_from_file(Lab.PPO_ACTOR_PATH)
	policies["bc"].load_from_file(Lab.BC_ACTOR_PATH)
	var ids: Array = scenarios.keys()
	ids.sort()
	for policy_name in POLICY_NAMES:
		var test := Case.new()
		test.name = "evaluate_%s" % policy_name
		var episodes: Array[Dictionary] = []
		for id in evaluation_ids:
			var episode := Lab.run_episode(scenarios[id], policy_name, policies[policy_name])
			episodes.append(episode)
			episode_rows.append(episode)
			test.check(bool(episode.get("ok", false)), "%s completes without refusal: %s" % [id, episode.get("error", episode.get("last_refusal", ""))])
			test.check(int(episode.get("decisions", 0)) >= 1 and int(episode.get("decisions", 0)) <= Lab.FULL_EPISODE_DECISION_GUARD,
				"%s decision count stays within bridge cap plus guard" % id)
			test.check(bool(episode.get("participant_finished", false)) or bool(episode.get("bridge_truncated", false)),
				"%s reaches participant finish or bridge truncation" % id)
			test.equal(int(episode.get("consumed_ticks", -1)) > 1200 or bool(episode.get("participant_finished", false)), true,
				"%s exceeds the old 100-decision cap unless finished" % id)
			test.equal(bool(episode.get("guard_exhausted", true)), false, "%s does not hit decision guard" % id)
			test.check(int(episode.get("episode_max_ticks", 0)) == Lab.EPISODE_MAX_TICKS,
				"%s uses full bridge episode cap" % id)
			test.check(float(episode.get("standard_deadline_seconds", 0.0)) > Lab.EPISODE_MAX_TICKS / 60.0,
				"%s disables the production finish deadline" % id)
			test.equal(float(episode.get("safety_cap_seconds", 0.0)), Lab.SAFETY_CAP_SECONDS,
				"%s retains the safety cap" % id)
			test.equal(int(episode.get("refusals", -1)), 0, "%s refusal count" % id)
			var instrumentation: Dictionary = episode.get("command_instrumentation", {})
			test.equal(int(instrumentation.get("proposals", 0)), int(episode.get("decisions", -1)),
				"%s records every proposed command" % id)
			test.check(instrumentation.has("last_proposed") and instrumentation.has("last_corrected"),
				"%s records proposed and corrected command stages" % id)
			if policy_name == "classic":
				test.check(bool(instrumentation.get("safety_layer_available", false)), "%s classic safety seam is available" % id)
			else:
				test.check(not bool(instrumentation.get("safety_layer_available", true)), "%s learned raw path has no safety seam" % id)
				test.equal(int(instrumentation.get("uninstrumented_safety_absence_decisions", -1)), int(episode.get("decisions", -2)),
					"%s absence is counted rather than reported as zero corrections" % id)
			test.check(is_finite(float(episode.get("mean_speed_m_s", INF))), "%s pace is finite" % id)
			test.check(is_finite(float(episode.get("distance_gained_m", INF))), "%s progress is finite" % id)
		var aggregate := Lab.aggregate(episodes)
		aggregate["families"] = {}
		for family in Lab.FAMILIES:
			var family_episodes: Array[Dictionary] = []
			for episode in episodes:
				if episode["family"] == family:
					family_episodes.append(episode)
			aggregate["families"][family] = Lab.aggregate(family_episodes)
		policy_metrics[policy_name] = aggregate
		test.equal(int(aggregate["episodes"]), evaluation_ids.size(), "%s evaluated episode count" % policy_name)
		test.equal(aggregate["seeds"], selected_seeds, "%s exact evaluated seeds" % policy_name)
		test.equal(int(aggregate["participant_finishes"]) + int(aggregate["bridge_truncations"]),
			evaluation_ids.size(), "%s finish/truncate accounting" % policy_name)
		test.equal(int(aggregate["errors"]), 0, "%s episode errors" % policy_name)
		test.equal(int(aggregate["refusals"]), 0, "%s aggregate refusals" % policy_name)
		if policy_name == "classic":
			test.check(float(aggregate.get("mean_safety_interventions", 0.0)) > 0,
				"classic safety interventions are measured rather than hidden")
		else:
			test.equal(int(aggregate.get("uninstrumented_safety_absence_decisions", -1)), int(round(float(aggregate["mean_decisions"]) * evaluation_ids.size())),
				"%s aggregate identifies every uninstrumented learned decision" % policy_name)
			test.check(float(aggregate.get("mean_safety_interventions", -1.0)) == 0.0,
				"%s does not fabricate learned corrections" % policy_name)
		var corrupted: Array[Dictionary] = episodes.duplicate(true)
		corrupted[0]["safety_interventions"] = 999
		var corrupted_aggregate: Dictionary = Lab.aggregate(corrupted)
		test.check(float(corrupted_aggregate.get("mean_safety_interventions", 0.0)) > float(aggregate.get("mean_safety_interventions", 0.0)),
			"%s intervention counter corruption is observable" % policy_name)
		test.check(not bool(aggregate["physical_contact_available"]),
			"%s does not claim physical contact measurement" % policy_name)
		var repeat := Lab.run_episode(scenarios[ids[0]], policy_name, policies[policy_name])
		test.check(bool(repeat.get("ok", false)), "%s deterministic replay succeeds" % policy_name)
		test.equal(str(repeat.get("state_digest", "")), str(episodes[0].get("state_digest", "")),
			"%s deterministic replay state digest" % policy_name)
		test.measurements = aggregate
		_add_case(test)


func _add_case(test: Case) -> void:
	var result := test.result()
	cases.append(result)
	total_checks += int(result["checks"])
	total_failures += int(result["checks_failed"])
	print("LEARNING_EVAL_LAB_CASE ", JSON.stringify({"case": result["case"],
		"checks": result["checks"], "checks_failed": result["checks_failed"],
		"pass": result["pass"]}))


func _finish(validation_passed: bool, fatal_error: String) -> void:
	var passed_cases := 0
	for result in cases:
		if bool(result["pass"]):
			passed_cases += 1
	var summary := {"schema": SUMMARY_SCHEMA,
		"pass": validation_passed and fatal_error.is_empty() and total_failures == 0,
		"cases": cases.size(), "cases_passed": passed_cases, "checks": total_checks,
		"checks_failed": total_failures, "case_results": cases, "heldout": heldout_summary,
		"actors": actor_summary, "policies": policy_metrics, "episodes": episode_rows,
		"scope": "held-out completion, route-local proximity and pace comparison only; not style quality or M4B acceptance",
		"physical_contact_available": false, "m4b_acceptance_claim": false}
	if not fatal_error.is_empty():
		summary["fatal_error"] = fatal_error
	print("LEARNING_EVAL_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", total_checks, " CHECKS_FAILED=", total_failures)
	if not summary_path.is_empty():
		var file := FileAccess.open(summary_path, FileAccess.WRITE)
		if file == null:
			push_error("cannot write summary: %s" % summary_path)
			quit(1)
			return
		file.store_string(JSON.stringify(summary, "  ", true, true))
		file.close()
	quit(0 if bool(summary["pass"]) else 1)
