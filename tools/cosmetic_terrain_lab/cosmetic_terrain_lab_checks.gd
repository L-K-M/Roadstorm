class_name CosmeticTerrainLabChecks
extends RefCounted

const Support := preload("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd")
const Controller := preload("res://src/presentation/cosmetic_damage_controller.gd")
const Sampler := preload("res://src/presentation/jolt_cosmetic_surface_sampler.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const FRONT := 0

var _checks := 0
var _failed := 0
var _cases := 0


func run_all() -> Dictionary:
	_check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "terrain lab explicitly selects Jolt Physics")
	await _case_flat_compatibility()
	await _case_elevated_surface()
	await _case_tilted_asymmetric_first_landing()
	await _case_inverted_first_landing()
	await _case_banked_surface()
	await _case_repeated_bank_orientation()
	await _case_bank_plane_friction()
	await _case_banked_spark_sliding()
	await _case_exact_surface_consecutive_contacts()
	await _case_overpass_support_change()
	await _case_missing_ground()
	await _case_animated_refusal()
	await _case_budget_exhaustion()
	await _case_pause_and_expiry()
	await _case_non_finite_inputs()
	return {"pass": _failed == 0, "cases": _cases, "checks": _checks, "checks_failed": _failed}


func _case_flat_compatibility() -> void:
	_cases += 1
	var fixture := _fixture(null)
	var controller: Controller = fixture["controller"]
	controller.set_ground_y(4.0)
	_detach(controller, fixture, Vector3(2.0, 0.0, 0.0))
	for _tick in range(45):
		await _physics_tick()
		controller.advance_visuals(1.0 / 60.0)
	var record: Dictionary = controller.snapshot()["debris"][0]
	_check(not controller.terrain_aware_enabled(), "flat is default without sampler")
	_check(record["global_transform"]["origin"][1] >= 4.0, "flat legacy ground still supports debris")
	_check(int(controller.snapshot()["terrain_queries"]) == 0, "flat mode performs no terrain queries")
	_fixture_free(fixture)


func _case_elevated_surface() -> void:
	_cases += 1
	var fixture := _fixture(null)
	_box(fixture, "Road", Vector3(20, 1, 8), Vector3(0, 3.5, 0))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3(2.0, 0.0, 0.0))
	for _tick in range(45):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
	var record: Dictionary = controller.snapshot()["debris"][0]
	_check(record["support_state"] == "grounded", "elevated road supports debris")
	_check(float(record["global_transform"]["origin"][1]) > 3.9, "debris rests above zero on elevated road")
	_check((Vector3(record["support_normal"][0], record["support_normal"][1], record["support_normal"][2]) - Vector3.UP).length() < 0.001, "flat static road has up normal")
	_check(controller.find_children("*", "PhysicsBody3D", true, false).is_empty(), "terrain debris creates no physics bodies")
	_fixture_free(fixture)


func _case_tilted_asymmetric_first_landing() -> void:
	_cases += 1
	var fixture := _fixture(null)
	_box(fixture, "Road", Vector3(30, 1, 20), Vector3(0, 3.5, 0))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	var wing_car := Support.configure_car(controller, fixture["world"], "wing-car", "car.slidewinder", "slidewinder", 0, Vector3(0, 8.0, 0))
	_check(bool(wing_car.get("ok", false)), "asymmetric wing fixture car configured")
	var wing_point := Support.part_local_point(Support.part_record("car.slidewinder", "rear_wing"))
	var wing_event := Support.make_event("tilted-wing", "wing-car", 1, 5.0, wing_point, Impact.ContactRegion.REAR, "wing-contact", "", Vector3(0, -2.0, 0), wing_car["root"])
	controller.consume_committed_event(wing_event)
	var node := _debris_node(controller)
	var bounds := node.get_aabb()
	_check(bounds.size.x > bounds.size.y * 5.0 and bounds.size.z > bounds.size.y * 2.0, "fixture fragment is a thin asymmetric wing with nonuniform bounds")
	# Control the airborne orientation so the first contact tests the alignment
	# offset, not a later tumble. The production spin path is covered elsewhere.
	controller._debris[0].angular_velocity = Vector3.ZERO
	node.global_basis = Basis.from_euler(Vector3(deg_to_rad(35.0), deg_to_rad(25.0), deg_to_rad(15.0)))
	node.global_position = Vector3(0, 8.0, 0)
	var first_hit_tick := -1
	var landing_gap := INF
	for _tick in range(120):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
		var record: Dictionary = controller.snapshot()["debris"][0]
		if record["support_state"] == "grounded":
			first_hit_tick = _tick
			var normal := _snapshot_vector(record["support_normal"])
			var surface_projection := _snapshot_vector(record["last_ground_position"]).dot(normal)
			landing_gap = _lowest_support_projection(node, normal) - surface_projection
			break
	_check(first_hit_tick >= 0, "tilted asymmetric fragment reaches first real-Jolt landing")
	print("FIRST_LANDING_MEASUREMENT ", JSON.stringify({"first_hit_tick": first_hit_tick, "lowest_corner_gap_m": landing_gap}))
	_check(is_finite(landing_gap) and absf(landing_gap) < 0.002, "first landing lowest transformed AABB corner meets surface without embedding or floating (gap %.6f m)" % landing_gap)
	_fixture_free(fixture)


