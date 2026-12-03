extends SceneTree
## Headless proof for the isolated body-only car paint method.

const CarLivery := preload("res://src/presentation/car_livery.gd")
const CourseLook := preload("res://src/course/course_look.gd")
const EXPECTED_ENGINE := "4.7.2.stable.official.ed1daf0bf"
const SUMMARY_SCHEMA := "roadstorm.car_livery_lab.summary.v1"
const REQUESTED_CONTRAST := 3.0
const COURSE_IDS := [
	"course.riviera_run", "course.alpine_switchback", "course.emerald_rally",
	"course.canyon_voltage", "course.metro_sunset", "course.stormpeak_finale",
]


var _checks := 0
var _failed := 0
var _summary_out := ""
var _contrast_summary: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var arguments := OS.get_cmdline_user_args()
	var index := 0
	while index < arguments.size():
		if arguments[index] == "--summary-out" and index + 1 < arguments.size():
			_summary_out = arguments[index + 1]
			index += 2
		elif arguments[index].begins_with("--summary-out="):
			_summary_out = arguments[index].trim_prefix("--summary-out=")
			index += 1
		else:
			index += 1

	var version := Engine.get_version_info()
	_check(
		version.get("major", 0) == 4
		and version.get("minor", 0) == 7
		and version.get("patch", 0) == 2
		and version.get("status", "") == "stable"
		and str(version.get("hash", "")).begins_with("ed1daf0bf"),
		"pinned Godot version",
	)

	var palette := _load_course_palette()
	var contrast := _audit_contrast(palette)
	_contrast_summary = contrast
	var manifest := _read_json("res://assets/cars/starter/manifest.json")
	_check(not manifest.is_empty(), "starter manifest parses")
	if not manifest.is_empty():
		_validate_imported_meshes(manifest)
	_write_summary(contrast)
	_finish()


func _load_course_palette() -> Dictionary:
	var colors := {}
	for course_id in COURSE_IDS:
		var loaded := CourseLook.load_look(course_id)
		_check(bool(loaded.get("ok", false)), course_id + " authored look loads")
		if not bool(loaded.get("ok", false)):
			continue
		var look: CourseLook.Look = loaded["look"]
		for surface in CourseLook.ROAD_SURFACE_SLOTS:
			var label := str(course_id) + "/" + str(surface)
			_check(look.has_surface(CourseLook.GROUP_ROAD, surface), label + " road surface is present")
			colors[label] = "#" + look.color(CourseLook.GROUP_ROAD, surface).to_html(false)
	return colors


func _audit_contrast(colors: Dictionary) -> Dictionary:
	_check(CarLivery.PAINTS.size() == 12, "all twelve cars have painted meshes")
	var expected_ids := [
		"car.balanced_starter", "car.slidewinder", "car.sparrow", "car.trailbox",
		"car.longshot", "car.meridian", "car.rook", "car.sandhammer", "car.prism",
		"car.vortex", "car.arrowhead", "car.thunderbrick",
	]
	for car_id in expected_ids:
		_check(CarLivery.PAINTS.has(car_id), "actual car id has paints: " + car_id)
		_check((CarLivery.PAINTS[car_id] as Array).size() == 4, car_id + " has four paints")

	var road_luminance := {}
	for name in colors:
		road_luminance[name] = _relative_luminance(str(colors[name]))
	_check(road_luminance.size() == 18, "three configured road surfaces across all six courses")

	var paint_records: Array[Dictionary] = []
	var observed_min := INF
	var unique_names := {}
	var unique_hex := {}
	for car_id in expected_ids:
		var choices: Array = CarLivery.PAINTS[car_id]
		for paint_index in range(choices.size()):
			var choice: Dictionary = choices[paint_index]
			var hex := str(choice["hex"])
			var name := str(choice["name"])
			var color := Color.html(hex)
			var luminance := _relative_luminance(hex)
			var ratios := {}
			var minimum := INF
			for road_name in road_luminance:
				var ratio := _contrast(luminance, float(road_luminance[road_name]))
				ratios[road_name] = ratio
				minimum = minf(minimum, ratio)
			observed_min = minf(observed_min, minimum)
			var maximum_channel := maxf(maxf(color.r, color.g), color.b)
			var minimum_channel := minf(minf(color.r, color.g), color.b)
			var saturation := 0.0 if maximum_channel <= 0.0 else (maximum_channel - minimum_channel) / maximum_channel
			_check(saturation >= 0.35 and minimum_channel < 0.65, name + " is saturated and distinct from white")
			_check(minimum >= REQUESTED_CONTRAST, name + " clears 3:1 against configured roads")
			_check(not unique_names.has(name), name + " paint name is unique")
			_check(not unique_hex.has(hex), hex + " paint value is unique")
			unique_names[name] = true
			unique_hex[hex] = true
			paint_records.append({
				"car_id": car_id,
				"paint_index": paint_index,
				"name": name,
				"hex": hex,
				"relative_luminance": luminance,
				"minimum_contrast": minimum,
				"contrast_by_road_color": ratios,
			})
	_check(paint_records.size() == 48, "forty-eight authored paint choices")
	return {
		"requested_contrast": REQUESTED_CONTRAST,
		"pass": observed_min >= REQUESTED_CONTRAST,
		"status": "pass" if observed_min >= REQUESTED_CONTRAST else "below_threshold",
		"road_relative_luminance": road_luminance,
		"observed_minimum_contrast": observed_min,
		"paints": paint_records,
	}


