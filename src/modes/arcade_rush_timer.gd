class_name ArcadeRushTimer
extends RefCounted
## Deterministic Arcade Rush checkpoint clock. No scene, persistence, rewards,
## physics or reference-data generation belongs here.
##
## J58 passes RaceRouteMotion.GateCrossing records from legal TRAVEL sweeps, in
## nondecreasing crossing_time_us order, plus the race clock at tick end. Times
## are absolute race microseconds, matching RaceRouteMotion.AcceptedSegment.
## Resets produce no GateCrossing and ordinary race time still advances. Pause
## is represented by a frozen race clock; paused ticks cannot award a crossing.

const SCHEMA := "roadstorm.arcade_rush_timer.v1"
const REFERENCE_SCHEMA := "roadstorm.arcade_rush_reference.v1"
const US_PER_MS := 1_000
const MAX_CROSSING_SAMPLES := 16
const MAX_SECTOR_US := 3_600_000_000
const FACTOR_HUNDREDTHS := {"rookie": 120, "racer": 110, "expert": 102}
const DIFFICULTIES := ["rookie", "racer", "expert"]
const BINDING_FIELDS := [
	"mode", "course_id", "car_id", "laps", "configuration", "difficulty", "start", "assists",
	"engine_revision", "handling_revision", "course_revision", "reference_driver_revision",
]

enum State {
	RUNNING,
	SUCCEEDED,
	FAILED,
}

enum Rejection {
	OK,
	MALFORMED,
	NON_TRAVEL,
	PAUSED,
	REVERSED,
	OUTSIDE_TICK,
	DUPLICATE,
	SKIPPED,
	EXPIRED,
}

const REJECTION_NAMES := [
	"ok", "malformed", "non_travel", "paused", "reversed", "outside_tick",
	"duplicate", "skipped", "expired",
]

var state: State = State.RUNNING
var difficulty := ""
var budgets_ms: Array[int] = []
var reference_revision := ""
var reference_binding: Dictionary = {}
var clock_us := 0
var next_gate_index := 0
var deadline_us := 0
const CREDITS := 0
var paused := false
var accepted_gates: Array[int] = []


## p_config supplies mode/course/car/laps/configuration/difficulty. p_reference
## is an explicit measured record, never synthesized here. Its sector_us and
## mistake_margin_us arrays contain four positive/nonnegative integer durations.
## Returns {ok, timer, code, error}; invalid input never constructs a timer.
static func from_dictionary(p_config: Variant, p_reference: Variant) -> Dictionary:
	if typeof(p_config) != TYPE_DICTIONARY or typeof(p_reference) != TYPE_DICTIONARY:
		return _refusal("bad_type", "config and reference must be dictionaries")
	var config: Dictionary = p_config
	var reference_record: Dictionary = p_reference
	if str(config.get("mode", "")) != "arcade_rush":
		return _refusal("bad_mode", "Arcade Rush timer requires mode arcade_rush")
	if str(config.get("configuration", "")) != "stock":
		return _refusal("bad_configuration", "Arcade Rush requires stock configuration")
	if config.get("laps", null) != 1 or typeof(config.get("laps")) != TYPE_INT:
		return _refusal("bad_laps", "Arcade Rush requires exactly one lap")
	if config.get("start") != "standing":
		return _refusal("bad_binding", "Arcade Rush requires a standing start")
	var difficulty_name := str(config.get("difficulty", ""))
	if difficulty_name not in DIFFICULTIES:
		return _refusal("bad_difficulty", "difficulty must be rookie, racer or expert")
	if str(reference_record.get("schema", "")) != REFERENCE_SCHEMA:
		return _refusal("bad_reference_schema", "unrecognized reference schema")
	var revision: Variant = reference_record.get("revision")
	if not revision is String or revision.is_empty() or revision.length() > 200:
		return _refusal("bad_reference_revision", "explicit reference revision is required")
	var provenance: Variant = reference_record.get("provenance")
	if not provenance is String or provenance.is_empty() or provenance.length() > 500:
		return _refusal("bad_provenance", "reference provenance is required")
	var binding: Variant = reference_record.get("binding")
	if typeof(binding) != TYPE_DICTIONARY or not _binding_valid(binding):
		return _refusal("bad_binding", "reference has an incomplete or malformed config binding")
	for key in BINDING_FIELDS:
		if binding[key] != config.get(key, null):
			return _refusal("binding_mismatch", "reference binding differs at " + key)
	if not _duration_array_valid(reference_record.get("sector_us"), true):
		return _refusal("bad_sectors", "sector_us must contain four positive integer microseconds")
	if not _duration_array_valid(reference_record.get("mistake_margin_us"), false):
		return _refusal("bad_margins", "mistake_margin_us must contain four nonnegative integer microseconds")

	var timer := new()
	timer.difficulty = difficulty_name
	timer.reference_revision = revision
	timer.reference_binding = binding.duplicate(true)
	var factor: int = FACTOR_HUNDREDTHS[difficulty_name]
	var sectors: Array = reference_record["sector_us"]
	var margins: Array = reference_record["mistake_margin_us"]
	for index in range(4):
		# Exact integer round-half-up: (factor/100 * reference_us + margin_us) / 1000.
		var numerator := factor * int(sectors[index]) + 100 * int(margins[index])
		@warning_ignore("integer_division")
		var budget_ms := (numerator + 50_000) / 100_000
		if budget_ms <= 0:
			return _refusal("bad_budget", "Each sector must round to at least one millisecond.")
		timer.budgets_ms.append(budget_ms)
	timer.deadline_us = timer.budgets_ms[0] * US_PER_MS
	return {"ok": true, "timer": timer}


