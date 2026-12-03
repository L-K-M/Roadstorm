class_name MotorBodyAdapter
extends RefCounted
## One-tick integration seam between the pure `ArcadeMotor` and one actual
## `CharacterBody3D` in a Godot/Jolt physics world (M1.1 laboratory slice).
##
## The adapter is deliberately not a `Node` and owns no clock, scene tree or
## automatic physics loop. A coordinator calls `step()` exactly once per 60 Hz
## physics tick; the adapter performs the nonmutating swept prediction for that
## tick, commits the accepted displacement with `CharacterBody3D.move_and_collide()`
## and reports the outcome. It never calls `move_and_slide()`, never integrates
## velocity a second time, and never writes a provisional body pose mid-tick.
##
## Contract:
##   * road-plane to world mapping on the flat +Y support plane is fixed:
##     CarState x -> world +X, CarState y -> world -Z. `heading_rad` rotates the
##     nose within that plane; positive heading points the nose toward +X;
##   * the tick-start transform is the body's actual `global_transform`, snapshotted
##     before any query or movement;
##   * all swept queries and the single accepted commit per substep use that
##     explicit simulated transform, so no query depends on the body having
##     already moved;
##   * invalid state/command/tuning/config/dt, a hull/config mismatch, or travel
##     above the configured substep envelope leaves the body and every caller
##     input untouched;
##   * work caps and comparison epsilons are absolutely bounded; any unapplied
##     travel beyond the tight epsilon is refused unless a genuine contact stop
##     ended the sweep (reported through `remainder_m`);
##   * a wall-like contact removes the inward normal component of the committed
##     velocity and applies the configured bounded tangential retention. The
##     response resolves against the normalized road-plane projection of the
##     wall normal, because the committed state stores only the road plane; a
##     vertical normal with no usable projection is guarded and leaves the
##     velocity unchanged. The response uses an authoritative wall-like normal
##     chosen independently of the generic first-contact telemetry: every
##     contact of every collision result is inspected, so a wall reported after
##     a floor-like contact is still collected, and when several wall contacts
##     occur in one tick, the road-plane-projected normal most opposed to the
##     proposed world velocity wins, with the earliest contact breaking an exact
##     tie. A later floor or ceiling contact therefore cannot silently replace
##     the wall response. The exact candidate whose normal wins also supplies
##     `wall_contact_point` through `has_wall_contact_point`, taken from that
##     candidate's own `KinematicCollision3D.get_position(index)` rather than
##     the generic first-contact telemetry. A degenerate projection or
##     nonfinite point publishes no witness. The same winning candidate also
##     supplies the wall-response witness behind `has_wall_response_witness`:
##     the world velocity immediately before the response
##     (`wall_pre_response_velocity_world_m_s`), the world velocity immediately
##     after it (`wall_post_response_velocity_world_m_s`) and the body pose at
##     that collision (`wall_contact_transform`). The pre sample is taken after
##     any yaw-constraint reprojection and immediately before
##     `_apply_wall_response()`, the post sample immediately after it, so
##     `(pre - post).length()` is exactly the contact-induced speed change and
##     carries no rejected-yaw or motor-proposal contribution. The transform is
##     the pose the body occupied when that candidate was reported - the sweep
##     basis at that substep's committed origin, before the tick's yaw is
##     finalized - not the final tick pose and not the contact point. A
##     degenerate projection, a nonfinite point or an unavailable/nonfinite
##     frame publishes zero, a default transform and a false flag. Publishing
##     `ImpactEvent`s is M1.8 work. Any further contact response
##     (deflection shaping, restitution tuning, depenetration, multi-car
##     response) is M1.4 work.
##   * the translation sweep uses the tick-start basis; before the tick is
##     committed, a bounded nonmutating world check probes the installed hull
##     at the proposed yaw for every nonzero yaw delta, using the body's
##     actual collision mask and excluding the body RID. A yaw that would
##     leave the hull across geometry in that mask is constrained to a
##     probe-clear fraction of the proposed yaw, or the tick is refused. The
##     probe is endpoint-only: it checks the start and proposed orientations
##     and sampled bisection candidates, not every intermediate rotation, and
##     its box is reduced by twice the contact tolerance so configured contact
##     penetration and solver slop do not count as an overlap. It reports any
##     collider in the mask, floor and ramp colliders included, not only
##     wall-like normals; flat-ground laboratory staging keeps ordinary ground
##     contact outside the reduced box. Zero yaw relies on the translation
##     sweep's own prediction/commit. When the probe constrains the yaw, the
##     proposal's longitudinal/lateral velocity scalars are reprojected into the
##     applied heading before any wall response, so the blocked fraction of the
##     rotation is not published as velocity; both scalars and the speed
##     magnitude are preserved.
##   * every swept prediction and installed-pose probe uses the body's actual
##     `collision_mask`, so an obstacle excluded by the body mask is not
##     considered by the prediction solely because of the query's default.
##   * optional `drift_blend`, `stability_factor` and `surge_grant_m_s` inputs
##     are forwarded verbatim to `ArcadeMotor.propose`. They default to the
##     neutral grip values (0.0, 1.0 and 0.0), so a caller that omits them
##     reproduces the pre-drift, pre-surge behaviour exactly. The adapter
##     interprets none of them; the pure motor validates them and refuses an
##     out-of-range or negative/nonfinite input, which the adapter reports as a
##     rejected tick.
##
## Passing `support` opts into M1.4 five-point sensing, support-plane motion,
## bounded attraction and explicit vertical air integration. Omitting it keeps
## the frozen flat-ground contract bit-for-bit. Surfaces, route eligibility,
## drift, reset, controls and multi-car contacts remain caller responsibilities.

