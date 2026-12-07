class_name InputRouter
extends RefCounted
## Synthetic multi-device router above PlayerRoster and SessionLifecycle.
##
## The caller owns device discovery and calls `connect()` / `disconnect()`.
## `set_raw()` replaces one device's complete synthetic frame; `tick(dt)` routes
## that frame to its owning slot through OneSlotControls. No Godot Input, scene,
## physics or clock state is read here, making the same frame replayable.
##
## `tick()` returns `{tick, commands, events}`. Commands are owned by slots and
## remain available for this tick and the next; `consume(slot)` marks one read.
## At age two they expire. Lifecycle events are a drain-on-read queue. This is
## deliberately not a global input singleton.
##
## Unclaimed A/Enter presses emit `join_request` once per press but NEVER join.
## The lobby must call `accept_join(device, slot)`; during a live attempt this
## refuses `LOBBY_ONLY` without changing ownership or held input. A claim is a
## fresh roster join, reset to neutral, and clears the request. A pending
## request lasts only until the lobby decides it or the next tick: any
## `accept_join()` outcome for that device, accepted or refused, removes it,
## and each tick starts with no pending request. Each device has at most one.
## Explicit leave, reassignment and replacement go through
## SessionLifecycle/PlayerRoster.
##
## Presets are per routing device id and validated before any roster, controls
## or frame mutation. A rejected remap is atomic. The deadzone is also copied
## to PlayerRoster's persistent ControlPreference; sensitivity remains in the
## router preset. Reassignment keeps the preset with the device and slot
## settings with the slot. See docs/evidence/wave2-j29-20261203.md for J37/J52.
## A slot's digital steering ramp comes from its settings' steering smoothing,
## so a replacement device inherits the slot's smoothing with its own preset.

const COMMAND_TICKS := 2
const JOIN_BUTTON := JOY_BUTTON_A
const JOIN_KEY := KEY_ENTER

enum Refusal {
	NONE,
	NO_ROSTER,
	NO_LIFECYCLE,
	UNKNOWN_DEVICE,
	INVALID_DEVICE,
	DEVICE_EXISTS,
	FINGERPRINT_MISMATCH,
	INVALID_FRAME,
	INVALID_PRESET,
	INVALID_SLOT,
	LOBBY_ONLY,
	ROSTER_FULL,
	SLOT_OCCUPIED,
	NO_COMMAND,
	INVALID_SETTINGS,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.NO_ROSTER: "no_roster",
	Refusal.NO_LIFECYCLE: "no_lifecycle",
	Refusal.UNKNOWN_DEVICE: "unknown_device",
	Refusal.INVALID_DEVICE: "invalid_device",
	Refusal.DEVICE_EXISTS: "device_exists",
	Refusal.FINGERPRINT_MISMATCH: "fingerprint_mismatch",
	Refusal.INVALID_FRAME: "invalid_frame",
	Refusal.INVALID_PRESET: "invalid_preset",
	Refusal.INVALID_SLOT: "invalid_slot",
	Refusal.LOBBY_ONLY: "lobby_only",
	Refusal.ROSTER_FULL: "roster_full",
	Refusal.SLOT_OCCUPIED: "slot_occupied",
	Refusal.NO_COMMAND: "no_command",
	Refusal.INVALID_SETTINGS: "invalid_settings",
}

## Complete neutral frame. Axes: stick x, RT/LT. Buttons is a bit set using
## Godot JOY_BUTTON_* values. Keyboard `keys` is an array of Key codes; this
## avoids a 64-bit bit-mask limit for Godot's large keyboard key constants.
static func neutral_frame() -> Dictionary:
	return {"steer": 0.0, "throttle": 0.0, "brake": 0.0, "handbrake": false, "buttons": 0, "keys": []}


static func refusal_name(p_code: int) -> String:
	return String(REFUSAL_NAMES.get(p_code, "unknown"))


