class_name CourseBridgeGenerator
extends RefCounted

## Deterministic bridge generator for an open or closed
## `RoadTransportFrame.FrameTable`.
##
## This is the bounded M2.4 bridge slice. It finds maximal contiguous ranges
## of frames that are bridge-eligible and emits a deck box ribbon under the
## road plus instanced piers down to a documented surrounding-terrain reference
## plane. It builds no `ArrayMesh`, collision, materials, scene nodes, clock or
## RNG, and it does not claim M2.4 or milestone acceptance.
##
## Eligibility. A frame is bridge-eligible when its `section_id` is in the
## explicit `bridge_section_ids` allowlist, or, when that list is empty, when a
## case-insensitive `bridge`, `viaduct` or `flyover` substring appears in its
## `section_id` or `surface_id`, or when its elevation is at least
## `bridge_min_clearance_m` above the `terrain_reference_y_m` reference plane.
## The reference plane is a documented generator input because the frame table
## carries no surrounding-terrain surface; it is not a measured terrain model.
##
## Deck. For each run the deck is a closed box ribbon whose top sits
## `deck_top_offset_m` below the frame elevation, whose thickness is
## `deck_thickness_m`, and whose lateral half-width is `width_m/2 +
## deck_overhang_m`. It follows the frame elevation, grade and bank. The medium
## level uses every run frame; the low level uses every `low_frame_stride`-th
## frame and always includes the final frame of each run.
##
## Piers. Pier stations are exact multiples of `pier_spacing_m` from the run
## start, plus the run end. Each station places two rectangular piers at half
## the road half-width on either side of the centreline. A pier is vertical: its
## top meets the deck underside at that lateral offset and its base sits on the
## `terrain_reference_y_m` plane. A pier shorter than `pier_min_height_m` is
## skipped. The pier mesh is a unit-height box instanced with a scaled basis
## whose cross-section follows the horizontal projection of the frame axes.

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")
const CourseGeneratorShapes := preload("res://src/course/generators/course_generator_shapes.gd")

const RESULT_SCHEMA := "roadstorm.course_bridge.v1"

const OPTION_BRIDGE_SECTION_IDS := "bridge_section_ids"
const OPTION_TERRAIN_REFERENCE_Y_M := "terrain_reference_y_m"
const OPTION_BRIDGE_MIN_CLEARANCE_M := "bridge_min_clearance_m"
const OPTION_DECK_TOP_OFFSET_M := "deck_top_offset_m"
const OPTION_DECK_THICKNESS_M := "deck_thickness_m"
const OPTION_DECK_OVERHANG_M := "deck_overhang_m"
const OPTION_PIER_SPACING_M := "pier_spacing_m"
const OPTION_PIER_WIDTH_M := "pier_width_m"
const OPTION_PIER_DEPTH_M := "pier_depth_m"
const OPTION_PIER_MIN_HEIGHT_M := "pier_min_height_m"
const OPTION_LOW_FRAME_STRIDE := "low_frame_stride"
const OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M := "medium_lod_switch_distance_m"
const OPTION_MAX_DRAW_DISTANCE_M := "max_draw_distance_m"
const OPTION_KEYS: Array = [
	OPTION_BRIDGE_SECTION_IDS,
	OPTION_TERRAIN_REFERENCE_Y_M,
	OPTION_BRIDGE_MIN_CLEARANCE_M,
	OPTION_DECK_TOP_OFFSET_M,
	OPTION_DECK_THICKNESS_M,
	OPTION_DECK_OVERHANG_M,
	OPTION_PIER_SPACING_M,
	OPTION_PIER_WIDTH_M,
	OPTION_PIER_DEPTH_M,
	OPTION_PIER_MIN_HEIGHT_M,
	OPTION_LOW_FRAME_STRIDE,
	OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M,
	OPTION_MAX_DRAW_DISTANCE_M,
]

