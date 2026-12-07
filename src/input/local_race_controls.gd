class_name LocalRaceControls
extends RefCounted
## Race-owned local seats created from an already validated LocalRaceConfig.
##
## `from_config()` revalidates the complete handoff before constructing any
## roster/router state. It preserves sparse slots, host, exact device identity,
## per-slot settings and per-device presets. It never joins the lobby or mutates
## a profile. There is no global input singleton.
##
## `sample_tick(dt, samples)` is the bounded deterministic raw-sample seam:
## samples maps configured slot indices to complete InputRouter frames. Missing
## seats use fresh neutral input. `sample_os_tick(dt)` reads the configured
## keyboard/gamepads through Godot Input. Both return exactly one record per
## configured slot, including a neutral command when lifecycle suppresses that
## seat. Device loss and focus are explicit notifications routed through the
## existing SessionLifecycle. Reconnect requires fresh neutral input before a
## slot can drive; no disconnected sample is retained.
##
## Each slot's settings apply to that slot only: steering smoothing sets its
## digital steering ramp (through InputRouter) and auto-accelerate fills the
## throttle of its authorized commands. Neither reads another slot.
##
## Manual reset. Each configured seat owns one `ResetHoldGate` fed with that
## seat's own command, so a record's `reset` is true only on the tick where
## that seat has held its reset binding (R / Y by default) for one continuous
## second. Unauthorized ticks feed a neutral command, which cancels progress,
## and every lifecycle input clear also clears the gates. The caller decides
## what a fired reset does; this adapter never touches a car.

const SCHEMA := "roadstorm.local_race_controls.result.v1"

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var controls: LocalRaceControls


static func from_config(p_config: LocalRaceConfig) -> Result:
	var result := Result.new()
	if p_config == null:
		return _fail(result, "invalid_type", "a validated LocalRaceConfig is required")
	var checked := LocalRaceConfig.validate(p_config.to_dictionary())
	if not checked.ok:
		return _fail(result, checked.code, checked.message)
	var controls := LocalRaceControls.new()
	controls._config = p_config.to_dictionary()
	controls._configured_slots.clear()
	# Joining through the router preserves its preset/controls configuration.
	# Configure in slot order so a failure cannot depend on player array order.
	var players: Array = checked.config.players.duplicate(true)
	players.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["slot"]) < int(b["slot"]))
	for player: Variant in players:
		var data: Dictionary = player
		var slot := int(data["slot"])
		var device := _device_from(data)
		var kind := device.kind
		var preset := BindingPreset.from_bindings(
			kind, data["binding_preset"]["bindings"],
			float(data["binding_preset"]["deadzone"]),
			float(data["binding_preset"]["sensitivity"])
		)
		var refusal := controls._router.connect_with_preset(device, preset)
		if refusal != InputRouter.Refusal.NONE:
			return _fail(result, "connect_" + InputRouter.refusal_name(refusal), "could not connect configured device")
		refusal = controls._router.accept_join(device, slot)
		if refusal != InputRouter.Refusal.NONE:
			return _fail(result, "join_" + InputRouter.refusal_name(refusal), "could not claim configured slot")
		# Through the router, so the slot's steering smoothing reaches its
		# normalizer as well as the roster.
		var settings := PlayerRoster.SlotSettings.from_dictionary(data["settings"])
		if settings == null or controls._router.set_slot_settings(slot, settings) != InputRouter.Refusal.NONE:
			return _fail(result, "invalid_settings", "could not restore configured slot settings")
		if controls._roster.set_ready(slot, true) != PlayerRoster.Refusal.NONE:
			return _fail(result, "not_ready", "could not restore ready state")
		controls._configured_slots.append(slot)
		controls._reset_gates[slot] = ResetHoldGate.new()
		controls._frame_validator.attach_device(device)
	if controls._roster.transfer_host(int(checked.config.host_slot)) != PlayerRoster.Refusal.NONE:
		return _fail(result, "invalid_host", "could not restore host slot")
	result.ok = true
	result.controls = controls
	return result


var _config: Dictionary = {}
var _configured_slots: Array[int] = []
var _roster := PlayerRoster.new()
var _lifecycle := SessionLifecycle.new(_roster)
var _router := InputRouter.new(_roster, _lifecycle)
var _frame_validator := InputRouter.new(PlayerRoster.new())
var _fresh_neutral_slots: Dictionary = {}
var _replacement_slot := -1
var _replacement_held: Dictionary = {}
var _reset_gates: Dictionary = {} # slot -> ResetHoldGate


func roster() -> PlayerRoster:
	return _roster


func lifecycle() -> SessionLifecycle:
	return _lifecycle


func router() -> InputRouter:
	return _router


func configured_slots() -> Array[int]:
	return _configured_slots.duplicate()


func config() -> Dictionary:
	return _config.duplicate(true)


