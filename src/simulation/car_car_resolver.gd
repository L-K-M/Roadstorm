class_name CarCarResolver
extends RefCounted
## Coordinated, backend-agnostic car-car contact resolver for one 60 Hz tick
## (docs/TECHNICAL_DESIGN.md "Movement and contacts"; M1.8/M4.4 laboratory
## slice, job J23).
##
## The resolver owns no clock, scene node, physics body or ledger. A race
## coordinator calls `resolve()` once per tick after it has integrated every
## car's proposed world-constrained trajectory and before it commits final
## movement. The resolver returns accepted displacements, post-contact
## velocities, the contact list and saturation diagnostics; the coordinator
## commits them, owns contact epochs/identities and publishes events through
## the existing `CarCarImpactProducer`. Static-world access goes through the
## injected `WorldProbe`, so a Jolt backend (shape casts) and a kinematic
## backend (analytic route barriers) can both adopt it unchanged.
##
## Tick contract (in this order):
##
##   1. Shared tick-start snapshot. Every pair is evaluated from the same
##      caller-supplied start poses and proposed displacements. No car is moved
##      against a rival's already-updated pose, and inputs are never mutated.
##   2. Relative swept hull motion. Each enabled pair is tested with an exact
##      separating-axis sweep of B's displacement relative to A's, using the
##      tick-start headings (the convention `MotorBodyAdapter` uses for its
##      translation sweep). A vertical interval test keeps cars on different
##      levels apart, but the response normal is always the road-plane axis, so
##      no response can ever push a car up or down. A pair that does not touch
##      under its proposals but faces its neighbour across a gap no wider than
##      `speculative_margin_m` becomes a speculative contact: it may close the
##      gap but not cross it, which carries a pile-up impulse down a bunched
##      chain within the tick. The facing test (overlapping extents across the
##      normal) keeps passing cars from receiving ghost impulses.
##   3. Bounded mass-weighted velocity response. Sequential impulses with
##      accumulated clamping, restitution capped at `max_separation_speed_m_s`,
##      Coulomb friction for side-swipe deflection, and a per-iteration
##      velocity-change cap, for at most `max_response_iterations` iterations.
##      Cars pressed toward static geometry receive speculative wall
##      constraints found through the probe, so a squeeze cannot push a car
##      through a barrier.
##   4. Saturation. If inward relative velocity remains after the budget, it is
##      removed (plastic, mass-weighted, bounded by the residual itself, at most
##      `PLASTIC_FALLBACK_SWEEPS` arithmetic sweeps) and the result reports
##      `velocity_saturated`. If those sweeps still leave inward velocity in a
##      multi-car island, the island takes its momentum-preserving common
##      velocity, kept out of its barriers (`FALLBACK_ISLAND`).
##   5. Piecewise final movement. A responding car follows its proposed path
##      to its earliest contact time and then its post-contact velocity for the
##      rest of the tick. Both pieces are rechecked against the static world.
##   6. Capped positional correction. At most `max_correction_passes` passes;
##      each pass moves a car at most `max_correction_per_pass_m` and the tick
##      total at most `max_total_correction_m`, split by inverse mass. Every
##      correction is rechecked against the world; a car the world blocks is
##      treated as immovable in later passes. Residual overlap is reported per
##      car (`needs_recovery` above `recovery_overlap_m`); recovery itself is
##      the coordinator's job.
##
## Order independence. Participants are canonicalized by `id`. Contacts are
## processed in physical order (contact time, then contact point, then pair
## centres), and every per-pair computation is written so that swapping the
## two roles negates the normal exactly. The result is therefore independent of
## input order and of which label sorts first, bit for bit, except for the
## degenerate case of two hulls whose centres coincide on the chosen axis with
## zero relative motion, where the canonical label order breaks the tie.
##
## Units and frames: world metres, seconds and kilograms; +Y up; the road
## plane is world XZ (the projection `CarCarImpactProducer` and
## `MotorBodyAdapter` use). `start_origin_m` is the hull centre. Heading 0
## points the nose to -Z and positive heading turns it toward +X. The resolver
## never changes a car's Y position, Y velocity or heading.
##
## This module makes no M1.8, M4.4 or race-integration acceptance claim. It is
## proven in `tools/car_car_resolver_lab/` against analytic and real-Jolt
## static-world probes; adopting it in `RaceSimulation` is separate work.

const SCHEMA := "roadstorm.car_car_resolver.v1"
const DT := 1.0 / 60.0

## TECHNICAL_DESIGN.md initial solver budget. These are hard ceilings: a
## caller may lower them in `Config`, never raise them. Raising one requires a
## recorded decision and a change here.
const MAX_RESPONSE_ITERATIONS := 4
const MAX_CORRECTION_PASSES := 2
const MAX_CORRECTION_PER_PASS_M := 0.25
const MAX_TOTAL_CORRECTION_M := 0.5

## Absolute input bounds. Sixteen participants cap the pair loop at 120 pairs.
## 2.5 m of planar travel per tick is 150 m/s, far above the 65 m/s design top
## speed, and keeps the swept test inside a hull-length scale.
const MAX_PARTICIPANTS := 16
const MAX_TICK_TRAVEL_M := 2.5
const MAX_SPEED_M_S := 150.0
## Fixed arithmetic sub-iterations of the positional solve inside one
## correction pass. They perform no world query; only the pass applies motion.
const POSITION_SOLVER_ITERATIONS := 16
## Fixed arithmetic sweeps of the plastic saturation fallback (and of the final
## inward-velocity safety pass). They remove only inward relative velocity and
## perform no world query; a stiff stack against a barrier converges
## geometrically, so the four response iterations alone rarely settle it. The
## island collapse runs only if these sweeps still leave inward velocity.
const PLASTIC_FALLBACK_SWEEPS := 16
## Vertices within this distance of a hull's extreme along the contact normal
## form its contact feature, so a face-to-face contact reports the midpoint of
## the shared span instead of an arbitrary corner.
const SUPPORT_FEATURE_TOLERANCE_M := 0.02
## An iteration whose largest velocity change is below this is converged.
const CONVERGED_DELTA_V_M_S := 1e-9
## Minimum road-plane length of a probe normal before it is usable.
const MIN_NORMAL_LENGTH := 1e-6
const MAX_RESPONSE_OPERATIONS := 32768

const FALLBACK_NONE := "none"
const FALLBACK_PLASTIC := "plastic"
const FALLBACK_ISLAND := "island"


## Caller-tunable response values. Defaults are laboratory values, not frozen
## product handling; the four budget fields default to the design ceilings.
class Config extends RefCounted:
	## Opt-in ordered evidence capture. Existing callers retain baseline cost.
	var capture_response_witnesses := false
	var max_response_iterations := CarCarResolver.MAX_RESPONSE_ITERATIONS
	var max_correction_passes := CarCarResolver.MAX_CORRECTION_PASSES
	var max_correction_per_pass_m := CarCarResolver.MAX_CORRECTION_PER_PASS_M
	var max_total_correction_m := CarCarResolver.MAX_TOTAL_CORRECTION_M
	## Newton restitution applied to the initial inward normal speed.
	var restitution := 0.15
	## Cap on the restitution separation speed, so a hard hit cannot bounce a
	## car away at an unbounded speed.
	var max_separation_speed_m_s := 2.0
	## Coulomb friction ratio for the tangential (deflection) impulse.
	var friction := 0.3
	## Per-iteration, per-contact velocity-change cap for either car.
	var max_delta_v_per_iteration_m_s := 25.0
	## Overlap left in place so resting contacts stay touching.
	var contact_slop_m := 0.005
	## Inward relative speed regarded as resolved: 0.01 m/s is 0.17 mm of
	## approach per tick, far inside the contact slop. The laboratory measured
	## that 1e-3 m/s forces the island fallback on almost every tick of a
	## pressed four-car squeeze with practically identical outcomes.
	var approach_tolerance_m_s := 0.01
	## Distance probed along a car's push direction for speculative walls.
	var wall_probe_distance_m := 0.5
	## Gap below which two facing hulls that do not touch under their
	## proposals still form a speculative contact, so an impulse pushed
	## through a chain reaches the next car in the same tick.
	var speculative_margin_m := 0.1
	## Residual overlap above which a car is flagged for safe recovery.
	var recovery_overlap_m := 0.1

	func validation_error() -> String:
		if max_response_iterations < 1 \
				or max_response_iterations > CarCarResolver.MAX_RESPONSE_ITERATIONS:
			return "max_response_iterations must be in 1..%d" % CarCarResolver.MAX_RESPONSE_ITERATIONS
		if max_correction_passes < 1 \
				or max_correction_passes > CarCarResolver.MAX_CORRECTION_PASSES:
			return "max_correction_passes must be in 1..%d" % CarCarResolver.MAX_CORRECTION_PASSES
		if not _in_range(
			max_correction_per_pass_m, 0.0, CarCarResolver.MAX_CORRECTION_PER_PASS_M, false
		):
			return "max_correction_per_pass_m must be in (0, %s]" % CarCarResolver.MAX_CORRECTION_PER_PASS_M
		if not _in_range(
			max_total_correction_m, 0.0, CarCarResolver.MAX_TOTAL_CORRECTION_M, false
		):
			return "max_total_correction_m must be in (0, %s]" % CarCarResolver.MAX_TOTAL_CORRECTION_M
		if max_total_correction_m < max_correction_per_pass_m:
			return "max_total_correction_m must be >= max_correction_per_pass_m"
		if not _in_range(restitution, 0.0, 1.0, true):
			return "restitution must be in [0, 1]"
		if not _in_range(max_separation_speed_m_s, 0.0, 20.0, true):
			return "max_separation_speed_m_s must be in [0, 20]"
		if not _in_range(friction, 0.0, 2.0, true):
			return "friction must be in [0, 2]"
		if not _in_range(max_delta_v_per_iteration_m_s, 0.0, 150.0, false):
			return "max_delta_v_per_iteration_m_s must be in (0, 150]"
		if not _in_range(contact_slop_m, 0.0, 0.05, true):
			return "contact_slop_m must be in [0, 0.05]"
		if not _in_range(approach_tolerance_m_s, 0.0, 0.1, false):
			return "approach_tolerance_m_s must be in (0, 0.1]"
		if not _in_range(wall_probe_distance_m, 0.0, 2.0, false):
			return "wall_probe_distance_m must be in (0, 2]"
		if not _in_range(speculative_margin_m, 0.0, 0.5, true):
			return "speculative_margin_m must be in [0, 0.5]"
		if not _in_range(recovery_overlap_m, 0.0, 1.0, false):
			return "recovery_overlap_m must be in (0, 1]"
		return ""

	static func _in_range(
		value: float, low: float, high: float, low_inclusive: bool
	) -> bool:
		if not is_finite(value) or value > high:
			return false
		return value >= low if low_inclusive else value > low


## One participant's tick-start snapshot and proposed world-constrained
## trajectory. The resolver copies every field; it never writes one.
class Participant extends RefCounted:
	## Stable semantic participant ID; defines the canonical order.
	var id := ""
	var mass_kg := 0.0
	## Collision hull envelope (width X, height Y, length Z), metres.
	var hull_size_m := Vector3.ZERO
	## Tick-start hull centre, world metres.
	var start_origin_m := Vector3.ZERO
	var start_heading_rad := 0.0
	## Proposed world-constrained displacement for this tick, world metres.
	var proposed_displacement_m := Vector3.ZERO
	var proposed_heading_rad := 0.0
	## Proposed post-motor, post-wall-response world velocity, m/s.
	var proposed_velocity_m_s := Vector3.ZERO
	## False during reset immunity: the car takes part in no pair at all.
	var contact_enabled := true

	func copy() -> CarCarResolver.Participant:
		var other := CarCarResolver.Participant.new()
		other.id = id
		other.mass_kg = mass_kg
		other.hull_size_m = hull_size_m
		other.start_origin_m = start_origin_m
		other.start_heading_rad = start_heading_rad
		other.proposed_displacement_m = proposed_displacement_m
		other.proposed_heading_rad = proposed_heading_rad
		other.proposed_velocity_m_s = proposed_velocity_m_s
		other.contact_enabled = contact_enabled
		return other


