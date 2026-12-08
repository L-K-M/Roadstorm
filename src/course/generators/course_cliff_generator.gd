class_name CourseCliffGenerator
extends RefCounted

## Deterministic rock-face generator for an open or closed
## `RoadTransportFrame.FrameTable`.
##
## This is the bounded M2.4 cliff slice. It finds maximal contiguous ranges of
## cliff-eligible frames and sweeps a jagged rock face along each side of the
## road corridor. It builds no `ArrayMesh`, collision, materials, scene nodes,
## clock or RNG, and it does not claim M2.4 or milestone acceptance.
##
## Eligibility. A frame is cliff-eligible when its `section_id` is in the
## explicit `cliff_section_ids` allowlist, or, when that list is empty, when a
## case-insensitive `cliff` or `rock` substring appears in its `section_id` or
## `surface_id`, or when `absf(grade_dy_ds)` is at least `cliff_min_grade`.
## Riviera's `riviera.08_cliff_sweeper_south` through
## `riviera.16_sea_view_straight` sections match by substring.
##
## Face. For each run and each enabled side the face is an open vertical
## ribbon whose cross-section is three points: a base `cliff_depth_m` below the
## frame, a mid point, and a crest `cliff_height_m` above the frame. The mid
## and crest points use deterministic per-frame lateral and vertical jitter, so
## the silhouette is reproducible without a random generator. The face sits at
## `width_m/2 + cliff_lateral_offset_m` from the centreline. The medium level
## uses every run frame; the low level uses every `low_frame_stride`-th frame
## and always includes the final frame of each run.
##
## Bridge ground. A face beside a bridge does not hang from the deck. With
## `bridge_ground` (see `CourseBridgeGround`, set by `CourseSceneBaker`), the
## base of every row reaches at least `cliff_depth_m` below the plane the
## bridge piers stand on, so the rock stands on the ground under a bridge and
## near its ends, where the ground beside the road falls away. Where the land
## is higher the extended base is buried in it. Mid and crest points are
## unchanged. The default (no plane) keeps every base `cliff_depth_m` below
## the road.

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")
const CourseBridgeGround := preload("res://src/course/generators/course_bridge_ground.gd")

const RESULT_SCHEMA := "roadstorm.course_cliff.v1"

const OPTION_CLIFF_SECTION_IDS := "cliff_section_ids"
const OPTION_CLIFF_MIN_GRADE := "cliff_min_grade"
const OPTION_CLIFF_LATERAL_OFFSET_M := "cliff_lateral_offset_m"
const OPTION_CLIFF_HEIGHT_M := "cliff_height_m"
const OPTION_CLIFF_DEPTH_M := "cliff_depth_m"
const OPTION_CLIFF_JITTER_M := "cliff_jitter_m"
const OPTION_CLIFF_SIDES := "cliff_sides"
const OPTION_LOW_FRAME_STRIDE := "low_frame_stride"
const OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M := "medium_lod_switch_distance_m"
const OPTION_MAX_DRAW_DISTANCE_M := "max_draw_distance_m"
const OPTION_BRIDGE_GROUND := CourseBridgeGround.OPTION_KEY
const OPTION_KEYS: Array = [
	OPTION_CLIFF_SECTION_IDS,
	OPTION_CLIFF_MIN_GRADE,
	OPTION_CLIFF_LATERAL_OFFSET_M,
	OPTION_CLIFF_HEIGHT_M,
	OPTION_CLIFF_DEPTH_M,
	OPTION_CLIFF_JITTER_M,
	OPTION_CLIFF_SIDES,
	OPTION_LOW_FRAME_STRIDE,
	OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M,
	OPTION_MAX_DRAW_DISTANCE_M,
	OPTION_BRIDGE_GROUND,
]

