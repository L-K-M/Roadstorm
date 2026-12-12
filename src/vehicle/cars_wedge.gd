extends RefCounted
## Wedge and mid-engine supercars of the late 1970s to the early 1990s.
## Each is an original low-poly design in the spirit of the period's shapes.

const STEEL := Color("b9bec4")


static func models() -> Dictionary:
	return {
		"inox": {
			"rings": [
				[-2.11, 0.80, 0.36, 0.86, 0.40, 0.84, 0.48, 0.80, 0.50, 0.51],
				[-1.85, 0.88, 0.26, 0.92, 0.40, 0.90, 0.54, 0.84, 0.58, 0.59],
				[-0.75, 0.90, 0.24, 0.93, 0.42, 0.91, 0.74, 0.82, 0.80, 0.81],
				[0.05, 0.90, 0.24, 0.93, 0.42, 0.90, 0.80, 0.66, 1.12, 1.14],
				[0.65, 0.90, 0.24, 0.93, 0.42, 0.90, 0.84, 0.66, 1.12, 1.14],
				[1.75, 0.90, 0.26, 0.93, 0.44, 0.91, 0.84, 0.84, 0.90, 0.91],
				[2.11, 0.88, 0.34, 0.92, 0.46, 0.90, 0.82, 0.84, 0.88, 0.89],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.16, 0.80], [1.25, 0.80]],
			"wheel_r": 0.31, "wheel_w": 0.22, "wheel_style": "slot", "wheel_color": Color("8d9298"),
			"stripe_w": 0.0,
			"lower": Color("26262b"),
			"parts": [
				{"t": "arches", "lip": 0.035},
				{"t": "lamps", "style": "popup", "x": 0.6, "z": -1.6, "w": 0.28, "l": 0.32, "h": 0.12},
				{"t": "airdam", "y0": 0.22, "y1": 0.34, "w": 0.84, "d": 0.08},
				{"t": "side_stripe", "y0": 0.41, "y1": 0.47, "color": Color("26262b")},
				{"t": "side_intake", "z0": 0.78, "z1": 1.2, "y0": 0.6, "y1": 0.76, "taper": 0.2},
				{"t": "mirrors", "z": -0.55, "color": Color("26262b")},
				{"t": "louvers", "z0": 0.72, "z1": 1.7, "n": 6},
				{"t": "wing", "style": "ducktail", "z": 2.11, "l": 0.3, "h": 0.05, "color": "body"},
				{"t": "exhaust", "x": 0.5, "y": 0.36},
			],
		},
		"scythe": {
			"rings": [
				[-2.07, 0.78, 0.22, 0.85, 0.34, 0.84, 0.42, 0.78, 0.45, 0.46],
				[-1.64, 0.86, 0.20, 0.91, 0.38, 0.90, 0.56, 0.82, 0.59, 0.60],
				[-1.22, 0.88, 0.20, 0.93, 0.42, 0.92, 0.66, 0.83, 0.69, 0.70],
				[-0.74, 0.88, 0.20, 0.93, 0.44, 0.92, 0.75, 0.82, 0.79, 0.80],
				[0.08, 0.90, 0.20, 0.95, 0.46, 0.92, 0.78, 0.60, 1.06, 1.07],
				[0.54, 0.92, 0.20, 0.97, 0.48, 0.94, 0.80, 0.60, 1.06, 1.07],
				[1.66, 0.93, 0.24, 0.98, 0.50, 0.96, 0.84, 0.86, 0.92, 0.93],
				[2.07, 0.92, 0.28, 0.97, 0.52, 0.95, 0.84, 0.86, 0.88, 0.89],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.19, 0.82], [1.26, 0.86]],
			"wheel_r": 0.30, "wheel_w": 0.27, "wheel_style": "disc", "wheel_color": Color("c8ccd2"),
			"stripe_w": 0.0,
			"number": "hood",
			"door_z": 0.40,
			"extra": _scythe_extra,
			"parts": [
				{"t": "arches", "style": "round", "lip": 0.04, "out": 0.025},
				{"t": "lamps", "style": "popup", "x": 0.56, "z": -1.74, "w": 0.22, "l": 0.30, "h": 0.11},
				{"t": "grille", "style": "slot", "w": 0.62, "y0": 0.24, "y1": 0.34},
				{"t": "airdam", "y0": 0.18, "y1": 0.26, "w": 0.83, "d": 0.06},
				{"t": "mirrors", "z": -0.48, "x": 0.86},
				{"t": "louvers", "z0": 0.62, "z1": 1.66, "n": 6, "inset": 0.08, "lift": 0.035},
				{"t": "rear_grille", "w": 0.90, "y0": 0.48, "y1": 0.78},
				{"t": "wing", "style": "box", "z": 1.94, "y": 1.12, "half": 0.90, "chord": 0.30, "plate": 0.16, "color": "body"},
				{"t": "exhaust", "style": "quad", "x": 0.44, "y": 0.30, "r": 0.042},
			],
		},
		"sidewinder": {
			"rings": [
				[-2.25, 0.74, 0.24, 0.80, 0.36, 0.78, 0.46, 0.72, 0.50, 0.51],
				[-1.78, 0.82, 0.22, 0.86, 0.40, 0.84, 0.57, 0.76, 0.61, 0.62],
				[-1.20, 0.84, 0.22, 0.88, 0.42, 0.86, 0.68, 0.77, 0.72, 0.73],
				[-0.65, 0.86, 0.22, 0.90, 0.44, 0.87, 0.75, 0.78, 0.79, 0.80],
				[0.15, 0.90, 0.22, 0.96, 0.46, 0.92, 0.79, 0.62, 1.11, 1.13],
				[0.75, 0.98, 0.22, 1.03, 0.48, 1.00, 0.82, 0.64, 1.11, 1.13],
				[1.82, 1.00, 0.24, 1.05, 0.50, 1.02, 0.84, 0.92, 0.88, 0.89],
				[2.24, 0.98, 0.28, 1.03, 0.52, 1.01, 0.84, 0.92, 0.86, 0.87],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.20, 0.79], [1.35, 0.93]],
			"wheel_r": 0.31, "wheel_w": 0.27, "wheel_style": "star", "wheel_color": Color("d4d8de"),
			"stripe_w": 0.0,
			"door_z": 0.16,
			"extra": _sidewinder_extra,
			"parts": [
				{"t": "arches", "lip": 0.038, "out": 0.02},
				{"t": "lamps", "style": "popup", "x": 0.52, "z": -1.82, "w": 0.22, "l": 0.32, "h": 0.11},
				{"t": "grille", "style": "slats", "w": 0.60, "y0": 0.26, "y1": 0.38, "slats": 2, "slat_color": Color("2a2a30")},
				{"t": "airdam", "y0": 0.19, "y1": 0.27, "w": 0.79, "d": 0.06},
				{"t": "strakes", "z0": -0.18, "z1": 0.75, "y0": 0.34, "y1": 0.72, "n": 5, "d": 0.055},
				{"t": "strakes", "z0": 0.75, "z1": 0.94, "y0": 0.34, "y1": 0.72, "n": 5, "d": 0.055},
				{"t": "mirrors", "z": -0.42, "x": 0.84},
				{"t": "rear_grille", "w": 0.97, "y0": 0.48, "y1": 0.78, "color": Color("2e2e36")},
				{"t": "exhaust", "style": "dual", "x": 0.54, "y": 0.30, "r": 0.045},
			],
		},
		"fiamma": {
			"rings": [
				[-2.22, 0.84, 0.20, 0.90, 0.34, 0.88, 0.44, 0.80, 0.47, 0.48],
				[-1.78, 0.90, 0.20, 0.95, 0.40, 0.93, 0.56, 0.84, 0.60, 0.61],
				[-1.18, 0.91, 0.20, 0.96, 0.44, 0.94, 0.68, 0.84, 0.72, 0.73],
				[-0.68, 0.92, 0.20, 0.97, 0.46, 0.94, 0.74, 0.84, 0.78, 0.79],
				[0.08, 0.93, 0.20, 0.98, 0.48, 0.94, 0.78, 0.60, 1.10, 1.12],
				[0.68, 0.94, 0.20, 0.99, 0.48, 0.95, 0.80, 0.60, 1.09, 1.11],
				[1.72, 0.94, 0.22, 0.99, 0.50, 0.97, 0.82, 0.88, 0.86, 0.87],
				[2.21, 0.92, 0.28, 0.97, 0.52, 0.96, 0.82, 0.88, 0.86, 0.87],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.18, 0.86], [1.27, 0.88]],
			"wheel_r": 0.31, "wheel_w": 0.28, "wheel_style": "star", "wheel_color": Color("d4d8de"),
			"stripe_w": 0.0,
			"bare": true,
			"tail": "quad",
			"door_z": 0.26,
			"extra": _fiamma_extra,
			"parts": [
				{"t": "arches", "lip": 0.038, "out": 0.02},
				{"t": "lamps", "style": "popup", "x": 0.58, "z": -1.82, "w": 0.22, "l": 0.32, "h": 0.11},
				{"t": "grille", "style": "slot", "w": 0.74, "y0": 0.22, "y1": 0.34},
				{"t": "airdam", "y0": 0.17, "y1": 0.24, "w": 0.88, "d": 0.06},
				{"t": "naca", "x": -0.36, "z": -1.52, "w": 0.26, "l": 0.52},
				{"t": "naca", "x": 0.36, "z": -1.52, "w": 0.26, "l": 0.52},
				{"t": "mirrors", "z": -0.44, "x": 0.88},
				{"t": "louvers", "z0": 0.76, "z1": 1.66, "n": 5, "inset": 0.10, "lift": 0.025},
				{"t": "rear_grille", "w": 0.90, "y0": 0.46, "y1": 0.78, "n": 4, "slat_color": Color("2a2a30")},
				{"t": "wing", "style": "hoop", "z": 2.02, "y": 1.15, "half": 0.94, "chord": 0.36, "color": "body"},
			],
		},
		"kirigami": {
			"rings": [
				[-2.08, 0.74, 0.24, 0.82, 0.42, 0.79, 0.49, 0.74, 0.51, 0.52],
				[-1.66, 0.80, 0.22, 0.87, 0.46, 0.84, 0.58, 0.77, 0.61, 0.62],
				[-1.20, 0.81, 0.22, 0.88, 0.48, 0.85, 0.66, 0.78, 0.69, 0.70],
				[-0.66, 0.82, 0.22, 0.89, 0.50, 0.86, 0.74, 0.77, 0.77, 0.78],
				[0.06, 0.82, 0.22, 0.89, 0.50, 0.86, 0.76, 0.58, 1.08, 1.09],
				[0.62, 0.82, 0.22, 0.89, 0.52, 0.86, 0.78, 0.58, 1.08, 1.09],
				[1.64, 0.82, 0.24, 0.89, 0.54, 0.86, 0.82, 0.79, 0.86, 0.87],
				[2.08, 0.80, 0.28, 0.88, 0.56, 0.85, 0.82, 0.79, 0.85, 0.86],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.20, 0.79], [1.24, 0.80]],
			"wheel_r": 0.30, "wheel_w": 0.23, "wheel_style": "star", "wheel_color": Color("d4d8de"),
			"stripe_w": 0.0,
			"door_z": 0.38,
			"extra": _kirigami_extra,
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.015},
				{"t": "lamps", "style": "popup", "x": 0.52, "z": -1.72, "w": 0.21, "l": 0.28, "h": 0.10},
				{"t": "grille", "style": "slot", "w": 0.56, "y0": 0.26, "y1": 0.36},
				{"t": "airdam", "y0": 0.19, "y1": 0.26, "w": 0.78, "d": 0.06},
				{"t": "side_intake", "z0": 0.64, "z1": 1.02, "y0": 0.62, "y1": 0.75, "taper": 0.1},
				{"t": "mirrors", "z": -0.40, "x": 0.80, "color": Color("1e1e24")},
				{"t": "louvers", "z0": 0.68, "z1": 1.60, "n": 6, "inset": 0.07, "lift": 0.028},
				{"t": "rear_grille", "w": 0.80, "y0": 0.52, "y1": 0.76},
				{"t": "wing", "style": "ducktail", "z": 2.08, "l": 0.34, "h": 0.09, "color": "body"},
				{"t": "exhaust", "style": "dual", "x": 0.44, "y": 0.31, "r": 0.04},
			],
		},
		"squall": {
			"rings": [
				[-2.11, 0.66, 0.26, 0.74, 0.36, 0.72, 0.52, 0.62, 0.55, 0.59],
				[-1.70, 0.76, 0.24, 0.83, 0.38, 0.81, 0.63, 0.70, 0.68, 0.72],
				[-1.16, 0.79, 0.24, 0.85, 0.38, 0.83, 0.73, 0.72, 0.77, 0.82],
				[-0.66, 0.80, 0.24, 0.85, 0.38, 0.84, 0.78, 0.72, 0.82, 0.86],
				[0.02, 0.80, 0.24, 0.85, 0.38, 0.83, 0.80, 0.56, 1.07, 1.13],
				[0.56, 0.80, 0.24, 0.86, 0.38, 0.84, 0.82, 0.56, 1.07, 1.13],
				[1.54, 0.81, 0.26, 0.86, 0.40, 0.84, 0.84, 0.74, 0.88, 0.92],
				[2.11, 0.78, 0.30, 0.84, 0.42, 0.82, 0.82, 0.72, 0.85, 0.89],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.16, 0.76], [1.18, 0.77]],
			"wheel_r": 0.31, "wheel_w": 0.24, "wheel_style": "star", "wheel_color": Color("d4d8de"),
			"stripe_w": 0.0,
			"lower": Color("202026"),
			"tail": "quad",
			"door_z": 0.42,
			"extra": _squall_extra,
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.02},
				{"t": "lamps", "style": "popup", "x": 0.48, "z": -1.72, "w": 0.21, "l": 0.28, "h": 0.10},
				{"t": "grille", "style": "slats", "w": 0.42, "y0": 0.28, "y1": 0.40, "slats": 2, "slat_color": Color("b8bcc4")},
				{"t": "airdam", "y0": 0.21, "y1": 0.28, "w": 0.70, "d": 0.06},
				{"t": "mirrors", "z": -0.44, "x": 0.78, "color": Color("202026")},
				{"t": "louvers", "z0": 0.72, "z1": 1.62, "n": 6, "inset": 0.09, "lift": 0.024},
				{"t": "rear_grille", "w": 0.78, "y0": 0.52, "y1": 0.78},
				{"t": "exhaust", "style": "dual", "x": 0.44, "y": 0.32, "r": 0.042},
			],
		},
		"fulmar": {
			"rings": [
				[-2.25, 0.62, 0.32, 0.72, 0.44, 0.70, 0.58, 0.56, 0.63, 0.66],
				[-1.85, 0.74, 0.26, 0.82, 0.46, 0.80, 0.68, 0.64, 0.74, 0.78],
				[-1.27, 0.80, 0.24, 0.88, 0.50, 0.85, 0.78, 0.68, 0.82, 0.87],
				[-0.45, 0.78, 0.24, 0.85, 0.50, 0.82, 0.84, 0.68, 0.88, 0.92],
				[0.10, 0.78, 0.24, 0.84, 0.50, 0.80, 0.84, 0.54, 1.24, 1.30],
				[0.82, 0.80, 0.24, 0.87, 0.52, 0.83, 0.86, 0.54, 1.24, 1.30],
				[1.13, 0.81, 0.26, 0.89, 0.52, 0.85, 0.86, 0.62, 1.10, 1.15],
				[1.62, 0.76, 0.28, 0.83, 0.52, 0.78, 0.78, 0.60, 0.85, 0.89],
				[2.25, 0.62, 0.34, 0.70, 0.48, 0.66, 0.64, 0.50, 0.68, 0.71],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "rear_window", "deck"],
			"wheels": [[-1.27, 0.76], [1.13, 0.77]],
			"wheel_r": 0.33, "wheel_w": 0.20, "wheel_style": "steel", "wheel_color": Color("c8ccd2"),
			"stripe_w": 0.0,
			"bare": true,
			"tail": "round",
			"door_z": 0.62,
			"extra": _fulmar_extra,
			"parts": [
				{"t": "arches", "lip": 0.055, "out": 0.015},
				{"t": "fender_tubes", "x": 0.58, "w": 0.24, "h": 0.11, "z0": -2.10, "z1": -0.82, "r": 0.105},
				{"t": "grille", "style": "oval", "w": 0.42, "y0": 0.38, "y1": 0.55},
				{"t": "bumper", "end": "front", "y": 0.32, "h": 0.055, "d": 0.08, "w": 0.76, "wrap": 0.16},
				{"t": "bumper", "end": "rear", "y": 0.38, "h": 0.055, "d": 0.08, "w": 0.74, "wrap": 0.16},
				{"t": "mirrors", "z": -0.35, "x": 0.78, "color": Color("c8ccd2")},
				{"t": "side_pipes", "z0": -0.82, "z1": 0.68, "y": 0.25, "r": 0.04},
			],
		},
	}


