extends SceneTree
## Headless contract validator for the J47 local presentation host.

const PresentationScript := preload("res://src/presentation/local_race_presentation.gd")
const LayoutScript := preload("res://src/presentation/viewport_layout.gd")
const RoadSourceScript := preload("res://src/course/road_source.gd")
const RoadSamplerScript := preload("res://src/course/road_arc_sampler.gd")
const RoadFramesScript := preload("res://src/course/road_transport_frame.gd")
const CourseProgressScript := preload("res://src/course/course_progress.gd")
const UI_FONT: FontFile = preload("res://assets/fonts/roadstorm_ui.ttf")

const WINDOW_SIZE := Vector2(1920.0, 1080.0)
const RIVIERA_PATH := "res://content/courses/riviera_run.json"
const CAMERA_MODES: Array[String] = [
	PlayerRoster.CAMERA_CHASE,
	PlayerRoster.CAMERA_NEAR_CHASE,
	PlayerRoster.CAMERA_HOOD,
	PlayerRoster.CAMERA_CHASE,
]
const FOVS: Array[float] = [60.0, 70.0, 80.0, 90.0]
const HUD_SCALES: Array[float] = [1.0, 1.25, 1.5, 1.0]
const CAMERA_SCALES: Array[float] = [0.75, 1.0, 1.25, 1.5]
const RECT_EPSILON := 0.01

var _main := Recorder.new()
var _injected := Recorder.new()
var _expect_failure := false
var _summary_path := ""


class Recorder extends RefCounted:
	var total := 0
	var failures: Array[String] = []
	var group := ""

	func check(p_ok: bool, p_id: String, p_detail: String = "") -> bool:
		total += 1
		if p_ok:
			return true
		var line := "%s.%s: %s" % [group, p_id, p_detail]
		failures.append(line)
		print("CHECK_FAIL ", line)
		return false


class HeadlessRaceWorld extends RaceWorld:
	## The lab needs RaceWorld's typed world/progress binding surface without
	## starting its interactive scene or simulation.
	func _ready() -> void:
		pass


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument == "--expect-failure":
			_expect_failure = true
		elif argument.begins_with("--summary-out="):
			_summary_path = argument.trim_prefix("--summary-out=")
	call_deferred("_run")


func _run() -> void:
	_configure_root()
	var loaded := _load_riviera_progress()
	_main.group = "fixture"
	_main.check(bool(loaded.get("ok", false)), "riviera_progress", str(loaded.get("error", "")))
	if not bool(loaded.get("ok", false)):
		_finish()
		return
	var progress: CourseProgress.Progress = loaded["progress"]
	var race_world := HeadlessRaceWorld.new()
	race_world.name = "HeadlessRaceWorld"
	race_world.progress = progress
	root.add_child(race_world)
	var host := PresentationScript.new() as LocalRacePresentation
	host.name = "LocalRacePresentation"
	race_world.add_child(host)
	var targets: Array[Node3D] = []
	for index in 4:
		var target := Node3D.new()
		target.name = "SeatTarget%d" % index
		target.position = Vector3(20.0 + float(index) * 30.0, 2.0, -40.0 - float(index) * 25.0)
		target.rotation.y = float(index) * 0.2
		race_world.add_child(target)
		targets.append(target)

	var cases: Array[Dictionary] = [
		{"id": "one_sparse", "slots": [2]},
		{"id": "two_sparse", "slots": [1, 3]},
		{"id": "three_sparse", "slots": [0, 2, 3]},
		{"id": "four_full", "slots": [0, 1, 2, 3]},
	]
	var last_config: LocalRaceConfig = null
	for test_case in cases:
		var case_id := String(test_case["id"])
		_main.group = case_id
		var config_result := _config_for_slots(test_case["slots"])
		_main.check(config_result["ok"], "config_valid", str(config_result.get("error", "")))
		if not config_result["ok"]:
			continue
		var config: LocalRaceConfig = config_result["config"]
		last_config = config
		var scales := _camera_scales_for(config)
		_main.check(host.configure(config, WINDOW_SIZE, scales), "configure", host.get_last_error())
		await process_frame
		_check_geometry(host, config, WINDOW_SIZE)
		_main.check(host.bind_race_world(race_world), "bind_race_world", host.get_last_error())
		_check_shared_world(host, race_world)
		_check_seat_bindings(host, config, targets)
		_check_hud_ownership(host, config)
		if config.players.size() == 3:
			_check_spare_minimap(host, progress)
		else:
			_main.check(host.get_spare_minimap() == null, "no_sparse_map_without_three_seats")
		_check_course_retention(host, progress)

	_main.group = "resize"
	if last_config != null:
		_test_resize_and_invalid_inputs(host, last_config, race_world, targets)

	_main.group = "portrait_two"
	var portrait_result := _config_for_slots([1, 3])
	if portrait_result["ok"]:
		var portrait_config: LocalRaceConfig = portrait_result["config"]
		_main.check(host.configure(portrait_config, WINDOW_SIZE, _camera_scales_for(portrait_config)), "portrait_configure", host.get_last_error())
		await process_frame
		_main.check(host.resize(Vector2(720.0, 1280.0)), "portrait_resize", host.get_last_error())
		_check_geometry(host, portrait_config, Vector2(720.0, 1280.0))
		var expected_top := Rect2(0.0, 0.0, 720.0, 640.0)
		var expected_bottom := Rect2(0.0, 640.0, 720.0, 640.0)
		_main.check(_rect_equal(host.rig.plan.viewports[0], expected_top), "portrait_top_rect")
		_main.check(_rect_equal(host.rig.plan.viewports[1], expected_bottom), "portrait_bottom_rect")

	if _expect_failure:
		_injected.group = "injected"
		_negative_geometry_proof(host)
		_negative_world_proof(host)
	_finish()


