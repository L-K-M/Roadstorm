class_name RivieraSpectacles
extends Node3D

## Per-world visuals for Riviera Run's four authored spectacles, staged from
## the J35 resolution on the canonical 2 m transported frames.
##
## One node per race world. RaceWorld calls `present()` once per committed tick
## and once per rendered frame with the shared CourseSpectacleState; every
## split-screen viewport renders these same nodes, so all cameras see the same
## event. Visual only: no collision, physics, audio, input or road ownership,
## and nothing reads a camera. Every mesh is built once here; presenting only
## moves cached instances.
##
## - `riviera.sp.aircraft_crossing` (zone_event, overhead): a small original
##   high-wing aircraft crosses the far end of the range from right to left,
##   drifting slightly towards the approaching cars, so it stays ahead of a
##   driver who triggered it for most of the run. It flies level with its
##   lowest point at the authored clearance above the road. Hidden between runs.
## - `riviera.sp.marina_flags` (continuous): a row of poles at the authored
##   left offset along the marina; flags stream away from the road and wave
##   once per authored period.
## - `riviera.sp.offshore_sailboats` (continuous): sailboats lap a regatta
##   loop offshore, once per authored period. The inner leg runs between the
##   points at the authored left offset at the two ends of the range; the
##   outer leg lies further out to sea. Both are kept inside the footprint of
##   the sea_vista landmark that shares their set piece, on the Riviera sea
##   (RivieraLandmarkGeometry.SEA_LEVEL_Y_M), the one water surface.
## - `riviera.sp.finish_spectators` (zone_event): two rows of simple geometric
##   spectators on a low stand whose front edge is at the authored left offset
##   before the finish line. They stand still between runs and jump and raise
##   their arms during a run.
##
## The roadside tree row shares the strip the flags and spectators stand in,
## so poles move along the range, and spectator places are left empty, where
## a tree canopy would cut through them. The caller passes the baked tree
## positions (`tree_obstacles`). Seen from the chase camera on the approach,
## that row would hide the stand, so RaceWorld bakes Riviera with the
## `tree_clearings` this script returns: no trees on the stand's side from
## `STAND_SIGHT_LEAD_M` before the stand to its end. Trees own no collision,
## so the clearing changes no gameplay.
##
## No text, brands, emblems, registration marks or national flags.