var _roster: PlayerRoster
var _lifecycle: SessionLifecycle
var _devices: Dictionary = {} # id -> Device copy
var _frames: Dictionary = {} # id -> complete raw frame
var _presets: Dictionary = {} # id -> BindingPreset copy
var _join_held: Dictionary = {}
var _actions_previous: Dictionary = {}
## Device ids with an undecided join request from the latest tick.
var _join_requests: Array[String] = []
var _controls: Array[OneSlotControls] = []
var _commands: Dictionary = {} # slot -> {tick, command}
var _tick := 0
var _events: Array[Dictionary] = []
var _consumed := 0
var _expired := 0


func _init(p_roster: PlayerRoster, p_lifecycle: SessionLifecycle = null) -> void:
	if p_roster == null:
		return
	_roster = p_roster
	_lifecycle = p_lifecycle if p_lifecycle != null else SessionLifecycle.new(p_roster)
	for index in range(PlayerRoster.MAX_PLAYERS):
		_controls.append(OneSlotControls.new())


func roster() -> PlayerRoster:
	return _roster


func lifecycle() -> SessionLifecycle:
	return _lifecycle


func is_attempt_live() -> bool:
	return _lifecycle != null and _lifecycle.is_attempt_live()


func controls_for(p_slot: int) -> OneSlotControls:
	if not _valid_slot(p_slot):
		return null
	return _controls[p_slot]


func known_devices() -> Array[PlayerRoster.Device]:
	var devices: Array[PlayerRoster.Device] = []
	var ids := _devices.keys()
	ids.sort()
	for id in ids:
		devices.append((_devices[id] as PlayerRoster.Device).copy())
	return devices


## Attach a synthetic device with a complete neutral frame and default preset.
## A reused index with a different GUID is refused before any mutation.
func attach_device(p_device: PlayerRoster.Device) -> int:
	if p_device == null or not p_device.is_valid():
		return Refusal.INVALID_DEVICE
	var id := p_device.id()
	if _devices.has(id):
		return Refusal.DEVICE_EXISTS
	return _connect_with_preset(p_device, BindingPreset.for_device(p_device.kind))


## Connect with a caller-supplied preset. Validation failure changes nothing.
func connect_with_preset(p_device: PlayerRoster.Device, p_preset: BindingPreset) -> int:
	if p_device == null or not p_device.is_valid():
		return Refusal.INVALID_DEVICE
	if p_preset == null or p_preset.device_kind != p_device.kind:
		return Refusal.INVALID_PRESET
	return _connect_with_preset(p_device, p_preset)


func _connect_with_preset(p_device: PlayerRoster.Device, p_preset: BindingPreset) -> int:
	var id := p_device.id()
	if _devices.has(id):
		return Refusal.DEVICE_EXISTS
	var slot := _roster.slot_index_for_device(p_device)
	if slot != -1:
		return Refusal.FINGERPRINT_MISMATCH
	_devices[id] = p_device.copy()
	_frames[id] = neutral_frame()
	_presets[id] = p_preset.copy()
	_join_held[id] = false
	_actions_previous[id] = {}
	_apply_tuning(p_device, p_preset)
	return Refusal.NONE


## Detach an owned device through the lifecycle, retaining roster ownership
## and requiring an explicit reconnect/replacement. The synthetic frame clears.
func detach_device(p_device: PlayerRoster.Device) -> Dictionary:
	if p_device == null or not p_device.is_valid() or not _devices.has(p_device.id()):
		return _failure(Refusal.UNKNOWN_DEVICE, "device is not connected")
	var owner := _roster.device_at(_roster.slot_index_for_device(p_device))
	if owner == null or not owner.matches(p_device):
		return _failure(Refusal.FINGERPRINT_MISMATCH, "connected device fingerprint differs from owner")
	var result: Dictionary = _lifecycle.on_device_disconnected(p_device).duplicate(true)
	if result["ok"]:
		_clear_frame(p_device)
		_emit("device_disconnected", p_device, int(result["slot"]))
	return result


func reconnect(p_device: PlayerRoster.Device) -> Dictionary:
	if p_device == null or not _devices.has(p_device.id()):
		return _failure(Refusal.UNKNOWN_DEVICE, "device is not connected")
	var result: Dictionary = _lifecycle.on_device_reconnected(p_device).duplicate(true)
	if result["ok"]:
		_clear_frame(p_device)
		_emit("device_reconnected", p_device, int(result["slot"]))
	return result


