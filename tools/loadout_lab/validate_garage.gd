extends SceneTree
## Real Menu -> Garage -> ProfileSession -> Career RaceWorld integration.

const MENU := "res://scenes/main_menu.tscn"
const RACE := "res://scenes/race.tscn"
const PRIMARY := "user://garage-test-profile.json"
const BACKUP := "user://garage-test-profile.json.bak"
const ProfileSessionScript := preload("res://src/save/profile_session.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const Loadout := preload("res://src/progression/loadout.gd")

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)
		printerr("GARAGE_FAIL: " + label)


func _run() -> void:
	var profile := Schema.default_profile()
	profile["credits"] = 5000
	profile["cups"]["cup.coastal"] = {"completed_event_ids": ["legacy-event"], "points": 10, "roster": []}
	profile["unlocked_car_ids"].append("car.trailbox")
	profile["upgrades"]["car.trailbox"] = profile["upgrades"]["car.sparrow"].duplicate(true)
	var sealed := Schema.seal(profile)
	_check(sealed.ok, "temporary profile seals")
	if not sealed.ok:
		_finish()
		return
	var session := ProfileSessionScript.new(PRIMARY, BACKUP, "player_one", "garage-fixture")
	var saved := session.save(sealed.profile)
	_check(saved.ok, "temporary profile saves in the runner's private user directory")
	var original_records: Dictionary = saved.profile["records"].duplicate(true)
	var original_cups: Dictionary = saved.profile["cups"].duplicate(true)
	var original_cars: Array = saved.profile["unlocked_car_ids"].duplicate()
	change_scene_to_file(MENU)
	var menu := (await _await_scene(MENU, 600)) as MainMenuPlaceholder
	_check(menu != null, "ordinary Main Menu loads")
	if menu == null:
		_finish()
		return
	# The menu has already loaded its private default. Rebind it to the named
	# temporary fixture and reload through the same production session path.
	menu._primary_path = PRIMARY
	menu._backup_path = BACKUP
	menu._load_profile()
	_check(menu._has_valid_profile and not menu._garage_panel.visible, "Garage starts closed with a saved profile")
	menu._name_edit.text = "Pending menu edit"
	menu._garage_button.pressed.emit()
	_check(menu._garage_panel.visible, "Garage button opens its controls")
	var paint_buttons := menu._garage_panel._paint_buttons
	_check_paint_choice(paint_buttons[0], "Hatch Gold", "ffd14f")
	_check_paint_choice(paint_buttons[1], "Sparrow Blue", "84d8f6")
	_check_paint_choice(paint_buttons[2], "Spring Leaf", "8ae26c")
	_check_paint_choice(paint_buttons[3], "Peach Rocket", "fdb34b")
	_check(menu._garage_panel._buy_buttons[Loadout.Category.ENGINE].has_focus(), "Garage button receives normal keyboard/gamepad focus")
	menu._garage_panel.mutation_requested.emit(Loadout.Category.ENGINE, -1)
	var bought := ProfileSessionScript.new(PRIMARY, BACKUP).load()
	_check(bought.ok and bought.profile["credits"] == 4200, "Engine purchase is durable before success is reported")
	_check(menu._name_edit.text == "Pending menu edit" and bought.profile["display_name"] == profile["display_name"], "Garage purchase preserves the unsaved menu draft without persisting it")
	_check(bought.profile["upgrades"]["car.sparrow"]["purchased"]["engine"] == 1, "purchase records the represented Engine level")
	menu._garage_panel.mutation_requested.emit(Loadout.Category.ENGINE, 1)
	var equipped := ProfileSessionScript.new(PRIMARY, BACKUP).load()
	_check(equipped.ok and equipped.profile["upgrades"]["car.sparrow"]["equipped"]["engine"] == 1, "Engine equip is durable")
	_check(equipped.profile["credits"] == 4200, "equip is free")
	menu._garage_panel.mutation_requested.emit(Loadout.Category.TIRES, -1)
	menu._garage_panel.mutation_requested.emit(Loadout.Category.TIRES, 1)
	var with_tires := ProfileSessionScript.new(PRIMARY, BACKUP).load()
	_check(with_tires.ok and with_tires.profile["credits"] == 3400 and with_tires.profile["upgrades"]["car.sparrow"]["equipped"]["tires"] == 1, "Tires purchase and equip are durable")
	menu._garage_panel.paint_requested.emit(2)
	var painted := ProfileSessionScript.new(PRIMARY, BACKUP).load()
	_check(painted.ok and painted.profile["upgrades"]["car.sparrow"]["paint_index"] == 2 and painted.profile["credits"] == 3400, "paint selection is free and durable")
	_check(paint_buttons[2].button_pressed and not paint_buttons[0].button_pressed, "selected paint keeps a non-color pressed cue")
	var before_pending := painted.profile.duplicate(true)
	menu._garage_panel.mutation_requested.emit(Loadout.Category.CHASSIS, -1)
	var after_pending := ProfileSessionScript.new(PRIMARY, BACKUP).load()
	_check(after_pending.profile == before_pending, "pending Chassis spends nothing and publishes nothing")
	_check(menu._garage_panel._buy_buttons[Loadout.Category.CHASSIS].disabled, "Chassis purchase is visibly pending and disabled")
	_check(after_pending.profile["records"] == original_records and after_pending.profile["cups"] == original_cups and after_pending.profile["unlocked_car_ids"] == original_cars, "Garage preserves records, cups and awarded cars")
	# A second writer advances the same generation. The menu's next candidate
	# must be refused, and its already published snapshot must stay unchanged.
	var other_session := ProfileSessionScript.new(PRIMARY, BACKUP, "player_one", "other-writer")
	var other := other_session.load()
	var advanced := other.profile.duplicate(true)
	advanced["generation"] += 1
	advanced["checksum"] = ""
	advanced = Schema.seal(advanced).profile
	_check(other_session.save(advanced).ok, "other writer advances the temporary profile")
	var published_before: Dictionary = FlowScene.profile_snapshot.duplicate(true)
	menu._garage_panel.mutation_requested.emit(Loadout.Category.TIRES, -1)
	var stale_disk := ProfileSessionScript.new(PRIMARY, BACKUP).load()
	_check(stale_disk.profile["generation"] == advanced["generation"] and stale_disk.profile["credits"] == advanced["credits"], "stale Garage write is refused on disk")
	_check(FlowScene.profile_snapshot == published_before, "stale Garage candidate is never published")
	menu._garage_button.pressed.emit()
	_check(not menu._garage_panel.visible, "Garage can close after a rejected write")
	menu._load_profile()
	_check(not menu._profile_write_refused and menu._has_valid_profile, "explicit reload restores a writable Garage")
	menu._car_option.select(0)
	menu._garage_button.pressed.emit()
	_check(menu._garage_panel.visible and paint_buttons[2].button_pressed, "saved paint is selected after a profile reload")
	var original_car := menu._car_option.selected
	for index in menu._car_option.item_count:
		if menu._car_option.get_item_metadata(index) == "car.trailbox":
			menu._car_option.select(index)
			break
	menu._refresh_garage()
	_check_paint_choice(paint_buttons[0], "Rally Apricot", "ffc05d")
	_check(paint_buttons[0].button_pressed and not paint_buttons[2].button_pressed, "changing cars refreshes the selected paint")
	menu._car_option.select(original_car)
	menu._refresh_garage()
	menu._career_cup.select(1)
	menu._refresh_career()
	menu._career_button.pressed.emit()
	var race := (await _await_scene(RACE, 900)) as RaceWorld
	_check(race != null and race._initialized, "actual Career race enters with the saved Garage: " + (race.setup_error if race != null else "no scene"))
	if race == null or not race._initialized:
		_finish()
		return
	_check(race._car_nodes[race.HUMAN_ID].get_meta(&"paint_index") == 2, "race uses the saved paint")
	var stock = race._load_tuning()["tuning"]["sparrow"]
	var actual = race.simulation.tuning_by_id[race.HUMAN_ID]
	_check(is_equal_approx(actual.acceleration_curve[0].acceleration_m_s2, stock.acceleration_curve[0].acceleration_m_s2 * 1.03), "Career human uses the real Engine 1 acceleration effect")
	var source: Dictionary = race._human_car["source"]
	var expected_cap := float(source["engine"]["top_speed_kmh"]) / 3.6 * 1.015
	_check(is_equal_approx(actual.ordinary_speed_cap_m_s, expected_cap) and is_equal_approx(actual.surge_speed_cap_m_s, expected_cap), "Career human uses the real Engine 1 ordinary and surge caps")
	_check(race._human_car["garage_effects"]["engine"]["level"] == 1, "gameplay entry records the applied Garage effect")
	_check(is_equal_approx(actual.lateral_damping_grip_per_s, stock.lateral_damping_grip_per_s * 1.05), "Career human uses the real Tires 1 damping effect")
	_check(is_equal_approx(actual.drift_exit_blend_time_s, stock.drift_exit_blend_time_s / 1.05), "Career human uses the real Tires 1 drift exit")
	_check(race.return_to_menu(), "Career can return through the normal menu")
	_check(await _await_scene(MENU, 600) is MainMenuPlaceholder, "Main Menu reopens after Career")
	_finish()


func _await_scene(path: String, frames: int) -> Node:
	for _frame in frames:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null


func _finish() -> void:
	var summary := {"schema": "roadstorm.garage_integration.v1", "pass": _failures.is_empty(), "checks": _checks, "failed": _failures.size(), "failures": _failures}
	print("GARAGE_INTEGRATION_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check_paint_choice(button: Button, expected_label: String, expected_hex: String) -> void:
	_check(button.text == expected_label, "paint label reads " + expected_label)
	if button.icon == null:
		_check(false, "missing swatch for " + expected_label)
		return
	var image := button.icon.get_image()
	var center := image.get_pixelv(Vector2i(Vector2(image.get_size()) * 0.5))
	_check(center.to_html(false) == expected_hex, "authored swatch color for " + expected_label)
