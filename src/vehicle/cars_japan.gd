extends RefCounted
## Japanese sports cars of the 1970s to the early 1990s.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"kitsune": {
			"rings": [
				[-2.08, 0.66, 0.30, 0.72, 0.42, 0.70, 0.52, 0.62, 0.57, 0.58],
				[-1.82, 0.76, 0.26, 0.80, 0.44, 0.78, 0.60, 0.70, 0.66, 0.67],
				[-1.15, 0.79, 0.24, 0.82, 0.47, 0.80, 0.70, 0.74, 0.76, 0.77],
				[-0.50, 0.80, 0.24, 0.83, 0.48, 0.81, 0.78, 0.72, 0.82, 0.83],
				[0.20, 0.80, 0.24, 0.83, 0.49, 0.80, 0.82, 0.64, 1.22, 1.24],
				[0.78, 0.80, 0.25, 0.83, 0.50, 0.80, 0.84, 0.65, 1.20, 1.22],
				[1.18, 0.79, 0.26, 0.82, 0.51, 0.79, 0.84, 0.72, 0.98, 1.00],
				[1.70, 0.76, 0.28, 0.80, 0.52, 0.77, 0.80, 0.76, 0.86, 0.87],
				[2.06, 0.72, 0.32, 0.76, 0.50, 0.73, 0.74, 0.70, 0.78, 0.79],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "rear_window", "deck"],
			"wheels": [[-1.15, 0.76], [1.15, 0.77]],
			"wheel_r": 0.32, "wheel_w": 0.20, "wheel_style": "steel", "wheel_color": Color("c8ccd2"),
			"stripe_w": 0.14,
			"door_z": 0.55,
			"parts": [
				{"t": "arches", "lip": 0.045, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.60, "y": 0.54, "r": 0.105, "depth": 0.04},
				{"t": "grille", "style": "slats", "w": 0.42, "y0": 0.36, "y1": 0.47, "slats": 2, "slat_color": Color("3a3a40")},
				{"t": "bumper", "end": "front", "y": 0.34, "h": 0.055, "d": 0.08, "w": 0.74, "wrap": 0.12, "gap": 0.20},
				{"t": "bumper", "end": "rear", "y": 0.36, "h": 0.06, "d": 0.08, "w": 0.72, "wrap": 0.12},
				{"t": "hood_scoop", "z": -1.72, "l": 1.05, "w": 0.30, "h": 0.035, "opening": false},
				{"t": "mirrors", "z": -0.42, "y": 0.82, "x": 0.82},
				{"t": "exhaust", "style": "dual", "x": 0.45, "y": 0.32, "r": 0.045},
			],
		},
		"pinwheel": {
			"rings": [
				[-2.14, 0.68, 0.28, 0.74, 0.38, 0.72, 0.46, 0.64, 0.50, 0.54],
				[-1.86, 0.78, 0.24, 0.82, 0.40, 0.80, 0.54, 0.72, 0.58, 0.62],
				[-1.21, 0.82, 0.22, 0.86, 0.43, 0.84, 0.64, 0.76, 0.70, 0.74],
				[-0.45, 0.83, 0.22, 0.87, 0.45, 0.85, 0.72, 0.74, 0.78, 0.82],
				[0.25, 0.83, 0.22, 0.87, 0.46, 0.84, 0.76, 0.62, 1.14, 1.18],
				[0.75, 0.83, 0.23, 0.87, 0.47, 0.84, 0.78, 0.64, 1.12, 1.16],
				[1.20, 0.82, 0.24, 0.86, 0.48, 0.83, 0.80, 0.72, 0.96, 0.99],
				[1.65, 0.79, 0.26, 0.83, 0.49, 0.81, 0.78, 0.78, 0.86, 0.89],
				[2.12, 0.75, 0.30, 0.79, 0.48, 0.77, 0.72, 0.72, 0.78, 0.81],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "fastback", "deck"],
			"wheels": [[-1.21, 0.79], [1.21, 0.80]],
			"wheel_r": 0.30, "wheel_w": 0.23, "wheel_style": "star", "wheel_spokes": 5, "wheel_color": Color("d4d8de"),
			"stripe_w": 0.12,
			"door_z": 0.48,
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.018},
				{"t": "lamps", "style": "popup", "x": 0.55, "z": -1.78, "w": 0.24, "l": 0.30, "h": 0.10},
				{"t": "grille", "style": "slot", "w": 0.58, "y0": 0.25, "y1": 0.35},
				{"t": "airdam", "y0": 0.18, "y1": 0.26, "w": 0.78, "d": 0.06},
				{"t": "side_stripe", "z0": -2.02, "z1": -1.65, "y0": 0.30, "y1": 0.37, "color": Color("26262b")},
				{"t": "side_stripe", "z0": -0.78, "z1": 0.78, "y0": 0.30, "y1": 0.37, "color": Color("26262b")},
				{"t": "side_stripe", "z0": 1.65, "z1": 2.02, "y0": 0.30, "y1": 0.37, "color": Color("26262b")},
				{"t": "mirrors", "z": -0.36, "y": 0.80, "x": 0.84, "color": Color("26262b")},
				{"t": "rear_grille", "w": 0.76, "y0": 0.48, "y1": 0.70},
				{"t": "wing", "style": "ducktail", "z": 2.10, "l": 0.28, "h": 0.05, "color": "body"},
				{"t": "exhaust", "style": "dual", "x": 0.46, "y": 0.30, "r": 0.043},
			],
		},
		"whimbrel": {
			"rings": [
				[-1.98, 0.62, 0.25, 0.68, 0.34, 0.66, 0.42, 0.58, 0.46, 0.49],
				[-1.68, 0.72, 0.21, 0.76, 0.36, 0.74, 0.50, 0.66, 0.54, 0.57],
				[-1.16, 0.77, 0.20, 0.80, 0.40, 0.78, 0.58, 0.70, 0.64, 0.67],
				[-0.46, 0.78, 0.20, 0.81, 0.42, 0.79, 0.64, 0.68, 0.72, 0.75],
				[0.16, 0.78, 0.20, 0.81, 0.43, 0.78, 0.68, 0.56, 1.08, 1.11],
				[0.60, 0.77, 0.21, 0.80, 0.44, 0.77, 0.70, 0.58, 1.06, 1.09],
				[1.05, 0.76, 0.23, 0.79, 0.45, 0.76, 0.72, 0.66, 0.92, 0.95],
				[1.52, 0.74, 0.25, 0.77, 0.46, 0.74, 0.72, 0.70, 0.82, 0.85],
				[1.96, 0.72, 0.28, 0.75, 0.46, 0.73, 0.68, 0.68, 0.76, 0.78],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "fastback", "fastback", "deck"],
			"wheels": [[-1.16, 0.74], [1.16, 0.75]],
			"wheel_r": 0.285, "wheel_w": 0.19, "wheel_style": "star", "wheel_spokes": 5, "wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"door_z": 0.38,
			"extra": _whimbrel_extra,
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.015},
				{"t": "lamps", "style": "popup", "x": 0.50, "z": -1.62, "w": 0.22, "l": 0.28, "h": 0.09},
				{"t": "grille", "style": "slot", "w": 0.50, "y0": 0.24, "y1": 0.33},
				{"t": "airdam", "y0": 0.17, "y1": 0.24, "w": 0.70, "d": 0.05},
				{"t": "side_intake", "z0": 0.55, "z1": 0.98, "y0": 0.42, "y1": 0.66, "taper": 0.25},
				{"t": "mirrors", "z": -0.34, "y": 0.74, "x": 0.79, "color": Color("26262b")},
				{"t": "rear_grille", "w": 0.70, "y0": 0.46, "y1": 0.64},
				{"t": "airdam", "end": "rear", "y0": 0.22, "y1": 0.30, "w": 0.72, "d": 0.05},
				{"t": "exhaust", "style": "center", "y": 0.28, "r": 0.04},
			],
		},
	}


