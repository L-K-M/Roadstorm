extends SceneTree
## Rendered and geometry proof of the real main menu at 100% and 150%.
##
## Run from an isolated, imported project with the pinned graphical Godot:
##   godot --path <project> --script res://tools/menu_visual_lab/menu_visual_lab.gd \
##       -- --output-dir <ignored-job-dir>/proof [--source-sha <sha>]
##
## The actual res://scenes/main_menu.tscn is instantiated under a private
## SubViewport, so its public _ready() profile load/save path runs unchanged.
## Four captures are produced: default and loaded profile states, each at
## 100% (960x540 logical) and 150% (640x360 logical under a 1.5 UI transform).
##
## The checker reports viewport clipping, visible sibling Control overlaps,
## undersized controls, LineEdit text fit for representative names, and
## committed-font glyph coverage. `--expect-failure` shrinks DisplayName before
## inspection so the text-fit check must fail; the runner requires the
## deliberate defect and a nonzero exit. This proves the checker can detect a
## regression; it is not visual approval or M5 acceptance.

const MENU_PATH := "res://scenes/main_menu.tscn"
const PROFILE_PATH := "user://roadstorm-profile.json"
const PROOF_SIZE := Vector2i(960, 540)
const CAPTURE_SPECS := [
	{"state": "default", "scale": 1.0, "logical": Vector2i(960, 540)},
	{"state": "default", "scale": 1.5, "logical": Vector2i(640, 360)},
	{"state": "loaded", "scale": 1.0, "logical": Vector2i(960, 540)},
	{"state": "loaded", "scale": 1.5, "logical": Vector2i(640, 360)},
]
const SOURCE_PATHS := [
	MENU_PATH,
	"res://src/boot/main_menu.gd",
	"res://src/save/profile_store.gd",
	"res://assets/fonts/roadstorm_ui.ttf",
	"res://tools/menu_visual_lab/menu_visual_lab.gd",
]
const REPRESENTATIVE_NAMES := ["Racer One", "Racer Two"]
const INJECTED_DEFECT := "display_name_shrink"

var _output_dir := ""
var _source_sha := ""
var _expect_failure := false
var _failed := false
var _captures: Array[Dictionary] = []


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			_output_dir = argument.trim_prefix("--output-dir=")
		if argument.begins_with("--source-sha="):
			_source_sha = argument.trim_prefix("--source-sha=")
		if argument == "--expect-failure":
			_expect_failure = true
	if _output_dir.is_empty():
		push_error("menu visual lab: --output-dir=<path> is required")
		quit(2)
		return
	var error := DirAccess.make_dir_recursive_absolute(_output_dir)
	if error != OK:
		push_error("menu visual lab: cannot create output directory: %s" % error_string(error))
		quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	root.size = PROOF_SIZE
	var subviewport := SubViewport.new()
	subviewport.name = "MainMenuVisualViewport"
	subviewport.size = PROOF_SIZE
	subviewport.disable_3d = true
	subviewport.gui_disable_input = true
	subviewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	subviewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	root.add_child(subviewport)
	var ui_root := Control.new()
	ui_root.name = "MainMenuVisualScaleRoot"
	subviewport.add_child(ui_root)

	for spec in CAPTURE_SPECS:
		ui_root.size = spec["logical"]
		ui_root.scale = Vector2(spec["scale"], spec["scale"])
		_remove_profile()
		if spec["state"] == "loaded":
			_write_loaded_profile()
		var menu := load(MENU_PATH).instantiate() as Control
		if menu == null:
			_fail("scene_did_not_instantiate", MENU_PATH)
			break
		ui_root.add_child(menu)
		await process_frame
		await process_frame
		if not menu.is_node_ready():
			_fail("public_ready_not_called", MENU_PATH)
		var expected_status := "No saved profile yet" if spec["state"] == "default" else "Loaded profile generation 7"
		var status_label := _find_unique(menu, "ProfileStatus") as Label
		if status_label == null or not status_label.text.contains(expected_status):
			_fail("unexpected_profile_state", str(spec))
		_check_font_policy(menu)
		if _expect_failure:
			_inject_display_name_shrink(menu)
		await process_frame
		await RenderingServer.frame_post_draw
		var geometry := _inspect_geometry(menu, spec)
		var image := subviewport.get_texture().get_image()
		if image == null or image.is_empty():
			_fail("empty_render", str(spec))
		elif image.get_size() != PROOF_SIZE:
			_fail("unexpected_render_size", str(image.get_size()))
		else:
			var filename := "main-menu-%s-%s.png" % [spec["state"], _scale_suffix(spec["scale"])]
			var path := _output_dir.path_join(filename)
			if image.save_png(path) != OK:
				_fail("png_save_failed", path)
			else:
				_captures.append({
					"state": spec["state"],
					"scale": spec["scale"],
					"logical_viewport": [spec["logical"].x, spec["logical"].y],
					"path": path,
					"sha256": FileAccess.get_sha256(path),
					"width": image.get_width(),
					"height": image.get_height(),
					"geometry": geometry,
				})
		ui_root.remove_child(menu)
		menu.free()
	_remove_profile()
	_write_report()
	_finish()


