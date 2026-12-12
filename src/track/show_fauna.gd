class_name ShowFauna
extends RefCounted
## Large airborne display creatures in local space. Every figure is modelled
## around the origin with its nose toward -z and +y up, closed underneath and
## normalized to roughly ten metres across its largest dimension.


static func build(mb: MeshBuilder, kind: String) -> void:
	match kind:
		"pelican":
			_pelican(mb)
		"condor":
			_condor(mb)
		"snow_goose":
			_snow_goose(mb)
		"origami_crane":
			_origami_crane(mb)
		"falcon":
			_falcon(mb)
		"monarch":
			_monarch(mb)
		"eagle":
			_eagle(mb)
		"flamingo":
			_flamingo(mb)
		"manta":
			_manta(mb)
		"whale":
			_whale(mb)
		"dragon":
			_dragon(mb)
		"sky_ray":
			_sky_ray(mb)
		"luna_moth":
			_luna_moth(mb)
		"firebird":
			_firebird(mb)
		"dolphin":
			_dolphin(mb)
		"jellyfish":
			_jellyfish(mb)


static func _ring(z: float, y: float, rx: float, ry: float) -> Array:
	var pts := []
	for i in 8:
		var a := PI * 0.5 - TAU * float(i) / 8.0
		pts.push_back(Vector3(cos(a) * rx, y + sin(a) * ry, z))
	return pts


static func _avg(ring: Array) -> Vector3:
	var c := Vector3.ZERO
	for p: Vector3 in ring:
		c += p
	return c / float(ring.size())


static func _loft_z(mb: MeshBuilder, rings: Array, cols: Array) -> void:
	for r in range(rings.size() - 1):
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		for i in a.size():
			var j := (i + 1) % a.size()
			mb.quad(a[i], a[j], b[j], b[i], cols[i % cols.size()])


static func _cap_z(mb: MeshBuilder, ring: Array, centre: Vector3, col: Color, tail: bool) -> void:
	for i in ring.size():
		var j := (i + 1) % ring.size()
		if tail:
			mb.tri(centre, ring[j], ring[i], col)
		else:
			mb.tri(centre, ring[i], ring[j], col)


static func _belly_cols(top: Color, side: Color, belly: Color) -> Array:
	var dark := side.darkened(0.14)
	return [top, side, dark, belly, belly, dark, side, top.darkened(0.06)]


## Body loft running from the nose at -z to the tail at +z. Sections are
## [z, y, radius_x, radius_y]; the pale belly bands read from below.
static func _body(mb: MeshBuilder, sections: Array, top: Color, side: Color, belly: Color, cap: Color) -> void:
	var rings: Array = []
	for s in sections:
		rings.push_back(_ring(float(s[0]), float(s[1]), float(s[2]), float(s[3])))
	_loft_z(mb, rings, _belly_cols(top, side, belly))
	_cap_z(mb, rings[0], _avg(rings[0]), cap, false)
	_cap_z(mb, rings[rings.size() - 1], _avg(rings[rings.size() - 1]), cap, true)


## Closed flat membrane: bright face, contrasting underside and edged rim.
static func _membrane(mb: MeshBuilder, pts: Array, down: Vector3, top_col: Color, bottom_col: Color, edge_col: Color) -> void:
	if pts.size() < 3:
		return
	var c := Vector3.ZERO
	for p: Vector3 in pts:
		c += p
	c /= float(pts.size())
	var n := pts.size()
	for i in n:
		var j := (i + 1) % n
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[j]
		var da := a + down
		var db := b + down
		var dc := c + down
		mb.tri(a, b, c, top_col)
		mb.tri(db, da, dc, bottom_col)
		mb.quad(a, da, db, b, edge_col)


static func _wing(mb: MeshBuilder, rl: Vector3, rt: Vector3, tl: Vector3, tt: Vector3, thick: float, top_col: Color, bottom_col: Color, edge_col: Color) -> void:
	var pts: Array
	if tl.x < rl.x:
		pts = [rt, tt, tl, rl]
	else:
		pts = [rl, tl, tt, rt]
	_membrane(mb, pts, Vector3(0.0, -thick, 0.0), top_col, bottom_col, edge_col)


static func _primary(mb: MeshBuilder, base_front: Vector3, tip: Vector3, base_back: Vector3, thick: float, top_col: Color, bottom_col: Color, edge_col: Color) -> void:
	var pts: Array
	if tip.x < base_front.x:
		pts = [base_back, tip, base_front]
	else:
		pts = [base_front, tip, base_back]
	_membrane(mb, pts, Vector3(0.0, -thick, 0.0), top_col, bottom_col, edge_col)


