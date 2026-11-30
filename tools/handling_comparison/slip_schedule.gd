class_name HandlingSlipSchedule
extends RefCounted
## Deterministic slip-holding drift schedule for the M1.3 handling comparison.
##
## The schedule owns one drift episode per run. It raises the handbrake one
## entry-blend time before the authored corner entry, alternates a bounded
## steering lock through the drift model's ENTRY blend so the velocity stays
## with the nose on the straight approach, then holds a signed slip target
## inside the authored corner with a hysteresis (bang-bang) countersteer
## controller, and finally returns the ordinary follower command so the phase
## model recovers and restores grip.
##
## Physical basis. In the committed motor the momentum velocity is rotated
## toward the nose by at most `grip_rate * dt` per tick, so once the slip is
## outside the one-tick correction cap the travel direction turns at exactly
## `grip_rate` rad/s, independent of yaw. A sustained drift around a corner of
## radius R at speed v therefore requires the drift lateral damping to equal
## `v / R`; the nose yaw only sets the slip angle. The schedule's target speed
## setpoint is supplied by the caller as a plan member (the comparison derives
## it from the authored drift damping and the authored corner radius), and the
## slip hysteresis controller PWM-drives the saturated yaw to hold the target.
##
## The schedule reads no car coefficient object. Every car receives the same
## window, target and gains; only the caller-supplied speed setpoint differs.
## Repeated runs with the same committed state produce the same command.

const SCHEDULE_ID := &"handling_comparison.slip_hold"
const SCHEDULE_VERSION := "2.0.0"

## Target absolute slip angle inside the authored 12-40 degree useful band
## (docs/GAME_DESIGN.md:24, docs/BENCHMARKS.md drifting).
const TARGET_SLIP_DEG := 20.0
## Steer magnitude held while the drift window is active. Above the drift
## model's provisional unwind threshold (0.2) and large enough to satisfy its
## entry steer condition (>= 0.5).
const STEER_LEVEL := 0.6
## Slip hysteresis half-band, degrees. The bang-bang controller flips the
## steer sign when the signed slip leaves this band around the target.
const SLIP_HYSTERESIS_DEG := 0.5
## Distance after the authored corner exit where the drift window closes.
const EXIT_TRAIL_M := 10.0
## Slip holding stops this far before the authored corner exit so the phase
## recovery and grip restoration begin inside the corner and the post-exit
## straight is reached with the velocity already realigned.
const HOLD_EXIT_LEAD_M := 8.0
## Minimum commanded speed before the corner entry. The drift model requires
## forward motion above 12 m/s for entry, so the approach speed setpoint is
## floored here until the corner begins.
const PRE_ENTRY_SPEED_FLOOR_M_S := 13.0
## Drift model ENTRY blend time, seconds. The handbrake tap is placed this
## long before the corner so promotion to SUSTAINED lands at corner entry.
const ENTRY_BLEND_TIME_S := 0.2
## Extra distance added to the tap lead so the tap cannot land late when the
## car accelerates between ticks.
const TAP_DISTANCE_MARGIN_M := 0.5
## Speed-control gains and deadband. The throttle gain is deliberately high
## because the motor accelerates the nose-frame longitudinal component, so a
## small ground-speed error needs a large throttle correction.
const SPEED_THROTTLE_GAIN_PER_M_S := 2.0
const SPEED_BRAKE_GAIN_PER_M_S := 0.8
const SPEED_DEADBAND_M_S := 0.05

const DriverCommandScript := preload("res://src/simulation/driver_command.gd")

var _corner_entry_station_m := 0.0
var _corner_exit_station_m := 0.0
var _hold_exit_station_m := 0.0
var _target_slip_deg := 0.0
var _target_speed_m_s := NAN
var _turn_sign := -1
var _last_steer_sign := 0
var _tap_done := false
var _entry_ticks := 0


