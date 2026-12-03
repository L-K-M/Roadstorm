extends SceneTree
## Rendered proof of the race minimap with the committed Riviera samples.
##
## Run from an isolated, imported project with the pinned graphical Godot:
##   godot --path <project> --script res://tools/minimap_lab/render_minimap_proof.gd \
##       -- --output-dir=<ignored-job-dir>/minimap-proof
##
## Renders the real scene in a 960x540 SubViewport for the four lab cases
## (player panel at 100% and 150% HUD scale, three-player spare quadrant at
## 100% and 150%), waits for the render thread's frame-post-draw signal, saves
## one PNG per case, re-runs the shared Control-rect checks in this rendering
## configuration and checks the pixels: the track is drawn and each player's
## slot-colored marker mask differs in shape from every other player's.
## Labels use the theme default font; font choice belongs to the integrator.
## This proves capture reproducibility and geometry, not visual approval,
## readability for players, integration or M5.5 acceptance.

const Support := preload("res://tools/minimap_lab/minimap_lab_support.gd")
const MinimapScript := preload("res://src/presentation/race_minimap.gd")

const PROOF_SIZE := Vector2i(960, 540)
## Stand-in for the 3D view behind the HUD; far from every slot color.
const BACKDROP_COLOR := Color(0.16, 0.22, 0.27, 1.0)
const RESERVED_FILL := Color(1.0, 1.0, 1.0, 0.07)
const RESERVED_BORDER := Color(1.0, 1.0, 1.0, 0.3)
const SLOT_COLOR_TOLERANCE := 0.1
const TRACK_COLOR_TOLERANCE := 0.03
const MIN_MARKER_PIXELS_AT_100 := 60.0
const MAX_SHAPE_IOU := 0.9
const MIN_TRACK_PIXELS := 150
const SOURCE_PATHS: Array[String] = [
	"res://src/presentation/race_minimap.gd",
	"res://scenes/ui/race_minimap.tscn",
	"res://tools/minimap_lab/minimap_lab_support.gd",
	"res://tools/minimap_lab/render_minimap_proof.gd",
	"res://content/courses/riviera_run.json",
]

var _output_dir := ""
var _recorder := Support.Recorder.new()


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			_output_dir = argument.trim_prefix("--output-dir=")
	if _output_dir.is_empty():
		print("render_minimap_proof: --output-dir=<path> is required")
		quit(2)
		return
	var error := DirAccess.make_dir_recursive_absolute(_output_dir)
	if error != OK:
		print("render_minimap_proof: cannot create output directory: ", error_string(error))
		quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	_recorder.group = "setup"
	var loaded := Support.load_riviera_progress()
	if not _recorder.check(bool(loaded.get("ok", false)), "riviera_progress_loaded", str(loaded.get("error", ""))):
		_finish([], {})
		return
	var progress: CourseProgress.Progress = loaded["progress"]
	var captures: Array = []
	for case_id in Support.CASE_IDS:
		_recorder.group = case_id
		var capture: Dictionary = await _capture_case(case_id, progress)
		if not capture.is_empty():
			captures.append(capture)
	_finish(captures, {"course_id": progress.course_id, "source_sha256": loaded["source_sha256"],
		"progress_sample_count": progress.progress_sample_count, "lap_length_m": progress.lap_length_m})