static func _fin_z(mb: MeshBuilder, pts: Array, thick: float, top_col: Color, bottom_col: Color, edge_col: Color) -> void:
	var lift := Vector3(thick * 0.5, 0.0, 0.0)
	var face := []
	for p: Vector3 in pts:
		face.push_back(p + lift)
	_membrane(mb, face, Vector3(-thick, 0.0, 0.0), top_col, bottom_col, edge_col)


static func _eye(mb: MeshBuilder, x: float, y: float, z: float) -> void:
	mb.box(Vector3(x, y, z), Vector3(0.09, 0.09, 0.07), Color("20242a"), Color(-1, 0, 0), true)


static func _pelican(mb: MeshBuilder) -> void:
	var white := Color("f7f3e8")
	var grey := Color("8e9aa4")
	var pale := Color("f2dfc8")
	var orange := Color("ff8a2a")
	var dark := Color("3a4048")
	_body(mb, [[-4.0, 0.78, 0.34, 0.36], [-2.7, 0.5, 0.48, 0.46], [-1.1, 0.22, 0.82, 0.72], [1.3, -0.02, 0.86, 0.72], [3.5, -0.12, 0.5, 0.46], [4.3, -0.16, 0.14, 0.16]], white, grey, pale, grey.darkened(0.2))
	# Long orange bill with a pale throat pouch under the front half.
	mb.box(Vector3(0.0, 0.72, -5.15), Vector3(0.26, 0.17, 1.7), orange, orange.lightened(0.1), false)
	mb.box(Vector3(0.0, 0.58, -5.05), Vector3(0.22, 0.09, 1.45), pale, pale.lightened(0.05), false)
	_membrane(mb, [Vector3(-0.17, 0.66, -4.35), Vector3(0.17, 0.66, -4.35), Vector3(0.1, 0.42, -5.55), Vector3(-0.1, 0.42, -5.55)], Vector3(0.0, -0.05, 0.0), pale, Color("e8b98a"), orange.darkened(0.1))
	for s: float in [-1.0, 1.0]:
		_wing(mb, Vector3(s * 0.75, 0.28, -1.8), Vector3(s * 4.85, 0.18, -1.0), Vector3(s * 4.85, 0.18, 2.4), Vector3(s * 0.75, 0.24, 3.3), 0.07, grey, white, dark)
		_primary(mb, Vector3(s * 4.55, 0.18, 1.7), Vector3(s * 4.95, 0.18, 3.1), Vector3(s * 4.2, 0.2, 3.4), 0.05, dark, grey, dark)
		_primary(mb, Vector3(s * 4.25, 0.19, 2.2), Vector3(s * 4.7, 0.19, 3.6), Vector3(s * 3.9, 0.22, 3.9), 0.05, grey, white, dark)
	_fin_z(mb, [Vector3(0.0, 0.05, 3.9), Vector3(0.0, 0.42, 4.25), Vector3(0.0, -0.05, 4.4)], 0.05, grey, pale, dark)
	_eye(mb, -0.16, 0.92, -4.28)
	_eye(mb, 0.16, 0.92, -4.28)


static func _condor(mb: MeshBuilder) -> void:
	var black := Color("2c2622")
	var brown := Color("5d4a38")
	var cream := Color("f0dfc4")
	var white := Color("f7f4ea")
	_body(mb, [[-3.4, 0.42, 0.38, 0.4], [-2.2, 0.32, 0.55, 0.55], [-0.5, 0.12, 0.85, 0.72], [1.5, -0.05, 0.75, 0.62], [3.1, -0.12, 0.34, 0.34], [4.1, -0.18, 0.1, 0.12]], black, brown, cream, black)
	# White neck ruff and pale crown.
	_membrane(mb, [Vector3(-0.55, 0.25, -2.7), Vector3(0.55, 0.25, -2.7), Vector3(0.42, 0.75, -1.9), Vector3(-0.42, 0.75, -1.9)], Vector3(0.0, -0.08, 0.0), white, cream, brown)
	mb.box(Vector3(0.0, 0.78, -3.25), Vector3(0.42, 0.36, 0.5), white, white.lightened(0.05), false)
	mb.box(Vector3(0.0, 0.62, -3.62), Vector3(0.13, 0.09, 0.28), Color("e8c23a"), Color(-1, 0, 0), false)
	for s: float in [-1.0, 1.0]:
		_wing(mb, Vector3(s * 0.7, 0.34, -1.7), Vector3(s * 5.0, 0.3, -0.6), Vector3(s * 5.0, 0.3, 2.1), Vector3(s * 0.7, 0.28, 3.6), 0.08, black, brown, black)
		for k in 2:
			var fz := 1.2 + float(k) * 1.1
			_primary(mb, Vector3(s * 4.55, 0.3, fz - 0.4), Vector3(s * 5.0, 0.3, fz + 0.55), Vector3(s * 4.35, 0.32, fz + 0.95), 0.06, black, brown, black)
	_fin_z(mb, [Vector3(0.0, 0.02, 3.7), Vector3(0.0, 0.28, 4.0), Vector3(0.0, -0.08, 4.15)], 0.06, black, brown, black)
	_eye(mb, -0.17, 0.72, -3.42)
	_eye(mb, 0.17, 0.72, -3.42)