func _find_unique(menu: Control, node_name: String) -> Node:
	return menu.find_child(node_name, true, false)


func _check_font_policy(menu: Control) -> void:
	var font := menu.theme.default_font as FontFile
	if font == null:
		_fail("committed_font_missing", MENU_PATH)
		return
	if font.is_allow_system_fallback():
		_fail("system_fallback_enabled", MENU_PATH)
	if not font.get_fallbacks().is_empty():
		_fail("fallback_fonts_present", MENU_PATH)


func _inject_display_name_shrink(menu: Control) -> void:
	var name_edit := _find_unique(menu, "DisplayName") as LineEdit
	if name_edit == null:
		return
	name_edit.custom_minimum_size = Vector2(40, 0)
	name_edit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


func _write_loaded_profile() -> void:
	var profile := {
		"schema_version": 1,
		"profile_id": "player_one",
		"display_name": "Racer Two",
		"generation": 7,
		"settings": {"music_volume": 0.25, "effects_volume": 0.9, "units": "imperial"},
		"progress": {"races_completed": 12, "wins": 4, "best_lap_ms": 68420},
	}
	var serialized := ProfileStore.serialize_profile(profile)
	if not serialized.ok:
		_fail("loaded_profile_serialize", serialized.message)
		return
	var path := ProjectSettings.globalize_path(PROFILE_PATH)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		_fail("loaded_profile_mkdir", path)
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_fail("loaded_profile_write", path)
		return
	file.store_string(serialized.message)
	file.close()


func _remove_profile() -> void:
	var path := ProjectSettings.globalize_path(PROFILE_PATH)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path + ".bak")


