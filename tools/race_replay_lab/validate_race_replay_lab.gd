extends SceneTree
## Entry point for the frozen-source pinned-Godot race replay laboratory.

const Lab := preload("res://tools/race_replay_lab/race_replay_lab.gd")
const SeededRaceLab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const Replay := preload("res://src/race/race_replay.gd")
const Motor := preload("res://src/simulation/arcade_motor.gd")

var inputs: Dictionary = {}
var progress: CourseProgress.Progress
var tuning: Dictionary
var source_identity: Dictionary
var recipe_identities: Dictionary
var captured: Dictionary = {}
var source_result: Dictionary = {}
var record: Dictionary = {}
var serialized := ""
var checks_total := 0
var checks_failed := 0
var cases_total := 0
var cases_passed := 0
var case_results: Array = []


func _initialize() -> void:
	inputs = Lab.load_inputs()
	_case("committed_inputs", func(case: Dictionary) -> void:
		_check(case, bool(inputs.get("ok", false)), "committed course, recipes and identities load: %s" % inputs.get("error", ""))
	)
	if not bool(inputs.get("ok", false)):
		_finish()
		return
	progress = inputs["progress"]
	tuning = inputs["tuning"]
	source_identity = inputs["source_identity"]
	recipe_identities = inputs["recipe_identities"]
	var built := Simulation.build(progress, SeededRaceLab.participants(42), tuning, {
		"seed": 42, "difficulty": "racer", "personality": 1,
		"laps": 1, "max_ticks": 6000, "countdown_seconds": 0.0,
		"standard_deadline_seconds": 120.0, "safety_cap_seconds": 100.0,
	})
	_check({}, bool(built.get("ok", false)), "replay simulation builds")
	if not bool(built.get("ok", false)):
		_finish()
		return
	var participant_id := str(SeededRaceLab.participants(42)[0]["participant_id"])
	var overrides := {
		0: {participant_id: {"steer": 0.0, "throttle": 0.8, "brake": 0.0, "handbrake": 0.0}},
		1: {participant_id: {"steer": 0.1, "throttle": 0.9, "brake": 0.0, "handbrake": 0.0}},
		2: {participant_id: {"steer": -0.1, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}},
	}
	source_result = built["simulation"].run(overrides)
	_check({}, bool(source_result.get("ok", false)), "bounded source race runs")
	captured = Replay.capture(built["simulation"], source_result, overrides, source_identity, recipe_identities)
	_check({}, bool(captured.get("ok", false)), "production replay captures: %s" % captured.get("error", ""))
	if not bool(captured.get("ok", false)):
		_finish()
		return
	record = captured["record"]
	serialized = captured["serialized"]
	_case("capture_contract", _case_capture_contract)
	_case("live_trace_refusal", _case_live_trace_refusal)
	_case("deterministic_serialization", _case_serialization)
	_case("restore_equality", _case_restore)
	_case("seeded_grid_and_finish_policy", _case_seeded_options)
	_case("corrupted_hash_refusal", _case_bad_hash)
	_case("schema_refusal", _case_bad_schema)
	_case("override_refusals", _case_bad_overrides)
	_case("size_and_duration_limits", _case_limits)
	_case("identity_refusal_atomicity", _case_identity_atomicity)
	_case("upgraded_cap_identity", _case_upgraded_cap_identity)
	_finish()