static func _snow_goose(mb: MeshBuilder) -> void:
	var white := Color("fbfaf2")
	var grey := Color("c9ccd2")
	var black := Color("24262a")
	var orange := Color("ff9a2e")
	_body(mb, [[-3.8, 0.62, 0.3, 0.34], [-2.5, 0.42, 0.46, 0.48], [-0.7, 0.18, 0.78, 0.68], [1.4, -0.02, 0.84, 0.7], [3.3, -0.1, 0.42, 0.42], [4.4, -0.16, 0.12, 0.14]], white, grey, Color("e8e6da"), grey.darkened(0.2))
	mb.box(Vector3(0.0, 0.72, -4.25), Vector3(0.18, 0.12, 0.34), orange, orange.lightened(0.08), false)
	for s: float in [-1.0, 1.0]:
		_wing(mb, Vector3(s * 0.72, 0.3, -1.6), Vector3(s * 4.9, 0.22, -0.8), Vector3(s * 4.9, 0.22, 2.5), Vector3(s * 0.72, 0.26, 3.4), 0.06, white, Color("dfe2e6"), black)
		_primary(mb, Vector3(s * 4.5, 0.22, 1.8), Vector3(s * 4.98, 0.22, 3.25), Vector3(s * 4.15, 0.24, 3.55), 0.05, black, grey, black)
		_primary(mb, Vector3(s * 4.2, 0.23, 2.3), Vector3(s * 4.75, 0.23, 3.7), Vector3(s * 3.85, 0.25, 3.9), 0.05, black, grey, black)
	_fin_z(mb, [Vector3(0.0, 0.04, 3.8), Vector3(0.0, 0.34, 4.2), Vector3(0.0, -0.02, 4.35)], 0.05, white, grey, black)
	_eye(mb, -0.13, 0.8, -3.95)
	_eye(mb, 0.13, 0.8, -3.95)


static func _origami_crane(mb: MeshBuilder) -> void:
	var paper := Color("f5f2ea")
	var fold := Color("cfd6dc")
	var shadow := Color("9aa7b0")
	var red := Color("e8503c")
	# Folded body diamond and long neck/tail planes.
	_membrane(mb, [Vector3(-0.65, 0.12, -1.0), Vector3(0.65, 0.12, -1.0), Vector3(0.65, 0.12, 1.1), Vector3(-0.65, 0.12, 1.1)], Vector3(0.0, -0.09, 0.0), paper, fold, shadow)
	_membrane(mb, [Vector3(-0.1, 0.28, -1.0), Vector3(0.1, 0.28, -1.0), Vector3(0.07, 0.62, -4.6), Vector3(-0.07, 0.62, -4.6)], Vector3(0.0, -0.05, 0.0), paper, fold, shadow)
	_membrane(mb, [Vector3(-0.09, 0.32, 0.9), Vector3(0.09, 0.32, 0.9), Vector3(0.05, 1.75, 4.2), Vector3(-0.05, 1.75, 4.2)], Vector3(0.0, -0.05, 0.0), paper, fold, shadow)
	mb.box(Vector3(0.0, 0.68, -4.72), Vector3(0.22, 0.16, 0.34), red, red.lightened(0.08), false)
	for s: float in [-1.0, 1.0]:
		_wing(mb, Vector3(s * 0.55, 0.18, -0.9), Vector3(s * 5.0, 0.16, 0.7), Vector3(s * 4.85, 0.16, 3.1), Vector3(s * 0.55, 0.2, 2.4), 0.06, paper, fold, shadow)
		_primary(mb, Vector3(s * 4.4, 0.16, 2.2), Vector3(s * 4.95, 0.16, 3.9), Vector3(s * 3.9, 0.18, 4.15), 0.045, paper, fold, shadow)
		# Tiny origami feet kick back under the tail.
		_membrane(mb, [Vector3(s * 0.08, -0.02, 1.0), Vector3(s * 0.22, -0.02, 1.0), Vector3(s * 0.3, -0.02, 2.0), Vector3(s * 0.16, -0.02, 2.0)], Vector3(0.0, -0.03, 0.0), red, Color("b83a2c"), shadow)