## Process one 60 Hz tick. crossing records may be GateCrossing objects or
## dictionaries with gate_index/crossing_time_us and optional motion_kind.
## Out-of-order times, duplicate/skipped/malformed samples are visibly rejected
## in the returned `rejected` list and never award. An invalid tick is refused
## without mutating the clock. Terminal snapshots are stable under later calls.
func consume_tick(p_crossings: Array, p_tick_end_us: int) -> Dictionary:
	if state != State.RUNNING:
		return snapshot()
	if p_tick_end_us < clock_us:
		return _tick_refusal("bad_tick_time", "Tick end precedes the race clock.")
	if p_crossings.size() > MAX_CROSSING_SAMPLES:
		return _tick_refusal("too_many_crossings", "Crossing sample count exceeds the limit.")
	var rejected: Array[Dictionary] = []
	if paused:
		for index in range(p_crossings.size()):
			rejected.append(_rejection(index, Rejection.PAUSED, "Timer is paused."))
		return snapshot(rejected)

	var start_us := clock_us
	for index in range(p_crossings.size()):
		var raw: Variant = p_crossings[index]
		var gate := -1
		var time_us := -1
		var motion_kind := 0 # RaceRouteMotion.MotionKind.TRAVEL; bare crossings imply it.
		if raw is Dictionary:
			var sample: Dictionary = raw
			if sample.keys().any(func(key: Variant) -> bool: return key not in ["gate_index", "crossing_time_us", "motion_kind"]):
				rejected.append(_rejection(index, Rejection.MALFORMED, "Unrecognized timing sample field."))
				continue
			if typeof(sample.get("gate_index")) != TYPE_INT or typeof(sample.get("crossing_time_us")) != TYPE_INT:
				rejected.append(_rejection(index, Rejection.MALFORMED, "gate_index and crossing_time_us must be integers"))
				continue
			gate = sample["gate_index"]
			time_us = sample["crossing_time_us"]
			if sample.has("motion_kind"):
				if typeof(sample["motion_kind"]) != TYPE_INT:
					rejected.append(_rejection(index, Rejection.MALFORMED, "motion_kind must be an integer"))
					continue
				motion_kind = sample["motion_kind"]
		elif raw is Object and "gate_index" in raw and "crossing_time_us" in raw:
			if typeof(raw.gate_index) != TYPE_INT or typeof(raw.crossing_time_us) != TYPE_INT:
				rejected.append(_rejection(index, Rejection.MALFORMED, "gate_index and crossing_time_us must be integers"))
				continue
			gate = raw.gate_index
			time_us = raw.crossing_time_us
		else:
			rejected.append(_rejection(index, Rejection.MALFORMED, "sample must be a GateCrossing or dictionary"))
			continue
		if motion_kind != 0:
			rejected.append(_rejection(index, Rejection.NON_TRAVEL, "only legal TRAVEL crossings count"))
			continue
		if time_us < start_us or time_us > p_tick_end_us:
			rejected.append(_rejection(index, Rejection.OUTSIDE_TICK, "crossing lies outside this tick"))
			continue
		if time_us < clock_us:
			rejected.append(_rejection(index, Rejection.REVERSED, "crossing time moved backwards"))
			continue
		if gate < next_gate_index:
			rejected.append(_rejection(index, Rejection.DUPLICATE, "gate was already awarded or repeated"))
			continue
		if gate > next_gate_index:
			rejected.append(_rejection(index, Rejection.SKIPPED, "expected gate %d" % next_gate_index))
			continue
		if time_us > deadline_us:
			state = State.FAILED
			clock_us = deadline_us
			rejected.append(_rejection(index, Rejection.EXPIRED, "Timing gate crossed after expiry."))
			break
		clock_us = time_us
		accepted_gates.append(gate)
		next_gate_index += 1
		if gate == 3:
			state = State.SUCCEEDED
			break
		deadline_us += budgets_ms[next_gate_index] * US_PER_MS

	if state == State.RUNNING:
		clock_us = mini(p_tick_end_us, deadline_us)
		if clock_us == deadline_us:
			state = State.FAILED
	return snapshot(rejected)



