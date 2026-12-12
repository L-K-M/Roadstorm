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
				[-1.83, 0.68, 0.28, 0.73, 0.44, 0.72, 0.76, 0.67, 0.80, 0.82],
				[-1.68, 0.70, 0.25, 0.75, 0.46, 0.73, 0.81, 0.68, 0.85, 0.87],
				[-1.02, 0.70, 0.24, 0.75, 0.48, 0.74, 0.88, 0.68, 0.92, 0.94],
				[-0.50, 0.71, 0.24, 0.76, 0.48, 0.74, 0.91, 0.62, 1.35, 1.37],
				[0.44, 0.72, 0.24, 0.78, 0.48, 0.76, 0.92, 0.62, 1.35, 1.37],
				[0.90, 0.80, 0.24, 0.86, 0.50, 0.83, 0.94, 0.64, 1.34, 1.36],
				[1.05, 0.82, 0.25, 0.88, 0.52, 0.85, 0.96, 0.73, 1.11, 1.13],
				[1.70, 0.82, 0.27, 0.88, 0.54, 0.85, 0.94, 0.75, 1.00, 1.02],
				[1.83, 0.77, 0.31, 0.83, 0.54, 0.81, 0.91, 0.73, 0.95, 0.97],
			],
			"sections": ["nose", "hood", "windshield", "roof", "roof", "fastback", "engine", "deck"],
			"wheels": [[-1.21, 0.69], [1.23, 0.80]],
			"wheel_r": 0.305, "wheel_w": 0.24, "wheel_style": "turbine", "wheel_spokes": 8, "wheel_color": SILVER,
			"stripe_w": 0.14,
			"lower": DARK,
			"tail": "tall",
			"door_z": 0.86,
			"extra": _bento_extra,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.08, "out": 0.03},
				{"t": "lamps", "style": "rect", "x": 0.68, "w": 0.22, "h": 0.16, "y": 0.74},
				{"t": "grille", "style": "slats", "w": 0.42, "y0": 0.58, "y1": 0.74, "slats": 3, "slat_color": Color("3a3e44")},
				{"t": "bumper", "end": "front", "y": 0.43, "h": 0.13, "d": 0.10, "w": 0.79, "wrap": 0.20, "color": DARK},
				{"t": "airdam", "y0": 0.22, "y1": 0.35, "w": 0.77, "d": 0.09},
				{"t": "bumper", "end": "rear", "y": 0.41, "h": 0.12, "d": 0.09, "w": 0.91, "wrap": 0.22, "color": DARK},
				{"t": "hood_vents", "z0": -1.56, "z1": -1.14, "x": 0.34, "w": 0.24, "n": 3},
				{"t": "hood_vents", "z0": -1.56, "z1": -1.14, "x": -0.34, "w": 0.24, "n": 3},
				{"t": "side_intake", "z0": 0.46, "z1": 0.71, "y0": 0.51, "y1": 0.88, "taper": 0.1},
				{"t": "mirrors", "z": -0.74, "color": DARK},
				{"t": "louvers", "z0": 1.08, "z1": 1.66, "n": 5, "inset": 0.08, "lift": 0.03, "color": Color("363a42")},
				{"t": "wing", "style": "roof", "z": 0.93, "y": 1.31, "half": 0.64, "chord": 0.19, "color": DARK},
				{"t": "rear_grille", "w": 0.56, "y0": 0.57, "y1": 0.82},
				{"t": "exhaust", "x": 0.44, "y": 0.29, "r": 0.044},
			],
		},
		"grit": {
			"rings": [
				[-2.00, 0.70, 0.27, 0.76, 0.40, 0.75, 0.60, 0.68, 0.64, 0.66],
				[-1.68, 0.74, 0.24, 0.80, 0.44, 0.78, 0.70, 0.71, 0.75, 0.77],
				[-0.92, 0.75, 0.23, 0.81, 0.46, 0.79, 0.80, 0.72, 0.84, 0.86],
				[-0.32, 0.75, 0.23, 0.81, 0.46, 0.78, 0.84, 0.60, 1.30, 1.32],
				[0.36, 0.76, 0.23, 0.82, 0.48, 0.79, 0.86, 0.60, 1.30, 1.32],
				[0.68, 0.78, 0.24, 0.84, 0.50, 0.81, 0.90, 0.72, 0.98, 1.00],
				[1.68, 0.78, 0.26, 0.84, 0.52, 0.82, 0.90, 0.76, 0.94, 0.95],
				[2.00, 0.74, 0.30, 0.80, 0.52, 0.78, 0.88, 0.74, 0.92, 0.93],
			],
			"sections": ["nose", "hood", "windshield", "roof", "fastback", "engine", "deck"],
			"wheels": [[-1.18, 0.73], [1.22, 0.76]],
			"wheel_r": 0.31, "wheel_w": 0.25, "wheel_style": "disc", "wheel_color": Color("eceef0"),
			"stripe_w": 0.14,
			"lower": DARK,
			"number": "hood",
			"door_z": 0.74,
			"extra": _grit_extra,
			"parts": [
				{"t": "arches", "style": "box", "lip": 0.08, "out": 0.03},
				{"t": "lamps", "style": "rect", "x": 0.73, "w": 0.22, "h": 0.10, "y": 0.59},
				{"t": "grille", "style": "slot", "w": 0.52, "y0": 0.29, "y1": 0.37},
				{"t": "airdam", "y0": 0.20, "y1": 0.29, "w": 0.76, "d": 0.09},
				{"t": "rally_pod", "n": 4, "r": 0.072, "y": 0.54, "z": -2.02, "gap": 0.19},
				{"t": "side_intake", "z0": 0.32, "z1": 0.68, "y0": 0.50, "y1": 0.82, "taper": 0.25},
				{"t": "mirrors", "z": -0.64, "color": DARK},
				{"t": "louvers", "z0": 0.86, "z1": 1.48, "n": 5, "inset": 0.10, "lift": 0.028, "color": Color("363a42")},
				{"t": "wing", "style": "gt", "z": 1.74, "y": 1.12, "half": 0.80},
				{"t": "rear_grille", "w": 0.74, "y0": 0.50, "y1": 0.84, "n": 3, "slat_color": Color("343840")},
				{"t": "exhaust", "x": 0.44, "y": 0.30, "r": 0.045},
			],
		},
	}


