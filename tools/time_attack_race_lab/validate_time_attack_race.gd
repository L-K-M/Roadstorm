extends SceneTree

const MENU := "res://scenes/main_menu.tscn"
const RACE := "res://scenes/race.tscn"
const DEFAULT_COURSE := "course.riviera_run"

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	change_scene_to_file(MENU)
	var menu := await _scene(MENU)
	_check(menu != null, "main menu opens")
	if menu == null:
		_finish()
		return
	menu._save_button.pressed.emit()
	var before := ProfileSession.new().load()
	_check(before.ok, "Time Attack begins with a saved profile")
	var courses := menu.get_node("Center/Panel/Content/RaceCourses/Course") as OptionButton
	var cars := menu.get_node("Center/Panel/Content/RaceCourses/Car") as OptionButton
	var course := DEFAULT_COURSE
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--course="):
			course = argument.trim_prefix("--course=")
	_select(courses, course)
	_select(cars, "car.longshot")
	var button := menu.get_node("Center/Panel/TimeAttackButton") as Button
	button.pressed.emit()
	_check(current_scene == menu and menu._car_status.text.contains("garage"), "locked reward car refuses Time Attack")
	_select(cars, "car.balanced_starter")
	button.pressed.emit()
	var world := (await _scene(RACE)) as RaceWorld
	_check(world != null and world._initialized, "Time Attack launches through the actual menu")
	if world == null or not world._initialized:
		_finish()
		return
	world.set_physics_process(false)
	_check(world._active_event.course_id == course, "the selected course reaches the race")
	var identity := world._time_attack_identity()
	var legacy_identity := identity.duplicate()
	legacy_identity["handling_revision"] = world._human_car["revision"]
	_check(TimeAttackRecords.key_for_validated_identity(identity) != TimeAttackRecords.key_for_validated_identity(legacy_identity),
		"the playable drift rules keep older personal bests and ghosts in their original namespace")
	# Routes longer than 64 gates are covered by tools/time_attack_lab; the
	# reshaped 0.2.0 Stormpeak is shorter, so check the full route instead.
	var route_size: int = world._time_attack.session.snapshot()["route_gate_indices"].size()
	_check(route_size > 2 and route_size == world.simulation.progress.gates.size(),
		"Time Attack opens the selected course's complete gate route")
	_check(world.simulation.cars.size() == 1 and world._active_event.mode == "time_attack", "Time Attack launches without opponents")
	_check(world.simulation.cars[world.HUMAN_ID].distance_m <= -80.0, "car spawns with a real approach before the seam")
	_check(world._time_attack.session.snapshot()["lap_start_us"] == -1, "flying clock has not started in the grid")
	_check(world._time_attack.session.snapshot()["medal_status"] == "ready", "exact course source and stock recipe bind measured medals")
	_check(world._flow_button_texts().has("Restart Run (R)"), "race offers a restart action")
	for _tick in 240:
		world.advance_fixed_tick(DriverCommand.create(0.0, 1.0, 0.0, 0.0))
	world._on_button("restart_time_attack")
	_check(world.attempt_id == 2 and world.simulation.cars[world.HUMAN_ID].distance_m <= -80.0,
		"restart discards the attempt and restores the run-up")
	var saw_flying := false
	var pause_checked := false
	for _tick in 39000:
		if world.flow.snapshot()["state"] == GameFlow.State.RESULTS or not world.last_step_error.is_empty():
			break
		world.advance_fixed_tick(world._lab_command())
		if not saw_flying and world._time_attack.session.state == TimeAttackSession.State.RUNNING:
			saw_flying = true
			var timed := world._time_attack.session.snapshot()
			_check(float(timed["lap_start_us"]) > 0.0 and timed["accepted_gate_indices"] == [0],
				"first forward seam crossing starts the flying clock")
			world._update_status()
			_check(world._status.text.contains("GOLD") and world._status.text.contains("SILVER") and world._status.text.contains("BRONZE"),
				"measured targets are visible before the finish")
			world.toggle_pause()
			world.advance_fixed_tick(DriverCommand.create(0.0, 1.0, 0.0, 0.0))
			pause_checked = world._time_attack.session.snapshot()["clock_us"] == timed["clock_us"] and world.paused
			world.toggle_pause()
	_check(saw_flying and pause_checked, "pause freezes only the running race clock")
	var timed_result := world._time_attack.session.snapshot()
	var result: Dictionary = world.flow.snapshot()["accepted_result"]
	_check(world.last_step_error.is_empty(), "real gate feed accepts consecutive race ticks")
	_check(timed_result["state"] == "completed", "legal flying lap reaches Time Attack results")
	_check(result.get("mode_name", "") == "time_attack" and result.get("reward_eligible") == false and result.get("outcome") == GameFlow.Outcome.COMPLETED,
		"accepted Time Attack result is complete and grants no credit")
	_check(int(timed_result["lap_time_us"]) > 0 and int(timed_result["lap_start_us"]) > 0
		and is_equal_approx(float(result.get("elapsed_ms", -1)), float(roundi(float(timed_result["lap_time_us"]) / 1000.0))),
		"displayed time uses only the timed lap after the run-up")
	_check(timed_result["medal_status"] == "ready" and world._results.text.contains("Medal  "),
		"finished stock Comet run displays its earned medal")
	_check(world._results.visible and world._flow_button_texts().has("Retry (R)"), "Time Attack results offer a fresh run")
	var persisted := ProfileSession.new().load()
	_check(persisted.ok and persisted.generation == before.generation + 1,
		"faster lap advances the existing profile generation")
	_check(persisted.ok and persisted.profile["records"].size() == 1 and persisted.profile["credits"] == 0,
		"a new time writes a real profile record with no credits")
	if persisted.ok and not persisted.profile["records"].is_empty():
		var record: Dictionary = persisted.profile["records"].values()[0]
		_check(record["time_ms"] == result["elapsed_ms"] and record["car_id"] == "car.balanced_starter",
			"persisted personal best matches the accepted flying lap and car")
		var ghosts: Dictionary = persisted.profile["ghost_index"]
		_check(ghosts.size() == 1, "persisted record publishes one ghost index")
		if ghosts.size() == 1:
			var loaded := TimeAttackGhostStore.new().load(ghosts.values()[0], timed_result["identity"])
			_check(loaded.ok and loaded.record["tick_rate_hz"] == 20, "published ghost verifies at 20 Hz")
			if loaded.ok:
				var gap_ms := int(record["time_ms"]) - loaded.duration_ms
				_check(gap_ms >= 0 and gap_ms <= 50, "ghost follows the timed lap within one sample of its finish")
		var generation := persisted.generation
		world._save_time_attack_record(timed_result)
		_check(ProfileSession.new().load().generation == generation, "equal lap keeps the saved record generation")
	print("TIME_ATTACK_RACE_DATA ", JSON.stringify({"phase": timed_result["state"], "lap_time_us": timed_result["lap_time_us"],
		"lap_start_us": timed_result["lap_start_us"], "gates": timed_result["accepted_gate_indices"].size(),
		"invalid_reason": timed_result["last_invalidation"], "step_error": world.last_step_error,
		"results_text": world._results.text, "profile_load_code": persisted.code}))
	await _check_playback(world)
	_check_off_edge_crossing(world)
	_check(world.return_to_menu() and (await _scene(MENU)) != null, "Time Attack returns through the real menu")
	_finish()


