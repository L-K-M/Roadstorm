class_name ClassicPlanner
extends RefCounted
## Pure, deterministic Classic tactical planner for the M4.2 slice.
##
## This is a DECISION/CONTROL component only. It consumes a `ClassicObservation`
## (the documented physical-unit equivalent of the committed shared observation
## record; see `ClassicObservation.from_record`) plus explicit difficulty and
## personality inputs, and produces:
##
##   1. a `TacticalIntent` record dictionary in the committed
##      `schemas/intent/tactical_intent.schema.json` shape;
##   2. a safety-layer result that clamps or refuses that intent;
##   3. one normalized `DriverCommand` through the fixed `CalibrationDriver`
##      follower seam.
##
## It owns no scene, body, clock, RNG, file or network. The same observation
## sequence and planner state always produce the same intent and command.
## Difficulty changes the delayed traffic age, the reaction delay and the
## committed desired speed-profile interval; personality changes reaction and
## pace within the same physical limits. Difficulty and personality profile
## construction reads `ClassicCalibration`, so the committed references are the
## single source of truth. The planner's own top-speed-fraction pace envelope
## (`PACE_ENVELOPE_FRACTION`) is a distinct provisional parameterization; see
## that constant for why the desired interval is carried and reported rather
## than decoded into the 5 Hz pace target.
##
## Deliberately not integrated here: DriveLab, a scene, the 60 Hz per-tick
## safety loop, motor/drift execution and the seeded race harness. Safety
## corrections are computed at the 5 Hz decision cadence in this slice, and
## `safety.interventions.ticks` records the decision tick that applied them.
## Drift is emitted as a preference only; legal drift entry remains the motor's
## concern and the follower seam leaves `handbrake` at zero.

# --- Contract constants (schemas/intent/tactical_intent.schema.json) --------
const PLANNER_ID := &"classic_planner"
const PLANNER_VERSION := "0.1.0_m4_2_slice"
const INTENT_SCHEMA_VERSION := "1.1.0"
const INTENT_LAYOUT_REVISION := &"tactical_intent_v1"

const TACTICAL_RATE_HZ := 5.0
const PERIOD_TICKS := 12
const PERIOD_S := 0.2
const INTENT_STALENESS_TICKS := 12
const COMMITMENT_MIN_S := 0.4
const COMMITMENT_MIN_TICKS := 24
const COMMITMENT_FOLLOW_BELOW := -1.0 / 3.0
const COMMITMENT_COMMIT_ABOVE := 1.0 / 3.0
const DRIFT_ABOVE := 0.25
const DRIFT_BELOW := -0.25
const LATERAL_MARGIN_M := 0.5
const MATERIAL_LANE_CHANGE_CAR_WIDTHS := 0.1
const MATERIAL_SPEED_CHANGE_FRACTION := 0.05
const MAX_DEFERRAL_TICKS := 0

# Fixed export latency used by this slice so `intent_age_ticks` is exercised.
const EXPORT_LATENCY_TICKS := 4

# Provisional top-speed-fraction pace envelope. This is the planner's own
# pacing parameterization, deliberately distinct from the committed desired
# speed-profile interval, which is a fraction of the CalibrationDriver
# reference profile (docs/GAME_DESIGN.md; ClassicCalibration). Converting one
# into the other needs the reference path/profile and a station, which the
# pure 5 Hz planner does not observe; reconciling them is an M4.3 integration
# decision. Until then the planner reports the committed desired interval in
# its telemetry instead of guessing a scaling onto this envelope.
const PACE_ENVELOPE_FRACTION := {
	"rookie": Vector2(0.70, 0.82),
	"racer": Vector2(0.80, 0.90),
	"expert": Vector2(0.88, 0.98),
}

# Traffic/decision windows. Provisional laboratory values, not M4.3 tuning.
const NEIGHBOR_AHEAD_M := 70.0
const NEIGHBOR_BEHIND_M := 35.0
const LEADER_MIN_CLOSING_M_S := 0.5
const PURSUER_MIN_CLOSING_M_S := 0.5
const CONTACT_ROUTE_WINDOW_M := 12.0
const CONTACT_LATERAL_MARGIN_M := 0.3
const RAM_GAP_M := 4.0
const RAM_CLOSING_M_S := 2.0
const MIN_PASS_GAP_M := 8.0
const MIN_PASS_TTC_S := 2.0
const CLOSING_ROUTE_WINDOW_M := 40.0
const MIN_FOLLOW_GAP_M := 4.0
const FOLLOW_TIME_S := 3.0
const CORNER_PACE_MIN := 0.55
const SURFACE_PACE_FLOOR := 0.7
const CORRECTION_EPS := 1e-9
const SEAM_PATH_VERSION := "roadstorm.classic_planner.seam.v1_test_only"

const CarStateScript = preload("res://src/simulation/car_state.gd")
const CalibrationDriverScript = preload("res://src/calibration/calibration_driver.gd")
const DriverCommandScript = preload("res://src/simulation/driver_command.gd")


enum Difficulty { ROOKIE, RACER, EXPERT }
enum Style { NONE, SURGE, SWITCH }
enum Personality { CAUTIOUS, BALANCED, ASSERTIVE }
enum Decision {
	FOLLOW_LINE,
	OVERTAKE_LEFT,
	OVERTAKE_RIGHT,
	DEFEND,
	RECOVER,
	FOLLOW_LEADER,
}
enum SafetyCategory { ROAD, PASSING_ROOM, CONTACT_RULE, PHYSICAL_CAPABILITY }
enum EmergencyKind { EMERGENCY_STOP, RESET, CLASSIC_FALLBACK }
enum Refusal {
	NONE,
	INVALID_OBSERVATION,
	INVALID_CONTEXT,
	NONFINITE_INTENT,
	EMERGENCY_STOP,
	INVALID_OUTPUT,
}


## Per-difficulty inputs built from `ClassicCalibration`'s committed
## references. `desired_speed_profile_interval` is the calibration's desired
## fraction of the CalibrationDriver reference profile; `speed_interval_fraction`
## is the planner's provisional top-speed-fraction pace envelope used by the
## 5 Hz pace decode (`PACE_ENVELOPE_FRACTION`). The two are not the same
## parameterization and are not silently equated.
class DifficultyProfile extends RefCounted:
	var difficulty := Difficulty.ROOKIE
	var label := "rookie"
	var traffic_age_ticks := 18
	var reaction_delay_decisions := 2
	var pass_gap_m := 20.0
	var defend_gap_m := 16.0
	var desired_speed_profile_interval := Vector2(0.85, 0.90)
	var speed_interval_fraction := Vector2(0.70, 0.82)


	static func preset(p_difficulty: int) -> DifficultyProfile:
		var calibration: ClassicCalibration.DifficultyCalibration = (
			ClassicCalibration.build_difficulty_calibration(p_difficulty)
		)
		var profile := DifficultyProfile.new()
		profile.difficulty = calibration.difficulty
		profile.label = calibration.label
		profile.traffic_age_ticks = calibration.traffic_age_ticks
		profile.reaction_delay_decisions = calibration.reaction_delay_decisions
		profile.pass_gap_m = calibration.pass_gap_m
		profile.defend_gap_m = calibration.defend_gap_m
		profile.desired_speed_profile_interval = calibration.desired_speed_fraction
		profile.speed_interval_fraction = PACE_ENVELOPE_FRACTION[profile.label]
		return profile


	static func from_label(p_label: String) -> DifficultyProfile:
		match p_label:
			"racer":
				return preset(Difficulty.RACER)
			"expert":
				return preset(Difficulty.EXPERT)
			_:
				return preset(Difficulty.ROOKIE)


