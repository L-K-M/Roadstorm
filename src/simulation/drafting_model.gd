class_name DraftingModel
extends RefCounted
## Pure, side-effect-free 60 Hz drafting evaluator (M1.3/M1.7 drafting slice).
##
## It reads one follower `CarState`, one leader `CarState`, one copyable
## `State` and explicit `Tuning`, then returns a proposal with the current
## geometric eligibility, the qualified/active state, the post-exit fade and
## the drag-reduction fraction. It never mutates an input and never touches a
## Godot body, scene tree, physics server, clock or RNG. Repeated calls with
## identical inputs produce identical results; the simulation coordinator owns
## commits, clocks and events (docs/TECHNICAL_DESIGN.md:63-69).
##
## Geometry follows docs/GAME_DESIGN.md:65-69 and the starter car
## `handling.drafting` block. The leader's rear direction is the cone axis
## (the design's "narrow forward cone" is the cone around the leader's rear
## direction, because the follower sits in the leader's wake). For the
## follower position relative to the leader,
##   * `gap_m` is the projection onto the leader's rear direction, positive
##     when the follower is behind the leader;
##   * `lateral_m` is the projection onto the leader's right direction;
##   * `cone_angle_deg` is `atan2(|lateral_m|, gap_m)`.
## Eligibility requires both cars grounded, `min_gap_m <= gap_m <= max_gap_m`,
## `cone_angle_deg <= cone_deg` and `|lateral_m| <= lateral_separation_m`.
## The defaults are the design's initial values (5-20 m, +/-10 degrees, 1.5 m
## lateral separation). The follower's own heading is deliberately not part of
## eligibility: the design specifies a position cone, not a heading gate.
##
## Timing follows the same design: eligibility must hold continuously for
## `eligible_s` (0.7 s) before the wake reduction is granted, and losing
## eligibility starts a `fade_s` (0.5 s) smooth decay. Leaving the wake before
## the qualification timer matures resets that timer. Re-entering the wake
## during a fade cancels the fade and restores the full reduction immediately;
## the car never left the wake long enough to lose the benefit. `active` in a
## proposal means the full reduction is applied now, `fading` means the car is
## outside the wake but still inside the fade window.
##
## `drag_reduction` is the actual fraction of drag removed, in
## `[0, max_drag_reduction]`; `drag_scale` is `1 - drag_reduction`, the
## multiplier a caller applies to the motor's drag coefficients. The design
## ceiling is 2% (`MAX_DRAG_REDUCTION_DESIGN`), so tuning may reduce the
## effect but never exceed it. The API accepts exactly one leader, so two
## wakes cannot be summed; `Tuning.stackable` is validated false and a caller
## that sets it true is refused. Stacking is therefore impossible by
## construction, not merely clamped.
##
## Every physical/timing number is a caller-supplied tuning field. The defaults
## are the documented design values, not frozen product handling. Deferred
## seams owned elsewhere: the actual motor integration, the cue presentation,
## AI/player use and any multi-rival selection policy. This model decides one
## follower against one leader only.

const DT := 1.0 / 60.0
## Absolute tolerance for accepting a caller-supplied step size as 60 Hz.
const DT_TOLERANCE_S := 1e-6
## Design ceiling from docs/GAME_DESIGN.md:67: at most 2% drag reduction.
## Tuning may lower this, never raise it.
const MAX_DRAG_REDUCTION_DESIGN := 0.02
## Tolerance used when comparing tunable values with design bounds.
const DESIGN_BOUND_TOLERANCE := 1e-9
## Slack for discrete 60 Hz timer completions, matching the drift-phase model.
const TIMER_EPSILON_S := 1e-9

## Transition reasons. `NONE` means the drafting state merely continued.
enum Event {
	NONE,
## Eligibility held for `eligible_s` and the full reduction was granted.
	QUALIFIED,
## Eligibility was lost while qualified; the fade window started.
	FADE_STARTED,
## The fade window completed with no re-entry; the reduction reached zero.
	FADE_FINISHED,
## Eligibility returned during a fade; the fade was cancelled.
	RESUMED,
}


## Explicit, caller-supplied drafting values. Defaults are the design's
## initial values from docs/GAME_DESIGN.md:65-69 and the starter car
## `handling.drafting` block. They are authoring values, not frozen handling.
class Tuning extends RefCounted:
## Minimum following distance along the leader's rear axis, metres.
	var min_gap_m := 5.0
## Maximum following distance along the leader's rear axis, metres.
	var max_gap_m := 20.0
## Half-angle of the wake cone around the leader's rear direction, degrees.
	var cone_deg := 10.0
## Maximum absolute lateral separation from the wake axis, metres.
	var lateral_separation_m := 1.5
## Continuous eligibility time before the reduction is granted, seconds.
	var eligible_s := 0.7
