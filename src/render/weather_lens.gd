class_name WeatherLens
extends Control
## Only drops that have hit the glass move in screen space. Keep impacts
## away from the vanishing point, with the instruments on a higher layer.

class Drop:
	var pos: Vector2
	var size: float
	var age := 0.0
	var snow: bool
	var drift: Vector2

const MAX_DROPS := 24
var _drops: Array[Drop] = []
var _rng := RandomNumberGenerator.new()
var _arrival := 0.0
var _view := -1


func _init() -> void:
	_rng.seed = 712
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_FULL_RECT)


func advance(delta: float, air: Vector3, speed: float, view: int) -> void:
	if view != _view:
		_drops.clear()
		_view = view
	var wind := clampf(speed / 65.0, 0.0, 1.0)
	for i in range(_drops.size() - 1, -1, -1):
		var drop := _drops[i]
		drop.age += delta / (2.6 if drop.snow else 1.4)
		if drop.age >= 1.0:
			_drops.remove_at(i)
			continue
		var slide := smoothstep(0.44, 1.0, drop.age) if drop.snow else drop.age
		drop.pos += (drop.drift * wind + Vector2.DOWN * 0.085) * slide * delta
	var rate := (air.x * 12.0 + air.y * 6.0) * (0.32 + wind)
	_arrival += delta * rate
	if _arrival >= 1.0:
		_arrival = fmod(_arrival, 1.0)
		if _drops.size() < MAX_DROPS:
			var drop := Drop.new()
			drop.pos = Vector2(_rng.randf(), _rng.randf())
			if absf(drop.pos.x - 0.5) < 0.28 and drop.pos.y > 0.22:
				drop.pos.x = _rng.randf_range(0.02, 0.21) + (0.77 if _rng.randf() < 0.5 else 0.0)
			drop.snow = _rng.randf() * (air.x + air.y) < air.y
			drop.size = _rng.randf_range(3.2, 7.8) * (1.35 if drop.snow else 1.0)
			drop.drift = (drop.pos - Vector2(0.5, 0.48)) * 0.48
			_drops.append(drop)
	visible = not _drops.is_empty()
	if visible:
		queue_redraw()


func _draw() -> void:
	for drop in _drops:
		var at := (size * drop.pos).round()
		var fade := 1.0 - smoothstep(0.52, 1.0, drop.age)
		var r := drop.size * size.y / 720.0 * (0.6 + 0.4 * fade)
		var rim := Color(0.15, 0.24, 0.38, 0.55 * fade)
		var light := Color(0.94, 1.0, 1.0, 0.87 * fade)
		if drop.snow and drop.age < 0.68:
			# A crystal breaks into a cluster of ice chips, then melts.
			draw_circle(at + Vector2.DOWN * r * 0.22, r, rim)
			draw_circle(at, r * 0.94, Color(0.77, 0.91, 1.0, 0.79 * fade))
			for i in 6:
				var offset := Vector2.from_angle(drop.size + i * 2.4) * r
				var chip := 0.28 + 0.16 * sin(drop.size * i)
				draw_circle(at + offset * (0.45 + i * 0.17), maxf(1.0, r * chip), light)
			draw_circle(at - Vector2.ONE * r * 0.23, r * 0.48, light)
		else:
			draw_circle(at, r, Color(0.52, 0.77, 1.0, 0.23 * fade))
			draw_arc(at, r, 0.18, 3.3, 7, rim, maxf(1.0, r * 0.31))
			draw_arc(at, r * 0.79, 3.6, 5.0, 6, light, maxf(1.0, r * 0.36))
			draw_circle(at + Vector2.ONE * r * 0.32, r * 0.24, light)