const DT := 1.0 / 60.0
## Absolute tolerance for accepting a caller-supplied step size as 60 Hz.
const DT_TOLERANCE_S := 1e-6
## The only support basis this slice implements: flat ground, +Y up.
const SUPPORT_UP := Vector3(0.0, 1.0, 0.0)
## Tolerance for requiring the actual collision shape to match the documented
## hull envelope in `Config.hull_size_m`.
const HULL_MATCH_TOLERANCE_M := 1e-6
## Below this segment length the sweep loop stops; it is a work guard, not a
## physical threshold.
const MIN_SEGMENT_LENGTH_M := 1e-9
## Conservative absolute work bounds. 32 substeps retains the default 65 m/s
## case (5 substeps at 0.25 m) with headroom. A 1.0 m substep stays below the
## laboratory's 2 m wall thickness and its 3.8 m hull length, so one missed
## swept query still cannot carry the hull across the wall.
const ABSOLUTE_MAX_SUBSTEPS := 32
const ABSOLUTE_MAX_SUBSTEP_LENGTH_M := 1.0
## Epsilon ceilings are tiny fractions of one substep (with small absolute
## caps) so a comparison epsilon can never authorize dropping meaningful
## motion. At the 0.25 m default substep the envelope epsilon ceiling is
## 2.5e-4 m and the contact-stop ceiling is 2.5e-4 m.
const MAX_ENVELOPE_EPSILON_FRACTION := 1e-3
const MAX_ENVELOPE_EPSILON_M := 1e-3
const MAX_CONTACT_STOP_EPSILON_FRACTION := 1e-3
## Contact allowance for the installed-orientation query, metres. This
## matches the pinned Jolt build's measured `penetration_slop = 0.02` m, so
## ordinary grounded contact and solver slop do not read as a wall overlap.
## The measured probe boundary is about 5 mm past nominal, inside the
## laboratory's 3 cm no-tunnel gate. It stays far below the hull envelope and
## the laboratory wall.
const ORIENTATION_CONTACT_TOLERANCE_M := 0.02
## Absolute cap for `Config.orientation_contact_tolerance_m`.
const MAX_ORIENTATION_CONTACT_TOLERANCE_M := 0.1
## Fixed probe count when a proposed yaw is blocked. Two full-pose probes plus
## this bounded bisection is the entire orientation work for one tick.
const MAX_HEADING_CONSTRAINT_PROBES := 12
## Squared road-plane length below which a contact normal has no usable
## horizontal projection. The default 0.5 alignment cutoff does not classify
## vertical normals as wall-like, but the guard keeps a caller-widened cutoff
## or unexpected telemetry from dividing by zero; such a contact receives no
## planar response.
const MIN_WALL_NORMAL_PROJECTION_SQ := 1e-12

## Step outcome. `COMMITTED` means the body was moved and a committed state was
## produced. The other statuses are refusals that leave the body at its
## tick-start pose and leave every input object unchanged.
## `REFUSED_ORIENTATION` refuses a tick whose swept translation cannot be paired
## with a final hull orientation that clears wall-like geometry.
enum Status {
	COMMITTED,
	REJECTED_INVALID_INPUT,
	REFUSED_MOTION_BOUND,
	REFUSED_ORIENTATION,
	REFUSED_SUPPORT_RECOVERY,
}

## Explicit, caller-supplied envelope and contact-response values.
##
## The adapter contains no handling math and no hidden coefficients: every
## physical/work number used by `step()` is a field here, supplied by the
## caller. The initializers are documented laboratory defaults, not frozen
## product handling. A future coordinator or car resource supplies its own
## values; changing them changes the laboratory envelope only.
class Config extends RefCounted:
	## Collision hull envelope (width X, height Y, length Z) in metres. Must
	## match the body's actual BoxShape3D so the audited no-tunneling envelope
	## describes the real hull. Derived from the schema's car dimension range;
	## this value is a laboratory choice, not a car specification.
	var hull_size_m := Vector3(1.8, 1.0, 3.8)
	## Maximum length of one swept substep, metres. Kept well below the hull
	## length and the thick static wall used by the laboratory so a single
	## substep cannot cross the wall even if a query misses.
	var substep_max_length_m := 0.25
	## Hard substep work cap per tick. Must be in
	## [1, `ABSOLUTE_MAX_SUBSTEPS`]; 32 retains the 65 m/s laboratory case with
	## headroom.
	var max_substeps := 16
	## Margin passed to the nonmutating shape-motion and `test_move` queries.
	## Zero reproduces the committed `move_and_collide()` travel; a nonzero
	## margin stops the prediction early (measured on the pinned Jolt build).
	var sweep_margin_m := 0.0
	## Safe margin passed to the committed `move_and_collide()` call.
	var commit_safe_margin_m := 0.0
	## Slack for the over-envelope and remainder comparisons, metres. Must be
	## at most `MAX_ENVELOPE_EPSILON_FRACTION` of one substep and at most
	## `MAX_ENVELOPE_EPSILON_M`, so it cannot authorize dropped motion.
	var envelope_epsilon_m := 1e-6
	## A collision whose travelled length is at least the segment minus this
	## epsilon did not stop the motion, so the sweep continues. Must be at most
	## `MAX_CONTACT_STOP_EPSILON_FRACTION` of one substep.
	var contact_stop_epsilon_m := 1e-6
	## Contact allowance for the installed-orientation query, metres. The
	## query uses a real box hull reduced by twice this value in every
	## dimension, so touching contact and the pinned solver's penetration slop
	## do not count as a wall overlap. Must be in
	## [0, `MAX_ORIENTATION_CONTACT_TOLERANCE_M`] and smaller than half the
	## smallest hull extent, so the reduced probe stays a positive box.
	var orientation_contact_tolerance_m := ORIENTATION_CONTACT_TOLERANCE_M
	## A contact is treated as a wall when the absolute alignment of its normal
	## with the support up axis is at most this value. Floor/ceiling contacts
	## are reported but receive no wall velocity response.
	var wall_normal_max_up_alignment := 0.5
	## Bounded normal restitution applied only to wall contacts. Zero removes
	## the inward normal velocity without bouncing; values are clamped to [0, 1].
	var wall_restitution := 0.0
	## Bounded support attraction correction per tick, metres. Zero disables
	## correction while retaining sensing. No correction is applied in air.
	var support_max_correction_per_tick_m := 0.15
	var support_gravity_m_s2 := 18.0
	var support_max_fall_speed_m_s := 45.0
	## Fraction of the tangential wall-contact velocity retained, clamped to
	## [0, 1]. One scrubs nothing; lower values are explicit wall-brush tuning.
	var wall_tangential_keep := 1.0


	## Hard per-tick travel envelope: `substep_max_length_m * max_substeps`.
	func max_tick_travel_m() -> float:
		return substep_max_length_m * float(max_substeps)


	func is_valid() -> bool:
		if not MotorBodyAdapter._finite_vector3_positive(hull_size_m):
			return false
		if not MotorBodyAdapter._finite(substep_max_length_m) or substep_max_length_m <= 0.0:
			return false
		# A single swept substep must stay below the absolute conservative cap
		# and below the hull diagonal; otherwise the no-tunneling envelope no
		# longer describes the motion.
		if substep_max_length_m > ABSOLUTE_MAX_SUBSTEP_LENGTH_M:
			return false
		if substep_max_length_m > hull_size_m.length():
			return false
		if max_substeps < 1 or max_substeps > ABSOLUTE_MAX_SUBSTEPS:
			return false
		# The envelope product must be finite even for finite extreme fields.
		if not MotorBodyAdapter._finite(max_tick_travel_m()):
			return false
		# Margins only shift where sweeps stop; they are capped at one substep so
		# an absurd margin cannot hide a whole segment from the accounting.
		if (
			not MotorBodyAdapter._finite(sweep_margin_m)
			or sweep_margin_m < 0.0
			or sweep_margin_m > substep_max_length_m
		):
			return false
		if (
			not MotorBodyAdapter._finite(commit_safe_margin_m)
			or commit_safe_margin_m < 0.0
			or commit_safe_margin_m > substep_max_length_m
		):
			return false
		# Comparison epsilons are tightly bounded relative to one substep. A
		# large epsilon is the reported silent-truncation bypass: it let a
		# one-substep config accept multi-substep travel and report COMMITTED.
		if not MotorBodyAdapter._finite(envelope_epsilon_m) or envelope_epsilon_m < 0.0:
			return false
		if (
			envelope_epsilon_m
			> minf(
				substep_max_length_m * MAX_ENVELOPE_EPSILON_FRACTION,
				MAX_ENVELOPE_EPSILON_M
			)
		):
			return false
		if not MotorBodyAdapter._finite(contact_stop_epsilon_m) or contact_stop_epsilon_m < 0.0:
			return false
		if contact_stop_epsilon_m > substep_max_length_m * MAX_CONTACT_STOP_EPSILON_FRACTION:
			return false
		if (
			not MotorBodyAdapter._finite(orientation_contact_tolerance_m)
			or orientation_contact_tolerance_m < 0.0
			or orientation_contact_tolerance_m > MAX_ORIENTATION_CONTACT_TOLERANCE_M
		):
			return false
		# The orientation probe is a real box reduced by twice the tolerance in
		# every dimension; it must remain a positive box.
		var smallest_hull_extent_m := minf(
			minf(hull_size_m.x, hull_size_m.y),
			hull_size_m.z
		)
		if orientation_contact_tolerance_m >= 0.5 * smallest_hull_extent_m:
			return false
		if (
			not MotorBodyAdapter._finite(wall_normal_max_up_alignment)
			or wall_normal_max_up_alignment < 0.0
			or wall_normal_max_up_alignment > 1.0
		):
			return false
		if not MotorBodyAdapter._finite(wall_restitution) or wall_restitution < 0.0 or wall_restitution > 1.0:
			return false
		if (
			not MotorBodyAdapter._finite(wall_tangential_keep)
			or wall_tangential_keep < 0.0
			or wall_tangential_keep > 1.0
		):
			return false
		if not MotorBodyAdapter._finite(support_max_correction_per_tick_m) \
				or support_max_correction_per_tick_m < 0.0 \
				or support_max_correction_per_tick_m > 0.25:
			return false
		if not MotorBodyAdapter._finite(support_gravity_m_s2) \
				or support_gravity_m_s2 < 0.0 or support_gravity_m_s2 > 30.0:
			return false
		if not MotorBodyAdapter._finite(support_max_fall_speed_m_s) \
				or support_max_fall_speed_m_s <= 0.0 or support_max_fall_speed_m_s > 100.0:
			return false
		return true


