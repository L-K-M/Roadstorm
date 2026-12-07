class_name ArcadeRushReferences
extends RefCounted
## Reads measured timing data and verifies the exact course and stock recipe.

const PATH := "res://content/progression/arcade_rush_references.json"
const SCHEMA := "roadstorm.arcade_rush_reference_catalog.v1"


static func lookup(course_id: String, car_id: String) -> Dictionary:
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not catalog is Dictionary or catalog.get("schema") != SCHEMA or not catalog.get("entries") is Dictionary:
		return {}
	var entry: Variant = catalog["entries"].get(course_id + "/" + car_id)
	return entry if entry is Dictionary else {}


## `assists` is the driver's slot assist label (`SlotSettings.assists_identity()`).
## The measured sector times and margins are the same for every label: they come
## from the reference driver, which uses Standard. The label only enters the
## event binding, so each assist combination keeps its own record key and the
## Standard key is unchanged.
static func for_event(course: Dictionary, car: Dictionary, difficulty: String, assists := PlayerRoster.STABILITY_STANDARD) -> Dictionary:
	var entry := lookup(course["course_id"], car["car_id"])
	if entry.is_empty():
		return {"ok": false, "error": "Arcade Rush timing is unavailable for this course and car."}
	var engine_revision := str(Engine.get_version_info()["string"])
	if entry.get("course_sha256") != course["file_sha256"] or entry.get("recipe_sha256") != car["file_sha256"] \
			or entry.get("engine_revision") != engine_revision \
			or entry.get("drift_phase_revision") != RaceDriftPhase.RULE_REVISION:
		return {"ok": false, "error": "Arcade Rush timing needs fresh measurements for this course or car."}
	var margins_by_difficulty: Variant = entry.get("margins_us")
	if not margins_by_difficulty is Dictionary:
		return {"ok": false, "error": "Arcade Rush timing margins are missing."}
	var sectors := _integer_durations(entry.get("sector_us"))
	var margins := _integer_durations(margins_by_difficulty.get(difficulty))
	if sectors.size() != 4 or margins.size() != 4:
		return {"ok": false, "error": "Arcade Rush timing data is malformed."}
	var binding := {
		"mode": "arcade_rush", "course_id": course["course_id"], "car_id": car["car_id"],
		"laps": 1, "configuration": "stock", "difficulty": difficulty, "start": "standing",
		"assists": assists, "engine_revision": engine_revision, "handling_revision": car["revision"],
		"course_revision": course["revision"], "reference_driver_revision": entry.get("driver_revision", ""),
	}
	return {"ok": true, "reference": {
		"schema": ArcadeRushTimer.REFERENCE_SCHEMA, "revision": entry.get("revision", ""),
		"provenance": entry.get("provenance", ""), "binding": binding, "sector_us": sectors,
		"mistake_margin_us": margins,
	}}


static func _integer_durations(value: Variant) -> Array[int]:
	var result: Array[int] = []
	if not value is Array or value.size() != 4:
		return result
	for item in value:
		if not (item is int or item is float) or not is_finite(float(item)) \
				or float(item) < 0.0 or float(item) > ArcadeRushTimer.MAX_SECTOR_US \
				or float(item) != floorf(float(item)):
			return []
		result.append(int(item))
	return result