func _case_inverted_first_landing() -> void:
	_cases += 1
	var fixture := _fixture(null)
	_box(fixture, "Road", Vector3(30, 1, 20), Vector3(0, 3.5, 0))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3.ZERO)
	var node := _debris_node(controller)
	if node == null or controller._debris.is_empty():
		_check(false, "inverted landing fixture spawned debris")
		_fixture_free(fixture)
		return
	controller._debris[0].angular_velocity = Vector3.ZERO
	node.global_basis = Basis.from_euler(Vector3(PI, 0, 0))
	node.global_position = Vector3(0, 8.0, 0)
	var grounded := false
	for _tick in range(120):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
		var record: Dictionary = controller.snapshot()["debris"][0]
		if record["support_state"] == "grounded":
			grounded = true
			break
	_check(grounded, "inverted fragment reaches static support")
	_check(node.global_basis.is_finite() and node.global_basis.y.normalized().dot(Vector3.UP) > 0.999, "inverted fragment aligns to support without a non-finite basis")
	_fixture_free(fixture)


func _case_banked_surface() -> void:
	_cases += 1
	var fixture := _fixture(null)
	var angle := deg_to_rad(20.0)
	_box(fixture, "Bank", Vector3(20, 1, 8), Vector3(0, 3.5, 0), Vector3(0, 0, angle))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3(2.0, 0.0, 0.0))
	for _tick in range(45):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
	var record: Dictionary = controller.snapshot()["debris"][0]
	var normal := Vector3(record["support_normal"][0], record["support_normal"][1], record["support_normal"][2])
	_check(record["support_state"] == "grounded", "banked road supports debris")
	_check(absf(normal.x + sin(angle)) < 0.01 and absf(normal.y - cos(angle)) < 0.01, "bank normal matches real collider")
	var velocity := Vector3(record["velocity_m_s"][0], record["velocity_m_s"][1], record["velocity_m_s"][2])
	_check(velocity.dot(normal) >= -0.2, "banked contact removes inward normal velocity")
	_fixture_free(fixture)


func _case_repeated_bank_orientation() -> void:
	_cases += 1
	var fixture := _fixture(null)
	var angle := deg_to_rad(20.0)
	_box(fixture, "Bank", Vector3(30, 1, 12), Vector3(0, 3.5, 0), Vector3(0, 0, angle))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3(0.5, 0, 0))
	for _tick in range(40):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
	var initial: Dictionary = controller.snapshot()["debris"][0]
	var initial_up := _basis_up(initial["global_transform"]["basis"])
	var max_drift := 0.0
	var airborne_ticks := 0
	for _tick in range(30):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
		var record: Dictionary = controller.snapshot()["debris"][0]
		max_drift = maxf(max_drift, _basis_up(record["global_transform"]["basis"]).angle_to(initial_up))
		if record["support_state"] != "grounded":
			airborne_ticks += 1
	_check(max_drift < 0.001, "repeated same-slope contacts do not compound visual tilt")
	_check(airborne_ticks == 0, "repeated same-slope contacts stay grounded every tick")
	_check(initial_up.angle_to(Vector3(-sin(angle), cos(angle), 0)) < 0.001, "initial bank orientation matches support normal")
	_fixture_free(fixture)


