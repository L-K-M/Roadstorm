class_name RaceOrderedImpactAdapter
extends RefCounted

const NORMAL_TOLERANCE := 1e-6
const CONTACT_SURFACE_TOLERANCE_M := 1e-5

class Report extends RefCounted:
	var pairs: Array[Dictionary] = []
	var refused: Array[String] = []

	func is_clean() -> bool:
		return refused.is_empty()

static func adapt(result: RaceMotionTick.Result, hull_size_m: Vector3) -> Report:
	var report := Report.new()
	if result == null:
		return _failure("null motion result")
	if not result.ok or result.status != RaceMotionTick.Status.COMMITTED or result.rolled_back:
		return _failure("motion tick is not committed")
	if result.tick_index < 0:
		return _failure("negative motion tick")
	var structure_error := structure_error(result)
	if not structure_error.is_empty():
		return _failure(structure_error)
	if result.pair_witnesses.size() <= 1:
		return _failure("ordered impact adapter requires multiple pair witnesses")
	if result.resolver_result == null:
		return _failure("pair witnesses lack resolver result")
	if result.resolver_result.response_trace != null:
		return _failure("committed resolver trace was not detached")
	if result.response_witness_digest.is_empty():
		return _failure("ordered response witnesses are not captured")
	if result.response_witnesses.is_empty():
		return _failure("ordered response witnesses are empty")
	if result.response_witnesses.size() > CarCarResolver.MAX_RESPONSE_OPERATIONS:
		return _failure("ordered response witness bound exceeded")
	if not result.wall_witnesses.is_empty():
		return _failure("overlapping wall witnesses lack ordered pair attribution")
	if result.resolver_result.wall_constraints != 0 or result.resolver_result.world_clamps != 0:
		return _failure("overlapping wall response lacks ordered pair attribution")
	if result.resolver_result.late_overlap_pairs != 0:
		return _failure("late overlap response lacks ordered pair attribution")
	if result.resolver_result.final_safety_collapses != 0:
		return _failure("island collapse lacks ordered pair attribution")
	if result.resolver_result.fallback_mode == CarCarResolver.FALLBACK_ISLAND:
		return _failure("island fallback lacks ordered pair attribution")
	if result.resolver_result.unresolved_inward_pairs != 0:
		return _failure("unresolved inward pair response")
	if not _valid_hull(hull_size_m):
		return _failure("invalid impact hull size")

	var trace := CarCarResolver.ResponseTrace.new()
	trace.operations = result.response_witnesses
	var trace_error := trace.validation_error(result.resolver_result.outcomes)
	if not trace_error.is_empty():
		return _failure("ordered response witness validation refused: " + trace_error)
	if trace.digest() != result.response_witness_digest:
		return _failure("ordered response witness digest mismatch")

	var pairs := {}
	var participants := {}
	for pair in result.pair_witnesses:
		var contact := pair.contact
		if contact == null or not contact.responded:
			return _failure("pair witness did not respond")
		if contact.id_a.is_empty() or contact.id_b.is_empty() or contact.id_a == contact.id_b:
			return _failure("pair witness has invalid identity")
		if contact.id_a >= contact.id_b:
			return _failure("pair witness identity is not canonical")
		if not is_finite(contact.toi_fraction) or contact.toi_fraction < 0.0 or contact.toi_fraction > 1.0:
			return _failure("pair witness has an invalid contact time")
		if contact.index_a < 0 or contact.index_b < 0 \
				or contact.index_a >= result.resolver_result.outcomes.size() \
				or contact.index_b >= result.resolver_result.outcomes.size():
			return _failure("pair witness has invalid outcome indices")
		if result.resolver_result.outcomes[contact.index_a].id != contact.id_a \
				or result.resolver_result.outcomes[contact.index_b].id != contact.id_b:
			return _failure("pair witness outcome indices disagree with identity")
		var key := pair_key(contact.id_a, contact.id_b)
		if pairs.has(key):
			return _failure("duplicate pair witness identity")
		if participants.has(contact.id_a) or participants.has(contact.id_b):
			return _failure("participant has multiple pair contacts; per-pair displacement is unavailable")
		participants[contact.id_a] = key
		participants[contact.id_b] = key
		var a := result.car_for(contact.id_a)
		var b := result.car_for(contact.id_b)
		if a == null or b == null or a.resolver_outcome == null or b.resolver_outcome == null:
			return _failure("pair witness lacks committed participants")
		if not a.wall_witnesses.is_empty() or not b.wall_witnesses.is_empty():
			return _failure("overlapping wall witness lacks ordered pair attribution")
		if a.resolver_outcome.contact_count != 1 or b.resolver_outcome.contact_count != 1:
			return _failure("participant has ambiguous pair attribution")
		if a.resolver_outcome.world_clamped or b.resolver_outcome.world_clamped:
			return _failure("world-clamped participant lacks ordered pair attribution")
		if a.resolver_outcome.hull_size_m.distance_to(hull_size_m) > 1e-6 \
				or b.resolver_outcome.hull_size_m.distance_to(hull_size_m) > 1e-6:
			return _failure("participant hull differs from impact hull")
		if not _valid_normal(contact.normal_world):
			return _failure("pair witness has a nonplanar or nonunit normal")
		if not _finite3(contact.point_world):
			return _failure("pair witness has a nonfinite contact point")
		if not _valid_frame(a.final_transform) or not _valid_frame(b.final_transform):
			return _failure("pair witness lacks a committed car frame")
		if not _point_on_hull_surface(contact.point_world, _contact_frame(pair, a, true), hull_size_m) \
				or not _point_on_hull_surface(contact.point_world, _contact_frame(pair, b, false), hull_size_m):
			return _failure("pair contact point does not identify an attributable hull region")
		pairs[key] = {
			"key": key,
			"contact": contact,
			"contact_index": -1,
			"first_sequence": -1,
			"a": a,
			"b": b,
			"pre_a": Vector3.ZERO,
			"post_a": Vector3.ZERO,
			"pre_b": Vector3.ZERO,
			"post_b": Vector3.ZERO,
		}

	var contact_indices := {}
	for operation in result.response_witnesses:
		if not operation.attributed:
			return _failure("unattributed response operation overlaps multi-pair tick")
		if operation.source != "pair":
			return _failure("attributed response operation has an unexpected source")
		if not (operation.kind in ["normal", "tangent", "plastic"]):
			return _failure("attributed response operation has an unsupported kind")
		if not (operation.stage in ["response", "plastic", "final_safety"]):
			return _failure("attributed response operation has an unsupported stage")
		if not operation.committed or operation.tick_index != result.tick_index:
			return _failure("response operation is not committed at the motion tick")
		if operation.samples.size() != 2:
			return _failure("attributed response operation lacks two velocity samples")
		if operation.samples[0].car_id != operation.id_a \
				or operation.samples[1].car_id != operation.id_b:
			return _failure("response operation samples disagree with identity")
		for sample in operation.samples:
			if sample.pre_velocity_world_m_s.y != 0.0 or sample.post_velocity_world_m_s.y != 0.0:
				return _failure("response operation has nonplanar velocity samples")
		var key := pair_key(operation.id_a, operation.id_b)
		if not pairs.has(key):
			return _failure("response operation has no emitted pair witness")
		var record: Dictionary = pairs[key]
		var contact: CarCarResolver.Contact = record["contact"]
		if operation.contact_index < 0:
			return _failure("response operation has no contact index")
		if record["contact_index"] == -1:
			if contact_indices.has(operation.contact_index):
				return _failure("response operation contact index is shared by distinct pairs")
			record["contact_index"] = operation.contact_index
			contact_indices[operation.contact_index] = key
		elif record["contact_index"] != operation.contact_index:
			return _failure("response operation contact index changed within a pair")
		if operation.point_world != contact.point_world:
			return _failure("response operation point disagrees with pair witness")
		if operation.kind != "tangent" and operation.normal_world != contact.normal_world:
			return _failure("response operation normal disagrees with pair witness")
		var pre_a := operation.samples[0].pre_velocity_world_m_s
		var post_a := operation.samples[0].post_velocity_world_m_s
		var pre_b := operation.samples[1].pre_velocity_world_m_s
		var post_b := operation.samples[1].post_velocity_world_m_s
		if record["first_sequence"] == -1:
			record["first_sequence"] = operation.sequence
			record["pre_a"] = pre_a
			record["pre_b"] = pre_b
		else:
			if record["post_a"] != pre_a or record["post_b"] != pre_b:
				return _failure("pair response samples are not continuous")
		record["post_a"] = post_a
		record["post_b"] = post_b

	for key in pairs:
		var record: Dictionary = pairs[key]
		if record["first_sequence"] < 0:
			return _failure("pair witness lacks attributed velocity samples")
		var a: RaceMotionTick.CarResult = record["a"]
		var b: RaceMotionTick.CarResult = record["b"]
		if record["pre_a"] != a.resolver_outcome.pre_response_velocity_m_s \
				or record["pre_b"] != b.resolver_outcome.pre_response_velocity_m_s:
			return _failure("pair pre velocity disagrees with committed resolver input")
		if record["post_a"] != a.resolver_outcome.final_velocity_m_s \
				or record["post_b"] != b.resolver_outcome.final_velocity_m_s:
			return _failure("pair post velocity disagrees with committed resolver outcome")
		if not _finite3(a.resolver_outcome.imparted_motion_m) \
				or not _finite3(b.resolver_outcome.imparted_motion_m):
			return _failure("pair imparted motion is nonfinite")
		report.pairs.append(record)
	report.pairs.sort_custom(_pair_before)
	return report

