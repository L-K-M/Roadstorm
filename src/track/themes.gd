class_name Themes
extends RefCounted
## Palettes, sky, terrain profiles and scenery rules for each kind of scenery.
##
## Terrain profile points: [lateral_beyond_wall, rel_height, abs_height,
## blend, colour_key, noise_amplitude]. Height is
## lerp(road_edge_y + rel_height, base_level + abs_height, blend), so the far
## points settle onto the ground plane whatever the road's elevation.
##
## Scenery rules: kind, side (-1 left, 1 right, 0 both), spacing (m), lateral
## range beyond the wall, scale range, chance per slot.


static func get_theme(id: String) -> Dictionary:
	match id:
		"coast":
			return _coast()
		"sunset":
			return _sunset()
		"canyon":
			return _canyon()
		"alpine":
			return _alpine()
		"metro":
			return _metro()
		"night":
			return _night()
		"farmland":
			return _farmland()
		"autumn":
			return _autumn()
	if CircuitThemes.PALETTES.has(id):
		var t := _base()
		var hill := 64.0 if id in ["sakura_pass", "lantern_vale", "redwood_rush", "sporelight"] else 18.0
		var bands := ["shoulder", "grass", "grass2", "hill", "far"]
		t.left = _hills_profile(hill, bands)
		t.right = _hills_profile(hill * 0.75, bands)
		if id == "solar_salt" or id == "apogee":
			t.right = _flat_profile(["shoulder", "grass", "hill", "far"])
		return CircuitThemes.apply(t, id)
	push_error("Themes: unknown theme %s" % id)
	return _coast()


static func ids() -> PackedStringArray:
	return PackedStringArray(["coast", "sunset", "canyon", "alpine", "metro", "night", "farmland", "autumn"]) + PackedStringArray(CircuitThemes.PALETTES.keys())


static func _base() -> Dictionary:
	return {
		"name": "",
		"sky": {
			"zenith": Color("1d4fbf"), "upper": Color("4f8ee8"), "horizon": Color("bcd7f2"),
			"below": Color("8fa3ad"), "sun_disc": Color("fff6d8"), "sun_glow": 0.35,
			"far": Color("8a9cc8"), "near": Color("4f7d6a"), "far_height": 0.09,
			"near_height": 0.045, "snow_line": 2.0, "snow": Color("f4f7ff"),
			"clouds": Color("ffffff"), "cloud_amount": 0.55, "stars": 0.0, "bands": 10.0,
			"seed": 1.0,
		},
		"light": {
			"sun_dir": Vector3(0.45, 0.78, 0.42), "sun": Color("fff2dc"), "sun_strength": 0.5,
			"sky_ambient": Color("d0dcf0"), "ground_ambient": Color("a89a8a"),
			"ambient_strength": 0.62, "fog_near": 280.0, "fog_far": 1500.0,
		},
		"road": {
			"asphalt": Color("5b5d66"), "asphalt_alt": Color("55575f"), "line": Color("f2f2ea"),
			"kerb_a": Color("d8262b"), "kerb_b": Color("f4f1ea"), "edge_dark": Color("3d3e44"),
		},
		"colors": {
			"shoulder": Color("c9b98c"), "shoulder_alt": Color("bba97a"),
			"grass": Color("5fae3c"), "grass_alt": Color("57a336"), "grass2": Color("4d9a34"),
			"hill": Color("3f8a3a"), "far": Color("4a8c3f"), "sand": Color("e8d49a"),
			"rock": Color("9a8a78"), "cliff": Color("8a7a68"), "seabed": Color("c8b98a"),
			"snow": Color("eef2f8"), "dirt": Color("a8805a"), "field_a": Color("d9c35a"),
			"field_b": Color("7fb84a"), "concrete": Color("b9b6ae"), "plaza": Color("8f8c88"),
		},
		"sea": null,
		"wall": {"type": "rail", "a": Color("d9dde2"), "b": Color("8d939b"), "post": Color("6f757d")},
		"left": [],
		"right": [],
		"props": [],
		"bridge": {"deck": Color("b8b2a6"), "pillar": Color("9d978c"), "rail": Color("e6e2da")},
		"tunnel": {"wall": Color("7a7268"), "wall_alt": Color("6c645b"), "ceiling": Color("4f4a44"), "lamp": Color("ffd37a"), "portal": Color("a39a8c")},
	}


