class_name RaceMotionTick
extends RefCounted
## One transactional shared-world motion/contact tick for active race cars.
##
## Callers own the motor, support state and commands. They supply an immutable
## tick-start snapshot plus motor-proposed world transforms and velocities.
## This component plans every car against the static world from that shared
## snapshot, calls CarCarResolver once, rechecks resolver motion through the
## same static-only typed probe, then commits each body once in stable ID order.
## Resolver travel and positional correction remain separate in the published
## trajectory so progress consumers can exclude correction and depenetration.
##
## The component never integrates velocity. Body velocity is not written;
## `Result.cars` publishes the authoritative post-contact velocity for the
## caller to commit to its own state. Engine racer masks must be zero. Static
## queries and commits use only the explicit RaceWorldPhysics static mask.
## This is the J24 tick slice, not RaceSimulation/RaceWorld integration.

const SCHEMA := "roadstorm.race_motion_tick.v1"
const TickProfiler := preload("res://src/race/race_tick_profiler.gd")
const PHASE_TRAVEL := 0
const PHASE_CORRECTION := 1
const MAX_SLIDE_LEGS := 2
const INSIDE_START_REASON := "chained leg starts inside static geometry"

enum Status {
	COMMITTED,
	REFUSED_INVALID_INPUT,
	REFUSED_STATIC_PLAN,
	REFUSED_RESOLVER,
	REFUSED_PROBE,
	REFUSED_FINAL_PLAN,
	FAILED_COMMIT,
	REFUSED_OVERLAPPING_COMMIT_START,
}

class CarInput extends RefCounted:
	## Stable semantic ID. It defines commit and publication order.
	var id := ""
	var body: CharacterBody3D
	var hull_shape: BoxShape3D
	var tick_start_transform := Transform3D()
	var proposed_transform := Transform3D()
	var proposed_velocity_m_s := Vector3.ZERO
	var mass_kg := 0.0
	var start_heading_rad := 0.0
	var proposed_heading_rad := 0.0
	var active := true
	var contact_enabled := true
	## Reset/respawn immunity suppresses every car-car pair, not static motion.
	var respawn_immune := false

class TravelSegment extends RefCounted:
	var phase := PHASE_TRAVEL
	var from_transform := Transform3D()
	var to_transform := Transform3D()
	var motion_m := Vector3.ZERO
	var fraction := 1.0
	var contact := false
	var contact_point := Vector3.ZERO
	var contact_normal := Vector3.ZERO
	var collider_id := -1
	var shape_index := -1

class WallWitness extends RefCounted:
	var car_id := ""
	var phase := PHASE_TRAVEL
	var segment_index := -1
	var point_world := Vector3.ZERO
	var normal_world := Vector3.ZERO
	var collider_id := -1
	var shape_index := -1

class PairWitness extends RefCounted:
	## Resolver contact in its canonical physical processing order.
	var contact: CarCarResolver.Contact
	var start_frame_a := Transform3D()
	var start_frame_b := Transform3D()
	var final_frame_a := Transform3D()
	var final_frame_b := Transform3D()
	var pre_velocity_a_world_m_s := Vector3.ZERO
	var pre_velocity_b_world_m_s := Vector3.ZERO
	var post_velocity_a_world_m_s := Vector3.ZERO
	var post_velocity_b_world_m_s := Vector3.ZERO

class CarResult extends RefCounted:
	var id := ""
	var status: Status = Status.REFUSED_INVALID_INPUT
	var reason := ""
	var start_transform := Transform3D()
	var proposed_transform := Transform3D()
	var final_transform := Transform3D()
	var proposed_velocity_m_s := Vector3.ZERO
	var final_velocity_m_s := Vector3.ZERO
	var contact_enabled := true
	var initial_plan: RaceWorldPhysics.Plan
	## The along-wall continuation of a wall-blocked initial plan, or null
	## (see _plan_initial_slide()).
	var initial_slide_plan: RaceWorldPhysics.Plan
	var resolver_outcome: CarCarResolver.ParticipantOutcome
	var travel_plans: Array[RaceWorldPhysics.Plan] = []
	var correction_plans: Array[RaceWorldPhysics.Plan] = []
	var ordered_segments: Array[TravelSegment] = []
	var wall_witnesses: Array[WallWitness] = []
	var accepted_travel_m := Vector3.ZERO
	var accepted_correction_m := Vector3.ZERO
	var accepted_displacement_m := Vector3.ZERO
	var commit_result: RaceWorldPhysics.CommitResult

class Failure extends RefCounted:
	var car_id := ""
	var phase := ""
	var reason := ""

