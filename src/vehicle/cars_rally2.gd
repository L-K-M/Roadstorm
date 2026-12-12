extends RefCounted
## More rally cars and Group B machines of the 1970s to the early 1990s.
## Each is an original low-poly design in the spirit of the period's shapes.

const DARK := Color("2a2c30")
const SILVER := Color("e8e8e8")


static func models() -> Dictionary:
	return {
		"stiletto": {
			"rings": [
				[-1.95, 0.60, 0.30, 0.80, 0.44, 0.76, 0.70, 0.70, 0.80, 0.82],
				[-1.50, 0.72, 0.26, 0.86, 0.50, 0.82, 0.76, 0.74, 0.86, 0.88],
				[-0.90, 0.78, 0.26, 0.88, 0.52, 0.84, 0.90, 0.70, 1.18, 1.20],
				[-0.40, 0.78, 0.26, 0.88, 0.52, 0.84, 0.92, 0.60, 1.22, 1.24],
				[0.30, 0.78, 0.26, 0.86, 0.52, 0.84, 0.94, 0.60, 1.22, 1.24],
				[0.90, 0.86, 0.28, 0.92, 0.54, 0.88, 0.92, 0.66, 1.00, 1.00],
				[1.55, 0.92, 0.30, 0.96, 0.56, 0.92, 0.84, 0.80, 0.92, 0.94],
				[1.95, 0.84, 0.34, 0.88, 0.56, 0.84, 0.80, 0.78, 0.86, 0.88],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "engine", "deck"],
			"wheels": [[-1.22, 0.80], [1.22, 0.88]],
			"wheel_r": 0.31, "wheel_w": 0.24, "wheel_style": "disc", "wheel_color": SILVER,
			"stripe_w": 0.14,
			"lower": DARK,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.08, "out": 0.03, "color": DARK},
				{"t": "lamps", "style": "round", "x": 0.70, "r": 0.088, "y": 0.74, "depth": 0.04, "rim": DARK},
				{"t": "grille", "style": "slats", "w": 0.55, "y0": 0.60, "y1": 0.80, "slats": 3, "slat_color": Color("383c42")},
				{"t": "bumper", "end": "front", "y": 0.42, "h": 0.10, "d": 0.09, "w": 0.78, "wrap": 0.16, "color": DARK},
				{"t": "airdam", "y0": 0.22, "y1": 0.34, "w": 0.76, "d": 0.08},
				{"t": "rally_pod", "n": 3, "r": 0.075, "y": 0.50, "z": -1.98, "gap": 0.18, "color": Color("fff4c8")},
				{"t": "mirrors", "z": -0.55, "color": DARK},
				{"t": "side_intake", "z0": 0.70, "z1": 1.30, "y0": 0.60, "y1": 0.86, "taper": 0.2},
				{"t": "louvers", "z0": 0.55, "z1": 1.45, "n": 5, "inset": 0.08, "lift": 0.03},
				{"t": "wing", "style": "ducktail", "z": 1.85, "l": 0.24, "h": 0.07},
				{"t": "exhaust", "x": 0.44, "y": 0.30, "r": 0.045},
			],
		},
		"bento": {
			"rings": [
				[-1.83, 0.62, 0.30, 0.80, 0.50, 0.80, 0.82, 0.76, 0.84, 0.86],
				[-1.50, 0.78, 0.26, 0.88, 0.50, 0.88, 0.88, 0.84, 0.90, 0.92],
				[-0.90, 0.80, 0.26, 0.90, 0.52, 0.90, 0.94, 0.80, 1.32, 1.34],
				[0.00, 0.80, 0.26, 0.90, 0.52, 0.90, 0.94, 0.78, 1.34, 1.36],
				[0.80, 0.80, 0.26, 0.90, 0.52, 0.90, 0.94, 0.78, 1.32, 1.34],
				[1.44, 0.84, 0.28, 0.94, 0.54, 0.94, 0.90, 0.82, 1.00, 1.02],
				[1.83, 0.78, 0.32, 0.86, 0.56, 0.86, 0.82, 0.80, 0.92, 0.94],
			],
			"sections": ["nose", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.10, 0.72], [1.34, 0.84]],
			"wheel_r": 0.31, "wheel_w": 0.26, "wheel_style": "star", "wheel_spokes": 8, "wheel_color": SILVER,
			"stripe_w": 0.14,
			"lower": DARK,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.09, "out": 0.035, "color": DARK},
				{"t": "lamps", "style": "rect", "x": 0.72, "w": 0.24, "h": 0.11, "y": 0.78},
				{"t": "grille", "style": "slats", "w": 0.50, "y0": 0.60, "y1": 0.82, "slats": 3, "slat_color": Color("383c42")},
				{"t": "bumper", "end": "front", "y": 0.44, "h": 0.10, "d": 0.08, "w": 0.80, "wrap": 0.14, "color": DARK},
				{"t": "airdam", "y0": 0.24, "y1": 0.36, "w": 0.78, "d": 0.08},
				{"t": "hood_vents", "z0": -1.42, "z1": -0.92, "x": 0.0, "w": 0.42, "n": 2},
				{"t": "mirrors", "z": -0.55, "color": DARK},
				{"t": "louvers", "z0": 0.55, "z1": 1.35, "n": 5, "inset": 0.08, "lift": 0.03},
				{"t": "wing", "style": "roof", "z": 1.40, "y": 1.36, "half": 0.72, "chord": 0.30},
				{"t": "exhaust", "x": 0.44, "y": 0.30, "r": 0.045},
			],
		},
	}


static func specs() -> Array:
	return [
		{
			"id": "stiletto", "name": "Stiletto", "model": "stiletto",
			"blurb": "Mid-engine Group B coupe. A sharp low nose and a cabin pushed forward, with a louvred engine cover behind the seats.",
			"top_speed": 76.0, "accel": 10.8, "accel_curve": 1.4, "grip": 23.6,
			"drift_grip": 0.84, "drift_angle": 28.0, "yaw_response": 13.0,
			"wheelbase": 2.44, "mass": 960.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 5, "stat_grip": 4, "stat_drift": 5,
			"engine_kind": "i4", "engine_pitch": 1.2,
			"liveries": [
				[Color("f4f1ea"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
				[Color("e5262b"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2d5a2a"), Color("d8a52a"), Color("d8a52a"), Color("1a1a1a")],
				[Color("e87a1c"), Color("1a1a24"), Color("1a1a24"), Color("f4f1ea")],
			],
		},
		{
			"id": "bento", "name": "Bento", "model": "bento",
			"blurb": "Short, tall mid-engine box. Wide rear arches, a steep square nose and a louvred engine cover behind a cabin pushed to the front.",
			"top_speed": 73.0, "accel": 10.4, "accel_curve": 1.4, "grip": 23.2,
			"drift_grip": 0.85, "drift_angle": 30.0, "yaw_response": 13.4,
			"wheelbase": 2.44, "mass": 900.0, "gears": 5,
			"stat_speed": 2, "stat_accel": 4, "stat_grip": 4, "stat_drift": 5,
			"engine_kind": "i4", "engine_pitch": 1.25,
			"liveries": [
				[Color("f4f1ea"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
				[Color("e5262b"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2d5a2a"), Color("d8a52a"), Color("d8a52a"), Color("1a1a1a")],
				[Color("e87a1c"), Color("1a1a24"), Color("1a1a24"), Color("f4f1ea")],
			],
		},
	]
