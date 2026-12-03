extends SceneTree
## Deterministic M4B v2 matched-window and recovery instrumentation.
## Synthetic fixtures exercise contracts only. They are not learned-actor evidence.
const Tactics := preload("res://tools/learning_pilot/style_tactics.gd")
const Lab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const Planner := preload("res://src/race/classic_planner.gd")
const Simulation := preload("res://src/race/race_simulation.gd")

const WARMUP_TICKS := 120
const MAX_WINDOW_TICKS := 180
const COMMIT_WINDOW_TICKS := 36
const ALONGSIDE_TICKS := 30
const ATTEMPT_PROGRESS_M := 4.5
const POLICIES := ["classic", "surge", "switch"]
const FAMILIES := ["slower_lead", "faster_pursuer", "off_line_recovery"]
const PAIRS := [["classic", "surge"], ["classic", "switch"], ["surge", "switch"]]


class PrefixCapture:
	extends RefCounted
	var episode_id := ""
	var initial_state: Dictionary = {}
	var initial_digest := ""
	var opportunity_tick := -1
	var opportunity_digest := ""
	var executed_prefix: Array = []
	var policy_state: Dictionary = {}

	func capture(p_episode_id: String, p_initial_state: Dictionary, p_initial_digest: String,
			p_tick: int, p_digest: String, p_prefix: Array) -> Array[String]:
		episode_id = p_episode_id
		initial_state = p_initial_state.duplicate(true)
		initial_digest = p_initial_digest
		opportunity_tick = p_tick
		opportunity_digest = p_digest
		executed_prefix = p_prefix.duplicate(true)
		var errors: Array[String] = []
		if episode_id.is_empty() or initial_state.is_empty() or initial_digest.length() != 64:
			errors.append("prefix_initial_state_invalid")
		if opportunity_tick < WARMUP_TICKS or opportunity_digest.length() != 64:
			errors.append("prefix_opportunity_invalid")
		if executed_prefix.is_empty():
			errors.append("prefix_actions_missing")
		return errors


## A tiny full-state deterministic bridge used only to test prefix mechanics.
## Every executed action is retained in state, so a bare reset cannot reproduce
## the opportunity digest and a mutated action refuses reconstruction.
class SyntheticBridge:
	extends RefCounted
	var state: Dictionary = {}
	var initial_state: Dictionary = {}
	var policy := ""
	var family := ""
	var episode_id := ""

	func setup(p_episode_id: String, p_policy: String, p_family: String, p_seed: int) -> void:
		episode_id = p_episode_id
		policy = p_policy
		family = p_family
		state = {"tick": 0, "ego_distance": 100.0, "opponent_distance": 112.0,
			"ego_lateral": 0.0, "opponent_lateral": 1.5,
			"speed": 20.0, "recovery_count": 0, "lap_index": 0, "station": 100.0,
			"off_road_ticks": 0, "commits": 0, "reversals": 0, "passes": 0,
			"history": [], "seed": p_seed, "last_steer": 0.0, "drift_ticks": []}
		initial_state = state.duplicate(true)

	func restore(p_initial: Dictionary) -> void:
		state = p_initial.duplicate(true)

	func step(p_action: Array) -> Dictionary:
		var start_tick := int(state["tick"])
		var steer := float(p_action[0])
		var throttle := float(p_action[1])
		var old_gap := float(state["opponent_distance"]) - float(state["ego_distance"])
		var toward := steer * float(state["opponent_lateral"]) < 0.0 and absf(steer) >= 0.15
		var wait_ticks := 84 if policy == "switch" and family != "faster_pursuer" else 24
		var attempt := toward and start_tick >= WARMUP_TICKS + wait_ticks
		var progress := 0.0
		if attempt:
			progress = 1.3 if policy == "surge" else 0.9
		var new_gap := maxf(0.0, old_gap - progress)
		if old_gap > 0.0 and new_gap <= 0.0:
			state["passes"] += 1
		state["ego_distance"] += 2.4
		state["opponent_distance"] = float(state["ego_distance"]) + new_gap
		state["ego_lateral"] = clampf(float(state["ego_lateral"]) + steer * 0.35, -3.0, 3.0)
		state["tick"] += 12
		state["station"] += 2.4
		state["speed"] = 12.0 + maxf(0.0, throttle) * 10.0
		var commit := absf(steer) >= 0.35 and throttle >= 0.7
		if commit:
			state["commits"] += 1
		if float(state["last_steer"]) * steer < -0.0001:
			state["reversals"] += 1
		state["last_steer"] = steer
		if family == "off_line_recovery" and policy == "surge" and start_tick >= WARMUP_TICKS + 48:
			state["off_road_ticks"] += 12
		var drift := attempt and ((policy == "surge" and start_tick == WARMUP_TICKS)
			or (policy == "switch" and start_tick >= WARMUP_TICKS + 72)
			or (policy == "classic" and start_tick == WARMUP_TICKS + 36))
		if drift:
			state["drift_ticks"].append(start_tick)
		var action_row := {"action": p_action.duplicate(), "executed_steer": steer,
			"executed_label": "attempt" if attempt else "follow",
			"commit_started": commit, "guard_repaired": false}
		state["history"].append(action_row)
		return tick_record(action_row)

	func tick_record(p_action: Dictionary) -> Dictionary:
		return {"tick": int(state["tick"]), "cars": {
			"ego": {"distance_m": state["ego_distance"], "recovery_count": state["recovery_count"],
				"speed_m_s": state["speed"], "station_m": state["station"],
				"lateral_m": state["ego_lateral"], "lap_index": state["lap_index"],
				"on_corridor": int(state["off_road_ticks"]) == 0},
			"opponent": {"distance_m": state["opponent_distance"], "recovery_count": 0,
				"speed_m_s": 18.0, "station_m": float(state["opponent_distance"]),
				"lateral_m": state["opponent_lateral"], "lap_index": 0, "on_corridor": true}},
			"executed": p_action.duplicate()}

	func digest() -> String:
		return Simulation.digest(state)


static func _synthetic_action(p_bridge: SyntheticBridge) -> Array:
	var tick := int(p_bridge.state["tick"])
	if p_bridge.policy == "surge":
		return [0.7, 1.0, -1.0, -1.0]
	if p_bridge.policy == "switch":
		if tick < WARMUP_TICKS + 84:
			return [-0.1, 0.2, -1.0, -1.0]
		return [-0.7, 1.0, -1.0, 0.8]
	if tick < WARMUP_TICKS + 36:
		return [-0.1, 0.2, -1.0, -1.0]
	return [-0.45, 0.8, -1.0, -1.0]


