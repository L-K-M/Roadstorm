class_name CourseShow
extends Node3D
## Moving scenery belongs to the track root, so unloading a Coast branch
## also takes its aircraft, trains and breakable furniture out of the scene.

enum Event { HELICOPTER, AIRLINER, TRAIN }
enum Approach { FROM_LEFT, FROM_RIGHT, OVERTAKE, ONCOMING }

# Distance along the road in metres and flight path. The first
# three entries tell the standard race story. Five-lap races get two more.
const CIRCUITS := {
	"Palm Bay": [
		[Event.AIRLINER, 166.0, Approach.OVERTAKE],
		[Event.HELICOPTER, 1080.0, Approach.FROM_RIGHT],
		[Event.AIRLINER, 3020.0, Approach.FROM_RIGHT],
		[Event.HELICOPTER, 1350.0, Approach.FROM_LEFT],
		[Event.HELICOPTER, 3560.0, Approach.FROM_RIGHT]],
	"Red Rock": [
		[Event.HELICOPTER, 262.0, Approach.FROM_RIGHT],
		[Event.AIRLINER, 2430.0, Approach.ONCOMING],
		[Event.HELICOPTER, 3460.0, Approach.FROM_LEFT],
		[Event.AIRLINER, 3130.0, Approach.FROM_RIGHT],
		[Event.HELICOPTER, 4130.0, Approach.FROM_RIGHT]],
	"Alpine Ring": [
		[Event.HELICOPTER, 310.0, Approach.FROM_LEFT],
		[Event.TRAIN],
		[Event.HELICOPTER, 1270.0, Approach.FROM_RIGHT],
		[Event.HELICOPTER, 548.0, Approach.FROM_RIGHT],
		[Event.HELICOPTER, 4030.0, Approach.FROM_LEFT]],
	"Neon City": [
		[Event.HELICOPTER, 322.0, Approach.FROM_RIGHT],
		[Event.TRAIN],
		[Event.HELICOPTER, 1280.0, Approach.FROM_LEFT],
		[Event.HELICOPTER, 2370.0, Approach.FROM_LEFT],
		[Event.HELICOPTER, 1910.0, Approach.FROM_RIGHT]],
}
const JETS := ["Palm Bay", "Sunrise Shore", "Sunset Bay", "Harbor Lights", "Midnight Freeway"]
const TRAINS := ["Neon City", "Alpine Ring", "Green Valley", "Harvest Road", "Metro Dusk",
	"Alpine Pass", "Lakeside Glow", "Midnight Freeway", "Mesa Run"]
const VOLCANOES := ["Red Rock", "Red Canyon", "Desert Moon", "Sunset Bay"]
const TOWER_S := 156.0
const TRAIN_LAT := -18.0
const HELI_SPEED := 19.0
const HELI_HEIGHT := 4.1
const JET_HEIGHT := 14.0
const CANYON_JET_HEIGHT := 21.0
const OVERTAKE_OFFSET := -8.5
const ONCOMING_OFFSET := 4.0
const SEARCHLIGHT_TINT := Vector3(1.0, 0.94, 0.68)

var _path: RoadPath
var _boards: Array[MeshInstance3D] = []
var _aircraft: MeshInstance3D
var _rotor: MeshInstance3D
var _shadow := MeshInstance3D.new()
var _beam: MeshInstance3D
var _flight := Event.HELICOPTER
var _approach := Approach.FROM_LEFT
var _crossing := 0.0
# -INF waits for approach, a finite value runs the pass, INF retires
# the aircraft for this lap. Train time starts at -1 until the trigger.
var _flight_time := INF
var _next_wash := 0.0
var _water: Array[MeshInstance3D] = []
var _water_frame: Transform3D
var _train: Array[MeshInstance3D] = []
var _train_time := INF
var _blades: Array[MeshInstance3D] = []
var _lava: Array[MeshInstance3D] = []
var _crater := Vector3.ZERO
var _clock := 0.0
var _events: CircuitEvents


