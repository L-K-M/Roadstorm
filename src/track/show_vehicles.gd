class_name ShowVehicles
extends RefCounted
## Large flat-shaded display vehicles. All noses face -z and all ground contact
## points are at y=0.

const ROTOR_HEIGHT := 3.2
const SEARCHLIGHT := Vector3(0.0, 0.61, -3.25)


static func jet(mb: MeshBuilder) -> void:
	var white := Color("f4f6f2")
	var red := Color("e83232")
	var orange := Color("ff8a24")
	var blue := Color("2358d8")
	var glass := Color("20354e")
	var dark := Color("20242a")
	_tube(mb, [
		[-22.5, 3.0, 0.05, 0.05], [-21.0, 3.0, 0.45, 0.5], [-18.5, 3.0, 1.0, 1.0],
		[-15.0, 3.0, 1.55, 1.45], [-5.0, 3.0, 1.7, 1.55], [8.0, 3.0, 1.65, 1.5],
		[16.0, 3.0, 1.35, 1.25], [21.0, 3.1, 0.65, 0.65], [22.5, 3.1, 0.15, 0.15],
	], white)
	for side in [-1.0, 1.0]:
		var x: float = side * 1.72
		var stripe_cols := [red, orange, blue]
		for k in 3:
			var z0 := -15.0 + float(k) * 9.5
			var z1 := z0 + 9.0
			mb.quad(Vector3(x, 2.52 + float(k) * 0.12, z0), Vector3(x, 2.9 + float(k) * 0.12, z0),
				Vector3(x, 2.78 + float(k) * 0.12, z1), Vector3(x, 2.4 + float(k) * 0.12, z1), stripe_cols[k])
		for i in 9:
			var z := -11.4 + float(i) * 2.55
			mb.quad(Vector3(x, 3.35, z - 0.32), Vector3(x, 3.72, z - 0.32), Vector3(x, 3.72, z + 0.32), Vector3(x, 3.35, z + 0.32), glass)
		mb.quad(Vector3(side * 1.0, 3.65, -18.2), Vector3(side * 1.28, 3.95, -16.4), Vector3(side * 0.45, 4.05, -15.8), Vector3(side * 0.32, 3.82, -18.0), glass.lightened(0.12))
		# Delta wing, raised colour flash and undersurface.
		var r0 := Vector3(side * 1.2, 2.8, -4.0)
		var r1 := Vector3(side * 1.5, 2.8, 9.8)
		var tip := Vector3(side * 9.4, 2.45, 7.5)
		var nav := Color("ff3828") if side < 0 else Color("26ffd0")
		mb.box(tip, Vector3(0.31, 0.22, 0.5), MeshBuilder.emissive(nav))
		mb.tri(r0, tip, r1, white)
		mb.tri(r0 + Vector3(0.0, -0.09, 0.0), r1 + Vector3(0.0, -0.09, 0.0), tip + Vector3(0.0, -0.09, 0.0), white.darkened(0.12))
		mb.tri(Vector3(side * 3.5, 2.74, 1.4), Vector3(side * 8.8, 2.48, 7.1), Vector3(side * 3.7, 2.73, 7.7), red if side > 0.0 else blue)
		# Wingtip accent and horizontal tail.
		mb.tri(Vector3(side * 8.1, 2.5, 6.3), tip + Vector3(0.0, 0.02, 0.0), Vector3(side * 8.0, 2.5, 8.0), orange)
		mb.tri(Vector3(side * 0.6, 3.85, 16.6), Vector3(side * 4.6, 3.65, 21.0), Vector3(side * 0.9, 3.85, 21.7), white)
	# Fin split into adjacent white and red colour masses.
	mb.quad(Vector3(0.0, 3.9, 15.5), Vector3(0.0, 5.95, 17.9), Vector3(0.0, 6.03, 21.1), Vector3(0.0, 4.05, 21.9), white)
	mb.tri(Vector3(0.0, 5.95, 17.9), Vector3(0.0, 8.0, 20.3), Vector3(0.0, 6.03, 21.1), red)
	# Podded engines with dark intakes and exhausts.
	for side in [-1.0, 1.0]:
		var x: float = side * 4.1
		_tube(mb, [[-0.8, 1.85, 0.75, 0.68], [0.0, 1.85, 0.82, 0.75], [4.8, 1.9, 0.72, 0.66], [5.4, 1.9, 0.48, 0.45]], white, x)
		_cap_ring(mb, _oval_ring(-0.84, 1.85, 0.6, 0.54, x), dark)
		_cap_ring(mb, _oval_ring(5.44, 1.9, 0.39, 0.36, x), dark)
		_cap_ring(mb, _oval_ring(5.46, 1.9, 0.28, 0.26, x), MeshBuilder.emissive(Color("ff8a3a")))
		mb.box(Vector3(x, 1.24, -0.56), Vector3(0.43, 0.26, 0.48), MeshBuilder.emissive(Color("fffae1")))
		_gear(mb, x * 0.58, 4.7, 1.7, 0.48)
	_gear(mb, 0.0, -14.0, 1.55, 0.38)
	mb.box(Vector3(0.0, 3.0, -22.45), Vector3(0.12, 0.12, 0.2), MeshBuilder.emissive(Color("fff0b8")))


