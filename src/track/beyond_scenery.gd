class_name BeyondScenery
extends RefCounted
## Cup-specific destination scenery in local space. The origin is at ground
## level and +z is the road-facing side. All pieces are original procedural
## geometry and write through the caller's MeshBuilder transform unchanged.


static func build(mb: MeshBuilder, kind: String, rng: RandomNumberGenerator) -> void:
	match kind:
		"ares_port_monument":
			_ares_port_monument(mb, rng)
		"ares_port_a":
			_ares_port_a(mb, rng)
		"ares_port_b":
			_ares_port_b(mb, rng)
		"cirrus_monument":
			_cirrus_monument(mb, rng)
		"cirrus_a":
			_cirrus_a(mb, rng)
		"cirrus_b":
			_cirrus_b(mb, rng)
		"sporelight_monument":
			_sporelight_monument(mb, rng)
		"sporelight_a":
			_sporelight_a(mb, rng)
		"sporelight_b":
			_sporelight_b(mb, rng)
		"apogee_monument":
			_apogee_monument(mb, rng)
		"apogee_a":
			_apogee_a(mb, rng)
		"apogee_b":
			_apogee_b(mb, rng)


static func _beam(mb: MeshBuilder, a: Vector3, b: Vector3, width: float, col: Color) -> void:
	var axis := b - a
	if axis.length_squared() < 0.000001:
		return
	var dir := axis.normalized()
	var side := dir.cross(Vector3.FORWARD)
	if side.length_squared() < 0.01:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := dir.cross(side).normalized()
	var u := side * width * 0.5
	var v := up * width * 0.5
	mb.hexahedron([
		a - u - v, a + u - v, a + u + v, a - u + v,
		b - u - v, b + u - v, b + u + v, b - u + v,
	], col, col, false)


static func _tapered(mb: MeshBuilder, center: Vector3, radius: float, height: float, sides: int, side_col: Color, top_col: Color, radius_top: float = -1.0, bottom_col: Color = Color(-1, 0, 0), rot: float = 0.0) -> void:
	var rt := radius if radius_top < 0.0 else radius_top
	var bc := side_col if bottom_col.r < 0.0 else bottom_col
	var y0 := center.y
	var y1 := center.y + height
	for i in sides:
		var a0 := rot + TAU * float(i) / float(sides)
		var a1 := rot + TAU * float(i + 1) / float(sides)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var b0 := center + d0 * radius
		var b1 := center + d1 * radius
		var t0 := Vector3(center.x, y1, center.z) + d0 * rt
		var t1 := Vector3(center.x, y1, center.z) + d1 * rt
		b0.y = y0
		b1.y = y0
		mb.quad(b0, b1, t1, t0, side_col.darkened(0.04) if i % 2 == 1 else side_col)
		if rt > 0.001:
			mb.tri(Vector3(center.x, y1, center.z), t0, t1, top_col)
		if radius > 0.001:
			mb.tri(Vector3(center.x, y0, center.z), b1, b0, bc)


static func _poly_prism(mb: MeshBuilder, radius: float, y0: float, y1: float, sides: int, side_col: Color, top_col: Color, rot: float = 0.0) -> void:
	var poly := PackedVector2Array()
	for i in sides:
		var a := rot + TAU * float(i) / float(sides)
		poly.push_back(Vector2(cos(a) * radius, sin(a) * radius))
	mb.prism(poly, y0, y1, side_col, top_col, true)


static func _dome(mb: MeshBuilder, base: Vector3, radius: float, height: float, sides: int, rings: int, col: Color, underside: Color) -> void:
	var ring_pts: Array = []
	for r in rings + 1:
		var t := float(r) / float(rings)
		var rr: float = radius * cos(t * PI * 0.5)
		var y := base.y + sin(t * PI * 0.5) * height
		var pts: Array[Vector3] = []
		if rr < 0.02:
			pts.push_back(base + Vector3(0.0, height, 0.0))
		else:
			for i in sides:
				var a := TAU * float(i) / float(sides)
				pts.push_back(base + Vector3(cos(a) * rr, y - base.y, sin(a) * rr))
		ring_pts.push_back(pts)
	for r in rings:
		var lo: Array = ring_pts[r]
		var hi: Array = ring_pts[r + 1]
		for i in sides:
			var j := (i + 1) % sides
			var shade := col
			if (i + r) % 3 == 0:
				shade = col.lightened(0.05)
			elif (i + r) % 3 == 1:
				shade = col.darkened(0.04)
			if hi.size() == 1:
				mb.tri(lo[i], lo[j], hi[0], shade)
			else:
				mb.quad(lo[i], lo[j], hi[j], hi[i], shade)
	var edge: Array = ring_pts[0]
	for i in sides:
		var j := (i + 1) % sides
		mb.tri(base, edge[i], edge[j], underside)


static func _irregular_crag(mb: MeshBuilder, rng: RandomNumberGenerator, top_y: float, bottom_y: float, radius: float, col: Color) -> void:
	var sides := 7
	var ys := [bottom_y, lerpf(bottom_y, top_y, 0.38), lerpf(bottom_y, top_y, 0.72), top_y]
	var rs := [radius * 0.18, radius * 0.55, radius * 0.82, radius]
	for s in 3:
		var lo: Array[Vector3] = []
		var hi: Array[Vector3] = []
		var twist := rng.randf_range(-0.16, 0.16) + float(s) * 0.12
		for i in sides:
			var a := twist + TAU * float(i) / float(sides)
			var jr := rng.randf_range(0.86, 1.14)
			lo.push_back(Vector3(cos(a) * rs[s] * jr, ys[s], sin(a) * rs[s] * jr))
			hi.push_back(Vector3(cos(a) * rs[s + 1] * jr, ys[s + 1], sin(a) * rs[s + 1] * jr))
		var bands := [col.darkened(0.14), col, col.lightened(0.06), col.darkened(0.06), col.lightened(0.03), col, col.darkened(0.1)]
		mb.loft([lo, hi], bands)
		for i in sides:
			var j := (i + 1) % sides
			if s == 0:
				mb.tri(Vector3(0.0, ys[s], 0.0), lo[j], lo[i], col.darkened(0.18))
			if s == 2:
				mb.tri(Vector3(0.0, ys[s + 1], 0.0), hi[i], hi[j], col.lightened(0.08))


