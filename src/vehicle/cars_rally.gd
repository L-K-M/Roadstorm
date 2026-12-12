extends RefCounted
## Rally cars, Group B machines and hot hatches of the 1970s to the early 1990s.
## Each is an original low-poly design in the spirit of the period's shapes.

const CLADDING := Color("2b2d30")


static func models() -> Dictionary:
	return {
		"whiteout": {
			"rings": [
				[-2.10, 0.74, 0.34, 0.80, 0.50, 0.80, 0.78, 0.74, 0.86, 0.88],
				[-1.85, 0.80, 0.28, 0.86, 0.50, 0.85, 0.80, 0.76, 0.90, 0.92],
				[-0.75, 0.82, 0.26, 0.86, 0.52, 0.85, 0.88, 0.76, 0.96, 0.98],
				[-0.05, 0.82, 0.26, 0.86, 0.52, 0.84, 0.92, 0.62, 1.32, 1.35],
				[0.85, 0.82, 0.26, 0.86, 0.52, 0.84, 0.94, 0.62, 1.32, 1.35],
				[1.75, 0.82, 0.28, 0.86, 0.54, 0.85, 0.94, 0.76, 1.00, 1.02],
				[2.10, 0.78, 0.36, 0.84, 0.56, 0.83, 0.92, 0.76, 0.98, 1.00],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.22, 0.78], [1.30, 0.78]],
			"wheel_r": 0.32, "wheel_style": "star", "wheel_color": Color("e8e8e8"),
			"stripe_w": 0.16,
			"lower": CLADDING,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.09, "out": 0.035, "color": CLADDING},
				{"t": "lamps", "style": "quad", "x": 0.62, "r": 0.085, "y": 0.7},
				{"t": "grille", "style": "slats", "w": 0.4, "y0": 0.56, "y1": 0.82, "slats": 4},
				{"t": "bumper", "y": 0.44, "h": 0.12, "d": 0.1, "color": CLADDING},
				{"t": "airdam", "y0": 0.24, "y1": 0.38, "w": 0.8},
				{"t": "mirrors", "z": -0.45, "color": CLADDING},
				{"t": "wing", "style": "box", "z": 2.02, "y": 1.22, "half": 0.74, "chord": 0.26, "plate": 0.16},
				{"t": "exhaust", "x": 0.42},
			],
		},
		"tessera": {
			"rings": [
				[-1.98, 0.75, 0.32, 0.78, 0.48, 0.78, 0.80, 0.73, 0.84, 0.86],
				[-1.80, 0.76, 0.26, 0.79, 0.50, 0.78, 0.84, 0.74, 0.88, 0.90],
				[-0.76, 0.76, 0.25, 0.79, 0.52, 0.78, 0.92, 0.74, 0.96, 0.98],
				[-0.18, 0.76, 0.25, 0.79, 0.52, 0.77, 0.95, 0.65, 1.39, 1.41],
				[1.26, 0.76, 0.25, 0.79, 0.52, 0.77, 0.97, 0.65, 1.39, 1.41],
				[1.90, 0.76, 0.28, 0.79, 0.54, 0.78, 0.94, 0.74, 0.97, 0.98],
				[1.98, 0.74, 0.34, 0.78, 0.54, 0.78, 0.92, 0.73, 0.95, 0.96],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.20, 0.75], [1.28, 0.75]],
			"wheel_r": 0.32, "wheel_w": 0.25, "wheel_style": "slot", "wheel_spokes": 8, "wheel_color": Color("e6e8ec"),
			"stripe_w": 0.14,
			"door_z": 0.72,
			"extra": _tessera_extra,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.09, "out": 0.035},
				{"t": "lamps", "style": "quad", "x": 0.60, "r": 0.082, "y": 0.70, "depth": 0.045, "rim": CLADDING},
				{"t": "grille", "style": "slats", "w": 0.72, "y0": 0.58, "y1": 0.80, "slats": 3, "slat_color": Color("3b3e44")},
				{"t": "bumper", "end": "front", "y": 0.44, "h": 0.11, "d": 0.09, "w": 0.84, "wrap": 0.24, "color": CLADDING},
				{"t": "airdam", "y0": 0.24, "y1": 0.37, "w": 0.82, "d": 0.09},
				{"t": "bumper", "end": "rear", "y": 0.42, "h": 0.11, "d": 0.08, "w": 0.84, "wrap": 0.20, "color": CLADDING},
				{"t": "rear_grille", "w": 0.73, "y0": 0.62, "y1": 0.88},
				{"t": "mirrors", "z": -0.45, "color": CLADDING},
				{"t": "exhaust", "x": 0.44, "y": 0.29, "r": 0.045},
			],
		},
		"wasp": {
			"rings": [
				[-1.91, 0.70, 0.30, 0.73, 0.45, 0.72, 0.72, 0.67, 0.76, 0.78],
				[-1.72, 0.71, 0.25, 0.74, 0.48, 0.73, 0.78, 0.68, 0.82, 0.84],
				[-1.04, 0.72, 0.24, 0.74, 0.50, 0.73, 0.88, 0.68, 0.92, 0.94],
				[-0.42, 0.72, 0.24, 0.74, 0.50, 0.72, 0.92, 0.61, 1.33, 1.35],
				[0.86, 0.73, 0.24, 0.76, 0.50, 0.74, 0.94, 0.61, 1.33, 1.35],
				[1.70, 0.74, 0.26, 0.78, 0.52, 0.76, 0.94, 0.70, 0.97, 0.98],
				[1.91, 0.72, 0.32, 0.77, 0.54, 0.75, 0.92, 0.70, 0.95, 0.96],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.27, 0.72], [1.27, 0.74]],
			"wheel_r": 0.31, "wheel_w": 0.24, "wheel_style": "disc", "wheel_color": Color("e8eaee"),
			"stripe_w": 0.14,
			"number": "hood",
			"door_z": 0.20,
			"extra": _wasp_extra,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.085, "out": 0.035},
				{"t": "lamps", "style": "rect", "x": 0.66, "w": 0.24, "h": 0.11, "y": 0.70},
				{"t": "grille", "style": "slats", "w": 0.38, "y0": 0.58, "y1": 0.70, "slats": 3, "slat_color": Color("484c54")},
				{"t": "bumper", "end": "front", "y": 0.43, "h": 0.11, "d": 0.09, "w": 0.83, "wrap": 0.18, "color": CLADDING},
				{"t": "airdam", "y0": 0.23, "y1": 0.36, "w": 0.81, "d": 0.09},
				{"t": "bumper", "end": "rear", "y": 0.43, "h": 0.11, "d": 0.08, "w": 0.85, "wrap": 0.18, "color": CLADDING},
				{"t": "rear_grille", "w": 0.70, "y0": 0.62, "y1": 0.88},
				{"t": "roof_scoop", "z": 0.22, "l": 0.58, "w": 0.34, "h": 0.11},
				{"t": "strakes", "z0": 0.40, "z1": 0.74, "y0": 0.50, "y1": 0.82, "n": 2, "d": 0.02},
				{"t": "mirrors", "z": -0.70, "color": CLADDING},
				{"t": "wing", "style": "box", "z": 1.80, "y": 1.40, "half": 0.74, "chord": 0.24, "plate": 0.18},
				{"t": "exhaust", "x": 0.42, "y": 0.30, "r": 0.045},
			],
		},
		"sizzle": {
			"rings": [
				[-1.89, 0.71, 0.30, 0.74, 0.46, 0.73, 0.79, 0.69, 0.83, 0.85],
				[-1.76, 0.72, 0.25, 0.75, 0.48, 0.74, 0.83, 0.70, 0.87, 0.89],
				[-0.82, 0.72, 0.24, 0.75, 0.50, 0.74, 0.90, 0.70, 0.94, 0.96],
				[-0.30, 0.72, 0.24, 0.75, 0.50, 0.73, 0.93, 0.62, 1.38, 1.40],
				[1.30, 0.72, 0.24, 0.75, 0.50, 0.73, 0.94, 0.62, 1.38, 1.40],
				[1.79, 0.72, 0.26, 0.75, 0.52, 0.74, 0.91, 0.70, 0.95, 0.96],
				[1.89, 0.70, 0.32, 0.74, 0.52, 0.73, 0.89, 0.69, 0.92, 0.93],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.21, 0.69], [1.26, 0.69]],
			"wheel_r": 0.295, "wheel_w": 0.19, "wheel_style": "steelie", "wheel_color": Color("c4c8ce"),
			# Tiny positive stripe_w keeps c.stripe from livery[1] without drawing a top stripe.
			"stripe_w": 0.0000001,
			"door_z": 0.36,
			"extra": _sizzle_extra,
			"parts": [
				{"t": "arches", "style": "round", "lip": 0.048, "out": 0.012, "n": 8, "color": CLADDING},
				{"t": "lamps", "style": "round", "x": 0.55, "r": 0.095, "y": 0.68, "depth": 0.04, "rim": CLADDING},
				{"t": "grille", "style": "slats", "w": 0.69, "y0": 0.56, "y1": 0.79, "slats": 4, "slat_color": Color("303338")},
				{"t": "bumper", "end": "front", "y": 0.43, "h": 0.10, "d": 0.08, "w": 0.76, "wrap": 0.18, "color": CLADDING},
				{"t": "airdam", "y0": 0.23, "y1": 0.33, "w": 0.72, "d": 0.07},
				{"t": "bumper", "end": "rear", "y": 0.43, "h": 0.10, "d": 0.07, "w": 0.76, "wrap": 0.18, "color": CLADDING},
				{"t": "side_stripe", "z0": -0.90, "z1": 0.94, "y0": 0.24, "y1": 0.33, "color": CLADDING},
				{"t": "rear_grille", "w": 0.26, "y0": 0.56, "y1": 0.72},
				{"t": "mirrors", "z": -0.52, "color": CLADDING},
				{"t": "wing", "style": "roof", "z": 1.38, "y": 1.355, "half": 0.60, "chord": 0.19, "color": CLADDING},
				{"t": "exhaust", "x": 0.40, "y": 0.28, "r": 0.036},
			],
		},
		"cuneo": {
			"rings": [
				[-1.85, 0.66, 0.25, 0.72, 0.36, 0.70, 0.47, 0.64, 0.50, 0.51],
				[-1.48, 0.76, 0.22, 0.80, 0.42, 0.78, 0.66, 0.72, 0.69, 0.71],
				[-0.98, 0.78, 0.22, 0.82, 0.46, 0.80, 0.74, 0.72, 0.77, 0.79],
				[-0.26, 0.78, 0.22, 0.82, 0.48, 0.80, 0.78, 0.56, 1.09, 1.12],
				[0.40, 0.79, 0.22, 0.84, 0.50, 0.82, 0.80, 0.56, 1.09, 1.12],
				[0.96, 0.80, 0.24, 0.86, 0.52, 0.84, 0.84, 0.76, 0.86, 0.87],
				[1.85, 0.78, 0.30, 0.86, 0.54, 0.84, 0.84, 0.76, 0.86, 0.87],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.06, 0.73], [1.12, 0.76]],
			"wheel_r": 0.30, "wheel_w": 0.25, "wheel_style": "star", "wheel_color": Color("eae8e0"),
			"stripe_w": 0.14,
			"bare": true,
			"tail": "round",
			"number": "roof",
			"door_z": 0.28,
			"extra": _cuneo_extra,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.055, "out": 0.025},
				{"t": "grille", "style": "slot", "w": 0.46, "y0": 0.31, "y1": 0.41},
				{"t": "airdam", "y0": 0.20, "y1": 0.27, "w": 0.68, "d": 0.07},
				{"t": "rally_pod", "n": 4, "r": 0.082, "y": 0.605, "z": -1.72, "gap": 0.20},
				{"t": "side_intake", "z0": 0.32, "z1": 0.58, "y0": 0.45, "y1": 0.72, "taper": 0.15},
				{"t": "mirrors", "z": -0.60, "color": CLADDING},
				{"t": "louvers", "z0": 0.48, "z1": 1.44, "n": 6, "inset": 0.10},
				{"t": "wing", "style": "ducktail", "z": 1.85, "l": 0.28, "h": 0.08},
				{"t": "rear_grille", "w": 0.80, "y0": 0.38, "y1": 0.80, "n": 5, "slat_color": Color("383b42")},
				{"t": "exhaust", "x": 0.46, "y": 0.28, "r": 0.048},
			],
		},
		"rime": {
			"rings": [
				[-2.18, 0.74, 0.28, 0.79, 0.46, 0.78, 0.77, 0.72, 0.81, 0.83],
				[-1.92, 0.77, 0.24, 0.81, 0.48, 0.80, 0.83, 0.74, 0.87, 0.89],
				[-0.82, 0.78, 0.24, 0.82, 0.50, 0.80, 0.91, 0.74, 0.95, 0.97],
				[-0.18, 0.78, 0.24, 0.82, 0.50, 0.79, 0.94, 0.64, 1.38, 1.40],
				[0.94, 0.78, 0.24, 0.82, 0.50, 0.79, 0.95, 0.64, 1.38, 1.40],
				[1.54, 0.78, 0.25, 0.82, 0.52, 0.80, 0.95, 0.74, 0.99, 1.00],
				[2.18, 0.75, 0.30, 0.80, 0.54, 0.79, 0.93, 0.73, 0.96, 0.98],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.26, 0.73], [1.26, 0.73]],
			"wheel_r": 0.32, "wheel_w": 0.24, "wheel_style": "star", "wheel_color": Color("eab82e"),
			"stripe_w": 0.16,
			"door_z": 0.22,
			"extra": _rime_extra,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.065, "out": 0.025},
				{"t": "lamps", "style": "rect", "x": 0.75, "w": 0.27, "h": 0.11, "y": 0.76},
				{"t": "grille", "style": "slats", "w": 0.44, "y0": 0.65, "y1": 0.76, "slats": 2, "slat_color": Color("3a3e46")},
				{"t": "airdam", "y0": 0.21, "y1": 0.31, "w": 0.77, "d": 0.08},
				{"t": "airdam", "end": "rear", "y0": 0.23, "y1": 0.31, "w": 0.76, "d": 0.05},
				{"t": "hood_scoop", "z": -1.52, "l": 0.54, "w": 0.44, "h": 0.115},
				{"t": "rear_grille", "w": 0.28, "y0": 0.58, "y1": 0.75},
				{"t": "mirrors", "z": -0.52},
				{"t": "exhaust", "x": 0.46, "y": 0.28, "r": 0.05},
			],
		},
		"mobula": {
			"rings": [
				[-2.22, 0.68, 0.30, 0.72, 0.44, 0.71, 0.70, 0.65, 0.74, 0.76],
				[-1.92, 0.72, 0.25, 0.76, 0.46, 0.75, 0.78, 0.69, 0.82, 0.84],
				[-0.52, 0.73, 0.24, 0.77, 0.48, 0.75, 0.86, 0.69, 0.90, 0.92],
				[0.16, 0.73, 0.24, 0.77, 0.48, 0.74, 0.89, 0.59, 1.30, 1.33],
				[0.88, 0.73, 0.24, 0.77, 0.48, 0.74, 0.90, 0.59, 1.30, 1.33],
				[1.94, 0.73, 0.27, 0.77, 0.50, 0.75, 0.88, 0.69, 0.91, 0.92],
				[2.22, 0.70, 0.33, 0.75, 0.52, 0.74, 0.86, 0.68, 0.89, 0.90],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.20, 0.74], [1.24, 0.74]],
			"wheel_r": 0.31, "wheel_w": 0.24, "wheel_style": "turbine", "wheel_spokes": 10, "wheel_color": Color("e2e6ec"),
			"stripe_w": 0.15,
			"bare": true,
			"door_z": -0.14,
			"extra": _mobula_extra,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.09, "out": 0.04, "color": CLADDING},
				{"t": "lamps", "style": "round", "x": 0.55, "r": 0.092, "y": 0.60, "depth": 0.045, "rim": CLADDING},
				{"t": "grille", "style": "slats", "w": 0.68, "y0": 0.50, "y1": 0.70, "slats": 3, "slat_color": Color("383c42")},
				{"t": "bumper", "end": "front", "y": 0.41, "h": 0.10, "d": 0.09, "w": 0.78, "wrap": 0.22, "color": CLADDING},
				{"t": "airdam", "y0": 0.21, "y1": 0.34, "w": 0.76, "d": 0.09},
				{"t": "bumper", "end": "rear", "y": 0.42, "h": 0.10, "d": 0.08, "w": 0.79, "wrap": 0.20, "color": CLADDING},
				{"t": "rear_grille", "w": 0.70, "y0": 0.58, "y1": 0.82},
				{"t": "mirrors", "z": -0.24, "color": CLADDING},
			],
		},
	}