## One detected pair contact in physical processing order. A is the
## participant whose ID sorts first.
class Contact extends RefCounted:
	var id_a := ""
	var id_b := ""
	## Indices into `Result.outcomes` (canonical ID order).
	var index_a := -1
	var index_b := -1
	## Fraction of the tick at first contact; 0 for a starting overlap.
	var toi_fraction := 0.0
	var initially_overlapping := false
	var initial_depth_m := 0.0
	## True for a responded speculative contact (gap closed by the response).
	var speculative := false
	var speculative_gap_m := 0.0
	## Road-plane unit response normal applied to A, pointing from B into A.
	var normal_world := Vector3.ZERO
	## Contact point at the contact-time configuration, world metres.
	var point_world := Vector3.ZERO
	## Inward relative normal speed before any response, m/s (>= 0).
	var approach_speed_m_s := 0.0
	## Accumulated bounded normal impulse, N s.
	var normal_impulse_n_s := 0.0
	## Accumulated friction impulse along the contact tangent, N s.
	var tangent_impulse_n_s := 0.0
	## Additional plastic impulse from the saturation fallback, N s.
	var fallback_impulse_n_s := 0.0
	## Whether the pair received a positional correction this tick.
	var corrected := false
	## Inward relative normal speed left after the tick, m/s (>= 0).
	var residual_approach_m_s := 0.0
	## Whether the resolver changed either car because of this contact.
	var responded := false


## Ordered velocity mutation evidence. An attributed operation describes only
## the actual before/after samples of one resolver impulse, never an isolated
## physical contact severity. Operations with no velocity change are omitted;
## relative order of actual mutations is preserved. Aggregate/wall mutations
## are unattributed.
class VelocitySample extends RefCounted:
	var car_id := ""
	var pre_velocity_world_m_s := Vector3.ZERO
	var post_velocity_world_m_s := Vector3.ZERO

class ResponseOperation extends RefCounted:
	var sequence := -1
	var stage := ""
	var kind := ""
	var iteration := -1
	var contact_index := -1
	var id_a := ""
	var id_b := ""
	var point_world := Vector3.ZERO
	var normal_world := Vector3.ZERO
	var impulse_n_s := 0.0
	var attributed := false
	var source := ""
	var samples: Array[VelocitySample] = []
	var committed := false
	var tick_index := -1

	func copy() -> ResponseOperation:
		var other := ResponseOperation.new()
		other.sequence = sequence
		other.stage = stage
		other.kind = kind
		other.iteration = iteration
		other.contact_index = contact_index
		other.id_a = id_a
		other.id_b = id_b
		other.point_world = point_world
		other.normal_world = normal_world
		other.impulse_n_s = impulse_n_s
		other.attributed = attributed
		other.source = source
		for sample in samples:
			var copied := VelocitySample.new()
			copied.car_id = sample.car_id
			copied.pre_velocity_world_m_s = sample.pre_velocity_world_m_s
			copied.post_velocity_world_m_s = sample.post_velocity_world_m_s
			other.samples.append(copied)
		other.committed = committed
		other.tick_index = tick_index
		return other

class ResponseTrace extends RefCounted:
	const SCHEMA := "roadstorm.ordered_response_witness.v1"
	var operations: Array[ResponseOperation] = []
	var complete := true
	var refusal_reason := ""

	func discard(reason: String) -> void:
		operations.clear()
		complete = false
		refusal_reason = reason if not reason.is_empty() else "uncommitted response trace discarded"

	func record(operation: ResponseOperation) -> bool:
		if not complete:
			return false
		if operations.size() >= CarCarResolver.MAX_RESPONSE_OPERATIONS:
			complete = false
			refusal_reason = "response witness operation bound exceeded"
			return false
		operation.sequence = operations.size()
		operations.append(operation)
		return true

	func digest() -> String:
		var values: Array = [SCHEMA, complete, refusal_reason]
		for operation in operations:
			var samples := []
			for sample in operation.samples:
				samples.append_array([
					sample.car_id, sample.pre_velocity_world_m_s,
					sample.post_velocity_world_m_s,
				])
			values.append_array([
				operation.sequence, operation.stage, operation.kind,
				operation.iteration, operation.contact_index, operation.id_a,
				operation.id_b, operation.point_world, operation.normal_world,
				operation.impulse_n_s, operation.attributed, operation.source,
				operation.committed, operation.tick_index, samples,
			])
		var context := HashingContext.new()
		context.start(HashingContext.HASH_SHA256)
		context.update(var_to_bytes(values))
		return context.finish().hex_encode()

	func validation_error(outcomes: Array[ParticipantOutcome]) -> String:
		if not complete:
			return refusal_reason
		var previous := {}
		var initial := {}
		for outcome in outcomes:
			initial[outcome.id] = Vector3(outcome.pre_response_velocity_m_s.x, 0.0, outcome.pre_response_velocity_m_s.z)
		for index in range(operations.size()):
			var operation := operations[index]
			if operation.sequence != index:
				return "response operation sequence is not contiguous"
			if not (operation.stage in ["response", "plastic", "final_safety", "island", "world"]):
				return "unknown response operation stage"
			if not (operation.kind in ["normal", "tangent", "plastic", "wall", "island_collapse", "world_clamp"]):
				return "unknown response operation kind"
			if operation.iteration < -1 or operation.contact_index < -1 or operation.source.is_empty():
				return "invalid response operation metadata"
			if not is_finite(operation.impulse_n_s) or not _finite3(operation.point_world) \
					or not _finite3(operation.normal_world):
				return "nonfinite response operation metadata"
			if operation.committed and operation.tick_index < 0:
				return "committed response operation has no tick"
			if not operation.committed and operation.tick_index != -1:
				return "uncommitted response operation has a tick"
			if operation.attributed:
				if operation.contact_index < 0 or operation.id_a.is_empty() or operation.id_a == operation.id_b:
					return "attributed operation has invalid identity"
				if operation.samples.size() != 2 or operation.samples[0].car_id != operation.id_a \
						or operation.samples[1].car_id != operation.id_b:
					return "attributed operation samples disagree with identity"
			for sample in operation.samples:
				if not _finite3(sample.pre_velocity_world_m_s) or not _finite3(sample.post_velocity_world_m_s):
					return "nonfinite response operation sample"
				if previous.has(sample.car_id):
					if previous[sample.car_id] != sample.pre_velocity_world_m_s:
						return "response operation samples are not continuous"
				elif not initial.has(sample.car_id) or initial[sample.car_id] != sample.pre_velocity_world_m_s:
					return "first response sample disagrees with participant input"
				previous[sample.car_id] = sample.post_velocity_world_m_s
		for outcome in outcomes:
			var expected := Vector3(outcome.final_velocity_m_s.x, 0.0, outcome.final_velocity_m_s.z)
			if not previous.has(outcome.id):
				if expected != Vector3(outcome.pre_response_velocity_m_s.x, 0.0, outcome.pre_response_velocity_m_s.z):
					return "participant has unrecorded velocity change"
			elif previous[outcome.id] != expected:
				return "response operation final sample disagrees with outcome"
		return ""

	static func _finite3(value: Vector3) -> bool:
		return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)


## Per-participant resolution, in canonical ID order.
class ParticipantOutcome extends RefCounted:
	var id := ""
	var hull_size_m := Vector3.ZERO
	var start_origin_m := Vector3.ZERO
	var proposed_displacement_m := Vector3.ZERO
	## Displacement the coordinator commits this tick.
	var accepted_displacement_m := Vector3.ZERO
	## Positional-correction part of the accepted displacement. It must not
	## earn race progress.
	var correction_m := Vector3.ZERO
	var max_pass_correction_m := 0.0
	var pre_response_velocity_m_s := Vector3.ZERO
	var final_velocity_m_s := Vector3.ZERO
	var final_heading_rad := 0.0
	## Contact-induced displacement: accepted minus proposed.
	var imparted_motion_m := Vector3.ZERO
	var contact_count := 0
	var world_clamped := false
	var residual_overlap_m := 0.0
	var needs_recovery := false
	## Whether any output differs from the proposal.
	var touched := false

	func final_origin_m() -> Vector3:
		return start_origin_m + accepted_displacement_m

	## Flat-support committed frame in the `MotorBodyAdapter` convention.
	func committed_frame() -> Transform3D:
		return Transform3D(
			MotorBodyAdapter.basis_from_heading(final_heading_rad),
			final_origin_m()
		)


class Result extends RefCounted:
	var ok := false
	var reason := ""
	var outcomes: Array[CarCarResolver.ParticipantOutcome] = []
	var contacts: Array[CarCarResolver.Contact] = []
	var response_iterations := 0
	var correction_passes := 0
	var velocity_saturated := false
	var fallback_mode := CarCarResolver.FALLBACK_NONE
	var correction_saturated := false
	var unresolved_inward_pairs := 0
	## Plastic impulses applied by the final inward-velocity safety pass.
	var final_safety_impulses := 0
	## Island collapses applied by the final inward-velocity safety pass.
	var final_safety_collapses := 0
	var late_overlap_pairs := 0
	var wall_constraints := 0
	var world_clamps := 0
	var probe_calls := 0
	var probe_faults := 0
	var response_trace: ResponseTrace = null

	func discard_response_trace(reason: String) -> void:
		if response_trace != null:
			response_trace.discard(reason)

	func outcome_for(participant_id: String) -> CarCarResolver.ParticipantOutcome:
		for outcome in outcomes:
			if outcome.id == participant_id:
				return outcome
		return null

	## Exact SHA-256 fingerprint of the legacy physics outputs, for replay and
	## fresh-world comparisons. Ordered response evidence has its own digest.
	func digest() -> String:
		var values: Array = [
			CarCarResolver.SCHEMA, ok, reason, response_iterations,
			correction_passes, velocity_saturated, fallback_mode,
			correction_saturated, unresolved_inward_pairs,
			final_safety_impulses, final_safety_collapses, late_overlap_pairs,
			wall_constraints,
			world_clamps, probe_calls, probe_faults,
		]
		for outcome in outcomes:
			values.append_array([
				outcome.id, outcome.accepted_displacement_m, outcome.correction_m,
				outcome.max_pass_correction_m, outcome.final_velocity_m_s,
				outcome.final_heading_rad, outcome.imparted_motion_m,
				outcome.contact_count, outcome.world_clamped,
				outcome.residual_overlap_m, outcome.needs_recovery,
				outcome.touched,
			])
		for contact in contacts:
			values.append_array([
				contact.id_a, contact.id_b, contact.toi_fraction,
				contact.initially_overlapping, contact.initial_depth_m,
				contact.speculative, contact.speculative_gap_m,
				contact.normal_world, contact.point_world,
				contact.approach_speed_m_s, contact.normal_impulse_n_s,
				contact.tangent_impulse_n_s, contact.fallback_impulse_n_s,
				contact.corrected, contact.residual_approach_m_s,
				contact.responded,
			])
		var context := HashingContext.new()
		context.start(HashingContext.HASH_SHA256)
		context.update(var_to_bytes(values))
		return context.finish().hex_encode()

	## Committed witness for one contact, for `CarCarImpactProducer.produce()`.
	##
	## The caller supplies the committed `CarState`s and frames after its final
	## movement. Pre/post velocities are the road-plane projections of the
	## resolver's proposal and result, so the producer's exact
	## post-versus-committed check fails closed if the caller committed
	## anything else. A car with several contacts in one tick reports its total
	## resolver velocity change in each of its records: the response is solved
	## simultaneously and is not split per contact. Returns null for an
	## invalid index or a refused result.
	func witness_for(
		contact_index: int,
		committed_a: CarState,
		committed_b: CarState,
		frame_a: Transform3D,
		frame_b: Transform3D
	) -> CarCarImpactProducer.Witness:
		if not ok or contact_index < 0 or contact_index >= contacts.size():
			return null
		var contact := contacts[contact_index]
		var outcome_a := outcomes[contact.index_a]
		var outcome_b := outcomes[contact.index_b]
		var witness := CarCarImpactProducer.Witness.new()
		witness.car_a = committed_a
		witness.car_b = committed_b
		witness.frame_a = frame_a
		witness.frame_b = frame_b
		witness.hull_size_a_m = outcome_a.hull_size_m
		witness.hull_size_b_m = outcome_b.hull_size_m
		witness.contact_point_world_m = contact.point_world
		witness.contact_normal_world_m = contact.normal_world
		witness.pre_response_velocity_a_world_m_s = _planar(
			outcome_a.pre_response_velocity_m_s
		)
		witness.pre_response_velocity_b_world_m_s = _planar(
			outcome_b.pre_response_velocity_m_s
		)
		witness.post_contact_velocity_a_world_m_s = _planar(
			outcome_a.final_velocity_m_s
		)
		witness.post_contact_velocity_b_world_m_s = _planar(
			outcome_b.final_velocity_m_s
		)
		witness.imparted_motion_a_m = outcome_a.imparted_motion_m
		witness.imparted_motion_b_m = outcome_b.imparted_motion_m
		return witness

	static func _planar(value: Vector3) -> Vector3:
		return Vector3(value.x, 0.0, value.z)


