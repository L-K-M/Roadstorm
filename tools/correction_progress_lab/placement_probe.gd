extends "res://tools/race_backend_runtime_lab/runtime_lab.gd"
## Real Jolt placement with an injected rejection of new static anchors.
class FallbackBackend extends RaceJoltBackend:
	func _install_safe_anchor(item: RaceJoltBackend.CarBody, pose: Transform3D) -> bool:
		if pose.origin.distance_to(item.last_safe_transform.origin) > 0.05:
			return false
		return super._install_safe_anchor(item, pose)

class FailingPlacementBackend extends RaceJoltBackend:
	func _place_initial_or_recovery(id: String, station: float, lateral: float, p_placement: InitialPlacement) -> String:
		var item := body_for(id)
		var shifted := item.body.global_transform
		shifted.origin.x += 10.0
		item.body.global_transform = shifted
		return "injected placement failure"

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
	var original: RaceJoltBackend = sim.jolt_backend
	var human: String = world.HUMAN_ID
	sim.cars[human].distance_m = 5.0
	var error := original.place_on_route(human, 5.0, 0.0)
	_check(error.is_empty(), "initial safe anchor placed: " + error)
	var item: RaceJoltBackend.CarBody = original.body_for(human)
	var anchor := item.last_safe_transform
	var backend := FallbackBackend.new(sim)
	backend.bodies = original.bodies
	backend.route = original.route
	backend.motion = original.motion
	backend.impact_feed = original.impact_feed
	backend.setup_error = original.setup_error
	sim.jolt_backend = backend
	var before_distance: float = sim.cars[human].distance_m
	var fallback_error := backend.place_on_route(human, 6.0, 0.0)
	_check(fallback_error.is_empty(), "blocked request restores safe anchor")
	_check(item.body.global_transform == anchor, "body uses previous safe anchor")
	var actual = backend.route.project(item.projection_station_s, item.body.global_position)
	_check(actual.get_ok(), "accepted body can be projected")
	if actual.get_ok():
		_check(absf(item.projection_station_s - actual.station_s) < 0.00001,
			"physical cursor matches accepted fallback")
		_check(absf(sim.cars[human].station_m - sim._station_for(sim.progress, actual.station_s)) < 0.00001,
			"runtime station matches accepted fallback")
	_check(sim.cars[human].distance_m <= before_distance + 0.00001,
		"fallback cannot award progress")
	var failing := FailingPlacementBackend.new(sim)
	failing.bodies = backend.bodies
	failing.route = backend.route
	failing.motion = backend.motion
	failing.impact_feed = backend.impact_feed
	failing.setup_error = backend.setup_error
	sim.jolt_backend = failing
	var before_refusal := item.body.global_transform
	var before_anchor := item.last_safe_transform
	var refusal := failing.place_on_route(human, 6.0, 0.0)
	_check(refusal == "injected placement failure", "placement failure is reported")
	_check(item.body.global_transform == before_refusal, "failed placement preserves body pose")
	_check(item.last_safe_transform == before_anchor, "failed placement preserves safe anchor")
	print("CORRECTION_PLACEMENT_OBSERVATION ", JSON.stringify({"cursor": item.projection_station_s,
		"actual": actual.station_s if actual.get_ok() else null,
		"runtime_station": sim.cars[human].station_m, "distance": sim.cars[human].distance_m,
		"injected_rejection": true}))
	_shutdown_world(world)
	await process_frame
	await process_frame
	_finish()