func _check_playback(world: RaceWorld) -> void:
	if not world.rematch():
		_check(false, "retry after a completed Time Attack")
		return
	_check(world._ghost_playback.is_visible() and not world._ghost_node.visible,
		"retry loads its ghost and hides it during the run-up")
	_check(world._ghost_node.find_children("*", "CollisionShape3D").is_empty(), "ghost cannot collide with the racer")
	for _tick in 920:
		if world._time_attack.session.state != TimeAttackSession.State.RUN_UP:
			break
		world.advance_fixed_tick(world._lab_command())
	_check(world._ghost_node.visible, "matching ghost appears only when the flying lap begins")
	world._on_button("toggle_ghost")
	_check(not world._ghost_node.visible and not world._ghost_enabled, "driver can hide the ghost")
	world._on_button("toggle_ghost")
	_check(world._ghost_node.visible and world._ghost_enabled, "driver can show the same ghost again")
	await _capture_ghost(world)
	world._restart_time_attack()


func _capture_ghost(world: RaceWorld) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with("--capture-dir="):
			continue
		var output := argument.trim_prefix("--capture-dir=")
		for _tick in 84:
			world.advance_fixed_tick(DriverCommand.create(0.0, 0.0, 1.0, 0.0))
		world.snap_presentation()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_check(image != null and image.save_png(output.path_join("time-attack-ghost.png")) == OK,
			"renderer captures the running ghost")


func _check_off_edge_crossing(world: RaceWorld) -> void:
	for _tick in 181:
		world.advance_fixed_tick(DriverCommand.create())
	var runtime: RaceSimulation.CarRuntime = world.simulation.cars[world.HUMAN_ID]
	var edge := world.progress.gate(0).width_m * 0.5
	runtime.distance_m = -0.01
	runtime.station_m = world.progress.lap_length_m - 0.01
	runtime.lateral_m = edge + 0.5
	runtime.car.position_m = Vector2(runtime.lateral_m, runtime.station_m)
	runtime.car.velocity_m_s = Vector2(0.0, 10.0)
	world._time_attack._previous_distance_m = runtime.distance_m
	world._time_attack._previous_lateral_m = runtime.lateral_m
	world.advance_fixed_tick(DriverCommand.create())
	var rejected := world._time_attack.session.snapshot()
	_check(runtime.distance_m > 0.0 and rejected["state"] == "invalid" and rejected["last_invalidation"] == "missed_gate",
		"forward passage outside the actual start gate invalidates the run")
	_check(rejected["accepted_gate_indices"].is_empty() and world._results.visible,
		"off-edge passage earns no time and leaves a retry result")


func _select(option: OptionButton, identity: String) -> void:
	for index in option.item_count:
		if option.get_item_metadata(index) == identity:
			option.select(index)
			option.item_selected.emit(index)
			return


func _scene(path: String) -> Node:
	for _frame in 180:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("TIME_ATTACK_RACE_FAIL ", message)


func _finish() -> void:
	print("TIME_ATTACK_RACE_RESULT ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)
