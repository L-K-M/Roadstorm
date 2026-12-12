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
		"blackout": {
			"rings": [
				[-2.50, 0.88, 0.28, 0.92, 0.48, 0.91, 0.78, 0.85, 0.82, 0.83],
				[-2.30, 0.91, 0.26, 0.95, 0.48, 0.94, 0.82, 0.87, 0.86, 0.88],
				[-1.42, 0.92, 0.25, 0.95, 0.49, 0.94, 0.86, 0.87, 0.90, 0.92],
				[-0.38, 0.92, 0.25, 0.95, 0.50, 0.94, 0.89, 0.86, 0.93, 0.94],
				[0.22, 0.92, 0.25, 0.95, 0.50, 0.92, 0.91, 0.72, 1.35, 1.37],
				[1.12, 0.92, 0.26, 0.95, 0.50, 0.92, 0.91, 0.72, 1.35, 1.37],
				[1.46, 0.92, 0.27, 0.95, 0.51, 0.94, 0.89, 0.86, 0.94, 0.95],
				[2.48, 0.89, 0.30, 0.93, 0.50, 0.92, 0.86, 0.85, 0.91, 0.92],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.42, 0.83], [1.32, 0.84]],
			"wheel_r": 0.33, "wheel_w": 0.25, "wheel_style": "disc",
			"wheel_color": Color("6a6e76"),
			"stripe_w": 0.0,
			"tail": "bar",
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.045, "out": 0.02},
				{"t": "lamps", "style": "rect", "x": 0.86, "w": 0.16, "h": 0.12, "y": 0.72},
				{"t": "lamps", "style": "rect", "x": 0.66, "w": 0.16, "h": 0.12, "y": 0.72},
				{"t": "grille", "style": "slats", "w": 0.44, "y0": 0.50, "y1": 0.74, "slats": 5, "slat_color": Color("3a3d45")},
				{"t": "bumper", "y": 0.38, "h": 0.09, "d": 0.08, "w": 0.92, "wrap": 0.12, "color": Color("24262c")},
				{"t": "bumper", "end": "rear", "y": 0.40, "h": 0.09, "d": 0.08, "w": 0.93, "wrap": 0.12, "color": Color("24262c")},
				{"t": "hood_scoop", "z": -1.70, "l": 1.10, "w": 0.48, "h": 0.04, "opening": false},
				{"t": "mirrors", "z": -0.28, "y": 0.94, "x": 0.93},
				{"t": "wing", "style": "ducktail", "z": 2.46, "l": 0.22, "h": 0.06, "color": "body"},
				{"t": "exhaust", "style": "dual", "x": 0.56, "y": 0.28},
			],
		},
		"hammerhead": {
			"rings": [
				[-2.26, 0.62, 0.23, 0.68, 0.36, 0.66, 0.48, 0.58, 0.50, 0.51],
				[-1.92, 0.82, 0.21, 0.88, 0.40, 0.86, 0.60, 0.76, 0.64, 0.65],
				[-1.24, 0.87, 0.20, 0.91, 0.44, 0.89, 0.70, 0.78, 0.76, 0.78],
				[-0.35, 0.87, 0.20, 0.91, 0.46, 0.88, 0.77, 0.78, 0.82, 0.84],
				[0.38, 0.87, 0.20, 0.91, 0.47, 0.86, 0.80, 0.62, 1.16, 1.18],
				[0.88, 0.87, 0.21, 0.91, 0.48, 0.86, 0.80, 0.62, 1.15, 1.17],
				[1.92, 0.86, 0.24, 0.90, 0.49, 0.87, 0.79, 0.74, 0.86, 0.88],
				[2.20, 0.80, 0.28, 0.86, 0.49, 0.84, 0.78, 0.75, 0.84, 0.85],
			],
			"sections": ["nose", "hood", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.24, 0.80], [1.20, 0.82]],
			"wheel_r": 0.32, "wheel_w": 0.26, "wheel_style": "turbine", "wheel_spokes": 10,
			"wheel_color": Color("d4d8de"),
			"stripe_w": 0.0,
			"number": "hood",
			"tail": "quad",
			"extra": _hammerhead_extra,
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.015},
				{"t": "lamps", "style": "popup", "x": 0.54, "z": -1.82, "w": 0.26, "l": 0.28, "h": 0.10},
				{"t": "grille", "style": "slot", "w": 0.38, "y0": 0.26, "y1": 0.36},
				{"t": "airdam", "y0": 0.15, "y1": 0.24, "w": 0.62, "d": 0.08},
				{"t": "strakes", "z0": -0.84, "z1": -0.46, "y0": 0.34, "y1": 0.56, "n": 3, "d": 0.03},
				{"t": "mirrors", "z": -0.24, "y": 0.82, "x": 0.88},
				{"t": "wing", "style": "ducktail", "z": 2.18, "l": 0.26, "h": 0.07, "color": "body"},
				{"t": "exhaust", "style": "quad", "x": 0.38, "y": 0.26, "r": 0.04},
			],
		},
		"boomslang": {
			"rings": [
				[-2.24, 0.72, 0.22, 0.80, 0.36, 0.78, 0.50, 0.68, 0.54, 0.55],
				[-1.92, 0.88, 0.20, 0.94, 0.42, 0.92, 0.62, 0.80, 0.68, 0.70],
				[-1.24, 0.92, 0.19, 0.97, 0.46, 0.95, 0.72, 0.82, 0.78, 0.80],
				[-0.22, 0.92, 0.19, 0.97, 0.48, 0.95, 0.78, 0.82, 0.82, 0.82],
				[0.92, 0.92, 0.20, 0.98, 0.50, 0.96, 0.82, 0.82, 0.82, 0.82],
				[1.45, 0.93, 0.22, 0.98, 0.52, 0.95, 0.84, 0.82, 0.88, 0.90],
				[2.20, 0.84, 0.28, 0.90, 0.52, 0.86, 0.80, 0.76, 0.84, 0.85],
			],
			"sections": ["nose", "hood", "hood", "cockpit", "deck", "deck"],
			"wheels": [[-1.24, 0.84], [1.20, 0.86]],
			"wheel_r": 0.34, "wheel_w": 0.30, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"bare": true,
			"tail": "rect",
			"extra": _boomslang_extra,
			"parts": [
				{"t": "arches", "lip": 0.045, "out": 0.02},
				{"t": "lamps", "style": "rect", "x": 0.74, "w": 0.26, "h": 0.09, "y": 0.48},
				{"t": "grille", "style": "slot", "w": 0.42, "y0": 0.24, "y1": 0.36},
				{"t": "hood_vents", "z0": -1.45, "z1": -0.85, "x": 0.0, "w": 0.62, "n": 3},
				{"t": "cockpit", "style": "race", "screen": 0.28, "rake": 0.28},
				{"t": "side_pipes", "z0": -0.82, "z1": 0.82, "y": 0.22, "r": 0.055},
				{"t": "mirrors", "z": -0.14, "y": 0.84, "x": 0.96},
				{"t": "rear_grille", "w": 0.74, "y0": 0.54, "y1": 0.74},
			],
		},
	}


