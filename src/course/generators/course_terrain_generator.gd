class_name CourseTerrainGenerator
extends RefCounted

## Deterministic terrain ribbon generator for an open or closed
## `RoadTransportFrame.FrameTable`.
##
## This is the bounded M2.4 terrain slice. It sweeps a lateral cross-section
## along the transported frames and emits a ground ribbon that spans the road
## corridor plus a documented margin on both sides. Every vertex sits at the
## frame elevation minus a documented sink, so the ribbon follows the road's
## elevation, grade and bank. It emits a medium level built from every unique
## frame row and a low level built from a strided row subset and a coarser
## cross-section, so a consumer can switch by distance.
##
## The generator is pure: it reads only the frame table and its options, owns
## no scene, physics body, clock, RNG or file, and produces plain
## `CourseGeneratorMesh` data inside one `CourseGeneratorElement`. It does not
## build an `ArrayMesh`, collision, materials, scene nodes, cliffs, trees,
## signs, bridges or barriers, and it does not claim M2.4 or milestone
## acceptance.
##
## Margin and sink policy. The ribbon spans lateral offsets
## `[-(half_width + margin_m), +(half_width + margin_m)]` in each frame's
## right direction, where `half_width` is that frame's authored `width_m / 2`.
## `margin_m` is the documented ground margin beyond the road edge. Every
## vertex is placed at `position + right * offset - up * sink_m`; `sink_m`
## keeps the ribbon just below the driving surface so the road mesh covers the
## corridor. The medium cross-section uses `medium_cross_section_count` linear
## lateral samples; the low cross-section uses `low_cross_section_count`.
##
## LOD policy. Level 0 (`medium`) uses every unique frame row and the medium
## cross-section. Level 1 (`low`) uses every `low_frame_stride`-th unique row
## (always including the final row) and the low cross-section. A closed table
## is laid out as a cycle of its unique rows, the seam pair minus the duplicate
## seam-end row, so the closure row is shared by the last and first segments.
## An open table is laid out once from first to last frame.
##
## Bridge ground. Where the road runs on a bridge the ribbon does not follow
## the deck into the air. `bridge_ground` (see `CourseBridgeGround`, set by
## `CourseSceneBaker` from the bridge generator) lists the bridge spans and
## the plane their piers stand on. Every row strictly inside a span lies on
## that plane, with an upward normal, wherever the road-following point would
## be above it; rows at a span's ends stay with the road, so the ribbon falls
## to the plane under each deck end. The default is no spans. Only the drawn
## levels come down: `collision_mesh`, from which a baked scene builds the
## terrain collision shape, is the medium level laid out as if there were no
## spans, so the race's support surfaces stay as they were.

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")
const CourseBridgeGround := preload("res://src/course/generators/course_bridge_ground.gd")

const RESULT_SCHEMA := "roadstorm.course_terrain.v1"

const OPTION_MARGIN_M := "margin_m"
const OPTION_SINK_M := "sink_m"
const OPTION_MEDIUM_CROSS_SECTION_COUNT := "medium_cross_section_count"
const OPTION_LOW_CROSS_SECTION_COUNT := "low_cross_section_count"
const OPTION_LOW_FRAME_STRIDE := "low_frame_stride"
const OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M := "medium_lod_switch_distance_m"
const OPTION_MAX_DRAW_DISTANCE_M := "max_draw_distance_m"
const OPTION_BRIDGE_GROUND := CourseBridgeGround.OPTION_KEY
const OPTION_KEYS: Array = [
	OPTION_MARGIN_M,
	OPTION_SINK_M,
	OPTION_MEDIUM_CROSS_SECTION_COUNT,
	OPTION_LOW_CROSS_SECTION_COUNT,
	OPTION_LOW_FRAME_STRIDE,
	OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M,
	OPTION_MAX_DRAW_DISTANCE_M,
	OPTION_BRIDGE_GROUND,
]

const DEFAULT_MARGIN_M := 24.0
const DEFAULT_SINK_M := 0.08
const DEFAULT_MEDIUM_CROSS_SECTION_COUNT := 7
const DEFAULT_LOW_CROSS_SECTION_COUNT := 3
const DEFAULT_LOW_FRAME_STRIDE := 4
const DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M := 120.0
const DEFAULT_MAX_DRAW_DISTANCE_M := 400.0

