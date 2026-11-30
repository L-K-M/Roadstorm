class_name CoursePreviewTurntable
extends RefCounted
## Deterministic car turntable pose sequence.
##
## The turntable is a bounded sequence of car yaw poses about the car's local
## +Y axis, with a fixed preview camera and a documented framing radius derived
## from the declared dimensions. It exports data only; the car mesh itself is
## later content, so this slice never loads or renders a car model.

const CoursePreviewUtil := preload("res://tools/course_preview/course_preview_util.gd")

const RESULT_SCHEMA := "roadstorm.course_preview_turntable.v1"

const KEY_CAR_ID := "car_id"
const KEY_REVISION := "revision"
const KEY_LENGTH_M := "length_m"
const KEY_WIDTH_M := "width_m"
const KEY_HEIGHT_M := "height_m"
const KEY_WHEELBASE_M := "wheelbase_m"
const DEFINITION_KEYS: Array = [
	KEY_CAR_ID,
	KEY_REVISION,
	KEY_LENGTH_M,
	KEY_WIDTH_M,
	KEY_HEIGHT_M,
	KEY_WHEELBASE_M,
]
const REQUIRED_DEFINITION_KEYS: Array = [
	KEY_CAR_ID,
	KEY_REVISION,
	KEY_LENGTH_M,
	KEY_WIDTH_M,
	KEY_HEIGHT_M,
]

const OPTION_YAW_STEP_DEG := "yaw_step_deg"
const OPTION_POSE_COUNT := "pose_count"
const OPTION_CAMERA_HEIGHT_M := "camera_height_m"
const OPTION_CAMERA_DISTANCE_M := "camera_distance_m"
const OPTION_CAMERA_ELEVATION_DEG := "camera_elevation_deg"
const OPTION_TARGET_HEIGHT_M := "target_height_m"
const OPTION_FOV_DEG := "fov_deg"
const OPTION_KEYS: Array = [
	OPTION_YAW_STEP_DEG,
	OPTION_POSE_COUNT,
	OPTION_CAMERA_HEIGHT_M,
	OPTION_CAMERA_DISTANCE_M,
	OPTION_CAMERA_ELEVATION_DEG,
	OPTION_TARGET_HEIGHT_M,
	OPTION_FOV_DEG,
]

const DEFAULT_YAW_STEP_DEG := 15.0
const MIN_YAW_STEP_DEG := 0.5
const MAX_YAW_STEP_DEG := 180.0
const DEFAULT_POSE_COUNT := 0
const MIN_POSE_COUNT := 2
const MAX_POSE_COUNT := 360
const DEFAULT_CAMERA_HEIGHT_M := 1.2
const MIN_CAMERA_HEIGHT_M := 0.0
const MAX_CAMERA_HEIGHT_M := 50.0
const DEFAULT_CAMERA_DISTANCE_M := 0.0
const MIN_CAMERA_DISTANCE_M := 0.1
const MAX_CAMERA_DISTANCE_M := 1000.0
const DEFAULT_CAMERA_ELEVATION_DEG := 12.0
const MIN_CAMERA_ELEVATION_DEG := -89.0
const MAX_CAMERA_ELEVATION_DEG := 89.0
const DEFAULT_TARGET_HEIGHT_M := 0.0
const MIN_TARGET_HEIGHT_M := 0.0
const MAX_TARGET_HEIGHT_M := 10.0
const DEFAULT_FOV_DEG := 45.0
const MIN_FOV_DEG := 1.0
const MAX_FOV_DEG := 170.0

const MIN_DIMENSION_M := 0.1
const MAX_DIMENSION_M := 20.0
const MIN_WHEELBASE_M := 0.1
const MAX_WHEELBASE_M := 10.0

const REFUSAL_NAMES := {
	0: "none",
	1: "bad_definition",
	2: "bad_options",
	3: "nonfinite_derived_state",
}

const TURNTABLE_POLICY := (
	"car yaw increases monotonically about local +Y; the camera is fixed at a "
	+ "front three-quarter preview pose and the car rotates under it"
)
const FRAMING_POLICY := (
	"the framing radius is half the diagonal of the declared length/width; the "
	+ "default camera distance is max(6 m, 2.5 * max(length, width))"
)


enum Refusal {
	NONE = 0,
	BAD_DEFINITION,
	BAD_OPTIONS,
	NONFINITE_DERIVED_STATE,
}


