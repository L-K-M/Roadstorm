extends Node
## Drives the player car through the input actions (the path a keyboard or
## gamepad takes), not the AI: holds accelerate, then steers each way, and
## checks that the car gets going and turns the way it is steered.


func run(_args: PackedStringArray) -> int:
	Game.session = {"mode": "time_trial", "track": "palm_bay", "car": "tempest", "livery": 0,
		"manual": false, "laps": 3, "difficulty": 1, "opponents": 0, "skip_intro": true}
	var world := RaceWorld.new()
	world.set_physics_process(false)
	world.set_process(false)
	add_child(world)
	var failures := 0
	# Countdown, then 8 s of throttle.
	Input.action_press("accelerate")
	for i in 60 * 3 + 60 * 8:
		world.step_simulation()
	var b := world.player.body
	var kmh := b.forward_speed * 3.6
	print("after 8 s of throttle: %.0f km/h, %.0f m along the road" % [kmh, b.hit.s])
	if kmh < 150.0:
		print("FAIL: the car should be well over 150 km/h")
		failures += 1
	for dir in [-1.0, 1.0]:
		var action := "steer_left" if dir < 0.0 else "steer_right"
		var h0 := b.heading
		Input.action_press(action)
		for i in 30:
			world.step_simulation()
		Input.action_release(action)
		var turned := wrapf(b.heading - h0, -PI, PI)
		print("%s for 0.5 s: heading change %.1f deg" % [action, rad_to_deg(turned)])
		# Heading grows clockwise (right) in this game's convention.
		if signf(turned) != dir or absf(rad_to_deg(turned)) < 3.0:
			print("FAIL: %s did not turn the car that way" % action)
			failures += 1
		for i in 60:
			world.step_simulation()
	Input.action_release("accelerate")
	world.queue_free()
	return failures
