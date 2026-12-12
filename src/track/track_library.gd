class_name TrackLibrary
extends RefCounted
## Every circuit in the game. Layouts are filleted polygons (see TrackShapes);
## point format: [x, z, bend_radius, arc_opts, edge_opts].

const CUPS := [
	{"name": "Grand Tour", "tracks": ["palm_bay", "red_rock", "alpine_ring", "neon_city"]},
	{"name": "Wayfarer", "tracks": ["sakura_pass", "tidekeep", "lantern_vale", "redwood_rush"]},
	{"name": "Mirage", "tracks": ["solar_salt", "moon_reef", "frostfjord", "cinder_gate"]},
	{"name": "Beyond", "tracks": ["ares_port", "cirrus", "sporelight", "apogee"]},
]


static func ids() -> PackedStringArray:
	var tracks := PackedStringArray()
	for cup: Dictionary in CUPS:
		tracks.append_array(cup.tracks)
	return tracks


static func get_track(id: String) -> Dictionary:
	match id:
		"palm_bay":
			return _palm_bay()
		"red_rock":
			return _red_rock()
		"alpine_ring":
			return _alpine_ring()
		"neon_city":
			return _neon_city()
		"sakura_pass":
			return _sakura_pass()
		"tidekeep":
			return _tidekeep()
		"lantern_vale":
			return _lantern_vale()
		"redwood_rush":
			return _redwood_rush()
		"solar_salt":
			return _solar_salt()
		"moon_reef":
			return _moon_reef()
		"frostfjord":
			return _frostfjord()
		"cinder_gate":
			return _cinder_gate()
		"ares_port":
			return _ares_port()
		"cirrus":
			return _cirrus()
		"sporelight":
			return _sporelight()
		"apogee":
			return _apogee()
	push_error("TrackLibrary: unknown track %s" % id)
	return _palm_bay()


## Builds the RoadPath for a track definition.
static func make_path(def: Dictionary) -> RoadPath:
	var shape := TrackShapes.from_polygon(def.points, def.get("y0", 4.0))
	var spec := {
		"segments": shape.segments,
		"start": shape.start,
		"course": def.name,
		"closed": true,
		"width": def.get("width", 14.0),
		"shoulder": def.get("shoulder", 4.0),
	}
	return RoadPath.build(spec)


static func _palm_bay() -> Dictionary:
	return {
		"id": "palm_bay",
		"name": "Palm Bay",
		"difficulty": 1,
		"theme": "coast",
		"laps": 3,
		"width": 15.0,
		"shoulder": 4.5,
		"y0": 5.0,
		"points": [
			[0, 500, 120, {}, {}],
			[0, -445, 155, {"rise": 9.4}, {"rise": 7.6, "tunnel": true}],
			[310, -565, 133, {"rise": 5.9}, {"rise": 3.1}],
			[495, -425, 117, {"rise": 8.7}, {"rise": 6.3}],
			[710, -575, 140, {"rise": 1.0}, {"rise": 1.0}],
			[980, -480, 125, {"rise": -4.1}, {"rise": -3.9, "bridge": true, "width": 17.0}],
			[990, -165, 145, {"rise": -8.5}, {"rise": -4.5}],
			[740, -25, 113, {"rise": -6.1, "bank": -3.0}, {"rise": -0.9}],
			[845, 160, 114, {"rise": -3.0}, {"rise": -4.0, "width": 18.0}],
			[660, 430, 94, {"rise": 3.4}, {"rise": 0.6}],
			[490, 335, 89, {"rise": -3.3, "bank": -3.0}, {"rise": -2.7}],
			[365, 535, 144, {"rise": -2.1}, {"rise": -2.9}],
			[162, 645, 126, {"rise": -0.7}, {"rise": -0.3}],
		],
		"landmarks": [
			{"at": 0.0, "kind": "gantry", "label": "PALM BAY"},
			{"at": -140.0, "kind": "grandstand", "side": 1, "length": 90.0},
			{"at": 1400.0, "kind": "lighthouse", "side": -1, "lat": 40.0},
		],
	}