const MIN_CROSS_SECTION_COUNT := 3


## Generates the terrain ribbon. On success returns
## `{ok:true, code:0, code_name:"none", error:"", diagnostic:<summary>,
## terrain:TerrainResult}`. On failure returns a structured refusal with
## `terrain:null` and no partial mesh.
static func generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary:
	var table_error := CourseGeneratorContract.validate_frame_table(p_table)
	if not table_error.is_empty():
		table_error["terrain"] = null
		return table_error
	var table: RoadTransportFrame.FrameTable = p_table

	var options_result := CourseGeneratorContract.resolve_options(
		p_options, OPTION_KEYS, _default_options()
	)
	if not bool(options_result["ok"]):
		options_result["terrain"] = null
		return options_result
	var options: Dictionary = options_result["options"]

	var margin_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_MARGIN_M], OPTION_MARGIN_M
	)
	if not bool(margin_result["ok"]):
		return _option_refusal(margin_result, OPTION_MARGIN_M)
	var margin := float(margin_result["value"])

	var sink_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_SINK_M], OPTION_SINK_M
	)
	if not bool(sink_result["ok"]):
		return _option_refusal(sink_result, OPTION_SINK_M)
	var sink := float(sink_result["value"])

	var medium_count_result := CourseGeneratorContract.read_positive_int(
		options[OPTION_MEDIUM_CROSS_SECTION_COUNT], OPTION_MEDIUM_CROSS_SECTION_COUNT
	)
	if not bool(medium_count_result["ok"]):
		return _option_refusal(medium_count_result, OPTION_MEDIUM_CROSS_SECTION_COUNT)
	var medium_count := int(medium_count_result["value"])
	if medium_count < MIN_CROSS_SECTION_COUNT:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be at least %d" % [OPTION_MEDIUM_CROSS_SECTION_COUNT, MIN_CROSS_SECTION_COUNT],
			{"received": medium_count, "minimum": MIN_CROSS_SECTION_COUNT},
			"terrain"
		)

	var low_count_result := CourseGeneratorContract.read_positive_int(
		options[OPTION_LOW_CROSS_SECTION_COUNT], OPTION_LOW_CROSS_SECTION_COUNT
	)
	if not bool(low_count_result["ok"]):
		return _option_refusal(low_count_result, OPTION_LOW_CROSS_SECTION_COUNT)
	var low_count := int(low_count_result["value"])
	if low_count < MIN_CROSS_SECTION_COUNT or low_count > medium_count:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be between %d and %s" % [
				OPTION_LOW_CROSS_SECTION_COUNT, MIN_CROSS_SECTION_COUNT, OPTION_MEDIUM_CROSS_SECTION_COUNT
			],
			{"received": low_count, "minimum": MIN_CROSS_SECTION_COUNT, "maximum": medium_count},
			"terrain"
		)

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
			"terrain"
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
			"terrain"
		)

	var ground_result := CourseBridgeGround.read(
		options[OPTION_BRIDGE_GROUND], table.total_length_m, table.closed
	)
	if not bool(ground_result["ok"]):
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			str(ground_result["error"]),
			{"option": OPTION_BRIDGE_GROUND},
			"terrain"
		)
	var ground: CourseBridgeGround.Ground = ground_result["ground"]

	var rows := _build_rows(table.frames, table.closed, ground)
	if rows.size() < 2:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"a closed table needs at least two unique frame rows for a terrain ribbon",
			{"unique_row_count": rows.size()},
			"terrain"
		)

	var medium_rows := _select_rows(rows, 1)
	var low_rows := _select_rows(rows, stride)
	var medium_mesh := _build_mesh(medium_rows, medium_count, margin, sink, table.closed, ground)
	if medium_mesh == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the medium terrain cross-section produced invalid mesh data",
			{"row_count": medium_rows.size(), "cross_section_count": medium_count},
			"terrain"
		)
	var low_mesh := _build_mesh(low_rows, low_count, margin, sink, table.closed, ground)
	if low_mesh == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the low terrain cross-section produced invalid mesh data",
			{"row_count": low_rows.size(), "cross_section_count": low_count},
			"terrain"
		)

	var collision_mesh := medium_mesh
	if ground.span_count > 0:
		var no_ground := CourseBridgeGround.Ground.new()
		collision_mesh = _build_mesh(
			_select_rows(_build_rows(table.frames, table.closed, no_ground), 1),
			medium_count, margin, sink, table.closed, no_ground
		)
		if collision_mesh == null:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"the terrain collision cross-section produced invalid mesh data",
				{"row_count": medium_rows.size(), "cross_section_count": medium_count},
				"terrain"
			)

	var element := CourseGeneratorElement.make(
		"terrain",
		"terrain",
		[medium_mesh, low_mesh],
		["medium", "low"],
		[switch_distance, max_draw],
		max_draw,
		[{"transform": Transform3D(), "variation": 0}]
	)
	if element == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the terrain element descriptor is inconsistent",
			{},
			"terrain"
		)

	var result := TerrainResult.new()
	result._element = element
	result._collision_mesh = collision_mesh
	result._margin_m = margin
	result._sink_m = sink
	result._medium_cross_section_count = medium_count
	result._low_cross_section_count = low_count
	result._low_frame_stride = stride
	result._frame_count = table.frame_count
	result._unique_row_count = rows.size()
	result._medium_row_count = medium_rows.size()
	result._low_row_count = low_rows.size()
	result._closed = table.closed
	result._bridge_ground = ground.summary()
	for row in rows:
		if bool(row["lowered"]):
			result._lowered_row_count += 1
	return {
		"ok": true,
		"code": CourseGeneratorContract.Refusal.NONE,
		"code_name": CourseGeneratorContract.refusal_name(CourseGeneratorContract.Refusal.NONE),
		"error": "",
		"diagnostic": result.summary(),
		"terrain": result,
	}


