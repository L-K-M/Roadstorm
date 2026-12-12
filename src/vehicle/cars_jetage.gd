extends RefCounted
## American cars of the 1950s and 1960s.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"lodestar": {
			"rings": [
				[-2.86, 0.84, 0.36, 0.92, 0.52, 0.90, 0.66, 0.82, 0.70, 0.74],
				[-2.52, 0.92, 0.32, 0.99, 0.50, 0.97, 0.74, 0.88, 0.80, 0.85],
				[-1.50, 0.96, 0.30, 1.01, 0.50, 0.99, 0.80, 0.90, 0.88, 0.93],
				[-0.50, 0.96, 0.30, 1.01, 0.50, 0.99, 0.82, 0.92, 0.88, 0.92],
				[0.75, 0.96, 0.30, 1.01, 0.50, 0.99, 0.80, 0.92, 0.84, 0.86],
				[1.90, 0.95, 0.32, 1.00, 0.52, 0.98, 0.78, 0.90, 0.82, 0.84],
				[2.86, 0.88, 0.38, 0.95, 0.54, 0.93, 0.74, 0.86, 0.78, 0.80],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "deck", "deck"],
			"wheels": [[-1.70, 0.90], [1.60, 0.90]],
			"wheel_r": 0.36, "wheel_w": 0.22, "wheel_style": "steelie",
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"tail": "tall",
			"extra": _lodestar_extra,
			"parts": [
				{"t": "arches", "lip": 0.045, "out": 0.02},
				{"t": "lamps", "style": "quad", "x": 0.74, "y": 0.55, "r": 0.08, "depth": 0.04},
				{"t": "grille", "style": "slats", "w": 0.40, "y0": 0.42, "y1": 0.58, "slats": 4},
				{"t": "bumper", "y": 0.38, "h": 0.12, "d": 0.12, "w": 0.88, "wrap": 0.20},
				{"t": "bumper", "end": "rear", "y": 0.42, "h": 0.12, "d": 0.12, "w": 0.90, "wrap": 0.20},
				{"t": "rear_grille", "w": 0.74, "y0": 0.54, "y1": 0.64, "n": 1, "color": "body", "slat_color": "chrome"},
				{"t": "cockpit", "style": "touring", "screen": 0.42, "rake": 0.24},
				{"t": "mirrors", "z": -0.42, "y": 0.94, "x": 1.07},
				{"t": "exhaust", "style": "dual", "x": 0.60, "y": 0.34},
			],
		},
		"breeze": {
			"rings": [
				[-2.52, 0.80, 0.36, 0.88, 0.54, 0.86, 0.70, 0.78, 0.74, 0.78],
				[-2.20, 0.90, 0.32, 0.97, 0.52, 0.95, 0.78, 0.86, 0.84, 0.89],
				[-1.30, 0.93, 0.30, 0.98, 0.52, 0.96, 0.84, 0.87, 0.91, 0.96],
				[-0.55, 0.93, 0.30, 0.98, 0.52, 0.96, 0.86, 0.88, 0.93, 0.97],
				[0.05, 0.93, 0.30, 0.98, 0.52, 0.95, 0.88, 0.70, 1.38, 1.42],
				[0.95, 0.93, 0.30, 0.98, 0.52, 0.95, 0.88, 0.69, 1.37, 1.41],
				[1.55, 0.93, 0.31, 0.98, 0.53, 0.96, 0.86, 0.84, 0.90, 0.92],
				[2.51, 0.86, 0.38, 0.93, 0.56, 0.91, 0.80, 0.80, 0.90, 0.82],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.45, 0.87], [1.39, 0.87]],
			"wheel_r": 0.35, "wheel_w": 0.21, "wheel_style": "steelie",
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"tail": "tall",
			"extra": _breeze_extra,
			"parts": [
				{"t": "arches", "lip": 0.045, "out": 0.02},
				{"t": "lamps", "style": "round", "x": 0.70, "y": 0.59, "r": 0.095, "depth": 0.04},
				{"t": "grille", "style": "slats", "w": 0.50, "y0": 0.44, "y1": 0.60, "slats": 4, "slat_color": Color("c9a84a")},
				{"t": "bumper", "y": 0.38, "h": 0.11, "d": 0.10, "w": 0.84, "wrap": 0.18},
				{"t": "bumper", "end": "rear", "y": 0.42, "h": 0.11, "d": 0.10, "w": 0.87, "wrap": 0.18},
				{"t": "rear_grille", "w": 0.68, "y0": 0.58, "y1": 0.66, "n": 1, "color": "body", "slat_color": "chrome"},
				{"t": "side_stripe", "z0": -2.20, "z1": 2.30, "y0": 0.62, "y1": 0.70, "color": Color("f0ece0")},
				{"t": "mirrors", "z": -0.45, "y": 0.96, "x": 1.03},
				{"t": "exhaust", "style": "dual", "x": 0.55, "y": 0.32},
			],
		},
		"mullion": {
			"rings": [
				[-2.30, 0.60, 0.30, 0.68, 0.44, 0.66, 0.56, 0.58, 0.58, 0.60],
				[-1.95, 0.78, 0.26, 0.85, 0.44, 0.83, 0.62, 0.72, 0.66, 0.69],
				[-1.10, 0.82, 0.24, 0.88, 0.46, 0.86, 0.70, 0.74, 0.76, 0.80],
				[-0.35, 0.82, 0.24, 0.88, 0.46, 0.86, 0.72, 0.74, 0.78, 0.81],
				[0.10, 0.82, 0.24, 0.88, 0.47, 0.85, 0.74, 0.58, 1.22, 1.26],
				[0.70, 0.82, 0.24, 0.88, 0.48, 0.85, 0.75, 0.57, 1.21, 1.25],
				[1.75, 0.80, 0.26, 0.87, 0.50, 0.84, 0.76, 0.66, 0.84, 0.88],
				[2.25, 0.70, 0.32, 0.78, 0.50, 0.75, 0.68, 0.60, 0.74, 0.78],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.28, 0.76], [1.21, 0.76]],
			"wheel_r": 0.33, "wheel_w": 0.24, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"tail": "quad",
			"extra": _mullion_extra,
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.52, "y": 0.465, "r": 0.05, "depth": 0.02},
				{"t": "grille", "style": "slats", "w": 0.42, "y0": 0.40, "y1": 0.53, "slats": 2},
				{"t": "bumper", "y": 0.35, "h": 0.05, "d": 0.06, "w": 0.64, "wrap": 0.10},
				{"t": "side_intake", "z0": -0.80, "z1": -0.60, "y0": 0.44, "y1": 0.62},
				{"t": "side_intake", "z0": 1.42, "z1": 1.60, "y0": 0.50, "y1": 0.68},
				{"t": "mirrors", "z": -0.25, "y": 0.80, "x": 0.92},
				{"t": "exhaust", "style": "center", "y": 0.34},
			],
		},
		"cascade": {
			"rings": [
				[-2.72, 0.84, 0.38, 0.92, 0.56, 0.90, 0.78, 0.82, 0.82, 0.85],
				[-2.36, 0.92, 0.34, 0.98, 0.54, 0.96, 0.84, 0.88, 0.90, 0.94],
				[-1.45, 0.94, 0.32, 0.98, 0.54, 0.96, 0.88, 0.88, 0.96, 1.01],
				[-0.60, 0.94, 0.32, 0.98, 0.54, 0.96, 0.90, 0.88, 0.98, 1.02],
				[-0.05, 0.94, 0.32, 0.98, 0.54, 0.95, 0.92, 0.72, 1.43, 1.47],
				[0.90, 0.94, 0.32, 0.98, 0.54, 0.95, 0.92, 0.71, 1.42, 1.46],
				[1.50, 0.94, 0.33, 0.98, 0.55, 0.96, 0.90, 0.86, 0.96, 0.98],
				[2.66, 0.88, 0.40, 0.94, 0.58, 0.92, 0.84, 0.84, 0.88, 0.88],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.60, 0.87], [1.55, 0.87]],
			"wheel_r": 0.36, "wheel_w": 0.22, "wheel_style": "wire", "wheel_spokes": 12,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"tail": "tall",
			"extra": _cascade_extra,
			"parts": [
				{"t": "arches", "lip": 0.045, "out": 0.02},
				{"t": "lamps", "style": "round", "x": 0.72, "y": 0.65, "r": 0.095, "depth": 0.04},
				{"t": "grille", "style": "slot", "w": 0.40, "y0": 0.44, "y1": 0.78},
				{"t": "bumper", "y": 0.38, "h": 0.12, "d": 0.10, "w": 0.86, "wrap": 0.16},
				{"t": "bumper", "end": "rear", "y": 0.44, "h": 0.12, "d": 0.10, "w": 0.88, "wrap": 0.16},
				{"t": "rear_grille", "w": 0.68, "y0": 0.62, "y1": 0.70, "n": 1, "color": "body", "slat_color": "chrome"},
				{"t": "mirrors", "z": -0.50, "y": 1.00, "x": 1.03},
				{"t": "exhaust", "style": "dual", "x": 0.50, "y": 0.34},
			],
		},
		"harbinger": {
			"rings": [
				[-2.46, 0.66, 0.30, 0.74, 0.46, 0.72, 0.58, 0.64, 0.60, 0.63],
				[-2.10, 0.80, 0.27, 0.87, 0.46, 0.85, 0.66, 0.76, 0.70, 0.74],
				[-1.25, 0.84, 0.25, 0.89, 0.48, 0.87, 0.74, 0.78, 0.80, 0.85],
				[-0.50, 0.84, 0.25, 0.89, 0.48, 0.87, 0.77, 0.78, 0.83, 0.87],
				[0.00, 0.84, 0.25, 0.89, 0.49, 0.86, 0.80, 0.62, 1.33, 1.37],
				[0.70, 0.84, 0.25, 0.89, 0.50, 0.86, 0.82, 0.61, 1.32, 1.36],
				[1.75, 0.83, 0.27, 0.88, 0.52, 0.86, 0.80, 0.72, 0.90, 0.93],
				[2.43, 0.76, 0.33, 0.83, 0.54, 0.81, 0.76, 0.72, 0.82, 0.84],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.42, 0.77], [1.35, 0.77]],
			"wheel_r": 0.34, "wheel_w": 0.23, "wheel_style": "disc",
			"wheel_color": Color("b8bcc4"),
			"stripe_w": 0.0,
			"tail": "quad",
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.52, "y": 0.46, "r": 0.06, "depth": 0.03},
				{"t": "grille", "style": "slot", "w": 0.36, "y0": 0.38, "y1": 0.46},
				{"t": "bumper", "y": 0.32, "h": 0.05, "d": 0.07, "w": 0.70, "wrap": 0.12},
				{"t": "bumper", "end": "rear", "y": 0.46, "h": 0.07, "d": 0.08, "w": 0.79, "wrap": 0.14},
				{"t": "hood_scoop", "z": -1.20, "l": 0.90, "w": 0.50, "h": 0.05, "opening": false},
				{"t": "mirrors", "z": -0.40, "y": 0.87, "x": 0.93},
				{"t": "exhaust", "style": "dual", "x": 0.42, "y": 0.32},
			],
		},
		"fable": {
			"rings": [
				[-2.66, 0.80, 0.40, 0.90, 0.58, 0.88, 0.76, 0.80, 0.80, 0.83],
				[-2.30, 0.92, 0.34, 0.98, 0.56, 0.96, 0.84, 0.88, 0.90, 0.94],
				[-1.45, 0.95, 0.30, 0.99, 0.56, 0.97, 0.92, 0.88, 1.00, 1.05],
				[-0.60, 0.95, 0.30, 0.99, 0.56, 0.97, 0.94, 0.88, 1.02, 1.06],
				[-0.05, 0.95, 0.30, 0.99, 0.56, 0.96, 0.96, 0.70, 1.46, 1.52],
				[0.85, 0.95, 0.30, 0.99, 0.57, 0.96, 0.96, 0.69, 1.44, 1.50],
				[1.55, 0.94, 0.32, 0.98, 0.58, 0.96, 0.92, 0.84, 0.98, 1.00],
				[2.62, 0.84, 0.42, 0.92, 0.60, 0.90, 0.80, 0.82, 0.82, 0.82],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.58, 0.87], [1.57, 0.87]],
			"wheel_r": 0.36, "wheel_w": 0.22, "wheel_style": "steelie",
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"tail": "round",
			"parts": [
				{"t": "arches", "lip": 0.045, "out": 0.02},
				{"t": "lamps", "style": "round", "x": 0.70, "y": 0.63, "r": 0.10, "depth": 0.04},
				{"t": "grille", "style": "slats", "w": 0.50, "y0": 0.46, "y1": 0.64, "slats": 2},
				{"t": "bumper", "y": 0.40, "h": 0.12, "d": 0.10, "w": 0.84, "wrap": 0.16},
				{"t": "bumper", "end": "rear", "y": 0.46, "h": 0.12, "d": 0.10, "w": 0.86, "wrap": 0.16},
				{"t": "rear_grille", "w": 0.62, "y0": 0.62, "y1": 0.70, "n": 1, "color": "body", "slat_color": "chrome"},
				{"t": "mirrors", "z": -0.50, "y": 1.04, "x": 1.03},
				{"t": "exhaust", "style": "dual", "x": 0.50, "y": 0.36},
			],
		},
	}


