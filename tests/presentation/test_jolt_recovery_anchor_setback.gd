extends SceneTree
## ci-timeout: 300
## A Jolt recovery whose route anchor is blocked is placed on the route a
## little further back, not at the car's last committed pose. The road
## collision creases at progress samples, and on Alpine Switchback and Canyon
## Voltage a hull placed at the centre just before some samples touches the
## next face. Falling back to the last committed pose there repeated an
## invalid-world recovery hundreds of times when that pose, beside a wall,
## could not be left (2026-12-07 Jolt defects evidence).
## Run with: godot --headless --path <checkout> --script tests/presentation/test_jolt_recovery_anchor_setback.gd

const RACE := preload("res://scenes/race.tscn")
const WorldPhysics := preload("res://src/race/race_world_physics.gd")
## Course, a station inside a blocked centre-anchor band and the car moved.
const CASES := [
	["course.alpine_switchback", 655.8, "sparrow.ai2"],
	["course.canyon_voltage", 1183.6, "slidewinder.ai1"],
]
## How far back the placement may go (the backend tries up to 2 m).
const MAX_SETBACK_M := 2.0
const CENTRE_TOLERANCE_M := 0.5

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	for entry in CASES:
		await _case(str(entry[0]), float(entry[1]), str(entry[2]))
	print("JOLT_RECOVERY_ANCHOR_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	AppQuit.request(self, 0 if failures.is_empty() else 1)


func _case(p_course: String, p_station: float, p_id: String) -> void:
	FlowScene.selected_course_id = p_course
	var event := EventConfig.default_config()
	event.course_id = p_course
	event.seeded_grid = true
	var world := RACE.instantiate() as RaceWorld
	world.backend_mode = RaceWorld.BackendMode.JOLT
	world.event_config = event
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	var initialized := world._initialized and world.simulation != null and world.simulation.jolt_backend != null
	check(initialized, "%s: the Jolt race initializes: %s" % [p_course, world.setup_error])
	if initialized:
		_place(world, p_course, p_station, p_id)
		world.simulation.jolt_backend.shutdown()
	world.queue_free()
	await process_frame


func _place(world: RaceWorld, p_course: String, p_station: float, p_id: String) -> void:
	var sim := world.simulation
	var backend = sim.jolt_backend
	var item = backend.body_for(p_id)
	var runtime: RaceSimulation.CarRuntime = sim.cars[p_id]
	var grid_pose: Transform3D = item.body.global_transform
	check(item.last_safe_transform == grid_pose, "%s: the car's last committed pose is its grid slot" % p_course)
	check(_centre_anchor_blocked(world, item, p_station),
		"%s: precondition: the centre anchor at %.1f m overlaps the road" % [p_course, p_station])
	runtime.distance_m = p_station
	runtime.station_m = p_station
	var error: String = backend.place_on_route(p_id, p_station, 0.0)
	check(error.is_empty(), "%s: the recovery placement succeeds: %s" % [p_course, error])
	check(item.body.global_transform != grid_pose, "%s: the car is not returned to its grid slot" % p_course)
	check(runtime.station_m <= p_station and runtime.station_m >= p_station - MAX_SETBACK_M,
		"%s: the car is placed at most %.1f m behind %.1f m: %.3f m" % [p_course, MAX_SETBACK_M, p_station, runtime.station_m])
	check(absf(runtime.lateral_m) <= CENTRE_TOLERANCE_M, "%s: the car is placed near the centre: %.3f m" % [p_course, runtime.lateral_m])
	check(runtime.distance_m <= p_station, "%s: the placement gains no progress" % p_course)


# The backend's route anchor at (station, 0), checked as the backend checks it.
func _centre_anchor_blocked(world: RaceWorld, item, p_station: float) -> bool:
	var backend = world.simulation.jolt_backend
	var saved: Transform3D = item.body.global_transform
	var pose: Transform3D = backend._route_transform(p_station, 0.0, backend._route_heading(p_station))
	pose.origin.y += 3.0
	var query := PhysicsRayQueryParameters3D.new()
	query.from = pose.origin
	query.to = pose.origin + Vector3.DOWN * 5.0
	query.collision_mask = backend.STATIC_MASK
	var space: PhysicsDirectSpaceState3D = item.body.get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return false
	pose.origin = hit["position"] + Vector3.UP * (0.5 * item.shape.size.y + backend.GROUND_CLEARANCE_M)
	pose.origin.y += backend._planar_footprint_rise(item, pose.basis, hit["normal"])
	item.body.global_transform = pose
	var session := WorldPhysics.Session.new(item.body, item.shape, backend.motion.world_config)
	var blocked := session.plan(pose).status != WorldPhysics.Status.PLANNED
	item.body.global_transform = saved
	return blocked
