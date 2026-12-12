class_name RaceEffects
extends Node3D
## One batch of world-space fragments and a lens pass below the instruments.
## A private random stream keeps rendering frequency out of race simulation.

const CAPACITY := 768
const LENS := preload("res://src/render/afterburn.gdshader")

class Fragment:
	var pos: Vector3
	var velocity: Vector3
	var size: Vector3
	var gravity: float
	var color: Color
	var life: float

var world: RaceWorld
var _rng := RandomNumberGenerator.new()
var _batch := MultiMesh.new()
var _pool: Array[Fragment] = []
var _next := 0
var _exhaust := MeshInstance3D.new()
var _lens := ShaderMaterial.new()
var _overlay := ColorRect.new()
var _streaks := Control.new()
var _burn := 0.0
var _warp := 0.0
var _field: Precipitation
var _gusts: Precipitation
var _effect := CircuitWeather.Effect.NONE
var _splash := Color("cdfaff")
var _dust := Color("edab5f")
var _glass := WeatherLens.new()
var _tracks := TyreTracks.new()
var _lamps := PackedVector4Array()
var _lamp_count := 0
var _speed := 0.0


func _ready() -> void:
	_rng.seed = 239
	_lamps.resize(8)
	if world.path.closed:
		if world.theme.has("cascade"):
			_splash = world.theme.cascade.lightened(0.52)
		_effect = CircuitWeather.FORECAST[world.track_def.id][0]
		world._sky_mat.set_shader_parameter("effect", _effect)
		if CircuitWeather.has_gusts(_effect):
			_gusts = Precipitation.new(_effect)
			add_child(_gusts)
		if CircuitWeather.DEPOSITS.has(_effect):
			_dust = CircuitWeather.DEPOSITS[_effect]
			WorldLook.world_material().set_shader_parameter("deposit", Vector3(_dust.r, _dust.g, _dust.b))
	# Coloured dust and underwater plumes replace the usual field.
	if _gusts == null or (not CircuitWeather.DEPOSITS.has(_effect) and _effect != CircuitWeather.Effect.BUBBLES):
		_field = Precipitation.new()
		add_child(_field)
	var mb := MeshBuilder.new()
	mb.box(Vector3.ZERO, Vector3.ONE, Color.WHITE, Color.WHITE, false)
	_batch.transform_format = MultiMesh.TRANSFORM_3D
	_batch.use_colors = true
	_batch.mesh = mb.commit()
	_batch.instance_count = CAPACITY
	_batch.visible_instance_count = 0
	for i in CAPACITY:
		_pool.append(Fragment.new())
	var spray := MultiMeshInstance3D.new()
	spray.multimesh = _batch
	spray.material_override = WorldLook.world_material()
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spray)
	# Two faceted exhaust plumes with bright cores. Attach to the
	# interpolated model so a frame between ticks cannot detach the flames.
	mb = MeshBuilder.new()
	for side: int in [-1, 1]:
		var base := Vector3(side * 0.62, 0.33, 0.0)
		for i in 6:
			var a := Vector3.UP.rotated(Vector3.BACK, i * TAU / 6.0)
			var b := Vector3.UP.rotated(Vector3.BACK, (i + 1) * TAU / 6.0)
			var rim := base + Vector3.BACK * 0.75
			mb.quad(base + a * 0.12, base + b * 0.12, rim + b * 0.22, rim + a * 0.22,
				MeshBuilder.emissive(Color("e2ffff")))
			mb.tri(rim + a * 0.22, rim + b * 0.22, base + Vector3.BACK * 2.4,
				MeshBuilder.emissive(Color("16cdff") if i % 2 else Color("3870ff")))
	_exhaust.mesh = mb.commit()
	_exhaust.material_override = WorldLook.world_material()
	_exhaust.position.z = world.player.body.spec.length * 0.45
	_exhaust.hide()
	world.player.node.add_child(_exhaust)
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	_lens.shader = LENS
	_overlay.material = _lens
	for control: Control in [_overlay, _streaks]:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
		control.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer.add_child(control)
	_streaks.draw.connect(_draw_streaks)
	layer.add_child(_glass)