static func _schedule(path: RoadPath) -> Array:
	if path.closed:
		return CIRCUITS.get(path.course, [])
	# The last 400 m before the finish and the run-off form a straight.
	# Fly past the beaches before the goal gantry, away from the forks.
	if path.course in ["Sunset Bay", "Harbor Lights"]:
		var approach := Approach.OVERTAKE if path.course == "Sunset Bay" else Approach.ONCOMING
		var goal := path.length - StageGenerator.GOAL_TO_END
		return [[Event.AIRLINER, goal - 170.0, approach]]
	# Coast Run visits each stage once. Keep clear of the waterfall cliff
	# and tunnel roof, skipping the flight if there is no open stretch.
	var crossing := 310.0 if path.course == "Sunrise Shore" else 510.0
	while crossing < path.length:
		var tunnel := path.flags[path.sample_index_at(crossing)] & RoadPath.Flag.TUNNEL
		if not tunnel and absf(crossing - path.ford_s) >= 55.0:
			var side := Approach.FROM_RIGHT if path.course == "Midnight Freeway" else Approach.FROM_LEFT
			return [[Event.AIRLINER if path.course in JETS else Event.HELICOPTER, crossing, side]]
		crossing += 60.0
	return []


## Reserve space for rotor tips and wings across both sides of the road.
## Run on the geometry worker before the scene nodes exist.
static func blocks_flight(path: RoadPath, building: AABB) -> bool:
	for cue: Array in _schedule(path):
		if cue[0] == Event.TRAIN:
			continue
		var jet: bool = cue[0] == Event.AIRLINER
		var xf := path.flat_frame_at(cue[1])
		var centre := xf.origin + Vector3.UP * (JET_HEIGHT if jet else HELI_HEIGHT)
		var offset := xf.basis.x * (180.0 if jet else 65.0)
		if cue[2] in [Approach.OVERTAKE, Approach.ONCOMING]:
			centre += xf.basis.x * (OVERTAKE_OFFSET if cue[2] == Approach.OVERTAKE else ONCOMING_OFFSET)
			offset = xf.basis.z * 215.0
		var bounds := building.grow(18.0 if jet else 7.0)
		if bounds.intersects_segment(centre - offset, centre + offset) != null:
			return true
	return false


func _instance(mesh: ArrayMesh, frame: Transform3D) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = WorldLook.world_material()
	node.visibility_range_end = 1750.0
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.transform = frame
	add_child(node)
	return node


func setup(builder: TrackBuilder) -> void:
	_path = builder.path
	var mb := MeshBuilder.new()
	# A row of wood panels across the dirt cut, never across the asphalt.
	for side: int in [-1, 1]:
		mb.box(Vector3(side * 0.77, 0.55, 0), Vector3(0.14, 1.1, 0.18), Color("723427"))
	mb.box(Vector3(0, 0.83, 0), Vector3(2.25, 0.65, 0.26), Color("ff5421"))
	for k in 3:
		mb.xform = Transform3D(Basis(Vector3.BACK, -0.48), Vector3((k-1)*0.74, 0.83, 0.14))
		mb.box(Vector3.ZERO, Vector3(0.34, 0.59, 0.04), Color("fff5dc"))
	var panel := mb.commit()
	if _path.cut_side != 0:
		var s := _path.cut_s - 42.0
		var hw := _path.half_width[_path.sample_index_at(s)]
		for i in 5:
			var lat := (hw + 1.45 + 2.28 * i) * _path.cut_side
			_boards.append(_instance(panel, _path.frame_at(s, lat)))

	WorldLook.setup_shadow(_shadow)
	add_child(_shadow)
	_shadow.hide()
	if builder.theme.get("night", false) and _path.course not in JETS:
		mb = MeshBuilder.new()
		mb.cone(Vector3.ZERO, 1.0, 1.0, 12, Color.WHITE)
		_beam = _instance(mb.commit(), Transform3D.IDENTITY)
		var mat := ShaderMaterial.new()
		mat.shader = WorldLook.SHADOW_SHADER
		mat.set_shader_parameter("tint", SEARCHLIGHT_TINT)
		_beam.material_override = mat
		_beam.hide()
		(_shadow.material_override as ShaderMaterial).set_shader_parameter("tint", SEARCHLIGHT_TINT)
	if _path.course in TRAINS:
		_railway()
	if _path.closed and CircuitEvents.PROGRAM.has(_path.course):
		_events = CircuitEvents.new()
		add_child(_events)
		_events.setup(_path)
	_set_pieces(builder)
	# An open Coast Run stage is visited once and has no lap line.
	if not _path.closed:
		start_lap(0, 1)


