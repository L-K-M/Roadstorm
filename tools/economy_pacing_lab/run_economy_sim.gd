extends SceneTree
## PLAN M6.6 economy simulation report.
##
## Usage (private imported snapshot):
##   godot --headless --path <snapshot> --script res://tools/economy_pacing_lab/run_economy_sim.gd \
##     -- --output=<absolute JSON path> [--seeds=N] [--quick-seeds=N] [--intentional-failure]
##
## `--seeds` sets the Career Monte Carlo runs per place distribution (FOCUS
## policy). Places and cup results do not depend on purchases, so the SPREAD
## policy reuses the first min(N, SPREAD_SEEDS) seeds for its purchase marks.
## `--quick-seeds` sets the Quick Race grind runs per configuration.
##
## Writes one JSON report and prints `ECONOMY_SIM_SUMMARY {json}`. Exit 0 only
## when every modelled finish and cup result was accepted by the production
## services and agreed with RewardRules, every purchase refusal is the known
## Chassis `unrepresentable-effects` case, every duration source names the
## current course file, and every offered race fits the production safety cap
## at every modelled pace. `--intentional-failure` adds one failed check so
## callers can prove the exit path.

const Model := preload("res://tools/economy_pacing_lab/economy_model.gd")
const Rewards := preload("res://src/progression/reward_rules.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const Catalog := preload("res://src/progression/cup_catalog.gd")
const Standings := preload("res://src/progression/cup_standings.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const State := preload("res://src/race/race_state.gd")

const DEFAULT_SEEDS := 100
const DEFAULT_QUICK_SEEDS := 50
const SPREAD_SEEDS := 20
const QUICK_RACE_MAX_FINISHES := 80
const CAREER_MAX_EVENTS := 400
const SEED_BASE := 6600
const CUP_ODDS_SAMPLES := 2000

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	var output := ""
	var seeds := DEFAULT_SEEDS
	var quick_seeds := DEFAULT_QUICK_SEEDS
	var intentional := false
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output="):
			output = argument.trim_prefix("--output=")
		elif argument.begins_with("--seeds=") and argument.trim_prefix("--seeds=").is_valid_int():
			seeds = maxi(1, argument.trim_prefix("--seeds=").to_int())
		elif argument.begins_with("--quick-seeds=") and argument.trim_prefix("--quick-seeds=").is_valid_int():
			quick_seeds = maxi(1, argument.trim_prefix("--quick-seeds=").to_int())
		elif argument == "--intentional-failure":
			intentional = true
		else:
			printerr("ECONOMY_SIM unknown argument: " + argument)
			quit(2)
			return
	if output.is_empty() or not output.is_absolute_path():
		printerr("ECONOMY_SIM requires --output=<absolute path>")
		quit(2)
		return
	var started := Time.get_ticks_msec()
	var report := _build(seeds, quick_seeds)
	if intentional:
		_check(false, "deliberate failure probe")
	report["checks"] = _checks
	report["failures"] = _failures
	report["elapsed_ms"] = Time.get_ticks_msec() - started
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		printerr("ECONOMY_SIM cannot write " + output)
		quit(2)
		return
	file.store_string(JSON.stringify(report, "  ", true, true) + "\n")
	file.close()
	var passed := _failures.is_empty()
	print("ECONOMY_SIM_SUMMARY ", JSON.stringify({"pass": passed, "checks": _checks,
		"failed": _failures.size(), "failures": _failures.slice(0, 10), "seeds": seeds,
		"elapsed_ms": report["elapsed_ms"], "output": output}))
	quit(0 if passed else 1)


func _build(seeds: int, quick_seeds: int) -> Dictionary:
	var loaded := Catalog.load_default()
	_check(bool(loaded["ok"]), "production cup catalog loads")
	var catalog: Dictionary = loaded["catalog"]
	var purchasable := Model.purchasable_levels_per_car()
	_check(Model.unexpected_refusals(purchasable["refusals"]).is_empty(),
		"GarageLoadout refuses only %s on a rich profile: %s" % [str(Model.EXPECTED_REFUSALS), str(purchasable["refusals"])])
	var report := {
		"model_revision": Model.MODEL_REVISION,
		"rules": {"reward": Rewards.RULES_REVISION, "loadout": Loadout.RULES_REVISION,
			"standings": Standings.RULES_REVISION, "cup_catalog": str(catalog.get("revision", "")),
			"cup_catalog_status": str(catalog.get("status", ""))},
		"prices": {"by_level": Loadout.PRICE_BY_LEVEL, "full_car_design": Loadout.FULL_GARAGE_COST,
			"purchasable_per_car": purchasable},
		"economy_reference": Loadout.economy_reference(),
		"seeds": seeds, "quick_seeds": quick_seeds, "spread_seeds": mini(seeds, SPREAD_SEEDS), "seed_base": SEED_BASE,
		"distributions": Model.DISTRIBUTIONS, "pace_factors": Model.pace_factors(),
		"overhead_seconds": Model.OVERHEAD_SECONDS,
		"expected_refusals": Model.EXPECTED_REFUSALS,
		"standing_start_allowance_s": Model.EventConfig.STANDING_START_ALLOWANCE_SECONDS,
	}
	report["payout_table"] = Model.payout_table()
	report["non_reward_modes"] = _non_reward_modes()
	report["expectations"] = _expectations(int(purchasable["cost"]))
	report["per_lap"] = _per_lap()
	report["durations"] = _durations()
	report["credits_per_minute"] = _credits_per_minute(report["durations"])
	report["quick_race"] = _quick_race(quick_seeds)
	report["career_unlock_graph"] = _unlock_graph(catalog)
	report["cup_odds"] = _cup_odds(catalog)
	report["career"] = _career(catalog, seeds, report["durations"])
	report["career_playable"] = _career_playable(catalog, seeds, report["durations"])
	return report


func _non_reward_modes() -> Dictionary:
	var out := {}
	for mode: int in Rewards.Mode.values():
		var paid := Rewards.race_credits(mode, Rewards.Outcome.FINISHED, 1, 3, 1000.0)
		out[Rewards.Mode.keys()[mode]] = int(paid["credits"])
	for outcome: int in [Rewards.Outcome.DNF, Rewards.Outcome.ABANDONED, Rewards.Outcome.WITHDRAWN]:
		var paid := Rewards.race_credits(Rewards.Mode.CAREER_SOLO, outcome, 1, 3, 1000.0)
		out["CAREER_SOLO/" + Rewards.Outcome.keys()[outcome]] = int(paid["credits"])
	return out


func _expectations(current_full_cost: int) -> Array:
	var rows: Array = []
	for name: String in Model.DISTRIBUTION_ORDER:
		for style: int in Model.STYLE_LEVELS:
			for laps: int in Rewards.QUICK_RACE_LAPS:
				var expected := Model.expectation(Model.DISTRIBUTIONS[name], laps, style)
				rows.append({"distribution": name, "style": style, "laps": laps,
					"numerator": expected["numerator"], "denominator": expected["denominator"],
					"mean": expected["mean"],
					"first_upgrade": Model.expected_finishes(Loadout.PRICE_BY_LEVEL[1], expected),
					"current_full_car": Model.expected_finishes(current_full_cost, expected),
					"design_full_car": Model.expected_finishes(Loadout.FULL_GARAGE_COST, expected),
					"design_full_garage": Model.expected_finishes(Schema.CAR_IDS.size() * Loadout.FULL_GARAGE_COST, expected)})
	return rows


## Credits per lap for every place and style credit amount, per lap count,
## and the largest per-lap advantage of a shorter race over three laps.
func _per_lap() -> Dictionary:
	var worst := {"1": {"excess": -INF}, "5": {"excess": -INF}}
	for place in range(1, Rewards.FIELD_SIZE + 1):
		for style in range(0, Rewards.STYLE_CREDIT_CAP + 1):
			var three := Model.payout(Rewards.Mode.QUICK_RACE_SOLO, place, 3, style)
			for laps: int in [1, 5]:
				var paid := Model.payout(Rewards.Mode.QUICK_RACE_SOLO, place, laps, style)
				var excess := float(paid) / float(laps) - float(three) / 3.0
				var key := str(laps)
				if excess > float(worst[key]["excess"]):
					worst[key] = {"excess": excess, "place": place, "style": style, "credits": paid, "three_lap": three}
	return worst


## Per course and lap count: the model's reference race time from measured
## laps, and the production reference and safety cap from EventConfig (the
## menu's path to RaceWorld). Stale sources and any modelled pace that cannot
## finish before the production cap fail the run.
func _durations() -> Dictionary:
	var sources := Model.duration_sources()
	for stale: String in Model.freshness_failures(sources):
		_check(false, "duration source is not current: " + stale)
	var factors := Model.pace_factors()
	var courses := {}
	for course_id: String in sources:
		var source: Dictionary = sources[course_id]
		_check(bool(source["measured"]), "%s has measured flying and standing reference laps" % course_id)
		var by_laps := {}
		for laps: int in Rewards.QUICK_RACE_LAPS:
			var reference := Model.reference_race_seconds(source, laps)
			var production := Model.production_safety_cap(course_id, laps)
			var cap := float(production["cap_s"])
			_check(bool(production["ok"]), "%s/%d: EventConfig derives a reference duration (%s)" % [course_id, laps, production["code"]])
			_check(float(production["reference_s"]) >= reference,
				"%s/%d: production reference %.1f s covers the measured standing-start race %.1f s" % [course_id, laps, float(production["reference_s"]), reference])
			var paces := {}
			for band: String in Model.PACE_ORDER:
				var race_s := reference * float(factors[band])
				paces[band] = {"race_s": race_s, "within_safety_cap": race_s < cap,
					"event_minutes": Model.event_minutes(source, laps, float(factors[band]))}
				_check(race_s < cap, "%s/%d: %s pace (%.0f s) finishes before the production safety cap (%.0f s)" % [course_id, laps, band, race_s, cap])
			by_laps[str(laps)] = {"reference_race_s": reference, "production_reference_s": production["reference_s"],
				"production_reference_code": production["code"], "safety_cap_s": cap,
				"standard_window_ratio": State.DEFAULT_STANDARD_DEADLINE_SECONDS / reference,
				"paces": paces}
		courses[course_id] = {"source": source, "laps": by_laps}
	return courses


## Estimated credits per minute by course, laps and pace for three place
## distributions at 50 style credits, with and without the fixed overhead.
func _credits_per_minute(durations: Dictionary) -> Array:
	var rows: Array = []
	var factors := Model.pace_factors()
	for name: String in ["uniform", "beginner", "intermediate"]:
		for laps: int in Rewards.QUICK_RACE_LAPS:
			var mean := float(Model.expectation(Model.DISTRIBUTIONS[name], laps, 50)["mean"])
			for course_id: String in durations:
				var source: Dictionary = durations[course_id]["source"]
				for band: String in Model.PACE_ORDER:
					var race_minutes := Model.event_minutes(source, laps, float(factors[band]), 0.0)
					var event_minutes := Model.event_minutes(source, laps, float(factors[band]))
					rows.append({"distribution": name, "laps": laps, "course": course_id, "pace": band,
						"mean_credits": mean, "racing_only": mean / race_minutes, "with_overhead": mean / event_minutes,
						"event_minutes": event_minutes})
	return rows


func _quick_race(seeds: int) -> Array:
	var rows: Array = []
	var policies := {"focus": Model.Policy.FOCUS, "spread": Model.Policy.SPREAD}
	for name: String in Model.DISTRIBUTION_ORDER:
		for style: int in Model.STYLE_LEVELS:
			for laps: int in Rewards.QUICK_RACE_LAPS:
				# Full style x laps coverage for the reference; three-lap only otherwise.
				if laps != 3 and not (name == "uniform" and style == 50):
					continue
				for policy_name: String in policies:
					var deterministic := _is_deterministic(Model.DISTRIBUTIONS[name])
					var runs := 1 if deterministic else seeds
					var samples := {}
					for index in runs:
						var run := Model.quick_race_grind(Model.DISTRIBUTIONS[name], laps, style,
							policies[policy_name], SEED_BASE + index, QUICK_RACE_MAX_FINISHES)
						_check((run["mismatches"] as Array).is_empty() and bool(run["profile_valid"]),
							"quick race %s/%d/%d/%s seed %d: %s" % [name, style, laps, policy_name, index, str(run["mismatches"])])
						var unexpected := Model.unexpected_refusals(run["refusals"])
						_check(unexpected.is_empty(), "quick race %s/%d/%d/%s seed %d: unexpected purchase refusals %s"
							% [name, style, laps, policy_name, index, str(unexpected)])
						for key: String in run["milestones"]:
							if not samples.has(key):
								samples[key] = []
							samples[key].append(int(run["milestones"][key]))
						if index == 0:
							samples["_refusals"] = run["refusals"]
					var summary := {}
					for key: String in samples:
						summary[key] = samples[key] if key.begins_with("_") else _stats(samples[key])
					rows.append({"distribution": name, "style": style, "laps": laps, "policy": policy_name,
						"runs": runs, "milestones": summary})
	return rows


func _unlock_graph(catalog: Dictionary) -> Dictionary:
	var out := {}
	for place: int in [1, 3, 4, 8]:
		var walked := Catalog.walk_career(catalog, {}, place)
		out["every_cup_place_%d" % place] = {"ok": walked["ok"], "completed": walked["completed_cup_ids"],
			"unlocked": (walked["unlocked"] as Array).size(), "credits_balance": walked["credits_balance"]}
	return out


## Per-attempt cup place odds for each place distribution, from
## CupStandings.career_outcome over seeded classifications with the AI in a
## uniformly random order. Pure rules; no profile involved.
func _cup_odds(catalog: Dictionary) -> Array:
	var rows: Array = []
	for name: String in Model.DISTRIBUTION_ORDER:
		for cup_id: String in ["cup.coastal", "cup.storm_tour"]:
			var cup := Catalog.cup_by_id(catalog, cup_id)
			var roster := Model.Launch.build_roster(cup, Model.HUMAN_ID, Model.REFERENCE_CAR_ID, 1)
			var ids: Array = []
			for participant: Dictionary in roster["roster"]:
				ids.append(participant["participant_id"])
			var sampler := Model.PlaceSampler.new(Model.DISTRIBUTIONS[name], SEED_BASE)
			var rng := RandomNumberGenerator.new()
			rng.seed = SEED_BASE + 1
			var counts := {"podium": 0, "victory": 0}
			var refused := 0
			var samples := 1 if _is_deterministic(Model.DISTRIBUTIONS[name]) else CUP_ODDS_SAMPLES
			for index in samples:
				var events: Array = []
				for round_index in (cup["course_ids"] as Array).size():
					events.append(Model.classification(ids, sampler.next_place(), rng))
				var outcome := Standings.career_outcome(catalog, cup_id, ids, Model.HUMAN_ID, events)
				refused += 0 if bool(outcome["ok"]) else 1
				if bool(outcome["ok"]):
					counts["podium"] += 1 if bool(outcome["podium"]) else 0
					counts["victory"] += 1 if bool(outcome["victory"]) else 0
			_check(refused == 0, "cup odds %s/%s: CupStandings refused %d samples" % [name, cup_id, refused])
			rows.append({"distribution": name, "cup": cup_id, "rounds": (cup["course_ids"] as Array).size(),
				"samples": samples, "podium": float(counts["podium"]) / samples, "victory": float(counts["victory"]) / samples})
	return rows


func _career(catalog: Dictionary, seeds: int, durations: Dictionary) -> Array:
	var rows: Array = []
	var factors := Model.pace_factors()
	var policies := {"focus": Model.Policy.FOCUS, "spread": Model.Policy.SPREAD}
	for name: String in Model.DISTRIBUTION_ORDER:
		for policy_name: String in policies:
			var deterministic := _is_deterministic(Model.DISTRIBUTIONS[name])
			var runs := 1 if deterministic else (seeds if policy_name == "focus" else mini(seeds, SPREAD_SEEDS))
			var collected := {}
			var launch_blocked := {}
			var rules_level := {}
			var refusals := {}
			var complete_runs := 0
			var example: Dictionary = {}
			for index in runs:
				var walk := Model.career_walk(catalog, Model.DISTRIBUTIONS[name], 50,
					policies[policy_name], SEED_BASE + index, CAREER_MAX_EVENTS)
				_check((walk["errors"] as Array).is_empty() and bool(walk["profile_valid"]),
					"career %s/%s seed %d: %s" % [name, policy_name, index, str(walk["errors"])])
				var unexpected := Model.unexpected_refusals(walk["refusals"])
				_check(unexpected.is_empty(), "career %s/%s seed %d: unexpected purchase refusals %s"
					% [name, policy_name, index, str(unexpected)])
				launch_blocked.merge(walk["launch_blocked"], true)
				rules_level.merge(walk["rules_level_cups"], true)
				refusals.merge(walk["refusals"], true)
				if bool(walk["complete"]):
					complete_runs += 1
				var marks := _career_marks(walk, durations, factors)
				for key: String in marks:
					if not collected.has(key):
						collected[key] = []
					collected[key].append(marks[key])
				if index == 0:
					example = {"cups": walk["cups"], "unlocks": walk["unlocks"], "event_count": walk["event_count"],
						"owned": walk["owned"], "credits_balance": walk["credits_balance"],
						"favourite_levels": walk["favourite_levels"]}
			var summary := {}
			for key: String in collected:
				summary[key] = _stats(collected[key])
			rows.append({"distribution": name, "policy": policy_name, "style": 50, "runs": runs,
				"complete_runs": complete_runs, "launch_blocked": launch_blocked, "rules_level_cups": rules_level,
				"refusals": refusals, "marks": summary, "example": example})
	return rows


## Career limited to cups the current build can launch, FOCUS policy.
func _career_playable(catalog: Dictionary, seeds: int, durations: Dictionary) -> Array:
	var rows: Array = []
	var factors := Model.pace_factors()
	for name: String in Model.DISTRIBUTION_ORDER:
		var runs := 1 if _is_deterministic(Model.DISTRIBUTIONS[name]) else seeds
		var collected := {}
		var excluded := {}
		var complete_runs := 0
		var owned := 0
		for index in runs:
			var walk := Model.career_walk(catalog, Model.DISTRIBUTIONS[name], 50, Model.Policy.FOCUS,
				SEED_BASE + index, CAREER_MAX_EVENTS, false, true)
			_check((walk["errors"] as Array).is_empty() and bool(walk["profile_valid"]),
				"playable career %s seed %d: %s" % [name, index, str(walk["errors"])])
			_check(Model.unexpected_refusals(walk["refusals"]).is_empty(), "playable career %s seed %d: unexpected purchase refusals %s"
				% [name, index, str(Model.unexpected_refusals(walk["refusals"]))])
			excluded.merge(walk["excluded_cups"], true)
			owned = maxi(owned, int(walk["owned"]))
			if bool(walk["playable_complete"]):
				complete_runs += 1
			var marks := _career_marks(walk, durations, factors)
			marks["playable_collection:events"] = int(walk["event_count"]) if bool(walk["playable_complete"]) else -1
			for band: String in Model.PACE_ORDER:
				var minutes: float = -1.0
				if bool(walk["playable_complete"]):
					minutes = 0.0
					for event: Dictionary in walk["events"]:
						minutes += Model.event_minutes(durations[event["course"]]["source"], 3, float(factors[band]))
				marks["playable_collection:minutes:" + band] = minutes
			for key: String in marks:
				if not collected.has(key):
					collected[key] = []
				collected[key].append(marks[key])
		var summary := {}
		for key: String in collected:
			summary[key] = _stats(collected[key])
		rows.append({"distribution": name, "policy": "focus", "style": 50, "runs": runs,
			"complete_runs": complete_runs, "excluded_cups": excluded, "max_owned": owned, "marks": summary})
	return rows


## Event counts and estimated minutes per pace band to each milestone.
## A milestone that was not reached records -1.
func _career_marks(walk: Dictionary, durations: Dictionary, factors: Dictionary) -> Dictionary:
	var events: Array = walk["events"]
	var cumulative := {}
	for band: String in Model.PACE_ORDER:
		var total := 0.0
		var series: Array[float] = [0.0]
		for event: Dictionary in events:
			total += Model.event_minutes(durations[event["course"]]["source"], 3, float(factors[band]))
			series.append(total)
		cumulative[band] = series
	var marks := {}
	var points := {}
	var first_cup := -1
	for cup: Dictionary in walk["cups"]:
		if first_cup < 0:
			first_cup = int(cup["after_event"])
	points["first_cup"] = first_cup
	var first_upgrade := -1
	var full_current := -1
	var purchasable := int(Model.purchasable_levels_per_car()["levels"])
	for event: Dictionary in events:
		if first_upgrade < 0 and int(event["bought"]) > 0:
			first_upgrade = int(event["index"])
		if full_current < 0 and int(event["favourite_levels"]) >= purchasable:
			full_current = int(event["index"])
	points["first_upgrade"] = first_upgrade
	points["favourite_current_full"] = full_current
	for car_id: String in Schema.CAR_IDS:
		if Schema.STARTER_CAR_IDS.has(car_id):
			continue
		points["unlock:" + car_id] = int(walk["unlocks"].get(car_id, -1))
	points["full_collection"] = int(walk["event_count"]) if bool(walk["complete"]) else -1
	for key: String in points:
		var at := int(points[key])
		marks[key + ":events"] = at
		for band: String in Model.PACE_ORDER:
			marks[key + ":minutes:" + band] = (cumulative[band] as Array)[at] if at >= 0 else -1.0
	return marks


static func _is_deterministic(weights: Array) -> bool:
	var nonzero := 0
	for weight: Variant in weights:
		if int(weight) > 0:
			nonzero += 1
	return nonzero == 1


## Median, 10th/90th percentile, min and max over reached samples, plus the
## count of runs that never reached the milestone.
static func _stats(values: Array) -> Dictionary:
	var reached: Array = []
	var missing := 0
	for value: Variant in values:
		if float(value) < 0.0:
			missing += 1
		else:
			reached.append(value)
	reached.sort()
	if reached.is_empty():
		return {"n": values.size(), "missing": missing}
	return {"n": values.size(), "missing": missing, "min": reached[0], "max": reached[-1],
		"p10": reached[int(floor(0.1 * (reached.size() - 1)))],
		"median": reached[int(floor(0.5 * (reached.size() - 1)))],
		"p90": reached[int(ceil(0.9 * (reached.size() - 1)))]}


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
