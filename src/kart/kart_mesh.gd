class_name KartMesh
extends RefCounted
## Reusable flat-shaded props. The road frame points down local -Z.

const K := KartItems.Kind
const CYAN := Color("45faff")
const GOLD := Color("ffcf26")
const WHITE := Color("edffff")
const INK := Color("112047")
const RAINBOW := [Color("ff4969"), Color("ff9126"), Color("ffdc22"), Color("6bfd81"),
	Color("19e4ff"), Color("6187ff"), Color("bf75ff")]


static func _lit(c: Color) -> Color:
	return MeshBuilder.emissive(c)


static func _bar(m: MeshBuilder, a: Vector3, b: Vector3, width: float, tint: Color) -> void:
	var original := m.xform
	var axis := b - a
	var up := Vector3.UP if absf(axis.normalized().y) < 0.99 else Vector3.RIGHT
	m.xform *= Transform3D(Basis.looking_at(axis, up), (a + b) / 2.0)
	m.box(Vector3.ZERO, Vector3(width, width, axis.length()), _lit(tint), _lit(tint), false)
	m.xform = original


static func _arc(m: MeshBuilder, at: Vector3, radius: float, width: float, tint: Color,
		start := 0.0, sweep := TAU, segments := 24) -> void:
	for i in segments:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, start + sweep * i / segments)
		var b := Vector3.RIGHT.rotated(Vector3.BACK, start + sweep * (i + 1) / segments)
		m.quad(at + a * radius, at + b * radius, at + b * (radius - width), at + a * (radius - width), _lit(tint))


static func crystal(gold: bool) -> ArrayMesh:
	var m := MeshBuilder.new()
	var light := GOLD if gold else CYAN
	var shadow := Color("ff692a") if gold else Color("1766e7")
	# A bevel surrounding a dark inset keeps the bolt legible against snow.
	for i in 6:
		var a := Vector3.UP.rotated(Vector3.BACK, TAU * i / 6.0)
		var b := Vector3.UP.rotated(Vector3.BACK, TAU * (i + 1) / 6.0)
		var rim := Vector3.BACK * 0.24
		m.quad(a, b, b * 0.8 + rim, a * 0.8 + rim, _lit([WHITE, light, shadow, shadow, light, light][i]))
		m.tri(rim, rim + a * 0.8, rim + b * 0.8, _lit(INK))
		m.tri(a, b, -rim * 2, _lit(shadow if i % 2 else light))
	var z := 0.26
	if gold:
		var center := Vector3.BACK * z
		for i in 10:
			var a := Vector3.UP.rotated(Vector3.BACK, i * TAU / 10)
			var b := Vector3.UP.rotated(Vector3.BACK, (i + 1) * TAU / 10)
			var outer := 0.65 if i % 2 == 0 else 0.32
			m.tri(center, center + a * outer, center + b * (0.97 - outer), _lit(WHITE if i < 3 else GOLD))
		for sign_x: int in [-1, 1]:
			var side := Vector3.RIGHT * sign_x
			for i in 3:
				var root := side * 0.96 + Vector3.UP * (0.25 - i * 0.23)
				m.quad(root, root + Vector3.DOWN * 0.17, root + side * (0.38 - i * 0.11),
					root + side * (0.67 - i * 0.14) + Vector3.UP * 0.36, _lit(WHITE if i == 0 else GOLD))
		return m.commit()
	var tip := Vector3(0.31, 0.63, z)
	var l := Vector3(-0.39, -0.11, z)
	var r := Vector3(0.38, 0.12, z)
	m.tri(tip, Vector3(-0.09, 0.58, z), l, _lit(WHITE))
	m.tri(tip, l, Vector3(0.01, 0.04, z), _lit(WHITE))
	m.tri(l, r, Vector3(0.01, 0.04, z), _lit(light))
	m.tri(l, Vector3(-0.02, -0.11, z), r, _lit(light))
	m.tri(Vector3(-0.02, -0.11, z), r, Vector3(-0.29, -0.63, z), _lit(light))
	return m.commit()


static func pad(gold: bool) -> ArrayMesh:
	var m := MeshBuilder.new()
	m.xform = Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3.UP * 0.09)
	_arc(m, Vector3.ZERO, 1.22, 0.13, GOLD if gold else CYAN, 0, TAU, 12)
	for i in 4:
		_arc(m, Vector3.ZERO, 1.4, 0.1, WHITE, PI * i / 2 + 0.12, 1.3, 3)
	return m.commit()


