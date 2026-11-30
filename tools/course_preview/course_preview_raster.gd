class_name CoursePreviewRaster
extends RefCounted
## Deterministic software rasterizer for the bounded course-preview slice.
##
## The preview tooling runs headless, where the engine has no rasterizing
## renderer. This module therefore rasterizes the strip-bake triangles and the
## minimap polyline itself into `Image` buffers and writes PNG through Godot's
## `Image.save_png`. It is a flat-shaded, z-buffered triangle rasterizer with
## no anti-aliasing, no texture, no scene tree and no engine renderer, so the
## same inputs always produce the same pixels.

const CoursePreviewFlythrough := preload(
	"res://tools/course_preview/course_preview_flythrough.gd"
)
const CoursePreviewMinimap := preload(
	"res://tools/course_preview/course_preview_minimap.gd"
)
const CoursePreviewUtil := preload("res://tools/course_preview/course_preview_util.gd")
const RoadStripBaker := preload("res://src/course/road_strip_baker.gd")

const FRAMES_SCHEMA := "roadstorm.course_preview_frames.v1"
const CONTACT_SHEET_SCHEMA := "roadstorm.course_preview_contact_sheet.v1"
const MINIMAP_IMAGE_SCHEMA := "roadstorm.course_preview_minimap_image.v1"

const OPTION_WIDTH := "width"
const OPTION_HEIGHT := "height"
const OPTION_MAX_FRAMES := "max_frames"
const OPTION_BACKGROUND_COLOR := "background_color"
const OPTION_ROAD_COLOR := "road_color"
const OPTION_AMBIENT := "ambient"
const OPTION_DIFFUSE := "diffuse"
const OPTION_LIGHT_DIRECTION := "light_direction"
const FRAME_OPTION_KEYS: Array = [
	OPTION_WIDTH,
	OPTION_HEIGHT,
	OPTION_MAX_FRAMES,
	OPTION_BACKGROUND_COLOR,
	OPTION_ROAD_COLOR,
	OPTION_AMBIENT,
	OPTION_DIFFUSE,
	OPTION_LIGHT_DIRECTION,
]

const DEFAULT_WIDTH := 640
const MIN_WIDTH := 32
const MAX_WIDTH := 1920
const DEFAULT_HEIGHT := 360
const MIN_HEIGHT := 32
const MAX_HEIGHT := 1080
const DEFAULT_MAX_FRAMES := 8
const MIN_MAX_FRAMES := 1
const MAX_MAX_FRAMES := 32
const DEFAULT_BACKGROUND_COLOR := [36, 42, 54]
const DEFAULT_ROAD_COLOR := [110, 116, 124]
const DEFAULT_AMBIENT := 0.45
const MIN_AMBIENT := 0.0
const MAX_AMBIENT := 1.0
const DEFAULT_DIFFUSE := 0.65
const MIN_DIFFUSE := 0.0
const MAX_DIFFUSE := 1.0
const DEFAULT_LIGHT_DIRECTION := [0.35, -1.0, 0.25]

const MAX_TRIANGLES := 200000
const NEAR_PLANE_M := 0.05
const EDGE_EPSILON := 1.0e-6

const CONTACT_OPTION_COLUMNS := "columns"
const CONTACT_OPTION_CELL_WIDTH := "cell_width"
const CONTACT_OPTION_CELL_HEIGHT := "cell_height"
const CONTACT_OPTION_MARGIN_PX := "margin_px"
const CONTACT_OPTION_BACKGROUND_COLOR := "background_color"
const CONTACT_OPTION_KEYS: Array = [
	CONTACT_OPTION_COLUMNS,
	CONTACT_OPTION_CELL_WIDTH,
	CONTACT_OPTION_CELL_HEIGHT,
	CONTACT_OPTION_MARGIN_PX,
	CONTACT_OPTION_BACKGROUND_COLOR,
]

const MINIMAP_IMAGE_OPTION_KEYS: Array = [
	"background_color",
	"road_color",
	"gate_color",
	"start_color",
	"line_width_px",
	"gate_tick_length_px",
]

const REFUSAL_NAMES := {
	0: "none",
	1: "bad_bake",
	2: "bad_path",
	3: "course_mismatch",
	4: "bad_options",
	5: "too_many_triangles",
	6: "bad_frames",
	7: "bad_minimap",
	8: "nonfinite_derived_state",
}

const RENDER_POLICY := (
	"flat-shaded z-buffered software rasterization of the strip-bake triangles; "
	+ "triangles crossing the near plane are skipped, not clipped; no "
	+ "anti-aliasing, texture or engine renderer is used"
)


