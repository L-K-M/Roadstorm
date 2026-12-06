class_name CourseSpectacleState
extends RefCounted

## Shared, simulation-owned state of a course's authored spectacles.
##
## GAME_DESIGN "Courses": spectacles are scenery, never collision hazards. The
## simulation owns their state and cameras only render it, so one instance
## exists per race world. RaceWorld advances it once per committed simulation
## tick; the world's spectacle visuals read it, and every split-screen camera
## renders those same nodes. Nothing here knows about cameras.
##
## Pure and deterministic: no nodes, files, wall clock, RNG or physics. The
## clock counts committed simulation ticks since the attempt began (countdown
## ticks included), so identical tick inputs give identical timelines. Reading
## (`sample`, `snapshot`) never changes state.
##
## Inputs, one `CarSample` per participant per tick: human or AI, racing (an
## active participant in a running race), committed lap, valid in-lap route
## progress and recovery generation. A changed recovery generation marks a reset
## or recovery on that tick.
##
## Valid zone entry. A human, racing car whose valid route position moves
## forward across `trigger_from_s` on a tick without a reset. Positions compare
## as (lap, in-lap progress): in the same lap progress crosses the boundary; on
## a lap advance the new lap's progress has reached it. AI cars never enter,
## and a reset is never an entry even if it lands inside the zone.
##
## Modes, from the J35 `CourseScenerySource.Resolution` spectacle records:
## - continuous: phase = (race clock / period_s) mod 1. Cars are not read.
## - zone_event: each human may request once per lap with a valid entry. A
##   request starts a run when the subject is idle and ready; it joins (coalesces
##   into) a run that started at most `COALESCE_WINDOW_S` before; otherwise it
##   becomes the one queued replay, or merges into the replay already queued. A
##   queued replay starts as soon as the current run has completed and
##   `cooldown_s` has passed since its start, so a trailing human's request is
##   always served by exactly one run start and never dropped.
## - tracking: a valid human entry engages an idle subject. While engaged its
##   target is the leading human (furthest by lap then progress, ties by
##   participant ID) currently inside its range. With no human in range it holds
##   its last target for `cooldown_s`, retargeting if a human returns, then
##   releases. Trailing humans become the target once those ahead leave the
##   range; requests made while engaged coalesce into the engagement.
##
## Labelled choices where the design text is silent (owner-reversible):
## - Cooldown is measured from a run's start; a replay needs both completion
##   and cooldown ("after completion/cooldown").
## - Coalescing joins requests to a run that is still playing and started at
##   most 2 s earlier, so no request is folded into a run that already ended.
## - A tracking subject's zone is its range; its trigger zone only engages it.
## - The clock includes countdown ticks, so continuous subjects move on the
##   grid. It stops while the race is paused or finished, because no committed
##   ticks happen then.

const Scenery := preload("res://src/course/course_scenery_source.gd")

const SCHEMA := "roadstorm.course_spectacle_state.v1"
const COALESCE_WINDOW_S := Scenery.SPECTACLE_COALESCE_WINDOW_S
const MAX_QUEUED_REPLAYS := Scenery.SPECTACLE_MAX_QUEUED_REPLAYS
## Recent timeline events kept for inspection. The running digest covers every
## event ever recorded, so the bound never weakens determinism checks.
const MAX_TIMELINE_EVENTS := 512

enum Mode { CONTINUOUS, ZONE_EVENT, TRACKING }

const MODE_NAMES := {
	Scenery.MODE_CONTINUOUS: Mode.CONTINUOUS,
	Scenery.MODE_ZONE_EVENT: Mode.ZONE_EVENT,
	Scenery.MODE_TRACKING: Mode.TRACKING,
}

## Timeline event names.
const EVENT_START := "start"
const EVENT_COALESCE := "coalesce"
const EVENT_QUEUE := "queue"
const EVENT_MERGE := "merge"
const EVENT_REPLAY := "replay"
const EVENT_COMPLETE := "complete"
const EVENT_ENGAGE := "engage"
const EVENT_TARGET := "target"
const EVENT_HOLD := "hold"
const EVENT_RELEASE := "release"


## One participant's committed state for one tick. RaceWorld fills these from
## RaceState and the runtime recovery counter; tests build them directly.
class CarSample extends RefCounted:
	var participant_id := ""
	var is_human := false
	var racing := false
	var lap := 0
	var progress_m := 0.0
	var recovery_generation := 0

	static func make(p_id: String, p_is_human: bool, p_racing: bool, p_lap: int, p_progress_m: float,
			p_recovery_generation: int = 0) -> CarSample:
		var sample := CarSample.new()
		sample.participant_id = p_id
		sample.is_human = p_is_human
		sample.racing = p_racing
		sample.lap = p_lap
		sample.progress_m = p_progress_m
		sample.recovery_generation = p_recovery_generation
		return sample


