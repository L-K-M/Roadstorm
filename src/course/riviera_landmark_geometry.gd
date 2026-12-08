class_name RivieraLandmarkGeometry
extends RefCounted

## Original Riviera Run beach and sea vista silhouettes in local metres. Side
## landmarks face the road along +X, run along Z, and put local Y=0 at the
## road elevation of their anchor. No collision, animation, audio or road
## ownership. The marina, village and cliff portal stay in
## CourseLandmarkBuilder; these two share its coastal palette.
##
## One sea. Riviera has a single water surface: CourseHorizon's open sea at
## SEA_LEVEL_Y_M. The beach, the marina and the sea vista draw no water of
## their own; their shore, quay and rock geometry meets that level, and the
## offshore sailboats sail on it. `generate` takes the level in the
## landmark's local metres (SEA_LEVEL_Y_M minus the anchor's road height).

const CREAM := Color("#f3dfb5")
const CORAL := Color("#e46f5c")
const TURQUOISE := Color("#238483")
const STONE := Color("#b9a98d")
const DARK := Color("#285b68")
## Ground and water albedos are darker than the colours they should read as:
## the Riviera look (sun, ambient, AgX at exposure 1.1) renders a flat
## surface roughly 2.5 to 3 times brighter in linear terms, so lighter values
## clip to white in GL Compatibility captures.
const PAVING := Color("#948a78")
const SAND := Color("#9c8558")
const WET_SAND := Color("#7d6a48")
const ROCK := Color("#6f6556")
const DARK_ROCK := Color("#5a5248")
const SCRUB := Color("#4c6a2e")
const FOAM := Color("#e6f3ee")
const SHALLOWS := Color("#23696d")
const SEA := Color("#1d5a6e")
const DEEP_SEA := Color("#194b63")
## World height of the Riviera sea. The coast road runs on the terrain
## reference plane (y 0) and the horizon land beside it sits 0.6 m below the
## terrain ribbon, so the sea lies clear under both and the shore is where
## the coast falls into it.
const SEA_LEVEL_Y_M := -1.5
## The beach: a 6 m promenade on the road side, then dry sand that slopes
## from BEACH_CREST_X_M down to the waterline 10 m inside the sea-side edge
## (the old shallows band, now open sea) with a 4.5 m band of wet sand above
## it. The sand runs on under the water for BEACH_TOE_M.
const PROMENADE_WIDTH_M := 6.0
const SHALLOWS_WIDTH_M := 10.0
const WET_SAND_WIDTH_M := 4.5
const BEACH_CREST_X_M := -4.0
const BEACH_TOE_M := 2.0
const SAND_THICKNESS_M := 0.6
## Vista rocks and the harbour light stop this far under the authored height.
const VISTA_TOP_MARGIN_M := 0.05

## `p_sea_y` is SEA_LEVEL_Y_M in the landmark's local metres.
static func generate(parent: Node3D, kind: String, placement: Dictionary, p_sea_y: float) -> void:
	match kind:
		"beach":
			_beach(parent, placement, p_sea_y)
		"sea_vista":
			_sea_vista(parent, placement, p_sea_y)

static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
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

## Single-ring cylinders and cones keep props to a few triangles each.
static func _cylinder(parent: Node3D, bottom: float, top: float, height: float, at: Vector3, color: Color,
	segments: int = 6, caps: bool = true) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 0
	mesh.cap_top = caps and top > 0.0
	mesh.cap_bottom = caps
	return _mesh(parent, mesh, at, color)

## A box of `thickness` whose top face runs from `top_a` to `top_b` in the XY
## plane and spans `length` along Z.
static func _slab(parent: Node3D, top_a: Vector2, top_b: Vector2, thickness: float, length: float, color: Color) -> MeshInstance3D:
	var run := top_b - top_a if top_b.x > top_a.x else top_a - top_b
	var up := Vector2(-run.y, run.x).normalized()
	var centre := (top_a + top_b) * 0.5 - up * thickness * 0.5
	var slab := _box(parent, Vector3(run.length(), thickness, length), Vector3(centre.x, centre.y, 0), color)
	slab.rotation.z = run.angle()
	return slab

