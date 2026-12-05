extends SceneTree
## ci-timeout: 240
## Focused regression for the DriveLab keyboard input lifecycle seam.
##
## Reproduces the bounded bug where `DriveLab._notification()` called
## `_keyboard_controls.clear_lifecycle_state()` on EVERY notification instead
## of only on focus loss, so the ordinary NOTIFICATION_PROCESS /
## NOTIFICATION_PHYSICS_PROCESS notifications delivered on each frame reset
## the `OneSlotControls` digital-steering ramp to zero and armed the reset
## fresh-press suppression, which kills a continuous one-second R hold.
## It also checks that an auto-repeat event cannot restore a reset key cleared
## by focus loss and cause an unintended reset.
##
## The cases drive a real `scenes/laboratory/drive_lab.tscn` instance in
## keyboard mode through real scene-tree physics frames, so the lab receives
## the ordinary notifications on every tick. Focus loss is delivered through
## the same `NOTIFICATION_WM_WINDOW_FOCUS_OUT` the engine propagates on window
## focus loss (headless runs cannot create a genuine OS focus transition).
##
## Run headless from an isolated project copy:
##   godot --headless --path <copy> --script res://tests/handling/drive_lab_input_lifecycle.gd
##
## Exit code 0 = every check passed, 1 = at least one check failed.

const DriveLabScript := preload("res://src/laboratory/drive_lab.gd")
const DRIVE_LAB_SCENE_PATH := "res://scenes/laboratory/drive_lab.tscn"
const SETTLE_FRAMES := 10
const DT := 1.0 / 60.0
## Ticks of digital steering at the default 4.0/s ramp to reach full lock.
const RAMP_FULL_LOCK_TICKS := 15