static func _scythe_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	# Dark trapezoidal duct in the bonnet.
	var z0 := -1.94
	var z1 := -1.58
	var ra := CarModel._ring_at(rings, z0)
	var rb := CarModel._ring_at(rings, z1)
	var wa := 0.20
	var wb := 0.30
	mb.quad(
		Vector3(-wa, CarModel._top_y(ra, wa) + 0.012, z0),
		Vector3(wa, CarModel._top_y(ra, wa) + 0.012, z0),
		Vector3(wb, CarModel._top_y(rb, wb) + 0.012, z1),
		Vector3(-wb, CarModel._top_y(rb, wb) + 0.012, z1),
		c.dark
	)
	# Dark V-shaped intakes low on the flanks behind the doors, hugging the mid crease.
	var iz0 := 0.18
	var iz1 := 0.84
	var r0 := CarModel._ring_at(rings, iz0)
	var r1 := CarModel._ring_at(rings, iz1)
	var my0 := float(r0[4])
	var my1 := float(r1[4])
	for side: float in [-1.0, 1.0]:
		var ya := 0.26
		var yb := 0.62
		var p_tip := Vector3(side * (CarModel._side_x(r0, my0) + 0.014), my0, iz0)
		var p_mid := Vector3(side * (CarModel._side_x(r1, my1) + 0.014), my1, iz1)
		var p_lo := Vector3(side * (CarModel._side_x(r1, ya) + 0.014), ya, iz1)
		var p_hi := Vector3(side * (CarModel._side_x(r1, yb) + 0.014), yb, iz1)
		mb.tri(p_tip, p_hi, p_mid, c.dark)
		mb.tri(p_tip, p_mid, p_lo, c.dark)
		# Upper shoulder box scoop behind the cabin window.
		var sz0 := 0.56
		var sz1 := 1.10
		var sr0 := CarModel._ring_at(rings, sz0)
		var sr1 := CarModel._ring_at(rings, sz1)
		var sx0 := float(sr0[5]) - 0.06
		var sx1 := float(sr1[5]) - 0.04
		var sy0 := float(sr0[6])
		var sy1 := float(sr1[6])
		mb.hexahedron([
			Vector3(side * (sx0 - 0.12), sy0 - 0.02, sz0),
			Vector3(side * (sx0 + 0.04), sy0 - 0.02, sz0),
			Vector3(side * (sx1 + 0.04), sy1 - 0.02, sz1),
			Vector3(side * (sx1 - 0.12), sy1 - 0.02, sz1),
			Vector3(side * (sx0 - 0.12), sy0 + 0.10, sz0),
			Vector3(side * (sx0 + 0.04), sy0 + 0.10, sz0),
			Vector3(side * (sx1 + 0.04), sy1 + 0.03, sz1),
			Vector3(side * (sx1 - 0.12), sy1 + 0.03, sz1),
		], c.body, (c.body as Color).lightened(0.08), false)
		mb.quad(
			Vector3(side * (sx0 - 0.10), sy0, sz0 - 0.008),
			Vector3(side * (sx0 - 0.10), sy0 + 0.08, sz0 - 0.008),
			Vector3(side * (sx0 + 0.02), sy0 + 0.08, sz0 - 0.008),
			Vector3(side * (sx0 + 0.02), sy0, sz0 - 0.008),
			c.dark
		)