## Deterministic contact-epoch and identity policy for publication.
##
## A pair opens an epoch on the first tick it receives a response; the epoch
## stays open while the pair keeps touching (responded or not) and closes after
## `separation_ticks` consecutive ticks without a detected contact. Only an
## opening produces an `Onset`, so a pressed or grinding contact publishes one
## pair of records, matching the `JoltPairedContactLab` precedent. IDs are
## length-prefixed and therefore injective. State is bounded by the pair count
## and cleared by `reset()` on rematch teardown.
class ContactEpochs extends RefCounted:
	var separation_ticks := 4
	var id_prefix := "car_car"
	var _pairs := {}

	func observe(
		tick_index: int, result: CarCarResolver.Result
	) -> Array[CarCarResolver.Onset]:
		var onsets: Array[CarCarResolver.Onset] = []
		if result == null or not result.ok:
			return onsets
		for index in range(result.contacts.size()):
			var contact := result.contacts[index]
			var key := _length_prefixed(contact.id_a) + _length_prefixed(contact.id_b)
			var open := false
			var epoch := 0
			if _pairs.has(key):
				var record: PackedInt64Array = _pairs[key]
				epoch = int(record[0])
				open = tick_index - int(record[1]) <= separation_ticks
			if open:
				_pairs[key] = PackedInt64Array([epoch, tick_index])
				continue
			if not contact.responded:
				continue
			epoch += 1
			_pairs[key] = PackedInt64Array([epoch, tick_index])
			var onset := CarCarResolver.Onset.new()
			onset.contact_index = index
			onset.epoch = epoch
			onset.id_a = contact.id_a
			onset.id_b = contact.id_b
			onset.contact_id = "%s.%s%s.e%d" % [
				id_prefix, _length_prefixed(contact.id_a),
				_length_prefixed(contact.id_b), epoch,
			]
			onset.event_id_a = "%s/%s" % [
				onset.contact_id, _length_prefixed(contact.id_a),
			]
			onset.event_id_b = "%s/%s" % [
				onset.contact_id, _length_prefixed(contact.id_b),
			]
			onsets.append(onset)
		return onsets

	func pair_count() -> int:
		return _pairs.size()

	func reset() -> void:
		_pairs.clear()

	static func _length_prefixed(value: String) -> String:
		return "%d:%s" % [value.length(), value]


## Publication identity for one newly opened contact epoch.
class Onset extends RefCounted:
	var contact_index := -1
	var epoch := 0
	var id_a := ""
	var id_b := ""
	var contact_id := ""
	var event_id_a := ""
	var event_id_b := ""


# --- Private working records ----------------------------------------------


class WorkBody extends RefCounted:
	var index := 0
	var id := ""
	var enabled := true
	var mass := 0.0
	var inv_mass := 0.0
	var half_width := 0.0
	var half_height := 0.0
	var half_length := 0.0
	## Planar bounding-circle radius of the hull.
	var reach := 0.0
	var hull := Vector3.ZERO
	var start_origin := Vector3.ZERO
	var proposed_displacement := Vector3.ZERO
	var proposed_velocity := Vector3.ZERO
	var cx := 0.0
	var cy := 0.0
	var cz := 0.0
	var dx := 0.0
	var dy := 0.0
	var dz := 0.0
	var h0 := 0.0
	var h1 := 0.0
	var sin0 := 0.0
	var cos0 := 1.0
	var sin1 := 0.0
	var cos1 := 1.0
	var vx := 0.0
	var vz := 0.0
	var px := 0.0
	var pz := 0.0
	var toi := 1.0
	var involved := false
	var moved := false
	var locked := false
	var lock_nx := 0.0
	var lock_nz := 0.0
	var world_clamped := false
	var correction_x := 0.0
	var correction_z := 0.0
	var offset_x := 0.0
	var offset_z := 0.0
	var correction_length := 0.0
	var max_pass_correction := 0.0
	var residual := 0.0


class WorkContact extends RefCounted:
	var source_index := -1
	var a: CarCarResolver.WorkBody
	var b: CarCarResolver.WorkBody
	var toi := 0.0
	var initially_overlapping := false
	var speculative := false
	var gap := 0.0
	## Smallest admissible relative normal speed: 0 for a touching contact,
	## -gap / DT for a speculative one.
	var floor_speed := 0.0
	var target_speed := 0.0
	var depth := 0.0
	var nx := 0.0
	var nz := 0.0
	var px := 0.0
	var py := 0.0
	var pz := 0.0
	var tie_low_x := 0.0
	var tie_low_z := 0.0
	var tie_high_x := 0.0
	var tie_high_z := 0.0
	## Physical processing key: toi, point x/z, then the pair's centre bounds.
	var sort_key := PackedFloat64Array()
	var approach := 0.0
	var bounce := 0.0
	var normal_impulse := 0.0
	var tangent_impulse := 0.0
	var fallback_impulse := 0.0
	var position_impulse := 0.0
	var corrected := false
	var island_collapsed := false


class WallConstraint extends RefCounted:
	var body: CarCarResolver.WorkBody
	var nx := 0.0
	var nz := 0.0
	var gap := 0.0
	var target := 0.0
	var impulse := 0.0


## Planar separating-axis answer for one pair at one configuration.
class Separation extends RefCounted:
	var overlapping := false
	var depth := 0.0
	var ux := 0.0
	var uz := 0.0
	var dist := 0.0
	var rel := 0.0


var config := Config.new()


func _init(p_config: Config = null) -> void:
	if p_config != null:
		config = p_config


## Resolve one tick. `participants` holds `Participant` records in any order;
## `world` is the static-world probe (pass `CarContactWorldProbe.new()` for an empty
## world). A refusal returns `ok == false`, a stable `reason`, no outcomes and
## no contacts, and leaves every input untouched.
func resolve(participants: Array, world: CarContactWorldProbe) -> Result:
	var result := Result.new()
	if config == null:
		return _refuse(result, "invalid config: null")
	var config_error := config.validation_error()
	if not config_error.is_empty():
		return _refuse(result, "invalid config: " + config_error)
	if config.capture_response_witnesses:
		result.response_trace = ResponseTrace.new()
	if world == null:
		return _refuse(result, "missing world probe")
	if _emit_apart(participants, result):
		return _accept(result)
	var bodies: Array[WorkBody] = []
	var input_error := _build_bodies(participants, bodies)
	if not input_error.is_empty():
		return _refuse(result, input_error)

	var contacts := _detect_contacts(bodies)
	var walls: Array[WallConstraint] = []
	if not contacts.is_empty():
		_assign_contact_times(contacts)
		walls = _find_wall_constraints(contacts, world, result)
		_solve_velocities(contacts, walls, result)
		_integrate_contacting_bodies(bodies, contacts, walls, world, result)
	var final_overlaps := _correct_positions(bodies, contacts, world, result)
	_final_inward_safety(contacts, final_overlaps, result)
	_emit(bodies, contacts, walls, result)
	return _accept(result)


# Final witness validation of an emitted result.
func _accept(result: Result) -> Result:
	if config.capture_response_witnesses:
		var witness_error := result.response_trace.validation_error(result.outcomes)
		if not witness_error.is_empty():
			return _refuse(result, "response witness validation failed: " + witness_error)
	result.ok = true
	return result


# --- No-contact shortcut ------------------------------------------------------


## Exact shortcut for a tick on which no two enabled cars can interact.
##
## The full solve rejects a pair early when the bounding circles of the two
## hulls cannot meet under their relative motion (`_sweep_pair()`), and
## ignores a pair at the end poses when the hulls are at different heights or
## their bounding circles are apart (`_end_overlaps()`). When every enabled
## pair takes both rejections, the full solve finds no contact and no
## overlap, queries no world probe, moves nothing and emits every proposal
## unchanged. This emits that same result without building work bodies,
## using the same arithmetic on the same values for both rejections.
##
## Returns false and leaves `result` untouched when any pair is within reach
## or any participant needs the full path's validation; the caller then runs
## the full solve, which also produces every refusal. Most ticks have a pair
## within reach, so the pair test runs first, in input order, and the
## validation and ID sort only run once it passes. Both rejections are
## symmetric in the two cars (negated differences, commutative sums), so the
## pair order does not change the outcome.
func _emit_apart(participants: Array, result: Result) -> bool:
	var count := participants.size()
	if count > MAX_PARTICIPANTS:
		return false
	for raw: Variant in participants:
		if not (raw is Participant):
			return false
	# The WorkBody fields of _build_bodies(), computed the same way.
	var reach := PackedFloat64Array()
	reach.resize(count)
	for index in range(count):
		var participant: Participant = participants[index]
		var half_width := participant.hull_size_m.x * 0.5
		var half_length := participant.hull_size_m.z * 0.5
		reach[index] = sqrt(half_width * half_width + half_length * half_length)
	for i in range(count):
		var a: Participant = participants[i]
		if not a.contact_enabled:
			continue
		var a_cx: float = a.start_origin_m.x
		var a_cz: float = a.start_origin_m.z
		var a_dx: float = a.proposed_displacement_m.x
		var a_dz: float = a.proposed_displacement_m.z
		var a_y: float = a.start_origin_m.y + a.proposed_displacement_m.y
		var a_half_height: float = a.hull_size_m.y * 0.5
		for j in range(i + 1, count):
			var b: Participant = participants[j]
			if not b.contact_enabled:
				continue
			var b_cx: float = b.start_origin_m.x
			var b_cz: float = b.start_origin_m.z
			var b_dx: float = b.proposed_displacement_m.x
			var b_dz: float = b.proposed_displacement_m.z
			# _sweep_pair(): swept bounding circles.
			var pair_reach := reach[i] + reach[j]
			var gap_x := b_cx - a_cx
			var gap_z := b_cz - a_cz
			var rel_x := b_dx - a_dx
			var rel_z := b_dz - a_dz
			var relative_travel := sqrt(rel_x * rel_x + rel_z * rel_z)
			if not (sqrt(gap_x * gap_x + gap_z * gap_z) > (
				pair_reach + relative_travel + config.speculative_margin_m
			)):
				return false
			# _end_overlaps() at the unmoved end poses.
			var b_y: float = b.start_origin_m.y + b.proposed_displacement_m.y
			if absf(b_y - a_y) >= a_half_height + b.hull_size_m.y * 0.5:
				continue
			var offset_x := (b_cx + b_dx) - (a_cx + a_dx)
			var offset_z := (b_cz + b_dz) - (a_cz + a_dz)
			if not (offset_x * offset_x + offset_z * offset_z >= pair_reach * pair_reach):
				return false
	var ordered: Array[Participant] = []
	var seen := {}
	for raw: Variant in participants:
		var participant: Participant = raw
		if participant.id.is_empty() or seen.has(participant.id) \
				or not _participant_error(participant).is_empty():
			return false
		seen[participant.id] = true
		ordered.append(participant)
	ordered.sort_custom(func(left: Participant, right: Participant) -> bool: return left.id < right.id)
	# _emit() for unmoved bodies with no contact, correction or residual.
	for participant in ordered:
		var outcome := ParticipantOutcome.new()
		outcome.id = participant.id
		outcome.hull_size_m = participant.hull_size_m
		outcome.start_origin_m = participant.start_origin_m
		outcome.proposed_displacement_m = participant.proposed_displacement_m
		outcome.pre_response_velocity_m_s = participant.proposed_velocity_m_s
		outcome.final_heading_rad = participant.proposed_heading_rad
		outcome.needs_recovery = 0.0 > config.recovery_overlap_m
		outcome.accepted_displacement_m = participant.proposed_displacement_m
		outcome.final_velocity_m_s = participant.proposed_velocity_m_s
		outcome.imparted_motion_m = (
			outcome.accepted_displacement_m - outcome.proposed_displacement_m
		)
		result.outcomes.append(outcome)
	return true


