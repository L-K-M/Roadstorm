extends Node
## Headless Jolt acceptance checks for the J24 static-world motion interface.

const ProbeScript = preload("res://tools/race_backend_lab/motion_query_probe.gd")
const DT := 1.0 / 60.0

var failures := 0
var checks := 0
var case_id := ""
var fail_case := ""
var current_world: Node3D

func _ready() -> void:
	# Newly constructed static bodies enter Jolt's broad phase on a physics tick.
	await get_tree().physics_frame
	await get_tree().physics_frame
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--fail-case="):
			fail_case = argument.trim_prefix("--fail-case=")
	await run_case("straight", func(): straight_case(false))
	await run_case("oblique", func(): straight_case(true))
	await run_case("independent_begin_plan_commit", independent_case)
	await run_case("static_only", static_only_case)
	await run_case("bounded_refusal", bounded_case)
	await run_case("resolver_probe", resolver_case)
	await run_case("stale_and_duplicate", stale_case)
	print("SLICE_SUMMARY " + JSON.stringify({
		"slice": "j24-static-world-motion", "cases": 7, "checks": checks,
		"failed": failures, "pass": failures == 0,
	}))
	get_tree().quit(1 if failures > 0 else 0)

func run_case(id: String, action: Callable) -> void:
	case_id = id
	var before := failures
	action.call()
	if is_instance_valid(current_world):
		current_world.queue_free()
		await get_tree().physics_frame
		await get_tree().physics_frame
	print("MOTION_CASE " + JSON.stringify({"id": id, "failed": failures - before}))

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("MOTION_FAIL [%s] %s" % [case_id, message])
	if fail_case == case_id and not message.begins_with("deliberate failure control"):
		check(false, "deliberate failure control: " + message)

func make_world(oblique: bool, racer: bool = false) -> Node3D:
	var world := Node3D.new()
	current_world = world
	get_tree().root.add_child(world)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 3.0, 10.0)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(3.0, 0.0, 0.0)
	if oblique:
		wall.rotation.y = deg_to_rad(30.0)
	world.add_child(wall)
	if racer:
		var other := StaticBody3D.new()
		other.collision_layer = 2
		other.collision_mask = 0
		var other_shape := CollisionShape3D.new()
		var other_box := BoxShape3D.new()
		other_box.size = Vector3(1.0, 2.0, 2.0)
		other_shape.shape = other_box
		other.add_child(other_shape)
		other.position = Vector3(1.0, 0.0, 0.0)
		world.add_child(other)
	return world

func make_body(world: Node3D) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 3
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.8, 1.0, 3.8)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3.ZERO
	world.add_child(body)
	return body

func make_config() -> RaceWorldPhysics.Config:
	var config := RaceWorldPhysics.Config.new()
	config.static_collision_mask = 1
	return config

func straight_case(oblique: bool) -> void:
	var world := make_world(oblique)
	var body := make_body(world)
	var start := body.global_transform
	var proposed := Transform3D(start.basis, Vector3(3.5, 0.0, -1.0 if oblique else 0.0))
	var session := RaceWorldPhysics.Session.new(body, body.get_child(0).shape, make_config())
	var plan := session.plan(proposed)
	check(session.status == RaceWorldPhysics.Status.PLANNED, "plan accepted")
	check(body.global_transform.is_equal_approx(start), "planning did not move body")
	check(plan.substeps > 1 and plan.substeps <= 16, "bounded piecewise plan")
	check(plan.contact and plan.has_wall_contact, "wall contact reported")
	check(plan.wall_contact_point.is_finite(), "finite wall point")
	check(plan.wall_contact_normal.is_normalized(), "unit wall normal")
	check(absf(plan.wall_contact_point.x) <= 3.0, "wall point on wall bounds")
	var wall_point_local: Vector3 = world.get_child(0).to_local(plan.wall_contact_point)
	check(absf(wall_point_local.x) <= 0.501 and absf(wall_point_local.z) <= 5.001, "witness bounded to wall shape")
	if oblique:
		var expected_normal: Vector3 = -world.get_child(0).global_basis.x.normalized()
		check(plan.wall_contact_normal.distance_to(expected_normal) <= 1e-5, "oblique witness matches wall normal")
	check(absf(plan.accepted_transform.origin.x) < 2.5, "no tunnel through wall")
	check(plan.remainder_m > 0.0, "blocked remainder retained")
	var commit := session.commit()
	check(commit.status == RaceWorldPhysics.Status.COMMITTED, "commit accepted")
	check(body.collision_mask == 3, "body collision mask restored")
	check(body.global_transform.is_equal_approx(commit.committed_transform), "committed pose published")
	check(commit.substeps == plan.substeps, "one commit per planned segment")
	check(commit.prediction_commit_discrepancy_m <= 1e-3, "prediction matches commit")
	check(commit.prediction_commit_difference_m.length() <= 1e-6, "commit reports zero travel difference")
	check(commit.remainder_m > 0.0, "commit remainder reported")
	print("MOTION_METRIC " + JSON.stringify({
		"case": case_id, "substeps": plan.substeps,
		"accepted_m": _vec(commit.accepted_motion_m),
		"remainder_m": commit.remainder_m,
		"point": _vec(commit.wall_contact_point),
		"normal": _vec(commit.wall_contact_normal),
		"discrepancy_m": commit.prediction_commit_discrepancy_m,
	}))

