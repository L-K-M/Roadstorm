class_name SoloRaceBindings
extends RefCounted
## A solo RaceWorld's bindings, from the profile's control presets (M3.1).
##
## The keyboard preset becomes RaceWorld's race_* InputMap actions; racing
## again on the results screen uses the reset keys, as a local host's does,
## and G shows or hides the Time Attack ghost. Pad buttons of the solo pad map
## through the controller preset to ControllerMap's action names; Back always
## asks to leave. A profile without presets gives exactly the design defaults
## (docs/GAME_DESIGN.md:9), the bindings RaceWorld hard-coded before.
## Deadzone and sensitivity stay those of ControllerMap and OneSlotControls in
## a solo race, as before; only the local lobby applies a preset's.

const ControlPresetsScript := preload("res://src/input/control_presets.gd")

const GHOST_KEY := KEY_G
## RaceWorld keyboard action -> preset action.
const KEY_ACTIONS := {
	"race_left": "steer_left", "race_right": "steer_right",
	"race_throttle": "throttle", "race_brake": "brake",
	"race_handbrake": "handbrake", "race_pause": "pause",
	"race_reset": "reset", "race_camera": "camera", "race_rear_view": "rear_view",
	"race_rematch": "reset",
}
## Preset pad action -> ControllerMap action name.
const PAD_ACTIONS := {
	"handbrake": ControllerMap.ACTION_HANDBRAKE,
	"camera": ControllerMap.ACTION_CAMERA,
	"reset": ControllerMap.ACTION_RESET,
	"rear_view": ControllerMap.ACTION_REAR_VIEW,
	"pause": ControllerMap.ACTION_PAUSE,
}

var keyboard: BindingPreset = BindingPreset.keyboard_default()
var gamepad: BindingPreset = BindingPreset.gamepad_default()
## Empty, or why a stored preset was refused. MainMenu refuses to start the
## race then, naming it; RaceWorld's own setup refusal is the backstop.
var error := ""


## The bindings for a solo race from `profile`. The controller preset is the
## one for the pad connected as `pad_device`, if any (a tools-written preset
## for that exact controller wins), else the profile's controller preset.
static func for_race(profile: Variant, pad_device: int) -> SoloRaceBindings:
	var pad: PlayerRoster.Device = null
	if Input.get_connected_joypads().has(pad_device):
		pad = PlayerRoster.Device.gamepad(pad_device, Input.get_joy_guid(pad_device), Input.get_joy_name(pad_device))
	return from_profile(profile, pad)


static func from_profile(profile: Variant, pad: PlayerRoster.Device = null) -> SoloRaceBindings:
	var result := SoloRaceBindings.new()
	var keys := ControlPresetsScript.for_kind(profile, PlayerRoster.Device.DeviceKind.KEYBOARD)
	var buttons: ControlPresetsScript.Lookup
	if pad != null and pad.is_valid():
		buttons = ControlPresetsScript.for_device(profile, pad)
	else:
		buttons = ControlPresetsScript.for_kind(profile, PlayerRoster.Device.DeviceKind.GAMEPAD)
	if keys.ok:
		result.keyboard = keys.preset
	else:
		result.error = keys.message
	if buttons.ok:
		result.gamepad = buttons.preset
	elif result.error.is_empty():
		result.error = buttons.message
	return result


## Replace the events of RaceWorld's keyboard actions with this preset's
## physical keys. InputMap is process-wide, so earlier races' keys go.
func apply_to_input_map() -> void:
	var events := {"race_toggle_ghost": [GHOST_KEY]}
	for race_action: String in KEY_ACTIONS:
		events[race_action] = keyboard.bindings[KEY_ACTIONS[race_action]]
	for race_action: String in events:
		if not InputMap.has_action(race_action):
			InputMap.add_action(race_action)
		InputMap.action_erase_events(race_action)
		for code: Variant in events[race_action]:
			var event := InputEventKey.new()
			event.physical_keycode = int(code)
			InputMap.action_add_event(race_action, event)


## ControllerMap's action for a solo pad button, or "" when it is unbound.
func action_for_button(button: int) -> String:
	if button == ControllerMap.JOY_BUTTON_BACK:
		return ControllerMap.ACTION_MENU
	for action: String in PAD_ACTIONS:
		if gamepad.is_bound(action, button):
			return String(PAD_ACTIONS[action])
	return ""


## The held level of a ControllerMap action after `button` changed: pressed,
## or another button bound to the same action is still held on `device`.
func button_level(race_action: String, button: int, pressed: bool, device: int) -> bool:
	if pressed:
		return true
	for action: String in PAD_ACTIONS:
		if PAD_ACTIONS[action] != race_action:
			continue
		for code: Variant in gamepad.bindings[action]:
			if int(code) != button and Input.is_joy_button_pressed(device, int(code)):
				return true
	return false


## The preset whose bindings prompts name for the given device kind.
func preset_for(gamepad_prompts: bool) -> BindingPreset:
	return gamepad if gamepad_prompts else keyboard
