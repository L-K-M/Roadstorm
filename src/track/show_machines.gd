class_name ShowMachines
extends RefCounted
## Original flying machines and display pieces. Every model is centred on the
## origin, faces -z and is normalised so its largest dimension is 10 metres.

static func build(mb: MeshBuilder, kind: String) -> void:
	var part := MeshBuilder.new()
	match kind:
		"parasail": _parasail(part)
		"paraglider": _paraglider(part)
		"gondola": _gondola(part)
		"neon_bike": _neon_bike(part)
		"maglev": _maglev(part)
		"pennant": _pennant(part)
		"lantern": _lantern(part)
		"hang_glider": _hang_glider(part)
		"sun_disc": _sun_disc(part)
		"bathysphere": _bathysphere(part)
		"probe": _probe(part)
		"fire_skull": _fire_skull(part)
		"orbiter": _orbiter(part)
		"windmill": _windmill(part)
		"beetle": _beetle(part)
		"satellite": _satellite(part)
	if part.is_empty():
		return
	var lo := part.verts[0]
	var hi := lo
	for v in part.verts:
		lo.x = minf(lo.x, v.x)
		lo.y = minf(lo.y, v.y)
		lo.z = minf(lo.z, v.z)
		hi.x = maxf(hi.x, v.x)
		hi.y = maxf(hi.y, v.y)
		hi.z = maxf(hi.z, v.z)
	var dim := maxf(hi.x - lo.x, maxf(hi.y - lo.y, hi.z - lo.z))
	var centre := (lo + hi) * 0.5
	var scale := 10.0 / dim
	var outer := mb.xform
	mb.xform = outer * Transform3D(Basis.from_scale(Vector3.ONE * scale), -centre * scale)
	mb.append(part)
	mb.xform = outer

static func _solid_box(mb: MeshBuilder, c: Vector3, s: Vector3, col: Color, top: Color = Color(-1, 0, 0)) -> void:
	mb.box(c, s, col, top, false)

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
	mb.hexahedron([a - u - v, a + u - v, a + u + v, a - u + v,
		b - u - v, b + u - v, b + u + v, b - u + v], col, col, false)

static func _plate(mb: MeshBuilder, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		col: Color, back_col: Color, edge_col: Color, thick: float = 0.08) -> void:
	var n := (b - a).cross(d - a)
	if n.length_squared() < 0.000001:
		return
	n = n.normalized() * thick
	var a2 := a - n
	var b2 := b - n
	var c2 := c - n
	var d2 := d - n
	mb.quad(a, b, c, d, col)
	mb.quad(a2, d2, c2, b2, back_col)
	mb.quad(a, b, b2, a2, edge_col)
	mb.quad(b, c, c2, b2, edge_col)
	mb.quad(c, d, d2, c2, edge_col)
	mb.quad(d, a, a2, d2, edge_col)

static func _tri_prism(mb: MeshBuilder, a: Vector3, b: Vector3, c: Vector3, offset: Vector3, col: Color) -> void:
	var a2 := a + offset
	var b2 := b + offset
	var c2 := c + offset
	mb.tri(a, b, c, col)
	mb.tri(c2, b2, a2, col.darkened(0.16))
	mb.quad(a, b, b2, a2, col.darkened(0.07))
	mb.quad(b, c, c2, b2, col.darkened(0.1))
	mb.quad(c, a, a2, c2, col.darkened(0.05))

static func _orb(mb: MeshBuilder, center: Vector3, rx: float, ry: float, rz: float,
		sides: int, bands: int, col: Color, under_col: Color) -> void:
	var rings: Array = []
	for band in range(1, bands + 1):
		var theta := PI * float(band) / float(bands + 1)
		var rr := sin(theta)
		var yy := cos(theta)
		var pts: Array[Vector3] = []
		for i in sides:
			var a := TAU * float(i) / float(sides) + float(band) * 0.11
			pts.append(center + Vector3(cos(a) * rx * rr, yy * ry, sin(a) * rz * rr))
		rings.append(pts)
	var top := center + Vector3(0.0, ry, 0.0)
	var bottom := center - Vector3(0.0, ry, 0.0)
	var first: Array = rings[0]
	var last: Array = rings[rings.size() - 1]
	for i in sides:
		var j := (i + 1) % sides
		mb.tri(top, first[i], first[j], col.lightened(0.1))
		mb.tri(bottom, last[j], last[i], under_col)
	for band in rings.size() - 1:
		var ra: Array = rings[band]
		var rb: Array = rings[band + 1]
		var shade := col.lerp(under_col, float(band + 1) / float(rings.size()) * 0.45)
		for i in sides:
			var j := (i + 1) % sides
			mb.quad(ra[i], rb[i], rb[j], ra[j], shade)