static func _run_synthetic_episode(p_episode_id: String, p_policy: String, p_family: String, p_seed: int) -> Dictionary:
	var bridge := SyntheticBridge.new()
	bridge.setup(p_episode_id, p_policy, p_family, p_seed)
	var initial := bridge.state.duplicate(true)
	var initial_digest := bridge.digest()
	var prefix: Array = []
	var ticks: Array = []
	var capture: PrefixCapture = null
	while int(bridge.state["tick"]) < WARMUP_TICKS + MAX_WINDOW_TICKS:
		if int(bridge.state["tick"]) == WARMUP_TICKS and capture == null:
			var made := PrefixCapture.new()
			var errors := made.capture(p_episode_id, initial, initial_digest, WARMUP_TICKS,
				bridge.digest(), prefix)
			if not errors.is_empty():
				return {"ok": false, "errors": errors}
			capture = made
		var action := _synthetic_action(bridge)
		prefix.append(action.duplicate())
		ticks.append(bridge.step(action))
	return {"ok": true, "capture": capture, "ticks": ticks, "state": bridge.state.duplicate(true)}


static func _replay_synthetic(p_capture: PrefixCapture, p_policy: String, p_family: String,
		p_seed: int, p_mutate_index: int = -1) -> Dictionary:
	var fresh := SyntheticBridge.new()
	fresh.setup(p_capture.episode_id, p_policy, p_family, p_seed)
	fresh.restore(p_capture.initial_state)
	if fresh.digest() != p_capture.initial_digest:
		return {"ok": false, "error": "prefix_initial_digest_mismatch"}
	if fresh.digest() == p_capture.opportunity_digest:
		return {"ok": false, "error": "bare_initial_restore_accepted"}
	for index in range(p_capture.executed_prefix.size()):
		var action: Array = p_capture.executed_prefix[index].duplicate()
		if index == p_mutate_index:
			action[0] = -action[0]
		fresh.step(action)
	if fresh.digest() != p_capture.opportunity_digest:
		return {"ok": false, "error": "prefix_digest_mismatch", "expected": p_capture.opportunity_digest,
			"actual": fresh.digest(), "actual_state": fresh.state.duplicate(true), "expected_state": p_capture.initial_state, "prefix_size": p_capture.executed_prefix.size()}
	return {"ok": true, "bridge": fresh, "state_digest": fresh.digest()}


static func _opportunities(p_ticks: Array) -> Dictionary:
	var candidates: Array = []
	var exclusions := {}
	var active := false
	var start_index := -1
	var active_id := ""
	for index in range(p_ticks.size()):
		var tick: Dictionary = p_ticks[index]
		var valid := _window_tick_valid(tick)
		var in_range := false
		if valid:
			var gap := _ahead_gap(tick)
			in_range = gap >= 0.0 and gap <= 25.0
		if not active and int(tick.get("tick", -1)) >= WARMUP_TICKS and in_range:
			active = true
			start_index = index
			active_id = str(tick["cars"].keys()[0])
		elif active and (not valid or not in_range or int(tick["tick"]) - int(p_ticks[start_index]["tick"]) >= MAX_WINDOW_TICKS):
			var end_index := index + 1
			var reason := _window_exclusion(p_ticks.slice(start_index, end_index))
			if reason.is_empty():
				candidates.append({"start_index": start_index, "end_index": end_index,
					"start_tick": int(p_ticks[start_index]["tick"]), "opponent_id": active_id})
			else:
				exclusions[reason] = int(exclusions.get(reason, 0)) + 1
			active = false
	if active:
		var reason := _window_exclusion(p_ticks.slice(start_index, p_ticks.size()))
		if reason.is_empty():
			candidates.append({"start_index": start_index, "end_index": p_ticks.size(),
				"start_tick": int(p_ticks[start_index]["tick"]), "opponent_id": active_id})
		else:
			exclusions[reason] = int(exclusions.get(reason, 0)) + 1
	return {"valid": candidates, "exclusions": exclusions}


static func _window_tick_valid(p_tick: Dictionary) -> bool:
	var cars: Variant = p_tick.get("cars", {})
	if not (cars is Dictionary) or (cars as Dictionary).size() < 2:
		return false
	for id in cars:
		var car: Variant = cars[id]
		if not (car is Dictionary):
			return false
		for field in ["distance_m", "recovery_count", "speed_m_s", "lateral_m", "station_m", "lap_index"]:
			if not _finite(car.get(field, NAN)):
				return false
	return true


static func _finite(p_value: Variant) -> bool:
	return (p_value is int or p_value is float) and is_finite(float(p_value))


static func _window_exclusion(p_ticks: Array) -> String:
	if p_ticks.is_empty():
		return "empty_window"
	for index in range(p_ticks.size()):
		var tick: Dictionary = p_ticks[index]
		if not _window_tick_valid(tick):
			return "invalid_telemetry"
		var cars: Dictionary = tick["cars"]
		for id in cars:
			if int(cars[id]["recovery_count"]) != 0:
				return "recovery_in_window"
		if index > 0:
			for id in cars:
				var delta := float(cars[id]["distance_m"]) - float(p_ticks[index - 1]["cars"][id]["distance_m"])
				if delta < 0.0 or delta > 25.0:
					return "distance_discontinuity"
	return ""


static func _ahead_gap(p_tick: Dictionary) -> float:
	var cars: Dictionary = p_tick["cars"]
	var ego: Dictionary = cars["ego"]
	var gap := INF
	for id in cars:
		if id == "ego":
			continue
		gap = minf(gap, float(cars[id]["distance_m"]) - float(ego["distance_m"]))
	return gap


