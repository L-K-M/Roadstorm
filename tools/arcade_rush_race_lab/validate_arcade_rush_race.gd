extends SceneTree

const MENU := "res://scenes/main_menu.tscn"
const RACE := "res://scenes/race.tscn"
var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file(MENU)
	var menu := await _scene(MENU)
	_check(menu != null, "main menu opens")
	if menu == null:
		_finish()
		return
	menu.get_node("%SaveButton").pressed.emit()
	var profile_before := ProfileSession.new().load()
	_check(profile_before.ok, "Arcade Rush starts with a writable existing profile")
	var cars := menu.get_node("Center/Panel/Content/RaceCourses/Car") as OptionButton
	for index in cars.item_count:
		if cars.get_item_metadata(index) == "car.balanced_starter":
			cars.select(index)
			break
	menu.get_node("%ArcadeRushButton").pressed.emit()
	var race := (await _scene(RACE)) as RaceWorld
	_check(race != null and race._initialized and race._arcade_rush != null, "ordinary menu opens the timed race")
	if race == null or not race._initialized or race._arcade_rush == null:
		if race != null:
			printerr(race.setup_error)
		_finish()
		return
	race.set_physics_process(false)
	_check(race._active_event.mode == "arcade_rush" and race.simulation.cars.size() == 1, "solo stock configuration")
	var gates := race.course_root.get_node_or_null("RushTimingGates")
	_check(gates != null and gates.get_child_count() == 3, "course has three visible timing arches")
	if gates != null:
		var stations := race._arcade_rush.timing_stations()
		for index in range(gates.get_child_count()):
			var marker := gates.get_child(index)
			_check(marker.get_meta(&"station_m") == stations[index], "arch aligns with the timed station")
		_check(gates.find_children("*", "CollisionObject3D", true, false).is_empty(), "timing arches are visual only")
	var race_theme := race._music_player.stream as AudioStreamWAV
	var results_theme := load("res://assets/audio/results_candidate.wav") as AudioStreamWAV
	var timer := race._arcade_rush.timer
	_check(timer.clock_us == 0 and timer.deadline_us > 0, "standing countdown preserves the initial time")
	for tick in 190:
		race.advance_fixed_tick(DriverCommand.create())
	var before_pause := timer.clock_us
	race.toggle_pause()
	race.advance_fixed_tick(DriverCommand.create())
	_check(race.paused and timer.clock_us == before_pause and before_pause > 0, "pause freezes the GO clock")
	race.toggle_pause()
	var captured := false
	for tick in 25000:
		if race.flow.snapshot()["state"] == GameFlow.State.RESULTS or not race.last_step_error.is_empty():
			break
		race.advance_fixed_tick(race._lab_command())
		var distance: float = race.simulation.cars[race.HUMAN_ID].distance_m
		if not captured and distance + 35.0 >= race._arcade_rush.timing_stations()[0]:
			captured = true
			await _capture(race)
	var accepted := race.flow.accepted_result()
	var played_results := race._music_player.stream as AudioStreamWAV
	_check(played_results.data == results_theme.data and played_results != race_theme and not race._music_player.stream_paused,
		"actual classified result switches the same player to the original results theme")
	_check(race._audio_director.is_muted() and played_results.loop_begin == 0 and played_results.loop_end ==
		roundi(results_theme.get_length() * results_theme.mix_rate), "results silence the engines and loop the full soundtrack")
	race.set_audio_focused(false)
	_check(race._music_player.stream_paused, "results music pauses on focus loss")
	race.set_audio_focused(true)
	_check(not race._music_player.stream_paused, "results music resumes on focus gain")
	_check(timer.state == ArcadeRushTimer.State.SUCCEEDED and timer.accepted_gates == [0, 1, 2, 3],
		"real standing lap crosses all three timing gates and the finish")
	_check(accepted.get("mode_name") == "arcade_rush" and accepted.get("reward_eligible") == false,
		"completed run grants no career credits")
	var recorded := ProfileSession.new().load()
	_check(recorded.ok and recorded.generation == profile_before.generation + 1,
		"best time is saved to the existing profile")
	_check(recorded.ok and recorded.profile["credits"] == 0 and recorded.profile["records"].size() == 1,
		"one best time publishes without paying credits")
	if recorded.ok and recorded.profile["records"].size() == 1:
		var record: Dictionary = recorded.profile["records"].values()[0]
		_check(record["time_ms"] == TimeAttackRecords.milliseconds_for(timer.clock_us), "record matches the timed finish")
		_check(str(recorded.profile["records"].keys()[0]).begins_with("ar1."), "standing record has its own key")
		var equal := ArcadeRushRecords.record(recorded.profile, timer, "event-%012d" % int(recorded.profile["next_event_sequence"]))
		_check(equal["ok"] and not equal.has("profile"), "equal run retains the original best")
	var finish_us := timer.clock_us
	_check(race.rematch() and race.attempt_id == 2 and race._arcade_rush.timer.clock_us == 0, "retry creates a fresh clock")
	_check(race._music_player.stream.data == race_theme.data and not race._music_player.stream_paused,
		"rematch restores the selected course theme")
	for tick in 6000:
		if race.flow.snapshot()["state"] == GameFlow.State.RESULTS:
			break
		race.advance_fixed_tick(DriverCommand.create())
	_check(race._arcade_rush.timer.state == ArcadeRushTimer.State.FAILED
		and race._results.text.contains("Time expired"), "stationary retry expires visibly")
	_check(ProfileSession.new().load().generation == recorded.generation, "expiration leaves the best time unchanged")
	_check(race._music_player.stream.data == results_theme.data, "deadline results use the results theme")
	_check(race.return_to_menu() and (await _scene(MENU)) != null, "results return to the main menu")
	print("ARCADE_RUSH_RACE_DETAIL finish_us=%d" % finish_us)
	_finish()


func _capture(race: RaceWorld) -> void:
	if DisplayServer.get_name() != "headless":
		for argument in OS.get_cmdline_user_args():
			if argument.begins_with("--capture-dir="):
				race.snap_presentation()
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				var image := root.get_texture().get_image()
				var path := argument.trim_prefix("--capture-dir=").path_join("arcade-rush-gate.png")
				_check(image != null and image.save_png(path) == OK, "race renders a checkpoint approach")


func _scene(path: String) -> Node:
	for frame in 180:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("ARCADE_RUSH_RACE_FAILURE " + message)


func _finish() -> void:
	print("ARCADE_RUSH_RACE_RESULT " + JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)
