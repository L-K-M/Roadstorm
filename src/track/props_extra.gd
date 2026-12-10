class_name PropsExtra
extends RefCounted
## Additional low-poly scenery generators. Props are written in local space,
## y up, with the origin on the ground and +z facing the road.


static func catalog() -> Array:
	return [
		["beach_hut", PropsExtra.beach_hut],
		["lifeguard_tower", PropsExtra.lifeguard_tower],
		["hotel", PropsExtra.hotel],
		["rock_arch", PropsExtra.rock_arch],
		["water_tower", PropsExtra.water_tower],
		["gas_station", PropsExtra.gas_station],
		["windpump", PropsExtra.windpump],
		["snow_pine", PropsExtra.snow_pine],
		["church", PropsExtra.church],
		["cable_pylon", PropsExtra.cable_pylon],
		["radio_tower", PropsExtra.radio_tower],
		["overhead_sign", PropsExtra.overhead_sign],
		["apartment_block", PropsExtra.apartment_block],
		["hay_bales", PropsExtra.hay_bales],
		["cow", PropsExtra.cow],
		["hot_air_balloon", PropsExtra.hot_air_balloon],
		["ferris_wheel", PropsExtra.ferris_wheel],
		["palm_cluster", PropsExtra.palm_cluster],
	]


## Rectangular beam between arbitrary endpoints. The ends are capped because
## lattice structures expose many cut ends.
static func _beam(mb: MeshBuilder, a: Vector3, b: Vector3, width: float, col: Color) -> void:
	var axis := b - a
	if axis.length_squared() < 0.000001:
		return
	var dir := axis.normalized()
	var side := dir.cross(Vector3.FORWARD)
	if side.length_squared() < 0.01:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := dir.cross(side).normalized()
	var u := side * width * 0.5
	var v := up * width * 0.5
	mb.hexahedron([
		a - u - v, a + u - v, a + u + v, a - u + v,
		b - u - v, b + u - v, b + u + v, b - u + v,
	], col, col, false)


static func _offset_text(mb: MeshBuilder, x: float, text: String, y: float, z: float, cell: float, col: Color) -> void:
	var base := mb.xform
	mb.xform = base * Transform3D(Basis.IDENTITY, Vector3(x, 0.0, 0.0))
	Props.block_text(mb, text, y, z, cell, col)
	mb.xform = base


## One irregular tapered rock section. The rings have no caps; neighbouring
## sections overlap and close the seams.
static func _rock_section(mb: MeshBuilder, rng: RandomNumberGenerator, c0: Vector3, c1: Vector3, r0: float, r1: float, col: Color) -> void:
	var n := 6
	var rot := rng.randf() * TAU
	var lo: Array[Vector3] = []
	var hi: Array[Vector3] = []
	for i in n:
		var a := rot + TAU * float(i) / float(n)
		var d := Vector3(cos(a), 0.0, sin(a))
		lo.push_back(c0 + d * r0 * rng.randf_range(0.82, 1.16))
		hi.push_back(c1 + d * r1 * rng.randf_range(0.82, 1.16))
	mb.loft([lo, hi], [col, col.darkened(0.08), col.lightened(0.05), col, col.darkened(0.12), col.lightened(0.03)])


## Horizontal cylinder with end caps, used for hay bales. `angle` is the axis
## direction in the x/z plane.
static func _horizontal_cylinder(mb: MeshBuilder, center: Vector3, radius: float, length: float, sides: int, angle: float, side_col: Color, end_col: Color) -> void:
	var axis := Vector3(cos(angle), 0.0, sin(angle)).normalized()
	var flat := Vector3(-axis.z, 0.0, axis.x)
	var verticalish := axis.cross(flat).normalized()
	var ca := center - axis * length * 0.5
	var cb := center + axis * length * 0.5
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var d0 := flat * cos(a0) + verticalish * sin(a0)
		var d1 := flat * cos(a1) + verticalish * sin(a1)
		var a_lo := ca + d0 * radius
		var b_lo := ca + d1 * radius
		var a_hi := cb + d0 * radius
		var b_hi := cb + d1 * radius
		mb.quad(a_lo, b_lo, b_hi, a_hi, side_col)
		mb.tri(ca, b_lo, a_lo, end_col)
		mb.tri(cb, a_hi, b_hi, end_col)


