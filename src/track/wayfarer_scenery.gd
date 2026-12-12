class_name WayfarerScenery
extends RefCounted
## Original flat-poly scenery for the Wayfarer cup. Pieces are built in local
## space, y up, with their detailed face toward +z. The caller owns mb.xform.


static func build(mb: MeshBuilder, kind: String, rng: RandomNumberGenerator) -> void:
	match kind:
		"sakura_pass_monument":
			_sakura_monument(mb, rng)
		"sakura_pass_a":
			_cherry_tree(mb, rng, 1.0)
		"sakura_pass_b":
			_torii(mb, rng, 1.0)
		"tidekeep_monument":
			_tidekeep_monument(mb, rng)
		"tidekeep_a":
			_half_timber_house(mb, rng)
		"tidekeep_b":
			_pennant_turret(mb, rng)
		"lantern_vale_monument":
			_lantern_monument(mb, rng)
		"lantern_vale_a":
			_fairy_chimneys(mb, rng)
		"lantern_vale_b":
			_small_balloon(mb, rng)
		"redwood_rush_monument":
			_redwood_monument(mb, rng)
		"redwood_rush_a":
			_fern(mb, rng, Vector3.ZERO, 1.0)
		"redwood_rush_b":
			_young_sequoia(mb, rng)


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


static func _capped_band(mb: MeshBuilder, lower: Array, upper: Array, side: Color, top: Color, bottom: Color) -> void:
	var n := lower.size()
	var cl := Vector3.ZERO
	var cu := Vector3.ZERO
	for i in n:
		cl += lower[i]
		cu += upper[i]
	cl /= float(n)
	cu /= float(n)
	for i in n:
		var j := (i + 1) % n
		mb.quad(lower[i], lower[j], upper[j], upper[i], side)
		mb.tri(cu, upper[i], upper[j], top)
		mb.tri(cl, lower[j], lower[i], bottom)


## Closed tapered vertical stone or timber section. Both end caps are drawn.
static func _frustum(mb: MeshBuilder, c0: Vector3, c1: Vector3, r0: float, r1: float, sides: int, col: Color, rot: float = 0.0, top: Color = Color(-1, 0, 0)) -> void:
	var lower: Array[Vector3] = []
	var upper: Array[Vector3] = []
	for i in sides:
		var a := rot + TAU * float(i) / float(sides)
		var d := Vector3(cos(a), 0.0, sin(a))
		lower.push_back(c0 + d * r0)
		upper.push_back(c1 + d * r1)
	var tc := col if top.r < 0.0 else top
	_capped_band(mb, lower, upper, col, tc, col.darkened(0.16))


## Axis-aligned box rotated only around y. Fully capped, including its bottom.
static func _oriented_box(mb: MeshBuilder, center: Vector3, size: Vector3, angle: float, col: Color, top: Color = Color(-1, 0, 0)) -> void:
	var ux := Vector3(cos(angle), 0.0, sin(angle)) * size.x * 0.5
	var uz := Vector3(-sin(angle), 0.0, cos(angle)) * size.z * 0.5
	var uy := Vector3(0.0, size.y * 0.5, 0.0)
	mb.hexahedron([
		center - ux - uy - uz, center + ux - uy - uz, center + ux - uy + uz, center - ux - uy + uz,
		center - ux + uy - uz, center + ux + uy - uz, center + ux + uy + uz, center - ux + uy + uz,
	], col, top, false)


## Faceted closed blob used for blossom masses, foliage and rocks.
static func _blob(mb: MeshBuilder, rng: RandomNumberGenerator, c: Vector3, r: Vector3, col: Color) -> void:
	var n := 6
	var ring_lo: Array[Vector3] = []
	var ring_hi: Array[Vector3] = []
	var rot := rng.randf() * TAU
	for i in n:
		var a := rot + TAU * float(i) / float(n)
		var j := rng.randf_range(0.86, 1.14)
		ring_lo.push_back(c + Vector3(cos(a) * r.x * j, -r.y * 0.22, sin(a) * r.z * j))
		var a2 := a + PI / float(n)
		var j2 := rng.randf_range(0.8, 1.05)
		ring_hi.push_back(c + Vector3(cos(a2) * r.x * 0.76 * j2, r.y * 0.34, sin(a2) * r.z * 0.76 * j2))
	var top := c + Vector3(0.0, r.y, 0.0)
	var bottom := c + Vector3(0.0, -r.y * 0.72, 0.0)
	for i in n:
		var k := (i + 1) % n
		mb.tri(ring_lo[i], ring_hi[i], ring_lo[k], col)
		mb.tri(ring_hi[i], ring_hi[k], ring_lo[k], col.darkened(0.06))
		mb.tri(ring_hi[i], top, ring_hi[k], col.lightened(0.05))
		mb.tri(ring_lo[i], ring_lo[k], bottom, col.darkened(0.15))


## Closed gable roof with ridge parallel to z. The underside is dropped a
## little into the walls so the overhang has no coplanar face.
static func _roof_prism(mb: MeshBuilder, c: Vector3, w: float, d: float, y: float, peak: float, col: Color, gable: Color) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var yy := y - 0.06
	var a := c + Vector3(-hw, yy, -hd)
	var b := c + Vector3(hw, yy, -hd)
	var d0 := c + Vector3(hw, yy, hd)
	var e := c + Vector3(-hw, yy, hd)
	var r0 := c + Vector3(0.0, y + peak, -hd)
	var r1 := c + Vector3(0.0, y + peak, hd)
	mb.quad(a, b, d0, e, col.darkened(0.18))
	mb.quad(e, r1, r0, a, col.lightened(0.04))
	mb.quad(b, r0, r1, d0, col.darkened(0.09))
	mb.tri(a, r0, b, gable)
	mb.tri(d0, r1, e, gable)
	_beam(mb, r0, r1, 0.26, col.darkened(0.16))


