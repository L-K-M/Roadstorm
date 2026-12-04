class_name ArcadeMotor
extends RefCounted
## Pure, stateless 60 Hz arcade motor kernel (M1.1 first slice).
##
## `propose(state, command, tuning, dt)` consumes a validated
## `DriverCommand`, a committed `CarState` and explicit `MotorTuning`, and
## returns a proposed new `CarState`, road-plane displacement and yaw delta.
## It never mutates its inputs, never touches a Godot body, scene tree,
## physics server or RNG, and produces no side effects. Calling it repeatedly
## is not evidence of world steps; the simulation coordinator owns commits,
## clocks, contacts and events (docs/TECHNICAL_DESIGN.md:63-67).
##
## Covered in this slice:
##   * forward acceleration from one explicitly supplied speed/acceleration
##     curve (the schema's duplicate `engine`/`handling` curve question is
##     deferred: the kernel accepts exactly one curve and does not read the
##     handling resource);
##   * braking, aerodynamic/rolling drag and coasting;
##   * the design's reverse transition (road-plane speed magnitude strictly
##     below 1 m/s after a 0.3 s brake hold, docs/GAME_DESIGN.md:11) using explicit
##     tuning values, with throttle taking deterministic priority over brake;
##   * grip yaw proportional to post-force signed longitudinal speed (forward
##     travel steers normally, reverse inverts the yaw, zero longitudinal
##     projection gives no yaw);
##   * a tire-grip lateral model: the heading rotates independently of the
##     momentum velocity, and the tires rotate the velocity toward the new
##     nose by at most `grip_rate_rad_s * dt` per tick. `grip_rate_rad_s` is
##     the drift-blended lateral damping coefficient in rad/s, so a steer
##     input can create and sustain a slip angle instead of the velocity being
##     rigidly rebuilt in the post-yaw nose frame;
##   * an optional drift influence seam: `drift_blend` in [0, 1] interpolates
##     yaw gain and the grip rate between the grip and drift tuning values;
##   * a provisional surge seam: `surge_grant_m_s` adds a finite non-negative
##     forward-speed grant before yaw, grip and drag, and the pure
##     `surge_grant_m_s(delta, duration, cooldown, since_trigger)` helper
##     documents the smooth grant curve;
##   * the J07 handling model (docs/evidence/m1-handling-model-decision-20261203.md):
##     friction-limited grip with understeer and scrub, a drift
##     travel-rotation rate modulated by steering and throttle within a drift
##     lateral limit, the applied stability assist, the surge top-speed cap and
##     the per-tick surface tuning transform. Every J07 field defaults to an
##     inert value, so tuning that omits them keeps the earlier behavior.
##
## The drift seam is a pure input mapping. Blend 0 uses the grip coefficients
## exactly, blend 1 uses `yaw_gain_drift`/`lateral_damping_drift_per_s`, and
## intermediate blends interpolate linearly under the same
## `max_yaw_rate_rad_s` clamp. Nonfinite or out-of-range blend/stability values
## are refused, never clamped. `stability_factor` (from `DriftPhaseModel`) is
## applied only when it is below 1: it scales the yaw that grows the slip
## angle and engages the tuning's slip ceiling (J07 section 4). A factor of 1,
## the default, changes nothing.
##
## The surge helper is a pure curve, not a trigger policy. It returns the
## cumulative forward-speed grant at `since_trigger` seconds after a trigger:
## zero while the cooldown has not elapsed, then a C1 smoothstep ramp from zero
## to `surge_delta_m_s` over `surge_duration_s`, holding the delta afterwards.
## `propose` consumes one per-tick grant and never reads the tuning's surge
## fields; counting the cooldown down, re-arming and differencing the curve
## into per-tick grants belong to the later trigger/DriveLab wiring.
##
## Deferred seams are documented on `CarState`: drift, surface modifiers,
## transmission/gear selection, surge trigger/cooldown state, drafting,
## contact immunity and route progress are carried but not interpreted.
## `CarState.surface_id` in particular is not read: the coordinator applies a
## surface by passing `MotorTuning.for_surface(...)` for that tick.
## Airborne integration is also out
## of scope: an ungrounded car keeps its momentum and receives no yaw in this
## slice. No handling coefficient is frozen here; every physical number is a
## field on `MotorTuning` supplied by the caller.
##
## Fixed-step contract: callers pass `ArcadeMotor.DT` (1/60 s). Other positive
## step sizes are refused rather than silently integrated.

const DT := 1.0 / 60.0
## Absolute tolerance for accepting a caller-supplied step size as 60 Hz.
const DT_TOLERANCE_S := 1e-6

## Design bounds from docs/GAME_DESIGN.md:11: braking becomes reverse only
## strictly below 1 m/s and only after at least a 0.3 s brake hold. Tuning may
## narrow these bounds but never widen them.
const REVERSE_TRIGGER_SPEED_MAX_M_S := 1.0
const REVERSE_HOLD_TIME_MIN_S := 0.3
## Tolerance used when comparing tunable values with the design bounds.
const DESIGN_BOUND_TOLERANCE := 1e-9
## Largest accepted surface lateral grip multiplier (J07 section 6).
const SURFACE_GRIP_MULTIPLIER_MAX := 2.0
## Largest meaningful slip ceiling. No slip angle exceeds 180 degrees, so it is
## also the inert default.
const SLIP_CEILING_MAX_DEG := 180.0


