class_name EventConfig
extends RefCounted
## Validated circuit event settings. Catalog existence is checked separately
## by validate_catalog(); RaceWorld performs that check before scene creation.

const RaceState := preload("res://src/race/race_state.gd")
const CourseCatalogScript := preload("res://src/course/course_catalog.gd")
const MedalCatalog := preload("res://src/modes/time_attack_medal_catalog.gd")
const SCHEMA := "roadstorm.event_config.v1"
const MODES := ["quick_race", "local_exhibition", "time_attack", "practice", "arcade_rush", "career"]
const CAREER_LAPS := 3
const DIFFICULTIES := ["rookie", "racer", "expert"]
const CONFIGURATIONS := ["stock", "garage"]
const FINISH_POLICIES := ["standard", "wait_for_humans", "free_run"]
const LAP_OPTIONS := [1, 3, 5]
const FIELD_SIZE := 8
const COURSE_CATALOG_PATH := "res://content/courses/catalog.json"
## Measured cost of the standing start over a flying lap, for the authored
## reference event duration. The stock Comet Arcade Rush standing lap minus the
## Time Attack flying-lap median is 3.08-3.32 s on all six courses (data
## committed at 1b4fbf3, same driver and car); 3.5 s covers it. The design cap is three
## times the reference, so this changes a cap by about 10 s at most.
const STANDING_START_ALLOWANCE_SECONDS := 3.5
const REFERENCE_OK := "ok"
const REFERENCE_UNKNOWN_COURSE := "unknown-course"
const REFERENCE_CATALOG_INVALID := "catalog-invalid"
const REFERENCE_UNMEASURED := "unmeasured-course"
const REFERENCE_STALE := "stale-measurement"
const REFERENCE_ENGINE_MISMATCH := "engine-mismatch"
const REFERENCE_BAD_LAPS := "bad-laps"
const REFERENCE_NOT_CAPPED := "not-capped"

class Config extends RefCounted:
	var mode := "quick_race"
	var course_id := "course.riviera_run"
	var car_id := "car.sparrow"
	var laps := 1
	var difficulty := "rookie"
	var configuration := "stock"
	var seed := 0
	var finish_policy := "standard"
	var reference_event_seconds := 0.0
	var participant_count := 8
	var seeded_grid := true

	func to_dictionary() -> Dictionary:
		return {
			"schema": SCHEMA, "mode": mode, "course_id": course_id, "car_id": car_id,
			"laps": laps, "difficulty": difficulty, "configuration": configuration,
			"seed": seed, "finish_policy": finish_policy,
			"reference_event_seconds": reference_event_seconds,
			"participant_count": participant_count, "seeded_grid": seeded_grid,
		}

	func safety_cap_seconds() -> float:
		return maxf(RaceState.DEFAULT_SAFETY_CAP_SECONDS, 3.0 * reference_event_seconds)


static func default_config() -> Config:
	return Config.new()


## Authored reference event duration for the GO-based safety cap in
## docs/GAME_DESIGN.md: max(600 s, 3 x reference). The reference is `laps` x
## the committed stock Comet Time Attack flying-lap median for the course plus
## STANDING_START_ALLOWANCE_SECONDS. The measurement must name the course's
## current source SHA-256 and revision as verified by CourseCatalog and a known
## measurement source, and both the catalog and the running engine must be
## the engine the medians were measured on; anything else is refused, never
## guessed.
##
## Returns `{ok, code, message, seconds, laps, flying_lap_us, course_id,
## course_sha256, course_revision, provenance}`. On refusal `seconds` is 0.0,
## so a config keeps the explicit 600 s floor.
static func reference_event_duration(course_id: String, laps: int) -> Dictionary:
	var courses := CourseCatalogScript.load_catalog(FileAccess.get_file_as_string(COURSE_CATALOG_PATH), "res://")
	if not bool(courses.get("ok", false)):
		return _no_reference(REFERENCE_CATALOG_INVALID, "course catalog refused: %s" % str(courses.get("error", "")), course_id, laps)
	var entry := CourseCatalogScript.entry_by_id(courses["entries"], course_id)
	if entry.is_empty():
		return _no_reference(REFERENCE_UNKNOWN_COURSE, "no catalog course " + course_id, course_id, laps)
	var medals: Variant = JSON.parse_string(FileAccess.get_file_as_string(MedalCatalog.PATH))
	return reference_event_duration_from(entry, medals, laps, str(Engine.get_version_info()["string"]))