func start_lap(lap: int, laps: int) -> void:
	if _events != null:
		_events.start_lap(lap)
	# Lap zero starts at the first forward crossing, after the grid.
	_finish_flight()
	for unit in _train:
		unit.hide()
	var plan := _schedule(_path)
	var cue: Array = [] if plan.is_empty() else plan[lap % plan.size()]
	var express: bool = not cue.is_empty() and cue[0] == Event.TRAIN
	_train_time = -1.0 if not _train.is_empty() and (laps == 1 or express) else INF
	if not cue.is_empty() and not express:
		_prepare_flight(cue[0], cue[1], cue[2])


func _prepare_flight(kind: Event, s: float, approach: Approach) -> void:
	if _aircraft == null or kind != _flight:
		var mb := MeshBuilder.new()
		if kind == Event.AIRLINER:
			ShowVehicles.jet(mb)
		else:
			ShowVehicles.helicopter(mb)
		if _aircraft == null:
			_aircraft = _instance(mb.commit(), Transform3D.IDENTITY)
			_aircraft.hide()
		else:
			_aircraft.mesh = mb.commit()
		if kind == Event.HELICOPTER and _rotor == null:
			mb = MeshBuilder.new()
			ShowVehicles.rotor(mb)
			_rotor = _instance(mb.commit(), Transform3D.IDENTITY)
			_rotor.hide()
	_flight = kind
	_approach = approach
	_crossing = s
	_flight_time = -INF
	_next_wash = -0.55


func _finish_flight() -> void:
	_flight_time = INF
	_shadow.hide()
	if _beam != null:
		_beam.hide()
	if _aircraft != null:
		_aircraft.hide()
	if _rotor != null:
		_rotor.hide()


func smash(body: CarBody, effects: RaceEffects) -> int:
	if not body.grounded or absf(body.hit.s - (_path.cut_s - 42.0)) > body.spec.length:
		return 0
	var hits := 0
	for board in _boards:
		if not board.visible:
			continue
		var relative := board.transform.affine_inverse() * body.pos
		if absf(relative.x) > 1.125 + body.spec.width * 0.5 or absf(relative.z) > body.spec.length * 0.5 + 0.13:
			continue
		board.hide()
		hits += 1
		if effects != null:
			effects.burst(board.position + Vector3.UP * 0.85, body.vel)
	return hits


func _railway() -> void:
	var mb := MeshBuilder.new()
	for j in range(-108, 220, 4):
		var s := _path.jump_s + j
		var xf := _path.flat_frame_at(s, TRAIN_LAT)
		xf.origin.y += 4.5
		mb.xform = xf
		if j % 24 == 0:
			mb.box(Vector3(0, -16, 0), Vector3(2.4, 30, 2.4), Color("70748b"))
		for x: float in [-1.0, 1.0, 0.0]:
			var w := 2.9 if x == 0 else 0.12
			var y := 4.3 if x == 0 else 4.5
			var a := _path.flat_frame_at(s, TRAIN_LAT)
			var b := _path.flat_frame_at(s + 4, TRAIN_LAT)
			mb.quad_raw(a * Vector3(x-w,y,0), b * Vector3(x-w,y,0), b * Vector3(x+w,y,0),
				a * Vector3(x+w,y,0), Color("6a6880") if x == 0 else Color("e4edf6"))
		mb.box(Vector3(0,-1.0,-2), Vector3(5.6,1.54,4.4), Color("70748b"))
		if j in [-108, 216]:
			mb.box(Vector3(0, 2.5, 0), Vector3(7, 6, 1), Color("242138"))
			mb.box(Vector3(0, 5.5, 0), Vector3(8, 1, 3), Color("fb7548"))
	_instance(mb.commit(), Transform3D.IDENTITY)
	mb = MeshBuilder.new()
	ShowVehicles.express(mb)
	var car := mb.commit()
	for i in 4:
		var unit := _instance(car, Transform3D.IDENTITY)
		unit.hide()
		_train.append(unit)


