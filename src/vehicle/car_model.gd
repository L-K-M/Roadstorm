class_name CarModel
extends RefCounted
## Builds low-poly, flat-shaded car bodies by lofting cross-section rings.
##
## Local frame: x right, y up, -z forward; the origin is on the ground under
## the middle of the car. A ring is
## [z, low_w, low_y, mid_w, mid_y, belt_w, belt_y, top_w, top_y, crown_y]
## (half widths), and each section between two rings has a kind that decides
## which bands are glass, body or stripe.

const STRIPE_W := 0.2
const WHEEL_RADIUS := 0.34
const WHEEL_WIDTH := 0.27

const MODELS := {
	"wedge": {
		"rings": [
			[-2.2, 0.70, 0.28, 0.78, 0.40, 0.74, 0.50, 0.66, 0.52, 0.53],
			[-1.95, 0.88, 0.24, 0.96, 0.42, 0.92, 0.58, 0.84, 0.62, 0.63],
			[-1.2, 0.92, 0.24, 0.98, 0.50, 0.94, 0.70, 0.84, 0.74, 0.76],
			[-0.5, 0.94, 0.24, 0.99, 0.54, 0.94, 0.80, 0.84, 0.84, 0.86],
			[0.2, 0.95, 0.24, 0.99, 0.56, 0.92, 0.82, 0.62, 1.12, 1.14],
			[0.85, 0.95, 0.24, 0.99, 0.56, 0.92, 0.84, 0.62, 1.10, 1.12],
			[1.55, 0.96, 0.26, 1.0, 0.58, 0.95, 0.86, 0.86, 0.90, 0.91],
			[2.15, 0.94, 0.30, 0.98, 0.60, 0.94, 0.86, 0.86, 0.90, 0.91],
		],
		"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
		"wheels": [[-1.3, 0.84], [1.3, 0.86]],
		"wing": [2.0, 1.12, 0.92],
	},
	"hatch": {
		"rings": [
			[-2.0, 0.84, 0.30, 0.88, 0.45, 0.86, 0.62, 0.80, 0.66, 0.67],
			[-1.75, 0.88, 0.28, 0.92, 0.50, 0.90, 0.74, 0.84, 0.80, 0.81],
			[-0.95, 0.90, 0.28, 0.94, 0.55, 0.90, 0.86, 0.82, 0.90, 0.92],
			[-0.55, 0.90, 0.28, 0.94, 0.56, 0.88, 0.90, 0.78, 0.94, 0.95],
			[0.2, 0.90, 0.28, 0.94, 0.56, 0.84, 0.94, 0.70, 1.36, 1.38],
			[1.35, 0.90, 0.28, 0.94, 0.56, 0.84, 0.96, 0.70, 1.34, 1.36],
			[1.8, 0.90, 0.30, 0.94, 0.58, 0.88, 0.92, 0.80, 1.02, 1.03],
			[1.95, 0.88, 0.32, 0.92, 0.60, 0.88, 0.90, 0.80, 0.96, 0.97],
		],
		"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
		"wheels": [[-1.22, 0.80], [1.22, 0.80]],
		"roof_wing": [1.38, 1.36, 0.72],
	},
	"muscle": {
		"rings": [
			[-2.4, 0.86, 0.30, 0.92, 0.48, 0.90, 0.70, 0.82, 0.74, 0.75],
			[-2.2, 0.92, 0.28, 0.98, 0.50, 0.96, 0.78, 0.86, 0.82, 0.84],
			[-0.7, 0.94, 0.28, 1.0, 0.52, 0.96, 0.86, 0.84, 0.90, 0.95],
			[-0.35, 0.94, 0.28, 1.0, 0.52, 0.95, 0.88, 0.84, 0.92, 0.95],
			[0.4, 0.94, 0.28, 1.0, 0.52, 0.90, 0.92, 0.68, 1.24, 1.26],
			[1.0, 0.94, 0.28, 1.0, 0.52, 0.90, 0.92, 0.68, 1.20, 1.22],
			[1.95, 0.95, 0.30, 1.0, 0.54, 0.94, 0.90, 0.84, 0.96, 0.97],
			[2.35, 0.94, 0.32, 0.98, 0.56, 0.94, 0.94, 0.86, 1.0, 1.0],
		],
		"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
		"wheels": [[-1.45, 0.86], [1.45, 0.88]],
		"scoop": [-1.3, 0.95],
	},
	"sedan": {
		"rings": [
			[-2.3, 0.82, 0.32, 0.86, 0.48, 0.86, 0.72, 0.80, 0.76, 0.77],
			[-2.1, 0.86, 0.30, 0.90, 0.50, 0.88, 0.78, 0.82, 0.82, 0.83],
			[-1.0, 0.88, 0.30, 0.92, 0.52, 0.88, 0.84, 0.82, 0.88, 0.90],
			[-0.6, 0.88, 0.30, 0.92, 0.52, 0.86, 0.88, 0.80, 0.90, 0.92],
			[0.1, 0.88, 0.30, 0.92, 0.52, 0.84, 0.92, 0.70, 1.38, 1.40],
			[1.0, 0.88, 0.30, 0.92, 0.52, 0.84, 0.92, 0.70, 1.38, 1.40],
			[1.5, 0.88, 0.30, 0.92, 0.54, 0.86, 0.90, 0.80, 0.94, 0.95],
			[2.3, 0.86, 0.32, 0.90, 0.56, 0.86, 0.90, 0.80, 0.93, 0.94],
		],
		"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
		"wheels": [[-1.4, 0.82], [1.4, 0.82]],
		"plain": true,
	},
	"van": {
		"rings": [
			[-2.45, 0.90, 0.35, 0.94, 0.55, 0.94, 0.85, 0.90, 0.90, 0.92],
			[-2.2, 0.94, 0.33, 0.98, 0.58, 0.98, 0.95, 0.94, 1.0, 1.02],
			[-1.6, 0.96, 0.33, 1.0, 0.60, 0.98, 1.05, 0.92, 1.10, 1.12],
			[-1.0, 0.96, 0.33, 1.0, 0.60, 0.98, 1.10, 0.94, 1.95, 1.98],
			[-0.2, 0.96, 0.33, 1.0, 0.60, 0.98, 1.10, 0.94, 1.97, 2.0],
			[2.3, 0.96, 0.33, 1.0, 0.60, 0.98, 1.10, 0.94, 1.97, 2.0],
			[2.45, 0.94, 0.35, 0.98, 0.62, 0.96, 1.10, 0.92, 1.92, 1.94],
		],
		"sections": ["nose", "hood", "windshield", "roof", "deck", "deck"],
		"wheels": [[-1.65, 0.86], [1.6, 0.86]],
		"plain": true,
	},
	"truck": {
		"rings": [
			[-4.25, 1.05, 0.45, 1.10, 0.80, 1.10, 1.50, 1.05, 1.60, 1.62],
			[-4.05, 1.10, 0.45, 1.15, 0.85, 1.15, 1.55, 1.10, 1.65, 1.67],
			[-3.6, 1.12, 0.45, 1.16, 0.90, 1.14, 1.60, 1.08, 2.50, 2.55],
			[-2.45, 1.12, 0.45, 1.16, 0.90, 1.14, 1.60, 1.08, 2.55, 2.60],
		],
		"sections": ["nose", "windshield", "roof"],
		"wheels": [[-3.4, 1.1], [2.2, 1.1], [3.4, 1.1]],
		"wheel_r": 0.5,
		"cargo": [-2.3, 4.25, 1.22, 1.1, 3.7],
		"plain": true,
	},
	"spider": {
		"rings": [
			[-2.05, 0.70, 0.28, 0.78, 0.40, 0.76, 0.52, 0.68, 0.56, 0.57],
			[-1.8, 0.84, 0.26, 0.90, 0.44, 0.88, 0.62, 0.80, 0.66, 0.68],
			[-0.9, 0.88, 0.26, 0.92, 0.50, 0.90, 0.72, 0.80, 0.76, 0.78],
			[-0.45, 0.88, 0.26, 0.92, 0.52, 0.90, 0.76, 0.80, 0.78, 0.78],
			[0.75, 0.88, 0.26, 0.92, 0.52, 0.90, 0.78, 0.80, 0.78, 0.78],
			[1.2, 0.90, 0.26, 0.93, 0.54, 0.90, 0.80, 0.82, 0.86, 0.90],
			[1.95, 0.88, 0.30, 0.92, 0.56, 0.88, 0.80, 0.80, 0.84, 0.86],
		],
		"sections": ["nose", "hood", "hood", "cockpit", "deck", "deck"],
		"wheels": [[-1.25, 0.80], [1.25, 0.82]],
		"open": true,
	},
}