## Explicitly replace a slot's device, including a controller reusing its
## routing index with a different GUID. SessionLifecycle enforces pause during
## a live attempt, preserves slot settings and requires fresh neutral input.
## The new device starts with its kind's default preset; the old device can no
## longer submit frames. A refused lifecycle replacement changes nothing.
func replace_device(p_slot: int, p_device: PlayerRoster.Device) -> Dictionary:
	if p_device == null or not p_device.is_valid():
		return _failure(Refusal.INVALID_DEVICE, "replacement device is invalid")
	if not _valid_slot(p_slot):
		return _failure(Refusal.INVALID_SLOT, "replacement slot is invalid")
	var previous := _roster.device_at(p_slot)
	if previous == null:
		return _failure(Refusal.INVALID_SLOT, "replacement slot is empty")
	if _devices.has(p_device.id()) and not (_devices[p_device.id()] as PlayerRoster.Device).matches(previous):
		return _failure(Refusal.DEVICE_EXISTS, "replacement routing key belongs to another connected device")
	var result: Dictionary = _lifecycle.replace_device(p_slot, p_device).duplicate(true)
	if not result["ok"]:
		return result
	_devices.erase(previous.id())
	_frames.erase(previous.id())
	_presets.erase(previous.id())
	_join_held.erase(previous.id())
	_actions_previous.erase(previous.id())
	_devices[p_device.id()] = p_device.copy()
	_frames[p_device.id()] = neutral_frame()
	_presets[p_device.id()] = BindingPreset.for_device(p_device.kind)
	_join_held[p_device.id()] = false
	_actions_previous[p_device.id()] = {}
	_configure_slot(p_slot, p_device)
	_emit("device_replaced", p_device, p_slot)
	return result


## Replace one complete frame. Missing fields, unknown fields, nonfinite axes,
## nonboolean handbrake or out-of-range axes refuse atomically. A disconnected
## device cannot submit input. All keyboard actions use the `keys` bit set.
func set_raw(p_device: PlayerRoster.Device, p_frame: Dictionary) -> int:
	if p_device == null or not p_device.is_valid() or not _devices.has(p_device.id()):
		return Refusal.UNKNOWN_DEVICE
	if not (_devices[p_device.id() as String] as PlayerRoster.Device).matches(p_device):
		return Refusal.FINGERPRINT_MISMATCH
	if _lifecycle.is_slot_unavailable(_roster.slot_index_for_device(p_device)):
		return Refusal.INVALID_FRAME
	if not _valid_frame(p_device, p_frame):
		return Refusal.INVALID_FRAME
	_frames[p_device.id()] = p_frame.duplicate()
	return Refusal.NONE


## Replace a device preset and update its controls/preference atomically.
## Built-in or custom bindings are accepted only when complete and conflict
## free. The device need not own a slot yet.
func set_preset(p_device: PlayerRoster.Device, p_preset: BindingPreset) -> int:
	if p_device == null or not _devices.has(p_device.id()):
		return Refusal.UNKNOWN_DEVICE
	if not (_devices[p_device.id() as String] as PlayerRoster.Device).matches(p_device):
		return Refusal.FINGERPRINT_MISMATCH
	if p_preset == null or p_preset.device_kind != p_device.kind:
		return Refusal.INVALID_PRESET
	# Validate again because BindingPreset fields are public mutable values.
	if BindingPreset.from_bindings(
		p_preset.device_kind, p_preset.bindings, p_preset.deadzone, p_preset.sensitivity
	) == null:
		return Refusal.INVALID_PRESET
	var slot := _roster.slot_index_for_device(p_device)
	if slot != -1:
		var preference := _roster.preference_for(p_device)
		preference.deadzone = p_preset.deadzone
		if _roster.set_preference(p_device, preference) != PlayerRoster.Refusal.NONE:
			return Refusal.FINGERPRINT_MISMATCH
		if not _controls[slot].configure(p_preset.deadzone, p_preset.sensitivity, _digital_ramp_for_slot(slot)):
			return Refusal.INVALID_PRESET
	_presets[p_device.id()] = p_preset.copy()
	return Refusal.NONE