static func _tessera_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var body: Color = c.body
	var stripe: Color = c.stripe
	var dark: Color = c.dark
	# Raised power bulge along the centre of the bonnet with cooling slats.
	var z0 := -1.62
	var z1 := -0.82
	var w0 := 0.27
	var w1 := 0.33
	var ra := CarModel._ring_at(rings, z0)
	var rb := CarModel._ring_at(rings, z1)
	var y0 := CarModel._top_y(ra, w0) - 0.015
	var y1 := CarModel._top_y(rb, w1) - 0.015
	var h := 0.058
	mb.hexahedron([
		Vector3(-w0, y0, z0), Vector3(w0, y0, z0), Vector3(w1, y1, z1), Vector3(-w1, y1, z1),
		Vector3(-w0 + 0.05, y0 + h, z0 + 0.14), Vector3(w0 - 0.05, y0 + h, z0 + 0.14),
		Vector3(w1 - 0.05, y1 + h, z1 - 0.04), Vector3(-w1 + 0.05, y1 + h, z1 - 0.04),
	], body, body.lightened(0.08), false)
	for i in 3:
		var t := (float(i) + 0.5) / 3.0
		var za := lerpf(z0 + 0.22, z1 - 0.10, t) - 0.04
		var zb := za + 0.08
		var ya := lerpf(y0 + h, y1 + h, (za - (z0 + 0.14)) / maxf((z1 - 0.04) - (z0 + 0.14), 0.01)) + 0.008
		var yb := lerpf(y0 + h, y1 + h, (zb - (z0 + 0.14)) / maxf((z1 - 0.04) - (z0 + 0.14), 0.01)) + 0.008
		var vw := lerpf(w0 - 0.08, w1 - 0.08, t)
		mb.quad(Vector3(-vw, ya, za), Vector3(-vw, yb, zb), Vector3(vw, yb, zb), Vector3(vw, ya, za), dark)
	# Upright B and C door pillars across the long side glass for a five-door look.
	for pz: float in [0.16, 0.92]:
		_side_pillar(mb, rings, pz, 0.045, dark)
	# Tilted roof spoiler at the back edge of the roof with clean mounting wedges.
	var sz0 := 1.24
	var sz1 := 1.50
	var sy0 := 1.395
	var sy1 := 1.495
	var sh := 0.65
	mb.hexahedron([
		Vector3(-sh, sy0, sz0), Vector3(sh, sy0, sz0), Vector3(sh, sy1 - 0.035, sz1), Vector3(-sh, sy1 - 0.035, sz1),
		Vector3(-sh, sy0 + 0.035, sz0), Vector3(sh, sy0 + 0.035, sz0), Vector3(sh, sy1, sz1), Vector3(-sh, sy1, sz1),
	], stripe, stripe.lightened(0.12), false)
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * (sh - 0.03), sy0 - 0.005, sz0 + 0.04), Vector3(0.03, 0.04, 0.08), dark, dark, false)


