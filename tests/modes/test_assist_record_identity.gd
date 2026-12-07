extends SceneTree
## ci-timeout: 120
## Record identity for slot assists: Time Attack and Arcade Rush bind the
## assist label actually used, Standard keeps its historical keys (so saved
## records and ghosts still match), Standard medals stay Standard-only, and
## every non-Standard label carries the assist tuning revision whose behaviour
## is pinned below.
## Run with: godot --headless --path <checkout> --script tests/modes/test_assist_record_identity.gd
##
## APIs added with seat assists are reached through `call()`, so the
## unmodified tree fails these checks on behaviour instead of a parse error.

const COURSE := "course.riviera_run"
const CAR := "car.balanced_starter"
## Riviera Run's catalog revision on main 0d73387.
const COURSE_REVISION := "0.1.0"
## TimeAttackRecords key of the Standard stock Comet Riviera identity below,
## computed on main 0d73387 before seat assists. It must never change, or
## every saved Standard record and ghost would stop matching.
const PINNED_STANDARD_TA_KEY := "ta1.d41eced5f4880f285c1e561f3708bab1bb19403c6e88dcea56840b123826c30c"
## Behaviour of each assist tuning revision (`PlayerRoster.ASSIST_TUNING_REVISION`):
## the Strong stability tuning and auto-accelerate. Retuning either must bump
## the revision and append a row; never edit an existing row, because records
## keyed with that revision were driven with exactly these values.
const ASSIST_TUNING_PINS := {
	1: {
		"strong_start_deg": 40.0, "strong_full_deg": 70.0, "strong_floor_factor": 0.1,
		"auto_throttle": 1.0, "auto_brake_release": 0.05,
	},
}

