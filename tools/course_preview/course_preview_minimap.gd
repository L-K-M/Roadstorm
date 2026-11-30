class_name CoursePreviewMinimap
extends RefCounted
## Deterministic top-down minimap data over a transported road frame table.
##
## The minimap is an orthographic plan view of the centreline with checkpoint
## gate marks. World +X maps to image +x; world -Z (road forward) maps to image
## -y, so the course runs upward on the image. The projection fits the
## centreline bounds with a fixed pixel margin and a uniform scale. It exports
## pure data; the PNG is written by `CoursePreviewRaster`.

const CoursePreviewSampling := preload(
	"res://tools/course_preview/course_preview_sampling.gd"
)
const CoursePreviewUtil := preload("res://tools/course_preview/course_preview_util.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")

const RESULT_SCHEMA := "roadstorm.course_preview_minimap.v1"

const OPTION_IMAGE_WIDTH := "image_width"
const OPTION_IMAGE_HEIGHT := "image_height"
const OPTION_MARGIN_PX := "margin_px"
const OPTION_POINT_COUNT := "point_count"
const OPTION_LINE_WIDTH_PX := "line_width_px"
const OPTION_GATE_TICK_LENGTH_PX := "gate_tick_length_px"
const OPTION_BACKGROUND_COLOR := "background_color"
const OPTION_ROAD_COLOR := "road_color"
const OPTION_GATE_COLOR := "gate_color"
const OPTION_START_COLOR := "start_color"
const OPTION_KEYS: Array = [
	OPTION_IMAGE_WIDTH,
	OPTION_IMAGE_HEIGHT,
	OPTION_MARGIN_PX,
	OPTION_POINT_COUNT,
	OPTION_LINE_WIDTH_PX,
	OPTION_GATE_TICK_LENGTH_PX,
	OPTION_BACKGROUND_COLOR,
	OPTION_ROAD_COLOR,
	OPTION_GATE_COLOR,
	OPTION_START_COLOR,
]

const DEFAULT_IMAGE_WIDTH := 512
const MIN_IMAGE_WIDTH := 32
const MAX_IMAGE_WIDTH := 2048
const DEFAULT_IMAGE_HEIGHT := 512
const MIN_IMAGE_HEIGHT := 32
const MAX_IMAGE_HEIGHT := 2048
const DEFAULT_MARGIN_PX := 24
const MIN_MARGIN_PX := 0
const MAX_MARGIN_PX := 512
const DEFAULT_POINT_COUNT := 256
const MIN_POINT_COUNT := 2
const MAX_POINT_COUNT := 4096
const DEFAULT_LINE_WIDTH_PX := 3
const MIN_LINE_WIDTH_PX := 1
const MAX_LINE_WIDTH_PX := 64
const DEFAULT_GATE_TICK_LENGTH_PX := 14
const MIN_GATE_TICK_LENGTH_PX := 1
const MAX_GATE_TICK_LENGTH_PX := 256

const DEFAULT_BACKGROUND_COLOR := [18, 20, 24]
const DEFAULT_ROAD_COLOR := [220, 220, 220]
const DEFAULT_GATE_COLOR := [255, 200, 60]
const DEFAULT_START_COLOR := [90, 220, 120]

## A planar extent below this is treated as a straight-line course so the
## uniform scale stays finite.
const MIN_EXTENT_M := 1.0e-6

const REFUSAL_NAMES := {
	0: "none",
	1: "bad_table",
	2: "table_inconsistent",
	3: "bad_progress",
	4: "course_mismatch",
	5: "bad_options",
	6: "bad_bounds",
	7: "nonfinite_derived_state",
}

const PROJECTION_POLICY := (
	"orthographic plan view: image_x = offset_x + (x_m - min_x_m) * scale, "
	+ "image_y = offset_y + (max_z_m - z_m) * scale; world -Z (road forward) "
	+ "points up the image; the scale is uniform and fits the centreline bounds "
	+ "inside the pixel margin"
)
const GATE_POLICY := (
	"each gate is drawn as a tick through its centreline point, perpendicular "
	+ "to the road in world XZ, with a fixed pixel length; the seam gate uses "
	+ "the start colour"
)