static func field(kind: KartItems.Kind) -> ArrayMesh:
	var m := MeshBuilder.new()
	var col := KartItems.tint(kind)
	match kind:
		K.SPACE_FOLD:
			var center := Vector3.UP * 1.65
			_arc(m, center, 3.6, 0.35, Color("5638d6"))
			_arc(m, center, 3.25, 0.10, WHITE)
			for i in 12:
				_arc(m, center, 4.0, 0.28, CYAN if i % 2 else col, PI * i / 6, 0.4, 3)
		K.RAINBOW_RUN:
			for i in RAINBOW.size():
				_arc(m, Vector3.ZERO, 4.42 - i * 0.16, 0.16, RAINBOW[i], 0, PI, 16)
		K.SPORE_BLOOM:
			for i in 3:
				var p := Vector3(i - 1, 1.42 if i == 1 else 0.93, 0)
				var tint := col if i == 1 else CYAN
				m.cylinder(p, 0.48, 0.34, 7, _lit(tint), _lit(WHITE), 0.23)
				m.cylinder(p - Vector3.UP * 0.25, 0.1, 0.18, 6, _lit(WHITE), _lit(tint))
				for j in 4:
					m.box(p + Vector3(-0.27 + j * 0.18, -0.55 - (j % 2) * 0.17, 0), Vector3(0.04, 0.42, 0.04), _lit(tint))
		K.STORM_CALLER:
			for i in 13:
				var base := Vector3(4 * sin(i * 2.4), 9.5 + sin(i * 3.7), 5.4 * (i - 6))
				m.cylinder(base, 5.5, 2.9, 7, Color("514e93"), Color("818dd6"), 8)
				m.cylinder(base + Vector3.UP * 2.7, 7.5, 2.5, 7, Color("8994d1"), Color("dcebff"), 4)
				m.cylinder(base - Vector3.UP * 1.55, 4.6, 0.18, 7, _lit(col), _lit(col), 5.5)
		K.AVALANCHE:
			for i in 13:
				var p := Vector3((i - 6) * 1.24, 0.3, sin(i * 6.1) * 3)
				m.cylinder(p, 1.53, 1.65 + sin(i * 2.3) * 0.5, 5, Color("749ed1"), _lit(WHITE), 0.95)
				m.cone(p + Vector3.UP * 0.4, 1.4, 1.65 + cos(i * 2.1) * 0.7, 6, _lit(col))
		K.FROST_TRAIL, K.MOLTEN_HEART:
			for i in 5:
				var p := Vector3(0.0, 0.10 + 0.014 * (i % 2), 0.9 * (i - 2))
				var hot := kind == K.MOLTEN_HEART
				var alt := Color("e43322") if hot else Color("418ee7")
				m.quad(p + Vector3(-1.6, 0, -0.4), p + Vector3(1.8, 0, -0.4), p + Vector3(1.5, 0, 0.4),
					p + Vector3(-1.85, 0, 0.4), _lit(alt if i % 2 else col))
				m.tri(p + Vector3(-1.65, 0.018, 0.32), p + Vector3(1.3, 0.018, -0.25),
					p + Vector3(-1.5, 0.018, -0.16), _lit(GOLD if hot else WHITE))
		K.AURORA, K.SLIPSTREAM_EXPRESS:
			var wide := kind == K.AURORA
			for side: int in [-1, 1]:
				var edge := Vector3.RIGHT * side * (5.3 if wide else 2.14)
				var tip := Vector3(0, 0.14, -1.5)
				var wing := edge + Vector3(0, 0.14, 1.0)
				for i in 2:
					var p := Vector3.BACK * (i * 1.6 - 0.8)
					m.quad(tip + p, wing + p, wing + p + Vector3.BACK * 0.76,
						tip + p + Vector3.BACK * 0.76, _lit(col if i else WHITE))
				_bar(m, edge + Vector3(0, 0.17, -3.95), edge + Vector3(0, 0.17, 3.95), 0.14, col)
				if wide:
					for i in 8:
						var end := edge + Vector3(0, 1.2 + sin(i * PI / 4), i - 3.5)
						_bar(m, end, end + Vector3.UP * 2.4, 0.16, Color("ab84ff") if i % 2 else col)
	return m.commit()