static func _bento_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var dark: Color = c.dark
	# Dark recessed engine-bay tray beneath the rear louvers so the slats pop cleanly.
	var ra := CarModel._ring_at(rings, 1.055)
	var rb := CarModel._ring_at(rings, 1.67)
	var xa := float(ra[7]) - 0.07
	var xb := float(rb[7]) - 0.07
	for side: float in [-1.0, 1.0]:
		mb.quad(
			Vector3(side * xa, CarModel._top_y(ra, xa) + 0.004, 1.055),
			Vector3(0.0, float(ra[9]) + 0.004, 1.055),
			Vector3(0.0, float(rb[9]) + 0.004, 1.67),
			Vector3(side * xb, CarModel._top_y(rb, xb) + 0.004, 1.67),
			Color("141518"),
		)
	# Upright B-pillar dividing the side glass.
	var pr := CarModel._ring_at(rings, 0.34)
	for side: float in [-1.0, 1.0]:
		mb.quad(
			Vector3(side * (float(pr[5]) + 0.008), float(pr[6]) + 0.01, 0.30),
			Vector3(side * (float(pr[7]) + 0.008), float(pr[8]) - 0.01, 0.30),
			Vector3(side * (float(pr[7]) + 0.008), float(pr[8]) - 0.01, 0.38),
			Vector3(side * (float(pr[5]) + 0.008), float(pr[6]) + 0.01, 0.38),
			dark,
		)
	# Pair of fog lamps inset into the front bumper face.
	var zf := float(rings[0][0]) - 0.076
	for side: float in [-1.0, 1.0]:
		mb.quad(
			Vector3(side * 0.42, 0.38, zf), Vector3(side * 0.42, 0.47, zf),
			Vector3(side * 0.58, 0.47, zf), Vector3(side * 0.58, 0.38, zf),
			c.lamp,
		)


