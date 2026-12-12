extends RefCounted
## Classic single-seat racing cars of the 1950s to the 1980s.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"needlefish": {
			"rings": [
				[-2.00, 0.11, 0.20, 0.15, 0.30, 0.17, 0.38, 0.13, 0.42, 0.46],
				[-1.55, 0.20, 0.16, 0.25, 0.32, 0.24, 0.44, 0.20, 0.50, 0.56],
				[-0.75, 0.26, 0.15, 0.31, 0.34, 0.30, 0.50, 0.25, 0.58, 0.66],
				[-0.30, 0.27, 0.15, 0.32, 0.34, 0.31, 0.50, 0.26, 0.56, 0.62],
				[0.10, 0.27, 0.15, 0.32, 0.34, 0.31, 0.50, 0.28, 0.58, 0.52],
				[1.20, 0.28, 0.15, 0.33, 0.32, 0.32, 0.48, 0.24, 0.62, 0.78],
				[1.65, 0.22, 0.18, 0.27, 0.30, 0.26, 0.42, 0.16, 0.54, 0.64],
				[2.00, 0.12, 0.24, 0.16, 0.34, 0.15, 0.40, 0.10, 0.44, 0.52],
			],
			"sections": ["nose", "hood", "hood", "hood", "cockpit", "engine", "deck"],
			"wheels": [[-1.15, 0.66], [1.15, 0.68]],
			"wheel_r": 0.33, "wheel_w": 0.18, "wheel_style": "wire", "wheel_spokes": 12,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"number": "hood",
			"bare": true,
			"tail": "bar",
			"extra": _needlefish_extra,
			"parts": [
				{"t": "lamps", "style": "round", "x": 0.10, "y": 0.355, "r": 0.045, "depth": 0.03, "rim": "body"},
				{"t": "grille", "style": "oval", "w": 0.13, "y0": 0.22, "y1": 0.34},
				{"t": "cockpit", "style": "single", "screen": 0.14, "rake": 0.16},
				{"t": "arms"},
				{"t": "side_pipes", "z0": -0.95, "z1": 0.65, "y": 0.22, "r": 0.045},
			],
		},
		"teardrop": {
			"rings": [
				[-2.10, 0.16, 0.22, 0.24, 0.34, 0.26, 0.42, 0.18, 0.46, 0.52],
				[-1.175, 0.66, 0.16, 0.72, 0.36, 0.70, 0.50, 0.50, 0.58, 0.68],
				[-0.60, 0.58, 0.15, 0.66, 0.34, 0.64, 0.48, 0.44, 0.60, 0.70],
				[0.00, 0.54, 0.15, 0.60, 0.32, 0.58, 0.46, 0.34, 0.62, 0.68],
				[0.40, 0.52, 0.15, 0.58, 0.32, 0.56, 0.46, 0.30, 0.88, 0.94],
				[0.95, 0.54, 0.15, 0.60, 0.34, 0.58, 0.48, 0.36, 0.64, 0.70],
				[1.175, 0.62, 0.16, 0.70, 0.36, 0.68, 0.50, 0.46, 0.56, 0.66],
				[1.75, 0.42, 0.20, 0.50, 0.30, 0.48, 0.42, 0.28, 0.52, 0.60],
				[2.10, 0.16, 0.26, 0.24, 0.34, 0.22, 0.38, 0.14, 0.42, 0.48],
			],
			"sections": ["nose", "hood", "hood", "windshield", "rear_window", "engine", "deck", "deck"],
			"wheels": [[-1.175, 0.70], [1.175, 0.70]],
			"wheel_r": 0.32, "wheel_w": 0.16, "wheel_style": "disc",
			"wheel_color": Color("c8ccd2"),
			"number": "hood",
			"tail": "bar",
			"extra": _teardrop_extra,
			"parts": [
				{"t": "lamps", "style": "round", "x": 0.16, "y": 0.36, "r": 0.05, "depth": 0.03, "rim": "body"},
				{"t": "grille", "style": "oval", "w": 0.18, "y0": 0.18, "y1": 0.30},
				{"t": "skirt", "axle": 0, "y": 0.16, "round": 0.04, "top": 0.52, "z0": -1.79, "z1": -0.56, "n": 5},
				{"t": "skirt", "axle": 1, "y": 0.16, "round": 0.04, "top": 0.52, "z0": 0.56, "z1": 1.79, "n": 5},
				{"t": "exhaust", "style": "dual", "x": 0.16, "y": 0.26, "r": 0.04},
			],
		},
		"sardine": {
			"rings": [
				[-1.78, 0.09, 0.18, 0.13, 0.26, 0.14, 0.32, 0.11, 0.36, 0.40],
				[-1.35, 0.15, 0.16, 0.20, 0.28, 0.19, 0.36, 0.15, 0.40, 0.46],
				[-0.60, 0.19, 0.15, 0.24, 0.28, 0.23, 0.38, 0.18, 0.44, 0.50],
				[-0.10, 0.20, 0.15, 0.25, 0.28, 0.24, 0.38, 0.24, 0.44, 0.38],
				[1.05, 0.20, 0.15, 0.25, 0.28, 0.24, 0.38, 0.18, 0.50, 0.62],
				[1.50, 0.16, 0.18, 0.21, 0.28, 0.20, 0.36, 0.13, 0.44, 0.54],
				[1.78, 0.09, 0.22, 0.13, 0.30, 0.12, 0.34, 0.08, 0.38, 0.44],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "engine", "deck"],
			"wheels": [[-1.155, 0.70], [1.155, 0.72]],
			"wheel_r": 0.31, "wheel_w": 0.14, "wheel_style": "wire", "wheel_spokes": 12,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"number": "hood",
			"bare": true,
			"tail": "bar",
			"extra": _sardine_extra,
			"parts": [
				{"t": "grille", "style": "slot", "w": 0.09, "y0": 0.20, "y1": 0.28},
				{"t": "cockpit", "style": "single", "screen": 0.12, "rake": 0.14},
				{"t": "arms"},
				{"t": "exhaust", "style": "center", "y": 0.26, "r": 0.04},
			],
		},
		"lanner": {
			"rings": [
				[-2.00, 0.08, 0.14, 0.12, 0.22, 0.13, 0.28, 0.10, 0.32, 0.36],
				[-1.50, 0.13, 0.12, 0.18, 0.24, 0.17, 0.32, 0.14, 0.36, 0.42],
				[-0.70, 0.17, 0.12, 0.23, 0.26, 0.22, 0.36, 0.18, 0.42, 0.50],
				[-0.25, 0.18, 0.12, 0.24, 0.26, 0.23, 0.36, 0.26, 0.46, 0.40],
				[1.05, 0.18, 0.12, 0.24, 0.26, 0.23, 0.36, 0.16, 0.48, 0.60],
				[1.60, 0.15, 0.14, 0.20, 0.26, 0.19, 0.34, 0.12, 0.42, 0.52],
				[2.00, 0.09, 0.18, 0.13, 0.26, 0.12, 0.30, 0.08, 0.34, 0.42],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "engine", "deck"],
			"wheels": [[-1.205, 0.70], [1.205, 0.80]],
			"wheel_r": 0.33, "wheel_w": 0.24, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.14,
			"number": "hood",
			"bare": true,
			"tail": "bar",
			"extra": _lanner_extra,
			"parts": [
				{"t": "grille", "style": "slot", "w": 0.09, "y0": 0.14, "y1": 0.22},
				{"t": "cockpit", "style": "single", "screen": 0.14, "rake": 0.16},
				{"t": "arms"},
				{"t": "wing", "style": "gt", "z": 1.85, "y": 1.14, "half": 0.55, "post": 0.69, "color": "body"},
				{"t": "exhaust", "style": "dual", "x": 0.10, "y": 0.24, "r": 0.045},
			],
		},
		"chisel": {
			"rings": [
				[-2.10, 0.10, 0.10, 0.14, 0.18, 0.13, 0.24, 0.10, 0.28, 0.32],
				[-1.55, 0.16, 0.10, 0.21, 0.20, 0.20, 0.28, 0.15, 0.34, 0.40],
				[-0.85, 0.22, 0.10, 0.28, 0.22, 0.27, 0.32, 0.20, 0.40, 0.48],
				[-0.30, 0.24, 0.11, 0.30, 0.24, 0.29, 0.34, 0.28, 0.46, 0.40],
				[0.90, 0.28, 0.11, 0.34, 0.26, 0.32, 0.36, 0.22, 0.52, 0.64],
				[1.35, 0.44, 0.12, 0.52, 0.28, 0.50, 0.40, 0.16, 0.54, 0.68],
				[1.75, 0.40, 0.13, 0.46, 0.28, 0.44, 0.38, 0.14, 0.46, 0.60],
				[2.10, 0.28, 0.16, 0.34, 0.28, 0.32, 0.36, 0.12, 0.40, 0.52],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "engine", "engine", "deck"],
			"wheels": [[-1.27, 0.70], [1.27, 0.80]],
			"wheel_r": 0.33, "wheel_w": 0.26, "wheel_style": "disc",
			"wheel_color": Color("c8ccd2"),
			"stripe_w": 0.0,
			"number": "hood",
			"bare": true,
			"tail": "bar",
			"extra": _chisel_extra,
			"parts": [
				{"t": "grille", "style": "slot", "w": 0.07, "y0": 0.12, "y1": 0.18},
				{"t": "cockpit", "style": "single", "screen": 0.16, "rake": 0.18},
				{"t": "arms"},
				{"t": "side_intake", "z0": 1.05, "z1": 1.55, "y0": 0.18, "y1": 0.34},
				{"t": "wing", "style": "gt", "z": 1.95, "y": 0.98, "half": 0.60, "post": 0.45, "color": "body"},
				{"t": "exhaust", "style": "center", "y": 0.24, "r": 0.045},
			],
		},
		"hexapod": {
			"rings": [
				[-2.05, 0.09, 0.10, 0.13, 0.18, 0.12, 0.24, 0.09, 0.28, 0.32],
				[-1.50, 0.15, 0.10, 0.20, 0.20, 0.19, 0.28, 0.15, 0.34, 0.40],
				[-0.95, 0.21, 0.10, 0.27, 0.22, 0.26, 0.32, 0.20, 0.40, 0.48],
				[-0.35, 0.24, 0.10, 0.30, 0.24, 0.29, 0.34, 0.26, 0.44, 0.38],
				[0.95, 0.28, 0.11, 0.34, 0.26, 0.32, 0.36, 0.20, 0.50, 0.64],
				[1.40, 0.42, 0.12, 0.50, 0.28, 0.48, 0.40, 0.18, 0.54, 0.68],
				[1.80, 0.38, 0.13, 0.44, 0.28, 0.42, 0.38, 0.14, 0.46, 0.60],
				[2.05, 0.26, 0.16, 0.32, 0.28, 0.30, 0.36, 0.11, 0.40, 0.52],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "engine", "engine", "deck"],
			"wheels": [[-1.34, 0.64], [-0.69, 0.64], [1.43, 0.78]],
			"wheel_r": 0.30, "wheel_w": 0.22, "wheel_style": "disc",
			"wheel_color": Color("c8ccd2"),
			"stripe_w": 0.16,
			"number": "hood",
			"bare": true,
			"tail": "bar",
			"extra": _hexapod_extra,
			"parts": [
				{"t": "grille", "style": "slot", "w": 0.07, "y0": 0.12, "y1": 0.18},
				{"t": "cockpit", "style": "single", "screen": 0.14, "rake": 0.16},
				{"t": "arms"},
				{"t": "side_intake", "z0": 1.10, "z1": 1.55, "y0": 0.20, "y1": 0.36},
				{"t": "wing", "style": "gt", "z": 1.90, "y": 0.96, "half": 0.58, "post": 0.44, "color": "body"},
				{"t": "exhaust", "style": "center", "y": 0.24, "r": 0.045},
			],
		},
		"maelstrom": {
			"rings": [
				[-2.30, 0.08, 0.10, 0.12, 0.16, 0.11, 0.22, 0.08, 0.26, 0.30],
				[-1.80, 0.14, 0.10, 0.19, 0.18, 0.18, 0.26, 0.13, 0.32, 0.38],
				[-1.20, 0.44, 0.12, 0.50, 0.24, 0.48, 0.32, 0.18, 0.40, 0.52],
				[-0.55, 0.44, 0.12, 0.52, 0.26, 0.50, 0.36, 0.24, 0.44, 0.38],
				[0.75, 0.46, 0.12, 0.54, 0.26, 0.52, 0.36, 0.18, 0.48, 0.66],
				[1.45, 0.50, 0.12, 0.54, 0.28, 0.52, 0.38, 0.16, 0.50, 0.66],
				[1.90, 0.42, 0.14, 0.48, 0.28, 0.46, 0.38, 0.14, 0.44, 0.58],
				[2.30, 0.28, 0.16, 0.36, 0.28, 0.34, 0.36, 0.12, 0.40, 0.52],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "engine", "engine", "deck"],
			"wheels": [[-1.36, 0.78], [1.36, 0.90]],
			"wheel_r": 0.33, "wheel_w": 0.26, "wheel_style": "disc",
			"wheel_color": Color("c8ccd2"),
			"stripe_w": 0.0,
			"number": "hood",
			"bare": true,
			"tail": "bar",
			"extra": _maelstrom_extra,
			"parts": [
				{"t": "grille", "style": "slot", "w": 0.06, "y0": 0.10, "y1": 0.16},
				{"t": "cockpit", "style": "single", "screen": 0.16, "rake": 0.18},
				{"t": "arms"},
				{"t": "side_intake", "z0": -1.00, "z1": -0.60, "y0": 0.16, "y1": 0.32},
				{"t": "wing", "style": "gt", "z": 2.10, "y": 0.88, "half": 0.72, "post": 0.36, "color": "body"},
				{"t": "exhaust", "style": "center", "y": 0.22, "r": 0.05},
			],
		},
		"ramjet": {
			"rings": [
				[-2.20, 0.09, 0.09, 0.13, 0.15, 0.12, 0.20, 0.09, 0.24, 0.28],
				[-1.70, 0.15, 0.09, 0.20, 0.17, 0.19, 0.24, 0.14, 0.30, 0.36],
				[-1.15, 0.34, 0.10, 0.42, 0.20, 0.40, 0.30, 0.17, 0.38, 0.50],
				[-0.45, 0.46, 0.10, 0.54, 0.24, 0.52, 0.34, 0.26, 0.44, 0.38],
				[0.85, 0.48, 0.10, 0.56, 0.24, 0.54, 0.36, 0.20, 0.48, 0.64],
				[1.55, 0.50, 0.11, 0.58, 0.26, 0.56, 0.38, 0.16, 0.50, 0.66],
				[1.95, 0.42, 0.13, 0.50, 0.26, 0.48, 0.36, 0.14, 0.44, 0.58],
				[2.20, 0.30, 0.15, 0.38, 0.26, 0.36, 0.36, 0.12, 0.40, 0.52],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "engine", "engine", "deck"],
			"wheels": [[-1.44, 0.80], [1.44, 0.92]],
			"wheel_r": 0.33, "wheel_w": 0.28, "wheel_style": "disc",
			"wheel_color": Color("c8ccd2"),
			"stripe_w": 0.12,
			"number": "hood",
			"bare": true,
			"tail": "bar",
			"extra": _ramjet_extra,
			"parts": [
				{"t": "grille", "style": "slot", "w": 0.06, "y0": 0.10, "y1": 0.16},
				{"t": "cockpit", "style": "single", "screen": 0.14, "rake": 0.16},
				{"t": "arms"},
				{"t": "side_intake", "z0": -0.90, "z1": -0.40, "y0": 0.16, "y1": 0.34},
				{"t": "wing", "style": "gt", "z": 2.05, "y": 0.86, "half": 0.74, "post": 0.34, "color": "body"},
				{"t": "exhaust", "style": "center", "y": 0.22, "r": 0.05},
			],
		},
	}


