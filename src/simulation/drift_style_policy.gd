class_name DriftStylePolicy
extends RefCounted
## Deterministic solo-race style accrual over committed SurgePolicy samples.
##
## Eligibility, qualification, contact/reset/immunity recovery and clean-exit
## semantics remain owned by SurgePolicy. This adapter only decides when a
## qualified attempt earns integer points. It never grants surge, changes motor
## input, discovers route zones, reads a clock or writes progression.

const Surge := preload("res://src/simulation/surge_policy.gd")
const RULE_REVISION := "roadstorm.drift_style.v1"
const POINTS_PER_TICK := 1
const TICKS_PER_POINT := 3
const POINTS_PER_SECOND := 60 / TICKS_PER_POINT * POINTS_PER_TICK
const TURN_LAP_CAP := 80

class State extends RefCounted:
	var eligibility := Surge.State.new()
	var points_by_turn_lap := {}
	var qualified := false
	var accrual_ticks := 0

	func duplicate_state() -> State:
		var copy := State.new()
		copy.eligibility = eligibility.duplicate_state()
		copy.points_by_turn_lap = points_by_turn_lap.duplicate()
		copy.qualified = qualified
		copy.accrual_ticks = accrual_ticks
		return copy

static func evaluate(state: State, sample: Dictionary, dt: float = Surge.DT) -> Dictionary:
	if state == null or not _valid_sample(sample) or not _finite(dt) \
			or absf(dt - Surge.DT) > 1e-9:
		return {"ok": false, "points_delta": 0, "state": state, "reason": "invalid-input"}
	var next := state.duplicate_state()
	var lap := int(sample["lap"])
	var turn := str(sample["turn_key"])
	if turn != next.eligibility.turn_key or lap != next.eligibility.lap:
		next.qualified = false
		next.accrual_ticks = 0
	var decision := Surge.evaluate(next.eligibility, sample, dt)
	if not bool(decision.get("ok", false)):
		return {"ok": false, "points_delta": 0, "state": state, "reason": "invalid-input"}
	next.eligibility = decision.state
	var key := "%d:%s" % [lap, turn]
	var qualified := next.eligibility.attempt_active \
		and next.eligibility.qualifying_time + Surge.EPSILON >= Surge.MIN_QUALIFYING_TIME \
		and next.eligibility.grounded_time + Surge.EPSILON >= Surge.MIN_GROUNDED_TIME \
		and next.eligibility.progress + Surge.EPSILON >= Surge.MIN_PROGRESS \
		and next.eligibility.heading_change * int(sample["zone_sign"]) + Surge.EPSILON \
			>= Surge.MIN_HEADING_CHANGE
	if not qualified:
		next.qualified = false
		next.accrual_ticks = 0
	var delta := 0
	# Qualification is measured on the committed sample. Earning begins on the
	# next eligible tick, so a 0.6 s attempt does not retroactively earn 0.5 s.
	if qualified and next.qualified:
		next.accrual_ticks += 1
		if next.accrual_ticks >= TICKS_PER_POINT:
			next.accrual_ticks = 0
			var previous := int(next.points_by_turn_lap.get(key, 0))
			delta = mini(POINTS_PER_TICK, TURN_LAP_CAP - previous)
			if delta > 0:
				next.points_by_turn_lap[key] = previous + delta
	next.qualified = qualified
	return {"ok": true, "points_delta": delta, "state": next,
		"qualified": qualified, "rule_revision": RULE_REVISION}

static func total_points(state: State) -> int:
	if state == null:
		return -1
	var total := 0
	for key in state.points_by_turn_lap:
		total += int(state.points_by_turn_lap[key])
	return total

static func _finite(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) \
		and not is_nan(float(value)) and not is_inf(float(value))

static func _valid_sample(sample: Variant) -> bool:
	if typeof(sample) != TYPE_DICTIONARY:
		return false
	for key in ["lap", "zone_sign", "speed", "slip_deg", "forward_travel", "course_heading"]:
		if not _finite(sample.get(key)):
			return false
	for key in ["lap", "zone_sign", "drift_sign", "phase", "event"]:
		if typeof(sample.get(key)) != TYPE_INT:
			return false
	if typeof(sample.get("turn_key")) != TYPE_STRING:
		return false
	for key in ["grounded", "contact", "reset", "immunity", "valid_travel"]:
		if typeof(sample.get(key)) != TYPE_BOOL:
			return false
	return true
