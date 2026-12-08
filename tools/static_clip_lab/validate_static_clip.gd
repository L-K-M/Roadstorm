extends SceneTree
const Command := preload("res://src/simulation/driver_command.gd")
const WorldPhysics := preload("res://src/race/race_world_physics.gd")

class BlindSession extends WorldPhysics.Session:
	func _bind_backoff_contact(_segment: WorldPhysics.PathSegment, _overlaps: Array) -> bool:
		return false

class BlockedPathSession extends WorldPhysics.Session:
	func _backoff_path_is_clear(_plan: WorldPhysics.Plan, _clipped: WorldPhysics.PathSegment) -> bool:
		return false

# Emulate a non-monotonic overlap oracle while retaining a real Jolt wall for
# the full-body sweep. Without the sweep guard, bisection selects the later gap.
class NonmonotonicSession extends WorldPhysics.Session:
	func _hull_overlaps(at: Transform3D) -> bool:
		var x := at.origin.x
		return (x >= 1.025 and x < 1.035) or x >= 1.175
	func _bind_backoff_contact(segment: WorldPhysics.PathSegment, _overlaps: Array) -> bool:
		segment.contact_normal = Vector3.LEFT
		segment.collider_id = 1
		segment.shape_index = 0
		return true

class UnsafeNonmonotonicSession extends NonmonotonicSession:
	func _backoff_path_is_clear(_plan: WorldPhysics.Plan, _clipped: WorldPhysics.PathSegment) -> bool:
		return true

class WrongColliderSession extends WorldPhysics.Session:
	func _matches_overlap_hit(_overlaps: Array, _collider_id: int, _shape_index: int) -> bool:
		return false

var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures.append(message)
		printerr("STATIC_CLIP_FAIL ", message)

func _run() -> void:
	await _fixture_cases()
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "real Jolt race initializes")
		_finish()
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var automatic_recoveries: Array[String] = []
	var first_recovery_tick := -1
	var distance_at_contact := 0.0
	var first_wall_tick := -1
	var slide_ticks := 0
	var short_slides := 0
	var speed_gaps := 0
	for tick in range(520):
		var steer := 1.0 if tick >= 240 and tick < 360 else 0.0
		world.advance_fixed_tick(Command.create(steer, 1.0))
		if not world.last_step_error.is_empty():
			check(false, "race advances: " + world.last_step_error)
			break
		for id in sim.jolt_backend.last_invalid_world_recoveries:
			if first_recovery_tick < 0:
				first_recovery_tick = tick
			automatic_recoveries.append(str(id))
		if first_recovery_tick >= 0:
			continue
		var human = sim.jolt_backend.last_result.car_for(world.HUMAN_ID)
		if human == null or human.wall_witnesses.is_empty():
			continue
		if first_wall_tick < 0:
			# The trap check measures from the first wall contact. Before the
			# wall slide this was the recovery tick 391, when the glued car
			# was still at its contact distance.
			first_wall_tick = tick
			distance_at_contact = sim.cars[world.HUMAN_ID].distance_m
			continue
		# The car starts this tick at the wall it touched before.
		slide_ticks += 1
		var normal: Vector3 = human.wall_witnesses[0].normal_world
		normal = Vector3(normal.x, 0.0, normal.z).normalized()
		var proposed: Vector3 = human.proposed_transform.origin - human.start_transform.origin
		var along := proposed - minf(0.0, proposed.dot(normal)) * normal
		if human.accepted_travel_m.dot(along.normalized()) < 0.9 * along.length():
			short_slides += 1
		var speed := Vector2(human.final_velocity_m_s.x, human.final_velocity_m_s.z).length()
		var rate := Vector2(human.accepted_travel_m.x, human.accepted_travel_m.z).length() * 60.0
		if absf(speed - rate) > 1.0:
			speed_gaps += 1
	check(sim.state.race_ticks >= 520, "the scripted race advances at least 520 ticks")
	# Ticks 387 and 496 are those of synchronized planning. The human meets
	# the wall at tick 387 and now slides along it instead of stopping, so the
	# near-zero clearance that took the recovery at tick 391 no longer arises.
	# After 108 ticks of sliding, a grazing contact's endpoint that the
	# backoff cannot clear takes the same existing recovery at tick 496.
	check(first_wall_tick == 387, "the human car meets the wall at tick 387 (%d)" % first_wall_tick)
	check(slide_ticks >= 100, "it stays on the wall for at least 100 ticks before any recovery (%d)" % slide_ticks)
	check(short_slides == 0, "a car pressed to the wall slides along it (%d ticks short of 90%% of the along-wall proposal)" % short_slides)
	check(speed_gaps == 0, "its published speed agrees with its accepted travel (%d ticks more than 1 m/s apart)" % speed_gaps)
	check(automatic_recoveries == ["sparrow.human"] and first_recovery_tick == 496, "a wall endpoint the backoff cannot clear retains the existing recovery at tick 496")
	check(first_wall_tick >= 0 and sim.cars[world.HUMAN_ID].distance_m > distance_at_contact + 3.0, "wall brush does not trap the human car for two seconds")
	print("STATIC_CLIP_DIAGNOSTIC ", JSON.stringify({"first_recovery_tick": first_recovery_tick, "ids": automatic_recoveries, "race_ticks": sim.state.race_ticks, "distance_at_contact": distance_at_contact, "final_distance": sim.cars[world.HUMAN_ID].distance_m, "first_wall_tick": first_wall_tick, "slide_ticks": slide_ticks, "short_slides": short_slides, "speed_gaps": speed_gaps}))
	sim.jolt_backend.shutdown()
	world.simulation = null
	world.queue_free()
	await process_frame
	_finish()