## Static configuration and runtime state of one spectacle.
class _Subject extends RefCounted:
	var spectacle_id := ""
	var kind := ""
	var mode: int = Mode.CONTINUOUS
	var from_s := 0.0
	var to_s := 0.0
	var trigger_from_s := 0.0
	var trigger_to_s := 0.0
	var period_s := 0.0
	var cooldown_ticks := 0
	var duration_ticks := 0
	# Runtime.
	var run_index := 0
	var start_tick := -1
	var running := false
	var queued := false
	var last_request_lap: Dictionary = {}
	var target_id := ""
	var target_lap := 0
	var target_progress_m := 0.0
	var hold_until_tick := -1

	func has_trigger() -> bool:
		return mode != Mode.CONTINUOUS

	func clear_runtime() -> void:
		run_index = 0
		start_tick = -1
		running = false
		queued = false
		last_request_lap.clear()
		target_id = ""
		target_lap = 0
		target_progress_m = 0.0
		hold_until_tick = -1


## Last committed position of one participant, for crossing detection.
class _CarMemory extends RefCounted:
	var lap := 0
	var progress_m := 0.0
	var recovery_generation := 0


var _tick_rate_hz := 60.0
var _coalesce_ticks := 0
var _tick := 0
var _subjects: Array[_Subject] = []
var _index_by_id: Dictionary = {}
var _cars: Dictionary = {}
var _timeline: Array[Dictionary] = []
var _events_total := 0
var _timeline_sha256 := ""


## Builds the state from `Resolution.to_dictionary()["spectacles"]`. Every
## record is checked here even though the resolver validated it, because this
## is the runtime entry point: a malformed record is refused, never guessed.
static func build(p_spectacles: Variant, p_tick_rate_hz: float) -> Dictionary:
	if not is_finite(p_tick_rate_hz) or p_tick_rate_hz <= 0.0:
		return _refuse("tick rate must be a positive finite number")
	if not p_spectacles is Array:
		return _refuse("spectacles must be an array of resolved records")
	var state := CourseSpectacleState.new()
	state._tick_rate_hz = p_tick_rate_hz
	state._coalesce_ticks = state._seconds_to_ticks(COALESCE_WINDOW_S)
	for index in range((p_spectacles as Array).size()):
		var record: Variant = (p_spectacles as Array)[index]
		var path := "spectacles[%d]" % index
		if not record is Dictionary:
			return _refuse(path + " is not a record")
		var made := state._subject_from(record as Dictionary, path)
		if not bool(made["ok"]):
			return made
		var subject: _Subject = made["subject"]
		if state._index_by_id.has(subject.spectacle_id):
			return _refuse("%s repeats spectacle '%s'" % [path, subject.spectacle_id])
		state._index_by_id[subject.spectacle_id] = state._subjects.size()
		state._subjects.append(subject)
	state.reset()
	return {"ok": true, "state": state, "error": ""}


## Clears every run, request and car memory for a new attempt.
func reset() -> void:
	_tick = 0
	for subject in _subjects:
		subject.clear_runtime()
	_cars.clear()
	_timeline.clear()
	_events_total = 0
	_timeline_sha256 = SCHEMA.sha256_text()


## Advances the clock by one committed simulation tick and applies the rules.
## Samples are validated before anything changes; a refused tick leaves the
## state untouched. Returns the events recorded on this tick.
func advance_tick(p_samples: Array[CarSample]) -> Dictionary:
	var seen := {}
	for sample in p_samples:
		if sample == null or sample.participant_id.is_empty():
			return _refuse_tick("every car sample needs a participant ID")
		if seen.has(sample.participant_id):
			return _refuse_tick("participant '%s' is sampled twice" % sample.participant_id)
		seen[sample.participant_id] = true
		if sample.lap < 0 or not is_finite(sample.progress_m) or sample.progress_m < 0.0:
			return _refuse_tick("participant '%s' has an invalid lap or progress" % sample.participant_id)
	_tick += 1
	var first_event := _events_total
	var requests := _collect_requests(p_samples)
	for index in range(_subjects.size()):
		var subject := _subjects[index]
		match subject.mode:
			Mode.ZONE_EVENT:
				_advance_zone_event(subject, requests[index])
			Mode.TRACKING:
				_advance_tracking(subject, requests[index], p_samples)
	var events: Array[Dictionary] = []
	var recorded := _events_total - first_event
	for offset in range(maxi(0, _timeline.size() - recorded), _timeline.size()):
		events.append(_timeline[offset].duplicate())
	return {"ok": true, "events": events, "error": ""}


