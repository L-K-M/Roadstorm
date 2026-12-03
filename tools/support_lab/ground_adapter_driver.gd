extends Node

## J27 controlled adapter support cases. Real Jolt worlds, pinned 60 Hz calls.

const Adapter = preload("res://src/simulation/motor_body_adapter.gd")

const Checks = preload("res://tools/body_lab/body_lab_checks.gd")

const DT := 1.0 / 60.0

const TOLERANCE_M := 0.03

var checks := Checks.new()

var failures: Array[String] = []

var requested := "all"

var results: Array[Dictionary] = []



func _ready() -> void:

	process_mode = Node.PROCESS_MODE_ALWAYS

	for arg in OS.get_cmdline_args():

		if arg.begins_with("--case="):

			requested = arg.trim_prefix("--case=")

	call_deferred("_run")



func _check(ok: bool, message: String) -> void:

	if not ok:

		failures.append(message)



func _context() -> MotorBodyAdapter.SupportContext:

	var c := MotorBodyAdapter.SupportContext.new()

	c.support_config = GroundSupportProbe.Config.new()

	c.support_config.hit_from_inside_origin = true

	c.landing_recovery_max_ticks = 60

	return c



func _slab(parent: Node3D, slab_name: String, normal: Vector3, center: Vector3, size := Vector3(100, 1, 100)) -> StaticBody3D:

	var body := StaticBody3D.new()

	body.name = slab_name

	var shape_node := CollisionShape3D.new()

	var shape := BoxShape3D.new()

	shape.size = size

	shape_node.shape = shape

	body.add_child(shape_node)

	var up := normal.normalized()

	var right := Vector3.RIGHT - up * Vector3.RIGHT.dot(up)

	right = right.normalized()

	body.transform = Transform3D(Basis(right, up, right.cross(up)), center - up * size.y * 0.5)

	parent.add_child(body)

	return body



func _stage(normal := Vector3.UP, slope := false) -> Dictionary:

	var root := Node3D.new()

	add_child(root)

	var config := checks.make_config()

	var hull := BoxShape3D.new()

	hull.size = config.hull_size_m

	var body := CharacterBody3D.new()

	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING

	body.collision_layer = 1

	body.collision_mask = 1

	var shape_node := CollisionShape3D.new()

	shape_node.shape = hull

	body.add_child(shape_node)

	root.add_child(body)

	var up := normal.normalized()

	if slope:

		_slab(root, "Bank", up, Vector3.ZERO)

	else:

		_slab(root, "Floor", up, Vector3.ZERO)

	var state := checks.make_state(Vector2.ZERO, Vector2(8.0, 0.0) if slope else Vector2(0.0, 8.0), PI * 0.5 if slope else 0.0, true)

	var origin := up * (0.5 if slope else 0.9)

	body.global_transform = Transform3D(Adapter.basis_from_support_heading(state.heading_rad, up), origin)

	return {"root": root, "body": body, "config": config, "hull": hull, "state": state, "normal": up}



func _tick(world: Dictionary, context: MotorBodyAdapter.SupportContext, ticks: int, throttle := 0.0) -> Array:

	var outcomes: Array = []

	for index in range(8):

		await get_tree().physics_frame

	for index in range(ticks):

		await get_tree().physics_frame

		world.state.grounded = not (context != null and context.intended_airtime)

		var r := Adapter.step(world.body, world.hull, world.state, checks.make_throttle_command(throttle), checks.make_tuning(), world.config, DT, 0.0, 1.0, 0.0, context)

		outcomes.append(r)

		if r.status == Adapter.Status.COMMITTED:

			world.state = r.committed_state

	return outcomes



