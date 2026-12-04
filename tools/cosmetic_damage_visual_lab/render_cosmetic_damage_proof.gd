extends SceneTree

const Support := preload("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd")
const Controller := preload("res://src/presentation/cosmetic_damage_controller.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const PROOF_SIZE := Vector2i(960, 540)
const BACKGROUND := Color(0.035, 0.045, 0.06, 1.0)

var _output_dir := ""
var _failed := false
var _captures: Array[Dictionary] = []


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			_output_dir = argument.trim_prefix("--output-dir=")
	if _output_dir.is_empty():
		push_error("render_cosmetic_damage_proof: --output-dir=<path> is required")
		quit(2)
		return
	var error := DirAccess.make_dir_recursive_absolute(_output_dir)
	if error != OK:
		push_error("Cannot create proof output: " + error_string(error))
		quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	root.size = PROOF_SIZE
	var renderer := RenderingServer.get_current_rendering_method()
	if renderer == "dummy":
		_fail("dummy_renderer", "graphical Godot is required for rendered proof")
		_finish(renderer)
		return
	var viewport := SubViewport.new()
	viewport.name = "CosmeticDamageProofViewport"
	viewport.size = PROOF_SIZE
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.gui_disable_input = true
	root.add_child(viewport)
	var world_root := Node3D.new()
	world_root.name = "CosmeticDamageProofWorld"
	viewport.add_child(world_root)
	_add_environment(world_root)
	_add_ground(world_root)
	var controller := Controller.new()
	controller.name = "CosmeticDamageController"
	world_root.add_child(controller)
	controller.set_process(false)
	var comet := Support.configure_car(controller, world_root, "proof-comet", "car.balanced_starter", "comet", 0, Vector3(-1.4, 0.0, -0.2), -0.12)
	var slidewinder := Support.configure_car(controller, world_root, "proof-slidewinder", "car.slidewinder", "slidewinder", 1, Vector3(1.4, 0.0, 0.2), 0.18)
	var sparrow := Support.configure_car(controller, world_root, "proof-sparrow", "car.sparrow", "sparrow", 2, Vector3(-1.3, 0.0, 2.3), 0.35)
	var comet_two := Support.configure_car(controller, world_root, "proof-comet-two", "car.balanced_starter", "comet", 3, Vector3(1.3, 0.0, 2.4), -0.3)
	for car in [comet, slidewinder, sparrow, comet_two]:
		if not bool(car.get("ok", false)):
			_fail("configuration", str(car.get("error", "")))
			viewport.queue_free()
			_finish(renderer)
			return
	var camera := Camera3D.new()
	camera.name = "ProofCamera"
	camera.position = Vector3(7.8, 5.4, -8.8)
	world_root.add_child(camera)
	camera.look_at(Vector3(0.0, 0.55, 0.8), Vector3.UP)
	camera.current = true
	var wide_camera_transform := camera.global_transform
	var wide_intact := await _capture(viewport, "01-four-car-intact.png")
	if wide_intact.is_empty():
		viewport.queue_free()
		_finish(renderer)
		return

	camera.position = Vector3(2.2, 1.7, -5.2)
	camera.look_at(Vector3(-1.2, 0.45, -1.4), Vector3.UP)
	var close_intact := await _capture(viewport, "02-close-intact.png")
	var front_record := Support.part_record("car.balanced_starter", "front_bumper")
	var loose_event := Support.make_event("proof-loose", "proof-comet", 1, 2.0, Support.part_local_point(front_record), Impact.ContactRegion.FRONT, "proof-front", "", Vector3(2.0, 0.0, 0.0), comet["root"])
	controller.consume_committed_event(loose_event)
	var close_loose := await _capture(viewport, "03-close-loose.png")
	var detach_event := Support.make_event("proof-detach", "proof-comet", 2, 5.0, Support.part_local_point(front_record), Impact.ContactRegion.FRONT, "proof-front-detach", "", Vector3(2.8, 1.4, 0.8), comet["root"])
	controller.consume_committed_event(detach_event)
	controller.advance_visuals(0.5)
	var close_detached := await _capture(viewport, "04-close-detached.png")
	controller.reset_car("proof-comet")
	controller.advance_visuals(5.6)
	camera.position = Vector3(5.8, 2.8, 5.6)
	camera.look_at(Vector3(1.2, 0.75, 1.6), Vector3.UP)
	var wing_intact := await _capture(viewport, "05-wing-intact.png")
	var wing_record := Support.part_record("car.slidewinder", "rear_wing")
	var wing_event := Support.make_event("proof-wing", "proof-slidewinder", 1, 5.0, Support.part_local_point(wing_record), Impact.ContactRegion.REAR, "proof-wing-contact", "", Vector3(-1.8, 1.2, 0.8), slidewinder["root"])
	controller.consume_committed_event(wing_event)
	controller.advance_visuals(0.2)
	var wing_detached := await _capture(viewport, "06-wing-detached.png")
	controller.reset_car("proof-slidewinder")
	var wing_reset_active := await _capture(viewport, "07-wing-reset-active-debris.png")
	controller.advance_visuals(5.9)
	var wing_after_expiry := await _capture(viewport, "08-wing-after-expiry.png")

	controller.consume_committed_event(detach_event.copy())
	controller.consume_committed_event(wing_event.copy())
	controller.advance_visuals(0.2)
	camera.global_transform = wide_camera_transform
	var wide_detached := await _capture(viewport, "09-four-car-detached.png")

	for record in [close_loose, close_detached]:
		if record.is_empty():
			continue
		var difference := _image_difference(close_intact["image"] as Image, record["image"] as Image)
		record["difference_from_close_intact"] = difference
		_check(difference["changed_pixels"] > 0 and difference["mean_absolute_rgb"] > 0.0001, "close_state_differs_from_intact", record["path"])
	for record in [wing_detached, wing_reset_active]:
		if record.is_empty():
			continue
		var difference := _image_difference(wing_intact["image"] as Image, record["image"] as Image)
		record["difference_from_wing_intact"] = difference
		_check(difference["changed_pixels"] > 0 and difference["mean_absolute_rgb"] > 0.0001, "wing_state_differs_from_intact", record["path"])
	if not wing_after_expiry.is_empty():
		var expiry_difference := _image_difference(wing_intact["image"] as Image, wing_after_expiry["image"] as Image)
		wing_after_expiry["difference_from_wing_intact"] = expiry_difference
		_check(expiry_difference["changed_pixels"] == 0, "wing_after_expiry_matches_intact", JSON.stringify(expiry_difference))
	if not wide_detached.is_empty():
		var wide_difference := _image_difference(wide_intact["image"] as Image, wide_detached["image"] as Image)
		wide_detached["difference_from_wide_intact"] = wide_difference
		_check(wide_difference["changed_pixels"] > 0 and wide_difference["mean_absolute_rgb"] > 0.0001, "four_car_state_differs_from_intact", wide_detached["path"])
	viewport.queue_free()
	await process_frame
	_finish(renderer)


func _add_environment(parent: Node3D) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = BACKGROUND
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.65, 0.72, 0.82)
	environment.ambient_light_energy = 0.65
	var world_environment := WorldEnvironment.new()
	world_environment.name = "ProofEnvironment"
	world_environment.environment = environment
	parent.add_child(world_environment)
	var light := DirectionalLight3D.new()
	light.name = "ProofSun"
	light.rotation_degrees = Vector3(-52.0, -28.0, 0.0)
	light.light_color = Color(1.0, 0.93, 0.82)
	light.light_energy = 1.15
	parent.add_child(light)