## Store validated settings for an occupied slot and apply its steering
## smoothing to that slot's controls at once. Other slots are untouched. A
## refusal changes nothing. This is the one path that keeps the stored settings
## and the slot's normalizer in step; calling `PlayerRoster.set_slot_settings()`
## directly leaves the ramp stale until the next join or preset change.
func set_slot_settings(p_slot: int, p_settings: PlayerRoster.SlotSettings) -> int:
	if not _valid_slot(p_slot) or _roster.device_at(p_slot) == null:
		return Refusal.INVALID_SLOT
	if _roster.set_slot_settings(p_slot, p_settings) != PlayerRoster.Refusal.NONE:
		return Refusal.INVALID_SETTINGS
	var device := _roster.device_at(p_slot)
	if _presets.has(device.id()):
		_configure_slot(p_slot, device)
	return Refusal.NONE


func preset_for(p_device: PlayerRoster.Device) -> BindingPreset:
	if p_device == null or not _devices.has(p_device.id()):
		return null
	return (_presets[p_device.id()] as BindingPreset).copy()


## Explicitly claim an unowned device in the lobby. This is the only join path.
## During a live attempt the entire operation is refused; a join request remains
## only a request. The caller may choose a free slot or the lowest free slot.
func accept_join(p_device: PlayerRoster.Device, p_slot: int = PlayerRoster.SLOT_ANY) -> int:
	if p_device == null or not _devices.has(p_device.id()):
		return Refusal.UNKNOWN_DEVICE
	if not (_devices[p_device.id() as String] as PlayerRoster.Device).matches(p_device):
		return Refusal.FINGERPRINT_MISMATCH
	if _lifecycle.is_attempt_live():
		return Refusal.LOBBY_ONLY
	# The lobby has now decided this device's request, so a refusal below
	# must not leave it pending.
	_join_requests.erase(p_device.id())
	if p_slot != PlayerRoster.SLOT_ANY and not _valid_slot(p_slot):
		return Refusal.INVALID_SLOT
	var slot := _roster.slot_index_for_device(p_device)
	if slot != -1:
		return Refusal.SLOT_OCCUPIED
	var code: int = _roster.join(p_device, p_slot)
	if code == PlayerRoster.Refusal.ROSTER_FULL:
		return Refusal.ROSTER_FULL
	if code == PlayerRoster.Refusal.SLOT_OCCUPIED:
		return Refusal.SLOT_OCCUPIED
	if code != PlayerRoster.Refusal.NONE:
		return Refusal.FINGERPRINT_MISMATCH
	slot = _roster.slot_index_for_device(p_device)
	_controls[slot].clear_lifecycle_state()
	_configure_slot(slot, p_device)
	_clear_frame(p_device)
	_emit("joined", p_device, slot)
	return Refusal.NONE


## Sample every owned human slot once. Returns immutable-per-tick command
## copies; expired commands are removed before new samples. Join edges are
## sampled independently and cannot drive a car. Invalid dt refuses everything.
func tick(p_dt: float) -> Dictionary:
	if not is_finite(p_dt) or p_dt < 0.0:
		return {"ok": false, "code": Refusal.INVALID_FRAME, "tick": _tick, "commands": [], "events": []}
	_tick += 1
	# Requests are per-press notifications for this tick's caller. One the
	# caller did not accept is refused or ignored, never retained.
	_join_requests.clear()
	var produced: Array[Dictionary] = []
	for key in _commands.keys():
		if _tick - int(_commands[key]["tick"]) >= COMMAND_TICKS:
			_commands.erase(key)
			_expired += 1
	for id in _devices.keys():
		_sample_join(_devices[id] as PlayerRoster.Device)
	for slot in range(PlayerRoster.MAX_PLAYERS):
		var device := _roster.device_at(slot)
		if device == null:
			continue
		if _roster.slot_index_for_device(device) != slot:
			continue
		var raw := _raw_for(device, _frames.get(device.id(), neutral_frame()))
		_sample_actions(device, slot, raw)
		var gate := _lifecycle.input_decision(slot)
		if not bool(gate["allowed"]) and String(gate["reason"]) != "neutral_required":
			continue
		var result: Dictionary = _lifecycle.sample_input(
			slot, _controls[slot], raw["steer"], raw["throttle"], raw["brake"],
			raw["handbrake"], raw["reset"], p_dt, raw["left"], raw["right"]
		)
		if not result["ok"] or result["command"] == null:
			continue
		_commands[slot] = {"tick": _tick, "command": result["command"], "consumed": false}
		produced.append(_command_record(slot))
	return {"ok": true, "tick": _tick, "commands": produced, "events": drain_events()}


