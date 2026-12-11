extends Node
## Exercise the same authored lines, input bindings and jump physics as a race.

var _failures := 0


func _check(ok: bool, label: String) -> void:
	if not ok:
		print("FAIL: " + label)
		_failures += 1


func run(_args: PackedStringArray) -> int:
	for id in TrackLibrary.ids():
		var def := TrackLibrary.get_track(id)
		_check(def.points.size() >= 12, id + " needs linked corners")
		_course(TrackLibrary.make_path(def))
	for level in StageGenerator.LEVELS:
		for index in range(level + 1):
			var start := Transform3D(Basis.IDENTITY, Vector3.UP * 10.0)
			var def := StageGenerator.make(level, index, 0 if level == 0 else 1, start)
			_course(StageGenerator.make_path(def, start))
	_panels()
	_boost()
	_controls()
	_redwood()
	_lap_events()
	_jet_runs()
	return _failures


func _controls() -> void:
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	a.pressed = true
	var rt := InputEventJoypadMotion.new()
	rt.axis = JOY_AXIS_TRIGGER_RIGHT
	rt.axis_value = 1.0
	_check(a.is_action_pressed("boost") and not a.is_action_pressed("accelerate"), "A must only boost while driving")
	_check(a.is_action_pressed("ui_accept") and rt.is_action_pressed("accelerate"), "menu A and RT throttle")


func _redwood() -> void:
	var mesh := MeshBuilder.new()
	ShowLandmarks.redwood(mesh)
	# A horizontal slice through the bare trunk must meet all seven sides.
	for step in range(1, 230):
		var y := step * 0.1
		var faces := 0
		for i in range(0, mesh.verts.size(), 3):
			var a := mesh.verts[i].y
			var b := mesh.verts[i + 1].y
			var c := mesh.verts[i + 2].y
			# Exclude the sloping fins at the roots. Trunk faces have a horizontal edge.
			if a != b and b != c and c != a:
				continue
			if minf(a, minf(b, c)) <= y and y < maxf(a, maxf(b, c)):
				faces += 1
		if faces < 7:
			_check(false, "gap in redwood trunk at %.1f m" % y)
			return


func _lap_events() -> void:
	Game.session = {"mode": "time_trial", "track": "alpine_ring", "car": "tempest", "livery": 0,
		"manual": false, "laps": 3, "difficulty": 1, "opponents": 0, "skip_intro": true}
	var world := RaceWorld.new()
	world.autopilot = true
	add_child(world)
	world.phase = RaceWorld.Phase.RACING
	var show := world._show
	var first := 0.0
	for lap in 3:
		world.player.last_s = world.path.length - 1.0
		world.player.body.hit.s = 1.0
		world._update_progress(world.player)
		var flight := false
		var train := false
		var low := INF
		var lead := 0.0
		var s := 0.0
		while s < world.path.length:
			world.player.body.hit.s = s
			world.player.body.speed = minf(25.0 + s * 0.12, 70.0)
			show.update_race(0.05, world)
			if show._aircraft.visible:
				flight = true
				var h := show._aircraft.position.y - world.path.point_at(show._crossing, 0).y
				if h < low:
					low = h
					lead = show._crossing - s
			train = train or show._train[0].visible
			s += world.player.body.speed * 0.05
		_check(flight == (lap != 1) and train == (lap == 1), "Alpine Ring lap %d schedule" % (lap + 1))
		if lap == 0:
			first = show._crossing
			_check(low >= 3.5 and low <= 5.0, "helicopter should skim the road")
			_check(lead > 10.0 and lead < 50.0, "flyby should be visible under acceleration (%.1f m ahead)" % lead)
			_check(world.effects._next > 0, "rotor wash must reach the road")
			# Back over the line and return to the same approach.
			for at: float in [world.path.length - 1.0, 1.0, first - 50.0]:
				world.player.body.hit.s = at
				world._update_progress(world.player)
				show.update_race(0.05, world)
			_check(not show._aircraft.visible, "backtracking must not rearm a flyby")
		if lap == 2:
			_check(absf(show._crossing - first) > 500, "move the last flyby to a different sector")
	show.start_lap(0, 1)
	world.player.body.hit.s = first - 50.0
	show.update_race(0.05, world)
	_check(show._aircraft.visible, "one-lap flight")
	world.player.body.hit.s = world.path.jump_s - 50.0
	show.update_race(0.05, world)
	_check(show._train[0].visible, "one-lap express")
	world.free()


func _course(path: RoadPath) -> void:
	var name_id := path.course
	print("%s: %.0f m, jump %.0f, cut %.0f, ford %.0f, dirt %.0f" %
		[name_id, path.length, path.jump_s, path.cut_s, path.ford_s, path.dirt_s])
	_check(path.cut_side != 0 and path.jump_s > 0.0 and path.ford_s > 0.0 and path.dirt_s > 0.0,
		name_id + " is missing a stunt")
	var spec := CarLibrary.get_spec("tempest")
	var b := CarBody.new()
	var c := CarBody.Controls.new()
	c.throttle = 1.0
	b.setup(spec, path.frame_at(path.jump_s - 5.0, path.jump_lat), path)
	b.vel = b.forward() * 62.0
	var peak := 0.0
	var landed := false
	for i in 96:
		b.step(RaceWorld.TICK, c, path)
		b.earn_boost(RaceWorld.TICK, 0.0)
		peak = maxf(peak, b.pos.y - b.hit.height)
		if b.landing > 0:
			landed = true
			break
	_check(landed and peak > 1.6 and peak < 4.5 and b.boost > 0.18, name_id + " flight and charge")
	b.setup(spec, path.frame_at(path.jump_s - 3.0, -path.jump_lat), path)
	b.vel = b.forward() * 62.0
	for i in 8:
		b.step(RaceWorld.TICK, c, path)
	_check(b.grounded, name_id + " bypass")
	b.setup(spec, path.frame_at(path.dirt_s), path)
	b.step(RaceWorld.TICK, c, path)
	_check(b.surface == CarBody.Surface.OFFROAD, name_id + " dirt grip")
	var lat := path.cut_side * 14.0
	b.setup(spec, path.frame_at(path.cut_s, lat), path)
	b.step(RaceWorld.TICK, c, path)
	_check(b.surface == CarBody.Surface.OFFROAD and b.scraping == 0.0, name_id + " drivable inside cut")


