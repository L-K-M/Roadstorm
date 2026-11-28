class_name WallContactPolicyLabChecks
extends RefCounted
## Focused behaviour checks for the provisional pure WallContactPolicy.
##
## The suite drives the real policy API (new_state, make_input, evaluate,
## retire, decision_name, refusal_name) through committed-tick scenarios and
## checks decisions, publish flags, event/episode/contact identity, cumulative
## counters and state serialization, not merely the ok flag. It exercises the
## pure component only: no DriveLab, no physics bodies, no cosmetic consumer
## and no M1.8 acceptance claim. A behavioural mismatch with the documented
## contract is reported as a failing check, never repaired here.
##
## Coverage includes the provisional sustained-slide rule: a nonzero
## sub-floor tangential witness publishes bounded, spaced slide heartbeats,
## while the negative control (an exact-zero stream) never publishes at all.

const Policy := preload("res://src/simulation/wall_contact_policy.gd")

## Summary schema tag for this laboratory.
const SUMMARY_SCHEMA := "roadstorm.wall_contact_policy_lab.summary.v1"
## Road-plane response normal shared by every scenario unless stated.
const UP := Vector3.UP
## Primary car id used by every scenario.
const CAR_ID := "car_a"
## Second car id used only for the car-car pass-through scenario.
const OTHER_CAR_ID := "car_b"
## Severity above the onset floor, so an onset publishes.
const ONSET_SEVERITY_M_S := 3.0
## Severity above the repeat floor, used for repeat-spacing probes.
const REPEAT_SEVERITY_M_S := 5.0
## Legal zero severity: a witness that opens an episode without publishing.
const ZERO_SEVERITY_M_S := 0.0
## Severity below both floors, used for the long low-delta grind.
const LOW_DELTA_SEVERITY_M_S := 0.4
## Length of the low-delta grind run in ticks.
const LOW_DELTA_RUN_TICKS := 180
## Published-event ceiling asserted for the grind run. The contract allows the
## onset plus bounded, spaced slide heartbeats; the worst case is still
## floor(180 / 30) + 1 = 7, the loud upper bound used by the lab gate.
const MAX_PUBLISHED_IN_RUN := 7
## Slide heartbeats expected inside the grind run: one per slide-spacing
## interval after the first, none inside the first interval.
const EXPECTED_SLIDES_IN_RUN := 5
## Length of the short low-delta brush that must publish nothing.
const SHORT_BRUSH_TICKS := 20
## Length of the sustained grind that starts suppressed and must publish two
## slide heartbeats.
const SUSTAINED_SLIDE_RUN_TICKS := 90
## Length of the exact-zero stream used as the negative control.
const ZERO_DELTA_RUN_TICKS := 100
## Severity probes after the onset in the repeat-spacing scenario.
const REPEAT_PROBE_TICKS := 40
## Region index of "left" in the policy region vocabulary.
const REGION_LEFT := 2


class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual: Variant, expected: Variant, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func close(actual: float, expected: float, tolerance: float, message: String) -> void:
		checks += 1
		if absf(actual - expected) > tolerance:
			failures.append(
				"%s (got %.9f expected %.9f tol %.9f)" % [message, actual, expected, tolerance]
			)

	func vector_close(actual: Vector3, expected: Vector3, tolerance: float, message: String) -> void:
		checks += 1
		if actual.distance_to(expected) > tolerance:
			failures.append(
				"%s (got %s expected %s tol %.9f)" % [message, str(actual), str(expected), tolerance]
			)

	func measure(key: String, value: Variant) -> void:
		measurements[key] = value

	func expects_ok(result: Dictionary, message: String) -> bool:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing")),
					str(result.get("error", "missing")),
				]
			)
			return false
		return true

	func expects_refusal(result: Dictionary, expected_code_name: String, message: String) -> void:
		checks += 1
		if bool(result.get("ok", true)):
			failures.append(message + ": expected a refusal, got ok")
			return
		equal(str(result.get("code_name", "missing")), expected_code_name, message + " (code_name)")
		equal(
			Policy.refusal_name(int(result.get("code", -1))),
			expected_code_name,
			message + " (refusal enum round trip)"
		)
		checks += 1
		if str(result.get("error", "")).strip_edges().is_empty():
			failures.append(message + ": refusal carried no error text")
		checks += 1
		if typeof(result.get("diagnostic", null)) != TYPE_DICTIONARY:
			failures.append(message + ": refusal carried no structured diagnostic")

	func expects_decision(result: Dictionary, expected_name: String, message: String) -> void:
		equal(
			str(result.get("decision_name", "missing")),
			expected_name,
			message + " (decision_name)"
		)
		equal(
			Policy.decision_name(int(result.get("decision", -1))),
			expected_name,
			message + " (decision enum round trip)"
		)

	func expects_counters(actual: Dictionary, expected: Dictionary, label: String) -> void:
		for key in Policy.COUNTER_KEYS:
			var wanted := int(expected.get(key, 0))
			var got := int(actual.get(key, -1))
			equal(got, wanted, "%s: counter %s" % [label, key])

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}


