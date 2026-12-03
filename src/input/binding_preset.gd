class_name BindingPreset
extends RefCounted
## Validated per-device input bindings (M3.1).
##
## A preset belongs to one device kind, never to a player slot. Keyboard
## defaults are WASD + Space/C/R/Shift/Escape; gamepad defaults are left stick,
## RT/LT, south handbrake, west camera, north reset, right shoulder rear view
## and Menu pause (docs/GAME_DESIGN.md:9). The router also recognizes Back as
## a join request in the lobby. A preset is immutable by convention and copied
## at every public boundary.
##
## `from_bindings()` returns null for unknown actions, actions of the wrong
## device kind, or a binding already used by another action. The whole preset
## is refused atomically. Sensitivity is applied by OneSlotControls, which also
## owns the deadzone; the roster retains the deadzone as its persisted value.

const SCHEMA := "roadstorm.binding_preset.v1"
const DEFAULT_DEADZONE := 0.15
const DEFAULT_SENSITIVITY := 1.0
const MIN_SENSITIVITY := 0.1
const MAX_SENSITIVITY := 3.0

const KEYBOARD_ACTIONS: Array[String] = [
	"steer_left", "steer_right", "throttle", "brake", "handbrake",
	"camera", "reset", "rear_view", "pause",
]
const GAMEPAD_ACTIONS: Array[String] = [
	"handbrake", "camera", "reset", "rear_view", "pause",
]
const ALL_ACTIONS: Array[String] = [
	"steer_left", "steer_right", "throttle", "brake", "handbrake",
	"camera", "reset", "rear_view", "pause",
]

var device_kind := PlayerRoster.Device.DeviceKind.KEYBOARD
var bindings: Dictionary = {}
var deadzone := DEFAULT_DEADZONE
var sensitivity := DEFAULT_SENSITIVITY

## Default keyboard bindings. WASD and arrows share the same actions, so both
## sets drive the single keyboard slot. Arrow aliases are not separate players.
static func keyboard_default() -> BindingPreset:
	return from_bindings(PlayerRoster.Device.DeviceKind.KEYBOARD, {
		"steer_left": [KEY_A, KEY_LEFT],
		"steer_right": [KEY_D, KEY_RIGHT],
		"throttle": [KEY_W, KEY_UP],
		"brake": [KEY_S, KEY_DOWN],
		"handbrake": [KEY_SPACE],
		"camera": [KEY_C],
		"reset": [KEY_R],
		"rear_view": [KEY_SHIFT],
		"pause": [KEY_ESCAPE],
	}, DEFAULT_DEADZONE, DEFAULT_SENSITIVITY)


## Godot standard Xbox layout: X=2 north, Y=3 west, A=0 south, B=1 east,
## R1=10 right shoulder, Start=6 Menu. Stick and triggers are router raw axes.
static func gamepad_default() -> BindingPreset:
	return from_bindings(PlayerRoster.Device.DeviceKind.GAMEPAD, {
		"handbrake": [JOY_BUTTON_A],
		"camera": [JOY_BUTTON_Y],
		"reset": [JOY_BUTTON_X],
		"rear_view": [JOY_BUTTON_RIGHT_SHOULDER],
		"pause": [JOY_BUTTON_START],
	}, DEFAULT_DEADZONE, DEFAULT_SENSITIVITY)


static func for_device(p_kind: PlayerRoster.Device.DeviceKind) -> BindingPreset:
	return keyboard_default() if p_kind == PlayerRoster.Device.DeviceKind.KEYBOARD else gamepad_default()


## Build a complete preset or return null. `p_bindings` maps every action for
## this kind to a nonempty array of integer key/button codes. Duplicate codes
## across actions and invalid deadzone/sensitivity refuse the entire request.
static func from_bindings(
	p_kind: PlayerRoster.Device.DeviceKind,
	p_bindings: Dictionary,
	p_deadzone: float = DEFAULT_DEADZONE,
	p_sensitivity: float = DEFAULT_SENSITIVITY
) -> BindingPreset:
	if p_kind not in [PlayerRoster.Device.DeviceKind.KEYBOARD, PlayerRoster.Device.DeviceKind.GAMEPAD]:
		return null
	if not _finite(p_deadzone) or p_deadzone < 0.0 or p_deadzone >= 1.0:
		return null
	if not _finite(p_sensitivity) or p_sensitivity < MIN_SENSITIVITY or p_sensitivity > MAX_SENSITIVITY:
		return null
	var expected: Array[String] = KEYBOARD_ACTIONS if p_kind == PlayerRoster.Device.DeviceKind.KEYBOARD else GAMEPAD_ACTIONS
	if p_bindings.size() != expected.size():
		return null
	var clean: Dictionary = {}
	var used: Dictionary = {}
	for action in expected:
		if not p_bindings.has(action):
			return null
		var codes: Variant = p_bindings[action]
		if not codes is Array or codes.is_empty():
			return null
		var action_codes: Array[int] = []
		for code in codes:
			if not code is int and not code is float:
				return null
			if not _finite(float(code)) or float(code) != floorf(float(code)):
				return null
			var integer := int(code)
			if integer < 0 or used.has(integer):
				return null
			used[integer] = action
			action_codes.append(integer)
		clean[action] = action_codes
	var preset := BindingPreset.new()
	preset.device_kind = p_kind
	preset.bindings = clean
	preset.deadzone = p_deadzone
	preset.sensitivity = p_sensitivity
	return preset


func copy() -> BindingPreset:
	var preset := BindingPreset.new()
	preset.device_kind = device_kind
	for action in bindings:
		preset.bindings[action] = (bindings[action] as Array).duplicate()
	preset.deadzone = deadzone
	preset.sensitivity = sensitivity
	return preset


func is_bound(p_action: String, p_code: int) -> bool:
	return bindings.has(p_action) and p_code in bindings[p_action]


func to_dictionary() -> Dictionary:
	var records: Dictionary = {}
	for action in bindings:
		records[action] = (bindings[action] as Array).duplicate()
	return {
		"schema": SCHEMA,
		"device_kind": "keyboard" if device_kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad",
		"bindings": records,
		"deadzone": deadzone,
		"sensitivity": sensitivity,
	}


static func _finite(p_value: float) -> bool:
	return not is_nan(p_value) and not is_inf(p_value)
