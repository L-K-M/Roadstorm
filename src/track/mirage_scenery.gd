class_name MirageScenery
extends RefCounted
## Flat polygon monuments and roadside props for the mirage cup. Geometry is
## built in local space with +z toward the road; ground-contacting structures
## continue below grade instead of stopping at y=0.


static func build(mb: MeshBuilder, kind: String, rng: RandomNumberGenerator) -> void:
	match kind:
		"solar_salt_monument":
			_solar_salt_monument(mb, rng)
		"solar_salt_a":
			_solar_salt_a(mb, rng)
		"solar_salt_b":
			_solar_salt_b(mb, rng)
		"moon_reef_monument":
			_moon_reef_monument(mb, rng)
		"moon_reef_a":
			_moon_reef_a(mb, rng)
		"moon_reef_b":
			_moon_reef_b(mb, rng)
		"frostfjord_monument":
			_frostfjord_monument(mb, rng)
		"frostfjord_a":
			_frostfjord_a(mb, rng)
		"frostfjord_b":
			_frostfjord_b(mb, rng)
		"cinder_gate_monument":
			_cinder_gate_monument(mb, rng)
		"cinder_gate_a":
			_cinder_gate_a(mb, rng)
		"cinder_gate_b":
			_cinder_gate_b(mb, rng)


static func _closed_box(mb: MeshBuilder, center: Vector3, size: Vector3, col: Color, top: Color = Color(-1.0, 0.0, 0.0)) -> void:
	var h := size * 0.5
	var p := [
		center + Vector3(-h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, -h.z),
		center + Vector3(h.x, -h.y, h.z), center + Vector3(-h.x, -h.y, h.z),
		center + Vector3(-h.x, h.y, -h.z), center + Vector3(h.x, h.y, -h.z),
		center + Vector3(h.x, h.y, h.z), center + Vector3(-h.x, h.y, h.z),
	]
	mb.hexahedron(p, col, top, false)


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
	mb.hexahedron([a - u - v, a + u - v, a + u + v, a - u + v, b - u - v, b + u - v, b + u + v, b - u + v], col, col, false)


static func _parallel_solid(mb: MeshBuilder, center: Vector3, ux: Vector3, uy: Vector3, uz: Vector3, col: Color, cap_col: Color = Color(-1.0, 0.0, 0.0)) -> void:
	var p := [
		center - ux - uy - uz, center + ux - uy - uz,
		center + ux + uy - uz, center - ux + uy - uz,
		center - ux - uy + uz, center + ux - uy + uz,
		center + ux + uy + uz, center - ux + uy + uz,
	]
	mb.hexahedron(p, col, cap_col, false)


static func _ring(center: Vector3, radius: float, y: float, sides: int, rot: float = 0.0, squash_z: float = 1.0) -> Array:
	var pts := []
	for i in range(sides):
		var a := rot + TAU * float(i) / float(sides)
		pts.push_back(Vector3(center.x + cos(a) * radius, y, center.z + sin(a) * radius * squash_z))
	return pts


static func _frustum(mb: MeshBuilder, center: Vector3, radius0: float, radius1: float, y0: float, y1: float, sides: int, side: Color, top: Color, rot: float = 0.0, squash_z: float = 1.0) -> void:
	var rb := _ring(center, radius0, y0, sides, rot, squash_z)
	var rt := _ring(center, radius1, y1, sides, rot, squash_z)
	for i in range(sides):
		var j := (i + 1) % sides
		var sc := side.darkened(0.08) if i % 2 == 1 else side
		mb.quad(rb[i], rb[j], rt[j], rt[i], sc)
		if radius1 > 0.01:
			mb.tri(Vector3(center.x, y1, center.z), rt[i], rt[j], top)
		mb.tri(Vector3(center.x, y0, center.z), rb[j], rb[i], side.darkened(0.14))


static func _pyramid(mb: MeshBuilder, base_center: Vector3, radius: float, height: float, sides: int, col: Color, rot: float = 0.0) -> void:
	var base := _ring(base_center, radius, base_center.y, sides, rot)
	var apex := base_center + Vector3(0.0, height, 0.0)
	for i in range(sides):
		var j := (i + 1) % sides
		mb.tri(base[i], base[j], apex, col.darkened(0.09) if i % 2 == 1 else col)
		mb.tri(base_center, base[j], base[i], col.darkened(0.16))


static func _tri_prism(mb: MeshBuilder, a: Vector3, b: Vector3, c: Vector3, offset: Vector3, col: Color) -> void:
	var a2 := a + offset
	var b2 := b + offset
	var c2 := c + offset
	mb.tri(a, b, c, col)
	mb.tri(c2, b2, a2, col.darkened(0.12))
	mb.quad(a, b, b2, a2, col.darkened(0.07))
	mb.quad(b, c, c2, b2, col.darkened(0.1))
	mb.quad(c, a, a2, c2, col.darkened(0.05))


