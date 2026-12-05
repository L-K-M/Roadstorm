extends Node

const Feed := preload("res://src/race/race_impact_feed.gd")
const Reducer := preload("res://src/presentation/cosmetic_damage_state.gd")
const HULL := Vector3(1.8, 1.0, 3.8)
const Y := 0.5
const CASES := ["wall_retry_reset", "prepared_wall_contact_frame", "paired_events", "refused_and_rolled_back", "negative_controls", "trace_isolation", "simultaneous_walls", "fingerprint_controls", "mixed_independent", "multiple_pairs", "null_structure_refusal"]

var checks := 0
var failures := 0
var case_id := ""
var fail_case := ""
var selected_case := ""
var world: Node3D
var case_viewport: SubViewport
var measurements := {}

func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fail-case="):
			fail_case = arg.trim_prefix("--fail-case=")
		if arg.begins_with("--case="):
			selected_case = arg.trim_prefix("--case=")
	var selected := CASES
	if not selected_case.is_empty():
		selected = [selected_case]
	for id in selected:
		case_id = id
		measurements = {}
		var before := failures
		match id:
			"wall_retry_reset": _wall_case()
			"prepared_wall_contact_frame": await _prepared_wall_contact_frame_case()
			"paired_events": _pair()
			"refused_and_rolled_back": _rollback()
			"negative_controls": _negatives()
			"trace_isolation": _trace()
			"simultaneous_walls": _simultaneous_walls()
			"fingerprint_controls": _fingerprint_controls()
			"mixed_independent": _mixed_independent()
			"multiple_pairs": _multiple_pairs()
			"null_structure_refusal": _null_structure_refusal()
		_clear_world()
		print("IMPACT_FEED_CASE " + JSON.stringify({"id": id, "failed": failures - before, "measurements": measurements}))
	print("IMPACT_FEED_SUMMARY " + JSON.stringify({"schema": "roadstorm.impact_feed.summary.v1", "physics": ProjectSettings.get_setting("physics/3d/physics_engine"), "cases": selected.size(), "checks": checks, "failed": failures, "pass": failures == 0, "full_m1_8_acceptance": false, "full_m5_9_acceptance": false}))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("IMPACT_FEED_FAIL [%s] %s" % [case_id, message])
	if fail_case == case_id and not message.begins_with("deliberate"):
		check(false, "deliberate failure control: " + message)

func _clear_world() -> void:
	if is_instance_valid(world):
		world.queue_free()
	if is_instance_valid(case_viewport):
		case_viewport.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame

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

func _car(id: String, center: Vector3, heading: float, target: Vector3, velocity: Vector3, immune := false) -> RaceMotionTick.CarInput:
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	body.basis = MotorBodyAdapter.basis_from_heading(heading)
	body.position = center
	var node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = HULL
	node.shape = shape
	body.add_child(node)
	world.add_child(body)
	var input := RaceMotionTick.CarInput.new()
	input.id = id
	input.body = body
	input.hull_shape = shape
	input.tick_start_transform = body.global_transform
	input.proposed_transform = Transform3D(body.basis, target)
	input.proposed_velocity_m_s = velocity
	input.mass_kg = 1200
	input.start_heading_rad = heading
	input.proposed_heading_rad = heading
	input.respawn_immune = immune
	return input

func _config() -> RaceWorldPhysics.Config:
	var config := RaceWorldPhysics.Config.new()
	config.static_collision_mask = 1
	config.hull_size_m = HULL
	return config

func _tick(inputs: Array, tick: int, probe: CarContactWorldProbe = null) -> RaceMotionTick.Result:
	var typed: Array[RaceMotionTick.CarInput] = []
	for input in inputs:
		typed.append(input)
	return RaceMotionTick.new(_config()).tick(typed, tick, probe)

func _wall_input() -> RaceMotionTick.CarInput:
	_world()
	_wall(Vector3(2.5, Y, 0))
	return _car("wall.car", Vector3(0, Y, 0), PI * 0.5, Vector3(1, Y, 0), Vector3(30, 0, 0))

