extends RefCounted
## Sports and racing cars of the 1950s and 1960s.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"krait": {
			"rings": [
				[-2.20, 0.62, 0.20, 0.72, 0.30, 0.70, 0.38, 0.62, 0.40, 0.42],
				[-1.85, 0.78, 0.19, 0.86, 0.32, 0.84, 0.46, 0.74, 0.50, 0.53],
				[-1.05, 0.82, 0.18, 0.88, 0.36, 0.86, 0.56, 0.76, 0.62, 0.66],
				[-0.72, 0.82, 0.18, 0.88, 0.38, 0.86, 0.60, 0.76, 0.66, 0.69],
				[-0.22, 0.82, 0.18, 0.88, 0.40, 0.86, 0.62, 0.60, 1.02, 1.06],
				[0.38, 0.83, 0.18, 0.88, 0.42, 0.86, 0.64, 0.60, 1.00, 1.04],
				[0.62, 0.83, 0.18, 0.88, 0.43, 0.86, 0.66, 0.72, 0.84, 0.86],
				[1.50, 0.84, 0.20, 0.88, 0.46, 0.86, 0.66, 0.74, 0.74, 0.76],
				[2.16, 0.74, 0.26, 0.82, 0.46, 0.80, 0.62, 0.70, 0.68, 0.70],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "engine", "deck"],
			"wheels": [[-1.20, 0.74], [1.30, 0.76]],
			"wheel_r": 0.31, "wheel_w": 0.22, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"tail": "quad",
			"extra": _krait_extra,
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.56, "y": 0.30, "r": 0.07, "depth": 0.03, "rim": "body"},
				{"t": "grille", "style": "oval", "w": 0.30, "y0": 0.24, "y1": 0.32},
				{"t": "side_intake", "z0": 0.55, "z1": 0.95, "y0": 0.30, "y1": 0.44},
				{"t": "louvers", "z0": 0.72, "z1": 1.42, "n": 6, "inset": 0.08},
				{"t": "rear_grille", "w": 0.60, "y0": 0.42, "y1": 0.58, "n": 3},
				{"t": "mirrors", "z": -0.55, "y": 0.68, "x": 0.90},
				{"t": "exhaust", "style": "quad", "x": 0.40, "y": 0.30, "r": 0.04},
			],
		},
		"peregrine": {
			"rings": [
				[-2.02, 0.66, 0.17, 0.76, 0.26, 0.74, 0.33, 0.66, 0.35, 0.37],
				[-1.70, 0.80, 0.16, 0.87, 0.28, 0.85, 0.40, 0.76, 0.44, 0.47],
				[-1.00, 0.83, 0.15, 0.89, 0.32, 0.87, 0.50, 0.78, 0.56, 0.60],
				[-0.58, 0.83, 0.15, 0.89, 0.34, 0.87, 0.54, 0.78, 0.60, 0.63],
				[-0.10, 0.83, 0.15, 0.89, 0.36, 0.86, 0.56, 0.60, 0.98, 1.03],
				[0.42, 0.83, 0.15, 0.89, 0.38, 0.86, 0.58, 0.60, 0.97, 1.01],
				[0.66, 0.84, 0.15, 0.89, 0.40, 0.87, 0.62, 0.74, 0.78, 0.80],
				[1.52, 0.85, 0.17, 0.89, 0.44, 0.87, 0.64, 0.78, 0.72, 0.74],
				[2.04, 0.78, 0.24, 0.85, 0.44, 0.83, 0.60, 0.76, 0.66, 0.68],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "engine", "deck"],
			"wheels": [[-1.18, 0.74], [1.23, 0.76]],
			"wheel_r": 0.30, "wheel_w": 0.24, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("b8bcc4"),
			"tail": "quad",
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.52, "y": 0.28, "r": 0.065, "depth": 0.02, "rim": "body"},
				{"t": "grille", "style": "slot", "w": 0.30, "y0": 0.19, "y1": 0.24},
				{"t": "naca", "z": -1.88, "x": 0.28, "w": 0.20, "l": 0.30},
				{"t": "naca", "z": -1.88, "x": -0.28, "w": 0.20, "l": 0.30},
				{"t": "side_intake", "z0": 0.48, "z1": 0.92, "y0": 0.34, "y1": 0.52, "taper": 0.5},
				{"t": "louvers", "z0": 0.74, "z1": 1.40, "n": 6, "inset": 0.08},
				{"t": "mirrors", "z": -0.45, "y": 0.62, "x": 0.90},
				{"t": "exhaust", "style": "center", "y": 0.50},
			],
		},
		"razorbill": {
			"rings": [
				[-2.10, 0.74, 0.15, 0.84, 0.24, 0.82, 0.30, 0.74, 0.32, 0.34],
				[-1.75, 0.90, 0.14, 0.97, 0.26, 0.95, 0.36, 0.86, 0.40, 0.43],
				[-1.00, 0.94, 0.13, 0.99, 0.30, 0.97, 0.44, 0.88, 0.50, 0.54],
				[-0.62, 0.94, 0.13, 0.99, 0.32, 0.97, 0.48, 0.88, 0.54, 0.57],
				[-0.18, 0.94, 0.13, 0.99, 0.34, 0.96, 0.50, 0.66, 0.90, 0.94],
				[0.30, 0.94, 0.13, 0.99, 0.36, 0.96, 0.52, 0.66, 0.89, 0.93],
				[0.55, 0.95, 0.13, 0.99, 0.38, 0.97, 0.56, 0.84, 0.74, 0.76],
				[1.45, 0.96, 0.15, 0.99, 0.42, 0.97, 0.60, 0.88, 0.68, 0.70],
				[2.02, 0.90, 0.22, 0.96, 0.42, 0.94, 0.58, 0.86, 0.64, 0.66],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "engine", "deck"],
			"wheels": [[-1.10, 0.80], [1.20, 0.82]],
			"wheel_r": 0.30, "wheel_w": 0.26, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("b8bcc4"),
			"tail": "rect",
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.60, "y": 0.27, "r": 0.06, "depth": 0.02, "rim": "body"},
				{"t": "grille", "style": "slot", "w": 0.22, "y0": 0.17, "y1": 0.22},
				{"t": "hood_vents", "z0": -1.55, "z1": -1.20, "x": 0.62, "w": 0.20, "n": 3},
				{"t": "hood_vents", "z0": -1.55, "z1": -1.20, "x": -0.62, "w": 0.20, "n": 3},
				{"t": "side_intake", "z0": 0.45, "z1": 0.85, "y0": 0.30, "y1": 0.48, "taper": 0.5},
				{"t": "wing", "style": "box", "z": 1.90, "y": 1.20, "half": 0.86, "chord": 0.34, "plate": 0.34, "color": "body"},
				{"t": "exhaust", "style": "center", "y": 0.50},
			],
		},
		"vesper": {
			"rings": [
				[-2.22, 0.56, 0.24, 0.66, 0.38, 0.64, 0.50, 0.56, 0.52, 0.55],
				[-1.90, 0.72, 0.22, 0.80, 0.40, 0.78, 0.58, 0.68, 0.62, 0.66],
				[-1.10, 0.76, 0.20, 0.82, 0.44, 0.80, 0.68, 0.70, 0.74, 0.80],
				[-0.35, 0.76, 0.20, 0.82, 0.46, 0.80, 0.72, 0.70, 0.78, 0.83],
				[0.12, 0.76, 0.20, 0.82, 0.46, 0.79, 0.74, 0.56, 1.18, 1.22],
				[0.62, 0.76, 0.20, 0.82, 0.48, 0.79, 0.75, 0.55, 1.16, 1.20],
				[1.55, 0.74, 0.22, 0.80, 0.50, 0.78, 0.74, 0.62, 0.84, 0.88],
				[2.13, 0.66, 0.28, 0.74, 0.48, 0.72, 0.68, 0.60, 0.74, 0.77],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.30, 0.69], [1.10, 0.70]],
			"wheel_r": 0.32, "wheel_w": 0.19, "wheel_style": "wire", "wheel_spokes": 12,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"number": "hood",
			"tail": "quad",
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.50, "y": 0.45, "r": 0.075, "depth": 0.03, "rim": "body"},
				{"t": "grille", "style": "oval", "w": 0.30, "y0": 0.30, "y1": 0.42},
				{"t": "hood_scoop", "z": -1.55, "l": 0.90, "w": 0.46, "h": 0.05, "opening": false},
				{"t": "side_intake", "z0": -0.72, "z1": -0.48, "y0": 0.36, "y1": 0.54},
				{"t": "wing", "style": "ducktail", "z": 2.10, "l": 0.30, "h": 0.07, "color": "body"},
				{"t": "mirrors", "z": -0.25, "y": 0.78, "x": 0.84},
				{"t": "exhaust", "style": "quad", "x": 0.30, "y": 0.30, "r": 0.035},
			],
		},
		"sailfish": {
			"rings": [
				[-2.10, 0.44, 0.22, 0.54, 0.34, 0.52, 0.44, 0.44, 0.46, 0.48],
				[-1.80, 0.62, 0.20, 0.72, 0.36, 0.70, 0.52, 0.58, 0.56, 0.60],
				[-1.00, 0.74, 0.18, 0.82, 0.40, 0.80, 0.62, 0.66, 0.68, 0.74],
				[0.05, 0.76, 0.18, 0.83, 0.42, 0.81, 0.66, 0.68, 0.72, 0.76],
				[0.75, 0.76, 0.18, 0.83, 0.44, 0.81, 0.68, 0.68, 0.74, 0.78],
				[1.30, 0.72, 0.20, 0.80, 0.46, 0.78, 0.68, 0.56, 0.76, 0.80],
				[1.85, 0.56, 0.26, 0.66, 0.46, 0.64, 0.62, 0.44, 0.68, 0.72],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "deck", "deck"],
			"wheels": [[-1.25, 0.68], [1.05, 0.68]],
			"wheel_r": 0.33, "wheel_w": 0.18, "wheel_style": "wire", "wheel_spokes": 12,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"number": "hood",
			"tail": "rect",
			"extra": _sailfish_extra,
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.44, "y": 0.41, "r": 0.065, "depth": 0.05, "rim": "body"},
				{"t": "grille", "style": "oval", "w": 0.22, "y0": 0.28, "y1": 0.38},
				{"t": "cockpit", "style": "race", "screen": 0.20, "rake": 0.20},
				{"t": "side_pipes", "z0": -0.95, "z1": 0.25, "y": 0.24, "r": 0.045},
			],
		},
		"taipan": {
			"rings": [
				[-1.90, 0.52, 0.24, 0.62, 0.38, 0.60, 0.50, 0.52, 0.52, 0.55],
				[-1.60, 0.72, 0.22, 0.80, 0.40, 0.78, 0.58, 0.68, 0.62, 0.66],
				[-0.95, 0.78, 0.20, 0.86, 0.44, 0.84, 0.66, 0.72, 0.72, 0.77],
				[-0.15, 0.78, 0.20, 0.86, 0.46, 0.84, 0.70, 0.74, 0.76, 0.80],
				[0.70, 0.78, 0.20, 0.86, 0.48, 0.84, 0.72, 0.74, 0.78, 0.82],
				[1.50, 0.76, 0.22, 0.84, 0.50, 0.82, 0.72, 0.70, 0.76, 0.80],
				[2.06, 0.64, 0.30, 0.74, 0.50, 0.72, 0.66, 0.62, 0.70, 0.73],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "deck", "deck"],
			"wheels": [[-1.12, 0.74], [1.17, 0.76]],
			"wheel_r": 0.34, "wheel_w": 0.28, "wheel_style": "slot", "wheel_spokes": 5,
			"wheel_color": Color("b8bcc4"),
			"bare": true,
			"tail": "quad",
			"extra": _taipan_extra,
			"parts": [
				{"t": "arches", "lip": 0.10, "out": 0.06},
				{"t": "lamps", "style": "round", "x": 0.50, "y": 0.43, "r": 0.075, "depth": 0.03},
				{"t": "grille", "style": "oval", "w": 0.30, "y0": 0.28, "y1": 0.46},
				{"t": "hood_scoop", "z": -0.95, "l": 0.60, "w": 0.42, "h": 0.09},
				{"t": "cockpit", "style": "race", "screen": 0.20, "rake": 0.20},
				{"t": "side_pipes", "z0": -0.85, "z1": 0.85, "y": 0.22, "r": 0.055},
				{"t": "mirrors", "z": -0.05, "y": 0.80, "x": 0.90},
				{"t": "rear_grille", "w": 0.50, "y0": 0.52, "y1": 0.64},
			],
		},
		"yamabuki": {
			"rings": [
				[-2.14, 0.56, 0.24, 0.66, 0.38, 0.64, 0.50, 0.56, 0.52, 0.55],
				[-1.85, 0.70, 0.22, 0.78, 0.40, 0.76, 0.58, 0.66, 0.62, 0.66],
				[-1.05, 0.74, 0.20, 0.80, 0.44, 0.78, 0.66, 0.68, 0.72, 0.78],
				[-0.20, 0.74, 0.20, 0.80, 0.46, 0.78, 0.70, 0.68, 0.76, 0.81],
				[0.25, 0.74, 0.20, 0.80, 0.46, 0.77, 0.72, 0.54, 1.12, 1.16],
				[0.75, 0.74, 0.20, 0.80, 0.48, 0.77, 0.73, 0.53, 1.10, 1.14],
				[1.55, 0.72, 0.22, 0.78, 0.50, 0.76, 0.72, 0.60, 0.80, 0.84],
				[2.03, 0.62, 0.28, 0.72, 0.48, 0.70, 0.66, 0.58, 0.72, 0.75],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.25, 0.67], [1.08, 0.67]],
			"wheel_r": 0.31, "wheel_w": 0.19, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"tail": "round",
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.015},
				{"t": "lamps", "style": "popup", "x": 0.48, "z": -1.80, "w": 0.22, "l": 0.26, "h": 0.09},
				{"t": "lamps", "style": "round", "x": 0.28, "y": 0.40, "r": 0.06, "depth": 0.02, "rim": "body"},
				{"t": "grille", "style": "slot", "w": 0.26, "y0": 0.28, "y1": 0.35},
				{"t": "hood_vents", "z0": -0.62, "z1": -0.32, "x": 0.0, "w": 0.50, "n": 3},
				{"t": "side_intake", "z0": -0.62, "z1": -0.42, "y0": 0.38, "y1": 0.52},
				{"t": "mirrors", "z": -0.10, "y": 0.76, "x": 0.82},
				{"t": "exhaust", "style": "center", "y": 0.32},
			],
		},
		"hobby": {
			"rings": [
				[-1.86, 0.30, 0.34, 0.34, 0.50, 0.32, 0.74, 0.26, 0.80, 0.82],
				[-1.55, 0.34, 0.30, 0.40, 0.48, 0.38, 0.74, 0.30, 0.80, 0.83],
				[-0.70, 0.42, 0.28, 0.50, 0.46, 0.48, 0.72, 0.40, 0.78, 0.82],
				[-0.25, 0.52, 0.26, 0.58, 0.46, 0.56, 0.72, 0.50, 0.76, 0.79],
				[0.55, 0.54, 0.26, 0.60, 0.46, 0.58, 0.72, 0.52, 0.76, 0.79],
				[1.20, 0.46, 0.28, 0.52, 0.48, 0.50, 0.70, 0.42, 0.74, 0.77],
				[1.81, 0.34, 0.34, 0.40, 0.50, 0.38, 0.66, 0.28, 0.70, 0.73],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "deck", "deck"],
			"wheels": [[-1.18, 0.60], [1.26, 0.60]],
			"wheel_r": 0.35, "wheel_w": 0.16, "wheel_style": "wire", "wheel_spokes": 12,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"number": "hood",
			"tail": "round",
			"extra": _hobby_extra,
			"parts": [
				{"t": "arches", "lip": 0.05, "out": 0.02},
				{"t": "fender_tubes", "x": 0.56, "w": 0.24, "h": 0.10, "z0": -1.74, "z1": -0.80, "r": 0.09},
				{"t": "grille", "style": "slats", "w": 0.22, "y0": 0.38, "y1": 0.78, "slats": 6},
				{"t": "cockpit", "style": "touring", "screen": 0.22, "rake": 0.10, "seat_z": 0.20},
				{"t": "side_pipes", "z0": -0.60, "z1": 0.90, "y": 0.30, "r": 0.04},
			],
		},
		"lacewing": {
			"rings": [
				[-1.98, 0.46, 0.22, 0.54, 0.34, 0.52, 0.42, 0.44, 0.44, 0.46],
				[-1.68, 0.60, 0.20, 0.68, 0.36, 0.66, 0.50, 0.56, 0.54, 0.58],
				[-1.00, 0.66, 0.19, 0.73, 0.40, 0.71, 0.58, 0.60, 0.64, 0.69],
				[-0.55, 0.67, 0.19, 0.74, 0.42, 0.72, 0.62, 0.62, 0.68, 0.72],
				[-0.10, 0.67, 0.19, 0.74, 0.44, 0.72, 0.64, 0.50, 1.14, 1.18],
				[0.40, 0.67, 0.19, 0.74, 0.46, 0.72, 0.66, 0.50, 1.12, 1.16],
				[1.25, 0.68, 0.20, 0.74, 0.48, 0.72, 0.66, 0.60, 0.76, 0.80],
				[1.92, 0.60, 0.26, 0.68, 0.48, 0.66, 0.62, 0.56, 0.68, 0.71],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.14, 0.62], [1.26, 0.62]],
			"wheel_r": 0.30, "wheel_w": 0.17, "wheel_style": "steel",
			"wheel_color": Color("c8ccd2"),
			"stripe_w": 0.0,
			"tail": "rect",
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.44, "y": 0.37, "r": 0.065, "depth": 0.03},
				{"t": "grille", "style": "slot", "w": 0.22, "y0": 0.26, "y1": 0.32},
				{"t": "side_intake", "z0": 0.50, "z1": 0.86, "y0": 0.36, "y1": 0.52},
				{"t": "rear_grille", "w": 0.50, "y0": 0.42, "y1": 0.58, "n": 3},
				{"t": "mirrors", "z": -0.42, "y": 0.70, "x": 0.76},
				{"t": "exhaust", "style": "center", "y": 0.32},
			],
		},
	}


