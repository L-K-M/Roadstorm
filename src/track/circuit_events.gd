class_name CircuitEvents
extends Node3D
## Three different encounters per circuit, one on each of the first three
## laps. Sign of the station chooses the direction of travel. Size is a
## multiplier on the models' ten-metre span.

enum Motion { FLOCK, BANK, CLIMB, FLOAT, ROLL, LINE, SWIM, SWARM, SPIN, DIVE, LIFT, CHASE }

# [model, signed station, motion, count, scale, speed]
const PROGRAM := {
	"Palm Bay": [
		["pelican", 2434, Motion.FLOCK, 7, 0.54, 15],
		["parasail", -3514, Motion.FLOAT, 2, 1.3, 12],
		["seaplane", -1490, Motion.BANK, 1, 2.5, 41]],
	"Red Rock": [
		["condor", -1966, Motion.DIVE, 3, 0.92, 22],
		["glider", 3946, Motion.ROLL, 1, 2.6, 34],
		["paraglider", -526, Motion.FLOAT, 3, 1.1, 10]],
	"Alpine Ring": [
		["gondola", 4078, Motion.LINE, 3, 0.96, 15],
		["snow_goose", 586, Motion.FLOCK, 9, 0.55, 18],
		["rescue_plane", -2038, Motion.CLIMB, 1, 2.2, 44]],
	"Neon City": [
		["neon_bike", -1906, Motion.CHASE, 3, 1.18, 43],
		["dolphin", 4198, Motion.SWIM, 5, 0.91, 21],
		["air_taxi", -370, Motion.LIFT, 2, 1.35, 21]],
	"Sakura Pass": [
		["carp_kite", -766, Motion.SWIM, 5, 1.32, 15],
		["origami_crane", 2206, Motion.FLOCK, 9, 0.65, 16],
		["maglev", -4294, Motion.LINE, 5, 1.9, 61]],
	"Tidekeep": [
		["falcon", 1738, Motion.DIVE, 3, 0.78, 26],
		["pennant", -4126, Motion.BANK, 6, 0.9, 19],
		["airship", 3010, Motion.FLOAT, 1, 3.4, 14]],
	"Lantern Vale": [
		["balloon", 862, Motion.FLOAT, 4, 1.72, 9],
		["monarch", -3670, Motion.SWARM, 24, 0.29, 9],
		["lantern", 4618, Motion.LIFT, 17, 0.46, 7]],
	"Redwood Rush": [
		["hang_glider", -730, Motion.BANK, 3, 1.42, 20],
		["eagle", 3418, Motion.FLOCK, 5, 0.99, 18],
		["biplane", 4354, Motion.ROLL, 1, 1.8, 36]],
	"Solar Salt": [
		["flamingo", 718, Motion.FLOCK, 11, 0.56, 17],
		["sun_disc", -1930, Motion.SPIN, 1, 2.3, 16],
		["solar_wing", 4114, Motion.CLIMB, 3, 1.4, 38]],
	"Moon Reef": [
		["manta", -790, Motion.SWIM, 4, 1.34, 14],
		["bathysphere", 3418, Motion.LIFT, 3, 0.86, 6],
		["submarine", 4654, Motion.BANK, 1, 3.7, 21]],
	"Frostfjord": [
		["whale", 2146, Motion.SWIM, 2, 2.45, 19],
		["probe", -3562, Motion.CHASE, 4, 0.82, 31],
		["research_blimp", -4630, Motion.FLOAT, 1, 3.5, 16]],
	"Cinder Gate": [
		["dragon", -838, Motion.DIVE, 1, 2.7, 29],
		["fire_skull", 3526, Motion.LIFT, 3, 1.05, 12],
		["lava_barge", 4162, Motion.BANK, 1, 3.5, 23]],
	"Ares Port": [
		["lander", -2134, Motion.LIFT, 1, 2.15, 8],
		["firebird", 3670, Motion.CLIMB, 5, 0.98, 31],
		["orbiter", -4750, Motion.ROLL, 1, 2.9, 38]],
	"Cirrus": [
		["sky_ray", 970, Motion.SWIM, 5, 1.45, 18],
		["windmill", -1870, Motion.SPIN, 2, 1.6, 12],
		["sky_liner", 4618, Motion.FLOAT, 1, 3.4, 22]],
	"Sporelight": [
		["luna_moth", 2254, Motion.SWARM, 18, 0.4, 11],
		["seed_pod", -3694, Motion.FLOAT, 9, 0.82, 9],
		["beetle", 4618, Motion.DIVE, 4, 0.84, 24]],
	"Apogee": [
		["satellite", -730, Motion.SPIN, 1, 2.25, 18],
		["jellyfish", 2806, Motion.LIFT, 8, 0.92, 9],
		["shuttle", 4582, Motion.ROLL, 3, 1.72, 51]],
}

var _path: RoadPath
var _actors: Array[MeshInstance3D] = []
var _poses: Array[ArrayMesh] = []
var _cue: Array
var _time := INF
var _frame: Transform3D
var _vortices: Array[MeshInstance3D] = []


