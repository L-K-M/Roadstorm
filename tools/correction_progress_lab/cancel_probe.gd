extends "res://tools/race_backend_runtime_lab/runtime_lab.gd"
## Synthetic net-zero motion through the real Jolt race coordinator.
class CancelMotion extends RaceMotionTick:
	var target_id := ""
	var forward := Vector3.ZERO
	var cancel_enabled := true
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
			var first := RaceMotionTick.TravelSegment.new()
			first.from_transform = input.tick_start_transform
			first.to_transform = input.tick_start_transform
			first.phase = RaceMotionTick.PHASE_TRAVEL
			if input.id == target_id:
				first.to_transform.origin += forward
				first.motion_m = forward
				car.accepted_travel_m = forward
				car.ordered_segments.append(first)
				if cancel_enabled:
					car.accepted_correction_m = -forward
					var second := RaceMotionTick.TravelSegment.new()
					second.phase = RaceMotionTick.PHASE_CORRECTION
					second.from_transform = first.to_transform
					second.to_transform = input.tick_start_transform
					second.motion_m = -forward
					car.ordered_segments.append(second)
				else:
					car.final_transform = first.to_transform
					input.body.global_transform = car.final_transform
			else:
				car.ordered_segments.append(first)
			out.cars.append(car)
		return out

func _run() -> void:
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
	var backend: RaceJoltBackend = sim.jolt_backend
	var human: String = world.HUMAN_ID
	var item: RaceJoltBackend.CarBody = backend.body_for(human)
	sim.cars[human].distance_m = 5.0
	var placement_error := backend.place_on_route(human, 5.0, 0.0)
	_check(placement_error.is_empty(), "on-course placement succeeds: " + placement_error)
	sim.cars[human].distance_m = 5.0
	sim.cars[human].station_m = 5.0
	sim.cars[human].lateral_m = 0.0
	sim.cars[human].car.position_m = Vector2(0.0, 5.0)
	sim.state.participant(human)._progress_m = 5.0
	item.recovery_hold_ticks = 0
	item.projection_valid = false
	var direction: Vector3 = backend._frame_at_station(5.0)["forward"]
	var fake := CancelMotion.new(backend.motion.world_config, backend.motion.resolver_config)
	fake.target_id = human
	fake.forward = direction * 0.2
	backend.motion = fake
	var before_position := item.body.global_position
	var before_distance: float = sim.cars[human].distance_m
	for i in range(4):
		var result: Dictionary = sim._step_tick({})
		_check(bool(result.get("ok", false)), "net-zero tick %d commits" % i)
	var after_distance: float = sim.cars[human].distance_m
	_check(item.body.global_position == before_position, "four correction cycles leave body stationary")
	_check(absf(after_distance - before_distance) < 0.00001,
		"repeated forward travel cancelled by correction earns no distance")
	var cycle_displacement := item.body.global_position.distance_to(before_position)
	var relocate_error := backend.place_on_route(human, 4.0, 0.0)
	_check(relocate_error.is_empty(), "backward relocation succeeds")
	fake.cancel_enabled = false
	var relocation_tick: Dictionary = sim._step_tick({})
	_check(bool(relocation_tick.get("ok", false)), "tick after backward relocation commits")
	var after_relocation: float = sim.cars[human].distance_m
	_check(after_relocation <= after_distance + 0.00001,
		"backward relocation cannot re-earn already credited route")
	print("CORRECTION_CANCEL_OBSERVATION ", JSON.stringify({"after_relocation_m": after_relocation, "before_distance_m": before_distance,
		"after_distance_m": after_distance, "physical_displacement_m": cycle_displacement,
		"cycles": 4, "synthetic_motion": true}))
	_shutdown_world(world)
	await process_frame
	await process_frame
	_finish()