static func _pagoda_eave(mb: MeshBuilder, c: Vector3, y: float, half: float, col: Color) -> void:
	var lift := 0.52
	var lower := [
		c + Vector3(-half, y + lift, -half), c + Vector3(0.0, y, -half),
		c + Vector3(half, y + lift, -half), c + Vector3(half, y, 0.0),
		c + Vector3(half, y + lift, half), c + Vector3(0.0, y, half),
		c + Vector3(-half, y + lift, half), c + Vector3(-half, y, 0.0),
	]
	var h2 := half * 0.56
	var y2 := y + 1.42
	var upper := [
		c + Vector3(-h2, y2 + lift * 0.35, -h2), c + Vector3(0.0, y2, -h2),
		c + Vector3(h2, y2 + lift * 0.35, -h2), c + Vector3(h2, y2, 0.0),
		c + Vector3(h2, y2 + lift * 0.35, h2), c + Vector3(0.0, y2, h2),
		c + Vector3(-h2, y2 + lift * 0.35, h2), c + Vector3(-h2, y2, 0.0),
	]
	_capped_band(mb, lower, upper, col, col.lightened(0.05), col.darkened(0.24))
	mb.cone(c + Vector3(0.0, y2 - 0.04, 0.0), h2 * 0.9, 1.12, 4, col.lightened(0.02), PI * 0.25, 0.08)


static func _front_window(mb: MeshBuilder, x: float, y: float, z: float, w: float, h: float, frame: Color, glass: Color) -> void:
	mb.box(Vector3(x, y, z), Vector3(w + 0.28, h + 0.28, 0.12), frame, frame, false)
	mb.box(Vector3(x, y - h * 0.08, z + 0.065), Vector3(w, h * 0.78, 0.08), glass, glass, false)
	mb.tri(Vector3(x - w * 0.5, y + h * 0.31, z + 0.11), Vector3(x + w * 0.5, y + h * 0.31, z + 0.11), Vector3(x, y + h * 0.55, z + 0.11), glass.lightened(0.08))


static func _crenellations(mb: MeshBuilder, c: Vector3, w: float, d: float, y: float, col: Color) -> void:
	var nx := maxi(2, int(w / 1.5))
	for i in nx:
		var x := c.x - w * 0.5 + (float(i) + 0.5) * w / float(nx)
		for zs in [-1.0, 1.0]:
			mb.box(Vector3(x, y + 0.32, c.z + zs * d * 0.5), Vector3(0.78, 0.8, 0.58), col, col.lightened(0.04), false)
	var nz := maxi(2, int(d / 1.5))
	for i in nz:
		var z := c.z - d * 0.5 + (float(i) + 0.5) * d / float(nz)
		for xs in [-1.0, 1.0]:
			mb.box(Vector3(c.x + xs * w * 0.5, y + 0.32, z), Vector3(0.58, 0.8, 0.78), col, col.lightened(0.04), false)


static func _pennant(mb: MeshBuilder, rng: RandomNumberGenerator, x: float, y: float, z: float, col: Color) -> void:
	mb.box(Vector3(x, y + 1.0, z), Vector3(0.12, 2.0, 0.12), Color("4b3a32"), Color("4b3a32"), false)
	var flap := rng.randf_range(-0.28, 0.28)
	mb.tri(Vector3(x + 0.08, y + 1.85, z), Vector3(x + 0.08, y + 1.15, z), Vector3(x + 1.65, y + 1.45, z + flap), col)


static func _cherry_tree(mb: MeshBuilder, rng: RandomNumberGenerator, scale: float) -> void:
	var bark := Color("6d3f32")
	var bark_hi := Color("8a5540")
	var pink := Color("f5a8c8")
	var pink_hi := Color("ffd0de")
	var rot := rng.randf() * TAU
	_frustum(mb, Vector3(0.0, -4.0, 0.0), Vector3(0.0, 1.6 * scale, 0.0), 0.55 * scale, 0.38 * scale, 5, bark, rot)
	var fork := Vector3(0.0, 3.0 * scale, 0.0)
	_beam(mb, Vector3(0.0, 1.2 * scale, 0.0), fork, 0.5 * scale, bark_hi)
	var ends := [
		Vector3(-1.7, 5.0, 0.3), Vector3(1.45, 5.35, -0.2),
		Vector3(0.35, 6.0, 1.2), Vector3(-0.55, 5.75, -1.1),
	]
	for i in ends.size():
		var e: Vector3 = ends[i] * scale
		_beam(mb, fork, e, 0.28 * scale, bark if i % 2 == 0 else bark_hi)
		_beam(mb, e, e + Vector3((float(i) - 1.5) * 0.65 * scale, 0.85 * scale, (1.5 - float(i)) * 0.45 * scale), 0.17 * scale, bark.darkened(0.08))
	var masses := [
		[Vector3(-1.9, 5.5, 0.35), Vector3(2.3, 1.7, 2.0), pink],
		[Vector3(1.65, 5.85, -0.15), Vector3(2.5, 1.8, 2.15), pink_hi],
		[Vector3(0.1, 6.55, 0.75), Vector3(2.2, 1.65, 2.1), pink.lightened(0.04)],
	]
	for m in masses:
		_blob(mb, rng, m[0] * scale, m[1] * scale, m[2])
	for i in 5:
		var a := rot + TAU * float(i) / 5.0
		mb.tri(Vector3(0.0, 0.15, 0.0), Vector3(cos(a) * 1.8 * scale, -0.02, sin(a) * 1.8 * scale), Vector3(cos(a + 0.42) * 0.35 * scale, 0.55 * scale, sin(a + 0.42) * 0.35 * scale), bark.darkened(0.12))