func _finite_world(world: Dictionary, outcomes: Array, name: String) -> void:

	for r in outcomes:

		_check(is_finite(r.accepted_motion_m.x) and is_finite(r.accepted_motion_m.y) and is_finite(r.accepted_motion_m.z), name + ": nonfinite motion")

		_check(r.committed_state == null or r.committed_state.is_finite(), name + ": nonfinite committed state")

		_check(is_finite(world.body.global_transform.origin.x) and is_finite(world.body.global_transform.origin.y) and is_finite(world.body.global_transform.origin.z), name + ": nonfinite pose")

		_check(absf(world.body.global_transform.basis.determinant() - 1.0) < 1e-5, name + ": degenerate basis")



func _flat() -> void:

	var w := _stage()

	var outcomes := await _tick(w, _context(), 120)

	_finite_world(w, outcomes, "flat")

	_check(outcomes[-1].grounded, "flat: not grounded")

	_check(absf(w.body.global_transform.origin.y - 0.5) <= TOLERANCE_M, "flat: support height")

	_check(outcomes[-1].support_probe.queries_used == 5, "flat: not five probes")



func _bank(sign: float) -> void:

	var up := Vector3(-sin(deg_to_rad(12.0 * sign)), cos(deg_to_rad(12.0)), 0.0)

	var w := _stage(up, true)

	var outcomes := await _tick(w, _context(), 120, 0.25)

	_finite_world(w, outcomes, "bank")

	_check(outcomes[-1].grounded, "bank: not grounded")

	_check(outcomes[-1].support_normal.dot(up) > 0.999, "bank: wrong support plane")

	_check(w.body.global_transform.origin.dot(up) >= 0.5 - TOLERANCE_M, "bank: penetration")

	_check(absf(w.body.global_transform.origin.dot(up)) > 0.49, "bank: no climb")



func _air() -> void:

	var w := _stage()

	var c := _context()

	c.intended_airtime = true

	c.air_velocity_world_m_s = Vector3(0.0, 6.0, 0.0)

	var air: Array = []

	for index in range(15):

		var next := await _tick(w, c, 1)

		air.append(next[0])

		c.air_velocity_world_m_s = next[0].air_velocity_world_m_s

	for r in air:

		_check(not r.grounded, "air: grounded during intended air")

		_check(not r.landed_this_tick or r.support_probe.grounded, "air: landing without witness")

	_finite_world(w, air, "air")

	var peak: float = air[-1].air_velocity_world_m_s.y

	var landing: Array = []

	for index in range(120):

		c.intended_airtime = false

		var r := await _tick(w, c, 1)

		c.air_velocity_world_m_s = r[0].air_velocity_world_m_s

		landing.append(r[0])

		if r[0].grounded:

			break

	_check(not landing.is_empty() and landing[-1].grounded, "air: did not land")

	_check(landing.size() <= c.landing_recovery_max_ticks, "air: landing exceeded bound")

	_check(peak < 6.0, "air: gravity not applied")

	_check(w.body.global_transform.origin.y >= 0.5 - TOLERANCE_M, "air: landing penetration")



func _crest() -> void:

	var w := _stage()

	var ramp_up := Vector3(0.0, cos(deg_to_rad(12.0)), sin(deg_to_rad(12.0)))

	_slab(w.root, "CrestRamp", ramp_up, Vector3(0.0, 0.0, -4.0), Vector3(20.0, 1.0, 8.0))

	var c := _context()

	var road := await _tick(w, c, 45, 0.25)

	_check(road[-1].grounded, "crest: ramp support lost")

	c.intended_airtime = true

	var air: Array = []

	for index in range(12):

		var next := await _tick(w, c, 1)

		air.append(next[0])

		c.air_velocity_world_m_s = next[0].air_velocity_world_m_s

	for r in air:

		_check(not r.grounded, "crest: grounded after takeoff")

	var landed := false

	for index in range(60):

		c.intended_airtime = false

		var next := await _tick(w, c, 1)

		c.air_velocity_world_m_s = next[0].air_velocity_world_m_s

		if next[0].grounded:

			landed = true

			break

	_check(landed, "crest: no bounded landing")

	_finite_world(w, road + air, "crest")

	_check(w.body.global_transform.origin.y >= 0.5 - TOLERANCE_M, "crest: landing penetration")