static func _falcon(mb: MeshBuilder) -> void:
	var top := Color("5f7d99")
	var side := Color("9fb4c4")
	var belly := Color("eef2ea")
	var dark := Color("26313c")
	var yellow := Color("f4c83a")
	_body(mb, [[-4.4, 0.55, 0.26, 0.3], [-3.2, 0.42, 0.42, 0.46], [-1.4, 0.16, 0.66, 0.62], [0.9, -0.03, 0.62, 0.52], [2.8, -0.12, 0.3, 0.28], [4.1, -0.2, 0.08, 0.1]], top, side, belly, dark)
	mb.box(Vector3(0.0, 0.62, -4.85), Vector3(0.12, 0.08, 0.3), yellow, yellow.lightened(0.08), false)
	for s: float in [-1.0, 1.0]:
		_wing(mb, Vector3(s * 0.58, 0.3, -1.9), Vector3(s * 4.95, 0.24, -0.9), Vector3(s * 4.95, 0.24, 2.2), Vector3(s * 0.58, 0.26, 3.2), 0.05, top, belly, dark)
		_primary(mb, Vector3(s * 4.55, 0.24, 1.4), Vector3(s * 4.98, 0.24, 3.0), Vector3(s * 4.2, 0.26, 3.25), 0.04, dark, side, dark)
		_primary(mb, Vector3(s * 4.25, 0.25, 1.9), Vector3(s * 4.72, 0.25, 3.45), Vector3(s * 3.85, 0.27, 3.6), 0.04, dark, side, dark)
	_fin_z(mb, [Vector3(0.0, 0.05, 3.4), Vector3(0.0, 0.32, 4.05), Vector3(0.0, -0.06, 4.2)], 0.05, dark, side, dark)
	_eye(mb, -0.12, 0.72, -4.15)
	_eye(mb, 0.12, 0.72, -4.15)


static func _monarch(mb: MeshBuilder) -> void:
	var orange := Color("ff7a1a")
	var orange_dark := Color("d84f12")
	var cream := Color("ffe8c8")
	var black := Color("1d1d22")
	var body := Color("2b2320")
	for s: float in [-1.0, 1.0]:
		# Forewing and rounded hindwing, each side.
		_wing(mb, Vector3(s * 0.22, 0.42, -1.15), Vector3(s * 4.72, 0.42, -0.55), Vector3(s * 4.72, 0.42, 0.85), Vector3(s * 0.22, 0.42, 1.15), 0.035, orange, orange_dark, black)
		_wing(mb, Vector3(s * 0.2, 0.4, 0.55), Vector3(s * 3.35, 0.4, 1.0), Vector3(s * 3.35, 0.4, 2.35), Vector3(s * 0.2, 0.4, 2.15), 0.035, orange.lightened(0.04), cream, black)
		# White crown spots read as bright pins from above and below.
		for k in 2:
			mb.disc(Vector3(s * (2.0 + float(k) * 1.15), 0.46, -0.45 + float(k) * 0.5), 0.11, 5, Color("fff6df"))
	_body(mb, [[-1.55, 0.28, 0.12, 0.12], [-0.4, 0.3, 0.16, 0.15], [0.8, 0.28, 0.12, 0.12]], body, body.darkened(0.1), Color("4a3b2c"), body)
	for s: float in [-1.0, 1.0]:
		mb.box(Vector3(s * 0.07, 0.48, -1.85), Vector3(0.035, 0.035, 0.55), black, Color(-1, 0, 0), true)
		mb.box(Vector3(s * 0.16, 0.42, -2.15), Vector3(0.035, 0.035, 0.4), black, Color(-1, 0, 0), true)


