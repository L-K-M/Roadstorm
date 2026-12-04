class_name RaceImpactFeed
extends RefCounted

const CORNER_BAND := 0.04
const NORMAL_AXIS_MARGIN := 0.001

class Report extends RefCounted:
	var published: Array[ImpactEvent] = []
	var refused: Array[String] = []
	var coalesced := 0

	func is_clean() -> bool:
		return refused.is_empty()

var ledger: ImpactEvent.Ledger
var _hull_size := Vector3(1.8, 1.0, 3.8)
var _active := {}
var _next_contact := 0
var _last_tick := -1
var _last_reason := ""
var _last_fingerprint := ""
var _last_refusals: Array[String] = []
var _last_coalesced := 0

func _init(
	per_tick_capacity: int = ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY,
	max_retained_ticks: int = ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS,
	hull_size_m: Vector3 = Vector3(1.8, 1.0, 3.8)
) -> void:
	ledger = ImpactEvent.Ledger.new(per_tick_capacity, max_retained_ticks)
	_hull_size = hull_size_m

func reset() -> void:
	ledger.reset()
	_active.clear()
	_last_tick = -1
	_last_reason = ""
	_last_fingerprint = ""
	_last_refusals.clear()
	_last_coalesced = 0

func last_refusal() -> String:
	return _last_reason

func accept(result: RaceMotionTick.Result, allocate_report := true) -> Report:
	var report: Report = Report.new() if allocate_report else null
	_last_reason = ""
	if result == null:
		return _refuse(report, "null motion result")
	if not result.ok or result.status != RaceMotionTick.Status.COMMITTED or result.rolled_back:
		return _refuse(report, "motion tick is not committed")
	if result.tick_index < 0:
		return _refuse(report, "negative motion tick")
	if result.tick_index < _last_tick:
		return _refuse(report, "motion tick moved backwards")
	if result.tick_index == _last_tick:
		if report == null and not _last_refusals.is_empty():
			report = Report.new()
		return _retry(result, report)
	var clear := result.pair_witnesses.is_empty()
	if clear:
		for car in result.cars:
			if not car.wall_witnesses.is_empty():
				clear = false
				break
	if clear:
		_active.clear()
		_last_tick = result.tick_index
		_last_fingerprint = _fingerprint(result)
		_last_refusals.clear()
		_last_coalesced = 0
		return report
	if report == null:
		report = Report.new()
	var candidates: Array[Dictionary] = []
	var pair_ids := {}
	for pair in result.pair_witnesses:
		if pair.contact != null:
			pair_ids[pair.contact.id_a] = true
			pair_ids[pair.contact.id_b] = true
	for car in result.cars:
		candidates.append_array(_wall_candidates(car, pair_ids, result.tick_index, report))
	if result.pair_witnesses.size() == 1:
		candidates.append_array(_pair_candidates(result, report))
	elif result.pair_witnesses.size() > 1:
		_refuse(report, "pair witnesses lack per-contact velocity samples")
	return _commit_candidates(candidates, result, report)