static func _ring_z(z: float, rx: float, ry: float, cy: float, sides: int, rot: float = 0.0, cx: float = 0.0) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	for i in sides:
		var a := rot + TAU * float(i) / float(sides)
		pts.append(Vector3(cx + cos(a) * rx, cy + sin(a) * ry, z))
	return pts

static func _body_cols(sides: int, col: Color, under_col: Color) -> Array:
	var cols: Array[Color] = []
	for i in sides:
		cols.append(under_col if sin(TAU * float(i) / float(sides)) < -0.25 else col)
	return cols

static func _loft_body(mb: MeshBuilder, rings: Array, cols: Array) -> void:
	mb.loft(rings, cols)
	_cap_ring_z(mb, rings[0], cols[0], true)
	_cap_ring_z(mb, rings[rings.size() - 1], cols[cols.size() - 1], false)

static func _cap_ring_z(mb: MeshBuilder, ring: Array, col: Color, flip: bool) -> void:
	var c := Vector3.ZERO
	for p: Vector3 in ring:
		c += p
	c /= float(ring.size())
	for i in ring.size():
		var j := (i + 1) % ring.size()
		if flip:
			mb.tri(c, ring[i], ring[j], col)
		else:
			mb.tri(c, ring[j], ring[i], col)

static func _disc_z(mb: MeshBuilder, center: Vector3, radius: float, sides: int, col: Color, thick: float, edge_col: Color) -> void:
	var front := _ring_z(center.z + thick * 0.5, radius, radius, center.y, sides, 0.0, center.x)
	var back := _ring_z(center.z - thick * 0.5, radius, radius, center.y, sides, 0.0, center.x)
	var cf := center + Vector3(0.0, 0.0, thick * 0.5)
	var cb := center - Vector3(0.0, 0.0, thick * 0.5)
	for i in sides:
		var j := (i + 1) % sides
		mb.tri(cf, front[i], front[j], col)
		mb.tri(cb, back[j], back[i], col.darkened(0.16))
		mb.quad(front[i], back[i], back[j], front[j], edge_col)

static func _dish_z(mb: MeshBuilder, center: Vector3, radius: float, depth: float, sides: int, col: Color, rim_col: Color) -> void:
	var rings: Array = []
	for i in 4:
		var t := float(i) / 3.0
		var r := radius * (1.0 - t) * (1.0 - t)
		rings.append(_ring_z(center.z - depth * 0.5 + depth * t, r, r, center.y, sides))
	var cols: Array[Color] = []
	for i in sides:
		cols.append(col if i % 2 == 0 else col.darkened(0.08))
	mb.loft(rings, cols)
	_cap_ring_z(mb, rings[3], rim_col.darkened(0.12), false)
	mb.box(center + Vector3(0.0, 0.0, depth * 0.42), Vector3(0.28, 0.28, 0.5), MeshBuilder.emissive(Color("9ff3ff")))

static func _parasail(mb: MeshBuilder) -> void:
	var orange := Color("ff7a1a")
	var cream := Color("ffe08a")
	_orb(mb, Vector3(0.0, 2.2, 0.0), 4.7, 1.45, 3.7, 10, 2, orange, cream)
	var line := Color("2f3438")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var top := Vector3(sx * 3.8, 1.75, sz * 2.4)
			var foot := Vector3(sx * 0.62, 0.15, sz * 0.38)
			mb.quad(top, top + Vector3(0.0, 0.07, 0.0), foot + Vector3(0.0, 0.07, 0.0), foot, line)
	var red := Color("d83848")
	var suit := Color("28415c")
	_solid_box(mb, Vector3(0.0, -0.28, 0.0), Vector3(1.55, 0.34, 1.15), red, red.lightened(0.12))
	_solid_box(mb, Vector3(0.0, 0.28, 0.15), Vector3(0.9, 0.55, 0.8), suit, suit.lightened(0.1))
	_solid_box(mb, Vector3(0.0, 0.72, 0.12), Vector3(0.46, 0.34, 0.46), suit.darkened(0.1))
	_orb(mb, Vector3(0.0, 0.98, 0.02), 0.34, 0.34, 0.34, 6, 1, Color("f2c230"), Color("8a5a18"))
	for side in [-1.0, 1.0]:
		_solid_box(mb, Vector3(side * 0.42, -0.02, -0.18), Vector3(0.22, 0.62, 0.28), suit.darkened(0.08))
		_solid_box(mb, Vector3(side * 0.42, -0.32, 0.35), Vector3(0.22, 0.58, 0.26), suit)

