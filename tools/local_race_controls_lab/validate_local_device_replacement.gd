extends SceneTree
## Real paused Local Cup controller replacement with synthetic device frames.

var checks := 0
var failures: Array[String] = []
const Simulation := preload("res://src/race/race_simulation.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	LocalLobbyScreen.reset_cup()
	change_scene_to_file("res://scenes/lobby.tscn")
	var lobby := await _scene("res://scenes/lobby.tscn") as LocalLobbyScreen
	_check(lobby != null, "real lobby loads")
	if lobby == null:
		quit(1)
		return
	lobby._cup_mode = true
	lobby.select_cup("cup.coastal")
	for slot in [0, 2]:
		var device := PlayerRoster.Device.keyboard() if slot == 0 else PlayerRoster.Device.gamepad(1, "replacement-original-guid", "Original pad")
		_check(lobby.attach_test_device(device)["ok"], "seat attaches")
		_check(lobby.router.accept_join(device, slot) == InputRouter.Refusal.NONE, "seat joins")
		lobby._apply_profile_slot(slot)
		_check(lobby.select_car(slot, "car.sparrow")["ok"] and lobby.set_ready(slot, true)["ok"], "seat readies")
	lobby._test_emit_only = false
	lobby._start_button.pressed.emit()
	var race := await _scene("res://scenes/race.tscn") as RaceWorld
	_check(race != null and race._initialized, "real RaceWorld initializes")
	if race == null or not race._initialized:
		quit(1)
		return
	race.set_physics_process(false)
	race._local_controls.focus_gained()
	if race.paused:
		race.toggle_pause()
	var samples := {0: InputRouter.neutral_frame(), 2: InputRouter.neutral_frame()}
	for _tick in 182:
		race.advance_fixed_tick(null, samples)
	_check(race.simulation.state.phase == Simulation.RaceState.Phase.RUNNING, "starts from a live race")
	_check(not race._flow_button_texts().has("Cancel controller replacement (B)"), "running local race omits Cancel")
	var controls := race._local_controls
	var lifecycle := controls.lifecycle()
	var roster := controls.roster()
	var frozen_grid: Array = race._cup_session.event()["event"]["grid"].duplicate(true)
	var standings: Array = race._cup_session.snapshot()["standings"].duplicate(true)
	var participant_id: String = race._participant_for_slot[2]
	var before := simulation_identity(race, participant_id)
	var settings := roster.slot_settings(2).to_dictionary()
	var camera_before := race._local_camera(2)
	_check(controls.device_disconnected(2)["ok"], "seat disconnects through the adapter")
	race._apply_local_pause()
	_check(race.paused, "disconnect pauses the real race")
	_check(race._flow_button_texts().any(func(text: String) -> bool: return text.begins_with("Replace P3")), "UI names disconnected P3")
	race._request_device_replacement(2, 0)
	_check(controls.pending_replacement_slot() == -1, "first click only confirms authorization")
	race._request_device_replacement(2, 2)
	_check(controls.pending_replacement_slot() == -1, "disconnected actor cannot authorize")
	race._request_device_replacement(2, 0)
	_check(controls.pending_replacement_slot() == 2, "host confirmation selects exactly P3")
	_check(race._flow_button_texts().has("Cancel controller replacement (B)"), "paused pairing displays Cancel")
	_check(not race._flow_button_texts().has("Replace P3 controller"), "an armed seat only offers Cancel")
	race._request_device_replacement(2, 0)
	_check(race._replace_confirm_slot == -1 and controls.pending_replacement_slot() == 2,
		"an armed seat cannot reopen confirmation")
	var start_decision := controls.begin_device_replacement(0)
	_check(not start_decision["ok"] and controls.pending_replacement_slot() == 2, "single pending selection is enforced")
	var replacement := PlayerRoster.Device.gamepad(1, "replacement-new-guid", "Replacement pad")
	var pressed := InputRouter.neutral_frame()
	pressed["buttons"] = 1 << JOY_BUTTON_A
	var neutral := InputRouter.neutral_frame()
	var held_first := controls.offer_replacement_button(replacement, JOY_BUTTON_A, true)
	_check(held_first.get("code") == "waiting" and roster.device_at(2).guid == "replacement-original-guid",
		"already-held button cannot claim")
	_check(controls.offer_replacement_button(replacement, JOY_BUTTON_A, false).get("code") == "waiting",
		"A release is observed")
	_check(not controls.offer_replacement_button(replacement, JOY_BUTTON_B, true)["ok"],
		"B cannot claim an armed seat")
	_check(controls.offer_replacement_button(replacement, JOY_BUTTON_A, true).get("decision") == "replace_device",
		"fresh A press claims exact reused-index GUID")
	_check(roster.device_at(2).guid == "replacement-new-guid" and roster.device_at(2).index == 1, "actual replacement GUID retained")
	_check(controls.pending_replacement_slot() == -1, "successful pairing clears selection")
	_check(lifecycle.participant_for_slot(2) == participant_id and roster.slot_settings(2).to_dictionary() == settings, "participant, car config and camera settings preserved")
	_check(simulation_identity(race, participant_id) == before, "attempt and car simulation state preserved")
	_check(race._cup_session.event()["event"]["grid"] == frozen_grid and race._cup_session.snapshot()["standings"] == standings, "cup grid and standings untouched")
	_check(camera_before != null and race._local_camera(2) == camera_before, "seat keeps the same camera")
	_check(race.paused and not lifecycle.can_advance_race(), "successful replacement never auto-resumes")
	race.toggle_pause()
	_check(not race.paused and lifecycle.can_advance_race(), "explicit Resume resumes the same attempt")
	var first := controls.sample_tick(1.0 / 60.0, {0: neutral, 2: pressed})
	_check(first.get("ok", false), "validator retains both configured fingerprints after replacing one")
	if not first.get("ok", false):
		_finish()
		return
	var record: Dictionary = first["commands"].filter(func(row: Dictionary) -> bool: return int(row["slot"]) == 2)[0]
	_check(not record["authorized"] and record["command"].throttle == 0.0, "claiming A stays neutral after resume")
	var drive := InputRouter.neutral_frame()
	drive["throttle"] = 0.7
	var tick_before := race.simulation.state.race_ticks
	race.advance_fixed_tick(null, {0: neutral, 2: neutral})
	race.advance_fixed_tick(null, {0: neutral, 2: drive})
	_check(race.simulation.state.race_ticks == tick_before + 2, "real scene advances only after explicit resume")
	_check(controls.device_disconnected(2)["ok"], "second seat disconnects for cancellation/reconnect coverage")
	race._apply_local_pause()
	race._on_button("replace_device_2")
	race._on_button("replace_device_2")
	_check(controls.pending_replacement_slot() == 2, "pairing opens again")
	race._on_button("cancel_device_replacement")
	_check(controls.pending_replacement_slot() == -1 and lifecycle.is_slot_unavailable(2), "cancel leaves original seat disconnected")
	_check(not race._flow_button_texts().has("Cancel controller replacement (B)"), "cancelling hides Cancel")
	race._on_button("replace_device_2")
	race._on_button("replace_device_2")
	_check(controls.pending_replacement_slot() == 2, "second pairing is armed before reconnect")
	_check(controls.device_reconnected(2)["ok"], "original recorded controller reconnects during pairing")
	_check(controls.pending_replacement_slot() == -1, "original reconnect cancels pending pairing")
	_check(lifecycle.is_slot_unavailable(0) == false and not lifecycle.is_slot_retired(2), "reconnect does not retire either live seat")
	_check(not controls.begin_device_replacement(2)["ok"], "reconnected live seat cannot be claimed")
	_check(not controls.begin_device_replacement(1)["ok"], "nonexistent seat cannot be claimed")
	_check(controls.device_disconnected(0)["ok"], "host disconnects while another human is connected")
	race._apply_local_pause()
	race._request_device_replacement(0, 0)
	_check(race._replace_confirm_slot == -1, "a disconnected host cannot authorize the replacement")
	race._request_device_replacement(0, 2)
	_check(race._replace_confirm_slot == 0 and controls.pending_replacement_slot() == -1,
		"the surviving human can select the disconnected host seat")
	race._request_device_replacement(0, 2)
	_check(controls.pending_replacement_slot() == 0 and roster.host_slot() == 0,
		"survivor can confirm without changing host")
	race._on_button("cancel_device_replacement")
	_check(controls.device_disconnected(2)["ok"], "last connected seat disconnects")
	race._apply_local_pause()
	race._request_device_replacement(0, 0)
	_check(race._replace_confirm_slot == -1, "unavailable seat cannot authorize when every seat is disconnected")
	race._on_button("replace_device_0")
	race._on_button("replace_device_0")
	_check(controls.pending_replacement_slot() == 0 and race.paused, "menu can recover the selected seat when no human device remains connected")
	race._on_button("cancel_device_replacement")
	_check(controls.device_reconnected(2)["ok"], "second seat reconnects after cancellation")
	_check(controls.device_reconnected(0)["ok"], "original host reconnects after cancellation")
	_check(race.last_step_error.is_empty(), "no real scene step error")
	_check(race.return_to_menu(), "attempt returns normally")
	_check(await _scene("res://scenes/main_menu.tscn") != null, "main menu loads")
	LocalLobbyScreen.reset_cup()
	await create_timer(0.30).timeout
	_finish()


func _finish() -> void:
	print("LOCAL_DEVICE_REPLACEMENT_RESULT ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)

func simulation_identity(race: RaceWorld, id: String) -> Dictionary:
	var runtime: RaceSimulation.CarRuntime = race.simulation.cars[id]
	var participant: Simulation.RaceState.RaceParticipant = race.simulation.state.participant(id)
	var car_before: Dictionary = {"station": runtime.station_m, "lateral": runtime.lateral_m, "speed": runtime.car.forward_speed_m_s, "heading": runtime.car.heading_rad}
	return {"participant": [participant.participant_id, participant.status, participant.lap_index, participant.progress_m, participant.crossed_gate_indices], "car": car_before, "attempt": race.attempt_id, "ticks": race.simulation.state.race_ticks}

func _scene(path: String) -> Node:
	for _frame in 240:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null

func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("LOCAL_DEVICE_REPLACEMENT_FAIL ", message)