## Personality inputs built from `ClassicCalibration`'s committed slots. The
## calibration also carries a provisional fourth `reserved` slot; the planner
## enum defines only cautious/balanced/assertive, so `reserved` remains
## provisional and is never selected by the planner's own `Personality` enum.
class PersonalityProfile extends RefCounted:
	var personality := Personality.BALANCED
	var label := "balanced"
	var reaction_delay_offset := 0
	var pace_scale := 1.0
	var pass_gap_scale := 1.0


	static func preset(p_personality: int) -> PersonalityProfile:
		var calibration_index := p_personality
		if (
			p_personality != Personality.CAUTIOUS
			and p_personality != Personality.ASSERTIVE
			and p_personality != ClassicCalibration.PERSONALITY_RESERVED
		):
			calibration_index = Personality.BALANCED
		var calibration: ClassicCalibration.PersonalityCalibration = (
			ClassicCalibration.build_personality_calibration(calibration_index)
		)
		var profile := PersonalityProfile.new()
		profile.personality = calibration.personality
		profile.label = calibration.label
		profile.reaction_delay_offset = calibration.reaction_delay_offset
		profile.pace_scale = calibration.pace_scale
		profile.pass_gap_scale = calibration.pass_gap_scale
		return profile


## One delayed-traffic neighbour in road-plane units. `route_gap_m` is positive
## ahead; `lateral_gap_m` is positive to the right of this car; relative speeds
## are neighbour minus ego.
class Neighbor extends RefCounted:
	var participant_id := ""
	var route_gap_m := 0.0
	var lateral_gap_m := 0.0
	var rel_forward_speed_m_s := 0.0
	var rel_lateral_speed_m_s := 0.0
	var width_m := 1.8


	func is_finite() -> bool:
		return (
			ClassicPlanner._finite(route_gap_m)
			and ClassicPlanner._finite(lateral_gap_m)
			and ClassicPlanner._finite(rel_forward_speed_m_s)
			and ClassicPlanner._finite(rel_lateral_speed_m_s)
			and ClassicPlanner._finite(width_m)
			and width_m > 0.0
		)


	func copy() -> Neighbor:
		var neighbour := Neighbor.new()
		neighbour.participant_id = participant_id
		neighbour.route_gap_m = route_gap_m
		neighbour.lateral_gap_m = lateral_gap_m
		neighbour.rel_forward_speed_m_s = rel_forward_speed_m_s
		neighbour.rel_lateral_speed_m_s = rel_lateral_speed_m_s
		neighbour.width_m = width_m
		return neighbour


## Documented physical-unit equivalent of the shared observation record.
##
## The committed observation schema's index-4 `usable half-width` divisor is an
## explicit blocking unknown, so this slice does not guess it for planning: the
## caller supplies `ego_lane_offset_m` directly. `from_record` decodes every
## ratified feature and uses `raw_inputs["4"]` when present, otherwise the
## caller's declared `usable_half_width_m` convention. All other fields map
## one-to-one onto `schemas/observation/observation_record.schema.json`.
class ClassicObservation extends RefCounted:
	var observation_id := ""
	var participant_id := ""
	var difficulty := "rookie"
	var style := "none"
	var sampled_tick := 0
	var traffic_snapshot_tick := 0
	var traffic_age_ticks := 0

	var road_width_m := 0.0
	var car_width_m := 0.0
	var top_speed_m_s := 0.0
	var usable_half_width_m := 0.0

	var ego_speed_m_s := 0.0
	var ego_lateral_speed_m_s := 0.0
	var ego_heading_error_rad := 0.0
	var ego_slip_rad := 0.0
	var ego_lane_offset_m := 0.0
	var ego_yaw_rate_rad_s := 0.0
	var ego_grounded := true
	var ego_valid_progress := true
	var ego_surface_grip := 1.0

	## Signed road curvature 50 m ahead in 1/m (0.01 is a 100 m radius).
	var road_curvature_50m := 0.0
	var road_width_20m := 0.0
	var road_surface_grip_20m := 1.0
	var road_grade_50m := 0.0

	var neighbors: Array[Neighbor] = []
	var occupancy_left := 0.0
	var occupancy_right := 0.0

	var history_previous_pass_side := 0
	var history_seconds_since_attempt := 0.0
	var history_recent_contact := false

	var reset_generation := 0
	var history_valid := true
	var post_reset_defaults_applied := false
	var fallback_active := false
	var fallback_reason := ""


	## Legal lateral corridor half-width: (road_width - car_width)/2 - 0.5 m.
	func corridor_half_width_m() -> float:
		return (road_width_m - car_width_m) * 0.5 - ClassicPlanner.LATERAL_MARGIN_M


	func copy() -> ClassicObservation:
		var observation := ClassicObservation.new()
		observation.observation_id = observation_id
		observation.participant_id = participant_id
		observation.difficulty = difficulty
		observation.style = style
		observation.sampled_tick = sampled_tick
		observation.traffic_snapshot_tick = traffic_snapshot_tick
		observation.traffic_age_ticks = traffic_age_ticks
		observation.road_width_m = road_width_m
		observation.car_width_m = car_width_m
		observation.top_speed_m_s = top_speed_m_s
		observation.usable_half_width_m = usable_half_width_m
		observation.ego_speed_m_s = ego_speed_m_s
		observation.ego_lateral_speed_m_s = ego_lateral_speed_m_s
		observation.ego_heading_error_rad = ego_heading_error_rad
		observation.ego_slip_rad = ego_slip_rad
		observation.ego_lane_offset_m = ego_lane_offset_m
		observation.ego_yaw_rate_rad_s = ego_yaw_rate_rad_s
		observation.ego_grounded = ego_grounded
		observation.ego_valid_progress = ego_valid_progress
		observation.ego_surface_grip = ego_surface_grip
		observation.road_curvature_50m = road_curvature_50m
		observation.road_width_20m = road_width_20m
		observation.road_surface_grip_20m = road_surface_grip_20m
		observation.road_grade_50m = road_grade_50m
		for neighbour in neighbors:
			observation.neighbors.append(neighbour.copy())
		observation.occupancy_left = occupancy_left
		observation.occupancy_right = occupancy_right
		observation.history_previous_pass_side = history_previous_pass_side
		observation.history_seconds_since_attempt = history_seconds_since_attempt
		observation.history_recent_contact = history_recent_contact
		observation.reset_generation = reset_generation
		observation.history_valid = history_valid
		observation.post_reset_defaults_applied = post_reset_defaults_applied
		observation.fallback_active = fallback_active
		observation.fallback_reason = fallback_reason
		return observation


	# Called for every plan and follow; builtin is_finite matches _finite.
	func is_valid() -> bool:
		if observation_id.is_empty() or participant_id.is_empty():
			return false
		if difficulty not in ["rookie", "racer", "expert"]:
			return false
		if style not in ["none", "surge", "switch"]:
			return false
		if sampled_tick < 0 or traffic_snapshot_tick < 0:
			return false
		if traffic_age_ticks < 0 or traffic_age_ticks > 18:
			return false
		if not is_finite(road_width_m) or road_width_m <= 0.0:
			return false
		if not is_finite(car_width_m) or car_width_m <= 0.0:
			return false
		if not is_finite(top_speed_m_s) or top_speed_m_s <= 0.0:
			return false
		if not is_finite(ego_speed_m_s):
			return false
		if not is_finite(ego_lateral_speed_m_s):
			return false
		if not is_finite(ego_heading_error_rad):
			return false
		if not is_finite(ego_slip_rad):
			return false
		if not is_finite(ego_lane_offset_m):
			return false
		if not is_finite(ego_yaw_rate_rad_s):
			return false
		if not is_finite(road_curvature_50m):
			return false
		if not is_finite(road_surface_grip_20m):
			return false
		if not is_finite(occupancy_left) or occupancy_left < 0.0 or occupancy_left > 1.0:
			return false
		if not is_finite(occupancy_right) or occupancy_right < 0.0 or occupancy_right > 1.0:
			return false
		for neighbour in neighbors:
			if not neighbour.is_finite():
				return false
		return true


	## Decode a committed observation record (`observation_record.schema.json`
	## shape) into the physical-unit input. `context` supplies `road_width_m`,
	## `car_width_m`, `top_speed_m_s` and optionally `usable_half_width_m`.
	static func from_record(record, context) -> ClassicObservation:
		var observation := ClassicObservation.new()
		if not (record is Dictionary) or not (context is Dictionary):
			return observation
		observation.observation_id = _as_string(record.get("observation_id", ""))
		observation.participant_id = _as_string(record.get("participant_id", ""))
		observation.difficulty = _as_string(record.get("difficulty", "rookie"))
		observation.style = _as_string(record.get("style", "none"))
		observation.sampled_tick = int(_as_float(record.get("sampled_tick", 0)))
		observation.traffic_snapshot_tick = int(
			_as_float(record.get("traffic_snapshot_tick", 0))
		)
		if record.has("traffic_age_ticks"):
			observation.traffic_age_ticks = int(_as_float(record.get("traffic_age_ticks", 0)))
		else:
			observation.traffic_age_ticks = max(
				0, observation.sampled_tick - observation.traffic_snapshot_tick
			)
		observation.road_width_m = _as_float(context.get("road_width_m", 0.0))
		observation.car_width_m = _as_float(context.get("car_width_m", 0.0))
		observation.top_speed_m_s = _as_float(context.get("top_speed_m_s", 0.0))
		observation.usable_half_width_m = _as_float(
			context.get("usable_half_width_m", observation.road_width_m * 0.5)
		)

		var features = record.get("feature_vector")
		if features is Array and features.size() >= 64:
			var raw_inputs = record.get("raw_inputs")
			observation.ego_speed_m_s = _as_float(features[0]) * observation.top_speed_m_s
			observation.ego_lateral_speed_m_s = _as_float(features[1]) * 20.0
			observation.ego_heading_error_rad = _as_float(features[2]) * PI
			observation.ego_slip_rad = _as_float(features[3]) * PI
			if raw_inputs is Dictionary and raw_inputs.has("4"):
				observation.ego_lane_offset_m = _as_float(raw_inputs["4"])
			else:
				observation.ego_lane_offset_m = (
					_as_float(features[4]) * observation.usable_half_width_m
				)
			observation.ego_yaw_rate_rad_s = _as_float(features[5]) * PI
			observation.ego_grounded = _as_float(features[6]) > 0.5
			observation.ego_valid_progress = _as_float(features[11]) > 0.5
			observation.ego_surface_grip = clampf(_as_float(features[10]) * 2.0, 0.0, 1.0)
			observation.road_width_20m = _as_float(features[14]) * 20.0
			observation.road_surface_grip_20m = clampf(
				_as_float(features[16]) * 2.0, 0.0, 1.0
			)
			# Feature 17 is signed curvature x 100 m (schema road_curvature_scale_m);
			# the planner consumes curvature in 1/m.
			observation.road_curvature_50m = _as_float(features[17]) / 100.0
			observation.road_grade_50m = _as_float(features[18]) * 0.12
			observation.occupancy_left = clampf(_as_float(features[62]), 0.0, 1.0)
			observation.occupancy_right = clampf(_as_float(features[63]), 0.0, 1.0)
			observation.history_previous_pass_side = clampi(
				int(round(_as_float(features[53]))), -1, 1
			)
			observation.history_seconds_since_attempt = clampf(
				_as_float(features[54]) * 3.0, 0.0, 3.0
			)
			observation.history_recent_contact = _as_float(features[56]) > 0.5
			var neighbour_ids = record.get("neighbor_ids")
			for slot in range(4):
				if _as_float(features[32 + slot * 6]) <= 0.5:
					continue
				var neighbour := Neighbor.new()
				if neighbour_ids is Array and slot < neighbour_ids.size():
					neighbour.participant_id = String(neighbour_ids[slot])
				else:
					neighbour.participant_id = "%s.slot%d" % [observation.participant_id, slot]
				neighbour.route_gap_m = _as_float(features[27 + slot * 6]) * 70.0
				neighbour.lateral_gap_m = _as_float(features[28 + slot * 6]) * 10.0
				neighbour.rel_forward_speed_m_s = (
					_as_float(features[29 + slot * 6]) * 40.0
				)
				neighbour.rel_lateral_speed_m_s = (
					_as_float(features[30 + slot * 6]) * 20.0
				)
				neighbour.width_m = _as_float(features[31 + slot * 6]) * 3.0
				observation.neighbors.append(neighbour)

		var masks = record.get("masks")
		if masks is Dictionary:
			observation.history_valid = (
				int(_as_float(masks.get("history_valid", 1))) != 0
			)
		var reset = record.get("reset")
		if reset is Dictionary:
			observation.reset_generation = int(
				_as_float(reset.get("reset_generation", 0))
			)
			observation.post_reset_defaults_applied = bool(
				reset.get("post_reset_defaults_applied", false)
			)
		var fallback = record.get("fallback")
		if fallback is Dictionary:
			observation.fallback_active = bool(fallback.get("active", false))
			observation.fallback_reason = _as_string(fallback.get("reason", ""))
		return observation


	static func _as_string(value, default: String = "") -> String:
		if typeof(value) == TYPE_STRING:
			return value
		return default


	static func _as_float(value, default: float = 0.0) -> float:
		if typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT:
			return float(value)
		return default


