extends Node
## Exercise the same device polling used during countdown and racing, with
## two keyboard clusters and two gamepads held simultaneously.

var _failures := 0


func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: ", label)
		_failures += 1


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)


func _button(device: int, id: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = id
	event.pressed = down
	Input.parse_input_event(event)


func _axis(device: int, id: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = id
	event.axis_value = value
	Input.parse_input_event(event)


func run(_args: PackedStringArray) -> int:
	var arrows := LocalInput.new(LocalInput.ARROWS)
	var wasd := LocalInput.new(LocalInput.WASD)
	var first := LocalInput.new(2)
	var second := LocalInput.new(5)
	var c := CarBody.Controls.new()
	for key: Key in [KEY_LEFT, KEY_UP, KEY_L, KEY_D, KEY_SPACE, KEY_Q]:
		_key(key, true)
	_button(2, JOY_BUTTON_A, true)
	_button(2, JOY_BUTTON_RIGHT_SHOULDER, true)
	_axis(2, JOY_AXIS_LEFT_X, -0.5)
	_axis(2, JOY_AXIS_TRIGGER_RIGHT, 0.8)
	_axis(5, JOY_AXIS_LEFT_X, 0.1)
	_button(5, JOY_BUTTON_DPAD_RIGHT, true)
	_button(5, JOY_BUTTON_X, true)
	_button(5, JOY_BUTTON_B, true)
	Input.flush_buffered_events()
	arrows.read(c)
	_check(c.steer == -1 and c.throttle == 1 and c.boost and not c.handbrake and not c.shift_down,
		"arrow cluster only")
	wasd.read(c)
	_check(c.steer == 1 and c.throttle == 0 and not c.boost and c.handbrake and c.shift_down,
		"WASD cluster only")
	first.read(c)
	_check(c.steer < 0 and c.steer > -0.5 and c.analog and c.throttle > 0.7 and c.throttle < 0.81
		and c.boost and c.shift_up and c.brake == 0 and not c.handbrake, "first stick, trigger and buttons")
	second.read(c)
	_check(c.steer == 1 and not c.analog and c.throttle == 0 and c.brake == 1
		and not c.boost and not c.shift_up and c.handbrake, "second pad deadzone, D-pad, brake and drift")
	first.read(c)
	_check(not c.shift_up, "one shift per press")
	for key: Key in [KEY_LEFT, KEY_UP, KEY_L, KEY_D, KEY_SPACE, KEY_Q]:
		_key(key, false)
	_button(2, JOY_BUTTON_A, false)
	_button(2, JOY_BUTTON_RIGHT_SHOULDER, false)
	_axis(2, JOY_AXIS_LEFT_X, 0.0)
	_axis(2, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(5, JOY_AXIS_LEFT_X, 0.0)
	_button(5, JOY_BUTTON_DPAD_RIGHT, false)
	_button(5, JOY_BUTTON_X, false)
	_button(5, JOY_BUTTON_B, false)
	Input.flush_buffered_events()
	for reader: LocalInput in [arrows, wasd, first, second]:
		reader.read(c)
		_check(c.steer == 0 and c.throttle == 0 and c.brake == 0 and not c.boost and not c.handbrake,
			"released controls")
	return _failures