static func _red_rock() -> Dictionary:
	return {
		"id": "red_rock",
		"name": "Red Rock",
		"difficulty": 2,
		"theme": "canyon",
		"laps": 3,
		"width": 14.0,
		"shoulder": 4.0,
		"y0": 12.0,
		"points": [
			[0, 340, 124, {}, {}],
			[0, -345, 106, {"rise": 7.5}, {"rise": 14.5, "width": 18.0}],
			[228, -548, 99, {"rise": 8.4}, {"rise": 5.6}],
			[418, -396, 85, {"rise": 2.7}, {"rise": 5.3, "width": 18.0}],
			[710, -625, 94, {"rise": -5.0}, {"rise": -6.0, "width": 18.0}],
			[955, -410, 70, {"rise": -6.9, "bank": 3.0}, {"rise": -13.1, "tunnel": true}],
			[644, -208, 102, {"rise": -1.0}, {"rise": -2.0, "width": 18.0}],
			[397, -226, 78, {"rise": 5.6, "bank": -3.0}, {"rise": 1.4}],
			[383, -53, 82, {"rise": 5.6}, {"rise": 21.4, "bridge": true, "width": 17.0}],
			[914, 100, 99, {"rise": 4.0}, {"rise": 5.0}],
			[973, 344, 107, {"rise": -5.5}, {"rise": -8.5, "width": 18.0}],
			[740, 548, 95, {"rise": -6.5}, {"rise": -8.5, "width": 18.0}],
			[491, 419, 96, {"rise": -6.4}, {"rise": -8.6, "width": 18.0}],
			[285, 604, 87, {"rise": -2.5}, {"rise": -3.5, "width": 18.0}],
			[73, 520, 88, {"rise": -1.0}, {"rise": -2.0}],
		],
		"landmarks": [
			{"at": 0.0, "kind": "gantry", "label": "RED ROCK"},
			{"at": -150.0, "kind": "grandstand", "side": -1, "length": 80.0},
			{"at": 900.0, "kind": "mesa", "side": 1, "lat": 130.0, "scale": 1.2},
			{"at": 2300.0, "kind": "mesa", "side": -1, "lat": 90.0, "scale": 2.0},
		],
	}


static func _alpine_ring() -> Dictionary:
	return {
		"id": "alpine_ring",
		"name": "Alpine Ring",
		"difficulty": 3,
		"theme": "alpine",
		"laps": 3,
		"width": 14.0,
		"shoulder": 3.5,
		"y0": 24.0,
		"points": [
			[0, 413, 85, {}, {}],
			[0, -410, 95, {"rise": 7.5}, {"rise": 12.5, "width": 18.0}],
			[236, -565, 102, {"rise": 11.3}, {"rise": 9.7}],
			[448, -398, 71, {"rise": 4.3, "bank": 3.0}, {"rise": 4.7, "width": 18.0}],
			[216, -203, 69, {"rise": 8.0, "bank": -3.0}, {"rise": 5.0}],
			[390, -49, 72, {"rise": 3.3, "bank": -3.0}, {"rise": 10.7, "bridge": true, "width": 17.0}],
			[705, -467, 98, {"rise": -4.1}, {"rise": -5.9, "width": 18.0}],
			[980, -412, 105, {"rise": -9.1}, {"rise": -9.9}],
			[1060, -170, 82, {"rise": -3.4}, {"rise": -4.6, "tunnel": true}],
			[724, -15, 67, {"rise": -5.3, "bank": -3.0}, {"rise": -3.7}],
			[996, 135, 75, {"rise": -8.0, "bank": 3.0}, {"rise": -11.0, "width": 18.0}],
			[852, 405, 88, {"rise": -7.6}, {"rise": -5.4}],
			[583, 329, 70, {"rise": -5.7, "bank": -3.0}, {"rise": -3.3}],
			[669, 635, 81, {"rise": -2.4, "bank": 3.0}, {"rise": -2.6, "width": 18.0}],
			[356, 630, 100, {"rise": 2.6}, {"rise": 6.4, "width": 18.0}],
			[173, 435, 75, {"rise": 2.5}, {"rise": 3.5}],
		],
		"landmarks": [
			{"at": 0.0, "kind": "gantry", "label": "ALPINE RING"},
			{"at": -150.0, "kind": "grandstand", "side": 1, "length": 80.0},
			{"at": 700.0, "kind": "chalet", "side": -1, "lat": 30.0, "scale": 1.4},
		],
	}