static func _side_pillar(mb: MeshBuilder, rings: Array, pz: float, hw: float, col: Color) -> void:
	var pr := CarModel._ring_at(rings, pz)
	var b_y := float(pr[6]) + 0.01
	var t_y := float(pr[8]) - 0.01
	var b_x := float(pr[5]) + 0.008
	var t_x := float(pr[7]) + 0.008
	for side: float in [-1.0, 1.0]:
		mb.quad(Vector3(side * b_x, b_y, pz - hw), Vector3(side * t_x, t_y, pz - hw),
			Vector3(side * t_x, t_y, pz + hw), Vector3(side * b_x, b_y, pz + hw), col)


static func _wasp_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var dark: Color = c.dark
	var body: Color = c.body
	# Dark upper rear-quarter cooling vents behind the cabin glass.
	var z0 := 0.94
	var z1 := 1.44
	var ra := CarModel._ring_at(rings, z0)
	var rb := CarModel._ring_at(rings, z1)
	var y0 := 0.96
	var y1a := float(ra[8]) - 0.07
	var y1b := float(rb[8]) - 0.04
	for side: float in [-1.0, 1.0]:
		var x0a := CarModel._side_x(ra, y0) + 0.014
		var x1a := CarModel._side_x(ra, y1a) + 0.014
		var x0b := CarModel._side_x(rb, y0) + 0.014
		var x1b := CarModel._side_x(rb, y1b) + 0.014
		mb.quad(Vector3(side * x0a, y0, z0), Vector3(side * x1a, y1a, z0),
			Vector3(side * x1b, y1b, z1), Vector3(side * x0b, y0, z1), dark)
		for i in 2:
			var f := (float(i) + 1.0) / 3.0
			var yla := lerpf(y0, y1a, f)
			var ylb := lerpf(y0, y1b, f)
			var xla := CarModel._side_x(ra, yla) + 0.020
			var xlb := CarModel._side_x(rb, ylb) + 0.020
			mb.quad(Vector3(side * xla, yla - 0.011, z0 + 0.02), Vector3(side * xla, yla + 0.011, z0 + 0.02),
				Vector3(side * xlb, ylb + 0.011, z1 - 0.02), Vector3(side * xlb, ylb - 0.011, z1 - 0.02), body.darkened(0.12))


