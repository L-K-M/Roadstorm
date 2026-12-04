class_name GarageLoadout
extends RefCounted
## Pure garage loadout rules for the bounded J45 slice.
##
## The API never touches disk, the scene tree, a clock or a catalog. Every
## mutation validates its input, works on a deep copy and returns a new sealed
## candidate. Purchase and equip order cannot stack effects: effects are always
## computed once from the final equipped integer levels against stock.
##
## Engine and Tires levels have real stock-relative motor effects. Chassis
## remains refused atomically because its authorized impact-loss seam is not
## represented by every race backend. `effect_summary()` remains the complete
## design-level result.

const RULES_REVISION := "roadstorm.garage_loadout.j45.v1"
const Upgrade := preload("res://src/data/upgrade_definition.gd")
const MAX_LEVEL := Upgrade.LEVEL_MAX
const PRICE_BY_LEVEL := Upgrade.PRICE_BY_LEVEL
const FULL_GARAGE_COST := 3 * (PRICE_BY_LEVEL[1] + PRICE_BY_LEVEL[2])
const PAINT_COUNT := 4
const CODE_OK := "ok"
const CODE_UNCHANGED := "unchanged"

const SchemaScript := preload("res://src/save/profile_schema_v2.gd")
const RewardScript := preload("res://src/progression/reward_rules.gd")
const MotorScript := preload("res://src/simulation/arcade_motor.gd")
const MotorTuning := MotorScript.MotorTuning

enum Category { ENGINE, TIRES, CHASSIS }

## CAREER and garage contexts use the selected profile's saved loadout.
## Stock contexts ignore profile upgrades and expose catalog cars as loaners.
## Paint remains cosmetic in every context and never changes motor values.
enum Context {
	SHOWROOM,
	CAREER,
	QUICK_RACE_STOCK,
	QUICK_RACE_GARAGE,
	EXHIBITION_STOCK,
	EXHIBITION_GARAGE,
	ARCADE_RUSH,
}

const CATEGORY_NAMES: Array[String] = ["engine", "tires", "chassis"]
const STOCK_CONTEXTS: Array[int] = [
	Context.QUICK_RACE_STOCK,
	Context.EXHIBITION_STOCK,
	Context.ARCADE_RUSH,
]

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var profile: Dictionary = {}
	var credits_spent := 0
	var changed := false
	var loadout: Dictionary = {}
	var effects: Dictionary = {}
	var motor: MotorTuning = null
	var configuration_hash := ""

	func is_ok() -> bool:
		return ok


## Buy exactly the next level of one category. Prices are incremental and the
## operation is atomic: any refusal leaves the caller's profile unchanged.
static func purchase(profile: Dictionary, car_id: String, category: int) -> Result:
	var result := Result.new()
	var checked := SchemaScript.validate(profile)
	if not checked.ok:
		return _profile_failure(result, checked)
	var candidate: Dictionary = checked.profile
	if not _category_valid(category):
		return _fail(result, "invalid-category", "category must be engine, tires or chassis")
	if category == Category.CHASSIS:
		return _fail(result, "unrepresentable-effects", "Chassis purchase is pending until its physics effects are represented")
	if not _unlocked(candidate, car_id):
		return _fail(result, "car-locked", "car is not unlocked: " + car_id)
	var category_name := CATEGORY_NAMES[category]
	var entry: Dictionary = candidate["upgrades"][car_id]
	var purchased := int(entry["purchased"][category_name])
	if purchased >= MAX_LEVEL:
		return _fail(result, "purchase-cap", "category is already at purchased level %d" % MAX_LEVEL)
	var cost: int = PRICE_BY_LEVEL[purchased + 1]
	if int(candidate["credits"]) < cost:
		return _fail(result, "insufficient-credits", "need %d credits, have %d" % [cost, int(candidate["credits"])])
	candidate["credits"] = int(candidate["credits"]) - cost
	entry["purchased"][category_name] = purchased + 1
	candidate["generation"] = int(candidate["generation"]) + 1
	return _finish_profile(result, candidate, car_id, cost)


