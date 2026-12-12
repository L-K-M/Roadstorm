extends RefCounted
## American muscle and pony cars of the 1970s and 1980s.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"smolder": {
			"rings": [
				[-2.58, 0.78, 0.25, 0.84, 0.42, 0.82, 0.64, 0.74, 0.68, 0.70],
				[-2.32, 0.86, 0.23, 0.92, 0.44, 0.90, 0.70, 0.80, 0.76, 0.78],
				[-1.42, 0.90, 0.22, 0.94, 0.47, 0.92, 0.78, 0.82, 0.85, 0.88],
				[-0.35, 0.91, 0.22, 0.95, 0.49, 0.92, 0.83, 0.81, 0.90, 0.92],
				[0.42, 0.91, 0.22, 0.95, 0.50, 0.89, 0.86, 0.66, 1.24, 1.26],
				[1.00, 0.91, 0.23, 0.95, 0.50, 0.89, 0.86, 0.65, 1.23, 1.25],
				[1.85, 0.90, 0.25, 0.94, 0.50, 0.90, 0.82, 0.74, 0.91, 0.93],
				[2.48, 0.85, 0.30, 0.90, 0.49, 0.87, 0.79, 0.78, 0.85, 0.86],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "deck"],
			"wheels": [[-1.42, 0.82], [1.32, 0.83]],
			"wheel_r": 0.33, "wheel_w": 0.26, "wheel_style": "turbine", "wheel_spokes": 10,
			"wheel_color": Color("d4d8de"),
			"stripe_w": 0.0,
			"tail": "bar",
			"parts": [
				{"t": "arches", "lip": 0.045, "out": 0.02},
				{"t": "lamps", "style": "quad", "x": 0.68, "y": 0.54, "r": 0.075, "depth": 0.03},
				{"t": "grille", "style": "slot", "w": 0.33, "y0": 0.44, "y1": 0.58},
				{"t": "airdam", "y0": 0.16, "y1": 0.27, "w": 0.78, "d": 0.08},
				{"t": "hood_scoop", "z": -1.32, "l": 0.64, "w": 0.44, "h": 0.12, "color": Color("1c1c22")},
				{"t": "mirrors", "z": -0.25, "y": 0.88, "x": 0.90},
				{"t": "wing", "style": "ducktail", "z": 2.46, "l": 0.34, "h": 0.12, "color": "body"},
				{"t": "exhaust", "style": "dual", "x": 0.52, "y": 0.28},
			],
		},
	}


static func specs() -> Array:
	return [
		{
			"id": "smolder", "name": "Smolder", "model": "smolder",
			"blurb": "Long-nose fastback. Heavy V8 punch and a wide, lazy slide.",
			"top_speed": 81.0, "accel": 9.2, "accel_curve": 1.95, "grip": 20.6,
			"drift_grip": 0.79, "drift_angle": 25.0, "drift_carry": 0.6, "yaw_response": 9.6,
			"wheelbase": 2.74, "mass": 1500.0, "gears": 4,
			"stat_speed": 4, "stat_accel": 3, "stat_grip": 2, "stat_drift": 4,
			"engine_kind": "v8", "engine_pitch": 0.75,
			"liveries": [
				[Color("7e2629"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b85a2a"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2b4d3e"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("31506e"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
