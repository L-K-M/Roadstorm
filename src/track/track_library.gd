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
			[0.0, 420.0, 170.0, {}, {}],
			[0.0, -380.0, 200.0, {"rise": 4.0}, {"rise": 12.0}],
			[500.0, -520.0, 150.0, {"rise": 4.0}, {"rise": 10.0, "tunnel": false}],
			[780.0, -150.0, 130.0, {}, {"rise": -8.0}],
			[560.0, 150.0, 170.0, {"bank": 0.0}, {"rise": -6.0}],
			[640.0, 470.0, 150.0, {}, {"rise": -10.0, "bridge": false}],
			[300.0, 650.0, 190.0, {}, {"rise": -6.0}],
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
		"y0": 8.0,
		"points": [
			[0.0, 350.0, 160.0, {}, {}],
			[0.0, -300.0, 120.0, {"rise": 3.0}, {"rise": 10.0, "tunnel": true}],
			[300.0, -560.0, 110.0, {"rise": 4.0}, {"rise": 6.0}],
			[650.0, -380.0, 90.0, {}, {"rise": -8.0}],
			[420.0, -120.0, 100.0, {}, {"rise": -4.0, "bridge": true}],
			[720.0, 150.0, 140.0, {"rise": -3.0}, {"rise": -6.0}],
			[520.0, 520.0, 130.0, {}, {"rise": 2.0}],
			[200.0, 560.0, 150.0, {}, {"rise": -4.0}],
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
		"y0": 20.0,
		"points": [
			[0.0, 300.0, 150.0, {}, {}],
			[0.0, -350.0, 140.0, {"rise": 6.0}, {"rise": 18.0}],
			[380.0, -600.0, 100.0, {"rise": 6.0}, {"rise": 10.0, "tunnel": true}],
			[760.0, -420.0, 85.0, {"rise": 4.0}, {"rise": -10.0}],
			[640.0, -80.0, 120.0, {}, {"rise": -12.0}],
			[900.0, 260.0, 110.0, {"rise": -4.0}, {"rise": -10.0, "bridge": true}],
			[560.0, 560.0, 95.0, {"rise": -4.0}, {"rise": -6.0}],
			[250.0, 380.0, 110.0, {}, {"rise": 2.0}],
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
			[0.0, 550.0, 70.0, {}, {}],
			[0.0, -400.0, 70.0, {}, {"tunnel": true}],
			[500.0, -400.0, 70.0, {}, {}],
			[500.0, -100.0, 60.0, {}, {}],
			[800.0, -100.0, 70.0, {}, {"rise": 4.0, "bridge": true}],
			[800.0, 300.0, 70.0, {"rise": -2.0}, {"rise": -2.0}],
			[450.0, 300.0, 60.0, {}, {}],
			[450.0, 550.0, 70.0, {}, {}],
		],
		"landmarks": [
			{"at": 0.0, "kind": "gantry", "label": "NEON CITY"},
			{"at": -150.0, "kind": "grandstand", "side": 1, "length": 90.0},
		],
	}
