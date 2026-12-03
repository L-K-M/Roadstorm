extends SceneTree
## Focused deterministic checks; see README.md for fixture provenance.

const Fixture := preload("res://tools/arcade_rush_lab/fixture.gd")
const TimerCode := preload("res://src/modes/arcade_rush_timer.gd")

class CrossingLike extends RefCounted:
	var gate_index := 0
	var crossing_time_us := 0

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_budget_rounding()
	_exact_expiry_boundaries()
	_multiple_crossings_in_one_tick()
	_rejected_samples()
	_pause_reset_and_terminal()
	_reference_refusals()
	_boundary_and_binding_controls()
	print("ARCADE_RUSH_LAB_SUMMARY ", JSON.stringify({
		"schema": "roadstorm.arcade_rush_lab.v1",
		"pass": _failures.is_empty(),
		"checks": _checks,
		"failed": _failures.size(),
		"failures": _failures,
	}))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check(p_condition: bool, p_label: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_label)
		printerr("FAIL: " + p_label)


func _budget_rounding() -> void:
	for difficulty in Fixture.EXPECTED_MS:
		var timer := Fixture.make_timer(difficulty)
		_check(timer.budgets_ms == Fixture.EXPECTED_MS[difficulty], difficulty + " exact millisecond budgets")
		_check(TimerCode.CREDITS == 0, difficulty + " grants zero credits")
		_check(timer.snapshot()["reference_revision"] == Fixture.REFERENCE["revision"], difficulty + " revision retained")
	# 1.20 * 1.0 s + 0.0005 s = 1200.5 ms -> 1201 ms (half-up).
	var config: Dictionary = Fixture.CONFIG.duplicate(true)
	var reference: Dictionary = Fixture.REFERENCE.duplicate(true)
	reference["binding"] = config.duplicate(true)
	reference["sector_us"] = [1_000_000, 1_000_000, 1_000_000, 1_000_000]
	reference["mistake_margin_us"] = [500, 0, 0, 0]
	var rounded := TimerCode.from_dictionary(config, reference)
	_check(rounded["ok"] and rounded["timer"].budgets_ms[0] == 1201, "exact half-millisecond rounds up")


func _exact_expiry_boundaries() -> void:
	for difficulty in Fixture.EXPECTED_MS:
		var budgets: Array = Fixture.EXPECTED_MS[difficulty]
		var total_us := 0
		for value in budgets:
			total_us += value * 1000
		var exact := Fixture.make_timer(difficulty)
		var elapsed := 0
		for gate in range(3):
			elapsed += budgets[gate] * 1000
			_check(exact.consume_tick([Fixture.crossing(gate, elapsed)], elapsed)["state"] == "running",
				difficulty + " intermediate exact expiry gate %d" % gate)
		var finished := exact.consume_tick([Fixture.crossing(3, total_us)], total_us)
		_check(finished["state"] == "succeeded" and finished["accepted_gates"] == [0, 1, 2, 3],
			difficulty + " finish succeeds exactly at expiry")
		_check(finished["clock_us"] == total_us, difficulty + " finish keeps crossing clock")
		for late_gate in range(4):
			var late := Fixture.make_timer(difficulty)
			var late_elapsed := 0
			for gate in range(late_gate):
				late_elapsed += budgets[gate] * 1000
				late.consume_tick([Fixture.crossing(gate, late_elapsed)], late_elapsed)
			late_elapsed += budgets[late_gate] * 1000 + 1
			var failed := late.consume_tick([Fixture.crossing(late_gate, late_elapsed)], late_elapsed)
			_check(failed["state"] == "failed" and failed["accepted_gates"].size() == late_gate,
				difficulty + " one microsecond late gate %d fails" % late_gate)
			_check(not failed["accepted_gates"].has(late_gate), difficulty + " late gate not awarded %d" % late_gate)
		var idle := Fixture.make_timer(difficulty)
		_check(idle.consume_tick([], budgets[0] * 1000 + 1)["state"] == "failed",
			difficulty + " clock past expiry without finish fails")


