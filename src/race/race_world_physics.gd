class_name RaceWorldPhysics
extends RefCounted
## Jolt static-world motion/query seam for the future J24 coordinator.
##
## A Session captures one body's tick-start pose. `plan()` performs bounded,
## nonmutating shape-motion queries against an explicit static collision mask.
## `commit()` alone writes the body, once per accepted path segment, using
## explicit displacement. This module has no motor, clock or velocity channel:
## proposed transforms are inputs and no velocity is integrated here.
##
## `CarContactWorldProbe.cast_hull()` can delegate to a planned query. Real racer
## hulls live outside the configured static mask; static queries never inherit
## the body's racer-inclusive collision mask.

## Mirrors the reviewed MotorBodyAdapter absolute work bounds.
const ABSOLUTE_MAX_SUBSTEPS := 32
const ABSOLUTE_MAX_SUBSTEP_LENGTH_M := 1.0
const MIN_SEGMENT_LENGTH_M := 1e-9
const MAX_CONTACTS_PER_SEGMENT := 8
## Largest accepted prediction/commit error before refusing the commit.
const MAX_COMMIT_DISCREPANCY_M := 1e-3
const ENDPOINT_BACKOFF_CLEARANCE_M := 0.00025
const ENDPOINT_HULL_OVERLAP_REASON := "accepted endpoint hull overlaps static geometry"

enum Status {
	IDLE,
	PLANNED,
	COMMITTED,
	REJECTED_INVALID_INPUT,
	REFUSED_MOTION_BOUND,
	REFUSED_STALE_PLAN,
	REFUSED_COMMIT_DISCREPANCY,
	FAILED_COMMIT,
	REFUSED_OVERLAPPING_COMMIT_START,
}

class Config extends RefCounted:
	## Required explicit static-world mask. Racer hulls must use other bits.
	var static_collision_mask := 1
	var hull_size_m := Vector3(1.8, 1.0, 3.8)
	var substep_max_length_m := 0.25
	var max_substeps := 16
	## Comparison slack for the over-envelope refusal only. It cannot exceed
	## one thousandth of a substep or one millimetre.
	var envelope_epsilon_m := 1e-6

	func is_valid() -> bool:
		if static_collision_mask == 0 or static_collision_mask < 0 \
				or static_collision_mask > 0x7fffffff:
			return false
		if not _usable_vector(hull_size_m) or hull_size_m.x <= 0.0 \
				or hull_size_m.y <= 0.0 or hull_size_m.z <= 0.0:
			return false
		if not is_finite(substep_max_length_m) or substep_max_length_m <= 0.0 \
				or substep_max_length_m > ABSOLUTE_MAX_SUBSTEP_LENGTH_M \
				or substep_max_length_m > hull_size_m.length():
			return false
		if max_substeps < 1 or max_substeps > ABSOLUTE_MAX_SUBSTEPS:
			return false
		if not is_finite(envelope_epsilon_m) or envelope_epsilon_m < 0.0 \
				or envelope_epsilon_m > minf(substep_max_length_m * 1e-3, 1e-3):
			return false
		return true

	func max_tick_travel_m() -> float:
		return substep_max_length_m * float(max_substeps)

	static func _usable_vector(value: Vector3) -> bool:
		return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)

class PathSegment extends RefCounted:
	var from_transform := Transform3D()
	var to_transform := Transform3D()
	var motion_m := Vector3.ZERO
	var fraction := 1.0
	var contact := false
	var contact_point := Vector3.ZERO
	var contact_normal := Vector3.ZERO
	var collider_id := -1
	var shape_index := -1

class Plan extends RefCounted:
	var status: Status = Status.IDLE
	var reason := ""
	var start_transform := Transform3D()
	var proposed_transform := Transform3D()
	var accepted_transform := Transform3D()
	var proposed_motion_m := Vector3.ZERO
	var accepted_motion_m := Vector3.ZERO
	var remainder_m := 0.0
	var substeps := 0
	var contact := false
	var wall_contact_point := Vector3.ZERO
	var wall_contact_normal := Vector3.ZERO
	var has_wall_contact := false
	var segments: Array[PathSegment] = []

