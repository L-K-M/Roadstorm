extends SceneTree

const Catalog = preload("res://src/modes/time_attack_medal_catalog.gd")
const Session = preload("res://src/modes/time_attack_session.gd")
## Expected measurement source per course; an unlisted course inherits the
## catalog's exact-drift source. Each source pins its provenance prefix.
const SOURCES := {
	"course.alpine_switchback": "course-reshape-20261206", "course.canyon_voltage": "course-reshape-20261206",
	"course.emerald_rally": "course-reshape-20261206", "course.stormpeak_finale": "course-reshape-20261206",
	"course.metro_sunset": "metro-reshape-20261206",
}
const PROVENANCE_PREFIX := {
	"course-reshape-20261206": "Course reshape 0.2.0", "metro-reshape-20261206": "Metro reshape 0.2.0",
}
var failures: Array[String] = []

func _initialize() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(Catalog.PATH))
	_check(data is Dictionary and data["entries"].size() == 6, "six sourced entries")
	var expected := {
		"course.alpine_switchback": 133998331, "course.canyon_voltage": 124643479,
		"course.emerald_rally": 103787004, "course.metro_sunset": 119790632,
		"course.riviera_run": 115723963, "course.stormpeak_finale": 128399928,
	}
	for entry: Dictionary in data["entries"]:
		var identity := _identity(entry["course_id"])
		# The course catalog's hash, as RaceWorld passes it, not the entry's
		# own: a stale entry hash must fail here as it would at runtime.
		var reference := Catalog.for_identity(identity, str(_course_entry(entry["course_id"]).get("file_sha256", "")), Catalog.RECIPE_SHA256)
		_check(reference.get("flying_lap_median_us", 0) == expected[entry["course_id"]], entry["course_id"] + " median")
		var source: String = SOURCES.get(entry["course_id"], Catalog.CATALOG_SOURCE_REVISION)
		_check(entry.get("source_revision", Catalog.CATALOG_SOURCE_REVISION) == source
			and str(reference.get("provenance", "")).begins_with(PROVENANCE_PREFIX.get(source, "Exact-drift source")),
			entry["course_id"] + " measurement source")
		if reference.is_empty():
			# Already failed above; the session checks need a reference.
			continue
		var session: TimeAttackSession = Session.from_dictionary(identity, [0, 1, 0], reference)["session"]
		var snap := session.snapshot()
		_check(snap["medal_status"] == "ready", entry["course_id"] + " ready")
		for medal in Session.MEDAL_FACTOR_HUNDREDTHS:
			var factor: int = Session.MEDAL_FACTOR_HUNDREDTHS[medal]
			_check(snap["thresholds_us"][medal] == (expected[entry["course_id"]] * factor + 50) / 100, entry["course_id"] + " " + medal)
		_check(Catalog.for_identity(identity, "0", Catalog.RECIPE_SHA256).is_empty(), "course source mismatch")
		_check(Catalog.for_identity(identity, entry["course_source_sha256"], "0").is_empty(), "recipe mismatch")
		var other := identity.duplicate()
		other["car_id"] = "car.sparrow"
		_check(Catalog.for_identity(other, entry["course_source_sha256"], Catalog.RECIPE_SHA256).is_empty(), "non-Comet")
		var fallback: TimeAttackSession = Session.from_dictionary(other, [0, 1, 0])["session"]
		_check(fallback.snapshot()["medal_status"] == "ineligible", "non-Comet remains recordable without medals")
		var wrong_revision := identity.duplicate()
		wrong_revision["course_revision"] = "9.9.9"
		_check(Catalog.for_identity(wrong_revision, entry["course_source_sha256"], Catalog.RECIPE_SHA256).is_empty(), "revision mismatch")
	_check(TimeAttackRecords.key_for_validated_identity(_identity("course.stormpeak_finale")) == "ta1." + JSON.stringify({
		"course_id":"course.stormpeak_finale","car_id":"car.balanced_starter","configuration":"stock",
		"configuration_hash":Catalog.STOCK_CONFIGURATION_HASH,"assists":"standard","course_revision":"0.2.0",
		"handling_revision":"0.2.0-drift.1","timer_rule_revision":ProfileSchemaV2.sha256_text(Session.SCHEMA + "\n4.7.2-stable (official)"),
		"style_rule_revision":TimeAttackRecords.STYLE_RULE_REVISION}, "", true, true).sha256_text(), "record key unchanged")
	print("TIME_ATTACK_MEDAL_RESULT ", JSON.stringify({"failures": failures}))
	quit(0 if failures.is_empty() else 1)

func _identity(course: String) -> Dictionary:
	return {"mode":"time_attack","car_id":"car.balanced_starter","configuration":"stock",
		"configuration_hash":Catalog.STOCK_CONFIGURATION_HASH,"assists":"standard","course_id":course,
		"course_revision":str(_course_entry(course).get("revision", "")),"handling_revision":"0.2.0-drift.1","engine_revision":"4.7.2-stable (official)"}

func _course_entry(course: String) -> Dictionary:
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/courses/catalog.json"))
	for entry: Dictionary in catalog["entries"]:
		if entry["course_id"] == course:
			return entry
	return {}

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
