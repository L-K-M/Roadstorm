extends SceneTree
const Feed := preload("res://src/race/race_impact_feed.gd")
const HULL := Vector3(1.8, 1.0, 3.8)
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("WALL_SHAPES_IMPACT_FAIL ", label)
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = Vector3(2.5, 0.5, 0.0)
	for z in [0.0, 30.0]:
		var shape := BoxShape3D.new()
		shape.size = Vector3(1.0, 3.0, 12.0)
		var node := CollisionShape3D.new()
		node.shape = shape
		node.position = Vector3(0.0, 0.0, z)
		wall.add_child(node)
	host.add_child(wall)
	var car := CharacterBody3D.new()
	car.collision_layer = 2
	car.collision_mask = 0
	car.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	car.basis = MotorBodyAdapter.basis_from_heading(PI * 0.5)
	var hull := BoxShape3D.new()
	hull.size = HULL
	var hull_node := CollisionShape3D.new()
	hull_node.shape = hull
	car.add_child(hull_node)
	host.add_child(car)
	await physics_frame
	await physics_frame
	var feed := Feed.new(ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	var ids: Array[String] = []
	for index in range(3):
		# Reset the test body between hits to isolate contact identity; this is
		# an artificial fixture, not continuous driving or race behavior.
		var z := 0.0 if index < 2 else 30.0
		car.global_transform = Transform3D(car.basis, Vector3(0.0, 0.5, z))
		await physics_frame
		var input := RaceMotionTick.CarInput.new()
		input.id = "wall.shape.car"
		input.body = car
		input.hull_shape = hull
		input.tick_start_transform = car.global_transform
		input.proposed_transform = Transform3D(car.basis, Vector3(1.0, 0.5, z))
		input.proposed_velocity_m_s = Vector3(30.0, 0.0, 0.0)
		input.mass_kg = 1200.0
		input.start_heading_rad = PI * 0.5
		input.proposed_heading_rad = PI * 0.5
		var config := RaceWorldPhysics.Config.new()
		config.static_collision_mask = 1
		config.hull_size_m = HULL
		var inputs: Array[RaceMotionTick.CarInput] = [input]
		var result := RaceMotionTick.new(config).tick(inputs, index + 10)
		check(result.ok and result.wall_witnesses.size() == 1, "real wall hit commits %d: %s" % [index, result.reason])
		if not result.ok or result.wall_witnesses.size() != 1:
			break
		var witness = result.wall_witnesses[0]
		var report = feed.accept(result)
		check(report.is_clean(), "feed accepts wall hit %d" % index)
		print("WALL_SHAPES_IMPACT ", JSON.stringify({"case": index, "shape": witness.shape_index,
			"collider_matches": witness.collider_id == wall.get_instance_id(),
			"published": report.published.size(), "coalesced": report.coalesced}))
		check(witness.collider_id == wall.get_instance_id(), "same wall collider %d" % index)
		check(witness.shape_index == (0 if index < 2 else 1), "actual wall shape %d" % index)
		if index == 0:
			check(report.published.size() == 1, "first wall hit publishes")
			if report.published.size() == 1:
				ids.append(report.published[0].event_id)
		elif index == 1:
			check(report.published.is_empty() and report.coalesced == 1, "same shape coalesces")
		else:
			check(report.published.size() == 1, "different shape publishes a new impact")
			if report.published.size() == 1:
				ids.append(report.published[0].event_id)
				check(ids.size() == 2 and ids[0] != ids[1], "different shape receives a distinct event id")
	host.queue_free()
	await process_frame
	print("WALL_SHAPES_IMPACT_SUMMARY ", JSON.stringify({"checks": checks, "failed": failures, "pass": failures == 0}))
	quit(0 if failures == 0 else 1)
