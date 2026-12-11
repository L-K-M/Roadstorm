extends Node
## Headless Coast Run on autopilot along given routes. Prints each stage's
## time, the clock at every checkpoint, traffic contacts and generation
## stalls, and fails if a route does not reach its goal in time or a car
## leaves the road surface by more than MAX_AIR metres without a jump pad.
## Arguments: [routes, comma-separated, e.g. LLLL,RRRR,LRLR] [car].

const MAX_AIR := 1.5


func run(args: PackedStringArray) -> int:
	var rest: Array = []
	for a in args:
		if not a.begins_with("--"):
			rest.push_back(a)
	var routes: PackedStringArray = (rest[0] if rest.size() > 0 else "LLLL,RRRR,LRRL").split(",")
	var car: String = rest[1] if rest.size() > 1 else "tempest"
	var failures := 0
	for route in routes:
		failures += _drive(route, car)
	return failures


func _drive(route: String, car: String) -> int:
	Game.session = {"mode": "coast", "car": car, "livery": 0, "manual": false, "difficulty": 1}
	var run := CoastRun.new()
	run.autopilot = true
	run.autopilot_route = route
	run.set_physics_process(false)
	run.set_process(false)
	var t0 := Time.get_ticks_msec()
	add_child(run)
	var setup_ms := Time.get_ticks_msec() - t0
	var contacts := 0
	var barrier := 0
	var worst_tick := 0
	var air := 0.0
	var level := 0
	var clock_at: Array = []
	t0 = Time.get_ticks_msec()
	for i in 60 * 60 * 9:
		var u0 := Time.get_ticks_usec()
		run.step_simulation()
		worst_tick = maxi(worst_tick, Time.get_ticks_usec() - u0)
		if run.player.body.impact > 3.0:
			barrier += 1
		air = maxf(air, _height_above_road(run.player.body))
		for v: CoastRun.Vehicle in run.traffic:
			air = maxf(air, _height_above_road(v.body))
		if run.stage.level != level:
			level = run.stage.level
			clock_at.push_back("%.1f" % run.time_left)
		if run.phase == RaceWorld.Phase.FINISHED and run.player.body.speed < 0.5:
			break
	var ms := Time.get_ticks_msec() - t0
	var names: Array = []
	for r: Array in run.route:
		names.push_back(StageGenerator.stage_name(r[0], r[1]))
	var stage_times: Array = []
	for k in run.splits.size():
		stage_times.push_back("%.1f" % (run.splits[k] - (run.splits[k - 1] if k > 0 else 0.0)))
	print("route %s: %s" % [route, " > ".join(names)])
	print("  goal=%s time_up=%s total=%s distance=%.0f m" % [run.reached_goal, run.time_up,
		UiKit.format_time(run.player.finish_time), run.distance()])
	print("  stage times %s, clock after each checkpoint %s, clock left %.1f" % [stage_times, clock_at, run.time_left])
	print("  barrier hits %d, setup %d ms, sim %d ms for %d ticks, worst tick %.1f ms" % [barrier, setup_ms, ms, run.ticks, worst_tick / 1000.0])
	print("  highest unplanned lift above the road %.2f m" % air)
	var ok := run.reached_goal
	if air > MAX_AIR:
		print("FAIL: a car left the road by %.2f m" % air)
		ok = false
	run.queue_free()
	return 0 if ok else 1


static func _height_above_road(b: CarBody) -> float:
	if b.jumping and b.air_time < 1.5 and b.pos.y - b.hit.height <= 4.5:
		return 0.0
	return 0.0 if b.grounded else b.pos.y - b.hit.height
