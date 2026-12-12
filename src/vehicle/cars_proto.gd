extends RefCounted
## Classic sports prototypes of the 1950s to the 1980s.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"pontoon": {
			"rings": [
				[-2.15, 0.40, 0.24, 0.50, 0.36, 0.48, 0.46, 0.40, 0.48, 0.50],
				[-1.65, 0.62, 0.22, 0.70, 0.38, 0.68, 0.60, 0.56, 0.66, 0.60],
				[-1.20, 0.72, 0.20, 0.77, 0.42, 0.75, 0.68, 0.60, 0.74, 0.66],
				[-0.60, 0.74, 0.20, 0.78, 0.44, 0.76, 0.68, 0.62, 0.72, 0.74],
				[-0.05, 0.74, 0.20, 0.78, 0.44, 0.76, 0.68, 0.62, 0.74, 0.78],
				[0.75, 0.74, 0.20, 0.78, 0.46, 0.76, 0.70, 0.62, 0.76, 0.80],
				[1.35, 0.70, 0.22, 0.76, 0.48, 0.74, 0.68, 0.56, 0.76, 0.80],
				[2.03, 0.52, 0.28, 0.62, 0.46, 0.60, 0.60, 0.44, 0.66, 0.70],
			],
			"sections": ["nose", "hood", "hood", "hood", "cockpit", "deck", "deck"],
			"wheels": [[-1.20, 0.66], [1.15, 0.66]],
			"wheel_r": 0.32, "wheel_w": 0.18, "wheel_style": "wire", "wheel_spokes": 12,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			# The bonnet dips between the fenders, which would hide a top number.
			"number": "none",
			"tail": "round",
			"extra": _pontoon_extra,
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.52, "y": 0.44, "r": 0.07, "depth": 0.04, "rim": "body"},
				{"t": "grille", "style": "oval", "w": 0.20, "y0": 0.28, "y1": 0.38},
				{"t": "cockpit", "style": "race", "screen": 0.18, "rake": 0.20},
				{"t": "side_pipes", "z0": -0.75, "z1": 0.55, "y": 0.24, "r": 0.045},
			],
		},
		"haunch": {
			"rings": [
				[-2.10, 0.60, 0.18, 0.70, 0.28, 0.68, 0.36, 0.58, 0.38, 0.40],
				[-1.75, 0.78, 0.17, 0.86, 0.30, 0.84, 0.52, 0.72, 0.58, 0.55],
				[-1.05, 0.84, 0.16, 0.90, 0.36, 0.88, 0.66, 0.76, 0.72, 0.70],
				[-0.55, 0.84, 0.16, 0.90, 0.38, 0.88, 0.66, 0.76, 0.72, 0.73],
				[-0.05, 0.84, 0.16, 0.90, 0.40, 0.87, 0.64, 0.60, 0.94, 0.99],
				[0.45, 0.85, 0.16, 0.90, 0.42, 0.87, 0.68, 0.60, 0.95, 1.00],
				[1.00, 0.86, 0.18, 0.90, 0.46, 0.88, 0.74, 0.72, 0.86, 0.90],
				[1.60, 0.86, 0.20, 0.90, 0.48, 0.88, 0.72, 0.76, 0.80, 0.82],
				[2.09, 0.80, 0.26, 0.86, 0.46, 0.84, 0.64, 0.74, 0.70, 0.72],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "engine", "deck"],
			"wheels": [[-1.22, 0.74], [1.18, 0.76]],
			"wheel_r": 0.31, "wheel_w": 0.24, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"number": "roof",
			"tail": "quad",
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.015},
				{"t": "lamps", "style": "quad", "x": 0.56, "y": 0.29, "r": 0.055, "depth": 0.02, "rim": "body"},
				{"t": "grille", "style": "slot", "w": 0.34, "y0": 0.20, "y1": 0.26},
				{"t": "louvers", "z0": 1.06, "z1": 1.54, "n": 4, "inset": 0.10},
				{"t": "exhaust", "style": "center", "y": 0.56},
			],
		},
		"stilt": {
			"rings": [
				[-2.20, 0.62, 0.18, 0.72, 0.28, 0.70, 0.36, 0.60, 0.38, 0.40],
				[-1.85, 0.80, 0.17, 0.88, 0.30, 0.86, 0.48, 0.74, 0.52, 0.55],
				[-1.00, 0.86, 0.16, 0.91, 0.36, 0.89, 0.66, 0.78, 0.72, 0.72],
				[-0.45, 0.86, 0.16, 0.91, 0.38, 0.89, 0.68, 0.78, 0.74, 0.76],
				[0.05, 0.86, 0.16, 0.91, 0.40, 0.88, 0.70, 0.58, 0.96, 1.02],
				[0.60, 0.86, 0.16, 0.91, 0.42, 0.88, 0.72, 0.58, 0.96, 1.02],
				[1.05, 0.87, 0.18, 0.91, 0.46, 0.89, 0.76, 0.74, 0.84, 0.86],
				[1.75, 0.87, 0.20, 0.91, 0.48, 0.89, 0.74, 0.78, 0.80, 0.82],
				[2.30, 0.82, 0.26, 0.88, 0.46, 0.86, 0.66, 0.76, 0.72, 0.74],
			],
			"sections": ["nose", "hood", "hood", "windshield", "rear_window", "rear_window", "engine", "deck"],
			"wheels": [[-1.15, 0.76], [1.29, 0.78]],
			"wheel_r": 0.31, "wheel_w": 0.26, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("b8bcc4"),
			"stripe_w": 0.24,
			"number": "hood",
			"tail": "rect",
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.015},
				{"t": "grille", "style": "slats", "w": 0.50, "y0": 0.22, "y1": 0.32, "slats": 2},
				{"t": "wing", "style": "gt", "z": 2.15, "y": 1.45, "half": 0.80, "post": 0.75, "color": "body"},
				{"t": "exhaust", "style": "center", "y": 0.50},
			],
		},
		"slipstream": {
			"rings": [
				[-2.20, 0.70, 0.24, 0.78, 0.36, 0.76, 0.46, 0.66, 0.48, 0.50],
				[-1.85, 0.82, 0.22, 0.90, 0.38, 0.88, 0.56, 0.76, 0.60, 0.63],
				[-1.10, 0.86, 0.20, 0.91, 0.44, 0.89, 0.70, 0.78, 0.76, 0.80],
				[-0.60, 0.86, 0.20, 0.91, 0.46, 0.89, 0.76, 0.78, 0.82, 0.85],
				[-0.15, 0.86, 0.20, 0.91, 0.46, 0.88, 0.78, 0.62, 1.10, 1.14],
				[0.55, 0.86, 0.20, 0.91, 0.48, 0.88, 0.80, 0.62, 1.10, 1.14],
				[1.30, 0.88, 0.22, 0.92, 0.50, 0.90, 0.82, 0.74, 0.90, 0.92],
				[2.15, 0.84, 0.28, 0.90, 0.48, 0.88, 0.72, 0.76, 0.78, 0.80],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.28, 0.76], [1.28, 0.78]],
			"wheel_r": 0.32, "wheel_w": 0.26, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("b8bcc4"),
			"stripe_w": 0.0,
			"tail": "rect",
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.05, "out": 0.03},
				{"t": "lamps", "style": "popup", "x": 0.52, "z": -1.92, "w": 0.24, "l": 0.26, "h": 0.09},
				{"t": "grille", "style": "slot", "w": 0.30, "y0": 0.28, "y1": 0.34},
				{"t": "louvers", "z0": 1.36, "z1": 1.94, "n": 5, "inset": 0.10},
				{"t": "wing", "style": "gt", "z": 2.05, "y": 1.30, "half": 0.84, "post": 0.50, "color": "body"},
				{"t": "rear_grille", "w": 0.70, "y0": 0.44, "y1": 0.66, "n": 4},
				{"t": "mirrors", "z": -0.45, "y": 0.84, "x": 0.93},
				{"t": "exhaust", "style": "center", "y": 0.34},
			],
		},
		"sarthe": {
			"rings": [
				[-2.45, 0.74, 0.16, 0.84, 0.24, 0.82, 0.30, 0.72, 0.32, 0.34],
				[-2.05, 0.92, 0.15, 0.98, 0.26, 0.96, 0.50, 0.84, 0.56, 0.46],
				[-1.25, 0.96, 0.14, 0.99, 0.32, 0.97, 0.66, 0.86, 0.72, 0.64],
				[-0.70, 0.96, 0.14, 0.99, 0.34, 0.97, 0.66, 0.86, 0.72, 0.70],
				[-0.20, 0.96, 0.14, 0.99, 0.36, 0.96, 0.64, 0.60, 0.92, 0.98],
				[0.40, 0.96, 0.14, 0.99, 0.38, 0.96, 0.66, 0.60, 0.93, 1.00],
				[0.95, 0.97, 0.15, 0.99, 0.44, 0.97, 0.74, 0.82, 0.82, 0.82],
				[1.70, 0.97, 0.17, 0.99, 0.46, 0.97, 0.72, 0.86, 0.78, 0.78],
				[2.32, 0.92, 0.22, 0.97, 0.42, 0.95, 0.60, 0.86, 0.66, 0.68],
			],
			"sections": ["nose", "hood", "hood", "windshield", "rear_window", "rear_window", "engine", "deck"],
			"wheels": [[-1.40, 0.80], [1.25, 0.82]],
			"wheel_r": 0.31, "wheel_w": 0.27, "wheel_style": "disc",
			"wheel_color": Color("b8bcc4"),
			"stripe_w": 0.24,
			# A number would sit in the valley of the nose or under the wing.
			"number": "none",
			"tail": "rect",
			"extra": _sarthe_extra,
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.66, "y": 0.25, "r": 0.055, "depth": 0.02, "rim": "body"},
				{"t": "grille", "style": "slot", "w": 0.24, "y0": 0.18, "y1": 0.23},
				{"t": "wing", "style": "box", "z": 2.18, "y": 0.98, "half": 0.92, "chord": 0.36, "plate": 0.30, "color": "body"},
				{"t": "exhaust", "style": "center", "y": 0.46},
			],
		},
	}


