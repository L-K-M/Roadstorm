class_name Props
extends RefCounted
## Low-poly scenery generators. Each one writes into `mb` in local space
## (y up, -z toward the road's direction of travel) and relies on the caller
## to set `mb.xform` to the placement transform, including uniform scale.

const BLOCK_FONT := {
	"A": ["01110", "10001", "11111", "10001", "10001"],
	"B": ["11110", "10001", "11110", "10001", "11110"],
	"C": ["01111", "10000", "10000", "10000", "01111"],
	"D": ["11110", "10001", "10001", "10001", "11110"],
	"E": ["11111", "10000", "11110", "10000", "11111"],
	"F": ["11111", "10000", "11110", "10000", "10000"],
	"G": ["01111", "10000", "10011", "10001", "01111"],
	"H": ["10001", "10001", "11111", "10001", "10001"],
	"I": ["11111", "00100", "00100", "00100", "11111"],
	"K": ["10001", "10010", "11100", "10010", "10001"],
	"L": ["10000", "10000", "10000", "10000", "11111"],
	"M": ["10001", "11011", "10101", "10001", "10001"],
	"N": ["10001", "11001", "10101", "10011", "10001"],
	"O": ["01110", "10001", "10001", "10001", "01110"],
	"P": ["11110", "10001", "11110", "10000", "10000"],
	"R": ["11110", "10001", "11110", "10010", "10001"],
	"S": ["01111", "10000", "01110", "00001", "11110"],
	"T": ["11111", "00100", "00100", "00100", "00100"],
	"U": ["10001", "10001", "10001", "10001", "01110"],
	"V": ["10001", "10001", "10001", "01010", "00100"],
	"W": ["10001", "10001", "10101", "11011", "10001"],
	"X": ["10001", "01010", "00100", "01010", "10001"],
	"Y": ["10001", "01010", "00100", "00100", "00100"],
	"Z": ["11111", "00010", "00100", "01000", "11111"],
	"0": ["01110", "10011", "10101", "11001", "01110"],
	"1": ["00100", "01100", "00100", "00100", "01110"],
	"2": ["11110", "00001", "01110", "10000", "11111"],
	"3": ["11110", "00001", "00110", "00001", "11110"],
	"4": ["10010", "10010", "11111", "00010", "00010"],
	"5": ["11111", "10000", "11110", "00001", "11110"],
	"6": ["01110", "10000", "11110", "10001", "01110"],
	"7": ["11111", "00001", "00010", "00100", "00100"],
	"8": ["01110", "10001", "01110", "10001", "01110"],
	"9": ["01110", "10001", "01111", "00001", "01110"],
	"!": ["00100", "00100", "00100", "00000", "00100"],
	"-": ["00000", "00000", "01110", "00000", "00000"],
	"'": ["00100", "00100", "00000", "00000", "00000"],
	" ": ["00000", "00000", "00000", "00000", "00000"],
	"<": ["00010", "00100", "01000", "00100", "00010"],
	">": ["01000", "00100", "00010", "00100", "01000"],
	"J": ["00111", "00010", "00010", "10010", "01100"],
	"Q": ["01110", "10001", "10101", "10010", "01101"],
}

const BILLBOARD_WORDS := [
	"ROADSTORM", "TURBO", "SUN COLA", "DRIFT", "GO GO GO", "HYPER", "VOLT", "MAX POWER",
	"SPEED", "RADICAL", "BLAST", "ZOOM", "WAVE FM", "NITRO", "PIXEL", "SUPER",
]


static func shade(c: Color, amount: float) -> Color:
	if amount >= 0.0:
		return c.lightened(amount)
	return c.darkened(-amount)


static func jitter(c: Color, rng: RandomNumberGenerator, amount: float) -> Color:
	return shade(c, rng.randf_range(-amount, amount))


## Writes text as raised blocks on the plane z = `z`, facing +z, centred on x=0
## with the baseline at y. Returns the text width.
static func block_text(mb: MeshBuilder, text: String, y: float, z: float, cell: float, col: Color) -> float:
	var advance := 6.0 * cell
	var width := advance * float(text.length()) - cell
	var x0 := -width * 0.5
	for ci in text.length():
		var ch := text.substr(ci, 1)
		var rows: Array = BLOCK_FONT.get(ch, BLOCK_FONT[" "])
		for r in 5:
			var row: String = rows[r]
			var c := 0
			while c < 5:
				if row[c] != "1":
					c += 1
					continue
				var run := 1
				while c + run < 5 and row[c + run] == "1":
					run += 1
				var x := x0 + float(ci) * advance + float(c) * cell
				var yy := y + float(4 - r) * cell
				mb.quad(Vector3(x, yy, z), Vector3(x, yy + cell, z), Vector3(x + cell * run, yy + cell, z), Vector3(x + cell * run, yy, z), col)
				c += run
	return width


