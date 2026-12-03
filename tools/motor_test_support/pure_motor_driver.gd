class_name PureMotorDriver
extends RefCounted
## Black-box helpers shared by the M1.1 pure-motor checks.
##
## This driver never re-implements motor math: it constructs explicit tuning
## values and commands, calls the real `ArcadeMotor.propose()`, and compares
## measured invariants, paired runs and replays. Failures are collected rather
## than asserted through the engine's push_error path so the runner can emit
## machine-readable results and control its exit code.

const ArcadeMotorScript = preload("res://src/simulation/arcade_motor.gd")
const CarStateScript = preload("res://src/simulation/car_state.gd")
## Frozen 3e3061f motor, used only as the zero-steer bit-identity oracle.
const LegacyMotorScript = preload("res://tools/motor_test_support/legacy_arcade_motor_3e3061f.gd")

## J07 provisional handling-model values
## (docs/evidence/m1-handling-model-decision-20261203.md, section 1.2). Test
## inputs for the J15 cases, not frozen product coefficients.
const J07_FIELDS := {
	"lateral_accel_grip_m_s2": 14.0,
	"lateral_accel_drift_m_s2": 12.0,
	"understeer_scrub_m_s2": 4.0,
	"drift_rotation_base": 0.55,
	"drift_rotation_steer_gain": 0.35,
	"drift_rotation_throttle_gain": 0.10,
	"drift_rotation_min": 0.15,
	"stability_slip_ceiling_deg": 65.0,
}

var checks := 0
var failures: Array[String] = []


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func check_close(actual: float, expected: float, tolerance: float, message: String) -> void:
	checks += 1
	if is_nan(actual) or is_inf(actual) or absf(actual - expected) > tolerance:
		failures.append(
			"%s (actual=%s expected=%s tol=%s)" % [message, actual, expected, tolerance]
		)


func check_finite(value: float, message: String) -> void:
	checks += 1
	if is_nan(value) or is_inf(value):
		failures.append("%s (value=%s)" % [message, value])


func check_state_finite(state, message: String) -> void:
	checks += 1
	if state == null or not state.is_finite():
		failures.append(message)


func make_curve(pairs: Array) -> Array:
	var curve := []
	for pair in pairs:
		curve.append(ArcadeMotorScript.SpeedAccelerationPoint.make(pair[0], pair[1]))
	return curve


## Copy of the shared test tuning with explicit reverse trigger and hold
## values, for boundary checks. Returns a fresh tuning each call.
func reverse_tuning(trigger_speed_m_s: float, hold_time_s: float):
	var tuning = handling_tuning()
	tuning.reverse_trigger_speed_m_s = trigger_speed_m_s
	tuning.reverse_hold_time_s = hold_time_s
	return tuning


## Explicit tuning values used by the acceleration/coast/brake/steering cases.
## These are test inputs, not frozen project coefficients.
func handling_tuning():
	return make_tuning(
		[[0.0, 9.0], [20.0, 6.0], [45.0, 3.0], [60.0, 0.0]],
		12.0,
		0.0009,
		0.25,
		0.12,
		1.6,
		4.0,
		1.0,
		0.3,
		4.0,
		8.0
	)


func make_tuning(
	curve_pairs: Array,
	braking_acceleration_m_s2: float,
	drag_aerodynamic: float,
	drag_rolling: float,
	yaw_gain_grip: float,
	max_yaw_rate_rad_s: float,
	lateral_damping_grip_per_s: float,
	reverse_trigger_speed_m_s: float,
	reverse_hold_time_s: float,
	reverse_acceleration_m_s2: float,
	reverse_top_speed_m_s: float,
	# Omitted (NaN) drift values copy the grip values, matching MotorTuning.make.
	yaw_gain_drift := NAN,
	lateral_damping_drift_per_s := NAN,
	# Provisional surge curve parameters; zero keeps tuning inert.
	surge_delta_m_s := 0.0,
	surge_duration_s := 0.0,
	surge_cooldown_s := 0.0
):
	return ArcadeMotorScript.MotorTuning.make(
		make_curve(curve_pairs),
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
		surge_delta_m_s,
		surge_duration_s,
		surge_cooldown_s
	)


## Assign named tuning properties, recording a failed check for any property
## the tuning does not declare. Missing J07 fields therefore show up as
## explicit check failures (for example against the 3e3061f motor) instead of
## a script error that would hide the behavioral predicates.
func with_fields(tuning, fields: Dictionary):
	for field_name in fields:
		var declared: bool = field_name in tuning
		check(declared, "tuning declares J07 field '%s'" % field_name)
		if declared:
			tuning.set(field_name, fields[field_name])
	return tuning


## The shared handling tuning with the J07 provisional friction, drift and
## stability values applied. Returns a fresh tuning each call.
func j07_tuning():
	return with_fields(handling_tuning(), J07_FIELDS)


## A J07 tuning with no longitudinal force and no drag, so speed is conserved
## and every velocity rotation is the tires'. The grip alignment rate is
## 6 rad/s and the drift alignment rate 3 rad/s (J07 reference values), so the
## friction limits govern above 2.3 m/s in grip and 4 m/s in drift.
## `yaw_gain` applies to both grip and drift.
func j07_force_free_tuning(yaw_gain: float = 0.12, max_yaw_rate: float = 2.8):
	var tuning = make_tuning(
		[[0.0, 0.0], [60.0, 0.0]],
		0.0, 0.0, 0.0,
		yaw_gain, max_yaw_rate, 6.0,
		1.0, 0.3, 0.0, 0.0,
		yaw_gain, 3.0
	)
	return with_fields(tuning, J07_FIELDS)