var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _key_event(keycode: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = pressed
	return event


func _check(condition: bool, label: String, detail := "") -> void:
	if condition:
		print("PASS %s %s" % [label, detail])
	else:
		failures.append(label)
		print("FAIL %s %s" % [label, detail])


## Let the tree run `count` real physics frames with the lab's automatic tick
## enabled, so every frame delivers the ordinary process/physics notifications
## through `_notification()` before `_physics_process()` samples the keys.
func _run_ticks(lab, count: int) -> void:
	var start_frames := Engine.get_physics_frames()
	lab.set_auto_tick(true)
	var guard := 0
	var limit := count * 4 + 120
	while Engine.get_physics_frames() - start_frames < count and guard < limit:
		await physics_frame
		guard += 1
	lab.set_auto_tick(false)
	print("RUN_TICKS frames=%d physics_callbacks_total=%d guard=%d" % [
		Engine.get_physics_frames() - start_frames,
		lab.physics_callbacks, guard])


func _run() -> void:
	var packed: PackedScene = load(DRIVE_LAB_SCENE_PATH)
	_check(packed != null, "scene.load")
	if packed == null:
		_finish()
		return
	var lab = packed.instantiate()
	root.add_child(lab)
	for _index in range(SETTLE_FRAMES):
		await physics_frame
	lab.set_auto_tick(false)
	_check(not lab.failed, "lab.setup_not_failed", lab.failure_reason)
	if lab.failed:
		_finish()
		return
	lab.command_mode = DriveLabScript.CommandMode.KEYBOARD
	lab.start()

	# --- Case 1: ordinary notifications must not reset the digital ramp ---
	# Throttle is held too: steering only turns a moving car, so this also
	# proves the ramped steer value reaches the committed command.
	lab._unhandled_input(_key_event(Key.KEY_W, true))
	lab._unhandled_input(_key_event(Key.KEY_D, true))
	var callbacks_before: int = lab.physics_callbacks
	await _run_ticks(lab, 30)
	_check(lab.physics_callbacks - callbacks_before >= 30,
		"steer.ordinary_physics_notifications_occurred",
		"delta=%d" % (lab.physics_callbacks - callbacks_before))
	var ramp: float = lab._keyboard_controls._digital_steer
	_check(ramp > 0.99, "steer.digital_ramp_reaches_full_lock_after_30_ticks",
		"ramp=%s expected>0.99 (one clear-free tick gives 4/60=0.0667)" % ramp)
	_check(lab.state.heading_rad != 0.0 and lab.state.speed_m_s() > 0.0,
		"steer.ramped_steer_turned_the_moving_car",
		"heading=%s speed=%s" % [lab.state.heading_rad, lab.state.speed_m_s()])
	lab._unhandled_input(_key_event(Key.KEY_D, false))
	lab._unhandled_input(_key_event(Key.KEY_W, false))

	# --- Case 2: a continuous R hold fires exactly once after one second ---
	var resets_before: int = lab.reset_count
	lab._unhandled_input(_key_event(DriveLabScript.KEY_RESET, true))
	await _run_ticks(lab, 120)
	_check(lab.reset_count - resets_before == 1,
		"reset.continuous_hold_fires_once",
		"delta=%d expected=1 over 120 ticks" % (lab.reset_count - resets_before))
	lab._unhandled_input(_key_event(DriveLabScript.KEY_RESET, false))

	# --- Case 3: focus loss still clears keys, rear view and the reset gate,
	# and a fresh R press works after refocus ---
	lab._unhandled_input(_key_event(Key.KEY_W, true))
	lab._unhandled_input(_key_event(Key.KEY_SHIFT, true))
	_check(bool(lab._keys.get(Key.KEY_W, false)) and bool(lab._keys.get(Key.KEY_SHIFT, false)),
		"focus.keys_registered_before_loss")
	_check(lab.is_rear_view_held(), "focus.rear_view_held_before_loss")
	root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_check(lab._keys.is_empty(), "focus.keys_cleared_on_focus_loss")
	_check(not lab.is_rear_view_held(), "focus.rear_view_released_on_focus_loss")
	lab._unhandled_input(_key_event(Key.KEY_W, true))
	lab._unhandled_input(_key_event(Key.KEY_SHIFT, true))
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(lab._keys.is_empty() and not lab.is_rear_view_held(),
		"focus.application_focus_loss_clears_keys_and_rear_view")
	var resets_focus: int = lab.reset_count
	lab._unhandled_input(_key_event(DriveLabScript.KEY_RESET, true))
	await _run_ticks(lab, 30)
	root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	await _run_ticks(lab, 2)
	var repeat := _key_event(DriveLabScript.KEY_RESET, true)
	repeat.echo = true
	lab._unhandled_input(repeat)
	_check(not bool(lab._keys.get(DriveLabScript.KEY_RESET, false)),
		"focus.repeat_does_not_restore_cleared_key")
	await _run_ticks(lab, 90)
	_check(lab.reset_count == resets_focus,
		"focus.reset_does_not_fire_after_focus_loss_clears_keys",
		"delta=%d expected=0" % (lab.reset_count - resets_focus))
	lab._unhandled_input(_key_event(DriveLabScript.KEY_RESET, false))
	await _run_ticks(lab, 5)
	lab._unhandled_input(_key_event(DriveLabScript.KEY_RESET, true))
	await _run_ticks(lab, 70)
	_check(lab.reset_count - resets_focus == 1,
		"focus.fresh_press_after_release_fires_once",
		"delta=%d expected=1" % (lab.reset_count - resets_focus))
	lab._unhandled_input(_key_event(DriveLabScript.KEY_RESET, false))
	lab._unhandled_input(_key_event(Key.KEY_W, false))
	lab._unhandled_input(_key_event(Key.KEY_SHIFT, false))

	# --- Case 4: the explicit reset path still clears keyboard-controls state ---
	lab._unhandled_input(_key_event(Key.KEY_D, true))
	await _run_ticks(lab, 10)
	var ramp_before_reset: float = lab._keyboard_controls._digital_steer
	_check(ramp_before_reset > 0.5, "reset.path.ramp_active_before_explicit_reset",
		"ramp=%s" % ramp_before_reset)
	_check(lab.reset_to_authored_start(), "reset.explicit.accepted")
	_check(lab._keyboard_controls._digital_steer == 0.0,
		"reset.explicit.clears_controls_ramp",
		"ramp=%s" % lab._keyboard_controls._digital_steer)
	_check(lab._keys.is_empty(), "reset.explicit.clears_keys")
	lab._unhandled_input(_key_event(Key.KEY_D, false))

	# --- Case 5: scripted mode still ignores GUI input ---
	lab.command_mode = DriveLabScript.CommandMode.SCRIPTED
	var resets_scripted: int = lab.reset_count
	lab._unhandled_input(_key_event(DriveLabScript.KEY_RESET, true))
	await _run_ticks(lab, 70)
	_check(lab.reset_count == resets_scripted, "scripted.no_gui_reset",
		"delta=%d expected=0" % (lab.reset_count - resets_scripted))

	if is_instance_valid(lab):
		lab.queue_free()
	for _index in range(8):
		await physics_frame
	_finish()


func _finish() -> void:
	print("LIFECYCLE_SUMMARY failures=%d checks_done" % failures.size())
	if failures.is_empty():
		print("LIFECYCLE_RESULT PASS")
	else:
		print("LIFECYCLE_RESULT FAIL: %s" % str(failures))
	quit(0 if failures.is_empty() else 1)