# --- Construction -------------------------------------------------------------


static func _build_rows(p_frames: Array, p_closed: bool, p_ground: CourseBridgeGround.Ground) -> Array:
	var rows: Array = []
	var unique_count := p_frames.size() - 1 if p_closed else p_frames.size()
	for index in range(unique_count):
		var frame: Dictionary = p_frames[index]
		rows.append({
			"index": index,
			"s": float(frame["s"]),
			"position": frame["position"],
			"forward": frame["forward"],
			"right": frame["right"],
			"up": frame["up"],
			"half_width": float(frame["width_m"]) * 0.5,
			"section_id": str(frame["section_id"]),
			"surface_id": str(frame["surface_id"]),
			"lowered": p_ground.lowers(float(frame["s"])),
		})
	return rows


static func _select_rows(p_rows: Array, p_stride: int) -> Array:
	if p_stride <= 1:
		return p_rows.duplicate()
	var selected: Array = []
	for index in range(0, p_rows.size(), p_stride):
		selected.append(p_rows[index])
	var last_index := p_rows.size() - 1
	if selected.is_empty() or (selected[selected.size() - 1] as Dictionary)["index"] \
			!= (p_rows[last_index] as Dictionary)["index"]:
		selected.append(p_rows[last_index])
	return selected


static func _cross_section_offsets(p_half_width: float, p_margin: float, p_count: int) -> Array:
	var span := p_half_width + p_margin
	var offsets := []
	for index in range(p_count):
		offsets.append(-span + 2.0 * span * float(index) / float(p_count - 1))
	return offsets