func _case_bank_plane_friction() -> void:
	_cases += 1
	var fixture := _fixture(null)
	var angle := deg_to_rad(20.0)
	_box(fixture, "Bank", Vector3(30, 1, 12), Vector3(0, 3.5, 0), Vector3(0, 0, angle))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	# Start tangent to the bank, uphill. Gravity adds a known tangential component.
	var tangent := Vector3(cos(angle), sin(angle), 0)
	_detach(controller, fixture, tangent * 4.0)
	var normal := Vector3(-sin(angle), cos(angle), 0)
	var previous := tangent * 4.0
	var mismatches := 0
	for _tick in range(40):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
		var record: Dictionary = controller.snapshot()["debris"][0]
		var velocity := _snapshot_vector(record["velocity_m_s"])
		var expected := previous + Vector3(0, -9.81 / 60.0, 0)
		if record["support_state"] == "grounded":
			var normal_speed := expected.dot(normal)
			if normal_speed < 0.0:
				expected -= normal * normal_speed * 1.22
			if absf(expected.dot(normal)) < 0.5:
				expected -= normal * expected.dot(normal)
			var normal_component := expected.dot(normal)
			var tangent_velocity := expected - normal * normal_component
			expected = tangent_velocity * pow(0.28, 1.0 / 60.0) + normal * normal_component
		if velocity.distance_to(expected) > 0.001:
			mismatches += 1
		previous = expected
	_check(mismatches == 0, "bank response damps only the support-plane tangent component")
	_fixture_free(fixture)


func _case_banked_spark_sliding() -> void:
	_cases += 1
	var fixture := _fixture(null)
	var angle := deg_to_rad(20.0)
	_box(fixture, "SparkBank", Vector3(20, 1, 8), Vector3(0, 3.5, 0), Vector3(0, 0, angle))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3(2.0, 0.0, 0.0))
	for _tick in range(45):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
	_check(controller._debris[0].grounded, "banked spark fixture rests on real support")
	# A world-horizontal velocity on the bank has an upward tangent component.
	controller._debris[0].velocity = Vector3(8.0, 0.0, 0.0)
	controller._debris[0].angular_velocity = Vector3.ZERO
	_mark_sparks_visible(controller)
	var sources: Array = controller._sliding_spark_sources()
	await _physics_tick()
	controller.advance_physics_visuals(1.0 / 60.0)
	for _tick in range(2):
		_mark_sparks_visible(controller)
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
	var normal := _snapshot_vector(controller.snapshot()["debris"][0]["support_normal"])
	var velocity := _snapshot_vector(controller.snapshot()["debris"][0]["velocity_m_s"])
	_check(velocity.y > 0.1, "banked debris has upward slope velocity before spark sourcing")
	var expected_velocity := Vector3(8.0, 0.0, 0.0)
	_check(sources.size() == 1, "grounded banked slider supplies one spark source")
	if sources.size() == 1:
		var source: Dictionary = sources[0]
		var source_normal: Vector3 = source.get("support_normal", Vector3.ZERO)
		var direction: Vector3 = source["slide_direction"]
		var tangent_velocity := expected_velocity - normal * expected_velocity.dot(normal)
		var expected := tangent_velocity.normalized()
		_check(source_normal.distance_to(normal) < 0.000001, "spark source carries the grounded support normal")
		_check(direction.distance_to(expected) < 0.000001, "spark source preserves the full slope-tangent direction")
		_check(direction.y > 0.1, "spark source retains the upward slope component")
		_check(absf(float(source["slide_speed_m_s"]) - tangent_velocity.length()) < 0.000001, "spark speed is the full projected slope speed, including its vertical component")
		_check(absf(direction.dot(normal)) < 0.000001, "spark direction is tangent to the support plane")
	var spark_count := int(controller.spark_snapshot()["spark_serial_total"])
	_check(spark_count > 0, "banked support with slope velocity emits sparks")
	print("BANKED_SPARK_MEASUREMENT ", JSON.stringify({"normal": [normal.x, normal.y, normal.z], "velocity": [velocity.x, velocity.y, velocity.z], "spark_serial_total": spark_count}))
	_fixture_free(fixture)


