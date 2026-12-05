extends "res://tools/race_backend_runtime_lab/runtime_lab.gd"
## A synthetic blocked-motion result exercises real Jolt race rules.
class BlockedMotion extends RaceMotionTick:
	var target_id := ""
	var velocity := Vector3.ZERO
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
			car.final_velocity_m_s = velocity if input.id == target_id else Vector3.ZERO
			var segment := RaceMotionTick.TravelSegment.new()
			segment.phase = RaceMotionTick.PHASE_TRAVEL
			segment.from_transform = input.tick_start_transform
			segment.to_transform = input.tick_start_transform
			car.ordered_segments.append(segment)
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
	sim.cars[human].distance_m = 5.0
	var placement_error := backend.place_on_route(human, 5.0, 0.0)
	_check(placement_error.is_empty(), "on-course placement succeeds")
	sim.state.participant(human)._progress_m = 5.0
	var item: RaceJoltBackend.CarBody = backend.body_for(human)
	item.recovery_hold_ticks = 0
	var before_position := item.body.global_position
	var before_recoveries: int = sim.cars[human].recovery_count
	var fake := BlockedMotion.new(backend.motion.world_config, backend.motion.resolver_config)
	fake.target_id = human
	fake.velocity = backend._frame_at_station(5.0)["forward"] * 12.0
	backend.motion = fake
	for i in range(220):
		var result: Dictionary = sim._step_tick({})
		if not bool(result.get("ok", false)):
			_check(false, "blocked tick commits: " + str(result.get("error", "")))
			break
	var recovery_count: int = sim.cars[human].recovery_count - before_recoveries
	_check(recovery_count > 0, "blocked car is recovered despite nonzero motor velocity")
	print("CORRECTION_STALL_OBSERVATION ", JSON.stringify({"recovery_count": recovery_count,
		"body_displacement_m": item.body.global_position.distance_to(before_position), "synthetic_motion": true}))
	_shutdown_world(world)
	await process_frame
	await process_frame
	_finish()