## Per-participant planner state. The commitment hold, executed drift
## preference, reaction counter and reset generation live here, never in the
## observation or the intent record alone.
class PlannerState extends RefCounted:
	var reset_generation := 0
	var history_valid := true
	var post_reset_defaults_applied := false
	var executed_drift_preference := "grip"
	var executed_label := "wait"
	var commit_started_tick := -1
	var interrupted := false
	var interruption_reason := ""
	var pass_opportunity_decisions := 0
	var last_decision_tick := -1
	var previous_pass_side := 0

	func assign_from(other: PlannerState) -> void:
		reset_generation = other.reset_generation
		history_valid = other.history_valid
		post_reset_defaults_applied = other.post_reset_defaults_applied
		executed_drift_preference = other.executed_drift_preference
		executed_label = other.executed_label
		commit_started_tick = other.commit_started_tick
		interrupted = other.interrupted
		interruption_reason = other.interruption_reason
		pass_opportunity_decisions = other.pass_opportunity_decisions
		last_decision_tick = other.last_decision_tick
		previous_pass_side = other.previous_pass_side


## Reusable checkpoint for a not-yet-committed race proposal.
class PrecommitCheckpoint extends RefCounted:
	var state_ref: PlannerState
	var state_values := PlannerState.new()
	var state_saved := false
	var follow_path: CalibrationDriverScript.CalibrationPath
	var follow_tuning: CalibrationDriverScript.Tuning
	var follow_offset := NAN
	var follow_speed := NAN


## One tactical decision before intent decoding.
class DecisionPlan extends RefCounted:
	var decision := Decision.FOLLOW_LINE
	var reason := ""
	var lateral_target_norm := 0.0
	var pace_norm := 0.85
	var commitment_raw := -0.6
	var drift_raw := -0.5
	var pass_side := 0
	var leader_speed_m_s := 0.0
	var pass_opportunity := false


	func decision_label() -> String:
		match decision:
			Decision.OVERTAKE_LEFT:
				return "overtake_left"
			Decision.OVERTAKE_RIGHT:
				return "overtake_right"
			Decision.DEFEND:
				return "defend"
			Decision.RECOVER:
				return "recover"
			Decision.FOLLOW_LEADER:
				return "follow_leader"
			_:
				return "follow_line"


## Safety-layer outcome. `intent` is the corrected record; a refusal is
## recorded as an emergency substitution with the safe command produced by the
## follower seam.
class SafetyResult extends RefCounted:
	var refused := false
	var emergency_substituted := false
	var emergency_kind := ""
	var emergency_reason := ""
	var corrections: Array[Dictionary] = []
	var intervention_ticks: Array[int] = []
	var intent: Dictionary = {}
	var notes: Array[String] = []


## Follower-seam outcome: one normalized command or a specific refusal.
class FollowResult extends RefCounted:
	var accepted := false
	var emergency := false
	var command = null
	var refusal_code := 0
	var refusal_label := "none"
	var refusal_detail := ""
	var telemetry: Dictionary = {}


