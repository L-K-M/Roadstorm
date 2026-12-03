class_name EventConfig
extends RefCounted
## Validated circuit event settings. Catalog existence is checked separately
## by validate_catalog(); RaceWorld performs that check before scene creation.

const RaceState := preload("res://src/race/race_state.gd")
const SCHEMA := "roadstorm.event_config.v1"
const MODES := ["quick_race", "local_exhibition", "time_attack", "practice", "arcade_rush", "career"]
const CAREER_LAPS := 3
const DIFFICULTIES := ["rookie", "racer", "expert"]
const CONFIGURATIONS := ["stock", "garage"]
const FINISH_POLICIES := ["standard", "wait_for_humans", "free_run"]
const LAP_OPTIONS := [1, 3, 5]
const FIELD_SIZE := 8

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
		if p_config.participant_count != 1 or p_config.laps != 1 or p_config.configuration != "stock":
			return _refuse("bad_time_attack", "Time Attack starts one stock car for one flying lap")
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