func _pair_inputs(immune := false) -> Array:
	_world()
	return [
		_car("pair.a", Vector3(-2, Y, 0), PI * 0.5, Vector3(-0.5, Y, 0), Vector3(30, 0, 0), immune),
		_car("pair.b", Vector3(2, Y, 0), -PI * 0.5, Vector3(0.5, Y, 0), Vector3(-30, 0, 0), immune),
	]

func _wall_case() -> void:
	var input := _wall_input()
	var result := _tick([input], 10)
	check(result.ok and result.wall_witnesses.size() == 1, "real wall committed with one witness")
	var feed := Feed.new(ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	var report := feed.accept(result)
	check(report.is_clean() and report.published.size() == 1, "one committed wall event: " + str(report.refused))
	if report.published.size() != 1:
		return
	var event: ImpactEvent = report.published[0]
	var segment: RaceWorldPhysics.PathSegment
	for source in result.cars[0].initial_plan.segments:
		if source.contact:
			segment = source
			break
	check(event.is_valid() and event.committed and event.other_car_id.is_empty(), "wall record valid and committed")
	check(event.contact_point_world_m == result.wall_witnesses[0].point_world, "world point is selected witness")
	check(event.contact_point_local_m.is_equal_approx(segment.to_transform.affine_inverse() * event.contact_point_world_m), "local point uses collision-time frame")
	check(event.region == ImpactEvent.ContactRegion.FRONT, "wall region follows response normal")
	check(is_equal_approx(event.severity_m_s, 30.0), "severity is wall response delta")
	check(event.post_contact_velocity_world_m_s.is_equal_approx(Vector3.ZERO), "wall post velocity is committed response")
	check(event.imparted_motion_m == Vector3.ZERO, "wall sweep travel is not imparted motion")
	var before := feed.ledger.state_digest()
	var retry := feed.accept(result)
	check(retry.is_clean() and retry.published.is_empty() and retry.coalesced == 1, "exact same-tick retry coalesces")
	check(feed.ledger.state_digest() == before, "retry leaves ledger unchanged")
	input.proposed_transform = Transform3D(input.body.basis, Vector3(1, Y, 0))
	input.proposed_velocity_m_s = Vector3(30, 0, 0)
	input.tick_start_transform = result.cars[0].final_transform
	input.body.global_transform = input.tick_start_transform
	var next := _tick([input], 11)
	var continuing := feed.accept(next)
	check(continuing.is_clean() and continuing.published.is_empty() and continuing.coalesced == 1, "continuing wall contact coalesces across ticks")
	var reducer := Reducer.new()
	check(reducer.configure_car(event.primary_car_id), "reducer car configured")
	var consumed := reducer.consume(event)
	check(consumed.accepted and consumed.first_action() != null and consumed.first_action().action_type == Reducer.ActionType.DETACH, "reducer consumes real wall event")
	feed.reset()
	check(feed.ledger.event_count() == 0, "feed reset clears retention")
	reducer.reset()
	check(reducer.consume(event).accepted, "reducer reset accepts original identity again")
	var after_reset := feed.accept(result)
	check(after_reset.published.size() == 1 and after_reset.published[0].event_id != event.event_id, "feed reset starts a new identity epoch")
	measurements["wall_event"] = event.to_dict()

func _prepared_wall_contact_frame_case() -> void:
	_world()
	var modes := ["front_raised", "front_lowered", "side_right", "rear"]
	var inputs: Array[RaceMotionTick.CarInput] = []
	for index in range(modes.size()):
		inputs.append(_prepared_contact_input("prepared." + modes[index], index, modes[index]))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var result := _tick(inputs, 15)
	check(result.ok and result.wall_witnesses.size() == modes.size(), "four real Jolt wall contacts commit: %s" % result.reason)
	var report := _new_feed().accept(result)
	check(report.is_clean() and report.published.size() == modes.size(), "four committed wall events publish: %s" % str(report.refused))
	var regions := _prepared_regions()
	check(regions.size() == 2, "prepared Sparrow front and rear regions load")
	if regions.size() != 2 or report.published.size() != modes.size():
		return
	var front := _part_region(regions, Reducer.PartSlot.FRONT_BUMPER)
	var rear := _part_region(regions, Reducer.PartSlot.REAR_BUMPER)
	var records: Array[Dictionary] = []
	for mode in modes:
		var event: ImpactEvent = null
		for candidate in report.published:
			if candidate.primary_car_id == "prepared." + mode:
				event = candidate
				break
		if event == null:
			check(false, mode + " event exists")
			continue
		var car := result.car_for(event.primary_car_id)
		var segment: RaceWorldPhysics.PathSegment = null
		for source in car.initial_plan.segments:
			if source.contact:
				segment = source
				break
		check(segment != null, mode + " matching contact segment exists")
		if segment == null:
			continue
		var from_local := segment.from_transform.affine_inverse() * event.contact_point_world_m
		var to_local := segment.to_transform.affine_inverse() * event.contact_point_world_m
		check(event.is_valid() and event.committed, mode + " event remains valid and committed")
		var witness_found := false
		for witness in car.wall_witnesses:
			if witness.point_world == event.contact_point_world_m:
				witness_found = true
				break
		check(witness_found, mode + " world witness is retained")
		check(event.contact_point_local_m.distance_to(to_local) < 1e-6, mode + " local point uses accepted collision endpoint")
		var reducer := _prepared_reducer(event.primary_car_id, regions)
		var outcome := reducer.consume(event)
		var expected_region := ImpactEvent.ContactRegion.FRONT
		var expected_slot := -1
		match mode:
			"front_raised":
				expected_slot = Reducer.PartSlot.FRONT_BUMPER
			"front_lowered":
				check(event.region == ImpactEvent.ContactRegion.FRONT, "lowered front contact keeps front region")
				check(not front.contains_point(to_local), "lowered front contact remains outside the exact prepared bumper box")
				check(front.contains_point(to_local, Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), "lowered front contact is inside the provisional 5 cm envelope")
				expected_slot = Reducer.PartSlot.FRONT_BUMPER
			"side_right":
				expected_region = ImpactEvent.ContactRegion.RIGHT
				check(event.region == expected_region, "side contact keeps right region")
				check(not front.contains_point(to_local, Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), "side contact cannot select front bumper")
			"rear":
				expected_region = ImpactEvent.ContactRegion.REAR
				expected_slot = Reducer.PartSlot.REAR_BUMPER
		if mode != "front_lowered":
			check(event.region == expected_region, mode + " keeps expected region")
		if expected_slot < 0:
			check(outcome.is_refused() and outcome.code == Reducer.RefusalCode.NO_PART_AT_CONTACT, mode + " refuses unmatched prepared part")
		else:
			check(outcome.is_accepted(), mode + " selects prepared part")
			check(reducer.part_condition(event.primary_car_id, expected_slot) == Reducer.PartCondition.DETACHED, mode + " detaches only selected part")
			var other_slot := Reducer.PartSlot.FRONT_BUMPER if expected_slot == Reducer.PartSlot.REAR_BUMPER else Reducer.PartSlot.REAR_BUMPER
			check(reducer.part_condition(event.primary_car_id, other_slot) == Reducer.PartCondition.INTACT, mode + " leaves unrelated part intact")
		records.append({
			"mode": mode,
			"event": event.to_dict(),
			"from_local": [from_local.x, from_local.y, from_local.z],
			"to_local": [to_local.x, to_local.y, to_local.z],
			"outcome": outcome.to_dictionary(),
		})
	var wrong := _wrong_point_event()
	var wrong_reducer := _prepared_reducer("wrong.point", regions)
	var wrong_outcome := wrong_reducer.consume(wrong)
	check(wrong.is_valid(), "wrong-point control is a valid committed event")
	check(wrong_outcome.is_refused() and wrong_outcome.code == Reducer.RefusalCode.NO_PART_AT_CONTACT, "wrong-point front event selects no prepared part")
	measurements["contacts"] = records
	measurements["wrong_point"] = {
		"event": wrong.to_dict(),
		"outcome": wrong_outcome.to_dictionary(),
	}

func _prepared_contact_input(id: String, index: int, mode: String) -> RaceMotionTick.CarInput:
	var body := CharacterBody3D.new()
	body.name = "PreparedContactCar_" + id
	body.collision_layer = 2
	body.collision_mask = 0
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	body.basis = MotorBodyAdapter.basis_from_heading(PI * 0.5)
	body.position = Vector3(0.0, 0.55, float(index) * 20.0)
	var node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = HULL
	node.shape = shape
	body.add_child(node)
	world.add_child(body)
	var wall_center := Vector3(0.0, 0.475, -2.2900850772857666)
	var wall_size := Vector3(0.4, 0.3, 0.5)
	var motion := Vector3(0.0, 0.0, -0.18910268147786458)
	match mode:
		"front_lowered":
			wall_center.y = 0.325
		"side_right":
			wall_center = Vector3(1.2900850772857666, 0.475, 0.0)
			wall_size = Vector3(0.5, 0.3, 0.4)
			motion = Vector3(0.18910268147786458, 0.0, 0.0)
		"rear":
			wall_center = Vector3(0.0, 0.4785, 2.2900850772857666)
			motion = Vector3(0.0, 0.0, 0.18910268147786458)
	_wall_at(body.global_transform * Transform3D(Basis.IDENTITY, wall_center), wall_size)
	var input := RaceMotionTick.CarInput.new()
	input.id = id
	input.body = body
	input.hull_shape = shape
	input.tick_start_transform = body.global_transform
	input.proposed_transform = Transform3D(body.basis, body.global_position + body.basis * motion)
	input.proposed_velocity_m_s = body.basis * (motion * 60.0)
	input.mass_kg = 1200.0
	input.start_heading_rad = PI * 0.5
	input.proposed_heading_rad = PI * 0.5
	return input

func _wall_at(shape_transform: Transform3D, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	world.add_child(body)
	body.global_transform = shape_transform
	var node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	node.shape = shape
	body.add_child(node)

func _prepared_regions() -> Array[Reducer.PartRegion]:
	var regions: Array[Reducer.PartRegion] = []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cars/cosmetic_prep/manifest.json"))
	if not parsed is Dictionary:
		return regions
	for car in parsed["cars"]:
		if not car is Dictionary or str(car.get("asset_id", "")) != "car.sparrow":
			continue
		for part in car["lods"][0]["parts"]:
			var region := Reducer.PartRegion.new()
			region.slot = Reducer.PartSlot.FRONT_BUMPER if str(part["slot"]) == "front_bumper" else Reducer.PartSlot.REAR_BUMPER
			var attachment := _array_vector3(part["attachment"]["translation_m"])
			region.local_min = attachment + _array_vector3(part["impact_region_local"]["min"])
			region.local_max = attachment + _array_vector3(part["impact_region_local"]["max"])
			var allowed: Array[int] = []
			if region.slot == Reducer.PartSlot.FRONT_BUMPER:
				allowed.assign([
					ImpactEvent.ContactRegion.FRONT,
					ImpactEvent.ContactRegion.LEFT,
					ImpactEvent.ContactRegion.RIGHT,
				])
			else:
				allowed.assign([
					ImpactEvent.ContactRegion.REAR,
					ImpactEvent.ContactRegion.LEFT,
					ImpactEvent.ContactRegion.RIGHT,
				])
			region.allowed_regions = allowed
			regions.append(region)
		break
	return regions

func _part_region(regions: Array[Reducer.PartRegion], slot: int) -> Reducer.PartRegion:
	for region in regions:
		if region.slot == slot:
			return region
	return null

func _prepared_reducer(car_id: String, regions: Array[Reducer.PartRegion]) -> Reducer:
	var reducer := Reducer.new()
	check(reducer.configure_car(car_id, false, regions), car_id + " configures prepared regions")
	return reducer

func _wrong_point_event() -> ImpactEvent:
	var builder := ImpactEvent.Builder.new()
	builder.event_id = "prepared.wrong.point"
	builder.tick_index = 15
	builder.primary_car_id = "wrong.point"
	builder.contact_point_world_m = Vector3(0.0, 0.325, -1.7)
	builder.contact_point_local_m = Vector3(0.0, 0.325, -1.7)
	builder.contact_normal_world_m = Vector3(0.0, 0.0, 1.0)
	builder.severity_m_s = 6.0
	builder.post_contact_velocity_world_m_s = Vector3.ZERO
	builder.imparted_motion_m = Vector3.ZERO
	builder.region = ImpactEvent.ContactRegion.FRONT
	builder.source_committed = true
	return builder.build()

func _array_vector3(value: Variant) -> Vector3:
	if not value is Array or value.size() != 3:
		return Vector3.ZERO
	return Vector3(float(value[0]), float(value[1]), float(value[2]))

func _pair() -> void:
	var inputs := _pair_inputs()
	var result := _tick(inputs, 20)
	check(result.ok and result.pair_witnesses.size() == 1, "real head-on pair committed: %s" % result.reason)
	var feed := Feed.new(ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	var report := feed.accept(result)
	check(report.is_clean() and report.published.size() == 2, "pair publishes both perspectives: " + str(report.refused))
	if report.published.size() != 2:
		return
	var a: ImpactEvent = report.published[0]
	var b: ImpactEvent = report.published[1]
	check(a.is_opposite_perspective(b), "perspectives are reciprocal")
	check(a.event_id != b.event_id and a.contact_id == b.contact_id, "distinct event IDs share contact ID")
	check(a.region == ImpactEvent.ContactRegion.FRONT and b.region == ImpactEvent.ContactRegion.FRONT, "head-on regions are front")
	check(a.contact_point_world_m == b.contact_point_world_m, "pair shares physical point")
	for index in range(2):
		var event := a if index == 0 else b
		var car := result.car_for(event.primary_car_id)
		var local: Vector3 = car.final_transform.affine_inverse() * event.contact_point_world_m
		check(event.contact_point_local_m.distance_to(local) < 1e-6, "pair local point uses committed frame")
		var pre := result.pair_witnesses[0].pre_velocity_a_world_m_s if index == 0 else result.pair_witnesses[0].pre_velocity_b_world_m_s
		check(event.severity_m_s == ImpactEvent.stable_norm(pre - car.final_velocity_m_s), "pair severity is per-car response delta")
		check(event.imparted_motion_m == car.resolver_outcome.imparted_motion_m, "pair imparted motion comes from resolver")
	var reducer := Reducer.new()
	check(reducer.configure_car(a.primary_car_id) and reducer.configure_car(b.primary_car_id), "both reducer cars configured")
	check(reducer.consume(a).accepted and reducer.consume(b).accepted, "reducer accepts both paired records")
	measurements["pair_events"] = [a.to_dict(), b.to_dict()]

class FailingProbe extends CarContactWorldProbe:
	func cast_hull(_id: String, _size: Vector3, _from: Transform3D, _motion: Vector3):
		return null

class SabotageProbe extends CarContactWorldProbe:
	var target: CharacterBody3D
	var done := false
	func cast_hull(id: String, size: Vector3, from: Transform3D, motion: Vector3):
		var hit := super.cast_hull(id, size, from, motion)
		if not done:
			done = true
			target.global_transform = Transform3D(target.basis, target.global_position + Vector3.RIGHT * 10)
		return hit

func _rollback() -> void:
	var feed := Feed.new(ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	var refused_inputs := _pair_inputs()
	var refused := _tick(refused_inputs, 30, FailingProbe.new())
	var refused_report := feed.accept(refused)
	check(not refused.ok and refused_report.published.is_empty() and not refused_report.refused.is_empty(), "refused probe publishes nothing: %s" % refused.reason)
	check(feed.ledger.event_count() == 0, "refusal leaves feed empty")
	var starts := [refused_inputs[0].body.global_transform, refused_inputs[1].body.global_transform]
	var sabotage := SabotageProbe.new()
	sabotage.target = refused_inputs[1].body
	var rolled := _tick(refused_inputs, 30, sabotage)
	var rolled_report := feed.accept(rolled)
	check(not rolled.ok and rolled.rolled_back and rolled_report.published.is_empty(), "rolled-back commit publishes nothing: %s" % rolled.reason)
	check(refused_inputs[0].body.global_transform.is_equal_approx(starts[0]) and refused_inputs[1].body.global_transform.is_equal_approx(starts[1]), "rollback restored both bodies")
	refused_inputs[1].body.global_transform = starts[1]
	var retry := _tick(refused_inputs, 30)
	var retry_report := feed.accept(retry)
	check(retry.ok and retry_report.published.size() == 2, "clean retry publishes once")
	var count := feed.ledger.event_count()
	var saved_pairs := retry.pair_witnesses
	retry.pair_witnesses = []
	check(feed.accept(retry).refused.size() == 1 and feed.ledger.event_count() == count, "conflicting same-tick retry refuses without mutation")
	retry.pair_witnesses = saved_pairs
	measurements["rollback_status"] = rolled.status

func _negatives() -> void:
	var feed := Feed.new(ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	check(feed.accept(null).refused.size() == 1, "null result refused")
	var inputs := _pair_inputs(true)
	var result := _tick(inputs, 40)
	check(result.ok and result.pair_witnesses.is_empty(), "immunity suppressed real pair")
	var report := feed.accept(result)
	check(report.is_clean() and report.published.is_empty() and feed.ledger.event_count() == 0, "no witness means no event")
	var quiet_feed := _new_feed()
	check(quiet_feed.accept(result, false) == null, "production clear tick allocates no report")
	check(quiet_feed.accept(result, false) == null, "production clear-tick retry allocates no report")
	result.ok = false
	check(feed.accept(result).refused.size() == 1, "forged unsuccessful result refused")
	check(quiet_feed.accept(result, false) == null and not quiet_feed.last_refusal().is_empty(), "production refused retry records reason without report")
	result.ok = true
	result.rolled_back = true
	check(feed.accept(result).refused.size() == 1, "forged rollback flag refused")
	result.rolled_back = false

func _new_feed() -> Feed:
	return Feed.new(ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)

func _simultaneous_walls() -> void:
	_world()
	_wall(Vector3(2.5, Y, 0))
	_wall(Vector3(-2.5, Y, 10))
	var a := _car("wall.a", Vector3(0, Y, 0), PI * 0.5, Vector3(1, Y, 0), Vector3(30, 0, 0))
	var b := _car("wall.b", Vector3(0, Y, 10), -PI * 0.5, Vector3(-1, Y, 10), Vector3(-30, 0, 0))
	var result := _tick([a, b], 60)
	check(result.ok and result.wall_witnesses.size() == 2, "two independent real walls committed: %s" % result.reason)
	var feed := _new_feed()
	var report := feed.accept(result)
	check(report.is_clean() and report.published.size() == 2, "simultaneous walls both publish: " + str(report.refused))
	if report.published.size() == 2:
		check(report.published[0].contact_id != report.published[1].contact_id, "independent walls have distinct contact ids")
		for event in report.published:
			check(event.region == ImpactEvent.ContactRegion.FRONT and is_equal_approx(event.severity_m_s, 30.0), "each wall keeps its own severity and region")
	var saved_point := result.cars[1].wall_witnesses[0].point_world
	result.cars[1].wall_witnesses[0].point_world.x += 0.01
	var mixed_feed := _new_feed()
	var mixed := mixed_feed.accept(result)
	check(mixed.published.is_empty() and mixed.refused.size() == 1, "mixed valid and malformed walls fail closed")
	check(mixed_feed.ledger.event_count() == 0 and mixed_feed._next_contact == 0, "mixed wall refusal is atomic")
	result.cars[1].wall_witnesses[0].point_world = saved_point
	var saved_a_point := result.cars[0].wall_witnesses[0].point_world
	result.cars[0].wall_witnesses[0].point_world.x += 0.01
	result.cars[1].wall_witnesses[0].point_world.x += 0.01
	var multiple_refusals := _new_feed()
	var multiple_report := multiple_refusals.accept(result)
	check(multiple_report.refused.size() == 2, "two independent malformed walls produce two refusals")
	if multiple_report.refused.size() == 2:
		check(multiple_refusals.last_refusal() == multiple_report.refused[0], "last refusal remains the first reported reason")
	result.cars[0].wall_witnesses[0].point_world = saved_a_point
	result.cars[1].wall_witnesses[0].point_world = saved_point
	var saved_final := result.cars[0].final_velocity_m_s
	result.cars[0].final_velocity_m_s = Vector3(5, 0, 0)
	var post_feed := _new_feed()
	var post_control := post_feed.accept(result)
	check(post_control.published.is_empty() and post_control.refused.size() == 1, "mixed wall postcondition negative control fails closed")
	check(post_feed.ledger.event_count() == 0 and post_feed._next_contact == 0, "mixed wall negative control is atomic")
	result.cars[0].final_velocity_m_s = saved_final
	measurements["simultaneous_wall_events"] = report.published.size()

func _fingerprint_controls() -> void:
	var input := _wall_input()
	var result := _tick([input], 70)
	var feed := _new_feed()
	var report := feed.accept(result)
	check(report.published.size() == 1, "fingerprint baseline published")
	var before := feed.ledger.state_digest()
	var outcome := result.cars[0].resolver_outcome
	var saved_imparted := outcome.imparted_motion_m
	outcome.imparted_motion_m = Vector3(1, 0, 0)
	check(feed.accept(result).refused.size() == 1 and feed.ledger.state_digest() == before, "resolver imparted motion mutation refuses retry")
	outcome.imparted_motion_m = saved_imparted
	var saved_pre := outcome.pre_response_velocity_m_s
	outcome.pre_response_velocity_m_s += Vector3.RIGHT
	check(feed.accept(result).refused.size() == 1 and feed.ledger.state_digest() == before, "resolver pre velocity mutation refuses retry")
	outcome.pre_response_velocity_m_s = saved_pre
	var saved_count := outcome.contact_count
	outcome.contact_count += 1
	check(feed.accept(result).refused.size() == 1 and feed.ledger.state_digest() == before, "resolver contact count mutation refuses retry")
	outcome.contact_count = saved_count
	var saved_clamped := outcome.world_clamped
	outcome.world_clamped = not saved_clamped
	check(feed.accept(result).refused.size() == 1 and feed.ledger.state_digest() == before, "resolver clamp mutation refuses retry")
	outcome.world_clamped = saved_clamped
	var saved_status := result.status
	result.status = RaceMotionTick.Status.FAILED_COMMIT
	check(feed.accept(result).refused.size() == 1 and feed.ledger.state_digest() == before, "result status mutation refuses retry")
	result.status = saved_status
	var saved_segment := result.cars[0].ordered_segments[0].motion_m
	result.cars[0].ordered_segments[0].motion_m += Vector3.RIGHT
	check(feed.accept(result).refused.size() == 1 and feed.ledger.state_digest() == before, "ordered segment mutation refuses retry")
	result.cars[0].ordered_segments[0].motion_m = saved_segment
	var exact := feed.accept(result)
	check(exact.is_clean() and exact.coalesced == 1, "restored exact retry coalesces")

func _mixed_independent() -> void:
	var inputs := _pair_inputs()
	_wall(Vector3(2.5, Y, 10))
	inputs.append(_car("wall.car", Vector3(0, Y, 10), PI * 0.5, Vector3(1, Y, 10), Vector3(30, 0, 0)))
	var result := _tick(inputs, 80)
	check(result.ok and result.pair_witnesses.size() == 1 and result.wall_witnesses.size() == 1, "independent pair and wall committed: %s" % result.reason)
	var report := _new_feed().accept(result)
	check(report.is_clean() and report.published.size() == 3, "disjoint mixed tick publishes pair and wall: " + str(report.refused))
	if report.published.size() == 3:
		var pairs := 0
		var walls := 0
		for event in report.published:
			if event.has_other_car():
				pairs += 1
			else:
				walls += 1
		check(pairs == 2 and walls == 1, "mixed publication attribution counts")
	measurements["mixed_events"] = report.published.size()

func _multiple_pairs() -> void:
	var inputs := _pair_inputs()
	inputs.append(_car("pair.c", Vector3(-2, Y, 10), PI * 0.5, Vector3(-0.5, Y, 10), Vector3(30, 0, 0)))
	inputs.append(_car("pair.d", Vector3(2, Y, 10), -PI * 0.5, Vector3(0.5, Y, 10), Vector3(-30, 0, 0)))
	var result := _tick(inputs, 90)
	check(result.ok and result.pair_witnesses.size() == 2, "two independent real pairs committed: %s" % result.reason)
	var report := _new_feed().accept(result)
	check(report.published.is_empty() and report.refused.size() == 1, "multi-pair attribution refuses without fabricated events")
	measurements["multiple_pair_witnesses"] = result.pair_witnesses.size()

func _null_structure_refusal() -> void:
	var result := _tick(_pair_inputs(true), 0)
	check(result.ok and result.status == RaceMotionTick.Status.COMMITTED and result.pair_witnesses.is_empty(), "clear tick 0 committed")
	result.wall_witnesses.append(null)
	var feed := _new_feed()
	var before := feed.ledger.state_digest()
	var initial := feed.accept(result, false)
	check(initial == null, "production conflicting-retry contract returns no report for structural refusal")
	check(feed.last_refusal() == "null top-level wall witness", "structural refusal preserves its reason")
	check(feed._last_tick == 0 and feed._last_refusals == ["null top-level wall witness"], "structural refusal binds tick and refusal list")
	check(feed.ledger.state_digest() == before and feed._next_contact == 0, "structural refusal leaves ledger and contact sequence untouched")
	var replay := feed.accept(result, false)
	check(replay != null and replay.published.is_empty() and replay.refused == ["null top-level wall witness"] and replay.coalesced == 0, "same-tick structural refusal replay preserves report contract")
	check(feed.ledger.state_digest() == before and feed._next_contact == 0, "refusal replay leaves ledger and contact sequence untouched")
	var saved_start := result.cars[0].start_transform
	result.cars[0].start_transform = Transform3D(saved_start.basis, saved_start.origin + Vector3.RIGHT)
	var conflict := feed.accept(result, false)
	var bound_fingerprint := feed._last_fingerprint
	check(conflict != null and conflict.published.is_empty() and conflict.refused == ["conflicting same-tick retry"], "conflicting same-tick structural retry refuses")
	check(feed._last_refusals == ["null top-level wall witness"] and feed._last_fingerprint == bound_fingerprint, "conflicting retry does not overwrite bound structural refusal")
	check(feed.ledger.state_digest() == before and feed._next_contact == 0, "conflicting retry leaves ledger and contact sequence untouched")
	result.cars[0].start_transform = saved_start
	check(feed._last_fingerprint == bound_fingerprint, "conflicting retry leaves original fingerprint binding unchanged")
	var restored := feed.accept(result, false)
	check(restored != null and restored.refused == ["null top-level wall witness"], "restored same-tick payload replays original refusal")
	_clear_world()
	var later := _tick(_pair_inputs(true), 1)
	check(feed.accept(later, false) == null and feed.last_refusal().is_empty(), "later clean tick clears refusal without allocating a report")
	check(feed._last_tick == 1 and feed._last_refusals.is_empty() and feed.ledger.state_digest() == before, "later clean tick advances ordering without publishing")
	var backwards := feed.accept(result, false)
	check(backwards == null and feed.last_refusal() == "motion tick moved backwards", "backwards tick still refuses in allocation-free mode")
	measurements["null_structure_initial_report_allocated"] = initial != null
	measurements["null_structure_replay_refusals"] = replay.refused if replay != null else []

func _fingerprint(result: RaceMotionTick.Result) -> String:
	var values := []
	for car in result.cars:
		var segments := []
		for segment in car.ordered_segments:
			segments.append([segment.phase, segment.from_transform, segment.to_transform, segment.motion_m, segment.fraction, segment.contact, segment.contact_point, segment.contact_normal])
		values.append([car.id, car.start_transform, car.final_transform, car.proposed_velocity_m_s, car.final_velocity_m_s, car.accepted_travel_m, car.accepted_correction_m, segments])
	for pair in result.pair_witnesses:
		values.append([pair.contact.id_a, pair.contact.id_b, pair.contact.point_world, pair.contact.normal_world, pair.contact.normal_impulse_n_s, pair.contact.corrected])
	return JSON.stringify(values)

func _trace() -> void:
	var inputs := _pair_inputs()
	var plain := _tick(inputs, 50)
	var plain_digest := _fingerprint(plain)
	var feed := Feed.new(ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	var report := feed.accept(plain)
	check(report.published.size() == 2, "trace run publishes pair")
	check(_fingerprint(plain) == plain_digest, "publication does not mutate result")
	_clear_world()
	inputs = _pair_inputs()
	var replayed := _tick(inputs, 50)
	check(_fingerprint(replayed) == plain_digest, "fresh-world simulation trace unchanged")
	var replay_feed := Feed.new(ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	var replay_report := replay_feed.accept(replayed)
	check(JSON.stringify(replay_report.published.map(func(event: ImpactEvent): return event.to_dict())) == JSON.stringify(report.published.map(func(event: ImpactEvent): return event.to_dict())), "fresh-world events exact")
