extends SceneTree
## Synthetic detector controls for the preregistered M4B v2 bridge contract.

const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const Bridge := preload("res://src/learning/race_training_bridge.gd")
const Intent := preload("res://src/learning/roadstormer_intent.gd")

var checks := 0
var failures := 0


func _init() -> void:
	_run()
	print("M4B_V2_SUMMARY {\"pass\":%s,\"checks\":%d,\"failures\":%d}" % [str(failures == 0).to_lower(), checks, failures])
	quit(0 if failures == 0 else 1)


func _run() -> void:
	_case_observation()
	_case_recovery_events()
	_case_pass_controls()
	_case_payment_keys()
	_case_no_progress()
	_case_style_windows()
	_case_refusals()
	_case_intent_executed_history()


func _bridge() -> RefCounted:
	var made := Fixture.make_bridge(1000.0, {"observation_layout_revision": "ai_shared_v2"})
	assert(bool(made.get("ok", false)), str(made.get("error", "v2 fixture failed")))
	return made["bridge"]


func _case_observation() -> void:
	var bridge = _bridge()
	bridge.reset(71)
	var obs: Dictionary = bridge.observation()
	_check(obs["observation_layout_revision"] == "ai_shared_v2", "explicit v2 layout")
	_check(obs["normalization"]["coefficients_revision"] == "ai_shared_v2_norm", "v2 normalization revision")
	var runtime = bridge.simulation.cars[bridge.training_id]
	var width := float(bridge.simulation._frame_at(runtime.station_m)["width_m"])
	var corridor := (width - 1.8) * 0.5 - 0.5
	_check(is_equal_approx(float(obs["feature_vector"][4]), Bridge._clip(runtime.lateral_m / corridor)), "index 4 uses legal corridor")
	_check(float(obs["feature_vector"][54]) == 1.0, "index 54 defaults to one before realized attempt")
	_check(float(obs["feature_vector"][55]) == 0.0, "index 55 starts empty")
	bridge.simulation.state._race_ticks = 12
	bridge._traffic_history.clear()
	bridge._traffic_history.append({"tick": 0, "snapshot": {
		bridge.training_id: {"distance": 100.0, "lateral": 0.0},
		"comet.1": {"distance": 110.0, "lateral": -1.0}}})
	bridge._last_attempt_tick = -1
	bridge._note_realized_attempt(-0.2)
	_check(bridge._last_attempt_tick == 12, "realized attempt requires nearest ahead opponent and steer toward it")
	bridge._last_attempt_tick = -1
	bridge._note_realized_attempt(0.2)
	_check(bridge._last_attempt_tick == -1, "steer away from opponent is not a realized attempt")
	bridge._traffic_history[0]["snapshot"]["comet.1"]["distance"] = 130.0
	bridge._note_realized_attempt(0.2)
	_check(bridge._last_attempt_tick == -1, "opponent beyond 25 m is not a realized attempt")
	bridge.simulation.state._race_ticks = 60
	bridge._last_attempt_tick = 30
	_check(is_equal_approx(float(bridge.observation()["feature_vector"][54]), 30.0 / 180.0), "index 54 uses realized attempt age")
	_check(not is_equal_approx(float(bridge.observation()["feature_vector"][54]), Bridge._clip(float(60 - runtime.planner.state.last_decision_tick) / 180.0)), "negative old planner-age formula rejected")
	bridge._distance_window.clear()
	bridge._distance_window.append_array([{"tick": 1, "delta": 10.0}, {"tick": 2, "delta": 20.0}, {"tick": 3, "delta": 5.0}, {"tick": 4, "delta": 30.0}])
	_check(is_equal_approx(float(bridge.observation()["feature_vector"][55]), 35.0 / 195.0), "index 55 sums only valid 180-tick forward deltas")
	var old_formula := Bridge._clip(float(runtime.distance_m) / 195.0)
	_check(not is_equal_approx(float(bridge.observation()["feature_vector"][55]), old_formula), "negative old delayed-window formula rejected")
	# Real reset and recovery clearing controls.
	bridge.reset(72)
	bridge.step([0.2, 1.0, -1.0, -1.0])
	_check(bridge._distance_window.size() >= 12 and float(bridge.observation()["feature_vector"][55]) > 0.0, "index 55 accumulates fresh valid distance")
	bridge._last_attempt_tick = bridge.simulation.state.race_ticks
	bridge.simulation.cars[bridge.training_id].recovery_count += 1
	bridge.step([0.2, 1.0, -1.0, -1.0])
	_check(bridge._last_attempt_tick == -1 and float(bridge.observation()["feature_vector"][54]) == 1.0, "recovery clears realized attempt once")
	_check(bridge._distance_window.size() <= 12, "recovery clears old distance evidence")
	var reset: Dictionary = bridge.reset(72)
	_check(reset["observation"]["feature_vector"][54] == 1.0 and reset["observation"]["feature_vector"][55] == 0.0, "reset clears v2 temporal evidence")
	var v1: RefCounted = Fixture.make_bridge()["bridge"]
	v1.reset(72)
	_check(v1.observation()["observation_layout_revision"] == "ai_shared_v1" and v1.reward_revision == Bridge.REWARD_REVISION, "v1 remains default")
	bridge.reset(73)
	bridge.step([0.2, 1.0, -1.0, -1.0])
	var replay_first: String = bridge.state_digest()
	bridge.reset(73)
	bridge.step([0.2, 1.0, -1.0, -1.0])
	_check(bridge.state_digest() == replay_first, "v2 reset and decision replay is digest deterministic")
	var full_digest: String = bridge.state_digest()
	bridge._traffic_history.clear()
	_check(bridge.state_digest() != full_digest, "v2 digest includes traffic history")
	full_digest = bridge.state_digest()
	bridge._last_recovery_tick += 1
	_check(bridge.state_digest() != full_digest, "v2 digest includes last recovery tick")
	full_digest = bridge.state_digest()
	bridge._recovery_events.append({"episode_id": str(bridge._episode_id), "participant_id": bridge.training_id,
		"recovery_count": 1, "tick": 1, "lap_index": 0, "station_m": 100.0, "route_bin": 1,
		"course_revision": bridge.progress.revision, "difficulty": bridge.simulation.difficulty})
	_check(bridge.state_digest() != full_digest, "v2 digest includes recovery event rows")