func run_all() -> Dictionary:
	var case_results: Array[Dictionary] = []
	var total_checks := 0
	var total_failures := 0
	for call in [
		Callable(self, "_case_onset_publishes_and_zero_onset_suppresses"),
		Callable(self, "_case_low_delta_run_does_not_flood"),
		Callable(self, "_case_sustained_slide_requires_duration_and_skips_zero_delta"),
		Callable(self, "_case_slide_heartbeat_shares_the_repeat_cooldown"),
		Callable(self, "_case_repeat_requires_minimum_spacing"),
		Callable(self, "_case_same_tick_retry_replays_and_conflict_refuses"),
		Callable(self, "_case_gap_closes_then_reopens_with_new_episode_id"),
		Callable(self, "_case_pass_through_leaves_state_and_retire_resets"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"WALL_CONTACT_POLICY_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": SUMMARY_SCHEMA,
		"pass": total_failures == 0,
		"cases": case_results.size(),
		"cases_passed": case_results.size() - _failed_case_count(case_results),
		"checks": total_checks,
		"checks_failed": total_failures,
		"case_results": case_results.duplicate(),
	}


func _failed_case_count(case_results: Array[Dictionary]) -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


## Scenario 1: a severity-3 onset publishes exactly one nonempty event id and
## episode key with an empty contact id, while a legal zero onset opens an
## episode, suppresses, and allocates no event id.
func _case_onset_publishes_and_zero_onset_suppresses() -> Dictionary:
	var c := Case.new()
	c.name = "onset_publishes_and_zero_onset_suppresses"

	var state: Variant = Policy.new_state(0)
	var onset: Dictionary = Policy.evaluate(
		state, Policy.make_input(CAR_ID, 0, true, ONSET_SEVERITY_M_S, UP)
	)
	if c.expects_ok(onset, "severity-3 onset evaluate"):
		c.expects_decision(onset, "publish_onset", "severity-3 onset")
		c.equal(onset["publish"], true, "severity-3 onset publishes")
		c.equal(
			onset["event_id"],
			"%s.0.0.0" % Policy.DEFAULT_EVENT_ID_PREFIX,
			"severity-3 onset event id"
		)
		c.check(not str(onset["event_id"]).is_empty(), "severity-3 onset event id is nonempty")
		c.equal(onset["episode_key"], "0:0", "severity-3 onset episode key")
		c.check(not str(onset["episode_key"]).is_empty(), "severity-3 onset episode key is nonempty")
		c.equal(onset["contact_id"], "", "wall onset contact id stays empty")
		c.equal(onset["episode_seq"], 0, "severity-3 onset episode seq")
		c.equal(onset["event_seq"], 0, "severity-3 onset event seq")
		c.equal(onset["idempotent_retry"], false, "fresh onset is not a replayed retry")
		c.equal(onset["scope_generation"], 0, "onset scope generation")
		c.equal(onset["severity_m_s"], float(ONSET_SEVERITY_M_S), "onset echoes severity")
		c.equal(onset["region"], Policy.REGION_UNSET, "default region sentinel")
		c.expects_counters(
			onset["counters"],
			{
				"contact_ticks": 1,
				"published_events": 1,
				"episodes_opened": 1,
				"episodes_closed": 0,
				"suppressed_onset": 0,
				"suppressed_repeat": 0,
			},
			"severity-3 onset"
		)

	var serialized: Dictionary = onset["state"].to_dictionary()
	c.equal(serialized["schema"], Policy.POLICY_STATE_SCHEMA, "state serialization schema tag")
	c.equal(serialized["scope_generation"], 0, "serialized scope generation")
	c.equal(serialized["counters"]["published_events"], 1, "serialized published events")
	var car_record: Dictionary = serialized["cars"][CAR_ID]
	c.equal(car_record["episode_active"], true, "serialized episode active")
	c.equal(car_record["episode_seq"], 0, "serialized episode seq")
	c.equal(car_record["event_seq"], 0, "serialized event seq")
	c.equal(car_record["published_in_episode"], true, "serialized published flag")
	c.equal(car_record["last_contact_tick"], 0, "serialized last contact tick")
	c.equal(car_record["last_publish_tick"], 0, "serialized last publish tick")
	c.equal(car_record["last_tick"], 0, "serialized ordering watermark")
	var last_normal: Array = car_record["last_normal"]
	c.close(float(last_normal[0]), UP.x, 1.0e-9, "serialized last normal x")
	c.close(float(last_normal[1]), UP.y, 1.0e-9, "serialized last normal y")
	c.close(float(last_normal[2]), UP.z, 1.0e-9, "serialized last normal z")
	c.equal(car_record["counters"]["published_events"], 1, "serialized per-car published events")

	var zero_state: Variant = Policy.new_state(0)
	var zero: Dictionary = Policy.evaluate(
		zero_state, Policy.make_input(CAR_ID, 0, true, ZERO_SEVERITY_M_S, UP)
	)
	if c.expects_ok(zero, "legal zero onset evaluate"):
		c.expects_decision(zero, "suppress_onset", "legal zero onset")
		c.equal(zero["publish"], false, "legal zero onset does not publish")
		c.equal(zero["event_id"], "", "legal zero onset allocates no event id")
		c.equal(zero["event_seq"], -1, "legal zero onset allocates no event seq")
		c.equal(zero["episode_key"], "0:0", "legal zero onset still opens an episode")
		c.expects_counters(
			zero["counters"],
			{
				"contact_ticks": 1,
				"published_events": 0,
				"episodes_opened": 1,
				"suppressed_onset": 1,
				"suppressed_low_delta": 1,
			},
			"legal zero onset"
		)

	return c.result()


## Scenario 2: 180 consecutive low-delta wall ticks open one episode and never
## flood the cosmetic stream. The contract allows the onset plus bounded,
## spaced slide heartbeats and never more than seven published events; counters
## and ids are checked, not just ok.
func _case_low_delta_run_does_not_flood() -> Dictionary:
	var c := Case.new()
	c.name = "low_delta_run_does_not_flood"

	var state: Variant = Policy.new_state(0)
	var published := 0
	var slides := 0
	var event_ids: Array = []
	var publish_ticks: Array = []
	var episode_keys: Dictionary = {}
	for tick in range(LOW_DELTA_RUN_TICKS):
		var severity := float(ONSET_SEVERITY_M_S) if tick == 0 else float(LOW_DELTA_SEVERITY_M_S)
		var result: Dictionary = Policy.evaluate(
			state, Policy.make_input(CAR_ID, tick, true, severity, UP)
		)
		state = result["state"]
		if not c.expects_ok(result, "low-delta tick %d" % tick):
			continue
		if bool(result["publish"]):
			published += 1
			event_ids.append(str(result["event_id"]))
			publish_ticks.append(tick)
		if not str(result["episode_key"]).is_empty():
			episode_keys[str(result["episode_key"])] = true
		if tick == 0:
			c.expects_decision(result, "publish_onset", "low-delta run tick 0")
		elif tick % Policy.SLIDE_SPACING_TICKS == 0:
			# One bounded slide heartbeat per slide-spacing interval after the
			# first; the grind tail below the onset floor is represented, not
			# flooded.
			slides += 1
			c.expects_decision(result, "publish_slide", "low-delta run slide tick %d" % tick)
			c.equal(result["publish"], true, "low-delta slide tick %d publishes" % tick)
			c.equal(
				result["event_id"],
				"%s.0.0.%d" % [Policy.DEFAULT_EVENT_ID_PREFIX, slides],
				"low-delta slide tick %d event id" % tick
			)
			c.check(
				float(result["severity_m_s"]) > 0.0
				and float(result["severity_m_s"]) < Policy.PUBLISH_FLOOR_M_S,
				"slide tick %d carries the true sub-floor witness severity" % tick
			)
		else:
			c.expects_decision(result, "suppress_repeat", "low-delta run tick %d" % tick)
			c.equal(result["publish"], false, "low-delta tick %d does not publish" % tick)
			c.equal(result["event_id"], "", "low-delta tick %d allocates no event id" % tick)

	c.measure("published_events", published)
	c.measure("slide_events", slides)
	c.measure("ticks", LOW_DELTA_RUN_TICKS)
	c.equal(published, 1 + EXPECTED_SLIDES_IN_RUN, "the low-delta run publishes the onset plus its slide heartbeats")
	c.equal(slides, EXPECTED_SLIDES_IN_RUN, "the low-delta run publishes one slide per spacing interval")
	c.check(
		published <= MAX_PUBLISHED_IN_RUN,
		"the low-delta run must never publish more than %d events (got %d)" % [
			MAX_PUBLISHED_IN_RUN, published,
		]
	)
	c.equal(event_ids.size(), published, "one event id allocated per published event")
	c.check(_all_unique(event_ids), "event ids allocated across the run are unique")
	c.check(
		_minimum_spacing(publish_ticks) >= Policy.SLIDE_SPACING_TICKS,
		"published events in the run respect the slide spacing floor"
	)
	c.equal(episode_keys.size(), 1, "the whole run stays inside one episode")
	c.check(episode_keys.has("0:0"), "the single episode key is 0:0")

	c.expects_counters(
		state.counters(),
		{
			"contact_ticks": LOW_DELTA_RUN_TICKS,
			"published_events": 1 + EXPECTED_SLIDES_IN_RUN,
			"slide_events": EXPECTED_SLIDES_IN_RUN,
			"episodes_opened": 1,
			"episodes_closed": 0,
			"suppressed_onset": 0,
			"suppressed_repeat": 0,
			"suppressed_slide": LOW_DELTA_RUN_TICKS - 1 - EXPECTED_SLIDES_IN_RUN,
			"suppressed_low_delta": LOW_DELTA_RUN_TICKS - 1 - EXPECTED_SLIDES_IN_RUN,
			"observing_ticks": 0,
			"idle_ticks": 0,
		},
		"low-delta run"
	)
	var car: Variant = state.cars[CAR_ID]
	c.equal(car.event_seq, EXPECTED_SLIDES_IN_RUN, "run ends on the last slide event seq")
	c.equal(car.published_in_episode, true, "run keeps the episode published flag")
	c.equal(car.last_contact_tick, LOW_DELTA_RUN_TICKS - 1, "run advances the contact tick")
	c.equal(car.last_tick, LOW_DELTA_RUN_TICKS - 1, "run advances the ordering watermark")
	c.equal(
		car.last_publish_tick,
		EXPECTED_SLIDES_IN_RUN * Policy.SLIDE_SPACING_TICKS,
		"run ends on the last slide publish tick"
	)
	c.equal(car.episode_start_tick, 0, "run records the episode start tick")

	return c.result()


## Scenario 3: a qualifying repeat (severity at or above the repeat floor) may
## publish only once the minimum repeat spacing has elapsed since the last
## published event of the episode.
func _case_repeat_requires_minimum_spacing() -> Dictionary:
	var c := Case.new()
	c.name = "repeat_requires_minimum_spacing"

	var state: Variant = Policy.new_state(0)
	var onset: Dictionary = Policy.evaluate(
		state, Policy.make_input(CAR_ID, 0, true, ONSET_SEVERITY_M_S, UP)
	)
	if not c.expects_ok(onset, "repeat-spacing onset"):
		return c.result()
	state = onset["state"]

	var first_repeat_tick := -1
	var repeat_ids: Array = []
	for tick in range(1, REPEAT_PROBE_TICKS + 1):
		var result: Dictionary = Policy.evaluate(
			state, Policy.make_input(CAR_ID, tick, true, REPEAT_SEVERITY_M_S, UP)
		)
		state = result["state"]
		if not c.expects_ok(result, "repeat probe tick %d" % tick):
			continue
		if str(result["decision_name"]) == "publish_repeat":
			if first_repeat_tick < 0:
				first_repeat_tick = tick
			repeat_ids.append(str(result["event_id"]))
		else:
			c.expects_decision(result, "suppress_repeat", "repeat probe tick %d" % tick)
			c.equal(result["publish"], false, "repeat probe tick %d does not publish" % tick)
			c.equal(result["event_id"], "", "repeat probe tick %d allocates no event id" % tick)

	c.measure("first_repeat_tick", first_repeat_tick)
	c.equal(
		first_repeat_tick,
		Policy.MIN_REPEAT_SPACING_TICKS,
		"a qualifying repeat publishes only after the minimum spacing"
	)
	c.equal(repeat_ids.size(), 1, "one repeat published inside the probe window")
	c.equal(
		str(repeat_ids[0]) if not repeat_ids.is_empty() else "",
		"%s.0.0.1" % Policy.DEFAULT_EVENT_ID_PREFIX,
		"repeat event id sequence"
	)
	c.expects_counters(
		state.counters(),
		{
			"contact_ticks": REPEAT_PROBE_TICKS + 1,
			"published_events": 2,
			"episodes_opened": 1,
			"episodes_closed": 0,
			"suppressed_repeat": REPEAT_PROBE_TICKS - 1,
			"suppressed_low_delta": REPEAT_PROBE_TICKS - 1,
		},
		"repeat-spacing run"
	)

	return c.result()


## Scenario 4: an identical same-tick retry replays the cached decision without
## allocating counters or identity, and a conflicting same-tick input refuses
## without mutating the state.
func _case_same_tick_retry_replays_and_conflict_refuses() -> Dictionary:
	var c := Case.new()
	c.name = "same_tick_retry_replays_and_conflict_refuses"

	var state: Variant = Policy.new_state(0)
	var onset: Dictionary = Policy.evaluate(
		state, Policy.make_input(CAR_ID, 0, true, ONSET_SEVERITY_M_S, UP)
	)
	if not c.expects_ok(onset, "retry-scenario onset"):
		return c.result()
	var settled: Variant = onset["state"]
	var before: Dictionary = settled.to_dictionary()
	var before_counters: Dictionary = settled.counters()

	var retry: Dictionary = Policy.evaluate(
		settled, Policy.make_input(CAR_ID, 0, true, ONSET_SEVERITY_M_S, UP)
	)
	if c.expects_ok(retry, "identical same-tick retry"):
		c.equal(retry["idempotent_retry"], true, "identical retry is replayed")
		c.expects_decision(retry, "publish_onset", "replayed retry")
		c.equal(retry["publish"], true, "replayed retry keeps the publish flag")
		c.equal(retry["event_id"], onset["event_id"], "replayed retry reuses the event id")
		c.equal(retry["episode_key"], onset["episode_key"], "replayed retry reuses the episode key")
		c.equal(retry["episode_seq"], onset["episode_seq"], "replayed retry episode seq")
		c.equal(retry["event_seq"], onset["event_seq"], "replayed retry event seq")
		c.equal(retry["counters"], before_counters, "replayed retry allocates no counters")
		c.equal(
			retry["state"].to_dictionary(),
			before,
			"replayed retry leaves the state serialization identical"
		)
	c.expects_counters(
		before_counters,
		{"contact_ticks": 1, "published_events": 1, "episodes_opened": 1},
		"after replayed retry"
	)

	var conflict: Dictionary = Policy.evaluate(
		settled, Policy.make_input(CAR_ID, 0, true, 4.0, UP)
	)
	c.expects_refusal(conflict, "conflicting_same_tick_input", "conflicting same-tick input")
	c.expects_decision(conflict, "none", "conflicting same-tick decision")
	c.equal(conflict["publish"], false, "conflicting retry does not publish")
	c.equal(conflict["event_id"], "", "conflicting retry allocates no event id")
	c.equal(conflict["idempotent_retry"], false, "conflicting retry is not a replay")
	c.check(
		conflict["diagnostic"].has("previous_input") and conflict["diagnostic"].has("input"),
		"conflicting retry diagnostic carries both inputs"
	)
	c.equal(
		conflict["state"].to_dictionary(),
		before,
		"conflicting retry leaves the state content-identical"
	)
	c.expects_counters(
		conflict["state"].counters(),
		{"contact_ticks": 1, "published_events": 1, "episodes_opened": 1},
		"after conflicting retry"
	)

	var retry_after_refusal: Dictionary = Policy.evaluate(
		settled, Policy.make_input(CAR_ID, 0, true, ONSET_SEVERITY_M_S, UP)
	)
	if c.expects_ok(retry_after_refusal, "identical retry after a refused conflict"):
		c.equal(
			retry_after_refusal["idempotent_retry"],
			true,
			"the refused conflict did not corrupt the retry cache"
		)

	return c.result()


## Scenario 5: a no-witness gap longer than the contact gap budget closes the
## episode, and the next qualifying contact opens a new episode with a new
## episode id.
func _case_gap_closes_then_reopens_with_new_episode_id() -> Dictionary:
	var c := Case.new()
	c.name = "gap_closes_then_reopens_with_new_episode_id"

	var state: Variant = Policy.new_state(0)
	var onset: Dictionary = Policy.evaluate(
		state, Policy.make_input(CAR_ID, 0, true, ONSET_SEVERITY_M_S, UP)
	)
	if not c.expects_ok(onset, "gap-scenario onset"):
		return c.result()
	state = onset["state"]
	var first_event_id := str(onset["event_id"])
	var first_episode_key := str(onset["episode_key"])

	var closed_tick := -1
	for tick in range(1, Policy.MAX_CONTACT_GAP_TICKS + 2):
		var result: Dictionary = Policy.evaluate(
			state, Policy.make_input(CAR_ID, tick, false, ZERO_SEVERITY_M_S, UP)
		)
		state = result["state"]
		if not c.expects_ok(result, "no-witness tick %d" % tick):
			continue
		if tick <= Policy.MAX_CONTACT_GAP_TICKS:
			c.expects_decision(result, "continue_observing", "no-witness tick %d" % tick)
			c.equal(result["publish"], false, "observing tick %d does not publish" % tick)
			c.equal(result["event_id"], "", "observing tick %d allocates no event id" % tick)
		else:
			c.expects_decision(result, "episode_closed", "no-witness tick %d" % tick)
			c.equal(result["episode_key"], "", "closed tick carries no episode key")
			c.equal(result["episode_seq"], -1, "closed tick carries no episode seq")
			c.equal(result["event_id"], "", "closed tick allocates no event id")
			closed_tick = tick
	c.equal(
		closed_tick,
		Policy.MAX_CONTACT_GAP_TICKS + 1,
		"the episode closes one tick past the gap budget"
	)
	c.expects_counters(
		state.counters(),
		{
			"contact_ticks": 1,
			"published_events": 1,
			"episodes_opened": 1,
			"episodes_closed": 1,
			"observing_ticks": Policy.MAX_CONTACT_GAP_TICKS,
			"idle_ticks": 0,
		},
		"gap run before reopen"
	)

	var reopen_tick := Policy.MAX_CONTACT_GAP_TICKS + 2
	var reopened: Dictionary = Policy.evaluate(
		state, Policy.make_input(CAR_ID, reopen_tick, true, ONSET_SEVERITY_M_S, UP)
	)
	if c.expects_ok(reopened, "qualifying contact after the gap"):
		c.expects_decision(reopened, "publish_onset", "contact after the gap")
		c.equal(reopened["episode_key"], "0:1", "the reopened episode key")
		c.check(
			str(reopened["episode_key"]) != first_episode_key,
			"the reopened episode key differs from the closed one"
		)
		c.check(
			str(reopened["event_id"]) != first_event_id,
			"the reopened event id differs from the closed one"
		)
		c.equal(
			reopened["event_id"],
			"%s.0.1.0" % Policy.DEFAULT_EVENT_ID_PREFIX,
			"the reopened event id"
		)
	c.expects_counters(
		reopened["state"].counters(),
		{
			"contact_ticks": 2,
			"published_events": 2,
			"episodes_opened": 2,
			"episodes_closed": 1,
			"observing_ticks": Policy.MAX_CONTACT_GAP_TICKS,
		},
		"gap run after reopen"
	)

	return c.result()


## Scenario 6: a nonempty other_car_id is a car-car pass-through that leaves
## the wall state untouched, and retire() advances the scope generation,
## clears the active episode and never reissues identity.
func _case_pass_through_leaves_state_and_retire_resets() -> Dictionary:
	var c := Case.new()
	c.name = "pass_through_leaves_state_and_retire_resets"

	var state: Variant = Policy.new_state(0)
	var onset: Dictionary = Policy.evaluate(
		state, Policy.make_input(CAR_ID, 0, true, ONSET_SEVERITY_M_S, UP)
	)
	if not c.expects_ok(onset, "pass-through scenario onset"):
		return c.result()
	state = onset["state"]
	var before: Dictionary = state.to_dictionary()

	# Argument 7 of make_input() is the integer region index; region names
	# are accepted by evaluate() only, never through the typed input builder.
	var passthrough: Dictionary = Policy.evaluate(
		state, Policy.make_input(CAR_ID, 1, true, 9.0, UP, OTHER_CAR_ID, REGION_LEFT)
	)
	if c.expects_ok(passthrough, "car-car pass-through evaluate"):
		c.expects_decision(passthrough, "pass_through", "car-car pass-through")
		c.equal(passthrough["publish"], false, "pass-through does not publish")
		c.equal(passthrough["event_id"], "", "pass-through allocates no event id")
		c.equal(passthrough["contact_id"], "", "pass-through allocates no contact id")
		c.equal(passthrough["episode_key"], "", "pass-through carries no episode key")
		c.equal(passthrough["episode_seq"], -1, "pass-through carries no episode seq")
		c.equal(passthrough["event_seq"], -1, "pass-through carries no event seq")
		c.equal(passthrough["idempotent_retry"], false, "pass-through is not a replay")
		c.equal(
			passthrough["diagnostic"]["other_car_id"],
			OTHER_CAR_ID,
			"pass-through diagnostic names the other car"
		)
		c.check(
			not str(passthrough["diagnostic"]["reason"]).is_empty(),
			"pass-through diagnostic carries a reason"
		)
		c.equal(passthrough["region"], REGION_LEFT, "integer region index passes through unchanged")
		c.equal(
			passthrough["state"].to_dictionary(),
			before,
			"pass-through leaves the wall state untouched"
		)
	var car: Variant = state.cars[CAR_ID]
	c.equal(car.episode_active, true, "pass-through keeps the wall episode open")
	c.equal(car.last_tick, 0, "pass-through does not advance the ordering watermark")
	c.equal(car.last_contact_tick, 0, "pass-through does not advance the contact tick")
	c.equal(car.last_publish_tick, 0, "pass-through does not advance the publish tick")

	var retired_result: Dictionary = Policy.retire(state, 5)
	if c.expects_ok(retired_result, "retire evaluate"):
		c.equal(retired_result["code_name"], "none", "retire code name")
		c.equal(retired_result["scope_generation"], 5, "retire reports the new generation")
		c.equal(
			retired_result["diagnostic"]["episodes_closed"],
			1,
			"retire closes the one active episode"
		)
	var retired: Variant = retired_result["state"]
	c.equal(retired.scope_generation, 5, "retire advances the scope generation")
	var retired_car: Variant = retired.cars[CAR_ID]
	c.equal(retired_car.scope_generation, 5, "retire advances the per-car generation")
	c.equal(retired_car.episode_active, false, "retire clears the active episode")
	c.equal(retired_car.episode_counter, -1, "retire clears the episode counter")
	c.equal(retired_car.episode_seq, -1, "retire clears the episode seq")
	c.equal(retired_car.event_seq, -1, "retire clears the event seq")
	c.equal(retired_car.published_in_episode, false, "retire clears the published flag")
	c.equal(retired_car.last_contact_tick, -1, "retire clears the contact tick")
	c.equal(retired_car.last_publish_tick, -1, "retire clears the publish tick")
	c.equal(retired_car.last_tick, -1, "retire clears the retry cache and watermark")
	c.expects_counters(
		retired.counters(),
		{
			"contact_ticks": 1,
			"published_events": 1,
			"episodes_opened": 1,
			"episodes_closed": 1,
			"observing_ticks": 0,
			"idle_ticks": 0,
		},
		"after retire"
	)
	var retired_record: Dictionary = retired.to_dictionary()
	c.equal(retired_record["scope_generation"], 5, "serialized retired generation")
	c.equal(
		retired_record["cars"][CAR_ID]["episode_active"],
		false,
		"serialized retired episode flag"
	)
	c.equal(
		retired_record["cars"][CAR_ID]["last_tick"],
		-1,
		"serialized retired ordering watermark"
	)
	c.equal(
		retired_record["counters"]["episodes_closed"],
		1,
		"serialized retired closed episodes"
	)

	var fresh: Dictionary = Policy.evaluate(
		retired, Policy.make_input(CAR_ID, 0, true, ONSET_SEVERITY_M_S, UP)
	)
	if c.expects_ok(fresh, "contact inside the retired scope"):
		c.equal(fresh["scope_generation"], 5, "evaluate inherits the retired generation")
		c.equal(fresh["episode_key"], "5:0", "episode identity restarts in the new generation")
		c.equal(
			fresh["event_id"],
			"%s.5.0.0" % Policy.DEFAULT_EVENT_ID_PREFIX,
			"event id in the new generation"
		)
		c.check(
			str(fresh["event_id"]) != str(onset["event_id"]),
			"the retired scope never reissues an old event id"
		)

	var regressed: Dictionary = Policy.retire(retired, 4)
	c.expects_refusal(regressed, "scope_generation_regressed", "retire with an older generation")
	c.equal(
		regressed["diagnostic"]["current_generation"],
		5,
		"regressed retire reports the current generation"
	)
	c.equal(
		regressed["diagnostic"]["requested_generation"],
		4,
		"regressed retire reports the requested generation"
	)
	c.equal(
		regressed["state"].to_dictionary(),
		retired_record,
		"regressed retire leaves the state content-identical"
	)

	return c.result()


func _all_unique(values: Array) -> bool:
	var seen: Dictionary = {}
	for value in values:
		if seen.has(value):
			return false
		seen[value] = true
	return true


## Smallest gap between consecutive entries of an ascending tick list. A list
## with fewer than two entries reports a spacing no run can violate.
func _minimum_spacing(ticks: Array) -> int:
	if ticks.size() < 2:
		return 1 << 30
	var ordered := ticks.duplicate()
	ordered.sort()
	var smallest := 1 << 30
	for index in range(1, ordered.size()):
		var gap := int(ordered[index]) - int(ordered[index - 1])
		if gap < smallest:
			smallest = gap
	return smallest


## Scenario 3: the provisional sustained-slide rule. A short low-delta brush
## publishes nothing; a sustained grind whose onset was suppressed publishes
## its first slide heartbeat only after one full slide-spacing interval and
## then one per interval; and the negative control, an exact-zero stream, never
## publishes anything even though the spacing elapses repeatedly.
func _case_sustained_slide_requires_duration_and_skips_zero_delta() -> Dictionary:
	var c := Case.new()
	c.name = "sustained_slide_requires_duration_and_skips_zero_delta"

	# A brush shorter than one slide-spacing interval is not a sustained slide.
	var state: Variant = Policy.new_state(0)
	var brush_published := 0
	for tick in range(SHORT_BRUSH_TICKS):
		var result: Dictionary = Policy.evaluate(
			state, Policy.make_input(CAR_ID, tick, true, LOW_DELTA_SEVERITY_M_S, UP)
		)
		state = result["state"]
		if not c.expects_ok(result, "short brush tick %d" % tick):
			continue
		if bool(result["publish"]):
			brush_published += 1
		if tick == 0:
			c.expects_decision(result, "suppress_onset", "short brush onset")
		else:
			c.expects_decision(result, "suppress_repeat", "short brush tick %d" % tick)
			c.equal(result["publish"], false, "short brush tick %d does not publish" % tick)
			c.equal(result["event_id"], "", "short brush tick %d allocates no event id" % tick)
	c.measure("short_brush_published", brush_published)
	c.equal(brush_published, 0, "a brush shorter than one spacing interval publishes nothing")
	c.expects_counters(
		state.counters(),
		{
			"contact_ticks": SHORT_BRUSH_TICKS,
			"published_events": 0,
			"slide_events": 0,
			"episodes_opened": 1,
			"episodes_closed": 0,
			"suppressed_onset": 1,
			"suppressed_repeat": 0,
			"suppressed_slide": SHORT_BRUSH_TICKS - 1,
			"suppressed_low_delta": SHORT_BRUSH_TICKS,
		},
		"short brush"
	)

	# A sustained grind that never cleared the onset floor: heartbeats start
	# one full spacing interval into the episode, then repeat per interval.
	state = Policy.new_state(0)
	var first_slide_tick := -1
	var slide_ticks: Array = []
	var slide_ids: Array = []
	var grind_published := 0
	for tick in range(SUSTAINED_SLIDE_RUN_TICKS):
		var result: Dictionary = Policy.evaluate(
			state, Policy.make_input(CAR_ID, tick, true, LOW_DELTA_SEVERITY_M_S, UP)
		)
		state = result["state"]
		if not c.expects_ok(result, "sustained grind tick %d" % tick):
			continue
		if bool(result["publish"]):
			grind_published += 1
			if first_slide_tick < 0:
				first_slide_tick = tick
			slide_ticks.append(tick)
			slide_ids.append(str(result["event_id"]))
			c.expects_decision(result, "publish_slide", "sustained grind slide tick %d" % tick)
			c.equal(
				result["episode_key"], "0:0", "sustained grind slide tick %d episode key" % tick
			)
			c.check(
				float(result["severity_m_s"]) > 0.0
				and float(result["severity_m_s"]) < Policy.PUBLISH_FLOOR_M_S,
				"sustained grind slide tick %d carries a sub-floor severity" % tick
			)
		elif tick > 0:
			c.expects_decision(result, "suppress_repeat", "sustained grind tick %d" % tick)
			c.equal(result["publish"], false, "sustained grind tick %d does not publish" % tick)
	c.measure("first_slide_tick", first_slide_tick)
	c.measure("sustained_grind_published", grind_published)
	c.equal(
		first_slide_tick,
		Policy.SLIDE_SPACING_TICKS,
		"the first slide heartbeat waits one full spacing interval"
	)
	c.equal(slide_ticks.size(), 2, "the sustained run publishes two slide heartbeats")
	c.equal(
		slide_ids,
		[
			"%s.0.0.0" % Policy.DEFAULT_EVENT_ID_PREFIX,
			"%s.0.0.1" % Policy.DEFAULT_EVENT_ID_PREFIX,
		],
		"sustained grind slide event ids"
	)
	c.check(
		_minimum_spacing(slide_ticks) >= Policy.SLIDE_SPACING_TICKS,
		"sustained grind slide heartbeats respect the spacing floor"
	)
	c.expects_counters(
		state.counters(),
		{
			"contact_ticks": SUSTAINED_SLIDE_RUN_TICKS,
			"published_events": 2,
			"slide_events": 2,
			"episodes_opened": 1,
			"episodes_closed": 0,
			"suppressed_onset": 1,
			"suppressed_repeat": 0,
			"suppressed_slide": SUSTAINED_SLIDE_RUN_TICKS - 1 - 2,
			"suppressed_low_delta": SUSTAINED_SLIDE_RUN_TICKS - 2,
		},
		"sustained grind"
	)
	var grind_car: Variant = state.cars[CAR_ID]
	c.equal(grind_car.episode_start_tick, 0, "sustained grind records the episode start tick")
	c.equal(
		grind_car.last_publish_tick,
		2 * Policy.SLIDE_SPACING_TICKS,
		"sustained grind ends on the second heartbeat"
	)

	# Negative control: a genuine zero-delta stream never publishes, even
	# though the slide spacing elapses three times over.
	state = Policy.new_state(0)
	var zero_published := 0
	for tick in range(ZERO_DELTA_RUN_TICKS):
		var result: Dictionary = Policy.evaluate(
			state, Policy.make_input(CAR_ID, tick, true, ZERO_SEVERITY_M_S, UP)
		)
		state = result["state"]
		if not c.expects_ok(result, "zero-delta tick %d" % tick):
			continue
		if bool(result["publish"]):
			zero_published += 1
		if tick == 0:
			c.expects_decision(result, "suppress_onset", "zero-delta onset")
		else:
			c.expects_decision(result, "suppress_repeat", "zero-delta tick %d" % tick)
			c.equal(result["publish"], false, "zero-delta tick %d does not publish" % tick)
			c.equal(result["event_id"], "", "zero-delta tick %d allocates no event id" % tick)
			c.equal(result["event_seq"], -1, "zero-delta tick %d allocates no event seq" % tick)
	c.measure("zero_delta_published", zero_published)
	c.equal(
		zero_published,
		0,
		"a genuine zero-delta stream never publishes, however long it runs"
	)
	c.expects_counters(
		state.counters(),
		{
			"contact_ticks": ZERO_DELTA_RUN_TICKS,
			"published_events": 0,
			"slide_events": 0,
			"episodes_opened": 1,
			"episodes_closed": 0,
			"suppressed_onset": 1,
			"suppressed_repeat": ZERO_DELTA_RUN_TICKS - 1,
			"suppressed_slide": 0,
			"suppressed_low_delta": ZERO_DELTA_RUN_TICKS,
		},
		"zero-delta run"
	)

	# The slide rule resumes as soon as a nonzero tangential witness arrives.
	var resumed: Dictionary = Policy.evaluate(
		state, Policy.make_input(CAR_ID, ZERO_DELTA_RUN_TICKS, true, LOW_DELTA_SEVERITY_M_S, UP)
	)
	if c.expects_ok(resumed, "tangential witness after the zero-delta run"):
		c.expects_decision(resumed, "publish_slide", "tangential witness after zero-delta ticks")
		c.equal(resumed["publish"], true, "the resumed slide heartbeat publishes")
		c.equal(
			resumed["event_id"],
			"%s.0.0.0" % Policy.DEFAULT_EVENT_ID_PREFIX,
			"the resumed slide heartbeat takes event seq 0"
		)
		c.equal(
			resumed["episode_key"], "0:0", "the resumed slide heartbeat keeps the episode"
		)

	return c.result()


## Scenario 4: a slide heartbeat and a severe repeat share one cooldown. After
## a published event of any kind, the next published event of the episode waits
## a full spacing interval, whether it is another heartbeat or a severe repeat.
func _case_slide_heartbeat_shares_the_repeat_cooldown() -> Dictionary:
	var c := Case.new()
	c.name = "slide_heartbeat_shares_the_repeat_cooldown"

	var state: Variant = Policy.new_state(0)
	var publish_ticks: Array = []
	var publish_names: Array = []
	var publish_ids: Array = []
	var severe_suppressed := 0
	for tick in range(0, 91):
		var severity := float(LOW_DELTA_SEVERITY_M_S)
		if tick == 0:
			severity = float(ONSET_SEVERITY_M_S)
		elif tick == 60 or tick == 75:
			severity = float(REPEAT_SEVERITY_M_S)
		var result: Dictionary = Policy.evaluate(
			state, Policy.make_input(CAR_ID, tick, true, severity, UP)
		)
		state = result["state"]
		if not c.expects_ok(result, "shared-cooldown tick %d" % tick):
			continue
		if bool(result["publish"]):
			publish_ticks.append(tick)
			publish_names.append(str(result["decision_name"]))
			publish_ids.append(str(result["event_id"]))
		elif tick == 75:
			severe_suppressed += 1
			c.expects_decision(result, "suppress_repeat", "severe witness at tick 75")
			c.equal(result["publish"], false, "the severe witness at tick 75 does not publish")

	c.measure("publish_ticks", publish_ticks.duplicate())
	c.equal(publish_ticks, [0, 30, 60, 90], "only the onset, two heartbeats and one repeat publish")
	c.equal(
		publish_names,
		["publish_onset", "publish_slide", "publish_repeat", "publish_slide"],
		"the shared cooldown interleaves heartbeats and severe repeats"
	)
	c.equal(
		publish_ids,
		[
			"%s.0.0.0" % Policy.DEFAULT_EVENT_ID_PREFIX,
			"%s.0.0.1" % Policy.DEFAULT_EVENT_ID_PREFIX,
			"%s.0.0.2" % Policy.DEFAULT_EVENT_ID_PREFIX,
			"%s.0.0.3" % Policy.DEFAULT_EVENT_ID_PREFIX,
		],
		"event sequences advance across heartbeats and repeats in one episode"
	)
	c.equal(severe_suppressed, 1, "the early severe witness is suppressed once")
	c.check(
		_minimum_spacing(publish_ticks) >= Policy.MIN_REPEAT_SPACING_TICKS,
		"every published event respects the shared spacing floor"
	)
	c.expects_counters(
		state.counters(),
		{
			"contact_ticks": 91,
			"published_events": 4,
			"slide_events": 2,
			"episodes_opened": 1,
			"episodes_closed": 0,
			"suppressed_onset": 0,
			"suppressed_repeat": 1,
			"suppressed_slide": 86,
			"suppressed_low_delta": 87,
			"observing_ticks": 0,
			"idle_ticks": 0,
		},
		"shared-cooldown run"
	)
	var car: Variant = state.cars[CAR_ID]
	c.equal(car.event_seq, 3, "the run ends on event seq 3")
	c.equal(car.last_publish_tick, 90, "the run ends on the last publish tick")
	c.equal(car.episode_start_tick, 0, "the run records the episode start tick")

	return c.result()