static func _elliptical_disc(mb: MeshBuilder, center: Vector3, rx: float, ry: float, depth: float, sides: int, face: Color, edge: Color, rot: float = 0.0) -> void:
	var zf := center.z + depth * 0.5
	var zb := center.z - depth * 0.5
	var front := []
	var back := []
	for i in range(sides):
		var a := rot + TAU * float(i) / float(sides)
		var p := Vector3(center.x + cos(a) * rx, center.y + sin(a) * ry, zf)
		var q := Vector3(p.x, p.y, zb)
		front.push_back(p)
		back.push_back(q)
	var cf := Vector3(center.x, center.y, zf)
	var cb := Vector3(center.x, center.y, zb)
	for i in range(sides):
		var j := (i + 1) % sides
		mb.tri(cf, front[i], front[j], face)
		mb.tri(cb, back[j], back[i], face.darkened(0.18))
		mb.quad(front[i], back[i], back[j], front[j], edge.darkened(0.05) if i % 2 == 1 else edge)


static func _faceted_orb(mb: MeshBuilder, center: Vector3, radius: float, sides: int, bands: int, col: Color, wobble: float, rng: RandomNumberGenerator) -> void:
	var rings := []
	for band in range(1, bands + 1):
		var theta := PI * float(band) / float(bands + 1)
		var rr := sin(theta) * radius
		var yy := center.y + cos(theta) * radius
		var ring := []
		for i in range(sides):
			var a := TAU * float(i) / float(sides) + float(band) * 0.13
			var scallop := 1.0 + wobble * (rng.randf() - 0.5)
			ring.push_back(Vector3(center.x + cos(a) * rr * scallop, yy, center.z + sin(a) * rr * scallop))
		rings.push_back(ring)
	var top := center + Vector3(0.0, radius, 0.0)
	var bottom := center + Vector3(0.0, -radius, 0.0)
	for i in range(sides):
		var j := (i + 1) % sides
		var first: Array = rings[0]
		var last: Array = rings[rings.size() - 1]
		mb.tri(top, first[i], first[j], col.lightened(0.12))
		mb.tri(bottom, last[j], last[i], col.darkened(0.13))
	for band in range(rings.size() - 1):
		var ra: Array = rings[band]
		var rb: Array = rings[band + 1]
		for i in range(sides):
			var j := (i + 1) % sides
			var tint := col.lightened(0.04) if (i + band) % 3 == 0 else col.darkened(0.035)
			mb.quad(ra[i], rb[i], rb[j], ra[j], tint)


static func _fan_solid(mb: MeshBuilder, hinge: Vector3, rim: Array, thickness: float, col: Color, edge: Color) -> void:
	if rim.size() < 2:
		return
	var down := Vector3(0.0, -thickness, 0.0)
	var hb := hinge + down
	for i in range(rim.size() - 1):
		var a: Vector3 = rim[i]
		var b: Vector3 = rim[i + 1]
		var ab := a + down
		var bb := b + down
		mb.tri(hinge, a, b, col.lightened(0.04) if i % 2 == 0 else col.darkened(0.03))
		mb.tri(hb, bb, ab, col.darkened(0.16))
		mb.quad(a, b, bb, ab, edge)
	var first: Vector3 = rim[0]
	var last: Vector3 = rim[rim.size() - 1]
	mb.quad(hinge, first, first + down, hb, edge.darkened(0.08))
	mb.quad(last, hinge, hb, last + down, edge.darkened(0.08))


static func _shard(mb: MeshBuilder, base: Vector3, radius: float, height: float, sides: int, col: Color, rng: RandomNumberGenerator, lean_scale: float = 1.0) -> void:
	var lean := Vector3((rng.randf() - 0.5) * radius * lean_scale, 0.0, (rng.randf() - 0.5) * radius * lean_scale)
	var bottom := []
	var mid := []
	for i in range(sides):
		var a := TAU * float(i) / float(sides) + rng.randf_range(-0.08, 0.08)
		var r0 := radius * rng.randf_range(0.82, 1.14)
		var r1 := radius * 0.48 * rng.randf_range(0.82, 1.12)
		bottom.push_back(base + Vector3(cos(a) * r0, 0.0, sin(a) * r0))
		mid.push_back(base + lean * 0.45 + Vector3(cos(a + 0.16) * r1, height * 0.56, sin(a + 0.16) * r1))
	var apex := base + lean + Vector3(0.0, height, 0.0)
	for i in range(sides):
		var j := (i + 1) % sides
		var c := col.lightened(0.06) if i % 2 == 0 else col.darkened(0.08)
		mb.quad(bottom[i], bottom[j], mid[j], mid[i], c)
		mb.tri(mid[i], mid[j], apex, c.lightened(0.08))
		mb.tri(base, bottom[j], bottom[i], col.darkened(0.16))