## One point of a piecewise-linear speed/acceleration curve.
class SpeedAccelerationPoint extends RefCounted:
	var speed_m_s := 0.0
	var acceleration_m_s2 := 0.0

	static func make(p_speed_m_s: float, p_acceleration_m_s2: float) -> SpeedAccelerationPoint:
		var point := SpeedAccelerationPoint.new()
		point.speed_m_s = p_speed_m_s
		point.acceleration_m_s2 = p_acceleration_m_s2
		return point


## Explicit tuning values for one evaluation. Every physical coefficient is
## supplied by the caller; the defaults are deliberately inert zeros (plus the
## two control-semantic constants from docs/GAME_DESIGN.md:11) and are not a
## frozen handling specification.
##
##   * `acceleration_curve`: piecewise-linear forward acceleration (m/s^2) versus
##     ground-speed magnitude (m/s); strictly increasing speeds;
##   * `braking_acceleration_m_s2`: maximum brake deceleration;
##   * `drag_aerodynamic`: deceleration contribution `k * |v|^2`;
##   * `drag_rolling`: constant deceleration contribution;
##   * `yaw_gain_grip`: yaw rate per unit steer per m/s of signed forward speed,
##     that is path curvature per unit steer in rad/m (full-lock sub-limit
##     radius `1 / yaw_gain`, J07 section 1);
##   * `yaw_gain_drift`: yaw gain at full drift influence; `make()` copies
##     `yaw_gain_grip` when the drift value is omitted, so grip-only tuning is
##     unchanged;
##   * `max_yaw_rate_rad_s`: absolute yaw-rate cap (`INF` disables the cap);
##   * `lateral_damping_grip_per_s`: tire grip rate at grip influence, rad/s;
##     the tires rotate the momentum velocity toward the nose by at most this
##     angle rate per second (a rate, not a velocity decay);
##   * `lateral_damping_drift_per_s`: grip rate at full drift influence, rad/s;
##     `make()` copies `lateral_damping_grip_per_s` when omitted.
##   * `reverse_trigger_speed_m_s`: brake becomes reverse strictly below this
##     speed; bounded to [0, 1] by docs/GAME_DESIGN.md:11;
##   * `reverse_hold_time_s`: required brake hold below the trigger speed;
##     must be at least 0.3 s by docs/GAME_DESIGN.md:11;
##   * `reverse_acceleration_m_s2` and `reverse_top_speed_m_s`: explicit reverse
##     drive parameters (the game design does not fix a reverse top speed);
##   * `surge_delta_m_s`, `surge_duration_s` and `surge_cooldown_s`: provisional
##     surge curve parameters (docs/GAME_DESIGN.md:31). They default to zero, so
##     existing tuning stays inert; `propose` receives the per-tick grant
##     explicitly and does not read them.
##
## J07 handling-model fields (docs/evidence/m1-handling-model-decision-20261203.md).
## They are plain properties, not `make()` parameters, and every default is
## inert, so a tuning that never assigns them behaves exactly as before:
##
##   * `lateral_accel_grip_m_s2`: grip lateral acceleration limit `A_grip`.
##     The grip yaw is capped at `A_grip / v` (understeer) and the tires turn
##     the velocity no faster than the blended friction limit allows. `INF`
##     (default) disables the friction model;
##   * `lateral_accel_drift_m_s2`: drift lateral limit `A_drift`, scaled by the
##     drift rotation modulation. Both limits are `INF` or both finite;
##   * `understeer_scrub_m_s2`: deceleration at a steer demand of twice the
##     grip limit, scaled by the excess fraction and by `1 - drift_blend`;
##   * `drift_rotation_base`, `drift_rotation_steer_gain`,
##     `drift_rotation_throttle_gain`, `drift_rotation_min`: the drift
##     modulation `m = clamp(base + steer_gain * steer_into_turn +
##     throttle_gain * throttle, min, 1)`. Defaults give `m = 1`;
##   * `stability_slip_ceiling_deg`: slip ceiling while the stability factor is
##     below 1. The default 180 degrees never binds;
##   * `surge_speed_cap_m_s`: the surge grant never lifts forward speed above
##     this value (the car's ordinary upgraded top speed). `INF` by default.
class MotorTuning extends RefCounted:
	var acceleration_curve: Array[SpeedAccelerationPoint] = []
	var braking_acceleration_m_s2 := 0.0
	var drag_aerodynamic := 0.0
	var drag_rolling := 0.0
	var yaw_gain_grip := 0.0
	var yaw_gain_drift := 0.0
	var max_yaw_rate_rad_s := INF
	var lateral_damping_grip_per_s := 0.0
	var lateral_damping_drift_per_s := 0.0
	## Grip-restoration time used by the drift-phase coordinator. The stock
	## value matches DriftPhaseModel's provisional design reference.
	var drift_exit_blend_time_s := 0.35
	var reverse_trigger_speed_m_s := 1.0
	var reverse_hold_time_s := 0.3
	var reverse_acceleration_m_s2 := 0.0
	var reverse_top_speed_m_s := 0.0
	var surge_delta_m_s := 0.0
	var surge_duration_s := 0.0
	var surge_cooldown_s := 0.0
	var lateral_accel_grip_m_s2 := INF
	var lateral_accel_drift_m_s2 := INF
	var understeer_scrub_m_s2 := 0.0
	var drift_rotation_base := 1.0
	var drift_rotation_steer_gain := 0.0
	var drift_rotation_throttle_gain := 0.0
	var drift_rotation_min := 1.0
	var stability_slip_ceiling_deg := SLIP_CEILING_MAX_DEG
	## Limits newly applied ordinary drive, not committed momentum. INF keeps
	## the original stock trajectory exactly; an upgraded finite cap also
	## limits the surge grant and never pulls a faster car down.
	var ordinary_speed_cap_m_s := INF
	var surge_speed_cap_m_s := INF


	static func make(
		p_curve: Array = [],
		p_braking_acceleration_m_s2 := 0.0,
		p_drag_aerodynamic := 0.0,
		p_drag_rolling := 0.0,
		p_yaw_gain_grip := 0.0,
		p_max_yaw_rate_rad_s := INF,
		p_lateral_damping_grip_per_s := 0.0,
		p_reverse_trigger_speed_m_s := 1.0,
		p_reverse_hold_time_s := 0.3,
		p_reverse_acceleration_m_s2 := 0.0,
		p_reverse_top_speed_m_s := 0.0,
		p_yaw_gain_drift := NAN,
		p_lateral_damping_drift_per_s := NAN,
		p_surge_delta_m_s := 0.0,
		p_surge_duration_s := 0.0,
		p_surge_cooldown_s := 0.0
	) -> MotorTuning:
		var tuning := MotorTuning.new()
		var typed_curve: Array[SpeedAccelerationPoint] = []
		for point in p_curve:
			# Refuse a mistyped curve here instead of letting a typed-array
			# append emit an engine error before is_valid() can report it.
			if not point is SpeedAccelerationPoint:
				tuning.acceleration_curve = []
				return tuning
			typed_curve.append(point)
		tuning.acceleration_curve = typed_curve
		tuning.braking_acceleration_m_s2 = p_braking_acceleration_m_s2
		tuning.drag_aerodynamic = p_drag_aerodynamic
		tuning.drag_rolling = p_drag_rolling
		tuning.yaw_gain_grip = p_yaw_gain_grip
		tuning.yaw_gain_drift = (
			p_yaw_gain_grip if is_nan(p_yaw_gain_drift) else p_yaw_gain_drift
		)
		tuning.max_yaw_rate_rad_s = p_max_yaw_rate_rad_s
		tuning.lateral_damping_grip_per_s = p_lateral_damping_grip_per_s
		tuning.lateral_damping_drift_per_s = (
			p_lateral_damping_grip_per_s
			if is_nan(p_lateral_damping_drift_per_s)
			else p_lateral_damping_drift_per_s
		)
		tuning.reverse_trigger_speed_m_s = p_reverse_trigger_speed_m_s
		tuning.reverse_hold_time_s = p_reverse_hold_time_s
		tuning.reverse_acceleration_m_s2 = p_reverse_acceleration_m_s2
		tuning.reverse_top_speed_m_s = p_reverse_top_speed_m_s
		tuning.surge_delta_m_s = p_surge_delta_m_s
		tuning.surge_duration_s = p_surge_duration_s
		tuning.surge_cooldown_s = p_surge_cooldown_s
		return tuning


	func is_valid() -> bool:
		if acceleration_curve.is_empty():
			return false
		var previous_speed := -1.0
		for point in acceleration_curve:
			if point == null or not point is SpeedAccelerationPoint:
				return false
			if not _finite(point.speed_m_s) or not _finite(point.acceleration_m_s2):
				return false
			if point.speed_m_s < 0.0 or point.acceleration_m_s2 < 0.0:
				return false
			if point.speed_m_s <= previous_speed:
				return false
			previous_speed = point.speed_m_s
		if not _non_negative_finite(braking_acceleration_m_s2):
			return false
		if not _non_negative_finite(drag_aerodynamic):
			return false
		if not _non_negative_finite(drag_rolling):
			return false
		if not _finite(drift_exit_blend_time_s) or drift_exit_blend_time_s <= 0.0:
			return false
		if not _non_negative_finite(yaw_gain_grip):
			return false
		if not _non_negative_finite(yaw_gain_drift):
			return false
		if not _positive_finite_or_inf(max_yaw_rate_rad_s):
			return false
		if not _non_negative_finite(lateral_damping_grip_per_s):
			return false
		if not _non_negative_finite(lateral_damping_drift_per_s):
			return false
		if not _finite(reverse_trigger_speed_m_s):
			return false
		if (
			reverse_trigger_speed_m_s < 0.0
			or reverse_trigger_speed_m_s > REVERSE_TRIGGER_SPEED_MAX_M_S + DESIGN_BOUND_TOLERANCE
		):
			return false
		if not _finite(reverse_hold_time_s):
			return false
		if reverse_hold_time_s < REVERSE_HOLD_TIME_MIN_S - DESIGN_BOUND_TOLERANCE:
			return false
		if not _non_negative_finite(reverse_acceleration_m_s2):
			return false
		if not _non_negative_finite(reverse_top_speed_m_s):
			return false
		if reverse_acceleration_m_s2 > 0.0 and reverse_top_speed_m_s <= 0.0:
			return false
		if not _non_negative_finite(surge_delta_m_s):
			return false
		if not _non_negative_finite(surge_duration_s):
			return false
		if not _non_negative_finite(surge_cooldown_s):
			return false
		if not _positive_finite_or_inf(lateral_accel_grip_m_s2):
			return false
		if not _positive_finite_or_inf(lateral_accel_drift_m_s2):
			return false
		# The friction model is one model: a finite grip limit with an
		# unlimited drift limit (or the reverse) has no defined blend.
		if is_inf(lateral_accel_grip_m_s2) != is_inf(lateral_accel_drift_m_s2):
			return false
		if not _non_negative_finite(understeer_scrub_m_s2):
			return false
		if not _finite(drift_rotation_base):
			return false
		if drift_rotation_base < 0.0 or drift_rotation_base > 1.0:
			return false
		if not _non_negative_finite(drift_rotation_steer_gain):
			return false
		if not _non_negative_finite(drift_rotation_throttle_gain):
			return false
		if not _finite(drift_rotation_min):
			return false
		if drift_rotation_min <= 0.0 or drift_rotation_min > 1.0:
			return false
		if not _finite(stability_slip_ceiling_deg):
			return false
		if stability_slip_ceiling_deg <= 0.0 or stability_slip_ceiling_deg > SLIP_CEILING_MAX_DEG:
			return false
		if is_inf(ordinary_speed_cap_m_s):
			if ordinary_speed_cap_m_s < 0.0:
				return false
		elif not _non_negative_finite(ordinary_speed_cap_m_s):
			return false
		if is_inf(surge_speed_cap_m_s):
			if surge_speed_cap_m_s < 0.0:
				return false
		elif not _non_negative_finite(surge_speed_cap_m_s):
			return false
		return true


	## True when the J07 friction model is active (both lateral limits finite).
	func has_lateral_limits() -> bool:
		return not is_inf(lateral_accel_grip_m_s2)


	## Independent copy. Curve points are copied too, so mutating the copy can
	## never alter this tuning. A null curve point is carried as null so the
	## copy fails `is_valid()` exactly like the original.
	func copy() -> MotorTuning:
		var copied := MotorTuning.new()
		var points: Array[SpeedAccelerationPoint] = []
		for point in acceleration_curve:
			if point == null:
				points.append(null)
			else:
				points.append(
					SpeedAccelerationPoint.make(point.speed_m_s, point.acceleration_m_s2)
				)
		copied.acceleration_curve = points
		copied.braking_acceleration_m_s2 = braking_acceleration_m_s2
		copied.drag_aerodynamic = drag_aerodynamic
		copied.drag_rolling = drag_rolling
		copied.yaw_gain_grip = yaw_gain_grip
		copied.yaw_gain_drift = yaw_gain_drift
		copied.max_yaw_rate_rad_s = max_yaw_rate_rad_s
		copied.lateral_damping_grip_per_s = lateral_damping_grip_per_s
		copied.lateral_damping_drift_per_s = lateral_damping_drift_per_s
		copied.drift_exit_blend_time_s = drift_exit_blend_time_s
		copied.reverse_trigger_speed_m_s = reverse_trigger_speed_m_s
		copied.reverse_hold_time_s = reverse_hold_time_s
		copied.reverse_acceleration_m_s2 = reverse_acceleration_m_s2
		copied.reverse_top_speed_m_s = reverse_top_speed_m_s
		copied.surge_delta_m_s = surge_delta_m_s
		copied.surge_duration_s = surge_duration_s
		copied.surge_cooldown_s = surge_cooldown_s
		copied.lateral_accel_grip_m_s2 = lateral_accel_grip_m_s2
		copied.lateral_accel_drift_m_s2 = lateral_accel_drift_m_s2
		copied.understeer_scrub_m_s2 = understeer_scrub_m_s2
		copied.drift_rotation_base = drift_rotation_base
		copied.drift_rotation_steer_gain = drift_rotation_steer_gain
		copied.drift_rotation_throttle_gain = drift_rotation_throttle_gain
		copied.drift_rotation_min = drift_rotation_min
		copied.stability_slip_ceiling_deg = stability_slip_ceiling_deg
		copied.ordinary_speed_cap_m_s = ordinary_speed_cap_m_s
		copied.surge_speed_cap_m_s = surge_speed_cap_m_s
		return copied


	## Pure per-tick surface transform (J07 section 6). Returns a copy whose
	## grip and drift lateral limits are multiplied by `lateral_grip_multiplier`
	## and whose rolling drag gains `rolling_drag_add_m_s2`; every other field is
	## copied unchanged. Scaling both limits by the same multiplier keeps the
	## drift/grip limit ratio, so a loose surface broadens slides without
	## penalising drift relative to grip. `for_surface(1.0, 0.0)` is a
	## field-equal copy. Returns null for a nonfinite multiplier outside
	## (0, SURFACE_GRIP_MULTIPLIER_MAX] or a negative/nonfinite drag addition.
	## The coordinator owns surface lookup and transition blending; the motor
	## never reads `CarState.surface_id`.
	func for_surface(lateral_grip_multiplier: float, rolling_drag_add_m_s2: float) -> MotorTuning:
		if not _finite(lateral_grip_multiplier):
			return null
		if lateral_grip_multiplier <= 0.0 or lateral_grip_multiplier > SURFACE_GRIP_MULTIPLIER_MAX:
			return null
		if not _non_negative_finite(rolling_drag_add_m_s2):
			return null
		var surfaced := copy()
		surfaced.lateral_accel_grip_m_s2 *= lateral_grip_multiplier
		surfaced.lateral_accel_drift_m_s2 *= lateral_grip_multiplier
		surfaced.drag_rolling += rolling_drag_add_m_s2
		return surfaced


	## Piecewise-linear interpolation of the declared curve at `speed_abs`.
	## Requires `is_valid()`; clamping outside the declared range is intended.
	func evaluate_acceleration(speed_abs: float) -> float:
		var first: SpeedAccelerationPoint = acceleration_curve[0]
		if speed_abs <= first.speed_m_s:
			return first.acceleration_m_s2
		var last: SpeedAccelerationPoint = acceleration_curve[acceleration_curve.size() - 1]
		if speed_abs >= last.speed_m_s:
			return last.acceleration_m_s2
		for index in range(acceleration_curve.size() - 1):
			var low: SpeedAccelerationPoint = acceleration_curve[index]
			var high: SpeedAccelerationPoint = acceleration_curve[index + 1]
			if speed_abs >= low.speed_m_s and speed_abs <= high.speed_m_s:
				var span := high.speed_m_s - low.speed_m_s
				if span <= 0.0:
					return high.acceleration_m_s2
				var blend := (speed_abs - low.speed_m_s) / span
				return lerpf(low.acceleration_m_s2, high.acceleration_m_s2, blend)
		return last.acceleration_m_s2


	static func _finite(value: float) -> bool:
		return not is_nan(value) and not is_inf(value)


	static func _non_negative_finite(value: float) -> bool:
		return _finite(value) and value >= 0.0


	static func _positive_finite_or_inf(value: float) -> bool:
		if is_inf(value):
			return value > 0.0
		return _finite(value) and value > 0.0