const DEFAULT_TERRAIN_REFERENCE_Y_M := 0.0
const DEFAULT_BRIDGE_MIN_CLEARANCE_M := 8.0
const DEFAULT_DECK_TOP_OFFSET_M := 0.35
const DEFAULT_DECK_THICKNESS_M := 0.6
const DEFAULT_DECK_OVERHANG_M := 1.2
const DEFAULT_PIER_SPACING_M := 24.0
const DEFAULT_PIER_WIDTH_M := 1.6
const DEFAULT_PIER_DEPTH_M := 1.2
const DEFAULT_PIER_MIN_HEIGHT_M := 0.5
const DEFAULT_LOW_FRAME_STRIDE := 4
const DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M := 120.0
const DEFAULT_MAX_DRAW_DISTANCE_M := 400.0

const STATION_EPSILON_M := 1.0e-6


## Generates the bridge deck and piers. On success returns
## `{ok:true, code:0, code_name:"none", error:"", diagnostic:<summary>,
## bridge:BridgeResult}`. `bridge.deck` and `bridge.piers` are null when no
## frame is bridge-eligible. On failure returns a structured refusal with
## `bridge:null` and no partial mesh.
static func generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary:
	var table_error := CourseGeneratorContract.validate_frame_table(p_table)
	if not table_error.is_empty():
		table_error["bridge"] = null
		return table_error
	var table: RoadTransportFrame.FrameTable = p_table

	var options_result := CourseGeneratorContract.resolve_options(
		p_options, OPTION_KEYS, _default_options()
	)
	if not bool(options_result["ok"]):
		options_result["bridge"] = null
		return options_result
	var options: Dictionary = options_result["options"]

	var section_ids_result := CourseGeneratorContract.read_string_array(
		options[OPTION_BRIDGE_SECTION_IDS], OPTION_BRIDGE_SECTION_IDS
	)
	if not bool(section_ids_result["ok"]):
		return _option_refusal(section_ids_result, OPTION_BRIDGE_SECTION_IDS)
	var section_ids: Array[String] = section_ids_result["value"]

	var reference_result := _read_finite_number(
		options[OPTION_TERRAIN_REFERENCE_Y_M], OPTION_TERRAIN_REFERENCE_Y_M
	)
	if not bool(reference_result["ok"]):
		return _option_refusal(reference_result, OPTION_TERRAIN_REFERENCE_Y_M)
	var terrain_reference_y := float(reference_result["value"])

	var clearance_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_BRIDGE_MIN_CLEARANCE_M], OPTION_BRIDGE_MIN_CLEARANCE_M
	)
	if not bool(clearance_result["ok"]):
		return _option_refusal(clearance_result, OPTION_BRIDGE_MIN_CLEARANCE_M)
	var min_clearance := float(clearance_result["value"])

	var top_offset_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_DECK_TOP_OFFSET_M], OPTION_DECK_TOP_OFFSET_M
	)
	if not bool(top_offset_result["ok"]):
		return _option_refusal(top_offset_result, OPTION_DECK_TOP_OFFSET_M)
	var deck_top_offset := float(top_offset_result["value"])

	var thickness_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_DECK_THICKNESS_M], OPTION_DECK_THICKNESS_M
	)
	if not bool(thickness_result["ok"]):
		return _option_refusal(thickness_result, OPTION_DECK_THICKNESS_M)
	var deck_thickness := float(thickness_result["value"])

	var overhang_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_DECK_OVERHANG_M], OPTION_DECK_OVERHANG_M
	)
	if not bool(overhang_result["ok"]):
		return _option_refusal(overhang_result, OPTION_DECK_OVERHANG_M)
	var deck_overhang := float(overhang_result["value"])

	var pier_spacing_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_PIER_SPACING_M], OPTION_PIER_SPACING_M
	)
	if not bool(pier_spacing_result["ok"]):
		return _option_refusal(pier_spacing_result, OPTION_PIER_SPACING_M)
	var pier_spacing := float(pier_spacing_result["value"])

	var pier_width_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_PIER_WIDTH_M], OPTION_PIER_WIDTH_M
	)
	if not bool(pier_width_result["ok"]):
		return _option_refusal(pier_width_result, OPTION_PIER_WIDTH_M)
	var pier_width := float(pier_width_result["value"])

	var pier_depth_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_PIER_DEPTH_M], OPTION_PIER_DEPTH_M
	)
	if not bool(pier_depth_result["ok"]):
		return _option_refusal(pier_depth_result, OPTION_PIER_DEPTH_M)
	var pier_depth := float(pier_depth_result["value"])

	var pier_min_height_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_PIER_MIN_HEIGHT_M], OPTION_PIER_MIN_HEIGHT_M
	)
	if not bool(pier_min_height_result["ok"]):
		return _option_refusal(pier_min_height_result, OPTION_PIER_MIN_HEIGHT_M)
	var pier_min_height := float(pier_min_height_result["value"])

	var stride_result := CourseGeneratorContract.read_positive_int(
		options[OPTION_LOW_FRAME_STRIDE], OPTION_LOW_FRAME_STRIDE
	)
	if not bool(stride_result["ok"]):
		return _option_refusal(stride_result, OPTION_LOW_FRAME_STRIDE)
	var stride := int(stride_result["value"])
	if stride < 2:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be at least 2 so the low level is a reduction" % OPTION_LOW_FRAME_STRIDE,
			{"received": stride, "minimum": 2},
			"bridge"
		)

	var switch_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M], OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M
	)
	if not bool(switch_result["ok"]):
		return _option_refusal(switch_result, OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M)
	var switch_distance := float(switch_result["value"])

	var max_draw_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_MAX_DRAW_DISTANCE_M], OPTION_MAX_DRAW_DISTANCE_M
	)
	if not bool(max_draw_result["ok"]):
		return _option_refusal(max_draw_result, OPTION_MAX_DRAW_DISTANCE_M)
	var max_draw := float(max_draw_result["value"])
	if max_draw <= switch_distance:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be greater than %s" % [
				OPTION_MAX_DRAW_DISTANCE_M, OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M
			],
			{"max_draw_distance_m": max_draw, "medium_lod_switch_distance_m": switch_distance},
			"bridge"
		)

	var runs := _find_runs(table.frames, section_ids, terrain_reference_y, min_clearance)
	var spans: Array[BridgeSpan] = []
	var pier_instances: Array[Dictionary] = []
	var pier_station_count := 0

	for run_index in range(runs.size()):
		var run_frames: Array = runs[run_index]
		if run_frames.size() < 2:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"a bridge run needs at least two frames to form a capped deck",
				{"run_index": run_index, "frame_count": run_frames.size()},
				"bridge"
			)

		var stations := _pier_stations(
			float(run_frames[0]["s"]), float(run_frames[run_frames.size() - 1]["s"]), pier_spacing
		)
		var run_pier_count := 0
		for station in stations:
			var pose := _pose_at_station(run_frames, float(station))
			if pose.is_empty():
				return _refuse(
					CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
					"a bridge pier station could not be interpolated",
					{"run_index": run_index, "station_s": float(station)},
					"bridge"
				)
			var deck_bottom: Vector3 = (pose["position"] as Vector3) \
				- (pose["up"] as Vector3) * (deck_top_offset + deck_thickness)
			for side in [-1.0, 1.0]:
				var side_value := float(side)
				var lateral := side_value * float(pose["half_width"]) * 0.5
				var pier_top: Vector3 = deck_bottom + (pose["right"] as Vector3) * lateral
				var height := pier_top.y - terrain_reference_y
				if not is_finite(height) or height < pier_min_height:
					continue
				# A pier is vertical: its top meets the deck underside at the lateral
				# offset and its base sits on the terrain reference plane. The cross
				# section follows the horizontal projection of the frame axes.
				var base := Vector3(pier_top.x, terrain_reference_y, pier_top.z)
				var axis_x := (pose["right"] as Vector3) - Vector3.UP * (pose["right"] as Vector3).y
				if axis_x.length_squared() < 1.0e-12:
					continue
				axis_x = axis_x.normalized()
				var axis_z := axis_x.cross(Vector3.UP).normalized()
				var basis := Basis(axis_x, Vector3.UP * height, axis_z)
				pier_instances.append({
					"transform": Transform3D(basis, base),
					"variation": 0,
				})
				run_pier_count += 1
		pier_station_count += stations.size()

		var span := BridgeSpan.new()
		span._run_index = run_index
		span._start_frame_index = int(run_frames[0]["index"])
		span._end_frame_index = int(run_frames[run_frames.size() - 1]["index"])
		span._start_s = float(run_frames[0]["s"])
		span._end_s = float(run_frames[run_frames.size() - 1]["s"])
		span._frame_count = run_frames.size()
		span._pier_count = run_pier_count
		span._pier_stations = stations.duplicate()
		spans.append(span)

	var deck_element := _build_deck_element(
		runs, stride, deck_top_offset, deck_thickness, deck_overhang, switch_distance, max_draw
	)
	if deck_element == null and not runs.is_empty():
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the bridge deck element descriptor is inconsistent",
			{"span_count": spans.size()},
			"bridge"
		)

	var piers_element: CourseGeneratorElement = null
	if not pier_instances.is_empty():
		var pier_mesh := _build_pier_mesh(pier_width, pier_depth)
		if pier_mesh == null:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"the bridge pier mesh produced invalid mesh data",
				{},
				"bridge"
			)
		piers_element = CourseGeneratorElement.make(
			"bridge_piers",
			"bridge_pier",
			[pier_mesh],
			["medium"],
			[max_draw],
			max_draw,
			pier_instances
		)
		if piers_element == null:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"the bridge piers element descriptor is inconsistent",
				{"instance_count": pier_instances.size()},
				"bridge"
			)

	var result := BridgeResult.new()
	result._deck = deck_element
	result._piers = piers_element
	result._spans = spans
	result._terrain_reference_y_m = terrain_reference_y
	result._bridge_min_clearance_m = min_clearance
	result._bridge_section_ids = section_ids
	result._deck_top_offset_m = deck_top_offset
	result._deck_thickness_m = deck_thickness
	result._deck_overhang_m = deck_overhang
	result._pier_spacing_m = pier_spacing
	result._pier_width_m = pier_width
	result._pier_depth_m = pier_depth
	result._pier_min_height_m = pier_min_height
	result._pier_station_count = pier_station_count
	result._pier_instance_count = pier_instances.size()
	result._low_frame_stride = stride
	result._frame_count = table.frame_count
	result._closed = table.closed
	return {
		"ok": true,
		"code": CourseGeneratorContract.Refusal.NONE,
		"code_name": CourseGeneratorContract.refusal_name(CourseGeneratorContract.Refusal.NONE),
		"error": "",
		"diagnostic": result.summary(),
		"bridge": result,
	}