## The tail fin rising from the engine cover.
static func _needlefish_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	mb.hexahedron([
		Vector3(-0.02, 0.66, 1.30), Vector3(0.02, 0.66, 1.30), Vector3(0.02, 0.52, 1.96), Vector3(-0.02, 0.52, 1.96),
		Vector3(-0.02, 1.04, 1.44), Vector3(0.02, 1.04, 1.44), Vector3(0.02, 0.80, 1.96), Vector3(-0.02, 0.80, 1.96),
	], body, body.lightened(0.1), true)


## Small fins at the rear corners of the tail.
static func _teardrop_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	for side: float in [-1.0, 1.0]:
		mb.hexahedron([
			Vector3(side * 0.20, 0.38, 1.70), Vector3(side * 0.34, 0.38, 1.70), Vector3(side * 0.24, 0.38, 2.06), Vector3(side * 0.12, 0.38, 2.06),
			Vector3(side * 0.22, 0.76, 1.74), Vector3(side * 0.32, 0.76, 1.74), Vector3(side * 0.24, 0.64, 2.06), Vector3(side * 0.14, 0.64, 2.06),
		], body, body.lightened(0.1), true)


## The small fin on the engine cover.
static func _sardine_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	mb.hexahedron([
		Vector3(-0.018, 0.48, 1.15), Vector3(0.018, 0.48, 1.15), Vector3(0.018, 0.42, 1.70), Vector3(-0.018, 0.42, 1.70),
		Vector3(-0.018, 0.80, 1.22), Vector3(0.018, 0.80, 1.22), Vector3(0.018, 0.58, 1.70), Vector3(-0.018, 0.58, 1.70),
	], body, body.lightened(0.1), true)


