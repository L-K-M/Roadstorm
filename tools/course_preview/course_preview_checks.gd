class_name CoursePreviewChecks
extends RefCounted
## Focused checks for the bounded course-preview slice.
##
## The checks build the committed lab fixtures through the real road pipeline,
## generate the preview artifact set, then independently verify the exported
## data, the rendered PNG bytes, the manifest hashes and the deliberate
## refusals. They make no M2.6 acceptance claim.

const CoursePreviewLabData := preload(
	"res://tools/course_preview/course_preview_lab_data.gd"
)
const CoursePreviewFlythrough := preload(
	"res://tools/course_preview/course_preview_flythrough.gd"
)
const CoursePreviewMinimap := preload(
	"res://tools/course_preview/course_preview_minimap.gd"
)
const CoursePreviewTurntable := preload(
	"res://tools/course_preview/course_preview_turntable.gd"
)
const CoursePreviewRaster := preload(
	"res://tools/course_preview/course_preview_raster.gd"
)
const CoursePreviewManifest := preload(
	"res://tools/course_preview/course_preview_manifest.gd"
)
const CoursePreviewGenerator := preload(
	"res://tools/course_preview/course_preview_generator.gd"
)
const CoursePreviewUtil := preload("res://tools/course_preview/course_preview_util.gd")

const SUMMARY_SCHEMA := "roadstorm.course_preview_lab.summary.v1"
const EXPECTED_ARTIFACT_COUNT := 35
const EXPECTED_MANIFEST_ARTIFACT_COUNT := 34
const EXPECTED_FRAMES_PER_CASE := 6
const EXPECTED_POSE_COUNT := 32
const EXPECTED_MINIMAP_POINTS := 256
const EXPECTED_MINIMAP_SIZE := 512
const FRAME_TOLERANCE := 0.0001
const FRAME_BACKGROUND := Color8(36, 42, 54)
const MINIMAP_BACKGROUND := Color8(18, 20, 24)


class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(p_condition: bool, p_message: String) -> void:
		checks += 1
		if not p_condition:
			failures.append(p_message)

	func equal(p_actual: Variant, p_expected: Variant, p_message: String) -> void:
		checks += 1
		if p_actual != p_expected:
			failures.append(
				"%s (got %s expected %s)" % [p_message, str(p_actual), str(p_expected)]
			)

	func close(p_actual: float, p_expected: float, p_tolerance: float, p_message: String) -> void:
		checks += 1
		if absf(p_actual - p_expected) > p_tolerance:
			failures.append(
				"%s (got %.9f expected %.9f tol %.9f)"
				% [p_message, p_actual, p_expected, p_tolerance]
			)

	func vector_close(
		p_actual: Vector3, p_expected: Vector3, p_tolerance: float, p_message: String
	) -> void:
		checks += 1
		if p_actual.distance_to(p_expected) > p_tolerance:
			failures.append(
				"%s (got %s expected %s tol %.9f)"
				% [p_message, str(p_actual), str(p_expected), p_tolerance]
			)

	func accepts(p_result: Dictionary, p_message: String) -> Variant:
		checks += 1
		if not bool(p_result.get("ok", false)):
			failures.append(
				"%s: expected acceptance, got %s (%s)" % [
					p_message,
					str(p_result.get("code_name", "missing")),
					str(p_result.get("error", "missing error")),
				]
			)
			return null
		return p_result

	func refuses(
		p_result: Dictionary, p_expected_code_name: String, p_message: String
	) -> void:
		checks += 1
		if bool(p_result.get("ok", true)):
			failures.append(p_message + ": expected a refusal, got ok")
			return
		checks += 1
		if str(p_result.get("code_name", "")) != p_expected_code_name:
			failures.append(
				"%s: expected refusal %s, got %s (%s)" % [
					p_message,
					p_expected_code_name,
					str(p_result.get("code_name", "missing")),
					str(p_result.get("error", "")),
				]
			)

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}


var cases_run := 0
var total_checks := 0
var total_failures := 0
var _generated: Dictionary = {}
var _lab_cases: Array = []