## Builds the body (everything that does not move relative to the chassis).
static func build_body(model: String, livery: Array, number: int) -> MeshBuilder:
	var m: Dictionary = MODELS.get(model, MODELS["wedge"])
	var body: Color = livery[0]
	var stripe: Color = livery[1]
	var disc: Color = livery[2]
	var digit: Color = livery[3]
	var glass := Color("26364a")
	var dark := Color("1c1c22")
	var interior := Color("2a2226")
	var mb := MeshBuilder.new()
	var rings: Array = m.rings
	var sections: Array = m.sections
	var pts: Array = []
	for r in rings:
		pts.push_back(_ring_points(r))
	for i in sections.size():
		var kind: String = sections[i]
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		var cols := _section_colors(kind, body, body if m.get("plain", false) else stripe, glass, dark, interior)
		for k in a.size():
			var j := (k + 1) % a.size()
			mb.quad(a[k], b[k], b[j], a[j], cols[k])
	_cap(mb, pts[0], body.darkened(0.08))
	_cap(mb, pts[pts.size() - 1], body.darkened(0.12))
	var front: Array = rings[0]
	var rear: Array = rings[rings.size() - 1]
	_front_details(mb, front, body)
	_rear_details(mb, rear, body)
	if m.has("cargo"):
		var cg: Array = m.cargo
		var z0 := float(cg[0])
		var z1 := float(cg[1])
		var hw := float(cg[2])
		var y0 := float(cg[3])
		var y1 := float(cg[4])
		mb.box(Vector3(0.0, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(hw * 2.0, y1 - y0, z1 - z0), stripe, stripe.lightened(0.15), true)
		mb.box(Vector3(0.0, y0 - 0.12, (z0 + z1) * 0.5), Vector3(hw * 1.2, 0.25, z1 - z0), dark)
		mb.box(Vector3(0.0, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(hw * 2.0 + 0.04, 0.3, z1 - z0 + 0.04), body)
	if m.get("plain", false):
		_underside(mb, m)
		return mb
	# Roof or bonnet number for the chase view, and door numbers.
	var crown_ring: Array = rings[4] if not m.get("open", false) else rings[2]
	var crown_z := (float(rings[4][0]) + float(rings[5][0])) * 0.5 if not m.get("open", false) else (float(rings[1][0]) + float(rings[2][0])) * 0.5
	var crown_y := minf(float(rings[4][9]), float(rings[5][9])) if not m.get("open", false) else float(crown_ring[9])
	_number_top(mb, Vector3(0.0, crown_y + 0.012, crown_z), 0.3, number, disc, digit)
	var door_ring: Array = rings[3]
	var door_x := float(door_ring[3]) + 0.012
	var door_y := (float(door_ring[4]) + float(door_ring[6])) * 0.5 - 0.02
	var door_z := float(door_ring[0]) + 0.55
	_number_side(mb, Vector3(door_x, door_y, door_z), 0.2, number, disc, digit, 1.0)
	_number_side(mb, Vector3(-door_x, door_y, door_z), 0.2, number, disc, digit, -1.0)
	if m.has("wing"):
		var w: Array = m.wing
		_wing(mb, float(w[0]), float(w[1]), float(w[2]), stripe, body)
	if m.has("roof_wing"):
		var w2: Array = m.roof_wing
		mb.box(Vector3(0.0, float(w2[1]) + 0.03, float(w2[0])), Vector3(float(w2[2]) * 2.0, 0.06, 0.4), stripe)
	if m.has("scoop"):
		var sc: Array = m.scoop
		mb.box(Vector3(0.0, float(sc[1]) + 0.06, float(sc[0])), Vector3(0.5, 0.14, 0.8), dark)
	if m.get("open", false):
		_cockpit(mb, rings, body, stripe, glass)
	# Underside, so jumps never show a hollow car.
	var lo: Array = rings[1]
	var hi: Array = rings[rings.size() - 2]
	mb.quad(Vector3(-float(lo[1]), 0.22, float(lo[0])), Vector3(float(lo[1]), 0.22, float(lo[0])), Vector3(float(hi[1]), 0.22, float(hi[0])), Vector3(-float(hi[1]), 0.22, float(hi[0])), dark)
	return mb


## Underside for civilian bodies.
static func _underside(mb: MeshBuilder, m: Dictionary) -> void:
	var rings: Array = m.rings
	var lo: Array = rings[1]
	var hi: Array = rings[rings.size() - 2]
	mb.quad(Vector3(-float(lo[1]), 0.24, float(lo[0])), Vector3(float(lo[1]), 0.24, float(lo[0])), Vector3(float(hi[1]), 0.24, float(hi[0])), Vector3(-float(hi[1]), 0.24, float(hi[0])), Color("1c1c22"))


## Ring points running around the section: left side bottom to top, over the
## crown, then right side top to bottom.
static func _ring_points(r: Array) -> Array:
	var z := float(r[0])
	var lw := float(r[1])
	var ly := float(r[2])
	var mw := float(r[3])
	var my := float(r[4])
	var bw := float(r[5])
	var by := float(r[6])
	var tw := float(r[7])
	var ty := float(r[8])
	var cy := float(r[9])
	var sx := minf(STRIPE_W, tw * 0.6)
	var sy := lerpf(ty, cy, 1.0 - sx / maxf(tw, 0.01))
	return [
		Vector3(-lw, ly, z), Vector3(-mw, my, z), Vector3(-bw, by, z), Vector3(-tw, ty, z),
		Vector3(-sx, sy, z), Vector3(0.0, cy, z), Vector3(sx, sy, z), Vector3(tw, ty, z),
		Vector3(bw, by, z), Vector3(mw, my, z), Vector3(lw, ly, z),
	]


## Colours of the 11 bands around a section (the last band is the bottom).
static func _section_colors(kind: String, body: Color, stripe: Color, glass: Color, dark: Color, interior: Color) -> Array:
	var lower := body.darkened(0.06)
	match kind:
		"windshield", "rear_window":
			return [lower, body, glass, glass, glass, glass, glass, glass, body, lower, dark]
		"roof":
			return [lower, body, glass, body, stripe, stripe, body, glass, body, lower, dark]
		"cockpit":
			return [lower, body, body, interior, interior, interior, interior, body, body, lower, dark]
		_:
			return [lower, body, body, body, stripe, stripe, body, body, body, lower, dark]


static func _cap(mb: MeshBuilder, ring: Array, col: Color) -> void:
	var c := Vector3.ZERO
	for p: Vector3 in ring:
		c += p
	c /= float(ring.size())
	for k in ring.size():
		var j := (k + 1) % ring.size()
		mb.tri(c, ring[k], ring[j], col)


static func _front_details(mb: MeshBuilder, r: Array, body: Color) -> void:
	var z := float(r[0]) - 0.012
	var w := float(r[3])
	var y0 := float(r[2]) + 0.04
	var y1 := float(r[6]) - 0.02
	var lamp := Color("fff4c8")
	var grille := Color("1c1c22")
	for side in [-1.0, 1.0]:
		var x0: float = side * (w - 0.08)
		var x1: float = side * (w - 0.38)
		mb.quad(Vector3(x0, y1 - 0.12, z), Vector3(x0, y1, z), Vector3(x1, y1, z), Vector3(x1, y1 - 0.12, z), lamp)
	mb.quad(Vector3(-w * 0.45, y0, z), Vector3(-w * 0.45, y0 + 0.1, z), Vector3(w * 0.45, y0 + 0.1, z), Vector3(w * 0.45, y0, z), grille)


static func _rear_details(mb: MeshBuilder, r: Array, body: Color) -> void:
	var z := float(r[0]) + 0.012
	var w := float(r[5])
	var y1 := float(r[6]) - 0.04
	var y0 := float(r[4]) - 0.06
	var dark := Color("1c1c22")
	mb.quad(Vector3(-w + 0.05, y0, z), Vector3(-w + 0.05, y1, z), Vector3(w - 0.05, y1, z), Vector3(w - 0.05, y0, z), dark)
	# Exhausts.
	mb.box(Vector3(-0.45, 0.32, z + 0.05), Vector3(0.12, 0.1, 0.1), Color("8a8a8e"))
	mb.box(Vector3(0.45, 0.32, z + 0.05), Vector3(0.12, 0.1, 0.1), Color("8a8a8e"))


## Tail lamps as their own mesh so the brake state can change their colour.
static func build_lamps(model: String) -> MeshBuilder:
	var m: Dictionary = MODELS.get(model, MODELS["wedge"])
	var rings: Array = m.rings
	var r: Array = rings[rings.size() - 1]
	var z := float(r[0]) + 0.03
	var w := float(r[5])
	var y1 := float(r[6]) - 0.06
	if m.has("cargo"):
		var cg: Array = m.cargo
		z = float(cg[1]) + 0.03
		w = float(cg[2])
		y1 = float(cg[3]) + 0.3
	var y0 := y1 - 0.13
	var mb := MeshBuilder.new()
	var c := Color.WHITE
	for side in [-1.0, 1.0]:
		var x0: float = side * (w - 0.1)
		var x1: float = side * (w - 0.55)
		mb.quad(Vector3(x0, y0, z), Vector3(x0, y1, z), Vector3(x1, y1, z), Vector3(x1, y0, z), c)
	return mb


static func _wing(mb: MeshBuilder, z: float, y: float, half: float, col: Color, body: Color) -> void:
	mb.box(Vector3(-half * 0.6, y - 0.1, z), Vector3(0.06, 0.22, 0.12), body.darkened(0.2))
	mb.box(Vector3(half * 0.6, y - 0.1, z), Vector3(0.06, 0.22, 0.12), body.darkened(0.2))
	mb.hexahedron([
		Vector3(-half, y, z - 0.22), Vector3(half, y, z - 0.22), Vector3(half, y + 0.02, z + 0.24), Vector3(-half, y + 0.02, z + 0.24),
		Vector3(-half, y + 0.05, z - 0.22), Vector3(half, y + 0.05, z - 0.22), Vector3(half, y + 0.1, z + 0.24), Vector3(-half, y + 0.1, z + 0.24),
	], col, col.lightened(0.1), false)
	mb.box(Vector3(-half, y + 0.03, z + 0.02), Vector3(0.04, 0.22, 0.5), body)
	mb.box(Vector3(half, y + 0.03, z + 0.02), Vector3(0.04, 0.22, 0.5), body)


static func _cockpit(mb: MeshBuilder, rings: Array, body: Color, stripe: Color, glass: Color) -> void:
	var r: Array = rings[3]
	var z := float(r[0]) + 0.02
	var w := float(r[7])
	var y := float(r[8])
	# Raked windscreen.
	mb.quad(Vector3(-w + 0.05, y, z), Vector3(-w + 0.12, y + 0.3, z + 0.22), Vector3(w - 0.12, y + 0.3, z + 0.22), Vector3(w - 0.05, y, z), glass.lightened(0.15))
	# Driver and passenger helmets.
	var helmet := stripe
	for side in [-1.0, 1.0]:
		var x: float = side * 0.38
		mb.box(Vector3(x, y + 0.02, z + 0.75), Vector3(0.42, 0.08, 0.5), Color("3a2a2a"))
		mb.box(Vector3(x, y + 0.22, z + 0.82), Vector3(0.26, 0.28, 0.28), helmet if side < 0.0 else Color("f2c230"))
		mb.box(Vector3(x, y + 0.24, z + 0.68), Vector3(0.22, 0.1, 0.02), Color("1a1a1a"))
	# Roll hoops.
	for side in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.38, y + 0.22, z + 1.05), Vector3(0.36, 0.3, 0.08), body.darkened(0.15))