static func _paraglider(mb: MeshBuilder) -> void:
	var orange := Color("ff8f2a")
	var white := Color("fff1d6")
	var blue := Color("2f7de1")
	_tri_prism(mb, Vector3(-4.6, 0.0, -1.7), Vector3(4.6, 0.0, -1.7), Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.34, 0.0), orange)
	for i in 4:
		var x := -3.0 + float(i) * 2.0
		mb.quad(Vector3(x - 0.55, 0.36, -1.2), Vector3(x + 0.55, 0.36, -1.2), Vector3(x * 0.25, 0.36, 1.55), Vector3(x * 0.25 - 0.3, 0.36, 1.55), blue if i % 2 == 0 else white)
	var dark := Color("2b2f36")
	for sx in [-1.0, 1.0]:
		for sz in [-0.7, 0.7]:
			mb.quad(Vector3(sx * 2.4, 0.2, sz * 1.2), Vector3(sx * 0.55, 0.2, sz * 0.35), Vector3(sx * 0.2, -0.35, sz * 0.12), Vector3(sx * 0.75, -0.35, sz * 0.55), dark)
	_solid_box(mb, Vector3(0.0, -0.72, -0.1), Vector3(0.55, 0.7, 0.38), Color("e84848"), Color("ff8f8f"))
	_orb(mb, Vector3(0.0, -0.28, -0.28), 0.28, 0.28, 0.28, 6, 1, Color("f2d24b"), Color("8a6420"))
	for side in [-1.0, 1.0]:
		_solid_box(mb, Vector3(side * 0.18, -1.02, 0.12), Vector3(0.18, 0.55, 0.2), Color("28415c"))
		_solid_box(mb, Vector3(side * 0.18, -0.92, -0.25), Vector3(0.16, 0.18, 0.55), Color("28415c"))

static func _gondola(mb: MeshBuilder) -> void:
	var red := Color("e8403f")
	var cream := Color("fff0c8")
	var blue := Color("2c6fd8")
	_solid_box(mb, Vector3(0.0, -0.35, 0.0), Vector3(2.7, 2.35, 3.6), red, cream)
	_solid_box(mb, Vector3(0.0, 0.98, 0.0), Vector3(2.9, 0.28, 3.8), blue, blue.lightened(0.15))
	var glass := MeshBuilder.emissive(Color("a9ecff"))
	mb.quad(Vector3(-1.05, 0.48, -1.81), Vector3(1.05, 0.48, -1.81), Vector3(1.05, -0.25, -1.81), Vector3(-1.05, -0.25, -1.81), glass)
	for side in [-1.0, 1.0]:
		mb.quad(Vector3(side * 1.36, 0.45, -1.15), Vector3(side * 1.36, 0.45, 1.25), Vector3(side * 1.36, -0.2, 1.25), Vector3(side * 1.36, -0.2, -1.15), glass.darkened(0.1))
	_beam(mb, Vector3(0.0, 1.12, 0.0), Vector3(0.0, 2.25, 0.0), 0.24, Color("8d99a3"))
	_beam(mb, Vector3(-0.8, 2.25, 0.0), Vector3(0.8, 2.25, 0.0), 0.22, Color("8d99a3"))
	_beam(mb, Vector3(0.0, 2.25, 0.0), Vector3(0.0, 3.2, 0.0), 0.14, Color("59636d"))
	_solid_box(mb, Vector3(0.0, -1.62, 0.0), Vector3(1.8, 0.32, 2.4), Color("3b4650"), Color("59636d"))

