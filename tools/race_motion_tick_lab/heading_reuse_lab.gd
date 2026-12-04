extends Node

const HULL := Vector3(1.8, 1.0, 3.8)
const Y := 0.5
const WALL_HALF_X := 0.5

var failures := 0
var checks := 0
var case_id := ""
var current_world: Node3D
var collider_ordinals := {}
var results: Array[Dictionary] = []

func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	for case_data in _cases():
		await _run_case(case_data)
	print("HEADING_REUSE_SUMMARY " + JSON.stringify({
		"schema": "roadstorm.heading_reuse.summary.v1",
		"engine": Engine.get_version_info()["string"],
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"cases": results.size(), "checks": checks, "failed": failures,
		"pass": failures == 0, "performance_claim": false,
	}))
	get_tree().quit(1 if failures > 0 else 0)

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("HEADING_REUSE_FAIL [%s] %s" % [case_id, message])

func _cases() -> Array:
	var cases: Array = []
	cases.append(_single("heading_only_clear", "ok", NAN,
		Vector3(0.0, Y, 0.0), 0.0, Vector3(0.0, Y, 0.0), PI * 0.5, Vector3.ZERO, false))
	cases.append(_single("diagonal_yaw_clear", "ok", NAN,
		Vector3(0.0, Y, 0.0), 0.0, Vector3(0.5, Y, -0.5), PI * 0.5, Vector3(2.0, 0.0, -2.0), false))
	cases.append(_single("start_overlap_yaw_only", "record", 1.0,
		Vector3(0.0, Y, 0.0), PI * 0.5, Vector3(0.0, Y, 0.0), 0.0, Vector3.ZERO, false))
	cases.append(_single("start_overlap_tangent_yaw", "refuse_final", 1.0,
		Vector3(0.0, Y, 0.0), PI * 0.5, Vector3(0.0, Y, 0.5), 0.0, Vector3(0.0, 0.0, 1.0), false))
	cases.append(_single("start_overlap_away_yaw", "record", 1.0,
		Vector3(0.0, Y, 0.0), PI * 0.5, Vector3(-1.0, Y, 0.0), 0.0, Vector3(-1.0, 0.0, 0.0), false))
	cases.append(_single("start_overlap_toward_yaw", "record", 1.0,
		Vector3(0.0, Y, 0.0), PI * 0.5, Vector3(0.5, Y, 0.0), 0.0, Vector3(1.0, 0.0, 0.0), false))
	for gap in [-0.001, -0.0001, -0.000001, 0.0, 0.000001, 0.0001, 0.001]:
		cases.append(_single("heading_only_wall_gap_%s" % _label(gap), "refuse_static" if gap < 0.0 else "record",
			1.9 + gap, Vector3(0.0, Y, 0.0), 0.0, Vector3(0.0, Y, 0.0), PI * 0.5, Vector3.ZERO, false))
		cases.append(_single("diagonal_wall_gap_%s" % _label(gap), "refuse_static" if gap < 0.0 else "record",
			2.4 + gap, Vector3(0.0, Y, 0.0), 0.0, Vector3(0.5, Y, -0.5), PI * 0.5, Vector3(2.0, 0.0, -2.0), false))
		cases.append(_single("grazing_wall_gap_%s" % _label(gap), "record",
			2.4 + gap, Vector3(-0.5, Y, 0.0), PI * 0.5, Vector3(0.5, Y, 1.0), 0.0, Vector3(1.0, 0.0, 1.0), false))
	for gap in [-0.001, -0.0001, -0.000001, 0.0, 0.000001, 0.0001, 0.001]:
		cases.append(_single("sliding_wall_gap_%s" % _label(gap), "record",
			1.5 + gap, Vector3(-0.5, Y, 0.0), PI * 0.5, Vector3(0.5, Y, 0.0), 0.0, Vector3(10.0, 0.0, 0.0), false))
	cases.append(_pair_case("pair_clear_yaw", "ok", 4.2, false, false))
	cases.append(_pair_case("pair_near_clear_yaw", "ok", 3.8001, false, false))
	cases.append(_pair_case("pair_contact_yaw", "ok", 3.8, true, false))
	cases.append(_pair_case("pair_contact_with_clear_third", "ok", 3.8, true, true))
	return cases

func _single(id: String, expect: String, wall_inner_x: float, start: Vector3, start_heading: float,
	target: Vector3, proposed_heading: float, velocity: Vector3, expect_wall: bool) -> Dictionary:
	return {
		"id": id, "expect": expect, "wall_inner_x": wall_inner_x, "expect_wall": expect_wall,
		"expect_pair": false, "expect_contact_fallback": false,
		"cars": [[id + ".car", start, start_heading, target, proposed_heading, velocity, 1200.0, false, true, true]],
	}

