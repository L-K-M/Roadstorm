extends SceneTree
## Exercises the real scene transition, input sampling, physics and results.

const BOOT := "res://scenes/boot.tscn"
const MENU := "res://scenes/main_menu.tscn"
const RACE := "res://scenes/race.tscn"
const PREFLIGHT_TICKS := 300
const SPEED_TICK := 600
const MIN_SPEED_M_S := 25.0
const INPUT_SAMPLE_TICKS := 60
const MAX_RACE_TICKS := 39000
const MAX_IDLE_FRAMES := 120
const TEST_CARS := ["car.sparrow", "car.longshot"]

var failures: Array[String] = []
var rows: Array[Dictionary] = []
var checks := 0
var output_dir := ""
var course_limit := 6
var capture_frames := false


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			output_dir = argument.trim_prefix("--output-dir=")
		elif argument.begins_with("--course-limit="):
			course_limit = clampi(int(argument.trim_prefix("--course-limit=")), 1, 6)
	capture_frames = DisplayServer.get_name() != "headless"
	call_deferred("_run")


func _run() -> void:
	if output_dir.is_empty() or DirAccess.make_dir_recursive_absolute(output_dir) != OK:
		printerr("Play check needs a writable --output-dir")
		quit(2)
		return
	change_scene_to_file(BOOT)
	var menu := await _await_scene(MENU)
	_check(menu != null, "boot reaches the actual menu")
	if menu == null:
		_finish()
		return
	var option := _course_options(menu)
	_check(option != null and option.item_count == 6, "six courses available from the menu")
	if option == null or option.item_count != 6:
		_finish()
		return
	var course_ids: Array[String] = []
	for index in course_limit:
		course_ids.append(str(option.get_item_metadata(index)))
	for course_id in course_ids:
		for car_id in TEST_CARS:
			var returned := await _play_race(course_id, car_id)
			if not returned:
				_finish()
				return
	_finish()


func _play_race(course_id: String, car_id: String) -> bool:
	var label := "%s %s" % [course_id, car_id]
	var image_name := "%s-%s" % [course_id.get_slice(".", 1), car_id.get_slice(".", 1)]
	var menu := current_scene
	var track_profile := ProfileSchemaV2.default_profile()
	track_profile["cups"]["cup.coastal"] = {"completed_event_ids": ["cadence-fixture-riviera"], "points": 10, "roster": []}
	track_profile["unlocked_car_ids"].append("car.longshot")
	track_profile["upgrades"]["car.longshot"] = track_profile["upgrades"]["car.sparrow"].duplicate(true)
	var preload_profile := ProfileSchemaV2.seal(track_profile)
	_check(preload_profile.ok, label + " test profile has a valid Longshot award")
	if not preload_profile.ok:
		return false
	menu._apply_profile(preload_profile.profile)
	menu._publish_profile_snapshot(false)
	# This race-cadence lab does not award progression for a synthetic driver.
	menu._guest = true
	var courses := _course_options(menu)
	if not _select(courses, course_id):
		_check(false, label + " course menu selection")
		return false
	var next_course := courses.get_item_text((courses.selected + 1) % courses.item_count)
	var cars := menu.get_node_or_null("Center/Panel/Content/RaceCourses/Car") as OptionButton
	if not _select(cars, car_id):
		_check(false, label + " car menu selection")
		return false
	var enter := menu.get_node_or_null("Center/Panel/RaceGrayboxButton") as Button
	if enter == null or enter.disabled:
		_check(false, label + " race button enabled")
		return false
	enter.pressed.emit()
	var world := (await _await_scene(RACE)) as RaceWorld
	_check(world != null and world._initialized, label + " playable race initializes")
	if world == null or not world._initialized:
		return false
	var identity := world.ownership_report()
	_check(identity["course_id"] == course_id and identity["human_car_id"] == car_id, label + " selected content reached gameplay")
	_check_live_presentation(world, label)
	var initial_map: Dictionary = world._minimap.snapshot()

	var row := {
		"course_id": course_id, "car_id": car_id, "recoveries_first_300_ticks": -1,
		"speed_at_600_m_s": -1.0, "ai_finishers": 0, "human_status": "unfinished",
		"input_physics_ticks": 0, "step_error": "", "results_buttons": [],
	}
	rows.append(row)
	_set_throttle(true)
	var prior_advanced := world._ticks_advanced
	var idle_frames := 0
	var ticks_contiguous := true
	var captured_running := false
	while not world.simulation.state.is_finished and world._ticks_advanced < MAX_RACE_TICKS:
		await process_frame
		var advanced := world._ticks_advanced
		if advanced == prior_advanced:
			idle_frames += 1
		else:
			ticks_contiguous = ticks_contiguous and advanced == prior_advanced + 1
			idle_frames = 0
		prior_advanced = advanced
		if not world.last_step_error.is_empty() or idle_frames >= MAX_IDLE_FRAMES:
			break
		var tick: int = world.simulation.state.race_ticks
		var runtime: RaceSimulation.CarRuntime = world.simulation.cars[world.HUMAN_ID]
		if tick == INPUT_SAMPLE_TICKS and row["input_physics_ticks"] == 0:
			row["input_physics_ticks"] = tick if runtime.command.throttle > 0.99 else -1
			_set_throttle(false)
			world.set_lab_driver(true)
		if tick == PREFLIGHT_TICKS:
			row["recoveries_first_300_ticks"] = runtime.recovery_count
		if tick == SPEED_TICK:
			row["speed_at_600_m_s"] = runtime.car.speed_m_s()
			var running_map: Dictionary = world._minimap.snapshot()
			_check(running_map["update_count"] > initial_map["update_count"]
				and running_map["markers"] != initial_map["markers"], label + " minimap follows committed movement")
			if capture_frames and not captured_running:
				captured_running = true
				_queue_capture(image_name + "-running")
	_set_throttle(false)
	row["step_error"] = world.last_step_error
	_check(row["step_error"].is_empty(), label + " shared physics path accepts racing ticks")
	_check(ticks_contiguous, label + " one simulation tick per active frame")
	_check(row["input_physics_ticks"] == INPUT_SAMPLE_TICKS, label + " physical W reaches the human command")
	_check(row["recoveries_first_300_ticks"] == 0, label + " no early mechanical recovery")
	_check(float(row["speed_at_600_m_s"]) >= MIN_SPEED_M_S, label + " reaches 25 m/s at ten seconds")
	_check(world.simulation.state.is_finished, label + " race finishes before the bounded tick limit")
	var participant := world.simulation.state.participant(world.HUMAN_ID)
	for entry in world.simulation.state.results()["entries"]:
		if entry["participant_id"] == world.HUMAN_ID:
			row["human_status"] = entry["status"]
		elif not entry["is_human"] and entry["status"] == "finished":
			row["ai_finishers"] += 1
	_check(row["human_status"] == "finished" and participant.finish_tick >= 0, label + " human finishes within the race rules")
	for button in world._buttons.get_children():
		if button is Button and not button.is_queued_for_deletion():
			row["results_buttons"].append(button.text)
	var expected_buttons := ["Rematch (R)", "Race " + next_course, "Return to Menu (Esc)"]
	_check(row["results_buttons"] == expected_buttons, label + " results offer rematch, next course and menu")
	_check(not world._status.text.begins_with("GRID"), label + " status does not return to GRID after results")
	_check(not world._minimap.visible, label + " race minimap clears the results view")
	if capture_frames:
		await _capture(image_name + "-results")
	print("PLAY_CHECK_RACE ", JSON.stringify(row))
	if not world.return_to_menu():
		# A failed run may need teardown even though results were never shown.
		change_scene_to_file(MENU)
	var returned := (await _await_scene(MENU)) != null
	_check(returned, label + " returns to the menu")
	return returned


