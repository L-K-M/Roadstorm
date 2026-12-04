extends SceneTree

const SamplerScript := preload("res://src/presentation/jolt_cosmetic_surface_sampler.gd")
const BaseScript := preload("res://src/presentation/cosmetic_surface_sampler.gd")

var checks := 0
var failures: Array[String] = []
var case_count := 0
var inject_failure := false

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if String(argument) == "inject-failure=validator":
			inject_failure = true
	_check_timing_refusal()
	_run.call_deferred()

func _check_timing_refusal() -> void:
	case_count += 1
	check(not Engine.is_in_physics_frame(), "timing.initialize_outside_physics_frame")
	var timing_world := World3D.new()
	var sampler := SamplerScript.new()
	var configured := sampler.configure(_config(timing_world))
	check(configured.ok, "timing.configured")
	var result := sampler.sample_segment(Vector3(0.0, 1.0, 0.0), Vector3(0.0, -1.0, 0.0))
	_check_refusal(result, "outside_physics_frame", "timing")
	check(sampler.query_count() == 0, "timing.no_query")

func _run() -> void:
	var version_info := Engine.get_version_info()
	check(
		int(version_info["major"]) == 4
			and int(version_info["minor"]) == 7
			and int(version_info["patch"]) == 2
			and str(version_info["status"]) == "stable"
			and str(version_info["build"]) == "official"
			and str(version_info["hash"]).begins_with("ed1daf0bf"),
		"engine.pinned_version"
	)
	check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics", "engine.jolt_backend")
	check(int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second")) == 60, "engine.fixed_60_hz")
	var world_root := Node3D.new()
	world_root.name = "CosmeticSurfaceSamplerTestWorld"
	root.add_child(world_root)
	var world := world_root.get_world_3d()
	var floor_body := _add_box(world_root, "Floor", Vector3(4.0, 1.0, 4.0), Vector3(0.0, -0.5, 0.0))
	var bank_basis := Basis(Vector3(0.0, 0.0, 1.0), deg_to_rad(30.0))
	var bank_body := _add_box(world_root, "Bank", Vector3(4.0, 1.0, 4.0), Vector3(20.0, 0.0, 0.0), 1, bank_basis)
	var wall_body := _add_box(world_root, "Wall", Vector3(1.0, 3.0, 3.0), Vector3(40.0, 0.0, 0.0))
	var ceiling_body := _add_box(world_root, "Ceiling", Vector3(4.0, 1.0, 4.0), Vector3(60.0, 1.5, 0.0))
	var overpass_lower := _add_box(world_root, "OverpassLower", Vector3(4.0, 1.0, 4.0), Vector3(80.0, -0.5, 0.0))
	var overpass_upper := _add_box(world_root, "OverpassUpper", Vector3(4.0, 1.0, 4.0), Vector3(80.0, 3.5, 0.0))
	var layer_two_racer := _add_character_box(world_root, "LayerTwoRacer", Vector3(4.0, 1.0, 4.0), Vector3(100.0, 0.0, 0.0), 2)
	var layer_one_floor := _add_box(world_root, "LayerOneFloor", Vector3(4.0, 1.0, 4.0), Vector3(100.0, -1.5, 0.0))
	var layer_one_character := _add_character_box(world_root, "LayerOneCharacter", Vector3(4.0, 1.0, 4.0), Vector3(160.0, -0.5, 0.0), 1)
	var layer_one_animatable := _add_animatable_box(world_root, "LayerOneAnimatable", Vector3(4.0, 1.0, 4.0), Vector3(180.0, -0.5, 0.0), 1)
	var area_with_floor := _add_area(world_root, "AreaWithFloor", Vector3(2.0, 1.0, 2.0), Vector3(120.0, 0.0, 0.0))
	var area_floor := _add_box(world_root, "AreaFloor", Vector3(4.0, 1.0, 4.0), Vector3(120.0, -1.5, 0.0))
	var area_only := _add_area(world_root, "AreaOnly", Vector3(2.0, 1.0, 2.0), Vector3(140.0, 0.0, 0.0))
	var bodies := [floor_body, bank_body, wall_body, ceiling_body, overpass_lower, overpass_upper, layer_two_racer, layer_one_floor, layer_one_character, layer_one_animatable, area_floor]
	var sampler := SamplerScript.new()
	var configured := sampler.configure(_config(world))
	check(configured.ok, "setup.configured")
	await physics_frame
	await physics_frame
	check(Engine.is_in_physics_frame(), "setup.inside_physics_frame")
	var body_snapshot := _snapshot_bodies(bodies)
	var node_count := _count_nodes(world_root)

	case_count += 1
	var floor_result := sampler.sample_segment(Vector3(0.0, 1.0, 0.0), Vector3(0.0, -1.0, 0.0))
	_check_hit(floor_result, "floor")
	check(absf(floor_result.position.y) < 0.001, "floor.position_y")
	check(floor_result.normal.dot(Vector3.UP) > 0.999, "floor.normal_up")
	check(floor_result.collider_id == floor_body.get_instance_id(), "floor.collider_id")

	case_count += 1
	var expected_bank_normal := (bank_basis * Vector3.UP).normalized()
	var bank_result := sampler.sample_segment(
		bank_body.global_position + expected_bank_normal,
		bank_body.global_position - expected_bank_normal * 0.5
	)
	_check_hit(bank_result, "bank")
	check(bank_result.normal.dot(expected_bank_normal) > 0.999, "bank.normal")
	check(bank_result.position.distance_to(bank_body.global_position + expected_bank_normal * 0.5) < 0.02, "bank.position")

	case_count += 1
	var wall_result := sampler.sample_segment(Vector3(39.0, 0.0, 0.0), Vector3(41.0, 0.0, 0.0))
	_check_no_hit(wall_result, "unsupported_normal", "wall")

	case_count += 1
	var ceiling_result := sampler.sample_segment(Vector3(60.0, 0.0, 0.0), Vector3(60.0, 2.0, 0.0))
	_check_no_hit(ceiling_result, "unsupported_normal", "ceiling")

	case_count += 1
	var overpass_low_result := sampler.sample_segment(Vector3(80.0, 0.5, 0.0), Vector3(80.0, -0.5, 0.0))
	_check_hit(overpass_low_result, "overpass.lower")
	check(absf(overpass_low_result.position.y) < 0.001, "overpass.no_upper_snap")
	check(overpass_low_result.collider_id == overpass_lower.get_instance_id(), "overpass.lower_collider")
	var overpass_upper_result := sampler.sample_segment(Vector3(80.0, 2.5, 0.0), Vector3(80.0, 3.5, 0.0))
	_check_no_hit(overpass_upper_result, "unsupported_normal", "overpass.upper_underside")

	case_count += 1
	var raw_layer_two_query := PhysicsRayQueryParameters3D.create(Vector3(100.0, 0.75, 0.0), Vector3(100.0, -1.25, 0.0), 2)
	raw_layer_two_query.collide_with_areas = false
	var raw_layer_two_hit := world.direct_space_state.intersect_ray(raw_layer_two_query)
	check(not raw_layer_two_hit.is_empty(), "layer.raw_racer_witness")
	check(int(raw_layer_two_hit.get("collider_id", 0)) == layer_two_racer.get_instance_id(), "layer.raw_racer_identity")
	check((raw_layer_two_hit.get("normal", Vector3.ZERO) as Vector3).y > 0.9, "layer.raw_racer_upward_normal")
	var layer_result := sampler.sample_segment(Vector3(100.0, 0.75, 0.0), Vector3(100.0, -1.25, 0.0))
	_check_hit(layer_result, "layer")
	check(absf(layer_result.position.y + 1.0) < 0.001, "layer.static_floor_selected")
	check(layer_result.collider_id == layer_one_floor.get_instance_id(), "layer.layer_two_ignored")

	case_count += 1
	var raw_non_static_query := PhysicsRayQueryParameters3D.create(Vector3(160.0, 1.0, 0.0), Vector3(160.0, -1.0, 0.0), 1)
	raw_non_static_query.collide_with_areas = false
	var raw_non_static_hit := world.direct_space_state.intersect_ray(raw_non_static_query)
	check(not raw_non_static_hit.is_empty(), "non_static.raw_jolt_witness")
	check(int(raw_non_static_hit.get("collider_id", 0)) == layer_one_character.get_instance_id(), "non_static.raw_identity")
	check((raw_non_static_hit.get("normal", Vector3.ZERO) as Vector3).y > 0.9, "non_static.raw_upward_normal")
	var before_non_static_count := sampler.query_count()
	var non_static_result := sampler.sample_segment(Vector3(160.0, 1.0, 0.0), Vector3(160.0, -1.0, 0.0))
	_check_no_hit(non_static_result, "non_static_collider", "non_static")
	check(sampler.query_count() == before_non_static_count + 1, "non_static.one_query")
	check(non_static_result.collider_id == 0, "non_static.no_static_identity")

	case_count += 1
	check(layer_one_animatable is StaticBody3D, "animatable.inherits_static_body")
	check(str(layer_one_animatable.get_class()) == "AnimatableBody3D", "animatable.exact_class")
	var raw_animatable_query := PhysicsRayQueryParameters3D.create(Vector3(180.0, 1.0, 0.0), Vector3(180.0, -1.0, 0.0), 1)
	raw_animatable_query.collide_with_areas = false
	var raw_animatable_hit := world.direct_space_state.intersect_ray(raw_animatable_query)
	check(not raw_animatable_hit.is_empty(), "animatable.raw_jolt_witness")
	check(int(raw_animatable_hit.get("collider_id", 0)) == layer_one_animatable.get_instance_id(), "animatable.raw_identity")
	check((raw_animatable_hit.get("normal", Vector3.ZERO) as Vector3).y > 0.9, "animatable.raw_upward_normal")
	var before_animatable_count := sampler.query_count()
	var animatable_result := sampler.sample_segment(Vector3(180.0, 1.0, 0.0), Vector3(180.0, -1.0, 0.0))
	_check_no_hit(animatable_result, "animatable_collider", "animatable")
	check(sampler.query_count() == before_animatable_count + 1, "animatable.one_query")
	check(animatable_result.collider_id == 0, "animatable.no_static_identity")

	case_count += 1
	var area_result := sampler.sample_segment(Vector3(120.0, 0.75, 0.0), Vector3(120.0, -1.25, 0.0))
	_check_hit(area_result, "area.with_static_floor")
	check(absf(area_result.position.y + 1.0) < 0.001, "area.ignored")
	check(area_result.collider_id == area_floor.get_instance_id(), "area.static_floor_selected")
	var area_only_result := sampler.sample_segment(Vector3(140.0, 1.0, 0.0), Vector3(140.0, -1.0, 0.0))
	_check_no_hit(area_only_result, "no_hit", "area.only")

	case_count += 1
	_check_invalid_settings(sampler, world, floor_body)

	case_count += 1
	_check_invalid_segments(sampler)

	case_count += 1
	_check_query_budget(sampler, floor_body, world)

	case_count += 1
	await physics_frame
	seed(24680)
	var expected_rng := randi()
	seed(24680)
	var rng_result := sampler.sample_segment(Vector3(0.0, 0.5, 0.0), Vector3(0.0, -0.5, 0.0))
	var actual_rng := randi()
	_check_hit(rng_result, "mutation.rng_query")
	check(expected_rng == actual_rng, "mutation.global_rng_unchanged")
	check(_snapshot_bodies(bodies) == body_snapshot, "mutation.body_transforms_layers_masks_unchanged")
	check(_count_nodes(world_root) == node_count, "mutation.no_nodes_added")
	check(is_instance_valid(area_with_floor) and is_instance_valid(area_only), "mutation.areas_unchanged")

	if inject_failure:
		check(false, "intentional.validator_failure_control")
	var source_hashes := {
		"src/presentation/cosmetic_surface_sampler.gd": FileAccess.get_sha256("res://src/presentation/cosmetic_surface_sampler.gd"),
		"src/presentation/jolt_cosmetic_surface_sampler.gd": FileAccess.get_sha256("res://src/presentation/jolt_cosmetic_surface_sampler.gd"),
		"tests/presentation/test_cosmetic_surface_sampler.gd": FileAccess.get_sha256("res://tests/presentation/test_cosmetic_surface_sampler.gd"),
	}
	var summary := {
		"schema": "roadstorm.cosmetic_surface_sampler.summary.v1",
		"engine": str(version_info["string"]) + " " + str(version_info["hash"]),
		"backend": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"physics_ticks_per_second": int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second")),
		"cases": case_count,
		"checks": checks,
		"checks_failed": failures.size(),
		"pass": failures.is_empty(),
		"query_count": sampler.query_count(),
		"sources_sha256": source_hashes,
		"ray_only": true,
		"static_body_nodes_only": true,
		"animatable_bodies_supported": false,
		"physics_server_only_bodies_supported": false,
		"race_controller_integrated": false,
		"release_readiness": false,
		"performance_validated": false,
		"cross_platform_determinism": false,
	}
	print("COSMETIC_SURFACE_SUMMARY ", JSON.stringify(summary))
	print("COSMETIC_SURFACE_FAILURES ", JSON.stringify(failures))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	world_root.free()
	quit(0 if failures.is_empty() else 1)

func _check_invalid_settings(sampler: JoltCosmeticSurfaceSampler, world: World3D, floor_body: StaticBody3D) -> void:
	check(sampler.configure(_config(world, 1.0)).ok, "settings.atomic_valid_base")
	var bad_mask := _config(world, 8.0)
	bad_mask["collision_mask"] = 2
	var bad_mask_result := sampler.configure(bad_mask)
	_check_refusal(bad_mask_result, "collision_mask_must_be_1", "settings.mask")
	var before_count := sampler.query_count()
	var still_long := sampler.sample_segment(Vector3(0.0, 0.75, 0.0), Vector3(0.0, -0.75, 0.0))
	_check_refusal(still_long, "segment_too_long", "settings.atomic_old_limit")
	check(sampler.query_count() == before_count, "settings.atomic_no_query")
	var short_result := sampler.sample_segment(Vector3(0.0, 0.5, 0.0), Vector3(0.0, -0.5, 0.0))
	_check_hit(short_result, "settings.atomic_old_world_and_mask")
	check(short_result.collider_id == floor_body.get_instance_id(), "settings.atomic_static_mask_retained")
	var malformed: Array[Dictionary] = []
	var missing := _config(world)
	missing.erase("world")
	malformed.append(missing)
	var unknown := _config(world)
	unknown["extra"] = 1
	malformed.append(unknown)
	var wrong_world := _config(world)
	wrong_world["world"] = Vector3.ZERO
	malformed.append(wrong_world)
	var float_mask := _config(world)
	float_mask["collision_mask"] = 1.0
	malformed.append(float_mask)
	var string_length := _config(world)
	string_length["max_segment_length_m"] = "2.0"
	malformed.append(string_length)
	var infinite_length := _config(world)
	infinite_length["max_segment_length_m"] = INF
	malformed.append(infinite_length)
	var zero_length := _config(world)
	zero_length["max_segment_length_m"] = 0.0
	malformed.append(zero_length)
	var excessive_length := _config(world)
	excessive_length["max_segment_length_m"] = 9.0
	malformed.append(excessive_length)
	var zero_normal := _config(world)
	zero_normal["min_support_normal_y"] = 0.0
	malformed.append(zero_normal)
	var excessive_normal := _config(world)
	excessive_normal["min_support_normal_y"] = 1.1
	malformed.append(excessive_normal)
	var nan_normal := _config(world)
	nan_normal["min_support_normal_y"] = float("nan")
	malformed.append(nan_normal)
	var zero_queries := _config(world)
	zero_queries["max_queries_per_physics_frame"] = 0
	malformed.append(zero_queries)
	var excessive_queries := _config(world)
	excessive_queries["max_queries_per_physics_frame"] = 65
	malformed.append(excessive_queries)
	var float_queries := _config(world)
	float_queries["max_queries_per_physics_frame"] = 1.5
	malformed.append(float_queries)
	var disabled_timing := _config(world)
	disabled_timing["require_physics_frame"] = false
	malformed.append(disabled_timing)
	for index in malformed.size():
		var result := sampler.configure(malformed[index])
		check(result.refused, "settings.malformed_%d_refused" % index)
	check(sampler.configure(_config(world)).ok, "settings.restored")

func _check_invalid_segments(sampler: JoltCosmeticSurfaceSampler) -> void:
	var before_count := sampler.query_count()
	var non_finite_from := sampler.sample_segment(Vector3(INF, 1.0, 0.0), Vector3(0.0, -1.0, 0.0))
	_check_refusal(non_finite_from, "non_finite_segment", "segment.non_finite_from")
	var non_finite_to := sampler.sample_segment(Vector3(0.0, 1.0, 0.0), Vector3(0.0, NAN, 0.0))
	_check_refusal(non_finite_to, "non_finite_segment", "segment.non_finite_to")
	var non_finite_hint := sampler.sample_segment(Vector3(0.0, 1.0, 0.0), Vector3(0.0, -1.0, 0.0), Vector3(INF, 0.0, 0.0))
	_check_refusal(non_finite_hint, "non_finite_motion_hint", "segment.non_finite_hint")
	var degenerate := sampler.sample_segment(Vector3.ZERO, Vector3.ZERO)
	_check_refusal(degenerate, "degenerate_segment", "segment.degenerate")
	var too_long := sampler.sample_segment(Vector3(0.0, 1.1, 0.0), Vector3(0.0, -1.1, 0.0))
	_check_refusal(too_long, "segment_too_long", "segment.too_long")
	check(sampler.query_count() == before_count, "segment.invalid_no_query")

func _check_query_budget(sampler: JoltCosmeticSurfaceSampler, floor_body: StaticBody3D, world: World3D) -> void:
	check(sampler.configure(_config(world, 2.0, 0.35, 1)).ok, "budget.configured")
	var before_count := sampler.query_count()
	var first := sampler.sample_segment(Vector3(0.0, 0.5, 0.0), Vector3(0.0, -0.5, 0.0))
	_check_hit(first, "budget.first")
	check(first.collider_id == floor_body.get_instance_id(), "budget.first_collider")
	check(sampler.query_count() == before_count + 1, "budget.first_count")
	var second := sampler.sample_segment(Vector3(0.0, 0.5, 0.0), Vector3(0.0, -0.5, 0.0))
	_check_refusal(second, "query_budget_exhausted", "budget.second")
	check(sampler.query_count() == before_count + 1, "budget.refusal_no_query")
	await physics_frame
	var third := sampler.sample_segment(Vector3(0.0, 0.5, 0.0), Vector3(0.0, -0.5, 0.0))
	_check_hit(third, "budget.next_frame")
	check(sampler.query_count() == before_count + 2, "budget.next_frame_count")
	check(sampler.queries_in_current_frame() == 1, "budget.current_frame_count")
	check(sampler.configure(_config(world)).ok, "budget.restored")

func _config(
	world: World3D,
	max_segment_length_m := 2.0,
	min_support_normal_y := 0.35,
	max_queries_per_physics_frame := 24,
	collision_mask := 1,
	require_physics_frame := true
) -> Dictionary:
	return {
		"world": world,
		"collision_mask": collision_mask,
		"max_segment_length_m": max_segment_length_m,
		"min_support_normal_y": min_support_normal_y,
		"max_queries_per_physics_frame": max_queries_per_physics_frame,
		"require_physics_frame": require_physics_frame,
	}

func _add_box(
	parent: Node3D,
	body_name: String,
	size: Vector3,
	position: Vector3,
	layer := 1,
	body_basis := Basis()
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = layer
	body.collision_mask = 1
	body.position = position
	body.basis = body_basis
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	parent.add_child(body)
	return body

func _add_character_box(
	parent: Node3D,
	body_name: String,
	size: Vector3,
	position: Vector3,
	layer := 1
) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = body_name
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = position
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	parent.add_child(body)
	return body

func _add_animatable_box(
	parent: Node3D,
	body_name: String,
	size: Vector3,
	position: Vector3,
	layer := 1
) -> AnimatableBody3D:
	var body := AnimatableBody3D.new()
	body.name = body_name
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = position
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	parent.add_child(body)
	return body

func _add_area(parent: Node3D, area_name: String, size: Vector3, position: Vector3) -> Area3D:
	var area := Area3D.new()
	area.name = area_name
	area.collision_layer = 1
	area.collision_mask = 1
	area.position = position
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	area.add_child(collision)
	parent.add_child(area)
	return area

func _snapshot_bodies(bodies: Array) -> Array:
	var snapshot := []
	for body in bodies:
		snapshot.append([
			body.get_instance_id(),
			body.global_transform,
			body.collision_layer,
			body.collision_mask,
		])
	return snapshot

func _count_nodes(node: Node) -> int:
	var count := 1
	for child in node.get_children():
		count += _count_nodes(child)
	return count

func _check_hit(result, label: String) -> void:
	check(result.ok and result.hit and not result.refused, label + ".hit")
	check(result.query_performed, label + ".query_performed")
	check(BaseScript.finite_vec3(result.position), label + ".finite_position")
	check(BaseScript.finite_vec3(result.normal), label + ".finite_normal")
	check(result.normal.y > 0.0, label + ".positive_normal")

func _check_no_hit(result, reason: String, label: String) -> void:
	check(result.ok and not result.hit and not result.refused, label + ".no_hit")
	check(result.reason == reason, label + ".reason")
	check(result.query_performed, label + ".query_performed")

func _check_refusal(result, reason: String, label: String) -> void:
	check(not result.ok and result.refused and not result.hit, label + ".refused")
	check(result.reason == reason, label + ".reason")
	check(not result.query_performed, label + ".no_query")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