static func analyze_window(p_ticks: Array, p_start_tick: int, p_policy: String,
		p_family: String, p_episode_id: String) -> Dictionary:
	var pressure := 0
	var defended_wait := 0
	var alongside := 0
	var relative_progress := 0.0
	var prior_gap := INF
	var clean_pass := false
	var pass_side := "none"
	var unsafe_repaired := false
	var first_commit := -1
	var drift_ticks: Array = []
	var off_road := 0
	var recoveries := 0
	var commits := 0
	var reversals := 0
	var last_steer := 0.0
	for tick in p_ticks:
		var cars: Dictionary = tick["cars"]
		var ego: Dictionary = cars["ego"]
		var gap := _ahead_gap(tick)
		var lateral_gap := INF
		for id in cars:
			if id != "ego":
				lateral_gap = minf(lateral_gap, absf(float(cars[id]["lateral_m"]) - float(ego["lateral_m"])))
		var action: Dictionary = tick.get("executed", {})
		var steer := float(action.get("executed_steer", 0.0))
		var label := str(action.get("executed_label", ""))
		var commit := bool(action.get("commit_started", false))
		var repaired := bool(action.get("guard_repaired", false))
		if gap >= 0.0 and gap <= 25.0:
			pressure += 1
		if gap >= 0.0 and gap <= 25.0 and lateral_gap <= 2.5 and label in ["wait", "follow"] and not commit:
			defended_wait += 1
		if lateral_gap <= 2.5:
			alongside += 1
		if is_finite(prior_gap) and gap < prior_gap:
			relative_progress += prior_gap - gap
		if is_finite(prior_gap) and prior_gap > 0.0 and gap <= 0.0:
			clean_pass = true
			for id in cars:
				if id != "ego":
					pass_side = "left" if float(ego["lateral_m"]) < float(cars[id]["lateral_m"]) else "right"
		if steer * last_steer < -0.0001:
			reversals += 1
		last_steer = steer
		if repaired:
			unsafe_repaired = true
		if commit and not repaired:
			commits += 1
			if first_commit < 0:
				first_commit = int(tick["tick"])
		if bool(ego.get("on_corridor", true)) == false:
			off_road += 1
		recoveries += int(ego["recovery_count"])
		if action.has("drift_entry") and bool(action["drift_entry"]):
			drift_ticks.append(int(tick["tick"]))
		prior_gap = gap
	var attempt := not unsafe_repaired and (relative_progress >= ATTEMPT_PROGRESS_M or alongside >= ALONGSIDE_TICKS)
	var commit_timing := "wait"
	if first_commit >= 0:
		commit_timing = "commit_0.6s" if first_commit - p_start_tick <= COMMIT_WINDOW_TICKS else "late_commit"
	var drift_timing := "none"
	if not drift_ticks.is_empty():
		var first_drift := int(drift_ticks[0])
		drift_timing = "early" if first_drift < p_start_tick else ("on_time" if first_drift - p_start_tick <= COMMIT_WINDOW_TICKS else "late")
	var safe_cutback := clean_pass and defended_wait >= 36 and reversals > 0 and recoveries == 0 and off_road == 0
	return {"episode_id": p_episode_id, "policy": p_policy, "family": p_family,
		"start_tick": p_start_tick, "end_tick": int(p_ticks.back()["tick"]),
		"follow_attempt": "attempt" if attempt else "follow", "pass_side": pass_side,
		"clean_pass": clean_pass, "commit_timing": commit_timing, "drift_entry": drift_timing,
		"pressure_ticks": pressure, "defended_wait_ticks": defended_wait,
		"safe_cutback_pass": safe_cutback, "recovery_count": recoveries,
		"off_road_ticks": off_road, "commit_decisions": commits, "lane_reversals": reversals,
		"relative_progress_m": relative_progress, "alongside_ticks": alongside,
		"guard_repaired_unsafe": unsafe_repaired}


static func meaningful_difference(p_left: Dictionary, p_right: Dictionary) -> bool:
	if bool(p_left.get("guard_repaired_unsafe", false)) or bool(p_right.get("guard_repaired_unsafe", false)):
		return false
	for field in ["follow_attempt", "pass_side", "commit_timing", "drift_entry"]:
		if str(p_left.get(field, "")) != str(p_right.get(field, "")):
			return true
	return false


static func pair_metric(p_left: String, p_right: String, p_rows: Array) -> Dictionary:
	var matched := 0
	var differences := 0
	var families := {}
	for raw in p_rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if str(row.get("left_policy", "")) != p_left or str(row.get("right_policy", "")) != p_right:
			continue
		matched += 1
		families[str(row.get("family", ""))] = true
		if meaningful_difference(row["left"], row["right"]):
			differences += 1
	return {"left_policy": p_left, "right_policy": p_right, "families": families.keys(),
		"minimum_valid_windows": 50, "minimum_met": matched >= 50 and families.size() == 3,
		"meaningful_differences": Tactics.wilson_95(differences, matched)}


static func policy_summary(p_policy: String, p_rows: Array) -> Dictionary:
	var windows := 0
	var pressure_windows := 0
	var pressure_passes := 0
	var attempt_windows := 0
	var clean_passes := 0
	var defended_windows := 0
	var safe_cutbacks := 0
	var wait_ticks := 0
	var recoveries := 0
	var off_road := 0
	var commits := 0
	var reversals := 0
	for raw in p_rows:
		if not (raw is Dictionary) or str(raw.get("policy", "")) != p_policy:
			continue
		windows += 1
		pressure_windows += int(int(raw["pressure_ticks"]) >= 36)
		pressure_passes += int(int(raw["pressure_ticks"]) >= 36 and bool(raw["clean_pass"]))
		attempt_windows += int(str(raw["follow_attempt"]) == "attempt")
		clean_passes += int(bool(raw["clean_pass"]))
		defended_windows += int(int(raw["defended_wait_ticks"]) >= 36)
		safe_cutbacks += int(bool(raw["safe_cutback_pass"]))
		wait_ticks += int(raw["defended_wait_ticks"])
		recoveries += int(raw["recovery_count"])
		off_road += int(raw["off_road_ticks"])
		commits += int(raw["commit_decisions"])
		reversals += int(raw["lane_reversals"])
	return {"policy": p_policy, "windows": windows,
		"pressure_to_pass": Tactics.wilson_95(pressure_passes, pressure_windows),
		"clean_pass_success": Tactics.wilson_95(clean_passes, attempt_windows),
		"safe_cutback_pass": Tactics.wilson_95(safe_cutbacks, defended_windows),
		"defended_wait_seconds": float(wait_ticks) / 60.0,
		"recovery_count": recoveries, "off_road_ticks": off_road,
		"commit_decisions": commits, "lane_reversals": reversals}


static func style_gates(p_pairs: Array, p_summaries: Dictionary, p_pace_ratios: Dictionary,
		p_real_actor_evidence: bool, p_blinded_reviews_passed: bool) -> Dictionary:
	var reasons: Array[String] = []
	if not p_real_actor_evidence:
		reasons.append("learned_actor_evidence_absent")
	if not p_blinded_reviews_passed:
		reasons.append("blinded_reviews_absent")
	if not p_real_actor_evidence:
		return {"status": "deferred", "pass": false, "reasons": reasons, "pace_ratios": p_pace_ratios,
			"real_actor_evidence": false, "blinded_reviews_passed": p_blinded_reviews_passed}
	# Absent, duplicated or malformed evidence fails closed before any threshold.
	reasons.append_array(_pair_set_failures(p_pairs))
	var summary_failures: Array[String] = []
	for style in ["surge", "switch"]:
		summary_failures.append_array(_summary_failures(style, p_summaries))
	reasons.append_array(summary_failures)
	if summary_failures.is_empty():
		# Compare per-window rates and Wilson estimates, never raw totals: the
		# two styles may contribute different numbers of valid windows.
		var surge: Dictionary = p_summaries["surge"]
		var switch_style: Dictionary = p_summaries["switch"]
		if _estimate(surge["pressure_to_pass"]) <= _estimate(switch_style["pressure_to_pass"]):
			reasons.append("surge_pressure_pass_advantage_absent")
		if _estimate(surge["clean_pass_success"]) <= _estimate(switch_style["clean_pass_success"]):
			reasons.append("surge_clean_pass_advantage_absent")
		for field in ["recovery_count", "off_road_ticks"]:
			if _per_window(surge, field) > _per_window(switch_style, field):
				reasons.append("surge_%s_worse_than_switch" % field)
		if _per_window(switch_style, "defended_wait_seconds") <= _per_window(surge, "defended_wait_seconds"):
			reasons.append("switch_wait_advantage_absent")
		if _estimate(switch_style["safe_cutback_pass"]) <= _estimate(surge["safe_cutback_pass"]):
			reasons.append("switch_cutback_advantage_absent")
		if _per_window(switch_style, "recovery_count") > _per_window(surge, "recovery_count"):
			reasons.append("switch_recovery_count_worse")
		for field in ["commit_decisions", "lane_reversals"]:
			if _per_window(switch_style, field) > _per_window(surge, field):
				reasons.append("switch_%s_worse" % field)
	for style in ["surge", "switch"]:
		var ratio: Variant = p_pace_ratios.get(style, NAN)
		if not _finite(ratio) or float(ratio) < 0.90 or float(ratio) > 1.10:
			reasons.append("pace_outside_0.90_1.10:%s" % style)
	return {"status": "deferred" if not p_blinded_reviews_passed else ("pass" if reasons.is_empty() else "fail"),
		"pass": reasons.is_empty() and p_real_actor_evidence and p_blinded_reviews_passed,
		"reasons": reasons, "pace_ratios": p_pace_ratios,
		"real_actor_evidence": p_real_actor_evidence, "blinded_reviews_passed": p_blinded_reviews_passed}