func _validate_imported_meshes(manifest: Dictionary) -> void:
	var cars: Array = manifest.get("cars", [])
	_check(cars.size() == 12, "manifest has twelve painted cars")
	for car_value in cars:
		var car: Dictionary = car_value
		var car_id := str(car.get("asset_id", ""))
		_check(CarLivery.PAINTS.has(car_id), "manifest car has paint set: " + car_id)
		var lods: Array = car.get("lods", [])
		_check(lods.size() == 3, car_id + " manifest has LOD0-2")
		for lod_value in lods:
			var lod_record: Dictionary = lod_value
			var lod := int(lod_record.get("lod", -1))
			var path := "res://" + str(lod_record.get("path", ""))
			var loaded := load(path)
			_check(loaded is ArrayMesh, car_id + " LOD%d imports as ArrayMesh" % lod)
			if not loaded is ArrayMesh:
				continue
			var source := loaded as ArrayMesh
			var names := _surface_names(source)
			var expected := CarLivery.SURFACE_NAMES.duplicate()
			expected.sort()
			names.sort()
			_check(names == expected, car_id + " LOD%d has exact real starter surfaces" % lod)
			_check(_hash(path) == str(lod_record.get("sha256", "")).trim_prefix("sha256:"), car_id + " LOD%d source hash" % lod)

			var original_materials := _materials(source)
			var first := MeshInstance3D.new()
			var second := MeshInstance3D.new()
			first.mesh = source
			second.mesh = source
			var first_result := CarLivery.apply_body_paint(first, car_id, 0)
			var second_result := CarLivery.apply_body_paint(second, car_id, 1)
			_check(bool(first_result.get("ok", false)), car_id + " LOD%d first copy paints" % lod)
			_check(bool(second_result.get("ok", false)), car_id + " LOD%d second copy paints" % lod)
			if bool(first_result.get("ok", false)) and bool(second_result.get("ok", false)):
				_check(first.mesh != source and second.mesh != source, car_id + " paints leave the imported mesh unchanged")
				var body := _body_surface(source)
				_check(first.mesh != second.mesh, car_id + " paint is instance-local")
				_check(_materials_equal(_materials(source), original_materials), car_id + " source materials unchanged")
				_check_body_paint(first, source, 0, car_id, "first")
				_check_body_paint(second, source, 1, car_id, "second")

				if lod == 0:
					for paint_index in range(4):
						var instance := MeshInstance3D.new()
						instance.mesh = source
						var result := CarLivery.apply_body_paint(instance, car_id, paint_index)
						_check(bool(result.get("ok", false)), "%s %s applies to fresh copy" % [car_id, _paint_label(paint_index)])
						if bool(result.get("ok", false)):
							_check_body_paint(instance, source, paint_index, car_id, "choice")
						instance.free()

					var previous_mesh := first.mesh
					var previous_paint := previous_mesh.surface_get_material(body) as StandardMaterial3D
					var previous_color := previous_paint.albedo_color
					var replaced := CarLivery.apply_body_paint(first, car_id, 3)
					_check(bool(replaced.get("ok", false)), car_id + " safely replaces earlier paint")
					_check(first.mesh != previous_mesh, car_id + " replacement owns its painted mesh")
					_check(previous_paint.albedo_color == previous_color, car_id + " replacement leaves previous paint resource unchanged")
					_check_body_paint(first, source, 3, car_id, "replacement")
			first.free()
			second.free()