func update_race(delta: float, world: RaceWorld) -> void:
	_clock += delta
	var s := world.player.body.hit.s
	if _events != null:
		_events.update(delta, s, world.player.body.speed, _clock)
	if _flight_time != INF:
		_fly(delta, _path.delta_s(s, _crossing), world)
	if not _train.is_empty() and _train_time != INF:
		_move_train(delta, _path.delta_s(s, _path.jump_s), world)
	for i in _water.size():
		var t := fmod(_clock * 0.84 + i * 0.137, 1.0)
		_water[i].position = _water_frame * Vector3(2.4 - 3.8 * t, 30.0 * (1.0 - t), (i * 7 % 19) - 9)
	for fan in _blades:
		fan.rotate_object_local(Vector3.BACK, delta * 1.45)
	for i in _lava.size():
		var t := fmod(_clock + i * 0.04, 4.5)
		var v := Vector3(cos(i * 2.4) * 12, 47 + (i % 5) * 3, sin(i * 2.4) * 12)
		_lava[i].position = _crater + v * t - Vector3.UP * 16.0 * t * t
		_lava[i].rotate_x(delta * 2.0)


func _fly(delta: float, gap: float, world: RaceWorld) -> void:
	var jet := _flight == Event.AIRLINER
	var along := _approach in [Approach.OVERTAKE, Approach.ONCOMING]
	var starting := _flight_time == -INF
	if starting and (gap < 0.0 or gap > 190.0):
		return
	# Track the approach while the player accelerates, then commit to
	# crossing just ahead. Even a sudden stop cannot rewind the aircraft.
	if _flight_time < -0.7:
		var lead := 0.0 if along else (62.0 if jet else 28.0)
		var aim := -maxf(0.0, gap - lead) / maxf(32.0, world.player.body.speed)
		_flight_time = aim if starting else move_toward(_flight_time + delta, aim, delta * 0.65)
	else:
		_flight_time += delta
	var t := _flight_time
	if t > 5.0:
		_finish_flight()
		return
	var jet_height := CANYON_JET_HEIGHT if _path.course == "Red Rock" else JET_HEIGHT
	if along:
		_fly_straight(t, jet_height)
		if t >= 0.0 and t - delta < 0.0 and absf(gap) < 25.0 and not world.attract:
			world.camera.add_shake(0.31)
	else:
		_fly_across(t, delta, gap, world, jet_height)
	if starting:
		_aircraft.show()
		if not jet:
			_rotor.show()
		world.audio.follow_pass(_aircraft, _flight)


func _fly_across(t: float, delta: float, gap: float, world: RaceWorld, jet_height: float) -> void:
	var jet := _flight == Event.AIRLINER
	var direction := 1.0 if _approach == Approach.FROM_LEFT else -1.0
	var lat := t * direction * (78.0 if jet else HELI_SPEED)
	var height := jet_height + 9.0 * t * t if jet else HELI_HEIGHT + 14.0 * t * t
	var xf := _path.flat_frame_at(_crossing, lat)
	xf.origin.y += height
	xf.basis = xf.basis * Basis(Vector3.UP, -direction * PI * 0.5)
	xf.basis = xf.basis * Basis(Vector3.RIGHT, clampf(t * (0.12 if jet else 0.3), -0.32, 0.42))
	_aircraft.transform = xf
	if not jet:
		_rotor.transform = xf.translated_local(Vector3.UP * ShowVehicles.ROTOR_HEIGHT)
		_rotor.rotate_object_local(Vector3.UP, _clock * 32.0)
		# Spread a fixed number of puffs along the flight path at any frame rate.
		while _next_wash <= minf(t, 0.55):
			if world.effects != null:
				world.effects.rotor_wash(_crossing, direction * _next_wash * HELI_SPEED)
			_next_wash += 1.0 / 60.0

		if t >= 0.25 and t - delta < 0.25 and absf(gap) < 22.0 and not world.attract:
			world.camera.add_shake(0.24)
	_project_pass(xf, lat, direction)