static func _gabled_solid(mb: MeshBuilder, center: Vector3, width: float, depth: float, y0: float, ywall: float, ypeak: float, wall: Color, roof: Color) -> void:
	var hx := width * 0.5
	var hz := depth * 0.5
	var cx := center.x
	var cz := center.z
	var b0 := Vector3(cx - hx, y0, cz - hz)
	var b1 := Vector3(cx + hx, y0, cz - hz)
	var b2 := Vector3(cx + hx, y0, cz + hz)
	var b3 := Vector3(cx - hx, y0, cz + hz)
	var e0 := Vector3(cx - hx, ywall, cz - hz)
	var e1 := Vector3(cx + hx, ywall, cz - hz)
	var e2 := Vector3(cx + hx, ywall, cz + hz)
	var e3 := Vector3(cx - hx, ywall, cz + hz)
	var r0 := Vector3(cx, ypeak, cz - hz)
	var r1 := Vector3(cx, ypeak, cz + hz)
	mb.quad(b0, b3, b2, b1, wall.darkened(0.16))
	mb.quad(b0, b1, e1, e0, wall.darkened(0.05))
	mb.quad(b1, b2, e2, e1, wall)
	mb.quad(b2, b3, e3, e2, wall.lightened(0.03))
	mb.quad(b3, b0, e0, e3, wall.darkened(0.1))
	mb.quad(e0, e3, r1, r0, roof.lightened(0.04))
	mb.quad(e1, r0, r1, e2, roof.darkened(0.1))
	mb.tri(e0, r0, e1, wall.lightened(0.04))
	mb.tri(e3, e2, r1, wall.darkened(0.02))


static func _ray_prism(mb: MeshBuilder, center: Vector3, angle: float, inner: float, outer: float, width: float, depth: float, col: Color) -> void:
	var d := Vector2(cos(angle), sin(angle))
	var q := Vector2(-d.y, d.x)
	var p0 := center + Vector3(d.x * inner + q.x * width, d.y * inner + q.y * width, 0.0)
	var p1 := center + Vector3(d.x * inner - q.x * width, d.y * inner - q.y * width, 0.0)
	var p2 := center + Vector3(d.x * outer, d.y * outer, 0.0)
	_tri_prism(mb, p0, p1, p2, Vector3(0.0, 0.0, -depth), col)


static func _arch(mb: MeshBuilder, center: Vector3, width: float, spring_y: float, peak_y: float, z: float, segments: int, beam_width: float, col: Color) -> void:
	var previous := center + Vector3(-width * 0.5, spring_y, z)
	for i in range(1, segments + 1):
		var t := PI * float(i) / float(segments)
		var x := -cos(t) * width * 0.5
		var y := spring_y + sin(t) * (peak_y - spring_y)
		var p := center + Vector3(x, y, z)
		_beam(mb, previous, p, beam_width, col)
		previous = p


static func _bone_arc(mb: MeshBuilder, base: Vector3, span: float, height: float, segments: int, width: float, col: Color, flip: float) -> void:
	var previous := base
	for i in range(1, segments + 1):
		var t := PI * float(i) / float(segments)
		var p := base + Vector3(flip * (1.0 - cos(t)) * span * 0.5, sin(t) * height, -sin(t * 0.5) * span * 0.22)
		_beam(mb, previous, p, width * lerpf(1.0, 0.55, float(i) / float(segments)), col.darkened(0.04) if i % 2 == 0 else col)
		previous = p