func _check_body_paint(
	painted: MeshInstance3D,
	source: ArrayMesh,
	paint_index: int,
	car_id: String,
	label: String,
) -> void:
	var body := _body_surface(source)
	var material := painted.mesh.surface_get_material(body)
	_check(material is StandardMaterial3D, car_id + " " + label + " body uses StandardMaterial3D")
	if material is StandardMaterial3D:
		var choice: Dictionary = CarLivery.PAINTS[car_id][paint_index]
		var standard := material as StandardMaterial3D
		_check(standard.albedo_color.is_equal_approx(Color.html(str(choice["hex"]))), car_id + " " + label + " authored paint color")
	for surface in range(source.get_surface_count()):
		if source.surface_get_name(surface) == "body":
			continue
		_check(
			painted.mesh.surface_get_material(surface) == source.surface_get_material(surface),
			car_id + " " + label + " preserves " + source.surface_get_name(surface) + " material",
		)


func _surface_names(mesh: ArrayMesh) -> Array[String]:
	var names: Array[String] = []
	for surface in range(mesh.get_surface_count()):
		names.append(mesh.surface_get_name(surface))
	return names


func _materials(mesh: ArrayMesh) -> Array:
	var materials: Array = []
	for surface in range(mesh.get_surface_count()):
		materials.append(mesh.surface_get_material(surface))
	return materials


func _materials_equal(left: Array, right: Array) -> bool:
	if left.size() != right.size():
		return false
	for index in range(left.size()):
		if left[index] != right[index]:
			return false
	return true


func _body_surface(mesh: ArrayMesh) -> int:
	for surface in range(mesh.get_surface_count()):
		if mesh.surface_get_name(surface) == "body":
			return surface
	return -1


func _relative_luminance(hex: String) -> float:
	if hex.length() != 7 or not hex.begins_with("#"):
		return -1.0
	var linear := PackedFloat32Array()
	for offset in [1, 3, 5]:
		var value := float(hex.substr(offset, 2).hex_to_int()) / 255.0
		linear.append(value / 12.92 if value <= 0.04045 else pow((value + 0.055) / 1.055, 2.4))
	return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


func _contrast(first: float, second: float) -> float:
	var low := minf(first, second)
	var high := maxf(first, second)
	return (high + 0.05) / (low + 0.05)


func _paint_label(index: int) -> String:
	return "paint_index_%d" % index


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _hash(path: String) -> String:
	var bytes := FileAccess.get_file_as_bytes(path)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(bytes)
	return digest.finish().hex_encode()


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failed += 1
		printerr("CHECK_FAILED " + label)


func _write_summary(contrast: Dictionary) -> void:
	var summary := {
		"schema": SUMMARY_SCHEMA,
		"engine_version": Engine.get_version_info()["string"],
		"implementation_pass": _failed == 0,
		"checks": _checks,
		"checks_failed": _failed,
		"method_path": "res://src/presentation/car_livery.gd",
		"method_sha256": _hash("res://src/presentation/car_livery.gd"),
		"manifest_path": "res://assets/cars/starter/manifest.json",
		"manifest_sha256": _hash("res://assets/cars/starter/manifest.json"),
		"palette_path": "res://content/courses/palettes/base_palette.json",
		"palette_sha256": _hash("res://content/courses/palettes/base_palette.json"),
		"contrast_gate": contrast,
		"limitations": [
			"Authored sRGB relative-luminance audit only; no rendered threshold claim.",
			"No RaceWorld or garage wiring is included.",
		],
	}
	if not _summary_out.is_empty():
		var file := FileAccess.open(_summary_out, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(summary, "\t") + "\n")
			file.close()
		else:
			_check(false, "summary file opens for writing")


func _finish() -> void:
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_checks, _failed])
	print("CONTRAST_GATE %s minimum=%.6f" % [
		_contrast_summary.get("status", "missing"),
		float(_contrast_summary.get("observed_minimum_contrast", 0.0)),
	])
	quit(0 if _failed == 0 else 1)
