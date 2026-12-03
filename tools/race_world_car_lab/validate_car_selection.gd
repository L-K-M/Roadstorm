extends SceneTree
## Real menu -> RaceWorld -> real-menu checks for all twelve catalog selections.
## Negative controls mutate only the runner's disposable source snapshot.

const MENU_PATH := "res://scenes/main_menu.tscn"
const RACE_PATH := "res://scenes/race.tscn"
const CAR_CATALOG_PATH := "res://content/cars/catalog.json"
const RaceWorldScript := preload("res://src/presentation/race_world.gd")
const CarCatalog := preload("res://src/data/car_catalog.gd")
const Flow := preload("res://src/presentation/flow_scene.gd")
const Motor := preload("res://src/simulation/arcade_motor.gd")

var checks := 0
var failures: Array[String] = []
var summary: Dictionary = {}
var _catalog: Array = []
var _manifest: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("[race-world-car] FAIL: ", label)


func _run() -> void:
	var loaded := CarCatalog.load_catalog(FileAccess.get_file_as_string(CAR_CATALOG_PATH), "res://")
	_check(bool(loaded.get("ok", false)), "committed twelve-car catalog loads")
	if not bool(loaded.get("ok", false)):
		_finish()
		return
	_catalog = loaded["entries"]
	_check(_catalog.size() == 12, "exactly twelve entries")
	_manifest = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cars/starter/manifest.json"))
	var car_reports: Array = []
	for index in _catalog.size():
		var entry: Dictionary = _catalog[index]
		var passed := await _positive_selection(index, entry)
		if not passed:
			break
		car_reports.append(summary.get("car_report", {}))
	summary["cars"] = car_reports
	summary["negative_controls"] = []
	if failures.is_empty():
		await _negative("unknown-car", "car.does_not_exist", "unknown-id")
		await _negative("missing-selection", "", "missing-selection")
		await _negative("stale-hash", "car.sparrow", "stale-hash", _stale_hash)
		await _negative("missing-source", "car.sparrow", "source-missing", _missing_source)
		await _negative("provisional-release-included", "car.sparrow", "release-included", _provisional_release)
		await _invalid_menu_catalog()
	_finish()