## Equip any already purchased level, including unequipping to stock. Repeating
## the current level is a successful no-op and does not advance generation.
static func equip(profile: Dictionary, car_id: String, category: int, level: int) -> Result:
	var result := Result.new()
	var checked := SchemaScript.validate(profile)
	if not checked.ok:
		return _profile_failure(result, checked)
	var candidate: Dictionary = checked.profile
	if not _category_valid(category):
		return _fail(result, "invalid-category", "category must be engine, tires or chassis")
	if not _unlocked(candidate, car_id):
		return _fail(result, "car-locked", "car is not unlocked: " + car_id)
	if level < 0 or level > MAX_LEVEL:
		return _fail(result, "invalid-level", "equipped level must be in 0..%d" % MAX_LEVEL)
	var category_name := CATEGORY_NAMES[category]
	var entry: Dictionary = candidate["upgrades"][car_id]
	if level > int(entry["purchased"][category_name]):
		return _fail(result, "not-purchased", "equipped level exceeds purchased level")
	if category == Category.CHASSIS and level > 0:
		return _fail(result, "unrepresentable-effects", "Chassis equip is pending until its physics effects are represented")
	if int(entry["equipped"][category_name]) == level:
		result.ok = true
		result.code = CODE_UNCHANGED
		result.profile = candidate
		result.loadout = _entry_loadout(entry)
		return result
	entry["equipped"][category_name] = level
	candidate["generation"] = int(candidate["generation"]) + 1
	return _finish_profile(result, candidate, car_id, 0)


## Paint is free once the car is unlocked. It is a profile mutation only in
## SHOWROOM; race resolution never writes the selected paint back to a profile.
static func select_paint(profile: Dictionary, car_id: String, paint_index: int) -> Result:
	var result := Result.new()
	var checked := SchemaScript.validate(profile)
	if not checked.ok:
		return _profile_failure(result, checked)
	var candidate: Dictionary = checked.profile
	if not _unlocked(candidate, car_id):
		return _fail(result, "car-locked", "car is not unlocked: " + car_id)
	if paint_index < 0 or paint_index >= PAINT_COUNT:
		return _fail(result, "invalid-paint", "paint index must be in 0..%d" % (PAINT_COUNT - 1))
	var entry: Dictionary = candidate["upgrades"][car_id]
	if int(entry["paint_index"]) == paint_index:
		result.ok = true
		result.code = CODE_UNCHANGED
		result.profile = candidate
		result.loadout = _entry_loadout(entry)
		return result
	entry["paint_index"] = paint_index
	candidate["generation"] = int(candidate["generation"]) + 1
	return _finish_profile(result, candidate, car_id, 0)


## Resolve the immutable loadout for one entrant. Stock contexts accept an
## empty profile because exhibition loaners do not own progression. An explicit
## paint override is cosmetic and is never written back.
static func resolve(
	profile: Dictionary,
	car_id: String,
	context: int,
	paint_index := -1
) -> Result:
	var result := Result.new()
	if not Context.values().has(context):
		return _fail(result, "invalid-context", "unknown loadout context")
	if not SchemaScript.CAR_IDS.has(car_id):
		return _fail(result, "invalid-car", "unknown catalog car: " + car_id)
	var stock := STOCK_CONTEXTS.has(context)
	var loaner := context == Context.EXHIBITION_STOCK
	var candidate: Dictionary = {}
	if loaner:
		if not profile.is_empty():
			return _fail(result, "stock-profile-forbidden", "stock loaner resolution must not consume a progression profile")
	else:
		var checked := SchemaScript.validate(profile)
		if not checked.ok:
			return _profile_failure(result, checked)
		candidate = checked.profile
		if not _unlocked(candidate, car_id):
			return _fail(result, "car-locked", "car is not unlocked: " + car_id)
	var levels := {"engine": 0, "tires": 0, "chassis": 0}
	var paint := maxi(paint_index, 0)
	if not loaner:
		var entry: Dictionary = candidate["upgrades"][car_id]
		if not stock:
			levels = entry["equipped"].duplicate()
		paint = int(entry["paint_index"]) if paint_index < 0 else paint_index
	if paint < 0 or paint >= PAINT_COUNT:
		return _fail(result, "invalid-paint", "paint index must be in 0..%d" % (PAINT_COUNT - 1))
	var effects := effect_summary(levels)
	if not effects.ok:
		return _fail(result, effects.code, effects.message)
	result.ok = true
	result.code = CODE_OK
	result.loadout = {
		"car_id": car_id,
		"context": Context.keys()[context],
		"levels": levels,
		"paint_index": paint,
		"loaner": loaner,
		"progression_written": false,
	}
	result.effects = effects.effects
	result.configuration_hash = _configuration_hash(result.loadout)
	return result