# --- Construction -------------------------------------------------------------


static func _find_runs(
	p_frames: Array,
	p_section_ids: Array[String],
	p_reference_y: float,
	p_min_clearance: float
) -> Array:
	var runs: Array = []
	var current: Array = []
	for frame in p_frames:
		if _is_bridge_frame(frame, p_section_ids, p_reference_y, p_min_clearance):
			current.append(frame)
		else:
			if not current.is_empty():
				runs.append(current)
				current = []
	if not current.is_empty():
		runs.append(current)
	return runs


static func _is_bridge_frame(
	p_frame: Dictionary,
	p_section_ids: Array[String],
	p_reference_y: float,
	p_min_clearance: float
) -> bool:
	if not p_section_ids.is_empty():
		return p_section_ids.has(str(p_frame["section_id"]))
	var section := str(p_frame["section_id"]).to_lower()
	var surface := str(p_frame["surface_id"]).to_lower()
	for token in ["bridge", "viaduct", "flyover"]:
		if section.contains(token) or surface.contains(token):
			return true
	return float((p_frame["position"] as Vector3).y) - p_reference_y >= p_min_clearance


static func _select_rows(p_frames: Array, p_stride: int) -> Array:
	if p_stride <= 1:
		return p_frames.duplicate()
	var selected: Array = []
	for index in range(0, p_frames.size(), p_stride):
		selected.append(p_frames[index])
	if selected.is_empty() or selected[selected.size() - 1] != p_frames[p_frames.size() - 1]:
		selected.append(p_frames[p_frames.size() - 1])
	return selected


