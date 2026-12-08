extends "res://tools/race_motion_tick_lab/heading_reuse_lab.gd"
## A car driven along a wall with its nose slightly into it, over many ticks.
##
## A static plan stops at its first contact. Once the car touches the wall,
## every proposal has a small into-wall component, so the plan is blocked at
## fraction 0 and the car gets no translation. Its velocity kept the along-wall
## component, and the motor raised it every tick while the car did not move:
## on Riviera Run a Jolt car stayed at 70.246 m for 3 s while its speed rose
## from 20.4 to 29.6 m/s. RaceMotionTick must slide the blocked remainder along
## the wall, and the velocity it publishes must agree with the motion it
## accepts, including when walls hold the car still in a corner.
##
## The ticks are driven like the race motor with full grip: each tick's
## velocity points along the heading, with the previous tick's published
## planar speed plus a constant acceleration, and the proposal is that
## velocity times the tick. As on Riviera Run, every proposal of a car
## touching the wall then has a small into-wall component.

const DT := 1.0 / 60.0
const ACCEL_M_S2 := 6.0
const START_SPEED_M_S := 20.0
# The Riviera Run proposal: 0.0024 m into the wall per 0.35 m along it.
const INTO_WALL_RAD := 0.007
const SLIDE_TICKS := 40
const CORNER_TICKS := 40
# Gap between the nearest hull corner and the wall at the start.
const START_GAP_M := 0.005
# A contact tick slides at least this share of its along-wall proposal.
const MIN_ALONG_SHARE := 0.9
# Published planar speed and accepted planar travel rate agree within this.
const MAX_SPEED_GAP_M_S := 0.5
const HELD_MAX_TRAVEL_M := 0.001
# Half of one tick's motor acceleration: a held car's speed does not build up.
const HELD_MAX_SPEED_M_S := ACCEL_M_S2 * DT * 0.5

var _cases_run := 0


