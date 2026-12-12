class_name TyreTracks
extends RefCounted
## A rolling strip of road in half-metre rows. Store the last contact time
## so tracks fill back in without having to repaint the whole strip each tick.
## Only nearby cars write to it, and only nearby pavement samples it.

const WIDTH := 192
const ROWS := 512
const RANGE_M := 56.0
var _stamps := Image.create_empty(WIDTH, ROWS, false, Image.FORMAT_RF)
var _texture: ImageTexture
var _last := {}
var _path: RoadPath
var _changed := false


func begin(path: RoadPath) -> void:
	if _path == path:
		return
	_path = path
	_last.clear()
	_stamps.fill(Color(-100.0, 0.0, 0.0))
	_changed = true


func stamp(car: CarBody, seconds: float) -> void:
	var hit := car.hit
	if not car.grounded or hit.flags & (RoadPath.Flag.TUNNEL | RoadPath.Flag.FORD | RoadPath.Flag.DIRT):
		_last.erase(car)
		return
	# Offset to the rear axle, including the sideways step during a drift.
	var rear := -car.forward() * car.spec.wheelbase * 0.5
	var lat := hit.lat + rear.dot(hit.right_h)
	var s := hit.s + rear.dot(hit.fwd)
	var point := Vector2(lat, s)
	var prev: Vector2 = _last.get(car, point)
	_last[car] = point
	if point.distance_squared_to(prev) > 9.0:
		prev = point
	var steps := maxi(1, ceili(point.distance_to(prev) * 2.2))
	var scale := WIDTH * 0.25 / hit.half_width
	for i in range(1, steps + 1):
		var at := prev.lerp(point, float(i) / steps)
		var row := posmod(floori(at.y * 2.0), ROWS)
		for side: float in [-1.0, 1.0]:
			var x := floori(WIDTH * 0.5 + (at.x + side * car.spec.width * 0.39) * scale)
			if x > 0 and x < WIDTH - 1:
				_stamps.fill_rect(Rect2i(x - 1, row, 3, 1), Color(seconds, 0.0, 0.0))
				_changed = true


func upload(mat: ShaderMaterial) -> void:
	if not _changed:
		return
	if _texture == null:
		_texture = ImageTexture.create_from_image(_stamps)
		mat.set_shader_parameter("tracks", _texture)
	else:
		_texture.update(_stamps)
	_changed = false