const SEGMENTS := {
	"0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc",
	"5": "afgcd", "6": "afgecd", "7": "abc", "8": "abcdefg", "9": "abcdfg",
}


## Seven-segment digits drawn in a 2D frame (u right, v up) at `origin`.
static func _digits(mb: MeshBuilder, origin: Vector3, u: Vector3, v: Vector3, text: String, h: float, col: Color) -> void:
	var w := h * 0.55
	var t := h * 0.16
	var gap := w * 0.45
	var total := float(text.length()) * w + float(text.length() - 1) * gap
	var x0 := -total * 0.5
	for i in text.length():
		var segs: String = SEGMENTS.get(text[i], "")
		var x := x0 + float(i) * (w + gap)
		var rects := {
			"a": [x, h - t, x + w, h], "g": [x, h * 0.5 - t * 0.5, x + w, h * 0.5 + t * 0.5], "d": [x, 0.0, x + w, t],
			"f": [x, h * 0.5, x + t, h], "b": [x + w - t, h * 0.5, x + w, h],
			"e": [x, 0.0, x + t, h * 0.5], "c": [x + w - t, 0.0, x + w, h * 0.5],
		}
		for sgm in segs:
			var rc: Array = rects[sgm]
			var p0: Vector3 = origin + u * float(rc[0]) + v * (float(rc[1]) - h * 0.5)
			var p1: Vector3 = origin + u * float(rc[0]) + v * (float(rc[3]) - h * 0.5)
			var p2: Vector3 = origin + u * float(rc[2]) + v * (float(rc[3]) - h * 0.5)
			var p3: Vector3 = origin + u * float(rc[2]) + v * (float(rc[1]) - h * 0.5)
			mb.quad(p0, p1, p2, p3, col)