static func _torii(mb: MeshBuilder, rng: RandomNumberGenerator, scale: float) -> void:
	var verm := Color("e43d25")
	var verm_hi := Color("ff5a34")
	var black := Color("302622")
	var s := scale
	for x in [-2.65, 2.65]:
		mb.box(Vector3(x * s, 2.6 * s, 0.0), Vector3(0.68 * s, 13.2 * s, 0.68 * s), verm, verm_hi, false)
		mb.box(Vector3(x * s, -3.82 * s, 0.0), Vector3(1.15 * s, 0.55 * s, 1.15 * s), Color("887568"), Color("9a8577"), false)
	# Slightly slanted upper lintel made from three warm vermilion beams.
	_beam(mb, Vector3(-4.0 * s, 8.5 * s, 0.0), Vector3(0.0, 9.0 * s, 0.0), 0.72 * s, verm_hi)
	_beam(mb, Vector3(0.0, 9.0 * s, 0.0), Vector3(4.0 * s, 8.5 * s, 0.0), 0.72 * s, verm_hi)
	mb.box(Vector3(0.0, 9.18 * s, 0.0), Vector3(8.65 * s, 0.32 * s, 0.92 * s), black, black.lightened(0.05), false)
	mb.box(Vector3(0.0, 6.75 * s, 0.0), Vector3(6.2 * s, 0.55 * s, 0.62 * s), verm, verm.lightened(0.04), false)
	mb.box(Vector3(0.0, 7.6 * s, 0.0), Vector3(0.42 * s, 1.55 * s, 0.48 * s), verm.darkened(0.04), verm, false)
	var plaque := MeshBuilder.emissive(Color("ffd66e")) if rng.randf() < 0.35 else Color("ffd66e")
	mb.box(Vector3(0.0, 7.6 * s, 0.31 * s), Vector3(0.62 * s, 0.82 * s, 0.08 * s), plaque, plaque, false)


static func _sakura_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var rock := Color("8d7d70")
	var rock_hi := Color("aa927d")
	var wood := Color("a63d2c")
	var plaster := Color("fff0d8")
	var roof := Color("245d72")
	var gold := Color("f2bc38")
	# Terraced hill, buried far below the verge.
	_frustum(mb, Vector3(0.0, -5.0, 0.0), Vector3(0.0, 0.4, 0.0), 20.5, 17.0, 8, rock, 0.12, rock_hi)
	_frustum(mb, Vector3(0.0, 0.25, 0.0), Vector3(0.0, 2.1, 0.0), 17.0, 14.2, 8, rock.darkened(0.04), 0.12, rock_hi.lightened(0.04))
	mb.box(Vector3(-2.5, 2.25, -3.0), Vector3(15.8, 0.7, 14.8), Color("b8aa95"), Color("c9bba4"), false)
	for x in [-9.8, 4.8]:
		for z in [-9.7, 3.8]:
			mb.box(Vector3(x, 0.0, z), Vector3(1.3, 4.5, 1.3), rock.darkened(0.1), rock, false)
	# Five-storey pagoda. Every tier has a plaster core, red lattice, balcony
	# rails and a thick upturned eave whose underside is fully modeled.
	var pc := Vector3(-2.5, 0.0, -3.0)
	for tier in 5:
		var base_y := 2.5 + float(tier) * 7.5
		var width := 9.2 - float(tier) * 0.8
		var body_h := 4.75
		mb.box(pc + Vector3(0.0, base_y + body_h * 0.5, 0.0), Vector3(width, body_h, width), plaster, plaster.lightened(0.03), false)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				mb.box(pc + Vector3(sx * width * 0.47, base_y + body_h * 0.5, sz * width * 0.47), Vector3(0.36, body_h + 0.15, 0.36), wood, wood.lightened(0.04), false)
		var front := pc.z + width * 0.5 + 0.08
		if tier == 0:
			mb.box(Vector3(pc.x, base_y + 1.7, front), Vector3(1.8, 3.0, 0.13), Color("4d2d25"), Color("4d2d25"), false)
			mb.tri(Vector3(pc.x - 0.9, base_y + 3.2, front + 0.07), Vector3(pc.x + 0.9, base_y + 3.2, front + 0.07), Vector3(pc.x, base_y + 3.9, front + 0.07), gold)
		else:
			for xoff in [-width * 0.23, width * 0.23]:
				_front_window(mb, pc.x + xoff, base_y + 2.55, front, 0.9, 1.35, wood, Color("5a8da0"))
		# Red balcony rail, most visible from the road side.
		var ry := base_y + body_h + 0.25
		for x in [-width * 0.44, 0.0, width * 0.44]:
			mb.box(Vector3(pc.x + x, ry, front + 0.55), Vector3(0.16, 1.0, 0.16), wood.darkened(0.08), wood, false)
		mb.box(Vector3(pc.x, ry + 0.45, front + 0.55), Vector3(width + 0.8, 0.16, 0.16), wood, wood, false)
		_pagoda_eave(mb, pc, base_y + body_h + 0.34, width * 0.5 + 2.15, roof if tier % 2 == 0 else roof.lightened(0.06))
	# Gold spire, rings and flame finial.
	var top_y := 39.4
	mb.cylinder(pc + Vector3(0.0, top_y - 0.2, 0.0), 0.32, 15.8, 6, gold, gold.lightened(0.08), 0.18)
	for i in 5:
		var y := top_y + 2.0 + float(i) * 2.15
		mb.cylinder(pc + Vector3(0.0, y, 0.0), 1.45 - float(i) * 0.2, 0.28, 8, gold, gold.lightened(0.05), 1.45 - float(i) * 0.2)
	mb.cone(pc + Vector3(0.0, top_y + 13.2, 0.0), 0.7, 3.1, 6, MeshBuilder.emissive(Color("ffd95a")), 0.2, 0.08)
	# The precinct reads as one composition: road-facing torii and a mature cherry.
	_cherry_tree_at(mb, rng, Vector3(10.5, 0.0, -2.0), 1.65)
	_torii_at(mb, Vector3(4.2, 0.0, 10.2), 1.28)


