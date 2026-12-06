extends SceneTree
## Real-renderer course look gate (GL Compatibility, windowed).
##
## For each of the six catalogued courses it builds the course as RaceWorld
## does, instantiates it, renders three pre-declared stations into a 960x540
## SubViewport, then renders the same view again with flat class-mask
## materials (road red, shoulder green, everything else black) to measure road
## and shoulder pixels. The gate is evaluated in `_evaluate()`.
##
## Modes (`--mode=`):
## - `look` (default): `CourseSceneInstance.instantiate_with_look()` and the
##   course environment. When `src/course/course_look.gd` does not exist (a
##   pre-look source tree), the run records `course_look_unavailable` and
##   falls back to the unmaterialed path, which must fail the gate.
## - `unmaterialed`: in-tree negative control. `instantiate()` without a look
##   and RaceWorld's current graybox environment; it must fail the gate.
##
## Arguments: `--output-dir=DIR` (PNG captures and summary.json) and
## `--mode=look|unmaterialed`. Exit 0 = gate pass, 1 = gate fail, 2 = setup.
## Every node this script creates is freed before quitting.

const Common := preload("res://tools/course_look_lab/course_look_lab_common.gd")

const SUMMARY_SCHEMA := "roadstorm.course_look_lab.capture.v1"
const CAPTURE_SIZE := Vector2i(960, 540)
const MODE_LOOK := "look"
const MODE_UNMATERIALED := "unmaterialed"
const ROAD_PREFIX := "Road/"
const SHOULDER_PREFIX := "Shoulders/"
const DESCRIPTION_META := &"course_description_name"
const SETTLE_FRAMES := 3

var _output_dir := ""
var _requested_mode := MODE_LOOK
var _mode := MODE_LOOK
var _notes: Array[String] = []
var _viewport: SubViewport = null
var _camera: Camera3D = null
var _mask_environment: Environment = null
## Untyped: static functions of a script loaded at runtime are called dynamically.
var _course_look_script = null


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="):
			_output_dir = arg.trim_prefix("--output-dir=")
		elif arg.begins_with("--mode="):
			_requested_mode = arg.trim_prefix("--mode=")
	if _output_dir.is_empty() or not [MODE_LOOK, MODE_UNMATERIALED].has(_requested_mode):
		push_error("capture_course_look requires --output-dir=DIR and --mode=look|unmaterialed")
		quit(2)
		return
	if DirAccess.make_dir_recursive_absolute(_output_dir) != OK:
		push_error("cannot create output directory")
		quit(2)
		return
	_mode = _requested_mode
	if _mode == MODE_LOOK:
		if FileAccess.file_exists(Common.COURSE_LOOK_PATH):
			_course_look_script = load(Common.COURSE_LOOK_PATH)
		else:
			_notes.append("course_look_unavailable: %s is absent; captured unmaterialed" % Common.COURSE_LOOK_PATH)
			_mode = MODE_UNMATERIALED
	call_deferred("_run")


