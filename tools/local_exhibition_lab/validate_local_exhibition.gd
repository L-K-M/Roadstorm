extends SceneTree

const LOBBY := "res://scenes/lobby.tscn"
const RACE := "res://scenes/race.tscn"
const MENU := "res://scenes/main_menu.tscn"
const DT := 1.0 / 60.0
const SEATS := [0, 2, 3, 1]
const CARS := ["car.sparrow", "car.balanced_starter", "car.slidewinder", "car.longshot"]

var checks := 0
var failures: Array[String] = []
var capture_dir := ""
var profile: Dictionary


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="):
			capture_dir = argument.trim_prefix("--capture-dir=")
	call_deferred("_run")


func _run() -> void:
	profile = ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
	for count in range(1, 5):
		FlowScene.profile_snapshot = profile.duplicate(true)
		if not await _exercise(count):
			break
	print("LOCAL_EXHIBITION_RESULT ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func _exercise(count: int) -> bool:
	change_scene_to_file(LOBBY)
	var lobby := (await _scene(LOBBY)) as LocalLobbyScreen
	_check(lobby != null and lobby.model != null, "actual local lobby loads for %d seats" % count)
	if lobby == null or lobby.model == null:
		return false
	lobby._test_emit_only = true
	for index in count:
		var slot: int = SEATS[index]
		var device := PlayerRoster.Device.keyboard() if index == 0 else PlayerRoster.Device.gamepad(index, "lab-guid-%d" % index, "Lab pad %d" % index)
		_check(lobby.attach_test_device(device)["ok"], "test device connects")
		_check(lobby.router.accept_join(device, slot) == InputRouter.Refusal.NONE, "test device claims seat %d" % slot)
		lobby._apply_profile_slot(slot)
		_check(lobby.select_car(slot, CARS[index])["ok"] and lobby.set_ready(slot, true)["ok"], "seat selects stock and readies")
	lobby._test_emit_only = false
	lobby._start_button.pressed.emit()
	var race := (await _scene(RACE)) as RaceWorld
	_check(race != null and race._initialized, "Start uses the real configured race scene for %d seats" % count)
	if race == null or not race._initialized:
		if race != null:
			printerr(race.setup_error)
		return false
	race.set_physics_process(false)
	if race.paused:
		race.toggle_pause()
	_check(race._local_controls.lifecycle().can_advance_race(), "lifecycle owns a live local attempt")
	_check(race._active_event.mode == "local_exhibition" and race.simulation.cars.size() == 8, "stock exhibition has the eight-car grid")
	_check(race._local_view.rig.viewports.size() == count, "exactly one rendered viewport per seat")
	_check(race._local_view.rig.plan.has_spare == (count == 3), "only three seats reserve a spare quadrant")
	_check(race._participant_for_slot.size() == count and race._participant_for_slot.has(0), "grid maps each configured seat")
	_check(race._audio_director.get_multi_snapshot()["listeners"].size() == count, "each seat contributes one audio listener")
	var cameras := {}
	for slot: int in race._participant_for_slot:
		var panel := race._local_view.get_panel_index_for_slot(slot)
		var viewport := race._local_view.rig.viewports[panel]
		var id: String = race._participant_for_slot[slot]
		_check(viewport.world_3d == race.get_world_3d(), "seat %d shares the real course physics world" % slot)
		var camera := viewport.get_camera_3d()
		_check(camera != null and not cameras.has(camera), "seat %d owns an independent camera" % slot)
		cameras[camera] = true
		_check(race.simulation.state.participant(id).is_human, "seat %d owns a human participant" % slot)
		_check(race._local_view.get_hud_for_slot(slot) != null, "seat %d has a HUD" % slot)
	var samples := {}
	for slot: int in race._participant_for_slot:
		var frame := InputRouter.neutral_frame()
		samples[slot] = frame
	for _tick in 190:
		race.advance_fixed_tick(null, samples)
	for slot: int in samples:
		samples[slot]["throttle"] = float(slot + 1) * 0.2
	for _tick in 40:
		race.advance_fixed_tick(null, samples)
	_check(race.last_step_error.is_empty(), "shared simulation accepts separate seat inputs")
	for slot: int in race._participant_for_slot:
		var id: String = race._participant_for_slot[slot]
		_check(is_equal_approx(race.simulation.cars[id].executed_command.throttle, float(samples[slot]["throttle"])), "seat %d applies its own throttle" % slot)
		var panel := race._local_view.get_panel_index_for_slot(slot)
		var status := race._local_view.rig.viewports[panel].get_node("SeatHud%d/Status" % panel) as Label
		_check(status.text.begins_with("P%d" % (slot + 1)) and "LAP" in status.text, "seat %d sees its identity and race status" % slot)
	if count == 3:
		var map := race._local_view.get_spare_minimap()
		var markers: Array = map.snapshot()["markers"]
		_check(map.visible and markers.size() == 8, "three-player spare shows committed standings")
		_check(markers.filter(func(record: Dictionary) -> bool: return record["is_human"]).size() == count, "spare map shows the joined seats")
	race.snap_presentation()
	if not capture_dir.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_check(image.save_png(capture_dir.path_join("exhibition-%d.png" % count)) == OK, "actual %d-view race capture" % count)
	var before_pause := race._ticks_advanced
	var pause_key := InputEventKey.new()
	pause_key.physical_keycode = KEY_ESCAPE
	pause_key.pressed = true
	race._unhandled_input(pause_key)
	race.advance_fixed_tick(null, samples)
	_check(race.paused and race._ticks_advanced == before_pause, "host Escape pauses the shared race")
	race._unhandled_input(pause_key)
	race.advance_fixed_tick(null, samples)
	_check(not race.paused and race.simulation.cars[race.HUMAN_ID].executed_command.throttle == 0.0, "resume clears held drive input")
	if count == 1:
		_finish_solo_exhibition(race)
	_check(race.return_to_menu(), "local exhibition can return to the menu")
	_check((await _scene(MENU)) != null, "local return loads the actual menu")
	_check(FlowScene.profile_snapshot["credits"] == profile["credits"], "local exhibition does not award credits")
	return true


func _finish_solo_exhibition(race: RaceWorld) -> void:
	var samples := {0: InputRouter.neutral_frame()}
	race.advance_fixed_tick(null, samples)
	var deadzone := BindingPreset.for_device(PlayerRoster.Device.DeviceKind.KEYBOARD).deadzone
	for _tick in 39000:
		if race.simulation.state.is_finished or not race.last_step_error.is_empty():
			break
		var command := race._lab_command()
		samples[0]["steer"] = signf(command.steer) * (deadzone + (1.0 - deadzone) * absf(command.steer))
		samples[0]["throttle"] = command.throttle
		race.advance_fixed_tick(null, samples)
	var result: Dictionary = race.flow.snapshot()["accepted_result"]
	_check(race.simulation.state.is_finished and race.last_step_error.is_empty(), "single-seat local exhibition drives to actual results")
	_check(result.get("mode_name") == "local_exhibition" and result.get("reward_eligible") == false
		and result.get("outcome") == GameFlow.Outcome.COMPLETED, "completed exhibition has an explicitly non-rewarding result")
	_check(not race._local_controls.lifecycle().is_attempt_live(), "finishing closes the current input attempt")
	var adapter := race._local_controls
	_check(adapter.device_disconnected(0)["ok"], "ledger can record a result-screen device loss")
	_check(not race.rematch() and race.flow.snapshot()["state"] == GameFlow.State.RESULTS,
		"result and rematch stay available while the joined device is disconnected")
	_check(adapter.device_reconnected(0)["ok"], "original device resolves the disconnect")
	_check(race.rematch() and race.attempt_id == 2, "local rematch starts a new attempt using the same roster")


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
		printerr("LOCAL_EXHIBITION_FAIL ", message)
