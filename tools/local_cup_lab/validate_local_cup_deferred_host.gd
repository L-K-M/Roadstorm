extends SceneTree
## Real paused Local Cup: last connected host withdraws while P3 is disconnected.
## The disconnected seat keeps its cup/device ownership and the retired host
## yields only when P3 reconnects. This lab does not run a second race.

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
	var survivor := PlayerRoster.Device.gamepad(1, "deferred-host-survivor-guid")
	for slot in [0, 2]:
		var device := PlayerRoster.Device.keyboard() if slot == 0 else survivor
		_check(lobby.attach_test_device(device)["ok"], "seat attaches")
		_check(lobby.router.accept_join(device, slot) == InputRouter.Refusal.NONE, "seat joins")
		lobby._apply_profile_slot(slot)
		_check(lobby.select_car(slot, "car.sparrow")["ok"] and lobby.set_ready(slot, true)["ok"], "seat readies")
	lobby._test_emit_only = false
	lobby._start_button.pressed.emit()
	var race := await _scene("res://scenes/race.tscn") as RaceWorld
	_check(race != null and race._initialized, "RaceWorld initializes")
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
	var lifecycle := race._local_controls.lifecycle()
	var roster := race._local_controls.roster()
	var frozen_grid: Array = race._cup_session.event()["event"]["grid"].duplicate(true)
	var disconnected := race._local_controls.device_disconnected(2)
	_check(bool(disconnected["ok"]) and lifecycle.is_slot_unavailable(2), "P3 disconnects through the public local controls")
	_check(lifecycle.host_slot() == 0, "P1 remains host while P3 is only disconnected")
	if not race.paused:
		race.toggle_pause()
	_check(race.paused and lifecycle.is_attempt_live(), "P3 disconnect pauses a live attempt")

	race._request_cup_withdrawal(0, 0)
	race._request_cup_withdrawal(0, 0)
	_check(lifecycle.is_slot_retired(0), "confirmed last-connected-host withdrawal retires P1")
	_check(lifecycle.host_slot() == 0, "retired host waits with no eligible survivor")
	_check(not lifecycle.is_slot_retired(2) and not lifecycle.is_slot_ai(2), "P3 is not silently retired or withdrawn")
	_check(roster.slot_index_for_device(survivor) == 2, "P3 retains its original device and seat")
	_check(race.simulation.state.participant("cup.slot.2").status == Simulation.RaceState.ParticipantStatus.ACTIVE, "P3 is not silently withdrawn in RaceState")
	_check(race.simulation.state.participant("cup.slot.0").status == Simulation.RaceState.ParticipantStatus.WITHDRAWN, "P1 withdrawal is classified DNF")
	_check(not race._cup_session.snapshot()["ended_without_scoring"] and race._cup_session.completed_rounds() == 0, "cup stays live with no awarded round")
	_check(race.paused and lifecycle.is_attempt_live(), "attempt remains live and paused after withdrawal")
	_check(race._cup_session.event()["event"]["grid"] == frozen_grid, "frozen cup seats and assignments do not change")
	_check(race.last_step_error.is_empty(), "withdrawal records no step error")

	var reconnected := race._local_controls.device_reconnected(2)
	_check(bool(reconnected["ok"]), "P3 reconnects through the public local controls")
	_check(reconnected.get("host_changed", false), "reconnect reports deferred host succession")
	_check(reconnected.get("previous_host_slot", -1) == 0 and reconnected.get("host_slot", -1) == 2, "authority moves from retired P1 to surviving P3")
	_check(lifecycle.host_slot() == 2 and roster.host_slot() == 2, "lifecycle and roster agree on P3 authority")
	_check(race.paused and lifecycle.is_attempt_live() and not lifecycle.can_advance_race(), "P3 reconnect does not auto-resume or retire the attempt")
	_check(lifecycle.is_slot_retired(0) and lifecycle.active_human_slots() == [2], "old host stays retired and P3 is the sole active human")
	_check(roster.slot_index_for_device(survivor) == 2, "reconnect preserves P3 device ownership")
	_check(race._cup_session.event()["event"]["grid"] == frozen_grid, "reconnect leaves the frozen grid unchanged")
	_check(race.last_step_error.is_empty(), "reconnect records no step error")
	race.toggle_pause()
	_check(not race.paused and lifecycle.can_advance_race(), "the surviving host can explicitly resume")
	var tick := race.simulation.state.race_ticks
	race.advance_fixed_tick(null, {2: InputRouter.neutral_frame()})
	_check(race.simulation.state.race_ticks == tick + 1 and race.last_step_error.is_empty(), "the resumed attempt advances")
	_check(race.return_to_menu(), "the recovered attempt can return to the menu")
	_check(await _scene("res://scenes/main_menu.tscn") != null, "normal menu loads after abandoning")
	LocalLobbyScreen.reset_cup()
	await create_timer(0.30).timeout
	print("LOCAL_CUP_DEFERRED_HOST_RESULT ", JSON.stringify({"checks": checks, "failures": failures}))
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
		printerr("LOCAL_CUP_DEFERRED_HOST_FAIL ", message)