static func _whimbrel_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var stations := [0.60, 1.05, 1.52]
	for side: float in [-1.0, 1.0]:
		for i in stations.size() - 1:
			var za := float(stations[i])
			var zb := float(stations[i + 1])
			var ra := CarModel._ring_at(rings, za)
			var rb := CarModel._ring_at(rings, zb)
			var ia := lerpf(0.22, 0.30, float(i) / 2.0)
			var ib := lerpf(0.22, 0.30, float(i + 1) / 2.0)
			var oa := float(ra[7]) - 0.015
			var ob := float(rb[7]) - 0.015
			mb.quad(
				Vector3(side * ia, CarModel._top_y(ra, ia) + 0.014, za),
				Vector3(side * oa, CarModel._top_y(ra, oa) + 0.014, za),
				Vector3(side * ob, CarModel._top_y(rb, ob) + 0.014, zb),
				Vector3(side * ib, CarModel._top_y(rb, ib) + 0.014, zb),
				c.body
			)
			mb.quad(
				Vector3(side * (ia - 0.025), CarModel._top_y(ra, ia - 0.025) + 0.016, za),
				Vector3(side * ia, CarModel._top_y(ra, ia) + 0.016, za),
				Vector3(side * ib, CarModel._top_y(rb, ib) + 0.016, zb),
				Vector3(side * (ib - 0.025), CarModel._top_y(rb, ib - 0.025) + 0.016, zb),
				c.dark
			)


