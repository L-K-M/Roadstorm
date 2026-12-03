extends SceneTree
## Graphical proof renderer. Run without --headless.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var output := "res://proof.png"
	var layout_output := "res://proof-layout.json"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output="):
			output = argument.trim_prefix("--output=")
		if argument.begins_with("--layout-out="):
			layout_output = argument.trim_prefix("--layout-out=")
	var scene := load("res://scenes/car_showcase.tscn") as PackedScene
	var showcase := scene.instantiate()
	root.add_child(showcase)
	await process_frame
	showcase.set_auto_rotate(false)
	showcase.set_rotation_seconds(4.0)
	showcase.set_lod(0)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	if not _check_telemetry_layout(layout_output):
		quit(1)
		return
	var image := root.get_texture().get_image()
	var result := image.save_png(output)
	if result != OK:
		printerr("PROOF_SAVE_FAILED ", output)
		quit(1)
		return
	print("SHOWCASE_PROOF ", output, " ", image.get_width(), "x", image.get_height())
	quit(0)


func _check_telemetry_layout(layout_output: String) -> bool:
	var labels: Array[Label] = []
	for node in root.find_children("*", "Label", true, false):
		labels.append(node as Label)
	labels.sort_custom(func(a: Label, b: Label) -> bool: return a.get_global_rect().position.y < b.get_global_rect().position.y)
	var rectangles: Array[Rect2] = []
	var names: Array[String] = []
	var failures: Array[String] = []
	var intersection_count := 0
	var minimum_gap := INF
	var viewport_rect := root.get_visible_rect()
	if labels.size() != 4:
		failures.append("expected four separate telemetry labels, found %d" % labels.size())
	for label in labels:
		var rect := label.get_global_rect()
		rectangles.append(rect)
		names.append(label.name)
		if not viewport_rect.grow(-16.0).encloses(rect):
			failures.append("%s is outside the 1600x900 safe area" % label.name)
	for index in labels.size():
		for other_index in range(index + 1, labels.size()):
			if rectangles[index].intersects(rectangles[other_index]):
				intersection_count += 1
				failures.append("%s intersects %s" % [names[index], names[other_index]])
		if index > 0:
			var gap := rectangles[index].position.y - rectangles[index - 1].end.y
			minimum_gap = minf(minimum_gap, gap)
			if gap < 8.0:
				failures.append("%s has %.1f px vertical spacing after %s" % [names[index], gap, names[index - 1]])
	var layout := {
		"viewport": [viewport_rect.size.x, viewport_rect.size.y],
		"labels": [],
		"minimum_vertical_gap": minimum_gap if labels.size() > 1 else 0.0,
		"intersections": intersection_count,
		"pass": failures.is_empty()
	}
	for index in labels.size():
		var rect := rectangles[index]
		layout["labels"].append({"name": names[index], "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y]})
	for failure in failures:
		printerr("TELEMETRY_LAYOUT_FAIL ", failure)
	var layout_file := FileAccess.open(layout_output, FileAccess.WRITE)
	if layout_file == null:
		printerr("Cannot write telemetry layout: ", layout_output)
		return false
	layout_file.store_string(JSON.stringify(layout, "  ") + "\n")
	if not failures.is_empty():
		return false
	print("TELEMETRY_LAYOUT_PASS labels=%d minimum_gap=%.1f" % [labels.size(), minimum_gap])
	return true