func _wall_candidates(
	car: RaceMotionTick.CarResult, pair_ids: Dictionary, tick: int, report: Report
) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	if car.wall_witnesses.is_empty():
		return candidates
	if car.wall_witnesses.size() != 1:
		_refuse(report, "%s: multiple wall witnesses lack isolated committed samples" % car.id)
		return candidates
	if pair_ids.has(car.id):
		_refuse(report, "%s: overlapping wall/pair response lacks isolated samples" % car.id)
		return candidates
	var selected: RaceMotionTick.WallWitness = car.wall_witnesses[0]
	if selected.phase != RaceMotionTick.PHASE_TRAVEL or selected.segment_index >= 0:
		_refuse(report, "%s: replanned wall witness has no contact response sample" % car.id)
		return candidates
	if car.initial_plan == null or car.resolver_outcome == null:
		_refuse(report, "%s: wall witness lacks initial plan" % car.id)
		return candidates
	var segment := _matching_wall_segment(car.initial_plan, selected)
	if segment == null:
		_refuse(report, "%s: wall witness has no matching initial segment" % car.id)
		return candidates
	var velocity := car.proposed_velocity_m_s
	var pre := velocity
	for source in car.initial_plan.segments:
		if not source.contact or source.contact_normal.length_squared() <= 1e-12:
			continue
		var normal := Vector3(source.contact_normal.x, 0.0, source.contact_normal.z)
		if normal.length_squared() <= 1e-12:
			continue
		normal = normal.normalized()
		var into := velocity.dot(normal)
		if into < 0.0:
			velocity -= into * normal
		if source == segment:
			break
	if not _finite3(velocity) or not _finite3(pre):
		_refuse(report, "%s: nonfinite wall response velocity" % car.id)
		return candidates
	if car.resolver_outcome.pre_response_velocity_m_s != velocity:
		_refuse(report, "%s: wall response sample disagrees with resolver input" % car.id)
		return candidates
	if car.final_velocity_m_s != velocity or car.resolver_outcome.final_velocity_m_s != velocity:
		_refuse(report, "%s: wall post velocity disagrees with committed result" % car.id)
		return candidates
	var projected := Vector3(selected.normal_world.x, 0.0, selected.normal_world.z)
	if projected.length_squared() <= 1e-12:
		_refuse(report, "%s: degenerate wall normal" % car.id)
		return candidates
	projected = projected.normalized()
	var event := _event(
		"wall:%d:%d:%d" % [selected.collider_id, selected.shape_index, car.id.length()],
		car.id, "", selected.point_world, segment.from_transform, projected,
		ImpactEvent.stable_norm(pre - velocity), velocity, Vector3.ZERO, _hull_size, tick
	)
	if event == null:
		_refuse(report, "%s: wall event validation refused" % car.id)
		return candidates
	candidates.append({
		"key": "wall:%d:%s:%d:%d" % [car.id.length(), car.id, selected.collider_id, selected.shape_index],
		"event": event,
	})
	return candidates

func _matching_wall_segment(
	plan: RaceWorldPhysics.Plan, selected: RaceMotionTick.WallWitness
) -> RaceWorldPhysics.PathSegment:
	for source in plan.segments:
		if not source.contact or source.contact_normal.length_squared() <= 1e-12:
			continue
		if absf(source.contact_normal.normalized().dot(Vector3.UP)) > 0.5:
			continue
		if source.contact_point == selected.point_world and source.contact_normal == selected.normal_world \
				and source.collider_id == selected.collider_id and source.shape_index == selected.shape_index:
			return source
	return null

func _pair_candidates(result: RaceMotionTick.Result, report: Report) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	var pair := result.pair_witnesses[0]
	var contact := pair.contact
	if contact == null or not contact.responded:
		_refuse(report, "pair witness did not respond")
		return candidates
	var a := result.car_for(contact.id_a)
	var b := result.car_for(contact.id_b)
	if a == null or b == null or a.resolver_outcome == null or b.resolver_outcome == null:
		_refuse(report, "pair witness lacks committed participants")
		return candidates
	if not a.wall_witnesses.is_empty() or not b.wall_witnesses.is_empty() \
			or a.resolver_outcome.world_clamped or b.resolver_outcome.world_clamped:
		_refuse(report, "overlapping wall/pair response lacks isolated samples")
		return candidates
	if a.resolver_outcome.contact_count != 1 or b.resolver_outcome.contact_count != 1:
		_refuse(report, "participant has ambiguous pair attribution")
		return candidates
	for index in range(2):
		var car := a if index == 0 else b
		var other := b if index == 0 else a
		var pre := pair.pre_velocity_a_world_m_s if index == 0 else pair.pre_velocity_b_world_m_s
		var post := pair.post_velocity_a_world_m_s if index == 0 else pair.post_velocity_b_world_m_s
		if post != car.final_velocity_m_s or post != car.resolver_outcome.final_velocity_m_s:
			_refuse(report, "pair post velocity disagrees with committed result")
			return candidates
		if pre != car.resolver_outcome.pre_response_velocity_m_s:
			_refuse(report, "pair pre velocity disagrees with resolver input")
			return candidates
		if not _finite3(pre) or not _finite3(post):
			_refuse(report, "nonfinite pair velocity")
			return candidates
		var normal := contact.normal_world if index == 0 else -contact.normal_world
		var event := _event(
			"pair:%d:%s:%s" % [contact.id_a.length(), contact.id_a, contact.id_b],
			car.id, other.id, contact.point_world, car.final_transform, normal,
			ImpactEvent.stable_norm(pre - post), post,
			car.resolver_outcome.imparted_motion_m, _hull_size, result.tick_index
		)
		if event == null:
			_refuse(report, "pair event validation refused")
			return candidates
		candidates.append({
			"key": "pair:%d:%s%s" % [contact.id_a.length(), contact.id_a, contact.id_b],
			"event": event,
		})
	return candidates

