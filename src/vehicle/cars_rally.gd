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
	}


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
	]