static func _pose_at_station(p_frames: Array, p_s: float) -> Dictionary:
	if p_frames.is_empty():
		return {}
	var count := p_frames.size()
	if p_s <= float(p_frames[0]["s"]):
		return _pose_from_frame(p_frames[0])
	if p_s >= float(p_frames[count - 1]["s"]):
		return _pose_from_frame(p_frames[count - 1])
	var index := 0
	while index < count - 2 and float(p_frames[index + 1]["s"]) < p_s:
		index += 1
	var a: Dictionary = p_frames[index]
	var b: Dictionary = p_frames[index + 1]
	var span := float(b["s"]) - float(a["s"])
	var t := 0.0 if span <= 0.0 else (p_s - float(a["s"])) / span
	var forward: Vector3 = (a["forward"] as Vector3).lerp(b["forward"], t)
	if forward.length_squared() <= 1.0e-12:
		return {}
	forward = forward.normalized()
	var right_guess: Vector3 = (a["right"] as Vector3).lerp(b["right"], t)
	var right := right_guess - forward * right_guess.dot(forward)
	if right.length_squared() <= 1.0e-12:
		return {}
	right = right.normalized()
	var up := right.cross(forward).normalized()
	right = forward.cross(up).normalized()
	return {
		"position": (a["position"] as Vector3).lerp(b["position"], t),
		"forward": forward,
		"right": right,
		"up": up,
		"half_width": lerpf(float(a["width_m"]), float(b["width_m"]), t) * 0.5,
	}


