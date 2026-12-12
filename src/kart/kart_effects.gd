class_name KartEffects
extends Node3D
## Meshes are shared within one race. Only fields in sight need scene
## nodes. Emission uses RaceEffects' bounded world-space particle pool.

const K := KartItems.Kind
const SKIN := preload("res://src/kart/phase.gdshader")

var _world: RaceWorld
var _crystals: Array[Array] = []
var _fields: Dictionary[KartCourse.Zone, MeshInstance3D] = {}
var _field_mesh := {}
var _auras := {}
var _cars: Array[MeshInstance3D] = []
var _skins: Dictionary[bool, ShaderMaterial] = {}
var _original := {}
var _rng := RandomNumberGenerator.new()
var _lamp_color := PackedVector3Array()
var _lamp_at := PackedVector3Array()
var _showers := PackedVector2Array()


func _init(world: RaceWorld) -> void:
	_world = world


func _ready() -> void:
	_rng.seed = 7451
	_showers.resize(8)
	WorldLook.world_material().set_shader_parameter("circuit_length", _world.path.length)
	_lamp_at.resize(8)
	_lamp_color.resize(8)
	for hot in [false, true]:
		var skin := ShaderMaterial.new()
		skin.shader = SKIN
		skin.set_shader_parameter("molten", hot)
		_skins[hot] = skin
	var gems := [KartMesh.crystal(false), KartMesh.crystal(true)]
	var pads := [KartMesh.pad(false), KartMesh.pad(true)]
	for gate in _world.kart.course.gates:
		var row := []
		for lane in gate.lanes:
			var pad := _instance(pads[int(gate.gold)])
			pad.transform = _world.path.frame_at(gate.s, lane)
			var crystal := _instance(gems[int(gate.gold)], pad)
			row.append(crystal)
		_crystals.append(row)
	for e in _world.entrants:
		var effect := _instance(null, e.node.visual_root)
		effect.hide()
		_cars.append(effect)
	_world.kart.pickup.connect(_burst)
	_world.kart.fired.connect(_burst)


func _instance(mesh: ArrayMesh, parent: Node3D = self) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = WorldLook.world_material()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


func _process(_delta: float) -> void:
	var clock := _world.race_time
	var player := _world.player
	for i in _crystals.size():
		var gate := _world.kart.course.gates[i]
		var near_row := absf(_world.path.delta_s(player.body.hit.s, gate.s)) < 360
		var taken := _world.kart.course.row_number(i, player.progress) <= player.items.last_gate
		for crystal: MeshInstance3D in _crystals[i]:
			crystal.get_parent().visible = near_row and not taken
			if not near_row or taken:
				continue
			var phase: float = clock * 3 + crystal.get_parent().position.x * 0.07
			crystal.position.y = 1.52 + 0.14 * sin(phase)
			crystal.rotation = Vector3(0, 0.48 * sin(phase * 0.77), 0.1 * cos(phase))
	for skin in _skins.values():
		skin.set_shader_parameter("seconds", clock)
	var n := 0
	for i in _cars.size():
		var e := _world.entrants[i]
		_car(e, _cars[i])
		if e.items.active != K.NONE and n < _lamp_at.size() and e.body.pos.distance_squared_to(player.body.pos) < 6400:
			var tint := KartItems.tint(e.items.active)
			var pos := e.node.global_position
			_lamp_at[n] = pos
			_lamp_color[n] = Vector3(tint.r, tint.g, tint.b)
			n += 1
	var mat := WorldLook.world_material()
	mat.set_shader_parameter("power_count", n)
	if n > 0:
		mat.set_shader_parameter("power_pos", _lamp_at)
		mat.set_shader_parameter("power_light", _lamp_color)
	_update_zones(clock)


func _update_zones(clock: float) -> void:
	var player := _world.player
	var rain := 0
	for z in _fields.keys():
		if z.left <= 0 or absf(_world.path.delta_s(player.body.hit.s, z.s)) > 320:
			_fields[z].queue_free()
			_fields.erase(z)
	for z in _world.kart.course.zones:
		if z.left <= 0 or absf(_world.path.delta_s(player.body.hit.s, z.s)) > 320:
			continue
		if not _fields.has(z):
			if not _field_mesh.has(z.kind):
				_field_mesh[z.kind] = KartMesh.field(z.kind)
			_fields[z] = _instance(_field_mesh[z.kind])
		var mesh := _fields[z]
		mesh.visible = (z.spent & (1 << player.number)) == 0
		var frame := _world.path.frame_at(z.s, z.lat)
		match z.kind:
			K.SPORE_BLOOM:
				frame.origin.y += 0.26 * sin(clock * 4 + z.s)
			K.SPACE_FOLD:
				var center := frame.basis.y * 1.65
				frame.basis = frame.basis.rotated(-frame.basis.z, clock * 3)
				frame.origin += center - frame.basis.y * 1.65
			K.AVALANCHE:
				frame.origin.y += sin(clock * 22) * 0.22
			K.STORM_CALLER:
				frame.origin.y += 0.68 * sin(clock * 3)
				if rain < _showers.size():
					_showers[rain] = Vector2(z.s, minf(1, z.left * 4))
					rain += 1
			K.AURORA, K.SLIPSTREAM_EXPRESS:
				frame.origin.y += z.owner * 0.005
				frame.basis = frame.basis.scaled_local(Vector3(0.88 + 0.12 * sin(clock * 12 - z.s * 0.18), 1, 1))
			K.FROST_TRAIL, K.MOLTEN_HEART:
				frame.origin.y += z.owner * 0.003
		mesh.transform = frame.scaled_local(Vector3.ONE * minf(1, z.left * 4))
	var mat := WorldLook.world_material()
	mat.set_shader_parameter("rain_count", rain)
	if rain > 0:
		mat.set_shader_parameter("rain_zones", _showers)
		mat.set_shader_parameter("seconds", clock)


