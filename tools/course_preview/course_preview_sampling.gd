class_name CoursePreviewSampling
extends RefCounted
## Deterministic pose sampling over a transported `RoadTransportFrame.FrameTable`.
##
## The preview tooling never rebuilds or mutates the road pipeline; it only
## reads the public frame table. This helper interpolates the transported
## frames at an arbitrary station so a preview path can use a bounded number of
## smooth poses independent of the table's own sample spacing. Open tables
## clamp at their endpoints; closed tables wrap by station.

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")

const REFUSAL_NAMES := {
	"bad_table": "bad_table",
	"table_inconsistent": "table_inconsistent",
	"bad_station": "bad_station",
	"nonfinite_derived_state": "nonfinite_derived_state",
	"frame_numerics_inconsistent": "frame_numerics_inconsistent",
}


static func refusal_name(p_name: String) -> String:
	return p_name


## Validates the frame-table input and returns {"ok":true,"table":FrameTable}.
static func validate_table(p_table: Variant) -> Dictionary:
	if typeof(p_table) != TYPE_OBJECT or not (p_table is RoadTransportFrame.FrameTable):
		return {
			"ok": false,
			"code_name": "bad_table",
			"error": "input must be a RoadTransportFrame.FrameTable",
			"diagnostic": {"received_type": type_string(typeof(p_table))},
		}
	var table: RoadTransportFrame.FrameTable = p_table
	if table.schema != RoadTransportFrame.RESULT_SCHEMA:
		return {
			"ok": false,
			"code_name": "table_inconsistent",
			"error": "table schema is not the road frame table schema",
			"diagnostic": {
				"schema": table.schema,
				"expected_schema": RoadTransportFrame.RESULT_SCHEMA,
			},
		}
	if table.frame_count != table.frames.size():
		return {
			"ok": false,
			"code_name": "table_inconsistent",
			"error": "table frame count does not match its frame array",
			"diagnostic": {
				"frame_count_property": table.frame_count,
				"frame_array_size": table.frames.size(),
			},
		}
	if table.frame_count < 2:
		return {
			"ok": false,
			"code_name": "table_inconsistent",
			"error": "a preview needs at least a start and an end frame",
			"diagnostic": {"frame_count": table.frame_count},
		}
	if not is_finite(table.total_length_m) or table.total_length_m <= 0.0:
		return {
			"ok": false,
			"code_name": "table_inconsistent",
			"error": "table total length is not positive and finite",
			"diagnostic": {"total_length_m": table.total_length_m},
		}
	return {"ok": true, "table": table}


## Returns a bounded list of stations from 0 to `total_length_m` inclusive.
## A closed table's final station is the same physical point as its first.
static func uniform_stations(p_table: RoadTransportFrame.FrameTable, p_count: int) -> Array:
	var stations: Array = []
	if p_count < 2:
		return stations
	for index in range(p_count):
		var fraction := float(index) / float(p_count - 1)
		stations.append(float(p_table.total_length_m) * fraction)
	return stations


## Interpolates a transported pose at `p_station`. Returns
## {"ok":true,"pose":Dictionary} or a structured refusal.
static func sample_pose(
	p_table: RoadTransportFrame.FrameTable,
	p_station: float
) -> Dictionary:
	if not is_finite(p_station):
		return {
			"ok": false,
			"code_name": "bad_station",
			"error": "station is not finite",
			"diagnostic": {"station_s": p_station},
		}
	var frames: Array = p_table.frames
	var frame_count := frames.size()
	var total_length := float(p_table.total_length_m)

	var station := p_station
	if p_table.closed:
		station = fmod(station, total_length)
		if station < 0.0:
			station += total_length
		# The seam end duplicates the seam start; sample the start pose there so
		# a closed preview never shows a one-frame seam jump.
		if total_length - station <= 1.0e-9 or station <= 1.0e-9:
			station = 0.0
	else:
		station = clampf(station, 0.0, total_length)
		if station >= total_length - 1.0e-12:
			var last: Dictionary = frames[frame_count - 1]
			return {
				"ok": true,
				"pose": _pose_from_frame(last, station, frame_count - 1, 0.0, station),
			}

	var first_station := float((frames[0] as Dictionary)["s"])
	var last_station := float((frames[frame_count - 1] as Dictionary)["s"])
	if station <= first_station:
		return {
			"ok": true,
			"pose": _pose_from_frame(frames[0], station, 0, 0.0, first_station),
		}
	if station >= last_station:
		return {
			"ok": true,
			"pose": _pose_from_frame(
				frames[frame_count - 1], station, frame_count - 1, 0.0, last_station
			),
		}

	var index := 0
	for candidate in range(frame_count - 1):
		var start_s := float((frames[candidate] as Dictionary)["s"])
		var end_s := float((frames[candidate + 1] as Dictionary)["s"])
		if station >= start_s and station <= end_s:
			index = candidate
			break

	var start: Dictionary = frames[index]
	var end: Dictionary = frames[index + 1]
	var start_s := float(start["s"])
	var end_s := float(end["s"])
	var interval := end_s - start_s
	if not is_finite(interval) or interval <= 1.0e-9:
		return {
			"ok": false,
			"code_name": "table_inconsistent",
			"error": "frame station interval is not positive and finite",
			"diagnostic": {"frame_index": index, "interval_m": interval},
		}
	var t := (station - start_s) / interval
	t = clampf(t, 0.0, 1.0)

	var position: Vector3 = (start["position"] as Vector3).lerp(end["position"], t)
	var forward: Vector3 = (start["forward"] as Vector3).lerp(
		end["forward"] as Vector3, t
	)
	var right_guess: Vector3 = (start["right"] as Vector3).lerp(
		end["right"] as Vector3, t
	)
	var frame := CoursePreviewUtil.orthonormalize_frame(
		forward, right_guess, "preview_station_%s" % station
	)
	if not frame["ok"]:
		return frame

	var width := float(start["width_m"]) + (float(end["width_m"]) - float(start["width_m"])) * t
	var bank := float(start["bank_deg"]) + (float(end["bank_deg"]) - float(start["bank_deg"])) * t
	return {
		"ok": true,
		"pose": {
			"station_s": station,
			"position": position,
			"forward": frame["forward"],
			"right": frame["right"],
			"up": frame["up"],
			"width_m": width,
			"bank_deg": bank,
			"section_id": str(start["section_id"]),
			"surface_id": str(start["surface_id"]),
			"frame_index": index,
			"frame_t": t,
		},
	}


static func _pose_from_frame(
	p_frame: Dictionary,
	p_station: float,
	p_frame_index: int,
	p_frame_t: float,
	p_recorded_s: float
) -> Dictionary:
	return {
		"station_s": p_station,
		"recorded_s": float(p_recorded_s),
		"position": p_frame["position"],
		"forward": p_frame["forward"],
		"right": p_frame["right"],
		"up": p_frame["up"],
		"width_m": float(p_frame["width_m"]),
		"bank_deg": float(p_frame["bank_deg"]),
		"section_id": str(p_frame["section_id"]),
		"surface_id": str(p_frame["surface_id"]),
		"frame_index": p_frame_index,
		"frame_t": p_frame_t,
	}