static func _neon_bike(mb: MeshBuilder) -> void:
	var cyan := Color("22e6ff")
	var magenta := Color("ff3fd4")
	var dark := Color("20242c")
	var rings: Array = [
		_ring_z(-4.8, 0.12, 0.2, 0.15, 7), _ring_z(-3.1, 0.72, 0.52, 0.18, 7),
		_ring_z(0.0, 1.02, 0.68, 0.28, 7), _ring_z(2.4, 0.82, 0.56, 0.2, 7),
		_ring_z(4.7, 0.18, 0.26, 0.1, 7),
	]
	_loft_body(mb, rings, _body_cols(7, cyan, magenta))
	for side in [-1.0, 1.0]:
		_plate(mb, Vector3(side * 0.55, -0.35, -3.0), Vector3(side * 1.15, -0.25, -3.0),
			Vector3(side * 1.0, -0.1, 2.8), Vector3(side * 0.45, -0.18, 2.8), cyan.darkened(0.15), magenta, dark, 0.14)
		_plate(mb, Vector3(side * 0.35, 0.75, -2.4), Vector3(side * 0.95, 0.85, -2.4),
			Vector3(side * 0.85, 1.05, 1.4), Vector3(side * 0.3, 0.95, 1.4), dark, magenta, dark, 0.12)
	_plate(mb, Vector3(-0.55, 0.15, -4.8), Vector3(0.55, 0.15, -4.8), Vector3(0.25, 0.55, -4.1), Vector3(-0.25, 0.55, -4.1), dark, cyan, dark, 0.12)
	for side in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.35, -0.68, -3.8), Vector3(0.34, 0.12, 0.7), MeshBuilder.emissive(Color("8ffcff")))
		_beam(mb, Vector3(side * 0.8, -0.5, 3.2), Vector3(side * 1.05, -0.25, 4.55), 0.2, dark)
		_solid_box(mb, Vector3(side * 1.02, -0.28, 4.6), Vector3(0.42, 0.5, 0.7), magenta, MeshBuilder.emissive(Color("ff8df0")))

static func _maglev(mb: MeshBuilder) -> void:
	var white := Color("f4f7ff")
	var red := Color("e83232")
	var blue := Color("2f6fe0")
	var dark := Color("252a33")
	var rings: Array = [
		_ring_z(-5.0, 0.08, 0.3, 0.25, 8), _ring_z(-3.4, 0.92, 0.72, 0.35, 8),
		_ring_z(0.0, 1.22, 0.9, 0.42, 8), _ring_z(3.2, 1.05, 0.78, 0.36, 8),
		_ring_z(5.0, 0.1, 0.32, 0.25, 8),
	]
	_loft_body(mb, rings, _body_cols(8, white, blue))
	for side in [-1.0, 1.0]:
		mb.quad(Vector3(side * 1.18, 0.32, -2.4), Vector3(side * 1.18, 0.32, 2.7), Vector3(side * 1.18, 0.08, 2.7), Vector3(side * 1.18, 0.08, -2.4), MeshBuilder.emissive(Color("7ce8ff")))
		mb.quad(Vector3(side * 1.2, -0.28, -3.8), Vector3(side * 1.2, -0.28, 3.8), Vector3(side * 1.2, -0.5, 3.8), Vector3(side * 1.2, -0.5, -3.8), red)
	_plate(mb, Vector3(0.0, 0.82, -1.8), Vector3(0.0, 0.82, 2.4), Vector3(0.0, 1.35, 1.0), Vector3(0.0, 1.35, -0.4), red, blue, dark, 0.14)
	_plate(mb, Vector3(-0.9, -0.72, -3.5), Vector3(0.9, -0.72, -3.5), Vector3(0.6, -0.72, 3.5), Vector3(-0.6, -0.72, 3.5), MeshBuilder.emissive(Color("54f0ff")), dark, dark, 0.1)
	for side in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.48, 0.18, -4.94), Vector3(0.42, 0.18, 0.1), MeshBuilder.emissive(Color("fff2a8")))

