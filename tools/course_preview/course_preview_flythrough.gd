class_name CoursePreviewFlythrough
extends RefCounted
## Deterministic flythrough camera path over a transported road frame table.
##
## The path is a bounded sequence of camera poses sampled at uniform stations
## along the course. Each pose is interpolated from the transported frames and
## looks ahead to a road point `look_ahead_m` further along the course, so the
## camera follows the road instead of a fixed world axis. Open tables clamp at
## their endpoints; closed tables wrap by station. The component exports pure
## data and never renders, builds meshes, reads files or mutates the road
## pipeline.

const CoursePreviewSampling := preload(
	"res://tools/course_preview/course_preview_sampling.gd"
)
const CoursePreviewUtil := preload("res://tools/course_preview/course_preview_util.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")

const RESULT_SCHEMA := "roadstorm.course_preview_path.v1"

const OPTION_POSE_COUNT := "pose_count"
const OPTION_CAMERA_HEIGHT_M := "camera_height_m"
const OPTION_LOOK_AHEAD_M := "look_ahead_m"
const OPTION_LOOK_HEIGHT_M := "look_height_m"
const OPTION_FOV_DEG := "fov_deg"
const OPTION_ASPECT_RATIO := "aspect_ratio"
const OPTION_LATERAL_OFFSET_M := "lateral_offset_m"
const OPTION_SMOOTHING_PASSES := "smoothing_passes"
const OPTION_KEYS: Array = [
	OPTION_POSE_COUNT,
	OPTION_CAMERA_HEIGHT_M,
	OPTION_LOOK_AHEAD_M,
	OPTION_LOOK_HEIGHT_M,
	OPTION_FOV_DEG,
	OPTION_ASPECT_RATIO,
	OPTION_LATERAL_OFFSET_M,
	OPTION_SMOOTHING_PASSES,
]

const DEFAULT_POSE_COUNT := 64
const MIN_POSE_COUNT := 2
const MAX_POSE_COUNT := 256
const DEFAULT_CAMERA_HEIGHT_M := 3.0
const MIN_CAMERA_HEIGHT_M := 0.1
const MAX_CAMERA_HEIGHT_M := 50.0
const DEFAULT_LOOK_AHEAD_M := 12.0
const MIN_LOOK_AHEAD_M := 0.0
const MAX_LOOK_AHEAD_M := 500.0
const DEFAULT_LOOK_HEIGHT_M := 0.5
const MIN_LOOK_HEIGHT_M := 0.0
const MAX_LOOK_HEIGHT_M := 100.0
const DEFAULT_FOV_DEG := 60.0
const MIN_FOV_DEG := 1.0
const MAX_FOV_DEG := 170.0
const DEFAULT_ASPECT_RATIO := 16.0 / 9.0
const MIN_ASPECT_RATIO := 0.1
const MAX_ASPECT_RATIO := 10.0
const DEFAULT_LATERAL_OFFSET_M := 0.0
const MIN_LATERAL_OFFSET_M := -50.0
const MAX_LATERAL_OFFSET_M := 50.0
const DEFAULT_SMOOTHING_PASSES := 0
const MIN_SMOOTHING_PASSES := 0
const MAX_SMOOTHING_PASSES := 4

const REFUSAL_NAMES := {
	0: "none",
	1: "bad_table",
	2: "table_inconsistent",
	3: "bad_options",
	4: "bad_station",
	5: "nonfinite_derived_state",
	6: "frame_numerics_inconsistent",
}

const PATH_POLICY := (
	"poses are sampled at uniform stations from 0 to total_length_m inclusive; "
	+ "open tables clamp at their endpoints and closed tables wrap by station"
)
const CAMERA_POLICY := (
	"camera position is the interpolated road centreline plus road up times "
	+ "camera_height_m plus road right times lateral_offset_m; the camera looks "
	+ "at the road point look_ahead_m ahead, raised by look_height_m"
)
const ORIENTATION_POLICY := (
	"camera basis columns are right, up, -forward; right = forward.cross(up_hint) "
	+ "and up = right.cross(forward), so the basis stays right-handed"
)


enum Refusal {
	NONE = 0,
	BAD_TABLE,
	TABLE_INCONSISTENT,
	BAD_OPTIONS,
	BAD_STATION,
	NONFINITE_DERIVED_STATE,
	FRAME_NUMERICS_INCONSISTENT,
}


