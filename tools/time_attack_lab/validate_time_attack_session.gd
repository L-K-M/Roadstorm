extends SceneTree
## Deterministic pure Time Attack contract checks; no live project cache or
## scene/physics data is used.

const Fixture := preload("res://tools/time_attack_lab/fixture.gd")
const SessionCode := preload("res://src/modes/time_attack_session.gd")

class CrossingLike extends RefCounted:
	var gate_index := 41
	var crossing_time_us := 5_000

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_gapless_run_up_and_physical_route_ids()
	_extended_circuit_route()
	_medal_boundaries_and_pending()
	_invalidations_and_fresh_run_up()
	_crossing_rejections()
	_reference_and_config_controls()
	_terminal_and_tick_controls()
	print("TIME_ATTACK_LAB_SUMMARY ", JSON.stringify({
		"schema": "roadstorm.time_attack_lab.summary.v1",
		"pass": _failures.is_empty(),
		"checks": _checks,
		"checks_failed": _failures.size(),
		"failures": _failures,
	}))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check(p_condition: bool, p_label: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_label)
		printerr("FAIL: " + p_label)


func _gapless_run_up_and_physical_route_ids() -> void:
	var session := Fixture.make_session()
	_check(session.snapshot()["state"] == "run_up", "new session starts in run-up")
	_check(session.snapshot()["identity_hash"].length() == 64, "identity hash is SHA-256 text")
	_check(session.snapshot()["route_gate_indices"] == Fixture.ROUTE, "physical route IDs retained in order")
	var started := session.consume_tick([Fixture.crossing(41, 5_000)], 5_000)
	_check(started["state"] == "running" and started["lap_start_us"] == 5_000, "finish crossing starts flying clock exactly")
	_check(started["clock_us"] == 5_000 and started["next_route_ordinal"] == 1, "route ordinal is separate from physical gate ID")
	var lap := session.consume_tick([
		Fixture.crossing(7, 6_000), Fixture.crossing(93, 6_000), Fixture.crossing(41, 205_000),
	], 205_016)
	_check(lap["state"] == "completed" and lap["lap_time_us"] == 200_000, "ordered same-timestamp checkpoints and finish complete one lap")
	_check(lap["accepted_gate_indices"] == [41, 7, 93, 41], "physical finish ID appears at both route ordinals")
	_check(lap["clock_us"] == 205_000 and lap["credits"] == 0, "finish clock wins over tick end and grants no credits")
	var pending := Fixture.make_session(false)
	pending.consume_tick([Fixture.crossing(41, 0)], 0)
	var pending_lap := pending.consume_tick([Fixture.crossing(7, 0), Fixture.crossing(93, 0), Fixture.crossing(41, 1)], 1)
	_check(pending_lap["state"] == "completed" and pending_lap["medal_status"] == "pending" and pending_lap["medal"] == "pending",
		"missing reference reports pending rather than inventing thresholds")


func _extended_circuit_route() -> void:
	var route: Array[int] = [0]
	for gate in range(1, 65):
		route.append(gate)
	route.append(0)
	var opened := SessionCode.from_dictionary(Fixture.CONFIG, route)
	_check(opened["ok"], "circuits with more than 64 route entries open")
	if not opened["ok"]:
		return
	var session: SessionCode = opened["session"]
	for ordinal in range(route.size()):
		var time_us := 1000 * ordinal
		session.consume_tick([Fixture.crossing(route[ordinal], time_us)], time_us)
	_check(session.snapshot()["state"] == "completed" and session.snapshot()["lap_time_us"] == 65000,
		"extended route requires every gate and finishes at the second seam")


func _medal_boundaries_and_pending() -> void:
	var thresholds: Dictionary = Fixture.make_session().snapshot()["thresholds_us"]
	_check(thresholds == {"bronze": 125_001, "silver": 112_001, "gold": 105_001}, "integer factors produce exact microsecond thresholds")
	for medal in ["gold", "silver", "bronze"]:
		var exact := Fixture.make_session()
		exact.consume_tick([Fixture.crossing(41, 10_000)], 10_000)
		var at_boundary: int = 10_000 + int(thresholds[medal])
		var result := exact.consume_tick([
			Fixture.crossing(7, 10_000), Fixture.crossing(93, 10_000), Fixture.crossing(41, at_boundary),
		], at_boundary)
		_check(result["state"] == "completed" and result["medal"] == medal, medal + " includes exact threshold boundary")
		var late := Fixture.make_session()
		late.consume_tick([Fixture.crossing(41, 10_000)], 10_000)
		var late_result := late.consume_tick([
			Fixture.crossing(7, 10_000), Fixture.crossing(93, 10_000), Fixture.crossing(41, at_boundary + 1),
		], at_boundary + 1)
		var expected := "silver" if medal == "gold" else ("bronze" if medal == "silver" else "none")
		_check(late_result["medal"] == expected, medal + " threshold is exclusive one microsecond above")
	var config: Dictionary = Fixture.CONFIG.duplicate(true)
	var reference: Dictionary = Fixture.REFERENCE.duplicate(true)
	reference["binding"] = config.duplicate(true)
	reference["flying_lap_median_us"] = 2
	var rounded := SessionCode.from_dictionary(config, Fixture.ROUTE, reference)
	_check(rounded["ok"] and rounded["session"].snapshot()["thresholds_us"]["bronze"] == 3, "half-microsecond medal threshold rounds up")


