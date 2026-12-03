class_name CarCarImpactProducer
extends RefCounted
## Pure, bounded producer that turns one committed car-car contact witness
## into the two complementary `ImpactEvent` records of the physical contact
## (M1.8 car-car impact publication slice).
##
## The producer owns no clock, physics query, scene node, ledger or identity
## allocation. A coordinator supplies the committed witness and the caller-owned
## identities; the producer rebuilds every physical field from the witness and
## never invents, renumbers or reuses an identity. `produce()` mutates no
## simulation state, no ledger and no witness field. `publish()` only forwards
## already-built events to `ImpactEvent.Ledger`; it never re-reads the witness.
##
## Identity is per (physical contact, primary car) perspective, so one witness
## builds exactly two records: (primary A, other B) and (primary B, other A).
## Each gets its own caller-supplied `event_id`; both share the caller-supplied
## `contact_id`. The producer refuses an empty contact ID, equal event IDs and
## a self-contact instead of letting one car's record displace the other's.
##
## Witness shape and sign conventions
##
##   * `car_a` / `car_b` are the committed post-response `CarState` records of
##     the two participants at the tick of commitment. They must be finite and
##     grounded, and their planar velocities are the authority for the published
##     post-contact world velocities.
##   * `frame_a` / `frame_b` are the participants' committed world frames at the
##     tick of commitment. Each perspective expresses the shared world contact
##     point in its own primary frame (`frame.affine_inverse() * point`), which
##     is what `ImpactEvent.contact_point_local_m` requires. A `CarState` alone
##     cannot supply this frame because it carries no vertical origin.
##   * `contact_normal_world_m` is the road-plane response direction applied to
##     car A, pointing from B into A. Record A publishes its normalized
##     road-plane projection unchanged; record B publishes the negation, which
##     is the response direction applied to B. A witness whose normal points
##     the other way therefore produces opposite records; the producer never
##     guesses an orientation it was not given.
##   * `pre_response_velocity_*` and `post_contact_velocity_*` are the world
##     velocity samples immediately before and after each participant's contact
##     response. Per-record severity is
##     `ImpactEvent.stable_norm(pre - post)`, the magnitude across the response
##     itself, never a relative speed between the cars, a motor acceleration
##     delta or a presentation speed. The post sample must equal the committed
##     planar velocity mapped through `MotorBodyAdapter.road_vector_to_world`
##     bit-exactly, because the committed state is the authority.
##   * `imparted_motion_*` is each participant's authoritative contact-induced
##     displacement during the response. The producer rebuilds it from the
##     witness and never substitutes sweep travel, pose deltas or a constant.
##   * `hull_size_*_m` are the participants' collision hull envelopes, used only
##     to classify the local contact point against each primary hull.
##
## Region is classified from the local point in the primary's own frame against
## half the hull extents (local -Z forward, +X right), comparing normalized
## lateral and longitudinal distances. An exact tie resolves to FRONT/REAR,
## deterministically. The wall producer additionally lets a collision-time
## response normal resolve near-corner contacts inside a pinned measured band;
## that band is calibrated for wall geometry and is deliberately NOT reused
## here, because no pinned car-car measurement establishes it for this seam.
##
## Fail-closed rules (stable reasons, checked before any output exists):
##
##   * witness, both states, both frames, hull sizes, contact point, normal,
##     pre/post velocities and imparted motions must be present and finite;
##     both states must be grounded and both frames non-degenerate;
##   * the normal must have a usable road-plane projection;
##   * each post-contact velocity must equal the committed planar velocity
##     mapping exactly, including one-bit disagreements;
##   * caller identities must be nonempty, the two event IDs distinct, the shared
##     contact ID nonempty, the tick nonnegative, and the two perspectives must
##     not be the same car (equal semantic IDs or the same state object);
##   * severity must stay finite after the scaled norm.
##
## A refusal returns no events at all: the two records are built locally and
## published only after both succeed, so one invalid perspective can never leak
## a lone record. The builder is called with `source_committed = true` only
## after every authoritative check passes. This module makes no M1.8 acceptance
## claim. Synthetic witnesses prove the publication contract. The separate
## `JoltPairedContactLab` in `src/laboratory/two_car_lab.gd` supplies bounded
## real-Jolt swept-collision witnesses for paired-contact validation; that
## laboratory does not prove a mutual-impulse resolver or whole-race integration.

## Minimum absolute basis determinant for a committed contact frame. The
## laboratory frames are orthonormal; this rejects a collapsed or degenerate
## transform before `affine_inverse()`.
const MIN_CONTACT_FRAME_DETERMINANT := 1e-6
## Smallest usable road-plane projection length of the contact normal. Mirrors
## the wall producer's degenerate-normal guard so a producer cannot promote a
## contact whose planar response direction is undefined.
const MIN_ROAD_PLANE_NORMAL_LENGTH := 1e-6