enum Refusal {
	NONE = 0,
	BAD_TABLE,
	TABLE_INCONSISTENT,
	BAD_PROGRESS,
	COURSE_MISMATCH,
	BAD_OPTIONS,
	BAD_BOUNDS,
	NONFINITE_DERIVED_STATE,
}


class Minimap extends RefCounted:
	var _course_id := ""
	var _revision := ""
	var _closed := false
	var _image_width := 0
	var _image_height := 0
	var _margin_px := 0
	var _scale_px_per_m := 0.0
	var _bounds: Dictionary = {}
	var _points: Array = []
	var _gates: Array = []
	var _options: Dictionary = {}

	var schema: String: get = _get_schema
	var course_id: String: get = _get_course_id
	var revision: String: get = _get_revision
	var closed: bool: get = _get_closed
	var image_width: int: get = _get_image_width
	var image_height: int: get = _get_image_height
	var margin_px: int: get = _get_margin_px
	var scale_px_per_m: float: get = _get_scale_px_per_m
	var bounds: Dictionary: get = _get_bounds
	var point_count: int: get = _get_point_count
	var gate_count: int: get = _get_gate_count
	var points: Array: get = _get_points
	var gates: Array: get = _get_gates
	var options: Dictionary: get = _get_options
	var projection_policy: String: get = _get_projection_policy
	var gate_policy: String: get = _get_gate_policy

	static func make(
		p_course_id: String,
		p_revision: String,
		p_closed: bool,
		p_image_width: int,
		p_image_height: int,
		p_margin_px: int,
		p_scale_px_per_m: float,
		p_bounds: Dictionary,
		p_points: Array,
		p_gates: Array,
		p_options: Dictionary
	) -> Minimap:
		var minimap := Minimap.new()
		minimap._course_id = p_course_id
		minimap._revision = p_revision
		minimap._closed = p_closed
		minimap._image_width = p_image_width
		minimap._image_height = p_image_height
		minimap._margin_px = p_margin_px
		minimap._scale_px_per_m = p_scale_px_per_m
		minimap._bounds = p_bounds.duplicate(true)
		minimap._points = p_points.duplicate(true)
		minimap._gates = p_gates.duplicate(true)
		minimap._options = p_options.duplicate(true)
		return minimap

	func _get_schema() -> String:
		return RESULT_SCHEMA

	func _get_course_id() -> String:
		return _course_id

	func _get_revision() -> String:
		return _revision

	func _get_closed() -> bool:
		return _closed

	func _get_image_width() -> int:
		return _image_width

	func _get_image_height() -> int:
		return _image_height

	func _get_margin_px() -> int:
		return _margin_px

	func _get_scale_px_per_m() -> float:
		return _scale_px_per_m

	func _get_bounds() -> Dictionary:
		return _bounds.duplicate(true)

	func _get_point_count() -> int:
		return _points.size()

	func _get_gate_count() -> int:
		return _gates.size()

	func _get_points() -> Array:
		return _points.duplicate(true)

	func _get_gates() -> Array:
		return _gates.duplicate(true)

	func _get_options() -> Dictionary:
		return _options.duplicate(true)

	func _get_projection_policy() -> String:
		return PROJECTION_POLICY

	func _get_gate_policy() -> String:
		return GATE_POLICY

	func summary() -> Dictionary:
		return {
			"schema": RESULT_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"image_width": _image_width,
			"image_height": _image_height,
			"point_count": _points.size(),
			"gate_count": _gates.size(),
			"scale_px_per_m": _scale_px_per_m,
			"projection_policy": PROJECTION_POLICY,
			"gate_policy": GATE_POLICY,
		}

	func to_dictionary() -> Dictionary:
		return {
			"schema": RESULT_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"image_width": _image_width,
			"image_height": _image_height,
			"margin_px": _margin_px,
			"scale_px_per_m": _scale_px_per_m,
			"bounds": _bounds.duplicate(true),
			"point_count": _points.size(),
			"gate_count": _gates.size(),
			"options": _options.duplicate(true),
			"projection_policy": PROJECTION_POLICY,
			"gate_policy": GATE_POLICY,
			"points": _points.duplicate(true),
			"gates": _gates.duplicate(true),
		}