## The headrest fairing behind the cockpit.
static func _pontoon_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	mb.hexahedron([
		Vector3(-0.17, 0.72, 0.70), Vector3(0.17, 0.72, 0.70), Vector3(0.13, 0.72, 1.30), Vector3(-0.13, 0.72, 1.30),
		Vector3(-0.11, 0.98, 0.78), Vector3(0.11, 0.98, 0.78), Vector3(0.07, 0.86, 1.30), Vector3(-0.07, 0.86, 1.30),
	], body, body.lightened(0.1), true)


## The front wing, slung under the nose between the front wheels.
static func _sarthe_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	mb.box(Vector3(0.0, 0.17, -2.32), Vector3(1.66, 0.03, 0.30), body, body.lightened(0.1), false)
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.83, 0.22, -2.32), Vector3(0.03, 0.14, 0.34), body, body.lightened(0.1), false)


static func specs() -> Array:
	return [
		{
			"id": "pontoon", "name": "Pontoon", "model": "pontoon",
			"blurb": "Fifties V12 sports racer with pontoon fenders. Long-nosed, loud and gloriously slidey.",
			"top_speed": 79.0, "accel": 10.8, "accel_curve": 1.75, "grip": 23.0,
			"drift_grip": 0.81, "drift_angle": 27.0, "yaw_response": 11.8,
			"wheelbase": 2.35, "mass": 800.0, "gears": 4,
			"stat_speed": 4, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "v6", "engine_pitch": 0.85,
			"liveries": [
				[Color("b8242a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e0b020"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
			],
		},
		{
			"id": "haunch", "name": "Haunch", "model": "haunch",
			"blurb": "Sixties V12 prototype. Low droop, high haunches and a flat-out stride.",
			"top_speed": 84.0, "accel": 11.4, "accel_curve": 1.7, "grip": 23.6,
			"drift_grip": 0.82, "drift_angle": 25.0, "yaw_response": 12.4,
			"wheelbase": 2.40, "mass": 790.0, "gears": 5,
			"stat_speed": 5, "stat_accel": 5, "stat_grip": 4, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 0.8,
			"liveries": [
				[Color("b8242a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e0b020"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
			],
		},
		{
			"id": "stilt", "name": "Stilt", "model": "stilt",
			"blurb": "Sixties prototype with a wing on stilts. All the downforce, none of the subtlety.",
			"top_speed": 82.0, "accel": 11.0, "accel_curve": 1.75, "grip": 22.8,
			"drift_grip": 0.80, "drift_angle": 27.0, "yaw_response": 11.4,
			"wheelbase": 2.44, "mass": 820.0, "gears": 4,
			"stat_speed": 4, "stat_accel": 4, "stat_grip": 3, "stat_drift": 4,
			"engine_kind": "v8", "engine_pitch": 0.78,
			"liveries": [
				[Color("e8e4d8"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
				[Color("1c1e24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("c45424"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a6fb0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "slipstream", "name": "Slipstream", "model": "slipstream",
			"blurb": "Wedge racer with a wing as big as the car. Stable, grippy and quick everywhere.",
			"top_speed": 81.0, "accel": 10.8, "accel_curve": 1.7, "grip": 23.0,
			"drift_grip": 0.81, "drift_angle": 25.0, "yaw_response": 11.6,
			"wheelbase": 2.56, "mass": 1150.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 4, "stat_grip": 4, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 0.95,
			"liveries": [
				[Color("b8242a"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1c1e24"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("d8a020"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("5f8fa8"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "sarthe", "name": "Sarthe", "model": "sarthe",
			"blurb": "Group C prototype. Low, long and happy at full speed for hours.",
			"top_speed": 88.0, "accel": 11.6, "accel_curve": 1.6, "grip": 24.4,
			"drift_grip": 0.84, "drift_angle": 23.0, "yaw_response": 13.0,
			"wheelbase": 2.65, "mass": 840.0, "gears": 5,
			"stat_speed": 5, "stat_accel": 5, "stat_grip": 5, "stat_drift": 2,
			"engine_kind": "flat6", "engine_pitch": 0.85,
			"liveries": [
				[Color("c4202a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1c1e24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("d8d0c0"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
