class_name CourseSignGenerator
extends RefCounted

## Deterministic post-and-panel sign generator for an open or closed
## `RoadTransportFrame.FrameTable`.
##
## This is the bounded M2.4 sign slice. It places one sign mesh at each
## authored station, on a deterministic side of the road, and emits a single
## `CourseGeneratorElement` with one instance transform per sign. It builds no
## `ArrayMesh`, collision, materials, scene nodes, clock or RNG, and it does not
## claim M2.4 or milestone acceptance.
##
## Authored stations. `sign_stations` is an explicit array of stations in
## metres. The generator validates that every entry is a finite number in
## `[0, total_length_m]`, sorts them and removes duplicates within a small
## tolerance, so the authored list is the only placement input. An empty list
## succeeds with `sign.element == null` and zero instances.
##
## Placement. A sign base sits at `position + right * lateral - up *
## sign_ground_sink_m`, where `lateral` is the side sign times
## `width_m/2 + sign_lateral_offset_m`. The pose is linearly interpolated
## between the bracketing frame rows and re-orthonormalized. The panel text
## surface faces the road by default; `sign_face_toward_road = false` turns it
## away. The post and panel are one mesh in local space with the post base at
## the origin and the text normal along local -Z.
##
## Surfaces. The mesh carries `sign_post`, `sign_panel_text` (the road-facing
## panel face), `sign_panel_blank` (the opposite face) and `sign_panel_edge`.

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")
const CourseGeneratorShapes := preload("res://src/course/generators/course_generator_shapes.gd")

const RESULT_SCHEMA := "roadstorm.course_sign.v1"

const OPTION_SIGN_STATIONS := "sign_stations"
const OPTION_SIGN_SIDE := "sign_side"
const OPTION_SIGN_LATERAL_OFFSET_M := "sign_lateral_offset_m"
const OPTION_SIGN_GROUND_SINK_M := "sign_ground_sink_m"
const OPTION_SIGN_POST_HEIGHT_M := "sign_post_height_m"
const OPTION_SIGN_POST_WIDTH_M := "sign_post_width_m"
const OPTION_SIGN_PANEL_WIDTH_M := "sign_panel_width_m"
const OPTION_SIGN_PANEL_HEIGHT_M := "sign_panel_height_m"
const OPTION_SIGN_PANEL_THICKNESS_M := "sign_panel_thickness_m"
const OPTION_SIGN_PANEL_BOTTOM_OFFSET_M := "sign_panel_bottom_offset_m"
const OPTION_SIGN_FACE_TOWARD_ROAD := "sign_face_toward_road"
const OPTION_MAX_DRAW_DISTANCE_M := "max_draw_distance_m"
const OPTION_KEYS: Array = [
	OPTION_SIGN_STATIONS,
	OPTION_SIGN_SIDE,
	OPTION_SIGN_LATERAL_OFFSET_M,
	OPTION_SIGN_GROUND_SINK_M,
	OPTION_SIGN_POST_HEIGHT_M,
	OPTION_SIGN_POST_WIDTH_M,
	OPTION_SIGN_PANEL_WIDTH_M,
	OPTION_SIGN_PANEL_HEIGHT_M,
	OPTION_SIGN_PANEL_THICKNESS_M,
	OPTION_SIGN_PANEL_BOTTOM_OFFSET_M,
	OPTION_SIGN_FACE_TOWARD_ROAD,
	OPTION_MAX_DRAW_DISTANCE_M,
]

const DEFAULT_SIGN_SIDE := "right"
const DEFAULT_SIGN_LATERAL_OFFSET_M := 2.0
const DEFAULT_SIGN_GROUND_SINK_M := 0.05
const DEFAULT_SIGN_POST_HEIGHT_M := 2.6
const DEFAULT_SIGN_POST_WIDTH_M := 0.16
const DEFAULT_SIGN_PANEL_WIDTH_M := 2.4
const DEFAULT_SIGN_PANEL_HEIGHT_M := 1.2
const DEFAULT_SIGN_PANEL_THICKNESS_M := 0.08
const DEFAULT_SIGN_PANEL_BOTTOM_OFFSET_M := 0.35
const DEFAULT_SIGN_FACE_TOWARD_ROAD := true
const DEFAULT_MAX_DRAW_DISTANCE_M := 400.0

const SIDES := ["right", "left", "both", "alternate"]
const STATION_EPSILON_M := 1.0e-6


