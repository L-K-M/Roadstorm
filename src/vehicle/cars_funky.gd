extends RefCounted
## Oddities: a bug with its engine on show, a bubble car, a three-wheeler,
## an amphibious car and a city car with a V8.
## Each is an original low-poly design in the spirit of the period's shapes.


static func models() -> Dictionary:
	return {
		"weevil": {
			"rings": [
				[-1.95, 0.50, 0.30, 0.60, 0.42, 0.58, 0.56, 0.46, 0.60, 0.63],
				[-1.60, 0.68, 0.26, 0.78, 0.42, 0.75, 0.64, 0.60, 0.70, 0.74],
				[-0.95, 0.74, 0.24, 0.80, 0.44, 0.78, 0.72, 0.64, 0.80, 0.85],
				[-0.45, 0.75, 0.24, 0.80, 0.46, 0.78, 0.80, 0.64, 1.22, 1.30],
				[0.45, 0.75, 0.24, 0.80, 0.46, 0.78, 0.82, 0.64, 1.26, 1.34],
				[1.05, 0.74, 0.25, 0.79, 0.46, 0.77, 0.80, 0.62, 1.14, 1.20],
				[1.60, 0.70, 0.28, 0.76, 0.46, 0.74, 0.72, 0.58, 0.80, 0.84],
				[1.95, 0.60, 0.34, 0.68, 0.46, 0.66, 0.62, 0.52, 0.66, 0.68],
			],
			"sections": ["nose", "hood", "windshield", "roof", "rear_window", "deck", "deck"],
			"wheels": [[-1.20, 0.70], [1.20, 0.70]],
			"wheel_r": 0.31, "wheel_w": 0.21, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"number": "hood",
			"tail": "round",
			"overhang": 0.50,
			"extra": _weevil_extra,
			"parts": [
				{"t": "arches", "lip": 0.04, "out": 0.015},
				{"t": "lamps", "style": "round", "x": 0.52, "y": 0.49, "r": 0.085, "depth": 0.04},
				{"t": "grille", "style": "slot", "w": 0.30, "y0": 0.34, "y1": 0.42},
				{"t": "bumper", "y": 0.31, "h": 0.07, "d": 0.08, "w": 0.58, "wrap": 0.10},
				{"t": "rear_grille", "w": 0.52, "y0": 0.40, "y1": 0.60, "n": 2},
				{"t": "mirrors", "z": -0.80, "y": 0.84, "x": 0.82},
				{"t": "exhaust", "style": "dual", "x": 0.40, "y": 0.36, "r": 0.05},
			],
		},
		"goldfish": {
			"rings": [
				[-1.15, 0.36, 0.28, 0.44, 0.40, 0.42, 0.52, 0.34, 0.56, 0.58],
				[-0.85, 0.50, 0.24, 0.60, 0.40, 0.58, 0.60, 0.46, 0.66, 0.69],
				[-0.40, 0.56, 0.22, 0.62, 0.42, 0.60, 0.70, 0.48, 1.16, 1.28],
				[0.40, 0.56, 0.22, 0.62, 0.42, 0.60, 0.70, 0.48, 1.20, 1.30],
				[0.85, 0.50, 0.24, 0.58, 0.40, 0.56, 0.62, 0.44, 0.72, 0.76],
				[1.15, 0.34, 0.30, 0.42, 0.40, 0.40, 0.50, 0.30, 0.54, 0.56],
			],
			"sections": ["nose", "windshield", "rear_window", "rear_window", "deck"],
			"wheels": [[-0.85, 0.50], [0.85, 0.50]],
			"wheel_r": 0.22, "wheel_w": 0.12, "wheel_style": "steel",
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"number": "none",
			"tail": "round",
			"parts": [
				{"t": "arches", "lip": 0.03, "out": 0.01},
				{"t": "lamps", "style": "round", "x": 0.26, "y": 0.45, "r": 0.06, "depth": 0.03},
				{"t": "grille", "style": "slot", "w": 0.16, "y0": 0.32, "y1": 0.37},
				{"t": "bumper", "y": 0.30, "h": 0.04, "d": 0.05, "w": 0.40, "wrap": 0.06},
				{"t": "exhaust", "style": "center", "y": 0.30, "r": 0.03},
			],
		},
		"mudskipper": {
			"rings": [
				[-2.15, 0.30, 0.36, 0.42, 0.46, 0.40, 0.56, 0.30, 0.60, 0.62],
				[-1.75, 0.58, 0.28, 0.68, 0.42, 0.66, 0.62, 0.52, 0.68, 0.72],
				[-1.00, 0.70, 0.24, 0.78, 0.42, 0.76, 0.74, 0.60, 0.82, 0.86],
				[-0.45, 0.72, 0.24, 0.78, 0.44, 0.76, 0.82, 0.62, 1.34, 1.40],
				[0.55, 0.72, 0.24, 0.78, 0.44, 0.76, 0.84, 0.62, 1.38, 1.44],
				[1.10, 0.70, 0.26, 0.76, 0.46, 0.74, 0.84, 0.58, 1.00, 1.04],
				[1.75, 0.60, 0.32, 0.68, 0.46, 0.66, 0.70, 0.50, 0.74, 0.76],
				[2.15, 0.34, 0.40, 0.42, 0.48, 0.40, 0.56, 0.30, 0.60, 0.62],
			],
			"sections": ["nose", "hood", "windshield", "roof", "rear_window", "deck", "deck"],
			"wheels": [[-1.02, 0.66], [1.02, 0.66]],
			"wheel_r": 0.28, "wheel_w": 0.16, "wheel_style": "steel",
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"lower": Color("e8e4d8"),
			"number": "none",
			"tail": "round",
			"overhang": 0.25,
			"extra": _mudskipper_extra,
			"parts": [
				{"t": "arches", "lip": 0.035, "out": 0.01},
				{"t": "lamps", "style": "round", "x": 0.36, "y": 0.50, "r": 0.07, "depth": 0.03},
				{"t": "grille", "style": "slot", "w": 0.18, "y0": 0.40, "y1": 0.46},
				{"t": "mirrors", "z": -0.40, "y": 0.90, "x": 0.82},
				{"t": "exhaust", "style": "dual", "x": 0.24, "y": 0.46, "r": 0.04},
			],
		},
		"tadpole": {
			"rings": [
				[-1.72, 0.34, 0.34, 0.40, 0.46, 0.38, 0.62, 0.30, 0.68, 0.70],
				[-1.40, 0.42, 0.30, 0.50, 0.44, 0.48, 0.66, 0.38, 0.72, 0.75],
				[-0.55, 0.50, 0.28, 0.58, 0.44, 0.56, 0.70, 0.46, 0.76, 0.79],
				[-0.10, 0.58, 0.26, 0.64, 0.44, 0.62, 0.74, 0.50, 1.20, 1.25],
				[0.70, 0.58, 0.26, 0.64, 0.44, 0.62, 0.74, 0.50, 1.20, 1.25],
				[1.20, 0.46, 0.28, 0.52, 0.44, 0.50, 0.70, 0.40, 0.82, 0.86],
				[1.71, 0.16, 0.34, 0.20, 0.44, 0.18, 0.54, 0.14, 0.58, 0.60],
			],
			"sections": ["nose", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-0.98, 0.62]],
			"wheel_r": 0.25, "wheel_w": 0.13, "wheel_style": "steel",
			"wheel_color": Color("d8dce2"),
			"stripe_w": 0.0,
			"bare": true,
			"tail": "rect",
			"extra": _tadpole_extra,
			"parts": [
				{"t": "arms", "axles": [0], "y": 0.20, "up": 0.16, "spread": 0.16},
				{"t": "grille", "style": "slats", "w": 0.22, "y0": 0.40, "y1": 0.62, "slats": 3},
				{"t": "mirrors", "z": -0.30, "y": 0.80, "x": 0.68},
				{"t": "exhaust", "style": "dual", "x": 0.14, "y": 0.44, "r": 0.035},
			],
		},
		"chili": {
			"rings": [
				[-1.55, 0.58, 0.28, 0.66, 0.40, 0.64, 0.58, 0.56, 0.62, 0.64],
				[-1.25, 0.64, 0.26, 0.72, 0.42, 0.70, 0.64, 0.62, 0.70, 0.72],
				[-0.62, 0.66, 0.25, 0.72, 0.44, 0.70, 0.70, 0.62, 0.76, 0.78],
				[-0.22, 0.66, 0.25, 0.72, 0.45, 0.70, 0.74, 0.58, 1.22, 1.26],
				[0.70, 0.68, 0.25, 0.74, 0.46, 0.72, 0.74, 0.58, 1.22, 1.26],
				[1.05, 0.70, 0.26, 0.76, 0.47, 0.74, 0.72, 0.62, 0.90, 0.94],
				[1.50, 0.62, 0.30, 0.70, 0.46, 0.68, 0.60, 0.58, 0.66, 0.68],
			],
			"sections": ["nose", "hood", "windshield", "roof", "rear_window", "deck"],
			"wheels": [[-1.02, 0.62], [1.02, 0.64]],
			"wheel_r": 0.26, "wheel_w": 0.22, "wheel_style": "star", "wheel_spokes": 5,
			"wheel_color": Color("6a6e76"),
			"stripe_w": 0.24,
			"tail": "rect",
			"extra": _chili_extra,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.05, "out": 0.03},
				{"t": "lamps", "style": "round", "x": 0.50, "y": 0.49, "r": 0.07, "depth": 0.03},
				{"t": "grille", "style": "slot", "w": 0.26, "y0": 0.34, "y1": 0.44},
				{"t": "bumper", "y": 0.30, "h": 0.05, "d": 0.06, "w": 0.62, "wrap": 0.08},
				{"t": "bumper", "end": "rear", "y": 0.32, "h": 0.05, "d": 0.06, "w": 0.66, "wrap": 0.08},
				{"t": "side_pipes", "z0": -0.55, "z1": 0.70, "y": 0.22, "r": 0.05},
				{"t": "mirrors", "z": -0.35, "y": 0.78, "x": 0.74},
				{"t": "exhaust", "style": "dual", "x": 0.30, "y": 0.32, "r": 0.04},
			],
		},
	}