enum Refusal {
	NONE = 0,
	BAD_BAKE,
	BAD_PATH,
	COURSE_MISMATCH,
	BAD_OPTIONS,
	TOO_MANY_TRIANGLES,
	BAD_FRAMES,
	BAD_MINIMAP,
	NONFINITE_DERIVED_STATE,
}


class RenderedFrames extends RefCounted:
	var _course_id := ""
	var _closed := false
	var _width := 0
	var _height := 0
	var _frames: Array = []
	var _pose_indices: Array = []
	var _triangle_count := 0
	var _chunk_count := 0
	var _options: Dictionary = {}

	var schema: String: get = _get_schema
	var course_id: String: get = _get_course_id
	var closed: bool: get = _get_closed
	var width: int: get = _get_width
	var height: int: get = _get_height
	var frame_count: int: get = _get_frame_count
	var frames: Array: get = _get_frames
	var pose_indices: Array: get = _get_pose_indices
	var triangle_count: int: get = _get_triangle_count
	var chunk_count: int: get = _get_chunk_count
	var options: Dictionary: get = _get_options
	var render_policy: String: get = _get_render_policy

	static func make(
		p_course_id: String,
		p_closed: bool,
		p_width: int,
		p_height: int,
		p_frames: Array,
		p_pose_indices: Array,
		p_triangle_count: int,
		p_chunk_count: int,
		p_options: Dictionary
	) -> RenderedFrames:
		var rendered := RenderedFrames.new()
		rendered._course_id = p_course_id
		rendered._closed = p_closed
		rendered._width = p_width
		rendered._height = p_height
		rendered._frames = p_frames.duplicate()
		rendered._pose_indices = p_pose_indices.duplicate()
		rendered._triangle_count = p_triangle_count
		rendered._chunk_count = p_chunk_count
		rendered._options = p_options.duplicate(true)
		return rendered

	func _get_schema() -> String:
		return FRAMES_SCHEMA

	func _get_course_id() -> String:
		return _course_id

	func _get_closed() -> bool:
		return _closed

	func _get_width() -> int:
		return _width

	func _get_height() -> int:
		return _height

	func _get_frame_count() -> int:
		return _frames.size()

	func _get_frames() -> Array:
		return _frames.duplicate()

	func _get_pose_indices() -> Array:
		return _pose_indices.duplicate()

	func _get_triangle_count() -> int:
		return _triangle_count

	func _get_chunk_count() -> int:
		return _chunk_count

	func _get_options() -> Dictionary:
		return _options.duplicate(true)

	func _get_render_policy() -> String:
		return RENDER_POLICY

	func summary() -> Dictionary:
		return {
			"schema": FRAMES_SCHEMA,
			"course_id": _course_id,
			"closed": _closed,
			"width": _width,
			"height": _height,
			"frame_count": _frames.size(),
			"pose_indices": _pose_indices.duplicate(),
			"triangle_count": _triangle_count,
			"chunk_count": _chunk_count,
			"render_policy": RENDER_POLICY,
		}


static func refusal_name(p_code: int) -> String:
	return str(REFUSAL_NAMES.get(p_code, "unknown_code_%d" % p_code))


static func default_frame_options() -> Dictionary:
	return {
		OPTION_WIDTH: DEFAULT_WIDTH,
		OPTION_HEIGHT: DEFAULT_HEIGHT,
		OPTION_MAX_FRAMES: DEFAULT_MAX_FRAMES,
		OPTION_BACKGROUND_COLOR: DEFAULT_BACKGROUND_COLOR.duplicate(),
		OPTION_ROAD_COLOR: DEFAULT_ROAD_COLOR.duplicate(),
		OPTION_AMBIENT: DEFAULT_AMBIENT,
		OPTION_DIFFUSE: DEFAULT_DIFFUSE,
		OPTION_LIGHT_DIRECTION: DEFAULT_LIGHT_DIRECTION.duplicate(),
	}