## Generates the sign element. On success returns
## `{ok:true, code:0, code_name:"none", error:"", diagnostic:<summary>,
## sign:SignResult}`. `sign.element` is null when `sign_stations` is empty. On
## failure returns a structured refusal with `sign:null` and no partial mesh.
static func generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary:
	var table_error := CourseGeneratorContract.validate_frame_table(p_table)
	if not table_error.is_empty():
		table_error["sign"] = null
		return table_error
	var table: RoadTransportFrame.FrameTable = p_table

	var options_result := CourseGeneratorContract.resolve_options(
		p_options, OPTION_KEYS, _default_options()
	)
	if not bool(options_result["ok"]):
		options_result["sign"] = null
		return options_result
	var options: Dictionary = options_result["options"]

	var stations_result := _read_station_list(
		options[OPTION_SIGN_STATIONS], table.total_length_m
	)
	if not bool(stations_result["ok"]):
		return _option_refusal(stations_result, OPTION_SIGN_STATIONS)
	var stations: Array[float] = stations_result["value"]

	var side_result := _read_choice(options[OPTION_SIGN_SIDE], OPTION_SIGN_SIDE, SIDES)
	if not bool(side_result["ok"]):
		return _option_refusal(side_result, OPTION_SIGN_SIDE)
	var side: String = side_result["value"]

	var lateral_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_SIGN_LATERAL_OFFSET_M], OPTION_SIGN_LATERAL_OFFSET_M
	)
	if not bool(lateral_result["ok"]):
		return _option_refusal(lateral_result, OPTION_SIGN_LATERAL_OFFSET_M)
	var lateral_offset := float(lateral_result["value"])

	var sink_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_SIGN_GROUND_SINK_M], OPTION_SIGN_GROUND_SINK_M
	)
	if not bool(sink_result["ok"]):
		return _option_refusal(sink_result, OPTION_SIGN_GROUND_SINK_M)
	var sink := float(sink_result["value"])

	var post_height_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_SIGN_POST_HEIGHT_M], OPTION_SIGN_POST_HEIGHT_M
	)
	if not bool(post_height_result["ok"]):
		return _option_refusal(post_height_result, OPTION_SIGN_POST_HEIGHT_M)
	var post_height := float(post_height_result["value"])

	var post_width_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_SIGN_POST_WIDTH_M], OPTION_SIGN_POST_WIDTH_M
	)
	if not bool(post_width_result["ok"]):
		return _option_refusal(post_width_result, OPTION_SIGN_POST_WIDTH_M)
	var post_width := float(post_width_result["value"])

	var panel_width_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_SIGN_PANEL_WIDTH_M], OPTION_SIGN_PANEL_WIDTH_M
	)
	if not bool(panel_width_result["ok"]):
		return _option_refusal(panel_width_result, OPTION_SIGN_PANEL_WIDTH_M)
	var panel_width := float(panel_width_result["value"])

	var panel_height_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_SIGN_PANEL_HEIGHT_M], OPTION_SIGN_PANEL_HEIGHT_M
	)
	if not bool(panel_height_result["ok"]):
		return _option_refusal(panel_height_result, OPTION_SIGN_PANEL_HEIGHT_M)
	var panel_height := float(panel_height_result["value"])

	var panel_thickness_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_SIGN_PANEL_THICKNESS_M], OPTION_SIGN_PANEL_THICKNESS_M
	)
	if not bool(panel_thickness_result["ok"]):
		return _option_refusal(panel_thickness_result, OPTION_SIGN_PANEL_THICKNESS_M)
	var panel_thickness := float(panel_thickness_result["value"])

	var panel_offset_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_SIGN_PANEL_BOTTOM_OFFSET_M], OPTION_SIGN_PANEL_BOTTOM_OFFSET_M
	)
	if not bool(panel_offset_result["ok"]):
		return _option_refusal(panel_offset_result, OPTION_SIGN_PANEL_BOTTOM_OFFSET_M)
	var panel_bottom_offset := float(panel_offset_result["value"])
	if panel_bottom_offset + panel_height > post_height:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"the sign panel must fit below the top of the post",
			{
				"post_height_m": post_height,
				"panel_height_m": panel_height,
				"panel_bottom_offset_m": panel_bottom_offset,
			},
			"sign"
		)

	var face_value: Variant = options[OPTION_SIGN_FACE_TOWARD_ROAD]
	if typeof(face_value) != TYPE_BOOL:
		return _option_refusal({"value": str(face_value)}, OPTION_SIGN_FACE_TOWARD_ROAD)
	var face_toward_road := bool(face_value)

	var max_draw_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_MAX_DRAW_DISTANCE_M], OPTION_MAX_DRAW_DISTANCE_M
	)
	if not bool(max_draw_result["ok"]):
		return _option_refusal(max_draw_result, OPTION_MAX_DRAW_DISTANCE_M)
	var max_draw := float(max_draw_result["value"])

	var mesh := _build_sign_mesh(
		post_height, post_width, panel_width, panel_height, panel_thickness, panel_bottom_offset
	)
	if mesh == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the sign mesh produced invalid mesh data",
			{},
			"sign"
		)

	var instances: Array[Dictionary] = []
	var side_counts := {"left": 0, "right": 0}
	for station_index in range(stations.size()):
		var station := float(stations[station_index])
		var pose := _pose_at_station(table, station)
		if pose.is_empty():
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"a sign station could not be interpolated",
				{"station_s": station},
				"sign"
			)
		for side_value in _side_signs(side, station_index):
			var side_sign := float(side_value)
			var lateral := side_sign * (float(pose["half_width"]) + lateral_offset)
			var base: Vector3 = (pose["position"] as Vector3) \
				+ (pose["right"] as Vector3) * lateral \
				- (pose["up"] as Vector3) * sink
			var orientation_sign := side_sign * (1.0 if face_toward_road else -1.0)
			var basis := Basis(
				(pose["forward"] as Vector3) * orientation_sign,
				pose["up"] as Vector3,
				(pose["right"] as Vector3) * orientation_sign
			)
			instances.append({
				"transform": Transform3D(basis, base),
				"variation": station_index % 2,
			})
			if side_sign < 0.0:
				side_counts["left"] += 1
			else:
				side_counts["right"] += 1

	var element: CourseGeneratorElement = null
	if not instances.is_empty():
		element = CourseGeneratorElement.make(
			"signs",
			"sign",
			[mesh],
			["medium"],
			[max_draw],
			max_draw,
			instances
		)
		if element == null:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"the sign element descriptor is inconsistent",
				{"instance_count": instances.size()},
				"sign"
			)

	var result := SignResult.new()
	result._element = element
	result._stations = stations
	result._instance_count = instances.size()
	result._side_counts = side_counts.duplicate()
	result._side = side
	result._lateral_offset_m = lateral_offset
	result._ground_sink_m = sink
	result._post_height_m = post_height
	result._post_width_m = post_width
	result._panel_width_m = panel_width
	result._panel_height_m = panel_height
	result._panel_thickness_m = panel_thickness
	result._panel_bottom_offset_m = panel_bottom_offset
	result._face_toward_road = face_toward_road
	result._frame_count = table.frame_count
	result._closed = table.closed
	return {
		"ok": true,
		"code": CourseGeneratorContract.Refusal.NONE,
		"code_name": CourseGeneratorContract.refusal_name(CourseGeneratorContract.Refusal.NONE),
		"error": "",
		"diagnostic": result.summary(),
		"sign": result,
	}


