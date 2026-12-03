extends SceneTree
## Real-renderer proof for menu/join/select/results/pause at 100/125/150%.
## Run without --headless from an imported isolated project.

const SCALES := [1.0, 1.25, 1.5]
const DESIGN_SIZE := Vector2i(1920, 1080)
const SCALE_TOLERANCE := 0.01

const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")
var output_dir := ""
var failures: Array[String] = []
var captures: Array = []
var representative_rects: Dictionary = {}
var measurements: Array = []


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			output_dir = argument.trim_prefix("--output-dir=")
	if output_dir.is_empty() or DirAccess.make_dir_recursive_absolute(output_dir) != OK:
		push_error("render_flow: --output-dir=<existing-or-creatable-dir> required")
		quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var viewport := SubViewport.new()
	viewport.size = DESIGN_SIZE
	viewport.disable_3d = false
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	for scale in SCALES:
		# The flow root itself receives the reduced logical layout size; the
		# CanvasLayer (not a Control holder) scales the resulting UI. Game UI
		# uses its existing CanvasLayers directly at the fixed design viewport.
		for path in ["res://scenes/main_menu.tscn", "res://scenes/join.tscn", "res://scenes/select.tscn", "res://scenes/results.tscn"]:
			_prepare_flow(path)
			var scene: Node = load(path).instantiate()
			var layer := CanvasLayer.new()
			layer.scale = Vector2(scale, scale)
			viewport.add_child(layer)
			layer.add_child(scene)
			(scene as Control).set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
			(scene as Control).size = DESIGN_SIZE / scale
			await _frames(8)
			await RenderingServer.frame_post_draw
			_capture(viewport, scene, path, scale)
			viewport.remove_child(layer)
			layer.free()
			await _frames(1)
		_prepare_game()
		var game: Node = load("res://scenes/game.tscn").instantiate()
		viewport.add_child(game)
		await _frames(3)
		(game as GamePlaceholder)._open_pause()
		await _frames(2)
		_apply_ui_scale(game, scale)
		await _frames(2)
		await RenderingServer.frame_post_draw
		_capture(viewport, game, "res://scenes/game.tscn", scale)
		viewport.remove_child(game)
		game.free()
		await _frames(2)
	_check_scale_ratios()
	_check_game_hashes()
	if captures.size() != 15:
		failures.append("expected 15 captures, got %d" % captures.size())
	_write_report()
	print("UI_FLOW_RENDER ", JSON.stringify({"pass": failures.is_empty(), "captures": captures.size(), "failures": failures}))
	quit(1 if not failures.is_empty() else 0)


func _prepare_flow(path: String) -> void:
	FlowSceneScript.flow = GameFlow.new()
	FlowSceneScript.practice_result = {}
	if path.ends_with("main_menu.tscn"):
		return
	FlowSceneScript.flow.apply_event(GameFlow.Event.JOIN)
	if path.ends_with("select.tscn") or path.ends_with("results.tscn"):
		FlowSceneScript.flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "player_one", "car_id": "comet"})
	if path.ends_with("results.tscn"):
		FlowSceneScript.flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
		FlowSceneScript.flow.apply_event(GameFlow.Event.START_RACE)
		FlowSceneScript.flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": 1, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 32100, "finish_position": 1})
		FlowSceneScript.practice_result = {"top_speed_m_s": 31.0, "distance_m": 460.0, "drift_sustained_ticks": 12, "max_drift_slip_deg": 18.0, "drift_active_s": 0.2}


func _prepare_game() -> void:
	FlowSceneScript.flow = GameFlow.new()
	FlowSceneScript.tutorial_enabled = false
	FlowSceneScript.flow.apply_event(GameFlow.Event.JOIN)
	FlowSceneScript.flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "player_one", "car_id": "comet"})
	FlowSceneScript.flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
	FlowSceneScript.flow.apply_event(GameFlow.Event.START_RACE)