static func _sidewinder_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var tail: Array = rings[rings.size() - 1]
	# Full-width horizontal slats standing proud over the tail panel and lamps.
	var z := float(tail[0]) + 0.038
	var w := float(tail[5]) - 0.04
	var y0 := 0.48
	var y1 := 0.78
	var n := 5
	var slat := Color("121216")
	for i in n:
		var y := lerpf(y0, y1, (float(i) + 0.5) / float(n))
		var t := 0.015
		mb.quad(
			Vector3(-w, y - t, z), Vector3(-w, y + t, z),
			Vector3(w, y + t, z), Vector3(w, y - t, z), slat
		)
	# Dark engine-bay cooling grille strips on the rear deck, split over the crown.
	for i in 4:
		var za := 1.00 + float(i) * 0.19
		var zb := za + 0.10
		var ra := CarModel._ring_at(rings, za)
		var rb := CarModel._ring_at(rings, zb)
		var hw := 0.62
		for side: float in [-1.0, 1.0]:
			mb.quad(
				Vector3(0.0, float(ra[9]) + 0.014, za),
				Vector3(side * hw, CarModel._top_y(ra, hw) + 0.014, za),
				Vector3(side * hw, CarModel._top_y(rb, hw) + 0.014, zb),
				Vector3(0.0, float(rb[9]) + 0.014, zb),
				c.dark
			)


