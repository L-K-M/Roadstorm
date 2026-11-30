class_name CourseBarrierGenerator
extends RefCounted

## Deterministic low barrier generator for an open or closed
## `RoadTransportFrame.FrameTable`.
##
## This is the bounded M2.4 barrier slice. It sweeps a low rectangular wall
## along both road edges and emits the wall as a two-level `CourseGeneratorElement`
## (medium rows and a strided low row set). It also emits a reusable post mesh
## and one instance transform per post at a fixed station spacing on both
## edges, as a second `CourseGeneratorElement`. The post element is the shared
## instancing descriptor's primary consumer: a renderer can draw the post mesh
## at every transform without a running scene.
##
## Placement. The barrier centreline sits `width_m/2 + edge_offset_m` from the
## frame origin in the frame's right direction on both sides. The wall is a box
## of `wall_width_m` by `wall_height_m` sitting on the frame elevation; the
## posts are `post_width_m` by `post_height_m` boxes whose base is the barrier
## centreline. Both follow the frame elevation, grade and bank.
##
## Posts. Post stations are exact multiples of `post_spacing_m` from s=0. A
## closed table excludes the station at `total_length_m` because it coincides
## with s=0; an open table includes it when it lands exactly on the final
## station. Each post pose is linearly interpolated between the bracketing
## frame rows and re-orthonormalized, so the spacing along the centreline is
## the requested spacing rather than a frame-quantized approximation.
##
## The generator is pure: no scene, physics body, clock, RNG or file access,
## no `ArrayMesh`, collision, materials or scene nodes, and no claim of M2.4 or
## milestone acceptance.

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")

const RESULT_SCHEMA := "roadstorm.course_barrier.v1"

const OPTION_EDGE_OFFSET_M := "edge_offset_m"
const OPTION_WALL_WIDTH_M := "wall_width_m"
const OPTION_WALL_HEIGHT_M := "wall_height_m"
const OPTION_POST_WIDTH_M := "post_width_m"
const OPTION_POST_HEIGHT_M := "post_height_m"
const OPTION_POST_SPACING_M := "post_spacing_m"
const OPTION_LOW_FRAME_STRIDE := "low_frame_stride"
const OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M := "medium_lod_switch_distance_m"
const OPTION_MAX_DRAW_DISTANCE_M := "max_draw_distance_m"
const OPTION_KEYS: Array = [
	OPTION_EDGE_OFFSET_M,
	OPTION_WALL_WIDTH_M,
	OPTION_WALL_HEIGHT_M,
	OPTION_POST_WIDTH_M,
	OPTION_POST_HEIGHT_M,
	OPTION_POST_SPACING_M,
	OPTION_LOW_FRAME_STRIDE,
	OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M,
	OPTION_MAX_DRAW_DISTANCE_M,
]

const DEFAULT_EDGE_OFFSET_M := 1.0
const DEFAULT_WALL_WIDTH_M := 0.4
const DEFAULT_WALL_HEIGHT_M := 0.9
const DEFAULT_POST_WIDTH_M := 0.3
const DEFAULT_POST_HEIGHT_M := 1.05
const DEFAULT_POST_SPACING_M := 6.0
const DEFAULT_LOW_FRAME_STRIDE := 4
const DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M := 120.0
const DEFAULT_MAX_DRAW_DISTANCE_M := 400.0
const STATION_EPSILON_M := 1.0e-9