class Result extends RefCounted:
	var schema := SCHEMA
	var tick_index := -1
	var status: Status = Status.REFUSED_INVALID_INPUT
	var ok := false
	var reason := ""
	var rolled_back := false
	var inactive_count := 0
	var cars: Array[CarResult] = []
	var failures: Array[Failure] = []
	var pair_witnesses: Array[PairWitness] = []
	var wall_witnesses: Array[WallWitness] = []
	var resolver_result: CarCarResolver.Result
	var response_witnesses: Array[CarCarResolver.ResponseOperation] = []
	var response_witness_digest := ""
	var probe_calls := 0
	var probe_faults := 0
	var prediction_commit_discrepancy_m := 0.0

	func car_for(car_id: String) -> CarResult:
		for car in cars:
			if car.id == car_id:
				return car
		return null

	func refuse(p_status: Status, p_reason: String) -> void:
		status = p_status
		ok = false
		reason = p_reason
		response_witnesses.clear()
		response_witness_digest = ""
		if resolver_result != null:
			resolver_result.discard_response_trace("motion tick refused: " + p_reason)

# An initial plan, its along-wall slide (or null) and, for a cached PLANNED
# plan, the exact inputs both were computed from.
class _CachedPlan extends RefCounted:
	var body: CharacterBody3D
	var hull_shape: BoxShape3D
	var hull_size := Vector3.ZERO
	var start_transform := Transform3D()
	var proposed_transform := Transform3D()
	var plan: RaceWorldPhysics.Plan
	var slide_plan: RaceWorldPhysics.Plan

class _Prepared extends RefCounted:
	var input: CarInput
	var initial_plan: RaceWorldPhysics.Plan
	var slide_plan: RaceWorldPhysics.Plan
	var participant: CarCarResolver.Participant
	var car_result: CarResult
	var travel_plans: Array[RaceWorldPhysics.Plan] = []
	var correction_plans: Array[RaceWorldPhysics.Plan] = []
	# True once the travel and correction slide legs are planned.
	var final_planned := false
	# _final_leg_key() of the inputs those legs were planned from, kept when
	# the submission is refused in its final phase.
	var final_key := PackedByteArray()

var world_config: RaceWorldPhysics.Config
var resolver_config: CarCarResolver.Config
var _last_plan_error := ""
# Development-only phase timing; null outside an explicitly profiled tick.
var _profiler: TickProfiler = null
var _reuse_initial_plans := false
var _initial_plan_cache := {}
# The cars of the latest submission refused in its final phase, kept while
# plan reuse is enabled. Holding the existing records costs nothing on the
# first submission of a tick.
var _refused_final_items: Array[_Prepared] = []

func _init(
	p_world_config: RaceWorldPhysics.Config,
	p_resolver_config: CarCarResolver.Config = null
) -> void:
	world_config = p_world_config
	if world_config == null:
		world_config = RaceWorldPhysics.Config.new()
	resolver_config = p_resolver_config
	if resolver_config == null:
		resolver_config = CarCarResolver.Config.new()

## Attach (or detach with null) development phase timing for later ticks.
## Timing reads only the clock and never changes a tick result.
func set_tick_profiler(p_profiler: TickProfiler) -> void:
	_profiler = p_profiler

## Reuse static plans across resubmissions of one race tick, such as a yaw
## retry or an invalid-world recovery. While enabled, the caller guarantees
## that static geometry and `world_config` do not change. Plans are not
## mutated after planning, including by a commit. Disabling clears what was
## kept.
## - Initial plans and their along-wall slides are reused while the body and
##   hull are the same objects and the hull size, body pose and proposed
##   transform are bit-identical to those the plan was computed from (a
##   signed-zero difference counts).
## - The final-phase slide legs of a submission refused in its final phase
##   are reused for a car whose body, hull and hull size, tick-start
##   transform, start heading, resolver travel, correction and final heading
##   are bit-identical to those its legs were planned from
##   (`_final_leg_key()`; a signed-zero difference counts). The proposed
##   transform is not compared: the legs are planned from the resolver
##   outcome.
func set_initial_plan_reuse(p_enabled: bool) -> void:
	_reuse_initial_plans = p_enabled
	_initial_plan_cache.clear()
	_refused_final_items = []

func validation_error() -> String:
	if world_config == null or not world_config.is_valid():
		return "invalid RaceWorldPhysics.Config"
	if resolver_config == null:
		return "invalid CarCarResolver.Config: null"
	var resolver_error := resolver_config.validation_error()
	if not resolver_error.is_empty():
		return "invalid CarCarResolver.Config: " + resolver_error
	return ""