## One planner call: accepted intent, safety outcome and final command, with
## the proposed/decode/safety/command stages recorded separately.
class PlanResult extends RefCounted:
	var accepted := false
	var intent: Dictionary = {}
	var command = null
	var refusal_code := Refusal.NONE
	var refusal_label := "none"
	var refusal_detail := ""
	var decision := "follow_line"
	var telemetry: Dictionary = {}


var state := PlannerState.new()
var _follow_path: CalibrationDriverScript.CalibrationPath
var _follow_tuning: CalibrationDriverScript.Tuning
var _follow_offset := NAN
var _follow_speed := NAN
# Profiles are pure functions of their key and are only read while planning,
# so each planner reuses one instance per key instead of rebuilding the
# calibration records on every 5 Hz plan.
var _difficulty_key := ""
var _difficulty: DifficultyProfile = null
var _personality_key := 0
var _personality: PersonalityProfile = null


## Capture mutable planner data before a coordinated race tick. Only a plan
## call mutates the state object; following may also replace the cached path.
func checkpoint_precommit(target: PrecommitCheckpoint, will_plan: bool) -> void:
	target.state_ref = state
	target.state_saved = will_plan
	if will_plan:
		target.state_values.assign_from(state)
	target.follow_path = _follow_path
	target.follow_tuning = _follow_tuning
	target.follow_offset = _follow_offset
	target.follow_speed = _follow_speed


func restore_precommit(saved: PrecommitCheckpoint) -> void:
	state = saved.state_ref
	if saved.state_saved:
		state.assign_from(saved.state_values)
	_follow_path = saved.follow_path
	_follow_tuning = saved.follow_tuning
	_follow_offset = saved.follow_offset
	_follow_speed = saved.follow_speed


func _difficulty_profile(p_label: String) -> DifficultyProfile:
	if _difficulty == null or _difficulty_key != p_label:
		_difficulty = DifficultyProfile.from_label(p_label)
		_difficulty_key = p_label
	return _difficulty


func _personality_profile(p_personality: int) -> PersonalityProfile:
	if _personality == null or _personality_key != p_personality:
		_personality = PersonalityProfile.preset(p_personality)
		_personality_key = p_personality
	return _personality


## Clear all per-participant history and timers.
func reset() -> void:
	state = PlannerState.new()
	_follow_path = null
	_follow_tuning = null
	_follow_offset = NAN
	_follow_speed = NAN


# --- Public entry point -------------------------------------------------------

## Produce one 5 Hz Classic intent, apply the safety layer and follow it.
## `observation` is not mutated. `personality` is a `Personality` value.
func plan(observation: ClassicObservation, personality: int = Personality.BALANCED) -> PlanResult:
	if observation == null or not (observation is ClassicObservation):
		return _invalid_result(Refusal.INVALID_OBSERVATION, "observation must be a ClassicObservation")
	if not observation.is_valid():
		return _invalid_result(
			Refusal.INVALID_OBSERVATION, "observation has nonfinite or out-of-range fields"
		)
	var diff := _difficulty_profile(observation.difficulty)
	var pers := _personality_profile(personality)
	return _execute_plan(observation, diff, pers, _decide(observation, diff, pers), false)


## Decode four v2 intent actions through the same safety and follower pipeline.
## This public seam does not call Classic's tactical decision or rescale with
## Classic personality. Invalid actions refuse explicitly.
func plan_proposed(observation: ClassicObservation, action: Array) -> PlanResult:
	if observation == null or not (observation is ClassicObservation):
		return _invalid_result(Refusal.INVALID_OBSERVATION, "observation must be a ClassicObservation")
	if not observation.is_valid() or observation.corridor_half_width_m() <= 0.0:
		return _invalid_result(Refusal.INVALID_OBSERVATION, "invalid observation or legal corridor")
	if not _valid_intent_action(action):
		return _invalid_result(Refusal.INVALID_CONTEXT, "intent action must be four finite values in [-1,1]")
	var proposed := DecisionPlan.new()
	proposed.decision = Decision.FOLLOW_LINE
	proposed.reason = "learned_action_decode"
	proposed.lateral_target_norm = float(action[0])
	proposed.pace_norm = (float(action[1]) + 1.0) * 0.5
	proposed.commitment_raw = float(action[2])
	proposed.drift_raw = float(action[3])
	var diff := _difficulty_profile(observation.difficulty)
	return _execute_plan(observation, diff, _personality_profile(Personality.BALANCED), proposed, true)


static func _valid_intent_action(action: Array) -> bool:
	if action.size() != 4:
		return false
	for value in action:
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
			return false
		if not _finite(float(value)) or float(value) < -1.0 or float(value) > 1.0:
			return false
	return true


func _execute_plan(
	observation: ClassicObservation, diff: DifficultyProfile, pers: PersonalityProfile,
	proposed_plan: DecisionPlan, learned_decode: bool
) -> PlanResult:
	var corridor := observation.corridor_half_width_m()
	if corridor <= 0.0:
		return _invalid_result(Refusal.INVALID_OBSERVATION, "zero or negative legal corridor half-width")
	var generated_tick := observation.sampled_tick
	var sampled_tick := generated_tick + EXPORT_LATENCY_TICKS

	_sync_reset_state(observation)
	var decision := proposed_plan
	var interval_min := diff.speed_interval_fraction.x * observation.top_speed_m_s
	var interval_max := diff.speed_interval_fraction.y * observation.top_speed_m_s
	if interval_max < interval_min:
		var swap := interval_min
		interval_min = interval_max
		interval_max = swap
	var pace_norm := decision.pace_norm if learned_decode else clampf(decision.pace_norm * pers.pace_scale, 0.0, 1.0)
	var target_speed := interval_min + pace_norm * (interval_max - interval_min)
	target_speed = clampf(target_speed, 0.0, observation.top_speed_m_s)

	var commit_label := decode_commitment(decision.commitment_raw)
	var drift_label := decode_drift(decision.drift_raw)
	var executed_label := commit_label
	var commit_started := -1
	if state.executed_label == "commit_pass" and state.commit_started_tick >= 0:
		var elapsed := generated_tick - state.commit_started_tick
		if elapsed < COMMITMENT_MIN_TICKS:
			# The 0.4 s minimum holds the executing commitment even when the
			# proposal has moved back into the wait band.
			executed_label = "commit_pass"
			commit_started = state.commit_started_tick
		elif commit_label == "commit_pass":
			executed_label = "commit_pass"
			commit_started = generated_tick
	elif commit_label == "commit_pass":
		executed_label = "commit_pass"
		commit_started = generated_tick
	var drift_executed := _resolve_drift(drift_label)

	var intent := _build_intent(
		observation,
		diff,
		pers,
		generated_tick,
		sampled_tick,
		decision,
		interval_min,
		interval_max,
		pace_norm,
		target_speed,
		commit_label,
		executed_label,
		commit_started,
		false,
		"",
		drift_label,
		drift_executed,
	)
	# A learned decode reports the proposed intent beside the corrected one,
	# so only it needs the copy apply_safety makes. A classic plan discards
	# the proposed intent and corrects its own fresh record in place.
	var ordinary_intent := intent
	var safety := _apply_safety_to(intent.duplicate(true) if learned_decode else intent, observation, diff)
	intent = safety.intent

	var final_executed := String(intent.commitment.get("executed_label", executed_label))
	var final_started = intent.commitment.get("commit_started_tick", null)
	var final_started_int := -1
	if typeof(final_started) == TYPE_INT:
		final_started_int = int(final_started)
	state.executed_label = final_executed
	state.commit_started_tick = final_started_int if final_executed == "commit_pass" else -1
	state.executed_drift_preference = String(
		intent.drift.get("executed_preference", drift_executed)
	)
	state.previous_pass_side = observation.history_previous_pass_side
	state.last_decision_tick = generated_tick

	var follow := follow(intent, observation, safety.emergency_substituted)
	var result := PlanResult.new()
	result.intent = intent
	result.command = follow.command
	result.decision = decision.decision_label()
	result.telemetry = _telemetry(observation, diff, pers, decision, intent, safety, follow)
	if learned_decode:
		result.telemetry["action_decode_revision"] = "roadstorm.intent_action.v2"
		result.telemetry["producer"] = "learned_proposed_intent_not_classic_tactics"
		result.telemetry["proposed"] = {
			"lateral_target_norm": ordinary_intent.lateral.lateral_target_norm,
			"decoded_offset_m": ordinary_intent.lateral.decoded_offset_m,
			"pace_norm": ordinary_intent.pace.pace_norm,
			"target_speed_m_s": ordinary_intent.pace.target_speed_m_s,
			"commitment_raw": ordinary_intent.commitment.commitment_raw,
			"commitment_label": ordinary_intent.commitment.label,
			"drift_raw": ordinary_intent.drift.drift_raw,
			"drift_label": ordinary_intent.drift.label,
		}
		result.intent["producer"] = {"kind": "learned_policy", "producer_revision": "roadstorm.intent_action.v2"}
	if safety.emergency_substituted:
		result.accepted = false
		result.refusal_code = Refusal.EMERGENCY_STOP
		result.refusal_label = refusal_label(Refusal.EMERGENCY_STOP)
		result.refusal_detail = safety.emergency_reason
	elif not follow.accepted:
		result.accepted = false
		result.refusal_code = Refusal.INVALID_OUTPUT
		result.refusal_label = refusal_label(Refusal.INVALID_OUTPUT)
		result.refusal_detail = follow.refusal_detail
	else:
		result.accepted = true
		result.refusal_code = Refusal.NONE
		result.refusal_label = refusal_label(Refusal.NONE)
	return result