static func _sizzle_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var zf := float(rings[0][0]) - 0.016
	var stripe: Color = c.stripe
	var dark: Color = c.dark
	# Thin pinstripe framing the black grille and round headlamps in the stripe colour.
	var gw := 0.70
	var gy0 := 0.55
	var gy1 := 0.80
	var t := 0.022
	mb.quad(Vector3(-gw, gy1 - t, zf), Vector3(-gw, gy1, zf), Vector3(gw, gy1, zf), Vector3(gw, gy1 - t, zf), stripe)
	mb.quad(Vector3(-gw, gy0, zf), Vector3(-gw, gy0 + t, zf), Vector3(gw, gy0 + t, zf), Vector3(gw, gy0, zf), stripe)
	mb.quad(Vector3(-gw, gy0, zf), Vector3(-gw, gy1, zf), Vector3(-gw + t, gy1, zf), Vector3(-gw + t, gy0, zf), stripe)
	mb.quad(Vector3(gw - t, gy0, zf), Vector3(gw - t, gy1, zf), Vector3(gw, gy1, zf), Vector3(gw, gy0, zf), stripe)
	# Single upright B-pillar dividing the three-door side glass.
	_side_pillar(mb, rings, 0.44, 0.045, dark)


static func _cuneo_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var body: Color = c.body
	var dark: Color = c.dark
	var lamp: Color = c.lamp
	# Pop-up headlamp pods with properly inset lenses (work around CarModel popup lens width).
	var x := 0.56
	var z := -1.36
	var w := 0.24
	var l := 0.28
	var h := 0.115
	var z0 := z - l * 0.5
	var z1 := z + l * 0.5
	var ra := CarModel._ring_at(rings, z0)
	var rb := CarModel._ring_at(rings, z1)
	var y0 := CarModel._top_y(ra, x) - 0.015
	var y1 := CarModel._top_y(rb, x) - 0.015
	var yt := y0 + h
	for side: float in [-1.0, 1.0]:
		var xa := side * (x - w * 0.5)
		var xb := side * (x + w * 0.5)
		mb.hexahedron([
			Vector3(xa, y0, z0), Vector3(xb, y0, z0), Vector3(xb, y1, z1), Vector3(xa, y1, z1),
			Vector3(xa, yt, z0 + 0.025), Vector3(xb, yt, z0 + 0.025),
			Vector3(xb, y1 + h * 0.18, z1 - 0.05), Vector3(xa, y1 + h * 0.18, z1 - 0.05),
		], body, body.lightened(0.08), false)
		var zi := z0 + 0.016
		var lx0 := side * (x - w * 0.5 + 0.025)
		var lx1 := side * (x + w * 0.5 - 0.025)
		mb.quad(Vector3(lx0, y0 + 0.02, zi), Vector3(lx0, yt - 0.018, zi),
			Vector3(lx1, yt - 0.018, zi), Vector3(lx1, y0 + 0.02, zi), lamp)
	# Compact dark aero lip at the trailing edge of the short bubble roof.
	mb.box(Vector3(0.0, 1.115, 0.43), Vector3(1.10, 0.035, 0.11), dark, dark.lightened(0.1), false)