## A successful flythrough path. Exposes read-only properties and plain-data
## serialization.
class FlythroughPath extends RefCounted:
	var _course_id := ""
	var _revision := ""
	var _closed := false
	var _total_length_m := 0.0
	var _pose_count := 0
	var _poses: Array = []
	var _options: Dictionary = {}

	var schema: String: get = _get_schema
	var course_id: String: get = _get_course_id
	var revision: String: get = _get_revision
	var closed: bool: get = _get_closed
	var total_length_m: float: get = _get_total_length_m
	var pose_count: int: get = _get_pose_count
	var poses: Array: get = _get_poses
	var options: Dictionary: get = _get_options
	var path_policy: String: get = _get_path_policy
	var camera_policy: String: get = _get_camera_policy
	var orientation_policy: String: get = _get_orientation_policy

	static func make(
		p_course_id: String,
		p_revision: String,
		p_closed: bool,
		p_total_length_m: float,
		p_poses: Array,
		p_options: Dictionary
	) -> FlythroughPath:
		var path := FlythroughPath.new()
		path._course_id = p_course_id
		path._revision = p_revision
		path._closed = p_closed
		path._total_length_m = p_total_length_m
		path._poses = p_poses.duplicate(true)
		path._options = p_options.duplicate(true)
		return path

	func _get_schema() -> String:
		return RESULT_SCHEMA

	func _get_course_id() -> String:
		return _course_id

	func _get_revision() -> String:
		return _revision

	func _get_closed() -> bool:
		return _closed

	func _get_total_length_m() -> float:
		return _total_length_m

	func _get_pose_count() -> int:
		return _poses.size()

	func _get_poses() -> Array:
		return _poses.duplicate(true)

	func _get_options() -> Dictionary:
		return _options.duplicate(true)

	func _get_path_policy() -> String:
		return PATH_POLICY

	func _get_camera_policy() -> String:
		return CAMERA_POLICY

	func _get_orientation_policy() -> String:
		return ORIENTATION_POLICY

	func pose(p_index: int) -> Dictionary:
		if p_index < 0 or p_index >= _poses.size():
			return {}
		return (_poses[p_index] as Dictionary).duplicate(true)

	func summary() -> Dictionary:
		return {
			"schema": RESULT_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"total_length_m": _total_length_m,
			"pose_count": _poses.size(),
			"path_policy": PATH_POLICY,
			"camera_policy": CAMERA_POLICY,
			"orientation_policy": ORIENTATION_POLICY,
		}

	func to_dictionary() -> Dictionary:
		var pose_dicts: Array = []
		for pose in _poses:
			pose_dicts.append(CoursePreviewFlythrough._pose_to_dictionary(pose as Dictionary))
		var out := {
			"schema": RESULT_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"total_length_m": _total_length_m,
			"pose_count": _poses.size(),
			"options": _options.duplicate(true),
			"path_policy": PATH_POLICY,
			"camera_policy": CAMERA_POLICY,
			"orientation_policy": ORIENTATION_POLICY,
			"poses": pose_dicts,
		}
		return out


static func refusal_name(p_code: int) -> String:
	return str(REFUSAL_NAMES.get(p_code, "unknown_code_%d" % p_code))


static func default_options() -> Dictionary:
	return {
		OPTION_POSE_COUNT: DEFAULT_POSE_COUNT,
		OPTION_CAMERA_HEIGHT_M: DEFAULT_CAMERA_HEIGHT_M,
		OPTION_LOOK_AHEAD_M: DEFAULT_LOOK_AHEAD_M,
		OPTION_LOOK_HEIGHT_M: DEFAULT_LOOK_HEIGHT_M,
		OPTION_FOV_DEG: DEFAULT_FOV_DEG,
		OPTION_ASPECT_RATIO: DEFAULT_ASPECT_RATIO,
		OPTION_LATERAL_OFFSET_M: DEFAULT_LATERAL_OFFSET_M,
		OPTION_SMOOTHING_PASSES: DEFAULT_SMOOTHING_PASSES,
	}