static func _solar_salt_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var salt := Color("f4fff4")
	var salt_blue := Color("bffff2")
	var turquoise := Color("18d7cf")
	var deep_turquoise := Color("0a8fa4")
	var gold := Color("f4b92d")
	var gold_light := Color("ffd75a")
	var shadow := Color("63b8bd")
	_closed_box(mb, Vector3(0.0, -2.1, 0.0), Vector3(35.0, 4.2, 23.0), deep_turquoise.darkened(0.08), salt_blue)
	_closed_box(mb, Vector3(0.0, 0.55, 0.0), Vector3(29.0, 1.1, 18.0), shadow, salt)
	_closed_box(mb, Vector3(0.0, 1.62, 0.0), Vector3(23.0, 1.05, 14.0), salt_blue, Color("ffffff"))
	_closed_box(mb, Vector3(0.0, 2.72, 0.0), Vector3(17.0, 1.1, 10.0), salt, salt_blue.lightened(0.05))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_frustum(mb, Vector3(sx * 9.6, 0.0, sz * 5.1), 2.25, 1.45, 2.8, 37.0, 6, salt, salt_blue.lightened(0.08), 0.2)
			_pyramid(mb, Vector3(sx * 9.6, 36.95, sz * 5.1), 2.15, 4.3, 4, gold, PI * 0.25)
			_closed_box(mb, Vector3(sx * 9.6, 4.6, sz * 5.1), Vector3(3.7, 1.0, 3.7), turquoise, gold_light)
	var disk_center := Vector3(0.0, 51.0, 0.25)
	for sx in [-1.0, 1.0]:
		_beam(mb, Vector3(sx * 9.6, 37.4, -5.1), disk_center + Vector3(sx * 7.8, -3.8, -0.5), 0.62, gold)
		_beam(mb, Vector3(sx * 9.6, 37.4, 5.1), disk_center + Vector3(sx * 7.2, -4.6, 0.5), 0.48, gold_light)
	_elliptical_disc(mb, disk_center, 9.0, 9.0, 1.35, 20, MeshBuilder.emissive(gold_light), gold.darkened(0.05), 0.05)
	_elliptical_disc(mb, disk_center + Vector3(0.0, 0.0, 0.78), 5.3, 5.3, 0.24, 16, MeshBuilder.emissive(Color("fff091")), gold, 0.0)
	for i in range(16):
		var angle := TAU * float(i) / 16.0
		var ray_len := 13.8 if i % 2 == 0 else 12.0
		_ray_prism(mb, disk_center + Vector3(0.0, 0.0, 0.88), angle, 9.2, ray_len, 1.05, 0.72, MeshBuilder.emissive(Color("ffc736") if i % 2 == 0 else Color("ffef78")))
	for sx in [-1.0, 1.0]:
		for zi in range(3):
			var z := -6.0 + float(zi) * 6.0
			var panel_center := Vector3(sx * 15.0, 6.1 + float(zi) * 0.25, z)
			var ux := Vector3(0.0, 0.0, 2.2)
			var uy := Vector3(sx * 1.35, 1.85, 0.0)
			var uz := Vector3(sx * 0.18, -0.18, 0.0)
			_parallel_solid(mb, panel_center, ux, uy, uz, Color("9ffcff"), MeshBuilder.emissive(Color("cfffff")))
			_beam(mb, Vector3(sx * 12.4, 2.9, z), panel_center + Vector3(-sx * 1.1, -1.4, 0.0), 0.28, gold.darkened(0.04))
	for i in range(5):
		var a := -0.9 + float(i) * 0.45 + rng.randf_range(-0.04, 0.04)
		var x := sin(a) * 13.2
		var z := 9.0 + cos(a) * 3.0
		_pyramid(mb, Vector3(x, 3.25, z), rng.randf_range(1.25, 2.0), rng.randf_range(2.2, 4.0), 4, salt if i % 2 == 0 else salt_blue, PI * 0.25 + rng.randf_range(-0.2, 0.2))
	for x in [-6.0, 0.0, 6.0]:
		_closed_box(mb, Vector3(x, 3.38, 5.05), Vector3(2.2, 0.32, 0.28), MeshBuilder.emissive(turquoise.lightened(0.2)))


