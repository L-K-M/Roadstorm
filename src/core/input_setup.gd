class_name InputSetup
extends RefCounted
## Registers the game's input actions with keyboard and gamepad defaults.
## Keyboard: arrows or WASD, Space drift, Q/E gears, C camera, Esc pause.
## Gamepad: left stick or d-pad steers, RT accelerate, A boost, LT/X brake,
## B drift, LB/RB gears, Y camera, Start pause.

const STICK_DEADZONE := 0.16
const TRIGGER_DEADZONE := 0.08


static func register() -> void:
	_action("accelerate", [KEY_UP, KEY_W], [], [[JOY_AXIS_TRIGGER_RIGHT, 1.0]], TRIGGER_DEADZONE)
	_action("brake", [KEY_DOWN, KEY_S], [JOY_BUTTON_X], [[JOY_AXIS_TRIGGER_LEFT, 1.0]], TRIGGER_DEADZONE)
	_action("steer_left", [KEY_LEFT, KEY_A], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]], STICK_DEADZONE)
	_action("steer_right", [KEY_RIGHT, KEY_D], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]], STICK_DEADZONE)
	_action("use_item", [KEY_R, KEY_X], [JOY_BUTTON_RIGHT_STICK], [], 0.5)
	_action("item_auto", [], [JOY_BUTTON_LEFT_SHOULDER], [], 0.5)
	_action("boost", [KEY_F, KEY_Z], [JOY_BUTTON_A], [], 0.5)
	_action("handbrake", [KEY_SPACE], [JOY_BUTTON_B], [], 0.5)
	_action("gear_up", [KEY_E, KEY_SHIFT], [JOY_BUTTON_RIGHT_SHOULDER], [], 0.5)
	_action("gear_down", [KEY_Q, KEY_CTRL], [JOY_BUTTON_LEFT_SHOULDER], [], 0.5)
	_action("camera", [KEY_C], [JOY_BUTTON_Y], [], 0.5)
	_action("pause", [KEY_ESCAPE, KEY_P], [JOY_BUTTON_START], [], 0.5)
	# Menu navigation additions on top of Godot's ui_* defaults.
	_add_keys("ui_accept", [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE])
	_add_buttons("ui_accept", [JOY_BUTTON_A, JOY_BUTTON_START])
	_add_keys("ui_cancel", [KEY_ESCAPE, KEY_BACKSPACE])
	_add_buttons("ui_cancel", [JOY_BUTTON_B])
	_add_keys("ui_left", [KEY_A])
	_add_keys("ui_right", [KEY_D])
	_add_keys("ui_up", [KEY_W])
	_add_keys("ui_down", [KEY_S])


static func _action(name: String, keys: Array, buttons: Array, axes: Array, deadzone: float) -> void:
	if InputMap.has_action(name):
		InputMap.erase_action(name)
	InputMap.add_action(name, deadzone)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(name, e)
	for b in buttons:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.device = -1
		InputMap.action_add_event(name, e)
	for a in axes:
		var e := InputEventJoypadMotion.new()
		e.axis = a[0]
		e.axis_value = a[1]
		e.device = -1
		InputMap.action_add_event(name, e)


static func _add_keys(name: String, keys: Array) -> void:
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		if not _has(name, e):
			InputMap.action_add_event(name, e)


static func _add_buttons(name: String, buttons: Array) -> void:
	for b in buttons:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.device = -1
		if not _has(name, e):
			InputMap.action_add_event(name, e)


static func _has(name: String, e: InputEvent) -> bool:
	for ev in InputMap.action_get_events(name):
		if ev.is_match(e, true):
			return true
	return false


## Reads the player's driving controls. Analog when a stick or trigger is
## past its deadzone, otherwise digital (the car ramps digital steering).
static func read_controls(c: CarBody.Controls) -> void:
	c.clear()
	var left := Input.get_action_strength("steer_left")
	var right := Input.get_action_strength("steer_right")
	var analog_steer := false
	for d in Input.get_connected_joypads():
		var x := Input.get_joy_axis(d, JOY_AXIS_LEFT_X)
		if absf(x) > STICK_DEADZONE:
			analog_steer = true
			# Re-map past the deadzone with a gentle curve for fine control.
			var m := (absf(x) - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)
			c.steer = signf(x) * pow(clampf(m, 0.0, 1.0), 1.5)
			break
	if not analog_steer:
		c.steer = right - left
	c.analog = analog_steer
	c.throttle = Input.get_action_strength("accelerate")
	c.brake = Input.get_action_strength("brake")
	c.boost = Input.is_action_pressed("boost")
	c.handbrake = Input.is_action_pressed("handbrake")
	c.shift_up = Input.is_action_just_pressed("gear_up")
	c.shift_down = Input.is_action_just_pressed("gear_down")