## Renders a bounded set of flythrough frames from a strip bake.
## On success returns {"ok":true,"code":0,"code_name":"none","error":"",
## "diagnostic":{},"rendered":RenderedFrames}. On failure `rendered` is null.
static func render_flythrough(
	p_bake: Variant,
	p_path: Variant,
	p_options: Variant = {}
) -> Dictionary:
	if typeof(p_bake) != TYPE_OBJECT or not (p_bake is RoadStripBaker.Bake):
		return _refuse(
			Refusal.BAD_BAKE,
			"bake must be a RoadStripBaker.Bake",
			{"received_type": type_string(typeof(p_bake))},
		)
	var bake: RoadStripBaker.Bake = p_bake
	if typeof(p_path) != TYPE_OBJECT or not (p_path is CoursePreviewFlythrough.FlythroughPath):
		return _refuse(
			Refusal.BAD_PATH,
			"path must be a CoursePreviewFlythrough.FlythroughPath",
			{"received_type": type_string(typeof(p_path))},
		)
	var path: CoursePreviewFlythrough.FlythroughPath = p_path
	if str(bake.course_id) != str(path.course_id):
		return _refuse(
			Refusal.COURSE_MISMATCH,
			"bake and path course_id disagree",
			{"bake_course_id": str(bake.course_id), "path_course_id": str(path.course_id)},
		)
	if bake.chunk_count <= 0:
		return _refuse(
			Refusal.BAD_BAKE,
			"bake has no chunks to render",
			{"chunk_count": bake.chunk_count},
		)

	if typeof(p_options) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"options must be a dictionary",
			{"received_type": type_string(typeof(p_options))},
		)
	var options: Dictionary = p_options
	var unknown := CoursePreviewUtil.reject_unknown_options(
		options, FRAME_OPTION_KEYS, Refusal.BAD_OPTIONS, refusal_name(Refusal.BAD_OPTIONS)
	)
	if not unknown["ok"]:
		return _refuse(
			Refusal.BAD_OPTIONS,
			unknown["refusal"]["error"],
			unknown["refusal"]["diagnostic"],
		)
	var resolved := _resolve_frame_options(options)
	if not resolved["ok"]:
		return _refuse(
			Refusal.BAD_OPTIONS,
			resolved["refusal"]["error"],
			resolved["refusal"]["diagnostic"],
		)
	var opts: Dictionary = resolved["options"]

	var triangles := _flatten_bake(bake)
	if not triangles["ok"]:
		return _refuse(
			Refusal.BAD_BAKE,
			triangles["error"],
			triangles["diagnostic"],
		)
	if int(triangles["triangle_count"]) > MAX_TRIANGLES:
		return _refuse(
			Refusal.TOO_MANY_TRIANGLES,
			"strip bake exceeds the preview triangle budget",
			{
				"triangle_count": int(triangles["triangle_count"]),
				"max_triangles": MAX_TRIANGLES,
			},
		)

	var width := int(opts[OPTION_WIDTH])
	var height := int(opts[OPTION_HEIGHT])
	var pose_count := path.pose_count
	var frame_count := mini(int(opts[OPTION_MAX_FRAMES]), pose_count)
	if frame_count < 1:
		return _refuse(
			Refusal.BAD_PATH,
			"path has no poses to render",
			{"pose_count": pose_count},
		)
	var pose_indices := _select_pose_indices(pose_count, frame_count)
	var frames: Array = []
	for pose_index in pose_indices:
		var pose := path.pose(int(pose_index))
		if pose.is_empty():
			return _refuse(
				Refusal.BAD_PATH,
				"path returned an empty pose",
				{"pose_index": int(pose_index)},
			)
		var image := _render_pose(
			triangles["vertices"],
			triangles["normals"],
			pose,
			width,
			height,
			opts,
		)
		if not image["ok"]:
			return _refuse(
				Refusal.NONFINITE_DERIVED_STATE,
				image["error"],
				image["diagnostic"],
			)
		frames.append(image["image"])

	var rendered := RenderedFrames.make(
		str(path.course_id),
		path.closed,
		width,
		height,
		frames,
		pose_indices,
		int(triangles["triangle_count"]),
		bake.chunk_count,
		opts,
	)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": rendered.summary(),
		"rendered": rendered,
	}