# --- Decision -----------------------------------------------------------------

func _decide(
	obs: ClassicObservation, diff: DifficultyProfile, pers: PersonalityProfile
) -> DecisionPlan:
	var plan := DecisionPlan.new()
	var corridor := obs.corridor_half_width_m()

	if not obs.ego_valid_progress:
		plan.decision = Decision.RECOVER
		plan.reason = "invalid_progress_direction"
		plan.lateral_target_norm = 0.0
		plan.pace_norm = 0.30
		plan.commitment_raw = -0.6
		plan.drift_raw = -0.5
		return plan
	if not obs.ego_grounded:
		plan.decision = Decision.RECOVER
		plan.reason = "airborne_recovery"
		plan.lateral_target_norm = 0.0
		plan.pace_norm = 0.30
		plan.commitment_raw = -0.6
		plan.drift_raw = -0.5
		return plan
	if absf(obs.ego_lane_offset_m) > corridor:
		plan.decision = Decision.RECOVER
		plan.reason = "off_line_recovery"
		plan.lateral_target_norm = 0.0
		plan.pace_norm = 0.45
		plan.commitment_raw = -0.6
		plan.drift_raw = -0.5
		return plan

	var pass_window := diff.pass_gap_m * pers.pass_gap_scale
	var leader := _find_leader(obs)
	var pursuer := _find_pursuer(obs, diff)

	var closing_to_leader := (
		-leader.rel_forward_speed_m_s if leader != null else 0.0
	)
	var pass_gap_ok := (
		leader != null
		and (
			leader.route_gap_m >= MIN_PASS_GAP_M
			or leader.route_gap_m / maxf(closing_to_leader, 0.1) >= MIN_PASS_TTC_S
		)
	)
	if leader != null and pass_gap_ok and leader.route_gap_m <= pass_window:
		plan.pass_opportunity = true
		state.pass_opportunity_decisions += 1
		var side := _select_pass_side(obs, leader, corridor)
		var required_offset := (obs.car_width_m + leader.width_m) * 0.5 + 0.6
		var reaction_threshold := maxi(
			0, diff.reaction_delay_decisions + pers.reaction_delay_offset
		)
		if side != 0 and state.pass_opportunity_decisions > reaction_threshold:
			plan.decision = Decision.OVERTAKE_LEFT if side < 0 else Decision.OVERTAKE_RIGHT
			plan.reason = "pass_opportunity_side_room"
			var offset_m := clampf(
				required_offset, corridor * 0.25, corridor * 0.85
			)
			plan.lateral_target_norm = float(side) * offset_m / corridor
			plan.pace_norm = 0.95
			plan.commitment_raw = 0.6
			plan.drift_raw = -0.5
			plan.pass_side = side
			plan.leader_speed_m_s = obs.ego_speed_m_s + leader.rel_forward_speed_m_s
			return plan
		plan.decision = Decision.FOLLOW_LEADER
		plan.reason = "pass_opportunity_waiting_reaction_or_room"
		plan.lateral_target_norm = _follow_lateral(obs, leader, corridor)
		plan.pace_norm = _follow_pace(obs, leader, diff)
		plan.commitment_raw = 0.0
		plan.drift_raw = -0.5
		plan.pass_side = side
		plan.leader_speed_m_s = obs.ego_speed_m_s + leader.rel_forward_speed_m_s
		return plan
	else:
		state.pass_opportunity_decisions = 0

	if leader != null:
		plan.decision = Decision.FOLLOW_LEADER
		plan.reason = "slower_leader_ahead"
		plan.lateral_target_norm = _follow_lateral(obs, leader, corridor)
		plan.pace_norm = _follow_pace(obs, leader, diff)
		plan.commitment_raw = 0.0
		plan.drift_raw = -0.5
		plan.leader_speed_m_s = obs.ego_speed_m_s + leader.rel_forward_speed_m_s
		return plan

	if pursuer != null:
		plan.decision = Decision.DEFEND
		plan.reason = "faster_pursuer_behind"
		# Hold the inside of the upcoming corner when there is one; positive
		# curvature is a right turn in this slice's documented convention, so
		# the inside is a positive (right) offset.
		var corner := clampf(obs.road_curvature_50m * 100.0, -1.0, 1.0)
		plan.lateral_target_norm = clampf(corner * 0.2, -0.3, 0.3)
		plan.pace_norm = 0.9
		plan.commitment_raw = -0.2
		plan.drift_raw = -0.5
		return plan

	plan.decision = Decision.FOLLOW_LINE
	plan.reason = "clear_road_racing_line"
	plan.lateral_target_norm = 0.0
	var curvature_ahead := absf(obs.road_curvature_50m) * 100.0
	var corner_scale := clampf(
		1.0 - curvature_ahead * 0.5, CORNER_PACE_MIN, 1.0
	)
	var surface_scale := SURFACE_PACE_FLOOR + (1.0 - SURFACE_PACE_FLOOR) * clampf(
		obs.road_surface_grip_20m, 0.0, 1.0
	)
	plan.pace_norm = 0.85 * corner_scale * surface_scale
	plan.commitment_raw = -0.6
	if (
		curvature_ahead > 2.0
		and obs.ego_speed_m_s > 0.6 * obs.top_speed_m_s
		and obs.road_surface_grip_20m > 0.7
	):
		plan.drift_raw = 0.5
	elif curvature_ahead > 0.5:
		# Mild corner: no clear drift or grip request, retain the prior
		# preference. This exercises the retain band and its reset masking.
		plan.drift_raw = 0.0
	else:
		plan.drift_raw = -0.5
	return plan


func _find_leader(obs: ClassicObservation) -> Neighbor:
	var best: Neighbor = null
	for neighbour in obs.neighbors:
		if neighbour.route_gap_m <= 0.0 or neighbour.route_gap_m > NEIGHBOR_AHEAD_M:
			continue
		if neighbour.rel_forward_speed_m_s >= -LEADER_MIN_CLOSING_M_S:
			continue
		if best == null or neighbour.route_gap_m < best.route_gap_m:
			best = neighbour
	return best


