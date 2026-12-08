class_name ControllerMap
extends RefCounted
## Pure mapping for the single local RaceWorld controller slot.
##
## Raw Godot axes are accepted only in [-1, 1], triggers in [0, 1]. Values
## outside those ranges or nonfinite values are refused rather than clamped.
## Steering uses a radial 0.15 deadzone and preserves the stick vector's
## direction: outside the circle, the vector is rescaled to reach the unit
## circle. Left stick Y and right stick X/Y are intentionally unused.
##
## Buttons follow Godot's standard Xbox-style layout and the design defaults
## (docs/GAME_DESIGN.md:9, BindingPreset.gamepad_default()): A (south)
## handbrake, X (west) camera, Y (north) reset, RB rear view and Start (Menu)
## pause. Back (View) asks to leave. On the results screen a fresh Y press
## races again. While RaceWorld's abandon confirm or pause menu is open, A
## accepts the focused choice instead. This helper has no Input, device or
## global state. `action_for_button()` is the default map; RaceWorld maps a
## pad's buttons through the profile's controller preset (SoloRaceBindings).

const DEADZONE := 0.15
const JOY_BUTTON_A := 0
const JOY_BUTTON_X := 2
const JOY_BUTTON_Y := 3
const JOY_BUTTON_START := 6
const JOY_BUTTON_BACK := 4
const JOY_BUTTON_RIGHT_SHOULDER := 10
const ACTION_HANDBRAKE := "race_handbrake"
const ACTION_PAUSE := "race_pause"
const ACTION_MENU := "race_menu"
const ACTION_RESET := "race_reset"
const ACTION_CAMERA := "race_camera"
const ACTION_REAR_VIEW := "race_rear_view"


## Return the RaceWorld action name for a button, or "" when the button is
## unknown. No InputMap lookup or mutation occurs here.
static func action_for_button(button: int) -> String:
	match button:
		JOY_BUTTON_A: return ACTION_HANDBRAKE
		JOY_BUTTON_START: return ACTION_PAUSE
		JOY_BUTTON_BACK: return ACTION_MENU
		JOY_BUTTON_Y: return ACTION_RESET
		JOY_BUTTON_X: return ACTION_CAMERA
		JOY_BUTTON_RIGHT_SHOULDER: return ACTION_REAR_VIEW
	return ""


## Map one already-routed device sample to a fresh command. `device` must be
## the known local slot (0); handbrake is the A held level. Unknown devices,
## nonfinite values and out-of-range axes return null atomically.
static func command_for_raw(
	device: int,
	left_x: float,
	left_y: float,
	right_trigger: float,
	left_trigger: float,
	handbrake: bool
) -> DriverCommand:
	if device != 0:
		return null
	if not _in_range(left_x, -1.0, 1.0) or not _in_range(left_y, -1.0, 1.0):
		return null
	if not _in_range(right_trigger, 0.0, 1.0) or not _in_range(left_trigger, 0.0, 1.0):
		return null
	return DriverCommand.create(_radial_steer(left_x, left_y), right_trigger, left_trigger, float(handbrake))


static func _radial_steer(x: float, y: float) -> float:
	var length := Vector2(x, y).length()
	if length <= DEADZONE:
		return 0.0
	return clampf(x * ((length - DEADZONE) / (1.0 - DEADZONE)) / length, -1.0, 1.0)


static func _in_range(value: float, low: float, high: float) -> bool:
	return not is_nan(value) and not is_inf(value) and value >= low and value <= high