## Legacy (3e3061f) tuning built from the same positional values as
## `make_tuning`, for the oracle motor.
func make_legacy_tuning(
	curve_pairs: Array,
	braking_acceleration_m_s2: float,
	drag_aerodynamic: float,
	drag_rolling: float,
	yaw_gain_grip: float,
	max_yaw_rate_rad_s: float,
	lateral_damping_grip_per_s: float,
	reverse_trigger_speed_m_s: float,
	reverse_hold_time_s: float,
	reverse_acceleration_m_s2: float,
	reverse_top_speed_m_s: float,
	yaw_gain_drift := NAN,
	lateral_damping_drift_per_s := NAN
):
	var curve := []
	for pair in curve_pairs:
		curve.append(LegacyMotorScript.SpeedAccelerationPoint.make(pair[0], pair[1]))
	return LegacyMotorScript.MotorTuning.make(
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
		lateral_damping_drift_per_s
	)


## Advance with every optional seam explicit.
func advance_full(
	state, command, tuning, drift_blend: float, stability_factor: float, surge_grant_m_s: float
):
	return ArcadeMotorScript.propose(
		state, command, tuning, ArcadeMotorScript.DT,
		drift_blend, stability_factor, surge_grant_m_s
	)


## The same step on the frozen 3e3061f oracle motor.
func legacy_advance_full(
	state, command, legacy_tuning, drift_blend: float, stability_factor: float, surge_grant_m_s: float
):
	return LegacyMotorScript.propose(
		state, command, legacy_tuning, LegacyMotorScript.DT,
		drift_blend, stability_factor, surge_grant_m_s
	)


## World travel-direction angle of a state's velocity in the heading
## convention (`atan2(x, y)`, increasing to the right).
func travel_angle(state) -> float:
	return atan2(state.velocity_m_s.x, state.velocity_m_s.y)


## Signed angle `to - from` wrapped to [-PI, PI).
func wrapped_delta(from_angle: float, to_angle: float) -> float:
	return wrapf(to_angle - from_angle, -PI, PI)


func make_state(
	position := Vector2(0.0, 0.0),
	velocity := Vector2(0.0, 0.0),
	heading := 0.0,
	grounded := true
):
	var state := CarStateScript.new()
	state.position_m = position
	state.velocity_m_s = velocity
	state.heading_rad = heading
	state.grounded = grounded
	return state


func advance(state, command, tuning):
	return ArcadeMotorScript.propose(state, command, tuning, ArcadeMotorScript.DT)


## Advance with the optional drift influence seam.
func advance_drift(state, command, tuning, drift_blend: float, stability_factor: float = 1.0):
	return ArcadeMotorScript.propose(
		state,
		command,
		tuning,
		ArcadeMotorScript.DT,
		drift_blend,
		stability_factor
	)


## Advance with the optional provisional surge grant (m/s of forward speed).
func advance_surge(state, command, tuning, surge_grant_m_s: float):
	return ArcadeMotorScript.propose(
		state,
		command,
		tuning,
		ArcadeMotorScript.DT,
		0.0,
		1.0,
		surge_grant_m_s
	)


## Apply one command for `ticks` steps, returning every proposed state.
func trace_states(state, command, tuning, ticks: int) -> Array:
	var states := []
	var current = state
	for _index in ticks:
		var proposal = advance(current, command, tuning)
		if proposal == null:
			return states
		states.append(proposal.state)
		current = proposal.state
	return states


## Apply one command for `ticks` steps at a fixed drift influence, returning
## every proposed state.
func trace_states_drift(state, command, tuning, ticks: int, drift_blend: float) -> Array:
	var states := []
	var current = state
	for _index in ticks:
		var proposal = advance_drift(current, command, tuning, drift_blend)
		if proposal == null:
			return states
		states.append(proposal.state)
		current = proposal.state
	return states


## Apply a repeating command schedule, holding each command for `ticks_each`.
func trace_schedule(initial_state, schedule: Array, tuning, ticks_each: int) -> Array:
	var states := []
	var current = initial_state
	for command in schedule:
		for _tick in ticks_each:
			var proposal = advance(current, command, tuning)
			if proposal == null:
				return states
			states.append(proposal.state)
			current = proposal.state
	return states


## Same schedule as `trace_schedule`, retaining every proposal (state,
## displacement and yaw delta) for exact replay comparison. The optional drift
## influence is held constant across the schedule.
func trace_schedule_proposals(
	initial_state,
	schedule: Array,
	tuning,
	ticks_each: int,
	drift_blend: float = 0.0,
	stability_factor: float = 1.0
) -> Array:
	var proposals := []
	var current = initial_state
	for command in schedule:
		for _tick in ticks_each:
			var proposal = advance_drift(
				current, command, tuning, drift_blend, stability_factor
			)
			if proposal == null:
				return proposals
			proposals.append(proposal)
			current = proposal.state
	return proposals


func forward_speeds(states: Array) -> Array:
	var speeds := []
	for state in states:
		speeds.append(state.forward_speed_m_s())
	return speeds