func _configure_root() -> void:
	root.size = Vector2i(1920, 1080)
	root.content_scale_size = Vector2i(1920, 1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_factor = 1.0


func _check_geometry(p_host: LocalRacePresentation, p_config: LocalRaceConfig, p_window_size: Vector2) -> void:
	var max_hud := PlayerRoster.MIN_HUD_SCALE
	for player: Variant in p_config.players:
		max_hud = maxf(max_hud, float(player["settings"]["hud_scale"]))
	var expected := LayoutScript.new().layout(p_window_size, p_config.players.size(), max_hud)
	_main.check(expected.is_ok(), "layout_oracle_valid")
	_main.check(p_host.rig != null and p_host.rig.plan != null, "rig_plan_exists")
	if p_host.rig == null or p_host.rig.plan == null:
		return
	_main.check(p_host.rig.plan.snapshot() == expected.snapshot(), "plan_matches_independent_oracle")
	_main.check(p_host.rig.viewports.size() == p_config.players.size(), "viewport_count")
	_main.check(p_host.rig.panels.size() == p_config.players.size(), "panel_count")
	_main.check(p_host.rig.camera_rigs.size() == p_config.players.size(), "camera_count")
	_main.check(_geometry_matches(p_host), "live_panel_rects_match_plan")
	var sorted_slots: Array[int] = []
	for player: Variant in p_config.players:
		sorted_slots.append(int(player["slot"]))
	sorted_slots.sort()
	_main.check(p_host.snapshot()["slots"] == sorted_slots, "sparse_slots_sorted")
	for index in p_host.rig.viewports.size():
		var viewport := p_host.rig.viewports[index]
		var rect: Rect2 = expected.viewports[index]
		_main.check(viewport.size == Vector2i(rect.size), "viewport_size_%d" % index)
		_main.check(_rect_equal(p_host.rig.panels[index].get_rect(), rect), "panel_rect_%d" % index)


func _check_shared_world(p_host: LocalRacePresentation, p_race_world: RaceWorld) -> void:
	var snap := p_host.snapshot()
	var expected_id := p_race_world.get_world_3d().get_instance_id()
	_main.check(bool(snap["one_shared_world"]), "one_shared_world_flag")
	_main.check(snap["world_ids"].size() == 1, "one_unique_world_id")
	_main.check(int(snap["world_ids"][0]) == expected_id, "world_is_race_world_world")
	for viewport in p_host.rig.viewports:
		_main.check(viewport.world_3d == p_race_world.get_world_3d(), "viewport_uses_race_world_world")


func _check_seat_bindings(p_host: LocalRacePresentation, p_config: LocalRaceConfig, p_targets: Array[Node3D]) -> void:
	var players: Array = p_config.players.duplicate(true)
	players.sort_custom(func(first: Dictionary, second: Dictionary) -> bool: return int(first["slot"]) < int(second["slot"]))
	var camera_positions: Array[Vector3] = []
	for index in players.size():
		var player: Dictionary = players[index]
		var slot := int(player["slot"])
		var settings: Dictionary = player["settings"]
		var target := p_targets[index]
		_main.check(p_host.set_seat_target(slot, target), "target_set_%d" % slot, p_host.get_last_error())
		var camera_rig := p_host.rig.camera_rigs[index]
		_main.check(camera_rig.get_target_node() == target, "target_identity_%d" % slot)
		var expected_mode: int = _mode_for_name(String(settings["camera_mode"]))
		_main.check(int(camera_rig.get_mode()) == expected_mode, "camera_mode_%d" % slot)
		_main.check(is_equal_approx(camera_rig.get_fov_preference(camera_rig.get_mode()), float(settings["fov_deg"])), "camera_fov_%d" % slot)
		_main.check(is_equal_approx(camera_rig.get_camera().fov, float(settings["fov_deg"])), "camera_fov_applied_%d" % slot)
		var expected_camera_scale := CAMERA_SCALES[index]
		_main.check(is_equal_approx(p_host.rig.viewports[index].scaling_3d_scale, expected_camera_scale), "camera_scale_%d" % slot)
		camera_positions.append(camera_rig.get_camera().global_position)
	_main.check(p_host.snap(), "snap_all")
	for first in range(camera_positions.size()):
		for second in range(first + 1, camera_positions.size()):
			_main.check(camera_positions[first].distance_to(camera_positions[second]) > 1.0, "independent_camera_positions_%d_%d" % [first, second])
	var first_target := p_targets[0] as Node3D
	var old_position := first_target.position
	first_target.position += Vector3(3.0, 0.0, -2.0)
	_main.check(p_host.update(0.0), "update_cameras")
	var moved_camera := p_host.rig.camera_rigs[0].get_camera().global_position
	_main.check(not moved_camera.is_equal_approx(camera_positions[0]), "update_moves_bound_camera")
	first_target.position = old_position
	_main.check(p_host.snap(), "snap_after_update")


func _check_hud_ownership(p_host: LocalRacePresentation, p_config: LocalRaceConfig) -> void:
	var players: Array = p_config.players.duplicate(true)
	players.sort_custom(func(first: Dictionary, second: Dictionary) -> bool: return int(first["slot"]) < int(second["slot"]))
	var hud_ids: Array[int] = []
	for index in players.size():
		var player: Dictionary = players[index]
		var slot := int(player["slot"])
		var hud := p_host.get_hud_for_slot(slot)
		_main.check(hud != null, "hud_exists_%d" % slot)
		if hud == null:
			continue
		hud_ids.append(hud.get_instance_id())
		_main.check(hud.get_viewport() == p_host.rig.viewports[index], "hud_owned_by_panel_viewport_%d" % slot)
		var speed_label := hud.get_node("Contents/SpeedLabel") as Label
		_main.check(speed_label.get_theme_font("font") == UI_FONT, "hud_uses_existing_font_%d" % slot)
		var expected_hud_scale := HUD_SCALES[index]
		_main.check(is_equal_approx(hud.get_hud_scale(), expected_hud_scale), "hud_scale_%d" % slot)
		var state := CarState.new()
		state.velocity_m_s = Vector2(0.0, 10.0 + float(index) * 5.0)
		state.gear_index = index + 1
		var cue := SpeedHud.DriftCue.new(SpeedHud.DriftPhase.SUSTAINED, index % 2 == 0, 20.0 + float(index))
		_main.check(p_host.update_seat(slot, state, cue, SpeedHud.SpeedUnit.KM_H), "hud_update_%d" % slot)
		_main.check(speed_label.text == str(int(round(state.speed_m_s() * SpeedHud.KMH_PER_M_S))), "hud_speed_value_%d" % slot)
		var gear_label := hud.get_node("Contents/GearLabel") as Label
		_main.check(gear_label.text == str(state.gear_index), "hud_gear_value_%d" % slot)
		var before := speed_label.text
		var bad_cue := SpeedHud.DriftCue.new(SpeedHud.DriftPhase.GRIP, false, INF)
		_main.check(not p_host.update_seat(slot, state, bad_cue, SpeedHud.SpeedUnit.KM_H), "hud_invalid_cue_refused_%d" % slot)
		_main.check(speed_label.text == before, "hud_invalid_cue_atomic_%d" % slot)
	for first in hud_ids.size():
		for second in range(first + 1, hud_ids.size()):
			_main.check(hud_ids[first] != hud_ids[second], "distinct_hud_instances_%d_%d" % [first, second])
	_main.check(not p_host.update_seat(99, CarState.new(), SpeedHud.DriftCue.new(), SpeedHud.SpeedUnit.KM_H), "unknown_hud_slot_refused")


func _check_spare_minimap(p_host: LocalRacePresentation, p_progress: CourseProgress.Progress) -> void:
	var minimap := p_host.get_spare_minimap()
	_main.check(minimap != null, "spare_minimap_exists")
	_main.check(p_host.rig.viewports.size() == 3, "three_seats_have_no_fourth_viewport")
	if minimap == null:
		return
	_main.check(minimap.get_viewport() == root, "spare_minimap_uses_main_viewport")
	_main.check(minimap.get_theme_font("font") == UI_FONT, "spare_minimap_uses_existing_font")
	_main.check(minimap.has_course(), "spare_minimap_has_course")
	_main.check(int(minimap.snapshot()["sample_count"]) == p_progress.progress_sample_count, "spare_minimap_sample_count")
	var spare: Rect2 = p_host.rig.plan.spare
	var map_scale := minimap.get_hud_scale()
	var margin := Vector2(16.0, 16.0) * map_scale
	var expected := Rect2(spare.position + margin, spare.size - margin * 2.0)
	_main.check(_rect_equal(minimap.get_global_rect(), expected), "spare_minimap_stable_rect")
	_main.check(spare.encloses(minimap.get_global_rect()), "spare_minimap_inside_spare_quadrant")
	for viewport in p_host.rig.viewports:
		_main.check(not viewport.is_ancestor_of(minimap), "spare_minimap_not_in_rendered_viewport")


func _check_course_retention(p_host: LocalRacePresentation, p_progress: CourseProgress.Progress) -> void:
	var before := p_host.snapshot()
	_main.check(not p_host.set_course([]), "invalid_course_refused")
	var after := p_host.snapshot()
	_main.check(after["plan"] == before["plan"], "invalid_course_retains_plan")
	if p_host.get_spare_minimap() != null:
		_main.check(p_host.get_spare_minimap().has_course(), "invalid_course_retains_map_course")
		_main.check(int(p_host.get_spare_minimap().snapshot()["sample_count"]) == p_progress.progress_sample_count, "invalid_course_retains_map_samples")


func _test_resize_and_invalid_inputs(p_host: LocalRacePresentation, p_config: LocalRaceConfig, p_race_world: RaceWorld, p_targets: Array[Node3D]) -> void:
	var viewports_before := p_host.rig.viewports.duplicate()
	var panels_before := p_host.rig.panels.duplicate()
	var cameras_before := p_host.rig.camera_rigs.duplicate()
	var huds_before: Array[SpeedHud] = []
	for player: Variant in p_config.players:
		huds_before.append(p_host.get_hud_for_slot(int(player["slot"])))
	var plan_before := p_host.rig.plan.snapshot()
	for bad_size in [Vector2(100.0, 100.0), Vector2.ZERO, Vector2(INF, 1080.0)]:
		_main.check(not p_host.resize(bad_size), "invalid_resize_refused_%s" % bad_size)
		_main.check(p_host.rig.plan.snapshot() == plan_before, "invalid_resize_retains_plan_%s" % bad_size)
		_check_same_instances(p_host, viewports_before, panels_before, cameras_before, huds_before)

	_main.check(p_host.resize(Vector2(1280.0, 720.0)), "valid_resize", p_host.get_last_error())
	_check_same_instances(p_host, viewports_before, panels_before, cameras_before, huds_before)
	_check_geometry(p_host, p_config, Vector2(1280.0, 720.0))

	var rig_before := p_host.rig
	var configured_plan := p_host.rig.plan.snapshot()
	var bad_result := _config_for_slots([0, 1, 2, 3])
	var bad_config: LocalRaceConfig = bad_result["config"]
	var bad_player: Dictionary = bad_config.players[1]
	bad_player["slot"] = 0
	bad_config.players[1] = bad_player
	_main.check(not p_host.configure(bad_config, WINDOW_SIZE), "invalid_config_refused")
	_main.check(p_host.rig == rig_before and p_host.rig.plan.snapshot() == configured_plan, "invalid_config_retains_rig_and_plan")
	var valid_result := _config_for_slots([0, 1, 2, 3])
	var valid_config: LocalRaceConfig = valid_result["config"]
	_main.check(not p_host.configure(valid_config, WINDOW_SIZE, {99: 1.0}), "unknown_camera_scale_slot_refused")
	_main.check(not p_host.configure(valid_config, WINDOW_SIZE, {0: NAN}), "nonfinite_camera_scale_refused")
	_main.check(p_host.rig == rig_before and p_host.rig.plan.snapshot() == configured_plan, "invalid_configure_scales_retain_plan")

	var slot := 0
	var target_before := p_host.rig.camera_rigs[0].get_target_node()
	var bad_target := Node3D.new()
	bad_target.scale = Vector3.ZERO
	p_race_world.add_child(bad_target)
	_main.check(not p_host.set_seat_target(slot, bad_target), "singular_target_refused")
	_main.check(p_host.rig.camera_rigs[0].get_target_node() == target_before, "invalid_target_retains_binding")
	bad_target.queue_free()
	_main.check(not p_host.set_seat_target(99, p_targets[0]), "unknown_target_slot_refused")
	_main.check(not p_host.set_seat_fov(slot, 101.0), "out_of_range_fov_refused")
	_main.check(is_equal_approx(p_host.rig.camera_rigs[0].get_camera().fov, FOVS[0]), "invalid_fov_retains_value")
	_main.check(not p_host.set_seat_hud_scale(slot, 1.6), "out_of_range_hud_scale_refused")
	_main.check(is_equal_approx(p_host.get_hud_for_slot(slot).get_hud_scale(), HUD_SCALES[0]), "invalid_hud_scale_retains_value")
	_main.check(not p_host.set_seat_camera_scale(slot, 0.0), "nonpositive_camera_scale_refused")
	_main.check(is_equal_approx(p_host.rig.viewports[0].scaling_3d_scale, CAMERA_SCALES[0]), "invalid_camera_scale_retains_value")
	_main.check(not p_host.update(INF), "nonfinite_update_delta_refused")
	_main.check(p_host.set_seat_camera_mode(slot, CameraRig.Mode.HOOD), "runtime_camera_mode_set")
	_main.check(p_host.rig.camera_rigs[0].get_mode() == CameraRig.Mode.HOOD, "runtime_camera_mode_applied")
	_main.check(p_host.set_seat_fov(slot, 77.0), "runtime_fov_set")
	_main.check(is_equal_approx(p_host.rig.camera_rigs[0].get_camera().fov, 77.0), "runtime_fov_applied")
	_main.check(p_host.set_seat_camera_scale(slot, 1.1), "runtime_camera_scale_set")
	_main.check(is_equal_approx(p_host.rig.viewports[0].scaling_3d_scale, 1.1), "runtime_camera_scale_applied")
	_main.check(p_host.set_seat_hud_scale(slot, 1.1), "runtime_hud_scale_set")
	_main.check(is_equal_approx(p_host.get_hud_for_slot(slot).get_hud_scale(), 1.1), "runtime_hud_scale_applied")
	_main.check(p_host.set_seat_target(slot, null), "runtime_target_clear")
	_main.check(p_host.rig.camera_rigs[0].get_target_node() == null, "runtime_target_clear_applied")
	_main.check(p_host.set_seat_target(slot, p_targets[0]), "runtime_target_rebind")
	_main.check(p_host.set_seat_camera_mode(slot, CameraRig.Mode.CHASE), "runtime_camera_mode_restore")
	_main.check(p_host.set_seat_fov(slot, FOVS[0]), "runtime_fov_restore")
	_main.check(p_host.set_seat_camera_scale(slot, CAMERA_SCALES[0]), "runtime_camera_scale_restore")
	_main.check(p_host.set_seat_hud_scale(slot, HUD_SCALES[0]), "runtime_hud_scale_restore")


func _check_same_instances(p_host: LocalRacePresentation, p_viewports: Array, p_panels: Array, p_cameras: Array, p_huds: Array[SpeedHud]) -> void:
	var same := p_host.rig.viewports.size() == p_viewports.size()
	for index in p_viewports.size():
		same = same and is_same(p_host.rig.viewports[index], p_viewports[index])
		same = same and is_same(p_host.rig.panels[index], p_panels[index])
		same = same and is_same(p_host.rig.camera_rigs[index], p_cameras[index])
		if index < p_huds.size():
			same = same and is_same(p_host.get_hud_for_slot(p_host.snapshot()["slots"][index]), p_huds[index])
	_main.check(same, "invalid_resize_retains_component_instances")


func _negative_geometry_proof(p_host: LocalRacePresentation) -> void:
	if p_host.rig == null or p_host.rig.panels.is_empty():
		_injected.check(false, "geometry_probe_requires_panel")
		return
	var panel := p_host.rig.panels[0]
	var original := panel.position
	panel.position += Vector2(17.0, 0.0)
	_injected.check(_geometry_matches(p_host), "panel_geometry_detector_catches_offset")
	panel.position = original


func _negative_world_proof(p_host: LocalRacePresentation) -> void:
	if p_host.rig == null or p_host.rig.viewports.is_empty():
		_injected.check(false, "world_probe_requires_viewport")
		return
	var viewport := p_host.rig.viewports[0]
	var original := viewport.world_3d
	var duplicate := World3D.new()
	viewport.world_3d = duplicate
	_injected.check(_one_shared_world(p_host), "world_detector_catches_duplicate_world")
	viewport.world_3d = original


func _geometry_matches(p_host: LocalRacePresentation) -> bool:
	if p_host.rig == null or p_host.rig.plan == null:
		return false
	if p_host.rig.panels.size() != p_host.rig.plan.viewports.size():
		return false
	for index in p_host.rig.panels.size():
		if not _rect_equal(p_host.rig.panels[index].get_rect(), p_host.rig.plan.viewports[index]):
			return false
	return true


func _one_shared_world(p_host: LocalRacePresentation) -> bool:
	if p_host.rig == null or p_host.rig.viewports.is_empty():
		return false
	var first := p_host.rig.viewports[0].world_3d
	if first == null:
		return false
	for viewport in p_host.rig.viewports:
		if viewport.world_3d != first:
			return false
	return true


func _config_for_slots(p_slots: Array) -> Dictionary:
	var players: Array = []
	for index in p_slots.size():
		var slot := int(p_slots[index])
		var settings := PlayerRoster.SlotSettings.new()
		settings.camera_mode = CAMERA_MODES[index]
		settings.fov_deg = FOVS[index]
		settings.hud_scale = HUD_SCALES[index]
		var preset := BindingPreset.gamepad_default()
		players.append({
			"slot": slot,
			"device_id": "gamepad:%d" % index,
			"device_kind": "gamepad",
			"device_index": index,
			"device_guid": "fixture-guid-%d" % index,
			"device_name": "Fixture Pad %d" % (index + 1),
			"car_id": String(ProfileSchemaV2.CAR_IDS[0]),
			"car_revision": "fixture-r1",
			"ready": true,
			"settings": settings.to_dictionary(),
			"binding_preset": preset.to_dictionary(),
			"control_preference": {"mapping_id": PlayerRoster.GAMEPAD_DEFAULT, "deadzone": preset.deadzone},
		})
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA,
		"course_id": "course.riviera_run",
		"course_revision": "fixture-r1",
		"host_slot": int(p_slots[0]),
		"players": players,
		"stock_loaners": true,
		"career_rewards": false,
	})
	if not checked.ok:
		return {"ok": false, "error": checked.code + ": " + checked.message}
	return {"ok": true, "config": checked.config}