## Resolve and commit one tick. `cars` may contain inactive records; they are
## counted and left untouched. Active records are validated and canonicalized
## before any query. `probe_override` is an explicit backend seam for labs;
## production callers normally leave it null so RaceMotionProbe uses Jolt.
func tick(
	cars: Array[RaceMotionTick.CarInput],
	tick_index: int,
	probe_override: CarContactWorldProbe = null
) -> Result:
	var result := Result.new()
	result.tick_index = tick_index
	var config_error := validation_error()
	if not config_error.is_empty():
		return _refuse(result, Status.REFUSED_INVALID_INPUT, config_error)
	if tick_index < 0:
		return _refuse(result, Status.REFUSED_INVALID_INPUT, "tick_index must be nonnegative")

	var active: Array[CarInput] = []
	var seen := {}
	for raw in cars:
		if not (raw is CarInput):
			return _refuse(result, Status.REFUSED_INVALID_INPUT, "cars must contain CarInput records")
		var car := raw as CarInput
		if not car.active:
			result.inactive_count += 1
			continue
		var input_error := _input_error(car)
		if not input_error.is_empty():
			return _refuse(result, Status.REFUSED_INVALID_INPUT, input_error)
		if seen.has(car.id):
			return _refuse(result, Status.REFUSED_INVALID_INPUT, "duplicate active car id " + car.id)
		seen[car.id] = true
		active.append(car)
	if active.size() > CarCarResolver.MAX_PARTICIPANTS:
		return _refuse(result, Status.REFUSED_INVALID_INPUT, "too many active cars")
	active.sort_custom(func(left: CarInput, right: CarInput) -> bool: return left.id < right.id)

	var prepared: Array[_Prepared] = []
	var participants: Array[CarCarResolver.Participant] = []
	for car in active:
		var item := _Prepared.new()
		item.input = car
		var static_entry := _initial_entry(car)
		item.initial_plan = static_entry.plan
		if item.initial_plan.status != RaceWorldPhysics.Status.PLANNED:
			return _refuse(result, Status.REFUSED_STATIC_PLAN,
				"%s: %s" % [car.id, item.initial_plan.reason])
		item.slide_plan = static_entry.slide_plan
		var participant := CarCarResolver.Participant.new()
		participant.id = car.id
		participant.mass_kg = car.mass_kg
		participant.hull_size_m = car.hull_shape.size
		participant.start_origin_m = car.tick_start_transform.origin
		participant.start_heading_rad = car.start_heading_rad
		participant.proposed_heading_rad = car.proposed_heading_rad
		participant.proposed_displacement_m = item.initial_plan.accepted_motion_m
		if item.slide_plan != null:
			participant.proposed_displacement_m += item.slide_plan.accepted_motion_m
		participant.proposed_velocity_m_s = static_velocity(
			item.initial_plan, item.slide_plan, car.proposed_velocity_m_s
		)
		participant.contact_enabled = car.contact_enabled and not car.respawn_immune
		item.participant = participant
		participants.append(participant)
		prepared.append(item)
	if _profiler != null:
		_profiler.lap(TickProfiler.Phase.STATIC_PLAN)

	# Exactly one coordinated solve per nonempty tick, from the shared snapshot.
	if not prepared.is_empty():
		var probe := probe_override
		if probe == null:
			var jolt_probe := RaceMotionProbe.new()
			jolt_probe.configure(active, world_config)
			probe = jolt_probe
		var resolver := CarCarResolver.new(resolver_config)
		result.resolver_result = resolver.resolve(participants, probe)
		result.probe_calls = result.resolver_result.probe_calls
		result.probe_faults = result.resolver_result.probe_faults
		if not result.resolver_result.ok:
			return _refuse(result, Status.REFUSED_RESOLVER, result.resolver_result.reason)
		if result.resolver_result.probe_faults > 0:
			return _refuse(result, Status.REFUSED_PROBE,
				"static-world resolver probe failed %d time(s); solve failed closed" % result.resolver_result.probe_faults)
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.PAIR_RESOLVER)
		for item in prepared:
			var final_error := _plan_final_phases(item, result.resolver_result)
			if not final_error.is_empty():
				if _reuse_initial_plans:
					_keep_refused_final(prepared)
				return _refuse(result, Status.REFUSED_FINAL_PLAN, final_error)
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.FINAL_PLAN)
	else:
		result.status = Status.COMMITTED
		result.ok = true
		return result

	# No body has moved before this loop. A failed commit rolls every body back
	# to its captured tick-start transform, including earlier stable-ID commits.
	for item in prepared:
		var car := item.input
		var session := RaceWorldPhysics.Session.new(car.body, car.hull_shape, world_config)
		var plans: Array[RaceWorldPhysics.Plan] = []
		plans.append_array(item.travel_plans)
		plans.append_array(item.correction_plans)
		var commit := session.commit_plans(plans)
		item.car_result.commit_result = commit
		result.prediction_commit_discrepancy_m = maxf(
			result.prediction_commit_discrepancy_m,
			commit.prediction_commit_discrepancy_m
		)
		if commit.status != RaceWorldPhysics.Status.COMMITTED:
			_rollback(prepared)
			result.rolled_back = true
			var refusal := Status.REFUSED_OVERLAPPING_COMMIT_START \
				if commit.status == RaceWorldPhysics.Status.REFUSED_OVERLAPPING_COMMIT_START else Status.FAILED_COMMIT
			return _refuse(result, refusal, "%s: %s" % [car.id, commit.reason])
		if not car.body.global_transform.is_equal_approx(item.car_result.final_transform):
			_rollback(prepared)
			result.rolled_back = true
			return _refuse(result, Status.FAILED_COMMIT,
				"%s: committed body pose differs from published trajectory" % car.id)
		if car.body.collision_mask != 0:
			_rollback(prepared)
			result.rolled_back = true
			return _refuse(result, Status.FAILED_COMMIT,
				"%s: engine collision mask was not restored to zero" % car.id)

	for item in prepared:
		var car_result := item.car_result
		car_result.status = Status.COMMITTED
		car_result.final_transform = item.input.body.global_transform
		car_result.accepted_displacement_m = (
			car_result.final_transform.origin - car_result.start_transform.origin
		)
		result.cars.append(car_result)
		result.wall_witnesses.append_array(car_result.wall_witnesses)
	_build_pair_witnesses(result)
	if resolver_config.capture_response_witnesses:
		var committed_trace := CarCarResolver.ResponseTrace.new()
		committed_trace.operations = result.resolver_result.response_trace.operations
		result.resolver_result.response_trace = null
		for operation in committed_trace.operations:
			operation.committed = true
			operation.tick_index = tick_index
		result.response_witnesses = committed_trace.operations
		result.response_witness_digest = committed_trace.digest()
	result.status = Status.COMMITTED
	result.ok = true
	return result