func _mark_sparks_visible(controller: Controller) -> void:
	var batch := {}
	for debris in controller.snapshot()["debris"]:
		batch[int(debris["serial"])] = [true]
	var accepted := controller.update_debris_visibility(1, batch)
	_check(accepted, "banked spark fixture visibility accepted")


func _case_exact_surface_consecutive_contacts() -> void:
	_cases += 1
	var fixture := _fixture(null)
	_box(fixture, "Road", Vector3(30, 1, 12), Vector3(0, 3.5, 0))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3.ZERO)
	for _tick in range(40):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
	var node := _debris_node(controller)
	var record: Dictionary = controller.snapshot()["debris"][0]
	var normal := _snapshot_vector(record["support_normal"])
	var bounds := node.get_aabb()
	var lowest := INF
	for corner in range(8):
		var point := bounds.position + Vector3(
			bounds.size.x if corner & 1 else 0.0,
			bounds.size.y if corner & 2 else 0.0,
			bounds.size.z if corner & 4 else 0.0)
		lowest = minf(lowest, (node.global_basis * point).dot(normal))
	node.global_position = _snapshot_vector(record["last_ground_position"]) - normal * lowest
	var airborne_ticks := 0
	for _tick in range(20):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
		if controller.snapshot()["debris"][0]["support_state"] != "grounded":
			airborne_ticks += 1
	_check(airborne_ticks == 0, "ray beginning on support stays grounded for 20 consecutive frames")
	_fixture_free(fixture)


func _case_overpass_support_change() -> void:
	_cases += 1
	var fixture := _fixture(null)
	_box(fixture, "Upper", Vector3(6, 0.5, 6), Vector3(0, 4, 0))
	_box(fixture, "Lower", Vector3(20, 0.5, 6), Vector3(0, 1, 0))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3(5.0, 0.0, 0.0))
	var upper_id := int(fixture["world"].find_child("Upper", true, false).get_instance_id())
	var lower_id := int(fixture["world"].find_child("Lower", true, false).get_instance_id())
	var saw_upper := false
	for _tick in range(150):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
		var record: Dictionary = controller.snapshot()["debris"][0]
		if int(record["support_collider_id"]) == upper_id:
			saw_upper = true
		if saw_upper and int(record["support_collider_id"]) == lower_id:
			break
	_check(saw_upper, "debris initially supports on upper deck")
	_check(int(controller.snapshot()["debris"][0]["support_collider_id"]) == lower_id, "debris transfers to lower road after overpass edge")
	_check(float(controller.snapshot()["debris"][0]["last_ground_position"][1]) < 1.5, "overpass support point is on lower deck")
	_fixture_free(fixture)


func _case_missing_ground() -> void:
	_cases += 1
	var fixture := _fixture(null)
	var controller: Controller = fixture["controller"]
	controller.set_ground_y(-100.0)
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3.ZERO)
	for _tick in range(30):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
	var record: Dictionary = controller.snapshot()["debris"][0]
	_check(record["support_state"] == "airborne", "missing ground reports airborne rather than floor")
	_check(record["support_reason"] == "no_hit", "missing ground retains sampler no-hit reason")
	_check(float(record["global_transform"]["origin"][1]) < 4.0, "missing ground never clamps to configured flat height")
	_check(int(controller.snapshot()["terrain_no_hits"]) > 0, "no-hit count is explicit")
	_fixture_free(fixture)


func _case_animated_refusal() -> void:
	_cases += 1
	var fixture := _fixture(null)
	var body := AnimatableBody3D.new()
	body.name = "Animated"
	body.collision_layer = 1
	body.collision_mask = 1
	body.position = Vector3(0, 3.5, 0)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 1, 8)
	shape.shape = box
	body.add_child(shape)
	fixture["world"].add_child(body)
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3.ZERO)
	for _tick in range(30):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
	var record: Dictionary = controller.snapshot()["debris"][0]
	_check(record["support_state"] == "refused", "animatable support is refused")
	_check(record["support_reason"] == "animatable_collider", "animatable refusal reason is retained")
	_check(not record["grounded"], "animatable collider never grounds debris")
	_fixture_free(fixture)