func _camera_scales_for(p_config: LocalRaceConfig) -> Dictionary:
	var players: Array = p_config.players.duplicate(true)
	players.sort_custom(func(first: Dictionary, second: Dictionary) -> bool: return int(first["slot"]) < int(second["slot"]))
	var scales := {}
	for index in players.size():
		scales[int(players[index]["slot"])] = CAMERA_SCALES[index]
	return scales


func _mode_for_name(p_name: String) -> int:
	match p_name:
		PlayerRoster.CAMERA_NEAR_CHASE:
			return CameraRig.Mode.NEAR_CHASE
		PlayerRoster.CAMERA_HOOD:
			return CameraRig.Mode.HOOD
		_:
			return CameraRig.Mode.CHASE


func _load_riviera_progress() -> Dictionary:
	var parsed := RoadSourceScript.parse_json(FileAccess.get_file_as_string(RIVIERA_PATH))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "Riviera source parse failed"}
	var sampled := RoadSamplerScript.build_uniform_table(parsed["document"], 8.0)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "Riviera sampling failed"}
	var frames := RoadFramesScript.build_closed_frame_table(sampled["table"])
	if not bool(frames.get("ok", false)):
		return {"ok": false, "error": "Riviera transport failed"}
	var table: RoadTransportFrame.FrameTable = frames["frame_table"]
	var built := CourseProgressScript.build_progress(table, _progress_options(table.total_length_m))
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "Riviera progress failed: " + str(built.get("error", ""))}
	return {"ok": true, "progress": built["progress"]}