static func express(mb: MeshBuilder) -> void:
	var white := Color("f2f4ee")
	var blue := Color("1768d8")
	var cyan := Color("20b8e8")
	var red := Color("e83838")
	var glass := Color("1d3348")
	var dark := Color("20242a")
	_tube(mb, [
		[-10.0, 1.75, 0.16, 0.2], [-9.4, 1.8, 0.62, 0.65], [-8.1, 1.95, 1.2, 1.2],
		[-6.4, 2.05, 1.48, 1.55], [6.8, 2.05, 1.5, 1.58], [9.2, 2.05, 1.45, 1.5], [10.0, 2.05, 1.34, 1.4],
	], white)
	for side in [-1.0, 1.0]:
		var x: float = side * 1.52
		mb.quad(Vector3(x, 0.88, -6.3), Vector3(x, 1.22, -6.3), Vector3(x, 1.18, 9.25), Vector3(x, 0.84, 9.25), blue)
		mb.quad(Vector3(x, 1.24, -6.2), Vector3(x, 1.38, -6.2), Vector3(x, 1.34, 9.2), Vector3(x, 1.2, 9.2), cyan)
		for i in 8:
			var z := -4.9 + float(i) * 1.65
			mb.quad(Vector3(x, 2.45, z - 0.5), Vector3(x, 2.93, z - 0.5), Vector3(x, 2.93, z + 0.5), Vector3(x, 2.45, z + 0.5), glass)
		mb.quad(Vector3(side * 1.05, 2.52, -8.0), Vector3(side * 1.22, 2.95, -6.8), Vector3(side * 0.62, 3.05, -6.35), Vector3(side * 0.48, 2.64, -7.85), glass.lightened(0.12))
	# Nose lamps, lower skirt and bright nose chevrons.
	for side in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.42, 1.45, -9.93), Vector3(0.32, 0.16, 0.06), MeshBuilder.emissive(Color("fff4bc")))
		mb.quad(Vector3(side * 0.18, 1.0, -9.96), Vector3(side * 0.18, 1.18, -9.96), Vector3(side * 0.65, 1.55, -9.7), Vector3(side * 0.65, 1.37, -9.7), red)
	mb.box(Vector3(0.0, 0.42, 1.6), Vector3(2.45, 0.5, 15.7), dark)
	for zc in [-5.2, 5.6]:
		mb.box(Vector3(0.0, 0.5, zc), Vector3(2.3, 0.55, 2.7), dark.lightened(0.08))
		for axle in [-0.8, 0.8]:
			for side in [-1.0, 1.0]:
				_wheel_x(mb, Vector3(side * 1.05, 0.37, zc + axle), 0.37, 0.22)
	# Roof gear and a simple angular pantograph.
	mb.box(Vector3(0.0, 3.63, 1.0), Vector3(1.25, 0.22, 4.3), Color("c8cdd2"))
	mb.box(Vector3(0.0, 3.82, 2.2), Vector3(0.9, 0.28, 1.6), Color("aeb5bd"))
	mb.tri(Vector3(-0.65, 3.82, -1.8), Vector3(0.65, 3.82, -1.8), Vector3(0.0, 5.0, -0.5), metal_color())
	mb.box(Vector3(0.0, 5.02, -0.5), Vector3(1.7, 0.08, 0.12), dark)
	# Flat tail face, corridor connection and coupler for the next car.
	mb.box(Vector3(0.0, 2.0, 10.04), Vector3(1.5, 1.8, 0.12), dark)
	mb.box(Vector3(0.0, 1.75, 10.28), Vector3(0.45, 0.35, 0.5), metal_color())
	mb.box(Vector3(0.0, 1.75, 10.62), Vector3(0.16, 0.16, 0.35), dark)