static func _number_top(mb: MeshBuilder, c: Vector3, radius: float, number: int, disc: Color, digit: Color) -> void:
	var n := 8
	for i in n:
		var a0 := TAU * float(i) / float(n) + PI / 8.0
		var a1 := TAU * float(i + 1) / float(n) + PI / 8.0
		mb.tri(c, c + Vector3(cos(a0), 0.0, sin(a0)) * radius, c + Vector3(cos(a1), 0.0, sin(a1)) * radius, disc)
	# Readable from behind: u = +x, v = -z (toward the nose).
	_digits(mb, c + Vector3(0.0, 0.006, 0.0), Vector3(1, 0, 0), Vector3(0, 0, -1), str(number), radius * 1.05, digit)


static func _number_side(mb: MeshBuilder, c: Vector3, radius: float, number: int, disc: Color, digit: Color, side: float) -> void:
	var n := 8
	for i in n:
		var a0 := TAU * float(i) / float(n) + PI / 8.0
		var a1 := TAU * float(i + 1) / float(n) + PI / 8.0
		mb.tri(c, c + Vector3(0.0, sin(a0), cos(a0)) * radius, c + Vector3(0.0, sin(a1), cos(a1)) * radius, disc)
	var u := Vector3(0, 0, -1) if side > 0.0 else Vector3(0, 0, 1)
	_digits(mb, c + Vector3(side * 0.006, 0.0, 0.0), u, Vector3(0, 1, 0), str(number), radius * 1.05, digit)