func _invalidations_and_fresh_run_up() -> void:
	var reset := Fixture.make_session()
	reset.consume_tick([Fixture.crossing(41, 100), Fixture.crossing(7, 200)], 200)
	var reset_result := reset.reset()
	_check(reset_result["state"] == "run_up" and reset_result["last_invalidation"] == "reset", "reset invalidates active lap and starts fresh run-up")
	_check(reset_result["lap_start_us"] == -1 and reset_result["accepted_gate_indices"].is_empty(), "reset clears active timing state")
	_check(reset.consume_tick([Fixture.crossing(41, 300)], 300)["lap_start_us"] == 300, "new run-up starts from post-reset race clock")
	var reset_motion := Fixture.make_session()
	reset_motion.consume_tick([Fixture.crossing(41, 10)], 10)
	var invalid_reset := reset_motion.consume_tick([Fixture.crossing(7, 20, 3)], 20)
	_check(invalid_reset["state"] == "invalid" and invalid_reset["last_invalidation"] == "reset", "RESET motion invalidates the lap")
	_check(reset_motion.reset()["state"] == "run_up", "invalid reset attempt can begin a fresh run-up")
	var missed := Fixture.make_session()
	missed.consume_tick([Fixture.crossing(41, 10), Fixture.crossing(7, 20)], 20)
	var missed_result := missed.consume_tick([Fixture.crossing(41, 30)], 30)
	_check(missed_result["state"] == "invalid" and missed_result["last_invalidation"] == "skipped_gate", "finish with missed checkpoint invalidates")
	_check(missed.reset()["state"] == "run_up", "missed-gate invalidation requires and permits fresh run-up")
	var wrong_runup := Fixture.make_session()
	_check(wrong_runup.consume_tick([Fixture.crossing(7, 1)], 1)["last_invalidation"] == "missed_start", "checkpoint before finish invalidates run-up")
	var changed: Dictionary = Fixture.CONFIG.duplicate(true)
	changed["configuration_hash"] = "different-loadout"
	var reconfigured := Fixture.make_session()
	reconfigured.consume_tick([Fixture.crossing(41, 1)], 1)
	var changed_result := reconfigured.reconfigure(changed)
	_check(changed_result["state"] == "invalid" and changed_result["last_invalidation"] == "config_changed", "changed loadout invalidates active lap")
	_check(changed_result["identity_hash"] != Fixture.make_session().snapshot()["identity_hash"], "changed identity gets a distinct hash")
	_check(changed_result["medal_status"] == "pending", "changed loadout cannot retain old reference medals")
	_check(reconfigured.reset()["state"] == "run_up", "changed configuration begins fresh run-up after reset")


func _crossing_rejections() -> void:
	var reversed := Fixture.make_session()
	var reversed_result := reversed.consume_tick([
		Fixture.crossing(41, 20), Fixture.crossing(7, 10),
	], 20)
	_check(reversed_result["state"] == "invalid" and reversed_result["last_invalidation"] == "reversed_crossing", "reversed crossing time invalidates")
	var backwards := Fixture.make_session()
	_check(backwards.consume_tick([Fixture.crossing(41, 1, 0, false)], 1)["last_invalidation"] == "reversed_crossing", "backward sweep invalidates")
	var skipped := Fixture.make_session()
	_check(skipped.consume_tick([Fixture.crossing(41, 1), Fixture.crossing(93, 2)], 2)["last_invalidation"] == "skipped_gate", "out-of-order physical gate invalidates")
	var duplicate := Fixture.make_session()
	_check(duplicate.consume_tick([Fixture.crossing(41, 1), Fixture.crossing(7, 2), Fixture.crossing(7, 3)], 3)["last_invalidation"] == "reversed_crossing", "duplicate checkpoint invalidates")
	var malformed := Fixture.make_session()
	var bad := malformed.consume_tick([
		null, {}, {"gate_index": "41", "crossing_time_us": 0},
		Fixture.crossing(41, -1), Fixture.crossing(41, 11), Fixture.crossing(7, 1, 1),
	], 10)
	_check(bad["rejected"].size() == 6 and bad["accepted_gate_indices"].is_empty(), "malformed and non-TRAVEL samples never award")
	var recovered := malformed.consume_tick([Fixture.crossing(41, 10)], 10)
	_check(recovered["state"] == "running", "rejected nonfatal samples do not poison later legal crossing")
	var object_session := Fixture.make_session()
	_check(object_session.consume_tick([CrossingLike.new()], 5_000)["state"] == "running", "GateCrossing-shaped object is accepted")