static func beach_hut(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var pastels := [Color("f2c9b8"), Color("c9e8f2"), Color("f4e6a8"), Color("d8f0c8"), Color("e8c8e8")]
	var wall: Color = pastels[rng.randi() % pastels.size()]
	var stripe := Color("e84a5a") if rng.randf() < 0.5 else Color("2f8fd8")
	var wood := Color("8a6240")
	var stilt_x := 1.35
	var stilt_z := 1.15
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			mb.box(Vector3(sx * stilt_x, 0.55, sz * stilt_z), Vector3(0.24, 1.1, 0.24), wood.darkened(0.15))
	mb.box(Vector3(0.0, 1.16, 0.0), Vector3(4.0, 0.28, 3.7), wood)
	mb.box(Vector3(0.0, 2.45, 0.0), Vector3(3.55, 2.35, 3.1), wall)
	Props.gable_roof(mb, 4.25, 3.8, 3.62, 1.35, Color("d88a3a"))
	var front := 1.585
	mb.box(Vector3(0.0, 1.95, front), Vector3(0.85, 1.55, 0.06), Color("5a3a28"))
	for x in [-1.05, 1.05]:
		mb.box(Vector3(x, 2.65, front), Vector3(0.8, 0.75, 0.05), Color("4d7d9a"))
		mb.box(Vector3(x, 2.65, front + 0.035), Vector3(0.9, 0.09, 0.025), Color("f4f0e4"))
	# Sloped striped awning projecting toward the road.
	var stripes := 6
	for i in stripes:
		var x0 := -1.8 + 3.6 * float(i) / float(stripes)
		var x1 := -1.8 + 3.6 * float(i + 1) / float(stripes)
		var c := stripe if i % 2 == 0 else Color("fff6e8")
		mb.quad(Vector3(x0, 3.28, 1.62), Vector3(x0, 2.78, 3.0), Vector3(x1, 2.78, 3.0), Vector3(x1, 3.28, 1.62), c)
	for x in [-1.65, 1.65]:
		mb.box(Vector3(x, 1.55, 2.82), Vector3(0.12, 2.5, 0.12), wood)


static func lifeguard_tower(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var white := Color("f4f2e8")
	var red := Color("e83a38")
	var wood := Color("b88858")
	var floor_y := 4.0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(sx * 1.25, 0.0, sz * 1.0), Vector3(sx * 0.82, floor_y, sz * 0.68), 0.18, wood)
	for z in [-0.78, 0.78]:
		_beam(mb, Vector3(-1.05, 1.8, z), Vector3(1.05, 2.9, z), 0.1, wood.darkened(0.1))
		_beam(mb, Vector3(1.05, 1.8, z), Vector3(-1.05, 2.9, z), 0.1, wood.darkened(0.1))
	mb.box(Vector3(0.0, floor_y + 0.08, 0.0), Vector3(2.8, 0.22, 2.25), wood)
	mb.box(Vector3(0.0, 5.0, -0.05), Vector3(2.35, 1.75, 1.75), white)
	var glass := Color("2f6f9f")
	mb.box(Vector3(0.0, 5.35, 0.855), Vector3(1.8, 0.62, 0.05), glass)
	mb.box(Vector3(-1.205, 5.35, -0.05), Vector3(0.05, 0.62, 1.15), glass.lightened(0.1))
	mb.box(Vector3(1.205, 5.35, -0.05), Vector3(0.05, 0.62, 1.15), glass.lightened(0.1))
	mb.box(Vector3(0.0, 6.02, -0.05), Vector3(2.75, 0.28, 2.1), red)
	# Open railing around the cabin platform.
	for x in [-1.25, 1.25]:
		for z in [-0.95, 0.95]:
			mb.box(Vector3(x, 4.55, z), Vector3(0.09, 0.9, 0.09), white)
	for z in [-0.95, 0.95]:
		mb.box(Vector3(0.0, 4.92, z), Vector3(2.6, 0.09, 0.09), white)
	for x in [-1.25, 1.25]:
		mb.box(Vector3(x, 4.92, 0.0), Vector3(0.09, 0.09, 2.0), white)
	# Ladder leaning down the road-facing side.
	var ladder_x := -0.72
	_beam(mb, Vector3(ladder_x - 0.28, 0.0, 1.75), Vector3(ladder_x - 0.28, floor_y + 0.1, 0.92), 0.08, wood)
	_beam(mb, Vector3(ladder_x + 0.28, 0.0, 1.75), Vector3(ladder_x + 0.28, floor_y + 0.1, 0.92), 0.08, wood)
	for i in 6:
		var t := (float(i) + 0.5) / 6.0
		var y := lerpf(0.25, floor_y - 0.15, t)
		var z := lerpf(1.68, 0.96, t)
		_beam(mb, Vector3(ladder_x - 0.3, y, z), Vector3(ladder_x + 0.3, y, z), 0.06, wood.lightened(0.08))
	# Flag pole and simple red flag.
	mb.box(Vector3(0.9, 7.1, 0.5), Vector3(0.08, 2.1, 0.08), Color("e8e8e8"))
	var flap := rng.randf_range(0.08, 0.22)
	mb.tri(Vector3(0.94, 7.9, 0.5), Vector3(0.94, 7.25, 0.5), Vector3(2.0, 7.55, 0.5 + flap), red)


static func hotel(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var walls := [Color("f2c8c8"), Color("f5dfb8"), Color("c8e8f0"), Color("e8d8f2"), Color("f2f0d8")]
	var wall: Color = walls[rng.randi() % walls.size()]
	var floors := rng.randi_range(4, 8)
	var floor_h := 3.0
	var w := rng.randf_range(12.0, 16.0)
	var d := rng.randf_range(7.5, 9.5)
	var h := float(floors) * floor_h
	mb.box(Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d), wall)
	mb.box(Vector3(0.0, h + 0.25, 0.0), Vector3(w + 0.5, 0.5, d + 0.5), wall.darkened(0.12))
	var glass := Color("33708f")
	var slab := Color("f4f0e8")
	var front := d * 0.5
	for f in floors:
		var y := float(f) * floor_h
		mb.box(Vector3(0.0, y + 1.55, front + 0.035), Vector3(w - 1.5, 1.1, 0.05), glass.darkened(0.05 if f % 2 == 0 else 0.0))
		if f > 0:
			mb.box(Vector3(0.0, y + 0.1, front + 0.55), Vector3(w - 1.2, 0.2, 1.15), slab)
			mb.box(Vector3(0.0, y + 0.72, front + 1.05), Vector3(w - 1.4, 0.16, 0.12), slab.darkened(0.08))
	mb.box(Vector3(0.0, 1.15, front + 0.06), Vector3(2.2, 2.3, 0.08), Color("5a4638"))
	var sign_col := Color("e84a68") if rng.randf() < 0.5 else Color("2f8fd8")
	mb.box(Vector3(0.0, h + 1.25, 0.0), Vector3(7.0, 1.6, 0.55), sign_col)
	Props.block_text(mb, "HOTEL", h + 0.78, 0.31, 0.28, Color("fff6d8"))


static func rock_arch(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var bands := [Color("b84f32"), Color("d8763f"), Color("e59a52"), Color("9e422e")]
	# Two chunky faceted legs, built as overlapping tapered sections.
	for side in [-1.0, 1.0]:
		var x: float = side * 12.0
		var y0 := 0.0
		for s in 3:
			var y1: float = [3.2, 6.0, 8.6][s]
			var r0: float = [5.0, 4.3, 3.8][s]
			var r1: float = [4.3, 3.8, 3.2][s]
			var col: Color = bands[(s + (0 if side < 0.0 else 1)) % bands.size()]
			_rock_section(mb, rng, Vector3(x + rng.randf_range(-0.3, 0.3), y0, rng.randf_range(-0.25, 0.25)), Vector3(x, y1, 0.0), r0, r1, col)
			y0 = y1 - 0.25
	# Chunky stones following a semicircular span.
	var segments := 8
	for i in segments:
		var a0 := PI - PI * float(i) / float(segments)
		var a1 := PI - PI * float(i + 1) / float(segments)
		var p0 := Vector3(cos(a0) * 12.0, 8.0 + sin(a0) * 9.0, rng.randf_range(-0.3, 0.3))
		var p1 := Vector3(cos(a1) * 12.0, 8.0 + sin(a1) * 9.0, rng.randf_range(-0.3, 0.3))
		var width := rng.randf_range(3.2, 4.2)
		var col: Color = bands[(i + 1) % bands.size()]
		_beam(mb, p0, p1, width, col)


static func water_tower(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var leg := Color("68737d")
	var tank_cols := [Color("c84a3a"), Color("4a90b8"), Color("c8c4b8")]
	var tank_col: Color = tank_cols[rng.randi() % tank_cols.size()]
	var top_y := 7.4
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(sx * 2.25, 0.0, sz * 2.25), Vector3(sx * 1.45, top_y, sz * 1.45), 0.18, leg)
	for z in [-1.0, 1.0]:
		_beam(mb, Vector3(-1.9, 1.7, z * 1.9), Vector3(1.65, 5.8, z * 1.65), 0.09, leg.darkened(0.1))
		_beam(mb, Vector3(1.9, 1.7, z * 1.9), Vector3(-1.65, 5.8, z * 1.65), 0.09, leg.darkened(0.1))
	for x in [-1.0, 1.0]:
		_beam(mb, Vector3(x * 1.9, 1.7, -1.9), Vector3(x * 1.65, 5.8, 1.65), 0.09, leg.darkened(0.1))
		_beam(mb, Vector3(x * 1.9, 1.7, 1.9), Vector3(x * 1.65, 5.8, -1.65), 0.09, leg.darkened(0.1))
	mb.disc(Vector3(0.0, top_y + 0.02, 0.0), 2.9, 8, tank_col.darkened(0.2))
	mb.cylinder(Vector3(0.0, top_y, 0.0), 3.0, 3.4, 8, tank_col, tank_col.lightened(0.08))
	mb.cone(Vector3(0.0, top_y + 3.4, 0.0), 3.25, 1.75, 8, Color("7a4440"))
	# Ladder up one side.
	_beam(mb, Vector3(2.35, 0.0, 0.35), Vector3(2.8, top_y + 0.4, 0.35), 0.06, leg)
	_beam(mb, Vector3(2.35, 0.0, 0.85), Vector3(2.8, top_y + 0.4, 0.85), 0.06, leg)
	for i in 7:
		var y := 0.6 + float(i) * 0.9
		var x := lerpf(2.38, 2.75, y / top_y)
		_beam(mb, Vector3(x, y, 0.35), Vector3(x, y, 0.85), 0.045, leg)


static func gas_station(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var red := Color("e3382f")
	var white := Color("f4f2e8")
	var metal := Color("8b959e")
	# Canopy and four pillars.
	for x in [-1.6, 5.6]:
		for z in [-2.4, 2.4]:
			mb.box(Vector3(x, 2.5, z), Vector3(0.32, 5.0, 0.32), metal)
	mb.box(Vector3(2.0, 5.25, 0.0), Vector3(9.5, 0.55, 6.5), white, white.lightened(0.04))
	mb.box(Vector3(2.0, 5.0, 3.28), Vector3(9.6, 0.5, 0.08), red)
	# Two compact pumps.
	for x in [0.4, 3.6]:
		mb.box(Vector3(x, 0.25, 0.0), Vector3(1.1, 0.5, 1.0), Color("3a3a42"))
		mb.box(Vector3(x, 1.1, 0.0), Vector3(0.8, 1.3, 0.65), red if x < 1.0 else Color("2f8fd8"))
		mb.box(Vector3(x, 1.35, 0.36), Vector3(0.55, 0.4, 0.05), Color("eaf4f8"))
		_beam(mb, Vector3(x + 0.42, 1.2, -0.2), Vector3(x + 0.8, 0.8, -0.45), 0.045, Color("1a1a1a"))
	# Small shop.
	var shop_col := Color("f2d8b0") if rng.randf() < 0.5 else Color("d8ecf2")
	mb.box(Vector3(-6.2, 2.0, -0.6), Vector3(5.2, 4.0, 5.0), shop_col)
	Props.gable_roof(mb, 5.8, 5.6, 4.0, 1.4, Color("5a5a62"))
	mb.box(Vector3(-6.2, 2.2, 1.94), Vector3(3.7, 1.35, 0.06), Color("3f7898"))
	mb.box(Vector3(-7.6, 1.3, 1.98), Vector3(0.9, 2.1, 0.07), Color("5a3a28"))
	# Tall road sign.
	mb.box(Vector3(8.2, 4.6, 0.0), Vector3(0.28, 9.2, 0.28), metal)
	mb.box(Vector3(8.2, 8.1, 0.0), Vector3(4.2, 2.4, 0.45), red)
	_offset_text(mb, 8.2, "GAS", 7.45, 0.26, 0.34, Color("fff6d8"))


static func windpump(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var steel := Color("9aa4aa")
	var h := rng.randf_range(9.5, 11.5)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(sx * 1.55, 0.0, sz * 1.55), Vector3(sx * 0.38, h, sz * 0.38), 0.11, steel)
	for level in [0.28, 0.58]:
		var y0: float = h * level
		var y1: float = h * (level + 0.25)
		var r0: float = lerpf(1.55, 0.38, level)
		var r1: float = lerpf(1.55, 0.38, level + 0.25)
		for zsign in [-1.0, 1.0]:
			_beam(mb, Vector3(-r0, y0, zsign * r0), Vector3(r1, y1, zsign * r1), 0.055, steel.darkened(0.1))
			_beam(mb, Vector3(r0, y0, zsign * r0), Vector3(-r1, y1, zsign * r1), 0.055, steel.darkened(0.1))
		for xsign in [-1.0, 1.0]:
			_beam(mb, Vector3(xsign * r0, y0, -r0), Vector3(xsign * r1, y1, r1), 0.055, steel.darkened(0.1))
			_beam(mb, Vector3(xsign * r0, y0, r0), Vector3(xsign * r1, y1, -r1), 0.055, steel.darkened(0.1))
	mb.box(Vector3(0.0, h + 0.1, 0.0), Vector3(1.0, 0.18, 1.0), steel.darkened(0.12))
	# Twelve-blade fan in the x/y plane, facing +z.
	var hub := Vector3(0.0, h + 1.0, 0.52)
	var rot := rng.randf() * TAU
	for i in 12:
		var a := rot + TAU * float(i) / 12.0
		var dir := Vector3(cos(a), sin(a), 0.0)
		var side := Vector3(-sin(a), cos(a), 0.0)
		var p0 := hub + dir * 0.55 + side * 0.16
		var p1 := hub + dir * 0.55 - side * 0.16
		var p2 := hub + dir * 4.1 - side * 0.42
		var p3 := hub + dir * 4.1 + side * 0.42
		mb.quad(p0, p1, p2, p3, Color("d8dde0") if i % 2 == 0 else Color("b8c0c5"))
	mb.box(hub, Vector3(0.45, 0.45, 0.45), steel.darkened(0.15))
	# Tail boom and vane behind the fan.
	_beam(mb, hub + Vector3(0.0, 0.0, -0.2), Vector3(0.0, h + 1.0, -2.8), 0.08, steel)
	mb.quad(Vector3(0.0, h + 0.45, -2.75), Vector3(0.0, h + 1.55, -2.75), Vector3(0.0, h + 1.85, -4.0), Vector3(0.0, h + 0.2, -4.0), Color("d8dde0"))


static func snow_pine(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var dark := Props.jitter(Color("285f38"), rng, 0.08)
	var snow := Color("f4f8f8")
	var trunk := Color("6a4a30")
	var h := rng.randf_range(9.0, 13.0)
	mb.cylinder(Vector3.ZERO, 0.34, h * 0.24, 5, trunk, trunk)
	var rot := rng.randf() * TAU
	for i in 3:
		var t := float(i) / 3.0
		var base := h * (0.17 + t * 0.25)
		var radius := h * 0.31 * (1.0 - t * 0.3)
		var height := h * (0.43 - t * 0.05)
		var green := dark.lightened(t * 0.07)
		mb.cone(Vector3(0.0, base, 0.0), radius, height, 6, green, rot + t, 0.12)
		# The cap has a slightly different slope and radius, so it intersects the
		# green cone instead of z-fighting with it.
		var cap_base := base + height * 0.48
		var cap_radius := radius * 0.53
		mb.cone(Vector3(0.0, cap_base, 0.0), cap_radius, height * 0.55, 6, snow, rot + t, 0.04)


static func church(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var white := Color("f4f2e8")
	var roof := Color("303842")
	var glass := Color("3d7298")
	var stone := Props.jitter(white, rng, 0.025)
	mb.box(Vector3(0.0, 2.5, -0.8), Vector3(6.0, 5.0, 8.5), stone)
	Props.gable_roof(mb, 6.8, 9.2, 5.0, 2.5, roof)
	# Front steeple tower.
	mb.box(Vector3(0.0, 3.6, 4.0), Vector3(2.7, 7.2, 2.5), stone.lightened(0.02))
	mb.box(Vector3(0.0, 7.35, 4.0), Vector3(3.0, 0.3, 2.8), roof.darkened(0.1))
	mb.cone(Vector3(0.0, 7.5, 4.0), 1.9, 4.2, 4, roof, PI * 0.25, 0.08)
	# Door, windows, and a small cross on the spire.
	mb.box(Vector3(0.0, 1.5, 5.28), Vector3(1.25, 2.8, 0.07), Color("5a3828"))
	for x in [-1.9, 1.9]:
		for z in [-2.8, -0.4, 2.0]:
			mb.box(Vector3(x, 2.9, z), Vector3(0.06, 1.45, 0.75), glass)
	for x in [-0.72, 0.72]:
		mb.box(Vector3(x, 5.25, 5.27), Vector3(0.7, 1.25, 0.06), glass.lightened(0.06))
	mb.box(Vector3(0.0, 12.0, 4.0), Vector3(0.11, 1.0, 0.11), Color("e8e8e8"))
	mb.box(Vector3(0.0, 12.1, 4.0), Vector3(0.62, 0.11, 0.11), Color("e8e8e8"))


static func cable_pylon(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var steel := Color("707a84") if rng.randf() < 0.7 else Color("8a4f42")
	var height := 25.0
	var levels := [0.0, 8.0, 16.0, 25.0]
	var widths := [4.4, 3.2, 2.0, 1.2]
	var signs := [-1.0, 1.0]
	# Corner legs.
	for li in 3:
		for sx in signs:
			for sz in signs:
				_beam(mb, Vector3(sx * widths[li] * 0.5, levels[li], sz * widths[li] * 0.5), Vector3(sx * widths[li + 1] * 0.5, levels[li + 1], sz * widths[li + 1] * 0.5), 0.18, steel)
	# Horizontal rings at the upper levels.
	for li in range(1, 4):
		var w: float = widths[li] * 0.5
		var y: float = levels[li]
		for face in 4:
			var a := Vector3(-w, y, -w)
			var b := Vector3(w, y, -w)
			var c := Vector3(w, y, w)
			var d := Vector3(-w, y, w)
			var pts := [a, b, c, d]
			_beam(mb, pts[face], pts[(face + 1) % 4], 0.09, steel.darkened(0.08))
	# One diagonal on each face per level, alternating direction.
	for li in 3:
		for face in 4:
			var w0: float = widths[li] * 0.5
			var w1: float = widths[li + 1] * 0.5
			var y0: float = levels[li]
			var y1: float = levels[li + 1]
			var ring0 := [Vector3(-w0, y0, -w0), Vector3(w0, y0, -w0), Vector3(w0, y0, w0), Vector3(-w0, y0, w0)]
			var ring1 := [Vector3(-w1, y1, -w1), Vector3(w1, y1, -w1), Vector3(w1, y1, w1), Vector3(-w1, y1, w1)]
			var a: Vector3 = ring0[face]
			var b: Vector3 = ring1[(face + 1) % 4]
			if (li + face) % 2 == 1:
				a = ring0[(face + 1) % 4]
				b = ring1[face]
			_beam(mb, a, b, 0.07, steel.lightened(0.05))
	# Cross arm and cable sheave housings.
	_beam(mb, Vector3(-4.2, height + 0.4, 0.0), Vector3(4.2, height + 0.4, 0.0), 0.28, steel)
	_beam(mb, Vector3(0.0, height - 0.2, 0.0), Vector3(0.0, height + 0.4, 0.0), 0.18, steel)
	for x in [-3.2, 3.2]:
		mb.box(Vector3(x, height + 0.1, 0.0), Vector3(0.75, 0.75, 0.9), Color("3a3f44"))
		mb.box(Vector3(x, height + 0.1, 0.48), Vector3(0.45, 0.45, 0.08), Color("202428"))


static func radio_tower(mb: MeshBuilder, _rng: RandomNumberGenerator) -> void:
	var red := Color("d8352c")
	var white := Color("f0f0ea")
	var height := 60.0
	var sections := 5
	var section_h := height / float(sections)
	var angles := [0.0, TAU / 3.0, TAU * 2.0 / 3.0]
	var level_pts: Array = []
	for li in sections + 1:
		var y := float(li) * section_h
		var radius := lerpf(3.3, 0.65, float(li) / float(sections))
		var ring: Array[Vector3] = []
		for a in angles:
			ring.push_back(Vector3(cos(a) * radius, y, sin(a) * radius))
		level_pts.push_back(ring)
	for s in sections:
		var col := red if s % 2 == 0 else white
		for leg in 3:
			_beam(mb, level_pts[s][leg], level_pts[s + 1][leg], 0.16, col)
		# Ring at the section top.
		for leg in 3:
			_beam(mb, level_pts[s + 1][leg], level_pts[s + 1][(leg + 1) % 3], 0.075, col.darkened(0.08))
		# Two diagonal faces per section keeps the mast readable within budget.
		for face in 2:
			var leg0 := (s + face) % 3
			var leg1 := (leg0 + 1) % 3
			_beam(mb, level_pts[s][leg0], level_pts[s + 1][leg1], 0.06, col.lightened(0.04))
	# Aviation lights at three heights.
	for y in [20.0, 40.0, 60.0]:
		mb.box(Vector3(0.0, y, 0.0), Vector3(0.42, 0.42, 0.42), MeshBuilder.emissive(Color("ff2020")))
	_beam(mb, Vector3(0.0, height, 0.0), Vector3(0.0, height + 5.0, 0.0), 0.09, white)


static func overhead_sign(mb: MeshBuilder, _rng: RandomNumberGenerator) -> void:
	var steel := Color("8b969e")
	var green := Color("147a3c")
	var h := 7.6
	for x in [-11.0, 11.0]:
		mb.box(Vector3(x, h * 0.5, 0.0), Vector3(0.62, h, 0.72), steel)
		mb.box(Vector3(x, 0.15, 0.0), Vector3(1.4, 0.3, 1.4), steel.darkened(0.12))
	mb.box(Vector3(0.0, h, 0.0), Vector3(22.8, 0.65, 0.8), steel)
	# Simple diagonal truss along the top beam.
	for i in 8:
		var x0 := -10.5 + float(i) * 21.0 / 8.0
		var x1 := -10.5 + float(i + 1) * 21.0 / 8.0
		_beam(mb, Vector3(x0, h - 0.25, -0.15), Vector3(x1, h + 1.0, -0.15), 0.09, steel.darkened(0.08))
	for panel in [[-5.3, "EXIT 7"], [5.3, "COAST"]]:
		var x: float = panel[0]
		var word: String = panel[1]
		mb.box(Vector3(x, 5.45, 0.0), Vector3(9.0, 3.0, 0.42), green)
		mb.box(Vector3(x, 5.45, 0.235), Vector3(8.65, 2.65, 0.035), green.lightened(0.06))
		_offset_text(mb, x, word, 4.72, 0.285, 0.28, Color("f4fff4"))
		_beam(mb, Vector3(x - 3.5, h - 0.1, 0.0), Vector3(x - 3.5, 6.95, 0.0), 0.07, steel)
		_beam(mb, Vector3(x + 3.5, h - 0.1, 0.0), Vector3(x + 3.5, 6.95, 0.0), 0.07, steel)


static func apartment_block(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var walls := [Color("c8b8a8"), Color("d8c8b0"), Color("b8c4c8"), Color("d8b0a0")]
	var wall: Color = walls[rng.randi() % walls.size()]
	var floors := rng.randi_range(5, 12)
	var floor_h := 3.0
	var w := rng.randf_range(12.0, 16.0)
	var d := rng.randf_range(8.0, 11.0)
	var h := float(floors) * floor_h
	mb.box(Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d), wall)
	mb.box(Vector3(0.0, h + 0.25, 0.0), Vector3(w + 0.5, 0.5, d + 0.5), wall.darkened(0.18))
	var cols_front := int(w / 3.0)
	var cols_side := int(d / 3.0)
	var glass := Color("315d78")
	var lit := MeshBuilder.emissive(Color("ffd87a"))
	for f in floors:
		var y := float(f) * floor_h + 1.25
		for c in cols_front:
			var x := -w * 0.5 + (float(c) + 0.5) * w / float(cols_front)
			var wc := lit if rng.randf() < 0.08 else glass.lightened(rng.randf_range(-0.06, 0.08))
			mb.quad(Vector3(x - 0.58, y, d * 0.5 + 0.032), Vector3(x - 0.58, y + 1.35, d * 0.5 + 0.032), Vector3(x + 0.58, y + 1.35, d * 0.5 + 0.032), Vector3(x + 0.58, y, d * 0.5 + 0.032), wc)
			mb.quad(Vector3(x + 0.58, y, -d * 0.5 - 0.032), Vector3(x + 0.58, y + 1.35, -d * 0.5 - 0.032), Vector3(x - 0.58, y + 1.35, -d * 0.5 - 0.032), Vector3(x - 0.58, y, -d * 0.5 - 0.032), wc.darkened(0.04))
		for c in cols_side:
			var z := -d * 0.5 + (float(c) + 0.5) * d / float(cols_side)
			var wc2 := glass.darkened(0.02)
			mb.quad(Vector3(w * 0.5 + 0.032, y, z + 0.58), Vector3(w * 0.5 + 0.032, y + 1.35, z + 0.58), Vector3(w * 0.5 + 0.032, y + 1.35, z - 0.58), Vector3(w * 0.5 + 0.032, y, z - 0.58), wc2)
			mb.quad(Vector3(-w * 0.5 - 0.032, y, z - 0.58), Vector3(-w * 0.5 - 0.032, y + 1.35, z - 0.58), Vector3(-w * 0.5 - 0.032, y + 1.35, z + 0.58), Vector3(-w * 0.5 - 0.032, y, z + 0.58), wc2)
	mb.box(Vector3(0.0, 1.25, d * 0.5 + 0.05), Vector3(2.1, 2.5, 0.08), Color("34302c"))
	mb.box(Vector3(w * 0.28, h + 1.25, 0.0), Vector3(2.0, 2.0, 2.0), wall.darkened(0.1))


static func hay_bales(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var count := rng.randi_range(3, 6)
	var positions := [
		Vector2(-2.2, -0.7), Vector2(0.0, 0.2), Vector2(2.1, -0.4),
		Vector2(-1.0, 1.7), Vector2(1.35, 1.8), Vector2(3.4, 1.1),
	]
	for i in count:
		var p: Vector2 = positions[i]
		var r := rng.randf_range(0.85, 1.15)
		var center := Vector3(p.x + rng.randf_range(-0.25, 0.25), r, p.y + rng.randf_range(-0.25, 0.25))
		var col := Props.jitter(Color("d8a93e"), rng, 0.08)
		_horizontal_cylinder(mb, center, r, rng.randf_range(1.35, 1.7), 8, rng.randf() * TAU, col, col.darkened(0.13))


static func cow(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var white := Color("f1eee5")
	var black := Color("181818")
	var pink := Color("d89a9a")
	# Body is 1.5 m; head and muzzle bring the silhouette to about 2 m.
	mb.box(Vector3(0.0, 1.05, 0.0), Vector3(1.5, 0.78, 0.68), white)
	for x in [-0.52, 0.52]:
		for z in [-0.23, 0.23]:
			mb.box(Vector3(x, 0.36, z), Vector3(0.18, 0.72, 0.18), black if rng.randf() < 0.35 else white)
	mb.box(Vector3(0.82, 1.18, 0.0), Vector3(0.35, 0.42, 0.42), white)
	mb.box(Vector3(1.1, 1.22, 0.0), Vector3(0.45, 0.48, 0.46), white)
	mb.box(Vector3(1.35, 1.12, 0.0), Vector3(0.18, 0.26, 0.38), pink)
	for z in [-0.22, 0.22]:
		mb.box(Vector3(1.05, 1.5, z), Vector3(0.22, 0.1, 0.16), white.darkened(0.08))
	# Raised black patches; they sit proud of the white surfaces, avoiding z-fighting.
	mb.box(Vector3(-0.28, 1.1, 0.355), Vector3(0.62, 0.44, 0.035), black)
	mb.box(Vector3(0.34, 0.98, -0.355), Vector3(0.52, 0.36, 0.035), black)
	mb.box(Vector3(-0.15, 1.46, -0.08), Vector3(0.55, 0.035, 0.34), black)
	mb.box(Vector3(1.13, 1.31, 0.245), Vector3(0.25, 0.25, 0.03), black)
	_beam(mb, Vector3(-0.78, 1.25, 0.0), Vector3(-1.02, 0.75, 0.05), 0.05, black)
	mb.box(Vector3(0.28, 0.66, 0.0), Vector3(0.28, 0.18, 0.24), pink.lightened(0.08))


static func hot_air_balloon(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var altitude := rng.randf_range(40.0, 80.0)
	var gores := [
		Color("e83a3a"), Color("f6e04a"), Color("2f8fd8"), Color("f28c28"),
		Color("e83a3a"), Color("f6e04a"), Color("2f8fd8"), Color("f28c28"),
	]
	var base_y := altitude + 2.8
	var profile := [
		[0.0, 0.65], [0.9, 2.5], [2.2, 4.0], [4.0, 4.8],
		[6.0, 4.55], [8.0, 3.35], [9.6, 1.35], [10.3, 0.35],
	]
	var rings: Array = []
	for row in profile:
		var y: float = base_y + row[0]
		var radius: float = row[1]
		var ring: Array[Vector3] = []
		for i in 8:
			var a := TAU * float(i) / 8.0
			ring.push_back(Vector3(cos(a) * radius, y, sin(a) * radius))
		rings.push_back(ring)
	mb.loft(rings, gores)
	# Cap both small end openings.
	var bottom := rings[0] as Array[Vector3]
	var top := rings[rings.size() - 1] as Array[Vector3]
	for i in 8:
		var k := (i + 1) % 8
		var gc: Color = gores[i]
		mb.tri(Vector3(0.0, base_y, 0.0), bottom[k], bottom[i], gc.darkened(0.05))
		mb.tri(Vector3(0.0, base_y + 10.3, 0.0), top[i], top[k], gc.lightened(0.04))
	# Basket and four suspension ropes.
	var wicker := Color("8a5a32")
	mb.box(Vector3(0.0, altitude + 0.55, 0.0), Vector3(1.7, 1.1, 1.7), wicker, wicker.lightened(0.08), false)
	mb.box(Vector3(0.0, altitude + 1.13, 0.0), Vector3(1.9, 0.16, 1.9), wicker.darkened(0.12))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(sx * 0.75, altitude + 1.15, sz * 0.75), Vector3(sx * 1.8, base_y + 1.1, sz * 1.8), 0.045, Color("4a3424"))


static func ferris_wheel(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var steel := Color("e8e8e8")
	var red := Color("e83a3a")
	var center := Vector3(0.0, 22.0, 0.0)
	var radius := 19.0
	var sides := 12
	var rot := rng.randf() * TAU
	var pts_front: Array[Vector3] = []
	var pts_back: Array[Vector3] = []
	var pts_mid: Array[Vector3] = []
	for i in sides:
		var a := rot + TAU * float(i) / float(sides)
		var p := center + Vector3(cos(a) * radius, sin(a) * radius, 0.0)
		pts_mid.push_back(p)
		pts_front.push_back(p + Vector3(0.0, 0.0, 0.8))
		pts_back.push_back(p + Vector3(0.0, 0.0, -0.8))
	# Twin rims, alternating red and white.
	for i in sides:
		var k := (i + 1) % sides
		var col := red if i % 2 == 0 else steel
		_beam(mb, pts_front[i], pts_front[k], 0.32, col)
		_beam(mb, pts_back[i], pts_back[k], 0.32, col)
	# Six full-length spokes and cross ties at alternate rim vertices.
	for i in 6:
		_beam(mb, pts_mid[i], pts_mid[(i + 6) % sides], 0.18, steel.darkened(0.08))
	for i in range(0, sides, 2):
		_beam(mb, pts_front[i], pts_back[i], 0.12, steel)
	mb.box(center, Vector3(1.1, 1.1, 2.2), steel.darkened(0.12))
	# A-frame supports, splayed in x and z.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(sx * 8.5, 0.0, sz * 3.2), center + Vector3(0.0, 0.0, sz * 0.7), 0.34, steel)
		_beam(mb, Vector3(sx * 8.5, 0.2, -3.2), Vector3(sx * 8.5, 0.2, 3.2), 0.25, steel.darkened(0.08))
	# Upright colourful gondolas hanging from each rim point.
	var palette := [Color("f2c230"), Color("2f8fd8"), Color("e84a68"), Color("3ab86a"), Color("ff8a3a"), Color("8a5aff")]
	for i in sides:
		var p := pts_mid[i]
		_beam(mb, p, p + Vector3(0.0, -1.35, 0.0), 0.08, Color("30343a"))
		var gc: Color = palette[i % palette.size()]
		mb.box(p + Vector3(0.0, -2.25, 0.0), Vector3(2.25, 1.55, 1.8), gc, gc.lightened(0.1))
		mb.box(p + Vector3(0.0, -1.45, 0.0), Vector3(2.45, 0.18, 1.95), gc.darkened(0.14))


static func palm_cluster(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var base := mb.xform
	var placements := [
		[Vector3(-2.2, 0.0, -0.6), 1.08],
		[Vector3(2.0, 0.0, -0.1), 0.86],
		[Vector3(0.1, 0.0, 2.0), 0.66],
	]
	for item in placements:
		var pos: Vector3 = item[0]
		var scale: float = item[1]
		mb.xform = base * Transform3D(Basis.IDENTITY.scaled(Vector3(scale, scale, scale)), pos)
		Props.palm(mb, rng)
	mb.xform = base