func _find_pursuer(obs: ClassicObservation, diff: DifficultyProfile) -> Neighbor:
	var best: Neighbor = null
	for neighbour in obs.neighbors:
		if neighbour.route_gap_m >= 0.0:
			continue
		if absf(neighbour.route_gap_m) > diff.defend_gap_m:
			continue
		if neighbour.rel_forward_speed_m_s <= PURSUER_MIN_CLOSING_M_S:
			continue
		if best == null or absf(neighbour.route_gap_m) < absf(best.route_gap_m):
			best = neighbour
	return best


func _select_pass_side(
	obs: ClassicObservation, leader: Neighbor, corridor: float
) -> int:
	var required := (obs.car_width_m + leader.width_m) * 0.5 + 0.6
	if required > corridor * 0.95:
		return 0
	var left_room := 1.0 - clampf(obs.occupancy_left, 0.0, 1.0)
	var right_room := 1.0 - clampf(obs.occupancy_right, 0.0, 1.0)
	var leader_side := signf(leader.lateral_gap_m)
	if leader_side > 0.0 and left_room > 0.2:
		return -1
	if leader_side < 0.0 and right_room > 0.2:
		return 1
	if left_room > right_room + 0.1:
		return -1
	if right_room > left_room + 0.1:
		return 1
	var previous := obs.history_previous_pass_side
	if previous > 0 and left_room > 0.2:
		return -1
	if previous < 0 and right_room > 0.2:
		return 1
	if left_room >= right_room and left_room > 0.2:
		return -1
	if right_room > 0.2:
		return 1
	return 0


func _follow_lateral(
	obs: ClassicObservation, leader: Neighbor, corridor: float
) -> float:
	# Sit slightly opposite the leader's lateral offset while following.
	var offset := clampf(-leader.lateral_gap_m * 0.25, -corridor * 0.3, corridor * 0.3)
	return offset / corridor


func _follow_pace(
	obs: ClassicObservation, leader: Neighbor, diff: DifficultyProfile
) -> float:
	var leader_speed := obs.ego_speed_m_s + leader.rel_forward_speed_m_s
	var desired := leader_speed + clampf(leader.route_gap_m * 0.15, 0.0, 3.0)
	var interval_min := diff.speed_interval_fraction.x * obs.top_speed_m_s
	var interval_max := diff.speed_interval_fraction.y * obs.top_speed_m_s
	var pace := (desired - interval_min) / maxf(interval_max - interval_min, 0.1)
	return clampf(pace, 0.05, 0.95)


# --- Intent record ------------------------------------------------------------

func _build_intent(
	obs: ClassicObservation,
	diff: DifficultyProfile,
	pers: PersonalityProfile,
	generated_tick: int,
	sampled_tick: int,
	decision: DecisionPlan,
	interval_min: float,
	interval_max: float,
	pace_norm: float,
	target_speed: float,
	commit_label: String,
	executed_label: String,
	commit_started: int,
	interrupted: bool,
	interruption_reason: String,
	drift_label: String,
	drift_executed: String,
) -> Dictionary:
	var corridor := obs.corridor_half_width_m()
	var lateral_norm := clampf(decision.lateral_target_norm, -1.0, 1.0)
	var decoded_offset := lateral_norm * corridor
	var commit_started_tick = null
	if commit_started >= 0:
		commit_started_tick = commit_started
	return {
		"schema_version": INTENT_SCHEMA_VERSION,
		"intent_layout_revision": INTENT_LAYOUT_REVISION,
		"intent_id": "intent.%s.t%06d" % [decision.decision_label(), generated_tick],
		"participant_id": obs.participant_id,
		"source_observation_id": obs.observation_id,
		"producer": {
			"kind": "classic_planner",
			"producer_revision": PLANNER_VERSION,
		},
		"difficulty": obs.difficulty,
		"style": obs.style,
		"road_frame": {
			"forward": "route_forward_tangent",
			"right": "route_right_lateral",
			"up": "route_up_normal",
		},
		"generated_tick": generated_tick,
		"sampled_tick": sampled_tick,
		"intent_age_ticks": sampled_tick - generated_tick,
		"traffic_age_ticks": clampi(obs.traffic_age_ticks, 0, 18),
		"sampling": {
			"tactical_rate_hz": 5,
			"period_ticks": PERIOD_TICKS,
			"period_s": PERIOD_S,
		},
		"lateral": {
			"lateral_target_norm": lateral_norm,
			"legal_corridor_half_width_m": corridor,
			"decoded_offset_m": decoded_offset,
			"note": "target %.4f x corridor %.4f m" % [lateral_norm, corridor],
		},
		"pace": {
			"pace_norm": pace_norm,
			"speed_profile_interval_m_s": {
				"min": interval_min,
				"max": interval_max,
			},
			"target_speed_m_s": target_speed,
			"note": (
				"difficulty %s, personality %s, pace_norm %.4f; "
				+ "committed desired interval %s of the reference profile, "
				+ "reported pending M4.3 reconciliation (planner pace envelope %s "
				+ "of top speed)"
			) % [
				diff.label,
				pers.label,
				pace_norm,
				diff.desired_speed_profile_interval,
				diff.speed_interval_fraction,
			],
		},
		"commitment": {
			"commitment_raw": decision.commitment_raw,
			"label": commit_label,
			"min_commitment_s": COMMITMENT_MIN_S,
			"hold_window_s": null,
			"interrupted": interrupted,
			"interruption_reason": interruption_reason if interrupted and not interruption_reason.is_empty() else null,
			"note": "proposed %.4f decodes %s; executed %s"
			% [decision.commitment_raw, commit_label, executed_label],
			"executed_label": executed_label,
			"commit_started_tick": commit_started_tick,
		},
		"drift": {
			"drift_raw": decision.drift_raw,
			"label": drift_label,
			"note": "executed preference %s" % drift_executed,
			"executed_preference": drift_executed,
		},
		"interpolation": {
			"enabled": true,
			"window_s": PERIOD_S,
			"curve": null,
			"note": "curve unratified",
		},
		"safety": {
			"max_deferral_ticks": MAX_DEFERRAL_TICKS,
			"corrections": [],
			"note": null,
			"interventions": {
				"ticks": [],
				"note": "5 Hz safety cadence in this slice",
			},
			"emergency": {
				"substituted": false,
				"kind": null,
				"tick": null,
				"persistent": false,
				"reason": null,
			},
		},
		"reset": {
			"reset_generation": obs.reset_generation,
			"history_valid": 1 if obs.history_valid else 0,
			"post_reset_defaults_applied": obs.post_reset_defaults_applied,
			"defaults_applied": ["history"] if obs.post_reset_defaults_applied else [],
			"note": null,
		},
		"units": {
			"length": "m",
			"speed": "m/s",
			"time": "s",
		},
	}


# --- Safety layer -------------------------------------------------------------

## Constrain one proposed intent to the road, passing room, contact rules and
## physical capability. Returns the corrected intent; a refusal is an emergency
## substitution with a reason and the decision tick.
func apply_safety(
	intent: Dictionary, obs: ClassicObservation, diff: DifficultyProfile
) -> SafetyResult:
	return _apply_safety_to(intent.duplicate(true), obs, diff)


