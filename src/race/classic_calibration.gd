class_name ClassicCalibration
extends RefCounted
## Pure, deterministic M4.3 Classic calibration-reference component.
##
## This is a CALIBRATION-REFERENCE component only. It builds the committed
## reference path, the three difficulty calibrations and the four Classic
## personality calibration slots, derives the CalibrationDriver reference speed
## profile from the committed balanced-starter physical limits, and produces
## five deterministic reference runs per difficulty/personality cell. It reports
## the desired speed profile, perception age, reaction delay, pass window and
## physical-limit invariants.
##
## It owns no scene, body, clock, RNG, file or network. The same inputs always
## produce the same references. The five runs in a cell are same-host
## deterministic repeats, so their spread is a determinism measure, not a
## sampled race distribution; the seeded race harness owns real variance.
##
## Scope limits, stated plainly:
##   * the reference path is the committed handling-fixture segment composite
##     (fixtures/handling/{straight,sweeper,hairpin,esses,gravel}.json), not a
##     full course route;
##   * a run is a longitudinal pace reference: the committed CalibrationDriver
##     supplies throttle/brake from the target speed profile and the committed
##     ArcadeMotor integrates the balanced-starter physical limits along the
##     path arc. Lateral steering/drift execution, contacts, resets and the
##     DriveLab scene are not exercised;
##   * the planner's top-speed-fraction parameterization is provisional. The
##     desired speed profile is a fraction of the reference profile
##     (docs/GAME_DESIGN.md), and this component records both. Reconciling the
##     two parameterizations is an M4.3 integration decision, not decided here;
##   * the fourth Classic personality slot is provisional. The final four
##     personalities are separate work; nothing here finalizes them.
##
## No M4.3 acceptance is claimed by this component.

const PlannerScript = preload("res://src/race/classic_planner.gd")
const MotorScript = preload("res://src/simulation/arcade_motor.gd")
const CalibrationDriverScript = preload("res://src/calibration/calibration_driver.gd")
const CarStateScript = preload("res://src/simulation/car_state.gd")
const DriverCommandScript = preload("res://src/simulation/driver_command.gd")

# --- Contract identities ------------------------------------------------------
const CALIBRATION_ID := &"classic_calibration"
const CALIBRATION_VERSION := "0.1.0_m4_3_slice"
const SUMMARY_SCHEMA := "roadstorm.classic_calibration.summary.v1"
const CELL_SCHEMA := "roadstorm.classic_calibration.cell.v1"
const RUN_SCHEMA := "roadstorm.classic_calibration.run.v1"
const REFERENCE_PATH_ID := &"classic_calibration.reference_path_v1"
const REFERENCE_PATH_VERSION := "roadstorm.classic_calibration.reference_path.v1"

# --- Protocol constants -------------------------------------------------------
const RUNS_PER_CELL := 5
const SECTOR_COUNT := 4
const TICK_HZ := 60.0
const DT := 1.0 / 60.0
const MAX_RUN_TICKS := 12000
## Representative point inside a difficulty's desired speed-profile interval.
## The interval is a range; the reference run uses its midpoint.
const REFERENCE_PACE_NORM := 0.5
## Conservative lateral reference limit, m/s^2. Equal to the authored sweeper
## fixture entry condition (30 m/s at 120 m radius). The CalibrationDriver
## reference profile is conservative by contract (docs/BENCHMARKS.md).
const REFERENCE_LATERAL_M_S2 := 7.5
const PROFILE_PASSES := 8
## Calibration follower lookahead. A long, speed-proportional lookahead lets
## the committed follower brake within the profile's braking distance; these
## are laboratory follower values, not production tuning.
const FOLLOWER_LOOKAHEAD_BASE_M := 20.0
const FOLLOWER_LOOKAHEAD_SPEED_GAIN_S := 2.5
const FOLLOWER_LOOKAHEAD_MAX_M := 250.0
const FOLLOWER_STEER_GAIN_PER_RAD := 1.5
const FOLLOWER_MAX_STEER := 1.0
const FOLLOWER_THROTTLE_GAIN_PER_M_S := 0.4
const FOLLOWER_BRAKE_GAIN_PER_M_S := 0.8
const FOLLOWER_SPEED_DEADBAND_M_S := 0.25
## The calibration follower recomputes its command at the documented 5 Hz
## tactical cadence and holds it across the 60 Hz motor ticks. This is a
## laboratory pacing model, not the production 60 Hz follower sampling.
const FOLLOWER_COMMAND_HOLD_TICKS := 12
const SAMPLE_SPACING_M := 2.0
const STATION_TOLERANCE_M := 1.0e-6
const SPEED_TOLERANCE_M_S := 1.0e-9
const TIME_TOLERANCE_S := 1.0e-6

# --- Difficulty and personality vocabularies -----------------------------------
const DIFFICULTY_LABELS := ["rookie", "racer", "expert"]
const PERSONALITY_LABELS := ["cautious", "balanced", "assertive", "reserved"]
## Component-local id for the provisional fourth slot. The planner enum only
## defines cautious/balanced/assertive (0/1/2).
const PERSONALITY_RESERVED := 3

# Desired speed-profile intervals from docs/GAME_DESIGN.md "Fair and assertive
# opponents": Rookie 85-90%, Racer 93-98%, Expert 98-100% of the calibration
# speed profile. Perception ages are the documented traffic observation ages in
# ticks. Reaction delays are the planner's committed 5 Hz decision offsets.
# Pass/defend windows are the planner's provisional tactical values, recorded
# here as calibration inputs, not re-derived.
const DESIRED_SPEED_FRACTION := {
	"rookie": Vector2(0.85, 0.90),
	"racer": Vector2(0.93, 0.98),
	"expert": Vector2(0.98, 1.00),
}
const PERCEPTION_AGE_TICKS := {"rookie": 18, "racer": 12, "expert": 7}
const REACTION_DELAY_DECISIONS := {"rookie": 2, "racer": 1, "expert": 0}
const PASS_GAP_M := {"rookie": 20.0, "racer": 28.0, "expert": 36.0}
const DEFEND_GAP_M := {"rookie": 16.0, "racer": 20.0, "expert": 24.0}

# Personality scales: the three planner presets plus the provisional fourth
# slot. The final four personalities are separate work.
const PERSONALITY_REACTION_OFFSET := {"cautious": 1, "balanced": 0, "assertive": -1, "reserved": 0}
const PERSONALITY_PACE_SCALE := {"cautious": 0.90, "balanced": 1.00, "assertive": 1.08, "reserved": 1.00}
const PERSONALITY_PASS_GAP_SCALE := {"cautious": 0.85, "balanced": 1.00, "assertive": 1.15, "reserved": 1.00}