func _case_recovery_events() -> void:
	var bridge = _bridge()
	var reset: Dictionary = bridge.reset(71)
	_check(reset["recovery_events"].is_empty(), "reset clears recovery event ledger")
	bridge.simulation.cars[bridge.training_id].recovery_count += 1
	var first: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
	_check(first["recovery_events"].size() == 1, "first recovery emits one cumulative row")
	var row: Dictionary = first["recovery_events"][0]
	var fields := ["episode_id", "participant_id", "recovery_count", "tick", "lap_index",
		"station_m", "route_bin", "course_revision", "difficulty"]
	_check(fields.all(func(field): return row.has(field)), "recovery row has all required fields")
	_check(row["episode_id"] == str(bridge._episode_id) and row["participant_id"] == bridge.training_id,
		"recovery row binds episode and participant")
	_check(row["recovery_count"] == 1 and row["course_revision"] == bridge.progress.revision and
		row["difficulty"] == bridge.simulation.difficulty, "recovery row records count and scenario identity")
	_check(row["tick"] >= 1 and row["tick"] <= first["logical_ticks"] and row["lap_index"] >= 0 and
		float(row["station_m"]) >= 0.0 and float(row["station_m"]) <= float(bridge.progress.lap_length_m) and
		row["route_bin"] == int(floor(float(row["station_m"]) / 100.0)), "recovery row records tick and route position")
	bridge.simulation.cars[bridge.training_id].recovery_count += 1
	var second: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
	_check(second["recovery_events"].size() == 2 and second["recovery_events"][1]["recovery_count"] == 2,
		"second recovery appends one row with incremented count")
	_check(second["recovery_events"][0] == row, "cumulative ledger preserves earlier rows")
	var v1: RefCounted = Fixture.make_bridge()["bridge"]
	v1.reset(71)
	v1.simulation.cars[v1.training_id].recovery_count += 1
	var v1_step: Dictionary = v1.step([0.0, 1.0, -1.0, -1.0])
	_check(v1_step["recovery_events"].is_empty() and v1._recovery_events.is_empty(), "v1 recovery behavior remains unchanged")
	bridge.reset(71)
	_check(bridge._response()["recovery_events"].is_empty(), "reset clears cumulative response ledger")