func _commit_candidates(
	candidates: Array[Dictionary], result: RaceMotionTick.Result, report: Report
) -> Report:
	var tick := result.tick_index
	var keys := {}
	var new_count := 0
	var retained := ledger.events_for_tick(tick)
	for candidate in candidates:
		var event: ImpactEvent = candidate["event"]
		var perspective_key: String = candidate["key"] + ":" + event.primary_car_id
		if keys.has(perspective_key):
			return _refuse(report, "duplicate contact perspective in committed tick")
		keys[perspective_key] = true
		if not _active.has(perspective_key):
			new_count += 1
	if retained.size() + new_count > ledger.per_tick_capacity():
		return _refuse(report, "per-tick impact capacity exceeded")
	var next_active := {}
	var contact_ids := {}
	for candidate in candidates:
		var key: String = candidate["key"]
		var event: ImpactEvent = candidate["event"]
		var perspective_key: String = key + ":" + event.primary_car_id
		var contact_id: String = _active.get(perspective_key, "")
		if contact_id.is_empty():
			contact_id = contact_ids.get(key, "")
			if contact_id.is_empty():
				_next_contact += 1
				contact_id = "jolt.contact.%d" % _next_contact
				contact_ids[key] = contact_id
		next_active[perspective_key] = contact_id
		if not _active.has(perspective_key):
			event.event_id = contact_id + ":" + event.primary_car_id
			event.contact_id = contact_id
			var outcome := ledger.publish(event)
			if outcome.is_refused():
				return _refuse(report, "ledger refused: " + outcome.reason)
			report.published.append(outcome.event)
		else:
			report.coalesced += 1
	_active = next_active
	_last_tick = tick
	_last_fingerprint = _fingerprint(result)
	_last_refusals = report.refused.duplicate()
	_last_coalesced = report.coalesced
	_last_reason = report.refused[0] if not report.refused.is_empty() else ""
	return report

func _retry(result: RaceMotionTick.Result, report: Report) -> Report:
	if _fingerprint(result) != _last_fingerprint:
		return _refuse(report, "conflicting same-tick retry")
	if report == null:
		return null
	report.refused = _last_refusals.duplicate()
	report.coalesced = _last_coalesced
	for event in ledger.all_events():
		if event.tick_index == result.tick_index:
			report.coalesced += 1
	_last_reason = report.refused[0] if not report.refused.is_empty() else ""
	return report

func _event(
	key: String, primary: String, other: String, point: Vector3,
	frame: Transform3D, normal: Vector3, severity: float, post: Vector3,
	imparted: Vector3, hull: Vector3, tick: int
) -> ImpactEvent:
	var projected := Vector3(normal.x, 0.0, normal.z)
	if projected.length_squared() <= 1e-12:
		return null
	var length := ImpactEvent.stable_norm(projected)
	if not is_finite(length) or length <= 0.0:
		return null
	var unit := Vector3(projected.x / length, 0.0, projected.z / length)
	if not _finite3(frame.origin) or absf(frame.basis.determinant()) <= 1e-6:
		return null
	var local := frame.affine_inverse() * point
	if not _finite3(local) or not _finite3(post) or not _finite3(imparted) or not is_finite(severity):
		return null
	var builder := ImpactEvent.Builder.new()
	builder.event_id = key + ":" + primary
	builder.tick_index = tick
	builder.primary_car_id = primary
	builder.other_car_id = other
	builder.contact_point_world_m = point
	builder.contact_point_local_m = local
	builder.contact_normal_world_m = unit
	builder.severity_m_s = severity
	builder.post_contact_velocity_world_m_s = post
	builder.imparted_motion_m = imparted
	builder.region = _region(local, hull, frame.basis.inverse() * unit)
	builder.source_committed = true
	return builder.build()

