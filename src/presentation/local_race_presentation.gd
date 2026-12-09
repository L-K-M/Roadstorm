class_name LocalRacePresentation
extends Node3D
## Typed local-race presentation host built from the committed panel components.
##
## The host owns one `FourViewRig` below it in the scene tree. Joined
## `LocalRaceConfig` slots are sorted by slot and mapped to panel reading order,
## so sparse rosters such as slots 1 and 3 keep their real identities while
## using the stable one-to-four-panel geometry. Every rendered panel owns one
## `CameraRig`, one `SpeedHud` and one `SubViewport`. All viewports are assigned
## the same `World3D`; this class never creates a world.
##
## Three-player races render exactly three viewports. The nonrendered spare
## quadrant contains a static `RaceMinimap` on a main-viewport `CanvasLayer`
## above the rig, using the committed Roadstorm UI font.
##
## The host is presentation-only. It never advances `RaceWorld`, moves a target
## or writes simulation state. Integrators bind visual target nodes and committed
## HUD state explicitly:
##
## ```gdscript
## presentation.configure(config, DisplayServer.window_get_size())
## presentation.bind_race_world(race_world)
## presentation.set_seat_target(slot, visual_target)
## # After each committed simulation tick:
## presentation.update_seat(slot, car_state, drift_cue, units)
## # Once per rendered frame:
## presentation.update(delta)
## ```
##
## `resize()` validates a candidate `ViewportLayout` before changing anything.
## An invalid resize leaves the last valid plan, panels, cameras, HUDs, targets
## and minimap untouched. `snap()` is the deterministic reset/rematch boundary.

const FourViewRigScript := preload("res://src/presentation/four_view_rig.gd")
const LayoutScript := preload("res://src/presentation/viewport_layout.gd")
const HudScene := preload("res://scenes/ui/speed_hud.tscn")
const MinimapScene := preload("res://scenes/ui/race_minimap.tscn")
const UI_FONT: FontFile = preload("res://assets/fonts/roadstorm_ui.ttf")

const SPARE_LAYER := 11
const MINIMAP_MARGIN_BASE := 16.0
const SNAPSHOT_SCHEMA := "roadstorm.local_race_presentation.snapshot.v1"
## Dark translucent backdrop behind each seat's free-floating status label so
## place/lap/time stay readable over bright scenery, matching the SpeedHud and
## minimap panels.
const STATUS_BG_COLOR := Color(0.035, 0.05, 0.075, 0.8)
const STATUS_CORNER_RADIUS := 8
const STATUS_MARGIN_X := 12.0
const STATUS_MARGIN_Y := 6.0

var rig: FourViewRig = null

var _slots: Array[int] = []
var _settings: Dictionary = {}
var _camera_scales: Dictionary = {}
var _targets: Dictionary = {}
var _huds: Array[SpeedHud] = []
var _hud_layers: Array[CanvasLayer] = []
var _world: World3D = null
var _course_samples: Array = []
var _spare_layer: CanvasLayer = null
var _spare_minimap: RaceMinimap = null
var _course_id := ""
var _course_revision := ""
var _last_error := ""


## Validate and apply a complete local race configuration. Invalid input is
## atomic: the previous rig and panel plan remain active.
func configure(p_config: LocalRaceConfig, p_window_size: Vector2, p_camera_scales: Dictionary = {}) -> bool:
	_last_error = ""
	if not is_inside_tree():
		return _refuse("host_not_in_tree")
	if p_config == null:
		return _refuse("invalid_config")
	var checked := LocalRaceConfig.validate(p_config.to_dictionary())
	if not checked.ok or checked.config == null:
		return _refuse("invalid_config:" + checked.code)

	var slots: Array[int] = []
	var settings := {}
	for player: Variant in checked.config.players:
		var slot := int(player["slot"])
		slots.append(slot)
		settings[slot] = (player["settings"] as Dictionary).duplicate(true)
	slots.sort()
	var max_hud_scale := PlayerRoster.MIN_HUD_SCALE
	for slot in slots:
		max_hud_scale = maxf(max_hud_scale, float(settings[slot]["hud_scale"]))
	var candidate_plan := LayoutScript.new().layout(p_window_size, slots.size(), max_hud_scale)
	if not candidate_plan.is_ok():
		return _refuse(LayoutScript.refusal_name(candidate_plan.refusal))
	var camera_scales := _validated_camera_scales(slots, p_camera_scales)
	if camera_scales.is_empty():
		return _refuse("invalid_camera_scales")

	var next_rig := FourViewRigScript.new() as FourViewRig
	next_rig.name = "FourViewRig"
	add_child(next_rig)
	if not next_rig.configure(p_window_size, slots.size(), max_hud_scale, 1.0):
		remove_child(next_rig)
		next_rig.queue_free()
		return _refuse("rig_configure:" + next_rig.diagnostic)

	var previous_rig := rig
	rig = next_rig
	if previous_rig != null:
		remove_child(previous_rig)
		previous_rig.queue_free()
	_clear_spare_minimap()
	_slots = slots
	_settings = settings
	_camera_scales = camera_scales
	_course_id = checked.config.course_id
	_course_revision = checked.config.course_revision
	var retained_targets: Dictionary = {}
	for slot in _slots:
		if _targets.has(slot):
			retained_targets[slot] = _targets[slot]
	_targets = retained_targets
	_huds.clear()
	_hud_layers.clear()
	_apply_world()
	_apply_camera_settings()
	_build_huds()
	_build_spare_minimap()
	_rebind_targets()
	_apply_hud_scales()
	_layout_spare_minimap()
	if not _course_samples.is_empty():
		if not _apply_course(_course_samples):
			return _refuse("invalid_retained_course")
	return true