func _capture_case(p_case_id: String, p_progress: CourseProgress.Progress) -> Dictionary:
	var layout := Support.case_layout(p_case_id)
	if not _recorder.check(bool(layout.get("ok", false)), "layout", str(layout.get("error", ""))):
		return {}
	_recorder.check(Vector2i(layout["panel_size"]) == PROOF_SIZE, "panel_is_960x540", str(layout["panel_size"]))

	var viewport := SubViewport.new()
	viewport.name = "MinimapProof_" + p_case_id
	viewport.size = PROOF_SIZE
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	root.add_child(viewport)
	var panel := Control.new()
	panel.name = "Panel"
	panel.size = layout["panel_size"]
	viewport.add_child(panel)
	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP_COLOR
	backdrop.size = layout["panel_size"]
	panel.add_child(backdrop)
	for reserved: Rect2 in layout["reserved"]:
		panel.add_child(_reserved_marker(reserved))

	var built := Support.build_case_minimap(panel, layout, p_progress)
	if not _recorder.check(bool(built.get("ok", false)), "minimap_built", str(built.get("error", ""))):
		viewport.queue_free()
		return {}
	var minimap: RaceMinimap = built["minimap"]
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if not _recorder.check(image != null and not image.is_empty(), "capture_not_empty"):
		viewport.queue_free()
		return {}
	_recorder.check(image.get_size() == PROOF_SIZE, "capture_size", str(image.get_size()))

	var rects := Support.check_layout(_recorder, minimap, layout, built["cars"])
	var pixels := _check_pixels(image, minimap, layout)

	var path := _output_dir.path_join("minimap-%s.png" % p_case_id.replace("_", "-"))
	var save_error := image.save_png(path)
	_recorder.check(save_error == OK, "png_saved", "%s: %s" % [path, error_string(save_error)])
	viewport.queue_free()
	await process_frame
	return {
		"case_id": p_case_id,
		"path": path,
		"sha256": FileAccess.get_sha256(path),
		"width": image.get_width(),
		"height": image.get_height(),
		"hud_scale": layout["hud_scale"],
		"label_mode": MinimapScript.LABEL_MODE_NAMES[int(layout["label_mode"])],
		"panel_rect_in_1080p": _rect_row(layout["panel_rect"]),
		"minimap_rect": rects["widget_rect"],
		"labels": rects["labels"],
		"pixels": pixels,
	}


func _check_pixels(p_image: Image, p_minimap: RaceMinimap, p_layout: Dictionary) -> Dictionary:
	var offset := p_minimap.position
	var hud_scale := float(p_layout["hud_scale"])
	var widget := Rect2i(Vector2i(p_minimap.position), Vector2i(p_minimap.size))
	var track_pixels := 0
	for y in range(widget.position.y, widget.end.y):
		for x in range(widget.position.x, widget.end.x):
			if _near(p_image.get_pixel(x, y), MinimapScript.TRACK_COLOR, TRACK_COLOR_TOLERANCE):
				track_pixels += 1
	_recorder.check(track_pixels >= MIN_TRACK_PIXELS, "track_drawn", "%d track pixels" % track_pixels)

	var masks := {}
	var counts := {}
	var half := 0
	for marker: Dictionary in p_minimap.snapshot()["markers"]:
		if bool(marker["is_human"]):
			half = maxi(half, ceili(float(marker["body_extent"])))
	for marker: Dictionary in p_minimap.snapshot()["markers"]:
		if not bool(marker["is_human"]):
			continue
		var slot := int(marker["slot"])
		var center := Vector2i((offset + Vector2(marker["center"][0], marker["center"][1])).round())
		var mask := PackedByteArray()
		var count := 0
		for dy in range(-half, half + 1):
			for dx in range(-half, half + 1):
				var x := center.x + dx
				var y := center.y + dy
				var hit := x >= 0 and y >= 0 and x < p_image.get_width() and y < p_image.get_height() \
					and _near(p_image.get_pixel(x, y), MinimapScript.slot_color(slot), SLOT_COLOR_TOLERANCE)
				mask.append(1 if hit else 0)
				count += 1 if hit else 0
		masks[slot] = mask
		counts[slot] = count
		var minimum := MIN_MARKER_PIXELS_AT_100 * hud_scale * hud_scale
		_recorder.check(float(count) >= minimum, "player_marker_pixels", "P%d has %d pixels (< %.0f)" % [slot + 1, count, minimum])
	var ious := {}
	var slots: Array = masks.keys()
	slots.sort()
	for first in range(slots.size()):
		for second in range(first + 1, slots.size()):
			var iou := _iou(masks[slots[first]], masks[slots[second]])
			ious["P%d-P%d" % [int(slots[first]) + 1, int(slots[second]) + 1]] = snappedf(iou, 0.0001)
			_recorder.check(iou < MAX_SHAPE_IOU, "player_shapes_differ_in_pixels",
				"P%d vs P%d IoU %.3f" % [int(slots[first]) + 1, int(slots[second]) + 1, iou])
	var count_rows := {}
	for slot: int in counts:
		count_rows["P%d" % (slot + 1)] = counts[slot]
	return {"track_pixels": track_pixels, "marker_mask_half_size": half, "marker_pixels": count_rows, "shape_iou": ious}


