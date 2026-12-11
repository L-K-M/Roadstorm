class_name ShowLandmarks
extends RefCounted
## Large original landmarks in local space. Ground level is y=0; buried
## foundation structure continues to about y=-6. Rotor blades pivot at the
## origin and turn around z; place their origin at HUB on the turbine.

const HUB := Vector3(0.0, 34.8, -3.2)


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
	mb.hexahedron([a - u - v, a + u - v, a + u + v, a - u + v, b - u - v, b + u - v, b + u + v, b - u + v], col, col, false)


static func _roof(mb: MeshBuilder, c: Vector3, depth: float, width: float, y: float, peak: float, col: Color, gable: Color) -> void:
	var hx := depth * 0.5
	var hz := width * 0.5
	var a := c + Vector3(-hx, y, -hz)
	var b := c + Vector3(hx, y, -hz)
	var d := c + Vector3(hx, y, hz)
	var e := c + Vector3(-hx, y, hz)
	var r0 := c + Vector3(0.0, y + peak, -hz)
	var r1 := c + Vector3(0.0, y + peak, hz)
	mb.quad(e, r1, r0, a, col.lightened(0.04))
	mb.quad(b, r0, r1, d, col.darkened(0.1))
	mb.tri(a, r0, b, gable)
	mb.tri(d, r1, e, gable)
	_beam(mb, r0, r1, 0.34, col.darkened(0.16))


static func _front_window(mb: MeshBuilder, x: float, y: float, z: float, glass: Color, shutter: Color) -> void:
	mb.box(Vector3(x - 0.04, y, z), Vector3(0.1, 1.38, 0.92), Color("f8f1df"))
	mb.box(Vector3(x - 0.1, y, z), Vector3(0.08, 1.12, 0.62), glass)
	for side in [-1.0, 1.0]:
		mb.box(Vector3(x - 0.07, y, z + side * 0.72), Vector3(0.08, 1.28, 0.38), shutter)
		mb.box(Vector3(x - 0.12, y, z + side * 0.72), Vector3(0.04, 0.08, 0.32), shutter.darkened(0.18))


static func _balcony(mb: MeshBuilder, x: float, y: float, z: float, width: float, iron: Color) -> void:
	mb.box(Vector3(x - 0.68, y - 0.82, z), Vector3(1.45, 0.2, width), Color("e8dfcc"))
	var outer := x - 1.34
	for zz in [z - width * 0.45, z + width * 0.45]:
		mb.box(Vector3(x - 0.68, y - 0.28, zz), Vector3(1.35, 0.08, 0.08), iron)
		for xx in [x - 0.18, outer]:
			mb.box(Vector3(xx, y - 0.55, zz), Vector3(0.07, 0.68, 0.07), iron)
	mb.box(Vector3(outer, y - 0.27, z), Vector3(0.08, 0.08, width * 0.95), iron)
	for zz in [z - width * 0.32, z, z + width * 0.32]:
		mb.box(Vector3(outer, y - 0.56, zz), Vector3(0.07, 0.62, 0.07), iron)


static func _house(mb: MeshBuilder, cx: float, cz: float, width: float, depth: float, height: float, wall: Color, shutter: Color) -> void:
	var stone := Color("c9bda8")
	var glass := Color("2f688c")
	var roof := Color("c45c32")
	mb.box(Vector3(cx, -2.75, cz), Vector3(depth + 0.7, 6.5, width + 0.7), stone.darkened(0.08))
	mb.box(Vector3(cx, 0.28, cz), Vector3(depth + 0.45, 0.55, width + 0.45), stone)
	mb.box(Vector3(cx, (height + 0.45) * 0.5, cz), Vector3(depth, height - 0.45, width), wall)
	var front := cx - depth * 0.5
	var count := 3 if width > 7.0 else 2
	for floor in int((height - 1.4) / 2.7):
		var y := 2.05 + float(floor) * 2.65
		for i in count:
			var z := cz + (float(i) - float(count - 1) * 0.5) * width / float(count)
			if floor == 0 and i == int(count / 2):
				mb.box(Vector3(front - 0.08, 1.45, z), Vector3(0.12, 2.55, 1.05), Color("5a3928"))
				mb.box(Vector3(front - 0.16, 2.85, z), Vector3(0.08, 0.22, 1.25), stone.lightened(0.12))
			else:
				_front_window(mb, front, y, z, glass, shutter)
		if floor == 1:
			_balcony(mb, front, y + 0.65, cz, minf(width * 0.48, 3.4), Color("38434a"))
	_roof(mb, Vector3(cx, 0.0, cz), depth + 1.1, width + 0.9, height, 1.75, roof, wall.lightened(0.04))
	mb.box(Vector3(cx + depth * 0.18, height + 1.0, cz + width * 0.25), Vector3(0.75, 1.9, 0.75), stone.darkened(0.05))


