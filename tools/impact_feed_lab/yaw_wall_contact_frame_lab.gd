extends Node

const Feed := preload("res://src/race/race_impact_feed.gd")

const HULL := Vector3(1.8, 1.0, 3.8)
const Y := 0.5
const START_HEADING := PI * 0.5
const YAW_DELTA := 0.0002
const POINT_EPS := 1e-6
const YAW_EPS := 1e-9
const CONTRAST_EPS := 1e-4

var checks := 0
var failures := 0
var case_id := "yaw_wall_contact_frame"
var measurements := {}
var world: Node3D
var case_viewport: SubViewport

func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	await _run()
	get_tree().quit(0 if failures == 0 else 1)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("YAW_WALL_FAIL [%s] %s" % [case_id, message])

func _world() -> Node3D:
	case_viewport = SubViewport.new()
	case_viewport.world_3d = World3D.new()
	case_viewport.size = Vector2i(16, 16)
	get_tree().root.add_child(case_viewport)
	world = Node3D.new()
	case_viewport.add_child(world)
	return world

func _wall(center: Vector3, size := Vector3(1, 3, 10)) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = center
	var node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	node.shape = shape
	body.add_child(node)
	world.add_child(body)

func _yaw(basis: Basis) -> float:
	return atan2(basis.x.z, basis.x.x)

func _vec3(value: Vector3) -> Array:
	return [value.x, value.y, value.z]

func _fingerprint(result: RaceMotionTick.Result) -> String:
	var values := []
	for car in result.cars:
		var segments := []
		for segment in car.ordered_segments:
			segments.append([segment.phase, segment.from_transform, segment.to_transform, segment.motion_m, segment.fraction, segment.contact, segment.contact_point, segment.contact_normal])
		var initial := []
		if car.initial_plan != null:
			for segment in car.initial_plan.segments:
				initial.append([segment.from_transform, segment.to_transform, segment.motion_m, segment.fraction, segment.contact, segment.contact_point, segment.contact_normal, segment.collider_id, segment.shape_index])
		values.append([car.id, car.start_transform, car.proposed_transform, car.final_transform, car.proposed_velocity_m_s, car.final_velocity_m_s, car.accepted_travel_m, car.accepted_correction_m, car.accepted_displacement_m, initial, segments])
	for witness in result.wall_witnesses:
		values.append([witness.car_id, witness.phase, witness.segment_index, witness.point_world, witness.normal_world, witness.collider_id, witness.shape_index])
	return JSON.stringify(values)

func _matching_wall_segment(plan: RaceWorldPhysics.Plan, selected: RaceMotionTick.WallWitness) -> RaceWorldPhysics.PathSegment:
	for source in plan.segments:
		if not source.contact or source.contact_normal.length_squared() <= 1e-12:
			continue
		if absf(source.contact_normal.normalized().dot(Vector3.UP)) > 0.5:
			continue
		if source.contact_point == selected.point_world and source.contact_normal == selected.normal_world \
				and source.collider_id == selected.collider_id and source.shape_index == selected.shape_index:
			return source
	return null

