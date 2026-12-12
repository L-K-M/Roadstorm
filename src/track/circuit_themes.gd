class_name CircuitThemes
extends RefCounted
## The four colours of the sky run from zenith to horizon and distant ridge.
## Ground ramps run from verge through hills to the edge of the world.
const PALETTES := {
	"sakura_pass": ["Blossom heights", "50509e 9596ea ffe3d3 a67ca3", "ffaca9 77b25e 427861 556687", "dd2853"],
	"tidekeep": ["Tidal citadel", "283979 5173b4 ffc798 92638b", "e8c98d 8aae62 60764e 435565", "c21b48"],
	"lantern_vale": ["Chimney country", "462269 c0476c ffb761 ab4770", "ffbd71 ec905f ce6255 9c495c", "96294a"],
	"redwood_rush": ["Cloud forest", "195578 55a7b4 d8ffe8 629697", "ce9d55 569443 20654d 1e4841", "ffad1b"],
	"solar_salt": ["Mirror lake", "0d4d9e 009dd0 affff5 49aac4", "c8f2f9 fce9e6 cfc3da 748db6", "ff621d"],
	"moon_reef": ["Sunken gardens", "12a0a9 065894 112058 15104a", "327f94 17678b 213675 151947", "00ffe5"],
	"frostfjord": ["Midnight ice", "0b1046 2257a4 64cee6 454693", "e0ffff 9acaf0 767ed6 374e89", "ff465a"],
	"cinder_gate": ["Basalt inferno", "260c3e 90213d ff6722 8a2737", "a94221 67313e 332338 20182d", "ff690e"],
	"ares_port": ["Martian outpost", "5c4054 c4694b ffc782 b8583c", "f99058 c9603d a63b2c 853038", "11dfed"],
	"cirrus": ["Floating capital", "154fc0 68caff fff8df 96cfee", "ffdd97 f7efdb 9dbde4 b5deff", "137fc3"],
	"sporelight": ["Mycelium grove", "100828 541a80 ff7ba2 5d246e", "996ad3 235f73 273966 241742", "e53fdb"],
	"apogee": ["Orbital shipyard", "010217 080d31 281b52 1d1647", "42527b 282e57 171438 040821", "3be2fd"],
}
const SEAS := {
	"tidekeep": ["1a6486", "246e92"], "solar_salt": ["44d3dc", "62e5ed"],
	"frostfjord": ["0b457a", "123d74"], "cinder_gate": ["ff4709", "ff8220"],
	"cirrus": ["c0dfff", "d3ebff"], "apogee": ["03051a", "01031a"],
}


# Light emitted by the liquid in off-world river crossings.
const CASCADES := {
	"cinder_gate": Color("ff5b13"), "ares_port": Color("27e0d3"), "moon_reef": Color("3883ec"),
	"sporelight": Color("b353fa"), "apogee": Color("5364e3"), "cirrus": Color("74c6fb"),
}


