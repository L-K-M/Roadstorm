class_name CupStandings
extends RefCounted
## Pure cup points, tie-breaks and shared places from docs/GAME_DESIGN.md
## "Career and rewards".
##
## Points are 10/8/6/5/4/3/2/1 by race place; DNF earns zero. Tied points are
## resolved by individual race wins, then the final event's finish, then
## earlier event finishes from latest to earliest. For that comparison a DNF
## is worse than every valid finish and uses sentinel place 9; the race's DNF
## progress order never becomes a finish or earns points. Participants whose
## competitive results are all identical share a cup place (competition
## ranking, e.g. 1, 2, 2, 4); participant ID orders the screen only.
##
## An event result is `{"finish_order": [ids in race place order], "dnf": [ids]}`
## and must classify the cup's fixed eight participants exactly once. Race
## places are always distinct (RaceState breaks exact time ties by participant
## ID), so only DNFs can share a race result.

const RULES_REVISION := "roadstorm.cup_standings.v1"

const CupCatalogScript := preload("res://src/progression/cup_catalog.gd")

const POINTS_BY_PLACE: Array[int] = [10, 8, 6, 5, 4, 3, 2, 1]
const DNF_SENTINEL_PLACE := 9
const FIELD_SIZE := 8
const EVENT_KEYS: Array[String] = ["finish_order", "dnf"]


## Points for a race place; zero for DNF (sentinel place 9) or out of range.
static func points_for_place(place: int) -> int:
	if place < 1 or place > POINTS_BY_PLACE.size():
		return 0
	return POINTS_BY_PLACE[place - 1]


## Validate one event result against the cup roster. Returns
## `{ok, code, error, places}` where `places` maps participant ID to race place
## 1..8 or DNF_SENTINEL_PLACE.
static func validate_event(participant_ids: Array, event_result: Variant) -> Dictionary:
	if not event_result is Dictionary or not _has_exact_keys(event_result, EVENT_KEYS):
		return _event_fail("event-fields", "event result requires exactly %s" % str(EVENT_KEYS))
	var finish_order: Variant = event_result["finish_order"]
	var dnf: Variant = event_result["dnf"]
	if not finish_order is Array or not dnf is Array:
		return _event_fail("event-fields", "finish_order and dnf must be arrays")
	var places: Dictionary = {}
	var place := 0
	for participant: Variant in finish_order:
		place += 1
		var problem := _classify(participant_ids, places, participant)
		if not problem.is_empty():
			return _event_fail(problem, "finish_order[%d] %s" % [place - 1, str(participant)])
		places[participant] = place
	for participant: Variant in dnf:
		var problem := _classify(participant_ids, places, participant)
		if not problem.is_empty():
			return _event_fail(problem, "dnf entry %s" % str(participant))
		places[participant] = DNF_SENTINEL_PLACE
	if places.size() != participant_ids.size():
		return _event_fail("event-incomplete", "event classifies %d of %d participants"
			% [places.size(), participant_ids.size()])
	return {"ok": true, "code": "none", "error": "", "places": places}


## Standings after the given completed events, in schedule order. Works for a
## partial cup (the latest completed event acts as the final event so far).
## Returns `{ok, code, error, rows}`; each row is `{participant_id, points,
## wins, event_places, cup_place, shared, podium, victory}` and rows are
## ordered by cup place, then participant ID for display.
static func compute(participant_ids: Array, event_results: Array) -> Dictionary:
	var roster_problem := _validate_roster(participant_ids)
	if not roster_problem.is_empty():
		return _fail("invalid-roster", roster_problem)
	var per_event: Array[Dictionary] = []
	for index in event_results.size():
		var checked := validate_event(participant_ids, event_results[index])
		if not checked["ok"]:
			return _fail(checked["code"], "events[%d]: %s" % [index, checked["error"]])
		per_event.append(checked["places"])
	var records: Array[Dictionary] = []
	for participant: String in participant_ids:
		var event_places: Array[int] = []
		var points := 0
		var wins := 0
		for places in per_event:
			var place: int = places[participant]
			event_places.append(place)
			points += points_for_place(place)
			if place == 1:
				wins += 1
		records.append({"participant_id": participant, "points": points, "wins": wins,
			"event_places": event_places})
	var rows: Array[Dictionary] = []
	for index in records.size():
		var record := records[index]
		var better := 0
		var shared := false
		for other_index in records.size():
			if other_index == index:
				continue
			var order := compare(records[other_index], record)
			if order < 0:
				better += 1
			elif order == 0:
				shared = true
		var cup_place := better + 1
		var row := record.duplicate()
		row["cup_place"] = cup_place
		row["shared"] = shared
		row["podium"] = cup_place <= CupCatalogScript.PODIUM_MAX_PLACE
		row["victory"] = cup_place == CupCatalogScript.VICTORY_PLACE
		rows.append(row)
	rows.sort_custom(_display_before)
	return {"ok": true, "code": "none", "error": "", "rows": rows}