func _before() -> Dictionary:
	return {"distance": 9.0, "speed": 20.0, "recovery_count": 0, "lap_index": 0,
		"field_distances": {"sparrow.0": 9.0, "comet.1": 10.0},
		"cars": _cars(9.0, 10.0)}


func _cars(p_ego: float, p_other: float) -> Dictionary:
	return {"sparrow.0": {"distance_m": p_ego, "speed_m_s": 20.0, "recovery_count": 0},
		"comet.1": {"distance_m": p_other, "speed_m_s": 18.0, "recovery_count": 0}}


func _pass(p_before: Dictionary, p_ego: float = 11.0, p_other: float = 10.5, p_lap: int = 0) -> Dictionary:
	var cars := _cars(p_ego, p_other)
	cars["sparrow.0"]["lap_index"] = p_lap
	return {"tick": 200, "cars": cars}


func _components(p_result: Dictionary, p_name: String) -> float:
	return float(p_result.get("components", {}).get(p_name, 0.0))


func _case_pass_controls() -> void:
	var bridge = _bridge()
	bridge.reset(81)
	var debug_result: Dictionary = bridge.reward_for_v2([_pass(_before())], _before())
	_check(_components(debug_result, "clean_pass") == 0.5, "genuine continuous pass pays")
	var old_bridge: RefCounted = Fixture.make_bridge()["bridge"]
	old_bridge.reset(81)
	_check(_components(old_bridge.reward_for([_pass(_before())], _before()), "clean_pass") == 0.5, "negative old any-gap crossing still pays")
	for kind in ["ego_recovery", "opponent_recovery", "ego_wrap", "opponent_wrap", "ego_nonfinite", "opponent_nonfinite", "ego_discontinuity", "opponent_discontinuity"]:
		var before := _before()
		var tick := _pass(before)
		match kind:
			"ego_recovery": tick["cars"]["sparrow.0"]["recovery_count"] = 1
			"opponent_recovery": tick["cars"]["comet.1"]["recovery_count"] = 1
			"ego_wrap": tick["cars"]["sparrow.0"]["distance_m"] = 5.0
			"opponent_wrap": tick["cars"]["comet.1"]["distance_m"] = -100.0
			"ego_nonfinite": tick["cars"]["sparrow.0"]["distance_m"] = NAN
			"opponent_nonfinite": tick["cars"]["comet.1"]["distance_m"] = INF
			"ego_discontinuity": tick["cars"]["sparrow.0"]["distance_m"] = 40.0
			"opponent_discontinuity": tick["cars"]["comet.1"]["distance_m"] = -20.0
		_check(_components(bridge.reward_for_v2([tick], before), "clean_pass") == 0.0, "pass excludes " + kind)
	var unavailable: Dictionary = bridge.reward_for_v2([_pass(_before())], _before())
	for name in ["contact", "heavy_contact", "lane_reversal"]:
		_check(_components(unavailable, name) == 0.0, name + " explicitly unavailable zero")
	_check(bridge._paid_passes.size() == 1, "second crossing in same lap does not add key")
	_check(_components(bridge.reward_for_v2([_pass(_before(), 11.0, 10.5, 1)], _before()), "clean_pass") == 0.5, "new ego lap pays again")


