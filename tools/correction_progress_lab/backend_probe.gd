extends "res://tools/race_backend_runtime_lab/runtime_lab.gd"
## Real race coordinator and Jolt world, with deterministic synthetic motion results.

class ControlledMotion extends RaceMotionTick:
	var target_id := ""
	var correction := Vector3.ZERO
	var step_index := 0

	func tick(cars: Array[RaceMotionTick.CarInput], tick_index: int,
			probe_override: CarContactWorldProbe = null) -> RaceMotionTick.Result:
		var out := RaceMotionTick.Result.new()
		out.ok = true
		out.status = RaceMotionTick.Status.COMMITTED
		out.tick_index = tick_index
		for input in cars:
			var car := RaceMotionTick.CarResult.new()
			car.id = input.id
			car.status = RaceMotionTick.Status.COMMITTED
			car.start_transform = input.tick_start_transform
			car.proposed_transform = input.proposed_transform
			car.final_transform = input.tick_start_transform
			car.final_velocity_m_s = Vector3.ZERO
			var segment := RaceMotionTick.TravelSegment.new()
			segment.from_transform = input.tick_start_transform
			segment.to_transform = input.tick_start_transform
			segment.phase = RaceMotionTick.PHASE_TRAVEL
			if input.id == target_id and step_index in [0, 2]:
				var motion := correction if step_index == 0 else correction * 0.75
				segment.phase = RaceMotionTick.PHASE_CORRECTION if step_index == 0 else RaceMotionTick.PHASE_TRAVEL
				segment.to_transform.origin += motion
				segment.motion_m = motion
				car.final_transform = segment.to_transform
				if step_index == 0:
					car.accepted_correction_m = motion
				else:
					car.accepted_travel_m = motion
				car.accepted_displacement_m = motion
				input.body.global_transform = car.final_transform
			car.ordered_segments.append(segment)
			out.cars.append(car)
		step_index += 1
		return out