# --- Input -------------------------------------------------------------------


func _build_bodies(participants: Array, bodies: Array[WorkBody]) -> String:
	if participants.size() > MAX_PARTICIPANTS:
		return "too many participants (max %d)" % MAX_PARTICIPANTS
	var seen := {}
	for raw: Variant in participants:
		if not (raw is Participant):
			return "participant must be a CarCarResolver.Participant"
		var participant: Participant = raw
		if participant.id.is_empty():
			return "empty participant id"
		if seen.has(participant.id):
			return "duplicate participant id %s" % participant.id
		seen[participant.id] = true
		var error := _participant_error(participant)
		if not error.is_empty():
			return "participant %s: %s" % [participant.id, error]
		var body := WorkBody.new()
		body.id = participant.id
		body.enabled = participant.contact_enabled
		body.mass = participant.mass_kg
		body.inv_mass = 1.0 / participant.mass_kg
		body.hull = participant.hull_size_m
		body.half_width = participant.hull_size_m.x * 0.5
		body.half_height = participant.hull_size_m.y * 0.5
		body.half_length = participant.hull_size_m.z * 0.5
		body.reach = sqrt(
			body.half_width * body.half_width + body.half_length * body.half_length
		)
		body.start_origin = participant.start_origin_m
		body.proposed_displacement = participant.proposed_displacement_m
		body.proposed_velocity = participant.proposed_velocity_m_s
		body.cx = participant.start_origin_m.x
		body.cy = participant.start_origin_m.y
		body.cz = participant.start_origin_m.z
		body.dx = participant.proposed_displacement_m.x
		body.dy = participant.proposed_displacement_m.y
		body.dz = participant.proposed_displacement_m.z
		body.h0 = participant.start_heading_rad
		body.h1 = participant.proposed_heading_rad
		body.sin0 = sin(body.h0)
		body.cos0 = cos(body.h0)
		body.sin1 = sin(body.h1)
		body.cos1 = cos(body.h1)
		body.vx = participant.proposed_velocity_m_s.x
		body.vz = participant.proposed_velocity_m_s.z
		body.px = body.cx + body.dx
		body.pz = body.cz + body.dz
		bodies.append(body)
	bodies.sort_custom(func(left: WorkBody, right: WorkBody) -> bool: return left.id < right.id)
	for index in range(bodies.size()):
		bodies[index].index = index
	return ""


static func _participant_error(participant: Participant) -> String:
	if not is_finite(participant.mass_kg) or participant.mass_kg <= 0.0:
		return "mass must be finite and positive"
	var hull := participant.hull_size_m
	if not (_finite3(hull) and hull.x > 0.0 and hull.y > 0.0 and hull.z > 0.0):
		return "hull size must be finite and positive"
	if not _finite3(participant.start_origin_m):
		return "nonfinite start origin"
	if not is_finite(participant.start_heading_rad):
		return "nonfinite start heading"
	if not is_finite(participant.proposed_heading_rad):
		return "nonfinite proposed heading"
	if not _finite3(participant.proposed_displacement_m):
		return "nonfinite proposed displacement"
	if not _finite3(participant.proposed_velocity_m_s):
		return "nonfinite proposed velocity"
	var travel := participant.proposed_displacement_m
	if Vector2(travel.x, travel.z).length() > MAX_TICK_TRAVEL_M:
		return "proposed travel exceeds %.2f m per tick" % MAX_TICK_TRAVEL_M
	if participant.proposed_velocity_m_s.length() > MAX_SPEED_M_S:
		return "proposed speed exceeds %.0f m/s" % MAX_SPEED_M_S
	return ""


# --- Detection -------------------------------------------------------------


func _detect_contacts(bodies: Array[WorkBody]) -> Array[WorkContact]:
	var contacts: Array[WorkContact] = []
	for i in range(bodies.size()):
		var a := bodies[i]
		if not a.enabled:
			continue
		for j in range(i + 1, bodies.size()):
			var b := bodies[j]
			if not b.enabled:
				continue
			var contact := _sweep_pair(a, b)
			if contact != null:
				contacts.append(contact)
	contacts.sort_custom(_contact_before)
	for index in range(contacts.size()):
		contacts[index].source_index = index
	return contacts


## One pair: an exact relative swept contact, else a speculative contact,
## else nothing.
func _sweep_pair(a: WorkBody, b: WorkBody) -> WorkContact:
	# Cheap reject: bounding circles cannot meet under the relative motion.
	var reach := a.reach + b.reach
	var gap_x := b.cx - a.cx
	var gap_z := b.cz - a.cz
	var rel_x := b.dx - a.dx
	var rel_z := b.dz - a.dz
	var relative_travel := sqrt(rel_x * rel_x + rel_z * rel_z)
	if sqrt(gap_x * gap_x + gap_z * gap_z) > (
		reach + relative_travel + config.speculative_margin_m
	):
		return null

	var vertical_rel := b.dy - a.dy
	var vertical_dist := b.cy - a.cy
	var vertical_radius := a.half_height + b.half_height
	var vertical_enter := -INF
	var vertical_exit := INF
	if vertical_rel == 0.0:
		if absf(vertical_dist) >= vertical_radius:
			return null
	else:
		var v1 := (-vertical_radius - vertical_dist) / vertical_rel
		var v2 := (vertical_radius - vertical_dist) / vertical_rel
		vertical_enter = minf(v1, v2)
		vertical_exit = maxf(v1, v2)
		if vertical_exit <= 0.0 or vertical_enter > 1.0:
			return null

	var swept := _swept_contact(a, b, rel_x, rel_z, vertical_enter, vertical_exit)
	if swept != null:
		return swept
	if absf(vertical_dist) >= vertical_radius:
		return null
	return _speculative_contact(a, b, rel_x, rel_z)


## Exact relative swept SAT for two oriented boxes moving linearly over the
## tick with their tick-start headings, intersected with the vertical interval.
func _swept_contact(
	a: WorkBody, b: WorkBody, rel_x: float, rel_z: float,
	vertical_enter: float, vertical_exit: float
) -> WorkContact:
	var axes := _pair_axes(a.sin0, a.cos0, b.sin0, b.cos0)
	var planar_enter := -INF
	var planar_exit := INF
	var best_ux := 0.0
	var best_uz := 0.0
	var best_dist := 0.0
	var best_rel := 0.0
	for axis in range(4):
		var ux := axes[axis * 2]
		var uz := axes[axis * 2 + 1]
		var dist := (b.cx * ux + b.cz * uz) - (a.cx * ux + a.cz * uz)
		var radius := (
			_radius(a.half_width, a.half_length, a.sin0, a.cos0, ux, uz)
			+ _radius(b.half_width, b.half_length, b.sin0, b.cos0, ux, uz)
		)
		var rel := rel_x * ux + rel_z * uz
		var enter := -INF
		var exit := INF
		if rel == 0.0:
			if absf(dist) > radius:
				return null
		else:
			var s1 := (-radius - dist) / rel
			var s2 := (radius - dist) / rel
			enter = minf(s1, s2)
			exit = maxf(s1, s2)
		if enter > planar_enter or (
			enter == planar_enter and _axis_before(ux, uz, best_ux, best_uz)
		):
			planar_enter = enter
			best_ux = ux
			best_uz = uz
			best_dist = dist
			best_rel = rel
		planar_exit = minf(planar_exit, exit)

	var enter_time := maxf(planar_enter, vertical_enter)
	var exit_time := minf(planar_exit, vertical_exit)
	if enter_time > exit_time or exit_time <= 0.0 or enter_time > 1.0:
		return null

	var contact := WorkContact.new()
	contact.a = a
	contact.b = b
	contact.toi = maxf(enter_time, 0.0)
	var ax := a.cx + a.dx * contact.toi
	var az := a.cz + a.dz * contact.toi
	var bx := b.cx + b.dx * contact.toi
	var bz := b.cz + b.dz * contact.toi
	if planar_enter > 0.0 and planar_enter >= vertical_enter:
		# Swept first touch: the last axis to start overlapping is the normal.
		var dist_at_toi := best_dist + best_rel * contact.toi
		var sign_toward_a := _orientation_sign(dist_at_toi, best_rel)
		contact.nx = sign_toward_a * best_ux
		contact.nz = sign_toward_a * best_uz
	else:
		# Overlapping in the plane at contact time (a starting overlap or a
		# vertical arrival): use the minimum-penetration planar axis.
		var separation := _static_separation(
			ax, az, a.sin0, a.cos0, a.half_width, a.half_length,
			bx, bz, b.sin0, b.cos0, b.half_width, b.half_length,
			rel_x, rel_z
		)
		contact.initially_overlapping = enter_time <= 0.0
		contact.depth = maxf(separation.depth, 0.0)
		var sign_toward_a := _orientation_sign(separation.dist, separation.rel)
		contact.nx = sign_toward_a * separation.ux
		contact.nz = sign_toward_a * separation.uz
	_finish_contact(contact, ax, az, bx, bz, contact.toi)
	return contact


## Facing pair separated by at most `speculative_margin_m` at the tick start.
func _speculative_contact(
	a: WorkBody, b: WorkBody, rel_x: float, rel_z: float
) -> WorkContact:
	if config.speculative_margin_m <= 0.0:
		return null
	var separation := _static_separation(
		a.cx, a.cz, a.sin0, a.cos0, a.half_width, a.half_length,
		b.cx, b.cz, b.sin0, b.cos0, b.half_width, b.half_length,
		rel_x, rel_z
	)
	if separation.overlapping:
		return null
	var gap := -separation.depth
	if gap > config.speculative_margin_m:
		return null
	var sign_toward_a := _orientation_sign(separation.dist, separation.rel)
	var nx := sign_toward_a * separation.ux
	var nz := sign_toward_a * separation.uz
	if _tangential_overlap(a, b, nx, nz) <= 0.0:
		return null
	var contact := WorkContact.new()
	contact.a = a
	contact.b = b
	contact.toi = 1.0
	contact.speculative = true
	contact.gap = gap
	contact.floor_speed = -gap / DT
	contact.nx = nx
	contact.nz = nz
	_finish_contact(contact, a.cx, a.cz, b.cx, b.cz, 0.0)
	return contact


