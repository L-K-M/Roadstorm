extends "res://tools/jolt_ranking_reuse_lab/runtime_trace_lab.gd"
## Real Jolt world from an open course; observed start behavior only.
func _build_course() -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string(
		"res://tools/course_progress_lab/fixtures/course_progress_open_straight.json"))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "course_parse"}
	var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "course_sample"}
	var framed: Dictionary = RoadFrames.build_open_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return {"ok": false, "error": "course_frames"}
	var baked: Dictionary = Baker.bake(framed["frame_table"], {
		"strip": {"max_segments_per_chunk": 1024},
		"progress": {"grid_columns": 3, "grid_rows": 2, "grid_column_spacing_m": 2.5,
			"grid_row_spacing_m": 3.0, "grid_max_slots": 6},
	})
	if not bool(baked.get("ok", false)):
		return {"ok": false, "error": "course_bake: " + str(baked.get("error", ""))}
	return {"ok": true, "scene": baked["scene"]}

func _run() -> void:
	var course := _build_course()
	if not bool(course.get("ok", false)):
		printerr("OPEN_JOLT_SETUP_FAIL ", course)
		quit(2)
		return
	var scene: Baker.SceneDescription = course["scene"]
	var built := _build_sim(scene.progress)
	if not bool(built.get("ok", false)):
		printerr("OPEN_JOLT_SETUP_FAIL ", built)
		quit(2)
		return
	var sim: RaceSimulation = built["simulation"]
	var world := _make_world(scene)
	if not bool(world.get("ok", false)):
		printerr("OPEN_JOLT_SETUP_FAIL ", world)
		quit(2)
		return
	var attached: Dictionary = sim.attach_jolt_backend(world["world"])
	if not bool(attached.get("ok", false)):
		printerr("OPEN_JOLT_SETUP_FAIL ", attached)
		world["viewport"].queue_free()
		quit(2)
		return
	var backend: RaceJoltBackend = attached["backend"]
	backend.install_bodies(world["host"])
	await process_frame
	await physics_frame
	await physics_frame
	await physics_frame
	var rows := []
	for id in IDS:
		var item: RaceJoltBackend.CarBody = backend.body_for(id)
		var position := item.body.global_position
		var projection = backend.route.project(item.projection_station_s, position)
		rows.append({"id": id, "distance": sim.cars[id].distance_m,
			"position": [position.x, position.y, position.z], "projection_ok": projection.get_ok(),
			"projection_error": projection.error})
	var started: Dictionary = sim.state.begin_countdown()
	var step: Dictionary = sim._step_tick({}) if bool(started.get("ok", false)) and backend.setup_error.is_empty() else {}
	print("OPEN_JOLT_OBSERVATION ", JSON.stringify({"setup_error": backend.setup_error,
		"rows": rows, "first_step": step, "real_jolt_world": true}))
	var separated := backend.body_for(IDS[0]).body.global_position.distance_to(backend.body_for(IDS[3]).body.global_position) > 2.0
	var valid := backend.setup_error.is_empty() and separated and bool(step.get("ok", false))
	backend.shutdown()
	world["viewport"].queue_free()
	await process_frame
	quit(0 if valid else 1)