static func helicopter(mb: MeshBuilder) -> void:
	var red := Color("df3038")
	var white := Color("f4f2ea")
	var blue := Color("2458c8")
	var glass := Color("1d3a52")
	var dark := Color("22262c")
	var metal := metal_color()
	_tube(mb, [
		[-4.0, 1.55, 0.15, 0.2], [-3.45, 1.55, 0.82, 0.75], [-2.35, 1.55, 1.25, 1.0],
		[-0.35, 1.55, 1.34, 1.05], [1.15, 1.58, 1.0, 0.88], [1.75, 1.65, 0.42, 0.42],
	], red)
	_tube(mb, [[1.0, 1.72, 0.42, 0.38], [3.8, 1.85, 0.28, 0.25], [6.65, 2.0, 0.1, 0.1]], red)
	for side in [-1.0, 1.0]:
		var x: float = side * 1.35
		mb.quad(Vector3(x, 1.05, -2.1), Vector3(x, 2.08, -2.1), Vector3(x, 2.02, 0.75), Vector3(x, 1.02, 0.75), white)
		mb.quad(Vector3(x + side * 0.01, 1.1, -1.9), Vector3(x + side * 0.01, 1.35, -1.9), Vector3(x + side * 0.01, 1.3, 0.65), Vector3(x + side * 0.01, 1.05, 0.65), blue)
		mb.quad(Vector3(x + side * 0.02, 1.55, -1.75), Vector3(x + side * 0.02, 2.0, -1.75), Vector3(x + side * 0.02, 1.95, -0.35), Vector3(x + side * 0.02, 1.5, -0.35), glass)
		mb.quad(Vector3(side * 0.95, 1.8, -3.35), Vector3(side * 1.08, 2.15, -2.5), Vector3(side * 0.45, 2.25, -2.25), Vector3(side * 0.35, 1.9, -3.45), glass.lightened(0.14))
		var nav := Color("ff5045") if side < 0 else Color("28ffd3")
		mb.box(Vector3(x, 1.43, 0.6), Vector3(0.16, 0.16, 0.24), MeshBuilder.emissive(nav))
	# Mast, skids and cross tubes; the skid shoes touch y=0.
	mb.box(Vector3(0.0, 2.78, 0.0), Vector3(0.35, 0.85, 0.45), dark)
	for side in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.98, 0.11, -0.9), Vector3(0.18, 0.22, 4.4), metal)
		for z in [-2.35, 0.75]:
			mb.box(Vector3(side * 0.82, 0.57, z), Vector3(0.13, 0.95, 0.13), metal)
			mb.box(Vector3(side * 0.48, 0.98, z), Vector3(0.8, 0.12, 0.12), metal)
	# Camera pod, tail fin, stabilizer and tail rotor.
	mb.box(Vector3(0.0, 0.88, -3.25), Vector3(0.6, 0.48, 0.7), dark)
	mb.box(SEARCHLIGHT, Vector3(0.46, 0.13, 0.52), MeshBuilder.emissive(Color("ffffe6")))
	mb.box(Vector3(0.0, 0.88, -3.65), Vector3(0.34, 0.28, 0.08), glass)
	mb.quad(Vector3(0.0, 2.0, 5.7), Vector3(0.0, 3.0, 5.98), Vector3(0.0, 3.05, 6.5), Vector3(0.0, 2.1, 6.75), red)
	mb.tri(Vector3(0.0, 3.0, 5.98), Vector3(0.0, 4.0, 6.25), Vector3(0.0, 3.05, 6.5), blue)
	for side in [-1.0, 1.0]:
		mb.tri(Vector3(0.0, 2.0, 5.1), Vector3(side * 1.65, 1.95, 5.9), Vector3(0.0, 2.0, 6.05), white)
	mb.box(Vector3(0.0, 3.96, 6.25), Vector3(0.24, 0.18, 0.26), MeshBuilder.emissive(Color("ff3828")))
	mb.box(Vector3(0.24, 2.35, 6.15), Vector3(0.08, 1.25, 0.16), dark)
	mb.box(Vector3(0.24, 2.35, 6.15), Vector3(0.08, 0.16, 1.25), dark)


