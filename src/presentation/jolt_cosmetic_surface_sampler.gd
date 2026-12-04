class_name JoltCosmeticSurfaceSampler
extends CosmeticSurfaceSampler

const CONFIG_KEYS: Array[String] = [
	"world",
	"collision_mask",
	"max_segment_length_m",
	"min_support_normal_y",
	"max_queries_per_physics_frame",
	"require_physics_frame",
]

var _world: World3D
var _collision_mask := STATIC_WORLD_MASK
var _max_segment_length_m := DEFAULT_MAX_SEGMENT_LENGTH_M
var _min_support_normal_y := DEFAULT_MIN_SUPPORT_NORMAL_Y
var _max_queries_per_physics_frame := DEFAULT_MAX_QUERIES_PER_PHYSICS_FRAME
var _require_physics_frame := true
var _query_count := 0
var _query_frame := -1
var _queries_in_frame := 0

func configure(config: Dictionary) -> Result:
	var config_error := _dictionary_error(config)
	if not config_error.is_empty():
		return make_refusal(config_error)
	_world = config["world"] as World3D
	_collision_mask = int(config["collision_mask"])
	_max_segment_length_m = float(config["max_segment_length_m"])
	_min_support_normal_y = float(config["min_support_normal_y"])
	_max_queries_per_physics_frame = int(config["max_queries_per_physics_frame"])
	_require_physics_frame = bool(config["require_physics_frame"])
	_query_count = 0
	_query_frame = -1
	_queries_in_frame = 0
	return make_no_hit("configured", 0.0, Engine.get_physics_frames(), false)

func query_count() -> int:
	return _query_count

func queries_in_current_frame() -> int:
	return _queries_in_frame if _query_frame == Engine.get_physics_frames() else 0

func sample_segment(
	world_from: Vector3,
	world_to: Vector3,
	motion_hint: Vector3 = Vector3.ZERO
) -> Result:
	var config_error := _config_error()
	if not config_error.is_empty():
		return make_refusal(config_error)
	var physics_frame := Engine.get_physics_frames()
	if not Engine.is_in_physics_frame():
		return make_refusal("outside_physics_frame", 0.0, physics_frame)
	if not finite_vec3(world_from) or not finite_vec3(world_to):
		return make_refusal("non_finite_segment", 0.0, physics_frame)
	if not finite_vec3(motion_hint):
		return make_refusal("non_finite_motion_hint", 0.0, physics_frame)
	var segment := world_to - world_from
	var segment_length_m := segment.length()
	if not is_finite(segment_length_m):
		return make_refusal("non_finite_segment", 0.0, physics_frame)
	if segment_length_m <= MIN_SEGMENT_LENGTH_M:
		return make_refusal("degenerate_segment", segment_length_m, physics_frame)
	if segment_length_m > _max_segment_length_m:
		return make_refusal("segment_too_long", segment_length_m, physics_frame)
	var space_state := _world.direct_space_state
	if space_state == null:
		return make_refusal("missing_direct_space_state", segment_length_m, physics_frame)
	if physics_frame != _query_frame:
		_query_frame = physics_frame
		_queries_in_frame = 0
	if _queries_in_frame >= _max_queries_per_physics_frame:
		return make_refusal("query_budget_exhausted", segment_length_m, physics_frame)
	var query := PhysicsRayQueryParameters3D.create(world_from, world_to, _collision_mask)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.hit_from_inside = false
	_queries_in_frame += 1
	_query_count += 1
	var hit: Dictionary = space_state.intersect_ray(query)
	if hit.is_empty():
		return make_no_hit("no_hit", segment_length_m, physics_frame)
	if not hit.has("position") or not hit.has("normal") or not hit.has("collider_id") or not hit.has("rid") or not hit.has("collider"):
		return make_refusal("invalid_hit_payload", segment_length_m, physics_frame, true)
	var position_variant: Variant = hit["position"]
	var normal_variant: Variant = hit["normal"]
	var collider_id_variant: Variant = hit["collider_id"]
	var collider_rid_variant: Variant = hit["rid"]
	var collider_variant: Variant = hit["collider"]
	if not (position_variant is Vector3) or not (normal_variant is Vector3):
		return make_refusal("invalid_hit_payload", segment_length_m, physics_frame, true)
	if not (collider_id_variant is int) or not (collider_rid_variant is RID):
		return make_refusal("invalid_hit_payload", segment_length_m, physics_frame, true)
	if not (collider_variant is Object) or not is_instance_valid(collider_variant):
		return make_refusal("invalid_hit_collider", segment_length_m, physics_frame, true)
	if not (collider_variant is StaticBody3D):
		return make_no_hit("non_static_collider", segment_length_m, physics_frame)
	if collider_variant is AnimatableBody3D:
		return make_no_hit("animatable_collider", segment_length_m, physics_frame)
	var collider := collider_variant as StaticBody3D
	if int(collider_id_variant) != collider.get_instance_id():
		return make_refusal("collider_id_mismatch", segment_length_m, physics_frame, true)
	if collider_rid_variant != collider.get_rid():
		return make_refusal("collider_rid_mismatch", segment_length_m, physics_frame, true)
	var position := position_variant as Vector3
	var normal := normal_variant as Vector3
	if not finite_vec3(position) or not finite_vec3(normal):
		return make_refusal("non_finite_hit", segment_length_m, physics_frame, true)
	var normal_length := normal.length()
	if not is_finite(normal_length) or normal_length <= MIN_NORMAL_LENGTH:
		return make_refusal("degenerate_hit_normal", segment_length_m, physics_frame, true)
	var normalized_normal := normal / normal_length
	if not finite_vec3(normalized_normal):
		return make_refusal("non_finite_hit", segment_length_m, physics_frame, true)
	if normalized_normal.y <= 0.0 or normalized_normal.y < _min_support_normal_y:
		return make_no_hit("unsupported_normal", segment_length_m, physics_frame)
	return make_hit(
		position,
		normalized_normal,
		collider_id_variant,
		collider_rid_variant,
		segment_length_m,
		physics_frame
	)