func _run() -> void:
	var control_only := OS.get_cmdline_user_args().has("--controls-only")
	var world := _instantiate()
	await process_frame
	await physics_frame
	await physics_frame
	_check(world._initialized and sim_setup_ok(world), "real Jolt world initialized")
	if not world._initialized or not sim_setup_ok(world):
		_shutdown_world(world)
		_finish()
		return
	var sim: RaceSimulation = world.simulation
	for i in range(181):
		world.advance_fixed_tick()
	_check(sim.state.phase == sim.RaceState.Phase.RUNNING, "race reaches running state")
	var backend: RaceJoltBackend = sim.jolt_backend
	var human: String = world.HUMAN_ID
	var item: RaceJoltBackend.CarBody = backend.body_for(human)
	sim.cars[human].distance_m = 5.0
	var placement_error := backend.place_on_route(human, 5.0, 0.0)
	_check(placement_error.is_empty(), "on-course test placement succeeds: " + placement_error)
	sim.cars[human].distance_m = 5.0
	sim.cars[human].station_m = 5.0
	sim.cars[human].lateral_m = 0.0
	sim.cars[human].car.position_m = Vector2(0.0, 5.0)
	sim.state.participant(human)._progress_m = 5.0
	item.recovery_hold_ticks = 0
	item.projection_valid = false
	var stationary_start: float = sim.cars[human].distance_m
	var initial_projection = backend.route.project(stationary_start, item.body.global_position)
	_check(initial_projection.get_ok(), "target begins on projectable route")
	var direction: Vector3 = backend._frame_at_station(sim.cars[human].station_m)["forward"]
	var fake := ControlledMotion.new(backend.motion.world_config, backend.motion.resolver_config)
	fake.target_id = human
	fake.correction = direction * 0.2
	backend.motion = fake
	var before_distance: float = sim.cars[human].distance_m
	var before_progress: float = sim.state.participant(human).progress_m
	var bridge := RaceTrainingBridge.new()
	bridge.simulation = sim
	bridge.training_id = human
	var reward_before: Dictionary = bridge._training_record(sim._logical_ticks())
	var result: Dictionary = sim._step_tick({})
	_check(bool(result.get("ok", false)), "controlled correction tick commits: " + str(result.get("error", "")))
	var after_distance: float = sim.cars[human].distance_m
	var after_progress: float = sim.state.participant(human).progress_m
	var telemetry: Dictionary = sim.cars[human].last_rules.get("physics", {})
	var corrected_projection = backend.route.project(after_distance, item.body.global_position)
	_check(corrected_projection.get_ok() and corrected_projection.station_s > initial_projection.station_s + 0.05,
		"controlled correction moves the physical projection forward")
	var published: RaceMotionTick.CarResult = backend.last_result.car_for(human)
	_check(published != null and published.ordered_segments.size() == 1 and published.ordered_segments[0].phase == RaceMotionTick.PHASE_CORRECTION,
		"motion result contains one correction and no travel")
	var observation: ClassicPlanner.ClassicObservation = sim._observation(sim.state.participant(human), sim.cars[human], sim.state.ranking())
	_check(not observation.neighbors.is_empty(), "traffic observation has a nearby neighbor")
	if not observation.neighbors.is_empty():
		var neighbor: ClassicPlanner.Neighbor = observation.neighbors[0]
		var other_item: RaceJoltBackend.CarBody = backend.body_for(neighbor.participant_id)
		var expected_gap := other_item.projection_station_s - item.projection_station_s
		_check(absf(neighbor.route_gap_m - expected_gap) < 0.00001, "traffic observation uses physical route gap")
	var traffic_snapshot: Dictionary = bridge._snapshot_now()
	var ego_snapshot: Dictionary = bridge._ego_snapshot(sim.cars[human])
	_check(absf(float(traffic_snapshot[human].get("physical_distance", NAN)) - item.projection_station_s) < 0.00001,
		"learning traffic history records physical route distance")
	_check(absf(bridge._traffic_distance(ego_snapshot) - item.projection_station_s) < 0.00001,
		"learning ego snapshot retains physical route distance")
	_check(absf(float(traffic_snapshot[human]["distance"]) - before_distance) < 0.00001,
		"learning reward history retains credited distance")
	var learned_observation: Dictionary = bridge.observation()
	var learned_ids: Array = learned_observation.get("neighbor_ids", [])
	_check(not learned_ids.is_empty(), "learning observation has a nearby neighbor")
	if not learned_ids.is_empty():
		var learned_id := str(learned_ids[0])
		var learned_gap := backend.body_for(learned_id).projection_station_s - item.projection_station_s
		var features: Array = learned_observation["feature_vector"]
		_check(absf(float(features[27]) - clampf(learned_gap / 70.0, -1.0, 1.0)) < 0.00001,
			"learning neighbor feature uses physical route gap")
	var reward_v1: Dictionary = bridge.reward_for([], reward_before.duplicate(true))
	var reward_v2: Dictionary = bridge.reward_for_v2([sim.telemetry.back()], reward_before.duplicate(true))
	if not control_only:
		_check(absf(after_distance - before_distance) < 0.00001, "correction does not increase race distance")
		_check(absf(after_progress - before_progress) < 0.00001, "correction does not increase participant progress")
		_check(absf(float(reward_v1["components"]["progress"])) < 0.00001, "v1 reward excludes correction")
		_check(absf(float(reward_v2["components"]["progress"])) < 0.00001, "v2 reward excludes correction")
	var next_result: Dictionary = sim._step_tick({})
	_check(bool(next_result.get("ok", false)), "stationary follow-up tick commits: " + str(next_result.get("error", "")))
	var next_distance: float = sim.cars[human].distance_m
	if not control_only:
		_check(absf(next_distance - before_distance) < 0.00001, "stationary follow-up does not award delayed correction")
	var travel_result: Dictionary = sim._step_tick({})
	_check(bool(travel_result.get("ok", false)), "subsequent travel tick commits: " + str(travel_result.get("error", "")))
	var travel_distance: float = sim.cars[human].distance_m
	if not control_only:
		_check(absf((travel_distance - before_distance) - 0.15) < 0.002,
			"following travel earns its own movement without correction credit")
	if not observation.neighbors.is_empty():
		var neighbor_id: String = observation.neighbors[0].participant_id
		var neighbor_item: RaceJoltBackend.CarBody = backend.body_for(neighbor_id)
		var neighbor_runtime = sim.cars[neighbor_id]
		neighbor_item.projection_station_s = item.projection_station_s + 0.1
		neighbor_runtime.lateral_m = sim.cars[human].lateral_m
		neighbor_runtime.distance_m = sim.cars[human].distance_m + 20.0
		var physically_near := sim._proximity_pairs()
		var found_near := false
		for pair in physically_near:
			if pair.has(human) and pair.has(neighbor_id):
				found_near = true
		_check(found_near, "proximity detects physically near cars even when credits differ")
		neighbor_item.projection_station_s = item.projection_station_s + 20.0
		neighbor_runtime.distance_m = sim.cars[human].distance_m + 0.1
		var physically_far := sim._proximity_pairs()
		var found_far := false
		for pair in physically_far:
			if pair.has(human) and pair.has(neighbor_id):
				found_far = true
		_check(not found_far, "proximity rejects physically distant cars even when credits match")
	print("CORRECTION_BACKEND_OBSERVATION ", JSON.stringify({"before_distance_m": before_distance,
		"after_distance_m": after_distance, "next_distance_m": next_distance, "travel_distance_m": travel_distance,
		"before_progress_m": before_progress, "after_progress_m": after_progress,
		"physical_station_before": initial_projection.station_s,
		"physical_station_after": corrected_projection.station_s, "v1_progress_reward": reward_v1["components"]["progress"],
		"v2_progress_reward": reward_v2["components"]["progress"], "synthetic_motion": true,
		"live_jolt_backend": true, "control_only": control_only}))
	_shutdown_world(world)
	await process_frame
	await process_frame
	_finish()
