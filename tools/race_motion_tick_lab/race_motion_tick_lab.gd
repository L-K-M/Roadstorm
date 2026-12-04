extends Node
## Real-Jolt acceptance lab for the J24 shared-world motion/contact tick slice.

const HULL := Vector3(1.8, 1.0, 3.8)
const DT := 1.0 / 60.0
const Y := 0.5
const CASE_IDS: Array[String] = [
	"simultaneous_two_car",
	"wall_closure",
	"immunity_and_inactive",
	"permutation",
	"correction_exclusion",
	"orientation_phase",
	"orientation_wall_refusal",
	"transactional_refusal",
	"bounded_refusal",
	"eight_car_wall_chain",
	"eight_car_cross_pile",
]

class FailingProbe extends CarContactWorldProbe:
	var calls := 0
	func cast_hull(
		_participant_id: String, _hull_size_m: Vector3,
		_from: Transform3D, _motion_m: Vector3
	) -> CarContactWorldProbe.WorldHit:
		calls += 1
		return null

var failures := 0
var checks := 0
var case_id := ""
var fail_case := ""
var current_world: Node3D
var _case_measurements := {}

func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--fail-case="):
			fail_case = argument.trim_prefix("--fail-case=")
	for id in CASE_IDS:
		await _run_case(id)
	print("RACE_MOTION_TICK_SUMMARY " + JSON.stringify({
		"schema": "roadstorm.race_motion_tick_lab.summary.v1",
		"engine": Engine.get_version_info()["string"],
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"cases": CASE_IDS.size(), "checks": checks, "failed": failures,
		"pass": failures == 0, "race_integration": false,
		"performance_claim": false,
	}))
	get_tree().quit(1 if failures > 0 else 0)

func _run_case(id: String) -> void:
	case_id = id
	_case_measurements = {}
	var before := failures
	match id:
		"simultaneous_two_car":
			_simultaneous()
		"wall_closure":
			_wall_closure()
		"immunity_and_inactive":
			_immunity()
		"permutation":
			await _permutation()
		"correction_exclusion":
			_correction_exclusion()
		"orientation_phase":
			_orientation_phase()
		"orientation_wall_refusal":
			_orientation_wall_refusal()
		"transactional_refusal":
			_transactional_refusal()
		"bounded_refusal":
			_bounded_refusal()
		"eight_car_wall_chain":
			_eight_car_chain()
		"eight_car_cross_pile":
			_eight_car_cross_pile()
	if is_instance_valid(current_world):
		current_world.queue_free()
		await get_tree().physics_frame
		await get_tree().physics_frame
	print("RACE_MOTION_TICK_CASE " + JSON.stringify({
		"id": id, "failed": failures - before,
		"measurements": _case_measurements,
	}))

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("RACE_MOTION_TICK_FAIL [%s] %s" % [case_id, message])
	if fail_case == case_id and not message.begins_with("deliberate failure control"):
		check(false, "deliberate failure control: " + message)

func _world() -> Node3D:
	current_world = Node3D.new()
	get_tree().root.add_child(current_world)
	return current_world