const DEFAULT_CLIFF_MIN_GRADE := 0.10
const DEFAULT_CLIFF_LATERAL_OFFSET_M := 0.5
const DEFAULT_CLIFF_HEIGHT_M := 12.0
const DEFAULT_CLIFF_DEPTH_M := 6.0
const DEFAULT_CLIFF_JITTER_M := 1.5
const DEFAULT_CLIFF_SIDES := "both"
const DEFAULT_LOW_FRAME_STRIDE := 4
const DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M := 120.0
const DEFAULT_MAX_DRAW_DISTANCE_M := 400.0

const SIDES := ["both", "left", "right"]


## Generates the cliff face element. On success returns
## `{ok:true, code:0, code_name:"none", error:"", diagnostic:<summary>,
## cliff:CliffResult}`. `cliff.element` is null when no frame is
## cliff-eligible. On failure returns a structured refusal with `cliff:null`
## and no partial mesh.
static func generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary:
	var table_error := CourseGeneratorContract.validate_frame_table(p_table)
	if not table_error.is_empty():
		table_error["cliff"] = null
		return table_error
	var table: RoadTransportFrame.FrameTable = p_table

	var options_result := CourseGeneratorContract.resolve_options(
		p_options, OPTION_KEYS, _default_options()
	)
	if not bool(options_result["ok"]):
		options_result["cliff"] = null
		return options_result
	var options: Dictionary = options_result["options"]

	var section_ids_result := CourseGeneratorContract.read_string_array(
		options[OPTION_CLIFF_SECTION_IDS], OPTION_CLIFF_SECTION_IDS
	)
	if not bool(section_ids_result["ok"]):
		return _option_refusal(section_ids_result, OPTION_CLIFF_SECTION_IDS)
	var section_ids: Array[String] = section_ids_result["value"]

	var min_grade_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_CLIFF_MIN_GRADE], OPTION_CLIFF_MIN_GRADE
	)
	if not bool(min_grade_result["ok"]):
		return _option_refusal(min_grade_result, OPTION_CLIFF_MIN_GRADE)
	var min_grade := float(min_grade_result["value"])

	var lateral_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_CLIFF_LATERAL_OFFSET_M], OPTION_CLIFF_LATERAL_OFFSET_M
	)
	if not bool(lateral_result["ok"]):
		return _option_refusal(lateral_result, OPTION_CLIFF_LATERAL_OFFSET_M)
	var lateral_offset := float(lateral_result["value"])

	var height_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_CLIFF_HEIGHT_M], OPTION_CLIFF_HEIGHT_M
	)
	if not bool(height_result["ok"]):
		return _option_refusal(height_result, OPTION_CLIFF_HEIGHT_M)
	var height := float(height_result["value"])

	var depth_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_CLIFF_DEPTH_M], OPTION_CLIFF_DEPTH_M
	)
	if not bool(depth_result["ok"]):
		return _option_refusal(depth_result, OPTION_CLIFF_DEPTH_M)
	var depth := float(depth_result["value"])

	var jitter_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_CLIFF_JITTER_M], OPTION_CLIFF_JITTER_M
	)
	if not bool(jitter_result["ok"]):
		return _option_refusal(jitter_result, OPTION_CLIFF_JITTER_M)
	var jitter := float(jitter_result["value"])

	var sides_result := _read_choice(options[OPTION_CLIFF_SIDES], OPTION_CLIFF_SIDES, SIDES)
	if not bool(sides_result["ok"]):
		return _option_refusal(sides_result, OPTION_CLIFF_SIDES)
	var sides: String = sides_result["value"]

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
			"cliff"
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
			"cliff"
		)

	var ground_result := CourseBridgeGround.read(
		options[OPTION_BRIDGE_GROUND], table.total_length_m, table.closed
	)
	if not bool(ground_result["ok"]):
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			str(ground_result["error"]),
			{"option": OPTION_BRIDGE_GROUND},
			"cliff"
		)
	var ground: CourseBridgeGround.Ground = ground_result["ground"]

	var runs := _find_runs(table.frames, section_ids, min_grade)
	var spans: Array[CliffSpan] = []
	var medium_builder := CourseGeneratorMesh.Builder.new()
	var low_builder := CourseGeneratorMesh.Builder.new()
	var built_any := false

	for run_index in range(runs.size()):
		var run_frames: Array = runs[run_index]
		if run_frames.size() < 2:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"a cliff run needs at least two frames to form a face",
				{"run_index": run_index, "frame_count": run_frames.size()},
				"cliff"
			)
		var side_signs := _side_signs(sides)
		var run_face_count := 0
		for side in side_signs:
			var side_value := float(side)
			if not _build_face_into(
				medium_builder, run_frames, side_value,
				lateral_offset, height, depth, jitter, ground
			):
				return _refuse(
					CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
					"a cliff medium face produced invalid mesh data",
					{"run_index": run_index, "side": side_value},
					"cliff"
				)
			if not _build_face_into(
				low_builder, _select_rows(run_frames, stride), side_value,
				lateral_offset, height, depth, jitter, ground
			):
				return _refuse(
					CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
					"a cliff low face produced invalid mesh data",
					{"run_index": run_index, "side": side_value},
					"cliff"
				)
			run_face_count += 1
		built_any = true

		var span := CliffSpan.new()
		span._run_index = run_index
		span._start_frame_index = int(run_frames[0]["index"])
		span._end_frame_index = int(run_frames[run_frames.size() - 1]["index"])
		span._start_s = float(run_frames[0]["s"])
		span._end_s = float(run_frames[run_frames.size() - 1]["s"])
		span._frame_count = run_frames.size()
		span._face_count = run_face_count
		spans.append(span)

	var element: CourseGeneratorElement = null
	if built_any:
		var medium_mesh := medium_builder.build()
		var low_mesh := low_builder.build()
		if medium_mesh == null or low_mesh == null:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"the combined cliff face produced invalid mesh data",
				{},
				"cliff"
			)
		element = CourseGeneratorElement.make(
			"cliff",
			"cliff",
			[medium_mesh, low_mesh],
			["medium", "low"],
			[switch_distance, max_draw],
			max_draw,
			[{"transform": Transform3D(), "variation": 0}]
		)
		if element == null:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"the cliff element descriptor is inconsistent",
				{},
				"cliff"
			)

	var result := CliffResult.new()
	result._element = element
	result._spans = spans
	result._cliff_section_ids = section_ids
	result._cliff_min_grade = min_grade
	result._lateral_offset_m = lateral_offset
	result._height_m = height
	result._depth_m = depth
	result._jitter_m = jitter
	result._sides = sides
	result._low_frame_stride = stride
	result._frame_count = table.frame_count
	result._closed = table.closed
	result._bridge_ground = ground.summary()
	return {
		"ok": true,
		"code": CourseGeneratorContract.Refusal.NONE,
		"code_name": CourseGeneratorContract.refusal_name(CourseGeneratorContract.Refusal.NONE),
		"error": "",
		"diagnostic": result.summary(),
		"cliff": result,
	}


