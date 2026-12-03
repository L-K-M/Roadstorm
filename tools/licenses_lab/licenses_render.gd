extends SceneTree
## Real Compatibility renderer layout proof at 100/125/150 percent UI scale.

const SCREEN_PATH := "res://scenes/licenses.tscn"
const OUTPUT_SIZE := Vector2i(960, 540)
const SPECS := [
	{"percent": 100, "logical": Vector2i(960, 540), "scale": 1.0},
	{"percent": 125, "logical": Vector2i(768, 432), "scale": 1.25},
	{"percent": 150, "logical": Vector2i(640, 360), "scale": 1.5},
]
const SOURCE_PATHS := [SCREEN_PATH, "res://src/presentation/licenses_screen.gd", "res://scenes/main_menu.tscn", "res://src/boot/main_menu.gd", "res://assets/fonts/roadstorm_ui.ttf", "res://licenses/notices/index.json"]
var output_dir := ""
var source_sha := ""
var expect_failure := false
var failed := false
var captures: Array[Dictionary] = []


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			output_dir = argument.trim_prefix("--output-dir=")
		if argument.begins_with("--source-sha="):
			source_sha = argument.trim_prefix("--source-sha=")
		if argument == "--expect-failure":
			expect_failure = true
	if output_dir.is_empty() or DirAccess.make_dir_recursive_absolute(output_dir) != OK:
		push_error("licenses render lab: usable --output-dir is required")
		quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	root.size = OUTPUT_SIZE
	var viewport := SubViewport.new()
	viewport.size = OUTPUT_SIZE
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var scale_root := Control.new()
	viewport.add_child(scale_root)
	for spec in SPECS:
		scale_root.size = spec["logical"]
		scale_root.scale = Vector2(spec["scale"], spec["scale"])
		var screen := load(SCREEN_PATH).instantiate() as Control
		scale_root.add_child(screen)
		await process_frame
		await process_frame
		if expect_failure:
			var back: Button = screen._back_button
			back.custom_minimum_size.x = 1000
			await process_frame
		var geometry := _inspect(screen, spec)
		await RenderingServer.frame_post_draw
		_capture(viewport, screen, spec, geometry, "top")
		screen._scroll.scroll_vertical = int(screen._scroll.get_v_scroll_bar().max_value)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		_capture(viewport, screen, spec, geometry, "bottom")
		scale_root.remove_child(screen)
		screen.free()
	var hashes := {}
	for path in SOURCE_PATHS:
		hashes[path] = FileAccess.get_sha256(path)
	var defect_captures := captures.filter(func(capture: Dictionary) -> bool: return capture["geometry"]["status"] == "defect")
	var status := "defect" if failed or not defect_captures.is_empty() else "pass"
	var report := {
		"schema": "roadstorm.licenses.render.v1",
		"status": status,
		"engine_version": Engine.get_version_info(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"source_sha": source_sha,
		"source_sha256": hashes,
		"viewport": [OUTPUT_SIZE.x, OUTPUT_SIZE.y],
		"scale_definition": "Actual screen laid out at logical sizes 960x540, 768x432 and 640x360 inside uniform 1.0, 1.25 and 1.5 transforms in a 960x540 SubViewport.",
		"captures": captures,
		"injected_defect": "heading_width" if expect_failure else "",
		"limitations": ["Static real-renderer SubViewport captures, not a physical display or exported package.", "Geometry checks cover header viewport clipping, sibling overlaps, card width, label minimum size and displayed glyph coverage.", "No legal sufficiency or M9 acceptance claim."],
	}
	var path := output_dir.path_join("licenses-lab.json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write report")
		quit(2)
		return
	file.store_string(JSON.stringify(report, "\t") + "\n")
	file.close()
	print("LICENSES_RENDER_RESULT ", JSON.stringify({"status": status, "captures": captures.size(), "defect_captures": defect_captures.size(), "injected_defect": report["injected_defect"], "output": output_dir}))
	quit(0 if status == "pass" else 1)


func _capture(viewport: SubViewport, screen: Control, spec: Dictionary, geometry: Dictionary, edge: String) -> void:
	var image := viewport.get_texture().get_image()
	var name := "licenses-%s-%d.png" % [edge, spec["percent"]]
	var path := output_dir.path_join(name)
	if image == null or image.is_empty() or image.save_png(path) != OK:
		failed = true
		push_error("capture failed: " + path)
		return
	captures.append({"edge": edge, "percent": spec["percent"], "logical": [spec["logical"].x, spec["logical"].y], "scale": spec["scale"], "path": path, "sha256": FileAccess.get_sha256(path), "geometry": geometry})


func _inspect(screen: Control, spec: Dictionary) -> Dictionary:
	var clipping: Array[Dictionary] = []
	var overlaps: Array[Dictionary] = []
	var undersized: Array[Dictionary] = []
	var width_errors: Array[Dictionary] = []
	var missing: Array[Dictionary] = []
	for child in screen.get_node("Margin/Column/HeadingRow").get_children():
		_check_rect(child, OUTPUT_SIZE, clipping)
	for control in _controls(screen):
		if control is Label:
			var minimum: Vector2 = control.get_combined_minimum_size()
			if control.size.y + 0.1 < minimum.y:
				undersized.append({"node": str(control.get_path()), "height": control.size.y, "minimum": minimum.y})
			if not control.text.is_empty() and not _missing(control.text).is_empty():
				missing.append({"node": str(control.get_path()), "codepoints": _missing(control.text)})
		if control.get_parent() == screen._entries:
			if control.size.x + 0.1 > screen._scroll.size.x:
				width_errors.append({"node": str(control.get_path()), "width": control.size.x, "scroll_width": screen._scroll.size.x})
			for part in control.get_children():
				if part is Control and part.size.x + 0.1 > screen._scroll.size.x:
					width_errors.append({"node": str(part.get_path()), "width": part.size.x, "scroll_width": screen._scroll.size.x})
	var first: Control = screen._back_button
	var second: Control = screen.get_node("Margin/Column/HeadingRow/Title")
	var intersection: Rect2 = first.get_global_rect().intersection(second.get_global_rect())
	if intersection.get_area() > 0.01:
		overlaps.append({"first": str(first.get_path()), "second": str(second.get_path()), "intersection": _rect(intersection)})
	return {"status": "pass" if clipping.is_empty() and overlaps.is_empty() and undersized.is_empty() and width_errors.is_empty() and missing.is_empty() else "defect", "clipping": clipping, "sibling_overlaps": overlaps, "undersized_controls": undersized, "card_width_errors": width_errors, "missing_glyphs": missing, "notices": screen._visible_entry_count, "errors": screen._entry_statuses.filter(func(entry: Dictionary) -> bool: return not entry["ok"]).size(), "header_rect": _rect(screen.get_node("Margin/Column").get_global_rect()), "scroll_rect": _rect(screen._scroll.get_global_rect()), "content_height": screen._entries.size.y, "v_scroll_max": screen._scroll.get_v_scroll_bar().max_value}


func _controls(node: Node) -> Array[Control]:
	var result: Array[Control] = []
	for child in node.get_children():
		if child is Control:
			result.append(child)
		result.append_array(_controls(child))
	return result


func _missing(text: String) -> Array[int]:
	var font := load("res://assets/fonts/roadstorm_ui.ttf") as FontFile
	var result: Array[int] = []
	for index in text.length():
		var code := text.unicode_at(index)
		if code > 32 and not font.has_char(code) and not result.has(code):
			result.append(code)
	return result


func _check_rect(control: Control, bounds: Vector2i, errors: Array[Dictionary]) -> void:
	var rect := control.get_global_rect()
	if rect.position.x < -0.1 or rect.position.y < -0.1 or rect.end.x > bounds.x + 0.1 or rect.end.y > bounds.y + 0.1:
		errors.append({"node": str(control.get_path()), "rect": _rect(rect), "bounds": [bounds.x, bounds.y]})


func _rect(rect: Rect2) -> Array:
	return [rect.position.x, rect.position.y, rect.size.x, rect.size.y, rect.end.x, rect.end.y]