static func _eagle(mb: MeshBuilder) -> void:
	var brown := Color("4b3423")
	var brown_dark := Color("332216")
	var tan := Color("d9c7a8")
	var white := Color("f6f2e6")
	var yellow := Color("f2b93b")
	_body(mb, [[-3.2, 0.5, 0.42, 0.46], [-1.5, 0.25, 0.72, 0.68], [0.8, -0.05, 0.6, 0.52], [3.8, -0.2, 0.12, 0.14]], brown, brown_dark, tan, brown_dark)
	# Bald head and hooked bill.
	_body(mb, [[-4.15, 0.78, 0.3, 0.32], [-3.45, 0.74, 0.34, 0.34], [-2.95, 0.62, 0.26, 0.26]], white, Color("e8e2d2"), white, white)
	mb.box(Vector3(0.0, 0.58, -4.45), Vector3(0.16, 0.1, 0.32), yellow, yellow.lightened(0.08), false)
	for s: float in [-1.0, 1.0]:
		_wing(mb, Vector3(s * 0.68, 0.34, -1.6), Vector3(s * 4.95, 0.26, -0.5), Vector3(s * 4.95, 0.26, 2.0), Vector3(s * 0.68, 0.3, 3.5), 0.07, brown, tan, brown_dark)
		_primary(mb, Vector3(s * 4.55, 0.26, 1.3), Vector3(s * 5.0, 0.26, 2.9), Vector3(s * 4.2, 0.28, 3.2), 0.055, brown_dark, tan, brown_dark)
		_primary(mb, Vector3(s * 4.25, 0.27, 1.8), Vector3(s * 4.72, 0.27, 3.35), Vector3(s * 3.85, 0.29, 3.55), 0.055, brown_dark, tan, brown_dark)
	_fin_z(mb, [Vector3(0.0, 0.35, 3.6), Vector3(0.0, 0.62, 4.35), Vector3(0.0, -0.08, 4.45)], 0.06, white, tan, brown_dark)
	_eye(mb, -0.14, 0.82, -3.62)
	_eye(mb, 0.14, 0.82, -3.62)


static func _flamingo(mb: MeshBuilder) -> void:
	var pink := Color("ff6f9c")
	var pink_dark := Color("d84f78")
	var pale := Color("ffe3ec")
	var black := Color("20242a")
	_body(mb, [[-4.3, 0.86, 0.24, 0.28], [-3.1, 0.78, 0.36, 0.4], [-1.5, 0.4, 0.68, 0.62], [0.6, 0.02, 0.8, 0.66], [2.6, -0.14, 0.44, 0.4], [3.8, -0.22, 0.12, 0.14]], pink, pink_dark, pale, pink_dark)
	mb.box(Vector3(0.0, 1.02, -4.55), Vector3(0.13, 0.09, 0.36), Color("22262c"), Color(-1, 0, 0), true)
	for s: float in [-1.0, 1.0]:
		_wing(mb, Vector3(s * 0.66, 0.42, -1.5), Vector3(s * 4.9, 0.34, -0.4), Vector3(s * 4.9, 0.34, 2.4), Vector3(s * 0.66, 0.36, 3.2), 0.055, pink, pale, black)
		_primary(mb, Vector3(s * 4.5, 0.34, 1.6), Vector3(s * 4.98, 0.34, 3.2), Vector3(s * 4.1, 0.36, 3.45), 0.045, black, pink_dark, black)
		_primary(mb, Vector3(s * 4.2, 0.35, 2.1), Vector3(s * 4.72, 0.35, 3.65), Vector3(s * 3.8, 0.37, 3.8), 0.045, black, pink_dark, black)
		# Long trailing leg.
		_membrane(mb, [Vector3(s * 0.2, -0.35, 2.4), Vector3(s * 0.34, -1.15, 5.05), Vector3(s * 0.18, -1.15, 5.05)], Vector3(0.0, -0.04, 0.0), pink, pale, pink_dark)
	# A short tail fan.
	_fin_z(mb, [Vector3(0.0, 0.05, 3.7), Vector3(0.0, 0.3, 4.15), Vector3(0.0, -0.15, 4.25)], 0.05, pink_dark, pale, black)
	_eye(mb, -0.11, 0.98, -4.18)
	_eye(mb, 0.11, 0.98, -4.18)


static func _manta(mb: MeshBuilder) -> void:
	var top := Color("20394f")
	var side := Color("35586c")
	var white := Color("f4f6f0")
	var dark := Color("142430")
	_body(mb, [[-3.4, 0.0, 0.55, 0.42], [-1.6, 0.05, 0.85, 0.55], [0.8, 0.0, 0.7, 0.45], [3.0, -0.08, 0.3, 0.22]], top, side, white, dark)
	# Broad diamond wing disc with a white belly.
	_membrane(mb, [Vector3(0.0, -0.12, -3.8), Vector3(5.0, -0.12, 0.2), Vector3(0.0, -0.12, 4.0), Vector3(-5.0, -0.12, 0.2)], Vector3(0.0, -0.14, 0.0), top, white, dark)
	for s: float in [-1.0, 1.0]:
		# Cephalic lobes curl forward from the nose.
		_primary(mb, Vector3(s * 0.35, -0.05, -3.15), Vector3(s * 0.85, -0.02, -4.15), Vector3(s * 0.05, -0.12, -3.55), 0.05, side, white, dark)
	# Whip tail and small dorsal ridge.
	_membrane(mb, [Vector3(-0.08, -0.05, 3.8), Vector3(0.08, -0.05, 3.8), Vector3(0.04, -0.05, 6.4), Vector3(-0.04, -0.05, 6.4)], Vector3(0.0, -0.035, 0.0), dark, side, dark)
	_fin_z(mb, [Vector3(0.0, 0.25, -0.8), Vector3(0.0, 0.62, -0.1), Vector3(0.0, 0.2, 0.7)], 0.06, top, white, dark)