static func _pennant(mb: MeshBuilder) -> void:
	var red := Color("c8243a")
	var cream := Color("fff0d2")
	var gold := Color("ffd23f")
	var edge := Color("7c1626")
	var segs := [
		[-3.7, -1.7, 1.55, 1.45, -0.08], [-1.7, 0.2, 1.72, 1.58, 0.0],
		[0.2, 2.1, 1.58, 1.5, 0.0], [2.1, 4.2, 1.15, 0.72, 0.03],
	]
	for i in segs.size():
		var s: Array = segs[i]
		var z0: float = s[0]
		var z1: float = s[1]
		var w0: float = s[2]
		var w1: float = s[3]
		var y: float = s[4]
		_plate(mb, Vector3(-w0, y, z0), Vector3(w0, y, z0), Vector3(w1, y, z1), Vector3(-w1, y, z1), edge, red if i % 2 == 0 else cream, edge, 0.12)
	var top := 0.18
	var gold_dark := gold.darkened(0.22)
	# Heraldic lion passant, facing -z, with a two-wing crest above it.
	mb.quad(Vector3(-0.42, top, -1.15), Vector3(0.42, top, -1.15), Vector3(0.42, top, 0.75), Vector3(-0.42, top, 0.75), gold)
	mb.quad(Vector3(-0.3, top, -1.35), Vector3(0.3, top, -1.35), Vector3(0.18, top, -0.72), Vector3(-0.18, top, -0.72), gold)
	mb.tri(Vector3(-0.18, top, -1.35), Vector3(0.18, top, -1.35), Vector3(0.0, top, -1.72), gold_dark)
	for side in [-1.0, 1.0]:
		mb.quad(Vector3(side * 0.36, top, 0.75), Vector3(side * 0.68, top, 1.45), Vector3(side * 0.3, top, 1.55), Vector3(side * 0.12, top, 0.95), gold_dark)
		for z in [-0.55, 0.35]:
			var relief := top + 0.035
			mb.quad(Vector3(side * 0.24, relief, z), Vector3(side * 0.34, relief, z), Vector3(side * 0.34, relief, z - 0.34), Vector3(side * 0.24, relief, z - 0.34), gold_dark)
	mb.quad(Vector3(-1.45, top, 1.05), Vector3(-0.78, top, 1.28), Vector3(-0.78, top, 1.02), Vector3(-1.45, top, 0.78), cream)
	mb.quad(Vector3(1.45, top, 1.05), Vector3(0.78, top, 1.28), Vector3(0.78, top, 1.02), Vector3(1.45, top, 0.78), cream)
	mb.tri(Vector3(-1.45, top, 0.78), Vector3(-0.78, top, 1.02), Vector3(-0.9, top, 0.55), cream)
	mb.tri(Vector3(1.45, top, 0.78), Vector3(0.78, top, 1.02), Vector3(0.9, top, 0.55), cream)

static func _lantern(mb: MeshBuilder) -> void:
	var paper := Color("fff0bd")
	var glow := Color("ff9d35")
	_orb(mb, Vector3(0.0, 0.65, 0.0), 2.65, 2.25, 2.65, 10, 3, paper, glow)
	var gold := Color("f2b13d")
	for i in 6:
		var a := TAU * float(i) / 6.0
		_beam(mb, Vector3(cos(a) * 1.65, -1.15, sin(a) * 1.65), Vector3(cos(a) * 0.42, -2.0, sin(a) * 0.42), 0.07, gold)
	_solid_box(mb, Vector3(0.0, -2.25, 0.0), Vector3(0.72, 0.5, 0.72), Color("8a4f2a"), Color("b56a35"))
	mb.box(Vector3(0.0, -2.62, 0.0), Vector3(0.3, 0.42, 0.3), MeshBuilder.emissive(Color("ffb347")))
	mb.box(Vector3(0.0, 2.82, 0.0), Vector3(0.34, 0.24, 0.34), gold)

static func _hang_glider(mb: MeshBuilder) -> void:
	var sail := Color("f2f5f7")
	var orange := Color("ff6a2a")
	var dark := Color("28313a")
	_tri_prism(mb, Vector3(-4.8, 0.0, -1.15), Vector3(4.8, 0.0, -1.15), Vector3(0.0, 0.0, 1.35), Vector3(0.0, 0.18, 0.0), sail)
	for i in 5:
		var x := -3.4 + float(i) * 1.7
		mb.quad(Vector3(x - 0.16, 0.2, -0.95), Vector3(x + 0.16, 0.2, -0.95), Vector3(x * 0.12, 0.2, 1.05), Vector3(x * 0.12 - 0.1, 0.2, 1.05), orange if i % 2 == 0 else dark)
	_beam(mb, Vector3(0.0, 0.05, -0.8), Vector3(0.0, 0.05, 2.1), 0.14, dark)
	_beam(mb, Vector3(-0.9, 0.02, 1.75), Vector3(0.9, 0.02, 1.75), 0.16, orange)
	for sx in [-1.0, 1.0]:
		for sz in [-0.65, 0.55]:
			mb.quad(Vector3(sx * 2.1, 0.02, sz * 1.0), Vector3(sx * 0.5, 0.02, sz * 0.35), Vector3(sx * 0.22, -0.42, sz * 0.1), Vector3(sx * 0.7, -0.42, sz * 0.45), dark)
	_solid_box(mb, Vector3(0.0, -0.68, -0.25), Vector3(0.62, 0.24, 1.25), Color("3f7f5a"), Color("5aa878"))
	_orb(mb, Vector3(0.0, -0.5, -0.95), 0.25, 0.25, 0.25, 6, 1, Color("f2d24b"), Color("8a6420"))
	for side in [-1.0, 1.0]:
		_solid_box(mb, Vector3(side * 0.2, -0.88, -0.2), Vector3(0.2, 0.22, 0.85), Color("28415c"))