static func _cherry_tree_at(mb: MeshBuilder, rng: RandomNumberGenerator, at: Vector3, scale: float) -> void:
	# Offset variant of the roadside cherry, still entirely in local coordinates.
	var bark := Color("6d3f32")
	_beam(mb, at + Vector3(0.0, -4.0, 0.0), at + Vector3(0.0, 3.0 * scale, 0.0), 0.56 * scale, bark)
	var fork := at + Vector3(0.0, 3.1 * scale, 0.0)
	for i in 4:
		var a := TAU * float(i) / 4.0 + 0.35
		var e := fork + Vector3(cos(a) * 1.65 * scale, (2.1 + float(i % 2) * 0.45) * scale, sin(a) * 1.45 * scale)
		_beam(mb, fork, e, 0.25 * scale, bark.lightened(0.06))
		_beam(mb, e, e + Vector3(cos(a + 0.6) * 0.8 * scale, 0.75 * scale, sin(a + 0.6) * 0.8 * scale), 0.15 * scale, bark.darkened(0.05))
	for i in 5:
		var a := TAU * float(i) / 5.0 + 0.2
		var c := fork + Vector3(cos(a) * 1.55 * scale, (2.6 + float(i % 2) * 0.55) * scale, sin(a) * 1.45 * scale)
		_blob(mb, rng, c, Vector3(1.85, 1.45, 1.7) * scale, Color("f5a8c8").lightened(float(i % 3) * 0.035))


static func _torii_at(mb: MeshBuilder, at: Vector3, scale: float) -> void:
	var verm := Color("e43d25")
	var black := Color("302622")
	var s := scale
	for x in [-2.65, 2.65]:
		mb.box(at + Vector3(x * s, 2.6 * s, 0.0), Vector3(0.68 * s, 13.2 * s, 0.68 * s), verm, verm.lightened(0.06), false)
		mb.box(at + Vector3(x * s, -3.82 * s, 0.0), Vector3(1.15 * s, 0.55 * s, 1.15 * s), Color("887568"), Color("9a8577"), false)
	_beam(mb, at + Vector3(-4.0 * s, 8.5 * s, 0.0), at + Vector3(0.0, 9.0 * s, 0.0), 0.72 * s, verm.lightened(0.07))
	_beam(mb, at + Vector3(0.0, 9.0 * s, 0.0), at + Vector3(4.0 * s, 8.5 * s, 0.0), 0.72 * s, verm.lightened(0.07))
	mb.box(at + Vector3(0.0, 9.18 * s, 0.0), Vector3(8.65 * s, 0.32 * s, 0.92 * s), black, black.lightened(0.05), false)
	mb.box(at + Vector3(0.0, 6.75 * s, 0.0), Vector3(6.2 * s, 0.55 * s, 0.62 * s), verm, verm.lightened(0.04), false)
	mb.box(at + Vector3(0.0, 7.6 * s, 0.31 * s), Vector3(0.62 * s, 0.82 * s, 0.08 * s), Color("ffd66e"), Color("ffd66e"), false)