func _emit(at: Vector3, v: Vector3, size: Vector3, color: Color, life: float, gravity: float) -> void:
	var bit := _pool[_next]
	_next = (_next + 1) % CAPACITY
	bit.pos = at
	bit.velocity = v
	bit.size = size
	bit.color = color
	bit.life = life
	bit.gravity = gravity


func spark(at: Vector3, v: Vector3, size: Vector3, color: Color, life: float, gravity: float) -> void:
	_emit(at, v, size, MeshBuilder.emissive(color), life, gravity)


func burst(at: Vector3, velocity: Vector3) -> void:
	for i in 26:
		var v := Vector3(_rng.randf_range(-9, 9), _rng.randf_range(2, 12), _rng.randf_range(-9, 9))
		_emit(at, v + velocity * 0.48, Vector3(0.42, 0.12, 0.22),
			Color("ff6526") if i % 2 else Color("fff8d8"), 0.82, 26.0)


## Rotor wash first flattens against the road, then curls up and out.
## Lift the local surface rather than spraying brown dust over a ford.
func rotor_wash(s: float, lat: float) -> void:
	var path := world.path
	var flags := path.flags[path.sample_index_at(s)]
	var spray := (flags & RoadPath.Flag.FORD) != 0 or (world.weather.cover.y > 0.15 and not (flags & RoadPath.Flag.DIRT))
	var frame := path.frame_at(s, lat)
	for side: float in [-1.0, 1.0]:
		var angle := _rng.randf_range(-1.2, 1.2)
		var out := (frame.basis.z * cos(angle) + frame.basis.x * sin(angle)) * side
		var at := frame.origin + out * _rng.randf_range(0.6, 2.0) + frame.basis.y * 0.25
		var v := out * _rng.randf_range(7, 15) + Vector3.UP * _rng.randf_range(1.4, 4.8)
		var size := _rng.randf_range(0.18, 0.56)
		var col := Color("eca863") if world.weather.cover.z > 0.1 else Color("d5b684")
		if spray:
			col = Color("ddfaff")
			size *= 0.65
		_emit(at, v, Vector3(size, size, size * 1.6), col.lightened(_rng.randf_range(0, 0.24)), 0.72, 6.0)


func rail_sparks(frame: Transform3D) -> void:
	var shoe := frame * Vector3(1.24, 0.35, -5.2)
	for i in 8:
		var v := frame.basis * Vector3(_rng.randf_range(3, 8), _rng.randf_range(2, 6), _rng.randf_range(5, 16))
		var light := MeshBuilder.emissive(Color("ff9739") if i % 2 else Color("ffef9b"))
		_emit(shoe, v, Vector3(0.09, 0.09, 0.58), light, 0.4, 19.0)


func _trails(b: CarBody) -> void:
	if b.speed < 6.0:
		return
	var wet := b.hit.flags & RoadPath.Flag.FORD
	var loose := b.surface >= CarBody.Surface.SHOULDER
	for side: float in [-1.0, 1.0]:
		var out := b.right() * side
		var at := b.pos - b.forward() * b.spec.length * 0.46 + out * 0.75 + Vector3.UP * 0.25
		if b.boosting or b.exit_drive > 0.0:
			var flame := MeshBuilder.emissive(Color("42ceff") if _rng.randf() < 0.5 else Color("f4fcff"))
			_emit(at, b.vel * 0.45, Vector3(0.22, 0.18, 0.85), flame, 0.13, 0.0)
		if not b.grounded:
			continue
		var v := b.vel * 0.32 + out * _rng.randf_range(1.0, 5.0)
		if wet:
			for i in 3:
				var splash := v + out * i + Vector3.UP * _rng.randf_range(2, 8)
				_emit(at, splash, Vector3(0.13, 0.24, 0.16), _splash, 0.48, 21.0)
		elif not (b.hit.flags & (RoadPath.Flag.TUNNEL | RoadPath.Flag.DIRT)) and world.weather.cover.length_squared() > 0.003:
			_spray(b, at, v, out)
		elif loose or b.drifting or b.landing > 0.4:
			_emit(at, v + Vector3.UP * 1.9, Vector3.ONE * _rng.randf_range(0.28, 0.58),
				Color("eaa666") if loose else Color("e4e7f0"), 0.46, 2.0)
	if b.scraping > 0.4:
		_emit(b.impact_point + Vector3.UP * 0.35, b.vel * 0.4 + Vector3.UP * _rng.randf_range(1, 6),
			Vector3(0.06, 0.06, 0.48), MeshBuilder.emissive(Color("ffb026")), 0.3, 18.0)