static func _sun_disc(mb: MeshBuilder) -> void:
	var gold := Color("ffc62e")
	var orange := Color("ff7a1a")
	var cream := Color("fff3b0")
	_disc_z(mb, Vector3(0.0, 1.25, -0.6), 3.1, 12, gold, 0.22, orange)
	for i in 12:
		var a := TAU * float(i) / 12.0
		var dir := Vector3(cos(a), sin(a), 0.0)
		var side := Vector3(-dir.y, dir.x, 0.0)
		mb.tri(Vector3(0.0, 1.25, -0.72) + dir * 2.75, Vector3(0.0, 1.25, -0.72) + dir * 4.15 + side * 0.32,
			Vector3(0.0, 1.25, -0.72) + dir * 4.15 - side * 0.32, orange if i % 2 == 0 else cream)
	mb.box(Vector3(0.0, 1.25, -0.82), Vector3(0.8, 0.8, 0.18), MeshBuilder.emissive(Color("fff0a0")))
	var rings: Array = [
		_ring_z(-3.4, 0.15, 0.4, -1.2, 7), _ring_z(-1.8, 0.7, 0.62, -1.35, 7),
		_ring_z(1.0, 0.82, 0.7, -1.4, 7), _ring_z(3.5, 0.12, 0.34, -1.1, 7),
	]
	_loft_body(mb, rings, _body_cols(7, orange, gold.darkened(0.15)))
	_plate(mb, Vector3(0.0, -1.55, -3.8), Vector3(0.0, -1.55, 1.0), Vector3(0.0, -0.75, 3.7), Vector3(0.0, -0.75, -1.4), gold, orange, gold.darkened(0.2), 0.14)

static func _bathysphere(mb: MeshBuilder) -> void:
	var steel := Color("7f8b96")
	var brass := Color("d8a93c")
	var red := Color("d84838")
	_orb(mb, Vector3.ZERO, 2.35, 2.05, 2.35, 8, 3, steel, red)
	_solid_box(mb, Vector3(0.0, 2.0, 0.0), Vector3(1.15, 0.75, 1.15), brass, brass.lightened(0.1))
	_solid_box(mb, Vector3(0.0, -2.35, 0.0), Vector3(0.85, 1.05, 0.85), brass, red)
	for i in 3:
		var y := -0.65 + float(i) * 0.65
		mb.box(Vector3(0.0, y, -2.36), Vector3(0.62, 0.62, 0.18), MeshBuilder.emissive(Color("8ff3ff")))
	for side in [-1.0, 1.0]:
		_solid_box(mb, Vector3(side * 1.8, -1.45, 0.0), Vector3(0.55, 0.9, 1.4), brass, brass.lightened(0.08))
	_beam(mb, Vector3(0.0, 2.45, 0.0), Vector3(0.0, 3.4, 0.0), 0.12, Color("59636d"))
	mb.box(Vector3(0.0, 3.45, 0.0), Vector3(0.4, 0.25, 0.4), MeshBuilder.emissive(Color("ff4b3a")))

static func _probe(mb: MeshBuilder) -> void:
	var white := Color("eef4f8")
	var cyan := Color("35d6e8")
	var dark := Color("26313a")
	var rings: Array = [
		_ring_z(-2.9, 0.08, 0.18, 0.0, 6), _ring_z(-1.4, 0.65, 0.48, 0.12, 6),
		_ring_z(1.0, 0.72, 0.5, 0.1, 6), _ring_z(2.9, 0.1, 0.2, 0.0, 6),
	]
	_loft_body(mb, rings, _body_cols(6, white, cyan))
	mb.box(Vector3(0.0, -0.42, -0.4), Vector3(0.7, 0.18, 1.0), MeshBuilder.emissive(Color("a8f6ff")))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var arm := Vector3(sx * 1.35, 0.1, sz * 1.35)
			_beam(mb, Vector3(sx * 0.55, 0.05, sz * 0.55), arm, 0.16, dark)
			mb.disc(arm + Vector3(0.0, 0.08, 0.0), 1.05, 8, cyan.darkened(0.15))
			mb.cylinder(arm - Vector3(0.0, 0.12, 0.0), 0.18, 0.24, 6, dark, cyan, 0.1)
	mb.box(Vector3(0.0, 0.48, -2.75), Vector3(0.5, 0.16, 0.25), MeshBuilder.emissive(Color("ff4b5a")))

