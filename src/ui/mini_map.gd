class_name MiniMap
extends Control
## North-up course outline with a dot per car. The player is the larger
## yellow marker; the start line is a short white tick.

var world: RaceWorld
var driver: RaceWorld.Entrant
var _pts := PackedVector2Array()
var _min := Vector2.ZERO
var _scale := 1.0
var _built_size := Vector2.ZERO


func _rebuild() -> void:
	var path := world.path
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for v in path.pos:
		mn = mn.min(Vector2(v.x, v.z))
		mx = mx.max(Vector2(v.x, v.z))
	var extent := maxf(mx.x - mn.x, mx.y - mn.y)
	_scale = (minf(size.x, size.y) - 20.0) / maxf(extent, 1.0)
	_min = mn - Vector2((extent - (mx.x - mn.x)) * 0.5, (extent - (mx.y - mn.y)) * 0.5)
	_pts.clear()
	var i := 0
	while i < path.count:
		_pts.push_back(_to_map(path.pos[i]))
		i += 6
	if path.closed:
		_pts.push_back(_pts[0])
	_built_size = size


func _to_map(p: Vector3) -> Vector2:
	return (Vector2(p.x, p.z) - _min) * _scale + Vector2(10.0, 10.0)


func _draw() -> void:
	if world == null or world.path == null:
		return
	if _built_size != size or _pts.is_empty():
		_rebuild()
	if _pts.size() < 2 or size.y < 10.0:
		return
	var u := size.y / 200.0
	draw_polyline(_pts, Color(0, 0, 0, 0.55), 9.0 * u, true)
	draw_polyline(_pts, Color(UiKit.INK, 0.85), 3.5 * u, true)
	var sp := _to_map(world.path.pos[0])
	var sf := world.path.right_h[0]
	var tick := Vector2(sf.x, sf.z) * 7.0 * u
	draw_line(sp - tick, sp + tick, UiKit.KERB, 3.0 * u)
	for e in world.entrants:
		if e.is_player:
			continue
		var p := _to_map(e.body.pos)
		draw_circle(p, 4.6 * u, Color(0, 0, 0, 0.7))
		draw_circle(p, 3.2 * u, UiKit.INK)
	if world.grid != null:
		if driver == null:
			_shared_markers(u)
			return
		# Draw the local driver last so a close pack cannot hide their dot.
		for e in world.drivers:
			if e != driver:
				_marker(e, u)
		_marker(driver, u * 1.42)
		return
	var pp := _to_map(world.player.body.pos)
	draw_circle(pp, 7.0 * u, Color(0, 0, 0, 0.8))
	draw_circle(pp, 5.2 * u, UiKit.SIGNAL)


func _marker(e: RaceWorld.Entrant, u: float) -> void:
	var at := _to_map(e.body.pos)
	var radius := 7.0 * u
	draw_circle(at, radius + 2, UiKit.OUTLINE)
	draw_circle(at, radius, LocalGrid.COLOURS[e.number - 1])


## Keep all three numbers legible in a tight pack. A short leader points
## back to the car's actual position when its label needs to move.
func _shared_markers(u: float) -> void:
	var placed: Array[Vector2] = []
	var radius := minf(9.0 * u, 10.0)
	for e in world.drivers:
		var at := _to_map(e.body.pos)
		var point := at
		var col: Color = LocalGrid.COLOURS[e.number - 1]
		for i in 9:
			if i > 0:
				point = at + Vector2.from_angle((i - 1) * TAU / 8.0) * radius * 2.45
			if not Rect2(Vector2.ZERO, size).grow(-radius).has_point(point):
				continue
			var clear := true
			for other in placed:
				if point.distance_to(other) < radius * 2.2:
					clear = false
					break
			if clear:
				break
		placed.append(point)
		if point != at:
			draw_line(at, point, col, 2.0 * u)
	for i in placed.size():
		var point := placed[i]
		draw_circle(point, radius + 1, UiKit.OUTLINE)
		draw_circle(point, radius, LocalGrid.COLOURS[i])
		UiKit.draw_text(self, point + Vector2(0, radius * 0.56), str(i + 1), roundi(radius * 1.45), UiKit.ASPHALT, 1, null, 0)