func run_all(p_out_dir: String) -> Dictionary:
	var case_records: Array = []
	var generated := CoursePreviewGenerator.generate(p_out_dir)
	_generated = generated

	var lab := CoursePreviewLabData.build_all()
	if lab["ok"]:
		_lab_cases = lab["cases"]

	if not generated["ok"]:
		var failure_case := Case.new()
		failure_case.name = "generation"
		failure_case.check(false, "artifact generation failed: %s" % str(generated.get("error", "")))
		for failure in generated.get("failures", []):
			failure_case.check(false, str(failure))
		case_records.append(failure_case.result())
		return _summary(case_records)

	case_records.append(_check_generation_and_files(generated))
	case_records.append(_check_open_straight_path(generated))
	case_records.append(_check_open_banked_bend_path(generated))
	case_records.append(_check_closed_rounded_path(generated))
	case_records.append(_check_minimap_data(generated))
	case_records.append(_check_minimap_png(generated))
	case_records.append(_check_flythrough_frames(generated))
	case_records.append(_check_contact_sheets(generated))
	case_records.append(_check_turntable(generated))
	case_records.append(_check_manifest(generated))
	case_records.append(_check_invalid_input_refusals(generated))
	case_records.append(_check_determinism_repeat(p_out_dir, generated))
	return _summary(case_records)


# --- Generation and file checks ----------------------------------------------


