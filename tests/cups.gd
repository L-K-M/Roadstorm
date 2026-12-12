extends Node
## Drive the real start/finish and show logic, skipping the miles between
## events. race_sim covers full laps with live traffic on each circuit.

var _failures := 0
var _shapes := {}
var _themes := {}
var _weather := {}
var _actors := {}


func run(_args: PackedStringArray) -> int:
	_check(TrackLibrary.CUPS.size() == 4, "four cups")
	for index in TrackLibrary.CUPS.size():
		var cup := CupRun.new(index)
		var roster := {}
		_check(TrackLibrary.CUPS[index].tracks.size() == 4, "four rounds")
		for stage in 4:
			_check(cup.stage == stage, "advance one race")
			Game.session = {"mode": "cup", "cup": cup, "track": cup.track(), "car": "tempest",
				"livery": 0, "manual": false, "laps": 3, "difficulty": 1, "opponents": 7}
			var world := RaceWorld.new()
			world.autopilot = true
			add_child(world)
			world.phase = RaceWorld.Phase.RACING
			for driver in world.entrants:
				var identity := [driver.name, driver.body.spec.id]
				if stage == 0:
					roster[driver.number] = identity
				_check(roster.get(driver.number) == identity, "retain driver and car")
			_check(roster.size() == 8, "eight distinct numbers")
			_course(world)
			_laps(world)
			cup = _results(world, stage)
			world.free()
		_check(cup.stage == 0 and cup._scores.is_empty(), "replay resets scores")
	_check(_actors.size() == 48, "48 different encounters")
	var petals := CircuitWeather.Effect.PETALS
	_check(CircuitWeather.density(petals, 0.18, 0) > 0.2 and CircuitWeather.density(petals, 0.81, 1) == 0, "petals stay in the groves")
	return _failures


func _course(world: RaceWorld) -> void:
	var path := world.path
	var name_id := path.course
	var theme: String = world.track_def.theme
	_check(not _themes.has(theme), name_id + " has its own theme")
	_themes[theme] = true
	var effect := world.effects._effect
	_check(effect != CircuitWeather.Effect.NONE and not _weather.has(effect), name_id + " has its own weather")
	_weather[effect] = true
	if name_id == "Ares Port":
		world.weather.advance(name_id, 22.0, 5.0)
		world.effects._update_weather(0.01)
		_check(world.effects._field.multimesh.visible_instance_count > 0, "Mars dust blows around the vortices")
	var outline := PackedInt32Array()
	for k in 32:
		var dir := path.fwd[path.sample_index_at(path.length * k / 32.0)]
		outline.append(roundi(atan2(dir.x, dir.z) * 10))
	_check(not _shapes.has(outline), name_id + " has a distinct line")
	_shapes[outline] = true
	var site := float(CircuitScenery.SITES[name_id])
	var centre := path.point_at(absf(site), 60.0 * signf(site))
	_check(absf(site) < path.length, name_id + " landmark lies on course")
	_clearance(path, centre, 38, "landmark")
	var piece := MeshBuilder.new()
	var id := world.cup.track()
	CircuitScenery.populate(piece, id, id + "_monument", RandomNumberGenerator.new())
	_check(not piece.is_empty(), name_id + " landmark has geometry")
	for cue: Array in CircuitEvents.PROGRAM[name_id]:
		if cue[2] == CircuitEvents.Motion.LINE:
			for lat in [-173, -94, -26, 26, 94, 173]:
				_clearance(path, path.point_at(absf(cue[1]), lat), 13, "crossing support")


func _clearance(path: RoadPath, centre: Vector3, limit: float, kind: String) -> void:
	for pos in path.pos:
		if Vector2(pos.x - centre.x, pos.z - centre.z).length() < limit:
			_check(false, "%s %s too close to the road" % [path.course, kind])
			return


func _laps(world: RaceWorld) -> void:
	var p := world.player
	var events := world._show._events
	for lap in 3:
		p.last_s = world.path.length - 1
		p.body.hit.s = 1
		world._update_progress(p)
		var actor: String = events._cue[0]
		_check(not _actors.has(actor), "unique encounter " + actor)
		_actors[actor] = true
		var crossing := absf(events._cue[1])
		var flags := world.path.flags[world.path.sample_index_at(crossing)]
		_check(crossing < world.path.length and not (flags & RoadPath.Flag.TUNNEL), actor + " in the open")
		_check(absf(crossing - world.path.ford_s) > 90.0, actor + " clears the waterfall")
		var lead := events._actors[0]
		p.body.speed = 52
		p.body.hit.s = crossing - 68
		world._show.update_race(0.04, world)
		_check(lead.visible and lead.mesh.get_surface_count() > 0, actor + " appears on approach")
		var initial := lead.transform
		world._show.update_race(0.1, world)
		_check(lead.transform != initial, actor + " moves")
		events.update(6, crossing, 52, 6)
		for s: float in [world.path.length - 1, 1, crossing * 0.5, crossing - 68]:
			p.body.hit.s = s
			world._update_progress(p)
			world._show.update_race(0.02, world)
		_check(not events._actors[0].visible and events._time == INF, actor + " stays retired on backtracking")
		print(world.path.course, " lap ", lap + 1, "  ", actor)


func _results(world: RaceWorld, stage: int) -> CupRun:
	var p := world.player
	p.body.setup(p.body.spec, world.path.frame_at(1.0), world.path)
	p.last_s = world.path.length - 1
	world.race_time = 240
	world.step_simulation()
	var board := world.standings
	_check(p.finished and board.size() == 8, "finish tick classifies the field")
	_check(board[0].player and board[0].total == 15 * (stage + 1), "carry points once per round")
	_check(world.cup.classify(world.entrants) == board, "restart cannot double count")
	# Drive the same action as NEXT RACE and REPLAY CUP. Suppress the
	# asynchronous scene transition so the test can inspect the session.
	var busy := Game._busy
	Game._busy = true
	world._menu._next_race()
	Game._busy = busy
	var next: CupRun = Game.session.cup
	_check(Game.session.track == next.track(), "session advances with the board")
	if stage == 0:
		for driver in world.entrants:
			if driver.place <= 2:
				driver.place = 3 - driver.place
		var tied := next.classify(world.entrants)
		_check(tied[0].total == tied[1].total and tied[1].player, "latest race breaks a tie")
		_check(board[0].place == 1, "standings are frozen at the finish")
	return next


func _check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		_failures += 1