## A thin fin standing on the body side at `x`, rising from z0 to its peak
## `yt` at zt, and dropping to the tail at z1.
static func _fin(mb: MeshBuilder, x: float, z0: float, z1: float, zt: float, yb: float, yt: float, col: Color) -> void:
	for side: float in [-1.0, 1.0]:
		var xi := side * (x - 0.045)
		var xo := side * (x + 0.045)
		mb.hexahedron([
			Vector3(xi, yb, z0), Vector3(xo, yb, z0), Vector3(xo, yb, z1), Vector3(xi, yb, z1),
			Vector3(xi, yb + 0.012, z0 + 0.12), Vector3(xo, yb + 0.012, z0 + 0.12), Vector3(xo, yt, zt), Vector3(xi, yt, zt),
		], col, col.lightened(0.1), true)


static func _lodestar_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	_fin(mb, 0.89, 1.05, 2.90, 2.80, 0.74, 1.16, body)
	# A lamp on each fin's trailing edge, and glass either side of the screen.
	var lamp := Color("b3262a")
	for side: float in [-1.0, 1.0]:
		CarModel._octagon(mb, Vector3(side * 0.89, 0.92, 2.868), 0.04, lamp)
		CarModel._octagon(mb, Vector3(side * 0.89, 1.04, 2.833), 0.04, lamp)
	var r: Array = m.rings[3]
	var w := float(r[7])
	var y := float(r[8])
	var z := float(r[0]) + 0.02
	var glass: Color = (c.glass as Color).lightened(0.15)
	for side: float in [-1.0, 1.0]:
		mb.quad(Vector3(side * (w - 0.05), y, z), Vector3(side * (w - 0.12), y + 0.42, z + 0.24),
			Vector3(side * (w - 0.12), y + 0.42, z + 0.50), Vector3(side * (w - 0.05), y, z + 0.62), glass)


