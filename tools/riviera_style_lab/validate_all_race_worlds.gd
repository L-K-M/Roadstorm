extends SceneTree
## Real eight-car solo Quick Race across every authored drift policy.

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for course_id: String in CourseCatalog.CURRENT_IDS:
		await _check_course(course_id)
	print("ALL_STYLE_RACE_WORLDS ", JSON.stringify({"checks": _checks, "failures": _failures}))
	quit(0 if _failures.is_empty() else 1)


func _check_course(course_id: String) -> void:
	var scene := load("res://scenes/race.tscn") as PackedScene
	var world := scene.instantiate() as RaceWorld
	world.event_config = EventConfig.default_config()
	world.event_config.laps = 1
	world.event_config.course_id = course_id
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
		_check(world._drift_style_zones != null and world._drift_style_zones.course_id() == course_id, "resolved zones match " + course_id)
		_check(world._solo_profile_session == null, "the test has no writable profile")
		_check(_has_solo_menu(world), course_id + " has the ordinary solo race menu")
		world.toggle_pause()
		_check(world.paused and _has_solo_menu(world), course_id + " has the ordinary solo pause menu")
		var closed := world.return_to_menu()
		_check(closed, "real scene closes through normal menu return")
		if closed:
			await scene_changed
			await create_timer(0.30).timeout
			return
	if is_instance_valid(world):
		current_scene = null
		world.queue_free()
		await process_frame


func _has_solo_menu(world: RaceWorld) -> bool:
	var labels := world._flow_button_texts()
	return "Return to Menu (Esc)" in labels and not labels.any(
		func(label: String) -> bool: return "replacement" in label.to_lower() or label.begins_with("Replace P")
	)


func _check(ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(detail)