func _reference_and_config_controls() -> void:
	var config: Dictionary = Fixture.CONFIG.duplicate(true)
	var reference: Dictionary = Fixture.REFERENCE.duplicate(true)
	_check(SessionCode.from_dictionary(config, Fixture.ROUTE, reference)["ok"], "matching measured synthetic reference accepted")
	var reordered := {}
	var keys := config.keys()
	keys.reverse()
	for key: String in keys:
		reordered[key] = config[key]
	var canonical := SessionCode.from_dictionary(config, Fixture.ROUTE)["session"] as TimeAttackSession
	var alternate := SessionCode.from_dictionary(reordered, Fixture.ROUTE)["session"] as TimeAttackSession
	_check(canonical.snapshot()["identity_hash"] == alternate.snapshot()["identity_hash"], "record identity survives dictionary insertion order")
	_check(canonical.reconfigure(reordered)["state"] == "run_up", "unchanged config without a reference retains its attempt")
	for variation in [{"car_id": "car.sparrow"}, {"configuration": "garage"}, {"assists": "strong"}]:
		var custom := config.duplicate(true)
		custom.merge(variation, true)
		var custom_reference := reference.duplicate(true)
		custom_reference["binding"] = custom.duplicate(true)
		var refused := SessionCode.from_dictionary(custom, Fixture.ROUTE, custom_reference)
		_check(refused.get("code") == "standard_medals_only", "custom identity cannot supply a standard medal reference")
		var record_session := SessionCode.from_dictionary(custom, Fixture.ROUTE)["session"] as TimeAttackSession
		_check(record_session.snapshot()["medal_status"] == "ineligible", "custom identity keeps a separate record without standard medals")
	for field in SessionCode.CONFIG_FIELDS:
		var mismatch_config: Dictionary = config.duplicate(true)
		var mismatch_reference: Dictionary = reference.duplicate(true)
		mismatch_config[field] = "different" if field != "mode" else "quick_race"
		mismatch_reference["binding"] = mismatch_config.duplicate(true)
		_check(SessionCode.from_dictionary(config, Fixture.ROUTE, mismatch_reference)["code"] == "binding_mismatch", "reference mismatch rejected at " + field)
	var unmeasured: Dictionary = reference.duplicate(true)
	unmeasured["measured"] = false
	_check(SessionCode.from_dictionary(config, Fixture.ROUTE, unmeasured)["code"] == "unmeasured_reference", "unmeasured reference refused")
	var stale: Dictionary = reference.duplicate(true)
	stale["binding"] = config.duplicate(true)
	stale["binding"]["course_revision"] = "stale-course"
	_check(SessionCode.from_dictionary(config, Fixture.ROUTE, stale)["code"] == "binding_mismatch", "stale course reference refused")
	var malformed: Dictionary = reference.duplicate(true)
	malformed["flying_lap_median_us"] = 1.5
	_check(SessionCode.from_dictionary(config, Fixture.ROUTE, malformed)["code"] == "bad_reference_median", "float reference median refused")
	var bad_provenance: Dictionary = reference.duplicate(true)
	bad_provenance.erase("provenance")
	_check(SessionCode.from_dictionary(config, Fixture.ROUTE, bad_provenance)["code"] == "bad_reference_metadata", "missing provenance refused")
	_check(SessionCode.from_dictionary(config, [1, 2, 3], reference)["code"] == "bad_route", "non-closed route refused")
	_check(SessionCode.from_dictionary(config, [1, 1, 1], reference)["code"] == "bad_route", "repeated intermediate gate refused")
	var extra: Dictionary = config.duplicate(true)
	extra["unexpected"] = "value"
	_check(SessionCode.from_dictionary(extra, Fixture.ROUTE, reference)["code"] == "bad_config_fields", "unknown identity field refused")


func _terminal_and_tick_controls() -> void:
	var complete := Fixture.make_session()
	complete.consume_tick([Fixture.crossing(41, 0)], 0)
	complete.consume_tick([Fixture.crossing(7, 0), Fixture.crossing(93, 0), Fixture.crossing(41, 1)], 1)
	var terminal := complete.snapshot()
	_check(complete.consume_tick([Fixture.crossing(41, 2)], 2) == terminal, "completed terminal snapshot is stable")
	var backwards_tick := Fixture.make_session()
	backwards_tick.consume_tick([], 10)
	var refused := backwards_tick.consume_tick([], 9)
	_check(refused.get("code") == "bad_tick_time" and refused["clock_us"] == 10, "backwards tick refused atomically")
	var excessive := Fixture.make_session()
	var samples: Array = []
	samples.resize(SessionCode.MAX_CROSSING_SAMPLES + 1)
	var too_many := excessive.consume_tick(samples, 1)
	_check(too_many.get("code") == "too_many_crossings" and too_many["clock_us"] == 0, "excess samples refused atomically")
	_check(SessionCode.CREDITS == 0, "Time Attack never grants credit rewards")
