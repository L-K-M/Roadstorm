extends Node
## Weather advances with the drivers, even in a headless race with no frames.

var _failures := 0


func _check(ok: bool, label: String) -> void:
	if not ok:
		print("FAIL: " + label)
		_failures += 1


func run(_args: PackedStringArray) -> int:
	Game.session = {"mode": "time_trial", "track": "alpine_ring", "car": "tempest", "livery": 0,
		"manual": false, "laps": 3, "difficulty": 1, "opponents": 0, "skip_intro": true}
	var world := RaceWorld.new()
	add_child(world)
	world.phase = RaceWorld.Phase.RACING
	for i in 21 * 60:
		world.step_simulation()
	var weather := world.weather
	_check(weather.air.y > 0.9 and weather.cover.y > 0.8, "snow builds without rendering")
	var layer := weather.cover
	world.effects._physics_process(RaceWorld.TICK)
	world.effects._process(0.1)
	var field := world.effects.get_node_or_null("Precipitation") as MultiMeshInstance3D
	_check(field != null and field.visible and field.multimesh.visible_instance_count > 0,
		"snow must occupy a 3D volume during a squall")
	_check(weather.cover == layer, "rendering must not advance accumulation")
	var mat := WorldLook.world_material()
	_check(mat.get_shader_parameter("cover") == layer, "pavement must show the simulated cover")
	_check(mat.get_shader_parameter("tracks") != null, "tyres must stamp the snowy road")
	_check(_turn(world.path, layer) < _turn(world.path, Vector3.ZERO), "snow widens a fast turn")
	_tunnels()
	_lens()
	for i in 17 * 60:
		world.step_simulation()
	_check(weather.air.is_zero_approx() and weather.cover.y > 0.15, "snow lingers after the flurry")
	for i in 10 * 60:
		world.step_simulation()
	_check(weather.cover.is_zero_approx(), "dry conditions return before the next front")
	weather.advance("Red Rock", 21.0, 2.0)
	weather.advance("Palm Bay", 21.0, 0.5)
	_check(weather.air.x > 0.0 and weather.air.z > 0.0 and weather.cover.z > 0.0,
		"a branch can change climate without instantly washing away the sand")
	WorldLook.apply(world.theme)
	_check(mat.get_shader_parameter("cover") == Vector3.ZERO, "a new scene starts clear")
	world.free()
	return _failures


func _turn(path: RoadPath, cover: Vector3) -> float:
	var b := CarBody.new()
	b.setup(CarLibrary.get_spec("tempest"), path.frame_at(50.0), path)
	b.vel = b.forward() * 50.0
	var c := CarBody.Controls.new()
	c.steer = 1.0
	c.analog = true
	for i in 12:
		b.step(RaceWorld.TICK, c, path, 0.0, cover)
	return b.yaw_rate


func _tunnels() -> void:
	var path := TrackLibrary.make_path(TrackLibrary.get_track("neon_city"))
	var index := 0
	while index < path.count and not (path.flags[index] & RoadPath.Flag.TUNNEL):
		index += TrackBuilder.RING_STRIDE
	_check(index < path.count, "missing tunnel for portal test")
	if index >= path.count:
		return
	var portal := Precipitation._shelter(path, index)
	var before := path.pos[index - 3]
	var after := path.pos[index + 3]
	_check(portal == Precipitation._shelter(path, index - 3), "portal stays fixed while crossing")
	_check(portal.dot(Vector4(before.x, before.y, before.z, 1)) > 0.0
		and portal.dot(Vector4(after.x, after.y, after.z, 1)) < 0.0, "rain stops at tunnel mouth")
	var hit := RoadPath.Hit.new()
	hit.flags = RoadPath.Flag.TUNNEL
	_check(RaceWeather.grip(Vector3.RIGHT, hit) == 1.0, "covered tarmac stays dry")


func _lens() -> void:
	var lens := WeatherLens.new()
	add_child(lens)
	for i in 60:
		lens.advance(RaceWorld.TICK, Vector3.UP, 55.0, 0)
	_check(lens.visible, "snow sticks to the lens")
	lens.advance(0.0, Vector3.ZERO, 55.0, 1)
	_check(not lens.visible, "a new camera has its own glass")
	lens.advance(0.25, Vector3.RIGHT, 55.0, 1)
	_check(lens.visible, "rain beads on the lens")
	lens.advance(3.0, Vector3.ZERO, 55.0, 1)
	_check(not lens.visible, "the glass clears under shelter")
	lens.free()
