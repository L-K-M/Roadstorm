extends SceneTree
const Car := preload("res://src/simulation/car_state.gd")

class QuietWorld extends "res://src/presentation/race_world.gd":
	func _initialize_audio() -> bool:
		return true

class CountingCar extends Car:
	var forward_calls := 0
	var lateral_calls := 0
	func forward_speed_m_s() -> float:
		forward_calls += 1
		return super.forward_speed_m_s()
	func lateral_speed_m_s() -> float:
		lateral_calls += 1
		return super.lateral_speed_m_s()

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures.append(label)
		printerr("OBSERVATION_SPEED_FAIL ", label)

func _run() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.set_script(QuietWorld)
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world._teardown_audio()
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "race initializes")
		_finish()
		return
	var sim = world.simulation
	var ranking: Array = sim.state.ranking()
	var id: String = ranking[0]
	var runtime = sim.cars[id]
	var prior_car = runtime.car
	var counted := CountingCar.new()
	counted.assign_from(prior_car)
	counted.heading_rad = 0.417
	counted.velocity_m_s = Vector2(-3.25, 17.75)
	runtime.car = counted
	var participant = sim.state.participant(id)
	var observation = sim._observation(participant, runtime, ranking)
	check(observation.is_valid(), "finite observation is valid")
	check(observation.neighbors.size() > 0, "traffic exercises neighbor calculations")
	check(counted.forward_calls == 1, "ego forward projection computed once")
	check(counted.lateral_calls == 1, "ego lateral projection computed once")
	var forward := Vector2(sin(counted.heading_rad), cos(counted.heading_rad))
	var right := Vector2(forward.y, -forward.x)
	var expected_forward := counted.velocity_m_s.dot(forward)
	var expected_lateral := counted.velocity_m_s.dot(right)
	check(observation.ego_speed_m_s == expected_forward and observation.ego_lateral_speed_m_s == expected_lateral,
		"ego projections match independently calculated components")
	for neighbor in observation.neighbors:
		var other = sim.cars[neighbor.participant_id]
		var other_forward := Vector2(sin(other.car.heading_rad), cos(other.car.heading_rad))
		var other_right := Vector2(other_forward.y, -other_forward.x)
		check(neighbor.rel_forward_speed_m_s == other.car.velocity_m_s.dot(other_forward) - expected_forward,
			"neighbor forward velocity stays exact: " + neighbor.participant_id)
		check(neighbor.rel_lateral_speed_m_s == other.car.velocity_m_s.dot(other_right) - expected_lateral,
			"neighbor lateral velocity stays exact: " + neighbor.participant_id)
	var other_id: String = observation.neighbors[0].participant_id
	var other = sim.cars[other_id]
	var prior_velocity: Vector2 = other.car.velocity_m_s
	other.car.velocity_m_s = Vector2(NAN, 0.0)
	var invalid_neighbor = sim._observation(participant, runtime, ranking)
	check(not invalid_neighbor.is_valid(), "nonfinite neighbor velocity remains invalid")
	other.car.velocity_m_s = prior_velocity
	var stations := {}
	var ego_station: float = sim.jolt_backend.body_for(id).projection_station_s
	for ranked_id in ranking:
		if ranked_id == id:
			continue
		var item = sim.jolt_backend.body_for(str(ranked_id))
		stations[ranked_id] = item.projection_station_s
		item.projection_station_s = ego_station + 100.0
	var empty_observation = sim._observation(participant, runtime, ranking)
	check(empty_observation.is_valid() and empty_observation.neighbors.is_empty(),
		"zero-neighbor observation stays valid")
	sim.jolt_backend.body_for(other_id).projection_station_s = ego_station + 70.0
	var edge_observation = sim._observation(participant, runtime, ranking)
	check(edge_observation.neighbors.size() == 1 and edge_observation.neighbors[0].participant_id == other_id,
		"neighbor exactly at the distance limit remains included")
	sim.jolt_backend.body_for(other_id).projection_station_s = ego_station + 70.01
	var beyond_observation = sim._observation(participant, runtime, ranking)
	check(beyond_observation.neighbors.is_empty(), "neighbor beyond the limit remains excluded")
	for ranked_id in stations:
		sim.jolt_backend.body_for(str(ranked_id)).projection_station_s = stations[ranked_id]
	counted.velocity_m_s = Vector2(NAN, 0.0)
	var invalid_ego = sim._observation(participant, runtime, ranking)
	check(not invalid_ego.is_valid(), "nonfinite ego velocity remains invalid")
	runtime.car = prior_car
	sim.jolt_backend.shutdown()
	sim.jolt_backend = null
	if is_instance_valid(world.camera_rig):
		world.camera_rig.clear_target()
	world.simulation = null
	world._teardown_audio()
	world.queue_free()
	await create_timer(0.15).timeout
	call_deferred("_finish")

func _finish() -> void:
	print("OBSERVATION_SPEED_SUMMARY ", JSON.stringify({"checks": checks, "failed": failures.size(), "failures": failures, "pass": failures.is_empty()}))
	quit(0 if failures.is_empty() else 1)