# --- Construction -------------------------------------------------------------


static func _read_station_list(p_value: Variant, p_total_length: float) -> Dictionary:
	if typeof(p_value) != TYPE_ARRAY:
		return CourseGeneratorContract.refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be an array of station numbers" % OPTION_SIGN_STATIONS,
			{"received_type": type_string(typeof(p_value))}
		)
	var raw: Array = p_value
	var stations: Array[float] = []
	for entry in raw:
		if typeof(entry) != TYPE_FLOAT and typeof(entry) != TYPE_INT:
			return CourseGeneratorContract.refuse(
				CourseGeneratorContract.Refusal.BAD_OPTIONS,
				"%s entries must be numbers" % OPTION_SIGN_STATIONS,
				{"received": str(entry)}
			)
		var station := float(entry)
		if not is_finite(station) or station < 0.0 or station > p_total_length + STATION_EPSILON_M:
			return CourseGeneratorContract.refuse(
				CourseGeneratorContract.Refusal.BAD_OPTIONS,
				"%s entries must be finite stations inside [0, total_length_m]" % OPTION_SIGN_STATIONS,
				{"received": station, "total_length_m": p_total_length}
			)
		stations.append(station)
	stations.sort()
	var deduped: Array[float] = []
	for station in stations:
		if deduped.is_empty() or station - float(deduped[deduped.size() - 1]) > STATION_EPSILON_M:
			deduped.append(station)
	return {"ok": true, "value": deduped}