static func _fiamma_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	# Dark triangular flank ducts behind the doors, hugging the body crease.
	var r_a := CarModel._ring_at(rings, 0.12)
	var r_b := CarModel._ring_at(rings, 0.84)
	var my_a := float(r_a[4])
	var my_b := float(r_b[4])
	var r_u0 := CarModel._ring_at(rings, 0.60)
	var r_u1 := CarModel._ring_at(rings, 1.12)
	for side: float in [-1.0, 1.0]:
		var p_tip := Vector3(side * (CarModel._side_x(r_a, my_a) + 0.014), my_a, 0.12)
		var p_mid := Vector3(side * (CarModel._side_x(r_b, my_b) + 0.014), my_b, 0.84)
		var p_lo := Vector3(side * (CarModel._side_x(r_b, 0.30) + 0.014), 0.30, 0.84)
		var p_hi := Vector3(side * (CarModel._side_x(r_b, 0.62) + 0.014), 0.62, 0.84)
		mb.tri(p_tip, p_hi, p_mid, c.dark)
		mb.tri(p_tip, p_mid, p_lo, c.dark)
		mb.tri(
			Vector3(side * (CarModel._side_x(r_u0, 0.72) + 0.014), 0.72, 0.60),
			Vector3(side * (CarModel._side_x(r_u1, 0.80) + 0.014), 0.80, 1.12),
			Vector3(side * (CarModel._side_x(r_u1, 0.66) + 0.014), 0.66, 1.12),
			c.dark
		)
	# Three central chrome exhaust tips under the tail.
	var tail: Array = rings[rings.size() - 1]
	var tz := float(tail[0])
	var ey := 0.32
	var er := 0.042
	for x: float in [-0.10, 0.0, 0.10]:
		for i in 6:
			var a0 := TAU * float(i) / 6.0
			var a1 := TAU * float(i + 1) / 6.0
			var d0 := Vector3(cos(a0) * er, sin(a0) * er, 0.0)
			var d1 := Vector3(cos(a1) * er, sin(a1) * er, 0.0)
			var tip := Vector3(x, ey, tz + 0.10)
			mb.quad(tip - Vector3(0, 0, 0.14) + d0, tip - Vector3(0, 0, 0.14) + d1, tip + d1, tip + d0, c.chrome)
			mb.tri(tip, tip + d0 * 0.8, tip + d1 * 0.8, c.dark)