## Overlap of the two hulls' extents along the tangent of `n` at the tick
## start; positive when they face each other across the normal.
static func _tangential_overlap(a: WorkBody, b: WorkBody, nx: float, nz: float) -> float:
	var tx := -nz
	var tz := nx
	var a_vertices := _box_vertices(a.cx, a.cz, a.sin0, a.cos0, a.half_width, a.half_length)
	var b_vertices := _box_vertices(b.cx, b.cz, b.sin0, b.cos0, b.half_width, b.half_length)
	var a_low := INF
	var a_high := -INF
	var b_low := INF
	var b_high := -INF
	for k in range(4):
		var a_t := a_vertices[k * 2] * tx + a_vertices[k * 2 + 1] * tz
		var b_t := b_vertices[k * 2] * tx + b_vertices[k * 2 + 1] * tz
		a_low = minf(a_low, a_t)
		a_high = maxf(a_high, a_t)
		b_low = minf(b_low, b_t)
		b_high = maxf(b_high, b_t)
	return minf(a_high, b_high) - maxf(a_low, b_low)


## Contact point, vertical midpoint and physical tie keys for a new contact.
func _finish_contact(
	contact: WorkContact, ax: float, az: float, bx: float, bz: float, fraction: float
) -> void:
	var a := contact.a
	var b := contact.b
	_contact_point(
		contact, ax, az, a.sin0, a.cos0, a.half_width, a.half_length,
		bx, bz, b.sin0, b.cos0, b.half_width, b.half_length
	)
	var a_y := a.cy + a.dy * fraction
	var b_y := b.cy + b.dy * fraction
	var bottom := maxf(a_y - a.half_height, b_y - b.half_height)
	var top := minf(a_y + a.half_height, b_y + b.half_height)
	contact.py = 0.5 * (bottom + top)
	_set_sort_key(contact)


static func _set_sort_key(contact: WorkContact) -> void:
	var a := contact.a
	var b := contact.b
	contact.tie_low_x = minf(a.cx, b.cx)
	contact.tie_low_z = minf(a.cz, b.cz)
	contact.tie_high_x = maxf(a.cx, b.cx)
	contact.tie_high_z = maxf(a.cz, b.cz)
	contact.sort_key = PackedFloat64Array([
		contact.toi, contact.px, contact.pz, contact.tie_low_x,
		contact.tie_low_z, contact.tie_high_x, contact.tie_high_z,
	])


## Planar minimum-penetration separating axis for two boxes at fixed poses.
## `rel_x/rel_z` is B's motion relative to A, used only to orient an axis
## whose centre offset is exactly zero.
static func _static_separation(
	ax: float, az: float, a_sin: float, a_cos: float, a_hw: float, a_hl: float,
	bx: float, bz: float, b_sin: float, b_cos: float, b_hw: float, b_hl: float,
	rel_x: float, rel_z: float
) -> Separation:
	var separation := Separation.new()
	separation.overlapping = true
	separation.depth = INF
	var axes := _pair_axes(a_sin, a_cos, b_sin, b_cos)
	for axis in range(4):
		var ux := axes[axis * 2]
		var uz := axes[axis * 2 + 1]
		var dist := (bx * ux + bz * uz) - (ax * ux + az * uz)
		var radius := (
			_radius(a_hw, a_hl, a_sin, a_cos, ux, uz)
			+ _radius(b_hw, b_hl, b_sin, b_cos, ux, uz)
		)
		var penetration := radius - absf(dist)
		if penetration <= 0.0:
			separation.overlapping = false
		if penetration < separation.depth or (
			penetration == separation.depth
			and _axis_before(ux, uz, separation.ux, separation.uz)
		):
			separation.depth = penetration
			separation.ux = ux
			separation.uz = uz
			separation.dist = dist
			separation.rel = rel_x * ux + rel_z * uz
	return separation


## Contact point from the two hulls' support features along the normal. The
## construction is symmetric: swapping A and B negates the normal and tangent
## and yields the bit-identical point.
static func _contact_point(
	contact: WorkContact,
	ax: float, az: float, a_sin: float, a_cos: float, a_hw: float, a_hl: float,
	bx: float, bz: float, b_sin: float, b_cos: float, b_hw: float, b_hl: float
) -> void:
	var nx := contact.nx
	var nz := contact.nz
	var tx := -nz
	var tz := nx
	var a_vertices := _box_vertices(ax, az, a_sin, a_cos, a_hw, a_hl)
	var b_vertices := _box_vertices(bx, bz, b_sin, b_cos, b_hw, b_hl)
	# A faces B on its low side along n; B faces A on its high side.
	var a_extreme := INF
	var b_extreme := -INF
	for k in range(4):
		a_extreme = minf(a_extreme, a_vertices[k * 2] * nx + a_vertices[k * 2 + 1] * nz)
		b_extreme = maxf(b_extreme, b_vertices[k * 2] * nx + b_vertices[k * 2 + 1] * nz)
	var a_low := INF
	var a_high := -INF
	var b_low := INF
	var b_high := -INF
	for k in range(4):
		var a_n := a_vertices[k * 2] * nx + a_vertices[k * 2 + 1] * nz
		if a_n <= a_extreme + SUPPORT_FEATURE_TOLERANCE_M:
			var a_t := a_vertices[k * 2] * tx + a_vertices[k * 2 + 1] * tz
			a_low = minf(a_low, a_t)
			a_high = maxf(a_high, a_t)
		var b_n := b_vertices[k * 2] * nx + b_vertices[k * 2 + 1] * nz
		if b_n >= b_extreme - SUPPORT_FEATURE_TOLERANCE_M:
			var b_t := b_vertices[k * 2] * tx + b_vertices[k * 2 + 1] * tz
			b_low = minf(b_low, b_t)
			b_high = maxf(b_high, b_t)
	var tangent := 0.5 * (maxf(a_low, b_low) + minf(a_high, b_high))
	var along := 0.5 * (a_extreme + b_extreme)
	contact.px = nx * along + tx * tangent
	contact.pz = nz * along + tz * tangent


## Physical processing order, independent of labels and input order.
static func _contact_before(left: WorkContact, right: WorkContact) -> bool:
	var left_keys := left.sort_key
	var right_keys := right.sort_key
	for k in range(left_keys.size()):
		if left_keys[k] != right_keys[k]:
			return left_keys[k] < right_keys[k]
	# Coincident duplicate hulls only: fall back to canonical labels.
	if left.a.id != right.a.id:
		return left.a.id < right.a.id
	return left.b.id < right.b.id


## Each body's earliest contact time, used for piecewise final movement.
static func _assign_contact_times(contacts: Array[WorkContact]) -> void:
	for contact in contacts:
		contact.a.toi = minf(contact.a.toi, contact.toi)
		contact.b.toi = minf(contact.b.toi, contact.toi)


# --- Velocity response -------------------------------------------------------


## Speculative static-world constraints for bodies a contact can push. Each
## contact probes its two bodies along their push directions from the
## contact-time pose; a wall that opposes the push limits the body's approach
## speed to the remaining gap over the remaining tick time.
func _find_wall_constraints(
	contacts: Array[WorkContact], world: CarContactWorldProbe, result: Result
) -> Array[WallConstraint]:
	var walls: Array[WallConstraint] = []
	var by_body := {}
	for contact in contacts:
		for side in range(2):
			var body := contact.a if side == 0 else contact.b
			var direction := 1.0 if side == 0 else -1.0
			var push_x := direction * contact.nx
			var push_z := direction * contact.nz
			var remaining := (1.0 - body.toi) * DT
			if remaining <= 0.0:
				continue
			var from := Transform3D(
				MotorBodyAdapter.basis_from_heading(body.h1),
				Vector3(
					body.cx + body.dx * body.toi, body.cy + body.dy,
					body.cz + body.dz * body.toi
				)
			)
			var distance := config.wall_probe_distance_m
			var hit := _probe(
				world, result, body, from,
				Vector3(push_x * distance, 0.0, push_z * distance)
			)
			if not hit.is_hit():
				continue
			var normal := _planar_unit(hit.normal_world)
			if normal == Vector2.ZERO:
				normal = Vector2(-push_x, -push_z)
			var facing := normal.x * push_x + normal.y * push_z
			if facing >= 0.0:
				continue
			var gap := hit.fraction * distance * -facing
			var key := "%d|%s|%s" % [body.index, var_to_str(normal.x), var_to_str(normal.y)]
			if by_body.has(key):
				var existing: WallConstraint = by_body[key]
				if gap < existing.gap:
					existing.gap = gap
					existing.target = -gap / remaining
				continue
			var wall := WallConstraint.new()
			wall.body = body
			wall.nx = normal.x
			wall.nz = normal.y
			wall.gap = gap
			wall.target = -gap / remaining
			by_body[key] = wall
			walls.append(wall)
	walls.sort_custom(_wall_before)
	result.wall_constraints = walls.size()
	return walls


static func _wall_before(left: WallConstraint, right: WallConstraint) -> bool:
	var left_keys := [left.body.cx, left.body.cz, left.nx, left.nz, left.gap]
	var right_keys := [right.body.cx, right.body.cz, right.nx, right.nz, right.gap]
	for k in range(left_keys.size()):
		if left_keys[k] != right_keys[k]:
			return float(left_keys[k]) < float(right_keys[k])
	return left.body.id < right.body.id


func _solve_velocities(
	contacts: Array[WorkContact], walls: Array[WallConstraint], result: Result
) -> void:
	for contact in contacts:
		if contact.speculative:
			contact.target_speed = contact.floor_speed
			continue
		var inward := _relative_normal_speed(contact)
		contact.approach = maxf(0.0, -inward)
		contact.bounce = minf(
			config.restitution * contact.approach, config.max_separation_speed_m_s
		)
		contact.target_speed = contact.bounce

	# Sweeps alternate between physical order and its reverse, so a wall or
	# a far chain end propagates back through a pile within the budget; both
	# orders are label independent.
	for iteration in range(config.max_response_iterations):
		var largest_change := 0.0
		if iteration % 2 == 0:
			for contact in contacts:
				largest_change = maxf(largest_change, _apply_contact_impulse(contact, result, "response", iteration))
			for wall in walls:
				largest_change = maxf(largest_change, _apply_wall_impulse(wall, true, result, "response", iteration))
		else:
			for k in range(walls.size() - 1, -1, -1):
				largest_change = maxf(largest_change, _apply_wall_impulse(walls[k], true, result, "response", iteration))
			for k in range(contacts.size() - 1, -1, -1):
				largest_change = maxf(largest_change, _apply_contact_impulse(contacts[k], result, "response", iteration))
		result.response_iterations = iteration + 1
		if largest_change <= CONVERGED_DELTA_V_M_S:
			break

	if _inward_violations(contacts, walls) == 0:
		return
	result.velocity_saturated = true
	result.fallback_mode = FALLBACK_PLASTIC
	for plastic_pass in range(PLASTIC_FALLBACK_SWEEPS):
		if plastic_pass % 2 == 0:
			for contact in contacts:
				_apply_plastic_impulse(contact, false, result, "plastic", plastic_pass)
			for wall in walls:
				_apply_wall_impulse(wall, false, result, "plastic", plastic_pass)
		else:
			for k in range(walls.size() - 1, -1, -1):
				_apply_wall_impulse(walls[k], false, result, "plastic", plastic_pass)
			for k in range(contacts.size() - 1, -1, -1):
				_apply_plastic_impulse(contacts[k], false, result, "plastic", plastic_pass)
		if _inward_violations(contacts, walls) == 0:
			return
	result.fallback_mode = FALLBACK_ISLAND
	_collapse_islands(contacts, walls, false, result, "island", -1)


