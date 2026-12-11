extends RefCounted
## Grand tourers, roadsters, fastbacks and muscle cars of the 1950s to the early 1990s.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"caracal": {
			"rings": [
				[-2.22, 0.50, 0.34, 0.56, 0.44, 0.54, 0.52, 0.42, 0.56, 0.57],
				[-1.95, 0.66, 0.28, 0.72, 0.44, 0.68, 0.58, 0.52, 0.64, 0.66],
				[-1.27, 0.78, 0.26, 0.82, 0.48, 0.78, 0.66, 0.60, 0.72, 0.75],
				[-0.35, 0.80, 0.24, 0.83, 0.50, 0.80, 0.74, 0.66, 0.80, 0.82],
				[0.55, 0.80, 0.24, 0.83, 0.50, 0.80, 0.76, 0.68, 0.80, 0.81],
				[1.17, 0.80, 0.26, 0.83, 0.52, 0.80, 0.78, 0.64, 0.84, 0.85],
				[1.85, 0.74, 0.30, 0.78, 0.52, 0.72, 0.72, 0.56, 0.76, 0.77],
				[2.23, 0.60, 0.36, 0.66, 0.50, 0.60, 0.62, 0.46, 0.64, 0.65],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "deck", "deck", "deck"],
			"wheels": [[-1.27, 0.74], [1.17, 0.74]],
			"wheel_r": 0.32, "wheel_w": 0.2, "wheel_style": "wire", "wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"bare": true,
			"tail": "round",
			"extra": _caracal_extra,
			"parts": [
				{"t": "arches", "lip": 0.045},
				{"t": "fender_tubes", "x": 0.6, "w": 0.24, "z0": -2.12, "z1": -0.9, "h": 0.07, "r": 0.085},
				{"t": "grille", "style": "oval", "w": 0.32, "y0": 0.38, "y1": 0.5},
				{"t": "bumper", "y": 0.4, "h": 0.05, "d": 0.07, "w": 0.66, "wrap": 0.1, "gap": 0.3},
				{"t": "hood_scoop", "z": -1.3, "l": 0.8, "w": 0.3, "h": 0.04, "opening": false},
				{"t": "cockpit", "style": "touring", "screen": 0.3, "rake": 0.2},
				{"t": "side_pipes", "z0": -0.95, "z1": 1.0, "r": 0.04},
				{"t": "exhaust", "style": "center", "y": 0.38},
			],
		},
		"tuxedo": {
			"rings": [
				[-2.27, 0.58, 0.33, 0.64, 0.45, 0.63, 0.58, 0.48, 0.66, 0.69],
				[-1.93, 0.69, 0.29, 0.74, 0.46, 0.69, 0.65, 0.54, 0.76, 0.79],
				[-1.30, 0.75, 0.25, 0.79, 0.47, 0.75, 0.71, 0.61, 0.83, 0.85],
				[-0.52, 0.78, 0.24, 0.82, 0.50, 0.78, 0.78, 0.68, 0.90, 0.92],
				[0.45, 0.78, 0.24, 0.82, 0.50, 0.78, 0.84, 0.69, 1.23, 1.25],
				[1.12, 0.77, 0.25, 0.81, 0.51, 0.77, 0.84, 0.65, 1.22, 1.24],
				[1.72, 0.74, 0.28, 0.78, 0.51, 0.73, 0.79, 0.57, 1.00, 1.02],
				[2.08, 0.68, 0.31, 0.73, 0.49, 0.69, 0.68, 0.52, 0.76, 0.78],
				[2.28, 0.59, 0.36, 0.65, 0.49, 0.61, 0.64, 0.47, 0.67, 0.69],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "fastback", "deck"],
			"wheels": [[-1.30, 0.69], [1.19, 0.69]],
			"wheel_r": 0.32, "wheel_w": 0.20, "wheel_style": "wire", "wheel_spokes": 12,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"bare": true,
			"tail": "round",
			"extra": _tuxedo_extra,
			"parts": [
				{"t": "arches", "lip": 0.04},
				{"t": "fender_tubes", "x": 0.57, "w": 0.24, "z0": -2.15, "z1": -0.75, "h": 0.07, "r": 0.085},
				{"t": "grille", "style": "slats", "w": 0.43, "y0": 0.38, "y1": 0.68, "slats": 5},
				{"t": "bumper", "y": 0.40, "h": 0.06, "d": 0.10, "w": 0.70, "wrap": 0.12},
				{"t": "bumper", "end": "rear", "y": 0.40, "h": 0.06, "d": 0.10, "w": 0.66, "wrap": 0.12},
				{"t": "hood_scoop", "z": -1.12, "l": 0.46, "w": 0.30, "h": 0.025, "opening": false},
				{"t": "mirrors", "z": -0.43, "y": 0.85, "x": 0.82},
				{"t": "exhaust", "style": "dual", "x": 0.43, "y": 0.34},
			],
		},
		"corvina": {
			"rings": [
				[-2.31, 0.46, 0.34, 0.52, 0.47, 0.52, 0.61, 0.44, 0.61, 0.62],
				[-1.96, 0.67, 0.27, 0.77, 0.46, 0.74, 0.64, 0.61, 0.72, 0.74],
				[-1.32, 0.77, 0.24, 0.83, 0.47, 0.81, 0.68, 0.66, 0.88, 0.78],
				[-0.38, 0.79, 0.23, 0.84, 0.49, 0.82, 0.74, 0.64, 0.90, 0.82],
				[0.42, 0.79, 0.23, 0.84, 0.49, 0.82, 0.80, 0.61, 1.04, 1.06],
				[1.05, 0.78, 0.24, 0.83, 0.50, 0.81, 0.80, 0.59, 1.04, 1.06],
				[1.70, 0.74, 0.27, 0.80, 0.49, 0.77, 0.72, 0.55, 0.86, 0.88],
				[2.14, 0.68, 0.30, 0.75, 0.46, 0.71, 0.64, 0.51, 0.73, 0.75],
				[2.34, 0.60, 0.35, 0.67, 0.46, 0.63, 0.61, 0.47, 0.64, 0.66],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "fastback", "deck"],
			"wheels": [[-1.32, 0.73], [1.17, 0.74]],
			"wheel_r": 0.31, "wheel_w": 0.21, "wheel_style": "star", "wheel_color": Color("c8ccd2"),
			"stripe_w": 0.10,
			"tail": "quad",
			"parts": [
				{"t": "arches", "lip": 0.035},
				{"t": "lamps", "style": "popup", "x": 0.53, "z": -1.85, "w": 0.28, "l": 0.30, "h": 0.11},
				{"t": "grille", "style": "slot", "w": 0.29, "y0": 0.38, "y1": 0.48},
				{"t": "airdam", "y0": 0.24, "y1": 0.34, "w": 0.55, "d": 0.08},
				{"t": "strakes", "z0": -0.98, "z1": -0.54, "y0": 0.39, "y1": 0.61, "n": 3, "d": 0.04},
				{"t": "mirrors", "z": -0.30, "y": 0.82, "x": 0.82},
				{"t": "wing", "style": "ducktail", "z": 2.31, "l": 0.30, "h": 0.055, "color": Color("b9bec4")},
				{"t": "exhaust", "style": "dual", "x": 0.43, "y": 0.32},
			],
		},
		"fluke": {
			"rings": [
				[-2.15, 0.52, 0.32, 0.59, 0.43, 0.58, 0.55, 0.51, 0.60, 0.61],
				[-1.91, 0.66, 0.26, 0.71, 0.43, 0.68, 0.61, 0.58, 0.68, 0.69],
				[-1.17, 0.75, 0.24, 0.80, 0.47, 0.78, 0.69, 0.67, 0.83, 0.84],
				[-0.55, 0.77, 0.23, 0.82, 0.49, 0.81, 0.77, 0.68, 0.90, 0.91],
				[0.25, 0.77, 0.23, 0.82, 0.50, 0.80, 0.82, 0.65, 1.18, 1.20],
				[0.83, 0.76, 0.24, 0.81, 0.50, 0.79, 0.82, 0.62, 1.18, 1.20],
				[1.20, 0.78, 0.24, 0.84, 0.50, 0.83, 0.78, 0.64, 1.06, 1.08],
				[1.62, 0.81, 0.25, 0.87, 0.51, 0.85, 0.75, 0.69, 0.93, 0.95],
				[2.10, 0.78, 0.29, 0.84, 0.49, 0.82, 0.70, 0.64, 0.80, 0.82],
				[2.18, 0.73, 0.34, 0.79, 0.47, 0.78, 0.68, 0.60, 0.75, 0.77],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "fastback", "deck", "deck"],
			"wheels": [[-1.17, 0.70], [1.10, 0.75]],
			"wheel_r": 0.31, "wheel_w": 0.24, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"parts": [
				{"t": "arches", "lip": 0.045, "out": 0.02},
				{"t": "fender_tubes", "x": 0.54, "w": 0.22, "z0": -2.06, "z1": -0.55, "h": 0.09, "r": 0.09},
				{"t": "grille", "style": "slot", "w": 0.25, "y0": 0.36, "y1": 0.45},
				{"t": "airdam", "y0": 0.23, "y1": 0.32, "w": 0.57, "d": 0.07},
				{"t": "mirrors", "z": -0.44, "y": 0.88, "x": 0.80},
				{"t": "wing", "style": "whale", "z": 2.01, "y": 0.90, "half": 0.71, "chord": 0.38},
				{"t": "exhaust", "style": "center", "y": 0.32},
			],
		},
		"moonshine": {
			"rings": [
				[-2.36, 0.78, 0.30, 0.85, 0.48, 0.84, 0.70, 0.76, 0.75, 0.77],
				[-2.12, 0.88, 0.26, 0.94, 0.48, 0.92, 0.76, 0.83, 0.83, 0.85],
				[-1.45, 0.91, 0.24, 0.97, 0.49, 0.95, 0.82, 0.84, 0.91, 0.94],
				[-0.53, 0.92, 0.24, 0.98, 0.50, 0.95, 0.85, 0.82, 0.94, 0.97],
				[0.35, 0.91, 0.24, 0.97, 0.51, 0.93, 0.89, 0.69, 1.20, 1.22],
				[0.68, 0.90, 0.25, 0.96, 0.51, 0.92, 0.89, 0.66, 1.20, 1.22],
				[1.35, 0.89, 0.27, 0.95, 0.51, 0.91, 0.85, 0.64, 1.00, 1.02],
				[1.96, 0.88, 0.29, 0.94, 0.50, 0.90, 0.78, 0.73, 0.86, 0.88],
				[2.35, 0.84, 0.34, 0.90, 0.49, 0.87, 0.75, 0.76, 0.82, 0.84],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "fastback", "deck"],
			"wheels": [[-1.45, 0.85], [1.29, 0.86]],
			"wheel_r": 0.32, "wheel_w": 0.25, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.16,
			"number": "hood",
			"tail": "bar",
			"parts": [
				{"t": "arches", "lip": 0.04},
				{"t": "grille", "style": "slats", "w": 0.44, "y0": 0.43, "y1": 0.67, "slats": 4},
				{"t": "bumper", "y": 0.42, "h": 0.08, "d": 0.11, "w": 0.91, "wrap": 0.12},
				{"t": "bumper", "end": "rear", "y": 0.42, "h": 0.08, "d": 0.11, "w": 0.91, "wrap": 0.12},
				{"t": "airdam", "y0": 0.25, "y1": 0.36, "w": 0.85, "d": 0.08},
				{"t": "hood_scoop", "z": -1.90, "l": 0.75, "w": 0.45, "h": 0.13, "color": Color("1c1c22")},
				{"t": "mirrors", "z": -0.43, "y": 0.89, "x": 0.91},
				{"t": "louvers", "z0": 0.78, "z1": 1.42, "n": 4, "inset": 0.07, "lift": 0.045},
				{"t": "exhaust", "style": "dual", "x": 0.50, "y": 0.31},
			],
		},
		"kasten": {
			"rings": [
				[-2.18, 0.72, 0.32, 0.78, 0.46, 0.76, 0.64, 0.70, 0.72, 0.75],
				[-1.98, 0.80, 0.26, 0.84, 0.47, 0.82, 0.72, 0.76, 0.82, 0.84],
				[-1.28, 0.82, 0.24, 0.86, 0.49, 0.84, 0.80, 0.77, 0.91, 0.93],
				[-0.56, 0.82, 0.24, 0.86, 0.50, 0.84, 0.86, 0.76, 0.94, 0.96],
				[0.30, 0.82, 0.24, 0.86, 0.50, 0.84, 0.92, 0.70, 1.28, 1.30],
				[0.92, 0.82, 0.24, 0.86, 0.50, 0.84, 0.92, 0.70, 1.28, 1.30],
				[1.28, 0.82, 0.24, 0.86, 0.50, 0.84, 0.86, 0.76, 0.94, 0.96],
				[1.70, 0.82, 0.26, 0.86, 0.51, 0.84, 0.82, 0.76, 0.86, 0.89],
				[2.17, 0.80, 0.32, 0.84, 0.48, 0.82, 0.80, 0.76, 0.94, 0.95],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "roof", "rear_window", "deck"],
			"wheels": [[-1.28, 0.75], [1.28, 0.75]],
			"wheel_r": 0.31, "wheel_w": 0.22, "wheel_style": "slot", "wheel_spokes": 8,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.12,
			"tail": "rect",
			"extra": _kasten_extra,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.05, "out": 0.02},
				{"t": "lamps", "style": "quad", "x": 0.65, "r": 0.08, "y": 0.70},
				{"t": "grille", "style": "slats", "w": 0.28, "y0": 0.52, "y1": 0.66, "slats": 2},
				{"t": "bumper", "y": 0.40, "h": 0.10, "d": 0.10, "w": 0.86, "wrap": 0.10},
				{"t": "bumper", "end": "rear", "y": 0.40, "h": 0.10, "d": 0.10, "w": 0.86, "wrap": 0.10},
				{"t": "mirrors", "z": -0.47, "y": 0.90, "x": 0.86},
				{"t": "wing", "style": "gt", "z": 1.94, "y": 1.18, "half": 0.78, "chord": 0.26},
				{"t": "exhaust", "style": "dual", "x": 0.45, "y": 0.31},
			],
		},
		"katydid": {
			"rings": [
				[-1.70, 0.22, 0.28, 0.28, 0.36, 0.29, 0.44, 0.25, 0.47, 0.48],
				[-1.43, 0.44, 0.23, 0.49, 0.37, 0.49, 0.50, 0.42, 0.57, 0.58],
				[-1.145, 0.53, 0.20, 0.57, 0.38, 0.57, 0.55, 0.49, 0.67, 0.68],
				[-0.58, 0.55, 0.19, 0.59, 0.37, 0.59, 0.58, 0.50, 0.68, 0.69],
				[-0.35, 0.55, 0.19, 0.59, 0.38, 0.59, 0.62, 0.48, 0.65, 0.66],
				[0.42, 0.55, 0.19, 0.59, 0.38, 0.59, 0.61, 0.46, 0.64, 0.65],
				[1.05, 0.54, 0.20, 0.58, 0.38, 0.58, 0.57, 0.46, 0.65, 0.66],
				[1.45, 0.45, 0.25, 0.50, 0.39, 0.51, 0.50, 0.39, 0.58, 0.60],
				[1.70, 0.30, 0.32, 0.36, 0.42, 0.38, 0.48, 0.29, 0.51, 0.53],
			],
			"sections": ["nose", "hood", "hood", "hood", "cockpit", "cockpit", "deck", "deck"],
			"wheels": [[-1.145, 0.65], [1.145, 0.67]],
			"wheel_r": 0.29, "wheel_w": 0.18, "wheel_style": "steel", "wheel_color": Color("c8ccd2"),
			"stripe_w": 0.10,
			"number": "none",
			"bare": true,
			"extra": _katydid_extra,
			"parts": [
				{"t": "lamps", "style": "round", "x": 0.25, "y": 0.43, "r": 0.075, "depth": 0.025},
				{"t": "grille", "style": "oval", "w": 0.16, "y0": 0.31, "y1": 0.43},
				{"t": "cockpit", "style": "touring", "screen": 0.28, "rake": 0.18, "seat_z": 0.48},
			],
		},
	}