static func _hills_profile(height: float, colors: Array) -> Array:
	return [
		[0.0, 0.0, 0.0, 0.0, colors[0], 0.0],
		[3.0, 0.1, 0.0, 0.0, colors[1], 0.0],
		[22.0, 1.0, 0.0, 0.15, colors[1], 0.8],
		[70.0, height * 0.35, height * 0.3, 0.5, colors[2], height * 0.25],
		[180.0, height, height * 0.8, 0.75, colors[3], height * 0.5],
		[420.0, height * 0.4, height * 0.3, 0.95, colors[4], height * 0.3],
		[900.0, 0.0, 0.0, 1.0, colors[4], 0.0],
	]


static func _flat_profile(colors: Array) -> Array:
	return [
		[0.0, 0.0, 0.0, 0.0, colors[0], 0.0],
		[3.0, 0.05, 0.0, 0.0, colors[1], 0.0],
		[40.0, 0.3, 0.0, 0.4, colors[1], 0.5],
		[160.0, 2.0, 1.0, 0.85, colors[2], 2.5],
		[600.0, 0.0, 0.0, 1.0, colors[3], 0.0],
	]


static func _coast() -> Dictionary:
	var t := _base()
	t.name = "Sunny Coast"
	t.sea = {"color": Color("1f8fd6"), "alt": Color("2a9ce0"), "level": 0.0, "foam": Color("e8f6ff")}
	t.sky.horizon = Color("c2e0f7")
	t.sky.far = Color("7f9fc8")
	t.sky.near = Color("6a9a6e")
	# Sea side: sand that slides under the water.
	t.left = [
		[0.0, 0.0, 0.0, 0.0, "shoulder", 0.0],
		[3.0, -0.2, 0.0, 0.0, "sand", 0.0],
		[18.0, -1.2, 0.8, 0.45, "sand", 0.3],
		[45.0, -3.0, -1.5, 0.85, "sand", 0.5],
		[110.0, -6.0, -5.0, 1.0, "seabed", 0.0],
	]
	t.right = _hills_profile(38.0, ["shoulder", "grass", "grass2", "hill", "far"])
	t.props = [
		{"kind": "palm", "side": -1, "spacing": 26.0, "lat": [4.0, 14.0], "scale": [0.9, 1.3], "chance": 0.8},
		{"kind": "palm", "side": 1, "spacing": 30.0, "lat": [5.0, 20.0], "scale": [0.9, 1.3], "chance": 0.6},
		{"kind": "bush", "side": 1, "spacing": 16.0, "lat": [8.0, 50.0], "scale": [0.8, 1.6], "chance": 0.7},
		{"kind": "villa", "side": 1, "spacing": 140.0, "lat": [26.0, 70.0], "scale": [0.9, 1.3], "chance": 0.55},
		{"kind": "umbrella", "side": -1, "spacing": 22.0, "lat": [10.0, 22.0], "scale": [1.0, 1.0], "chance": 0.35},
		{"kind": "billboard", "side": 1, "spacing": 260.0, "lat": [3.0, 6.0], "scale": [1.0, 1.0], "chance": 0.6},
		{"kind": "sailboat", "side": -1, "spacing": 120.0, "lat": [140.0, 400.0], "scale": [1.0, 1.6], "chance": 0.6},
		{"kind": "palm_cluster", "side": -1, "spacing": 110.0, "lat": [6.0, 16.0], "scale": [0.9, 1.2], "chance": 0.5},
		{"kind": "beach_hut", "side": -1, "spacing": 170.0, "lat": [9.0, 20.0], "scale": [0.9, 1.1], "chance": 0.5},
		{"kind": "lifeguard_tower", "side": -1, "spacing": 380.0, "lat": [12.0, 22.0], "scale": [1.0, 1.0], "chance": 0.6},
		{"kind": "hotel", "side": 1, "spacing": 300.0, "lat": [45.0, 100.0], "scale": [0.9, 1.3], "chance": 0.5},
		{"kind": "gas_station", "side": 1, "spacing": 1100.0, "lat": [16.0, 24.0], "scale": [1.0, 1.0], "chance": 0.5},
		{"kind": "ferris_wheel", "side": 1, "spacing": 1600.0, "lat": [70.0, 130.0], "scale": [1.0, 1.0], "chance": 0.5},
	]
	return t