## Exactly the three preregistered pairs, each once, each with recomputable
## Wilson counts, at least 50 valid windows and all three pilot families.
static func _pair_set_failures(p_pairs: Array) -> Array[String]:
	var reasons: Array[String] = []
	var seen := {}
	for raw in p_pairs:
		if not (raw is Dictionary):
			reasons.append("pair_set_invalid")
			continue
		var pair: Dictionary = raw
		var name := "%s-%s" % [str(pair.get("left_policy", "")), str(pair.get("right_policy", ""))]
		if seen.has(name):
			reasons.append("pair_set_invalid")
		seen[name] = pair
	var expected := {}
	for names in PAIRS:
		expected["%s-%s" % [names[0], names[1]]] = true
	if p_pairs.size() != PAIRS.size() or seen.size() != PAIRS.size() or seen.keys().any(func(name): return not expected.has(name)):
		reasons.append("pair_set_invalid")
	for name in expected:
		if not seen.has(name):
			continue
		var pair: Dictionary = seen[name]
		var counts: Variant = pair.get("meaningful_differences")
		if not _wilson_counts_valid(counts):
			reasons.append("pair_counts_invalid:%s" % name)
			continue
		var windows := int(counts["denominator"])
		var families: Variant = pair.get("families", [])
		var family_set := {}
		if families is Array:
			for family in families:
				family_set[str(family)] = true
		var covered := family_set.size() == FAMILIES.size() and FAMILIES.all(func(family): return family_set.has(family))
		var minimum_met := windows >= 50 and covered
		if not (pair.get("minimum_met") is bool) or bool(pair["minimum_met"]) != minimum_met:
			reasons.append("pair_counts_invalid:%s" % name)
		if windows < 50:
			reasons.append("insufficient_matched_windows:%s" % name)
		if not covered:
			reasons.append("family_coverage_incomplete:%s" % name)
		if windows > 0 and float(counts["numerator"]) / float(windows) < 0.25:
			reasons.append("meaningful_difference_below_25_percent:%s" % name)
	return reasons


static func _summary_failures(p_style: String, p_summaries: Dictionary) -> Array[String]:
	var raw: Variant = p_summaries.get(p_style)
	if not (raw is Dictionary):
		return ["style_summary_missing:%s" % p_style]
	var summary: Dictionary = raw
	var reasons: Array[String] = []
	if str(summary.get("policy", "")) != p_style:
		reasons.append("style_summary_identity:%s" % p_style)
	if not _count_valid(summary.get("windows")) or int(summary["windows"]) <= 0:
		reasons.append("style_summary_windows_invalid:%s" % p_style)
	for field in ["pressure_to_pass", "clean_pass_success", "safe_cutback_pass"]:
		if not _wilson_counts_valid(summary.get(field)) or int(summary[field]["denominator"]) <= 0:
			reasons.append("style_summary_rate_invalid:%s:%s" % [p_style, field])
	for field in ["recovery_count", "off_road_ticks", "commit_decisions", "lane_reversals"]:
		if not _count_valid(summary.get(field)):
			reasons.append("style_summary_count_invalid:%s:%s" % [p_style, field])
	var wait: Variant = summary.get("defended_wait_seconds")
	if not _finite(wait) or float(wait) < 0.0:
		reasons.append("style_summary_count_invalid:%s:defended_wait_seconds" % p_style)
	return reasons


static func _count_valid(p_value: Variant) -> bool:
	return _finite(p_value) and float(p_value) >= 0.0 and float(p_value) == floorf(float(p_value))


## A Wilson record is valid only when its estimate is recomputable from integer
## counts. An absent estimate is valid only for a zero denominator.
static func _wilson_counts_valid(p_value: Variant) -> bool:
	if not (p_value is Dictionary):
		return false
	var numerator: Variant = p_value.get("numerator")
	var denominator: Variant = p_value.get("denominator")
	if not _count_valid(numerator) or not _count_valid(denominator) or float(numerator) > float(denominator):
		return false
	var estimate: Variant = p_value.get("estimate")
	if float(denominator) == 0.0:
		return typeof(estimate) == TYPE_NIL
	return _finite(estimate) and absf(float(estimate) - float(numerator) / float(denominator)) <= 1.0e-9


static func _per_window(p_summary: Dictionary, p_field: String) -> float:
	return float(p_summary[p_field]) / float(p_summary["windows"])


static func validate_finish(p_summary: Dictionary) -> Array[String]:
	if bool(p_summary.get("participant_finished", false)) and (not bool(p_summary.get("finish_valid", false)) or int(p_summary.get("finish_tick", -1)) < 0):
		return ["finish_counter_invalid"]
	return []


static func validate_recovery_counter(p_summary: Dictionary, p_rows: Array) -> Array[String]:
	if int(p_summary.get("recovery_count", -1)) != p_rows.size():
		return ["recovery_counter_mismatch"]
	return []


static func validate_pass_counter(p_summary: Dictionary, p_windows: Array) -> Array[String]:
	var clean_passes := 0
	for raw in p_windows:
		if raw is Dictionary and bool(raw.get("clean_pass", false)):
			clean_passes += 1
	if int(p_summary.get("realized_passes", -1)) != clean_passes:
		return ["pass_counter_mismatch"]
	return []


static func validate_intervention_counter(p_summary: Dictionary) -> Array[String]:
	var interventions := int(p_summary.get("safety_interventions", -1))
	if interventions < 0 or interventions > int(p_summary.get("decisions", -1)):
		return ["intervention_counter_invalid"]
	return []


static func validate_window_accounting(p_summary: Dictionary) -> Array[String]:
	var candidates := int(p_summary.get("candidates", -1))
	var valid := int(p_summary.get("valid", -1))
	var excluded := int(p_summary.get("excluded", -1))
	if candidates < 0 or valid < 0 or excluded < 0 or valid + excluded != candidates:
		return ["window_counter_invalid"]
	return []


