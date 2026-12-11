class_name TrackLibrary
extends RefCounted
## Every circuit in the game. Layouts are filleted polygons (see TrackShapes);
## point format: [x, z, bend_radius, arc_opts, edge_opts].


static func ids() -> PackedStringArray:
	return PackedStringArray(["palm_bay", "red_rock", "alpine_ring", "neon_city"])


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