static func _rime_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var zf := float(rings[0][0])
	var dark: Color = c.dark
	# Wide lower bumper intake and twin rally fog lamps under the rectangular headlamps.
	mb.quad(Vector3(-0.36, 0.35, zf - 0.012), Vector3(-0.36, 0.53, zf - 0.012),
		Vector3(0.36, 0.53, zf - 0.012), Vector3(0.36, 0.35, zf - 0.012), dark)
	for side: float in [-1.0, 1.0]:
		CarModel._octagon(mb, Vector3(side * 0.55, 0.45, zf - 0.014), 0.088, dark)
		CarModel._octagon(mb, Vector3(side * 0.55, 0.45, zf - 0.020), 0.072, c.lamp)
	# Pair of dark bonnet extraction vents flanking the central intercooler scoop.
	var ra := CarModel._ring_at(rings, -1.42)
	var rb := CarModel._ring_at(rings, -1.04)
	for side: float in [-1.0, 1.0]:
		var x0 := side * 0.34
		var x1 := side * 0.54
		mb.quad(Vector3(x0, CarModel._top_y(ra, x0) + 0.01, -1.42),
			Vector3(x1, CarModel._top_y(ra, x1) + 0.01, -1.42),
			Vector3(x1, CarModel._top_y(rb, x1) + 0.01, -1.04),
			Vector3(x0, CarModel._top_y(rb, x0) + 0.01, -1.04), dark)
	# Dark B-pillar separating front and rear saloon door windows.
	_side_pillar(mb, rings, 0.36, 0.045, dark)
	# Tall swept-back rally saloon hoop wing with stripe accent on the blade.
	var body: Color = c.body
	var stripe: Color = c.stripe
	var wh := 0.72
	var wy := 1.30
	var wz0 := 1.90
	var wz1 := 2.16
	var base_y := 0.94
	mb.hexahedron([
		Vector3(-wh, wy, wz0), Vector3(wh, wy, wz0), Vector3(wh, wy, wz1), Vector3(-wh, wy, wz1),
		Vector3(-wh, wy + 0.03, wz0), Vector3(wh, wy + 0.03, wz0), Vector3(wh, wy + 0.065, wz1), Vector3(-wh, wy + 0.065, wz1),
	], body, body.lightened(0.1), false)
	var sw := 0.16
	mb.quad(Vector3(-sw, wy + 0.036, wz0 + 0.005), Vector3(sw, wy + 0.036, wz0 + 0.005),
		Vector3(sw, wy + 0.071, wz1 - 0.005), Vector3(-sw, wy + 0.071, wz1 - 0.005), stripe)
	for side: float in [-1.0, 1.0]:
		var xi := side * (wh - 0.035)
		var xo := side * (wh + 0.005)
		var a := minf(xi, xo)
		var b := maxf(xi, xo)
		mb.hexahedron([
			Vector3(a, base_y, 1.82), Vector3(b, base_y, 1.82), Vector3(b, base_y, 2.10), Vector3(a, base_y, 2.10),
			Vector3(a, wy + 0.03, wz0), Vector3(b, wy + 0.03, wz0), Vector3(b, wy + 0.065, wz1), Vector3(a, wy + 0.065, wz1),
		], body, body.lightened(0.08), false)