static func _solar_salt_a(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var gold := Color("e7a92b")
	var salt := Color("eafff6")
	var mirror := MeshBuilder.emissive(Color("bfffff"))
	_closed_box(mb, Vector3(0.0, -2.35, 0.0), Vector3(5.8, 4.7, 4.5), Color("5ebdc0"), salt)
	_closed_box(mb, Vector3(0.0, 0.3, 0.0), Vector3(4.6, 0.55, 3.4), salt, Color("ffffff"))
	for i in range(3):
		var z := -1.15 + float(i) * 1.15
		var tilt := rng.randf_range(-0.16, 0.16)
		var c := Vector3(0.55, 2.25 + float(i) * 0.28, z)
		_parallel_solid(mb, c, Vector3(0.0, 0.0, 0.52), Vector3(0.85 + tilt, 1.05, 0.0), Vector3(0.09, -0.08, 0.0), mirror, mirror)
		_beam(mb, Vector3(-1.35, 0.55, z), c + Vector3(-0.65, -0.65, 0.0), 0.13, gold)
	_beam(mb, Vector3(-1.4, 0.3, -1.4), Vector3(0.0, 2.1, 0.0), 0.16, gold.darkened(0.06))
	_beam(mb, Vector3(-1.4, 0.3, 1.4), Vector3(0.0, 2.1, 0.0), 0.16, gold.darkened(0.06))
	_pyramid(mb, Vector3(-1.7, 0.55, 0.0), 0.8, 1.45, 4, salt, PI * 0.25)


static func _solar_salt_b(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var salt := Color("f7fff8")
	var blue := Color("c8fff3")
	_closed_box(mb, Vector3(0.0, -2.2, 0.0), Vector3(7.0, 4.4, 5.6), Color("55bac2"), blue)
	for i in range(5):
		var x: float = [-2.0, 1.9, 0.0, -0.9, 1.0][i]
		var z: float = [-0.9, 0.7, 1.55, 1.25, -1.35][i]
		var r: float = [1.35, 1.1, 0.82, 0.65, 0.72][i]
		var h: float = [2.8, 2.35, 1.65, 1.35, 1.55][i]
		_pyramid(mb, Vector3(x, -0.05, z), r, h + 0.05, 4, salt if i % 2 == 0 else blue, PI * 0.25 + rng.randf_range(-0.12, 0.12))
	for z in [-1.8, 1.9]:
		_closed_box(mb, Vector3(0.0, 0.05, z), Vector3(4.6, 0.18, 0.28), MeshBuilder.emissive(Color("65fff0")))


static func _moon_reef_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var rock := Color("172b68")
	var shell := Color("a04acb")
	var shell_light := Color("e66fc2")
	var shell_edge := Color("5c2e91")
	var pearl_col := Color("efffff")
	var glow := MeshBuilder.emissive(Color("63f7ff"))
	_frustum(mb, Vector3(0.0, 0.0, 0.0), 19.0, 15.5, -4.4, 2.7, 11, rock, Color("254c8f"), 0.1, 0.78)
	var lower_hinge := Vector3(0.0, 4.0, -8.0)
	var lower_rim := []
	for i in range(13):
		var t := -1.25 + 2.5 * float(i) / 12.0
		lower_rim.push_back(Vector3(sin(t) * 15.0, 3.2 + cos(t) * 2.3, -7.0 + cos(t) * 17.0))
	_fan_solid(mb, lower_hinge, lower_rim, 0.72, shell, shell_edge)
	for i in range(1, 12):
		if i % 2 == 0:
			_beam(mb, lower_hinge + Vector3(0.0, 0.2, 0.0), lower_rim[i] + Vector3(0.0, 0.35, 0.0), 0.33, shell_edge.darkened(0.06))
	var upper_hinge := Vector3(0.0, 5.0, -8.6)
	var upper_rim := []
	for i in range(15):
		var t := -1.22 + 2.44 * float(i) / 14.0
		upper_rim.push_back(Vector3(sin(t) * 18.5, 9.0 + cos(t) * 49.0, -11.8 - cos(t) * 4.5))
	_fan_solid(mb, upper_hinge, upper_rim, 0.82, shell_light, shell_edge)
	for i in range(1, 14):
		if i % 2 == 1:
			_beam(mb, upper_hinge + Vector3(0.0, 0.25, -0.15), upper_rim[i] + Vector3(0.0, -0.4, 0.28), 0.38, shell_edge)
	for x in [-11.5, 11.5]:
		_beam(mb, Vector3(x, 2.0, -4.0), upper_hinge + Vector3(x * 0.12, -0.2, 0.0), 0.7, shell_edge.darkened(0.05))
	_faceted_orb(mb, Vector3(0.0, 18.0, 1.6), 10.7, 14, 5, pearl_col, 0.08, rng)
	_elliptical_disc(mb, Vector3(0.0, 18.0, 12.35), 5.7, 5.7, 0.32, 18, MeshBuilder.emissive(Color("bfffff")), Color("83dfe8"), 0.1)
	for i in range(7):
		var a := TAU * float(i) / 7.0 + 0.2
		var base := Vector3(cos(a) * 13.2, 2.55, sin(a) * 7.0 + 1.0)
		if i % 2 == 0:
			_coral_branch(mb, base, 0.72, 6.5 + rng.randf() * 2.0, Color("ff6eb6"), rng)
		else:
			_sponge_cluster(mb, base, 0.72, rng)
	for i in range(9):
		var a := TAU * float(i) / 9.0
		_closed_box(mb, Vector3(cos(a) * 12.0, 2.9, sin(a) * 6.0 + 0.5), Vector3(0.55, 0.32, 0.55), glow)


static func _coral_branch(mb: MeshBuilder, base: Vector3, scale: float, height: float, col: Color, rng: RandomNumberGenerator) -> void:
	var trunk_top := base + Vector3(0.0, height, 0.0)
	_beam(mb, base, trunk_top, 0.42 * scale, col)
	var branch_count := 4
	for i in range(branch_count):
		var side := -1.0 if i % 2 == 0 else 1.0
		var start := base + Vector3(0.0, height * (0.34 + 0.11 * float(i)), 0.0)
		var sweep := Vector3(side * scale * rng.randf_range(1.2, 2.0), scale * rng.randf_range(1.4, 2.3), scale * rng.randf_range(-0.8, 0.8))
		var end := start + sweep
		_beam(mb, start, end, 0.27 * scale, col.lightened(0.06) if i % 2 == 0 else col.darkened(0.04))
		var twig := end + Vector3(side * scale * rng.randf_range(0.35, 0.9), scale * rng.randf_range(0.55, 1.1), scale * rng.randf_range(-0.55, 0.55))
		_beam(mb, end, twig, 0.18 * scale, col.lightened(0.12))
		_closed_box(mb, twig, Vector3(0.34, 0.34, 0.34) * scale, MeshBuilder.emissive(Color("ff9bd2")))


static func _sponge_cluster(mb: MeshBuilder, base: Vector3, scale: float, rng: RandomNumberGenerator) -> void:
	var yellow := Color("ffd447")
	var orange := Color("e89b28")
	for i in range(4):
		var x: float = [-0.9, 0.75, -0.1, 1.25][i] * scale
		var z: float = [0.25, -0.45, 1.0, 0.75][i] * scale
		var h: float = [2.9, 2.2, 1.75, 1.35][i] * scale
		var r: float = [0.48, 0.4, 0.34, 0.28][i] * scale
		_frustum(mb, base + Vector3(x, 0.0, z), r * 0.82, r, -0.05, h, 5, yellow if i % 2 == 0 else orange, Color("8f551d"), rng.randf_range(-0.2, 0.2))


static func _moon_reef_a(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	_closed_box(mb, Vector3(0.0, -2.15, 0.0), Vector3(5.8, 4.3, 4.8), Color("172b68"), Color("254c8f"))
	_coral_branch(mb, Vector3(0.0, -0.05, 0.0), 1.0, 5.35 + rng.randf() * 0.8, Color("ff66b7"), rng)
	for side in [-1.0, 1.0]:
		var start := Vector3(side * 1.25, 0.05, rng.randf_range(-0.45, 0.45))
		var end := start + Vector3(side * 0.9, 2.25, rng.randf_range(-0.35, 0.35))
		_beam(mb, start, end, 0.22, Color("ef4fa6"))
		_beam(mb, end, end + Vector3(-side * 0.55, 0.9, 0.25), 0.15, Color("ff8ac9"))


static func _moon_reef_b(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	_closed_box(mb, Vector3(0.0, -2.1, 0.0), Vector3(5.2, 4.2, 4.4), Color("182d67"), Color("2b5598"))
	_sponge_cluster(mb, Vector3(-0.6, 0.0, -0.2), 1.35, rng)
	_sponge_cluster(mb, Vector3(1.15, 0.0, 0.65), 0.88, rng)
	_closed_box(mb, Vector3(-1.8, 0.28, 1.3), Vector3(0.45, 0.45, 0.45), MeshBuilder.emissive(Color("5df5ff")))


static func _frostfjord_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var ice := Color("bdf7ff")
	var ice_deep := Color("54cce8")
	var ice_shadow := Color("5d93c9")
	var aurora := MeshBuilder.emissive(Color("78ffd8"))
	var red := Color("bd2931")
	_frustum(mb, Vector3(0.0, 0.0, 0.0), 24.0, 20.0, -4.5, 2.2, 12, ice_shadow, ice, 0.18, 0.78)
	_gabled_solid(mb, Vector3(0.0, 0.0, 0.0), 17.0, 13.0, 1.8, 24.0, 34.0, ice, ice_deep)
	_gabled_solid(mb, Vector3(0.0, 0.0, 1.0), 10.5, 15.0, 2.1, 29.0, 42.0, ice.lightened(0.04), ice_deep.lightened(0.05))
	for sx in [-1.0, 1.0]:
		_frustum(mb, Vector3(sx * 9.8, 0.0, -0.5), 3.4, 2.25, 1.8, 35.0, 6, ice_deep, ice.lightened(0.06), 0.1)
		_shard(mb, Vector3(sx * 9.8, 34.8, -0.5), 2.35, 23.0, 6, ice, rng, 0.35)
		_beam(mb, Vector3(sx * 8.4, 16.0, 4.8), Vector3(sx * 15.5, 4.0, 6.2), 0.7, ice_deep)
		_beam(mb, Vector3(sx * 8.4, 22.0, -4.8), Vector3(sx * 15.0, 5.5, -6.2), 0.58, ice_shadow)
	_shard(mb, Vector3(0.0, 41.7, 0.4), 3.4, 26.0, 7, ice.lightened(0.05), rng, 0.22)
	for x in [-4.8, 0.0, 4.8]:
		_arch(mb, Vector3(x, 0.0, 0.0), 4.1, 7.5, 18.5, 8.70, 7, 0.42, aurora)
		_closed_box(mb, Vector3(x, 8.0, 8.57), Vector3(2.15, 9.8, 0.28), Color("244d8d"), Color("377cc2"))
		_arch(mb, Vector3(x, 0.0, 0.0), 2.7, 8.0, 15.4, 8.86, 6, 0.22, ice.lightened(0.08))
	for x in [-7.2, 7.2]:
		for z in [-4.9, 4.9]:
			_closed_box(mb, Vector3(x, 12.5, z), Vector3(0.55, 19.5, 0.55), aurora)
	for i in range(7):
		var a := TAU * float(i) / 7.0 + 0.25
		_shard(mb, Vector3(cos(a) * 17.0, 1.8, sin(a) * 9.5), rng.randf_range(1.2, 2.1), rng.randf_range(7.0, 14.0), 5, ice_deep if i % 2 == 0 else ice, rng)
	_fisher_house(mb, Vector3(14.2, 0.0, 4.8), 0.86, red, rng)
	for i in range(5):
		var x := -6.0 + float(i) * 3.0
		_beam(mb, Vector3(x, 34.0 + float(i % 2) * 2.0, -1.0), Vector3(x + 1.4, 43.0 + float(i % 3), -1.8), 0.22, aurora)


static func _fisher_house(mb: MeshBuilder, base: Vector3, scale: float, red: Color, rng: RandomNumberGenerator) -> void:
	var wood := Color("5d3028")
	var roof := Color("e8f5ff")
	var wall_red := red.lightened(rng.randf_range(0.0, 0.045))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_beam(mb, base + Vector3(sx * 2.2 * scale, -4.1, sz * 1.65 * scale), base + Vector3(sx * 1.75 * scale, 3.3 * scale, sz * 1.3 * scale), 0.24 * scale, wood)
	_beam(mb, base + Vector3(-2.0 * scale, 0.6 * scale, -1.5 * scale), base + Vector3(2.0 * scale, 1.8 * scale, 1.5 * scale), 0.14 * scale, wood.darkened(0.08))
	_beam(mb, base + Vector3(2.0 * scale, 0.6 * scale, -1.5 * scale), base + Vector3(-2.0 * scale, 1.8 * scale, 1.5 * scale), 0.14 * scale, wood.darkened(0.08))
	_gabled_solid(mb, base + Vector3(0.0, 3.15 * scale, 0.0), 4.8 * scale, 3.8 * scale, 3.15 * scale, 6.65 * scale, 8.5 * scale, wall_red, roof)
	_closed_box(mb, base + Vector3(0.0, 4.75 * scale, 1.94 * scale), Vector3(1.05 * scale, 1.55 * scale, 0.12 * scale), Color("211f2f"))
	_closed_box(mb, base + Vector3(-1.35 * scale, 4.9 * scale, 1.95 * scale), Vector3(0.78 * scale, 0.8 * scale, 0.13 * scale), MeshBuilder.emissive(Color("ffd884")))
	_closed_box(mb, base + Vector3(1.25 * scale, 4.9 * scale, 1.95 * scale), Vector3(0.78 * scale, 0.8 * scale, 0.13 * scale), MeshBuilder.emissive(Color("ffd884")))
	_closed_box(mb, base + Vector3(1.55 * scale, 7.65 * scale, -0.55 * scale), Vector3(0.58 * scale, 1.25 * scale, 0.58 * scale), Color("463b38"))
	_beam(mb, base + Vector3(-2.5 * scale, 3.1 * scale, 1.8 * scale), base + Vector3(-4.1 * scale, 2.0 * scale, 2.8 * scale), 0.12 * scale, wood)
	for i in range(3):
		_closed_box(mb, base + Vector3((-3.3 + float(i) * 0.55) * scale, (1.65 - float(i) * 0.12) * scale, 2.55 * scale), Vector3(0.34 * scale, 0.1 * scale, 0.7 * scale), Color("d9f4ff"))


static func _frostfjord_a(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var ice := Color("a9f4ff")
	var deep := Color("38bde5")
	_closed_box(mb, Vector3(0.0, -2.2, 0.0), Vector3(6.0, 4.4, 4.8), Color("4d88bf"), Color("9edcff"))
	for i in range(6):
		var x: float = [-1.9, 1.8, 0.0, -0.8, 1.0, 0.3][i]
		var z: float = [-0.8, 0.7, 1.4, 1.0, -1.2, -1.55][i]
		_shard(mb, Vector3(x, -0.05, z), rng.randf_range(0.55, 1.0), rng.randf_range(2.55, 5.55), 5, ice if i % 2 == 0 else deep, rng)
	_closed_box(mb, Vector3(0.0, 0.08, 1.85), Vector3(3.3, 0.2, 0.28), MeshBuilder.emissive(Color("6dffd9")))


static func _frostfjord_b(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	_fisher_house(mb, Vector3.ZERO, 1.0, Color("c92731"), rng)


static func _cinder_gate_monument(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var basalt := Color("17151e")
	var basalt_light := Color("292432")
	var magma := MeshBuilder.emissive(Color("ff5a16"))
	var magma_yellow := MeshBuilder.emissive(Color("ffc237"))
	var bone := Color("d8cfb8")
	_frustum(mb, Vector3(0.0, 0.0, 0.0), 25.5, 21.0, -4.5, 2.4, 13, basalt_light, Color("3a303d"), 0.08, 0.76)
	for i in range(9):
		var a := TAU * float(i) / 9.0 + 0.12
		var p0 := Vector3(cos(a) * 5.0, 2.55, sin(a) * 3.5)
		var p1 := Vector3(cos(a + 0.18) * 16.0, 2.62, sin(a + 0.18) * 10.0)
		_beam(mb, p0, p1, 0.34, magma if i % 2 == 0 else magma_yellow)
	_frustum(mb, Vector3(0.0, 0.0, -1.3), 6.7, 4.45, 1.9, 55.0, 6, basalt, basalt_light.lightened(0.03), 0.12, 0.72)
	_pyramid(mb, Vector3(0.0, 54.8, -1.3), 5.5, 8.0, 6, basalt.darkened(0.02), 0.12)
	_elliptical_disc(mb, Vector3(0.0, 37.0, 2.55), 4.6, 6.0, 0.62, 18, magma_yellow, Color("6b1718"), 0.0)
	_elliptical_disc(mb, Vector3(0.0, 37.0, 2.9), 2.15, 4.35, 0.28, 14, MeshBuilder.emissive(Color("ff1d12")), magma, 0.0)
	_closed_box(mb, Vector3(0.0, 43.1, 2.85), Vector3(8.8, 1.25, 0.8), basalt.darkened(0.02))
	_closed_box(mb, Vector3(0.0, 30.9, 2.85), Vector3(7.2, 1.05, 0.75), basalt.darkened(0.02))
	for sx in [-1.0, 1.0]:
		var previous := Vector3(sx * 4.5, 52.0, -1.0)
		for i in range(1, 8):
			var t := float(i) / 7.0
			var p := Vector3(sx * (4.5 + 11.5 * sin(t * PI * 0.72)), 52.0 + 13.5 * sin(t * PI), -1.4 - 2.5 * t)
			_beam(mb, previous, p, lerpf(1.35, 0.48, t), basalt_light if i < 6 else magma)
			previous = p
	for sx in [-1.0, 1.0]:
		for rib in range(3):
			var z := -5.0 + float(rib) * 5.2
			_bone_arc(mb, Vector3(sx * (12.0 + float(rib) * 1.7), 2.0, z), 13.5, 18.5 + float(rib) * 2.8, 6, 0.9, bone.darkened(float(rib) * 0.06), -sx)
	for i in range(8):
		var a := TAU * float(i) / 8.0 + 0.34
		var rad := 15.5 + float(i % 2) * 3.0
		_shard(mb, Vector3(cos(a) * rad, 1.8, sin(a) * rad * 0.66), rng.randf_range(1.3, 2.2), rng.randf_range(8.0, 17.0), 5, basalt_light, rng, 1.1)
		if i % 2 == 0:
			_beam(mb, Vector3(cos(a) * (rad - 0.8), 3.0, sin(a) * rad * 0.66), Vector3(cos(a) * (rad - 0.1), 8.0, sin(a) * rad * 0.66), 0.18, magma)


static func _cinder_gate_a(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var basalt := Color("211c29")
	var magma := MeshBuilder.emissive(Color("ff641c"))
	_closed_box(mb, Vector3(0.0, -2.25, 0.0), Vector3(6.4, 4.5, 5.0), Color("2d2532"), Color("3b303b"))
	for i in range(4):
		var x: float = [-1.7, 1.6, 0.0, 0.9][i]
		var z: float = [-0.7, 0.5, 1.2, -1.25][i]
		_shard(mb, Vector3(x, -0.05, z), rng.randf_range(0.7, 1.15), rng.randf_range(3.25, 6.65), 5, basalt, rng, 1.15)
		_beam(mb, Vector3(x - 0.25, 0.6, z + 0.2), Vector3(x + 0.1, 2.7 + float(i) * 0.4, z + 0.25), 0.12, magma)
	_closed_box(mb, Vector3(0.0, 0.07, 1.75), Vector3(3.8, 0.22, 0.34), magma)


static func _cinder_gate_b(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var bone := Color("ddd2ba")
	var ash := Color("61585a")
	_closed_box(mb, Vector3(0.0, -2.05, 0.0), Vector3(6.6, 4.1, 4.6), Color("3a3034"), ash)
	_bone_arc(mb, Vector3(-2.65, -0.08, 0.7), 5.4, 6.78 + rng.randf() * 0.8, 6, 0.52, bone, 1.0)
	_bone_arc(mb, Vector3(-1.65, -0.08, -0.75), 4.5, 5.38, 5, 0.42, bone.darkened(0.08), 1.0)
	for x in [-2.7, 2.35]:
		_pyramid(mb, Vector3(x, -0.05, 0.35), 0.68, 1.05, 5, bone.darkened(0.12), rng.randf())
	_closed_box(mb, Vector3(0.0, 0.08, -1.75), Vector3(3.4, 0.2, 0.3), MeshBuilder.emissive(Color("ff7220")))