## Resize the existing panels without rebuilding cameras, HUDs or targets.
## Returns false and retains the complete last valid plan on any refusal.
func resize(p_window_size: Vector2) -> bool:
	_last_error = ""
	if rig == null or rig.plan == null:
		return _refuse("not_configured")
	var max_hud_scale := PlayerRoster.MIN_HUD_SCALE
	for slot in _slots:
		max_hud_scale = maxf(max_hud_scale, float(_settings[slot]["hud_scale"]))
	var candidate_plan := LayoutScript.new().layout(p_window_size, _slots.size(), max_hud_scale)
	if not candidate_plan.is_ok():
		return _refuse(LayoutScript.refusal_name(candidate_plan.refusal))

	rig.plan = candidate_plan
	for index in rig.viewports.size():
		var rect: Rect2 = candidate_plan.viewports[index]
		rig.viewports[index].size = Vector2i(rect.size)
		rig.panels[index].position = rect.position
		rig.panels[index].size = rect.size
	_apply_hud_scales()
	_layout_spare_minimap()
	return true


## Bind the host to an actual `RaceWorld`. This copies no world or simulation
## state: every panel viewport receives `race_world.get_world_3d()`. When the
## world already has committed progress, its samples also feed the spare map.
func bind_race_world(p_race_world: RaceWorld) -> bool:
	_last_error = ""
	if rig == null:
		return _refuse("not_configured")
	if p_race_world == null or not is_instance_valid(p_race_world) or not p_race_world.is_inside_tree():
		return _refuse("invalid_race_world")
	var world := p_race_world.get_world_3d()
	if world == null:
		return _refuse("missing_world_3d")
	var samples: Array = []
	if p_race_world.progress != null:
		samples = p_race_world.progress.progress_samples
		if not _valid_course_samples(samples):
			return _refuse("invalid_race_world_course")
	if not bind_world(world):
		return false
	if not samples.is_empty() and not set_course(samples):
		return false
	return true


## Bind an explicit shared world for non-RaceWorld laboratories and embeds.
func bind_world(p_world: World3D) -> bool:
	_last_error = ""
	if rig == null:
		return _refuse("not_configured")
	if p_world == null:
		return _refuse("invalid_world_3d")
	_world = p_world
	_apply_world()
	return true


## Set or clear one joined seat's visual target. Invalid targets are restored
## to the previous binding and refused atomically.
func set_seat_target(p_slot: int, p_target: Node3D) -> bool:
	_last_error = ""
	var index := _panel_index_for_slot(p_slot)
	if index < 0:
		return _refuse("invalid_slot")
	var camera_rig := rig.camera_rigs[index]
	if p_target == null:
		camera_rig.clear_target()
		_targets.erase(p_slot)
		return true
	if not is_instance_valid(p_target) or not p_target.is_inside_tree():
		return _refuse("invalid_target")
	var previous: Variant = _targets.get(p_slot)
	if not camera_rig.set_target(p_target):
		if previous is Node3D and is_instance_valid(previous):
			camera_rig.set_target(previous)
		return _refuse("invalid_target")
	_targets[p_slot] = p_target
	return true


