class_name ShowFlyers
extends RefCounted
## Airborne display flyers, one rigid figure per kind. Every nose points -z,
## up is +y, figures are modelled around the origin and span about 10 m
## across their largest dimension. Faces render two-sided, so underside
## colours are drawn as real offset or reversed surfaces.


static func build(mb: MeshBuilder, kind: String) -> void:
	match kind:
		"seaplane": _seaplane(mb)
		"glider": _glider(mb)
		"rescue_plane": _rescue_plane(mb)
		"air_taxi": _air_taxi(mb)
		"carp_kite": _carp_kite(mb)
		"airship": _airship(mb)
		"balloon": _balloon(mb)
		"biplane": _biplane(mb)
		"solar_wing": _solar_wing(mb)
		"submarine": _submarine(mb)
		"research_blimp": _research_blimp(mb)
		"lava_barge": _lava_barge(mb)
		"lander": _lander(mb)
		"sky_liner": _sky_liner(mb)
		"seed_pod": _seed_pod(mb)
		"shuttle": _shuttle(mb)


# --- shared shape helpers -------------------------------------------------

## Eight-point oval ring in the xy plane at station z, ordered like the
## vehicle hulls so lofted bands face outward.
static func _ring(z: float, y: float, rx: float, ry: float, x: float = 0.0) -> Array:
	return [Vector3(x, y - ry, z), Vector3(x - rx * 0.9, y - ry * 0.55, z),
		Vector3(x - rx, y, z), Vector3(x - rx * 0.55, y + ry * 0.9, z),
		Vector3(x, y + ry, z), Vector3(x + rx * 0.55, y + ry * 0.9, z),
		Vector3(x + rx, y, z), Vector3(x + rx * 0.9, y - ry * 0.55, z)]


## specs rows are [z, y, x_radius, y_radius].
static func _rings(specs: Array, x: float = 0.0) -> Array:
	var rings: Array = []
	for s in specs:
		rings.append(_ring(float(s[0]), float(s[1]), float(s[2]), float(s[3]), x))
	return rings


## Rings stacked along +y instead of +z (for balloons and pods). specs rows
## are [y, x_radius, z_radius].
static func _vrings(specs: Array) -> Array:
	var rings: Array = []
	for s in specs:
		var row: Array = []
		for p in _ring(0.0, 0.0, float(s[1]), float(s[2])):
			row.append(Vector3(p.x, float(s[0]), -p.y))
		rings.append(row)
	return rings


## Lofts rings and caps both ends. Each cols[r] is either a Color for the
## whole band or an Array of per-point Colors for stripes around the hull.
static func _skin(mb: MeshBuilder, rings: Array, cols: Array) -> void:
	for r in range(rings.size() - 1):
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		var row = cols[r]
		for i in a.size():
			var j := (i + 1) % a.size()
			var c: Color = row[i] if row is Array else row
			mb.quad(a[i], b[i], b[j], a[j], c)
	var first = cols[0]
	var last = cols[cols.size() - 1]
	_cap(mb, rings[0], first[0] if first is Array else first)
	_cap(mb, rings[rings.size() - 1], last[0] if last is Array else last)


static func _tube(mb: MeshBuilder, specs: Array, col, x: float = 0.0) -> void:
	var cols: Array = col if col is Array and not col.is_empty() else []
	if cols.is_empty():
		for r in range(specs.size() - 1):
			cols.append(col)
	_skin(mb, _rings(specs, x), cols)


static func _cap(mb: MeshBuilder, ring: Array, col: Color) -> void:
	var c := Vector3.ZERO
	for p: Vector3 in ring:
		c += p
	c /= float(ring.size())
	for i in ring.size():
		mb.tri(c, ring[(i + 1) % ring.size()], ring[i], col)


## Thin horizontal wing as a vertical prism: top colour, underside colour,
## bottom cap included. s is the side (+-1), span is half-width.
static func _wing(mb: MeshBuilder, s: float, y0: float, y1: float, top: Color, under: Color,
		span: float, lead: float, sweep: float, chord_root: float, chord_tip: float) -> void:
	var pts := [
		Vector2(0.0, lead), Vector2(span * s, lead + sweep),
		Vector2(span * s, lead + sweep + chord_tip), Vector2(0.0, lead + chord_root),
	]
	if s < 0.0:
		pts.reverse()
	mb.prism(PackedVector2Array(pts), y0, y1, under, top, true)