## Opt-in M1.4 support state for J24. Omit this argument entirely for the
## frozen flat-ground adapter contract. The context is caller-owned and is
## never mutated. `intended_airtime` suppresses attraction even when a probe
## sees a road; `air_velocity_world_m_s` is the tick-start vertical channel,
## integrated here exactly once and returned on every committed Result.
class SupportContext extends RefCounted:
	var intended_airtime := false
	var air_velocity_world_m_s := Vector3.ZERO
	var support_config: GroundSupportProbe.Config = null
	var recovery_ticks_used := 0
	var landing_recovery_max_ticks := 30
	var last_support_normal := SUPPORT_UP

	func is_valid() -> bool:
		if support_config == null or not support_config.is_valid():
			return false
		if recovery_ticks_used < 0 or recovery_ticks_used > landing_recovery_max_ticks:
			return false
		if landing_recovery_max_ticks < 1 or landing_recovery_max_ticks > 120:
			return false
		if not MotorBodyAdapter._finite_vector(air_velocity_world_m_s):
			return false
		if not MotorBodyAdapter._finite_vector(last_support_normal):
			return false
		return last_support_normal.length_squared() > 1e-12


## Result of one adapter step. All motion fields are world-space metres.
class Result extends RefCounted:
	var status: Status = Status.COMMITTED
	var rejection_reason := ""
	## Pure motor result for the accepted inputs. Null on refusal.
	var proposed_state: CarState = null
	## Motor state after the accepted contact response. Null on refusal.
	var committed_state: CarState = null
	## Motor-proposed road-plane displacement expressed in world axes.
	var proposed_motion_m := Vector3.ZERO
	## Sum of the nonmutating body-motion predictions actually used, world axes.
	var predicted_motion_m := Vector3.ZERO
	## Secondary diagnostic travel from `CharacterBody3D.test_move`, world axes.
	var test_move_predicted_motion_m := Vector3.ZERO
	## Sum of committed `move_and_collide()` travel, world axes.
	var accepted_motion_m := Vector3.ZERO
	## Commanded travel left unapplied at the end of the tick. Zero on a clean
	## open-ground tick. A nonzero value with `status == COMMITTED` means a
	## wall stopped the motion early; a nonzero value with
	## `REFUSED_MOTION_BOUND` means the bounded work cap refused the command.
	var remainder_m := 0.0
	## True when `remainder_m` is nonzero because a genuine contact stop ended
	## the sweep early (`status == COMMITTED`). False on a clean tick and on
	## refusal.
	var contact_limited_remainder := false
	## Worst per-substep distance between the predicted and committed endpoints.
	var prediction_commit_discrepancy_m := 0.0
	## Worst per-substep distance between the `test_move` and committed endpoints.
	var test_move_commit_discrepancy_m := 0.0
	## True when the proposed yaw was reduced so the installed hull would clear
	## wall-like geometry. The body basis and `committed_state.heading_rad`
	## always use the applied heading.
	var heading_constrained := false
	## True when any collision stopped a substep.
	var contact := false
	## True when a collision normal was classified as wall-like.
	var wall_contact := false
	## Authoritative wall-like normal used for the wall response: the
	## road-plane-projected normal most opposed to the proposed world velocity,
	## earliest on an exact tie. Zero when no wall-like contact occurred.
	## Deliberately independent of `contact_normal`, which reports the generic
	## first contact of the last colliding substep and can be a floor or
	## ceiling contact even when a later contact in the same result is a wall.
	var wall_contact_normal := Vector3.ZERO
	## Authoritative world-space contact point of the exact wall-like contact
	## whose normal won the response selection, metres. Zero unless
	## `has_wall_contact_point` is true. Populated only on a committed
	## wall-contact result whose winning candidate has a usable road-plane
	## projection and a finite point.
	var wall_contact_point := Vector3.ZERO
	## Explicit witness flag for `wall_contact_point`: true only on a committed
	## tick where the winning wall candidate supplied a valid point. False on
	## every refusal and on any tick without a qualifying wall witness, so a
	## caller can never mistake a zero default or a diagnostic point for an
	## authoritative contact.
	var has_wall_contact_point := false
	## Explicit validity flag for the wall-response witness below. True only on
	## a committed tick whose winning wall candidate supplied a valid point and
	## a usable contact-time body pose. False on every refusal, on a tick with
	## no wall-like contact, and whenever the winning candidate is unusable
	## (degenerate road-plane normal, nonfinite point, or an unavailable or
	## nonfinite collision-time transform). A consumer must gate on this flag
	## and must not read the three witness fields as meaningful without it.
	var has_wall_response_witness := false
	## Authoritative world velocity of the car immediately before the wall
	## response, m/s. Sampled after any yaw-constraint reprojection of the
	## proposal's longitudinal/lateral scalars into the applied heading and
	## immediately before `_apply_wall_response()`, so it carries no
	## rejected-yaw contribution. Zero unless `has_wall_response_witness`.
	var wall_pre_response_velocity_world_m_s := Vector3.ZERO
	## Authoritative world velocity of the car immediately after the wall
	## response, m/s. Equals `road_vector_to_world(committed_state
	## .velocity_m_s)` for planar velocities, because the committed road-plane
	## state stores no vertical component. Zero unless
	## `has_wall_response_witness`.
	var wall_post_response_velocity_world_m_s := Vector3.ZERO
	## Body pose at the selected wall collision, world axes. The basis is the
	## tick-start sweep basis, because the sweep advances the body with the
	## basis it started the tick with; the origin is the committed origin of
	## the substep whose collision reported the winning candidate. It is the
	## pose the body occupied when that contact was reported, before the tick's
	## yaw is finalized, and it is deliberately neither `committed_transform`
	## (the final tick pose, carrying the applied heading and the whole tick's
	## travel) nor `wall_contact_point` (a point on the wall). A future
	## `ImpactEvent` producer uses it to express the contact point in the car's
	## contact-time local frame. The identity default unless
	## `has_wall_response_witness`.
	var wall_contact_transform := Transform3D()
	var contact_normal := Vector3.ZERO
	var contact_point := Vector3.ZERO
	var substeps := 0
	var start_transform := Transform3D()
	var committed_transform := Transform3D()
	var motor_yaw_delta_rad := 0.0
	## M1.4 opt-in support telemetry. Defaults describe no support context.
	var support_enabled := false
	var grounded := false
	var intended_airtime := false
	## True when intended air ends over a legal support witness. `grounded`
	## stays false on that tick; clear `intended_airtime` next tick to bind it.
	var landed_this_tick := false
	var support_recovering := false
	var support_recovery_ticks := 0
	var support_normal := Vector3.ZERO
	var support_point := Vector3.ZERO
	var support_distance_m := 0.0
	var support_height_m := 0.0
	var support_collider_id := -1
	var support_rid := RID()
	var support_shape_index := -1
	var support_is_grounding_witness := false
	var support_probe: GroundSupportProbe.Result = null
	var support_correction_m := Vector3.ZERO
	var air_velocity_world_m_s := Vector3.ZERO
	var support_transform := Transform3D()