## Advance all bound camera rigs once for the rendered frame.
func update(p_delta: float = 0.0) -> bool:
	_last_error = ""
	if rig == null:
		return _refuse("not_configured")
	if not is_finite(p_delta):
		return _refuse("invalid_delta")
	for camera_rig in rig.camera_rigs:
		camera_rig.update_target_pose(p_delta)
	return true


## Deterministically snap every bound camera to its current target.
func snap() -> bool:
	_last_error = ""
	if rig == null:
		return _refuse("not_configured")
	for camera_rig in rig.camera_rigs:
		camera_rig.snap_to_target()
	return true


## Forward one committed HUD state to the HUD owned by the actual local slot.
func update_seat(p_slot: int, p_state: CarState, p_cue: SpeedHud.DriftCue, p_units: int) -> bool:
	_last_error = ""
	var index := _panel_index_for_slot(p_slot)
	if index < 0:
		return _refuse("invalid_slot")
	return _huds[index].update(p_state, p_cue, p_units)


func set_seat_camera_mode(p_slot: int, p_mode: CameraRig.Mode) -> bool:
	_last_error = ""
	var index := _panel_index_for_slot(p_slot)
	if index < 0 or p_mode < 0 or p_mode >= CameraRig.MODE_COUNT:
		return _refuse("invalid_camera_mode")
	_settings[p_slot]["camera_mode"] = CameraRig.MODE_NAMES[p_mode]
	return rig.camera_rigs[index].select_mode(p_mode)


func set_seat_fov(p_slot: int, p_fov_degrees: float) -> bool:
	_last_error = ""
	var index := _panel_index_for_slot(p_slot)
	if index < 0:
		return _refuse("invalid_slot")
	if not is_finite(p_fov_degrees) or p_fov_degrees < PlayerRoster.MIN_FOV_DEG or p_fov_degrees > PlayerRoster.MAX_FOV_DEG:
		return _refuse("invalid_fov")
	var camera_rig := rig.camera_rigs[index]
	for mode in range(CameraRig.MODE_COUNT):
		if not camera_rig.set_fov_preference(mode, p_fov_degrees):
			return _refuse("invalid_fov")
	_settings[p_slot]["fov_deg"] = p_fov_degrees
	return true


func set_seat_camera_scale(p_slot: int, p_scale: float) -> bool:
	_last_error = ""
	var index := _panel_index_for_slot(p_slot)
	if index < 0:
		return _refuse("invalid_slot")
	if not is_finite(p_scale) or p_scale <= 0.0:
		return _refuse("invalid_camera_scale")
	rig.viewports[index].scaling_3d_scale = p_scale
	_camera_scales[p_slot] = p_scale
	return true


func set_seat_hud_scale(p_slot: int, p_scale: float) -> bool:
	_last_error = ""
	var index := _panel_index_for_slot(p_slot)
	if index < 0:
		return _refuse("invalid_slot")
	if not is_finite(p_scale) or p_scale < PlayerRoster.MIN_HUD_SCALE or p_scale > PlayerRoster.MAX_HUD_SCALE:
		return _refuse("invalid_hud_scale")
	_settings[p_slot]["hud_scale"] = p_scale
	_apply_hud_scales()
	_layout_spare_minimap()
	return true


## Validate and retain committed course samples. The same samples are applied
## to the spare minimap when one exists.
func set_course(p_samples: Array) -> bool:
	_last_error = ""
	if not _valid_course_samples(p_samples):
		return _refuse("invalid_course_samples")
	if not _apply_course(p_samples):
		return _refuse("invalid_course_samples")
	_course_samples = p_samples.duplicate(true)
	return true


func get_hud_for_slot(p_slot: int) -> SpeedHud:
	var index := _panel_index_for_slot(p_slot)
	return _huds[index] if index >= 0 else null


func set_seat_status(p_slot: int, p_text: String) -> bool:
	var index := _panel_index_for_slot(p_slot)
	if index < 0:
		return false
	var label := _hud_layers[index].get_node("Status") as Label
	# Called once per rendered frame; only re-shape the label when it changed.
	if label.text != p_text:
		label.text = p_text
	return true


func get_spare_minimap() -> RaceMinimap:
	return _spare_minimap


func get_panel_index_for_slot(p_slot: int) -> int:
	return _panel_index_for_slot(p_slot)


func get_last_error() -> String:
	return _last_error