# apply_safety() on a caller-owned intent record that it corrects in place.
func _apply_safety_to(
	corrected: Dictionary, obs: ClassicObservation, diff: DifficultyProfile
) -> SafetyResult:
	var result := SafetyResult.new()
	var corridor := obs.corridor_half_width_m()
	var generated_tick := int(corrected.get("generated_tick", 0))

	if not obs.ego_valid_progress:
		_apply_emergency(
			result, corrected, "emergency_stop", "invalid_progress_direction", generated_tick
		)
		return result
	if not obs.ego_grounded:
		_apply_emergency(
			result, corrected, "emergency_stop", "airborne_state_not_supported", generated_tick
		)
		return result
	if corridor <= 0.0:
		_apply_emergency(
			result, corrected, "emergency_stop", "zero_usable_width", generated_tick
		)
		return result
	if not _intent_numbers_finite(corrected):
		_apply_emergency(
			result, corrected, "emergency_stop", "nonfinite_intent", generated_tick
		)
		return result

	var corrections: Array[Dictionary] = []
	var lateral_norm := float(corrected.lateral.lateral_target_norm)
	var proposed_offset := lateral_norm * corridor
	var applied_offset := clampf(proposed_offset, -corridor, corridor)
	var contact := _analyze_contact(obs, applied_offset, corridor)
	if contact.has("emergency") and bool(contact["emergency"]):
		_apply_emergency(
			result, corrected, "emergency_stop", String(contact["reason"]), generated_tick
		)
		return result
	if contact.has("safe_offset"):
		applied_offset = clampf(float(contact["safe_offset"]), -corridor, corridor)
	if absf(applied_offset - proposed_offset) > CORRECTION_EPS:
		var category := (
			"contact_rule" if contact.has("safe_offset") else "road"
		)
		corrections.append(
			_correction(
				"lateral.decoded_offset_m",
				category,
				proposed_offset,
				applied_offset,
				obs.car_width_m,
			)
		)
		corrected.lateral.decoded_offset_m = applied_offset

	var proposed_speed := float(corrected.pace.target_speed_m_s)
	var applied_speed := clampf(proposed_speed, 0.0, obs.top_speed_m_s)
	if contact.has("safe_speed"):
		applied_speed = minf(applied_speed, float(contact["safe_speed"]))
	if absf(applied_speed - proposed_speed) > CORRECTION_EPS:
		var category := (
			"contact_rule" if contact.has("safe_speed") else "physical_capability"
		)
		corrections.append(
			_correction(
				"pace.target_speed_m_s",
				category,
				proposed_speed,
				applied_speed,
				obs.car_width_m,
			)
		)
		corrected.pace.target_speed_m_s = applied_speed

	corrected.safety.corrections = corrections
	var intervention_ticks: Array[int] = []
	if not corrections.is_empty():
		intervention_ticks.append(generated_tick)
	corrected.safety.interventions.ticks = intervention_ticks
	result.corrections = corrections
	result.intervention_ticks = intervention_ticks
	result.intent = corrected
	return result


func _analyze_contact(
	obs: ClassicObservation, offset: float, corridor: float
) -> Dictionary:
	var result := {}
	var safe_offset := offset
	var safe_speed := INF
	var emergency := false
	var reason := ""
	for neighbour in obs.neighbors:
		var route_gap := neighbour.route_gap_m
		var required := (
			(obs.car_width_m + neighbour.width_m) * 0.5 + CONTACT_LATERAL_MARGIN_M
		)
		# A close, fast-closing car straight ahead with the intent pointed at
		# it is a deliberate-ram shape: refuse rather than soften.
		if (
			route_gap > 0.0
			and route_gap < RAM_GAP_M
			and neighbour.rel_forward_speed_m_s < -RAM_CLOSING_M_S
			and absf(offset - neighbour.lateral_gap_m) < required * 0.75
		):
			result["emergency"] = true
			result["reason"] = "contact_rule_intent_unsafe"
			return result
		# Closing-speed control reaches further than the lateral contact
		# window. A committed pass whose lateral separation already clears the
		# car is not a following threat and keeps its pace.
		var passing_clear := absf(offset - neighbour.lateral_gap_m) >= required
		if (
			not passing_clear
			and route_gap > 0.0
			and route_gap <= CLOSING_ROUTE_WINDOW_M
			and neighbour.rel_forward_speed_m_s < -LEADER_MIN_CLOSING_M_S
		):
			var leader_speed := obs.ego_speed_m_s + neighbour.rel_forward_speed_m_s
			var closing_speed := -neighbour.rel_forward_speed_m_s
			var safe := leader_speed + maxf(
				0.0, (route_gap - MIN_FOLLOW_GAP_M) / FOLLOW_TIME_S
			)
			safe = maxf(safe, leader_speed - closing_speed * 0.5)
			# A leader rolling backward along the route, closer than the follow
			# gap, makes this bound negative (a Jolt rebound left -1.6e-8 m/s).
			# A target speed is never negative and the follower refuses one;
			# following such a leader means stopping.
			safe_speed = minf(safe_speed, maxf(0.0, safe))
		if absf(route_gap) > CONTACT_ROUTE_WINDOW_M:
			continue
		if absf(safe_offset - neighbour.lateral_gap_m) >= required:
			continue
		var away := signf(neighbour.lateral_gap_m - safe_offset)
		if away == 0.0:
			away = -signf(safe_offset) if absf(safe_offset) > 1e-6 else 1.0
		var candidate := clampf(
			neighbour.lateral_gap_m + away * required, -corridor, corridor
		)
		if absf(candidate - neighbour.lateral_gap_m) < required * 0.9:
			candidate = clampf(-safe_offset, -corridor, corridor)
		if absf(candidate - neighbour.lateral_gap_m) < required * 0.9:
			if (
				route_gap > 0.0
				and neighbour.rel_forward_speed_m_s < -RAM_CLOSING_M_S
				and route_gap < RAM_GAP_M
			):
				emergency = true
				reason = "contact_rule_intent_unsafe"
			candidate = clampf(0.0, -corridor, corridor)
		safe_offset = candidate
	if emergency:
		result["emergency"] = true
		result["reason"] = reason
		return result
	if absf(safe_offset - offset) > CORRECTION_EPS:
		result["safe_offset"] = safe_offset
	if safe_speed < INF:
		result["safe_speed"] = safe_speed
	return result


func _apply_emergency(
	result: SafetyResult,
	corrected: Dictionary,
	kind: String,
	reason: String,
	tick: int,
) -> void:
	result.refused = true
	result.emergency_substituted = true
	result.emergency_kind = kind
	result.emergency_reason = reason
	corrected.safety.emergency = {
		"substituted": true,
		"kind": kind,
		"tick": tick,
		"persistent": false,
		"reason": reason,
	}
	corrected.safety.corrections = []
	var intervention_ticks: Array[int] = [tick]
	corrected.safety.interventions.ticks = intervention_ticks
	corrected.commitment.interrupted = true
	corrected.commitment.interruption_reason = reason
	corrected.commitment.executed_label = "wait"
	corrected.commitment.commit_started_tick = null
	result.corrections = []
	result.intervention_ticks = intervention_ticks
	result.intent = corrected


func _correction(
	field: String,
	category: String,
	proposed: float,
	applied: float,
	car_width: float,
) -> Dictionary:
	var change := absf(applied - proposed)
	var material := false
	if field == "lateral.decoded_offset_m":
		material = change > MATERIAL_LANE_CHANGE_CAR_WIDTHS * car_width
	else:
		material = change / maxf(proposed, 1.0) > MATERIAL_SPEED_CHANGE_FRACTION
	return {
		"field": field,
		"category": category,
		"proposed": proposed,
		"applied": applied,
		"material": material,
		"note": "safety layer %s correction" % category,
	}


func _intent_numbers_finite(intent: Dictionary) -> bool:
	var numeric_fields := [
		intent.lateral.lateral_target_norm,
		intent.lateral.decoded_offset_m,
		intent.pace.pace_norm,
		intent.pace.target_speed_m_s,
		intent.commitment.commitment_raw,
		intent.drift.drift_raw,
	]
	for value in numeric_fields:
		if not _finite(float(value)):
			return false
	return true


# --- Follower seam ------------------------------------------------------------