static func _kirigami_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	# Crisp dark waistline trim following the sharp mid-body crease, broken cleanly at arches and door number.
	var spans := [[-2.04, -1.60], [-0.80, -0.49], [-0.07, 0.82], [1.64, 2.04]]
	for side: float in [-1.0, 1.0]:
		for sp: Array in spans:
			var za := float(sp[0])
			var zb := float(sp[1])
			var ra := CarModel._ring_at(rings, za)
			var rb := CarModel._ring_at(rings, zb)
			var ya := float(ra[4])
			var yb := float(rb[4])
			var xa := float(ra[3]) + 0.010
			var xb := float(rb[3]) + 0.010
			mb.quad(
				Vector3(side * xa, ya - 0.018, za),
				Vector3(side * xa, ya + 0.018, za),
				Vector3(side * xb, yb + 0.018, zb),
				Vector3(side * xb, yb - 0.018, zb),
				c.dark
			)


static func _squall_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	# Scalloped dark flank scoop behind the doors on the curved rear quarters.
	var r0 := CarModel._ring_at(rings, 0.20)
	var r1 := CarModel._ring_at(rings, 0.78)
	for side: float in [-1.0, 1.0]:
		var p0 := Vector3(side * (CarModel._side_x(r0, 0.56) + 0.014), 0.56, 0.20)
		var p1 := Vector3(side * (CarModel._side_x(r0, 0.64) + 0.014), 0.64, 0.20)
		var p2 := Vector3(side * (CarModel._side_x(r1, 0.76) + 0.014), 0.76, 0.78)
		var p3 := Vector3(side * (CarModel._side_x(r1, 0.48) + 0.014), 0.48, 0.78)
		mb.quad(p0, p1, p2, p3, c.dark)