func _pair_case(id: String, expect: String, separation: float, contact: bool, third: bool) -> Dictionary:
	var target_a := Vector3(0.0, Y, -0.5) if contact else Vector3(0.0, Y, 0.0)
	var target_b := Vector3(0.0, Y, -separation + 0.5) if contact else Vector3(0.0, Y, -separation)
	var cars: Array = [
		[id + ".a", Vector3(0.0, Y, 0.0), 0.0, target_a, PI * 0.5, Vector3(0.0, 0.0, -12.0), 1200.0, false, true, true],
		[id + ".b", Vector3(0.0, Y, -separation), 0.0, target_b, PI * 0.5, Vector3(0.0, 0.0, 12.0), 1200.0, false, true, true],
	]
	if third:
		cars.append([id + ".c", Vector3(6.0, Y, 0.0), 0.0, Vector3(6.0, Y, 0.0), PI * 0.5, Vector3.ZERO, 1200.0, false, true, true])
	return {
		"id": id, "expect": expect, "wall_inner_x": NAN, "expect_wall": false,
		"expect_pair": contact, "expect_contact_fallback": contact and not third, "cars": cars,
	}

func _label(value: float) -> String:
	return ("%+.6f" % value).replace("+", "p").replace("-", "m").replace(".", "d")

func _run_case(case_data: Dictionary) -> void:
	case_id = str(case_data["id"])
	check(case_id not in _case_ids(results), "case id is unique")
	current_world = Node3D.new()
	current_world.name = "HeadingReuseWorld"
	get_tree().root.add_child(current_world)
	collider_ordinals = {}
	var wall_inner_x := float(case_data["wall_inner_x"])
	if is_finite(wall_inner_x):
		var wall := _wall(current_world, wall_inner_x)
		collider_ordinals[wall.get_instance_id()] = 0
	var inputs: Array[RaceMotionTick.CarInput] = []
	for raw in case_data["cars"]:
		inputs.append(_car(current_world, str(raw[0]), raw[1], float(raw[2]), raw[3], float(raw[4]), raw[5], float(raw[6]), bool(raw[7]), bool(raw[8]), bool(raw[9])))
	var starts: Array[Transform3D] = []
	for input in inputs:
		starts.append(input.body.global_transform)
	var result := _tick(inputs)
	_check_result(case_data, result, inputs, starts)
	results.append({
		"id": case_id, "expect": case_data["expect"],
		"inputs": _input_fingerprint(inputs), "starts": _transform_array(starts),
		"finals": _body_transform_array(inputs), "result": _result_fingerprint(result),
	})
	current_world.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("HEADING_REUSE_CASE " + JSON.stringify(results.back()))

func _case_ids(items: Array) -> Array:
	var ids: Array = []
	for item in items:
		ids.append(item["id"])
	return ids

func _wall(world: Node3D, inner_x: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector3(inner_x + WALL_HALF_X, Y, 0.0)
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.0, 3.0, 12.0)
	shape_node.shape = shape
	body.add_child(shape_node)
	world.add_child(body)
	return body

func _car(world: Node3D, id: String, start: Vector3, start_heading: float, target: Vector3,
	proposed_heading: float, velocity: Vector3, mass: float, immune: bool, active: bool, contact_enabled: bool) -> RaceMotionTick.CarInput:
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	body.basis = MotorBodyAdapter.basis_from_heading(start_heading)
	body.position = start
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = HULL
	shape_node.shape = shape
	body.add_child(shape_node)
	world.add_child(body)
	var input := RaceMotionTick.CarInput.new()
	input.id = id
	input.body = body
	input.hull_shape = shape
	input.tick_start_transform = body.global_transform
	input.proposed_transform = Transform3D(MotorBodyAdapter.basis_from_heading(proposed_heading), target)
	input.proposed_velocity_m_s = velocity
	input.mass_kg = mass
	input.start_heading_rad = start_heading
	input.proposed_heading_rad = proposed_heading
	input.respawn_immune = immune
	input.active = active
	input.contact_enabled = contact_enabled
	return input

func _config() -> RaceWorldPhysics.Config:
	var config := RaceWorldPhysics.Config.new()
	config.static_collision_mask = 1
	config.hull_size_m = HULL
	config.substep_max_length_m = 0.25
	config.max_substeps = 16
	return config

func _tick(inputs: Array[RaceMotionTick.CarInput]) -> RaceMotionTick.Result:
	var coordinator := RaceMotionTick.new(_config())
	return coordinator.tick(inputs, 1)

