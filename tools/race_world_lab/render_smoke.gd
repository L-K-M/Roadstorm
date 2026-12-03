extends SceneTree
## Compatibility-renderer traversal: race -> finish -> rematch, with captures.

const RaceScene := preload("res://scenes/race.tscn")

var output_dir := ""
var viewport: SubViewport
var world: RaceWorld
var captures: Array[Dictionary] = []
var failures: Array[String] = []
## Window focus is outside this harness's control, and RaceWorld now pauses on
## focus loss. Count and clear such pauses so captures still show a race.
var focus_resumes := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="):
			output_dir = arg.trim_prefix("--output-dir=")
	if output_dir.is_empty():
		push_error("render_smoke requires --output-dir")
		quit(2)
		return
	var error := DirAccess.make_dir_recursive_absolute(output_dir)
	if error != OK:
		push_error("cannot create output directory")
		quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	viewport = SubViewport.new()
	viewport.name = "RaceWorldSmokeViewport"
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.own_world_3d = true
	root.add_child(viewport)
	world = RaceScene.instantiate() as RaceWorld
	viewport.add_child(world)
	await process_frame
	await process_frame
	world.set_physics_process(false)
	if not world.setup_error.is_empty():
		failures.append("setup: " + world.setup_error)
		_finish()
		return
	await _capture("01-grid")
	_resume_after_focus_pause()
	for tick in range(240):
		world.advance_fixed_tick()
	await _capture("02-race-running")
	_resume_after_focus_pause()
	world.set_lab_driver(true)
	var guard := 0
	while not world.simulation.state.is_finished and guard < 18000:
		world.advance_fixed_tick()
		guard += 1
	if guard >= 18000 or not world.simulation.state.is_finished:
		failures.append("automated race did not finish")
	if world.flow.snapshot()["state_name"] != "results":
		failures.append("finish did not enter results")
	if not world._results.visible:
		failures.append("results panel is not visible")
	await _capture("03-finish-results")
	if not world.rematch():
		failures.append("rematch refused")
	if world.attempt_id != 2 or world.simulation.state.phase != 0:
		failures.append("rematch identity/grid mismatch")
	await _capture("04-rematch-grid")
	_finish()


func _resume_after_focus_pause() -> void:
	if world.paused and world.flow.snapshot()["state_name"] == "racing":
		focus_resumes += 1
		world.toggle_pause()


func _capture(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		failures.append(label + ": empty image")
		return
	if image.get_size() != Vector2i(1280, 720):
		failures.append(label + ": wrong image size")
	var colors := {}
	for y in range(0, image.get_height(), 24):
		for x in range(0, image.get_width(), 24):
			var pixel := image.get_pixel(x, y)
			var key := "%02x%02x%02x" % [pixel.r8, pixel.g8, pixel.b8]
			colors[key] = true
	if colors.size() < 12:
		failures.append(label + ": insufficient color variation (%d)" % colors.size())
	var path := output_dir.path_join(label + ".png")
	if image.save_png(path) != OK:
		failures.append(label + ": capture save failed")
	var render_info := Viewport.RenderInfoType.RENDER_INFO_TYPE_VISIBLE
	var objects := viewport.get_render_info(render_info, Viewport.RENDER_INFO_OBJECTS_IN_FRAME)
	var draws := viewport.get_render_info(render_info, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	if objects < 8 or draws < 8:
		failures.append(label + ": insufficient rendered objects/draws")
	var ownership := world.ownership_report()
	if int(ownership["course_instances"]) != 1:
		failures.append(label + ": rendered world does not own exactly one course")
	if int(ownership["simulations"]) != 1 or int(ownership["cars"]) != 8:
		failures.append(label + ": rendered world simulation/roster mismatch")
	if int(ownership["cameras"]) != 1 or int(ownership["current_cameras"]) != 1:
		failures.append(label + ": rendered world camera mismatch")
	if int(ownership["physics_objects"]) != 0:
		failures.append(label + ": kinematic graybox contains physics objects")
	if str(ownership.get("course_look_palette_id", "")) != "riviera_run":
		failures.append(label + ": selected course palette is not applied")
	captures.append({"capture": label, "path": path, "colors": colors.size(), "objects": objects, "draw_calls": draws, "ownership": ownership})


func _finish() -> void:
	var passed := failures.is_empty()
	var rendering_method := "gl_compatibility"
	if RenderingServer.has_method("get_current_rendering_method"):
		rendering_method = str(RenderingServer.call("get_current_rendering_method"))
	if rendering_method != "gl_compatibility":
		passed = false
		failures.append("unexpected rendering method: " + rendering_method)
	var summary := {"schema": "roadstorm.race_world_render_smoke.v1", "pass": passed,
		"renderer": RenderingServer.get_video_adapter_name(), "rendering_method": rendering_method, "captures": captures,
		"failures": failures, "focus_resumes": focus_resumes, "source_sha": OS.get_environment("RACEWORLD_SOURCE_SHA")}
	print("RACE_WORLD_RENDER_SMOKE ", JSON.stringify(summary))
	var file := FileAccess.open(output_dir.path_join("summary.json"), FileAccess.WRITE)
	if file == null:
		quit(2)
		return
	file.store_string(JSON.stringify(summary, "  ", false, true))
	file.close()
	quit(0 if passed else 1)