func _case_payment_keys() -> void:
	var bridge = _bridge()
	bridge.reset(82)
	var before := _before()
	_check(_components(bridge.reward_for_v2([_pass(before)], before), "clean_pass") == 0.5, "payment key initial pass")
	_check(_components(bridge.reward_for_v2([_pass(before)], before), "clean_pass") == 0.0, "same pair/lap second crossing pays zero")
	bridge._paid_passes.clear()
	_check(_components(bridge.reward_for_v2([_pass(before, 11.0, 10.5, 1)], before), "clean_pass") == 0.5, "same pair new lap pays")
	bridge.reset(82)
	_check(_components(bridge.reward_for_v2([_pass(before)], before), "clean_pass") == 0.5, "reset clears paid keys and repays")
	_check(bridge._paid_surge.is_empty() and bridge._paid_switch.is_empty(), "bonus dictionaries are independent")


func _case_no_progress() -> void:
	var bridge = _bridge()
	bridge.reset(83)
	bridge.simulation.cars[bridge.training_id].car.velocity_m_s = Vector2.ZERO
	for index in range(11):
		bridge.simulation.state._race_ticks = 12 * (index + 1)
		var result: Dictionary = bridge.reward_for_v2([], _before())
		var expected := -0.02 * float(mini(index + 1, 10))
		_check(is_equal_approx(_components(result, "no_progress"), expected), "no-progress cap decision %d" % (index + 1))
	_check(_components(bridge.reward_for_v2([], _before()), "no_progress") == -0.2, "eleventh decision adds zero")
	bridge.simulation.state._race_ticks = 156
	var tick := _pass(_before(), 11.0, 9.0)
	tick["cars"]["sparrow.0"]["distance_m"] = 10.5
	bridge.reward_for_v2([tick], _before())
	bridge.simulation.state._race_ticks = 168
	_check(_components(bridge.reward_for_v2([], _before()), "no_progress") == -0.02, "0.5 m valid progress resets window")
	bridge._no_progress_decisions = 3
	bridge._last_recovery_tick = 180
	bridge.simulation.state._race_ticks = 191
	_check(_components(bridge.reward_for_v2([], _before()), "no_progress") == 0.0, "first 12 post-recovery ticks exempt")
	_check(bridge._no_progress_decisions == 3, "grace preserves existing no-progress charges")
	bridge.simulation.state._race_ticks = 192
	_check(is_equal_approx(_components(bridge.reward_for_v2([], _before()), "no_progress"), -0.08), "post-recovery grace ends at 12 ticks with preserved window")
	bridge.reset(83)
	_check(bridge._no_progress_decisions == 0, "reset clears no-progress window")


func _traffic_fixture() -> RefCounted:
	var bridge = _bridge()
	bridge.reset(84)
	bridge._traffic_history.clear()
	for index in range(200):
		var cars := _cars(100.0 + index * 0.1, 99.0 + index * 0.1)
		var snapshot := {}
		for id in cars:
			snapshot[id] = {"distance": cars[id]["distance_m"], "speed": cars[id]["speed_m_s"],
				"recovery_count": 0, "lap_index": 0, "on_corridor": true,
				"lateral": 0.0, "executed_label": "wait", "commit_started": false, "steer": 0.0}
		snapshot["comet.1"]["distance"] = snapshot["sparrow.0"]["distance"] + 0.1
		snapshot["comet.1"]["lateral"] = -1.0
		snapshot["sparrow.0"]["speed"] = 25.0
		snapshot["sparrow.0"]["steer"] = 0.2 if index >= 164 else -0.2
		if index >= 164:
			snapshot["sparrow.0"]["lateral"] = -0.3 - 1.7 * float(index - 164) / 35.0
		elif index >= 100:
			snapshot["sparrow.0"]["lateral"] = -0.8 + 0.5 * float(index - 100) / 64.0
		bridge._traffic_history.append({"tick": index, "snapshot": snapshot})
	return bridge


