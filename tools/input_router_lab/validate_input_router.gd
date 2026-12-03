extends SceneTree
## Runnable synthetic multi-device contract lab. Exit 0 only when every check
## passes; --expect-failure inverts the verdict for the deliberate-failure probe.

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_run()
	print("INPUT_ROUTER_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func close_enough(a: float, b: float) -> bool:
	return absf(a - b) < 0.00001


func _run() -> void:
	var roster := PlayerRoster.new()
	var router := InputRouter.new(roster)
	var keyboard := PlayerRoster.Device.keyboard()
	var pads: Array[PlayerRoster.Device] = []
	check(router.attach_device(keyboard) == InputRouter.Refusal.NONE, "connect keyboard")
	for index in range(4):
		var pad := PlayerRoster.Device.gamepad(index, "guid-%d" % index, "Pad %d" % index)
		pads.append(pad)
		check(router.attach_device(pad) == InputRouter.Refusal.NONE, "connect pad %d" % index)

	# Unclaimed keyboard and pad A produce one join request per press, not a join.
	var join_frame := router.neutral_frame()
	join_frame["keys"] = [KEY_ENTER]
	check(router.set_raw(keyboard, join_frame) == InputRouter.Refusal.NONE, "set keyboard join")
	var result: Dictionary = router.tick(1.0 / 60.0)
	check(roster.player_count() == 0, "join press never auto-joins")
	check(result["events"].size() == 1 and result["events"][0]["kind"] == "join_request", "keyboard join request emitted")
	router.tick(1.0 / 60.0)
	check(roster.player_count() == 0, "held join does not repeat")
	check(router.accept_join(keyboard) == InputRouter.Refusal.NONE, "explicit lobby join")
	check(roster.slot_index_for_device(keyboard) == 0, "keyboard owns slot 0")
	join_frame = router.neutral_frame()
	join_frame["buttons"] = 1 << JOY_BUTTON_A
	check(router.set_raw(pads[0], join_frame) == InputRouter.Refusal.NONE, "set pad join")
	router.tick(1.0 / 60.0)
	check(roster.player_count() == 1, "unclaimed pad cannot auto-join")
	check(router.accept_join(pads[0], 2) == InputRouter.Refusal.NONE, "explicit pad slot 2")
	check(roster.slot_index_for_device(pads[0]) == 2, "pad owns chosen slot 2")
	for index in range(1, 3):
		check(router.accept_join(pads[index]) == InputRouter.Refusal.NONE, "join pad %d" % index)
	check(roster.player_count() == 4 and roster.host_slot() == 0, "four distinct slots and host")

	# Ownership: each device reaches only its own slot.
	var wasd := router.neutral_frame()
	wasd["keys"] = [KEY_W, KEY_D]
	check(router.set_raw(keyboard, wasd) == InputRouter.Refusal.NONE, "WASD frame")
	result = router.tick(1.0 / 60.0)
	check(result["commands"].size() == 4, "one command per owned human slot")
	for record in result["commands"]:
		if record["slot"] == 0:
			check(record["command"].throttle == 1.0 and close_enough(record["command"].steer, 4.0 / 60.0), "WASD routed to keyboard slot")
		else:
			check(record["command"].throttle == 0.0 and record["command"].steer == 0.0, "WASD absent from slot %d" % record["slot"])
	var arrows := router.neutral_frame()
	arrows["keys"] = [KEY_UP, KEY_LEFT]
	router.set_raw(keyboard, arrows)
	result = router.tick(1.0 / 60.0)
	check(roster.player_count() == 4, "arrows do not create another player")
	for record in result["commands"]:
		if record["slot"] == 0:
			check(record["command"].throttle == 1.0, "arrows accelerate in same keyboard slot")
	result = router.tick(1.0 / 60.0)
	for record in result["commands"]:
		if record["slot"] == 0:
			check(record["command"].steer < 0.0, "arrows steer left in same keyboard slot")

	# Pad defaults: stick, RT/LT, A handbrake, Y camera, X reset, R1 rear view.
	var pad_frame := router.neutral_frame()
	pad_frame["steer"] = 0.575
	pad_frame["throttle"] = 0.8
	pad_frame["brake"] = 0.25
	pad_frame["handbrake"] = true
	pad_frame["buttons"] = (1 << JOY_BUTTON_Y) | (1 << JOY_BUTTON_X) | (1 << JOY_BUTTON_RIGHT_SHOULDER)
	router.set_raw(pads[0], pad_frame)
	result = router.tick(1.0 / 60.0)
	check(result["events"].size() == 2, "pad camera/rear actions emitted; reset is a command edge")
	for record in result["commands"]:
		if record["slot"] == 2:
			var command: DriverCommand = record["command"]
			check(close_enough(command.steer, 0.5), "default radial-equivalent stick normalization")
			check(command.throttle == 0.8 and command.brake == 0.25 and command.handbrake == 1.0, "default pad axes and south handbrake")
			check(command.reset_requested, "north reset edge")

	# Atomic conflict refusal: copy snapshot and every controls tuning before.
	var snapshot: Dictionary = roster.snapshot()
	var preset := BindingPreset.keyboard_default()
	var bad_bindings := {
		"steer_left": [KEY_W], "steer_right": [KEY_D], "throttle": [KEY_W],
		"brake": [KEY_S], "handbrake": [KEY_SPACE], "camera": [KEY_C],
		"reset": [KEY_R], "rear_view": [KEY_SHIFT], "pause": [KEY_ESCAPE],
	}
	check(BindingPreset.from_bindings(PlayerRoster.Device.DeviceKind.KEYBOARD, bad_bindings) == null, "conflicting preset refused at construction")
	var custom_bindings := preset.bindings.duplicate(true)
	custom_bindings["throttle"] = [KEY_T]
	var conflicting := BindingPreset.from_bindings(PlayerRoster.Device.DeviceKind.KEYBOARD, custom_bindings, 0.2, 1.5)
	check(conflicting != null, "custom binding construction sanity")
	# Valid preset first, then a mutated public-field conflict attempt.
	var valid_bindings := preset.bindings.duplicate(true)
	valid_bindings["throttle"] = [KEY_T]
	var valid := BindingPreset.from_bindings(PlayerRoster.Device.DeviceKind.KEYBOARD, valid_bindings, 0.2, 1.5)
	check(valid != null, "valid remap constructed")
	check(router.set_preset(keyboard, valid) == InputRouter.Refusal.NONE, "valid remap accepted")
	snapshot = roster.snapshot()
	valid.bindings["throttle"] = [KEY_D]
	check(router.set_preset(keyboard, valid) == InputRouter.Refusal.INVALID_PRESET, "mutated conflict remap refused")
	check(roster.snapshot() == snapshot, "refused remap leaves roster atomic")
	check(router.preset_for(keyboard).bindings["throttle"] == [KEY_T], "refused remap leaves preset atomic")
	check(close_enough(router.controls_for(0).get_steer_deadzone(), 0.2), "refused remap leaves deadzone atomic")
	check(close_enough(router.controls_for(0).get_steer_sensitivity(), 1.5), "refused remap leaves sensitivity atomic")
	check(router.controls_for(0).configure(0.2, 1.5, 4.0), "controls configuration sanity")
	var invalid_frame := router.neutral_frame()
	invalid_frame["steer"] = NAN
	var before_frame := router.neutral_frame()
	router.set_raw(keyboard, before_frame)
	check(router.set_raw(keyboard, invalid_frame) == InputRouter.Refusal.INVALID_FRAME, "nonfinite frame refused")
	router.set_raw(pads[1], before_frame)
	result = router.tick(1.0 / 60.0)
	check(result["commands"].size() == 4, "invalid frame did not suppress other slots")

	# Deadzone and sensitivity flow through OneSlotControls.
	router.set_raw(keyboard, router.neutral_frame())
	router.set_raw(pads[0], router.neutral_frame())
	router.set_preset(pads[0], BindingPreset.from_bindings(PlayerRoster.Device.DeviceKind.GAMEPAD, BindingPreset.gamepad_default().bindings, 0.2, 0.5))
	var inside := router.neutral_frame()
	inside["steer"] = 0.15
	router.set_raw(pads[0], inside)
	result = router.tick(1.0 / 60.0)
	for record in result["commands"]:
		if record["slot"] == 2:
			check(record["command"].steer == 0.0, "inside deadzone is zero")
	var outside := router.neutral_frame()
	outside["steer"] = 0.6
	router.set_raw(pads[0], outside)
	result = router.tick(1.0 / 60.0)
	for record in result["commands"]:
		if record["slot"] == 2:
			check(close_enough(record["command"].steer, 0.25), "sensitivity applied through OneSlotControls")
	check(close_enough(roster.preference_for(pads[0]).deadzone, 0.2), "deadzone persisted in roster preference")

	# Command consumption and hard two-tick expiry.
	router.tick(1.0 / 60.0)
	check(router.pending_commands().size() == 4, "pending commands present")
	var first := router.pending_commands()[0]
	check(router.consume(int(first["slot"])), "consume owned command")
	check(not router.consume(int(first["slot"])), "double consume refused")
	router.lifecycle().request_pause()
	router.tick(1.0 / 60.0)
	router.tick(1.0 / 60.0)
	check(router.pending_commands().is_empty(), "unconsumed commands expire after two ticks")
	check(router.telemetry()["expired"] >= 4, "expiry telemetry counts removed commands")
	router.lifecycle().request_resume()

	# Active race: unclaimed presses emit nothing, explicit join refuses atomically.
	check(router.lifecycle().start_attempt()["ok"], "start synthetic attempt")
	var live_roster := PlayerRoster.new()
	var live_router := InputRouter.new(live_roster)
	var late_pad := PlayerRoster.Device.gamepad(0, "late", "Late")
	check(live_router.attach_device(late_pad) == InputRouter.Refusal.NONE, "attach unclaimed live-session pad")
	check(live_router.lifecycle().start_attempt()["ok"], "start empty live attempt for join gate")
	var late_frame := live_router.neutral_frame()
	late_frame["buttons"] = 1 << JOY_BUTTON_A
	live_router.set_raw(late_pad, late_frame)
	var live_result: Dictionary = live_router.tick(1.0 / 60.0)
	check(live_result["events"].is_empty(), "unclaimed live press emits no join request")
	var live_snapshot: Dictionary = live_roster.snapshot()
	check(live_router.accept_join(late_pad) == InputRouter.Refusal.LOBBY_ONLY, "unclaimed mid-race join refused lobby-only")
	check(live_roster.snapshot() == live_snapshot, "mid-race join refusal atomic")
	check(router.accept_join(keyboard) == InputRouter.Refusal.LOBBY_ONLY, "owned mid-race rejoin refused lobby-only")

	# Reused index fingerprint mismatch and fresh-neutral reconnect gate.
	var rejected_reuse := PlayerRoster.Device.gamepad(0, "different-guid", "Replacement")
	check(router.attach_device(rejected_reuse) == InputRouter.Refusal.DEVICE_EXISTS, "connected index cannot be overwritten")
	check(router.detach_device(PlayerRoster.Device.gamepad(0, "wrong", "Wrong"))["code_name"] == "fingerprint_mismatch", "wrong GUID disconnect refused")
	var disconnect_result: Dictionary = router.detach_device(pads[0])
	check(disconnect_result["ok"] and router.lifecycle().is_paused(), "disconnect pauses live attempt")
	check(router.set_raw(pads[0], outside) == InputRouter.Refusal.INVALID_FRAME, "disconnected input refused")
	check(router.reconnect(pads[0])["ok"], "recorded device reconnects")
	check(router.lifecycle().is_neutral_required(2), "reconnect requires fresh neutral input")
	check(router.lifecycle().request_resume()["ok"], "explicit resume accepted after reconnect")
	result = router.tick(1.0 / 60.0)
	check(not router.lifecycle().is_neutral_required(2), "reconnect gate cleared by neutral tick")

	# Explicit reused-index replacement preserves slot settings and host.
	var before_settings: Dictionary = roster.slot_settings(2).to_dictionary()
	router.lifecycle().request_pause()
	var reused := PlayerRoster.Device.gamepad(0, "reused-guid", "Reused pad")
	check(router.replace_device(2, reused)["ok"], "explicit reused-index replacement accepted while paused")
	check(roster.device_at(2).guid == "reused-guid", "replacement fingerprint owns slot")
	check(roster.slot_settings(2).to_dictionary() == before_settings, "replacement preserves slot settings")
	check(roster.host_slot() == 0, "replacement preserves host")
	check(router.set_raw(pads[0], router.neutral_frame()) == InputRouter.Refusal.FINGERPRINT_MISMATCH, "old fingerprint cannot submit after reused-index replacement")
	check(router.lifecycle().request_resume()["ok"], "resume after replacement")
	router.tick(1.0 / 60.0)
	check(not router.lifecycle().is_neutral_required(2), "replacement requires and accepts neutral input")

	# Focus loss clears held throttle; no retirement.
	router.set_raw(keyboard, wasd)
	router.tick(1.0 / 60.0)
	router.lifecycle().on_focus_lost()
	router.lifecycle().on_focus_gained()
	router.lifecycle().request_resume()
	router.set_raw(keyboard, router.neutral_frame())
	result = router.tick(1.0 / 60.0)
	for record in result["commands"]:
		check(record["command"].throttle == 0.0 and record["command"].steer == 0.0, "focus clear removes held input on slot %d" % record["slot"])
	check(router.lifecycle().is_attempt_live() and not router.lifecycle().is_attempt_retired(), "focus loss never retires attempt")