static func _side_signs(p_side: String, p_station_index: int) -> Array:
	if p_side == "left":
		return [-1.0]
	if p_side == "right":
		return [1.0]
	if p_side == "alternate":
		return [1.0 if p_station_index % 2 == 0 else -1.0]
	return [-1.0, 1.0]


static func _pose_at_station(p_table: RoadTransportFrame.FrameTable, p_s: float) -> Dictionary:
	var frames: Array = p_table.frames
	if frames.is_empty():
		return {}
	var count := frames.size()
	if p_s <= float(frames[0]["s"]):
		return _pose_from_frame(frames[0])
	if p_s >= float(frames[count - 1]["s"]):
		return _pose_from_frame(frames[count - 1])
	var index := 0
	while index < count - 2 and float(frames[index + 1]["s"]) < p_s:
		index += 1
	var a: Dictionary = frames[index]
	var b: Dictionary = frames[index + 1]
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


## Builds the sign mesh in local space: a post box from y=0 to post_height and
## a panel box whose road-facing face is local -Z. Returns null on invalid data.
static func _build_sign_mesh(
	p_post_height: float,
	p_post_width: float,
	p_panel_width: float,
	p_panel_height: float,
	p_panel_thickness: float,
	p_panel_bottom_offset: float
) -> CourseGeneratorMesh:
	var builder := CourseGeneratorMesh.Builder.new()
	var surface_post := builder.add_surface("sign_post")
	var surface_text := builder.add_surface("sign_panel_text")
	var surface_blank := builder.add_surface("sign_panel_blank")
	var surface_edge := builder.add_surface("sign_panel_edge")
	var post_triangles := CourseGeneratorShapes.add_box(
		builder,
		Vector3(-p_post_width * 0.5, 0.0, -p_post_width * 0.5),
		Vector3(p_post_width * 0.5, p_post_height, p_post_width * 0.5),
		surface_post
	)
	if post_triangles < 0:
		return null

	var y0 := p_post_height - p_panel_bottom_offset - p_panel_height
	var y1 := p_post_height - p_panel_bottom_offset
	var half_width := p_panel_width * 0.5
	var half_thickness := p_panel_thickness * 0.5
	# Every face owns its four corners so each surface name has vertices.
	var faces := [
		{
			"corners": [
				Vector3(-half_width, y0, -half_thickness),
				Vector3(half_width, y0, -half_thickness),
				Vector3(half_width, y1, -half_thickness),
				Vector3(-half_width, y1, -half_thickness),
			],
			"normal": Vector3.FORWARD,
			"surface": surface_text,
		},
		{
			"corners": [
				Vector3(-half_width, y0, half_thickness),
				Vector3(half_width, y0, half_thickness),
				Vector3(half_width, y1, half_thickness),
				Vector3(-half_width, y1, half_thickness),
			],
			"normal": Vector3.BACK,
			"surface": surface_blank,
		},
		{
			"corners": [
				Vector3(-half_width, y0, -half_thickness),
				Vector3(-half_width, y0, half_thickness),
				Vector3(-half_width, y1, half_thickness),
				Vector3(-half_width, y1, -half_thickness),
			],
			"normal": Vector3.LEFT,
			"surface": surface_edge,
		},
		{
			"corners": [
				Vector3(half_width, y0, -half_thickness),
				Vector3(half_width, y0, half_thickness),
				Vector3(half_width, y1, half_thickness),
				Vector3(half_width, y1, -half_thickness),
			],
			"normal": Vector3.RIGHT,
			"surface": surface_edge,
		},
		{
			"corners": [
				Vector3(-half_width, y0, -half_thickness),
				Vector3(half_width, y0, -half_thickness),
				Vector3(half_width, y0, half_thickness),
				Vector3(-half_width, y0, half_thickness),
			],
			"normal": Vector3.DOWN,
			"surface": surface_edge,
		},
		{
			"corners": [
				Vector3(-half_width, y1, -half_thickness),
				Vector3(half_width, y1, -half_thickness),
				Vector3(half_width, y1, half_thickness),
				Vector3(-half_width, y1, half_thickness),
			],
			"normal": Vector3.UP,
			"surface": surface_edge,
		},
	]
	for face in faces:
		var indices := _add_face(
			builder, face["corners"], face["normal"], face["surface"]
		)
		if indices.is_empty():
			return null
		builder.add_quad(
			int(indices[0]), int(indices[1]), int(indices[2]), int(indices[3]),
			face["normal"]
		)
	return builder.build()


