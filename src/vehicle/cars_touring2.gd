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
		"pfeil": {
			"rings": [
				[-2.22, 0.64, 0.30, 0.70, 0.44, 0.68, 0.56, 0.60, 0.62, 0.64],
				[-2.00, 0.74, 0.26, 0.80, 0.46, 0.78, 0.62, 0.68, 0.70, 0.72],
				[-1.33, 0.78, 0.26, 0.84, 0.48, 0.82, 0.70, 0.72, 0.78, 0.80],
				[-0.67, 0.80, 0.26, 0.86, 0.50, 0.84, 0.78, 0.74, 0.84, 0.86],
				[0.33, 0.80, 0.26, 0.86, 0.50, 0.84, 0.80, 0.74, 0.86, 0.88],
				[1.00, 0.80, 0.26, 0.86, 0.50, 0.84, 0.80, 0.74, 0.86, 0.88],
				[1.67, 0.80, 0.28, 0.86, 0.50, 0.84, 0.78, 0.74, 0.84, 0.86],
				[2.22, 0.74, 0.32, 0.80, 0.50, 0.78, 0.70, 0.68, 0.78, 0.80],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.335, 0.76], [1.335, 0.76]],
			"wheel_r": 0.32, "wheel_w": 0.22, "wheel_style": "disc", "wheel_color": Color("c8ccd2"),
			"stripe_w": 0.12,
			"tail": "rect",
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.045},
				{"t": "lamps", "style": "rect", "x": 0.60, "w": 0.18, "h": 0.10, "y": 0.52},
				{"t": "grille", "style": "slats", "w": 0.38, "y0": 0.40, "y1": 0.60, "slats": 5, "surround": "chrome"},
				{"t": "airdam", "y0": 0.24, "y1": 0.34, "w": 0.60, "d": 0.08},
				{"t": "bumper", "y": 0.38, "h": 0.06, "d": 0.08, "w": 0.70, "wrap": 0.1, "gap": 0.32},
				{"t": "wing", "style": "ducktail", "z": 2.12, "l": 0.25, "h": 0.06, "color": "body"},
				{"t": "side_stripe", "z0": -1.7, "z1": 1.7, "y0": 0.38, "y1": 0.50, "color": "stripe"},
				{"t": "exhaust", "style": "dual", "x": 0.40, "y": 0.30},
			],
		},
		"margay": {
			"rings": [
				[-2.22, 0.72, 0.26, 0.78, 0.40, 0.76, 0.52, 0.66, 0.58, 0.60],
				[-1.95, 0.82, 0.22, 0.88, 0.42, 0.86, 0.58, 0.74, 0.66, 0.68],
				[-1.25, 0.90, 0.22, 0.95, 0.46, 0.92, 0.68, 0.80, 0.84, 0.86],
				[-0.63, 0.92, 0.22, 0.96, 0.48, 0.93, 0.78, 0.84, 0.92, 0.94],
				[0.30, 0.92, 0.22, 0.96, 0.48, 0.93, 0.84, 0.86, 1.05, 1.07],
				[1.00, 0.90, 0.24, 0.94, 0.48, 0.90, 0.80, 0.80, 1.00, 1.02],
				[1.63, 0.88, 0.26, 0.92, 0.48, 0.88, 0.74, 0.76, 0.90, 0.92],
				[2.22, 0.82, 0.30, 0.86, 0.48, 0.84, 0.70, 0.72, 0.84, 0.86],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.255, 0.88], [1.255, 0.88]],
			"wheel_r": 0.33, "wheel_w": 0.24, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"lower": "stripe",
			"stripe_w": 0.14,
			"tail": "bar",
			"parts": [
				{"t": "arches", "lip": 0.045},
				{"t": "lamps", "style": "popup", "x": 0.78, "z": -1.85, "w": 0.28, "l": 0.32, "h": 0.12},
				{"t": "grille", "style": "slot", "w": 0.35, "y0": 0.32, "y1": 0.42},
				{"t": "airdam", "y0": 0.20, "y1": 0.30, "w": 0.75, "d": 0.08},
				{"t": "wing", "style": "ducktail", "z": 2.15, "l": 0.35, "h": 0.07, "color": "body"},
				{"t": "side_stripe", "z0": -1.9, "z1": 1.9, "y0": 0.36, "y1": 0.50, "color": "stripe"},
				{"t": "exhaust", "style": "quad", "x": 0.45, "y": 0.30},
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
		{
			"id": "pfeil", "name": "Pfeil", "model": "pfeil",
			"blurb": "Tidy four-door saloon. Flat sides, high tail and a crisp turn-in.",
			"top_speed": 76.0, "accel": 9.6, "accel_curve": 1.5, "grip": 23.6,
			"drift_grip": 0.85, "drift_angle": 25.0, "drift_carry": 0.6, "yaw_response": 12.0,
			"wheelbase": 2.67, "mass": 1300.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 5, "stat_drift": 3,
			"engine_kind": "i4", "engine_pitch": 1.15,
			"liveries": [
				[Color("7a8a9a"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1a3a5a"), Color("d2a13a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("3a5a3a"), Color("e8dfc8"), Color("e8dfc8"), Color("1a1a1a")],
				[Color("c8c0b0"), Color("7a2528"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "margay", "name": "Margay", "model": "margay",
			"blurb": "Wide grand tourer with pop-up lamps. Strong rear grip and a long slide.",
			"top_speed": 81.0, "accel": 9.6, "accel_curve": 1.7, "grip": 22.4,
			"drift_grip": 0.83, "drift_angle": 25.0, "drift_carry": 0.6, "yaw_response": 11.0,
			"wheelbase": 2.51, "mass": 1450.0, "gears": 5,
			"stat_speed": 4, "stat_accel": 3, "stat_grip": 4, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.95,
			"liveries": [
				[Color("3a5a7a"), Color("d2a13a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("7a3a3a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1a1a2a"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("5a4a3a"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
			],
		},
	]