static func _whale(mb: MeshBuilder) -> void:
	var top := Color("4e7fa8")
	var side := Color("8fb3cf")
	var belly := Color("eaf4f8")
	var dark := Color("27435c")
	_body(mb, [[-4.6, 0.05, 0.75, 0.72], [-2.6, 0.12, 1.15, 1.0], [0.4, 0.0, 1.25, 1.02], [2.8, -0.15, 0.75, 0.62], [4.0, -0.25, 0.28, 0.3], [4.7, -0.3, 0.08, 0.1]], top, side, belly, dark)
	for s: float in [-1.0, 1.0]:
		_primary(mb, Vector3(s * 0.75, -0.35, -1.4), Vector3(s * 2.8, -0.75, 0.2), Vector3(s * 0.75, -0.55, 1.2), 0.08, side, belly, dark)
		# Horizontal flukes.
		_wing(mb, Vector3(s * 0.28, -0.15, 4.4), Vector3(s * 3.4, -0.15, 5.1), Vector3(s * 3.4, -0.15, 5.9), Vector3(s * 0.28, -0.15, 5.2), 0.06, side, belly, dark)
	# Blowhole ridge and eye dots.
	_fin_z(mb, [Vector3(0.0, 0.85, -1.1), Vector3(0.0, 1.05, -0.4), Vector3(0.0, 0.75, 0.3)], 0.08, top, side, dark)
	_eye(mb, -0.62, 0.35, -3.7)
	_eye(mb, 0.62, 0.35, -3.7)


static func _dragon(mb: MeshBuilder) -> void:
	var red := Color("c63a2e")
	var bronze := Color("8a5a2e")
	var gold := Color("f0b94a")
	var dark := Color("3a1f16")
	var ember := MeshBuilder.emissive(Color("ff9a3c"))
	_body(mb, [[-4.2, 0.72, 0.3, 0.34], [-2.8, 0.85, 0.55, 0.55], [-0.8, 0.1, 0.75, 0.65], [1.6, -0.35, 0.55, 0.45], [4.4, -0.85, 0.1, 0.12]], red, bronze, gold, dark)
	for s: float in [-1.0, 1.0]:
		# Bat wing: inner panel plus one long finger vane.
		_wing(mb, Vector3(s * 0.55, 0.45, -1.7), Vector3(s * 4.95, 0.65, 0.2), Vector3(s * 4.95, 0.65, 2.2), Vector3(s * 0.55, 0.25, 3.4), 0.07, red, gold, ember)
		_primary(mb, Vector3(s * 4.4, 0.65, 1.0), Vector3(s * 4.98, 0.65, 3.0), Vector3(s * 3.9, 0.35, 3.7), 0.05, red, gold, ember)
		mb.box(Vector3(s * 0.22, 1.0, -4.15), Vector3(0.1, 0.5, 0.1), gold, gold.lightened(0.08), true)
		mb.box(Vector3(s * 0.38, 0.86, -3.95), Vector3(0.08, 0.34, 0.08), Color("e8d9b0"), Color(-1, 0, 0), true)
		_eye(mb, s * 0.18, 0.92, -4.05)
	# Spiked tail.
	for k in 3:
		var tz := 2.4 + float(k) * 0.75
		mb.box(Vector3(0.0, -0.72 - float(k) * 0.08, tz), Vector3(0.08, 0.34 - float(k) * 0.05, 0.08), gold, gold.lightened(0.05), true)