## Result of one pure motor evaluation. `state` is a new object; `state_in`,
## `command` and `tuning` are never mutated.
class MotorProposal extends RefCounted:
	var state := CarState.new()
	var displacement_m := Vector2(0.0, 0.0)
	var yaw_delta_rad := 0.0


## Cumulative forward-speed grant for one provisional surge evaluation.
##
## The curve is the design's "add at most 1 m/s of forward speed smoothly over
## 0.5 seconds ... with a 2-second cooldown and no stacking"
## (docs/GAME_DESIGN.md:31). It is a pure function of the four arguments and a
## later trigger policy samples it; `propose` consumes one per-tick grant.
##
## Returns 0.0 when any argument is nonfinite, when `p_delta_m_s` or
## `p_duration_s` is not positive, when `p_cooldown_s` is negative, or when
## `p_since_trigger_s` is negative or still inside the cooldown
## (`p_since_trigger_s < p_cooldown_s`). Otherwise the grant ramps smoothly
## from 0 to `p_delta_m_s` over `p_duration_s` starting when the cooldown
## elapses, then holds `p_delta_m_s`.
##
## The ramp is the cubic smoothstep `x*x*(3 - 2*x)` with
## `x = (p_since_trigger_s - p_cooldown_s) / p_duration_s` clamped to [0, 1].
## It is C1: monotone nondecreasing with zero slope at both ends, so the grant
## starts and settles without a jerk. `propose`'s `surge_grant_m_s` parameter
## is a per-tick increment, so a caller integrating this curve differences it
## between ticks; the kernel itself does not read the tuning's surge fields.
static func surge_grant_m_s(
	p_delta_m_s: float,
	p_duration_s: float,
	p_cooldown_s: float,
	p_since_trigger_s: float
) -> float:
	if (
		not _finite(p_delta_m_s)
		or not _finite(p_duration_s)
		or not _finite(p_cooldown_s)
		or not _finite(p_since_trigger_s)
	):
		return 0.0
	if p_delta_m_s <= 0.0 or p_duration_s <= 0.0 or p_cooldown_s < 0.0:
		return 0.0
	if p_since_trigger_s < 0.0 or p_since_trigger_s < p_cooldown_s:
		return 0.0
	var active_s := p_since_trigger_s - p_cooldown_s
	if active_s >= p_duration_s:
		return p_delta_m_s
	var blend := active_s / p_duration_s
	return p_delta_m_s * blend * blend * (3.0 - 2.0 * blend)