## Advance one logical 60 Hz tick for `body`.
##
## `state_in` is the committed road-plane state, `command` a normalized
## driver command and `tuning` valid motor tuning. `config` supplies the
## envelope and contact-response values. The body's `global_transform` at call
## time is the tick-start snapshot; it must already correspond to `state_in`
## under the flat-support mapping documented above (the adapter does not guess
## an offset between them).
##
## `surge_grant_m_s` is a finite non-negative per-tick forward-speed
## increment, forwarded verbatim to `ArcadeMotor.propose`. Its default 0.0 is
## a no-op, so omitting it reproduces the pre-surge result exactly.
##
## Returns a `Result`. Refusals (`REJECTED_INVALID_INPUT`,
## `REFUSED_MOTION_BOUND`) do not touch the body and do not mutate any input.
static func step(
	body: CharacterBody3D,
	hull_shape: BoxShape3D,
	state_in: CarState,
	command: DriverCommand,
	tuning: ArcadeMotor.MotorTuning,
	config: Config,
	dt: float = DT,
	drift_blend: float = 0.0,
	stability_factor: float = 1.0,
	surge_grant_m_s: float = 0.0,
	support: SupportContext = null
) -> Result:
	# ---- Validate everything before reading or writing the body. ----------
	var result := Result.new()
	if body == null or hull_shape == null or state_in == null or command == null \
			or tuning == null or config == null:
		return _reject(result, "null body/shape/state/command/tuning/config")
	if not config.is_valid():
		return _reject(result, "invalid motor-body config")
	if body.get_world_3d() == null:
		return _reject(result, "body is not inside a physics world")
	if not body.scale.is_equal_approx(Vector3.ONE):
		return _reject(result, "scaled body is outside the documented box-hull envelope")
	if not state_in.is_finite():
		return _reject(result, "nonfinite car state")
	if not command.is_normalized():
		return _reject(result, "unnormalized or nonfinite driver command")
	if not tuning.is_valid():
		return _reject(result, "invalid motor tuning")
	if not _finite(dt) or dt <= 0.0 or absf(dt - DT) > DT_TOLERANCE_S:
		return _reject(result, "dt is not the declared 60 Hz tick")
	if hull_shape.size.distance_to(config.hull_size_m) > HULL_MATCH_TOLERANCE_M:
		return _reject(result, "collision hull does not match the documented envelope")
	if support != null:
		if not support.is_valid():
			return _reject(result, "invalid support context")
		if support.support_config.hull_size_m.distance_to(config.hull_size_m) > HULL_MATCH_TOLERANCE_M:
			return _reject(result, "support probe hull does not match adapter hull")

	var start := body.global_transform
	result.start_transform = start
	var support_enabled := support != null
	result.support_enabled = support_enabled
	result.support_transform = start
	var support_up := SUPPORT_UP
	var support_probe: GroundSupportProbe.Result = null
	var sensed_distance := 0.0
	if support_enabled:
		result.intended_airtime = support.intended_airtime
		result.support_recovery_ticks = support.recovery_ticks_used
		# Sense from the bottom face, not the hull origin. The probe itself is
		# unchanged and nonmutating; five rays retain its fixed work budget.
		var sensor_frame := Transform3D(start.basis, start.origin - start.basis.y * (0.5 * config.hull_size_m.y - 0.001))
		support_probe = GroundSupportProbe.probe(body, hull_shape, support.support_config, sensor_frame)
		result.support_probe = support_probe
		if support_probe.status != GroundSupportProbe.Status.OK:
			return _reject(result, "support probe refused: " + support_probe.rejection_reason)
		result.grounded = support_probe.grounded and not support.intended_airtime
		result.support_normal = support_probe.support_normal
		result.support_point = support_probe.support_point
		result.support_distance_m = support_probe.support_distance_m
		result.support_height_m = support_probe.support_height_m
		result.support_collider_id = support_probe.support_collider_id
		result.support_rid = support_probe.support_rid
		result.support_shape_index = support_probe.support_shape_index
		result.support_is_grounding_witness = support_probe.support_is_grounding_witness
		sensed_distance = support_probe.support_distance_m
		if support_probe.grounded and support_probe.support_is_grounding_witness:
			support_up = support_probe.support_normal.normalized()
		elif not support.intended_airtime:
			result.support_recovering = true
			if support.recovery_ticks_used >= support.landing_recovery_max_ticks:
				result.status = Status.REFUSED_SUPPORT_RECOVERY
				result.rejection_reason = "support recovery tick budget exhausted"
				return result
			result.support_recovery_ticks += 1
			support_up = support.last_support_normal.normalized()
		else:
			support_up = support.last_support_normal.normalized()

	var proposal := ArcadeMotor.propose(
		state_in, command, tuning, dt, drift_blend, stability_factor,
		surge_grant_m_s
	)
	if proposal == null:
		return _reject(result, "pure motor refused the validated inputs")

	result.proposed_state = proposal.state
	result.proposed_motion_m = road_vector_to_world(proposal.displacement_m)
	if support_enabled:
		if support.intended_airtime or result.support_recovering:
			var next_air_velocity := support.air_velocity_world_m_s
			next_air_velocity.y = maxf(
				next_air_velocity.y - config.support_gravity_m_s2 * dt,
				-config.support_max_fall_speed_m_s
			)
			result.air_velocity_world_m_s = next_air_velocity
			# Vertical motion is a separate, explicit channel. The motor's chord
			# remains planar and no second horizontal integration is introduced.
			result.proposed_motion_m += next_air_velocity * dt
		else:
			result.proposed_motion_m -= support_up * result.proposed_motion_m.dot(support_up)
			result.air_velocity_world_m_s = support.air_velocity_world_m_s
		result.support_normal = support_up
	result.motor_yaw_delta_rad = proposal.yaw_delta_rad

	# Fail closed before any movement when the commanded chord cannot be applied
	# within the bounded substep work cap. The remainder is never dropped.
	var desired := result.proposed_motion_m
	if desired.length() > config.max_tick_travel_m() + config.envelope_epsilon_m:
		result.status = Status.REFUSED_MOTION_BOUND
		result.rejection_reason = (
			"proposed travel %.6f m exceeds envelope %.6f m"
			% [desired.length(), config.max_tick_travel_m()]
		)
		result.committed_state = state_in.copy()
		result.remainder_m = desired.length()
		return result

	# ---- Sweep and commit the tick. ----------------------------------------
	var sweep_basis := basis_from_support_heading(state_in.heading_rad, support_up)
	var simulated := Transform3D(sweep_basis, start.origin)
	var remaining := desired
	var accepted := Vector3.ZERO
	var predicted := Vector3.ZERO
	var test_predicted := Vector3.ZERO
	var worst_prediction_error := 0.0
	var worst_test_move_error := 0.0
	var hit := false
	var wall_hit := false
	var stopped_short := false
	var hit_normal := Vector3.ZERO
	var hit_point := Vector3.ZERO
	var wall_normals: Array = []
	## Reported `get_position(index)` of each collected wall candidate, parallel
	## to `wall_normals` across every collision index and substep.
	var wall_points: Array = []
	## Body pose at each collected wall candidate, parallel to `wall_normals`
	## and `wall_points` across every collision index and substep. It is the
	## pose the body occupied when that substep's collision was reported: the
	## sweep basis (the tick-start basis, since the sweep never rotates) at the
	## substep's committed origin. It is captured before the tick's yaw is
	## finalized, so it never carries the applied heading and never carries
	## travel accepted by later substeps.
	var wall_transforms: Array = []
	var substeps := 0

	while remaining.length() > MIN_SEGMENT_LENGTH_M and substeps < config.max_substeps:
		var segment_length: float = minf(remaining.length(), config.substep_max_length_m)
		var motion := remaining.normalized() * segment_length

		# Primary nonmutating body-motion prediction from the explicit
		# simulated transform. Margin 0 is deliberate: see Config.
		var safe_fraction := _cast_safe_fraction(body, hull_shape, simulated, motion, config)
		var predicted_segment := motion * safe_fraction
		# Secondary named diagnostic: CharacterBody3D.test_move. Its travel can
		# carry a depenetration/recovery offset near contacts; it is recorded,
		# not used to gate the commit.
		var test_travel := _test_move_travel(body, simulated, motion, config)

		# Single committed call for this accepted segment.
		var collision := body.move_and_collide(
			motion, false, config.commit_safe_margin_m, false, 8
		)
		var actual := motion
		if collision != null:
			actual = collision.get_travel()
			hit = true
			# Pose at this collision: the sweep basis at this substep's committed
			# origin. `simulated.origin` is still the substep start here, and the
			# sweep has not rotated, so this is the pose the body occupied when
			# the contact was reported. The tick's yaw is finalized only after the
			# sweep, so no candidate frame ever carries the applied heading.
			var collision_transform := Transform3D(simulated.basis, simulated.origin + actual)
			var collected := _collect_collision_contacts(collision, config, collision_transform)
			# Generic telemetry intentionally stays the first reported contact of
			# the last colliding substep. It is diagnostic and is not the wall
			# response input.
			hit_normal = collected["generic_normal"]
			hit_point = collected["generic_point"]
			if not collected["wall_normals"].is_empty():
				wall_hit = true
				wall_normals.append_array(collected["wall_normals"])
				wall_points.append_array(collected["wall_points"])
				wall_transforms.append_array(collected["wall_transforms"])

		var committed_end := simulated.origin + actual
		worst_prediction_error = maxf(
			worst_prediction_error,
			committed_end.distance_to(simulated.origin + predicted_segment)
		)
		worst_test_move_error = maxf(
			worst_test_move_error,
			committed_end.distance_to(simulated.origin + test_travel)
		)

		simulated.origin = committed_end
		accepted += actual
		predicted += predicted_segment
		test_predicted += test_travel
		remaining = desired - accepted
		substeps += 1
		if collision != null and actual.length() < segment_length - config.contact_stop_epsilon_m:
			stopped_short = true
			break

	# Defence in depth: any unapplied travel beyond the tight epsilon is a
	# refusal unless a genuine contact stop ended the sweep. A prior version
	# only checked this when no collision had occurred, so a small max_substeps
	# plus a large epsilon could report COMMITTED after one partial segment.
	if remaining.length() > config.envelope_epsilon_m and not stopped_short:
		body.global_transform = start
		result.status = Status.REFUSED_MOTION_BOUND
		result.rejection_reason = (
			"unapplied remainder %.6f m after %d substeps"
			% [remaining.length(), substeps]
		)
		result.committed_state = state_in.copy()
		result.remainder_m = remaining.length()
		return result

	# ---- Constrain the proposed yaw to the installed hull pose. -----------
	# The sweep above uses the tick-start basis, so a committed yaw can rotate
	# a long hull corner across a wall the translation never touched. Probe the
	# installed pose in the world with the body's own collision mask, excluding
	# the body RID. The probe is a real box hull reduced by twice the contact
	# tolerance, so touching contact and the pinned solver's penetration slop
	# do not count as an overlap.
	var final_origin := start.origin + accepted
	var proposed_heading := proposal.state.heading_rad
	var yaw_delta := proposed_heading - state_in.heading_rad
	var applied_heading := proposed_heading
	var heading_constrained := false
	# Every nonzero yaw probes the installed pose, however small. The former
	# skip below `0.5 * hull diagonal * |yaw| <= orientation tolerance` assumed
	# the tick-start pose already cleared the wall by that tolerance; nothing
	# established it, and a long hull corner can cross wall-like geometry with
	# far less centre-line rotation than the tolerance. A probe per nonzero-yaw
	# tick is cheap and keeps the installed-pose bound enforced. Exactly zero
	# yaw relies on the translation sweep's own prediction/commit.
	if absf(yaw_delta) > 0.0:
		var probe_shape := BoxShape3D.new()
		probe_shape.size = (
			hull_shape.size - Vector3.ONE * (2.0 * config.orientation_contact_tolerance_m)
		)
		if _hull_overlaps_at(
			body, probe_shape, final_origin, proposed_heading, support_up
		):
			if _hull_overlaps_at(
				body, probe_shape, final_origin, state_in.heading_rad, support_up
			):
				# Even the unrotated installed pose is across wall-like geometry;
				# no yaw fraction can fix that. Fail closed without moving inputs.
				body.global_transform = start
				result.status = Status.REFUSED_ORIENTATION
				result.rejection_reason = (
					"installed hull overlaps wall-like geometry at tick-start heading"
				)
				result.committed_state = null
				result.remainder_m = remaining.length()
				return result
			# Bounded bisection for the largest safe fraction of the proposed yaw.
			# A fixed probe count keeps the work independent of geometry.
			var safe_fraction := 0.0
			var blocked_fraction := 1.0
			for _index in range(MAX_HEADING_CONSTRAINT_PROBES):
				var mid := 0.5 * (safe_fraction + blocked_fraction)
				var candidate_heading := state_in.heading_rad + mid * yaw_delta
				if _hull_overlaps_at(
					body, probe_shape, final_origin, candidate_heading, support_up
				):
					blocked_fraction = mid
				else:
					safe_fraction = mid
			var constrained_heading := state_in.heading_rad + safe_fraction * yaw_delta
			if _hull_overlaps_at(
				body, probe_shape, final_origin, constrained_heading, support_up
			):
				# Contact is not monotonic in yaw; fall back to the verified
				# tick-start orientation rather than install a probe-overlapping hull.
				constrained_heading = state_in.heading_rad
			applied_heading = constrained_heading
			heading_constrained = constrained_heading != proposed_heading

	# ---- Commit the logical state from the accepted motion. ----------------
	var committed := proposal.state.copy()
	committed.position_m = state_in.position_m + world_vector_to_road(accepted)
	committed.heading_rad = applied_heading

	# Committed-velocity policy for a constrained yaw. The motor builds its
	# proposal velocity from longitudinal/lateral scalars in the fully proposed
	# nose frame. When the installed-orientation probe shortens the yaw,
	# publishing that velocity would retain the rejected rotation and can point
	# the car into the wall the hull never reached. Reproject the same two
	# scalars into the applied heading before any wall response. Both frames are
	# orthonormal, so the speed bound and the scalar components are preserved;
	# an unconstrained tick keeps the motor velocity untouched.
	var committed_velocity_road := proposal.state.velocity_m_s
	if heading_constrained:
		committed_velocity_road = _reproject_velocity_road(
			proposal.state.velocity_m_s, proposed_heading, applied_heading
		)

	var velocity_world := road_vector_to_world(committed_velocity_road)
	var authoritative_wall_normal := Vector3.ZERO
	var authoritative_wall_point := Vector3.ZERO
	var has_authoritative_wall_point := false
	var witness_pre_velocity := Vector3.ZERO
	var witness_post_velocity := Vector3.ZERO
	var witness_transform := Transform3D()
	var has_wall_response_witness := false
	if wall_hit:
		# The witness helper selects through the same index rule as the
		# response normal, so the published point is exactly the winning
		# candidate's own reported position and the published frame is exactly
		# the pose at that candidate's collision; neither is inferred from the
		# generic first contact or chosen as an independent nearest point.
		var selected_wall_contact := _select_wall_contact(
			wall_normals, wall_points, velocity_world, wall_transforms
		)
		authoritative_wall_normal = _select_wall_response_normal(
			wall_normals, velocity_world
		)
		# Pre sample: after the yaw-constraint reprojection above and immediately
		# before the response, so the only difference the post sample can carry is
		# the contact response itself.
		witness_pre_velocity = velocity_world
		velocity_world = _apply_wall_response(
			velocity_world, authoritative_wall_normal, config
		)
		witness_post_velocity = velocity_world
		if selected_wall_contact["valid"]:
			authoritative_wall_point = selected_wall_contact["point"]
			has_authoritative_wall_point = true
		# The response witness additionally requires a usable collision-time
		# frame. A degenerate normal, nonfinite point or unavailable/nonfinite
		# frame leaves the flag false and every witness field at its default, so
		# a consumer can never mistake a zero velocity or an identity pose for
		# an authoritative contact.
		if selected_wall_contact["valid"] and selected_wall_contact["frame_valid"]:
			witness_transform = selected_wall_contact["transform"]
			has_wall_response_witness = true
	committed.velocity_m_s = world_vector_to_road(velocity_world)

	var committed_transform := Transform3D(
		basis_from_support_heading(committed.heading_rad, support_up), start.origin + accepted
	)
	if support_enabled and result.grounded:
		# Bounded normal attraction only. Air never enters this branch.
		var correction_length := clampf(
			sensed_distance, -config.support_max_correction_per_tick_m,
			config.support_max_correction_per_tick_m
		)
		var correction := -support_up * correction_length
		if correction_length != 0.0:
			var correction_hit := body.move_and_collide(correction, false, 0.0, false, 8)
			if correction_hit != null:
				correction = correction_hit.get_travel()
			result.support_correction_m = correction
			committed_transform.origin += correction
	body.global_transform = committed_transform

	result.status = Status.COMMITTED
	result.committed_state = committed
	result.accepted_motion_m = accepted
	result.remainder_m = remaining.length()
	result.contact_limited_remainder = (
		stopped_short and remaining.length() > config.envelope_epsilon_m
	)
	result.predicted_motion_m = predicted
	result.test_move_predicted_motion_m = test_predicted
	result.prediction_commit_discrepancy_m = worst_prediction_error
	result.test_move_commit_discrepancy_m = worst_test_move_error
	result.heading_constrained = heading_constrained
	result.contact = hit
	result.wall_contact = wall_hit
	result.wall_contact_normal = authoritative_wall_normal
	result.wall_contact_point = authoritative_wall_point
	result.has_wall_contact_point = has_authoritative_wall_point
	result.has_wall_response_witness = has_wall_response_witness
	if has_wall_response_witness:
		result.wall_pre_response_velocity_world_m_s = witness_pre_velocity
		result.wall_post_response_velocity_world_m_s = witness_post_velocity
		result.wall_contact_transform = witness_transform
	result.contact_normal = hit_normal
	result.contact_point = hit_point
	if support_enabled:
		result.landed_this_tick = support.intended_airtime and support_probe.grounded
		result.support_transform = committed_transform
	result.substeps = substeps
	result.committed_transform = committed_transform
	return result


