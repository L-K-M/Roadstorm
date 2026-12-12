extends RefCounted
## More grand tourers and sporting saloons of the 1970s and 1980s.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"belfry": {
			"rings": [
				[-2.29, 0.68, 0.28, 0.74, 0.42, 0.72, 0.54, 0.62, 0.58, 0.60],
				[-2.05, 0.78, 0.24, 0.84, 0.44, 0.80, 0.62, 0.70, 0.68, 0.70],
				[-1.40, 0.82, 0.24, 0.88, 0.48, 0.84, 0.70, 0.72, 0.78, 0.80],
				[-0.65, 0.84, 0.24, 0.90, 0.50, 0.86, 0.78, 0.74, 0.84, 0.86],
				[0.35, 0.84, 0.24, 0.90, 0.50, 0.86, 0.80, 0.74, 0.86, 0.88],
				[1.05, 0.84, 0.24, 0.90, 0.50, 0.84, 0.80, 0.72, 0.92, 0.94],
				[1.80, 0.82, 0.26, 0.88, 0.50, 0.84, 0.74, 0.70, 0.86, 0.88],
				[2.29, 0.76, 0.30, 0.82, 0.50, 0.78, 0.64, 0.64, 0.78, 0.80],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.365, 0.80], [1.365, 0.80]],
			"wheel_r": 0.33, "wheel_w": 0.24, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.14,
			"tail": "rect",
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.05},
				{"t": "lamps", "style": "round", "x": 0.62, "y": 0.50, "r": 0.075, "depth": 0.03},
				{"t": "lamps", "style": "round", "x": 0.35, "y": 0.42, "r": 0.055, "depth": 0.025},
				{"t": "grille", "style": "slats", "w": 0.30, "y0": 0.36, "y1": 0.52, "slats": 4},
				{"t": "bumper", "y": 0.38, "h": 0.06, "d": 0.08, "w": 0.72, "wrap": 0.1, "gap": 0.28},
				{"t": "wing", "style": "gt", "z": 2.15, "y": 1.05, "half": 0.72, "chord": 0.46, "color": "body"},
				{"t": "side_stripe", "z0": -1.8, "z1": 1.8, "y0": 0.38, "y1": 0.52, "color": "stripe"},
				{"t": "exhaust", "style": "dual", "x": 0.42, "y": 0.32},
			],
		},
	}


static func specs() -> Array:
	return [
		{
			"id": "belfry", "name": "Belfry", "model": "belfry",
			"blurb": "Long-bonnet coupe with a tall rear wing. Sharp turn-in and a willing slide.",
			"top_speed": 79.0, "accel": 9.2, "accel_curve": 1.75, "grip": 22.2,
			"drift_grip": 0.82, "drift_angle": 23.0, "drift_carry": 0.55, "yaw_response": 10.4,
			"wheelbase": 2.73, "mass": 1250.0, "gears": 4,
			"stat_speed": 4, "stat_accel": 3, "stat_grip": 4, "stat_drift": 2,
			"engine_kind": "i4", "engine_pitch": 1.1,
			"liveries": [
				[Color("9fb4c8"), Color("1a1a24"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b3262b"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1f4a34"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("1a1a24"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