func snapshot() -> Dictionary:
	var panel_records: Array = []
	var world_ids: Array[int] = []
	if rig != null:
		for index in rig.viewports.size():
			var slot := _slots[index]
			var viewport := rig.viewports[index]
			var camera_rig := rig.camera_rigs[index]
			var hud := _huds[index]
			var world_id := viewport.world_3d.get_instance_id() if viewport.world_3d != null else -1
			if not world_ids.has(world_id):
				world_ids.append(world_id)
			panel_records.append({
				"panel_index": index,
				"slot": slot,
				"viewport_rect": _rect_array(rig.plan.viewports[index]),
				"viewport_size": [viewport.size.x, viewport.size.y],
				"world_id": world_id,
				"camera_scale_3d": viewport.scaling_3d_scale,
				"camera_mode": camera_rig.get_mode_name(camera_rig.get_mode()),
				"fov_deg": camera_rig.get_fov_preference(camera_rig.get_mode()),
				"target_id": camera_rig.get_target_node().get_instance_id() if camera_rig.get_target_node() != null else -1,
				"hud_id": hud.get_instance_id(),
				"hud_requested_scale": float(_settings[slot]["hud_scale"]),
				"hud_effective_scale": hud.get_hud_scale(),
			})
	var spare := {}
	if _spare_minimap != null:
		spare = {
			"rect": _rect_array(_spare_minimap.get_global_rect()),
			"size": [_spare_minimap.size.x, _spare_minimap.size.y],
			"hud_scale": _spare_minimap.get_hud_scale(),
			"has_course": _spare_minimap.has_course(),
			"sample_count": int(_spare_minimap.snapshot().get("sample_count", 0)),
			"minimap_id": _spare_minimap.get_instance_id(),
			"viewport_id": _spare_minimap.get_viewport().get_instance_id(),
		}
	var one_shared_world := false
	if world_ids.size() == 1:
		one_shared_world = world_ids[0] != -1
	return {
		"schema": SNAPSHOT_SCHEMA,
		"configured": rig != null,
		"last_error": _last_error,
		"course_id": _course_id,
		"course_revision": _course_revision,
		"slots": _slots.duplicate(),
		"rendered_views": rig.viewports.size() if rig != null else 0,
		"plan": rig.plan.snapshot() if rig != null and rig.plan != null else {},
		"panels": panel_records,
		"world_ids": world_ids,
		"one_shared_world": one_shared_world,
		"spare_minimap": spare,
	}


# --- Internals -------------------------------------------------------------


func _validated_camera_scales(p_slots: Array[int], p_values: Dictionary) -> Dictionary:
	if p_values.is_empty():
		var defaults := {}
		for slot in p_slots:
			defaults[slot] = 1.0
		return defaults
	var allowed := {}
	for slot in p_slots:
		allowed[slot] = true
	for key in p_values:
		if typeof(key) != TYPE_INT or not allowed.has(key):
			return {}
		var value: Variant = p_values[key]
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) <= 0.0:
			return {}
	var validated := {}
	for slot in p_slots:
		validated[slot] = float(p_values[slot]) if p_values.has(slot) else 1.0
	return validated


func _apply_world() -> void:
	if rig == null:
		return
	if _world == null:
		_world = get_world_3d()
	for viewport in rig.viewports:
		viewport.world_3d = _world


func _apply_camera_settings() -> void:
	for index in _slots.size():
		var slot := _slots[index]
		var camera_rig := rig.camera_rigs[index]
		var mode := _mode_for_name(String(_settings[slot]["camera_mode"]))
		var fov := float(_settings[slot]["fov_deg"])
		for mode_index in range(CameraRig.MODE_COUNT):
			camera_rig.set_fov_preference(mode_index, fov)
		camera_rig.select_mode(mode)
		rig.viewports[index].scaling_3d_scale = float(_camera_scales[slot])


func _rebind_targets() -> void:
	for index in _slots.size():
		var slot := _slots[index]
		if _targets.has(slot):
			rig.camera_rigs[index].set_target(_targets[slot])


static func _status_backdrop() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = STATUS_BG_COLOR
	box.set_corner_radius_all(STATUS_CORNER_RADIUS)
	box.content_margin_left = STATUS_MARGIN_X
	box.content_margin_right = STATUS_MARGIN_X
	box.content_margin_top = STATUS_MARGIN_Y
	box.content_margin_bottom = STATUS_MARGIN_Y
	return box