## One bounded sequential-impulse update. Returns the largest velocity change.
func _apply_contact_impulse(contact: WorkContact, result: Result, stage: String, iteration: int) -> float:
	var a := contact.a
	var b := contact.b
	var inverse_sum := a.inv_mass + b.inv_mass
	var cap := config.max_delta_v_per_iteration_m_s * minf(a.mass, b.mass)

	var normal_speed := _relative_normal_speed(contact)
	var lambda := clampf((contact.target_speed - normal_speed) / inverse_sum, -cap, cap)
	var accumulated := maxf(contact.normal_impulse + lambda, 0.0)
	lambda = accumulated - contact.normal_impulse
	contact.normal_impulse = accumulated
	var normal_pre_a := Vector3(a.vx, 0.0, a.vz)
	var normal_pre_b := Vector3(b.vx, 0.0, b.vz)
	_apply_pair(a, b, lambda, contact.nx, contact.nz)
	_record_pair(contact, result, stage, iteration, "normal", lambda, normal_pre_a, normal_pre_b)
	if contact.speculative:
		# Not touching yet: no friction until the gap has actually closed.
		return absf(lambda) * maxf(a.inv_mass, b.inv_mass)

	var tx := -contact.nz
	var tz := contact.nx
	var tangent_speed := (a.vx - b.vx) * tx + (a.vz - b.vz) * tz
	var limit := config.friction * contact.normal_impulse
	var tangent_lambda := clampf(-tangent_speed / inverse_sum, -cap, cap)
	var tangent_accumulated := clampf(
		contact.tangent_impulse + tangent_lambda, -limit, limit
	)
	tangent_lambda = tangent_accumulated - contact.tangent_impulse
	contact.tangent_impulse = tangent_accumulated
	var tangent_pre_a := Vector3(a.vx, 0.0, a.vz)
	var tangent_pre_b := Vector3(b.vx, 0.0, b.vz)
	_apply_pair(a, b, tangent_lambda, tx, tz)
	_record_pair(contact, result, stage, iteration, "tangent", tangent_lambda, tangent_pre_a, tangent_pre_b, Vector3(tx, 0.0, tz))

	var largest := maxf(absf(lambda), absf(tangent_lambda))
	return largest * maxf(a.inv_mass, b.inv_mass)


## Unbounded-by-cap plastic removal of inward relative normal velocity. Its
## size is bounded by the residual inward speed itself. Locked bodies (blocked
## by the world after final movement) do not move when `respect_locks`.
func _apply_plastic_impulse(
	contact: WorkContact, respect_locks: bool, result: Result,
	stage: String, iteration: int
) -> float:
	var a := contact.a
	var b := contact.b
	var inverse_a := 0.0 if respect_locks and a.locked else a.inv_mass
	var inverse_b := 0.0 if respect_locks and b.locked else b.inv_mass
	var inverse_sum := inverse_a + inverse_b
	if inverse_sum <= 0.0:
		return 0.0
	var normal_speed := _relative_normal_speed(contact)
	if normal_speed >= contact.floor_speed:
		return 0.0
	var lambda := (contact.floor_speed - normal_speed) / inverse_sum
	contact.fallback_impulse += lambda
	var pre_a := Vector3(a.vx, 0.0, a.vz)
	var pre_b := Vector3(b.vx, 0.0, b.vz)
	_apply_pair_inverse(a, b, lambda, contact.nx, contact.nz, inverse_a, inverse_b)
	_record_pair(contact, result, stage, iteration, "plastic", lambda, pre_a, pre_b)
	return lambda * maxf(inverse_a, inverse_b)


func _apply_wall_impulse(
	wall: WallConstraint, capped: bool, result: Result,
	stage: String, iteration: int
) -> float:
	var body := wall.body
	var normal_speed := body.vx * wall.nx + body.vz * wall.nz
	var lambda := (wall.target - normal_speed) * body.mass
	if capped:
		var cap := config.max_delta_v_per_iteration_m_s * body.mass
		lambda = clampf(lambda, -cap, cap)
	var accumulated := maxf(wall.impulse + lambda, 0.0)
	lambda = accumulated - wall.impulse
	wall.impulse = accumulated
	var change := body.inv_mass * lambda
	var pre := Vector3(body.vx, 0.0, body.vz)
	body.vx += change * wall.nx
	body.vz += change * wall.nz
	if not config.capture_response_witnesses:
		return absf(change)
	var post := Vector3(body.vx, 0.0, body.vz)
	if pre == post:
		return absf(change)
	var operation := ResponseOperation.new()
	operation.stage = stage
	operation.kind = "wall"
	operation.iteration = iteration
	operation.impulse_n_s = lambda
	operation.source = "wall_constraint:%d" % body.index
	operation.normal_world = Vector3(wall.nx, 0.0, wall.nz)
	_add_sample(operation, body.id, pre, post)
	result.response_trace.record(operation)
	return absf(change)


func _inward_violations(
	contacts: Array[WorkContact], walls: Array[WallConstraint]
) -> int:
	var count := 0
	for contact in contacts:
		if _violates(contact):
			count += 1
	for wall in walls:
		var speed := wall.body.vx * wall.nx + wall.body.vz * wall.nz
		if speed < wall.target - config.approach_tolerance_m_s:
			count += 1
	return count


## Last-resort saturation fallback for every contact island that still has an
## inward contact. A collinear island (all normals parallel) collapses only
## the shared normal component; any other island takes its full
## momentum-preserving common velocity. The result is kept out of the
## island's barriers. Summation runs in physical order, so the result does not
## depend on labels.
func _collapse_islands(
	contacts: Array[WorkContact], walls: Array[WallConstraint], respect_locks: bool,
	result: Result, stage: String, iteration: int
) -> void:
	var parent := {}
	for contact in contacts:
		parent[contact.a] = parent.get(contact.a, contact.a)
		parent[contact.b] = parent.get(contact.b, contact.b)
		var root_a: WorkBody = _find_root(parent, contact.a)
		var root_b: WorkBody = _find_root(parent, contact.b)
		if root_a != root_b:
			if root_a.id < root_b.id:
				parent[root_b] = root_a
			else:
				parent[root_a] = root_b
	var violating_roots := {}
	for contact in contacts:
		if _violates(contact):
			violating_roots[_find_root(parent, contact.a)] = true
	var members_by_root := {}
	for body: WorkBody in parent.keys():
		var root: WorkBody = _find_root(parent, body)
		if not violating_roots.has(root):
			continue
		if not members_by_root.has(root):
			var fresh: Array[WorkBody] = []
			members_by_root[root] = fresh
		var group: Array[WorkBody] = members_by_root[root]
		group.append(body)
	for root: WorkBody in members_by_root.keys():
		var members: Array[WorkBody] = members_by_root[root]
		members.sort_custom(_body_physical_before)
		var island_contacts: Array[WorkContact] = []
		for contact in contacts:
			if _find_root(parent, contact.a) == root:
				island_contacts.append(contact)
		var axis := _shared_normal_axis(island_contacts)
		var before = null
		if config.capture_response_witnesses:
			before = {}
			for body in members:
				before[body.id] = Vector3(body.vx, 0.0, body.vz)
		if axis != PackedFloat64Array():
			_collapse_along_axis(members, walls, respect_locks, axis[0], axis[1])
		else:
			_collapse_fully(members, walls, respect_locks)
		if not config.capture_response_witnesses:
			continue
		var changed := false
		for body in members:
			if before[body.id] != Vector3(body.vx, 0.0, body.vz):
				changed = true
				break
		if not changed:
			continue
		var operation := ResponseOperation.new()
		operation.stage = stage
		operation.kind = "island_collapse"
		operation.iteration = iteration
		operation.source = "island:%s" % root.id
		for body in members:
			_add_sample(operation, body.id, before[body.id], Vector3(body.vx, 0.0, body.vz))
		result.response_trace.record(operation)
	for contact in contacts:
		if violating_roots.has(_find_root(parent, contact.a)):
			contact.island_collapsed = true


## Canonical unit axis shared by every contact normal of an island, or an
## empty array when the normals are not all parallel.
static func _shared_normal_axis(island_contacts: Array[WorkContact]) -> PackedFloat64Array:
	if island_contacts.is_empty():
		return PackedFloat64Array()
	var ux := island_contacts[0].nx
	var uz := island_contacts[0].nz
	if ux < 0.0 or (ux == 0.0 and uz < 0.0):
		ux = -ux
		uz = -uz
	for contact in island_contacts:
		if absf(contact.nx * ux + contact.nz * uz) < 1.0 - 1e-9:
			return PackedFloat64Array()
	return PackedFloat64Array([ux + 0.0, uz + 0.0])


## Collinear island (a line of cars along one axis): only the component along
## that axis takes the momentum-preserving common value, limited by parallel
## barriers and locks; tangential motion is untouched, so squeezed or stacked
## cars are not glued together along the barrier or the road.
func _collapse_along_axis(
	members: Array[WorkBody], walls: Array[WallConstraint], respect_locks: bool,
	ux: float, uz: float
) -> void:
	var momentum := 0.0
	var total_mass := 0.0
	for body in members:
		momentum += body.mass * (body.vx * ux + body.vz * uz)
		total_mass += body.mass
	var common := momentum / total_mass
	for wall in walls:
		if members.has(wall.body):
			common = _limit_along_axis(common, ux, uz, wall.nx, wall.nz, wall.target)
	if respect_locks:
		for body in members:
			if body.locked:
				common = _limit_along_axis(common, ux, uz, body.lock_nx, body.lock_nz, 0.0)
	for body in members:
		var along := body.vx * ux + body.vz * uz
		body.vx += (common - along) * ux
		body.vz += (common - along) * uz


## Keep `common * u` from violating `v . n >= target` for a barrier normal
## parallel to the axis; other barriers are left to the world recheck.
static func _limit_along_axis(
	common: float, ux: float, uz: float, nx: float, nz: float, target: float
) -> float:
	var alignment := ux * nx + uz * nz
	if absf(alignment) < 1.0 - 1e-9:
		return common
	if common * alignment < target:
		return target / alignment
	return common


## General island: every member takes the momentum-preserving common
## velocity, then that velocity is kept out of the island's barriers.
func _collapse_fully(
	members: Array[WorkBody], walls: Array[WallConstraint], respect_locks: bool
) -> void:
	var momentum_x := 0.0
	var momentum_z := 0.0
	var total_mass := 0.0
	for body in members:
		momentum_x += body.mass * body.vx
		momentum_z += body.mass * body.vz
		total_mass += body.mass
	var common_x := momentum_x / total_mass
	var common_z := momentum_z / total_mass
	for wall in walls:
		if not members.has(wall.body):
			continue
		var speed := common_x * wall.nx + common_z * wall.nz
		if speed < wall.target:
			common_x += (wall.target - speed) * wall.nx
			common_z += (wall.target - speed) * wall.nz
	if respect_locks:
		for body in members:
			if not body.locked:
				continue
			var into := common_x * body.lock_nx + common_z * body.lock_nz
			if into < 0.0:
				common_x -= into * body.lock_nx
				common_z -= into * body.lock_nz
	for body in members:
		body.vx = common_x
		body.vz = common_z


static func _find_root(parent: Dictionary, body: WorkBody) -> WorkBody:
	var current: WorkBody = body
	while parent[current] != current:
		current = parent[current]
	return current