static func palm(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var trunk_a := Color("8a6440")
	var trunk_b := Color("a47a50")
	var leaf := Color("2f9a3a")
	var leaf_b := Color("3fb048")
	var h := rng.randf_range(7.0, 10.0)
	var lean := Vector3(rng.randf_range(-1.6, 1.6), 0.0, rng.randf_range(-1.6, 1.6))
	var segs := 5
	var r0 := 0.35
	var top := Vector3.ZERO
	for i in segs:
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var c0 := lean * (t0 * t0) + Vector3(0.0, h * t0, 0.0)
		var c1 := lean * (t1 * t1) + Vector3(0.0, h * t1, 0.0)
		var ra := r0 * (1.0 - t0 * 0.35)
		var rb := r0 * (1.0 - t1 * 0.35)
		var col := trunk_a if i % 2 == 0 else trunk_b
		for k in 5:
			var a0 := TAU * float(k) / 5.0
			var a1 := TAU * float(k + 1) / 5.0
			var d0 := Vector3(cos(a0), 0.0, sin(a0))
			var d1 := Vector3(cos(a1), 0.0, sin(a1))
			mb.quad(c0 + d0 * ra, c0 + d1 * ra, c1 + d1 * rb, c1 + d0 * rb, col)
		top = c1
	# Fronds: drooping double-sided blades.
	var n := rng.randi_range(6, 8)
	var rot := rng.randf() * TAU
	for i in n:
		var a := rot + TAU * float(i) / float(n)
		var dir := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var length := rng.randf_range(3.6, 4.8)
		var p0 := top
		var p1 := top + dir * (length * 0.5) + Vector3(0.0, 0.7, 0.0)
		var p2 := top + dir * length + Vector3(0.0, -1.4, 0.0)
		var w := 0.75
		var col := leaf if i % 2 == 0 else leaf_b
		mb.tri(p0, p1 - side * w, p1 + side * w, col)
		mb.tri(p1 - side * w, p2, p1 + side * w, col.darkened(0.1))
	mb.box(top + Vector3(0.0, -0.3, 0.0), Vector3(0.5, 0.5, 0.5), Color("5a4028"))


static func pine(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var dark := jitter(Color("2c6a3a"), rng, 0.08)
	var trunk := Color("6a4a30")
	var h := rng.randf_range(9.0, 14.0)
	mb.cylinder(Vector3.ZERO, 0.35, h * 0.25, 5, trunk, trunk)
	var tiers := 3
	var rot := rng.randf() * TAU
	for i in tiers:
		var t := float(i) / float(tiers)
		var base := h * (0.18 + t * 0.26)
		var radius := h * 0.32 * (1.0 - t * 0.32)
		var height := h * (0.45 - t * 0.06)
		mb.cone(Vector3(0.0, base, 0.0), radius, height, 6, dark.lightened(t * 0.08), rot + t, 0.12)


static func tree(mb: MeshBuilder, rng: RandomNumberGenerator, leaf: Color = Color("4f9e3a")) -> void:
	var trunk := Color("6e5034")
	var h := rng.randf_range(3.0, 4.5)
	mb.cylinder(Vector3.ZERO, 0.3, h, 5, trunk, trunk, 0.22)
	blob(mb, rng, Vector3(0.0, h + 1.6, 0.0), Vector3(2.6, 2.4, 2.6) * rng.randf_range(0.9, 1.25), jitter(leaf, rng, 0.08))


static func autumn_tree(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var leaves := [Color("e07a2a"), Color("d8452a"), Color("f0b030"), Color("b8582a")]
	tree(mb, rng, leaves[rng.randi() % leaves.size()])


static func bush(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	blob(mb, rng, Vector3(0.0, 0.7, 0.0), Vector3(1.6, 1.1, 1.6), jitter(Color("3f8f34"), rng, 0.1))


## Faceted blob: an irregular hexagonal bipyramid with a middle ring.
static func blob(mb: MeshBuilder, rng: RandomNumberGenerator, c: Vector3, r: Vector3, col: Color) -> void:
	var n := 6
	var ring_lo: Array[Vector3] = []
	var ring_hi: Array[Vector3] = []
	var rot := rng.randf() * TAU
	for i in n:
		var a := rot + TAU * float(i) / float(n)
		var j := rng.randf_range(0.85, 1.15)
		ring_lo.push_back(c + Vector3(cos(a) * r.x * j, -r.y * 0.25, sin(a) * r.z * j))
		var a2 := a + PI / float(n)
		var j2 := rng.randf_range(0.8, 1.05)
		ring_hi.push_back(c + Vector3(cos(a2) * r.x * 0.75 * j2, r.y * 0.35, sin(a2) * r.z * 0.75 * j2))
	var top := c + Vector3(0.0, r.y, 0.0)
	var bottom := c + Vector3(0.0, -r.y * 0.7, 0.0)
	for i in n:
		var k := (i + 1) % n
		mb.tri(ring_lo[i], ring_hi[i], ring_lo[k], col)
		mb.tri(ring_hi[i], ring_hi[k], ring_lo[k], col.darkened(0.06))
		mb.tri(ring_hi[i], top, ring_hi[k], col.lightened(0.05))
		mb.tri(ring_lo[i], ring_lo[k], bottom, col.darkened(0.15))


static func rock(mb: MeshBuilder, rng: RandomNumberGenerator, col: Color = Color("9a8a78")) -> void:
	var s := rng.randf_range(1.2, 2.4)
	blob(mb, rng, Vector3(0.0, s * 0.45, 0.0), Vector3(s * 1.3, s, s * 1.1), jitter(col, rng, 0.08))


static func cactus(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var col := jitter(Color("4f8f3a"), rng, 0.06)
	var h := rng.randf_range(3.5, 6.0)
	var r := 0.4
	mb.cylinder(Vector3.ZERO, r, h, 6, col, col.lightened(0.1), r * 0.6)
	var arms := rng.randi_range(1, 2)
	for i in arms:
		var side := -1.0 if i == 0 else 1.0
		var y := h * rng.randf_range(0.35, 0.6)
		var out := 1.1
		mb.box(Vector3(side * out * 0.55, y, 0.0), Vector3(out, 0.55, 0.55), col.darkened(0.05))
		var up := rng.randf_range(1.2, 2.0)
		mb.cylinder(Vector3(side * out, y - 0.27, 0.0), 0.3, up, 6, col, col.lightened(0.1), 0.2)


static func mesa(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var w := rng.randf_range(40.0, 90.0)
	var d := rng.randf_range(30.0, 70.0)
	var h := rng.randf_range(35.0, 80.0)
	var bands := [Color("c0603a"), Color("d8884f"), Color("a84a30")]
	var poly := PackedVector2Array()
	var n := 7
	for i in n:
		var a := TAU * float(i) / float(n)
		poly.push_back(Vector2(cos(a) * w * rng.randf_range(0.8, 1.1), sin(a) * d * rng.randf_range(0.8, 1.1)))
	var y := -4.0
	var layers := 3
	for i in layers:
		var y1 := y + (h + 4.0) / float(layers)
		var shrink := 1.0 - float(i) * 0.06
		var p2 := PackedVector2Array()
		for v in poly:
			p2.push_back(v * shrink)
		mb.prism(p2, y, y1, bands[i % bands.size()], Color("d89a60"))
		y = y1


static func villa(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var walls := [Color("f4efe4"), Color("f2d8b0"), Color("e8f0f4"), Color("f6c8b8")]
	var wall: Color = walls[rng.randi() % walls.size()]
	var roof := Color("c8582f")
	var w := rng.randf_range(9.0, 14.0)
	var d := rng.randf_range(7.0, 10.0)
	var h := rng.randf_range(4.0, 7.0)
	mb.box(Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d), wall)
	# Hip roof.
	var ry := h
	var peak := 2.6
	var hw := w * 0.5 + 0.5
	var hd := d * 0.5 + 0.5
	var a := Vector3(-hw, ry, -hd)
	var b := Vector3(hw, ry, -hd)
	var c := Vector3(hw, ry, hd)
	var e := Vector3(-hw, ry, hd)
	var r0 := Vector3(-w * 0.18, ry + peak, 0.0)
	var r1 := Vector3(w * 0.18, ry + peak, 0.0)
	mb.quad(a, r0, r1, b, roof)
	mb.quad(c, r1, r0, e, roof.darkened(0.08))
	mb.tri(b, r1, c, roof.lightened(0.05))
	mb.tri(e, r0, a, roof.darkened(0.12))
	# Windows on the long sides.
	var win := Color("3a5a7a")
	var nwin := int(w / 3.0)
	for i in nwin:
		var x := -w * 0.5 + (float(i) + 0.5) * w / float(nwin)
		for zs in [-1.0, 1.0]:
			var z: float = zs * (d * 0.5 + 0.02)
			var y0 := h * 0.4
			if zs > 0.0:
				mb.quad(Vector3(x - 0.6, y0, z), Vector3(x - 0.6, y0 + 1.4, z), Vector3(x + 0.6, y0 + 1.4, z), Vector3(x + 0.6, y0, z), win)
			else:
				mb.quad(Vector3(x + 0.6, y0, z), Vector3(x + 0.6, y0 + 1.4, z), Vector3(x - 0.6, y0 + 1.4, z), Vector3(x - 0.6, y0, z), win)


static func umbrella(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var cols := [Color("e83a3a"), Color("2f7fe0"), Color("f2c230"), Color("3ab86a")]
	var col: Color = cols[rng.randi() % cols.size()]
	mb.cylinder(Vector3.ZERO, 0.06, 2.4, 4, Color("e8e8e8"), Color("e8e8e8"))
	var n := 8
	var apex := Vector3(0.0, 2.9, 0.0)
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var b0 := Vector3(cos(a0) * 1.6, 2.2, sin(a0) * 1.6)
		var b1 := Vector3(cos(a1) * 1.6, 2.2, sin(a1) * 1.6)
		var c := col if i % 2 == 0 else Color("f8f6f0")
		mb.tri(b0, b1, apex, c)


static func billboard(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var schemes := [
		[Color("e8262b"), Color("ffffff"), Color("f2c230")],
		[Color("1f4fd8"), Color("ffffff"), Color("f2c230")],
		[Color("f2c230"), Color("1a1a1a"), Color("e8262b")],
		[Color("2fb84a"), Color("ffffff"), Color("1a1a1a")],
		[Color("1a1a1a"), Color("f2c230"), Color("ff3fa8")],
		[Color("ff7a1a"), Color("ffffff"), Color("1f4fd8")],
	]
	var sch: Array = schemes[rng.randi() % schemes.size()]
	var w := 14.0
	var h := 4.2
	var y0 := 2.6
	var post := Color("8a8f96")
	mb.box(Vector3(-w * 0.32, y0 * 0.5, 0.25), Vector3(0.3, y0, 0.3), post)
	mb.box(Vector3(w * 0.32, y0 * 0.5, 0.25), Vector3(0.3, y0, 0.3), post)
	mb.box(Vector3(0.0, y0 + h * 0.5, 0.25), Vector3(w + 0.4, h + 0.4, 0.3), sch[0].darkened(0.3))
	# Face toward +z (the caller turns it toward the road).
	var z := 0.42
	mb.quad(Vector3(-w * 0.5, y0, z), Vector3(-w * 0.5, y0 + h, z), Vector3(w * 0.5, y0 + h, z), Vector3(w * 0.5, y0, z), sch[0])
	mb.quad(Vector3(-w * 0.5, y0 + 0.25, z + 0.01), Vector3(-w * 0.5, y0 + 0.6, z + 0.01), Vector3(w * 0.5, y0 + 0.6, z + 0.01), Vector3(w * 0.5, y0 + 0.25, z + 0.01), sch[2])
	var word: String = BILLBOARD_WORDS[rng.randi() % BILLBOARD_WORDS.size()]
	var cell := minf(0.55, (w - 1.2) / (6.0 * float(word.length())))
	block_text(mb, word, y0 + h * 0.5 - cell * 2.0 + 0.25, z + 0.02, cell, sch[1])


static func sailboat(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var hull := Color("f4f4f4")
	var sail_cols := [Color("ffffff"), Color("f2c230"), Color("e8262b")]
	var l := 7.0
	mb.hexahedron([
		Vector3(-0.9, 0.0, -l * 0.35), Vector3(0.9, 0.0, -l * 0.35), Vector3(0.9, 0.0, l * 0.4), Vector3(-0.9, 0.0, l * 0.4),
		Vector3(-1.4, 1.0, -l * 0.5), Vector3(1.4, 1.0, -l * 0.5), Vector3(1.4, 1.0, l * 0.5), Vector3(-1.4, 1.0, l * 0.5),
	], hull, Color("c89a60"))
	mb.box(Vector3(0.0, 5.0, 0.0), Vector3(0.15, 8.0, 0.15), Color("d0d0d0"))
	var sc: Color = sail_cols[rng.randi() % sail_cols.size()]
	mb.tri(Vector3(0.0, 1.5, -0.2), Vector3(0.0, 8.8, -0.2), Vector3(0.0, 1.5, 3.2), sc)


static func chalet(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var wood := jitter(Color("8a5a34"), rng, 0.06)
	var w := rng.randf_range(8.0, 11.0)
	var d := rng.randf_range(7.0, 9.0)
	var h := 4.5
	mb.box(Vector3(0.0, 1.0, 0.0), Vector3(w, 2.0, d), Color("e8e2d8"))
	mb.box(Vector3(0.0, 2.0 + (h - 2.0) * 0.5, 0.0), Vector3(w, h - 2.0, d), wood)
	gable_roof(mb, w + 1.6, d + 1.2, h, 3.4, Color("5a3a2a"))


static func barn(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var red := jitter(Color("b8302a"), rng, 0.05)
	var w := rng.randf_range(10.0, 14.0)
	var d := rng.randf_range(16.0, 22.0)
	var h := 6.0
	mb.box(Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d), red)
	gable_roof(mb, w + 0.8, d + 0.8, h, 4.0, Color("5a5a62"))
	mb.box(Vector3(0.0, 2.2, d * 0.5 + 0.02), Vector3(4.0, 4.4, 0.05), Color("f2eee4"))
	mb.cylinder(Vector3(w * 0.5 + 3.0, 0.0, 0.0), 2.2, 11.0, 8, Color("c8ccd2"), Color("9aa0a8"), 2.2)
	mb.cone(Vector3(w * 0.5 + 3.0, 11.0, 0.0), 2.4, 1.6, 8, Color("9aa0a8"))


## Gable roof along z: ridge parallel to z.
static func gable_roof(mb: MeshBuilder, w: float, d: float, y: float, peak: float, col: Color) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var a := Vector3(-hw, y, -hd)
	var b := Vector3(hw, y, -hd)
	var c := Vector3(hw, y, hd)
	var e := Vector3(-hw, y, hd)
	var r0 := Vector3(0.0, y + peak, -hd)
	var r1 := Vector3(0.0, y + peak, hd)
	mb.quad(e, r1, r0, a, col)
	mb.quad(b, r0, r1, c, col.darkened(0.1))
	var gable := Color("e8e2d8")
	mb.tri(a, r0, b, gable)
	mb.tri(c, r1, e, gable)


static func tower(mb: MeshBuilder, rng: RandomNumberGenerator, night: bool) -> void:
	var palettes := [
		[Color("c8ccd8"), Color("4a6a9a")],
		[Color("e8dcc8"), Color("5a6a7a")],
		[Color("9aa8c0"), Color("2a3a5a")],
		[Color("d8b8a0"), Color("4a4a6a")],
		[Color("b0c8c8"), Color("2a5a6a")],
	]
	var pal: Array = palettes[rng.randi() % palettes.size()]
	var wall: Color = pal[0]
	var glass: Color = pal[1]
	var w := rng.randf_range(12.0, 22.0)
	var d := rng.randf_range(12.0, 22.0)
	var h := rng.randf_range(24.0, 70.0)
	var floor_h := 3.6
	var floors := int(h / floor_h)
	var lit := [Color("ffe08a"), Color("fff4c8"), Color("8ad8ff"), Color("ffb0e0")]
	for f in floors:
		var y0 := float(f) * floor_h
		var y1 := y0 + floor_h
		var band_wall := y0 + floor_h * 0.35
		mb.box(Vector3(0.0, (y0 + band_wall) * 0.5, 0.0), Vector3(w, band_wall - y0, d), wall)
		var g := glass
		if night:
			g = glass.darkened(0.5)
			if rng.randf() < 0.55:
				g = MeshBuilder.emissive(lit[rng.randi() % lit.size()])
		mb.box(Vector3(0.0, (band_wall + y1) * 0.5, 0.0), Vector3(w - 0.2, y1 - band_wall, d - 0.2), g)
	var top := float(floors) * floor_h
	mb.box(Vector3(0.0, top + 0.6, 0.0), Vector3(w + 0.4, 1.2, d + 0.4), wall.darkened(0.15))
	if rng.randf() < 0.5:
		mb.box(Vector3(0.0, top + 3.0, 0.0), Vector3(w * 0.5, 4.0, d * 0.5), wall.darkened(0.05))
		if rng.randf() < 0.6:
			mb.box(Vector3(0.0, top + 9.0, 0.0), Vector3(0.3, 8.0, 0.3), Color("c0c0c0"))
			if night:
				mb.box(Vector3(0.0, top + 13.2, 0.0), Vector3(0.6, 0.6, 0.6), MeshBuilder.emissive(Color("ff3030")))


static func streetlight(mb: MeshBuilder, _rng: RandomNumberGenerator, night: bool) -> void:
	var pole := Color("7a808a")
	mb.box(Vector3(0.0, 4.5, 0.0), Vector3(0.25, 9.0, 0.25), pole)
	# Arm reaching toward the road (+z in local space is toward the road).
	mb.box(Vector3(0.0, 8.9, 1.4), Vector3(0.2, 0.2, 2.8), pole)
	var lamp := Color("fff0b0")
	if night:
		lamp = MeshBuilder.emissive(Color("ffe8a0"))
	mb.box(Vector3(0.0, 8.7, 2.7), Vector3(0.6, 0.25, 1.0), lamp)


static func neon(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var cols := [Color("ff3fa8"), Color("3ff0ff"), Color("f8f040"), Color("7a5aff")]
	var c: Color = cols[rng.randi() % cols.size()]
	var c2: Color = cols[(rng.randi() + 1) % cols.size()]
	mb.box(Vector3(0.0, 3.0, 0.0), Vector3(0.4, 6.0, 0.4), Color("303040"))
	mb.box(Vector3(0.0, 8.0, 0.2), Vector3(10.0, 4.0, 0.3), Color("181822"))
	var word: String = ["CLUB", "NEON", "OPEN", "DINER", "MOTEL", "ARCADE"][rng.randi() % 6]
	var cell := minf(0.5, 9.0 / (6.0 * float(word.length())))
	block_text(mb, word, 8.0 - cell * 2.5, 0.37, cell, MeshBuilder.emissive(c))
	mb.quad(Vector3(-5.0, 6.1, 0.37), Vector3(-5.0, 6.35, 0.37), Vector3(5.0, 6.35, 0.37), Vector3(5.0, 6.1, 0.37), MeshBuilder.emissive(c2))
	mb.quad(Vector3(-5.0, 9.65, 0.37), Vector3(-5.0, 9.9, 0.37), Vector3(5.0, 9.9, 0.37), Vector3(5.0, 9.65, 0.37), MeshBuilder.emissive(c2))


static func windmill(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var white := Color("f0f2f4")
	var h := rng.randf_range(34.0, 44.0)
	mb.cylinder(Vector3.ZERO, 1.3, h, 6, white, white, 0.7)
	mb.box(Vector3(0.0, h + 0.8, 0.6), Vector3(1.6, 1.8, 4.0), white)
	var hub := Vector3(0.0, h + 0.8, -1.6)
	var rot := rng.randf() * TAU
	for i in 3:
		var a := rot + TAU * float(i) / 3.0
		var dir := Vector3(cos(a), sin(a), 0.0)
		var side := Vector3(-sin(a), cos(a), 0.0)
		var tip := hub + dir * 18.0
		mb.tri(hub + side * 0.8, tip, hub - side * 0.6, white)


static func fence(mb: MeshBuilder, _rng: RandomNumberGenerator) -> void:
	var wood := Color("f0ece0")
	mb.box(Vector3(0.0, 0.6, 0.0), Vector3(0.18, 1.2, 0.18), wood)
	mb.box(Vector3(0.0, 0.9, -4.0), Vector3(0.08, 0.16, 8.0), wood)
	mb.box(Vector3(0.0, 0.45, -4.0), Vector3(0.08, 0.16, 8.0), wood)


## Chevron warning sign. `dir` +1 points right, -1 left. Faces +z.
static func chevron_sign(mb: MeshBuilder, dir: float) -> void:
	var y0 := 0.9
	var w := 2.4
	var h := 1.3
	mb.box(Vector3(0.0, y0 * 0.5, 0.0), Vector3(0.12, y0, 0.12), Color("7a7a7a"))
	var z := 0.08
	mb.quad(Vector3(-w * 0.5, y0, z), Vector3(-w * 0.5, y0 + h, z), Vector3(w * 0.5, y0 + h, z), Vector3(w * 0.5, y0, z), Color("1a1a1a"))
	mb.quad(Vector3(w * 0.5, y0, z - 0.04), Vector3(w * 0.5, y0 + h, z - 0.04), Vector3(-w * 0.5, y0 + h, z - 0.04), Vector3(-w * 0.5, y0, z - 0.04), Color("4a4a4a"))
	var yel := Color("f8d020")
	for k in 3:
		var x := (float(k) - 1.0) * 0.75 * dir
		var tip := Vector3(x + 0.25 * dir, y0 + h * 0.5, z + 0.01)
		var t0 := Vector3(x - 0.15 * dir, y0 + h * 0.88, z + 0.01)
		var t1 := Vector3(x + 0.1 * dir, y0 + h * 0.88, z + 0.01)
		var b0 := Vector3(x - 0.15 * dir, y0 + h * 0.12, z + 0.01)
		var b1 := Vector3(x + 0.1 * dir, y0 + h * 0.12, z + 0.01)
		if dir > 0.0:
			mb.quad(t0, t1, tip + Vector3(0.0, 0.0, 0.0), tip - Vector3(0.25, 0.0, 0.0), yel)
			mb.quad(tip - Vector3(0.25, 0.0, 0.0), tip, b1, b0, yel)
		else:
			mb.quad(tip + Vector3(0.25, 0.0, 0.0), tip, t1, t0, yel)
			mb.quad(b0, b1, tip, tip + Vector3(0.25, 0.0, 0.0), yel)


## Start/finish gantry spanning `width` metres, centred on x=0, facing +z.
static func gantry(mb: MeshBuilder, width: float, label: String) -> void:
	var col := Color("e8e8ec")
	var dark := Color("2a2a34")
	var hw := width * 0.5
	var h := 7.5
	mb.box(Vector3(-hw - 0.6, h * 0.5, 0.0), Vector3(1.0, h, 1.0), col)
	mb.box(Vector3(hw + 0.6, h * 0.5, 0.0), Vector3(1.0, h, 1.0), col)
	mb.box(Vector3(0.0, h + 1.0, 0.0), Vector3(width + 2.4, 2.2, 1.2), dark)
	# Checkered band.
	var cells := int(width / 1.0)
	for i in cells:
		var x0 := -hw + float(i) * width / float(cells)
		var x1 := x0 + width / float(cells)
		for r in 2:
			var y0 := h + 0.0 + float(r) * 0.4
			var c := Color("f4f4f4") if (i + r) % 2 == 0 else Color("141414")
			mb.quad(Vector3(x0, y0, 0.61), Vector3(x0, y0 + 0.4, 0.61), Vector3(x1, y0 + 0.4, 0.61), Vector3(x1, y0, 0.61), c)
			mb.quad(Vector3(x1, y0, -0.61), Vector3(x1, y0 + 0.4, -0.61), Vector3(x0, y0 + 0.4, -0.61), Vector3(x0, y0, -0.61), c)
	var cell := minf(0.32, (width - 2.0) / (6.0 * float(label.length())))
	block_text(mb, label, h + 0.95, 0.62, cell, Color("f8d020"))


static func grandstand(mb: MeshBuilder, rng: RandomNumberGenerator, length: float) -> void:
	var steps := 7
	var concrete := Color("c8c4bc")
	var roof := Color("2f5fc8")
	var crowd := [Color("e83a3a"), Color("f2c230"), Color("3a7fe0"), Color("f4f4f4"), Color("3ab86a"), Color("ff8a3a"), Color("8a3ad0")]
	for s in steps:
		var y := float(s) * 0.9
		var z := float(s) * 1.4
		mb.box(Vector3(0.0, y * 0.5 + 0.45, -z), Vector3(length, y + 0.9, 1.4), concrete)
		var n := int(length / 1.1)
		for i in n:
			if rng.randf() < 0.18:
				continue
			var x := -length * 0.5 + (float(i) + 0.5) * length / float(n)
			var c: Color = crowd[rng.randi() % crowd.size()]
			mb.box(Vector3(x, y + 1.25, -z + 0.1), Vector3(0.55, 0.7, 0.4), c)
	var top := float(steps) * 0.9 + 3.5
	var back := float(steps) * 1.4
	mb.box(Vector3(-length * 0.5, top * 0.5, -back), Vector3(0.4, top, 0.4), concrete)
	mb.box(Vector3(length * 0.5, top * 0.5, -back), Vector3(0.4, top, 0.4), concrete)
	mb.hexahedron([
		Vector3(-length * 0.5 - 1.0, top, 1.5), Vector3(length * 0.5 + 1.0, top, 1.5),
		Vector3(length * 0.5 + 1.0, top, -back - 1.0), Vector3(-length * 0.5 - 1.0, top, -back - 1.0),
		Vector3(-length * 0.5 - 1.0, top + 0.4, 1.5), Vector3(length * 0.5 + 1.0, top + 0.4, 1.5),
		Vector3(length * 0.5 + 1.0, top + 1.6, -back - 1.0), Vector3(-length * 0.5 - 1.0, top + 1.6, -back - 1.0),
	], roof, roof.lightened(0.1), false)


static func lighthouse(mb: MeshBuilder, _rng: RandomNumberGenerator) -> void:
	var h := 22.0
	var segs := 6
	for i in segs:
		var y0 := h * float(i) / float(segs)
		var r0 := lerpf(3.0, 2.0, float(i) / float(segs))
		var r1 := lerpf(3.0, 2.0, float(i + 1) / float(segs))
		var c := Color("f4f4f4") if i % 2 == 0 else Color("e0262b")
		mb.cylinder(Vector3(0.0, y0, 0.0), r0, h / float(segs), 8, c, c, r1)
	mb.cylinder(Vector3(0.0, h, 0.0), 2.6, 0.4, 8, Color("2a2a2a"), Color("2a2a2a"))
	mb.cylinder(Vector3(0.0, h + 0.4, 0.0), 1.6, 2.2, 8, MeshBuilder.emissive(Color("fff0a0")), Color("fff0a0"))
	mb.cone(Vector3(0.0, h + 2.6, 0.0), 2.0, 1.8, 8, Color("e0262b"))
	mb.box(Vector3(5.0, 2.0, 0.0), Vector3(7.0, 4.0, 6.0), Color("f4f0e8"))
	gable_roof(mb, 7.6, 6.6, 4.0, 2.0, Color("e0262b"))


## Overhead fork sign across a road `width` metres wide (centred on x=0,
## facing +z), naming the stage down each branch.
static func fork_sign(mb: MeshBuilder, width: float, left: String, right: String) -> void:
	var hw := width * 0.5
	var post := Color("8a8f96")
	var h := 7.2
	mb.box(Vector3(-hw - 0.8, h * 0.5, 0.0), Vector3(0.5, h, 0.5), post)
	mb.box(Vector3(hw + 0.8, h * 0.5, 0.0), Vector3(0.5, h, 0.5), post)
	mb.box(Vector3(0.0, h - 0.2, 0.0), Vector3(width + 2.2, 0.35, 0.35), post)
	var green := Color("1f7a3c")
	var white := Color("f4f4f0")
	var pw := hw - 0.6
	for side in [-1.0, 1.0]:
		var cx: float = side * (pw * 0.5 + 0.3)
		mb.box(Vector3(cx, h + 1.6, 0.0), Vector3(pw, 3.6, 0.2), green)
		var label: String = ("< " + left) if side < 0.0 else (right + " >")
		label = label.to_upper()
		var cell := minf(0.42, (pw - 1.0) / (6.0 * float(label.length())))
		var base := mb.xform
		mb.xform = base * Transform3D(Basis.IDENTITY, Vector3(cx, 0.0, 0.0))
		block_text(mb, label, h + 1.6 - cell * 2.5, 0.12, cell, white)
		mb.xform = base
		mb.box(Vector3(cx, h + 3.25, 0.11), Vector3(pw - 0.3, 0.08, 0.02), white)
		mb.box(Vector3(cx, h - 0.05, 0.11), Vector3(pw - 0.3, 0.08, 0.02), white)