## The low front wing and the V8's intake trumpets on show.
static func _lanner_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	_front_wing(mb, c, -2.16, 0.12, 0.64, 0.40, -1.96, 0.09)
	var bases := [0.54, 0.51, 0.48, 0.45]
	for i in 4:
		for x: float in [-0.06, 0.06]:
			mb.cylinder(Vector3(x, bases[i], 1.18 + float(i) * 0.16), 0.035, 0.20, 6, c.chrome, c.chrome.lightened(0.15))


## The front wing, the sidepod radiators' dark mouths and the airbox.
static func _chisel_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	_front_wing(mb, c, -2.24, 0.10, 0.70, 0.38, -2.02, 0.08)
	_airbox(mb, c, 0.72, 1.40, 0.60, 1.06, 0.15)


static func _hexapod_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	_front_wing(mb, c, -2.18, 0.10, 0.68, 0.38, -1.97, 0.08)
	_airbox(mb, c, 0.68, 1.42, 0.58, 1.08, 0.14)


## The front wing, the tall airbox and the skirts sealing the sidepods.
static func _maelstrom_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	_front_wing(mb, c, -2.42, 0.08, 0.60, 0.34, -2.22, 0.07)
	_airbox(mb, c, 0.48, 1.20, 0.60, 1.04, 0.13)
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.515, 0.095, 0.125), Vector3(0.03, 0.10, 2.35), c.dark)