static func _tiny_tree(mb: MeshBuilder, x: float, y: float, z: float, scale: float, leaf: Color) -> void:
	var trunk := Color("6b4631")
	_tapered(mb, Vector3(x, y, z), 0.12 * scale, 0.85 * scale, 5, trunk, trunk.lightened(0.08), 0.08 * scale, trunk.darkened(0.12))
	mb.cone(Vector3(x, y + 0.55 * scale, z), 0.62 * scale, 1.2 * scale, 6, leaf, 0.15, 0.1)
	mb.cone(Vector3(x, y + 1.25 * scale, z), 0.43 * scale, 0.9 * scale, 6, leaf.lightened(0.08), 0.42, 0.1)


static func _window(mb: MeshBuilder, x: float, y: float, z: float, w: float, h: float, col: Color) -> void:
	mb.box(Vector3(x, y, z), Vector3(w, h, 0.07), col)


static func _deco_crown(mb: MeshBuilder, x: float, y: float, z: float, w: float, col: Color, gold: Color) -> void:
	mb.box(Vector3(x, y + 0.22, z), Vector3(w, 0.45, w), col, col.lightened(0.04), false)
	mb.box(Vector3(x, y + 0.75, z), Vector3(w * 0.72, 0.65, w * 0.72), col, gold, false)
	mb.box(Vector3(x, y + 1.35, z), Vector3(w * 0.45, 0.6, w * 0.45), col, gold.lightened(0.06), false)
	mb.cone(Vector3(x, y + 1.65, z), w * 0.32, 1.2, 4, gold, PI * 0.25, 0.08)


static func _mushroom_cap(mb: MeshBuilder, base: Vector3, radius: float, height: float, col: Color, underside: Color, sides: int = 10, rings: int = 3) -> void:
	_dome(mb, base, radius, height, sides, rings, col, underside)
	for i in sides:
		var a := TAU * float(i) / float(sides)
		var radial := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-radial.z, 0.0, radial.x) * radius * 0.08
		var root := base + radial * radius * 0.18 + Vector3(0.0, -0.08, 0.0)
		var edge := base + radial * radius * 0.9 + Vector3(0.0, -0.18, 0.0)
		mb.tri(root - side, root + side, edge, underside.lightened(0.08))


static func _curl_frond(mb: MeshBuilder, base: Vector3, height: float, phase: float, col: Color) -> void:
	# A narrow double-sided ribbon reads as a luminous curling fern without
	# spending solid-beam triangles on every roadside repetition.
	var points: Array[Vector3] = [base]
	var steps := 5
	for i in steps:
		var t := float(i + 1) / float(steps)
		var curl := phase + t * PI * 1.35
		points.push_back(base + Vector3(cos(curl) * 0.45 * t, height * t, sin(curl) * 0.45 * t))
	for i in steps:
		var tangent := (points[i + 1] - points[i]).normalized()
		var side := tangent.cross(Vector3.UP)
		if side.length_squared() < 0.01:
			side = Vector3.RIGHT
		side = side.normalized() * 0.09 * (1.0 - float(i) / float(steps) * 0.5)
		mb.quad(points[i] - side, points[i] + side, points[i + 1] + side, points[i + 1] - side, col)
	var tip := points[steps]
	mb.tri(tip + Vector3(-0.12, 0.0, 0.0), tip + Vector3(0.12, 0.0, 0.0), tip + Vector3(0.0, 0.22, 0.0), MeshBuilder.emissive(col.lightened(0.18)))


static func _solar_panel(mb: MeshBuilder, center: Vector3, width: float, height: float, angle: float, col: Color) -> void:
	var right := Vector3(cos(angle), 0.0, sin(angle)) * width * 0.5
	var up := Vector3(0.0, height * 0.5, 0.0)
	var n := Vector3(-sin(angle), 0.0, cos(angle)) * 0.06
	var c := center
	mb.hexahedron([
		c - right - up - n, c + right - up - n, c + right - up + n, c - right - up + n,
		c - right + up - n, c + right + up - n, c + right + up + n, c - right + up + n,
	], col, col.lightened(0.04), false)
	for f in [-0.5, 0.5]:
		_beam(mb, c - up * 0.9 + right * f, c + up * 0.9 + right * f, 0.06, Color("d7e4ef"))