## World displacement of a road-plane free vector (fixed axis mapping).
static func road_vector_to_world(road: Vector2) -> Vector3:
	return Vector3(road.x, 0.0, -road.y)


## Road-plane free vector from a world vector (fixed axis mapping, no heading).
static func world_vector_to_road(world: Vector3) -> Vector2:
	return Vector2(world.x, -world.z)

## Reproject a road-plane velocity from `proposed_heading_rad` into
## `applied_heading_rad` by preserving its longitudinal and lateral scalar
## components. Used when the installed-orientation probe constrains the yaw:
## the motor constructs its proposal velocity in the proposed nose frame, so
## committing it unchanged would publish the rejected rotation. The two frames
## are orthonormal, so both scalar components and the speed magnitude survive
## (up to rounding). Equal headings return the input vector unchanged.
static func _reproject_velocity_road(
	velocity_road: Vector2,
	proposed_heading_rad: float,
	applied_heading_rad: float
) -> Vector2:
	var proposed_forward := Vector2(
		sin(proposed_heading_rad), cos(proposed_heading_rad)
	)
	var proposed_right := Vector2(proposed_forward.y, -proposed_forward.x)
	var longitudinal_speed := velocity_road.dot(proposed_forward)
	var lateral_speed := velocity_road.dot(proposed_right)
	var applied_forward := Vector2(
		sin(applied_heading_rad), cos(applied_heading_rad)
	)
	var applied_right := Vector2(applied_forward.y, -applied_forward.x)
	return applied_forward * longitudinal_speed + applied_right * lateral_speed