static func _body_physical_before(left: WorkBody, right: WorkBody) -> bool:
	if left.cx != right.cx:
		return left.cx < right.cx
	if left.cz != right.cz:
		return left.cz < right.cz
	return left.id < right.id


# --- Final movement and correction ----------------------------------------


func _integrate_contacting_bodies(
	bodies: Array[WorkBody],
	contacts: Array[WorkContact],
	walls: Array[WallConstraint],
	world: CarContactWorldProbe,
	result: Result
) -> void:
	# Piecewise movement starts at the earliest contact that actually changed
	# the body's velocity; a body moved only by a wall constraint keeps the
	# earliest detected contact time its speculative gap was measured from.
	var response_toi := {}
	for contact in contacts:
		if _contact_changed_velocity(contact):
			contact.a.involved = true
			contact.b.involved = true
			response_toi[contact.a] = minf(response_toi.get(contact.a, 1.0), contact.toi)
			response_toi[contact.b] = minf(response_toi.get(contact.b, 1.0), contact.toi)
	for wall in walls:
		if wall.impulse > 0.0:
			wall.body.involved = true
	for body in bodies:
		if not body.involved:
			continue
		if response_toi.has(body):
			body.toi = response_toi[body]
		body.moved = true
		var base := _slide_move(
			world, result, body, MotorBodyAdapter.basis_from_heading(body.h0),
			body.cx, body.cz, body.dx * body.toi, body.dz * body.toi
		)
		var remaining := (1.0 - body.toi) * DT
		var end := _slide_move(
			world, result, body, MotorBodyAdapter.basis_from_heading(body.h1),
			base[0], base[1], body.vx * remaining, body.vz * remaining
		)
		body.px = end[0]
		body.pz = end[1]


func _contact_changed_velocity(contact: WorkContact) -> bool:
	return (
		contact.normal_impulse > 0.0
		or contact.tangent_impulse != 0.0
		or contact.fallback_impulse > 0.0
		or contact.island_collapsed
	)


## Bounded world-safe move from (x, z): sweep the motion; on a hit keep the
## reachable part, drop the into-surface component of the rest and sweep that
## once more. A car pressed on a barrier therefore still slides along it
## instead of losing the whole tick to a sub-tolerance inward component.
## Returns the end point as [x, z].
func _slide_move(
	world: CarContactWorldProbe, result: Result, body: WorkBody, basis: Basis,
	x: float, z: float, motion_x: float, motion_z: float
) -> PackedFloat64Array:
	if motion_x == 0.0 and motion_z == 0.0:
		return PackedFloat64Array([x, z])
	var y := body.cy + body.dy
	var hit := _probe(
		world, result, body, Transform3D(basis, Vector3(x, y, z)),
		Vector3(motion_x, 0.0, motion_z)
	)
	if not hit.is_hit():
		return PackedFloat64Array([x + motion_x, z + motion_z])
	var end_x := x + motion_x * hit.fraction
	var end_z := z + motion_z * hit.fraction
	var normal := _blocking_normal(hit, motion_x, motion_z)
	_world_clamp(body, normal, result)
	var rest_x := motion_x * (1.0 - hit.fraction)
	var rest_z := motion_z * (1.0 - hit.fraction)
	var into := rest_x * normal.x + rest_z * normal.y
	if into < 0.0:
		rest_x -= into * normal.x
		rest_z -= into * normal.y
	if rest_x == 0.0 and rest_z == 0.0:
		return PackedFloat64Array([end_x, end_z])
	var slide := _probe(
		world, result, body, Transform3D(basis, Vector3(end_x, y, end_z)),
		Vector3(rest_x, 0.0, rest_z)
	)
	if slide.is_hit():
		_world_clamp(body, _blocking_normal(slide, rest_x, rest_z), result)
	return PackedFloat64Array([end_x + rest_x * slide.fraction, end_z + rest_z * slide.fraction])


## Road-plane unit normal of a blocking hit; when the backend supplies none,
## the reverse motion direction is the conservative stand-in.
static func _blocking_normal(hit: CarContactWorldProbe.WorldHit, motion_x: float, motion_z: float) -> Vector2:
	var normal := _planar_unit(hit.normal_world)
	if normal != Vector2.ZERO:
		return normal
	var length := sqrt(motion_x * motion_x + motion_z * motion_z)
	return Vector2(-motion_x / length, -motion_z / length)


## Remove the into-wall velocity component after the world blocked a move,
## and treat the body as immovable for later corrections.
func _world_clamp(body: WorkBody, normal: Vector2, result: Result) -> void:
	body.world_clamped = true
	body.locked = true
	result.world_clamps += 1
	body.lock_nx = normal.x
	body.lock_nz = normal.y
	var speed := body.vx * normal.x + body.vz * normal.y
	if speed < 0.0:
		var pre := Vector3(body.vx, 0.0, body.vz)
		body.vx -= speed * normal.x
		body.vz -= speed * normal.y
		if not config.capture_response_witnesses:
			return
		var operation := ResponseOperation.new()
		operation.stage = "world"
		operation.kind = "world_clamp"
		operation.source = "world_clamp:%d" % body.index
		operation.normal_world = Vector3(normal.x, 0.0, normal.y)
		_add_sample(operation, body.id, pre, Vector3(body.vx, 0.0, body.vz))
		result.response_trace.record(operation)


## Returns every overlap left at the final poses (depth > 0), for residual
## reporting and the final inward-velocity safety pass.
func _correct_positions(
	bodies: Array[WorkBody],
	contacts: Array[WorkContact],
	world: CarContactWorldProbe,
	result: Result
) -> Array[WorkContact]:
	var contact_by_pair := {}
	for contact in contacts:
		contact_by_pair[_pair_key(contact.a, contact.b)] = contact
	# One scan of the current poses serves a pass and, when that pass has
	# nothing to correct, the residual report below: overlaps deeper than the
	# slop are exactly the deeper part of the depth > 0 scan, in the same
	# physical order, and no body has moved in between.
	var remaining: Array[WorkContact] = []
	var remaining_current := false
	for correction_pass in range(config.max_correction_passes):
		remaining = _end_overlaps(bodies, 0.0)
		remaining_current = true
		var overlaps: Array[WorkContact] = []
		for overlap in remaining:
			if overlap.depth > config.contact_slop_m:
				overlaps.append(overlap)
		if overlaps.is_empty():
			break
		remaining_current = false
		result.correction_passes = correction_pass + 1
		if correction_pass == 0:
			for overlap in overlaps:
				if not contact_by_pair.has(_pair_key(overlap.a, overlap.b)):
					result.late_overlap_pairs += 1
		# Positional sequential solve on the linearized overlaps; no world query.
		for body in bodies:
			body.offset_x = 0.0
			body.offset_z = 0.0
		for iteration in range(POSITION_SOLVER_ITERATIONS):
			var forward := iteration % 2 == 0
			for k in range(overlaps.size()):
				var overlap := overlaps[k if forward else overlaps.size() - 1 - k]
				var a := overlap.a
				var b := overlap.b
				var inverse_a := 0.0 if a.locked else a.inv_mass
				var inverse_b := 0.0 if b.locked else b.inv_mass
				var inverse_sum := inverse_a + inverse_b
				if inverse_sum <= 0.0:
					continue
				var achieved := (
					(a.offset_x - b.offset_x) * overlap.nx
					+ (a.offset_z - b.offset_z) * overlap.nz
				)
				var lambda := (overlap.depth - config.contact_slop_m - achieved) / inverse_sum
				var accumulated := maxf(overlap.position_impulse + lambda, 0.0)
				lambda = accumulated - overlap.position_impulse
				overlap.position_impulse = accumulated
				var step_a := inverse_a * lambda
				var step_b := inverse_b * lambda
				a.offset_x += step_a * overlap.nx
				a.offset_z += step_a * overlap.nz
				b.offset_x -= step_b * overlap.nx
				b.offset_z -= step_b * overlap.nz
		for overlap in overlaps:
			if overlap.position_impulse <= 0.0:
				continue
			var key := _pair_key(overlap.a, overlap.b)
			if contact_by_pair.has(key):
				(contact_by_pair[key] as WorkContact).corrected = true
		for body in bodies:
			var offset_x := body.offset_x
			var offset_z := body.offset_z
			if offset_x == 0.0 and offset_z == 0.0:
				continue
			var length := sqrt(offset_x * offset_x + offset_z * offset_z)
			var allowance := minf(
				config.max_correction_per_pass_m,
				config.max_total_correction_m - body.correction_length
			)
			if allowance <= 0.0:
				result.correction_saturated = true
				continue
			if length > allowance:
				offset_x *= allowance / length
				offset_z *= allowance / length
				length = allowance
				result.correction_saturated = true
			var end := _slide_move(
				world, result, body, MotorBodyAdapter.basis_from_heading(body.h1),
				body.px, body.pz, offset_x, offset_z
			)
			offset_x = end[0] - body.px
			offset_z = end[1] - body.pz
			length = sqrt(offset_x * offset_x + offset_z * offset_z)
			body.px = end[0]
			body.pz = end[1]
			body.correction_x += offset_x
			body.correction_z += offset_z
			body.correction_length += length
			body.max_pass_correction = maxf(body.max_pass_correction, length)
			body.moved = true

	if not remaining_current:
		remaining = _end_overlaps(bodies, 0.0)
	for overlap in remaining:
		overlap.a.residual = maxf(overlap.a.residual, overlap.depth)
		overlap.b.residual = maxf(overlap.b.residual, overlap.depth)
		if overlap.depth > config.contact_slop_m + 1e-6:
			result.correction_saturated = true
	return remaining


## Overlaps at the final poses, deeper than `minimum_depth`, in physical order.
## Reuses `WorkContact` as a carrier for the static normal and depth.
func _end_overlaps(bodies: Array[WorkBody], minimum_depth: float) -> Array[WorkContact]:
	var overlaps: Array[WorkContact] = []
	for i in range(bodies.size()):
		var a := bodies[i]
		if not a.enabled:
			continue
		for j in range(i + 1, bodies.size()):
			var b := bodies[j]
			if not b.enabled:
				continue
			var a_y := a.cy + a.dy
			var b_y := b.cy + b.dy
			if absf(b_y - a_y) >= a.half_height + b.half_height:
				continue
			var reach := a.reach + b.reach
			var offset_x := b.px - a.px
			var offset_z := b.pz - a.pz
			if offset_x * offset_x + offset_z * offset_z >= reach * reach:
				continue
			var separation := _static_separation(
				a.px, a.pz, a.sin1, a.cos1, a.half_width, a.half_length,
				b.px, b.pz, b.sin1, b.cos1, b.half_width, b.half_length,
				(b.px - b.cx) - (a.px - a.cx), (b.pz - b.cz) - (a.pz - a.cz)
			)
			if not separation.overlapping or separation.depth <= minimum_depth:
				continue
			var overlap := WorkContact.new()
			overlap.a = a
			overlap.b = b
			overlap.depth = separation.depth
			var sign_toward_a := _orientation_sign(separation.dist, separation.rel)
			overlap.nx = sign_toward_a * separation.ux
			overlap.nz = sign_toward_a * separation.uz
			_contact_point(
				overlap, a.px, a.pz, a.sin1, a.cos1, a.half_width, a.half_length,
				b.px, b.pz, b.sin1, b.cos1, b.half_width, b.half_length
			)
			_set_sort_key(overlap)
			overlaps.append(overlap)
	overlaps.sort_custom(_contact_before)
	return overlaps