class Turntable extends RefCounted:
	var _car_id := ""
	var _revision := ""
	var _length_m := 0.0
	var _width_m := 0.0
	var _height_m := 0.0
	var _wheelbase_m := 0.0
	var _radius_m := 0.0
	var _pose_count := 0
	var _poses: Array = []
	var _options: Dictionary = {}

	var schema: String: get = _get_schema
	var car_id: String: get = _get_car_id
	var revision: String: get = _get_revision
	var length_m: float: get = _get_length_m
	var width_m: float: get = _get_width_m
	var height_m: float: get = _get_height_m
	var wheelbase_m: float: get = _get_wheelbase_m
	var radius_m: float: get = _get_radius_m
	var pose_count: int: get = _get_pose_count
	var poses: Array: get = _get_poses
	var options: Dictionary: get = _get_options
	var turntable_policy: String: get = _get_turntable_policy
	var framing_policy: String: get = _get_framing_policy

	static func make(
		p_car_id: String,
		p_revision: String,
		p_length_m: float,
		p_width_m: float,
		p_height_m: float,
		p_wheelbase_m: float,
		p_radius_m: float,
		p_poses: Array,
		p_options: Dictionary
	) -> Turntable:
		var turntable := Turntable.new()
		turntable._car_id = p_car_id
		turntable._revision = p_revision
		turntable._length_m = p_length_m
		turntable._width_m = p_width_m
		turntable._height_m = p_height_m
		turntable._wheelbase_m = p_wheelbase_m
		turntable._radius_m = p_radius_m
		turntable._poses = p_poses.duplicate(true)
		turntable._options = p_options.duplicate(true)
		return turntable

	func _get_schema() -> String:
		return RESULT_SCHEMA

	func _get_car_id() -> String:
		return _car_id

	func _get_revision() -> String:
		return _revision

	func _get_length_m() -> float:
		return _length_m

	func _get_width_m() -> float:
		return _width_m

	func _get_height_m() -> float:
		return _height_m

	func _get_wheelbase_m() -> float:
		return _wheelbase_m

	func _get_radius_m() -> float:
		return _radius_m

	func _get_pose_count() -> int:
		return _poses.size()

	func _get_poses() -> Array:
		return _poses.duplicate(true)

	func _get_options() -> Dictionary:
		return _options.duplicate(true)

	func _get_turntable_policy() -> String:
		return TURNTABLE_POLICY

	func _get_framing_policy() -> String:
		return FRAMING_POLICY

	func summary() -> Dictionary:
		return {
			"schema": RESULT_SCHEMA,
			"car_id": _car_id,
			"revision": _revision,
			"length_m": _length_m,
			"width_m": _width_m,
			"height_m": _height_m,
			"wheelbase_m": _wheelbase_m,
			"radius_m": _radius_m,
			"pose_count": _poses.size(),
			"turntable_policy": TURNTABLE_POLICY,
			"framing_policy": FRAMING_POLICY,
		}

	func to_dictionary() -> Dictionary:
		return {
			"schema": RESULT_SCHEMA,
			"car_id": _car_id,
			"revision": _revision,
			"length_m": _length_m,
			"width_m": _width_m,
			"height_m": _height_m,
			"wheelbase_m": _wheelbase_m,
			"radius_m": _radius_m,
			"pose_count": _poses.size(),
			"options": _options.duplicate(true),
			"turntable_policy": TURNTABLE_POLICY,
			"framing_policy": FRAMING_POLICY,
			"poses": _poses.duplicate(true),
		}


static func refusal_name(p_code: int) -> String:
	return str(REFUSAL_NAMES.get(p_code, "unknown_code_%d" % p_code))


static func default_options() -> Dictionary:
	return {
		OPTION_YAW_STEP_DEG: DEFAULT_YAW_STEP_DEG,
		OPTION_POSE_COUNT: DEFAULT_POSE_COUNT,
		OPTION_CAMERA_HEIGHT_M: DEFAULT_CAMERA_HEIGHT_M,
		OPTION_CAMERA_DISTANCE_M: DEFAULT_CAMERA_DISTANCE_M,
		OPTION_CAMERA_ELEVATION_DEG: DEFAULT_CAMERA_ELEVATION_DEG,
		OPTION_TARGET_HEIGHT_M: DEFAULT_TARGET_HEIGHT_M,
		OPTION_FOV_DEG: DEFAULT_FOV_DEG,
	}