static func _pose_from_frame(p_frame: Dictionary) -> Dictionary:
	return {
		"position": p_frame["position"],
		"forward": p_frame["forward"],
		"right": p_frame["right"],
		"up": p_frame["up"],
		"half_width": float(p_frame["width_m"]) * 0.5,
	}


static func _pier_stations(p_start_s: float, p_end_s: float, p_spacing: float) -> Array[float]:
	var stations: Array[float] = []
	if p_end_s <= p_start_s:
		return stations
	var count := int(floor((p_end_s - p_start_s) / p_spacing + 1.0e-9))
	for index in range(count + 1):
		stations.append(p_start_s + float(index) * p_spacing)
	if stations.is_empty() or float(stations[stations.size() - 1]) < p_end_s - STATION_EPSILON_M:
		stations.append(p_end_s)
	return stations


# --- Deck mesh ---------------------------------------------------------------


## Builds the two-level deck element. Each run contributes a capped box ribbon
## to both levels; the medium level uses every run frame and the low level uses
## the strided row subset. Returns null when a run has fewer than two frames or
## a builder rejects the data.
static func _build_deck_element(
	p_runs: Array,
	p_stride: int,
	p_top_offset: float,
	p_thickness: float,
	p_overhang: float,
	p_switch_distance: float,
	p_max_draw: float
) -> CourseGeneratorElement:
	if p_runs.is_empty():
		return null
	var medium_builder := CourseGeneratorMesh.Builder.new()
	var low_builder := CourseGeneratorMesh.Builder.new()
	for run_frames in p_runs:
		var frames: Array = run_frames
		if frames.size() < 2:
			return null
		if not _build_deck_into(
			medium_builder, _select_rows(frames, 1), p_top_offset, p_thickness, p_overhang
		):
			return null
		if not _build_deck_into(
			low_builder, _select_rows(frames, p_stride), p_top_offset, p_thickness, p_overhang
		):
			return null
	var medium_mesh := medium_builder.build()
	var low_mesh := low_builder.build()
	if medium_mesh == null or low_mesh == null:
		return null
	return CourseGeneratorElement.make(
		"bridge_deck",
		"bridge_deck",
		[medium_mesh, low_mesh],
		["medium", "low"],
		[p_switch_distance, p_max_draw],
		p_max_draw,
		[{"transform": Transform3D(), "variation": 0}]
	)