func _positive_selection(index: int, entry: Dictionary) -> bool:
	var car_id := str(entry["car_id"])
	change_scene_to_file(MENU_PATH)
	if not await _wait_for_scene(MENU_PATH):
		_check(false, car_id + ": real menu loaded")
		return false
	var menu := current_scene
	var option := menu.get_node_or_null("Center/Panel/Content/RaceCourses/Car") as OptionButton
	var button := menu.get_node_or_null("Center/Panel/RaceGrayboxButton") as Button
	_check(option != null and button != null, car_id + ": menu car controls exist")
	if option == null or button == null:
		return false
	_check(option.item_count == 12 and not option.disabled, car_id + ": twelve enabled choices")
	if index == 0:
		_check(option.selected == 0 and option.get_item_metadata(0) == "car.sparrow", "Sparrow is default")
		_check(Flow.selected_car_id == "car.sparrow", "Sparrow published before entry")
	_check(option.get_item_text(index) == entry["display_name"], car_id + ": display name in declared order")
	_check(option.get_item_metadata(index) == car_id, car_id + ": stable ID metadata")
	option.select(index)
	button.pressed.emit()
	if not await _wait_for_scene(RACE_PATH):
		_check(false, car_id + ": race scene loaded")
		return false
	var world := current_scene as RaceWorldScript
	_check(world != null, car_id + ": real RaceWorld root")
	if world == null:
		return false
	world.set_physics_process(false)
	if not world._initialized:
		_check(false, car_id + ": RaceWorld initialized before assertions")
		return false
	world.set_lab_driver(true)
	var ticks_before := world._ticks_advanced
	for _i in range(180):
		world.advance_fixed_tick()
	_check(world._ticks_advanced - ticks_before == 180, car_id + ": exactly 180 shared-path ticks")
	var ownership := world.ownership_report()
	_check(ownership["initialized"], car_id + ": setup initialized")
	_check(ownership["setup_error"].is_empty(), car_id + ": setup has no error")
	_check(ownership["human_car_id"] == car_id, car_id + ": human car identity")
	_check(ownership["human_display_name"] == entry["display_name"], car_id + ": human display name")
	_check(ownership["human_source_sha256"] == entry["file_sha256"], car_id + ": catalog source SHA-256")
	var source_bytes := FileAccess.get_file_as_bytes("res://" + str(entry["source_path"]))
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(source_bytes)
	_check(digest.finish().hex_encode() == entry["file_sha256"], car_id + ": actual source bytes match hash")
	var source: Dictionary = JSON.parse_string(source_bytes.get_string_from_utf8())
	_check(source["car_id"] == car_id and source["revision"] == entry["revision"], car_id + ": source identity")
	_check_tuning(world, source, car_id)
	var expected_kind := _expected_visual(car_id)
	_check(ownership["human_visual_kind"] == expected_kind, car_id + ": visual kind " + expected_kind)
	var human := world._car_nodes[world.HUMAN_ID] as MeshInstance3D
	_check(human != null and human.get_meta(&"participant_id") == world.HUMAN_ID, car_id + ": human participant visual")
	if expected_kind == "dimension_graybox":
		var size: Vector3 = (human.mesh as BoxMesh).size
		var dims: Dictionary = source["dimensions"]
		_check(is_equal_approx(size.x, float(dims["length_m"])) and is_equal_approx(size.y, float(dims["height_m"])) and is_equal_approx(size.z, float(dims["width_m"])), car_id + ": BoxMesh dimensions match recipe")
		_check(str(human.get_meta(&"graybox_label", "")).contains("NOT FINAL ART"), car_id + ": graybox explicitly not final art")
	else:
		var record: Dictionary = _manifest_record(car_id)
		_check(record["lods"][0]["path"] == human.get_meta(&"mesh_path"), car_id + ": committed starter LOD0 path")
		_check(human.mesh is ArrayMesh, car_id + ": starter LOD0 ArrayMesh")
	_check_ownership(world, car_id)
	_check(world.flow.snapshot()["car_id"] == car_id, car_id + ": FlowScene selection carried into flow")
	summary["car_report"] = {
		"car_id": car_id, "display_name": str(entry["display_name"]),
		"source_sha256": str(entry["file_sha256"]), "visual_kind": expected_kind,
		"dimensions": ownership["human_visual_dimensions"], "ownership": ownership,
	}
	_check(world.return_to_menu(), car_id + ": menu transition accepted")
	if not await _wait_for_scene(MENU_PATH):
		_check(false, car_id + ": returned to real menu")
		return false
	await _settle(4)
	_check(_collect_worlds(root).is_empty(), car_id + ": no RaceWorld survives teardown")
	_check(_collect_cameras(root).is_empty(), car_id + ": no camera survives teardown")
	return true