func _case_capture_contract(case: Dictionary) -> void:
	_check(case, str(record["schema"]) == Replay.SCHEMA and int(record["version"]) == Replay.VERSION, "versioned replay schema")
	_check(case, record["scope"] == Replay.SCOPE, "capture identifies the kinematic scope")
	_check(case, Replay.content_digest(record["source"]["identity"]) == str(record["source"]["sha256"]), "source identity is hashed")
	_check(case, Replay.content_digest(record["recipes"]["identity"]) == str(record["recipes"]["sha256"]), "recipe identities are hashed")
	var stock_caps := true
	for identity: Dictionary in record["tuning"]["identity"].values():
		stock_caps = stock_caps and not identity.has("ordinary_speed_cap_m_s")
	_check(case, stock_caps, "stock replay identity omits the new cap and stays legacy-compatible")
	_check(case, Replay.content_digest(record["tuning"]["identity"]) == str(record["tuning"]["sha256"]), "resolved tuning is hashed")
	_check(case, Simulation.digest(record["initial"]) == str(record["initial_digest"]), "initial state digest matches")
	_check(case, int(record["seed"]) == 42 and int(record["laps"]) == 1 and str(record["difficulty"]) == "racer" and int(record["personality"]) == 1, "seed, laps, difficulty and personality retained")
	_check(case, record["overrides"].size() == 3 and int(record["duration_ticks"]) > 3, "sparse per-tick overrides and duration retained")
	_check(case, serialized.to_utf8_buffer().size() <= Replay.MAX_SERIALIZED_BYTES, "capture is inside byte bound")


func _case_live_trace_refusal(case: Dictionary) -> void:
	var built := Simulation.build(progress, SeededRaceLab.participants(42), tuning, {
		"seed": 42, "difficulty": "racer", "laps": 1, "max_ticks": 40, "countdown_seconds": 0.0,
	})
	_check(case, bool(built.get("ok", false)), "interactive trace test simulation builds")
	if not bool(built.get("ok", false)):
		return
	var simulation: Simulation = built["simulation"]
	simulation.set_live_telemetry_limit(6)
	var result := simulation.run()
	_check(case, result["ok"] and result["telemetry"].size() == 6 and simulation.state.race_ticks > 6,
		"the real race produced more ticks than its diagnostic window")
	simulation.set_live_telemetry_limit(0)
	var rejected := Replay.capture(simulation, result, {}, source_identity, recipe_identities)
	_check(case, not rejected["ok"] and rejected.get("code") == Replay.Refusal.BAD_SCHEMA,
		"a truncated live trace refuses at capture even after its limit is changed")


func _case_serialization(case: Dictionary) -> void:
	var again := Replay.serialize(record)
	var parsed := Replay.deserialize(serialized)
	_check(case, bool(again.get("ok", false)) and again["text"] == serialized, "repeated serialization is byte-identical")
	_check(case, bool(parsed.get("ok", false)), "serialized replay parses")
	if bool(parsed.get("ok", false)):
		var roundtrip := Replay.serialize(parsed["record"])
		_check(case, bool(roundtrip.get("ok", false)) and roundtrip["text"] == serialized, "JSON round trip is byte-identical")
		var reordered := record.duplicate(true)
		reordered["overrides"].reverse()
		_seal(reordered)
		var canonical := Replay.serialize(reordered)
		_check(case, bool(canonical.get("ok", false)) and canonical["text"] == serialized, "override order is canonicalized before serialization")


func _case_restore(case: Dictionary) -> void:
	var restored := Replay.restore(serialized, progress, tuning, source_identity, recipe_identities)
	_check(case, bool(restored.get("ok", false)), "restore succeeds: %s" % restored.get("error", ""))
	if bool(restored.get("ok", false)):
		_check(case, str(restored["result"]["digest"]) == str(record["expected_final_digest"]), "restored final state digest equals capture")
		_check(case, restored["result"]["results"] == source_result["results"], "restored results equal source race")
		_check(case, restored["result"]["telemetry"] == source_result["telemetry"], "restored telemetry equals source race")