## After movement and correction, no detected contact and no remaining
## overlap may keep inward relative velocity. Bounded plastic sweeps treat
## world-locked bodies as immovable so they cannot push a car back into a
## barrier; anything still inward collapses its island, keeping the common
## velocity out of every member's barrier. Whatever survives is counted.
func _final_inward_safety(
	contacts: Array[WorkContact], final_overlaps: Array[WorkContact], result: Result
) -> void:
	var pairs: Array[WorkContact] = []
	var seen := {}
	for contact in contacts:
		pairs.append(contact)
		seen[_pair_key(contact.a, contact.b)] = true
	for overlap in final_overlaps:
		if overlap.depth > config.contact_slop_m and not seen.has(_pair_key(overlap.a, overlap.b)):
			pairs.append(overlap)
	pairs.sort_custom(_contact_before)
	for safety_pass in range(PLASTIC_FALLBACK_SWEEPS):
		if not _any_violation(pairs):
			break
		var forward := safety_pass % 2 == 0
		for k in range(pairs.size()):
			var pair := pairs[k if forward else pairs.size() - 1 - k]
			if _violates(pair) and _apply_plastic_impulse(pair, true, result, "final_safety", safety_pass) > 0.0:
				result.final_safety_impulses += 1
	if _any_violation(pairs):
		var empty_walls: Array[WallConstraint] = []
		_collapse_islands(pairs, empty_walls, true, result, "final_safety", -1)
		result.final_safety_collapses += 1
	for pair in pairs:
		if _violates(pair):
			result.unresolved_inward_pairs += 1


func _violates(contact: WorkContact) -> bool:
	return (
		_relative_normal_speed(contact)
		< contact.floor_speed - config.approach_tolerance_m_s
	)


func _any_violation(contacts: Array[WorkContact]) -> bool:
	for contact in contacts:
		if _violates(contact):
			return true
	return false


# --- Ordered response evidence ------------------------------------------------


func _record_pair(
	contact: WorkContact, result: Result, stage: String, iteration: int,
	kind: String, impulse: float, pre_a: Vector3, pre_b: Vector3,
	direction := Vector3.ZERO
) -> void:
	if not config.capture_response_witnesses:
		return
	var post_a := Vector3(contact.a.vx, 0.0, contact.a.vz)
	var post_b := Vector3(contact.b.vx, 0.0, contact.b.vz)
	if pre_a == post_a and pre_b == post_b:
		return
	var operation := ResponseOperation.new()
	operation.stage = stage
	operation.kind = kind
	operation.iteration = iteration
	operation.contact_index = contact.source_index
	operation.attributed = contact.source_index >= 0
	operation.id_a = contact.a.id
	operation.id_b = contact.b.id
	operation.point_world = Vector3(contact.px, contact.py, contact.pz)
	operation.normal_world = Vector3(contact.nx, 0.0, contact.nz) if direction == Vector3.ZERO else direction
	operation.impulse_n_s = impulse
	operation.source = "pair" if operation.attributed else "late_overlap"
	_add_sample(operation, contact.a.id, pre_a, post_a)
	_add_sample(operation, contact.b.id, pre_b, post_b)
	result.response_trace.record(operation)


func _add_sample(
	operation: ResponseOperation, car_id: String, pre: Vector3, post: Vector3
) -> void:
	var sample := VelocitySample.new()
	sample.car_id = car_id
	sample.pre_velocity_world_m_s = pre
	sample.post_velocity_world_m_s = post
	operation.samples.append(sample)


# --- Output ------------------------------------------------------------------


func _emit(
	bodies: Array[WorkBody],
	contacts: Array[WorkContact],
	_walls: Array[WallConstraint],
	result: Result
) -> void:
	var emitted: Array[WorkContact] = []
	for contact in contacts:
		if contact.speculative and not _contact_changed_velocity(contact):
			continue
		emitted.append(contact)
	var contact_counts := {}
	for contact in emitted:
		contact_counts[contact.a] = int(contact_counts.get(contact.a, 0)) + 1
		contact_counts[contact.b] = int(contact_counts.get(contact.b, 0)) + 1
	for body in bodies:
		var outcome := ParticipantOutcome.new()
		outcome.id = body.id
		outcome.hull_size_m = body.hull
		outcome.start_origin_m = body.start_origin
		outcome.proposed_displacement_m = body.proposed_displacement
		outcome.pre_response_velocity_m_s = body.proposed_velocity
		outcome.final_heading_rad = body.h1
		outcome.contact_count = int(contact_counts.get(body, 0))
		outcome.world_clamped = body.world_clamped
		outcome.residual_overlap_m = body.residual
		outcome.needs_recovery = body.residual > config.recovery_overlap_m
		outcome.max_pass_correction_m = body.max_pass_correction
		# Computed components add +0.0 so a negative zero never leaks into an
		# output; untouched outputs are the caller's vectors bit for bit.
		outcome.correction_m = Vector3(body.correction_x + 0.0, 0.0, body.correction_z + 0.0)
		if body.moved:
			outcome.accepted_displacement_m = Vector3(
				(body.px - body.cx) + 0.0, body.proposed_displacement.y,
				(body.pz - body.cz) + 0.0
			)
		else:
			outcome.accepted_displacement_m = body.proposed_displacement
		if body.vx == body.proposed_velocity.x and body.vz == body.proposed_velocity.z:
			outcome.final_velocity_m_s = body.proposed_velocity
		else:
			outcome.final_velocity_m_s = Vector3(
				body.vx + 0.0, body.proposed_velocity.y, body.vz + 0.0
			)
		outcome.imparted_motion_m = (
			outcome.accepted_displacement_m - outcome.proposed_displacement_m
		)
		outcome.touched = (
			outcome.accepted_displacement_m != outcome.proposed_displacement_m
			or outcome.final_velocity_m_s != body.proposed_velocity
		)
		result.outcomes.append(outcome)
	for contact in emitted:
		var record := Contact.new()
		record.id_a = contact.a.id
		record.id_b = contact.b.id
		record.index_a = contact.a.index
		record.index_b = contact.b.index
		record.toi_fraction = contact.toi
		record.initially_overlapping = contact.initially_overlapping
		record.initial_depth_m = contact.depth
		record.speculative = contact.speculative
		record.speculative_gap_m = contact.gap
		record.normal_world = Vector3(contact.nx + 0.0, 0.0, contact.nz + 0.0)
		record.point_world = Vector3(
			contact.px + 0.0, contact.py + 0.0, contact.pz + 0.0
		)
		record.approach_speed_m_s = contact.approach
		record.normal_impulse_n_s = contact.normal_impulse
		record.tangent_impulse_n_s = contact.tangent_impulse
		record.fallback_impulse_n_s = contact.fallback_impulse
		record.corrected = contact.corrected
		record.residual_approach_m_s = maxf(
			0.0, contact.floor_speed - _relative_normal_speed(contact)
		)
		record.responded = _contact_changed_velocity(contact) or contact.corrected
		result.contacts.append(record)


# --- Shared math -------------------------------------------------------------


## Four candidate axes (two per hull), each canonicalized to a unique sign so
## the same physical axis is identical whichever hull contributed it.
static func _pair_axes(
	a_sin: float, a_cos: float, b_sin: float, b_cos: float
) -> PackedFloat64Array:
	var raw := PackedFloat64Array([
		a_cos, a_sin, a_sin, -a_cos, b_cos, b_sin, b_sin, -b_cos,
	])
	for axis in range(4):
		var ux := raw[axis * 2]
		var uz := raw[axis * 2 + 1]
		if ux < 0.0 or (ux == 0.0 and uz < 0.0):
			ux = -ux
			uz = -uz
		# Adding +0.0 turns a negative zero into +0.0.
		raw[axis * 2] = ux + 0.0
		raw[axis * 2 + 1] = uz + 0.0
	return raw


## Projection half-length of a box on a unit axis. Right is (cos, sin) and
## forward is (sin, -cos) in world XZ for heading h.
static func _radius(
	half_width: float, half_length: float, s: float, c: float, ux: float, uz: float
) -> float:
	return half_width * absf(c * ux + s * uz) + half_length * absf(s * ux - c * uz)


static func _box_vertices(
	x: float, z: float, s: float, c: float, half_width: float, half_length: float
) -> PackedFloat64Array:
	var right_x := c * half_width
	var right_z := s * half_width
	var forward_x := s * half_length
	var forward_z := -c * half_length
	return PackedFloat64Array([
		x + right_x + forward_x, z + right_z + forward_z,
		x + right_x - forward_x, z + right_z - forward_z,
		x - right_x + forward_x, z - right_z + forward_z,
		x - right_x - forward_x, z - right_z - forward_z,
	])


static func _axis_before(ux: float, uz: float, vx: float, vz: float) -> bool:
	if ux != vx:
		return ux < vx
	return uz < vz


## Sign that turns a canonical axis into the normal pointing from B into A.
## `dist` is B's centre offset from A's along the axis. An exactly zero offset
## uses the relative motion, which flips with the roles; with no motion either
## the configuration is coincident and A takes the positive side.
static func _orientation_sign(dist: float, rel: float) -> float:
	if dist > 0.0:
		return -1.0
	if dist < 0.0:
		return 1.0
	if rel > 0.0:
		return 1.0
	if rel < 0.0:
		return -1.0
	return 1.0


static func _relative_normal_speed(contact: WorkContact) -> float:
	return (
		(contact.a.vx - contact.b.vx) * contact.nx
		+ (contact.a.vz - contact.b.vz) * contact.nz
	)


## Apply `lambda` along (nx, nz) to A and its negation to B. The scalar
## products are formed before the direction so the computation stays exact
## under role swap.
static func _apply_pair(
	a: WorkBody, b: WorkBody, lambda: float, nx: float, nz: float
) -> void:
	_apply_pair_inverse(a, b, lambda, nx, nz, a.inv_mass, b.inv_mass)


static func _apply_pair_inverse(
	a: WorkBody, b: WorkBody, lambda: float, nx: float, nz: float,
	inverse_a: float, inverse_b: float
) -> void:
	if lambda == 0.0:
		return
	var change_a := inverse_a * lambda
	var change_b := inverse_b * lambda
	a.vx += change_a * nx
	a.vz += change_a * nz
	b.vx -= change_b * nx
	b.vz -= change_b * nz


static func _pair_key(a: WorkBody, b: WorkBody) -> int:
	return a.index * MAX_PARTICIPANTS + b.index


## Probe wrapper: a nonfinite or out-of-range answer is a fault and is treated
## as fully blocked, the safe direction for an authoritative world check.
func _probe(
	world: CarContactWorldProbe, result: Result, body: WorkBody, from: Transform3D, motion: Vector3
) -> CarContactWorldProbe.WorldHit:
	result.probe_calls += 1
	var hit := world.cast_hull(body.id, body.hull, from, motion)
	var safe := CarContactWorldProbe.WorldHit.new()
	if hit == null or not is_finite(hit.fraction) or not _finite3(hit.normal_world):
		result.probe_faults += 1
		safe.fraction = 0.0
		return safe
	if hit.fraction < 0.0 or hit.fraction > 1.0:
		result.probe_faults += 1
		safe.fraction = 0.0
		return safe
	safe.fraction = hit.fraction
	safe.normal_world = hit.normal_world
	return safe


static func _planar_unit(normal: Vector3) -> Vector2:
	var x := float(normal.x)
	var z := float(normal.z)
	var length := sqrt(x * x + z * z)
	if not is_finite(length) or length < MIN_NORMAL_LENGTH:
		return Vector2.ZERO
	return Vector2(x / length, z / length)


static func _finite3(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)


static func _refuse(result: Result, reason: String) -> Result:
	result.ok = false
	result.reason = reason
	result.outcomes.clear()
	result.contacts.clear()
	result.discard_response_trace("resolver refused: " + reason)
	return result