func tick() -> int:
	return _tick


func tick_rate_hz() -> float:
	return _tick_rate_hz


func clock_s() -> float:
	return float(_tick) / _tick_rate_hz


func subject_ids() -> Array[String]:
	var ids: Array[String] = []
	for subject in _subjects:
		ids.append(subject.spectacle_id)
	return ids


## Index for the typed per-frame getters, or -1 for an unknown ID.
func subject_index(p_spectacle_id: String) -> int:
	return int(_index_by_id.get(p_spectacle_id, -1))


## Continuous phase in [0, 1). `p_offset_s` lets one per-world render pass
## interpolate inside the last tick (zero or negative, at most one tick).
func phase_at(p_index: int, p_offset_s: float = 0.0) -> float:
	var subject := _subjects[p_index]
	if subject.mode != Mode.CONTINUOUS:
		return 0.0
	return fposmod(maxf(0.0, clock_s() + p_offset_s) / subject.period_s, 1.0)


## Seconds into the current zone-event run, clamped to its duration, or -1
## when no run is playing.
func run_elapsed_s(p_index: int, p_offset_s: float = 0.0) -> float:
	var subject := _subjects[p_index]
	if subject.mode != Mode.ZONE_EVENT or not subject.running:
		return -1.0
	var elapsed := float(_tick - subject.start_tick) / _tick_rate_hz + p_offset_s
	return clampf(elapsed, 0.0, float(subject.duration_ticks) / _tick_rate_hz)


func run_duration_s(p_index: int) -> float:
	return float(_subjects[p_index].duration_ticks) / _tick_rate_hz


func run_index(p_index: int) -> int:
	return _subjects[p_index].run_index


## Read-only view of one subject for rendering, tests and evidence.
func sample(p_spectacle_id: String, p_offset_s: float = 0.0) -> Dictionary:
	var index := subject_index(p_spectacle_id)
	if index < 0:
		return {}
	var subject := _subjects[index]
	var out := {
		"spectacle_id": subject.spectacle_id, "kind": subject.kind,
		"mode": _mode_name(subject.mode), "tick": _tick, "run_index": subject.run_index,
	}
	match subject.mode:
		Mode.CONTINUOUS:
			out["phase"] = phase_at(index, p_offset_s)
		Mode.ZONE_EVENT:
			out["running"] = subject.running
			out["queued"] = subject.queued
			out["elapsed_s"] = run_elapsed_s(index, p_offset_s)
			out["duration_s"] = run_duration_s(index)
			out["start_tick"] = subject.start_tick
		Mode.TRACKING:
			out["engaged"] = _is_engaged(subject)
			out["holding"] = subject.hold_until_tick >= 0
			out["target_id"] = subject.target_id
			out["target_lap"] = subject.target_lap
			out["target_progress_m"] = subject.target_progress_m
			out["start_tick"] = subject.start_tick
	return out


## Canonical state for determinism comparisons.
func snapshot() -> Dictionary:
	var subjects: Array = []
	for subject in _subjects:
		var requests := {}
		for id: String in subject.last_request_lap:
			requests[id] = subject.last_request_lap[id]
		subjects.append({
			"spectacle_id": subject.spectacle_id, "mode": _mode_name(subject.mode),
			"run_index": subject.run_index, "start_tick": subject.start_tick,
			"running": subject.running, "queued": subject.queued,
			"target_id": subject.target_id, "hold_until_tick": subject.hold_until_tick,
			"last_request_lap": requests,
		})
	return {"schema": SCHEMA, "tick": _tick, "events_total": _events_total,
		"timeline_sha256": _timeline_sha256, "subjects": subjects}


## The most recent events, oldest first (at most MAX_TIMELINE_EVENTS).
func timeline() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in _timeline:
		out.append(event.duplicate())
	return out


func events_total() -> int:
	return _events_total


## Chained SHA-256 over every event since the last reset.
func timeline_sha256() -> String:
	return _timeline_sha256