## Hold the straight's heading, even as the road bends away. Match its
## grade on the low pass, then bank and climb clear of the course.
func _fly_straight(t: float, height: float) -> void:
	var outbound := _approach == Approach.OVERTAKE
	var heading := 1.0 if outbound else -1.0
	var speed := 106.0 if outbound else 78.0
	var distance := t * heading * speed
	var turn := maxf(0.0, t - 0.9)
	var side := OVERTAKE_OFFSET if outbound else ONCOMING_OFFSET
	var lat := side - heading * 8.0 * turn * turn
	var climb := maxf(0.0, absf(t) - 1.0)
	var xf := _path.flat_frame_at(_crossing)
	var grade := (_path.point_at(_crossing + 30, 0).y - _path.point_at(_crossing - 30, 0).y) / 60.0
	xf.origin += xf.basis.x * lat - xf.basis.z * distance
	xf.origin.y += height + distance * grade + climb * climb * 11.0
	var pitch := atan(grade * heading + signf(t) * 22.0 * climb / speed)
	var yaw := (0.0 if outbound else PI) + atan(16.0 * turn / speed)
	xf.basis *= Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, minf(0.48, turn))
	_aircraft.transform = xf
	var fade := 1.0 - smoothstep(0.75, 1.35, absf(t))
	_shadow.visible = fade > 0.0
	if _shadow.visible:
		var ground := _path.frame_at(_crossing + distance, lat)
		ground.origin.y += 0.09
		_shadow.transform = ground.scaled_local(Vector3(4.0, 1.0, 7.8))
		(_shadow.material_override as ShaderMaterial).set_shader_parameter("strength", 0.42 * fade)


func _project_pass(xf: Transform3D, lat: float, direction: float) -> void:
	# At night a lit pool sweeps ahead of the skids in place of a shadow.
	var jet := _flight == Event.AIRLINER
	if _beam != null:
		lat += direction * 4.5
	var edge := absf(lat) / _path.half_width[_path.sample_index_at(_crossing)]
	_shadow.visible = edge < 1.0
	if _beam != null:
		_beam.visible = _shadow.visible
	if not _shadow.visible:
		return
	var ground := _path.frame_at(_crossing, lat)
	ground.origin.y += 0.08
	var size := Vector3(9, 2, 2.4) if jet else Vector3(3.8, 1, 1.6)
	var fade := 1.0 - smoothstep(0.6, 1.0, edge)
	if _beam != null:
		var lens := xf * ShowVehicles.SEARCHLIGHT
		var axes := Basis(ground.basis.x * 3.0, lens - ground.origin, ground.basis.z * 2.8)
		_beam.transform = Transform3D(axes, ground.origin)
		(_beam.material_override as ShaderMaterial).set_shader_parameter("strength", 0.12 * fade)
		size = Vector3(2.9, 1, 1.3)
	_shadow.transform = ground.scaled_local(size)
	var strength := (0.36 if jet else 0.5) * fade
	(_shadow.material_override as ShaderMaterial).set_shader_parameter("strength", strength)


func _move_train(delta: float, gap: float, world: RaceWorld) -> void:
	var starting := _train_time < 0.0
	if starting:
		if gap > 108.0 or gap < 0.0:
			return
		_train_time = 0.0
	_train_time += delta
	for i in _train.size():
		var x := _train_time * 69.0 - 108.0 - i * 20.0
		_train[i].visible = x > -108 and x < 216
		if _train[i].visible:
			var xf := _path.flat_frame_at(_path.jump_s + x, TRAIN_LAT)
			xf.origin.y += 4.5
			_train[i].transform = xf
			# A flash as each front bogie runs across a rail joint.
			if world.effects != null and floori(x / 48.0) != floori((x - delta * 69.0) / 48.0):
				world.effects.rail_sparks(xf)
	if starting:
		world.audio.follow_pass(_train[0], Event.TRAIN)
	if _train_time > 6.0:
		_train_time = INF


