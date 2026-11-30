class_name HandlingDriftSchedule
extends RefCounted
## Deterministic scripted drift schedule for the M1.7 handling comparison.
##
## The schedule is a pure function of the committed car state, the authored
## fixture path and the fixture's corner-entry/exit stations. It borrows the
## committed `CalibrationDriver` speed law (throttle/brake and the lookahead
## bearing) and adds the two inputs the `DriftPhaseModel` needs: a true
## handbrake rising edge and a steering level at or above the model's unwind
## threshold. While the drift window is active the steer magnitude is held at
## `STEER_LEVEL`; a sign flip follows the driver's bearing so the car tracks
## the authored corner instead of applying one continuous lock. Between flips
## the sign is held, which keeps `|steer|` above the model's provisional 0.2
## unwind threshold and so keeps the phase model out of steering-unwind
## recovery.
##
## The schedule carries no car coefficient object. All three starters receive
## the same window and levels; only their committed state, and therefore their
## own tuning, makes the resulting command traces differ. The caller may
## supply a sustained-drift speed setpoint in the plan; the comparison derives
## it from the authored drift lateral damping and the authored corner radius
## because the committed motor rotates the travel direction at the drift
## lateral damping rate once the slip exceeds the one-tick correction cap.
## Repeated runs with the same state produce the same command.
##
## The drift window opens `ENTRY_LEAD_M` before the authored corner entry and
## closes `EXIT_TRAIL_M` after the authored corner exit. After the window the
## ordinary calibration follower commands return, its steer falls below the
## unwind threshold, and the phase model records the recovery and grip-restored
## transition.

const SCHEDULE_ID := &"handling_comparison.scripted_drift"
const SCHEDULE_VERSION := "1.0.0"

## Distance before the authored corner entry where the drift window opens.
const ENTRY_LEAD_M := 5.0
## Distance after the authored corner exit where the drift window closes.
const EXIT_TRAIL_M := 10.0
## Steer magnitude held during the active drift window. Above the drift
## model's provisional unwind threshold (0.2) and large enough to satisfy its
## entry steer condition (>= 0.5).
const STEER_LEVEL := 0.6
## Bearings at or below this absolute value keep the previous steer sign.
## Larger bearings flip it. A small hysteresis avoids per-tick chatter while
## the bang-bang law tracks the authored corner.
const BEARING_HYSTERESIS_RAD := 0.01
## Distance used to estimate the authored corner's turn direction from the
## path alone. Long enough to reach past the drift window's early lead into
## the curved part of the corner.
const TURN_SIGN_SAMPLE_M := 10.0
## Speed-control gains and deadband used when the plan supplies a target
## speed. The throttle gain is deliberately high because the motor accelerates
## the nose-frame longitudinal component, so a small ground-speed error needs
## a large throttle correction.
const SPEED_THROTTLE_GAIN_PER_M_S := 2.0
const SPEED_BRAKE_GAIN_PER_M_S := 0.8
const SPEED_DEADBAND_M_S := 0.05
## Minimum commanded speed before the corner entry. The drift model requires
## forward motion above 12 m/s for entry, so the approach setpoint is floored
## here until the corner begins.
const PRE_ENTRY_SPEED_FLOOR_M_S := 13.0

const DriverScript := preload("res://src/calibration/calibration_driver.gd")
const DriverCommandScript := preload("res://src/simulation/driver_command.gd")

var _entry_station_m := 0.0
var _exit_station_m := 0.0
var _corner_entry_station_m := 0.0
var _target_speed_m_s := NAN
var _last_steer_sign := -1
var _tap_done := false


