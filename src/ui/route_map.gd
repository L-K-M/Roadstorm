class_name RouteMap
extends Control
## Coast Run map: the five levels of stages as a pyramid read left to right,
## the route driven so far, the stage being driven and the two branches that
## the next fork offers.


var run: CoastRun


func _node_pos(level: int, index: int) -> Vector2:
	var levels := StageGenerator.LEVELS
	var pad := size.y * 0.08
	var dx := (size.x - pad * 2.0) / float(levels - 1)
	var dy := (size.y - pad * 2.0) / float(levels - 1)
	return Vector2(pad + float(level) * dx, size.y * 0.5 + (float(index) - float(level) * 0.5) * dy)


func _draw() -> void:
	if run == null or run.stage == null or size.y < 10.0:
		return
	var u := size.y / 200.0
	var levels := StageGenerator.LEVELS
	var shade := Color(0, 0, 0, 0.55)
	for lv in levels - 1:
		for i in lv + 1:
			for k in 2:
				var a := _node_pos(lv, i)
				var b := _node_pos(lv + 1, i + k)
				draw_line(a, b, shade, 5.0 * u, true)
				draw_line(a, b, Color(UiKit.DIM, 0.55), 2.0 * u, true)
	var route: Array = run.route
	for r in range(1, route.size()):
		var a := _node_pos(route[r - 1][0], route[r - 1][1])
		var b := _node_pos(route[r][0], route[r][1])
		draw_line(a, b, shade, 9.0 * u, true)
		draw_line(a, b, UiKit.INK, 4.0 * u, true)
	var cur_l := run.stage.level
	var cur_i := run.stage.index
	for lv in levels:
		for i in lv + 1:
			var p := _node_pos(lv, i)
			var current := lv == cur_l and i == cur_i
			var visited := route.has([lv, i])
			var option := lv == cur_l + 1 and (i == cur_i or i == cur_i + 1)
			var r := (9.0 if current else 6.5) * u
			var fill := Color(UiKit.ASPHALT, 0.9)
			var edge := Color(UiKit.DIM, 0.8)
			if current:
				fill = UiKit.SIGNAL
				edge = UiKit.OUTLINE
			elif visited:
				fill = UiKit.INK
				edge = UiKit.OUTLINE
			elif option:
				edge = UiKit.SIGNAL
			_diamond(p, r + 2.0 * u, edge)
			_diamond(p, r, fill)


func _diamond(p: Vector2, r: float, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		p + Vector2(0.0, -r), p + Vector2(r, 0.0), p + Vector2(0.0, r), p + Vector2(-r, 0.0),
	]), col)