func _set_pieces(builder: TrackBuilder) -> void:
	var name_id := _path.course
	var end := _path.length - (160.0 if _path.closed else 920.0)
	if name_id in ["Palm Bay", "Sunrise Shore", "Sunset Bay", "Harbor Lights", "Lakeside Glow"]:
		var town := MeshBuilder.new()
		ShowLandmarks.village(town)
		var houses := town.commit()
		var last := -100.0
		for j in 6:
			var s := _site(end * 0.59 + j * 74)
			if s < 0 or s - last < 58.0:
				continue
			var frame := _base(builder, s, 34.0)
			if builder.clear_site(frame.origin, s, 26):
				_instance(houses, frame)
				last = s
	if name_id in ["Neon City", "Metro Dusk", "Neon Night", "Midnight Freeway", "Harbor Lights"]:
		var tower := MeshBuilder.new()
		ShowLandmarks.tower(tower)
		if name_id == "Neon City":
			_instance(tower.commit(), _path.flat_frame_at(TOWER_S))
		else:
			var s := _site(end * 0.33)
			if s >= 0:
				var frame := _base(builder, s, 55.0)
				if builder.clear_site(frame.origin, s, 32):
					_instance(tower.commit(), frame)
	if name_id in ["Green Valley", "Harvest Road", "Mesa Run", "Palm Bay", "Summit Snow", "Red Rock"]:
		var mast := MeshBuilder.new()
		var blades := MeshBuilder.new()
		ShowLandmarks.turbine(mast)
		ShowLandmarks.blades(blades)
		var base_mesh := mast.commit()
		var fan_mesh := blades.commit()
		var last := -100.0
		for j in 8:
			var s := _site(480 + j * 83)
			if s < 0 or s - last < 52.0:
				continue
			if name_id == "Red Rock" and absf(s - absf(CircuitScenery.SITES[name_id])) < 76:
				continue
			var frame := _base(builder, s, -46)
			if builder.clear_site(frame.origin, s, 20):
				frame.basis = frame.basis.rotated(Vector3.UP, 0.6)
				_instance(base_mesh, frame)
				var fan := _instance(fan_mesh, frame.translated_local(ShowLandmarks.HUB))
				fan.rotate_object_local(Vector3.BACK, j * 1.35)
				_blades.append(fan)
				last = s
	if name_id in ["Alpine Ring", "Alpine Pass", "Summit Snow", "Autumn Ridge", "Green Valley", "Lakeside Glow"]:
		var tree := MeshBuilder.new()
		ShowLandmarks.redwood(tree)
		var giant := tree.commit()
		for j in 56:
			var s := end * 0.51 + j * 13
			if name_id == "Alpine Ring" and absf(s - CircuitScenery.SITES[name_id]) < 173:
				continue
			if _path.flags[_path.sample_index_at(s)] & (RoadPath.Flag.TUNNEL | RoadPath.Flag.BRIDGE | RoadPath.Flag.CUT | RoadPath.Flag.FORD):
				continue
			for side: int in [-1, 1]:
				if side < 0 and not _train.is_empty() and absf(s - _path.jump_s) < 235.0:
					continue
				var frame := _base(builder, s, side * (19 + (j * 17 + side) % 13))
				if builder.clear_site(frame.origin, s, 5):
					frame.basis = frame.basis.scaled(Vector3.ONE * (0.74 + 0.08 * (j % 6)))
					_instance(giant, frame)
	if name_id in VOLCANOES:
		_volcano(builder, end)
	if _path.ford_s >= 0.0:
		_waterfall(builder)


func _site(target: float) -> float:
	for j in 10:
		var s := target + j * 32
		if not (_path.flags[_path.sample_index_at(s)] & (RoadPath.Flag.TUNNEL | RoadPath.Flag.BRIDGE | RoadPath.Flag.CUT | RoadPath.Flag.FORD)):
			return s
	return -1.0


func _base(builder: TrackBuilder, s: float, lat: float) -> Transform3D:
	var xf := _path.flat_frame_at(s, lat)
	var r := _path.sample_index_at(s) / TrackBuilder.RING_STRIDE
	xf.origin.y = builder.terrain_height(r, lat)
	return xf