## Builds a flythrough path. On success returns
## {"ok":true,"code":0,"code_name":"none","error":"","diagnostic":{},
## "path":FlythroughPath}. On failure `path` is null and no partial result is
## returned.
static func build_path(p_table: Variant, p_options: Variant = {}) -> Dictionary:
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

	var stations := CoursePreviewSampling.uniform_stations(
		table, int(opts[OPTION_POSE_COUNT])
	)
	var poses: Array = []
	for index in range(stations.size()):
		var station := float(stations[index])
		var pose := _build_pose(table, station, opts, index)
		if not pose["ok"]:
			return _refuse(
				Refusal.BAD_STATION
				if str(pose["code_name"]) == "bad_station"
				else Refusal.NONFINITE_DERIVED_STATE,
				pose["error"],
				pose["diagnostic"],
			)
		poses.append(pose["pose"])

	if int(opts[OPTION_SMOOTHING_PASSES]) > 0:
		poses = _smooth_poses(poses, int(opts[OPTION_SMOOTHING_PASSES]))

	var path := FlythroughPath.make(
		table.course_id,
		table.revision,
		table.closed,
		table.total_length_m,
		poses,
		opts,
	)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": path.summary(),
		"path": path,
	}


static func _resolve_options(p_options: Dictionary) -> Dictionary:
	var opts := default_options()
	var readers := [
		[
			OPTION_POSE_COUNT,
			CoursePreviewUtil.int_option,
			MIN_POSE_COUNT,
			MAX_POSE_COUNT,
		],
		[
			OPTION_CAMERA_HEIGHT_M,
			CoursePreviewUtil.ranged_float_option,
			MIN_CAMERA_HEIGHT_M,
			MAX_CAMERA_HEIGHT_M,
		],
		[
			OPTION_LOOK_AHEAD_M,
			CoursePreviewUtil.ranged_float_option,
			MIN_LOOK_AHEAD_M,
			MAX_LOOK_AHEAD_M,
		],
		[
			OPTION_LOOK_HEIGHT_M,
			CoursePreviewUtil.ranged_float_option,
			MIN_LOOK_HEIGHT_M,
			MAX_LOOK_HEIGHT_M,
		],
		[
			OPTION_FOV_DEG,
			CoursePreviewUtil.ranged_float_option,
			MIN_FOV_DEG,
			MAX_FOV_DEG,
		],
		[
			OPTION_ASPECT_RATIO,
			CoursePreviewUtil.ranged_float_option,
			MIN_ASPECT_RATIO,
			MAX_ASPECT_RATIO,
		],
		[
			OPTION_LATERAL_OFFSET_M,
			CoursePreviewUtil.ranged_float_option,
			MIN_LATERAL_OFFSET_M,
			MAX_LATERAL_OFFSET_M,
		],
		[
			OPTION_SMOOTHING_PASSES,
			CoursePreviewUtil.int_option,
			MIN_SMOOTHING_PASSES,
			MAX_SMOOTHING_PASSES,
		],
	]
	for reader in readers:
		var key := str(reader[0])
		var result: Dictionary = reader[1].call(
			p_options,
			key,
			opts[key],
			reader[2],
			reader[3],
			Refusal.BAD_OPTIONS,
			refusal_name(Refusal.BAD_OPTIONS)
		)
		if not result["ok"]:
			return result
		opts[key] = result["value"]
	return {"ok": true, "options": opts}


static func _build_pose(
	p_table: RoadTransportFrame.FrameTable,
	p_station: float,
	p_options: Dictionary,
	p_index: int
) -> Dictionary:
	var road := CoursePreviewSampling.sample_pose(p_table, p_station)
	if not road["ok"]:
		return road
	var road_pose: Dictionary = road["pose"]

	var look_station := p_station + float(p_options[OPTION_LOOK_AHEAD_M])
	var look := CoursePreviewSampling.sample_pose(p_table, look_station)
	if not look["ok"]:
		return look
	var look_pose: Dictionary = look["pose"]
	var look_target: Vector3 = look_pose["position"] + (look_pose["up"] as Vector3) * float(
		p_options[OPTION_LOOK_HEIGHT_M]
	)

	var road_position: Vector3 = road_pose["position"]
	var road_up: Vector3 = road_pose["up"]
	var road_right: Vector3 = road_pose["right"]
	var camera_position := (
		road_position
		+ road_up * float(p_options[OPTION_CAMERA_HEIGHT_M])
		+ road_right * float(p_options[OPTION_LATERAL_OFFSET_M])
	)
	if not CoursePreviewUtil.is_finite_vector3(camera_position):
		return _bad_pose("camera position became nonfinite", p_station)
	if not CoursePreviewUtil.is_finite_vector3(look_target):
		return _bad_pose("look target became nonfinite", p_station)

	var basis := CoursePreviewUtil.camera_basis_from_forward(
		look_target - camera_position, road_up
	)
	if not basis["ok"]:
		return _bad_pose(basis["error"], p_station)

	var camera_forward: Vector3 = basis["forward"]
	var camera_right: Vector3 = basis["right"]
	var camera_up: Vector3 = basis["up"]
	if not _right_handed(camera_right, camera_up, camera_forward):
		return _bad_pose("camera basis is not right-handed", p_station)

	return {
		"ok": true,
		"pose": {
			"index": p_index,
			"station_s": p_station,
			"road_position": road_position,
			"road_forward": road_pose["forward"],
			"road_right": road_right,
			"road_up": road_up,
			"road_width_m": road_pose["width_m"],
			"road_bank_deg": road_pose["bank_deg"],
			"position": camera_position,
			"forward": camera_forward,
			"right": camera_right,
			"up": camera_up,
			"basis": Basis(camera_right, camera_up, -camera_forward),
			"look_station_s": look_station,
			"look_target": look_target,
			"fov_deg": float(p_options[OPTION_FOV_DEG]),
			"aspect_ratio": float(p_options[OPTION_ASPECT_RATIO]),
			"camera_height_m": float(p_options[OPTION_CAMERA_HEIGHT_M]),
			"lateral_offset_m": float(p_options[OPTION_LATERAL_OFFSET_M]),
		},
	}