static func refusal_name(p_code: int) -> String:
	return str(REFUSAL_NAMES.get(p_code, "unknown_code_%d" % p_code))


static func default_options() -> Dictionary:
	return {
		OPTION_IMAGE_WIDTH: DEFAULT_IMAGE_WIDTH,
		OPTION_IMAGE_HEIGHT: DEFAULT_IMAGE_HEIGHT,
		OPTION_MARGIN_PX: DEFAULT_MARGIN_PX,
		OPTION_POINT_COUNT: DEFAULT_POINT_COUNT,
		OPTION_LINE_WIDTH_PX: DEFAULT_LINE_WIDTH_PX,
		OPTION_GATE_TICK_LENGTH_PX: DEFAULT_GATE_TICK_LENGTH_PX,
		OPTION_BACKGROUND_COLOR: DEFAULT_BACKGROUND_COLOR.duplicate(),
		OPTION_ROAD_COLOR: DEFAULT_ROAD_COLOR.duplicate(),
		OPTION_GATE_COLOR: DEFAULT_GATE_COLOR.duplicate(),
		OPTION_START_COLOR: DEFAULT_START_COLOR.duplicate(),
	}


## Builds minimap data for a frame table and a course-progress result.
## On success returns {"ok":true,"code":0,"code_name":"none","error":"",
## "diagnostic":{},"minimap":Minimap}. On failure `minimap` is null.
static func build_minimap(
	p_table: Variant,
	p_progress: Variant,
	p_options: Variant = {}
) -> Dictionary:
	var table_check := CoursePreviewSampling.validate_table(p_table)
	if not table_check["ok"]:
		return _refuse(
			Refusal.BAD_TABLE
			if str(table_check["code_name"]) == "bad_table"
			else Refusal.TABLE_INCONSISTENT,
			table_check["error"],
			table_check["diagnostic"],
		)
	var table: RoadTransportFrame.FrameTable = table_check["table"]

	if typeof(p_progress) != TYPE_OBJECT or not (p_progress is CourseProgress.Progress):
		return _refuse(
			Refusal.BAD_PROGRESS,
			"progress must be a CourseProgress.Progress",
			{"received_type": type_string(typeof(p_progress))},
		)
	var progress: CourseProgress.Progress = p_progress
	if str(progress.course_id) != str(table.course_id):
		return _refuse(
			Refusal.COURSE_MISMATCH,
			"progress course_id does not match the frame table",
			{"progress_course_id": str(progress.course_id), "table_course_id": str(table.course_id)},
		)
	if progress.gate_count <= 0:
		return _refuse(
			Refusal.BAD_PROGRESS,
			"progress carries no gates to draw",
			{"gate_count": progress.gate_count},
		)

	if typeof(p_options) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"options must be a dictionary",
			{"received_type": type_string(typeof(p_options))},
		)
	var options: Dictionary = p_options
	var unknown := CoursePreviewUtil.reject_unknown_options(
		options, OPTION_KEYS, Refusal.BAD_OPTIONS, refusal_name(Refusal.BAD_OPTIONS)
	)
	if not unknown["ok"]:
		return _refuse(
			Refusal.BAD_OPTIONS,
			unknown["refusal"]["error"],
			unknown["refusal"]["diagnostic"],
		)
	var resolved := _resolve_options(options)
	if not resolved["ok"]:
		return _refuse(
			Refusal.BAD_OPTIONS,
			resolved["refusal"]["error"],
			resolved["refusal"]["diagnostic"],
		)
	var opts: Dictionary = resolved["options"]

	var stations := CoursePreviewSampling.uniform_stations(table, int(opts[OPTION_POINT_COUNT]))
	var world_points: Array = []
	for station in stations:
		var sampled := CoursePreviewSampling.sample_pose(table, float(station))
		if not sampled["ok"]:
			return _refuse(
				Refusal.NONFINITE_DERIVED_STATE,
				sampled["error"],
				sampled["diagnostic"],
			)
		world_points.append(sampled["pose"]["position"])

	var bounds := _measure_bounds(world_points)
	if not bounds["ok"]:
		return _refuse(
			Refusal.BAD_BOUNDS,
			bounds["error"],
			{"point_count": world_points.size()},
		)

	var extent_x := maxf(float(bounds["max_x_m"] - bounds["min_x_m"]), MIN_EXTENT_M)
	var extent_z := maxf(float(bounds["max_z_m"] - bounds["min_z_m"]), MIN_EXTENT_M)
	var usable_width := float(opts[OPTION_IMAGE_WIDTH]) - 2.0 * float(opts[OPTION_MARGIN_PX])
	var usable_height := float(opts[OPTION_IMAGE_HEIGHT]) - 2.0 * float(opts[OPTION_MARGIN_PX])
	if usable_width <= 0.0 or usable_height <= 0.0:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"margin leaves no usable image area",
			{
				"image_width": int(opts[OPTION_IMAGE_WIDTH]),
				"image_height": int(opts[OPTION_IMAGE_HEIGHT]),
				"margin_px": int(opts[OPTION_MARGIN_PX]),
			},
		)
	var scale := minf(usable_width / extent_x, usable_height / extent_z)
	if not is_finite(scale) or scale <= 0.0:
		return _refuse(
			Refusal.BAD_BOUNDS,
			"minimap scale is not positive and finite",
			{"extent_x_m": extent_x, "extent_z_m": extent_z},
		)
	var offset_x := float(opts[OPTION_MARGIN_PX]) + 0.5 * (usable_width - extent_x * scale)
	var offset_y := float(opts[OPTION_MARGIN_PX]) + 0.5 * (usable_height - extent_z * scale)

	var points: Array = []
	for index in range(world_points.size()):
		var position: Vector3 = world_points[index]
		var image_x := offset_x + (position.x - float(bounds["min_x_m"])) * scale
		var image_y := offset_y + (float(bounds["max_z_m"]) - position.z) * scale
		if not is_finite(image_x) or not is_finite(image_y):
			return _refuse(
				Refusal.NONFINITE_DERIVED_STATE,
				"a minimap point projection became nonfinite",
				{"point_index": index},
			)
		points.append({
			"index": index,
			"station_s": float(stations[index]),
			"x_m": position.x,
			"z_m": position.z,
			"image_x": image_x,
			"image_y": image_y,
		})

	var gates: Array = []
	var gate_objects: Array = progress.gates
	for gate_index in range(gate_objects.size()):
		var gate: CourseProgress.Gate = gate_objects[gate_index]
		var gate_position: Vector3 = gate.position
		var image_x := offset_x + (gate_position.x - float(bounds["min_x_m"])) * scale
		var image_y := offset_y + (float(bounds["max_z_m"]) - gate_position.z) * scale
		if not is_finite(image_x) or not is_finite(image_y):
			return _refuse(
				Refusal.NONFINITE_DERIVED_STATE,
				"a gate projection became nonfinite",
				{"gate_index": gate_index},
			)
		var right: Vector3 = gate.right
		var tick_x := right.x
		var tick_y := -right.z
		var tick_length := Vector2(tick_x, tick_y).length()
		if not is_finite(tick_length) or tick_length <= MIN_EXTENT_M:
			tick_x = 1.0
			tick_y = 0.0
			tick_length = 1.0
		var half := 0.5 * float(opts[OPTION_GATE_TICK_LENGTH_PX])
		gates.append({
			"gate_index": int(gate.gate_index),
			"gate_id": str(gate.gate_id),
			"station_s": float(gate.station_s),
			"progress_m": float(gate.progress_m),
			"role": str(gate.role),
			"source": str(gate.source),
			"seam": bool(gate.seam),
			"x_m": gate_position.x,
			"z_m": gate_position.z,
			"image_x": image_x,
			"image_y": image_y,
			"tick_start_image_x": image_x - (tick_x / tick_length) * half,
			"tick_start_image_y": image_y - (tick_y / tick_length) * half,
			"tick_end_image_x": image_x + (tick_x / tick_length) * half,
			"tick_end_image_y": image_y + (tick_y / tick_length) * half,
			"width_px": float(gate.width_m) * scale,
		})

	var minimap := Minimap.make(
		table.course_id,
		table.revision,
		table.closed,
		int(opts[OPTION_IMAGE_WIDTH]),
		int(opts[OPTION_IMAGE_HEIGHT]),
		int(opts[OPTION_MARGIN_PX]),
		scale,
		bounds["dictionary"],
		points,
		gates,
		opts,
	)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": minimap.summary(),
		"minimap": minimap,
	}