## Generates the barrier wall and posts. On success returns
## `{ok:true, code:0, code_name:"none", error:"", diagnostic:<summary>,
## barrier:BarrierResult}`. On failure returns a structured refusal with
## `barrier:null` and no partial mesh.
static func generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary:
	var table_error := CourseGeneratorContract.validate_frame_table(p_table)
	if not table_error.is_empty():
		table_error["barrier"] = null
		return table_error
	var table: RoadTransportFrame.FrameTable = p_table

	var options_result := CourseGeneratorContract.resolve_options(
		p_options, OPTION_KEYS, _default_options()
	)
	if not bool(options_result["ok"]):
		options_result["barrier"] = null
		return options_result
	var options: Dictionary = options_result["options"]

	var edge_offset_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_EDGE_OFFSET_M], OPTION_EDGE_OFFSET_M
	)
	if not bool(edge_offset_result["ok"]):
		return _option_refusal(edge_offset_result, OPTION_EDGE_OFFSET_M)
	var edge_offset := float(edge_offset_result["value"])

	var wall_width_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_WALL_WIDTH_M], OPTION_WALL_WIDTH_M
	)
	if not bool(wall_width_result["ok"]):
		return _option_refusal(wall_width_result, OPTION_WALL_WIDTH_M)
	var wall_width := float(wall_width_result["value"])

	var wall_height_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_WALL_HEIGHT_M], OPTION_WALL_HEIGHT_M
	)
	if not bool(wall_height_result["ok"]):
		return _option_refusal(wall_height_result, OPTION_WALL_HEIGHT_M)
	var wall_height := float(wall_height_result["value"])

	var post_width_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_POST_WIDTH_M], OPTION_POST_WIDTH_M
	)
	if not bool(post_width_result["ok"]):
		return _option_refusal(post_width_result, OPTION_POST_WIDTH_M)
	var post_width := float(post_width_result["value"])

	var post_height_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_POST_HEIGHT_M], OPTION_POST_HEIGHT_M
	)
	if not bool(post_height_result["ok"]):
		return _option_refusal(post_height_result, OPTION_POST_HEIGHT_M)
	var post_height := float(post_height_result["value"])

	var post_spacing_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_POST_SPACING_M], OPTION_POST_SPACING_M
	)
	if not bool(post_spacing_result["ok"]):
		return _option_refusal(post_spacing_result, OPTION_POST_SPACING_M)
	var post_spacing := float(post_spacing_result["value"])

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
			"barrier"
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
			"barrier"
		)

	var rows := _build_rows(table.frames, table.closed)
	if rows.size() < 2:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"a closed table needs at least two unique frame rows for a barrier",
			{"unique_row_count": rows.size()},
			"barrier"
		)

	var medium_rows := _select_rows(rows, 1)
	var low_rows := _select_rows(rows, stride)
	var medium_wall := _build_wall_mesh(
		medium_rows, edge_offset, wall_width, wall_height, table.closed
	)
	if medium_wall == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the medium barrier wall produced invalid mesh data",
			{"row_count": medium_rows.size()},
			"barrier"
		)
	var low_wall := _build_wall_mesh(
		low_rows, edge_offset, wall_width, wall_height, table.closed
	)
	if low_wall == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the low barrier wall produced invalid mesh data",
			{"row_count": low_rows.size()},
			"barrier"
		)
	var post_mesh := _build_post_mesh(post_width, post_height)
	if post_mesh == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the barrier post mesh produced invalid mesh data",
			{},
			"barrier"
		)

	var wall_element := CourseGeneratorElement.make(
		"barrier_wall",
		"barrier",
		[medium_wall, low_wall],
		["medium", "low"],
		[switch_distance, max_draw],
		max_draw,
		[{"transform": Transform3D(), "variation": 0}]
	)
	if wall_element == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the barrier wall element descriptor is inconsistent",
			{},
			"barrier"
		)

	var pose_rows := _build_pose_rows(table)
	var stations := _post_stations(table, post_spacing)
	var instances: Array[Dictionary] = []
	for station in stations:
		var pose := _pose_at_station(pose_rows, float(station))
		if pose.is_empty():
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"a barrier post station could not be interpolated",
				{"station_s": float(station)},
				"barrier"
			)
		for side in [-1.0, 1.0]:
			var side_value := float(side)
			var lateral: float = side_value * (float(pose["half_width"]) + edge_offset)
			var base: Vector3 = (pose["position"] as Vector3) + (pose["right"] as Vector3) * lateral
			var basis := Basis(pose["right"], pose["up"], -pose["forward"])
			instances.append({
				"transform": Transform3D(basis, base),
				"variation": 0,
			})

	var posts_element := CourseGeneratorElement.make(
		"barrier_posts",
		"barrier_post",
		[post_mesh],
		["medium"],
		[max_draw],
		max_draw,
		instances
	)
	if posts_element == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the barrier posts element descriptor is inconsistent",
			{"instance_count": instances.size()},
			"barrier"
		)

	var result := BarrierResult.new()
	result._wall = wall_element
	result._posts = posts_element
	result._post_stations = stations
	result._post_spacing_m = post_spacing
	result._edge_offset_m = edge_offset
	result._wall_width_m = wall_width
	result._wall_height_m = wall_height
	result._post_width_m = post_width
	result._post_height_m = post_height
	result._low_frame_stride = stride
	result._frame_count = table.frame_count
	result._unique_row_count = rows.size()
	result._medium_row_count = medium_rows.size()
	result._low_row_count = low_rows.size()
	result._closed = table.closed
	return {
		"ok": true,
		"code": CourseGeneratorContract.Refusal.NONE,
		"code_name": CourseGeneratorContract.refusal_name(CourseGeneratorContract.Refusal.NONE),
		"error": "",
		"diagnostic": result.summary(),
		"barrier": result,
	}