static func _hammerhead_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var z0 := 0.62
	var z1 := 0.86
	var ra := CarModel._ring_at(m.rings, z0)
	var rb := CarModel._ring_at(m.rings, z1)
	for side: float in [-1.0, 1.0]:
		var xa := side * float(ra[7])
		var xb := side * float(rb[7])
		mb.quad(Vector3(0.0, float(ra[9]) + 0.012, z0), Vector3(xa, float(ra[8]) + 0.012, z0),
			Vector3(xb, float(rb[8]) + 0.012, z1), Vector3(0.0, float(rb[9]) + 0.012, z1), c.dark)


static func _boomslang_extra(mb: MeshBuilder, _m: Dictionary, c: Dictionary) -> void:
	var hoop_z := 1.00
	var col: Color = c.body
	for side: float in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.76, 1.00, hoop_z), Vector3(0.10, 0.38, 0.16), col, col.lightened(0.1), false)
	mb.box(Vector3(0.0, 1.18, hoop_z), Vector3(1.62, 0.10, 0.16), col, col.lightened(0.12), false)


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
		{
			"id": "blackout", "name": "Blackout", "model": "blackout",
			"blurb": "Boxy turbocharged coupe. Hard off the line and plain as iron.",
			"top_speed": 80.0, "accel": 10.4, "accel_curve": 1.6, "grip": 21.0,
			"drift_grip": 0.80, "drift_angle": 24.0, "drift_carry": 0.6, "yaw_response": 10.0,
			"wheelbase": 2.74, "mass": 1500.0, "gears": 4,
			"stat_speed": 4, "stat_accel": 4, "stat_grip": 2, "stat_drift": 3,
			"engine_kind": "v6", "engine_pitch": 0.8,
			"liveries": [
				[Color("1b1d22"), Color("3a3d45"), Color("e8dfc8"), Color("1a1a1a")],
				[Color("2e323a"), Color("1b1d22"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("434852"), Color("1b1d22"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8292e"), Color("1b1d22"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "hammerhead", "name": "Hammerhead", "model": "hammerhead",
			"blurb": "Low wedge fastback. Flat through quick bends with long-legged pace.",
			"top_speed": 83.0, "accel": 9.6, "accel_curve": 1.85, "grip": 21.8,
			"drift_grip": 0.81, "drift_angle": 25.0, "drift_carry": 0.6, "yaw_response": 11.0,
			"wheelbase": 2.44, "mass": 1450.0, "gears": 4,
			"stat_speed": 5, "stat_accel": 3, "stat_grip": 3, "stat_drift": 3,
			"engine_kind": "v8", "engine_pitch": 0.9,
			"liveries": [
				[Color("9cb2c4"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e3d6"), Color("a82e30"), Color("a82e30"), Color("f4f1ea")],
				[Color("20595c"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("9e2629"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "boomslang", "name": "Boomslang", "model": "boomslang",
			"blurb": "Wide open roadster. Huge torque, wide tyres and a wild rear end.",
			"top_speed": 84.0, "accel": 10.6, "accel_curve": 1.75, "grip": 20.4,
			"drift_grip": 0.79, "drift_angle": 28.0, "drift_carry": 0.7, "yaw_response": 10.2,
			"wheelbase": 2.44, "mass": 1500.0, "gears": 6,
			"stat_speed": 5, "stat_accel": 4, "stat_grip": 1, "stat_drift": 5,
			"engine_kind": "v8", "engine_pitch": 0.65,
			"liveries": [
				[Color("d9a826"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("23523b"), Color("c8ccd2"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("c45424"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("4d2842"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