## Evaluate one fixed 60 Hz motor step. Returns `null` for invalid input:
## nonfinite state/command/tuning/dt, a tuning curve that is empty, unsorted or
## out of range, a step size that is not the declared 60 Hz tick, a
## nonfinite or out-of-range `drift_blend`/`stability_factor`, a negative or
## nonfinite `surge_grant_m_s`, or a proposed state/displacement/yaw delta that
## is not finite even though the accepted inputs were.
##
## `drift_blend` interpolates yaw gain and the grip rate between their grip
## and drift tuning values; `stability_factor` below 1 applies the stability
## assist described below, and 1 (the default) changes nothing.
## `surge_grant_m_s` is a finite non-negative per-tick forward-speed increment
## applied before yaw, grip and drag; the default 0.0 is a no-op, so the
## default-argument result is preserved exactly. A finite
## `tuning.surge_speed_cap_m_s` trims the grant so it never lifts the post-force
## forward speed above the cap and never reduces a speed already above it.
##
## J07 friction model (active when `tuning.has_lateral_limits()`), with `v` the
## post-force momentum speed and `b` the drift blend:
##   * understeer: the grip yaw is capped at `A_grip / v`; the cap blends out
##     linearly with `b`, because a drift is the state in which the nose may
##     rotate past the velocity. The excess fraction
##     `e = clamp((|yaw| - A_grip / v) / (A_grip / v), 0, 1)` adds a scrub
##     deceleration `(1 - b) * understeer_scrub_m_s2 * e` to the drag;
##   * the tire rotation is additionally capped at `A(b) / v * dt` with
##     `A(b) = lerp(A_grip, A_drift * m, b)` and the drift modulation
##     `m = clamp(base + steer_gain * steer_into_turn + throttle_gain * throttle,
##     min, 1)`. `steer_into_turn` is the steer times the turn direction (the
##     side of the nose the velocity rotates toward), so steering into the turn
##     tightens the drift line and countersteer widens it.
## The stability assist (only when `stability_factor < 1` and the post-force
## longitudinal speed is nonnegative): a yaw that rotates the nose away from the
## momentum velocity is multiplied by the factor; then, if that tick's final
## slip exceeds `max(stability_slip_ceiling_deg, |pre-yaw slip|)`, the nose
## alone is rotated back to that limit and the reported yaw delta is the net
## heading change. Countersteer and reverse steering are never reduced.
## With zero steer and no lateral velocity every J07 term is a no-op, so the
## straight-line result is bit-identical to the earlier kernel.
##
## Lateral grip model (M1.3): after the longitudinal forces and surge, the yaw
## uses the post-force signed longitudinal speed with the same formula and
## clamp as before. The momentum velocity is not rotated by the yaw. With
## `heading_new` as the new nose, `slip = atan2(v . right_new, v . forward_new)`
## is the signed angle from the new nose to the momentum velocity in radians
## (positive: velocity right of the nose). The tires rotate the velocity
## toward the nose by at most `grip_rate_rad_s * dt`, where `grip_rate_rad_s`
## is `_blend_coefficient(lateral_damping_grip_per_s, lateral_damping_drift_per_s,
## drift_blend)` in rad/s. The correction is capped at `absf(slip)` so it never
## overshoots the nose. The correction acts only in the forward hemisphere
## (post-force signed longitudinal speed nonnegative, i.e. |slip| <= 90
## degrees), so a reversing car's 180-degree slip is a rolling direction rather
## than a lateral slide and the reverse transition and top speed are preserved.
## The velocity is rebuilt in the new nose frame from the corrected slip and
## the momentum speed, then the existing drag is applied along the velocity
## direction. Airborne cars skip yaw, grip and drag and keep their momentum.
static func propose(
	state_in: CarState,
	command: DriverCommand,
	tuning: MotorTuning,
	dt: float = DT,
	drift_blend: float = 0.0,
	stability_factor: float = 1.0,
	surge_grant_m_s: float = 0.0
) -> MotorProposal:
	if state_in == null or command == null or tuning == null:
		return null
	if not state_in.is_finite() or not command.is_normalized() or not tuning.is_valid():
		return null
	if not _finite(dt) or dt <= 0.0 or absf(dt - DT) > DT_TOLERANCE_S:
		return null
	if not _unit_interval(drift_blend):
		return null
	if not _unit_interval(stability_factor):
		return null
	if not _finite(surge_grant_m_s) or surge_grant_m_s < 0.0:
		return null

	var proposed := state_in.copy()
	var forward := state_in.forward_vector()
	var right := state_in.right_vector()
	var forward_speed := state_in.velocity_m_s.dot(forward)
	var lateral_speed := state_in.velocity_m_s.dot(right)

	var reverse_engaged := state_in.reverse_engaged
	var reverse_hold_s := state_in.reverse_hold_s
	var yaw_rate := 0.0
	# Heading change from the stability slip ceiling, beyond `yaw_rate * dt`.
	var nose_correction_rad := 0.0
	var heading_new := state_in.heading_rad
	var velocity_new := state_in.velocity_m_s

	if not state_in.grounded:
		# Airborne cars receive no braking, reverse drive, yaw, grip or drag in
		# this slice, and new engagement needs ground contact. A released brake
		# or applied throttle still clears a partial hold so it cannot survive
		# airtime and complete on landing; a continuous brake hold carries
		# across the hop. Momentum is preserved exactly.
		if command.brake <= 0.0 or command.throttle > 0.0:
			reverse_hold_s = 0.0
	else:
		# Reverse transition. Throttle has deterministic priority over brake:
		# it both blocks engagement and leaves an already engaged reverse, so
		# simultaneous legal input cannot cycle the flag. New engagement needs
		# the brake alone and a road-plane speed magnitude strictly below the
		# design-bounded trigger for the configured hold. Magnitude admits the
		# signed-speed case that previously let any backward motion start
		# reverse; lateral-dominant travel at road speed stays above the bound.
		if not reverse_engaged:
			if (
				command.brake > 0.0
				and command.throttle <= 0.0
				and state_in.speed_m_s() < tuning.reverse_trigger_speed_m_s
			):
				reverse_hold_s += dt
				if reverse_hold_s >= tuning.reverse_hold_time_s:
					reverse_engaged = true
					reverse_hold_s = 0.0
			else:
				reverse_hold_s = 0.0
		elif command.throttle > 0.0 or command.brake <= 0.0:
			reverse_engaged = false
			reverse_hold_s = 0.0

		# Longitudinal forces, keyed to ground-speed magnitude (the documented
		# curve argument). Engine and reverse drive are applied first; brake
		# outside reverse and drag are opposing deltas that cannot push the car
		# through zero in one step.
		if command.throttle > 0.0:
			# The ordinary cap gates new drive only. A car above it coasts or
			# brakes normally; its existing momentum is never snapped down.
			var drive_delta := command.throttle * tuning.evaluate_acceleration(state_in.speed_m_s()) * dt
			if not is_inf(tuning.ordinary_speed_cap_m_s):
				drive_delta = minf(drive_delta, maxf(0.0, tuning.ordinary_speed_cap_m_s - forward_speed))
			forward_speed += drive_delta
		if command.brake > 0.0 and not reverse_engaged and forward_speed != 0.0:
			forward_speed = _apply_opposing_delta(
				forward_speed,
				-signf(forward_speed) * command.brake * tuning.braking_acceleration_m_s2 * dt
			)
		if reverse_engaged and command.brake > 0.0:
			var at_or_beyond_reverse_top := (
				tuning.reverse_top_speed_m_s > 0.0
				and forward_speed <= -tuning.reverse_top_speed_m_s
			)
			if not at_or_beyond_reverse_top:
				forward_speed -= command.brake * tuning.reverse_acceleration_m_s2 * dt
				if tuning.reverse_top_speed_m_s > 0.0:
					# The cap limits newly applied reverse drive only. It never
					# teleports a committed faster-reversing state toward zero, so
					# a speed already past the cap receives no new reverse drive.
					forward_speed = maxf(forward_speed, -tuning.reverse_top_speed_m_s)

		# Provisional surge: a finite non-negative per-tick forward-speed grant
		# added after the ordinary longitudinal forces and before yaw, grip and
		# drag. Zero is a no-op, so the default path is byte-for-byte the
		# default-argument result. Airborne cars receive no surge, like every
		# other longitudinal force in this slice.
		if surge_grant_m_s > 0.0:
			var applied_grant_m_s := surge_grant_m_s
			var grant_cap := minf(tuning.surge_speed_cap_m_s, tuning.ordinary_speed_cap_m_s)
			if not is_inf(grant_cap):
				# J07 section 5.1: the grant stops at the car's ordinary upgraded
				# top speed and never pulls a faster car back down. Below the cap
				# `minf` returns the grant exactly, so the result is unchanged.
				applied_grant_m_s = minf(
					surge_grant_m_s,
					maxf(0.0, grant_cap - forward_speed)
				)
			forward_speed += applied_grant_m_s

		# Drift influence selects the yaw gain and the grip rate. Endpoint
		# blends return the exact grip/drift coefficient.
		var yaw_gain := _blend_coefficient(
			tuning.yaw_gain_grip, tuning.yaw_gain_drift, drift_blend
		)
		var grip_rate := _blend_coefficient(
			tuning.lateral_damping_grip_per_s,
			tuning.lateral_damping_drift_per_s,
			drift_blend
		)

		# Basic grip yaw on the post-force signed longitudinal speed: steer
		# authority follows the travel direction, so right steer turns the nose
		# right while moving forward and left while reversing. The value is the
		# signed forward component in the pre-rotation nose frame, not a
		# projection of the rotated world velocity. A zero forward projection
		# supplies no yaw even when lateral speed is nonzero.
		yaw_rate = command.steer * yaw_gain * forward_speed
		if not is_inf(tuning.max_yaw_rate_rad_s):
			yaw_rate = clampf(
				yaw_rate, -tuning.max_yaw_rate_rad_s, tuning.max_yaw_rate_rad_s
			)

		# The momentum velocity is carried in the world road plane and is not
		# rotated by the yaw; its speed sets the friction budget below.
		var velocity_momentum := forward * forward_speed + right * lateral_speed
		var speed_momentum := velocity_momentum.length()
		var friction_active := tuning.has_lateral_limits() and speed_momentum > 0.0

		# J07 section 2, understeer: in grip the nose cannot rotate faster than
		# the tires can turn the velocity (`A_grip / v`). Extra steer adds no
		# rotation; its excess fraction is kept for the scrub below. The cap
		# blends out with the drift influence (exact at both endpoints).
		var understeer_excess := 0.0
		if friction_active:
			var yaw_limit := tuning.lateral_accel_grip_m_s2 / speed_momentum
			var yaw_demand := absf(yaw_rate)
			if yaw_demand > yaw_limit:
				understeer_excess = minf((yaw_demand - yaw_limit) / yaw_limit, 1.0)
				yaw_rate = signf(yaw_rate) * _blend_coefficient(
					yaw_limit, yaw_demand, drift_blend
				)

		# J07 section 4, stability assist step 1: a yaw that rotates the nose
		# away from the momentum velocity (growing |slip|) is scaled by the
		# factor. Countersteer is never reduced. `slip_before` is the slip
		# relative to the pre-yaw nose. The assist acts only in the forward
		# hemisphere, like the tire correction: a reversing car's ~180 degree
		# slip is a rolling direction, and `DriftPhaseModel` reports its floor
		# factor for it, which must not damp ordinary reverse steering.
		var slip_before := 0.0
		var slip_growing := false
		if stability_factor < 1.0 and forward_speed >= 0.0:
			slip_before = atan2(lateral_speed, forward_speed)
			slip_growing = yaw_rate * slip_before < 0.0
			if slip_growing:
				yaw_rate *= stability_factor

		heading_new = state_in.heading_rad + yaw_rate * dt
		var forward_new := Vector2(sin(heading_new), cos(heading_new))
		var right_new := Vector2(forward_new.y, -forward_new.x)

		# Tire grip. `slip` is the signed angle from the new nose to the
		# momentum velocity (positive: velocity right of the nose). The tires
		# rotate the velocity toward the nose by at most `grip_rate * dt` and,
		# with the friction model, by at most `A(b) / v * dt`, where `A(b)`
		# blends the grip limit and the steer/throttle-modulated drift limit
		# (J07 section 3). The correction is capped at `absf(slip)` so it never
		# overshoots the nose, and acts only in the forward hemisphere
		# (`forward_speed >= 0`, i.e. |slip| <= 90 degrees): a reversing car's
		# 180-degree slip is a rolling direction, not a lateral slide, so the
		# reverse transition and reverse top speed are preserved. The velocity
		# is rebuilt in the new nose frame from the corrected slip and the
		# momentum speed.
		var slip := 0.0
		if speed_momentum > 0.0:
			slip = atan2(
				velocity_momentum.dot(right_new), velocity_momentum.dot(forward_new)
			)
		var grip_correction := 0.0
		if forward_speed >= 0.0:
			grip_correction = grip_rate * dt
			if friction_active:
				var lateral_limit := tuning.lateral_accel_grip_m_s2
				if drift_blend > 0.0:
					lateral_limit = _blend_coefficient(
						tuning.lateral_accel_grip_m_s2,
						tuning.lateral_accel_drift_m_s2
						* _drift_rotation_modulation(tuning, command, slip),
						drift_blend
					)
				var friction_correction := lateral_limit / speed_momentum * dt
				if friction_correction < grip_correction:
					grip_correction = friction_correction
			if grip_correction > absf(slip):
				grip_correction = absf(slip)
		var slip_corrected := slip - signf(slip) * grip_correction
		velocity_new = (
			forward_new * (speed_momentum * cos(slip_corrected))
			+ right_new * (speed_momentum * sin(slip_corrected))
		)

		# J07 section 4, stability assist step 2: while the factor is below 1,
		# a slip-growing yaw may not push the final slip past the ceiling (or
		# past the pre-yaw slip, so a larger slip from an impact is held rather
		# than snapped). Only the nose moves; the velocity just computed is
		# kept. A tick without slip-growing yaw is never adjusted.
		if slip_growing:
			var slip_limit := maxf(
				deg_to_rad(tuning.stability_slip_ceiling_deg), absf(slip_before)
			)
			if absf(slip_corrected) > slip_limit:
				nose_correction_rad = slip_corrected - signf(slip_corrected) * slip_limit
				heading_new += nose_correction_rad

		# Aerodynamic (k*|v|^2) and rolling drag oppose the full road-plane
		# velocity along its own direction. Applied after the grip rebuild, the
		# drag scales the corrected velocity without changing its direction.
		# Understeer scrub (J07 section 2) joins the drag; it is added only when
		# nonzero so the zero-steer arithmetic is unchanged.
		var speed_new := velocity_new.length()
		if speed_new > 0.0:
			var drag := (
				tuning.drag_rolling
				+ tuning.drag_aerodynamic * speed_new * speed_new
			)
			if understeer_excess > 0.0 and drift_blend < 1.0:
				drag += (
					(1.0 - drift_blend) * tuning.understeer_scrub_m_s2 * understeer_excess
				)
			var reduced_speed := _apply_opposing_delta(speed_new, -drag * dt)
			velocity_new *= reduced_speed / speed_new

	var displacement := (state_in.velocity_m_s + velocity_new) * 0.5 * dt

	proposed.position_m = state_in.position_m + displacement
	proposed.velocity_m_s = velocity_new
	proposed.heading_rad = heading_new
	proposed.reverse_engaged = reverse_engaged
	proposed.reverse_hold_s = reverse_hold_s

	var proposal := MotorProposal.new()
	proposal.state = proposed
	proposal.displacement_m = displacement
	proposal.yaw_delta_rad = yaw_rate * dt
	# The stability ceiling moves the nose beyond the integrated yaw; report
	# the net heading change. Added only when nonzero so a -0.0 yaw delta is
	# not turned into +0.0.
	if nose_correction_rad != 0.0:
		proposal.yaw_delta_rad += nose_correction_rad
	# Refuse any nonfinite proposal. Finite extreme inputs can still overflow
	# intermediate math (huge speed squared in a Vector2 length, an uncapped
	# yaw gain, an extreme curve coefficient); returning Inf/NaN would break
	# the pure-kernel contract.
	if (
		not proposed.is_finite()
		or not _vector2_finite(proposal.displacement_m)
		or not _finite(proposal.yaw_delta_rad)
	):
		return null
	return proposal


