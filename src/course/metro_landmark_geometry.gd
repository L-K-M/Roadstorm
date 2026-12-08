class_name MetroLandmarkGeometry
extends RefCounted

## Static Metro Sunset silhouettes in local metres. No animation, collision,
## terrain or road ownership. The harbour includes a stationary cargo ship
## at its berth; MetroSpectacles sails a sister ship, built by the same
## `cargo_ship`, around the bay for the recipe's continuous ship spectacle.
## The harbour draws no water: it stands in CourseHorizon's harbour sea,
## HARBOUR_WATER_BELOW_DATUM_M under its road datum.

const VIOLET := Color("#49345f")
const DEEP_VIOLET := Color("#241d38")
const ORANGE := Color("#f29a52")
const PALE_ORANGE := Color("#ffd09a")
const CYAN := Color("#36c6cf")
const WATER := Color("#294d68")
const STEEL := Color("#78899c")
const CONCRETE := Color("#b5a7b5")
## The harbour water lies this far under the docks road, and so at least the
## horizon's 0.6 m ground drop under the banked terrain ribbon beside it.
const HARBOUR_WATER_BELOW_DATUM_M := 2.0
## A cargo ship's hull bottom lies this far under the water.
const SHIP_DRAUGHT_M := 1.0
const HARBOUR_SHALLOWS := Color("#2f5d74")
const HARBOUR_DEEP := Color("#213f58")
const HARBOUR_SHORE := Color("#5a4a5e")
## Sign gantry: the lowest panel edge sits this far above the authored
## clearance plane (local Y=0), the posts stand this far in from the footprint
## ends, and the post feet go this far below the road datum.
const GANTRY_UNDERSIDE_Y_M := 0.45
const GANTRY_POST_INSET_M := 1.5
const GANTRY_POST_BURY_M := 0.6

static func generate(parent: Node3D, kind: String, placement: Dictionary) -> void:
	match kind:
		"container_cranes":
			_harbour(parent, placement)
		"suspension_bridge":
			parent.set_meta(&"support_bottom_y_m", -14.0)
			parent.set_meta(&"traffic_underside_y_m", 0.3)
			_bridge(parent, placement)
		"skyline":
			_skyline(parent, placement)
		"sign_gantry":
			parent.set_meta(&"support_bottom_y_m", -float(placement["clearance_m"]) - GANTRY_POST_BURY_M)
			parent.set_meta(&"traffic_underside_y_m", GANTRY_UNDERSIDE_Y_M)
			_sign_gantry(parent, placement)

static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.88
	if color in [CYAN, PALE_ORANGE, ORANGE]:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.45 if color != ORANGE else 0.18
	return material

static func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(color)
	instance.position = at
	parent.add_child(instance)
	return instance

static func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent, mesh, at, color)

static func _beam(parent: Node3D, start: Vector3, finish: Vector3, width: float, color: Color) -> MeshInstance3D:
	var direction := finish - start
	var beam := _box(parent, Vector3(width, direction.length(), width), (start + finish) * 0.5, color)
	beam.basis = Basis(Quaternion(Vector3.UP, direction.normalized()))
	return beam