# Valid human entries this tick, per subject, in participant ID order so the
# result never depends on the caller's sample order.
func _collect_requests(p_samples: Array[CarSample]) -> Array:
	var requests: Array = []
	for _subject in _subjects:
		requests.append([])
	for sample in p_samples:
		var memory: _CarMemory = _cars.get(sample.participant_id)
		if memory == null:
			memory = _CarMemory.new()
			_cars[sample.participant_id] = memory
		else:
			var reset := sample.recovery_generation != memory.recovery_generation
			if sample.is_human and sample.racing and not reset:
				for index in range(_subjects.size()):
					var subject := _subjects[index]
					if subject.has_trigger() and _crossed(memory, sample, subject.trigger_from_s):
						(requests[index] as Array).append(sample)
		memory.lap = sample.lap
		memory.progress_m = sample.progress_m
		memory.recovery_generation = sample.recovery_generation
	for list: Array in requests:
		list.sort_custom(func(a: CarSample, b: CarSample) -> bool: return a.participant_id < b.participant_id)
	return requests


static func _crossed(p_before: _CarMemory, p_now: CarSample, p_boundary_s: float) -> bool:
	if p_now.lap == p_before.lap:
		return p_before.progress_m < p_boundary_s and p_now.progress_m >= p_boundary_s
	return p_now.lap > p_before.lap and p_now.progress_m >= p_boundary_s


## A human may request each subject once per lap. Returns false for a repeat.
func _accept_request(p_subject: _Subject, p_sample: CarSample) -> bool:
	if int(p_subject.last_request_lap.get(p_sample.participant_id, -1)) == p_sample.lap:
		return false
	p_subject.last_request_lap[p_sample.participant_id] = p_sample.lap
	return true


func _advance_zone_event(p_subject: _Subject, p_requests: Array) -> void:
	if p_subject.running and _tick - p_subject.start_tick >= p_subject.duration_ticks:
		p_subject.running = false
		_record(p_subject, EVENT_COMPLETE, "")
	if p_subject.queued and _is_ready_for_start(p_subject):
		p_subject.queued = false
		_start(p_subject)
		_record(p_subject, EVENT_REPLAY, "")
	for sample: CarSample in p_requests:
		if not _accept_request(p_subject, sample):
			continue
		if p_subject.run_index == 0 or _is_ready_for_start(p_subject):
			_start(p_subject)
			_record(p_subject, EVENT_START, sample.participant_id)
		elif p_subject.running and _tick - p_subject.start_tick <= _coalesce_ticks:
			_record(p_subject, EVENT_COALESCE, sample.participant_id)
		elif not p_subject.queued:
			p_subject.queued = true
			_record(p_subject, EVENT_QUEUE, sample.participant_id)
		else:
			_record(p_subject, EVENT_MERGE, sample.participant_id)


# Idle: the last run has completed and its cooldown has passed.
func _is_ready_for_start(p_subject: _Subject) -> bool:
	return not p_subject.running and _tick - p_subject.start_tick >= p_subject.cooldown_ticks


func _start(p_subject: _Subject) -> void:
	p_subject.run_index += 1
	p_subject.start_tick = _tick
	p_subject.running = true


func _advance_tracking(p_subject: _Subject, p_requests: Array, p_samples: Array[CarSample]) -> void:
	var leader: CarSample = null
	for sample in p_samples:
		if not sample.is_human or not sample.racing:
			continue
		if sample.progress_m < p_subject.from_s or sample.progress_m > p_subject.to_s:
			continue
		if leader == null or _leads(sample, leader):
			leader = sample
	for sample: CarSample in p_requests:
		if not _accept_request(p_subject, sample):
			continue
		if _is_engaged(p_subject):
			_record(p_subject, EVENT_COALESCE, sample.participant_id)
		else:
			p_subject.run_index += 1
			p_subject.start_tick = _tick
			p_subject.running = true
			p_subject.hold_until_tick = -1
			_record(p_subject, EVENT_ENGAGE, sample.participant_id)
	if not _is_engaged(p_subject):
		return
	if leader != null:
		p_subject.hold_until_tick = -1
		p_subject.target_lap = leader.lap
		p_subject.target_progress_m = leader.progress_m
		if p_subject.target_id != leader.participant_id:
			p_subject.target_id = leader.participant_id
			_record(p_subject, EVENT_TARGET, leader.participant_id)
		return
	if p_subject.hold_until_tick < 0:
		p_subject.hold_until_tick = _tick + p_subject.cooldown_ticks
		_record(p_subject, EVENT_HOLD, p_subject.target_id)
	elif _tick >= p_subject.hold_until_tick:
		p_subject.running = false
		p_subject.hold_until_tick = -1
		p_subject.target_id = ""
		_record(p_subject, EVENT_RELEASE, "")


func _is_engaged(p_subject: _Subject) -> bool:
	return p_subject.mode == Mode.TRACKING and p_subject.running


