class_name ClassicPlannerLabChecks
extends RefCounted
## Assertion collectors and authored scenarios for the M4.2 Classic tactical
## planner laboratory.
##
## These checks exercise the real `ClassicPlanner` only: its observation
## decoding, tactical decisions, safety layer, difficulty/personality inputs,
## determinism and the `CalibrationDriver` follower seam. They do not run a
## scene, motor, physics, race harness or DriveLab, and they do not claim M4.2
## acceptance. See README.md for the missing gates.

const PlannerScript = preload("res://src/race/classic_planner.gd")
const CalibrationScript = preload("res://src/race/classic_calibration.gd")
const DriverCommandScript = preload("res://src/simulation/driver_command.gd")
const CalibrationDriverScript = preload("res://src/calibration/calibration_driver.gd")

const FLOAT_TOLERANCE := 1e-6
const SPEED_TOLERANCE := 1e-4
const INTENT_TOLERANCE := 1e-6

const PARTICIPANT := "ai.classic_2"
const TOP_SPEED_M_S := 60.0
const ROAD_WIDTH_M := 10.0
const CAR_WIDTH_M := 1.7


## One named case with its own counters so the runner can report exact totals.
class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}


	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)


	func close(
		actual: float, expected: float, tolerance: float, message: String
	) -> void:
		checks += 1
		if absf(actual - expected) > tolerance:
			failures.append(
				"%s (got %.10f expected %.10f tol %.6f)"
				% [message, actual, expected, tolerance]
			)


	func equal(actual, expected, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append(
				"%s (got %s expected %s)" % [message, str(actual), str(expected)]
			)


	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}


var cases_run := 0
var total_checks := 0
var total_failures := 0
var case_results: Array[Dictionary] = []


func run_all() -> Dictionary:
	var calls := [
		Callable(self, "_case_observation_decoding_from_record"),
		Callable(self, "_case_curvature_units_feature_path"),
		Callable(self, "_case_follow_racing_line_decision"),
		Callable(self, "_case_overtake_left_right_and_reaction"),
		Callable(self, "_case_slower_leader_follow_reaction"),
		Callable(self, "_case_defend_position"),
		Callable(self, "_case_recover_off_line_and_invalid_progress"),
		Callable(self, "_case_safety_wall_and_capability_corrections"),
		Callable(self, "_case_safety_contact_softening_and_ram_refusal"),
		Callable(self, "_case_safety_contact_backward_leader_speed_floor"),
		Callable(self, "_case_safety_invalid_progress_and_zero_width"),
		Callable(self, "_case_difficulty_ordering"),
		Callable(self, "_case_personality_ordering"),
		Callable(self, "_case_determinism_and_nonmutation"),
		Callable(self, "_case_commitment_hold_and_interruption"),
		Callable(self, "_case_drift_decode_and_retain"),
		Callable(self, "_case_intent_record_contract_shape"),
		Callable(self, "_case_no_ram_negative_control"),
		Callable(self, "_case_follower_seam_matches_intent"),
		Callable(self, "_case_source_observation_record_roundtrip"),
		Callable(self, "_case_calibration_reference_agreement"),
		Callable(self, "_case_physical_limits_identical_across_difficulties"),
	]
	for call in calls:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"CLASSIC_PLANNER_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": "roadstorm.classic_planner_lab.summary.v1",
		"planner_id": ClassicPlanner.PLANNER_ID,
		"planner_version": ClassicPlanner.PLANNER_VERSION,
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"case_results": case_results.duplicate(),
	}


func _failed_case_count() -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


# --- Fixtures -----------------------------------------------------------------

static func make_observation(
	p_tick := 500,
	p_difficulty := "rookie",
	p_participant := PARTICIPANT,
	p_road_width := ROAD_WIDTH_M,
	p_car_width := CAR_WIDTH_M,
	p_top_speed := TOP_SPEED_M_S,
	p_speed := 30.0,
	p_traffic_age := 18,
	p_traffic_snapshot_tick := -1,
	p_lane_offset := 0.0,
	p_valid_progress := true,
	p_grounded := true,
	p_curvature_50m := 0.0,
	p_grip := 1.0,
	p_occupancy_left := 0.0,
	p_occupancy_right := 0.0,
	p_reset_generation := 0,
	p_history_valid := true,
	p_post_reset := false,
	p_style := "none",
	p_lateral_speed := 0.0,
	p_heading_error := 0.0,
	p_previous_pass_side := 0
) -> ClassicPlanner.ClassicObservation:
	var obs := ClassicPlanner.ClassicObservation.new()
	obs.observation_id = "obs.t%06d.%s" % [p_tick, p_participant]
	obs.participant_id = p_participant
	obs.difficulty = p_difficulty
	obs.style = p_style
	obs.sampled_tick = p_tick
	obs.traffic_snapshot_tick = (
		p_tick - p_traffic_age if p_traffic_snapshot_tick < 0 else p_traffic_snapshot_tick
	)
	obs.traffic_age_ticks = p_traffic_age
	obs.road_width_m = p_road_width
	obs.car_width_m = p_car_width
	obs.top_speed_m_s = p_top_speed
	obs.ego_speed_m_s = p_speed
	obs.ego_lateral_speed_m_s = p_lateral_speed
	obs.ego_heading_error_rad = p_heading_error
	obs.ego_lane_offset_m = p_lane_offset
	obs.ego_grounded = p_grounded
	obs.ego_valid_progress = p_valid_progress
	obs.ego_surface_grip = p_grip
	obs.road_curvature_50m = p_curvature_50m
	obs.road_surface_grip_20m = p_grip
	obs.occupancy_left = p_occupancy_left
	obs.occupancy_right = p_occupancy_right
	obs.reset_generation = p_reset_generation
	obs.history_valid = p_history_valid
	obs.post_reset_defaults_applied = p_post_reset
	obs.history_previous_pass_side = p_previous_pass_side
	return obs


static func make_neighbor(
	p_participant := "ai.classic_1",
	p_route_gap := 20.0,
	p_lateral_gap := 0.0,
	p_rel_forward_speed := -5.0,
	p_rel_lateral_speed := 0.0,
	p_width := 1.8
) -> ClassicPlanner.Neighbor:
	var neighbour := ClassicPlanner.Neighbor.new()
	neighbour.participant_id = p_participant
	neighbour.route_gap_m = p_route_gap
	neighbour.lateral_gap_m = p_lateral_gap
	neighbour.rel_forward_speed_m_s = p_rel_forward_speed
	neighbour.rel_lateral_speed_m_s = p_rel_lateral_speed
	neighbour.width_m = p_width
	return neighbour


static func make_record(
	p_context: Dictionary,
	p_features: Dictionary = {},
	p_raw_inputs: Dictionary = {},
	p_participant := PARTICIPANT,
	p_difficulty := "rookie",
	p_style := "none",
	p_tick := 500,
	p_traffic_age := 18,
	p_reset_generation := 0,
	p_history_valid := 1,
	p_post_reset := false
) -> Dictionary:
	var features: Array[float] = []
	for _index in range(64):
		features.append(0.0)
	# Sensible defaults for the features the planner decodes.
	features[6] = 1.0
	features[10] = 0.5
	features[11] = 1.0
	features[14] = 0.5
	features[16] = 0.5
	features[57] = 1.0 if p_difficulty == "rookie" else 0.0
	features[58] = 1.0 if p_difficulty == "racer" else 0.0
	features[59] = 1.0 if p_difficulty == "expert" else 0.0
	features[60] = 1.0 if p_style == "surge" else 0.0
	features[61] = 1.0 if p_style == "switch" else 0.0
	for key in p_features:
		features[int(key)] = float(p_features[key])
	return {
		"schema_version": "1.0.0",
		"observation_layout_revision": "ai_shared_v1",
		"feature_count": 64,
		"observation_id": "obs.t%06d.%s" % [p_tick, p_participant],
		"participant_id": p_participant,
		"difficulty": p_difficulty,
		"style": p_style,
		"road_frame": {
			"forward": "route_forward_tangent",
			"right": "route_right_lateral",
			"up": "route_up_normal",
		},
		"sampling": {"tactical_rate_hz": 5, "period_ticks": 12, "period_s": 0.2},
		"sampled_tick": p_tick,
		"traffic_snapshot_tick": p_tick - p_traffic_age,
		"traffic_age_ticks": p_traffic_age,
		"feature_vector": features,
		"raw_inputs": p_raw_inputs,
		"masks": {
			"neighbor_slots": [0, 0, 0, 0],
			"history_valid": p_history_valid,
		},
		"reset": {
			"reset_generation": p_reset_generation,
			"post_reset_defaults_applied": p_post_reset,
			"defaults_applied": ["history"] if p_post_reset else [],
		},
		"normalization": {
			"clip_min": -1,
			"clip_max": 1,
			"coefficients_revision": "ai_shared_v1_norm",
		},
		"fallback": {"active": false, "reason": null, "defaults_applied": []},
	}


static func make_context(
	p_road_width := ROAD_WIDTH_M,
	p_car_width := CAR_WIDTH_M,
	p_top_speed := TOP_SPEED_M_S,
	p_usable_half_width := -1.0
) -> Dictionary:
	var usable := p_usable_half_width
	if usable < 0.0:
		usable = p_road_width * 0.5
	return {
		"road_width_m": p_road_width,
		"car_width_m": p_car_width,
		"top_speed_m_s": p_top_speed,
		"usable_half_width_m": usable,
	}


static func free_observation(p_tick := 500, p_difficulty := "rookie") -> ClassicPlanner.ClassicObservation:
	return make_observation(p_tick, p_difficulty)


