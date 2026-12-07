extends SceneTree
## Synthetic J52 adapter contract lab. No physical controllers are required.

var checks := 0
var failures := 0

func _initialize() -> void:
	check(LocalRaceControls._bounded_axis(-1.0, 0.0) == 0.0, "negative OS trigger rests at zero")
	check(LocalRaceControls._bounded_axis(1.2, 0.0) == 1.0, "overshooting OS trigger clamps")
	check(LocalRaceControls._bounded_axis(NAN, -1.0) == 0.0, "nonfinite OS steering is neutral")
	check(LocalRaceControls._bounded_axis(-0.65, -1.0) == -0.65, "negative OS steering is preserved")
	_run()
	print("LOCAL_RACE_CONTROLS_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: ", message)

func near(a: float, b: float) -> bool:
	return absf(a - b) < 0.00001

func player(slot: int, device: PlayerRoster.Device, sensitivity: float = 1.0) -> Dictionary:
	var kind := "keyboard" if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad"
	return {
		"slot": slot, "device_id": device.id(), "device_kind": kind,
		"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
		"car_id": "car.sparrow", "car_revision": "r1", "ready": true,
		# Auto-accelerate now rewrites throttle, so it stays off here: these
		# checks follow each seat's raw throttle through routing.
		"settings": {
			"stability_assist": PlayerRoster.STABILITY_STRONG, "auto_accelerate": false,
			"steering_smoothing": 0.25, "camera_mode": PlayerRoster.CAMERA_HOOD,
			"fov_deg": 90.0, "hud_scale": 1.25,
		},
		"binding_preset": BindingPreset.for_device(device.kind).to_dictionary(),
		"control_preference": {"mapping_id": device.default_mapping_id(), "deadzone": 0.15},
	}

func config(players: Array, host: int) -> LocalRaceConfig:
	var value := {
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run",
		"course_revision": "r1", "host_slot": host, "players": players,
		"stock_loaners": true, "career_rewards": false,
	}
	var checked := LocalRaceConfig.validate(value)
	check(checked.ok, "fixture validates: " + checked.code)
	return checked.config

func create(p_config: LocalRaceConfig) -> LocalRaceControls:
	var made := LocalRaceControls.from_config(p_config)
	check(made.ok, "factory succeeds: " + made.code)
	return made.controls


func command(records: Array, slot: int) -> DriverCommand:
	for record: Variant in records:
		if int(record["slot"]) == slot:
			return record["command"]
	return null