static func _mobula_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var stripe: Color = c.stripe
	var dark: Color = c.dark
	var chrome: Color = c.chrome
	# Rear fastback wing mounted on tall twin pedestals with raked end plates.
	var wh := 0.74
	var wy := 1.28
	var wz0 := 1.94
	var wz1 := 2.18
	var ped_x := 0.40
	var base_y := 0.87
	mb.hexahedron([
		Vector3(-wh, wy, wz0), Vector3(wh, wy, wz0), Vector3(wh, wy, wz1), Vector3(-wh, wy, wz1),
		Vector3(-wh, wy + 0.025, wz0), Vector3(wh, wy + 0.025, wz0), Vector3(wh, wy + 0.07, wz1), Vector3(-wh, wy + 0.07, wz1),
	], stripe, stripe.lightened(0.12), false)
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * ped_x, (base_y + wy) * 0.5, (wz0 + wz1) * 0.5),
			Vector3(0.04, wy - base_y + 0.02, 0.11), CLADDING, CLADDING.lightened(0.1), false)
		mb.box(Vector3(side * wh, wy + 0.015, (wz0 + wz1) * 0.5 + 0.01),
			Vector3(0.03, 0.14, 0.28), CLADDING, CLADDING.lightened(0.1), false)
	# Twin chrome side-exit exhaust tips protruding under the sills ahead of the rear flares.
	var ez := 0.54
	var er := CarModel._ring_at(rings, ez)
	var ex_in := float(er[1]) - 0.04
	var ex_out := float(er[1]) + 0.14
	var ey := float(er[2]) + 0.015
	var r := 0.046
	for side: float in [-1.0, 1.0]:
		var p_in := Vector3(side * ex_in, ey, ez - 0.06)
		var p_out := Vector3(side * ex_out, ey, ez + 0.04)
		var dir := (p_out - p_in).normalized()
		var up := Vector3.UP
		var fwd := dir.cross(up).normalized()
		for i in 6:
			var a0 := TAU * float(i) / 6.0
			var a1 := TAU * float(i + 1) / 6.0
			var d0 := (up * cos(a0) + fwd * sin(a0)) * r
			var d1 := (up * cos(a1) + fwd * sin(a1)) * r
			mb.quad(p_in + d0, p_in + d1, p_out + d1, p_out + d0, chrome)
			mb.tri(p_out, p_out + d0 * 0.78, p_out + d1 * 0.78, dark)


