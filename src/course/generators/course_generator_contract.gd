class_name CourseGeneratorContract
extends RefCounted

## Shared table and option contract for the M2.4 course generators.
##
## The generators consume an already validated
## `RoadTransportFrame.FrameTable` (`roadstorm.road_frame_table.v1`), open or
## closed, and re-check the public frame contract defensively before deriving
## any geometry. A failure is a structured refusal with a stable `code`,
## `code_name`, readable `error` and machine-readable `diagnostic`; no partial
## mesh, element or result is returned.
##
## The checks mirror `RoadTransportFrame`'s own float32 frame coherence
## tolerance and `RoadStripBaker`'s station interval floor. They add the
## closed-seam re-check the swept generators need: a closed table's ordered
## seam pair must coincide in position, forward tangent and width within the
## transport slice's documented tolerances, or a wrapped ribbon would silently
## open a gap.
##
## Option resolution is shared too: a generator declares its allowed keys and
## defaults, unknown keys are refused, and each generator reads and range-checks
## its own values. Nothing here logs, reads files, touches the clock or uses an
## RNG.

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")

enum Refusal {
	NONE = 0,
	BAD_TABLE,
	TABLE_INCONSISTENT,
	BAD_FRAME,
	NONMONOTONIC_STATIONS,
	TINY_INTERVAL,
	BAD_FRAME_AXES,
	BAD_WIDTH,
	BAD_ID,
	NONFINITE_DERIVED_STATE,
	CLOSED_SEAM_MISMATCH,
	BAD_OPTIONS,
	DEGENERATE_GEOMETRY,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_TABLE: "bad_table",
	Refusal.TABLE_INCONSISTENT: "table_inconsistent",
	Refusal.BAD_FRAME: "bad_frame",
	Refusal.NONMONOTONIC_STATIONS: "nonmonotonic_stations",
	Refusal.TINY_INTERVAL: "tiny_interval",
	Refusal.BAD_FRAME_AXES: "bad_frame_axes",
	Refusal.BAD_WIDTH: "bad_width",
	Refusal.BAD_ID: "bad_id",
	Refusal.NONFINITE_DERIVED_STATE: "nonfinite_derived_state",
	Refusal.CLOSED_SEAM_MISMATCH: "closed_seam_mismatch",
	Refusal.BAD_OPTIONS: "bad_options",
	Refusal.DEGENERATE_GEOMETRY: "degenerate_geometry",
}

const FRAME_REQUIRED_KEYS: Array = [
	"index",
	"s",
	"position",
	"forward",
	"right",
	"up",
	"width_m",
	"section_id",
	"surface_id",
]
const FRAME_AXIS_KEYS: Array = ["forward", "right", "up"]
const FRAME_ID_KEYS: Array = ["section_id", "surface_id"]

const FRAME_AXIS_TOLERANCE := RoadTransportFrame.FRAME_COHERENCE_TOLERANCE
const MIN_STATION_INTERVAL_M := 1.0e-6
const MIN_WIDTH_M := 1.0e-6
const STATION_ENDPOINT_TOLERANCE_M := 1.0e-6


static func refusal_name(p_code: int) -> String:
	if REFUSAL_NAMES.has(p_code):
		return str(REFUSAL_NAMES[p_code])
	return "unknown_code_%d" % p_code


static func refuse(p_code: int, p_error: String, p_diagnostic: Dictionary = {}) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
	}


