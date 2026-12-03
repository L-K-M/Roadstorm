extends SceneTree
## Headless checks for src/progression/cup_catalog.gd and cup_standings.gd.
##
## Hard-coded GAME_DESIGN cases (catalog, availability, unlock-graph walks,
## awards, Career AI presets, roster families, points, tie-breaks, shared
## places and Thunderbrick) run first. Then every refusal case and seeded
## standings case from the Python oracle (--cases=PATH) is replayed. Prints
## CUP_RULES_LAB_SUMMARY and CHECKS_TOTAL/CHECKS_FAILED, writes --result=PATH
## and exits 0 only when every check passes.

const Catalog := preload("res://src/progression/cup_catalog.gd")
const Standings := preload("res://src/progression/cup_standings.gd")
const Cars := preload("res://src/data/car_catalog.gd")

const HUMAN := "human.p1"
const RIVAL := "ai.rival"
const C1 := "ai.c1"
const C2 := "ai.c2"
const C3 := "ai.c3"
const C4 := "ai.c4"
const C5 := "ai.c5"
const C6 := "ai.c6"
const STARTERS: Array[String] = ["car.sparrow", "car.balanced_starter", "car.slidewinder"]

var _checks := 0
var _failures: Array[String] = []
var _catalog: Dictionary = {}


