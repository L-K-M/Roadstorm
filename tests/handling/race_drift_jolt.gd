extends SceneTree
## Focused real RaceWorld/Jolt normal-handbrake drift check.
const WorldScript := preload("res://src/presentation/race_world.gd")
const Command := preload("res://src/simulation/driver_command.gd")
const Phase := preload("res://src/simulation/drift_phase_model.gd")

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world := load("res://scenes/race.tscn").instantiate() as WorldScript
	world.backend_mode = WorldScript.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	var sim: RaceSimulation = world.simulation
	var ready := world._initialized and sim != null and sim.jolt_backend != null and sim.jolt_backend.setup_error.is_empty()
	print("JOLT_DRIFT_SETUP ", ready, " ", world.setup_error)
	if not ready:
		failures += 1
	else:
		print("JOLT_DRIFT_REVISION ", sim.drift_phase_revision)
		for _tick in range(181):
			world.advance_fixed_tick()
		var entered := false
		var max_blend := 0.0
		for tick in range(600):
			# Isolate the phase bridge from the pack proximity safety setback.
			sim.cars[world.HUMAN_ID].drift_contact = false
			var handbrake := 0.0
			if tick == 300 or tick == 301:
				handbrake = 0.8
			world.advance_fixed_tick(Command.create(0.8 if tick >= 300 else 0.0, 1.0, 0.0, handbrake))
			if not world.last_step_error.is_empty():
				print("JOLT_DRIFT_STEP_ERROR ", tick, " ", world.last_step_error)
				failures += 1
				break
			var runtime: RaceSimulation.CarRuntime = sim.cars[world.HUMAN_ID]
			entered = entered or runtime.drift_phase != Phase.Phase.GRIP
			max_blend = maxf(max_blend, runtime.drift_blend)
			if tick >= 298 and tick <= 310:
				print("TRACE ", tick, " phase=", runtime.drift_phase, " blend=", runtime.drift_blend, " speed=", runtime.car.forward_speed_m_s(), " grounded=", runtime.car.grounded, " command=", runtime.executed_command.handbrake)
		print("JOLT_DRIFT_RESULT entered=", entered, " max_blend=", max_blend, " distance=", sim.cars[world.HUMAN_ID].distance_m, " speed=", sim.cars[world.HUMAN_ID].car.forward_speed_m_s(), " recoveries=", sim.cars[world.HUMAN_ID].recovery_count)
		if not entered or max_blend <= 0.0:
			failures += 1
	if sim != null and sim.jolt_backend != null:
		sim.jolt_backend.shutdown()
		sim.jolt_backend = null
	world.simulation = null
	world.queue_free()
	print("JOLT_DRIFT_FAILURES=", failures)
	quit(1 if failures != 0 else 0)