func _region(point: Vector3, hull: Vector3, normal: Vector3) -> int:
	var half := hull * 0.5
	if half.x <= 0.0 or half.z <= 0.0:
		return ImpactEvent.REGION_UNSET
	var lateral := absf(point.x) / half.x
	var longitudinal := absf(point.z) / half.z
	var side_band := absf(absf(point.x) - half.x) / half.x <= CORNER_BAND
	var end_band := absf(absf(point.z) - half.z) / half.z <= CORNER_BAND
	if side_band and end_band and absf(absf(normal.x) - absf(normal.z)) > NORMAL_AXIS_MARGIN:
		if absf(normal.z) > absf(normal.x):
			if point.z < 0.0 and normal.z > 0.0:
				return ImpactEvent.ContactRegion.FRONT
			if point.z > 0.0 and normal.z < 0.0:
				return ImpactEvent.ContactRegion.REAR
		else:
			if point.x < 0.0 and normal.x > 0.0:
				return ImpactEvent.ContactRegion.LEFT
			if point.x > 0.0 and normal.x < 0.0:
				return ImpactEvent.ContactRegion.RIGHT
	if longitudinal >= lateral:
		return ImpactEvent.ContactRegion.FRONT if point.z < 0.0 else ImpactEvent.ContactRegion.REAR
	return ImpactEvent.ContactRegion.RIGHT if point.x > 0.0 else ImpactEvent.ContactRegion.LEFT

func _fingerprint(result: RaceMotionTick.Result) -> String:
	var values := [
		result.schema, result.tick_index, result.status, result.ok, result.reason,
		result.rolled_back, result.inactive_count, result.probe_calls,
		result.probe_faults, result.prediction_commit_discrepancy_m,
		_failure_values(result.failures), _resolver_values(result.resolver_result),
	]
	for car in result.cars:
		values.append(_car_values(car))
	for pair in result.pair_witnesses:
		values.append(_pair_values(pair))
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(values))
	return context.finish().hex_encode()

func _car_values(car: RaceMotionTick.CarResult) -> Array:
	var walls := []
	for witness in car.wall_witnesses:
		walls.append([witness.car_id, witness.phase, witness.segment_index, witness.point_world, witness.normal_world, witness.collider_id, witness.shape_index])
	var travel := []
	for plan in car.travel_plans:
		travel.append(_plan_values(plan))
	var correction := []
	for plan in car.correction_plans:
		correction.append(_plan_values(plan))
	var segments := []
	for segment in car.ordered_segments:
		segments.append(_segment_values(segment))
	return [
		car.id, car.status, car.reason, car.start_transform, car.proposed_transform,
		car.final_transform, car.proposed_velocity_m_s, car.final_velocity_m_s,
		car.contact_enabled, _plan_values(car.initial_plan),
		_outcome_values(car.resolver_outcome), travel, correction, segments, walls,
		car.accepted_travel_m, car.accepted_correction_m, car.accepted_displacement_m,
		_commit_values(car.commit_result),
	]

func _plan_values(plan: RaceWorldPhysics.Plan) -> Variant:
	if plan == null:
		return null
	var segments := []
	for segment in plan.segments:
		segments.append(_segment_values(segment))
	return [
		plan.status, plan.reason, plan.start_transform, plan.proposed_transform,
		plan.accepted_transform, plan.proposed_motion_m, plan.accepted_motion_m,
		plan.remainder_m, plan.substeps, plan.contact, plan.wall_contact_point,
		plan.wall_contact_normal, plan.has_wall_contact, segments,
	]

