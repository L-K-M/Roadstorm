extends SceneTree
## Six-course menu -> RaceWorld -> menu integration and catalog refusal controls.
## Every file corruption is confined to the runner's disposable private stage.

const Catalog := preload("res://src/course/course_catalog.gd")
const Presentation := preload("res://src/presentation/flow_scene.gd")
const MENU_PATH := "res://scenes/main_menu.tscn"
const RACE_PATH := "res://scenes/race.tscn"
const CATALOG_PATH := "res://content/courses/catalog.json"
const RIVIERA_SOURCE := "res://content/courses/riviera_run.json"

var checks := 0
var failures: Array[String] = []
var course_results: Array[Dictionary] = []
var negative_results: Array[Dictionary] = []
var catalog_original := ""
var riviera_original := ""
var summary_path := ""
var _case_measurement: Dictionary = {}


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--summary-out="):
			summary_path = argument.trim_prefix("--summary-out=")
	call_deferred("_run")


func _run() -> void:
	catalog_original = FileAccess.get_file_as_string(CATALOG_PATH)
	riviera_original = FileAccess.get_file_as_string(RIVIERA_SOURCE)
	var catalog := Catalog.load_catalog(catalog_original, "res://")
	_check(bool(catalog.get("ok", false)), "committed catalog loads: " + str(catalog.get("error", "")))
	if not bool(catalog.get("ok", false)):
		_finish()
		return
	_check(catalog["entries"].size() == 6, "catalog has six entries")
	for entry in catalog["entries"]:
		var result := await _course_round_trip(entry)
		course_results.append(result)
		_check(bool(result["pass"]), "course round trip: " + str(entry["course_id"]))
	await _negative_controls(catalog["entries"])
	await _menu_catalog_failure()
	_finish()


func _course_round_trip(entry: Dictionary) -> Dictionary:
	_case_measurement = {}
	var before_checks := checks
	var before_failures := failures.size()
	Presentation.selected_course_id = str(entry["course_id"])
	_change_scene(MENU_PATH)
	_check(await _wait_for_scene(MENU_PATH), "menu loads for " + str(entry["course_id"]))
	var menu := current_scene
	_check(menu != null and menu.get_script() != null, "menu instance exists")
	if menu == null:
		return _case_result(entry, before_checks, before_failures)
	var option := menu.get_node_or_null("Center/Panel/Content/RaceCourses/Course") as OptionButton
	_check(option != null, "course OptionButton exists")
	if option == null:
		return _case_result(entry, before_checks, before_failures)
	_check(option.item_count == 6, "menu offers six courses")
	var texts: Array[String] = []
	var ids: Array[String] = []
	for index in option.item_count:
		texts.append(option.get_item_text(index))
		ids.append(str(option.get_item_metadata(index)))
	_check(texts == ["Riviera Run", "Alpine Switchback", "Emerald Rally", "Canyon Voltage", "Metro Sunset", "Stormpeak Finale"], "menu display names follow declared order")
	_check(ids == ["course.riviera_run", "course.alpine_switchback", "course.emerald_rally", "course.canyon_voltage", "course.metro_sunset", "course.stormpeak_finale"], "stable course IDs retained as metadata")
	if entry["course_id"] == "course.riviera_run":
		_check(option.selected == 0, "Riviera Run is default")
	option.select(ids.find(str(entry["course_id"])))
	_check(menu._selected_course_id() == str(entry["course_id"]), "selection resolves stable ID")
	var button := menu.get_node("Center/Panel/RaceGrayboxButton") as Button
	button.pressed.emit()
	_check(Presentation.selected_course_id == str(entry["course_id"]), "selection published before race scene")
	_check(await _wait_for_scene(RACE_PATH), "race scene loads for " + str(entry["course_id"]))
	var world := current_scene as RaceWorld
	_check(world != null, "current scene is RaceWorld")
	if world == null:
		return _case_result(entry, before_checks, before_failures)
	world.set_physics_process(false)
	var world_script: Script = world.get_script()
	_check(world.setup_error.is_empty(), "RaceWorld setup: " + world.setup_error)
	_check(bool(world.ownership_report()["initialized"]), "RaceWorld initialized")
	_check(world._course_display_name == str(entry["display_name"]), "display name loaded from selected entry")
	_check(world._course_source_sha256 == str(entry["file_sha256"]), "declared source hash recorded")
	var actual_source_hash := FileAccess.get_sha256("res://" + str(entry["source_path"]))
	_check(actual_source_hash == str(entry["file_sha256"]), "source bytes match catalog hash")
	var report := world.ownership_report()
	_case_measurement = {
		"display_name": str(entry["display_name"]), "revision": str(entry["revision"]),
		"source_path": str(entry["source_path"]), "source_sha256": actual_source_hash,
		"scene_digest": str(report["course_scene_digest"]), "ownership": report,
	}
	if not bool(report["initialized"]):
		root.remove_child(world)
		world.free()
		await _settle(2)
		return _case_result(entry, before_checks, before_failures)
	_check(report["course_id"] == str(entry["course_id"]), "owned course identity matches selection")
	_check(report["course_revision"] == str(entry["revision"]), "owned revision matches catalog")
	_check(report["course_display_name"] == str(entry["display_name"]), "ownership records display name")
	_check(report["course_description_name"] == "Course", "baker description metadata preserved")
	_check(str(report["course_scene_digest"]).length() == 64, "scene digest is SHA-256")
	_check(world.course_root.get_meta(&"race_world_course_scene_digest", "") == report["course_scene_digest"], "scene root digest matches ownership report")
	_check(report["course_instances"] == 1, "exactly one course instance")
	_check(report["simulations"] == 1 and world.simulation != null, "exactly one simulation")
	_check(report["cars"] == 8 and report["unique_ids"] == 8, "eight unique visual cars")
	_check(world.simulation.cars.size() == 8 and world.simulation.state.participants.size() == 8, "eight simulation and state cars")
	_check(world._car_nodes.keys() == world.simulation.cars.keys(), "visual and simulation rosters match")
	_check(report["cameras"] == 1 and report["current_cameras"] == 1, "exactly one current camera")
	_check(world.camera_rig.get_target_node() == world._car_nodes[world.HUMAN_ID], "camera targets human")
	_check(world.speed_hud != null and world._hud_layer != null and world._status != null, "HUD scene and status exist")
	_check(report["physics_objects"] == 0, "zero physics objects")
	_check(world.last_step_error.is_empty(), "no initial step error")
	world._show_finish_results([{"place": 1, "display_name": "Lab", "display_time_s": "1.000"}])
	_check(world._results.text.begins_with(str(entry["display_name"]).to_upper() + " - RESULTS"), "results use selected display name")
	_check(world.return_to_menu(), "return to menu accepted")
	_check(await _wait_for_scene(MENU_PATH), "real menu restored for " + str(entry["course_id"]))
	await _settle(3)
	_check(_collect_scripts(root, world_script).is_empty(), "no RaceWorld survives teardown")
	_check(_collect_cameras(root).is_empty(), "no camera survives teardown")
	return _case_result(entry, before_checks, before_failures)