## Appends one capped deck box ribbon to an existing builder. The
## cross-section is eight vertices per row (top, soffit and both side faces),
## plus four cap vertices at each run end. Returns the builder on success or
## null on invalid data.
static func _build_deck_into(
	p_builder: CourseGeneratorMesh.Builder,
	p_frames: Array,
	p_top_offset: float,
	p_thickness: float,
	p_overhang: float
) -> bool:
	if p_frames.size() < 2:
		return false
	var surface_top := p_builder.add_surface("bridge_deck_top")
	var surface_soffit := p_builder.add_surface("bridge_deck_soffit")
	var surface_side := p_builder.add_surface("bridge_deck_side")
	var surface_end := p_builder.add_surface("bridge_deck_end")
	var grid: Array = []
	for frame in p_frames:
		var lateral := float(frame["width_m"]) * 0.5 + p_overhang
		var right: Vector3 = frame["right"]
		var up: Vector3 = frame["up"]
		var top_center: Vector3 = (frame["position"] as Vector3) - up * p_top_offset
		var bottom_center: Vector3 = top_center - up * p_thickness
		var top_l := top_center - right * lateral
		var top_r := top_center + right * lateral
		var bottom_l := bottom_center - right * lateral
		var bottom_r := bottom_center + right * lateral
		var station := float(frame["s"])
		grid.append({
			"top_l": p_builder.add_vertex(top_l, up, Vector2(-lateral, station), surface_top),
			"top_r": p_builder.add_vertex(top_r, up, Vector2(lateral, station), surface_top),
			"soffit_l": p_builder.add_vertex(
				bottom_l, -up, Vector2(-lateral, station), surface_soffit
			),
			"soffit_r": p_builder.add_vertex(
				bottom_r, -up, Vector2(lateral, station), surface_soffit
			),
			"side_l_top": p_builder.add_vertex(
				top_l, -right, Vector2(0.0, station), surface_side
			),
			"side_l_bottom": p_builder.add_vertex(
				bottom_l, -right, Vector2(0.0, station), surface_side
			),
			"side_r_top": p_builder.add_vertex(
				top_r, right, Vector2(1.0, station), surface_side
			),
			"side_r_bottom": p_builder.add_vertex(
				bottom_r, right, Vector2(1.0, station), surface_side
			),
		})
	for index in range(grid.size() - 1):
		var a: Dictionary = grid[index]
		var b: Dictionary = grid[index + 1]
		var up: Vector3 = p_frames[index]["up"]
		var right: Vector3 = p_frames[index]["right"]
		p_builder.add_quad(
			int(a["top_l"]), int(a["top_r"]), int(b["top_r"]), int(b["top_l"]), up
		)
		p_builder.add_quad(
			int(a["soffit_l"]), int(a["soffit_r"]), int(b["soffit_r"]), int(b["soffit_l"]), -up
		)
		p_builder.add_quad(
			int(a["side_l_top"]), int(a["side_l_bottom"]),
			int(b["side_l_bottom"]), int(b["side_l_top"]), -right
		)
		p_builder.add_quad(
			int(a["side_r_top"]), int(a["side_r_bottom"]),
			int(b["side_r_bottom"]), int(b["side_r_top"]), right
		)
	if _add_cap(p_builder, grid[0], -(p_frames[0]["forward"] as Vector3), surface_end) < 0:
		return false
	if _add_cap(
		p_builder, grid[grid.size() - 1],
		p_frames[grid.size() - 1]["forward"], surface_end
	) < 0:
		return false
	return true


static func _add_cap(
	p_builder: CourseGeneratorMesh.Builder,
	p_row: Dictionary,
	p_normal: Vector3,
	p_surface: int
) -> int:
	if p_normal.length_squared() <= 0.0:
		return -1
	var normal := p_normal.normalized()
	var i0 := p_builder.add_vertex(
		p_builder.vertices[int(p_row["top_l"])], normal, Vector2(0.0, 0.0), p_surface
	)
	var i1 := p_builder.add_vertex(
		p_builder.vertices[int(p_row["top_r"])], normal, Vector2(1.0, 0.0), p_surface
	)
	var i2 := p_builder.add_vertex(
		p_builder.vertices[int(p_row["soffit_r"])], normal, Vector2(1.0, 1.0), p_surface
	)
	var i3 := p_builder.add_vertex(
		p_builder.vertices[int(p_row["soffit_l"])], normal, Vector2(0.0, 1.0), p_surface
	)
	p_builder.add_quad(i0, i1, i2, i3, normal)
	return 2