func _case_budget_exhaustion() -> void:
	_cases += 1
	var fixture := _fixture(null)
	_box(fixture, "Road", Vector3(20, 1, 20), Vector3(0, 3.5, 0))
	var controller: Controller = fixture["controller"]
	var sampler := _sampler(fixture, 1)
	controller.set_terrain_aware_sampler(sampler)
	_detach(controller, fixture, Vector3.ZERO)
	var second := Support.configure_car(controller, fixture["world"], "car-b", "car.balanced_starter", "comet", 0, Vector3(1, 4.5, 0))
	_check(bool(second.get("ok", false)), "second terrain fixture car configured")
	fixture["second"] = second
	_detach(controller, fixture, Vector3.ZERO, "car-b")
	var refused_serial := -1
	var frozen_position := Vector3.ZERO
	for _tick in range(12):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
		var current := controller.snapshot()
		for candidate in current["debris"]:
			if candidate["support_reason"] == "query_budget_exhausted":
				refused_serial = int(candidate["serial"])
				frozen_position = _snapshot_vector(candidate["global_transform"]["origin"])
	var snapshot := controller.snapshot()
	var refused := 0
	for record in snapshot["debris"]:
		if record["support_state"] == "refused" and record["support_reason"] == "query_budget_exhausted":
			refused += 1
			_check(record["velocity_m_s"] == [0.0, 0.0, 0.0], "budget refusal does not accumulate gravity")
	_check(refused == 1, "second query explicitly reports budget exhaustion")
	_check(sampler.query_count() == 12, "shared sampler enforces one-query physics budget")
	controller.set_terrain_aware_sampler(_sampler(fixture, 24))
	await _physics_tick()
	controller.advance_physics_visuals(1.0 / 60.0)
	var resumed := false
	for candidate in controller.snapshot()["debris"]:
		if int(candidate["serial"]) == refused_serial:
			resumed = true
			_check(_snapshot_vector(candidate["global_transform"]["origin"]).distance_to(frozen_position) < 0.01, "released budget refusal has no accumulated-gravity jump")
	_check(resumed, "budget-refused piece remains available after refusal")
	_fixture_free(fixture)


func _case_pause_and_expiry() -> void:
	_cases += 1
	var fixture := _fixture(null)
	_box(fixture, "Road", Vector3(20, 1, 20), Vector3(0, 3.5, 0))
	var controller: Controller = fixture["controller"]
	var sampler := _sampler(fixture)
	controller.set_terrain_aware_sampler(sampler)
	_detach(controller, fixture, Vector3(2, 0, 0))
	await _physics_tick()
	controller.advance_physics_visuals(1.0 / 60.0)
	controller.set_paused(true)
	var before := controller.snapshot()
	for _tick in range(5):
		await _physics_tick()
		controller.advance_physics_visuals(1.0 / 60.0)
	var after := controller.snapshot()
	_check(before["debris"][0]["global_transform"] == after["debris"][0]["global_transform"], "pause freezes terrain debris transform")
	_check(sampler.query_count() == 1, "pause performs no sampler queries")
	controller.set_paused(false)
	for _tick in range(61):
		await _physics_tick()
		controller.advance_physics_visuals(0.1)
	_check(controller.debris_count() == 0, "terrain debris expires at six-second lifetime")
	_fixture_free(fixture)


