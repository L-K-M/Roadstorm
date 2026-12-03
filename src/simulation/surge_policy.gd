class_name SurgePolicy
extends RefCounted
## Pure qualification state for one car/lap. Callers supply route-owned tags and
## committed samples; this policy never invents a turn, clock, heading or contact.

const Drift := preload("res://src/simulation/drift_phase_model.gd")

const DT := 1.0 / 60.0
const EPSILON := 1e-9
const MIN_SPEED := 12.0
const MIN_SLIP := 12.0
const MAX_SLIP := 40.0
const MIN_QUALIFYING_TIME := 0.5
const MIN_GROUNDED_TIME := 0.6
const MIN_PROGRESS := 10.0
const MIN_HEADING_CHANGE := 8.0
const IMMUNITY_PROGRESS := 10.0
const IMMUNITY_TIME := 0.5

class State extends RefCounted:
	var lap := -1
	var turn_key := ""
	var attempt_active := false
	var qualifying_time := 0.0
	var grounded_time := 0.0
	var progress := 0.0
	var last_heading := 0.0
	var heading_change := 0.0
	var clean_time := 0.0
	var clean_progress := 0.0
	var suppressed := true
	var cooldown := 0.0
	var active := false
	var granted_turns := {}
	var refusal := ""

	func duplicate_state() -> State:
		var copy := State.new()
		copy.lap = lap
		copy.turn_key = turn_key
		copy.attempt_active = attempt_active
		copy.qualifying_time = qualifying_time
		copy.grounded_time = grounded_time
		copy.progress = progress
		copy.last_heading = last_heading
		copy.heading_change = heading_change
		copy.clean_time = clean_time
		copy.clean_progress = clean_progress
		copy.suppressed = suppressed
		copy.cooldown = cooldown
		copy.active = active
		copy.refusal = refusal
		copy.granted_turns = granted_turns.duplicate()
		return copy

static func evaluate(state: State, sample: Dictionary, dt: float = DT) -> Dictionary:
	if state == null or typeof(sample) != TYPE_DICTIONARY or not _finite(dt) or dt < 0.0:
		return {"ok": false, "grant": false, "state": state, "reason": "invalid-input"}
	var next := state.duplicate_state()
	var reason := ""
	var lap := int(sample.get("lap", -1))
	var turn := str(sample.get("turn_key", ""))
	var zone := int(sample.get("zone_sign", 0))
	if lap != next.lap:
		next.lap = lap
		next.granted_turns.clear()
		next.attempt_active = false
	if turn != next.turn_key:
		next.turn_key = turn
		next.attempt_active = false
		next.qualifying_time = 0.0
		next.grounded_time = 0.0
		next.progress = 0.0
		next.heading_change = 0.0
	var grounded := bool(sample.get("grounded", false))
	var speed := _number(sample.get("speed", 0.0))
	var slip := _number(sample.get("slip_deg", 0.0))
	var drift_sign := int(sample.get("drift_sign", 0))
	var contact := bool(sample.get("contact", false))
	var reset := bool(sample.get("reset", false))
	var immunity := bool(sample.get("immunity", false))
	var phase := int(sample.get("phase", -1))
	var event := int(sample.get("event", -1))
	var forward := _number(sample.get("forward_travel", 0.0))
	var valid_travel := bool(sample.get("valid_travel", true))
	var heading := _number(sample.get("course_heading", 0.0))
	if contact or reset:
		next.attempt_active = false
		next.suppressed = true
		next.clean_time = 0.0
		next.clean_progress = 0.0
	if next.suppressed:
		if valid_travel and forward > 0.0 and not contact and not reset:
			next.clean_progress += forward
		if grounded and not contact and not reset:
			next.clean_time += dt
		if next.clean_progress + EPSILON >= IMMUNITY_PROGRESS and next.clean_time + EPSILON >= IMMUNITY_TIME:
			next.suppressed = false
			next.clean_progress = 0.0
			next.clean_time = 0.0
	next.cooldown = maxf(0.0, next.cooldown - dt)
	var legal_zone := lap >= 0 and absi(zone) == 1 and not turn.is_empty() and zone == drift_sign
	var safe_sample := grounded and valid_travel and not contact and not reset and not immunity and not next.suppressed
	var eligible := safe_sample and legal_zone and phase == Drift.Phase.SUSTAINED \
		and speed + EPSILON >= MIN_SPEED and slip * zone >= MIN_SLIP - EPSILON \
		and absf(slip) <= MAX_SLIP + EPSILON and forward > 0.0
	var clean_exit := safe_sample and legal_zone and event == Drift.Event.STEERING_UNWIND_RECOVERY
	if eligible:
		if not next.attempt_active:
			next.attempt_active = true
			next.qualifying_time = 0.0
			next.grounded_time = 0.0
			next.progress = 0.0
			next.last_heading = heading
			next.heading_change = 0.0
		next.qualifying_time += dt
		next.progress += forward
	if next.attempt_active and (eligible or clean_exit):
		next.grounded_time += dt
		next.heading_change += wrapf(heading - next.last_heading, -180.0, 180.0)
		next.last_heading = heading
	if clean_exit and next.attempt_active:
		if next.qualifying_time + EPSILON < MIN_QUALIFYING_TIME:
			reason = "qualifying-time"
		elif next.grounded_time + EPSILON < MIN_GROUNDED_TIME:
			reason = "grounded-time"
		elif next.progress + EPSILON < MIN_PROGRESS:
			reason = "progress"
		elif next.heading_change * zone + EPSILON < MIN_HEADING_CHANGE:
			reason = "heading-change"
		elif next.active:
			reason = "active"
		elif next.cooldown > EPSILON:
			reason = "cooldown"
		elif next.suppressed or immunity:
			reason = "suppressed"
		else:
			var key := "%d:%s" % [lap, turn]
			if next.granted_turns.has(key):
				reason = "turn-already-granted"
			else:
				next.granted_turns[key] = true
				next.active = true
				next.cooldown = 2.0
				reason = "granted"
		next.attempt_active = false
	elif not eligible and not clean_exit:
		next.attempt_active = false
	next.refusal = reason
	return {"ok": true, "grant": reason == "granted", "state": next, "reason": reason,
		"qualifying": eligible}

static func _finite(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) \
		and not is_nan(float(value)) and not is_inf(float(value))

static func _number(value: Variant) -> float:
	return float(value) if _finite(value) else 0.0
