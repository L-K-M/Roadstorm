class_name RaceStateLabChecks
extends RefCounted
## Focused checks for the bounded M4.1 race-state slice. The fixtures are
## original lab data. These checks exercise countdown/grid state, validated
## laps, ranking, deadlines, DNF versus withdrawal, restart, snapshot/restore
## and the committed CourseProgress gate model only; they do not integrate a
## scene, DriveLab, physics, respawn immunity, wrong-way warnings, stuck
## detection or shortcut protection, and they do not claim M4.1 acceptance.

const RaceState := preload("res://src/race/race_state.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")

const TICK_RATE_HZ := 60.0
const STRAIGHT_LENGTH_M := 200.0
const STRAIGHT_GATES := [0.0, 50.0, 100.0, 150.0, 200.0]
const CHECKPOINT_GATES := [0.0, 50.0, 100.0, 150.0, 200.0]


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

	func accepts_state(result: Dictionary, message: String) -> RaceState:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing")),
					str(result.get("error", "")),
				]
			)
			return null
		checks += 1
		if not (result.get("state", null) is RaceState):
			failures.append(message + ": acceptance returned no RaceState")
			return null
		return result["state"]

	func refuses(
		result: Dictionary,
		expected_code: int,
		message: String,
		expected_substring: String = ""
	) -> void:
		checks += 1
		if bool(result.get("ok", true)):
			failures.append(message + ": expected a refusal, got ok")
			return
		checks += 1
		if result.get("state", null) != null:
			failures.append(message + ": refusal returned a partial state")
		checks += 1
		if int(result.get("code", -1)) != expected_code:
			failures.append(
				"%s: expected code %s, got %s (%s)" % [
					message,
					RaceState.refusal_name(expected_code),
					str(result.get("code_name", "missing")),
					str(result.get("error", "")),
				]
			)
		checks += 1
		if str(result.get("error", "")).strip_edges().is_empty():
			failures.append(message + ": refusal carried no readable error")
		checks += 1
		if typeof(result.get("diagnostic", null)) != TYPE_DICTIONARY:
			failures.append(message + ": refusal carried no structured diagnostic")
		if not expected_substring.is_empty():
			checks += 1
			if not str(result.get("error", "")).contains(expected_substring):
				failures.append(
					"%s: diagnostic %s does not mention %s" % [
						message,
						str(result.get("error", "")),
						expected_substring,
					]
				)

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}


var cases_run := 0
var total_checks := 0
var total_failures := 0
var case_results: Array[Dictionary] = []