func _spray(b: CarBody, at: Vector3, v: Vector3, out: Vector3) -> void:
	var layer := world.weather.cover
	var amount := layer.x + layer.y + layer.z
	if _rng.randf() > amount * clampf(b.speed / 46.0, 0.0, 1.0):
		return
	var powder := layer.y + layer.z > layer.x
	var tint := Color("eef9ff") if layer.y > layer.z else _dust
	if not powder:
		tint = Color("96c4e6")
	for i in 3:
		var width := _rng.randf_range(0.025, 0.094) if powder else _rng.randf_range(0.016, 0.046)
		var size := Vector3(width, width * 0.7, width * (1.8 if powder else 6.0))
		var lift := _rng.randf_range(0.6, 3.9) * (1.55 if b.drifting else 1.0)
		var spray := v * _rng.randf_range(0.7, 1.65) + out * _rng.randf_range(-0.8, 3.0)
		_emit(at + out * _rng.randf_range(-0.14, 0.14), spray + Vector3.UP * lift, size,
			MeshBuilder.emissive(tint.darkened(_rng.randf_range(0.0, 0.34))), 0.26, 12.0 if powder else 18.0)


func _physics_process(delta: float) -> void:
	if world.phase == RaceWorld.Phase.INTRO:
		return
	var leave_tracks := world.weather.cover.y + world.weather.cover.z > 0.001
	if leave_tracks:
		_tracks.begin(world.path)
	for e in world.entrants:
		if e.body.pos.distance_squared_to(world.player.body.pos) > 6400.0:
			continue
		_trails(e.body)
		if leave_tracks and e.body.pos.distance_squared_to(world.player.body.pos) < TyreTracks.RANGE_M ** 2:
			_tracks.stamp(e.body, world.race_time)
	if world is CoastRun:
		for vehicle in (world as CoastRun).traffic:
			if vehicle.stage != null and vehicle.body.pos.distance_squared_to(world.player.body.pos) < 6400.0:
				_trails(vehicle.body)
				if leave_tracks and vehicle.stage.path == world.path:
					_tracks.stamp(vehicle.body, world.race_time)
	for bit in _pool:
		if bit.life > 0.0:
			bit.life -= delta
			bit.velocity.y -= bit.gravity * delta
			bit.pos += bit.velocity * delta


func _process(delta: float) -> void:
	var b := world.player.body
	_speed = clampf((b.speed - 52.0) / 36.0, 0.0, 1.0)
	var power := world.kart != null and b.modifiers.thrust >= 17
	_burn = move_toward(_burn, 1.0 if b.boosting or power else 0.0, delta * 5.0)
	_exhaust.visible = (_burn > 0.05 or b.exit_drive > 0.0) and not power
	_exhaust.scale.z = maxf(0.3, _burn) * (1.0 + 0.18 * sin(world.race_time * 41.0))
	_update_weather(delta)
	var shift := 0.0
	if world.kart != null:
		var slot := world.player.items
		if slot.active == KartItems.Kind.SPACE_FOLD:
			shift = 1.0 if slot.age < 0.5 else 0.0
		elif slot.active == KartItems.Kind.TIME_WARP or slot.hit == KartItems.Kind.TIME_WARP:
			shift = 0.48
	_warp = move_toward(_warp, shift, delta * 5)
	_overlay.visible = _burn > 0.0 or _warp > 0.0
	_lens.set_shader_parameter("warp", _warp)
	_lens.set_shader_parameter("burn", _burn)
	_streaks.queue_redraw()
	var n := 0
	for bit in _pool:
		if bit.life <= 0.0:
			continue
		var axes := Basis.IDENTITY
		if bit.velocity.length_squared() > 0.01 and absf(bit.velocity.normalized().y) < 0.99:
			axes = Basis.looking_at(bit.velocity, Vector3.UP)
		if bit.gravity > 24.0:
			axes = axes.rotated(Vector3.RIGHT, bit.life * 17.0)
		var scale_factor := minf(1.0, bit.life * 10.0)
		_batch.set_instance_transform(n, Transform3D(axes.scaled_local(bit.size * scale_factor), bit.pos))
		_batch.set_instance_color(n, bit.color)
		n += 1
	_batch.visible_instance_count = n


