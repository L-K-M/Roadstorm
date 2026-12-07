extends SceneTree
## ci-timeout: 120
## Per-seat steering smoothing and auto-accelerate in LocalRaceControls and
## InputRouter: each slot's settings reach only that slot, defaults change
## nothing, and a replacement controller inherits the slot's settings.
## Run with: godot --headless --path <checkout> --script tests/input/test_seat_settings_input.gd
##
## Behavioural checks use only APIs that predate seat assists, with literal
## expectations, so the unmodified tree fails them on behaviour rather than on
## a parse error. Newer helpers are reached through `call()` for the same reason.

const DT := 1.0 / 60.0
## Stock digital ramp (full lock per second) and the documented ramp at the
## slot's maximum steering smoothing.
const STOCK_RAMP := 4.0
const SMOOTHEST_RAMP := 1.0

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_defaults_unchanged()
	_per_seat_application()
	_settings_follow_the_slot()
	_router_slot_settings_refusals()
	print("SEAT_SETTINGS_INPUT_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func settings(overrides: Dictionary = {}) -> Dictionary:
	var value := PlayerRoster.SlotSettings.new().to_dictionary()
	value.merge(overrides, true)
	return value


func player(slot: int, device: PlayerRoster.Device, p_settings: Dictionary) -> Dictionary:
	var kind := "keyboard" if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad"
	return {
		"slot": slot, "device_id": device.id(), "device_kind": kind,
		"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
		"car_id": "car.sparrow", "car_revision": "r1", "ready": true, "settings": p_settings,
		"binding_preset": BindingPreset.for_device(device.kind).to_dictionary(),
		"control_preference": {"mapping_id": device.default_mapping_id(), "deadzone": 0.15},
	}


func controls_for(players: Array, host: int) -> LocalRaceControls:
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run",
		"course_revision": "r1", "host_slot": host, "players": players,
		"stock_loaners": true, "career_rewards": false,
	})
	check(checked.ok, "fixture config validates: " + checked.code)
	var made := LocalRaceControls.from_config(checked.config)
	check(made.ok, "controls build: " + made.code)
	return made.controls


func command(result: Dictionary, slot: int) -> DriverCommand:
	for record: Dictionary in result["commands"]:
		if int(record["slot"]) == slot:
			return record["command"]
	return null


func frame(keys: Array = [], throttle := 0.0, brake := 0.0) -> Dictionary:
	var value := InputRouter.neutral_frame()
	value["keys"] = keys
	value["throttle"] = throttle
	value["brake"] = brake
	return value


## Default settings must leave the router's normalizer and the commands
## exactly as before: the stock ramp and the driver's own throttle.
func _defaults_unchanged() -> void:
	var controls := controls_for([player(0, PlayerRoster.Device.keyboard(), settings())], 0)
	check(controls.router().controls_for(0).get_digital_ramp_per_second() == STOCK_RAMP,
		"default smoothing keeps the stock digital ramp exactly")
	var result := controls.sample_tick(DT, {0: frame([KEY_D])})
	check(command(result, 0) != null and command(result, 0).throttle == 0.0, "default seat gets no throttle it did not press")
	check(is_equal_approx(command(result, 0).steer, 4.0 * DT), "default seat ramps one stock step")


## Three seats with different settings: each command and normalizer reflects
## only its own seat.
func _per_seat_application() -> void:
	var keyboard := PlayerRoster.Device.keyboard()
	var pad_a := PlayerRoster.Device.gamepad(0, "guid-a", "Pad A")
	var pad_b := PlayerRoster.Device.gamepad(1, "guid-b", "Pad B")
	var controls := controls_for([
		player(0, keyboard, settings({"steering_smoothing": 1.0})),
		player(1, pad_a, settings({"auto_accelerate": true})),
		player(2, pad_b, settings()),
	], 0)
	for slot in range(3):
		check(bool(controls.lifecycle().bind_participant(slot, "p%d" % slot).get("ok", false)), "seat %d bound" % slot)
	check(bool(controls.start_attempt().get("ok", false)), "three-seat attempt starts")
	var router := controls.router()
	check(router.controls_for(0).get_digital_ramp_per_second() == SMOOTHEST_RAMP,
		"seat 0 smoothing slows its own ramp")
	check(router.controls_for(1).get_digital_ramp_per_second() == STOCK_RAMP
		and router.controls_for(2).get_digital_ramp_per_second() == STOCK_RAMP,
		"seat 0 smoothing does not reach seats 1 and 2")
	var result := controls.sample_tick(DT, {0: frame([KEY_D]), 1: frame(), 2: frame()})
	check(is_equal_approx(command(result, 0).steer, SMOOTHEST_RAMP * DT),
		"smoothed keyboard seat moves one slow step")
	check(command(result, 0).throttle == 0.0, "seat 0 has no auto-accelerate")
	check(command(result, 1).throttle == 1.0, "seat 1 auto-accelerate fills its throttle")
	check(command(result, 2).throttle == 0.0, "seat 2 keeps its own zero throttle")
	result = controls.sample_tick(DT, {1: frame([], 0.0, 0.8)})
	check(command(result, 1).throttle == 0.0 and command(result, 1).brake == 0.8, "braking releases auto-accelerate")
	# Pause holds every seat neutral, auto-accelerate included.
	check(bool(controls.request_pause(0).get("ok", false)), "host pauses")
	result = controls.sample_tick(DT)
	check(command(result, 1).throttle == 0.0 and not bool(result["commands"][1]["authorized"]), "paused auto-accelerate seat stays neutral")