func _penetration() -> void:

	var w := _stage()

	w.body.global_transform.origin.y = 0.44

	var r := await _tick(w, _context(), 10)

	_check(w.body.global_transform.origin.y >= 0.5 - TOLERANCE_M, "penetration: bounded recovery failed")

	_check(r[-1].grounded, "penetration: recovery did not ground")

	_check((r[-1].support_correction_m as Vector3).length() <= 0.150001, "penetration: correction unbounded")



func _invalid() -> void:

	var w := _stage()

	var c := _context()

	c.air_velocity_world_m_s = Vector3(INF, 0.0, 0.0)

	var before: Transform3D = w.body.global_transform

	var r := Adapter.step(w.body, w.hull, w.state, checks.make_idle_command(), checks.make_tuning(), w.config, DT, 0.0, 1.0, 0.0, c)

	_check(r.status == Adapter.Status.REJECTED_INVALID_INPUT, "invalid: nonfinite context accepted")

	_check(w.body.global_transform == before, "invalid: body moved on refusal")

	c = _context()

	c.intended_airtime = true

	c.air_velocity_world_m_s = Vector3(0.0, -1000.0, 0.0)

	var air := await _tick(w, c, 5)

	_check(air[-1].air_velocity_world_m_s.y >= -w.config.support_max_fall_speed_m_s, "invalid: fall speed unbounded")



func _recovery() -> void:

	var w := _stage()

	w.root.get_node("Floor").queue_free()

	await get_tree().physics_frame

	await get_tree().physics_frame

	var c := _context()

	c.landing_recovery_max_ticks = 2

	var outcomes: Array = []

	for index in range(4):

		outcomes.append((await _tick(w, c, 1))[0])

		c.recovery_ticks_used = outcomes[-1].support_recovery_ticks

		if outcomes[-1].status == Adapter.Status.REFUSED_SUPPORT_RECOVERY:

			break

	_check(outcomes[-1].status == Adapter.Status.REFUSED_SUPPORT_RECOVERY, "recovery: no bounded refusal")

	_check(outcomes[-1].support_recovery_ticks <= 2, "recovery: exceeded budget")

	_finite_world(w, outcomes, "recovery")



func _legacy() -> void:

	var w := _stage()

	var outcomes := await _tick(w, null, 30, 0.5)

	# Frozen bfcf49f flat-support expectation, recorded without a context.

	_check(absf(w.state.position_m.y - 4.393735) < 1e-5, "legacy: frozen position changed")

	_check(absf(w.body.global_transform.origin.y - 0.9) < 1e-6, "legacy: frozen height changed")

	_check(not outcomes[-1].support_enabled, "legacy: support enabled by default")



func _run() -> void:

	var names := ["flat_grounding", "bank_positive", "bank_negative", "air_landing", "crest", "penetration", "finiteness", "bounded_recovery", "legacy_default"]

	for name in names:

		if requested != "all" and requested != name:

			continue

		failures.clear()

		match name:

			"flat_grounding": await _flat()

			"bank_positive": await _bank(1.0)

			"bank_negative": await _bank(-1.0)

			"air_landing": await _air()

			"crest": await _crest()

			"penetration": await _penetration()

			"finiteness": await _invalid()

			"bounded_recovery": await _recovery()

			"legacy_default": await _legacy()

		results.append({"case": name, "pass": failures.is_empty(), "failures": failures.duplicate()})

		print("SLICE_RESULT " + JSON.stringify(results[-1]))

		for child in get_children():

			child.free()

	var passed := not results.is_empty()

	for result in results:

		passed = passed and result.pass

	print("SLICE_SUMMARY " + JSON.stringify({"pass": passed, "cases": results.size(), "failures": results}))

	get_tree().quit(0 if passed else 1)
