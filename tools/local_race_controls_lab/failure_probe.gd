extends SceneTree
## Deliberate red probe: proves the lab detects a wrong sparse-seat route.
func _initialize() -> void:
	var keyboard := PlayerRoster.Device.keyboard()
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run",
		"course_revision": "r1", "host_slot": 0, "stock_loaners": true, "career_rewards": false,
		"players": [{
			"slot": 0, "device_id": "keyboard", "device_kind": "keyboard",
			"device_index": 0, "device_guid": "", "device_name": "Keyboard",
			"car_id": "car.sparrow", "car_revision": "r1", "ready": true,
			"settings": {"stability_assist": "standard", "auto_accelerate": false,
				"steering_smoothing": 0.0, "camera_mode": "chase", "fov_deg": 75.0, "hud_scale": 1.0},
			"binding_preset": BindingPreset.keyboard_default().to_dictionary(),
			"control_preference": {"mapping_id": "keyboard_wasd", "deadzone": 0.15},
		}],
	})
	assert(checked.ok)
	var controls := LocalRaceControls.from_config(checked.config).controls
	var frame := InputRouter.neutral_frame()
	frame["keys"] = [KEY_W]
	var records: Array = controls.sample_tick(1.0 / 60.0, {0: frame})["commands"]
	assert(records.size() == 1 and records[0]["slot"] == 0)
	if records[0]["command"].throttle != 0.0:
		printerr("LOCAL_RACE_CONTROLS_INTENTIONAL_FAILURE wrong sparse-slot expectation")
		quit(1)
		return
	quit(0)