## Validates the shared frame-table contract. Returns an empty dictionary on
## success or a structured refusal dictionary (without a generator result key)
## on failure.
static func validate_frame_table(p_table: Variant) -> Dictionary:
	if typeof(p_table) != TYPE_OBJECT or not (p_table is RoadTransportFrame.FrameTable):
		return refuse(
			Refusal.BAD_TABLE,
			"input must be a RoadTransportFrame.FrameTable",
			{"received_type": type_string(typeof(p_table))}
		)
	var table: RoadTransportFrame.FrameTable = p_table

	if table.schema != RoadTransportFrame.RESULT_SCHEMA:
		return refuse(
			Refusal.TABLE_INCONSISTENT,
			"table schema is not the road frame table schema",
			{"schema": table.schema, "expected_schema": RoadTransportFrame.RESULT_SCHEMA}
		)
	if not is_finite(table.sample_spacing_m) or table.sample_spacing_m <= 0.0:
		return refuse(
			Refusal.TABLE_INCONSISTENT,
			"table sample spacing is not positive and finite",
			{"sample_spacing_m": table.sample_spacing_m}
		)
	if not is_finite(table.total_length_m) or table.total_length_m <= 0.0:
		return refuse(
			Refusal.TABLE_INCONSISTENT,
			"table total length is not positive and finite",
			{"total_length_m": table.total_length_m}
		)
	if table.frame_count != table.frames.size():
		return refuse(
			Refusal.TABLE_INCONSISTENT,
			"table frame count does not match its frame array",
			{
				"frame_count_property": table.frame_count,
				"frame_array_size": table.frames.size(),
			}
		)
	if table.frame_count < 2:
		return refuse(
			Refusal.TABLE_INCONSISTENT,
			"a course generator needs at least a start and an end frame",
			{"frame_count": table.frame_count}
		)

	var frames: Array = table.frames
	var previous_station := -INF
	for index in range(frames.size()):
		var frame_error := _validate_frame(frames[index], index, previous_station)
		if not frame_error.is_empty():
			return frame_error
		previous_station = float((frames[index] as Dictionary)["s"])

	if absf(float((frames[0] as Dictionary)["s"])) > STATION_ENDPOINT_TOLERANCE_M:
		return refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table does not start at s=0",
			{"first_s": float((frames[0] as Dictionary)["s"])}
		)
	if absf(float((frames[frames.size() - 1] as Dictionary)["s"]) - table.total_length_m) \
			> STATION_ENDPOINT_TOLERANCE_M:
		return refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table does not end at total length",
			{
				"last_s": float((frames[frames.size() - 1] as Dictionary)["s"]),
				"total_length_m": table.total_length_m,
			}
		)

	if table.closed:
		var seam_error := _validate_closed_seam(frames, table)
		if not seam_error.is_empty():
			return seam_error
	return {}


## Resolves a generator option dictionary against an allowlist and defaults.
## Returns `{ok:true, options:<merged>}` or a structured `bad_options` refusal.
static func resolve_options(
	p_options: Variant,
	p_allowed_keys: Array,
	p_defaults: Dictionary
) -> Dictionary:
	if typeof(p_options) != TYPE_DICTIONARY:
		return refuse(
			Refusal.BAD_OPTIONS,
			"options must be a dictionary",
			{"received_type": type_string(typeof(p_options))}
		)
	var options: Dictionary = p_options
	for key in options:
		if not p_allowed_keys.has(key):
			return refuse(
				Refusal.BAD_OPTIONS,
				"unknown option key '%s'" % str(key),
				{"key": str(key), "allowed_keys": p_allowed_keys.duplicate()}
			)
	var merged := p_defaults.duplicate(true)
	for key in options:
		merged[key] = options[key]
	return {"ok": true, "code": Refusal.NONE, "options": merged}


static func read_positive_finite_number(p_value: Variant, p_label: String) -> Dictionary:
	if not _is_number(p_value):
		return _bad_number(p_label, p_value, "a positive finite number")
	var value := float(p_value)
	if not is_finite(value) or value <= 0.0:
		return _bad_number(p_label, p_value, "a positive finite number")
	return {"ok": true, "value": value}


static func read_nonnegative_finite_number(p_value: Variant, p_label: String) -> Dictionary:
	if not _is_number(p_value):
		return _bad_number(p_label, p_value, "a non-negative finite number")
	var value := float(p_value)
	if not is_finite(value) or value < 0.0:
		return _bad_number(p_label, p_value, "a non-negative finite number")
	return {"ok": true, "value": value}


static func read_positive_int(p_value: Variant, p_label: String) -> Dictionary:
	if typeof(p_value) != TYPE_INT:
		return _bad_number(p_label, p_value, "a positive integer")
	var value := int(p_value)
	if value <= 0:
		return _bad_number(p_label, p_value, "a positive integer")
	return {"ok": true, "value": value}