static func plan_sequence(
	p_obs: ClassicPlanner.ClassicObservation,
	p_count: int,
	p_personality: int = ClassicPlanner.Personality.BALANCED,
	p_tick_step := 12
) -> Array:
	var planner := ClassicPlanner.new()
	var results: Array = []
	for index in range(p_count):
		var obs := p_obs.copy()
		obs.sampled_tick = p_obs.sampled_tick + index * p_tick_step
		obs.traffic_snapshot_tick = obs.sampled_tick - p_obs.traffic_age_ticks
		obs.observation_id = "obs.t%06d.%s" % [obs.sampled_tick, obs.participant_id]
		results.append(planner.plan(obs, p_personality))
	return results


static func commands_equal(first, second) -> bool:
	if first == null or second == null:
		return first == second
	return (
		first.steer == second.steer
		and first.throttle == second.throttle
		and first.brake == second.brake
		and first.handbrake == second.handbrake
		and first.reset_requested == second.reset_requested
		and first.reset_held == second.reset_held
	)


static func intent_json(intent: Dictionary) -> String:
	return JSON.stringify(intent)


static func read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		return parsed
	return {}


# --- Cases --------------------------------------------------------------------

func _case_observation_decoding_from_record() -> Dictionary:
	var case := Case.new()
	case.name = "observation_decoding_from_record"
	var context := make_context(12.0, 1.8, 60.0, 6.0)
	var features := {
		0: 0.5,
		1: 0.25,
		2: 0.1,
		3: -0.05,
		4: 0.2,
		5: 0.2,
		6: 1.0,
		10: 0.4,
		11: 1.0,
		14: 0.6,
		16: 0.4,
		# Signed curvature x 100 m: 1.0 is a 100 m radius, decoded as 0.01 1/m.
		17: 1.0,
		18: 0.5,
		27: 0.5,
		28: -0.3,
		29: -0.125,
		30: 0.05,
		31: 0.6,
		32: 1.0,
		53: -1.0,
		54: 0.5,
		56: 1.0,
		62: 0.25,
		63: 0.75,
		57: 0.0,
		58: 1.0,
		59: 0.0,
		60: 0.0,
		61: 1.0,
	}
	var record := make_record(
		context, features, {}, PARTICIPANT, "racer", "switch", 600, 12
	)
	var obs := ClassicPlanner.ClassicObservation.from_record(record, context)
	case.close(obs.ego_speed_m_s, 30.0, FLOAT_TOLERANCE, "ego speed decoded")
	case.close(obs.ego_lateral_speed_m_s, 5.0, FLOAT_TOLERANCE, "lateral speed decoded")
	case.close(obs.ego_heading_error_rad, 0.1 * PI, FLOAT_TOLERANCE, "heading error decoded")
	case.close(obs.ego_slip_rad, -0.05 * PI, FLOAT_TOLERANCE, "slip decoded")
	case.close(obs.ego_lane_offset_m, 0.2 * 6.0, FLOAT_TOLERANCE, "lane offset decoded")
	case.close(obs.ego_yaw_rate_rad_s, 0.2 * PI, FLOAT_TOLERANCE, "yaw rate decoded")
	case.check(obs.ego_grounded, "grounded flag decoded")
	case.check(obs.ego_valid_progress, "valid progress flag decoded")
	case.close(obs.ego_surface_grip, 0.8, FLOAT_TOLERANCE, "ego surface grip decoded")
	case.close(obs.road_width_20m, 12.0, FLOAT_TOLERANCE, "road width decoded")
	case.close(obs.road_surface_grip_20m, 0.8, FLOAT_TOLERANCE, "road grip decoded")
	case.close(obs.road_curvature_50m, 0.01, FLOAT_TOLERANCE, "road curvature decoded")
	case.close(obs.road_grade_50m, 0.06, FLOAT_TOLERANCE, "road grade decoded")
	case.close(obs.occupancy_left, 0.25, FLOAT_TOLERANCE, "left occupancy decoded")
	case.close(obs.occupancy_right, 0.75, FLOAT_TOLERANCE, "right occupancy decoded")
	case.equal(obs.history_previous_pass_side, -1, "previous pass side decoded")
	case.close(obs.history_seconds_since_attempt, 1.5, FLOAT_TOLERANCE, "attempt age decoded")
	case.check(obs.history_recent_contact, "recent contact decoded")
	case.equal(obs.difficulty, "racer", "difficulty decoded")
	case.equal(obs.style, "switch", "style decoded")
	case.equal(obs.traffic_age_ticks, 12, "traffic age decoded")
	case.equal(obs.neighbors.size(), 1, "one present neighbour decoded")
	if obs.neighbors.size() == 1:
		var neighbour: ClassicPlanner.Neighbor = obs.neighbors[0]
		case.close(neighbour.route_gap_m, 35.0, FLOAT_TOLERANCE, "neighbour route gap decoded")
		case.close(neighbour.lateral_gap_m, -3.0, FLOAT_TOLERANCE, "neighbour lateral gap decoded")
		case.close(neighbour.rel_forward_speed_m_s, -5.0, FLOAT_TOLERANCE, "neighbour rel speed decoded")
		case.close(neighbour.rel_lateral_speed_m_s, 1.0, FLOAT_TOLERANCE, "neighbour rel lateral decoded")
		case.close(neighbour.width_m, 1.8, FLOAT_TOLERANCE, "neighbour width decoded")
		case.check(obs.is_valid(), "decoded observation is valid")

	# raw_inputs["4"] overrides the unratified index-4 convention.
	var raw_record := make_record(
		context, features, {"4": 1.25}, PARTICIPANT, "racer", "none", 600, 12
	)
	var raw_obs := ClassicPlanner.ClassicObservation.from_record(raw_record, context)
	case.close(raw_obs.ego_lane_offset_m, 1.25, FLOAT_TOLERANCE, "raw_inputs lane offset override")

	# A nonfinite feature makes the decoded observation invalid.
	var bad_features := features.duplicate()
	bad_features[0] = NAN
	var bad_record := make_record(
		context, bad_features, {}, PARTICIPANT, "racer", "none", 600, 12
	)
	var bad_obs := ClassicPlanner.ClassicObservation.from_record(bad_record, context)
	case.check(not bad_obs.is_valid(), "nonfinite feature is refused by is_valid")
	case.measurements["decoded_neighbours"] = obs.neighbors.size()
	return case.result()


## Feature 17 is signed curvature x 100 m; the planner consumes 1/m. A 100 m
## radius therefore decodes to 0.01 and reaches the corner-pace floor, while a
## 1 km sweeper decodes to 0.001 and keeps 95% of the straight-line pace.
func _case_curvature_units_feature_path() -> Dictionary:
	var case := Case.new()
	case.name = "curvature_units_feature_path"
	var context := make_context()
	var straight_pace := 0.85 * ClassicPlanner.PersonalityProfile.preset(ClassicPlanner.Personality.BALANCED).pace_scale
	var paces := {}
	for radius_m in [100.0, 1000.0]:
		var feature: float = 100.0 / radius_m
		var record := make_record(context, {17: feature})
		var obs := ClassicPlanner.ClassicObservation.from_record(record, context)
		case.close(obs.road_curvature_50m, 1.0 / radius_m, FLOAT_TOLERANCE, "%d m radius decodes to 1/m" % int(radius_m))
		var result := ClassicPlanner.new().plan(obs, ClassicPlanner.Personality.BALANCED)
		case.check(result.accepted, "%d m radius plan accepted" % int(radius_m))
		case.equal(result.decision, "follow_line", "%d m radius follows the line" % int(radius_m))
		paces[radius_m] = float(result.telemetry.get("proposed", {}).get("pace_norm", -1.0))
	case.close(paces[100.0], straight_pace * ClassicPlanner.CORNER_PACE_MIN, FLOAT_TOLERANCE, "100 m radius reaches CORNER_PACE_MIN")
	case.close(paces[1000.0], straight_pace * 0.95, FLOAT_TOLERANCE, "1 km sweeper keeps 95% corner scale")
	case.check(paces[1000.0] > straight_pace * ClassicPlanner.CORNER_PACE_MIN + 0.1, "1 km sweeper does not hit CORNER_PACE_MIN")
	case.measurements["pace_100m"] = paces[100.0]
	case.measurements["pace_1000m"] = paces[1000.0]
	return case.result()


func _case_follow_racing_line_decision() -> Dictionary:
	var case := Case.new()
	case.name = "follow_racing_line_decision"
	var obs := free_observation(500, "rookie")
	var planner := ClassicPlanner.new()
	var result := planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	case.check(result.accepted, "clear-road plan is accepted")
	case.equal(result.decision, "follow_line", "clear road follows the racing line")
	case.close(result.intent.lateral.lateral_target_norm, 0.0, INTENT_TOLERANCE, "racing line target is centred")
	case.equal(result.intent.commitment.label, "follow", "clear road proposes follow")
	case.equal(result.intent.commitment.executed_label, "follow", "clear road executes follow")
	case.close(result.intent.pace.pace_norm, 0.85, FLOAT_TOLERANCE, "free pace norm")
	case.check(result.intent.safety.corrections.is_empty(), "clear road has no corrections")
	case.check(not result.intent.safety.emergency.substituted, "clear road has no emergency")
	case.check(result.command != null, "clear road produces a command")
	if result.command != null:
		case.check(result.command.is_normalized(), "clear-road command is normalized")
		case.close(result.command.steer, 0.0, FLOAT_TOLERANCE, "aligned car steers zero")
		case.check(result.command.throttle > 0.0, "below target speed throttles")
		case.close(result.command.brake, 0.0, FLOAT_TOLERANCE, "below target speed does not brake")
		case.close(result.command.handbrake, 0.0, FLOAT_TOLERANCE, "follow line does not handbrake")
		case.check(not result.command.reset_requested, "follow line does not request reset")
	case.close(
		result.intent.pace.target_speed_m_s,
		result.intent.pace.speed_profile_interval_m_s.min
		+ result.intent.pace.pace_norm
		* (result.intent.pace.speed_profile_interval_m_s.max - result.intent.pace.speed_profile_interval_m_s.min),
		INTENT_TOLERANCE,
		"free target speed decodes from the interval"
	)
	case.check(
		absf(result.intent.pace.target_speed_m_s) <= obs.top_speed_m_s + INTENT_TOLERANCE,
		"free target speed stays within the physical top speed"
	)
	case.measurements["free_target_speed"] = result.intent.pace.target_speed_m_s
	return case.result()