## Pure derivation from a verified CourseCatalog entry, the parsed medal
## catalog and the running engine's version string;
## reference_event_duration() supplies all three.
static func reference_event_duration_from(course_entry: Dictionary, medal_catalog: Variant, laps: int,
		running_engine_revision: String) -> Dictionary:
	var course_id := str(course_entry.get("course_id", ""))
	if laps < 1:
		return _no_reference(REFERENCE_BAD_LAPS, "laps must be positive", course_id, laps)
	# The catalog-level rules of TimeAttackMedalCatalog.for_identity(): schema,
	# source revision, engine revision and drift phase revision. Its car
	# identity rules (standard assists, stock configuration, recipe, handling
	# revision) describe a racing car, not this stock Comet reference, so a
	# handling change without re-measurement is not detected here.
	if not medal_catalog is Dictionary or medal_catalog.get("schema") != MedalCatalog.SCHEMA \
			or medal_catalog.get("source_revision") != MedalCatalog.CATALOG_SOURCE_REVISION \
			or medal_catalog.get("drift_phase_revision") != MedalCatalog.Drift.RULE_REVISION \
			or not medal_catalog.get("entries") is Array:
		return _no_reference(REFERENCE_CATALOG_INVALID, "medal catalog is missing or malformed", course_id, laps)
	if medal_catalog.get("engine_revision") != MedalCatalog.ENGINE_REVISION or running_engine_revision != MedalCatalog.ENGINE_REVISION:
		return _no_reference(REFERENCE_ENGINE_MISMATCH, "medal catalog names engine %s and the game runs %s; the reference requires %s (remeasure)" % [
			str(medal_catalog.get("engine_revision", "none")), running_engine_revision, MedalCatalog.ENGINE_REVISION], course_id, laps)
	var found_other := false
	for item: Variant in medal_catalog["entries"]:
		if not item is Dictionary or item.get("course_id") != course_id:
			continue
		if item.get("course_source_sha256") != course_entry.get("file_sha256") or item.get("course_revision") != course_entry.get("revision"):
			found_other = true
			continue
		var source: Variant = item.get("source_revision", medal_catalog["source_revision"])
		var median: Variant = item.get("flying_lap_median_us")
		if not source is String or not MedalCatalog.PROVENANCE_BY_SOURCE.has(source) \
				or not (median is int or median is float) or not is_finite(float(median)) \
				or float(median) <= 0.0 or float(median) > MedalCatalog.SessionCode.MAX_DURATION_US \
				or float(median) != floorf(float(median)):
			return _no_reference(REFERENCE_CATALOG_INVALID, "medal entry for %s has no valid median or known source" % course_id, course_id, laps)
		var seconds := float(laps) * float(median) / 1_000_000.0 + STANDING_START_ALLOWANCE_SECONDS
		return {"ok": true, "code": REFERENCE_OK, "message": "", "seconds": seconds, "laps": laps,
			"flying_lap_us": int(median), "course_id": course_id,
			"course_sha256": str(course_entry.get("file_sha256", "")), "course_revision": str(course_entry.get("revision", "")),
			"provenance": str(MedalCatalog.PROVENANCE_BY_SOURCE[source])}
	if found_other:
		return _no_reference(REFERENCE_STALE, "the flying-lap measurement for %s names another course source; remeasure" % course_id, course_id, laps)
	return _no_reference(REFERENCE_UNMEASURED, "no flying-lap measurement for " + course_id, course_id, laps)


## Sets `config.reference_event_seconds` for its course and laps, or 0.0 with
## the refusal returned so the caller can report the 600 s floor. Practice
## (free run, no cap) is left unchanged.
static func apply_reference_duration(config: Config) -> Dictionary:
	if config == null or config.finish_policy == "free_run":
		return _no_reference(REFERENCE_NOT_CAPPED, "free-run events have no safety cap", "" if config == null else config.course_id, 0)
	var reference := reference_event_duration(config.course_id, config.laps)
	config.reference_event_seconds = float(reference["seconds"]) if bool(reference["ok"]) else 0.0
	return reference


static func _no_reference(code: String, message: String, course_id: String, laps: int) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "seconds": 0.0, "laps": laps, "flying_lap_us": 0,
		"course_id": course_id, "course_sha256": "", "course_revision": "", "provenance": ""}