static func read_string_array(p_value: Variant, p_label: String) -> Dictionary:
	if typeof(p_value) != TYPE_ARRAY:
		return refuse(
			Refusal.BAD_OPTIONS,
			"%s must be an array of strings" % p_label,
			{"received_type": type_string(typeof(p_value))}
		)
	var values: Array = p_value
	var out: Array[String] = []
	for entry in values:
		if typeof(entry) != TYPE_STRING or str(entry).strip_edges().is_empty():
			return refuse(
				Refusal.BAD_OPTIONS,
				"%s entries must be non-empty strings" % p_label,
				{"received": str(entry)}
			)
		out.append(str(entry))
	return {"ok": true, "value": out}


# --- Frame validation ---------------------------------------------------------


static func _validate_frame(p_frame: Variant, p_index: int, p_previous_station: float) -> Dictionary:
	if typeof(p_frame) != TYPE_DICTIONARY:
		return refuse(
			Refusal.BAD_FRAME,
			"frame is not a dictionary",
			{"frame_index": p_index, "received_type": type_string(typeof(p_frame))}
		)
	var frame: Dictionary = p_frame
	for key in FRAME_REQUIRED_KEYS:
		if not frame.has(key):
			return refuse(
				Refusal.BAD_FRAME,
				"frame is missing required key '%s'" % str(key),
				{"frame_index": p_index, "missing_key": str(key)}
			)
	if typeof(frame["index"]) != TYPE_INT or int(frame["index"]) != p_index:
		return refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame index does not match its ordered position",
			{"frame_index": p_index, "recorded_index": frame["index"]}
		)
	if not _is_number(frame["s"]):
		return refuse(
			Refusal.BAD_FRAME,
			"frame station is not numeric",
			{"frame_index": p_index, "key": "s"}
		)
	var station := float(frame["s"])
	if not is_finite(station):
		return refuse(
			Refusal.BAD_FRAME,
			"frame station is nonfinite",
			{"frame_index": p_index, "key": "s"}
		)
	if station <= p_previous_station:
		return refuse(
			Refusal.NONMONOTONIC_STATIONS,
			"frame stations are not strictly increasing",
			{"frame_index": p_index, "previous_s": p_previous_station, "station_s": station}
		)
	if p_index > 0 and station - p_previous_station < MIN_STATION_INTERVAL_M:
		return refuse(
			Refusal.TINY_INTERVAL,
			"frame station interval is below the minimum generator interval",
			{
				"frame_index": p_index,
				"interval_m": station - p_previous_station,
				"min_interval_m": MIN_STATION_INTERVAL_M,
			}
		)

	if typeof(frame["position"]) != TYPE_VECTOR3:
		return refuse(
			Refusal.BAD_FRAME,
			"frame position is not a Vector3",
			{"frame_index": p_index, "key": "position"}
		)
	if not _finite_vector3(frame["position"]):
		return refuse(
			Refusal.BAD_FRAME,
			"frame position is nonfinite",
			{"frame_index": p_index, "key": "position"}
		)

	for key in FRAME_AXIS_KEYS:
		if typeof(frame[key]) != TYPE_VECTOR3:
			return refuse(
				Refusal.BAD_FRAME,
				"frame %s is not a Vector3" % str(key),
				{"frame_index": p_index, "key": str(key)}
			)
		if not _finite_vector3(frame[key]):
			return refuse(
				Refusal.BAD_FRAME_AXES,
				"frame %s is nonfinite" % str(key),
				{"frame_index": p_index, "key": str(key)}
			)
	var forward: Vector3 = frame["forward"]
	var right: Vector3 = frame["right"]
	var up: Vector3 = frame["up"]
	var unit_errors := [
		absf(forward.length() - 1.0),
		absf(right.length() - 1.0),
		absf(up.length() - 1.0),
	]
	var dot_errors := [
		absf(forward.dot(right)),
		absf(forward.dot(up)),
		absf(right.dot(up)),
	]
	var max_unit_error: float = unit_errors.max()
	var max_dot_error: float = dot_errors.max()
	if max_unit_error > FRAME_AXIS_TOLERANCE or max_dot_error > FRAME_AXIS_TOLERANCE:
		return refuse(
			Refusal.BAD_FRAME_AXES,
			"frame axes are not unit/orthogonal within the coherence tolerance",
			{
				"frame_index": p_index,
				"max_unit_error": max_unit_error,
				"max_dot_error": max_dot_error,
				"tolerance": FRAME_AXIS_TOLERANCE,
			}
		)
	var handedness := Basis(right, up, -forward).determinant()
	if not is_finite(handedness) or absf(handedness - 1.0) > FRAME_AXIS_TOLERANCE:
		return refuse(
			Refusal.BAD_FRAME_AXES,
			"frame axes are not right-handed within the coherence tolerance",
			{
				"frame_index": p_index,
				"basis_determinant": handedness,
				"tolerance": FRAME_AXIS_TOLERANCE,
			}
		)

	if not _is_number(frame["width_m"]):
		return refuse(
			Refusal.BAD_FRAME,
			"frame width_m is not numeric",
			{"frame_index": p_index, "key": "width_m"}
		)
	var width := float(frame["width_m"])
	if not is_finite(width):
		return refuse(
			Refusal.BAD_WIDTH,
			"frame width_m is nonfinite",
			{"frame_index": p_index}
		)
	if width < MIN_WIDTH_M:
		return refuse(
			Refusal.BAD_WIDTH,
			"frame width_m is below the minimum generator width",
			{"frame_index": p_index, "width_m": width, "min_width_m": MIN_WIDTH_M}
		)

	for key in FRAME_ID_KEYS:
		if typeof(frame[key]) != TYPE_STRING or str(frame[key]).strip_edges().is_empty():
			return refuse(
				Refusal.BAD_ID,
				"frame %s is not a non-empty string" % str(key),
				{"frame_index": p_index, "key": str(key), "received": str(frame[key])}
			)
	return {}


