extends SceneTree
## Deterministic focused lab for the Driving Lab Practice UI flow and its
## tutorial prompts (lab-only since the menu's Tutorial became the course
## tutorial in RaceWorld).
## Real scenes and DriveLab are instantiated; completion is injected through
## DriveLab's existing halt reason so the lab does not take 30 seconds to drive.

const MENU := "res://scenes/main_menu.tscn"
const JOIN := "res://scenes/join.tscn"
const SELECT := "res://scenes/select.tscn"
const GAME := "res://scenes/game.tscn"
const RESULTS := "res://scenes/results.tscn"
const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")
const CarCatalogScript := preload("res://src/data/car_catalog.gd")
const DriftPhase := preload("res://src/simulation/drift_phase_model.gd")

var checks := 0
var failures: Array[String] = []
var records: Array = []
var negative_mode := false


func _initialize() -> void:
	negative_mode = "--expect-failure" in OS.get_cmdline_user_args()
	_run.call_deferred()


func _run() -> void:
	_check(String(Engine.get_version_info()["hash"]).begins_with("ed1daf0bf"), "pinned engine")
	for path in [MENU, JOIN, SELECT, GAME, RESULTS]:
		_check(ResourceLoader.exists(path), "scene exists " + path)
	_contract_cases()
	if negative_mode:
		_check(false, "deliberate failure proof")
		_finish()
		return
	await _profile_boundary_cases()
	_check(not FileAccess.get_file_as_string("res://src/presentation/flow_scene.gd").contains("FileAccess"), "FlowScene has no direct profile file I/O")
	await _navigation_case()
	await _restart_and_abandon_cases()
	_layout_cases()
	_finish()