static func specs() -> Array:
	return [
		{
			"id": "kitsune", "name": "Kitsune", "model": "kitsune",
			"blurb": "Long bonnet, short cabin and a lively rear end. Made for sweeping roads.",
			"top_speed": 74.0, "accel": 9.4, "accel_curve": 1.5, "grip": 21.6,
			"drift_grip": 0.84, "drift_angle": 29.0, "drift_carry": 0.7, "yaw_response": 12.2,
			"wheelbase": 2.30, "mass": 1000.0, "gears": 4,
			"stat_speed": 3, "stat_accel": 3, "stat_grip": 3, "stat_drift": 5,
			"engine_kind": "i4", "engine_pitch": 1.0,
			"liveries": [
				[Color("b85c38"), Color("e6d8b8"), Color("e6d8b8"), Color("2a2521")],
				[Color("6b7350"), Color("e8e2cf"), Color("e8e2cf"), Color("252b22")],
				[Color("d0a52e"), Color("3a2c2a"), Color("f0e8d4"), Color("2a2521")],
				[Color("5b7280"), Color("d9c7a2"), Color("f0e8d4"), Color("22313a")],
			],
		},
		{
			"id": "pinwheel", "name": "Pinwheel", "model": "pinwheel",
			"blurb": "Low nose, hidden lamps and a smooth fastback. Quietly quick until the bend.",
			"top_speed": 75.0, "accel": 9.6, "accel_curve": 1.45, "grip": 22.4,
			"drift_grip": 0.85, "drift_angle": 29.0, "drift_carry": 0.7, "yaw_response": 12.8,
			"wheelbase": 2.42, "mass": 1000.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 4, "stat_drift": 5,
			"engine_kind": "v6", "engine_pitch": 1.4,
			"liveries": [
				[Color("c7c9c4"), Color("6d2735"), Color("efe8d6"), Color("252329")],
				[Color("285b5b"), Color("d8c69c"), Color("efe8d6"), Color("1d3333")],
				[Color("e0d6bd"), Color("9a4b32"), Color("9a4b32"), Color("f4eddd")],
				[Color("57445f"), Color("9fb6bd"), Color("f4eddd"), Color("2b2430")],
			],
		},
		{
			"id": "whimbrel", "name": "Whimbrel", "model": "whimbrel",
			"blurb": "Smallest car in the field, with a mid-mounted engine and a firm, planted ride.",
			"top_speed": 70.0, "accel": 9.8, "accel_curve": 1.4, "grip": 23.4,
			"drift_grip": 0.86, "drift_angle": 27.0, "drift_carry": 0.7, "yaw_response": 13.2,
			"wheelbase": 2.32, "mass": 950.0, "gears": 5,
			"stat_speed": 2, "stat_accel": 4, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.15,
			"liveries": [
				[Color("b9c46a"), Color("2e4436"), Color("f1ead8"), Color("26332a")],
				[Color("2f5fa3"), Color("e28a3c"), Color("f1ead8"), Color("1e304d")],
				[Color("e5e1d5"), Color("3b3f46"), Color("3b3f46"), Color("f4f0e5")],
				[Color("d98e72"), Color("285b5b"), Color("f1ead8"), Color("4a2f2a")],
			],
		},
	]