static func _sunset() -> Dictionary:
	var t := _coast()
	t.name = "Sunset Boulevard"
	t.sky.zenith = Color("2a1f6b")
	t.sky.upper = Color("b8417c")
	t.sky.horizon = Color("ffb36b")
	t.sky.below = Color("8a5a5a")
	t.sky.sun_disc = Color("ffe27a")
	t.sky.sun_glow = 0.8
	t.sky.far = Color("7a4a8a")
	t.sky.near = Color("4a2f5f")
	t.sky.clouds = Color("ff8a7a")
	t.sky.cloud_amount = 0.65
	t.light.sun_dir = Vector3(-0.75, 0.22, -0.6)
	t.light.sun = Color("ffb070")
	t.light.sun_strength = 0.9
	t.light.sky_ambient = Color("b48ab8")
	t.light.ground_ambient = Color("6a4a50")
	t.light.ambient_strength = 0.5
	t.sea = {"color": Color("4b4fa0"), "alt": Color("6a5ab0"), "level": 0.0, "foam": Color("ffc8a0")}
	t.colors.grass = Color("6f9a3c")
	t.colors.grass_alt = Color("678f36")
	t.colors.hill = Color("4f7a40")
	t.colors.far = Color("5a6a45")
	t.colors.sand = Color("f0c48a")
	t.colors.shoulder = Color("d8a878")
	t.colors.shoulder_alt = Color("c89868")
	return t