## Build the immutable window plan for one fixture path. The plan is derived
## from authored stations, never from a car's state or tuning.
static func make_plan(
	path,
	corner_entry_station_m: float,
	corner_exit_station_m: float,
	target_speed_m_s: float = NAN
) -> Dictionary:
	var entry_station := float(corner_entry_station_m) - ENTRY_LEAD_M
	var exit_station := float(corner_exit_station_m) + EXIT_TRAIL_M
	return {
		"entry_station_m": entry_station,
		"exit_station_m": exit_station,
		"corner_entry_station_m": float(corner_entry_station_m),
		"corner_exit_station_m": float(corner_exit_station_m),
		"initial_steer_sign": _path_turn_sign(path, entry_station),
		"target_speed_m_s": target_speed_m_s,
	}


func _init(plan: Dictionary) -> void:
	_entry_station_m = float(plan.get("entry_station_m", 0.0))
	_exit_station_m = float(plan.get("exit_station_m", 0.0))
	_corner_entry_station_m = float(plan.get("corner_entry_station_m", 0.0))
	_target_speed_m_s = float(plan.get("target_speed_m_s", NAN))
	_last_steer_sign = int(plan.get("initial_steer_sign", -1))


## One schedule decision for a committed car state and follower decision at
## `station_m`. Outside the drift window the steer follows the follower and
## only the speed setpoint overrides throttle/brake. On the first tick inside
## the window it raises the handbrake for exactly one tick; the rising edge is
## what arms the drift phase model.
func command_from_state(state, decision, station_m: float):
	if decision == null or not decision.accepted or decision.command == null:
		return null
	var base = decision.command
	var throttle := float(base.throttle)
	var brake := float(base.brake)
	if state != null and is_finite(_target_speed_m_s):
		var speed_target := float(_target_speed_m_s)
		if station_m < _corner_entry_station_m and speed_target < PRE_ENTRY_SPEED_FLOOR_M_S:
			speed_target = PRE_ENTRY_SPEED_FLOOR_M_S
		var speed_error := speed_target - float(state.speed_m_s())
		if speed_error > SPEED_DEADBAND_M_S:
			throttle = clampf(SPEED_THROTTLE_GAIN_PER_M_S * speed_error, 0.0, 1.0)
			brake = 0.0
		elif speed_error < -SPEED_DEADBAND_M_S:
			brake = clampf(SPEED_BRAKE_GAIN_PER_M_S * (-speed_error), 0.0, 1.0)
			throttle = 0.0
		else:
			throttle = 0.0
			brake = 0.0
	if station_m < _entry_station_m or station_m >= _exit_station_m:
		return DriverCommandScript.create(
			float(base.steer), throttle, brake, 0.0, false, false
		)
	var bearing := float(decision.telemetry.bearing_rad)
	if absf(bearing) > BEARING_HYSTERESIS_RAD:
		_last_steer_sign = 1 if bearing > 0.0 else -1
	var steer := float(_last_steer_sign) * STEER_LEVEL
	var handbrake := 0.0
	if not _tap_done:
		handbrake = 1.0
		_tap_done = true
	return DriverCommandScript.create(
		steer, throttle, brake, handbrake, false, false
	)


### Helpers ---------------------------------------------------------------


## Signed turn direction of the authored path at `station_m`: +1 when the
## tangent heading increases (right), -1 when it decreases (left) or when the
## sampled tangent does not turn.
static func _path_turn_sign(path, station_m: float) -> int:
	var angle_before := _tangent_heading_rad(path, station_m)
	var angle_after := _tangent_heading_rad(
		path, station_m + TURN_SIGN_SAMPLE_M
	)
	var delta := _wrap_rad(angle_after - angle_before)
	return -1 if delta < 0.0 else 1


static func _tangent_heading_rad(path, station_m: float) -> float:
	var low: Vector2 = path.interpolate_at(station_m).position_m
	var high: Vector2 = path.interpolate_at(
		station_m + TURN_SIGN_SAMPLE_M
	).position_m
	var delta := high - low
	if delta.length_squared() <= 1e-12:
		return 0.0
	return atan2(delta.x, delta.y)


static func _wrap_rad(angle: float) -> float:
	return fposmod(angle + PI, TAU) - PI