## One committed car-car contact witness. All fields are supplied by the
## multi-car coordinator/resolver; the producer validates and rebuilds, and
## writes none of them.
class Witness extends RefCounted:
	## Committed post-response road-plane state of participant A.
	var car_a: CarState = null
	## Committed post-response road-plane state of participant B.
	var car_b: CarState = null
	## Committed world frame of A at the tick of commitment.
	var frame_a := Transform3D()
	## Committed world frame of B at the tick of commitment.
	var frame_b := Transform3D()
	## Collision hull envelope of A (width X, height Y, length Z), metres.
	var hull_size_a_m := Vector3.ZERO
	## Collision hull envelope of B (width X, height Y, length Z), metres.
	var hull_size_b_m := Vector3.ZERO
	## Authoritative physical contact point, world axes, metres.
	var contact_point_world_m := Vector3.ZERO
	## Road-plane response direction applied to A, pointing from B into A.
	## Need not be unit; its road-plane projection is normalized on publish.
	var contact_normal_world_m := Vector3.ZERO
	## World velocity of A immediately before its contact response, m/s.
	var pre_response_velocity_a_world_m_s := Vector3.ZERO
	## World velocity of B immediately before its contact response, m/s.
	var pre_response_velocity_b_world_m_s := Vector3.ZERO
	## Committed world velocity of A after its contact response, m/s. Must
	## equal `road_vector_to_world(car_a.velocity_m_s)` exactly.
	var post_contact_velocity_a_world_m_s := Vector3.ZERO
	## Committed world velocity of B after its contact response, m/s. Must
	## equal `road_vector_to_world(car_b.velocity_m_s)` exactly.
	var post_contact_velocity_b_world_m_s := Vector3.ZERO
	## Contact-induced displacement of A during the response, world metres.
	var imparted_motion_a_m := Vector3.ZERO
	## Contact-induced displacement of B during the response, world metres.
	var imparted_motion_b_m := Vector3.ZERO


## Outcome of `produce()`. `events` holds exactly the two complementary
## records `[primary A, primary B]` on success; on refusal it is empty, `reason`
## is a stable non-empty string, and no ledger or simulation state was touched.
class BuildOutcome extends RefCounted:
	var events: Array[ImpactEvent] = []
	var reason := ""

	func is_ok() -> bool:
		return not events.is_empty()

	func is_refused() -> bool:
		return events.is_empty()


