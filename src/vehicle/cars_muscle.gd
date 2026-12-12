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
		"windhover": {
			"rings": [
				[-3.02, 0.62, 0.25, 0.68, 0.38, 0.64, 0.48, 0.56, 0.50, 0.52],
				[-2.30, 0.88, 0.24, 0.94, 0.44, 0.92, 0.68, 0.82, 0.74, 0.76],
				[-1.45, 0.92, 0.24, 0.97, 0.48, 0.95, 0.80, 0.85, 0.86, 0.88],
				[-0.45, 0.93, 0.24, 0.97, 0.50, 0.95, 0.85, 0.84, 0.90, 0.92],
				[0.28, 0.93, 0.24, 0.97, 0.50, 0.92, 0.88, 0.68, 1.28, 1.30],
				[1.02, 0.93, 0.25, 0.97, 0.50, 0.92, 0.88, 0.68, 1.27, 1.29],
				[1.56, 0.93, 0.26, 0.97, 0.51, 0.94, 0.86, 0.82, 0.91, 0.93],
				[2.54, 0.88, 0.30, 0.94, 0.50, 0.91, 0.84, 0.82, 0.88, 0.89],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.45, 0.85], [1.34, 0.86]],
			"wheel_r": 0.34, "wheel_w": 0.27, "wheel_style": "steelie",
			"wheel_color": Color("c8ccd2"),
			"stripe_w": 0.0,
			"tail": "bar",
			"parts": [
				{"t": "arches", "lip": 0.045, "out": 0.02},
				{"t": "lamps", "style": "round", "x": 0.50, "y": 0.41, "r": 0.07, "depth": 0.03},
				{"t": "grille", "style": "slot", "w": 0.30, "y0": 0.28, "y1": 0.38},
				{"t": "bumper", "end": "rear", "y": 0.40, "h": 0.08, "d": 0.08, "w": 0.94, "wrap": 0.12},
				{"t": "mirrors", "z": -0.35, "y": 0.90, "x": 0.94},
				{"t": "wing", "style": "hoop", "z": 2.36, "y": 1.52, "half": 0.82, "chord": 0.34, "color": "body"},
				{"t": "exhaust", "style": "dual", "x": 0.54, "y": 0.28},
			],
		},
		"puffin": {
			"rings": [
				[-2.14, 0.80, 0.28, 0.88, 0.44, 0.86, 0.62, 0.78, 0.68, 0.62],
				[-1.80, 0.90, 0.25, 0.96, 0.46, 0.94, 0.70, 0.84, 0.77, 0.71],
				[-1.22, 0.92, 0.24, 0.98, 0.48, 0.96, 0.76, 0.85, 0.82, 0.78],
				[-0.82, 0.93, 0.24, 0.98, 0.50, 0.95, 0.80, 0.84, 0.84, 0.84],
				[-0.10, 0.93, 0.24, 0.98, 0.50, 0.92, 0.82, 0.74, 1.33, 1.37],
				[1.08, 0.93, 0.25, 0.98, 0.50, 0.92, 0.82, 0.72, 1.32, 1.36],
				[1.88, 0.90, 0.28, 0.95, 0.52, 0.90, 0.80, 0.80, 0.88, 0.90],
				[2.14, 0.80, 0.34, 0.86, 0.52, 0.82, 0.74, 0.74, 0.78, 0.80],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.22, 0.86], [1.22, 0.86]],
			"wheel_r": 0.29, "wheel_w": 0.21, "wheel_style": "steel",
			"wheel_color": Color("c8ccd2"),
			"stripe_w": 0.0,
			"tail": "bar",
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.68, "y": 0.56, "r": 0.09, "depth": 0.03},
				{"t": "grille", "style": "slats", "w": 0.46, "y0": 0.44, "y1": 0.58, "slats": 3},
				{"t": "bumper", "y": 0.36, "h": 0.08, "d": 0.08, "w": 0.88, "wrap": 0.14},
				{"t": "bumper", "end": "rear", "y": 0.40, "h": 0.08, "d": 0.08, "w": 0.86, "wrap": 0.14},
				{"t": "mirrors", "z": -0.68, "y": 0.84, "x": 0.96},
				{"t": "exhaust", "style": "dual", "x": 0.42, "y": 0.30},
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
		{
			"id": "windhover", "name": "Windhover", "model": "windhover",
			"blurb": "Long-nose winged coupe. Built for flat-out speed on long straights.",
			"top_speed": 85.0, "accel": 8.8, "accel_curve": 2.1, "grip": 19.8,
			"drift_grip": 0.78, "drift_angle": 22.0, "drift_carry": 0.55, "yaw_response": 8.6,
			"wheelbase": 2.79, "mass": 1600.0, "gears": 4,
			"stat_speed": 5, "stat_accel": 2, "stat_grip": 1, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.7,
			"liveries": [
				[Color("c9982e"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("a8432b"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("245c63"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e3ddd0"), Color("9e2c2e"), Color("9e2c2e"), Color("f4f1ea")],
			],
		},
		{
			"id": "puffin", "name": "Puffin", "model": "puffin",
			"blurb": "Wide glasshouse hatch. Short, steady and easy to throw sideways.",
			"top_speed": 66.5, "accel": 8.4, "accel_curve": 1.7, "grip": 20.8,
			"drift_grip": 0.83, "drift_angle": 28.0, "drift_carry": 0.7, "yaw_response": 11.0,
			"wheelbase": 2.44, "mass": 1350.0, "gears": 4,
			"stat_speed": 1, "stat_accel": 2, "stat_grip": 3, "stat_drift": 4,
			"engine_kind": "v8", "engine_pitch": 1.0,
			"liveries": [
				[Color("6a7d3c"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("d4a438"), Color("4a3222"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("6c99b8"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b85a3a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
