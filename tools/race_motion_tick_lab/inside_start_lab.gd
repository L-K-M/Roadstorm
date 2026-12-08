extends "res://tools/race_motion_tick_lab/heading_reuse_lab.gd"
## A final-phase leg chained from a planned endpoint that lies inside a wall.
##
## The committed car pose is 0.5 mm clear of a wall; the chained start is
## 0.05 mm inside it, as a planned grazing-contact endpoint can be after
## single-precision rounding. Jolt's cast_motion ignores a body the hull
## starts inside, so a leg driving into the wall plans as free travel while
## the commit's move_and_collide stops at the wall. In a Canyon Voltage race
## that disagreement (0.037 m) failed the whole tick and ended the race.
## RaceMotionTick._plan_slide_leg() must refuse such a leg, so the backend
## recovers the car, and must keep planning legs that move away from the
## wall, legs from the committed pose and legs within the commit tolerance.

const INSIDE_START_REASON := "chained leg starts inside static geometry"
const CLEARANCE_M := 0.0005
const INSIDE_M := 0.00005
const INTO := Vector3(0.078, 0.0, -0.32)
const AWAY := Vector3(-0.078, 0.0, -0.32)
# The wall's end overlaps the hull's last 0.3 m, beyond the hull's rounded
# corner, so 0.32 m of travel clears it.
const WALL_END_Z := HULL.z * 0.5 - 0.3

var _cases_run := 0


func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	current_world = Node3D.new()
	current_world.name = "InsideStartWorld"
	get_tree().root.add_child(current_world)
	_wall_end(current_world, HULL.x * 0.5 + CLEARANCE_M)
	var input := _car(current_world, "a.grazer", Vector3(0.0, Y, 0.0), 0.0, Vector3(0.0, Y, -0.5), 0.0,
		Vector3(0.0, 0.0, -30.0), 1200.0, false, true, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var committed := input.body.global_transform
	var inside := Transform3D(committed.basis, committed.origin + Vector3(CLEARANCE_M + INSIDE_M, 0.0, 0.0))
	var session := RaceWorldPhysics.Session.new(input.body, input.hull_shape, _config())

	case_id = "preconditions"
	_cases_run += 1
	check(not session._hull_overlaps(committed), "the committed pose is clear of the wall")
	check(session._hull_overlaps(inside), "the chained start overlaps the wall")
	var blind := session.plan_from(inside, Transform3D(inside.basis, inside.origin + INTO))
	check(blind.status == RaceWorldPhysics.Status.PLANNED and not blind.contact
		and blind.accepted_motion_m.is_equal_approx(INTO),
		"engine precondition: a cast from inside the wall ignores it (status %d, contact %s, accepted %s)"
			% [blind.status, str(blind.contact), str(blind.accepted_motion_m)])
	var travel := _commit_travel(input.body, inside, INTO)
	check(travel < 0.001, "the commit's body motion test stops at the wall (%.6f m of %.6f m)" % [travel, INTO.length()])

	case_id = "into_wall_refused"
	_cases_run += 1
	var coordinator := RaceMotionTick.new(_config())
	var into_legs: Array = coordinator._plan_slide_leg(session, inside, INTO, inside.basis)
	check(into_legs.is_empty(), "a chained leg driving into the wall it starts inside is refused (%d legs)" % into_legs.size())
	check(str(coordinator._last_plan_error).begins_with(INSIDE_START_REASON),
		"the refusal names the inside start: " + str(coordinator._last_plan_error))

	case_id = "away_from_wall_planned"
	_cases_run += 1
	var away_legs: Array = coordinator._plan_slide_leg(session, inside, AWAY, inside.basis)
	check(away_legs.size() == 1, "a chained leg leaving the wall is planned (%d legs)" % away_legs.size())
	if away_legs.size() == 1:
		check((away_legs[0] as RaceWorldPhysics.Plan).accepted_motion_m.is_equal_approx(AWAY), "it keeps its full motion")
	check(absf(_commit_travel(input.body, inside, AWAY) - AWAY.length()) <= 0.001, "the commit's body motion test travels it")

	case_id = "committed_pose_unchanged"
	_cases_run += 1
	var from_committed: Array = coordinator._plan_slide_leg(session, committed, INTO, committed.basis)
	check(not from_committed.is_empty(), "a leg from the committed pose is planned as before (%s)" % str(coordinator._last_plan_error))
	if not from_committed.is_empty():
		var first := from_committed[0] as RaceWorldPhysics.Plan
		check(first.contact, "its cast sees the wall")


	case_id = "overlapping_commit_rolled_back"
	_cases_run += 1
	input.body.global_transform = inside
	input.tick_start_transform = inside
	input.proposed_transform = Transform3D(inside.basis, inside.origin + INTO)
	var refused := coordinator.tick([input], 1)
	check(not refused.ok and refused.rolled_back,
		"the partial world move is refused and rolled back (%s)" % refused.reason)
	check(refused.status == int(RaceMotionTick.Status.get("REFUSED_OVERLAPPING_COMMIT_START", -1)),
		"an overlapping commit start gives a specific recovery status (%s)" % refused.reason)
	check(input.body.global_transform == inside and input.body.collision_mask == 0,
		"the prior pose and racer collision mask are restored")

	print("INSIDE_START_SUMMARY " + JSON.stringify({
		"schema": "roadstorm.inside_start.summary.v1",
		"engine": Engine.get_version_info()["string"],
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"cases": _cases_run, "checks": checks, "failed": failures,
		"pass": failures == 0, "performance_claim": false,
	}))
	current_world.queue_free()
	await get_tree().physics_frame
	get_tree().quit(1 if failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("INSIDE_START_FAIL [%s] %s" % [case_id, message])


# A wall whose inner face is at `inner_x` and whose end is at WALL_END_Z.
func _wall_end(world: Node3D, inner_x: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector3(inner_x + WALL_HALF_X, Y, WALL_END_Z + 3.0)
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.0, 3.0, 6.0)
	shape_node.shape = shape
	body.add_child(shape_node)
	world.add_child(body)
	return body


# Travel of the commit's own primitive (move_and_collide's motion test, margin
# 0, static mask) from `from` along `motion`.
func _commit_travel(body: CharacterBody3D, from: Transform3D, motion: Vector3) -> float:
	var previous_mask := body.collision_mask
	body.collision_mask = 1
	var collision := KinematicCollision3D.new()
	var blocked := body.test_move(from, motion, collision, 0.0, false, 8)
	body.collision_mask = previous_mask
	return collision.get_travel().length() if blocked else motion.length()