## Build both complementary impact records for one committed witness, or refuse.
##
## `event_id_a` / `event_id_b` are the distinct per-perspective event IDs;
## `contact_id` is the shared physical-contact link; `tick_index` is the logical
## commit tick. Refusal reasons are deterministic for a given input. The two
## records are built locally and returned together, so a failure produces no
## partial publication surface.
static func produce(
	witness: CarCarImpactProducer.Witness,
	car_id_a: String,
	car_id_b: String,
	event_id_a: String,
	event_id_b: String,
	contact_id: String,
	tick_index: int
) -> CarCarImpactProducer.BuildOutcome:
	var outcome := BuildOutcome.new()
	if witness == null:
		return _refuse(outcome, "null car-car witness")
	if car_id_a.is_empty():
		return _refuse(outcome, "empty primary car id a")
	if car_id_b.is_empty():
		return _refuse(outcome, "empty primary car id b")
	if car_id_a == car_id_b:
		return _refuse(outcome, "self-contact: identical car id")
	if event_id_a.is_empty():
		return _refuse(outcome, "empty event id a")
	if event_id_b.is_empty():
		return _refuse(outcome, "empty event id b")
	if event_id_a == event_id_b:
		return _refuse(outcome, "duplicate event id across perspectives")
	if contact_id.is_empty():
		return _refuse(outcome, "empty contact id")
	if tick_index < 0:
		return _refuse(outcome, "negative tick index")

	if witness.car_a == null:
		return _refuse(outcome, "missing committed state a")
	if witness.car_b == null:
		return _refuse(outcome, "missing committed state b")
	if witness.car_a == witness.car_b:
		return _refuse(outcome, "self-contact: identical committed state")
	if not witness.car_a.is_finite():
		return _refuse(outcome, "nonfinite committed state a")
	if not witness.car_b.is_finite():
		return _refuse(outcome, "nonfinite committed state b")
	if not witness.car_a.grounded:
		return _refuse(outcome, "committed state a is not grounded")
	if not witness.car_b.grounded:
		return _refuse(outcome, "committed state b is not grounded")

	if not _positive_finite_vector(witness.hull_size_a_m):
		return _refuse(outcome, "invalid hull size a")
	if not _positive_finite_vector(witness.hull_size_b_m):
		return _refuse(outcome, "invalid hull size b")

	if not _finite_transform(witness.frame_a):
		return _refuse(outcome, "nonfinite or degenerate contact frame a")
	if not _finite_transform(witness.frame_b):
		return _refuse(outcome, "nonfinite or degenerate contact frame b")

	if not _finite_vector(witness.contact_point_world_m):
		return _refuse(outcome, "nonfinite contact point")
	if not _finite_vector(witness.contact_normal_world_m):
		return _refuse(outcome, "nonfinite contact normal")
	var contact_normal := _normalized_road_plane_normal(
		witness.contact_normal_world_m
	)
	if contact_normal == Vector3.ZERO:
		return _refuse(
			outcome, "degenerate contact normal road-plane projection"
		)

	var post_a := witness.post_contact_velocity_a_world_m_s
	var post_b := witness.post_contact_velocity_b_world_m_s
	if not _finite_vector(post_a):
		return _refuse(outcome, "nonfinite post-contact velocity a")
	if not _finite_vector(post_b):
		return _refuse(outcome, "nonfinite post-contact velocity b")
	var committed_a := MotorBodyAdapter.road_vector_to_world(
		witness.car_a.velocity_m_s
	)
	var committed_b := MotorBodyAdapter.road_vector_to_world(
		witness.car_b.velocity_m_s
	)
	if not _finite_vector(committed_a):
		return _refuse(outcome, "nonfinite committed planar velocity a")
	if not _finite_vector(committed_b):
		return _refuse(outcome, "nonfinite committed planar velocity b")
	if post_a != committed_a:
		return _refuse(
			outcome, "post-contact velocity a disagrees with committed state"
		)
	if post_b != committed_b:
		return _refuse(
			outcome, "post-contact velocity b disagrees with committed state"
		)

	var pre_a := witness.pre_response_velocity_a_world_m_s
	var pre_b := witness.pre_response_velocity_b_world_m_s
	if not _finite_vector(pre_a):
		return _refuse(outcome, "nonfinite pre-response velocity a")
	if not _finite_vector(pre_b):
		return _refuse(outcome, "nonfinite pre-response velocity b")
	var imparted_a := witness.imparted_motion_a_m
	var imparted_b := witness.imparted_motion_b_m
	if not _finite_vector(imparted_a):
		return _refuse(outcome, "nonfinite imparted motion a")
	if not _finite_vector(imparted_b):
		return _refuse(outcome, "nonfinite imparted motion b")

	var severity_a := ImpactEvent.stable_norm(pre_a - post_a)
	if not is_finite(severity_a):
		return _refuse(outcome, "nonfinite severity a")
	var severity_b := ImpactEvent.stable_norm(pre_b - post_b)
	if not is_finite(severity_b):
		return _refuse(outcome, "nonfinite severity b")

	var local_a: Vector3 = (
		witness.frame_a.affine_inverse() * witness.contact_point_world_m
	)
	if not _finite_vector(local_a):
		return _refuse(outcome, "nonfinite local contact point a")
	var local_b: Vector3 = (
		witness.frame_b.affine_inverse() * witness.contact_point_world_m
	)
	if not _finite_vector(local_b):
		return _refuse(outcome, "nonfinite local contact point b")

	var build_a := _build_perspective(
		event_id_a, tick_index, car_id_a, car_id_b, contact_id,
		witness.contact_point_world_m, local_a, contact_normal, severity_a,
		post_a, imparted_a, _classify_region(local_a, witness.hull_size_a_m)
	)
	if build_a.event == null:
		return _refuse(outcome, build_a.reason)
	# B's response direction is the opposite of A's, so its record describes the
	# same physical contact from the other side without inventing a normal.
	var build_b := _build_perspective(
		event_id_b, tick_index, car_id_b, car_id_a, contact_id,
		witness.contact_point_world_m, local_b, -contact_normal, severity_b,
		post_b, imparted_b, _classify_region(local_b, witness.hull_size_b_m)
	)
	if build_b.event == null:
		return _refuse(outcome, build_b.reason)

	outcome.events.append(build_a.event)
	outcome.events.append(build_b.event)
	return outcome


## Forward already-built events to the ledger. The producer does not build,
## validate or mutate an event here, and the witness is not read at all. A null
## ledger refuses each event locally instead of crashing; a real ledger applies
## its own validation, duplicate-perspective, capacity and window rules.
static func publish(
	events: Array[ImpactEvent], ledger: ImpactEvent.Ledger
) -> Array[ImpactEvent.Ledger.PublishOutcome]:
	var outcomes: Array[ImpactEvent.Ledger.PublishOutcome] = []
	if ledger == null:
		for _event in events:
			var outcome := ImpactEvent.Ledger.PublishOutcome.new()
			outcome.reason = "null ledger"
			outcomes.append(outcome)
		return outcomes
	for event in events:
		outcomes.append(ledger.publish(event))
	return outcomes