static func village(mb: MeshBuilder) -> void:
	var specs := [
		[-19.05, 7.0, 10.8, 6.6, Color("f2c9b8"), Color("3d7f68"), 1.0],
		[-11.5, 7.0, 11.4, 7.7, Color("f4e3a8"), Color("4b74a8"), 1.6],
		[-3.7, 7.4, 10.2, 6.2, Color("cde8ef"), Color("8a6a3c"), 0.8],
		[4.3, 7.4, 11.0, 8.4, Color("eec3d2"), Color("3f7f5a"), 1.4],
		[11.7, 6.6, 10.6, 7.0, Color("f4d9b5"), Color("516da8"), 1.1],
	]
	for s in specs:
		_house(mb, s[6], s[0], s[1], s[2], s[3], s[4], s[5])
	# Campanile at the upper end of the row.
	var cx := 0.8
	var cz := 19.8
	var cream := Color("f2ead2")
	mb.box(Vector3(cx, -2.75, cz), Vector3(6.0, 6.5, 6.0), Color("bdb09a"))
	mb.box(Vector3(cx, 8.55, cz), Vector3(5.2, 17.1, 5.2), cream)
	for corner_x in [-2.35, 2.35]:
		for corner_z in [-2.35, 2.35]:
			mb.box(Vector3(cx + corner_x, 8.55, cz + corner_z), Vector3(0.45, 17.2, 0.45), cream.darkened(0.09))
	var front := cx - 2.6
	for y in [5.2, 9.2, 13.2]:
		mb.box(Vector3(front - 0.08, y, cz), Vector3(0.1, 1.7, 0.82), Color("314d68"))
		mb.tri(Vector3(front - 0.13, y + 0.85, cz - 0.41), Vector3(front - 0.13, y + 0.85, cz + 0.41), Vector3(front - 0.13, y + 1.35, cz), Color("314d68"))
	mb.box(Vector3(front - 0.18, 14.3, cz), Vector3(0.16, 1.0, 0.52), Color("c9962e"))
	mb.cone(Vector3(cx, 17.1, cz), 4.52, 3.0, 4, Color("b94f2d"), PI * 0.25, 0.1)
	mb.box(Vector3(cx, 20.45, cz), Vector3(0.24, 0.7, 0.24), Color("e8dfc8"))


static func _ring(width: float, y: float) -> Array[Vector3]:
	return [Vector3(-width, y, -width), Vector3(width, y, -width), Vector3(width, y, width), Vector3(-width, y, width)]