## Convert one corrected intent into a normalized command through the fixed
## `CalibrationDriver` follower. The seam authors a short straight road-plane
## line at the intent's decoded lateral offset and target speed; the real path
## follower consumes the same two intent fields. An emergency intent yields a
## safe stop command instead.
func follow(
	intent: Dictionary, obs: ClassicObservation, emergency := false
) -> FollowResult:
	var result := FollowResult.new()
	if emergency:
		result.accepted = true
		result.emergency = true
		result.command = DriverCommandScript.create(0.0, 0.0, 1.0, 0.0, false, false)
		result.telemetry = {"emergency_stop": true}
		return result
	if intent.is_empty() or not obs.is_valid():
		result.accepted = false
		result.refusal_code = CalibrationDriverScript.Refusal.NULL_OR_WRONG_STATE
		result.refusal_label = "invalid_intent_or_observation"
		result.refusal_detail = "follower seam received an empty intent or invalid observation"
		return result
	var target_offset := float(intent.lateral.decoded_offset_m)
	var target_speed := float(intent.pace.target_speed_m_s)
	if not _finite(target_offset) or not _finite(target_speed) or target_speed < 0.0:
		result.accepted = false
		result.refusal_code = CalibrationDriverScript.Refusal.NONFINITE_PROGRESS
		result.refusal_label = "invalid_intent_target"
		result.refusal_detail = "intent decoded offset or target speed is not finite"
		return result

	var car_state := CarStateScript.new()
	car_state.position_m = Vector2(obs.ego_lane_offset_m, 0.0)
	car_state.velocity_m_s = Vector2(obs.ego_lateral_speed_m_s, obs.ego_speed_m_s)
	car_state.heading_rad = obs.ego_heading_error_rad
	car_state.grounded = obs.ego_grounded

	if _follow_path == null or _follow_offset != target_offset or _follow_speed != target_speed:
		# The samples from_arrays() would build from these finite values,
		# without its per-element type checks.
		var samples: Array[CalibrationDriverScript.PathSample] = []
		var step_m := 10.0
		var count := 12
		for index in range(count + 1):
			var station := step_m * float(index)
			samples.append(CalibrationDriverScript.PathSample.make(
				station, Vector2(target_offset, station), target_speed))
		_follow_path = CalibrationDriverScript.CalibrationPath.new()
		_follow_path.version = SEAM_PATH_VERSION
		_follow_path.samples = samples
		_follow_tuning = CalibrationDriverScript.Tuning.make()
		_follow_offset = target_offset
		_follow_speed = target_speed
	var decision := CalibrationDriverScript.decide(car_state, _follow_path, 0.0, _follow_tuning)
	if not decision.accepted:
		result.accepted = false
		result.refusal_code = decision.refusal_code
		result.refusal_label = decision.refusal_label
		result.refusal_detail = decision.refusal_detail
		return result
	result.accepted = true
	result.command = decision.command
	result.telemetry = {
		"target_speed_m_s": decision.telemetry.target_speed_m_s,
		"local_target_speed_m_s": decision.telemetry.local_target_speed_m_s,
		"lookahead_m": decision.telemetry.lookahead_m,
		"bearing_rad": decision.telemetry.bearing_rad,
		"speed_error_m_s": decision.telemetry.speed_error_m_s,
		"steer_command": decision.telemetry.steer_command,
		"throttle_command": decision.telemetry.throttle_command,
		"brake_command": decision.telemetry.brake_command,
		"progress_used_m": decision.telemetry.progress_used_m,
		"segment_index": decision.telemetry.segment_index,
	}
	return result


# --- State and helpers --------------------------------------------------------

func _sync_reset_state(obs: ClassicObservation) -> void:
	if obs.reset_generation > state.reset_generation:
		state.reset_generation = obs.reset_generation
		state.executed_drift_preference = "none" if not obs.history_valid else "grip"
		state.executed_label = "wait"
		state.commit_started_tick = -1
		state.interrupted = false
		state.interruption_reason = ""
		state.pass_opportunity_decisions = 0
		state.previous_pass_side = 0
	else:
		state.reset_generation = obs.reset_generation
	state.history_valid = obs.history_valid
	state.post_reset_defaults_applied = obs.post_reset_defaults_applied


func _resolve_drift(label: String) -> String:
	if label == "drift" or label == "grip":
		return label
	if not state.history_valid or state.post_reset_defaults_applied:
		return "none"
	if (
		state.executed_drift_preference == "drift"
		or state.executed_drift_preference == "grip"
	):
		return state.executed_drift_preference
	return "grip"


static func decode_commitment(raw: float) -> String:
	if raw < COMMITMENT_FOLLOW_BELOW:
		return "follow"
	if raw > COMMITMENT_COMMIT_ABOVE:
		return "commit_pass"
	return "wait"


static func decode_drift(raw: float) -> String:
	if raw > DRIFT_ABOVE:
		return "drift"
	if raw < DRIFT_BELOW:
		return "grip"
	return "retain"


static func refusal_label(code: int) -> String:
	match code:
		Refusal.INVALID_OBSERVATION:
			return "invalid_observation"
		Refusal.INVALID_CONTEXT:
			return "invalid_context"
		Refusal.NONFINITE_INTENT:
			return "nonfinite_intent"
		Refusal.EMERGENCY_STOP:
			return "emergency_stop"
		Refusal.INVALID_OUTPUT:
			return "invalid_output"
		_:
			return "none"


func _invalid_result(code: int, detail: String) -> PlanResult:
	var result := PlanResult.new()
	result.accepted = false
	result.refusal_code = code
	result.refusal_label = refusal_label(code)
	result.refusal_detail = detail
	result.command = DriverCommandScript.create(0.0, 0.0, 1.0, 0.0, false, false)
	result.telemetry = {
		"refusal": refusal_label(code),
		"detail": detail,
		"emergency": true,
		"command": _command_dictionary(result.command),
	}
	return result


func _telemetry(
	obs: ClassicObservation,
	diff: DifficultyProfile,
	pers: PersonalityProfile,
	decision: DecisionPlan,
	intent: Dictionary,
	safety: SafetyResult,
	follow: FollowResult,
) -> Dictionary:
	return {
		"planner_id": PLANNER_ID,
		"planner_version": PLANNER_VERSION,
		"decision": decision.decision_label(),
		"reason": decision.reason,
		"difficulty": obs.difficulty,
		"personality": pers.label,
		"traffic_age_ticks": intent.traffic_age_ticks,
		"reaction_delay_decisions": maxi(
			0, diff.reaction_delay_decisions + pers.reaction_delay_offset
		),
		"desired_speed_profile_interval": [
			diff.desired_speed_profile_interval.x,
			diff.desired_speed_profile_interval.y,
		],
		"pace_envelope_fraction": [
			diff.speed_interval_fraction.x,
			diff.speed_interval_fraction.y,
		],
		"desired_interval_application": (
			"reported_only: reference-profile parameterization is not decoded "
			+ "without M4.3 reconciliation"
		),
		"pass_opportunity_decisions": state.pass_opportunity_decisions,
		"corridor_half_width_m": obs.corridor_half_width_m(),
		"proposed": {
			"lateral_target_norm": intent.lateral.lateral_target_norm,
			"decoded_offset_m": intent.lateral.decoded_offset_m,
			"pace_norm": intent.pace.pace_norm,
			"target_speed_m_s": intent.pace.target_speed_m_s,
			"commitment_raw": intent.commitment.commitment_raw,
			"commitment_label": intent.commitment.label,
			"drift_raw": intent.drift.drift_raw,
			"drift_label": intent.drift.label,
		},
		"safety": {
			"refused": safety.refused,
			"emergency_substituted": safety.emergency_substituted,
			"emergency_kind": safety.emergency_kind,
			"emergency_reason": safety.emergency_reason,
			# A deep copy keeps planner telemetry independent of the intent,
			# which holds the same correction records.
			"corrections": safety.corrections.duplicate(true),
			"intervention_ticks": safety.intervention_ticks.duplicate(),
		},
		"executed": {
			"commitment_label": intent.commitment.executed_label,
			"commit_started_tick": intent.commitment.commit_started_tick,
			"interrupted": intent.commitment.interrupted,
			"interruption_reason": intent.commitment.interruption_reason,
			"drift_preference": intent.drift.executed_preference,
		},
		"follower": follow.telemetry.duplicate(),
		"command": _command_dictionary(follow.command),
	}


static func _command_dictionary(command) -> Dictionary:
	if command == null:
		return {}
	return {
		"steer": command.steer,
		"throttle": command.throttle,
		"brake": command.brake,
		"handbrake": command.handbrake,
		"reset_requested": command.reset_requested,
		"reset_held": command.reset_held,
	}


static func _finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)