## Return the exact configured owner of a slot, or null. Copies prevent a
## caller from changing the adapter's roster through a Device reference.
func device_for_slot(p_slot: int) -> PlayerRoster.Device:
	if not _configured_slots.has(p_slot):
		return null
	return _roster.device_at(p_slot)


## Sample only configured seats. Unknown/extra slots, malformed frames and
## reused routing indices with different GUIDs refuse the whole tick atomically.
## A sample is raw state, not an impulse: callers replace it each tick.
func sample_tick(p_dt: float, p_samples: Dictionary = {}) -> Dictionary:
	if not is_finite(p_dt) or p_dt < 0.0:
		return _refuse("invalid_dt", "dt must be finite and nonnegative")
	if p_samples.size() > _configured_slots.size():
		return _refuse("invalid_samples", "too many raw samples")
	# Validate every supplied frame on an isolated router before mutating this
	# race's retained frames. This keeps deliberate refusals atomic.
	for key: Variant in p_samples:
		if not key is int or not _configured_slots.has(key):
			return _refuse("invalid_slot", "sample does not name a configured seat")
		var device := device_for_slot(key)
		if device == null:
			return _refuse("empty_slot", "configured seat no longer has its original owner")
		if not p_samples[key] is Dictionary:
			return _refuse("invalid_frame", "raw sample must be a dictionary")
		var check_code := _frame_validator.set_raw(device, p_samples[key])
		if check_code != InputRouter.Refusal.NONE:
			return _refuse("invalid_frame", InputRouter.refusal_name(check_code))
	for slot in _configured_slots:
		if _lifecycle.is_slot_unavailable(slot) or _lifecycle.is_slot_ai(slot) or _lifecycle.is_slot_retired(slot):
			continue
		var frame: Dictionary = p_samples.get(slot, InputRouter.neutral_frame())
		if _lifecycle.is_paused():
			frame = InputRouter.neutral_frame()
		elif _fresh_neutral_slots.has(slot):
			if p_samples.has(slot) and _is_neutral_frame(frame, _router.preset_for(device_for_slot(slot)).deadzone):
				_fresh_neutral_slots.erase(slot)
			frame = InputRouter.neutral_frame()
		var code := _router.set_raw(device_for_slot(slot), frame)
		if code != InputRouter.Refusal.NONE:
			return _refuse("invalid_frame", InputRouter.refusal_name(code))
	return _finish_tick(p_dt)


func _is_neutral_frame(p_frame: Dictionary, p_deadzone: float) -> bool:
	return (
		absf(float(p_frame["steer"])) <= p_deadzone
		and float(p_frame["throttle"]) <= SessionLifecycle.NEUTRAL_PEDAL_THRESHOLD
		and float(p_frame["brake"]) <= SessionLifecycle.NEUTRAL_PEDAL_THRESHOLD
		and not bool(p_frame["handbrake"])
		and int(p_frame["buttons"]) == 0
		and (p_frame["keys"] as Array).is_empty()
	)


## Production OS sample for the exact configured fingerprints. A missing or
## fingerprint-mismatched gamepad is refused, never mapped to another slot.
## No InputMap or menu binding is changed. Buttons come from the device preset;
## axes follow ControllerMap's existing single-seat radial convention.
func sample_os_tick(p_dt: float) -> Dictionary:
	if not is_finite(p_dt) or p_dt < 0.0:
		return _refuse("invalid_dt", "dt must be finite and nonnegative")
	var samples: Dictionary = {}
	for slot in _configured_slots:
		if _lifecycle.is_slot_unavailable(slot) or _lifecycle.is_slot_ai(slot) or _lifecycle.is_slot_retired(slot):
			continue
		var device := device_for_slot(slot)
		if device == null:
			return _refuse("empty_slot", "configured seat no longer has its original owner")
		if device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD:
			if not Input.get_connected_joypads().has(device.index):
				return _refuse("device_unavailable", "configured gamepad is not connected")
			if String(Input.get_joy_guid(device.index)) != device.guid:
				return _refuse("fingerprint_mismatch", "configured gamepad GUID changed")
		samples[slot] = _os_frame(device)
	return sample_tick(p_dt, samples)


## Report loss of a configured seat's device through SessionLifecycle. The
## router drops its retained frame and lifecycle pauses a live attempt.
func device_disconnected(p_slot: int) -> Dictionary:
	var device := device_for_slot(p_slot)
	if device == null:
		return _refuse("invalid_slot", "slot is not configured")
	var result: Dictionary = _router.detach_device(device).duplicate(true)
	if bool(result.get("ok", false)) and _lifecycle.is_paused():
		_require_neutral_input()
	return result


