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
				{"t": "wing", "style": "ducktail", "z": 2.11, "l": 0.3, "h": 0.05},
				{"t": "exhaust", "x": 0.5, "y": 0.36},
			],
		},
	}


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
	]
