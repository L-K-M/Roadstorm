extends SceneTree
## One isolated two-seat Garage lab: real lobby/UI/handoff/RaceWorld physics.

const Flow := preload("res://src/presentation/flow_scene.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	LocalLobbyScreen.reset_cup()
	var profile := Schema.default_profile()
	profile["upgrades"]["car.slidewinder"] = profile["upgrades"]["car.sparrow"].duplicate(true)
	for car in ["car.sparrow", "car.slidewinder"]:
		for category in ["engine", "tires"]:
			profile["upgrades"][car]["purchased"][category] = 2
	profile["upgrades"]["car.sparrow"]["equipped"] = {"engine": 2, "tires": 1, "chassis": 0}
	profile["upgrades"]["car.sparrow"]["paint_index"] = 3
	profile["upgrades"]["car.slidewinder"]["equipped"] = {"engine": 1, "tires": 2, "chassis": 0}
	profile["upgrades"]["car.slidewinder"]["paint_index"] = 1
	var sealed := Schema.seal(profile)
	_check(sealed.ok, "saved Garage fixture seals: " + sealed.code + ": " + sealed.message)
	Flow.profile_snapshot = sealed.profile
	Flow.has_valid_profile = true
	Flow.selected_profile_slot = 1
	change_scene_to_file("res://scenes/lobby.tscn")
	var lobby := await _scene("res://scenes/lobby.tscn") as LocalLobbyScreen
	_check(lobby != null and lobby.model != null, "real lobby loads the saved profile")
	if lobby == null or lobby.model == null:
		quit(1)
		return
	_check(lobby._garage_option.get_item_text(0) == "Stock (default)" and lobby._garage_option.get_item_text(1) == "Garage", "visible Stock default and Garage choice")
	for slot in [0, 2]:
		var device := PlayerRoster.Device.keyboard() if slot == 0 else PlayerRoster.Device.gamepad(1, "live-garage", "Garage pad")
		_check(lobby.attach_test_device(device)["ok"], "seat attaches")
		var joined: int = lobby.router.accept_join(device, slot)
		_check(joined == InputRouter.Refusal.NONE, "seat joins")
		lobby._apply_profile_slot(slot)
	_check(lobby.select_cup("cup.coastal")["ok"], "host opens the Local Cup")
	_check(not lobby._device_can_act(lobby._garage_option, 2, 0), "pad on a non-host slot cannot change the mode picker")
	_check(lobby.select_garage_mode(2, "garage")["code_name"] == "not_host", "non-host Garage model request is refused")
	lobby._has_saved_profile = false
	_check(lobby.select_garage_mode(0, "garage")["code_name"] == "invalid_profile", "guest/defaults cannot choose Garage")
	lobby._has_saved_profile = true
	lobby._refresh()
	lobby._garage_option.item_selected.emit(1)
	_check(lobby._cup_garage_mode == "garage", "real picker selects Garage")
	_check(lobby.car_ids() == ["car.sparrow", "car.balanced_starter", "car.slidewinder"], "lobby lists only unlocked cars")
	_check(lobby.select_car(0, "car.sparrow")["ok"] and lobby.select_car(2, "car.slidewinder")["ok"], "two saved cars selected")
	_check(lobby.set_ready(0, true)["ok"] and lobby.set_ready(2, true)["ok"], "two humans ready")
	lobby._refresh()
	_check(lobby._garage_option.disabled and not lobby.select_garage_mode(0, "stock")["ok"], "ready lineup freezes mode choice")
	var session: LocalCup
	var frozen_grid: Dictionary = {}
	var receipts: Dictionary = {}
	var replacement_pad := PlayerRoster.Device.gamepad(1, "live-garage-replacement", "Replacement pad")
	for round_index in 2:
		lobby._start_button.pressed.emit()
		var race := await _scene("res://scenes/race.tscn") as RaceWorld
		_check(race != null and race._initialized, "round %d initializes: %s" % [round_index + 1, race.setup_error if race else "missing"])
		if race == null or not race._initialized:
			break
		race.set_physics_process(false)
		session = race._cup_session
		_check(session.is_garage(), "the owned cup is Garage")
		_check(race.simulation.cars.size() == 8 and race._participant_for_slot.size() == 2, "eight cars and two human slots")
		_check(race._active_event.laps == 3 and race._active_event.course_id == session.snapshot().schedule[round_index], "three laps on the scheduled course")
		for row: Dictionary in race._cup_event.grid:
			var id: String = row.participant_id
			var car_id: String = row.car_id
			var receipt: Dictionary = row.loadout
			var loaded := race._load_selected_car(car_id)
			var top := float(loaded.source.engine.top_speed_kmh) / 3.6
			var expected := Loadout.apply_to_motor(loaded.tuning, receipt.levels, top).motor
			_check(_same_motor(race.simulation.tuning_by_id[id], expected), "motor matches saved configuration for " + id)
			_check(race._car_nodes[id].get_meta(&"paint_index") == receipt.paint_index, "paint matches saved configuration for " + id)
			if round_index == 0:
				frozen_grid[id] = [car_id, receipt]
				receipts[car_id] = receipt
			else:
				_check(frozen_grid[id] == [car_id, receipt], "second round preserves the frozen configuration for " + id)
		_check(race.flow.accepted_result().is_empty(), "no result before driving")
		if round_index == 0:
			_check(receipts["car.sparrow"].levels == {"engine": 2, "tires": 1, "chassis": 0}
				and receipts["car.slidewinder"].levels == {"engine": 1, "tires": 2, "chassis": 0}
				and receipts["car.balanced_starter"].levels == {"engine": 0, "tires": 0, "chassis": 0}, "first grid uses three distinguishable saved configurations")
			_check(race._local_controls.device_disconnected(2)["ok"], "P3 disconnects before the first Cup drive")
			race._apply_local_pause()
			race._request_device_replacement(2, 0)
			race._request_device_replacement(2, 0)
			var controls := race._local_controls
			_check(controls.pending_replacement_slot() == 2, "host authorizes the selected Cup seat")
			controls.offer_replacement_button(replacement_pad, JOY_BUTTON_A, false)
			var paired := controls.offer_replacement_button(replacement_pad, JOY_BUTTON_A, true)
			_check(bool(paired.get("ok", false)) and controls.device_for_slot(2).matches(replacement_pad),
				"replacement key reaches the first race without rebuilding the grid")
			var new_profile := Schema.default_profile("different_profile", "New Racer")
			var replacement := Schema.seal(new_profile)
			_check(replacement.ok, "replacement profile is valid")
			Flow.profile_snapshot = replacement.profile

		if round_index == 1:
			_check(race._local_controls.device_for_slot(2).matches(replacement_pad),
				"the next real race retains the replacement controller")
		await _drive_round(race)
		_check(race.simulation.state.is_finished and race.last_step_error.is_empty(), "round %d finishes through real physics" % (round_index + 1))
		_check(race.flow.snapshot().state == GameFlow.State.RESULTS and not race.flow.accepted_result().is_empty(), "actual race submits its classification")
		_check(session.completed_rounds() == round_index + 1, "round is committed once")
		if session.completed_rounds() != round_index + 1:
			break
		_check(session.snapshot().results[-1].finish_order.has("cup.slot.0"), "the keyboard participant completes three laps")
		_check(not race.flow.accepted_result().get("reward_eligible", true), "race submits no Career rewards")
		_check(race.return_to_menu(), "results return through the normal lobby transition")
		lobby = await _scene("res://scenes/lobby.tscn") as LocalLobbyScreen
		_check(lobby != null and lobby.model != null, "the lobby returns after results")
		if lobby == null or lobby.model == null:
			break
		await create_timer(0.12).timeout
		if round_index == 0:
			_check(lobby.profile.profile_id == "different_profile" and lobby.car_ids().size() == 3
				and lobby.profile.upgrades["car.sparrow"].equipped.engine == 0, "returned lobby reads a different profile with stock upgrades")
			_check(lobby.router.roster().device_at(2).matches(replacement_pad),
				"the intervening lobby keeps the replacement on the same seat")
			_check(lobby._cup_garage_mode == "garage" and lobby._garage_option.disabled, "returned lobby shows the session’s locked Garage mode")
			_check(lobby._displayed_loadout("car.sparrow") == receipts["car.sparrow"]
				and lobby._displayed_loadout("car.slidewinder") == receipts["car.slidewinder"], "returned picker describes each car's own saved configuration")
			_check(lobby.select_car(2, "car.balanced_starter")["ok"], "participant can switch to an unlocked frozen car")
			frozen_grid["cup.slot.2"] = ["car.balanced_starter", receipts["car.balanced_starter"]]
			_check(lobby.set_ready(0, true)["ok"] and lobby.set_ready(2, true)["ok"], "both participants are ready for the next round")
	_check(session != null and session.is_complete() and session.completed_rounds() == 2, "the two-round Garage Cup finishes in memory")
	LocalLobbyScreen.reset_cup()
	Flow.profile_snapshot = {}
	Flow.has_valid_profile = false
	print("LOCAL_CUP_GARAGE_LIVE_SUMMARY ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func _drive_round(race: RaceWorld) -> void:
	race._local_controls.focus_gained()
	if race.paused:
		race.toggle_pause()
	var samples := {0: InputRouter.neutral_frame(), 2: InputRouter.neutral_frame()}
	for _tick in 12:
		race.advance_fixed_tick(null, samples)
	for tick in 50000:
		if race.flow.snapshot().state == GameFlow.State.RESULTS or not race.last_step_error.is_empty():
			return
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
		if tick % 120 == 0:
			await process_frame


func _same_motor(a, b) -> bool:
	for property in a.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var av: Variant = a.get(property.name)
			var bv: Variant = b.get(property.name)
			if av is float and bv is float and is_nan(av) and is_nan(bv):
				continue
			if av is Array and bv is Array:
				if av.size() != bv.size():
					return false
				for index in av.size():
					if str(av[index].get("speed_m_s")) != str(bv[index].get("speed_m_s")) or str(av[index].get("acceleration_m_s2")) != str(bv[index].get("acceleration_m_s2")):
						return false
				continue
			if str(av) != str(bv):
				print("MOTOR_PROPERTY ", property.name, " actual=", av, " expected=", bv)
				return false
	return true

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
		printerr("LOCAL_CUP_GARAGE_LIVE_FAIL ", message)