static func aura(kind: KartItems.Kind) -> ArrayMesh:
	var m := MeshBuilder.new()
	var col := KartItems.tint(kind)
	match kind:
		K.SHIELD, K.KING_TIDE, K.TIME_WARP:
			for i in 3:
				var angle := i * PI / 3.0
				m.xform = Transform3D(Basis(Vector3.UP, angle) * Basis(Vector3.RIGHT, 0.35), Vector3.UP * 0.6)
				_arc(m, Vector3.ZERO, 2.92, 0.048, col, -0.16, PI + 0.32)
			m.xform = Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.UP * 0.45)
			for i in 24:
				_arc(m, Vector3.ZERO, 2.95, 0.14 if i % 3 else 0.28, WHITE if i % 3 else col, TAU * i / 24, 0.21, 2)
		K.MARS_THRUSTERS, K.AFTERBURNER:
			for side: int in [-1, 1]:
				for i in 8:
					var p := Vector3(0.61 * side, 0.48, 2.05)
					var d := Vector3.RIGHT.rotated(Vector3.BACK, TAU * i / 8)
					var n := Vector3.RIGHT.rotated(Vector3.BACK, TAU * (i + 1) / 8)
					var end := Vector3.BACK * 1.05
					m.quad(p + d * 0.16, p + n * 0.16, p + n * 0.32 + end, p + d * 0.32 + end, _lit(WHITE))
					m.tri(p + d * 0.32 + end, p + n * 0.32 + end, p + Vector3.BACK * 3.6, _lit(col if i % 2 else GOLD))
		K.GRAVITY_FLIP, K.CLOUD_NINE:
			for side: int in [-1, 1]:
				var wing := Vector3(side * 1.0, 0.36, 0.2)
				for i in 4:
					var p := wing + Vector3.BACK * i * 0.43
					var end := p + Vector3(side * (2.6 - i * 0.38), 0.55 - i * 0.11, 0.72)
					m.quad(p, p + Vector3.BACK * 0.34, end + Vector3.BACK * 0.18,
						end, _lit(WHITE if i % 2 else col))
		K.SKY_LANTERNS:
			for i in 3:
				var p := Vector3((i - 1) * 1.8, 1.98 if i == 1 else 1.4, 0)
				m.cylinder(p, 0.36, 0.81, 6, _lit(col), _lit(GOLD), 0.46)
				m.cylinder(p - Vector3.UP * 0.44, 0.28, 0.1, 6, _lit(WHITE), _lit(GOLD))
				m.cone(p + Vector3.UP * 0.41, 0.47, 0.19, 6, _lit(Color("ff5854")))
		K.REEF_BREAK:
			# Sweep a curling cross-section along a crescent. Split the lip
			# into whitecaps so a rival can see which way the wave travels.
			var water := [Color("1964c4"), Color("158de1"), Color("1bbccf"), col, WHITE, Color("b8ffff")]
			var prev: Array[Vector3] = []
			for i in 25:
				var t := (i - 12.0) / 12
				var foot := Vector3(3.55 * t, -0.86, 3.2 - 4.1 * t * t)
				var h := 1.0 + 1.24 * t * t + 0.13 * cos(i * 2.4)
				var row: Array[Vector3] = [foot + Vector3.BACK * 1.5,
					foot + Vector3(0, h * 0.24, 0.45), foot + Vector3(0, h * 0.5, -0.25),
					foot + Vector3(0, h * 0.85, -0.65), foot + Vector3(0, h, -1.0),
					foot + Vector3(0, h * 0.94, -1.44), foot + Vector3(0, h * 0.56, -1.65)]
				if i > 0:
					for j in water.size():
						var color: Color = water[j]
						m.quad(prev[j], prev[j + 1], row[j + 1], row[j], _lit(color.lightened(0.08 * (i % 3))))
				prev = row
		K.BLOSSOM_WIND, K.CANOPY_RUSH:
			for i in 31:
				var a := 2.4 * i
				var p := Vector3(2.6 * cos(a), 0.15 + fmod(i * 0.413, 1.92), 2.6 * sin(a))
				m.xform = Transform3D(Basis(Vector3.UP, -a) * Basis(Vector3.BACK, i * 0.3), p)
				var tip := Vector3(0, 0.18, 0)
				var root := Vector3(0, -0.15, 0)
				for side: int in [-1, 1]:
					m.quad(root, Vector3(0.11 * side, 0.02, 0.05), Vector3(0.065 * side, 0.21, 0.02),
						tip, _lit(col if side < 0 else col.lightened(0.52)))
		_:
			# Chevron fins carry the item's colour on both flanks. The
			# centre is left open so drivers can still see the next turn.
			for side: int in [-1, 1]:
				for i in 3:
					var p := Vector3(side * 1.24, 0.27 + 0.15 * i, 1.7 - i * 0.93)
					m.tri(p + Vector3.FORWARD * 1.15, p, p + Vector3(side * 0.66, 0.12, 0.16), _lit(col if i != 1 else WHITE))
	return m.commit()