# The committed handling-fixture segment composite. Every value is taken from
# fixtures/handling/*.json; the lab re-reads those fixtures and compares.
# Direction "left" is a negative heading change, "right" positive.
const REFERENCE_SEGMENTS := [
	{
		"fixture_id": "fixture.handling.straight",
		"type": "straight",
		"length_m": 500.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.sweeper",
		"type": "straight",
		"length_m": 50.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.sweeper",
		"type": "arc",
		"radius_m": 120.0,
		"angle_deg": 90.0,
		"direction": "left",
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.sweeper",
		"type": "straight",
		"length_m": 50.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.hairpin",
		"type": "straight",
		"length_m": 30.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.hairpin",
		"type": "arc",
		"radius_m": 30.0,
		"angle_deg": 180.0,
		"direction": "left",
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.hairpin",
		"type": "straight",
		"length_m": 30.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.esses",
		"type": "straight",
		"length_m": 50.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.esses",
		"type": "arc",
		"radius_m": 65.0,
		"angle_deg": 60.0,
		"direction": "left",
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.esses",
		"type": "straight",
		"length_m": 20.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.esses",
		"type": "arc",
		"radius_m": 65.0,
		"angle_deg": 60.0,
		"direction": "right",
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.esses",
		"type": "straight",
		"length_m": 50.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.gravel",
		"type": "straight",
		"length_m": 50.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.gravel",
		"type": "arc",
		"radius_m": 120.0,
		"angle_deg": 14.323945,
		"direction": "left",
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.gravel",
		"type": "arc",
		"radius_m": 120.0,
		"angle_deg": 38.197186,
		"direction": "left",
		"width_m": 12.0,
		"surface_id": "gravel",
	},
	{
		"fixture_id": "fixture.handling.gravel",
		"type": "arc",
		"radius_m": 120.0,
		"angle_deg": 37.478869,
		"direction": "left",
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
	{
		"fixture_id": "fixture.handling.gravel",
		"type": "straight",
		"length_m": 50.0,
		"width_m": 12.0,
		"surface_id": "asphalt",
	},
]


## Committed balanced-starter physical limits. Difficulty and personality change
## target speed fractions, reaction delays and pass windows; they never change
## these values. The lab builds this record from content/cars/starter/comet.json
## and asserts every cell carries the identical record.
class PhysicalLimits extends RefCounted:
	var car_id := ""
	var source_revision := ""
	var source_status := ""
	var source_content_hash := ""
	var top_speed_m_s := 0.0
	var acceleration_curve: Array[Dictionary] = []
	var braking_acceleration_m_s2 := 0.0
	var drag_aerodynamic := 0.0
	var drag_rolling := 0.0
	var yaw_gain_grip := 0.0
	var yaw_gain_drift := 0.0
	var lateral_damping_grip_per_s := 0.0
	var lateral_damping_drift_per_s := 0.0
	var max_yaw_rate_rad_s := 0.0
	var drift_entry_min_speed_m_s := 0.0
	var drift_target_slip_deg_min := 0.0
	var drift_target_slip_deg_max := 0.0
	var reverse_trigger_speed_m_s := 0.0
	var reverse_hold_time_s := 0.0
	var reverse_acceleration_m_s2 := 0.0
	var reverse_top_speed_m_s := 0.0


	func copy() -> PhysicalLimits:
		var limits := PhysicalLimits.new()
		limits.car_id = car_id
		limits.source_revision = source_revision
		limits.source_status = source_status
		limits.source_content_hash = source_content_hash
		limits.top_speed_m_s = top_speed_m_s
		limits.acceleration_curve = acceleration_curve.duplicate(true)
		limits.braking_acceleration_m_s2 = braking_acceleration_m_s2
		limits.drag_aerodynamic = drag_aerodynamic
		limits.drag_rolling = drag_rolling
		limits.yaw_gain_grip = yaw_gain_grip
		limits.yaw_gain_drift = yaw_gain_drift
		limits.lateral_damping_grip_per_s = lateral_damping_grip_per_s
		limits.lateral_damping_drift_per_s = lateral_damping_drift_per_s
		limits.max_yaw_rate_rad_s = max_yaw_rate_rad_s
		limits.drift_entry_min_speed_m_s = drift_entry_min_speed_m_s
		limits.drift_target_slip_deg_min = drift_target_slip_deg_min
		limits.drift_target_slip_deg_max = drift_target_slip_deg_max
		limits.reverse_trigger_speed_m_s = reverse_trigger_speed_m_s
		limits.reverse_hold_time_s = reverse_hold_time_s
		limits.reverse_acceleration_m_s2 = reverse_acceleration_m_s2
		limits.reverse_top_speed_m_s = reverse_top_speed_m_s
		return limits


	func same_as(other: PhysicalLimits) -> bool:
		if other == null:
			return false
		if car_id != other.car_id or source_revision != other.source_revision:
			return false
		if source_status != other.source_status or source_content_hash != other.source_content_hash:
			return false
		if not ClassicCalibration._float_equal(top_speed_m_s, other.top_speed_m_s):
			return false
		if not ClassicCalibration._float_equal(
			braking_acceleration_m_s2, other.braking_acceleration_m_s2
		):
			return false
		if not ClassicCalibration._float_equal(drag_aerodynamic, other.drag_aerodynamic):
			return false
		if not ClassicCalibration._float_equal(drag_rolling, other.drag_rolling):
			return false
		if not ClassicCalibration._float_equal(yaw_gain_grip, other.yaw_gain_grip):
			return false
		if not ClassicCalibration._float_equal(yaw_gain_drift, other.yaw_gain_drift):
			return false
		if not ClassicCalibration._float_equal(
			lateral_damping_grip_per_s, other.lateral_damping_grip_per_s
		):
			return false
		if not ClassicCalibration._float_equal(
			lateral_damping_drift_per_s, other.lateral_damping_drift_per_s
		):
			return false
		if not ClassicCalibration._float_equal(max_yaw_rate_rad_s, other.max_yaw_rate_rad_s):
			return false
		if not ClassicCalibration._float_equal(
			drift_entry_min_speed_m_s, other.drift_entry_min_speed_m_s
		):
			return false
		if not ClassicCalibration._float_equal(
			drift_target_slip_deg_min, other.drift_target_slip_deg_min
		):
			return false
		if not ClassicCalibration._float_equal(
			drift_target_slip_deg_max, other.drift_target_slip_deg_max
		):
			return false
		if not ClassicCalibration._float_equal(
			reverse_trigger_speed_m_s, other.reverse_trigger_speed_m_s
		):
			return false
		if not ClassicCalibration._float_equal(
			reverse_hold_time_s, other.reverse_hold_time_s
		):
			return false
		if not ClassicCalibration._float_equal(
			reverse_acceleration_m_s2, other.reverse_acceleration_m_s2
		):
			return false
		if not ClassicCalibration._float_equal(
			reverse_top_speed_m_s, other.reverse_top_speed_m_s
		):
			return false
		if acceleration_curve.size() != other.acceleration_curve.size():
			return false
		for index in range(acceleration_curve.size()):
			var point: Dictionary = acceleration_curve[index]
			var other_point: Dictionary = other.acceleration_curve[index]
			if not ClassicCalibration._float_equal(
				float(point["speed_m_s"]), float(other_point["speed_m_s"])
			):
				return false
			if not ClassicCalibration._float_equal(
				float(point["acceleration_m_s2"]), float(other_point["acceleration_m_s2"])
			):
				return false
		return true


	func acceleration_at_speed(p_speed: float) -> float:
		if acceleration_curve.is_empty():
			return 0.0
		var first: Dictionary = acceleration_curve[0]
		if p_speed <= float(first["speed_m_s"]):
			return float(first["acceleration_m_s2"])
		var last_index := acceleration_curve.size() - 1
		var last: Dictionary = acceleration_curve[last_index]
		if p_speed >= float(last["speed_m_s"]):
			return float(last["acceleration_m_s2"])
		for index in range(last_index):
			var low: Dictionary = acceleration_curve[index]
			var high: Dictionary = acceleration_curve[index + 1]
			var low_speed := float(low["speed_m_s"])
			var high_speed := float(high["speed_m_s"])
			if p_speed >= low_speed and p_speed <= high_speed:
				var span := high_speed - low_speed
				if span <= 0.0:
					return float(high["acceleration_m_s2"])
				var blend := (p_speed - low_speed) / span
				return lerpf(
					float(low["acceleration_m_s2"]),
					float(high["acceleration_m_s2"]),
					blend
				)
		return float(last["acceleration_m_s2"])


	## Engine acceleration minus aerodynamic/rolling drag at one speed. The
	## reference path is flat, so no grade term is applied.
	func net_acceleration(p_speed: float) -> float:
		return (
			acceleration_at_speed(p_speed)
			- drag_aerodynamic * p_speed * p_speed
			- drag_rolling
		)


	func motor_tuning() -> MotorScript.MotorTuning:
		var curve: Array = []
		for point in acceleration_curve:
			curve.append(
				MotorScript.SpeedAccelerationPoint.make(
					float(point["speed_m_s"]), float(point["acceleration_m_s2"])
				)
			)
		return MotorScript.MotorTuning.make(
			curve,
			braking_acceleration_m_s2,
			drag_aerodynamic,
			drag_rolling,
			yaw_gain_grip,
			max_yaw_rate_rad_s,
			lateral_damping_grip_per_s,
			reverse_trigger_speed_m_s,
			reverse_hold_time_s,
			reverse_acceleration_m_s2,
			reverse_top_speed_m_s,
			yaw_gain_drift,
			lateral_damping_drift_per_s,
			0.0,
			0.0,
			0.0,
		)


	func fingerprint() -> String:
		return JSON.stringify(to_dictionary())


	func to_dictionary() -> Dictionary:
		var curve: Array = []
		for point in acceleration_curve:
			curve.append({
				"speed_m_s": float(point["speed_m_s"]),
				"acceleration_m_s2": float(point["acceleration_m_s2"]),
			})
		return {
			"car_id": car_id,
			"source_revision": source_revision,
			"source_status": source_status,
			"source_content_hash": source_content_hash,
			"top_speed_m_s": top_speed_m_s,
			"acceleration_curve": curve,
			"braking_acceleration_m_s2": braking_acceleration_m_s2,
			"drag_aerodynamic": drag_aerodynamic,
			"drag_rolling": drag_rolling,
			"yaw_gain_grip": yaw_gain_grip,
			"yaw_gain_drift": yaw_gain_drift,
			"lateral_damping_grip_per_s": lateral_damping_grip_per_s,
			"lateral_damping_drift_per_s": lateral_damping_drift_per_s,
			"max_yaw_rate_rad_s": max_yaw_rate_rad_s,
			"drift_entry_min_speed_m_s": drift_entry_min_speed_m_s,
			"drift_target_slip_deg_min": drift_target_slip_deg_min,
			"drift_target_slip_deg_max": drift_target_slip_deg_max,
			"reverse_trigger_speed_m_s": reverse_trigger_speed_m_s,
			"reverse_hold_time_s": reverse_hold_time_s,
			"reverse_acceleration_m_s2": reverse_acceleration_m_s2,
			"reverse_top_speed_m_s": reverse_top_speed_m_s,
		}


## The committed reference path: the handling-fixture segment composite in
## road-plane coordinates. Station is arc length from the first sample.
class ReferencePath extends RefCounted:
	var path_id := ""
	var version := ""
	var stations: Array[float] = []
	var positions: Array[Vector2] = []
	var headings: Array[float] = []
	var curvatures: Array[float] = []
	var widths: Array[float] = []
	var surfaces: Array[String] = []
	var sector_boundaries: Array[float] = []
	var segments: Array[Dictionary] = []
	var provenance := ""


	func sample_count() -> int:
		return stations.size()


	func length_m() -> float:
		if stations.is_empty():
			return 0.0
		return float(stations[stations.size() - 1])


	func last_station() -> float:
		return length_m()


	func is_valid() -> bool:
		var count := stations.size()
		if count < 2:
			return false
		if (
			positions.size() != count
			or headings.size() != count
			or curvatures.size() != count
			or widths.size() != count
			or surfaces.size() != count
		):
			return false
		if absf(float(stations[0])) > ClassicCalibration.STATION_TOLERANCE_M:
			return false
		for index in range(count - 1):
			if (
				not ClassicCalibration._finite(float(stations[index]))
				or not ClassicCalibration._finite(float(stations[index + 1]))
			):
				return false
			if (
				float(stations[index + 1])
				<= float(stations[index]) + ClassicCalibration.STATION_TOLERANCE_M
			):
				return false
		for position in positions:
			if (
				not ClassicCalibration._finite(position.x)
				or not ClassicCalibration._finite(position.y)
			):
				return false
		for heading in headings:
			if not ClassicCalibration._finite(float(heading)):
				return false
		for curvature in curvatures:
			if not ClassicCalibration._finite(float(curvature)):
				return false
		for width in widths:
			if (
				not ClassicCalibration._finite(float(width)) or float(width) <= 0.0
			):
				return false
		if sector_boundaries.size() != ClassicCalibration.SECTOR_COUNT + 1:
			return false
		for index in range(sector_boundaries.size() - 1):
			if (
				not ClassicCalibration._finite(float(sector_boundaries[index]))
				or float(sector_boundaries[index + 1]) <= float(sector_boundaries[index])
			):
				return false
		if absf(float(sector_boundaries[0])) > ClassicCalibration.STATION_TOLERANCE_M:
			return false
		if (
			absf(
				float(sector_boundaries[ClassicCalibration.SECTOR_COUNT]) - length_m()
			) > ClassicCalibration.STATION_TOLERANCE_M
		):
			return false
		return true


	## Largest sample index whose station is at or below `p_station`, clamped
	## to the last segment start. The caller supplies ordered progress; this is
	## not a nearest-point route lookup.
	func segment_index_for_station(p_station: float) -> int:
		var count := stations.size()
		if count < 2:
			return 0
		if p_station <= float(stations[0]):
			return 0
		if p_station >= float(stations[count - 1]):
			return count - 2
		var low := 0
		var high := count - 1
		while low + 1 < high:
			var middle := (low + high) / 2
			if float(stations[middle]) <= p_station:
				low = middle
			else:
				high = middle
		return low


	func to_dictionary() -> Dictionary:
		return {
			"path_id": path_id,
			"version": version,
			"sample_count": sample_count(),
			"length_m": length_m(),
			"sector_boundaries_m": sector_boundaries.duplicate(),
			"segments": segments.duplicate(true),
			"provenance": provenance,
		}


## One difficulty calibration. Field names and semantics mirror the planner's
## `ClassicPlanner.DifficultyProfile`; `planner_profile` is that committed class
## populated with the calibrated values.
class DifficultyCalibration extends RefCounted:
	var difficulty := 0
	var label := ""
	var traffic_age_ticks := 0
	var perception_age_ticks := 0
	var reaction_delay_decisions := 0
	var pass_gap_m := 0.0
	var defend_gap_m := 0.0
	var desired_speed_fraction := Vector2(0.0, 0.0)
	var speed_interval_fraction := Vector2(0.0, 0.0)
	var planner_profile: ClassicPlanner.DifficultyProfile = null
	var note := ""


	func to_dictionary() -> Dictionary:
		return {
			"difficulty": label,
			"difficulty_id": difficulty,
			"traffic_age_ticks": traffic_age_ticks,
			"perception_age_ticks": perception_age_ticks,
			"reaction_delay_decisions": reaction_delay_decisions,
			"pass_gap_m": pass_gap_m,
			"defend_gap_m": defend_gap_m,
			"desired_speed_fraction": [desired_speed_fraction.x, desired_speed_fraction.y],
			"speed_interval_fraction": [speed_interval_fraction.x, speed_interval_fraction.y],
			"planner_profile": {
				"traffic_age_ticks": planner_profile.traffic_age_ticks if planner_profile != null else -1,
				"reaction_delay_decisions": planner_profile.reaction_delay_decisions if planner_profile != null else -1,
				"pass_gap_m": planner_profile.pass_gap_m if planner_profile != null else -1.0,
				"defend_gap_m": planner_profile.defend_gap_m if planner_profile != null else -1.0,
				"speed_interval_fraction": [
					planner_profile.speed_interval_fraction.x,
					planner_profile.speed_interval_fraction.y,
				] if planner_profile != null else [-1.0, -1.0],
			},
			"note": note,
		}


## One Classic personality calibration slot. The three planner presets carry
## the planner enum id; the fourth is a component-local provisional slot.
class PersonalityCalibration extends RefCounted:
	var personality := -1
	var label := ""
	var reaction_delay_offset := 0
	var pace_scale := 1.0
	var pass_gap_scale := 1.0
	var planner_preset := false
	var final_personality := false
	var note := ""


	func to_dictionary() -> Dictionary:
		return {
			"personality": label,
			"personality_id": personality,
			"reaction_delay_offset": reaction_delay_offset,
			"pace_scale": pace_scale,
			"pass_gap_scale": pass_gap_scale,
			"planner_preset": planner_preset,
			"final_personality": final_personality,
			"note": note,
		}


## One deterministic reference run.
class CalibrationRun extends RefCounted:
	var run_index := 0
	var completed := false
	var refusal := ""
	var lap_time_s := 0.0
	var sector_splits_s: Array[float] = []
	var distance_m := 0.0
	var pace_m_s := 0.0
	var minimum_speed_m_s := 0.0
	var maximum_speed_m_s := 0.0
	var ticks := 0
	var target_profile: Array[float] = []
	var target_profile_min_m_s := 0.0
	var target_profile_max_m_s := 0.0
	var target_profile_mean_m_s := 0.0


	func same_as(other: CalibrationRun) -> bool:
		if other == null:
			return false
		if completed != other.completed:
			return false
		if refusal != other.refusal:
			return false
		if sector_splits_s.size() != other.sector_splits_s.size():
			return false
		for index in range(sector_splits_s.size()):
			if not ClassicCalibration._float_equal(
				float(sector_splits_s[index]), float(other.sector_splits_s[index])
			):
				return false
		return (
			ClassicCalibration._float_equal(lap_time_s, other.lap_time_s)
			and ClassicCalibration._float_equal(distance_m, other.distance_m)
			and ClassicCalibration._float_equal(pace_m_s, other.pace_m_s)
			and ClassicCalibration._float_equal(minimum_speed_m_s, other.minimum_speed_m_s)
			and ClassicCalibration._float_equal(maximum_speed_m_s, other.maximum_speed_m_s)
			and ticks == other.ticks
		)


	func to_dictionary() -> Dictionary:
		return {
			"schema": ClassicCalibration.RUN_SCHEMA,
			"run_index": run_index,
			"completed": completed,
			"refusal": refusal,
			"lap_time_s": lap_time_s,
			"sector_splits_s": sector_splits_s.duplicate(),
			"distance_m": distance_m,
			"pace_m_s": pace_m_s,
			"minimum_speed_m_s": minimum_speed_m_s,
			"maximum_speed_m_s": maximum_speed_m_s,
			"ticks": ticks,
			"target_profile_min_m_s": target_profile_min_m_s,
			"target_profile_max_m_s": target_profile_max_m_s,
			"target_profile_mean_m_s": target_profile_mean_m_s,
		}


## One difficulty/personality cell: five runs plus their summary statistics.
class CalibrationCell extends RefCounted:
	var difficulty := 0
	var difficulty_label := ""
	var personality := -1
	var personality_label := ""
	var runs: Array[CalibrationRun] = []
	var median_lap_time_s := 0.0
	var min_lap_time_s := 0.0
	var max_lap_time_s := 0.0
	var spread := 0.0
	var median_sector_splits_s: Array[float] = []
	var physical_limits: PhysicalLimits = null
	var difficulty_calibration: DifficultyCalibration = null
	var personality_calibration: PersonalityCalibration = null


	func to_dictionary() -> Dictionary:
		var runs_dictionary: Array = []
		for run in runs:
			runs_dictionary.append(run.to_dictionary())
		return {
			"schema": ClassicCalibration.CELL_SCHEMA,
			"difficulty": difficulty_label,
			"personality": personality_label,
			"runs": runs_dictionary,
			"median_lap_time_s": median_lap_time_s,
			"min_lap_time_s": min_lap_time_s,
			"max_lap_time_s": max_lap_time_s,
			"spread": spread,
			"median_sector_splits_s": median_sector_splits_s.duplicate(),
			"physical_limits_fingerprint": physical_limits.fingerprint() if physical_limits != null else "",
			"difficulty_calibration": difficulty_calibration.to_dictionary() if difficulty_calibration != null else {},
			"personality_calibration": personality_calibration.to_dictionary() if personality_calibration != null else {},
		}


## The full calibration report.
class CalibrationReport extends RefCounted:
	var reference_path: ReferencePath = null
	var physical_limits: PhysicalLimits = null
	var cells: Array[CalibrationCell] = []
	var invariants: Dictionary = {}


	func run_count() -> int:
		var total := 0
		for cell in cells:
			total += cell.runs.size()
		return total


	func to_dictionary() -> Dictionary:
		var cells_dictionary: Array = []
		for cell in cells:
			cells_dictionary.append(cell.to_dictionary())
		return {
			"schema": ClassicCalibration.SUMMARY_SCHEMA,
			"calibration_id": ClassicCalibration.CALIBRATION_ID,
			"calibration_version": ClassicCalibration.CALIBRATION_VERSION,
			"reference_path": reference_path.to_dictionary() if reference_path != null else {},
			"physical_limits": physical_limits.to_dictionary() if physical_limits != null else {},
			"cells": cells_dictionary,
			"invariants": invariants.duplicate(true),
			"cases": cells.size(),
			"runs": run_count(),
		}


# --- Reference path -----------------------------------------------------------

static func build_reference_path() -> ReferencePath:
	var path := ReferencePath.new()
	path.path_id = REFERENCE_PATH_ID
	path.version = REFERENCE_PATH_VERSION
	var pos := Vector2(0.0, 0.0)
	var heading := 0.0
	var station := 0.0
	_append_sample(
		path, station, pos, heading, 0.0, float(REFERENCE_SEGMENTS[0]["width_m"]),
		String(REFERENCE_SEGMENTS[0]["surface_id"])
	)
	for segment in REFERENCE_SEGMENTS:
		var record: Dictionary = segment.duplicate()
		var start_station := station
		var width := float(record["width_m"])
		var surface := String(record["surface_id"])
		if String(record["type"]) == "straight":
			var length := float(record["length_m"])
			var steps := maxi(1, int(round(length / SAMPLE_SPACING_M)))
			var ds := length / float(steps)
			var start_pos := pos
			var forward := Vector2(sin(heading), cos(heading))
			for index in range(1, steps + 1):
				pos = start_pos + forward * (ds * float(index))
				station += ds
				_append_sample(path, station, pos, heading, 0.0, width, surface)
		else:
			var radius := float(record["radius_m"])
			var angle_rad := deg_to_rad(float(record["angle_deg"]))
			var direction_sign := -1.0 if String(record["direction"]) == "left" else 1.0
			var arc_length := radius * angle_rad
			var steps := maxi(1, int(round(arc_length / SAMPLE_SPACING_M)))
			var dtheta := direction_sign * angle_rad / float(steps)
			var ds := arc_length / float(steps)
			var start_heading := heading
			var right := Vector2(cos(heading), -sin(heading))
			var center := pos + right * (direction_sign * radius)
			var v0 := pos - center
			for index in range(1, steps + 1):
				var theta := dtheta * float(index)
				var v := Vector2(
					v0.x * cos(theta) + v0.y * sin(theta),
					-v0.x * sin(theta) + v0.y * cos(theta)
				)
				pos = center + v
				heading = start_heading + theta
				station += ds
				_append_sample(
					path, station, pos, heading, direction_sign / radius, width, surface
				)
		record["start_station_m"] = start_station
		record["end_station_m"] = station
		path.segments.append(record)
	var total := station
	for index in range(SECTOR_COUNT + 1):
		path.sector_boundaries.append(total * float(index) / float(SECTOR_COUNT))
	path.provenance = (
		"Composite of the committed handling-fixture segment shapes in "
		+ "fixtures/handling/{straight,sweeper,hairpin,esses,gravel}.json; "
		+ "flat road plane, arc-length stations, four equal-distance sectors."
	)
	return path


static func _append_sample(
	path: ReferencePath,
	p_station: float,
	p_position: Vector2,
	p_heading: float,
	p_curvature: float,
	p_width: float,
	p_surface: String
) -> void:
	path.stations.append(p_station)
	path.positions.append(p_position)
	path.headings.append(p_heading)
	path.curvatures.append(p_curvature)
	path.widths.append(p_width)
	path.surfaces.append(p_surface)


# --- Physical limits ----------------------------------------------------------

## Build the committed physical-limit record from the balanced-starter recipe
## dictionary. Pure: reads only the supplied dictionary.
static func build_physical_limits(recipe: Dictionary) -> Dictionary:
	if not (recipe is Dictionary):
		return _limits_refusal("recipe must be a dictionary")
	var car_id := String(recipe.get("car_id", ""))
	if car_id.is_empty():
		return _limits_refusal("recipe car_id is missing")
	var engine = recipe.get("engine")
	if not (engine is Dictionary):
		return _limits_refusal("recipe engine block is missing")
	var top_speed_kmh := _as_finite_float(engine.get("top_speed_kmh", NAN))
	if is_nan(top_speed_kmh) or top_speed_kmh <= 0.0:
		return _limits_refusal("engine.top_speed_kmh must be positive and finite")
	var handling = recipe.get("handling")
	if not (handling is Dictionary):
		return _limits_refusal("recipe handling block is missing")
	var curve: Array[Dictionary] = []
	var raw_curve = handling.get("acceleration_curve")
	if not (raw_curve is Array) or raw_curve.is_empty():
		return _limits_refusal("handling.acceleration_curve must be a non-empty array")
	var previous_speed := -INF
	for point in raw_curve:
		if not (point is Dictionary):
			return _limits_refusal("acceleration_curve point must be a dictionary")
		var speed := _as_finite_float(point.get("speed_m_s", NAN))
		var acceleration := _as_finite_float(point.get("acceleration_m_s2", NAN))
		if is_nan(speed) or is_nan(acceleration) or speed < 0.0 or acceleration < 0.0:
			return _limits_refusal("acceleration_curve point has an invalid value")
		if speed <= previous_speed:
			return _limits_refusal("acceleration_curve speeds must strictly increase")
		previous_speed = speed
		curve.append({"speed_m_s": speed, "acceleration_m_s2": acceleration})
	var braking := _as_finite_float(handling.get("braking_acceleration_m_s2", NAN))
	if is_nan(braking) or braking < 0.0:
		return _limits_refusal("handling.braking_acceleration_m_s2 must be finite and nonnegative")
	var drag = handling.get("drag")
	if not (drag is Dictionary):
		return _limits_refusal("handling.drag block is missing")
	var drag_aero := _as_finite_float(drag.get("aerodynamic", NAN))
	var drag_rolling := _as_finite_float(drag.get("rolling", NAN))
	if is_nan(drag_aero) or drag_aero < 0.0 or is_nan(drag_rolling) or drag_rolling < 0.0:
		return _limits_refusal("handling.drag coefficients must be finite and nonnegative")
	var yaw = handling.get("yaw_gain")
	if not (yaw is Dictionary):
		return _limits_refusal("handling.yaw_gain block is missing")
	var yaw_grip := _as_finite_float(yaw.get("grip", NAN))
	var yaw_drift := _as_finite_float(yaw.get("drift", NAN))
	if is_nan(yaw_grip) or yaw_grip < 0.0 or is_nan(yaw_drift) or yaw_drift < 0.0:
		return _limits_refusal("handling.yaw_gain values must be finite and nonnegative")
	var damping = handling.get("lateral_damping")
	if not (damping is Dictionary):
		return _limits_refusal("handling.lateral_damping block is missing")
	var damping_grip := _as_finite_float(damping.get("grip_per_s", NAN))
	var damping_drift := _as_finite_float(damping.get("drift_per_s", NAN))
	if (
		is_nan(damping_grip) or damping_grip < 0.0
		or is_nan(damping_drift) or damping_drift < 0.0
	):
		return _limits_refusal("handling.lateral_damping values must be finite and nonnegative")
	var max_yaw := _as_finite_float(handling.get("max_yaw_rate_rad_s", NAN))
	if is_nan(max_yaw) or max_yaw <= 0.0:
		return _limits_refusal("handling.max_yaw_rate_rad_s must be positive and finite")
	var drift = handling.get("drift")
	if not (drift is Dictionary):
		return _limits_refusal("handling.drift block is missing")
	var drift_entry := _as_finite_float(drift.get("entry_min_speed_m_s", NAN))
	var slip_min := _as_finite_float(drift.get("target_slip_deg_min", NAN))
	var slip_max := _as_finite_float(drift.get("target_slip_deg_max", NAN))
	if (
		is_nan(drift_entry) or drift_entry < 0.0
		or is_nan(slip_min) or is_nan(slip_max) or slip_min < 0.0 or slip_max < slip_min
	):
		return _limits_refusal("handling.drift values are invalid")
	var reverse_trigger := _as_finite_float(handling.get("reverse_trigger_speed_m_s", NAN))
	var reverse_hold := _as_finite_float(handling.get("reverse_hold_time_s", NAN))
	var reverse_accel := _as_finite_float(handling.get("reverse_acceleration_m_s2", NAN))
	var reverse_top := _as_finite_float(handling.get("reverse_top_speed_m_s", NAN))
	if (
		is_nan(reverse_trigger) or reverse_trigger < 0.0
		or is_nan(reverse_hold) or reverse_hold < 0.0
		or is_nan(reverse_accel) or reverse_accel < 0.0
		or is_nan(reverse_top) or reverse_top < 0.0
	):
		return _limits_refusal("handling reverse values are invalid")
	var limits := PhysicalLimits.new()
	limits.car_id = car_id
	limits.source_revision = String(recipe.get("revision", ""))
	limits.source_status = String(recipe.get("status", ""))
	limits.source_content_hash = String(recipe.get("content_hash", ""))
	limits.top_speed_m_s = top_speed_kmh / 3.6
	limits.acceleration_curve = curve
	limits.braking_acceleration_m_s2 = braking
	limits.drag_aerodynamic = drag_aero
	limits.drag_rolling = drag_rolling
	limits.yaw_gain_grip = yaw_grip
	limits.yaw_gain_drift = yaw_drift
	limits.lateral_damping_grip_per_s = damping_grip
	limits.lateral_damping_drift_per_s = damping_drift
	limits.max_yaw_rate_rad_s = max_yaw
	limits.drift_entry_min_speed_m_s = drift_entry
	limits.drift_target_slip_deg_min = slip_min
	limits.drift_target_slip_deg_max = slip_max
	limits.reverse_trigger_speed_m_s = reverse_trigger
	limits.reverse_hold_time_s = reverse_hold
	limits.reverse_acceleration_m_s2 = reverse_accel
	limits.reverse_top_speed_m_s = reverse_top
	return {"ok": true, "limits": limits, "error": ""}


static func _limits_refusal(detail: String) -> Dictionary:
	return {"ok": false, "limits": null, "error": detail}


# --- Difficulty and personality calibrations ----------------------------------

static func build_difficulty_calibration(p_difficulty: int) -> DifficultyCalibration:
	var label := difficulty_label(p_difficulty)
	var calibration := DifficultyCalibration.new()
	calibration.difficulty = p_difficulty
	calibration.label = label
	calibration.traffic_age_ticks = int(PERCEPTION_AGE_TICKS[label])
	calibration.perception_age_ticks = int(PERCEPTION_AGE_TICKS[label])
	calibration.reaction_delay_decisions = int(REACTION_DELAY_DECISIONS[label])
	calibration.pass_gap_m = float(PASS_GAP_M[label])
	calibration.defend_gap_m = float(DEFEND_GAP_M[label])
	calibration.desired_speed_fraction = DESIRED_SPEED_FRACTION[label]
	calibration.speed_interval_fraction = DESIRED_SPEED_FRACTION[label]
	calibration.note = (
		"Desired speed profile is a fraction of the CalibrationDriver reference "
		+ "profile (docs/GAME_DESIGN.md). The planner's speed_interval_fraction "
		+ "field is a top-speed fraction; reconciling the two parameterizations "
		+ "is an M4.3 integration decision."
	)
	var profile := PlannerScript.DifficultyProfile.new()
	profile.difficulty = p_difficulty
	profile.label = label
	profile.traffic_age_ticks = calibration.traffic_age_ticks
	profile.reaction_delay_decisions = calibration.reaction_delay_decisions
	profile.pass_gap_m = calibration.pass_gap_m
	profile.defend_gap_m = calibration.defend_gap_m
	profile.speed_interval_fraction = calibration.speed_interval_fraction
	calibration.planner_profile = profile
	return calibration


static func build_personality_calibration(p_personality: int) -> PersonalityCalibration:
	var label := personality_label(p_personality)
	var calibration := PersonalityCalibration.new()
	calibration.personality = p_personality
	calibration.label = label
	calibration.reaction_delay_offset = int(PERSONALITY_REACTION_OFFSET[label])
	calibration.pace_scale = float(PERSONALITY_PACE_SCALE[label])
	calibration.pass_gap_scale = float(PERSONALITY_PASS_GAP_SCALE[label])
	calibration.planner_preset = label in ["cautious", "balanced", "assertive"]
	calibration.final_personality = false
	if calibration.planner_preset:
		calibration.note = "Planner PersonalityProfile preset values."
	else:
		calibration.note = (
			"Provisional fourth slot; the final four Classic personalities are "
			+ "separate work and are not finalized here."
		)
	return calibration


static func difficulty_label(p_difficulty: int) -> String:
	match p_difficulty:
		PlannerScript.Difficulty.RACER:
			return "racer"
		PlannerScript.Difficulty.EXPERT:
			return "expert"
		_:
			return "rookie"


static func personality_label(p_personality: int) -> String:
	match p_personality:
		PlannerScript.Personality.CAUTIOUS:
			return "cautious"
		PlannerScript.Personality.ASSERTIVE:
			return "assertive"
		PERSONALITY_RESERVED:
			return "reserved"
		_:
			return "balanced"


# --- Speed profiles -----------------------------------------------------------

## The CalibrationDriver reference speed profile: the conservative lateral
## limit, then acceleration and braking passes over the path arc.
static func reference_speed_profile(
	path: ReferencePath, limits: PhysicalLimits
) -> Array[float]:
	var count := path.sample_count()
	var speeds: Array[float] = []
	for index in range(count):
		var curvature := absf(float(path.curvatures[index]))
		var limit := limits.top_speed_m_s
		if curvature > 1.0e-9:
			limit = minf(limit, sqrt(REFERENCE_LATERAL_M_S2 / curvature))
		speeds.append(limit)
	for _iteration in range(PROFILE_PASSES):
		for index in range(count - 1):
			var distance := float(path.stations[index + 1]) - float(path.stations[index])
			var acceleration := limits.net_acceleration(float(speeds[index]))
			var allowed := sqrt(
				float(speeds[index]) * float(speeds[index])
				+ 2.0 * maxf(0.0, acceleration) * distance
			)
			if allowed < float(speeds[index + 1]):
				speeds[index + 1] = allowed
		for index in range(count - 2, -1, -1):
			var distance := float(path.stations[index + 1]) - float(path.stations[index])
			var allowed := sqrt(
				float(speeds[index + 1]) * float(speeds[index + 1])
				+ 2.0 * limits.braking_acceleration_m_s2 * distance
			)
			if allowed < float(speeds[index]):
				speeds[index] = allowed
		for index in range(count):
			var curvature := absf(float(path.curvatures[index]))
			if curvature > 1.0e-9:
				var lateral := sqrt(REFERENCE_LATERAL_M_S2 / curvature)
				if lateral < float(speeds[index]):
					speeds[index] = lateral
	return speeds


## The cell's target speed profile: the desired speed-profile interval midpoint
## scaled by the personality pace scale, clamped to the physical top speed.
static func target_speed_profile(
	path: ReferencePath,
	limits: PhysicalLimits,
	p_difficulty: DifficultyCalibration,
	p_personality: PersonalityCalibration
) -> Array[float]:
	var reference := reference_speed_profile(path, limits)
	var interval := p_difficulty.desired_speed_fraction
	var fraction := (
		interval.x + REFERENCE_PACE_NORM * (interval.y - interval.x)
	) * p_personality.pace_scale
	var profile: Array[float] = []
	for index in range(reference.size()):
		profile.append(clampf(fraction * float(reference[index]), 0.0, limits.top_speed_m_s))
	return profile


# --- Runs ---------------------------------------------------------------------

## One deterministic longitudinal reference run. The committed CalibrationDriver
## supplies throttle/brake from the target speed profile at the lookahead
## station; the committed ArcadeMotor integrates the physical limits. Lateral
## steering and drift execution are not exercised.
static func run_reference(
	path: ReferencePath,
	target_profile: Array[float],
	limits: PhysicalLimits,
	p_run_index: int
) -> CalibrationRun:
	var run := CalibrationRun.new()
	run.run_index = p_run_index
	var target_copy: Array[float] = []
	for value in target_profile:
		target_copy.append(float(value))
	run.target_profile = target_copy
	_profile_summary(run)
	if path == null or not path.is_valid():
		run.refusal = "invalid_reference_path"
		return run
	if limits == null or target_profile.size() != path.sample_count():
		run.refusal = "invalid_inputs"
		return run
	var motor := limits.motor_tuning()
	if motor == null or not motor.is_valid():
		run.refusal = "invalid_motor_tuning"
		return run
	var calibration_path := CalibrationDriverScript.CalibrationPath.from_arrays(
		path.stations, path.positions, target_profile, REFERENCE_PATH_VERSION
	)
	if not calibration_path.is_valid():
		run.refusal = "invalid_calibration_path"
		return run
	var tuning := CalibrationDriverScript.Tuning.make(
		FOLLOWER_LOOKAHEAD_BASE_M,
		FOLLOWER_LOOKAHEAD_SPEED_GAIN_S,
		FOLLOWER_LOOKAHEAD_MAX_M,
		FOLLOWER_STEER_GAIN_PER_RAD,
		FOLLOWER_MAX_STEER,
		FOLLOWER_THROTTLE_GAIN_PER_M_S,
		FOLLOWER_BRAKE_GAIN_PER_M_S,
		FOLLOWER_SPEED_DEADBAND_M_S,
	)
	var speed := float(target_profile[0])
	var station := 0.0
	var tick := 0
	var sector_index := 0
	var sector_start_time := 0.0
	var splits: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var minimum_speed := INF
	var maximum_speed := 0.0
	var held_throttle := 0.0
	var held_brake := 0.0
	while station < path.last_station() - STATION_TOLERANCE_M and tick < MAX_RUN_TICKS:
		var index := path.segment_index_for_station(station)
		var state := CarStateScript.new()
		var heading := float(path.headings[index])
		state.position_m = path.positions[index]
		state.velocity_m_s = Vector2(sin(heading), cos(heading)) * speed
		state.heading_rad = heading
		state.grounded = true
		if tick % FOLLOWER_COMMAND_HOLD_TICKS == 0:
			var decision := CalibrationDriverScript.decide(
				state, calibration_path, station, tuning
			)
			if not decision.accepted:
				run.refusal = "follower_refusal_" + decision.refusal_label
				break
			held_throttle = decision.command.throttle
			held_brake = decision.command.brake
		var command := DriverCommandScript.create(
			0.0, held_throttle, held_brake, 0.0, false, false
		)
		var proposal := MotorScript.propose(state, command, motor, DT)
		if proposal == null:
			run.refusal = "motor_refusal"
			break
		var new_speed := proposal.state.forward_speed_m_s()
		if not _finite(new_speed) or new_speed < 0.0:
			run.refusal = "nonfinite_speed"
			break
		speed = minf(new_speed, limits.top_speed_m_s)
		station += speed * DT
		tick += 1
		minimum_speed = minf(minimum_speed, speed)
		maximum_speed = maxf(maximum_speed, speed)
		while (
			sector_index + 1 < path.sector_boundaries.size()
			and station >= float(path.sector_boundaries[sector_index + 1])
		):
			var split_time := float(tick) * DT - sector_start_time
			splits[sector_index] = split_time
			sector_start_time = float(tick) * DT
			sector_index += 1
	run.ticks = tick
	run.distance_m = station
	run.lap_time_s = float(tick) * DT
	run.sector_splits_s = splits
	run.minimum_speed_m_s = minimum_speed
	run.maximum_speed_m_s = maximum_speed
	run.pace_m_s = run.distance_m / run.lap_time_s if run.lap_time_s > 0.0 else 0.0
	if run.refusal.is_empty() and station >= path.last_station() - STATION_TOLERANCE_M:
		run.completed = true
		if sector_index < SECTOR_COUNT:
			splits[sector_index] = run.lap_time_s - sector_start_time
	return run


static func _profile_summary(run: CalibrationRun) -> void:
	if run.target_profile.is_empty():
		return
	var minimum := INF
	var maximum := 0.0
	var total := 0.0
	for value in run.target_profile:
		var speed := float(value)
		minimum = minf(minimum, speed)
		maximum = maxf(maximum, speed)
		total += speed
	run.target_profile_min_m_s = minimum
	run.target_profile_max_m_s = maximum
	run.target_profile_mean_m_s = total / float(run.target_profile.size())


# --- Cells and report ---------------------------------------------------------

static func calibrate_cell(
	path: ReferencePath,
	limits: PhysicalLimits,
	p_difficulty: int,
	p_personality: int
) -> CalibrationCell:
	var difficulty := build_difficulty_calibration(p_difficulty)
	var personality := build_personality_calibration(p_personality)
	var target := target_speed_profile(path, limits, difficulty, personality)
	var cell := CalibrationCell.new()
	cell.difficulty = p_difficulty
	cell.difficulty_label = difficulty.label
	cell.personality = p_personality
	cell.personality_label = personality.label
	cell.difficulty_calibration = difficulty
	cell.personality_calibration = personality
	cell.physical_limits = limits
	for index in range(RUNS_PER_CELL):
		cell.runs.append(run_reference(path, target, limits, index))
	var times: Array[float] = []
	for run in cell.runs:
		times.append(run.lap_time_s)
	cell.min_lap_time_s = _minimum(times)
	cell.max_lap_time_s = _maximum(times)
	cell.median_lap_time_s = _median(times)
	if cell.median_lap_time_s > 0.0:
		cell.spread = (cell.max_lap_time_s - cell.min_lap_time_s) / cell.median_lap_time_s
	var sector_medians: Array[float] = []
	for sector in range(SECTOR_COUNT):
		var values: Array[float] = []
		for run in cell.runs:
			if sector < run.sector_splits_s.size():
				values.append(float(run.sector_splits_s[sector]))
		sector_medians.append(_median(values))
	cell.median_sector_splits_s = sector_medians
	return cell


static func calibrate_all(
	path: ReferencePath, limits: PhysicalLimits
) -> CalibrationReport:
	var report := CalibrationReport.new()
	report.reference_path = path
	report.physical_limits = limits
	for difficulty in DIFFICULTY_LABELS.size():
		for personality in PERSONALITY_LABELS.size():
			report.cells.append(
				calibrate_cell(path, limits, difficulty, personality)
			)
	report.invariants = check_invariants(report, limits)
	return report


# --- Invariants ---------------------------------------------------------------

## True when every cell carries the identical committed physical-limit record.
static func physical_limits_unchanged(
	cells: Array[CalibrationCell], limits: PhysicalLimits
) -> bool:
	if limits == null:
		return false
	for cell in cells:
		if cell.physical_limits == null or not cell.physical_limits.same_as(limits):
			return false
	return true


static func check_invariants(
	report: CalibrationReport, limits: PhysicalLimits
) -> Dictionary:
	var result := {}
	var cells: Array[CalibrationCell] = report.cells
	result["reference_path_valid"] = (
		report.reference_path != null and report.reference_path.is_valid()
	)
	result["cell_count"] = cells.size()
	result["run_count"] = report.run_count()
	result["all_runs_completed"] = true
	result["all_runs_deterministic"] = true
	result["spread_zero"] = true
	result["sector_splits_sum"] = true
	result["physical_limits_unchanged"] = physical_limits_unchanged(cells, limits)
	result["difficulty_ordering"] = true
	result["perception_age_ordering"] = true
	result["reaction_delay_ordering"] = true
	result["desired_profile_ordering"] = true
	result["target_profile_within_limits"] = true
	result["four_personality_slots"] = true
	result["three_difficulty_slots"] = true
	result["no_final_personality"] = true
	var personality_labels := {}
	var difficulty_labels := {}
	for cell in cells:
		personality_labels[cell.personality_label] = true
		difficulty_labels[cell.difficulty_label] = true
	result["four_personality_slots"] = (
		personality_labels.size() == PERSONALITY_LABELS.size()
	)
	result["three_difficulty_slots"] = (
		difficulty_labels.size() == DIFFICULTY_LABELS.size()
	)

	for cell in cells:
		if cell.runs.size() != RUNS_PER_CELL:
			result["all_runs_completed"] = false
		for run in cell.runs:
			if not run.completed or not run.refusal.is_empty():
				result["all_runs_completed"] = false
			if run.sector_splits_s.size() != SECTOR_COUNT:
				result["sector_splits_sum"] = false
			else:
				var total := 0.0
				for split in run.sector_splits_s:
					total += float(split)
				if absf(total - run.lap_time_s) > TIME_TOLERANCE_S:
					result["sector_splits_sum"] = false
		for index in range(1, cell.runs.size()):
			if not cell.runs[0].same_as(cell.runs[index]):
				result["all_runs_deterministic"] = false
		if cell.spread > 0.0:
			result["spread_zero"] = false
		if cell.personality_calibration.final_personality:
			result["no_final_personality"] = false
		if cell.personality_calibration.label not in PERSONALITY_LABELS:
			result["four_personality_slots"] = false
		if cell.difficulty_calibration.label not in DIFFICULTY_LABELS:
			result["three_difficulty_slots"] = false
		var target := target_speed_profile(
			report.reference_path, limits,
			cell.difficulty_calibration, cell.personality_calibration
		)
		for value in target:
			if float(value) < 0.0 or float(value) > limits.top_speed_m_s + SPEED_TOLERANCE_M_S:
				result["target_profile_within_limits"] = false

	result["perception_age_ordering"] = (
		int(PERCEPTION_AGE_TICKS["rookie"]) > int(PERCEPTION_AGE_TICKS["racer"])
		and int(PERCEPTION_AGE_TICKS["racer"]) > int(PERCEPTION_AGE_TICKS["expert"])
	)
	result["reaction_delay_ordering"] = (
		int(REACTION_DELAY_DECISIONS["rookie"]) > int(REACTION_DELAY_DECISIONS["racer"])
		and int(REACTION_DELAY_DECISIONS["racer"]) >= int(REACTION_DELAY_DECISIONS["expert"])
	)
	result["desired_profile_ordering"] = (
		DESIRED_SPEED_FRACTION["rookie"].x < DESIRED_SPEED_FRACTION["racer"].x
		and DESIRED_SPEED_FRACTION["racer"].x < DESIRED_SPEED_FRACTION["expert"].x
		and DESIRED_SPEED_FRACTION["rookie"].y < DESIRED_SPEED_FRACTION["racer"].y
		and DESIRED_SPEED_FRACTION["racer"].y < DESIRED_SPEED_FRACTION["expert"].y
	)
	# Difficulty ordering: for one fixed personality, the median lap time must
	# decrease rookie -> racer -> expert (target speed increases).
	var balanced_cells := {}
	for cell in cells:
		if cell.personality_label == "balanced":
			balanced_cells[cell.difficulty_label] = cell
	if balanced_cells.size() == 3:
		var rookie: CalibrationCell = balanced_cells["rookie"]
		var racer: CalibrationCell = balanced_cells["racer"]
		var expert: CalibrationCell = balanced_cells["expert"]
		result["difficulty_ordering"] = (
			rookie.median_lap_time_s > racer.median_lap_time_s
			and racer.median_lap_time_s > expert.median_lap_time_s
		)
	else:
		result["difficulty_ordering"] = false

	var invariant_keys := [
		"reference_path_valid",
		"all_runs_completed",
		"all_runs_deterministic",
		"spread_zero",
		"sector_splits_sum",
		"physical_limits_unchanged",
		"difficulty_ordering",
		"perception_age_ordering",
		"reaction_delay_ordering",
		"desired_profile_ordering",
		"target_profile_within_limits",
		"four_personality_slots",
		"three_difficulty_slots",
		"no_final_personality",
	]
	var all_passed := true
	for key in invariant_keys:
		if not bool(result[key]):
			all_passed = false
	result["pass"] = all_passed
	return result


# --- Helpers ------------------------------------------------------------------

static func _median(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return float(sorted[sorted.size() / 2])


static func _minimum(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var minimum := INF
	for value in values:
		minimum = minf(minimum, float(value))
	return minimum


static func _maximum(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var maximum := -INF
	for value in values:
		maximum = maxf(maximum, float(value))
	return maximum


static func _as_finite_float(value, default: float = NAN) -> float:
	if typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT:
		var number := float(value)
		return number if _finite(number) else default
	return default


static func _finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)


static func _float_equal(first: float, second: float) -> bool:
	return first == second
