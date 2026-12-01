extends SceneTree
## Direct semantic checks for the M4B.2 synchronous bridge.

const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const Bridge := preload("res://src/learning/race_training_bridge.gd")
const RaceSimulation := preload("res://src/race/race_simulation.gd")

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
	_check(result["termination_reason"] == "all_terminal", "finish reason is committed all_terminal")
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
			(float(final_delayed[neighbor_id]["distance"]) - float(ego.distance_m)) / 70.0)),
			"neighbor gap feature uses distance from the delayed snapshot")
		_check(is_equal_approx(float(final_obs["feature_vector"][29]), Bridge._clip(
			(float(final_delayed[neighbor_id]["speed"]) - float(final_current[bridge.training_id]["speed"])) / 40.0)),
			"neighbor relative-speed feature uses delayed traffic and current ego")
	var frozen: String = bridge.state_digest()
	var frozen_history: Array = bridge._traffic_history.duplicate(true)
	for _index in range(100):
		pass
	_check(bridge.state_digest() == frozen and bridge._traffic_history == frozen_history,
		"traffic history remains frozen while the trainer waits")


func _check(p_condition: bool, p_label: String) -> void:
	checks += 1
	if not p_condition:
		failures += 1
		printerr("LEARNING_BRIDGE_CHECK_FAIL: " + p_label)
	else:
		print("LEARNING_BRIDGE_CHECK_PASS: " + p_label)