## Builds a turntable pose sequence from a plain car definition dictionary.
## On success returns {"ok":true,"code":0,"code_name":"none","error":"",
## "diagnostic":{},"turntable":Turntable}. On failure `turntable` is null.
static func build_turntable(p_definition: Variant, p_options: Variant = {}) -> Dictionary:
	if typeof(p_definition) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.BAD_DEFINITION,
			"definition must be a dictionary",
			{"received_type": type_string(typeof(p_definition))},
		)
	var definition: Dictionary = p_definition
	for key in definition:
		if not DEFINITION_KEYS.has(str(key)):
			return _refuse(
				Refusal.BAD_DEFINITION,
				"unknown definition key '%s'" % str(key),
				{"key": str(key), "known_keys": DEFINITION_KEYS.duplicate()},
			)
	for key in REQUIRED_DEFINITION_KEYS:
		if not definition.has(key):
			return _refuse(
				Refusal.BAD_DEFINITION,
				"definition is missing required key '%s'" % str(key),
				{"missing_key": str(key)},
			)

	var car_id := str(definition[KEY_CAR_ID])
	if car_id.strip_edges().is_empty():
		return _refuse(
			Refusal.BAD_DEFINITION,
			"car_id must be a non-empty string",
			{"received": car_id},
		)
	var revision := str(definition[KEY_REVISION])
	if revision.strip_edges().is_empty():
		return _refuse(
			Refusal.BAD_DEFINITION,
			"revision must be a non-empty string",
			{"received": revision},
		)

	var dimensions := {}
	for key in [KEY_LENGTH_M, KEY_WIDTH_M, KEY_HEIGHT_M, KEY_WHEELBASE_M]:
		if not definition.has(key):
			dimensions[key] = 0.0
			continue
		var value: Variant = definition[key]
		if not CoursePreviewUtil.is_number(value):
			return _refuse(
				Refusal.BAD_DEFINITION,
				"definition %s must be a number" % key,
				{"key": key, "received": str(value)},
			)
		var numeric := float(value)
		var minimum := MIN_DIMENSION_M
		var maximum := MAX_DIMENSION_M
		if key == KEY_WHEELBASE_M:
			minimum = MIN_WHEELBASE_M
			maximum = MAX_WHEELBASE_M
		if not is_finite(numeric) or numeric < minimum or numeric > maximum:
			return _refuse(
				Refusal.BAD_DEFINITION,
				"definition %s is outside the supported range" % key,
				{"key": key, "value": numeric, "min": minimum, "max": maximum},
			)
		dimensions[key] = numeric

	if dimensions[KEY_WHEELBASE_M] > dimensions[KEY_LENGTH_M]:
		return _refuse(
			Refusal.BAD_DEFINITION,
			"wheelbase_m must not exceed length_m",
			{
				"wheelbase_m": dimensions[KEY_WHEELBASE_M],
				"length_m": dimensions[KEY_LENGTH_M],
			},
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

	var pose_count := int(opts[OPTION_POSE_COUNT])
	if pose_count == 0:
		pose_count = maxi(
			MIN_POSE_COUNT,
			ceili(360.0 / float(opts[OPTION_YAW_STEP_DEG])),
		)
	pose_count = clampi(pose_count, MIN_POSE_COUNT, MAX_POSE_COUNT)
	var yaw_step := 360.0 / float(pose_count)

	var target_height := float(opts[OPTION_TARGET_HEIGHT_M])
	if target_height == 0.0:
		target_height = 0.5 * float(dimensions[KEY_HEIGHT_M])
	target_height = clampf(target_height, 0.0, float(dimensions[KEY_HEIGHT_M]))

	var camera_distance := float(opts[OPTION_CAMERA_DISTANCE_M])
	if camera_distance == 0.0:
		camera_distance = maxf(
			6.0,
			2.5 * maxf(float(dimensions[KEY_LENGTH_M]), float(dimensions[KEY_WIDTH_M])),
		)

	var elevation_rad := deg_to_rad(float(opts[OPTION_CAMERA_ELEVATION_DEG]))
	var camera_offset := Vector3(
		0.0,
		(target_height + float(opts[OPTION_CAMERA_HEIGHT_M]))
		+ camera_distance * sin(elevation_rad),
		camera_distance * cos(elevation_rad)
	)
	var camera_position := Vector3(camera_offset.x, camera_offset.y, camera_offset.z)
	var look_target := Vector3(0.0, target_height, 0.0)
	var basis := CoursePreviewUtil.camera_basis_from_forward(
		look_target - camera_position, Vector3.UP
	)
	if not basis["ok"]:
		return _refuse(
			Refusal.NONFINITE_DERIVED_STATE,
			basis["error"],
			{},
		)

	var radius := 0.5 * sqrt(
		pow(float(dimensions[KEY_LENGTH_M]), 2.0) + pow(float(dimensions[KEY_WIDTH_M]), 2.0)
	)
	if not is_finite(radius) or radius <= 0.0:
		return _refuse(
			Refusal.NONFINITE_DERIVED_STATE,
			"framing radius is not positive and finite",
			{},
		)

	var poses: Array = []
	for index in range(pose_count):
		var yaw_deg := yaw_step * float(index)
		var yaw_rad := deg_to_rad(yaw_deg)
		var car_basis := Basis(Vector3.UP, yaw_rad)
		var car_forward := car_basis * Vector3.FORWARD
		var car_right := car_basis * Vector3.RIGHT
		var car_up := car_basis * Vector3.UP
		var pose := {
			"index": index,
			"yaw_deg": yaw_deg,
			"car_forward": car_forward,
			"car_right": car_right,
			"car_up": car_up,
			"car_basis": car_basis,
			"camera_position": camera_position,
			"camera_forward": basis["forward"],
			"camera_right": basis["right"],
			"camera_up": basis["up"],
			"camera_basis": Basis(basis["right"], basis["up"], -basis["forward"]),
			"look_target": look_target,
			"fov_deg": float(opts[OPTION_FOV_DEG]),
			"aspect_ratio": 1.0,
		}
		if not _finite_pose(pose):
			return _refuse(
				Refusal.NONFINITE_DERIVED_STATE,
				"a turntable pose became nonfinite",
				{"pose_index": index},
			)
		poses.append(pose)

	var turntable := Turntable.make(
		car_id,
		revision,
		float(dimensions[KEY_LENGTH_M]),
		float(dimensions[KEY_WIDTH_M]),
		float(dimensions[KEY_HEIGHT_M]),
		float(dimensions[KEY_WHEELBASE_M]),
		radius,
		poses,
		opts,
	)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": turntable.summary(),
		"turntable": turntable,
	}


