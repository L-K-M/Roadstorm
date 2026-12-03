extends SceneTree
## Focused real-menu -> RaceWorld -> real-menu proof, including refusal controls.
## Run from the isolated stage created by run_validation.sh.
const MENU_PATH := "res://scenes/main_menu.tscn"
const RACE_PATH := "res://scenes/race.tscn"
const WRONG_PATH := "res://scenes/licenses.tscn"
const MISSING_PATH := "res://scenes/does-not-exist-race-entry-control.tscn"
const RaceWorldScript := preload("res://src/presentation/race_world.gd")

var checks := 0
var failures: Array[String] = []
var measured: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("[race-entry] FAIL: ", label)


func _run() -> void:
	_check(_accepts_race_scene(RACE_PATH), "real race scene accepted")
	_check(not _accepts_race_scene(WRONG_PATH), "wrong-scene control refused")
	_check(not _accepts_race_scene(MISSING_PATH), "missing-scene control refused")
	if not failures.is_empty():
		_finish()
		return
	_seed_profile()
	var before := _profile_state()
	change_scene_to_file(MENU_PATH)
	if not await _wait_for_scene(MENU_PATH):
		_check(false, "main menu loaded")
		_finish()
		return
	var menu := current_scene
	_check_menu(menu)
	var button := menu.get_node_or_null("Center/Panel/RaceGrayboxButton") as Button
	if button == null:
		_finish()
		return
	button.pressed.emit()
	if not await _wait_for_scene(RACE_PATH):
		_check(false, "menu button loaded RaceWorld")
		_finish()
		return
	var world := current_scene as RaceWorld
	_check(world != null and world.get_script() == RaceWorldScript, "race root has RaceWorld script")
	if world == null:
		_finish()
		return
	world.set_physics_process(false)
	world.set_lab_driver(true)
	var ticks_before := world._ticks_advanced
	for _i in range(180):
		world.advance_fixed_tick()
	_check(world._ticks_advanced - ticks_before == 180, "exactly 180 deterministic ticks advanced")
	var ownership := world.ownership_report()
	measured["ownership"] = ownership
	_check(ownership["initialized"], "RaceWorld initialized")
	_check(ownership["course_instances"] == 1, "exactly one course instance")
	_check(ownership["simulations"] == 1, "exactly one simulation")
	_check(ownership["cars"] == 8 and ownership["unique_ids"] == 8, "eight unique cars")
	_check(ownership["cameras"] == 1 and ownership["current_cameras"] == 1, "exactly one camera and it is current")
	_check(ownership["physics_objects"] == 0, "kinematic graybox has no collision objects")
	_check(world.return_to_menu(), "RaceWorld accepted menu return")
	if not await _wait_for_scene(MENU_PATH):
		_check(false, "RaceWorld returned to real menu")
	else:
		await _settle(4)
		var returned := current_scene
		_check(returned.scene_file_path == MENU_PATH, "returned scene path is main menu")
		_check(returned.get_node_or_null("Center/Panel/RaceGrayboxButton") != null, "returned menu retains race entry")
		_check(_collect_worlds(root).is_empty(), "no RaceWorld survives return")
		measured["remaining_camera_paths"] = _node_paths(_collect_cameras(root))
		_check(measured["remaining_camera_paths"].is_empty(), "no chase camera survives menu return")
	_check(_profile_state() == before, "entry, simulation and return made no profile writes")
	measured["profile_state"] = before
	_finish()


func _accepts_race_scene(path: String) -> bool:
	# Use the same resource checks as scene entry, but reject both invalid
	# resources and valid resources whose root is not the committed RaceWorld.
	if not ResourceLoader.exists(path):
		return false
	var packed := load(path) as PackedScene
	if packed == null:
		return false
	var instance := packed.instantiate()
	var accepted: bool = instance != null and instance.get_script() == RaceWorldScript
	if instance != null:
		instance.free()
	return accepted


func _check_menu(menu: Node) -> void:
	_check(menu.scene_file_path == MENU_PATH, "entry scene is real main menu")
	var button := menu.get_node_or_null("Center/Panel/RaceGrayboxButton") as Button
	_check(button != null, "Race Graybox button exists")
	if button == null:
		return
	_check(button.text == "Race Graybox (kinematic)", "button explicitly labeled kinematic graybox")
	_check(button.pressed.get_connections().size() == 1, "race button has one pressed handler")
	for node_name in ["SaveButton", "LicensesButton", "PracticeButton", "TutorialButton", "QuitButton"]:
		_check(menu.get_node_or_null("Center/Panel/" + node_name) != null, "preserved menu control: " + node_name)


func _seed_profile() -> void:
	var profile := {
		"schema_version": 1, "profile_id": "player_one", "display_name": "Entry Sentinel",
		"generation": 9,
		"settings": {"music_volume": 0.25, "effects_volume": 0.4, "units": "imperial"},
		"progress": {"races_completed": 12, "wins": 4, "best_lap_ms": 68420},
	}
	var serialized := ProfileStore.serialize_profile(profile)
	_check(serialized.ok, "sentinel profile serialized")
	if not serialized.ok:
		return
	for suffix in ["", ".bak"]:
		var path := ProjectSettings.globalize_path("user://roadstorm-profile.json" + suffix)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var file := FileAccess.open(path, FileAccess.WRITE)
		_check(file != null, "sentinel profile opened: " + suffix)
		if file != null:
			file.store_string(serialized.message)
			file.close()


func _profile_state() -> String:
	var state: Array[Dictionary] = []
	for suffix in ["", ".bak"]:
		var path := ProjectSettings.globalize_path("user://roadstorm-profile.json" + suffix)
		var modified := FileAccess.get_modified_time(path)
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(FileAccess.get_file_as_bytes(path))
		state.append({"path": path, "modified_unix": modified, "sha256": digest.finish().hex_encode()})
	return JSON.stringify(state)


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


func _node_paths(nodes: Array[Node]) -> Array[String]:
	var paths: Array[String] = []
	for node in nodes:
		paths.append(str(node.get_path()))
	return paths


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
	var report := {
		"schema": "roadstorm.race_entry_lab.v1",
		"pass": failures.is_empty(), "checks": checks, "checks_failed": failures.size(),
		"failures": failures, "measured": measured,
		"controls": {"wrong_scene": WRONG_PATH, "missing_scene": MISSING_PATH},
		"limitations": [
			"Headless dummy renderer/audio; synthetic button signal and lab driver, not human input.",
			"No save/reward integration, Jolt handling, controller, audio or finished-race-mode claim.",
		],
	}
	print("RACE_ENTRY_RESULT ", JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