static func apply(t: Dictionary, id: String) -> Dictionary:
	var palette: Array = PALETTES[id]
	var sky := String(palette[1]).split(" ")
	var land := String(palette[2]).split(" ")
	var accent := Color(palette[3])
	t.name = palette[0]
	t.circuit = id
	if CASCADES.has(id):
		t.cascade = MeshBuilder.emissive(CASCADES[id])
	t.sky.merge({"zenith": Color(sky[0]), "upper": Color(sky[1]), "horizon": Color(sky[2]),
		"far": Color(sky[3]), "near": Color(land[3]), "seed": float(hash(id) % 73),
		"clouds": Color(sky[2]).lightened(0.3), "below": Color(land[3])}, true)
	t.colors.merge({"shoulder": Color(land[0]), "shoulder_alt": Color(land[0]).darkened(0.09),
		"grass": Color(land[1]), "grass_alt": Color(land[1]).darkened(0.06),
		"grass2": Color(land[2]), "hill": Color(land[2]), "far": Color(land[3]),
		"rock": Color(land[2]), "dirt": Color(land[0]).darkened(0.22)}, true)
	t.road.kerb_a = accent
	t.bridge.rail = accent
	t.wall.a = accent
	t.wall.b = Color(land[3]).lightened(0.25)
	t.tunnel.lamp = accent.lightened(0.5)
	t.tunnel.portal = Color(land[2])
	t.light.sun_dir = Vector3(0.36, 0.33, -0.84)
	t.light.sun = Color(sky[2]).lightened(0.38)
	t.light.sun_strength = 0.77
	t.light.sky_ambient = Color(sky[1]).lightened(0.57)
	t.light.ground_ambient = Color(land[2]).lightened(0.24)
	t.night = id in ["moon_reef", "frostfjord", "cinder_gate", "sporelight", "apogee"]
	if t.night:
		t.sky.cloud_amount = 0.08
		t.sky.stars = 1.0
		t.light.sky_ambient = Color(sky[1]).lightened(0.28)
		t.light.sun_strength = 0.62
		t.light.ground_ambient = Color(land[2])
		t.wall.type = "concrete"
		t.wall.b = MeshBuilder.emissive(accent)
		t.road.asphalt = Color("424057")
		t.road.asphalt_alt = Color("3d3b51")
	if SEAS.has(id):
		var sea: Array = SEAS[id]
		t.sea = {"color": Color(sea[0]), "alt": Color(sea[1]), "level": 0.0, "foam": Color.WHITE}
		if id in ["apogee", "cinder_gate", "cirrus"]:
			t.sea.color = MeshBuilder.emissive(t.sea.color)
			t.sea.alt = MeshBuilder.emissive(t.sea.alt)
		var drop := [[0, 0, 0, 0, "shoulder", 0], [3, -0.2, 0, 0, "grass", 0],
			[12, -1, 0, 0.1, "grass2", 0.6], [28, -5, -4, 1, "rock", 0], [72, -9, -9, 1, "rock", 0]]
		if id in ["tidekeep", "frostfjord"]:
			t.right = drop
		else:
			t.left = drop
	t.props = [
		_rule(id + "_a", 33, 8, 21, 1.45, 2.2),
		_rule(id + "_b", 62, 22, 56, 1.6, 2.5),
		_rule(id + "_a", 91, 60, 119, 2.6, 4.4),
	]
	match id:
		"sakura_pass":
			t.sky.far_height = 0.23
			t.sky.snow_line = 0.64
			t.props = [_rule("sakura_pass_a", 11, 6, 20, 1.48, 1.96, 0, 0.6),
				_rule("sakura_pass_b", 94, 11, 20, 0.9, 1.2, 0, 0.55),
				_rule("pine", 32, 46, 94, 1.25, 1.8, 0, 0.57),
				_rule("sakura_pass_a", 19, 24, 56, 2.3, 3.2, 0.08, 0.54),
				_rule("tower", 28, 28, 91, 1.25, 2.4, 0.56),
				_rule("apartment_block", 50, 12, 26, 0.85, 1.2, 0.62),
				_rule("streetlight", 34, 2, 3, 1, 1, 0.63)]
		"tidekeep":
			t.props.append(_rule("sailboat", 150, 124, 283, 1, 2))
		"lantern_vale":
			t.sky.sun_disc = Color("ffeb97")
			t.sky.sun_glow = 0.7
			t.props[0].scale = [1.0, 1.64]
			t.props[1].scale = [0.76, 1.4]
			t.props[1].spacing = 146
		"redwood_rush":
			t.props[0].spacing = 24
			t.props[1].spacing = 20
			t.props[1].lat = [7, 22]
			t.props[1].scale = [1.4, 2.4]
			t.props[2].kind = "redwood_rush_b"
			t.props.append(_rule("pine", 22, 32, 120, 1.2, 3.1))
		"solar_salt":
			t.props[0].spacing = 19
			t.props[0].scale = [2.15, 3.16]
			t.props[1].scale = [3.2, 4.6]
			t.sky.far_height = 0.033
			t.sky.near_height = 0.015
			t.sky.cloud_amount = 0.1
		"moon_reef":
			t.sky.merge({"stars": 0, "cloud_amount": 0, "sun_glow": 0}, true)
			t.light.sun_dir = Vector3(0.2, 1.0, -0.1)
			t.light.fog_far = 580
			t.light.fog_near = 68
			t.props[0].spacing = 17
			t.props[0].scale = [2.2, 3.6]
			t.props[1].scale = [2.6, 4.2]
			t.props[1].spacing = 27
		"frostfjord":
			t.sky.far_height = 0.21
			t.sky.snow_line = 0.4
			t.props.append(_rule("snow_pine", 26, 10, 40, 0.9, 1.45))
		"cinder_gate":
			t.sky.far_height = 0.19
			t.sky.sun_disc = Color("ffa62b")
			t.sky.stars = 0
		"ares_port":
			t.sky.sun_disc = Color("abebff")
			t.sky.cloud_amount = 0
			t.props.append(_rule("rock", 17, 3, 23, 0.6, 2.3))
		"cirrus", "apogee":
			t.sky.far_height = 0
			t.sky.near_height = 0
			t.sky.cloud_amount = 1.0 if id == "cirrus" else 0.0
			t.sky.below = t.sky.horizon
			if id == "cirrus":
				t.props[0] = _rule("cirrus_a", 112, 38, 112, 2.4, 4.8)
				t.props[1] = _rule("cirrus_b", 72, 10, 35, 1.6, 2.4)
				t.props[2] = _rule("cirrus_a", 165, 130, 225, 3.2, 6.5)
			else:
				t.sky.sun_glow = 0.12
				t.light.sky_ambient = Color("b1b8ee")
		"sporelight":
			t.props[0].spacing = 22
			t.props[0].scale = [1.4, 2.85]
			t.props[1].spacing = 19
			t.props[1].lat = [6, 16]
	return t


static func _rule(kind: String, spacing: float, near: float, far: float, low: float,
		high: float, start := 0.0, end := 1.0) -> Dictionary:
	return {"kind": kind, "side": 0, "spacing": spacing, "lat": [near, far], "scale": [low, high],
		"chance": 0.9, "start": start, "end": end}