## The flat-six hangs out of the tail: block, fan shroud, six trumpets, gearbox.
static func _weevil_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var z := float(m.rings[m.rings.size() - 1][0])
	var alloy := Color("8a8f98")
	var dark := Color("3a3d45")
	var chrome: Color = c.chrome
	mb.box(Vector3(0.0, 0.47, z + 0.16), Vector3(0.58, 0.30, 0.36), alloy, alloy.lightened(0.12), false)
	mb.box(Vector3(0.0, 0.34, z + 0.38), Vector3(0.26, 0.22, 0.22), dark, dark.lightened(0.1), false)
	CarModel._octagon(mb, Vector3(0.0, 0.47, z + 0.345), 0.15, dark)
	CarModel._octagon(mb, Vector3(0.0, 0.47, z + 0.352), 0.07, chrome)
	for side: float in [-1.0, 1.0]:
		for i in 3:
			mb.cylinder(Vector3(side * 0.20, 0.62, z + 0.06 + float(i) * 0.11), 0.035, 0.11, 6, chrome, chrome.lightened(0.2))


## A propeller and a rudder on the stern.
static func _mudskipper_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var z := float(m.rings[m.rings.size() - 1][0])
	var chrome: Color = c.chrome
	var light := chrome.lightened(0.2)
	mb.box(Vector3(0.0, 0.40, z + 0.05), Vector3(0.06, 0.06, 0.12), chrome, light, false)
	mb.box(Vector3(0.0, 0.40, z + 0.10), Vector3(0.30, 0.05, 0.02), chrome, light, false)
	mb.box(Vector3(0.0, 0.40, z + 0.10), Vector3(0.05, 0.30, 0.02), chrome, light, false)
	mb.box(Vector3(0.0, 0.46, z + 0.17), Vector3(0.02, 0.26, 0.14), c.body, (c.body as Color).lightened(0.1), false)