static func _ares_port_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var concrete := Color("aaa79d")
	var concrete_dark := Color("85827a")
	var rocket := Color("f4f1e6")
	var rocket_shade := Color("d9d5ca")
	var orange := Color("e86b32")
	var metal := Color("59616b")
	var rust := Color("9c5138")
	var silver := Color("cfd6d8")
	var glass := MeshBuilder.emissive(Color("7ee8ff"))
	_poly_prism(mb, 24.0, -4.5, 0.15, 10, concrete_dark, concrete, 0.1)
	_poly_prism(mb, 18.5, 0.12, 0.48, 10, concrete, Color("c5c1b6"), 0.1)
	# Main launch vehicle, segmented like a heavyweight cargo stack.
	_tapered(mb, Vector3(-4.0, 0.3, -1.0), 4.1, 2.2, 10, metal, metal.lightened(0.04), 3.8, metal.darkened(0.12))
	_tapered(mb, Vector3(-4.0, 2.4, -1.0), 3.45, 12.0, 10, rocket, rocket.lightened(0.04), 3.45, rocket_shade)
	_tapered(mb, Vector3(-4.0, 14.4, -1.0), 3.45, 12.0, 10, orange, orange.lightened(0.05), 3.45, orange.darkened(0.1))
	_tapered(mb, Vector3(-4.0, 26.4, -1.0), 3.45, 13.0, 10, rocket, rocket.lightened(0.05), 3.25, rocket_shade)
	_tapered(mb, Vector3(-4.0, 39.4, -1.0), 3.25, 11.5, 10, silver, silver.lightened(0.06), 2.6, silver.darkened(0.12))
	mb.cone(Vector3(-4.0, 50.9, -1.0), 2.65, 8.3, 10, rocket.lightened(0.03), 0.0, 0.05)
	_tapered(mb, Vector3(-4.0, 58.4, -1.0), 0.45, 4.6, 8, orange, orange.lightened(0.1), 0.12, orange.darkened(0.1))
	for side in [-1.0, 1.0]:
		var bx: float = -4.0 + side * 4.6
		_tapered(mb, Vector3(bx, 0.3, -1.0), 1.55, 2.0, 8, metal, metal.lightened(0.05), 1.4, metal.darkened(0.14))
		_tapered(mb, Vector3(bx, 2.2, -1.0), 1.35, 22.0, 8, rocket_shade, rocket, 1.15, rocket_shade.darkened(0.1))
		mb.cone(Vector3(bx, 24.2, -1.0), 1.2, 3.8, 8, orange, 0.0, 0.08)
		_tapered(mb, Vector3(bx, 0.1, -1.0), 1.7, 1.1, 8, Color("3d4148"), Color("777f88"), 1.1, Color("272a30"))
	# Flame trench and blackened exhaust opening facing the road.
	mb.box(Vector3(-4.0, -0.05, 6.0), Vector3(8.5, 0.45, 14.0), concrete_dark, concrete_dark.lightened(0.04), false)
	mb.box(Vector3(-4.0, 0.22, 5.6), Vector3(4.5, 0.16, 9.5), Color("2e2d31"), Color("242328"), false)
	# Gantry tower: two rows of legs, cross braces, lift shaft and service arms.
	var gx := 7.5
	var gz := -2.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(gx + sx * 2.1, -4.0, gz + sz * 2.1), Vector3(gx + sx * 1.25, 62.0, gz + sz * 1.25), 0.55, rust)
	for level in range(0, 61, 6):
		var y := float(level)
		var w := lerpf(2.1, 1.25, y / 62.0)
		for zoff in [-w, w]:
			_beam(mb, Vector3(gx - w, y, gz + zoff), Vector3(gx + w, y + 2.6, gz + zoff), 0.22, metal)
			_beam(mb, Vector3(gx + w, y, gz + zoff), Vector3(gx - w, y + 2.6, gz + zoff), 0.22, metal)
		for xoff in [-w, w]:
			_beam(mb, Vector3(gx + xoff, y, gz - w), Vector3(gx + xoff, y + 2.6, gz + w), 0.18, metal.darkened(0.08))
		if level > 0:
			mb.box(Vector3(gx, y, gz), Vector3(w * 2.5, 0.28, w * 2.5), metal.darkened(0.05), metal, false)
	mb.box(Vector3(gx + 2.55, 29.0, gz), Vector3(1.5, 56.0, 2.4), Color("717981"), Color("89919a"), false)
	for y in [12.0, 24.0, 36.0, 47.0]:
		_beam(mb, Vector3(gx - 1.2, y, gz), Vector3(-1.0, y + 0.35, -1.0), 0.65, rust.lightened(0.06))
		_beam(mb, Vector3(gx - 1.2, y + 0.8, gz + 0.7), Vector3(-0.7, y + 0.8, -0.3), 0.22, metal)
		mb.box(Vector3(-0.55, y + 0.4, -0.7), Vector3(0.7, 0.9, 1.5), orange.darkened(0.04), orange, false)
	# Silver habitat dome with a projecting airlock on the road side.
	_dome(mb, Vector3(-14.0, 0.3, 8.5), 6.4, 5.2, 10, 4, silver, silver.darkened(0.18))
	_tapered(mb, Vector3(-14.0, -1.8, 8.5), 6.75, 2.1, 10, concrete_dark, concrete, 6.45, concrete_dark.darkened(0.12))
	mb.box(Vector3(-14.0, 1.45, 15.2), Vector3(3.3, 2.9, 2.1), silver.darkened(0.05), silver, false)
	mb.box(Vector3(-14.0, 1.05, 16.32), Vector3(1.55, 2.1, 0.12), Color("26343e"))
	for x in [-16.2, -11.8]:
		_window(mb, x, 2.8, 14.72, 0.9, 0.55, glass)
	# Tracking dish on a concrete pier, tilted up but legible from the road.
	_tapered(mb, Vector3(12.5, -4.0, 9.0), 3.2, 6.2, 8, concrete_dark, concrete, 2.55, concrete_dark.darkened(0.1))
	_beam(mb, Vector3(12.5, 2.1, 9.0), Vector3(12.5, 9.0, 9.0), 0.7, metal)
	var dish_c := Vector3(12.5, 10.0, 9.7)
	var dish_col := Color("e3e6df")
	for ring in 3:
		var rr: float = [2.0, 3.7, 5.2][ring]
		var depth: float = [0.9, 0.42, 0.0][ring]
		for i in 10:
			var a0 := TAU * float(i) / 10.0
			var a1 := TAU * float(i + 1) / 10.0
			var p0 := dish_c + Vector3(cos(a0) * rr, sin(a0) * rr, depth)
			var p1 := dish_c + Vector3(cos(a1) * rr, sin(a1) * rr, depth)
			var q0 := dish_c + Vector3(cos(a0) * (rr - 1.7), sin(a0) * (rr - 1.7), depth + 0.46)
			var q1 := dish_c + Vector3(cos(a1) * (rr - 1.7), sin(a1) * (rr - 1.7), depth + 0.46)
			if ring == 0:
				mb.tri(dish_c + Vector3(0.0, 0.0, 1.25), p0, p1, dish_col.darkened(0.05))
			else:
				mb.quad(q0, q1, p1, p0, dish_col if i % 2 == 0 else dish_col.darkened(0.07))
	_beam(mb, dish_c + Vector3(0.0, 0.0, 1.2), dish_c + Vector3(0.0, 0.0, 6.0), 0.18, metal)
	mb.box(dish_c + Vector3(0.0, 0.0, 6.1), Vector3(0.75, 0.75, 0.75), glass, Color(-1, 0, 0), false)