## One wheel centred on the origin, axle along x.
static func build_wheel() -> MeshBuilder:
	var mb := MeshBuilder.new()
	var n := 8
	var r := WHEEL_RADIUS
	var hw := WHEEL_WIDTH * 0.5
	var tyre := Color("26262a")
	var tyre_b := Color("323236")
	var hub := Color("c8ccd2")
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var p0 := Vector3(0.0, cos(a0) * r, sin(a0) * r)
		var p1 := Vector3(0.0, cos(a1) * r, sin(a1) * r)
		mb.quad(p0 + Vector3(-hw, 0, 0), p1 + Vector3(-hw, 0, 0), p1 + Vector3(hw, 0, 0), p0 + Vector3(hw, 0, 0), tyre if i % 2 == 0 else tyre_b)
		for side in [-1.0, 1.0]:
			var x: float = side * hw
			var c := Vector3(x, 0.0, 0.0)
			var q0 := Vector3(x, p0.y * 0.62, p0.z * 0.62)
			var q1 := Vector3(x, p1.y * 0.62, p1.z * 0.62)
			mb.tri(c, q0, q1, hub if i % 2 == 0 else hub.darkened(0.25))
			mb.quad(q0, Vector3(x, p0.y, p0.z), Vector3(x, p1.y, p1.z), q1, tyre)
	return mb


static func wheel_positions(model: String) -> Array:
	var m: Dictionary = MODELS.get(model, MODELS["wedge"])
	var r := wheel_radius(model)
	var out: Array = []
	for w: Array in m.wheels:
		var z := float(w[0])
		var x := float(w[1])
		out.push_back(Vector3(-x, r, z))
		out.push_back(Vector3(x, r, z))
	return out


static func wheel_radius(model: String) -> float:
	var m: Dictionary = MODELS.get(model, MODELS["wedge"])
	return float(m.get("wheel_r", WHEEL_RADIUS))