static func tower(mb: MeshBuilder) -> void:
	var iron := Color("7c4b37")
	var iron_dark := Color("5e392e")
	var levels := [-6.0, 0.0, 12.0, 26.0, 42.0, 60.0, 78.0, 100.0]
	var widths := [21.5, 20.0, 17.2, 13.5, 10.0, 7.0, 4.2, 1.2]
	var rings: Array = []
	for i in levels.size():
		rings.push_back(_ring(widths[i], levels[i]))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			mb.box(Vector3(sx * 20.0, -3.0, sz * 20.0), Vector3(4.4, 6.8, 4.4), Color("b9ad9c"))
	for s in levels.size() - 1:
		var beam_w := lerpf(0.55, 0.2, float(s) / float(levels.size() - 2))
		var brace_w := beam_w * 0.42
		for c in 4:
			_beam(mb, rings[s][c], rings[s + 1][c], beam_w, iron)
			if s > 0:
				_beam(mb, rings[s + 1][c], rings[s + 1][(c + 1) % 4], brace_w, iron_dark)
		# The road passes through the two lower bays.
		if s < 2:
			continue
		for face in 4:
			_beam(mb, rings[s][face], rings[s + 1][(face + 1) % 4], brace_w, MeshBuilder.emissive(Color("ffab39")))
			if s < 4 or (s + face) % 2 == 0:
				_beam(mb, rings[s][(face + 1) % 4], rings[s + 1][face], brace_w * 0.85, iron_dark.lightened(0.05))
	# Four arched base openings, an original nod to nineteenth-century lattice towers.
	for face in 4:
		for i in 6:
			var a0 := PI * float(i) / 6.0
			var a1 := PI * float(i + 1) / 6.0
			var y0 := 1.5 + sin(a0) * 12.5
			var y1 := 1.5 + sin(a1) * 12.5
			var w0 := lerpf(19.65, 16.7, (y0 - 1.5) / 12.5)
			var w1 := lerpf(19.65, 16.7, (y1 - 1.5) / 12.5)
			var x0 := cos(a0) * w0
			var x1 := cos(a1) * w1
			var sign := 1.0 if face % 2 == 0 else -1.0
			var p0 := Vector3(x0, y0, sign * w0) if face < 2 else Vector3(sign * w0, y0, x0)
			var p1 := Vector3(x1, y1, sign * w1) if face < 2 else Vector3(sign * w1, y1, x1)
			_beam(mb, p0, p1, 0.5, MeshBuilder.emissive(Color("ffaf48")))
	for deck in [[42.0, 21.5], [78.0, 8.6]]:
		var y: float = deck[0]
		var size: float = deck[1]
		mb.box(Vector3(0.0, y, 0.0), Vector3(size, 0.55, size), iron_dark)
		for side in 4:
			var a := Vector3(-size * 0.5, y + 1.0, -size * 0.5)
			var b := Vector3(size * 0.5, y + 1.0, -size * 0.5)
			var c := Vector3(size * 0.5, y + 1.0, size * 0.5)
			var d := Vector3(-size * 0.5, y + 1.0, size * 0.5)
			var pts := [a, b, c, d]
			_beam(mb, pts[side], pts[(side + 1) % 4], 0.12, MeshBuilder.emissive(Color("ffcd54")))
	mb.box(Vector3(0.0, 99.65, 0.0), Vector3(1.7, 0.5, 1.7), iron_dark)
	mb.box(Vector3(0.0, 99.9, 0.0), Vector3(0.2, 0.2, 0.2), MeshBuilder.emissive(Color("ff3028")))


static func turbine(mb: MeshBuilder) -> void:
	var shell := Color("eef1ef")
	var shell_shade := Color("d7dddd")
	mb.cylinder(Vector3(0.0, -6.0, 0.0), 3.35, 7.4, 10, Color("b9b8ad"), Color("c9c8bd"), 2.9)
	var bottoms := [1.65, 1.42, 1.2, 0.98]
	var tops := [1.42, 1.2, 0.98, 0.72]
	var ys := [0.8, 8.7, 16.6, 24.5]
	var hs := [8.0, 8.0, 8.0, 9.1]
	for i in 4:
		var col := shell if i % 2 == 0 else shell_shade
		mb.cylinder(Vector3(0.0, ys[i], 0.0), bottoms[i], hs[i], 10, col, col.lightened(0.03), tops[i])
	mb.box(Vector3(0.0, 34.8, 0.15), Vector3(2.35, 2.55, 5.9), shell)
	mb.box(Vector3(0.0, 34.25, 2.85), Vector3(1.65, 1.55, 1.0), shell_shade)
	for x in [-1.2, 1.2]:
		mb.box(Vector3(x, 34.7, 0.6), Vector3(0.08, 0.72, 2.2), Color("8d999c"))
	mb.box(Vector3(0.0, 1.55, -1.72), Vector3(1.0, 2.3, 0.1), Color("59666a"))
	mb.box(Vector3(0.0, 36.35, 1.6), Vector3(0.38, 0.3, 0.38), MeshBuilder.emissive(Color("ff4038")))