static func _ramjet_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	_front_wing(mb, c, -2.32, 0.08, 0.80, 0.44, -2.12, 0.08)
	_airbox(mb, c, 0.58, 1.15, 0.58, 0.96, 0.11)


## A low front wing ahead of the nose: a thin plane with end plates, on two
## small struts buried in the nose.
static func _front_wing(mb: MeshBuilder, c: Dictionary, z: float, y: float, half: float, chord: float, strut_z: float, strut_x: float) -> void:
	var col: Color = c.body
	mb.box(Vector3(0.0, y + 0.015, z), Vector3(half * 2.0, 0.03, chord), col, col.lightened(0.12))
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * half, y + 0.08, z), Vector3(0.02, 0.13, chord + 0.08), col, col.lightened(0.12))
		mb.box(Vector3(side * strut_x, y + 0.05, strut_z), Vector3(0.03, 0.16, 0.09), c.dark)


## The airbox above the driver's head, its base sunk into the engine cover
## and a dark mouth facing forward.
static func _airbox(mb: MeshBuilder, c: Dictionary, z0: float, z1: float, y0: float, y1: float, half: float) -> void:
	var body: Color = c.body
	mb.hexahedron([
		Vector3(-half, y0, z0), Vector3(half, y0, z0), Vector3(half, y0, z1), Vector3(-half, y0, z1),
		Vector3(-half, y1, z0 + 0.06), Vector3(half, y1, z0 + 0.06), Vector3(half, y1 * 0.9, z1), Vector3(-half, y1 * 0.9, z1),
	], body, body.lightened(0.1), true)
	mb.quad(Vector3(-half + 0.02, y0 + 0.04, z0 - 0.008), Vector3(-half + 0.02, y1 - 0.02, z0 + 0.04),
		Vector3(half - 0.02, y1 - 0.02, z0 + 0.04), Vector3(half - 0.02, y0 + 0.04, z0 - 0.008), c.dark)


