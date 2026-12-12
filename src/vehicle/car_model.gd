class_name CarModel
extends RefCounted
## Builds low-poly, flat-shaded car bodies by lofting cross-section rings and
## adding detail parts.
##
## Local frame: x right, y up, -z forward; the origin is on the ground under
## the middle of the car. A ring is
## [z, low_w, low_y, mid_w, mid_y, belt_w, belt_y, top_w, top_y, crown_y]
## (half widths), and each section between two rings has a kind that decides
## which bands are glass, body or stripe:
##   nose, hood, deck, engine  body, with the stripe along the top
##   windshield                glass on top and at the sides
##   roof                      glass at the sides, body and stripe on top
##   rear_window               glass on top and at the sides
##   fastback                  glass on top, body at the sides (the pillars)
##   cockpit                   an open cabin
##
## A model is a Dictionary with rings, sections, wheels ([z, half track] per
## axle) and optional keys:
##   wheel_r, wheel_w, wheel_style, wheel_color   the wheels
##   wheel_spokes                                 spokes of the spoked styles
##   parts         [Dictionary]                   detail parts, see _build_part
##   tail          tail lamp style, see build_lamps
##   lower         colour of the sills: a Color, "stripe" or absent
##   stripe_w      width of the top stripe (0 for none); the stripe colour
##                 stays the livery's for parts that ask for it
##   number        where the top number goes: roof, hood, deck or none
##   plain         no numbers or stripes (traffic)
##   bare          none of the default lamps, grille, tail panel or exhausts
##   extra         Callable(mb, model, colours) drawing details of its own
##   door_z        how far behind the windscreen base the door numbers sit
##   cargo         [z0, z1, half width, y0, y1] of a truck body
## A model without lamps, grille, tail panel or exhaust parts of its own gets
## the plain ones from _front_details, _grille, _rear_grille and _exhaust.
## Further models are merged in through CATALOGS.

const STRIPE_W := 0.2
const WHEEL_RADIUS := 0.34
const WHEEL_WIDTH := 0.27
## How far a wheel's outer face stands out from the body side.
const TRACK_OUT := 0.03
## Scripts that add models; each has a static func models() -> Dictionary.
const CATALOGS := [
	preload("res://src/vehicle/cars_wedge.gd"),
	preload("res://src/vehicle/cars_rally.gd"),
	preload("res://src/vehicle/cars_touring.gd"),
	preload("res://src/vehicle/cars_muscle.gd"),
	preload("res://src/vehicle/cars_japan.gd"),
	preload("res://src/vehicle/cars_rally2.gd"),
	preload("res://src/vehicle/cars_touring2.gd"),
	preload("res://src/vehicle/cars_classic.gd"),
	preload("res://src/vehicle/cars_saloon.gd"),
	preload("res://src/vehicle/cars_jetage.gd"),
	preload("res://src/vehicle/cars_funky.gd"),
	preload("res://src/vehicle/cars_gp.gd"),
	preload("res://src/vehicle/cars_proto.gd"),
]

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
		"parts": [{"t": "arches"}, {"t": "wing", "style": "gt", "z": 2.0, "y": 1.12, "half": 0.92}],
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
		"parts": [{"t": "arches"}, {"t": "wing", "style": "roof", "z": 1.38, "y": 1.36, "half": 0.72}],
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
		"parts": [{"t": "arches"}, {"t": "hood_scoop", "z": -1.7, "l": 0.8, "w": 0.5, "h": 0.14, "color": Color("1c1c22"), "opening": false}],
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
		"parts": [{"t": "arches"}],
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
		"parts": [{"t": "arches"}],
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
		"parts": [{"t": "arches", "style": "box", "lip": 0.06}],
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
		"parts": [{"t": "arches"}, {"t": "cockpit", "style": "race"}],
	},
}

static var _all: Dictionary


## Every model, keyed by name.
static func all_models() -> Dictionary:
	if _all.is_empty():
		_all = MODELS.duplicate()
		for script: GDScript in CATALOGS:
			_all.merge(script.call("models"))
	return _all


static func model_def(model: String) -> Dictionary:
	return all_models().get(model, MODELS["wedge"])


## [length, width] in metres of the body, bumpers, arches, wheels and any
## `overhang`. Mirrors and exhaust tips are left out, as they are from the
## collision box.
static func dimensions(model: String) -> Vector2:
	var m := model_def(model)
	var z0 := INF
	var z1 := -INF
	var half := 0.0
	for r: Array in m.rings:
		z0 = minf(z0, float(r[0]))
		z1 = maxf(z1, float(r[0]))
		half = maxf(half, maxf(float(r[3]), maxf(float(r[1]), float(r[5]))))
	if m.has("cargo"):
		var cg: Array = m.cargo
		z1 = maxf(z1, float(cg[1]))
		half = maxf(half, float(cg[2]))
	# Details an extra draws beyond the tail (an engine, a propeller).
	z1 += float(m.get("overhang", 0.0))
	var w := _wheel_w(m)
	var tyre := 0.0
	for wh: Array in wheel_layout(m):
		tyre = maxf(tyre, float(wh[1]) + w * 0.5)
	half = maxf(half, tyre)
	for p: Dictionary in m.get("parts", []):
		if p.t == "arches":
			# The arch lips stand a little proud of the tyres.
			half = maxf(half, tyre + float(p.get("out", 0.015)))
		elif p.t == "skirt":
			# The panel stands a little further out than an arch lip, on its own axle.
			var ax := clampi(int(p.get("axle", m.wheels.size() - 1)), 0, m.wheels.size() - 1)
			half = maxf(half, float(wheel_layout(m)[ax][1]) + w * 0.5 + 0.025)
		elif p.t == "bumper":
			var d := float(p.get("d", 0.1)) - 0.03
			if String(p.get("end", "front")) == "rear":
				z1 += d
			else:
				z0 -= d
	return Vector2(z1 - z0, half * 2.0)


## Builds the body (everything that does not move relative to the chassis).
static func build_body(model: String, livery: Array, number: int, helmet: Dictionary = {}) -> MeshBuilder:
	var m := model_def(model)
	var c := _colors(m, livery)
	c.helmet = helmet
	var rings: Array = m.rings
	var sections: Array = m.sections
	var mb := MeshBuilder.new()
	var pts: Array = []
	var stripe_w := float(m.get("stripe_w", STRIPE_W))
	for r: Array in rings:
		pts.push_back(_ring_points(r, stripe_w))
	for i in sections.size():
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		var cols := _section_colors(String(sections[i]), c)
		for k in a.size():
			var j := (k + 1) % a.size()
			mb.quad(a[k], b[k], b[j], a[j], cols[k])
	_cap(mb, pts[0], (c.body as Color).darkened(0.08))
	_cap(mb, pts[pts.size() - 1], (c.body as Color).darkened(0.12))
	var own := {}
	for p: Dictionary in m.get("parts", []):
		own[p.t] = true
		_build_part(mb, m, c, p)
	if m.has("extra"):
		# A Callable(mb, model, colours) for details the parts do not cover.
		(m.extra as Callable).call(mb, m, c)
	if not m.get("bare", false):
		if not own.has("lamps"):
			_front_details(mb, rings[0], c)
		if not own.has("grille"):
			_grille(mb, m, c, {})
		if not own.has("rear_grille"):
			_rear_grille(mb, m, c, {})
		if not own.has("exhaust"):
			_exhaust(mb, m, c, {})
	if m.has("cargo"):
		_cargo(mb, m, c, livery)
	_underside(mb, m)
	if not m.get("plain", false):
		_numbers(mb, m, c, number)
	return mb


static func _colors(m: Dictionary, livery: Array) -> Dictionary:
	var body: Color = livery[0]
	var stripe := body
	if not m.get("plain", false):
		stripe = livery[1]
	var lower := body.darkened(0.06)
	var lower_key: Variant = m.get("lower", null)
	if lower_key is Color:
		lower = lower_key
	elif lower_key is String and lower_key == "stripe":
		lower = stripe
	return {
		"body": body, "stripe": stripe, "lower": lower,
		"disc": livery[2], "digit": livery[3], "helmet": {},
		"glass": Color("26364a"), "dark": Color("1c1c22"), "interior": Color("2a2226"),
		"chrome": Color("c8ccd2"), "lamp": Color("fff4c8"),
	}


