extends SceneTree
## Direct semantic checks for the M4B.2 synchronous bridge.

const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const Bridge := preload("res://src/learning/race_training_bridge.gd")
const RaceSimulation := preload("res://src/race/race_simulation.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")

class CountingIntent extends Intent:
	var decode_calls := 0

	func decode(observation: Dictionary, action: Array, context_value: Variant = {}) -> Dictionary:
		decode_calls += 1
		return super.decode(observation, action, context_value)


var checks := 0
var failures := 0
var cases := 0


func _init() -> void:
	_run()
	quit(0 if failures == 0 else 1)


func _run() -> void:
	_case_full_tick_budget()
	_case_early_tick_limit()
	_case_finish_terminal()
	_case_reset_complete()
	_case_freeze_and_determinism()
	_case_action_and_errors()
	_case_observation_and_reward()
	_case_delayed_traffic_history()
	_case_temporal_positive_and_negative_controls()
	_case_one_time_recovery_history_clear()
	_case_difficulty_reset()
	_case_intent_single_decode()
	print("LEARNING_BRIDGE_SUMMARY {\"pass\":%s,\"cases\":%d,\"checks\":%d,\"failures\":%d}" % [
		str(failures == 0).to_lower(), cases, checks, failures])


func _case_full_tick_budget() -> void:
	cases += 1
	var made := Fixture.make_bridge()
	_check(bool(made.get("ok", false)), "fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge = made["bridge"]
	var initial: Dictionary = bridge.reset(11)
	_check(int(initial["elapsed_ticks"]) == 0, "reset starts at zero ticks")
	_check(int(bridge.simulation.state.race_ticks) == 0, "reset race clock is zero")
	var result: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
	_check(int(result["consumed_ticks"]) == 12, "nonterminal consumes exactly twelve ticks")
	_check(int(result["elapsed_ticks"]) == 12, "elapsed reports twelve ticks")
	_check(int(result["logical_ticks"]) == 12, "logical clock advanced twelve")
	_check(int(result["episode_steps"]) == 1, "episode step counter is one")
	_check(not result["terminated"] and not result["truncated"], "ordinary step is nonterminal")
	_check(int(result["observation"]["sampled_tick"]) == 12, "observation is post-step")


func _case_early_tick_limit() -> void:
	cases += 1
	var made := Fixture.make_bridge(1000.0, {"max_ticks": 20})
	_check(bool(made.get("ok", false)), "short-cap fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge = made["bridge"]
	bridge.reset(3)
	var first: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
	var second: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
	_check(int(first["consumed_ticks"]) == 12 and not first["truncated"], "first capped step remains full")
	_check(int(second["consumed_ticks"]) == 8, "early step consumes only remaining eight ticks")
	_check(second["truncated"] and second["termination_reason"] == "tick_limit", "cap is truncation not finish")
	_check(int(second["observation"]["sampled_tick"]) == 20, "terminal observation is at ending tick")
	var refused: Dictionary = bridge.step([0.0, 0.0, 0.0, 0.0])
	_check(not refused["ok"] and refused["error"] == "episode_done", "terminal episode refuses further ticks")


func _case_finish_terminal() -> void:
	cases += 1
	var made := Fixture.make_bridge(20.0, {"max_ticks": 1000})
	_check(bool(made.get("ok", false)), "finish fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge = made["bridge"]
	bridge.reset(4)
	var result: Dictionary = {}
	for _index in range(20):
		result = bridge.step([0.0, 1.0, -1.0, -1.0])
		if result["terminated"]:
			break
	_check(result["terminated"] and not result["truncated"], "valid finish terminates without truncation")
	_check(result["termination_reason"] == "participant_finished", "finish terminates for the trainable participant")
	_check(int(result["consumed_ticks"]) <= 12, "finish stops within decision budget")
	_check(float(result["reward_details"]["components"]["valid_finish"]) == 2.0, "valid finish pays bounded bonus")


func _case_reset_complete() -> void:
	cases += 1
	var made := Fixture.make_bridge()
	_check(bool(made.get("ok", false)), "reset fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge = made["bridge"]
	var initial: Dictionary = bridge.reset(19)
	var initial_digest: String = initial["state_digest"]
	for _index in range(4):
		bridge.step([0.2, 0.5, -0.5, -1.0])
	_check(bridge.simulation.telemetry.size() == 48, "pre-reset telemetry has 48 committed ticks")
	var restored: Dictionary = bridge.reset(19)
	_check(restored["state_digest"] == initial_digest, "reset restores complete runtime digest")
	_check(bridge.simulation.telemetry.is_empty(), "reset clears queued telemetry events")
	_check(bridge.simulation.state.race_ticks == 0 and bridge.episode_steps == 0, "reset clears clocks and counters")
	_check(bridge.simulation.rules.decision_for(bridge.training_id) == null, "reset clears rules history")
	_check(bridge.simulation.cars[bridge.training_id].planner.state.last_decision_tick == -1, "reset clears planner history")
	_check(bridge.simulation.cars[bridge.training_id].recovery_count == 0, "reset clears recovery state")
	_check(bridge._traffic_history.size() == 1 and int(bridge._traffic_history[0]["tick"]) == 0,
		"reset reseeds traffic history at true tick zero")
	_check(bridge._traffic_history[0]["snapshot"] == bridge._snapshot_now(), "reset snapshot is the initial runtime state")


func _case_freeze_and_determinism() -> void:
	cases += 1
	var a := Fixture.make_bridge()
	var b := Fixture.make_bridge()
	_check(bool(a.get("ok", false)) and bool(b.get("ok", false)), "determinism fixtures build")
	if not bool(a.get("ok", false)) or not bool(b.get("ok", false)):
		return
	var left = a["bridge"]
	var right = b["bridge"]
	left.reset(123)
	right.reset(123)
	_check(left.state_digest() == right.state_digest(), "seeded initial digests match")
	for action in [[0.0, 1.0, -1.0, -1.0], [0.1, 0.8, -0.8, -1.0], [-0.1, 0.6, -0.6, -1.0]]:
		var x: Dictionary = left.step(action)
		var y: Dictionary = right.step(action)
		_check(x["state_digest"] == y["state_digest"], "repeat action sequence has identical state digest")
		_check(x["observation"] == y["observation"], "repeat action sequence has identical observations")
		_check(float(x["reward"]) == float(y["reward"]), "repeat action sequence has identical reward")
	var frozen: String = left.state_digest()
	for _index in range(100):
		pass
	_check(left.state_digest() == frozen, "state remains frozen while trainer waits")
	_check(left.simulation.state.race_ticks == 36, "waiting consumes no logical ticks")


func _case_action_and_errors() -> void:
	cases += 1
	var made := Fixture.make_bridge()
	_check(bool(made.get("ok", false)), "validation fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge = made["bridge"]
	var ready: Dictionary = bridge.step([0.0, 0.0, 0.0, 0.0])
	_check(ready["ok"] and ready["elapsed_ticks"] == 12, "configured bridge starts ready for reset/step protocol")
	bridge.reset(5)
	var before: String = bridge.state_digest()
	for action in [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 2.0], [0.0, NAN, 0.0, 0.0], [0.0, "x", 0.0, 0.0]]:
		_check(not bridge.step(action)["ok"], "malformed action refuses: %s" % str(action))
	_check(bridge.state_digest() == before, "malformed actions are atomic")
	var bipolar: Dictionary = bridge.step([0.0, -1.0, 1.0, 1.0])
	_check(bipolar["ok"], "bipolar controls accepted")
	var applied: Dictionary = bipolar.get("command", {})
	_check(float(applied.get("throttle", -1.0)) == 0.0 and float(applied.get("brake", 0.0)) == 1.0
		and float(applied.get("handbrake", 0.0)) == 1.0,
		"bipolar controls decode to documented normalized ranges")


func _case_observation_and_reward() -> void:
	cases += 1
	var made := Fixture.make_bridge()
	_check(bool(made.get("ok", false)), "contract fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge = made["bridge"]
	bridge.reset(9)
	var result: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
	var obs: Dictionary = result["observation"]
	_check(obs["schema_version"] == "1.0.0" and obs["observation_layout_revision"] == "ai_shared_v1", "committed observation schema and layout")
	_check(obs["feature_vector"].size() == 64, "observation has 64 features")
	var legal := true
	for value in obs["feature_vector"]:
		legal = legal and is_finite(float(value)) and float(value) >= -1.0 and float(value) <= 1.0
	_check(legal, "all features finite and clipped")
	_check(obs["masks"]["neighbor_slots"].size() == 4, "four neighbor mask slots")
	var road_surface_grip_ok := (
		is_equal_approx(float(obs["feature_vector"][16]), 0.5)
		and is_equal_approx(float(obs["feature_vector"][21]), 0.5)
		and is_equal_approx(float(obs["feature_vector"][26]), 0.5)
	)
	_check(road_surface_grip_ok, "road-ahead surface grip sits at 16/21/26 for 20/50/100 m")
	var neighbor_presence_consistent := true
	for slot in range(4):
		var presence := float(obs["feature_vector"][27 + slot * 6 + 5])
		if float(obs["masks"]["neighbor_slots"][slot]) == 0.0:
			neighbor_presence_consistent = neighbor_presence_consistent and is_equal_approx(presence, 0.0)
		else:
			neighbor_presence_consistent = neighbor_presence_consistent and is_equal_approx(presence, 1.0)
	_check(neighbor_presence_consistent, "neighbor presence features match the masks at every slot")
	_check(int(obs["traffic_age_ticks"]) == int(obs["sampled_tick"]) - int(obs["traffic_snapshot_tick"]), "traffic age arithmetic")
	_check(obs["normalization"]["coefficients_revision"] == "ai_shared_v1_norm", "normalization revision bound")
	_check(obs["raw_inputs"]["4"] == 8.0 * obs["feature_vector"][4], "index-four road-width/2 spike convention is explicit")
	_check(result["reward_revision"] == Bridge.REWARD_REVISION, "reward revision reported")
	_check(absf(float(result["reward"]) - float(result["reward_details"]["total"])) < 1.0e-9, "reward equals logged component sum")
	_check(float(result["reward_details"]["components"]["progress"]) > 0.0, "valid forward progress rewarded")
	_check(result["reward_details"]["components"].keys().size() == 6, "six implemented reward components logged")
	_check(bridge.simulation._logical_ticks() == 12, "observation and reward use the same committed tick")


func _case_delayed_traffic_history() -> void:
	cases += 1
	var made := Fixture.make_bridge()
	_check(bool(made.get("ok", false)), "traffic-history fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge = made["bridge"]
	bridge.reset(29)
	var last_result: Dictionary = {}
	var telemetry_by_tick := {}
	for _index in range(17):
		var result: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
		last_result = result
		_check(bool(result["ok"]), "traffic-history step %d commits" % (_index + 1))
		for tick in bridge.simulation.telemetry:
			telemetry_by_tick[int(tick["tick"])] = tick
		var obs: Dictionary = result["observation"]
		var sampled_tick := int(obs["sampled_tick"])
		var target_tick := int(obs["traffic_snapshot_tick"])
		_check(sampled_tick == 12 * (_index + 1), "traffic-history sampled tick advances")
		_check(target_tick == sampled_tick - int(Bridge.TRAFFIC_AGES["racer"]),
			"traffic-history target retains the declared difficulty age")
		var entry: Dictionary = bridge._snapshot_at(target_tick)
		_check(not entry.is_empty(), "traffic-history lookup resolves target tick %d" % target_tick)
		if entry.is_empty() or not telemetry_by_tick.has(target_tick):
			continue
		var cars: Dictionary = telemetry_by_tick[target_tick]["cars"]
		for id in cars:
			var actual: Dictionary = entry[id]
			var committed: Dictionary = cars[id]
			_check(is_equal_approx(float(actual["distance"]), float(committed["distance_m"])),
				"delayed distance matches telemetry at tick %d for %s" % [target_tick, id])
			_check(is_equal_approx(float(actual["lateral"]), float(committed["lateral_m"])),
				"delayed lateral matches telemetry at tick %d for %s" % [target_tick, id])
			# RaceSimulation telemetry exposes speed magnitude, not its forward
			# and lateral components; compare the recorded velocity magnitude.
			_check(is_equal_approx(Vector2(float(actual["speed"]), float(actual["lateral_speed"])).length(),
				float(committed["speed_m_s"])),
				"delayed velocity magnitude matches telemetry at tick %d for %s" % [target_tick, id])
		_check(bridge._traffic_history.size() == mini(sampled_tick + 1, Bridge.TRAFFIC_HISTORY_TICKS),
			"traffic-history ring retains exactly the bounded tick window")
		_check(int(bridge._traffic_history.front()["tick"]) == maxi(0, sampled_tick - Bridge.TRAFFIC_HISTORY_TICKS + 1),
			"traffic-history ring offset tracks the oldest committed tick")
		var delayed: Dictionary = bridge._snapshot_at(target_tick)
		var current: Dictionary = bridge._snapshot_now()
		_check(delayed != current, "delayed traffic is not the current snapshot at tick %d" % sampled_tick)
		_check(not is_equal_approx(float(delayed[bridge.training_id]["distance"]),
			float(current[bridge.training_id]["distance"])), "delayed and current ego distances differ after ring rollover")
	_check(int(last_result["observation"]["sampled_tick"]) == 204
		and int(last_result["observation"]["traffic_snapshot_tick"]) == 192,
		"traffic-history regression reaches sampled tick 204 and target tick 192")
	_check(bridge._traffic_history.size() == Bridge.TRAFFIC_HISTORY_TICKS,
		"traffic-history regression observes the buffer after rollover")
	var final_obs: Dictionary = last_result["observation"]
	var final_delayed: Dictionary = bridge._snapshot_at(192)
	var final_current: Dictionary = bridge._snapshot_now()
	var ego: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	_check(is_equal_approx(float(final_obs["feature_vector"][55]), Bridge._clip(
		(float(final_current[bridge.training_id]["distance"]) - float(final_delayed[bridge.training_id]["distance"])) / 195.0)),
		"ego traffic-distance feature uses the delayed snapshot distance")
	_check(not final_obs["neighbor_ids"].is_empty(), "final delayed observation has a neighbor")
	if not final_obs["neighbor_ids"].is_empty():
		var neighbor_id: String = final_obs["neighbor_ids"][0]
		_check(is_equal_approx(float(final_obs["feature_vector"][27]), Bridge._clip(
			(float(final_delayed[neighbor_id]["distance"]) - float(final_delayed[bridge.training_id]["distance"])) / 70.0)),
			"neighbor gap feature uses delayed ego and opponent distance")
		_check(is_equal_approx(float(final_obs["feature_vector"][29]), Bridge._clip(
			(float(final_delayed[neighbor_id]["speed"]) - float(final_delayed[bridge.training_id]["speed"])) / 40.0)),
			"neighbor relative-speed feature uses delayed ego and opponent speed")
	var frozen: String = bridge.state_digest()
	var frozen_history: Array = bridge._traffic_history.duplicate(true)
	for _index in range(100):
		pass
	_check(bridge.state_digest() == frozen and bridge._traffic_history == frozen_history,
		"traffic history remains frozen while the trainer waits")


func _case_difficulty_reset() -> void:
	cases += 1
	var made := Fixture.make_bridge()
	if not bool(made.get("ok", false)):
		_check(false, "difficulty fixture builds")
		return
	var bridge = made["bridge"]
	bridge.reset(55, "racer")
	var changed: Dictionary = bridge.reset(55, "expert")
	_check(str(changed.get("scenario_difficulty", "")) == "expert", "same-seed reset applies explicit difficulty")
	_check(str(changed["observation"]["difficulty"]) == "expert", "same-seed difficulty is realized in observation")
	var restored: Dictionary = bridge.reset(55, "expert")
	_check(restored["state_digest"] == changed["state_digest"], "same-seed same-difficulty reset remains deterministic")


func _case_temporal_positive_and_negative_controls() -> void:
	cases += 1
	var made := Fixture.make_bridge()
	if not bool(made.get("ok", false)):
		_check(false, "temporal fixture builds")
		return
	var bridge = made["bridge"]
	bridge.reset(31)
	for _index in range(12):
		bridge.step([0.4, 1.0, -1.0, -1.0])
	var obs: Dictionary = bridge.observation()
	var delayed: Dictionary = bridge._snapshot_at(int(obs["traffic_snapshot_tick"]))
	var current: Dictionary = bridge._snapshot_now()
	_check(not obs["neighbor_ids"].is_empty(), "temporal fixture has a delayed neighbor")
	if obs["neighbor_ids"].is_empty():
		return
	var neighbor: String = obs["neighbor_ids"][0]
	var expected_gap := Bridge._clip((float(delayed[neighbor]["distance"]) - float(delayed[bridge.training_id]["distance"])) / 70.0)
	var expected_lateral := Bridge._clip((float(delayed[neighbor]["lateral"]) - float(delayed[bridge.training_id]["lateral"])) / 10.0)
	var expected_relative := Bridge._clip((float(delayed[neighbor]["speed"]) - float(delayed[bridge.training_id]["speed"])) / 40.0)
	_check(is_equal_approx(float(obs["feature_vector"][27]), expected_gap), "positive delayed ego gap control")
	_check(is_equal_approx(float(obs["feature_vector"][28]), expected_lateral), "positive delayed lateral control")
	_check(is_equal_approx(float(obs["feature_vector"][29]), expected_relative), "positive delayed relative-speed control")
	var stale_gap := Bridge._clip((float(delayed[neighbor]["distance"]) - float(current[bridge.training_id]["distance"])) / 70.0)
	var stale_relative := Bridge._clip((float(delayed[neighbor]["speed"]) - float(current[bridge.training_id]["speed"])) / 40.0)
	_check(not is_equal_approx(stale_gap, expected_gap) and not is_equal_approx(stale_relative, expected_relative),
		"negative old stale/current formulas differ from repaired features")
	var frozen_features: Array = obs["feature_vector"].slice(27, 51)
	bridge.simulation.cars[neighbor].lateral_m += 0.05
	bridge.simulation.cars[neighbor].distance_m += 0.05
	var current_only: Dictionary = bridge.observation()
	_check(current_only["feature_vector"].slice(27, 51) == frozen_features, "negative current-only traffic mutation leaks into neighbors")
	var entry: Dictionary = bridge._snapshot_at(int(obs["traffic_snapshot_tick"]))
	entry[neighbor]["lateral"] += 1.0
	var delayed_changed: Dictionary = bridge.observation()
	_check(delayed_changed["feature_vector"].slice(27, 51) != frozen_features, "positive delayed snapshot mutation changes neighbors")
	var target := int(obs["traffic_snapshot_tick"])
	for record in bridge._traffic_history:
		record["snapshot"][bridge.training_id]["proximity_delta"] = 0
	_check(float(bridge.observation()["feature_vector"][56]) == 0.0, "contact defaults to zero without recent proximity")
	var inside: Dictionary = bridge._snapshot_at(target - 60)
	inside[bridge.training_id]["proximity_delta"] = 1
	_check(float(bridge.observation()["feature_vector"][56]) == 1.0, "positive contact inside delayed two-second window")
	var outside_bridge = Fixture.make_bridge()["bridge"]
	outside_bridge.reset(32)
	for _index in range(12):
		outside_bridge.step([0.0, 1.0, -1.0, -1.0])
	var outside_obs: Dictionary = outside_bridge.observation()
	var outside_target := int(outside_obs["traffic_snapshot_tick"])
	for record in outside_bridge._traffic_history:
		record["snapshot"][outside_bridge.training_id]["proximity_delta"] = 0
	var outside: Dictionary = outside_bridge._snapshot_at(outside_target - 121)
	outside[outside_bridge.training_id]["proximity_delta"] = 1
	_check(float(outside_bridge.observation()["feature_vector"][56]) == 0.0, "negative contact outside delayed two-second window excluded")


func _case_one_time_recovery_history_clear() -> void:
	cases += 1
	var made := Fixture.make_bridge()
	if not bool(made.get("ok", false)):
		_check(false, "history fixture builds")
		return
	var bridge = made["bridge"]
	bridge.reset(41)
	var initial: Dictionary = bridge.observation()
	_check(initial["reset"]["defaults_applied"] == ["history_0.2s", "history_0.6s"]
		and initial["reset"]["post_reset_defaults_applied"] and int(initial["masks"]["history_valid"]) == 0,
		"initial history lists exactly both unavailable fields")
	var first: Dictionary = bridge.step([0.4, 1.0, -1.0, -1.0])
	_check(first["observation"]["reset"]["defaults_applied"] == ["history_0.2s", "history_0.6s"],
		"tick 12 does not backfill unavailable executed history")
	var second: Dictionary = bridge.step([0.4, 1.0, -1.0, -1.0])
	_check(is_equal_approx(float(second["observation"]["feature_vector"][51]), 0.4)
		and second["observation"]["reset"]["defaults_applied"] == ["history_0.6s"]
		and int(second["observation"]["masks"]["history_valid"]) == 0,
		"tick 24 has exact 0.2-second history and only 0.6-second default")
	var third: Dictionary = bridge.step([0.4, 1.0, -1.0, -1.0])
	_check(is_equal_approx(float(third["observation"]["feature_vector"][51]), 0.4)
		and float(third["observation"]["feature_vector"][52]) == 0.0
		and third["observation"]["reset"]["defaults_applied"] == ["history_0.6s"]
		and int(third["observation"]["masks"]["history_valid"]) == 0,
		"tick 36 still lacks exact tick-zero executed history")
	var fourth: Dictionary = bridge.step([0.4, 1.0, -1.0, -1.0])
	_check(is_equal_approx(float(fourth["observation"]["feature_vector"][51]), 0.4)
		and is_equal_approx(float(fourth["observation"]["feature_vector"][52]), 0.4)
		and fourth["observation"]["reset"]["defaults_applied"] == []
		and int(fourth["observation"]["masks"]["history_valid"]) == 1,
		"tick 48 has fresh valid 0.2/0.6-second history")
	# Use an explicit deterministic history ring to isolate exact-tick lookup
	# from spontaneous fixture recoveries during initial traffic commit.
	bridge.simulation.state._race_ticks = 36
	bridge._executed_history.clear()
	for sample in [{"tick": 0, "steer": 1.2}, {"tick": 12, "steer": -0.3},
		{"tick": 24, "steer": 0.5}, {"tick": 36, "steer": 0.8}]:
		bridge._executed_history.append(sample)
	var at_36: Dictionary = bridge.observation()
	_check(is_equal_approx(float(at_36["feature_vector"][51]), 0.5), "tick 36 index 51 uses tick 24 executed target")
	_check(is_equal_approx(float(at_36["feature_vector"][52]), 1.0), "tick 36 index 52 uses tick 0 executed target and clips")
	_check(not is_equal_approx(float(at_36["feature_vector"][51]), float(at_36["feature_vector"][52])),
		"negative current-at-51 behavior differs from tick 24 target")
	var current_target_at_36: float = bridge._executed_steer_at(36)
	_check(is_equal_approx(current_target_at_36, 0.8)
		and not is_equal_approx(current_target_at_36, float(at_36["feature_vector"][51])),
		"negative control reproduces the old current-at-51 formula and rejects it")
	_check(int(at_36["masks"]["history_valid"]) == 1 and at_36["reset"]["defaults_applied"] == []
		and not at_36["reset"]["post_reset_defaults_applied"], "tick 36 has no history defaults")
	bridge.simulation.state._race_ticks = 48
	var at_48: Dictionary = bridge.observation()
	_check(is_equal_approx(float(at_48["feature_vector"][51]), 0.8), "tick 48 index 51 uses tick 36 executed target")
	_check(is_equal_approx(float(at_48["feature_vector"][52]), -0.3), "tick 48 index 52 uses tick 12 executed target")
	bridge.simulation.state._race_ticks = 60
	var at_60: Dictionary = bridge.observation()
	_check(float(at_60["feature_vector"][51]) == 0.0
		and at_60["reset"]["defaults_applied"] == ["history_0.2s"],
		"current target is not reused when the exact 0.2-second sample is absent")
	_check(int(at_60["masks"]["history_valid"]) == 0 and at_60["reset"]["post_reset_defaults_applied"],
		"missing exact history sample invalidates the pair")
	# Keep recovery on a separate committed fixture clock so the synthetic
	# ring mutations above cannot leave planner/rules history behind it.
	bridge = made["bridge"]
	bridge.reset(43)
	bridge.step([0.2, 1.0, -1.0, -1.0])
	bridge.step([0.2, 1.0, -1.0, -1.0])
	bridge.step([0.2, 1.0, -1.0, -1.0])
	bridge.simulation.cars[bridge.training_id].recovery_count = bridge._history_recovery_count + 1
	var recovery: Dictionary = bridge.step([-0.7, 1.0, -1.0, -1.0])
	_check(bridge._executed_history.size() == 1 and float(bridge._executed_history[0]["steer"]) == -0.7,
		"recovery clears old samples once and records fresh execution: size=%d" % bridge._executed_history.size())
	_check(int(recovery["observation"]["reset"]["reset_generation"]) == bridge._history_recovery_count,
		"recovery metadata remains present")
	_check(float(recovery["observation"]["feature_vector"][51]) == 0.0
		and float(recovery["observation"]["feature_vector"][52]) == 0.0
		and recovery["observation"]["reset"]["defaults_applied"] == ["history_0.2s", "history_0.6s"],
		"fresh recovery history defaults both unavailable fields")
	var permanent_zero: Array = recovery["observation"]["feature_vector"].duplicate()
	for index in range(51, 57):
		permanent_zero[index] = 0.0
	bridge.step([-0.7, 1.0, -1.0, -1.0])
	var at_72: Dictionary = bridge.observation()
	_check(is_equal_approx(float(at_72["feature_vector"][51]), -0.7) and float(at_72["feature_vector"][52]) == 0.0,
		"post-recovery exact 0.2-second sample recovers while 0.6-second remains unavailable")
	_check(at_72["reset"]["defaults_applied"] == ["history_0.6s"]
		and at_72["reset"]["post_reset_defaults_applied"] and int(at_72["masks"]["history_valid"]) == 0,
		"post-recovery partial defaults list only 0.6 seconds")
	bridge.step([-0.7, 1.0, -1.0, -1.0])
	var at_84: Dictionary = bridge.observation()
	_check(is_equal_approx(float(at_84["feature_vector"][51]), -0.7)
		and at_84["reset"]["defaults_applied"] == ["history_0.6s"],
		"history recovery does not clear fresh samples again")
	bridge.step([-0.7, 1.0, -1.0, -1.0])
	var repaired: Dictionary = bridge.observation()
	_check(is_equal_approx(float(repaired["feature_vector"][51]), -0.7)
		and is_equal_approx(float(repaired["feature_vector"][52]), -0.7),
		"post-recovery fresh 0.6-second history accumulates at exact tick 84")
	_check(repaired["reset"]["defaults_applied"] == [] and not repaired["reset"]["post_reset_defaults_applied"]
		and int(repaired["masks"]["history_valid"]) == 1, "fresh post-recovery history becomes valid after 0.6 seconds")
	_check(repaired["feature_vector"] != permanent_zero, "negative permanent history erasure differs from repaired observations")


func _case_intent_single_decode() -> void:
	cases += 1
	var made := Fixture.make_bridge()
	_check(bool(made.get("ok", false)), "single-decode fixture builds")
	if not bool(made.get("ok", false)):
		return
	var actual = made["bridge"]
	var reference_made := Fixture.make_bridge()
	var reference = reference_made["bridge"]
	actual.reset(19)
	reference.reset(19)
	actual.action_decode_revision = Intent.ACTION_REVISION
	reference.action_decode_revision = Intent.ACTION_REVISION
	actual.style = "surge"
	reference.style = "surge"
	var decoder := Intent.new()
	var single_counts: Array[int] = []
	actual._intent = CountingIntent.new()
	# Start a pass, then request wait while the minimum hold is active, then
	# renew it. Double decoding consumes that hold in the same decision.
	var actions: Array = [[0.2, 0.8, 0.9, 0.3], [0.2, 0.8, -0.6, 0.3],
		[0.2, 0.8, 0.9, 0.3], [-0.2, 0.8, -0.6, -0.3], [0.2, 0.8, -0.6, 0.3]]
	var expected_rows: Array[Dictionary] = []
	for action in actions:
		var decodes_before := int(actual._intent.decode_calls)
		var result: Dictionary = actual.step_intent(action)
		_check(bool(result.get("ok", false)), "single-decode decision succeeds")
		if not bool(result.get("ok", false)):
			continue
		# GDScript reference: one decode of the pre-decision observation, then
		# execute that exact command through the bridge command seam.
		var decoded: Dictionary = decoder.decode(reference.observation(), action, reference.decode_context())
		_check(bool(decoded.get("ok", false)), "reference single decode succeeds")
		if not bool(decoded.get("ok", false)):
			continue
		var command = decoded["command"]
		# Execute the exact decoded command directly, avoiding raw-channel
		# float round-trip noise in the reference physics comparison.
		var reference_result: Dictionary = reference._step_command(command, command.steer)
		_check(bool(reference_result.get("ok", false)), "reference command executes")
		single_counts.append(actual._intent.decode_calls - decodes_before)
		var telemetry: Dictionary = decoder.telemetry()
		var expected := {"command": telemetry["final_command"],
			"label": telemetry["safety_corrected"].commitment.executed_label,
			"started": telemetry["safety_corrected"].commitment.commit_started_tick,
			"state_label": decoder.planner.state.executed_label,
			"state_started": decoder.planner.state.commit_started_tick,
			"proposed": telemetry["proposed"], "corrected": telemetry["safety_corrected"],
			"category": telemetry["category"], "magnitude": telemetry["magnitude"]}
		expected_rows.append(expected)
		_check(result["executed_command"] == {"steer": expected["command"]["steer"],
			"throttle": expected["command"]["throttle"], "brake": expected["command"]["brake"],
			"handbrake": expected["command"]["handbrake"]}, "executed command is the single-decode reference command")
		_check(result["intent_telemetry"] == telemetry, "execution telemetry is the same decode as the reference")
		_check(result["intent_telemetry"]["safety_corrected"].commitment.executed_label == expected["label"],
			"executed commitment label advances once per decision")
		_check(actual._intent.planner.state.executed_label == expected["state_label"]
			and actual._intent.planner.state.commit_started_tick == expected["state_started"],
			"planner commitment state advances once per decision")
		_check(result["logical_ticks"] == reference_result["logical_ticks"]
			and result["consumed_ticks"] == reference_result["consumed_ticks"],
			"single-decode execution matches reference tick budget")
	_check(expected_rows.size() == actions.size(), "multi-decision reference sequence completed")
	_check(expected_rows.size() > 1 and str(expected_rows[1]["label"]) == "commit_pass"
		and int(expected_rows[1]["started"]) == int(expected_rows[0]["started"]),
		"reference exercises commitment hold across decisions")
	# Negative control: reproduce the old pre-decode + step_intent path and
	# require it to diverge from the single-decode reference sequence.
	var double_made := Fixture.make_bridge()
	var double_bridge = double_made["bridge"]
	double_bridge.reset(19)
	double_bridge.action_decode_revision = Intent.ACTION_REVISION
	double_bridge.style = "surge"
	var old_starts: Array = []
	var old_counts: Array[int] = []
	double_bridge._intent = CountingIntent.new()
	for action in actions:
		var decodes_before := int(double_bridge._intent.decode_calls)
		var decoded: Dictionary = double_bridge._intent.decode(double_bridge.observation(), action, double_bridge.decode_context())
		if not bool(decoded.get("ok", false)):
			break
		var result: Dictionary = double_bridge.step_intent(action)
		if not bool(result.get("ok", false)):
			break
		old_starts.append(result["intent_telemetry"]["safety_corrected"].commitment.commit_started_tick)
		old_counts.append(double_bridge._intent.decode_calls - decodes_before)
	var expected_starts: Array = []
	for row in expected_rows:
		expected_starts.append(row["started"])
	_check(single_counts.size() == actions.size(), "multi-decision single-decode sequence completed")
	for count in single_counts:
		_check(count == 1, "single-decode path invokes decode exactly once per decision")
	_check(old_starts != expected_starts or old_counts != single_counts,
		"negative control: old double-decode sequence fails the exactly-once invariant")
	for index in range(mini(old_counts.size(), actions.size())):
		_check(old_counts[index] == 2, "negative control reproduces two decodes per decision")
	var terminal_decodes := int(actual._intent.decode_calls)
	var terminal_digest: String = actual.state_digest()
	actual.terminal = true
	var terminal_refusal: Dictionary = actual.step_intent(actions[0])
	_check(not bool(terminal_refusal.get("ok", false)) and str(terminal_refusal.get("error", "")) == "episode_done",
		"terminal intent step refuses before decoding")
	_check(int(actual._intent.decode_calls) == terminal_decodes and actual.state_digest() == terminal_digest,
		"terminal intent refusal leaves decoder and simulation unchanged")


func _check(p_condition: bool, p_label: String) -> void:
	checks += 1
	if not p_condition:
		failures += 1
		printerr("LEARNING_BRIDGE_CHECK_FAIL: " + p_label)
	else:
		print("LEARNING_BRIDGE_CHECK_PASS: " + p_label)
