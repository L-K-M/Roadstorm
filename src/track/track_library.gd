class_name TrackLibrary
extends RefCounted
## Every circuit in the game. Layouts are filleted polygons (see TrackShapes);
## point format: [x, z, bend_radius, arc_opts, edge_opts].


static func ids() -> PackedStringArray:
	return PackedStringArray(["palm_bay"])


static func get_track(id: String) -> Dictionary:
	match id:
		"palm_bay":
			return _palm_bay()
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