func _case_seeded_options(case: Dictionary) -> void:
	var participants := SeededRaceLab.participants(42)
	participants[0]["personality"] = "assertive"
	participants[0]["is_human"] = true
	var closed_course := SeededRaceLab.load_full_course()
	_check(case, bool(closed_course.get("ok", false)), "full Riviera loads for the two-lap replay")
	if not bool(closed_course.get("ok", false)):
		return
	var closed_progress: CourseProgress.Progress = closed_course["progress"]
	var built := Simulation.build(closed_progress, participants, tuning, {
		"seed": 42, "seeded_grid": true, "finish_policy": "wait_for_humans",
		"laps": 2, "max_ticks": 38700, "countdown_seconds": 0.5,
		"reference_event_seconds": 55.0, "safety_cap_seconds": 1.0,
		"standard_finish_deadline_seconds": 12.5, "wait_for_humans_deadline_seconds": 25.0,
	})
	_check(case, bool(built.get("ok", false)), "seeded race with production tick budget builds: %s" % built.get("error", ""))
	if not bool(built.get("ok", false)):
		return
	var sim: Simulation = built["simulation"]
	var seed_result := sim.run()
	var seed_capture := Replay.capture(sim, seed_result, {}, source_identity, recipe_identities)
	_check(case, bool(seed_capture.get("ok", false)), "seeded race captures: %s" % seed_capture.get("error", ""))
	if not bool(seed_capture.get("ok", false)):
		return
	var initial: Dictionary = seed_capture["record"]["initial"]
	var shuffled := false
	for participant in initial["participants"]:
		shuffled = shuffled or participant["requested_grid_slot"] != participant["grid_slot"]
	_check(case, shuffled and initial["seeded_grid"], "record binds both shuffled and requested grid slots")
	_check(case, initial["finish_policy"] == "wait_for_humans", "record binds active finish policy")
	_check(case, seed_capture["record"]["duration_ticks"] == 90, "duration includes 30 countdown and 60 race ticks")
	var restored := Replay.restore(seed_capture["serialized"], closed_progress, tuning, source_identity, recipe_identities)
	_check(case, bool(restored.get("ok", false)), "seeded race restores exactly: %s" % restored.get("error", ""))


func _case_upgraded_cap_identity(case: Dictionary) -> void:
	var upgraded: Dictionary = {}
	for id: Variant in tuning:
		var motor: Motor.MotorTuning = tuning[id].copy()
		motor.ordinary_speed_cap_m_s = 45.0
		motor.surge_speed_cap_m_s = 45.0
		upgraded[id] = motor
	var built := Simulation.build(progress, SeededRaceLab.participants(42), upgraded, {
		"seed": 42, "difficulty": "racer", "personality": 1, "laps": 1,
		"max_ticks": 10, "countdown_seconds": 0.0,
	})
	_check(case, bool(built.get("ok", false)), "upgraded-cap replay simulation builds")
	if not bool(built.get("ok", false)):
		return
	var result: Dictionary = built["simulation"].run()
	var capture: Dictionary = Replay.capture(built["simulation"], result, {}, source_identity, recipe_identities)
	_check(case, bool(capture.get("ok", false)), "upgraded-cap replay captures: %s" % capture.get("error", ""))
	if not bool(capture.get("ok", false)):
		return
	var has_cap := true
	for identity: Dictionary in capture["record"]["tuning"]["identity"].values():
		has_cap = has_cap and float(identity.get("ordinary_speed_cap_m_s", 0.0)) == 45.0
	_check(case, has_cap, "finite upgraded ordinary cap is included in replay identity")
	var restored := Replay.restore(capture["serialized"], progress, upgraded, source_identity, recipe_identities)
	_check(case, bool(restored.get("ok", false)), "upgraded replay restores with its cap: %s" % restored.get("error", ""))
	var mismatch := Replay.restore(capture["serialized"], progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(mismatch.get("ok", true)) and mismatch.get("code") == Replay.Refusal.IDENTITY_MISMATCH, "stock tuning cannot restore an upgraded replay identity")


func _case_bad_hash(case: Dictionary) -> void:
	var corrupt := record.duplicate(true)
	corrupt["expected_final_digest"] = "0".repeat(64)
	var refused := Replay.restore_record(corrupt, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_HASH, "changed record content refuses before rebuild")
	var bad_initial := record.duplicate(true)
	bad_initial["initial_digest"] = "0".repeat(64)
	_seal(bad_initial)
	refused = Replay.restore_record(bad_initial, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_HASH, "changed initial digest refuses even with valid record hash")
	var wrong_final := record.duplicate(true)
	wrong_final["expected_final_digest"] = "0".repeat(64)
	_seal(wrong_final)
	refused = Replay.restore_record(wrong_final, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.DIGEST_MISMATCH, "validly sealed wrong final digest refuses after replay")