func _case_non_finite_inputs() -> void:
	_cases += 1
	var fixture := _fixture(null)
	_box(fixture, "Road", Vector3(20, 1, 20), Vector3(0, 3.5, 0))
	var controller: Controller = fixture["controller"]
	controller.set_terrain_aware_sampler(_sampler(fixture))
	_detach(controller, fixture, Vector3.ZERO)
	await _physics_tick()
	controller.advance_physics_visuals(NAN)
	controller.advance_physics_visuals(INF)
	_check(controller.debris_count() == 1, "non-finite delta does not create or remove debris")
	_check(int(controller.snapshot()["debris"][0]["age_seconds"]) == 0, "non-finite delta does not age debris")
	var event := Support.make_event("non-finite", "car-a", 1, 5.0, Support.part_local_point(Support.part_record("car.sparrow", "front_bumper")), Impact.ContactRegion.FRONT, "", "", Vector3(INF, 0, 0), fixture["root"])
	controller.reset_car("car-a")
	controller.clear_debris()
	var consumed: Dictionary = controller.consume_committed_event(event)
	_check(not bool(consumed.get("ok", false)) or not bool(consumed["outcome"]["accepted"]) or controller.debris_count() == 0, "impact builder or controller refuses non-finite inherited velocity")
	await _physics_tick()
	controller.advance_physics_visuals(1.0 / 60.0)
	_check(controller.debris_count() == 0, "non-finite inherited velocity cannot spawn debris")
	_fixture_free(fixture)


func _snapshot_vector(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))


func _basis_up(rows: Array) -> Vector3:
	# Snapshot basis arrays are Basis.x/y/z rows; y is the visual up axis.
	return _snapshot_vector(rows[1]).normalized()


func _lowest_support_projection(node: MeshInstance3D, normal: Vector3) -> float:
	var bounds := node.get_aabb()
	var lowest := node.global_position.dot(normal)
	for corner in range(8):
		var point := bounds.position + Vector3(
			bounds.size.x if corner & 1 else 0.0,
			bounds.size.y if corner & 2 else 0.0,
			bounds.size.z if corner & 4 else 0.0)
		lowest = minf(lowest, node.global_position.dot(normal) + (node.global_basis * point).dot(normal))
	return lowest


func _debris_node(controller: Controller) -> MeshInstance3D:
	for child in controller.find_children("Debris_*", "MeshInstance3D", true, false):
		return child as MeshInstance3D
	return null


func _fixture(ground_y: Variant) -> Dictionary:
	var world := Node3D.new()
	# A test-only root owns a fresh World3D, isolated from every other case.
	Engine.get_main_loop().root.add_child(world)
	var world_3d := world.get_world_3d()
	var controller := Controller.new()
	world.add_child(controller)
	var car := Support.configure_car(controller, world, "car-a", "car.sparrow", "sparrow", 0, Vector3(0, 4.5, 0))
	if not bool(car.get("ok", false)):
		push_error("terrain fixture car failed: " + str(car))
		world.free()
		return {}
	if ground_y != null:
			controller.set_ground_y(ground_y)
	return {"world": world, "world_3d": world_3d, "controller": controller, "root": car.get("root"), "car": car}


func _box(fixture: Dictionary, node_name: String, size: Vector3, position_value: Vector3, rotation_value := Vector3.ZERO) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = position_value
	body.rotation = rotation_value
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	fixture["world"].add_child(body)


func _sampler(fixture: Dictionary, budget: int = 24) -> Sampler:
	var sampler := Sampler.new()
	var result := sampler.configure({
		"world": fixture["world_3d"],
		"collision_mask": 1,
		"max_segment_length_m": 2.0,
		"min_support_normal_y": 0.35,
		"max_queries_per_physics_frame": budget,
		"require_physics_frame": true,
	})
	if result.refused:
		push_error("terrain sampler fixture refused: " + result.reason)
	return sampler


func _detach(controller: Controller, fixture: Dictionary, velocity: Vector3, car_id := "car-a") -> void:
	var car: Dictionary = fixture["car"]
	if car_id != "car-a":
		car = fixture["second"]
	var point := Support.part_local_point(Support.part_record("car.sparrow", "front_bumper"))
	var event := Support.make_event("detach-" + car_id, car_id, 1, 5.0, point, Impact.ContactRegion.FRONT, "contact", "", velocity, car["root"])
	controller.consume_committed_event(event)


func _physics_tick() -> void:
	await Engine.get_main_loop().physics_frame


func _fixture_free(fixture: Dictionary) -> void:
	fixture["controller"].teardown()
	fixture["world"].free()


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failed += 1
		push_error("TERRAIN CHECK FAILED: " + label)
	else:
		print("TERRAIN_CHECK_PASS ", label)