static func _fire_skull(mb: MeshBuilder) -> void:
	var obsidian := Color("1d1726")
	var purple := Color("4b2f66")
	var ember := MeshBuilder.emissive(Color("ff6a22"))
	_orb(mb, Vector3(0.0, 0.45, 0.0), 2.3, 2.0, 2.1, 8, 2, obsidian, purple)
	_solid_box(mb, Vector3(0.0, -1.55, 0.25), Vector3(1.7, 0.9, 1.25), obsidian, purple)
	for side in [-1.0, 1.0]:
		_beam(mb, Vector3(side * 1.15, 1.75, 0.1), Vector3(side * 2.45, 3.1, 0.35), 0.38, obsidian)
		_beam(mb, Vector3(side * 2.35, 3.0, 0.35), Vector3(side * 3.0, 3.55, 0.45), 0.24, purple)
		mb.box(Vector3(side * 0.72, 0.65, -1.92), Vector3(0.48, 0.48, 0.16), ember)
		mb.quad(Vector3(side * 0.34, -1.15, -0.95), Vector3(side * 0.34, -1.75, -0.65), Vector3(side * 0.08, -1.8, -0.55), Vector3(side * 0.08, -1.2, -0.85), Color("efe6da"))
	mb.box(Vector3(0.0, -0.72, -1.88), Vector3(1.05, 0.22, 0.16), ember)
	for i in 5:
		var x := -0.4 + float(i) * 0.2
		mb.quad(Vector3(x, -1.82, -0.72), Vector3(x + 0.1, -1.82, -0.72), Vector3(x + 0.05, -2.1, -0.5), Vector3(x - 0.05, -2.1, -0.5), Color("efe6da"))

static func _orbiter(mb: MeshBuilder) -> void:
	var white := Color("eef2f5")
	var black := Color("242a33")
	var panel := Color("1f6fd8")
	var gold := Color("ffcf3f")
	var rings: Array = [
		_ring_z(-4.8, 0.1, 0.35, 0.1, 8), _ring_z(-3.0, 0.85, 0.68, 0.28, 8),
		_ring_z(0.5, 1.0, 0.78, 0.35, 8), _ring_z(3.4, 0.72, 0.55, 0.25, 8),
		_ring_z(4.9, 0.08, 0.25, 0.08, 8),
	]
	_loft_body(mb, rings, _body_cols(8, white, black))
	for side in [-1.0, 1.0]:
		_plate(mb, Vector3(side * 0.55, -0.1, -1.8), Vector3(side * 4.8, -0.15, -0.4), Vector3(side * 4.8, 0.05, 1.4), Vector3(side * 0.75, 0.0, 0.4), panel, panel.darkened(0.25), black, 0.1)
		_plate(mb, Vector3(side * 0.7, 0.45, -1.5), Vector3(side * 1.1, 0.55, -1.5), Vector3(side * 1.1, 1.15, 1.8), Vector3(side * 0.7, 1.05, 1.8), white, black, black, 0.12)
	_plate(mb, Vector3(0.0, 0.75, -1.2), Vector3(0.0, 0.75, 3.8), Vector3(0.0, 1.8, 2.0), Vector3(0.0, 1.8, -0.2), black, white, black, 0.14)
	mb.box(Vector3(0.0, 0.25, -4.55), Vector3(0.75, 0.42, 0.55), MeshBuilder.emissive(Color("9fe8ff")))
	for side in [-1.0, 1.0]:
		_beam(mb, Vector3(side * 0.55, -0.35, 3.5), Vector3(side * 0.95, -0.55, 4.75), 0.22, gold)
		mb.box(Vector3(side * 0.95, -0.55, 4.8), Vector3(0.45, 0.45, 0.35), MeshBuilder.emissive(Color("ffb545")))