# --- Construction -------------------------------------------------------------


static func _find_runs(p_frames: Array, p_section_ids: Array[String], p_min_grade: float) -> Array:
	var runs: Array = []
	var current: Array = []
	for frame in p_frames:
		if _is_cliff_frame(frame, p_section_ids, p_min_grade):
			current.append(frame)
		else:
			if not current.is_empty():
				runs.append(current)
				current = []
	if not current.is_empty():
		runs.append(current)
	return runs


static func _is_cliff_frame(p_frame: Dictionary, p_section_ids: Array[String], p_min_grade: float) -> bool:
	if not p_section_ids.is_empty():
		return p_section_ids.has(str(p_frame["section_id"]))
	var section := str(p_frame["section_id"]).to_lower()
	var surface := str(p_frame["surface_id"]).to_lower()
	for token in ["cliff", "rock"]:
		if section.contains(token) or surface.contains(token):
			return true
	return absf(float(p_frame["grade_dy_ds"])) >= p_min_grade


static func _select_rows(p_frames: Array, p_stride: int) -> Array:
	if p_stride <= 1:
		return p_frames.duplicate()
	var selected: Array = []
	for index in range(0, p_frames.size(), p_stride):
		selected.append(p_frames[index])
	if selected.is_empty() or selected[selected.size() - 1] != p_frames[p_frames.size() - 1]:
		selected.append(p_frames[p_frames.size() - 1])
	return selected