## Nose forward direction in world space for a road-plane heading.
static func nose_forward_world(heading_rad: float) -> Vector3:
	return Vector3(sin(heading_rad), 0.0, -cos(heading_rad))


## Nose right direction in world space for a road-plane heading.
static func nose_right_world(heading_rad: float) -> Vector3:
	return Vector3(cos(heading_rad), 0.0, sin(heading_rad))


## Body basis for a road-plane heading on a bounded support plane.
## Visual suspension remains separate from this collision-hull attitude.
static func basis_from_support_heading(heading_rad: float, support_up: Vector3 = SUPPORT_UP) -> Basis:
	if support_up == Vector3.ZERO:
		support_up = SUPPORT_UP
	var up := support_up.normalized()
	var right := nose_right_world(heading_rad)
	right -= up * right.dot(up)
	if right.length_squared() < 1e-12:
		right = Vector3.RIGHT
		right -= up * right.dot(up)
	right = right.normalized()
	var back := -nose_forward_world(heading_rad)
	back -= up * back.dot(up)
	if back.length_squared() < 1e-12:
		return Basis()
	back = back.normalized()
	up = back.cross(right).normalized()
	return Basis(right, up, back)


## Body basis for a road-plane heading on the flat +Y support plane.
static func basis_from_heading(heading_rad: float) -> Basis:
	var right := nose_right_world(heading_rad)
	var back := -nose_forward_world(heading_rad)
	return Basis(right, SUPPORT_UP, back)


