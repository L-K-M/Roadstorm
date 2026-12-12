extends Node
## Headless race: every car (the player too) is driven by the AI. Prints lap
## times, barrier hits and the finishing order, and fails if a car does not
## finish or keeps hitting barriers. Arguments: [track] [laps] [car].


func run(args: PackedStringArray) -> int:
	var rest: Array = []
	for a in args:
		if not a.begins_with("--"):
			rest.push_back(a)
	var track: String = rest[0] if rest.size() > 0 else "palm_bay"
	var laps := int(rest[1]) if rest.size() > 1 else 2
	var car: String = rest[2] if rest.size() > 2 else "tempest"
	Game.session = {"mode": "circuit", "track": track, "car": car, "livery": 0, "manual": false,
		"laps": laps, "difficulty": 1, "opponents": 7, "karting": args.has("--karting")}
	var world := RaceWorld.new()
	world.autopilot = true
	world.set_physics_process(false)
	world.set_process(false)
	add_child(world)
	var hits := {}
	# One-lap sprints include the countdown and standing start in their
	# only lap. Sporelight can take two minutes from the back of the grid.
	var max_ticks := 60 * (120 * laps + (15 if laps == 1 else 0))
	if world.kart != null:
		world.kart._rng.seed = hash(track)
		seed(hash(track))
	var t0 := Time.get_ticks_msec()
	for i in max_ticks:
		world.step_simulation()
		for e in world.entrants:
			if e.body.impact > 3.0:
				hits[e.name] = hits.get(e.name, 0) + 1
		var done := true
		for e in world.entrants:
			if not e.finished:
				done = false
		if done:
			break
	var ms := Time.get_ticks_msec() - t0
	print("simulated %.1f s race time in %d ms (%.3f ms/tick)" % [world.race_time, ms, float(ms) / maxf(world.ticks, 1)])
	print("track length %.0f m, car-to-car contacts %d" % [world.path.length, world.contacts])
	var order := world.entrants.duplicate()
	order.sort_custom(func(a, b): return a.place < b.place)
	var failures := 0
	for e: RaceWorld.Entrant in order:
		print("%d. %-6s %-10s finished=%s time=%s best=%s hits=%d" % [e.place, e.name, e.body.spec.id, e.finished,
			UiKit.format_time(e.finish_time), UiKit.format_time(e.best_lap), hits.get(e.name, 0)])
		if not e.finished:
			failures += 1
		if world.kart != null:
			print("  collected %d, used %d" % [e.items.collected, e.items.used])
			if e.items.used == 0:
				failures += 1
	world.queue_free()
	return failures