func pending_commands() -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	for slot in _commands.keys():
		records.append(_command_record(int(slot)))
	records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["slot"] < b["slot"])
	return records


func is_rear_view_held(p_slot: int) -> bool:
	var device := _roster.device_at(p_slot)
	if device == null:
		return false
	return bool(_actions_previous.get(device.id(), {}).get("rear_view", false))


## Mark a command consumed. Returns false for no command, an expired command,
## an already-consumed command or an invalid slot; never extends its lifetime.
func consume(p_slot: int) -> bool:
	if not _commands.has(p_slot):
		return false
	if bool(_commands[p_slot]["consumed"]):
		return false
	_commands[p_slot]["consumed"] = true
	_consumed += 1
	return true


## Drain lifecycle/router events, oldest first. Clearing the queue is part of
## the read, so repeated reads cannot replay a join or disconnect notification.
func drain_events() -> Array[Dictionary]:
	var events := _events.duplicate(true)
	_events.clear()
	return events


func telemetry() -> Dictionary:
	return {
		"tick": _tick, "devices": _devices.size(), "pending_commands": _commands.size(),
		"pending_events": _events.size(), "join_requests": _join_requests.size(),
		"consumed": _consumed, "expired": _expired,
	}


# --- Internals -------------------------------------------------------------

func _configure_slot(p_slot: int, p_device: PlayerRoster.Device) -> void:
	var preset := _presets[p_device.id()] as BindingPreset
	_controls[p_slot].configure(preset.deadzone, preset.sensitivity, _digital_ramp_for_slot(p_slot))


## The slot's steering smoothing decides its digital ramp; a free slot keeps
## the default. Slot settings, not the device preset, own this value.
func _digital_ramp_for_slot(p_slot: int) -> float:
	var settings := _roster.slot_settings(p_slot)
	if settings == null:
		return OneSlotControls.DEFAULT_DIGITAL_RAMP_PER_SECOND
	return OneSlotControls.digital_ramp_for_smoothing(settings.steering_smoothing)


func _apply_tuning(p_device: PlayerRoster.Device, p_preset: BindingPreset) -> void:
	var slot := _roster.slot_index_for_device(p_device)
	if slot == -1:
		return
	var preference := _roster.preference_for(p_device)
	if preference == null:
		preference = PlayerRoster.ControlPreference.new()
	preference.deadzone = p_preset.deadzone
	# connect only reaches here after all refusal checks; this known valid
	# preference cannot fail for a matching device.
	_roster.set_preference(p_device, preference)


func _sample_join(p_device: PlayerRoster.Device) -> void:
	var preset := _presets[p_device.id()] as BindingPreset
	var held := _join_pressed(p_device, preset)
	var previously := bool(_join_held.get(p_device.id(), false))
	_join_held[p_device.id()] = held
	if not held or previously or _lifecycle.is_attempt_live() or _roster.slot_index_for_device(p_device) != -1:
		return
	if not _join_requests.has(p_device.id()):
		_join_requests.append(p_device.id())
	_emit("join_request", p_device, _roster.slot_index_for_device(p_device))


func _join_pressed(p_device: PlayerRoster.Device, p_preset: BindingPreset) -> bool:
	var frame: Dictionary = _frames[p_device.id()]
	if p_device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD:
		return JOIN_KEY in (frame["keys"] as Array)
	return (int(frame["buttons"]) & (1 << JOIN_BUTTON)) != 0