func _negative_controls(entries: Array) -> void:
	var riviera: Dictionary = Catalog.entry_by_id(entries, "course.riviera_run")
	await _expect_world_refusal("unknown_id", "course.not_in_catalog", "unknown-id", false)
	# Since 3c6d021 (J10, docs/evidence/wave2-j10-20261203.md) RaceWorld
	# validates its EventConfig before the catalog lookup, so an empty
	# selection is refused there rather than as an unknown catalog ID.
	await _expect_world_refusal("missing_selection", "", "EventConfig: course_id must be a course.* catalog id", false)
	_write_text(RIVIERA_SOURCE, riviera_original + "\n")
	await _expect_world_refusal("stale_hash", "course.riviera_run", "stale-hash", false)
	_write_text(RIVIERA_SOURCE, riviera_original)
	_check(DirAccess.rename_absolute(ProjectSettings.globalize_path(RIVIERA_SOURCE), ProjectSettings.globalize_path(RIVIERA_SOURCE + ".missing")) == OK, "missing-source control renamed")
	await _expect_world_refusal("missing_source", "course.riviera_run", "source-missing", false)
	_check(DirAccess.rename_absolute(ProjectSettings.globalize_path(RIVIERA_SOURCE + ".missing"), ProjectSettings.globalize_path(RIVIERA_SOURCE)) == OK, "missing-source control restored")
	var release_catalog: Dictionary = JSON.parse_string(catalog_original)
	release_catalog["entries"][0]["release_included"] = true
	_write_text(CATALOG_PATH, JSON.stringify(release_catalog))
	await _expect_world_refusal("provisional_release_included", "course.riviera_run", "release-included", false)
	_write_text(CATALOG_PATH, catalog_original)


