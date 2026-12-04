extends SceneTree

const WorldScript := preload("res://src/presentation/race_world.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const Command := preload("res://src/simulation/driver_command.gd")
const Impact := preload("res://src/simulation/impact_event.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var jolt_configured: bool = ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics"
	_check(jolt_configured, "project explicitly selects Jolt Physics")
	if not jolt_configured:
		_finish()
		return
	var scene := load("res://scenes/race.tscn") as PackedScene
	if scene == null:
		_check(false, "race scene loads")
		_finish()
		return
	var world := scene.instantiate() as RaceWorld
	world.backend_mode = WorldScript.BackendMode.JOLT
	world.cosmetic_damage_development_enabled = true
	world.cosmetic_terrain_aware_enabled = true
	var config := EventConfig.default_config()
	config.mode = "practice"
	config.participant_count = 1
	config.laps = 1
	config.configuration = "stock"
	config.finish_policy = "free_run"
	config.seeded_grid = false
	world.event_config = config
	root.add_child(world)
	for _frame in range(3):
		await process_frame
	await physics_frame
	world.set_physics_process(false)
	if not world._initialized or world._course == null or world.simulation == null or world.simulation.jolt_backend == null or world._cosmetic_damage_controller == null:
		_check(false, "Jolt race and terrain controller initialize")
		world.queue_free()
		_finish()
		return
	var controller := world._cosmetic_damage_controller
	var backend := world.simulation.jolt_backend
	_check(controller.terrain_aware_enabled(), "terrain-aware sampler is enabled")
	for _tick in range(181):
		await physics_frame
		world.advance_fixed_tick()
	if not world.last_step_error.is_empty():
		_check(false, "race reaches running phase: " + world.last_step_error)
		world.queue_free()
		_finish()
		return
	controller.reset_all()
	controller.clear_debris()
	backend.reset_impact_feed()
	world._cosmetic_impact_tick = -1
	world._cosmetic_impact_ids_in_tick.clear()
	var body := backend.body_for(world.HUMAN_ID).body as CharacterBody3D
	var forward := (-body.global_basis.z).normalized()
	var fixture := Node3D.new()
	world.add_child(fixture)
	var wall := StaticBody3D.new()
	wall.collision_layer = 0 if OS.get_cmdline_user_args().has("--no-wall") else 1
	wall.collision_mask = 0
	fixture.add_child(wall)
	var bumper_center := body.global_position + body.global_basis.y * 0.325
	wall.global_transform = Transform3D(body.global_basis, bumper_center + forward * 12.0)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.4, 0.3, 0.5)
	collision.shape = shape
	wall.add_child(collision)
	await physics_frame
	await physics_frame
	var before_consumed: int = world._cosmetic_impact_events_consumed
	var organic := false
	var detached := false
	var grounded := false
	var support_path := ""
	var linked_event_id := ""
	var severity := 0.0
	var step_error := ""
	for _tick in range(300):
		await physics_frame
		var debris_before_tick := controller.debris_count()
		world.advance_fixed_tick(Command.create(0.0, 1.0))
		if OS.get_cmdline_user_args().has("--drop-event-id"):
			world._cosmetic_impact_ids_in_tick.clear()
		if not world.last_step_error.is_empty():
			step_error = world.last_step_error
			break
		var report := backend.last_impact_report
		var matching_event_id := ""
		if report != null:
			for event in report.published:
				var local_point: Vector3 = wall.global_transform.affine_inverse() * event.contact_point_world_m
				var within_wall := absf(local_point.x) <= shape.size.x * 0.5 + 0.15 \
					and absf(local_point.y) <= shape.size.y * 0.5 + 0.15 \
					and absf(local_point.z) <= shape.size.z * 0.5 + 0.15
				if event.primary_car_id == world.HUMAN_ID and event.other_car_id.is_empty() \
					and event.region == Impact.ContactRegion.FRONT and within_wall:
					organic = true
					severity = maxf(severity, event.severity_m_s)
					matching_event_id = event.event_id
		var snapshot := controller.snapshot()
		if report != null and report.published.size() == 1 and not matching_event_id.is_empty() \
				and debris_before_tick == 0 and int(snapshot["debris_count"]) > 0 \
				and world._cosmetic_impact_ids_in_tick.has(matching_event_id):
			linked_event_id = matching_event_id
			detached = true
		if int(snapshot["debris_count"]) > 0:
			for debris in snapshot["debris"]:
				if debris["support_state"] == "grounded":
					var support := instance_from_id(int(debris["support_collider_id"])) as Node
					if support != null and world._course.is_ancestor_of(support):
						grounded = true
						support_path = str(support.get_path())
		if organic and detached and grounded:
			break
	_check(step_error.is_empty(), "race ticks do not fail: " + step_error)
	_check(organic, "real Jolt wall contact publishes a front impact")
	_check(severity > 5.0, "published impact exceeds detachment threshold")
	_check(world._cosmetic_impact_events_consumed > before_consumed, "RaceWorld consumes the published impact")
	_check(detached and not linked_event_id.is_empty(), "same published impact tick produces debris")
	print("ORGANIC_TERRAIN_EVENT ", linked_event_id)
	_check(grounded, "impact debris reaches baked course collision")
	print("ORGANIC_TERRAIN_SUPPORT ", support_path)
	_check(controller.find_children("*", "PhysicsBody3D", true, false).is_empty(), "debris creates no physics bodies")
	world._teardown_cosmetic_damage()
	world._teardown_audio()
	world._exit_tree()
	world.queue_free()
	for _frame in range(5):
		await process_frame
	OS.delay_msec(250)
	_finish()


func _check(condition: bool, label: String) -> void:
	checks += 1
	if condition:
		print("ORGANIC_TERRAIN_CHECK_PASS ", label)
	else:
		failures += 1
		push_error("ORGANIC_TERRAIN_CHECK_FAIL: " + label)


func _finish() -> void:
	print("ORGANIC_TERRAIN_SUMMARY ", JSON.stringify({"pass": failures == 0, "checks": checks, "checks_failed": failures}))
	quit(0 if failures == 0 else 1)