static func _neon_city() -> Dictionary:
	return {
		"id": "neon_city",
		"name": "Neon City",
		"difficulty": 2,
		"theme": "night",
		"laps": 3,
		"width": 16.0,
		"shoulder": 3.0,
		"y0": 10.0,
		"points": [
			[0, 550, 78, {"bank": 3.0}, {}],
			[0, -400, 70, {"rise": -0.5, "bank": 3.0}, {"rise": -1.5, "tunnel": true}],
			[456, -400, 73, {"rise": 4.3, "bank": 3.0}, {"rise": 3.7}],
			[456, -163, 64, {"rise": 0.8, "bank": -3.0}, {"rise": 1.2, "width": 18.0}],
			[731, -163, 95, {"rise": 4.4}, {"rise": 4.6}],
			[840, -315, 83, {"rise": 4.3}, {"rise": 3.7}],
			[1030, -315, 80, {"rise": 2.5, "bank": 3.0}, {"rise": 4.5, "width": 18.0}],
			[1030, 28, 73, {"rise": 1.0}, {"rise": 2.0}],
			[852, 158, 79, {"rise": -3.2}, {"rise": -4.8, "width": 18.0}],
			[667, 36, 77, {"rise": -3.2}, {"rise": -12.8, "width": 18.0}],
			[391, 36, 72, {"rise": 2.3, "bank": -3.0}, {"rise": 1.7}],
			[391, 249, 89, {"rise": 3.0}, {"rise": 11.0, "bridge": true, "width": 17.0}],
			[840, 456, 80, {"rise": -6.6}, {"rise": -5.4}],
			[795, 683, 71, {"rise": -3.0, "bank": 3.0}, {"rise": -4.0, "width": 18.0}],
			[524, 593, 84, {"rise": -3.3}, {"rise": -4.7}],
			[336, 716, 86, {"rise": -2.3}, {"rise": -1.7}],
			[201, 550, 92, {"rise": 1.0}, {"rise": 1.0}],
		],
		"landmarks": [
			{"at": 0.0, "kind": "gantry", "label": "NEON CITY"},
			{"at": -150.0, "kind": "grandstand", "side": 1, "length": 90.0},
		],
	}


static func _circuit(id: String, difficulty: int, width: float, y: float, points: Array) -> Dictionary:
	return {
		"id": id, "name": id.capitalize(), "difficulty": difficulty, "theme": id,
		"laps": 3, "width": width, "y0": y, "points": points,
		"landmarks": [{"at": 0.0, "kind": "gantry", "label": id.to_upper().replace("_", " ")}],
	}


static func _sakura_pass() -> Dictionary:
	return _circuit("sakura_pass", 2, 14, 8, [
		[0, 380, 110, {}, {}],
		[0, -320, 85, {"rise": 7.1}, {"rise": 23.9, "width": 18}],
		[554, -389, 71, {"rise": 7.5}, {"rise": 6.5}],
		[525, -610, 73, {"rise": 6.2}, {"rise": 25.8, "width": 18}],
		[60, -680, 78, {"rise": 4.2}, {"rise": 10.8}],
		[-100, -850, 95, {"rise": 11.4}, {"rise": 10.6}],
		[50, -1080, 130, {"rise": -2.4}, {"rise": -7.6, "width": 18}],
		[620, -1000, 104, {"rise": -5.9}, {"rise": -31.1, "bridge": true, "width": 18}],
		[990, -720, 156, {"rise": -15.9}, {"rise": -9.1}],
		[770, -430, 112, {"rise": -7.9}, {"rise": -6.1}],
		[865, -225, 95, {"rise": -5.1}, {"rise": -7.9}],
		[680, -30, 72, {"rise": -2.2}, {"rise": -8.8, "width": 18}],
		[680, 295, 80, {"rise": -1.7}, {"rise": -2.3}],
		[400, 295, 83, {}, {}],
		[230, 465, 102, {}, {}],
	])