static func _beach(parent: Node3D, placement: Dictionary, sea: float) -> void:
	var half_x := float(placement["across_m"]) * 0.5
	var half_z := float(placement["along_m"]) * 0.5
	var length := half_z * 2.0 - 4.0
	var seawall_x := half_x - PROMENADE_WIDTH_M - 0.35
	var shore_x := -half_x + SHALLOWS_WIDTH_M
	var sand_near := seawall_x - 0.35
	var sand_far := shore_x + WET_SAND_WIDTH_M
	var toe_x := shore_x - BEACH_TOE_M
	# Sand height across the beach: level with the road datum up to the crest,
	# then one slope through the waterline at `shore_x`.
	var sand_y := func(x: float) -> float:
		return 0.0 if x >= BEACH_CREST_X_M else sea * (BEACH_CREST_X_M - x) / (BEACH_CREST_X_M - shore_x)
	# Ground layers from the road outwards. The promenade top is 0.35 m above
	# the road datum, the dry sand top is level with the datum up to the crest,
	# and the terrain ribbon underneath sits 0.08 m below it. The wet sand
	# meets the sea at the waterline and runs on under it.
	_box(parent, Vector3(PROMENADE_WIDTH_M, 0.5, length), Vector3(half_x - PROMENADE_WIDTH_M * 0.5, 0.1, 0), PAVING)
	_box(parent, Vector3(0.7, 1.0, length), Vector3(seawall_x, -0.05, 0), STONE)
	_box(parent, Vector3(sand_near - BEACH_CREST_X_M, SAND_THICKNESS_M, length),
		Vector3((sand_near + BEACH_CREST_X_M) * 0.5, -SAND_THICKNESS_M * 0.5, 0), SAND)
	_slab(parent, Vector2(BEACH_CREST_X_M, 0.0), Vector2(sand_far, sand_y.call(sand_far)), SAND_THICKNESS_M, length, SAND)
	_slab(parent, Vector2(sand_far, sand_y.call(sand_far)), Vector2(toe_x, sand_y.call(toe_x)), SAND_THICKNESS_M, length, WET_SAND)
	# Broken surf lines on the sea just off the waterline.
	for line in range(2):
		var x := shore_x - 1.2 - float(line) * 3.5
		var z := -half_z + 6.0 + float(line) * 11.0
		while z < half_z - 20.0:
			var run := 14.0 + 6.0 * (0.5 + 0.5 * sin(z * 0.37 + float(line)))
			_box(parent, Vector3(1.1, 0.24, run), Vector3(x, sea, z + run * 0.5), FOAM)
			z += run + 7.0
	# Promenade lamps, with a bench between each pair.
	var lamp_count := int(length / 22.0)
	for index in range(lamp_count):
		var z := -length * 0.5 + 11.0 + float(index) * 22.0
		_box(parent, Vector3(0.14, 2.38, 0.14), Vector3(half_x - 1.0, 1.54, z), DARK)
		_box(parent, Vector3(0.5, 0.22, 0.5), Vector3(half_x - 1.0, 2.84, z), CREAM)
		if index < lamp_count - 1:
			_box(parent, Vector3(0.6, 0.45, 1.8), Vector3(seawall_x + 1.2, 0.575, z + 11.0), DARK)
	# A row of cabanas backs onto the seawall; their doors face the water.
	# Boardwalks cross the sand in every other gap between them.
	var cabana_x := sand_near - 2.2
	var cabana_count := int(length / 26.0)
	var cabana_step := (length - 28.0) / float(maxi(1, cabana_count - 1))
	var boardwalks: Array[float] = []
	for index in range(1, cabana_count - 1, 2):
		var z := -length * 0.5 + 14.0 + (float(index) + 0.5) * cabana_step
		boardwalks.append(z)
		_box(parent, Vector3(sand_near - BEACH_CREST_X_M, 0.12, 1.6), Vector3((sand_near + BEACH_CREST_X_M) * 0.5, 0.06, z), PAVING)
	for index in range(cabana_count):
		var z := -length * 0.5 + 14.0 + float(index) * cabana_step
		var body: Color = [CORAL, TURQUOISE, CREAM][index % 3]
		_box(parent, Vector3(2.6, 2.1, 2.4), Vector3(cabana_x, 1.05, z), body)
		_box(parent, Vector3(0.06, 1.6, 0.9), Vector3(cabana_x - 1.32, 0.85, z), DARK)
		var roof_mesh := PrismMesh.new()
		roof_mesh.size = Vector3(3.0, 0.8, 2.8)
		_mesh(parent, roof_mesh, Vector3(cabana_x, 2.5, z), CREAM if body != CREAM else CORAL)
	# Umbrella rows with loungers, staggered and gapped so they read as groups.
	# The far end of the two inner rows is left open for a volleyball net.
	var rows := [cabana_x - 5.0, cabana_x - 11.5, cabana_x - 18.0]
	for row in range(rows.size()):
		var index := 0
		var z := -half_z + 12.0 + float(row) * 4.0
		while z < half_z - 10.0:
			var open_court := row < 2 and z > half_z - 46.0
			var on_boardwalk := boardwalks.any(func(walk: float) -> bool: return absf(walk - z) < 2.5)
			if (index + row * 2) % 5 != 3 and not open_court and not on_boardwalk:
				var at := Vector3(float(rows[row]), 0.0, z)
				_cylinder(parent, 0.05, 0.05, 2.3, at + Vector3(0, 1.15, 0), CREAM, 4, false)
				_cylinder(parent, 1.5, 0.06, 0.55, at + Vector3(0, 2.35, 0), [CORAL, TURQUOISE, CORAL, CREAM][(index + row) % 4], 6)
				_box(parent, Vector3(0.7, 0.3, 1.9), at + Vector3(1.0, 0.15, 0.3), [CREAM, CORAL, TURQUOISE][(index * 2 + row) % 3])
			index += 1
			z += 12.0
	_volleyball_net(parent, Vector3(rows[0] - 3.25, 0.0, half_z - 26.0))
	_lifeguard_hut(parent, Vector3(sand_far + 2.0, sand_y.call(sand_far + 2.0), -half_z * 0.45))
	_lifeguard_hut(parent, Vector3(sand_far + 2.0, sand_y.call(sand_far + 2.0), half_z * 0.40))

