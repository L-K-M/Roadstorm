extends SceneTree
## Real paused Local Cup withdrawal -> classified DNF -> one-active-user grid.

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
		var device := PlayerRoster.Device.keyboard() if slot == 0 else PlayerRoster.Device.gamepad(1, "withdraw-guid", "Withdraw pad")
		_check(lobby.attach_test_device(device)["ok"], "seat attaches")
		_check(lobby.router.accept_join(device, slot) == InputRouter.Refusal.NONE, "seat joins")
		lobby._apply_profile_slot(slot)
		_check(lobby.select_car(slot, "car.sparrow")["ok"] and lobby.set_ready(slot, true)["ok"], "seat readies")
	lobby._test_emit_only = false
	lobby._start_button.pressed.emit()
	var race := await _scene("res://scenes/race.tscn") as RaceWorld
	_check(race != null and race._initialized, "first RaceWorld initializes")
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
	_check(race.simulation.state.phase == Simulation.RaceState.Phase.RUNNING, "withdrawal starts from a live running race")
	race.toggle_pause()
	_check(race.paused, "withdrawal menu is paused")
	var texts := race._flow_button_texts()
	_check(texts.any(func(text: String) -> bool: return text.begins_with("Withdraw P3")), "exact own slot has a visible addressable withdrawal choice")
	race._request_cup_withdrawal(2, 0)
	_check(race._withdraw_confirm_slot == -1, "the host cannot withdraw a connected opponent")
	race._request_cup_withdrawal(2, 2)
	_check(race._cup_session.completed_rounds() == 0 and not race._local_controls.lifecycle().is_slot_retired(2), "first withdrawal click only asks for confirmation")
	race._request_cup_withdrawal(2, 2)
	_check(race._local_controls.lifecycle().is_slot_retired(2), "confirmed withdrawal retires the exact slot")
	_check(race.simulation.state.participant("cup.slot.2").status == Simulation.RaceState.ParticipantStatus.WITHDRAWN, "RaceState records a real public-API withdrawal")
	_check(race._local_controls.lifecycle().host_slot() == 0, "non-host withdrawal keeps the host")
	var suppressed := race._local_controls.sample_tick(1.0 / 60.0, samples)
	var withdrawn_record: Dictionary = suppressed["commands"].filter(func(row: Dictionary) -> bool: return int(row["slot"]) == 2)[0]
	_check(not bool(withdrawn_record["authorized"]) and withdrawn_record["reason"] in ["slot_retired", "neutral_required", "paused"], "withdrawn seat cannot authorize an input frame")
	race.toggle_pause()
	for _tick in 12:
		race.advance_fixed_tick(null, samples)
	print("WITHDRAWAL_STAGE first-race-start")
	for tick in 50000:
		if race.flow.snapshot()["state"] == GameFlow.State.RESULTS or not race.last_step_error.is_empty():
			break
		for slot: int in [0]:
			var id: String = race._participant_for_slot[slot]
			var runtime: RaceSimulation.CarRuntime = race.simulation.cars[id]
			var observation := race.simulation._observation(race.simulation.state.participant(id), runtime)
			var plan := runtime.planner.plan(observation, runtime.personality)
			if plan.command != null:
				var device := race._local_controls.device_for_slot(slot)
				var deadzone := BindingPreset.for_device(device.kind).deadzone
				var steer: float = plan.command.steer
				samples[slot]["steer"] = signf(steer) * (deadzone + (1.0 - deadzone) * absf(steer))
				samples[slot]["throttle"] = 1.0
		race.advance_fixed_tick(null, samples)
		# Let scene and audio callbacks run during the accelerated drive.
		if tick % 120 == 0:
			await process_frame
	print("WITHDRAWAL_STAGE first-race-results")
	_check(race.flow.snapshot()["state"] == GameFlow.State.RESULTS and race.last_step_error.is_empty(), "remaining human reaches real results")
	var session: LocalCup = race._cup_session
	_check(session.completed_rounds() == 1, "withdrawal round commits exactly once")
	var classified: Dictionary = session.snapshot()["results"][0]
	_check(classified["dnf"].has("cup.slot.2") and not classified["finish_order"].has("cup.slot.2"),
		"withdrawn participant is classified DNF")
	_check(classified["finish_order"].has("cup.slot.0"), "remaining human finishes the real round")
	_check(session.snapshot()["standings"].filter(func(row: Dictionary) -> bool: return row["participant_id"] == "cup.slot.2")[0]["points"] == 0, "withdrawn participant earns no points")
	_check(not race.flow.accepted_result().get("reward_eligible", true), "Local Cup remains reward-ineligible")
	race.return_to_menu.call_deferred()

	lobby = await _scene("res://scenes/lobby.tscn") as LocalLobbyScreen
	_check(lobby != null, "next lobby loads")
	if lobby == null:
		quit(1)
		return
	_check(lobby.model.build_config()["ok"], "one active human can continue the fixed cup")
	_check(lobby.model.cup_config.players.size() == 1, "next handoff contains only the active human viewport")
	var next_grid: Array = lobby.model.cup_event["grid"]
	_check(next_grid.any(func(entry: Dictionary) -> bool: return entry["controller"] == "ai" and entry["participant_id"] == "cup.slot.2"), "accepted boundary makes the withdrawn participant Classic AI")
	lobby._test_emit_only = false
	lobby._start_button.pressed.emit()
	race = await _scene("res://scenes/race.tscn") as RaceWorld
	_check(race != null and race._initialized, "one-human RaceWorld initializes")
	if race == null or not race._initialized:
		quit(1)
		return
	race.set_physics_process(false)
	_check(race._participant_for_slot.size() == 1 and not race._participant_for_slot.has(2), "withdrawn viewport is not reserved next race")
	var next_samples := {0: InputRouter.neutral_frame(), 2: InputRouter.neutral_frame()}
	next_samples[2]["throttle"] = 1.0
	var next_input := race._local_controls.sample_tick(1.0 / 60.0, next_samples)
	var authorized := (next_input.get("commands", []) as Array).any(func(row: Dictionary) -> bool: return int(row["slot"]) == 2 and bool(row["authorized"]))
	_check(not authorized, "replacement or retained frame cannot drive the withdrawn slot")
	print("WITHDRAWAL_STAGE last-human")
	for _tick in 360:
		race.advance_fixed_tick(null, {0: InputRouter.neutral_frame()})
	race.toggle_pause()
	race._on_button("withdraw_cup_0")
	race._on_button("withdraw_cup_0")
	_check(session.completed_rounds() == 1 and session.snapshot()["ended_without_scoring"], "last human withdrawal ends without scoring the current round")
	_check(session.snapshot()["results"].size() == 1, "last human withdrawal preserves only the prior committed round")
	race.request_menu.call_deferred()
	var menu := await _scene("res://scenes/main_menu.tscn")
	_check(menu != null, "last human returns to the main menu")
	_check(LocalLobbyScreen.active_cup == null, "ended cup does not occupy a new lobby")
	await process_frame
	await process_frame
	print("LOCAL_CUP_WITHDRAWAL_RESULT ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)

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
		printerr("LOCAL_CUP_WITHDRAWAL_FAIL ", message)