static func _krait_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	# Two thin shades over each lamp, on the face of the nose.
	var z := float(m.rings[0][0]) - 0.02
	var dark: Color = c.dark
	for side: float in [-1.0, 1.0]:
		for i in 2:
			var y := 0.375 + float(i) * 0.02
			mb.quad(Vector3(side * 0.47, y, z), Vector3(side * 0.65, y, z), Vector3(side * 0.65, y + 0.012, z), Vector3(side * 0.47, y + 0.012, z), dark)


static func _sailfish_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	# The headrest fairing behind the cockpit.
	mb.hexahedron([
		Vector3(-0.17, 0.72, 0.68), Vector3(0.17, 0.72, 0.68), Vector3(0.15, 0.72, 1.10), Vector3(-0.15, 0.72, 1.10),
		Vector3(-0.11, 1.10, 0.76), Vector3(0.11, 1.10, 0.76), Vector3(0.09, 1.08, 1.10), Vector3(-0.09, 1.08, 1.10),
	], body, body.lightened(0.1), true)
	# The fin it runs into.
	mb.hexahedron([
		Vector3(-0.025, 0.74, 1.05), Vector3(0.025, 0.74, 1.05), Vector3(0.025, 0.68, 1.86), Vector3(-0.025, 0.68, 1.86),
		Vector3(-0.025, 1.08, 1.05), Vector3(0.025, 1.08, 1.05), Vector3(0.025, 1.03, 1.84), Vector3(-0.025, 1.03, 1.84),
	], body, body.lightened(0.1), true)