static func _harbour(parent: Node3D, placement: Dictionary) -> void:
	var along := float(placement["along_m"])
	var across := float(placement["across_m"])
	# The quay top is level with the road datum and its wall stands from a
	# metre under the harbour water, which lies HARBOUR_WATER_BELOW_DATUM_M
	# down. Every crane foot stands on the quay; the ship floats in the
	# berth between the quay and the road with a 1 m draught.
	var sea := -HARBOUR_WATER_BELOW_DATUM_M
	_box(parent, Vector3(across * 0.65, 1.0 - sea, along), Vector3(-across * 0.175, (sea - 1.0) * 0.5, 0), CONCRETE)
	for z in [-along * 0.30, 0.0, along * 0.30]:
		_box(parent, Vector3(across * 0.12, 2.2, along * 0.12), Vector3(-across * 0.30, 1.1, z), VIOLET)
		for i in range(3):
			_box(parent, Vector3(6.0, 2.6, 12.0), Vector3(-across * 0.17, 1.3, z - 20.0 + float(i) * 17.0),
				[ORANGE, CYAN, STEEL][i])
	# The berthed ship's hull bottom is SHIP_DRAUGHT_M under the water.
	cargo_ship(parent, across * 0.33, Vector3(0, sea - SHIP_DRAUGHT_M + 0.9, 0), across, along)
	# Two portal cranes frame the vessel. Booms project over the water, with
	# grounded legs and a hanging static spreader rather than runtime motion.
	for z in [-along * 0.35, along * 0.35]:
		var x := -across * 0.27
		for side in [-1.0, 1.0]:
			_box(parent, Vector3(2.0, 40.0, 2.0), Vector3(x + side * 5.0, 20.0, z), ORANGE)
			_box(parent, Vector3(5.0, 1.4, 5.0), Vector3(x + side * 5.0, 0.7, z), CONCRETE)
		_box(parent, Vector3(13.0, 2.2, 2.4), Vector3(x, 39.0, z), ORANGE)
		_beam(parent, Vector3(x, 40.0, z), Vector3(across * 0.36, 43.0, z), 1.5, PALE_ORANGE)
		_beam(parent, Vector3(x, 43.0, z), Vector3(x, 31.0, z - along * 0.12), 0.7, STEEL)
		_box(parent, Vector3(0.18, 18.0, 0.18), Vector3(across * 0.29, 32.0, z), CYAN)
		_box(parent, Vector3(8.0, 0.6, 2.0), Vector3(across * 0.29, 23.0, z), CYAN)
		_box(parent, Vector3(3.0, 2.0, 2.5), Vector3(x, 35.0, z + 1.5), VIOLET)
		_box(parent, Vector3(1.2, 1.2, 0.3), Vector3(x, 35.2, z + 2.8), PALE_ORANGE)

## A low-poly hull, raked bow, container stacks, bridge and funnel make the
## ship legible without reproducing any existing vessel design. Its parts are
## laid out on a keel line at local X `keel_x` for a hull bottom at -0.9 m,
## bow towards +Z, then moved by `lift`; `across` and `along` are the harbour
## footprint the berthed ship was designed for.
static func cargo_ship(parent: Node3D, keel_x: float, lift: Vector3, across: float, along: float) -> void:
	_box(parent, Vector3(13.0, 4.0, along * 0.58), Vector3(keel_x, 1.1, 0) + lift, DEEP_VIOLET)
	var bow := _box(parent, Vector3(9.0, 3.0, 13.0), Vector3(keel_x, 0.9, along * 0.32) + lift, VIOLET)
	bow.rotation.y = -0.42
	_box(parent, Vector3(11.2, 0.5, along * 0.55), Vector3(keel_x, 3.35, 0) + lift, ORANGE)
	for row in range(3):
		for column in range(6):
			if (row + column) % 5 == 0:
				continue
			var stack_height := 1.0 + float((row * 3 + column) % 3)
			_box(parent, Vector3(3.0, stack_height * 2.4, 8.0),
				Vector3(keel_x - across * 0.09 + float(row) * 3.15, 4.65 + stack_height * 1.2, -along * 0.22 + float(column) * 8.4) + lift,
				[ORANGE, CYAN, STEEL, VIOLET][(row + column) % 4])
	_box(parent, Vector3(10.0, 7.0, 10.0), Vector3(keel_x, 7.0, -along * 0.22) + lift, CONCRETE)
	_box(parent, Vector3(11.0, 1.0, 5.0), Vector3(keel_x, 10.6, -along * 0.25) + lift, CYAN)
	_box(parent, Vector3(3.0, 5.0, 4.0), Vector3(keel_x, 12.0, -along * 0.19) + lift, ORANGE)