## The box body of a truck, in the second livery colour.
static func _cargo(mb: MeshBuilder, m: Dictionary, c: Dictionary, livery: Array) -> void:
	var cg: Array = m.cargo
	var z0 := float(cg[0])
	var z1 := float(cg[1])
	var hw := float(cg[2])
	var y0 := float(cg[3])
	var y1 := float(cg[4])
	var body: Color = c.body
	var dark: Color = c.dark
	var box: Color = livery[1]
	mb.box(Vector3(0.0, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(hw * 2.0, y1 - y0, z1 - z0), box, box.lightened(0.15), true)
	mb.box(Vector3(0.0, y0 - 0.12, (z0 + z1) * 0.5), Vector3(hw * 1.2, 0.25, z1 - z0), dark)
	mb.box(Vector3(0.0, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(hw * 2.0 + 0.04, 0.3, z1 - z0 + 0.04), body)


## Ring values interpolated at `z`.
static func _ring_at(rings: Array, z: float) -> Array:
	var first: Array = rings[0]
	if z <= float(first[0]):
		return first
	for i in range(rings.size() - 1):
		var a: Array = rings[i]
		var b: Array = rings[i + 1]
		if z <= float(b[0]):
			var t := (z - float(a[0])) / (float(b[0]) - float(a[0]))
			var out := []
			for k in a.size():
				out.push_back(lerpf(float(a[k]), float(b[k]), t))
			return out
	return rings[rings.size() - 1]


## Height of the top surface of a ring at `x`.
static func _top_y(r: Array, x: float) -> float:
	var ax := absf(x)
	var tw := float(r[7])
	var ty := float(r[8])
	var cy := float(r[9])
	var bw := float(r[5])
	var by := float(r[6])
	if ax >= bw:
		return by
	if ax >= tw:
		return lerpf(ty, by, (ax - tw) / maxf(bw - tw, 0.001))
	return lerpf(cy, ty, ax / maxf(tw, 0.001))


## Half width of a ring at height `y`.
static func _side_x(r: Array, y: float) -> float:
	var ys := [float(r[2]), float(r[4]), float(r[6]), float(r[8])]
	var ws := [float(r[1]), float(r[3]), float(r[5]), float(r[7])]
	if y <= ys[0]:
		return ws[0]
	for i in 3:
		if y <= ys[i + 1]:
			return lerpf(ws[i], ws[i + 1], (y - ys[i]) / maxf(ys[i + 1] - ys[i], 0.001))
	return ws[3]


## Underside, so jumps never show a hollow car.
static func _underside(mb: MeshBuilder, m: Dictionary) -> void:
	var rings: Array = m.rings
	var lo: Array = rings[1]
	var hi: Array = rings[rings.size() - 2]
	var dark := Color("1c1c22")
	mb.quad(Vector3(-float(lo[1]), float(lo[2]), float(lo[0])), Vector3(float(lo[1]), float(lo[2]), float(lo[0])),
		Vector3(float(hi[1]), float(hi[2]), float(hi[0])), Vector3(-float(hi[1]), float(hi[2]), float(hi[0])), dark)


## Ring points running around the section: left side bottom to top, over the
## crown, then right side top to bottom.
static func _ring_points(r: Array, stripe_w: float) -> Array:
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
	var sx := minf(stripe_w, tw * 0.6)
	var sy := lerpf(ty, cy, 1.0 - sx / maxf(tw, 0.01))
	return [
		Vector3(-lw, ly, z), Vector3(-mw, my, z), Vector3(-bw, by, z), Vector3(-tw, ty, z),
		Vector3(-sx, sy, z), Vector3(0.0, cy, z), Vector3(sx, sy, z), Vector3(tw, ty, z),
		Vector3(bw, by, z), Vector3(mw, my, z), Vector3(lw, ly, z),
	]


## Colours of the 11 bands around a section (the last band is the bottom).
static func _section_colors(kind: String, c: Dictionary) -> Array:
	var body: Color = c.body
	var lower: Color = c.lower
	var stripe: Color = c.stripe
	var glass: Color = c.glass
	var dark: Color = c.dark
	var interior: Color = c.interior
	match kind:
		"windshield", "rear_window":
			return [lower, body, glass, glass, glass, glass, glass, glass, body, lower, dark]
		"fastback":
			return [lower, body, body, glass, glass, glass, glass, body, body, lower, dark]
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


# --- Parts --------------------------------------------------------------------

static func _build_part(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	match String(p.t):
		"arches": _arches(mb, m, c, p)
		"lamps": _lamps(mb, m, c, p)
		"grille": _grille(mb, m, c, p)
		"bumper": _bumper(mb, m, c, p)
		"airdam": _airdam(mb, m, c, p)
		"rally_pod": _rally_pod(mb, m, c, p)
		"hood_scoop": _hood_scoop(mb, m, c, p)
		"hood_vents": _hood_vents(mb, m, c, p)
		"naca": _naca(mb, m, c, p)
		"side_intake": _side_intake(mb, m, c, p)
		"strakes": _strakes(mb, m, c, p)
		"side_stripe": _side_stripe(mb, m, c, p)
		"mirrors": _mirrors(mb, m, c, p)
		"side_pipes": _side_pipes(mb, m, c, p)
		"wing": _wing(mb, m, c, p)
		"louvers": _louvers(mb, m, c, p)
		"roof_scoop": _roof_scoop(mb, m, c, p)
		"exhaust": _exhaust(mb, m, c, p)
		"rear_grille": _rear_grille(mb, m, c, p)
		"cockpit": _cockpit(mb, m, c, p)
		"fender_tubes": _fender_tubes(mb, m, c, p)
		"skirt": _skirt(mb, m, c, p)
		"arms": _arms(mb, m, c, p)
		_:
			push_error("CarModel: unknown part %s" % p.t)


## A part colour: a Color, or the name of one of the shared colours
## (body, stripe, lower, glass, dark, interior, chrome, lamp).
static func _color(c: Dictionary, v: Variant) -> Color:
	if v is Color:
		return v
	if c.has(String(v)):
		return c[String(v)]
	push_error("CarModel: unknown colour %s" % v)
	return c.body


## Point on a side view (z, y) at `x`.
static func _v(x: float, at: Vector2) -> Vector3:
	return Vector3(x, at.y, at.x)


## Wheel arch lips over a dark well, so the wheels sit in the body.
## style: "round" (n segments) or "box" (a flat-topped rally flare);
## lip: width of the lip; out: how far it stands out from the tyre.
static func _arches(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var r := _wheel_r(m)
	var w := _wheel_w(m)
	var lip := float(p.get("lip", 0.05))
	var out := float(p.get("out", 0.015))
	var col := _color(c, p.get("color", c.body))
	var well := Color("141416")
	var r_in := r + 0.04
	var r_out := r_in + lip
	var layout := wheel_layout(m)
	for i in layout.size():
		var wz := float(layout[i][0])
		var wx := float(layout[i][1])
		var sill := float(_ring_at(m.rings, wz)[2])
		var inner := PackedVector2Array()
		var outer := PackedVector2Array()
		if String(p.get("style", "round")) == "box":
			var k := r_in
			inner = PackedVector2Array([Vector2(wz - k - 0.04, sill), Vector2(wz - k * 0.74, r + k * 0.9),
				Vector2(wz + k * 0.74, r + k * 0.9), Vector2(wz + k + 0.04, sill)])
			outer = PackedVector2Array([Vector2(wz - k - 0.04 - lip * 1.4, sill), Vector2(wz - k * 0.74 - lip * 0.8, r + k * 0.9 + lip),
				Vector2(wz + k * 0.74 + lip * 0.8, r + k * 0.9 + lip), Vector2(wz + k + 0.04 + lip * 1.4, sill)])
		else:
			var n := int(p.get("n", 6))
			var a0 := asin(clampf((sill - r) / r_in, -0.9, 0.9))
			for k in n + 1:
				var a := lerpf(a0, PI - a0, float(k) / float(n))
				inner.push_back(Vector2(wz + cos(a) * r_in, r + sin(a) * r_in))
				outer.push_back(Vector2(wz + cos(a) * r_out, r + sin(a) * r_out))
		for side: float in [-1.0, 1.0]:
			var xs := side * (wx + w * 0.5 + out)
			var xw := side * (wx + w * 0.5 - 0.02)
			for k in inner.size() - 1:
				var i0 := inner[k]
				var i1 := inner[k + 1]
				var o0 := outer[k]
				var o1 := outer[k + 1]
				mb.quad(_v(xs, i0), _v(xs, i1), _v(xs, o1), _v(xs, o0), col)
				mb.quad(_v(xs, o0), _v(xs, o1), _v(side * (_side_x(_ring_at(m.rings, o1.x), o1.y) - 0.03), o1),
					_v(side * (_side_x(_ring_at(m.rings, o0.x), o0.y) - 0.03), o0), col.darkened(0.1))
				mb.quad(_v(xs, i0), _v(xs, i1), _v(xw, i1), _v(xw, i0), well)
			var centre := Vector3(xw, r, wz)
			for k in inner.size() - 1:
				mb.tri(centre, _v(xw, inner[k]), _v(xw, inner[k + 1]), well)
			mb.tri(centre, _v(xw, inner[inner.size() - 1]), _v(xw, inner[0]), well)


## Front lamps. style: "rect" (x, w, h, y), "round" and "quad" (x, y, r),
## "popup" (x, z, w, l, h) or "bar" (w, h, y).
static func _lamps(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rings: Array = m.rings
	var front: Array = rings[0]
	var zf := float(front[0])
	match String(p.get("style", "rect")):
		"round", "quad":
			var r := float(p.get("r", 0.1))
			var x := float(p.get("x", float(front[3]) - 0.18))
			var y := float(p.get("y", float(front[6]) - r - 0.02))
			var depth := float(p.get("depth", 0.04))
			var rim := _color(c, p.get("rim", c.chrome))
			for side: float in [-1.0, 1.0]:
				_round_lamp(mb, c, Vector3(side * x, y, zf - depth), r, depth, rim)
				if String(p.get("style", "rect")) == "quad":
					_round_lamp(mb, c, Vector3(side * (x - r * 2.6), y, zf - depth), r * 0.82, depth, rim)
		"popup":
			var x := float(p.get("x", float(front[3]) - 0.2))
			var z := float(p.get("z", zf + 0.45))
			var w := float(p.get("w", 0.26))
			var l := float(p.get("l", 0.3))
			var h := float(p.get("h", 0.11))
			var z0 := z - l * 0.5
			var z1 := z + l * 0.5
			var ra := _ring_at(rings, z0)
			var rb := _ring_at(rings, z1)
			var y0 := _top_y(ra, x) - 0.01
			var y1 := _top_y(rb, x) - 0.01
			var yt := y0 + h
			for side: float in [-1.0, 1.0]:
				var xa := side * (x - w * 0.5)
				var xb := side * (x + w * 0.5)
				mb.hexahedron([
					Vector3(xa, y0, z0), Vector3(xb, y0, z0), Vector3(xb, y1, z1), Vector3(xa, y1, z1),
					Vector3(xa, yt, z0 + 0.03), Vector3(xb, yt, z0 + 0.03), Vector3(xb, y1 + h * 0.15, z1 - 0.08), Vector3(xa, y1 + h * 0.15, z1 - 0.08),
				], c.body, (c.body as Color).lightened(0.08), false)
				# The lens sits just inside the pod, whatever side the pod is on.
				var zi := z0 + 0.03 - 0.008
				var x_in := xa + side * 0.03
				var x_out := xb - side * 0.03
				mb.quad(Vector3(x_in, y0 + 0.03, zi), Vector3(x_in, yt - 0.025, zi),
					Vector3(x_out, yt - 0.025, zi), Vector3(x_out, y0 + 0.03, zi), c.lamp)
		"bar":
			var y := float(p.get("y", float(front[6]) - 0.03))
			var h := float(p.get("h", 0.09))
			var w := float(p.get("w", float(front[3]) - 0.08))
			mb.quad(Vector3(-w, y - h, zf - 0.012), Vector3(-w, y, zf - 0.012), Vector3(w, y, zf - 0.012), Vector3(w, y - h, zf - 0.012), c.lamp)
		_:
			var y1 := float(p.get("y", float(front[6]) - 0.02))
			var h := float(p.get("h", 0.12))
			var w := float(p.get("w", 0.3))
			var x0 := float(p.get("x", float(front[3]) - 0.08))
			for side: float in [-1.0, 1.0]:
				mb.quad(Vector3(side * x0, y1 - h, zf - 0.012), Vector3(side * x0, y1, zf - 0.012),
					Vector3(side * (x0 - w), y1, zf - 0.012), Vector3(side * (x0 - w), y1 - h, zf - 0.012), c.lamp)


## A round lamp in a short barrel, facing forward from `at`.
static func _round_lamp(mb: MeshBuilder, c: Dictionary, at: Vector3, r: float, depth: float, rim: Color) -> void:
	for i in 8:
		var a0 := TAU * float(i) / 8.0
		var a1 := TAU * float(i + 1) / 8.0
		var d0 := Vector3(cos(a0) * r, sin(a0) * r, 0.0)
		var d1 := Vector3(cos(a1) * r, sin(a1) * r, 0.0)
		var back := at + Vector3(0.0, 0.0, depth)
		mb.quad(back + d0, back + d1, at + d1, at + d0, rim)
		mb.quad(at + d0, at + d1, at + d1 * 0.72, at + d0 * 0.72, rim.lightened(0.15))
		mb.tri(at, at + d0 * 0.72, at + d1 * 0.72, c.lamp)


## An n-gon in the x-y plane at `at` (lamps, caps).
static func _octagon(mb: MeshBuilder, at: Vector3, r: float, col: Color, n: int = 8) -> void:
	for i in n:
		var a0 := TAU * float(i) / float(n) + PI / float(n)
		var a1 := TAU * float(i + 1) / float(n) + PI / float(n)
		mb.tri(at, at + Vector3(cos(a0) * r, sin(a0) * r, 0.0), at + Vector3(cos(a1) * r, sin(a1) * r, 0.0), col)


## The plain lamps of models that bring none of their own.
static func _front_details(mb: MeshBuilder, r: Array, c: Dictionary) -> void:
	var z := float(r[0]) - 0.012
	var w := float(r[3])
	var y1 := float(r[6]) - 0.02
	for side: float in [-1.0, 1.0]:
		var x0: float = side * (w - 0.08)
		var x1: float = side * (w - 0.38)
		mb.quad(Vector3(x0, y1 - 0.12, z), Vector3(x0, y1, z), Vector3(x1, y1, z), Vector3(x1, y1 - 0.12, z), c.lamp)


## Front grille on the nose face. style: "slot" (dark), "slats" (dark with
## `slats` bars) or "oval" (a wide octagon with a chrome surround).
static func _grille(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var front: Array = m.rings[0]
	var z := float(p.get("z", float(front[0]) - 0.012))
	var w := float(p.get("w", float(front[3]) * 0.45))
	var y0 := float(p.get("y0", float(front[2]) + 0.04))
	var y1 := float(p.get("y1", y0 + 0.1))
	var n := int(p.get("slats", 0))
	var col := _color(c, p.get("color", c.dark))
	if String(p.get("style", "slot")) == "oval":
		var ym := (y0 + y1) * 0.5
		var hh := (y1 - y0) * 0.5
		var pts := [Vector2(-w, ym - hh * 0.45), Vector2(-w * 0.6, ym - hh), Vector2(w * 0.6, ym - hh), Vector2(w, ym - hh * 0.45),
			Vector2(w, ym + hh * 0.45), Vector2(w * 0.6, ym + hh), Vector2(-w * 0.6, ym + hh), Vector2(-w, ym + hh * 0.45)]
		var centre := Vector3(0.0, ym, z)
		var surround := _color(c, p.get("surround", c.chrome))
		for i in 8:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[(i + 1) % 8]
			mb.tri(centre, Vector3(a.x, a.y, z), Vector3(b.x, b.y, z), col)
			var a2 := Vector2(a.x * 1.12, ym + (a.y - ym) * 1.25)
			var b2 := Vector2(b.x * 1.12, ym + (b.y - ym) * 1.25)
			mb.quad(Vector3(a.x, a.y, z + 0.006), Vector3(b.x, b.y, z + 0.006), Vector3(b2.x, b2.y, z + 0.006), Vector3(a2.x, a2.y, z + 0.006), surround)
		return
	mb.quad(Vector3(-w, y0, z), Vector3(-w, y1, z), Vector3(w, y1, z), Vector3(w, y0, z), col)
	var slat := _color(c, p.get("slat_color", c.chrome))
	for i in n:
		var y := lerpf(y0, y1, (float(i) + 0.5) / float(n))
		var t := (y1 - y0) / float(n) * 0.3
		mb.quad(Vector3(-w, y - t, z - 0.006), Vector3(-w, y + t, z - 0.006), Vector3(w, y + t, z - 0.006), Vector3(w, y - t, z - 0.006), slat)


## A bar across the nose or the tail, with short returns around the corners.
## end: "front" or "rear"; y, h, d, w, wrap; color; gap: half width of a
## space left open in the middle (split bumpers).
static func _bumper(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rear := String(p.get("end", "front")) == "rear"
	var ring: Array = m.rings[m.rings.size() - 1] if rear else m.rings[0]
	var s := 1.0 if rear else -1.0
	var z := float(ring[0])
	var w := float(p.get("w", float(ring[3]) + 0.03))
	var h := float(p.get("h", 0.1))
	var d := float(p.get("d", 0.1))
	var y := float(p.get("y", float(ring[4])))
	var wrap := float(p.get("wrap", 0.15))
	var col := _color(c, p.get("color", c.chrome))
	var gap := float(p.get("gap", 0.0))
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * (gap + w) * 0.5, y, z + s * (d * 0.5 - 0.03)), Vector3(w - gap, h, d), col, col.lightened(0.15), false)
		mb.box(Vector3(side * (w - 0.03), y, z - s * wrap * 0.5), Vector3(0.06, h, wrap), col, col.lightened(0.15), false)


## A dark valance under the nose or the tail (chin spoiler, diffuser).
static func _airdam(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rear := String(p.get("end", "front")) == "rear"
	var ring: Array = m.rings[m.rings.size() - 1] if rear else m.rings[0]
	var s := 1.0 if rear else -1.0
	var z := float(ring[0])
	var w := float(p.get("w", float(ring[3]) - 0.02))
	var y0 := float(p.get("y0", float(ring[2]) - 0.12))
	var y1 := float(p.get("y1", float(ring[2]) + 0.06))
	var d := float(p.get("d", 0.12))
	var col := _color(c, p.get("color", c.dark))
	mb.box(Vector3(0.0, (y0 + y1) * 0.5, z + s * (d * 0.5 - 0.05)), Vector3(w * 2.0, y1 - y0, d), col, col.lightened(0.1), false)


## A row of round rally lamps on a bar in front of the nose (or on the roof
## with z and y). n, r, y, z, gap, color.
static func _rally_pod(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var zf := float(m.rings[0][0])
	var n := int(p.get("n", 4))
	var r := float(p.get("r", 0.09))
	var y := float(p.get("y", float(m.rings[0][4])))
	var z := float(p.get("z", zf - 0.05))
	var gap := float(p.get("gap", r * 2.0 + 0.04))
	var half := (float(n) - 1.0) * gap * 0.5
	var lens := _color(c, p.get("color", Color("fff8e0")))
	mb.box(Vector3(0.0, y, z + 0.03), Vector3(half * 2.0 + r * 2.0, r * 1.2, 0.07), c.dark, c.dark, false)
	for i in n:
		var x := -half + float(i) * gap
		_octagon(mb, Vector3(x, y, z - 0.008), r, c.chrome)
		_octagon(mb, Vector3(x, y, z - 0.014), r * 0.8, lens)


## A wedge on the top surface: a bonnet scoop with its opening forward, or a
## roof scoop. z: front edge; l, w, h; opening: dark mouth; color.
static func _scoop(mb: MeshBuilder, rings: Array, c: Dictionary, p: Dictionary, col: Color) -> void:
	var z0 := float(p.get("z", float(rings[0][0]) + 0.8))
	var l := float(p.get("l", 0.7))
	var w := float(p.get("w", 0.5))
	var h := float(p.get("h", 0.1))
	var ra := _ring_at(rings, z0)
	var rb := _ring_at(rings, z0 + l)
	var y0 := minf(_top_y(ra, 0.0), _top_y(ra, w * 0.5)) - 0.02
	var y1 := minf(_top_y(rb, 0.0), _top_y(rb, w * 0.5)) - 0.02
	var z1 := z0 + l
	mb.hexahedron([
		Vector3(-w * 0.5, y0, z0), Vector3(w * 0.5, y0, z0), Vector3(w * 0.5, y1, z1), Vector3(-w * 0.5, y1, z1),
		Vector3(-w * 0.5, y0 + h + 0.02, z0), Vector3(w * 0.5, y0 + h + 0.02, z0), Vector3(w * 0.5, y1 + 0.01, z1), Vector3(-w * 0.5, y1 + 0.01, z1),
	], col, col.lightened(0.1), false)
	if p.get("opening", true):
		var zi := z0 - 0.008
		mb.quad(Vector3(-w * 0.5 + 0.03, y0 + 0.03, zi), Vector3(-w * 0.5 + 0.03, y0 + h - 0.01, zi),
			Vector3(w * 0.5 - 0.03, y0 + h - 0.01, zi), Vector3(w * 0.5 - 0.03, y0 + 0.03, zi), c.dark)


static func _hood_scoop(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	_scoop(mb, m.rings, c, p, _color(c, p.get("color", c.body)))


static func _roof_scoop(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	_scoop(mb, m.rings, c, p, _color(c, p.get("color", c.body)))


## Dark slats lying on the bonnet between z0 and z1, `w` wide at `x`.
static func _hood_vents(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rings: Array = m.rings
	var z0 := float(p.get("z0", float(rings[0][0]) + 0.5))
	var z1 := float(p.get("z1", z0 + 0.5))
	var x := float(p.get("x", 0.0))
	var w := float(p.get("w", 0.4))
	var n := int(p.get("n", 3))
	var dz := (z1 - z0) / float(n)
	for i in n:
		var za := z0 + float(i) * dz
		var zb := za + dz * 0.55
		var ra := _ring_at(rings, za)
		var rb := _ring_at(rings, zb)
		if absf(x) >= w * 0.5:
			# Wholly on one side of the centre line: one slat.
			var xa := x - w * 0.5
			var xb := x + w * 0.5
			mb.quad(Vector3(xa, _top_y(ra, xa) + 0.01, za), Vector3(xb, _top_y(ra, xb) + 0.01, za),
				Vector3(xb, _top_y(rb, xb) + 0.01, zb), Vector3(xa, _top_y(rb, xa) + 0.01, zb), c.dark)
			continue
		# Across the crown: two halves that meet on the centre line.
		for side: float in [-1.0, 1.0]:
			var xe := x + side * w * 0.5
			mb.quad(Vector3(xe, _top_y(ra, xe) + 0.01, za), Vector3(0.0, _top_y(ra, 0.0) + 0.01, za),
				Vector3(0.0, _top_y(rb, 0.0) + 0.01, zb), Vector3(xe, _top_y(rb, xe) + 0.01, zb), c.dark)


## A dark triangular duct on the bonnet, apex forward at (x, z).
static func _naca(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rings: Array = m.rings
	var z := float(p.get("z", float(rings[0][0]) + 0.5))
	var x := float(p.get("x", 0.0))
	var w := float(p.get("w", 0.3))
	var l := float(p.get("l", 0.5))
	var ra := _ring_at(rings, z)
	var rb := _ring_at(rings, z + l)
	mb.tri(Vector3(x, _top_y(ra, x) + 0.01, z), Vector3(x - w * 0.5, _top_y(rb, x - w * 0.5) + 0.01, z + l),
		Vector3(x + w * 0.5, _top_y(rb, x + w * 0.5) + 0.01, z + l), c.dark)


## A patch on the body side between heights y0 and y1 from z0 to z1, following
## the sill, widest point and shoulder lines. `lift` holds it off the surface.
## It is cut at every ring between its ends, so it follows a body that bends.
static func _side_quad(mb: MeshBuilder, rings: Array, side: float, z0: float, z1: float, y0: float, y1: float, lift: float, col: Color) -> void:
	for span: Vector2 in _spans(rings, z0, z1):
		_side_patch(mb, rings, side, span.x, span.y, y0, y0, y1, y1, lift, col)


## The z of the rings strictly between z0 and z1.
static func _spans(rings: Array, z0: float, z1: float) -> Array:
	var zs: Array[float] = [z0]
	for r: Array in rings:
		var z := float(r[0])
		if z > z0 + 0.01 and z < z1 - 0.01:
			zs.push_back(z)
	zs.push_back(z1)
	var out: Array = []
	for i in zs.size() - 1:
		out.push_back(Vector2(zs[i], zs[i + 1]))
	return out


## One piece of a side patch between two rings: the heights run from
## (ya0, yb0) at za to (ya1, yb1) at zb. It is split at the widest point of
## the body where that lies inside both edges, so the patch never dips into
## the body.
static func _side_patch(mb: MeshBuilder, rings: Array, side: float, za: float, zb: float, ya0: float, yb0: float, ya1: float, yb1: float, lift: float, col: Color) -> void:
	var ra := _ring_at(rings, za)
	var rb := _ring_at(rings, zb)
	var ma := float(ra[4])
	var wide_b := float(rb[4])
	var cuts_a := [ya0, yb0]
	var cuts_b := [ya1, yb1]
	if ya0 < ma and ma < yb0 and ya1 < wide_b and wide_b < yb1:
		cuts_a = [ya0, ma, yb0]
		cuts_b = [ya1, wide_b, yb1]
	for k in cuts_a.size() - 1:
		var a0: float = cuts_a[k]
		var a1: float = cuts_a[k + 1]
		var b0: float = cuts_b[k]
		var b1: float = cuts_b[k + 1]
		mb.quad(Vector3(side * (_side_x(ra, a0) + lift), a0, za), Vector3(side * (_side_x(ra, a1) + lift), a1, za),
			Vector3(side * (_side_x(rb, b1) + lift), b1, zb), Vector3(side * (_side_x(rb, b0) + lift), b0, zb), col)


## A dark intake on the body side from z0 to z1 between y0 and y1. taper:
## how much shorter the front edge is.
static func _side_intake(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var z0 := float(p.get("z0", 0.0))
	var z1 := float(p.get("z1", z0 + 0.5))
	var y0 := float(p.get("y0", 0.45))
	var y1 := float(p.get("y1", 0.7))
	var taper := float(p.get("taper", 0.3))
	var inset := (y1 - y0) * taper * 0.5
	for side: float in [-1.0, 1.0]:
		for span: Vector2 in _spans(m.rings, z0, z1):
			var ta := inverse_lerp(z0, z1, span.x)
			var tb := inverse_lerp(z0, z1, span.y)
			_side_patch(mb, m.rings, side, span.x, span.y, lerpf(y0 + inset, y0, ta), lerpf(y1 - inset, y1, ta),
				lerpf(y0 + inset, y0, tb), lerpf(y1 - inset, y1, tb), 0.012, c.dark)


## A dark recess with n horizontal fins along the body side (z0..z1, y0..y1).
static func _strakes(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rings: Array = m.rings
	var z0 := float(p.get("z0", 0.0))
	var z1 := float(p.get("z1", z0 + 1.0))
	var y0 := float(p.get("y0", 0.4))
	var y1 := float(p.get("y1", 0.7))
	var n := int(p.get("n", 4))
	var d := float(p.get("d", 0.05))
	var col := _color(c, p.get("color", c.body))
	var ra := _ring_at(rings, z0)
	var rb := _ring_at(rings, z1)
	var t := (y1 - y0) / float(n)
	for side: float in [-1.0, 1.0]:
		_side_quad(mb, rings, side, z0, z1, y0, y1, 0.012, c.dark)
		for i in n:
			var y := y0 + (float(i) + 0.5) * t
			var xa := _side_x(ra, y)
			var xb := _side_x(rb, y)
			var h := t * 0.2
			mb.hexahedron([
				Vector3(side * (xa - 0.02), y - h, z0), Vector3(side * (xa + d), y - h, z0), Vector3(side * (xb + d), y - h, z1), Vector3(side * (xb - 0.02), y - h, z1),
				Vector3(side * (xa - 0.02), y + h, z0), Vector3(side * (xa + d), y + h, z0), Vector3(side * (xb + d), y + h, z1), Vector3(side * (xb - 0.02), y + h, z1),
			], col, col.lightened(0.1), false)


## A band along the body side between y0 and y1, from z0 to z1.
static func _side_stripe(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rings: Array = m.rings
	var z0 := float(p.get("z0", float(rings[0][0]) + 0.3))
	var z1 := float(p.get("z1", float(rings[rings.size() - 1][0]) - 0.3))
	var y0 := float(p.get("y0", 0.3))
	var y1 := float(p.get("y1", 0.4))
	var col := _color(c, p.get("color", "stripe"))
	for side: float in [-1.0, 1.0]:
		_side_quad(mb, rings, side, z0, z1, y0, y1, 0.01, col)


## Door mirrors: small boxes on the shoulder at z.
static func _mirrors(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var z := float(p.get("z", 0.0))
	var ring := _ring_at(m.rings, z)
	var y := float(p.get("y", float(ring[6]) + 0.04))
	var x := float(p.get("x", _side_x(ring, y - 0.06) + 0.1))
	var col := _color(c, p.get("color", c.body))
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * x, y, z), Vector3(0.17, 0.1, 0.07), col, col.lightened(0.1), false)


## Chrome exhaust pipes along the sills (z0..z1).
static func _side_pipes(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var z0 := float(p.get("z0", -1.0))
	var z1 := float(p.get("z1", 0.6))
	var y := float(p.get("y", 0.27))
	var r := float(p.get("r", 0.05))
	var x := _side_x(_ring_at(m.rings, (z0 + z1) * 0.5), y) + r
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * x, y, (z0 + z1) * 0.5), Vector3(r * 2.0, r * 1.6, z1 - z0), c.chrome, (c.chrome as Color).lightened(0.2), false)


## A thin wing section: flat leading edge at z - chord/2, raised trailing edge.
static func _plane(mb: MeshBuilder, z: float, y: float, half: float, chord: float, col: Color) -> void:
	var a := z - chord * 0.5
	var b := z + chord * 0.5
	mb.hexahedron([
		Vector3(-half, y, a), Vector3(half, y, a), Vector3(half, y, b), Vector3(-half, y, b),
		Vector3(-half, y + 0.02, a), Vector3(half, y + 0.02, a), Vector3(half, y + 0.07, b), Vector3(-half, y + 0.07, b),
	], col, col.lightened(0.12), false)


## Spoilers and wings. style:
##   gt        a plane on two struts with end plates (z, y, half, post: strut height)
##   hoop      a plane whose end plates run down to the body (z, y, half, chord)
##   box       a plane on struts with deep end plates (z, y, half, chord, plate)
##   ducktail  a lip rising from the deck to the tail edge (z, l, h)
##   whale     a wide rubber-edged spoiler on a base (z, y, half, chord)
##   roof      a blade at the back of the roof (z, y, half, chord)
static func _wing(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rings: Array = m.rings
	var zr := float(rings[rings.size() - 1][0])
	var z := float(p.get("z", zr - 0.15))
	var ring := _ring_at(rings, z)
	var half := float(p.get("half", float(ring[7])))
	var col := _color(c, p.get("color", "stripe"))
	var body: Color = c.body
	var style := String(p.get("style", "gt"))
	match style:
		"hoop":
			var y := float(p.get("y", float(ring[9]) + 0.3))
			var chord := float(p.get("chord", 0.36))
			_plane(mb, z, y, half, chord, col)
			var drop := y - _top_y(ring, half) + 0.03
			for side: float in [-1.0, 1.0]:
				mb.box(Vector3(side * half, y + 0.07 - drop * 0.5, z), Vector3(0.035, drop + 0.08, chord), col, col.lightened(0.1), false)
		"box":
			var y := float(p.get("y", float(ring[9]) + 0.3))
			var chord := float(p.get("chord", 0.3))
			var plate := float(p.get("plate", 0.2))
			var sx := half * 0.6
			var drop := y - _top_y(ring, sx) + 0.03
			_plane(mb, z, y, half, chord, col)
			for side: float in [-1.0, 1.0]:
				mb.box(Vector3(side * sx, y - drop * 0.5, z), Vector3(0.04, drop, chord * 0.6), body.darkened(0.2), body.darkened(0.2), false)
				mb.box(Vector3(side * half, y - plate * 0.35, z), Vector3(0.03, plate, chord * 1.15), col, col.lightened(0.1), false)
		"ducktail":
			var l := float(p.get("l", 0.4))
			var h := float(p.get("h", 0.1))
			var ra := _ring_at(rings, z - l)
			var rb := _ring_at(rings, z)
			var xb := maxf(float(rb[7]), 0.2)
			for side: float in [-1.0, 1.0]:
				var xe := side * xb
				var xa := side * minf(maxf(float(ra[7]), 0.2), xb)
				mb.quad(Vector3(0.0, float(ra[9]) + 0.004, z - l), Vector3(xa, _top_y(ra, xa) + 0.004, z - l),
					Vector3(xe, _top_y(rb, xb) + h, z), Vector3(0.0, float(rb[9]) + h, z), col)
				mb.quad(Vector3(0.0, float(rb[9]) - 0.01, z), Vector3(xe, _top_y(rb, xb) - 0.01, z),
					Vector3(xe, _top_y(rb, xb) + h, z), Vector3(0.0, float(rb[9]) + h, z), col.darkened(0.1))
				mb.tri(Vector3(xa, _top_y(ra, xa), z - l), Vector3(xe, _top_y(rb, xb), z), Vector3(xe, _top_y(rb, xb) + h, z), col.darkened(0.05))
		"whale":
			var y := float(p.get("y", float(ring[9]) + 0.12))
			var chord := float(p.get("chord", 0.46))
			var lip := _color(c, p.get("lip", c.dark))
			mb.box(Vector3(0.0, y - 0.07, z - 0.02), Vector3(half * 1.7, 0.12, chord * 0.7), body, body.lightened(0.1), false)
			mb.hexahedron([
				Vector3(-half - 0.03, y, z - chord * 0.5), Vector3(half + 0.03, y, z - chord * 0.5),
				Vector3(half + 0.03, y, z + chord * 0.5), Vector3(-half - 0.03, y, z + chord * 0.5),
				Vector3(-half - 0.03, y + 0.04, z - chord * 0.5), Vector3(half + 0.03, y + 0.04, z - chord * 0.5),
				Vector3(half + 0.03, y + 0.09, z + chord * 0.5), Vector3(-half - 0.03, y + 0.09, z + chord * 0.5),
			], lip, lip.lightened(0.15), false)
		"roof":
			var y := float(p.get("y", _top_y(ring, half)))
			mb.box(Vector3(0.0, y + 0.03, z), Vector3(half * 2.0, 0.06, float(p.get("chord", 0.4))), col, col.lightened(0.1))
		_:
			_wing_gt(mb, z, float(p.get("y", 1.1)), half, col, body, float(p.get("post", 0.22)), float(p.get("strut_x", half * 0.6)))


static func _wing_gt(mb: MeshBuilder, z: float, y: float, half: float, col: Color, body: Color, post: float = 0.22, strut_x: float = -1.0) -> void:
	# strut_x: half the spacing of the struts, for a wing wider than the body under it.
	var sx := half * 0.6 if strut_x < 0.0 else strut_x
	mb.box(Vector3(-sx, y + 0.01 - post * 0.5, z), Vector3(0.06, post, 0.12), body.darkened(0.2))
	mb.box(Vector3(sx, y + 0.01 - post * 0.5, z), Vector3(0.06, post, 0.12), body.darkened(0.2))
	_plane(mb, z + 0.01, y, half, 0.46, col)
	mb.box(Vector3(-half, y + 0.03, z + 0.02), Vector3(0.04, 0.22, 0.5), body)
	mb.box(Vector3(half, y + 0.03, z + 0.02), Vector3(0.04, 0.22, 0.5), body)


## Shingled slats over the rear window or engine cover from z0 to z1.
static func _louvers(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rings: Array = m.rings
	var z0 := float(p.get("z0", 0.0))
	var z1 := float(p.get("z1", z0 + 0.8))
	var n := int(p.get("n", 5))
	var inset := float(p.get("inset", 0.06))
	var lift := float(p.get("lift", 0.03))
	var col := _color(c, p.get("color", c.dark))
	var dz := (z1 - z0) / float(n)
	for i in n:
		var za := z0 + float(i) * dz
		var zb := za + dz * 0.62
		var ra := _ring_at(rings, za)
		var rb := _ring_at(rings, zb)
		var xa := maxf(float(ra[7]) - inset, 0.05)
		var xb := maxf(float(rb[7]) - inset, 0.05)
		for side: float in [-1.0, 1.0]:
			mb.quad(Vector3(side * xa, _top_y(ra, xa) + 0.006, za), Vector3(0.0, float(ra[9]) + 0.006, za),
				Vector3(0.0, float(rb[9]) + lift, zb), Vector3(side * xb, _top_y(rb, xb) + lift, zb), col)


## Exhaust tips under the tail. style: "dual" (x), "quad" (x), "center" (a
## pair either side of the centre line) or "side" (at the tail's corners); y, r.
static func _exhaust(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var tail: Array = m.rings[m.rings.size() - 1]
	var z := float(tail[0])
	var y := float(p.get("y", 0.32))
	var r := float(p.get("r", 0.05))
	var xs: Array = []
	match String(p.get("style", "dual")):
		"quad":
			var x0 := float(p.get("x", 0.4))
			xs = [x0, x0 + r * 2.5]
		"center":
			xs = [r * 1.3]
		"side":
			xs = [float(tail[3]) - 0.14]
		_:
			xs = [float(p.get("x", 0.45))]
	for x: float in xs:
		for side: float in [-1.0, 1.0]:
			for i in 6:
				var a0 := TAU * float(i) / 6.0
				var a1 := TAU * float(i + 1) / 6.0
				var d0 := Vector3(cos(a0) * r, sin(a0) * r, 0.0)
				var d1 := Vector3(cos(a1) * r, sin(a1) * r, 0.0)
				var tip := Vector3(side * x, y, z + 0.1)
				mb.quad(tip - Vector3(0, 0, 0.14) + d0, tip - Vector3(0, 0, 0.14) + d1, tip + d1, tip + d0, c.chrome)
				mb.tri(tip, tip + d0 * 0.8, tip + d1 * 0.8, c.dark)


## The panel across the tail between the lamps: dark, with `n` bars.
static func _rear_grille(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var tail: Array = m.rings[m.rings.size() - 1]
	var z := float(p.get("z", float(tail[0]) + 0.012))
	var w := float(p.get("w", float(tail[5]) - 0.05))
	var y0 := float(p.get("y0", float(tail[4]) - 0.06))
	var y1 := float(p.get("y1", float(tail[6]) - 0.04))
	var n := int(p.get("n", 0))
	var col := _color(c, p.get("color", c.dark))
	mb.quad(Vector3(-w, y0, z), Vector3(-w, y1, z), Vector3(w, y1, z), Vector3(w, y0, z), col)
	var slat := _color(c, p.get("slat_color", c.body))
	for i in n:
		var y := lerpf(y0, y1, (float(i) + 0.5) / float(n))
		var t := (y1 - y0) / float(n) * 0.3
		mb.quad(Vector3(-w, y - t, z + 0.006), Vector3(-w, y + t, z + 0.006), Vector3(w, y + t, z + 0.006), Vector3(w, y - t, z + 0.006), slat)


## The driver's helmet: the livery in miniature, in the driver's pattern.
## `c.helmet` holds base, accent and style when a driver is at the wheel;
## without one the helmet is a plain `fallback` colour.
static func _helmet(mb: MeshBuilder, at: Vector3, size: Vector3, c: Dictionary, fallback: Color) -> void:
	var h: Dictionary = c.get("helmet", {})
	var accent: Color = h.get("accent", fallback)
	mb.box(at, size, h.get("base", fallback))
	# Each pattern stands a few millimetres proud of the shell, so no two
	# faces of different colours share a plane.
	match String(h.get("style", "")):
		"split":
			mb.box(at + Vector3(size.x * 0.25, 0.0, 0.0), Vector3(size.x * 0.5 + 0.008, size.y + 0.008, size.z + 0.008), accent)
		"band":
			mb.box(at + Vector3(0.0, size.y * 0.14, size.z * 0.03), Vector3(size.x + 0.008, size.y * 0.24, size.z - 0.02), accent)
		"stripe":
			mb.box(at + Vector3(0.0, size.y * 0.5, 0.0), Vector3(size.x * 0.3, 0.012, size.z + 0.008), accent)


## The open cabin of a roadster: a raked windscreen and seats. style "race"
## adds helmets and roll hoops, "touring" a chrome-framed screen and headrests.
static func _cockpit(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rings: Array = m.rings
	var sections: Array = m.sections
	var r: Array = rings[maxi(sections.find("cockpit"), 0)]
	var z := float(r[0]) + 0.02
	var w := float(r[7])
	var y := float(r[8])
	var glass: Color = c.glass
	var style := String(p.get("style", "race"))
	var race := style == "race"
	var sh := float(p.get("screen", 0.3))
	var rake := float(p.get("rake", 0.22))
	mb.quad(Vector3(-w + 0.05, y, z), Vector3(-w + 0.12, y + sh, z + rake), Vector3(w - 0.12, y + sh, z + rake), Vector3(w - 0.05, y, z), glass.lightened(0.15))
	if style == "single":
		# One seat on the centre line: a helmet, a headrest and a roll hoop.
		var hoop := (c.body as Color).darkened(0.15)
		mb.box(Vector3(0.0, y + 0.02, z + 0.62), Vector3(0.40, 0.08, 0.46), Color("3a2a2a"))
		_helmet(mb, Vector3(0.0, y + 0.20, z + 0.70), Vector3(0.25, 0.27, 0.27), c, c.stripe)
		mb.box(Vector3(0.0, y + 0.22, z + 0.56), Vector3(0.21, 0.10, 0.02), Color("1a1a1a"))
		mb.box(Vector3(0.0, y + 0.20, z + 0.92), Vector3(0.34, 0.30, 0.08), hoop)
		for side: float in [-1.0, 1.0]:
			mb.box(Vector3(side * 0.16, y + 0.44, z + 0.98), Vector3(0.05, 0.26, 0.05), hoop)
		mb.box(Vector3(0.0, y + 0.56, z + 0.98), Vector3(0.37, 0.05, 0.05), hoop)
		return
	if race:
		for side: float in [-1.0, 1.0]:
			var x: float = side * 0.38
			mb.box(Vector3(x, y + 0.02, z + 0.75), Vector3(0.42, 0.08, 0.5), Color("3a2a2a"))
			# The driver sits on the left; the passenger keeps a plain helmet.
			_helmet(mb, Vector3(x, y + 0.22, z + 0.82), Vector3(0.26, 0.28, 0.28), c, c.stripe if side < 0.0 else Color("f2c230"))
			mb.box(Vector3(x, y + 0.24, z + 0.68), Vector3(0.22, 0.1, 0.02), Color("1a1a1a"))
		for side: float in [-1.0, 1.0]:
			mb.box(Vector3(side * 0.38, y + 0.22, z + 1.05), Vector3(0.36, 0.3, 0.08), (c.body as Color).darkened(0.15))
		return
	var frame := _color(c, p.get("frame", c.chrome))
	var zi := z - 0.012
	mb.quad(Vector3(-w + 0.02, y, zi), Vector3(-w + 0.09, y + sh + 0.03, zi + rake), Vector3(-w + 0.14, y + sh + 0.03, zi + rake), Vector3(-w + 0.07, y, zi), frame)
	mb.quad(Vector3(w - 0.02, y, zi), Vector3(w - 0.07, y, zi), Vector3(w - 0.14, y + sh + 0.03, zi + rake), Vector3(w - 0.09, y + sh + 0.03, zi + rake), frame)
	mb.quad(Vector3(-w + 0.09, y + sh, zi + rake), Vector3(-w + 0.14, y + sh + 0.03, zi + rake), Vector3(w - 0.14, y + sh + 0.03, zi + rake), Vector3(w - 0.09, y + sh, zi + rake), frame)
	var seat := _color(c, p.get("seat", c.interior))
	var seat_z := float(p.get("seat_z", z + 0.85))
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.36, y + 0.04, seat_z), Vector3(0.44, 0.16, 0.5), seat, seat.lightened(0.1))
		mb.box(Vector3(side * 0.36, y + 0.14, seat_z + 0.24), Vector3(0.44, 0.28, 0.12), seat, seat.lightened(0.1))
		mb.box(Vector3(side * 0.36, y + 0.33, seat_z + 0.25), Vector3(0.22, 0.1, 0.1), seat.lightened(0.15), seat.lightened(0.2))


## Raised fender tops running back from the nose, each ending in a round
## lamp (the classic sports car front). x: lamp centre; w, h, z0, z1, r.
static func _fender_tubes(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var rings: Array = m.rings
	var z0 := float(p.get("z0", float(rings[0][0])))
	var z1 := float(p.get("z1", z0 + 1.3))
	var x := float(p.get("x", 0.6))
	var w := float(p.get("w", 0.26))
	var h := float(p.get("h", 0.09))
	var r := float(p.get("r", h * 0.5))
	var ra := _ring_at(rings, z0)
	var rb := _ring_at(rings, z1)
	var ya := minf(_top_y(ra, x - w * 0.5), _top_y(ra, x + w * 0.5)) - 0.01
	var yb := minf(_top_y(rb, x - w * 0.5), _top_y(rb, x + w * 0.5)) - 0.01
	for side: float in [-1.0, 1.0]:
		var xi := side * (x - w * 0.5)
		var xo := side * (x + w * 0.5)
		mb.hexahedron([
			Vector3(xi, ya, z0), Vector3(xo, ya, z0), Vector3(xo, yb, z1), Vector3(xi, yb, z1),
			Vector3(xi + side * 0.03, ya + h, z0), Vector3(xo - side * 0.03, ya + h, z0), Vector3(xo - side * 0.05, yb + h * 0.2, z1), Vector3(xi + side * 0.03, yb + h * 0.2, z1),
		], c.body, (c.body as Color).lightened(0.08), false)
		_round_lamp(mb, c, Vector3(side * x, ya + h * 0.5 + 0.01, z0 - 0.03), r, 0.04, _color(c, p.get("rim", c.chrome)))


## A body-coloured panel over the upper part of one axle's wheels, so the
## wheels look half covered (the streamlined saloons of the 1950s). axle: index
## into the model's wheels (0 front, 1 rear); y: height of the panel's lower
## edge at the wheel centre; round: how far that edge rises towards its ends;
## top: height of the panel's upper edge, above the arch by default; z0, z1:
## extent along the car; n: segments along it; color.
## The panel stands just proud of the tyres and returns to the body along its
## top edge, so it covers the arch as well as the wheel. Skirt the rear axle:
## steered front wheels poke through.
static func _skirt(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var r := _wheel_r(m)
	var w := _wheel_w(m)
	var layout := wheel_layout(m)
	var axle := clampi(int(p.get("axle", layout.size() - 1)), 0, layout.size() - 1)
	var wz := float(layout[axle][0])
	var y := float(p.get("y", r))
	var rise := float(p.get("round", 0.0))
	var top := float(p.get("top", r * 2.0 + 0.12))
	var z0 := float(p.get("z0", wz - r - 0.12))
	var z1 := float(p.get("z1", wz + r + 0.12))
	var n := maxi(int(p.get("n", 4)), 1)
	var col := _color(c, p.get("color", c.body))
	var shade := col.darkened(0.1)
	var xo := float(layout[axle][1]) + w * 0.5 + 0.025
	for side: float in [-1.0, 1.0]:
		var prev_lo := Vector3.ZERO
		var prev_hi := Vector3.ZERO
		var prev_in := Vector3.ZERO
		for k in n + 1:
			var t := float(k) / float(n)
			var z := lerpf(z0, z1, t)
			var ring := _ring_at(m.rings, z)
			var lo_y := y + rise * (1.0 - sin(PI * t))
			var lo := Vector3(side * xo, lo_y, z)
			var hi := Vector3(side * xo, top, z)
			var inner := Vector3(side * _side_x(ring, top), top, z)
			if k > 0:
				mb.quad(prev_lo, lo, hi, prev_hi, col)
				mb.quad(prev_hi, hi, inner, prev_in, shade)
			else:
				mb.quad(lo, hi, inner, Vector3(side * _side_x(ring, lo_y), lo_y, z), shade)
			prev_lo = lo
			prev_hi = hi
			prev_in = inner
		mb.quad(prev_lo, prev_hi, prev_in, Vector3(side * _side_x(_ring_at(m.rings, z1), prev_lo.y), prev_lo.y, z1), shade)


## Wishbones from the body to the hubs of wheels that stand clear of it (the
## single-seaters). axles: which axles get arms (all by default); y: height of
## the lower arm; up: how far the upper arm sits above it; spread: how far
## apart the two legs of each wishbone meet the body; color.
static func _arms(mb: MeshBuilder, m: Dictionary, c: Dictionary, p: Dictionary) -> void:
	var w := _wheel_w(m)
	var r := _wheel_r(m)
	var y := float(p.get("y", r - 0.07))
	var up := float(p.get("up", 0.15))
	var spread := float(p.get("spread", 0.18))
	var col := _color(c, p.get("color", Color("5a5e68")))
	var axles: Array = p.get("axles", [])
	var t := 0.018
	for i in wheel_layout(m).size():
		if not axles.is_empty() and not axles.has(i):
			continue
		var wz := float(wheel_layout(m)[i][0])
		var xin := float(wheel_layout(m)[i][1]) - w * 0.5
		for side: float in [-1.0, 1.0]:
			for level: float in [y, y + up]:
				for dz: float in [-spread, spread]:
					var xb := _side_x(_ring_at(m.rings, wz + dz), level)
					if xb >= xin:
						continue
					var a := side * xb
					var e := side * xin
					mb.hexahedron([
						Vector3(a, level - t, wz + dz - t), Vector3(e, level - t, wz - t), Vector3(e, level - t, wz + t), Vector3(a, level - t, wz + dz + t),
						Vector3(a, level + t, wz + dz - t), Vector3(e, level + t, wz - t), Vector3(e, level + t, wz + t), Vector3(a, level + t, wz + dz + t),
					], col, col, false)


# --- Numbers ------------------------------------------------------------------

static func _numbers(mb: MeshBuilder, m: Dictionary, c: Dictionary, number: int) -> void:
	var rings: Array = m.rings
	var sections: Array = m.sections
	var disc: Color = c.disc
	var digit: Color = c.digit
	# Top number: on the roof, or where the model asks for it.
	var want := String(m.get("number", "roof" if sections.has("roof") else "hood"))
	var best := -1
	var best_len := -1.0
	for i in sections.size():
		if String(sections[i]) == want:
			var l := float(rings[i + 1][0]) - float(rings[i][0])
			if l > best_len:
				best = i
				best_len = l
	if want != "none" and best >= 0 and best_len > 0.3:
		var zc := (float(rings[best][0]) + float(rings[best + 1][0])) * 0.5
		var ra := _ring_at(rings, zc - 0.25)
		var rb := _ring_at(rings, zc + 0.25)
		# v runs toward the nose, so the disc reads from behind.
		var v := Vector3(0.0, float(ra[9]) - float(rb[9]), -0.5).normalized()
		var u := Vector3(1.0, 0.0, 0.0)
		var nrm := u.cross(v)
		var radius := minf(0.3, float(_ring_at(rings, zc)[7]) * 0.8)
		var origin := Vector3(0.0, (float(ra[9]) + float(rb[9])) * 0.5, zc) + nrm * 0.012
		_number_top(mb, origin, u, v, radius, number, disc, digit)
	# Door numbers, behind the front wheel.
	var cowl := sections.find("windshield")
	if cowl < 0:
		cowl = mini(3, sections.size() - 1)
	var door_z := float(rings[cowl][0]) + float(m.get("door_z", 0.55))
	var door := _ring_at(rings, door_z)
	var door_x := float(door[3]) + 0.012
	var door_y := (float(door[4]) + float(door[6])) * 0.5 - 0.02
	_number_side(mb, Vector3(door_x, door_y, door_z), 0.2, number, disc, digit, 1.0)
	_number_side(mb, Vector3(-door_x, door_y, door_z), 0.2, number, disc, digit, -1.0)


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


## Number on a disc in the (u, v) plane at `c`, readable from behind.
static func _number_top(mb: MeshBuilder, c: Vector3, u: Vector3, v: Vector3, radius: float, number: int, disc: Color, digit: Color) -> void:
	var n := 8
	for i in n:
		var a0 := TAU * float(i) / float(n) + PI / 8.0
		var a1 := TAU * float(i + 1) / float(n) + PI / 8.0
		mb.tri(c, c + (u * cos(a0) + v * sin(a0)) * radius, c + (u * cos(a1) + v * sin(a1)) * radius, disc)
	# Readable from behind: u = +x, v = -z (toward the nose).
	_digits(mb, c + u.cross(v) * 0.006, u, v, str(number), radius * 1.05, digit)


static func _number_side(mb: MeshBuilder, c: Vector3, radius: float, number: int, disc: Color, digit: Color, side: float) -> void:
	var n := 8
	for i in n:
		var a0 := TAU * float(i) / float(n) + PI / 8.0
		var a1 := TAU * float(i + 1) / float(n) + PI / 8.0
		mb.tri(c, c + Vector3(0.0, sin(a0), cos(a0)) * radius, c + Vector3(0.0, sin(a1), cos(a1)) * radius, disc)
	var u := Vector3(0, 0, -1) if side > 0.0 else Vector3(0, 0, 1)
	_digits(mb, c + Vector3(side * 0.006, 0.0, 0.0), u, Vector3(0, 1, 0), str(number), radius * 1.05, digit)


# --- Wheels and lamps ---------------------------------------------------------

static func _wheel_pt(x: float, radius: float, a: float) -> Vector3:
	return Vector3(x, cos(a) * radius, sin(a) * radius)


static func _wheel_disc(mb: MeshBuilder, x: float, radius: float, n: int, col: Color, shade: float = 0.0) -> void:
	var c := Vector3(x, 0.0, 0.0)
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		mb.tri(c, _wheel_pt(x, radius, a0), _wheel_pt(x, radius, a1), col if i % 2 == 0 or shade == 0.0 else col.darkened(shade))


static func _wheel_ring(mb: MeshBuilder, x: float, r0: float, r1: float, n: int, col: Color) -> void:
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		mb.quad(_wheel_pt(x, r0, a0), _wheel_pt(x, r1, a0), _wheel_pt(x, r1, a1), _wheel_pt(x, r0, a1), col)


## One face of a wheel at `x`, inside the rim radius `rim`.
## Styles: steel (plain hubcap), star (five spokes), slot (eight spokes),
## turbine and wire (many fine spokes), disc (smooth), steelie (solid with holes).
static func _wheel_face(mb: MeshBuilder, x: float, style: String, hub: Color, rim: float, spokes: int = 0) -> void:
	var s := signf(x)
	var dark := Color("2a2a30")
	match style:
		"star", "slot", "turbine", "wire":
			var count: int = {"star": 5, "slot": 8, "turbine": 12, "wire": 14}[style]
			var n := (spokes if spokes > 0 else count) * 2
			var gap := dark if style == "star" or style == "slot" else hub.darkened(0.3)
			_wheel_ring(mb, x, 0.2 * rim, 0.86 * rim, n, hub)
			# The gaps are drawn over every other sector, a hair proud.
			for i in n:
				if i % 2 == 0:
					continue
				var a0 := TAU * float(i) / float(n)
				var a1 := TAU * float(i + 1) / float(n)
				var xi := x + s * 0.003
				mb.quad(_wheel_pt(xi, 0.2 * rim, a0), _wheel_pt(xi, 0.86 * rim, a0), _wheel_pt(xi, 0.86 * rim, a1), _wheel_pt(xi, 0.2 * rim, a1), gap)
			_wheel_ring(mb, x, 0.86 * rim, rim, 12, hub.darkened(0.15))
			_wheel_disc(mb, x + s * 0.003, 0.2 * rim, 8, hub.lightened(0.12))
		"disc":
			_wheel_disc(mb, x, 0.9 * rim, 12, hub)
			_wheel_ring(mb, x + s * 0.003, 0.42 * rim, 0.6 * rim, 12, hub.darkened(0.25))
			_wheel_disc(mb, x + s * 0.003, 0.22 * rim, 8, hub.darkened(0.35))
		"steelie":
			_wheel_disc(mb, x, 0.92 * rim, 10, hub)
			_wheel_disc(mb, x + s * 0.003, 0.26 * rim, 8, hub.darkened(0.3))
			for i in 8:
				var a := TAU * (float(i) + 0.5) / 8.0
				var xi := x + s * 0.003
				var d := Vector3(0.0, cos(a), sin(a))
				var t := Vector3(0.0, -sin(a), cos(a)) * 0.05 * rim
				var p := Vector3(xi, 0.0, 0.0) + d * 0.62 * rim
				mb.quad(p - t - d * 0.09 * rim, p - t + d * 0.09 * rim, p + t + d * 0.09 * rim, p + t - d * 0.09 * rim, dark)
		_:
			_wheel_disc(mb, x, 0.8 * rim, 8, hub, 0.25)


## One wheel centred on the origin, axle along x, at the standard radius.
static func build_wheel(style: String = "steel", hub: Color = Color("c8ccd2"), spokes: int = 0) -> MeshBuilder:
	var mb := MeshBuilder.new()
	var n := 8
	var r := WHEEL_RADIUS
	var hw := WHEEL_WIDTH * 0.5
	var tyre := Color("26262a")
	var tyre_b := Color("323236")
	var rim := r * 0.62
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var p0 := Vector3(0.0, cos(a0) * r, sin(a0) * r)
		var p1 := Vector3(0.0, cos(a1) * r, sin(a1) * r)
		mb.quad(p0 + Vector3(-hw, 0, 0), p1 + Vector3(-hw, 0, 0), p1 + Vector3(hw, 0, 0), p0 + Vector3(hw, 0, 0), tyre if i % 2 == 0 else tyre_b)
		for side: float in [-1.0, 1.0]:
			var x := side * hw
			var q0 := Vector3(x, p0.y * 0.62, p0.z * 0.62)
			var q1 := Vector3(x, p1.y * 0.62, p1.z * 0.62)
			mb.quad(q0, Vector3(x, p0.y, p0.z), Vector3(x, p1.y, p1.z), q1, tyre)
	for side: float in [-1.0, 1.0]:
		_wheel_face(mb, side * hw, style, hub, rim, spokes)
	return mb


## Tail lamps as their own mesh so the brake state can change their colour.
## Styles (model key "tail"): rect, bar (full width), round, quad (two per
## side) and tall (upright lamps at the corners).
static func build_lamps(model: String) -> MeshBuilder:
	var m := model_def(model)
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
	match String(m.get("tail", "rect")):
		"bar":
			y0 = y1 - 0.09
			mb.quad(Vector3(-w + 0.05, y0, z), Vector3(-w + 0.05, y1, z), Vector3(w - 0.05, y1, z), Vector3(w - 0.05, y0, z), c)
		"round":
			for side: float in [-1.0, 1.0]:
				_octagon(mb, Vector3(side * (w - 0.2), y1 - 0.06, z), 0.085, c)
		"quad":
			for side: float in [-1.0, 1.0]:
				for dx: float in [0.13, 0.33]:
					_octagon(mb, Vector3(side * (w - dx), y1 - 0.06, z), 0.07, c)
		"tall":
			for side: float in [-1.0, 1.0]:
				mb.quad(Vector3(side * (w - 0.05), y1 - 0.26, z), Vector3(side * (w - 0.05), y1, z),
					Vector3(side * (w - 0.2), y1, z), Vector3(side * (w - 0.2), y1 - 0.26, z), c)
		_:
			for side: float in [-1.0, 1.0]:
				var x0: float = side * (w - 0.1)
				# A narrow tail gets shorter lamps, so each stays on its own side.
				var x1: float = side * maxf(w - 0.55, w * 0.35)
				mb.quad(Vector3(x0, y0, z), Vector3(x0, y1, z), Vector3(x1, y1, z), Vector3(x1, y0, z), c)
	return mb


## Axles as [z, half track]: a wheel never sits further in than just proud
## of the body side, so the body never hides it.
static func wheel_layout(m: Dictionary) -> Array:
	var out: Array = []
	var w := _wheel_w(m)
	for wh: Array in m.wheels:
		var z := float(wh[0])
		var r := _ring_at(m.rings, z)
		var body := maxf(float(r[3]), maxf(float(r[1]), float(r[5])))
		out.push_back([z, maxf(float(wh[1]), body + TRACK_OUT - w * 0.5)])
	return out


static func wheel_positions(model: String) -> Array:
	var m := model_def(model)
	var r := wheel_radius(model)
	var out: Array = []
	for w: Array in wheel_layout(m):
		var z := float(w[0])
		var x := float(w[1])
		out.push_back(Vector3(-x, r, z))
		out.push_back(Vector3(x, r, z))
	return out


static func wheel_radius(model: String) -> float:
	return _wheel_r(model_def(model))


static func wheel_width(model: String) -> float:
	return _wheel_w(model_def(model))


static func _wheel_r(m: Dictionary) -> float:
	return float(m.get("wheel_r", WHEEL_RADIUS))


static func _wheel_w(m: Dictionary) -> float:
	return float(m.get("wheel_w", WHEEL_WIDTH))


static func wheel_style(model: String) -> String:
	return String(model_def(model).get("wheel_style", "steel"))


## Number of spokes of the star, slot, turbine and wire styles (0: the default).
static func wheel_spokes(model: String) -> int:
	return int(model_def(model).get("wheel_spokes", 0))


static func wheel_color(model: String) -> Color:
	return model_def(model).get("wheel_color", Color("c8ccd2"))