## Competitive order of two standings records: negative when `a` ranks ahead,
## positive when `b` does, zero when every competitive result is identical.
static func compare(a: Dictionary, b: Dictionary) -> int:
	if a["points"] != b["points"]:
		return -1 if a["points"] > b["points"] else 1
	if a["wins"] != b["wins"]:
		return -1 if a["wins"] > b["wins"] else 1
	var a_places: Array = a["event_places"]
	var b_places: Array = b["event_places"]
	for index in range(a_places.size() - 1, -1, -1):
		if a_places[index] != b_places[index]:
			return -1 if a_places[index] < b_places[index] else 1
	return 0


## Final solo Career result for the human after every scheduled event.
##
## Refuses an unknown cup or human, a malformed or incomplete schedule, and
## any event the human did not finish: in solo Career a human DNF or
## withdrawal leaves that event pending and its attempt must not be committed.
## Returns `{ok, code, error, cup_id, cup_place, podium, victory, award_tiers,
## rows}`; feed `cup_place` to CupCatalog.apply_cup_awards().
static func career_outcome(catalog: Dictionary, cup_id: String, participant_ids: Array,
		human_id: String, event_results: Array) -> Dictionary:
	var cup := CupCatalogScript.cup_by_id(catalog, cup_id)
	if cup.is_empty():
		return _fail("unknown-cup", "unknown cup " + cup_id)
	if not participant_ids.has(human_id):
		return _fail("unknown-human", "human %s is not in the cup roster" % human_id)
	var standings := compute(participant_ids, event_results)
	if not standings["ok"]:
		return standings
	var scheduled: int = (cup["course_ids"] as Array).size()
	if event_results.size() != scheduled:
		return _fail("cup-incomplete" if event_results.size() < scheduled else "too-many-events",
			"%d of %d scheduled events supplied" % [event_results.size(), scheduled])
	var human_row: Dictionary = {}
	for row: Dictionary in standings["rows"]:
		if row["participant_id"] == human_id:
			human_row = row
	var event_places: Array = human_row["event_places"]
	for index in event_places.size():
		if int(event_places[index]) == DNF_SENTINEL_PLACE:
			return _fail("human-dnf-event-pending",
				"events[%d]: the human did not finish; the event stays pending" % index)
	var cup_place: int = human_row["cup_place"]
	return {"ok": true, "code": "none", "error": "", "cup_id": cup_id,
		"cup_place": cup_place, "podium": human_row["podium"], "victory": human_row["victory"],
		"award_tiers": CupCatalogScript.earned_award_tiers(cup_place),
		"rows": standings["rows"]}


static func _display_before(a: Dictionary, b: Dictionary) -> bool:
	if a["cup_place"] != b["cup_place"]:
		return a["cup_place"] < b["cup_place"]
	return String(a["participant_id"]) < String(b["participant_id"])


static func _validate_roster(participant_ids: Array) -> String:
	if participant_ids.size() != FIELD_SIZE:
		return "a cup roster has exactly %d participants" % FIELD_SIZE
	var seen: Dictionary = {}
	for participant: Variant in participant_ids:
		if not participant is String or String(participant).is_empty():
			return "participant IDs must be nonempty strings"
		if seen.has(participant):
			return "duplicate participant " + String(participant)
		seen[participant] = true
	return ""


static func _classify(participant_ids: Array, places: Dictionary, participant: Variant) -> String:
	if not participant is String or not participant_ids.has(participant):
		return "event-unknown-participant"
	if places.has(participant):
		return "event-duplicate-participant"
	return ""


static func _has_exact_keys(record: Dictionary, keys: Array[String]) -> bool:
	if record.size() != keys.size():
		return false
	for key in keys:
		if not record.has(key):
			return false
	return true


static func _fail(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error, "rows": []}


static func _event_fail(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error, "places": {}}