static func _estimate(p_interval: Dictionary) -> float:
	var value: Variant = p_interval.get("estimate", null)
	return float(value) if value != null else -1.0


static func synthetic_fixture() -> Dictionary:
	var rows: Array = []
	var captures: Array = []
	var exclusion_total := 0
	var exclusion_reasons := {}
	var candidate_count := 0
	var episode_index := 0
	for family in FAMILIES:
		for index in range(17):
			var episode_id := "synthetic/%s/%02d" % [family, index]
			var episode := _run_synthetic_episode(episode_id, "classic", family, 7000 + episode_index)
			if not bool(episode.get("ok", false)):
				return {"ok": false, "error": "synthetic_capture_failed", "details": episode}
			var capture: PrefixCapture = episode["capture"]
			captures.append(capture)
			var opportunities := _opportunities(episode["ticks"])
			exclusion_total += int(opportunities["exclusions"].values().reduce(func(sum, value): return sum + int(value), 0))
			for policy in POLICIES:
				var replay := _replay_synthetic(capture, policy, family, 7000 + episode_index)
				if not bool(replay.get("ok", false)):
					return {"ok": false, "error": str(replay["error"]), "details": replay}
				var bridge: SyntheticBridge = replay["bridge"]
				var window_ticks: Array = []
				while int(bridge.state["tick"]) < WARMUP_TICKS + MAX_WINDOW_TICKS:
					var action := _synthetic_action(bridge)
					var record := bridge.step(action)
					record["executed"]["drift_entry"] = (int(bridge.state["tick"]) - 12) in bridge.state["drift_ticks"]
					window_ticks.append(record)
				var reconstructed := _opportunities(window_ticks)
				candidate_count += 1
				for reason in reconstructed["exclusions"]:
					exclusion_reasons[reason] = int(exclusion_reasons.get(reason, 0)) + int(reconstructed["exclusions"][reason])
					exclusion_total += int(reconstructed["exclusions"][reason])
				if reconstructed["valid"].size() != 1:
					return {"ok": false, "error": "reconstructed_window_not_valid", "episode_id": episode_id,
						"policy": policy, "exclusions": reconstructed["exclusions"]}
				var analysis := analyze_window(window_ticks, WARMUP_TICKS, policy, family, episode_id)
				rows.append(analysis)
			episode_index += 1
	var pairs: Array = []
	for pair in PAIRS:
		var matched_rows: Array = []
		for left_index in range(0, rows.size(), 3):
			var by_policy := {"classic": rows[left_index], "surge": rows[left_index + 1], "switch": rows[left_index + 2]}
			var left: Dictionary = by_policy[pair[0]]
			var right: Dictionary = by_policy[pair[1]]
			matched_rows.append({"left_policy": left["policy"], "right_policy": right["policy"],
				"family": left["family"], "left": left, "right": right})
		pairs.append(pair_metric(pair[0], pair[1], matched_rows))
	var summaries := {}
	for policy in POLICIES:
		summaries[policy] = policy_summary(policy, rows)
	return {"ok": true, "synthetic_only": true, "episode_count": captures.size(),
		"window_count": rows.size(), "candidate_count": candidate_count,
		"exclusion_count": exclusion_total, "exclusion_reasons": exclusion_reasons,
		"prefix_replays": captures.size() * POLICIES.size(), "rows": rows,
		"pairs": pairs, "summaries": summaries,
		"style_gates": style_gates(pairs, summaries, {"surge": 1.0, "switch": 1.0}, false, false)}


static func _planner_state(p_planner: Planner) -> Dictionary:
	return {"reset_generation": p_planner.state.reset_generation,
		"history_valid": p_planner.state.history_valid,
		"post_reset_defaults_applied": p_planner.state.post_reset_defaults_applied,
		"executed_drift_preference": p_planner.state.executed_drift_preference,
		"executed_label": p_planner.state.executed_label,
		"commit_started_tick": p_planner.state.commit_started_tick,
		"interrupted": p_planner.state.interrupted,
		"interruption_reason": p_planner.state.interruption_reason,
		"pass_opportunity_decisions": p_planner.state.pass_opportunity_decisions,
		"last_decision_tick": p_planner.state.last_decision_tick,
		"previous_pass_side": p_planner.state.previous_pass_side}


static func _restore_planner_state(p_planner: Planner, p_state: Dictionary) -> void:
	p_planner.state.reset_generation = int(p_state.get("reset_generation", 0))
	p_planner.state.history_valid = bool(p_state.get("history_valid", true))
	p_planner.state.post_reset_defaults_applied = bool(p_state.get("post_reset_defaults_applied", false))
	p_planner.state.executed_drift_preference = str(p_state.get("executed_drift_preference", "grip"))
	p_planner.state.executed_label = str(p_state.get("executed_label", "wait"))
	p_planner.state.commit_started_tick = int(p_state.get("commit_started_tick", -1))
	p_planner.state.interrupted = bool(p_state.get("interrupted", false))
	p_planner.state.interruption_reason = str(p_state.get("interruption_reason", ""))
	p_planner.state.pass_opportunity_decisions = int(p_state.get("pass_opportunity_decisions", 0))
	p_planner.state.last_decision_tick = int(p_state.get("last_decision_tick", -1))
	p_planner.state.previous_pass_side = int(p_state.get("previous_pass_side", 0))


static func _classic_command(p_bridge: RaceTrainingBridge, p_planner: Planner) -> Dictionary:
	var observation: Dictionary = p_bridge.observation()
	var top_speed := float(p_bridge.tuning_by_id[p_bridge.training_id].acceleration_curve.back().speed_m_s)
	var context := {"road_width_m": float(observation["raw_inputs"]["14"]), "car_width_m": 1.8,
		"top_speed_m_s": top_speed, "usable_half_width_m": float(observation["raw_inputs"]["14"]) * 0.5}
	var plan := p_planner.plan(Planner.ClassicObservation.from_record(observation, context), Planner.Personality.BALANCED)
	if plan.command == null:
		return {"ok": false, "error": plan.refusal_label}
	return {"ok": true, "action": Lab.command_to_action(plan.command), "interventions": int(plan.refusal_label != "none")}