func _case_style_windows() -> void:
	var bridge = _bridge()
	bridge.reset(85)
	bridge.style = "surge"
	bridge._traffic_history.clear()
	for index in range(200):
		var snapshot := _snapshot(index)
		bridge._traffic_history.append({"tick": index, "snapshot": snapshot})
	_check(bridge._surge_window_qualifies(200, "comet.1"), "Surge 36-tick pressure threshold")
	for record in bridge._traffic_history.slice(20, 165):
		record["snapshot"]["sparrow.0"]["speed"] = 10.0
	_check(not bridge._surge_window_qualifies(200, "comet.1"), "Surge below pressure threshold refuses")
	bridge.reset(85)
	bridge.style = "switch"
	bridge._traffic_history.clear()
	for index in range(200):
		bridge._traffic_history.append({"tick": index, "snapshot": _snapshot(index)})
	_check(bridge._switch_window_qualifies(200, "comet.1"), "Switch wait/cutback threshold")
	var reverse_bridge := _traffic_fixture()
	for index in range(reverse_bridge._traffic_history.size()):
		reverse_bridge._traffic_history[index]["snapshot"]["sparrow.0"]["steer"] = \
			-0.2 if index >= 164 else 0.2
	_check(reverse_bridge._switch_window_qualifies(200, "comet.1"), "Switch positive-to-negative cutback qualifies")
	for record in bridge._traffic_history.slice(20, 165):
		record["snapshot"]["sparrow.0"]["executed_label"] = "commit_pass"
	_check(not bridge._switch_window_qualifies(200, "comet.1"), "Switch below wait threshold refuses")
	for record in bridge._traffic_history:
		record["snapshot"]["sparrow.0"]["steer"] = 0.0
	_check(not bridge._switch_window_qualifies(200, "comet.1"), "Switch waiting without cutback refuses")
	var pre_crossing := _traffic_fixture()
	for index in range(164, pre_crossing._traffic_history.size()):
		pre_crossing._traffic_history[index]["snapshot"]["sparrow.0"]["lateral"] = -0.3
	_check(not pre_crossing._switch_window_qualifies(200, "comet.1"), "Switch pre-crossing movement alone refuses")
	# A qualifying pass pays each bonus once under its own key.
	for bonus in ["surge", "switch"]:
		bridge.reset(86)
		bridge.style = bonus
		bridge._paid_passes.clear()
		bridge._paid_surge.clear()
		bridge._paid_switch.clear()
		bridge._traffic_history.clear()
		for index in range(200):
			bridge._traffic_history.append({"tick": index, "snapshot": _snapshot(index)})
		var paid: Dictionary = bridge.reward_for_v2([_pass(_before())], _before())
		_check(_components(paid, bonus + "_bonus") == 0.5, bonus + " bonus pays on qualifying pass")
		_check(_components(bridge.reward_for_v2([_pass(_before(), 9.0, 10.0)], _before()), bonus + "_bonus") == 0.0, bonus + " waiting window without pass pays zero")
		var again: Dictionary = bridge.reward_for_v2([_pass(_before())], _before())
		_check(_components(again, bonus + "_bonus") == 0.0 and _components(again, "clean_pass") == 0.0, bonus + " same-lap second pass pays zero")
		bridge._paid_passes.clear()
		bridge._paid_surge.clear()
		bridge._paid_switch.clear()
		var lap: Dictionary = bridge.reward_for_v2([_pass(_before(), 11.0, 10.5, 1)], _before())
		_check(_components(lap, bonus + "_bonus") == 0.5, bonus + " new lap pays again")
		bridge.reset(87)
		bridge._paid_passes.clear()
		bridge._paid_surge.clear()
		bridge._paid_switch.clear()
		bridge._traffic_history.clear()
		for index in range(200):
			bridge._traffic_history.append({"tick": index, "snapshot": _snapshot(index)})
		_check(_components(bridge.reward_for_v2([_pass(_before())], _before()), bonus + "_bonus") == 0.5, bonus + " reset repays")