func _check_tuning(world: RaceWorldScript, source: Dictionary, car_id: String) -> void:
	var tuning: Motor.MotorTuning = world.simulation.tuning_by_id[world.HUMAN_ID]
	var h: Dictionary = source["handling"]
	_check(tuning.braking_acceleration_m_s2 == float(h["braking_acceleration_m_s2"]), car_id + ": real recipe braking")
	_check(tuning.drag_aerodynamic == float(h["drag"]["aerodynamic"]), car_id + ": real recipe aerodynamic drag")
	_check(tuning.drag_rolling == float(h["drag"]["rolling"]), car_id + ": real recipe rolling drag")
	_check(tuning.yaw_gain_grip == float(h["yaw_gain"]["grip"]), car_id + ": real recipe grip yaw")
	_check(tuning.yaw_gain_drift == float(h["yaw_gain"]["drift"]), car_id + ": real recipe drift yaw")
	_check(tuning.max_yaw_rate_rad_s == float(h["max_yaw_rate_rad_s"]), car_id + ": real recipe yaw cap")
	_check(tuning.lateral_damping_grip_per_s == float(h["lateral_damping"]["grip_per_s"]), car_id + ": real recipe grip damping")
	_check(tuning.lateral_damping_drift_per_s == float(h["lateral_damping"]["drift_per_s"]), car_id + ": real recipe drift damping")
	_check(tuning.reverse_trigger_speed_m_s == float(h["reverse_trigger_speed_m_s"]), car_id + ": real recipe reverse trigger")
	_check(tuning.reverse_hold_time_s == float(h["reverse_hold_time_s"]), car_id + ": real recipe reverse hold")
	_check(tuning.reverse_acceleration_m_s2 == float(h["reverse_acceleration_m_s2"]), car_id + ": real recipe reverse acceleration")
	_check(tuning.reverse_top_speed_m_s == float(h["reverse_top_speed_m_s"]), car_id + ": real recipe reverse top speed")
	_check(tuning.acceleration_curve.size() == h["acceleration_curve"].size(), car_id + ": real recipe curve length")
	if tuning.acceleration_curve.size() == h["acceleration_curve"].size():
		for index in tuning.acceleration_curve.size():
			var point: Motor.SpeedAccelerationPoint = tuning.acceleration_curve[index]
			var expected: Dictionary = h["acceleration_curve"][index]
			_check(point.speed_m_s == float(expected["speed_m_s"]) and point.acceleration_m_s2 == float(expected["acceleration_m_s2"]), car_id + ": real recipe curve point %d" % index)


func _check_ownership(world: RaceWorldScript, car_id: String) -> void:
	var report := world.ownership_report()
	_check(report["course_instances"] == 1, car_id + ": one course")
	_check(report["course_id"] == Flow.selected_course_id, car_id + ": selected course retained")
	_check(report["simulations"] == 1, car_id + ": one simulation")
	_check(report["cars"] == 8 and report["unique_ids"] == 8, car_id + ": eight unique cars")
	_check(report["cameras"] == 1 and report["current_cameras"] == 1, car_id + ": one current camera")
	_check(report["physics_objects"] == 0, car_id + ": zero physics objects")
	_check(report["hud_present"], car_id + ": HUD present")
	_check(report["participants"].size() == 8, car_id + ": eight participants reported")
	for participant in report["participants"]:
		var id := str(participant["participant_id"])
		if id == world.HUMAN_ID:
			_check(bool(participant["is_human"]), car_id + ": stable human participant")
		else:
			_check(participant["car_id"] == id.get_slice(".ai", 0), car_id + ": unchanged AI starter recipe " + id)


func _negative(label: String, car_id: String, code: String, mutation: Callable = Callable()) -> void:
	Flow.selected_car_id = car_id
	var catalog_text := FileAccess.get_file_as_string(CAR_CATALOG_PATH)
	var source_text := FileAccess.get_file_as_string("res://content/cars/starter/sparrow.json")
	if mutation.is_valid():
		mutation.call()
	var world := _standalone_world()
	_check(not world._initialized, label + ": setup refused")
	_check(world.simulation == null and world._car_nodes.is_empty(), label + ": no silent fallback simulation or roster")
	_check(world.setup_error.contains(code), label + ": explicit " + code + " error")
	summary["negative_controls"].append({"name": label, "setup_error": world.setup_error, "initialized": world._initialized})
	world.queue_free()
	await _settle(3)
	_check(_collect_cameras(root).is_empty(), label + ": failed setup leaves no camera")
	_write(CAR_CATALOG_PATH, catalog_text)
	_write("res://content/cars/starter/sparrow.json", source_text)
	var moved := ProjectSettings.globalize_path("res://content/cars/starter/sparrow.json.missing-source-control")
	if FileAccess.file_exists(moved):
		_check(DirAccess.rename_absolute(moved, ProjectSettings.globalize_path("res://content/cars/starter/sparrow.json")) == OK, label + ": source restored")


func _standalone_world() -> RaceWorldScript:
	var world := load(RACE_PATH).instantiate() as RaceWorldScript
	root.add_child(world)
	world.set_physics_process(false)
	return world