static func classic_prefix_probe(p_seed: int) -> Dictionary:
	if p_seed >= 9907 and p_seed <= 10869:
		return {"ok": false, "error": "holdout_seed_refused"}
	var scenario := Lab.Scenario.new()
	scenario.seed = p_seed
	scenario.family = "slower_lead"
	scenario.difficulty = "racer"
	scenario.personality = "balanced"
	scenario.id = "private/%d/slower_lead/racer/balanced" % p_seed
	var made := Lab.make_scenario_bridge(scenario)
	if not bool(made.get("ok", false)):
		return {"ok": false, "error": "classic_bridge_build_failed", "details": made}
	var bridge: RaceTrainingBridge = made["bridge"]
	var initial := bridge.initial_capture.duplicate(true)
	var initial_digest := bridge.state_digest()
	var planner := Planner.new()
	var prefix: Array = []
	var capture: PrefixCapture = null
	var decisions := 0
	var recovery_rows: Array[Dictionary] = []
	var recovery_ledger := Tactics.RecoveryEventLedger.new()
	var all_ticks: Array = []
	while not bridge.terminal and decisions < 80:
		if int(bridge.simulation.state.race_ticks) >= WARMUP_TICKS:
			var gap := INF
			var ego: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
			for id in bridge.simulation.cars:
				if id != bridge.training_id:
					gap = minf(gap, float(bridge.simulation.cars[id].distance_m) - float(ego.distance_m))
			if gap >= 0.0 and gap <= 25.0 and capture == null:
				var candidate := PrefixCapture.new()
				var errors := candidate.capture(scenario.id, initial, initial_digest,
					int(bridge.simulation.state.race_ticks), bridge.state_digest(), prefix)
				if not errors.is_empty():
					return {"ok": false, "error": "classic_prefix_capture_invalid", "details": errors}
				capture = candidate
				candidate.policy_state = _planner_state(planner)
				break
		var command := _classic_command(bridge, planner)
		if not bool(command.get("ok", false)):
			return {"ok": false, "error": str(command["error"])}
		prefix.append(command["action"])
		var before := bridge.simulation.telemetry.size()
		var result := bridge.step(command["action"])
		if not bool(result.get("ok", false)):
			return {"ok": false, "error": "classic_step_failed", "details": result}
		decisions += 1
		all_ticks.append_array(bridge.simulation.telemetry.slice(before))
	if capture == null:
		return {"ok": false, "error": "no_private_classic_opportunity", "decisions": decisions}
	var fresh_made := Lab.make_scenario_bridge(scenario)
	if not bool(fresh_made.get("ok", false)):
		return {"ok": false, "error": "classic_fresh_bridge_failed"}
	var fresh: RaceTrainingBridge = fresh_made["bridge"]
	if fresh.state_digest() != capture.initial_digest:
		return {"ok": false, "error": "classic_initial_digest_mismatch"}
	if fresh.state_digest() == capture.opportunity_digest:
		return {"ok": false, "error": "bare_initial_restore_accepted"}
	for action in capture.executed_prefix:
		var replayed := fresh.step(action)
		if not bool(replayed.get("ok", false)):
			return {"ok": false, "error": "classic_prefix_step_failed", "details": replayed}
	if fresh.state_digest() != capture.opportunity_digest:
		return {"ok": false, "error": "classic_prefix_digest_mismatch", "expected": capture.opportunity_digest, "actual": fresh.state_digest()}
	var reconstructed_digest := fresh.state_digest()
	var mutated := capture.executed_prefix.duplicate(true)
	var last_action: Array = mutated.back()
	last_action[0] = -last_action[0]
	mutated[mutated.size() - 1] = last_action
	var mutant_made := Lab.make_scenario_bridge(scenario)
	var mutant: RaceTrainingBridge = mutant_made["bridge"]
	for action in mutated:
		var mutant_step := mutant.step(action)
		if not bool(mutant_step.get("ok", false)):
			return {"ok": false, "error": "classic_mutant_step_failed"}
	if mutant.state_digest() == capture.opportunity_digest:
		return {"ok": false, "error": "mutated_prefix_digest_accepted"}
	var next_original := _classic_command(bridge, planner)
	var replay_planner := Planner.new()
	_restore_planner_state(replay_planner, capture.policy_state)
	var next_replayed := _classic_command(fresh, replay_planner)
	if not bool(next_original.get("ok", false)) or not bool(next_replayed.get("ok", false)) or next_original["action"] != next_replayed["action"]:
		return {"ok": false, "error": "classic_fork_command_mismatch"}
	var original_step := bridge.step(next_original["action"])
	var replay_step := fresh.step(next_replayed["action"])
	if not bool(original_step.get("ok", false)) or not bool(replay_step.get("ok", false)) or bridge.state_digest() != fresh.state_digest():
		return {"ok": false, "error": "classic_fork_state_mismatch"}
	recovery_ledger.observe_ticks(scenario.id, bridge.training_id, all_ticks)
	return {"ok": true, "synthetic_only": false, "policy": "classic", "seed": p_seed,
		"scenario": scenario.id, "warmup_ticks": WARMUP_TICKS, "opportunity_tick": capture.opportunity_tick,
		"prefix_decisions": capture.executed_prefix.size(), "initial_digest": capture.initial_digest,
		"opportunity_digest": capture.opportunity_digest, "replayed_digest": reconstructed_digest,
		"mutated_prefix_refused": true, "bare_initial_restore_refused": true,
		"fork_command_equal": true, "fork_state_digest_equal": true,
		"recovery_event_rows": recovery_ledger.rows,
		"note": "One private Classic race proves reconstruction; it is not a matched-window count or learned-style result."}


static func _style_gate_fixture() -> Dictionary:
	var pair_rows := []
	for pair in PAIRS:
		for index in range(50):
			pair_rows.append({"left_policy": pair[0], "right_policy": pair[1],
				"family": FAMILIES[index % 3],
				"left": {"follow_attempt": "attempt", "guard_repaired_unsafe": false},
				"right": {"follow_attempt": "wait", "guard_repaired_unsafe": false}})
	var pairs := []
	for pair in PAIRS:
		pairs.append(pair_metric(pair[0], pair[1], pair_rows))
	var summaries := {
		"surge": _summary_fixture("surge", 50, 0, 0, 10, 2, 10.0, [40, 50], [32, 40], [6, 20]),
		"switch": _summary_fixture("switch", 50, 0, 0, 8, 1, 20.0, [25, 50], [20, 40], [14, 20]),
	}
	return {"pairs": pairs, "summaries": summaries, "pace": {"surge": 1.0, "switch": 1.0}}


static func _summary_fixture(p_policy: String, p_windows: int, p_recoveries: int, p_off_road: int,
		p_commits: int, p_reversals: int, p_wait: float, p_pressure: Array, p_clean: Array, p_cutback: Array) -> Dictionary:
	return {"policy": p_policy, "windows": p_windows, "recovery_count": p_recoveries, "off_road_ticks": p_off_road,
		"commit_decisions": p_commits, "lane_reversals": p_reversals, "defended_wait_seconds": p_wait,
		"pressure_to_pass": Tactics.wilson_95(p_pressure[0], p_pressure[1]),
		"clean_pass_success": Tactics.wilson_95(p_clean[0], p_clean[1]),
		"safe_cutback_pass": Tactics.wilson_95(p_cutback[0], p_cutback[1])}