## Square-section strut between two points.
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


## Nose-on propeller: two blades and a spinner, disc radius r.
static func _prop(mb: MeshBuilder, z: float, y: float, r: float, col: Color) -> void:
	mb.box(Vector3(0.0, y, z), Vector3(r * 2.0, 0.07, 0.09), col)
	mb.box(Vector3(0.0, y, z), Vector3(0.07, r * 2.0, 0.09), col)
	mb.box(Vector3(0.0, y, z - 0.2), Vector3(0.24, 0.24, 0.34), col.lightened(0.25))


# --- seaplane: high-wing floatplane ---------------------------------------

static func _seaplane(mb: MeshBuilder) -> void:
	var hull := Color("e8542f")
	var white := Color("f4f1e6")
	var dark := Color("33373f")
	_tube(mb, [[-4.4, 0.7, 0.25, 0.28], [-3.7, 0.8, 0.48, 0.55], [-2.2, 0.85, 0.62, 0.62],
		[1.4, 0.8, 0.58, 0.6], [4.3, 0.66, 0.14, 0.16]], hull)
	mb.box(Vector3(0.0, 1.32, -1.7), Vector3(0.46, 0.3, 1.0), Color("1e3a52"))
	for s in [-1.0, 1.0]:
		_wing(mb, s, 1.7, 1.85, white, Color("c9c4b4"), 4.4, -1.9, 0.8, 3.9, 2.6)
		mb.box(Vector3(s * 1.15, 1.25, -0.1), Vector3(0.07, 0.9, 0.07), dark)
		mb.box(Vector3(s * 1.5, -1.02, -0.2), Vector3(0.34, 0.42, 4.6), dark)
		_beam(mb, Vector3(s * 1.5, -0.8, -0.2), Vector3(s * 0.9, 0.7, -0.2), 0.06, dark)
		mb.box(Vector3(s * 4.45, 2.1, 0.2), Vector3(0.16, 0.16, 0.16),
			MeshBuilder.emissive(Color("ff4438") if s < 0.0 else Color("2affd0")))
	_wing(mb, 1.0, 0.95, 1.08, white, Color("c9c4b4"), 1.3, 3.3, 0.5, 1.0, 0.7)
	_wing(mb, -1.0, 0.95, 1.08, white, Color("c9c4b4"), 1.3, 3.3, 0.5, 1.0, 0.7)
	mb.quad(Vector3(0.0, 0.8, 3.2), Vector3(0.0, 0.8, 4.3), Vector3(0.0, 1.9, 3.9), Vector3(0.0, 1.6, 3.3), hull)
	_prop(mb, -4.5, 0.7, 1.15, dark)


# --- glider: long-span sailplane -------------------------------------------

static func _glider(mb: MeshBuilder) -> void:
	var white := Color("f2f4f0")
	var accent := Color("d8402f")
	var under := Color("ccd4da")
	_tube(mb, [[-4.7, 0.35, 0.1, 0.14], [-3.9, 0.42, 0.26, 0.3], [-2.6, 0.48, 0.32, 0.36],
		[1.8, 0.48, 0.3, 0.34], [3.5, 0.5, 0.2, 0.22], [4.4, 0.55, 0.06, 0.07]], white)
	mb.box(Vector3(0.0, 0.95, -1.2), Vector3(0.3, 0.28, 1.1), Color("1e3a52"))
	for s in [-1.0, 1.0]:
		_wing(mb, s, 0.55, 0.68, white, under, 4.9, -2.7, 1.5, 1.9, 1.2)
		mb.box(Vector3(s * 4.85, 0.6, -0.2), Vector3(0.35, 0.1, 1.5), accent)
		_wing(mb, s, 0.6, 0.72, white, under, 1.5, 2.9, 0.5, 1.1, 0.8)
	mb.quad(Vector3(0.0, 0.5, 2.8), Vector3(0.0, 0.5, 3.9), Vector3(0.0, 1.8, 3.5), Vector3(0.0, 1.6, 3.0), accent)
	mb.box(Vector3(0.0, 1.95, 3.3), Vector3(0.1, 0.35, 0.5), accent)


# --- rescue_plane: ski plane ------------------------------------------------

