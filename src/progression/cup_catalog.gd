class_name CupCatalog
extends RefCounted
## Strict cup catalog, solo Career unlock graph and car awards from
## docs/GAME_DESIGN.md "Career and rewards" and "Cars and garage".
##
## Content (content/progression/cups.json) holds each cup's identity,
## schedule, laps, solo Career prerequisites, car awards and the fixed Career
## AI upgrade preset. Rule constants (podium/victory thresholds, field size,
## default Roadstormer count) are design contract values in this script.
##
## All functions are static and pure: nothing here reads or writes a profile.
## Award application returns the new unlocked collection; the progression
## service owns persisting it in the same transaction as credits and cup
## progress. Credits never appear in this graph: there is no entry fee, price
## or purchase field, and the closed schema refuses one.

const SCHEMA := "roadstorm.cup_catalog.v1"
const DEFAULT_PATH := "res://content/progression/cups.json"

const CarCatalogScript := preload("res://src/data/car_catalog.gd")
const CourseCatalogScript := preload("res://src/course/course_catalog.gd")
const RewardRulesScript := preload("res://src/progression/reward_rules.gd")

const ROOT_KEYS: Array[String] = ["schema", "revision", "status", "starter_car_ids", "cups"]
const CUP_KEYS: Array[String] = [
	"cup_id", "display_name", "course_ids", "laps", "career_requires", "awards",
	"career_ai_upgrades",
]
const STATUSES: Array[String] = ["provisional", "release_ready"]

const AWARD_COMPLETION := "completion"
const AWARD_PODIUM := "podium"
const AWARD_VICTORY := "victory"
## Ordered thresholds. Each later tier implies the earlier ones.
const AWARD_TIERS: Array[String] = [AWARD_COMPLETION, AWARD_PODIUM, AWARD_VICTORY]

const UPGRADE_CATEGORIES: Array[String] = ["engine", "tires", "chassis"]
const UPGRADE_LEVEL_MAX := 2

## Podium means final cup place <= 3; victory means final cup place 1. Both use
## the shared cup place from CupStandings where relevant.
const PODIUM_MAX_PLACE := 3
const VICTORY_PLACE := 1

const FIELD_SIZE := 8
const MAX_HUMANS := 4
const DEFAULT_ROADSTORMERS := 2

## Whether a cup roster includes the default two Roadstormers or is the
## explicitly selected Classic Only field.
enum AiFamilyPreference { MIXED, CLASSIC_ONLY }


## Parse and validate a catalog document. Returns `{ok, code, error, catalog}`.
## The catalog is a normalized deep copy with integer fields as `int`. Any
## defect refuses the whole document; nothing is repaired or defaulted.
static func load_catalog(text: String) -> Dictionary:
	var parser := CarCatalogScript.StrictJson.new(text)
	var parsed: Variant = parser.parse()
	if not parser.failure.is_empty():
		return _fail("invalid-json", parser.failure)
	if not parsed is Dictionary:
		return _fail("catalog-type", "catalog must be an object")
	return _validate_root(parsed)


static func load_default() -> Dictionary:
	if not FileAccess.file_exists(DEFAULT_PATH):
		return _fail("catalog-missing", "missing " + DEFAULT_PATH)
	return load_catalog(FileAccess.get_file_as_string(DEFAULT_PATH))


