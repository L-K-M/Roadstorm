extends "res://tools/race_backend_runtime_lab/runtime_lab.gd"
## Real Jolt recovery-hold regression. Does not measure performance.

class FailingHoldBackend extends RaceJoltBackend:
	func _recover_invalid_world(id: String) -> String:
		var provisional := body_for(id).body.global_transform
		provisional.origin.x += 10.0
		body_for(id).body.global_transform = provisional
		return "injected anchor validation failure"


func _run() -> void:
	var world := _instantiate()
	await process_frame
	await physics_frame
	await physics_frame
	var ready := world._initialized and sim_setup_ok(world)
	_check(ready, "real Jolt race initialized")
	if not ready:
		_shutdown_world(world)
		_finish()
		return
	var sim: RaceSimulation = world.simulation
	for _tick in range(181):
		world.advance_fixed_tick()
	_check(sim.state.phase == RaceState.Phase.RUNNING, "race entered running phase")
	var backend: RaceJoltBackend = sim.jolt_backend
	var item: RaceJoltBackend.CarBody = backend.body_for(world.HUMAN_ID)
	item.recovery_hold_ticks = 12
	var first_tick := sim.state.race_ticks
	var first_recoveries: int = sim.cars[world.HUMAN_ID].recovery_count
	world.advance_fixed_tick()
	_check(world.last_step_error.is_empty() and sim.state.race_ticks == first_tick + 1,
		"unmoved held body advances normally")
	_check(sim.cars[world.HUMAN_ID].recovery_count == first_recoveries, "unmoved hold does not invent a recovery")
	var shifted := item.body.global_transform
	shifted.origin.x += 0.05
	item.body.global_transform = shifted
	item.recovery_hold_ticks = 2
	var shifted_before: int = sim.cars[world.HUMAN_ID].recovery_count
	world.advance_fixed_tick()
	_check(world.last_step_error.is_empty() and sim.cars[world.HUMAN_ID].recovery_count == shifted_before + 1 \
		and backend.last_invalid_world_recoveries.count(world.HUMAN_ID) == 1,
		"a small external movement during hold restores a validated anchor")
	_check(item.body.global_transform == item.last_safe_transform, "small movement restores the validated anchor")
	_check(item.recovery_hold_ticks == 11, "displacement restarts the recovery hold")
	var target := _overlap_target(world)
	_check(is_finite(target.x), "real static overlap target available")
	if not is_finite(target.x):
		_shutdown_world(world)
		await process_frame
		_finish()
		return
	var invalid := item.body.global_transform
	invalid.origin = target
	item.body.global_transform = invalid
	item.recovery_hold_ticks = 12
	var before_distance: float = sim.cars[world.HUMAN_ID].distance_m
	var before_tick := sim.state.race_ticks
	var before_participant := sim.state.participant(world.HUMAN_ID).to_dictionary()
	var before_station: float = sim.cars[world.HUMAN_ID].station_m
	var before_recoveries: int = sim.cars[world.HUMAN_ID].recovery_count
	world.advance_fixed_tick()
	var recovered := world.last_step_error.is_empty() and sim.state.race_ticks == before_tick + 1
	_check(recovered, "static overlap during hold is recovered before tick commit: " + world.last_step_error)
	_check(sim.cars[world.HUMAN_ID].recovery_count == before_recoveries + 1
		and backend.last_invalid_world_recoveries.count(world.HUMAN_ID) == 1,
		"displaced held body records one invalid-world recovery")
	_check(item.body.global_transform == item.last_safe_transform, "static overlap restores the validated anchor")
	_check(sim.cars[world.HUMAN_ID].distance_m == before_distance
		and sim.cars[world.HUMAN_ID].station_m == before_station,
		"repairing held body preserves distance and station")
	var after_participant := sim.state.participant(world.HUMAN_ID).to_dictionary()
	_check(after_participant["progress_m"] == before_participant["progress_m"]
		and after_participant["lap_index"] == before_participant["lap_index"]
		and after_participant["next_gate_index"] == before_participant["next_gate_index"],
		"repairing held body preserves participant progress, lap and next gate")
	if recovered:
		for _tick in range(15):
			world.advance_fixed_tick()
		_check(world.last_step_error.is_empty() and sim.state.race_ticks == before_tick + 16,
			"race advances after the held-body recovery")
		_check(sim.cars[world.HUMAN_ID].recovery_count == before_recoveries + 1,
			"subsequent ordinary hold ticks do not repeat recovery")
	_shutdown_world(world)
	await process_frame
	await process_frame
	await _failure_case()
	_finish()


func _failure_case() -> void:
	var world := _instantiate()
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or not sim_setup_ok(world):
		_check(false, "failure control initializes")
		_shutdown_world(world)
		return
	var sim: RaceSimulation = world.simulation
	for _tick in range(181):
		world.advance_fixed_tick()
	var original: RaceJoltBackend = sim.jolt_backend
	var failing := FailingHoldBackend.new(sim)
	failing.bodies = original.bodies
	failing.route = original.route
	failing.motion = original.motion
	failing.impact_feed = original.impact_feed
	failing.setup_error = original.setup_error
	sim.jolt_backend = failing
	var item: RaceJoltBackend.CarBody = failing.body_for(world.HUMAN_ID)
	var displaced := item.body.global_transform
	displaced.origin.x += 0.05
	item.body.global_transform = displaced
	item.recovery_hold_ticks = 2
	var safe_before := item.last_safe_transform
	var tick_before := sim.state.race_ticks
	var count_before: int = sim.cars[world.HUMAN_ID].recovery_count
	var result := sim._step_tick({})
	_check(not bool(result.get("ok", false)) and str(result.get("error", "")).contains("held-body recovery refused"),
		"failed anchor validation refuses the tick")
	_check(item.body.global_transform == displaced, "failed held recovery restores the pre-attempt body pose")
	_check(item.last_safe_transform == safe_before and item.recovery_hold_ticks == 2,
		"failed held recovery preserves safe anchor and hold")
	_check(sim.state.race_ticks == tick_before and sim.cars[world.HUMAN_ID].recovery_count == count_before,
		"failed held recovery does not advance the race or recovery count")
	_shutdown_world(world)
	await process_frame
	await process_frame