## Nonmutating shape-motion prediction: fraction of `motion` reachable from
## `from` before contact. The query uses the body's actual `collision_mask`
## and excludes the body RID, so it tests exactly the collision set the
## committed `move_and_collide()` call uses. Zero margin reproduces the
## committed travel measured on the pinned Jolt build; a nonzero margin stops
## the prediction early.
static func _cast_safe_fraction(
	body: CharacterBody3D,
	hull_shape: BoxShape3D,
	from: Transform3D,
	motion: Vector3,
	config: Config
) -> float:
	var space := body.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = hull_shape
	query.transform = from
	query.motion = motion
	query.margin = config.sweep_margin_m
	query.collision_mask = body.collision_mask
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = [body.get_rid()]
	var fractions: Array = space.cast_motion(query)
	if fractions.is_empty():
		return 1.0
	return clampf(float(fractions[0]), 0.0, 1.0)


## Nonmutating world check for one installed hull pose. Uses the body's
## actual collision mask, excludes the body RID, and tests a real box hull
## reduced by the configured contact tolerance, so ordinary grounded contact
## and the pinned solver's penetration slop do not read as a wall overlap.
## Returns true when geometry still intersects the reduced hull.
static func _hull_overlaps_at(
	body: CharacterBody3D,
	probe_shape: BoxShape3D,
	origin: Vector3,
	heading_rad: float,
	support_up: Vector3 = SUPPORT_UP
) -> bool:
	var space := body.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe_shape
	query.transform = Transform3D(basis_from_support_heading(heading_rad, support_up), origin)
	query.margin = 0.0
	query.collision_mask = body.collision_mask
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = [body.get_rid()]
	return not space.intersect_shape(query).is_empty()

## Secondary nonmutating prediction using the named CharacterBody3D query.
## Returns the travel vector it reports (the full segment when it reports no
## collision).
static func _test_move_travel(
	body: CharacterBody3D,
	from: Transform3D,
	motion: Vector3,
	config: Config
) -> Vector3:
	var collision := KinematicCollision3D.new()
	var hit := body.test_move(from, motion, collision, config.sweep_margin_m, false, 8)
	if not hit:
		return motion
	return collision.get_travel()