## Restore only the recorded fingerprint. The next sample must be neutral.
func device_reconnected(p_slot: int) -> Dictionary:
	var device := device_for_slot(p_slot)
	if device == null:
		return _refuse("invalid_slot", "slot is not configured")
	var result: Dictionary = _router.reconnect(device).duplicate(true)
	if bool(result.get("ok", false)):
		if _replacement_slot == p_slot:
			cancel_device_replacement()
		_fresh_neutral_slots[p_slot] = true
	return result


## Begin one explicit pairing selection for a disconnected human seat. The
## caller owns authorization UI; this gate owns identity, pause and liveness.
func begin_device_replacement(p_slot: int) -> Dictionary:
	if _replacement_slot != -1:
		return _refuse("selection_pending", "cancel the current replacement selection first")
	if not _configured_slots.has(p_slot) or _lifecycle.participant_for_slot(p_slot).is_empty():
		return _refuse("invalid_slot", "replacement requires a bound configured seat")
	if _lifecycle.is_slot_retired(p_slot) or _lifecycle.is_slot_ai(p_slot):
		return _refuse("seat_unavailable", "live, retired and AI seats cannot be claimed")
	if not _lifecycle.is_slot_unavailable(p_slot):
		return _refuse("seat_available", "only a disconnected seat can be replaced")
	if not _lifecycle.is_attempt_live() or not _lifecycle.is_paused():
		return _refuse("not_paused", "replacement requires a live paused attempt")
	_replacement_slot = p_slot
	_replacement_held.clear()
	_seed_replacement_buttons()
	return _replacement_ok("selected", "P%d selected. Press A on the replacement controller after releasing it." % (p_slot + 1))


func cancel_device_replacement() -> void:
	_replacement_slot = -1
	_replacement_held.clear()


func pending_replacement_slot() -> int:
	return _replacement_slot


## Routing indices can be reused after hot-plug. The prior fingerprint
## is still reserved for reconnect, and only its selected seat can be replaced.
func can_offer_replacement(p_device: PlayerRoster.Device) -> bool:
	if _replacement_slot == -1 or p_device == null or not p_device.is_valid():
		return false
	if p_device.kind != PlayerRoster.Device.DeviceKind.GAMEPAD:
		return false
	var slot := _roster.slot_index_for_device(p_device)
	return slot == -1 or (slot == _replacement_slot and not _roster.device_at(slot).matches(p_device))


## Claim only on a fresh A edge. A controller connected after selection
## first has to release A to avoid treating a held button as consent.
func offer_replacement_button(p_device: PlayerRoster.Device, p_button: int, pressed: bool) -> Dictionary:
	if p_button != JOY_BUTTON_A or not can_offer_replacement(p_device):
		return _refuse("device_unowned", "press A on an unowned connected controller")
	if not _lifecycle.is_attempt_live() or not _lifecycle.is_paused():
		cancel_device_replacement()
		return _refuse("selection_stale", "replacement requires a live paused attempt")
	var slot := _replacement_slot
	if not _lifecycle.is_slot_unavailable(slot) or _lifecycle.is_slot_retired(slot) or _lifecycle.is_slot_ai(slot):
		cancel_device_replacement()
		return _refuse("selection_stale", "the selected seat is no longer disconnected")
	var key := _replacement_fingerprint(p_device)
	var was_held := bool(_replacement_held.get(key, true))
	_replacement_held[key] = pressed
	if not pressed or was_held:
		return _replacement_ok("waiting", "Release A, then press it to claim this seat.")
	var result := _router.replace_device(slot, p_device)
	if not bool(result.get("ok", false)):
		return result
	# Rebuild every validation identity after a slot's routing key or GUID changes.
	_frame_validator = InputRouter.new(PlayerRoster.new())
	for configured in _configured_slots:
		var owner := device_for_slot(configured)
		if owner != null:
			_frame_validator.attach_device(owner)
	_fresh_neutral_slots[slot] = true
	cancel_device_replacement()
	return result


func _replacement_fingerprint(device: PlayerRoster.Device) -> String:
	return device.id() + ":" + device.guid


func _seed_replacement_buttons() -> void:
	for index: int in Input.get_connected_joypads():
		var device := PlayerRoster.Device.gamepad(index, Input.get_joy_guid(index), Input.get_joy_name(index))
		if can_offer_replacement(device):
			_replacement_held[_replacement_fingerprint(device)] = Input.is_joy_button_pressed(index, JOY_BUTTON_A)


func _replacement_ok(p_code: String, p_message: String) -> Dictionary:
	return {"ok": true, "code": p_code, "message": p_message, "slot": _replacement_slot}


## Explicit OS focus notifications, forwarded to the existing lifecycle.
func focus_lost() -> Dictionary:
	_require_neutral_input()
	return _lifecycle.on_focus_lost()


func focus_gained() -> Dictionary:
	return _lifecycle.on_focus_gained()