class CommitResult extends RefCounted:
	var status: Status = Status.IDLE
	var reason := ""
	var start_transform := Transform3D()
	var committed_transform := Transform3D()
	var accepted_motion_m := Vector3.ZERO
	var remainder_m := 0.0
	var substeps := 0
	var prediction_commit_discrepancy_m := 0.0
	## Actual committed travel minus planned travel, world metres.
	var prediction_commit_difference_m := Vector3.ZERO
	var contact := false
	var wall_contact_point := Vector3.ZERO
	var wall_contact_normal := Vector3.ZERO
	var has_wall_contact := false
	## Every contacted committed segment, in movement order. The scalar wall
	## fields above retain the first wall witness for compatibility.
	var wall_contacts: Array[PathSegment] = []

class Session extends RefCounted:
	var status: Status = Status.IDLE
	var config: Config
	var body: CharacterBody3D
	var hull_shape: BoxShape3D
	var start_transform := Transform3D()
	var motion_plan: Plan
	var commit_result: CommitResult
	# One reusable static query; see _static_query().
	var _query: PhysicsShapeQueryParameters3D = null
	var _query_excludes_rid := false
	var _query_rid := RID()

	func _init(
		body_in: CharacterBody3D,
		hull_shape_in: BoxShape3D,
		config_in: Config
	) -> void:
		body = body_in
		hull_shape = hull_shape_in
		config = config_in
		if config == null:
			config = Config.new()
		if not _validate_input():
			status = Status.REJECTED_INVALID_INPUT
			return
		start_transform = body.global_transform
		status = Status.IDLE

	static func _usable_vector(value: Vector3) -> bool:
		return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)

	static func _usable_transform(value: Transform3D) -> bool:
		if not _usable_vector(value.origin):
			return false
		return absf(value.basis.determinant()) > 1e-6

	func _validate_input() -> bool:
		if body == null or hull_shape == null or config == null:
			return false
		if body.get_world_3d() == null or body.get_shape_owners().is_empty():
			return false
		if not config.is_valid():
			return false
		if hull_shape.size.distance_to(config.hull_size_m) > 1e-6:
			return false
		return _usable_transform(body.global_transform)

	## Plan from an explicit proposed transform without changing the body.
	## A failed plan leaves `status` failed and publishes no accepted segments.
	func plan(proposed_transform: Transform3D) -> Plan:
		var result := Plan.new()
		if status != Status.IDLE or not _validate_input():
			status = Status.REJECTED_INVALID_INPUT
			result.status = status
			result.reason = "session requires an idle valid body and one plan"
			return result
		if not _usable_transform(proposed_transform):
			status = Status.REJECTED_INVALID_INPUT
			result.status = status
			result.reason = "nonfinite or degenerate proposed transform"
			return result
		result.start_transform = start_transform
		result.proposed_transform = proposed_transform
		var desired := proposed_transform.origin - start_transform.origin
		result.proposed_motion_m = desired
		if desired.length() > config.max_tick_travel_m() + config.envelope_epsilon_m:
			status = Status.REFUSED_MOTION_BOUND
			result.status = status
			result.reason = "proposed travel %.6f m exceeds envelope %.6f m" % [
				desired.length(), config.max_tick_travel_m()
			]
			result.remainder_m = desired.length()
			return result

		# Translation uses the tick-start basis, matching the reviewed adapter.
		# Rotation is installed only at the accepted endpoint and overlap-checked.
		var cursor := start_transform.origin
		var remaining := desired
		while remaining.length() > MIN_SEGMENT_LENGTH_M \
				and result.substeps < config.max_substeps:
			var length := minf(remaining.length(), config.substep_max_length_m)
			var motion := remaining.normalized() * length
			var from := Transform3D(start_transform.basis, cursor)
			var query := _motion_query(from, motion)
			var fractions := body.get_world_3d().direct_space_state.cast_motion(query)
			var fraction := 1.0
			if not fractions.is_empty():
				fraction = clampf(float(fractions[0]), 0.0, 1.0)
			var segment := PathSegment.new()
			segment.from_transform = from
			segment.motion_m = motion
			segment.fraction = fraction
			segment.to_transform = Transform3D(start_transform.basis, cursor + motion * fraction)
			if fraction < 1.0:
				segment.contact = true
				_bind_contact(segment)
				result.contact = true
				if segment.contact_normal.length_squared() > 1e-12 \
						and absf(segment.contact_normal.normalized().dot(Vector3.UP)) <= 0.5:
					result.has_wall_contact = true
					result.wall_contact_point = segment.contact_point
					result.wall_contact_normal = segment.contact_normal
			result.segments.append(segment)
			result.accepted_motion_m += segment.motion_m * fraction
			cursor = segment.to_transform.origin
			remaining = desired - result.accepted_motion_m
			result.substeps += 1
			if fraction < 1.0:
				break

		result.remainder_m = remaining.length()
		if result.remainder_m > config.envelope_epsilon_m and not result.contact:
			status = Status.REFUSED_MOTION_BOUND
			result.status = status
			result.reason = "unapplied remainder %.6f m after %d substeps" % [
				result.remainder_m, result.substeps
			]
			return result
		# Rotation can put a hull corner across a wall without translation.
		# Only the endpoint orientation is checked; the intermediate sweep uses
		# the tick-start basis. This is not a continuous-rotation guarantee.
		if _hull_overlaps(Transform3D(proposed_transform.basis, cursor)):
			if proposed_transform.basis != start_transform.basis or not _backoff_translation_overlap(result):
				status = Status.REFUSED_MOTION_BOUND
				result.status = status
				result.reason = ENDPOINT_HULL_OVERLAP_REASON
				return result
			cursor = start_transform.origin + result.accepted_motion_m
		result.accepted_transform = Transform3D(proposed_transform.basis, cursor)
		motion_plan = result
		status = Status.PLANNED
		result.status = status
		return result

	## Apply only the planned accepted segments. No motor or velocity update.
	## Duplicate commits and a body moved since `begin` are refused. A commit
	## discrepancy rolls back to the captured tick-start pose.
	func commit() -> CommitResult:
		if status != Status.PLANNED or motion_plan == null:
			var rejected := CommitResult.new()
			rejected.start_transform = start_transform
			rejected.status = Status.REFUSED_STALE_PLAN
			rejected.reason = "commit requires an unconsumed valid plan"
			return rejected
		var planned := motion_plan
		status = Status.IDLE
		motion_plan = null
		return commit_plans([planned])

	## Commit a chain of already validated plans as one authoritative movement.
	## This additive phase API lets J24 keep resolver travel and positional
	## correction separate while writing each body only in this single call.
	## Each plan must start at the preceding plan's accepted transform. A phase
	## basis is installed at its boundary so a correction planned in the final
	## hull orientation is checked and committed in that same orientation.
	## Any invalid chain, stale pose or prediction error publishes no movement.
	func commit_plans(plans: Array[Plan]) -> CommitResult:
		var result := CommitResult.new()
		result.start_transform = start_transform
		if status != Status.IDLE:
			result.status = Status.REFUSED_STALE_PLAN
			result.reason = "phase commit requires an idle session"
			return result
		if plans.is_empty():
			result.status = Status.REFUSED_STALE_PLAN
			result.reason = "phase commit requires at least one plan"
			return result
		if not body.global_transform.is_equal_approx(start_transform):
			result.status = Status.REFUSED_STALE_PLAN
			result.reason = "body pose changed after plan"
			return result
		var expected_start := start_transform
		var planned_total := Vector3.ZERO
		var last_plan: Plan = null
		for plan in plans:
			if not (plan is Plan) or plan.status != Status.PLANNED:
				result.status = Status.REFUSED_STALE_PLAN
				result.reason = "phase commit requires valid planned phases"
				return result
			if not plan.start_transform.is_equal_approx(expected_start):
				result.status = Status.REFUSED_STALE_PLAN
				result.reason = "phase chain does not start at the preceding accepted pose"
				return result
			planned_total += plan.accepted_motion_m
			expected_start = plan.accepted_transform
			last_plan = plan

		var old_mask := body.collision_mask
		body.collision_mask = config.static_collision_mask
		var accepted := Vector3.ZERO
		var worst_error := 0.0
		var overlap_at_first_discrepancy := false
		var first_wall := true
		for plan in plans:
			body.global_transform = Transform3D(plan.start_transform.basis, body.global_transform.origin)
			for segment in plan.segments:
				var before := body.global_transform.origin
				var collision := body.move_and_collide(
					segment.motion_m * segment.fraction, false, 0.0, false, 8
				)
				var actual := segment.motion_m * segment.fraction
				if collision != null:
					actual = collision.get_travel()
				var predicted_end := before + segment.motion_m * segment.fraction
				var error := body.global_transform.origin.distance_to(predicted_end)
				if worst_error <= MAX_COMMIT_DISCREPANCY_M and error > MAX_COMMIT_DISCREPANCY_M:
					# A cast can ignore a wall that already overlaps this segment's
					# start. Diagnose it only after a collision proves a mismatch.
					overlap_at_first_discrepancy = collision != null and _hull_overlaps(
						Transform3D(body.global_transform.basis, before))
				worst_error = maxf(worst_error, error)
				accepted += actual
				result.substeps += 1
				if segment.contact:
					result.contact = true
					result.wall_contacts.append(segment)
					if segment.contact_normal.length_squared() > 1e-12 \
							and absf(segment.contact_normal.normalized().dot(Vector3.UP)) <= 0.5:
						result.has_wall_contact = true
						if first_wall:
							result.wall_contact_point = segment.contact_point
							result.wall_contact_normal = segment.contact_normal
							first_wall = false
		body.global_transform = Transform3D(last_plan.accepted_transform.basis, start_transform.origin + accepted)
		body.collision_mask = old_mask
		result.accepted_motion_m = accepted
		result.prediction_commit_discrepancy_m = worst_error
		result.prediction_commit_difference_m = accepted - planned_total
		result.committed_transform = body.global_transform
		result.remainder_m = maxf(0.0, (last_plan.proposed_transform.origin - result.committed_transform.origin).length())
		if worst_error > MAX_COMMIT_DISCREPANCY_M:
			body.global_transform = start_transform
			result.accepted_motion_m = Vector3.ZERO
			result.committed_transform = start_transform
			result.remainder_m = last_plan.proposed_motion_m.length()
			result.status = Status.REFUSED_OVERLAPPING_COMMIT_START if overlap_at_first_discrepancy \
				else Status.REFUSED_COMMIT_DISCREPANCY
			result.reason = "prediction/commit discrepancy %.6f m exceeds %.6f m" % [
				worst_error, MAX_COMMIT_DISCREPANCY_M
			]
		else:
			result.status = Status.COMMITTED
		status = result.status
		commit_result = result
		return result

	func query(_participant_id: String, from: Transform3D, motion_m: Vector3) -> RaceWorldPhysics.Plan:
		# One-shot resolver adapter: translation preserves the supplied basis.
		if not _usable_transform(from) or not _usable_vector(motion_m):
			var rejected := Plan.new()
			rejected.status = Status.REJECTED_INVALID_INPUT
			rejected.reason = "resolver query requires finite explicit inputs"
			return rejected
		return plan_from(from, Transform3D(from.basis, from.origin + motion_m))

	## Additive explicit-transform phase planner. Like `query()`, it consumes
	## its one-shot plan and leaves the session idle, but unlike `query()` it
	## can install a proposed endpoint orientation. J24 uses this for a final
	## yaw/orientation phase without writing a provisional body pose.
	func plan_from(from: Transform3D, proposed_transform: Transform3D) -> RaceWorldPhysics.Plan:
		if status != Status.IDLE:
			var rejected := Plan.new()
			rejected.status = Status.REJECTED_INVALID_INPUT
			rejected.reason = "explicit phase plan requires an idle session"
			return rejected
		var coordinator_start := start_transform
		start_transform = from
		var result := plan(proposed_transform)
		start_transform = coordinator_start
		status = Status.IDLE
		motion_plan = null
		return result

	## How far short of `motion_m` a commit from `from` stops because the hull
	## there already overlaps static geometry; 0 when it overlaps none or the
	## motion clears it. cast_motion ignores any body the hull starts inside
	## (Godot's cast_motion contract), so plan() cannot see that body, while
	## commit's move_and_collide stops at it. This asks the commit's own body
	## motion test, with the commit's margin and contact count.
	func inside_start_shortfall_m(from: Transform3D, motion_m: Vector3) -> float:
		if not _usable_transform(from) or not _usable_vector(motion_m) or not _hull_overlaps(from):
			return 0.0
		var previous_mask := body.collision_mask
		body.collision_mask = config.static_collision_mask
		var collision := KinematicCollision3D.new()
		var blocked := body.test_move(from, motion_m, collision, 0.0, false, MAX_CONTACTS_PER_SEGMENT)
		body.collision_mask = previous_mask
		return (motion_m - collision.get_travel()).length() if blocked else 0.0

	# Some Jolt casts report a safe fraction whose endpoint still intersects.
	# Clip only a translation with a clear preceding segment and an independently
	# identified opposing wall witness. Otherwise retain the existing refusal.
	func _backoff_translation_overlap(plan: Plan) -> bool:
		if not _body_matches_query_hull() or plan.segments.is_empty():
			return false
		for index in range(plan.segments.size() - 1):
			if _hull_overlaps(plan.segments[index].to_transform):
				return false
		var last: PathSegment = plan.segments.back()
		if last.fraction <= 0.0 or _hull_overlaps(last.from_transform):
			return false
		var hits := body.get_world_3d().direct_space_state.intersect_shape(
			_motion_query(last.to_transform, Vector3.ZERO), MAX_CONTACTS_PER_SEGMENT)
		# Multiple overlapping shapes cannot be attributed unambiguously.
		if hits.size() != 1:
			return false
		var low := 0.0
		var high := last.fraction
		for _iteration in range(20):
			var middle := (low + high) * 0.5
			var at := Transform3D(last.from_transform.basis, last.from_transform.origin + last.motion_m * middle)
			if _hull_overlaps(at):
				high = middle
			else:
				low = middle
		# If there is no room to retreat, keeping a stationary wall contact can
		# glue the car to the barrier. Preserve the existing recovery instead.
		if low * last.motion_m.length() <= ENDPOINT_BACKOFF_CLEARANCE_M:
			return false
		low -= ENDPOINT_BACKOFF_CLEARANCE_M / last.motion_m.length()
		var witness := PathSegment.new()
		witness.from_transform = last.from_transform
		witness.motion_m = last.motion_m
		witness.fraction = low
		witness.to_transform = Transform3D(last.from_transform.basis, last.from_transform.origin + last.motion_m * low)
		var overlaps := _hull_overlaps(witness.to_transform)
		if overlaps:
			# Near a grazing contact the first clear interval can be too narrow
			# for the fixed clearance to reach a stable endpoint.
			for scale: float in [0.9375, 0.875, 0.75, 0.5]:
				witness.fraction = low * scale
				if witness.fraction * last.motion_m.length() <= ENDPOINT_BACKOFF_CLEARANCE_M:
					return false
				witness.to_transform.origin = last.from_transform.origin + last.motion_m * witness.fraction
				overlaps = _hull_overlaps(witness.to_transform)
				if not overlaps:
					break
		if overlaps or not _backoff_path_is_clear(plan, witness):
			return false
		if not _bind_backoff_contact(witness, hits):
			return false
		plan.accepted_motion_m += last.motion_m * (witness.fraction - last.fraction)
		last.fraction = witness.fraction
		last.to_transform = witness.to_transform
		last.contact = true
		last.contact_point = witness.contact_point
		last.contact_normal = witness.contact_normal
		last.collider_id = witness.collider_id
		last.shape_index = witness.shape_index
		plan.remainder_m = (plan.proposed_motion_m - plan.accepted_motion_m).length()
		plan.contact = true
		if not plan.has_wall_contact:
			plan.has_wall_contact = true
			plan.wall_contact_point = witness.contact_point
			plan.wall_contact_normal = witness.contact_normal
		return true

	# The body sweep and explicit hull overlap query must describe the same
	# geometry. More complex body shapes retain the existing refusal path.
	func _body_matches_query_hull() -> bool:
		var owners := body.get_shape_owners()
		if owners.size() != 1:
			return false
		var owner_id: int = owners[0]
		return not body.is_shape_owner_disabled(owner_id) \
			and body.shape_owner_get_transform(owner_id) == Transform3D.IDENTITY \
			and body.shape_owner_get_shape_count(owner_id) == 1 \
			and body.shape_owner_get_shape(owner_id, 0) == hull_shape

	# Endpoint overlap is not necessarily monotonic along a segment. Verify
	# each proposed leg with the same nonmutating body sweep used for commit.
	func _backoff_path_is_clear(plan: Plan, clipped: PathSegment) -> bool:
		for index in range(plan.segments.size() - 1):
			var earlier: PathSegment = plan.segments[index]
			if not _body_sweep_is_clear(earlier.from_transform, earlier.motion_m * earlier.fraction):
				return false
		return _body_sweep_is_clear(clipped.from_transform, clipped.motion_m * clipped.fraction)

	func _body_sweep_is_clear(from: Transform3D, motion: Vector3) -> bool:
		if motion.length_squared() <= 1e-18:
			return true
		var previous_mask := body.collision_mask
		body.collision_mask = config.static_collision_mask
		var blocked := body.test_move(from, motion, null, 0.0, false, MAX_CONTACTS_PER_SEGMENT)
		body.collision_mask = previous_mask
		return not blocked

	# Match both collider and shape: a course body can own many distinct shapes.
	# The witness must be an opposing wall at the endpoint that actually overlapped.
	func _bind_backoff_contact(segment: PathSegment, overlaps: Array) -> bool:
		var direction := segment.motion_m.normalized()
		var previous_mask := body.collision_mask
		body.collision_mask = config.static_collision_mask
		var collision := KinematicCollision3D.new()
		var hit := body.test_move(
			Transform3D(segment.to_transform.basis, segment.to_transform.origin - direction * 0.02),
			direction * 0.04, collision, 0.0, false, MAX_CONTACTS_PER_SEGMENT)
		body.collision_mask = previous_mask
		if not hit:
			return false
		var found := false
		for index in range(collision.get_collision_count()):
			var collider := collision.get_collider(index)
			if collider == null:
				continue
			var collider_id := collider.get_instance_id()
			var shape_index := collision.get_collider_shape_index(index)
			if not _matches_overlap_hit(overlaps, collider_id, shape_index):
				continue
			var normal := collision.get_normal(index)
			if not _usable_vector(normal) or normal.length_squared() <= 1e-12 \
					or absf(normal.normalized().dot(Vector3.UP)) > 0.5 \
					or normal.dot(segment.motion_m) >= -1e-9:
				continue
			if not found or normal.dot(segment.motion_m) < segment.contact_normal.dot(segment.motion_m):
				segment.contact_normal = normal
				segment.contact_point = collision.get_position(index)
				segment.collider_id = collider_id
				segment.shape_index = shape_index
				found = true
		return found

	func _matches_overlap_hit(overlaps: Array, collider_id: int, shape_index: int) -> bool:
		for overlap in overlaps:
			if int(overlap.get("collider_id", -1)) == collider_id and int(overlap.get("shape", -1)) == shape_index:
				return true
		return false

	func _motion_query(from: Transform3D, motion: Vector3) -> PhysicsShapeQueryParameters3D:
		return _static_query(from, motion)

	func _hull_overlaps(at: Transform3D) -> bool:
		var query := _static_query(at, Vector3.ZERO)
		return not body.get_world_3d().direct_space_state.intersect_shape(query, MAX_CONTACTS_PER_SEGMENT).is_empty()

	# A tick issues several sweeps and overlap checks per session. Each one is
	# consumed before the next, so one query object is reconfigured with the
	# same field values a fresh query would carry. Only the exclusion list,
	# an array copy, is kept while the body RID is unchanged.
	func _static_query(at: Transform3D, motion: Vector3) -> PhysicsShapeQueryParameters3D:
		if _query == null:
			_query = PhysicsShapeQueryParameters3D.new()
			_query.margin = 0.0
			_query.collide_with_bodies = true
			_query.collide_with_areas = false
		var rid := body.get_rid()
		if not _query_excludes_rid or rid != _query_rid:
			_query.exclude = [rid]
			_query_rid = rid
			_query_excludes_rid = true
		_query.shape = hull_shape
		_query.collision_mask = config.static_collision_mask
		_query.transform = at
		_query.motion = motion
		return _query

	## cast_motion intentionally supplies no witness. Recover the blocking
	## witness with a bounded nonmutating test_move at the accepted endpoint.
	## Jolt 4.7.2 intersect_shape returns identity but no normal/point here.
	## Scope the query mask without moving the body, then restore it immediately.
	func _bind_contact(segment: PathSegment) -> void:
		var direction := segment.motion_m.normalized()
		var old_mask := body.collision_mask
		body.collision_mask = config.static_collision_mask
		var collision := KinematicCollision3D.new()
		var hit := body.test_move(
			Transform3D(
				segment.to_transform.basis,
				segment.to_transform.origin - direction * 0.02
			),
			direction * 0.04, collision, 0.0, false, MAX_CONTACTS_PER_SEGMENT
		)
		body.collision_mask = old_mask
		if not hit:
			return
		for index in range(collision.get_collision_count()):
			var collider := collision.get_collider(index)
			if collider == null:
				continue
			var normal := collision.get_normal(index)
			if not _usable_vector(normal):
				continue
			# Most opposed to the blocked segment wins; first contact breaks ties.
			if segment.contact_normal == Vector3.ZERO \
					or normal.dot(segment.motion_m) < segment.contact_normal.dot(segment.motion_m):
				segment.contact_normal = normal
				segment.contact_point = collision.get_position(index)
				segment.collider_id = collider.get_instance_id()
				segment.shape_index = collision.get_collider_shape_index(index)

static func _positive_finite(value: Vector3) -> bool:
	return _usable_vector(value) and value.x > 0.0 and value.y > 0.0 and value.z > 0.0

static func _usable_vector(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)

static func _usable_transform(value: Transform3D) -> bool:
	if not _usable_vector(value.origin):
		return false
	return absf(value.basis.determinant()) > 1e-6