func _progress_options(p_total_length_m: float) -> Dictionary:
	var stations: Array[float] = [0.0]
	var station := 80.0
	while station < p_total_length_m - 80.0:
		stations.append(station)
		station += 80.0
	if p_total_length_m - stations[-1] > 100.0:
		stations.append((stations[-1] + p_total_length_m) * 0.5)
	stations.append(p_total_length_m)
	return {CourseProgressScript.OPTION_GATE_STATIONS_M: stations}


func _rect_equal(p_first: Rect2, p_second: Rect2) -> bool:
	return (
		is_equal_approx(p_first.position.x, p_second.position.x)
		and is_equal_approx(p_first.position.y, p_second.position.y)
		and is_equal_approx(p_first.size.x, p_second.size.x)
		and is_equal_approx(p_first.size.y, p_second.size.y)
	)


func _finish() -> void:
	var injected_failures := _injected.failures.size()
	var passed := _main.failures.is_empty()
	if _expect_failure:
		passed = passed and injected_failures > 0
	var summary := {
		"schema": "roadstorm.local_race_presentation.lab.v1",
		"pass": passed,
		"checks": _main.total,
		"failures": _main.failures,
		"expect_failure": _expect_failure,
		"injected_checks": _injected.total,
		"injected_failures": injected_failures,
	}
	if not _summary_path.is_empty():
		var file := FileAccess.open(_summary_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(summary, "  ") + "\n")
			file.close()
	print("LOCAL_RACE_PRESENTATION_RESULT checks=%d failures=%d expect_failure=%s injected_failures=%d pass=%s" % [
		_main.total, _main.failures.size(), str(_expect_failure), injected_failures, str(passed),
	])
	print("MAIN_CHECKS_FAILED=%d" % _main.failures.size())
	if _expect_failure:
		print("INJECTED_CHECKS_FAILED=%d" % injected_failures)
	quit(0 if passed else 1)