## Each control must fail with its distinctive reason. The first control is the
## empty-input case that previously returned pass:true.
static func _style_gate_input_controls(p_checks: Array, p_fixture: Dictionary) -> void:
	var empty: Dictionary = style_gates([], {}, {"surge": 1.0, "switch": 1.0}, true, true)
	_expect(p_checks, "style_false_pass_empty_input", int(not bool(empty["pass"]) and empty["reasons"].has("pair_set_invalid")
		and empty["reasons"].has("style_summary_missing:surge") and empty["reasons"].has("style_summary_missing:switch")), 1)
	var controls := [
		{"name": "missing_pair", "code": "pair_set_invalid", "mutate": func(f: Dictionary) -> void: f["pairs"].pop_back()},
		{"name": "duplicate_pair", "code": "pair_set_invalid", "mutate": func(f: Dictionary) -> void: f["pairs"][2] = f["pairs"][0].duplicate(true)},
		{"name": "unknown_pair", "code": "pair_set_invalid", "mutate": func(f: Dictionary) -> void: f["pairs"][2]["right_policy"] = "classic"},
		{"name": "too_few_windows", "code": "insufficient_matched_windows:classic-surge",
			"mutate": func(f: Dictionary) -> void: f["pairs"][0] = pair_metric("classic", "surge", _pair_rows("classic", "surge", 49, 3))},
		{"name": "two_families", "code": "family_coverage_incomplete:classic-surge",
			"mutate": func(f: Dictionary) -> void: f["pairs"][0] = pair_metric("classic", "surge", _pair_rows("classic", "surge", 60, 2))},
		{"name": "inconsistent_minimum", "code": "pair_counts_invalid:classic-switch",
			"mutate": func(f: Dictionary) -> void: f["pairs"][1]["meaningful_differences"] = Tactics.wilson_95(10, 40)},
		{"name": "unrecomputable_estimate", "code": "pair_counts_invalid:surge-switch",
			"mutate": func(f: Dictionary) -> void: f["pairs"][2]["meaningful_differences"]["estimate"] = 0.99},
		{"name": "surge_only", "code": "style_summary_missing:switch", "mutate": func(f: Dictionary) -> void: f["summaries"].erase("switch")},
		{"name": "zero_pressure_denominator", "code": "style_summary_rate_invalid:switch:pressure_to_pass",
			"mutate": func(f: Dictionary) -> void: f["summaries"]["switch"]["pressure_to_pass"] = Tactics.wilson_95(0, 0)},
		{"name": "zero_windows", "code": "style_summary_windows_invalid:surge", "mutate": func(f: Dictionary) -> void: f["summaries"]["surge"]["windows"] = 0},
		{"name": "swapped_summary", "code": "style_summary_identity:surge", "mutate": func(f: Dictionary) -> void: f["summaries"]["surge"]["policy"] = "switch"},
		{"name": "negative_count", "code": "style_summary_count_invalid:switch:commit_decisions",
			"mutate": func(f: Dictionary) -> void: f["summaries"]["switch"]["commit_decisions"] = -1},
	]
	for control in controls:
		var changed: Dictionary = p_fixture.duplicate(true)
		control["mutate"].call(changed)
		var gated: Dictionary = style_gates(changed["pairs"], changed["summaries"], changed["pace"], true, true)
		_expect(p_checks, "style_false_pass_%s" % str(control["name"]),
			int(not bool(gated["pass"]) and gated["reasons"].has(str(control["code"]))), 1)
	# Normalization: Surge has more raw recoveries but a lower per-window rate,
	# so the Surge-worse rule must not fire; equal raw totals over fewer Surge
	# windows must fire it.
	var lower_rate: Dictionary = p_fixture.duplicate(true)
	lower_rate["summaries"]["surge"]["windows"] = 100
	lower_rate["summaries"]["surge"]["recovery_count"] = 2
	lower_rate["summaries"]["switch"]["windows"] = 25
	lower_rate["summaries"]["switch"]["recovery_count"] = 1
	var lower: Dictionary = style_gates(lower_rate["pairs"], lower_rate["summaries"], lower_rate["pace"], true, true)
	_expect(p_checks, "style_rate_not_raw_count_lower", int(not lower["reasons"].has("surge_recovery_count_worse_than_switch")), 1)
	var higher_rate: Dictionary = p_fixture.duplicate(true)
	higher_rate["summaries"]["surge"]["windows"] = 50
	higher_rate["summaries"]["surge"]["recovery_count"] = 2
	higher_rate["summaries"]["switch"]["windows"] = 100
	higher_rate["summaries"]["switch"]["recovery_count"] = 2
	var higher: Dictionary = style_gates(higher_rate["pairs"], higher_rate["summaries"], higher_rate["pace"], true, true)
	_expect(p_checks, "style_rate_not_raw_count_higher", int(higher["reasons"].has("surge_recovery_count_worse_than_switch")), 1)


static func _pair_rows(p_left: String, p_right: String, p_count: int, p_families: int) -> Array:
	var rows := []
	for index in range(p_count):
		rows.append({"left_policy": p_left, "right_policy": p_right, "family": FAMILIES[index % p_families],
			"left": {"follow_attempt": "attempt", "guard_repaired_unsafe": false},
			"right": {"follow_attempt": "wait", "guard_repaired_unsafe": false}})
	return rows


