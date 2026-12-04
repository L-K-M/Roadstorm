extends SceneTree
## Real pinned menu and RaceWorld integration for solo Stock/Garage rules.
const MENU := "res://scenes/main_menu.tscn"
const RACE := "res://scenes/race.tscn"
const PRIMARY := "user://solo-config-fixture.json"
const BACKUP := PRIMARY + ".bak"
const Schema := preload("res://src/save/profile_schema_v2.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const Records := preload("res://src/modes/time_attack_records.gd")
const Medals := preload("res://src/modes/time_attack_medal_catalog.gd")
const ProfileSessionScript := preload("res://src/save/profile_session.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("SOLO_CONFIG_FAIL: " + label)

func _scene(path: String, limit := 180) -> Node:
	for _frame in limit:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			if path == MENU:
				# Let the previous scene release its audio before starting another.
				await create_timer(0.12).timeout
			return current_scene
	return null

func _select(option: OptionButton, value: String) -> void:
	for i in range(option.item_count):
		if str(option.get_item_metadata(i)) == value:
			option.select(i)
			return

func _same_motor(a: ArcadeMotor.MotorTuning, b: ArcadeMotor.MotorTuning) -> bool:
	if a.acceleration_curve.size() != b.acceleration_curve.size():
		return false
	for i in range(a.acceleration_curve.size()):
		if a.acceleration_curve[i].speed_m_s != b.acceleration_curve[i].speed_m_s or a.acceleration_curve[i].acceleration_m_s2 != b.acceleration_curve[i].acceleration_m_s2:
			return false
	for field in ["braking_acceleration_m_s2", "drag_aerodynamic", "drag_rolling", "yaw_gain_grip", "yaw_gain_drift", "max_yaw_rate_rad_s", "lateral_damping_grip_per_s", "lateral_damping_drift_per_s", "drift_exit_blend_time_s", "reverse_trigger_speed_m_s", "reverse_hold_time_s", "reverse_acceleration_m_s2", "reverse_top_speed_m_s", "surge_delta_m_s", "surge_duration_s", "surge_cooldown_s", "lateral_accel_grip_m_s2", "lateral_accel_drift_m_s2", "understeer_scrub_m_s2", "drift_rotation_base", "drift_rotation_steer_gain", "drift_rotation_throttle_gain", "drift_rotation_min", "stability_slip_ceiling_deg", "ordinary_speed_cap_m_s", "surge_speed_cap_m_s"]:
		if a.get(field) != b.get(field):
			return false
	return true

func _run() -> void:
	var profile := Schema.default_profile()
	profile["credits"] = 5000
	profile["upgrades"]["car.sparrow"]["purchased"]["engine"] = 1
	profile["upgrades"]["car.sparrow"]["equipped"]["engine"] = 1
	profile["upgrades"]["car.sparrow"]["purchased"]["tires"] = 1
	profile["upgrades"]["car.sparrow"]["equipped"]["tires"] = 1
	profile["upgrades"]["car.sparrow"]["paint_index"] = 2
	profile["upgrades"]["car.balanced_starter"]["purchased"]["engine"] = 1
	profile["upgrades"]["car.balanced_starter"]["equipped"]["engine"] = 1
	profile["checksum"] = ""
	profile = Schema.seal(profile).profile
	var session := ProfileSessionScript.new(PRIMARY, BACKUP, "player_one", "fixture")
	_check(session.save(profile).ok, "explicit private fixture saves")
	change_scene_to_file(MENU)
	var menu := await _scene(MENU) as MainMenuPlaceholder
	_check(menu != null, "real pinned menu scene loads")
	if menu == null:
		_finish()
		return
	menu._primary_path = PRIMARY
	menu._backup_path = BACKUP
	menu._load_profile()
	_select(menu._car_option, "car.sparrow")
	menu._refresh_garage()
	_check(menu._solo_configuration.selected == 0, "equipped profile still defaults to Stock")
	var bytes_before := FileAccess.get_file_as_string(PRIMARY)
	menu._solo_configuration.select(1)
	menu._refresh_garage()
	_check(menu._solo_configuration.selected == 1, "refresh keeps explicit Garage choice")
	menu._solo_configuration.select(0)
	_check(FileAccess.get_file_as_string(PRIMARY) == bytes_before, "option selection writes no profile")
	_check(menu._solo_configuration.get_parent() == menu.get_node("Center/Panel/Content/RaceCourses/QuickRaceOptions"), "existing focus container owns selector")
	# Stock Quick Race through the actual button and scene.
	menu._race_graybox_button.pressed.emit()
	var stock := await _scene(RACE) as RaceWorld
	_check(stock != null and stock._initialized, "real stock Quick Race starts: " + (stock.setup_error if stock else "missing"))
	if stock != null and stock._initialized:
		stock.set_physics_process(false)
		var recipes = stock._load_tuning()
		for id in stock.simulation.tuning_by_id:
			_check(_same_motor(stock.simulation.tuning_by_id[id], recipes["tuning"][stock._recipe_for_id[id]]), "stock bit-equal tuning " + id)
		for tick in 240:
			stock.advance_fixed_tick(stock._lab_command())
			if tick % 30 == 0:
				await process_frame
		_check(stock._ticks_advanced >= 240 and stock.last_step_error.is_empty(), "stock race advances real physics ticks")
		_check(stock.return_to_menu(), "stock race returns to menu")
		menu = await _scene(MENU) as MainMenuPlaceholder
	else:
		_finish()
		return
	if menu != null:
		menu._primary_path = PRIMARY
		menu._backup_path = BACKUP
		menu._load_profile()
		_select(menu._car_option, "car.sparrow")
		menu._refresh_garage()
	_check(menu._solo_configuration.selected == 0, "new menu starts in Stock")
	menu._solo_configuration.select(1)
	menu._race_graybox_button.pressed.emit()
	var garage := await _scene(RACE) as RaceWorld
	_check(garage != null and garage._initialized, "real Garage Quick Race starts: " + (garage.setup_error if garage else "missing"))
	if garage != null and garage._initialized:
		garage.set_physics_process(false)
		_check(garage.simulation.tuning_by_id.size() == 8, "human and seven AI participate")
		var recipes = garage._load_tuning()
		for id in garage.simulation.tuning_by_id:
			var recipe := str(garage._recipe_for_id[id])
			var actual: ArcadeMotor.MotorTuning = garage.simulation.tuning_by_id[id]
			var base: ArcadeMotor.MotorTuning = recipes["tuning"][recipe]
			_check(actual != base and is_equal_approx(actual.acceleration_curve[0].acceleration_m_s2, base.acceleration_curve[0].acceleration_m_s2 * 1.03), "Engine 1 exact acceleration " + id)
			_check(is_equal_approx(actual.ordinary_speed_cap_m_s, float(recipes["top_speed_m_s"][recipe]) * 1.015) and is_equal_approx(actual.surge_speed_cap_m_s, float(recipes["top_speed_m_s"][recipe]) * 1.015), "Engine 1 exact speed caps " + id)
			_check(is_equal_approx(actual.lateral_damping_grip_per_s, base.lateral_damping_grip_per_s * 1.05), "Tires 1 exact damping " + id)
			_check(is_equal_approx(actual.drift_exit_blend_time_s, base.drift_exit_blend_time_s / 1.05), "Tires 1 exact drift exit " + id)
		_check(garage._car_nodes[garage.HUMAN_ID].get_meta(&"paint_index") == 2, "human saved paint")
		for tick in 240:
			garage.advance_fixed_tick(garage._lab_command())
			if tick % 30 == 0:
				await process_frame
		_check(garage._ticks_advanced >= 240 and garage.last_step_error.is_empty(), "Garage race advances real physics ticks")
		_check(garage.return_to_menu(), "Garage race returns to menu")
		menu = await _scene(MENU) as MainMenuPlaceholder
		menu._primary_path = PRIMARY
		menu._backup_path = BACKUP
		menu._load_profile()
	_select(menu._car_option, "car.balanced_starter")
	menu._refresh_garage()
	_check(menu._solo_configuration.selected == 0, "car without equipped levels defaults Stock")
	menu._time_attack_button.pressed.emit()
	var ta_stock := await _scene(RACE) as RaceWorld
	_check(ta_stock != null and ta_stock._initialized, "real stock Time Attack starts")
	if ta_stock == null or not ta_stock._initialized:
		_finish()
		return
	ta_stock.set_physics_process(false)
	var stock_identity: Dictionary = ta_stock._time_attack_identity()
	var stock_key := Records.key_for_validated_identity(stock_identity)
	_check(stock_key == "ta1." + Schema.sha256_text(JSON.stringify({
		"course_id": stock_identity["course_id"], "car_id": "car.balanced_starter", "configuration": "stock",
		"configuration_hash": "bf11299ed6cfcaffbc7c5c7bfbc2b62741a66613414d13687e2c0538fdfd8803", "assists": "standard",
		"course_revision": stock_identity["course_revision"], "handling_revision": stock_identity["handling_revision"],
		"timer_rule_revision": Schema.sha256_text("roadstorm.time_attack_session.v1\n4.7.2-stable (official)"),
		"style_rule_revision": "roadstorm.time_attack.style.v1"}, "", true, true)), "stock canonical key is byte-compatible")
	_check(not Medals.for_identity(stock_identity, ta_stock._course_source_sha256, str(ta_stock._human_car["file_sha256"])).is_empty(), "stock medal candidate ready")
	var completed := ta_stock._time_attack.session.snapshot()
	completed["state"] = "completed"
	completed["accepted_gate_indices"] = completed["route_gate_indices"].duplicate()
	completed["next_route_ordinal"] = completed["route_gate_indices"].size()
	completed["lap_start_us"] = 1_000_000
	completed["clock_us"] = 2_000_000
	completed["lap_time_us"] = 1_000_000
	completed["last_invalidation"] = ""
	var stock_record := Records.record_attempt(profile, completed, "event-000000000001")
	_check(stock_record.ok and stock_record.get("record_key", "") == stock_key, "stock canonical record receipt: " + str(stock_record.get("message", "")))
	_check(ta_stock.return_to_menu(), "stock Time Attack returns")
	menu = await _scene(MENU) as MainMenuPlaceholder
	menu._primary_path = PRIMARY
	menu._backup_path = BACKUP
	menu._load_profile()
	_select(menu._car_option, "car.balanced_starter")
	menu._refresh_garage()
	menu._solo_configuration.select(1)
	menu._time_attack_button.pressed.emit()
	var ta_garage := await _scene(RACE) as RaceWorld
	_check(ta_garage != null and ta_garage._initialized, "real Garage Time Attack starts")
	if ta_garage == null or not ta_garage._initialized:
		_finish()
		return
	ta_garage.set_physics_process(false)
	var garage_identity: Dictionary = ta_garage._time_attack_identity()
	var garage_key := Records.key_for_validated_identity(garage_identity)
	_check(garage_key != stock_key, "garage record key distinct")
	_check(Medals.for_identity(garage_identity, ta_garage._course_source_sha256, str(ta_garage._human_car["file_sha256"])).is_empty(), "garage medal candidate negative control")
	_check(ta_garage._time_attack.session.snapshot()["medal_status"] == "ineligible", "real garage session has no standard medal")
	var same_car_stock := garage_identity.duplicate()
	same_car_stock["configuration"] = "stock"
	same_car_stock["configuration_hash"] = stock_identity["configuration_hash"]
	_check(Records.key_for_validated_identity(same_car_stock) != garage_key, "same car's Stock and Garage keys differ")
	var loadout := ta_garage._solo_loadout.loadout
	var paint: int = loadout["paint_index"]
	loadout["paint_index"] = (paint + 1) % 3
	_check(Records.key_for_validated_identity(ta_garage._time_attack_identity()) == garage_key, "paint keeps the same Time Attack key")
	loadout["paint_index"] = paint
	loadout["levels"]["engine"] += 1
	_check(Records.key_for_validated_identity(ta_garage._time_attack_identity()) != garage_key, "another Engine level has a distinct Time Attack key")
	loadout["levels"]["engine"] -= 1
	_check(FileAccess.get_file_as_string(PRIMARY) == bytes_before, "menu choices and race launches write no profile")
	for tick in 18000:
		if ta_garage.flow.snapshot()["state"] == GameFlow.State.RESULTS or not ta_garage.last_step_error.is_empty():
			break
		ta_garage.advance_fixed_tick(ta_garage._lab_command())
		if tick % 120 == 0:
			await process_frame
	var accepted := ta_garage.flow.accepted_result()
	var actual := ta_garage._time_attack.session.snapshot()
	_check(actual["state"] == "completed" and ta_garage.last_step_error.is_empty(),
		"Engine 1 Garage Comet completes a legal timed lap")
	_check(accepted.get("outcome") == GameFlow.Outcome.COMPLETED and not accepted.get("reward_eligible", true),
		"real Garage result is accepted without credit eligibility")
	_check(ta_garage._results.text.contains("Standard medals use stock Comet"), "Garage result shows medal eligibility")
	var saved := ta_garage._solo_profile_session.load()
	_check(saved.ok and saved.profile["records"].has(garage_key) and saved.profile["credits"] == profile["credits"],
		"Garage lap saves its distinct record without changing credits")
	if saved.ok and saved.profile["records"].has(garage_key):
		var ghost: Dictionary = saved.profile["ghost_index"].get(garage_key, {})
		_check(not ghost.is_empty() and TimeAttackGhostStore.new().load(ghost, actual["identity"]).ok,
			"Garage lap saves and reloads its exact ghost")
	_check(ta_garage.return_to_menu(), "Garage Time Attack closes through the normal menu")
	menu = await _scene(MENU) as MainMenuPlaceholder
	if menu != null:
		menu._select_profile_slot(0)
		_check(menu._solo_configuration.selected == 0 and menu._solo_configuration.is_item_disabled(1),
			"Guest is offered Stock and cannot select Garage")
	else:
		_check(false, "menu returns before the Guest check")
	await process_frame
	await create_timer(0.12).timeout
	_finish()

func _finish() -> void:
	print("SOLO_CONFIG_SUMMARY ", JSON.stringify({"pass": failures.is_empty(), "checks": checks, "failed": failures.size(), "failures": failures}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)