static func _build_mesh(
	p_rows: Array,
	p_cross_count: int,
	p_margin: float,
	p_sink: float,
	p_closed: bool,
	p_ground: CourseBridgeGround.Ground
) -> CourseGeneratorMesh:
	var builder := CourseGeneratorMesh.Builder.new()
	var surface := builder.add_surface("terrain")
	var grid: Array = []
	for row in p_rows:
		var half_width := float(row["half_width"])
		var span := half_width + p_margin
		var offsets := _cross_section_offsets(half_width, p_margin, p_cross_count)
		var row_indices := []
		var lowered := bool(row["lowered"])
		var normal: Vector3 = Vector3.UP if lowered else row["up"]
		for offset in offsets:
			var lateral := float(offset)
			var position: Vector3 = (
				row["position"] + row["right"] * lateral - row["up"] * p_sink
			)
			if lowered:
				position.y = p_ground.lower(position.y, 1.0, 0.0)
			var uv := Vector2((lateral + span) / (2.0 * span), float(row["s"]))
			row_indices.append(builder.add_vertex(position, normal, uv, surface))
		grid.append(row_indices)

	var row_count := p_rows.size()
	var segment_count := row_count if p_closed else row_count - 1
	for index in range(segment_count):
		var next_index := (index + 1) % row_count
		var outward := ((p_rows[index]["up"] as Vector3) + (p_rows[next_index]["up"] as Vector3))
		if outward.length_squared() <= 0.0:
			return null
		outward = outward.normalized()
		for column in range(p_cross_count - 1):
			var a := int(grid[index][column])
			var b := int(grid[index][column + 1])
			var c := int(grid[next_index][column + 1])
			var d := int(grid[next_index][column])
			builder.add_quad(a, b, c, d, outward)
	return builder.build()


# --- Result container ---------------------------------------------------------


## Successful terrain result: the shared element descriptor plus the options
## and row counts that produced it.
class TerrainResult extends RefCounted:
	var _element: CourseGeneratorElement
	var _margin_m := 0.0
	var _sink_m := 0.0
	var _medium_cross_section_count := 0
	var _low_cross_section_count := 0
	var _low_frame_stride := 0
	var _frame_count := 0
	var _unique_row_count := 0
	var _medium_row_count := 0
	var _low_row_count := 0
	var _closed := false
	var _bridge_ground := {}
	var _lowered_row_count := 0
	var _collision_mesh: CourseGeneratorMesh

	var element: CourseGeneratorElement: get = _get_element
	## The medium level following the road everywhere, bridge spans included:
	## the source of the terrain collision shape.
	var collision_mesh: CourseGeneratorMesh: get = _get_collision_mesh
	var margin_m: float: get = _get_margin_m
	var sink_m: float: get = _get_sink_m


	func _get_element() -> CourseGeneratorElement:
		return _element


	func _get_collision_mesh() -> CourseGeneratorMesh:
		return _collision_mesh


	func _get_margin_m() -> float:
		return _margin_m


	func _get_sink_m() -> float:
		return _sink_m


	func summary() -> Dictionary:
		return {
			"schema": "roadstorm.course_terrain.v1",
			"margin_m": _margin_m,
			"sink_m": _sink_m,
			"medium_cross_section_count": _medium_cross_section_count,
			"low_cross_section_count": _low_cross_section_count,
			"low_frame_stride": _low_frame_stride,
			"frame_count": _frame_count,
			"unique_row_count": _unique_row_count,
			"medium_row_count": _medium_row_count,
			"low_row_count": _low_row_count,
			"closed": _closed,
			"bridge_ground": _bridge_ground.duplicate(true),
			"lowered_row_count": _lowered_row_count,
			"element": _element.summary(),
		}


# --- Option and refusal helpers -----------------------------------------------


static func _default_options() -> Dictionary:
	return {
		OPTION_MARGIN_M: DEFAULT_MARGIN_M,
		OPTION_SINK_M: DEFAULT_SINK_M,
		OPTION_MEDIUM_CROSS_SECTION_COUNT: DEFAULT_MEDIUM_CROSS_SECTION_COUNT,
		OPTION_LOW_CROSS_SECTION_COUNT: DEFAULT_LOW_CROSS_SECTION_COUNT,
		OPTION_LOW_FRAME_STRIDE: DEFAULT_LOW_FRAME_STRIDE,
		OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M: DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M,
		OPTION_MAX_DRAW_DISTANCE_M: DEFAULT_MAX_DRAW_DISTANCE_M,
		OPTION_BRIDGE_GROUND: {},
	}


static func _option_refusal(p_result: Dictionary, p_label: String) -> Dictionary:
	var refusal := refuse(
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"%s is not a valid generator option" % p_label,
		{"option": p_label, "received": str(p_result.get("value", ""))}
	)
	refusal["terrain"] = null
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
