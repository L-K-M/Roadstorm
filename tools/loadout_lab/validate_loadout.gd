extends SceneTree
## Focused pinned-Godot checks for GarageLoadout. All fixtures are procedural.

const Loadout := preload("res://src/progression/loadout.gd")
const SchemaScript := preload("res://src/save/profile_schema_v2.gd")
const HandlingScript := preload("res://src/data/handling_definition.gd")
const RecipeTuning := preload("res://src/race/race_recipe_tuning.gd")
const MotorScript := preload("res://src/simulation/arcade_motor.gd")
const MotorTuning := MotorScript.MotorTuning

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_stock_and_migration()
	_purchase_and_equip()
	_full_ladder()
	_effects_and_motor_refusals()
	_engine_motor_behavior()
	_tires_motor_behavior()
	_contexts_and_paint()
	_determinism_and_refusals()
	var summary := {
		"schema": "roadstorm.loadout_lab.v1",
		"rules_revision": Loadout.RULES_REVISION,
		"pass": _failures.is_empty(),
		"checks": _checks,
		"failed": _failures.size(),
		"failures": _failures.slice(0, 40),
	}
	print("LOADOUT_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)
		printerr("FAIL: " + label)


func _profile(credits := 0) -> Dictionary:
	var profile := SchemaScript.default_profile()
	profile["credits"] = credits
	var sealed := SchemaScript.seal(profile)
	assert(sealed.ok)
	return sealed.profile


func _handling() -> HandlingScript:
	var handling := HandlingScript.new()
	handling.definition_id = "car.balanced_starter.handling"
	handling.display_name = "Procedural handling"
	handling.revision = "0.1.0"
	handling.status = HandlingScript.Status.PROVISIONAL
	handling.acceleration_curve_speeds_m_s = [0.0, 20.0, 60.0]
	handling.acceleration_curve_accelerations_m_s2 = [8.0, 6.0, 1.0]
	handling.braking_acceleration_m_s2 = 12.0
	handling.drag_aerodynamic = 0.002
	handling.drag_rolling = 0.2
	handling.yaw_gain_grip = 0.12
	handling.yaw_gain_drift = 0.09
	handling.lateral_damping_grip_per_s = 4.0
	handling.lateral_damping_drift_per_s = 2.0
	handling.reverse_trigger_speed_m_s = 1.0
	handling.reverse_hold_time_s = 0.3
	handling.reverse_acceleration_m_s2 = 3.0
	handling.reverse_top_speed_m_s = 8.0
	return handling


func _motor() -> MotorTuning:
	var converted := RecipeTuning.from_handling(_handling())
	assert(converted != null)
	return converted


func _stock_and_migration() -> void:
	var migrated := SchemaScript.migrate_v1({
		"schema_version": 1, "profile_id": "legacy", "display_name": "Legacy",
		"generation": 4, "settings": {"music_volume": 0.5, "effects_volume": 0.5, "units": "metric"},
		"progress": {"races_completed": 2, "wins": 0, "best_lap_ms": 90000},
	})
	_check(migrated.ok and migrated.migrated, "valid legacy v1 migrates")
	_check(migrated.profile["credits"] == 0, "migration grants no credits")
	var bought := Loadout.purchase(migrated.profile, "car.balanced_starter", Loadout.Category.ENGINE)
	_check(not bought.ok and bought.code == "insufficient-credits", "migrated profile cannot invent a purchase")
	var unchanged := Loadout.equip(migrated.profile, "car.balanced_starter", Loadout.Category.ENGINE, 0)
	_check(unchanged.ok and unchanged.code == Loadout.CODE_UNCHANGED, "migrated stock equip is a no-op")
	_check(unchanged.profile["generation"] == 4, "no-op equip preserves generation")
	var locked := Loadout.purchase(_profile(10000), "car.trailbox", Loadout.Category.ENGINE)
	_check(not locked.ok and locked.code == "car-locked", "reward car stays locked without a cup award")


func _purchase_and_equip() -> void:
	var original := _profile(5000)
	var before := JSON.stringify(original, "", true, true)
	var first := Loadout.purchase(original, "car.balanced_starter", Loadout.Category.ENGINE)
	_check(first.ok and SchemaScript.validate(first.profile).ok, "level 1 purchase is schema-ready")
	_check(first.credits_spent == 800 and first.profile["credits"] == 4200, "level 1 costs 800")
	_check(first.profile["upgrades"]["car.balanced_starter"]["purchased"]["engine"] == 1, "purchase records level 1")
	_check(first.profile["upgrades"]["car.balanced_starter"]["equipped"]["engine"] == 0, "purchase does not auto-equip")
	_check(JSON.stringify(original, "", true, true) == before, "purchase does not mutate its input")
	var second := Loadout.purchase(first.profile, "car.balanced_starter", Loadout.Category.ENGINE)
	_check(second.ok and second.credits_spent == 1600 and second.profile["credits"] == 2600, "level 2 costs another 1600")
	_check(second.ok and SchemaScript.validate(second.profile).ok, "full engine level remains persistence-ready")
	var capped := Loadout.purchase(second.profile, "car.balanced_starter", Loadout.Category.ENGINE)
	_check(not capped.ok and capped.code == "purchase-cap", "purchase cap is level 2")
	var equipped_one := Loadout.equip(second.profile, "car.balanced_starter", Loadout.Category.ENGINE, 1)
	var equipped := Loadout.equip(equipped_one.profile, "car.balanced_starter", Loadout.Category.ENGINE, 2)
	_check(equipped.ok and equipped.profile["upgrades"]["car.balanced_starter"]["equipped"]["engine"] == 2, "equip sets the requested level without stacking. First %s. Second %s." % [equipped_one.message, equipped.message])
	var invalid := Loadout.equip(second.profile, "car.balanced_starter", Loadout.Category.ENGINE, 3)
	_check(not invalid.ok and invalid.code == "invalid-level", "level 3 exceeds the profile contract")
	var repeat := Loadout.equip(equipped.profile, "car.balanced_starter", Loadout.Category.ENGINE, 2)
	_check(repeat.ok and repeat.code == Loadout.CODE_UNCHANGED, "repeated equip does not stack")
	_check(repeat.ok and equipped.ok and repeat.profile["generation"] == equipped.profile["generation"], "repeated equip does not advance generation")
	var unequipped := Loadout.equip(equipped.profile, "car.balanced_starter", Loadout.Category.ENGINE, 0)
	_check(unequipped.ok and equipped.ok and unequipped.profile["credits"] == equipped.profile["credits"], "unequip is free and preserves purchases")
	var illegal := Loadout.equip(_profile(10000), "car.balanced_starter", Loadout.Category.TIRES, 1)
	_check(not illegal.ok and illegal.code == "not-purchased", "cannot equip above purchased cap")
	var negative := Loadout.equip(_profile(), "car.balanced_starter", Loadout.Category.TIRES, -1)
	_check(not negative.ok and negative.code == "invalid-level", "negative equip is refused")
	var poor := Loadout.purchase(_profile(799), "car.balanced_starter", Loadout.Category.TIRES)
	_check(not poor.ok and poor.code == "insufficient-credits", "insufficient credits are refused")


func _full_ladder() -> void:
	var profile := _profile(7200)
	for category in [Loadout.Category.ENGINE, Loadout.Category.TIRES]:
		for _level in range(2):
			var bought := Loadout.purchase(profile, "car.balanced_starter", category)
			_check(bought.ok, "represented-tree purchase succeeds")
			if bought.ok:
				profile = bought.profile
	_check(profile["credits"] == 2400, "represented Engine and Tires trees cost 4800")
	for category_name in ["engine", "tires"]:
		_check(profile["upgrades"]["car.balanced_starter"]["purchased"][category_name] == 2, "%s reaches level 2" % category_name)
	var before_chassis := profile.duplicate(true)
	var chassis := Loadout.purchase(profile, "car.balanced_starter", Loadout.Category.CHASSIS)
	_check(not chassis.ok and chassis.code == "unrepresentable-effects", "Chassis purchase is pending and refused")
	_check(profile == before_chassis and chassis.credits_spent == 0, "pending Chassis spends no credits or generation")
	var economy := Loadout.economy_reference()
	_check(economy["ok"] and economy["mean_credits_per_finish"] == 975.0 and economy["finishes"] == 8, "RewardRules economy reference reaches 7200 in eight finishes")


func _effects_and_motor_refusals() -> void:
	var levels := {"engine": 2, "tires": 2, "chassis": 2}
	var effects := Loadout.effect_summary(levels)
	_check(effects.ok, "maximum effect summary is valid")
	_check(float(effects.effects["engine"]["acceleration_multiplier"]) == 1.06, "engine acceleration maximum is exactly 6%")
	_check(float(effects.effects["engine"]["top_speed_cap_multiplier"]) == 1.03, "engine top-speed maximum is exactly 3%")
	_check(float(effects.effects["tires"]["grip_lateral_damping_multiplier"]) == 1.10, "tires use one stock-relative factor")
	_check(float(effects.effects["tires"]["drift_lateral_damping_multiplier"]) == 1.0, "tires leave drift damping unchanged")
	_check(float(effects.effects["chassis"]["impact_speed_loss_factor"]) == 0.90, "chassis impact factor is stock-relative")
	_check((effects.effects["unrepresentable_motor_fields"] as Array) == ["motor.steering_yaw_response_gain", "motor.impact_speed_loss_factor"], "only unavailable Chassis fields are named")
	for category in Loadout.CATEGORY_NAMES:
		var one := {"engine": 0, "tires": 0, "chassis": 0}
		one[category] = 1
		var applied_one := Loadout.apply_to_motor(_motor(), one, 50.0)
		if category == "chassis":
			_check(not applied_one.ok and applied_one.code == "unrepresentable-effects", "non-stock Chassis is not partially applied")
		else:
			_check(applied_one.ok, "%s level is represented in real motor physics" % category)
	var stock := _motor()
	var applied := Loadout.apply_to_motor(stock, {"engine": 0, "tires": 0, "chassis": 0})
	_check(applied.ok and applied.motor != stock, "stock application returns an independent tuning")
	_check(_motor_bit_equal(stock, applied.motor), "0/0/0 motor is bit-equivalent")
	_check(_motor_bit_equal(stock, applied.motor.copy()), "motor copy remains bit-equivalent")
	var invalid := {"engine": 3, "tires": 0, "chassis": 0}
	_check(not Loadout.effect_summary(invalid).ok, "level 3 effect is refused")
	_check(not Loadout.apply_to_motor(null, {"engine": 0, "tires": 0, "chassis": 0}).ok, "null stock motor is refused")


func _contexts_and_paint() -> void:
	var profile := _profile()
	profile["upgrades"]["car.balanced_starter"]["purchased"]["engine"] = 2
	profile["upgrades"]["car.balanced_starter"]["equipped"]["engine"] = 2
	profile["upgrades"]["car.balanced_starter"]["paint_index"] = 3
	profile["checksum"] = ""
	profile = SchemaScript.seal(profile).profile
	var showroom := Loadout.resolve(profile, "car.balanced_starter", Loadout.Context.SHOWROOM)
	_check(showroom.ok and showroom.loadout["levels"]["engine"] == 2 and showroom.loadout["paint_index"] == 3, "showroom uses saved loadout and paint")
	var stock := Loadout.resolve({}, "car.thunderbrick", Loadout.Context.EXHIBITION_STOCK, 2)
	_check(stock.ok and stock.loadout["loaner"] and not stock.loadout["progression_written"], "exhibition stock resolves a loaner without progression")
	_check(stock.loadout["levels"] == {"engine": 0, "tires": 0, "chassis": 0}, "exhibition stock forces 0/0/0")
	_check(stock.loadout["paint_index"] == 2, "exhibition paint is cosmetic")
	var forbidden := Loadout.resolve(profile, "car.balanced_starter", Loadout.Context.EXHIBITION_STOCK)
	_check(not forbidden.ok and forbidden.code == "stock-profile-forbidden", "stock resolution cannot consume career progression")
	var solo_stock := Loadout.resolve(profile, "car.balanced_starter", Loadout.Context.QUICK_RACE_STOCK)
	_check(solo_stock.ok and solo_stock.loadout["levels"]["engine"] == 0 and not solo_stock.loadout["loaner"], "solo stock uses garage ownership without upgrades")
	var rush_locked := Loadout.resolve(profile, "car.thunderbrick", Loadout.Context.ARCADE_RUSH)
	_check(not rush_locked.ok and rush_locked.code == "car-locked", "stock Arcade Rush still uses the unlocked collection")
	var career := Loadout.resolve(profile, "car.balanced_starter", Loadout.Context.CAREER)
	_check(career.ok and career.loadout["levels"]["engine"] == 2, "career uses equipped levels")
	var locked := Loadout.resolve(profile, "car.trailbox", Loadout.Context.CAREER)
	_check(not locked.ok and locked.code == "car-locked", "career refuses locked cars")
	var painted := Loadout.select_paint(profile, "car.balanced_starter", 1)
	_check(painted.ok and painted.credits_spent == 0 and painted.profile["credits"] == 0, "showroom paint is free")
	_check(painted.ok and painted.profile["upgrades"]["car.balanced_starter"]["paint_index"] == 1, "paint selection is persisted in candidate")
	var bad_paint := Loadout.select_paint(profile, "car.balanced_starter", 4)
	_check(not bad_paint.ok and bad_paint.code == "invalid-paint", "paint outside four slots is refused")
	var motor := Loadout.resolve_motor(profile, "car.balanced_starter", Loadout.Context.CAREER, _motor(), -1, 50.0)
	_check(motor.ok and motor.loadout["levels"]["engine"] == 2, "career motor wiring applies the represented Engine loadout")
	var stock_motor := Loadout.resolve_motor({}, "car.thunderbrick", Loadout.Context.EXHIBITION_STOCK, _motor())
	_check(stock_motor.ok and _motor_bit_equal(stock_motor.motor, _motor()), "exhibition stock motor is bit-equivalent")


func _determinism_and_refusals() -> void:
	var profile := _profile(5000)
	var first := Loadout.purchase(profile, "car.balanced_starter", Loadout.Category.TIRES)
	var second := Loadout.purchase(profile, "car.balanced_starter", Loadout.Category.TIRES)
	_check(JSON.stringify(first.profile, "", true, true) == JSON.stringify(second.profile, "", true, true), "identical purchases are deterministic")
	var resolved_a := Loadout.resolve(first.profile, "car.balanced_starter", Loadout.Context.SHOWROOM)
	var resolved_b := Loadout.resolve(first.profile, "car.balanced_starter", Loadout.Context.SHOWROOM)
	_check(resolved_a.configuration_hash == resolved_b.configuration_hash, "configuration hash is deterministic")
	var corrupt := profile.duplicate(true)
	corrupt["credits"] = 9999
	var refused := Loadout.purchase(corrupt, "car.balanced_starter", Loadout.Category.TIRES)
	_check(not refused.ok and refused.code.begins_with("invalid-profile:"), "stale checksum is refused")
	var bad_category := Loadout.purchase(profile, "car.balanced_starter", 99)
	_check(not bad_category.ok and bad_category.code == "invalid-category", "invalid category is refused")
	var bad_car := Loadout.resolve({}, "car.unknown", Loadout.Context.EXHIBITION_STOCK)
	_check(not bad_car.ok and bad_car.code == "invalid-car", "unknown car is refused")


func _engine_motor_behavior() -> void:
	var stock := _motor()
	var one := Loadout.apply_to_motor(stock, {"engine": 1, "tires": 0, "chassis": 0}, 50.0)
	var two := Loadout.apply_to_motor(stock, {"engine": 2, "tires": 0, "chassis": 0}, 50.0)
	_check(one.ok and is_equal_approx(one.motor.acceleration_curve[0].acceleration_m_s2, 8.24), "Engine 1 scales stock acceleration by 3%")
	_check(two.ok and is_equal_approx(two.motor.acceleration_curve[0].acceleration_m_s2, 8.48), "Engine 2 scales stock acceleration by 6%")
	_check(is_equal_approx(one.motor.ordinary_speed_cap_m_s, 50.75) and is_equal_approx(one.motor.surge_speed_cap_m_s, 50.75), "Engine 1 uses matching 1.5% ordinary and surge caps")
	_check(is_equal_approx(two.motor.ordinary_speed_cap_m_s, 51.5), "Engine 2 uses a 3% cap")
	_check(stock.acceleration_curve[0].acceleration_m_s2 == 8.0 and is_inf(stock.ordinary_speed_cap_m_s), "Engine application does not mutate stock")
	var command := DriverCommand.new()
	command.throttle = 1.0
	var slow := CarState.new()
	var upgraded_step: Variant = MotorScript.propose(slow, command, one.motor)
	var stock_step := MotorScript.propose(slow, command, stock)
	_check(upgraded_step != null and stock_step != null and upgraded_step.state.velocity_m_s.y > stock_step.state.velocity_m_s.y, "real Engine step accelerates above stock")
	var just_below := CarState.new()
	just_below.velocity_m_s.y = 50.74
	var cap_motor := one.motor.copy()
	cap_motor.drag_aerodynamic = 0.0
	cap_motor.drag_rolling = 0.0
	var at_cap := MotorScript.propose(just_below, command, cap_motor)
	_check(at_cap != null and is_equal_approx(at_cap.state.velocity_m_s.y, 50.75),
		"new throttle stops exactly at the cap when a single step would exceed it")
	var incomplete := Loadout.apply_to_motor(stock, {"engine": 1, "tires": 0, "chassis": 0})
	_check(not incomplete.ok and incomplete.code == "invalid-stock-top-speed",
		"the Engine upgrade requires a finite stock cap")
	var over := CarState.new()
	over.velocity_m_s.y = 55.0
	var over_step := MotorScript.propose(over, command, one.motor)
	var coast_command := DriverCommand.new()
	var coast_step := MotorScript.propose(over, coast_command, one.motor)
	_check(over_step != null and over_step.state.velocity_m_s == coast_step.state.velocity_m_s, "over-cap throttle preserves momentum without new drive")
	_check(coast_step != null and coast_step.state.velocity_m_s.y < 55.0, "over-cap coasting still applies drag")
	var surge_step := MotorScript.propose(over, coast_command, one.motor, MotorScript.DT, 0.0, 1.0, 2.0)
	_check(surge_step != null and surge_step.state.velocity_m_s.y < 55.0, "surge cannot add speed above an upgraded cap")
	var negative := Loadout.apply_to_motor(stock, {"engine": -1, "tires": 0, "chassis": 0})
	_check(not negative.ok, "negative Engine level is refused")


func _tires_motor_behavior() -> void:
	var stock := _motor()
	var one := Loadout.apply_to_motor(stock, {"engine": 0, "tires": 1, "chassis": 0})
	var two := Loadout.apply_to_motor(stock, {"engine": 0, "tires": 2, "chassis": 0})
	_check(one.ok and is_equal_approx(one.motor.lateral_damping_grip_per_s, 4.2), "Tires 1 scales grip damping by 5%")
	_check(two.ok and is_equal_approx(two.motor.lateral_damping_grip_per_s, 4.4), "Tires 2 scales grip damping by 10%")
	_check(one.ok and one.motor.lateral_damping_drift_per_s == stock.lateral_damping_drift_per_s, "Tires leave drift damping unchanged")
	_check(one.ok and is_equal_approx(one.motor.drift_exit_blend_time_s, 0.35 / 1.05), "Tires 1 divides recovery exit time")
	_check(two.ok and is_equal_approx(two.motor.drift_exit_blend_time_s, 0.35 / 1.10), "Tires 2 divides recovery exit time")
	var sliding := CarState.new()
	sliding.velocity_m_s = Vector2(8.0, 20.0)
	var command := DriverCommand.new()
	var stock_step := MotorScript.propose(sliding, command, stock)
	var tire_step := MotorScript.propose(sliding, command, one.motor)
	_check(stock_step != null and tire_step != null and absf(tire_step.state.lateral_speed_m_s()) < absf(stock_step.state.lateral_speed_m_s()), "Tires produce stronger real grip damping")
	_check(_motor_bit_equal(stock, Loadout.apply_to_motor(stock, {"engine": 0, "tires": 0, "chassis": 0}).motor), "stock remains bit-identical with Tires support")


func _motor_bit_equal(a: MotorTuning, b: MotorTuning) -> bool:
	for field in ["drift_exit_blend_time_s", "ordinary_speed_cap_m_s", "braking_acceleration_m_s2", "drag_aerodynamic", "drag_rolling", "yaw_gain_grip", "yaw_gain_drift", "max_yaw_rate_rad_s", "lateral_damping_grip_per_s", "lateral_damping_drift_per_s", "reverse_trigger_speed_m_s", "reverse_hold_time_s", "reverse_acceleration_m_s2", "reverse_top_speed_m_s", "surge_delta_m_s", "surge_duration_s", "surge_cooldown_s", "lateral_accel_grip_m_s2", "lateral_accel_drift_m_s2", "understeer_scrub_m_s2", "drift_rotation_base", "drift_rotation_steer_gain", "drift_rotation_throttle_gain", "drift_rotation_min", "stability_slip_ceiling_deg", "surge_speed_cap_m_s"]:
		if var_to_bytes(a.get(field)) != var_to_bytes(b.get(field)):
			return false
	if a.acceleration_curve.size() != b.acceleration_curve.size():
		return false
	for index in range(a.acceleration_curve.size()):
		if var_to_bytes(a.acceleration_curve[index].speed_m_s) != var_to_bytes(b.acceleration_curve[index].speed_m_s):
			return false
		if var_to_bytes(a.acceleration_curve[index].acceleration_m_s2) != var_to_bytes(b.acceleration_curve[index].acceleration_m_s2):
			return false
	return true
