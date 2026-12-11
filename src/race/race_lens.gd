class_name RaceLens
extends CanvasLayer
## One driver's weather, speed streaks and exhaust. The particle batch is
## shared, but a driver in a tunnel or on boost only changes their own lens.

var world: RaceWorld
var body: CarBody
var _exhaust := MeshInstance3D.new()
var _lens := ShaderMaterial.new()
var _overlay := ColorRect.new()
var _streaks := Control.new()
var _burn := 0.0
var _storm := 0.0
var _snow := false
var _dust := false
var _speed := 0.0


func setup(race: RaceWorld, e: RaceWorld.Entrant, plumes: ArrayMesh) -> void:
	layer = 2
	world = race
	body = e.body
	_exhaust.mesh = plumes
	_exhaust.material_override = WorldLook.world_material()
	_exhaust.position.z = e.body.spec.length * 0.45
	_exhaust.hide()
	e.node.add_child(_exhaust)
	_lens.shader = preload("res://src/render/afterburn.gdshader")
	_overlay.material = _lens
	for control: Control in [_overlay, _streaks]:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
		control.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(control)
	_streaks.draw.connect(_draw_streaks)


func _process(delta: float) -> void:
	var b := body
	_speed = clampf((b.speed - 52.0) / 36.0, 0.0, 1.0)
	_burn = move_toward(_burn, 1.0 if b.boosting else 0.0, delta * 5.0)
	_exhaust.visible = _burn > 0.05 or b.exit_drive > 0.0
	_exhaust.scale.z = maxf(0.3, _burn) * (1.0 + 0.18 * sin(world.race_time * 41.0))
	_snow = world.effects.snow
	_dust = world.effects.dust
	var outside := (b.hit.flags & RoadPath.Flag.TUNNEL) == 0
	_storm = move_toward(_storm, RaceEffects.storm_strength(world.race_time) if outside else 0.0, delta * 4.0)
	_overlay.visible = _burn > 0.0 or _storm > 0.0
	_lens.set_shader_parameter("burn", _burn)
	_lens.set_shader_parameter("storm", _storm)
	_lens.set_shader_parameter("haze", Vector3(1, 0.54, 0.18) if _dust else Vector3(0.48, 0.65, 0.87))
	_streaks.queue_redraw()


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
