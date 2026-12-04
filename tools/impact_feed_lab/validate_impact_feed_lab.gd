extends Node

const Feed := preload("res://src/race/race_impact_feed.gd")
const Reducer := preload("res://src/presentation/cosmetic_damage_state.gd")
const HULL := Vector3(1.8, 1.0, 3.8)
const Y := 0.5
const CASES := ["wall_retry_reset", "paired_events", "refused_and_rolled_back", "negative_controls", "trace_isolation", "simultaneous_walls", "fingerprint_controls", "mixed_independent", "multiple_pairs"]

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
			"paired_events": _pair()
			"refused_and_rolled_back": _rollback()
			"negative_controls": _negatives()
			"trace_isolation": _trace()
			"simultaneous_walls": _simultaneous_walls()
			"fingerprint_controls": _fingerprint_controls()
			"mixed_independent": _mixed_independent()
			"multiple_pairs": _multiple_pairs()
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
	check(event.contact_point_local_m.is_equal_approx(segment.from_transform.affine_inverse() * event.contact_point_world_m), "local point uses collision-time frame")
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