## Builds a contact sheet image from rendered frames.
static func render_contact_sheet(p_frames: Variant, p_options: Variant = {}) -> Dictionary:
	if typeof(p_frames) != TYPE_ARRAY or p_frames.is_empty():
		return _refuse(
			Refusal.BAD_FRAMES,
			"frames must be a non-empty array of Image",
			{"received_type": type_string(typeof(p_frames))},
		)
	var frames: Array = p_frames
	for frame in frames:
		if typeof(frame) != TYPE_OBJECT or not (frame is Image):
			return _refuse(
				Refusal.BAD_FRAMES,
				"every frame must be an Image",
				{},
			)
	if typeof(p_options) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"options must be a dictionary",
			{"received_type": type_string(typeof(p_options))},
		)
	var options: Dictionary = p_options
	var unknown := CoursePreviewUtil.reject_unknown_options(
		options,
		CONTACT_OPTION_KEYS,
		Refusal.BAD_OPTIONS,
		refusal_name(Refusal.BAD_OPTIONS),
	)
	if not unknown["ok"]:
		return _refuse(
			Refusal.BAD_OPTIONS,
			unknown["refusal"]["error"],
			unknown["refusal"]["diagnostic"],
		)

	var first: Image = frames[0]
	var cell_width := int(options.get(CONTACT_OPTION_CELL_WIDTH, 0))
	var cell_height := int(options.get(CONTACT_OPTION_CELL_HEIGHT, 0))
	if cell_width < 0 or cell_width > MAX_WIDTH:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"cell_width is outside the supported range",
			{"cell_width": cell_width},
		)
	if cell_height < 0 or cell_height > MAX_HEIGHT:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"cell_height is outside the supported range",
			{"cell_height": cell_height},
		)
	if cell_width == 0:
		cell_width = first.get_width()
	if cell_height == 0:
		cell_height = first.get_height()
	if cell_width < 1 or cell_height < 1:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"cell size is not positive",
			{"cell_width": cell_width, "cell_height": cell_height},
		)

	var columns := int(options.get(CONTACT_OPTION_COLUMNS, 0))
	if columns < 0 or columns > int(frames.size()):
		return _refuse(
			Refusal.BAD_OPTIONS,
			"columns is outside the supported range",
			{"columns": columns, "frame_count": frames.size()},
		)
	if columns == 0:
		columns = maxi(1, ceili(sqrt(float(frames.size()))))
	var rows := ceili(float(frames.size()) / float(columns))

	var margin := int(options.get(CONTACT_OPTION_MARGIN_PX, 0))
	if margin < 0 or margin > 512:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"margin_px is outside the supported range",
			{"margin_px": margin},
		)

	var background := CoursePreviewUtil.color_from_array(
		options.get(CONTACT_OPTION_BACKGROUND_COLOR, DEFAULT_BACKGROUND_COLOR.duplicate()),
		Color8(0, 0, 0),
		CONTACT_OPTION_BACKGROUND_COLOR,
	)
	if not background["ok"]:
		return _refuse(Refusal.BAD_OPTIONS, background["error"], {})

	var sheet := Image.create(
		columns * cell_width + (columns + 1) * margin,
		rows * cell_height + (rows + 1) * margin,
		false,
		Image.FORMAT_RGB8,
	)
	sheet.fill(background["color"])
	for index in range(frames.size()):
		var frame: Image = frames[index]
		var resized := frame
		if frame.get_width() != cell_width or frame.get_height() != cell_height:
			resized = frame.duplicate()
			resized.resize(cell_width, cell_height, Image.INTERPOLATE_NEAREST)
		var column := index % columns
		var row := index / columns
		var target := Vector2i(
			margin + column * (cell_width + margin),
			margin + row * (cell_height + margin)
		)
		sheet.blit_rect(resized, Rect2i(0, 0, cell_width, cell_height), target)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": {
			"schema": CONTACT_SHEET_SCHEMA,
			"frame_count": frames.size(),
			"columns": columns,
			"rows": rows,
			"cell_width": cell_width,
			"cell_height": cell_height,
			"width": sheet.get_width(),
			"height": sheet.get_height(),
		},
		"image": sheet,
	}