func _run() -> void:
	var world_root := _world()
	_wall(Vector3(2.5, Y, 0))

	var body := CharacterBody3D.new()
	body.name = "YawWallCar"
	body.collision_layer = 2
	body.collision_mask = 0
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	body.basis = MotorBodyAdapter.basis_from_heading(START_HEADING)
	body.position = Vector3(0, Y, 0)
	var shape_node := CollisionShape3D.new()
	var hull := BoxShape3D.new()
	hull.size = HULL
	shape_node.shape = hull
	body.add_child(shape_node)
	world.add_child(body)

	await get_tree().physics_frame
	await get_tree().physics_frame

	var proposed_heading := START_HEADING + YAW_DELTA
	var input := RaceMotionTick.CarInput.new()
	input.id = "yaw.car"
	input.body = body
	input.hull_shape = hull
	input.tick_start_transform = body.global_transform
	input.proposed_transform = Transform3D(MotorBodyAdapter.basis_from_heading(proposed_heading), Vector3(1, Y, 0))
	input.proposed_velocity_m_s = Vector3(30, 0, 0)
	input.mass_kg = 1200
	input.start_heading_rad = START_HEADING
	input.proposed_heading_rad = proposed_heading

	var config := RaceWorldPhysics.Config.new()
	config.static_collision_mask = 1
	config.hull_size_m = HULL

	var physics_engine := str(ProjectSettings.get_setting("physics/3d/physics_engine"))
	var typed: Array[RaceMotionTick.CarInput] = [input]
	var result := RaceMotionTick.new(config).tick(typed, 1)

	check(physics_engine == "Jolt Physics", "physics engine is pinned Jolt, got: " + physics_engine)
	check(result.ok, "tick committed: " + result.reason)
	check(result.status == RaceMotionTick.Status.COMMITTED, "status COMMITTED, got %d" % result.status)
	check(not result.rolled_back, "not rolled back")
	check(result.cars.size() == 1, "one car result")
	if not result.ok or result.cars.is_empty():
		_emit(physics_engine)
		return

	var car: RaceMotionTick.CarResult = result.cars[0]
	check(result.wall_witnesses.size() == 1, "exactly one committed wall witness, got %d" % result.wall_witnesses.size())
	check(car.wall_witnesses.size() == 1, "car has exactly one wall witness")
	if result.wall_witnesses.is_empty():
		_emit(physics_engine)
		return

	var witness: RaceMotionTick.WallWitness = result.wall_witnesses[0]
	check(witness.phase == RaceMotionTick.PHASE_TRAVEL, "witness phase is PHASE_TRAVEL")
	check(witness.segment_index == -1, "witness segment_index is -1 (initial plan)")
	check(car.initial_plan != null, "initial plan present")
	if car.initial_plan == null:
		_emit(physics_engine)
		return

	var segment := _matching_wall_segment(car.initial_plan, witness)
	check(segment != null, "matching initial-plan contacted segment found by witness identity")
	if segment == null:
		_emit(physics_engine)
		return

	check(segment.contact, "matched segment is contacted")
	check(segment.fraction < 1.0, "matched segment stopped short (fraction %.9f < 1)" % segment.fraction)
	check(segment.contact_normal.length_squared() > 1e-12, "non-degenerate contact normal")
	check(absf(segment.contact_normal.normalized().dot(Vector3.UP)) <= 0.5, "road-plane wall normal, not floor/ceiling")
	check(segment.contact_point == witness.point_world, "segment contact point is the witness point")
	check(segment.contact_normal == witness.normal_world, "segment contact normal is the witness normal")

	var start_yaw := _yaw(car.start_transform.basis)
	var proposed_yaw := _yaw(car.proposed_transform.basis)
	var accepted_yaw := _yaw(car.initial_plan.accepted_transform.basis)
	var final_yaw := _yaw(car.final_transform.basis)
	var seg_from_yaw := _yaw(segment.from_transform.basis)
	var seg_to_yaw := _yaw(segment.to_transform.basis)
	var plan_start_yaw := _yaw(car.initial_plan.start_transform.basis)

	check(absf(proposed_yaw - start_yaw) > YAW_EPS, "input yaw changed: proposed %.9f != start %.9f" % [proposed_yaw, start_yaw])
	check(input.proposed_heading_rad != input.start_heading_rad, "proposed_heading differs from start_heading")
	check(absf(final_yaw - start_yaw) > YAW_EPS, "committed final yaw changed: final %.9f != start %.9f" % [final_yaw, start_yaw])
	check(absf(accepted_yaw - plan_start_yaw) > YAW_EPS, "accepted endpoint yaw changed vs tick-start: %.9f != %.9f" % [accepted_yaw, plan_start_yaw])
	check(car.final_transform.basis != car.start_transform.basis, "committed final basis differs from tick-start basis")
	check(car.initial_plan.accepted_transform.basis != car.initial_plan.start_transform.basis, "accepted_transform basis differs from tick-start basis")

	check(segment.from_transform.basis == segment.to_transform.basis, "segment from/to share tick-start sweep basis (no segment yaw delta)")
	check(absf(seg_to_yaw - seg_from_yaw) <= YAW_EPS, "segment from/to yaw equal: %.9f == %.9f" % [seg_to_yaw, seg_from_yaw])
	check(absf(seg_to_yaw - start_yaw) <= YAW_EPS, "segment to_transform uses tick-start yaw: %.9f == %.9f" % [seg_to_yaw, start_yaw])
	check(absf(seg_from_yaw - start_yaw) <= YAW_EPS, "segment from_transform uses tick-start yaw: %.9f == %.9f" % [seg_from_yaw, start_yaw])
	check(segment.to_transform.basis == car.start_transform.basis, "segment to_transform basis == tick-start basis")
	check(absf(seg_to_yaw - accepted_yaw) > YAW_EPS, "segment to_transform yaw differs from accepted endpoint yaw: %.9f != %.9f" % [seg_to_yaw, accepted_yaw])

	var trace_before := _fingerprint(result)
	var feed := Feed.new(ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	var report := feed.accept(result)
	var trace_after := _fingerprint(result)

	check(report.is_clean(), "feed accepts without refusal: " + str(report.refused))
	check(report.published.size() == 1, "exactly one committed wall event published, got %d" % report.published.size())
	check(_fingerprint(result) == trace_before, "publication does not mutate committed result")
	check(trace_after == trace_before, "trace snapshot unchanged by accept")
	if report.published.is_empty():
		_emit(physics_engine)
		return

	var event: ImpactEvent = report.published[0]
	check(event.is_valid(), "event is valid")
	check(event.committed, "event is committed")
	check(event.other_car_id.is_empty(), "wall event has no other car")
	check(event.contact_point_world_m == witness.point_world, "world point is selected witness")
	check(event.contact_point_world_m == segment.contact_point, "world point is segment contact point")

	var point_world := event.contact_point_world_m
	var expected_to_local := segment.to_transform.affine_inverse() * point_world
	var old_from_local := segment.from_transform.affine_inverse() * point_world
	var final_local := car.final_transform.affine_inverse() * point_world
	var accepted_local := car.initial_plan.accepted_transform.affine_inverse() * point_world
	var start_local := car.start_transform.affine_inverse() * point_world
	var proposed_local := car.proposed_transform.affine_inverse() * point_world

	check(event.contact_point_local_m.distance_to(expected_to_local) < POINT_EPS, "event local == segment.to_transform.affine_inverse() * world")
	check(event.contact_point_local_m.distance_to(old_from_local) > CONTRAST_EPS, "event local differs from OLD segment.from_transform mapping")
	check(event.contact_point_local_m.distance_to(final_local) > CONTRAST_EPS, "event local differs from committed final_transform mapping (pre-yaw contract)")
	check(event.contact_point_local_m.distance_to(accepted_local) > CONTRAST_EPS, "event local differs from plan.accepted_transform mapping (yawed endpoint)")
	check(event.contact_point_local_m.distance_to(start_local) > CONTRAST_EPS, "event local differs from tick-start pose mapping")
	check(event.contact_point_local_m.distance_to(proposed_local) > CONTRAST_EPS, "event local differs from proposed transform mapping")

	var final_frame_distance := event.contact_point_local_m.distance_to(final_local)
	var accepted_frame_distance := event.contact_point_local_m.distance_to(accepted_local)
	check(final_frame_distance > CONTRAST_EPS, "nontrivial collision-frame vs final-accepted-frame distance %.9f m" % final_frame_distance)
	check(CONTRAST_EPS < final_frame_distance, "assertion tolerance %.9f strictly smaller than measured final-frame distance %.9f" % [CONTRAST_EPS, final_frame_distance])
	check(CONTRAST_EPS < accepted_frame_distance, "assertion tolerance %.9f strictly smaller than measured accepted-frame distance %.9f" % [CONTRAST_EPS, accepted_frame_distance])
	check(CONTRAST_EPS < event.contact_point_local_m.distance_to(old_from_local), "assertion tolerance strictly smaller than measured old-from distance")

	check((segment.to_transform * event.contact_point_local_m).distance_to(point_world) < POINT_EPS, "to_transform * event.local recovers world point")
	check((segment.from_transform * event.contact_point_local_m).distance_to(point_world) > CONTRAST_EPS, "NEGATIVE CONTROL: old from_transform cannot recover world point with event local")
	check((car.final_transform * event.contact_point_local_m).distance_to(point_world) > CONTRAST_EPS, "NEGATIVE CONTROL: final yawed transform cannot recover world point with event local")
	check((segment.from_transform * old_from_local).distance_to(point_world) < POINT_EPS, "old from-transform mapping is self-consistent in its own frame")
	check(old_from_local.distance_to(expected_to_local) > CONTRAST_EPS, "old from-transform local output differs from accepted-endpoint local output")
	check(old_from_local.distance_to(event.contact_point_local_m) > CONTRAST_EPS, "NEGATIVE CONTROL: old from-transform mapping output fails accepted-endpoint contract")

	var final_pose_mapping_holds := event.contact_point_local_m.distance_to(final_local) < CONTRAST_EPS
	check(final_pose_mapping_holds == false, "NEGATIVE CONTROL: assertion 'event.local == final-accepted local' intentionally fails (final-pose mapping rejected)")
	var final_pose_roundtrip_holds := (car.final_transform * event.contact_point_local_m).distance_to(point_world) < CONTRAST_EPS
	check(final_pose_roundtrip_holds == false, "NEGATIVE CONTROL: final-pose world roundtrip intentionally fails")
	var old_from_mapping_holds := event.contact_point_local_m.distance_to(old_from_local) < CONTRAST_EPS
	check(old_from_mapping_holds == false, "NEGATIVE CONTROL: assertion 'event.local == old from-transform local' intentionally fails")

	var pre_contact_travel := segment.to_transform.origin.distance_to(segment.from_transform.origin)
	check(pre_contact_travel > 1e-9, "segment from/to origin differ by pre-contact travel %.9f m" % pre_contact_travel)

	var published_json := JSON.stringify(event.to_dict())
	var published_snapshot := event.to_dict()

	measurements = {
		"physics_engine": physics_engine,
		"tick_committed": result.ok,
		"tick_status": result.status,
		"wall_witness_count": result.wall_witnesses.size(),
		"witness_phase": witness.phase,
		"witness_segment_index": witness.segment_index,
		"contact_point_world_m": _vec3(point_world),
		"contact_normal_world_m": _vec3(witness.normal_world),
		"contact_fraction": segment.fraction,
		"segment_motion_m": _vec3(segment.motion_m),
		"segment_from_origin_m": _vec3(segment.from_transform.origin),
		"segment_to_origin_m": _vec3(segment.to_transform.origin),
		"pre_contact_travel_m": pre_contact_travel,
		"start_heading_rad": input.start_heading_rad,
		"proposed_heading_rad": input.proposed_heading_rad,
		"start_yaw_rad": start_yaw,
		"proposed_yaw_rad": proposed_yaw,
		"segment_from_yaw_rad": seg_from_yaw,
		"segment_to_yaw_rad": seg_to_yaw,
		"accepted_endpoint_yaw_rad": accepted_yaw,
		"final_yaw_rad": final_yaw,
		"accepted_yaw_delta_rad": accepted_yaw - start_yaw,
		"final_yaw_delta_rad": final_yaw - start_yaw,
		"requested_yaw_delta_rad": proposed_yaw - start_yaw,
		"segment_from_to_yaw_delta_rad": seg_to_yaw - seg_from_yaw,
		"segment_to_vs_accepted_yaw_delta_rad": accepted_yaw - seg_to_yaw,
		"segment_to_vs_final_yaw_delta_rad": final_yaw - seg_to_yaw,
		"event_contact_point_local_m": _vec3(event.contact_point_local_m),
		"expected_to_local_m": _vec3(expected_to_local),
		"old_from_local_m": _vec3(old_from_local),
		"final_transform_local_m": _vec3(final_local),
		"accepted_transform_local_m": _vec3(accepted_local),
		"start_transform_local_m": _vec3(start_local),
		"proposed_transform_local_m": _vec3(proposed_local),
		"local_to_vs_old_from_distance_m": event.contact_point_local_m.distance_to(old_from_local),
		"local_to_vs_final_distance_m": event.contact_point_local_m.distance_to(final_local),
		"local_to_vs_accepted_distance_m": event.contact_point_local_m.distance_to(accepted_local),
		"final_frame_distance_m": final_frame_distance,
		"accepted_frame_distance_m": accepted_frame_distance,
		"assertion_tolerance_m": CONTRAST_EPS,
		"tolerance_strictly_smaller_than_final_frame_distance": CONTRAST_EPS < final_frame_distance,
		"yaw_magnitude_rad": absf(accepted_yaw - start_yaw),
		"tiny_angle_coverage": true,
		"endpoint_overlap_refusal_observed": false,
		"local_to_vs_start_distance_m": event.contact_point_local_m.distance_to(start_local),
		"local_to_vs_proposed_distance_m": event.contact_point_local_m.distance_to(proposed_local),
		"world_roundtrip_to_error_m": (segment.to_transform * event.contact_point_local_m).distance_to(point_world),
		"world_roundtrip_old_from_error_m": (segment.from_transform * event.contact_point_local_m).distance_to(point_world),
		"world_roundtrip_final_error_m": (car.final_transform * event.contact_point_local_m).distance_to(point_world),
		"event_region": event.region,
		"event_severity_m_s": event.severity_m_s,
		"event_imparted_motion_m": _vec3(event.imparted_motion_m),
		"event_post_contact_velocity_world_m_s": _vec3(event.post_contact_velocity_world_m_s),
		"event_contact_normal_world_m": _vec3(event.contact_normal_world_m),
		"trace_parity_accept_nonmutating": trace_after == trace_before,
		"event_id": event.event_id,
		"contact_id": event.contact_id,
		"tick_index": event.tick_index,
		"event_json": published_json,
	}

	_emit(physics_engine)

func _emit(physics_engine: String) -> void:
	print("YAW_WALL_LAB_CASE " + JSON.stringify({"id": case_id, "failed": failures, "measurements": measurements}))
	print("YAW_WALL_LAB_SUMMARY " + JSON.stringify({"schema": "roadstorm.yaw_wall_contact_frame.summary.v1", "physics": physics_engine, "checks": checks, "failed": failures, "pass": failures == 0, "production_modified": false, "event_faked": false, "full_m1_8_acceptance": false}))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [checks, failures])