static func _sky_ray(mb: MeshBuilder) -> void:
	var white := Color("f7faf8")
	var pearl := Color("dfe9ee")
	var grey := Color("aebfc9")
	var dark := Color("5d7480")
	_body(mb, [[-3.6, 0.0, 0.42, 0.34], [-1.8, 0.04, 0.62, 0.5], [0.6, 0.0, 0.5, 0.38], [2.8, -0.06, 0.22, 0.16]], white, pearl, Color("eef6f8"), grey)
	# Feathered wings: three overlapping vanes per side, all white below.
	for s: float in [-1.0, 1.0]:
		_primary(mb, Vector3(s * 0.55, 0.12, -2.1), Vector3(s * 5.0, 0.12, -0.4), Vector3(s * 0.55, 0.12, 0.9), 0.045, white, pearl, grey)
		_primary(mb, Vector3(s * 0.6, 0.1, -0.7), Vector3(s * 4.95, 0.1, 0.9), Vector3(s * 0.6, 0.1, 2.2), 0.045, white, pearl, grey)
		_primary(mb, Vector3(s * 0.55, 0.08, 0.5), Vector3(s * 4.7, 0.08, 2.3), Vector3(s * 0.55, 0.08, 3.4), 0.045, white, pearl, grey)
	# Long barbed tail and small cephalic horns.
	_membrane(mb, [Vector3(-0.07, 0.02, 3.0), Vector3(0.07, 0.02, 3.0), Vector3(0.04, 0.02, 6.5), Vector3(-0.04, 0.02, 6.5)], Vector3(0.0, -0.03, 0.0), white, pearl, grey)
	for s: float in [-1.0, 1.0]:
		_primary(mb, Vector3(s * 0.18, 0.05, -3.3), Vector3(s * 0.55, 0.05, -4.25), Vector3(s * 0.02, 0.05, -3.55), 0.035, white, pearl, grey)


static func _luna_moth(mb: MeshBuilder) -> void:
	var green := Color("9fe08a")
	var pale := Color("e4f6cf")
	var edge := Color("4f8f5f")
	var body := Color("d9e8c8")
	var eye := Color("2e5f8a")
	# Two large wings per side with long tails.
	for s: float in [-1.0, 1.0]:
		_wing(mb, Vector3(s * 0.2, 0.18, -1.3), Vector3(s * 4.9, 0.18, -0.7), Vector3(s * 4.9, 0.18, 1.0), Vector3(s * 0.2, 0.18, 1.25), 0.04, green, pale, edge)
		_wing(mb, Vector3(s * 0.18, 0.16, 0.75), Vector3(s * 3.8, 0.16, 1.2), Vector3(s * 3.8, 0.16, 2.9), Vector3(s * 0.18, 0.16, 2.5), 0.04, green.lightened(0.05), pale, edge)
		# Spiralled eyespots on both wings.
		mb.disc(Vector3(s * 3.1, 0.23, -0.05), 0.42, 6, eye)
		mb.disc(Vector3(s * 3.1, 0.23, -0.05), 0.2, 5, Color("f4e6b8"))
		mb.disc(Vector3(s * 2.35, 0.21, 1.85), 0.3, 6, eye)
		mb.disc(Vector3(s * 2.35, 0.21, 1.85), 0.14, 5, Color("f4e6b8"))
		# Tails trail behind the hindwing.
		_membrane(mb, [Vector3(s * 0.08, 0.14, 2.6), Vector3(s * 0.24, 0.14, 2.6), Vector3(s * 0.3, 0.14, 4.8), Vector3(s * 0.14, 0.14, 4.8)], Vector3(0.0, -0.025, 0.0), green, pale, edge)
	_body(mb, [[-1.7, 0.12, 0.13, 0.13], [-0.3, 0.14, 0.17, 0.16], [1.1, 0.1, 0.12, 0.12]], body, body.darkened(0.08), Color("8a9a72"), body.darkened(0.2))
	for s: float in [-1.0, 1.0]:
		mb.box(Vector3(s * 0.07, 0.34, -1.95), Vector3(0.04, 0.04, 0.5), body, Color(-1, 0, 0), true)
		mb.box(Vector3(s * 0.16, 0.32, -2.15), Vector3(0.04, 0.04, 0.35), body, Color(-1, 0, 0), true)