func _reserved_marker(p_rect: Rect2) -> Panel:
	var marker := Panel.new()
	marker.name = "ReservedSpeedHudArea"
	marker.position = p_rect.position
	marker.size = p_rect.size
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = RESERVED_FILL
	style.border_color = RESERVED_BORDER
	style.set_border_width_all(2)
	marker.add_theme_stylebox_override("panel", style)
	return marker


static func _near(p_color: Color, p_target: Color, p_tolerance: float) -> bool:
	return (
		absf(p_color.r - p_target.r) <= p_tolerance
		and absf(p_color.g - p_target.g) <= p_tolerance
		and absf(p_color.b - p_target.b) <= p_tolerance
	)


static func _iou(p_first: PackedByteArray, p_second: PackedByteArray) -> float:
	var intersection := 0
	var union := 0
	for index in range(mini(p_first.size(), p_second.size())):
		var a := p_first[index] != 0
		var b := p_second[index] != 0
		intersection += 1 if a and b else 0
		union += 1 if a or b else 0
	return 1.0 if union == 0 else float(intersection) / float(union)


static func _rect_row(p_rect: Rect2) -> Array:
	return [p_rect.position.x, p_rect.position.y, p_rect.size.x, p_rect.size.y]


func _finish(p_captures: Array, p_course: Dictionary) -> void:
	var hashes := {}
	for path in SOURCE_PATHS:
		hashes[path] = FileAccess.get_sha256(path)
	var failed := _recorder.failures.size()
	var report := {
		"schema": "roadstorm.race_minimap.render_proof.v1",
		"status": "pass" if failed == 0 else "fail",
		"engine_version": Engine.get_version_info(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"label_font": "theme default (ThemeDB.fallback_font): %s" % (ThemeDB.fallback_font.get_font_name() if ThemeDB.fallback_font != null else "none"),
		"viewport_size": [PROOF_SIZE.x, PROOF_SIZE.y],
		"course": p_course,
		"source_sha256": hashes,
		"captures": p_captures,
		"checks_total": _recorder.total,
		"checks_failed": failed,
		"failures": _recorder.failures,
		"visual_approval": "not claimed; image review remains separate",
		"limitations": [
			"Static representative scenarios only; no animation, integrated race or split-screen composition.",
			"Theme default font, not the project UI font (J13 repairs it; J32 selects it).",
			"Pixel checks prove drawn geometry and distinct slot shapes, not readability for players.",
			"No M5.5 or M5 acceptance claim.",
		],
	}
	var report_path := _output_dir.path_join("minimap-proof.json")
	var file := FileAccess.open(report_path, FileAccess.WRITE)
	if file == null:
		print("render_minimap_proof: cannot write ", report_path)
		quit(2)
		return
	file.store_string(JSON.stringify(report, "\t") + "\n")
	file.close()
	print("MINIMAP_PROOF %s captures=%d output=%s" % ["PASS" if failed == 0 else "FAIL", p_captures.size(), _output_dir])
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_recorder.total, failed])
	quit(0 if failed == 0 else 1)
