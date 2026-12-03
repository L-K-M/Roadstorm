class_name CareerLaunch
extends RefCounted
## Bounded bridge from one saved solo Career cup track to one RaceWorld launch.
##
## The menu owns profile I/O. This helper derives the authentic fixed roster
## and the Career grid from the cup seed, refuses cups whose fixed AI upgrade
## preset cannot be represented by real motor physics, and returns an
## immutable launch context bound to the saved pending token and generation.
## Nothing here writes a profile; a rebind returns the candidate for the menu
## to publish through ProfileSession before the race starts.

const Catalog := preload("res://src/progression/cup_catalog.gd")
const Cup := preload("res://src/progression/career_cup.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const RewardRules := preload("res://src/progression/reward_rules.gd")

## Standard grids are two columns by four rows; CourseProgress orders slots by
## row then column, so slot = row * 2 + column and slot 0 is pole.
const GRID_ROWS := 4
const GRID_COLUMNS := 2
const GRID_REVISION := "roadstorm.career.grid.v1"
const CLASSIC_FAMILY := "classic"
const HUMAN_FAMILY := "human"
## Classic Racers drive the three starter recipes; learned Roadstormer styles
## are unavailable, so a Career field here is explicitly Classic Only.
const CLASSIC_RECIPES := ["sparrow", "comet", "slidewinder"]
const RECIPE_CAR_IDS := {"sparrow": "car.sparrow", "comet": "car.balanced_starter", "slidewinder": "car.slidewinder"}
const PERSONALITIES := ["cautious", "balanced", "assertive"]
const HUMAN_PARTICIPANT_ID := "human"
const FIELD_SIZE := Catalog.FIELD_SIZE
const SEED_MODULUS := 1_000_000_000

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	## Immutable deep copy; safe to hand to RaceWorld before it enters the tree.
	var context: Dictionary = {}
	## Profile candidate the caller must publish before launching (rebind only).
	var candidate: Dictionary = {}
	var changed := false

## Engine-only Career presets have real motor physics. Presets containing
## Tires or Chassis stay guarded until those effects exist in MotorTuning.
static func preset_physics_status(cup: Dictionary) -> Dictionary:
	var effects = Loadout.effect_summary(cup.get("career_ai_upgrades", {}))
	if not effects.ok:
		return {"ok": false, "code": "invalid-ai-upgrades", "message": effects.message, "pending": []}
	var pending: Array = (effects.effects["unrepresentable_motor_fields"] as Array).duplicate()
	if pending.is_empty():
		var levels: Dictionary = cup.get("career_ai_upgrades", {})
		return {"ok": true, "code": "ok", "message": "Engine preset (%d/0/0): real stock-relative motor physics" % int(levels.get("engine", 0)), "pending": []}
	return {"ok": false, "code": "preset-physics-pending", "message": "AI upgrade preset physics pending: " + ", ".join(pending), "pending": pending}

## Deterministic cup seed for a new track. Derived from identity and the
## generation that starts the cup so a restart after a save is a new seed.
static func cup_seed(profile_id: String, cup_id: String, generation: int) -> int:
	return absi(hash("%s:%s:%d" % [profile_id, cup_id, generation])) % SEED_MODULUS

## Fixed eight-participant Classic Only roster: the human first, then seven
## Classic Racers in a seeded order. Every starter recipe and personality is
## present; the seed rotates which AI takes which car and personality.
## Returns `{ok, roster, error}`.
static func build_roster(cup: Dictionary, human_id: String, human_car_id: String, seed: int) -> Dictionary:
	var preset: Dictionary = cup.get("career_ai_upgrades", {})
	if preset.size() != 3:
		return {"ok": false, "roster": [], "error": "cup lacks a fixed AI upgrade preset"}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var ai_count := FIELD_SIZE - 1
	var recipe_offset := rng.randi_range(0, CLASSIC_RECIPES.size() - 1) if ai_count > 0 else 0
	var personality_offset := rng.randi_range(0, PERSONALITIES.size() - 1) if ai_count > 0 else 0
	var order: Array = []
	for index in ai_count:
		order.append(index)
	if seed != 0:
		for index in range(order.size() - 1, 0, -1):
			var other := rng.randi_range(0, index)
			var swap = order[index]
			order[index] = order[other]
			order[other] = swap
	var roster: Array = [{
		"participant_id": human_id, "car_id": human_car_id, "points": 0,
		"ai_recipe": "human", "personality": "human", "family": HUMAN_FAMILY,
		"ai_upgrades": preset.duplicate(true),
	}]
	for index in order:
		var recipe: String = CLASSIC_RECIPES[(int(index) + recipe_offset) % CLASSIC_RECIPES.size()]
		var personality: String = PERSONALITIES[(int(index) + personality_offset) % PERSONALITIES.size()]
		roster.append({
			"participant_id": "classic_%d" % (int(index) + 1), "car_id": RECIPE_CAR_IDS[recipe], "points": 0,
			"ai_recipe": recipe, "personality": personality, "family": CLASSIC_FAMILY,
			"ai_upgrades": preset.duplicate(true),
		})
	return {"ok": true, "roster": roster, "error": ""}

## Career grid: the human's row rotates by cup seed and event index, the
## column follows the seed, and the seven AI fill the remaining slots in their
## saved seeded (roster) order. Returns `{slots: {participant_id: slot},
## human_slot, human_row, revision}`.
static func grid_plan(roster: Array, human_id: String, seed: int, round_index: int) -> Dictionary:
	var row := posmod(seed + round_index, GRID_ROWS)
	var column := posmod(seed / GRID_ROWS, GRID_COLUMNS)
	var human_slot := row * GRID_COLUMNS + column
	var taken := {human_slot: true}
	var slots := {human_id: human_slot}
	for participant: Dictionary in roster:
		var id: String = participant["participant_id"]
		if id == human_id:
			continue
		var slot := 0
		while taken.has(slot):
			slot += 1
		taken[slot] = true
		slots[id] = slot
	return {"slots": slots, "human_slot": human_slot, "human_row": row, "revision": GRID_REVISION}

## Immutable launch context for the cup's pending round of `profile`.
## `human_car_id` is the unlocked car chosen for this round. When the saved
## pending token is stale, the returned candidate must be published and the
## bind retried. Returns a Result whose `context` holds deep copies.
static func bind(profile: Dictionary, catalog: Dictionary, cup_id: String, human_car_id: String) -> Result:
	var result := Result.new()
	var cup := Catalog.cup_by_id(catalog, cup_id)
	if cup.is_empty():
		return _fail(result, "unknown-cup", "Unknown cup " + cup_id)
	var physics := preset_physics_status(cup)
	if not bool(physics["ok"]):
		return _fail(result, physics["code"], physics["message"])
	if not profile.get("unlocked_car_ids", []).has(human_car_id):
		return _fail(result, "car-locked", "Choose an unlocked car from your garage for this round")
	var resumed = Cup.resume(profile, catalog, cup_id)
	if resumed.code == "stale-pending-token":
		var rebound = Cup.rebind_pending(profile, catalog, cup_id)
		if not rebound.ok:
			return _fail(result, rebound.code, rebound.message)
		if rebound.changed:
			result.changed = true
			result.candidate = rebound.profile
			result.code = "pending-rebind-required"
			result.message = rebound.message
			return result
		resumed = Cup.resume(rebound.profile, catalog, cup_id)
	if not resumed.ok:
		return _fail(result, resumed.code, resumed.message)
	var checked: Dictionary = resumed.profile
	var track: Dictionary = checked["cups"][cup_id]
	var round_index: int = track["event_results"].size()
	var human_id: String = track["human_id"]
	if not Schema.CAR_IDS.has(human_car_id):
		return _fail(result, "invalid-car", "Unknown car " + human_car_id)
	var grid := grid_plan(track["roster"], human_id, int(track["seed"]), round_index)
	result.ok = true
	result.code = "bound"
	result.message = "Round %d/%d on %s" % [round_index + 1, cup["course_ids"].size(), cup["course_ids"][round_index]]
	result.context = {
		"cup_id": cup_id, "cup_display_name": cup["display_name"],
		"pending_token": String(track["pending_token"]), "round_index": round_index,
		"rounds_total": cup["course_ids"].size(), "course_id": String(cup["course_ids"][round_index]),
		"laps": int(cup["laps"]), "roster": (track["roster"] as Array).duplicate(true),
		"human_id": human_id, "human_car_id": human_car_id,
		"difficulty": String(track["difficulty"]), "seed": int(track["seed"]),
		"ai_upgrades": (cup["career_ai_upgrades"] as Dictionary).duplicate(true),
		"grid": grid.duplicate(true), "grid_revision": GRID_REVISION,
		"profile_id": String(checked["profile_id"]), "profile_generation": int(checked["generation"]),
		"catalog_revision": str(catalog.get("revision", "legacy")),
		"standings_revision": Cup.Standings.RULES_REVISION,
	}
	return result

## Launch context sanity for RaceWorld: every required key and represented
## Engine-only presets. Saved roster presets are checked independently so a
## valid older stock roster remains usable after the catalog preset advances.
static func validate_context(context: Dictionary) -> Dictionary:
	for key in ["cup_id", "pending_token", "round_index", "rounds_total", "course_id", "laps", "roster", "human_id", "human_car_id", "difficulty", "seed", "ai_upgrades", "grid", "grid_revision", "profile_id", "profile_generation"]:
		if not context.has(key):
			return {"ok": false, "code": "invalid-career-context", "error": "Career context lacks " + key}
	if context["grid_revision"] != GRID_REVISION:
		return {"ok": false, "code": "invalid-career-context", "error": "Career grid revision is not " + GRID_REVISION}
	if int(context["round_index"]) < 0 or int(context["round_index"]) >= int(context["rounds_total"]):
		return {"ok": false, "code": "invalid-career-context", "error": "Career round index is outside the schedule"}
	if int(context["laps"]) != RewardRules.STANDARD_LAPS:
		return {"ok": false, "code": "invalid-career-context", "error": "Career events run %d laps" % RewardRules.STANDARD_LAPS}
	var presets: Array[Dictionary] = [context["ai_upgrades"]]
	var roster: Array = context["roster"]
	for participant: Dictionary in roster:
		if str(participant.get("participant_id", "")) == str(context["human_id"]):
			continue
		if not participant.get("ai_upgrades", {}) is Dictionary:
			return {"ok": false, "code": "preset-physics-pending", "error": "Career AI participant has an invalid upgrade preset"}
		presets.append(participant["ai_upgrades"])
	for preset: Dictionary in presets:
		var effects := Loadout.effect_summary(preset)
		if not effects.ok or not (effects.effects["unrepresentable_motor_fields"] as Array).is_empty():
			return {"ok": false, "code": "preset-physics-pending", "error": "AI upgrade preset %s is not representable in motor physics; the cup stays pending" % str(preset)}
	if roster.size() != FIELD_SIZE or (context["grid"] as Dictionary).get("slots", {}).size() != FIELD_SIZE:
		return {"ok": false, "code": "invalid-career-context", "error": "Career needs a fixed eight-participant roster and grid"}
	return {"ok": true}

static func _fail(result: Result, code: String, message: String) -> Result:
	result.code = code
	result.message = message
	return result