## Collect one collision result for the tick's contact accounting. The
## parameter is an untyped collision-like object: production passes the real
## `KinematicCollision3D`, while the laboratory can pass a deterministic
## fixture exposing the same `get_collision_count()`, `get_normal(index)`
## and `get_position(index)` methods.
##
## `collision_transform` is the body pose at this collision, or null when no
## contact-time frame is available (a caller that does not track one). Every
## retained wall candidate carries it in `wall_transforms`, parallel to
## `wall_normals` and `wall_points`; the array stays empty when no frame was
## supplied, which the witness selection reports as an unavailable frame
## rather than silently substituting an identity pose.
##
## Generic telemetry stays the first reported contact of this result. Every
## reported normal is inspected, so a wall-like contact listed after a
## floor-like contact is still returned for the authoritative selection
## instead of being hidden by collection order. Each retained wall candidate
## carries its own `get_position(index)` in `wall_points`, parallel to
## `wall_normals`; generic point telemetry never substitutes for it.
@warning_ignore("unsafe_method_access")
static func _collect_collision_contacts(
	collision,
	config: Config,
	collision_transform = null
) -> Dictionary:
	var contacts := {
		"generic_normal": Vector3.ZERO,
		"generic_point": Vector3.ZERO,
		"wall_normals": [] as Array,
		"wall_points": [] as Array,
		"wall_transforms": [] as Array,
	}
	if collision == null:
		return contacts
	contacts["generic_normal"] = collision.get_normal()
	contacts["generic_point"] = collision.get_position()
	for index in range(collision.get_collision_count()):
		var normal: Vector3 = collision.get_normal(index)
		if absf(normal.normalized().dot(SUPPORT_UP)) \
				<= config.wall_normal_max_up_alignment:
			contacts["wall_normals"].append(normal)
			contacts["wall_points"].append(collision.get_position(index))
			if collision_transform != null:
				contacts["wall_transforms"].append(collision_transform)
	return contacts

## Index of the deterministic winner among the wall-like contact normals
## collected in one tick. The road-plane-projected normal most opposed to
## `velocity_world` (smallest dot product) wins, because it is the wall that
## most directly opposes the commanded planar motion; the earliest contact
## wins an exact tie. Returns -1 for an empty candidate list.
static func _select_wall_response_index(
	normals: Array,
	velocity_world: Vector3
) -> int:
	var best_index := -1
	var best_opposition := 0.0
	for index in range(normals.size()):
		var candidate: Vector3 = normals[index]
		var opposition := _road_plane_unit_normal(candidate).dot(velocity_world)
		if best_index < 0 or opposition < best_opposition:
			best_index = index
			best_opposition = opposition
	return best_index

## Deterministic choice among the wall-like contact normals collected in one
## tick. The road-plane-projected normal most opposed to `velocity_world`
## (smallest dot product) is authoritative; the earliest contact wins an exact
## tie. Candidates are compared by their normalized road-plane projections,
## while the stored candidate is returned unchanged.
static func _select_wall_response_normal(
	normals: Array,
	velocity_world: Vector3
) -> Vector3:
	var index := _select_wall_response_index(normals, velocity_world)
	if index < 0:
		return Vector3.ZERO
	return normals[index]

## Authoritative wall contact witness bound to the winning normal selection.
## Returns `{normal, point, transform, valid, frame_valid}` for the candidate
## at the same index `_select_wall_response_index` chooses; `point` is that
## candidate's own reported `get_position(index)`, never the generic
## first-contact point and never an independently chosen nearest point.
## `valid` requires at least one candidate, a nonzero road-plane projection
## and a finite point, so a degenerate normal or nonfinite telemetry cannot
## claim a wrong authoritative wall witness.
##
## `transforms` is the optional parallel array of contact-time body poses.
## `frame_valid` is true only when a transform exists at the selected index
## and is finite and non-degenerate; a short or empty array means no frame was
## collected for that candidate and yields `frame_valid` false with the
## identity default transform, so an unavailable frame can never be mistaken
## for a real pose.
static func _select_wall_contact(
	normals: Array,
	points: Array,
	velocity_world: Vector3,
	transforms: Array = []
) -> Dictionary:
	var chosen := {
		"normal": Vector3.ZERO,
		"point": Vector3.ZERO,
		"transform": Transform3D(),
		"valid": false,
		"frame_valid": false,
	}
	var index := _select_wall_response_index(normals, velocity_world)
	if index < 0 or index >= points.size():
		return chosen
	var normal: Vector3 = normals[index]
	if _road_plane_unit_normal(normal) == Vector3.ZERO:
		return chosen
	var point: Vector3 = points[index]
	if not _finite_vector(point):
		return chosen
	chosen["normal"] = normal
	chosen["point"] = point
	chosen["valid"] = true
	if index < transforms.size():
		var candidate_transform: Transform3D = transforms[index]
		if _finite_transform(candidate_transform):
			chosen["transform"] = candidate_transform
			chosen["frame_valid"] = true
	return chosen

## True when `transform` has a finite origin and a finite, non-degenerate
## basis. Used to reject an unavailable or corrupted contact-time frame
## before it can be published as an authoritative body pose.
static func _finite_transform(transform: Transform3D) -> bool:
	if not _finite_vector(transform.origin):
		return false
	var pose_basis := transform.basis
	if not _finite_vector(pose_basis.x):
		return false
	if not _finite_vector(pose_basis.y):
		return false
	if not _finite_vector(pose_basis.z):
		return false
	var determinant: float = pose_basis.determinant()
	return _finite(determinant) and absf(determinant) > 1e-6

## Normalized road-plane (horizontal) projection of a contact normal. Returns
## zero when the projection is too short to define a direction, so callers can
## guard the degenerate case instead of dividing by zero.
static func _road_plane_unit_normal(normal: Vector3) -> Vector3:
	var projected := Vector3(normal.x, 0.0, normal.z)
	var length_sq := projected.length_squared()
	if length_sq < MIN_WALL_NORMAL_PROJECTION_SQ:
		return Vector3.ZERO
	return projected / sqrt(length_sq)

## Bounded wall response: remove the inward component along the normalized
## road-plane projection of `normal` (with the configured capped restitution)
## and retain at most the configured fraction of the tangential component. It
## never adds speed and never reverses the normal component past zero at
## restitution 0. A normal with no usable road-plane projection is guarded and
## returns the velocity unchanged.
static func _apply_wall_response(
	velocity_world: Vector3,
	normal: Vector3,
	config: Config
) -> Vector3:
	var unit_normal := _road_plane_unit_normal(normal)
	if unit_normal == Vector3.ZERO:
		return velocity_world
	var normal_speed := velocity_world.dot(unit_normal)
	if normal_speed >= 0.0:
		return velocity_world
	var restitution := clampf(config.wall_restitution, 0.0, 1.0)
	var corrected := velocity_world - unit_normal * normal_speed * (1.0 + restitution)
	var corrected_normal_speed := corrected.dot(unit_normal)
	var tangent := corrected - unit_normal * corrected_normal_speed
	var keep := clampf(config.wall_tangential_keep, 0.0, 1.0)
	return unit_normal * corrected_normal_speed + tangent * keep


static func _reject(result: Result, reason: String) -> Result:
	result.status = Status.REJECTED_INVALID_INPUT
	result.rejection_reason = reason
	result.committed_state = null
	return result


static func _finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)

static func _finite_vector(value: Vector3) -> bool:
	return _finite(value.x) and _finite(value.y) and _finite(value.z)


static func _finite_vector3_positive(value: Vector3) -> bool:
	return (
		_finite(value.x) and value.x > 0.0
		and _finite(value.y) and value.y > 0.0
		and _finite(value.z) and value.z > 0.0
	)