static func _windmill(mb: MeshBuilder) -> void:
	var hull := Color("f2ead2")
	var red := Color("d84838")
	var teal := Color("1f8f8a")
	var wood := Color("8a5a32")
	var cream := Color("fff0c8")
	_orb(mb, Vector3(0.0, 1.0, 0.4), 3.4, 1.35, 2.25, 10, 3, hull, red)
	_solid_box(mb, Vector3(0.0, -0.55, 0.4), Vector3(1.7, 0.8, 3.4), wood, Color("a9743f"))
	_plate(mb, Vector3(0.0, -0.1, -2.7), Vector3(0.0, -0.1, 2.4), Vector3(0.0, 0.9, 3.2), Vector3(0.0, 0.9, -1.9), red, teal, wood, 0.14)
	_plate(mb, Vector3(0.0, 1.85, -1.0), Vector3(0.0, 1.85, 1.4), Vector3(0.0, 3.0, 2.2), Vector3(0.0, 3.0, -0.2), wood, red, wood, 0.14)
	_beam(mb, Vector3(0.0, 2.1, 1.9), Vector3(0.0, 3.75, 1.9), 0.18, wood)
	mb.cylinder(Vector3(0.0, 3.55, 1.9), 0.28, 0.45, 8, red, Color("ffb545"), 0.16)
	var hub := Vector3(0.0, 3.75, 1.9)
	for i in 4:
		var a := TAU * float(i) / 4.0 + PI * 0.25
		var dir := Vector3(cos(a), sin(a), 0.0)
		var side := Vector3(-dir.y, dir.x, 0.0)
		_plate(mb, hub + dir * 0.35 + side * 0.18, hub + dir * 3.0 + side * 0.18,
			hub + dir * 3.0 - side * 0.28, hub + dir * 0.35 - side * 0.28, cream, red, wood, 0.08)
	mb.box(Vector3(0.0, -0.9, -2.55), Vector3(0.8, 0.35, 0.5), MeshBuilder.emissive(Color("ffd98a")))

static func _beetle(mb: MeshBuilder) -> void:
	var green := Color("2fae5f")
	var gold := Color("f2c230")
	var dark := Color("1f3d2c")
	var rings: Array = [
		_ring_z(-3.2, 0.15, 0.3, 0.15, 6), _ring_z(-1.7, 0.9, 0.62, 0.25, 6),
		_ring_z(1.2, 1.0, 0.72, 0.3, 6), _ring_z(3.3, 0.12, 0.28, 0.1, 6),
	]
	_loft_body(mb, rings, _body_cols(6, green, dark))
	_orb(mb, Vector3(0.0, 0.85, -0.4), 1.7, 0.85, 2.0, 8, 2, green.lightened(0.12), gold)
	for side in [-1.0, 1.0]:
		for z in [-1.8, 0.2, 2.0]:
			_beam(mb, Vector3(side * 0.7, -0.25, z), Vector3(side * 1.75, -0.85, z + (0.5 if z < 0.0 else -0.3)), 0.18, dark)
		mb.box(Vector3(side * 0.62, 0.35, -3.05), Vector3(0.28, 0.28, 0.2), MeshBuilder.emissive(Color("ffd23f")))
	_beam(mb, Vector3(-0.22, 0.6, -3.1), Vector3(-0.65, 1.5, -3.6), 0.07, gold)
	_beam(mb, Vector3(0.22, 0.6, -3.1), Vector3(0.65, 1.5, -3.6), 0.07, gold)
	_plate(mb, Vector3(-1.1, -0.72, -2.4), Vector3(1.1, -0.72, -2.4), Vector3(0.8, -0.72, 2.6), Vector3(-0.8, -0.72, 2.6), MeshBuilder.emissive(Color("54f0ff")), dark, dark, 0.1)

static func _satellite(mb: MeshBuilder) -> void:
	var gold := Color("e8b93c")
	var gold_light := Color("ffd977")
	var white := Color("f4f1e6")
	var dark := Color("33302a")
	var rings: Array = [
		_ring_z(-3.5, 0.55, 0.55, 0.0, 8, 0.2), _ring_z(-2.0, 1.0, 0.9, 0.0, 8, 0.2),
		_ring_z(1.2, 0.95, 0.86, 0.0, 8, 0.35), _ring_z(3.6, 0.5, 0.5, 0.0, 8, 0.55),
	]
	var cols: Array[Color] = []
	for i in 8:
		cols.append(gold if i % 2 == 0 else gold_light)
	_loft_body(mb, rings, cols)
	_dish_z(mb, Vector3(0.0, 0.1, -3.55), 2.0, 1.2, 8, white, gold)
	mb.box(Vector3(0.0, 0.1, -4.25), Vector3(0.55, 0.55, 0.18), MeshBuilder.emissive(Color("bff6ff")))
	for side in [-1.0, 1.0]:
		_beam(mb, Vector3(side * 0.8, 0.0, 2.0), Vector3(side * 1.8, 0.55, 3.4), 0.14, dark)
		mb.box(Vector3(side * 1.8, 0.55, 3.45), Vector3(0.28, 0.28, 0.55), MeshBuilder.emissive(Color("ff9d3a")))
	_plate(mb, Vector3(-0.7, -0.82, -1.8), Vector3(0.7, -0.82, -1.8), Vector3(0.55, -0.82, 2.4), Vector3(-0.55, -0.82, 2.4), MeshBuilder.emissive(Color("54f0ff")), dark, dark, 0.1)