static func _rescue_plane(mb: MeshBuilder) -> void:
	var white := Color("f4f2ea")
	var red := Color("d8402f")
	var dark := Color("2e3238")
	var under := Color("e8dcc8")
	_tube(mb, [[-4.0, 0.75, 0.3, 0.34], [-3.3, 0.85, 0.55, 0.6], [-1.8, 0.9, 0.68, 0.68],
		[1.6, 0.85, 0.62, 0.62], [3.4, 0.75, 0.4, 0.44], [4.1, 0.7, 0.15, 0.17]], white)
	mb.box(Vector3(0.0, 1.38, -1.5), Vector3(0.5, 0.32, 1.1), Color("1e3a52"))
	mb.box(Vector3(0.0, 1.72, -0.5), Vector3(0.14, 0.14, 0.14), MeshBuilder.emissive(Color("f08a1e")))
	for s in [-1.0, 1.0]:
		_wing(mb, s, 1.55, 1.7, red, under, 4.6, -1.6, 0.7, 3.0, 1.9)
		_beam(mb, Vector3(s * 0.9, 0.8, -0.6), Vector3(s * 1.6, 1.5, -0.6), 0.07, dark)
		_beam(mb, Vector3(s * 0.9, 0.8, 0.9), Vector3(s * 1.6, 1.5, 0.9), 0.07, dark)
		mb.box(Vector3(s * 0.85, -0.5, 0.2), Vector3(0.14, 0.09, 5.0), dark)
		mb.box(Vector3(s * 0.85, -0.55, -2.4), Vector3(0.14, 0.16, 0.5), dark.lightened(0.15))
		_beam(mb, Vector3(s * 0.85, 0.25, -1.2), Vector3(s * 0.85, -0.44, -1.2), 0.06, dark)
		_beam(mb, Vector3(s * 0.85, 0.25, 1.1), Vector3(s * 0.85, -0.44, 1.1), 0.06, dark)
		mb.box(Vector3(s * 4.65, 1.85, 0.1), Vector3(0.16, 0.16, 0.16),
			MeshBuilder.emissive(Color("ff4438") if s < 0.0 else Color("2affd0")))
	_wing(mb, 1.0, 0.9, 1.02, red, under, 1.5, 3.1, 0.5, 1.0, 0.7)
	_wing(mb, -1.0, 0.9, 1.02, red, under, 1.5, 3.1, 0.5, 1.0, 0.7)
	mb.quad(Vector3(0.0, 0.75, 3.1), Vector3(0.0, 0.75, 4.1), Vector3(0.0, 1.9, 3.7), Vector3(0.0, 1.7, 3.3), red)
	_prop(mb, -4.05, 0.75, 1.0, dark)


# --- air_taxi: small high-wing airliner -------------------------------------

static func _air_taxi(mb: MeshBuilder) -> void:
	var white := Color("eef2f4")
	var teal := Color("18a8c8")
	var dark := Color("2c3238")
	_tube(mb, [[-3.6, 0.8, 0.35, 0.4], [-2.8, 0.9, 0.62, 0.66], [-1.2, 0.95, 0.7, 0.72],
		[2.2, 0.9, 0.66, 0.68], [3.3, 0.8, 0.45, 0.5], [3.9, 0.75, 0.16, 0.18]], white)
	for s in [-1.0, 1.0]:
		mb.box(Vector3(s * 0.64, 1.05, -0.2), Vector3(0.05, 0.3, 3.6), Color("1e3a52"))
		_wing(mb, s, 1.35, 1.5, teal, Color("d8ecf2"), 4.3, -1.2, 0.4, 2.6, 1.6)
		_wing(mb, s, 0.62, 0.74, teal, Color("d8ecf2"), 1.4, 2.8, 0.5, 1.0, 0.7)
		mb.box(Vector3(s * 4.35, 1.55, -0.4), Vector3(0.16, 0.16, 0.16),
			MeshBuilder.emissive(Color("ff4438") if s < 0.0 else Color("2affd0")))
	mb.box(Vector3(0.0, 0.18, 0.5), Vector3(1.1, 0.14, 3.6), teal)
	mb.quad(Vector3(0.0, 0.7, 2.9), Vector3(0.0, 0.7, 3.9), Vector3(0.0, 1.8, 3.5), Vector3(0.0, 1.6, 3.2), teal)
	mb.box(Vector3(0.0, 1.55, -3.85), Vector3(0.14, 0.14, 0.1), MeshBuilder.emissive(Color("fff0b8")))
	_prop(mb, -3.95, 0.8, 0.95, dark)