static func _fulmar_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var front: Array = rings[0]
	var zf := float(front[0]) - 0.018
	# Horizontal chrome bar across the oval grille.
	mb.quad(Vector3(-0.42, 0.45, zf), Vector3(-0.42, 0.48, zf), Vector3(0.42, 0.48, zf), Vector3(0.42, 0.45, zf), c.chrome)
	var r_rf0 := CarModel._ring_at(rings, 0.12)
	var r_rf1 := CarModel._ring_at(rings, 0.80)
	var r_gill0 := CarModel._ring_at(rings, -0.82)
	var r_gill1 := CarModel._ring_at(rings, -0.52)
	for side: float in [-1.0, 1.0]:
		# Sculpted tapered wheel-arch eyebrows hugging the top of each arch.
		for wz: float in [-1.27, 1.13]:
			var zs := [wz - 0.36, wz - 0.16, wz + 0.16, wz + 0.36]
			var outs := [-0.005, 0.04, 0.04, -0.005]
			var ys := [0.70, 0.75, 0.75, 0.70]
			for k in 3:
				var ra := CarModel._ring_at(rings, zs[k])
				var rb := CarModel._ring_at(rings, zs[k + 1])
				var xa := CarModel._side_x(ra, ys[k])
				var xb := CarModel._side_x(rb, ys[k + 1])
				mb.hexahedron([
					Vector3(side * (xa - 0.02), ys[k] - 0.022, zs[k]),
					Vector3(side * (xa + outs[k]), ys[k] - 0.018, zs[k]),
					Vector3(side * (xb + outs[k + 1]), ys[k + 1] - 0.018, zs[k + 1]),
					Vector3(side * (xb - 0.02), ys[k + 1] - 0.022, zs[k + 1]),
					Vector3(side * (xa - 0.02), ys[k] + 0.02, zs[k]),
					Vector3(side * (xa + outs[k]), ys[k] + 0.012, zs[k]),
					Vector3(side * (xb + outs[k + 1]), ys[k + 1] + 0.012, zs[k + 1]),
					Vector3(side * (xb - 0.02), ys[k + 1] + 0.02, zs[k + 1]),
				], c.body, (c.body as Color).lightened(0.12), false)
		# Classic 1950s front fender side gills behind front wheel.
		var gy0 := 0.56
		var gy1 := 0.72
		mb.quad(
			Vector3(side * (CarModel._side_x(r_gill0, gy0) + 0.012), gy0, -0.82),
			Vector3(side * (CarModel._side_x(r_gill0, gy1) + 0.012), gy1, -0.82),
			Vector3(side * (CarModel._side_x(r_gill1, gy1) + 0.012), gy1, -0.52),
			Vector3(side * (CarModel._side_x(r_gill1, gy0) + 0.012), gy0, -0.52),
			c.dark
		)
		for k in 2:
			var sy := lerpf(gy0, gy1, (float(k) + 1.0) / 3.0)
			mb.quad(
				Vector3(side * (CarModel._side_x(r_gill0, sy) + 0.018), sy - 0.012, -0.82),
				Vector3(side * (CarModel._side_x(r_gill0, sy) + 0.018), sy + 0.012, -0.82),
				Vector3(side * (CarModel._side_x(r_gill1, sy) + 0.018), sy + 0.012, -0.52),
				Vector3(side * (CarModel._side_x(r_gill1, sy) + 0.018), sy - 0.012, -0.52),
				c.chrome
			)
		# Gullwing roof door cutlines: chrome pillar frames + roof seam lines wrapping into the roof.
		var sx := side * 0.05
		var tw0 := side * (float(r_rf0[7]) + 0.008)
		var tw1 := side * (float(r_rf1[7]) + 0.008)
		var bw0 := side * (float(r_rf0[5]) + 0.008)
		var bw1 := side * (float(r_rf1[5]) + 0.008)
		var by0 := float(r_rf0[6])
		var by1 := float(r_rf1[6])
		var cy0 := float(r_rf0[9]) + 0.01
		var cy1 := float(r_rf1[9]) + 0.01
		var ty0 := float(r_rf0[8]) + 0.01
		var ty1 := float(r_rf1[8]) + 0.01
		# Transverse gullwing seams across roof from spine to window edge.
		mb.quad(Vector3(sx, cy0, 0.12), Vector3(tw0, ty0, 0.12), Vector3(tw0, ty0, 0.155), Vector3(sx, cy0, 0.155), c.chrome)
		mb.quad(Vector3(sx, cy1, 0.765), Vector3(tw1, ty1, 0.765), Vector3(tw1, ty1, 0.80), Vector3(sx, cy1, 0.80), c.chrome)
		# Front and rear chrome window-door frames running down from roof seam to beltline.
		mb.quad(Vector3(bw0, by0, 0.12), Vector3(tw0, ty0, 0.12), Vector3(tw0, ty0, 0.155), Vector3(bw0, by0, 0.155), c.chrome)
		mb.quad(Vector3(bw1, by1, 0.765), Vector3(tw1, ty1, 0.765), Vector3(tw1, ty1, 0.80), Vector3(bw1, by1, 0.80), c.chrome)
		# Chrome beltline sill trim under the side window.
		mb.quad(Vector3(bw0, by0 - 0.02, 0.12), Vector3(bw0, by0 + 0.01, 0.12), Vector3(bw1, by1 + 0.01, 0.80), Vector3(bw1, by1 - 0.02, 0.80), c.chrome)
		# Roof hinge spine seam (broken cleanly around the roof number disc).
		mb.quad(Vector3(sx, cy0, 0.12), Vector3(sx + side * 0.022, cy0, 0.12), Vector3(sx + side * 0.022, cy0, 0.18), Vector3(sx, cy0, 0.18), c.dark)
		mb.quad(Vector3(sx, cy1, 0.74), Vector3(sx + side * 0.022, cy1, 0.74), Vector3(sx + side * 0.022, cy1, 0.80), Vector3(sx, cy1, 0.80), c.dark)
	# Small chrome boot-lid handle trim on the tail.
	var zr := float(rings[rings.size() - 1][0]) + 0.014
	mb.quad(Vector3(-0.14, 0.49, zr), Vector3(-0.14, 0.515, zr), Vector3(0.14, 0.515, zr), Vector3(0.14, 0.49, zr), c.chrome)