static func _side_signs(p_sides: String) -> Array:
	if p_sides == "left":
		return [-1.0]
	if p_sides == "right":
		return [1.0]
	return [-1.0, 1.0]


## Appends one side's rock face ribbon to a builder. The cross-section is three
## points per row; each segment adds two quads. The face is an open ribbon with
## no end caps. Returns false on invalid data.
static func _build_face_into(
	p_builder: CourseGeneratorMesh.Builder,
	p_frames: Array,
	p_side: float,
	p_lateral_offset: float,
	p_height: float,
	p_depth: float,
	p_jitter: float,
	p_ground: CourseBridgeGround.Ground
) -> bool:
	if p_frames.size() < 2:
		return false
	var surface_face := p_builder.add_surface("cliff_face")
	var surface_crest := p_builder.add_surface("cliff_crest")
	var grid: Array = []
	for frame in p_frames:
		var half_width := float(frame["width_m"]) * 0.5
		var lateral := p_side * (half_width + p_lateral_offset)
		var frame_index := int(frame["index"])
		var side_int := int(p_side)
		var h1 := _hash01(frame_index, side_int, 11)
		var h2 := _hash01(frame_index, side_int, 12)
		var h3 := _hash01(frame_index, side_int, 13)
		var right: Vector3 = frame["right"]
		var up: Vector3 = frame["up"]
		var base: Vector3 = (frame["position"] as Vector3) + right * lateral - up * p_depth
		if p_ground.defined:
			base.y = p_ground.lower(base.y, 1.0, p_depth)
		var mid: Vector3 = (frame["position"] as Vector3) \
			+ right * (lateral + p_jitter * h1) \
			- up * (p_depth * 0.35) + up * (p_jitter * 0.3 * h2)
		var top: Vector3 = (frame["position"] as Vector3) \
			+ right * (lateral + p_jitter * h3) + up * p_height
		var outward := p_side * right
		var station := float(frame["s"])
		grid.append({
			"base": p_builder.add_vertex(base, outward, Vector2(0.0, station), surface_face),
			"mid": p_builder.add_vertex(mid, outward, Vector2(0.5, station), surface_face),
			"top": p_builder.add_vertex(top, outward, Vector2(1.0, station), surface_crest),
		})
	for index in range(grid.size() - 1):
		var a: Dictionary = grid[index]
		var b: Dictionary = grid[index + 1]
		var outward: Vector3 = p_side * (p_frames[index]["right"] as Vector3)
		p_builder.add_quad(
			int(a["base"]), int(a["mid"]), int(b["mid"]), int(b["base"]), outward
		)
		p_builder.add_quad(
			int(a["mid"]), int(a["top"]), int(b["top"]), int(b["mid"]), outward
		)
	return true


## Small deterministic integer hash in [0,1); see CourseTreeGenerator.
static func _hash01(p_a: int, p_b: int, p_salt: int) -> float:
	var h := int(p_a & 0xFFFFFFFF)
	h = (h * 0x9E3779B1) & 0xFFFFFFFF
	h = (h ^ int(p_b & 0xFFFFFFFF)) & 0xFFFFFFFF
	h = (h * 0x85EBCA6B) & 0xFFFFFFFF
	h = (h ^ int(p_salt & 0xFFFFFFFF)) & 0xFFFFFFFF
	h = (h * 0xC2B2AE35) & 0xFFFFFFFF
	h = (h ^ (h >> 15)) & 0xFFFFFFFF
	return float(h) / 4294967296.0


# --- Result containers --------------------------------------------------------