func _check_live_presentation(world: RaceWorld, label: String) -> void:
	var map := world._minimap.snapshot()
	var human_markers := 0
	for marker: Dictionary in map["markers"]:
		if marker["is_human"] and marker["participant_id"] == world.HUMAN_ID and marker["slot"] == 0:
			human_markers += 1
	_check(map["has_course"] and map["closed"] and map["markers"].size() == 8
		and human_markers == 1 and world._minimap.visible, label + " map presents the course and all eight roster places")
	var paints := {}
	var intact := true
	for node: MeshInstance3D in world._car_nodes.values():
		if node.get_meta(&"visual_kind") != "starter_lod":
			continue
		var paint_key := "%s:%s" % [node.get_meta(&"mesh_path"), node.get_meta(&"paint_index", -1)]
		intact = intact and node.material_override == null and not paints.has(paint_key)
		paints[paint_key] = true
	_check(intact and paints.size() >= 7, label + " starter body paints preserve other surfaces and distinguish identical models")
	_check(world._status.get_theme_font("font") == FlowScene.font(), label + " race status uses the road sign font")


func _await_scene(path: String) -> Node:
	for _frame in range(240):
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null


func _course_options(menu: Node) -> OptionButton:
	return menu.get_node_or_null("Center/Panel/Content/RaceCourses/Course") as OptionButton


func _select(option: OptionButton, identity: String) -> bool:
	if option == null or option.disabled:
		return false
	for index in option.item_count:
		if option.get_item_metadata(index) == identity:
			option.select(index)
			option.item_selected.emit(index)
			return true
	return false


func _set_throttle(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_W
	event.pressed = pressed
	Input.parse_input_event(event)


func _queue_capture(name: String) -> void:
	_capture.call_deferred(name)


func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var saved := image != null and not image.is_empty() and image.save_png(output_dir.path_join(name + ".png")) == OK
	_check(saved, name + " frame captured")


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("PLAY_CHECK_FAIL ", message)


func _finish() -> void:
	var summary := {
		"schema": "roadstorm.play_check.v1",
		"checks": checks, "failures": failures, "pass": failures.is_empty(),
		"renderer": DisplayServer.get_name(), "capture_frames": capture_frames,
		"rows": rows,
	}
	var file := FileAccess.open(output_dir.path_join("result.json"), FileAccess.WRITE)
	if file == null:
		printerr("Play-check result could not be saved")
		quit(2)
		return
	file.store_string(JSON.stringify(summary, "\t") + "\n")
	file.close()
	print("PLAY_CHECK_SUMMARY ", JSON.stringify(summary))
	quit(0 if failures.is_empty() else 1)
