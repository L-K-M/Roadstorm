extends SceneTree
## ci-timeout: 180
## PLAN M6.6 economy invariants from docs/GAME_DESIGN.md "Career and rewards"
## and "Upgrades", checked against the production rules on real sealed
## profiles (RewardRules, RaceProgress, GarageLoadout, CareerCup, CupCatalog,
## CupStandings, CareerLaunch) through tools/economy_pacing_lab/economy_model.gd:
##
## - every standard three-lap finish affords the first upgrade;
## - the documented reference (uniform places 1-8, 50 style) needs about eight
##   finishes for a fully upgraded car, and every modelled distribution and
##   style level stays within the design's six-to-nine range;
## - one-lap farming earns no more per lap than three laps beyond the single
##   half-up rounding, and less per minute on every measured course;
## - Practice, Time Attack, Arcade Rush, Local Cup and exhibition pay nothing,
##   and DNF, abandon and withdrawal pay nothing;
## - the Career unlock order is reachable from a fresh profile without spending
##   credits, every cup including Storm Tour starts through CareerCup, and a
##   poor result still progresses and can be improved later;
## - GarageLoadout sells exactly the Engine and Tires levels, refusing only
##   Chassis with `unrepresentable-effects`;
## - every duration source names the current course file, and every offered
##   lap count finishes before the production safety cap at every modelled pace.
## `--intentional-failure` adds one failed check and must exit 1.