var revision: int = ASSIST_TUNING_PINS.keys().max()

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_tuning_revision()
	_labels()
	_time_attack()
	_arcade_rush()
	print("ASSIST_RECORD_IDENTITY_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func label_for(overrides: Dictionary) -> Variant:
	var settings := PlayerRoster.SlotSettings.new()
	for key: String in overrides:
		settings.set(key, overrides[key])
	return settings.call("assists_identity")


func revised(p_label: String) -> String:
	return "%s.r%d" % [p_label, revision]


## The code's revision must have a pinned row, and the code's behaviour must
## match that row. A retune without a bump, or a bump without a row, fails.
func _tuning_revision() -> void:
	var current: Variant = (PlayerRoster as Script).get_script_constant_map().get("ASSIST_TUNING_REVISION")
	check(current is int and ASSIST_TUNING_PINS.has(current) and current == revision,
		"assist tuning revision %s has the newest pinned row (%d)" % [str(current), revision])
	if not current is int or not ASSIST_TUNING_PINS.has(current):
		return
	var pin: Dictionary = ASSIST_TUNING_PINS[current]
	var strong: Variant = RaceDriftPhase.new().call("tuning_for_assist", PlayerRoster.STABILITY_STRONG)
	check(strong != null and strong.stability_start_deg == pin["strong_start_deg"] and strong.stability_full_deg == pin["strong_full_deg"]
		and is_equal_approx(strong.stability_floor_factor, pin["strong_floor_factor"]),
		"Strong stability tuning matches revision %d" % current)
	var standard: Variant = RaceDriftPhase.new().call("tuning_for_assist", PlayerRoster.STABILITY_STANDARD)
	var stock := RaceDriftPhase.tuning()
	check(standard != null and standard.stability_start_deg == stock.stability_start_deg and standard.stability_full_deg == stock.stability_full_deg
		and standard.stability_floor_factor == stock.stability_floor_factor, "Standard stays the stock tuning")
	# The constants themselves, so a retune smaller than any probe step fails.
	var drift_constants := (RaceDriftPhase as Script).get_script_constant_map()
	var control_constants := (OneSlotControls as Script).get_script_constant_map()
	check(drift_constants.get("STRONG_STABILITY_START_DEG") == pin["strong_start_deg"] and drift_constants.get("STRONG_STABILITY_FULL_DEG") == pin["strong_full_deg"]
		and drift_constants.get("STRONG_STABILITY_FLOOR_FACTOR") == pin["strong_floor_factor"], "Strong constants equal revision %d's row" % current)
	check(control_constants.get("AUTO_ACCELERATE_BRAKE_RELEASE") == pin["auto_brake_release"], "auto-accelerate brake release equals revision %d's row" % current)
	# Behaviour just either side of the code's own threshold.
	var release: float = control_constants.get("AUTO_ACCELERATE_BRAKE_RELEASE", pin["auto_brake_release"])
	var held: Variant = OneSlotControls.new().call("with_auto_accelerate", DriverCommand.create(0.3, 0.2, release, 0.0))
	var braking: Variant = OneSlotControls.new().call("with_auto_accelerate", DriverCommand.create(0.3, 0.2, release + 1e-6, 0.0))
	var released: Variant = OneSlotControls.new().call("with_auto_accelerate", DriverCommand.create(0.3, 0.2, release - 1e-6, 0.0))
	check(held != null and released != null and held.throttle == pin["auto_throttle"] and released.throttle == pin["auto_throttle"]
		and held.brake == release and held.steer == 0.3, "auto-accelerate fills throttle up to the brake release (revision %d)" % current)
	check(braking != null and braking.throttle == 0.2, "braking just past the release keeps the driver's throttle (revision %d)" % current)


func _labels() -> void:
	check(label_for({}) == "standard", "default slot settings label as standard")
	check(label_for({"stability_assist": PlayerRoster.STABILITY_STRONG}) == revised("strong"), "Strong stability labels as strong with its revision")
	check(label_for({"auto_accelerate": true}) == revised("standard+auto_accelerate"), "auto-accelerate joins the label with its revision")
	check(label_for({"stability_assist": PlayerRoster.STABILITY_STRONG, "auto_accelerate": true}) == revised("strong+auto_accelerate"), "both assists combine with the revision")
	check(label_for({"steering_smoothing": 1.0, "camera_mode": PlayerRoster.CAMERA_HOOD, "fov_deg": 90.0, "hud_scale": 1.5}) == "standard",
		"smoothing, camera, FOV and HUD are not assists")


func identity(assists: String) -> Dictionary:
	return {
		"mode": "time_attack", "car_id": CAR, "configuration": "stock",
		"configuration_hash": TimeAttackMedalCatalog.STOCK_CONFIGURATION_HASH, "assists": assists,
		"course_id": COURSE, "course_revision": COURSE_REVISION, "handling_revision": TimeAttackMedalCatalog.HANDLING_REVISION,
		"engine_revision": TimeAttackMedalCatalog.ENGINE_REVISION,
	}


func _time_attack() -> void:
	var standard_key := TimeAttackRecords.key_for_validated_identity(identity("standard"))
	print("STANDARD_TA_KEY ", standard_key)
	check(standard_key == PINNED_STANDARD_TA_KEY, "Standard Time Attack key is unchanged")
	var strong_key := TimeAttackRecords.key_for_validated_identity(identity(revised("strong")))
	var auto_key := TimeAttackRecords.key_for_validated_identity(identity(revised("standard+auto_accelerate")))
	check(strong_key != standard_key and auto_key != standard_key and auto_key != strong_key, "each assist combination keys its own record")
	var next_key := TimeAttackRecords.key_for_validated_identity(identity("strong.r%d" % (revision + 1)))
	check(next_key != strong_key, "a tuning revision bump gives Strong a new record key")
	var course_entry := _entry(CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://"), "course_id", COURSE)
	var car_entry := _entry(CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://"), "car_id", CAR)
	var standard_reference := TimeAttackMedalCatalog.for_identity(identity("standard"), str(course_entry.get("file_sha256", "")), str(car_entry.get("file_sha256", "")))
	check(not standard_reference.is_empty(), "Standard stock Comet has its measured medal reference")
	check(TimeAttackMedalCatalog.for_identity(identity(revised("strong")), str(course_entry.get("file_sha256", "")), str(car_entry.get("file_sha256", ""))).is_empty(), "Strong gets no medal reference")
	check(TimeAttackMedalCatalog.for_identity(identity(revised("standard+auto_accelerate")), str(course_entry.get("file_sha256", "")), str(car_entry.get("file_sha256", ""))).is_empty(), "auto-accelerate gets no medal reference")
	var route: Array[int] = [0, 1, 2, 0]
	var strong_session := TimeAttackSession.from_dictionary(identity(revised("strong")), route)
	check(bool(strong_session.get("ok", false)) and strong_session["session"].snapshot()["medal_status"] == "ineligible", "a Strong session is ineligible for Standard medals")
	var borrowed := standard_reference.duplicate(true)
	borrowed["binding"] = identity(revised("strong"))
	check(TimeAttackSession.from_dictionary(identity(revised("strong")), route, borrowed).get("code") == "standard_medals_only", "a Standard reference cannot be bound to Strong")
	# A profile saved before seat assists keeps matching its Standard record.
	var profile := ProfileSchemaV2.default_profile()
	profile["records"][PINNED_STANDARD_TA_KEY] = {
		"car_id": CAR, "configuration_hash": TimeAttackMedalCatalog.STOCK_CONFIGURATION_HASH, "assists": "standard",
		"course_revision": COURSE_REVISION, "handling_revision": TimeAttackMedalCatalog.HANDLING_REVISION,
		"timer_rule_revision": ProfileSchemaV2.sha256_text(TimeAttackSession.SCHEMA + "\n" + TimeAttackMedalCatalog.ENGINE_REVISION),
		"style_rule_revision": TimeAttackRecords.STYLE_RULE_REVISION, "time_ms": 60000, "event_sequence": 1,
	}
	profile["applied_transaction_ids"] = ["event-000000000001"]
	profile["next_event_sequence"] = 2
	var sealed := ProfileSchemaV2.seal(profile)
	check(sealed.ok, "pre-assist profile with a Standard record still validates: " + sealed.message)
	check(ProfileSchemaV2.validate(sealed.profile).ok, "sealed pre-assist profile loads")


func _arcade_rush() -> void:
	var course_entry := _entry(CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://"), "course_id", COURSE)
	var car_entry := _entry(CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://"), "car_id", CAR)
	var standard := ArcadeRushReferences.for_event(course_entry, car_entry, "rookie")
	check(bool(standard.get("ok", false)), "Standard Arcade Rush reference loads: " + str(standard.get("error", "")))
	if not standard.get("ok", false):
		return
	check(standard["reference"]["binding"]["assists"] == "standard", "default Arcade Rush binding stays standard")
	var strong: Variant = ArcadeRushReferences.new().call("for_event", course_entry, car_entry, "rookie", revised("strong+auto_accelerate"))
	check(strong is Dictionary and strong.get("ok", false), "assisted Arcade Rush reference loads")
	if not (strong is Dictionary and strong.get("ok", false)):
		return
	check(strong["reference"]["binding"]["assists"] == revised("strong+auto_accelerate"), "Arcade Rush binds the assist label used")
	check(strong["reference"]["sector_us"] == standard["reference"]["sector_us"] and strong["reference"]["mistake_margin_us"] == standard["reference"]["mistake_margin_us"],
		"checkpoint budgets are the same measured reference for every assist label")
	var keys := {}
	for reference: Dictionary in [standard["reference"], strong["reference"]]:
		var opened := ArcadeRushTimer.from_dictionary(reference["binding"], reference)
		check(bool(opened.get("ok", false)), "timer opens for " + str(reference["binding"]["assists"]))
		if not opened.get("ok", false):
			continue
		var timer: ArcadeRushTimer = opened["timer"]
		timer.state = ArcadeRushTimer.State.SUCCEEDED
		timer.clock_us = 75_000_000
		var profile := ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
		var recorded := ArcadeRushRecords.record(profile, timer, "event-000000000001")
		check(bool(recorded.get("ok", false)) and recorded.has("profile"), "assisted run records")
		if recorded.has("profile"):
			for key: String in recorded["profile"]["records"]:
				keys[key] = recorded["profile"]["records"][key]["assists"]
	check(keys.size() == 2 and keys.values().has("standard") and keys.values().has(revised("strong+auto_accelerate")), "Arcade Rush records keep separate keys with the assist label stored")


func _entry(p_catalog: Dictionary, p_key: String, p_id: String) -> Dictionary:
	for entry: Dictionary in p_catalog.get("entries", []):
		if str(entry.get(p_key, "")) == p_id:
			return entry
	return {}