static func _resolve_options(p_options: Dictionary) -> Dictionary:
	var opts := default_options()
	var readers := [
		[OPTION_YAW_STEP_DEG, MIN_YAW_STEP_DEG, MAX_YAW_STEP_DEG],
		[OPTION_CAMERA_HEIGHT_M, MIN_CAMERA_HEIGHT_M, MAX_CAMERA_HEIGHT_M],
		[OPTION_CAMERA_DISTANCE_M, MIN_CAMERA_DISTANCE_M, MAX_CAMERA_DISTANCE_M],
		[
			OPTION_CAMERA_ELEVATION_DEG,
			MIN_CAMERA_ELEVATION_DEG,
			MAX_CAMERA_ELEVATION_DEG,
		],
		[OPTION_TARGET_HEIGHT_M, MIN_TARGET_HEIGHT_M, MAX_TARGET_HEIGHT_M],
		[OPTION_FOV_DEG, MIN_FOV_DEG, MAX_FOV_DEG],
	]
	for reader in readers:
		var key := str(reader[0])
		var result := CoursePreviewUtil.ranged_float_option(
			p_options,
			key,
			float(opts[key]),
			float(reader[1]),
			float(reader[2]),
			Refusal.BAD_OPTIONS,
			refusal_name(Refusal.BAD_OPTIONS),
		)
		if not result["ok"]:
			return result
		opts[key] = result["value"]
	var pose_result := CoursePreviewUtil.int_option(
		p_options,
		OPTION_POSE_COUNT,
		int(opts[OPTION_POSE_COUNT]),
		0,
		MAX_POSE_COUNT,
		Refusal.BAD_OPTIONS,
		refusal_name(Refusal.BAD_OPTIONS),
	)
	if not pose_result["ok"]:
		return pose_result
	opts[OPTION_POSE_COUNT] = pose_result["value"]
	return {"ok": true, "options": opts}


static func _finite_pose(p_pose: Dictionary) -> bool:
	return (
		CoursePreviewUtil.is_finite_vector3(p_pose["car_forward"])
		and CoursePreviewUtil.is_finite_vector3(p_pose["car_right"])
		and CoursePreviewUtil.is_finite_vector3(p_pose["car_up"])
		and CoursePreviewUtil.is_finite_vector3(p_pose["camera_position"])
		and CoursePreviewUtil.is_finite_vector3(p_pose["camera_forward"])
		and CoursePreviewUtil.is_finite_vector3(p_pose["camera_right"])
		and CoursePreviewUtil.is_finite_vector3(p_pose["camera_up"])
		and is_finite(float(p_pose["yaw_deg"]))
	)


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"turntable": null,
	}
