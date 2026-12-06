extends RefCounted
## Deterministic economy and pacing model for PLAN M6.6.
##
## Every payout, price, purchase, cup result and car award comes from the
## production rules: RewardRules, RaceProgress, GarageLoadout, CareerCup,
## CareerLaunch, CupCatalog and CupStandings on real sealed v2 profiles. This
## file only chooses inputs (finish places, style credits, lap counts, purchase
## order and retries) and measures what the rules return. It restates no
## credit, price or award formula.
##
## Durations are not rules. They come from the committed measured reference
## data (Time Attack flying-lap medians and Arcade Rush standing-lap sectors,
## both from the route-local scripted Comet driver) combined with explicit,
## labelled assumptions: a human pace factor and a fixed per-event overhead.
## Every duration source must name the current course file's SHA-256 and the
## engine the medians were measured on (TimeAttackMedalCatalog.ENGINE_REVISION);
## a stale source is reported by duration_sources() and fails every caller. The
## safety cap is never derived here: production_safety_cap() asks EventConfig,
## the same path the menu uses for RaceWorld.
## Nothing here touches disk except reading those committed content files.

const Rewards := preload("res://src/progression/reward_rules.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const Cup := preload("res://src/progression/career_cup.gd")
const Catalog := preload("res://src/progression/cup_catalog.gd")
const Launch := preload("res://src/progression/career_launch.gd")
const Standings := preload("res://src/progression/cup_standings.gd")
const Progress := preload("res://src/progression/race_progress.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const Store := preload("res://src/save/profile_store.gd")
const Flow := preload("res://src/presentation/game_flow.gd")
const Session := preload("res://src/modes/time_attack_session.gd")
const Rush := preload("res://src/modes/arcade_rush_references.gd")
const State := preload("res://src/race/race_state.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const Courses := preload("res://src/course/course_catalog.gd")
const MedalCatalog := preload("res://src/modes/time_attack_medal_catalog.gd")

const MODEL_REVISION := "roadstorm.economy_pacing_model.v1"
const MEDALS_PATH := "res://content/progression/time_attack_medals.json"
const COURSE_CATALOG_PATH := "res://content/courses/catalog.json"
## The Time Attack medal references and Arcade Rush stock tables are measured
## with stock Comet; using one car keeps standing and flying laps comparable.
const REFERENCE_CAR_ID := "car.balanced_starter"
const HUMAN_ID := "human"
const PROFILE_ID := "player_one"
## Positive best lap the rules require on a finish; its value pays nothing.
const SYNTHETIC_BEST_LAP_US := 100_000_000
const US_PER_S := 1_000_000.0

## Finish-place weights for places 1..8. Integer weights keep expectations
## exact. "uniform" is the GAME_DESIGN economy reference. "beginner" and
## "intermediate" are assumptions, not measurements: the simplest monotone
## skews with every place reachable (P(p) proportional to p, and to 9 - p).
## Their mean places are 5.67 and 3.33. Replace them with playtest data.
const DISTRIBUTION_ORDER: Array[String] = ["uniform", "always_first", "always_last", "beginner", "intermediate"]
const DISTRIBUTIONS := {
	"uniform": [1, 1, 1, 1, 1, 1, 1, 1],
	"always_first": [1, 0, 0, 0, 0, 0, 0, 0],
	"always_last": [0, 0, 0, 0, 0, 0, 0, 1],
	"beginner": [1, 2, 3, 4, 5, 6, 7, 8],
	"intermediate": [8, 7, 6, 5, 4, 3, 2, 1],
}
const STYLE_LEVELS: Array[int] = [0, 50, 100]

## Human race time as a multiple of the scripted reference driver. The bands
## reuse the production Time Attack medal factors as labels for skill levels.
## They are an assumption about humans, not a measurement of humans.
const PACE_ORDER: Array[String] = ["reference", "gold", "silver", "bronze"]
## Per-event time outside the human's own race time: 3 s countdown (RaceWorld
## constant), the wait while remaining cars finish (up to the 45 s standard
## window), loading, grid and results. Only the countdown is a constant of
## the build; the total is an estimate.
const OVERHEAD_SECONDS := 60.0

## The only purchase refusal a run accepts, as `<category>:<code>`.
## GarageLoadout refuses Chassis for every car until its handling effects can
## be represented. Any other refusal fails the run (see unexpected_refusals).
const EXPECTED_REFUSALS: Array[String] = ["chassis:unrepresentable-effects"]

## Purchase order for one favourite car: cheapest level first, then the next.
const FOCUS_ORDER: Array = [
	[Loadout.Category.ENGINE, 1], [Loadout.Category.TIRES, 1], [Loadout.Category.CHASSIS, 1],
	[Loadout.Category.ENGINE, 2], [Loadout.Category.TIRES, 2], [Loadout.Category.CHASSIS, 2],
]

enum Policy { FOCUS, SPREAD, SAVE }


# ---------------------------------------------------------------------------
# Payouts through RewardRules
# ---------------------------------------------------------------------------

## Credits for one finish, from RewardRules.race_credits. Fails loudly on a
## refusal rather than returning a fabricated amount.
static func payout(mode: int, place: int, laps: int, style_credits: int) -> int:
	var paid := Rewards.race_credits(mode, Rewards.Outcome.FINISHED, place, laps,
		float(style_credits * Rewards.STYLE_POINTS_PER_CREDIT))
	assert(bool(paid["ok"]), "RewardRules refused a modelled finish: " + str(paid["error"]))
	return int(paid["credits"]) if bool(paid["ok"]) else -1


## Payout table `{laps: {style: [place 1..8 credits]}}` for solo Quick Race.
static func payout_table() -> Dictionary:
	var table := {}
	for laps: int in Rewards.QUICK_RACE_LAPS:
		var by_style := {}
		for style in [0, 25, 50, 75, 100]:
			var row: Array[int] = []
			for place in range(1, Rewards.FIELD_SIZE + 1):
				row.append(payout(Rewards.Mode.QUICK_RACE_SOLO, place, laps, style))
			by_style[str(style)] = row
		table[str(laps)] = by_style
	return table


## Exact expected payout for a weighted place distribution:
## `{numerator, denominator, mean}` with mean = numerator / denominator.
static func expectation(weights: Array, laps: int, style_credits: int, mode := Rewards.Mode.QUICK_RACE_SOLO) -> Dictionary:
	var numerator := 0
	var denominator := 0
	for index in weights.size():
		var weight := int(weights[index])
		if weight == 0:
			continue
		numerator += weight * payout(mode, index + 1, laps, style_credits)
		denominator += weight
	return {"numerator": numerator, "denominator": denominator,
		"mean": float(numerator) / float(denominator) if denominator > 0 else 0.0}


## Smallest whole number of average finishes whose expected total covers
## `cost`, plus the fractional ratio, exactly from the rational expectation.
static func expected_finishes(cost: int, expected: Dictionary) -> Dictionary:
	var numerator := int(expected["numerator"])
	var denominator := int(expected["denominator"])
	if numerator <= 0:
		return {"ratio": INF, "whole": -1}
	@warning_ignore("integer_division")
	var whole := (cost * denominator + numerator - 1) / numerator
	return {"ratio": float(cost * denominator) / float(numerator), "whole": whole}


# ---------------------------------------------------------------------------
# Deterministic place sampling
# ---------------------------------------------------------------------------

class PlaceSampler extends RefCounted:
	var _weights: Array = []
	var _total := 0
	var rng := RandomNumberGenerator.new()

	func _init(weights: Array, seed_value: int) -> void:
		_weights = weights.duplicate()
		for weight: Variant in _weights:
			_total += int(weight)
		rng.seed = seed_value

	func next_place() -> int:
		var draw := rng.randi_range(0, _total - 1)
		for index in _weights.size():
			draw -= int(_weights[index])
			if draw < 0:
				return index + 1
		return _weights.size()


# ---------------------------------------------------------------------------
# Profiles, Quick Race finishes and purchases through the production services
# ---------------------------------------------------------------------------

static func fresh_profile() -> Dictionary:
	var stored := Store.serialize_profile(Schema.default_profile(PROFILE_ID, "Economy Model", 1))
	assert(stored.ok, "default profile must seal")
	return stored.profile


static func quick_race_result(profile: Dictionary, car_id: String, place: int) -> Dictionary:
	return {"mode": Flow.Mode.QUICK_RACE, "outcome": Flow.Outcome.COMPLETED, "reward_eligible": true,
		"profile_id": profile["profile_id"], "car_id": car_id, "finish_position": place}


## Apply one solo Quick Race finish through RaceProgress. Returns the
## RaceProgress dictionary (`ok`, `profile`, `credits`, `breakdown`).
static func apply_quick_race(profile: Dictionary, car_id: String, place: int, laps: int, style_credits: int) -> Dictionary:
	var event_id := "event-%012d" % int(profile["next_event_sequence"])
	return Progress.complete(profile, quick_race_result(profile, car_id, place), event_id, laps,
		SYNTHETIC_BEST_LAP_US, float(style_credits * Rewards.STYLE_POINTS_PER_CREDIT))


## Buy whatever the policy wants and can afford, through GarageLoadout.
## Returns `{profile, bought: [{car, category, level, cost}], refused: {"<category>:<code>": n}}`.
## A refused purchase never changes the profile. Every refusal is recorded
## under its category and code so callers can reject anything that is not in
## EXPECTED_REFUSALS.
static func spend(profile: Dictionary, policy: int, favourite_car: String) -> Dictionary:
	var current := profile
	var bought: Array = []
	var refused := {}
	if policy == Policy.SAVE:
		return {"profile": current, "bought": bought, "refused": refused}
	# A category GarageLoadout refuses for every car (Chassis today) is tried
	# once per call, so the refusal is recorded without retrying it per car.
	var blocked := {}
	var progressed := true
	while progressed:
		progressed = false
		for wanted: Array in _wanted(current, policy, favourite_car):
			var car_id: String = wanted[0]
			var category: int = wanted[1]
			var level: int = wanted[2]
			var cost: int = Loadout.PRICE_BY_LEVEL[level]
			if int(current["credits"]) < cost or blocked.has(category):
				continue
			var result := Loadout.purchase(current, car_id, category)
			if not result.ok:
				var key := refusal_key(category, result.code)
				refused[key] = int(refused.get(key, 0)) + 1
				# Only the expected per-category refusal is skipped for the rest
				# of the call; anything else is retried and counted again.
				if EXPECTED_REFUSALS.has(key):
					blocked[category] = true
				continue
			assert(result.credits_spent == cost, "GarageLoadout charged an unexpected price")
			current = result.profile
			bought.append({"car": car_id, "category": Loadout.CATEGORY_NAMES[category], "level": level, "cost": result.credits_spent})
			progressed = true
			break
	return {"profile": current, "bought": bought, "refused": refused}


## Ordered next purchases `[car, category, level]` the policy still wants.
## FOCUS walks FOCUS_ORDER on one car. SPREAD buys every owned car's level 1
## categories (catalog order) before any level 2.
static func _wanted(profile: Dictionary, policy: int, favourite_car: String) -> Array:
	var wanted: Array = []
	var cars: Array = [favourite_car] if policy == Policy.FOCUS else profile["unlocked_car_ids"]
	for step: Array in FOCUS_ORDER:
		for car_id: String in cars:
			if not profile["upgrades"].has(car_id):
				continue
			var name: String = Loadout.CATEGORY_NAMES[int(step[0])]
			var purchased := int(profile["upgrades"][car_id]["purchased"][name])
			if purchased == int(step[1]) - 1:
				wanted.append([car_id, int(step[0]), int(step[1])])
	return wanted


static func refusal_key(category: int, code: String) -> String:
	return "%s:%s" % [Loadout.CATEGORY_NAMES[category], code]


## Refusal keys outside EXPECTED_REFUSALS, sorted, from `{key: count}`.
static func unexpected_refusals(refusals: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for key: String in refusals:
		if not EXPECTED_REFUSALS.has(key):
			out.append("%s x%d" % [key, int(refusals[key])])
	out.sort()
	return out


static func purchased_levels(profile: Dictionary, car_id: String) -> int:
	if not profile["upgrades"].has(car_id):
		return 0
	var total := 0
	for name: String in Loadout.CATEGORY_NAMES:
		total += int(profile["upgrades"][car_id]["purchased"][name])
	return total


## Levels GarageLoadout currently lets a player buy on one car. Probed on a
## rich profile instead of assumed, so it follows the production guard.
static func purchasable_levels_per_car() -> Dictionary:
	var profile := fresh_profile()
	profile["credits"] = 10 * Loadout.FULL_GARAGE_COST
	profile["checksum"] = ""
	var sealed := Schema.seal(profile)
	assert(sealed.ok, "rich probe profile must seal")
	var current: Dictionary = sealed.profile
	var levels := 0
	var spent := 0
	var refusals := {}
	for step: Array in FOCUS_ORDER:
		var result := Loadout.purchase(current, REFERENCE_CAR_ID, int(step[0]))
		if result.ok:
			current = result.profile
			levels += 1
			spent += result.credits_spent
		else:
			var key := refusal_key(int(step[0]), result.code)
			refusals[key] = int(refusals.get(key, 0)) + 1
	return {"levels": levels, "cost": spent, "refusals": refusals}


# ---------------------------------------------------------------------------
# Quick Race grind
# ---------------------------------------------------------------------------

## Grind solo Quick Races on starters from a fresh profile. Every finish goes
## through RaceProgress and every purchase through GarageLoadout. Milestones
## are finish counts (1-based) or -1 when not reached within `max_finishes`.
## `design_full_car` uses earned credits against GarageLoadout.FULL_GARAGE_COST
## because the design price of all six levels does not depend on purchase
## order, while the Chassis purchase itself is still refused by the build.
static func quick_race_grind(weights: Array, laps: int, style_credits: int, policy: int,
		seed_value: int, max_finishes: int) -> Dictionary:
	var sampler := PlaceSampler.new(weights, seed_value)
	var profile := fresh_profile()
	var favourite := REFERENCE_CAR_ID
	var earned := 0
	var spent := 0
	var refusals := {}
	var milestones := {"first_upgrade": -1, "current_full_car": -1, "design_full_car": -1,
		"current_full_starters": -1, "design_full_starters": -1}
	var purchasable := purchasable_levels_per_car()
	var mismatches: Array[String] = []
	for finish in range(1, max_finishes + 1):
		var place := sampler.next_place()
		var applied := apply_quick_race(profile, favourite, place, laps, style_credits)
		if not bool(applied.get("ok", false)) or applied.has("already_applied"):
			mismatches.append("finish %d refused: %s" % [finish, str(applied.get("message", "duplicate"))])
			break
		var expected := payout(Rewards.Mode.QUICK_RACE_SOLO, place, laps, style_credits)
		if int(applied["credits"]) != expected:
			mismatches.append("finish %d paid %d, RewardRules says %d" % [finish, int(applied["credits"]), expected])
		earned += int(applied["credits"])
		profile = applied["profile"]
		var spending := spend(profile, policy, favourite)
		profile = spending["profile"]
		for code: String in spending["refused"]:
			refusals[code] = int(refusals.get(code, 0)) + int(spending["refused"][code])
		for item: Dictionary in spending["bought"]:
			spent += int(item["cost"])
		if milestones["first_upgrade"] < 0 and not (spending["bought"] as Array).is_empty():
			milestones["first_upgrade"] = finish
		if milestones["current_full_car"] < 0 and purchased_levels(profile, favourite) >= int(purchasable["levels"]):
			milestones["current_full_car"] = finish
		if milestones["design_full_car"] < 0 and earned >= Loadout.FULL_GARAGE_COST:
			milestones["design_full_car"] = finish
		var starters := Schema.STARTER_CAR_IDS.size()
		if milestones["current_full_starters"] < 0 and policy != Policy.FOCUS:
			var all_full := true
			for car_id: String in Schema.STARTER_CAR_IDS:
				all_full = all_full and purchased_levels(profile, car_id) >= int(purchasable["levels"])
			if all_full:
				milestones["current_full_starters"] = finish
		if milestones["design_full_starters"] < 0 and earned >= starters * Loadout.FULL_GARAGE_COST:
			milestones["design_full_starters"] = finish
		if milestones["design_full_starters"] > 0 and (policy != Policy.SPREAD or milestones["current_full_starters"] > 0):
			break
	if int(profile["credits"]) != earned - spent:
		mismatches.append("credit ledger %d != earned %d - spent %d" % [int(profile["credits"]), earned, spent])
	return {"milestones": milestones, "earned": earned, "spent": spent, "balance": int(profile["credits"]),
		"refusals": refusals, "mismatches": mismatches, "profile_valid": Schema.validate(profile).ok}


# ---------------------------------------------------------------------------
# Career progression
# ---------------------------------------------------------------------------

## Event classification with the human at `place` and the seven AI in a
## seeded random order around it. CupStandings derives points and cup places.
static func classification(participant_ids: Array, place: int, rng: RandomNumberGenerator) -> Dictionary:
	var ai: Array = []
	for id: Variant in participant_ids:
		if id != HUMAN_ID:
			ai.append(id)
	for index in range(ai.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var swap: Variant = ai[index]
		ai[index] = ai[other]
		ai[other] = swap
	ai.insert(place - 1, HUMAN_ID)
	return {"finish_order": ai, "dnf": []}


static func career_result(profile: Dictionary, car_id: String, place: int) -> Dictionary:
	return {"mode": Flow.Mode.CAREER, "outcome": Flow.Outcome.COMPLETED, "reward_eligible": true,
		"profile_id": profile["profile_id"], "car_id": car_id, "finish_position": place}


## Walk solo Career from a fresh profile through the production services.
##
## Pass 1 races every cup once in catalog order as each becomes available.
## Later passes retry, in catalog order, every cup whose award cars are not all
## owned, until the collection is complete or `max_events` is reached. Every
## event goes through CareerCup.start/complete (which applies RaceProgress
## credits, CupStandings and CupCatalog awards atomically), and purchases go
## through GarageLoadout between events. CareerLaunch.bind is consulted before
## each round to record whether the current build can actually launch it.
##
## When `rules_level_fallback` is true and CareerCup.start refuses a cup, the
## walk continues for that cup with the same production rules one layer down:
## RaceProgress.complete pays each finish, CupStandings.career_outcome derives
## the cup place and CupCatalog.apply_cup_awards grants cars. Those cars live
## only in the model (`rules_level_cars`), because the profile schema cannot
## hold an award without a stored completed track. `rules_level_cups` names
## every cup handled this way and the refusal code, so no result is presented
## as playable when it is not.
##
## `playable_only` instead skips every cup the current build cannot launch
## (CareerLaunch.preset_physics_status refuses it, or CareerCup.start refuses
## it) and records why in `excluded_cups`; `playable_complete` then means every
## award of every launchable cup is owned.
static func career_walk(catalog: Dictionary, weights: Array, style_credits: int, policy: int,
		seed_value: int, max_events: int, rules_level_fallback := true, playable_only := false,
		difficulty := "rookie") -> Dictionary:
	var sampler := PlaceSampler.new(weights, seed_value)
	var order_rng := RandomNumberGenerator.new()
	order_rng.seed = seed_value * 7919 + 17
	var profile := fresh_profile()
	var favourite := REFERENCE_CAR_ID
	var style_points := float(style_credits * Rewards.STYLE_POINTS_PER_CREDIT)
	var events: Array = []
	var cups: Array = []
	var unlocks := {}
	var errors: Array[String] = []
	var launch_blocked := {}
	var rules_level_cups := {}
	var rules_level_cars: Array = []
	var refusals := {}
	var excluded := {}
	var exhausted := false
	var cup_ids := Catalog.cup_ids(catalog)
	var attempted := {}
	var event_count := 0
	var guard := 0
	while event_count < max_events and guard < 1000 and errors.is_empty():
		guard += 1
		var owned_all: Array = (profile["unlocked_car_ids"] as Array) + rules_level_cars
		var cup_id := _next_cup(catalog, profile, owned_all, cup_ids, attempted, excluded)
		if cup_id.is_empty():
			exhausted = true
			break
		var cup := Catalog.cup_by_id(catalog, cup_id)
		if playable_only:
			var physics := Launch.preset_physics_status(cup)
			if not bool(physics["ok"]):
				excluded[cup_id] = str(physics["code"])
				continue
		attempted[cup_id] = int(attempted.get(cup_id, 0)) + 1
		var cup_seed := Launch.cup_seed(String(profile["profile_id"]), cup_id, int(profile["generation"]))
		var roster := Launch.build_roster(cup, HUMAN_ID, favourite, cup_seed)
		if not bool(roster["ok"]):
			errors.append("%s roster: %s" % [cup_id, str(roster["error"])])
			break
		var rules_level := false
		var started := Cup.start(profile, catalog, cup_id, HUMAN_ID, roster["roster"], difficulty, cup_seed)
		if started.ok:
			profile = started.profile
		elif playable_only:
			excluded[cup_id] = started.code
			continue
		elif rules_level_fallback:
			rules_level = true
			rules_level_cups[cup_id] = started.code
		else:
			errors.append("%s start: %s %s" % [cup_id, started.code, started.message])
			break
		var ids: Array = []
		for participant: Dictionary in roster["roster"]:
			ids.append(participant["participant_id"])
		var places: Array[int] = []
		var classifications: Array = []
		var cup_place := 0
		var awarded: Array = []
		for round_index in (cup["course_ids"] as Array).size():
			if not rules_level:
				var bound := Launch.bind(profile, catalog, cup_id, favourite)
				if not bound.ok:
					launch_blocked[cup_id] = bound.code
			var place := sampler.next_place()
			places.append(place)
			var course_id: String = cup["course_ids"][round_index]
			var event_class := classification(ids, place, order_rng)
			var credits := 0
			if rules_level:
				var event_id := "event-%012d" % int(profile["next_event_sequence"])
				var applied := Progress.complete(profile, career_result(profile, favourite, place), event_id,
					int(cup["laps"]), SYNTHETIC_BEST_LAP_US, style_points)
				if not bool(applied.get("ok", false)):
					errors.append("%s round %d rules level: %s" % [cup_id, round_index + 1, str(applied.get("message", ""))])
					break
				credits = int(applied["credits"])
				profile = applied["profile"]
				classifications.append(event_class)
			else:
				var token: String = profile["cups"][cup_id]["pending_token"]
				var done = Cup.complete(profile, catalog, cup_id, token, course_id, event_class,
					career_result(profile, favourite, place), int(cup["laps"]), SYNTHETIC_BEST_LAP_US, style_points)
				if not done.ok:
					errors.append("%s round %d: %s %s" % [cup_id, round_index + 1, done.code, done.message])
					break
				credits = done.credits
				profile = done.profile
				cup_place = done.cup_place
				awarded = done.awarded_cars
			var expected := payout(Rewards.Mode.CAREER_SOLO, place, int(cup["laps"]), style_credits)
			if credits != expected:
				errors.append("%s round %d paid %d, RewardRules says %d" % [cup_id, round_index + 1, credits, expected])
			event_count += 1
			var spending := spend(profile, policy, favourite)
			profile = spending["profile"]
			for code: String in spending["refused"]:
				refusals[code] = int(refusals.get(code, 0)) + int(spending["refused"][code])
			events.append({"index": event_count, "cup": cup_id, "round": round_index + 1, "course": course_id,
				"place": place, "credits": credits, "balance": int(profile["credits"]), "rules_level": rules_level,
				"bought": (spending["bought"] as Array).size(), "favourite_levels": purchased_levels(profile, favourite)})
		if not errors.is_empty():
			break
		if rules_level:
			var outcome := Standings.career_outcome(catalog, cup_id, ids, HUMAN_ID, classifications)
			if not bool(outcome["ok"]):
				errors.append("%s rules-level outcome: %s" % [cup_id, str(outcome["error"])])
				break
			cup_place = int(outcome["cup_place"])
			var owned_now: Array = (profile["unlocked_car_ids"] as Array) + rules_level_cars
			var awards := Catalog.apply_cup_awards(catalog, cup_id, cup_place, owned_now)
			if not bool(awards["ok"]):
				errors.append("%s rules-level awards: %s" % [cup_id, str(awards["error"])])
				break
			awarded = awards["granted"]
			rules_level_cars.append_array(awarded)
		cups.append({"cup": cup_id, "attempt": int(attempted[cup_id]), "places": places, "rules_level": rules_level,
			"cup_place": cup_place, "awarded": awarded, "after_event": event_count})
		for car_id: String in awarded:
			unlocks[car_id] = event_count
	var owned: int = (profile["unlocked_car_ids"] as Array).size() + rules_level_cars.size()
	return {"events": events, "cups": cups, "unlocks": unlocks, "errors": errors,
		"launch_blocked": launch_blocked, "rules_level_cups": rules_level_cups, "excluded_cups": excluded,
		"playable_complete": exhausted and errors.is_empty(),
		"rules_level_cars": rules_level_cars, "refusals": refusals,
		"owned": owned, "complete": owned == Schema.CAR_IDS.size(),
		"event_count": event_count, "credits_balance": int(profile["credits"]),
		"favourite_levels": purchased_levels(profile, favourite),
		"profile_valid": Schema.validate(profile).ok}


## Next cup to race: first an unattempted available cup in catalog order, then
## the first available cup whose award cars are not all in `owned`. Cups in
## `excluded` are never chosen.
static func _next_cup(catalog: Dictionary, profile: Dictionary, owned: Array, cup_ids: Array[String],
		attempted: Dictionary, excluded: Dictionary) -> String:
	var available := Catalog.career_available_cup_ids(catalog, Cup._completed_cups(profile))
	for cup_id in cup_ids:
		if available.has(cup_id) and not attempted.has(cup_id) and not excluded.has(cup_id):
			return cup_id
	for cup_id in cup_ids:
		if not available.has(cup_id) or excluded.has(cup_id):
			continue
		var awards: Dictionary = Catalog.cup_by_id(catalog, cup_id)["awards"]
		for tier: String in awards:
			if not owned.has(awards[tier]):
				return cup_id
	return ""


# ---------------------------------------------------------------------------
# Durations
# ---------------------------------------------------------------------------

## Per-course measured reference data with its provenance and freshness.
## `flying_s`: Time Attack medal median flying lap (stock Comet).
## `standing_s`: Arcade Rush stock Comet standing one-lap sector sum.
## `course_sha256`: the course file SHA-256 that CourseCatalog verified.
## `stale`: why a source does not describe that file on the pinned engine
## (empty when current). ArcadeRushReferences.lookup already refuses an entry
## measured on another engine than the running one.
## Callers fail on any entry in freshness_failures().
static func duration_sources() -> Dictionary:
	var out := {}
	var courses := Courses.load_catalog(FileAccess.get_file_as_string(COURSE_CATALOG_PATH), "res://")
	var course_entries: Array = courses.get("entries", []) if bool(courses.get("ok", false)) else []
	var medals: Variant = JSON.parse_string(FileAccess.get_file_as_string(MEDALS_PATH))
	var flying := {}
	var medal_revision := ""
	var medal_engine := ""
	if medals is Dictionary and medals.get("entries") is Array:
		medal_revision = str(medals.get("source_revision", ""))
		medal_engine = str(medals.get("engine_revision", ""))
		for entry: Variant in medals["entries"]:
			if entry is Dictionary:
				flying[str(entry.get("course_id", ""))] = entry
	var rush_catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(Rush.PATH))
	var rush_revision := str(rush_catalog.get("source_revision", "")) if rush_catalog is Dictionary else ""
	for course_id: String in Courses.CURRENT_IDS:
		var course := Courses.entry_by_id(course_entries, course_id)
		var course_sha := str(course.get("file_sha256", ""))
		var medal: Dictionary = flying.get(course_id, {})
		var rush := Rush.lookup(course_id, REFERENCE_CAR_ID)
		var sectors: Array = rush.get("sector_us", [])
		var standing_us := 0
		for sector: Variant in sectors:
			standing_us += int(sector)
		var stale: Array[String] = []
		if course_sha.is_empty():
			stale.append("course catalog has no verified entry (%s)" % str(courses.get("error", "")))
		if medal.get("course_source_sha256", "") != course_sha or medal.get("course_revision", "") != course.get("revision", ""):
			stale.append("Time Attack median names course %s@%s, current is %s@%s" % [
				str(medal.get("course_source_sha256", "none")).left(12), str(medal.get("course_revision", "none")),
				course_sha.left(12), str(course.get("revision", "none"))])
		if medal_engine != MedalCatalog.ENGINE_REVISION:
			stale.append("Time Attack medians name engine %s, pinned is %s" % [medal_engine, MedalCatalog.ENGINE_REVISION])
		if rush.get("course_sha256", "") != course_sha:
			stale.append("Arcade Rush standing lap names course %s, current is %s" % [
				str(rush.get("course_sha256", "none")).left(12), course_sha.left(12)])
		out[course_id] = {
			"flying_s": float(medal.get("flying_lap_median_us", 0)) / US_PER_S,
			"standing_s": float(standing_us) / US_PER_S,
			"flying_source": "time_attack_medals.json@" + str(medal.get("source_revision", medal_revision)),
			"standing_source": "arcade_rush_references.json@" + rush_revision,
			"course_sha256": course_sha,
			"stale": stale,
			"current": stale.is_empty(),
			"measured": not medal.is_empty() and sectors.size() == 4,
		}
	return out


## Every stale or missing duration source as `course: reason`, sorted.
static func freshness_failures(sources: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for course_id: String in Courses.CURRENT_IDS:
		if not sources.has(course_id):
			out.append("%s: no duration source" % course_id)
			continue
		var source: Dictionary = sources[course_id]
		if not bool(source["measured"]):
			out.append("%s: missing flying or standing measurement" % course_id)
		for reason: String in source["stale"]:
			out.append("%s: %s" % [course_id, reason])
	return out


## Reference race seconds: one standing lap plus (laps - 1) flying laps by
## the scripted driver, without traffic. A derived estimate from measured laps.
static func reference_race_seconds(source: Dictionary, laps: int) -> float:
	return float(source["standing_s"]) + float(laps - 1) * float(source["flying_s"])


## Pace factors by band, read from the production medal factors.
static func pace_factors() -> Dictionary:
	var factors := {"reference": 1.0}
	for medal: String in Session.MEDAL_FACTOR_HUNDREDTHS:
		factors[medal] = float(Session.MEDAL_FACTOR_HUNDREDTHS[medal]) / 100.0
	return factors


## Estimated minutes for one event: human race time plus fixed overhead.
static func event_minutes(source: Dictionary, laps: int, pace: float, overhead_s := OVERHEAD_SECONDS) -> float:
	return (pace * reference_race_seconds(source, laps) + overhead_s) / 60.0


## The safety cap RaceWorld hands RaceState for a menu-built Quick Race:
## EventConfig.apply_reference_duration() then Config.safety_cap_seconds(),
## the path main_menu.gd uses. GAME_DESIGN asks for
## max(600 s, 3 x authored reference event duration).
## Returns `{ok, code, reference_s, cap_s}`.
static func production_safety_cap(course_id: String, laps: int) -> Dictionary:
	var config := EventConfig.default_config()
	config.mode = "quick_race"
	config.course_id = course_id
	config.laps = laps
	var applied := EventConfig.apply_reference_duration(config)
	return {"ok": bool(applied["ok"]), "code": str(applied["code"]),
		"reference_s": config.reference_event_seconds, "cap_s": config.safety_cap_seconds()}
