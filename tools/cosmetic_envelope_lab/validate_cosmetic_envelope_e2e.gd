extends SceneTree

const RACE_PATH := "res://scenes/race.tscn"
const WorldScript := preload("res://src/presentation/race_world.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const Command := preload("res://src/simulation/driver_command.gd")
const Reducer := preload("res://src/presentation/cosmetic_damage_state.gd")
const MotionTick := preload("res://src/race/race_motion_tick.gd")
const WorldPhysics := preload("res://src/race/race_world_physics.gd")
const MODES := ["exact_front", "rear", "underbody"]
const RECORDED_LOCAL := Vector3(-0.200001, 0.174883, -1.90035677)
const RECORDED_SEVERITY := 11.346160888671875
const PROVISIONAL_TOLERANCE_M := 0.05

var results: Array[Dictionary] = []
var output_path := ""
var cosmetic_enabled := true


func _initialize() -> void:
	call_deferred("_run")


func _argument(prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if str(argument).begins_with(prefix):
			return str(argument).trim_prefix(prefix)
	return ""


func _check(case_result: Dictionary, condition: bool, message: String) -> void:
	case_result["checks"] = int(case_result["checks"]) + 1
	if not condition:
		case_result["failures"].append(message)


func _near(case_result: Dictionary, actual: float, expected: float, tolerance: float, message: String) -> void:
	_check(case_result, is_finite(actual) and is_finite(expected) and absf(actual - expected) <= tolerance,
		"%s (got %.12f expected %.12f tolerance %.12f)" % [message, actual, expected, tolerance])


func _equal(case_result: Dictionary, actual: Variant, expected: Variant, message: String) -> void:
	_check(case_result, actual == expected, "%s (got %s expected %s)" % [message, str(actual), str(expected)])


func _new_world() -> RaceWorld:
	var scene := load(RACE_PATH) as PackedScene
	if scene == null:
		return null
	var created := scene.instantiate() as RaceWorld
	if created == null:
		return null
	created.backend_mode = WorldScript.BackendMode.JOLT
	created.cosmetic_damage_development_enabled = cosmetic_enabled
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
	current_scene = null
	target._exit_tree()
	target.queue_free()
	for _frame in range(5):
		await process_frame
	OS.delay_msec(250)


func _run() -> void:
	output_path = _argument("--output=")
	cosmetic_enabled = _argument("--cosmetic-enabled=") != "0"
	for mode in MODES:
		var result := await _run_mode(mode)
		result["pass"] = result["failures"].is_empty()
		results.append(result)
	var checks := 0
	var failures := 0
	for result in results:
		checks += int(result["checks"])
		failures += int(result["failures"].size())
	var summary := {
		"schema": "roadstorm.cosmetic_envelope_e2e.summary.v1",
		"pass": failures == 0,
		"cosmetic_enabled": cosmetic_enabled,
		"modes": results.size(),
		"checks": checks,
		"checks_failed": failures,
		"case_results": results,
		"source_sha256": {
			"reducer": FileAccess.get_sha256("res://src/presentation/cosmetic_damage_state.gd"),
			"controller": FileAccess.get_sha256("res://src/presentation/cosmetic_damage_controller.gd"),
			"entry": FileAccess.get_sha256("res://tools/cosmetic_envelope_lab/validate_cosmetic_envelope_e2e.gd"),
		},
		"release_inclusion": false,
	}
	if not output_path.is_empty():
		var file := FileAccess.open(output_path, FileAccess.WRITE)
		if file == null:
			push_error("cannot write cosmetic envelope summary " + output_path)
			quit(2)
			return
		file.store_string(JSON.stringify(summary, "\t", true, true))
		file.close()
	print("COSMETIC_ENVELOPE_E2E_SUMMARY " + JSON.stringify(summary))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _run_mode(mode: String) -> Dictionary:
	var case_result := {"mode": mode, "checks": 0, "failures": [], "measurements": {}}
	var target := _new_world()
	if target == null:
		_check(case_result, false, "practice Jolt RaceWorld could not be created")
		return case_result
	var settled := await _settle_world(target)
	if not target._initialized or not target.setup_error.is_empty() or target.simulation == null \
			or target.simulation.jolt_backend == null:
		_check(case_result, false, "practice Jolt RaceWorld initializes: " + target.setup_error)
		await _release_world(target)
		return case_result
	if cosmetic_enabled and target._cosmetic_damage_controller == null:
		_check(case_result, false, "cosmetic controller is active")
		await _release_world(target)
		return case_result
	_check(case_result, settled, "settle frames advance no race tick")
	for _tick in range(181):
		target.advance_fixed_tick()
	var controller := target._cosmetic_damage_controller
	var backend := target.simulation.jolt_backend
	var car_id := target.HUMAN_ID
	var body_item := backend.body_for(car_id)
	var body := body_item.body as CharacterBody3D
	var front_region: Reducer.PartRegion = null
	var rear_region: Reducer.PartRegion = null
	if cosmetic_enabled:
		controller.reset_all()
		controller.clear_debris()
		backend.reset_impact_feed()
		target._cosmetic_impact_tick = -1
		target._cosmetic_impact_ids_in_tick.clear()
		var regions = controller._reducer._cars[car_id].regions
		front_region = _region_by_slot(regions, Reducer.PartSlot.FRONT_BUMPER)
		rear_region = _region_by_slot(regions, Reducer.PartSlot.REAR_BUMPER)
		if front_region == null or rear_region == null:
			_check(case_result, false, "prepared Sparrow front and rear regions load")
			await _release_world(target)
			return case_result
	var clean := _capture_state(controller, backend, car_id, body, front_region, rear_region) if cosmetic_enabled else {}
	if cosmetic_enabled:
		_check(case_result, backend.impact_feed.ledger.event_count() == 0, "feed ledger is empty before fixture")
		_check(case_result, backend.last_impact_report == null, "last impact report is null before fixture")
		_check(case_result, int(clean["debris_count"]) == 0, "debris is empty before fixture")
		_check(case_result, str(clean["front_bumper"]["condition"]) == "intact" \
			and str(clean["rear_bumper"]["condition"]) == "intact", "all prepared parts are intact before fixture")
		_check(case_result, target.last_step_error.is_empty(), "countdown and reset have no step error")
	var ground := _ground_probe(body)
	_near(case_result, float(ground["body_height_above_hit_m"]), 0.55, 0.001,
		"physics body center is half hull plus clearance above Jolt road hit")
	var wall_setup := _place_wall(target, body, mode)
	var wall := wall_setup["wall"] as StaticBody3D
	var shape := wall_setup["shape"] as BoxShape3D
	var wall_aabb := wall.global_transform * AABB(-shape.size * 0.5, shape.size)
	await physics_frame
	await physics_frame
	var before := _capture_state(controller, backend, car_id, body, front_region, rear_region) if cosmetic_enabled else {}
	var consumed_before := target._cosmetic_impact_events_consumed
	var rejected_before := target._cosmetic_impact_events_rejected
	var event: Impact = null
	var report = null
	var published_count := 0
	var ticks_to_event := -1
	for tick in range(600):
		target.advance_fixed_tick(_command_for(mode))
		if not target.last_step_error.is_empty():
			break
		report = backend.last_impact_report
		if report != null and not report.published.is_empty():
			published_count = report.published.size()
			for candidate in report.published:
				if candidate.primary_car_id == car_id:
					event = candidate
					ticks_to_event = tick + 1
					break
			if event != null:
				break
	var after := _capture_state(controller, backend, car_id, body, front_region, rear_region) if cosmetic_enabled else {}
	if cosmetic_enabled:
		target._sync_cosmetic_event_poses()
	var after_committed := _capture_state(controller, backend, car_id, body, front_region, rear_region) if cosmetic_enabled else {}
	var trace := _capture_trace(target)
	case_result["measurements"] = {
		"clean_before_fixture": clean,
		"ground_probe": ground,
		"wall": {
			"instance_id": wall.get_instance_id(),
			"global_transform": _transform_record(wall.global_transform),
			"shape_size": _vector_record(shape.size),
			"world_aabb": _aabb_record(wall_aabb),
			"collision_layer": wall.collision_layer,
			"collision_mask": wall.collision_mask,
		},
		"before_contact": before,
		"after_contact": after,
		"after_committed_pose": after_committed,
		"ticks_to_event": ticks_to_event,
		"published_count": published_count,
		"consumed_delta": target._cosmetic_impact_events_consumed - consumed_before,
		"rejected_delta": target._cosmetic_impact_events_rejected - rejected_before,
		"trace": trace,
	}
	if event == null or report == null or backend.last_result == null:
		case_result["measurements"]["no_event_diagnostics"] = {
			"last_step_error": target.last_step_error,
			"result_status": backend.last_result.status if backend.last_result != null else -1,
			"result_reason": backend.last_result.reason if backend.last_result != null else "missing result",
			"wall_witness_count": backend.last_result.car_for(car_id).wall_witnesses.size() if backend.last_result != null and backend.last_result.car_for(car_id) != null else -1,
			"body_global_transform": _transform_record(body.global_transform),
		}
		_check(case_result, false, "actual Jolt wall contact publishes an event")
		await _release_world(target)
		return case_result
	var result := backend.last_result
	var car_result: MotionTick.CarResult = result.car_for(car_id)
	if car_result == null:
		_check(case_result, false, "committed result contains the primary car")
		await _release_world(target)
		return case_result
	var witness: MotionTick.WallWitness = _matching_witness(car_result, event)
	var segment: WorldPhysics.PathSegment = null
	var segment_index := -1
	if witness != null:
		for index in range(car_result.initial_plan.segments.size()):
			var candidate := car_result.initial_plan.segments[index] as WorldPhysics.PathSegment
			if candidate.contact_point == witness.point_world and candidate.contact_normal == witness.normal_world \
					and candidate.collider_id == witness.collider_id and candidate.shape_index == witness.shape_index:
				segment = candidate
				segment_index = index
				break
	var to_local := Vector3.ZERO
	if segment != null:
		to_local = segment.to_transform.affine_inverse() * event.contact_point_world_m
	var front_distance := 0.0
	if front_region != null:
		front_distance = _point_box_distance(event.contact_point_local_m, front_region.local_min, front_region.local_max)
	var ledger_event := backend.impact_feed.ledger.find_by_id(event.event_id)
	case_result["measurements"]["event"] = _event_record(event)
	case_result["measurements"]["selected_witness"] = _witness_record(witness) if witness != null else {}
	case_result["measurements"]["selected_path_segment"] = _segment_record(segment, segment_index) if segment != null else {}
	case_result["measurements"]["front_distance_m"] = front_distance
	case_result["measurements"]["front_distance_available"] = front_region != null
	case_result["measurements"]["identity"] = {
		"state_tick": target.simulation.state.race_ticks,
		"result_tick": result.tick_index,
		"event_tick": event.tick_index,
		"cosmetic_impact_tick": target._cosmetic_impact_tick,
		"result_status": result.status,
		"result_ok": result.ok,
		"result_rolled_back": result.rolled_back,
		"report_refused": report.refused.duplicate(),
		"ledger_event_count": backend.impact_feed.ledger.event_count(),
		"ledger_payload_matches": ledger_event != null and ledger_event.same_payload(event),
		"expected_event_id": event.contact_id + ":" + car_id,
		"contact_id": event.contact_id,
	}
	_check(case_result, published_count == 1, "one feed event is published")
	if cosmetic_enabled:
		_check(case_result, int(case_result["measurements"]["consumed_delta"]) == 1, "one feed event is consumed")
	else:
		_check(case_result, int(case_result["measurements"]["consumed_delta"]) == 0, "disabled cosmetics consume no feed event")
	_check(case_result, int(case_result["measurements"]["rejected_delta"]) == 0, "no feed event is rejected")
	_check(case_result, report.refused.is_empty(), "impact report has no refusals")
	_check(case_result, car_result.wall_witnesses.size() == 1, "committed car result has one wall witness")
	_check(case_result, backend.impact_feed.ledger.event_count() == 1, "ledger contains exactly one event")
	_check(case_result, witness != null, "selected event point has an exact wall witness")
	_check(case_result, segment != null, "selected witness has an exact initial PathSegment")
	_check(case_result, event.event_id == str(case_result["measurements"]["identity"]["expected_event_id"]), "event identity is derived from the committed contact sequence and car")
	_check(case_result, event.contact_id.begins_with("jolt.contact."), "event has a Jolt contact identity")
	_check(case_result, ledger_event != null and ledger_event.same_payload(event), "ledger retains the exact published payload")
	_check(case_result, event.tick_index == result.tick_index, "event tick equals committed result tick")
	_check(case_result, target.simulation.state.race_ticks == result.tick_index + 1, "post-advance state tick is result tick plus one")
	if cosmetic_enabled:
		_check(case_result, target._cosmetic_impact_tick == result.tick_index, "cosmetic consumer uses the committed result tick")
	else:
		_check(case_result, target._cosmetic_impact_tick == -1, "disabled cosmetics keep no consumer tick")
	_check(case_result, result.ok and result.status == MotionTick.Status.COMMITTED and not result.rolled_back, "motion result is committed and not rolled back")
	if witness != null:
		_check(case_result, event.contact_point_world_m == witness.point_world, "committed world point equals selected Jolt witness")
		_check(case_result, event.contact_normal_world_m.is_equal_approx(witness.normal_world), "event normal equals selected Jolt witness")
		_check(case_result, witness.collider_id == wall.get_instance_id(), "witness collider is the fixture wall")
	if segment != null:
		_check(case_result, segment.contact and segment.fraction < 1.0, "PathSegment records a real fractional contact")
		_check(case_result, event.contact_point_world_m == segment.contact_point, "committed world point equals PathSegment contact point")
		_check(case_result, event.contact_point_local_m.distance_to(to_local) < 0.000001, "event local point uses the accepted contact endpoint")
		_check(case_result, wall_aabb.grow(0.00001).has_point(event.contact_point_world_m), "Jolt witness lies on the fixture wall AABB")
		_check(case_result, segment.collider_id == wall.get_instance_id() and segment.shape_index == witness.shape_index, "PathSegment identifies the fixture wall collider")
	_check(case_result, _transform_close(_transform_record(body.global_transform), _transform_record(car_result.final_transform), 0.000001), "physics body global transform equals committed final transform")
	_check(case_result, _transform_close(_transform_record(body.global_transform), _transform_record(backend.visual_transform(car_id)), 0.000001), "backend visual transform equals physics body global transform")
	_check(case_result, event.severity_m_s > Reducer.SINGLE_DETACH_SEVERITY_M_S, "real contact exceeds the one-hit detach threshold")
	_check_mode(case_result, mode, event, front_distance, after_committed)
	if cosmetic_enabled:
		_check(case_result, _transform_close(after["assembled_visual_global_transform"], after["intact_visual_global_transform"], 0.000001), "interpolated assembled visual global transform equals intact visual global transform")
		_check(case_result, _transform_close(after_committed["intact_visual_global_transform"], after_committed["physics_body_global_transform"], 0.000001), "committed-pose intact visual global transform equals physics body global transform")
		_check(case_result, _transform_close(after_committed["assembled_visual_global_transform"], after_committed["intact_visual_global_transform"], 0.000001), "committed-pose assembled visual global transform equals intact visual global transform")
	await _release_world(target)
	return case_result


func _check_mode(case_result: Dictionary, mode: String, event: Impact, front_distance: float, after: Dictionary) -> void:
	if mode == "exact_front":
		_equal(case_result, event.region, Impact.ContactRegion.FRONT, "recorded fixture keeps front region")
		_near(case_result, event.contact_point_local_m.x, RECORDED_LOCAL.x, 0.00001, "recorded fixture local X reproduces")
		_near(case_result, event.contact_point_local_m.y, RECORDED_LOCAL.y, 0.00001, "recorded fixture local Y reproduces")
		_near(case_result, event.contact_point_local_m.z, RECORDED_LOCAL.z, 0.00001, "frame-corrected recorded fixture local Z reproduces")
		_near(case_result, event.severity_m_s, RECORDED_SEVERITY, 0.0001, "recorded fixture severity reproduces")
		if cosmetic_enabled:
			_near(case_result, front_distance, 0.04262356, 0.000001, "recorded fixture is about 42.624 mm below prepared front box")
			_check(case_result, front_distance <= PROVISIONAL_TOLERANCE_M, "recorded fixture lies within provisional 0.05 m envelope")
			var front_condition := str(after["front_bumper"]["condition"])
			var rear_condition := str(after["rear_bumper"]["condition"])
			var debris := int(after["debris_count"])
			_check(case_result, front_condition == "detached" and rear_condition == "intact" and debris == 1,
				"committed exact_front event detaches only the front bumper and creates one fragment")
	elif mode == "rear":
		_equal(case_result, event.region, Impact.ContactRegion.REAR, "rear control keeps rear region")
		if cosmetic_enabled:
			_check(case_result, str(after["front_bumper"]["condition"]) == "intact" \
				and str(after["rear_bumper"]["condition"]) == "detached" and int(after["debris_count"]) == 1,
				"committed rear event detaches only the rear bumper and creates one fragment")
	elif mode == "underbody":
		_equal(case_result, event.region, Impact.ContactRegion.FRONT, "underbody control keeps front region")
		if cosmetic_enabled:
			_check(case_result, str(after["front_bumper"]["condition"]) == "intact" \
				and str(after["rear_bumper"]["condition"]) == "intact" and int(after["debris_count"]) == 0,
				"committed underbody event selects no prepared part")


func _command_for(mode: String) -> Command:
	if mode == "rear":
		return Command.create(0.0, 0.0, 1.0)
	return Command.create(0.0, 1.0, 0.0)


func _place_wall(target: RaceWorld, body: CharacterBody3D, mode: String) -> Dictionary:
	var forward := (-body.global_basis.z).normalized()
	var up := body.global_basis.y.normalized()
	var center := body.global_position
	var size := Vector3(0.4, 0.3, 0.5)
	match mode:
		"exact_front":
			center += up * 0.325 + forward * 12.0
		"rear":
			center += up * 0.45 - forward * 12.0
		"underbody":
			center += up * -0.25 + forward * 12.0
	var fixture := Node3D.new()
	fixture.name = "CosmeticEnvelopeFixture_" + mode
	target.add_child(fixture)
	var wall := StaticBody3D.new()
	wall.name = "CosmeticEnvelopeWall_" + mode
	wall.collision_layer = 1
	wall.collision_mask = 0
	fixture.add_child(wall)
	wall.global_transform = Transform3D(body.global_basis, center)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	wall.add_child(collision)
	return {"wall": wall, "shape": shape, "center": center, "size": size}


func _ground_probe(body: CharacterBody3D) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.new()
	query.from = body.global_position
	query.to = body.global_position + Vector3.DOWN * 5.0
	query.collision_mask = 1
	query.collide_with_areas = false
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {"hit": false, "body_height_above_hit_m": NAN}
	return {
		"hit": true,
		"position": _vector_record(hit["position"]),
		"normal": _vector_record(hit["normal"]),
		"collider_id": hit["collider_id"],
		"body_height_above_hit_m": body.global_position.y - float(hit["position"].y),
	}


func _capture_state(controller, backend, car_id: String, body: CharacterBody3D, front_region: Reducer.PartRegion, rear_region: Reducer.PartRegion) -> Dictionary:
	var binding = controller._cars[car_id]
	var front_part = binding.parts[Reducer.PartSlot.FRONT_BUMPER]
	var rear_part = binding.parts[Reducer.PartSlot.REAR_BUMPER]
	var snapshot = controller.snapshot()
	var car_snapshot = snapshot["cars"][car_id]
	var front_world = binding.intact_visual.global_transform * AABB(front_region.local_min, front_region.local_max - front_region.local_min)
	var rear_world = binding.intact_visual.global_transform * AABB(rear_region.local_min, rear_region.local_max - rear_region.local_min)
	return {
		"physics_body_global_transform": _transform_record(body.global_transform),
		"backend_visual_transform": _transform_record(backend.visual_transform(car_id)),
		"intact_visual_global_transform": _transform_record(binding.intact_visual.global_transform),
		"assembled_visual_global_transform": _transform_record(binding.assembly.global_transform),
		"intact_visible": binding.intact_visual.visible,
		"assembly_visible": binding.assembly.visible,
		"debris_count": controller.debris_count(),
		"front_bumper": {
			"condition": car_snapshot["parts"]["front_bumper"]["condition"],
			"region_local_min": _vector_record(front_region.local_min),
			"region_local_max": _vector_record(front_region.local_max),
			"prepared_region_world_aabb": _aabb_record(front_world),
			"attached_mesh_world_aabb": _aabb_record(front_part.attached.global_transform * front_part.attached.mesh.get_aabb()),
			"attached_visible": front_part.attached.visible,
		},
		"rear_bumper": {
			"condition": car_snapshot["parts"]["rear_bumper"]["condition"],
			"region_local_min": _vector_record(rear_region.local_min),
			"region_local_max": _vector_record(rear_region.local_max),
			"prepared_region_world_aabb": _aabb_record(rear_world),
			"attached_mesh_world_aabb": _aabb_record(rear_part.attached.global_transform * rear_part.attached.mesh.get_aabb()),
			"attached_visible": rear_part.attached.visible,
		},
	}


func _capture_trace(target: RaceWorld) -> Dictionary:
	var sim := target.simulation
	var cars := {}
	var bodies := {}
	for id in sim.cars:
		var runtime = sim.cars[id]
		cars[id] = [
			runtime.car.position_m, runtime.car.velocity_m_s, runtime.car.heading_rad, runtime.car.grounded,
			runtime.car.surface_id, runtime.car.reverse_engaged, runtime.car.reverse_hold_s, runtime.car.gear_index,
			runtime.car.drift_active, runtime.car.drift_timer_s, runtime.car.drift_slip_deg,
			runtime.car.surge_cooldown_s, runtime.car.drafting_active, runtime.car.contact_immunity_s,
			runtime.car.valid_progress_m, runtime.station_m, runtime.lateral_m, runtime.distance_m,
			runtime.recovery_count, runtime.last_rules, runtime.command.steer, runtime.command.throttle,
			runtime.command.brake, runtime.command.handbrake, runtime.executed_command.steer,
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


func _point_box_distance(point: Vector3, minimum: Vector3, maximum: Vector3) -> float:
	var closest := Vector3(
		clampf(point.x, minimum.x, maximum.x),
		clampf(point.y, minimum.y, maximum.y),
		clampf(point.z, minimum.z, maximum.z)
	)
	return (point - closest).length()


func _region_by_slot(regions, slot: int) -> Reducer.PartRegion:
	for region in regions:
		if int(region.slot) == slot:
			return region as Reducer.PartRegion
	return null


func _matching_witness(car_result: MotionTick.CarResult, event: Impact) -> MotionTick.WallWitness:
	for witness in car_result.wall_witnesses:
		if witness.point_world == event.contact_point_world_m:
			return witness as MotionTick.WallWitness
	return null


func _event_record(event: Impact) -> Dictionary:
	var record := event.to_dict()
	record["region_name"] = Impact.REGION_NAMES[event.region]
	return record


func _witness_record(witness: MotionTick.WallWitness) -> Dictionary:
	return {
		"car_id": witness.car_id,
		"phase": witness.phase,
		"segment_index": witness.segment_index,
		"point_world": _vector_record(witness.point_world),
		"normal_world": _vector_record(witness.normal_world),
		"collider_id": witness.collider_id,
		"shape_index": witness.shape_index,
	}


func _segment_record(segment: WorldPhysics.PathSegment, index: int) -> Dictionary:
	return {
		"index": index,
		"from_transform": _transform_record(segment.from_transform),
		"to_transform": _transform_record(segment.to_transform),
		"motion_m": _vector_record(segment.motion_m),
		"fraction": segment.fraction,
		"contact": segment.contact,
		"contact_point": _vector_record(segment.contact_point),
		"contact_normal": _vector_record(segment.contact_normal),
		"collider_id": segment.collider_id,
		"shape_index": segment.shape_index,
	}


func _vector_record(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


func _transform_record(value: Transform3D) -> Dictionary:
	return {
		"origin": _vector_record(value.origin),
		"basis": [
			_vector_record(value.basis.x),
			_vector_record(value.basis.y),
			_vector_record(value.basis.z),
		],
	}


func _aabb_record(value: AABB) -> Dictionary:
	return {
		"min": _vector_record(value.position),
		"max": _vector_record(value.end),
		"size": _vector_record(value.size),
	}


func _transform_close(left: Dictionary, right: Dictionary, tolerance: float) -> bool:
	var left_origin := Vector3(float(left["origin"][0]), float(left["origin"][1]), float(left["origin"][2]))
	var right_origin := Vector3(float(right["origin"][0]), float(right["origin"][1]), float(right["origin"][2]))
	if left_origin.distance_to(right_origin) > tolerance:
		return false
	for index in range(3):
		var left_axis := Vector3(float(left["basis"][index][0]), float(left["basis"][index][1]), float(left["basis"][index][2]))
		var right_axis := Vector3(float(right["basis"][index][0]), float(right["basis"][index][1]), float(right["basis"][index][2]))
		if left_axis.distance_to(right_axis) > tolerance:
			return false
	return true