# --- carp_kite: Japanese koi windsock ----------------------------------------

static func _carp_kite(mb: MeshBuilder) -> void:
	var orange := Color("f07f1e")
	var white := Color("f6f2e8")
	var red := Color("d8402f")
	var dark := Color("2c3238")
	_skin(mb, _rings([[-4.3, 0.0, 0.42, 0.5], [-3.2, 0.0, 0.6, 0.68], [-1.4, 0.0, 0.62, 0.7],
		[0.8, 0.0, 0.55, 0.62], [2.4, 0.0, 0.4, 0.48], [3.4, 0.0, 0.22, 0.28], [4.1, 0.0, 0.08, 0.12]]),
		[white, orange, white, orange, orange, white])
	for s in [-1.0, 1.0]:
		mb.box(Vector3(s * 0.34, -0.02, -4.7), Vector3(0.6, 0.04, 0.04), dark)
		mb.box(Vector3(s * 0.3, 0.16, -3.95), Vector3(0.1, 0.1, 0.06), MeshBuilder.emissive(Color("fff4c8")))
		mb.tri(Vector3(s * 0.5, -0.05, -0.9), Vector3(s * 1.0, -0.45, -0.5), Vector3(s * 0.55, 0.0, -0.2), red)
	mb.tri(Vector3(0.0, 0.55, -0.6), Vector3(0.0, 0.55, 1.6), Vector3(0.0, 1.1, 0.4), orange)
	mb.tri(Vector3(0.0, -0.55, 1.2), Vector3(0.0, -1.0, 2.2), Vector3(0.0, -0.5, 1.4), red)
	mb.tri(Vector3(0.0, 0.0, 4.0), Vector3(0.0, 1.0, 5.0), Vector3(0.0, 0.25, 4.7), orange)
	mb.tri(Vector3(0.0, 0.0, 4.0), Vector3(0.0, -0.9, 5.0), Vector3(0.0, -0.25, 4.7), red)


# --- airship: striped envelope over a wooden ship ----------------------------

static func _airship(mb: MeshBuilder) -> void:
	var cream := Color("e8d9b8")
	var red := Color("c8402f")
	var wood := Color("6e4a2c")
	var deck := Color("8a5f3a")
	var rope := Color("4a3a28")
	var y := 1.7
	var gore: Array = []
	for r in 5:
		gore.append([cream, red, cream, red, cream, red, cream, red, cream, red])
	_skin(mb, _rings([[-3.5, y, 0.12, 0.12], [-2.7, y, 1.15, 0.95], [-1.3, y, 1.5, 1.25],
		[1.5, y, 1.45, 1.2], [2.9, y, 0.75, 0.65], [3.5, y, 0.1, 0.1]]), gore)
	mb.prism(PackedVector2Array([Vector2(0, -3.3), Vector2(1.05, -2.5), Vector2(1.25, -0.4),
		Vector2(1.25, 2.0), Vector2(0.8, 3.1), Vector2(0, 3.4), Vector2(-0.8, 3.1),
		Vector2(-1.25, 2.0), Vector2(-1.25, -0.4), Vector2(-1.05, -2.5)]), -2.12, -0.8, wood, deck, true)
	for side: int in [-1, 1]:
		for i in 5:
			mb.box(Vector3(side * 1.25, -1.28, -0.26 + 0.5 * i), Vector3(0.06, 0.3, 0.32),
				MeshBuilder.emissive(Color("ffd575")))
	mb.box(Vector3(0.0, -1.4, 2.6), Vector3(1.0, 0.9, 0.8), wood.lightened(0.12))
	mb.box(Vector3(0.0, -1.7, -3.6), Vector3(0.34, 1.3, 0.5), Color("d8a83a"))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(sx * 1.1, -0.8, sz * 1.6), Vector3(sx * 0.7, 0.6, sz * 1.2), 0.05, rope)
	mb.quad(Vector3(0.0, 1.74, 2.7), Vector3(0.0, 1.74, 3.9), Vector3(0.0, 3.3, 3.6), Vector3(0.0, 3.1, 3.3), red)


# --- balloon: striped hot-air balloon ----------------------------------------

