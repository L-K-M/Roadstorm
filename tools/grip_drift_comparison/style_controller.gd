extends RefCounted
## J39 limit-seeking grip and drift controllers (version 1.0.0).
##
## Both styles share one line family, one speed law and one committed
## `CalibrationDriver` pursuit for ordinary steering. Each has exactly one
## searched limit parameter `a` (m/s^2) that sets its speed profile and one
## searched line usage. Neither reads a car coefficient object. `a` is a
## speed-profile parameter, not a measured lateral-capability ceiling.
##
## Grip: pursuit steering on the line, throttle and brake track the profile.
##
## Drift: grip driving between corners with the drift profile. Before each
## corner the controller taps the handbrake once with full steer into the turn
## when the line's turn-in point is `ENTRY_LEAD_S` ahead. While the drift model
## is in ENTRY or SUSTAINED, steering holds the nose `TARGET_SLIP_DEG` inside
## the travel direction plus a bounded pursuit correction, with |steer| kept
## at or above `STEER_FLOOR` so a held drift is never read as an unwind. When
## the nose reaches the corner's exit heading the controller unwinds (|steer|
## below the 0.2 unwind threshold) and the drift model recovers. Throttle and
## brake use the same speed law as grip.

const DriverScript := preload("res://src/calibration/calibration_driver.gd")
const CommandScript := preload("res://src/simulation/driver_command.gd")
const PhaseScript := preload("res://src/simulation/drift_phase_model.gd")
const LineScript := preload("res://tools/grip_drift_comparison/limit_line.gd")

const VERSION := "1.0.0"
enum Style { GRIP, DRIFT }
enum DriftStage { APPROACH, HOLD, UNWIND }

const SPEED_PREVIEW_S := 0.1
const THROTTLE_GAIN_PER_M_S := 3.0
const BRAKE_GAIN_PER_M_S := 1.5
const BRAKE_DEADBAND_M_S := 0.3
const TARGET_SLIP_DEG := 25.0
const NOSE_GAIN_PER_RAD := 6.0
const PATH_GAIN := 0.5
const PATH_CORRECTION_MAX_RAD := 0.09
const HOLD_THROTTLE_BIAS := 0.5
const HOLD_THROTTLE_PATH_GAIN_PER_RAD := 8.0
const HOLD_THROTTLE_SPEED_GAIN_PER_M_S := 0.3
## While the drift model blends grip back in, ordinary pursuit steering is
## limited so a large pursuit correction cannot spin the car.
const RECOVERY_STEER_MAX := 0.5
const STEER_FLOOR := 0.22
const UNWIND_STEER_MAX := 0.18
const ENTRY_LEAD_S := 0.2
const ENTRY_MIN_SPEED_M_S := 12.5
const TURN_IN_FRACTION := 0.5
const TURN_IN_SEARCH_BACK_M := 80.0
const EXIT_FORCE_TRAIL_M := 12.0
const EXIT_FREE_TRAIL_M := 10.0
const LOOKAHEAD_MIN_M := 8.0
const LOOKAHEAD_GAIN_S := 0.5
const LOOKAHEAD_MAX_M := 25.0

var style: int = Style.GRIP
var track = null
var line = null
var profile := PackedFloat64Array()
var a_param := 0.0
var driver_tuning: DriverScript.Tuning = null

var drift_stage: int = DriftStage.APPROACH
var corner_index := 0
## Per corner: line turn-in station.
var turn_in_s: Array = []
var tapped_tick := -1
## Station before which the drift profile no longer caps speed (set at unwind).
var free_until_s := -INF
var drift_log: Array = []


func setup(p_style: int, p_track, p_line, p_a: float) -> void:
	style = p_style
	track = p_track
	line = p_line
	a_param = p_a
	profile = line.speed_profile(p_a)
	driver_tuning = DriverScript.Tuning.make(4.0, 0.45, 26.0, 2.0, 1.0, 0.4, 0.8, 0.25)
	turn_in_s.clear()
	for corner in track.corners:
		turn_in_s.append(_line_turn_in(corner))


func _line_turn_in(corner: Dictionary) -> float:
	# The authored corner entry gate is the turn-in reference for every line.
	return float(corner["entry_s_m"])


## One command from committed inputs. `phase` is the committed drift phase.
func decide(state: CarState, station: float, phase: int, tick: int) -> DriverCommand:
	var progress: float = line.line_progress(track, station)
	var decision: DriverScript.Decision = DriverScript.decide(state, line.path, progress, driver_tuning)
	if not decision.accepted:
		return null
	var pursuit_steer := decision.command.steer
	var speed := state.speed_m_s()
	var preview_i: int = track.index_at(station + speed * SPEED_PREVIEW_S)
	var target_speed := float(profile[preview_i])
	if style == Style.DRIFT and station < free_until_s:
		# After a drift's unwind the rest of that corner is driven in grip, so
		# the drift profile no longer caps it; only the braking envelope back
		# from the point after the corner remains.
		var free_i: int = track.index_at(free_until_s)
		var envelope := sqrt(float(profile[free_i]) * float(profile[free_i]) + 2.0 * LineScript.PROFILE_BRAKE_M_S2 * maxf(0.0, free_until_s - station))
		target_speed = minf(LineScript.PROFILE_SPEED_CAP_M_S, envelope)
	var error := target_speed - speed
	var throttle := clampf(THROTTLE_GAIN_PER_M_S * error, 0.0, 1.0)
	var brake := clampf(BRAKE_GAIN_PER_M_S * (-error - BRAKE_DEADBAND_M_S), 0.0, 1.0)
	if throttle > 0.0:
		brake = 0.0
	if style == Style.GRIP:
		return CommandScript.create(pursuit_steer, throttle, brake, 0.0)
	if phase == PhaseScript.Phase.RECOVERY:
		pursuit_steer = clampf(pursuit_steer, -RECOVERY_STEER_MAX, RECOVERY_STEER_MAX)
	return _drift_command(state, station, phase, tick, pursuit_steer, throttle, brake, progress)