func _multiple_crossings_in_one_tick() -> void:
	var timer := Fixture.make_timer()
	var budgets: Array[int] = timer.budgets_ms
	var total := 0
	for value in budgets:
		total += value * 1000
	var samples := [
		Fixture.crossing(0, budgets[0] * 1000),
		Fixture.crossing(1, budgets[0] * 1000),
		Fixture.crossing(2, budgets[0] * 1000 + 1),
		Fixture.crossing(3, total),
	]
	var result := timer.consume_tick(samples, total + 16_666)
	_check(result["state"] == "succeeded" and result["accepted_gates"] == [0, 1, 2, 3],
		"ordered multiple crossings in one tick are all awarded once")
	_check(result["rejected"].is_empty(), "ordered same-tick crossings have no rejection")
	_check(result["clock_us"] == total, "finish crossing clock beats later tick end")
	var finish_after_late_gate := Fixture.make_timer()
	var other := finish_after_late_gate.consume_tick([
		Fixture.crossing(0, budgets[0] * 1000 + 1),
		Fixture.crossing(3, total),
	], total)
	_check(other["state"] == "failed" and other["accepted_gates"].is_empty(),
		"later finish cannot rescue expired intermediate crossing")


func _rejected_samples() -> void:
	var reversed := Fixture.make_timer()
	var out := reversed.consume_tick([
		Fixture.crossing(0, 20), Fixture.crossing(1, 10), Fixture.crossing(2, 5),
	], 20)
	_check(out["accepted_gates"] == [0] and out["rejected"].size() == 2,
		"reversed-time samples are rejected after a valid crossing")
	_check(out["rejected"][0]["code"] == "reversed" and out["rejected"][1]["code"] == "reversed",
		"rejection codes identify ordering errors")
	var duplicates := Fixture.make_timer()
	var duplicate_result := duplicates.consume_tick([
		Fixture.crossing(0, 1000), Fixture.crossing(0, 1000), Fixture.crossing(1, 1000),
	], 1000)
	_check(duplicate_result["accepted_gates"] == [0, 1], "duplicate gate cannot double award")
	_check(duplicate_result["rejected"].size() == 1 and duplicate_result["rejected"][0]["code"] == "duplicate",
		"duplicate sample is visible")
	_check(duplicate_result["deadline_us"] == (1201 + 2401 + 3601) * 1000, "duplicate did not extend deadline")
	var skip := Fixture.make_timer()
	var skipped := skip.consume_tick([Fixture.crossing(2, 10)], 10)
	var recovered := skip.consume_tick([Fixture.crossing(0, 10), Fixture.crossing(1, 10)], 10)
	_check(skipped["rejected"][0]["code"] == "skipped" and recovered["accepted_gates"] == [0, 1],
		"skipped gate is ignored without poisoning later ordered crossings")
	var malformed := Fixture.make_timer()
	var bad := malformed.consume_tick([
		null, {}, {"gate_index": "0", "crossing_time_us": 0},
		Fixture.crossing(0, -1), Fixture.crossing(0, 11), {"gate_index": 0, "crossing_time_us": 0.5},
	], 10)
	_check(bad["rejected"].size() == 6 and bad["accepted_gates"].is_empty(),
		"malformed, missing-time, future-time and float-time samples ignored")
	var object_timer := Fixture.make_timer()
	var object_crossing := CrossingLike.new()
	var object_result := object_timer.consume_tick([object_crossing], 0)
	_check(object_result["accepted_gates"] == [0], "GateCrossing-shaped object is accepted")
	var bad_tick := malformed.consume_tick([], 9)
	_check(not bad_tick["ok"] and bad_tick["clock_us"] == 10 and bad_tick["code"] == "bad_tick_time",
		"backwards tick refused without clock mutation")