static func _blade_segment(mb: MeshBuilder, angle: float, r0: float, r1: float, w0: float, w1: float, col: Color) -> void:
	var d := Vector3(cos(angle), sin(angle), 0.0)
	var q := Vector3(-sin(angle), cos(angle), 0.0)
	var z := Vector3(0.0, 0.0, 0.11)
	var c0 := d * r0
	var c1 := d * r1
	var u0 := q * w0 * 0.5
	var u1 := q * w1 * 0.5
	mb.hexahedron([c0 - u0 - z, c0 + u0 - z, c0 + u0 + z, c0 - u0 + z, c1 - u1 - z, c1 + u1 - z, c1 + u1 + z, c1 - u1 + z], col, col, false)


static func blades(mb: MeshBuilder) -> void:
	var blade := Color("f2f4f0")
	var tip := Color("e24735")
	var radii := [0.85, 4.8, 10.2, 13.8, 16.2]
	var widths := [0.9, 1.05, 0.68, 0.34, 0.08]
	for i in 3:
		var angle := PI * 0.5 + TAU * float(i) / 3.0
		for s in 4:
			_blade_segment(mb, angle, radii[s], radii[s + 1], widths[s], widths[s + 1], tip if s == 3 else blade)
	mb.box(Vector3.ZERO, Vector3(1.35, 1.35, 0.85), Color("dfe4e1"))
	var nose := Vector3(0.0, 0.0, -1.35)
	for k in 8:
		var a0 := TAU * float(k) / 8.0
		var a1 := TAU * float(k + 1) / 8.0
		mb.tri(Vector3(cos(a0) * 0.68, sin(a0) * 0.68, -0.42), Vector3(cos(a1) * 0.68, sin(a1) * 0.68, -0.42), nose, Color("eef1ef"))


static func redwood(mb: MeshBuilder) -> void:
	var bark := Color("8a4f32")
	var bark_dark := Color("633824")
	var foliage := Color("2f6f45")
	var foliage_light := Color("3f8652")
	var radii := [4.1, 3.45, 2.8, 2.2, 1.55, 0.9]
	var ys := [-6.0, 3.9, 12.7, 21.5, 30.3, 39.1]
	for i in 5:
		var col := bark if i % 2 == 0 else bark.darkened(0.08)
		mb.cylinder(Vector3(0.0, ys[i], 0.0), radii[i], ys[i + 1] - ys[i], 7, col, bark.lightened(0.05), radii[i + 1])
	for i in 8:
		var a := TAU * float(i) / 8.0 + 0.16
		var dir := Vector3(cos(a), 0.0, sin(a))
		mb.tri(dir * 0.9 + Vector3(0.0, 0.05, 0.0), dir * 4.8 + Vector3(0.0, 0.0, 0.0), dir * 0.65 + Vector3(0.0, 4.3, 0.0), bark_dark)
	for level in 6:
		var y := 23.0 + float(level) * 4.6
		var length := 8.2 - float(level) * 1.05
		var branches := 5 if level % 2 == 0 else 6
		for i in branches:
			var a := TAU * float(i) / float(branches) + float(level) * 0.37
			var dir := Vector3(cos(a), 0.0, sin(a))
			var start := dir * 0.7 + Vector3(0.0, y, 0.0)
			var end := dir * length + Vector3(0.0, y - 1.1, 0.0)
			_beam(mb, start, end, 0.34, bark_dark)
			mb.cone(end + Vector3(0.0, -0.4, 0.0), maxf(1.25, length * 0.28), 3.2, 6, foliage if (i + level) % 2 == 0 else foliage_light, a, 0.08)
	for tier in 5:
		var y := 29.0 + float(tier) * 4.8
		var radius := 7.2 - float(tier) * 1.1
		mb.cone(Vector3(0.0, y, 0.0), radius, 7.0 - float(tier) * 0.45, 8, foliage.darkened(float(tier) * 0.025), float(tier) * 0.2, 0.12)
	mb.cone(Vector3(0.0, 47.0, 0.0), 2.4, 8.0, 7, foliage_light, 0.4, 0.08)