func _initial_plan(car: CarInput) -> RaceWorldPhysics.Plan:
	return _initial_entry(car).plan

## The initial static plan and its along-wall slide, reused from the cache
## while plan reuse is enabled and every input is unchanged.
func _initial_entry(car: CarInput) -> _CachedPlan:
	var start := car.body.global_transform
	if _reuse_initial_plans:
		var cached := _initial_plan_cache.get(car.id) as _CachedPlan
		# `==` treats -0.0 as 0.0, so a match is confirmed byte for byte, as
		# in _final_leg_key(). The cheap `==` test runs first and rejects
		# every car that moved, so only a resubmission or a parked car pays
		# for the bytes.
		if cached != null and cached.body == car.body and cached.hull_shape == car.hull_shape \
				and cached.start_transform == start and cached.proposed_transform == car.proposed_transform \
				and var_to_bytes([cached.hull_size, cached.start_transform, cached.proposed_transform]) \
					== var_to_bytes([car.hull_shape.size, start, car.proposed_transform]):
			return cached
	var session := RaceWorldPhysics.Session.new(car.body, car.hull_shape, world_config)
	var entry := _CachedPlan.new()
	entry.plan = session.plan(car.proposed_transform)
	if entry.plan.status != RaceWorldPhysics.Status.PLANNED:
		return entry
	entry.slide_plan = _plan_initial_slide(car, entry.plan)
	if _reuse_initial_plans:
		entry.body = car.body
		entry.hull_shape = car.hull_shape
		entry.hull_size = car.hull_shape.size
		entry.start_transform = start
		entry.proposed_transform = car.proposed_transform
		_initial_plan_cache[car.id] = entry
	return entry