func _pause_reset_and_terminal() -> void:
	var timer := Fixture.make_timer()
	timer.consume_tick([], 5000)
	_check(timer.set_paused(true)["paused"], "pause enters frozen state")
	var ignored := timer.consume_tick([Fixture.crossing(0, 6000)], 6000)
	_check(ignored["paused"] and ignored["accepted_gates"].is_empty()
		and ignored["rejected"][0]["code"] == "paused", "paused crossings cannot award")
	_check(timer.consume_tick([], 6000)["clock_us"] == 5000, "paused ordinary clock remains frozen")
	_check(ignored["clock_us"] == 5000, "paused tick cannot advance the timer clock")
	timer.set_paused(false)
	var reset := timer.consume_tick([Fixture.crossing(0, 5000, 1)], 21_667)
	_check(reset["accepted_gates"].is_empty() and reset["rejected"][0]["code"] == "non_travel",
		"reset/correction motion cannot manufacture a crossing")
	_check(reset["clock_us"] == 21_667 and reset["deadline_us"] == 1_201_000,
		"reset tick consumes ordinary time and adds no budget")
	var complete := Fixture.make_timer()
	var budgets: Array[int] = complete.budgets_ms
	var total := 0
	for value in budgets:
		total += value * 1000
	complete.consume_tick([
		Fixture.crossing(0, 0), Fixture.crossing(1, 0),
		Fixture.crossing(2, 0), Fixture.crossing(3, total),
	], total + 99)
	var terminal := complete.snapshot()
	_check(complete.consume_tick([Fixture.crossing(3, total + 100)], total + 100) == terminal,
		"success terminal snapshot is stable")
	_check(complete.set_paused(true) == terminal and TimerCode.CREDITS == 0,
		"terminal pause is stable and credits remain zero")
	var failed := Fixture.make_timer()
	failed.consume_tick([], 1_201_001)
	var failed_terminal := failed.snapshot()
	_check(failed.consume_tick([Fixture.crossing(3, 0)], 1_201_002) == failed_terminal,
		"failure terminal snapshot is stable")


func _reference_refusals() -> void:
	var config: Dictionary = Fixture.CONFIG.duplicate(true)
	var valid: Dictionary = Fixture.REFERENCE.duplicate(true)
	_check(TimerCode.from_dictionary(config, valid)["ok"], "valid synthetic reference accepted")
	for field in TimerCode.BINDING_FIELDS:
		var mismatch: Dictionary = valid.duplicate(true)
		mismatch["binding"] = config.duplicate(true)
		if field == "laps":
			mismatch["binding"][field] = 99
		else:
			mismatch["binding"][field] = "different"
		var checked := TimerCode.from_dictionary(config, mismatch)
		_check(not checked["ok"] and checked["code"] in ["bad_binding", "binding_mismatch"],
			"reference binding mismatch rejected at " + field)
	var missing_revision: Dictionary = valid.duplicate(true)
	missing_revision.erase("revision")
	_check(TimerCode.from_dictionary(config, missing_revision)["code"] == "bad_reference_revision",
		"missing revision rejected")
	var floats: Dictionary = valid.duplicate(true)
	floats["sector_us"] = [1.0, 2.0, 3.0, 4.0]
	_check(TimerCode.from_dictionary(config, floats)["code"] == "bad_sectors", "float microseconds rejected")
	var negative_margin: Dictionary = valid.duplicate(true)
	negative_margin["mistake_margin_us"] = [-1, 0, 0, 0]
	_check(TimerCode.from_dictionary(config, negative_margin)["code"] == "bad_margins", "negative margin rejected")
	var wrong_start: Dictionary = config.duplicate(true)
	wrong_start["start"] = "rolling"
	_check(TimerCode.from_dictionary(wrong_start, valid)["code"] == "bad_binding", "rolling start rejected")


func _boundary_and_binding_controls() -> void:
	var timer := Fixture.make_timer()
	var exact := timer.deadline_us
	var expired := timer.consume_tick([], exact)
	_check(expired["state"] == "failed" and expired["clock_us"] == exact, "zero without a valid crossing expires in that tick")
	var stable := timer.consume_tick([], exact - 1)
	_check(stable == timer.snapshot(), "terminal state ignores obsolete input")

	var capped := Fixture.make_timer()
	var invalid: Array = []
	invalid.resize(17)
	var excessive := capped.consume_tick(invalid, 10)
	_check(excessive.get("code") == "too_many_crossings" and capped.clock_us == 0, "excess samples refuse atomically")
	var reversed := Fixture.crossing(0, 1)
	reversed["forward"] = false
	_check(capped.consume_tick([reversed], 2)["accepted_gates"].is_empty(), "an unrecognized reversed crossing record cannot award")

	var config: Dictionary = Fixture.CONFIG.duplicate(true)
	var reference: Dictionary = Fixture.REFERENCE.duplicate(true)
	config["assists"] = "stable"
	reference["binding"] = config.duplicate(true)
	_check(TimerCode.from_dictionary(config, reference).get("ok", false), "an exact non-Standard assist binding is accepted")
	reference["sector_us"] = [1, 1, 1, 1]
	reference["mistake_margin_us"] = [0, 0, 0, 0]
	_check(TimerCode.from_dictionary(config, reference).get("code") == "bad_budget", "rounded zero budgets are refused")