func _stale_hash() -> void:
	_mutate_catalog(func(entry: Dictionary) -> void: entry["file_sha256"] = "0".repeat(64))


func _provisional_release() -> void:
	_mutate_catalog(func(entry: Dictionary) -> void: entry["release_included"] = true)


func _mutate_catalog(mutator: Callable) -> void:
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CAR_CATALOG_PATH))
	mutator.call(document["entries"][0])
	_write(CAR_CATALOG_PATH, JSON.stringify(document))


func _missing_source() -> void:
	var path := ProjectSettings.globalize_path("res://content/cars/starter/sparrow.json")
	var moved := path + ".missing-source-control"
	_check(DirAccess.rename_absolute(path, moved) == OK, "missing-source: source moved")
	summary["missing_source_path"] = path
	summary["missing_source_moved"] = moved


func _invalid_menu_catalog() -> void:
	var path := ProjectSettings.globalize_path(CAR_CATALOG_PATH)
	var moved := path + ".invalid-menu-control"
	_check(DirAccess.rename_absolute(path, moved) == OK, "invalid-menu: catalog moved")
	change_scene_to_file(MENU_PATH)
	var loaded := await _wait_for_scene(MENU_PATH)
	_check(loaded, "invalid-menu: real menu still loads")
	if loaded:
		var menu := current_scene
		var option := menu.get_node_or_null("Center/Panel/Content/RaceCourses/Car") as OptionButton
		var button := menu.get_node_or_null("Center/Panel/RaceGrayboxButton") as Button
		var status := menu.get_node_or_null("Center/Panel/Content/RaceCourses/CarStatus") as Label
		_check(option != null and option.disabled and option.item_count == 0, "invalid-menu: selection visibly disabled")
		_check(button != null and button.disabled, "invalid-menu: race entry disabled")
		_check(status != null and status.visible and status.text.contains("Car catalog unavailable"), "invalid-menu: visible failure reason")
		_check(DirAccess.rename_absolute(moved, path) == OK, "invalid-menu: catalog restored")
	summary["negative_controls"].append({"name": "invalid-menu-catalog", "initialized": false})


func _expected_visual(car_id: String) -> String:
	return "starter_lod" if not _manifest_record(car_id).is_empty() else "dimension_graybox"


func _manifest_record(car_id: String) -> Dictionary:
	for record in _manifest["cars"]:
		if record["asset_id"] == car_id:
			return record
	return {}


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	_check(file != null, "control write opened: " + path)
	if file != null:
		file.store_string(text)
		file.close()


func _collect_worlds(node: Node) -> Array[Node]:
	var found: Array[Node] = []
	if node.get_script() == RaceWorldScript:
		found.append(node)
	for child in node.get_children():
		found.append_array(_collect_worlds(child))
	return found


func _collect_cameras(node: Node) -> Array[Node]:
	var found: Array[Node] = []
	if node is Camera3D:
		found.append(node)
	for child in node.get_children():
		found.append_array(_collect_cameras(child))
	return found


func _wait_for_scene(path: String) -> bool:
	for _i in range(240):
		if current_scene != null and current_scene.scene_file_path == path:
			return true
		await process_frame
	return false


func _settle(frames: int) -> void:
	for _i in range(frames):
		await process_frame


func _finish() -> void:
	summary.merge({
		"schema": "roadstorm.race_world_car_selection.v1", "pass": failures.is_empty(),
		"checks": checks, "checks_failed": failures.size(), "failures": failures,
		"user_data_path": ProjectSettings.globalize_path("user://"),
		"limitations": [
			"Headless dummy renderer/audio; synthetic menu signals and lab driver, not human input.",
			"Kinematic graybox only; no handling, final-art, M5/M7 or release acceptance.",
		],
	})
	print("RACE_WORLD_CAR_RESULT ", JSON.stringify(summary))
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--summary-out="):
			_write(argument.trim_prefix("--summary-out="), JSON.stringify(summary))
	quit(0 if failures.is_empty() else 1)