## A chrome strip along the top of the doors.
static func _caracal_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var z0 := -0.3
	var z1 := 0.5
	var ra := CarModel._ring_at(m.rings, z0)
	var rb := CarModel._ring_at(m.rings, z1)
	for side: float in [-1.0, 1.0]:
		mb.quad(Vector3(side * (float(ra[5]) + 0.01), float(ra[6]) - 0.03, z0), Vector3(side * (float(ra[5]) + 0.01), float(ra[6]), z0),
			Vector3(side * (float(rb[5]) + 0.01), float(rb[6]), z1), Vector3(side * (float(rb[5]) + 0.01), float(rb[6]) - 0.03, z1), c.chrome)


static func _tuxedo_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	for side: float in [-1.0, 1.0]:
		var a := Vector3(side * 0.69, 0.96, 1.65)
		var b := Vector3(side * 0.65, 0.75, 2.16)
		var d := Vector3(side * 0.59, 0.67, 2.25)
		mb.tri(a, b, d, c.body)
		var z0 := -0.44
		var z1 := 1.08
		var ra := CarModel._ring_at(m.rings, z0)
		var rb := CarModel._ring_at(m.rings, z1)
		mb.quad(Vector3(side * (float(ra[5]) + 0.012), float(ra[6]), z0),
			Vector3(side * (float(rb[5]) + 0.012), float(rb[6]), z1),
			Vector3(side * (float(rb[5]) + 0.012), float(rb[6]) - 0.025, z1),
			Vector3(side * (float(ra[5]) + 0.012), float(ra[6]) - 0.025, z0), c.chrome)


