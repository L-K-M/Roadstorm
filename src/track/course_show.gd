class_name CourseShow
extends Node3D
## Moving scenery belongs to the track root, so unloading a Coast branch
## also takes its aircraft, trains and breakable furniture out of the scene.

const JETS := ["Palm Bay", "Sunrise Shore", "Sunset Bay", "Harbor Lights", "Midnight Freeway"]
const TRAINS := ["Neon City", "Alpine Ring", "Green Valley", "Harvest Road", "Metro Dusk",
	"Alpine Pass", "Lakeside Glow", "Midnight Freeway", "Mesa Run"]
const VOLCANOES := ["Red Rock", "Red Canyon", "Desert Moon", "Sunset Bay"]
const TOWER_S := 156.0
const TRAIN_LAT := -18.0

var _path: RoadPath
var _boards: Array[MeshInstance3D] = []
var _aircraft: MeshInstance3D
var _rotor: MeshInstance3D
var _crossing := 0.0
var _flight_time := -INF
var _water: Array[MeshInstance3D] = []
var _water_frame: Transform3D
var _train: Array[MeshInstance3D] = []
var _train_time := -1.0
var _blades: Array[MeshInstance3D] = []
var _lava: Array[MeshInstance3D] = []
var _crater := Vector3.ZERO
var _clock := 0.0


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

	mb = MeshBuilder.new()
	_crossing = 310.0 if _path.closed or _path.course == "Sunrise Shore" else 510.0
	while _path.flags[_path.sample_index_at(_crossing)] & RoadPath.Flag.TUNNEL:
		_crossing += 60.0
	var xf := _path.flat_frame_at(_crossing)
	xf.origin.y += 14.0
	if _path.course in JETS:
		ShowVehicles.jet(mb)
		_aircraft = _instance(mb.commit(), xf)
	else:
		ShowVehicles.helicopter(mb)
		_aircraft = _instance(mb.commit(), xf)
		mb = MeshBuilder.new()
		ShowVehicles.rotor(mb)
		_rotor = _instance(mb.commit(), xf.translated_local(Vector3.UP * ShowVehicles.ROTOR_HEIGHT))
	_aircraft.rotate_y(-PI / 2.0)
	_aircraft.hide()
	if _rotor != null:
		_rotor.hide()
	if _path.course in TRAINS:
		_railway()
	_set_pieces(builder)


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


func update_race(delta: float, s: float, speed: float) -> void:
	_clock += delta
	var gap := _path.delta_s(s, _crossing)
	var jet := _rotor == null
	# Lead the player by about 55 m at the crossing, then let the pilot
	# fly away independently even if the driver brakes or turns around.
	if _flight_time == -INF and gap >= 0.0 and gap < 220.0:
		_flight_time = -maxf(0.0, gap - 55.0) / maxf(38, speed)
		_aircraft.show()
		if _rotor != null:
			_rotor.show()
	if _flight_time != -INF:
		_flight_time += delta
		var t := _flight_time
		var xf := _path.flat_frame_at(_crossing)
		var height := 10.0 + 4.2 * t * t if jet else 9.0 + sin(t * 1.8) * 2 + t * t
		xf.origin += xf.basis.x * t * (78.0 if jet else 19.0) + Vector3.UP * height
		xf.basis = xf.basis * Basis(Vector3.UP, -PI * 0.5) * Basis(Vector3.RIGHT, clampf(t * 0.12, -0.32, 0.42))
		_aircraft.transform = xf
		if _rotor != null:
			_rotor.transform = xf.translated_local(Vector3.UP * ShowVehicles.ROTOR_HEIGHT)
			_rotor.rotate_object_local(Vector3.UP, _clock * 32.0)
		if t > 12.0:
			_aircraft.hide()
			if _rotor != null:
				_rotor.hide()
			if gap < 0.0 or gap > 300.0:
				_flight_time = -INF
	if not _train.is_empty():
		_move_train(delta, _path.delta_s(s, _path.jump_s))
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


func _move_train(delta: float, gap: float) -> void:
	if _train_time < 0.0 and gap < 108.0 and gap > 0.0:
		_train_time = 0.0
	if _train_time < 0.0:
		return
	_train_time += delta
	for i in _train.size():
		var x := _train_time * 69.0 - 108.0 - i * 20.0
		_train[i].visible = x > -108 and x < 216
		if _train[i].visible:
			var xf := _path.flat_frame_at(_path.jump_s + x, TRAIN_LAT)
			xf.origin.y += 4.5
			_train[i].transform = xf
	if _train_time > 7.0 and gap < 0:
		_train_time = -1.0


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
		var blue := Color("7adcec") if j % 2 else Color("3cb4dc")
		mb.quad(Vector3(2.8,33.5,z-1.5), Vector3(2.8,33.5,z+1.5),
			Vector3(-1,-2,z+1.5), Vector3(-1,-2,z-1.5), blue)
		mb.box(Vector3(2.9, 33.5, z), Vector3(1.0,0.5,3.0), Color("e6ffff"))
		for k in 3:
			mb.cylinder(Vector3(-1.6 + cos(k + j), -1, z + k - 1), 1.55,
				2.8 + sin(j * 3.7 + k), 6, Color("bbfaff"), Color("f0ffff"), 0.65)
	_instance(mb.commit(), xf)
	_water_frame = xf
	mb = MeshBuilder.new()
	mb.box(Vector3.ZERO, Vector3(0.24, 3, 0.5), MeshBuilder.emissive(Color("b4ffff")))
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