## Complete stock-relative effect summary. Values are evaluated once from the
## equipped level, never multiplied per purchase or compounded per category.
static func effect_summary(levels: Dictionary) -> Result:
	var result := Result.new()
	if not _valid_levels(levels):
		return _fail(result, "invalid-levels", "levels must contain exactly engine, tires and chassis integers in 0..%d" % MAX_LEVEL)
	var engine := int(levels["engine"])
	var tires := int(levels["tires"])
	var chassis := int(levels["chassis"])
	var tire_factor := 1.0 + Upgrade.TIRES_LATERAL_DAMPING_COEFFICIENT * tires
	var unsupported: Array[String] = []
	# Chassis impact loss belongs at the existing committed contact-response
	# seam: multiply only the scalar speed loss between its pre-response and
	# post-response velocities, never contact geometry, mass, restitution,
	# deflection or recovery/safety decisions. The route-local kinematic
	# authority has no such contact response, so accepting Chassis there would
	# silently ignore half the upgrade. Refuse the whole category instead.
	if chassis > 0:
		unsupported.append("motor.steering_yaw_response_gain")
		unsupported.append("motor.impact_speed_loss_factor")
	result.ok = true
	result.code = CODE_OK
	result.effects = {
		"engine": {
			"level": engine,
			"acceleration_multiplier": 1.0 + Upgrade.ENGINE_ACCELERATION_COEFFICIENT * engine,
			"top_speed_cap_multiplier": 1.0 + Upgrade.ENGINE_TOP_SPEED_CAP_COEFFICIENT * engine,
		},
		"tires": {
			"level": tires,
			"grip_lateral_damping_multiplier": tire_factor,
			"drift_exit_blend_seconds_divisor": tire_factor,
			"drift_lateral_damping_multiplier": 1.0,
		},
		"chassis": {
			"level": chassis,
			"steering_yaw_response_gain_multiplier": 1.0 + Upgrade.CHASSIS_YAW_GAIN_COEFFICIENT * chassis,
			"impact_speed_loss_factor": 1.0 - Upgrade.CHASSIS_IMPACT_SPEED_LOSS_COEFFICIENT * chassis,
		},
		"unrepresentable_motor_fields": unsupported,
	}
	return result


## Apply a resolved loadout to an already validated stock MotorTuning. Stock
## returns an independent bit-equivalent copy. Engine scales the curve once
## against stock. An upgraded Engine requires the finite declared stock speed
## so ordinary and surge caps receive the same multiplier.
## Tires scales grip-state damping and divides the drift-exit blend time.
## Chassis is refused until both yaw and impact loss are backend-representable.
static func apply_to_motor(stock: MotorTuning, levels: Dictionary, stock_top_speed_m_s := INF) -> Result:
	var result := Result.new()
	if stock == null or not stock.is_valid():
		return _fail(result, "invalid-stock-motor", "stock MotorTuning must be non-null and valid")
	var effects := effect_summary(levels)
	if not effects.ok:
		return _fail(result, effects.code, effects.message)
	if not (effects.effects["unrepresentable_motor_fields"] as Array).is_empty():
		return _fail(result, "unrepresentable-effects", "MotorTuning cannot represent: " + ", ".join(effects.effects["unrepresentable_motor_fields"]))
	var motor := stock.copy()
	var engine: Dictionary = effects.effects["engine"]
	var tires: Dictionary = effects.effects["tires"]
	if int(tires["level"]) > 0:
		motor.lateral_damping_grip_per_s *= float(tires["grip_lateral_damping_multiplier"])
		motor.drift_exit_blend_time_s /= float(tires["drift_exit_blend_seconds_divisor"])
	if int(engine["level"]) > 0:
		var cap := stock_top_speed_m_s * float(engine["top_speed_cap_multiplier"])
		if not is_finite(cap) or cap <= 0.0:
			return _fail(result, "invalid-stock-top-speed", "Engine upgrades require a finite positive stock speed cap")
		var acceleration_factor := float(engine["acceleration_multiplier"])
		for point in motor.acceleration_curve:
			point.acceleration_m_s2 *= acceleration_factor
		motor.ordinary_speed_cap_m_s = cap
		motor.surge_speed_cap_m_s = cap
	if not motor.is_valid():
		return _fail(result, "invalid-upgraded-motor", "Upgrade exceeds the motor's numerical limits")
	result.ok = true
	result.code = CODE_OK
	result.motor = motor
	result.effects = effects.effects
	return result