func _case_bad_schema(case: Dictionary) -> void:
	var corrupt := record.duplicate(true)
	corrupt["schema"] = "roadstorm.race_replay.v999"
	_seal(corrupt)
	var refused := Replay.restore_record(corrupt, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_SCHEMA, "unknown schema refuses with stable code")
	corrupt = record.duplicate(true)
	corrupt["version"] = 999
	_seal(corrupt)
	refused = Replay.restore_record(corrupt, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_SCHEMA, "unknown version refuses with stable code")
	corrupt = record.duplicate(true)
	corrupt["schema"] = "roadstorm.race_replay.v1"
	corrupt["version"] = 1
	corrupt.erase("scope")
	_seal(corrupt)
	refused = Replay.restore_record(corrupt, progress, tuning, source_identity, recipe_identities)
	_check(case, refused.get("code") == Replay.Refusal.BAD_SCHEMA and "original simulation source" in refused.get("error", ""), "historical schema directs to original source")
	corrupt = record.duplicate(true)
	corrupt["scope"] = "jolt"
	_seal(corrupt)
	refused = Replay.restore_record(corrupt, progress, tuning, source_identity, recipe_identities)
	_check(case, refused.get("code") == Replay.Refusal.BAD_SCHEMA, "non-kinematic scope refuses")


func _case_bad_overrides(case: Dictionary) -> void:
	var out_of_range := record.duplicate(true)
	out_of_range["overrides"][0]["commands"][0]["command"]["throttle"] = 2.0
	_seal(out_of_range)
	var refused := Replay.restore_record(out_of_range, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_OVERRIDE, "out-of-range command refuses")
	var unknown := record.duplicate(true)
	unknown["overrides"][0]["commands"][0]["participant_id"] = "car.unknown"
	_seal(unknown)
	refused = Replay.restore_record(unknown, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_OVERRIDE, "unknown participant refuses")
	var duplicate := record.duplicate(true)
	duplicate["overrides"].append(duplicate["overrides"][0].duplicate(true))
	_seal(duplicate)
	refused = Replay.restore_record(duplicate, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_OVERRIDE, "duplicate tick refuses")
	var nonfinite := record.duplicate(true)
	nonfinite["overrides"][0]["commands"][0]["command"]["steer"] = NAN
	var safe_hash_source := record.duplicate(true)
	_seal(safe_hash_source)
	nonfinite["sha256"] = safe_hash_source["sha256"]
	refused = Replay.restore_record(nonfinite, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_SHAPE, "nonfinite command refuses before hashing or execution")
	var wrong_shape := record.duplicate(true)
	wrong_shape["overrides"][0]["commands"][0]["command"]["path"] = "/bin/sh"
	_seal(wrong_shape)
	refused = Replay.restore_record(wrong_shape, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_OVERRIDE, "unknown command field refuses; record data is never executed")