func _inspect_geometry(menu: Control, spec: Dictionary) -> Dictionary:
	var controls: Array[Dictionary] = []
	_collect_controls(menu, controls)
	var clipping: Array[Dictionary] = []
	var overlap: Array[Dictionary] = []
	var undersized: Array[Dictionary] = []
	var text_overflow: Array[Dictionary] = []
	var line_edit_fit: Array[Dictionary] = []
	var missing_glyphs: Array[Dictionary] = []
	var center := menu.get_node("Center") as ScrollContainer
	var panel := menu.get_node("Center/Panel") as Control
	var frame := Rect2(Vector2.ZERO, Vector2(PROOF_SIZE))
	var scroll_area := center.get_global_rect().intersection(frame)
	var bar := center.get_v_scroll_bar()
	if bar.visible:
		scroll_area.size.x -= bar.get_global_rect().size.x
	# Express the reachable content interval in current capture coordinates.
	# A scrolled title must be reachable at the top and Quit at the bottom.
	var scale_y := center.get_global_transform().get_scale().y
	var available_above := bar.value - bar.min_value
	var available_below := maxf(0.0, bar.max_value - bar.page - bar.value)
	scroll_area = scroll_area.grow_individual(0.0, available_above * scale_y, 0.0, available_below * scale_y)
	for control in controls:
		var node := control["node"] as Control
		if not node.is_visible_in_tree():
			continue
		var rect := node.get_global_rect()
		var bounds := scroll_area if node == panel or panel.is_ancestor_of(node) else frame
		if node == panel.get_node("Title"):
			bounds = bounds.intersection(frame)
		if not bounds.grow(0.01).encloses(rect):
			clipping.append(_rect_dictionary(node, rect))
		if node is Label or node is Button or node is LineEdit or node is OptionButton:
			var minimum := node.get_combined_minimum_size()
			if node.size.x + 0.01 < minimum.x or node.size.y + 0.01 < minimum.y:
				undersized.append({"node": str(node.get_path()), "rect": [node.size.x, node.size.y], "minimum": [minimum.x, minimum.y]})
		if node is LineEdit:
			_measure_line_edit(node, text_overflow, line_edit_fit)
		if node is Label or node is Button or node is LineEdit:
			var text: String = node.text
			if not text.is_empty():
				var absent := _missing_glyphs(menu.theme.default_font, text)
				if not absent.is_empty():
					missing_glyphs.append({"node": str(node.get_path()), "codepoints": absent})
	_check_representative_glyphs(menu, missing_glyphs)
	_check_sibling_overlaps(controls, overlap)
	return {
		"status": "pass" if clipping.is_empty() and overlap.is_empty() and undersized.is_empty() and text_overflow.is_empty() and missing_glyphs.is_empty() else "defect",
		"clipping": clipping,
		"sibling_overlaps": overlap,
		"undersized_controls": undersized,
		"text_overflow": text_overflow,
		"line_edit_fit": line_edit_fit,
		"missing_glyphs": missing_glyphs,
		"panel_rect": _rect_dictionary(menu.get_node("Center/Panel"), menu.get_node("Center/Panel").get_global_rect()),
		"method": "Visible sibling Control intersections only; ancestor containment and non-sibling intersections excluded. LineEdit widths are local pre-transform measurements.",
	}


func _measure_line_edit(node: LineEdit, text_overflow: Array[Dictionary], line_edit_fit: Array[Dictionary]) -> void:
	var font := node.get_theme_font("font")
	var font_size := node.get_theme_font_size("font_size")
	var style := node.get_theme_stylebox("normal")
	var available_width := node.size.x - style.get_minimum_size().x
	var texts: Array[String] = [node.text]
	for name in REPRESENTATIVE_NAMES:
		if not texts.has(name):
			texts.append(name)
	for text in texts:
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var entry := {
			"node": str(node.get_path()),
			"text": text,
			"text_width": text_size.x,
			"available_content_width": available_width,
			"fits": text_size.x <= available_width + 0.01,
			"rect": _rect_values(node.get_global_rect()),
		}
		line_edit_fit.append(entry)
		if not entry["fits"]:
			text_overflow.append(entry)


func _check_representative_glyphs(menu: Control, missing_glyphs: Array[Dictionary]) -> void:
	for name in REPRESENTATIVE_NAMES:
		var absent := _missing_glyphs(menu.theme.default_font, name)
		if not absent.is_empty():
			missing_glyphs.append({"node": "representative_name", "text": name, "codepoints": absent})


func _check_sibling_overlaps(controls: Array[Dictionary], overlap: Array[Dictionary]) -> void:
	for control in controls:
		var parent := control["node"] as Control
		if not parent.is_visible_in_tree():
			continue
		var siblings := parent.get_children()
		for a in siblings.size():
			for b in range(a + 1, siblings.size()):
				if not siblings[a] is Control or not siblings[b] is Control:
					continue
				var first := siblings[a] as Control
				var second := siblings[b] as Control
				if not first.is_visible_in_tree() or not second.is_visible_in_tree():
					continue
				var intersection := first.get_global_rect().intersection(second.get_global_rect())
				if intersection.get_area() > 0.01:
					overlap.append({
						"first": str(first.get_path()),
						"first_rect": _rect_values(first.get_global_rect()),
						"second": str(second.get_path()),
						"second_rect": _rect_values(second.get_global_rect()),
						"intersection": _rect_values(intersection),
						"area": intersection.get_area(),
					})


