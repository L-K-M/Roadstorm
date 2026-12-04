extends SceneTree

const RACE_PATH := "res://scenes/race.tscn"
const WorldScript := preload("res://src/presentation/race_world.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const MotionTick := preload("res://src/race/race_motion_tick.gd")
const WorldPhysics := preload("res://src/race/race_world_physics.gd")
const MotorBody := preload("res://src/simulation/motor_body_adapter.gd")
const Command := preload("res://src/simulation/driver_command.gd")
const HULL := Vector3(1.8, 1.0, 3.8)
const RUN_TICKS := 120

var checks := 0
var failures: Array[String] = []
var output_path := ""
var disable_feed := false
var measurements := {}

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("RACE_IMPACT_FAIL ", label)

func _value(key: String, fallback := "") -> String:
	for argument in OS.get_cmdline_user_args():
		if str(argument).begins_with(key + "="):
			return str(argument).trim_prefix(key + "=")
	return fallback

func _instantiate() -> WorldScript:
	var world := load(RACE_PATH).instantiate() as WorldScript
	world.backend_mode = WorldScript.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	return world

func _car_values(car) -> Array:
	return [
		car.position_m, car.velocity_m_s, car.heading_rad, car.grounded,
		car.surface_id, car.reverse_engaged, car.reverse_hold_s, car.gear_index,
		car.drift_active, car.drift_timer_s, car.drift_slip_deg,
		car.surge_cooldown_s, car.drafting_active, car.contact_immunity_s,
		car.valid_progress_m,
	]

func _capture_trace(sim, world: WorldScript) -> Dictionary:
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

func _retain_real_impact(sim, world: WorldScript) -> void:
	var temp := Node3D.new()
	temp.name = "ImpactLifecycleWitness"
	world.add_child(temp)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = Vector3(1000.5, 0.5, 1000)
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(1, 3, 10)
	wall_shape.shape = wall_box
	wall.add_child(wall_shape)
	temp.add_child(wall)
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	body.basis = MotorBodyAdapter.basis_from_heading(PI * 0.5)
	body.position = Vector3(997.5, 0.5, 1000)
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = HULL
	shape_node.shape = shape
	body.add_child(shape_node)
	temp.add_child(body)
	await physics_frame
	await physics_frame
	var input := MotionTick.CarInput.new()
	input.id = "lifecycle.car"
	input.body = body
	input.hull_shape = shape
	input.tick_start_transform = body.global_transform
	input.proposed_transform = Transform3D(body.basis, Vector3(999.5, 0.5, 1000))
	input.proposed_velocity_m_s = Vector3(30, 0, 0)
	input.mass_kg = 1200
	input.start_heading_rad = PI * 0.5
	input.proposed_heading_rad = PI * 0.5
	var config := WorldPhysics.Config.new()
	config.static_collision_mask = 1
	config.hull_size_m = HULL
	var typed: Array[MotionTick.CarInput] = [input]
	var result: MotionTick.Result = MotionTick.new(config).tick(typed, sim.state.race_ticks + 1)
	_check(result.ok and not result.wall_witnesses.is_empty(), "lifecycle real Jolt wall witness committed: %s" % result.reason)
	var retained_before: int = sim.jolt_backend.impact_feed.ledger.event_count()
	var report: RaceImpactFeed.Report = sim.jolt_backend.impact_feed.accept(result)
	_check(report.published.size() == 1 and sim.jolt_backend.impact_feed.ledger.event_count() == retained_before + 1, "lifecycle real impact retained before restart: published=%d before=%d after=%d coalesced=%d refusals=%s" % [report.published.size(), retained_before, sim.jolt_backend.impact_feed.ledger.event_count(), report.coalesced, str(report.refused)])
	temp.queue_free()
	await physics_frame
	await physics_frame
	var restarted: Dictionary = sim.state.restart()
	_check(bool(restarted.get("ok", false)) and sim.state.phase == Simulation.RaceState.Phase.GRID, "RaceState restart entered grid")
	for _tick in range(180):
		world.advance_fixed_tick()
	_check(sim.state.phase == Simulation.RaceState.Phase.RUNNING, "restart countdown reached running")
	_check(sim.jolt_backend.impact_feed.ledger.event_count() == 0, "countdown lifecycle reset cleared retained impacts")
	_check(sim.jolt_backend.last_impact_report == null, "countdown lifecycle reset cleared last impact report")
	sim.jolt_backend.shutdown()
	_check(sim.jolt_backend.impact_feed == null, "backend shutdown released impact feed")

func _run() -> void:
	output_path = _value("--output")
	disable_feed = _value("--disable-feed", "0") == "1"
	var world := _instantiate()
	await process_frame
	await physics_frame
	await physics_frame
	var setup_ok := world._initialized and world.setup_error.is_empty()
	_check(setup_ok, "real RaceWorld Jolt scene initialized: " + world.setup_error)
	if not setup_ok:
		_finish()
		return
	var sim: Simulation = world.simulation
	var backend := sim.jolt_backend
	_check(backend != null and backend.setup_error.is_empty(), "RaceSimulation owns explicit Jolt backend")
	if backend == null:
		_finish()
		return
	if disable_feed:
		backend.impact_feed = null
		backend.last_impact_report = null
	for _tick in range(181):
		world.advance_fixed_tick()
	_check(sim.state.phase == Simulation.RaceState.Phase.RUNNING and world.last_step_error.is_empty(), "countdown completed without step error")
	for tick in range(RUN_TICKS):
		var steer := 0.0 if tick < 60 else 1.0
		world.advance_fixed_tick(Command.create(steer, 1.0))
		if not world.last_step_error.is_empty():
			_check(false, "running tick refused: " + world.last_step_error)
			break
	_check(sim.state.race_ticks >= RUN_TICKS, "full RaceSimulation advanced requested running ticks")
	var trace := _capture_trace(sim, world)
	_check(trace["participants"] == 8 and trace["telemetry_records"] >= RUN_TICKS, "full eight-car trace captured")
	var feed_published := 0
	var feed_refused := 0
	if backend.impact_feed != null:
		feed_published = backend.impact_feed.ledger.published_count
		feed_refused = backend.impact_feed.ledger.refused_count
	_check(disable_feed or backend.impact_feed != null, "feed-enabled run retained feed instance")
	if not disable_feed:
		await _retain_real_impact(sim, world)
	world.queue_free()
	await process_frame
	await process_frame
	measurements = {
		"trace": trace,
		"disable_feed": disable_feed,
		"feed_published_before_lifecycle": feed_published,
		"feed_refused_before_lifecycle": feed_refused,
		"checks": checks,
		"failures": failures,
		"pass": failures.is_empty(),
	}
	if not output_path.is_empty():
		var file := FileAccess.open(output_path, FileAccess.WRITE)
		_check(file != null, "integration output opened")
		if file != null:
			file.store_string(JSON.stringify(measurements, "\t", true, true))
			file.close()
	print("RACE_SIMULATION_IMPACT_SUMMARY " + JSON.stringify(measurements))
	_finish()

func _finish() -> void:
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