func _panels() -> void:
	var path := TrackLibrary.make_path(TrackLibrary.get_track("palm_bay"))
	var builder := TrackBuilder.new()
	var root := builder.build(path, Themes.get_theme("coast"))
	# A large mesa beside the new hairpin can reach right across the
	# inside line even though its origin is beyond the wall.
	var test_chunk := MeshBuilder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 123
	builder._place_prop(test_chunk, "mesa", rng, path.flat_frame_at(path.cut_s, path.cut_side * 34.0))
	_check(test_chunk.is_empty(), "mesa must not cover the racing line")
	builder._place_prop(test_chunk, "tower", rng, path.flat_frame_at(3020.0, 55.0))
	_check(test_chunk.is_empty(), "tall buildings must leave room for the cross-track Palm Bay flyby")
	var tower := AABB(path.point_at(260.0, -17.0), Vector3(4, 35, 4))
	_check(CourseShow.blocks_flight(path, tower), "keep the beach overtake clear along the straight")
	var show: CourseShow = root.get_node("Show")
	var s := path.cut_s - 42.0
	var body := CarBody.new()
	var spec := CarLibrary.get_spec("tempest")
	body.setup(spec, path.frame_at(s), path)
	_check(show.smash(body, null) == 0, "panels clear of main road")
	body.setup(spec, path.frame_at(s, path.cut_side * 13.0), path)
	_check(show.smash(body, null) > 0, "impact breaks panels")
	_check(show.smash(body, null) == 0, "panels stay down")
	root.free()


func _boost() -> void:
	var pad := RoadPath.build({"segments": [["S", 1200.0]], "closed": false})
	var spec := CarLibrary.get_spec("tempest")
	var b := CarBody.new()
	b.setup(spec, pad.frame_at(20), pad)
	b.vel = b.forward() * spec.top_speed
	var c := CarBody.Controls.new()
	c.throttle = 1.0
	b.step(RaceWorld.TICK, c, pad)
	b.earn_boost(1.0, 0.0)
	_check(b.boost == 0.0, "plain throttle must not fill the tank")
	b.vehicle_contact = true
	b.earn_boost(1.0, 0.8)
	_check(b.boost == 0.0, "contact must interrupt earning")
	b.vehicle_contact = false
	for i in 480:
		b.earn_boost(RaceWorld.TICK, 0.8)
	_check(b.boost == 1.0, "slipstream charge cap")
	Input.action_press("accelerate")
	Input.action_press("boost")
	InputSetup.read_controls(c)
	Input.action_release("accelerate")
	Input.action_release("boost")
	for i in 60:
		b.step(RaceWorld.TICK, c, pad)
		b.earn_boost(RaceWorld.TICK, 1.0)
	_check(b.boosting and absf(b.boost - 0.75) < 0.001 and b.speed > spec.top_speed + 8.0, "burn at speed")
	c.brake = 1.0
	b.step(RaceWorld.TICK, c, pad)
	_check(not b.boosting, "braking pauses burn")
	c.brake = 0.0
	for i in 200:
		b.step(RaceWorld.TICK, c, pad)
	_check(not b.boosting and b.boost == 0, "empty tank")


func _jet_runs() -> void:
	# Measure actual travel and nose direction in the road's frame.
	for id in ["palm_bay", "red_rock"]:
		Game.session = {"mode": "time_trial", "track": id, "car": "tempest", "livery": 0,
			"manual": false, "laps": 3, "difficulty": 1, "opponents": 0, "skip_intro": true}
		var world := RaceWorld.new()
		world.autopilot = true
		add_child(world)
		var show := world._show
		var overtaking: bool = id == "palm_bay"
		show.start_lap(0 if overtaking else 1, 3)
		var road := world.path.flat_frame_at(show._crossing)
		var forward := -road.basis.z if overtaking else road.basis.z
		var start := Vector3.ZERO
		var aligned := false
		world.player.body.speed = 60.0
		for i in 240:
			world.player.body.hit.s = show._crossing - 150.0 + i
			show.update_race(RaceWorld.TICK, world)
			var plane := show._aircraft
			if not plane.visible:
				continue
			if show._flight_time < -0.45:
				start = plane.position
			elif show._flight_time >= 0.45:
				var travel := plane.position - start
				aligned = travel.dot(forward) > 60.0 and absf(travel.dot(road.basis.x)) < 8.0 \
					and (-plane.basis.z).dot(forward) > 0.95
				break
		_check(aligned, id + " airliner must fly along the road in the scheduled direction")
		world.free()
