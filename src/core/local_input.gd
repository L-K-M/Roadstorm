class_name LocalInput
extends RefCounted
## Read hardware directly. InputMap actions combine all attached devices.

const ARROWS := -1
const WASD := -2

var device: int
var _up := false
var _down := false


func _init(device_id: int) -> void:
	device = device_id


func read(c: CarBody.Controls) -> void:
	c.clear()
	c.analog = false
	var up: bool
	var down: bool
	if device < 0:
		var left := device == WASD
		c.throttle = float(Input.is_physical_key_pressed(KEY_W if left else KEY_UP))
		c.brake = float(Input.is_physical_key_pressed(KEY_S if left else KEY_DOWN))
		c.steer = float(Input.is_physical_key_pressed(KEY_D if left else KEY_RIGHT)) \
			- float(Input.is_physical_key_pressed(KEY_A if left else KEY_LEFT))
		c.handbrake = Input.is_physical_key_pressed(KEY_SPACE if left else KEY_K)
		c.boost = Input.is_physical_key_pressed(KEY_F if left else KEY_L)
		up = Input.is_physical_key_pressed(KEY_E if left else KEY_O)
		down = Input.is_physical_key_pressed(KEY_Q if left else KEY_U)
	else:
		var x := Input.get_joy_axis(device, JOY_AXIS_LEFT_X)
		if absf(x) > InputSetup.STICK_DEADZONE:
			c.analog = true
			c.steer = InputSetup.stick_curve(x)
		else:
			c.steer = float(_pressed(JOY_BUTTON_DPAD_RIGHT)) - float(_pressed(JOY_BUTTON_DPAD_LEFT))
		c.throttle = _trigger(JOY_AXIS_TRIGGER_RIGHT)
		c.brake = 1.0 if _pressed(JOY_BUTTON_X) else _trigger(JOY_AXIS_TRIGGER_LEFT)
		c.handbrake = _pressed(JOY_BUTTON_B)
		c.boost = _pressed(JOY_BUTTON_A)
		up = _pressed(JOY_BUTTON_RIGHT_SHOULDER)
		down = _pressed(JOY_BUTTON_LEFT_SHOULDER)
	c.shift_up = up and not _up
	c.shift_down = down and not _down
	_up = up
	_down = down


func _pressed(button: JoyButton) -> bool:
	return Input.is_joy_button_pressed(device, button)


func _trigger(axis: JoyAxis) -> float:
	var strength := Input.get_joy_axis(device, axis)
	return clampf(inverse_lerp(InputSetup.TRIGGER_DEADZONE, 1.0, strength), 0.0, 1.0)