const Scenery := preload("res://src/course/course_scenery_source.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const RivieraGeometry := preload("res://src/course/riviera_landmark_geometry.gd")

const COURSE_ID := "course.riviera_run"
const ROOT_NAME := "RivieraSpectacles"
const AIRCRAFT_ID := "riviera.sp.aircraft_crossing"
const FLAGS_ID := "riviera.sp.marina_flags"
const SAILBOATS_ID := "riviera.sp.offshore_sailboats"
const SPECTATORS_ID := "riviera.sp.finish_spectators"
## Kind, mode and side each visual is built for; anything else is refused.
const EXPECTED := {
	AIRCRAFT_ID: ["aircraft", "zone_event", "overhead"],
	FLAGS_ID: ["flags", "continuous", "left"],
	SAILBOATS_ID: ["ship", "continuous", "left"],
	SPECTATORS_ID: ["spectators", "zone_event", "left"],
}

const CREAM := Color("#f3dfb5")
const CORAL := Color("#e46f5c")
const TURQUOISE := Color("#238483")
const STONE := Color("#b9a98d")
const DARK := Color("#285b68")
const SUN := Color("#e9b44c")
const SKY_BLUE := Color("#4f86c6")
const LEAF := Color("#5c9a4a")
const GLASS := Color("#1f3d4a")

## Aircraft: the path runs from this far right of the road to as far left,
## centred this far before the end of the range, and drifts this far along
## the road towards the start of the range while it crosses.
const AIRCRAFT_LATERAL_REACH_M := 170.0
const AIRCRAFT_CROSSING_BEFORE_END_M := 45.0
const AIRCRAFT_DRIFT_M := 90.0
## Local Y of the aircraft's lowest vertex (wheels), below its origin.
const AIRCRAFT_UNDERSIDE_M := 1.45
const AIRCRAFT_SCALE := 1.8
const PROPELLER_TURNS_PER_S := 9.0

## Flags: one pole per this many metres of range, streaming away from the road.
const FLAG_SPACING_M := 14.0
const POLE_HEIGHT_M := 9.0
## Poles reach this far below the road so they meet sloping ground.
const POLE_FOOTING_M := 3.0
const FLAG_SEGMENTS := 3
const FLAG_SEGMENT_LENGTH_M := 0.95
const FLAG_HEIGHT_M := 1.5
## Peak yaw of each segment relative to the previous one, in degrees; the
## per-segment lag makes the wave travel towards the free end.
const FLAG_SEGMENT_SWING_DEG: Array[float] = [9.0, 15.0, 22.0]
const FLAG_SEGMENT_LAG := 0.16
const FLAG_COLORS: Array[Color] = [CORAL, TURQUOISE, SUN, CREAM, SKY_BLUE]
## A pole may move this far along the range to clear a tree; otherwise it is
## left out.
const FLAG_MAX_SHIFT_M := 5.0

## Plan clearance kept from a tree: its canopy radius at its scale plus this.
const TREE_CANOPY_RADIUS_M := CourseTreeGenerator.DEFAULT_TREE_CANOPY_RADIUS_M
const TREE_CLEARANCE_M := 0.4

## Sailboats: the outer leg lies this much further out to sea than the inner
## leg; the turns at either end are half circles between the legs.
const REGATTA_LANE_SPACING_M := 100.0
## The loop, turns included, stays this far inside the sea vista's water.
const REGATTA_WATER_MARGIN_M := 60.0
const SAILBOAT_COUNT := 4
const SAILBOAT_SCALE := 1.5
const SAILBOAT_HEEL_DEG := 7.0
const SAILBOAT_BOB_M := 0.18
const SAIL_COLORS: Array[Color] = [CREAM, CORAL, TURQUOISE, SUN]

## Spectators: two rows on a stand whose front edge is at the authored offset.
const SPECTATOR_SPACING_M := 3.4
const SPECTATOR_ROWS := 2
const SPECTATOR_ROW_DEPTH_M := 2.0
const SPECTATOR_ROW_RISE_M := 0.8
const SPECTATOR_JUMP_M := 0.38
const SPECTATOR_CHEER_HZ := 2.1
const SPECTATOR_ARMS_UP_RAD := 2.6
## Trees are cleared on the stand's side from this far before the stand. A
## sight line from the trigger zone to the first figures crosses the tree row
## about 15 m before the stand; 40 m keeps the stand open from about 100 m
## before the trigger.
const STAND_SIGHT_LEAD_M := 40.0
## Envelope ramps in and out of a run, in seconds, so figures settle.
const SPECTATOR_RAMP_IN_S := 0.25
const SPECTATOR_RAMP_OUT_S := 0.6
const SHIRT_COLORS: Array[Color] = [CORAL, TURQUOISE, SUN, SKY_BLUE, CREAM, LEAF]
const HEAD_TONES: Array[Color] = [Color("#e0b48e"), Color("#b98560"), Color("#8a5a3c"), Color("#f0c9a4")]

var _state: CourseSpectacleState = null
var _aircraft_index := -1
var _flags_index := -1
var _sailboats_index := -1
var _spectators_index := -1

var _aircraft: Node3D = null
var _propeller: MeshInstance3D = null
var _aircraft_start := Vector3.ZERO
var _aircraft_end := Vector3.ZERO

var _flag_mesh: MultiMeshInstance3D = null
var _flag_hinges: Array[Vector3] = []
var _flag_yaws: Array[float] = []

var _boats: Array[Node3D] = []
var _regatta: Dictionary = {}

var _trees: Array[Vector4] = []
var _spectator_bases: Array[Transform3D] = []
var _torsos: MultiMeshInstance3D = null
var _heads: MultiMeshInstance3D = null
var _arms: MultiMeshInstance3D = null
var _spectators_idle := false


## Builds the Riviera visuals from a resolution, its canonical frames, the
## recipe's spectacle records (which hold the authored lateral offsets) and
## the baked tree positions to keep clear of (see `tree_obstacles`).
static func build(p_resolution: Variant, p_frames: Variant, p_recipe_spectacles: Array,
		p_trees: Array[Vector4] = []) -> Dictionary:
	if not p_resolution is Scenery.Resolution:
		return _refuse("expected CourseScenerySource.Resolution")
	if not p_frames is Frames.FrameTable:
		return _refuse("expected RoadTransportFrame.FrameTable")
	var resolution: Dictionary = (p_resolution as Scenery.Resolution).to_dictionary()
	var frames: Frames.FrameTable = p_frames
	if str(resolution["course_id"]) != COURSE_ID or frames.course_id != COURSE_ID:
		return _refuse("Riviera spectacles need the Riviera resolution and frames")
	var view := RivieraSpectacles.new()
	view.name = ROOT_NAME
	view._trees = p_trees.duplicate()
	var summary := {"course_id": COURSE_ID, "spectacles": []}
	for record: Dictionary in resolution["spectacles"]:
		var id := str(record["spectacle_id"])
		if not EXPECTED.has(id):
			view.free()
			return _refuse("no Riviera visual for spectacle " + id)
		var expected: Array = EXPECTED[id]
		if [str(record["kind"]), str(record["mode"]), str(record["side"])] != expected:
			view.free()
			return _refuse("%s must be %s" % [id, str(expected)])
		var authored := _authored(p_recipe_spectacles, id)
		if authored.is_empty():
			view.free()
			return _refuse("missing authored record for " + id)
		var lateral := float((authored["placement"] as Dictionary)["lateral_offset_m"])
		var built: Dictionary
		match id:
			AIRCRAFT_ID:
				built = view._build_aircraft(record, frames)
			FLAGS_ID:
				built = view._build_flags(record, frames, lateral)
			SAILBOATS_ID:
				built = view._build_sailboats(record, frames, lateral, resolution)
			SPECTATORS_ID:
				built = view._build_spectators(record, frames, lateral)
		if not bool(built.get("ok", false)):
			view.free()
			return _refuse("%s: %s" % [id, str(built.get("error", "build failed"))])
		built.erase("ok")
		built["spectacle_id"] = id
		(summary["spectacles"] as Array).append(built)
	view.set_meta(&"visual_only", true)
	view.set_meta(&"riviera_spectacle_summary", summary)
	return {"ok": true, "root": view, "summary": summary, "error": ""}


## Resolves subject indexes once. Every built visual needs its subject.
func bind(p_state: CourseSpectacleState) -> Dictionary:
	if p_state == null:
		return {"ok": false, "error": "missing spectacle state"}
	_aircraft_index = p_state.subject_index(AIRCRAFT_ID) if _aircraft != null else -1
	_flags_index = p_state.subject_index(FLAGS_ID) if _flag_mesh != null else -1
	_sailboats_index = p_state.subject_index(SAILBOATS_ID) if not _boats.is_empty() else -1
	_spectators_index = p_state.subject_index(SPECTATORS_ID) if _torsos != null else -1
	for pair: Array in [[_aircraft, _aircraft_index], [_flag_mesh, _flags_index],
			[_boats[0] if not _boats.is_empty() else null, _sailboats_index], [_torsos, _spectators_index]]:
		if pair[0] != null and int(pair[1]) < 0:
			return {"ok": false, "error": "spectacle state lacks a subject for a built visual"}
	_state = p_state
	_spectators_idle = false
	present(0.0)
	return {"ok": true, "error": ""}


## Poses every visual from the shared state. `p_offset_s` (zero or up to one
## tick negative) interpolates inside the last committed tick; it is the same
## for every camera because this runs once per world.
func present(p_offset_s: float = 0.0) -> void:
	if _state == null:
		return
	if _aircraft_index >= 0:
		_present_aircraft(_state.run_elapsed_s(_aircraft_index, p_offset_s), _state.run_duration_s(_aircraft_index))
	if _flags_index >= 0:
		_present_flags(_state.phase_at(_flags_index, p_offset_s))
	if _sailboats_index >= 0:
		_present_sailboats(_state.phase_at(_sailboats_index, p_offset_s))
	if _spectators_index >= 0:
		_present_spectators(_state.run_elapsed_s(_spectators_index, p_offset_s), _state.run_duration_s(_spectators_index))


func aircraft_node() -> Node3D:
	return _aircraft


func aircraft_path() -> Array[Vector3]:
	return [_aircraft_start, _aircraft_end]


func sailboat_nodes() -> Array[Node3D]:
	return _boats.duplicate()


func regatta() -> Dictionary:
	return _regatta.duplicate(true)


## Every flag segment's transform, for tests.
func flag_segment_transforms() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	if _flag_mesh != null:
		for index in range(_flag_mesh.multimesh.instance_count):
			out.append(_flag_mesh.multimesh.get_instance_transform(index))
	return out


## Every spectator torso transform, for tests.
## Each spectator's standing place, as built. Unlike the MultiMesh readers
## above and below, this does not depend on the renderer: the headless dummy
## renderer stores no instance transforms.
func spectator_bases() -> Array[Transform3D]:
	return _spectator_bases.duplicate()


## The baked tree positions and scales the flags and spectators avoided.
func trees() -> Array[Vector4]:
	return _trees.duplicate()


func spectator_transforms() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	if _torsos != null:
		for index in range(_torsos.multimesh.instance_count):
			out.append(_torsos.multimesh.get_instance_transform(index))
	return out


## Pose sample at a station: position, horizontal forward and horizontal left.
static func frame_at(p_frames: Frames.FrameTable, p_station_s: float) -> Dictionary:
	var spacing := p_frames.sample_spacing_m
	var index := clampi(int(floor(p_station_s / spacing)), 0, p_frames.frame_count - 2)
	var a := p_frames.frame(index)
	var b := p_frames.frame(index + 1)
	var t := clampf((p_station_s - float(a["s"])) / (float(b["s"]) - float(a["s"])), 0.0, 1.0)
	var forward: Vector3 = (a["forward"] as Vector3).lerp(b["forward"], t)
	var flat := Vector3(forward.x, 0.0, forward.z).normalized()
	return {
		"position": (a["position"] as Vector3).lerp(b["position"], t),
		"forward": flat,
		"left": Vector3.UP.cross(flat),
		"width_m": lerpf(float(a["width_m"]), float(b["width_m"]), t),
	}


func _build_aircraft(p_record: Dictionary, p_frames: Frames.FrameTable) -> Dictionary:
	var to_s := float(p_record["to_s"])
	var crossing_s := to_s - AIRCRAFT_CROSSING_BEFORE_END_M
	if crossing_s - AIRCRAFT_DRIFT_M * 0.5 < float(p_record["from_s"]):
		return {"ok": false, "error": "range is too short for the crossing"}
	var anchor := frame_at(p_frames, crossing_s)
	var clearance := float(p_record["clearance_m"])
	var forward: Vector3 = anchor["forward"]
	var left: Vector3 = anchor["left"]
	var center: Vector3 = anchor["position"]
	var altitude := center.y + clearance + AIRCRAFT_UNDERSIDE_M * AIRCRAFT_SCALE
	_aircraft_start = center + forward * (AIRCRAFT_DRIFT_M * 0.5) - left * AIRCRAFT_LATERAL_REACH_M
	_aircraft_end = center - forward * (AIRCRAFT_DRIFT_M * 0.5) + left * AIRCRAFT_LATERAL_REACH_M
	_aircraft_start.y = altitude
	_aircraft_end.y = altitude
	_aircraft = Node3D.new()
	_aircraft.name = "AircraftCrossing"
	_aircraft.set_meta(&"spectacle_id", AIRCRAFT_ID)
	_aircraft.visible = false
	add_child(_aircraft)
	var body := MeshInstance3D.new()
	body.name = "Airframe"
	body.mesh = _aircraft_mesh()
	body.scale = Vector3.ONE * AIRCRAFT_SCALE
	_aircraft.add_child(body)
	_propeller = MeshInstance3D.new()
	_propeller.name = "Propeller"
	_propeller.mesh = _propeller_mesh()
	_propeller.scale = Vector3.ONE * AIRCRAFT_SCALE
	_propeller.position = Vector3(0.0, 0.0, -4.95) * AIRCRAFT_SCALE
	_aircraft.add_child(_propeller)
	_aircraft.basis = Basis.looking_at(_aircraft_end - _aircraft_start, Vector3.UP)
	_aircraft.position = _aircraft_start
	return {"ok": true, "path_start": _aircraft_start, "path_end": _aircraft_end, "crossing_s": crossing_s,
		"path_length_m": _aircraft_start.distance_to(_aircraft_end),
		"underside_above_crossing_road_m": altitude - AIRCRAFT_UNDERSIDE_M * AIRCRAFT_SCALE - center.y,
		"triangles": _triangles(body.mesh) + _triangles(_propeller.mesh)}


func _present_aircraft(p_elapsed_s: float, p_duration_s: float) -> void:
	var running := p_elapsed_s >= 0.0
	_aircraft.visible = running
	if not running:
		return
	var t := clampf(p_elapsed_s / p_duration_s, 0.0, 1.0)
	_aircraft.position = _aircraft_start.lerp(_aircraft_end, t)
	_propeller.rotation.z = fposmod(p_elapsed_s * PROPELLER_TURNS_PER_S, 1.0) * TAU


func _build_flags(p_record: Dictionary, p_frames: Frames.FrameTable, p_lateral_m: float) -> Dictionary:
	var from_s := float(p_record["from_s"])
	var to_s := float(p_record["to_s"])
	var count := maxi(2, int(floor((to_s - from_s) / FLAG_SPACING_M)) + 1)
	var poles := SurfaceTool.new()
	poles.begin(Mesh.PRIMITIVE_TRIANGLES)
	var colors: Array[Color] = []
	var moved := 0
	var skipped := 0
	for index in range(count):
		var planned := lerpf(from_s, to_s, float(index) / float(count - 1))
		var station := planned
		var frame := {}
		var base := Vector3.ZERO
		var clear := false
		# Try the planned station, then alternate 1 m steps either way.
		for step in range(int(FLAG_MAX_SHIFT_M) * 2 + 1):
			var shift := floorf(float(step + 1) * 0.5) * (1.0 if step % 2 == 1 else -1.0)
			station = clampf(planned + shift, from_s, to_s)
			frame = frame_at(p_frames, station)
			base = frame["position"] + (frame["left"] as Vector3) * p_lateral_m
			if _clear_of_trees(base, 0.15):
				clear = true
				break
		if not clear:
			skipped += 1
			continue
		if station != planned:
			moved += 1
		var pole := CylinderMesh.new()
		pole.top_radius = 0.09
		pole.bottom_radius = 0.13
		pole.height = POLE_HEIGHT_M + POLE_FOOTING_M
		pole.radial_segments = 6
		pole.rings = 0
		poles.append_from(pole, 0, Transform3D(Basis.IDENTITY,
			base + Vector3.UP * ((POLE_HEIGHT_M - POLE_FOOTING_M) * 0.5)))
		var finial := SphereMesh.new()
		finial.radius = 0.17
		finial.height = 0.34
		finial.radial_segments = 6
		finial.rings = 3
		poles.append_from(finial, 0, Transform3D(Basis.IDENTITY, base + Vector3.UP * (POLE_HEIGHT_M + 0.12)))
		_flag_hinges.append(base + Vector3.UP * (POLE_HEIGHT_M - 0.35 - FLAG_HEIGHT_M * 0.5))
		var away: Vector3 = frame["left"]
		_flag_yaws.append(atan2(-away.z, away.x))
		for _segment in range(FLAG_SEGMENTS):
			colors.append(FLAG_COLORS[index % FLAG_COLORS.size()])
	if _flag_hinges.size() < 2:
		return {"ok": false, "error": "trees leave room for fewer than two flag poles"}
	var pole_material := _material(CREAM)
	poles.set_material(pole_material)
	var pole_instance := MeshInstance3D.new()
	pole_instance.name = "FlagPoles"
	pole_instance.mesh = poles.commit()
	add_child(pole_instance)
	_flag_mesh = _multimesh_instance("MarinaFlags", _flag_segment_mesh(), colors)
	_present_flags(0.0)
	return {"ok": true, "poles": _flag_hinges.size(), "poles_moved_for_trees": moved, "poles_left_out_for_trees": skipped,
		"segments": colors.size(), "lateral_offset_m": p_lateral_m,
		"triangles": _triangles(pole_instance.mesh) + _triangles(_flag_mesh.multimesh.mesh) * colors.size()}


## Each segment hangs from the previous segment's free edge. Segment yaw is
## the pole's streaming direction plus the summed swings of the segments
## nearer the pole, so the flag stays attached while the wave travels out.
func _present_flags(p_phase: float) -> void:
	var multimesh := _flag_mesh.multimesh
	for flag in range(_flag_hinges.size()):
		var hinge := _flag_hinges[flag]
		var yaw := _flag_yaws[flag]
		var offset := float(flag) * 0.37
		for segment in range(FLAG_SEGMENTS):
			yaw += deg_to_rad(FLAG_SEGMENT_SWING_DEG[segment]) * sin(TAU * (p_phase + offset - FLAG_SEGMENT_LAG * float(segment)))
			var basis := Basis(Vector3.UP, yaw)
			multimesh.set_instance_transform(flag * FLAG_SEGMENTS + segment, Transform3D(basis, hinge))
			hinge += basis.x * FLAG_SEGMENT_LENGTH_M


func _build_sailboats(p_record: Dictionary, p_frames: Frames.FrameTable, p_lateral_m: float,
		p_resolution: Dictionary) -> Dictionary:
	var waterline := _sea_level_for(SAILBOATS_ID, p_resolution, p_frames)
	if not bool(waterline["ok"]):
		return waterline
	var start := frame_at(p_frames, float(p_record["from_s"]))
	var finish := frame_at(p_frames, float(p_record["to_s"]))
	var inner_a: Vector3 = start["position"] + (start["left"] as Vector3) * p_lateral_m
	var inner_b: Vector3 = finish["position"] + (finish["left"] as Vector3) * p_lateral_m
	inner_a.y = float(waterline["y"])
	inner_b.y = inner_a.y
	# Seaward is the side of the inner leg away from the road start point.
	var seaward := Vector3.UP.cross((inner_b - inner_a).normalized())
	if seaward.dot(inner_a - (start["position"] as Vector3)) < 0.0:
		seaward = -seaward
	# Keep the whole loop, turns included, inside the sea vista's water.
	var water: Transform3D = waterline["water"]
	var half: Vector2 = waterline["half_extent"]
	var to_water := water.affine_inverse()
	var reach := REGATTA_LANE_SPACING_M * 0.5 + REGATTA_WATER_MARGIN_M
	var limit_z := half.y - reach
	var local_a := to_water * inner_a
	var local_b := to_water * inner_b
	var direction_z := signf(local_b.z - local_a.z)
	local_a.z = clampf(local_a.z, -limit_z, limit_z)
	local_b.z = clampf(local_b.z, -limit_z, limit_z)
	inner_a = water * local_a
	inner_b = water * local_b
	inner_a.y = float(waterline["y"])
	inner_b.y = inner_a.y
	var leg := inner_b - inner_a
	if leg.length() < REGATTA_LANE_SPACING_M or signf(local_b.z - local_a.z) != direction_z:
		return {"ok": false, "error": "the sea vista leaves too little water for a regatta loop"}
	for corner: Vector3 in [inner_a, inner_b, inner_a + seaward * REGATTA_LANE_SPACING_M, inner_b + seaward * REGATTA_LANE_SPACING_M]:
		if absf((to_water * corner).x) > half.x - REGATTA_WATER_MARGIN_M:
			return {"ok": false, "error": "the regatta lanes leave the sea vista's water"}
	_regatta = {
		"inner_a": inner_a, "inner_b": inner_b,
		"outer_a": inner_a + seaward * REGATTA_LANE_SPACING_M,
		"outer_b": inner_b + seaward * REGATTA_LANE_SPACING_M,
		"seaward": seaward, "radius_m": REGATTA_LANE_SPACING_M * 0.5,
		"leg_m": leg.length(),
	}
	var loop_m := 2.0 * leg.length() + PI * REGATTA_LANE_SPACING_M
	_regatta["loop_m"] = loop_m
	var triangles := 0
	for index in range(SAILBOAT_COUNT):
		var boat := MeshInstance3D.new()
		boat.name = "Sailboat%d" % (index + 1)
		boat.mesh = _sailboat_mesh(SAIL_COLORS[index % SAIL_COLORS.size()])
		boat.scale = Vector3.ONE * SAILBOAT_SCALE
		add_child(boat)
		_boats.append(boat)
		triangles += _triangles(boat.mesh)
	_present_sailboats(0.0)
	return {"ok": true, "boats": SAILBOAT_COUNT, "waterline_y": inner_a.y, "loop_m": loop_m,
		"speed_m_s": loop_m / float(p_record["period_s"]), "lateral_offset_m": p_lateral_m,
		"sea_vista_id": waterline["landmark_id"], "triangles": triangles}


## Position and heading on the regatta loop at a fraction of one lap.
func regatta_pose(p_fraction: float) -> Dictionary:
	var leg: float = _regatta["leg_m"]
	var radius: float = _regatta["radius_m"]
	var loop: float = _regatta["loop_m"]
	var along := fposmod(p_fraction, 1.0) * loop
	var direction: Vector3 = ((_regatta["inner_b"] as Vector3) - (_regatta["inner_a"] as Vector3)).normalized()
	var seaward: Vector3 = _regatta["seaward"]
	var turn := PI * radius
	if along < leg:
		return {"position": (_regatta["inner_a"] as Vector3) + direction * along, "heading": direction}
	along -= leg
	if along < turn:
		var angle := along / radius
		var center: Vector3 = (_regatta["inner_b"] as Vector3) + seaward * radius
		return {"position": center - seaward * radius * cos(angle) + direction * radius * sin(angle),
			"heading": (seaward * sin(angle) + direction * cos(angle)).normalized()}
	along -= turn
	if along < leg:
		return {"position": (_regatta["outer_b"] as Vector3) - direction * along, "heading": -direction}
	along -= leg
	var back := along / radius
	var start_center: Vector3 = (_regatta["inner_a"] as Vector3) + seaward * radius
	return {"position": start_center + seaward * radius * cos(back) - direction * radius * sin(back),
		"heading": (-seaward * sin(back) - direction * cos(back)).normalized()}


func _present_sailboats(p_phase: float) -> void:
	for index in range(_boats.size()):
		var fraction := p_phase + float(index) / float(_boats.size())
		var pose := regatta_pose(fraction)
		var heading: Vector3 = pose["heading"]
		var basis := Basis.looking_at(heading, Vector3.UP)
		basis = basis * Basis(Vector3.BACK, deg_to_rad(SAILBOAT_HEEL_DEG))
		var bob := SAILBOAT_BOB_M * sin(TAU * (fraction * 7.0))
		_boats[index].transform = Transform3D(basis.scaled(Vector3.ONE * SAILBOAT_SCALE), (pose["position"] as Vector3) + Vector3.UP * bob)


func _build_spectators(p_record: Dictionary, p_frames: Frames.FrameTable, p_lateral_m: float) -> Dictionary:
	var from_s := float(p_record["from_s"])
	var to_s := float(p_record["to_s"])
	var per_row := maxi(2, int(floor((to_s - from_s - SPECTATOR_SPACING_M) / SPECTATOR_SPACING_M)) + 1)
	var stand := SurfaceTool.new()
	stand.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shirts: Array[Color] = []
	var heads: Array[Color] = []
	var left_out := 0
	for row in range(SPECTATOR_ROWS):
		var depth := p_lateral_m + SPECTATOR_ROW_DEPTH_M * (float(row) + 0.5)
		var rise := SPECTATOR_ROW_RISE_M * float(row + 1)
		for index in range(per_row):
			var station := from_s + SPECTATOR_SPACING_M * (float(index) + 0.5 + 0.5 * float(row % 2))
			station = minf(station, to_s - SPECTATOR_SPACING_M * 0.25)
			var frame := frame_at(p_frames, station)
			var left: Vector3 = frame["left"]
			var floor_at: Vector3 = frame["position"] + left * depth + Vector3.UP * rise
			if not _clear_of_trees(floor_at, 0.35):
				left_out += 1
				continue
			# Face the road: local -Z points back across the stand towards it.
			var facing := Basis.looking_at(-left, Vector3.UP)
			var turn := deg_to_rad(12.0 * sin(float(index * 7 + row * 3)))
			_spectator_bases.append(Transform3D(facing * Basis(Vector3.UP, turn), floor_at))
			var seed := index * 5 + row * 11
			shirts.append(SHIRT_COLORS[seed % SHIRT_COLORS.size()])
			heads.append(HEAD_TONES[(seed / 2) % HEAD_TONES.size()])
		# One stand tier per row, built along the range from the road frames.
		var segments := maxi(1, int(ceil((to_s - from_s) / 8.0)))
		for segment in range(segments):
			var s0 := lerpf(from_s, to_s, float(segment) / float(segments))
			var s1 := lerpf(from_s, to_s, float(segment + 1) / float(segments))
			var mid := frame_at(p_frames, (s0 + s1) * 0.5)
			var mid_left: Vector3 = mid["left"]
			var tier := BoxMesh.new()
			var tier_height := rise + 1.0
			tier.size = Vector3(SPECTATOR_ROW_DEPTH_M, tier_height, s1 - s0 + 0.05)
			var basis := Basis.looking_at(mid["forward"], Vector3.UP)
			var center: Vector3 = mid["position"] + mid_left * (depth) + Vector3.UP * (rise - tier_height * 0.5)
			stand.append_from(tier, 0, Transform3D(basis, center))
	var stand_instance := MeshInstance3D.new()
	stand_instance.name = "SpectatorStand"
	stand.set_material(_material(STONE))
	stand_instance.mesh = stand.commit()
	add_child(stand_instance)
	_torsos = _multimesh_instance("SpectatorTorsos", _torso_mesh(), shirts)
	_heads = _multimesh_instance("SpectatorHeads", _head_mesh(), heads)
	_arms = _multimesh_instance("SpectatorArms", _arms_mesh(), shirts)
	_spectators_idle = false
	_present_spectators(-1.0, 1.0)
	var figure_triangles := _triangles(_torsos.multimesh.mesh) + _triangles(_heads.multimesh.mesh) + _triangles(_arms.multimesh.mesh)
	if _spectator_bases.is_empty():
		return {"ok": false, "error": "trees leave no room for spectators"}
	return {"ok": true, "spectators": _spectator_bases.size(), "places_left_out_for_trees": left_out, "rows": SPECTATOR_ROWS,
		"lateral_offset_m": p_lateral_m,
		"triangles": _triangles(stand_instance.mesh) + figure_triangles * _spectator_bases.size()}


## Idle figures stand still; a run ramps a jump and arm raise in and out.
func _present_spectators(p_elapsed_s: float, p_duration_s: float) -> void:
	var idle := p_elapsed_s < 0.0
	if idle and _spectators_idle:
		return
	_spectators_idle = idle
	var envelope := 0.0
	if not idle:
		envelope = minf(clampf(p_elapsed_s / SPECTATOR_RAMP_IN_S, 0.0, 1.0),
			clampf((p_duration_s - p_elapsed_s) / SPECTATOR_RAMP_OUT_S, 0.0, 1.0))
	for index in range(_spectator_bases.size()):
		var base := _spectator_bases[index]
		var phase := float(index % 7) / 7.0
		var beat := sin(TAU * (maxf(0.0, p_elapsed_s) * SPECTATOR_CHEER_HZ + phase))
		var body := base.translated_local(Vector3.UP * (envelope * SPECTATOR_JUMP_M * absf(beat)))
		_torsos.multimesh.set_instance_transform(index, body)
		_heads.multimesh.set_instance_transform(index, body)
		var raise := envelope * (SPECTATOR_ARMS_UP_RAD + 0.35 * beat)
		var shoulders := body.translated_local(Vector3(0.0, 1.45, 0.0))
		_arms.multimesh.set_instance_transform(index, shoulders * Transform3D(Basis(Vector3.RIGHT, raise), Vector3.ZERO))


## The water the sea_vista landmark that shares this spectacle's set piece
## stands in: the Riviera sea level and the landmark's footprint.
static func _sea_level_for(p_id: String, p_resolution: Dictionary, p_frames: Frames.FrameTable) -> Dictionary:
	var landmarks := {}
	for landmark: Dictionary in p_resolution["landmarks"]:
		landmarks[str(landmark["landmark_id"])] = landmark
	for set_piece: Dictionary in p_resolution["set_pieces"]:
		if not (set_piece["spectacle_ids"] as Array).has(p_id):
			continue
		for landmark_id: String in set_piece["landmark_ids"]:
			var landmark: Dictionary = landmarks.get(landmark_id, {})
			if str(landmark.get("kind", "")) != "sea_vista":
				continue
			# The landmark builder poses a side landmark at its resolved centre
			# and heading, at the road height of its anchor; local X faces the
			# road and local Z runs along it.
			var anchor := frame_at(p_frames, float(landmark["anchor_s"]))
			var road_y := (anchor["position"] as Vector3).y
			var center: Array = landmark["center_xz"]
			var water := Transform3D(Basis(Vector3.UP, deg_to_rad(float(landmark["heading_deg"]))),
				Vector3(float(center[0]), road_y, float(center[1])))
			return {"ok": true, "y": RivieraGeometry.SEA_LEVEL_Y_M, "landmark_id": landmark_id,
				"water": water, "half_extent": Vector2(float(landmark["across_m"]), float(landmark["along_m"])) * 0.5}
	return {"ok": false, "error": "no sea_vista landmark shares a set piece with " + p_id}


## Tree clearings for RaceWorld's Riviera bake (CourseTreeGenerator option
## `tree_clearings`): the finish spectators' side, from STAND_SIGHT_LEAD_M
## before the stand to its end. Returns {ok, clearings, error}.
static func tree_clearings(p_resolution: Variant) -> Dictionary:
	if not p_resolution is Scenery.Resolution:
		return {"ok": false, "clearings": [], "error": "expected CourseScenerySource.Resolution"}
	for record: Dictionary in (p_resolution as Scenery.Resolution).to_dictionary()["spectacles"]:
		if str(record["spectacle_id"]) != SPECTATORS_ID:
			continue
		var clearing := {"from_s": maxf(0.0, float(record["from_s"]) - STAND_SIGHT_LEAD_M),
			"to_s": float(record["to_s"]), "side": str(record["side"])}
		return {"ok": true, "clearings": [clearing], "error": ""}
	return {"ok": false, "clearings": [], "error": "missing " + SPECTATORS_ID}


## Base position and uniform scale (x, y, z, scale) of every baked tree, from
## the CourseSceneBaker scene RaceWorld instantiates.
static func tree_obstacles(p_scene: CourseSceneBaker.SceneDescription) -> Array[Vector4]:
	var out: Array[Vector4] = []
	if p_scene == null:
		return out
	var element: CourseGeneratorElement = p_scene.elements.get(CourseSceneBaker.ELEMENT_KEY_TREE)
	if element == null:
		return out
	for instance: Dictionary in element.instances:
		var transform: Transform3D = instance["transform"]
		out.append(Vector4(transform.origin.x, transform.origin.y, transform.origin.z, transform.basis.get_scale().x))
	return out


## True when a point of the given plan radius stays outside every tree canopy.
func _clear_of_trees(p_point: Vector3, p_radius: float) -> bool:
	for tree in _trees:
		var reach := TREE_CANOPY_RADIUS_M * tree.w + TREE_CLEARANCE_M + p_radius
		if Vector2(p_point.x - tree.x, p_point.z - tree.z).length_squared() < reach * reach:
			return false
	return true


func _multimesh_instance(p_name: String, p_mesh: Mesh, p_colors: Array[Color]) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = p_mesh
	multimesh.instance_count = p_colors.size()
	for index in range(p_colors.size()):
		multimesh.set_instance_color(index, p_colors[index])
	var instance := MultiMeshInstance3D.new()
	instance.name = p_name
	instance.multimesh = multimesh
	add_child(instance)
	return instance


static func _material(p_color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = p_color
	material.roughness = 0.9
	return material


## White albedo tinted by vertex colour times MultiMesh instance colour.
static func _tinted_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.9
	return material


## Appends one primitive in a flat vertex colour.
static func _append(p_tool: SurfaceTool, p_mesh: PrimitiveMesh, p_transform: Transform3D, p_color: Color) -> void:
	var arrays := p_mesh.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normal_basis := p_transform.basis.inverse().transposed()
	for index in indices:
		p_tool.set_color(p_color)
		p_tool.set_normal((normal_basis * normals[index]).normalized())
		p_tool.add_vertex(p_transform * vertices[index])


static func _box(p_size: Vector3) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = p_size
	return box


static func _cone(p_bottom: float, p_top: float, p_height: float, p_segments: int = 8) -> CylinderMesh:
	var cone := CylinderMesh.new()
	cone.bottom_radius = p_bottom
	cone.top_radius = p_top
	cone.height = p_height
	cone.radial_segments = p_segments
	cone.rings = 0
	return cone


## Original small high-wing aircraft, nose along local -Z, about 12 m span.
static func _aircraft_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along_z := Basis(Vector3.RIGHT, -PI * 0.5)
	_append(tool, _box(Vector3(1.3, 1.45, 5.6)), Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.6)), CREAM)
	_append(tool, _cone(0.68, 0.36, 1.5), Transform3D(along_z, Vector3(0, -0.05, -4.15)), CREAM)
	_append(tool, _cone(0.7, 0.2, 3.4), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.1, 3.8)), CREAM)
	_append(tool, _box(Vector3(1.34, 0.32, 5.6)), Transform3D(Basis.IDENTITY, Vector3(0, -0.15, -0.6)), CORAL)
	_append(tool, _box(Vector3(1.1, 0.62, 1.9)), Transform3D(Basis.IDENTITY, Vector3(0, 0.88, -1.5)), GLASS)
	_append(tool, _box(Vector3(12.4, 0.2, 1.85)), Transform3D(Basis.IDENTITY, Vector3(0, 0.84, -1.1)), CORAL)
	for side in [-1.0, 1.0]:
		_append(tool, _box(Vector3(0.6, 0.22, 1.9)), Transform3D(Basis.IDENTITY, Vector3(side * 6.4, 0.84, -1.1)), CREAM)
		var strut := Basis(Vector3.BACK, side * 0.62)
		_append(tool, _box(Vector3(0.1, 2.0, 0.14)), Transform3D(strut, Vector3(side * 1.25, 0.05, -1.0)), DARK)
		_append(tool, _box(Vector3(0.1, 0.9, 0.12)), Transform3D(Basis(Vector3.BACK, side * 0.35), Vector3(side * 0.7, -0.95, -1.5)), DARK)
		_append(tool, _cone(0.27, 0.27, 0.16, 8), Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(side * 0.95, -1.18, -1.5)), DARK)
	_append(tool, _box(Vector3(4.3, 0.14, 1.15)), Transform3D(Basis.IDENTITY, Vector3(0, 0.2, 5.0)), CORAL)
	_append(tool, _box(Vector3(0.14, 1.75, 1.35)), Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3(0, 1.0, 5.05)), TURQUOISE)
	_append(tool, _cone(0.14, 0.14, 0.12, 6), Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0, -0.6, 5.2)), DARK)
	tool.set_material(_tinted_material())
	return tool.commit()