func _draw_streaks() -> void:
	var size := _streaks.size
	var t := world.race_time
	var power := maxf(_speed * 0.52, _burn)
	var u := size.y / 720.0
	for i in int(54 * power):
		var ray := Vector2.from_angle(i * 2.4) * size
		var at := size * Vector2(0.5, 0.46) + ray * (0.36 + fmod(t * 1.9 + i * 0.073, 0.34))
		_streaks.draw_line(at, at + ray * 0.12 * power, Color(0.77, 0.97, 1, 0.52 * power), maxf(1, u * 2))


func _update_weather(delta: float) -> void:
	var weather := world.weather
	var air := weather.air
	var strength := air.x + air.y + air.z
	var b := world.player.body
	var seconds := world.race_time + Engine.get_physics_interpolation_fraction() * RaceWorld.TICK
	if _gusts != null:
		_gusts.update_field(world, seconds)
	if _field != null:
		_field.update_field(world, seconds)
	var downpour := world.kart != null and world.player.items.hit == KartItems.Kind.STORM_CALLER
	var lens_air := Vector3.RIGHT if downpour else air
	_glass.advance(delta, Vector3.ZERO if b.hit.flags & RoadPath.Flag.TUNNEL else lens_air, b.speed, world.camera.view)
	var mat := WorldLook.world_material()
	var sky := world._sky_mat
	mat.set_shader_parameter("weather_air", air)
	mat.set_shader_parameter("cover", weather.cover)
	sky.set_shader_parameter("storm", strength)
	sky.set_shader_parameter("seconds", seconds)
	_tracks.upload(mat)
	if strength > 0.0 or weather.cover != Vector3.ZERO:
		var rain := Vector3(0.42, 0.55, 0.68)
		var mist := rain.lerp(Vector3(0.76, 0.84, 0.92), air.y).lerp(Vector3(0.96, 0.63, 0.31), air.z)
		if CircuitWeather.DEPOSITS.has(_effect):
			mist = Vector3(_dust.r, _dust.g, _dust.b) * 0.85
		elif _effect == CircuitWeather.Effect.BUBBLES:
			mist = Vector3(0.03, 0.54, 0.72)
		# The blended ambient light follows the Coast Run dusk transition.
		var ambient: Color = mat.get_shader_parameter("sky_ambient")
		var night := 1.0 - smoothstep(0.32, 0.64, ambient.g)
		mist *= Vector3.ONE.lerp(Vector3(0.41, 0.43, 0.62), night)
		mat.set_shader_parameter("mist", mist)
		mat.set_shader_parameter("seconds", seconds)
		sky.set_shader_parameter("mist", mist)
	if weather.cover.x <= 0.0:
		return
	_lamp_count = 0
	for e in world.entrants:
		_add_lamps(e.node)
	if world is CoastRun:
		for v in (world as CoastRun).traffic:
			if v.stage != null:
				_add_lamps(v.node)
	mat.set_shader_parameter("lamp_count", _lamp_count)
	mat.set_shader_parameter("tail_lamps", _lamps)


func _add_lamps(car: CarNode) -> void:
	if _lamp_count >= _lamps.size() or not car.body.grounded:
		return
	var xf := car.global_transform
	if xf.origin.distance_squared_to(world.camera.global_position) > 6400.0:
		return
	var tail := xf.origin + xf.basis.z * car.body.spec.length * 0.48
	var back := xf.basis.z * (0.88 if car.body.brake > 0.1 else (0.38 if car.lights_on else 0.18))
	_lamps[_lamp_count] = Vector4(tail.x, tail.z, back.x, back.z)
	_lamp_count += 1