static func specs() -> Array:
	return [
		{
			"id": "inox", "name": "Inox", "model": "inox",
			"blurb": "Brushed-steel gullwing wedge. Grippy and forgiving.",
			"top_speed": 75.0, "accel": 9.0, "grip": 22.5, "drift_grip": 0.83, "drift_angle": 24.0,
			"wheelbase": 2.41, "mass": 1230.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 3, "stat_grip": 4, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 0.95,
			"liveries": [
				[STEEL, Color("1c1c22"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a2c30"), Color("b9bec4"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("c9a24a"), Color("1c1c22"), Color("1a1a1a"), Color("f4f1ea")],
				[Color("b3262b"), Color("1c1c22"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "scythe", "name": "Scythe", "model": "scythe",
			"blurb": "Razor-nosed mid-engine wedge. Wild top speed, heavy in the turns.",
			"top_speed": 84.0, "accel": 9.4, "accel_curve": 1.9, "grip": 21.0,
			"drift_grip": 0.80, "drift_angle": 22.0, "yaw_response": 9.5,
			"wheelbase": 2.45, "mass": 1490.0, "gears": 5,
			"stat_speed": 5, "stat_accel": 3, "stat_grip": 2, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 1.05,
			"liveries": [
				[Color("f0ede4"), Color("1c1c22"), Color("1c1c22"), Color("f4f1ea")],
				[Color("e8b824"), Color("1c1c22"), Color("1c1c22"), Color("f4f1ea")],
				[Color("d42428"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a2d38"), Color("d8a52a"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "sidewinder", "name": "Sidewinder", "model": "sidewinder",
			"blurb": "Wide-hipped twelve-cylinder wedge. Planted on fast sweepers.",
			"top_speed": 83.0, "accel": 9.6, "accel_curve": 1.8, "grip": 22.0,
			"drift_grip": 0.82, "drift_angle": 24.0, "yaw_response": 10.5,
			"wheelbase": 2.55, "mass": 1500.0, "gears": 5,
			"stat_speed": 5, "stat_accel": 3, "stat_grip": 3, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 1.0,
			"liveries": [
				[Color("d4262b"), Color("1c1c22"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("f2efe6"), Color("1c1c22"), Color("1c1c22"), Color("f4f1ea")],
				[Color("f0c428"), Color("1c1c22"), Color("1c1c22"), Color("f4f1ea")],
				[Color("2e3546"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "fiamma", "name": "Fiamma", "model": "fiamma",
			"blurb": "Featherweight twin-turbo track wedge. Sharp turn-in, fierce grip.",
			"top_speed": 82.0, "accel": 10.2, "accel_curve": 1.6, "grip": 23.5,
			"drift_grip": 0.84, "drift_angle": 24.0, "yaw_response": 11.5,
			"wheelbase": 2.45, "mass": 1100.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 4, "stat_grip": 5, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 1.1,
			"liveries": [
				[Color("cc2026"), Color("1c1c22"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("f2c228"), Color("1c1c22"), Color("1c1c22"), Color("f4f1ea")],
				[Color("2d313c"), Color("cc2026"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e6de"), Color("cc2026"), Color("1a1a1a"), Color("f4f1ea")],
			],
		},
		{
			"id": "kirigami", "name": "Kirigami", "model": "kirigami",
			"blurb": "Compact folded-paper wedge. Light on its feet and eager to slide.",
			"top_speed": 76.0, "accel": 9.8, "accel_curve": 1.5, "grip": 22.8,
			"drift_grip": 0.84, "drift_angle": 26.0, "yaw_response": 12.0,
			"wheelbase": 2.44, "mass": 1000.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "v6", "engine_pitch": 1.2,
			"liveries": [
				[Color("efeae0"), Color("1e1e24"), Color("1e1e24"), Color("f4f1ea")],
				[Color("e6b822"), Color("1e1e24"), Color("1e1e24"), Color("f4f1ea")],
				[Color("1d5c3e"), Color("d8a832"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("c42828"), Color("1e1e24"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "squall", "name": "Squall", "model": "squall",
			"blurb": "Curvy mid-engine GT. Balanced, nimble and lively in a drift.",
			"top_speed": 77.0, "accel": 9.6, "accel_curve": 1.5, "grip": 22.0,
			"drift_grip": 0.83, "drift_angle": 27.0, "yaw_response": 11.5,
			"wheelbase": 2.34, "mass": 1100.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 3, "stat_drift": 4,
			"engine_kind": "v6", "engine_pitch": 1.15,
			"liveries": [
				[Color("d42b24"), Color("202026"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8ba2a"), Color("202026"), Color("202026"), Color("f4f1ea")],
				[Color("254a8a"), Color("e8e4da"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("8c96a0"), Color("202026"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "fulmar", "name": "Fulmar", "model": "fulmar",
			"blurb": "Fifties gullwing grand tourer. Long-legged and steady.",
			"top_speed": 77.0, "accel": 8.8, "accel_curve": 1.8, "grip": 21.5,
			"drift_grip": 0.82, "drift_angle": 24.0, "yaw_response": 10.5,
			"wheelbase": 2.40, "mass": 1500.0, "gears": 4,
			"stat_speed": 4, "stat_accel": 3, "stat_grip": 3, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 0.8,
			"liveries": [
				[Color("c4c8ce"), Color("c4c8ce"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("a82428"), Color("a82428"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("dfd8c4"), Color("dfd8c4"), Color("1c1c22"), Color("f4f1ea")],
				[Color("244c38"), Color("244c38"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