static func _leads(p_a: CarSample, p_b: CarSample) -> bool:
	if p_a.lap != p_b.lap:
		return p_a.lap > p_b.lap
	if p_a.progress_m != p_b.progress_m:
		return p_a.progress_m > p_b.progress_m
	return p_a.participant_id < p_b.participant_id


func _record(p_subject: _Subject, p_event: String, p_participant_id: String) -> void:
	var event := {"tick": _tick, "spectacle_id": p_subject.spectacle_id, "event": p_event,
		"participant_id": p_participant_id, "run_index": p_subject.run_index}
	_timeline_sha256 = (_timeline_sha256 + JSON.stringify(event, "", true)).sha256_text()
	_events_total += 1
	_timeline.append(event)
	if _timeline.size() > MAX_TIMELINE_EVENTS:
		_timeline.pop_front()


func _subject_from(p_record: Dictionary, p_path: String) -> Dictionary:
	var subject := _Subject.new()
	subject.spectacle_id = str(p_record.get("spectacle_id", ""))
	subject.kind = str(p_record.get("kind", ""))
	if subject.spectacle_id.is_empty() or subject.kind.is_empty():
		return _refuse(p_path + " needs a spectacle_id and kind")
	var mode_name: Variant = p_record.get("mode")
	if not MODE_NAMES.has(mode_name):
		return _refuse("%s has unknown mode %s" % [p_path, str(mode_name)])
	subject.mode = int(MODE_NAMES[mode_name])
	var span := _span(p_record, "from_s", "to_s", p_path)
	if not bool(span["ok"]):
		return span
	subject.from_s = float(span["from"])
	subject.to_s = float(span["to"])
	if subject.mode == Mode.CONTINUOUS:
		var period := _positive(p_record.get("period_s"))
		if period <= 0.0:
			return _refuse(p_path + ".period_s must be a positive finite number")
		subject.period_s = period
		return {"ok": true, "subject": subject}
	var zone := _span(p_record, "trigger_from_s", "trigger_to_s", p_path)
	if not bool(zone["ok"]):
		return zone
	subject.trigger_from_s = float(zone["from"])
	subject.trigger_to_s = float(zone["to"])
	var cooldown := _positive(p_record.get("cooldown_s"))
	if cooldown < COALESCE_WINDOW_S:
		return _refuse("%s.cooldown_s must be at least the %s s coalescing window" % [p_path, str(COALESCE_WINDOW_S)])
	subject.cooldown_ticks = _seconds_to_ticks(cooldown)
	if subject.mode == Mode.ZONE_EVENT:
		var duration := _positive(p_record.get("duration_s"))
		if duration <= 0.0:
			return _refuse(p_path + ".duration_s must be a positive finite number")
		subject.duration_ticks = _seconds_to_ticks(duration)
	return {"ok": true, "subject": subject}


## Whole ticks covering a duration. A product within 1e-6 of a whole tick is
## that tick, so 25 s at 60 Hz is exactly 1500 ticks despite float rounding.
func _seconds_to_ticks(p_seconds: float) -> int:
	var exact := p_seconds * _tick_rate_hz
	var nearest := roundf(exact)
	return maxi(1, int(nearest if absf(exact - nearest) < 1.0e-6 else ceilf(exact)))


static func _span(p_record: Dictionary, p_from_key: String, p_to_key: String, p_path: String) -> Dictionary:
	var from_value: Variant = p_record.get(p_from_key)
	var to_value: Variant = p_record.get(p_to_key)
	if typeof(from_value) not in [TYPE_INT, TYPE_FLOAT] or typeof(to_value) not in [TYPE_INT, TYPE_FLOAT]:
		return _refuse("%s needs numeric %s and %s" % [p_path, p_from_key, p_to_key])
	var from := float(from_value)
	var to := float(to_value)
	if not is_finite(from) or not is_finite(to) or from < 0.0 or to <= from:
		return _refuse("%s.%s..%s must be a finite forward span" % [p_path, p_from_key, p_to_key])
	return {"ok": true, "from": from, "to": to}


static func _positive(p_value: Variant) -> float:
	if typeof(p_value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(p_value)):
		return -1.0
	return float(p_value)


static func _mode_name(p_mode: int) -> String:
	for name: String in MODE_NAMES:
		if int(MODE_NAMES[name]) == p_mode:
			return name
	return ""


static func _refuse(p_error: String) -> Dictionary:
	return {"ok": false, "state": null, "error": p_error}


static func _refuse_tick(p_error: String) -> Dictionary:
	return {"ok": false, "events": [], "error": p_error}