## Adds four fresh vertices for one planar face and returns their indices.
static func _add_face(
	p_builder: CourseGeneratorMesh.Builder,
	p_corners: Array,
	p_normal: Vector3,
	p_surface: int
) -> Array:
	if p_corners.size() != 4:
		return []
	var indices := []
	for corner in p_corners:
		var position: Vector3 = corner
		if not is_finite(position.x) or not is_finite(position.y) or not is_finite(position.z):
			return []
		indices.append(p_builder.add_vertex(
			position, p_normal, Vector2(position.x, position.y), p_surface
		))
	return indices


# --- Result container --------------------------------------------------------


## Successful sign result: the shared element descriptor (null when no station
## was authored), the sorted station list and the placement options.
class SignResult extends RefCounted:
	var _element: CourseGeneratorElement
	var _stations: Array[float] = []
	var _instance_count := 0
	var _side_counts: Dictionary = {}
	var _side := ""
	var _lateral_offset_m := 0.0
	var _ground_sink_m := 0.0
	var _post_height_m := 0.0
	var _post_width_m := 0.0
	var _panel_width_m := 0.0
	var _panel_height_m := 0.0
	var _panel_thickness_m := 0.0
	var _panel_bottom_offset_m := 0.0
	var _face_toward_road := false
	var _frame_count := 0
	var _closed := false

	var element: CourseGeneratorElement: get = _get_element
	var station_count: int: get = _get_station_count
	var instance_count: int: get = _get_instance_count
	var side_counts: Dictionary: get = _get_side_counts


	func _get_element() -> CourseGeneratorElement:
		return _element

	func _get_station_count() -> int:
		return _stations.size()

	func _get_instance_count() -> int:
		return _instance_count

	func _get_side_counts() -> Dictionary:
		return _side_counts.duplicate()


	func summary() -> Dictionary:
		return {
			"schema": "roadstorm.course_sign.v1",
			"side": _side,
			"lateral_offset_m": _lateral_offset_m,
			"ground_sink_m": _ground_sink_m,
			"post_height_m": _post_height_m,
			"post_width_m": _post_width_m,
			"panel_width_m": _panel_width_m,
			"panel_height_m": _panel_height_m,
			"panel_thickness_m": _panel_thickness_m,
			"panel_bottom_offset_m": _panel_bottom_offset_m,
			"face_toward_road": _face_toward_road,
			"frame_count": _frame_count,
			"station_count": _stations.size(),
			"instance_count": _instance_count,
			"side_counts": _side_counts.duplicate(),
			"stations": _stations.duplicate(),
			"closed": _closed,
			"element": _element.summary() if _element != null else null,
		}


# --- Option and refusal helpers -----------------------------------------------


static func _default_options() -> Dictionary:
	return {
		OPTION_SIGN_STATIONS: [],
		OPTION_SIGN_SIDE: DEFAULT_SIGN_SIDE,
		OPTION_SIGN_LATERAL_OFFSET_M: DEFAULT_SIGN_LATERAL_OFFSET_M,
		OPTION_SIGN_GROUND_SINK_M: DEFAULT_SIGN_GROUND_SINK_M,
		OPTION_SIGN_POST_HEIGHT_M: DEFAULT_SIGN_POST_HEIGHT_M,
		OPTION_SIGN_POST_WIDTH_M: DEFAULT_SIGN_POST_WIDTH_M,
		OPTION_SIGN_PANEL_WIDTH_M: DEFAULT_SIGN_PANEL_WIDTH_M,
		OPTION_SIGN_PANEL_HEIGHT_M: DEFAULT_SIGN_PANEL_HEIGHT_M,
		OPTION_SIGN_PANEL_THICKNESS_M: DEFAULT_SIGN_PANEL_THICKNESS_M,
		OPTION_SIGN_PANEL_BOTTOM_OFFSET_M: DEFAULT_SIGN_PANEL_BOTTOM_OFFSET_M,
		OPTION_SIGN_FACE_TOWARD_ROAD: DEFAULT_SIGN_FACE_TOWARD_ROAD,
		OPTION_MAX_DRAW_DISTANCE_M: DEFAULT_MAX_DRAW_DISTANCE_M,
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
	refusal["sign"] = null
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
