class_name BindingLabels
extends RefCounted
## The one source of key, button and action names for prompts and the
## Controls panel (docs/GAME_DESIGN.md:9 and :240: prompts follow the active
## device and the remapped bindings).
##
## Keyboard presets store physical key positions. A key label names what the
## active layout prints on that key when a desktop display server can say so,
## and the physical (US) name otherwise. The UI font has a small ASCII glyph
## inventory (tools/font_lab), so a layout label outside it falls back to the
## physical name as well. Escape is "Esc", as the race prompts have always
## shown it. Pad buttons use Godot's standard Xbox-style names.

const UNBOUND := "Unbound"
const ESCAPE_LABEL := "Esc"
## Display servers whose keyboard layout query is meaningful.
const LAYOUT_DISPLAY_SERVERS: Array[String] = ["macos", "windows", "x11", "wayland"]
## Characters a key label may use, a subset of the UI font's inventory.
const LABEL_CHARACTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 "

const ACTION_NAMES := {
	"steer_left": "Steer Left",
	"steer_right": "Steer Right",
	"throttle": "Accelerate",
	"brake": "Brake / Reverse",
	"handbrake": "Handbrake",
	"camera": "Camera",
	"reset": "Reset (hold)",
	"rear_view": "Look Behind (hold)",
	"pause": "Pause",
}

const BUTTON_NAMES := {
	JOY_BUTTON_A: "A",
	JOY_BUTTON_B: "B",
	JOY_BUTTON_X: "X",
	JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Back",
	JOY_BUTTON_GUIDE: "Guide",
	JOY_BUTTON_START: "Start",
	JOY_BUTTON_LEFT_STICK: "LS",
	JOY_BUTTON_RIGHT_STICK: "RS",
	JOY_BUTTON_LEFT_SHOULDER: "LB",
	JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-pad Up",
	JOY_BUTTON_DPAD_DOWN: "D-pad Down",
	JOY_BUTTON_DPAD_LEFT: "D-pad Left",
	JOY_BUTTON_DPAD_RIGHT: "D-pad Right",
}


static func key_label(code: int) -> String:
	if code == KEY_ESCAPE:
		return ESCAPE_LABEL
	var text := ""
	if DisplayServer.get_name().to_lower() in LAYOUT_DISPLAY_SERVERS:
		var mapped := DisplayServer.keyboard_get_label_from_physical(code)
		if mapped != KEY_NONE:
			text = OS.get_keycode_string(mapped)
	if text.is_empty() or not _printable(text):
		text = OS.get_keycode_string(code)
	return text if not text.is_empty() and _printable(text) else "Key %d" % code


static func button_label(button: int) -> String:
	return String(BUTTON_NAMES.get(button, "Button %d" % button))


static func code_label(kind: PlayerRoster.Device.DeviceKind, code: int) -> String:
	return key_label(code) if kind == PlayerRoster.Device.DeviceKind.KEYBOARD else button_label(code)


static func action_name(action: String) -> String:
	return String(ACTION_NAMES.get(action, action.capitalize()))


## The label of one binding of `action`, by position (0 is the primary).
## UNBOUND when the preset has no such binding.
static func binding_label(preset: BindingPreset, action: String, index := 0) -> String:
	if preset == null or not preset.bindings.has(action):
		return UNBOUND
	var codes: Array = preset.bindings[action]
	if index < 0 or index >= codes.size():
		return UNBOUND
	return code_label(preset.device_kind, int(codes[index]))


## Every binding of `action`, joined; UNBOUND when there is none.
static func binding_labels(preset: BindingPreset, action: String, separator: String) -> String:
	if preset == null or not preset.bindings.has(action) or (preset.bindings[action] as Array).is_empty():
		return UNBOUND
	var labels: Array[String] = []
	for code: Variant in preset.bindings[action]:
		labels.append(code_label(preset.device_kind, int(code)))
	return separator.join(labels)


## The " (<binding>)" suffix of a race flow control for `preset`'s device:
## "pause" and "reset" name the first binding of that action; "leave" is
## Back on a pad and the pause binding on a keyboard; "leave_racing" is Back
## on a pad and nothing on a keyboard, whose pause key pauses instead. Empty
## without a preset.
static func flow_hint(kind: String, preset: BindingPreset) -> String:
	if preset == null:
		return ""
	var gamepad := preset.device_kind == PlayerRoster.Device.DeviceKind.GAMEPAD
	if kind in ["leave", "leave_racing"] and gamepad:
		return " (%s)" % button_label(JOY_BUTTON_BACK)
	if kind == "leave_racing":
		return ""
	return " (%s)" % binding_label(preset, "reset" if kind == "reset" else "pause")


static func _printable(text: String) -> bool:
	for index in text.length():
		if not LABEL_CHARACTERS.contains(text[index]):
			return false
	return true