func _apply_ui_scale(scene: Node, ui_scale: float) -> void:
	# Scale actual CanvasLayer UI, including DriveLab HUD and pause overlay.
	# Node3D, Camera3D and the 3D projection are deliberately untouched.
	for layer in scene.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).scale = Vector2(ui_scale, ui_scale)


func _capture(viewport: SubViewport, scene: Node, path: String, scale: float) -> void:
	var name := path.get_file().get_basename() + "-%d.png" % int(scale * 100)
	var destination := output_dir.path_join(name)
	var image := viewport.get_texture().get_image()
	if image != null and image.get_size() != DESIGN_SIZE:
		failures.append("capture size mismatch %s: expected 1920x1080, got %s" % [name, image.get_size()])
	if image == null or image.is_empty() or image.save_png(destination) != OK:
		failures.append("capture failed " + destination)
		return
	var font_ok := true
	var bounds_ok := true
	for label in scene.find_children("*", "Label", true, false):
		var item := label as Label
		if item == null:
			continue
		var font := item.get_theme_font("font") as FontFile
		if font != null:
			for index in item.text.length():
				if not font.has_char(item.text.unicode_at(index)):
					font_ok = false
		if item.is_visible_in_tree():
			var rect := _label_text_rect(item)
			var view_rect := Rect2(Vector2.ZERO, Vector2(viewport.size))
			if not view_rect.grow(2.0).encloses(rect):
				bounds_ok = false
				failures.append("label text outside viewport %s: %s rect=%s viewport=%s" % [name, item.text, rect, view_rect])
	if not font_ok:
		failures.append("missing glyph " + name)
	if not bounds_ok:
		failures.append("label outside viewport " + name)
	var measured := _measure_representatives(scene, path, scale)
	if measured.is_empty():
		failures.append("missing representative UI measurement " + name)
	var layer_scales: Array = []
	for layer in scene.find_children("*", "CanvasLayer", true, false):
		var canvas_layer := layer as CanvasLayer
		layer_scales.append({"name": str(canvas_layer.name), "scale": canvas_layer.scale.x})
		if path.ends_with("game.tscn") and not canvas_layer.scale.is_equal_approx(Vector2(scale, scale)):
			failures.append("game CanvasLayer scale mismatch %s at %d percent" % [canvas_layer.name, int(scale * 100)])
	var capture := {"path": destination, "scale": scale, "viewport": [viewport.size.x, viewport.size.y], "font_ok": font_ok, "bounds_ok": bounds_ok, "sha256": FileAccess.get_sha256(destination), "canvas_layers": layer_scales, "measurements": measured}
	captures.append(capture)


func _measure_representatives(scene: Node, path: String, scale: float) -> Array:
	var result: Array = []
	if path.ends_with("game.tscn"):
		result.append(_measure_control(scene.get_node_or_null("GameOverlay"), "game_pause_overlay", scale, "Practice paused"))
		var lab := scene.get_node_or_null("DriveLab") as DriveLab
		if lab != null and lab.speed_hud != null:
			result.append(_measure_control(lab.speed_hud, "drivelab_speed_hud", scale))
		else:
			failures.append("missing DriveLab speed HUD at %d percent" % int(scale * 100))
	else:
		result.append(_measure_control(scene, path.get_file().get_basename(), scale))
	var compact: Array = []
	for item in result:
		if not item.is_empty():
			compact.append(item)
			measurements.append(item)
	return compact


