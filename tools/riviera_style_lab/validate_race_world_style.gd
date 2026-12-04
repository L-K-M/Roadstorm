extends SceneTree
## Real RaceWorld checks for the normal eight-car solo style entry.

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := load("res://scenes/race.tscn") as PackedScene
	var world := scene.instantiate() as RaceWorld
	world.event_config = EventConfig.default_config()
	world.event_config.laps = 1
	root.add_child(world)
	current_scene = world
	world.set_physics_process(false)
	_check(world._initialized and world.last_step_error.is_empty(), "normal Quick Race starts")
	if world._initialized:
		_check(world.simulation.cars.size() == 8, "the actual solo grid has eight entrants")
		_check(world.simulation.cars[RaceWorld.HUMAN_ID].style_state != null,
			"the solo human receives style state")
		var generators := 0
		for runtime: RaceSimulation.CarRuntime in world.simulation.cars.values():
			generators += 1 if runtime.style_state != null else 0
		_check(generators == 1, "only the solo driver owns style state")
		_check(world._solo_profile_session == null, "the test has no writable profile")
		_check(world.return_to_menu(), "real scene closes through normal menu return")
		await process_frame
		await process_frame
	else:
		current_scene = null
		world.queue_free()
		await process_frame
	print("RIVIERA_STYLE_WORLD ", JSON.stringify({"checks": _checks, "failures": _failures}))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(detail)
