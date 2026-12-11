extends RefCounted
## Grand tourers, roadsters, fastbacks and muscle cars of the 1950s to the early 1990s.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"caracal": {
			"rings": [
				[-2.22, 0.50, 0.34, 0.56, 0.44, 0.54, 0.52, 0.42, 0.56, 0.57],
				[-1.95, 0.66, 0.28, 0.72, 0.44, 0.68, 0.58, 0.52, 0.64, 0.66],
				[-1.27, 0.78, 0.26, 0.82, 0.48, 0.78, 0.66, 0.60, 0.72, 0.75],
				[-0.35, 0.80, 0.24, 0.83, 0.50, 0.80, 0.74, 0.66, 0.80, 0.82],
				[0.55, 0.80, 0.24, 0.83, 0.50, 0.80, 0.76, 0.68, 0.80, 0.81],
				[1.17, 0.80, 0.26, 0.83, 0.52, 0.80, 0.78, 0.64, 0.84, 0.85],
				[1.85, 0.74, 0.30, 0.78, 0.52, 0.72, 0.72, 0.56, 0.76, 0.77],
				[2.23, 0.60, 0.36, 0.66, 0.50, 0.60, 0.62, 0.46, 0.64, 0.65],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "deck", "deck", "deck"],
			"wheels": [[-1.27, 0.74], [1.17, 0.74]],
			"wheel_r": 0.32, "wheel_w": 0.2, "wheel_style": "wire", "wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"bare": true,
			"tail": "round",
			"extra": _caracal_extra,
			"parts": [
				{"t": "arches", "lip": 0.045},
				{"t": "fender_tubes", "x": 0.6, "w": 0.24, "z0": -2.12, "z1": -0.9, "h": 0.07, "r": 0.085},
				{"t": "grille", "style": "oval", "w": 0.32, "y0": 0.38, "y1": 0.5},
				{"t": "bumper", "y": 0.4, "h": 0.05, "d": 0.07, "w": 0.66, "wrap": 0.1, "gap": 0.3},
				{"t": "hood_scoop", "z": -1.3, "l": 0.8, "w": 0.3, "h": 0.04, "opening": false},
				{"t": "cockpit", "style": "touring", "screen": 0.3, "rake": 0.2},
				{"t": "side_pipes", "z0": -0.95, "z1": 1.0, "r": 0.04},
				{"t": "exhaust", "style": "center", "y": 0.38},
			],
		},
	}


## A chrome strip along the top of the doors.
static func _caracal_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var z0 := -0.3
	var z1 := 0.5
	var ra := CarModel._ring_at(m.rings, z0)
	var rb := CarModel._ring_at(m.rings, z1)
	for side: float in [-1.0, 1.0]:
		mb.quad(Vector3(side * (float(ra[5]) + 0.01), float(ra[6]) - 0.03, z0), Vector3(side * (float(ra[5]) + 0.01), float(ra[6]), z0),
			Vector3(side * (float(rb[5]) + 0.01), float(rb[6]), z1), Vector3(side * (float(rb[5]) + 0.01), float(rb[6]) - 0.03, z1), c.chrome)


static func specs() -> Array:
	return [
		{
			"id": "caracal", "name": "Caracal", "model": "caracal",
			"blurb": "Long-bonnet roadster. Light, rev-happy and always sideways.",
			"top_speed": 76.0, "accel": 9.6, "grip": 21.0, "drift_grip": 0.85, "drift_angle": 30.0,
			"drift_carry": 0.7, "yaw_response": 12.5, "wheelbase": 2.44, "mass": 1150.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 3, "stat_drift": 5,
			"engine_kind": "v6", "engine_pitch": 0.85,
			"liveries": [
				[Color("9fb4c8"), Color("1a1a24"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b3262b"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1f4a34"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("1a1a24"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