func _check_result(case_data: Dictionary, result: RaceMotionTick.Result, inputs: Array[RaceMotionTick.CarInput], starts: Array[Transform3D]) -> void:
	var expect := str(case_data["expect"])
	if expect == "ok":
		check(result.ok, "expected committed tick: %s" % result.reason)
	elif expect == "refuse_static":
		check(not result.ok and result.status == RaceMotionTick.Status.REFUSED_STATIC_PLAN,
			"expected static-plan refusal, got %s: %s" % [result.status, result.reason])
	elif expect == "refuse_final":
		check(not result.ok and result.status == RaceMotionTick.Status.REFUSED_FINAL_PLAN,
			"expected final-plan refusal, got %s: %s" % [result.status, result.reason])
	if bool(case_data["expect_wall"]):
		check(not result.wall_witnesses.is_empty(), "expected real wall witness")
	if bool(case_data["expect_pair"]):
		check(not result.pair_witnesses.is_empty(), "expected real pair witness")
	if bool(case_data["expect_contact_fallback"]):
		check(result.ok, "contact fallback case must commit")
		var contacted := false
		for car in result.cars:
			if car.resolver_outcome.contact_count > 0:
				contacted = true
				check(not car.correction_plans.is_empty(),
					"contact participant must use final-phase planning")
		check(contacted, "contact fallback case exercised a resolver contact")
	if not result.ok:
		for index in range(inputs.size()):
			if inputs[index].active:
				check(inputs[index].body.global_transform.is_equal_approx(starts[index]),
					"%s refused body remains at start" % inputs[index].id)
		check(result.cars.is_empty(), "refused tick publishes no committed cars")
		return
	check(result.cars.size() == inputs.size(), "one committed result per active input")
	for index in range(inputs.size()):
		var input := inputs[index]
		var car := result.car_for(input.id)
		check(car != null, "%s has committed result" % input.id)
		if car == null:
			continue
		check(input.body.collision_mask == 0, "%s engine mask restored" % input.id)
		check(input.body.global_transform.is_equal_approx(car.final_transform), "%s body equals final transform" % input.id)
		check(car.start_transform.is_equal_approx(starts[index]), "%s published start transform retained" % input.id)
		var previous := car.start_transform.origin
		for segment in car.ordered_segments:
			check(segment.from_transform.origin.distance_to(previous) <= 1e-6, "%s segments contiguous" % input.id)
			check(segment.motion_m.length() <= 0.25 + 1e-6, "%s substep bound retained" % input.id)
			previous = segment.to_transform.origin
		check(previous.distance_to(car.final_transform.origin) <= 1e-6, "%s segments end at final origin" % input.id)

func _input_fingerprint(inputs: Array[RaceMotionTick.CarInput]) -> Array:
	var values: Array = []
	for input in inputs:
		values.append([
			input.id, _transform(input.tick_start_transform), _transform(input.proposed_transform),
			_vec3(input.proposed_velocity_m_s), input.mass_kg, input.start_heading_rad,
			input.proposed_heading_rad, input.respawn_immune, input.active, input.contact_enabled,
		])
	return values

func _body_transform_array(inputs: Array[RaceMotionTick.CarInput]) -> Array:
	var values: Array = []
	for input in inputs:
		values.append(_transform(input.body.global_transform))
	return values

func _transform_array(values: Array) -> Array:
	var output: Array = []
	for value in values:
		output.append(_transform(value))
	return output