func _check_generation_and_files(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "generation_and_files"
	c.check(bool(p_generated["ok"]), "generator reported success")
	var failures: Array = p_generated.get("failures", [])
	c.equal(failures.size(), 0, "generator reported no failures")
	var files: Array = p_generated.get("files", [])
	c.equal(files.size(), EXPECTED_ARTIFACT_COUNT, "generated file count")
	var case_results: Array = p_generated.get("case_results", [])
	c.equal(case_results.size(), 3, "generated case count")
	for record in files:
		var path := str(record["path"])
		c.check(CoursePreviewUtil.file_exists(path), "file exists: %s" % path)
		c.check(
			not str(record["sha256"]).is_empty(),
			"file hash present: %s" % path
		)
		c.check(int(record["byte_count"]) > 0, "file non-empty: %s" % path)
		c.equal(
			CoursePreviewUtil.sha256_file(path),
			str(record["sha256"]),
			"file hash matches recorded hash: %s" % path
		)
	for result in case_results:
		c.check(int(result["frame_count"]) > 0, "case frame count positive: %s" % result["case_id"])
		c.check(int(result["chunk_count"]) > 0, "case chunk count positive: %s" % result["case_id"])
		c.check(int(result["triangle_count"]) > 0, "case triangle count positive: %s" % result["case_id"])
		c.check(int(result["gate_count"]) > 0, "case gate count positive: %s" % result["case_id"])
		c.equal(int(result["pose_count"]), EXPECTED_POSE_COUNT, "case pose count")
		c.equal(
			int(result["rendered_frame_count"]),
			EXPECTED_FRAMES_PER_CASE,
			"case rendered frame count"
		)
		c.check(float(result["total_length_m"]) > 0.0, "case length positive: %s" % result["case_id"])
	c.measurements["file_count"] = files.size()
	c.measurements["case_count"] = case_results.size()
	return c.result()


# --- Flythrough path checks --------------------------------------------------


func _check_open_straight_path(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "open_straight_flythrough_path"
	var case_result := _case_result(p_generated, "open_straight")
	if case_result.is_empty():
		c.check(false, "open_straight case result missing")
		return c.result()
	var path_data := _read_json(_path_in_out(p_generated, "flythrough_open_straight.json"))
	if not path_data["ok"]:
		c.check(false, "flythrough_open_straight.json reads back")
		return c.result()
	var data: Dictionary = path_data["value"]
	c.equal(str(data.get("schema", "")), CoursePreviewFlythrough.RESULT_SCHEMA, "path schema")
	c.equal(bool(data.get("closed", true)), false, "open table is not closed")
	c.equal(int(data.get("pose_count", 0)), EXPECTED_POSE_COUNT, "path pose count")
	var poses: Array = data.get("poses", [])
	c.equal(poses.size(), EXPECTED_POSE_COUNT, "path pose array size")
	var previous_station := -INF
	for index in range(poses.size()):
		var pose: Dictionary = poses[index]
		var station := float(pose["station_s"])
		c.check(station > previous_station, "station %d increases" % index)
		previous_station = station
		var position: Vector3 = _array_to_vector3(pose["position"])
		var road_position: Vector3 = _array_to_vector3(pose["road_position"])
		var road_up: Vector3 = _array_to_vector3(pose["road_up"])
		var forward: Vector3 = _array_to_vector3(pose["forward"])
		var look_target: Vector3 = _array_to_vector3(pose["look_target"])
		c.check(CoursePreviewUtil.is_finite_vector3(position), "pose %d position finite" % index)
		c.close(
			(position - road_position).length(),
			float(pose["camera_height_m"]),
			0.001,
			"pose %d camera height" % index
		)
		c.check(
			(position - road_position).normalized().dot(road_up) > 0.99,
			"pose %d camera above road" % index
		)
		c.check(
			forward.dot(look_target - position) > 0.99 * (look_target - position).length(),
			"pose %d looks at its target" % index
		)
		var determinant := Basis(
			_array_to_vector3(pose["right"]),
			_array_to_vector3(pose["up"]),
			-forward
		).determinant()
		c.close(determinant, 1.0, FRAME_TOLERANCE, "pose %d camera basis right-handed" % index)
	if poses.size() >= 2:
		c.close(float((poses[0] as Dictionary)["station_s"]), 0.0, 1.0e-9, "first station is zero")
		c.close(
			float((poses[poses.size() - 1] as Dictionary)["station_s"]),
			float(data["total_length_m"]),
			1.0e-9,
			"last station is total length"
		)
	var rebuilt := CoursePreviewFlythrough.build_path(
		_frame_table("open_straight"), CoursePreviewGenerator.FLYTHROUGH_OPTIONS
	)
	if c.accepts(rebuilt, "flythrough rebuild") != null:
		c.equal(
			CoursePreviewUtil.canonical_json(rebuilt["path"].to_dictionary()),
			_course_preview_file_text(_path_in_out(p_generated, "flythrough_open_straight.json")),
			"flythrough rebuild matches exported bytes"
		)
	return c.result()


func _check_open_banked_bend_path(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "open_banked_bend_flythrough_path"
	var path_data := _read_json(_path_in_out(p_generated, "flythrough_open_banked_bend.json"))
	if not path_data["ok"]:
		c.check(false, "flythrough_open_banked_bend.json reads back")
		return c.result()
	var data: Dictionary = path_data["value"]
	var poses: Array = data.get("poses", [])
	c.equal(poses.size(), EXPECTED_POSE_COUNT, "banked bend pose count")
	var max_bank := 0.0
	var max_bank_index := -1
	for index in range(poses.size()):
		var bank := absf(float((poses[index] as Dictionary)["road_bank_deg"]))
		if bank > max_bank:
			max_bank = bank
			max_bank_index = index
	c.check(max_bank > 1.0, "banked bend carries authored bank")
	if max_bank_index >= 0:
		var pose: Dictionary = poses[max_bank_index]
		var road_up: Vector3 = _array_to_vector3(pose["road_up"])
		c.check(
			road_up.dot(Vector3.UP) < 0.999,
			"banked road up tilts away from world up"
		)
		c.close(
			road_up.length(),
			1.0,
			FRAME_TOLERANCE,
			"banked road up stays unit length"
		)
	c.measurements["max_bank_deg"] = max_bank
	return c.result()


func _check_closed_rounded_path(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "closed_rounded_flythrough_path"
	var path_data := _read_json(_path_in_out(p_generated, "flythrough_closed_rounded.json"))
	if not path_data["ok"]:
		c.check(false, "flythrough_closed_rounded.json reads back")
		return c.result()
	var data: Dictionary = path_data["value"]
	c.equal(bool(data.get("closed", false)), true, "closed table is closed")
	var poses: Array = data.get("poses", [])
	c.equal(poses.size(), EXPECTED_POSE_COUNT, "closed pose count")
	if poses.size() >= 2:
		var first: Dictionary = poses[0]
		var last: Dictionary = poses[poses.size() - 1]
		c.vector_close(
			_array_to_vector3(first["position"]),
			_array_to_vector3(last["position"]),
			0.5,
			"closed camera path starts and ends together"
		)
		c.check(
			(_array_to_vector3(first["forward"]) as Vector3).dot(
				_array_to_vector3(last["forward"])
			) > 0.99,
			"closed camera forward is continuous at the seam"
		)
		c.close(
			float(first["station_s"]),
			0.0,
			1.0e-9,
			"closed first station is zero"
		)
		c.close(
			float(last["station_s"]),
			float(data["total_length_m"]),
			1.0e-9,
			"closed last station is total length"
		)
	return c.result()


# --- Minimap checks ----------------------------------------------------------


func _check_minimap_data(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "minimap_data"
	for case_id in ["open_straight", "open_banked_bend", "closed_rounded"]:
		var minimap_data := _read_json(_path_in_out(p_generated, "minimap_%s.json" % case_id))
		if not minimap_data["ok"]:
			c.check(false, "%s minimap JSON reads back" % case_id)
			continue
		var data: Dictionary = minimap_data["value"]
		c.equal(str(data.get("schema", "")), CoursePreviewMinimap.RESULT_SCHEMA, "%s minimap schema" % case_id)
		c.equal(int(data.get("image_width", 0)), EXPECTED_MINIMAP_SIZE, "%s minimap width" % case_id)
		c.equal(int(data.get("image_height", 0)), EXPECTED_MINIMAP_SIZE, "%s minimap height" % case_id)
		var points: Array = data.get("points", [])
		c.equal(points.size(), EXPECTED_MINIMAP_POINTS, "%s minimap point count" % case_id)
		var bounds: Dictionary = data.get("bounds", {})
		var all_inside := true
		for point in points:
			if float(point["image_x"]) < 0.0 or float(point["image_x"]) > float(data["image_width"]):
				all_inside = false
			if float(point["image_y"]) < 0.0 or float(point["image_y"]) > float(data["image_height"]):
				all_inside = false
		c.check(all_inside, "%s minimap points stay inside the image" % case_id)
		var gates: Array = data.get("gates", [])
		c.check(gates.size() > 0, "%s minimap has gates" % case_id)
		var previous_gate_station := -INF
		var ticks_nonzero := true
		for gate in gates:
			if float(gate["station_s"]) <= previous_gate_station:
				c.check(false, "%s gate stations increase" % case_id)
			previous_gate_station = float(gate["station_s"])
			var tick_dx := float(gate["tick_end_image_x"]) - float(gate["tick_start_image_x"])
			var tick_dy := float(gate["tick_end_image_y"]) - float(gate["tick_start_image_y"])
			if sqrt(tick_dx * tick_dx + tick_dy * tick_dy) <= 0.0:
				ticks_nonzero = false
		c.check(ticks_nonzero, "%s minimap gate ticks are non-zero" % case_id)
		if case_id == "closed_rounded" and points.size() >= 2:
			var first: Dictionary = points[0]
			var last: Dictionary = points[points.size() - 1]
			c.close(
				sqrt(
					pow(float(first["image_x"]) - float(last["image_x"]), 2.0)
					+ pow(float(first["image_y"]) - float(last["image_y"]), 2.0)
				),
				0.0,
				2.0,
				"closed minimap starts and ends at the same pixel"
			)
		var rebuilt := CoursePreviewMinimap.build_minimap(
			_frame_table(case_id), _progress(case_id), CoursePreviewGenerator.MINIMAP_OPTIONS
		)
		if c.accepts(rebuilt, "%s minimap rebuild" % case_id) != null:
			c.equal(
				CoursePreviewUtil.canonical_json(rebuilt["minimap"].to_dictionary()),
				_course_preview_file_text(_path_in_out(p_generated, "minimap_%s.json" % case_id)),
				"%s minimap rebuild matches exported bytes" % case_id
			)
	return c.result()


func _check_minimap_png(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "minimap_png"
	for case_id in ["open_straight", "open_banked_bend", "closed_rounded"]:
		var file_path := _path_in_out(p_generated, "minimap_%s.png" % case_id)
		var file_hash := CoursePreviewUtil.sha256_file(file_path)
		c.check(not file_hash.is_empty(), "%s minimap PNG exists" % case_id)
		var rebuilt := CoursePreviewMinimap.build_minimap(
			_frame_table(case_id), _progress(case_id), CoursePreviewGenerator.MINIMAP_OPTIONS
		)
		if c.accepts(rebuilt, "%s minimap PNG rebuild" % case_id) == null:
			continue
		var rendered := CoursePreviewRaster.render_minimap_image(rebuilt["minimap"], {})
		if c.accepts(rendered, "%s minimap PNG render" % case_id) == null:
			continue
		var image: Image = rendered["image"]
		c.equal(image.get_width(), EXPECTED_MINIMAP_SIZE, "%s minimap PNG width" % case_id)
		c.equal(image.get_height(), EXPECTED_MINIMAP_SIZE, "%s minimap PNG height" % case_id)
		c.check(
			CoursePreviewUtil.non_background_count(image, MINIMAP_BACKGROUND) > 0,
			"%s minimap PNG is not blank" % case_id
		)
		c.equal(
			CoursePreviewUtil.sha256_bytes(CoursePreviewUtil.image_png_bytes(image)),
			file_hash,
			"%s minimap PNG is byte-deterministic" % case_id
		)
	return c.result()


# --- Frame and contact-sheet checks ------------------------------------------


func _check_flythrough_frames(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "flythrough_frames"
	for case_id in ["open_straight", "open_banked_bend", "closed_rounded"]:
		var path := CoursePreviewFlythrough.build_path(
			_frame_table(case_id), CoursePreviewGenerator.FLYTHROUGH_OPTIONS
		)
		if c.accepts(path, "%s frame path rebuild" % case_id) == null:
			continue
		var rendered := CoursePreviewRaster.render_flythrough(
			_bake(case_id), path["path"], CoursePreviewGenerator.FRAME_OPTIONS
		)
		if c.accepts(rendered, "%s frame render rebuild" % case_id) == null:
			continue
		var frames = rendered["rendered"]
		c.equal(frames.frame_count, EXPECTED_FRAMES_PER_CASE, "%s frame count" % case_id)
		c.equal(frames.width, 640, "%s frame width" % case_id)
		c.equal(frames.height, 360, "%s frame height" % case_id)
		c.check(frames.triangle_count > 0, "%s render has triangles" % case_id)
		for frame_index in range(frames.frame_count):
			var file_path := _path_in_out(
				p_generated, "flythrough_%s_frame_%03d.png" % [case_id, frame_index]
			)
			var file_hash := CoursePreviewUtil.sha256_file(file_path)
			c.check(not file_hash.is_empty(), "%s frame %d exists" % [case_id, frame_index])
			var image: Image = frames.frames[frame_index]
			c.check(
				CoursePreviewUtil.non_background_count(image, FRAME_BACKGROUND) > 0,
				"%s frame %d is not blank" % [case_id, frame_index]
			)
			c.equal(
				CoursePreviewUtil.sha256_bytes(CoursePreviewUtil.image_png_bytes(image)),
				file_hash,
				"%s frame %d is byte-deterministic" % [case_id, frame_index]
			)
	return c.result()


func _check_contact_sheets(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "contact_sheets"
	for case_id in ["open_straight", "open_banked_bend", "closed_rounded"]:
		var file_path := _path_in_out(p_generated, "contact_sheet_%s.png" % case_id)
		var file_hash := CoursePreviewUtil.sha256_file(file_path)
		c.check(not file_hash.is_empty(), "%s contact sheet exists" % case_id)
		var path := CoursePreviewFlythrough.build_path(
			_frame_table(case_id), CoursePreviewGenerator.FLYTHROUGH_OPTIONS
		)
		var rendered := CoursePreviewRaster.render_flythrough(
			_bake(case_id), path["path"], CoursePreviewGenerator.FRAME_OPTIONS
		)
		if c.accepts(rendered, "%s contact sheet frame rebuild" % case_id) == null:
			continue
		var sheet := CoursePreviewRaster.render_contact_sheet(
			rendered["rendered"].frames, CoursePreviewGenerator.CONTACT_OPTIONS
		)
		if c.accepts(sheet, "%s contact sheet render" % case_id) == null:
			continue
		var image: Image = sheet["image"]
		c.equal(image.get_width(), 960, "%s contact sheet width" % case_id)
		c.equal(image.get_height(), 360, "%s contact sheet height" % case_id)
		c.check(
			CoursePreviewUtil.non_background_count(image, FRAME_BACKGROUND) > 0,
			"%s contact sheet is not blank" % case_id
		)
		c.equal(
			CoursePreviewUtil.sha256_bytes(CoursePreviewUtil.image_png_bytes(image)),
			file_hash,
			"%s contact sheet is byte-deterministic" % case_id
		)
	return c.result()


# --- Turntable checks --------------------------------------------------------


func _check_turntable(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "turntable"
	var turntable_data := _read_json(_path_in_out(p_generated, "turntable_car_preview_placeholder.json"))
	if not turntable_data["ok"]:
		c.check(false, "turntable JSON reads back")
		return c.result()
	var data: Dictionary = turntable_data["value"]
	c.equal(str(data.get("schema", "")), CoursePreviewTurntable.RESULT_SCHEMA, "turntable schema")
	c.equal(int(data.get("pose_count", 0)), 24, "default turntable pose count")
	var poses: Array = data.get("poses", [])
	c.equal(poses.size(), 24, "turntable pose array size")
	var previous_yaw := -INF
	for index in range(poses.size()):
		var pose: Dictionary = poses[index]
		var yaw := float(pose["yaw_deg"])
		c.check(yaw > previous_yaw, "turntable yaw %d increases" % index)
		previous_yaw = yaw
		c.check(
			CoursePreviewUtil.is_finite_vector3(_array_to_vector3(pose["camera_position"])),
			"turntable camera position %d finite" % index
		)
		c.check(
			CoursePreviewUtil.is_finite_vector3(_array_to_vector3(pose["car_forward"])),
			"turntable car forward %d finite" % index
		)
	if poses.size() >= 2:
		c.close(float((poses[0] as Dictionary)["yaw_deg"]), 0.0, 1.0e-9, "first turntable yaw is zero")
		c.close(
			float((poses[poses.size() - 1] as Dictionary)["yaw_deg"]),
			345.0,
			1.0e-9,
			"last turntable yaw completes the bounded sequence"
		)
	c.close(
		float(data.get("radius_m", 0.0)),
		0.5 * sqrt(pow(4.2, 2.0) + pow(1.9, 2.0)),
		1.0e-9,
		"turntable framing radius"
	)
	var definition := {
		"car_id": "car.preview_placeholder",
		"revision": "0.1.0",
		"length_m": 4.2,
		"width_m": 1.9,
		"height_m": 1.4,
		"wheelbase_m": 2.6,
	}
	var rebuilt := CoursePreviewTurntable.build_turntable(definition, {})
	if c.accepts(rebuilt, "turntable rebuild") != null:
		c.equal(
			CoursePreviewUtil.canonical_json(rebuilt["turntable"].to_dictionary()),
			_course_preview_file_text(_path_in_out(p_generated, "turntable_car_preview_placeholder.json")),
			"turntable rebuild matches exported bytes"
		)
	var custom := CoursePreviewTurntable.build_turntable(
		definition, {CoursePreviewTurntable.OPTION_POSE_COUNT: 12}
	)
	if c.accepts(custom, "turntable custom pose count") != null:
		c.equal(custom["turntable"].pose_count, 12, "custom turntable pose count")
		c.close(
			float(custom["turntable"].poses[1]["yaw_deg"]),
			30.0,
			1.0e-9,
			"custom turntable yaw step"
		)
	return c.result()


# --- Manifest checks ---------------------------------------------------------


func _check_manifest(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "manifest_fragment"
	var manifest_data := _read_json(str(p_generated.get("manifest_path", "")))
	if not manifest_data["ok"]:
		c.check(false, "manifest fragment reads back")
		return c.result()
	var data: Dictionary = manifest_data["value"]
	c.equal(
		str(data.get("schema", "")),
		CoursePreviewManifest.RESULT_SCHEMA,
		"manifest fragment schema"
	)
	c.equal(
		int(data["counts"]["artifact_count"]),
		EXPECTED_MANIFEST_ARTIFACT_COUNT,
		"manifest artifact count"
	)
	c.check(
		int(data["counts"]["source_count"]) >= 4,
		"manifest records every source"
	)
	c.check(
		(data.get("limitations", []) as Array).size() > 0,
		"manifest records limitations"
	)
	var artifacts: Array = data.get("artifacts", [])
	c.equal(artifacts.size(), EXPECTED_MANIFEST_ARTIFACT_COUNT, "manifest artifact array size")
	c.equal(str(data.get("base_dir", "")), ".", "manifest base_dir is the fragment directory")
	var out_dir := str(p_generated.get("out_dir", ""))
	var source_paths := {}
	for source in data.get("sources", []):
		var source_path := str(source["path"])
		source_paths[source_path] = str(source["sha256"])
		var resolved_source := CoursePreviewUtil.resolve_path(source_path, out_dir)
		c.check(
			CoursePreviewUtil.sha256_file(resolved_source) == str(source["sha256"]),
			"manifest source hash matches: %s" % source_path
		)
	for artifact in artifacts:
		var artifact_path := str(artifact["path"])
		var resolved_artifact := CoursePreviewUtil.resolve_path(artifact_path, out_dir)
		c.equal(
			CoursePreviewUtil.sha256_file(resolved_artifact),
			str(artifact["sha256"]),
			"manifest artifact hash matches: %s" % artifact_path
		)
		for source in artifact.get("sources", []):
			c.equal(
				str(source["sha256"]),
				source_paths.get(str(source["path"]), ""),
				"artifact source hash resolves: %s" % str(source["path"])
			)
			var resolved_entry := CoursePreviewUtil.resolve_path(str(source["path"]), out_dir)
			c.equal(
				CoursePreviewUtil.sha256_file(resolved_entry),
				str(source["sha256"]),
				"artifact source file hash matches: %s" % str(source["path"])
			)
	return c.result()


# --- Refusal checks ----------------------------------------------------------


func _check_invalid_input_refusals(p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "invalid_input_refusals"
	c.refuses(
		CoursePreviewFlythrough.build_path({}),
		"bad_table",
		"flythrough refuses a non-table"
	)
	c.refuses(
		CoursePreviewFlythrough.build_path(_frame_table("open_straight"), {"nonsense": 1}),
		"bad_options",
		"flythrough refuses an unknown option"
	)
	c.refuses(
		CoursePreviewFlythrough.build_path(
			_frame_table("open_straight"), {CoursePreviewFlythrough.OPTION_POSE_COUNT: 1}
		),
		"bad_options",
		"flythrough refuses a one-pose path"
	)
	c.refuses(
		CoursePreviewMinimap.build_minimap({}, _progress("open_straight")),
		"bad_table",
		"minimap refuses a non-table"
	)
	c.refuses(
		CoursePreviewMinimap.build_minimap(
			_frame_table("open_straight"), _progress("closed_rounded")
		),
		"course_mismatch",
		"minimap refuses a progress result from another course"
	)
	c.refuses(
		CoursePreviewTurntable.build_turntable({"car_id": "x"}),
		"bad_definition",
		"turntable refuses an incomplete definition"
	)
	c.refuses(
		CoursePreviewTurntable.build_turntable(
			{
				"car_id": "car.preview_placeholder",
				"revision": "0.1.0",
				"length_m": 4.2,
				"width_m": 1.9,
				"height_m": 1.4,
			},
			{"nonsense": 1},
		),
		"bad_options",
		"turntable refuses an unknown option"
	)
	c.refuses(
		CoursePreviewRaster.render_flythrough({}, _path("open_straight")),
		"bad_bake",
		"raster refuses a non-bake"
	)
	c.refuses(
		CoursePreviewRaster.render_flythrough(
			_bake("open_straight"), _path("open_banked_bend"), {}
		),
		"course_mismatch",
		"raster refuses a bake/path course mismatch"
	)
	c.refuses(
		CoursePreviewRaster.render_flythrough(
			_bake("open_straight"),
			_path("open_straight"),
			{CoursePreviewRaster.OPTION_WIDTH: 8},
		),
		"bad_options",
		"raster refuses an out-of-range image width"
	)
	c.refuses(
		CoursePreviewManifest.build_fragment(
			"course_preview_lab",
			"0.1.0",
			[],
			[{"artifact_id": "x", "path": "/nonexistent/artifact.png", "kind": "png"}],
			{},
		),
		"artifact_missing",
		"manifest refuses a missing artifact"
	)
	return c.result()


# --- Determinism -------------------------------------------------------------


func _check_determinism_repeat(p_out_dir: String, p_generated: Dictionary) -> Dictionary:
	var c := Case.new()
	c.name = "determinism_repeat"
	var repeat_dir := p_out_dir.path_join("determinism_repeat")
	var repeated := CoursePreviewGenerator.generate(repeat_dir)
	if not repeated["ok"]:
		c.check(false, "repeat generation succeeded")
		return c.result()
	var original_files: Dictionary = {}
	for record in p_generated.get("files", []):
		original_files[str(record["path"])] = str(record["sha256"])
	var repeat_files: Dictionary = {}
	for record in repeated.get("files", []):
		repeat_files[str(record["path"])] = str(record["sha256"])
	c.equal(
		original_files.size(),
		repeat_files.size(),
		"repeat generation produced the same file count"
	)
	var compared := 0
	for path in original_files:
		var repeat_path := str(path).replace(p_out_dir, repeat_dir)
		if not repeat_files.has(repeat_path):
			c.check(false, "repeat file present: %s" % repeat_path)
			continue
		compared += 1
		c.equal(
			original_files[path],
			repeat_files[repeat_path],
			"repeat file hash matches: %s" % str(path.get_file())
		)
	if not CoursePreviewUtil.remove_directory_recursive(repeat_dir):
		c.check(false, "repeat scratch directory removed")
	c.measurements["repeat_files_compared"] = compared
	return c.result()


# --- Summary and helpers -----------------------------------------------------


func _summary(p_case_records: Array) -> Dictionary:
	cases_run = p_case_records.size()
	total_checks = 0
	total_failures = 0
	var cases_passed := 0
	for record in p_case_records:
		total_checks += int(record["checks"])
		total_failures += int(record["checks_failed"])
		if bool(record["pass"]):
			cases_passed += 1
	var artifacts: Array = _generated.get("artifacts", [])
	var files: Array = _generated.get("files", [])
	var out := {
		"schema": SUMMARY_SCHEMA,
		"cases": cases_run,
		"cases_passed": cases_passed,
		"checks": total_checks,
		"checks_failed": total_failures,
		"pass": total_failures == 0 and cases_passed == cases_run,
		"artifact_count": artifacts.size(),
		"file_count": files.size(),
		"cases_detail": p_case_records,
	}
	if not _generated.is_empty():
		out["generator_failures"] = _generated.get("failures", [])
		out["out_dir"] = _generated.get("out_dir", "")
		out["manifest_path"] = _generated.get("manifest_path", "")
	return out


func _case_result(p_generated: Dictionary, p_case_id: String) -> Dictionary:
	for record in p_generated.get("case_results", []):
		if str(record["case_id"]) == p_case_id:
			return record
	return {}


func _path_in_out(p_generated: Dictionary, p_file_name: String) -> String:
	return str(p_generated.get("out_dir", "")).path_join(p_file_name)


func _read_json(p_path: String) -> Dictionary:
	return CoursePreviewUtil.read_json_file(p_path)


static func _course_preview_file_text(p_path: String) -> String:
	if not CoursePreviewUtil.file_exists(p_path):
		return ""
	return FileAccess.get_file_as_string(p_path)


func _frame_table(p_case_id: String):
	for course_case in _lab_cases:
		if str(course_case.case_id) == p_case_id:
			return course_case.frame_table
	return null


func _progress(p_case_id: String):
	for course_case in _lab_cases:
		if str(course_case.case_id) == p_case_id:
			return course_case.progress
	return null


func _bake(p_case_id: String):
	for course_case in _lab_cases:
		if str(course_case.case_id) == p_case_id:
			return course_case.bake
	return null


func _path(p_case_id: String):
	var built := CoursePreviewFlythrough.build_path(
		_frame_table(p_case_id), CoursePreviewGenerator.FLYTHROUGH_OPTIONS
	)
	if not built["ok"]:
		return null
	return built["path"]


static func _array_to_vector3(p_value: Variant) -> Vector3:
	if typeof(p_value) != TYPE_ARRAY or (p_value as Array).size() != 3:
		return Vector3.ZERO
	var values: Array = p_value
	return Vector3(float(values[0]), float(values[1]), float(values[2]))