static func _validate_closed_seam(
	p_frames: Array,
	p_table: RoadTransportFrame.FrameTable
) -> Dictionary:
	var first: Dictionary = p_frames[0]
	var last: Dictionary = p_frames[p_frames.size() - 1]
	var position_error: Vector3 = (last["position"] as Vector3) - (first["position"] as Vector3)
	var position_distance := position_error.length()
	if not is_finite(position_distance) or position_distance > RoadTransportFrame.CLOSURE_POSITION_TOLERANCE_M:
		return refuse(
			Refusal.CLOSED_SEAM_MISMATCH,
			"closed seam positions do not coincide within the transport tolerance",
			{
				"position_error_m": position_distance,
				"tolerance_m": RoadTransportFrame.CLOSURE_POSITION_TOLERANCE_M,
			}
		)
	var first_forward: Vector3 = first["forward"]
	var last_forward: Vector3 = last["forward"]
	var tangent_dot := clampf(first_forward.dot(last_forward), -1.0, 1.0)
	var tangent_error := atan2(first_forward.cross(last_forward).length(), tangent_dot)
	if not is_finite(tangent_error) or tangent_error > RoadTransportFrame.CLOSURE_TANGENT_TOLERANCE_RAD:
		return refuse(
			Refusal.CLOSED_SEAM_MISMATCH,
			"closed seam tangents do not coincide within the transport tolerance",
			{
				"tangent_error_rad": tangent_error,
				"tolerance_rad": RoadTransportFrame.CLOSURE_TANGENT_TOLERANCE_RAD,
			}
		)
	var width_error := absf(float(first["width_m"]) - float(last["width_m"]))
	if not is_finite(width_error) or width_error > RoadTransportFrame.CLOSURE_WIDTH_TOLERANCE_M:
		return refuse(
			Refusal.CLOSED_SEAM_MISMATCH,
			"closed seam widths do not agree within the transport tolerance",
			{
				"width_error_m": width_error,
				"tolerance_m": RoadTransportFrame.CLOSURE_WIDTH_TOLERANCE_M,
			}
		)
	return {}


# --- Small utilities ----------------------------------------------------------


static func _bad_number(p_label: String, p_value: Variant, p_expected: String) -> Dictionary:
	return refuse(
		Refusal.BAD_OPTIONS,
		"%s must be %s" % [p_label, p_expected],
		{"received": str(p_value)}
	)


static func _is_number(p_value: Variant) -> bool:
	return typeof(p_value) == TYPE_FLOAT or typeof(p_value) == TYPE_INT


static func _finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)