## Spinner and two blades in the propeller disc (local XY), spun about Z.
static func _propeller_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append(tool, _cone(0.3, 0.05, 0.55, 8), Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -0.1)), CORAL)
	_append(tool, _box(Vector3(0.2, 2.5, 0.06)), Transform3D(Basis(Vector3.BACK, 0.1), Vector3.ZERO), DARK)
	tool.set_material(_tinted_material())
	return tool.commit()


## One flag segment: its hinge edge at the local origin, extending along +X.
static func _flag_segment_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append(tool, _box(Vector3(FLAG_SEGMENT_LENGTH_M + 0.02, FLAG_HEIGHT_M, 0.05)),
		Transform3D(Basis.IDENTITY, Vector3(FLAG_SEGMENT_LENGTH_M * 0.5, 0, 0)), Color.WHITE)
	tool.set_material(_tinted_material())
	return tool.commit()


## Original small sailboat: hull, cabin, mast, mainsail and jib; bow along -Z.
static func _sailboat_mesh(p_sail: Color) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append(tool, _box(Vector3(2.6, 1.1, 7.0)), Transform3D(Basis.IDENTITY, Vector3(0, 0.25, 0.6)), CREAM)
	var bow := PrismMesh.new()
	bow.size = Vector3(2.6, 2.4, 1.1)
	_append(tool, bow, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.25, -4.1)), CREAM)
	_append(tool, _box(Vector3(2.66, 0.22, 7.0)), Transform3D(Basis.IDENTITY, Vector3(0, -0.2, 0.6)), DARK)
	_append(tool, _box(Vector3(1.6, 0.6, 2.4)), Transform3D(Basis.IDENTITY, Vector3(0, 1.05, 0.9)), STONE)
	_append(tool, _cone(0.1, 0.07, 13.0, 6), Transform3D(Basis.IDENTITY, Vector3(0, 7.2, -0.6)), DARK)
	var main := PrismMesh.new()
	main.left_to_right = 1.0
	main.size = Vector3(4.6, 11.2, 0.08)
	_append(tool, main, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 7.0, 1.7)), p_sail)
	var jib := PrismMesh.new()
	jib.left_to_right = 0.0
	jib.size = Vector3(3.2, 9.0, 0.08)
	_append(tool, jib, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 5.9, -2.25)), CREAM if p_sail != CREAM else CORAL)
	tool.set_material(_tinted_material())
	return tool.commit()