## Renders minimap data into a PNG-ready Image.
static func render_minimap_image(
	p_minimap: Variant,
	p_options: Variant = {}
) -> Dictionary:
	if typeof(p_minimap) != TYPE_OBJECT or not (p_minimap is CoursePreviewMinimap.Minimap):
		return _refuse(
			Refusal.BAD_MINIMAP,
			"minimap must be a CoursePreviewMinimap.Minimap",
			{"received_type": type_string(typeof(p_minimap))},
		)
	var minimap: CoursePreviewMinimap.Minimap = p_minimap
	if typeof(p_options) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"options must be a dictionary",
			{"received_type": type_string(typeof(p_options))},
		)
	var options: Dictionary = p_options
	var unknown := CoursePreviewUtil.reject_unknown_options(
		options,
		MINIMAP_IMAGE_OPTION_KEYS,
		Refusal.BAD_OPTIONS,
		refusal_name(Refusal.BAD_OPTIONS),
	)
	if not unknown["ok"]:
		return _refuse(
			Refusal.BAD_OPTIONS,
			unknown["refusal"]["error"],
			unknown["refusal"]["diagnostic"],
		)

	var source_options: Dictionary = minimap.options
	var background_color := _color_option(
		options, "background_color", source_options.get("background_color", DEFAULT_BACKGROUND_COLOR)
	)
	var road_color := _color_option(
		options, "road_color", source_options.get("road_color", DEFAULT_ROAD_COLOR)
	)
	var gate_color := _color_option(
		options, "gate_color", source_options.get("gate_color", [255, 200, 60])
	)
	var start_color := _color_option(
		options, "start_color", source_options.get("start_color", [90, 220, 120])
	)
	for pair in [
		["background_color", background_color],
		["road_color", road_color],
		["gate_color", gate_color],
		["start_color", start_color],
	]:
		if not pair[1]["ok"]:
			return _refuse(Refusal.BAD_OPTIONS, pair[1]["error"], {})
	var line_width := int(options.get("line_width_px", source_options.get("line_width_px", 3)))
	var tick_length := int(
		options.get("gate_tick_length_px", source_options.get("gate_tick_length_px", 14))
	)
	if line_width < 1 or line_width > 64:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"line_width_px is outside the supported range",
			{"line_width_px": line_width},
		)
	if tick_length < 1 or tick_length > 256:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"gate_tick_length_px is outside the supported range",
			{"gate_tick_length_px": tick_length},
		)

	var image := Image.create(minimap.image_width, minimap.image_height, false, Image.FORMAT_RGB8)
	image.fill(background_color["color"])

	var points: Array = minimap.points
	for index in range(points.size() - 1):
		var a: Dictionary = points[index]
		var b: Dictionary = points[index + 1]
		_draw_thick_line(
			image,
			int(round(float(a["image_x"]))),
			int(round(float(a["image_y"]))),
			int(round(float(b["image_x"]))),
			int(round(float(b["image_y"]))),
			road_color["color"],
			(line_width - 1) / 2,
		)

	for gate_index in range(minimap.gate_count):
		var gate_data: Dictionary = minimap.gates[gate_index]
		var color: Color = start_color["color"] if bool(gate_data["seam"]) else gate_color["color"]
		var tick_dx := float(gate_data["tick_end_image_x"]) - float(gate_data["tick_start_image_x"])
		var tick_dy := float(gate_data["tick_end_image_y"]) - float(gate_data["tick_start_image_y"])
		var tick_len := sqrt(tick_dx * tick_dx + tick_dy * tick_dy)
		var center_x := float(gate_data["image_x"])
		var center_y := float(gate_data["image_y"])
		if tick_len <= 0.0:
			continue
		var half := 0.5 * float(tick_length)
		_draw_thick_line(
			image,
			int(round(center_x - (tick_dx / tick_len) * half)),
			int(round(center_y - (tick_dy / tick_len) * half)),
			int(round(center_x + (tick_dx / tick_len) * half)),
			int(round(center_y + (tick_dy / tick_len) * half)),
			color,
			(line_width - 1) / 2,
		)

	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": {
			"schema": MINIMAP_IMAGE_SCHEMA,
			"width": image.get_width(),
			"height": image.get_height(),
			"point_count": points.size(),
			"gate_count": minimap.gate_count,
		},
		"image": image,
	}


# --- Option resolution -------------------------------------------------------