static func structure_error(result: RaceMotionTick.Result) -> String:
	if result == null:
		return "null motion result"
	for car_index in range(result.cars.size()):
		var car: RaceMotionTick.CarResult = result.cars[car_index]
		if not is_instance_valid(car):
			return "null car result"
		var wall_error := _wall_entries_error(car.wall_witnesses, car.id)
		if not wall_error.is_empty():
			return wall_error
		var plan_error := _plan_entries_error(car.initial_plan, car.id)
		if plan_error.is_empty():
			plan_error = _plan_entries_error(car.initial_slide_plan, car.id)
		if not plan_error.is_empty():
			return plan_error
		for plan_index in range(car.travel_plans.size()):
			plan_error = _plan_entries_error(car.travel_plans[plan_index], car.id)
			if not plan_error.is_empty():
				return plan_error
		for plan_index in range(car.correction_plans.size()):
			plan_error = _plan_entries_error(car.correction_plans[plan_index], car.id)
			if not plan_error.is_empty():
				return plan_error
		for segment_index in range(car.ordered_segments.size()):
			if not is_instance_valid(car.ordered_segments[segment_index]):
				return "%s: null ordered segment" % car.id
		var commit_error := _commit_entries_error(car.commit_result, car.id)
		if not commit_error.is_empty():
			return commit_error
	for witness_index in range(result.wall_witnesses.size()):
		if not is_instance_valid(result.wall_witnesses[witness_index]):
			return "null top-level wall witness"
	for pair_index in range(result.pair_witnesses.size()):
		if not is_instance_valid(result.pair_witnesses[pair_index]):
			return "null pair witness"
	for operation_index in range(result.response_witnesses.size()):
		var operation: CarCarResolver.ResponseOperation = result.response_witnesses[operation_index]
		if not is_instance_valid(operation):
			return "null response operation"
		for sample_index in range(operation.samples.size()):
			if not is_instance_valid(operation.samples[sample_index]):
				return "null response sample"
	if result.resolver_result != null:
		for outcome_index in range(result.resolver_result.outcomes.size()):
			if not is_instance_valid(result.resolver_result.outcomes[outcome_index]):
				return "null resolver outcome"
		for contact_index in range(result.resolver_result.contacts.size()):
			if not is_instance_valid(result.resolver_result.contacts[contact_index]):
				return "null resolver contact"
	for failure_index in range(result.failures.size()):
		if not is_instance_valid(result.failures[failure_index]):
			return "null failure record"
	return ""