## A static plan stops at its first contact. A car that starts a tick
## touching a wall, with any into-wall component in its proposal, is blocked
## at fraction 0, so its initial plan alone gives it no translation for as
## long as its heading points into the wall (a scripted Riviera Run car stayed
## put for 3 s, until the stuck recovery). As _plan_slide_leg() and the
## resolver's slide do, the
## remainder of a plan blocked by a wall is swept once more from the contact
## endpoint with its into-wall component removed, and the resolver receives
## the slid displacement. The sweep keeps the tick-start basis and the
## endpoint installs the proposed basis, as in the initial plan.
##
## A hull touching a wall is within single-precision resolution of it (7.6e-6
## m at 70 m from the origin), so a slide exactly parallel to the wall can
## end overlapping it by microns and be refused (seen on Riviera Run). The
## slide therefore also moves ENDPOINT_BACKOFF_CLEARANCE_M away from the
## contact, the clearance the endpoint backoff keeps.
##
## Returns null when no along-wall remainder is left or the slide cannot be
## planned, for example because the proposed yaw overlaps the wall at the
## slid endpoint; the car then keeps the contact-limited plan. Only the final
## phase's replanned legs are committed.
func _plan_initial_slide(car: CarInput, initial: RaceWorldPhysics.Plan) -> RaceWorldPhysics.Plan:
	if not initial.has_wall_contact:
		return null
	var remaining := _without_into_wall(
		initial.proposed_motion_m - initial.accepted_motion_m, initial.wall_contact_normal
	)
	if remaining.length() <= RaceWorldPhysics.MIN_SEGMENT_LENGTH_M:
		return null
	var away := Vector3(initial.wall_contact_normal.x, 0.0, initial.wall_contact_normal.z).normalized()
	remaining += away * maxf(0.0, RaceWorldPhysics.ENDPOINT_BACKOFF_CLEARANCE_M - remaining.dot(away))
	# The initial plan's session is spent; a slide needs an idle one.
	var session := RaceWorldPhysics.Session.new(car.body, car.hull_shape, world_config)
	var from := Transform3D(initial.start_transform.basis, initial.accepted_transform.origin)
	var slide := session.plan_from(from, Transform3D(initial.proposed_transform.basis, from.origin + remaining))
	return slide if slide.status == RaceWorldPhysics.Status.PLANNED else null

func _input_error(car: CarInput) -> String:
	if car.id.is_empty():
		return "empty active car id"
	if car.body == null or not is_instance_valid(car.body):
		return "%s: missing body" % car.id
	if car.hull_shape == null:
		return "%s: missing BoxShape3D hull" % car.id
	if car.body.get_world_3d() == null:
		return "%s: body is outside a World3D" % car.id
	if car.body.collision_mask != 0:
		return "%s: engine collision_mask must be zero" % car.id
	if car.body.collision_layer == 0 or (car.body.collision_layer & world_config.static_collision_mask) != 0:
		return "%s: racer layer must be nonzero and disjoint from the static mask" % car.id
	if not is_finite(car.mass_kg) or car.mass_kg <= 0.0:
		return "%s: mass must be finite and positive" % car.id
	if not _finite3(car.proposed_velocity_m_s):
		return "%s: nonfinite proposed velocity" % car.id
	if not _usable_transform(car.tick_start_transform) or not _usable_transform(car.proposed_transform):
		return "%s: nonfinite or degenerate transform" % car.id
	if not is_finite(car.start_heading_rad) or not is_finite(car.proposed_heading_rad):
		return "%s: nonfinite heading" % car.id
	if not car.tick_start_transform.basis.is_equal_approx(MotorBodyAdapter.basis_from_heading(car.start_heading_rad)):
		return "%s: tick-start basis does not match start heading" % car.id
	if not car.proposed_transform.basis.is_equal_approx(MotorBodyAdapter.basis_from_heading(car.proposed_heading_rad)):
		return "%s: proposed basis does not match proposed heading" % car.id
	if not car.body.global_transform.is_equal_approx(car.tick_start_transform):
		return "%s: body pose differs from captured tick-start snapshot" % car.id
	if car.hull_shape.size.distance_to(world_config.hull_size_m) > 1e-6:
		return "%s: hull size differs from world config" % car.id
	return ""