func request_pause(p_slot: int = PlayerRoster.NO_HOST) -> Dictionary:
	var result := _lifecycle.request_pause(p_slot)
	if bool(result.get("ok", false)):
		_require_neutral_input()
	return result


func request_resume() -> Dictionary:
	return _lifecycle.request_resume()


func start_attempt() -> Dictionary:
	var starting_again := _lifecycle.attempt_sequence() > 0
	var result := _lifecycle.start_attempt()
	if starting_again and bool(result.get("ok", false)):
		_require_neutral_input()
	return result


## Cancel every seat's reset hold in progress, without the fresh-neutral rule.
## The race calls this on ticks where a reset cannot apply (the countdown), so
## a hold carried through GO starts timing at GO, as in a solo race.
func cancel_reset_holds() -> void:
	for slot in _configured_slots:
		(_reset_gates[slot] as ResetHoldGate).clear_lifecycle_state()


func _require_neutral_input() -> void:
	for slot in _configured_slots:
		_fresh_neutral_slots[slot] = true
	cancel_reset_holds()


func _finish_tick(p_dt: float) -> Dictionary:
	var tick: Dictionary = _router.tick(p_dt)
	var paused := _lifecycle.is_paused()
	if paused:
		_require_neutral_input()
	var records: Array[Dictionary] = []
	var by_slot: Dictionary = {}
	for record: Variant in tick["commands"]:
		by_slot[int(record["slot"])] = record
	for slot in _configured_slots:
		var record: Dictionary = by_slot.get(slot, {})
		var authorized := not paused and not _fresh_neutral_slots.has(slot) and by_slot.has(slot)
		var command: DriverCommand = record["command"].copy() if authorized else DriverCommand.create()
		var reason := String(_lifecycle.input_decision(slot)["reason"])
		if reason == "allowed" and _fresh_neutral_slots.has(slot):
			reason = "neutral_required"
		if reason != "allowed":
			authorized = false
		# Auto-accelerate is this slot's own assist. It applies only to an
		# authorized command, so pause, focus loss and the fresh-neutral rule
		# still hold every seat at neutral input.
		var slot_settings := _roster.slot_settings(slot)
		if authorized and slot_settings != null and slot_settings.auto_accelerate:
			command = OneSlotControls.with_auto_accelerate(command)
		# An unauthorized seat feeds the gate a neutral command, so its hold
		# progress restarts and it cannot fire.
		var reset_fired := (_reset_gates[slot] as ResetHoldGate).sample(command if authorized else DriverCommand.create(), p_dt)
		records.append({
			"slot": slot,
			"command": command,
			"authorized": authorized,
			"reason": reason,
			"rear_view": authorized and _router.is_rear_view_held(slot),
			"reset": authorized and reset_fired,
		})
	return {
		"schema": SCHEMA, "ok": true, "tick": int(tick["tick"]),
		"commands": records, "events": tick["events"],
	}


func _os_frame(p_device: PlayerRoster.Device) -> Dictionary:
	var frame := InputRouter.neutral_frame()
	var preset := _router.preset_for(p_device)
	if preset == null:
		return frame
	if p_device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD:
		var keys: Array[int] = []
		for action: Variant in preset.bindings:
			for key: Variant in preset.bindings[action]:
				if Input.is_physical_key_pressed(int(key)) and not keys.has(int(key)):
					keys.append(int(key))
		frame["keys"] = keys
	else:
		var buttons := 0
		for action: Variant in preset.bindings:
			for button: Variant in preset.bindings[action]:
				if Input.is_joy_button_pressed(p_device.index, int(button)):
					buttons |= 1 << int(button)
		frame["buttons"] = buttons
		frame["steer"] = _bounded_axis(Input.get_joy_axis(p_device.index, JOY_AXIS_LEFT_X), -1.0)
		frame["throttle"] = _bounded_axis(Input.get_joy_axis(p_device.index, JOY_AXIS_TRIGGER_RIGHT), 0.0)
		frame["brake"] = _bounded_axis(Input.get_joy_axis(p_device.index, JOY_AXIS_TRIGGER_LEFT), 0.0)
	return frame


static func _bounded_axis(value: float, minimum: float) -> float:
	return clampf(value, minimum, 1.0) if is_finite(value) else 0.0


static func _device_from(p_data: Dictionary) -> PlayerRoster.Device:
	if String(p_data["device_kind"]) == "keyboard":
		return PlayerRoster.Device.keyboard()
	return PlayerRoster.Device.gamepad(
		int(p_data["device_index"]), String(p_data["device_guid"]), String(p_data["device_name"])
	)


func _refuse(p_code: String, p_message: String) -> Dictionary:
	return {"schema": SCHEMA, "ok": false, "code": p_code, "message": p_message, "commands": [], "events": []}


static func _fail(p_result: Result, p_code: String, p_message: String) -> Result:
	p_result.code = p_code
	p_result.message = p_message
	return p_result