static func _volleyball_net(parent: Node3D, at: Vector3) -> void:
	for side in [-1.0, 1.0]:
		_box(parent, Vector3(0.1, 2.4, 0.1), at + Vector3(0, 1.2, side * 4.6), DARK)
	_box(parent, Vector3(0.04, 0.9, 9.0), at + Vector3(0, 1.95, 0), CREAM)

## A stilted lookout with a sea-facing window, a ramp toward the promenade and
## a short flag. Its top stays below the 3 m authored height.
static func _lifeguard_hut(parent: Node3D, at: Vector3) -> void:
	for dx in [-0.8, 0.8]:
		for dz in [-0.8, 0.8]:
			_box(parent, Vector3(0.16, 1.5, 0.16), at + Vector3(dx, 0.75, dz), CREAM)
	_box(parent, Vector3(2.4, 0.14, 2.4), at + Vector3(0, 1.57, 0), CREAM)
	_box(parent, Vector3(1.8, 0.95, 1.8), at + Vector3(0, 2.115, 0), CORAL)
	_box(parent, Vector3(0.06, 0.4, 1.4), at + Vector3(-0.92, 2.25, 0), DARK)
	_box(parent, Vector3(2.4, 0.16, 2.4), at + Vector3(0, 2.67, 0), TURQUOISE)
	_box(parent, Vector3(0.05, 0.2, 0.05), at + Vector3(0.9, 2.85, 0.9), DARK)
	_box(parent, Vector3(0.03, 0.14, 0.4), at + Vector3(0.9, 2.86, 0.68), CORAL)
	var ramp := _box(parent, Vector3(2.66, 0.08, 0.9), at + Vector3(2.3, 0.75, 0), CREAM)
	ramp.rotation.z = -0.6

## A tapered five-sided rock whose base sits at `at`.
static func _rock(parent: Node3D, at: Vector3, radius: float, height: float, color: Color, turn: float) -> MeshInstance3D:
	var rock := _cylinder(parent, radius, radius * 0.35, height, at + Vector3(0, height * 0.5, 0), color, 5)
	rock.rotation.y = turn
	return rock