# --- Row and pose construction ------------------------------------------------


static func _build_rows(p_frames: Array, p_closed: bool) -> Array:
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
		})
	return rows


static func _build_pose_rows(p_table: RoadTransportFrame.FrameTable) -> Array:
	var rows := _build_rows(p_table.frames, p_table.closed)
	if p_table.closed:
		var first: Dictionary = p_table.frames[0]
		rows.append({
			"index": p_table.frames.size() - 1,
			"s": p_table.total_length_m,
			"position": first["position"],
			"forward": first["forward"],
			"right": first["right"],
			"up": first["up"],
			"half_width": float(first["width_m"]) * 0.5,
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


static func _pose_at_station(p_rows: Array, p_s: float) -> Dictionary:
	if p_rows.is_empty():
		return {}
	var count := p_rows.size()
	if p_s <= float(p_rows[0]["s"]):
		return p_rows[0]
	if p_s >= float(p_rows[count - 1]["s"]):
		return p_rows[count - 1]
	var index := 0
	while index < count - 2 and float(p_rows[index + 1]["s"]) < p_s:
		index += 1
	var a: Dictionary = p_rows[index]
	var b: Dictionary = p_rows[index + 1]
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
	var position: Vector3 = (a["position"] as Vector3).lerp(b["position"], t)
	var half_width := lerpf(float(a["half_width"]), float(b["half_width"]), t)
	return {
		"position": position,
		"forward": forward,
		"right": right,
		"up": up,
		"half_width": half_width,
		"s": p_s,
	}


static func _post_stations(p_table: RoadTransportFrame.FrameTable, p_spacing: float) -> Array:
	var stations := []
	var total := p_table.total_length_m
	var index := 0
	while true:
		var station := float(index) * p_spacing
		if station > total + STATION_EPSILON_M:
			break
		if p_table.closed and station >= total - STATION_EPSILON_M:
			break
		stations.append(station)
		index += 1
	return stations


# --- Wall mesh ---------------------------------------------------------------


static func _build_wall_mesh(
	p_rows: Array,
	p_edge_offset: float,
	p_wall_width: float,
	p_wall_height: float,
	p_closed: bool
) -> CourseGeneratorMesh:
	var builder := CourseGeneratorMesh.Builder.new()
	var surface_top := builder.add_surface("barrier_top")
	var surface_inner := builder.add_surface("barrier_inner")
	var surface_outer := builder.add_surface("barrier_outer")
	var row_count := p_rows.size()
	var grid: Array = []
	for row in p_rows:
		var half_width := float(row["half_width"])
		var row_sides := []
		for side in [-1.0, 1.0]:
			var side_value := float(side)
			var center: float = side_value * (half_width + p_edge_offset)
			# The inner face points toward the road centre; the outer face points
			# away. The sign keeps those names correct on both road edges.
			var inner_lateral: float = center - side_value * p_wall_width * 0.5
			var outer_lateral: float = center + side_value * p_wall_width * 0.5
			var inner_bottom: Vector3 = (
				(row["position"] as Vector3) + (row["right"] as Vector3) * inner_lateral
			)
			var outer_bottom: Vector3 = (
				(row["position"] as Vector3) + (row["right"] as Vector3) * outer_lateral
			)
			var inner_top: Vector3 = inner_bottom + (row["up"] as Vector3) * p_wall_height
			var outer_top: Vector3 = outer_bottom + (row["up"] as Vector3) * p_wall_height
			var uv_inner_bottom := Vector2(0.0, float(row["s"]))
			var uv_outer_bottom := Vector2(1.0, float(row["s"]))
			var uv_inner_top := Vector2(0.0, float(row["s"]))
			var uv_outer_top := Vector2(1.0, float(row["s"]))
			var side_indices := {
				"top_a": builder.add_vertex(inner_top, row["up"], uv_inner_top, surface_top),
				"top_b": builder.add_vertex(outer_top, row["up"], uv_outer_top, surface_top),
				"outer_a": builder.add_vertex(
					outer_bottom, side_value * (row["right"] as Vector3), uv_outer_bottom, surface_outer
				),
				"outer_b": builder.add_vertex(
					outer_top, side_value * (row["right"] as Vector3), uv_outer_top, surface_outer
				),
				"inner_a": builder.add_vertex(
					inner_bottom, -side_value * (row["right"] as Vector3), uv_inner_bottom, surface_inner
				),
				"inner_b": builder.add_vertex(
					inner_top, -side_value * (row["right"] as Vector3), uv_inner_top, surface_inner
				),
			}
			row_sides.append(side_indices)
		grid.append(row_sides)

	var segment_count := row_count if p_closed else row_count - 1
	for index in range(segment_count):
		var next_index := (index + 1) % row_count
		for side_index in range(2):
			var a: Dictionary = grid[index][side_index]
			var b: Dictionary = grid[next_index][side_index]
			builder.add_quad(
				int(a["top_a"]), int(a["top_b"]), int(b["top_b"]), int(b["top_a"]),
				(p_rows[index]["up"] as Vector3)
			)
			var side_value := -1.0 if side_index == 0 else 1.0
			builder.add_quad(
				int(a["outer_a"]), int(a["outer_b"]), int(b["outer_b"]), int(b["outer_a"]),
				side_value * (p_rows[index]["right"] as Vector3)
			)
			builder.add_quad(
				int(a["inner_a"]), int(a["inner_b"]), int(b["inner_b"]), int(b["inner_a"]),
				-side_value * (p_rows[index]["right"] as Vector3)
			)
	return builder.build()


# --- Post mesh ---------------------------------------------------------------


static func _build_post_mesh(p_width: float, p_height: float) -> CourseGeneratorMesh:
	var builder := CourseGeneratorMesh.Builder.new()
	var surface := builder.add_surface("barrier_post")
	var half_width := p_width * 0.5
	var corners := [
		Vector3(-half_width, 0.0, -half_width),
		Vector3(half_width, 0.0, -half_width),
		Vector3(half_width, 0.0, half_width),
		Vector3(-half_width, 0.0, half_width),
	]
	var top_corners := []
	for corner in corners:
		top_corners.append(corner + Vector3.UP * p_height)
	var bottom_indices := []
	var top_indices := []
	for corner in corners:
		bottom_indices.append(builder.add_vertex(corner, Vector3.DOWN, Vector2.ZERO, surface))
	for corner in top_corners:
		top_indices.append(builder.add_vertex(corner, Vector3.UP, Vector2.ZERO, surface))
	for index in range(4):
		var next_index := (index + 1) % 4
		# Sides face outward from the post centre.
		var outward: Vector3 = ((corners[index] as Vector3) + (corners[next_index] as Vector3)).normalized()
		if outward.length_squared() <= 0.0:
			return null
		builder.add_quad(
			int(bottom_indices[index]),
			int(bottom_indices[next_index]),
			int(top_indices[next_index]),
			int(top_indices[index]),
			outward
		)
	builder.add_quad(
		int(top_indices[0]), int(top_indices[1]), int(top_indices[2]), int(top_indices[3]),
		Vector3.UP
	)
	return builder.build()


# --- Result container --------------------------------------------------------


## Successful barrier result: the wall element, the post element and the exact
## post station list.
class BarrierResult extends RefCounted:
	var _wall: CourseGeneratorElement
	var _posts: CourseGeneratorElement
	var _post_stations: Array = []
	var _post_spacing_m := 0.0
	var _edge_offset_m := 0.0
	var _wall_width_m := 0.0
	var _wall_height_m := 0.0
	var _post_width_m := 0.0
	var _post_height_m := 0.0
	var _low_frame_stride := 0
	var _frame_count := 0
	var _unique_row_count := 0
	var _medium_row_count := 0
	var _low_row_count := 0
	var _closed := false

	var wall: CourseGeneratorElement: get = _get_wall
	var posts: CourseGeneratorElement: get = _get_posts
	var post_stations: Array: get = _get_post_stations
	var post_count: int: get = _get_post_count
	var post_spacing_m: float: get = _get_post_spacing_m


	func _get_wall() -> CourseGeneratorElement:
		return _wall

	func _get_posts() -> CourseGeneratorElement:
		return _posts

	func _get_post_stations() -> Array:
		return _post_stations.duplicate()

	func _get_post_count() -> int:
		return _post_stations.size()

	func _get_post_spacing_m() -> float:
		return _post_spacing_m


	func summary() -> Dictionary:
		return {
			"schema": "roadstorm.course_barrier.v1",
			"edge_offset_m": _edge_offset_m,
			"wall_width_m": _wall_width_m,
			"wall_height_m": _wall_height_m,
			"post_width_m": _post_width_m,
			"post_height_m": _post_height_m,
			"post_spacing_m": _post_spacing_m,
			"low_frame_stride": _low_frame_stride,
			"frame_count": _frame_count,
			"unique_row_count": _unique_row_count,
			"medium_row_count": _medium_row_count,
			"low_row_count": _low_row_count,
			"post_count": _post_stations.size(),
			"post_stations": _post_stations.duplicate(),
			"closed": _closed,
			"wall": _wall.summary(),
			"posts": _posts.summary(),
		}


# --- Option and refusal helpers -----------------------------------------------


static func _default_options() -> Dictionary:
	return {
		OPTION_EDGE_OFFSET_M: DEFAULT_EDGE_OFFSET_M,
		OPTION_WALL_WIDTH_M: DEFAULT_WALL_WIDTH_M,
		OPTION_WALL_HEIGHT_M: DEFAULT_WALL_HEIGHT_M,
		OPTION_POST_WIDTH_M: DEFAULT_POST_WIDTH_M,
		OPTION_POST_HEIGHT_M: DEFAULT_POST_HEIGHT_M,
		OPTION_POST_SPACING_M: DEFAULT_POST_SPACING_M,
		OPTION_LOW_FRAME_STRIDE: DEFAULT_LOW_FRAME_STRIDE,
		OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M: DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M,
		OPTION_MAX_DRAW_DISTANCE_M: DEFAULT_MAX_DRAW_DISTANCE_M,
	}


static func _option_refusal(p_result: Dictionary, p_label: String) -> Dictionary:
	var refusal := refuse(
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"%s is not a valid generator option" % p_label,
		{"option": p_label, "received": str(p_result.get("value", ""))}
	)
	refusal["barrier"] = null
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