static func _breeze_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	_fin(mb, 0.85, 1.45, 2.53, 2.49, 0.80, 0.99, c.body)


static func _mullion_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	var r5: Array = m.rings[5]
	var r6: Array = m.rings[6]
	var r7: Array = m.rings[7]
	var z6 := float(r6[0])
	var y6 := float(r6[9])
	var z7 := float(r7[0])
	var y7 := float(r7[9])
	# The bar that splits the rear window in two.
	var lift := 0.014
	mb.quad(Vector3(-0.04, float(r5[9]) + lift, float(r5[0])), Vector3(0.04, float(r5[9]) + lift, float(r5[0])),
		Vector3(0.04, y6 + lift, z6), Vector3(-0.04, y6 + lift, z6), body)
	# The spine along the tail.
	mb.hexahedron([
		Vector3(-0.03, y6 - 0.02, z6 - 0.05), Vector3(0.03, y6 - 0.02, z6 - 0.05), Vector3(0.03, y7 - 0.02, z7 + 0.02), Vector3(-0.03, y7 - 0.02, z7 + 0.02),
		Vector3(-0.03, y6 + 0.035, z6 - 0.05), Vector3(0.03, y6 + 0.035, z6 - 0.05), Vector3(0.03, y7 + 0.035, z7 + 0.02), Vector3(-0.03, y7 + 0.035, z7 + 0.02),
	], body, body.lightened(0.1), true)


