extends SceneTree
## ci-timeout: 180
## Rules of the shared spectacle state (CourseSpectacleState) in isolation,
## against GAME_DESIGN "Courses": spectacles start from valid route progress
## with a cooldown; any valid human zone entry may request a spectacle once
## per lap; entries within two seconds coalesce; at most one replay is queued
## after completion and cooldown for trailing humans, who are never
## permanently denied; a tracking subject follows the leading human in its
## zone; AI cars and resets never trigger; and every camera reads the same
## state, so the camera count cannot change any result.
##
## Pure checks with hand-built car samples, plus the resolved recipes of all
## six courses. No scene, renderer or race. Pass `--intentional-failure` to
## add one failing check; the run must then exit 1.

const SpectacleState := preload("res://src/course/course_spectacle_state.gd")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const CarSample := SpectacleState.CarSample

const RATE_HZ := 60.0
const COALESCE_TICKS := 120
const COURSE_SLUGS: Array[String] = [
	"riviera_run", "alpine_switchback", "emerald_rally", "canyon_voltage", "metro_sunset", "stormpeak_finale",
]
const MIN_CHECKS := 140

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	var intentional := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional = true
		else:
			printerr("unknown spectacle state test argument: " + argument)
			quit(2)
			return
	_test_build_from_courses()
	_test_build_refusals()
	_test_zone_event_basic()
	_test_ai_never_triggers()
	_test_once_per_lap_and_reset()
	_test_reset_is_not_an_entry()
	_test_coalescing_and_one_queued_replay()
	_test_replay_after_completion()
	_test_trailing_humans_served()
	_test_same_tick_order_independence()
	_test_tracking_leader()
	_test_continuous_phase()
	_test_camera_count_independence()
	_test_reset_and_refused_tick()
	_test_riviera_aircraft()
	if intentional:
		_check(false, "deliberate failure probe")
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("COURSE_SPECTACLE_STATE_TEST ", JSON.stringify({"pass": passed, "checks": _checks,
		"min_checks": MIN_CHECKS, "failed": _failures.size(), "failures": _failures}))
	quit(0 if passed else 1)


# --- Fixtures ----------------------------------------------------------------

static func _zone(p_id: String, p_from: float, p_to: float, p_cooldown_s: float, p_duration_s: float) -> Dictionary:
	return {"spectacle_id": p_id, "kind": "aircraft", "mode": "zone_event", "side": "overhead",
		"from_s": p_to + 50.0, "to_s": p_to + 300.0, "trigger_from_s": p_from, "trigger_to_s": p_to,
		"cooldown_s": p_cooldown_s, "duration_s": p_duration_s, "clearance_m": 60.0}


static func _tracking(p_id: String, p_from: float, p_to: float, p_trigger_to: float, p_cooldown_s: float) -> Dictionary:
	return {"spectacle_id": p_id, "kind": "helicopter", "mode": "tracking", "side": "overhead",
		"from_s": p_from, "to_s": p_to, "trigger_from_s": p_from, "trigger_to_s": p_trigger_to,
		"cooldown_s": p_cooldown_s, "clearance_m": 30.0}


static func _continuous(p_id: String, p_period_s: float) -> Dictionary:
	return {"spectacle_id": p_id, "kind": "flags", "mode": "continuous", "side": "left",
		"from_s": 10.0, "to_s": 90.0, "period_s": p_period_s, "required_lateral_m": 10.0}


func _state(p_records: Array) -> SpectacleState:
	var built := SpectacleState.build(p_records, RATE_HZ)
	_check(bool(built["ok"]), "fixture builds: " + str(built["error"]))
	return built["state"]


static func _human(p_id: String, p_lap: int, p_progress: float, p_generation: int = 0) -> CarSample:
	return CarSample.make(p_id, true, true, p_lap, p_progress, p_generation)


static func _ai(p_id: String, p_lap: int, p_progress: float) -> CarSample:
	return CarSample.make(p_id, false, true, p_lap, p_progress, 0)


static func _typed(p_samples: Array) -> Array[CarSample]:
	var typed: Array[CarSample] = []
	for sample: CarSample in p_samples:
		typed.append(sample)
	return typed


func _tick(p_state: SpectacleState, p_samples: Array) -> Array[Dictionary]:
	var advanced := p_state.advance_tick(_typed(p_samples))
	# Counted as a check only when refused, so the total reflects assertions.
	if not bool(advanced["ok"]):
		_check(false, "tick accepted: " + str(advanced["error"]))
	return advanced["events"]