func _dictionary_error(config: Dictionary) -> String:
	if config.size() != CONFIG_KEYS.size():
		return "malformed_config"
	for key in CONFIG_KEYS:
		if not config.has(key):
			return "missing_config_key:" + key
	for key in config.keys():
		if not CONFIG_KEYS.has(key):
			return "unknown_config_key:" + str(key)
	if not (config["world"] is World3D):
		return "invalid_world"
	if not (config["collision_mask"] is int) or int(config["collision_mask"]) != STATIC_WORLD_MASK:
		return "collision_mask_must_be_1"
	if not (config["max_segment_length_m"] is float):
		return "invalid_max_segment_length_type"
	if not is_finite(float(config["max_segment_length_m"])):
		return "invalid_max_segment_length"
	if float(config["max_segment_length_m"]) <= MIN_SEGMENT_LENGTH_M:
		return "invalid_max_segment_length"
	if float(config["max_segment_length_m"]) > HARD_MAX_SEGMENT_LENGTH_M:
		return "invalid_max_segment_length"
	if not (config["min_support_normal_y"] is float):
		return "invalid_min_support_normal_type"
	if not is_finite(float(config["min_support_normal_y"])):
		return "invalid_min_support_normal"
	if float(config["min_support_normal_y"]) <= 0.0:
		return "invalid_min_support_normal"
	if float(config["min_support_normal_y"]) > 1.0:
		return "invalid_min_support_normal"
	if not (config["max_queries_per_physics_frame"] is int):
		return "invalid_max_queries_type"
	if int(config["max_queries_per_physics_frame"]) <= 0:
		return "invalid_max_queries"
	if int(config["max_queries_per_physics_frame"]) > HARD_MAX_QUERIES_PER_PHYSICS_FRAME:
		return "invalid_max_queries"
	if not (config["require_physics_frame"] is bool):
		return "invalid_require_physics_frame_type"
	if not bool(config["require_physics_frame"]):
		return "physics_frame_required"
	return ""

func _config_error() -> String:
	if _world == null:
		return "missing_world"
	if _collision_mask != STATIC_WORLD_MASK:
		return "collision_mask_must_be_1"
	if not is_finite(_max_segment_length_m):
		return "invalid_max_segment_length"
	if _max_segment_length_m <= MIN_SEGMENT_LENGTH_M:
		return "invalid_max_segment_length"
	if _max_segment_length_m > HARD_MAX_SEGMENT_LENGTH_M:
		return "invalid_max_segment_length"
	if not is_finite(_min_support_normal_y):
		return "invalid_min_support_normal"
	if _min_support_normal_y <= 0.0 or _min_support_normal_y > 1.0:
		return "invalid_min_support_normal"
	if _max_queries_per_physics_frame <= 0:
		return "invalid_max_queries"
	if _max_queries_per_physics_frame > HARD_MAX_QUERIES_PER_PHYSICS_FRAME:
		return "invalid_max_queries"
	if not _require_physics_frame:
		return "physics_frame_required"
	return ""