func _snapshot(p_index: int) -> Dictionary:
	var cars := _cars(100.0 + p_index * 0.1, 99.0 + p_index * 0.1)
	var snapshot := {}
	for id in cars:
		snapshot[id] = {"distance": cars[id]["distance_m"], "speed": cars[id]["speed_m_s"],
			"recovery_count": 0, "lap_index": 0, "on_corridor": true,
			"lateral": 0.0, "executed_label": "wait", "commit_started": false, "steer": 0.0}
	snapshot["comet.1"]["distance"] = snapshot["sparrow.0"]["distance"] + 0.1
	snapshot["comet.1"]["lateral"] = -1.0
	snapshot["sparrow.0"]["speed"] = 25.0
	snapshot["sparrow.0"]["steer"] = 0.2 if p_index >= 164 else -0.2
	if p_index >= 164:
		snapshot["sparrow.0"]["lateral"] = -0.3 - 1.7 * float(p_index - 164) / 35.0
	elif p_index >= 100:
		snapshot["sparrow.0"]["lateral"] = -0.8 + 0.5 * float(p_index - 100) / 64.0
	return snapshot


func _case_refusals() -> void:
	var bridge = _bridge()
	bridge.reset(88)
	_check(bridge.reward_for_v2([], _before(), ["not_a_component"]).get("error") == "unknown_reward_component", "unknown reward component refuses")
	_check(Fixture.make_bridge(1000.0, {"observation_layout_revision": "future"}).get("error") == "unknown_observation_layout", "unknown observation layout refuses")
	_check(Fixture.make_bridge(1000.0, {"observation_layout_revision": "ai_shared_v2", "normalization_revision": "ai_shared_v1_norm"}).get("error") == "inconsistent_revisions", "v2 layout with v1 normalization refuses")
	_check(Fixture.make_bridge(1000.0, {"reward_revision": Bridge.REWARD_REVISION_V2}).get("error") == "inconsistent_revisions", "v1 layout with v2 reward refuses")
	_check(Fixture.make_bridge(1000.0, {"normalization_revision": "future"}).get("error") == "unknown_normalization_revision", "unknown normalization refuses")
	_check(bridge._valid_forward_progress([{"cars": _cars(100.0, 99.0)}], {"distance": 0.0, "recovery_count": 0}) == 0.0, "forward progress excludes teleport above 25 m")
	_check(bridge._valid_forward_progress([{"cars": _cars(25.0, 24.0)}], {"distance": 0.0, "recovery_count": 0}) == 25.0, "forward progress accepts exact 25 m boundary")


func _case_intent_executed_history() -> void:
	var bridge = _bridge()
	bridge.reset(89)
	bridge.style = "surge"
	bridge.action_decode_revision = Intent.ACTION_REVISION
	var result: Dictionary = bridge.step_intent([-1.0, 1.0, 0.0, 0.0])
	_check(bool(result.get("ok", false)), "v2 intent decision succeeds")
	if not bool(result.get("ok", false)):
		return
	var executed := float(result["executed_command"]["steer"])
	_check(is_equal_approx(float(bridge._executed_history.back()["steer"]), executed), "intent history records safety-corrected executed steer")
	_check(is_equal_approx(bridge._executed_steer_at(bridge.simulation.state.race_ticks), executed), "executed history lookup uses corrected steer")
	var raw_refusal: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
	_check(raw_refusal.get("error") == "mixed_action_mode", "raw step refuses inside intent episode")


func _check(p_condition: bool, p_label: String) -> void:
	checks += 1
	if not p_condition:
		failures += 1
		printerr("M4B_V2_CHECK_FAIL: " + p_label)
	else:
		print("M4B_V2_CHECK_PASS: " + p_label)
