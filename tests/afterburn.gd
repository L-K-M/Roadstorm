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
	return _failures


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