static func from_dictionary(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_DICTIONARY:
		return _refuse("bad_type", "event config must be a dictionary")
	var raw: Dictionary = p_value
	for key in raw:
		if not ["mode", "course_id", "car_id", "laps", "difficulty", "configuration", "seed", "finish_policy", "reference_event_seconds", "participant_count", "seeded_grid"].has(key):
			return _refuse("unknown_key", "unknown event field '%s'" % key)
	var string_fields := {"mode": TYPE_STRING, "course_id": TYPE_STRING, "car_id": TYPE_STRING, "difficulty": TYPE_STRING, "configuration": TYPE_STRING, "finish_policy": TYPE_STRING}
	for key in string_fields:
		if raw.has(key) and typeof(raw[key]) != string_fields[key]:
			return _refuse("bad_type", "%s must be a string" % key)
	for key in ["laps", "seed", "participant_count"]:
		if raw.has(key) and typeof(raw[key]) != TYPE_INT:
			return _refuse("bad_type", "%s must be an integer" % key)
	if raw.has("reference_event_seconds") and typeof(raw["reference_event_seconds"]) not in [TYPE_FLOAT, TYPE_INT]:
		return _refuse("bad_type", "reference_event_seconds must be numeric")
	if raw.has("seeded_grid") and typeof(raw["seeded_grid"]) != TYPE_BOOL:
		return _refuse("bad_type", "seeded_grid must be a boolean")
	var config := default_config()
	config.mode = str(raw.get("mode", config.mode))
	config.course_id = str(raw.get("course_id", config.course_id))
	config.car_id = str(raw.get("car_id", config.car_id))
	config.laps = int(raw.get("laps", config.laps))
	config.difficulty = str(raw.get("difficulty", config.difficulty))
	config.configuration = str(raw.get("configuration", config.configuration))
	config.seed = int(raw.get("seed", config.seed))
	config.finish_policy = str(raw.get("finish_policy", config.finish_policy))
	config.reference_event_seconds = float(raw.get("reference_event_seconds", 0.0))
	config.participant_count = int(raw.get("participant_count", config.participant_count))
	config.seeded_grid = bool(raw.get("seeded_grid", config.seeded_grid))
	var checked := validate(config)
	if not bool(checked["ok"]):
		return checked
	return {"ok": true, "config": config}


static func validate(p_config: Config) -> Dictionary:
	if p_config == null:
		return _refuse("bad_type", "event config is null")
	if p_config.mode not in MODES:
		return _refuse("bad_mode", "unsupported race mode " + p_config.mode)
	if not _valid_catalog_id(p_config.course_id) or not p_config.course_id.begins_with("course."):
		return _refuse("bad_course", "course_id must be a course.* catalog id")
	if not _valid_catalog_id(p_config.car_id) or not p_config.car_id.begins_with("car."):
		return _refuse("bad_car", "car_id must be a car.* catalog id")
	if p_config.laps not in LAP_OPTIONS:
		return _refuse("bad_laps", "laps must be 1, 3 or 5")
	if p_config.difficulty not in DIFFICULTIES:
		return _refuse("bad_difficulty", "difficulty must be rookie, racer or expert")
	if p_config.configuration not in CONFIGURATIONS:
		return _refuse("bad_configuration", "configuration must be stock or garage")
	if p_config.mode == "local_exhibition" and p_config.configuration != "stock":
		return _refuse("bad_configuration", "local exhibition uses stock loaners")
	if p_config.finish_policy not in FINISH_POLICIES:
		return _refuse("bad_finish_policy", "finish policy must be standard, wait_for_humans or free_run")
	if p_config.mode != "practice" and p_config.finish_policy == "free_run":
		return _refuse("bad_finish_policy", "free_run is reserved for Practice")
	if not is_finite(p_config.reference_event_seconds) or p_config.reference_event_seconds < 0.0 or p_config.reference_event_seconds > 3600.0:
		return _refuse("bad_reference", "reference event duration must be in 0..3600 seconds")
	if p_config.mode == "time_attack":
		if p_config.participant_count != 1 or p_config.laps != 1:
			return _refuse("bad_time_attack", "Time Attack starts one car for one flying lap")
	elif p_config.mode == "arcade_rush":
		if p_config.participant_count != 1 or p_config.laps != 1 or p_config.configuration != "stock" or p_config.seeded_grid:
			return _refuse("bad_arcade_rush", "Arcade Rush starts one stock car from the line for one lap")
	elif p_config.mode == "practice":
		if p_config.participant_count != 1 or p_config.configuration != "stock" or p_config.finish_policy != "free_run":
			return _refuse("bad_practice", "Practice starts one stock car with unlimited free laps")
	elif p_config.mode == "career":
		# The fixed roster, grid and AI presets travel in RaceWorld's bound cup
		# context; Career AI never use the human's stock/garage configuration.
		if p_config.laps != CAREER_LAPS or p_config.participant_count != FIELD_SIZE:
			return _refuse("bad_career", "Career events run %d laps with %d participants" % [CAREER_LAPS, FIELD_SIZE])
		if p_config.finish_policy == "free_run" or p_config.seed < 0:
			return _refuse("bad_career", "Career uses a classified finish policy and a nonnegative cup seed")
	elif p_config.participant_count != 8:
		return _refuse("bad_participants", "Circuit races must fill all eight grid slots")
	return {"ok": true}


static func validate_catalog(p_config: Config, p_course_entries: Array, p_car_entries: Array) -> Dictionary:
	var checked := validate(p_config)
	if not bool(checked["ok"]):
		return checked
	var course_found := false
	for entry in p_course_entries:
		if str(entry.get("course_id", "")) == p_config.course_id:
			course_found = true
			break
	if not course_found:
		return _refuse("unknown_course", "course_id is absent from CourseCatalog")
	var car_found := false
	for entry in p_car_entries:
		if str(entry.get("car_id", "")) == p_config.car_id:
			car_found = true
			break
	if not car_found:
		return _refuse("unknown_car", "car_id is absent from CarCatalog")
	return {"ok": true}


static func _valid_catalog_id(p_id: String) -> bool:
	if p_id.length() < 5 or p_id.length() > 100:
		return false
	for index in range(5, p_id.length()):
		var c := p_id.unicode_at(index)
		if not ((c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95 or c == 46 or c == 45):
			return false
	return true


static func _refuse(p_code: String, p_error: String) -> Dictionary:
	return {"ok": false, "code": p_code, "error": p_error}