static func _kasten_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var z0 := 0.275
	var z1 := 0.325
	var r := CarModel._ring_at(m.rings, 0.30)
	var y0 := float(r[6])
	var y1 := float(r[8])
	for side: float in [-1.0, 1.0]:
		var x0 := side * (CarModel._side_x(r, y0) + 0.012)
		var x1 := side * (CarModel._side_x(r, y1) + 0.012)
		mb.quad(Vector3(x0, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y0, z1), c.body)


static func _katydid_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var radius := CarModel._wheel_r(m)
	var width := CarModel._wheel_w(m)
	for axle: Array in CarModel.wheel_layout(m):
		var wz := float(axle[0])
		for side: float in [-1.0, 1.0]:
			var outer := side * (float(axle[1]) + width * 0.5 + 0.025)
			for i in 8:
				var a0 := lerpf(-0.12, PI + 0.12, float(i) / 8.0)
				var a1 := lerpf(-0.12, PI + 0.12, float(i + 1) / 8.0)
				var za0 := wz + cos(a0) * (radius + 0.045)
				var za1 := wz + cos(a1) * (radius + 0.045)
				var ya0 := radius + sin(a0) * (radius + 0.045)
				var ya1 := radius + sin(a1) * (radius + 0.045)
				var xa := side * (CarModel._side_x(CarModel._ring_at(m.rings, za0), ya0) - 0.015)
				var xb := side * (CarModel._side_x(CarModel._ring_at(m.rings, za1), ya1) - 0.015)
				mb.quad(Vector3(xa, ya0, za0), Vector3(xb, ya1, za1), Vector3(outer, ya1, za1), Vector3(outer, ya0, za0), c.body)
				mb.quad(Vector3(outer, ya0 - 0.025, za0), Vector3(outer, ya1 - 0.025, za1),
					Vector3(outer, ya1, za1), Vector3(outer, ya0, za0), c.body.darkened(0.06))
	var hoop_z := 1.01
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.38, 0.88, hoop_z), Vector3(0.04, 0.44, 0.05), c.chrome)
	mb.box(Vector3(0.0, 1.10, hoop_z), Vector3(0.80, 0.045, 0.05), c.chrome)
	var pipe_x := 0.62
	var pipe_y := 0.24
	var pipe_r := 0.027
	var pipe_rings: Array = []
	for z: float in [-0.82, 1.50]:
		var ring: Array = []
		for i in 6:
			var a := TAU * float(i) / 6.0
			ring.append(Vector3(pipe_x + cos(a) * pipe_r, pipe_y + sin(a) * pipe_r, z))
		pipe_rings.append(ring)
	mb.loft(pipe_rings, [c.chrome])
	mb.quad(pipe_rings[1][0], pipe_rings[1][1], pipe_rings[1][2], pipe_rings[1][3], c.dark)
	mb.quad(pipe_rings[1][3], pipe_rings[1][4], pipe_rings[1][5], pipe_rings[1][0], c.dark)