static func _firebird(mb: MeshBuilder) -> void:
	var orange := Color("ff7a1e")
	var gold := Color("ffd23e")
	var red := Color("e83a2e")
	var ember := MeshBuilder.emissive(Color("ffb43c"))
	var dark := Color("7a2418")
	_body(mb, [[-4.0, 0.66, 0.3, 0.36], [-2.7, 0.42, 0.5, 0.5], [-0.8, 0.14, 0.78, 0.68], [1.2, -0.05, 0.8, 0.64], [3.2, -0.18, 0.42, 0.38], [4.4, -0.3, 0.12, 0.14]], orange, red, gold, dark)
	# Crest and beak.
	_membrane(mb, [Vector3(-0.08, 0.95, -3.7), Vector3(0.08, 0.95, -3.7), Vector3(0.0, 1.55, -4.5)], Vector3(0.0, -0.04, 0.0), gold, Color("e8a02c"), ember)
	mb.box(Vector3(0.0, 0.68, -4.35), Vector3(0.12, 0.08, 0.28), gold, gold.lightened(0.08), false)
	for s: float in [-1.0, 1.0]:
		_wing(mb, Vector3(s * 0.7, 0.34, -1.7), Vector3(s * 4.98, 0.3, -0.4), Vector3(s * 4.98, 0.3, 2.1), Vector3(s * 0.7, 0.3, 3.4), 0.06, orange, gold, ember)
		_primary(mb, Vector3(s * 4.55, 0.3, 1.4), Vector3(s * 4.98, 0.3, 3.0), Vector3(s * 4.15, 0.32, 3.3), 0.045, red, gold, ember)
	# Three flame tails.
	for k in 3:
		var ox := (float(k) - 1.0) * 0.28
		_membrane(mb, [Vector3(ox - 0.1, -0.2, 3.6), Vector3(ox + 0.1, -0.2, 3.6), Vector3(ox * 1.8, -0.55, 5.5)], Vector3(0.0, -0.04, 0.0), red, gold, ember)
	_fin_z(mb, [Vector3(0.0, 0.1, 3.6), Vector3(0.0, 0.55, 4.2), Vector3(0.0, -0.1, 4.3)], 0.05, orange, gold, ember)
	_eye(mb, -0.14, 0.82, -3.95)
	_eye(mb, 0.14, 0.82, -3.95)


static func _dolphin(mb: MeshBuilder) -> void:
	var top := Color("5d7f9c")
	var side := Color("9db8cc")
	var belly := Color("eef6f8")
	var dark := Color("2c4054")
	_body(mb, [[-5.0, 0.05, 0.32, 0.38], [-3.4, 0.1, 0.5, 0.55], [-0.8, 0.02, 0.68, 0.62], [1.6, -0.08, 0.48, 0.42], [3.1, -0.16, 0.22, 0.2], [3.9, -0.22, 0.06, 0.08]], top, side, belly, dark)
	mb.box(Vector3(0.0, 0.08, -5.35), Vector3(0.16, 0.1, 0.5), side, belly, false)
	for s: float in [-1.0, 1.0]:
		# Flippers and horizontal flukes.
		_primary(mb, Vector3(s * 0.5, -0.3, -0.9), Vector3(s * 1.5, -0.85, 0.2), Vector3(s * 0.5, -0.5, 1.0), 0.06, side, belly, dark)
		_wing(mb, Vector3(s * 0.18, -0.1, 3.4), Vector3(s * 2.4, -0.1, 4.1), Vector3(s * 2.4, -0.1, 4.9), Vector3(s * 0.18, -0.1, 4.3), 0.05, side, belly, dark)
	# Dorsal fin and rostrum line.
	_fin_z(mb, [Vector3(0.0, 0.55, -1.3), Vector3(0.0, 1.05, -0.5), Vector3(0.0, 0.5, 0.4)], 0.07, top, side, dark)
	_eye(mb, -0.28, 0.28, -4.55)
	_eye(mb, 0.28, 0.28, -4.55)


static func _jellyfish(mb: MeshBuilder) -> void:
	var top := Color("ff5fa2")
	var side := Color("c94f9e")
	var pale := Color("ffd9ec")
	var glow := MeshBuilder.emissive(Color("ff9ad5"))
	# Bell opens toward +z so the animal drives toward -z.
	_body(mb, [[-4.2, 0.1, 0.35, 0.35], [-2.4, 0.05, 3.1, 2.5], [-0.6, 0.0, 4.5, 3.5], [0.9, -0.05, 4.95, 3.85]], top, side, pale, side.darkened(0.25))
	# Oral arms and glowing fringe.
	for k in 4:
		var x := (float(k) - 1.5) * 1.15
		_fin_z(mb, [Vector3(x - 0.14, 0.2, 1.0), Vector3(x + 0.14, 0.2, 1.0), Vector3(x + 0.06, -1.4, 4.7), Vector3(x - 0.06, -1.4, 4.7)], 0.07, glow, pale, glow)
	# Inner bell spots.
	for k in 6:
		var a := TAU * float(k) / 6.0
		mb.box(Vector3(cos(a) * 2.2, 0.35 + sin(a) * 1.4, -1.9), Vector3(0.28, 0.28, 0.08), pale, Color(-1, 0, 0), true)