func _run() -> void:
	var keyboard := PlayerRoster.Device.keyboard()
	var pad := PlayerRoster.Device.gamepad(2, "exact-guid", "Exact Pad")
	var controls := create(config([player(0, keyboard), player(2, pad)], 2))
	check(controls.configured_slots() == [0, 2], "sparse configured slots")
	check(controls.roster().host_slot() == 2, "sparse host preserved")
	check(controls.roster().device_at(2).fingerprint() == pad.fingerprint(), "exact device fingerprint")
	check(controls.roster().slot_settings(2).camera_mode == PlayerRoster.CAMERA_HOOD, "slot settings restored")
	check(controls.router().preset_for(pad).device_kind == PlayerRoster.Device.DeviceKind.GAMEPAD, "preset restored")

	# Four different raw samples must never fall back to another device.
	var pads: Array[PlayerRoster.Device] = []
	var players: Array = []
	for index in range(4):
		var device := PlayerRoster.Device.gamepad(index, "guid-%d" % index, "Pad %d" % index)
		pads.append(device)
		players.append(player(index, device))
	var four := create(config(players, 0))
	var samples: Dictionary = {}
	for index in range(4):
		var frame := InputRouter.neutral_frame()
		frame["steer"] = float(index) * 0.1
		frame["throttle"] = float(index + 1) * 0.1
		samples[index] = frame
	var result: Dictionary = four.sample_tick(1.0 / 60.0, samples)
	check(result["commands"].size() == 4, "four explicit commands")
	for index in range(4):
		check(near(command(result["commands"], index).throttle, float(index + 1) * 0.1), "pad %d owns its raw sample" % index)

	# Keyboard plus gamepad, and sparse ownership: no fallback for empty slot 1.
	var key_frame := InputRouter.neutral_frame()
	key_frame["keys"] = [KEY_W, KEY_D]
	var pad_frame := InputRouter.neutral_frame()
	pad_frame["steer"] = 0.575
	pad_frame["throttle"] = 0.8
	pad_frame["brake"] = 0.25
	result = controls.sample_tick(1.0 / 60.0, {0: key_frame, 2: pad_frame})
	check(result["commands"].size() == 2, "only configured seats produce commands")
	check(command(result["commands"], 0).throttle == 1.0, "keyboard routes to slot 0")
	check(near(command(result["commands"], 2).steer, 0.5), "gamepad routes to sparse slot 2")
	check(controls.roster().device_at(1) == null, "no accidental empty-slot controller")
	result = controls.sample_tick(1.0 / 60.0)
	check(command(result["commands"], 0).throttle == 0.0 and command(result["commands"], 2).throttle == 0.0, "missing samples are fresh neutral")

	# Individual preset sensitivity remains isolated across identical axes.
	var low_players: Array = []
	for index in range(4):
		var data := player(index, pads[index])
		data["binding_preset"]["sensitivity"] = 0.5 if index < 2 else 2.0
		low_players.append(data)
	var isolated := create(config(low_players, 0))
	var identical: Dictionary = {}
	for index in range(4):
		var frame := InputRouter.neutral_frame()
		frame["steer"] = 0.5
		identical[index] = frame
	result = isolated.sample_tick(1.0 / 60.0, identical)
	for index in range(4):
		var expected := 0.20588235294 if index < 2 else 0.82352941176
		check(near(command(result["commands"], index).steer, expected), "preset sensitivity isolated at slot %d" % index)

	# Deliberate refusals do not produce commands.
	check(not controls.sample_tick(NAN)["ok"], "nonfinite dt refused")
	check(not controls.sample_tick(1.0 / 60.0, {1: key_frame})["ok"], "unowned slot refused")
	var bad := key_frame.duplicate(true)
	bad["throttle"] = 2.0
	check(not controls.sample_tick(1.0 / 60.0, {0: bad})["ok"], "out-of-range raw refused")
	var impostor := PlayerRoster.Device.gamepad(2, "wrong-guid", "Other")
	check(controls.router().set_raw(impostor, pad_frame) == InputRouter.Refusal.FINGERPRINT_MISMATCH, "reused index fingerprint refused")
	var mutated := controls.config()
	mutated["players"][0]["binding_preset"]["bindings"]["throttle"] = []
	var checked := LocalRaceConfig.validate(mutated)
	check(not checked.ok, "mutated config no longer validates")
	check(not LocalRaceControls.from_config(null).ok, "null config refused")
	check(not controls.sample_os_tick(1.0 / 60.0)["ok"], "missing production gamepad refused without fallback")
	check(controls._os_frame(pad) == InputRouter.neutral_frame(), "OS sampler accepts a configured nonzero gamepad index")
	var pause_only := create(config([player(0, keyboard)], 0))
	pause_only.sample_tick(1.0 / 60.0, {0: key_frame})
	check(pause_only.request_pause(0)["ok"] and pause_only.request_resume()["ok"], "host can explicitly pause and resume without a paused simulation tick")
	var after_pause := pause_only.sample_tick(1.0 / 60.0, {0: key_frame})
	check(command(after_pause["commands"], 0).throttle == 0.0, "pause clears held throttle even when no ticks are sampled while paused")

	# Fixed 60 Hz sequence exercises the same caller-owned timestep contract.
	var sixty := create(config([player(3, PlayerRoster.Device.gamepad(0, "solo", "Solo"))], 3))
	var sixty_frame := InputRouter.neutral_frame()
	sixty_frame["throttle"] = 0.5
	for tick in range(120):
		var fixed: Dictionary = sixty.sample_tick(1.0 / 60.0, {3: sixty_frame})
		check(fixed["commands"].size() == 1 and command(fixed["commands"], 3).throttle == 0.5, "fixed 60Hz tick %d" % tick)

	# Focus loss releases held input and requires explicit resume.
	controls.sample_tick(1.0 / 60.0, {0: key_frame})
	check(controls.focus_lost()["ok"] and controls.lifecycle().is_paused(), "focus loss pauses")
	check(not controls.lifecycle().request_resume()["ok"], "resume blocked while focus lost")
	controls.focus_gained()
	result = controls.sample_tick(1.0 / 60.0, {0: key_frame})
	check(command(result["commands"], 0).throttle == 0.0 and not bool(result["commands"][0]["authorized"]), "paused seat explicit neutral")
	check(controls.request_resume()["ok"], "explicit resume")
	result = controls.sample_tick(1.0 / 60.0, {0: key_frame})
	check(command(result["commands"], 0).throttle == 0.0, "post-resume held state cleared")

	# Disconnect pauses live attempt, drops retained input, reconnect needs neutral.
	check(controls.lifecycle().start_attempt()["ok"], "attempt starts")
	controls.sample_tick(1.0 / 60.0, {2: pad_frame})
	check(controls.device_disconnected(2)["ok"], "configured device disconnects")
	check(controls.lifecycle().is_paused(), "live disconnect pauses")
	var missing_while_paused := controls.sample_tick(1.0 / 60.0, {0: key_frame})
	check(missing_while_paused["ok"] and missing_while_paused["commands"].size() == 2, "missing disconnected seat receives a neutral command")
	result = controls.sample_tick(1.0 / 60.0, {2: pad_frame})
	check(not bool(result["commands"][1]["authorized"]), "disconnected input refused by lifecycle")
	check(controls.device_reconnected(2)["ok"], "recorded fingerprint reconnects")
	check(controls.request_resume()["ok"], "resume after reconnect")
	result = controls.sample_tick(1.0 / 60.0, {2: pad_frame})
	check(command(result["commands"], 2).throttle == 0.0, "stale nonneutral input cannot resurrect")
	var resting_pad := InputRouter.neutral_frame()
	resting_pad["steer"] = 0.05
	result = controls.sample_tick(1.0 / 60.0, {2: resting_pad})
	check(bool(result["commands"][1]["authorized"]), "fresh neutral releases reconnect gate")
	result = controls.sample_tick(1.0 / 60.0, {2: pad_frame})
	check(command(result["commands"], 2).throttle == 0.8, "authorized drive resumes only after neutral")

	# Pause button follows the existing lifecycle action path.
	result = controls.sample_tick(1.0 / 60.0, {0: InputRouter.neutral_frame(), 2: pad_frame})
	pad_frame["buttons"] = 1 << JOY_BUTTON_START
	result = controls.sample_tick(1.0 / 60.0, {0: key_frame, 2: pad_frame})
	check(controls.lifecycle().is_paused(), "configured pause button routes to lifecycle")
	check(command(result["commands"], 0).throttle == 0.0 and not result["commands"][0]["authorized"], "later-seat pause suppresses earlier-seat command in the same tick")