func _measure_control(node: Node, kind: String, scale: float, required_text := "") -> Dictionary:
	# Measure text geometry, not the root/control box, which may expand
	# beyond the visible text and change with the layout width.
	for child in node.find_children("*", "Label", true, false):
		var label := child as Label
		if label.is_visible_in_tree() and label.size.x > 0.0 and label.size.y > 0.0 and (required_text.is_empty() or label.text == required_text):
			var rect := _label_text_rect(label)
			return {"kind": kind, "scale": scale, "node": str(label.get_path()), "text": label.text, "global_rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y]}
	return {}


func _label_text_rect(label: Label) -> Rect2:
	# Labels commonly expand beyond their ink. Bounds and scale ratios use the
	# aligned minimum text rect, while glyph coverage still checks every char.
	var full_size := label.size
	var text_size := label.get_minimum_size()
	var text_position := Vector2.ZERO
	match label.horizontal_alignment:
		HORIZONTAL_ALIGNMENT_CENTER:
			text_position.x = (full_size.x - text_size.x) * 0.5
		HORIZONTAL_ALIGNMENT_RIGHT:
			text_position.x = full_size.x - text_size.x
	text_position.y = (full_size.y - text_size.y) * 0.5
	return label.get_global_transform_with_canvas() * Rect2(text_position, text_size)


func _check_scale_ratios() -> void:
	var counts: Dictionary = {}
	for item in measurements:
		var kind := String(item.kind)
		counts[kind] = int(counts.get(kind, 0)) + 1
		var scale := float(item.scale)
		if not representative_rects.has(kind):
			item["expected_ratio"] = 1.0
			item["width_ratio"] = 1.0
			item["height_ratio"] = 1.0
			representative_rects[kind] = item
			continue
		var baseline := representative_rects[kind] as Dictionary
		var base_size := (baseline.global_rect as Array).slice(2, 4)
		var actual_size := (item.global_rect as Array).slice(2, 4)
		var expected_ratio := scale / float(baseline.scale)
		var width_ratio := float(actual_size[0]) / float(base_size[0])
		var height_ratio := float(actual_size[1]) / float(base_size[1])
		item["expected_ratio"] = expected_ratio
		item["width_ratio"] = width_ratio
		item["height_ratio"] = height_ratio
		if absf(width_ratio - expected_ratio) > SCALE_TOLERANCE or absf(height_ratio - expected_ratio) > SCALE_TOLERANCE:
			failures.append("scale ratio mismatch %s at %d percent: expected %.2f, measured %.4fx%.4f" % [kind, int(scale * 100), expected_ratio, width_ratio, height_ratio])
	for kind in counts:
		if int(counts[kind]) != SCALES.size():
			failures.append("expected three scale measurements for %s, got %d" % [kind, int(counts[kind])])


func _check_game_hashes() -> void:
	var game_captures: Array = captures.filter(func(capture: Dictionary) -> bool: return String(capture.path).ends_with("game.png") or String(capture.path).contains("game-"))
	if game_captures.size() != SCALES.size():
		failures.append("expected three game captures, got %d" % game_captures.size())
		return
	for index in range(game_captures.size()):
		for other_index in range(index + 1, game_captures.size()):
			if String(game_captures[index].sha256) == String(game_captures[other_index].sha256):
				failures.append("duplicate game captures at %d and %d percent" % [int(float(game_captures[index].scale) * 100), int(float(game_captures[other_index].scale) * 100)])


func _frames(count: int) -> void:
	for _i in range(count):
		await process_frame


func _write_report() -> void:
	var file := FileAccess.open(output_dir.path_join("render-report.json"), FileAccess.WRITE)
	if file == null:
		failures.append("report write failed")
		return
	file.store_string(JSON.stringify({"status": "rendered-not-visually-approved", "engine": Engine.get_version_info().string, "renderer": "Compatibility", "mechanism": "1920x1080 SubViewport rendered directly; every CanvasLayer scale=1.00/1.25/1.50, including flow wrapper, DriveLab HUD and pause overlay; flow root logical layout=1920x1080/percent; 3D untouched", "design_size": [DESIGN_SIZE.x, DESIGN_SIZE.y], "scale_tolerance": SCALE_TOLERANCE, "scales": [100, 125, 150], "captures": captures, "measurements": measurements, "failures": failures}, "\t") + "\n")