static func _taipan_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	# A roll hoop behind the seats.
	var col: Color = c.body
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.52, 0.96, 0.74), Vector3(0.07, 0.40, 0.10), col, col.lightened(0.1), false)
	mb.box(Vector3(0.0, 1.14, 0.74), Vector3(1.11, 0.07, 0.10), col, col.lightened(0.12), false)


static func _hobby_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	# Running boards between the wings.
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.60, 0.275, 0.0), Vector3(0.26, 0.05, 1.70), body, body.lightened(0.1), false)
	# The spare wheel on the tail.
	CarModel._octagon(mb, Vector3(0.0, 0.56, 1.84), 0.30, Color("26262a"))
	CarModel._octagon(mb, Vector3(0.0, 0.56, 1.85), 0.17, c.chrome)


static func specs() -> Array:
	return [
		{
			"id": "krait", "name": "Krait", "model": "krait",
			"blurb": "Low mid-engine twelve. The original supercar: tiny nose, wide hips, louvred tail.",
			"top_speed": 79.5, "accel": 10.8, "accel_curve": 1.75, "grip": 21.6,
			"drift_grip": 0.80, "drift_angle": 25.0, "drift_carry": 0.6, "yaw_response": 11.0,
			"wheelbase": 2.50, "mass": 1290.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 4, "stat_grip": 3, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 0.8,
			"liveries": [
				[Color("e2661a"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2f7d4f"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8242a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a5fa0"), Color("f2c230"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "peregrine", "name": "Peregrine", "model": "peregrine",
			"blurb": "Forty inches of mid-engine prototype. Lowest car in the game, and it flies.",
			"top_speed": 86.5, "accel": 11.4, "accel_curve": 1.7, "grip": 23.4,
			"drift_grip": 0.82, "drift_angle": 24.0, "yaw_response": 12.5,
			"wheelbase": 2.41, "mass": 950.0, "gears": 5,
			"stat_speed": 5, "stat_accel": 5, "stat_grip": 4, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.85,
			"liveries": [
				[Color("1f4f9a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8242a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
				[Color("1c1e24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
			],
		},
		{
			"id": "razorbill", "name": "Razorbill", "model": "razorbill",
			"blurb": "Flat-twelve prototype with a tall wing. Widest, lowest and fastest of them all.",
			"top_speed": 88.0, "accel": 11.6, "accel_curve": 1.65, "grip": 24.0,
			"drift_grip": 0.83, "drift_angle": 23.0, "yaw_response": 13.0,
			"wheelbase": 2.30, "mass": 820.0, "gears": 5,
			"stat_speed": 5, "stat_accel": 5, "stat_grip": 5, "stat_drift": 3,
			"engine_kind": "flat6", "engine_pitch": 0.85,
			"liveries": [
				[Color("e8e4d8"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
				[Color("1c1e24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("2a6fb0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("d8a020"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "vesper", "name": "Vesper", "model": "vesper",
			"blurb": "Long-nose twelve built for the track. Sharp, light and always on the throttle.",
			"top_speed": 80.0, "accel": 11.0, "accel_curve": 1.8, "grip": 23.0,
			"drift_grip": 0.81, "drift_angle": 26.0, "yaw_response": 11.8,
			"wheelbase": 2.40, "mass": 950.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 4, "stat_grip": 4, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 0.85,
			"liveries": [
				[Color("b8242a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e0b020"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
			],
		},
		{
			"id": "sailfish", "name": "Sailfish", "model": "sailfish",
			"blurb": "Long-nose racer with a fin behind the driver. Fast, frail and glorious sideways.",
			"top_speed": 77.5, "accel": 10.8, "accel_curve": 1.8, "grip": 23.2,
			"drift_grip": 0.82, "drift_angle": 27.0, "yaw_response": 12.0,
			"wheelbase": 2.30, "mass": 875.0, "gears": 4,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "v6", "engine_pitch": 0.95,
			"liveries": [
				[Color("1f5a4a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8242a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
				[Color("2a5fa0"), Color("f2c230"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "taipan", "name": "Taipan", "model": "taipan",
			"blurb": "Open roadster with a huge V8. Short, wide, loud, and it slides all day.",
			"top_speed": 78.0, "accel": 11.6, "accel_curve": 1.7, "grip": 21.4,
			"drift_grip": 0.78, "drift_angle": 30.0, "drift_carry": 0.72, "yaw_response": 10.6,
			"wheelbase": 2.29, "mass": 1070.0, "gears": 4,
			"stat_speed": 4, "stat_accel": 5, "stat_grip": 2, "stat_drift": 5,
			"engine_kind": "v8", "engine_pitch": 0.68,
			"liveries": [
				[Color("1f4f9a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8242a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
				[Color("1c1e24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
			],
		},
		{
			"id": "yamabuki", "name": "Yamabuki", "model": "yamabuki",
			"blurb": "Long-bonnet fastback with a revvy six. Poised, precise and quick in the bends.",
			"top_speed": 73.0, "accel": 10.2, "accel_curve": 1.6, "grip": 22.4,
			"drift_grip": 0.82, "drift_angle": 26.0, "yaw_response": 11.6,
			"wheelbase": 2.33, "mass": 1120.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 3, "stat_grip": 3, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 1.05,
			"liveries": [
				[Color("e0b020"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8242a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "hobby", "name": "Hobby", "model": "hobby",
			"blurb": "A roadster in the 1930s style. Slow, light and happy to be thrown about.",
			"top_speed": 66.0, "accel": 9.8, "accel_curve": 1.5, "grip": 22.8,
			"drift_grip": 0.84, "drift_angle": 28.0, "yaw_response": 12.6,
			"wheelbase": 2.44, "mass": 840.0, "gears": 4,
			"stat_speed": 1, "stat_accel": 3, "stat_grip": 3, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.1,
			"liveries": [
				[Color("1f4a36"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("8a1f24"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("1f4a36"), Color("1f4a36"), Color("f4f1ea")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "lacewing", "name": "Lacewing", "model": "lacewing",
			"blurb": "Tiny mid-engine coupe with a glass tail. Featherweight and always busy.",
			"top_speed": 72.0, "accel": 10.4, "accel_curve": 1.55, "grip": 23.6,
			"drift_grip": 0.84, "drift_angle": 27.0, "yaw_response": 13.0,
			"wheelbase": 2.40, "mass": 660.0, "gears": 4,
			"stat_speed": 2, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.15,
			"liveries": [
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("2a5fa0"), Color("2a5fa0"), Color("f4f1ea")],
				[Color("b8242a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("d8a020"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