func run_all() -> Dictionary:
	for call in [
		Callable(self, "_case_countdown_grid_and_go"),
		Callable(self, "_case_normal_laps_and_finish"),
		Callable(self, "_case_skipped_reversed_duplicate_gates"),
		Callable(self, "_case_out_of_order_finish_negative_control"),
		Callable(self, "_case_finish_within_one_tick"),
		Callable(self, "_case_displayed_time_equality_and_exact_ties"),
		Callable(self, "_case_ranking_unfinished_by_progress"),
		Callable(self, "_case_standard_deadline_policy"),
		Callable(self, "_case_wait_for_humans_policy"),
		Callable(self, "_case_withdrawal_vs_dnf"),
		Callable(self, "_case_safety_cap"),
		Callable(self, "_case_exhibition_min_participating_slots"),
		Callable(self, "_case_restart_and_determinism"),
		Callable(self, "_case_snapshot_restore"),
		Callable(self, "_case_malformed_inputs_and_refusals"),
		Callable(self, "_case_course_progress_integration"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"RACE_STATE_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": "roadstorm.race_state_lab.summary.v1",
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"case_results": case_results.duplicate(),
	}


func _failed_case_count() -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


# --- Cases -------------------------------------------------------------------


func _case_countdown_grid_and_go() -> Dictionary:
	var c := Case.new()
	c.name = "countdown_grid_and_go"
	var progress := make_progress(STRAIGHT_GATES, STRAIGHT_LENGTH_M, true)
	var roster := make_roster(["a", "b"])
	var state := c.accepts_state(
		RaceState.build_state(progress, roster, {
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.05,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
		}),
		"countdown state builds"
	)
	if state == null:
		return c.result()
	c.equal(state.phase_name, "grid", "initial phase is grid")
	c.equal(state.race_ticks, 0, "grid race clock is zero")
	c.equal(state.countdown_ticks, 3, "countdown resolves to three ticks at 60 Hz")
	c.equal(state.countdown_ticks_remaining, 3, "countdown remainder starts full")
	c.equal(state.gates.size(), 5, "gate model is copied")

	c.check(bool(state.begin_countdown().get("ok", false)), "begin_countdown succeeds")
	c.equal(state.phase_name, "countdown", "begin_countdown enters countdown")
	var first_tick := advance_checked(c, state, {}, "first countdown tick")
	c.equal(state.countdown_ticks_remaining, 2, "first countdown tick decrements")
	c.equal(state.race_ticks, 0, "race clock stays at zero during countdown")
	var second_tick := advance_checked(c, state, {}, "second countdown tick")
	c.equal(state.countdown_ticks_remaining, 1, "second countdown tick decrements")
	var go_tick := advance_checked(c, state, {}, "third countdown tick")
	c.equal(state.phase_name, "running", "GO transitions to running")
	c.equal(state.race_ticks, 0, "race clock starts at zero at GO")
	c.equal(event_count(go_tick, "race_started"), 1, "race_started event at GO")
	c.equal(event_count(first_tick, "countdown_tick"), 1, "countdown_tick event while counting")

	var again := state.begin_countdown()
	c.refuses(again, RaceState.Refusal.INVALID_TRANSITION, "begin_countdown after GO is refused")

	# A crossing reported during countdown is ignored, not queued for GO.
	var pre := c.accepts_state(
		RaceState.build_state(make_progress([0.0, 200.0], STRAIGHT_LENGTH_M, true), roster, {
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0333333333,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
		}),
		"pre-GO control builds"
	)
	if pre != null:
		pre.begin_countdown()
		var pre_inputs := {}
		add_gate(pre_inputs, "a", 1, STRAIGHT_LENGTH_M)
		advance_checked(c, pre, pre_inputs, "countdown input is accepted without error")
		advance_checked(c, pre, {}, "second pre-GO countdown tick")
		c.equal(pre.phase_name, "running", "pre-GO control reaches running")
		var participant := pre.participant("a")
		c.equal(participant.next_gate_index, 1, "pre-GO gate crossing is ignored")
		c.equal(participant.crossed_gate_count, 1, "only the start gate is crossed before GO")
		var post_inputs := {}
		add_gate(post_inputs, "a", 1, STRAIGHT_LENGTH_M)
		advance_checked(c, pre, post_inputs, "post-GO finish crossing")
		c.equal(participant.status, RaceState.ParticipantStatus.FINISHED, "post-GO finish counts")
	return c.result()


func _case_normal_laps_and_finish() -> Dictionary:
	var c := Case.new()
	c.name = "normal_laps_and_finish"
	var progress := make_progress(STRAIGHT_GATES, STRAIGHT_LENGTH_M, true)
	var state := c.accepts_state(
		RaceState.build_state(progress, make_roster(["a", "b"]), {
			RaceState.OPTION_LAPS: 2,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
		}),
		"two-lap state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()
	c.equal(state.phase_name, "running", "zero countdown starts running")

	var a_gates := [1, 2, 3, 4]
	for tick in range(4):
		var inputs := {}
		add_gate(inputs, "a", a_gates[tick], 50.0 * float(tick + 1))
		if tick < 2:
			add_gate(inputs, "b", tick + 1, 50.0 * float(tick + 1))
		else:
			set_progress(inputs, "b", 100.0)
		advance_checked(c, state, inputs, "lap one tick %d" % tick)
	var participant_a := state.participant("a")
	c.equal(participant_a.lap_index, 1, "a completes lap one")
	c.equal(participant_a.next_gate_index, 1, "a starts lap two at gate one")
	c.equal(participant_a.lap_times_us.size(), 1, "a records one lap time")
	c.close(participant_a.lap_times_us[0], 50000.0, 1.0, "a lap one is three ticks")
	var participant_b := state.participant("b")
	c.equal(participant_b.lap_index, 0, "b is still on lap one")
	c.equal(participant_b.next_gate_index, 3, "b's next gate is three")

	for tick in range(4, 8):
		var inputs := {}
		add_gate(inputs, "a", a_gates[tick - 4], 50.0 * float(tick - 3))
		match tick:
			4:
				add_gate(inputs, "b", 3, 150.0)
			5:
				add_gate(inputs, "b", 4, 200.0)
			6:
				add_gate(inputs, "b", 1, 50.0)
			_:
				add_gate(inputs, "b", 2, 100.0)
		advance_checked(c, state, inputs, "lap two tick %d" % tick)
	c.equal(participant_a.status, RaceState.ParticipantStatus.FINISHED, "a finishes two laps")
	c.equal(participant_a.finish_tick, 7, "a finish tick is seven")
	c.equal(participant_a.finish_sequence, 1, "a is the first finisher")
	c.equal(participant_a.lap_times_us.size(), 2, "a records two lap times")
	c.close(participant_a.lap_times_us[1], 66667.0, 1.0, "a lap two is four ticks")

	for tick in range(8, 10):
		var inputs := {}
		add_gate(inputs, "b", tick - 5, 50.0 * float(tick - 4))
		advance_checked(c, state, inputs, "final lap tick %d" % tick)
	c.equal(participant_b.status, RaceState.ParticipantStatus.FINISHED, "b finishes two laps")
	c.equal(participant_b.finish_tick, 9, "b finish tick is nine")
	c.equal(participant_b.finish_sequence, 2, "b is the second finisher")
	c.close(participant_b.lap_times_us[0], 83333.0, 1.0, "b lap one is five ticks")
	c.close(participant_b.lap_times_us[1], 66667.0, 1.0, "b lap two is four ticks")
	c.equal(state.phase_name, "finished", "race finishes when all participants are terminal")
	c.equal(state.end_reason, "all_terminal", "all_terminal end reason")
	c.equal(state.race_ticks, 10, "race clock counts ten running ticks")

	var results := state.results()
	c.equal(results["ranking"][0], "a", "a ranks first")
	c.equal(results["ranking"][1], "b", "b ranks second")
	c.equal(results["entries"][0]["place"], 1, "a holds place one")
	c.equal(results["entries"][0]["status"], "finished", "a result status is finished")
	c.close(results["entries"][0]["display_time_s"], 0.117, 0.0005, "a display time is rounded to milliseconds")
	c.equal(results["finish_count"], 2, "two finishers")
	c.equal(results["dnf_count"], 0, "no DNFs")
	return c.result()


func _case_skipped_reversed_duplicate_gates() -> Dictionary:
	var c := Case.new()
	c.name = "skipped_reversed_duplicate_gates"
	var state := c.accepts_state(
		RaceState.build_state(
			make_progress(STRAIGHT_GATES, STRAIGHT_LENGTH_M, true),
			make_roster(["a"]),
			{
				RaceState.OPTION_LAPS: 1,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_SAFETY_CAP_SECONDS: null,
			}
		),
		"single participant state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()

	var script := [
		{"gates": [2], "progress": 100.0},
		{"gates": [1], "progress": 50.0},
		{"gates": [1], "progress": 50.0},
		{"gates": [0], "progress": 0.0},
		{"gates": [3], "progress": 150.0},
		{"gates": [2], "progress": 100.0},
		{"gates": [4], "progress": 200.0},
		{"gates": [3], "progress": 150.0},
		{"gates": [4], "progress": 200.0},
	]
	var final_result := {}
	for tick in range(script.size()):
		var step: Dictionary = script[tick]
		var inputs := {}
		set_progress(inputs, "a", float(step["progress"]))
		for gate_index in step["gates"]:
			add_gate(inputs, "a", int(gate_index), float(step["progress"]))
		final_result = advance_checked(c, state, inputs, "gate script tick %d" % tick)

	var participant := state.participant("a")
	c.equal(participant.status, RaceState.ParticipantStatus.FINISHED, "ordered gates eventually finish")
	c.equal(participant.finish_tick, 8, "finish tick is the final scripted tick")
	c.equal(participant.gate_refusal_count, 5, "three skipped and two duplicate refusals")
	c.equal(participant.crossed_gate_count, 5, "all five gates are crossed once")
	c.close(participant.lap_times_us[0], 133333.0, 1.0, "eight-tick lap time")
	c.equal(event_count(final_result, "gate_refused", "a"), 0, "no refusal on the finishing tick")
	c.equal(
		event_count_for_reason(final_result, "gate_refused", "skipped", "a"),
		0,
		"no skipped refusal on the finishing tick"
	)
	c.measurements["refusal_count"] = participant.gate_refusal_count
	return c.result()


func _case_out_of_order_finish_negative_control() -> Dictionary:
	var c := Case.new()
	c.name = "out_of_order_finish_negative_control"
	var state := c.accepts_state(
		RaceState.build_state(
			make_progress([0.0, 50.0, 100.0, 200.0], STRAIGHT_LENGTH_M, true),
			make_roster(["a"]),
			{
				RaceState.OPTION_LAPS: 1,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_SAFETY_CAP_SECONDS: null,
			}
		),
		"negative control state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()

	var inputs_zero := {}
	add_gate(inputs_zero, "a", 3, STRAIGHT_LENGTH_M)
	var result_zero := advance_checked(c, state, inputs_zero, "finish before any checkpoint")
	var participant := state.participant("a")
	c.equal(participant.status, RaceState.ParticipantStatus.ACTIVE, "out-of-order finish does not finish")
	c.equal(participant.lap_index, 0, "out-of-order finish does not complete a lap")
	c.equal(participant.next_gate_index, 1, "expected gate stays at one")

	var inputs_one := {}
	add_gate(inputs_one, "a", 2, 100.0)
	add_gate(inputs_one, "a", 3, STRAIGHT_LENGTH_M)
	var result_one := advance_checked(c, state, inputs_one, "checkpoint two then finish, still skipping one")
	c.equal(participant.status, RaceState.ParticipantStatus.ACTIVE, "skipped checkpoint still refuses the finish")
	c.equal(participant.next_gate_index, 1, "expected gate remains one after the refusal")
	c.equal(participant.gate_refusal_count, 3, "three refusals before the ordered sequence")

	var inputs_two := {}
	add_gate(inputs_two, "a", 1, 50.0)
	advance_checked(c, state, inputs_two, "first checkpoint in order")
	c.equal(participant.next_gate_index, 2, "first checkpoint advances the expected gate")

	var inputs_three := {}
	add_gate(inputs_three, "a", 2, 100.0)
	add_gate(inputs_three, "a", 3, STRAIGHT_LENGTH_M)
	advance_checked(c, state, inputs_three, "remaining ordered checkpoints and finish")
	c.equal(participant.status, RaceState.ParticipantStatus.FINISHED, "ordered finish after refusals counts")
	c.equal(participant.finish_tick, 3, "finish tick is three")
	c.equal(
		event_count_for_reason(result_zero, "gate_refused", "skipped", "a"),
		1,
		"first refusal is skipped"
	)
	c.equal(
		event_count_for_reason(result_one, "gate_refused", "skipped", "a"),
		2,
		"second tick refuses two skipped gates"
	)
	return c.result()


func _case_finish_within_one_tick() -> Dictionary:
	var c := Case.new()
	c.name = "finish_within_one_tick"
	var state := c.accepts_state(
		RaceState.build_state(
			make_progress([0.0, 100.0, 200.0], STRAIGHT_LENGTH_M, true),
			make_roster(["a"]),
			{
				RaceState.OPTION_LAPS: 1,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_SAFETY_CAP_SECONDS: null,
			}
		),
		"one-tick finish state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()
	var inputs := {}
	add_gate(inputs, "a", 1, 100.0)
	add_gate(inputs, "a", 2, 200.0)
	var result := advance_checked(c, state, inputs, "checkpoint and finish in one tick")
	var participant := state.participant("a")
	c.equal(participant.status, RaceState.ParticipantStatus.FINISHED, "finish is detected within the tick")
	c.equal(participant.finish_tick, 0, "finish tick is the same tick")
	c.equal(participant.lap_times_us[0], 0, "zero-tick lap time is zero microseconds")
	c.equal(state.phase_name, "finished", "race finishes in the same tick")
	c.equal(event_count(result, "gate_accepted", "a"), 2, "both gates accepted in the tick")
	c.equal(event_count(result, "finished", "a"), 1, "finished event in the same tick")
	var types := []
	for event in result["events"]:
		types.append(str(event["type"]))
	c.equal(
		str(types),
		str(["gate_accepted", "gate_accepted", "finished", "race_finished"]),
		"event order is checkpoint, finish, race finish"
	)
	return c.result()


func _case_displayed_time_equality_and_exact_ties() -> Dictionary:
	var c := Case.new()
	c.name = "displayed_time_equality_and_exact_ties"
	var state := c.accepts_state(
		RaceState.build_state(
			make_progress([0.0, 200.0], STRAIGHT_LENGTH_M, true),
			make_roster(["a", "b", "c"]),
			{
				RaceState.OPTION_LAPS: 1,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_SAFETY_CAP_SECONDS: null,
				RaceState.OPTION_DISPLAY_TIME_DECIMALS: 0,
			}
		),
		"display-time state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()

	var inputs_zero := {}
	add_gate(inputs_zero, "a", 1, 200.0)
	add_gate(inputs_zero, "b", 1, 200.0)
	advance_checked(c, state, inputs_zero, "a and b tie at tick zero")
	var inputs_one := {}
	add_gate(inputs_one, "c", 1, 200.0)
	advance_checked(c, state, inputs_one, "c finishes at tick one")

	var results := state.results()
	c.equal(results["ranking"][0], "a", "exact tie orders by participant id")
	c.equal(results["ranking"][1], "b", "exact tie still gives distinct places")
	c.equal(results["ranking"][2], "c", "later finisher is third")
	var entries: Array = results["entries"]
	c.equal(entries[0]["finish_tick"], 0, "a finish tick zero")
	c.equal(entries[1]["finish_tick"], 0, "b finish tick zero")
	c.equal(entries[2]["finish_tick"], 1, "c finish tick one")
	c.equal(entries[0]["finish_time_us"], entries[1]["finish_time_us"], "exact internal tie")
	c.equal(entries[0]["display_time_s"], 0.0, "a display time rounds to zero seconds")
	c.equal(entries[1]["display_time_s"], 0.0, "b display time rounds to zero seconds")
	c.equal(entries[2]["display_time_s"], 0.0, "c display time rounds to zero seconds")
	c.equal(entries[0]["place"], 1, "a keeps place one")
	c.equal(entries[1]["place"], 2, "b keeps place two")
	c.equal(results["exact_tie_groups"].size(), 1, "one exact tie group")
	c.equal(results["exact_tie_groups"][0]["finish_tick"], 0, "exact tie group tick")
	c.equal(
		str(results["exact_tie_groups"][0]["participant_ids"]),
		str(["a", "b"]),
		"exact tie group ids"
	)
	c.equal(results["close_finish_pairs"].size(), 2, "two close-finish pairs across exact times")
	c.measurements["exact_tie_groups"] = results["exact_tie_groups"].size()
	c.measurements["close_finish_pairs"] = results["close_finish_pairs"].size()
	return c.result()


func _case_ranking_unfinished_by_progress() -> Dictionary:
	var c := Case.new()
	c.name = "ranking_unfinished_by_progress"
	var state := c.accepts_state(
		RaceState.build_state(
			make_progress(STRAIGHT_GATES, STRAIGHT_LENGTH_M, true),
			make_roster(["a", "b", "c", "d"]),
			{
				RaceState.OPTION_LAPS: 2,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_SAFETY_CAP_SECONDS: 0.2,
			}
		),
		"unfinished ranking state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()
	c.equal(state.safety_cap_tick, 12, "safety cap resolves to twelve ticks")

	for tick in range(12):
		var inputs := {}
		match tick:
			0:
				add_gate(inputs, "a", 1, 50.0)
				add_gate(inputs, "b", 1, 50.0)
				add_gate(inputs, "c", 1, 50.0)
				add_gate(inputs, "d", 1, 50.0)
			1:
				add_gate(inputs, "a", 2, 100.0)
				add_gate(inputs, "b", 2, 100.0)
				add_gate(inputs, "c", 2, 100.0)
				add_gate(inputs, "d", 2, 100.0)
			2:
				add_gate(inputs, "a", 3, 150.0)
				add_gate(inputs, "b", 3, 150.0)
				add_gate(inputs, "c", 3, 150.0)
				add_gate(inputs, "d", 3, 150.0)
			3:
				add_gate(inputs, "a", 4, 200.0)
				add_gate(inputs, "b", 4, 200.0)
				add_gate(inputs, "c", 4, 200.0)
				set_progress(inputs, "d", 190.0)
			4:
				add_gate(inputs, "a", 1, 50.0)
				add_gate(inputs, "b", 1, 50.0)
				add_gate(inputs, "c", 1, 50.0)
				set_progress(inputs, "d", 190.0)
			5:
				add_gate(inputs, "a", 2, 100.0)
				add_gate(inputs, "b", 2, 100.0)
				set_progress(inputs, "c", 180.0)
				set_progress(inputs, "d", 190.0)
			6:
				add_gate(inputs, "a", 3, 150.0)
				set_progress(inputs, "b", 120.0)
				set_progress(inputs, "c", 180.0)
				set_progress(inputs, "d", 190.0)
			7:
				add_gate(inputs, "a", 4, 200.0)
				set_progress(inputs, "b", 120.0)
				set_progress(inputs, "c", 180.0)
				set_progress(inputs, "d", 190.0)
			_:
				set_progress(inputs, "b", 120.0)
				set_progress(inputs, "c", 180.0)
				set_progress(inputs, "d", 190.0)
		advance_checked(c, state, inputs, "ranking tick %d" % tick)

	var results := state.results()
	c.equal(state.phase_name, "finished", "safety cap ends the race")
	c.equal(state.end_reason, "safety_cap", "safety cap end reason")
	c.equal(results["ranking"][0], "a", "finished car ranks first")
	c.equal(results["ranking"][1], "b", "one lap and gate three ranks above gate two")
	c.equal(results["ranking"][2], "c", "one lap and gate two ranks above zero laps")
	c.equal(results["ranking"][3], "d", "zero laps ranks last despite greater raw progress")
	c.equal(results["entries"][0]["status"], "finished", "a finished")
	for index in range(1, 4):
		c.equal(results["entries"][index]["status"], "dnf", "unfinished entry %d is DNF" % index)
		c.equal(results["entries"][index]["dnf_reason"], "safety_cap", "DNF reason is safety_cap")
	c.equal(results["dnf_count"], 3, "three DNFs")
	return c.result()


func _case_standard_deadline_policy() -> Dictionary:
	var c := Case.new()
	c.name = "standard_deadline_policy"
	var state := c.accepts_state(
		RaceState.build_state(
			make_progress([0.0, 200.0], STRAIGHT_LENGTH_M, true),
			make_roster(["a", "b", "c"]),
			{
				RaceState.OPTION_LAPS: 1,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_SAFETY_CAP_SECONDS: null,
				RaceState.OPTION_FINISH_POLICY: "standard",
				RaceState.OPTION_STANDARD_DEADLINE_SECONDS: 0.1,
			}
		),
		"standard deadline state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()
	c.equal(state.deadline_tick, -1, "no deadline before the first finisher")

	for tick in range(12):
		var inputs := {}
		if tick == 5:
			add_gate(inputs, "a", 1, 200.0)
		elif tick == 11:
			add_gate(inputs, "b", 1, 200.0)
		else:
			set_progress(inputs, "a", 200.0)
			set_progress(inputs, "b", 200.0)
			set_progress(inputs, "c", 190.0)
		advance_checked(c, state, inputs, "standard deadline tick %d" % tick)

	c.equal(state.first_finish_tick, 5, "first finish tick is five")
	c.equal(state.deadline_tick, 11, "deadline is first finish plus six ticks")
	c.equal(state.deadline_reason, "standard_deadline", "standard deadline reason")
	c.equal(state.phase_name, "finished", "deadline ends the race")
	c.equal(state.end_reason, "standard_deadline", "standard deadline end reason")
	var participant_a := state.participant("a")
	var participant_b := state.participant("b")
	var participant_c := state.participant("c")
	c.equal(participant_a.status, RaceState.ParticipantStatus.FINISHED, "a finished")
	c.equal(participant_b.status, RaceState.ParticipantStatus.FINISHED, "b finished exactly at the deadline")
	c.equal(participant_b.finish_tick, 11, "b's deadline finish tick counts")
	c.equal(participant_c.status, RaceState.ParticipantStatus.DNF, "c is DNF")
	c.equal(participant_c.dnf_reason, "deadline", "c DNF reason is deadline")
	var results := state.results()
	c.equal(results["ranking"][0], "a", "a ranks first")
	c.equal(results["ranking"][1], "b", "b ranks second")
	c.equal(results["ranking"][2], "c", "c ranks last")
	c.equal(results["finish_count"], 2, "two finishers")
	c.equal(results["dnf_count"], 1, "one DNF")
	return c.result()


func _case_wait_for_humans_policy() -> Dictionary:
	var c := Case.new()
	c.name = "wait_for_humans_policy"
	var roster := make_roster(["h1", "h2", "ai1", "ai2", "ai3"], ["h1", "h2"])
	var state := c.accepts_state(
		RaceState.build_state(
			make_progress([0.0, 200.0], STRAIGHT_LENGTH_M, true),
			roster,
			{
				RaceState.OPTION_LAPS: 1,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_SAFETY_CAP_SECONDS: null,
				RaceState.OPTION_FINISH_POLICY: "wait_for_humans",
				RaceState.OPTION_STANDARD_DEADLINE_SECONDS: 0.2,
				RaceState.OPTION_WAIT_FOR_HUMANS_DEADLINE_SECONDS: 0.5,
			}
		),
		"wait-for-humans state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()

	for tick in range(21):
		var inputs := {}
		if tick == 5:
			add_gate(inputs, "h1", 1, 200.0)
		elif tick == 10:
			add_gate(inputs, "ai1", 1, 200.0)
		elif tick == 15:
			add_gate(inputs, "ai2", 1, 200.0)
		elif tick == 20:
			add_gate(inputs, "h2", 1, 200.0)
		advance_checked(c, state, inputs, "wait-for-humans tick %d" % tick)

	c.equal(state.first_finish_tick, 5, "first finish is h1 at tick five")
	c.equal(state.last_human_finish_tick, 20, "last human finish is h2 at tick twenty")
	c.equal(state.deadline_tick, 20, "deadline is the later of standard and last human")
	c.equal(state.deadline_reason, "wait_for_humans_deadline", "wait-for-humans deadline reason")
	c.equal(state.phase_name, "finished", "recomputed deadline ends the race")
	c.equal(state.end_reason, "wait_for_humans_deadline", "wait-for-humans end reason")
	var ai1 := state.participant("ai1")
	var ai2 := state.participant("ai2")
	var ai3 := state.participant("ai3")
	c.equal(ai1.status, RaceState.ParticipantStatus.FINISHED, "ai1 is not retired early")
	c.equal(ai2.status, RaceState.ParticipantStatus.FINISHED, "ai2 finishes after the standard deadline")
	c.equal(ai3.status, RaceState.ParticipantStatus.DNF, "ai3 is DNF at the last-human deadline")
	c.equal(ai3.dnf_reason, "deadline", "ai3 DNF reason is deadline")
	var results := state.results()
	c.equal(results["ranking"][0], "h1", "h1 ranks first")
	c.equal(results["ranking"][3], "h2", "h2 ranks fourth")
	c.equal(results["ranking"][4], "ai3", "ai3 ranks last")
	c.equal(results["finish_count"], 4, "four finishers")
	c.equal(results["dnf_count"], 1, "one DNF")

	# A human withdrawal is a last-active-human departure: the wait-for-humans
	# cap no longer applies and the deadline pulls back to the standard deadline.
	var departure := c.accepts_state(
		RaceState.build_state(
			make_progress([0.0, 200.0], STRAIGHT_LENGTH_M, true),
			make_roster(["h1", "h2", "ai"], ["h1", "h2"]),
			{
				RaceState.OPTION_LAPS: 1,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_SAFETY_CAP_SECONDS: null,
				RaceState.OPTION_FINISH_POLICY: "wait_for_humans",
				RaceState.OPTION_STANDARD_DEADLINE_SECONDS: 0.1,
				RaceState.OPTION_WAIT_FOR_HUMANS_DEADLINE_SECONDS: 0.5,
			}
		),
		"last-human departure state builds"
	)
	if departure != null:
		departure.begin_countdown()
		for tick in range(12):
			var inputs := {}
			if tick == 5:
				add_gate(inputs, "h1", 1, 200.0)
			if tick == 8:
				var withdrawn := departure.withdraw("h2")
				c.check(bool(withdrawn.get("ok", false)), "departure withdrawal succeeds")
			if departure.phase_name != "finished":
				advance_checked(c, departure, inputs, "departure tick %d" % tick)
		c.equal(
			departure.participant("h2").status,
			RaceState.ParticipantStatus.WITHDRAWN,
			"departed human is withdrawn"
		)
		c.equal(
			departure.participant("ai").status,
			RaceState.ParticipantStatus.DNF,
			"ai is DNF after the departure deadline"
		)
		c.equal(departure.participant("ai").dnf_reason, "deadline", "ai DNF reason is deadline")
		c.equal(
			departure.deadline_tick,
			11,
			"departure deadline pulls back to the standard deadline"
		)
		c.equal(
			departure.end_reason,
			"wait_for_humans_deadline",
			"departure end reason"
		)
		c.equal(departure.phase_name, "finished", "departure race ends finished")
	return c.result()


func _case_withdrawal_vs_dnf() -> Dictionary:
	var c := Case.new()
	c.name = "withdrawal_vs_dnf"
	var progress := make_progress([0.0, 200.0], STRAIGHT_LENGTH_M, true)
	var roster := make_roster(["h1", "h2", "ai"], ["h1", "h2"])

	# Voluntary withdrawal is a retirement, not a DNF.
	var withdrawal := c.accepts_state(
		RaceState.build_state(progress, roster, {
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
		}),
		"withdrawal state builds"
	)
	if withdrawal != null:
		withdrawal.begin_countdown()
		for tick in range(9):
			var inputs := {}
			if tick == 5:
				add_gate(inputs, "h1", 1, 200.0)
			elif tick == 8:
				add_gate(inputs, "ai", 1, 200.0)
			if tick == 6:
				var withdrawn := withdrawal.withdraw("h2")
				c.check(bool(withdrawn.get("ok", false)), "withdrawal succeeds while running")
				c.equal(withdrawn["events"][0]["type"], "withdrawn", "withdrawn event published")
			advance_checked(c, withdrawal, inputs, "withdrawal tick %d" % tick)
		var h2 := withdrawal.participant("h2")
		c.equal(h2.status, RaceState.ParticipantStatus.WITHDRAWN, "h2 is withdrawn")
		c.equal(h2.dnf_reason, "", "a withdrawal carries no DNF reason")
		c.equal(h2.withdrawn_tick, 6, "withdrawal tick is recorded")
		c.equal(withdrawal.end_reason, "all_terminal", "withdrawal race ends all_terminal")
		var withdrawal_results := withdrawal.results()
		c.equal(withdrawal_results["withdrawn_count"], 1, "one withdrawal")
		c.equal(withdrawal_results["dnf_count"], 0, "no DNF in the withdrawal scenario")
		c.equal(withdrawal_results["ranking"][2], "h2", "withdrawn entry ranks by progress")

	# A deadline retirement is a DNF, not a withdrawal.
	var dnf := c.accepts_state(
		RaceState.build_state(progress, roster, {
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
			RaceState.OPTION_STANDARD_DEADLINE_SECONDS: 0.1,
		}),
		"DNF state builds"
	)
	if dnf != null:
		dnf.begin_countdown()
		for tick in range(12):
			var inputs := {}
			if tick == 5:
				add_gate(inputs, "h1", 1, 200.0)
			advance_checked(c, dnf, inputs, "DNF tick %d" % tick)
		var h2_dnf := dnf.participant("h2")
		var ai_dnf := dnf.participant("ai")
		c.equal(h2_dnf.status, RaceState.ParticipantStatus.DNF, "h2 is DNF")
		c.equal(h2_dnf.dnf_reason, "deadline", "h2 DNF reason is deadline")
		c.equal(h2_dnf.withdrawn_tick, -1, "a DNF is not a withdrawal")
		c.equal(ai_dnf.status, RaceState.ParticipantStatus.DNF, "ai is DNF")
		c.equal(dnf.end_reason, "standard_deadline", "DNF race end reason")
		var dnf_results := dnf.results()
		c.equal(dnf_results["dnf_count"], 2, "two DNFs")
		c.equal(dnf_results["withdrawn_count"], 0, "no withdrawals")
	return c.result()


func _case_safety_cap() -> Dictionary:
	var c := Case.new()
	c.name = "safety_cap"
	var state := c.accepts_state(
		RaceState.build_state(
			make_progress([0.0, 200.0], STRAIGHT_LENGTH_M, true),
			make_roster(["a", "b"]),
			{
				RaceState.OPTION_LAPS: 1,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_FINISH_POLICY: "none",
				RaceState.OPTION_SAFETY_CAP_SECONDS: 0.2,
			}
		),
		"safety cap state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()
	c.equal(state.safety_cap_tick, 12, "safety cap resolves to twelve ticks")
	c.equal(state.safety_cap_ticks_remaining, 12, "safety cap remainder starts full")
	var first := {}
	set_progress(first, "a", 200.0)
	set_progress(first, "b", 190.0)
	advance_checked(c, state, first, "first capped tick")
	c.equal(state.safety_cap_ticks_remaining, 11, "safety cap remainder decrements")

	for tick in range(1, 12):
		var inputs := {}
		set_progress(inputs, "a", 200.0)
		set_progress(inputs, "b", 190.0)
		if tick == 11:
			add_gate(inputs, "a", 1, 200.0)
		advance_checked(c, state, inputs, "safety cap tick %d" % tick)

	c.equal(state.phase_name, "finished", "safety cap ends the race")
	c.equal(state.end_reason, "safety_cap", "safety cap end reason")
	var participant_a := state.participant("a")
	var participant_b := state.participant("b")
	c.equal(participant_a.status, RaceState.ParticipantStatus.FINISHED, "a finishes on the last capped tick")
	c.equal(participant_a.finish_tick, 11, "a finish tick is the last capped tick")
	c.equal(participant_b.status, RaceState.ParticipantStatus.DNF, "b is DNF at the cap")
	c.equal(participant_b.dnf_reason, "safety_cap", "b DNF reason is safety_cap")
	return c.result()


func _case_exhibition_min_participating_slots() -> Dictionary:
	var c := Case.new()
	c.name = "exhibition_min_participating_slots"
	var progress := make_progress([0.0, 200.0], STRAIGHT_LENGTH_M, true)
	var roster := make_roster(["h1", "h2", "ai"], ["h1", "h2"])

	# Three required slots: one withdrawal ends the exhibition and leaves the
	# still-active car unclassified rather than a DNF.
	var strict := c.accepts_state(
		RaceState.build_state(progress, roster, {
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
			RaceState.OPTION_MIN_PARTICIPATING_SLOTS: 3,
		}),
		"strict exhibition state builds"
	)
	if strict != null:
		strict.begin_countdown()
		for tick in range(7):
			var inputs := {}
			if tick == 5:
				add_gate(inputs, "h1", 1, 200.0)
			if tick == 6:
				var withdrawn := strict.withdraw("h2")
				c.check(bool(withdrawn.get("ok", false)), "strict exhibition withdrawal succeeds")
			if strict.phase_name != "finished":
				advance_checked(c, strict, inputs, "strict exhibition tick %d" % tick)
		var ai := strict.participant("ai")
		c.equal(ai.status, RaceState.ParticipantStatus.UNCLASSIFIED, "active car is unclassified")
		c.equal(ai.dnf_reason, "exhibition_ended", "unclassified reason is exhibition_ended")
		c.equal(strict.phase_name, "finished", "exhibition ends explicitly")
		c.equal(strict.end_reason, "insufficient_participants", "insufficient participants end reason")

	# Two required slots: the same withdrawal leaves two participants, so the
	# exhibition continues and the active car can still finish.
	var relaxed := c.accepts_state(
		RaceState.build_state(progress, roster, {
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
			RaceState.OPTION_MIN_PARTICIPATING_SLOTS: 2,
		}),
		"relaxed exhibition state builds"
	)
	if relaxed != null:
		relaxed.begin_countdown()
		for tick in range(8):
			var inputs := {}
			if tick == 5:
				add_gate(inputs, "h1", 1, 200.0)
			elif tick == 7:
				add_gate(inputs, "ai", 1, 200.0)
			if tick == 6:
				relaxed.withdraw("h2")
			advance_checked(c, relaxed, inputs, "relaxed exhibition tick %d" % tick)
		var ai_relaxed := relaxed.participant("ai")
		c.equal(ai_relaxed.status, RaceState.ParticipantStatus.FINISHED, "relaxed exhibition ai finishes")
		c.equal(relaxed.end_reason, "all_terminal", "relaxed exhibition ends all_terminal")
	return c.result()


func _case_restart_and_determinism() -> Dictionary:
	var c := Case.new()
	c.name = "restart_and_determinism"
	var progress := make_progress(STRAIGHT_GATES, STRAIGHT_LENGTH_M, true)
	var options := {
		RaceState.OPTION_LAPS: 2,
		RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
		RaceState.OPTION_SAFETY_CAP_SECONDS: null,
	}
	var first := c.accepts_state(
		RaceState.build_state(progress, make_roster(["a", "b"]), options),
		"determinism first state builds"
	)
	var second := c.accepts_state(
		RaceState.build_state(progress, make_roster(["a", "b"]), options),
		"determinism second state builds"
	)
	if first == null or second == null:
		return c.result()
	first.begin_countdown()
	second.begin_countdown()
	for tick in range(10):
		var inputs := {}
		match tick:
			0:
				add_gate(inputs, "a", 1, 50.0)
				add_gate(inputs, "b", 1, 50.0)
			1:
				add_gate(inputs, "a", 2, 100.0)
				add_gate(inputs, "b", 2, 100.0)
			2:
				add_gate(inputs, "a", 3, 150.0)
				set_progress(inputs, "b", 100.0)
			3:
				add_gate(inputs, "a", 4, 200.0)
				set_progress(inputs, "b", 100.0)
			4:
				add_gate(inputs, "a", 1, 50.0)
				add_gate(inputs, "b", 3, 150.0)
			5:
				add_gate(inputs, "a", 2, 100.0)
				add_gate(inputs, "b", 4, 200.0)
			6:
				add_gate(inputs, "a", 3, 150.0)
				add_gate(inputs, "b", 1, 50.0)
			7:
				add_gate(inputs, "a", 4, 200.0)
				add_gate(inputs, "b", 2, 100.0)
			8:
				add_gate(inputs, "b", 3, 150.0)
			9:
				add_gate(inputs, "b", 4, 200.0)
		advance_checked(c, first, inputs, "determinism first tick %d" % tick)
		advance_checked(c, second, inputs, "determinism second tick %d" % tick)
	c.equal(
		JSON.stringify(first.snapshot()),
		JSON.stringify(second.snapshot()),
		"identical input sequences produce identical snapshots"
	)
	c.equal(
		JSON.stringify(first.results()),
		JSON.stringify(second.results()),
		"identical input sequences produce identical results"
	)
	c.equal(first.phase_name, "finished", "determinism run reaches finished")

	var restart_result := first.restart()
	c.check(bool(restart_result.get("ok", false)), "restart succeeds")
	c.equal(first.phase_name, "grid", "restart returns to grid")
	c.equal(first.race_ticks, 0, "restart clears the race clock")
	c.equal(first.end_reason, "", "restart clears the end reason")
	c.equal(first.participant_count, 2, "restart preserves the roster count")
	c.equal(first.laps, 2, "restart preserves the lap count")
	c.equal(first.gates.size(), 5, "restart preserves the gate model")
	c.equal(first.course_id, "lab.race_state", "restart preserves the course id")
	var participant := first.participant("a")
	c.equal(participant.status, RaceState.ParticipantStatus.ACTIVE, "restart reactivates the participant")
	c.equal(participant.lap_index, 0, "restart clears completed laps")
	c.equal(participant.next_gate_index, 1, "restart resets the next gate")
	c.close(participant.progress_m, 0.0, 0.0, "restart clears progress")
	c.equal(participant.lap_times_us.size(), 0, "restart clears lap times")
	c.equal(participant.finish_tick, -1, "restart clears the finish tick")
	c.equal(participant.dnf_reason, "", "restart clears the DNF reason")

	first.begin_countdown()
	for tick in range(10):
		var inputs := {}
		match tick:
			0:
				add_gate(inputs, "a", 1, 50.0)
				add_gate(inputs, "b", 1, 50.0)
			1:
				add_gate(inputs, "a", 2, 100.0)
				add_gate(inputs, "b", 2, 100.0)
			2:
				add_gate(inputs, "a", 3, 150.0)
				set_progress(inputs, "b", 100.0)
			3:
				add_gate(inputs, "a", 4, 200.0)
				set_progress(inputs, "b", 100.0)
			4:
				add_gate(inputs, "a", 1, 50.0)
				add_gate(inputs, "b", 3, 150.0)
			5:
				add_gate(inputs, "a", 2, 100.0)
				add_gate(inputs, "b", 4, 200.0)
			6:
				add_gate(inputs, "a", 3, 150.0)
				add_gate(inputs, "b", 1, 50.0)
			7:
				add_gate(inputs, "a", 4, 200.0)
				add_gate(inputs, "b", 2, 100.0)
			8:
				add_gate(inputs, "b", 3, 150.0)
			9:
				add_gate(inputs, "b", 4, 200.0)
		advance_checked(c, first, inputs, "restart replay tick %d" % tick)
	c.equal(
		JSON.stringify(first.snapshot()),
		JSON.stringify(second.snapshot()),
		"restart plus identical inputs reproduces the original snapshot"
	)
	return c.result()


func _case_snapshot_restore() -> Dictionary:
	var c := Case.new()
	c.name = "snapshot_restore"
	var state := c.accepts_state(
		RaceState.build_state(
			make_progress(STRAIGHT_GATES, STRAIGHT_LENGTH_M, true),
			make_roster(["a", "b"]),
			{
				RaceState.OPTION_LAPS: 2,
				RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
				RaceState.OPTION_SAFETY_CAP_SECONDS: null,
			}
		),
		"snapshot source state builds"
	)
	if state == null:
		return c.result()
	state.begin_countdown()
	for tick in range(6):
		var inputs := {}
		if tick == 0:
			add_gate(inputs, "a", 1, 50.0)
			add_gate(inputs, "b", 1, 50.0)
		elif tick == 1:
			add_gate(inputs, "a", 2, 100.0)
			add_gate(inputs, "b", 2, 100.0)
		elif tick == 2:
			add_gate(inputs, "a", 3, 150.0)
		elif tick == 3:
			add_gate(inputs, "a", 4, 200.0)
		elif tick == 4:
			add_gate(inputs, "a", 1, 50.0)
		elif tick == 5:
			add_gate(inputs, "b", 3, 150.0)
		advance_checked(c, state, inputs, "snapshot source tick %d" % tick)
	var snapshot := state.snapshot()
	var restored := c.accepts_state(
		RaceState.restore(snapshot),
		"snapshot restores"
	)
	if restored == null:
		return c.result()
	c.equal(
		JSON.stringify(restored.snapshot()),
		JSON.stringify(snapshot),
		"restored snapshot equals the source snapshot"
	)
	for tick in range(6, 10):
		var inputs := {}
		if tick == 6:
			add_gate(inputs, "a", 2, 100.0)
			add_gate(inputs, "b", 4, 200.0)
		elif tick == 7:
			add_gate(inputs, "a", 3, 150.0)
			add_gate(inputs, "b", 1, 50.0)
		elif tick == 8:
			add_gate(inputs, "a", 4, 200.0)
			add_gate(inputs, "b", 2, 100.0)
		elif tick == 9:
			add_gate(inputs, "b", 3, 150.0)
		advance_checked(c, state, inputs, "source continuation tick %d" % tick)
		advance_checked(c, restored, inputs, "restored continuation tick %d" % tick)
	c.equal(
		JSON.stringify(state.snapshot()),
		JSON.stringify(restored.snapshot()),
		"continued source and restored snapshots stay identical"
	)
	c.equal(
		JSON.stringify(state.results()),
		JSON.stringify(restored.results()),
		"continued source and restored results stay identical"
	)

	var bad_schema := snapshot.duplicate(true)
	bad_schema["schema"] = "bogus"
	c.refuses(RaceState.restore(bad_schema), RaceState.Refusal.BAD_SNAPSHOT, "wrong snapshot schema is refused")
	var missing_key := snapshot.duplicate(true)
	missing_key.erase("race_ticks")
	c.refuses(RaceState.restore(missing_key), RaceState.Refusal.BAD_SNAPSHOT, "missing snapshot key is refused")
	var bad_phase := snapshot.duplicate(true)
	bad_phase["phase"] = 99
	c.refuses(RaceState.restore(bad_phase), RaceState.Refusal.BAD_SNAPSHOT, "unknown snapshot phase is refused")
	var bad_gates := snapshot.duplicate(true)
	(bad_gates["gates"][1] as Dictionary)["station_s"] = 500.0
	c.refuses(RaceState.restore(bad_gates), RaceState.Refusal.BAD_SNAPSHOT, "unordered snapshot gates are refused")
	var duplicate_id := snapshot.duplicate(true)
	(duplicate_id["participants"][1] as Dictionary)["participant_id"] = "a"
	c.refuses(RaceState.restore(duplicate_id), RaceState.Refusal.BAD_SNAPSHOT, "duplicate snapshot participant id is refused")
	var bad_finish := snapshot.duplicate(true)
	var finished_entry: Dictionary = bad_finish["participants"][0]
	finished_entry["status"] = RaceState.ParticipantStatus.FINISHED
	finished_entry["lap_index"] = 0
	finished_entry["finish_tick"] = 0
	finished_entry["finish_time_us"] = 0
	finished_entry["finish_sequence"] = 1
	bad_finish["finish_count"] = 1
	bad_finish["first_finish_tick"] = 0
	c.refuses(RaceState.restore(bad_finish), RaceState.Refusal.BAD_SNAPSHOT, "inconsistent snapshot finish is refused")
	c.refuses(RaceState.restore(null), RaceState.Refusal.BAD_SNAPSHOT, "null snapshot is refused")
	return c.result()


func _case_malformed_inputs_and_refusals() -> Dictionary:
	var c := Case.new()
	c.name = "malformed_inputs_and_refusals"
	var roster := make_roster(["a"])
	var valid_progress := make_progress([0.0, 100.0, 200.0], STRAIGHT_LENGTH_M, true)

	c.refuses(
		RaceState.build_state(null, roster),
		RaceState.Refusal.BAD_INPUT,
		"null input is refused"
	)
	c.refuses(
		RaceState.build_state({}, roster),
		RaceState.Refusal.BAD_PROGRESS,
		"empty input is refused"
	)
	c.refuses(
		RaceState.build_state({"lap_length_m": 200.0, "gates": "nope"}, roster),
		RaceState.Refusal.BAD_GATES,
		"non-array gates are refused"
	)
	c.refuses(
		RaceState.build_state(make_progress([0.0], STRAIGHT_LENGTH_M, true), roster),
		RaceState.Refusal.BAD_GATES,
		"single gate is refused"
	)
	c.refuses(
		RaceState.build_state(make_progress([0.0, 150.0, 100.0, 200.0], STRAIGHT_LENGTH_M, true), roster),
		RaceState.Refusal.BAD_GATES,
		"unordered gates are refused"
	)
	c.refuses(
		RaceState.build_state(make_progress([0.0, 100.0, 100.0, 200.0], STRAIGHT_LENGTH_M, true), roster),
		RaceState.Refusal.BAD_GATES,
		"duplicate gates are refused"
	)
	c.refuses(
		RaceState.build_state(make_progress([10.0, 100.0, 200.0], STRAIGHT_LENGTH_M, true), roster),
		RaceState.Refusal.BAD_GATES,
		"missing start line is refused"
	)
	c.refuses(
		RaceState.build_state(make_progress([0.0, 100.0, 190.0], STRAIGHT_LENGTH_M, true), roster),
		RaceState.Refusal.BAD_GATES,
		"missing finish line is refused"
	)
	var nonfinite_gates := make_progress([0.0, 100.0, 200.0], STRAIGHT_LENGTH_M, true)
	(nonfinite_gates["gates"][1] as Dictionary)["station_s"] = NAN
	c.refuses(
		RaceState.build_state(nonfinite_gates, roster),
		RaceState.Refusal.BAD_GATES,
		"nonfinite gate station is refused"
	)
	var wrong_role := make_progress([0.0, 100.0, 200.0], STRAIGHT_LENGTH_M, true)
	(wrong_role["gates"][1] as Dictionary)["role"] = "finish"
	c.refuses(
		RaceState.build_state(wrong_role, roster),
		RaceState.Refusal.BAD_GATES,
		"gate role mismatch is refused"
	)

	var bad_closed := valid_progress.duplicate(true)
	bad_closed["closed"] = 1
	c.refuses(
		RaceState.build_state(bad_closed, roster),
		RaceState.Refusal.BAD_PROGRESS,
		"non-boolean closed flag is refused"
	)
	var bad_course_id := valid_progress.duplicate(true)
	bad_course_id["course_id"] = 7
	c.refuses(
		RaceState.build_state(bad_course_id, roster),
		RaceState.Refusal.BAD_PROGRESS,
		"non-string course id is refused"
	)
	c.refuses(
		RaceState.build_state(valid_progress, []),
		RaceState.Refusal.BAD_PARTICIPANTS,
		"empty roster is refused"
	)
	c.refuses(
		RaceState.build_state(valid_progress, [{"participant_id": "a"}, {"participant_id": "a"}]),
		RaceState.Refusal.BAD_PARTICIPANTS,
		"duplicate participant id is refused"
	)
	c.refuses(
		RaceState.build_state(valid_progress, [{}]),
		RaceState.Refusal.BAD_PARTICIPANTS,
		"missing participant id is refused"
	)
	c.refuses(
		RaceState.build_state(valid_progress, [
			{"participant_id": "a", "grid_slot": 0},
			{"participant_id": "b", "grid_slot": 0},
		]),
		RaceState.Refusal.BAD_PARTICIPANTS,
		"duplicate grid slot is refused"
	)

	c.refuses(
		RaceState.build_state(valid_progress, roster, {RaceState.OPTION_LAPS: 1, "bogus": 1}),
		RaceState.Refusal.BAD_OPTIONS,
		"unknown option is refused"
	)
	c.refuses(
		RaceState.build_state(valid_progress, roster, {RaceState.OPTION_LAPS: 0}),
		RaceState.Refusal.BAD_OPTIONS,
		"zero laps is refused"
	)
	c.refuses(
		RaceState.build_state(valid_progress, roster, {RaceState.OPTION_FINISH_POLICY: "sometimes"}),
		RaceState.Refusal.BAD_OPTIONS,
		"unknown finish policy is refused"
	)
	c.refuses(
		RaceState.build_state(valid_progress, roster, {RaceState.OPTION_STANDARD_DEADLINE_SECONDS: -1.0}),
		RaceState.Refusal.BAD_OPTIONS,
		"negative deadline is refused"
	)
	c.refuses(
		RaceState.build_state(
			make_progress([0.0, 100.0, 200.0], STRAIGHT_LENGTH_M, false),
			roster,
			{RaceState.OPTION_LAPS: 2}
		),
		RaceState.Refusal.BAD_OPTIONS,
		"open course with multiple laps is refused"
	)

	var state := c.accepts_state(
		RaceState.build_state(valid_progress, roster, {
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
		}),
		"valid refusal-control state builds"
	)
	if state == null:
		return c.result()
	c.refuses(
		state.advance_tick({}),
		RaceState.Refusal.INVALID_TRANSITION,
		"advance before the grid is refused"
	)
	state.begin_countdown()
	for tick in range(2):
		var inputs := {}
		add_gate(inputs, "a", tick + 1, 100.0 * float(tick + 1))
		advance_checked(c, state, inputs, "refusal control tick %d" % tick)
	c.equal(state.phase_name, "finished", "refusal control reaches finished")
	c.refuses(
		state.advance_tick({}),
		RaceState.Refusal.INVALID_TRANSITION,
		"advance after finish is refused"
	)

	var tick_state := c.accepts_state(
		RaceState.build_state(valid_progress, roster, {
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
		}),
		"tick validation state builds"
	)
	if tick_state != null:
		tick_state.begin_countdown()
		c.refuses(
			tick_state.advance_tick({"zzz": {}}),
			RaceState.Refusal.UNKNOWN_PARTICIPANT,
			"unknown tick participant is refused"
		)
		c.refuses(
			tick_state.advance_tick({"a": {"progress_m": NAN}}),
			RaceState.Refusal.BAD_TICK,
			"nonfinite tick progress is refused"
		)
		c.refuses(
			tick_state.advance_tick({"a": {"gate_indices": [99]}}),
			RaceState.Refusal.BAD_TICK,
			"out-of-range gate index is refused"
		)
		c.refuses(
			tick_state.advance_tick({"a": {"gate_indices": [1.5]}}),
			RaceState.Refusal.BAD_TICK,
			"non-integer gate index is refused"
		)
		c.refuses(
			tick_state.advance_tick({"a": {"bogus": 1}}),
			RaceState.Refusal.BAD_TICK,
			"unknown tick field is refused"
		)
		c.refuses(
			tick_state.withdraw("zzz"),
			RaceState.Refusal.UNKNOWN_PARTICIPANT,
			"unknown withdrawal participant is refused"
		)
	var grid_withdraw := c.accepts_state(
		RaceState.build_state(valid_progress, roster, {RaceState.OPTION_SAFETY_CAP_SECONDS: null}),
		"grid withdrawal state builds"
	)
	if grid_withdraw != null:
		c.refuses(
			grid_withdraw.withdraw("a"),
			RaceState.Refusal.INVALID_TRANSITION,
			"withdrawal from the grid is refused"
		)
	c.refuses(
		RaceState.restore({"schema": "bogus"}),
		RaceState.Refusal.BAD_SNAPSHOT,
		"bad restore schema is refused"
	)
	return c.result()


func _case_course_progress_integration() -> Dictionary:
	var c := Case.new()
	c.name = "course_progress_integration"
	var frames := []
	for index in range(21):
		var station := 10.0 * float(index)
		frames.append(
			{
				"index": index,
				"s": station,
				"position": Vector3(0.0, 0.0, -station),
				"forward": Vector3(0.0, 0.0, -1.0),
				"right": Vector3(1.0, 0.0, 0.0),
				"up": Vector3(0.0, 1.0, 0.0),
				"width_m": 12.0,
				"bank_deg": 0.0,
				"grade_dy_ds": 0.0,
				"section_id": "lab.race_state.straight",
				"surface_id": "asphalt",
				"sample_role": "authored",
			}
		)
	var table := RoadTransportFrame.FrameTable.make(
		"lab.race_state.straight",
		"0.1.0",
		10.0,
		STRAIGHT_LENGTH_M,
		{},
		frames,
		false
	)
	var progress_result := CourseProgress.build_progress(table, {
		CourseProgress.OPTION_GATE_SPACING_M: 50.0,
		CourseProgress.OPTION_SECTOR_COUNT: 2,
		CourseProgress.OPTION_GRID_COLUMNS: 1,
		CourseProgress.OPTION_GRID_ROWS: 1,
		CourseProgress.OPTION_GRID_MAX_SLOTS: 1,
	})
	c.check(bool(progress_result.get("ok", false)), "course progress builds from the frame table")
	var progress: CourseProgress.Progress = progress_result.get("progress", null)
	if progress == null:
		return c.result()
	c.equal(progress.gate_count, 5, "course progress emits five gates")
	var expected_stations := [0.0, 50.0, 100.0, 150.0, 200.0]
	for index in range(progress.gate_count):
		c.close(
			(progress.gates[index] as CourseProgress.Gate).station_s,
			expected_stations[index],
			0.0,
			"course progress gate station %d" % index
		)
	var expected_roles := ["start", "checkpoint", "checkpoint", "checkpoint", "finish"]
	for index in range(progress.gate_count):
		c.equal(
			(progress.gates[index] as CourseProgress.Gate).role,
			expected_roles[index],
			"course progress gate role %d" % index
		)

	var state := c.accepts_state(
		RaceState.build_state(progress, make_roster(["a", "b"]), {
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
		}),
		"RaceState consumes CourseProgress.Progress"
	)
	if state == null:
		return c.result()
	state.begin_countdown()
	c.equal(state.gates.size(), 5, "RaceState copies the committed gates")
	c.close(state.lap_length_m, STRAIGHT_LENGTH_M, 0.0, "RaceState uses the committed lap length")
	c.equal(state.course_id, "lab.race_state.straight", "RaceState preserves the course id")
	c.equal(state.closed, false, "RaceState preserves the open course flag")

	var a_gates := [1, 2, 3, 4]
	for tick in range(5):
		var inputs := {}
		if tick < 4:
			add_gate(inputs, "a", a_gates[tick], 50.0 * float(tick + 1))
		if tick > 0:
			add_gate(inputs, "b", a_gates[tick - 1], 50.0 * float(tick))
		advance_checked(c, state, inputs, "integration tick %d" % tick)
	var results := state.results()
	c.equal(results["ranking"][0], "a", "integration a ranks first")
	c.equal(results["ranking"][1], "b", "integration b ranks second")
	c.equal(results["finish_count"], 2, "integration both finish")
	c.equal(state.participant("a").finish_tick, 3, "integration a finish tick")
	c.equal(state.participant("b").finish_tick, 4, "integration b finish tick")
	return c.result()


# --- Helpers -----------------------------------------------------------------


static func make_progress(
	p_stations: Array,
	p_lap_length_m: float,
	p_closed: bool = true
) -> Dictionary:
	var gates := []
	for index in range(p_stations.size()):
		var role := "checkpoint"
		if index == 0:
			role = "start"
		elif index == p_stations.size() - 1:
			role = "finish"
		gates.append(
			{
				"station_s": float(p_stations[index]),
				"role": role,
				"gate_index": index,
			}
		)
	return {
		"lap_length_m": p_lap_length_m,
		"gates": gates,
		"closed": p_closed,
		"course_id": "lab.race_state",
		"revision": "0.1.0",
	}


static func make_roster(
	p_ids: Array,
	p_humans: Array = [],
	p_grid_slots: Array = []
) -> Array:
	var roster := []
	for index in range(p_ids.size()):
		var entry := {"participant_id": str(p_ids[index])}
		if p_humans.has(p_ids[index]):
			entry["is_human"] = true
		if index < p_grid_slots.size():
			entry["grid_slot"] = int(p_grid_slots[index])
		roster.append(entry)
	return roster


func advance_checked(
	c: Case,
	state: RaceState,
	inputs: Dictionary,
	message: String
) -> Dictionary:
	var result := state.advance_tick(inputs)
	c.check(bool(result.get("ok", false)), message + ": advance_tick succeeds")
	return result


static func add_gate(
	p_inputs: Dictionary,
	p_participant_id: String,
	p_gate_index: int,
	p_progress_m: float
) -> void:
	if not p_inputs.has(p_participant_id):
		p_inputs[p_participant_id] = {"progress_m": p_progress_m, "gate_indices": []}
	(p_inputs[p_participant_id]["gate_indices"] as Array).append(p_gate_index)
	p_inputs[p_participant_id]["progress_m"] = p_progress_m


static func set_progress(
	p_inputs: Dictionary,
	p_participant_id: String,
	p_progress_m: float
) -> void:
	if not p_inputs.has(p_participant_id):
		p_inputs[p_participant_id] = {"progress_m": p_progress_m, "gate_indices": []}
	else:
		p_inputs[p_participant_id]["progress_m"] = p_progress_m


static func event_count(
	p_result: Dictionary,
	p_type: String,
	p_participant_id: String = ""
) -> int:
	var count := 0
	for event in p_result.get("events", []):
		if not (event is Dictionary):
			continue
		var dict: Dictionary = event
		if str(dict.get("type", "")) != p_type:
			continue
		if p_participant_id != "" and str(dict.get("participant_id", "")) != p_participant_id:
			continue
		count += 1
	return count


static func event_count_for_reason(
	p_result: Dictionary,
	p_type: String,
	p_reason: String,
	p_participant_id: String = ""
) -> int:
	var count := 0
	for event in p_result.get("events", []):
		if not (event is Dictionary):
			continue
		var dict: Dictionary = event
		if str(dict.get("type", "")) != p_type:
			continue
		if str(dict.get("reason", "")) != p_reason:
			continue
		if p_participant_id != "" and str(dict.get("participant_id", "")) != p_participant_id:
			continue
		count += 1
	return count