static func _wall_entries_error(witnesses: Array, owner: String) -> String:
	for witness_index in range(witnesses.size()):
		if not is_instance_valid(witnesses[witness_index]):
			return "%s: null wall witness" % owner
	return ""

static func _plan_entries_error(plan: RaceWorldPhysics.Plan, owner: String) -> String:
	if plan == null:
		return ""
	for segment_index in range(plan.segments.size()):
		if not is_instance_valid(plan.segments[segment_index]):
			return "%s: null plan segment" % owner
	return ""

static func _commit_entries_error(commit: RaceWorldPhysics.CommitResult, owner: String) -> String:
	if commit == null:
		return ""
	for segment_index in range(commit.wall_contacts.size()):
		if not is_instance_valid(commit.wall_contacts[segment_index]):
			return "%s: null commit wall contact" % owner
	return ""

static func pair_key(id_a: String, id_b: String) -> String:
	return "%d:%s%d:%s" % [id_a.length(), id_a, id_b.length(), id_b]

static func _pair_before(left: Dictionary, right: Dictionary) -> bool:
	if left["first_sequence"] != right["first_sequence"]:
		return int(left["first_sequence"]) < int(right["first_sequence"])
	if left["contact_index"] != right["contact_index"]:
		return int(left["contact_index"]) < int(right["contact_index"])
	return String(left["key"]) < String(right["key"])