## A replacement controller inherits the slot's settings, not the device's.
func _settings_follow_the_slot() -> void:
	var original := PlayerRoster.Device.gamepad(0, "guid-original", "Original")
	var other := PlayerRoster.Device.gamepad(1, "guid-other", "Other")
	var controls := controls_for([
		player(0, original, settings({"auto_accelerate": true, "steering_smoothing": 0.5})),
		player(1, other, settings()),
	], 0)
	var lifecycle := controls.lifecycle()
	check(bool(lifecycle.bind_participant(0, "p0").get("ok", false)) and bool(lifecycle.bind_participant(1, "p1").get("ok", false)), "participants bound")
	check(bool(controls.start_attempt().get("ok", false)), "attempt starts")
	var lost := controls.device_disconnected(0)
	check(bool(lost.get("ok", false)), "slot 0 controller disconnects")
	check(controls.begin_device_replacement(0)["ok"], "replacement selection opens")
	var replacement := PlayerRoster.Device.gamepad(3, "guid-new", "Replacement")
	controls.offer_replacement_button(replacement, JOY_BUTTON_A, false)
	var claimed := controls.offer_replacement_button(replacement, JOY_BUTTON_A, true)
	check(bool(claimed.get("ok", false)), "replacement claims slot 0: " + str(claimed))
	check(controls.roster().device_at(0) != null and controls.roster().device_at(0).matches(replacement), "slot 0 now owned by the replacement")
	var kept := controls.roster().slot_settings(0)
	check(kept != null and kept.auto_accelerate and kept.steering_smoothing == 0.5, "slot settings survive the replacement")
	# Half smoothing is halfway between the stock and the smoothest ramp.
	check(is_equal_approx(controls.router().controls_for(0).get_digital_ramp_per_second(), 2.5),
		"replacement controller uses the slot's smoothing")
	check(controls.router().controls_for(1).get_digital_ramp_per_second() == STOCK_RAMP,
		"replacement leaves slot 1 untouched")


func _router_slot_settings_refusals() -> void:
	var router := InputRouter.new(PlayerRoster.new())
	var pad := PlayerRoster.Device.gamepad(0, "g", "Pad")
	check(router.attach_device(pad) == InputRouter.Refusal.NONE and router.accept_join(pad) == InputRouter.Refusal.NONE, "router join")
	var good := PlayerRoster.SlotSettings.new()
	good.steering_smoothing = 1.0
	check(router.call("set_slot_settings", 0, good) == 0, "router stores valid settings")
	check(router.controls_for(0).get_digital_ramp_per_second() == SMOOTHEST_RAMP, "router applies the new smoothing at once")
	var bad := PlayerRoster.SlotSettings.new()
	bad.fov_deg = 200.0
	check(router.call("set_slot_settings", 0, bad) != 0, "out-of-range settings refused")
	check(router.roster().slot_settings(0).fov_deg == PlayerRoster.DEFAULT_FOV_DEG, "refusal changes nothing")
	check(router.call("set_slot_settings", 2, PlayerRoster.SlotSettings.new()) != 0, "empty slot refused")
	var sample := PlayerRoster.SlotSettings.new()
	check(sample.call("from_dictionary", {"stability_assist": "standard"}) == null, "partial settings dictionary refused")
	var extra := sample.to_dictionary()
	extra["turbo"] = true
	check(sample.call("from_dictionary", extra) == null, "extra settings field refused")
	var integral := sample.to_dictionary()
	integral["fov_deg"] = 90
	var parsed: Variant = sample.call("from_dictionary", integral)
	check(parsed != null and parsed.fov_deg == 90.0, "integer JSON numbers accepted")
	var assisted: Variant = OneSlotControls.new().call("with_auto_accelerate", DriverCommand.create(0.3, 0.0, 0.04, 1.0))
	check(assisted != null and assisted.throttle == 1.0 and assisted.steer == 0.3 and assisted.handbrake == 1.0,
		"brake noise below the release level keeps auto-accelerate")