## The wings and lamps over the two front wheels, and the single rear wheel,
## which is drawn with the body so that it sits on the centre line.
static func _tadpole_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var body: Color = c.body
	var top := body.lightened(0.1)
	var chrome: Color = c.chrome
	var wheel: Array = m.wheels[0]
	var wz := float(wheel[0])
	var wx := float(wheel[1])
	var r := float(m.get("wheel_r", 0.34))
	for side: float in [-1.0, 1.0]:
		var xi := side * (wx - 0.09)
		var xo := side * (wx + 0.09)
		var zf := wz - r - 0.10
		var zr := wz + r + 0.06
		mb.hexahedron([
			Vector3(xi, r * 2.0 + 0.01, zf), Vector3(xo, r * 2.0 + 0.01, zf), Vector3(xo, r * 2.0 + 0.03, zr), Vector3(xi, r * 2.0 + 0.03, zr),
			Vector3(xi + side * 0.02, r * 2.0 + 0.08, zf + 0.04), Vector3(xo - side * 0.02, r * 2.0 + 0.08, zf + 0.04),
			Vector3(xo - side * 0.04, r * 2.0 + 0.05, zr), Vector3(xi + side * 0.02, r * 2.0 + 0.05, zr),
		], body, top, true)
		CarModel._round_lamp(mb, c, Vector3(side * wx, r * 2.0 - 0.02, zf - 0.03), 0.075, 0.04, chrome)
	var centre := Vector3(0.0, r, wz + 2.13)
	var hw := 0.06
	var tyre := Color("26262a")
	for i in 8:
		var a0 := TAU * float(i) / 8.0
		var a1 := TAU * float(i + 1) / 8.0
		var d0 := Vector3(0.0, cos(a0) * r, sin(a0) * r)
		var d1 := Vector3(0.0, cos(a1) * r, sin(a1) * r)
		mb.quad(centre + d0 - Vector3(hw, 0.0, 0.0), centre + d1 - Vector3(hw, 0.0, 0.0),
			centre + d1 + Vector3(hw, 0.0, 0.0), centre + d0 + Vector3(hw, 0.0, 0.0), tyre)
		for side: float in [-1.0, 1.0]:
			var x := side * hw
			mb.tri(centre + Vector3(x, 0.0, 0.0), centre + d0 + Vector3(x, 0.0, 0.0), centre + d1 + Vector3(x, 0.0, 0.0), tyre)
			var xh := side * (hw + 0.004)
			mb.tri(centre + Vector3(xh, 0.0, 0.0), centre + d0 * 0.6 + Vector3(xh, 0.0, 0.0), centre + d1 * 0.6 + Vector3(xh, 0.0, 0.0), chrome)


