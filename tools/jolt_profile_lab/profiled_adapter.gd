extends RefCounted
## Instrumented mirror of `MotorBodyAdapter.step()` for the Jolt profile lab.
##
## Measurement only. The mirror performs the same engine calls in the same
## order as the committed adapter and reuses the adapter's own static query,
## contact and response helpers, so the queries it times are the committed
## queries. It adds `Time.get_ticks_usec()` stamps around each phase:
##
##   motor      input validation and `ArcadeMotor.propose`
##   sweep_cast primary `cast_motion` prediction per substep
##   sweep_test secondary diagnostic `test_move` per substep
##   commit     `move_and_collide` per substep plus the final body write
##   yaw_probe  installed-hull `intersect_shape` probes and probe box setup
##   other      the remaining adapter bookkeeping (total minus the above)
##
## The lab proves the mirror is faithful at run time: a run that steps the
## real `MotorBodyAdapter.step()` must produce the same pose digest as the
## mirrored run in a fresh world. If the committed adapter changes and the
## mirror drifts, that parity check fails loudly instead of timing a different
## algorithm.

const Adapter := preload("res://src/simulation/motor_body_adapter.gd")


## Per-call phase accumulators, microseconds. One instance per lab run is
## reset by the caller before every adapter call.
class Phases extends RefCounted:
	var motor := 0
	var sweep_cast := 0
	var sweep_test := 0
	var commit := 0
	var yaw_probe := 0
	var other := 0
	var total := 0
	var substeps := 0
	var yaw_probe_calls := 0

	func reset() -> void:
		motor = 0
		sweep_cast = 0
		sweep_test = 0
		commit = 0
		yaw_probe = 0
		other = 0
		total = 0
		substeps = 0
		yaw_probe_calls = 0