## Resolve and apply in one call. The profile is never mutated.
static func resolve_motor(
	profile: Dictionary,
	car_id: String,
	context: int,
	stock: MotorTuning,
	paint_index := -1,
	stock_top_speed_m_s := INF
) -> Result:
	var resolved := resolve(profile, car_id, context, paint_index)
	if not resolved.ok:
		return resolved
	var applied := apply_to_motor(stock, resolved.loadout["levels"], stock_top_speed_m_s)
	if not applied.ok:
		return applied
	resolved.motor = applied.motor
	resolved.effects = applied.effects
	return resolved


## Economy cross-check through the existing reward rules. At the documented
## uniform-place/50-style reference, 7,200 credits takes eight finishes.
static func economy_reference() -> Dictionary:
	var expectation := RewardScript.uniform_place_expectation(
		RewardScript.Mode.CAREER_SOLO, RewardScript.STANDARD_LAPS, 50
	)
	var finishes := RewardScript.finishes_to_afford(FULL_GARAGE_COST, int(expectation["mean"]))
	return {
		"ok": expectation["ok"] and finishes == 8,
		"mean_credits_per_finish": expectation["mean"],
		"full_garage_cost": FULL_GARAGE_COST,
		"finishes": finishes,
	}


static func _finish_profile(result: Result, candidate: Dictionary, car_id: String, cost: int) -> Result:
	candidate["checksum"] = ""
	var sealed := SchemaScript.seal(candidate)
	if not sealed.ok:
		return _fail(result, sealed.code, sealed.message)
	result.ok = true
	result.code = CODE_OK
	result.profile = sealed.profile
	result.credits_spent = cost
	result.changed = true
	result.loadout = _entry_loadout(result.profile["upgrades"][car_id])
	return result


static func _entry_loadout(entry: Dictionary) -> Dictionary:
	return {
		"purchased": (entry["purchased"] as Dictionary).duplicate(),
		"equipped": (entry["equipped"] as Dictionary).duplicate(),
		"paint_index": int(entry["paint_index"]),
	}


static func _configuration_hash(loadout: Dictionary) -> String:
	var body := loadout.duplicate(true)
	body["rules_revision"] = RULES_REVISION
	return SchemaScript.sha256_text(JSON.stringify(body, "", true, true) + "\n")


static func _valid_levels(levels: Dictionary) -> bool:
	if levels.size() != CATEGORY_NAMES.size():
		return false
	for category_name in CATEGORY_NAMES:
		if not levels.has(category_name):
			return false
		var level: Variant = levels[category_name]
		if typeof(level) != TYPE_INT or level < 0 or level > MAX_LEVEL:
			return false
	return true


static func _category_valid(category: int) -> bool:
	return category >= 0 and category < CATEGORY_NAMES.size()


static func _unlocked(profile: Dictionary, car_id: String) -> bool:
	return (profile["unlocked_car_ids"] as Array).has(car_id)


static func _profile_failure(result: Result, checked: SchemaScript.Result) -> Result:
	return _fail(result, "invalid-profile:" + String(checked.code), String(checked.message))


static func _fail(result: Result, code: String, message: String) -> Result:
	result.ok = false
	result.code = code
	result.message = message
	result.profile = {}
	return result