func _case_overtake_left_right_and_reaction() -> Dictionary:
	var case := Case.new()
	case.name = "overtake_left_right_and_reaction"

	# Left pass: leader in the same lane, left corridor open.
	var left_obs := free_observation(600, "expert")
	left_obs.traffic_age_ticks = 7
	left_obs.neighbors.append(make_neighbor("ai.classic_1", 20.0, 0.0, -5.0))
	left_obs.occupancy_left = 0.1
	left_obs.occupancy_right = 0.6
	var left_results := plan_sequence(left_obs, 2, ClassicPlanner.Personality.BALANCED)
	case.check(left_results[0].accepted, "left pass plan accepted")
	case.equal(left_results[0].decision, "overtake_left", "left room chooses a left pass")
	case.check(left_results[0].intent.lateral.lateral_target_norm < 0.0, "left pass target is left")
	case.equal(left_results[0].intent.commitment.label, "commit_pass", "left pass commits")
	case.equal(left_results[0].intent.commitment.executed_label, "commit_pass", "left pass executes commit")
	case.check(left_results[0].intent.safety.corrections.is_empty(), "left pass has no contact correction")
	case.check(left_results[0].command != null, "left pass produces a command")
	if left_results[0].command != null:
		case.check(left_results[0].command.steer < 0.0, "left pass steers left")

	# Right pass: mirror occupancy.
	var right_obs := free_observation(600, "expert")
	right_obs.traffic_age_ticks = 7
	right_obs.neighbors.append(make_neighbor("ai.classic_1", 20.0, 0.0, -5.0))
	right_obs.occupancy_left = 0.6
	right_obs.occupancy_right = 0.1
	var right_results := plan_sequence(right_obs, 2, ClassicPlanner.Personality.BALANCED)
	case.equal(right_results[0].decision, "overtake_right", "right room chooses a right pass")
	case.check(right_results[0].intent.lateral.lateral_target_norm > 0.0, "right pass target is right")
	case.equal(right_results[0].intent.commitment.executed_label, "commit_pass", "right pass executes commit")
	if right_results[0].command != null:
		case.check(right_results[0].command.steer > 0.0, "right pass steers right")

	# Reaction ordering: the same opportunity commits later for rookie than
	# racer than expert.
	var reaction_counts: Array[int] = []
	for difficulty in ["rookie", "racer", "expert"]:
		var obs := free_observation(600, difficulty)
		obs.traffic_age_ticks = 18 if difficulty == "rookie" else (12 if difficulty == "racer" else 7)
		obs.neighbors.append(make_neighbor("ai.classic_1", 18.0, 0.0, -5.0))
		obs.occupancy_left = 0.1
		obs.occupancy_right = 0.6
		var results := plan_sequence(obs, 5, ClassicPlanner.Personality.BALANCED)
		var commit_index := -1
		for index in results.size():
			if String(results[index].intent.commitment.executed_label) == "commit_pass":
				commit_index = index
				break
		reaction_counts.append(commit_index)
		case.check(commit_index >= 0, "%s eventually commits the pass" % difficulty)
	case.check(
		reaction_counts[0] > reaction_counts[1] and reaction_counts[1] >= reaction_counts[2],
		"rookie reacts later than racer, racer not earlier than expert (got %s)"
		% str(reaction_counts)
	)
	case.measurements["reaction_commit_indices"] = reaction_counts
	return case.result()