static func _balloon(mb: MeshBuilder) -> void:
	var bands := [Color("e23b3b"), Color("f2a01e"), Color("f2d01e"),
		Color("3fae4a"), Color("3f7fd8"), Color("9a4fd0")]
	_skin(mb, _vrings([[-4.3, 0.15, 0.15], [-3.2, 2.3, 2.0], [-1.9, 3.1, 2.6],
		[0.0, 3.3, 2.8], [1.9, 3.1, 2.6], [3.2, 2.3, 2.0], [4.3, 0.15, 0.15]]), bands)
	mb.box(Vector3(0.0, -5.3, 0.0), Vector3(1.2, 1.0, 1.2), Color("7a4a26"))
	mb.box(Vector3(0.0, -4.75, 0.0), Vector3(1.34, 0.16, 1.34), Color("5a3418"))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(sx * 0.55, -4.85, sz * 0.55), Vector3(sx * 1.5, -3.5, sz * 1.3), 0.05, Color("3a2c1c"))


# --- biplane: stacked-wing classic -------------------------------------------

static func _biplane(mb: MeshBuilder) -> void:
	var cream := Color("f2e6c8")
	var red := Color("d8402f")
	var dark := Color("2c3238")
	_tube(mb, [[-3.9, 0.7, 0.35, 0.4], [-3.1, 0.75, 0.6, 0.62], [-1.5, 0.8, 0.66, 0.68],
		[1.8, 0.78, 0.6, 0.62], [3.2, 0.7, 0.4, 0.45], [3.9, 0.65, 0.16, 0.18]], cream)
	mb.box(Vector3(0.0, 1.18, -0.6), Vector3(0.42, 0.2, 0.9), dark)
	for s in [-1.0, 1.0]:
		_wing(mb, s, 1.95, 2.08, red, Color("e8d9b8"), 4.5, -1.5, 0.9, 2.4, 1.4)
		_wing(mb, s, 0.85, 0.98, cream, Color("c9b98a"), 4.0, -0.9, 0.6, 2.0, 1.2)
		_beam(mb, Vector3(s * 0.8, 1.0, -0.4), Vector3(s * 0.8, 1.9, -0.4), 0.07, dark)
		_beam(mb, Vector3(s * 0.8, 1.0, 0.6), Vector3(s * 0.8, 1.9, 0.6), 0.07, dark)
		_beam(mb, Vector3(s * 3.6, 1.0, -0.2), Vector3(s * 3.6, 1.9, -0.2), 0.06, dark)
		_wing(mb, s, 0.62, 0.74, cream, Color("c9b98a"), 1.4, 2.7, 0.5, 1.0, 0.7)
	mb.quad(Vector3(0.0, 0.65, 2.8), Vector3(0.0, 0.65, 3.9), Vector3(0.0, 1.6, 3.5), Vector3(0.0, 1.4, 3.0), cream)
	mb.tri(Vector3(0.0, 1.4, 3.0), Vector3(0.0, 1.6, 3.5), Vector3(0.0, 2.1, 3.3), red)
	_prop(mb, -3.95, 0.7, 1.1, dark)


# --- solar_wing: mirrored solar sail -----------------------------------------

static func _solar_wing(mb: MeshBuilder) -> void:
	var mirror := Color("dfe8f2")
	var blue := Color("2f6fd8")
	var dark := Color("3a4048")
	mb.box(Vector3(0.0, 0.0, -0.4), Vector3(0.4, 0.4, 7.6), dark)
	for s in [-1.0, 1.0]:
		_wing(mb, s, 0.1, 0.22, mirror, Color("9aa8bc"), 4.8, -2.4, 0.0, 4.6, 4.6)
		for i in 3:
			mb.box(Vector3(s * 2.4, 0.24, -1.2 + float(i) * 1.6), Vector3(4.2, 0.02, 0.08), blue.darkened(0.15))
		mb.box(Vector3(s * 4.85, 0.16, 0.0), Vector3(0.16, 0.16, 0.16),
			MeshBuilder.emissive(Color("ff4438") if s < 0.0 else Color("2affd0")))
	mb.box(Vector3(0.0, 0.8, -3.9), Vector3(0.08, 1.3, 0.08), dark)
	mb.box(Vector3(0.0, 1.5, -3.9), Vector3(0.14, 0.14, 0.14), MeshBuilder.emissive(Color("ff3828")))


# --- submarine: flying submersible -------------------------------------------