static func _ares_port_a(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var metal := Color("7b838b")
	var white := Color("e9e7dc")
	var orange := Color("e66a32")
	_tapered(mb, Vector3(0.0, -4.0, 0.0), 3.2, 4.7, 8, Color("858279"), Color("aaa79d"), 2.85, Color("67645e"))
	_tapered(mb, Vector3(0.0, 0.65, 0.0), 2.0, 5.2, 8, white, white.lightened(0.05), 1.82, white.darkened(0.1), rng.randf() * TAU)
	_tapered(mb, Vector3(0.0, 5.85, 0.0), 1.82, 2.5, 8, orange, orange.lightened(0.06), 1.55, orange.darkened(0.1), 0.2)
	mb.box(Vector3(0.0, 2.6, 2.02), Vector3(2.4, 1.0, 0.08), MeshBuilder.emissive(Color("76e8ff")))
	_beam(mb, Vector3(-2.3, 0.0, 1.6), Vector3(-1.0, 7.9, 0.8), 0.15, metal)
	_beam(mb, Vector3(2.3, 0.0, 1.6), Vector3(1.0, 7.9, 0.8), 0.15, metal)
	_beam(mb, Vector3(-1.1, 7.8, 0.8), Vector3(1.1, 7.8, 0.8), 0.18, metal)
	mb.box(Vector3(0.0, 8.0, 0.8), Vector3(1.0, 0.45, 0.45), MeshBuilder.emissive(Color("ffb13d")))


static func _ares_port_b(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var concrete := Color("9c9990")
	var metal := Color("59616b")
	var red := Color("d94b3d")
	_tapered(mb, Vector3(0.0, -4.0, 0.0), 2.6, 4.8, 8, concrete.darkened(0.08), concrete, 2.25, concrete.darkened(0.18))
	mb.box(Vector3(0.0, 2.0, 0.0), Vector3(0.7, 4.2, 0.7), metal, metal.lightened(0.05), false)
	var head := Vector3(0.0, 4.65, 0.25)
	for ring in 2:
		var rr: float = [1.25, 2.05][ring]
		var depth: float = [0.32, 0.0][ring]
		for i in 8:
			var a0 := rng.randf_range(-0.015, 0.015) + TAU * float(i) / 8.0
			var a1 := TAU * float(i + 1) / 8.0
			var p0 := head + Vector3(cos(a0) * rr, sin(a0) * rr, depth)
			var p1 := head + Vector3(cos(a1) * rr, sin(a1) * rr, depth)
			if ring == 0:
				mb.tri(head + Vector3(0.0, 0.0, 0.65), p0, p1, Color("e2e4dc"))
			else:
				var inner0 := head + Vector3(cos(a0) * 1.25, sin(a0) * 1.25, 0.32)
				var inner1 := head + Vector3(cos(a1) * 1.25, sin(a1) * 1.25, 0.32)
				mb.quad(inner0, inner1, p1, p0, Color("e2e4dc") if i % 2 == 0 else Color("c9cdc4"))
	_beam(mb, head + Vector3(0.0, 0.0, 0.55), head + Vector3(0.0, 0.0, 2.5), 0.08, metal)
	mb.box(head + Vector3(0.0, 0.0, 2.55), Vector3(0.3, 0.3, 0.3), MeshBuilder.emissive(red), Color(-1, 0, 0), false)
	for x in [-1.8, 1.8]:
		_beam(mb, Vector3(x, 0.2, -1.2), Vector3(0.0, 3.5, 0.0), 0.12, metal.darkened(0.08))


static func _cirrus_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var white := Color("f6f1dd")
	var marble := Color("e7e0ca")
	var gold := Color("e2b23f")
	var gold_hot := MeshBuilder.emissive(Color("ffd36a"))
	var rock := Color("8d86a8")
	var glass := MeshBuilder.emissive(Color("93e8ff"))
	var leaf := Color("58a85d")
	# Main floating crag, closed underneath and tapering to a point.
	_irregular_crag(mb, rng, 22.0, 5.0, 17.0, rock)
	_poly_prism(mb, 16.5, 21.7, 23.0, 10, marble.darkened(0.05), marble, 0.08)
	_poly_prism(mb, 14.2, 23.0, 24.1, 10, gold.darkened(0.08), gold, 0.08)
	# Stepped art-deco city ring.
	var tower_specs := [
		[-9.5, -2.5, 4.2, 12.0], [-6.0, -7.0, 3.5, 16.0], [0.0, -8.5, 4.0, 20.0],
		[6.3, -6.2, 3.6, 15.0], [9.5, -1.5, 4.4, 12.5], [5.8, 5.0, 3.4, 17.5],
		[-4.8, 5.7, 3.8, 14.5], [-10.0, 3.4, 3.1, 10.5],
	]
	for spec in tower_specs:
		var x: float = spec[0]
		var z: float = spec[1]
		var w: float = spec[2]
		var h: float = spec[3]
		mb.box(Vector3(x, 24.0 + h * 0.5, z), Vector3(w, h, w), white, marble.lightened(0.04), false)
		for stripe in [-0.32, 0.32]:
			mb.box(Vector3(x + stripe * w, 24.0 + h * 0.52, z + w * 0.515), Vector3(0.18, h * 0.82, 0.08), gold)
		for yy in [27.0, 31.0, 35.0]:
			if yy < 24.0 + h - 1.5:
				_window(mb, x, yy, z + w * 0.535, w * 0.42, 0.75, glass)
		_deco_crown(mb, x, 24.0 + h, z, w * 1.05, marble, gold)
	# Central suspended minaret, the tallest silhouette.
	_tapered(mb, Vector3(0.0, 24.0, 0.0), 3.0, 24.0, 8, white, marble.lightened(0.06), 2.25, marble.darkened(0.08), PI / 8.0)
	for y in [29.0, 36.0, 43.0]:
		_tapered(mb, Vector3(0.0, y, 0.0), 3.25, 0.7, 8, gold, gold.lightened(0.08), 3.05, gold.darkened(0.12), PI / 8.0)
	_tapered(mb, Vector3(0.0, 48.0, 0.0), 2.25, 10.0, 8, white, white.lightened(0.06), 1.55, marble.darkened(0.08), PI / 8.0)
	_tapered(mb, Vector3(0.0, 58.0, 0.0), 2.0, 1.2, 8, gold, gold.lightened(0.08), 1.85, gold.darkened(0.1), PI / 8.0)
	mb.cone(Vector3(0.0, 59.2, 0.0), 1.85, 7.0, 8, white.lightened(0.03), PI / 8.0, 0.06)
	_tapered(mb, Vector3(0.0, 65.7, 0.0), 0.32, 5.5, 6, gold, gold_hot, 0.08, gold.darkened(0.1))
	for i in 8:
		var a := TAU * float(i) / 8.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		var p0 := dir * 2.7 + Vector3(0.0, 47.0, 0.0)
		var p1 := dir * 5.8 + Vector3(0.0, 38.5, 0.0)
		var p2 := dir * 2.25 + Vector3(0.0, 39.0, 0.0)
		mb.tri(p0, p1, p2, gold.lightened(0.03))
	# Suspended gold keel beneath the city.
	_tapered(mb, Vector3(0.0, 10.0, 0.0), 1.0, 12.0, 8, gold.darkened(0.04), gold, 2.7, gold.darkened(0.18), PI / 8.0)
	for y in [30.0, 39.0, 50.0]:
		_window(mb, 0.0, y, 2.65 if y < 48.0 else 1.95, 0.9, 1.5, glass)
	# Satellite islands with tiny trees, all closed underneath.
	var isles := [
		[-21.0, 17.0, 7.0, 4.3], [19.0, 15.5, 4.0, 3.8], [12.5, 25.5, -11.0, 3.1],
	]
	for spec in isles:
		var x: float = spec[0]
		var y: float = spec[1]
		var z: float = spec[2]
		var r: float = spec[3]
		var save := mb.xform
		mb.xform = save * Transform3D(Basis.IDENTITY, Vector3(x, 0.0, z))
		_irregular_crag(mb, rng, y, y - r * 1.35, r, rock.darkened(0.04))
		_poly_prism(mb, r * 0.86, y - 0.25, y + 0.28, 8, Color("71985d"), Color("7fb66a"), 0.2)
		_tiny_tree(mb, -r * 0.25, y + 0.28, 0.0, 1.15, leaf)
		_tiny_tree(mb, r * 0.28, y + 0.28, r * 0.18, 0.85, leaf.lightened(0.08))
		mb.xform = save
	# Fine gold suspension fins linking the nearest islands to the city.
	for target in [Vector3(-17.0, 18.8, 5.5), Vector3(16.0, 17.3, 3.2)]:
		_beam(mb, Vector3(target.x * 0.55, 22.8, target.z * 0.55), target, 0.2, gold_hot)


static func _cirrus_a(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var rock := Color("8d86a8")
	var gold := Color("e2b23f")
	_irregular_crag(mb, rng, 3.2, -1.8, 4.2, rock)
	_poly_prism(mb, 3.65, 3.0, 3.55, 8, Color("729d61"), Color("85b86c"), 0.1)
	_tiny_tree(mb, -0.8, 3.55, 0.15, 1.35, Color("58a85d"))
	_tiny_tree(mb, 1.1, 3.55, -0.5, 0.9, Color("65b86a"))
	_tapered(mb, Vector3(1.55, 3.55, 1.15), 0.48, 2.4, 6, Color("f6f1dd"), Color("f6f1dd").lightened(0.05), 0.34, Color("d9d2bc"), 0.1)
	_tapered(mb, Vector3(1.55, 5.95, 1.15), 0.58, 0.32, 6, gold, gold.lightened(0.08), 0.52, gold.darkened(0.12), 0.1)
	mb.cone(Vector3(1.55, 6.27, 1.15), 0.52, 1.35, 6, Color("f6f1dd"), 0.2, 0.08)


static func _cirrus_b(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var white := Color("f6f1dd")
	var gold := Color("e2b23f")
	_irregular_crag(mb, rng, 2.3, -2.5, 3.4, Color("8880a2"))
	_tapered(mb, Vector3(0.0, 2.25, 0.0), 1.7, 0.6, 8, gold.darkened(0.05), gold, 1.6, gold.darkened(0.16), PI / 8.0)
	mb.box(Vector3(0.0, 4.1, 0.0), Vector3(2.2, 3.2, 2.2), white, white.lightened(0.04), false)
	for x in [-0.72, 0.72]:
		mb.box(Vector3(x, 4.15, 1.14), Vector3(0.18, 2.5, 0.07), gold)
	_window(mb, 0.0, 4.35, 1.16, 0.75, 1.0, MeshBuilder.emissive(Color("93e8ff")))
	_deco_crown(mb, 0.0, 5.7, 0.0, 2.35, white, gold)
	for i in 4:
		var a := PI * 0.25 + TAU * float(i) / 4.0
		var d := Vector3(cos(a), 0.0, sin(a))
		mb.tri(d * 1.0 + Vector3(0.0, 5.4, 0.0), d * 2.35 + Vector3(0.0, 3.0, 0.0), d * 0.85 + Vector3(0.0, 3.0, 0.0), gold.lightened(0.02))


static func _sporelight_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var stem := Color("d7c5e8")
	var stem_dark := Color("aa93c8")
	var violet := Color("8a55c8")
	var magenta := Color("c65bd8")
	var cap_hi := Color("e083ef")
	var underside := MeshBuilder.emissive(Color("b76cff"))
	var window := MeshBuilder.emissive(Color("ffe37a"))
	var leaf := Color("5b3f91")
	# Palace stem, rooted deep in the mycelium floor.
	_tapered(mb, Vector3(0.0, -4.0, 0.0), 8.0, 6.5, 10, stem_dark, stem, 6.8, Color("6f5790"), 0.1)
	_tapered(mb, Vector3(0.0, 2.2, 0.0), 6.6, 19.0, 10, stem, stem.lightened(0.06), 5.2, stem_dark.darkened(0.08), 0.1)
	_tapered(mb, Vector3(0.0, 21.0, 0.0), 5.2, 16.0, 10, stem.lightened(0.03), stem.lightened(0.08), 4.0, stem_dark, 0.1)
	# Buttress roots and glowing mycelium strands.
	for i in 8:
		var a := TAU * float(i) / 8.0
		var d := Vector3(cos(a), 0.0, sin(a))
		_beam(mb, d * 2.8 + Vector3(0.0, 2.0, 0.0), d * 10.8 + Vector3(0.0, -0.4, 0.0), 1.0, stem_dark.darkened(0.04))
		_beam(mb, d * 9.8 + Vector3(0.0, 0.05, 0.0), d * 14.5 + Vector3(0.0, 0.0, 0.0), 0.16, MeshBuilder.emissive(Color("d86cff")))
	# Grand glowing palace cap and stepped crown.
	_mushroom_cap(mb, Vector3(0.0, 35.5, 0.0), 18.5, 10.5, magenta, underside)
	_dome(mb, Vector3(0.0, 44.0, 0.0), 9.5, 6.2, 10, 3, cap_hi, cap_hi.darkened(0.18))
	_tapered(mb, Vector3(0.0, 49.8, 0.0), 2.2, 4.6, 8, stem, stem.lightened(0.08), 1.35, stem_dark, 0.2)
	mb.cone(Vector3(0.0, 54.4, 0.0), 2.0, 5.8, 8, magenta.lightened(0.1), 0.2, 0.1)
	mb.box(Vector3(0.0, 60.2, 0.0), Vector3(0.55, 0.55, 0.55), MeshBuilder.emissive(Color("ff8cff")), Color(-1, 0, 0), false)
	# Windows spiral around the stem, with the largest facades toward +z.
	for row in 7:
		var y := 7.0 + float(row) * 3.7
		var radius := lerpf(6.0, 4.35, y / 34.0)
		for k in 3:
			var a := TAU * (float(k) / 3.0) + float(row) * 0.35
			var x := sin(a) * (radius + 0.05)
			var z := cos(a) * (radius + 0.05)
			var size := 0.75 if k != 0 else 1.05
			mb.box(Vector3(x, y, z), Vector3(size, 1.25, 0.08), window)
	# Satellite mushrooms and bridges.
	var shrooms := [
		[-17.0, 0.0, 3.0, 3.0, 15.0, 7.2], [16.0, 0.0, -4.0, 2.5, 12.5, 6.4], [11.5, 0.0, 12.5, 1.8, 9.0, 5.0],
	]
	for spec in shrooms:
		var x: float = spec[0]
		var z: float = spec[2]
		var r: float = spec[3]
		var h: float = spec[4]
		var cr: float = spec[5]
		_tapered(mb, Vector3(x, -4.0, z), r * 1.25, 4.5, 8, stem_dark, stem, r, stem_dark.darkened(0.1), rng.randf() * TAU)
		_tapered(mb, Vector3(x, 0.2, z), r, h, 8, stem, stem.lightened(0.05), r * 0.72, stem_dark, 0.1)
		_mushroom_cap(mb, Vector3(x, h + 0.1, z), cr, cr * 0.52, violet if x < 0.0 else magenta.darkened(0.06), underside)
		_beam(mb, Vector3(x * 0.72, h * 0.72, z * 0.72), Vector3(x * 0.25, h * 0.78 + 5.0, z * 0.25), 0.75, stem_dark.lightened(0.04))
		_beam(mb, Vector3(x * 0.72, h * 0.72 + 0.6, z * 0.72), Vector3(x * 0.25, h * 0.78 + 5.6, z * 0.25), 0.16, MeshBuilder.emissive(Color("d86cff")))
	# Low enchanted forest silhouettes inside the monument plot.
	for i in 10:
		var a := TAU * float(i) / 10.0 + 0.18
		var rr: float = 20.0 + float(i % 3) * 2.3
		var x := cos(a) * rr
		var z := sin(a) * rr
		var h := 4.0 + float((i * 7) % 5)
		_tapered(mb, Vector3(x, -4.0, z), 0.45, h + 4.0, 5, Color("4d3478"), Color("68489c"), 0.18, Color("3a285d"), a)
		mb.cone(Vector3(x, h, z), 1.25, 3.3, 6, leaf.lightened(float(i % 3) * 0.04), a, 0.1)
	for i in 12:
		var a := TAU * float(i) / 12.0 + 0.1
		var rr: float = 7.0 + float(i % 4) * 2.2
		_curl_frond(mb, Vector3(cos(a) * rr, 0.0, sin(a) * rr), 1.8 + float(i % 3) * 0.45, a, Color("d86cff"))


static func _sporelight_a(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var stem := Color("d7c5e8")
	var caps := [Color("c65bd8"), Color("8a55c8"), Color("e083ef")]
	var cap: Color = caps[rng.randi() % caps.size()]
	var h := rng.randf_range(4.2, 6.4)
	_tapered(mb, Vector3(0.0, -4.0, 0.0), 1.2, 4.5, 7, Color("aa93c8"), stem, 1.0, Color("755c93"), rng.randf() * TAU)
	_tapered(mb, Vector3(0.0, 0.3, 0.0), 0.9, h, 7, stem, stem.lightened(0.05), 0.62, Color("aa93c8"), 0.15)
	_mushroom_cap(mb, Vector3(0.0, h + 0.3, 0.0), 2.9, 1.9, cap, MeshBuilder.emissive(Color("b76cff")))
	for i in 3:
		var a := TAU * float(i) / 3.0 + rng.randf()
		_curl_frond(mb, Vector3(cos(a) * 1.8, 0.0, sin(a) * 1.8), 1.1, a, Color("d86cff"))


static func _sporelight_b(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var stem := Color("c9b2dd")
	for i in 3:
		var x := -1.6 + float(i) * 1.6
		var z := (0.5 if i % 2 == 0 else -0.45) + rng.randf_range(-0.18, 0.18)
		var h := 1.2 + float((i * 2) % 4) * 0.55
		_tapered(mb, Vector3(x, -1.0, z), 0.32, h + 1.0, 5, stem.darkened(0.08), stem, 0.2, Color("80669d"), rng.randf())
		_mushroom_cap(mb, Vector3(x, h, z), 0.9 + float(i % 2) * 0.35, 0.55, Color("a955d8").lightened(float(i % 3) * 0.04), MeshBuilder.emissive(Color("bd6dff")), 6, 2)
	for i in 5:
		var a := TAU * float(i) / 5.0
		_curl_frond(mb, Vector3(cos(a) * 2.7, 0.0, sin(a) * 2.0), 1.0 + float(i % 2) * 0.55, a + 0.4, Color("e184ff"))


static func _apogee_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var hull := Color("dbe3e8")
	var hull_dark := Color("9aa8b2")
	var truss := Color("6e7985")
	var blue := MeshBuilder.emissive(Color("68dfff"))
	var warm := MeshBuilder.emissive(Color("ffd36a"))
	var orange := Color("e87532")
	# Grounded docking spire and launch apron.
	_poly_prism(mb, 21.0, -4.5, 0.2, 10, Color("5e6670"), Color("89919a"), 0.05)
	_tapered(mb, Vector3(-5.0, -4.0, -1.5), 5.0, 8.0, 8, Color("68727c"), Color("8e99a3"), 4.0, Color("4f5761"), PI / 8.0)
	_tapered(mb, Vector3(-5.0, 4.0, -1.5), 3.7, 25.0, 8, hull_dark, hull, 2.6, hull_dark.darkened(0.12), PI / 8.0)
	_tapered(mb, Vector3(-5.0, 29.0, -1.5), 2.6, 20.0, 8, hull, hull.lightened(0.06), 1.65, hull_dark, PI / 8.0)
	for i in 8:
		var a := TAU * float(i) / 8.0
		var d := Vector3(cos(a), 0.0, sin(a))
		_beam(mb, d * 5.2 + Vector3(-5.0, 0.2, -1.5), d * 2.4 + Vector3(-5.0, 28.0, -1.5), 0.28, truss)
	# Massive upright habitat torus, its circular face presented to +z.
	var center := Vector3(-5.0, 51.0, -1.5)
	var radius := 20.0
	var segments := 20
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var p0 := center + Vector3(cos(a0) * radius, sin(a0) * radius, 0.0)
		var p1 := center + Vector3(cos(a1) * radius, sin(a1) * radius, 0.0)
		_beam(mb, p0, p1, 3.1, hull if i % 2 == 0 else hull_dark.lightened(0.08))
		# Inner and outer city lights are raised slightly toward the viewer.
		var am := (a0 + a1) * 0.5
		var mid := center + Vector3(cos(am) * radius, sin(am) * radius, 1.72)
		mb.box(mid, Vector3(1.25, 0.34, 0.14), warm if i % 3 == 0 else blue)
		if i % 2 == 0:
			var out := center + Vector3(cos(am) * (radius + 1.8), sin(am) * (radius + 1.8), 0.6)
			mb.box(out, Vector3(0.45, 0.45, 0.45), blue)
	# Hub and spokes.
	_tapered(mb, center + Vector3(0.0, -1.8, 0.0), 3.0, 3.6, 10, hull_dark, hull, 3.0, hull_dark.darkened(0.1))
	for i in 8:
		var a := TAU * float(i) / 8.0
		var rim := center + Vector3(cos(a) * (radius - 1.6), sin(a) * (radius - 1.6), 0.0)
		_beam(mb, center, rim, 0.62, truss.lightened(0.08))
		if i % 2 == 0:
			_beam(mb, center + Vector3(0.0, 0.0, 0.6), rim + Vector3(0.0, 0.0, 0.6), 0.16, blue)
	# Docking truss wings spreading horizontally from the spire.
	for side in [-1.0, 1.0]:
		var root := Vector3(-5.0 + side * 2.0, 30.0, -1.5)
		var tip := Vector3(-5.0 + side * 14.0, 30.0, -1.5)
		_beam(mb, root, tip, 0.42, truss)
		_beam(mb, root + Vector3(0.0, 2.0, 0.0), tip + Vector3(0.0, -2.0, 0.0), 0.18, truss)
		_beam(mb, root + Vector3(0.0, -2.0, 0.0), tip + Vector3(0.0, 2.0, 0.0), 0.18, truss)
		_solar_panel(mb, tip + Vector3(side * 2.8, 0.0, 0.0), 5.2, 4.0, 0.0, Color("234e83"))
	# Segmented starship vertical on its own launch stand.
	var sx := 17.0
	var sz := 4.5
	_tapered(mb, Vector3(sx, -4.0, sz), 3.1, 5.0, 8, Color("5e6670"), Color("89919a"), 2.7, Color("49505a"), 0.2)
	for xoff in [-1.6, 1.6]:
		_beam(mb, Vector3(sx + xoff, 0.0, sz - 1.4), Vector3(sx + xoff * 0.65, 18.0, sz - 0.8), 0.28, truss)
	_tapered(mb, Vector3(sx, 1.0, sz), 1.55, 8.0, 8, orange, orange.lightened(0.05), 1.55, orange.darkened(0.12), 0.15)
	_tapered(mb, Vector3(sx, 9.0, sz), 1.55, 11.0, 8, hull, hull.lightened(0.05), 1.42, hull_dark, 0.15)
	_tapered(mb, Vector3(sx, 20.0, sz), 1.42, 9.0, 8, hull_dark.lightened(0.1), hull, 1.25, hull_dark, 0.15)
	_tapered(mb, Vector3(sx, 29.0, sz), 1.25, 6.5, 8, hull, hull.lightened(0.06), 0.9, hull_dark, 0.15)
	mb.cone(Vector3(sx, 35.5, sz), 0.95, 4.5, 8, orange.lightened(0.08), 0.15, 0.08)
	for y in [11.0, 17.0, 24.0, 31.0]:
		_window(mb, sx, y, sz + 1.55, 0.7, 0.5, blue)
	for side in [-1.0, 1.0]:
		mb.tri(Vector3(sx + side * 1.2, 5.0, sz), Vector3(sx + side * 4.0, 0.8, sz - 0.5), Vector3(sx + side * 1.35, 0.8, sz), orange.darkened(0.05))


static func _apogee_a(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var truss := Color("6e7985")
	var hull := Color("dbe3e8")
	var blue := MeshBuilder.emissive(Color("68dfff"))
	_tapered(mb, Vector3(0.0, -4.0, 0.0), 2.4, 4.6, 8, Color("5e6670"), Color("89919a"), 2.0, Color("49505a"), 0.1)
	_beam(mb, Vector3(-1.4, 0.0, 0.0), Vector3(0.0, 8.0, 0.0), 0.24, truss)
	_beam(mb, Vector3(1.4, 0.0, 0.0), Vector3(0.0, 8.0, 0.0), 0.24, truss)
	_beam(mb, Vector3(0.0, 0.0, -1.4), Vector3(0.0, 8.0, 0.0), 0.24, truss)
	_beam(mb, Vector3(-0.9, 3.0, 0.0), Vector3(0.9, 5.2, 0.0), 0.12, truss.lightened(0.08))
	_beam(mb, Vector3(0.9, 3.0, 0.0), Vector3(-0.9, 5.2, 0.0), 0.12, truss.lightened(0.08))
	_tapered(mb, Vector3(0.0, 7.8, 0.0), 0.9, 1.8, 8, hull, hull.lightened(0.05), 0.7, hull.darkened(0.12), rng.randf() * TAU)
	mb.box(Vector3(0.0, 9.8, 0.0), Vector3(0.45, 0.45, 0.45), blue, Color(-1, 0, 0), false)
	_solar_panel(mb, Vector3(-2.6, 6.2, 0.0), 3.2, 2.3, 0.0, Color("234e83"))
	_solar_panel(mb, Vector3(2.6, 6.2, 0.0), 3.2, 2.3, 0.0, Color("234e83"))


static func _apogee_b(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var hull := Color("dbe3e8")
	var hull_dark := Color("9aa8b2")
	var blue := MeshBuilder.emissive(Color("68dfff"))
	var orange := Color("e87532")
	# Compact service pod on a grounded cradle.
	_tapered(mb, Vector3(0.0, -4.0, 0.0), 2.1, 4.4, 8, Color("5e6670"), Color("89919a"), 1.8, Color("49505a"), 0.2)
	for x in [-1.5, 1.5]:
		_beam(mb, Vector3(x, 0.0, -1.2), Vector3(x * 0.65, 3.3, -0.4), 0.18, Color("6e7985"))
		_beam(mb, Vector3(x, 0.0, 1.2), Vector3(x * 0.65, 3.3, 0.4), 0.18, Color("6e7985"))
	_tapered(mb, Vector3(0.0, 2.7, 0.0), 1.55, 3.2, 8, hull, hull.lightened(0.06), 1.3, hull_dark, rng.randf() * TAU)
	_tapered(mb, Vector3(0.0, 5.9, 0.0), 1.3, 1.6, 8, orange, orange.lightened(0.05), 0.8, orange.darkened(0.1), 0.1)
	mb.cone(Vector3(0.0, 7.5, 0.0), 0.85, 1.7, 8, hull, 0.1, 0.08)
	_window(mb, 0.0, 4.45, 1.48, 0.85, 0.55, blue)
	for side in [-1.0, 1.0]:
		mb.tri(Vector3(side * 1.2, 3.4, 0.0), Vector3(side * 3.0, 2.2, -0.2), Vector3(side * 1.25, 2.3, 0.0), orange.darkened(0.04))