func _expect_world_refusal(label: String, course_id: String, code: String, expected_valid: bool) -> void:
	_case_measurement = {}
	var before_checks := checks
	var before_failures := failures.size()
	Presentation.selected_course_id = course_id
	var world := load(RACE_PATH).instantiate() as RaceWorld
	root.add_child(world)
	await _settle(2)
	world.set_physics_process(false)
	_check(world.setup_error.contains(code), label + " reports " + code + ": " + world.setup_error)
	_check(not bool(world.ownership_report()["initialized"]), label + " does not initialize")
	_check(world.course_root == null and world.simulation == null, label + " has no course fallback or simulation")
	_check(world.speed_hud == null and world.camera_rig == null, label + " creates no HUD or camera")
	_check(world.ownership_report()["course_instances"] == 0, label + " owns zero courses")
	root.remove_child(world)
	world.free()
	await _settle(2)
	negative_results.append(_case_result({"course_id": label}, before_checks, before_failures))


func _menu_catalog_failure() -> void:
	_case_measurement = {}
	var before_checks := checks
	var before_failures := failures.size()
	_write_text(CATALOG_PATH, "{broken")
	_change_scene(MENU_PATH)
	_check(await _wait_for_scene(MENU_PATH), "menu loads with broken catalog")
	var menu := current_scene
	var option := menu.get_node_or_null("Center/Panel/Content/RaceCourses/Course") as OptionButton
	var status := menu.get_node_or_null("Center/Panel/Content/RaceCourses/CourseStatus") as Label
	var button := menu.get_node("Center/Panel/RaceGrayboxButton") as Button
	_check(option != null and option.disabled and option.item_count == 0, "broken catalog visibly disables empty selector")
	_check(status != null and status.visible and status.text.contains("Course catalog unavailable"), "catalog failure has visible menu status")
	_check(button.disabled, "race entry disabled after catalog failure")
	menu._on_race_graybox_pressed()
	_check(current_scene == menu, "refused catalog entry does not change scenes")
	_write_text(CATALOG_PATH, catalog_original)
	negative_results.append(_case_result({"course_id": "menu_catalog_failure"}, before_checks, before_failures))


func _case_result(entry: Dictionary, before_checks: int, before_failures: int) -> Dictionary:
	var case_failures: Array[String] = []
	for index in range(before_failures, failures.size()):
		case_failures.append(failures[index])
	return {"course_id": str(entry.get("course_id", "")), "pass": case_failures.is_empty(), "checks": checks - before_checks, "failures": case_failures, "measurement": _case_measurement}


func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	_check(file != null, "control can write " + path)
	if file != null:
		file.store_string(text)
		file.close()


func _change_scene(path: String) -> void:
	var error := change_scene_to_file(path)
	_check(error == OK, "scene change accepted: " + path)


func _wait_for_scene(path: String) -> bool:
	for _i in range(240):
		if current_scene != null and current_scene.scene_file_path == path:
			return true
		await process_frame
	return false


func _settle(frames: int) -> void:
	for _i in range(frames):
		await process_frame


func _collect_cameras(node: Node) -> Array[Node]:
	var found: Array[Node] = []
	if node is Camera3D:
		found.append(node)
	for child in node.get_children():
		found.append_array(_collect_cameras(child))
	return found


func _collect_scripts(node: Node, script: Variant) -> Array[Node]:
	var found: Array[Node] = []
	if node.get_script() == script:
		found.append(node)
	for child in node.get_children():
		found.append_array(_collect_scripts(child, script))
	return found


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("[course-selection] FAIL: ", message)


func _finish() -> void:
	_write_text(CATALOG_PATH, catalog_original)
	_write_text(RIVIERA_SOURCE, riviera_original)
	var passed := failures.is_empty()
	var summary := {
		"schema": "roadstorm.race_world_course_selection.summary.v1", "pass": passed,
		"engine": Engine.get_version_info()["string"], "checks": checks,
		"checks_failed": failures.size(), "failures": failures,
		"courses": course_results, "negative_controls": negative_results,
		"catalog_sha256": FileAccess.get_sha256(CATALOG_PATH),
		"limitations": [
			"Headless deterministic integration evidence for a kinematic graybox only.",
			"No Jolt driving, final art, audio, saves, rewards, M5/M7 or release acceptance.",
		],
	}
	print("RACE_WORLD_COURSE_SELECTION_SUMMARY ", JSON.stringify(summary))
	if not summary_path.is_empty():
		var file := FileAccess.open(summary_path, FileAccess.WRITE)
		if file == null:
			quit(2)
			return
		file.store_string(JSON.stringify(summary, "  ", false, true))
		file.close()
	quit(0 if passed else 1)