# --- Pier mesh ---------------------------------------------------------------


static func _build_pier_mesh(p_width: float, p_depth: float) -> CourseGeneratorMesh:
	var builder := CourseGeneratorMesh.Builder.new()
	var surface := builder.add_surface("bridge_pier")
	var triangles := CourseGeneratorShapes.add_box(
		builder,
		Vector3(-p_width * 0.5, 0.0, -p_depth * 0.5),
		Vector3(p_width * 0.5, 1.0, p_depth * 0.5),
		surface
	)
	if triangles < 0:
		return null
	return builder.build()


# --- Result containers --------------------------------------------------------


## One bridge run: its frame range, pier stations and pier count.
class BridgeSpan extends RefCounted:
	var _run_index := 0
	var _start_frame_index := 0
	var _end_frame_index := 0
	var _start_s := 0.0
	var _end_s := 0.0
	var _frame_count := 0
	var _pier_count := 0
	var _pier_stations: Array[float] = []

	var run_index: int: get = _get_run_index
	var start_frame_index: int: get = _get_start_frame_index
	var end_frame_index: int: get = _get_end_frame_index
	var start_s: float: get = _get_start_s
	var end_s: float: get = _get_end_s
	var frame_count: int: get = _get_frame_count
	var pier_count: int: get = _get_pier_count
	var pier_stations: Array[float]: get = _get_pier_stations


	func _get_run_index() -> int:
		return _run_index

	func _get_start_frame_index() -> int:
		return _start_frame_index

	func _get_end_frame_index() -> int:
		return _end_frame_index

	func _get_start_s() -> float:
		return _start_s

	func _get_end_s() -> float:
		return _end_s

	func _get_frame_count() -> int:
		return _frame_count

	func _get_pier_count() -> int:
		return _pier_count

	func _get_pier_stations() -> Array[float]:
		return _pier_stations.duplicate()


## Successful bridge result: the deck element, the pier element and the per-run
## records. Both elements are null when no frame is bridge-eligible.
class BridgeResult extends RefCounted:
	var _deck: CourseGeneratorElement
	var _piers: CourseGeneratorElement
	var _spans: Array[BridgeSpan] = []
	var _terrain_reference_y_m := 0.0
	var _bridge_min_clearance_m := 0.0
	var _bridge_section_ids: Array[String] = []
	var _deck_top_offset_m := 0.0
	var _deck_thickness_m := 0.0
	var _deck_overhang_m := 0.0
	var _pier_spacing_m := 0.0
	var _pier_width_m := 0.0
	var _pier_depth_m := 0.0
	var _pier_min_height_m := 0.0
	var _pier_station_count := 0
	var _pier_instance_count := 0
	var _low_frame_stride := 0
	var _frame_count := 0
	var _closed := false

	var deck: CourseGeneratorElement: get = _get_deck
	var piers: CourseGeneratorElement: get = _get_piers
	var spans: Array[BridgeSpan]: get = _get_spans
	var span_count: int: get = _get_span_count
	var pier_station_count: int: get = _get_pier_station_count
	var pier_instance_count: int: get = _get_pier_instance_count


	func _get_deck() -> CourseGeneratorElement:
		return _deck

	func _get_piers() -> CourseGeneratorElement:
		return _piers

	func _get_spans() -> Array[BridgeSpan]:
		var out: Array[BridgeSpan] = []
		for span in _spans:
			out.append(span)
		return out

	func _get_span_count() -> int:
		return _spans.size()

	func _get_pier_station_count() -> int:
		return _pier_station_count

	func _get_pier_instance_count() -> int:
		return _pier_instance_count


	func summary() -> Dictionary:
		var spans := []
		for span in _spans:
			spans.append({
				"run_index": span.run_index,
				"start_frame_index": span.start_frame_index,
				"end_frame_index": span.end_frame_index,
				"start_s": span.start_s,
				"end_s": span.end_s,
				"frame_count": span.frame_count,
				"pier_count": span.pier_count,
				"pier_stations": span.pier_stations,
			})
		return {
			"schema": "roadstorm.course_bridge.v1",
			"terrain_reference_y_m": _terrain_reference_y_m,
			"bridge_min_clearance_m": _bridge_min_clearance_m,
			"bridge_section_ids": _bridge_section_ids.duplicate(),
			"deck_top_offset_m": _deck_top_offset_m,
			"deck_thickness_m": _deck_thickness_m,
			"deck_overhang_m": _deck_overhang_m,
			"pier_spacing_m": _pier_spacing_m,
			"pier_width_m": _pier_width_m,
			"pier_depth_m": _pier_depth_m,
			"pier_min_height_m": _pier_min_height_m,
			"low_frame_stride": _low_frame_stride,
			"frame_count": _frame_count,
			"span_count": _spans.size(),
			"pier_station_count": _pier_station_count,
			"pier_instance_count": _pier_instance_count,
			"closed": _closed,
			"spans": spans,
			"deck": _deck.summary() if _deck != null else null,
			"piers": _piers.summary() if _piers != null else null,
		}