static func _tidekeep() -> Dictionary:
	return _circuit("tidekeep", 2, 15, 7, [
		[0, 360, 86, {}, {}],
		[0, -365, 81, {"rise": 0.7}, {"rise": 2.3, "bridge": true, "width": 18}],
		[-580, -365, 78, {"rise": 4.8}, {"rise": 6.2}],
		[-610, -645, 87, {"rise": 3.0}, {"rise": 7.0, "width": 18}],
		[-990, -715, 92, {"rise": -2.1}, {"rise": -3.9, "width": 18}],
		[-1210, -440, 115, {"rise": -7.6}, {"rise": -8.4}],
		[-940, -190, 72, {"rise": 0.6}, {"rise": 1.4, "width": 18}],
		[-1220, 110, 90, {"rise": 4.8}, {"rise": 4.2}],
		[-1020, 360, 120, {"rise": -3.0, "bank": -3}, {"rise": -1.0}],
		[-820, 175, 89, {"rise": -2.6}, {"rise": -3.4}],
		[-600, 355, 91, {"rise": -0.5}, {"rise": -1.5, "bridge": true, "width": 18}],
		[-585, 670, 75, {"rise": -0.4}, {"rise": -0.6, "width": 18}],
		[-260, 660, 124, {}, {"width": 18}],
	])


static func _lantern_vale() -> Dictionary:
	return _circuit("lantern_vale", 2, 15, 18, [
		[0, 470, 145, {}, {}],
		[0, -320, 148, {"rise": 9.5}, {"rise": 10.5}],
		[260, -485, 111, {"rise": 3.6}, {"rise": 4.4}],
		[535, -350, 118, {"rise": -5.4}, {"rise": -4.6, "tunnel": true}],
		[704, -602, 135, {"rise": -5.5}, {"rise": -9.5}],
		[1000, -666, 129, {"rise": -4.0}, {"rise": -5.0}],
		[1220, -450, 118, {"rise": 4.2}, {"rise": 3.8}],
		[1110, -190, 145, {"rise": 6.7}, {"rise": 26.3, "width": 18}],
		[465, -35, 84, {"rise": 4.4}, {"rise": 4.6}],
		[430, 185, 86, {"rise": -3.6}, {"rise": -14.4, "bridge": true, "width": 18}],
		[917, 420, 130, {"rise": -5.2}, {"rise": -13.8, "width": 18}],
		[1100, 755, 112, {"rise": -6.7, "bank": 3}, {"rise": -4.3}],
		[786, 886, 170, {"rise": 1.2}, {"rise": 2.8, "width": 18}],
		[340, 555, 134, {}, {"width": 18}],
	])


static func _redwood_rush() -> Dictionary:
	return _circuit("redwood_rush", 3, 14, 26, [
		[0, 350, 114, {}, {}],
		[0, -320, 84, {"rise": 6.3}, {"rise": 11.7}],
		[215, -460, 90, {"rise": 5.6}, {"rise": 6.4}],
		[413, -340, 78, {"rise": 2.4}, {"rise": 4.6}],
		[637, -540, 96, {"rise": 5.1}, {"rise": 10.9, "width": 18}],
		[920, -435, 104, {"rise": 0.8}, {"rise": 5.2, "width": 18}],
		[1190, -180, 120, {"rise": -7.8}, {"rise": -10.2}],
		[1132, 85, 86, {"rise": -5.5}, {"rise": -13.5, "width": 18}],
		[1360, 343, 142, {"rise": -12.0}, {"rise": -15.0, "width": 18}],
		[1180, 652, 100, {"rise": -1.3}, {"rise": -4.7, "width": 18}],
		[880, 790, 116, {"rise": 3.6}, {"rise": 2.4}],
		[715, 600, 85, {"rise": 5.0}, {"rise": 8.0}],
		[894, 342, 90, {"rise": 5.0}, {"rise": 12.0, "bridge": true, "width": 18}],
		[631, 32, 78, {"rise": -2.7}, {"rise": -5.3}],
		[369, 132, 82, {"rise": -4.7}, {"rise": -12.3, "width": 18}],
		[267, 438, 92, {}, {}],
	])