func _initialize() -> void:
	var cases_path := ""
	var result_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cases="):
			cases_path = arg.trim_prefix("--cases=")
		elif arg.begins_with("--result="):
			result_path = arg.trim_prefix("--result=")
	if cases_path.is_empty() or result_path.is_empty():
		printerr("cup-rules-lab: --cases and --result are required")
		quit(2)
		return
	var loaded := Catalog.load_default()
	_check(loaded["ok"], "committed catalog loads: %s %s" % [loaded["code"], loaded["error"]])
	var counts := {"catalog_refusals": 0, "standings_oracle": 0}
	if loaded["ok"]:
		_catalog = loaded["catalog"]
		_committed_catalog()
		_availability()
		_graph_walks()
		_award_idempotency()
		_award_refusals()
		_ai_presets_and_rosters()
		_points_and_tie_breaks()
		_shared_places()
		_event_refusals()
		_thunderbrick_and_career()
		counts = _oracle_cases(cases_path)
	var summary := {
		"schema": "roadstorm.cup_rules_lab.v1",
		"standings_revision": Standings.RULES_REVISION,
		"pass": _failures.is_empty(),
		"checks": _checks,
		"failed": _failures.size(),
		"catalog_refusal_cases": counts["catalog_refusals"],
		"standings_oracle_cases": counts["standings_oracle"],
		"failures": _failures.slice(0, 40),
	}
	var out := FileAccess.open(result_path, FileAccess.WRITE)
	if out == null:
		printerr("cup-rules-lab: cannot write result " + result_path)
		quit(2)
		return
	out.store_string(JSON.stringify(summary, "\t") + "\n")
	out.close()
	print("CUP_RULES_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)
		printerr("FAIL: " + label)


func _ev(finish_order: Array, dnf: Array = []) -> Dictionary:
	return {"finish_order": finish_order, "dnf": dnf}


func _row(rows: Array, participant: String) -> Dictionary:
	for row: Dictionary in rows:
		if row["participant_id"] == participant:
			return row
	return {}


func _places(rows: Array) -> Dictionary:
	var result := {}
	for row: Dictionary in rows:
		result[row["participant_id"]] = row["cup_place"]
	return result


func _committed_catalog() -> void:
	_check(Catalog.cup_ids(_catalog) == ["cup.coastal", "cup.highlands", "cup.skyline", "cup.storm_tour"],
		"cup order is Coastal, Highlands, Skyline, Storm Tour")
	_check(_catalog["starter_car_ids"] == STARTERS, "starters are Sparrow, Comet and Slidewinder")
	var schedules := {
		"cup.coastal": ["course.riviera_run", "course.emerald_rally"],
		"cup.highlands": ["course.alpine_switchback", "course.canyon_voltage"],
		"cup.skyline": ["course.metro_sunset", "course.stormpeak_finale"],
		"cup.storm_tour": ["course.riviera_run", "course.emerald_rally", "course.alpine_switchback",
			"course.canyon_voltage", "course.metro_sunset", "course.stormpeak_finale"],
	}
	var awards := {
		"cup.coastal": {"completion": "car.trailbox", "podium": "car.longshot"},
		"cup.highlands": {"completion": "car.meridian", "podium": "car.rook"},
		"cup.skyline": {"completion": "car.sandhammer", "podium": "car.prism"},
		"cup.storm_tour": {"completion": "car.vortex", "podium": "car.arrowhead",
			"victory": "car.thunderbrick"},
	}
	var awarded := {}
	for cup_id: String in schedules:
		var cup := Catalog.cup_by_id(_catalog, cup_id)
		_check(cup["course_ids"] == schedules[cup_id], cup_id + " schedule matches GAME_DESIGN")
		_check(cup["laps"] == 3, cup_id + " events use three laps")
		_check(cup["awards"] == awards[cup_id], cup_id + " awards match GAME_DESIGN")
		for car_id: String in (cup["awards"] as Dictionary).values():
			awarded[car_id] = int(awarded.get(car_id, 0)) + 1
	_check(awarded.size() == 9, "nine distinct reward cars")
	for car_id: String in awarded:
		_check(awarded[car_id] == 1 and not STARTERS.has(car_id), car_id + " is awarded exactly once and is not a starter")
	_check(Catalog.cup_by_id(_catalog, "cup.unknown").is_empty(), "unknown cup lookup is empty")
	var detached := Catalog.cup_by_id(_catalog, "cup.coastal")
	(detached["course_ids"] as Array).clear()
	detached["awards"]["podium"] = "car.vortex"
	_check(Catalog.cup_by_id(_catalog, "cup.coastal")["course_ids"].size() == 2
		and Catalog.cup_by_id(_catalog, "cup.coastal")["awards"]["podium"] == "car.longshot",
		"cup lookups return deep copies; the shared catalog is unchanged")
	var again := Catalog.load_default()
	_check(again["catalog"] == _catalog, "loading is deterministic")


func _availability() -> void:
	_check(Catalog.career_available_cup_ids(_catalog, []) == ["cup.coastal"], "only Coastal is open initially")
	_check(Catalog.career_available_cup_ids(_catalog, ["cup.coastal"]) == ["cup.coastal", "cup.highlands"],
		"Coastal completion opens Highlands and keeps Coastal for retry")
	_check(Catalog.career_available_cup_ids(_catalog, ["cup.coastal", "cup.highlands"])
		== ["cup.coastal", "cup.highlands", "cup.skyline"], "Highlands completion opens Skyline")
	_check(Catalog.career_available_cup_ids(_catalog, ["cup.coastal", "cup.highlands", "cup.skyline"])
		== Catalog.cup_ids(_catalog), "all three regional cups open Storm Tour")
	_check(not Catalog.career_available_cup_ids(_catalog, ["cup.coastal", "cup.skyline"]).has("cup.storm_tour"),
		"Storm Tour needs every regional cup")
	_check(Catalog.career_available_cup_ids(_catalog, ["cup.bogus"]) == ["cup.coastal"],
		"unknown completed IDs satisfy nothing")
	_check(Catalog.local_cup_available_cup_ids(_catalog) == Catalog.cup_ids(_catalog),
		"every Local Cup schedule is available immediately")


func _graph_walks() -> void:
	var all_cars: Array = Cars.CURRENT_IDS.duplicate()
	var victory := Catalog.walk_career(_catalog, {}, 1)
	_check(victory["ok"] and victory["completed_cup_ids"] == Catalog.cup_ids(_catalog),
		"victory walk completes all four cups")
	_check(victory["unlocked"] == all_cars, "victory walk reaches all twelve cars")
	_check(victory["credits_balance"] == 0, "the walk starts and ends with zero credits")
	var eighth := Catalog.walk_career(_catalog, {}, 8)
	_check(eighth["ok"] and eighth["completed_cup_ids"] == Catalog.cup_ids(_catalog),
		"eighth-place results still complete every cup")
	_check(eighth["unlocked"] == ["car.sparrow", "car.balanced_starter", "car.slidewinder", "car.trailbox",
		"car.meridian", "car.sandhammer", "car.vortex"], "eighth-place walk unlocks the four completion cars")
	var recovered: Array = eighth["unlocked"]
	for cup_id in Catalog.cup_ids(_catalog):
		recovered = Catalog.apply_cup_awards(_catalog, cup_id, 1, recovered)["unlocked"]
	_check(recovered == all_cars, "retrying after poor results reaches all twelve cars")
	var podium := Catalog.walk_career(_catalog, {}, 3)
	_check(podium["unlocked"].size() == 11 and not podium["unlocked"].has("car.thunderbrick"),
		"podium everywhere unlocks eleven cars without Thunderbrick")
	var second_in_tour := Catalog.walk_career(_catalog, {"cup.storm_tour": 2}, 1)
	_check(second_in_tour["unlocked"].has("car.arrowhead") and not second_in_tour["unlocked"].has("car.thunderbrick"),
		"Storm Tour second place awards Arrowhead but not Thunderbrick")
	var tiers := {1: ["completion", "podium", "victory"], 2: ["completion", "podium"],
		3: ["completion", "podium"], 4: ["completion"], 8: ["completion"], 0: [], 9: []}
	for place: int in tiers:
		_check(Catalog.earned_award_tiers(place) == tiers[place], "award tiers at cup place %d" % place)


func _award_idempotency() -> void:
	var first := Catalog.apply_cup_awards(_catalog, "cup.coastal", 1, STARTERS)
	var second := Catalog.apply_cup_awards(_catalog, "cup.coastal", 1, first["unlocked"])
	_check(first["granted"] == ["car.trailbox", "car.longshot"], "first Coastal victory grants both cars together")
	_check(second["ok"] and second["granted"].is_empty() and second["unlocked"] == first["unlocked"],
		"re-applying the same award grants nothing (idempotent)")
	var completion := Catalog.apply_cup_awards(_catalog, "cup.coastal", 5, STARTERS)
	var podium := Catalog.apply_cup_awards(_catalog, "cup.coastal", 2, completion["unlocked"])
	_check(completion["granted"] == ["car.trailbox"], "fifth place grants only the completion car")
	_check(podium["granted"] == ["car.longshot"], "a later podium grants only the missing podium car")
	var worse := Catalog.apply_cup_awards(_catalog, "cup.coastal", 8, podium["unlocked"])
	_check(worse["granted"].is_empty() and worse["unlocked"] == podium["unlocked"],
		"a worse later result never removes or re-grants cars")
	var tour_owned: Array = Catalog.walk_career(_catalog, {"cup.storm_tour": 8}, 1)["unlocked"]
	var tour := Catalog.apply_cup_awards(_catalog, "cup.storm_tour", 1, tour_owned)
	_check(tour["granted"] == ["car.arrowhead", "car.thunderbrick"],
		"a later Storm Tour victory grants podium and victory cars together")
	var unordered := Catalog.apply_cup_awards(_catalog, "cup.highlands", 1,
		["car.slidewinder", "car.sparrow", "car.balanced_starter"])
	_check(unordered["unlocked"] == ["car.sparrow", "car.balanced_starter", "car.slidewinder",
		"car.meridian", "car.rook"], "collections are returned in car-catalog order")


func _award_refusals() -> void:
	var cases := [
		["cup.unknown", 1, STARTERS, "unknown-cup"],
		["cup.coastal", 0, STARTERS, "invalid-cup-place"],
		["cup.coastal", 9, STARTERS, "invalid-cup-place"],
		["cup.coastal", 1, STARTERS + ["car.aerion_gt"], "unlocked-unknown-car"],
		["cup.coastal", 1, STARTERS + [7], "unlocked-unknown-car"],
		["cup.coastal", 1, STARTERS + ["car.sparrow"], "unlocked-duplicate-car"],
		["cup.coastal", 1, ["car.sparrow", "car.slidewinder"], "unlocked-missing-starter"],
	]
	for item: Array in cases:
		var result := Catalog.apply_cup_awards(_catalog, item[0], item[1], item[2])
		_check(not result["ok"] and result["code"] == item[3] and result["granted"].is_empty(),
			"award refusal %s" % item[3])


func _ai_presets_and_rosters() -> void:
	var presets := {
		"cup.coastal": {"engine": 0, "tires": 0, "chassis": 0},
		"cup.highlands": {"engine": 1, "tires": 0, "chassis": 0},
		"cup.skyline": {"engine": 1, "tires": 1, "chassis": 1},
		"cup.storm_tour": {"engine": 2, "tires": 1, "chassis": 1},
	}
	for cup_id: String in presets:
		_check(Catalog.career_ai_upgrades(_catalog, cup_id) == presets[cup_id], cup_id + " Career AI preset")
	var copy := Catalog.career_ai_upgrades(_catalog, "cup.coastal")
	copy["engine"] = 2
	_check(Catalog.career_ai_upgrades(_catalog, "cup.coastal")["engine"] == 0, "preset lookups return copies")
	_check(Catalog.career_ai_upgrades(_catalog, "cup.unknown").is_empty(), "unknown cup has no preset")
	var mixed_solo := Catalog.roster_families(1, Catalog.AiFamilyPreference.MIXED)
	_check(mixed_solo["ok"] and mixed_solo["ai"] == 7 and mixed_solo["classic"] == 5 and mixed_solo["roadstormer"] == 2,
		"solo cup: five Classic Racers and two Roadstormers")
	var mixed_four := Catalog.roster_families(4, Catalog.AiFamilyPreference.MIXED)
	_check(mixed_four["ai"] == 4 and mixed_four["classic"] == 2 and mixed_four["roadstormer"] == 2,
		"four humans: two of each AI family")
	var classic := Catalog.roster_families(1, Catalog.AiFamilyPreference.CLASSIC_ONLY)
	_check(classic["ai"] == 7 and classic["classic"] == 7 and classic["roadstormer"] == 0,
		"Classic Only fills every AI slot with Classic Racers")
	_check(Catalog.roster_families(0, Catalog.AiFamilyPreference.MIXED)["code"] == "invalid-human-count",
		"zero humans refused")
	_check(Catalog.roster_families(5, Catalog.AiFamilyPreference.MIXED)["code"] == "invalid-human-count",
		"five humans refused")
	_check(Catalog.roster_families(1, 7)["code"] == "invalid-preference", "unknown family preference refused")


func _points_and_tie_breaks() -> void:
	var roster := ["p1", "p2", "p3", "p4", "p5", "p6", "p7", "p8"]
	var single := Standings.compute(roster, [_ev(roster.duplicate())])
	var points: Array = []
	for participant: String in roster:
		points.append(_row(single["rows"], participant)["points"])
	_check(points == [10, 8, 6, 5, 4, 3, 2, 1], "cup points are 10/8/6/5/4/3/2/1")
	_check(Standings.points_for_place(Standings.DNF_SENTINEL_PLACE) == 0, "DNF earns zero points")
	# Wins break a points tie before the final event; then the final event.
	var s2 := ["A", "B", "c", "d", "e", "f", "g", "h"]
	var s2_events := [_ev(["A", "B", "c", "d", "e", "f", "g", "h"]), _ev(["c", "d", "e", "B", "f", "A", "g", "h"])]
	var wins := Standings.compute(s2, s2_events)
	_check(_places(wins["rows"]) == {"c": 1, "A": 2, "d": 3, "B": 4, "e": 5, "f": 6, "g": 7, "h": 8},
		"tie on 13 points: wins first (A), then final event (d before B)")
	var reversed_roster := s2.duplicate()
	reversed_roster.reverse()
	_check(Standings.compute(reversed_roster, s2_events)["rows"] == wins["rows"],
		"roster order never changes standings or display order")
	# Final event tied (both DNF): earlier events from latest to earliest.
	var s3 := ["X", "Y", "a", "b", "c", "d", "e", "f"]
	var latest := Standings.compute(s3, [_ev(["a", "X", "b", "c", "Y", "d", "e", "f"]),
		_ev(["b", "Y", "a", "c", "X", "d", "e", "f"]), _ev(["a", "b", "c", "d", "e", "f"], ["X", "Y"])])
	_check(_row(latest["rows"], "Y")["cup_place"] == 4 and _row(latest["rows"], "X")["cup_place"] == 5,
		"latest earlier event decides before the first event")
	_check(_row(latest["rows"], "X")["event_places"] == [2, 5, 9], "DNF is recorded as sentinel place 9")
	# DNF is worse than every valid finish.
	var s4 := ["P", "Q", "a", "b", "c", "d", "e", "f"]
	var dnf := Standings.compute(s4, [_ev(["a", "b", "c", "d", "e", "f", "P"], ["Q"]),
		_ev(["a", "b", "c", "d", "e", "f", "Q"], ["P"])])
	_check(_row(dnf["rows"], "Q")["cup_place"] == 7 and _row(dnf["rows"], "P")["cup_place"] == 8,
		"final-event DNF ranks behind the last valid finisher")


func _shared_places() -> void:
	var roster := ["a", "b", "c", "d", "e", "f", "ai.h", "ai.g"]
	var shared := Standings.compute(roster, [_ev(["a", "b", "c", "d", "e", "f"], ["ai.g", "ai.h"]),
		_ev(["f", "e", "d", "c", "b", "a"], ["ai.h", "ai.g"])])
	var order: Array = []
	for row: Dictionary in shared["rows"]:
		order.append([row["participant_id"], row["cup_place"], row["shared"]])
	_check(order == [["f", 1, false], ["a", 2, false], ["e", 3, false], ["b", 4, false], ["d", 5, false],
		["c", 6, false], ["ai.g", 7, true], ["ai.h", 7, true]],
		"identical results share place 7; participant ID orders the screen only")
	var podium := Standings.compute(roster, [_ev(["a", "b"], ["c", "d", "e", "f", "ai.h", "ai.g"])])
	var shared_third := true
	for participant in ["c", "d", "e", "f", "ai.g", "ai.h"]:
		var row := _row(podium["rows"], participant)
		shared_third = shared_third and row["cup_place"] == 3 and row["shared"] and row["podium"] and not row["victory"]
	_check(shared_third, "a shared third place meets the podium threshold")
	var nobody := Standings.compute(roster, [_ev([], roster.duplicate())])
	var all_first := true
	for row: Dictionary in nobody["rows"]:
		all_first = all_first and row["cup_place"] == 1 and row["shared"] and row["victory"]
	_check(all_first, "all-DNF event: everyone shares place 1")
	var none := Standings.compute(roster, [])
	_check(none["ok"] and none["rows"].size() == 8 and _row(none["rows"], "a")["cup_place"] == 1,
		"no completed events: everyone shares place 1")


func _event_refusals() -> void:
	var roster := ["a", "b", "c", "d", "e", "f", "g", "h"]
	var cases := [
		[["a", "b", "c", "d", "e", "f", "g"], [_ev(roster)], "invalid-roster"],
		[roster + ["i"], [_ev(roster)], "invalid-roster"],
		[["a", "a", "c", "d", "e", "f", "g", "h"], [], "invalid-roster"],
		[["a", "b", "c", "d", "e", "f", "g", 8], [], "invalid-roster"],
		[roster, [_ev(["a", "b", "c", "d", "e", "f", "g"])], "event-incomplete"],
		[roster, [_ev(roster, ["a"])], "event-duplicate-participant"],
		[roster, [_ev(["a", "a", "c", "d", "e", "f", "g", "h"])], "event-duplicate-participant"],
		[roster, [_ev(["a", "b", "c", "d", "e", "f", "g", "z"])], "event-unknown-participant"],
		[roster, [{"finish_order": roster, "dnf": [], "laps": 3}], "event-fields"],
		[roster, [{"finish_order": roster}], "event-fields"],
		[roster, [{"finish_order": "a", "dnf": []}], "event-fields"],
		[roster, ["not an event"], "event-fields"],
	]
	for item: Array in cases:
		var result := Standings.compute(item[0], item[1])
		_check(not result["ok"] and result["code"] == item[2] and result["rows"].is_empty()
			and not String(result["error"]).is_empty(), "standings refusal %s" % item[2])


func _tour_roster() -> Array:
	return [HUMAN, RIVAL, C1, C2, C3, C4, C5, C6]


func _thunderbrick_and_career() -> void:
	var roster := _tour_roster()
	var others := [C1, C2, C3, C4, C5, C6]
	var owned: Array = Catalog.walk_career(_catalog, {"cup.storm_tour": 8}, 8)["unlocked"]
	# The human wins the final race but loses the standings to the rival.
	var final_only: Array = []
	for _event in range(5):
		final_only.append(_ev([RIVAL, HUMAN] + others))
	final_only.append(_ev([HUMAN, RIVAL] + others))
	var lost := Standings.career_outcome(_catalog, "cup.storm_tour", roster, HUMAN, final_only)
	_check(lost["ok"] and lost["cup_place"] == 2 and lost["podium"] and not lost["victory"],
		"final-race win without standings victory is second place")
	var lost_awards := Catalog.apply_cup_awards(_catalog, "cup.storm_tour", lost["cup_place"], owned)
	_check(not lost_awards["unlocked"].has("car.thunderbrick") and lost_awards["granted"].has("car.arrowhead"),
		"winning only the final race does not award Thunderbrick")
	# The human wins the standings without winning the final race.
	var standings_win: Array = []
	for _event in range(5):
		standings_win.append(_ev([HUMAN, RIVAL] + others))
	standings_win.append(_ev([RIVAL, HUMAN] + others))
	var won := Standings.career_outcome(_catalog, "cup.storm_tour", roster, HUMAN, standings_win)
	_check(won["ok"] and won["cup_place"] == 1 and won["victory"] and won["award_tiers"].has("victory"),
		"standings victory without the final race win is first place")
	var won_awards := Catalog.apply_cup_awards(_catalog, "cup.storm_tour", won["cup_place"], owned)
	_check(won_awards["granted"] == ["car.arrowhead", "car.thunderbrick"],
		"Storm Tour standings victory awards Thunderbrick with the podium car")
	# Points tie resolved by wins in the human's favour.
	var tie_wins := [
		_ev([HUMAN, RIVAL, C1, C2, C3, C4, C5, C6]), _ev([C1, RIVAL, HUMAN, C2, C3, C4, C5, C6]),
		_ev([C2, RIVAL, HUMAN, C3, C4, C5, C6, C1]), _ev([C3, RIVAL, HUMAN, C4, C5, C6, C1, C2]),
		_ev([C4, RIVAL, HUMAN, C5, C6, C1, C2, C3]), _ev([C5, C6, HUMAN, C1, C2, C3, C4], [RIVAL]),
	]
	var by_wins := Standings.career_outcome(_catalog, "cup.storm_tour", roster, HUMAN, tie_wins)
	_check(by_wins["ok"] and by_wins["cup_place"] == 1 and _row(by_wins["rows"], RIVAL)["points"] == 40
		and _row(by_wins["rows"], HUMAN)["points"] == 40, "40-point tie won on race wins earns victory")
	# Points and wins tied; the rival's better final event takes the cup.
	var tie_final := [
		_ev([HUMAN, RIVAL, C1, C2, C3, C4, C5, C6]), _ev([RIVAL, HUMAN, C2, C3, C4, C5, C6, C1]),
		_ev([C1, HUMAN, RIVAL, C3, C4, C5, C6, C2]), _ev([C2, RIVAL, HUMAN, C4, C5, C6, C1, C3]),
		_ev([C3, HUMAN, RIVAL, C5, C6, C1, C2, C4]), _ev([C4, RIVAL, HUMAN, C6, C1, C2, C3, C5]),
	]
	var by_final := Standings.career_outcome(_catalog, "cup.storm_tour", roster, HUMAN, tie_final)
	_check(by_final["ok"] and by_final["cup_place"] == 2 and not by_final["victory"],
		"46-point, one-win tie lost on the final event is second place")
	# Solo Career completion rules.
	var incomplete := Standings.career_outcome(_catalog, "cup.storm_tour", roster, HUMAN, standings_win.slice(0, 5))
	_check(incomplete["code"] == "cup-incomplete", "five of six events is not a completed cup")
	var extra := Standings.career_outcome(_catalog, "cup.storm_tour", roster, HUMAN,
		standings_win + [_ev([HUMAN, RIVAL] + others)])
	_check(extra["code"] == "too-many-events", "seven events refused for a six-event cup")
	var human_dnf := standings_win.duplicate()
	human_dnf[2] = _ev([RIVAL] + others, [HUMAN])
	_check(Standings.career_outcome(_catalog, "cup.storm_tour", roster, HUMAN, human_dnf)["code"]
		== "human-dnf-event-pending", "a human DNF leaves the event pending")
	_check(Standings.career_outcome(_catalog, "cup.storm_tour", roster, "human.p9", standings_win)["code"]
		== "unknown-human", "unknown human refused")
	_check(Standings.career_outcome(_catalog, "cup.unknown", roster, HUMAN, standings_win)["code"]
		== "unknown-cup", "unknown cup refused")
	var ai_dnf := [_ev([C1, C2, C3, C4, C5, C6, HUMAN], [RIVAL]), _ev([C2, C1, C3, C4, C5, HUMAN, C6], [RIVAL])]
	var eighth := Standings.career_outcome(_catalog, "cup.coastal", roster, HUMAN, ai_dnf)
	_check(eighth["ok"] and eighth["award_tiers"] == ["completion"],
		"AI DNFs do not block completion; a low finish still completes the cup")
	var coastal := Catalog.apply_cup_awards(_catalog, "cup.coastal", eighth["cup_place"], STARTERS)
	_check(coastal["granted"] == ["car.trailbox"], "Coastal completion awards Trailbox")


func _oracle_cases(cases_path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(cases_path))
	if not parsed is Dictionary:
		_check(false, "oracle cases file is readable")
		return {"catalog_refusals": 0, "standings_oracle": 0}
	var catalog_cases: Array = parsed["catalog_cases"]
	for item: Dictionary in catalog_cases:
		var result := Catalog.load_catalog(item["text"])
		_check(not result["ok"] and result["code"] == item["code"] and not String(result["error"]).is_empty()
			and (result["catalog"] as Dictionary).is_empty(),
			"catalog refusal %s -> %s (got %s: %s)" % [item["name"], item["code"], result["code"], result["error"]])
	var standings_cases: Array = parsed["standings_cases"]
	var mismatches := 0
	for item: Dictionary in standings_cases:
		var result := Standings.compute(item["participants"], item["events"])
		if not result["ok"] or not _rows_match(result["rows"], item["rows"]):
			mismatches += 1
			if mismatches <= 5:
				printerr("oracle mismatch %s: %s" % [item["name"], str(result)])
	_check(standings_cases.size() >= 100, "standings oracle corpus is non-trivial")
	_check(mismatches == 0, "GDScript standings match the Python oracle (%d mismatches)" % mismatches)
	return {"catalog_refusals": catalog_cases.size(), "standings_oracle": standings_cases.size()}


func _rows_match(actual: Array, expected: Array) -> bool:
	if actual.size() != expected.size():
		return false
	for index in actual.size():
		var a: Dictionary = actual[index]
		var e: Dictionary = expected[index]
		for key in ["participant_id", "points", "wins", "cup_place", "shared", "podium", "victory"]:
			if a[key] != e[key]:
				return false
		var places: Array = []
		for place: Variant in e["event_places"]:
			places.append(int(place))
		if a["event_places"] != places:
			return false
	return true