static func specs() -> Array:
	return [
		{
			"id": "needlefish", "name": "Needlefish", "model": "needlefish",
			"blurb": "A front-engined cigar with the driver out in the breeze; long, light and it holds its slide a long way.",
			"top_speed": 76.0, "accel": 10.2, "accel_curve": 1.7, "grip": 22.4,
			"drift_grip": 0.80, "drift_angle": 28.0, "drift_carry": 0.7, "yaw_response": 11.0,
			"wheelbase": 2.30, "mass": 780.0, "gears": 4,
			"stat_speed": 3, "stat_accel": 3, "stat_grip": 3, "stat_drift": 5,
			"engine_kind": "v6", "engine_pitch": 1.0,
			"liveries": [
				[Color("b8242a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a5fa0"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
				[Color("1f5a4a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "teardrop", "name": "Teardrop", "model": "teardrop",
			"blurb": "A streamlined grand prix car under its bubble canopy; smooth and calm, and it finishes a corner better than it starts one.",
			"top_speed": 78.0, "accel": 10.4, "accel_curve": 1.7, "grip": 22.8,
			"drift_grip": 0.81, "drift_angle": 26.0, "yaw_response": 11.0,
			"wheelbase": 2.35, "mass": 680.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 4, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.9,
			"liveries": [
				[Color("e8e4d8"), Color("1f4f9a"), Color("1f4f9a"), Color("f4f1ea")],
				[Color("e8dfc8"), Color("2f7d4f"), Color("1a1a1a"), Color("f4f1ea")],
				[Color("b8242a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "sardine", "name": "Sardine", "model": "sardine",
			"blurb": "A featherweight mid-engined grand prix car that darts into gaps and changes direction on a thought.",
			"top_speed": 74.0, "accel": 10.6, "accel_curve": 1.6, "grip": 23.4,
			"drift_grip": 0.83, "drift_angle": 28.0, "drift_carry": 0.7, "yaw_response": 12.5,
			"wheelbase": 2.31, "mass": 500.0, "gears": 5,
			"stat_speed": 2, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "v8", "engine_pitch": 1.0,
			"liveries": [
				[Color("1f5a4a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8242a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e0b020"), Color("22252a"), Color("22252a"), Color("f4f1ea")],
			],
		},
		{
			"id": "lanner", "name": "Lanner", "model": "lanner",
			"blurb": "A grand prix tub with its V8 hung behind the driver, trumpets on show and wings high on thin struts.",
			"top_speed": 80.0, "accel": 11.2, "accel_curve": 1.7, "grip": 23.0,
			"drift_grip": 0.81, "drift_angle": 27.0, "yaw_response": 12.0,
			"wheelbase": 2.41, "mass": 500.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "v8", "engine_pitch": 0.85,
			"liveries": [
				[Color("d86a20"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
				[Color("2a5fa0"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("e0b020"), Color("22252a"), Color("22252a"), Color("f4f1ea")],
			],
		},
		{
			"id": "chisel", "name": "Chisel", "model": "chisel",
			"blurb": "A wedge of a grand prix car with its radiators in the sidepods; point it at the apex and let the thrust do the rest.",
			"top_speed": 81.0, "accel": 11.4, "accel_curve": 1.7, "grip": 23.4,
			"drift_grip": 0.82, "drift_angle": 26.0, "yaw_response": 12.2,
			"wheelbase": 2.54, "mass": 540.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 5, "stat_grip": 4, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.85,
			"liveries": [
				[Color("1c1e24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("b8242a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("2a5fa0"), Color("2a5fa0"), Color("f4f1ea")],
				[Color("2f7d4f"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
			],
		},
		{
			"id": "hexapod", "name": "Hexapod", "model": "hexapod",
			"blurb": "A six-wheeled grand prix car: four small front tyres bite so hard you can brake later than you think.",
			"top_speed": 79.0, "accel": 11.0, "accel_curve": 1.7, "grip": 23.6,
			"drift_grip": 0.83, "drift_angle": 25.0, "yaw_response": 12.8,
			"wheelbase": 2.445, "mass": 575.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 5, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.88,
			"liveries": [
				[Color("e8e4d8"), Color("7a2430"), Color("7a2430"), Color("f4f1ea")],
				[Color("d86a20"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("c8ccd2"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
				[Color("1f4f9a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "maelstrom", "name": "Maelstrom", "model": "maelstrom",
			"blurb": "A ground-effect grand prix car with skirts sealing its wide sidepods to the road; it corners as if it were painted on.",
			"top_speed": 83.0, "accel": 11.6, "accel_curve": 1.65, "grip": 24.2,
			"drift_grip": 0.84, "drift_angle": 24.0, "yaw_response": 12.8,
			"wheelbase": 2.72, "mass": 540.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 5, "stat_grip": 5, "stat_drift": 2,
			"engine_kind": "v8", "engine_pitch": 0.82,
			"liveries": [
				[Color("1c1e24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("1f4f9a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1f5a4a"), Color("e8e4d8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8242a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "ramjet", "name": "Ramjet", "model": "ramjet",
			"blurb": "A turbocharged grand prix car, flat and wide: it hesitates, then the shove keeps coming all the way down the straight.",
			"top_speed": 87.0, "accel": 11.6, "accel_curve": 1.6, "grip": 24.4,
			"drift_grip": 0.84, "drift_angle": 23.0, "yaw_response": 13.0,
			"wheelbase": 2.88, "mass": 540.0, "gears": 6,
			"stat_speed": 5, "stat_accel": 5, "stat_grip": 5, "stat_drift": 2,
			"engine_kind": "v6", "engine_pitch": 0.8,
			"liveries": [
				[Color("e8dfc8"), Color("7a2430"), Color("7a2430"), Color("f4f1ea")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8242a"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1c1e24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
			],
		},
	]