static func _bridge(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	# Local Y=0 is exactly the declared 12 m clearance plane. No deck,
	# truss, hanger or cable vertex lies below that plane inside the corridor.
	_box(parent, Vector3(across, 1.2, along * 0.72), Vector3(0, 0.9, 0), DEEP_VIOLET)
	_box(parent, Vector3(across, 0.35, along * 0.76), Vector3(0, 1.68, 0), CONCRETE)
	for x in [-across * 0.4375, across * 0.4375]:
		_box(parent, Vector3(2.4, 80.0, 3.2), Vector3(x, 26.0, 0), VIOLET)
		_box(parent, Vector3(4.0, 2.0, 7.0), Vector3(x, -13.0, 0), CONCRETE)
		_box(parent, Vector3(4.6, 1.0, 4.0), Vector3(x, 12.5, 0), ORANGE)
		_box(parent, Vector3(1.0, 1.0, 1.0), Vector3(x, 65.5, 0), PALE_ORANGE)
		_beam(parent, Vector3(x, 64.0, -along * 0.36), Vector3(x, 64.0, along * 0.36), 0.7, VIOLET)
	# Segmented main cables and hangers are above the traffic envelope. Their
	# individual transformed bounds are checked by CourseLandmarkBuilder.
	for z in [-along * 0.36, along * 0.36]:
		var points: Array[Vector3] = []
		for i in range(9):
			var t := float(i) / 4.0 - 1.0
			var y := 20.0 + t * t * 44.0
			points.append(Vector3(t * across * 0.4375, y, z))
		for i in range(points.size() - 1):
			_beam(parent, points[i], points[i + 1], 0.45, PALE_ORANGE)
		for i in range(1, 8):
			_box(parent, Vector3(0.18, points[i].y - 1.5, 0.18), Vector3(points[i].x, (points[i].y + 1.5) * 0.5, points[i].z), CYAN)
	for z in [-along * 0.34, along * 0.34]:
		_box(parent, Vector3(across * 0.9, 0.45, 0.45), Vector3(0, 3.0, z), ORANGE)
		_box(parent, Vector3(across * 0.9, 0.18, 0.25), Vector3(0, 2.2, z), CYAN)
	for i in range(11):
		var x := -across * 0.4 + float(i) * across * 0.08
		_box(parent, Vector3(0.22, 1.5, 0.22), Vector3(x, 2.2, -along * 0.36), PALE_ORANGE)
		_box(parent, Vector3(0.22, 1.5, 0.22), Vector3(x, 2.2, along * 0.36), PALE_ORANGE)

static func _skyline(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var height := float(placement["height_m"])
	# Distant towers step back from the road-facing quay, all on one ground
	# plane. The offset landmark remains a silhouette, not local city detail.
	_box(parent, Vector3(across * 0.92, 2.0, along * 0.92), Vector3(-across * 0.04, -1.0, 0), DEEP_VIOLET)
	for row in range(3):
		for column in range(9):
			var seed := row * 11 + column * 7
			var x := -across * 0.34 + float(row) * across * 0.27 + sin(float(seed)) * across * 0.035
			var z := -along * 0.39 + float(column) * along * 0.097
			var tower_height := height * (0.16 + float(seed % 6) * 0.065 + float(row) * 0.035)
			var width := across * (0.045 + float(seed % 3) * 0.008)
			var depth := along * (0.025 + float((seed + 1) % 3) * 0.005)
			_box(parent, Vector3(width, tower_height, depth), Vector3(x, tower_height * 0.5, z),
				[VIOLET, DEEP_VIOLET, STEEL][(row + column) % 3])
			_box(parent, Vector3(width * 0.72, tower_height * 0.10, depth * 0.72),
				Vector3(x, tower_height * 1.05, z), VIOLET)
			for floor_index in range(3):
				_box(parent, Vector3(width * 0.74, 0.8, 0.25),
					Vector3(x, tower_height * (0.30 + float(floor_index) * 0.19), z + depth * 0.51), CYAN if seed % 2 == 0 else PALE_ORANGE)
	# A stepped central tower supplies the distinctive 250 m skyline crown.
	var cx := -across * 0.08
	var cz := along * 0.04
	_box(parent, Vector3(across * 0.085, height * 0.58, along * 0.055), Vector3(cx, height * 0.29, cz), STEEL)
	_box(parent, Vector3(across * 0.065, height * 0.25, along * 0.045), Vector3(cx, height * 0.70, cz), VIOLET)
	_box(parent, Vector3(across * 0.045, height * 0.12, along * 0.032), Vector3(cx, height * 0.885, cz), DEEP_VIOLET)
	_box(parent, Vector3(1.8, height * 0.05, 1.8), Vector3(cx, height * 0.975, cz), PALE_ORANGE)
	for y in [0.42, 0.61, 0.79]:
		_box(parent, Vector3(across * 0.072, 1.2, along * 0.060), Vector3(cx, height * y, cz), CYAN)
	# Low waterfront blocks and a lit pier make the distant ground edge read.
	for i in range(7):
		var z := -along * 0.42 + float(i) * along * 0.14
		_box(parent, Vector3(across * 0.09, height * 0.055, along * 0.085),
			Vector3(across * 0.34, height * 0.0275, z), CONCRETE if i % 2 == 0 else VIOLET)
		_box(parent, Vector3(across * 0.095, 1.0, along * 0.09), Vector3(across * 0.34, height * 0.058, z), ORANGE)

## An overhead direction-sign truss. Local Y=0 is the authored clearance plane
## and +Z faces approaching traffic. Over the road and verge nothing hangs
## below GANTRY_UNDERSIDE_Y_M; only the two posts, inset from the footprint
## ends, reach the ground. The panels carry arrows and a chequered flag, with
## no lettering, names or marks.
static func _sign_gantry(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var clearance := float(placement["clearance_m"])
	var top := float(placement["height_m"])
	var post_x := across * 0.5 - GANTRY_POST_INSET_M
	var foot := -clearance - GANTRY_POST_BURY_M
	var chord_low := top - 1.3
	var chord_high := top - 0.3
	for side in [-1.0, 1.0]:
		var x: float = side * post_x
		_box(parent, Vector3(0.8, top - 0.1 - foot, 0.8), Vector3(x, (top - 0.1 + foot) * 0.5, 0), STEEL)
		_box(parent, Vector3(1.8, 1.0, 1.8), Vector3(x, -clearance, 0), CONCRETE)
		_box(parent, Vector3(0.5, 0.1, 0.5), Vector3(x, top - 0.05, 0), PALE_ORANGE)
	# Four chords and zigzag diagonals on both faces, with top cross ties.
	var bays := 12
	var bay := post_x * 2.0 / float(bays)
	for z in [-0.55, 0.55]:
		for y in [chord_low, chord_high]:
			_box(parent, Vector3(post_x * 2.0 + 0.8, 0.22, 0.22), Vector3(0, y, z), VIOLET)
		for index in range(bays):
			var x0 := -post_x + float(index) * bay
			var low := Vector3(x0 if index % 2 == 0 else x0 + bay, chord_low, z)
			var high := Vector3(x0 + bay if index % 2 == 0 else x0, chord_high, z)
			_beam(parent, low, high, 0.12, VIOLET)
	for index in range(0, bays + 1, 3):
		_box(parent, Vector3(0.14, 0.14, 1.1), Vector3(-post_x + float(index) * bay, chord_high, 0), VIOLET)
	# Three panels hang from the front chords over the carriageway.
	var panel_height := chord_low - GANTRY_UNDERSIDE_Y_M + 0.15
	var panel_y := GANTRY_UNDERSIDE_Y_M + panel_height * 0.5
	for index in range(3):
		var x := (float(index) - 1.0) * 5.6
		_box(parent, Vector3(5.0, panel_height, 0.1), Vector3(x, panel_y, 0.8), DEEP_VIOLET)
		for edge in [-1.0, 1.0]:
			_box(parent, Vector3(5.0, 0.1, 0.04), Vector3(x, panel_y + edge * (panel_height * 0.5 - 0.05), 0.87), CYAN)
			_box(parent, Vector3(0.1, panel_height, 0.04), Vector3(x + edge * 2.45, panel_y, 0.87), CYAN)
			_box(parent, Vector3(0.12, 0.45, 0.2), Vector3(x + edge * 1.6, chord_low - 0.2, 0.68), STEEL)
	_arrow(parent, Vector3(-5.6, panel_y - 0.1, 0.89), 0.0, PALE_ORANGE)
	_chequered_flag(parent, Vector3(0.0, panel_y, 0.89))
	_arrow(parent, Vector3(5.6, panel_y - 0.1, 0.89), -PI * 0.25, CYAN)

## A shaft and triangular head, turned about Z by `turn` (0 points up).
static func _arrow(parent: Node3D, center: Vector3, turn: float, color: Color) -> void:
	var direction := Vector3(-sin(turn), cos(turn), 0.0)
	var shaft := _box(parent, Vector3(0.32, 1.1, 0.04), center - direction * 0.2, color)
	shaft.rotation.z = turn
	var head_mesh := PrismMesh.new()
	head_mesh.size = Vector3(1.1, 0.7, 0.04)
	var head := _mesh(parent, head_mesh, center + direction * 0.7, color)
	head.rotation.z = turn

## A four by three chequered flag on a short staff: the finish is ahead.
static func _chequered_flag(parent: Node3D, center: Vector3) -> void:
	var square := 0.36
	_box(parent, Vector3(0.08, square * 4.2, 0.04), center + Vector3(-square * 2.25, -square * 0.4, 0), PALE_ORANGE)
	for row in range(3):
		for column in range(4):
			if (row + column) % 2 != 0:
				continue
			_box(parent, Vector3(square, square, 0.04),
				center + Vector3((float(column) - 1.5) * square, (1.0 - float(row)) * square + square * 0.2, 0), PALE_ORANGE)
