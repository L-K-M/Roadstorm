class_name CosmeticSurfaceSampler
extends RefCounted

const STATIC_WORLD_MASK := 1
const DEFAULT_MAX_SEGMENT_LENGTH_M := 2.0
const DEFAULT_MIN_SUPPORT_NORMAL_Y := 0.35
const DEFAULT_MAX_QUERIES_PER_PHYSICS_FRAME := 24
const HARD_MAX_SEGMENT_LENGTH_M := 8.0
const HARD_MAX_QUERIES_PER_PHYSICS_FRAME := 64
const MIN_SEGMENT_LENGTH_M := 0.0001
const MIN_NORMAL_LENGTH := 0.0001

class Result:
	var ok := false
	var hit := false
	var refused := false
	var reason := ""
	var position := Vector3.ZERO
	var normal := Vector3.ZERO
	var collider_id := 0
	var collider_rid := RID()
	var segment_length_m := 0.0
	var query_performed := false
	var physics_frame := -1

	func to_dict() -> Dictionary:
		return {
			"ok": ok,
			"hit": hit,
			"refused": refused,
			"reason": reason,
			"position": [position.x, position.y, position.z],
			"normal": [normal.x, normal.y, normal.z],
			"collider_id": collider_id,
			"segment_length_m": segment_length_m,
			"query_performed": query_performed,
			"physics_frame": physics_frame,
		}

static func make_hit(
	position: Vector3,
	normal: Vector3,
	collider_id: int,
	collider_rid: RID,
	segment_length_m: float,
	physics_frame: int
) -> Result:
	var result := Result.new()
	result.ok = true
	result.hit = true
	result.reason = "hit"
	result.position = position
	result.normal = normal
	result.collider_id = collider_id
	result.collider_rid = collider_rid
	result.segment_length_m = segment_length_m
	result.query_performed = true
	result.physics_frame = physics_frame
	return result

static func make_no_hit(
	reason: String,
	segment_length_m: float,
	physics_frame: int,
	query_performed := true
) -> Result:
	var result := Result.new()
	result.ok = true
	result.reason = reason
	result.segment_length_m = segment_length_m
	result.query_performed = query_performed
	result.physics_frame = physics_frame
	return result

static func make_refusal(
	reason: String,
	segment_length_m := 0.0,
	physics_frame := -1,
	query_performed := false
) -> Result:
	var result := Result.new()
	result.refused = true
	result.reason = reason
	result.segment_length_m = segment_length_m
	result.query_performed = query_performed
	result.physics_frame = physics_frame
	return result

static func finite_vec3(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)

func sample_segment(
	_world_from: Vector3,
	_world_to: Vector3,
	_motion_hint: Vector3 = Vector3.ZERO
) -> Result:
	return make_refusal("not_implemented")