static func _canyon() -> Dictionary:
	var t := _base()
	t.name = "Red Canyon"
	t.sky.zenith = Color("2f6fd0")
	t.sky.upper = Color("6aa6ea")
	t.sky.horizon = Color("f3d8b0")
	t.sky.far = Color("c97a52")
	t.sky.near = Color("a85a3a")
	t.sky.far_height = 0.12
	t.sky.near_height = 0.07
	t.sky.cloud_amount = 0.25
	t.sky.seed = 3.0
	t.light.sun_dir = Vector3(0.6, 0.6, -0.5)
	t.light.sun = Color("ffe0b0")
	t.light.sky_ambient = Color("c0b0d0")
	t.light.ground_ambient = Color("9a5a3a")
	t.colors.shoulder = Color("d9a46a")
	t.colors.shoulder_alt = Color("cc955c")
	t.colors.sand = Color("e2a868")
	t.colors.grass = Color("d39a5c")
	t.colors.grass_alt = Color("c98f52")
	t.colors.grass2 = Color("c67a48")
	t.colors.hill = Color("b5603a")
	t.colors.far = Color("c88a58")
	t.colors.rock = Color("b8583a")
	t.colors.cliff = Color("a04a30")
	t.wall = {"type": "concrete", "a": Color("e8e0d0"), "b": Color("d24a30"), "post": Color("6f757d")}
	var mesa := [
		[0.0, 0.0, 0.0, 0.0, "shoulder", 0.0],
		[3.0, 0.1, 0.0, 0.0, "sand", 0.0],
		[14.0, 0.6, 0.0, 0.0, "sand", 0.4],
		[22.0, 14.0, 0.0, 0.0, "rock", 4.0],
		[60.0, 26.0, 30.0, 0.4, "cliff", 10.0],
		[200.0, 10.0, 20.0, 0.8, "far", 8.0],
		[800.0, 0.0, 0.0, 1.0, "far", 0.0],
	]
	t.left = mesa
	t.right = _flat_profile(["shoulder", "sand", "grass2", "far"])
	t.props = [
		{"kind": "cactus", "side": 0, "spacing": 18.0, "lat": [5.0, 40.0], "scale": [0.8, 1.5], "chance": 0.6},
		{"kind": "rock", "side": 0, "spacing": 30.0, "lat": [6.0, 60.0], "scale": [0.8, 2.6], "chance": 0.6},
		{"kind": "mesa", "side": 1, "spacing": 180.0, "lat": [120.0, 300.0], "scale": [0.8, 1.6], "chance": 0.7},
		{"kind": "billboard", "side": 0, "spacing": 300.0, "lat": [3.0, 6.0], "scale": [1.0, 1.0], "chance": 0.5},
		{"kind": "rock_arch", "side": 0, "spacing": 800.0, "lat": [70.0, 170.0], "scale": [0.9, 1.3], "chance": 0.5},
		{"kind": "water_tower", "side": 0, "spacing": 700.0, "lat": [30.0, 70.0], "scale": [1.0, 1.0], "chance": 0.4},
		{"kind": "gas_station", "side": 0, "spacing": 1200.0, "lat": [16.0, 24.0], "scale": [1.0, 1.0], "chance": 0.5},
		{"kind": "radio_tower", "side": 0, "spacing": 1400.0, "lat": [110.0, 260.0], "scale": [1.0, 1.0], "chance": 0.5},
	]
	return t


static func _alpine() -> Dictionary:
	var t := _base()
	t.name = "Alpine Pass"
	t.sky.zenith = Color("1745a8")
	t.sky.upper = Color("3f7fe0")
	t.sky.horizon = Color("d6e6f6")
	t.sky.far = Color("8ea4cc")
	t.sky.near = Color("3f6a58")
	t.sky.far_height = 0.17
	t.sky.near_height = 0.06
	t.sky.snow_line = 0.62
	t.sky.seed = 7.0
	t.light.sun_dir = Vector3(-0.3, 0.75, 0.6)
	t.light.sky_ambient = Color("b8c8e8")
	t.light.ground_ambient = Color("50604a")
	t.colors.shoulder = Color("9a968c")
	t.colors.shoulder_alt = Color("8c887e")
	t.colors.grass = Color("4f9c3e")
	t.colors.grass_alt = Color("489237")
	t.colors.grass2 = Color("3f8a38")
	t.colors.hill = Color("2f7438")
	t.colors.far = Color("3a7a40")
	t.colors.rock = Color("8a8a8e")
	t.wall = {"type": "rail", "a": Color("e2e6ea"), "b": Color("9aa2aa"), "post": Color("6a5a48")}
	t.left = _hills_profile(60.0, ["shoulder", "grass", "grass2", "hill", "far"])
	t.right = [
		[0.0, 0.0, 0.0, 0.0, "shoulder", 0.0],
		[3.0, 0.2, 0.0, 0.0, "grass", 0.0],
		[16.0, 6.0, 0.0, 0.0, "rock", 2.0],
		[50.0, 30.0, 50.0, 0.3, "hill", 10.0],
		[160.0, 80.0, 90.0, 0.6, "rock", 25.0],
		[340.0, 120.0, 120.0, 0.8, "snow", 30.0],
		[900.0, 0.0, 0.0, 1.0, "far", 0.0],
	]
	t.props = [
		{"kind": "pine", "side": 0, "spacing": 9.0, "lat": [4.0, 70.0], "scale": [0.8, 1.7], "chance": 0.75},
		{"kind": "rock", "side": 0, "spacing": 40.0, "lat": [5.0, 40.0], "scale": [0.6, 1.6], "chance": 0.4},
		{"kind": "chalet", "side": -1, "spacing": 220.0, "lat": [20.0, 60.0], "scale": [1.0, 1.2], "chance": 0.5},
		{"kind": "snow_pine", "side": 0, "spacing": 16.0, "lat": [25.0, 90.0], "scale": [0.9, 1.6], "chance": 0.55},
		{"kind": "church", "side": 0, "spacing": 900.0, "lat": [35.0, 80.0], "scale": [1.0, 1.0], "chance": 0.5},
		{"kind": "cable_pylon", "side": 1, "spacing": 260.0, "lat": [70.0, 150.0], "scale": [1.0, 1.2], "chance": 0.5},
	]
	return t