static func rotor(mb: MeshBuilder) -> void:
	var blade := Color("30343a")
	var tip := Color("e83232")
	var metal := metal_color()
	mb.cylinder(Vector3(0.0, -0.16, 0.0), 0.38, 0.32, 8, metal, metal.lightened(0.15), 0.24)
	for i in 4:
		var a := TAU * float(i) / 4.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var root := dir * 0.32
		var end := dir * 5.35
		mb.quad(root - side * 0.26, root + side * 0.26, end + side * 0.13, end - side * 0.13, blade)
		var tip0 := dir * 4.75
		mb.quad(tip0 - side * 0.17 + Vector3(0.0, 0.015, 0.0), tip0 + side * 0.17 + Vector3(0.0, 0.015, 0.0),
			end + side * 0.13 + Vector3(0.0, 0.015, 0.0), end - side * 0.13 + Vector3(0.0, 0.015, 0.0), tip)
	mb.cylinder(Vector3(0.0, 0.12, 0.0), 0.22, 0.16, 8, tip, tip, 0.16)


static func metal_color() -> Color:
	return Color("9aa2ac")


static func _tube(mb: MeshBuilder, specs: Array, col: Color, x: float = 0.0) -> void:
	var rings: Array = []
	for s in specs:
		rings.push_back(_oval_ring(float(s[0]), float(s[1]), float(s[2]), float(s[3]), x))
	for r in range(rings.size() - 1):
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		for i in a.size():
			var j := (i + 1) % a.size()
			mb.quad(a[i], b[i], b[j], a[j], col)
	_cap_ring(mb, rings[0], col)
	_cap_ring(mb, rings[rings.size() - 1], col)


static func _oval_ring(z: float, y: float, rx: float, ry: float, x: float = 0.0) -> Array:
	return [
		Vector3(x, y - ry, z), Vector3(x - rx * 0.85, y - ry * 0.65, z),
		Vector3(x - rx, y - ry * 0.2, z), Vector3(x - rx, y + ry * 0.65, z),
		Vector3(x - rx * 0.65, y + ry * 0.88, z), Vector3(x, y + ry, z),
		Vector3(x + rx * 0.65, y + ry * 0.88, z), Vector3(x + rx, y + ry * 0.65, z),
		Vector3(x + rx, y - ry * 0.2, z), Vector3(x + rx * 0.85, y - ry * 0.65, z),
	]


static func _cap_ring(mb: MeshBuilder, ring: Array, col: Color) -> void:
	var c := Vector3.ZERO
	for p: Vector3 in ring:
		c += p
	c /= float(ring.size())
	for i in ring.size():
		mb.tri(c, ring[(i + 1) % ring.size()], ring[i], col)


static func _gear(mb: MeshBuilder, x: float, z: float, y_top: float, r: float) -> void:
	var metal := metal_color()
	mb.box(Vector3(x, (y_top + r) * 0.5, z), Vector3(0.15, y_top - r, 0.15), metal)
	mb.box(Vector3(x, r, z), Vector3(0.68, 0.11, 0.11), metal)
	_wheel_x(mb, Vector3(x - 0.2, r, z), r, 0.2)
	_wheel_x(mb, Vector3(x + 0.2, r, z), r, 0.2)


static func _wheel_x(mb: MeshBuilder, c: Vector3, r: float, width: float) -> void:
	var tyre := Color("24262a")
	var hub := Color("c4c9cf")
	var hw := width * 0.5
	for i in 8:
		var a0 := TAU * float(i) / 8.0
		var a1 := TAU * float(i + 1) / 8.0
		var p0 := Vector3(0.0, cos(a0) * r, sin(a0) * r)
		var p1 := Vector3(0.0, cos(a1) * r, sin(a1) * r)
		mb.quad(c + Vector3(-hw, p0.y, p0.z), c + Vector3(-hw, p1.y, p1.z), c + Vector3(hw, p1.y, p1.z), c + Vector3(hw, p0.y, p0.z), tyre)
		for x in [-hw, hw]:
			var q0 := c + Vector3(x, p0.y * 0.58, p0.z * 0.58)
			var q1 := c + Vector3(x, p1.y * 0.58, p1.z * 0.58)
			mb.tri(c + Vector3(x, 0.0, 0.0), q0, q1, hub)
			mb.quad(q0, c + Vector3(x, p0.y, p0.z), c + Vector3(x, p1.y, p1.z), q1, tyre)
