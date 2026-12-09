extends SceneTree

const ConfigScript := preload("res://src/presentation/local_race_config.gd")

var checks := 0
var failures := 0
var capture_dir := ""


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="):
			capture_dir = argument.trim_prefix("--capture-dir=")
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("CHECK FAILED: " + message)


func frame(buttons := 0, keys: Array = [], steer := 0.0) -> Dictionary:
	var value := InputRouter.neutral_frame()
	value["buttons"] = buttons
	value["keys"] = keys
	value["steer"] = steer
	return value


func join(lobby, device: PlayerRoster.Device) -> Dictionary:
	return lobby.poll(1.0 / 60.0, {device.id(): frame((1 << JOY_BUTTON_A) if device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD else 0, [KEY_ENTER] if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD else [])})


func new_model(courses: Array, cars: Array, profile: Dictionary = {}):
	var candidate: Dictionary = profile if not profile.is_empty() else ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
	var model := LocalLobbyScreen.new()
	return model if model.initialize_model(candidate, courses, cars) else null

func _run() -> void:
	var courses: Array = CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")["entries"]
	var cars: Array = CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")["entries"]
	check(courses.size() == 6, "six courses loaded")
	check(cars.size() == 12, "twelve cars loaded")
	_test_four_pads(courses, cars)
	_test_keyboard_three(courses, cars)
	_test_config_refusals(courses, cars)
	await _test_screen()
	print("LOCAL_LOBBY_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)


func _test_four_pads(courses: Array, cars: Array) -> void:
	var lobby = new_model(courses, cars)
	check(lobby != null, "valid lobby creation")
	var pads: Array[PlayerRoster.Device] = []
	for index in 4:
		var pad := PlayerRoster.Device.gamepad(index, "synthetic-guid", "Pad %d" % [index + 1])
		pads.append(pad)
		check(lobby.attach_device(pad)["ok"], "pad attaches")
		check(lobby.poll(1.0 / 60.0)["results"].is_empty(), "attach alone does not join")
		join(lobby, pad)
		check(lobby.router.roster().slot_index_for_device(pad) == index, "explicit press joins owning slot")
	check(lobby.router.roster().player_count() == 4, "four humans joined")
	check(lobby.router.roster().host_slot() == 0, "first slot is host")
	check(lobby.build_config()["code_name"] == "not_ready", "unready lobby cannot start")
	for index in 4:
		var id: String = cars[index * 2]["car_id"]
		var car_result: Dictionary = lobby.select_car(index, id)
		check(car_result["ok"], "catalog car select " + str(index) + " " + str(car_result) + " choices=" + str(lobby.car_ids()))
		check(lobby.selected_car(index) == id, "typed car id retained")
		check(lobby.set_ready(index, true)["ok"], "manual ready")
	var config: Dictionary = {}
	if lobby.build_config()["ok"]:
		config = lobby.validated_config().to_dictionary()
	check(not config.is_empty(), "four-ready config emitted")
	if config.is_empty():
		return
	check(config["players"].size() == 4, "four players in handoff")
	check(config["players"][3]["car_id"] == cars[6]["car_id"], "selection is id not option index")
	check(config["stock_loaners"] and not config["career_rewards"], "exhibition loaner rules")
	check(config["players"][0]["device_guid"] == "synthetic-guid", "fingerprint retained")
	check(config["players"][0]["binding_preset"]["schema"] == BindingPreset.SCHEMA, "typed preset retained")
	check(lobby.select_course(1, "course.metro_sunset")["code_name"] == "not_host", "guest course refused")
	check(lobby.selected_course == "course.riviera_run", "guest refusal atomic")
	check(lobby.select_course(0, "course.metro_sunset")["ok"], "host course accepted")
	check(lobby.selected_revision == courses[4]["revision"], "course revision retained")
	check(lobby.transfer_host(2, 1)["code_name"] == "not_host", "guest cannot transfer host")
	check(lobby.transfer_host(2, 0)["ok"], "host transfers explicitly")
	check(lobby.router.roster().host_slot() == 2, "new host stored")
	check(lobby.select_course(2, "course.stormpeak_finale")["ok"], "new host controls course")
	check(lobby.set_ready(0, false)["ok"], "unready accepted")
	check(lobby.build_config()["code_name"] == "not_ready", "one unready blocks start")
	check(lobby.set_ready(0, true)["ok"], "ready again")
	var previous_notice: String = lobby.notice
	check(lobby.leave(2)["ok"], "host leaves")
	check(lobby.router.roster().host_slot() == 0, "lowest remaining slot succeeds")
	check(lobby.notice != previous_notice and lobby.notice.contains("Host left"), "succession visible notice")
	check(lobby.leave(0)["ok"] and lobby.leave(1)["ok"] and lobby.leave(3)["ok"], "remaining slots leave")
	check(lobby.router.roster().host_slot() == PlayerRoster.NO_HOST, "empty lobby has no host")
	check(not lobby.router.roster().all_ready(), "empty lobby not all ready")
	lobby.free()


func _test_keyboard_three(courses: Array, cars: Array) -> void:
	var profile := ProfileSchemaV2.default_profile()
	profile["slot_preferences"][0]["settings"]["camera_mode"] = PlayerRoster.CAMERA_HOOD
	profile["slot_preferences"][0]["settings"]["hud_scale"] = 1.5
	var preset := BindingPreset.keyboard_default().to_dictionary()
	preset["deadzone"] = 0.2
	profile["control_presets"]["device:keyboard:"] = preset
	profile = ProfileSchemaV2.seal(profile).profile
	var lobby = new_model(courses, cars, profile)
	var devices: Array[PlayerRoster.Device] = [PlayerRoster.Device.keyboard()]
	for index in 3:
		devices.append(PlayerRoster.Device.gamepad(index, "pad-guid", "Controller %d" % [index + 1]))
	for device in devices:
		check(lobby.attach_device(device)["ok"], "mixed device attach")
		join(lobby, device)
	check(lobby.router.roster().player_count() == 4, "keyboard plus three join")
	check(lobby.router.preset_for(devices[0]).deadzone == 0.2, "profile device preset restored")
	check(lobby.router.roster().slot_settings(0).camera_mode == PlayerRoster.CAMERA_HOOD, "profile slot camera restored")
	check(lobby.router.roster().slot_settings(0).hud_scale == 1.5, "profile HUD scale restored")
	check(lobby.router.roster().slot_settings(1).hud_scale == 1.0, "guest gets defaults")
	var before: Dictionary = lobby.router.roster().snapshot()
	join(lobby, devices[0])
	check(lobby.router.roster().snapshot() == before, "duplicate press never joins twice")
	var fifth := PlayerRoster.Device.gamepad(3, "fifth-guid", "Fifth")
	lobby.attach_device(fifth)
	var refused: Dictionary = join(lobby, fifth)
	check(not refused["ok"], "fifth device refused")
	check(lobby.router.roster().player_count() == 4, "full roster remains unchanged")
	for slot in 4:
		lobby.set_ready(slot, true)
	var build_result: Dictionary = lobby.build_config()
	var config: Dictionary = lobby.validated_config().to_dictionary() if build_result["ok"] else {}
	check(config.get("host_slot", -1) == 0, "keyboard initiating host " + str(config.get("host_slot", -1)))
	check(config.get("players", []).size() == 4, "mixed config emitted")
	check(ProfileSchemaV2.default_profile()["unlocked_car_ids"].size() == 3, "loaners do not unlock profile cars")
	check(lobby.profile["unlocked_car_ids"].size() == 3, "profile remains starter-only")
	lobby.free()


func _test_config_refusals(courses: Array, cars: Array) -> void:
	var lobby = new_model(courses, cars)
	var pad := PlayerRoster.Device.gamepad(0, "guid", "Pad")
	lobby.attach_device(pad)
	join(lobby, pad)
	lobby.select_car(0, cars[11]["car_id"])
	lobby.set_ready(0, true)
	check(lobby.build_config()["ok"], "single-player local config allowed")
	var valid: Dictionary = lobby.validated_config().to_dictionary()
	check(ConfigScript.validate(valid).ok, "independent config validation")
	var bad := valid.duplicate(true)
	bad["players"][0]["car_id"] = "car.not_real"
	check(ConfigScript.validate(bad).code == "invalid_car", "unknown typed car refused")
	bad = valid.duplicate(true)
	bad["players"][0]["ready"] = false
	check(ConfigScript.validate(bad).code == "not_ready", "unready handoff refused")
	bad = valid.duplicate(true)
	bad["players"][0]["settings"]["hud_scale"] = 1.51
	check(ConfigScript.validate(bad).code == "invalid_settings", "out-of-range HUD refused")
	bad = valid.duplicate(true)
	bad["stock_loaners"] = false
	check(ConfigScript.validate(bad).code == "invalid_rewards", "garage/reward bypass refused")
	bad = valid.duplicate(true)
	bad["host_slot"] = 3
	check(ConfigScript.validate(bad).code == "invalid_host", "nonjoined host refused")
	bad = valid.duplicate(true)
	bad["players"][0]["binding_preset"]["deadzone"] = 1.0
	check(ConfigScript.validate(bad).code == "invalid_preset", "invalid preset refused")
	bad = valid.duplicate(true)
	bad["players"][0]["device_guid"] = "changed"
	check(ConfigScript.validate(bad).ok, "GUID itself is a validated fingerprint field")
	check(not ConfigScript.validate(null).ok, "null config refused")
	var invalid_screen := LocalLobbyScreen.new()
	check(not invalid_screen.initialize_model({"schema_version": 2}, courses, cars), "invalid profile refused")
	invalid_screen.free()
	check(lobby.select_car(0, "car.not_real")["code_name"] == "invalid_car", "lobby car refusal")
	check(lobby.selected_car(0) == cars[11]["car_id"], "car refusal preserves selection")
	lobby.free()


func _test_screen() -> void:
	root.size = Vector2i(1152, 648)
	root.content_scale_size = Vector2i(1152, 648)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_factor = 1.0
	var menu_scene: PackedScene = load("res://scenes/main_menu.tscn")
	check(menu_scene != null, "main menu scene loads")
	if menu_scene == null:
		return
	var menu_instance := menu_scene.instantiate()
	root.add_child(menu_instance)
	current_scene = menu_instance
	await process_frame
	var lobby_button: Button = menu_instance.get_node("Center/Panel/PracticeButton")
	var practice_button: Button = menu_instance.get_node("Center/Panel/JoinButton")
	check(lobby_button.is_visible_in_tree() and lobby_button.text == "Local Multiplayer Lobby", "real menu shows local lobby entry")
	check(lobby_button.pressed.is_connected(Callable(menu_instance, "_on_local_lobby_pressed")), "real menu button invokes lobby hook")
	check(practice_button.is_visible_in_tree() and practice_button.text == "Practice", "existing Practice entry retained")
	lobby_button.pressed.emit()
	await process_frame
	await process_frame
	var screen := current_scene as LocalLobbyScreen
	check(screen != null, "menu opens the actual lobby scene")
	if screen == null:
		return
	check(screen.model != null, "real scene loads catalogs/profile")
	if screen.model == null:
		return
	screen._test_emit_only = true
	var pad := PlayerRoster.Device.gamepad(0, "focus-guid", "Focus Pad")
	check(screen.attach_test_device(pad)["ok"], "scene device attach")
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_A))
	await process_frame
	check(screen.model.router.roster().player_count() == 1, "scene explicit controller join")
	# A horizontal stick edge can change the car without leaving its picker.
	screen._focus_action({"kind": "car", "slot": 0})
	var car_picker := root.gui_get_focus_owner() as OptionButton
	var old_car := screen.selected_car(0)
	screen.submit_test_frame(pad.id(), frame(0, [], 0.8))
	check(screen.selected_car(0) != old_car, "stick right changes the car")
	check(root.gui_get_focus_owner() == car_picker, "stick right leaves focus on the car picker")

	var new_car := screen.selected_car(0)
	screen.submit_test_frame(pad.id(), frame(0, [], 0.8))
	check(screen.selected_car(0) == new_car, "held right does not cycle again")
	screen.submit_test_frame(pad.id(), frame(), 0.8)
	var next_focus := root.gui_get_focus_owner()
	check(next_focus != car_picker, "stick down moves focus")
	check(screen.selected_car(0) == new_car, "stick down does not change the car")
	screen.submit_test_frame(pad.id(), frame(), 0.8)
	check(root.gui_get_focus_owner() == next_focus, "held down does not move focus again")
	screen.submit_test_frame(pad.id(), frame())
	screen.submit_test_frame(pad.id(), frame(), -0.8)
	check(root.gui_get_focus_owner() == car_picker, "stick up returns focus to the car picker")
	screen.submit_test_frame(pad.id(), frame())
	screen._back_button.grab_focus()
	# Exercise the actual controller-only navigation/activation path.
	var initial: Control = root.gui_get_focus_owner()
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_DPAD_DOWN))
	await process_frame
	check(root.gui_get_focus_owner() != initial, "controller down moves focus")
	var focused: Control = root.gui_get_focus_owner()
	var meta: Dictionary = focused.get_meta("lobby_action", {})
	check(not meta.is_empty(), "controller focus lands on slot action")
	for control in screen._focusables():
		if control is Button and control.has_meta("lobby_action") and control.get_meta("lobby_action") == {"kind": "ready", "slot": 0}:
			control.grab_focus()
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_A))
	await process_frame
	check(screen.model.router.roster().is_ready(0), "controller A manually readies focused slot")
	# Keyboard navigation reaches a real slot control and Enter readies it.
	var keyboard := PlayerRoster.Device.keyboard()
	screen.attach_test_device(keyboard)
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER]))
	await process_frame
	check(screen.model.router.roster().player_count() == 2, "scene keyboard explicit join")
	screen._course_option.grab_focus()
	var original_course: String = screen.selected_course
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_RIGHT]))
	check(screen.selected_course == original_course, "guest keyboard cannot change host course")
	for control in screen._focusables():
		if control.get_meta("lobby_action", {}) == {"kind": "ready", "slot": 1}:
			control.grab_focus()
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER]))
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER]))
	check(screen.model.router.roster().is_ready(1), "held Enter only readies keyboard slot once")
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER, KEY_DOWN]))
	await process_frame
	check(root.gui_get_focus_owner() != null, "keyboard focus exists")
	_layout_bounds(screen, "100")
	if not capture_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(capture_dir)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		check(image.save_png(capture_dir.path_join("local-lobby-100.png")) == OK, "100 percent capture saved")
	root.content_scale_factor = 1.5
	await process_frame
	await process_frame
	_layout_bounds(screen, "150")
	if not capture_dir.is_empty():
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		check(image.save_png(capture_dir.path_join("local-lobby-150.png")) == OK, "150 percent capture saved")
	screen.queue_free()
	await process_frame


func _layout_bounds(screen: Control, scale: String) -> void:
	var rect := screen.get_global_rect()
	var viewport := screen.get_viewport_rect().size
	check(rect.position.x >= -0.01 and rect.position.y >= -0.01, "lobby origin in bounds at " + scale)
	check(rect.end.x <= viewport.x + 0.01 and rect.end.y <= viewport.y + 0.01, "lobby root in bounds at " + scale)
	var all_inside := _check_bounds(screen, viewport)
	check(all_inside, "all visible controls remain inside scroll viewport at " + scale)
	check(screen._slots_box.get_child_count() == 4, "four slot panels visible at " + scale)
	check(not screen._start_button.disabled, "start enabled after both slots ready at " + scale)


func _check_bounds(node: Node, viewport: Vector2) -> bool:
	var inside := true
	for child in node.get_children():
		if child is Control and child.is_visible_in_tree():
			var rect: Rect2 = child.get_global_rect()
			if rect.position.x < -1.0 or rect.position.y < -1.0 or rect.end.x > viewport.x + 1.0:
				inside = false
		inside = _check_bounds(child, viewport) and inside
	return inside
