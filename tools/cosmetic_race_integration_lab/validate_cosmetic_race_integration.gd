extends SceneTree

const RACE_PATH := "res://scenes/race.tscn"
const WorldScript := preload("res://src/presentation/race_world.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const Command := preload("res://src/simulation/driver_command.gd")
const Support := preload("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd")
const SparkPool := preload("res://src/presentation/sliding_spark_pool.gd")
const RUN_TICKS := 120
const SETTLE_CHECK := "settle frames advance no race tick"

class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements := {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual: Variant, expected: Variant, message: String) -> void:
		check(actual == expected, "%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func near(actual: float, expected: float, tolerance: float, message: String) -> void:
		check(is_finite(actual) and is_finite(expected) and tolerance >= 0.0 and absf(actual - expected) <= tolerance,
			"%s (got %s expected %s tolerance %s)" % [message, str(actual), str(expected), str(tolerance)])

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(true),
		}

var world: RaceWorld
var results: Array[Dictionary] = []
var cosmetic_enabled := false
var output_path := ""
var fail_case := ""
var trace := {}
var cosmetic_report := {}
var live_impact_published := 0
var live_impact_consumed := 0
var live_impact_rejected := 0
var live_damage_before := 0
var live_damage_after := 0
var live_debris_before := 0
var live_debris_after := 0
var live_first_event: Dictionary = {}
var live_event_severities: Array[float] = []


func _initialize() -> void:
	call_deferred("_run")


func _argument(prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if str(argument).begins_with(prefix):
			return str(argument).trim_prefix(prefix)
	return ""


func _new_world(cosmetic: bool, practice: bool = false, kinematic: bool = false) -> RaceWorld:
	var scene := load(RACE_PATH) as PackedScene
	if scene == null:
		return null
	var created := scene.instantiate() as RaceWorld
	if created == null:
		return null
	created.backend_mode = WorldScript.BackendMode.KINEMATIC if kinematic else WorldScript.BackendMode.JOLT
	created.cosmetic_damage_development_enabled = cosmetic
	if practice:
		var config := EventConfig.default_config()
		config.mode = "practice"
		config.participant_count = 1
		config.laps = 1
		config.configuration = "stock"
		config.finish_policy = "free_run"
		config.seeded_grid = false
		created.event_config = config
	root.add_child(created)
	# Only after add_child: NOTIFICATION_READY enables physics processing for a
	# script that overrides _physics_process, so an earlier call has no effect
	# and the settle frames would advance the race by a pacing-dependent number
	# of ticks (docs/evidence/lab-pacing-nan-gate-20261208.md).
	created.set_physics_process(false)
	return created


## Waits out setup and reports whether the race is still untouched on the
## grid: the lab advances every race tick itself.
func _settle_world(target: RaceWorld) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	await process_frame
	await physics_frame
	await physics_frame
	return is_instance_valid(target) and target.simulation != null and target._ticks_advanced == 0 \
		and target.simulation.state.phase == Simulation.RaceState.Phase.GRID


func _release_world(target: RaceWorld) -> void:
	if target == null or not is_instance_valid(target):
		return
	target._exit_tree()
	target.queue_free()
	for _frame in range(5):
		await process_frame
	OS.delay_msec(250)


func _run() -> void:
	cosmetic_enabled = _argument("--cosmetic-enabled=") == "1"
	output_path = _argument("--output=")
	fail_case = _argument("--fail-case=")
	results.append(await _missing_dependency_case())
	world = _new_world(cosmetic_enabled)
	if world == null:
		var setup := Case.new()
		setup.name = "jolt_scene_setup"
		setup.check(false, "RaceWorld fixture could not be created")
		results.append(setup.result())
		_finish()
		return
	current_scene = world
	var settled := await _settle_world(world)
	var setup := Case.new()
	setup.name = "jolt_scene_setup"
	setup.check(settled, SETTLE_CHECK)
	setup.check(world._initialized and world.setup_error.is_empty(), "Jolt RaceWorld initializes: " + world.setup_error)
	setup.check(world.simulation != null and world.simulation.jolt_backend != null, "Jolt backend is attached")
	setup.check(world.simulation != null and world.simulation.jolt_backend != null and world.simulation.jolt_backend.setup_error.is_empty(), "Jolt backend setup is clean")
	if cosmetic_enabled:
		setup.check(world.cosmetic_development_report()["active"], "cosmetic controller is active")
	else:
		setup.check(not world.cosmetic_development_report()["active"], "default race has no cosmetic controller")
	results.append(setup.result())
	if not world._initialized or not world.setup_error.is_empty() or world.simulation == null \
			or world.simulation.jolt_backend == null:
		_finish()
		return
	if cosmetic_enabled and not world.cosmetic_development_report()["active"]:
		_finish()
		return
	for _tick in range(181):
		world.advance_fixed_tick()
	setup = Case.new()
	setup.name = "countdown_complete"
	setup.equal(world.simulation.state.phase, Simulation.RaceState.Phase.RUNNING, "countdown reaches running")
	setup.check(world.last_step_error.is_empty(), "countdown has no step error")
	results.append(setup.result())
	if cosmetic_enabled:
		live_damage_before = _damaged_part_count(world._cosmetic_damage_controller)
		live_debris_before = world._cosmetic_damage_controller.debris_count()
	var consumed_start := world._cosmetic_impact_events_consumed
	var rejected_start := world._cosmetic_impact_events_rejected
	for tick in range(RUN_TICKS + 1):
		var steer := 0.0 if tick <= 60 else 0.35
		var consumed_before := world._cosmetic_impact_events_consumed
		var rejected_before := world._cosmetic_impact_events_rejected
		var damage_before := _damaged_part_count(world._cosmetic_damage_controller) if cosmetic_enabled else 0
		var debris_before := world._cosmetic_damage_controller.debris_count() if cosmetic_enabled else 0
		world.advance_fixed_tick(Command.create(steer, 1.0))
		if not world.last_step_error.is_empty():
			break
		if cosmetic_enabled:
			var report := world.simulation.jolt_backend.last_impact_report
			if report != null and not report.published.is_empty():
				live_impact_published += report.published.size()
				for event in report.published:
					live_event_severities.append(event.severity_m_s)
				if live_first_event.is_empty():
					var event_ticks: Array[int] = []
					var severities: Array[float] = []
					for event in report.published:
						event_ticks.append(event.tick_index)
						severities.append(event.severity_m_s)
					live_first_event = {
						"state_tick": world.simulation.state.race_ticks,
						"result_tick": world.simulation.jolt_backend.last_result.tick_index,
						"event_ticks": event_ticks,
						"severities": severities,
						"published": report.published.size(),
						"consumed_delta": world._cosmetic_impact_events_consumed - consumed_before,
						"rejected_delta": world._cosmetic_impact_events_rejected - rejected_before,
						"damage_delta": _damaged_part_count(world._cosmetic_damage_controller) - damage_before,
						"debris_delta": world._cosmetic_damage_controller.debris_count() - debris_before,
					}
	if cosmetic_enabled:
		live_impact_consumed = world._cosmetic_impact_events_consumed - consumed_start
		live_impact_rejected = world._cosmetic_impact_events_rejected - rejected_start
		live_damage_after = _damaged_part_count(world._cosmetic_damage_controller)
		live_debris_after = world._cosmetic_damage_controller.debris_count()
	trace = _capture_trace()
	var trace_case := Case.new()
	trace_case.name = "authoritative_trace_captured"
	# Exact now that settling runs no tick: the 181 countdown calls end one
	# running tick into the race, then RUN_TICKS + 1 driven ticks follow.
	trace_case.equal(int(trace["race_ticks"]), RUN_TICKS + 2, "requested running ticks committed")
	trace_case.check(str(trace["trace_sha256"]).length() == 64, "authoritative trace digest exists")
	trace_case.check(int(trace["participants"]) == 8, "trace contains eight participants")
	results.append(trace_case.result())
	if cosmetic_enabled:
		cosmetic_report = world.cosmetic_development_report()
		results.append(_live_jolt_feed_event_case())
		results.append(await _live_jolt_wall_mapping_case())
		results.append(_impact_boundary_control_case())
		results.append(_controller_ownership_case())
		results.append(_multiple_same_frame_events_case())
		results.append(_recovery_case())
		results.append(_transform_sync_case())
		results.append(_pause_case())
		results.append(_spark_pause_case())
		results.append(_visibility_case())
		results.append(_frustum_aabb_case())
		results.append(_missing_camera_case())
		results.append(_teardown_case())
		current_scene = null
		await _release_world(world)
		results.append(await _grid_reset_case())
	else:
		cosmetic_report = world.cosmetic_development_report()
		results.append(_disabled_case())
		current_scene = null
		await _release_world(world)
	_finish()


func _missing_dependency_case() -> Dictionary:
	var c := Case.new()
	c.name = "missing_dependency_fails_closed"
	var target := _new_world(true, false, true)
	if target == null:
		c.check(false, "missing-dependency fixture could not be created")
		return c.result()
	c.check(await _settle_world(target), SETTLE_CHECK)
	var report := target.cosmetic_development_report()
	c.check(target._initialized and target.setup_error.is_empty(), "kinematic race still initializes")
	c.check(not report["active"], "missing Jolt feed does not create a controller")
	c.check(str(report["error"]).contains("Jolt impact feed"), "missing dependency is explicit")
	target.advance_fixed_tick()
	c.check(target.last_step_error.is_empty(), "missing cosmetic dependency does not fail a race tick")
	await _release_world(target)
	return c.result()


func _live_jolt_feed_event_case() -> Dictionary:
	var c := Case.new()
	c.name = "live_jolt_feed_event_consumed_with_tick_evidence"
	c.check(live_impact_published > 0, "live Jolt race publishes at least one feed event")
	c.equal(live_impact_consumed, live_impact_published, "every live published event is consumed")
	c.equal(live_impact_rejected, 0, "live published events are not rejected")
	c.check(int(live_first_event.get("consumed_delta", 0)) > 0, "first live report is consumed during its committed step")
	c.check(int(live_first_event.get("result_tick", -1)) == int(live_first_event.get("state_tick", 0)) - 1,
		"live evidence records the pre-advance result tick")
	c.measurements = {
		"published": live_impact_published,
		"consumed": live_impact_consumed,
		"rejected": live_impact_rejected,
		"damage_before": live_damage_before,
		"damage_after": live_damage_after,
		"debris_before": live_debris_before,
		"debris_after": live_debris_after,
		"event_severities": live_event_severities.duplicate(),
		"first_event": live_first_event.duplicate(true),
	}
	return c.result()


func _live_jolt_wall_mapping_case() -> Dictionary:
	var c := Case.new()
	c.name = "live_jolt_wall_contact_mapping_envelope"
	var target := _new_world(true, true)
	if target == null:
		c.check(false, "live wall fixture world could not be created")
		return c.result()
	c.check(await _settle_world(target), SETTLE_CHECK)
	if not target._initialized or not target.setup_error.is_empty() or target.simulation == null \
			or target.simulation.jolt_backend == null or target._cosmetic_damage_controller == null:
		c.check(false, "live wall fixture world initializes")
		await _release_world(target)
		return c.result()
	for _tick in range(181):
		target.advance_fixed_tick()
	var controller := target._cosmetic_damage_controller
	var backend := target.simulation.jolt_backend
	controller.reset_all()
	controller.clear_debris()
	backend.reset_impact_feed()
	target._cosmetic_impact_tick = -1
	target._cosmetic_impact_ids_in_tick.clear()
	var body := backend.body_for(target.HUMAN_ID).body as CharacterBody3D
	var forward := (-body.global_basis.z).normalized()
	var fixture := Node3D.new()
	fixture.name = "CosmeticLiveWallFixture"
	target.add_child(fixture)
	var wall := StaticBody3D.new()
	wall.name = "CosmeticLiveWall"
	wall.collision_layer = 1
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
	var damage_before := _damaged_part_count(controller)
	var consumed_before := target._cosmetic_impact_events_consumed
	var evidence: Dictionary = {}
	for _tick in range(180):
		target.advance_fixed_tick(Command.create(0.0, 1.0))
		if not target.last_step_error.is_empty():
			break
		var report := backend.last_impact_report
		if report != null and not report.published.is_empty() and evidence.is_empty():
			var event_ticks: Array[int] = []
			var severities: Array[float] = []
			var event_details: Array[Dictionary] = []
			for event in report.published:
				event_ticks.append(event.tick_index)
				severities.append(event.severity_m_s)
				event_details.append({
					"car": event.primary_car_id,
					"region": event.region,
					"local": [event.contact_point_local_m.x, event.contact_point_local_m.y, event.contact_point_local_m.z],
				})
			evidence = {
				"state_tick": target.simulation.state.race_ticks,
				"result_tick": backend.last_result.tick_index,
				"event_ticks": event_ticks,
				"severities": severities,
				"event_details": event_details,
				"published": report.published.size(),
				"consumed_delta": target._cosmetic_impact_events_consumed - consumed_before,
				"damage_delta": _damaged_part_count(controller) - damage_before,
				"debris_count": controller.debris_count(),
			}
			break
	var damage_after := _damaged_part_count(controller)
	var consumed_after := target._cosmetic_impact_events_consumed
	var part := Support.part_record(target._cosmetic_asset_id_for(target.HUMAN_ID), "front_bumper")
	var attachment := _array_vector(part["attachment"]["translation_m"])
	var region_min: Vector3 = attachment + _array_vector(part["impact_region_local"]["min"])
	var region_max: Vector3 = attachment + _array_vector(part["impact_region_local"]["max"])
	var local := Vector3.ZERO
	var region := -1
	var severity := 0.0
	if not evidence.is_empty() and not evidence["event_details"].is_empty():
		local = _array_vector(evidence["event_details"][0]["local"])
		region = int(evidence["event_details"][0]["region"])
		severity = float(evidence["severities"][0])
	var outside := local.x < region_min.x or local.x > region_max.x \
		or local.y < region_min.y or local.y > region_max.y \
		or local.z < region_min.z or local.z > region_max.z
	var closest := Vector3(
		clampf(local.x, region_min.x, region_max.x),
		clampf(local.y, region_min.y, region_max.y),
		clampf(local.z, region_min.z, region_max.z)
	)
	var distance := (local - closest).length()
	c.check(not evidence.is_empty(), "live wall contact publishes a Jolt feed event")
	c.check(consumed_after > consumed_before, "live wall event is consumed")
	c.check(severity > 5.0, "live wall event exceeds the detach severity threshold")
	c.equal(region, Impact.ContactRegion.FRONT, "live wall event is classified as a front contact")
	c.check(outside, "live contact point remains outside the exact prepared Sparrow bumper box")
	c.check(distance <= 0.05, "live contact point is within the provisional 5 cm envelope")
	c.equal(damage_after, damage_before + 1, "lowered front live contact detaches exactly one prepared part")
	c.equal(_condition(controller, world.HUMAN_ID), "detached", "lowered front live contact detaches the front bumper")
	c.equal(controller.debris_count(), 1, "lowered front live contact creates one fragment")
	c.check(int(evidence.get("result_tick", -1)) == int(evidence.get("state_tick", 0)) - 1,
		"live wall event uses the pre-advance result tick")
	c.measurements = {
		"damage_before": damage_before,
		"damage_after": damage_after,
		"consumed_delta": consumed_after - consumed_before,
		"severity": severity,
		"region": region,
		"local_point": [local.x, local.y, local.z],
		"prepared_region_min": [region_min.x, region_min.y, region_min.z],
		"prepared_region_max": [region_max.x, region_max.y, region_max.z],
		"outside_exact_box": outside,
		"distance_to_box_m": distance,
		"event": evidence.duplicate(true),
	}
	await _release_world(target)
	return c.result()


func _impact_boundary_control_case() -> Dictionary:
	var c := Case.new()
	c.name = "prepared_impact_region_boundary_controls"
	var controller := world._cosmetic_damage_controller
	var backend := world.simulation.jolt_backend
	var car_id := world.HUMAN_ID
	var part := Support.part_record(world._cosmetic_asset_id_for(car_id), "front_bumper")
	var attachment := _array_vector(part["attachment"]["translation_m"])
	var region_min: Vector3 = attachment + _array_vector(part["impact_region_local"]["min"])
	var region_max: Vector3 = attachment + _array_vector(part["impact_region_local"]["max"])
	var tick := backend.last_result.tick_index
	var controls := [
		{"name": "inclusive_min", "point": region_min, "damaged": true},
		{"name": "inclusive_max", "point": region_max, "damaged": true},
		{"name": "envelope_boundary_below", "point": region_min + Vector3(0.0, -0.05, 0.0), "damaged": true},
		{"name": "envelope_just_outside_below", "point": region_min + Vector3(0.0, -0.050001, 0.0), "damaged": false},
		{"name": "outside_front", "point": region_min + Vector3(0.0, 0.0, -0.051), "damaged": false},
		{"name": "outside_below", "point": region_min + Vector3(0.0, -0.051, 0.0), "damaged": false},
	]
	var measurements: Array[Dictionary] = []
	for control in controls:
		controller.reset_all()
		controller.clear_debris()
		world._cosmetic_impact_tick = -1
		world._cosmetic_impact_ids_in_tick.clear()
		var event := Support.make_event("lab.boundary." + str(control["name"]), car_id, tick, 6.0,
			control["point"], Impact.ContactRegion.FRONT, "lab.boundary.contact." + str(control["name"]),
			"", Vector3.ZERO, world._car_nodes[car_id])
		var outcome := backend.impact_feed.ledger.publish(event)
		var report := RaceImpactFeed.Report.new()
		report.published.append(outcome.event)
		backend.last_impact_report = report
		world._refresh_cosmetic_event_view()
		world._sync_cosmetic_event_poses()
		world._consume_committed_cosmetic_impacts()
		var condition := _condition(controller, car_id)
		var damaged := condition != "intact"
		var debris := controller.debris_count()
		c.check(outcome.is_published(), str(control["name"]) + " enters the committed ledger")
		c.equal(damaged, bool(control["damaged"]), str(control["name"]) + " maps to the prepared part boundary")
		c.equal(debris, 1 if bool(control["damaged"]) else 0, str(control["name"]) + " creates only mapped debris")
		measurements.append({
			"control": control["name"],
			"point": [control["point"].x, control["point"].y, control["point"].z],
			"condition": condition,
			"debris": debris,
		})
	controller.reset_all()
	controller.clear_debris()
	backend.reset_impact_feed()
	world._cosmetic_impact_tick = -1
	world._cosmetic_impact_ids_in_tick.clear()
	c.measurements = {"controls": measurements}
	return c.result()


func _damaged_part_count(controller) -> int:
	var damaged := 0
	for car in controller.snapshot()["cars"].values():
		for part in car["parts"].values():
			if str(part["condition"]) != "intact":
				damaged += 1
	return damaged


func _controller_ownership_case() -> Dictionary:
	var c := Case.new()
	c.name = "one_race_owned_controller"
	var controller := world._cosmetic_damage_controller
	c.check(controller != null, "controller exists")
	c.equal(world.get_node_or_null("RaceCosmeticDamageController"), controller, "controller is a direct RaceWorld child")
	c.check(not controller.is_processing(), "controller automatic processing is disabled")
	c.equal(controller.snapshot()["cars"].size(), 8, "all eight starter-field cars are configured")
	c.equal(controller.find_children("*", "CollisionObject3D", true, false).size(), 0, "controller creates no physics objects")
	return c.result()


func _multiple_same_frame_events_case() -> Dictionary:
	var c := Case.new()
	c.name = "multiple_same_frame_events_exactly_once"
	if fail_case == c.name:
		c.check(false, "deliberate failure control")
		return c.result()
	var controller := world._cosmetic_damage_controller
	_reset_visual_fixture()
	var ids: Array = controller.snapshot()["cars"].keys()
	c.check(ids.size() >= 2, "two configured cars are available")
	var tick := world.simulation.jolt_backend.last_result.tick_index
	var first := _event_for(world, str(ids[0]), "lab.first", tick)
	var second := _event_for(world, str(ids[1]), "lab.second", tick)
	var backend := world.simulation.jolt_backend
	var first_outcome := backend.impact_feed.ledger.publish(first)
	var second_outcome := backend.impact_feed.ledger.publish(second)
	c.check(first_outcome.is_published(), "first same-frame event enters the committed feed ledger")
	c.check(second_outcome.is_published(), "second same-frame event enters the committed feed ledger")
	var report := RaceImpactFeed.Report.new()
	report.published.append(first_outcome.event)
	report.published.append(second_outcome.event)
	var rogue := _event_for(world, str(ids[0]), "lab.rogue", tick)
	rogue.committed = false
	report.published.append(rogue)
	backend.last_impact_report = report
	var consumed_before := world._cosmetic_impact_events_consumed
	var rejected_before := world._cosmetic_impact_events_rejected
	world._refresh_cosmetic_event_view()
	world._sync_cosmetic_event_poses()
	world._consume_committed_cosmetic_impacts()
	c.equal(world._cosmetic_impact_events_consumed - consumed_before, 2, "both committed events are routed")
	c.equal(world._cosmetic_impact_events_rejected - rejected_before, 1, "uncommitted non-ledger event is rejected")
	c.equal(controller.debris_count(), 2, "both committed events produce one fragment")
	c.equal(_condition(controller, str(ids[0])), "detached", "first car detaches")
	c.equal(_condition(controller, str(ids[1])), "detached", "second car detaches")
	for car_id in [str(ids[0]), str(ids[1])]:
		var part := Support.part_record(world._cosmetic_asset_id_for(car_id), "front_bumper")
		var translation: Array = part["attachment"]["translation_m"]
		var expected: Vector3 = world._current_poses[car_id] * Vector3(float(translation[0]), float(translation[1]), float(translation[2]))
		var debris_origin := Vector3.ZERO
		var found := false
		for record in controller.snapshot()["debris"]:
			if str(record["car_id"]) == car_id:
				debris_origin = _array_vector(record["global_transform"]["origin"])
				found = true
				break
		c.check(found and debris_origin.distance_to(expected) < 0.00001, "debris spawns from the committed car pose for " + car_id)
	report.published = [first_outcome.event, second_outcome.event]
	world._consume_committed_cosmetic_impacts()
	c.equal(world._cosmetic_impact_events_consumed - consumed_before, 2, "repeated report does not route events twice")
	c.equal(controller.debris_count(), 2, "repeated report does not duplicate debris")
	return c.result()


func _recovery_case() -> Dictionary:
	var c := Case.new()
	c.name = "recovery_repairs_only_committed_car_and_keeps_debris"
	var controller := world._cosmetic_damage_controller
	var ids: Array = controller.snapshot()["cars"].keys()
	var serials := _debris_serials(controller)
	var resets_before := world._cosmetic_recovery_resets
	world.simulation.cars[ids[0]].recovery_count += 1
	world._sync_cosmetic_recovery_state()
	c.equal(_condition(controller, str(ids[0])), "intact", "recovered car is repaired")
	c.equal(_condition(controller, str(ids[1])), "detached", "other car remains damaged")
	c.equal(world._cosmetic_recovery_resets - resets_before, 1, "one recovery reset is reported")
	c.equal(_debris_serials(controller), serials, "recovery preserves existing debris serials")
	c.equal(controller.debris_count(), serials.size(), "recovery preserves debris count")
	return c.result()


func _transform_sync_case() -> Dictionary:
	var c := Case.new()
	c.name = "attachment_sync_follows_interpolated_pose"
	var controller := world._cosmetic_damage_controller
	var ids: Array = controller.snapshot()["cars"].keys()
	var car_id := str(ids[1])
	var previous: Transform3D = world._previous_poses[car_id]
	var current: Transform3D = world._current_poses[car_id]
	var test_previous := Transform3D(Basis(Vector3.UP, 0.2), Vector3(40.0, 3.0, 50.0))
	var test_current := Transform3D(Basis(Vector3.UP, 0.5), Vector3(45.0, 3.0, 55.0))
	world._previous_poses[car_id] = test_previous
	world._current_poses[car_id] = test_current
	world._update_presentation(0.0)
	var assembly := controller._cars[car_id].assembly as Node3D
	var visual := world._car_nodes[car_id] as Node3D
	c.check(assembly.global_transform.origin.distance_to(visual.global_transform.origin) < 0.00001, "assembly origin follows interpolated car origin")
	c.check(assembly.global_basis.is_equal_approx(visual.global_basis), "assembly basis follows interpolated car basis")
	world._previous_poses[car_id] = previous
	world._current_poses[car_id] = current
	world.snap_presentation()
	return c.result()


func _pause_case() -> Dictionary:
	var c := Case.new()
	c.name = "pause_freezes_debris_and_race"
	var controller := world._cosmetic_damage_controller
	var before := _debris_by_serial(controller)
	var tick_before := world.simulation.state.race_ticks
	world.paused = true
	world._process(1.0)
	world._process(1.0)
	world.advance_fixed_tick()
	var during := _debris_by_serial(controller)
	c.equal(world.simulation.state.race_ticks, tick_before, "paused race tick does not advance")
	c.equal(_debris_serials(controller), before.keys(), "pause preserves debris serials")
	for serial in before:
		c.near(float(during[serial]["age_seconds"]), float(before[serial]["age_seconds"]), 0.000001, "paused debris age is frozen")
		c.check((during[serial]["global_transform"] as Dictionary) == (before[serial]["global_transform"] as Dictionary), "paused debris transform is frozen")
	world.paused = false
	world._process(0.25)
	var after := _debris_by_serial(controller)
	for serial in before:
		c.near(float(after[serial]["age_seconds"]), float(before[serial]["age_seconds"]) + 0.25, 0.000001, "resumed debris advances once")
	return c.result()


func _spark_pause_case() -> Dictionary:
	var c := Case.new()
	# NOTE: this case verifies pause/resume/teardown lifecycle for a manually
	# injected SYNTHETIC SparkRecord appended to _sparks. It does NOT prove
	# that a real committed impact produces sparks on RaceWorld.
	c.name = "pause_freezes_synthetic_spark_and_resumes"
	var controller := world._cosmetic_damage_controller
	c.check(controller != null, "cosmetic controller active")
	var pool = controller._spark_pool
	# Inject one live visual-only synthetic spark into the shared pool (no physics).
	var node := MeshInstance3D.new()
	node.name = "Spark_pause_probe"
	node.mesh = BoxMesh.new()
	(node.mesh as BoxMesh).size = Vector3(0.02, 0.02, 0.02)
	var material := StandardMaterial3D.new()
	node.material_override = material
	pool.add_child(node)
	node.global_position = Vector3(0.0, 2.0, 0.0)
	var record := SparkPool.SparkRecord.new()
	record.serial = 900001
	record.source_serial = 0
	record.node = node
	record.velocity = Vector3(1.5, 2.0, 0.5)
	record.age_seconds = 0.0
	record.lifetime_seconds = 1.0
	record.material = material
	pool._sparks.append(record)
	world.paused = false
	world._process(0.05)
	var sparks_before := controller.spark_count()
	var age_before := _spark_age(controller, record.serial)
	var pos_before := _spark_pos(controller, record.serial)
	c.check(sparks_before > 0, "nonzero active sparks before pause")
	# Paused frames: nothing advances.
	world.paused = true
	world._process(0.25)
	world._process(0.25)
	world._process(0.25)
	c.equal(controller.spark_count(), sparks_before, "paused spark count frozen")
	c.near(_spark_age(controller, record.serial), age_before, 0.000001, "paused spark age frozen")
	c.check(_spark_pos(controller, record.serial) == pos_before, "paused spark position frozen")
	# Resume: spark advances.
	world.paused = false
	world._process(0.25)
	var advanced := _spark_age(controller, record.serial) != age_before or _spark_pos(controller, record.serial) != pos_before
	c.check(advanced, "resumed spark advances")
	return c.result()


func _spark_age(controller: Node, serial: int) -> float:
	for s in controller.spark_snapshot().get("sparks", []):
		if int(s["serial"]) == serial:
			return float(s["age_seconds"])
	return -1.0


func _spark_pos(controller: Node, serial: int) -> Array:
	for s in controller.spark_snapshot().get("sparks", []):
		if int(s["serial"]) == serial:
			return s["global_position"]
	return []


func _visibility_case() -> Dictionary:
	var c := Case.new()
	c.name = "visibility_freshness_and_complete_camera_batches"
	var controller := world._cosmetic_damage_controller
	var offscreen_before := {}
	for record in controller.snapshot()["debris"]:
		offscreen_before[int(record["serial"])] = float(record["offscreen_seconds"])
	for record in controller._debris:
		record.node.global_position = Vector3(-10000.0, -10000.0, -10000.0)
	var updates_before := world._cosmetic_visibility_updates
	world._process(0.1)
	var first := controller.snapshot()
	c.equal(first["visibility_camera_count"], 1, "solo race supplies one active camera")
	c.check(not first["visibility_frame_current"], "advance consumes visibility freshness")
	c.check(first["visibility_resample_required"], "advance requires a new sample")
	c.equal(world._cosmetic_visibility_updates - updates_before, 1, "fresh solo sample precedes advance")
	for record in first["debris"]:
		c.equal(record["visibility_input"], "valid", "solo debris has valid visibility input")
		c.check(not record["visible_in_any_view"], "offscreen debris is invisible in the solo sample")
		c.check(float(record["offscreen_seconds"]) > 0.0, "offscreen time advances after a fresh sample")
	world._process(0.1)
	var second := controller.snapshot()
	for record in second["debris"]:
		c.near(float(record["offscreen_seconds"]), float(offscreen_before[int(record["serial"])]) + 0.2, 0.000001,
			"next frame resamples before advancing")
	var cameras: Array[Camera3D] = []
	for index in range(4):
		var created := Camera3D.new()
		created.name = "CosmeticLabCamera%d" % index
		world.add_child(created)
		created.global_position = Vector3(10000.0 + index * 10.0, 10000.0, 10000.0)
		created.look_at(Vector3(20000.0 + index * 10.0, 10000.0, 10000.0), Vector3.UP)
		cameras.append(created)
	for count in range(1, 5):
		var batch: Array[Camera3D] = []
		for index in range(count):
			batch.append(cameras[index])
		c.check(world._update_cosmetic_visibility(batch), "%d-camera visibility batch is accepted" % count)
		var snapshot := controller.snapshot()
		c.equal(snapshot["visibility_camera_count"], count, "%d-camera count is recorded" % count)
		c.equal(snapshot["debris"].size(), world._cosmetic_visibility_record_count, "%d-camera batch is complete" % count)
		c.check(snapshot["visibility_frame_current"], "%d-camera sample is current before advance" % count)
		for record in snapshot["debris"]:
			c.equal(record["visibility_input"], "valid", "%d-camera debris input is valid" % count)
			c.check(not record["visible_in_any_view"], "%d-camera debris is offscreen" % count)
	for created in cameras:
		world.remove_child(created)
		created.free()
	return c.result()


func _frustum_aabb_case() -> Dictionary:
	var c := Case.new()
	c.name = "conservative_frustum_aabb_intersection"
	var camera := Camera3D.new()
	camera.name = "CosmeticFrustumCamera"
	world.add_child(camera)
	camera.global_transform = Transform3D.IDENTITY
	camera.far = 5000.0
	var surrounding := AABB(Vector3(-1000.0, -1000.0, -1000.0), Vector3(2000.0, 2000.0, 2000.0))
	var in_front := AABB(Vector3(-1.0, -1.0, -10.0), Vector3(2.0, 2.0, 2.0))
	var behind := AABB(Vector3(-10.0, -10.0, 10.0), Vector3(20.0, 20.0, 20.0))
	c.check(world._cosmetic_bounds_visible(camera, surrounding), "frustum inside a large AABB remains conservatively visible")
	c.check(world._cosmetic_bounds_visible(camera, in_front), "AABB in front of the camera is visible")
	c.check(not world._cosmetic_bounds_visible(camera, behind), "AABB behind the camera is offscreen")
	c.measurements = {
		"surrounding_visible": world._cosmetic_bounds_visible(camera, surrounding),
		"front_visible": world._cosmetic_bounds_visible(camera, in_front),
		"behind_visible": world._cosmetic_bounds_visible(camera, behind),
	}
	world.remove_child(camera)
	camera.free()
	return c.result()


func _missing_camera_case() -> Dictionary:
	var c := Case.new()
	c.name = "missing_camera_does_not_freeze_debris_lifetime"
	var controller := world._cosmetic_damage_controller
	var cameras := world._active_cosmetic_cameras()
	var before := _debris_by_serial(controller)
	if cameras.is_empty() or before.is_empty():
		c.check(false, "missing-camera fixture has an active camera and debris")
		return c.result()
	var camera := cameras[0] as Camera3D
	camera.current = false
	world._process(0.5)
	var during := _debris_by_serial(controller)
	c.equal(world._active_cosmetic_cameras().size(), 0, "missing-camera fixture has no active camera")
	for serial in before:
		c.near(float(during[serial]["age_seconds"]), float(before[serial]["age_seconds"]) + 0.5, 0.000001,
			"debris lifetime advances without a camera")
		c.equal(during[serial]["visibility_input"], "stale", "missing camera uses conservative stale visibility")
		c.check(bool(during[serial]["visible_in_any_view"]), "missing camera conservatively treats debris as visible")
	camera.current = true
	world._process(0.1)
	var after := _debris_by_serial(controller)
	for serial in before:
		c.near(float(after[serial]["age_seconds"]), float(before[serial]["age_seconds"]) + 0.6, 0.000001,
			"debris lifetime resumes with a restored camera")
		c.equal(after[serial]["visibility_input"], "valid", "restored camera supplies fresh visibility")
	c.measurements = {
		"age_before": float(before.values()[0]["age_seconds"]),
		"age_without_camera": float(during.values()[0]["age_seconds"]),
		"age_restored": float(after.values()[0]["age_seconds"]),
	}
	return c.result()


func _teardown_case() -> Dictionary:
	var c := Case.new()
	c.name = "teardown_clears_controller_and_debris"
	var controller := world._cosmetic_damage_controller
	c.check(controller.debris_count() > 0, "debris exists before teardown")
	world.set_process(false)
	world._exit_tree()
	c.check(world._cosmetic_damage_controller == null, "RaceWorld drops its controller reference")
	c.check(world.get_node_or_null("RaceCosmeticDamageController") == null, "controller leaves the RaceWorld tree")
	c.check(world.simulation.jolt_backend == null, "backend teardown still runs")
	var assemblies := 0
	var debris_roots := 0
	for node in world.find_children("*", "Node3D", true, false):
		if str(node.name).begins_with("CosmeticAssembly_"):
			assemblies += 1
		if str(node.name).begins_with("VisualDebris"):
			debris_roots += 1
	c.equal(assemblies, 0, "no cosmetic assembly remains after teardown")
	c.equal(debris_roots, 0, "no debris root remains after teardown")
	current_scene = null
	return c.result()


func _grid_reset_case() -> Dictionary:
	var c := Case.new()
	c.name = "practice_grid_restart_repairs_and_keeps_debris"
	var target := _new_world(true, true)
	if target == null:
		c.check(false, "practice fixture could not be created")
		return c.result()
	c.check(await _settle_world(target), SETTLE_CHECK)
	if not target._initialized or not target.setup_error.is_empty() or target.simulation == null \
			or target.simulation.jolt_backend == null or target._cosmetic_damage_controller == null:
		c.check(false, "practice Jolt world initializes with a cosmetic controller")
		await _release_world(target)
		return c.result()
	c.check(target._initialized and target.setup_error.is_empty(), "practice Jolt world initializes")
	for _tick in range(181):
		target.advance_fixed_tick()
	target.advance_fixed_tick(Command.create(0.0, 1.0))
	var controller := target._cosmetic_damage_controller
	var car_id := str(controller.snapshot()["cars"].keys()[0])
	var event := _event_for(target, car_id, "lab.grid", target.simulation.jolt_backend.last_result.tick_index)
	var outcome := target.simulation.jolt_backend.impact_feed.ledger.publish(event)
	c.check(outcome.is_published(), "grid fixture event is committed to the feed ledger")
	var report := RaceImpactFeed.Report.new()
	report.published.append(outcome.event)
	target.simulation.jolt_backend.last_impact_report = report
	target._refresh_cosmetic_event_view()
	target._sync_cosmetic_event_poses()
	target._consume_committed_cosmetic_impacts()
	c.equal(controller.debris_count(), 1, "grid fixture creates debris")
	var old_backend := target.simulation.jolt_backend
	target._restart_practice()
	c.equal(target.attempt_id, 2, "practice restart starts a new attempt")
	c.check(target.simulation.jolt_backend != old_backend, "practice restart installs a new backend")
	c.equal(_condition(controller, car_id), "intact", "grid restart repairs the car")
	c.equal(controller.debris_count(), 1, "grid restart preserves earlier debris")
	c.check(target.last_step_error.is_empty(), "grid restart has no step error")
	await _release_world(target)
	return c.result()


func _disabled_case() -> Dictionary:
	var c := Case.new()
	c.name = "disabled_has_no_cosmetic_presentation"
	var report := world.cosmetic_development_report()
	c.check(not report["enabled"], "development integration remains opt-in")
	c.check(not report["active"], "disabled race has no controller")
	c.check(world.get_node_or_null("RaceCosmeticDamageController") == null, "disabled race has no controller node")
	var assemblies := 0
	var debris_roots := 0
	for node in world.find_children("*", "Node3D", true, false):
		if str(node.name).begins_with("CosmeticAssembly_"):
			assemblies += 1
		if str(node.name).begins_with("VisualDebris"):
			debris_roots += 1
	c.equal(assemblies, 0, "disabled race has no cosmetic assembly")
	c.equal(debris_roots, 0, "disabled race has no debris root")
	return c.result()


func _reset_visual_fixture() -> void:
	world._cosmetic_damage_controller.reset_all()
	world._cosmetic_damage_controller.clear_debris()
	world._cosmetic_impact_tick = -1
	world._cosmetic_impact_ids_in_tick.clear()


func _event_for(target: RaceWorld, car_id: String, event_id: String, tick: int) -> Impact:
	var asset_id := target._cosmetic_asset_id_for(car_id)
	var part := Support.part_record(asset_id, "front_bumper")
	var point := Support.part_local_point(part)
	var car_root := target._car_nodes[car_id] as Node3D
	return Support.make_event(event_id, car_id, tick, 6.0, point, Impact.ContactRegion.FRONT,
		"lab.contact." + event_id, "", Vector3.ZERO, car_root)


func _condition(controller, car_id: String) -> String:
	return str(controller.snapshot()["cars"][car_id]["parts"]["front_bumper"]["condition"])


func _debris_serials(controller) -> Array[int]:
	var serials: Array[int] = []
	for record in controller.snapshot()["debris"]:
		serials.append(int(record["serial"]))
	return serials


func _debris_by_serial(controller) -> Dictionary:
	var records := {}
	for record in controller.snapshot()["debris"]:
		records[int(record["serial"])] = record
	return records


func _array_vector(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))


func _car_values(car) -> Array:
	return [
		car.position_m, car.velocity_m_s, car.heading_rad, car.grounded,
		car.surface_id, car.reverse_engaged, car.reverse_hold_s, car.gear_index,
		car.drift_active, car.drift_timer_s, car.drift_slip_deg,
		car.surge_cooldown_s, car.drafting_active, car.contact_immunity_s,
		car.valid_progress_m,
	]


func _capture_trace() -> Dictionary:
	var sim := world.simulation
	var cars := {}
	var bodies := {}
	for id in sim.cars:
		var runtime = sim.cars[id]
		cars[id] = [
			_car_values(runtime.car), runtime.station_m, runtime.lateral_m,
			runtime.distance_m, runtime.recovery_count, runtime.last_rules,
			runtime.command.steer, runtime.command.throttle, runtime.command.brake,
			runtime.command.handbrake, runtime.executed_command.steer,
			runtime.executed_command.throttle, runtime.executed_command.brake,
			runtime.executed_command.handbrake, runtime.last_planner_telemetry,
		]
		bodies[id] = sim.jolt_backend.body_for(id).body.global_transform
	var state_text := JSON.stringify(sim.state.snapshot(), "", true, true)
	var telemetry_text := JSON.stringify(sim.telemetry, "", true, true)
	var cars_text := JSON.stringify(cars, "", true, true)
	var bodies_text := JSON.stringify(bodies, "", true, true)
	var result: Dictionary = sim._result(false)
	var payload := [state_text, telemetry_text, cars_text, bodies_text, result["digest"], sim.initial_state()]
	return {
		"trace_sha256": Simulation.digest(payload),
		"state_sha256": Simulation.digest(state_text),
		"telemetry_sha256": Simulation.digest(telemetry_text),
		"cars_sha256": Simulation.digest(cars_text),
		"bodies_sha256": Simulation.digest(bodies_text),
		"result_digest": result["digest"],
		"seed": sim.seed_value,
		"race_ticks": sim.state.race_ticks,
		"telemetry_records": sim.telemetry.size(),
		"participants": sim.cars.size(),
	}


func _finish() -> void:
	var checks := 0
	var failures := 0
	for result in results:
		checks += int(result["checks"])
		failures += int(result["checks_failed"])
	var summary := {
		"schema": "roadstorm.cosmetic_race_integration.summary.v1",
		"pass": failures == 0,
		"cosmetic_enabled": cosmetic_enabled,
		"trace": trace,
		"cosmetic": cosmetic_report,
		"cases": results.size(),
		"cases_passed": results.filter(func(row: Dictionary) -> bool: return bool(row["pass"])).size(),
		"checks": checks,
		"checks_failed": failures,
		"case_results": results,
	}
	if not output_path.is_empty():
		var file := FileAccess.open(output_path, FileAccess.WRITE)
		if file == null:
			push_error("cannot write cosmetic race integration summary " + output_path)
			quit(2)
			return
		file.store_string(JSON.stringify(summary, "\t", true, true))
		file.close()
	print("COSMETIC_RACE_INTEGRATION_SUMMARY " + JSON.stringify(summary))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