static func _submarine(mb: MeshBuilder) -> void:
	var hull := Color("2e4a5a")
	var deck := Color("4a6a7a")
	var dark := Color("1e2830")
	_tube(mb, [[-4.2, 0.0, 0.5, 0.55], [-3.4, 0.0, 0.85, 0.8], [-1.6, 0.0, 0.95, 0.85],
		[1.8, 0.0, 0.9, 0.82], [3.4, 0.0, 0.6, 0.6], [4.1, 0.0, 0.2, 0.22]], hull)
	mb.box(Vector3(0.0, 1.0, -0.6), Vector3(0.5, 0.7, 1.3), deck)
	mb.box(Vector3(0.0, 1.55, -1.1), Vector3(0.16, 0.7, 0.16), deck)
	mb.box(Vector3(0.0, 1.92, -1.1), Vector3(0.3, 0.12, 0.2), dark)
	for s in [-1.0, 1.0]:
		for i in 3:
			mb.box(Vector3(s * 0.88, 0.05, -2.2 + float(i) * 1.4), Vector3(0.05, 0.18, 0.18), MeshBuilder.emissive(Color("ffd86a")))
		mb.tri(Vector3(s * 0.7, 0.0, 3.3), Vector3(s * 1.5, 0.0, 4.4), Vector3(s * 0.7, 0.0, 4.2), deck)
	mb.tri(Vector3(0.0, 0.6, 3.2), Vector3(0.0, 1.35, 4.3), Vector3(0.0, 0.6, 4.2), deck)
	mb.tri(Vector3(0.0, -0.6, 3.2), Vector3(0.0, -1.25, 4.3), Vector3(0.0, -0.6, 4.2), deck)
	mb.box(Vector3(0.0, 0.0, 4.35), Vector3(1.5, 0.07, 0.07), dark)
	mb.box(Vector3(0.0, 0.0, 4.35), Vector3(0.07, 1.5, 0.07), dark)
	mb.box(Vector3(0.0, 0.0, 4.35), Vector3(0.2, 0.2, 0.2), deck)
	mb.box(Vector3(0.0, 0.1, -4.25), Vector3(0.2, 0.2, 0.1), MeshBuilder.emissive(Color("fff0b8")))


# --- research_blimp: long survey airship --------------------------------------

static func _research_blimp(mb: MeshBuilder) -> void:
	var white := Color("eef1f4")
	var gray := Color("c8cdd6")
	var red := Color("d8402f")
	var dark := Color("3a4048")
	var pt: Array = [gray, gray, white, white, white, white, white, white, white, gray]
	var cols: Array = []
	for r in 5:
		cols.append(pt)
	_skin(mb, _rings([[-4.5, 0.0, 0.12, 0.12], [-3.7, 0.0, 1.15, 1.05], [-2.2, 0.0, 1.5, 1.35],
		[2.4, 0.0, 1.5, 1.35], [3.7, 0.0, 1.1, 1.0], [4.5, 0.0, 0.1, 0.1]]), cols)
	mb.box(Vector3(0.0, -2.1, 0.3), Vector3(1.5, 0.9, 3.4), Color("d8dde4"))
	mb.box(Vector3(0.0, -1.95, 0.3), Vector3(1.53, 0.28, 2.6), MeshBuilder.emissive(Color("ffd88a")))
	_beam(mb, Vector3(-0.6, -1.65, -1.0), Vector3(-0.5, -1.2, -1.0), 0.05, dark)
	_beam(mb, Vector3(0.6, -1.65, 1.4), Vector3(0.5, -1.2, 1.4), 0.05, dark)
	mb.tri(Vector3(0.0, 0.0, 3.2), Vector3(0.0, 0.0, 5.1), Vector3(0.0, 1.9, 4.7), red)
	mb.tri(Vector3(0.0, 0.0, 3.2), Vector3(0.0, 0.0, 5.1), Vector3(0.0, -1.9, 4.7), red)
	for s in [-1.0, 1.0]:
		mb.tri(Vector3(s * 0.4, 0.0, 3.35), Vector3(s * 2.0, 0.0, 5.0), Vector3(s * 0.2, 0.0, 4.05), red)
	mb.box(Vector3(0.0, 2.0, 4.7), Vector3(0.14, 0.14, 0.14), MeshBuilder.emissive(Color("ff3828")))


# --- lava_barge: flying foundry -----------------------------------------------

