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
	return failures + _city_drift()


func _city_drift() -> int:
	# Neon City's first 90-degree right: enter at 162 km/h and tap the
	# handbrake on the same tick as the direction key.
	Game.session.track = "neon_city"
	var world := RaceWorld.new()
	world.set_physics_process(false)
	world.set_process(false)
	add_child(world)
	world.phase = RaceWorld.Phase.RACING
	var b := world.player.body
	var entry := 405.0
	b.setup(b.spec, world.path.frame_at(entry), world.path)
	b.vel = b.forward() * 45.0
	Input.action_press("accelerate")
	Input.action_press("steer_right")
	Input.action_press("handbrake")
	world.step_simulation()
	Input.action_release("handbrake")
	var slid := b.drifting
	var charged := false
	var launched := false
	var max_lat := 0.0
	for tick in 180:
		# Aim at a point down the road, as a driver would through the exit.
		var aim := world.path.point_at(b.hit.s + 22.0, 0.0) - b.pos
		var travel := b.vel.normalized()
		var error := travel.cross(aim.normalized()).y
		if error < -0.015 and b.hit.s < entry + 110.0:
			Input.action_press("steer_right")
		else:
			Input.action_release("steer_right")
		world.step_simulation()
		charged = charged or (b.drifting and b.drift_charge >= 1.0)
		launched = launched or b.exit_drive > 0.0
		max_lat = maxf(max_lat, absf(b.hit.lat))
	Input.action_release("steer_right")
	print("Neon City turn: slide=%s charged=%s exit=%s offset=%.1fm exit speed=%.0f km/h" %
		[slid, charged, launched, max_lat, 3.6 * b.speed])
	var passed := slid and charged and launched and b.boost > 0.05 and max_lat <= b.hit.half_width and b.speed > 45.0
	Input.action_release("accelerate")
	world.queue_free()
	return 0 if passed else 1