static func _resolve_frame_options(p_options: Dictionary) -> Dictionary:
	var opts := default_frame_options()
	var width := CoursePreviewUtil.int_option(
		p_options, OPTION_WIDTH, int(opts[OPTION_WIDTH]), MIN_WIDTH, MAX_WIDTH,
		Refusal.BAD_OPTIONS, refusal_name(Refusal.BAD_OPTIONS)
	)
	if not width["ok"]:
		return width
	opts[OPTION_WIDTH] = width["value"]
	var height := CoursePreviewUtil.int_option(
		p_options, OPTION_HEIGHT, int(opts[OPTION_HEIGHT]), MIN_HEIGHT, MAX_HEIGHT,
		Refusal.BAD_OPTIONS, refusal_name(Refusal.BAD_OPTIONS)
	)
	if not height["ok"]:
		return height
	opts[OPTION_HEIGHT] = height["value"]
	var max_frames := CoursePreviewUtil.int_option(
		p_options, OPTION_MAX_FRAMES, int(opts[OPTION_MAX_FRAMES]), MIN_MAX_FRAMES, MAX_MAX_FRAMES,
		Refusal.BAD_OPTIONS, refusal_name(Refusal.BAD_OPTIONS)
	)
	if not max_frames["ok"]:
		return max_frames
	opts[OPTION_MAX_FRAMES] = max_frames["value"]
	var ambient := CoursePreviewUtil.ranged_float_option(
		p_options, OPTION_AMBIENT, float(opts[OPTION_AMBIENT]), MIN_AMBIENT, MAX_AMBIENT,
		Refusal.BAD_OPTIONS, refusal_name(Refusal.BAD_OPTIONS)
	)
	if not ambient["ok"]:
		return ambient
	opts[OPTION_AMBIENT] = ambient["value"]
	var diffuse := CoursePreviewUtil.ranged_float_option(
		p_options, OPTION_DIFFUSE, float(opts[OPTION_DIFFUSE]), MIN_DIFFUSE, MAX_DIFFUSE,
		Refusal.BAD_OPTIONS, refusal_name(Refusal.BAD_OPTIONS)
	)
	if not diffuse["ok"]:
		return diffuse
	opts[OPTION_DIFFUSE] = diffuse["value"]

	for key in [OPTION_BACKGROUND_COLOR, OPTION_ROAD_COLOR]:
		if not p_options.has(key):
			continue
		var color := CoursePreviewUtil.color_from_array(p_options[key], Color8(0, 0, 0), key)
		if not color["ok"]:
			return {
				"ok": false,
				"refusal": CoursePreviewUtil.refusal(
					Refusal.BAD_OPTIONS, refusal_name(Refusal.BAD_OPTIONS), color["error"], {"key": key}
				),
			}
		opts[key] = CoursePreviewUtil.color_to_array(color["color"])

	if p_options.has(OPTION_LIGHT_DIRECTION):
		var light: Variant = p_options[OPTION_LIGHT_DIRECTION]
		if typeof(light) != TYPE_ARRAY or (light as Array).size() != 3:
			return {
				"ok": false,
				"refusal": CoursePreviewUtil.refusal(
					Refusal.BAD_OPTIONS,
					refusal_name(Refusal.BAD_OPTIONS),
					"light_direction must be an array of three numbers",
					{},
				),
			}
		var components: Array = light
		var vector := Vector3.ZERO
		for index in range(3):
			if not CoursePreviewUtil.is_number(components[index]):
				return {
					"ok": false,
					"refusal": CoursePreviewUtil.refusal(
						Refusal.BAD_OPTIONS,
						refusal_name(Refusal.BAD_OPTIONS),
						"light_direction components must be numbers",
						{"index": index},
					),
				}
			components[index] = float(components[index])
		vector = Vector3(float(components[0]), float(components[1]), float(components[2]))
		if not CoursePreviewUtil.is_finite_vector3(vector) or vector.length_squared() <= 1.0e-12:
			return {
				"ok": false,
				"refusal": CoursePreviewUtil.refusal(
					Refusal.BAD_OPTIONS,
					refusal_name(Refusal.BAD_OPTIONS),
					"light_direction must be a nonzero finite vector",
					{},
				),
			}
		opts[OPTION_LIGHT_DIRECTION] = CoursePreviewUtil.vector3_to_array(vector.normalized())
	return {"ok": true, "options": opts}


static func _color_option(
	p_options: Dictionary,
	p_key: String,
	p_default: Variant
) -> Dictionary:
	if not p_options.has(p_key):
		return CoursePreviewUtil.color_from_array(p_default, Color8(0, 0, 0), p_key)
	return CoursePreviewUtil.color_from_array(p_options[p_key], Color8(0, 0, 0), p_key)


# --- Geometry flattening and selection ---------------------------------------