func _plan_final_phases(item: _Prepared, resolved: CarCarResolver.Result) -> String:
	var car := item.input
	var outcome := resolved.outcome_for(car.id)
	if outcome == null:
		return "%s: resolver published no outcome" % car.id
	if absf(outcome.final_heading_rad - car.proposed_heading_rad) > 1e-9:
		return "%s: resolver changed the proposed heading" % car.id
	var car_result := CarResult.new()
	car_result.id = car.id
	car_result.start_transform = car.tick_start_transform
	car_result.proposed_transform = car.proposed_transform
	car_result.proposed_velocity_m_s = car.proposed_velocity_m_s
	car_result.final_velocity_m_s = outcome.final_velocity_m_s
	car_result.contact_enabled = item.participant.contact_enabled
	car_result.initial_plan = item.initial_plan
	car_result.initial_slide_plan = item.slide_plan
	_append_initial_wall_witnesses(car_result)
	car_result.resolver_outcome = outcome
	item.car_result = car_result

	# With no contacts or corrections and the exact same proposed endpoint,
	# the already checked static plan is still the commit plan.
	if (
		outcome.contact_count == 0 and not outcome.world_clamped
		and not item.initial_plan.contact and outcome.correction_m == Vector3.ZERO
		and outcome.accepted_displacement_m == item.initial_plan.accepted_motion_m
		and outcome.final_heading_rad == car.proposed_heading_rad
		and outcome.final_heading_rad == car.start_heading_rad
	):
		item.travel_plans.append(item.initial_plan)
		_append_segments(car_result, item.travel_plans, PHASE_TRAVEL)
		car_result.accepted_travel_m = item.initial_plan.accepted_motion_m
		car_result.travel_plans = item.travel_plans
		car_result.final_transform = item.initial_plan.accepted_transform
		return ""

	# A resubmission reuses this car's legs from the refused submission when
	# their inputs are unchanged. _travel_legs() yields at most one leg, so
	# the earlier travel plans are exactly that leg's plans.
	var reused: _Prepared = null
	if not _refused_final_items.is_empty():
		reused = _matching_refused_final(item, outcome)
	var session: RaceWorldPhysics.Session = null
	if reused == null:
		session = RaceWorldPhysics.Session.new(car.body, car.hull_shape, world_config)
	var cursor := car.tick_start_transform
	var legs := _travel_legs(item, resolved)
	for leg in legs:
		var planned := reused.travel_plans if reused != null \
			else _plan_slide_leg(session, cursor, leg[0], leg[1])
		if planned.is_empty():
			return "%s: %s" % [car.id, _last_plan_error]
		item.travel_plans.append_array(planned)
		cursor = planned[-1].accepted_transform
		_append_segments(car_result, planned, PHASE_TRAVEL)
	var expected_travel := outcome.accepted_displacement_m - outcome.correction_m
	var planned_travel := cursor.origin - car.tick_start_transform.origin
	if planned_travel.distance_to(expected_travel) > RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M:
		return "%s: final travel differs from resolver by %.6f m" % [
			car.id, planned_travel.distance_to(expected_travel)
		]
	car_result.accepted_travel_m = planned_travel

	var final_basis := MotorBodyAdapter.basis_from_heading(outcome.final_heading_rad)
	var correction := reused.correction_plans if reused != null \
		else _plan_slide_leg(session, cursor, outcome.correction_m, final_basis)
	if correction.is_empty():
		return "%s: %s" % [car.id, _last_plan_error]
	item.correction_plans.append_array(correction)
	cursor = correction[-1].accepted_transform
	_append_segments(car_result, correction, PHASE_CORRECTION)
	var planned_correction := Vector3.ZERO
	for plan in correction:
		planned_correction += plan.accepted_motion_m
	car_result.accepted_correction_m = planned_correction
	if planned_correction.distance_to(outcome.correction_m) > RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M:
		return "%s: final correction differs from resolver by %.6f m" % [
			car.id, planned_correction.distance_to(outcome.correction_m)
		]
	car_result.travel_plans = item.travel_plans
	car_result.correction_plans = item.correction_plans
	car_result.final_transform = cursor
	item.final_planned = true
	return ""

## The resolver publishes an authoritative travel endpoint, not its internal
## piecewise path. Replan a bounded static-safe path to that endpoint so the
## committed segments describe the trajectory actually written to the body.
## Correction remains a separate final phase and can never earn travel progress.
func _travel_legs(item: _Prepared, resolved: CarCarResolver.Result) -> Array:
	var outcome := resolved.outcome_for(item.input.id)
	var travel := outcome.accepted_displacement_m - outcome.correction_m
	if travel == Vector3.ZERO:
		return []
	return [[travel, MotorBodyAdapter.basis_from_heading(item.input.start_heading_rad)]]

## Keeps a submission refused in its final phase for the resubmission, with
## the key of the inputs each planned car's legs were planned from. The keys
## are taken here, before tick() returns: nothing changes a CarInput between
## planning and this point, while the caller edits the same CarInput objects
## in place before it resubmits. A first submission that commits pays
## nothing.
func _keep_refused_final(prepared: Array[_Prepared]) -> void:
	for item in prepared:
		if item.final_planned:
			item.final_key = _final_leg_key(item.input, item.car_result.resolver_outcome)
	_refused_final_items = prepared

