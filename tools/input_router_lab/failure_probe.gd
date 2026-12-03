extends SceneTree
## Deliberate semantic failure: a real conflict-free custom preset is replaced
## by a conflicting public-field mutation. The router must refuse it. This probe
## intentionally asserts the opposite so --expect-failure observes nonzero.

func _initialize() -> void:
	var router := InputRouter.new(PlayerRoster.new())
	var keyboard := PlayerRoster.Device.keyboard()
	if router.attach_device(keyboard) != InputRouter.Refusal.NONE:
		quit(2)
	var bindings := BindingPreset.keyboard_default().bindings.duplicate(true)
	bindings["throttle"] = [KEY_T]
	var preset := BindingPreset.from_bindings(PlayerRoster.Device.DeviceKind.KEYBOARD, bindings)
	preset.bindings["throttle"] = [KEY_A] # steer_left already owns A
	var refused: bool = router.set_preset(keyboard, preset) == InputRouter.Refusal.INVALID_PRESET
	print("INPUT_ROUTER_EXPECTED_FAILURE conflict_refused=", refused)
	quit(1 if refused else 0)