static func _flatten_bake(p_bake: RoadStripBaker.Bake) -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var chunks: Array = p_bake.chunks
	for chunk_index in range(chunks.size()):
		var chunk: RoadStripBaker.Chunk = chunks[chunk_index]
		if chunk == null or chunk.mesh == null:
			return {
				"ok": false,
				"error": "bake chunk has no mesh",
				"diagnostic": {"chunk_index": chunk_index},
			}
		var mesh: ArrayMesh = chunk.mesh
		if mesh.get_surface_count() < 1:
			return {
				"ok": false,
				"error": "bake chunk mesh has no surface",
				"diagnostic": {"chunk_index": chunk_index},
			}
		var arrays: Array = mesh.surface_get_arrays(0)
		if arrays.size() < Mesh.ARRAY_MAX:
			return {
				"ok": false,
				"error": "bake chunk mesh returned incomplete surface arrays",
				"diagnostic": {"chunk_index": chunk_index},
			}
		var mesh_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var mesh_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if mesh_vertices.size() < 3 or indices.size() < 3 or indices.size() % 3 != 0:
			return {
				"ok": false,
				"error": "bake chunk mesh has degenerate index data",
				"diagnostic": {
					"chunk_index": chunk_index,
					"vertex_count": mesh_vertices.size(),
					"index_count": indices.size(),
				},
			}
		for offset in range(0, indices.size(), 3):
			var i0 := int(indices[offset])
			var i1 := int(indices[offset + 1])
			var i2 := int(indices[offset + 2])
			if (
				i0 < 0 or i0 >= mesh_vertices.size()
				or i1 < 0 or i1 >= mesh_vertices.size()
				or i2 < 0 or i2 >= mesh_vertices.size()
			):
				return {
					"ok": false,
					"error": "bake chunk mesh index is out of range",
					"diagnostic": {"chunk_index": chunk_index, "offset": offset},
				}
			var v0: Vector3 = mesh_vertices[i0]
			var v1: Vector3 = mesh_vertices[i1]
			var v2: Vector3 = mesh_vertices[i2]
			var normal := (v1 - v0).cross(v2 - v0)
			if normal.length_squared() <= 1.0e-12:
				if mesh_normals.size() > maxi(maxi(i0, i1), i2):
					normal = (mesh_normals[i0] + mesh_normals[i1] + mesh_normals[i2])
				else:
					normal = Vector3.UP
			if not CoursePreviewUtil.is_finite_vector3(normal) or normal.length_squared() <= 1.0e-12:
				return {
					"ok": false,
					"error": "bake chunk mesh produced a nonfinite triangle normal",
					"diagnostic": {"chunk_index": chunk_index, "offset": offset},
				}
			vertices.append(v0)
			vertices.append(v1)
			vertices.append(v2)
			normals.append(normal.normalized())
	return {
		"ok": true,
		"vertices": vertices,
		"normals": normals,
		"triangle_count": int(vertices.size() / 3),
	}


static func _select_pose_indices(p_pose_count: int, p_frame_count: int) -> Array:
	var indices: Array = []
	if p_frame_count <= 1:
		return [0]
	for index in range(p_frame_count):
		var pose_index := int(round(float(index) * float(p_pose_count - 1) / float(p_frame_count - 1)))
		indices.append(clampi(pose_index, 0, p_pose_count - 1))
	return indices


# --- Rasterization -----------------------------------------------------------