static func _cascade_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	# Vertical bars over the dark grille: a waterfall.
	var z := float(m.rings[0][0]) - 0.02
	var bar: Color = c.chrome
	for i in 9:
		var x := lerpf(-0.36, 0.36, float(i) / 8.0)
		mb.quad(Vector3(x - 0.012, 0.45, z), Vector3(x - 0.012, 0.77, z), Vector3(x + 0.012, 0.77, z), Vector3(x + 0.012, 0.45, z), bar)


static func specs() -> Array:
	return [
		{
			"id": "lodestar", "name": "Lodestar", "model": "lodestar",
			"blurb": "Rocket-finned convertible. Half a road long, and it corners like a sofa.",
			"top_speed": 70.5, "accel": 10.4, "accel_curve": 1.8, "grip": 19.8,
			"drift_grip": 0.78, "drift_angle": 24.0, "yaw_response": 8.8,
			"wheelbase": 3.30, "mass": 1900.0, "gears": 4,
			"stat_speed": 2, "stat_accel": 3, "stat_grip": 1, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.68,
			"liveries": [
				[Color("b8495a"), Color("f0e6d8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1f2228"), Color("c8ccd2"), Color("f4f1ea"), Color("f4f1ea")],
				[Color("e9e3d2"), Color("8a2a2e"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("5f8fa8"), Color("f0e6d8"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "breeze", "name": "Breeze", "model": "breeze",
			"blurb": "Two-tone hardtop with small fins. Smooth, heavy and happy to slide.",
			"top_speed": 68.5, "accel": 10.4, "accel_curve": 1.75, "grip": 20.6,
			"drift_grip": 0.79, "drift_angle": 25.0, "yaw_response": 9.6,
			"wheelbase": 2.84, "mass": 1550.0, "gears": 4,
			"stat_speed": 2, "stat_accel": 3, "stat_grip": 2, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.78,
			"liveries": [
				[Color("2f6f8f"), Color("f0ece0"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b23a34"), Color("f0ece0"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1c1e24"), Color("c8ccd2"), Color("f4f1ea"), Color("f4f1ea")],
				[Color("d9c9a3"), Color("f0ece0"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "mullion", "name": "Mullion", "model": "mullion",
			"blurb": "Split-window coupe. Sharp tail, big V8 and a fast, tidy turn-in.",
			"top_speed": 75.5, "accel": 11.2, "accel_curve": 1.7, "grip": 21.6,
			"drift_grip": 0.80, "drift_angle": 26.0, "yaw_response": 11.0,
			"wheelbase": 2.49, "mass": 1525.0, "gears": 4,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 3, "stat_drift": 4,
			"engine_kind": "v8", "engine_pitch": 0.8,
			"liveries": [
				[Color("9a1f24"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1b1d22"), Color("c8ccd2"), Color("f4f1ea"), Color("f4f1ea")],
				[Color("e6e1d4"), Color("9a1f24"), Color("9a1f24"), Color("f4f1ea")],
				[Color("2d5f8a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "cascade", "name": "Cascade", "model": "cascade",
			"blurb": "The first of the muscle coupes. Tall grille, long bonnet, big shove.",
			"top_speed": 74.5, "accel": 10.8, "accel_curve": 1.75, "grip": 20.0,
			"drift_grip": 0.78, "drift_angle": 24.0, "yaw_response": 9.2,
			"wheelbase": 3.15, "mass": 1860.0, "gears": 4,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 2, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.72,
			"liveries": [
				[Color("1b1d22"), Color("c8ccd2"), Color("f4f1ea"), Color("f4f1ea")],
				[Color("a3262a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("9db7c8"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("3f6f5a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "harbinger", "name": "Harbinger", "model": "harbinger",
			"blurb": "Grille-less fastback. Clean, low and quicker than it looks.",
			"top_speed": 70.5, "accel": 10.4, "accel_curve": 1.7, "grip": 21.2,
			"drift_grip": 0.80, "drift_angle": 25.0, "yaw_response": 10.4,
			"wheelbase": 2.77, "mass": 1400.0, "gears": 4,
			"stat_speed": 2, "stat_accel": 3, "stat_grip": 3, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.78,
			"liveries": [
				[Color("a82e30"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1f2228"), Color("c8ccd2"), Color("f4f1ea"), Color("f4f1ea")],
				[Color("b9bec6"), Color("9a1f24"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2f8f8a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "fable", "name": "Fable", "model": "fable",
			"blurb": "Rounded step-down coupe. A stock-car champion that loves to lean.",
			"top_speed": 66.5, "accel": 9.4, "accel_curve": 1.7, "grip": 20.4,
			"drift_grip": 0.79, "drift_angle": 25.0, "yaw_response": 9.4,
			"wheelbase": 3.15, "mass": 1640.0, "gears": 4,
			"stat_speed": 1, "stat_accel": 2, "stat_grip": 2, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 0.85,
			"liveries": [
				[Color("c98a92"), Color("f0e6d8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("5f8fb0"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1f2228"), Color("c8ccd2"), Color("f4f1ea"), Color("f4f1ea")],
				[Color("e6dcc0"), Color("8a2a2e"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