func independent_case() -> void:
	var world := make_world(false)
	var body := make_body(world)
	var begin_only := RaceWorldPhysics.Session.new(body, body.get_child(0).shape, make_config())
	check(begin_only.status == RaceWorldPhysics.Status.IDLE, "begin is independent")
	check(body.global_transform.origin.is_equal_approx(Vector3.ZERO), "begin did not move body")
	var planned := RaceWorldPhysics.Session.new(body, body.get_child(0).shape, make_config())
	planned.plan(Transform3D(Basis.IDENTITY, Vector3(1.0, 0.0, 0.0)))
	check(body.global_transform.origin.is_equal_approx(Vector3.ZERO), "second plan did not move body")
	var commit := begin_only.commit()
	check(commit.status == RaceWorldPhysics.Status.REFUSED_STALE_PLAN, "commit cannot precede plan")
	var done := planned.commit()
	check(done.status == RaceWorldPhysics.Status.COMMITTED, "explicit commit succeeds")

func static_only_case() -> void:
	var world := make_world(false, true)
	var body := make_body(world)
	var session := RaceWorldPhysics.Session.new(body, body.get_child(0).shape, make_config())
	var plan := session.plan(Transform3D(Basis.IDENTITY, Vector3(1.5, 0.0, 0.0)))
	check(plan.status == RaceWorldPhysics.Status.PLANNED, "racer-inclusive body mask does not leak")
	check(not plan.contact, "racer probe excluded from static world query")
	check(plan.accepted_motion_m.is_equal_approx(Vector3(1.5, 0.0, 0.0)), "full racer-probe path accepted")
	var commit := session.commit()
	check(commit.status == RaceWorldPhysics.Status.COMMITTED and not commit.contact, "commit remains static-only")

func bounded_case() -> void:
	var world := make_world(false)
	var body := make_body(world)
	var start := body.global_transform
	var session := RaceWorldPhysics.Session.new(body, body.get_child(0).shape, make_config())
	var plan := session.plan(Transform3D(Basis.IDENTITY, Vector3(100.0, 0.0, 0.0)))
	check(plan.status == RaceWorldPhysics.Status.REFUSED_MOTION_BOUND, "over-envelope proposal refused")
	check(plan.segments.is_empty(), "refused plan queries no segments")
	check(body.global_transform.is_equal_approx(start), "refusal leaves pose untouched")
	check(plan.remainder_m == 100.0, "refusal reports full remainder")
	var small := make_config()
	small.max_substeps = 1
	var bounded := RaceWorldPhysics.Session.new(body, body.get_child(0).shape, small)
	var truncated := bounded.plan(Transform3D(Basis.IDENTITY, Vector3(1.0, 0.0, 0.0)))
	check(truncated.status == RaceWorldPhysics.Status.REFUSED_MOTION_BOUND, "substep remainder not silently dropped")

func resolver_case() -> void:
	var world := make_world(false)
	var body := make_body(world)
	var session := RaceWorldPhysics.Session.new(body, body.get_child(0).shape, make_config())
	var probe = ProbeScript.new()
	probe.session = session
	var hit := probe.cast_hull("car", Vector3(1.8, 1.0, 3.8), body.global_transform, Vector3(3.5, 0.0, 0.0))
	check(hit.is_hit() and hit.fraction > 0.0 and hit.fraction < 1.0, "typed resolver probe hits wall")
	check(hit.normal_world.is_normalized(), "typed resolver probe reports normal")
	check(body.global_transform.origin.is_equal_approx(Vector3.ZERO), "resolver query does not move body")
	var second := probe.cast_hull("car", Vector3(1.8, 1.0, 3.8), body.global_transform, Vector3(1.0, 0.0, 0.0))
	check(not second.is_hit(), "resolver probe is reusable and nonmutating")
	var translated := probe.cast_hull(
		"car", Vector3(1.8, 1.0, 3.8),
		Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -3.0)), Vector3(1.0, 0.0, 0.0)
	)
	check(not translated.is_hit(), "resolver query plans from explicit origin")
	var impossible := probe.cast_hull("car", Vector3(1.8, 1.0, 3.8), body.global_transform, Vector3(100.0, 0.0, 0.0))
	check(impossible == null, "over-bound resolver query is a fault, not an empty world")

func stale_case() -> void:
	var world := make_world(false)
	var body := make_body(world)
	var session := RaceWorldPhysics.Session.new(body, body.get_child(0).shape, make_config())
	session.plan(Transform3D(Basis.IDENTITY, Vector3(1.0, 0.0, 0.0)))
	body.position.x = 0.1
	var stale := session.commit()
	check(stale.status == RaceWorldPhysics.Status.REFUSED_STALE_PLAN, "externally moved body refused")
	var fresh := RaceWorldPhysics.Session.new(body, body.get_child(0).shape, make_config())
	fresh.plan(Transform3D(Basis.IDENTITY, Vector3(0.5, 0.0, 0.0)))
	check(fresh.commit().status == RaceWorldPhysics.Status.COMMITTED, "fresh commit succeeds")
	check(fresh.commit().status == RaceWorldPhysics.Status.REFUSED_STALE_PLAN, "duplicate commit refused")

func _vec(value: Vector3) -> Array:
	return [value.x, value.y, value.z]