## The vista is rocks, islets and a breakwater standing in CourseHorizon's
## open sea; nothing rises above the authored height.
static func _sea_vista(parent: Node3D, placement: Dictionary, sea: float) -> void:
	var half_x := float(placement["across_m"]) * 0.5
	var half_z := float(placement["along_m"]) * 0.5
	var top := float(placement["height_m"])
	# Rocks start 0.5 m under the water and stop under the authored height.
	var rock_cap := top - VISTA_TOP_MARGIN_M - (sea - 0.5)
	# Boulders along the shore edge, each with a ring of surf.
	var shore_rocks := int(half_z * 2.0 / 42.0)
	for index in range(shore_rocks):
		var z := -half_z + 21.0 + float(index) * (half_z * 2.0 - 42.0) / float(maxi(1, shore_rocks - 1))
		var radius := 3.0 + 1.5 * (0.5 + 0.5 * sin(float(index) * 2.3))
		var height := minf(2.0 + 2.0 * (0.5 + 0.5 * cos(float(index) * 1.7)), rock_cap)
		# Rotated rocks are bounded by their AABB, up to 1.42 radii wide.
		var x := half_x - 6.0 - radius * 1.42
		_rock(parent, Vector3(x, sea - 0.5, z), radius, height, DARK_ROCK if index % 2 == 0 else ROCK, float(index) * 0.7)
		_cylinder(parent, radius + 1.8, radius + 1.2, 0.5, Vector3(x, sea + 0.25, z), FOAM, 6)
	# Offshore islets: clustered rocks with scrub and a ring of surf. Each is
	# 0.5 m lower than the last, the first 0.6 m under the authored height.
	var islets := [Vector3(-half_x * 0.15, 0, -half_z * 0.45), Vector3(half_x * 0.30, 0, half_z * 0.18),
		Vector3(-half_x * 0.55, 0, half_z * 0.62)]
	for index in range(islets.size()):
		var center: Vector3 = islets[index] + Vector3(0, sea - 0.5, 0)
		var peak := top - 0.6 - float(index) * 0.5 - (sea - 0.5)
		_rock(parent, center, 9.0, peak, ROCK, float(index))
		_cylinder(parent, 4.2, 1.2, 1.6, center + Vector3(0, peak - 1.1, 0), SCRUB, 5)
		_rock(parent, center + Vector3(8.0, 0, 5.0), 6.0, peak * 0.62, DARK_ROCK, float(index) + 0.9)
		_rock(parent, center + Vector3(-6.0, 0, -7.0), 5.0, peak * 0.45, DARK_ROCK, float(index) + 2.1)
		_cylinder(parent, 18.0, 16.5, 0.5, center + Vector3(1.0, 0.75, 0), FOAM, 8)
	_breakwater(parent, half_x, -half_z * 0.72, sea, top)

## A rubble breakwater runs out from the shore and ends at a small harbour
## light. The lantern cap is the highest point of the sea vista.
static func _breakwater(parent: Node3D, half_x: float, z: float, sea: float, top: float) -> void:
	var start_x := half_x - 7.0
	var tip_x := half_x * 0.2
	var blocks := int((start_x - tip_x) / 12.0)
	for index in range(blocks + 1):
		var x := start_x - float(index) * (start_x - tip_x) / float(blocks)
		var block := _box(parent, Vector3(12.5, 1.6, 7.0), Vector3(x, sea + 0.1, z), ROCK if index % 2 == 0 else DARK_ROCK)
		block.rotation.y = 0.05 * sin(float(index) * 2.1)
	_box(parent, Vector3(start_x - tip_x, 0.2, 3.0), Vector3((start_x + tip_x) * 0.5, sea + 1.0, z), PAVING)
	_box(parent, Vector3(start_x - tip_x + 6.0, 0.5, 11.0), Vector3((start_x + tip_x) * 0.5, sea + 0.25, z), FOAM)
	var base := sea + 1.1
	_cylinder(parent, 2.2, 2.2, 0.4, Vector3(tip_x, base + 0.2, z), STONE, 8)
	# The tower takes the height left under the gallery (0.15 m), lantern
	# (0.35 m) and cap (0.3 m), so the cap ends VISTA_TOP_MARGIN_M below the
	# authored height.
	var tower := top - VISTA_TOP_MARGIN_M - 0.3 - 0.35 - 0.15 - (base + 0.4)
	_cylinder(parent, 1.1, 0.8, tower, Vector3(tip_x, base + 0.4 + tower * 0.5, z), CREAM, 8)
	for band in [0.3, 0.7]:
		_cylinder(parent, 1.1 - 0.3 * band + 0.06, 1.1 - 0.3 * band - 0.02, tower * 0.2, Vector3(tip_x, base + 0.4 + tower * band, z), CORAL, 8)
	var gallery := base + 0.4 + tower
	_cylinder(parent, 1.2, 1.2, 0.15, Vector3(tip_x, gallery + 0.075, z), DARK, 8)
	_cylinder(parent, 0.6, 0.6, 0.35, Vector3(tip_x, gallery + 0.15 + 0.175, z), TURQUOISE, 8)
	_cylinder(parent, 0.8, 0.06, 0.3, Vector3(tip_x, gallery + 0.5 + 0.15, z), CORAL, 8)