## Private result of one perspective build. A null `event` carries the stable
## `ImpactEvent.Builder` rejection reason.
class PerspectiveBuild extends RefCounted:
	var event: ImpactEvent = null
	var reason := ""


static func _build_perspective(
	event_id: String,
	tick_index: int,
	primary_car_id: String,
	other_car_id: String,
	contact_id: String,
	contact_point_world_m: Vector3,
	contact_point_local_m: Vector3,
	contact_normal_world_m: Vector3,
	severity_m_s: float,
	post_contact_velocity_world_m_s: Vector3,
	imparted_motion_m: Vector3,
	region: ImpactEvent.ContactRegion
) -> CarCarImpactProducer.PerspectiveBuild:
	var built := PerspectiveBuild.new()
	var builder := ImpactEvent.Builder.new()
	builder.event_id = event_id
	builder.tick_index = tick_index
	builder.primary_car_id = primary_car_id
	builder.other_car_id = other_car_id
	builder.contact_id = contact_id
	builder.contact_point_world_m = contact_point_world_m
	builder.contact_point_local_m = contact_point_local_m
	builder.contact_normal_world_m = contact_normal_world_m
	builder.severity_m_s = severity_m_s
	builder.post_contact_velocity_world_m_s = post_contact_velocity_world_m_s
	builder.imparted_motion_m = imparted_motion_m
	builder.region = region
	builder.normal_mode = ImpactEvent.NormalMode.PRESERVE
	builder.source_committed = true
	var event := builder.build()
	if event == null:
		built.reason = builder.rejection_reason
		return built
	built.event = event
	return built


## Unit normal of the road-plane projection of `normal`, or zero when the
## projection is nonfinite or shorter than `MIN_ROAD_PLANE_NORMAL_LENGTH`.
## Uses `ImpactEvent.stable_norm` and scalar quotients so a large finite normal
## cannot overflow into a zero direction.
static func _normalized_road_plane_normal(normal: Vector3) -> Vector3:
	var projected := Vector3(normal.x, 0.0, normal.z)
	if not _finite_vector(projected):
		return Vector3.ZERO
	if projected.length_squared() < (
		MIN_ROAD_PLANE_NORMAL_LENGTH * MIN_ROAD_PLANE_NORMAL_LENGTH
	):
		return Vector3.ZERO
	var length := ImpactEvent.stable_norm(projected)
	if not is_finite(length) or length <= 0.0:
		return Vector3.ZERO
	return Vector3(
		projected.x / length,
		0.0,
		projected.z / length
	)


## FRONT/REAR/LEFT/RIGHT from a local contact point against half the hull
## extents. Local -Z is forward and +X is right. Coordinates are normalized by
## their own half extent; an exact tie resolves to FRONT/REAR deterministically.
static func _classify_region(
	local_point: Vector3,
	hull_size_m: Vector3
) -> ImpactEvent.ContactRegion:
	var half_extents := hull_size_m * 0.5
	var lateral := absf(local_point.x) / half_extents.x
	var longitudinal := absf(local_point.z) / half_extents.z
	if longitudinal >= lateral:
		return (
			ImpactEvent.ContactRegion.FRONT
			if local_point.z < 0.0
			else ImpactEvent.ContactRegion.REAR
		)
	return (
		ImpactEvent.ContactRegion.RIGHT
		if local_point.x > 0.0
		else ImpactEvent.ContactRegion.LEFT
	)


## True when the transform has a finite origin and a finite basis whose
## determinant is safely away from zero, so `affine_inverse()` cannot produce a
## nonfinite or collapsed local point.
static func _finite_transform(transform: Transform3D) -> bool:
	if not _finite_vector(transform.origin):
		return false
	var basis := transform.basis
	if not _finite_vector(basis.x) or not _finite_vector(basis.y) \
			or not _finite_vector(basis.z):
		return false
	var determinant := basis.determinant()
	return (
		is_finite(determinant)
		and absf(determinant) > MIN_CONTACT_FRAME_DETERMINANT
	)


static func _positive_finite_vector(value: Vector3) -> bool:
	return (
		is_finite(value.x) and value.x > 0.0
		and is_finite(value.y) and value.y > 0.0
		and is_finite(value.z) and value.z > 0.0
	)


static func _finite_vector(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)


static func _refuse(
	outcome: BuildOutcome, reason: String
) -> BuildOutcome:
	outcome.events.clear()
	outcome.reason = reason
	return outcome