## The V8's blower and eight trumpets stand out of the bonnet.
static func _chili_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var z := -0.86
	var y := CarModel._top_y(CarModel._ring_at(m.rings, z), 0.0) - 0.01
	var alloy := Color("8a8f98")
	var chrome: Color = c.chrome
	mb.box(Vector3(0.0, y + 0.07, z), Vector3(0.30, 0.16, 0.34), alloy, alloy.lightened(0.12), false)
	mb.box(Vector3(0.0, y + 0.17, z + 0.02), Vector3(0.36, 0.06, 0.30), Color("3a3d45"), Color("4a4e58"), false)
	for side: float in [-1.0, 1.0]:
		for i in 4:
			mb.cylinder(Vector3(side * 0.10, y + 0.20, z - 0.10 + float(i) * 0.08), 0.03, 0.10, 6, chrome, chrome.lightened(0.2))


static func specs() -> Array:
	return [
		{
			"id": "weevil", "name": "Weevil", "model": "weevil",
			"blurb": "A people's car with a flat-six bolted on behind. Light, quick and desperate to swap ends.",
			"top_speed": 72.0, "accel": 10.6, "accel_curve": 1.6, "grip": 22.6,
			"drift_grip": 0.82, "drift_angle": 29.0, "drift_carry": 0.72, "yaw_response": 12.4,
			"wheelbase": 2.40, "mass": 800.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 4, "stat_grip": 3, "stat_drift": 5,
			"engine_kind": "flat6", "engine_pitch": 1.0,
			"liveries": [
				[Color("d8b23a"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("5f9fb0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("c45424"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
			],
		},
		{
			"id": "goldfish", "name": "Goldfish", "model": "goldfish",
			"blurb": "Two seats under a glass bubble. Slowest thing on the grid, and the most fun to watch.",
			"top_speed": 58.0, "accel": 8.4, "accel_curve": 1.5, "grip": 23.6,
			"drift_grip": 0.86, "drift_angle": 29.0, "drift_carry": 0.7, "yaw_response": 13.5,
			"wheelbase": 1.70, "mass": 500.0, "gears": 4,
			# A shorter lock than the others: at the default the short
			# wheelbase turns tighter than the handling checks allow.
			"steer_low": 25.0,
			"stat_speed": 1, "stat_accel": 1, "stat_grip": 4, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.5,
			"liveries": [
				[Color("e2661a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("5fa8c8"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("2a5fa0"), Color("2a5fa0"), Color("f4f1ea")],
				[Color("b8242a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "mudskipper", "name": "Mudskipper", "model": "mudskipper",
			"blurb": "Boat-tailed amphibious saloon. Slow on land, and it corners like a barge.",
			"top_speed": 62.0, "accel": 8.6, "accel_curve": 1.6, "grip": 22.4,
			"drift_grip": 0.84, "drift_angle": 27.0, "yaw_response": 11.4,
			"wheelbase": 2.04, "mass": 1150.0, "gears": 4,
			"stat_speed": 1, "stat_accel": 1, "stat_grip": 3, "stat_drift": 3,
			"engine_kind": "i4", "engine_pitch": 1.2,
			"liveries": [
				[Color("2f7d8f"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("c8a23a"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("b8495a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("3f6f5a"), Color("e8dfc8"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
		{
			"id": "tadpole", "name": "Tadpole", "model": "tadpole",
			"blurb": "Three wheels and a fibreglass body. Narrow, tippy and impossible to take seriously.",
			"top_speed": 63.0, "accel": 8.8, "accel_curve": 1.5, "grip": 23.0,
			"drift_grip": 0.84, "drift_angle": 28.0, "yaw_response": 12.8,
			"wheelbase": 2.13, "mass": 600.0, "gears": 4,
			"stat_speed": 1, "stat_accel": 2, "stat_grip": 3, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.3,
			"liveries": [
				[Color("b8242a"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e0b020"), Color("22252a"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a5fa0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("e8e4d8"), Color("b8242a"), Color("b8242a"), Color("f4f1ea")],
			],
		},
		{
			"id": "chili", "name": "Chili", "model": "chili",
			"blurb": "A city car with a V8 through the bonnet. Tiny, loud and wildly overpowered.",
			"top_speed": 74.0, "accel": 11.0, "accel_curve": 1.6, "grip": 21.6,
			"drift_grip": 0.79, "drift_angle": 30.0, "drift_carry": 0.72, "yaw_response": 12.0,
			"wheelbase": 2.04, "mass": 800.0, "gears": 4,
			"stat_speed": 3, "stat_accel": 5, "stat_grip": 2, "stat_drift": 5,
			"engine_kind": "v8", "engine_pitch": 0.75,
			"liveries": [
				[Color("c4202a"), Color("1c1e24"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("1c1e24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				[Color("e0b020"), Color("1c1e24"), Color("f4f1ea"), Color("1a1a1a")],
				[Color("2a6fb0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
			],
		},
	]