func _result_fingerprint(result: RaceMotionTick.Result) -> Dictionary:
	var cars: Array = []
	for car in result.cars:
		var travel_plans: Array = []
		for plan in car.travel_plans:
			travel_plans.append(_plan(plan))
		var correction_plans: Array = []
		for plan in car.correction_plans:
			correction_plans.append(_plan(plan))
		var walls: Array = []
		for wall in car.wall_witnesses:
			walls.append([
				wall.car_id, wall.phase, wall.segment_index, _vec3(wall.point_world),
				_vec3(wall.normal_world), int(collider_ordinals.get(wall.collider_id, -1)), wall.shape_index,
			])
		cars.append({
			"id": car.id, "status": car.status, "reason": car.reason,
			"start": _transform(car.start_transform), "proposed": _transform(car.proposed_transform),
			"final": _transform(car.final_transform), "proposed_velocity": _vec3(car.proposed_velocity_m_s),
			"final_velocity": _vec3(car.final_velocity_m_s), "contact_enabled": car.contact_enabled,
			"initial_plan": _plan(car.initial_plan), "travel_plans": travel_plans,
			"correction_plans": correction_plans, "segments": _segments(car.ordered_segments),
			"wall_witnesses": walls, "accepted_travel": _vec3(car.accepted_travel_m),
			"accepted_correction": _vec3(car.accepted_correction_m),
			"accepted_displacement": _vec3(car.accepted_displacement_m),
			"commit": _commit(car.commit_result),
		})
	var pairs: Array = []
	for pair in result.pair_witnesses:
		var contact := pair.contact
		pairs.append({
			"id_a": contact.id_a, "id_b": contact.id_b, "toi": contact.toi_fraction,
			"initially_overlapping": contact.initially_overlapping, "initial_depth": contact.initial_depth_m,
			"speculative": contact.speculative, "speculative_gap": contact.speculative_gap_m,
			"normal": _vec3(contact.normal_world), "point": _vec3(contact.point_world),
			"approach_speed": contact.approach_speed_m_s, "normal_impulse": contact.normal_impulse_n_s,
			"tangent_impulse": contact.tangent_impulse_n_s, "fallback_impulse": contact.fallback_impulse_n_s,
			"corrected": contact.corrected, "residual_approach": contact.residual_approach_m_s,
			"responded": contact.responded, "start_a": _transform(pair.start_frame_a),
			"start_b": _transform(pair.start_frame_b), "final_a": _transform(pair.final_frame_a),
			"final_b": _transform(pair.final_frame_b), "pre_a": _vec3(pair.pre_velocity_a_world_m_s),
			"pre_b": _vec3(pair.pre_velocity_b_world_m_s), "post_a": _vec3(pair.post_velocity_a_world_m_s),
			"post_b": _vec3(pair.post_velocity_b_world_m_s),
		})
	return {
		"status": result.status, "reason": result.reason, "ok": result.ok,
		"rolled_back": result.rolled_back, "inactive_count": result.inactive_count,
		"probe_calls": result.probe_calls, "probe_faults": result.probe_faults,
		"discrepancy": result.prediction_commit_discrepancy_m,
		"resolver_digest": result.resolver_result.digest() if result.resolver_result != null else "",
		"cars": cars, "pairs": pairs,
	}

func _plan(plan: RaceWorldPhysics.Plan) -> Dictionary:
	if plan == null:
		return {}
	return {
		"status": plan.status, "reason": plan.reason, "start": _transform(plan.start_transform),
		"proposed": _transform(plan.proposed_transform), "accepted": _transform(plan.accepted_transform),
		"proposed_motion": _vec3(plan.proposed_motion_m), "accepted_motion": _vec3(plan.accepted_motion_m),
		"remainder": plan.remainder_m, "substeps": plan.substeps, "contact": plan.contact,
		"wall_point": _vec3(plan.wall_contact_point), "wall_normal": _vec3(plan.wall_contact_normal),
		"has_wall_contact": plan.has_wall_contact, "segments": _segments(plan.segments, false),
	}

func _segments(source_segments: Array, include_phase := true) -> Array:
	var values: Array = []
	for segment in source_segments:
		var phase := int(segment.phase) if include_phase else -1
		values.append({
			"phase": phase, "from": _transform(segment.from_transform),
			"to": _transform(segment.to_transform), "motion": _vec3(segment.motion_m),
			"fraction": segment.fraction, "contact": segment.contact,
			"point": _vec3(segment.contact_point), "normal": _vec3(segment.contact_normal),
			"collider": int(collider_ordinals.get(segment.collider_id, -1)), "shape": segment.shape_index,
		})
	return values

func _commit(commit: RaceWorldPhysics.CommitResult) -> Dictionary:
	if commit == null:
		return {}
	var walls: Array = []
	for segment in commit.wall_contacts:
		walls.append(_segments([segment], false))
	return {
		"status": commit.status, "reason": commit.reason, "start": _transform(commit.start_transform),
		"committed": _transform(commit.committed_transform), "accepted_motion": _vec3(commit.accepted_motion_m),
		"remainder": commit.remainder_m, "substeps": commit.substeps,
		"discrepancy": commit.prediction_commit_discrepancy_m,
		"difference": _vec3(commit.prediction_commit_difference_m), "contact": commit.contact,
		"wall_point": _vec3(commit.wall_contact_point), "wall_normal": _vec3(commit.wall_contact_normal),
		"has_wall_contact": commit.has_wall_contact, "wall_contacts": walls,
	}

func _transform(value: Transform3D) -> Dictionary:
	return {"origin": _vec3(value.origin), "basis": _basis(value.basis)}

func _basis(value: Basis) -> Array:
	return [value.x.x, value.x.y, value.x.z, value.y.x, value.y.y, value.y.z, value.z.x, value.z.y, value.z.z]

func _vec3(value: Vector3) -> Array:
	return [value.x, value.y, value.z]