func _car(e: RaceWorld.Entrant, mesh: MeshInstance3D) -> void:
	var kind := e.items.active
	var t := e.items.age
	var root := e.node.visual_root
	var bumper := e.is_player and _world.camera.view == ChaseCamera.View.BUMPER
	var surf := kind == K.REEF_BREAK and not bumper
	root.position.y = 0.78 + 0.16 * sin(t * 6) if surf else 0.0
	if kind in [K.GHOST_DRIVE, K.MOLTEN_HEART]:
		if not _original.has(root):
			var materials := {}
			for part: MeshInstance3D in root.get_children():
				if part != mesh:
					materials[part] = part.material_override
			_original[root] = materials
		for part: MeshInstance3D in _original[root]:
			part.material_override = _skins[kind == K.MOLTEN_HEART]
	elif _original.has(root):
		for part: MeshInstance3D in _original[root]:
			part.material_override = _original[root][part]
		_original.erase(root)
	mesh.visible = kind != K.NONE and not bumper
	if not mesh.visible:
		return
	if not _auras.has(kind):
		_auras[kind] = KartMesh.aura(kind)
	mesh.mesh = _auras[kind]
	mesh.transform = Transform3D.IDENTITY
	match kind:
		K.SHIELD, K.TIME_WARP, K.KING_TIDE, K.BLOSSOM_WIND, K.CANOPY_RUSH:
			mesh.rotation.y = t * (4 if kind == K.BLOSSOM_WIND else 1.8)
		K.AFTERBURNER, K.MARS_THRUSTERS:
			mesh.position.z = e.body.spec.length / 2 - 2.05
			mesh.scale.z = 1.0 + sin(t * 50) * 0.1
		K.SKY_LANTERNS:
			mesh.position.y = 0.26 * sin(t * 3)
		K.NEON_RELAY:
			mesh.scale.x = 1.0 + maxf(0, sin(t * TAU / 1.2)) * 0.5
	mesh.scale *= minf(1, e.items.left * 5)


func _burst(kind: KartItems.Kind) -> void:
	var b := _world.player.body
	for i in 32:
		var dir := Vector3.RIGHT.rotated(Vector3.FORWARD, i * TAU / 32)
		var normal := b.right() * dir.x + Vector3.UP * dir.y
		var tint := KartItems.tint(kind) if i % 3 else Color.WHITE
		_world.effects.spark(b.pos + Vector3.UP + normal, normal * 9 + b.vel * 0.86,
			Vector3(0.09, 0.09, 0.65), tint, 0.45, 5)


func _physics_process(_delta: float) -> void:
	var player := _world.player
	for e in _world.entrants:
		if e.body.pos.distance_squared_to(player.body.pos) > 8100:
			continue
		var kind := e.items.active
		if kind == K.NONE:
			continue
		var b := e.body
		var col := KartItems.tint(kind)
		var spray := kind in [K.BLOSSOM_WIND, K.CANOPY_RUSH, K.REEF_BREAK, K.KING_TIDE, K.CLOUD_NINE]
		for side: int in [-1, 1]:
			var p := b.pos + b.right() * side + Vector3.UP * 0.32 - b.forward() * 1.55
			var v := b.vel * 0.64 + b.right() * side * _rng.randf_range(1, 4)
			if spray:
				v.y += _rng.randf_range(1, 6)
				_world.effects.spark(p, v, Vector3(0.15, 0.08, 0.21), col.lightened(_rng.randf()), 0.68, 10)
			else:
				_world.effects.spark(p, v, Vector3(0.06, 0.06, 1.3), col, 0.26, 0)
	for z in _world.kart.course.zones:
		if z.kind != K.STORM_CALLER or absf(_world.path.delta_s(player.body.hit.s, z.s)) > 150:
			continue
		if fmod(z.left, 0.73) < RaceWorld.TICK:
			var strike := z.s + _rng.randf_range(-27, 27)
			if not _world.path.flags[_world.path.sample_index_at(strike)] & RoadPath.Flag.TUNNEL:
				_lightning(_world.path.frame_at(strike, _rng.randf_range(-6, 6)))
		for i in 22:
			var s := z.s + _rng.randf_range(-z.reach, z.reach)
			if _world.path.flags[_world.path.sample_index_at(s)] & RoadPath.Flag.TUNNEL:
				continue
			var p := _world.path.point_at(s, _rng.randf_range(-8, 8), 7.5)
			_world.effects.spark(p, Vector3(1, -26, 0), Vector3(0.045, 0.045, 1.35), Color("acd4ff"), 0.29, 0)


func _lightning(frame: Transform3D) -> void:
	var start := frame.origin
	for i in 7:
		var end := frame * Vector3(_rng.randf_range(-1.2, 1.2), (i + 1) * 1.35, _rng.randf_range(-0.6, 0.6))
		var ray := end - start
		_world.effects.spark((start + end) * 0.5, ray * 0.1, Vector3(0.18, 0.18, ray.length() + 0.1), Color.WHITE, 0.18, 0)
		start = end