func _waterfall(builder: TrackBuilder) -> void:
	var mb := MeshBuilder.new()
	var s := _path.ford_s
	var lat := _path.wall_r[_path.sample_index_at(s)] + 7
	var xf := _path.flat_frame_at(s, lat)
	if not builder.clear_site(xf.origin, s, 42):
		return
	var urban := _path.course in ["Neon City", "Metro Dusk", "Neon Night", "Midnight Freeway"]
	var rock: Color = builder.theme.colors.rock
	var liquid: Color = builder.theme.get("cascade", Color("3cb4dc"))
	var foam := liquid.lightened(0.66)
	for j in range(-9, 10):
		var z := j * 3.0
		if absi(j) >= 4:
			if urban:
				if absi(j) == 4:
					mb.box(Vector3(4, 12, z), Vector3(8, 46, 4.0), Color("414053"))
					mb.box(Vector3(-0.1, 17, z), Vector3(0.3, 33, 1.2), MeshBuilder.emissive(Color("ff3586")))
				continue
			# Step the headland down to the verge in hexagonal columns.
			var h := (10 - absi(j)) * 5.8 + sin(j * 2.8) * 3.8
			var x := 5.2 + cos(j * 0.91) * 2.2
			mb.cylinder(Vector3(x,-15,z), 5.4, h + 15, 6, rock.darkened(0.22 + sin(j) * 0.15),
				builder.theme.colors.grass, 3.5)
			mb.cylinder(Vector3(x + 9,-15,z), 8.4, h + 20.5, 7, rock, builder.theme.colors.grass, 5.5)
			continue
		mb.box(Vector3(9, 10, z), Vector3(12, 46, 3), rock.darkened(0.2))
		var water := liquid.lightened(0.32) if j % 2 else liquid
		mb.quad(Vector3(2.8,33.5,z-1.5), Vector3(2.8,33.5,z+1.5),
			Vector3(-1,-2,z+1.5), Vector3(-1,-2,z-1.5), water)
		mb.box(Vector3(2.9, 33.5, z), Vector3(1.0,0.5,3.0), foam)
		for k in 3:
			mb.cylinder(Vector3(-1.6 + cos(k + j), -1, z + k - 1), 1.55,
				2.8 + sin(j * 3.7 + k), 6, foam, foam.lightened(0.5), 0.65)
	_instance(mb.commit(), xf)
	_water_frame = xf
	mb = MeshBuilder.new()
	mb.box(Vector3.ZERO, Vector3(0.24, 3, 0.5), MeshBuilder.emissive(foam))
	var streak := mb.commit()
	for i in 19:
		_water.append(_instance(streak, xf.translated_local(Vector3(0, i, i - 9))))


func _volcano(builder: TrackBuilder, end: float) -> void:
	for i in 14:
		var s := end * 0.38 + i * 63
		var side := -1 if _path.curvature_at(s) > 0 else 1
		var xf := _path.flat_frame_at(s, side * 186)
		if not builder.clear_site(xf.origin, s, 132):
			continue
		var mb := MeshBuilder.new()
		var fire := MeshBuilder.emissive(Color("ff6326"))
		mb.cylinder(Vector3.DOWN * 62, 128, 165, 16, Color("633347"), fire, 22)
		mb.cylinder(Vector3.UP * 103.1, 21, 3, 16, fire, fire, 19)
		for j in 12:
			var ray := Vector3.RIGHT.rotated(Vector3.UP, j * TAU / 12)
			var edge := ray * 23 + Vector3.UP * 103
			var w := ray.cross(Vector3.UP) * 4.0
			mb.tri(edge - w, edge + w, edge + (ray * 0.68 + Vector3.DOWN) * (42 + j % 4 * 17), fire)
		_instance(mb.commit(), xf)
		_crater = xf.origin + Vector3.UP * 105
		mb = MeshBuilder.new()
		mb.box(Vector3.ZERO, Vector3(4, 7, 4), fire, MeshBuilder.emissive(Color("fff645")), false)
		var rock := mb.commit()
		for j in 24:
			_lava.append(_instance(rock, Transform3D(Basis.IDENTITY, _crater)))
		return