static func _solar_salt() -> Dictionary:
	return _circuit("solar_salt", 1, 17, 6, [
		[0, 490, 120, {}, {}],
		[0, -480, 165, {"rise": 1.1}, {"rise": 0.9}],
		[336, -570, 124, {"rise": 1.2}, {"rise": 2.8, "width": 18}],
		[595, -444, 132, {"rise": -0.8}, {"rise": -3.2, "width": 18}],
		[975, -473, 134, {"rise": -0.8}, {"rise": -1.2}],
		[1150, -340, 120, {}, {"width": 18}],
		[1760, -300, 122, {"rise": 2.1}, {"rise": 0.9}],
		[1750, -10, 112, {"rise": 1.3}, {"rise": 4.7, "bridge": true, "width": 18}],
		[1060, 114, 133, {"rise": -0.7}, {"rise": -2.3, "width": 18}],
		[780, 15, 92, {"rise": -1.3}, {"rise": -2.7}],
		[587, 165, 105, {"rise": -0.1}, {"rise": -1.9, "width": 18}],
		[250, 560, 153, {}, {}],
	])


static func _moon_reef() -> Dictionary:
	return _circuit("moon_reef", 2, 15, 12, [
		[0, 395, 120, {}, {}],
		[0, -340, 107, {"rise": 5.7}, {"rise": 5.3}],
		[-220, -425, 84, {"rise": 2.2}, {"rise": 5.8, "width": 18}],
		[-510, -230, 103, {"rise": -4.1}, {"rise": -4.9, "tunnel": true}],
		[-735, -530, 130, {"rise": -6.2}, {"rise": -4.8}],
		[-1010, -446, 113, {"rise": -0.8}, {"rise": -1.2}],
		[-1050, -114, 127, {"rise": 4.9}, {"rise": 7.1, "width": 18}],
		[-720, 80, 82, {"rise": -3.2}, {"rise": -4.8, "width": 18}],
		[-899, 369, 90, {"rise": -1.1}, {"rise": -1.9}],
		[-1270, 285, 109, {"rise": 8.4, "bank": -3}, {"rise": 4.6}],
		[-1280, 623, 130, {"rise": 6.4}, {"rise": 12.6, "width": 18}],
		[-800, 771, 146, {"rise": -4.0}, {"rise": -8.0, "bridge": true, "width": 18}],
		[-485, 565, 112, {"rise": -4.7}, {"rise": -10.3, "width": 18}],
		[-440, 240, 94, {"rise": -1.9}, {"rise": -1.1}],
		[-242, 198, 80, {}, {}],
		[-156, 493, 68, {"bank": -3}, {}],
	])


static func _frostfjord() -> Dictionary:
	return _circuit("frostfjord", 3, 14, 18, [
		[0, 395, 89, {}, {}],
		[0, -333, 76, {"rise": 2.6}, {"rise": 17.4, "width": 18}],
		[187, -676, 132, {"rise": 8.2}, {"rise": 1.8}],
		[407, -590, 81, {"rise": -5.9}, {"rise": -14.1, "width": 18}],
		[267, -206, 94, {"rise": -2.2}, {"rise": -9.8, "width": 18}],
		[337, 114, 75, {"rise": -1.3}, {"rise": -1.7, "bridge": true}],
		[599, 118, 74, {"rise": 2.9}, {"rise": 12.1, "width": 18}],
		[686, -402, 84, {"rise": 4.6}, {"rise": 20.4}],
		[878, -665, 119, {"rise": 7.1, "bank": 3}, {"rise": 3.9}],
		[1114, -457, 94, {"rise": -7.0}, {"rise": -11.0, "tunnel": true}],
		[958, -173, 90, {"rise": -4.2}, {"rise": -13.8, "width": 18}],
		[1128, 162, 98, {"rise": -1.5}, {"rise": -4.5, "width": 18}],
		[1020, 459, 82, {"rise": -1.1}, {"rise": -5.9, "width": 18}],
		[622, 645, 110, {"rise": 1.0}, {"rise": 2.0, "width": 18}],
		[335, 443, 90, {}, {}],
		[138, 571, 73, {}, {}],
	])