func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	# Near the origin, and 120 m out, where a hull touching the wall is within
	# single-precision resolution (about 7.6e-6 m) of it.
	await _slide_case("slide_near_origin", Vector3.ZERO)
	await _slide_case("slide_far_from_origin", Vector3(7.0, 0.0, -120.0))
	await _corner_case("corner_90_held", 90.0)
	await _corner_case("corner_60_held", 60.0)
	print("WALL_SLIDE_SUMMARY " + JSON.stringify({
		"schema": "roadstorm.wall_slide.summary.v1",
		"engine": Engine.get_version_info()["string"],
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"cases": _cases_run, "checks": checks, "failed": failures,
		"pass": failures == 0, "performance_claim": false,
	}))
	get_tree().quit(1 if failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("WALL_SLIDE_FAIL [%s] %s" % [case_id, message])


# The car's right side runs along a wall at +x with its nose turned
# INTO_WALL_RAD towards it.
func _slide_case(id: String, offset: Vector3) -> void:
	case_id = id
	_cases_run += 1
	current_world = Node3D.new()
	current_world.name = "WallSlideWorld"
	get_tree().root.add_child(current_world)
	var heading := INTO_WALL_RAD
	var corner_x := HULL.x * 0.5 * cos(heading) + HULL.z * 0.5 * sin(heading)
	var inner_x := offset.x + corner_x + START_GAP_M
	_box(current_world, Vector3(inner_x + 0.5, Y, offset.z - 38.0), Vector3(1.0, 3.0, 80.0))
	var input := _car(current_world, id + ".car", offset + Vector3(0.0, Y, 0.0), heading,
		offset + Vector3(0.0, Y, 0.0), heading, Vector3.ZERO, 1200.0, false, true, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var coordinator := RaceMotionTick.new(_config())
	var session := RaceWorldPhysics.Session.new(input.body, input.hull_shape, _config())
	var direction := MotorBodyAdapter.nose_forward_world(heading)
	var speed := START_SPEED_M_S
	var contact_ticks := 0
	var refused := 0
	var glued := 0
	var speed_gaps := 0
	var worst_gap := 0.0
	var overlaps := 0
	var start_z := input.body.global_position.z
	for tick in range(SLIDE_TICKS):
		speed += ACCEL_M_S2 * DT
		var result := _drive(coordinator, input, direction * speed, tick)
		if not result.ok:
			refused += 1
			printerr("WALL_SLIDE_TICK [%s] tick %d refused: %s" % [id, tick, result.reason])
			break
		var car := result.car_for(input.id)
		var proposed := car.proposed_transform.origin - car.start_transform.origin
		if session._hull_overlaps(input.body.global_transform):
			overlaps += 1
		speed = _planar(car.final_velocity_m_s).length()
		if car.wall_witnesses.is_empty():
			continue
		contact_ticks += 1
		# From the second contact on, the car starts the tick at the wall.
		if contact_ticks >= 2 and -car.accepted_travel_m.z < MIN_ALONG_SHARE * -proposed.z:
			glued += 1
		var gap := absf(_planar(car.final_velocity_m_s).length() - _planar(car.accepted_travel_m).length() / DT)
		worst_gap = maxf(worst_gap, gap)
		if gap > MAX_SPEED_GAP_M_S:
			speed_gaps += 1
	var travelled := start_z - input.body.global_position.z
	print("WALL_SLIDE_CASE " + JSON.stringify({"id": id, "contact_ticks": contact_ticks,
		"glued_ticks": glued, "speed_gap_ticks": speed_gaps, "worst_speed_gap_m_s": worst_gap,
		"refused": refused, "overlaps": overlaps, "travelled_m": travelled,
		"final_speed_m_s": speed}))
	check(refused == 0, "every tick commits")
	check(contact_ticks >= SLIDE_TICKS / 2, "the car reaches the wall and stays on it (%d contact ticks)" % contact_ticks)
	check(glued == 0, "a car touching the wall slides at least %.0f%% of its along-wall proposal (%d ticks short)"
		% [MIN_ALONG_SHARE * 100.0, glued])
	check(speed_gaps == 0, "published speed agrees with accepted travel on contact ticks (%d ticks off, worst %.3f m/s)"
		% [speed_gaps, worst_gap])
	check(overlaps == 0, "the committed hull never overlaps the wall (%d ticks)" % overlaps)
	current_world.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame


# A side wall at +x and a front wall meeting it at `corner_deg`. The car
# slides along the side wall into the corner, where the walls hold it still.
# At 90 degrees, removing each blocking wall's into-wall component leaves no
# velocity. At 60 degrees one pass over the two walls leaves velocity into
# the front wall, so only the held-car rule clears it.
func _corner_case(id: String, corner_deg: float) -> void:
	case_id = id
	_cases_run += 1
	current_world = Node3D.new()
	current_world.name = "WallCornerWorld"
	get_tree().root.add_child(current_world)
	var heading := INTO_WALL_RAD
	var corner_x := HULL.x * 0.5 * cos(heading) + HULL.z * 0.5 * sin(heading)
	var inner_x := corner_x + START_GAP_M
	_box(current_world, Vector3(inner_x + 0.5, Y, -10.0), Vector3(1.0, 3.0, 24.0))
	# The front wall's face passes through the corner, about 3 m ahead of the
	# car's nose, and runs back across the road at `corner_deg` to the side
	# wall. Its normal points into the corner's open side.
	var alpha := deg_to_rad(corner_deg)
	var front_normal := Vector3(cos(alpha), 0.0, sin(alpha))
	var front_along := Vector3(-sin(alpha), 0.0, cos(alpha))
	var apex := Vector3(inner_x, Y, -(HULL.z * 0.5 + 3.0))
	var front := _box(current_world, apex - front_normal * 0.5 + front_along * 4.0, Vector3(10.0, 3.0, 1.0))
	front.rotation.y = PI * 0.5 - alpha
	var input := _car(current_world, id + ".car", Vector3(0.0, Y, 0.0), heading,
		Vector3(0.0, Y, 0.0), heading, Vector3.ZERO, 1200.0, false, true, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var coordinator := RaceMotionTick.new(_config())
	var direction := MotorBodyAdapter.nose_forward_world(heading)
	var speed := 8.0
	var front_ticks := 0
	var into_front := 0
	var held := 0
	var fast_held := 0
	var worst_held_speed := 0.0
	var refused := 0
	for tick in range(CORNER_TICKS):
		speed += ACCEL_M_S2 * DT
		var result := _drive(coordinator, input, direction * speed, tick)
		if not result.ok:
			refused += 1
			printerr("WALL_SLIDE_TICK [%s] tick %d refused: %s" % [id, tick, result.reason])
			break
		var car := result.car_for(input.id)
		var proposed := car.proposed_transform.origin - car.start_transform.origin
		speed = _planar(car.final_velocity_m_s).length()
		for witness in car.wall_witnesses:
			var normal := Vector3(witness.normal_world.x, 0.0, witness.normal_world.z).normalized()
			if normal.dot(front_normal) > 0.99:
				front_ticks += 1
				if car.final_velocity_m_s.dot(front_normal) < -HELD_MAX_SPEED_M_S:
					into_front += 1
				break
		if proposed.length() > HELD_MAX_TRAVEL_M and car.accepted_travel_m.length() <= HELD_MAX_TRAVEL_M:
			held += 1
			worst_held_speed = maxf(worst_held_speed, speed)
			if speed > HELD_MAX_SPEED_M_S:
				fast_held += 1
	print("WALL_SLIDE_CASE " + JSON.stringify({"id": id, "front_contact_ticks": front_ticks,
		"into_front_ticks": into_front, "held_ticks": held, "fast_held_ticks": fast_held,
		"worst_held_speed_m_s": worst_held_speed, "refused": refused, "final_speed_m_s": speed}))
	check(refused == 0, "every tick commits")
	check(front_ticks > 0, "the car slides along the side wall into the front wall")
	if is_equal_approx(corner_deg, 90.0):
		check(into_front == 0, "at the front wall the published velocity has no component into it (%d ticks)" % into_front)
	check(held >= CORNER_TICKS / 4, "the walls then hold the car still (%d held ticks)" % held)
	check(fast_held == 0, "a car held still reports at most %.2f m/s (%d held ticks above, worst %.3f m/s)"
		% [HELD_MAX_SPEED_M_S, fast_held, worst_held_speed])
	current_world.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame


# Submit one tick for `input` from its body's committed pose.
func _drive(coordinator: RaceMotionTick, input: RaceMotionTick.CarInput, velocity: Vector3, tick: int) -> RaceMotionTick.Result:
	var start := input.body.global_transform
	input.tick_start_transform = start
	input.proposed_transform = Transform3D(start.basis, start.origin + velocity * DT)
	input.proposed_velocity_m_s = velocity
	var inputs: Array[RaceMotionTick.CarInput] = [input]
	return coordinator.tick(inputs, tick)


func _box(world: Node3D, center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = center
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	shape_node.shape = shape
	body.add_child(shape_node)
	world.add_child(body)
	return body


static func _planar(value: Vector3) -> Vector2:
	return Vector2(value.x, value.z)