static func self_test() -> Dictionary:
	var checks: Array = []
	var fixture := synthetic_fixture()
	_expect(checks, "synthetic_fixture_ok", int(bool(fixture.get("ok", false))), 1)
	if not bool(fixture.get("ok", false)):
		return _report("roadstorm.matched_window.self_test.v1", checks, fixture)
	_expect(checks, "three_families", fixture["summaries"]["classic"]["windows"], 51)
	_expect(checks, "prefix_replay_count", fixture["prefix_replays"], 153)
	for pair in fixture["pairs"]:
		_expect(checks, "minimum_%s_%s" % [pair["left_policy"], pair["right_policy"]], int(bool(pair["minimum_met"])), 1)
	_expect(checks, "style_deferred_without_actor", int(str(fixture["style_gates"]["status"]) == "deferred"), 1)
	var gate_fixture := _style_gate_fixture()
	var passing_gates: Dictionary = style_gates(gate_fixture["pairs"], gate_fixture["summaries"], gate_fixture["pace"], true, true)
	_expect(checks, "style_gate_fixture_passes", int(bool(passing_gates["pass"])), 1)
	var style_controls := [
		{"name": "surge_recovery", "policy": "surge", "field": "recovery_count", "value": 1,
			"code": "surge_recovery_count_worse_than_switch"},
		{"name": "surge_off_road", "policy": "surge", "field": "off_road_ticks", "value": 1,
			"code": "surge_off_road_ticks_worse_than_switch"},
		{"name": "switch_commit", "policy": "switch", "field": "commit_decisions", "value": 11,
			"code": "switch_commit_decisions_worse"},
		{"name": "switch_reversal", "policy": "switch", "field": "lane_reversals", "value": 3,
			"code": "switch_lane_reversals_worse"},
	]
	for control in style_controls:
		var changed := gate_fixture.duplicate(true)
		changed["summaries"][control["policy"]][control["field"]] = control["value"]
		var gated: Dictionary = style_gates(changed["pairs"], changed["summaries"], changed["pace"], true, true)
		_expect(checks, "style_false_pass_%s" % str(control["name"]), int(not bool(gated["pass"]) and gated["reasons"].has(control["code"])), 1)
	for style in ["surge", "switch"]:
		var changed := gate_fixture.duplicate(true)
		changed["pace"][style] = 1.11
		var gated: Dictionary = style_gates(changed["pairs"], changed["summaries"], changed["pace"], true, true)
		_expect(checks, "style_false_pass_%s_pace" % style, int(not bool(gated["pass"]) and gated["reasons"].has("pace_outside_0.90_1.10:%s" % style)), 1)
	_style_gate_input_controls(checks, gate_fixture)
	var capture: PrefixCapture = _run_synthetic_episode("bare", "classic", "slower_lead", 99)["capture"]
	var bare_bridge := SyntheticBridge.new()
	bare_bridge.setup("bare", "classic", "slower_lead", 99)
	bare_bridge.restore(capture.initial_state)
	var bare := {"ok": bare_bridge.digest() == capture.opportunity_digest,
		"error": "bare_initial_restore_accepted" if bare_bridge.digest() == capture.opportunity_digest else "bare_initial_restore_refused"}
	_expect(checks, "bare_restore_refused", int(not bool(bare.get("ok", false)) and str(bare.get("error", "")) == "bare_initial_restore_refused"), 1)
	var replay := _replay_synthetic(capture, "classic", "slower_lead", 99)
	_expect(checks, "full_prefix_replay_accepted", int(bool(replay.get("ok", false))), 1)
	var mutated := _replay_synthetic(capture, "classic", "slower_lead", 99, 4)
	_expect(checks, "mutated_prefix_refused", int(not bool(mutated.get("ok", false)) and str(mutated.get("error", "")) == "prefix_digest_mismatch"), 1)
	var valid_ticks: Array = _run_synthetic_episode("exclusions", "classic", "slower_lead", 100)["ticks"].slice(10)
	var recovery_ticks := valid_ticks.duplicate(true)
	recovery_ticks[5]["cars"]["ego"]["recovery_count"] = 1
	_expect(checks, "recovery_window_excluded", int(_opportunities(recovery_ticks)["exclusions"].has("recovery_in_window")), 1)
	var nonfinite_ticks := valid_ticks.duplicate(true)
	nonfinite_ticks[5]["cars"]["ego"]["distance_m"] = NAN
	_expect(checks, "nonfinite_window_excluded", int(_opportunities(nonfinite_ticks)["exclusions"].has("invalid_telemetry")), 1)
	var discontinuous_ticks := valid_ticks.duplicate(true)
	discontinuous_ticks[5]["cars"]["ego"]["distance_m"] += 100.0
	_expect(checks, "discontinuity_window_excluded", int(_opportunities(discontinuous_ticks)["exclusions"].has("distance_discontinuity")), 1)
	var ticks: Array = []
	for index in range(4):
		ticks.append(_recovery_tick(index, 1 if index >= 2 else 0, 250.0))
	var ledger := Tactics.RecoveryEventLedger.new()
	var recovery_errors := ledger.observe_ticks("episode", "ego", ticks)
	_expect(checks, "recovery_row_emitted", ledger.rows.size(), 1)
	_expect(checks, "recovery_row_valid", recovery_errors.size(), 0)
	var row: Dictionary = ledger.rows[0]
	_expect(checks, "recovery_route_bin", int(row["route_bin"]), 2)
	var cluster_errors := Tactics.RecoveryEventLedger.cluster_refusals([row, row, row], "course.v1", "racer", true)
	_expect(checks, "learned_cluster_hard_refusal", cluster_errors.size(), 1)
	_expect(checks, "classic_cluster_not_hard_refusal", Tactics.RecoveryEventLedger.cluster_refusals([row, row, row], "course.v1", "racer", false).size(), 0)
	var wilson := Tactics.wilson_95(1, 4)
	_expect(checks, "wilson_interval_ordered", int(wilson["lower"] <= wilson["estimate"] and wilson["estimate"] <= wilson["upper"]), 1)
	return _report("roadstorm.matched_window.self_test.v1", checks, fixture)


static func _recovery_tick(p_tick: int, p_recovery: int, p_station: float) -> Dictionary:
	return {"tick": p_tick, "cars": {"ego": {"distance_m": p_station, "recovery_count": p_recovery,
		"speed_m_s": 20.0, "lateral_m": 0.0, "station_m": p_station, "lap_index": 0}}}


static func _expect(p_checks: Array, p_name: String, p_actual: int, p_expected: int) -> void:
	p_checks.append({"name": p_name, "actual": p_actual, "expected": p_expected, "pass": p_actual == p_expected})


static func _report(p_schema: String, p_checks: Array, p_fixture: Dictionary) -> Dictionary:
	var passed := 0
	for check in p_checks:
		passed += int(bool(check["pass"]))
	var result := {"schema": p_schema, "pass": passed == p_checks.size(), "passed": passed, "total": p_checks.size(), "checks": p_checks}
	if p_fixture.has("pairs"):
		result["synthetic_fixture"] = {"synthetic_only": true, "episode_count": p_fixture["episode_count"],
			"window_count": p_fixture["window_count"], "candidate_count": p_fixture["candidate_count"],
			"exclusion_count": p_fixture["exclusion_count"], "exclusion_reasons": p_fixture["exclusion_reasons"],
			"prefix_replays": p_fixture["prefix_replays"],
			"pairs": p_fixture["pairs"], "style_gates": p_fixture["style_gates"]}
	elif not p_fixture.is_empty():
		result["details"] = p_fixture
	result["definitions"] = {
		"warmup_ticks": WARMUP_TICKS, "maximum_window_ticks": MAX_WINDOW_TICKS,
		"commit_window_ticks": COMMIT_WINDOW_TICKS, "alongside_ticks": ALONGSIDE_TICKS,
		"attempt_progress_m": ATTEMPT_PROGRESS_M,
		"drift_entry": "early before opportunity; on_time in first 0.6 s; late after 0.6 s; none otherwise",
		"meaningful_difference": "follow/attempt, pass side, commit timing or drift-entry timing differs; guard-repaired unsafe proposals never count",
		"independence": "windows within an episode are repeated measures; Wilson intervals are descriptive, not independent-race inference"}
	return result


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var report: Dictionary
	if args.has("--classic-probe"):
		var seed := 31337
		var index := args.find("--seed")
		if index >= 0 and index + 1 < args.size():
			seed = int(args[index + 1])
		report = classic_prefix_probe(seed)
		print("MATCHED_WINDOW_CLASSIC " + JSON.stringify(report))
		quit(0 if bool(report.get("ok", false)) else 1)
		return
	report = self_test()
	print("MATCHED_WINDOW " + JSON.stringify(report))
	quit(0 if bool(report.get("pass", false)) else 1)