static func _lava_barge(mb: MeshBuilder) -> void:
	var iron := Color("3a3f46")
	var rust := Color("8a4a2c")
	var dark := Color("22262c")
	var lava := Color("ff7a1e")
	mb.box(Vector3(0.0, -0.15, 0.2), Vector3(3.6, 0.6, 2.0), iron.darkened(0.15))
	mb.box(Vector3(0.0, 0.4, 0.2), Vector3(4.6, 0.7, 2.8), iron)
	mb.box(Vector3(0.0, -0.52, 0.2), Vector3(2.4, 0.08, 1.4), MeshBuilder.emissive(lava))
	mb.box(Vector3(-1.2, 0.82, -0.4), Vector3(1.6, 0.35, 1.4), rust)
	mb.box(Vector3(-1.2, 1.06, -0.4), Vector3(1.2, 0.1, 1.0), MeshBuilder.emissive(lava))
	for x in [-1.8, -0.4]:
		mb.cylinder(Vector3(x, 0.8, 0.9), 0.22, 1.4, 6, dark, dark.lightened(0.1))
		mb.cylinder(Vector3(x, 2.15, 0.9), 0.27, 0.25, 6, rust, rust)
	mb.box(Vector3(0.9, 0.95, -0.5), Vector3(1.0, 0.5, 0.9), iron.lightened(0.1))
	_beam(mb, Vector3(0.9, 0.85, -0.9), Vector3(0.9, 0.1, -1.9), 0.16, rust)
	mb.box(Vector3(0.9, 0.1, -2.2), Vector3(0.55, 0.35, 0.55), dark)
	mb.box(Vector3(0.9, 0.28, -2.2), Vector3(0.4, 0.06, 0.4), MeshBuilder.emissive(lava))
	for s in [-1.0, 1.0]:
		_wing(mb, s, 0.25, 0.4, iron.lightened(0.08), dark, 2.6, -1.1, 0.4, 1.6, 1.0)
		_wing(mb, s, 0.3, 0.42, iron.lightened(0.08), dark, 1.2, 2.0, 0.4, 0.9, 0.6)
	mb.tri(Vector3(0.0, 0.4, 1.7), Vector3(0.0, 1.0, 2.6), Vector3(0.0, 0.4, 2.5), rust)
	mb.box(Vector3(0.6, 0.2, 0.9), Vector3(0.08, 0.08, 0.3), MeshBuilder.emissive(Color("ffd86a")))


# --- lander: legged hopper -------------------------------------------------

static func _lander(mb: MeshBuilder) -> void:
	var body := Color("f0ede4")
	var orange := Color("e8702f")
	var dark := Color("3a4048")
	var pt: Array = [orange, orange, orange, body, body, body, body, body, orange, orange]
	var cols: Array = []
	for r in 5:
		cols.append(pt)
	_skin(mb, _rings([[-3.4, 0.0, 0.45, 0.5], [-2.6, 0.0, 0.62, 0.66], [-1.0, 0.0, 0.66, 0.7],
		[1.8, 0.0, 0.6, 0.64], [3.2, 0.0, 0.4, 0.44], [3.9, 0.0, 0.15, 0.17]]), cols)
	mb.box(Vector3(0.0, 0.82, -0.9), Vector3(0.4, 0.24, 1.0), Color("1e3a52"))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(sx * 0.5, -0.25, sz * 0.8 + 0.3), Vector3(sx * 1.3, -1.55, sz * 1.25 + 0.6), 0.08, dark)
			mb.box(Vector3(sx * 1.32, -1.58, sz * 1.27 + 0.62), Vector3(0.4, 0.1, 0.4), dark)
	mb.cylinder(Vector3(0.0, -0.75, 2.9), 0.3, 0.6, 8, dark, dark.lightened(0.1))
	mb.box(Vector3(0.0, -0.81, 2.9), Vector3(0.4, 0.13, 0.4), MeshBuilder.emissive(Color("ffb050")))
	for s in [-1.0, 1.0]:
		mb.box(Vector3(s * 0.68, 0.2, 1.9), Vector3(0.08, 0.1, 0.3), MeshBuilder.emissive(Color("ff9a3a")))


# --- sky_liner: luxury yacht on wings -----------------------------------------