func _run() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "CourseLookCaptureViewport"
	_viewport.size = CAPTURE_SIZE
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	root.add_child(_viewport)
	_camera = Camera3D.new()
	_camera.fov = Common.CAMERA_FOV_DEG
	_camera.near = 0.1
	_camera.far = 4000.0
	_viewport.add_child(_camera)
	_camera.current = true
	_mask_environment = Environment.new()
	_mask_environment.background_mode = Environment.BG_COLOR
	_mask_environment.background_color = Color.BLACK
	_mask_environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	_mask_environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_mask_environment.fog_enabled = false

	var instance_script = load(Common.COURSE_SCENE_INSTANCE_PATH)
	var courses: Array = []
	var setup_failures: Array[String] = []
	for course_id in Common.COURSE_IDS:
		var course := await _capture_course(course_id, instance_script)
		if not str(course.get("setup_error", "")).is_empty():
			setup_failures.append(str(course["setup_error"]))
		courses.append(course)
	var summary := _evaluate(courses, setup_failures)
	var file := FileAccess.open(_output_dir.path_join("summary.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(summary, "  ", false, true))
		file.close()
	print("COURSE_LOOK_CAPTURE ", JSON.stringify({
		"schema": SUMMARY_SCHEMA, "mode": summary["mode"], "pass": summary["pass"],
		"failed_assertions": summary["failed_assertions"], "notes": summary["notes"],
	}))
	_viewport.queue_free()
	_viewport = null
	await process_frame
	if not setup_failures.is_empty():
		quit(2)
		return
	quit(0 if bool(summary["pass"]) else 1)


func _capture_course(p_course_id: String, p_instance_script: Variant) -> Dictionary:
	var record := {"course_id": p_course_id, "stations": [], "setup_error": ""}
	var built := Common.build_course(p_course_id)
	if not bool(built["ok"]):
		record["setup_error"] = str(built["error"])
		return record
	record["display_name"] = built["display_name"]
	record["length_m"] = built["length_m"]
	var scene: Object = built["scene"]
	var course_root: Node3D = null
	var environment: WorldEnvironment = null
	var sun: DirectionalLight3D = null
	if _mode == MODE_LOOK:
		var result: Dictionary = p_instance_script.instantiate_with_look(scene, p_course_id)
		if not bool(result.get("ok", false)):
			record["setup_error"] = "instantiate_with_look failed for %s: %s" % [p_course_id, str(result.get("error", ""))]
			return record
		course_root = result["root"]
		environment = result["environment"]
		sun = result["sun"]
		record["look"] = result["look"]
		var loaded: Dictionary = _course_look_script.load_look(p_course_id)
		record["look_document"] = (loaded["look"] as Object).call("to_dictionary")
		record["road_luminance_band"] = record["look_document"]["road_luminance_band"]
		record["palette_signature"] = Common.palette_signature(record["look_document"])
	else:
		var plain: Dictionary = p_instance_script.instantiate(scene)
		if not bool(plain.get("ok", false)):
			record["setup_error"] = "instantiate failed for %s: %s" % [p_course_id, str(plain.get("error", ""))]
			return record
		course_root = plain["root"]
		var graybox := _graybox_environment()
		environment = graybox["environment"]
		sun = graybox["sun"]
	record["scene_digest"] = _scene_digest(scene)
	# RaceWorld drops the course collision proxies; do the same so adding the
	# tree registers no physics bodies.
	for body in course_root.find_children("*", "StaticBody3D", true, false):
		body.get_parent().remove_child(body)
		body.free()
	_viewport.add_child(environment)
	_viewport.add_child(sun)
	_viewport.add_child(course_root)
	record["material_audit"] = _material_audit(course_root)
	var table: Variant = built["table"]
	var slug := p_course_id.trim_prefix("course.")
	for station in Common.STATIONS:
		_camera.global_transform = Common.camera_transform(table, station)
		var shaded := await _grab()
		var shaded_render := _render_info()
		var overrides := _apply_mask(course_root)
		var world_environment := environment.environment
		environment.environment = _mask_environment
		var mask := await _grab()
		environment.environment = world_environment
		_restore(overrides)
		var station_record := {"station": station["name"], "lap_fraction": station["lap_fraction"]}
		if shaded == null or mask == null:
			station_record["error"] = "empty capture"
			record["stations"].append(station_record)
			continue
		var base := "%s_%s_%s" % [_mode, slug, str(station["name"])]
		shaded.save_png(_output_dir.path_join(base + ".png"))
		mask.save_png(_output_dir.path_join(base + "_mask.png"))
		station_record["image"] = base + ".png"
		station_record["mask"] = base + "_mask.png"
		station_record["metrics"] = Common.measure(shaded, mask)
		station_record["draw_calls"] = _viewport.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
		)
		station_record["shaded_render"] = shaded_render
		record["stations"].append(station_record)
	_viewport.remove_child(course_root)
	_viewport.remove_child(environment)
	_viewport.remove_child(sun)
	course_root.free()
	environment.free()
	sun.free()
	return record


func _grab() -> Image:
	for _frame in range(SETTLE_FRAMES):
		await process_frame
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	if image == null or image.is_empty():
		return null
	return image


## Visible-pass counters of the last rendered frame (the shaded capture when
## read straight after it). Recorded, not gated.
func _render_info() -> Dictionary:
	var info := Viewport.RENDER_INFO_TYPE_VISIBLE
	return {
		"draw_calls": _viewport.get_render_info(info, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"triangles": _viewport.get_render_info(info, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
		"objects": _viewport.get_render_info(info, Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
	}


## Replaces every MeshInstance3D material with a flat unshaded class colour.
## Returns the previous overrides for `_restore()`.
func _apply_mask(p_root: Node) -> Array:
	var road := _flat(Color(1.0, 0.0, 0.0))
	var shoulder := _flat(Color(0.0, 1.0, 0.0))
	var other := _flat(Color(0.0, 0.0, 0.0))
	var saved: Array = []
	for node in p_root.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		saved.append([mesh_node, mesh_node.material_override])
		var name := _described_name(mesh_node)
		if name.begins_with(ROAD_PREFIX):
			mesh_node.material_override = road
		elif name.begins_with(SHOULDER_PREFIX):
			mesh_node.material_override = shoulder
		else:
			mesh_node.material_override = other
	return saved


func _restore(p_saved: Array) -> void:
	for entry in p_saved:
		(entry[0] as MeshInstance3D).material_override = entry[1]


func _flat(p_color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = p_color
	material.disable_fog = true
	return material


## Logical description name of the described ancestor of a mesh instance.
func _described_name(p_node: Node) -> String:
	var node := p_node
	while node != null:
		if node.has_meta(DESCRIPTION_META):
			return str(node.get_meta(DESCRIPTION_META))
		node = node.get_parent()
	return ""


## Visible MeshInstance3D nodes that would render with Godot's default
## material (no override and no surface material on any surface).
func _material_audit(p_root: Node) -> Dictionary:
	var visible := 0
	var defaulted := 0
	var examples: Array[String] = []
	for node in p_root.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		if not mesh_node.is_visible_in_tree() or mesh_node.mesh == null:
			continue
		visible += 1
		var uses_default := false
		for surface in range(mesh_node.mesh.get_surface_count()):
			if mesh_node.get_active_material(surface) == null:
				uses_default = true
		if uses_default:
			defaulted += 1
			if examples.size() < 5:
				examples.append(_described_name(mesh_node) + "/" + str(mesh_node.name))
	return {"visible_meshes": visible, "default_material_meshes": defaulted, "examples": examples}


func _scene_digest(p_scene: Object) -> String:
	return str(p_scene.get("digest"))


## Copy of RaceWorld's current graybox environment (owned by another job), so
## the unmaterialed control renders what the game renders today.
func _graybox_environment() -> Dictionary:
	var world_environment := WorldEnvironment.new()
	world_environment.name = "GrayboxEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("4d8bc4")
	sky_material.sky_horizon_color = Color("d6e9f4")
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("dce8f2")
	environment.ambient_light_energy = 0.65
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_environment.environment = environment
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.shadow_enabled = true
	return {"environment": world_environment, "sun": sun}


func _evaluate(p_courses: Array, p_setup_failures: Array[String]) -> Dictionary:
	var assertions: Array[Dictionary] = []
	for course in p_courses:
		var course_id := str(course["course_id"])
		var audit: Dictionary = course.get("material_audit", {})
		assertions.append(_assertion(
			"no_default_material", course_id, "",
			int(audit.get("visible_meshes", 0)) > 0 and int(audit.get("default_material_meshes", -1)) == 0,
			audit
		))
		var band: Variant = course.get("road_luminance_band")
		for station in course["stations"]:
			var label := str(station["station"])
			var metrics: Dictionary = station.get("metrics", {})
			if metrics.is_empty():
				assertions.append(_assertion("capture_present", course_id, label, false, {"error": station.get("error", "")}))
				continue
			assertions.append(_assertion(
				"bright_fraction_below_limit", course_id, label,
				float(metrics["bright_fraction"]) < Common.MAX_BRIGHT_FRACTION,
				{"bright_fraction": metrics["bright_fraction"], "limit": Common.MAX_BRIGHT_FRACTION}
			))
			var road_luma := float(metrics["road_mean_luma"])
			var enough_road := int(metrics["road_pixels"]) >= Common.MIN_ROAD_PIXELS
			assertions.append(_assertion(
				"road_luma_below_ceiling", course_id, label,
				enough_road and road_luma < Common.ROAD_LUMA_CEILING,
				{"road_mean_luma": road_luma, "road_pixels": metrics["road_pixels"], "ceiling": Common.ROAD_LUMA_CEILING}
			))
			var in_band := false
			if typeof(band) == TYPE_ARRAY and (band as Array).size() == 2:
				in_band = enough_road and road_luma >= float(band[0]) and road_luma <= float(band[1])
			assertions.append(_assertion(
				"road_luma_in_authored_band", course_id, label, in_band,
				{"road_mean_luma": road_luma, "band": band if band != null else "unauthored"}
			))
			var contrast := float(metrics["contrast_ratio_deuteranopia"])
			assertions.append(_assertion(
				"road_shoulder_deuteranopia_contrast", course_id, label,
				int(metrics["shoulder_pixels"]) >= Common.MIN_SHOULDER_PIXELS and contrast >= Common.MIN_DEUTERANOPIA_CONTRAST,
				{
					"contrast_ratio_deuteranopia": contrast,
					"contrast_ratio": metrics["contrast_ratio"],
					"shoulder_pixels": metrics["shoulder_pixels"],
					"minimum": Common.MIN_DEUTERANOPIA_CONTRAST,
				}
			))
	var pairs: Array = []
	for i in range(p_courses.size()):
		for j in range(i + 1, p_courses.size()):
			var a: Dictionary = p_courses[i]
			var b: Dictionary = p_courses[j]
			var pair := {"a": a["course_id"], "b": b["course_id"]}
			if a.has("palette_signature") and b.has("palette_signature"):
				pair["palette_distance"] = Common.palette_distance(a["palette_signature"], b["palette_signature"])
			else:
				pair["palette_distance"] = -1.0
			pair["image_distance"] = _image_distance(a, b)
			pairs.append(pair)
			assertions.append(_assertion(
				"pairwise_palette_distance", "%s|%s" % [a["course_id"], b["course_id"]], "",
				float(pair["palette_distance"]) >= Common.MIN_PALETTE_DISTANCE,
				{"palette_distance": pair["palette_distance"], "minimum": Common.MIN_PALETTE_DISTANCE}
			))
	var failed: Array[String] = []
	var failed_kinds := {}
	for assertion in assertions:
		if not bool(assertion["pass"]):
			failed.append("%s:%s:%s" % [assertion["name"], assertion["subject"], assertion["station"]])
			failed_kinds[assertion["name"]] = int(failed_kinds.get(assertion["name"], 0)) + 1
	for failure in p_setup_failures:
		failed.append("setup:" + failure)
	var rendering_method := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", ""))
	if RenderingServer.has_method("get_current_rendering_method"):
		rendering_method = str(RenderingServer.call("get_current_rendering_method"))
	var renderer_ok := rendering_method == "gl_compatibility" and DisplayServer.get_name() != "headless"
	if not renderer_ok:
		failed.append("renderer:%s:%s" % [rendering_method, DisplayServer.get_name()])
	return {
		"schema": SUMMARY_SCHEMA,
		"requested_mode": _requested_mode,
		"mode": _mode,
		"pass": failed.is_empty() and p_setup_failures.is_empty(),
		"notes": _notes,
		"renderer": {
			"rendering_method": rendering_method,
			"display_server": DisplayServer.get_name(),
			"adapter": RenderingServer.get_video_adapter_name(),
			"vendor": RenderingServer.get_video_adapter_vendor(),
			"engine": Engine.get_version_info()["string"],
		},
		"thresholds": {
			"bright_luma": Common.BRIGHT_LUMA,
			"max_bright_fraction": Common.MAX_BRIGHT_FRACTION,
			"road_luma_ceiling": Common.ROAD_LUMA_CEILING,
			"min_deuteranopia_contrast": Common.MIN_DEUTERANOPIA_CONTRAST,
			"min_palette_distance": Common.MIN_PALETTE_DISTANCE,
			"min_road_pixels": Common.MIN_ROAD_PIXELS,
			"min_shoulder_pixels": Common.MIN_SHOULDER_PIXELS,
		},
		"capture_size": [CAPTURE_SIZE.x, CAPTURE_SIZE.y],
		"courses": p_courses,
		"pairs": pairs,
		"assertions": assertions,
		"assertion_count": assertions.size(),
		"failed_assertions": failed,
		"failed_kinds": failed_kinds,
	}


func _image_distance(p_a: Dictionary, p_b: Dictionary) -> float:
	var mean_a: Variant = _mean_course_oklab(p_a)
	var mean_b: Variant = _mean_course_oklab(p_b)
	if mean_a == null or mean_b == null:
		return -1.0
	return (mean_a as Vector3).distance_to(mean_b as Vector3)


func _mean_course_oklab(p_course: Dictionary) -> Variant:
	var total := Vector3.ZERO
	var count := 0
	for station in p_course["stations"]:
		if not station.has("metrics"):
			continue
		var lab: Array = station["metrics"]["mean_oklab"]
		total += Vector3(lab[0], lab[1], lab[2])
		count += 1
	if count == 0:
		return null
	return total / float(count)


func _assertion(p_name: String, p_subject: String, p_station: String, p_pass: bool, p_detail: Dictionary) -> Dictionary:
	return {"name": p_name, "subject": p_subject, "station": p_station, "pass": p_pass, "detail": p_detail}