const Model := preload("res://tools/economy_pacing_lab/economy_model.gd")
const Rewards := preload("res://src/progression/reward_rules.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const Catalog := preload("res://src/progression/cup_catalog.gd")
const Cup := preload("res://src/progression/career_cup.gd")
const Launch := preload("res://src/progression/career_launch.gd")
const Progress := preload("res://src/progression/race_progress.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const Flow := preload("res://src/presentation/game_flow.gd")
const State := preload("res://src/race/race_state.gd")

const MIN_CHECKS := 113
## Design range for finishes to buy all upgrades on one car: maximum payout
## (1,300) takes six and base-only (800) takes nine.
const FULL_CAR_MIN_FINISHES := 6
const FULL_CAR_MAX_FINISHES := 9
const REFERENCE_FINISHES := 8
## GAME_DESIGN: podium means final cup place <= 3. Literal on purpose, so a
## changed production threshold fails here instead of being followed.
const DESIGN_PODIUM_PLACE := 3
## What GarageLoadout sells per car today: Engine and Tires levels 1 and 2
## (800 + 1,600 each). Chassis is refused until its handling effects exist.
## Literal on purpose, so a pricing or guard change fails here and the
## economy report is reviewed again.
const EXPECTED_PURCHASABLE_LEVELS := 4
const EXPECTED_PURCHASABLE_COST := 4_800
const COASTAL := "cup.coastal"
const STORM_TOUR := "cup.storm_tour"
const NON_REWARD_FLOW_MODES := ["PRACTICE", "TIME_ATTACK", "ARCADE_RUSH", "LOCAL_CUP", "LOCAL_EXHIBITION"]

var _checks := 0
var _failures: Array[String] = []
var _notes := {}


func _initialize() -> void:
	var intentional := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional = true
		else:
			printerr("unknown economy pacing test argument: " + argument)
			quit(2)
			return
	var loaded := Catalog.load_default()
	_check(bool(loaded["ok"]), "production cup catalog loads")
	if bool(loaded["ok"]):
		var catalog: Dictionary = loaded["catalog"]
		_first_upgrade(catalog)
		_reference_distribution()
		_lap_scaling()
		_non_reward_modes()
		_career_unlocks(catalog)
		_safety_cap()
	if intentional:
		_check(false, "deliberate failure probe")
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("ECONOMY_PACING_TEST ", JSON.stringify({"pass": passed, "checks": _checks, "min_checks": MIN_CHECKS,
		"failed": _failures.size(), "failures": _failures, "notes": _notes}))
	quit(0 if passed else 1)


func _first_upgrade(catalog: Dictionary) -> void:
	var price: int = Loadout.PRICE_BY_LEVEL[1]
	for mode: int in [Rewards.Mode.QUICK_RACE_SOLO, Rewards.Mode.CAREER_SOLO]:
		var lowest := _lowest_payout(mode, Rewards.STANDARD_LAPS)
		_check(lowest >= price, "%s: every three-lap finish (lowest %d) affords the %d-credit first upgrade"
			% [Rewards.Mode.keys()[mode], lowest, price])
	var highest_one_lap := -1
	for place in range(1, Rewards.FIELD_SIZE + 1):
		highest_one_lap = maxi(highest_one_lap, Model.payout(Rewards.Mode.QUICK_RACE_SOLO, place, 1, Rewards.STYLE_CREDIT_CAP))
	_check(highest_one_lap < price, "no single one-lap finish (best %d) pays a first upgrade" % highest_one_lap)

	var quick := Model.apply_quick_race(Model.fresh_profile(), Model.REFERENCE_CAR_ID, Rewards.FIELD_SIZE, Rewards.STANDARD_LAPS, 0)
	_check(bool(quick.get("ok", false)) and int(quick.get("credits", 0)) == Rewards.BASE_CREDITS,
		"last-place three-lap Quick Race through RaceProgress pays the %d base" % Rewards.BASE_CREDITS)
	if bool(quick.get("ok", false)):
		var bought := Loadout.purchase(quick["profile"], Model.REFERENCE_CAR_ID, Loadout.Category.ENGINE)
		_check(bought.ok and int(bought.profile["credits"]) == Rewards.BASE_CREDITS - price,
			"that single Quick Race finish buys Engine level 1 through GarageLoadout")
		var second := Loadout.purchase(bought.profile, Model.REFERENCE_CAR_ID, Loadout.Category.TIRES) if bought.ok else null
		_check(second != null and not second.ok and second.code == "insufficient-credits",
			"a second level is not yet affordable (no hidden bonus)")

	var cup := Catalog.cup_by_id(catalog, COASTAL)
	var roster := Launch.build_roster(cup, Model.HUMAN_ID, Model.REFERENCE_CAR_ID, 5)
	var started = Cup.start(Model.fresh_profile(), catalog, COASTAL, Model.HUMAN_ID, roster["roster"], "rookie", 5)
	_check(started.ok, "fresh profile starts Coastal Cup")
	if started.ok:
		var ids := _ids(roster["roster"])
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var token: String = started.profile["cups"][COASTAL]["pending_token"]
		var done = Cup.complete(started.profile, catalog, COASTAL, token, cup["course_ids"][0],
			Model.classification(ids, Rewards.FIELD_SIZE, rng), Model.career_result(started.profile, Model.REFERENCE_CAR_ID, Rewards.FIELD_SIZE),
			Rewards.STANDARD_LAPS, Model.SYNTHETIC_BEST_LAP_US, 0.0)
		_check(done.ok and done.credits == Rewards.BASE_CREDITS, "last-place Career round pays the base through CareerCup")
		if done.ok:
			var bought := Loadout.purchase(done.profile, Model.REFERENCE_CAR_ID, Loadout.Category.TIRES)
			_check(bought.ok, "that Career finish buys Tires level 1 between rounds")

	var one_lap := Model.apply_quick_race(Model.fresh_profile(), Model.REFERENCE_CAR_ID, 1, 1, Rewards.STYLE_CREDIT_CAP)
	if bool(one_lap.get("ok", false)):
		var refused := Loadout.purchase(one_lap["profile"], Model.REFERENCE_CAR_ID, Loadout.Category.ENGINE)
		_check(not refused.ok and refused.code == "insufficient-credits", "a best one-lap finish cannot buy the first upgrade")
	else:
		_check(false, "one-lap Quick Race finish applies through RaceProgress")


func _reference_distribution() -> void:
	_check(Loadout.FULL_GARAGE_COST == 3 * (int(Loadout.PRICE_BY_LEVEL[1]) + int(Loadout.PRICE_BY_LEVEL[2])),
		"design full-car cost is three categories of 800 + 1,600")
	var reference := Loadout.economy_reference()
	_check(bool(reference["ok"]) and int(reference["finishes"]) == REFERENCE_FINISHES,
		"GarageLoadout.economy_reference reports %d finishes" % REFERENCE_FINISHES)
	var uniform := Model.expectation(Model.DISTRIBUTIONS["uniform"], Rewards.STANDARD_LAPS, 50)
	_check(int(uniform["numerator"]) * 1 == 975 * int(uniform["denominator"]), "uniform places with 50 style expect exactly 975 per finish")
	var ratio: float = Model.expected_finishes(Loadout.FULL_GARAGE_COST, uniform)["ratio"]
	_check(absf(ratio - 7200.0 / 975.0) < 1e-9 and ratio > 7.0 and ratio < 8.0, "reference ratio is 7.38 finishes (about eight)")
	for name: String in Model.DISTRIBUTION_ORDER:
		for style: int in Model.STYLE_LEVELS:
			var expected := Model.expectation(Model.DISTRIBUTIONS[name], Rewards.STANDARD_LAPS, style)
			var whole: int = Model.expected_finishes(Loadout.FULL_GARAGE_COST, expected)["whole"]
			_check(whole >= FULL_CAR_MIN_FINISHES and whole <= FULL_CAR_MAX_FINISHES,
				"%s places with %d style need %d finishes for a full car (design %d-%d)"
				% [name, style, whole, FULL_CAR_MIN_FINISHES, FULL_CAR_MAX_FINISHES])
	# The exact reference sequence through real profiles: places 1..8 in turn.
	_check(_finishes_until(Loadout.FULL_GARAGE_COST, [1, 2, 3, 4, 5, 6, 7, 8], 50) == REFERENCE_FINISHES,
		"cycling places 1-8 with 50 style through RaceProgress affords a full car on finish 8")
	_check(_finishes_until(Loadout.FULL_GARAGE_COST, [8], 0) == FULL_CAR_MAX_FINISHES,
		"base-only finishes afford a full car on finish 9")
	_check(_finishes_until(Loadout.FULL_GARAGE_COST, [1], Rewards.STYLE_CREDIT_CAP) == FULL_CAR_MIN_FINISHES,
		"maximum 1,300 finishes afford a full car on finish 6")
	var purchasable := Model.purchasable_levels_per_car()
	_notes["purchasable_per_car"] = purchasable
	_check(int(purchasable["levels"]) == EXPECTED_PURCHASABLE_LEVELS and int(purchasable["cost"]) == EXPECTED_PURCHASABLE_COST,
		"GarageLoadout sells %d levels for %d credits per car (got %d for %d)"
		% [EXPECTED_PURCHASABLE_LEVELS, EXPECTED_PURCHASABLE_COST, int(purchasable["levels"]), int(purchasable["cost"])])
	_check(Model.unexpected_refusals(purchasable["refusals"]).is_empty() and (purchasable["refusals"] as Dictionary).size() == Model.EXPECTED_REFUSALS.size(),
		"GarageLoadout refuses exactly %s (got %s)" % [str(Model.EXPECTED_REFUSALS), str(purchasable["refusals"])])


func _lap_scaling() -> void:
	var one_ok := true
	var five_ok := true
	var monotone := true
	for place in range(1, Rewards.FIELD_SIZE + 1):
		for style in range(0, Rewards.STYLE_CREDIT_CAP + 1):
			var one := Model.payout(Rewards.Mode.QUICK_RACE_SOLO, place, 1, style)
			var three := Model.payout(Rewards.Mode.QUICK_RACE_SOLO, place, 3, style)
			var five := Model.payout(Rewards.Mode.QUICK_RACE_SOLO, place, 5, style)
			# One half-up rounding of laps/3 adds at most 1/3 credit per lap.
			one_ok = one_ok and 3 * one <= three + 1
			five_ok = five_ok and 3 * five <= 5 * three + 1
			monotone = monotone and one < three and three < five
	_check(one_ok, "one lap earns at most the single rounding (1/3 credit per lap) more per lap than three laps")
	_check(five_ok, "five laps earn at most 1/15 credit per lap more than three laps")
	_check(monotone, "longer Quick Races pay more for every place and style")
	var sources := Model.duration_sources()
	var stale := Model.freshness_failures(sources)
	_check(stale.is_empty(), "every duration source names the current course file: %s" % str(stale))
	var countdown := State.DEFAULT_COUNTDOWN_SECONDS
	for course_id: String in sources:
		var source: Dictionary = sources[course_id]
		_check(bool(source["measured"]), "%s has measured reference laps" % course_id)
		if not bool(source["measured"]):
			continue
		# Conservative: treat the standing lap as no slower than a flying lap
		# and count only the 3 s countdown as per-event overhead.
		var lap := maxf(float(source["standing_s"]), float(source["flying_s"]))
		var flying := float(source["flying_s"])
		var worst := 0.0
		for place in range(1, Rewards.FIELD_SIZE + 1):
			for style in range(0, Rewards.STYLE_CREDIT_CAP + 1):
				var one_rate := Model.payout(Rewards.Mode.QUICK_RACE_SOLO, place, 1, style) / (lap + countdown)
				var three_rate := Model.payout(Rewards.Mode.QUICK_RACE_SOLO, place, 3, style) / (lap + 2.0 * flying + countdown)
				worst = maxf(worst, one_rate / three_rate)
		_check(worst < 1.0, "%s: one-lap farming pays less per minute than three laps (worst ratio %.4f)" % [course_id, worst])


func _non_reward_modes() -> void:
	for mode: int in Rewards.Mode.values():
		var paid := Rewards.race_credits(mode, Rewards.Outcome.FINISHED, 1, Rewards.STANDARD_LAPS, 1000.0)
		if Rewards.is_reward_mode(mode):
			_check(bool(paid["ok"]) and int(paid["credits"]) == 1300, "%s pays a finish" % Rewards.Mode.keys()[mode])
		else:
			_check(bool(paid["ok"]) and int(paid["credits"]) == 0 and paid["code"] == Rewards.CODE_NON_REWARD_MODE,
				"%s pays nothing" % Rewards.Mode.keys()[mode])
	for mode: int in [Rewards.Mode.QUICK_RACE_SOLO, Rewards.Mode.CAREER_SOLO]:
		for outcome: int in [Rewards.Outcome.DNF, Rewards.Outcome.ABANDONED, Rewards.Outcome.WITHDRAWN]:
			var paid := Rewards.race_credits(mode, outcome, 1, Rewards.STANDARD_LAPS, 1000.0)
			_check(bool(paid["ok"]) and int(paid["credits"]) == 0 and paid["code"] == Rewards.CODE_NOT_FINISHED,
				"%s %s pays nothing" % [Rewards.Mode.keys()[mode], Rewards.Outcome.keys()[outcome]])
	_check(Flow.mode_allows_rewards(Flow.Mode.QUICK_RACE) and Flow.mode_allows_rewards(Flow.Mode.CAREER),
		"GameFlow allows rewards for solo Quick Race and Career")
	var fresh := Model.fresh_profile()
	for name: String in NON_REWARD_FLOW_MODES:
		var mode: int = Flow.Mode[name]
		_check(not Flow.mode_allows_rewards(mode), "GameFlow marks %s ineligible" % name)
		var forged := Model.quick_race_result(fresh, Model.REFERENCE_CAR_ID, 1)
		forged["mode"] = mode
		var applied := Progress.complete(fresh, forged, "event-%012d" % int(fresh["next_event_sequence"]),
			Rewards.STANDARD_LAPS, Model.SYNTHETIC_BEST_LAP_US, 1000.0)
		_check(not bool(applied.get("ok", true)) and int(applied.get("credits", -1)) == 0,
			"RaceProgress refuses a %s result even when marked eligible" % name)
	var dnf := Model.quick_race_result(fresh, Model.REFERENCE_CAR_ID, 1)
	dnf["outcome"] = Flow.Outcome.DNF
	dnf["reward_eligible"] = false
	var refused := Progress.complete(fresh, dnf, "event-%012d" % int(fresh["next_event_sequence"]),
		Rewards.STANDARD_LAPS, Model.SYNTHETIC_BEST_LAP_US, 1000.0)
	_check(not bool(refused.get("ok", true)) and int(refused.get("credits", -1)) == 0, "RaceProgress refuses a Quick Race DNF")


func _career_unlocks(catalog: Dictionary) -> void:
	var order := Catalog.cup_ids(catalog)
	var last := Catalog.walk_career(catalog, {}, Catalog.FIELD_SIZE)
	_check(bool(last["ok"]) and last["completed_cup_ids"] == order and (last["unlocked"] as Array).size() == 7
		and int(last["credits_balance"]) == 0, "eighth in every cup completes all four cups in order for seven cars, spending no credits")
	var podium := Catalog.walk_career(catalog, {}, DESIGN_PODIUM_PLACE)
	_check(bool(podium["ok"]) and (podium["unlocked"] as Array).size() == 11, "third place in every cup reaches eleven cars")
	var fourth := Catalog.walk_career(catalog, {}, DESIGN_PODIUM_PLACE + 1)
	_check(bool(fourth["ok"]) and (fourth["unlocked"] as Array).size() == 7, "fourth place in every cup earns completion cars only")
	var first := Catalog.walk_career(catalog, {}, 1)
	_check(bool(first["ok"]) and (first["unlocked"] as Array).size() == Schema.CAR_IDS.size(), "winning every cup reaches all twelve cars")

	var walk := Model.career_walk(catalog, Model.DISTRIBUTIONS["always_first"], 50, Model.Policy.SAVE, 1, 40)
	_check((walk["errors"] as Array).is_empty() and bool(walk["profile_valid"]), "service walk from a fresh profile runs cleanly: %s" % str(walk["errors"]))
	var expected := [
		[COASTAL, 2, ["car.trailbox", "car.longshot"]],
		["cup.highlands", 4, ["car.meridian", "car.rook"]],
		["cup.skyline", 6, ["car.sandhammer", "car.prism"]],
		[STORM_TOUR, 12, ["car.vortex", "car.arrowhead", "car.thunderbrick"]],
	]
	var cups: Array = walk["cups"]
	_check(cups.size() == expected.size(), "a winning walk needs exactly one attempt per cup (%d)" % cups.size())
	for index in mini(cups.size(), expected.size()):
		var row: Dictionary = cups[index]
		var want: Array = expected[index]
		_check(row["cup"] == want[0] and int(row["after_event"]) == int(want[1]) and Array(row["awarded"]) == Array(want[2]),
			"unlock %d: %s after event %d grants %s (got %s after %d: %s)"
			% [index + 1, want[0], want[1], str(want[2]), row["cup"], int(row["after_event"]), str(row["awarded"])])
	var rules_level: Dictionary = walk["rules_level_cups"]
	_check(rules_level.is_empty(), "every cup starts through CareerCup, Storm Tour included: %s" % str(rules_level))
	_check(bool(walk["complete"]) and int(walk["owned"]) == Schema.CAR_IDS.size(), "the winning walk owns all twelve cars")
	_check(int(walk["credits_balance"]) == 12 * Model.payout(Rewards.Mode.CAREER_SOLO, 1, 3, 50),
		"every event paid once and no credits were spent to access a car")
	var launch := {}
	for cup_id in order:
		launch[cup_id] = Launch.preset_physics_status(Catalog.cup_by_id(catalog, cup_id))["code"]
	_notes["career_launch_status"] = launch

	var poor := Model.career_walk(catalog, Model.DISTRIBUTIONS["always_last"], 0, Model.Policy.SAVE, 1, 12)
	var poor_cups: Array = poor["cups"]
	_check((poor["errors"] as Array).is_empty() and poor_cups.size() == 4 and int(poor["owned"]) == 7,
		"eighth place everywhere still completes all four cups for the four completion cars")
	_check(int(poor["credits_balance"]) == 12 * Rewards.BASE_CREDITS, "eighth place still earns the base for every event")
	_recovery_after_poor_result(catalog)


## A poor Coastal result earns the completion car; a later better attempt
## earns the podium car once, and repeating it grants nothing more.
func _recovery_after_poor_result(catalog: Dictionary) -> void:
	var profile := _run_cup(catalog, Model.fresh_profile(), COASTAL, [8, 8], 3)
	_check(not profile.is_empty() and (profile["unlocked_car_ids"] as Array).has("car.trailbox")
		and not (profile["unlocked_car_ids"] as Array).has("car.longshot"), "two eighth places earn Trailbox only")
	if profile.is_empty():
		return
	var improved := _run_cup(catalog, profile, COASTAL, [1, 1], 4)
	_check(not improved.is_empty() and (improved["unlocked_car_ids"] as Array).has("car.longshot"), "a later winning retry earns Longshot")
	if improved.is_empty():
		return
	var again := _run_cup(catalog, improved, COASTAL, [1, 1], 5)
	_check(not again.is_empty() and (again["unlocked_car_ids"] as Array).count("car.longshot") == 1
		and (again["unlocked_car_ids"] as Array).size() == (improved["unlocked_car_ids"] as Array).size(),
		"repeating the winning cup grants no duplicate car")


## Through the production path (EventConfig, as the menu builds Quick Race),
## every course and offered lap count has a reference and its cap lets every
## modelled pace band finish.
func _safety_cap() -> void:
	var sources := Model.duration_sources()
	var factors := Model.pace_factors()
	var slowest := float(factors[Model.PACE_ORDER[-1]])
	var exceeded: Array[String] = []
	for course_id: String in sources:
		var source: Dictionary = sources[course_id]
		for laps: int in Rewards.QUICK_RACE_LAPS:
			var production := Model.production_safety_cap(course_id, laps)
			var reference := Model.reference_race_seconds(source, laps)
			_check(bool(production["ok"]) and float(production["reference_s"]) >= reference,
				"%s/%d: EventConfig reference %.1f s (%s) covers the measured race %.1f s"
				% [course_id, laps, float(production["reference_s"]), production["code"], reference])
			if reference * slowest >= float(production["cap_s"]):
				exceeded.append("%s/%d" % [course_id.trim_prefix("course."), laps])
	_check(exceeded.is_empty(), "every offered lap count fits the production safety cap at %s pace (x%.2f): %s"
		% [Model.PACE_ORDER[-1], slowest, str(exceeded)])


func _lowest_payout(mode: int, laps: int) -> int:
	var lowest := -1
	for place in range(1, Rewards.FIELD_SIZE + 1):
		for style in range(0, Rewards.STYLE_CREDIT_CAP + 1):
			var paid := Model.payout(mode, place, laps, style)
			lowest = paid if lowest < 0 else mini(lowest, paid)
	return lowest


## Finish count at which cumulative RaceProgress credits first reach `cost`,
## cycling through `places`; -1 if not within 40 finishes.
func _finishes_until(cost: int, places: Array, style: int) -> int:
	var profile := Model.fresh_profile()
	for finish in range(1, 41):
		var place := int(places[(finish - 1) % places.size()])
		var applied := Model.apply_quick_race(profile, Model.REFERENCE_CAR_ID, place, Rewards.STANDARD_LAPS, style)
		if not bool(applied.get("ok", false)):
			return -1
		profile = applied["profile"]
		if int(profile["credits"]) >= cost:
			return finish
	return -1


## Start `cup_id` and complete each round with the human at `places[round]`.
## Returns the final profile, or an empty Dictionary on any refusal.
func _run_cup(catalog: Dictionary, profile: Dictionary, cup_id: String, places: Array, seed_value: int) -> Dictionary:
	var cup := Catalog.cup_by_id(catalog, cup_id)
	var roster := Launch.build_roster(cup, Model.HUMAN_ID, Model.REFERENCE_CAR_ID, seed_value)
	var started = Cup.start(profile, catalog, cup_id, Model.HUMAN_ID, roster["roster"], "rookie", seed_value)
	if not started.ok:
		return {}
	var current: Dictionary = started.profile
	var ids := _ids(roster["roster"])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for round_index in places.size():
		var place := int(places[round_index])
		var token: String = current["cups"][cup_id]["pending_token"]
		var done = Cup.complete(current, catalog, cup_id, token, cup["course_ids"][round_index],
			Model.classification(ids, place, rng), Model.career_result(current, Model.REFERENCE_CAR_ID, place),
			int(cup["laps"]), Model.SYNTHETIC_BEST_LAP_US, 0.0)
		if not done.ok:
			return {}
		current = done.profile
	return current


func _ids(roster: Array) -> Array:
	var ids: Array = []
	for participant: Dictionary in roster:
		ids.append(participant["participant_id"])
	return ids


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