static func specs() -> Array:
	return [
		{
			"id": "whiteout", "name": "Whiteout", "model": "whiteout",
			"blurb": "Four-wheel-drive rally coupe. Claws out of corners on any surface.",
			"top_speed": 73.0, "accel": 10.6, "accel_curve": 1.4, "grip": 24.0,
			"drift_grip": 0.86, "drift_angle": 25.0, "yaw_response": 12.5,
			"wheelbase": 2.52, "mass": 1300.0, "gears": 5,
			"stat_speed": 2, "stat_accel": 5, "stat_grip": 5, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.15,
			"liveries": [
				[Color("f4f1ea"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
				[Color("e5262b"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1a1a24"), Color("d8a52a"), Color("d8a52a"), Color("1a1a1a")],
				[Color("f2c230"), Color("1a1a24"), Color("1a1a24"), Color("f4f1ea")],
			],
		},
		{
			"id": "tessera", "name": "Tessera", "model": "tessera",
			"blurb": "Wide-arched rally hatch. Fierce off the line and locked to the tarmac.",
			"top_speed": 72.0, "accel": 11.0, "accel_curve": 1.35, "grip": 24.8,
			"drift_grip": 0.87, "drift_angle": 25.0, "yaw_response": 13.0,
			"wheelbase": 2.48, "mass": 1340.0, "gears": 5,
			"stat_speed": 2, "stat_accel": 5, "stat_grip": 5, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.25,
			"liveries": [
				[Color("cc2026"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("eab824"), Color("1e2026"), Color("1e2026"), Color("f4f1ea")],
				[Color("f0ede4"), Color("1e6b3c"), Color("1e6b3c"), Color("f4f1ea")],
				[Color("246c78"), Color("e86422"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "wasp", "name": "Wasp", "model": "wasp",
			"blurb": "Mid-engined rally hatch. Short, wide and vicious through hairpins.",
			"top_speed": 74.0, "accel": 10.8, "accel_curve": 1.4, "grip": 24.2,
			"drift_grip": 0.86, "drift_angle": 26.0, "yaw_response": 12.8,
			"wheelbase": 2.54, "mass": 1100.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 5, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.3,
			"liveries": [
				[Color("eab620"), Color("1b1d22"), Color("1b1d22"), Color("f4f1ea")],
				[Color("50545c"), Color("e85020"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("f2efe8"), Color("1c7c54"), Color("1c7c54"), Color("f4f1ea")],
				[Color("224b8f"), Color("f2efe8"), Color("f2efe8"), Color("1a1a1a")],
			],
		},
		{
			"id": "sizzle", "name": "Sizzle", "model": "sizzle",
			"blurb": "Boxy three-door hot hatch. Light, nimble and eager on narrow roads.",
			"top_speed": 69.0, "accel": 9.8, "accel_curve": 1.4, "grip": 23.2,
			"drift_grip": 0.85, "drift_angle": 26.0, "yaw_response": 12.5,
			"wheelbase": 2.47, "mass": 900.0, "gears": 5,
			"stat_speed": 1, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.1,
			"liveries": [
				[Color("eceae2"), Color("d42424"), Color("1c1e24"), Color("f4f1ea")],
				[Color("cf2626"), Color("f0c028"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("22242a"), Color("d82828"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8bec6"), Color("d42424"), Color("1c1e24"), Color("f4f1ea")],
			],
		},
		{
			"id": "cuneo", "name": "Cuneo", "model": "cuneo",
			"blurb": "Short-wheelbase mid-engine wedge. Pivots on a dime and loves to slide.",
			"top_speed": 71.0, "accel": 10.8, "accel_curve": 1.35, "grip": 24.0,
			"drift_grip": 0.86, "drift_angle": 28.0, "yaw_response": 13.5,
			"wheelbase": 2.18, "mass": 980.0, "gears": 5,
			"stat_speed": 2, "stat_accel": 5, "stat_grip": 4, "stat_drift": 5,
			"engine_kind": "v6", "engine_pitch": 1.3,
			"liveries": [
				[Color("e6561e"), Color("1e2026"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("f0c420"), Color("1d3566"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2046a8"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("f2efe6"), Color("d83228"), Color("1e2026"), Color("f4f1ea")],
			],
		},
		{
			"id": "rime", "name": "Rime", "model": "rime",
			"blurb": "Boxy four-door rally saloon. Planted at speed and fearless on loose gravel.",
			"top_speed": 75.0, "accel": 10.8, "accel_curve": 1.4, "grip": 24.5,
			"drift_grip": 0.86, "drift_angle": 26.0, "yaw_response": 12.5,
			"wheelbase": 2.52, "mass": 1230.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 5, "stat_grip": 5, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.0,
			"liveries": [
				[Color("1b46a8"), Color("f2c828"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("f0eee6"), Color("c82228"), Color("c82228"), Color("f4f1ea")],
				[Color("464c56"), Color("eab424"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1b5c3a"), Color("f2ece0"), Color("f2ece0"), Color("1a1a1a")],
			],
		},
		{
			"id": "mobula", "name": "Mobula", "model": "mobula",
			"blurb": "Long-nosed rear-drive fastback. Loose at the tail and happy to hold a slide.",
			"top_speed": 73.0, "accel": 10.0, "accel_curve": 1.45, "grip": 23.5,
			"drift_grip": 0.85, "drift_angle": 25.0, "yaw_response": 11.5,
			"wheelbase": 2.44, "mass": 1100.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.2,
			"liveries": [
				[Color("c8ced6"), Color("d82c24"), Color("1e2026"), Color("f4f1ea")],
				[Color("1e7a48"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("f2efe8"), Color("22242a"), Color("22242a"), Color("f4f1ea")],
				[Color("7e2234"), Color("f0e6cc"), Color("f0e6cc"), Color("1a1a1a")],
			],
		},
	]