func _drift_command(
	state: CarState, station: float, phase: int, tick: int,
	pursuit_steer: float, throttle: float, brake: float, progress: float
) -> DriverCommand:
	var drifting := phase == PhaseScript.Phase.ENTRY or phase == PhaseScript.Phase.SUSTAINED
	if corner_index >= track.corners.size():
		return CommandScript.create(pursuit_steer if not drifting else clampf(pursuit_steer, -UNWIND_STEER_MAX, UNWIND_STEER_MAX), throttle, brake, 0.0)
	var corner: Dictionary = track.corners[corner_index]
	var sign := float(corner["sign"])
	match drift_stage:
		DriftStage.APPROACH:
			var trigger := float(turn_in_s[corner_index]) - state.speed_m_s() * ENTRY_LEAD_S
			if (
				phase == PhaseScript.Phase.GRIP
				and station >= trigger
				and station < float(corner["exit_s_m"])
				and state.forward_speed_m_s() > ENTRY_MIN_SPEED_M_S
			):
				drift_stage = DriftStage.HOLD
				tapped_tick = tick
				drift_log.append({"corner": corner["id"], "tap_tick": tick, "tap_station_m": station})
				return CommandScript.create(sign, throttle, 0.0, 1.0)
			if station >= float(corner["exit_s_m"]):
				# The corner passed without an entry; the run reports it.
				drift_log.append({"corner": corner["id"], "missed": true, "station_m": station})
				corner_index += 1
			return CommandScript.create(pursuit_steer, throttle, brake, 0.0)
		DriftStage.HOLD:
			if not drifting and tick > tapped_tick + 2:
				# The model refused or left the drift on its own.
				drift_stage = DriftStage.APPROACH
				corner_index += 1
				return CommandScript.create(pursuit_steer, throttle, brake, 0.0)
			var nose := state.heading_rad
			var exit_heading := float(corner["exit_heading_rad"])
			if (
				sign * wrapf(exit_heading - nose, -PI, PI) <= 0.0
				or station >= float(corner["exit_s_m"]) + EXIT_FORCE_TRAIL_M
			):
				drift_stage = DriftStage.UNWIND
				free_until_s = float(corner["exit_s_m"]) + EXIT_FREE_TRAIL_M
				drift_log[drift_log.size() - 1]["unwind_tick"] = tick
				drift_log[drift_log.size() - 1]["unwind_station_m"] = station
				return CommandScript.create(clampf(pursuit_steer, -UNWIND_STEER_MAX, UNWIND_STEER_MAX), throttle, brake, 0.0)
			var velocity := state.velocity_m_s
			var travel := atan2(velocity.x, velocity.y)
			var lookahead := clampf(LOOKAHEAD_GAIN_S * state.speed_m_s(), LOOKAHEAD_MIN_M, LOOKAHEAD_MAX_M)
			var target: Vector2 = line.path.interpolate_at(progress + lookahead).position_m
			var to_target := target - state.position_m
			var bearing := wrapf(atan2(to_target.x, to_target.y) - travel, -PI, PI)
			var correction := clampf(PATH_GAIN * bearing, -PATH_CORRECTION_MAX_RAD, PATH_CORRECTION_MAX_RAD)
			var desired := travel + sign * deg_to_rad(TARGET_SLIP_DEG) + correction
			var steer := clampf(NOSE_GAIN_PER_RAD * wrapf(desired - nose, -PI, PI), -1.0, 1.0)
			if absf(steer) < STEER_FLOOR:
				steer = STEER_FLOOR * (signf(steer) if steer != 0.0 else sign)
			# During a held drift the drive force along the slipping nose and
			# the throttle term of the drift-rotation modulation pull the travel
			# direction inward immediately, while lifting barely slows the car.
			# Throttle therefore steers the line: more when the line target is
			# toward the inside (car wide), less when it is toward the outside
			# (car tight), around a speed-tracking term on the searched profile.
			# Brake is used only when the car is tight and over the profile.
			var inside := sign * bearing
			var speed_error := float(profile[track.index_at(station + state.speed_m_s() * SPEED_PREVIEW_S)]) - state.speed_m_s()
			var hold_throttle := clampf(
				HOLD_THROTTLE_BIAS + HOLD_THROTTLE_PATH_GAIN_PER_RAD * inside
				+ HOLD_THROTTLE_SPEED_GAIN_PER_M_S * speed_error,
				0.0, 1.0
			)
			var hold_brake := 0.0
			if hold_throttle <= 0.0 and inside < 0.0:
				hold_brake = clampf(BRAKE_GAIN_PER_M_S * (-speed_error - BRAKE_DEADBAND_M_S), 0.0, 1.0)
			return CommandScript.create(steer, hold_throttle, hold_brake, 0.0)
		DriftStage.UNWIND:
			if not drifting:
				drift_stage = DriftStage.APPROACH
				drift_log[drift_log.size() - 1]["recovery_tick"] = tick
				corner_index += 1
				return CommandScript.create(pursuit_steer, throttle, brake, 0.0)
			return CommandScript.create(clampf(pursuit_steer, -UNWIND_STEER_MAX, UNWIND_STEER_MAX), throttle, brake, 0.0)
	return CommandScript.create(pursuit_steer, throttle, brake, 0.0)