## The refused submission's record of this car when its final legs were
## planned from bit-identical inputs. The legs then start from the same pose
## and sweep the same motions with the same bases, so they are the plans a
## new query would return.
func _matching_refused_final(
	item: _Prepared, outcome: CarCarResolver.ParticipantOutcome
) -> _Prepared:
	var car := item.input
	for previous in _refused_final_items:
		if previous.input.id != car.id:
			continue
		if previous.final_planned and previous.final_key == _final_leg_key(car, outcome):
			return previous
		return null
	return null

## Every input of the final slide legs, as bytes so that the comparison is
## bit-exact: body and hull identity, hull size, the tick-start transform and
## start heading (start pose and travel basis), the resolver travel, the
## correction and the final heading (correction basis).
static func _final_leg_key(
	car: CarInput, outcome: CarCarResolver.ParticipantOutcome
) -> PackedByteArray:
	return var_to_bytes([
		car.body.get_instance_id(), car.hull_shape.get_instance_id(), car.hull_shape.size,
		car.tick_start_transform, car.start_heading_rad,
		outcome.accepted_displacement_m - outcome.correction_m, outcome.correction_m,
		outcome.final_heading_rad,
	])

## One resolver-style bounded slide: sweep, keep the reachable fraction, drop
## the into-wall component, then sweep the remainder once. No body is moved.
func _plan_slide_leg(
	session: RaceWorldPhysics.Session,
	from: Transform3D,
	motion_m: Vector3,
	basis: Basis
) -> Array[RaceWorldPhysics.Plan]:
	var plans: Array[RaceWorldPhysics.Plan] = []
	var cursor := from
	var target_origin := from.origin + motion_m
	var desired := motion_m
	for _attempt in range(MAX_SLIDE_LEGS):
		var plan := session.plan_from(cursor, Transform3D(basis, cursor.origin + desired))
		if plan.status != RaceWorldPhysics.Status.PLANNED:
			_last_plan_error = plan.reason
			return plans
		# A leg chained from a planned endpoint, such as a correction after a
		# grazing wall contact, can start inside the wall: the planned contact
		# endpoint is within single-precision rounding of the wall (0.06 mm
		# resolution 750 m from the origin). The plan's casts ignore that
		# wall, so a leg driving into it plans as free travel, the commit
		# stops at the wall and the whole tick fails (a 0.037 m discrepancy
		# ended a Canyon Voltage race). Refuse the leg here instead, so the
		# car takes the final-plan recovery. Only a leg that moves more than
		# the commit tolerance can exceed it, so shorter legs skip the query.
		if cursor != session.start_transform \
				and plan.accepted_motion_m.length() > RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M:
			var shortfall := session.inside_start_shortfall_m(cursor, plan.accepted_motion_m)
			if shortfall > RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M:
				_last_plan_error = "%s; the commit would stop %.6f m short" % [INSIDE_START_REASON, shortfall]
				var refused: Array[RaceWorldPhysics.Plan] = []
				return refused
		plans.append(plan)
		var remaining := target_origin - plan.accepted_transform.origin
		if remaining.length() <= RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M:
			return plans
		if not plan.has_wall_contact:
			_last_plan_error = "unapplied noncontact remainder %.6f m" % remaining.length()
			return plans
		remaining = _without_into_wall(remaining, plan.wall_contact_normal)
		if remaining.length() <= RaceWorldPhysics.MIN_SEGMENT_LENGTH_M:
			return plans
		cursor = plan.accepted_transform
		desired = remaining
	_last_plan_error = "static slide exceeded %d legs" % MAX_SLIDE_LEGS
	return plans

# Wall contacts of the static stage, the initial plan then its slide, carry
# segment index -1: they are not committed segments.
func _append_initial_wall_witnesses(car_result: CarResult) -> void:
	for plan: RaceWorldPhysics.Plan in [car_result.initial_plan, car_result.initial_slide_plan]:
		if plan == null:
			continue
		for segment in plan.segments:
			if not segment.contact or segment.contact_normal.length_squared() <= 1e-12:
				continue
			if absf(segment.contact_normal.normalized().dot(Vector3.UP)) > 0.5:
				continue
			var witness := WallWitness.new()
			witness.car_id = car_result.id
			witness.phase = PHASE_TRAVEL
			witness.segment_index = -1
			witness.point_world = segment.contact_point
			witness.normal_world = segment.contact_normal
			witness.collider_id = segment.collider_id
			witness.shape_index = segment.shape_index
			car_result.wall_witnesses.append(witness)