func _add_ground(parent: Node3D) -> void:
	var ground := MeshInstance3D.new()
	ground.name = "ProofGround"
	var plane := PlaneMesh.new()
	plane.size = Vector2(24.0, 24.0)
	ground.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.11, 0.13, 0.16)
	material.roughness = 0.9
	ground.material_override = material
	ground.position.y = -0.012
	parent.add_child(ground)


func _capture(viewport: SubViewport, file_name: String) -> Dictionary:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		_fail("empty_render", file_name)
		return {}
	var path := _output_dir.path_join(file_name)
	var error := image.save_png(path)
	if error != OK:
		_fail("png_save", "%s: %s" % [path, error_string(error)])
		return {}
	var content := _content_pixels(image)
	_check(content > 1000, "render_has_content", "%s pixels=%d" % [file_name, content])
	var record := {
		"path": path,
		"sha256": FileAccess.get_sha256(path),
		"width": image.get_width(),
		"height": image.get_height(),
		"content_pixels": content,
		"image": image,
	}
	_captures.append(record)
	return record


func _content_pixels(image: Image) -> int:
	var count := 0
	for y in range(0, image.get_height(), 2):
		for x in range(0, image.get_width(), 2):
			if not image.get_pixel(x, y).is_equal_approx(BACKGROUND):
				count += 1
	return count


func _image_difference(left: Image, right: Image) -> Dictionary:
	var changed := 0
	var total := 0.0
	var samples := 0
	for y in range(0, mini(left.get_height(), right.get_height()), 3):
		for x in range(0, mini(left.get_width(), right.get_width()), 3):
			var a := left.get_pixel(x, y)
			var b := right.get_pixel(x, y)
			var delta := absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
			total += delta
			samples += 1
			if delta > 0.01:
				changed += 1
	return {
		"changed_pixels": changed,
		"mean_absolute_rgb": total / float(samples) if samples > 0 else 0.0,
	}


func _check(condition: bool, code: String, detail: String) -> void:
	if not condition:
		_fail(code, detail)


func _fail(code: String, detail: String) -> void:
	_failed = true
	printerr("COSMETIC_VISUAL_PROOF_FAIL ", code, " ", detail)


func _finish(renderer: String) -> void:
	var records: Array[Dictionary] = []
	for capture in _captures:
		var record := capture.duplicate()
		record.erase("image")
		records.append(record)
	var report := {
		"schema": "roadstorm.cosmetic_damage.render_proof.v1",
		"status": "fail" if _failed else "pass",
		"engine_version": Engine.get_version_info(),
		"renderer": renderer,
		"viewport_size": [PROOF_SIZE.x, PROOF_SIZE.y],
		"captures": records,
		"source_sha256": Support.source_hashes(),
		"release_inclusion": false,
		"visual_approval": "not claimed",
		"limitations": [
			"Static isolated SubViewport proof, not live RaceWorld gameplay.",
			"Preparatory body/part assets remain release-excluded.",
			"Reset-with-active-debris demonstrates repair without deleting earlier fragments; after-expiry demonstrates natural removal.",
			"Four-car scale is a representative technical view, not readability acceptance.",
			"No four-view, performance, audio, sparks or visual approval claim.",
		],
	}
	var file := FileAccess.open(_output_dir.path_join("cosmetic-damage-proof.json"), FileAccess.WRITE)
	if file == null:
		printerr("COSMETIC_VISUAL_PROOF_FAIL report_write")
		quit(1)
		return
	file.store_string(JSON.stringify(report, "  ", false, true))
	file.close()
	print("COSMETIC_VISUAL_PROOF_IMAGES=", records.size(), " STATUS=", report["status"])
	quit(1 if _failed else 0)