func _case_slower_leader_follow_reaction() -> Dictionary:
	var case := Case.new()
	case.name = "slower_leader_follow_reaction"

	# Close slower leader with both corridors blocked: follow, do not commit.
	var close_obs := free_observation(600, "expert")
	close_obs.traffic_age_ticks = 7
	close_obs.neighbors.append(make_neighbor("ai.classic_1", 15.0, 0.0, -5.0))
	close_obs.occupancy_left = 1.0
	close_obs.occupancy_right = 1.0
	var close_planner := ClassicPlanner.new()
	var close := close_planner.plan(close_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(close.decision, "follow_leader", "blocked slower leader is followed")
	case.check(
		close.intent.commitment.executed_label != "commit_pass",
		"blocked slower leader does not commit a pass"
	)
	var leader_speed := close_obs.ego_speed_m_s - 5.0
	case.check(
		close.intent.pace.target_speed_m_s <= leader_speed + 5.0,
		"following target speed is reduced toward the leader (got %.3f leader %.3f)"
		% [close.intent.pace.target_speed_m_s, leader_speed]
	)
	case.check(
		not close.intent.safety.corrections.is_empty(),
		"following a close leader applies a safety pace correction"
	)
	case.check(close.command != null, "following produces a command")
	if close.command != null:
		case.check(close.command.brake > 0.0 or close.command.throttle == 0.0, "following does not accelerate into the leader")

	# Distant slower leader: free-ish pace, no emergency.
	var far_obs := free_observation(600, "expert")
	far_obs.traffic_age_ticks = 7
	far_obs.neighbors.append(make_neighbor("ai.classic_1", 55.0, 0.0, -5.0))
	var far_planner := ClassicPlanner.new()
	var far := far_planner.plan(far_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(far.decision, "follow_leader", "distant slower leader is recognised")
	case.check(not far.intent.safety.emergency.substituted, "distant leader is not an emergency")
	case.check(
		far.intent.pace.target_speed_m_s > close.intent.pace.target_speed_m_s,
		"distant leader permits a higher target than the close leader"
	)
	case.measurements["close_follow_target"] = close.intent.pace.target_speed_m_s
	case.measurements["far_follow_target"] = far.intent.pace.target_speed_m_s
	return case.result()


func _case_defend_position() -> Dictionary:
	var case := Case.new()
	case.name = "defend_position"
	var obs := free_observation(600, "expert")
	obs.traffic_age_ticks = 7
	obs.neighbors.append(
		make_neighbor("ai.classic_1", -8.0, 2.5, 5.0, 0.0, 1.8)
	)
	var planner := ClassicPlanner.new()
	var result := planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	case.equal(result.decision, "defend", "close faster pursuer triggers defend")
	case.check(
		absf(result.intent.lateral.lateral_target_norm) <= 1.0 + INTENT_TOLERANCE,
		"defend target stays inside the corridor"
	)
	case.check(result.intent.safety.corrections.is_empty(), "defend has no contact correction")
	case.check(
		result.intent.pace.target_speed_m_s >= 0.8 * obs.top_speed_m_s,
		"defend does not brake-check the pursuer"
	)
	case.check(result.command != null, "defend produces a command")
	if result.command != null:
		case.check(result.command.brake < 0.5, "defend is not a hard brake")
	case.measurements["defend_target_speed"] = result.intent.pace.target_speed_m_s
	return case.result()


func _case_recover_off_line_and_invalid_progress() -> Dictionary:
	var case := Case.new()
	case.name = "recover_off_line_and_invalid_progress"

	var corridor := free_observation().corridor_half_width_m()
	var off_obs := free_observation(600, "rookie")
	off_obs.ego_lane_offset_m = corridor + 1.0
	var off_planner := ClassicPlanner.new()
	var off := off_planner.plan(off_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(off.decision, "recover", "off-line car recovers")
	case.close(off.intent.lateral.lateral_target_norm, 0.0, INTENT_TOLERANCE, "recovery targets the centre")
	case.check(off.intent.pace.pace_norm < 0.6, "recovery reduces pace")
	case.check(not off.intent.safety.emergency.substituted, "valid off-line recovery is not an emergency")
	case.check(off.command != null, "recovery produces a command")
	if off.command != null:
		case.check(
			signf(off.command.steer) == -signf(off_obs.ego_lane_offset_m),
			"recovery steers back toward the centre"
		)

	var invalid_obs := free_observation(600, "rookie")
	invalid_obs.ego_valid_progress = false
	var invalid_planner := ClassicPlanner.new()
	var invalid := invalid_planner.plan(invalid_obs, ClassicPlanner.Personality.BALANCED)
	case.check(not invalid.accepted, "invalid progress direction is refused")
	case.equal(invalid.refusal_label, "emergency_stop", "invalid progress refusal label")
	case.check(invalid.intent.safety.emergency.substituted, "invalid progress is an emergency substitution")
	case.equal(
		invalid.intent.safety.emergency.reason,
		"invalid_progress_direction",
		"invalid progress reason"
	)
	case.check(invalid.command != null, "invalid progress still produces a safe command")
	if invalid.command != null:
		case.close(invalid.command.steer, 0.0, FLOAT_TOLERANCE, "invalid progress steers straight")
		case.close(invalid.command.throttle, 0.0, FLOAT_TOLERANCE, "invalid progress does not throttle")
		case.close(invalid.command.brake, 1.0, FLOAT_TOLERANCE, "invalid progress brakes to a stop")
	case.measurements["recovery_pace_norm"] = off.intent.pace.pace_norm
	return case.result()


func _case_safety_wall_and_capability_corrections() -> Dictionary:
	var case := Case.new()
	case.name = "safety_wall_and_capability_corrections"

	var obs := free_observation(600, "rookie")
	var planner := ClassicPlanner.new()
	var base := planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	case.check(base.accepted, "base plan accepted before crafted corrections")

	# Wall: force the proposed lateral target beyond the corridor.
	var wall_intent: Dictionary = base.intent.duplicate(true)
	var corridor := obs.corridor_half_width_m()
	wall_intent.lateral.lateral_target_norm = 1.5
	wall_intent.lateral.decoded_offset_m = 1.5 * corridor
	var wall_safety := ClassicPlanner.new().apply_safety(wall_intent, obs, ClassicPlanner.DifficultyProfile.from_label("rookie"))
	case.check(not wall_safety.emergency_substituted, "wall clamp is a correction, not an emergency")
	case.equal(wall_safety.corrections.size(), 1, "wall clamp records one correction")
	if wall_safety.corrections.size() == 1:
		var correction: Dictionary = wall_safety.corrections[0]
		case.equal(correction.field, "lateral.decoded_offset_m", "wall correction field")
		case.equal(correction.category, "road", "wall correction category")
		case.close(correction.proposed, 1.5 * corridor, INTENT_TOLERANCE, "wall proposed value")
		case.close(correction.applied, corridor, INTENT_TOLERANCE, "wall applied value")
		case.check(absf(float(correction.applied)) <= corridor + INTENT_TOLERANCE, "wall applied stays in corridor")
		case.close(
			float(wall_safety.intent.lateral.decoded_offset_m),
			float(correction.applied),
			INTENT_TOLERANCE,
			"wall decoded offset matches applied"
		)
		var expected_material := absf(float(correction.applied) - float(correction.proposed)) > 0.1 * obs.car_width_m
		case.equal(correction.material, expected_material, "wall materiality flag")

	# Physical capability: force a target speed beyond the top speed.
	var speed_intent: Dictionary = base.intent.duplicate(true)
	speed_intent.pace.target_speed_m_s = obs.top_speed_m_s + 20.0
	var speed_safety := ClassicPlanner.new().apply_safety(speed_intent, obs, ClassicPlanner.DifficultyProfile.from_label("rookie"))
	case.check(not speed_safety.emergency_substituted, "overspeed is a correction, not an emergency")
	case.equal(speed_safety.corrections.size(), 1, "overspeed records one correction")
	if speed_safety.corrections.size() == 1:
		var correction: Dictionary = speed_safety.corrections[0]
		case.equal(correction.field, "pace.target_speed_m_s", "overspeed correction field")
		case.equal(correction.category, "physical_capability", "overspeed correction category")
		case.close(correction.applied, obs.top_speed_m_s, INTENT_TOLERANCE, "overspeed applied value")
		case.close(
			float(speed_safety.intent.pace.target_speed_m_s),
			float(correction.applied),
			INTENT_TOLERANCE,
			"overspeed target matches applied"
		)
		var expected_material := absf(float(correction.applied) - float(correction.proposed)) / maxf(float(correction.proposed), 1.0) > 0.05
		case.equal(correction.material, expected_material, "overspeed materiality flag")
	case.measurements["wall_corridor_m"] = corridor
	return case.result()


func _case_safety_contact_softening_and_ram_refusal() -> Dictionary:
	var case := Case.new()
	case.name = "safety_contact_softening_and_ram_refusal"

	# Alongside neighbour: soften away from the proposed line.
	var obs := free_observation(600, "rookie")
	obs.neighbors.append(make_neighbor("ai.classic_1", 5.0, 0.0, -0.5, 0.0, 1.8))
	var planner := ClassicPlanner.new()
	var base := planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	var soft_intent: Dictionary = base.intent.duplicate(true)
	soft_intent.lateral.lateral_target_norm = 0.0
	soft_intent.lateral.decoded_offset_m = 0.0
	var soft_safety := ClassicPlanner.new().apply_safety(soft_intent, obs, ClassicPlanner.DifficultyProfile.from_label("rookie"))
	case.check(not soft_safety.emergency_substituted, "alongside contact is softened, not refused")
	case.check(soft_safety.corrections.size() >= 1, "alongside contact records a correction")
	if soft_safety.corrections.size() >= 1:
		var lateral_correction: Dictionary = {}
		for entry in soft_safety.corrections:
			if String(entry.field) == "lateral.decoded_offset_m":
				lateral_correction = entry
		case.equal(lateral_correction.field, "lateral.decoded_offset_m", "alongside correction field")
		case.equal(lateral_correction.category, "contact_rule", "alongside correction category")
		case.check(
			absf(float(lateral_correction.applied)) >= 1.0,
			"alongside correction moves at least one metre away"
		)
		case.close(
			float(soft_safety.intent.lateral.decoded_offset_m),
			float(lateral_correction.applied),
			INTENT_TOLERANCE,
			"alongside decoded offset matches applied"
		)

	# Deliberate ram shape: close, fast-closing car dead ahead with the intent
	# pointed at it. The safety layer must refuse.
	var ram_obs := free_observation(600, "rookie")
	ram_obs.neighbors.append(make_neighbor("ai.classic_1", 3.0, 0.0, -5.0, 0.0, 1.8))
	var ram_intent: Dictionary = base.intent.duplicate(true)
	ram_intent.lateral.lateral_target_norm = 0.0
	ram_intent.lateral.decoded_offset_m = 0.0
	ram_intent.pace.target_speed_m_s = ram_obs.top_speed_m_s
	var ram_safety := ClassicPlanner.new().apply_safety(ram_intent, ram_obs, ClassicPlanner.DifficultyProfile.from_label("rookie"))
	case.check(ram_safety.emergency_substituted, "deliberate ram shape is refused")
	case.equal(ram_safety.emergency_kind, "emergency_stop", "ram refusal kind")
	case.equal(ram_safety.emergency_reason, "contact_rule_intent_unsafe", "ram refusal reason")
	case.check(
		ram_safety.intent.commitment.interrupted,
		"ram refusal interrupts any commitment"
	)
	var ram_follow := ClassicPlanner.new().follow(ram_safety.intent, ram_obs, true)
	case.check(ram_follow.command != null, "ram refusal still produces a command")
	if ram_follow.command != null:
		case.close(ram_follow.command.steer, 0.0, FLOAT_TOLERANCE, "ram refusal steers straight")
		case.close(ram_follow.command.throttle, 0.0, FLOAT_TOLERANCE, "ram refusal does not throttle")
		case.close(ram_follow.command.brake, 1.0, FLOAT_TOLERANCE, "ram refusal brakes to a stop")
	case.measurements["soft_applied_offset"] = float(soft_safety.intent.lateral.decoded_offset_m)
	return case.result()


# A slow car closing on a leader that rolls backward along the route, closer
# than the follow gap: the leader's speed is the contact rule's bound, so it
# went negative (-1.6e-8 m/s in a Jolt race), the follower refused the
# negative target and the race ended with "planner failed". The bound stops at
# zero: the target is a stop, never a negative speed.
func _case_safety_contact_backward_leader_speed_floor() -> Dictionary:
	var case := Case.new()
	case.name = "safety_contact_backward_leader_speed_floor"
	var profile := ClassicPlanner.DifficultyProfile.from_label("rookie")
	for leader_speed in [-1.6e-8, -0.2]:
		var obs := free_observation(600, "rookie")
		obs.ego_speed_m_s = 0.6
		# Closing at 0.6 m/s: above the leader-closing threshold, below the
		# ram threshold, so the contact rule bounds the pace without refusing.
		obs.neighbors.append(make_neighbor("ai.classic_1", 2.5, 0.0, leader_speed - obs.ego_speed_m_s))
		var label := "leader speed %s" % str(leader_speed)
		var planner := ClassicPlanner.new()
		var plan := planner.plan(obs, ClassicPlanner.Personality.BALANCED)
		case.check(plan.command != null, label + ": plan produces a command, not a refusal (%s %s)" % [plan.refusal_label, plan.refusal_detail])
		if plan.intent.is_empty():
			continue
		var target := float(plan.intent.pace.target_speed_m_s)
		case.check(target >= 0.0, label + ": planned target speed is not negative (got %.12f)" % target)
		case.close(target, 0.0, FLOAT_TOLERANCE, label + ": planned target speed is a stop")
		var intent: Dictionary = plan.intent.duplicate(true)
		intent.pace.target_speed_m_s = obs.top_speed_m_s
		var safety := ClassicPlanner.new().apply_safety(intent, obs, profile)
		case.check(not safety.emergency_substituted, label + ": closing leader is bounded, not refused")
		var applied := float(safety.intent.pace.target_speed_m_s)
		case.check(applied >= 0.0, label + ": contact-rule target speed is not negative (got %.12f)" % applied)
		var pace_category := ""
		for entry in safety.corrections:
			if String(entry.field) == "pace.target_speed_m_s":
				pace_category = String(entry.category)
		case.equal(pace_category, "contact_rule", label + ": the pace correction is the contact rule")
		var follow := ClassicPlanner.new().follow(safety.intent, obs)
		case.check(follow.accepted, label + ": follower accepts the corrected intent (%s)" % follow.refusal_detail)
		case.measurements[label] = applied
	return case.result()


func _case_safety_invalid_progress_and_zero_width() -> Dictionary:
	var case := Case.new()
	case.name = "safety_invalid_progress_and_zero_width"

	var invalid_obs := free_observation(600, "rookie")
	invalid_obs.ego_valid_progress = false
	var invalid := ClassicPlanner.new().plan(invalid_obs, ClassicPlanner.Personality.BALANCED)
	case.check(not invalid.accepted, "invalid progress is refused")
	case.equal(invalid.refusal_label, "emergency_stop", "invalid progress refusal label")
	case.equal(
		invalid.intent.safety.emergency.reason,
		"invalid_progress_direction",
		"invalid progress emergency reason"
	)

	var zero_obs := free_observation(600, "rookie")
	zero_obs.road_width_m = zero_obs.car_width_m + 0.5
	var zero := ClassicPlanner.new().plan(zero_obs, ClassicPlanner.Personality.BALANCED)
	case.check(not zero.accepted, "zero usable width is refused")
	case.equal(zero.refusal_label, "invalid_observation", "zero width refusal label")
	case.check(zero.command != null, "zero width still produces a safe command")
	if zero.command != null:
		case.close(zero.command.brake, 1.0, FLOAT_TOLERANCE, "zero width brakes to a stop")

	var nan_obs := free_observation(600, "rookie")
	nan_obs.ego_speed_m_s = NAN
	var nan := ClassicPlanner.new().plan(nan_obs, ClassicPlanner.Personality.BALANCED)
	case.check(not nan.accepted, "nonfinite observation is refused")
	case.equal(nan.refusal_label, "invalid_observation", "nonfinite observation refusal label")
	return case.result()


func _case_difficulty_ordering() -> Dictionary:
	var case := Case.new()
	case.name = "difficulty_ordering"
	var profiles := [
		ClassicPlanner.DifficultyProfile.from_label("rookie"),
		ClassicPlanner.DifficultyProfile.from_label("racer"),
		ClassicPlanner.DifficultyProfile.from_label("expert"),
	]
	case.equal(profiles[0].traffic_age_ticks, 18, "rookie traffic age")
	case.equal(profiles[1].traffic_age_ticks, 12, "racer traffic age")
	case.equal(profiles[2].traffic_age_ticks, 7, "expert traffic age")
	case.check(
		profiles[0].traffic_age_ticks > profiles[1].traffic_age_ticks
		and profiles[1].traffic_age_ticks > profiles[2].traffic_age_ticks,
		"traffic age decreases with difficulty"
	)
	case.check(
		profiles[0].reaction_delay_decisions > profiles[1].reaction_delay_decisions
		and profiles[1].reaction_delay_decisions >= profiles[2].reaction_delay_decisions,
		"reaction delay decreases with difficulty"
	)
	case.check(
		profiles[0].speed_interval_fraction.x < profiles[1].speed_interval_fraction.x
		and profiles[1].speed_interval_fraction.x < profiles[2].speed_interval_fraction.x,
		"speed interval floor increases with difficulty"
	)
	case.check(
		profiles[0].speed_interval_fraction.y < profiles[1].speed_interval_fraction.y
		and profiles[1].speed_interval_fraction.y < profiles[2].speed_interval_fraction.y,
		"speed interval ceiling increases with difficulty"
	)
	case.check(
		profiles[0].desired_speed_profile_interval.x < profiles[1].desired_speed_profile_interval.x
		and profiles[1].desired_speed_profile_interval.x < profiles[2].desired_speed_profile_interval.x,
		"desired speed-profile floor increases with difficulty"
	)
	case.check(
		profiles[0].desired_speed_profile_interval.y < profiles[1].desired_speed_profile_interval.y
		and profiles[1].desired_speed_profile_interval.y < profiles[2].desired_speed_profile_interval.y,
		"desired speed-profile ceiling increases with difficulty"
	)

	var targets: Array[float] = []
	for profile in profiles:
		var obs := free_observation(600, profile.label)
		obs.traffic_age_ticks = profile.traffic_age_ticks
		var result := ClassicPlanner.new().plan(obs, ClassicPlanner.Personality.BALANCED)
		case.check(result.accepted, "%s free plan accepted" % profile.label)
		case.equal(result.intent.traffic_age_ticks, profile.traffic_age_ticks, "%s intent traffic age" % profile.label)
		case.close(
			result.intent.pace.speed_profile_interval_m_s.min,
			profile.speed_interval_fraction.x * obs.top_speed_m_s,
			SPEED_TOLERANCE,
			"%s interval floor decode" % profile.label
		)
		case.close(
			result.intent.pace.speed_profile_interval_m_s.max,
			profile.speed_interval_fraction.y * obs.top_speed_m_s,
			SPEED_TOLERANCE,
			"%s interval ceiling decode" % profile.label
		)
		case.equal(
			result.telemetry.desired_speed_profile_interval,
			[profile.desired_speed_profile_interval.x, profile.desired_speed_profile_interval.y],
			"%s telemetry reports the committed desired interval" % profile.label
		)
		targets.append(result.intent.pace.target_speed_m_s)
	case.check(
		targets[0] < targets[1] and targets[1] < targets[2],
		"target speed increases with difficulty (got %s)" % str(targets)
	)
	for target in targets:
		case.check(target <= TOP_SPEED_M_S + SPEED_TOLERANCE, "difficulty target stays within top speed")
	case.measurements["difficulty_targets"] = targets
	return case.result()


func _case_personality_ordering() -> Dictionary:
	var case := Case.new()
	case.name = "personality_ordering"
	var profiles := [
		ClassicPlanner.PersonalityProfile.preset(ClassicPlanner.Personality.CAUTIOUS),
		ClassicPlanner.PersonalityProfile.preset(ClassicPlanner.Personality.BALANCED),
		ClassicPlanner.PersonalityProfile.preset(ClassicPlanner.Personality.ASSERTIVE),
	]
	case.check(
		profiles[0].reaction_delay_offset > profiles[1].reaction_delay_offset
		and profiles[1].reaction_delay_offset >= profiles[2].reaction_delay_offset,
		"personality reaction offset ordering"
	)
	case.check(
		profiles[0].pace_scale < profiles[1].pace_scale
		and profiles[1].pace_scale < profiles[2].pace_scale,
		"personality pace scale ordering"
	)
	var targets: Array[float] = []
	var delays: Array[int] = []
	for profile in profiles:
		var obs := free_observation(600, "expert")
		obs.traffic_age_ticks = 7
		var result := ClassicPlanner.new().plan(obs, profile.personality)
		case.check(result.accepted, "%s free plan accepted" % profile.label)
		targets.append(result.intent.pace.target_speed_m_s)
		delays.append(int(result.telemetry.reaction_delay_decisions))
	case.check(
		targets[0] < targets[1] and targets[1] < targets[2],
		"personality target speed ordering (got %s)" % str(targets)
	)
	case.check(
		delays[0] > delays[1] and delays[1] >= delays[2],
		"personality reaction delay ordering (got %s)" % str(delays)
	)
	for target in targets:
		case.check(target <= TOP_SPEED_M_S + SPEED_TOLERANCE, "personality target stays within top speed")
		case.check(target >= 0.0, "personality target is nonnegative")
	case.measurements["personality_targets"] = targets
	return case.result()


func _case_determinism_and_nonmutation() -> Dictionary:
	var case := Case.new()
	case.name = "determinism_and_nonmutation"

	var obs := free_observation(600, "racer")
	obs.neighbors.append(make_neighbor("ai.classic_1", 22.0, 0.5, -4.0))
	obs.occupancy_left = 0.2
	obs.occupancy_right = 0.5
	var observation_snapshot := obs.copy()

	var first := plan_sequence(obs, 3, ClassicPlanner.Personality.BALANCED)
	var second := plan_sequence(obs, 3, ClassicPlanner.Personality.BALANCED)
	case.equal(first.size(), second.size(), "sequence lengths agree")
	for index in range(first.size()):
		case.equal(
			intent_json(first[index].intent),
			intent_json(second[index].intent),
			"intent %d is bit-identical across runs" % index
		)
		case.check(
			commands_equal(first[index].command, second[index].command),
			"command %d is bit-identical across runs" % index
		)

	# The planner must not mutate the caller's observation.
	case.equal(obs.ego_speed_m_s, observation_snapshot.ego_speed_m_s, "observation speed unchanged")
	case.equal(obs.ego_lane_offset_m, observation_snapshot.ego_lane_offset_m, "observation offset unchanged")
	case.equal(obs.neighbors.size(), observation_snapshot.neighbors.size(), "observation neighbours unchanged")
	case.equal(obs.sampled_tick, observation_snapshot.sampled_tick, "observation tick unchanged")

	# Mutating a returned command must not affect a later plan. Compare a
	# mutated planner's second decision with a control planner's second
	# decision on the same observation sequence.
	var control_planner := ClassicPlanner.new()
	control_planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	var control_second := control_planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	var mutation_planner := ClassicPlanner.new()
	var mutation_first := mutation_planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	if mutation_first.command != null:
		mutation_first.command.steer = 1.0
		mutation_first.command.throttle = 1.0
		mutation_first.command.brake = 1.0
	var mutation_second := mutation_planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	case.check(
		commands_equal(mutation_second.command, control_second.command),
		"mutating a returned command does not affect later plans"
	)
	return case.result()


func _case_commitment_hold_and_interruption() -> Dictionary:
	var case := Case.new()
	case.name = "commitment_hold_and_interruption"

	# Commit at tick 0, then the opportunity disappears: the 0.4 s minimum holds
	# the executed commitment at tick 12 and releases at tick 24.
	var commit_obs := free_observation(600, "expert")
	commit_obs.traffic_age_ticks = 7
	commit_obs.neighbors.append(make_neighbor("ai.classic_1", 20.0, 0.0, -5.0))
	commit_obs.occupancy_left = 0.1
	commit_obs.occupancy_right = 0.6
	var planner := ClassicPlanner.new()
	var first := planner.plan(commit_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(first.intent.commitment.label, "commit_pass", "first proposal commits")
	case.equal(first.intent.commitment.executed_label, "commit_pass", "first executed label commits")
	case.equal(first.intent.commitment.commit_started_tick, 600, "first commitment starts at its generated tick")
	case.close(first.intent.commitment.min_commitment_s, 0.4, FLOAT_TOLERANCE, "minimum commitment constant")

	var clear_obs := free_observation(612, "expert")
	clear_obs.traffic_age_ticks = 7
	var second := planner.plan(clear_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(second.intent.commitment.label, "follow", "second proposal follows")
	case.equal(second.intent.commitment.executed_label, "commit_pass", "second executed label holds the commitment")
	case.equal(second.intent.commitment.commit_started_tick, 600, "held commitment keeps its start tick")
	case.check(
		not second.intent.commitment.interrupted,
		"held commitment inside the minimum is not interrupted"
	)

	var release_obs := free_observation(624, "expert")
	release_obs.traffic_age_ticks = 7
	var third := planner.plan(release_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(third.intent.commitment.executed_label, "follow", "commitment releases at the 0.4 s minimum")
	case.equal(third.intent.commitment.commit_started_tick, null, "released commitment has no start tick")

	# Hazard interruption: a close car forces an early release with a reason.
	var hazard_planner := ClassicPlanner.new()
	var hazard_first := hazard_planner.plan(commit_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(hazard_first.intent.commitment.executed_label, "commit_pass", "hazard scenario commits first")
	var hazard_obs := free_observation(612, "expert")
	hazard_obs.traffic_age_ticks = 7
	hazard_obs.neighbors.append(make_neighbor("ai.classic_1", 3.0, 0.0, -5.0))
	var hazard_second := hazard_planner.plan(hazard_obs, ClassicPlanner.Personality.BALANCED)
	case.check(
		hazard_second.intent.commitment.interrupted,
		"hazard interruption is recorded"
	)
	case.equal(
		hazard_second.intent.commitment.interruption_reason,
		"contact_rule_intent_unsafe",
		"hazard interruption reason"
	)
	case.equal(
		hazard_second.intent.commitment.executed_label,
		"wait",
		"hazard interruption releases the commitment"
	)
	case.equal(
		hazard_second.intent.commitment.commit_started_tick,
		null,
		"hazard interruption clears the start tick"
	)
	case.measurements["held_start_tick"] = second.intent.commitment.commit_started_tick
	return case.result()


func _case_drift_decode_and_retain() -> Dictionary:
	var case := Case.new()
	case.name = "drift_decode_and_retain"

	case.equal(ClassicPlanner.decode_commitment(-0.5), "follow", "commitment below -1/3 follows")
	case.equal(ClassicPlanner.decode_commitment(0.0), "wait", "commitment in the band waits")
	case.equal(ClassicPlanner.decode_commitment(0.5), "commit_pass", "commitment above +1/3 commits")
	case.equal(ClassicPlanner.decode_drift(0.5), "drift", "drift above +0.25")
	case.equal(ClassicPlanner.decode_drift(0.0), "retain", "drift between thresholds retains")
	case.equal(ClassicPlanner.decode_drift(-0.5), "grip", "drift below -0.25 grips")

	# Tight fast corner on high grip requests drift.
	var drift_obs := free_observation(600, "expert")
	drift_obs.traffic_age_ticks = 7
	drift_obs.ego_speed_m_s = 45.0
	drift_obs.road_curvature_50m = 0.03
	drift_obs.road_surface_grip_20m = 1.0
	var drift_result := ClassicPlanner.new().plan(drift_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(drift_result.intent.drift.label, "drift", "tight fast corner decodes drift")
	case.equal(drift_result.intent.drift.executed_preference, "drift", "drift preference executes")

	# Straight road requests grip.
	var grip_obs := free_observation(600, "expert")
	grip_obs.traffic_age_ticks = 7
	var grip_result := ClassicPlanner.new().plan(grip_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(grip_result.intent.drift.label, "grip", "straight road decodes grip")
	case.equal(grip_result.intent.drift.executed_preference, "grip", "grip preference executes")

	# Mild corner proposes retain; valid history keeps the prior preference.
	var retain_obs := free_observation(612, "expert")
	retain_obs.traffic_age_ticks = 7
	retain_obs.road_curvature_50m = 0.01
	var retain_planner := ClassicPlanner.new()
	var retain_first := retain_planner.plan(drift_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(retain_first.intent.drift.executed_preference, "drift", "prior drift preference set")
	var retain_second := retain_planner.plan(retain_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(retain_second.intent.drift.label, "retain", "mild corner decodes retain")
	case.equal(
		retain_second.intent.drift.executed_preference,
		"drift",
		"retain keeps the prior drift preference"
	)

	# Post-reset masked history leaves nothing to retain.
	var reset_obs := free_observation(600, "expert")
	reset_obs.traffic_age_ticks = 7
	reset_obs.road_curvature_50m = 0.01
	reset_obs.reset_generation = 2
	reset_obs.history_valid = false
	reset_obs.post_reset_defaults_applied = true
	var reset_result := ClassicPlanner.new().plan(reset_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(reset_result.intent.drift.label, "retain", "masked scenario decodes retain")
	case.equal(reset_result.intent.drift.executed_preference, "none", "masked history executes none")
	case.equal(reset_result.intent.reset.history_valid, 0, "masked history recorded")
	case.equal(reset_result.intent.reset.reset_generation, 2, "reset generation recorded")
	case.equal(reset_result.intent.reset.defaults_applied, ["history"], "reset defaults recorded")
	return case.result()


func _case_intent_record_contract_shape() -> Dictionary:
	var case := Case.new()
	case.name = "intent_record_contract_shape"

	var scenarios := []
	var clear := free_observation(600, "rookie")
	scenarios.append(clear)
	var overtake := free_observation(612, "expert")
	overtake.traffic_age_ticks = 7
	overtake.neighbors.append(make_neighbor("ai.classic_1", 20.0, 0.0, -5.0))
	overtake.occupancy_left = 0.1
	overtake.occupancy_right = 0.6
	scenarios.append(overtake)
	var close := free_observation(624, "expert")
	close.traffic_age_ticks = 7
	close.neighbors.append(make_neighbor("ai.classic_1", 15.0, 0.0, -5.0))
	close.occupancy_left = 1.0
	close.occupancy_right = 1.0
	scenarios.append(close)

	var ids: Array[String] = []
	for scenario in scenarios:
		var result := ClassicPlanner.new().plan(scenario, ClassicPlanner.Personality.BALANCED)
		var intent := result.intent
		case.check(result.accepted, "scenario intent accepted")
		case.equal(intent.schema_version, "1.1.0", "intent schema version")
		case.equal(intent.intent_layout_revision, "tactical_intent_v1", "intent layout revision")
		case.equal(intent.producer.kind, "classic_planner", "producer kind")
		case.check(not String(intent.producer.producer_revision).is_empty(), "producer revision present")
		case.equal(intent.participant_id, scenario.participant_id, "participant id")
		case.equal(intent.source_observation_id, scenario.observation_id, "source observation id")
		case.equal(intent.difficulty, scenario.difficulty, "difficulty agrees with observation")
		case.equal(intent.style, scenario.style, "style agrees with observation")
		case.equal(intent.units.length, "m", "length unit")
		case.equal(intent.units.speed, "m/s", "speed unit")
		case.equal(intent.units.time, "s", "time unit")
		case.equal(intent.sampling.tactical_rate_hz, 5, "tactical rate")
		case.equal(intent.sampling.period_ticks, 12, "sampling period ticks")
		case.equal(intent.sampling.period_s, 0.2, "sampling period seconds")
		case.equal(intent.intent_age_ticks, intent.sampled_tick - intent.generated_tick, "age arithmetic")
		case.check(intent.intent_age_ticks >= 0, "age is nonnegative")
		case.check(intent.traffic_age_ticks >= 0 and intent.traffic_age_ticks <= 18, "traffic age bounded")
		case.equal(intent.safety.max_deferral_ticks, 0, "safety deferral is zero")
		case.equal(intent.commitment.min_commitment_s, 0.4, "minimum commitment constant")
		case.equal(intent.interpolation.enabled, true, "interpolation enabled")
		case.equal(intent.interpolation.window_s, 0.2, "interpolation window")

		# Lateral decode consistency.
		var corridor: float = scenario.corridor_half_width_m()
		case.close(intent.lateral.legal_corridor_half_width_m, corridor, INTENT_TOLERANCE, "corridor decode")
		case.check(
			absf(float(intent.lateral.lateral_target_norm)) <= 1.0 + INTENT_TOLERANCE,
			"lateral target in range"
		)
		var lateral_corrections := []
		for entry in intent.safety.corrections:
			if String(entry.field) == "lateral.decoded_offset_m":
				lateral_corrections.append(entry)
		if lateral_corrections.is_empty():
			case.close(
				float(intent.lateral.decoded_offset_m),
				float(intent.lateral.lateral_target_norm) * corridor,
				INTENT_TOLERANCE,
				"lateral decode consistency"
			)
		else:
			case.equal(lateral_corrections.size(), 1, "one lateral correction at most")
			case.close(
				float(intent.lateral.decoded_offset_m),
				float(lateral_corrections[0].applied),
				INTENT_TOLERANCE,
				"lateral decode matches applied correction"
			)
			case.close(
				float(lateral_corrections[0].proposed),
				float(intent.lateral.lateral_target_norm) * corridor,
				INTENT_TOLERANCE,
				"lateral correction proposed is the raw decode"
			)
		case.check(
			absf(float(intent.lateral.decoded_offset_m)) <= corridor + INTENT_TOLERANCE,
			"decoded offset stays in corridor"
		)

		# Pace decode consistency.
		var interval: Dictionary = intent.pace.speed_profile_interval_m_s
		case.check(float(interval.min) <= float(interval.max) + INTENT_TOLERANCE, "pace interval ordered")
		var pace_corrections := []
		for entry in intent.safety.corrections:
			if String(entry.field) == "pace.target_speed_m_s":
				pace_corrections.append(entry)
		if pace_corrections.is_empty():
			case.close(
				float(intent.pace.target_speed_m_s),
				float(interval.min) + float(intent.pace.pace_norm) * (float(interval.max) - float(interval.min)),
				SPEED_TOLERANCE,
				"pace decode consistency"
			)
		else:
			case.equal(pace_corrections.size(), 1, "one pace correction at most")
			case.close(
				float(intent.pace.target_speed_m_s),
				float(pace_corrections[0].applied),
				SPEED_TOLERANCE,
				"pace target matches applied correction"
			)
			case.close(
				float(pace_corrections[0].proposed),
				float(interval.min) + float(intent.pace.pace_norm) * (float(interval.max) - float(interval.min)),
				SPEED_TOLERANCE,
				"pace correction proposed is the pre-safety decode"
			)
		case.check(
			float(intent.pace.target_speed_m_s) >= 0.0
			and float(intent.pace.target_speed_m_s) <= scenario.top_speed_m_s + INTENT_TOLERANCE,
			"pace target within physical limits"
		)

		# Label thresholds.
		var raw_commit := float(intent.commitment.commitment_raw)
		var expected_label := "follow" if raw_commit < -1.0 / 3.0 else ("commit_pass" if raw_commit > 1.0 / 3.0 else "wait")
		case.equal(intent.commitment.label, expected_label, "commitment label threshold")
		var raw_drift := float(intent.drift.drift_raw)
		var expected_drift := "drift" if raw_drift > 0.25 else ("grip" if raw_drift < -0.25 else "retain")
		case.equal(intent.drift.label, expected_drift, "drift label threshold")
		case.check(
			intent.commitment.executed_label in ["follow", "wait", "commit_pass"],
			"executed commitment label enum"
		)
		case.check(
			intent.drift.executed_preference in ["drift", "grip", "none"],
			"executed drift preference enum"
		)
		if String(intent.commitment.executed_label) == "commit_pass":
			case.check(intent.commitment.commit_started_tick != null, "executing commitment has a start tick")
			case.check(
				int(intent.commitment.commit_started_tick) <= intent.generated_tick,
				"commitment start is not in the future"
			)
		else:
			case.equal(intent.commitment.commit_started_tick, null, "non-executing commitment has no start tick")
		if intent.commitment.interrupted:
			case.check(
				not String(intent.commitment.interruption_reason).is_empty(),
				"interruption has a reason"
			)
		else:
			case.equal(intent.commitment.interruption_reason, null, "no interruption has no reason")

		# Correction shape and materiality.
		var seen_fields := {}
		for entry in intent.safety.corrections:
			case.check(not seen_fields.has(entry.field), "one correction per field")
			seen_fields[entry.field] = true
			case.check(
				entry.category in ["road", "passing_room", "contact_rule", "physical_capability"],
				"correction category enum"
			)
			var change := absf(float(entry.applied) - float(entry.proposed))
			var material := false
			if String(entry.field) == "lateral.decoded_offset_m":
				material = change > 0.1 * scenario.car_width_m
			else:
				material = change / maxf(float(entry.proposed), 1.0) > 0.05
			case.equal(entry.material, material, "correction materiality")

		# Emergency coherence.
		var emergency: Dictionary = intent.safety.emergency
		if bool(emergency.substituted):
			case.check(not String(emergency.kind).is_empty(), "emergency has a kind")
			case.check(not String(emergency.reason).is_empty(), "emergency has a reason")
			case.check(emergency.tick != null, "emergency has a tick")
		else:
			case.equal(emergency.kind, null, "no emergency has no kind")
			case.equal(emergency.reason, null, "no emergency has no reason")

		ids.append(String(intent.intent_id))
	var unique_ids := {}
	for intent_id in ids:
		case.check(not unique_ids.has(intent_id), "intent id unique within the lab sequence")
		unique_ids[intent_id] = true
	return case.result()


func _case_calibration_reference_agreement() -> Dictionary:
	var case := Case.new()
	case.name = "calibration_reference_agreement"
	var labels := ["rookie", "racer", "expert"]
	var desired: Array[Vector2] = []
	for index in labels.size():
		var calibration: ClassicCalibration.DifficultyCalibration = (
			CalibrationScript.build_difficulty_calibration(index)
		)
		var profile := ClassicPlanner.DifficultyProfile.preset(index)
		var by_label := ClassicPlanner.DifficultyProfile.from_label(labels[index])
		case.equal(profile.difficulty, calibration.difficulty, "%s difficulty id" % labels[index])
		case.equal(profile.label, calibration.label, "%s label" % labels[index])
		case.equal(
			profile.traffic_age_ticks,
			calibration.traffic_age_ticks,
			"%s traffic age equals calibration" % labels[index]
		)
		case.equal(
			profile.traffic_age_ticks,
			calibration.perception_age_ticks,
			"%s perception age equals calibration" % labels[index]
		)
		case.equal(
			profile.reaction_delay_decisions,
			calibration.reaction_delay_decisions,
			"%s reaction delay equals calibration" % labels[index]
		)
		case.close(
			profile.pass_gap_m,
			calibration.pass_gap_m,
			FLOAT_TOLERANCE,
			"%s pass gap equals calibration" % labels[index]
		)
		case.close(
			profile.defend_gap_m,
			calibration.defend_gap_m,
			FLOAT_TOLERANCE,
			"%s defend gap equals calibration" % labels[index]
		)
		case.equal(
			profile.desired_speed_profile_interval,
			calibration.desired_speed_fraction,
			"%s desired speed-profile interval equals calibration" % labels[index]
		)
		# The planner's pace envelope is a distinct top-speed-fraction
		# parameterization; it is pinned to its documented local constant rather
		# than to the reference-profile interval.
		case.equal(
			profile.speed_interval_fraction,
			ClassicPlanner.PACE_ENVELOPE_FRACTION[profile.label],
			"%s pace envelope stays the documented local value" % labels[index]
		)
		# Both public constructors must decode every profile field identically.
		case.equal(by_label.difficulty, profile.difficulty, "%s from_label difficulty id" % labels[index])
		case.equal(by_label.label, profile.label, "%s from_label label" % labels[index])
		case.equal(by_label.traffic_age_ticks, profile.traffic_age_ticks, "%s from_label traffic age" % labels[index])
		case.equal(by_label.reaction_delay_decisions, profile.reaction_delay_decisions, "%s from_label reaction delay" % labels[index])
		case.close(by_label.pass_gap_m, profile.pass_gap_m, FLOAT_TOLERANCE, "%s from_label pass gap" % labels[index])
		case.close(by_label.defend_gap_m, profile.defend_gap_m, FLOAT_TOLERANCE, "%s from_label defend gap" % labels[index])
		case.equal(by_label.desired_speed_profile_interval, profile.desired_speed_profile_interval, "%s from_label desired interval" % labels[index])
		case.equal(by_label.speed_interval_fraction, profile.speed_interval_fraction, "%s from_label pace envelope" % labels[index])
		case.measurements["%s_decoded_profile" % labels[index]] = {
			"difficulty": profile.difficulty,
			"traffic_age_ticks": profile.traffic_age_ticks,
			"perception_age_ticks": calibration.perception_age_ticks,
			"reaction_delay_decisions": profile.reaction_delay_decisions,
			"pass_gap_m": profile.pass_gap_m,
			"defend_gap_m": profile.defend_gap_m,
			"desired_speed_profile_interval": [
				profile.desired_speed_profile_interval.x,
				profile.desired_speed_profile_interval.y,
			],
		}
		desired.append(profile.desired_speed_profile_interval)

	case.check(
		desired[0].x < desired[1].x and desired[1].x < desired[2].x,
		"desired speed-profile floor increases with difficulty"
	)
	case.check(
		desired[0].y < desired[1].y and desired[1].y < desired[2].y,
		"desired speed-profile ceiling increases with difficulty"
	)
	case.check(
		desired[0].x > 0.0 and desired[2].y <= 1.0,
		"desired speed-profile intervals stay within (0, 1]"
	)

	# The three planner personality presets are field-by-field calibration
	# slots.
	var personality_pairs := [
		[ClassicPlanner.Personality.CAUTIOUS, 0, "cautious"],
		[ClassicPlanner.Personality.BALANCED, 1, "balanced"],
		[ClassicPlanner.Personality.ASSERTIVE, 2, "assertive"],
	]
	for pair in personality_pairs:
		var preset: ClassicPlanner.PersonalityProfile = (
			ClassicPlanner.PersonalityProfile.preset(pair[0])
		)
		var calibration: ClassicCalibration.PersonalityCalibration = (
			CalibrationScript.build_personality_calibration(pair[1])
		)
		case.equal(preset.personality, calibration.personality, "%s personality id" % pair[2])
		case.equal(preset.label, calibration.label, "%s personality label" % pair[2])
		case.equal(
			preset.reaction_delay_offset,
			calibration.reaction_delay_offset,
			"%s reaction offset equals calibration" % pair[2]
		)
		case.close(
			preset.pace_scale,
			calibration.pace_scale,
			FLOAT_TOLERANCE,
			"%s pace scale equals calibration" % pair[2]
		)
		case.close(
			preset.pass_gap_scale,
			calibration.pass_gap_scale,
			FLOAT_TOLERANCE,
			"%s pass-gap scale equals calibration" % pair[2]
		)
		case.measurements["%s_decoded_profile" % pair[2]] = {
			"personality": preset.personality,
			"reaction_delay_offset": preset.reaction_delay_offset,
			"pace_scale": preset.pace_scale,
			"pass_gap_scale": preset.pass_gap_scale,
		}

	# The fourth calibration slot stays provisional and outside the planner enum.
	var reserved: ClassicCalibration.PersonalityCalibration = (
		CalibrationScript.build_personality_calibration(CalibrationScript.PERSONALITY_RESERVED)
	)
	case.equal(reserved.label, "reserved", "fourth slot keeps its provisional label")
	case.check(not reserved.planner_preset, "fourth slot is not a planner preset")
	case.check(
		not reserved.final_personality,
		"fourth slot is not finalized"
	)
	case.measurements["desired_intervals"] = desired
	return case.result()


func _case_physical_limits_identical_across_difficulties() -> Dictionary:
	var case := Case.new()
	case.name = "physical_limits_identical_across_difficulties"
	var recipe := read_json("res://content/cars/starter/comet.json")
	case.check(not recipe.is_empty(), "committed starter recipe exists")
	if recipe.is_empty():
		return case.result()
	var built: Dictionary = CalibrationScript.build_physical_limits(recipe)
	case.check(bool(built["ok"]), "starter recipe maps to physical limits")
	if not bool(built["ok"]):
		return case.result()
	var limits: ClassicCalibration.PhysicalLimits = built["limits"]
	case.close(limits.top_speed_m_s, 222.0 / 3.6, FLOAT_TOLERANCE, "committed top speed")

	var path := CalibrationScript.build_reference_path()
	case.check(path.is_valid(), "committed reference path is valid")
	var fingerprints: Array[String] = []
	var lap_times: Array[float] = []
	for index in range(3):
		var cell := CalibrationScript.calibrate_cell(
			path, limits, index, ClassicPlanner.Personality.BALANCED
		)
		case.equal(
			cell.difficulty_label,
			ClassicPlanner.DifficultyProfile.preset(index).label,
			"cell %d difficulty label" % index
		)
		case.equal(
			cell.runs.size(),
			CalibrationScript.RUNS_PER_CELL,
			"cell %d run count" % index
		)
		case.check(cell.physical_limits != null, "cell %d carries physical limits" % index)
		if cell.physical_limits != null:
			case.check(
				cell.physical_limits.same_as(limits),
				"cell %d physical limits identical to the committed record" % index
			)
			fingerprints.append(cell.physical_limits.fingerprint())
		for run in cell.runs:
			case.check(run.completed, "cell %d run completes" % index)
			case.check(run.refusal.is_empty(), "cell %d run has no refusal" % index)
			case.check(
				run.target_profile_max_m_s <= limits.top_speed_m_s + SPEED_TOLERANCE,
				"cell %d target profile within top speed" % index
			)
		lap_times.append(cell.median_lap_time_s)
	case.equal(fingerprints.size(), 3, "three cell fingerprints collected")
	if fingerprints.size() == 3:
		case.equal(fingerprints[0], fingerprints[1], "rookie/racer physical limits match")
		case.equal(fingerprints[1], fingerprints[2], "racer/expert physical limits match")

	# The planner itself must not gain per-difficulty physical coefficients: the
	# same observation clamps to the same physical top speed for every
	# difficulty.
	var labels := ["rookie", "racer", "expert"]
	for label in labels:
		var obs := free_observation(600, label)
		var result := ClassicPlanner.new().plan(obs, ClassicPlanner.Personality.BALANCED)
		case.check(result.accepted, "%s plan accepted for the limit probe" % label)
		case.check(
			result.intent.pace.target_speed_m_s <= obs.top_speed_m_s + INTENT_TOLERANCE,
			"%s target speed respects the physical top speed" % label
		)

	var rebuilt: Dictionary = CalibrationScript.build_physical_limits(recipe)
	case.check(bool(rebuilt["ok"]), "physical-limit build is repeatable")
	if bool(rebuilt["ok"]):
		var copy: ClassicCalibration.PhysicalLimits = rebuilt["limits"]
		case.check(copy.same_as(limits), "repeated build is byte-identical")
	case.measurements["physical_top_speed_m_s"] = limits.top_speed_m_s
	case.measurements["physical_fingerprints"] = fingerprints
	case.measurements["median_lap_times_s"] = lap_times
	return case.result()


func _case_no_ram_negative_control() -> Dictionary:
	var case := Case.new()
	case.name = "no_ram_negative_control"

	# A close, fast-closing leader with both corridors blocked must not be
	# committed, rammed or steered into.
	var obs := free_observation(600, "rookie")
	obs.neighbors.append(make_neighbor("ai.classic_1", 3.0, 0.0, -5.0))
	obs.occupancy_left = 1.0
	obs.occupancy_right = 1.0
	var planner := ClassicPlanner.new()
	var result := planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	case.check(not result.accepted, "close blocked leader is refused by the safety layer")
	case.equal(result.refusal_label, "emergency_stop", "close blocked leader refusal label")
	case.check(
		result.intent.safety.emergency.substituted,
		"close blocked leader is an emergency substitution"
	)
	case.check(
		result.intent.commitment.executed_label != "commit_pass",
		"close blocked leader never executes a pass commitment"
	)
	case.check(result.command != null, "close blocked leader produces a safe command")
	if result.command != null:
		case.close(result.command.throttle, 0.0, FLOAT_TOLERANCE, "no-ram control does not throttle")
		case.close(result.command.brake, 1.0, FLOAT_TOLERANCE, "no-ram control brakes")
		case.close(result.command.steer, 0.0, FLOAT_TOLERANCE, "no-ram control does not steer into the car")

	# A slower leader in the open is never proposed as a commit into its side:
	# the pass target keeps a legal lateral separation.
	var open_obs := free_observation(600, "expert")
	open_obs.traffic_age_ticks = 7
	open_obs.neighbors.append(make_neighbor("ai.classic_1", 20.0, 0.0, -5.0))
	open_obs.occupancy_left = 0.1
	open_obs.occupancy_right = 0.6
	var open_planner := ClassicPlanner.new()
	var open_result := open_planner.plan(open_obs, ClassicPlanner.Personality.BALANCED)
	case.equal(open_result.decision, "overtake_left", "open pass is a left overtake")
	case.check(
		absf(float(open_result.intent.lateral.decoded_offset_m)) >= 1.0,
		"open pass keeps a lateral separation"
	)
	case.check(
		open_result.intent.safety.corrections.is_empty(),
		"open pass needs no contact correction"
	)
	case.measurements["no_ram_command_brake"] = result.command.brake if result.command != null else -1.0
	return case.result()


func _case_follower_seam_matches_intent() -> Dictionary:
	var case := Case.new()
	case.name = "follower_seam_matches_intent"

	var obs := free_observation(600, "rookie")
	obs.ego_lane_offset_m = -1.0
	obs.ego_heading_error_rad = 0.0
	var planner := ClassicPlanner.new()
	var result := planner.plan(obs, ClassicPlanner.Personality.BALANCED)
	case.check(result.accepted, "follower seam scenario accepted")
	case.check(result.command != null, "follower seam produces a command")
	if result.command != null:
		case.check(result.command.is_normalized(), "follower command is normalized")
		case.close(result.command.handbrake, 0.0, FLOAT_TOLERANCE, "follower leaves handbrake off")
		case.check(
			(result.command.throttle > 0.0) != (result.command.brake > 0.0),
			"throttle and brake are exclusive"
		)
		case.close(
			result.command.steer,
			clampf(
				1.5
				* atan2(
					0.0 - obs.ego_lane_offset_m,
					result.telemetry.follower.lookahead_m
				),
				-1.0,
				1.0
			),
			1e-4,
			"steer matches the fixed bearing law"
		)
		case.close(
			result.telemetry.follower.target_speed_m_s,
			result.intent.pace.target_speed_m_s,
			SPEED_TOLERANCE,
			"follower target speed matches the intent decode"
		)
		case.check(result.telemetry.follower.lookahead_m > 0.0, "follower lookahead positive")
		case.close(
			result.command.throttle,
			clampf(0.4 * result.telemetry.follower.speed_error_m_s, 0.0, 1.0),
			1e-4,
			"throttle matches the fixed speed law"
		)

	# A right offset produces positive steer; a left offset negative steer.
	var right_obs := free_observation(600, "rookie")
	right_obs.ego_lane_offset_m = 1.0
	var right_result := ClassicPlanner.new().plan(right_obs, ClassicPlanner.Personality.BALANCED)
	case.check(
		right_result.command != null and right_result.command.steer < 0.0,
		"car right of the line steers left back to it"
	)
	var left_obs := free_observation(600, "rookie")
	left_obs.ego_lane_offset_m = -1.0
	var left_result := ClassicPlanner.new().plan(left_obs, ClassicPlanner.Personality.BALANCED)
	case.check(
		left_result.command != null and left_result.command.steer > 0.0,
		"car left of the line steers right back to it"
	)
	case.measurements["seam_lookahead_m"] = result.telemetry.follower.lookahead_m
	return case.result()


func _case_source_observation_record_roundtrip() -> Dictionary:
	var case := Case.new()
	case.name = "source_observation_record_roundtrip"
	var context := make_context(10.0, 1.7, 60.0, 5.0)
	var features := {
		0: 0.5,
		6: 1.0,
		11: 1.0,
		14: 0.5,
		16: 0.5,
		10: 0.5,
		27: 0.5,
		32: 1.0,
		31: 0.6,
		29: -0.125,
		28: 0.0,
	}
	var record := make_record(
		context, features, {}, PARTICIPANT, "rookie", "none", 700, 18
	)
	var obs := ClassicPlanner.ClassicObservation.from_record(record, context)
	case.check(obs.is_valid(), "round-trip observation is valid")
	var result := ClassicPlanner.new().plan(obs, ClassicPlanner.Personality.BALANCED)
	case.check(result.accepted, "round-trip plan accepted")
	case.equal(result.intent.source_observation_id, record.observation_id, "intent source id")
	case.equal(result.intent.participant_id, record.participant_id, "intent participant")
	case.equal(result.intent.difficulty, record.difficulty, "intent difficulty")
	case.equal(result.intent.style, record.style, "intent style")
	case.equal(result.intent.traffic_age_ticks, 18, "intent traffic age")
	case.equal(result.intent.generated_tick, record.sampled_tick, "intent generated tick")
	case.check(result.command != null, "round-trip plan produces a command")
	case.measurements["roundtrip_decision"] = result.decision
	return case.result()