static func _metro() -> Dictionary:
	var t := _base()
	t.name = "Metro Dusk"
	t.sky.zenith = Color("1b1f5a")
	t.sky.upper = Color("5a3d8f")
	t.sky.horizon = Color("f29a6a")
	t.sky.below = Color("4a3a48")
	t.sky.sun_disc = Color("ffd08a")
	t.sky.sun_glow = 0.6
	t.sky.far = Color("6a4f7f")
	t.sky.near = Color("3f3155")
	t.sky.far_height = 0.06
	t.sky.near_height = 0.035
	t.sky.clouds = Color("f08a8a")
	t.sky.cloud_amount = 0.4
	t.light.sun_dir = Vector3(0.7, 0.25, -0.65)
	t.light.sun = Color("ffb888")
	t.light.sun_strength = 0.75
	t.light.sky_ambient = Color("8a7ab8")
	t.light.ground_ambient = Color("4a3a40")
	t.light.ambient_strength = 0.55
	t.light.fog_far = 1300.0
	t.colors.shoulder = Color("8d8a8a")
	t.colors.shoulder_alt = Color("817e7e")
	t.colors.grass = Color("7a7672")
	t.colors.grass_alt = Color("716d69")
	t.colors.grass2 = Color("6a6662")
	t.colors.hill = Color("5f5a58")
	t.colors.far = Color("5a5652")
	t.wall = {"type": "concrete", "a": Color("d8d4cc"), "b": Color("f2c230"), "post": Color("6f757d")}
	t.left = _flat_profile(["shoulder", "concrete", "plaza", "far"])
	t.right = _flat_profile(["shoulder", "concrete", "plaza", "far"])
	t.props = [
		{"kind": "tower", "side": 0, "spacing": 34.0, "lat": [14.0, 90.0], "scale": [0.8, 2.2], "chance": 0.85},
		{"kind": "streetlight", "side": 0, "spacing": 40.0, "lat": [1.0, 1.5], "scale": [1.0, 1.0], "chance": 1.0},
		{"kind": "billboard", "side": 0, "spacing": 200.0, "lat": [3.0, 6.0], "scale": [1.0, 1.0], "chance": 0.7},
		{"kind": "tower", "side": 0, "spacing": 60.0, "lat": [120.0, 380.0], "scale": [1.4, 3.2], "chance": 0.8},
		{"kind": "apartment_block", "side": 0, "spacing": 80.0, "lat": [22.0, 80.0], "scale": [0.9, 1.3], "chance": 0.55},
		{"kind": "radio_tower", "side": 0, "spacing": 1500.0, "lat": [150.0, 300.0], "scale": [1.0, 1.0], "chance": 0.5},
	]
	return t