## One cliff run: its frame range and the number of side faces built.
class CliffSpan extends RefCounted:
	var _run_index := 0
	var _start_frame_index := 0
	var _end_frame_index := 0
	var _start_s := 0.0
	var _end_s := 0.0
	var _frame_count := 0
	var _face_count := 0

	var run_index: int: get = _get_run_index
	var start_frame_index: int: get = _get_start_frame_index
	var end_frame_index: int: get = _get_end_frame_index
	var start_s: float: get = _get_start_s
	var end_s: float: get = _get_end_s
	var frame_count: int: get = _get_frame_count
	var face_count: int: get = _get_face_count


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

	func _get_face_count() -> int:
		return _face_count


## Successful cliff result: the shared element descriptor (null when no run
## matched) and the per-run records.
class CliffResult extends RefCounted:
	var _element: CourseGeneratorElement
	var _spans: Array[CliffSpan] = []
	var _cliff_section_ids: Array[String] = []
	var _cliff_min_grade := 0.0
	var _lateral_offset_m := 0.0
	var _height_m := 0.0
	var _depth_m := 0.0
	var _jitter_m := 0.0
	var _sides := ""
	var _low_frame_stride := 0
	var _frame_count := 0
	var _closed := false
	var _bridge_ground := {}

	var element: CourseGeneratorElement: get = _get_element
	var spans: Array[CliffSpan]: get = _get_spans
	var span_count: int: get = _get_span_count


	func _get_element() -> CourseGeneratorElement:
		return _element

	func _get_spans() -> Array[CliffSpan]:
		var out: Array[CliffSpan] = []
		for span in _spans:
			out.append(span)
		return out

	func _get_span_count() -> int:
		return _spans.size()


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
				"face_count": span.face_count,
			})
		return {
			"schema": "roadstorm.course_cliff.v1",
			"cliff_section_ids": _cliff_section_ids.duplicate(),
			"cliff_min_grade": _cliff_min_grade,
			"lateral_offset_m": _lateral_offset_m,
			"height_m": _height_m,
			"depth_m": _depth_m,
			"jitter_m": _jitter_m,
			"sides": _sides,
			"low_frame_stride": _low_frame_stride,
			"frame_count": _frame_count,
			"span_count": _spans.size(),
			"closed": _closed,
			"bridge_ground": _bridge_ground.duplicate(true),
			"spans": spans,
			"element": _element.summary() if _element != null else null,
		}


# --- Option and refusal helpers -----------------------------------------------


static func _default_options() -> Dictionary:
	return {
		OPTION_CLIFF_SECTION_IDS: [],
		OPTION_CLIFF_MIN_GRADE: DEFAULT_CLIFF_MIN_GRADE,
		OPTION_CLIFF_LATERAL_OFFSET_M: DEFAULT_CLIFF_LATERAL_OFFSET_M,
		OPTION_CLIFF_HEIGHT_M: DEFAULT_CLIFF_HEIGHT_M,
		OPTION_CLIFF_DEPTH_M: DEFAULT_CLIFF_DEPTH_M,
		OPTION_CLIFF_JITTER_M: DEFAULT_CLIFF_JITTER_M,
		OPTION_CLIFF_SIDES: DEFAULT_CLIFF_SIDES,
		OPTION_LOW_FRAME_STRIDE: DEFAULT_LOW_FRAME_STRIDE,
		OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M: DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M,
		OPTION_MAX_DRAW_DISTANCE_M: DEFAULT_MAX_DRAW_DISTANCE_M,
		OPTION_BRIDGE_GROUND: {},
	}


static func _read_choice(p_value: Variant, p_label: String, p_choices: Array) -> Dictionary:
	if typeof(p_value) != TYPE_STRING:
		return CourseGeneratorContract.refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be one of %s" % [p_label, str(p_choices)],
			{"received": str(p_value)}
		)
	var value := str(p_value)
	if not p_choices.has(value):
		return CourseGeneratorContract.refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be one of %s" % [p_label, str(p_choices)],
			{"received": value}
		)
	return {"ok": true, "value": value}


static func _option_refusal(p_result: Dictionary, p_label: String) -> Dictionary:
	var refusal := refuse(
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"%s is not a valid generator option" % p_label,
		{"option": p_label, "received": str(p_result.get("value", ""))}
	)
	refusal["cliff"] = null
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