func _collect_controls(node: Node, result: Array[Dictionary]) -> void:
	for child in node.get_children():
		if child is Control:
			result.append({"node": child})
		_collect_controls(child, result)


func _missing_glyphs(font: Font, text: String) -> Array:
	var result := []
	if font == null:
		return result
	for index in text.length():
		var code := text.unicode_at(index)
		if code <= 32 or font.has_char(code):
			continue
		if not result.has(code):
			result.append(code)
	return result


func _rect_dictionary(node: Control, rect: Rect2) -> Dictionary:
	return {"node": str(node.get_path()), "rect": _rect_values(rect)}


func _rect_values(rect: Rect2) -> Array:
	return [rect.position.x, rect.position.y, rect.size.x, rect.size.y, rect.end.x, rect.end.y]


func _scale_suffix(scale: float) -> String:
	return str(int(round(scale * 100.0)))


func _write_report() -> void:
	var source_hashes := {}
	for path in SOURCE_PATHS:
		source_hashes[path] = FileAccess.get_sha256(path)
	var defect_captures := _captures.filter(func(capture): return capture["geometry"]["status"] == "defect")
	var report := {
		"schema": "roadstorm.main_menu.visual_lab.v1",
		"status": "defect" if (not defect_captures.is_empty() or _failed) else "pass",
		"source_sha": _source_sha,
		"scene": MENU_PATH,
		"engine_version": Engine.get_version_info(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"viewport_size": [PROOF_SIZE.x, PROOF_SIZE.y],
		"scale_definition": "100%: scene laid out at 960x540; 150%: actual scene laid out at 640x360 under a uniform 1.5 UI scale transform in a 960x540 SubViewport.",
		"states": {
			"default": "No primary or backup profile; public _ready() supplies defaults.",
			"loaded": "Valid generation 7 profile loaded by public _ready(): Racer Two, music 0.25, effects 0.9, imperial, 12 races, 4 wins, best lap 68420 ms.",
		},
		"representative_names": REPRESENTATIVE_NAMES,
		"source_sha256": source_hashes,
		"captures": _captures,
		"injected_defect": INJECTED_DEFECT if _expect_failure else "",
		"visual_approval": "not claimed; images require human inspection",
		"limitations": [
			"Static default/loaded representative states only; no hover, focus, input, navigation, animation or split-screen capture.",
			"Geometry checks cover visible sibling Control intersections, viewport clipping, minimum size, LineEdit text width for representative names and committed-font glyph coverage, not all possible text truncation or accessibility behavior.",
			"Rendering is isolated SubViewport output, not a launched exported application or physical 150% display check.",
			"No M5 acceptance claim.",
		],
	}
	var path := _output_dir.path_join("menu-visual-lab.json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_fail("report_open_failed", path)
		return
	file.store_string(JSON.stringify(report, "\t") + "\n")
	file.close()
	var summary := {
		"status": report["status"],
		"captures": _captures.size(),
		"defect_captures": defect_captures.size(),
		"injected_defect": report["injected_defect"],
		"output": _output_dir,
	}
	print("MENU_VISUAL_RESULT ", JSON.stringify(summary))


func _fail(reason: String, detail: String) -> void:
	_failed = true
	push_error("menu visual lab: %s (%s)" % [reason, detail])


func _finish() -> void:
	if _failed:
		quit(2)
		return
	if _has_defects():
		quit(1)
		return
	quit(0)


func _has_defects() -> bool:
	for capture in _captures:
		if capture["geometry"]["status"] == "defect":
			return true
	return false