static func cup_ids(catalog: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	for cup: Dictionary in catalog["cups"]:
		ids.append(cup["cup_id"])
	return ids


## A deep copy of the validated cup record, or an empty Dictionary when
## absent. Copies keep a caller from mutating the shared catalog.
static func cup_by_id(catalog: Dictionary, cup_id: String) -> Dictionary:
	return _find_cup(catalog, cup_id).duplicate(true)


## Solo Career cups whose prerequisites are all in `completed_cup_ids`, in
## catalog order. Completed cups stay available: retry is free. Unknown IDs in
## the input satisfy nothing; validating stored progression is the profile
## loader's job.
static func career_available_cup_ids(catalog: Dictionary, completed_cup_ids: Array) -> Array[String]:
	var available: Array[String] = []
	for cup: Dictionary in catalog["cups"]:
		var open := true
		for required: String in cup["career_requires"]:
			if not completed_cup_ids.has(required):
				open = false
				break
		if open:
			available.append(cup["cup_id"])
	return available


## Local Cup ignores Career gates: every schedule is available immediately.
static func local_cup_available_cup_ids(catalog: Dictionary) -> Array[String]:
	return cup_ids(catalog)


## Award tiers earned by a completed solo Career cup at the given final
## (possibly shared) cup place. Thresholds are awarded together.
static func earned_award_tiers(cup_place: int) -> Array[String]:
	var tiers: Array[String] = []
	if cup_place < 1 or cup_place > FIELD_SIZE:
		return tiers
	tiers.append(AWARD_COMPLETION)
	if cup_place <= PODIUM_MAX_PLACE:
		tiers.append(AWARD_PODIUM)
	if cup_place == VICTORY_PLACE:
		tiers.append(AWARD_VICTORY)
	return tiers


## Apply a completed solo Career cup's car awards to a profile collection.
##
## Call only for a completed cup; CupStandings.career_outcome() refuses an
## incomplete one. `unlocked_car_ids` is the profile's whole collection,
## starters included. Returns `{ok, code, error, granted, unlocked}` where
## `granted` lists only cars not already owned and `unlocked` is the new
## collection in car-catalog order. Applying the same result again grants
## nothing and returns the same collection, so awards are idempotent per
## profile. A malformed collection is refused rather than repaired.
static func apply_cup_awards(catalog: Dictionary, cup_id: String, cup_place: int,
		unlocked_car_ids: Array) -> Dictionary:
	var cup := _find_cup(catalog, cup_id)
	if cup.is_empty():
		return _award_fail("unknown-cup", "unknown cup " + cup_id)
	if cup_place < 1 or cup_place > FIELD_SIZE:
		return _award_fail("invalid-cup-place", "cup place %d outside 1..%d" % [cup_place, FIELD_SIZE])
	var owned: Dictionary = {}
	for car_id: Variant in unlocked_car_ids:
		if not car_id is String or not CarCatalogScript.CURRENT_IDS.has(car_id):
			return _award_fail("unlocked-unknown-car", "unknown car in collection: %s" % str(car_id))
		if owned.has(car_id):
			return _award_fail("unlocked-duplicate-car", "duplicate car in collection: " + String(car_id))
		owned[car_id] = true
	for starter: String in catalog["starter_car_ids"]:
		if not owned.has(starter):
			return _award_fail("unlocked-missing-starter", "collection lacks starter " + starter)
	var granted: Array[String] = []
	var awards: Dictionary = cup["awards"]
	for tier in earned_award_tiers(cup_place):
		if not awards.has(tier):
			continue
		var car_id: String = awards[tier]
		if not owned.has(car_id):
			owned[car_id] = true
			granted.append(car_id)
	var unlocked: Array[String] = []
	for car_id in CarCatalogScript.CURRENT_IDS:
		if owned.has(car_id):
			unlocked.append(car_id)
	return {"ok": true, "code": "none", "error": "", "granted": granted, "unlocked": unlocked}


## Fixed Career AI upgrade levels for a cup: `{engine, tires, chassis}`, or an
## empty Dictionary for an unknown cup. Local Cup AI use the cup's Stock or
## Garage snapshot instead; this preset never applies there.
static func career_ai_upgrades(catalog: Dictionary, cup_id: String) -> Dictionary:
	var cup := _find_cup(catalog, cup_id)
	if cup.is_empty():
		return {}
	return (cup["career_ai_upgrades"] as Dictionary).duplicate()


## Eight-car cup roster family counts for 1..4 humans. Default fields include
## two Roadstormers; Classic Only replaces them with Classic Racers.
## Returns `{ok, code, error, ai, classic, roadstormer}`.
static func roster_families(human_count: int, preference: int) -> Dictionary:
	if human_count < 1 or human_count > MAX_HUMANS:
		return {"ok": false, "code": "invalid-human-count",
			"error": "cup rosters hold 1..%d humans" % MAX_HUMANS,
			"ai": 0, "classic": 0, "roadstormer": 0}
	if not AiFamilyPreference.values().has(preference):
		return {"ok": false, "code": "invalid-preference",
			"error": "preference %d is not an AiFamilyPreference" % preference,
			"ai": 0, "classic": 0, "roadstormer": 0}
	var ai := FIELD_SIZE - human_count
	var roadstormer := 0 if preference == AiFamilyPreference.CLASSIC_ONLY else DEFAULT_ROADSTORMERS
	return {"ok": true, "code": "none", "error": "", "ai": ai,
		"classic": ai - roadstormer, "roadstormer": roadstormer}


## Walk the solo Career unlock graph from a fresh profile: the starters, zero
## credits and no completed cups. Repeatedly complete every newly available
## cup, in catalog order, at `place_by_cup[cup_id]` (else `default_place`) and
## apply its awards. Credits are neither consulted nor changed by any step.
## Returns `{ok, code, error, completed_cup_ids, unlocked, credits_balance}`.
static func walk_career(catalog: Dictionary, place_by_cup: Dictionary, default_place: int) -> Dictionary:
	var unlocked: Array = (catalog["starter_car_ids"] as Array).duplicate()
	var completed: Array[String] = []
	var credits_balance := 0
	var progressed := true
	while progressed:
		progressed = false
		for cup_id in career_available_cup_ids(catalog, completed):
			if completed.has(cup_id):
				continue
			var place := int(place_by_cup.get(cup_id, default_place))
			var applied := apply_cup_awards(catalog, cup_id, place, unlocked)
			if not applied["ok"]:
				return {"ok": false, "code": applied["code"], "error": applied["error"],
					"completed_cup_ids": completed, "unlocked": unlocked,
					"credits_balance": credits_balance}
			unlocked = applied["unlocked"]
			completed.append(cup_id)
			progressed = true
	return {"ok": true, "code": "none", "error": "", "completed_cup_ids": completed,
		"unlocked": unlocked, "credits_balance": credits_balance}


static func _find_cup(catalog: Dictionary, cup_id: String) -> Dictionary:
	for cup: Dictionary in catalog["cups"]:
		if cup["cup_id"] == cup_id:
			return cup
	return {}


static func _validate_root(root: Dictionary) -> Dictionary:
	if not _has_exact_keys(root, ROOT_KEYS):
		return _fail("catalog-fields", "catalog requires exactly %s" % str(ROOT_KEYS))
	if not root["schema"] is String or root["schema"] != SCHEMA:
		return _fail("catalog-schema", "unsupported catalog schema")
	if not root["revision"] is String or not _valid_version(root["revision"]):
		return _fail("catalog-revision", "revision must be MAJOR.MINOR.PATCH")
	if not root["status"] is String or not STATUSES.has(root["status"]):
		return _fail("catalog-status", "status must be one of %s" % str(STATUSES))
	var starters := _string_list(root["starter_car_ids"])
	if starters.is_empty():
		return _fail("starter-cars", "starter_car_ids must be a nonempty string array")
	var cars_seen: Dictionary = {}
	for car_id in starters:
		if not CarCatalogScript.CURRENT_IDS.has(car_id):
			return _fail("starter-cars", "unknown starter car " + car_id)
		if cars_seen.has(car_id):
			return _fail("starter-cars", "duplicate starter car " + car_id)
		cars_seen[car_id] = "starter"
	if not root["cups"] is Array or (root["cups"] as Array).is_empty():
		return _fail("cups-type", "cups must be a nonempty array")
	var cups: Array[Dictionary] = []
	var cup_index: Dictionary = {}
	var raw_cups: Array = root["cups"]
	for index in raw_cups.size():
		var prefix := "cups[%d]." % index
		var checked := _validate_cup(raw_cups[index], prefix, cup_index, cars_seen)
		if not checked["ok"]:
			return checked
		var cup: Dictionary = checked["cup"]
		cup_index[cup["cup_id"]] = index
		cups.append(cup)
	for car_id in CarCatalogScript.CURRENT_IDS:
		if not cars_seen.has(car_id):
			return _fail("car-coverage", "car %s is neither a starter nor a cup award" % car_id)
	var catalog := {
		"revision": root["revision"],
		"status": root["status"],
		"starter_car_ids": starters,
		"cups": cups,
	}
	return {"ok": true, "code": "none", "error": "", "catalog": catalog}


## Validate one cup against earlier cups. Prerequisites must name an earlier
## cup, which makes the graph acyclic by construction and guarantees the first
## cup is open.
static func _validate_cup(value: Variant, prefix: String, earlier: Dictionary,
		cars_seen: Dictionary) -> Dictionary:
	if not value is Dictionary or not _has_exact_keys(value, CUP_KEYS):
		return _fail("cup-fields", prefix + "requires exactly %s" % str(CUP_KEYS))
	var raw: Dictionary = value
	var cup_id: Variant = raw["cup_id"]
	if not cup_id is String or not _valid_cup_id(cup_id):
		return _fail("cup-id", prefix + "cup_id must match cup.<slug>")
	if earlier.has(cup_id):
		return _fail("duplicate-cup", prefix + "duplicate cup_id " + String(cup_id))
	var display: Variant = raw["display_name"]
	if not display is String or String(display).is_empty() or String(display).strip_edges() != display:
		return _fail("display-name", prefix + "display_name must be a nonempty trimmed string")
	var courses := _string_list(raw["course_ids"])
	if courses.is_empty():
		return _fail("course-ids", prefix + "course_ids must be a nonempty string array")
	var seen_courses: Dictionary = {}
	for course_id in courses:
		if not CourseCatalogScript.CURRENT_IDS.has(course_id):
			return _fail("course-ids", prefix + "unknown course " + course_id)
		if seen_courses.has(course_id):
			return _fail("course-ids", prefix + "course repeated in one schedule: " + course_id)
		seen_courses[course_id] = true
	var laps: Variant = _as_int(raw["laps"])
	if laps == null or int(laps) != RewardRulesScript.STANDARD_LAPS:
		return _fail("laps", prefix + "laps must be %d (Career and Local Cup events)" % RewardRulesScript.STANDARD_LAPS)
	if not raw["career_requires"] is Array:
		return _fail("career-requires", prefix + "career_requires must be an array")
	var requires := _string_list(raw["career_requires"])
	if requires.size() != (raw["career_requires"] as Array).size():
		return _fail("career-requires", prefix + "career_requires must hold strings")
	var seen_requires: Dictionary = {}
	for required in requires:
		if not earlier.has(required):
			return _fail("career-requires", prefix + "must require only earlier cups: " + required)
		if seen_requires.has(required):
			return _fail("career-requires", prefix + "duplicate requirement " + required)
		seen_requires[required] = true
	var awards_checked := _validate_awards(raw["awards"], prefix, cars_seen)
	if not awards_checked["ok"]:
		return awards_checked
	var upgrades: Dictionary = {}
	if not raw["career_ai_upgrades"] is Dictionary or not _has_exact_keys(raw["career_ai_upgrades"], UPGRADE_CATEGORIES):
		return _fail("ai-upgrades", prefix + "career_ai_upgrades requires exactly %s" % str(UPGRADE_CATEGORIES))
	for category in UPGRADE_CATEGORIES:
		var level: Variant = _as_int(raw["career_ai_upgrades"][category])
		if level == null or int(level) < 0 or int(level) > UPGRADE_LEVEL_MAX:
			return _fail("ai-upgrades", prefix + "%s level must be an integer 0..%d" % [category, UPGRADE_LEVEL_MAX])
		upgrades[category] = int(level)
	var cup := {
		"cup_id": cup_id,
		"display_name": display,
		"course_ids": courses,
		"laps": int(laps),
		"career_requires": requires,
		"awards": awards_checked["awards"],
		"career_ai_upgrades": upgrades,
	}
	return {"ok": true, "code": "none", "error": "", "cup": cup}


static func _validate_awards(value: Variant, prefix: String, cars_seen: Dictionary) -> Dictionary:
	if not value is Dictionary:
		return _fail("awards", prefix + "awards must be an object")
	var raw: Dictionary = value
	if not raw.has(AWARD_COMPLETION):
		return _fail("awards", prefix + "awards require a completion car")
	var awards: Dictionary = {}
	for tier: Variant in raw.keys():
		if not AWARD_TIERS.has(tier):
			return _fail("awards", prefix + "unknown award tier %s" % str(tier))
		var car_id: Variant = raw[tier]
		if not car_id is String or not CarCatalogScript.CURRENT_IDS.has(car_id):
			return _fail("award-car", prefix + "awards.%s names an unknown car" % tier)
		if cars_seen.get(car_id) == "starter":
			return _fail("award-starter", prefix + "awards.%s awards starter %s" % [tier, car_id])
		if cars_seen.has(car_id):
			return _fail("award-duplicate", prefix + "car %s is awarded more than once" % car_id)
		cars_seen[car_id] = "award"
	# Store in threshold order so iteration never depends on JSON key order.
	for tier in AWARD_TIERS:
		if raw.has(tier):
			awards[tier] = raw[tier]
	return {"ok": true, "code": "none", "error": "", "awards": awards}


## Integer value of a JSON number, or null. The strict parser may return
## integral floats; fractional, nonfinite, boolean and non-numeric values fail.
static func _as_int(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floorf(value) and absf(value) < 1.0e9:
		return int(value)
	return null


## Array of strings with no blank entries, or an empty array when malformed.
static func _string_list(value: Variant) -> Array[String]:
	var result: Array[String] = []
	if not value is Array:
		return result
	for item: Variant in value:
		if not item is String or String(item).is_empty() or String(item).strip_edges() != item:
			result.clear()
			return result
		result.append(item)
	return result


static func _has_exact_keys(record: Dictionary, keys: Array[String]) -> bool:
	if record.size() != keys.size():
		return false
	for key in keys:
		if not record.has(key):
			return false
	return true


static func _valid_cup_id(value: String) -> bool:
	if not value.begins_with("cup.") or value.length() <= 4:
		return false
	for c in value.substr(4):
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_"):
			return false
	return true


static func _valid_version(value: String) -> bool:
	var parts := value.split(".")
	if parts.size() != 3:
		return false
	for part in parts:
		if part.is_empty() or (part.length() > 1 and part.begins_with("0")):
			return false
		for c in part:
			if c < "0" or c > "9":
				return false
	return true


static func _fail(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error, "catalog": {}}


static func _award_fail(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error, "granted": [], "unlocked": []}