func _raw_for(p_device: PlayerRoster.Device, p_frame: Dictionary) -> Dictionary:
	var preset := _presets[p_device.id()] as BindingPreset
	var pressed: Array[String] = []
	if p_device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD:
		for action in preset.bindings:
			for key in preset.bindings[action]:
				if int(key) in (p_frame["keys"] as Array):
					pressed.append(action)
	else:
		for action in preset.bindings:
			for button in preset.bindings[action]:
				if (int(p_frame["buttons"]) & (1 << int(button))) != 0:
					pressed.append(action)
	var left := pressed.has("steer_left")
	var right := pressed.has("steer_right")
	var handbrake := pressed.has("handbrake") or (p_device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD and bool(p_frame["handbrake"]))
	return {
		"steer": float(p_frame["steer"]),
		"throttle": maxf(float(p_frame["throttle"]), float(pressed.has("throttle"))),
		"brake": maxf(float(p_frame["brake"]), float(pressed.has("brake"))),
		"handbrake": handbrake,
		"reset": pressed.has("reset"),
		"left": left,
		"right": right,
		"camera": pressed.has("camera"),
		"rear_view": pressed.has("rear_view"),
		"pause": pressed.has("pause"),
	}


func _sample_actions(p_device: PlayerRoster.Device, p_slot: int, p_raw: Dictionary) -> void:
	var previous: Dictionary = _actions_previous.get(p_device.id(), {})
	var current: Dictionary = {}
	for action in ["camera", "rear_view", "pause"]:
		var pressed := bool(p_raw[action])
		current[action] = pressed
		if pressed and not bool(previous.get(action, false)):
			if action == "pause" and not _lifecycle.is_paused():
				_lifecycle.request_pause(p_slot)
				_emit("pause_requested", p_device, p_slot)
			else:
				_emit(action, p_device, p_slot)
	_actions_previous[p_device.id()] = current


func _command_record(p_slot: int) -> Dictionary:
	var entry: Dictionary = _commands[p_slot]
	return {
		"slot": p_slot, "tick": int(entry["tick"]), "age": _tick - int(entry["tick"]),
		"consumed": bool(entry["consumed"]), "command": (entry["command"] as DriverCommand).copy(),
	}


func _emit(p_kind: String, p_device: PlayerRoster.Device, p_slot: int) -> void:
	_events.append({"kind": p_kind, "device": p_device.id(), "slot": p_slot, "tick": _tick})


func _clear_frame(p_device: PlayerRoster.Device) -> void:
	_frames[p_device.id()] = neutral_frame()
	_join_held[p_device.id()] = false


func _valid_slot(p_slot: int) -> bool:
	return _roster != null and _roster.is_slot_index_valid(p_slot)


func _valid_frame(p_device: PlayerRoster.Device, p_frame: Dictionary) -> bool:
	var expected := ["steer", "throttle", "brake", "handbrake", "buttons", "keys"]
	if p_frame.size() != expected.size():
		return false
	for key in expected:
		if not p_frame.has(key):
			return false
	for axis in ["steer", "throttle", "brake"]:
		var value: Variant = p_frame[axis]
		if not value is float and not value is int:
			return false
		if not is_finite(float(value)):
			return false
	if absf(float(p_frame["steer"])) > 1.0 or float(p_frame["throttle"]) < 0.0 or float(p_frame["throttle"]) > 1.0 or float(p_frame["brake"]) < 0.0 or float(p_frame["brake"]) > 1.0:
		return false
	if not p_frame["handbrake"] is bool:
		return false
	var buttons: Variant = p_frame["buttons"]
	if not buttons is int and not buttons is float:
		return false
	if not is_finite(float(buttons)) or float(buttons) != floorf(float(buttons)) or int(buttons) < 0:
		return false
	var keys: Variant = p_frame["keys"]
	if not keys is Array:
		return false
	var used: Dictionary = {}
	for key in keys:
		if not key is int and not key is float:
			return false
		if not is_finite(float(key)) or float(key) != floorf(float(key)) or int(key) < 0 or used.has(int(key)):
			return false
		used[int(key)] = true
	return true


func _failure(p_code: int, p_error: String) -> Dictionary:
	return {"ok": false, "code": p_code, "code_name": refusal_name(p_code), "error": p_error, "slot": -1, "device": ""}