static func _events(p_state: SpectacleState, p_name: String, p_id: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in p_state.timeline():
		if event["event"] == p_name and (p_id.is_empty() or event["spectacle_id"] == p_id):
			out.append(event)
	return out


static func _names(p_events: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for event in p_events:
		out.append("%s:%s" % [event["event"], event["participant_id"]])
	return out


# --- Tests -------------------------------------------------------------------

## Every course's resolved spectacles build a state with the authored modes
## and seconds converted to whole ticks.
func _test_build_from_courses() -> void:
	for slug in COURSE_SLUGS:
		var resolved := Scenery.load_course(
			FileAccess.get_file_as_string("res://content/courses/scenery/%s.json" % slug),
			FileAccess.get_file_as_string("res://content/courses/%s.json" % slug))
		_check(bool(resolved["ok"]), "%s scenery resolves: %s" % [slug, str(resolved.get("error", ""))])
		if not bool(resolved["ok"]):
			continue
		var records: Array = resolved["resolution"].to_dictionary()["spectacles"]
		var built := SpectacleState.build(records, RATE_HZ)
		_check(bool(built["ok"]), "%s spectacle state builds: %s" % [slug, str(built["error"])])
		if not bool(built["ok"]):
			continue
		var state: SpectacleState = built["state"]
		_check(state.subject_ids().size() == records.size(), "%s keeps every spectacle" % slug)
		for record: Dictionary in records:
			var sampled := state.sample(str(record["spectacle_id"]))
			_check(sampled.get("mode") == record["mode"], "%s %s keeps mode %s" % [slug, record["spectacle_id"], record["mode"]])
			if record["mode"] == "zone_event":
				_check(is_equal_approx(state.run_duration_s(state.subject_index(str(record["spectacle_id"]))), float(record["duration_s"])),
					"%s %s duration in whole ticks" % [slug, record["spectacle_id"]])
	var riviera := _state(Scenery.load_course(
		FileAccess.get_file_as_string("res://content/courses/scenery/riviera_run.json"),
		FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))["resolution"].to_dictionary()["spectacles"])
	var expected := {
		"riviera.sp.aircraft_crossing": "zone_event", "riviera.sp.marina_flags": "continuous",
		"riviera.sp.offshore_sailboats": "continuous", "riviera.sp.finish_spectators": "zone_event",
	}
	for id: String in expected:
		_check(riviera.sample(id).get("mode") == expected[id], "Riviera %s is %s" % [id, expected[id]])


func _test_build_refusals() -> void:
	var cases := {
		"cooldown below the coalescing window": [_zone("a", 100.0, 200.0, 1.5, 4.0)],
		"zero duration": [_zone("a", 100.0, 200.0, 6.0, 0.0)],
		"unknown mode": [{"spectacle_id": "a", "kind": "flags", "mode": "sometimes", "from_s": 1.0, "to_s": 2.0}],
		"missing trigger zone": [{"spectacle_id": "a", "kind": "aircraft", "mode": "zone_event", "from_s": 1.0,
			"to_s": 2.0, "cooldown_s": 6.0, "duration_s": 4.0}],
		"backward trigger zone": [_zone("a", 200.0, 100.0, 6.0, 4.0)],
		"zero period": [_continuous("a", 0.0)],
		"duplicate spectacle": [_continuous("a", 3.0), _continuous("a", 4.0)],
		"record that is not a dictionary": ["a"],
	}
	for label: String in cases:
		var built := SpectacleState.build(cases[label], RATE_HZ)
		_check(not bool(built["ok"]) and built["state"] == null and not str(built["error"]).is_empty(), "refuses " + label)
	_check(not bool(SpectacleState.build({}, RATE_HZ)["ok"]), "refuses a non-array")
	_check(not bool(SpectacleState.build([], 0.0)["ok"]), "refuses a zero tick rate")
	var exact := _state([_zone("z", 100.0, 200.0, 25.0, 7.0)])
	_check(exact.sample("z")["duration_s"] == 7.0, "7 s is exactly 420 ticks")


## One human crossing the trigger start: one start on that tick, nothing more
## while inside, completion after the duration.
func _test_zone_event_basic() -> void:
	var state := _state([_zone("z", 200.0, 300.0, 6.0, 4.0)])
	_tick(state, [_human("h", 0, 150.0)])
	_tick(state, [_human("h", 0, 199.9)])
	_check(state.sample("z")["running"] == false, "no run before the boundary")
	var events := _tick(state, [_human("h", 0, 200.0)])
	_check(_names(events) == ["start:h"], "crossing the trigger start requests and starts (got %s)" % str(_names(events)))
	var start_tick := state.tick()
	var sampled := state.sample("z")
	_check(sampled["running"] and sampled["run_index"] == 1 and sampled["start_tick"] == start_tick, "run 1 is playing")
	for step in range(30):
		_tick(state, [_human("h", 0, 201.0 + float(step))])
	_check(state.events_total() == 1, "staying inside the zone requests nothing more")
	_check(is_equal_approx(state.sample("z")["elapsed_s"], 30.0 / RATE_HZ), "elapsed follows the committed clock")
	while state.tick() < start_tick + 240:
		_tick(state, [_human("h", 0, 300.0)])
	_check(_names(_events(state, "complete")) == ["complete:"] and not state.sample("z")["running"],
		"the run completes after exactly 4 s")
	_check(state.run_elapsed_s(0) == -1.0, "an idle run reports no elapsed time")


func _test_ai_never_triggers() -> void:
	var state := _state([_zone("z", 200.0, 300.0, 6.0, 4.0), _tracking("t", 100.0, 500.0, 200.0, 3.0)])
	_tick(state, [_ai("ai1", 0, 50.0), _ai("ai2", 0, 90.0)])
	for step in range(400):
		var p := 50.0 + float(step) * 1.5
		_tick(state, [_ai("ai1", 0, p), _ai("ai2", 0, p + 40.0)])
	_check(state.events_total() == 0, "AI cars crossing every trigger start no run and no engagement")
	_check(state.sample("t")["engaged"] == false and state.sample("t")["target_id"] == "", "an AI is never tracked")
	var not_racing := _state([_zone("z", 200.0, 300.0, 6.0, 4.0)])
	_tick(not_racing, [CarSample.make("h", true, false, 0, 190.0)])
	_tick(not_racing, [CarSample.make("h", true, false, 0, 210.0)])
	_check(not_racing.events_total() == 0, "a human that is not racing (countdown, finished) does not trigger")


## Once per lap: a second valid crossing in the same lap does not request; the
## next lap does. The reset back across the boundary is not an entry either.
func _test_once_per_lap_and_reset() -> void:
	var state := _state([_zone("z", 200.0, 300.0, 6.0, 4.0)])
	_tick(state, [_human("h", 0, 190.0)])
	_tick(state, [_human("h", 0, 205.0)])
	_check(_events(state, "start").size() == 1, "first crossing starts")
	for _i in range(400):
		_tick(state, [_human("h", 0, 290.0)])
	_tick(state, [_human("h", 0, 150.0, 1)])
	_check(state.events_total() == 2, "a reset back behind the zone records nothing (start, complete only)")
	_tick(state, [_human("h", 0, 199.0, 1)])
	_tick(state, [_human("h", 0, 201.0, 1)])
	_check(state.events_total() == 2, "a second valid crossing in the same lap does not request again")
	_tick(state, [_human("h", 0, 3000.0, 1)])
	_tick(state, [_human("h", 1, 2.0, 1)])
	_tick(state, [_human("h", 1, 202.0, 1)])
	var starts := _events(state, "start")
	_check(starts.size() == 2 and starts[1]["run_index"] == 2, "the next lap requests and starts again")


## A reset that lands inside the zone is not an entry, even from behind the
## boundary, while the same movement without a reset is.
func _test_reset_is_not_an_entry() -> void:
	var control := _state([_zone("z", 200.0, 300.0, 6.0, 4.0)])
	_tick(control, [_human("h", 0, 150.0)])
	_tick(control, [_human("h", 0, 210.0)])
	_check(_events(control, "start").size() == 1, "control: the same jump without a reset is a crossing")
	var state := _state([_zone("z", 200.0, 300.0, 6.0, 4.0)])
	_tick(state, [_human("h", 0, 150.0, 3)])
	_tick(state, [_human("h", 0, 210.0, 4)])
	_check(state.events_total() == 0, "a reset landing inside the zone does not request")
	for step in range(60):
		_tick(state, [_human("h", 0, 211.0 + float(step), 4)])
	_check(state.events_total() == 0, "driving on inside the zone after a reset does not request")
	var lap_reset := _state([_zone("z", 0.0, 50.0, 6.0, 4.0)])
	_tick(lap_reset, [_human("h", 0, 999.0, 0)])
	_tick(lap_reset, [_human("h", 1, 1.0, 1)])
	_check(lap_reset.events_total() == 0, "a reset across the lap line onto a zone at the line does not request")
	_tick(lap_reset, [_human("h", 1, 1.0, 1)])
	_tick(lap_reset, [_human("h", 2, 0.5, 1)])
	_check(_names(lap_reset.timeline()) == ["start:h"], "a valid lap advance onto a zone at the line requests")


## Entries within 2 s join the run; the next becomes the one queued replay;
## later ones merge into it; the replay starts once at cooldown.
func _test_coalescing_and_one_queued_replay() -> void:
	var state := _state([_zone("z", 200.0, 300.0, 10.0, 4.0)])
	var ids := ["a", "b", "c", "d", "e"]
	var cross_at := {"a": 2, "b": 62, "c": 122, "d": 123, "e": 200}
	var progress := {}
	for id: String in ids:
		progress[id] = 100.0
	for tick in range(1, 900):
		var samples: Array = []
		for id: String in ids:
			if tick == int(cross_at[id]):
				progress[id] = 200.0
			elif tick > int(cross_at[id]):
				progress[id] = 250.0
			samples.append(_human(id, 0, progress[id]))
		_tick(state, samples)
	var names := _names(state.timeline())
	_check(names == ["start:a", "coalesce:b", "coalesce:c", "queue:d", "merge:e", "complete:", "replay:", "complete:"],
		"start, two coalesced within 2 s (inclusive), one queued, one merged, one replay (got %s)" % str(names))
	var timeline := state.timeline()
	_check(int(timeline[0]["tick"]) == 2 and int(timeline[2]["tick"]) == 2 + COALESCE_TICKS,
		"the coalescing window is exactly 2 s after the start")
	var replay := _events(state, "replay")
	_check(replay.size() == 1 and int(replay[0]["tick"]) == 2 + 600, "the replay starts exactly at the 10 s cooldown")
	_check(not state.sample("z")["queued"], "nothing stays queued")


func _test_replay_after_completion() -> void:
	var state := _state([_zone("z", 200.0, 300.0, 2.0, 5.0)])
	_tick(state, [_human("a", 0, 190.0), _human("b", 0, 100.0)])
	_tick(state, [_human("a", 0, 210.0), _human("b", 0, 100.0)])
	for _i in range(180):
		_tick(state, [_human("a", 0, 250.0), _human("b", 0, 100.0)])
	_tick(state, [_human("a", 0, 250.0), _human("b", 0, 205.0)])
	_check(_names(_events(state, "queue")) == ["queue:b"], "a request 3 s into a 5 s run queues")
	for _i in range(200):
		_tick(state, [_human("a", 0, 250.0), _human("b", 0, 250.0)])
	var complete := _events(state, "complete")
	var replay := _events(state, "replay")
	_check(complete.size() >= 1 and replay.size() == 1 and replay[0]["tick"] == complete[0]["tick"],
		"with a cooldown shorter than the run, the replay starts at completion")


## Four humans lapping a short loop at different speeds for five minutes.
## Independently of the rules object, the test knows every valid crossing.
func _test_trailing_humans_served() -> void:
	var cooldown_ticks := 360
	var duration_ticks := 240
	var state := _state([_zone("z", 300.0, 400.0, 6.0, 4.0)])
	var lap_length := 1000.0
	var speeds := {"p1": 40.0, "p2": 36.0, "p3": 33.0, "p4": 32.4}
	var lap := {}
	var progress := {}
	for id: String in speeds:
		lap[id] = 0
		progress[id] = 0.0
	var crossings := 0
	var per_tick_crossers := {}
	for tick in range(1, 18001):
		var samples: Array = []
		for id: String in speeds:
			var before: float = progress[id]
			progress[id] = before + float(speeds[id]) / RATE_HZ
			if float(progress[id]) >= lap_length:
				progress[id] = float(progress[id]) - lap_length
				lap[id] = int(lap[id]) + 1
			elif before < 300.0 and float(progress[id]) >= 300.0:
				crossings += 1
				if not per_tick_crossers.has(tick):
					per_tick_crossers[tick] = []
				(per_tick_crossers[tick] as Array).append(id)
			samples.append(_human(id, lap[id], progress[id]))
		_tick(state, samples)
	var requests := 0
	var starts: Array[int] = []
	var last_start := -1000000
	var queue_open := false
	var ok_order := true
	var ok_coalesce := true
	var ok_spacing := true
	var ok_one_queue := true
	var ok_request_ticks := true
	for event in state.timeline():
		var tick := int(event["tick"])
		match str(event["event"]):
			"start", "replay":
				if tick - last_start < cooldown_ticks:
					ok_spacing = false
				if str(event["event"]) == "replay" and not queue_open:
					ok_order = false
				if str(event["event"]) == "replay":
					queue_open = false
				last_start = tick
				starts.append(tick)
			"coalesce":
				if tick - last_start > COALESCE_TICKS:
					ok_coalesce = false
			"queue":
				if queue_open:
					ok_one_queue = false
				queue_open = true
			"merge":
				if not queue_open:
					ok_one_queue = false
		if str(event["event"]) in ["start", "coalesce", "queue", "merge"]:
			requests += 1
			if not (per_tick_crossers.get(tick, []) as Array).has(str(event["participant_id"])):
				ok_request_ticks = false
	_check(state.events_total() <= SpectacleState.MAX_TIMELINE_EVENTS, "the run fits the recent timeline window")
	_check(crossings >= 36, "the fixture crosses often (%d crossings)" % crossings)
	_check(requests == crossings, "every valid human crossing (once per lap each) is exactly one request (%d of %d)" % [requests, crossings])
	_check(ok_request_ticks, "each request is recorded on its crossing tick for its human")
	_check(ok_spacing, "run starts are at least the cooldown apart")
	_check(ok_coalesce, "coalesced requests are within 2 s of their run's start")
	_check(ok_one_queue, "at most one replay is queued at a time")
	_check(ok_order, "a replay only starts for a queued request")
	_check(not queue_open or state.tick() - last_start < cooldown_ticks,
		"a request still queued at the end is only waiting for the cooldown")
	_check(_events(state, "queue").size() > 0 and _events(state, "merge").size() > 0 and _events(state, "coalesce").size() > 0,
		"the fixture exercises coalesce, queue and merge (%d, %d, %d)" % [_events(state, "coalesce").size(),
			_events(state, "queue").size(), _events(state, "merge").size()])
	var served := {}
	for event in state.timeline():
		if str(event["event"]) in ["start", "coalesce", "queue", "merge"]:
			served[str(event["participant_id"])] = int(served.get(str(event["participant_id"]), 0)) + 1
	for id: String in speeds:
		_check(int(served.get(id, 0)) >= 4, "%s is served on every lap, never permanently denied (%d)" % [id, int(served.get(id, 0))])
	var running_overlap := false
	for index in range(1, starts.size()):
		if starts[index] - starts[index - 1] < duration_ticks:
			running_overlap = true
	_check(not running_overlap, "runs never overlap")


## Two humans crossing on the same tick: one start, one coalesce, identical
## whatever order the caller lists them in.
func _test_same_tick_order_independence() -> void:
	var digests: Array[String] = []
	for order in [["b", "a"], ["a", "b"]]:
		var state := _state([_zone("z", 200.0, 300.0, 6.0, 4.0)])
		_tick(state, [_human(order[0], 0, 150.0), _human(order[1], 0, 150.0)])
		_tick(state, [_human(order[0], 0, 210.0), _human(order[1], 0, 205.0)])
		_check(_names(state.timeline()) == ["start:a", "coalesce:b"],
			"same-tick entries: the first ID starts, the other coalesces (order %s)" % str(order))
		digests.append(state.timeline_sha256())
	_check(digests[0] == digests[1], "sample order does not change the timeline digest")


func _test_tracking_leader() -> void:
	var state := _state([_tracking("t", 100.0, 500.0, 200.0, 3.0), _zone("z", 1000.0, 1100.0, 6.0, 4.0)])
	_tick(state, [_human("a", 0, 90.0), _human("b", 0, 50.0), _ai("x", 0, 95.0)])
	_tick(state, [_human("a", 0, 90.0), _human("b", 0, 50.0), _ai("x", 0, 150.0)])
	_check(state.events_total() == 0, "an AI entering the tracking zone does not engage it")
	_tick(state, [_human("a", 0, 101.0), _human("b", 0, 50.0), _ai("x", 0, 300.0)])
	var sampled := state.sample("t")
	_check(sampled["engaged"] and sampled["target_id"] == "a" and sampled["run_index"] == 1,
		"a valid human entry engages and targets that human, not the AI ahead of it")
	_tick(state, [_human("a", 0, 150.0), _human("b", 0, 101.0), _ai("x", 0, 320.0)])
	_check(state.sample("t")["target_id"] == "a", "a trailing human's entry coalesces; the leader stays the target")
	_check(_names(_events(state, "coalesce", "t")) == ["coalesce:b"], "the trailing entry is recorded as coalesced")
	_tick(state, [_human("a", 0, 160.0), _human("b", 0, 170.0), _ai("x", 0, 330.0)])
	_check(state.sample("t")["target_id"] == "b" and is_equal_approx(state.sample("t")["target_progress_m"], 170.0),
		"an overtake switches the target to the new leading human")
	_tick(state, [_human("a", 0, 260.0), _human("b", 0, 510.0), _ai("x", 0, 340.0)])
	_check(state.sample("t")["target_id"] == "a", "when the leader leaves the zone the trailing human becomes the target")
	_tick(state, [_human("a", 0, 520.0), _human("b", 0, 530.0), _ai("x", 0, 350.0)])
	_check(state.sample("t")["holding"] and state.sample("t")["engaged"], "with no human in the zone the subject holds")
	_check(_names(_events(state, "hold", "t")) == ["hold:a"], "the hold keeps the last target")
	for _i in range(100):
		_tick(state, [_human("a", 0, 520.0), _human("b", 0, 530.0), _ai("x", 0, 350.0)])
	_tick(state, [_human("a", 0, 520.0), _human("b", 0, 530.0), _human("c", 0, 450.0, 1)])
	_check(state.sample("t")["target_id"] == "c" and not state.sample("t")["holding"] and state.sample("t")["run_index"] == 1,
		"a human back in the zone during the hold is followed without a new engagement")
	for _i in range(181):
		_tick(state, [_human("a", 0, 520.0), _human("b", 0, 530.0), _human("c", 0, 600.0, 1)])
	_check(not state.sample("t")["engaged"] and state.sample("t")["target_id"] == "" and _events(state, "release", "t").size() == 1,
		"after the cooldown with nobody in the zone the subject releases")
	_tick(state, [_human("a", 0, 520.0), _human("b", 0, 530.0), _human("c", 0, 600.0, 1), _human("d", 0, 90.0)])
	_tick(state, [_human("a", 0, 520.0), _human("b", 0, 530.0), _human("c", 0, 600.0, 1), _human("d", 0, 120.0)])
	_check(state.sample("t")["engaged"] and state.sample("t")["run_index"] == 2 and state.sample("t")["target_id"] == "d",
		"a new valid entry after release engages again")
	var laps := _state([_tracking("t", 100.0, 500.0, 200.0, 3.0)])
	_tick(laps, [_human("a", 0, 90.0), _human("b", 1, 600.0)])
	_tick(laps, [_human("a", 0, 110.0), _human("b", 1, 605.0)])
	_check(laps.sample("t")["target_id"] == "a", "the requester is the only human in the zone and leads")
	_tick(laps, [_human("a", 0, 450.0), _human("b", 2, 150.0)])
	_check(laps.sample("t")["target_id"] == "b", "a human a lap ahead leads even at lower progress")


func _test_continuous_phase() -> void:
	var state := _state([_continuous("f", 3.5)])
	var other := _state([_continuous("f", 3.5)])
	for step in range(105):
		_tick(state, [_human("h", 0, float(step))])
		_tick(other, [_ai("x", 3, 999.0 - float(step))])
	_check(is_equal_approx(state.phase_at(0), 0.5), "105 ticks of a 3.5 s period is half a cycle")
	_check(state.phase_at(0) == other.phase_at(0), "car inputs never change a continuous phase")
	_check(is_equal_approx(state.phase_at(0, -1.0 / RATE_HZ), 104.0 / 210.0), "the render offset interpolates inside the last tick")
	for _step in range(105):
		_tick(state, [])
	_check(is_equal_approx(state.phase_at(0), 0.0) or is_equal_approx(state.phase_at(0), 1.0), "a full period wraps")
	_check(state.events_total() == 0, "continuous subjects record no events")
	_check(state.run_elapsed_s(0) == -1.0 and state.sample("f").has("phase"), "continuous subjects expose a phase only")


## The rules object has no camera input. Reading it once per camera between
## ticks (zero, one or four readers) leaves every state and digest identical.
func _test_camera_count_independence() -> void:
	var snapshots: Array[Dictionary] = []
	for cameras in [0, 1, 4]:
		var state := _state([_zone("z", 200.0, 300.0, 6.0, 4.0), _tracking("t", 100.0, 500.0, 200.0, 3.0),
			_continuous("f", 3.5)])
		for tick in range(900):
			var samples: Array = []
			for index in range(4):
				var position := fposmod(float(tick) * (1.5 + 0.2 * float(index)) + float(index) * 37.0, 700.0)
				var lap_index := int((float(tick) * (1.5 + 0.2 * float(index)) + float(index) * 37.0) / 700.0)
				samples.append(_human("h%d" % index, lap_index, position) if index < 3 else _ai("ai", lap_index, position))
			_tick(state, samples)
			for _camera in range(cameras):
				for id in state.subject_ids():
					state.sample(id, -0.5 / RATE_HZ)
				state.phase_at(2, -0.25 / RATE_HZ)
				state.run_elapsed_s(0, -0.25 / RATE_HZ)
		snapshots.append(state.snapshot())
	_check(int(snapshots[0]["events_total"]) > 5, "the camera fixture produces events")
	_check(snapshots[0] == snapshots[1] and snapshots[1] == snapshots[2],
		"0, 1 and 4 camera readers give identical state and timeline digests")


func _test_reset_and_refused_tick() -> void:
	var state := _state([_zone("z", 200.0, 300.0, 6.0, 4.0)])
	var initial := state.snapshot()
	_tick(state, [_human("h", 0, 150.0)])
	_tick(state, [_human("h", 0, 210.0)])
	var digest := state.timeline_sha256()
	var before := state.snapshot()
	var refused := state.advance_tick(_typed([_human("h", 0, 220.0), _human("h", 0, 230.0)]))
	_check(not bool(refused["ok"]) and state.snapshot() == before, "a duplicate participant is refused without changing state")
	refused = state.advance_tick(_typed([_human("h", 0, NAN)]))
	_check(not bool(refused["ok"]) and state.snapshot() == before, "a non-finite progress is refused without changing state")
	refused = state.advance_tick(_typed([_human("h", -1, 10.0)]))
	_check(not bool(refused["ok"]) and state.snapshot() == before, "a negative lap is refused without changing state")
	state.reset()
	_check(state.snapshot() == initial, "reset restores the initial state for a new attempt")
	_tick(state, [_human("h", 0, 150.0)])
	_tick(state, [_human("h", 0, 210.0)])
	_check(state.timeline_sha256() == digest, "identical inputs after a reset give the identical timeline digest")


## The real Riviera aircraft: a human crossing the resolved trigger start
## starts the 7 s run; an AI does not.
func _test_riviera_aircraft() -> void:
	var resolved := Scenery.load_course(
		FileAccess.get_file_as_string("res://content/courses/scenery/riviera_run.json"),
		FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	var records: Array = resolved["resolution"].to_dictionary()["spectacles"]
	var aircraft := {}
	for record: Dictionary in records:
		if record["spectacle_id"] == "riviera.sp.aircraft_crossing":
			aircraft = record
	var trigger := float(aircraft["trigger_from_s"])
	var state := _state(records)
	_tick(state, [_human("sparrow.human", 0, trigger - 1.0), _ai("comet.ai1", 0, trigger - 0.5)])
	_tick(state, [_human("sparrow.human", 0, trigger - 0.5), _ai("comet.ai1", 0, trigger + 0.5)])
	_check(state.events_total() == 0, "Riviera: an AI crossing the aircraft trigger does nothing")
	_tick(state, [_human("sparrow.human", 0, trigger + 0.4), _ai("comet.ai1", 0, trigger + 1.5)])
	_check(_names(state.timeline()) == ["start:sparrow.human"], "Riviera: the human crossing starts the aircraft")
	for _i in range(420):
		_tick(state, [_human("sparrow.human", 0, trigger + 10.0), _ai("comet.ai1", 0, trigger + 20.0)])
	_check(_names(_events(state, "complete", "riviera.sp.aircraft_crossing")) == ["complete:"], "Riviera: the aircraft run lasts 7 s")


func _check(p_condition: bool, p_message: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_message)
		printerr("FAIL: ", p_message)