static func _smooth_poses(p_poses: Array, p_passes: int) -> Array:
	if p_poses.size() < 3:
		return p_poses
	var current := p_poses
	for _pass in range(p_passes):
		var next: Array = []
		next.append(current[0])
		for index in range(1, current.size() - 1):
			var previous: Dictionary = current[index - 1]
			var here: Dictionary = current[index]
			var following: Dictionary = current[index + 1]
			var smoothed := here.duplicate(true)
			smoothed["position"] = (
				(previous["position"] as Vector3) * 0.25
				+ (here["position"] as Vector3) * 0.5
				+ (following["position"] as Vector3) * 0.25
			)
			smoothed["look_target"] = (
				(previous["look_target"] as Vector3) * 0.25
				+ (here["look_target"] as Vector3) * 0.5
				+ (following["look_target"] as Vector3) * 0.25
			)
			next.append(smoothed)
		next.append(current[current.size() - 1])
		current = next
	return current


static func _right_handed(p_right: Vector3, p_up: Vector3, p_forward: Vector3) -> bool:
	if not CoursePreviewUtil.is_finite_vector3(p_right):
		return false
	if not CoursePreviewUtil.is_finite_vector3(p_up):
		return false
	if not CoursePreviewUtil.is_finite_vector3(p_forward):
		return false
	var determinant := Basis(p_right, p_up, -p_forward).determinant()
	return is_finite(determinant) and absf(determinant - 1.0) <= 0.0001


static func _bad_pose(p_error: String, p_station: float) -> Dictionary:
	return {
		"ok": false,
		"code_name": "nonfinite_derived_state",
		"error": p_error,
		"diagnostic": {"station_s": p_station},
	}


static func _pose_to_dictionary(p_pose: Dictionary) -> Dictionary:
	return {
		"index": int(p_pose["index"]),
		"station_s": float(p_pose["station_s"]),
		"road_position": CoursePreviewUtil.vector3_to_array(p_pose["road_position"]),
		"road_forward": CoursePreviewUtil.vector3_to_array(p_pose["road_forward"]),
		"road_right": CoursePreviewUtil.vector3_to_array(p_pose["road_right"]),
		"road_up": CoursePreviewUtil.vector3_to_array(p_pose["road_up"]),
		"road_width_m": float(p_pose["road_width_m"]),
		"road_bank_deg": float(p_pose["road_bank_deg"]),
		"position": CoursePreviewUtil.vector3_to_array(p_pose["position"]),
		"forward": CoursePreviewUtil.vector3_to_array(p_pose["forward"]),
		"right": CoursePreviewUtil.vector3_to_array(p_pose["right"]),
		"up": CoursePreviewUtil.vector3_to_array(p_pose["up"]),
		"basis": CoursePreviewUtil.basis_to_array(p_pose["basis"]),
		"look_station_s": float(p_pose["look_station_s"]),
		"look_target": CoursePreviewUtil.vector3_to_array(p_pose["look_target"]),
		"fov_deg": float(p_pose["fov_deg"]),
		"aspect_ratio": float(p_pose["aspect_ratio"]),
		"camera_height_m": float(p_pose["camera_height_m"]),
		"lateral_offset_m": float(p_pose["lateral_offset_m"]),
	}


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"path": null,
	}