static func _resolve_options(p_options: Dictionary) -> Dictionary:
	var opts := default_options()
	var int_readers := [
		[OPTION_IMAGE_WIDTH, MIN_IMAGE_WIDTH, MAX_IMAGE_WIDTH],
		[OPTION_IMAGE_HEIGHT, MIN_IMAGE_HEIGHT, MAX_IMAGE_HEIGHT],
		[OPTION_MARGIN_PX, MIN_MARGIN_PX, MAX_MARGIN_PX],
		[OPTION_POINT_COUNT, MIN_POINT_COUNT, MAX_POINT_COUNT],
		[OPTION_LINE_WIDTH_PX, MIN_LINE_WIDTH_PX, MAX_LINE_WIDTH_PX],
		[OPTION_GATE_TICK_LENGTH_PX, MIN_GATE_TICK_LENGTH_PX, MAX_GATE_TICK_LENGTH_PX],
	]
	for reader in int_readers:
		var key := str(reader[0])
		var result := CoursePreviewUtil.int_option(
			p_options,
			key,
			int(opts[key]),
			int(reader[1]),
			int(reader[2]),
			Refusal.BAD_OPTIONS,
			refusal_name(Refusal.BAD_OPTIONS),
		)
		if not result["ok"]:
			return result
		opts[key] = result["value"]

	var color_readers := [
		[OPTION_BACKGROUND_COLOR, DEFAULT_BACKGROUND_COLOR],
		[OPTION_ROAD_COLOR, DEFAULT_ROAD_COLOR],
		[OPTION_GATE_COLOR, DEFAULT_GATE_COLOR],
		[OPTION_START_COLOR, DEFAULT_START_COLOR],
	]
	for reader in color_readers:
		var key := str(reader[0])
		if not p_options.has(key):
			continue
		var color := CoursePreviewUtil.color_from_array(
			p_options[key], Color8(0, 0, 0), key
		)
		if not color["ok"]:
			return {
				"ok": false,
				"refusal": CoursePreviewUtil.refusal(
					Refusal.BAD_OPTIONS,
					refusal_name(Refusal.BAD_OPTIONS),
					color["error"],
					{"key": key},
				),
			}
		opts[key] = CoursePreviewUtil.color_to_array(color["color"])
	return {"ok": true, "options": opts}


static func _measure_bounds(p_positions: Array) -> Dictionary:
	if p_positions.is_empty():
		return {"ok": false, "error": "cannot measure empty centreline bounds"}
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	for position in p_positions:
		var vector: Vector3 = position
		if not CoursePreviewUtil.is_finite_vector3(vector):
			return {"ok": false, "error": "centreline position is nonfinite"}
		min_x = minf(min_x, vector.x)
		max_x = maxf(max_x, vector.x)
		min_z = minf(min_z, vector.z)
		max_z = maxf(max_z, vector.z)
	if not is_finite(min_x) or not is_finite(max_x) or not is_finite(min_z) or not is_finite(max_z):
		return {"ok": false, "error": "centreline bounds are nonfinite"}
	return {
		"ok": true,
		"min_x_m": min_x,
		"max_x_m": max_x,
		"min_z_m": min_z,
		"max_z_m": max_z,
		"dictionary": {
			"min_x_m": min_x,
			"max_x_m": max_x,
			"min_z_m": min_z,
			"max_z_m": max_z,
		},
	}


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"minimap": null,
	}