func _fixture_cases() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = Vector3(2.5, 0.5, 0.0)
	var wall_collision := CollisionShape3D.new()
	var wall_shape := BoxShape3D.new()
	wall_shape.size = Vector3(1.0, 3.0, 12.0)
	wall_collision.shape = wall_shape
	wall.add_child(wall_collision)
	scene.add_child(wall)
	var car := CharacterBody3D.new()
	car.collision_layer = 2
	car.collision_mask = 0
	car.position = Vector3(1.0, 0.5, 0.0)
	var car_collision := CollisionShape3D.new()
	var hull := BoxShape3D.new()
	hull.size = Vector3(1.8, 1.0, 3.8)
	car_collision.shape = hull
	car.add_child(car_collision)
	scene.add_child(car)
	await physics_frame
	await physics_frame
	var config := WorldPhysics.Config.new()
	var session := WorldPhysics.Session.new(car, hull, config)
	if not session.has_method("_backoff_translation_overlap"):
		check(false, "safe endpoint backoff is available")
		scene.queue_free()
		await process_frame
		return
	var plan := _overlap_plan(car.global_transform)
	var original_pose := car.global_transform
	check(not session._hull_overlaps(plan.start_transform), "synthetic segment starts clear")
	check(session._hull_overlaps(plan.segments[0].to_transform), "synthetic endpoint overlaps the wall")
	var clipped: bool = session._backoff_translation_overlap(plan)
	check(clipped, "overlapping translated endpoint clips with a witnessed wall")
	if clipped:
		var segment: WorldPhysics.PathSegment = plan.segments[0]
		check(segment.fraction >= 0.0 and segment.fraction < 1.0 and segment.contact,
			"clip retains a bounded contact segment")
		check(not session._hull_overlaps(segment.to_transform), "clipped hull is static-clear")
		check(segment.collider_id == wall.get_instance_id() and segment.contact_normal.x < -0.9,
			"contact normal and collider belong to the blocking wall")
		check(car.global_transform == original_pose and car.collision_mask == 0,
			"planning leaves the real body pose and mask unchanged")
	check(session._matches_overlap_hit([{"collider_id": 17, "shape": 2}], 17, 2),
		"overlap identity matches the same collider and shape")
	check(not session._matches_overlap_hit([{"collider_id": 17, "shape": 2}], 17, 3),
		"another shape on the same collider does not match")
	check(session._body_sweep_is_clear(original_pose, Vector3(0.05, 0.0, 0.0)),
		"clear complete body sweep is accepted")
	check(not session._body_sweep_is_clear(original_pose, Vector3(0.2, 0.0, 0.0)),
		"body sweep detects an intervening wall")
	check(car.global_transform == original_pose and car.collision_mask == 0,
		"sweep verification restores the body mask and does not move it")
	var blocked := BlockedPathSession.new(car, hull, config)
	check(not blocked._backoff_translation_overlap(_overlap_plan(original_pose)),
		"an obstructed earlier path refuses the clip")
	var other_hull := BoxShape3D.new()
	other_hull.size = hull.size
	var mismatched := WorldPhysics.Session.new(car, other_hull, config)
	check(not mismatched._backoff_translation_overlap(_overlap_plan(original_pose)),
		"a different body shape resource refuses the clip")
	car_collision.position.x = 0.01
	check(not session._backoff_translation_overlap(_overlap_plan(original_pose)),
		"an offset body shape refuses the clip")
	car_collision.position.x = 0.0
	var blind := BlindSession.new(car, hull, config)
	var blind_plan := _overlap_plan(original_pose)
	var blind_before := _plan_fingerprint(blind_plan)
	check(not blind._backoff_translation_overlap(blind_plan),
		"missing contact normal refuses the clip")
	check(_plan_fingerprint(blind_plan) == blind_before, "refused clip does not mutate its plan")
	var wrong := WrongColliderSession.new(car, hull, config)
	check(not wrong._backoff_translation_overlap(_overlap_plan(original_pose)),
		"contact from another collider refuses the clip")
	var near_start := original_pose
	near_start.origin.x += 0.0999
	check(not session._backoff_translation_overlap(_overlap_plan(near_start)),
		"near-zero clearance retains recovery instead of gluing the car")
	var nonmonotonic := NonmonotonicSession.new(car, hull, config)
	check(not nonmonotonic._backoff_translation_overlap(_overlap_plan(original_pose)),
		"a non-monotonic sampled path still refuses a real intervening wall")
	var unsafe := UnsafeNonmonotonicSession.new(car, hull, config)
	check(unsafe._backoff_translation_overlap(_overlap_plan(original_pose)),
		"negative control proves the full body sweep prevents that acceptance")
	var extra_shape := CollisionShape3D.new()
	extra_shape.shape = wall_shape
	wall.add_child(extra_shape)
	await physics_frame
	await physics_frame
	check(not session._backoff_translation_overlap(_overlap_plan(original_pose)),
		"multiple overlapping shapes on one collider refuse ambiguous attribution")
	extra_shape.queue_free()
	await physics_frame
	var second_wall := StaticBody3D.new()
	second_wall.collision_layer = 1
	second_wall.collision_mask = 0
	second_wall.position = wall.position
	var second_collision := CollisionShape3D.new()
	second_collision.shape = wall_shape
	second_wall.add_child(second_collision)
	scene.add_child(second_wall)
	await physics_frame
	await physics_frame
	check(not session._backoff_translation_overlap(_overlap_plan(original_pose)),
		"overlapping multiple collider shapes refuses ambiguous attribution")
	second_wall.queue_free()
	await physics_frame
	var bad_start := original_pose
	bad_start.origin.x += 0.15
	check(not session._backoff_translation_overlap(_overlap_plan(bad_start)),
		"an overlapping segment start refuses the clip")
	scene.queue_free()
	await process_frame

func _plan_fingerprint(plan: WorldPhysics.Plan) -> Array:
	var segment: WorldPhysics.PathSegment = plan.segments[0]
	return [plan.accepted_motion_m, plan.remainder_m, plan.contact, plan.has_wall_contact,
		segment.fraction, segment.to_transform, segment.contact, segment.contact_normal,
		segment.collider_id, segment.shape_index]

func _overlap_plan(start: Transform3D) -> WorldPhysics.Plan:
	var plan := WorldPhysics.Plan.new()
	plan.start_transform = start
	plan.proposed_motion_m = Vector3(0.2, 0.0, 0.0)
	plan.accepted_motion_m = plan.proposed_motion_m
	var segment := WorldPhysics.PathSegment.new()
	segment.from_transform = start
	segment.motion_m = plan.proposed_motion_m
	segment.fraction = 1.0
	segment.to_transform = Transform3D(start.basis, start.origin + segment.motion_m)
	plan.segments.append(segment)
	return plan

func _finish() -> void:
	print("STATIC_CLIP_SUMMARY ", JSON.stringify({"checks": checks, "failed": failures.size(), "failures": failures, "pass": failures.is_empty()}))
	quit(0 if failures.is_empty() else 1)
