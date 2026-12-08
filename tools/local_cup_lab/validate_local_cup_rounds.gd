extends SceneTree
## Real lobby -> RaceWorld -> lobby Local Cup regression. Uses the same fixed
## physics and finish classification as play, with deterministic lab input.

const FramePacer := preload("res://tools/race_lab_common/race_frame_pacer.gd")

var checks := 0
var failures: Array[String] = []
## Hands the engine a frame during the race loops; see race_frame_pacer.gd.
var pacer: FramePacer

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	pacer = FramePacer.new(self)
	change_scene_to_file("res://scenes/lobby.tscn")
	var lobby := await _scene("res://scenes/lobby.tscn") as LocalLobbyScreen
	_check(lobby != null and lobby.model != null, "real lobby loads")
	if lobby == null:
		quit(1)
		return
	LocalLobbyScreen.reset_cup()
	lobby._cup_mode = true
	lobby.select_cup("cup.coastal")
	for slot in [0, 2]:
		var device := PlayerRoster.Device.keyboard() if slot == 0 else PlayerRoster.Device.gamepad(1, "cup-guid", "Cup pad")
		_check(lobby.attach_test_device(device)["ok"], "seat attaches")
		_check(lobby.router.accept_join(device, slot) == InputRouter.Refusal.NONE, "seat joins")
		lobby._apply_profile_slot(slot)
		_check(lobby.select_car(slot, "car.sparrow")["ok"] and lobby.set_ready(slot, true)["ok"], "seat stocks and readies")
	var session: LocalCup
	var fixed: Array = []
	for round in 2:
		print("CUP_ROUND_START ", round)
		lobby = current_scene as LocalLobbyScreen
		_check(lobby != null, "next round uses returned lobby")
		if lobby == null:
			break
		if round == 1:
			_check(not lobby.select_exhibition()["ok"], "active cup refuses a switch to Exhibition")
			_check(not lobby.leave(2)["ok"], "active cup refuses a generic slot removal")
			var visitor := PlayerRoster.Device.gamepad(6, "visitor-guid", "Visiting pad")
			lobby.attach_test_device(visitor)
			lobby.poll(0.0, {visitor.id(): InputRouter.neutral_frame()})
			var join := InputRouter.neutral_frame()
			join["buttons"] = 1 << JOY_BUTTON_A
			lobby.poll(0.0, {visitor.id(): join})
			_check(lobby.router.roster().player_count() == 2, "active cup refuses a new participant")
			_check(lobby.select_car(2, "car.balanced_starter")["ok"], "slot can select a different stock car between rounds")
			var next_grid: Array = session.event()["event"]["grid"]
			_check(next_grid[1]["car_id"] == "car.balanced_starter", "selection updates the authoritative next grid")
			fixed[1][1] = "car.balanced_starter"
		lobby._test_emit_only = false
		lobby._start_button.pressed.emit()
		var race := await _scene("res://scenes/race.tscn") as RaceWorld
		_check(race != null and race._initialized, "round %d real RaceWorld initializes: %s" % [round, race.setup_error if race else "missing"])
		if race == null or not race._initialized:
			quit(1)
			return
		race.set_physics_process(false)
		pacer.watch(race)
		race._local_controls.focus_gained()
		if race.paused:
			race.toggle_pause()
		session = race._cup_session
		_check(race._active_event.mode == "local_exhibition" and race._active_event.laps == 3, "exhibition no-reward contract and three laps")
		_check(race.simulation.cars.size() == 8, "fixed eight-car field")
		_check(race._participant_for_slot.size() == 2, "two human cameras only")
		var grid: Array = race._cup_event["grid"]
		var ai_rows: Array = grid.filter(func(e: Dictionary) -> bool: return e["controller"] == "ai")
		_check(ai_rows.all(func(e: Dictionary) -> bool: return e["family"] == "classic_racer"), "remaining slots use Classic AI")
		var signature: Array = []
		for e: Dictionary in grid:
			signature.append([e["participant_id"], e["car_id"]])
		if round == 0:
			fixed = signature
		else:
			_check(signature == fixed, "only the selected human car changes across rounds")
			_check(race._active_event.course_id == session.snapshot()["schedule"][1], "next scheduled track selected automatically")
		_check(race.flow.snapshot()["accepted_result"].is_empty(), "no fake result before physics finish")
		var samples := {0: InputRouter.neutral_frame(), 2: InputRouter.neutral_frame()}
		for tick in 12:
			race.advance_fixed_tick(null, samples)
		for _tick in 50000:
			if race.flow.snapshot()["state"] == GameFlow.State.RESULTS or not race.last_step_error.is_empty():
				break
			for slot: int in samples:
				var id: String = race._participant_for_slot[slot]
				var runtime: RaceSimulation.CarRuntime = race.simulation.cars[id]
				var observation := race.simulation._observation(race.simulation.state.participant(id), runtime)
				var plan := runtime.planner.plan(observation, runtime.personality)
				if plan.command == null:
					continue
				var steer: float = plan.command.steer
				var device := race._local_controls.device_for_slot(slot)
				var deadzone := BindingPreset.for_device(device.kind).deadzone
				samples[slot]["steer"] = signf(steer) * (deadzone + (1.0 - deadzone) * absf(steer))
				samples[slot]["throttle"] = 1.0
			race.advance_fixed_tick(null, samples)
			await pacer.after_tick()
		_check(race.simulation.state.is_finished and race.last_step_error.is_empty(), "round %d reaches actual finish" % round)
		_check(race.flow.snapshot()["state"] == GameFlow.State.RESULTS and not race.flow.accepted_result().is_empty(), "round %d submits real classified result" % round)
		_check(session.completed_rounds() == round + 1, "round %d committed once" % round)
		_check(not race.flow.accepted_result().get("reward_eligible", true), "no profile reward eligibility")
		var snapshot := session.snapshot()
		if session.completed_rounds() != round + 1:
			break
		var rows: Array = snapshot["standings"]
		var actual := 0
		var expected := 0
		for row: Dictionary in rows:
			actual += int(row["points"])
		for classified: Dictionary in snapshot["results"]:
			for index in classified["finish_order"].size():
				expected += CupStandings.points_for_place(index + 1)
		_check(actual == expected, "cumulative points match actual finishes and DNFs")
		_check(snapshot["results"][-1]["finish_order"].has("cup.slot.0"), "keyboard-driven seat finishes the actual round")
		_check(not race.rematch(), "committed round refuses replay")
		var match_buttons: Array[Node] = race._buttons.get_children().filter(func(button: Node) -> bool:
			return button is Button and (button.text.begins_with("Rematch") or button.text.begins_with("Return to Lobby")))
		_check(match_buttons.size() == 1 and (match_buttons[0] as Button).text.begins_with("Return to Lobby"), "cup result exposes one lobby action")
		_check(race.return_to_menu(), "cup returns through normal menu transition")
		_check(await _scene("res://scenes/lobby.tscn") is LocalLobbyScreen, "normal local lobby returns")
	_check(LocalLobbyScreen.active_cup == session and session.completed_rounds() == 2, "completed rounds persist in memory")
	# Regression guard for the hosted Linux timeouts
	# (docs/evidence/hosted-hang-20261207.md).
	var most := pacer.max_ticks_between_frames()
	_check(most <= FramePacer.CHECK_LIMIT,
		"at most %d ticks between engine frames (got %d)" % [FramePacer.CHECK_LIMIT, most])
	print("LOCAL_CUP_ROUNDS_RESULT ", JSON.stringify({"checks": checks, "failures": failures}))
	# The paced rounds end within a few frames of the race audio stopping;
	# quit through the game's own path, which waits for the audio thread to
	# release those playbacks, so the engine reports no leak at exit.
	AppQuit.request(self, 0 if failures.is_empty() else 1)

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
		printerr("LOCAL_CUP_ROUNDS_FAIL ", message)