static func _render_pose(
	p_vertices: PackedVector3Array,
	p_normals: PackedVector3Array,
	p_pose: Dictionary,
	p_width: int,
	p_height: int,
	p_options: Dictionary
) -> Dictionary:
	var image := Image.create(p_width, p_height, false, Image.FORMAT_RGB8)
	var background_array: Array = p_options[OPTION_BACKGROUND_COLOR]
	var background := Color8(int(background_array[0]), int(background_array[1]), int(background_array[2]))
	image.fill(background)

	var camera_basis: Basis = p_pose["basis"]
	var inverse := camera_basis.inverse()
	var camera_position: Vector3 = p_pose["position"]
	var fov_y := deg_to_rad(float(p_pose["fov_deg"]))
	if not is_finite(fov_y) or fov_y <= 0.0:
		return {"ok": false, "error": "pose fov is degenerate", "diagnostic": {}}
	var focal := 1.0 / tan(0.5 * fov_y)
	var aspect := float(p_width) / float(p_height)

	var road_array: Array = p_options[OPTION_ROAD_COLOR]
	var road_base := Vector3(float(road_array[0]), float(road_array[1]), float(road_array[2]))
	var ambient := float(p_options[OPTION_AMBIENT])
	var diffuse := float(p_options[OPTION_DIFFUSE])
	var light_array: Array = p_options[OPTION_LIGHT_DIRECTION]
	var light := Vector3(float(light_array[0]), float(light_array[1]), float(light_array[2])).normalized()

	var zbuf := PackedFloat32Array()
	zbuf.resize(p_width * p_height)
	for index in range(p_width * p_height):
		zbuf[index] = INF

	var triangle_count := int(p_vertices.size() / 3)
	for triangle in range(triangle_count):
		var v0: Vector3 = p_vertices[triangle * 3]
		var v1: Vector3 = p_vertices[triangle * 3 + 1]
		var v2: Vector3 = p_vertices[triangle * 3 + 2]
		var normal: Vector3 = p_normals[triangle]
		var l0 := inverse * (v0 - camera_position)
		var l1 := inverse * (v1 - camera_position)
		var l2 := inverse * (v2 - camera_position)
		if l0.z >= -NEAR_PLANE_M or l1.z >= -NEAR_PLANE_M or l2.z >= -NEAR_PLANE_M:
			continue
		var p0 := _project(l0, focal, aspect, p_width, p_height)
		var p1 := _project(l1, focal, aspect, p_width, p_height)
		var p2 := _project(l2, focal, aspect, p_width, p_height)
		var area := (p1.x - p0.x) * (p2.y - p0.y) - (p1.y - p0.y) * (p2.x - p0.x)
		if not is_finite(area) or absf(area) < 1.0e-9:
			continue
		var area_inv := 1.0 / area

		var min_x := int(floor(minf(minf(p0.x, p1.x), p2.x)))
		var max_x := int(ceil(maxf(maxf(p0.x, p1.x), p2.x)))
		var min_y := int(floor(minf(minf(p0.y, p1.y), p2.y)))
		var max_y := int(ceil(maxf(maxf(p0.y, p1.y), p2.y)))
		min_x = maxi(min_x, 0)
		min_y = maxi(min_y, 0)
		max_x = mini(max_x, p_width - 1)
		max_y = mini(max_y, p_height - 1)
		if min_x > max_x or min_y > max_y:
			continue

		var shade := ambient + diffuse * maxf(0.0, normal.dot(light))
		shade = clampf(shade, 0.0, 1.0)
		var color := Color8(
			int(clampf(road_base.x * shade, 0.0, 255.0)),
			int(clampf(road_base.y * shade, 0.0, 255.0)),
			int(clampf(road_base.z * shade, 0.0, 255.0))
		)

		for py in range(min_y, max_y + 1):
			var cy := float(py) + 0.5
			for px in range(min_x, max_x + 1):
				var cx := float(px) + 0.5
				var w0 := ((p1.x - cx) * (p2.y - cy) - (p1.y - cy) * (p2.x - cx)) * area_inv
				var w1 := ((p2.x - cx) * (p0.y - cy) - (p2.y - cy) * (p0.x - cx)) * area_inv
				var w2 := 1.0 - w0 - w1
				if w0 < -EDGE_EPSILON or w1 < -EDGE_EPSILON or w2 < -EDGE_EPSILON:
					continue
				var depth := -(w0 * l0.z + w1 * l1.z + w2 * l2.z)
				if depth <= 0.0:
					continue
				var pixel_index := py * p_width + px
				if depth >= zbuf[pixel_index]:
					continue
				zbuf[pixel_index] = depth
				image.set_pixel(px, py, color)
	return {"ok": true, "image": image}


static func _project(
	p_local: Vector3,
	p_focal: float,
	p_aspect: float,
	p_width: int,
	p_height: int
) -> Vector2:
	var scale := p_focal / -p_local.z
	var u := 0.5 + 0.5 * (p_local.x * scale) / p_aspect
	var v := 0.5 - 0.5 * (p_local.y * scale)
	return Vector2(u * float(p_width), v * float(p_height))


static func _draw_thick_line(
	p_image: Image,
	p_x0: int,
	p_y0: int,
	p_x1: int,
	p_y1: int,
	p_color: Color,
	p_half_width: float
) -> void:
	var radius := int(floor(p_half_width))
	var dx := absi(p_x1 - p_x0)
	var dy := absi(p_y1 - p_y0)
	var sx := 1 if p_x0 < p_x1 else -1
	var sy := 1 if p_y0 < p_y1 else -1
	var err := dx - dy
	var x := p_x0
	var y := p_y0
	while true:
		_plot_square(p_image, x, y, radius, p_color)
		if x == p_x1 and y == p_y1:
			break
		var e2 := 2 * err
		if e2 > -dy:
			err -= dy
			x += sx
		if e2 < dx:
			err += dx
			y += sy


static func _plot_square(
	p_image: Image,
	p_center_x: int,
	p_center_y: int,
	p_radius: int,
	p_color: Color
) -> void:
	for py in range(p_center_y - p_radius, p_center_y + p_radius + 1):
		if py < 0 or py >= p_image.get_height():
			continue
		for px in range(p_center_x - p_radius, p_center_x + p_radius + 1):
			if px < 0 or px >= p_image.get_width():
				continue
			p_image.set_pixel(px, py, p_color)


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
	}