static func step(
	body: CharacterBody3D,
	hull_shape: BoxShape3D,
	state_in: CarState,
	command: DriverCommand,
	tuning: ArcadeMotor.MotorTuning,
	config: MotorBodyAdapter.Config,
	phases: Phases
) -> MotorBodyAdapter.Result:
	var dt := Adapter.DT
	var t_begin := Time.get_ticks_usec()
	var result := MotorBodyAdapter.Result.new()
	if body == null or hull_shape == null or state_in == null or command == null \
			or tuning == null or config == null:
		return _finish(Adapter._reject(result, "null body/shape/state/command/tuning/config"), phases, t_begin)
	if not config.is_valid():
		return _finish(Adapter._reject(result, "invalid motor-body config"), phases, t_begin)
	if body.get_world_3d() == null:
		return _finish(Adapter._reject(result, "body is not inside a physics world"), phases, t_begin)
	if not body.scale.is_equal_approx(Vector3.ONE):
		return _finish(Adapter._reject(result, "scaled body is outside the documented box-hull envelope"), phases, t_begin)
	if not state_in.is_finite():
		return _finish(Adapter._reject(result, "nonfinite car state"), phases, t_begin)
	if not command.is_normalized():
		return _finish(Adapter._reject(result, "unnormalized or nonfinite driver command"), phases, t_begin)
	if not tuning.is_valid():
		return _finish(Adapter._reject(result, "invalid motor tuning"), phases, t_begin)
	if hull_shape.size.distance_to(config.hull_size_m) > Adapter.HULL_MATCH_TOLERANCE_M:
		return _finish(Adapter._reject(result, "collision hull does not match the documented envelope"), phases, t_begin)

	var proposal := ArcadeMotor.propose(state_in, command, tuning, dt, 0.0, 1.0, 0.0)
	if proposal == null:
		return _finish(Adapter._reject(result, "pure motor refused the validated inputs"), phases, t_begin)
	result.proposed_state = proposal.state
	result.proposed_motion_m = Adapter.road_vector_to_world(proposal.displacement_m)
	result.motor_yaw_delta_rad = proposal.yaw_delta_rad
	var t_motor := Time.get_ticks_usec()
	phases.motor += t_motor - t_begin

	var desired := result.proposed_motion_m
	if desired.length() > config.max_tick_travel_m() + config.envelope_epsilon_m:
		result.status = Adapter.Status.REFUSED_MOTION_BOUND
		result.rejection_reason = (
			"proposed travel %.6f m exceeds envelope %.6f m"
			% [desired.length(), config.max_tick_travel_m()]
		)
		result.committed_state = state_in.copy()
		result.remainder_m = desired.length()
		return _finish(result, phases, t_begin)

	var start := body.global_transform
	result.start_transform = start
	var simulated := start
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
	var wall_points: Array = []
	var wall_transforms: Array = []
	var substeps := 0

	while remaining.length() > Adapter.MIN_SEGMENT_LENGTH_M and substeps < config.max_substeps:
		var segment_length: float = minf(remaining.length(), config.substep_max_length_m)
		var motion := remaining.normalized() * segment_length

		var t0 := Time.get_ticks_usec()
		var safe_fraction := Adapter._cast_safe_fraction(body, hull_shape, simulated, motion, config)
		var t1 := Time.get_ticks_usec()
		var predicted_segment := motion * safe_fraction
		var test_travel := Adapter._test_move_travel(body, simulated, motion, config)
		var t2 := Time.get_ticks_usec()
		var collision := body.move_and_collide(
			motion, false, config.commit_safe_margin_m, false, 8
		)
		var t3 := Time.get_ticks_usec()
		phases.sweep_cast += t1 - t0
		phases.sweep_test += t2 - t1
		phases.commit += t3 - t2

		var actual := motion
		if collision != null:
			actual = collision.get_travel()
			hit = true
			var collision_transform := Transform3D(simulated.basis, simulated.origin + actual)
			var collected := Adapter._collect_collision_contacts(collision, config, collision_transform)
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

	phases.substeps += substeps
	if remaining.length() > config.envelope_epsilon_m and not stopped_short:
		var t_restore := Time.get_ticks_usec()
		body.global_transform = start
		phases.commit += Time.get_ticks_usec() - t_restore
		result.status = Adapter.Status.REFUSED_MOTION_BOUND
		result.rejection_reason = (
			"unapplied remainder %.6f m after %d substeps"
			% [remaining.length(), substeps]
		)
		result.committed_state = state_in.copy()
		result.remainder_m = remaining.length()
		return _finish(result, phases, t_begin)

	var final_origin := start.origin + accepted
	var proposed_heading := proposal.state.heading_rad
	var yaw_delta := proposed_heading - state_in.heading_rad
	var applied_heading := proposed_heading
	var heading_constrained := false
	if absf(yaw_delta) > 0.0:
		var t_probe := Time.get_ticks_usec()
		var probe_shape := BoxShape3D.new()
		probe_shape.size = (
			hull_shape.size - Vector3.ONE * (2.0 * config.orientation_contact_tolerance_m)
		)
		phases.yaw_probe_calls += 1
		if Adapter._hull_overlaps_at(body, probe_shape, final_origin, proposed_heading):
			phases.yaw_probe_calls += 1
			if Adapter._hull_overlaps_at(body, probe_shape, final_origin, state_in.heading_rad):
				body.global_transform = start
				phases.yaw_probe += Time.get_ticks_usec() - t_probe
				result.status = Adapter.Status.REFUSED_ORIENTATION
				result.rejection_reason = (
					"installed hull overlaps wall-like geometry at tick-start heading"
				)
				result.committed_state = null
				result.remainder_m = remaining.length()
				return _finish(result, phases, t_begin)
			var safe_fraction := 0.0
			var blocked_fraction := 1.0
			for _index in range(Adapter.MAX_HEADING_CONSTRAINT_PROBES):
				var mid := 0.5 * (safe_fraction + blocked_fraction)
				var candidate_heading := state_in.heading_rad + mid * yaw_delta
				phases.yaw_probe_calls += 1
				if Adapter._hull_overlaps_at(body, probe_shape, final_origin, candidate_heading):
					blocked_fraction = mid
				else:
					safe_fraction = mid
			var constrained_heading := state_in.heading_rad + safe_fraction * yaw_delta
			phases.yaw_probe_calls += 1
			if Adapter._hull_overlaps_at(body, probe_shape, final_origin, constrained_heading):
				constrained_heading = state_in.heading_rad
			applied_heading = constrained_heading
			heading_constrained = constrained_heading != proposed_heading
		phases.yaw_probe += Time.get_ticks_usec() - t_probe

	var committed := proposal.state.copy()
	committed.position_m = state_in.position_m + Adapter.world_vector_to_road(accepted)
	committed.heading_rad = applied_heading
	var committed_velocity_road := proposal.state.velocity_m_s
	if heading_constrained:
		committed_velocity_road = Adapter._reproject_velocity_road(
			proposal.state.velocity_m_s, proposed_heading, applied_heading
		)
	var velocity_world := Adapter.road_vector_to_world(committed_velocity_road)
	var authoritative_wall_normal := Vector3.ZERO
	var authoritative_wall_point := Vector3.ZERO
	var has_authoritative_wall_point := false
	var witness_pre_velocity := Vector3.ZERO
	var witness_post_velocity := Vector3.ZERO
	var witness_transform := Transform3D()
	var has_wall_response_witness := false
	if wall_hit:
		var selected_wall_contact := Adapter._select_wall_contact(
			wall_normals, wall_points, velocity_world, wall_transforms
		)
		authoritative_wall_normal = Adapter._select_wall_response_normal(
			wall_normals, velocity_world
		)
		witness_pre_velocity = velocity_world
		velocity_world = Adapter._apply_wall_response(
			velocity_world, authoritative_wall_normal, config
		)
		witness_post_velocity = velocity_world
		if selected_wall_contact["valid"]:
			authoritative_wall_point = selected_wall_contact["point"]
			has_authoritative_wall_point = true
		if selected_wall_contact["valid"] and selected_wall_contact["frame_valid"]:
			witness_transform = selected_wall_contact["transform"]
			has_wall_response_witness = true
	committed.velocity_m_s = Adapter.world_vector_to_road(velocity_world)

	var committed_transform := Transform3D(
		Adapter.basis_from_heading(committed.heading_rad), start.origin + accepted
	)
	var t_write := Time.get_ticks_usec()
	body.global_transform = committed_transform
	phases.commit += Time.get_ticks_usec() - t_write

	result.status = Adapter.Status.COMMITTED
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
	result.substeps = substeps
	result.committed_transform = committed_transform
	return _finish(result, phases, t_begin)


static func _finish(
	result: MotorBodyAdapter.Result, phases: Phases, t_begin: int
) -> MotorBodyAdapter.Result:
	phases.total += Time.get_ticks_usec() - t_begin
	phases.other = phases.total - (
		phases.motor + phases.sweep_cast + phases.sweep_test + phases.commit + phases.yaw_probe
	)
	return result