static func _cinder_gate() -> Dictionary:
	return _circuit("cinder_gate", 3, 14, 24, [
		[0, 410, 91, {}, {}],
		[0, -385, 100, {"rise": 3.9}, {"rise": 7.1}],
		[161, -580, 78, {"rise": 8.7, "bank": 3}, {"rise": 11.3}],
		[398, -310, 70, {"rise": 9.2, "bank": -3}, {"rise": 14.8, "width": 18}],
		[628, -670, 82, {"rise": 8.8, "bank": 3}, {"rise": 11.2, "width": 18}],
		[865, -310, 74, {"rise": -7.1, "bank": -3}, {"rise": -8.9}],
		[1084, -551, 78, {"rise": -4.3}, {"rise": -7.7}],
		[1330, -418, 85, {"rise": -4.0}, {"rise": -29.0, "bridge": true, "width": 18}],
		[1530, 96, 116, {"rise": -11.0}, {"rise": -12.0}],
		[1280, 282, 97, {"rise": 1.8}, {"rise": 3.2}],
		[997, 154, 79, {"rise": 7.9}, {"rise": 13.1}],
		[836, 397, 76, {"rise": 6.2}, {"rise": 9.8}],
		[945, 650, 70, {"rise": -6.4, "bank": 3}, {"rise": -12.6, "width": 18}],
		[490, 615, 122, {"rise": -5.6}, {"rise": -8.4, "tunnel": true}],
		[305, 327, 78, {"bank": -3}, {}],
		[152, 529, 68, {}, {}],
	])


static func _ares_port() -> Dictionary:
	return _circuit("ares_port", 2, 16, 13, [
		[0, 378, 87, {}, {}],
		[0, -405, 104, {"rise": 5.2}, {"rise": 16.8, "width": 18}],
		[369, -662, 150, {"rise": 4.8}, {"rise": 12.2, "width": 18}],
		[814, -541, 162, {"rise": -2.1}, {"rise": -5.9, "width": 18}],
		[1072, -153, 156, {"rise": -6.6}, {"rise": -18.4, "width": 18}],
		[955, 306, 140, {"rise": -0.4}, {"rise": -1.6, "width": 18}],
		[640, 595, 110, {"rise": 4.2}, {"rise": 6.8, "width": 18}],
		[335, 438, 75, {"rise": 6.3}, {"rise": 5.7}],
		[351, 257, 80, {"rise": 3.5}, {"rise": 11.5, "width": 18}],
		[721, 123, 84, {"rise": 3.2}, {"rise": 5.8}],
		[766, -135, 90, {"rise": -3.4}, {"rise": -5.6}],
		[532, -304, 83, {"rise": -7.1}, {"rise": -21.9, "bridge": true, "width": 18}],
		[194, -23, 65, {"rise": -2.3}, {"rise": -10.7, "width": 18}],
		[243, 356, 85, {}, {}],
		[117, 508, 75, {"bank": 3}, {}],
	])