static func _sky_liner(mb: MeshBuilder) -> void:
	var hull := Color("f2f0e8")
	var deck := Color("c8b98a")
	var white := Color("eef2f6")
	var under := Color("dfe6ee")
	mb.prism(PackedVector2Array([Vector2(0, -3.2), Vector2(1.0, -2.4), Vector2(1.15, -0.6),
		Vector2(1.0, 1.8), Vector2(0.6, 2.6), Vector2(0, 2.9), Vector2(-0.6, 2.6),
		Vector2(-1.0, 1.8), Vector2(-1.15, -0.6), Vector2(-1.0, -2.4)]), -1.35, -0.5, hull, deck, true)
	mb.box(Vector3(0.0, -0.15, -0.6), Vector3(1.5, 0.9, 2.6), hull)
	mb.box(Vector3(0.0, -0.05, -0.6), Vector3(1.54, 0.3, 2.2), MeshBuilder.emissive(Color("ffd88a")))
	mb.box(Vector3(0.0, 0.45, 0.4), Vector3(1.0, 0.6, 1.4), hull)
	mb.box(Vector3(0.0, 1.0, 0.4), Vector3(0.08, 0.9, 0.08), Color("8a94a4"))
	for s in [-1.0, 1.0]:
		_wing(mb, s, 0.15, 0.3, white, under, 4.8, -2.0, 0.6, 3.6, 2.0)
		_beam(mb, Vector3(s * 0.9, -0.5, 0.0), Vector3(s * 1.3, 0.1, 0.0), 0.09, Color("8a94a4"))
		_beam(mb, Vector3(s * 0.9, -0.5, -1.4), Vector3(s * 1.3, 0.1, -1.4), 0.09, Color("8a94a4"))
		_wing(mb, s, 0.12, 0.24, white, under, 1.5, 2.2, 0.5, 1.2, 0.8)


# --- seed_pod: floating seed with feathery crown ------------------------------

static func _seed_pod(mb: MeshBuilder) -> void:
	var husk := Color("8a5a2c")
	var down := Color("efe6d0")
	var bands := [Color("6e4520"), husk, Color("a8763f"), husk]
	_skin(mb, _vrings([[-1.7, 0.05, 0.05], [-1.3, 0.55, 0.7], [-0.7, 0.75, 0.95],
		[0.0, 0.7, 0.9], [0.6, 0.4, 0.55]]), bands)
	mb.cone(Vector3(0.0, 0.4, 0.0), 2.2, 1.9, 12, down, 0.0, 0.3)
	for i in 8:
		var a := TAU * float(i) / 8.0
		_beam(mb, Vector3(cos(a) * 1.1, 0.9, sin(a) * 1.1), Vector3(cos(a) * 2.5, 2.3, sin(a) * 2.5), 0.04, down.lightened(0.08))


# --- shuttle: winged orbiter ----------------------------------------------------

static func _shuttle(mb: MeshBuilder) -> void:
	var white := Color("eef0f2")
	var gray := Color("c8ccd4")
	var dark := Color("3a4048")
	_tube(mb, [[-4.6, 0.0, 0.18, 0.22], [-3.9, 0.0, 0.4, 0.45], [-2.4, 0.0, 0.55, 0.58],
		[1.6, 0.0, 0.55, 0.58], [3.2, 0.0, 0.45, 0.48], [4.0, 0.0, 0.3, 0.32], [4.5, 0.0, 0.12, 0.14]], white)
	for s in [-1.0, 1.0]:
		mb.box(Vector3(s * 0.28, 0.45, -2.7), Vector3(0.34, 0.2, 0.55), Color("20354e"))
		_wing(mb, s, -0.12, 0.0, white, gray, 4.2, -0.9, 3.4, 2.4, 0.5)
	mb.quad(Vector3(0.0, 0.4, 2.9), Vector3(0.0, 0.4, 4.0), Vector3(0.0, 2.3, 3.6), Vector3(0.0, 2.0, 3.1), white)
	mb.tri(Vector3(0.0, 2.0, 3.1), Vector3(0.0, 2.3, 3.6), Vector3(0.0, 2.5, 3.5), gray)
	for x in [-0.35, 0.0, 0.35]:
		mb.box(Vector3(x, -0.5, 3.9), Vector3(0.3, 0.3, 0.6), dark)
		mb.box(Vector3(x, -0.5, 4.25), Vector3(0.2, 0.2, 0.08), MeshBuilder.emissive(Color("ffb060")))