static func _grit_extra(mb: MeshBuilder, m: Dictionary, c: Dictionary) -> void:
	var rings: Array = m.rings
	var body: Color = c.body
	var dark: Color = c.dark
	# Roof-mounted twin-mouth engine airbox seated solidly on the rear cabin roof.
	var z0 := 0.08
	var z_mid := 0.40
	var z1 := 0.84
	var w0 := 0.42
	var w_mid := 0.44
	var w1 := 0.36
	var y_roof := 1.29
	var y_top := 1.41
	var rb := CarModel._ring_at(rings, z1)
	var y1 := CarModel._top_y(rb, w1) - 0.02
	mb.hexahedron([
		Vector3(-w0, y_roof, z0), Vector3(w0, y_roof, z0),
		Vector3(w_mid, y_roof, z_mid), Vector3(-w_mid, y_roof, z_mid),
		Vector3(-w0 + 0.03, y_top, z0 + 0.02), Vector3(w0 - 0.03, y_top, z0 + 0.02),
		Vector3(w_mid - 0.03, y_top, z_mid), Vector3(-w_mid + 0.03, y_top, z_mid),
	], body, body.lightened(0.08), false)
	# Rear intake fairing anchored deep into the fastback bulkhead down to the engine deck.
	mb.hexahedron([
		Vector3(-w_mid, 0.90, z_mid - 0.04), Vector3(w_mid, 0.90, z_mid - 0.04),
		Vector3(w1, y1, z1), Vector3(-w1, y1, z1),
		Vector3(-w_mid + 0.03, y_top, z_mid), Vector3(w_mid - 0.03, y_top, z_mid),
		Vector3(w1 - 0.03, y1 + 0.045, z1), Vector3(-w1 + 0.03, y1 + 0.045, z1),
	], body, body.lightened(0.08), false)
	# Twin dark air mouths split by a central spine on the front face of the roof airbox.
	var zm := z0 + 0.004
	for side: float in [-1.0, 1.0]:
		var xa := side * 0.035
		var xb := side * (w0 - 0.055)
		mb.quad(
			Vector3(xa, y_roof + 0.025, zm), Vector3(xa, y_top - 0.018, zm),
			Vector3(xb, y_top - 0.018, zm), Vector3(xb, y_roof + 0.025, zm),
			dark,
		)
	# Dark recessed engine-bay tray beneath the rear louvers.
	var rla := CarModel._ring_at(rings, 0.84)
	var rlb := CarModel._ring_at(rings, 1.49)
	var xla := float(rla[7]) - 0.09
	var xlb := float(rlb[7]) - 0.09
	for side: float in [-1.0, 1.0]:
		mb.quad(
			Vector3(side * xla, CarModel._top_y(rla, xla) + 0.004, 0.84),
			Vector3(0.0, float(rla[9]) + 0.004, 0.84),
			Vector3(0.0, float(rlb[9]) + 0.004, 1.49),
			Vector3(side * xlb, CarModel._top_y(rlb, xlb) + 0.004, 1.49),
			Color("141518"),
		)
	# Thin dark front bumper bar separating the lamps from the lower air dam.
	mb.box(Vector3(0.0, 0.405, -2.01), Vector3(1.52, 0.055, 0.08), DARK, DARK.lightened(0.1), false)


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
			"blurb": "Short, tall mid-engine hatch. Wide rear arches and a cab pushed forward for hairpin snap.",
			"top_speed": 73.0, "accel": 10.4, "accel_curve": 1.4, "grip": 23.2,
			"drift_grip": 0.85, "drift_angle": 30.0, "drift_carry": 0.75, "yaw_response": 13.4,
			"wheelbase": 2.44, "mass": 900.0, "gears": 5,
			"stat_speed": 2, "stat_accel": 4, "stat_grip": 4, "stat_drift": 5,
			"engine_kind": "i4", "engine_pitch": 1.25,
			"liveries": [
				[Color("1e60b8"), Color("f2eee2"), Color("f2eee2"), Color("1a1c22")],
				[Color("e6b020"), Color("1f3a6e"), Color("f4f1ea"), Color("1a1c22")],
				[Color("c42238"), Color("e4e6ea"), Color("1c1e24"), Color("f4f1ea")],
				[Color("eeeae0"), Color("d84e1c"), Color("1c1e24"), Color("f4f1ea")],
			],
		},
		{
			"id": "grit", "name": "Grit", "model": "grit",
			"blurb": "Mid-engine Group B weapon. Massive boost, huge grip, and an intake right behind your head.",
			"top_speed": 77.0, "accel": 11.2, "accel_curve": 1.35, "grip": 24.4,
			"drift_grip": 0.86, "drift_angle": 26.0, "drift_carry": 0.65, "yaw_response": 12.8,
			"wheelbase": 2.40, "mass": 1100.0, "gears": 5,
			"stat_speed": 3, "stat_accel": 5, "stat_grip": 5, "stat_drift": 4,
			"engine_kind": "i4", "engine_pitch": 1.15,
			"liveries": [
				[Color("1a6c72"), Color("f2eee2"), Color("f2eee2"), Color("1a1c22")],
				[Color("f0ede4"), Color("c82828"), Color("1c1e24"), Color("f2eee2")],
				[Color("dfa422"), Color("1c1e24"), Color("f2eee2"), Color("1a1c22")],
				[Color("383e46"), Color("e85c20"), Color("f2eee2"), Color("1a1c22")],
			],
		},
	]