static func _cirrus() -> Dictionary:
	return _circuit("cirrus", 2, 16, 76, [
		[0, 405, 109, {}, {"bridge": true}],
		[0, -435, 124, {"rise": 10.9}, {"rise": 14.1, "width": 18}],
		[-365, -536, 119, {"rise": 8.0}, {"rise": 11.0}],
		[-577, -288, 134, {"rise": -3.2}, {"rise": -5.8, "bridge": true, "width": 18}],
		[-509, 66, 105, {"rise": -10.0}, {"rise": -11.0}],
		[-764, 213, 92, {"rise": -5.7}, {"rise": -6.3}],
		[-925, 30, 104, {"rise": -3.0}, {"rise": -20.0, "bridge": true, "width": 18}],
		[-1010, -513, 89, {"rise": -3.0, "bank": -3}, {"rise": -3.0}],
		[-1323, -345, 136, {"rise": 3.9}, {"rise": 11.1, "width": 18}],
		[-1414, 126, 168, {"rise": 6.8}, {"rise": 20.2, "width": 18}],
		[-1133, 550, 145, {"rise": 2.0}, {"rise": 9.0, "bridge": true, "width": 18}],
		[-590, 737, 150, {"rise": -9.6}, {"rise": -16.4, "width": 18}],
		[-260, 403, 88, {}, {}],
		[-120, 541, 66, {"bank": -3}, {}],
	])


static func _sporelight() -> Dictionary:
	return _circuit("sporelight", 3, 14, 25, [
		[0, 349, 85, {}, {}],
		[0, -330, 89, {"rise": 7.4}, {"rise": 9.6}],
		[285, -393, 90, {"rise": 6.2}, {"rise": 9.8}],
		[322, -692, 83, {"rise": 4.8}, {"rise": 10.2, "width": 18}],
		[660, -746, 90, {"rise": -7.1}, {"rise": -14.9}],
		[864, -512, 74, {"rise": -5.5}, {"rise": -12.5, "width": 18}],
		[580, -243, 73, {"rise": -2.1}, {"rise": -1.9}],
		[698, -70, 79, {"rise": 4.0}, {"rise": 10.0, "width": 18}],
		[1027, -130, 92, {"rise": 8.0}, {"rise": 11.0}],
		[1205, 90, 103, {"rise": 4.4}, {"rise": 4.6}],
		[990, 302, 86, {"rise": -2.7}, {"rise": -6.3, "width": 18}],
		[682, 212, 93, {"rise": -7.3}, {"rise": -9.7, "bridge": true}],
		[504, 410, 91, {"rise": -8.0}, {"rise": -15.0, "width": 18}],
		[700, 717, 86, {"rise": -2.6}, {"rise": -4.4, "width": 18}],
		[452, 931, 90, {"rise": 1.8}, {"rise": 3.2}],
		[174, 885, 104, {"rise": 2.3}, {"rise": 2.7, "width": 18}],
		[205, 562, 81, {}, {"width": 18}],
	])


static func _apogee() -> Dictionary:
	return _circuit("apogee", 3, 15, 34, [
		[0, 380, 61, {}, {}],
		[0, -306, 63, {"rise": 7.8, "bank": 3}, {"rise": 7.2}],
		[198, -289, 61, {"rise": 4.9}, {"rise": 19.1, "width": 18}],
		[388, -531, 86, {"rise": 1.9}, {"rise": 6.1, "width": 18}],
		[708, -556, 124, {"rise": -8.5}, {"rise": -31.5, "bridge": true, "width": 18}],
		[1071, -213, 95, {"rise": -7.6}, {"rise": -12.4}],
		[956, 92, 61, {"rise": 2.1, "bank": 3}, {"rise": 1.9}],
		[794, -29, 61, {"rise": 3.2}, {"rise": 21.8, "width": 18}],
		[686, -311, 61, {"rise": 5.1}, {"rise": 6.9}],
		[486, -265, 67, {"rise": -4.3}, {"rise": -16.7, "width": 18}],
		[347, 39, 61, {"rise": -5.6}, {"rise": -17.4, "bridge": true, "width": 18}],
		[746, 208, 61, {"rise": -4.5, "bank": 3}, {"rise": -3.5}],
		[636, 389, 61, {"rise": 5.9}, {"rise": 14.1, "width": 18}],
		[310, 207, 61, {"rise": 4.2, "bank": -3}, {"rise": 4.8}],
		[273, 463, 61, {"rise": 6.3}, {"rise": 7.7}],
		[460, 618, 61, {"rise": -12.6, "bank": 3}, {"rise": -6.4}],
		[211, 660, 80, {}, {"width": 18}],
	])