## Linear coefficient blend with exact endpoints. `blend <= 0` returns `grip`
## and `blend >= 1` returns `drift` without intermediate rounding, so blend 0
## uses the grip coefficient exactly and blend 1 uses the drift coefficient
## exactly.
static func _blend_coefficient(grip: float, drift: float, blend: float) -> float:
	if blend <= 0.0:
		return grip
	if blend >= 1.0:
		return drift
	return lerpf(grip, drift, blend)


## J07 section 3 drift rotation modulation `m` in [`drift_rotation_min`, 1].
## The turn direction is the side the tires rotate the velocity toward, the
## nose side: `-sign(slip)` (+1 right). Steering into the turn raises `m` and
## countersteer lowers it; throttle raises it. The default tuning gives 1.
static func _drift_rotation_modulation(
	tuning: MotorTuning, command: DriverCommand, slip: float
) -> float:
	var steer_into_turn := command.steer * -signf(slip)
	return clampf(
		tuning.drift_rotation_base
		+ tuning.drift_rotation_steer_gain * steer_into_turn
		+ tuning.drift_rotation_throttle_gain * command.throttle,
		tuning.drift_rotation_min,
		1.0
	)


## Add `opposing_delta` to `value` without crossing zero this step.
static func _apply_opposing_delta(value: float, opposing_delta: float) -> float:
	var result := value + opposing_delta
	if value > 0.0 and result < 0.0:
		return 0.0
	if value < 0.0 and result > 0.0:
		return 0.0
	return result


static func _finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)


static func _unit_interval(value: float) -> bool:
	return _finite(value) and value >= 0.0 and value <= 1.0


static func _vector2_finite(value: Vector2) -> bool:
	return _finite(value.x) and _finite(value.y)