static func _valid_hull(value: Vector3) -> bool:
	return _finite3(value) and value.x > 0.0 and value.y > 0.0 and value.z > 0.0

static func _valid_normal(value: Vector3) -> bool:
	if not _finite3(value) or value.y != 0.0:
		return false
	var length := ImpactEvent.stable_norm(value)
	return is_finite(length) and absf(length - 1.0) <= NORMAL_TOLERANCE

static func _contact_frame(
	pair: RaceMotionTick.PairWitness, car: RaceMotionTick.CarResult, is_a: bool
) -> Transform3D:
	var start := pair.start_frame_a if is_a else pair.start_frame_b
	if pair.contact.speculative:
		return start
	var origin := start.origin + (car.proposed_transform.origin - start.origin) * pair.contact.toi_fraction
	return Transform3D(start.basis, origin)

static func _point_on_hull_surface(point: Vector3, frame: Transform3D, hull: Vector3) -> bool:
	if not _finite3(point) or not _valid_frame(frame):
		return false
	var local := frame.affine_inverse() * point
	if not _finite3(local):
		return false
	var half := hull * 0.5
	if absf(local.x) > half.x + CONTACT_SURFACE_TOLERANCE_M \
			or absf(local.y) > half.y + CONTACT_SURFACE_TOLERANCE_M \
			or absf(local.z) > half.z + CONTACT_SURFACE_TOLERANCE_M:
		return false
	var on_side := absf(absf(local.x) - half.x) <= CONTACT_SURFACE_TOLERANCE_M
	var on_end := absf(absf(local.z) - half.z) <= CONTACT_SURFACE_TOLERANCE_M
	return on_side or on_end

static func _valid_frame(frame: Transform3D) -> bool:
	return _finite3(frame.origin) and absf(frame.basis.determinant()) > 1e-6

static func _finite3(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)

static func _failure(reason: String) -> Report:
	var report := Report.new()
	report.refused.append(reason)
	return report