## Post-exit fade time, seconds.
	var fade_s := 0.5
## Maximum drag reduction actually applied, a fraction in [0, 0.02].
	var max_drag_reduction := MAX_DRAG_REDUCTION_DESIGN
## Design says drafting cannot stack. The single-leader API already
## prevents summing wakes; a tuning that asks for stacking is refused.
	var stackable := false


	func is_valid() -> bool:
		if not _finite(min_gap_m) or min_gap_m < 0.0:
			return false
		if not _finite(max_gap_m) or max_gap_m <= min_gap_m:
			return false
		if not _finite(cone_deg) or cone_deg <= 0.0 or cone_deg > 90.0:
			return false
		if not _finite(lateral_separation_m) or lateral_separation_m < 0.0:
			return false
		if not _finite(eligible_s) or eligible_s < 0.0:
			return false
		if not _finite(fade_s) or fade_s < 0.0:
			return false
		if not _finite(max_drag_reduction):
			return false
		if max_drag_reduction < 0.0:
			return false
		if max_drag_reduction > MAX_DRAG_REDUCTION_DESIGN + DESIGN_BOUND_TOLERANCE:
			return false
		if stackable:
			return false
		return true


	static func _finite(value: float) -> bool:
		return not is_nan(value) and not is_inf(value)


## Copyable drafting state. `eligible_time_s` accumulates only while the
## geometry is satisfied and the wake is not yet qualified; `active` latches
## once the qualification time is reached and stays latched through the fade
## until it completes; `fade_time_s` accumulates only while qualified but
## outside the wake.
class State extends RefCounted:
	var eligible_time_s := 0.0
	var active := false
	var fade_time_s := 0.0
## Last computed drag reduction, a fraction in [0, 1]. Telemetry mirror.
	var drag_reduction := 0.0


	func copy() -> State:
		var state := State.new()
		state.eligible_time_s = eligible_time_s
		state.active = active
		state.fade_time_s = fade_time_s
		state.drag_reduction = drag_reduction
		return state


	func is_finite() -> bool:
		var scalars := [eligible_time_s, fade_time_s, drag_reduction]
		for value in scalars:
			if is_nan(value) or is_inf(value):
				return false
		return true


	func is_valid() -> bool:
		if not self.is_finite():
			return false
		if eligible_time_s < 0.0 or fade_time_s < 0.0:
			return false
		if drag_reduction < 0.0 or drag_reduction > 1.0:
			return false
		return true


## Result of one pure drafting evaluation. `state_in`, `follower` and `leader`
## are never mutated. `active` is true only while the full reduction applies;
## `fading` is true while the car is outside the wake but still inside the
## fade window. `drag_scale` is the multiplier for the motor's drag
## coefficients (`1 - drag_reduction`).
class Proposal extends RefCounted:
	var state := State.new()
## Geometry satisfied on this tick (grounded, gap, cone and lateral).
	var eligible := false
## Qualified and currently inside the wake: full reduction applies.
	var active := false
## Qualified but outside the wake and still inside the fade window.
	var fading := false
## Actual drag reduction fraction in [0, tuning.max_drag_reduction].
	var drag_reduction := 0.0
## Multiplier for the motor's drag coefficients, `1 - drag_reduction`.
	var drag_scale := 1.0
## Telemetry: following distance along the leader's rear axis, metres.
	var gap_m := 0.0
## Telemetry: signed lateral separation along the leader's right axis, m.
	var lateral_m := 0.0
## Telemetry: absolute angle from the wake axis, degrees.
	var cone_angle_deg := 0.0
	var event: Event = Event.NONE


## Pure geometry evaluation. Returns a dictionary with `eligible`, `gap_m`,
## `lateral_m`, `cone_angle_deg`, `in_gap`, `in_cone` and `grounded`. Invalid
## input (null records, nonfinite states, invalid tuning) returns a
## zero-valued dictionary with `eligible` false; it never throws.
static func evaluate_geometry(
	follower: CarState,
	leader: CarState,
	tuning: Tuning
) -> Dictionary:
	var result := {
		"eligible": false,
		"gap_m": 0.0,
		"lateral_m": 0.0,
		"cone_angle_deg": 0.0,
		"in_gap": false,
		"in_cone": false,
		"grounded": false,
	}
	if follower == null or leader == null or tuning == null:
		return result
	if not follower.is_finite() or not leader.is_finite() or not tuning.is_valid():
		return result
	var relative := follower.position_m - leader.position_m
	var rear := -leader.forward_vector()
	var right := leader.right_vector()
	var gap := relative.dot(rear)
	var lateral := relative.dot(right)
	var lateral_abs := absf(lateral)
	var cone := rad_to_deg(atan2(lateral_abs, gap))
	var grounded := follower.grounded and leader.grounded
	var in_gap := (
		gap >= tuning.min_gap_m - DESIGN_BOUND_TOLERANCE
		and gap <= tuning.max_gap_m + DESIGN_BOUND_TOLERANCE
	)
	var in_cone := (
		cone <= tuning.cone_deg + DESIGN_BOUND_TOLERANCE
		and lateral_abs <= tuning.lateral_separation_m + DESIGN_BOUND_TOLERANCE
	)
	result["gap_m"] = gap
	result["lateral_m"] = lateral
	result["cone_angle_deg"] = cone
	result["in_gap"] = in_gap
	result["in_cone"] = in_cone
	result["grounded"] = grounded
	result["eligible"] = grounded and in_gap and in_cone
	return result