## Build the immutable window plan for one fixture path. The plan is derived
## from authored stations and the path tangent, never from a car's state or
## tuning. `target_speed_m_s` is an optional caller-supplied sustained-drift
## speed setpoint; NAN leaves the ordinary follower throttle/brake in force.
static func make_plan(
	path,
	corner_entry_station_m: float,
	corner_exit_station_m: float,
	target_speed_m_s: float = NAN
) -> Dictionary:
	var turn_sign := _path_turn_sign(path, float(corner_entry_station_m))
	return {
		"entry_station_m": float(corner_entry_station_m),
		"exit_station_m": float(corner_exit_station_m) + EXIT_TRAIL_M,
		"corner_entry_station_m": float(corner_entry_station_m),
		"corner_exit_station_m": float(corner_exit_station_m),
		"initial_steer_sign": turn_sign,
		"schedule_id": SCHEDULE_ID,
		"schedule_version": SCHEDULE_VERSION,
		"target_slip_deg": -float(turn_sign) * TARGET_SLIP_DEG,
		"target_speed_m_s": target_speed_m_s,
	}


func _init(plan: Dictionary) -> void:
	_corner_entry_station_m = float(plan.get("corner_entry_station_m", 0.0))
	_corner_exit_station_m = float(plan.get("corner_exit_station_m", 0.0))
	_hold_exit_station_m = _corner_exit_station_m - HOLD_EXIT_LEAD_M
	_target_slip_deg = float(plan.get("target_slip_deg", -TARGET_SLIP_DEG))
	_target_speed_m_s = float(plan.get("target_speed_m_s", NAN))
	_turn_sign = int(plan.get("initial_steer_sign", -1))
	_last_steer_sign = 0
	_tap_done = false
	_entry_ticks = 0


## One schedule decision for a committed follower decision at `station_m`.
## Outside the drift window the steer is zero (the approach straights are
## authored straight) and only the speed setpoint overrides the follower's
## throttle/brake. After the handbrake tap the ENTRY phase alternates a bounded
## lock so the high-grip blend keeps the velocity with the nose. Inside the
## corner the hysteresis controller holds the signed slip target. After the
## hold window the ordinary follower command returns, its steer falls below
## the unwind threshold, and the phase model recovers and restores grip.
func command_from_state(state, decision, station_m: float):
	if decision == null or not decision.accepted or decision.command == null:
		return null
	var base = decision.command
	var steer := 0.0
	var throttle := float(base.throttle)
	var brake := float(base.brake)
	var handbrake := 0.0
	if is_finite(_target_speed_m_s):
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
	var in_hold := (
		station_m >= _corner_entry_station_m and station_m < _hold_exit_station_m
	)
	if not _tap_done and station_m < _corner_entry_station_m:
		var distance_to_corner := _corner_entry_station_m - station_m
		var tap_distance := (
			float(state.speed_m_s()) * ENTRY_BLEND_TIME_S + TAP_DISTANCE_MARGIN_M
		)
		if distance_to_corner <= tap_distance:
			handbrake = 1.0
			_tap_done = true
			_entry_ticks = 0
	if _tap_done:
		_entry_ticks += 1
		if in_hold:
			var slip := float(state.slip_deg())
			var error := slip - _target_slip_deg
			if error < -SLIP_HYSTERESIS_DEG:
				_last_steer_sign = _turn_sign
			elif error > SLIP_HYSTERESIS_DEG:
				_last_steer_sign = -_turn_sign
			steer = float(_last_steer_sign) * STEER_LEVEL
		elif station_m < _corner_entry_station_m:
			steer = STEER_LEVEL if _entry_ticks % 2 == 0 else -STEER_LEVEL
		else:
			steer = float(base.steer)
	return DriverCommandScript.create(steer, throttle, brake, handbrake, false, false)


## Signed turn direction of the authored path at `station_m`: +1 when the
## tangent heading increases (right), -1 when it decreases (left) or when the
## sampled tangents do not turn.
static func _path_turn_sign(path, station_m: float) -> int:
	if path == null or path.samples.size() < 2:
		return -1
	var first: Vector2 = path.interpolate_at(station_m).position_m
	var second: Vector2 = path.interpolate_at(station_m + 10.0).position_m
	var third: Vector2 = path.interpolate_at(station_m + 20.0).position_m
	var before := second - first
	var after := third - second
	if before.length_squared() <= 1e-12 or after.length_squared() <= 1e-12:
		return -1
	var heading_before := atan2(before.x, before.y)
	var heading_after := atan2(after.x, after.y)
	var wrapped := fposmod(heading_after - heading_before + PI, TAU) - PI
	return -1 if wrapped < 0.0 else 1