func _build_huds() -> void:
	for index in rig.viewports.size():
		var layer := CanvasLayer.new()
		layer.name = "SeatHud%d" % index
		rig.viewports[index].add_child(layer)
		var hud := HudScene.instantiate() as SpeedHud
		hud.name = "SpeedHud"
		layer.add_child(hud)
		var status := Label.new()
		status.name = "Status"
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		status.add_theme_font_override("font", UI_FONT)
		status.add_theme_font_size_override("font_size", 26)
		status.add_theme_color_override("font_outline_color", Color.BLACK)
		status.add_theme_constant_override("outline_size", 4)
		status.add_theme_stylebox_override("normal", _status_backdrop())
		layer.add_child(status)
		status.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		status.offset_left = -285
		status.offset_right = -16
		status.offset_top = 16
		status.offset_bottom = 84
		_hud_layers.append(layer)
		_huds.append(hud)


func _build_spare_minimap() -> void:
	if rig.plan == null or not rig.plan.has_spare:
		return
	_spare_layer = CanvasLayer.new()
	_spare_layer.name = "SpareCourseMap"
	_spare_layer.layer = SPARE_LAYER
	add_child(_spare_layer)
	_spare_minimap = MinimapScene.instantiate() as RaceMinimap
	_spare_minimap.name = "RaceMinimap"
	_spare_minimap.add_theme_font_override("font", UI_FONT)
	_spare_minimap.set_label_mode(RaceMinimap.LabelMode.STANDINGS)
	_spare_layer.add_child(_spare_minimap)


func _apply_hud_scales() -> void:
	if rig == null or rig.plan == null:
		return
	var fit := _hud_fit_scale()
	for index in _huds.size():
		var requested := clampf(float(_settings[_slots[index]]["hud_scale"]), PlayerRoster.MIN_HUD_SCALE, PlayerRoster.MAX_HUD_SCALE)
		_huds[index].set_hud_scale(minf(requested, fit))


func _layout_spare_minimap() -> void:
	if _spare_minimap == null or rig == null or rig.plan == null:
		return
	var map_scale := PlayerRoster.MIN_HUD_SCALE
	for index in _huds.size():
		map_scale = maxf(map_scale, _huds[index].get_hud_scale())
	_spare_minimap.set_hud_scale(map_scale)
	var margin := Vector2(MINIMAP_MARGIN_BASE, MINIMAP_MARGIN_BASE) * map_scale
	var spare: Rect2 = rig.plan.spare
	_spare_minimap.position = spare.position + margin
	_spare_minimap.size = spare.size - margin * 2.0


func _hud_fit_scale() -> float:
	var smallest_width := INF
	var smallest_height := INF
	for rect in rig.plan.viewports:
		smallest_width = minf(smallest_width, rect.size.x)
		smallest_height = minf(smallest_height, rect.size.y)
	return minf(
		smallest_width / (ViewportLayout.BASE_HUD_CONTENT_SIZE.x + ViewportLayout.BASE_HUD_MARGIN),
		smallest_height / (ViewportLayout.BASE_HUD_CONTENT_SIZE.y + ViewportLayout.BASE_HUD_MARGIN)
	)


func _valid_course_samples(p_samples: Array) -> bool:
	var probe := RaceMinimap.new()
	var valid := probe.set_course(p_samples)
	probe.free()
	return valid


func _apply_course(p_samples: Array) -> bool:
	if _spare_minimap == null:
		return true
	return _spare_minimap.set_course(p_samples)


func _clear_spare_minimap() -> void:
	if _spare_minimap != null:
		_spare_minimap.queue_free()
		_spare_minimap = null
	if _spare_layer != null:
		remove_child(_spare_layer)
		_spare_layer.queue_free()
		_spare_layer = null


func _panel_index_for_slot(p_slot: int) -> int:
	return _slots.find(p_slot)


func _mode_for_name(p_name: String) -> CameraRig.Mode:
	match p_name:
		PlayerRoster.CAMERA_NEAR_CHASE:
			return CameraRig.Mode.NEAR_CHASE
		PlayerRoster.CAMERA_HOOD:
			return CameraRig.Mode.HOOD
		_:
			return CameraRig.Mode.CHASE


func _refuse(p_code: String) -> bool:
	_last_error = p_code
	return false


static func _rect_array(p_rect: Rect2) -> Array:
	return [p_rect.position.x, p_rect.position.y, p_rect.size.x, p_rect.size.y]
