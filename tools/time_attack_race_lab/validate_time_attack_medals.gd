extends SceneTree

const Catalog = preload("res://src/modes/time_attack_medal_catalog.gd")
const Session = preload("res://src/modes/time_attack_session.gd")
var failures: Array[String] = []

func _initialize() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(Catalog.PATH))
	_check(data is Dictionary and data["entries"].size() == 6, "six sourced entries")
	var expected := {
		"course.alpine_switchback": 125691575, "course.canyon_voltage": 131479359,
		"course.emerald_rally": 97166620, "course.metro_sunset": 118594777,
		"course.riviera_run": 115723963, "course.stormpeak_finale": 138678253,
	}
	for entry: Dictionary in data["entries"]:
		var identity := _identity(entry["course_id"])
		var reference := Catalog.for_identity(identity, entry["course_source_sha256"], Catalog.RECIPE_SHA256)
		_check(reference.get("flying_lap_median_us", 0) == expected[entry["course_id"]], entry["course_id"] + " median")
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
		"configuration_hash":Catalog.STOCK_CONFIGURATION_HASH,"assists":"standard","course_revision":"0.1.0",
		"handling_revision":"0.2.0-drift.1","timer_rule_revision":ProfileSchemaV2.sha256_text(Session.SCHEMA + "\n4.7.2-stable (official)"),
		"style_rule_revision":TimeAttackRecords.STYLE_RULE_REVISION}, "", true, true).sha256_text(), "record key unchanged")
	print("TIME_ATTACK_MEDAL_RESULT ", JSON.stringify({"failures": failures}))
	quit(0 if failures.is_empty() else 1)

func _identity(course: String) -> Dictionary:
	return {"mode":"time_attack","car_id":"car.balanced_starter","configuration":"stock",
		"configuration_hash":Catalog.STOCK_CONFIGURATION_HASH,"assists":"standard","course_id":course,
		"course_revision":"0.1.0","handling_revision":"0.2.0-drift.1","engine_revision":"4.7.2-stable (official)"}

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