## Evaluate one fixed 60 Hz drafting step. Returns `null` for invalid input:
## null records, nonfinite follower/leader states, an invalid state or tuning,
## or a step size that is not the declared 60 Hz tick. A refusal changes no
## input object; callers keep their prior `State` unchanged.
static func propose(
	follower: CarState,
	leader: CarState,
	state: State,
	tuning: Tuning,
	dt: float = DT
) -> Proposal:
	if follower == null or leader == null or state == null or tuning == null:
		return null
	if not follower.is_finite() or not leader.is_finite():
		return null
	if not state.is_valid() or not tuning.is_valid():
		return null
	if not _finite_value(dt) or dt <= 0.0 or absf(dt - DT) > DT_TOLERANCE_S:
		return null

	var geometry := evaluate_geometry(follower, leader, tuning)
	var eligible := bool(geometry["eligible"])
	var proposed := state.copy()
	var event: Event = Event.NONE

	if eligible:
		if proposed.active:
			# Re-entering the wake during a fade cancels it. The car never left
			# long enough to lose the benefit, so no re-qualification is needed.
			if proposed.fade_time_s > 0.0:
				event = Event.RESUMED
			proposed.fade_time_s = 0.0
		else:
			proposed.eligible_time_s = state.eligible_time_s + dt
			if proposed.eligible_time_s >= tuning.eligible_s - TIMER_EPSILON_S:
				proposed.active = true
				proposed.eligible_time_s = tuning.eligible_s
				event = Event.QUALIFIED
	else:
		proposed.eligible_time_s = 0.0
		if proposed.active:
			var was_fading := proposed.fade_time_s > 0.0
			proposed.fade_time_s = state.fade_time_s + dt
			if proposed.fade_time_s >= tuning.fade_s - TIMER_EPSILON_S:
				proposed.active = false
				proposed.fade_time_s = 0.0
				event = Event.FADE_FINISHED
			elif not was_fading:
				event = Event.FADE_STARTED

	var reduction := _reduction_for(proposed, tuning)
	proposed.drag_reduction = reduction

	var proposal := Proposal.new()
	proposal.state = proposed
	proposal.eligible = eligible
	proposal.active = eligible and proposed.active
	proposal.fading = proposed.active and not eligible
	proposal.drag_reduction = reduction
	proposal.drag_scale = 1.0 - reduction
	proposal.gap_m = float(geometry["gap_m"])
	proposal.lateral_m = float(geometry["lateral_m"])
	proposal.cone_angle_deg = float(geometry["cone_angle_deg"])
	proposal.event = event

	if not _proposal_is_valid(proposal, tuning):
		return null
	return proposal


## Reduction for a proposed state. Full reduction inside the wake, a smooth
## decay across the fade window, and zero once the fade completes or the wake
## has not yet qualified.
static func _reduction_for(state: State, tuning: Tuning) -> float:
	if not state.active:
		return 0.0
	if state.fade_time_s <= 0.0:
		return tuning.max_drag_reduction
	if tuning.fade_s <= 0.0:
		return 0.0
	var blend := clampf(state.fade_time_s / tuning.fade_s, 0.0, 1.0)
	return tuning.max_drag_reduction * (1.0 - _smooth01(blend))


## Smooth Hermite ramp in [0, 1]. At x <= 0 it is 0, at x >= 1 it is 1.
static func _smooth01(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _proposal_is_valid(proposal: Proposal, tuning: Tuning) -> bool:
	if not proposal.state.is_valid():
		return false
	if not _finite_value(proposal.drag_reduction):
		return false
	if proposal.drag_reduction < 0.0:
		return false
	if proposal.drag_reduction > tuning.max_drag_reduction + DESIGN_BOUND_TOLERANCE:
		return false
	if not _finite_value(proposal.drag_scale):
		return false
	if absf(proposal.drag_scale - (1.0 - proposal.drag_reduction)) > 1e-9:
		return false
	if not _finite_value(proposal.gap_m) or not _finite_value(proposal.lateral_m):
		return false
	if not _finite_value(proposal.cone_angle_deg):
		return false
	if proposal.cone_angle_deg < 0.0:
		return false
	return true


static func _finite_value(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)
