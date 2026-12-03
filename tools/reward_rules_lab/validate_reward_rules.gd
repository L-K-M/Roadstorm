extends SceneTree
## Headless checks for src/progression/reward_rules.gd.
##
## Hard-coded design examples run first, then every case of the Python
## oracle's enumerated grid (--cases=PATH). Prints REWARD_RULES_LAB_SUMMARY and
## CHECKS_TOTAL/CHECKS_FAILED, writes --result=PATH, and exits 0 only when
## every check passes.

const Rules := preload("res://src/progression/reward_rules.gd")

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	var cases_path := ""
	var result_path := ""
	var upgrade_level_one := -1
	var upgrade_full := -1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cases="):
			cases_path = arg.trim_prefix("--cases=")
		elif arg.begins_with("--result="):
			result_path = arg.trim_prefix("--result=")
		elif arg.begins_with("--upgrade-level-one="):
			upgrade_level_one = arg.trim_prefix("--upgrade-level-one=").to_int()
		elif arg.begins_with("--upgrade-full="):
			upgrade_full = arg.trim_prefix("--upgrade-full=").to_int()
	if cases_path.is_empty() or result_path.is_empty() or upgrade_level_one <= 0 or upgrade_full <= 0:
		printerr("reward-rules-lab: --cases, --result, --upgrade-level-one and --upgrade-full are required")
		quit(2)
		return
	_worked_examples()
	_zero_pay_rules()
	_refusals()
	_style_conversion()
	_rounding()
	_economy(upgrade_level_one, upgrade_full)
	var oracle_cases := _oracle_grid(cases_path)
	var summary := {
		"schema": "roadstorm.reward_rules_lab.v1",
		"rules_revision": Rules.RULES_REVISION,
		"pass": _failures.is_empty(),
		"checks": _checks,
		"failed": _failures.size(),
		"oracle_cases": oracle_cases,
		"failures": _failures.slice(0, 40),
	}
	var out := FileAccess.open(result_path, FileAccess.WRITE)
	if out == null:
		printerr("reward-rules-lab: cannot write result " + result_path)
		quit(2)
		return
	out.store_string(JSON.stringify(summary, "\t") + "\n")
	out.close()
	print("REWARD_RULES_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)
		printerr("FAIL: " + label)


func _paid(mode: int, place: int, laps: int, style_points: float) -> int:
	var result := Rules.race_credits(mode, Rules.Outcome.FINISHED, place, laps, style_points)
	if not result["ok"] or result["code"] != Rules.CODE_PAID:
		return -1
	return int(result["credits"])


func _worked_examples() -> void:
	# docs/GAME_DESIGN.md: eighth with 50 style credits (500 style points).
	_check(_paid(Rules.Mode.QUICK_RACE_SOLO, 8, 3, 500.0) == 850, "8th + 50 style, 3 laps pays 850")
	_check(_paid(Rules.Mode.QUICK_RACE_SOLO, 8, 1, 500.0) == 283, "8th + 50 style, 1 lap pays 283")
	_check(_paid(Rules.Mode.QUICK_RACE_SOLO, 8, 5, 500.0) == 1417, "8th + 50 style, 5 laps pays 1417")
	_check(_paid(Rules.Mode.CAREER_SOLO, 8, 3, 500.0) == 850, "career 8th + 50 style pays 850")
	_check(_paid(Rules.Mode.CAREER_SOLO, 1, 3, 1000.0) == 1300, "1st + 100 style pays 1300")
	_check(_paid(Rules.Mode.QUICK_RACE_SOLO, 1, 3, 1000.0) == 1300, "quick race 1st + 100 style pays 1300")
	_check(_paid(Rules.Mode.CAREER_SOLO, 1, 3, 99999.0) == 1300, "style above the cap still pays 1300")
	var expected_by_place := [1250, 1150, 1050, 950, 850, 850, 850, 850]
	for place in range(1, 9):
		_check(_paid(Rules.Mode.CAREER_SOLO, place, 3, 500.0) == expected_by_place[place - 1],
			"career place %d + 50 style pays %d" % [place, expected_by_place[place - 1]])
	var breakdown: Dictionary = Rules.race_credits(Rules.Mode.QUICK_RACE_SOLO,
		Rules.Outcome.FINISHED, 8, 5, 500.0)["breakdown"]
	_check(breakdown == {"base": 800, "place_bonus": 0, "style_credits": 50, "unscaled": 850, "laps": 5},
		"breakdown sums once before scaling")
	var first := Rules.race_credits(Rules.Mode.QUICK_RACE_SOLO, Rules.Outcome.FINISHED, 2, 5, 730.0)
	var second := Rules.race_credits(Rules.Mode.QUICK_RACE_SOLO, Rules.Outcome.FINISHED, 2, 5, 730.0)
	_check(first == second, "repeated completed events pay the same amount (pure and deterministic)")


func _zero_pay_rules() -> void:
	for mode in [Rules.Mode.QUICK_RACE_SOLO, Rules.Mode.CAREER_SOLO]:
		for outcome in [Rules.Outcome.DNF, Rules.Outcome.ABANDONED, Rules.Outcome.WITHDRAWN]:
			var result := Rules.race_credits(mode, outcome, 1, 3, 1000.0)
			_check(result["ok"] and result["code"] == Rules.CODE_NOT_FINISHED and result["credits"] == 0,
				"%s %s pays 0" % [Rules.Mode.keys()[mode], Rules.Outcome.keys()[outcome]])
	for mode in [Rules.Mode.QUICK_RACE_MULTIPLAYER, Rules.Mode.LOCAL_CUP, Rules.Mode.PRACTICE,
			Rules.Mode.TIME_ATTACK, Rules.Mode.ARCADE_RUSH]:
		var result := Rules.race_credits(mode, Rules.Outcome.FINISHED, 1, 3, 1000.0)
		_check(result["ok"] and result["code"] == Rules.CODE_NON_REWARD_MODE and result["credits"] == 0,
			"%s pays 0" % Rules.Mode.keys()[mode])
		_check(not Rules.is_reward_mode(mode), "%s is not a reward mode" % Rules.Mode.keys()[mode])
	_check(Rules.is_reward_mode(Rules.Mode.QUICK_RACE_SOLO) and Rules.is_reward_mode(Rules.Mode.CAREER_SOLO),
		"solo Quick Race and solo Career are reward modes")


func _refusals() -> void:
	var refused := [
		[99, Rules.Outcome.FINISHED, 1, 3, 0.0, "invalid-mode"],
		[-1, Rules.Outcome.FINISHED, 1, 3, 0.0, "invalid-mode"],
		[Rules.Mode.CAREER_SOLO, 7, 1, 3, 0.0, "invalid-outcome"],
		[Rules.Mode.QUICK_RACE_SOLO, Rules.Outcome.FINISHED, 1, 2, 0.0, "invalid-laps"],
		[Rules.Mode.QUICK_RACE_SOLO, Rules.Outcome.FINISHED, 1, 0, 0.0, "invalid-laps"],
		[Rules.Mode.CAREER_SOLO, Rules.Outcome.FINISHED, 1, 1, 0.0, "invalid-laps"],
		[Rules.Mode.CAREER_SOLO, Rules.Outcome.FINISHED, 1, 5, 0.0, "invalid-laps"],
		[Rules.Mode.CAREER_SOLO, Rules.Outcome.FINISHED, 0, 3, 0.0, "invalid-place"],
		[Rules.Mode.CAREER_SOLO, Rules.Outcome.FINISHED, 9, 3, 0.0, "invalid-place"],
		[Rules.Mode.CAREER_SOLO, Rules.Outcome.FINISHED, 1, 3, -0.001, "invalid-style-points"],
		[Rules.Mode.CAREER_SOLO, Rules.Outcome.FINISHED, 1, 3, NAN, "invalid-style-points"],
		[Rules.Mode.CAREER_SOLO, Rules.Outcome.FINISHED, 1, 3, INF, "invalid-style-points"],
	]
	for item: Array in refused:
		var result := Rules.race_credits(item[0], item[1], item[2], item[3], item[4])
		_check(not result["ok"] and result["code"] == item[5] and result["credits"] == 0
			and not String(result["error"]).is_empty(), "refuses %s" % str(item))


func _style_conversion() -> void:
	var samples := [[0.0, 0], [9.999, 0], [10.0, 1], [499.99, 49], [500.0, 50], [999.0, 99],
		[1000.0, 100], [1.0e12, 100], [1.0e300, 100], [-0.001, -1], [NAN, -1], [INF, -1], [-INF, -1]]
	for sample: Array in samples:
		_check(Rules.style_credits_for_points(sample[0]) == sample[1],
			"style points %s -> %d credits" % [str(sample[0]), sample[1]])


func _rounding() -> void:
	var samples := [[0, 3, 0], [1, 3, 0], [2, 3, 1], [3, 3, 1], [1, 2, 1], [3, 2, 2], [5, 2, 3],
		[4250, 3, 1417], [850, 3, 283], [2550, 3, 850]]
	for sample: Array in samples:
		_check(Rules.round_half_up_ratio(sample[0], sample[1]) == sample[2],
			"round_half_up(%d/%d) == %d" % sample)


func _economy(upgrade_level_one: int, upgrade_full: int) -> void:
	var expectation := Rules.uniform_place_expectation(Rules.Mode.CAREER_SOLO, 3, 50)
	_check(expectation["ok"] and expectation["total"] == 7800 and expectation["finishes"] == 8,
		"uniform places 1..8 with 50 style total 7800 over 8 finishes")
	_check(is_equal_approx(float(expectation["mean"]), 975.0), "expected payout is 975 per finish")
	var quick := Rules.uniform_place_expectation(Rules.Mode.QUICK_RACE_SOLO, 3, 50)
	_check(quick["ok"] and is_equal_approx(float(quick["mean"]), 975.0),
		"three-lap Quick Race expectation is also 975")
	_check(not Rules.uniform_place_expectation(Rules.Mode.CAREER_SOLO, 3, 101)["ok"],
		"expectation refuses style above the cap")
	var ratio := float(upgrade_full) / 975.0
	_check(snappedf(ratio, 0.01) == 7.38, "full upgrade / 975 is about 7.38 finishes")
	_check(Rules.finishes_to_afford(upgrade_full, 975) == 8, "about eight ordinary finishes buy all upgrades")
	_check(Rules.finishes_to_afford(upgrade_full, Rules.BASE_CREDITS) == 9, "base-only takes nine finishes")
	_check(Rules.finishes_to_afford(upgrade_full, _paid(Rules.Mode.CAREER_SOLO, 1, 3, 1000.0)) == 6,
		"maximum 1300 takes six finishes")
	_check(_paid(Rules.Mode.CAREER_SOLO, 8, 3, 0.0) >= upgrade_level_one,
		"the lowest standard three-lap finish buys the first upgrade")
	_check(Rules.finishes_to_afford(upgrade_full, 0) == -1, "a zero payout cannot afford anything")


func _oracle_grid(cases_path: String) -> int:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(cases_path))
	if not parsed is Dictionary or not parsed.get("cases") is Array:
		_check(false, "oracle cases file is readable")
		return 0
	var cases: Array = parsed["cases"]
	_check(cases.size() > 1000, "oracle grid is non-trivial")
	var mismatches := 0
	for item: Dictionary in cases:
		var points := _decode_points(String(item["style_points"]))
		var result := Rules.race_credits(int(item["mode"]), int(item["outcome"]), int(item["place"]),
			int(item["laps"]), points)
		if result["ok"] != item["ok"] or result["code"] != item["code"] or int(result["credits"]) != int(item["credits"]):
			mismatches += 1
			if mismatches <= 10:
				printerr("oracle mismatch %s -> %s" % [str(item), str(result)])
	_check(mismatches == 0, "GDScript matches the Python oracle on every grid case (%d mismatches)" % mismatches)
	return cases.size()


func _decode_points(text: String) -> float:
	if text == "nan":
		return NAN
	if text == "inf":
		return INF
	return text.to_float()