func _case_limits(case: Dictionary) -> void:
	var oversized := " ".repeat(Replay.MAX_SERIALIZED_BYTES + 1)
	var refused := Replay.deserialize(oversized)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.TOO_LARGE, "oversized input refuses before JSON parsing")
	var too_long := record.duplicate(true)
	too_long["duration_ticks"] = int(too_long["initial"]["options"]["max_ticks"]) + 1
	_seal(too_long)
	refused = Replay.restore_record(too_long, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.BAD_RANGE, "duration beyond tick cap refuses")
	var excessive_budget := record.duplicate(true)
	excessive_budget["initial"]["options"]["max_ticks"] = Replay.MAX_DURATION_TICKS + 1
	excessive_budget["initial_digest"] = Simulation.digest(excessive_budget["initial"])
	_seal(excessive_budget)
	refused = Replay.restore_record(excessive_budget, progress, tuning, source_identity, recipe_identities)
	_check(case, refused.get("code") == Replay.Refusal.BAD_RANGE, "short recorded duration cannot bypass the execution bound")
	var many := record.duplicate(true)
	many["overrides"] = []
	var id := str(record["overrides"][0]["commands"][0]["participant_id"])
	for tick in range(Replay.MAX_OVERRIDE_TICKS + 1):
		many["overrides"].append({"tick": tick, "commands": [{"participant_id": id, "command": {"steer": 0, "throttle": 0, "brake": 0, "handbrake": 0}}]})
	_seal(many)
	refused = Replay.restore_record(many, progress, tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") in [Replay.Refusal.TOO_LARGE, Replay.Refusal.BAD_OVERRIDE], "override tick-count bound refuses")


func _case_identity_atomicity(case: Dictionary) -> void:
	var progress_before := progress.summary()
	var tuning_before := Replay._tuning_identity(tuning, tuning.keys())
	var record_before := record.duplicate(true)
	var wrong_source := source_identity.duplicate(true)
	wrong_source["revision"] = "different"
	var refused := Replay.restore(serialized, progress, tuning, wrong_source, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.IDENTITY_MISMATCH, "wrong source identity refuses")
	var fresh_inputs := Lab.load_inputs()
	var wrong_tuning: Dictionary = fresh_inputs["tuning"]
	var first_id := str(wrong_tuning.keys()[0])
	var changed: Motor.MotorTuning = wrong_tuning[first_id]
	changed.drag_rolling += 1.0
	refused = Replay.restore(serialized, progress, wrong_tuning, source_identity, recipe_identities)
	_check(case, not bool(refused.get("ok", true)) and refused.get("code") == Replay.Refusal.IDENTITY_MISMATCH, "changed resolved tuning refuses")
	changed.drag_rolling -= 1.0
	changed.surge_speed_cap_m_s = 45.0
	refused = Replay.restore(serialized, progress, wrong_tuning, source_identity, recipe_identities)
	_check(case, refused.get("code") == Replay.Refusal.IDENTITY_MISMATCH, "new surge ceiling is bound even when a replay never surges")
	var original: Motor.MotorTuning = tuning[first_id]
	changed.surge_speed_cap_m_s = original.surge_speed_cap_m_s
	changed.understeer_scrub_m_s2 = original.understeer_scrub_m_s2 + 0.25
	refused = Replay.restore(serialized, progress, wrong_tuning, source_identity, recipe_identities)
	_check(case, refused.get("code") == Replay.Refusal.IDENTITY_MISMATCH, "new grip and drift coefficients are identity-bound")
	_check(case, progress.summary() == progress_before, "refusals leave committed progress unchanged")
	_check(case, Replay._tuning_identity(tuning, tuning.keys()) == tuning_before, "refusals leave original tuning unchanged")
	_check(case, record == record_before, "restore does not mutate its replay record")



func _seal(p_record: Dictionary) -> void:
	var body := p_record.duplicate(true)
	body.erase("sha256")
	p_record["sha256"] = Replay.content_digest(body)


func _case(p_name: String, p_body: Callable) -> void:
	cases_total += 1
	var before_checks := checks_total
	var before_failures := checks_failed
	p_body.call({})
	var passed := checks_failed == before_failures
	if passed:
		cases_passed += 1
	var row := {"name": p_name, "pass": passed, "checks": checks_total - before_checks, "failures": checks_failed - before_failures}
	case_results.append(row)
	print("RACE_REPLAY_LAB_CASE ", JSON.stringify(row))


func _check(case: Dictionary, condition: bool, message: String) -> void:
	checks_total += 1
	if not condition:
		checks_failed += 1
		printerr("FAIL: ", message)


func _finish() -> void:
	var summary := {
		"schema": "roadstorm.race_replay_lab.summary.v1",
		"pass": checks_failed == 0 and cases_total == cases_passed and cases_total > 0,
		"cases": cases_total, "cases_passed": cases_passed,
		"checks": checks_total, "checks_failed": checks_failed,
		"case_results": case_results,
		"limits": {
			"max_serialized_bytes": Replay.MAX_SERIALIZED_BYTES,
			"max_override_ticks": Replay.MAX_OVERRIDE_TICKS,
			"max_commands_per_tick": Replay.MAX_COMMANDS_PER_TICK,
			"max_duration_ticks": Replay.MAX_DURATION_TICKS,
		},
	}
	print("RACE_REPLAY_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", checks_total, " CHECKS_FAILED=", checks_failed)
	quit(0 if bool(summary["pass"]) else 1)