static func _night() -> Dictionary:
	var t := _metro()
	t.name = "Neon Night"
	t.sky.zenith = Color("05041a")
	t.sky.upper = Color("140f3a")
	t.sky.horizon = Color("3a1f5a")
	t.sky.below = Color("10101a")
	t.sky.sun_disc = Color("e8ecff")
	t.sky.sun_glow = 0.1
	t.sky.far = Color("1a1838")
	t.sky.near = Color("0f0f24")
	t.sky.cloud_amount = 0.0
	t.sky.stars = 1.0
	t.sky.bands = 14.0
	t.light.sun_dir = Vector3(0.2, 0.9, 0.3)
	t.light.sun = Color("7a88c8")
	t.light.sun_strength = 0.35
	t.light.sky_ambient = Color("4a3a8a")
	t.light.ground_ambient = Color("1a1428")
	t.light.ambient_strength = 0.6
	t.light.fog_near = 200.0
	t.light.fog_far = 1100.0
	t.road.asphalt = Color("3a3a48")
	t.road.asphalt_alt = Color("363644")
	t.wall = {"type": "concrete", "a": Color("5a5a6a"), "b": Color("ff3fa8"), "post": Color("6f757d")}
	t.props.push_back({"kind": "neon", "side": 0, "spacing": 70.0, "lat": [6.0, 20.0], "scale": [1.0, 1.4], "chance": 0.6})
	t["night"] = true
	return t


static func _farmland() -> Dictionary:
	var t := _base()
	t.name = "Green Valley"
	t.sky.far = Color("8aa0c0")
	t.sky.near = Color("5c8f52")
	t.sky.seed = 5.0
	t.colors.grass = Color("78bd45")
	t.colors.grass_alt = Color("6fb13f")
	t.left = _hills_profile(30.0, ["shoulder", "grass", "field_a", "hill", "far"])
	t.right = _hills_profile(24.0, ["shoulder", "grass", "field_b", "hill", "far"])
	t.props = [
		{"kind": "tree", "side": 0, "spacing": 22.0, "lat": [6.0, 60.0], "scale": [0.8, 1.5], "chance": 0.6},
		{"kind": "windmill", "side": 0, "spacing": 260.0, "lat": [50.0, 160.0], "scale": [1.0, 1.4], "chance": 0.7},
		{"kind": "barn", "side": 0, "spacing": 300.0, "lat": [30.0, 90.0], "scale": [1.0, 1.2], "chance": 0.6},
		{"kind": "fence", "side": 0, "spacing": 8.0, "lat": [2.5, 2.5], "scale": [1.0, 1.0], "chance": 1.0},
		{"kind": "hay_bales", "side": 0, "spacing": 70.0, "lat": [15.0, 60.0], "scale": [1.0, 1.2], "chance": 0.5},
		{"kind": "cow", "side": 0, "spacing": 55.0, "lat": [18.0, 70.0], "scale": [1.0, 1.0], "chance": 0.45},
		{"kind": "windpump", "side": 0, "spacing": 450.0, "lat": [40.0, 120.0], "scale": [1.0, 1.0], "chance": 0.6},
		{"kind": "church", "side": 0, "spacing": 900.0, "lat": [60.0, 140.0], "scale": [1.0, 1.0], "chance": 0.5},
		{"kind": "water_tower", "side": 0, "spacing": 1000.0, "lat": [40.0, 90.0], "scale": [1.0, 1.0], "chance": 0.5},
		{"kind": "hot_air_balloon", "side": 0, "spacing": 900.0, "lat": [80.0, 260.0], "scale": [1.0, 1.0], "chance": 0.5},
	]
	return t


static func _autumn() -> Dictionary:
	var t := _farmland()
	t.name = "Autumn Ridge"
	t.sky.zenith = Color("2a58b0")
	t.sky.horizon = Color("f0dcc0")
	t.sky.far = Color("9a8ab0")
	t.sky.near = Color("8a5a3a")
	t.light.sun_dir = Vector3(-0.5, 0.5, 0.55)
	t.light.sun = Color("ffd8a0")
	t.colors.grass = Color("a8a040")
	t.colors.grass_alt = Color("9a9438")
	t.colors.field_a = Color("d8a040")
	t.colors.field_b = Color("b07a3a")
	t.colors.hill = Color("8a6a32")
	t.colors.far = Color("7a6a3a")
	t.props[0] = {"kind": "autumn_tree", "side": 0, "spacing": 12.0, "lat": [5.0, 60.0], "scale": [0.8, 1.5], "chance": 0.75}
	return t