static func _half_timber_house(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var plaster := Color("f2dfb8").lightened(rng.randf_range(-0.03, 0.04))
	var timber := Color("6c3f2b")
	var roof := Color("39718a")
	mb.box(Vector3(0.0, -1.65, 0.0), Vector3(5.6, 4.7, 4.8), Color("9b8b78"), Color("aa9984"), false)
	mb.box(Vector3(0.0, 2.6, 0.0), Vector3(5.2, 5.2, 4.4), plaster, plaster.lightened(0.03), false)
	# Front timber lattice and slightly jettied upper floor.
	mb.box(Vector3(0.0, 4.45, 0.1), Vector3(5.65, 2.3, 4.7), plaster.lightened(0.025), plaster.lightened(0.04), false)
	var z := 2.43
	for x in [-2.2, 0.0, 2.2]:
		mb.box(Vector3(x, 3.25, z), Vector3(0.22, 4.65, 0.14), timber, timber, false)
	for y in [1.65, 3.2, 5.35]:
		mb.box(Vector3(0.0, y, z + 0.01), Vector3(5.6, 0.22, 0.14), timber, timber, false)
	_beam(mb, Vector3(-2.35, 3.35, z + 0.04), Vector3(-0.55, 5.15, z + 0.04), 0.18, timber)
	_beam(mb, Vector3(2.35, 3.35, z + 0.04), Vector3(0.55, 5.15, z + 0.04), 0.18, timber)
	_front_window(mb, -1.25, 4.3, z + 0.08, 0.8, 1.05, timber, Color("3c718e"))
	_front_window(mb, 1.25, 4.3, z + 0.08, 0.8, 1.05, timber, Color("3c718e"))
	mb.box(Vector3(0.0, 1.3, z + 0.08), Vector3(1.05, 2.25, 0.12), Color("533326"), Color("533326"), false)
	_roof_prism(mb, Vector3(0.0, 0.0, 0.0), 6.6, 5.5, 5.7, 2.35, roof, plaster)


static func _pennant_turret(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var stone := Color("d7c49e")
	var roof := Color("3f7d99")
	_frustum(mb, Vector3(0.0, -4.0, 0.0), Vector3(0.0, 9.5, 0.0), 2.65, 2.15, 7, stone, 0.1, stone.lightened(0.06))
	mb.cylinder(Vector3(0.0, 9.1, 0.0), 2.55, 1.0, 7, stone.darkened(0.08), stone.lightened(0.04), 2.25)
	for i in 7:
		var a := TAU * float(i) / 7.0
		mb.box(Vector3(cos(a) * 2.15, 10.35, sin(a) * 2.15), Vector3(0.55, 0.75, 0.55), stone, stone.lightened(0.03), false)
	mb.cone(Vector3(0.0, 10.45, 0.0), 2.75, 4.3, 7, roof, 0.1, 0.08)
	_front_window(mb, 0.0, 5.4, 2.25, 0.7, 1.25, stone.darkened(0.12), Color("274f68"))
	_pennant(mb, rng, 0.0, 14.5, 0.0, Color("e7b82f"))


static func _tidekeep_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var rock := Color("81786e")
	var stone := Color("d8c8a4")
	var stone_hi := Color("eee0bd")
	var roof := Color("39718a")
	var timber := Color("6c3f2b")
	# Stepped tidal rock and cut-stone platform.
	_frustum(mb, Vector3(0.0, -5.5, 0.0), Vector3(0.0, 0.8, 0.0), 22.0, 18.0, 9, rock, 0.2, rock.lightened(0.08))
	_frustum(mb, Vector3(0.0, 0.55, 0.0), Vector3(0.0, 2.4, 0.0), 18.0, 15.6, 9, rock.darkened(0.04), 0.2, rock.lightened(0.1))
	mb.box(Vector3(0.0, 2.65, 0.0), Vector3(26.5, 0.9, 20.5), Color("b7aa91"), Color("c9bda2"), false)
	# Abbey hall across the island, with a tall crossing tower.
	mb.box(Vector3(-2.5, 10.0, -2.5), Vector3(19.0, 15.0, 10.5), stone, stone_hi, false)
	_roof_prism(mb, Vector3(-2.5, 0.0, -2.5), 20.2, 11.6, 17.6, 4.1, roof, stone)
	for x in [-10.6, -6.5, -2.5, 1.5, 5.5]:
		_front_window(mb, x, 10.8, 2.86, 1.05, 3.3, stone.darkened(0.13), Color("2e5f7c"))
		_beam(mb, Vector3(x - 1.1, 3.0, 2.95), Vector3(x - 0.55, 13.8, 2.95), 0.46, stone.darkened(0.06))
	for x in [-8.8, -4.7, -0.6, 3.4]:
		mb.tri(Vector3(x - 0.65, 13.2, 3.02), Vector3(x + 0.65, 13.2, 3.02), Vector3(x, 15.1, 3.02), Color("2e5f7c"))
	# Central bright bell tower and needle spire.
	mb.box(Vector3(2.0, 21.5, -3.8), Vector3(7.1, 38.0, 7.1), stone_hi, stone_hi.lightened(0.03), false)
	for y in [10.0, 20.0, 30.0]:
		_front_window(mb, 2.0, y, -0.18, 1.0, 2.25, stone.darkened(0.16), Color("244e69"))
	_crenellations(mb, Vector3(2.0, 0.0, -3.8), 7.3, 7.3, 40.4, stone)
	mb.cone(Vector3(2.0, 40.7, -3.8), 5.0, 12.8, 4, roof.lightened(0.06), PI * 0.25, 0.1)
	mb.cylinder(Vector3(2.0, 53.3, -3.8), 0.2, 5.0, 5, Color("e9c24a"), Color("ffe081"), 0.08)
	# Corner pointed turrets, each carrying a bright pennant.
	for data in [[-8.8, 3.0, 19.0], [6.8, -8.0, 24.0], [-9.5, -8.0, 16.5]]:
		var x: float = data[0]
		var z: float = data[1]
		var h: float = data[2]
		_frustum(mb, Vector3(x, 2.5, z), Vector3(x, h, z), 2.25, 1.75, 7, stone, 0.1, stone.lightened(0.04))
		mb.cone(Vector3(x, h, z), 2.45, 5.0, 7, roof, 0.1, 0.08)
		_pennant(mb, rng, x, h + 4.6, z, Color("e34a35") if x < 0.0 else Color("f0bd38"))
	# Half-timbered gatehouse leaning into the abbey cluster.
	mb.box(Vector3(9.4, 7.1, 4.6), Vector3(7.0, 9.2, 6.0), Color("f0d9ae"), Color("f5e3bd"), false)
	_roof_prism(mb, Vector3(9.4, 0.0, 4.6), 8.0, 7.0, 11.8, 2.9, roof.darkened(0.03), Color("f0d9ae"))
	for x in [6.4, 9.4, 12.4]:
		mb.box(Vector3(x, 7.6, 7.68), Vector3(0.24, 8.2, 0.14), timber, timber, false)
	for y in [4.0, 7.4, 10.8]:
		mb.box(Vector3(9.4, y, 7.7), Vector3(7.0, 0.25, 0.14), timber, timber, false)
	_beam(mb, Vector3(6.55, 4.1, 7.76), Vector3(9.25, 10.6, 7.76), 0.22, timber)
	_beam(mb, Vector3(12.25, 4.1, 7.76), Vector3(9.55, 10.6, 7.76), 0.22, timber)
	mb.box(Vector3(9.4, 4.1, 7.78), Vector3(2.0, 3.5, 0.14), Color("513124"), Color("513124"), false)
	for x in [7.4, 11.4]:
		_front_window(mb, x, 8.4, 7.79, 0.8, 1.35, timber, Color("2e5f7c"))


static func _rock_column(mb: MeshBuilder, rng: RandomNumberGenerator, x: float, z: float, h: float, r: float, col: Color) -> void:
	var levels := 4
	var y0 := -4.0
	var rot := rng.randf() * TAU
	for i in levels:
		var t0 := float(i) / float(levels)
		var t1 := float(i + 1) / float(levels)
		var y1 := lerpf(-4.0, h, t1)
		var rr0 := r * lerpf(1.05, 0.58, t0) * rng.randf_range(0.94, 1.06)
		var rr1 := r * lerpf(1.05, 0.58, t1) * rng.randf_range(0.94, 1.06)
		_frustum(mb, Vector3(x + rng.randf_range(-0.16, 0.16), y0, z), Vector3(x, y1, z), rr0, rr1, 7, col.lightened(float(i) * 0.025), rot, col.lightened(0.08))
		y0 = y1 - 0.12


static func _balloon_envelope(mb: MeshBuilder, c: Vector3, rx: float, ry: float, rz: float, cols: Array) -> void:
	var sides := 8
	var profiles := [
		[-0.86, 0.52], [-0.42, 0.92], [0.1, 1.0], [0.62, 0.78], [0.9, 0.43],
	]
	var rings: Array = []
	for p in profiles:
		var ring: Array[Vector3] = []
		var yn: float = p[0]
		var scale: float = p[1]
		for i in sides:
			var a := TAU * float(i) / float(sides)
			ring.push_back(c + Vector3(cos(a) * rx * scale, yn * ry, sin(a) * rz * scale))
		rings.push_back(ring)
	for r in rings.size() - 1:
		for i in sides:
			var j := (i + 1) % sides
			var col: Color = cols[i % cols.size()]
			mb.quad(rings[r][i], rings[r][j], rings[r + 1][j], rings[r + 1][i], col)
	var bottom := c + Vector3(0.0, -ry, 0.0)
	var top := c + Vector3(0.0, ry, 0.0)
	for i in sides:
		var j := (i + 1) % sides
		mb.tri(bottom, rings[0][j], rings[0][i], cols[i % cols.size()].darkened(0.08))
		mb.tri(top, rings[rings.size() - 1][i], rings[rings.size() - 1][j], cols[i % cols.size()].lightened(0.05))


static func _tethered_balloon(mb: MeshBuilder, c: Vector3, scale: float, cols: Array) -> void:
	_balloon_envelope(mb, c, 4.2 * scale, 5.1 * scale, 4.2 * scale, cols)
	var basket_y := c.y - 7.0 * scale
	mb.box(Vector3(c.x, basket_y, c.z), Vector3(2.0 * scale, 1.45 * scale, 1.8 * scale), Color("8c5b34"), Color("a97542"), false)
	mb.box(Vector3(c.x, basket_y + 0.82 * scale, c.z), Vector3(2.2 * scale, 0.18 * scale, 2.0 * scale), Color("5c3a26"), Color("5c3a26"), false)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, Vector3(c.x + sx * 0.9 * scale, basket_y + 0.65 * scale, c.z + sz * 0.78 * scale), c + Vector3(sx * 2.5 * scale, -2.5 * scale, sz * 2.35 * scale), 0.055 * scale, Color("3d3430"))
	# Long tether reaches a buried road-side anchor, keeping even the floating
	# envelope visually and structurally tied to the ground.
	var anchor := Vector3(c.x - 2.0 * scale, -4.0, c.z + 2.4 * scale)
	_beam(mb, anchor, Vector3(c.x, basket_y - 0.5 * scale, c.z), 0.065 * scale, Color("3d3430"))
	mb.box(anchor + Vector3(0.0, 0.3, 0.0), Vector3(0.9 * scale, 0.6 * scale, 0.9 * scale), Color("6e6259"), Color("84766b"), false)


static func _small_balloon(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var cols := [Color("e94d3d"), Color("ffd264"), Color("3aa7bd"), Color("f6f0d8")]
	_tethered_balloon(mb, Vector3(0.0, 14.2, 0.0), 0.78, cols)


static func _fairy_chimneys(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var stone := Color("c98f68")
	var cap := Color("8f5e4d")
	var specs := [[-2.2, 0.2, 9.5, 1.35], [0.6, -0.8, 12.0, 1.55], [2.6, 0.9, 8.0, 1.15]]
	for s in specs:
		var x: float = s[0]
		var z: float = s[1]
		var h: float = s[2]
		var r: float = s[3]
		var rot := rng.randf() * TAU
		var tint := rng.randf_range(0.0, 0.05)
		_frustum(mb, Vector3(x, -4.0, z), Vector3(x, h * 0.52, z), r * 1.08, r * 0.88, 6, stone.lightened(tint), rot, stone.lightened(tint + 0.03))
		_frustum(mb, Vector3(x, h * 0.5, z), Vector3(x, h, z), r * 0.9, r * 0.56, 6, stone.lightened(tint + 0.025), rot + 0.2, stone.lightened(tint + 0.05))
		mb.cone(Vector3(x, h - 0.1, z), r * 1.35, r * 2.1, 6, cap.lightened(rng.randf_range(0.0, 0.04)), rng.randf() * TAU, 0.1)
		mb.box(Vector3(x, 0.8, z + r * 0.78), Vector3(0.55, 1.35, 0.09), Color("5a3b32"), Color("5a3b32"), false)


static func _lantern_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var rock_a := Color("c9825f")
	var rock_b := Color("e0a06f")
	var shadow := Color("553c38")
	var trim := Color("f2c68c")
	# Giant carved massif, banded in dawn colours.
	var heights := [14.0, 27.0, 41.0, 56.0]
	var radii := [21.5, 18.0, 14.6, 11.2]
	var y0 := -5.0
	for i in 4:
		var y1: float = heights[i]
		var r0: float = radii[maxi(0, i - 1)] if i > 0 else 22.5
		var r1: float = radii[i]
		_frustum(mb, Vector3(0.0, y0, -2.0), Vector3(rng.randf_range(-0.35, 0.35), y1, -2.0), r0, r1, 9, rock_a.lightened(float(i) * 0.035), 0.18, rock_b.lightened(float(i) * 0.02))
		y0 = y1 - 0.25
	# Flat carved palace face on the road side, tier over tier.
	for tier in 5:
		var y := 7.0 + float(tier) * 9.2
		var width := 21.0 - float(tier) * 2.25
		var zface := 20.6 - float(tier) * 2.0
		mb.box(Vector3(0.0, y + 2.0, zface - 2.7), Vector3(width, 4.4, 6.02), rock_b.lightened(0.04), rock_b.lightened(0.08), false)
		mb.box(Vector3(0.0, y + 4.45, zface + 0.08), Vector3(width + 1.2, 0.52, 0.9), trim, trim.lightened(0.04), false)
		var cells := 4 + tier % 2
		for cell in cells:
			var x := (float(cell) - float(cells - 1) * 0.5) * width / float(cells)
			_front_window(mb, x, y + 2.2, zface + 0.38, 0.82, 1.55, trim.darkened(0.08), Color("315c73"))
			if tier < 4 and cell % 2 == 0:
				mb.box(Vector3(x, y + 0.15, zface + 0.75), Vector3(1.7, 0.28, 1.15), trim.darkened(0.06), trim, false)
				mb.box(Vector3(x, y + 0.78, zface + 1.25), Vector3(1.65, 0.16, 0.14), Color("7a4a39"), Color("7a4a39"), false)
		# Deep carved central portal on the lower tiers.
		if tier < 2:
			mb.box(Vector3(0.0, y + 1.25, zface + 0.43), Vector3(2.25, 2.7, 0.16), shadow, shadow, false)
			mb.tri(Vector3(-1.12, y + 2.6, zface + 0.52), Vector3(1.12, y + 2.6, zface + 0.52), Vector3(0.0, y + 3.55, zface + 0.52), shadow)
	# Hanging bright banners and strings of dawn lanterns.
	for x in [-5.8, 0.0, 5.8]:
		var col := Color("e6473d") if x != 0.0 else Color("2d9db5")
		mb.box(Vector3(x, 24.0, 19.6), Vector3(1.15, 5.8, 0.1), col, col.lightened(0.04), false)
		mb.tri(Vector3(x - 0.58, 21.1, 19.66), Vector3(x + 0.58, 21.1, 19.66), Vector3(x, 20.3, 19.66), col.darkened(0.06))
	for i in 7:
		var x := -7.2 + float(i) * 2.4
		var y := 34.0 + sin(float(i) * 1.2) * 0.55
		mb.box(Vector3(x, y, 16.65), Vector3(0.42, 0.62, 0.42), MeshBuilder.emissive(Color("ffd36a")), MeshBuilder.emissive(Color("ffd36a")), false)
	# Satellite fairy chimneys complete the Cappadocian silhouette.
	_rock_column(mb, rng, -15.5, -4.8, 29.0, 4.0, rock_a.darkened(0.02))
	mb.cone(Vector3(-15.5, 28.8, -4.8), 5.0, 7.5, 7, Color("8f5e4d"), 0.25, 0.1)
	_rock_column(mb, rng, 14.2, -7.0, 23.0, 3.2, rock_a.lightened(0.04))
	mb.cone(Vector3(14.2, 22.8, -7.0), 4.0, 6.2, 7, Color("9a654f"), 0.4, 0.1)
	# Tethered striped balloon floating beside the palace crown.
	var cols := [Color("e94d3d"), Color("ffd264"), Color("3aa7bd"), Color("f6f0d8")]
	_tethered_balloon(mb, Vector3(13.0, 61.0, 2.5), 1.05, cols)


static func _fern(mb: MeshBuilder, rng: RandomNumberGenerator, at: Vector3, scale: float) -> void:
	var green := Color("2f7b42")
	var green_hi := Color("4aa653")
	var stem := Color("4c6b32")
	var s := scale
	mb.cylinder(at + Vector3(0.0, -4.0, 0.0), 0.35 * s, 4.4 * s, 5, stem.darkened(0.12), stem, 0.25 * s)
	var fronds := 8
	var rot := rng.randf() * TAU
	for i in fronds:
		var a := rot + TAU * float(i) / float(fronds)
		var dir := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var len := (3.2 + float(i % 3) * 0.55) * s
		var p0 := at + Vector3(0.0, 0.45 * s, 0.0)
		var p1 := at + dir * len * 0.45 + Vector3(0.0, 1.45 * s, 0.0)
		var p2 := at + dir * len + Vector3(0.0, 0.45 * s, 0.0)
		var stem_w := side * 0.07 * s
		mb.tri(p0 - stem_w, p1, p0 + stem_w, stem)
		mb.tri(p1 - stem_w * 0.65, p2, p1 + stem_w * 0.65, stem.darkened(0.06))
		for k in 4:
			var t := (float(k) + 0.55) / 4.6
			var mid := p0.lerp(p2, t) + Vector3(0.0, sin(t * PI) * 1.0 * s, 0.0)
			var leaf_len := (0.72 - float(k) * 0.09) * s
			var col := green if (i + k) % 2 == 0 else green_hi
			mb.tri(mid, mid + side * leaf_len + dir * 0.35 * s, mid - dir * 0.22 * s, col)
			mb.tri(mid, mid - side * leaf_len + dir * 0.35 * s, mid - dir * 0.22 * s, col.darkened(0.04))
	# Two curled bright fiddleheads.
	for i in 2:
		var a := rot + float(i) * 2.4 + 0.5
		var dir := Vector3(cos(a), 0.0, sin(a))
		_beam(mb, at + Vector3(0.0, 0.3, 0.0), at + dir * 0.65 * s + Vector3(0.0, 1.5 * s, 0.0), 0.09 * s, green_hi)
		mb.cone(at + dir * 0.72 * s + Vector3(0.0, 1.35 * s, 0.0), 0.35 * s, 0.55 * s, 5, green_hi.lightened(0.06), a, 0.05)


static func _young_sequoia(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var bark := Color("7c432e")
	var leaf := Color("245c3c")
	var rot := rng.randf() * TAU
	_frustum(mb, Vector3(0.0, -4.0, 0.0), Vector3(0.0, 8.5, 0.0), 1.55, 1.0, 7, bark, rot, bark.lightened(0.04))
	_frustum(mb, Vector3(0.0, 8.3, 0.0), Vector3(0.0, 16.0, 0.0), 1.0, 0.52, 7, bark.darkened(0.04), rot, bark.lightened(0.02))
	for i in 5:
		var a := rot + TAU * float(i) / 5.0
		mb.tri(Vector3(0.0, 0.1, 0.0), Vector3(cos(a) * 2.6, -0.04, sin(a) * 2.6), Vector3(cos(a + 0.35) * 0.65, 1.0, sin(a + 0.35) * 0.65), bark.darkened(0.15))
	for tier in 5:
		var y := 8.0 + float(tier) * 3.1
		var radius := 5.3 - float(tier) * 0.72
		mb.cone(Vector3(0.0, y, 0.0), radius, 5.8 - float(tier) * 0.35, 7, leaf.lightened(float(tier) * 0.025), rot + float(tier) * 0.2, 0.1)
	mb.cone(Vector3(0.0, 22.2, 0.0), 1.4, 4.3, 7, leaf.lightened(0.12), rot, 0.06)


static func _redwood_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var bark := Color("7a402c")
	var bark_dark := Color("542d22")
	var leaf := Color("1f5439")
	var leaf_hi := Color("2f6c47")
	var wood := Color("8b5a35")
	var wood_hi := Color("b07743")
	# Massive flared sequoia trunk. Deep roots disappear below the terrain.
	_frustum(mb, Vector3(0.0, -5.0, 0.0), Vector3(0.0, 10.0, 0.0), 7.2, 5.4, 9, bark, 0.1, bark.lightened(0.04))
	_frustum(mb, Vector3(0.0, 9.7, 0.0), Vector3(0.0, 28.0, 0.0), 5.4, 3.6, 9, bark.darkened(0.02), 0.1, bark.lightened(0.03))
	_frustum(mb, Vector3(0.0, 27.7, 0.0), Vector3(0.0, 47.0, 0.0), 3.6, 1.8, 9, bark, 0.1, bark.lightened(0.02))
	for i in 9:
		var a := TAU * float(i) / 9.0 + 0.12
		var dir := Vector3(cos(a), 0.0, sin(a))
		mb.tri(dir * 1.8 + Vector3(0.0, 0.25, 0.0), dir * 9.0 + Vector3(0.0, -0.08, 0.0), dir * 2.6 + Vector3(0.0, 5.3, 0.0), bark_dark)
	# Spiral stair: canted closed treads, outer posts and continuous rails.
	var steps := 16
	var rail_pts: Array[Vector3] = []
	for i in steps:
		var t := float(i) / float(steps - 1)
		var a := -0.6 + t * TAU * 1.65
		var r := 7.7 - t * 1.2
		var y := 0.5 + t * 23.0
		var pos := Vector3(cos(a) * r, y, sin(a) * r)
		_oriented_box(mb, pos, Vector3(2.3, 0.28, 1.0), a + PI * 0.5, wood_hi, wood_hi.lightened(0.04))
		var post_top := pos + Vector3(cos(a) * 0.85, 1.05, sin(a) * 0.85)
		_beam(mb, pos + Vector3(cos(a) * 0.75, 0.0, sin(a) * 0.75), post_top, 0.09, wood)
		rail_pts.push_back(post_top)
	for i in steps - 1:
		_beam(mb, rail_pts[i], rail_pts[i + 1], 0.11, wood.darkened(0.05))
	# Treehouse lodge decks and cabins threaded around the trunk.
	mb.cylinder(Vector3(0.0, 23.4, 0.0), 8.1, 0.65, 9, wood, wood_hi.lightened(0.04), 8.1)
	for side in [-1.0, 1.0]:
		var cx: float = side * 6.1
		mb.box(Vector3(cx, 27.0, -1.0), Vector3(6.2, 6.0, 6.4), wood_hi, wood_hi.lightened(0.04), false)
		_roof_prism(mb, Vector3(cx, 0.0, -1.0), 7.4, 7.3, 30.0, 2.5, Color("4e6f58"), wood_hi)
		_front_window(mb, cx, 27.7, 2.27, 1.0, 1.35, wood.darkened(0.12), MeshBuilder.emissive(Color("ffd36e")))
		mb.box(Vector3(cx - side * 1.9, 25.5, 2.29), Vector3(1.2, 2.5, 0.12), Color("4f3025"), Color("4f3025"), false)
	# Rope bridge across the front and chunky support braces.
	for x in [-3.0, 0.0, 3.0]:
		_oriented_box(mb, Vector3(x, 24.15, 2.8), Vector3(1.55, 0.22, 2.1), 0.0, wood_hi, wood_hi.lightened(0.03))
	for x in [-6.8, 6.8]:
		_beam(mb, Vector3(x, 23.6, 1.7), Vector3(x * 0.45, 14.0, 0.2), 0.28, wood.darkened(0.05))
		_beam(mb, Vector3(x, 23.6, -3.4), Vector3(x * 0.4, 15.0, -0.5), 0.28, wood.darkened(0.05))
	# Branch whorls and dark layered sequoia crown.
	for level in 5:
		var y := 32.0 + float(level) * 5.2
		var branches := 4 + level % 2
		var length := 11.0 - float(level) * 1.25
		for i in branches:
			var a := TAU * float(i) / float(branches) + float(level) * 0.39
			var dir := Vector3(cos(a), 0.0, sin(a))
			var end := dir * length + Vector3(0.0, y - 1.0, 0.0)
			_beam(mb, dir * 1.0 + Vector3(0.0, y, 0.0), end, 0.32, bark_dark)
			mb.cone(end + Vector3(0.0, -0.4, 0.0), maxf(1.2, length * 0.25), 3.4, 6, leaf_hi if (i + level) % 2 == 0 else leaf, a, 0.1)
	for tier in 6:
		var y := 38.0 + float(tier) * 4.5
		var radius := 13.5 - float(tier) * 1.65
		mb.cone(Vector3(0.0, y, 0.0), radius, 8.2 - float(tier) * 0.55, 9, leaf.lightened(float(tier) * 0.018), float(tier) * 0.18, 0.12)
	mb.cone(Vector3(0.0, 62.0, 0.0), 4.0, 11.0, 8, leaf_hi.darkened(0.04), 0.4, 0.1)
	# Giant ferns in the foreground frame the staircase.
	_fern(mb, rng, Vector3(11.2, 0.0, 7.3), 1.55)
	_fern(mb, rng, Vector3(-10.4, 0.0, 6.2), 1.25)