func _segment_values(segment) -> Array:
	return [
		segment.phase if segment is RaceMotionTick.TravelSegment else -1,
		segment.from_transform, segment.to_transform, segment.motion_m,
		segment.fraction, segment.contact, segment.contact_point,
		segment.contact_normal, segment.collider_id, segment.shape_index,
	]

func _outcome_values(outcome: CarCarResolver.ParticipantOutcome) -> Variant:
	if outcome == null:
		return null
	return [
		outcome.id, outcome.hull_size_m, outcome.start_origin_m,
		outcome.proposed_displacement_m, outcome.accepted_displacement_m,
		outcome.correction_m, outcome.max_pass_correction_m,
		outcome.pre_response_velocity_m_s, outcome.final_velocity_m_s,
		outcome.final_heading_rad, outcome.imparted_motion_m, outcome.contact_count,
		outcome.world_clamped, outcome.residual_overlap_m, outcome.needs_recovery,
		outcome.touched,
	]

func _commit_values(commit: RaceWorldPhysics.CommitResult) -> Variant:
	if commit == null:
		return null
	var walls := []
	for segment in commit.wall_contacts:
		walls.append(_segment_values(segment))
	return [
		commit.status, commit.reason, commit.start_transform, commit.committed_transform,
		commit.accepted_motion_m, commit.remainder_m, commit.substeps,
		commit.prediction_commit_discrepancy_m, commit.prediction_commit_difference_m,
		commit.contact, commit.wall_contact_point, commit.wall_contact_normal,
		commit.has_wall_contact, walls,
	]

func _resolver_values(resolver: CarCarResolver.Result) -> Variant:
	if resolver == null:
		return null
	var outcomes := []
	for outcome in resolver.outcomes:
		outcomes.append(_outcome_values(outcome))
	var contacts := []
	for contact in resolver.contacts:
		contacts.append([
			contact.id_a, contact.id_b, contact.index_a, contact.index_b,
			contact.toi_fraction, contact.initially_overlapping, contact.initial_depth_m,
			contact.speculative, contact.speculative_gap_m, contact.normal_world,
			contact.point_world, contact.approach_speed_m_s, contact.normal_impulse_n_s,
			contact.tangent_impulse_n_s, contact.fallback_impulse_n_s, contact.corrected,
			contact.residual_approach_m_s, contact.responded,
		])
	return [
		resolver.ok, resolver.reason, outcomes, contacts, resolver.response_iterations,
		resolver.correction_passes, resolver.velocity_saturated, resolver.fallback_mode,
		resolver.correction_saturated, resolver.unresolved_inward_pairs,
		resolver.final_safety_impulses, resolver.final_safety_collapses,
		resolver.late_overlap_pairs, resolver.wall_constraints, resolver.world_clamps,
		resolver.probe_calls, resolver.probe_faults,
	]

func _pair_values(pair: RaceMotionTick.PairWitness) -> Array:
	return [
		pair.contact.id_a, pair.contact.id_b, pair.contact.index_a, pair.contact.index_b,
		pair.contact.toi_fraction, pair.contact.initially_overlapping, pair.contact.initial_depth_m,
		pair.contact.speculative, pair.contact.speculative_gap_m, pair.contact.normal_world,
		pair.contact.point_world, pair.contact.approach_speed_m_s, pair.contact.normal_impulse_n_s,
		pair.contact.tangent_impulse_n_s, pair.contact.fallback_impulse_n_s, pair.contact.corrected,
		pair.contact.residual_approach_m_s, pair.contact.responded,
		pair.start_frame_a, pair.start_frame_b, pair.final_frame_a, pair.final_frame_b,
		pair.pre_velocity_a_world_m_s, pair.pre_velocity_b_world_m_s,
		pair.post_velocity_a_world_m_s, pair.post_velocity_b_world_m_s,
	]

func _failure_values(failures: Array) -> Array:
	var values := []
	for failure in failures:
		values.append([failure.car_id, failure.phase, failure.reason])
	return values

func _refuse(report: Report, reason: String) -> Report:
	if report != null:
		report.refused.append(reason)
	_last_reason = reason
	return report

static func _finite3(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)