static func specs() -> Array:
	return [
		{
			"id": "caracal", "name": "Caracal", "model": "caracal",
			"blurb": "Long-bonnet roadster. Light, rev-happy and always sideways.",
			"top_speed": 76.0, "accel": 9.6, "grip": 21.0, "drift_grip": 0.85, "drift_angle": 30.0,
			"drift_carry": 0.7, "yaw_response": 12.5, "wheelbase": 2.44, "mass": 1150.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 3, "stat_drift": 5,
			"engine_kind": "v6", "engine_pitch": 0.85,
			"liveries": [
				[Color("9fb4c8"), Color("1a1a24"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b3262b"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1f4a34"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("1a1a24"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "tuxedo", "name": "Tuxedo", "model": "tuxedo",
			"blurb": "Long-bonnet grand tourer. Calm at speed and tidy in bends.",
			"top_speed": 78.0, "accel": 9.0, "accel_curve": 1.8, "grip": 21.5,
			"drift_grip": 0.82, "drift_angle": 24.0, "drift_carry": 0.6, "yaw_response": 10.5,
			"wheelbase": 2.49, "mass": 1465.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 3, "stat_grip": 3, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 0.8,
			"liveries": [
				[Color("b8b3a4"), Color("b8b3a4"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("7a2528"), Color("7a2528"), Color("e8dfc8"), Color("1a1a1a")],
				[Color("214c3a"), Color("214c3a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("233b56"), Color("233b56"), Color("e8dfc8"), Color("1a1a1a")],
			],
		},
		{
			"id": "corvina", "name": "Corvina", "model": "corvina",
			"blurb": "Low-slung fastback. Long legs, light tail and a playful slide.",
			"top_speed": 80.0, "accel": 9.4, "accel_curve": 1.9, "grip": 21.5,
			"drift_grip": 0.80, "drift_angle": 25.0, "drift_carry": 0.6, "yaw_response": 10.5,
			"wheelbase": 2.49, "mass": 1450.0, "gears": 4,
			"stat_speed": 4, "stat_accel": 3, "stat_grip": 3, "stat_drift": 4,
			"engine_kind": "v8", "engine_pitch": 0.95,
			"liveries": [
				[Color("d2a13a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("a83232"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("ddd6c2"), Color("315a78"), Color("315a78"), Color("f4f1ea")],
				[Color("315a78"), Color("d2a13a"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "fluke", "name": "Fluke", "model": "fluke",
			"blurb": "Rear-engined fastback. Firm rear grip and a keen turn-in.",
			"top_speed": 79.0, "accel": 9.8, "accel_curve": 1.6, "grip": 22.8,
			"drift_grip": 0.83, "drift_angle": 26.0, "drift_carry": 0.6, "yaw_response": 12.0,
			"wheelbase": 2.27, "mass": 1335.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "flat6", "engine_pitch": 1.0,
			"liveries": [
				[Color("a83232"), Color("a83232"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("22252a"), Color("22252a"), Color("e8dfc8"), Color("1a1a1a")],
				[Color("b9bec4"), Color("b9bec4"), Color("315a78"), Color("f4f1ea")],
				[Color("28533f"), Color("28533f"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "moonshine", "name": "Moonshine", "model": "moonshine",
			"blurb": "Long-bonnet fastback. Straight-line pull with a loose tail.",
			"top_speed": 82.0, "accel": 9.0, "accel_curve": 2.0, "grip": 20.5,
			"drift_grip": 0.78, "drift_angle": 23.0, "drift_carry": 0.55, "yaw_response": 9.0,
			"wheelbase": 2.74, "mass": 1500.0, "gears": 4,
			"stat_speed": 5, "stat_accel": 3, "stat_grip": 2, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.75,
			"liveries": [
				[Color("244d7a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("c76528"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("35543b"), Color("e8dfc8"), Color("e8dfc8"), Color("1a1a1a")],
				[Color("22252a"), Color("d2a13a"), Color("d2a13a"), Color("1a1a1a")],
			],
		},
		{
			"id": "kasten", "name": "Kasten", "model": "kasten",
			"blurb": "Boxy touring saloon. Sharp turn-in and sure-footed grip.",
			"top_speed": 75.0, "accel": 10.0, "accel_curve": 1.45, "grip": 24.0,
			"drift_grip": 0.85, "drift_angle": 25.0, "drift_carry": 0.6, "yaw_response": 12.5,
			"wheelbase": 2.56, "mass": 1200.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 5, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.2,
			"liveries": [
				[Color("e5e1d6"), Color("a83232"), Color("315a78"), Color("f4f1ea")],
				[Color("a83232"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("315a78"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("22252a"), Color("d2a13a"), Color("d2a13a"), Color("1a1a1a")],
			],
		},
		{
			"id": "katydid", "name": "Katydid", "model": "katydid",
			"blurb": "Open-wheel special. Very light, very quick and eager to rotate.",
			"top_speed": 68.0, "accel": 11.2, "accel_curve": 1.3, "grip": 23.0,
			"drift_grip": 0.86, "drift_angle": 30.0, "drift_carry": 0.7, "yaw_response": 13.5,
			"wheelbase": 2.29, "mass": 500.0, "gears": 4,
			"stat_speed": 1, "stat_accel": 5, "stat_grip": 4, "stat_drift": 5,
			"engine_kind": "i4", "engine_pitch": 1.35,
			"liveries": [
				[Color("3f6b45"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("d2a13a"), Color("22252a"), Color("22252a"), Color("f4f1ea")],
				[Color("a83232"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("315a78"), Color("e8dfc8"), Color("e8dfc8"), Color("1a1a1a")],
			],
		},
	]