func _append_segments(
	car_result: CarResult,
	plans: Array[RaceWorldPhysics.Plan],
	phase: int
) -> void:
	for plan in plans:
		for source in plan.segments:
			var segment := TravelSegment.new()
			segment.phase = phase
			segment.from_transform = source.from_transform
			segment.to_transform = source.to_transform
			segment.motion_m = source.motion_m
			segment.fraction = source.fraction
			segment.contact = source.contact
			segment.contact_point = source.contact_point
			segment.contact_normal = source.contact_normal
			segment.collider_id = source.collider_id
			segment.shape_index = source.shape_index
			car_result.ordered_segments.append(segment)
			if segment.contact and segment.contact_normal.length_squared() > 1e-12 \
					and absf(segment.contact_normal.normalized().dot(Vector3.UP)) <= 0.5:
				var witness := WallWitness.new()
				witness.car_id = car_result.id
				witness.phase = phase
				witness.segment_index = car_result.ordered_segments.size() - 1
				witness.point_world = segment.contact_point
				witness.normal_world = segment.contact_normal
				witness.collider_id = segment.collider_id
				witness.shape_index = segment.shape_index
				car_result.wall_witnesses.append(witness)

func _build_pair_witnesses(result: Result) -> void:
	if result.resolver_result == null:
		return
	for contact in result.resolver_result.contacts:
		var a := result.car_for(contact.id_a)
		var b := result.car_for(contact.id_b)
		if a == null or b == null:
			continue
		var witness := PairWitness.new()
		witness.contact = contact
		witness.start_frame_a = a.start_transform
		witness.start_frame_b = b.start_transform
		witness.final_frame_a = a.final_transform
		witness.final_frame_b = b.final_transform
		witness.pre_velocity_a_world_m_s = a.resolver_outcome.pre_response_velocity_m_s
		witness.pre_velocity_b_world_m_s = b.resolver_outcome.pre_response_velocity_m_s
		witness.post_velocity_a_world_m_s = a.final_velocity_m_s
		witness.post_velocity_b_world_m_s = b.final_velocity_m_s
		result.pair_witnesses.append(witness)

## The velocity a car carries out of its static stage: the resolver's input
## and, without car contact, the published post-contact velocity. Every
## contact on the static path, the initial plan and then its slide, removes
## the velocity's component into that surface.
##
## A car is held by a wall when its static path was blocked by one, no
## slide carried the remainder (there is none, or it was blocked too, as in
## a corner, or could not be planned) and it moved at most the commit
## tolerance of a longer proposal. A held car carries no velocity. Removing
## only the into-wall component left it its along-wall velocity, which the
## motor raised every tick while the car did not move (a scripted Riviera Run
## car: 20.4 to 29.6 m/s at a fixed distance). The commit tolerance is the
## smallest move this tick treats as motion. A car whose slide is planned in
## full is not held however short its move, so a car starting from rest
## along a wall keeps the speed it gains.
static func static_velocity(
	initial: RaceWorldPhysics.Plan, slide: RaceWorldPhysics.Plan, velocity: Vector3
) -> Vector3:
	var accepted := initial.accepted_motion_m
	if slide != null:
		accepted += slide.accepted_motion_m
	if initial.has_wall_contact and (slide == null or slide.contact) \
			and accepted.length() <= RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M \
			and (initial.proposed_motion_m - accepted).length() > RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M:
		return Vector3.ZERO
	var limited := velocity
	for plan: RaceWorldPhysics.Plan in [initial, slide]:
		if plan == null:
			continue
		for segment in plan.segments:
			if segment.contact:
				limited = _without_into_wall(limited, segment.contact_normal)
	return limited

## `value` without its component into a surface, along the surface normal's
## road-plane projection. A normal with no usable projection removes nothing.
static func _without_into_wall(value: Vector3, surface_normal: Vector3) -> Vector3:
	var normal := Vector3(surface_normal.x, 0.0, surface_normal.z)
	if normal.length_squared() <= 1e-12:
		return value
	normal = normal.normalized()
	var into := value.dot(normal)
	if into < 0.0:
		return value - into * normal
	return value

func _rollback(prepared: Array[_Prepared]) -> void:
	for item in prepared:
		if is_instance_valid(item.input.body):
			item.input.body.global_transform = item.input.tick_start_transform
			item.input.body.collision_mask = 0

func _refuse(result: Result, status: Status, reason: String) -> Result:
	result.refuse(status, reason)
	return result

static func _finite3(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)

static func _usable_transform(value: Transform3D) -> bool:
	if not _finite3(value.origin):
		return false
	return absf(value.basis.determinant()) > 1e-6