func _wall(world: Node3D, center: Vector3, size: Vector3, yaw := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = center
	body.rotation.y = yaw
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	shape_node.shape = shape
	body.add_child(shape_node)
	world.add_child(body)
	return body

func _car(
	world: Node3D, id: String, center: Vector3, heading: float,
	target: Vector3, velocity: Vector3, mass := 1200.0,
	immune := false, active := true
) -> RaceMotionTick.CarInput:
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	body.basis = MotorBodyAdapter.basis_from_heading(heading)
	body.position = center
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
	input.proposed_transform = Transform3D(MotorBodyAdapter.basis_from_heading(heading), target)
	input.proposed_velocity_m_s = velocity
	input.mass_kg = mass
	input.start_heading_rad = heading
	input.proposed_heading_rad = heading
	input.respawn_immune = immune
	input.active = active
	return input

func _config() -> RaceWorldPhysics.Config:
	var config := RaceWorldPhysics.Config.new()
	config.static_collision_mask = 1
	config.hull_size_m = HULL
	config.substep_max_length_m = 0.25
	config.max_substeps = 16
	return config

func _tick(inputs: Array, probe: CarContactWorldProbe = null) -> RaceMotionTick.Result:
	var typed: Array[RaceMotionTick.CarInput] = []
	for input in inputs:
		typed.append(input as RaceMotionTick.CarInput)
	var coordinator := RaceMotionTick.new(_config())
	return coordinator.tick(typed, 1, probe)

func _head_on(world: Node3D) -> Array[RaceMotionTick.CarInput]:
	return [
		_car(world, "car.a", Vector3(-2.0, Y, 0.0), PI * 0.5,
			Vector3(-0.5, Y, 0.0), Vector3(30.0, 0.0, 0.0)),
		_car(world, "car.b", Vector3(2.0, Y, 0.0), -PI * 0.5,
			Vector3(0.5, Y, 0.0), Vector3(-30.0, 0.0, 0.0)),
	]

func _simultaneous() -> void:
	var world := _world()
	var inputs := _head_on(world)
	var starts := [inputs[0].body.global_transform, inputs[1].body.global_transform]
	var result := _tick(inputs)
	_common_commit_checks(result, inputs, starts)
	if result.cars.is_empty():
		return
	check(result.probe_calls > 0 and result.probe_faults == 0, "real static-only per-car rechecks ran without faults")
	check(result.pair_witnesses.size() == 1, "one coordinated pair witness")
	if result.pair_witnesses.size() == 1:
		var witness := result.pair_witnesses[0]
		check(witness.contact.responded, "pair received a response")
		check(witness.contact.toi_fraction > 0.0 and witness.contact.toi_fraction < 1.0,
			"pair has an interior swept time of impact")
		check(witness.final_frame_a.origin.distance_to(witness.final_frame_b.origin) < 4.0,
			"pair approached from the shared snapshot")
	check(result.cars[0].final_velocity_m_s.x < 30.0, "car A velocity changed")
	check(result.cars[1].final_velocity_m_s.x > -30.0, "car B velocity changed")
	check(result.cars[0].ordered_segments.size() >= 1, "car A publishes bounded travel segments")
	check(result.cars[1].ordered_segments.size() >= 1, "car B publishes bounded travel segments")
	_case_measurements["pair_count"] = result.pair_witnesses.size()
	_case_measurements["segments"] = _segment_count(result)

func _wall_closure() -> void:
	var world := _world()
	_wall(world, Vector3(2.5, Y, 0.0), Vector3(1.0, 3.0, 10.0))
	var inputs := [
		_car(world, "car.front", Vector3(0.0, Y, 0.0), PI * 0.5,
			Vector3(1.0, Y, 0.0), Vector3(30.0, 0.0, 0.0)),
		_car(world, "car.rear", Vector3(-4.0, Y, 0.0), PI * 0.5,
			Vector3(-2.5, Y, 0.0), Vector3(30.0, 0.0, 0.0)),
	]
	var starts := [inputs[0].body.global_transform, inputs[1].body.global_transform]
	var result := _tick(inputs)
	_common_commit_checks(result, inputs, starts)
	if result.cars.is_empty():
		return
	check(result.pair_witnesses.size() == 1, "wall closure still resolves one pair")
	check(not result.wall_witnesses.is_empty(), "wall closure publishes typed wall witness")
	if not result.wall_witnesses.is_empty():
		var wall := result.wall_witnesses[0]
		check(wall.car_id == "car.front", "front car owns the wall witness")
		check(wall.normal_world.dot(Vector3.LEFT) > 0.99, "wall normal opposes closure")
	check(result.cars[0].final_transform.origin.x <= 0.102, "front hull does not cross wall")
	check(result.cars[0].final_transform.origin.x < 0.11, "Jolt wall clearance retained")
	_case_measurements["wall_witnesses"] = result.wall_witnesses.size()
	_case_measurements["front_x"] = result.cars[0].final_transform.origin.x

func _immunity() -> void:
	var world := _world()
	var inputs := _head_on(world)
	inputs[1].respawn_immune = true
	var inactive := _car(world, "car.inactive", Vector3(10.0, Y, 0.0), 0.0,
		Vector3(10.0, Y, -2.0), Vector3(0.0, 0.0, -30.0), 1200.0, false, false)
	var inactive_start := inactive.body.global_transform
	inputs.append(inactive)
	var starts := [inputs[0].body.global_transform, inputs[1].body.global_transform]
	var result := _tick(inputs)
	_common_commit_checks(result, inputs, starts)
	if result.cars.is_empty():
		return
	check(result.inactive_count == 1, "inactive car counted and excluded")
	check(inactive.body.global_transform.is_equal_approx(inactive_start), "inactive body untouched")
	check(result.pair_witnesses.is_empty(), "respawn immunity suppresses every pair")
	check(not result.cars[1].contact_enabled, "immunity published as contact disabled")
	check(result.cars[0].final_transform.origin.is_equal_approx(Vector3(-0.5, Y, 0.0)),
		"immune encounter leaves A proposal unchanged")
	check(result.cars[1].final_transform.origin.is_equal_approx(Vector3(0.5, Y, 0.0)),
		"immune car still commits static-world motion")

func _permutation() -> void:
	var world_a := _world()
	var inputs_a := _head_on(world_a)
	var result_a := _tick(inputs_a)
	await _check_world_release(world_a)
	var world_b := _world()
	var inputs_b := _head_on(world_b)
	inputs_b.reverse()
	var result_b := _tick(inputs_b)
	check(result_a.ok and result_b.ok, "both input permutations commit")
	var fingerprint_a := _fingerprint(result_a)
	var fingerprint_b := _fingerprint(result_b)
	check(JSON.stringify(fingerprint_a) == JSON.stringify(fingerprint_b),
		"input permutation is byte-identical after canonical publication")
	_case_measurements["fingerprint"] = _short_hash(JSON.stringify(fingerprint_a))

func _correction_exclusion() -> void:
	var world := _world()
	var inputs := [
		_car(world, "car.a", Vector3(-0.9, Y, 0.0), PI * 0.5,
			Vector3(-0.9, Y, 0.0), Vector3.ZERO),
		_car(world, "car.b", Vector3(0.9, Y, 0.0), -PI * 0.5,
			Vector3(0.9, Y, 0.0), Vector3.ZERO),
	]
	var starts := [inputs[0].body.global_transform, inputs[1].body.global_transform]
	var result := _tick(inputs)
	_common_commit_checks(result, inputs, starts)
	if result.cars.is_empty():
		return
	check(result.pair_witnesses.size() == 1, "starting overlap has one pair witness")
	if result.pair_witnesses.size() == 1:
		check(result.pair_witnesses[0].contact.initially_overlapping, "overlap classified at tick start")
		check(result.pair_witnesses[0].contact.corrected, "overlap received positional correction")
	for car in result.cars:
		check(car.accepted_travel_m.length() <= 1e-9, "%s has no accepted travel" % car.id)
		check(car.accepted_correction_m.length() > 0.0, "%s has separated correction" % car.id)
		check(car.accepted_displacement_m.distance_to(car.accepted_correction_m) <= 1e-9,
			"%s displacement equals correction only" % car.id)
		for segment in car.ordered_segments:
			if segment.motion_m.length() > 1e-9:
				check(segment.phase == RaceMotionTick.PHASE_CORRECTION,
					"%s nonzero segment is correction" % car.id)
	_case_measurements["correction_m"] = _vec(result.cars[0].accepted_correction_m) if not result.cars.is_empty() else []

func _orientation_phase() -> void:
	var world := _world()
	var input := _car(world, "car.yaw", Vector3(0.0, Y, 0.0), 0.0,
		Vector3(0.5, Y, 0.0), Vector3(30.0, 0.0, 0.0))
	input.proposed_heading_rad = PI * 0.5
	input.proposed_transform = Transform3D(MotorBodyAdapter.basis_from_heading(input.proposed_heading_rad), Vector3(0.5, Y, 0.0))
	var start := input.body.global_transform
	var result := _tick([input])
	_common_commit_checks(result, [input], [start])
	if result.cars.is_empty():
		return
	var car := result.cars[0]
	check(car.final_transform.basis.is_equal_approx(MotorBodyAdapter.basis_from_heading(PI * 0.5)),
		"final yaw committed in correction/orientation phase")
	check(car.accepted_travel_m.is_equal_approx(Vector3(0.5, 0.0, 0.0)), "travel remains separate")
	check(car.accepted_correction_m.length() <= 1e-9, "orientation change earns no correction travel")
	check(car.travel_plans.size() == 1, "travel phase is explicit")
	check(car.correction_plans.size() == 1, "zero-correction orientation phase is explicit")

func _orientation_wall_refusal() -> void:
	var world := _world()
	_wall(world, Vector3(2.0, Y, 0.0), Vector3(1.0, 3.0, 10.0))
	var input := _car(world, "car.yaw.wall", Vector3(0.0, Y, 0.0), 0.0,
		Vector3(0.0, Y, 0.0), Vector3.ZERO)
	input.proposed_heading_rad = PI * 0.5
	input.proposed_transform = Transform3D(MotorBodyAdapter.basis_from_heading(input.proposed_heading_rad), Vector3(0.0, Y, 0.0))
	var start := input.body.global_transform
	var result := _tick([input])
	check(not result.ok and result.status == RaceMotionTick.Status.REFUSED_STATIC_PLAN,
		"yaw-only endpoint overlap is refused before commit")
	_check_unchanged([input], [start])
	check(result.cars.is_empty(), "refused yaw publishes no committed car")

func _transactional_refusal() -> void:
	var world := _world()
	var inputs := _head_on(world)
	var starts := [inputs[0].body.global_transform, inputs[1].body.global_transform]
	var probe := FailingProbe.new()
	var result := _tick(inputs, probe)
	check(probe.calls > 0, "failure probe was exercised")
	check(not result.ok and result.status == RaceMotionTick.Status.REFUSED_PROBE,
		"failed resolver query refuses the tick")
	check(result.resolver_result != null and result.resolver_result.probe_faults > 0,
		"resolver records failed query and fails closed")
	check(result.cars.is_empty(), "refused tick publishes no committed cars")
	_check_unchanged(inputs, starts)
	check(inputs[0].body.collision_mask == 0 and inputs[1].body.collision_mask == 0,
		"refusal leaves engine masks off")
	_case_measurements["probe_calls"] = probe.calls
	_case_measurements["probe_faults"] = result.resolver_result.probe_faults if result.resolver_result != null else -1

func _bounded_refusal() -> void:
	var world := _world()
	var input := _car(world, "car.fast", Vector3.ZERO + Vector3(0.0, Y, 0.0), PI * 0.5,
		Vector3(100.0, Y, 0.0), Vector3(6000.0, 0.0, 0.0))
	var start := input.body.global_transform
	var result := _tick([input])
	check(not result.ok and result.status == RaceMotionTick.Status.REFUSED_STATIC_PLAN,
		"over-envelope static path is refused")
	_check_unchanged([input], [start])
	check(result.resolver_result == null, "invalid static plan never reaches pair solver")

func _eight_car_chain() -> void:
	var world := _world()
	_wall(world, Vector3(2.5, Y, 0.0), Vector3(1.0, 3.0, 30.0))
	var inputs: Array[RaceMotionTick.CarInput] = []
	for index in range(8):
		var x := -3.9 * float(index)
		inputs.append(_car(world, "car.%02d" % index, Vector3(x, Y, 0.0), PI * 0.5,
			Vector3(x + 1.0, Y, 0.0), Vector3(24.0, 0.0, 0.0), 1200.0 + float(index) * 50.0))
	var starts := []
	for input in inputs:
		starts.append(input.body.global_transform)
	var result := _tick(inputs)
	_common_commit_checks(result, inputs, starts)
	if result.cars.is_empty():
		return
	check(result.cars.size() == 8, "eight cars committed in stable order")
	check(result.pair_witnesses.size() >= 4, "representative chain produced pair contacts")
	check(not result.wall_witnesses.is_empty(), "chain closure produced wall witness")
	for index in range(result.cars.size()):
		var car := result.cars[index]
		check(car.id == "car.%02d" % index, "stable ID publication order")
		check(car.resolver_outcome.max_pass_correction_m <= CarCarResolver.MAX_CORRECTION_PER_PASS_M + 1e-9,
			"%s respects per-pass correction cap" % car.id)
		check(car.accepted_correction_m.length() <= CarCarResolver.MAX_TOTAL_CORRECTION_M + 1e-6,
			"%s respects total correction cap" % car.id)
	check(result.cars[0].final_transform.origin.x <= 0.102, "front car remains outside wall")
	_case_measurements["cars"] = result.cars.size()
	_case_measurements["pairs"] = result.pair_witnesses.size()
	_case_measurements["walls"] = result.wall_witnesses.size()
	_case_measurements["segments"] = _segment_count(result)
	_case_measurements["probe_calls"] = result.probe_calls

func _eight_car_cross_pile() -> void:
	var world := _world()
	var inputs: Array[RaceMotionTick.CarInput] = []
	# Four cars close a west-east gap while four close a north-south gap.
	for index in range(4):
		var x := -3.0 + float(index) * 2.0
		inputs.append(_car(world, "ew.%02d" % index, Vector3(x, Y, -0.8), PI * 0.5,
			Vector3(x + (0.8 if index < 2 else -0.8), Y, -0.8),
			Vector3(18.0 if index < 2 else -18.0, 0.0, 0.0)))
	for index in range(4):
		var z := -3.0 + float(index) * 2.0
		inputs.append(_car(world, "ns.%02d" % index, Vector3(0.8, Y, z), 0.0,
			Vector3(0.8, Y, z + (0.8 if index < 2 else -0.8)),
			Vector3(0.0, 0.0, -18.0 if index < 2 else 18.0)))
	var starts := []
	for input in inputs:
		starts.append(input.body.global_transform)
	var result := _tick(inputs)
	_common_commit_checks(result, inputs, starts)
	if result.cars.is_empty():
		return
	check(result.cars.size() == 8, "eight-car cross pile committed")
	check(result.pair_witnesses.size() >= 4, "cross pile produced representative pair contacts")
	for car in result.cars:
		check(is_finite(car.final_velocity_m_s.x) and is_finite(car.final_velocity_m_s.z),
			"%s has finite final velocity" % car.id)
		check(car.accepted_correction_m.length() <= CarCarResolver.MAX_TOTAL_CORRECTION_M + 1e-6,
			"%s correction remains bounded" % car.id)
	_case_measurements["pairs"] = result.pair_witnesses.size()
	_case_measurements["correction_saturated"] = result.resolver_result.correction_saturated
	_case_measurements["fallback"] = result.resolver_result.fallback_mode

func _common_commit_checks(
	result: RaceMotionTick.Result, inputs: Array, starts: Array
) -> void:
	check(result.ok and result.status == RaceMotionTick.Status.COMMITTED,
		"tick committed: %s" % result.reason)
	check(result.cars.size() == _active_count(inputs), "one result per active car")
	check(result.prediction_commit_discrepancy_m <= RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M,
		"prediction/commit discrepancy within bound")
	for index in range(inputs.size()):
		var input := inputs[index] as RaceMotionTick.CarInput
		if not input.active:
			continue
		check(input.body.collision_mask == 0, "%s engine mask restored off" % input.id)
		var car := result.car_for(input.id)
		check(car != null, "%s has a published result" % input.id)
		if car == null:
			continue
		check(car.final_transform.is_finite(), "%s final transform finite" % input.id)
		check(input.body.global_transform.is_equal_approx(car.final_transform),
			"%s body equals published transform" % input.id)
		check(car.final_transform.origin.distance_to((starts[index] as Transform3D).origin) <=
			world_config_max_travel() + car.accepted_correction_m.length() + 1e-6,
			"%s committed displacement bounded" % input.id)
		var previous := car.start_transform.origin
		for segment in car.ordered_segments:
			check(segment.from_transform.origin.distance_to(previous) <= 1e-6,
				"%s travel segments are ordered and contiguous" % input.id)
			check(segment.motion_m.length() <= 0.25 + 1e-6,
				"%s segment respects substep bound" % input.id)
			previous = segment.to_transform.origin
		check(previous.distance_to(car.final_transform.origin) <= 1e-6,
			"%s segments end at committed pose" % input.id)

func world_config_max_travel() -> float:
	return 0.25 * 16.0

func _active_count(inputs: Array) -> int:
	var count := 0
	for raw in inputs:
		var input := raw as RaceMotionTick.CarInput
		if input.active:
			count += 1
	return count

func _check_unchanged(inputs: Array[RaceMotionTick.CarInput], starts: Array) -> void:
	for index in range(inputs.size()):
		if inputs[index].active:
			check(inputs[index].body.global_transform.is_equal_approx(starts[index]),
				"%s refused body remains at tick start" % inputs[index].id)

func _check_world_release(world: Node3D) -> void:
	if is_instance_valid(world):
		world.queue_free()
		await get_tree().physics_frame
		await get_tree().physics_frame

func _segment_count(result: RaceMotionTick.Result) -> int:
	var count := 0
	for car in result.cars:
		count += car.ordered_segments.size()
	return count

func _fingerprint(result: RaceMotionTick.Result) -> Array:
	var values := []
	for car in result.cars:
		values.append([
			car.id, _vec(car.final_transform.origin), _basis(car.final_transform.basis),
			_vec(car.final_velocity_m_s), _vec(car.accepted_travel_m),
			_vec(car.accepted_correction_m), _segments(car),
		])
	var pairs := []
	for witness in result.pair_witnesses:
		pairs.append([
			witness.contact.id_a, witness.contact.id_b, witness.contact.toi_fraction,
			_vec(witness.contact.normal_world), _vec(witness.contact.point_world),
			witness.contact.normal_impulse_n_s, witness.contact.corrected,
		])
	values.append(pairs)
	return values

func _segments(car: RaceMotionTick.CarResult) -> Array:
	var values := []
	for segment in car.ordered_segments:
		values.append([
			segment.phase, _vec(segment.from_transform.origin),
			_vec(segment.to_transform.origin), segment.fraction, segment.contact,
			_vec(segment.contact_normal), segment.collider_id,
		])
	return values

func _basis(value: Basis) -> Array:
	return [value.x.x, value.x.y, value.x.z, value.y.x, value.y.y, value.y.z, value.z.x, value.z.y, value.z.z]

func _vec(value: Vector3) -> Array:
	return [value.x, value.y, value.z]

func _short_hash(value: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(value.to_utf8_buffer())
	return context.finish().hex_encode().substr(0, 16)