func _contract_cases() -> void:
	var flow := GameFlow.new()
	_check(not flow.apply_event(GameFlow.Event.START_RACE).ok, "illegal menu start refused")
	_check(flow.apply_event(GameFlow.Event.JOIN).ok, "join accepted")
	_check(flow.apply_event(GameFlow.Event.START_RACE).code == GameFlow.Refusal.WRONG_STATE, "start in join refused")
	_check(flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "player_one", "car_id": "comet"}).ok, "select accepted")
	_check(flow.apply_event(GameFlow.Event.START_RACE).code == GameFlow.Refusal.NOT_READY, "not ready start refused")
	_check(flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.UNSET}).ok == false, "unset ready refused")
	_check(flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY}).ok, "ready accepted")
	var started: Dictionary = flow.apply_event(GameFlow.Event.START_RACE)
	_check(started.ok and started.state.attempt_id == 1, "attempt one")
	var stale: int = started.state.attempt_id
	_check(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": stale + 1, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1, "finish_position": 1}).code == GameFlow.Refusal.ATTEMPT_MISMATCH, "stale result refused")
	_check(flow.snapshot().state == GameFlow.State.RACING, "stale result leaves racing")
	_check(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": stale, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1200, "finish_position": 1}).ok, "result accepted")
	var accepted := flow.accepted_result().duplicate(true)
	var duplicate := flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": stale, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1200, "finish_position": 1})
	_check(not duplicate.ok and duplicate.code == GameFlow.Refusal.WRONG_STATE, "duplicate result refused")
	_check(flow.accepted_result() == accepted, "accepted result immutable after duplicate")
	_check(flow.apply_event(GameFlow.Event.REMATCH).ok and flow.snapshot().attempt_id == 2, "rematch new attempt")
	_check(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": stale, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1, "finish_position": 1}).code == GameFlow.Refusal.ATTEMPT_MISMATCH, "old result refused after rematch")
	_check(flow.apply_event(GameFlow.Event.ABANDON).ok, "abandon accepted")
	_check(flow.accepted_result().is_empty() and flow.snapshot().attempt_id == 0 and flow.snapshot().state == GameFlow.State.MENU, "abandon no result no credits")
	var cancel_flow := GameFlow.new()
	_check(cancel_flow.apply_event(GameFlow.Event.JOIN).ok and cancel_flow.apply_event(GameFlow.Event.CANCEL).ok, "join cancel")
	_check(cancel_flow.accepted_result().is_empty(), "cancel no rewards")
	records.append({"case": "contract", "checks": checks})


func _profile_boundary_cases() -> void:
	var primary := "user://ui-flow-corrupt-profile.json"
	var backup := primary + ".bak"
	for path in [primary, backup]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var file := FileAccess.open(primary, FileAccess.WRITE)
	file.store_string("{broken")
	file.close()
	var menu := load(MENU).instantiate() as Control
	menu._primary_path = primary
	menu._backup_path = backup
	root.add_child(menu)
	await _frames(2)
	_check(menu._profile_load_refused, "corrupt JSON is explicitly refused by ProfileStore")
	_check(not FlowSceneScript.has_valid_profile, "corrupt JSON never published as a valid profile")
	_check(FlowSceneScript.profile_snapshot["profile_id"] == "player_one", "corrupt JSON uses disclosed defaults only")
	menu.get_node("Center/Panel/JoinButton").pressed.emit()
	await _frames(1)
	_check(current_scene == null, "corrupt profile Practice is refused before screen navigation")
	_check(menu._profile_status.text.contains("Practice refused"), "corrupt profile Practice refusal is visible")
	_check(FileAccess.get_file_as_string(primary) == "{broken", "corrupt profile preserved for diagnosis")
	menu.queue_free()
	await _frames(2)
	for path in [primary, backup]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _navigation_case() -> void:
	FlowSceneScript.flow = GameFlow.new()
	FlowSceneScript.tutorial_enabled = true
	FlowSceneScript.practice_result = {}
	FlowSceneScript.profile_snapshot = {"profile_id": "player_one", "display_name": "Racer One"}
	FlowSceneScript.has_valid_profile = false
	change_scene_to_file(MENU)
	await _wait(MENU)
	var menu := current_scene
	_check(menu.get_node("Center/Panel/JoinButton") != null, "menu join entry")
	_check_single_practice_entry(menu)
	_check(menu._car_catalog_error.is_empty(), "starter catalog loaded: " + menu._car_catalog_error)
	var starter_index := 0
	for index in range(menu._car_option.item_count):
		if String(menu._car_option.get_item_metadata(index)) == "car.balanced_starter":
			starter_index = index
	menu._car_option.select(starter_index)
	_check(menu.get_node("Center/Panel/TutorialButton") != null, "menu tutorial entry")
	_check(menu.get_node("Center/Panel/SaveButton") != null, "menu preserves settings save")
	_check(menu.get_node("Center/Panel/QuitButton") != null, "menu quit")
	# The menu's Tutorial entry opens the course tutorial in RaceWorld
	# (tests/presentation/test_course_tutorial.gd). This case still covers the
	# Driving Lab host and its tutorial prompts, entered through the menu's
	# Join handler with the flag that game.gd reads.
	menu._on_join_pressed()
	await _wait(JOIN)
	_check(not FlowSceneScript.tutorial_enabled, "Join alone does not enable the Driving Lab tutorial")
	FlowSceneScript.tutorial_enabled = true
	_check(FlowSceneScript.flow.snapshot().state == GameFlow.State.JOIN, "real join scene")
	(current_scene as FlowScene)._confirm_profile()
	await _wait(SELECT)
	_check_flow_copy(current_scene)
	(current_scene as FlowScene)._select_car(2)
	_check(FlowSceneScript.flow.snapshot().car_id == "car.slidewinder", "catalog starter selection")
	_check((current_scene as FlowScene).apply(GameFlow.Event.START_RACE).code == GameFlow.Refusal.NOT_READY, "UI start refusal before ready")
	_check(FlowSceneScript.flow.snapshot().state == GameFlow.State.SELECT, "UI refusal does not advance")
	_check((current_scene as FlowScene).status_label.text.begins_with("Refused:"), "UI displays refusal")
	(current_scene as FlowScene)._set_ready()
	await _wait(GAME)
	var game := current_scene as GamePlaceholder
	_check(game != null and game._drive_lab != null and game._drive_lab.is_presentation_ready(), "real DriveLab presentation")
	_check(game._drive_lab.command_mode == DriveLab.CommandMode.KEYBOARD, "keyboard mode")
	var lab := game._drive_lab
	_check(String(lab.get_meta(&"catalog_car_id", "")) == "car.slidewinder", "selected catalog starter reaches DriveLab identity")
	_check(String(lab.get_meta(&"flow_profile_id", "")) == "player_one", "active profile reaches DriveLab identity")
	_check(game._tutorial != null, "tutorial prompts attached over same DriveLab")
	if game._tutorial != null:
		game._tutorial.step = 1
		game._tutorial.refresh()
		_check(not game._tutorial.status_label.text.contains(OS.get_keycode_string(Key.KEY_SPACE)),
			"brake prompt does not label handbrake as brake")
		game._tutorial.step = 3
		game._tutorial.refresh()
		_check(game._tutorial.status_label.text.contains(OS.get_keycode_string(Key.KEY_SPACE)) and not game._tutorial.status_label.text.contains("inert"),
			"drift prompt identifies the working handbrake")
		lab._keys[Key.KEY_SPACE] = true
		var space_command = lab._sample_keyboard_command()
		lab._keys.erase(Key.KEY_SPACE)
		_check(space_command != null and space_command.brake == 0.0 and space_command.handbrake == 1.0,
			"Space is routed as handbrake, not brake")
		lab._keys[Key.KEY_S] = true
		var brake_command = lab._sample_keyboard_command()
		lab._keys.erase(Key.KEY_S)
		_check(brake_command != null and brake_command.brake == 1.0 and brake_command.handbrake == 0.0,
			"S is routed as brake")
		game._tutorial._skip()
		lab.drift_phase_committed.emit(DriftPhase.Phase.ENTRY)
		lab.drift_phase_committed.emit(DriftPhase.Phase.GRIP)
		_check(game._tutorial.skipped and game._tutorial.step == 3, "skipped tutorial ignores committed phase events")
		_check(game._tutorial.status_label.text.contains("skipped"), "tutorial skip honest")
		game._tutorial.replay()
		lab.drift_phase_committed.emit(DriftPhase.Phase.ENTRY)
		lab.drift_phase_committed.emit(DriftPhase.Phase.GRIP)
		_check(game._tutorial.step == 0 and not game._tutorial.skipped, "replay ignores old phase events before drift step")
		_check(game._tutorial.step == 0 and not game._tutorial.skipped, "tutorial replay")
		lab.set_auto_tick(false)
		var tutorial = game._tutorial
		tutorial.step = 3
		tutorial._initialized = true
		lab.drift_phase = DriftPhase.Phase.AIRBORNE
		tutorial._process(0.0)
		_check(tutorial.step == 3, "airborne does not initiate tutorial drift")
		tutorial.step = 3
		tutorial._drift_seen = false
		lab.drift_phase = DriftPhase.Phase.RECOVERY
		tutorial._process(0.0)
		_check(tutorial.step == 3, "recovery does not initiate tutorial drift")
		tutorial.step = 4
		tutorial._drift_seen = false
		lab.drift_phase = DriftPhase.Phase.GRIP
		tutorial._process(0.0)
		_check(tutorial.step == 4, "grip alone cannot claim an unseen drift")
		tutorial.step = 3
		lab.drift_phase = DriftPhase.Phase.ENTRY
		tutorial._process(0.0)
		_check(tutorial.step == 4 and tutorial._drift_seen, "entry advances to recovery")
		lab.drift_phase = DriftPhase.Phase.SUSTAINED
		tutorial._process(0.0)
		_check(tutorial.step == 4, "sustained drift does not complete recovery")
		lab.drift_phase = DriftPhase.Phase.RECOVERY
		tutorial._process(0.0)
		_check(tutorial.step == 4, "recovery phase waits for restored grip")
		lab.drift_phase = DriftPhase.Phase.GRIP
		tutorial._process(0.0)
		_check(tutorial.step == 5, "restored grip advances to reset")
		tutorial._process(0.0)
		_check(tutorial.step == 5, "restored grip advances only once")
		tutorial.replay()
		_check(not tutorial._drift_seen and tutorial.step == 0, "replay clears witnessed drift")
		tutorial.step = 1
		tutorial._initialized = true
		tutorial._last_speed = 20.0
		lab.reset_to_authored_start()
		tutorial._process(0.0)
		_check(tutorial.step == 1, "reset does not count as braking")
		tutorial.step = 4
		tutorial.completed_steps = 4
		tutorial._drift_seen = true
		tutorial._initialized = true
		lab.drift_phase = DriftPhase.Phase.SUSTAINED
		lab.reset_to_authored_start()
		tutorial._process(0.0)
		_check(tutorial.step == 3 and not tutorial._drift_seen and tutorial.completed_steps == 3,
			"reset during recovery requires a new drift")
		tutorial.replay()
		lab.state.velocity_m_s = Vector2(0.0, 5.0)
		lab.state.heading_rad = 0.0
		tutorial._process(0.0)
		lab.state.velocity_m_s = Vector2(0.0, 7.0)
		tutorial._process(0.0)
		_check(tutorial.step == 1, "full tutorial measures acceleration")
		lab.state.velocity_m_s = Vector2(0.0, 3.0)
		tutorial._process(0.0)
		_check(tutorial.step == 2, "full tutorial measures braking")
		lab.state.heading_rad = 0.1
		tutorial._process(0.0)
		_check(tutorial.step == 3, "full tutorial measures a bend")
		lab.drift_phase = DriftPhase.Phase.ENTRY
		tutorial._process(0.0)
		_check(tutorial.step == 4, "full tutorial measures drift entry")
		lab.drift_phase = DriftPhase.Phase.GRIP
		tutorial._process(0.0)
		_check(tutorial.step == 5, "full tutorial measures restored grip")
		lab.reset_to_authored_start()
		_check(tutorial.step == 6 and tutorial.completed_steps == 6,
			"full tutorial completes on committed reset")
		tutorial.replay()
		tutorial.step = 5
		tutorial.refresh()
		_check(game._tutorial.status_label.text.contains("hold " + OS.get_keycode_string(Key.KEY_R)), "tutorial reset current R prompt")
		var tutorial_resets := lab.reset_count
		game._tutorial._process(0.0)
		_check(game._tutorial.step == 5, "tutorial reset not advanced without reset")
		lab.reset_to_authored_start()
		_check(game._tutorial.step == 6 and game._tutorial.completed_steps == 1, "tutorial reset measured advancement")
		game._tutorial.replay()
		_check(game._tutorial.step == 0 and lab.reset_count > tutorial_resets, "tutorial replay retains actual reset count")
		game._tutorial._skip()
		lab.reset_to_authored_start()
		_check(game._tutorial.skipped and game._tutorial.step == 0, "tutorial reset does not bypass skip")
	# Exercise both brake-assisted and handbrake drift with committed commands.
	lab.set_auto_tick(false)
	for use_handbrake in [false, true]:
		lab.reset_to_authored_start()
		game._tutorial.replay()
		game._tutorial.step = 3
		var drift_seen := false
		var grip_seen := false
		var handbrake_entry_seen := false
		var driven_ticks := 0
		for index in range(200):
			var steer := 0.0
			var throttle := 1.0
			var brake := 0.0
			var handbrake := 0.0
			if index >= 120 and index < 160:
				steer = 1.0
				if index == 120:
					handbrake = 1.0 if use_handbrake else 0.0
					brake = 0.0 if use_handbrake else 1.0
			elif index >= 160:
				throttle = 0.0
			var driven = lab.step_once(DriverCommand.create(steer, throttle, brake, handbrake))
			if driven == null or driven.status != MotorBodyAdapter.Status.COMMITTED:
				break
			driven_ticks += 1
			if lab.drift_event == DriftPhase.Event.DRIFT_ENTRY_HANDBRAKE:
				handbrake_entry_seen = true
			if lab.drift_phase in [DriftPhase.Phase.ENTRY, DriftPhase.Phase.SUSTAINED]:
				drift_seen = true
			if drift_seen and lab.drift_phase == DriftPhase.Phase.GRIP:
				grip_seen = true
		# Simulate a render gap spanning the committed drift and recovery.
		game._tutorial._process(0.0)
		print("DRIVEN_TUTORIAL_PROBE ", JSON.stringify({"ticks": driven_ticks, "handbrake": use_handbrake,
			"drift_seen": drift_seen, "grip_seen": grip_seen, "handbrake_entry_seen": handbrake_entry_seen,
			"tutorial_step": game._tutorial.step, "failed": lab.failed, "halted": lab.halted}))
		_check(drift_seen and grip_seen and game._tutorial.step == 5 and (not use_handbrake or handbrake_entry_seen),
			"driven drift and recovery advance tutorial, handbrake=" + str(use_handbrake))
	lab.reset_to_authored_start()
	game._tutorial._skip()
	var moved := 0
	while moved < 4:
		var result: MotorBodyAdapter.Result = lab.step_once(DriverCommand.create(0.0, 1.0, 0.0, 0.0))
		if result != null and result.status == MotorBodyAdapter.Status.COMMITTED:
			moved += 1
	_check(lab.total_accepted_motion_m > 0.0, "real DriveLab motion")
	var attempt_before_reset := int(FlowSceneScript.flow.snapshot().attempt_id)
	var body_before_reset := lab.body.get_instance_id()
	var camera_before_reset := lab.camera_rig.get_camera().get_instance_id()
	var phase_events: Array = []
	lab.drift_phase_committed.connect(func(phase: int) -> void: phase_events.append(phase))
	var phase_events_before_invalid := phase_events.size()
	var invalid_tick = lab.step_once(null)
	_check(invalid_tick != null and invalid_tick.status != MotorBodyAdapter.Status.COMMITTED
		and phase_events.size() == phase_events_before_invalid, "invalid command emits no phase event")
	lab.reset_to_authored_start()
	lab._fail("explicit reset recovery fixture")
	_check(lab.failed, "genuine failure remains until explicit reset")
	var phase_events_before_refusal := phase_events.size()
	var refused_tick = lab.step_once(DriverCommand.create(1.0, 1.0, 0.0, 1.0))
	_check(refused_tick == null and phase_events.size() == phase_events_before_refusal,
		"refused tick emits no committed phase event")
	game._open_pause()
	_check(game._paused and not lab._running, "pause stops lab")
	_check(_find_button(game._pause_panel, "Reset Car") != null, "pause reset action present")
	game._reset_car()
	_check(not game._paused and lab._running and not lab.failed, "pause reset explicitly recovers and resumes")
	_check(lab.reset_count > 0 and lab.ticks_committed == 0 and lab.total_accepted_motion_m == 0.0, "pause reset reconciles telemetry")
	_check(int(FlowSceneScript.flow.snapshot().attempt_id) == attempt_before_reset, "pause reset same attempt")
	_check(FlowSceneScript.flow.accepted_result().is_empty(), "pause reset no result or credits")
	_check(lab.body.get_instance_id() == body_before_reset and lab.camera_rig.get_camera().get_instance_id() == camera_before_reset, "pause reset preserves body and camera")
	_check(game._elapsed_ticks == 0 and game._drift_ticks == 0, "pause reset restarts attempt telemetry")
	game._open_pause()
	game._resume()
	_check(not game._paused and lab._running, "resume starts lab")
	# Deterministic course-limit completion seam, then real UI submission.
	lab._running = false
	lab.halted = true
	lab.halt_reason = "course limit reached"
	await _frames(3)
	await _wait(RESULTS)
	_check(not FlowSceneScript.flow.accepted_result().is_empty() and FlowSceneScript.flow.accepted_result().outcome == GameFlow.Outcome.COMPLETED, "completed result accepted")
	_check(FlowSceneScript.practice_result.size() == 5, "measured telemetry retained")
	_check(FlowSceneScript.flow.accepted_result().finish_position == 1, "single player classified place one")
	_check(FlowSceneScript.flow.accepted_result().get("mode") == GameFlow.Mode.PRACTICE, "practice result mode")
	_check(FlowSceneScript.flow.accepted_result().get("reward_eligible") == false, "practice reward ineligible")
	_check(FlowSceneScript.flow.accepted_result().elapsed_ms >= 0, "elapsed telemetry")
	var first_attempt := int(FlowSceneScript.flow.accepted_result().attempt_id)
	(current_scene as FlowScene)._rematch()
	await _wait(GAME)
	_check(int(FlowSceneScript.flow.snapshot().attempt_id) == first_attempt + 1, "real results rematch")
	_check(FlowSceneScript.flow.snapshot().car_id == "car.slidewinder" and FlowSceneScript.flow.snapshot().profile_id == "player_one", "rematch preserves exact profile/car")
	var rematch := current_scene as GamePlaceholder
	rematch._open_pause()
	rematch._abandon()
	await _wait(MENU)
	_check(FlowSceneScript.flow.accepted_result().is_empty(), "real pause abandon no result")
	_check(FlowSceneScript.flow.snapshot().outcome == GameFlow.Outcome.ABANDONED, "abandon outcome")


func _restart_and_abandon_cases() -> void:
	FlowSceneScript.flow = GameFlow.new()
	FlowSceneScript.flow.apply_event(GameFlow.Event.JOIN)
	FlowSceneScript.flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "regression_driver", "car_id": "car.slidewinder"})
	FlowSceneScript.flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
	FlowSceneScript.flow.apply_event(GameFlow.Event.START_RACE)
	var old_attempt := int(FlowSceneScript.flow.snapshot().attempt_id)
	change_scene_to_file(GAME)
	await _wait(GAME)
	var game := current_scene as GamePlaceholder
	game._open_pause()
	game._restart()
	var restart_status := String(game._pause_status.text)
	# change_scene_to_file completes at frame end; the old scene still has
	# the same path until then, so settle before checking the replacement.
	await _frames(2)
	await _wait(GAME)
	var snapshot := FlowSceneScript.flow.snapshot()
	_check(int(snapshot.attempt_id) == old_attempt + 1, "pause restart allocates new attempt (status=%s snapshot=%s)" % [restart_status, JSON.stringify(snapshot)])
	_check(snapshot.car_id == "car.slidewinder" and snapshot.profile_id == "regression_driver", "catalog restart preserves exact profile/car")
	_check(FlowSceneScript.flow.accepted_result().is_empty(), "restart abandons old result")
	var stale := FlowSceneScript.flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": old_attempt, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1, "finish_position": 1})
	_check(stale.code == GameFlow.Refusal.ATTEMPT_MISMATCH, "restart old attempt result refused")
	(current_scene as GamePlaceholder).return_to_menu()
	await _wait(MENU)
	_check(FlowSceneScript.flow.apply_event(GameFlow.Event.JOIN).ok, "join for UI cancel case")
	change_scene_to_file("res://scenes/join.tscn")
	await _wait("res://scenes/join.tscn")
	(current_scene as FlowScene)._cancel()
	await _wait(MENU)
	_check(FlowSceneScript.flow.snapshot().state == GameFlow.State.MENU, "real UI cancel returns to menu")
	_check(FlowSceneScript.flow.accepted_result().is_empty(), "real UI cancel no rewards")


func _check_single_practice_entry(menu: Control) -> void:
	var visible_entries := 0
	for button in menu.find_children("*", "Button", true, false):
		var candidate := button as Button
		if candidate.is_visible_in_tree() and candidate.text.to_lower().contains("practice"):
			visible_entries += 1
		_check(candidate.text != "Join / Practice", "stale duplicate Practice label removed")
	_check(visible_entries == 1, "exactly one visible Practice entry (got %d)" % visible_entries)


## Player-visible flow copy (J41): every starter button names the car that the
## committed catalog lists for the ID it selects, and no visible text keeps the
## stale "graybox" wording.
func _check_flow_copy(scene: Node) -> void:
	var catalog := CarCatalogScript.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")
	_check(bool(catalog["ok"]), "car catalog loads for the flow copy check")
	for car_id: String in FlowSceneScript.CARS:
		var display_name := str(CarCatalogScript.entry_by_id(catalog["entries"], car_id).get("display_name", "?"))
		var button := _find_button(scene, "%s (%s)" % [display_name, car_id])
		_check(button != null and button.is_visible_in_tree(), "starter button names its catalog car: %s (%s)" % [display_name, car_id])
	var stale: Array[String] = []
	for node in scene.find_children("*", "", true, false):
		if (node is Label or node is Button) and (node as CanvasItem).is_visible_in_tree():
			var text := String(node.get("text"))
			if text.to_lower().contains("graybox"):
				stale.append(text)
	_check(stale.is_empty(), "no graybox wording in visible flow text: " + str(stale))


func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node as Button
	for child in node.get_children():
		var found := _find_button(child, text)
		if found != null:
			return found
	return null


func _layout_cases() -> void:
	for scale in [1.0, 1.25, 1.5]:
		root.content_scale_size = Vector2i(1920, 1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_factor = scale
		for path in [JOIN, SELECT, RESULTS]:
			FlowSceneScript.flow = GameFlow.new()
			if path == RESULTS:
				FlowSceneScript.flow.apply_event(GameFlow.Event.JOIN)
				FlowSceneScript.flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "player_one", "car_id": "comet"})
				FlowSceneScript.flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
				FlowSceneScript.flow.apply_event(GameFlow.Event.START_RACE)
				FlowSceneScript.flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": 1, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1000, "finish_position": 1})
				FlowSceneScript.practice_result = {"top_speed_m_s": 1.0, "distance_m": 2.0, "drift_sustained_ticks": 0, "max_drift_slip_deg": 0.0, "drift_active_s": 0.0}
			else:
				FlowSceneScript.flow.apply_event(GameFlow.Event.JOIN)
			var scene := load(path).instantiate() as Control
			root.add_child(scene)
			await _frames(2)
			_check(scene.size.x > 0 and scene.size.y > 0, "layout positive %.2f %s" % [scale, path])
			var font := scene.theme.default_font as FontFile
			_check(font != null and not font.allow_system_fallback, "no fallback %.2f %s" % [scale, path])
			scene.queue_free()
			await _frames(1)
	root.content_scale_factor = 1.0


func _wait(path: String) -> bool:
	for _i in range(120):
		if current_scene != null and current_scene.scene_file_path == path:
			return true
		await process_frame
	return false


func _frames(count: int) -> void:
	for _i in range(count):
		await process_frame


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("[ui-flow] FAIL: ", label)


func _finish() -> void:
	# Production teardown stops/detaches/frees voices synchronously. Give the
	# audio server mix thread time to release its final playback handles before
	# SceneTree shutdown. This drain is not audible approval.
	await _frames(8)
	# The dummy driver's audio thread is wall-clock driven; fixed-fps frame
	# draining alone can outrun its final mix before process exit.
	await create_timer(2.0).timeout
	var report := {
		"schema": "roadstorm.ui_flow_lab.v1", "pass": failures.is_empty(),
		"checks_total": checks, "checks_failed": failures.size(), "failures": failures,
		"negative_control": negative_mode, "cases": records,
		"limitations": ["Automated lab; no visual or audible approval.", "Course completion injected through existing halt reason.", "No gamepad, career rewards or full M5 acceptance."],
	}
	print("UI_FLOW_RESULT ", JSON.stringify(report))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(1 if not failures.is_empty() else 0)