## Spectator torso: shirt-coloured by the instance colour.
static func _torso_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append(tool, _box(Vector3(0.58, 0.72, 0.34)), Transform3D(Basis.IDENTITY, Vector3(0, 1.17, 0)), Color.WHITE)
	tool.set_material(_tinted_material())
	return tool.commit()


## Head tinted by the instance colour; legs stay dark under any tint.
static func _head_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append(tool, _box(Vector3(0.34, 0.36, 0.34)), Transform3D(Basis.IDENTITY, Vector3(0, 1.74, 0)), Color.WHITE)
	_append(tool, _box(Vector3(0.5, 0.82, 0.3)), Transform3D(Basis.IDENTITY, Vector3(0, 0.41, 0)), Color("#2a3140"))
	tool.set_material(_tinted_material())
	return tool.commit()


## Both arms hang from a shoulder pivot at the local origin.
static func _arms_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		_append(tool, _box(Vector3(0.15, 0.68, 0.15)), Transform3D(Basis.IDENTITY, Vector3(side * 0.37, -0.32, 0)), Color.WHITE)
	tool.set_material(_tinted_material())
	return tool.commit()


static func _authored(p_records: Array, p_id: String) -> Dictionary:
	for record: Dictionary in p_records:
		if str(record.get("spectacle_id", "")) == p_id:
			return record
	return {}


static func _triangles(p_mesh: Mesh) -> int:
	var total := 0
	for surface in range(p_mesh.get_surface_count()):
		var arrays := p_mesh.surface_get_arrays(surface)
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]
		var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() if indices == null \
			else (indices as PackedInt32Array).size()
		total += count / 3
	return total


static func _refuse(p_error: String) -> Dictionary:
	return {"ok": false, "root": null, "summary": {}, "error": p_error}