# --- Option and refusal helpers -----------------------------------------------


static func _default_options() -> Dictionary:
	return {
		OPTION_BRIDGE_SECTION_IDS: [],
		OPTION_TERRAIN_REFERENCE_Y_M: DEFAULT_TERRAIN_REFERENCE_Y_M,
		OPTION_BRIDGE_MIN_CLEARANCE_M: DEFAULT_BRIDGE_MIN_CLEARANCE_M,
		OPTION_DECK_TOP_OFFSET_M: DEFAULT_DECK_TOP_OFFSET_M,
		OPTION_DECK_THICKNESS_M: DEFAULT_DECK_THICKNESS_M,
		OPTION_DECK_OVERHANG_M: DEFAULT_DECK_OVERHANG_M,
		OPTION_PIER_SPACING_M: DEFAULT_PIER_SPACING_M,
		OPTION_PIER_WIDTH_M: DEFAULT_PIER_WIDTH_M,
		OPTION_PIER_DEPTH_M: DEFAULT_PIER_DEPTH_M,
		OPTION_PIER_MIN_HEIGHT_M: DEFAULT_PIER_MIN_HEIGHT_M,
		OPTION_LOW_FRAME_STRIDE: DEFAULT_LOW_FRAME_STRIDE,
		OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M: DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M,
		OPTION_MAX_DRAW_DISTANCE_M: DEFAULT_MAX_DRAW_DISTANCE_M,
	}


static func _read_finite_number(p_value: Variant, p_label: String) -> Dictionary:
	if typeof(p_value) != TYPE_FLOAT and typeof(p_value) != TYPE_INT:
		return CourseGeneratorContract.refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be a finite number" % p_label,
			{"received": str(p_value)}
		)
	var value := float(p_value)
	if not is_finite(value):
		return CourseGeneratorContract.refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be a finite number" % p_label,
			{"received": str(p_value)}
		)
	return {"ok": true, "value": value}


static func _option_refusal(p_result: Dictionary, p_label: String) -> Dictionary:
	var refusal := refuse(
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"%s is not a valid generator option" % p_label,
		{"option": p_label, "received": str(p_result.get("value", ""))}
	)
	refusal["bridge"] = null
	return refusal


static func _refuse(
	p_code: int,
	p_error: String,
	p_diagnostic: Dictionary,
	p_result_key: String
) -> Dictionary:
	var refusal := refuse(p_code, p_error, p_diagnostic)
	refusal[p_result_key] = null
	return refusal


static func refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return CourseGeneratorContract.refuse(p_code, p_error, p_diagnostic)
