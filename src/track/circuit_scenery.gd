class_name CircuitScenery
extends RefCounted
## The signed distance selects both the station in metres and the verge.
## Sites face the approach, clearing room for the full silhouette.
const SITES := {
	"Palm Bay": 380, "Red Rock": -820, "Alpine Ring": 3082, "Neon City": -2614,
	"Sakura Pass": -1288, "Tidekeep": -1078, "Lantern Vale": 2014, "Redwood Rush": -1942,
	"Solar Salt": 3358, "Moon Reef": -2050, "Frostfjord": -1168, "Cinder Gate": 2134,
	"Ares Port": -608, "Cirrus": 3550, "Sporelight": 802, "Apogee": 970,
}


static func populate(mb: MeshBuilder, id: String, kind: String, rng: RandomNumberGenerator) -> void:
	if id in TrackLibrary.CUPS[1].tracks:
		WayfarerScenery.build(mb, kind, rng)
	elif id in TrackLibrary.CUPS[2].tracks:
		MirageScenery.build(mb, kind, rng)
	elif id in TrackLibrary.CUPS[3].tracks:
		BeyondScenery.build(mb, kind, rng)
	else:
		_grand_tour(mb, id)


static func monument(builder: TrackBuilder) -> Transform3D:
	var path := builder.path
	var site := float(SITES[path.course])
	var s := absf(site)
	var side := signf(site)
	var xf := path.flat_frame_at(s, side * 60)
	var ring := path.sample_index_at(s) / TrackBuilder.RING_STRIDE
	xf.origin.y = builder.terrain_height(ring, side * 60) - 0.5
	var to_eye := (path.point_at(s - 105, 0) - xf.origin)
	to_eye.y = 0
	xf.basis = Basis.looking_at(-to_eye, Vector3.UP)
	return xf


## Original destinations also get a focal point. A marina wheel, eroded
## sandstone window, mountainside observatory and electric diamond.
static func _grand_tour(mb: MeshBuilder, id: String) -> void:
	var base := mb.xform
	var cream := Color("fff4d7")
	var red := Color("ff3949")
	var gold := MeshBuilder.emissive(Color("ffdc5c"))
	match id:
		"palm_bay":
			for side: int in [-1, 1]:
				mb.xform = base * Transform3D(Basis(Vector3.BACK, side * 0.36), Vector3(0, 32, -3))
				mb.box(Vector3(0, -19, 0), Vector3(2.4, 41, 3), cream)
			for i in 20:
				var angle := i * TAU / 20
				var spin := Basis(Vector3.BACK, angle)
				mb.xform = base * Transform3D(spin, Vector3.UP * 32)
				mb.box(Vector3(0, 12, 0), Vector3(0.4, 24, 0.6), red)
				mb.box(Vector3(0, 24, 0), Vector3(7.8, 1.3, 1.4), cream)
				var cabin := Vector3.UP * 32 + spin * Vector3.UP * 24 + Vector3.BACK * 1.7
				mb.xform = base.translated_local(cabin)
				var col: Color = [red, Color("24d8f3"), gold, Color("ff829e")][i % 4]
				mb.box(Vector3.DOWN, Vector3(3.7, 2.2, 3), col, cream, false)
				mb.box(Vector3.UP * 0.68, Vector3(3.4, 1.28, 2.8), Color("163766"))
				mb.box(Vector3.UP * 1.4, Vector3(3.9, 0.44, 3.1), col)
		"red_rock":
			for i in 17:
				var angle := PI * i / 16.0
				var x := cos(angle) * 23.0
				var y := 24.0 + sin(angle) * 29.0
				var floor_y := -12.0 if i < 2 or i > 14 else y - 4.0
				var r := 6.5 + cos(i * 4.0)
				mb.cylinder(Vector3(x, floor_y, 0), r + 0.8, y - floor_y, 7, Color("b7472a"), red, r)
				mb.cylinder(Vector3(x, y, 0), r, 2.7, 7, Color("f89d53"), cream, r + 0.6)
				mb.cylinder(Vector3(x, y + 2.7, 0), r + 0.8, r, 7, Color("cd5c32"), Color("ffb869"), r * 0.76)
		"alpine_ring":
			mb.cylinder(Vector3.DOWN * 19, 25, 48, 10, Color("59769b"), cream, 16)
			mb.cylinder(Vector3.UP * 29, 17, 5, 16, Color("244664"), cream)
			for j in 6:
				mb.cylinder(Vector3.UP * (34 + j * 2.7), sqrt(289 - pow(2.7 * j, 2)), 2.7, 16,
					cream, cream, sqrt(289 - pow(2.7 * (j+1), 2)))
			mb.xform = base * Transform3D(Basis(Vector3.RIGHT, 0.83), Vector3(0, 41, 0))
			mb.cylinder(Vector3.ZERO, 4.8, 24, 12, Color("5575bd"), cream, 6)
			mb.cylinder(Vector3.UP * 24, 6.8, 4, 12, red, Color("193060"))
			mb.disc(Vector3.UP * 28.1, 4.5, 12, MeshBuilder.emissive(Color("61dfef")))
		"neon_city":
			for i in 5:
				var h := 67 - absf(i - 2) * 13
				mb.box(Vector3((i-2)*8, h/2-6, -7), Vector3(8, h+12, 16), Color("333058"))
				for k in int(h / 4):
					mb.box(Vector3((i-2)*8, k*4, 1.2), Vector3(6, 0.7, 0.6), gold)
			for j in 4:
				var color := MeshBuilder.emissive(Color("f6359b") if j % 2 else Color("22edff"))
				for i in 4:
					var radius := 21 - j * 5
					mb.xform = base * Transform3D(Basis(Vector3.BACK, i * PI/2 + PI/4), Vector3(0, 65, 5))
					mb.box(Vector3(0, radius, 0), Vector3(radius * 2 + 1, 1.8, 2), color, color, false)
	mb.xform = base