func set_paused(p_paused: bool) -> Dictionary:
	if typeof(p_paused) != TYPE_BOOL:
		return _tick_refusal("bad_pause", "pause value must be boolean")
	if state != State.RUNNING:
		return snapshot()
	paused = p_paused
	return snapshot()


func snapshot(rejected: Array[Dictionary] = []) -> Dictionary:
	return {
		"schema": SCHEMA,
		"state": "running" if state == State.RUNNING else ("succeeded" if state == State.SUCCEEDED else "failed"),
		"paused": paused,
		"difficulty": difficulty,
		"budgets_ms": budgets_ms.duplicate(),
		"reference_revision": reference_revision,
		"reference_binding": reference_binding.duplicate(true),
		"clock_us": clock_us,
		"next_gate_index": next_gate_index,
		"deadline_us": deadline_us,
		"accepted_gates": accepted_gates.duplicate(),
		"rejected": rejected,
		"credits": CREDITS,
	}


func state_name() -> String:
	if state == State.SUCCEEDED:
		return "succeeded"
	if state == State.FAILED:
		return "failed"
	return "running"


static func _rejection(p_index: int, p_code: Rejection, p_detail: String) -> Dictionary:
	return {"sample_index": p_index, "code": REJECTION_NAMES[p_code], "detail": p_detail}


static func _binding_valid(p_binding: Dictionary) -> bool:
	if p_binding.size() != BINDING_FIELDS.size():
		return false
	for key in BINDING_FIELDS:
		if not p_binding.has(key):
			return false
		if key == "laps":
			if typeof(p_binding[key]) != TYPE_INT:
				return false
		elif typeof(p_binding[key]) != TYPE_STRING or p_binding[key].is_empty() or p_binding[key].length() > 200:
			return false
	return true


static func _duration_array_valid(p_value: Variant, p_positive: bool) -> bool:
	if typeof(p_value) != TYPE_ARRAY or p_value.size() != 4:
		return false
	for value in p_value:
		if typeof(value) != TYPE_INT or value < 0 or value > MAX_SECTOR_US:
			return false
		if p_positive and value == 0:
			return false
	return true


func _tick_refusal(p_code: String, p_error: String) -> Dictionary:
	var result := snapshot()
	result["ok"] = false
	result["code"] = p_code
	result["error"] = p_error
	return result


static func _refusal(p_code: String, p_error: String) -> Dictionary:
	return {"ok": false, "code": p_code, "error": p_error}
