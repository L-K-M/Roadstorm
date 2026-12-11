class_name RaceEffects
extends Node3D
## One batch of world-space fragments and a lens pass below the instruments.
## A private random stream keeps rendering frequency out of race simulation.

const CAPACITY := 256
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
var _storm := 0.0
var _snow := false
var _dust := false
var _speed := 0.0


func _ready() -> void:
	_rng.seed = 239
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


func _emit(at: Vector3, v: Vector3, size: Vector3, color: Color, life: float, gravity: float) -> void:
	var bit := _pool[_next]
	_next = (_next + 1) % CAPACITY
	bit.pos = at
	bit.velocity = v
	bit.size = size
	bit.color = color
	bit.life = life
	bit.gravity = gravity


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
	var spray := (flags & RoadPath.Flag.FORD) != 0 or (_snow and not (flags & RoadPath.Flag.DIRT))
	var frame := path.frame_at(s, lat)
	for side: float in [-1.0, 1.0]:
		var angle := _rng.randf_range(-1.2, 1.2)
		var out := (frame.basis.z * cos(angle) + frame.basis.x * sin(angle)) * side
		var at := frame.origin + out * _rng.randf_range(0.6, 2.0) + frame.basis.y * 0.25
		var v := out * _rng.randf_range(7, 15) + Vector3.UP * _rng.randf_range(1.4, 4.8)
		var size := _rng.randf_range(0.18, 0.56)
		var col := Color("eca863") if _dust else Color("d5b684")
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
		if wet or (_storm > 0.6 and not _dust and not _snow):
			for i in (3 if wet else 1):
				var splash := v + out * i + Vector3.UP * _rng.randf_range(2, 8)
				_emit(at, splash, Vector3(0.13, 0.24, 0.16), Color("cdfaff"), 0.48, 21.0)
		elif loose or b.drifting or b.landing > 0.4:
			_emit(at, v + Vector3.UP * 1.9, Vector3.ONE * _rng.randf_range(0.28, 0.58),
				Color("eaa666") if loose else Color("e4e7f0"), 0.46, 2.0)
	if b.scraping > 0.4:
		_emit(b.impact_point + Vector3.UP * 0.35, b.vel * 0.4 + Vector3.UP * _rng.randf_range(1, 6),
			Vector3(0.06, 0.06, 0.48), MeshBuilder.emissive(Color("ffb026")), 0.3, 18.0)


func _physics_process(delta: float) -> void:
	if world.phase == RaceWorld.Phase.INTRO:
		return
	for e in world.entrants:
		_trails(e.body)
	for bit in _pool:
		if bit.life > 0.0:
			bit.life -= delta
			bit.velocity.y -= bit.gravity * delta
			bit.pos += bit.velocity * delta


func _process(delta: float) -> void:
	var b := world.player.body
	var course := world.path.course
	_speed = clampf((b.speed - 52.0) / 36.0, 0.0, 1.0)
	_burn = move_toward(_burn, 1.0 if b.boosting else 0.0, delta * 5.0)
	_exhaust.visible = _burn > 0.05 or b.exit_drive > 0.0
	_exhaust.scale.z = maxf(0.3, _burn) * (1.0 + 0.18 * sin(world.race_time * 41.0))
	_snow = course in ["Summit Snow", "Alpine Pass", "Alpine Ring"]
	_dust = course in ["Red Rock", "Red Canyon", "Desert Moon", "Mesa Run"]
	# A moving squall builds and clears within a single lap.
	var wave := sin(world.race_time * 0.142 - 1.8)
	var outside := (b.hit.flags & RoadPath.Flag.TUNNEL) == 0
	_storm = move_toward(_storm, smoothstep(-0.25, 0.8, wave) if outside else 0.0, delta * 4.0)
	_overlay.visible = _burn > 0.0 or _storm > 0.0
	_lens.set_shader_parameter("burn", _burn)
	_lens.set_shader_parameter("storm", _storm)
	_lens.set_shader_parameter("haze", Vector3(1, 0.54, 0.18) if _dust else Vector3(0.48, 0.65, 0.87))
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
	for i in int(200 * _storm):
		var v := 0.7 + fmod(i * 0.374, 0.8)
		var x := fposmod(i * 0.618 - t * v * (0.82 if _dust else 0.15), 1.0)
		var y := fposmod(i * i * 0.371 + t * v * (0.24 if _snow or _dust else 1.5), 1.0)
		var at := size * Vector2(x, y)
		if _snow:
			_streaks.draw_rect(Rect2(at, Vector2.ONE * maxf(2.0, 3 * u * v)), Color(1, 1, 1, 0.86))
		else:
			var streak := Vector2(-17, 3) if _dust else Vector2(-3, 19)
			_streaks.draw_line(at, at + streak * u * v, Color(1, 0.76, 0.47, 0.48) if _dust else Color(0.8, 0.91, 1, 0.48))