## Copy of `theme` lit for another time of day: "day", "golden", "dusk" or
## "night". Sky, light and every palette entry are adjusted together.
static func with_time(theme: Dictionary, time: String) -> Dictionary:
	var t: Dictionary = theme.duplicate(true)
	match time:
		"golden":
			t.sky.zenith = Color("2a5fb8")
			t.sky.upper = Color("6a9ad8")
			t.sky.horizon = Color("f4d8a8")
			t.sky.sun_disc = Color("fff0b0")
			t.sky.sun_glow = 0.65
			t.sky.clouds = Color("fff0d8")
			t.sky.far = (t.sky.far as Color).lerp(Color("c89a80"), 0.35)
			t.sky.near = (t.sky.near as Color).lerp(Color("8a6a40"), 0.3)
			t.light.sun_dir = Vector3((t.light.sun_dir as Vector3).x, 0.38, (t.light.sun_dir as Vector3).z)
			t.light.sun = Color("ffd8a0")
			t.light.sky_ambient = Color("d8c8c8")
			t.light.ground_ambient = Color("9a7a5a")
			_tint_palette(t, Color("ffb060"), 0.1, 0.0)
		"dusk":
			t.sky.zenith = Color("2a1f6b")
			t.sky.upper = Color("b8417c")
			t.sky.horizon = Color("ffb36b")
			t.sky.below = Color("6a4a5a")
			t.sky.sun_disc = Color("ffe27a")
			t.sky.sun_glow = 0.8
			t.sky.clouds = Color("ff8a7a")
			t.sky.far = Color("7a4a8a")
			t.sky.near = Color("4a2f5f")
			t.light.sun_dir = Vector3((t.light.sun_dir as Vector3).x, 0.2, (t.light.sun_dir as Vector3).z)
			t.light.sun = Color("ffb070")
			t.light.sun_strength = 0.6
			t.light.sky_ambient = Color("b48ab8")
			t.light.ground_ambient = Color("6a4a50")
			t.light.ambient_strength = 0.6
			_tint_palette(t, Color("c06080"), 0.16, 0.08)
			t["night"] = true
		"night":
			t.sky.zenith = Color("05041a")
			t.sky.upper = Color("140f3a")
			t.sky.horizon = Color("2c2050")
			t.sky.below = Color("10101a")
			t.sky.sun_disc = Color("e8ecff")
			t.sky.sun_glow = 0.1
			t.sky.far = Color("1a1838")
			t.sky.near = Color("0f0f24")
			t.sky.snow = Color("4a4a6a")
			t.sky.cloud_amount = 0.0
			t.sky.stars = 1.0
			t.light.sun_dir = Vector3(0.2, 0.9, 0.3)
			t.light.sun = Color("7a88c8")
			t.light.sun_strength = 0.35
			t.light.sky_ambient = Color("5a4a9a")
			t.light.ground_ambient = Color("1a1428")
			t.light.ambient_strength = 0.62
			t.light.fog_near = 180.0
			t.light.fog_far = 1100.0
			_tint_palette(t, Color("3a3a8a"), 0.25, 0.35)
			if t.sea != null:
				t.sea.color = Color("1a2a5a")
				t.sea.alt = Color("1f305f")
			t["night"] = true
	return t


static func _tint_palette(t: Dictionary, tint: Color, amount: float, darken: float) -> void:
	for group in ["colors", "road", "wall", "bridge", "tunnel"]:
		var d: Dictionary = t[group]
		for k in d.keys():
			if d[k] is Color:
				var c: Color = d[k]
				d[k] = c.lerp(tint, amount).darkened(darken)