func setup(path: RoadPath) -> void:
	_path = path
	for cue: Array in PROGRAM[path.course]:
		if cue[2] == Motion.LINE:
			_crossing(cue)
	if path.course == "Ares Port":
		_dust_devils()


func _instance(mesh: ArrayMesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = WorldLook.world_material()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func start_lap(lap: int) -> void:
	for actor in _actors:
		actor.queue_free()
	_actors.clear()
	_poses.clear()
	var index := lap % 3
	_cue = PROGRAM[_path.course][index]
	_frame = _path.flat_frame_at(absf(_cue[1]))
	_time = -INF
	var mb := MeshBuilder.new()
	var model: String = _cue[0]
	match model:
		"pelican", "condor", "snow_goose", "origami_crane", "falcon", "monarch", "eagle", "flamingo", "manta", "whale", "dragon", "sky_ray", "luna_moth", "firebird", "dolphin", "jellyfish":
			ShowFauna.build(mb, model)
			if model not in ["whale", "dolphin", "jellyfish"]:
				_wingbeats(mb, _cue[2] == Motion.SWARM)
		"parasail", "paraglider", "gondola", "neon_bike", "maglev", "pennant", "lantern", "hang_glider", "sun_disc", "bathysphere", "probe", "fire_skull", "orbiter", "windmill", "beetle", "satellite":
			ShowMachines.build(mb, model)
		_:
			ShowFlyers.build(mb, model)
	if _path.course == "Neon City" or model in ["lantern", "jellyfish"]:
		for i in mb.colors.size():
			mb.colors[i] = MeshBuilder.emissive(mb.colors[i])
	if model == "neon_bike":
		for side: int in [-1, 1]:
			var port := Vector3(side * 1.04, -0.4, 4.86)
			var tip := port + Vector3.BACK * 14
			mb.tri(port + Vector3.UP * 0.26, port + Vector3.DOWN * 0.26, tip, MeshBuilder.emissive(Color("ff32c4")))
			mb.tri(port + Vector3.LEFT * 0.19, port + Vector3.RIGHT * 0.19, tip, MeshBuilder.emissive(Color("83faff")))
	var mesh := mb.commit()
	for i in _cue[3]:
		var actor := _instance(mesh)
		actor.hide()
		_actors.append(actor)


## Bake a short cycle at lap change. Rotate both sides about the shoulder
## and recompute the face normals once, even for a flock of 24.
func _wingbeats(source: MeshBuilder, butterfly: bool) -> void:
	for pose in 9:
		var spread := lerpf(-0.35, 1.24 if butterfly else 0.54, pose / 8.0)
		var mb := MeshBuilder.new()
		var points := source.verts.duplicate()
		for i in points.size():
			var v := points[i]
			if absf(v.x) > 0.72:
				var hinge := Vector3.RIGHT * 0.72 * signf(v.x)
				points[i] = hinge + (v - hinge).rotated(Vector3.BACK, spread * signf(v.x))
		for i in range(0, points.size(), 3):
			mb.tri_raw(points[i], points[i+1], points[i+2], source.colors[i])
		_poses.append(mb.commit())


func update(delta: float, s: float, speed: float, seconds: float) -> void:
	for i in _vortices.size():
		var vortex := _vortices[i]
		vortex.rotation.y = seconds * (1.6 + i * 0.27)
		vortex.scale.x = 1.0 + sin(seconds + i) * 0.25
	if _time == INF:
		return
	var gap := _path.delta_s(s, absf(_cue[1]))
	if _time == -INF and (gap < 0 or gap > 228):
		return
	# Aim for a point well ahead of the bonnet. Once the pass starts
	# even a driver who stops under the crossing sees it play through.
	if _time < -1.0:
		var aim := -maxf(0.0, gap - 65.0) / maxf(34.0, speed)
		_time = aim if _time == -INF else move_toward(_time + delta, aim, delta * 0.62)
	else:
		_time += delta
	if _time > 5:
		_time = INF
		for actor in _actors:
			actor.hide()
		return
	for i in _actors.size():
		_pose(_actors[i], i)


func _pose(actor: MeshInstance3D, i: int) -> void:
	var t := _time
	var direction := signf(_cue[1])
	var motion: Motion = _cue[2]
	var span: float = _cue[4]
	var speed: float = _cue[5]
	var count := _actors.size()
	var row := (i + 1) / 2
	var wing := 1 if i % 2 else -1
	var lane := float(i) - (count - 1) * 0.5
	var phase := t * 2.3 + i * 2.4
	var x := direction * t * speed
	var y := 8.0 + span * 2.7
	var z := 0.0
	var yaw := -direction * PI * 0.5
	var pitch := 0.0
	var roll := 0.0
	var climb := pow(maxf(0.0, absf(t) - 0.44), 2.0)
	match motion:
		Motion.FLOCK:
			x -= direction * row * 6.0
			z = row * wing * 7.0
			y += sin(phase) + row + 2.5 * climb
			roll = sin(phase * 0.5) * 0.31
		Motion.SWARM:
			x += sin(phase) * 8.0
			y = 6.4 + sin(i * 4.1) * 2.2 + cos(phase) * 1.4 + climb * 2.2
			z = lane * 1.75 + cos(phase) * 4
			yaw += 0.7 * sin(phase)
			roll = 0.55 * cos(phase)
		Motion.FLOAT, Motion.LIFT:
			x += lane * minf(19, span * 16.0)
			y += (i % 3) * 5.8 + sin(phase * 0.5) * 1.1
			z = 8 * sin(i * 2.4)
			roll = 0.08 * cos(phase)
			if motion == Motion.LIFT:
				y += pow(maxf(t + 0.65, 0.0), 2.0) * 5.4
				yaw = PI + sin(phase * 0.55) * 0.45
		Motion.LINE:
			x -= lane * direction * (span * 10.4 if _cue[0] == "maglev" else 25)
			y = 12.65 if _cue[0] == "maglev" else 12.0
		Motion.SWIM:
			x -= lane * 12.0 * span
			y += 3 * sin(phase) + absf(lane) * 3.6 + climb * 1.4
			pitch = cos(phase) * 0.28
			z = sin(phase * 0.6) * 6
			roll = 0.23 * sin(phase)
		Motion.SPIN:
			y += 2.0 * cos(phase) + 4.0 * climb
			x += lane * 23
			yaw = PI + 0.32 * sin(phase)
			roll = phase
		Motion.CHASE:
			x = lane * 7 + sin(phase) * 1.8 + direction * speed * t * 0.46
			y = 5.5 + i * 1.4 + 7.0 * climb
			z = t * speed - absf(lane) * 8
			yaw = PI + direction * 0.43
			roll = sin(phase) * 0.48
		Motion.BANK, Motion.CLIMB, Motion.DIVE, Motion.ROLL:
			x -= direction * absf(lane) * 10.0
			z = lane * span * 12.0
			y += absf(lane) * 3.8 + 5.0 * climb
			roll = 0.36 * sin(t * 1.8 + lane * 0.25)
			if _cue[0] == "pennant":
				roll += 1.25
			if motion == Motion.ROLL:
				roll = TAU * smoothstep(-1.1, 0.8, t)
			if motion == Motion.DIVE:
				y += 8.0 * t * t
				pitch = atan(t * 16.0 / speed)
			if motion == Motion.CLIMB:
				y += 14.0 * pow(maxf(0.0, t + 0.32), 2.0)
				pitch = atan(maxf(0, t + 0.32) * 28 / speed)
	var fade := smoothstep(-4.5, -2.8, t) * (1.0 - smoothstep(3.0, 4.95, t))
	if motion == Motion.LINE:
		# A carriage has to stay attached to its rail or cable.
		fade = 1.0 if absf(x) < 170.0 else 0.0
	actor.visible = fade > 0.001
	if not actor.visible:
		return
	if not _poses.is_empty():
		var beat := 19.0 if motion == Motion.SWARM else 5.6
		actor.mesh = _poses[roundi(4.0 + 4.0 * sin(t * beat + i * 2.1))]
	var basis := Basis.from_euler(Vector3(pitch, yaw, roll)).scaled(Vector3.ONE * span * fade)
	actor.transform = _frame * Transform3D(basis, Vector3(x, y, z))


func _crossing(cue: Array) -> void:
	var mb := MeshBuilder.new()
	var rail: bool = cue[0] == "maglev"
	var height := 10.0 if rail else 16.8
	var steel := Color("59536a")
	mb.box(Vector3(0, height, 0), Vector3(360, 1.2 if rail else 0.12, 4 if rail else 0.12), steel, steel, false)
	if rail:
		mb.box(Vector3(0, height, 2.1), Vector3(360, 0.35, 0.25), MeshBuilder.emissive(Color("ffcc79")))
	for side: int in [-1, 1]:
		for x in [26, 94, 173]:
			# The cable is cantilevered clear of the passing cabins.
			var offset := 0.0 if rail else -6.0
			mb.box(Vector3(side * x, height - 38, offset), Vector3(2.6, 76, 3.7), steel)
			if not rail:
				mb.box(Vector3(side * x, height + 0.24, -3), Vector3(0.72, 0.6, 6.6), steel)
	_instance(mb.commit()).transform = _path.flat_frame_at(absf(cue[1]))


func _dust_devils() -> void:
	# Offset open ribbons in a narrowing funnel, with gaps through which
	# the colony stays visible.
	var mb := MeshBuilder.new()
	for i in 85:
		var y := i * 0.91
		var radius := 2.8 + y * 0.16
		var a := i * 2.4
		var p := Vector3(cos(a) * radius + y * 0.16, y, sin(a) * radius)
		var q := p + Vector3(-sin(a) * radius, 1.7, cos(a) * radius)
		mb.quad(p, q, q + Vector3.UP, p + Vector3.UP * 2.1, Color("eda360").darkened(0.08 * (i % 4)))
	var mesh := mb.commit()
	for s in [354, 1602, 2620, 4080]:
		var vortex := _instance(mesh)
		vortex.position = _path.point_at(s, -48, -6)
		_vortices.append(vortex)
