class_name SessionLifecycleLabChecks
extends RefCounted
## Focused checks for the bounded M3.3 session-lifecycle slice. The fixtures
## are original lab data. These checks exercise the local-multiplayer rules of
## docs/GAME_DESIGN.md:228-234: the shared pause latch and its gated resume,
## focus loss as pause plus input clear without retirement, disconnect as a
## pause that names the slot, reconnect with fresh neutral input, the
## (kind, index, GUID, name) fingerprint and reused-index refusal, explicit
## replacement by an unowned pad preserving slot settings, per-slot retirement
## returning the participant id for RaceState.withdraw, host succession,
## withdrawal to AI at the event boundary, the RaceState progress gate, the
## OneSlotControls input gate, atomic refusals and deterministic replay. They do
## not integrate a scene, do real device enumeration or hotplug, do not produce
## AI commands and do not claim M3.3 acceptance.

const PlayerRosterScript := preload("res://src/input/player_roster.gd")
const OneSlotControlsScript := preload("res://src/input/one_slot_controls.gd")
const RaceStateScript := preload("res://src/race/race_state.gd")

const DT := 1.0 / 60.0
const TOLERANCE := 1.0e-9
## Digital steering ramp per tick at the OneSlotControls default 4.0/s.
const RAMP_STEP := OneSlotControls.DEFAULT_DIGITAL_RAMP_PER_SECOND * DT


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

	func equal_str(actual: Variant, expected: Variant, message: String) -> void:
		checks += 1
		if str(actual) != str(expected):
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func close(actual: float, expected: float, tolerance: float, message: String) -> void:
		checks += 1
		if absf(actual - expected) > tolerance:
			failures.append(
				"%s (got %.9f expected %.9f tol %.9f)" % [message, actual, expected, tolerance]
			)

	func accepts(result: Dictionary, message: String) -> bool:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing")),
					str(result.get("error", "")),
				]
			)
			return false
		return true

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
		if int(result.get("code", -1)) != expected_code:
			failures.append(
				"%s: expected code %s, got %s (%s)" % [
					message,
					SessionLifecycle.refusal_name(expected_code),
					str(result.get("code_name", "missing")),
					str(result.get("error", "")),
				]
			)
		checks += 1
		if str(result.get("code_name", "")) != SessionLifecycle.refusal_name(expected_code):
			failures.append(
				"%s: code_name %s does not match %s" % [
					message,
					str(result.get("code_name", "")),
					SessionLifecycle.refusal_name(expected_code),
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
					"%s: error %s does not mention %s" % [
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
		Callable(self, "_case_pause_and_resume"),
		Callable(self, "_case_pause_and_resume_refusals"),
		Callable(self, "_case_pause_suppresses_race_and_input"),
		Callable(self, "_case_pause_clears_held_input"),
		Callable(self, "_case_focus_loss_pauses_without_retirement"),
		Callable(self, "_case_focus_loss_while_paused"),
		Callable(self, "_case_focus_gain_without_focus_loss"),
		Callable(self, "_case_disconnect_and_reconnect"),
		Callable(self, "_case_disconnect_pauses_and_names_slot"),
		Callable(self, "_case_lobby_disconnect_blocks_next_attempt"),
		Callable(self, "_case_reconnect_requires_fresh_neutral_input"),
		Callable(self, "_case_reused_index_guid_mismatch"),
		Callable(self, "_case_unowned_pad_replaces_slot_device"),
		Callable(self, "_case_reassign"),
		Callable(self, "_case_retirement_then_new_attempt"),
		Callable(self, "_case_per_slot_retirement_returns_participant"),
		Callable(self, "_case_host_lowest_slot_succession"),
		Callable(self, "_case_deferred_host_succession"),
		Callable(self, "_case_withdrawal_to_ai_at_boundary"),
		Callable(self, "_case_input_sampling_gate"),
		Callable(self, "_case_refusals_are_atomic"),
		Callable(self, "_case_deterministic_replay"),
		Callable(self, "_case_instance_independence"),
		Callable(self, "_case_roster_integration_boundaries"),
	]:
		var outcome: Variant = call.call()
		var result: Dictionary = outcome if outcome is Dictionary else {}
		if not result.has("checks"):
			# A script error aborts the case function and leaves no result;
			# record it as a failed case so the run still ends and exits 1.
			result = {
				"case": String(call.get_method()).trim_prefix("_case_"),
				"pass": false,
				"checks": 1,
				"checks_failed": 1,
				"failures": ["case aborted before returning a result (script error)"],
				"measurements": {},
			}
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"SESSION_LIFECYCLE_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
		for failure in result["failures"]:
			print("SESSION_LIFECYCLE_LAB_FAILURE ", result["case"], ": ", failure)
	return {
		"schema": "roadstorm.session_lifecycle_lab.summary.v1",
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


# --- Pause -------------------------------------------------------------------


func _case_pause_and_resume() -> Dictionary:
	var c := Case.new()
	c.name = "pause_and_resume"
	var lifecycle := SessionLifecycle.new(_roster_with_keyboard())

	c.check(not lifecycle.is_paused(), "pause.initial_state_is_unpaused")
	c.equal(lifecycle.race_advancement_decision()["reason"], "no_live_attempt", "pause.initial_advance_reason")

	# Any human slot may pause; the pause names that slot.
	var pause := lifecycle.request_pause(0)
	c.accepts(pause, "pause.request")
	c.equal(pause["decision"], "pause", "pause.decision_name")
	c.equal(pause["changed"], true, "pause.changed")
	c.equal(pause["slot"], 0, "pause.names_slot")
	c.equal(pause["pause_cause"], SessionLifecycle.PAUSE_CAUSE_PLAYER, "pause.cause")
	c.equal_str(pause["input_cleared_slots"], [0], "pause.input_cleared_slots")
	c.check(lifecycle.is_paused(), "pause.state_is_paused")
	var notice := lifecycle.pause_notice()
	c.equal(notice["cause_slot"], 0, "pause.notice_cause_slot")
	c.equal(notice["can_resume"], true, "pause.notice_can_resume")
	c.equal(lifecycle.race_advancement_decision()["reason"], "paused", "pause.advance_suppressed")
	c.check(not lifecycle.can_advance_race(), "pause.can_advance_false")
	c.equal(lifecycle.input_decision(0)["reason"], "paused", "pause.input_suppressed")
	c.check(not lifecycle.can_sample_input(0), "pause.can_sample_false")

	var resume := lifecycle.request_resume()
	c.accepts(resume, "pause.resume")
	c.equal(resume["decision"], "resume", "pause.resume_decision_name")
	c.check(not lifecycle.is_paused(), "pause.state_is_resumed")
	c.equal(lifecycle.pause_cause(), "", "pause.resume_clears_cause")
	c.equal(lifecycle.race_advancement_decision()["reason"], "no_live_attempt", "pause.resume_advance_reason")
	c.equal(lifecycle.input_decision(0)["reason"], "allowed", "pause.resume_input_allowed")
	c.check(lifecycle.can_sample_input(0), "pause.resume_can_sample")

	# The host shell can also pause without naming a slot.
	var shell_pause := lifecycle.request_pause()
	c.accepts(shell_pause, "pause.shell_request")
	c.equal(shell_pause["slot"], SessionLifecycle.NO_SLOT, "pause.shell_no_slot")
	c.accepts(lifecycle.request_resume(), "pause.shell_resume")
	c.equal(lifecycle.telemetry()["pause_requests"], 2, "pause.telemetry_pause_count")
	c.equal(lifecycle.telemetry()["resume_requests"], 2, "pause.telemetry_resume_count")
	return c.result()


func _case_pause_and_resume_refusals() -> Dictionary:
	var c := Case.new()
	c.name = "pause_and_resume_refusals"
	var lifecycle := SessionLifecycle.new(_roster_with_keyboard())

	var first := lifecycle.request_pause()
	c.accepts(first, "pause_refusal.first_pause")
	var second := lifecycle.request_pause()
	c.refuses(second, SessionLifecycle.Refusal.ALREADY_PAUSED, "pause_refusal.double_pause")
	c.check(lifecycle.is_paused(), "pause_refusal.double_pause_keeps_paused")

	var resume := lifecycle.request_resume()
	c.accepts(resume, "pause_refusal.resume")
	var again := lifecycle.request_resume()
	c.refuses(again, SessionLifecycle.Refusal.NOT_PAUSED, "pause_refusal.resume_while_unpaused")
	c.check(not lifecycle.is_paused(), "pause_refusal.failed_resume_keeps_unpaused")

	c.refuses(lifecycle.request_pause(9), SessionLifecycle.Refusal.INVALID_SLOT, "pause_refusal.invalid_slot")
	c.refuses(lifecycle.request_pause(2), SessionLifecycle.Refusal.EMPTY_SLOT, "pause_refusal.empty_slot")
	c.check(not lifecycle.is_paused(), "pause_refusal.slot_refusals_keep_unpaused")
	c.refuses(
		SessionLifecycle.new().request_pause(0),
		SessionLifecycle.Refusal.NO_ROSTER,
		"pause_refusal.slot_pause_needs_roster"
	)

	var telemetry := lifecycle.telemetry()
	c.equal(telemetry["pause_requests"], 1, "pause_refusal.telemetry_pause_unchanged")
	c.equal(telemetry["resume_requests"], 1, "pause_refusal.telemetry_resume_unchanged")
	c.equal(telemetry["refusals"], 4, "pause_refusal.telemetry_refusal_count")
	return c.result()


func _case_pause_suppresses_race_and_input() -> Dictionary:
	var c := Case.new()
	c.name = "pause_suppresses_race_and_input"
	var race := _race_state(["a"])
	if race == null:
		c.check(false, "pause_race.race_state_builds")
		return c.result()
	var lifecycle := SessionLifecycle.new(_roster_with_keyboard(), race)
	c.accepts(lifecycle.start_attempt(), "pause_race.start_attempt")

	var advanced := lifecycle.advance_race({})
	c.accepts(advanced, "pause_race.advance_before_pause")
	c.check(bool(advanced["race_result"].get("ok", false)), "pause_race.race_result_ok")
	c.equal(race.race_ticks, 1, "pause_race.tick_before_pause")

	c.accepts(lifecycle.request_pause(), "pause_race.pause")
	var before_pause_ticks := race.race_ticks
	var blocked := lifecycle.advance_race({})
	c.refuses(blocked, SessionLifecycle.Refusal.ALREADY_PAUSED, "pause_race.advance_refused_while_paused")
	c.equal(race.race_ticks, before_pause_ticks, "pause_race.race_ticks_unchanged")

	var controls := OneSlotControlsScript.new()
	var sampled_before := lifecycle.sample_input(
		0, controls, 0.0, 1.0, 0.0, 0.0, false, DT
	)
	c.refuses(sampled_before, SessionLifecycle.Refusal.ALREADY_PAUSED, "pause_race.sample_refused_while_paused")

	c.accepts(lifecycle.request_resume(), "pause_race.resume")
	var allowed := lifecycle.advance_race({})
	c.accepts(allowed, "pause_race.advance_after_resume")
	c.equal(race.race_ticks, before_pause_ticks + 1, "pause_race.race_ticks_resume")
	var sampled_after := lifecycle.sample_input(
		0, controls, 0.0, 1.0, 0.0, 0.0, false, DT
	)
	c.accepts(sampled_after, "pause_race.sample_after_resume")
	c.check(sampled_after["command"] != null, "pause_race.command_returned")
	return c.result()


func _case_pause_clears_held_input() -> Dictionary:
	var c := Case.new()
	c.name = "pause_clears_held_input"
	var lifecycle := SessionLifecycle.new(_roster_with_keyboard())
	var controls := OneSlotControlsScript.new()

	# Build held state: a digital steering ramp and a held reset button.
	var held: Dictionary = {}
	for tick in range(5):
		held = lifecycle.sample_input(0, controls, 0.0, 0.0, 0.0, 0.0, true, DT, false, true)
	c.accepts(held, "clear.held_sample")
	if held.get("command") != null:
		c.close(held["command"].steer, 5.0 * RAMP_STEP, TOLERANCE, "clear.ramp_built")
		c.check(held["command"].reset_held, "clear.reset_level_held")
		c.equal(held["input_cleared"], false, "clear.no_clear_before_pause")

	var pause := lifecycle.request_pause(0)
	c.accepts(pause, "clear.pause")
	c.equal_str(pause["input_cleared_slots"], [0], "clear.pause_reports_cleared_slot")
	c.equal_str(lifecycle.snapshot()["input_clear_pending"], [0], "clear.pending_after_pause")
	c.accepts(lifecycle.request_resume(), "clear.resume")

	# The first sample after the pause starts from a cleared ramp, and the
	# continuing reset hold is not a fresh press.
	var after := lifecycle.sample_input(0, controls, 0.0, 0.0, 0.0, 0.0, true, DT, false, true)
	c.accepts(after, "clear.after_sample")
	c.equal(after["input_cleared"], true, "clear.after_reports_clear")
	if after.get("command") != null:
		c.close(after["command"].steer, RAMP_STEP, TOLERANCE, "clear.ramp_restarted")
		c.check(not after["command"].reset_requested, "clear.no_stale_reset_edge")
		c.check(not after["command"].reset_held, "clear.continuing_hold_not_eligible")
	c.equal_str(lifecycle.snapshot()["input_clear_pending"], [], "clear.pending_consumed")

	var next := lifecycle.sample_input(0, controls, 0.0, 0.0, 0.0, 0.0, true, DT, false, true)
	c.accepts(next, "clear.next_sample")
	c.equal(next["input_cleared"], false, "clear.only_once")
	if next.get("command") != null:
		c.close(next["command"].steer, 2.0 * RAMP_STEP, TOLERANCE, "clear.ramp_continues")
	return c.result()


# --- Focus -------------------------------------------------------------------


func _case_focus_loss_pauses_without_retirement() -> Dictionary:
	# The slice before J20 asserted here that focus loss retired the live
	# attempt with reason "focus_loss" and then waited for a host
	# acknowledgement. That assertion was removed on purpose:
	# docs/GAME_DESIGN.md:234 says "Focus loss pauses and releases held input",
	# and switching windows must not cost anyone the race. Focus loss now opens
	# the shared pause and clears input; the attempt stays live.
	var c := Case.new()
	c.name = "focus_loss_pauses_without_retirement"
	var race := _race_state(["a"])
	if race == null:
		c.check(false, "focus.race_state_builds")
		return c.result()
	var lifecycle := SessionLifecycle.new(_roster_with_keyboard(), race)
	c.accepts(lifecycle.start_attempt(), "focus.start_attempt")
	c.accepts(lifecycle.advance_race({}), "focus.advance_before_loss")
	var ticks_before := race.race_ticks

	var lost := lifecycle.on_focus_lost()
	c.accepts(lost, "focus.loss_accepted")
	c.equal(lost["decision"], "focus_lost", "focus.loss_decision_name")
	c.equal(lost["paused_now"], true, "focus.loss_opens_pause")
	c.equal(lost["pause_cause"], SessionLifecycle.PAUSE_CAUSE_FOCUS_LOSS, "focus.loss_cause")
	c.equal_str(lost["input_cleared_slots"], [0], "focus.loss_clears_input")
	c.check(lifecycle.is_paused(), "focus.state_paused")
	c.check(lifecycle.is_focus_lost(), "focus.state_focus_lost")
	c.check(lifecycle.is_attempt_live(), "focus.attempt_still_live")
	c.check(not lifecycle.is_attempt_retired(), "focus.attempt_not_retired")
	c.equal(lifecycle.retirement_reason(), "", "focus.no_retirement_reason")
	c.equal(lifecycle.telemetry()["attempts_retired"], 0, "focus.telemetry_no_retirement")
	c.equal(lifecycle.race_advancement_decision()["reason"], "paused", "focus.advance_paused")
	c.refuses(lifecycle.advance_race({}), SessionLifecycle.Refusal.ALREADY_PAUSED, "focus.advance_refused")
	c.equal(race.race_ticks, ticks_before, "focus.race_ticks_unchanged")
	c.equal(lifecycle.input_decision(0)["reason"], "paused", "focus.input_paused")

	c.refuses(lifecycle.on_focus_lost(), SessionLifecycle.Refusal.ALREADY_FOCUS_LOST, "focus.repeat_loss_refused")
	c.refuses(lifecycle.request_resume(), SessionLifecycle.Refusal.FOCUS_LOST, "focus.resume_gated_while_unfocused")
	c.check(lifecycle.is_paused(), "focus.still_paused_after_refused_resume")

	var gained := lifecycle.on_focus_gained()
	c.accepts(gained, "focus.gain_accepted")
	c.equal(gained["changed"], true, "focus.gain_clears_lost_flag")
	c.check(not lifecycle.is_focus_lost(), "focus.state_focus_returned")
	c.check(lifecycle.is_paused(), "focus.gain_does_not_resume")

	c.accepts(lifecycle.request_resume(), "focus.explicit_resume")
	c.accepts(lifecycle.advance_race({}), "focus.advance_after_resume")
	c.equal(race.race_ticks, ticks_before + 1, "focus.same_attempt_continues")
	c.equal(lifecycle.attempt_sequence(), 1, "focus.no_new_attempt_needed")
	c.equal(lifecycle.input_decision(0)["reason"], "allowed", "focus.input_allowed_after_resume")
	return c.result()


func _case_focus_loss_while_paused() -> Dictionary:
	var c := Case.new()
	c.name = "focus_loss_while_paused"
	var roster := PlayerRosterScript.new()
	roster.join(PlayerRosterScript.Device.keyboard())
	roster.join(PlayerRosterScript.Device.gamepad(0, "lab-guid-a", "Lab Pad A"))
	var lifecycle := SessionLifecycle.new(roster)
	c.accepts(lifecycle.start_attempt(), "focus_paused.start")
	c.accepts(lifecycle.request_pause(1), "focus_paused.player_pause")

	var lost := lifecycle.on_focus_lost()
	c.accepts(lost, "focus_paused.loss")
	c.equal(lost["paused_now"], false, "focus_paused.already_paused")
	c.equal(lifecycle.pause_cause(), SessionLifecycle.PAUSE_CAUSE_PLAYER, "focus_paused.cause_kept")
	c.equal_str(lost["input_cleared_slots"], [0, 1], "focus_paused.input_cleared_again")
	var notice := lifecycle.pause_notice()
	c.equal_str(notice["resume_blockers"], [SessionLifecycle.PAUSE_CAUSE_FOCUS_LOSS], "focus_paused.blocker")
	c.equal(notice["can_resume"], false, "focus_paused.cannot_resume")
	c.refuses(lifecycle.request_resume(), SessionLifecycle.Refusal.FOCUS_LOST, "focus_paused.resume_refused")
	c.accepts(lifecycle.on_focus_gained(), "focus_paused.gain")
	c.equal(lifecycle.pause_notice()["can_resume"], true, "focus_paused.can_resume_after_gain")
	c.accepts(lifecycle.request_resume(), "focus_paused.resume")
	c.check(lifecycle.is_attempt_live(), "focus_paused.attempt_live")
	return c.result()


func _case_focus_gain_without_focus_loss() -> Dictionary:
	var c := Case.new()
	c.name = "focus_gain_without_focus_loss"
	var lifecycle := SessionLifecycle.new(_roster_with_keyboard())

	var gained := lifecycle.on_focus_gained()
	c.accepts(gained, "focus_noop.gain_accepted")
	c.equal(gained["decision"], "focus_gained", "focus_noop.decision_name")
	c.equal(gained["changed"], false, "focus_noop.changed_false")
	c.check(not lifecycle.is_focus_lost(), "focus_noop.not_focus_lost")
	c.check(not lifecycle.is_paused(), "focus_noop.not_paused")

	var resume := lifecycle.request_resume()
	c.refuses(resume, SessionLifecycle.Refusal.NOT_PAUSED, "focus_noop.resume_refused")
	c.equal(lifecycle.decision_count(), 2, "focus_noop.decision_count")
	return c.result()


# --- Disconnect, reconnect, fingerprint, replacement --------------------------


func _case_disconnect_and_reconnect() -> Dictionary:
	var c := Case.new()
	c.name = "disconnect_and_reconnect"
	var roster := PlayerRosterScript.new()
	var keyboard := PlayerRosterScript.Device.keyboard()
	var pad0 := PlayerRosterScript.Device.gamepad(0)
	c.equal(roster.join(keyboard), PlayerRosterScript.Refusal.NONE, "disconnect.keyboard_join")
	c.equal(roster.join(pad0), PlayerRosterScript.Refusal.NONE, "disconnect.pad_join")
	c.equal(
		roster.set_preference(
			keyboard,
			PlayerRosterScript.ControlPreference.built_in(
				PlayerRosterScript.KEYBOARD_ARROWS,
				0.25
			)
		),
		PlayerRosterScript.Refusal.NONE,
		"disconnect.preference_set"
	)
	var lifecycle := SessionLifecycle.new(roster)
	c.check(lifecycle.can_sample_input(0), "disconnect.input_allowed_initially")

	# In the lobby (no live attempt) a disconnect marks and names the slot but
	# does not open the race pause.
	var disconnected := lifecycle.on_device_disconnected(keyboard)
	c.accepts(disconnected, "disconnect.event")
	c.equal(disconnected["slot"], 0, "disconnect.slot")
	c.equal(disconnected["device"], "keyboard", "disconnect.device")
	c.equal(disconnected["available"], false, "disconnect.available_false")
	c.equal(disconnected["paused_now"], false, "disconnect.lobby_no_pause")
	c.equal_str(disconnected["disconnected_slots"], [0], "disconnect.names_slot")
	c.equal(disconnected["fingerprint"]["kind"], "keyboard", "disconnect.fingerprint_kind")
	c.check(not lifecycle.is_paused(), "disconnect.lobby_not_paused")
	c.equal(roster.slot_index_for_device(keyboard), 0, "disconnect.ownership_preserved")
	c.check(roster.device_at(0) != null, "disconnect.slot_still_occupied")
	c.check(lifecycle.is_slot_unavailable(0), "disconnect.slot_unavailable")
	c.equal(lifecycle.input_decision(0)["reason"], "slot_unavailable", "disconnect.input_suppressed")
	c.check(not lifecycle.can_sample_input(0), "disconnect.can_sample_false")
	c.equal(lifecycle.slot_mode(0), "human", "disconnect.mode_stays_human")

	var duplicate := lifecycle.on_device_disconnected(keyboard)
	c.refuses(duplicate, SessionLifecycle.Refusal.DEVICE_ALREADY_UNAVAILABLE, "disconnect.duplicate_refused")
	c.equal(roster.slot_index_for_device(keyboard), 0, "disconnect.duplicate_keeps_ownership")

	var unowned := lifecycle.on_device_disconnected(PlayerRosterScript.Device.gamepad(3))
	c.refuses(unowned, SessionLifecycle.Refusal.DEVICE_NOT_OWNED, "disconnect.unowned_refused")
	c.refuses(
		lifecycle.on_device_disconnected(null),
		SessionLifecycle.Refusal.UNKNOWN_DEVICE,
		"disconnect.null_refused"
	)

	var reconnected := lifecycle.on_device_reconnected(keyboard)
	c.accepts(reconnected, "disconnect.reconnect")
	c.equal(reconnected["slot"], 0, "disconnect.reconnect_slot")
	c.equal(reconnected["available"], true, "disconnect.reconnect_available")
	c.equal(reconnected["preference_restored"], true, "disconnect.preference_restored")
	c.equal(reconnected["neutral_required"], true, "disconnect.reconnect_requires_neutral")
	c.check(not lifecycle.is_slot_unavailable(0), "disconnect.reconnect_clears_marker")
	# Expectation changed by J20: the earlier slice allowed input immediately
	# after reconnect. docs/GAME_DESIGN.md:234 requires fresh button states, so
	# the slot now waits for one neutral sample.
	c.equal(lifecycle.input_decision(0)["reason"], "neutral_required", "disconnect.reconnect_waits_for_neutral")
	var neutral := lifecycle.sample_input(0, OneSlotControlsScript.new(), 0.0, 0.0, 0.0, 0.0, false, DT)
	c.accepts(neutral, "disconnect.neutral_sample")
	c.check(lifecycle.can_sample_input(0), "disconnect.reconnect_input_allowed_after_neutral")
	var preference := roster.preference_for(keyboard)
	c.check(preference != null, "disconnect.preference_present")
	if preference != null:
		c.equal(preference.mapping_id, PlayerRosterScript.KEYBOARD_ARROWS, "disconnect.preference_mapping")
		c.close(preference.deadzone, 0.25, TOLERANCE, "disconnect.preference_deadzone")

	var again := lifecycle.on_device_reconnected(keyboard)
	c.refuses(again, SessionLifecycle.Refusal.DEVICE_ALREADY_AVAILABLE, "disconnect.reconnect_again_refused")
	c.equal(lifecycle.telemetry()["disconnects"], 1, "disconnect.telemetry_disconnects")
	c.equal(lifecycle.telemetry()["reconnects"], 1, "disconnect.telemetry_reconnects")
	return c.result()


func _case_disconnect_pauses_and_names_slot() -> Dictionary:
	var c := Case.new()
	c.name = "disconnect_pauses_and_names_slot"
	var roster := PlayerRosterScript.new()
	var keyboard := PlayerRosterScript.Device.keyboard()
	var pad0 := PlayerRosterScript.Device.gamepad(0, "lab-guid-a", "Lab Pad A")
	var pad1 := PlayerRosterScript.Device.gamepad(1, "lab-guid-b", "Lab Pad B")
	roster.join(keyboard)
	roster.join(pad0)
	roster.join(pad1)
	var race := _race_state(["a", "b", "c"])
	if race == null:
		c.check(false, "pause_disconnect.race_state_builds")
		return c.result()
	var lifecycle := SessionLifecycle.new(roster, race)
	c.accepts(lifecycle.start_attempt(), "pause_disconnect.start")
	c.accepts(lifecycle.advance_race({}), "pause_disconnect.advance")
	var ticks_before := race.race_ticks

	var first := lifecycle.on_device_disconnected(pad0)
	c.accepts(first, "pause_disconnect.first")
	c.equal(first["slot"], 1, "pause_disconnect.names_slot")
	c.equal(first["blocking"], true, "pause_disconnect.blocking")
	c.equal(first["paused_now"], true, "pause_disconnect.opens_pause")
	c.equal(first["pause_cause"], SessionLifecycle.PAUSE_CAUSE_DISCONNECT, "pause_disconnect.cause")
	c.equal_str(first["disconnected_slots"], [1], "pause_disconnect.disconnected_slots")
	c.equal_str(first["input_cleared_slots"], [0, 1, 2], "pause_disconnect.global_input_clear")
	c.equal(first["fingerprint"]["guid"], "lab-guid-a", "pause_disconnect.fingerprint_guid")
	c.equal(first["fingerprint"]["name"], "Lab Pad A", "pause_disconnect.fingerprint_name")
	c.check(lifecycle.is_paused(), "pause_disconnect.paused")
	var notice := lifecycle.pause_notice()
	c.equal(notice["cause"], SessionLifecycle.PAUSE_CAUSE_DISCONNECT, "pause_disconnect.notice_cause")
	c.equal(notice["cause_slot"], 1, "pause_disconnect.notice_slot")
	c.equal_str(notice["resume_blockers"], [SessionLifecycle.PAUSE_CAUSE_DISCONNECT], "pause_disconnect.notice_blockers")
	c.equal(roster.slot_index_for_device(pad0), 1, "pause_disconnect.ownership_retained")
	c.refuses(lifecycle.advance_race({}), SessionLifecycle.Refusal.ALREADY_PAUSED, "pause_disconnect.advance_refused")
	c.equal(race.race_ticks, ticks_before, "pause_disconnect.race_frozen")

	var gated := lifecycle.request_resume()
	c.refuses(gated, SessionLifecycle.Refusal.DISCONNECT_UNRESOLVED, "pause_disconnect.resume_gated", "[1]")
	c.equal_str(gated.get("disconnected_slots", []), [1], "pause_disconnect.resume_names_slot")
	c.check(lifecycle.is_paused(), "pause_disconnect.still_paused")

	var second := lifecycle.on_device_disconnected(pad1)
	c.accepts(second, "pause_disconnect.second")
	c.equal(second["paused_now"], false, "pause_disconnect.second_already_paused")
	c.equal_str(second["disconnected_slots"], [1, 2], "pause_disconnect.names_both")
	c.equal(lifecycle.pause_notice()["cause_slot"], 1, "pause_disconnect.opening_slot_kept")
	c.refuses(lifecycle.request_resume(), SessionLifecycle.Refusal.DISCONNECT_UNRESOLVED, "pause_disconnect.resume_gated_both", "[1, 2]")

	var back0 := lifecycle.on_device_reconnected(pad0)
	c.accepts(back0, "pause_disconnect.reconnect_first")
	c.equal_str(back0["disconnected_slots"], [2], "pause_disconnect.one_left")
	c.check(lifecycle.is_paused(), "pause_disconnect.reconnect_does_not_resume")
	c.refuses(lifecycle.request_resume(), SessionLifecycle.Refusal.DISCONNECT_UNRESOLVED, "pause_disconnect.resume_gated_last", "[2]")
	c.accepts(lifecycle.on_device_reconnected(pad1), "pause_disconnect.reconnect_second")
	c.accepts(lifecycle.request_resume(), "pause_disconnect.resume")
	c.accepts(lifecycle.advance_race({}), "pause_disconnect.advance_after_resume")
	c.equal(race.race_ticks, ticks_before + 1, "pause_disconnect.race_continues")
	c.equal(lifecycle.telemetry()["disconnects"], 2, "pause_disconnect.telemetry_disconnects")
	return c.result()


func _case_lobby_disconnect_blocks_next_attempt() -> Dictionary:
	var c := Case.new()
	c.name = "lobby_disconnect_blocks_next_attempt"
	var pad0 := PlayerRosterScript.Device.gamepad(0, "lab-guid-a")

	var roster := _roster_with_keyboard()
	roster.join(pad0)
	var lifecycle := SessionLifecycle.new(roster)
	var lobby := lifecycle.on_device_disconnected(pad0)
	c.accepts(lobby, "lobby.disconnect")
	c.equal(lobby["paused_now"], false, "lobby.no_pause")
	c.equal_str(lifecycle.pause_notice()["disconnected_slots"], [1], "lobby.slot_named")
	c.refuses(lifecycle.start_attempt(), SessionLifecycle.Refusal.DISCONNECT_UNRESOLVED, "lobby.start_refused", "[1]")
	c.check(not lifecycle.is_attempt_live(), "lobby.no_attempt")
	c.accepts(lifecycle.on_device_reconnected(pad0), "lobby.reconnect")
	c.accepts(lifecycle.start_attempt(), "lobby.start_after_reconnect")

	# An AI-driven slot's controller is not needed: its disconnect neither
	# pauses nor blocks.
	var ai_roster := _roster_with_keyboard()
	ai_roster.join(pad0)
	var ai_lifecycle := SessionLifecycle.new(ai_roster)
	c.accepts(ai_lifecycle.withdraw_to_ai(1), "lobby.ai_withdraw")
	c.accepts(ai_lifecycle.apply_event_boundary(), "lobby.ai_boundary")
	c.accepts(ai_lifecycle.start_attempt(), "lobby.ai_start")
	var ai_disconnect := ai_lifecycle.on_device_disconnected(pad0)
	c.accepts(ai_disconnect, "lobby.ai_disconnect")
	c.equal(ai_disconnect["blocking"], false, "lobby.ai_not_blocking")
	c.equal(ai_disconnect["paused_now"], false, "lobby.ai_no_pause")
	c.check(ai_lifecycle.can_advance_race(), "lobby.ai_race_continues")

	# A slot that retired from the live attempt does not pause the race, but
	# its disconnect blocks the next attempt again.
	var retired_roster := _roster_with_keyboard()
	retired_roster.join(pad0)
	var retired := SessionLifecycle.new(retired_roster)
	c.accepts(retired.bind_participant(1, "pad_player"), "lobby.retired_bind")
	c.accepts(retired.start_attempt(), "lobby.retired_start")
	c.accepts(retired.retire_slot(1, "withdrew"), "lobby.retired_retire")
	var retired_disconnect := retired.on_device_disconnected(pad0)
	c.accepts(retired_disconnect, "lobby.retired_disconnect")
	c.equal(retired_disconnect["paused_now"], false, "lobby.retired_no_pause")
	c.accepts(retired.retire_attempt("event_over"), "lobby.retired_attempt_end")
	c.refuses(retired.start_attempt(), SessionLifecycle.Refusal.DISCONNECT_UNRESOLVED, "lobby.retired_blocks_next")
	return c.result()


func _case_reconnect_requires_fresh_neutral_input() -> Dictionary:
	var c := Case.new()
	c.name = "reconnect_requires_fresh_neutral_input"
	var roster := _roster_with_keyboard()
	var pad0 := PlayerRosterScript.Device.gamepad(0, "lab-guid-a")
	roster.join(pad0)
	var lifecycle := SessionLifecycle.new(roster)
	var pad_controls := OneSlotControlsScript.new()
	var keyboard_controls := OneSlotControlsScript.new()
	c.accepts(lifecycle.start_attempt(), "neutral.start")
	c.accepts(lifecycle.sample_input(1, pad_controls, 0.0, 1.0, 0.0, 0.0, false, DT), "neutral.drive_before")

	c.accepts(lifecycle.on_device_disconnected(pad0), "neutral.disconnect")
	var back := lifecycle.on_device_reconnected(pad0)
	c.accepts(back, "neutral.reconnect")
	c.check(lifecycle.is_neutral_required(1), "neutral.required_after_reconnect")
	c.accepts(lifecycle.request_resume(), "neutral.resume")
	c.equal(lifecycle.input_decision(1)["reason"], "neutral_required", "neutral.gate_reason")
	c.check(not lifecycle.can_sample_input(1), "neutral.cannot_drive_yet")

	# Every held control is refused without touching the controls.
	var held_inputs := [
		{"label": "throttle", "steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0, "reset": false, "left": false, "right": false},
		{"label": "brake", "steer": 0.0, "throttle": 0.0, "brake": 0.6, "handbrake": 0.0, "reset": false, "left": false, "right": false},
		{"label": "handbrake", "steer": 0.0, "throttle": 0.0, "brake": 0.0, "handbrake": 0.5, "reset": false, "left": false, "right": false},
		{"label": "stick", "steer": 0.5, "throttle": 0.0, "brake": 0.0, "handbrake": 0.0, "reset": false, "left": false, "right": false},
		{"label": "reset", "steer": 0.0, "throttle": 0.0, "brake": 0.0, "handbrake": 0.0, "reset": true, "left": false, "right": false},
		{"label": "digital_left", "steer": 0.0, "throttle": 0.0, "brake": 0.0, "handbrake": 0.0, "reset": false, "left": true, "right": false},
		{"label": "nan_throttle", "steer": 0.0, "throttle": NAN, "brake": 0.0, "handbrake": 0.0, "reset": false, "left": false, "right": false},
	]
	for held in held_inputs:
		var before := _state_signature(lifecycle)
		var refused := lifecycle.sample_input(
			1, pad_controls,
			float(held["steer"]), float(held["throttle"]), float(held["brake"]), float(held["handbrake"]),
			bool(held["reset"]), DT, bool(held["left"]), bool(held["right"])
		)
		c.refuses(refused, SessionLifecycle.Refusal.NEUTRAL_INPUT_REQUIRED, "neutral.held_%s_refused" % held["label"])
		c.equal_str(_state_signature(lifecycle), before, "neutral.held_%s_atomic" % held["label"])
	c.check(lifecycle.is_neutral_required(1), "neutral.still_required")

	# Resting values inside the stick deadzone and pedal threshold count.
	var neutral := lifecycle.sample_input(1, pad_controls, 0.1, 0.03, 0.0, 0.04, false, DT)
	c.accepts(neutral, "neutral.confirmed_sample")
	c.equal(neutral["neutral_confirmed"], true, "neutral.confirmed_flag")
	c.equal(neutral["input_cleared"], true, "neutral.controls_cleared")
	c.check(not lifecycle.is_neutral_required(1), "neutral.requirement_released")
	c.equal(lifecycle.input_decision(1)["reason"], "allowed", "neutral.gate_open")
	var drive := lifecycle.sample_input(1, pad_controls, 0.0, 1.0, 0.0, 0.0, false, DT)
	c.accepts(drive, "neutral.drive_after")
	if drive.get("command") != null:
		c.close(drive["command"].throttle, 1.0, TOLERANCE, "neutral.throttle_after")
	c.equal(drive["neutral_confirmed"], false, "neutral.confirmed_once")

	# The keyboard slot never disconnected and is not held back.
	var keyboard_drive := lifecycle.sample_input(0, keyboard_controls, 0.0, 1.0, 0.0, 0.0, false, DT)
	c.accepts(keyboard_drive, "neutral.other_slot_unaffected")
	c.equal(lifecycle.telemetry()["neutral_confirmations"], 1, "neutral.telemetry")
	return c.result()


func _case_reused_index_guid_mismatch() -> Dictionary:
	var c := Case.new()
	c.name = "reused_index_guid_mismatch"
	var roster := _roster_with_keyboard()
	var pad_a := PlayerRosterScript.Device.gamepad(1, "lab-guid-a", "Lab Pad A")
	var impostor := PlayerRosterScript.Device.gamepad(1, "lab-guid-b", "Lab Pad B")
	roster.join(pad_a)
	var lifecycle := SessionLifecycle.new(roster)
	c.accepts(lifecycle.start_attempt(), "guid.start")
	c.equal(roster.join(impostor), PlayerRosterScript.Refusal.FINGERPRINT_MISMATCH, "guid.roster_join_refused")

	var before := _state_signature(lifecycle)
	var fake_disconnect := lifecycle.on_device_disconnected(impostor)
	c.refuses(fake_disconnect, SessionLifecycle.Refusal.FINGERPRINT_MISMATCH, "guid.disconnect_refused", "different GUID")
	c.equal_str(_state_signature(lifecycle), before, "guid.disconnect_refusal_atomic")
	c.check(not lifecycle.is_paused(), "guid.no_pause_for_impostor")

	c.accepts(lifecycle.on_device_disconnected(pad_a), "guid.owner_disconnect")
	before = _state_signature(lifecycle)
	var fake_reconnect := lifecycle.on_device_reconnected(impostor)
	c.refuses(fake_reconnect, SessionLifecycle.Refusal.FINGERPRINT_MISMATCH, "guid.reconnect_refused")
	c.equal_str(_state_signature(lifecycle), before, "guid.reconnect_refusal_atomic")
	var diagnostic: Dictionary = fake_reconnect.get("diagnostic", {})
	c.equal(diagnostic.get("owner_fingerprint", {}).get("guid", ""), "lab-guid-a", "guid.diagnostic_owner")
	c.equal(diagnostic.get("presented_fingerprint", {}).get("guid", ""), "lab-guid-b", "guid.diagnostic_presented")
	c.check(lifecycle.is_slot_unavailable(1), "guid.slot_still_disconnected")
	c.refuses(lifecycle.request_resume(), SessionLifecycle.Refusal.DISCONNECT_UNRESOLVED, "guid.resume_still_gated")

	# The reused-index controller can take the slot only explicitly.
	var settings_before := roster.slot_settings(1).to_dictionary()
	var replaced := lifecycle.replace_device(1, impostor)
	c.accepts(replaced, "guid.explicit_replacement")
	c.equal(replaced["resolved_disconnect"], true, "guid.replacement_resolves")
	c.equal(replaced["fingerprint"]["guid"], "lab-guid-b", "guid.new_fingerprint")
	c.equal(replaced["previous_fingerprint"]["guid"], "lab-guid-a", "guid.previous_fingerprint")
	c.check(roster.device_at(1).matches(impostor), "guid.roster_owner_is_new_pad")
	c.equal_str(roster.slot_settings(1).to_dictionary(), settings_before, "guid.settings_preserved")
	c.check(lifecycle.is_neutral_required(1), "guid.replacement_requires_neutral")
	c.refuses(lifecycle.on_device_reconnected(pad_a), SessionLifecycle.Refusal.FINGERPRINT_MISMATCH, "guid.old_pad_now_refused")

	# Names are informational: the recorded controller is accepted under a new
	# display name.
	var renamed_roster := _roster_with_keyboard()
	renamed_roster.join(pad_a)
	var renamed := SessionLifecycle.new(renamed_roster)
	c.accepts(renamed.on_device_disconnected(pad_a), "guid.rename_disconnect")
	c.accepts(
		renamed.on_device_reconnected(PlayerRosterScript.Device.gamepad(1, "lab-guid-a", "Renamed Pad")),
		"guid.rename_reconnect_accepted"
	)
	return c.result()


func _case_unowned_pad_replaces_slot_device() -> Dictionary:
	var c := Case.new()
	c.name = "unowned_pad_replaces_slot_device"
	var roster := PlayerRosterScript.new()
	var keyboard := PlayerRosterScript.Device.keyboard()
	var pad0 := PlayerRosterScript.Device.gamepad(0, "lab-guid-a", "Lab Pad A")
	var pad1 := PlayerRosterScript.Device.gamepad(1, "lab-guid-b", "Lab Pad B")
	var pad2 := PlayerRosterScript.Device.gamepad(2, "lab-guid-c", "Lab Pad C")
	var pad3 := PlayerRosterScript.Device.gamepad(3, "lab-guid-d", "Lab Pad D")
	roster.join(keyboard)
	roster.join(pad0)
	roster.join(pad1)
	var settings := PlayerRosterScript.SlotSettings.new()
	settings.stability_assist = PlayerRosterScript.STABILITY_STRONG
	settings.auto_accelerate = true
	settings.steering_smoothing = 0.3
	settings.camera_mode = PlayerRosterScript.CAMERA_HOOD
	settings.fov_deg = 90.0
	settings.hud_scale = 1.25
	c.equal(roster.set_slot_settings(1, settings), PlayerRosterScript.Refusal.NONE, "replace.settings_set")
	c.equal(
		roster.set_preference(pad0, PlayerRosterScript.ControlPreference.remap(2, 0.3)),
		PlayerRosterScript.Refusal.NONE,
		"replace.pad0_preference"
	)
	var race := _race_state(["a", "b", "c"])
	if race == null:
		c.check(false, "replace.race_state_builds")
		return c.result()
	var lifecycle := SessionLifecycle.new(roster, race)
	c.accepts(lifecycle.bind_participant(1, "b"), "replace.bind")
	c.accepts(lifecycle.start_attempt(), "replace.start")
	c.accepts(lifecycle.on_device_disconnected(pad0), "replace.disconnect")
	var settings_before := roster.slot_settings(1).to_dictionary()

	# Owned or invalid replacements are refused without changing anything.
	var probes := [
		{"label": "owned_elsewhere", "slot": 1, "device": pad1, "code": SessionLifecycle.Refusal.ROSTER_REFUSAL, "roster": PlayerRosterScript.Refusal.DEVICE_ALREADY_OWNED},
		{"label": "own_device", "slot": 1, "device": pad0, "code": SessionLifecycle.Refusal.ROSTER_REFUSAL, "roster": PlayerRosterScript.Refusal.DUPLICATE_DEVICE},
		{"label": "empty_slot", "slot": 3, "device": pad2, "code": SessionLifecycle.Refusal.EMPTY_SLOT, "roster": -1},
		{"label": "invalid_slot", "slot": 9, "device": pad2, "code": SessionLifecycle.Refusal.INVALID_SLOT, "roster": -1},
		{"label": "null_device", "slot": 1, "device": null, "code": SessionLifecycle.Refusal.UNKNOWN_DEVICE, "roster": -1},
	]
	for probe in probes:
		var before := _state_signature(lifecycle)
		var refused := lifecycle.replace_device(int(probe["slot"]), probe["device"])
		c.refuses(refused, int(probe["code"]), "replace.%s_refused" % probe["label"])
		if int(probe["roster"]) != -1:
			c.equal(int(refused.get("roster_code", -1)), int(probe["roster"]), "replace.%s_roster_code" % probe["label"])
		c.equal_str(_state_signature(lifecycle), before, "replace.%s_atomic" % probe["label"])
	c.equal(roster.slot_index_for_device(pad1), 2, "replace.no_stealing")

	var replaced := lifecycle.replace_device(1, pad2)
	c.accepts(replaced, "replace.accepted")
	c.equal(replaced["previous_device"], "gamepad:0", "replace.previous_device")
	c.equal(replaced["device"], "gamepad:2", "replace.new_device")
	c.equal(replaced["resolved_disconnect"], true, "replace.resolves_disconnect")
	c.equal(replaced["neutral_required"], true, "replace.requires_neutral")
	c.check(roster.device_at(1).matches(pad2), "replace.roster_owner")
	c.equal(roster.slot_index_for_device(pad0), -1, "replace.old_pad_owns_nothing")
	c.equal_str(roster.slot_settings(1).to_dictionary(), settings_before, "replace.slot_settings_preserved")
	c.equal(lifecycle.participant_for_slot(1), "b", "replace.participant_preserved")
	c.equal(roster.host_slot(), 0, "replace.host_unchanged")
	c.check(not roster.is_ready(1), "replace.ready_reset")
	var old_preference := roster.preference_for(pad0)
	c.check(old_preference != null and old_preference.mapping_id == "remap_2", "replace.old_preference_kept")
	var new_preference := roster.preference_for(pad2)
	c.check(
		new_preference != null and new_preference.mapping_id == PlayerRosterScript.GAMEPAD_DEFAULT,
		"replace.new_pad_default_preference"
	)
	c.equal_str(lifecycle.unresolved_disconnect_slots(), [], "replace.no_unresolved")
	c.accepts(lifecycle.request_resume(), "replace.resume")
	c.equal(lifecycle.input_decision(1)["reason"], "neutral_required", "replace.gate_neutral")

	# Mid-race replacement is only accepted from the pause menu.
	var live := lifecycle.replace_device(1, pad3)
	c.refuses(live, SessionLifecycle.Refusal.NOT_PAUSED, "replace.live_unpaused_refused")
	c.check(roster.device_at(1).matches(pad2), "replace.live_refusal_keeps_device")

	# Replacing the host slot's device keeps hosting on that slot.
	c.accepts(lifecycle.request_pause(0), "replace.host_pause")
	c.accepts(lifecycle.replace_device(0, pad3), "replace.host_slot_replaced")
	c.equal(roster.host_slot(), 0, "replace.host_kept_on_slot")
	c.equal(roster.slot_index_for_device(keyboard), -1, "replace.keyboard_released")
	c.equal(lifecycle.telemetry()["replacements"], 2, "replace.telemetry")
	return c.result()


func _case_reassign() -> Dictionary:
	var c := Case.new()
	c.name = "reassign"
	var roster := PlayerRosterScript.new()
	var pad0 := PlayerRosterScript.Device.gamepad(0)
	var pad1 := PlayerRosterScript.Device.gamepad(1)
	roster.join(pad0)
	roster.join(pad1)
	var lifecycle := SessionLifecycle.new(roster)

	var moved := lifecycle.reassign_device(pad0, 3)
	c.accepts(moved, "reassign.move")
	c.equal(moved["from_slot"], 0, "reassign.from_slot")
	c.equal(moved["to_slot"], 3, "reassign.to_slot")
	c.equal(roster.slot_index_for_device(pad0), 3, "reassign.roster_slot")
	c.equal(roster.device_at(3).id(), "gamepad:0", "reassign.roster_device")
	c.check(roster.device_at(0) == null, "reassign.old_slot_free")
	c.equal(moved["host_slot"], 3, "reassign.host_follows_device")

	var same := lifecycle.reassign_device(pad0, 3)
	c.accepts(same, "reassign.same_slot_noop")
	c.equal(roster.slot_index_for_device(pad0), 3, "reassign.same_slot_keeps")

	var invalid := lifecycle.reassign_device(pad0, 99)
	c.refuses(invalid, SessionLifecycle.Refusal.INVALID_SLOT, "reassign.invalid_slot_refused")
	c.equal(roster.slot_index_for_device(pad0), 3, "reassign.invalid_slot_keeps")

	var occupied := lifecycle.reassign_device(pad0, 1)
	c.refuses(occupied, SessionLifecycle.Refusal.ROSTER_REFUSAL, "reassign.occupied_refused")
	c.equal(int(occupied["roster_code"]), PlayerRosterScript.Refusal.DEVICE_ALREADY_OWNED, "reassign.roster_code")
	c.equal(roster.slot_index_for_device(pad0), 3, "reassign.occupied_keeps")

	# Lifecycle slot state (disconnect marker, participant) follows the device.
	c.accepts(lifecycle.bind_participant(3, "pad0_player"), "reassign.bind")
	c.accepts(lifecycle.on_device_disconnected(pad0), "reassign.disconnect")
	c.check(lifecycle.is_slot_unavailable(3), "reassign.marker_on_current_slot")
	c.accepts(lifecycle.reassign_device(pad0, 2), "reassign.move_unavailable")
	c.check(lifecycle.is_slot_unavailable(2), "reassign.marker_follows_device")
	c.check(not lifecycle.is_slot_unavailable(3), "reassign.old_marker_cleared")
	c.equal(lifecycle.participant_for_slot(2), "pad0_player", "reassign.participant_follows_device")
	c.equal(lifecycle.participant_for_slot(3), "", "reassign.old_slot_unbound")
	c.equal(roster.slot_index_for_device(pad0), 2, "reassign.roster_after_move")
	c.accepts(lifecycle.on_device_reconnected(pad0), "reassign.reconnect")
	c.check(not lifecycle.is_slot_unavailable(2), "reassign.reconnect_clears_marker")

	# Devices move between slots only in the lobby.
	c.accepts(lifecycle.start_attempt(), "reassign.start_attempt")
	var live := lifecycle.reassign_device(pad1, 0)
	c.refuses(live, SessionLifecycle.Refusal.LOBBY_ONLY, "reassign.live_attempt_refused")
	c.equal(roster.slot_index_for_device(pad1), 1, "reassign.live_refusal_keeps_slot")
	return c.result()


# --- Retirement, host succession, withdrawal ---------------------------------


func _case_retirement_then_new_attempt() -> Dictionary:
	var c := Case.new()
	c.name = "retirement_then_new_attempt"
	var race := _race_state(["a"])
	if race == null:
		c.check(false, "retire.race_state_builds")
		return c.result()
	var lifecycle := SessionLifecycle.new(_roster_with_keyboard(), race)

	var before := race.race_ticks
	var no_attempt := lifecycle.advance_race({})
	c.refuses(no_attempt, SessionLifecycle.Refusal.NO_LIVE_ATTEMPT, "retire.advance_without_attempt_refused")
	c.equal(race.race_ticks, before, "retire.race_ticks_unchanged_without_attempt")

	c.accepts(lifecycle.start_attempt(), "retire.start_attempt")
	c.equal(lifecycle.attempt_sequence(), 1, "retire.attempt_sequence")
	var advanced := lifecycle.advance_race({})
	c.accepts(advanced, "retire.advance_with_attempt")
	c.equal(race.race_ticks, 1, "retire.race_ticks_after_advance")

	var duplicate_start := lifecycle.start_attempt()
	c.refuses(duplicate_start, SessionLifecycle.Refusal.ATTEMPT_ALREADY_LIVE, "retire.duplicate_start_refused")

	var retired := lifecycle.retire_attempt("host_abandoned")
	c.accepts(retired, "retire.retire")
	c.equal(retired["retirement_reason"], "host_abandoned", "retire.reason_recorded")
	c.equal(lifecycle.retirement_reason(), "host_abandoned", "retire.reason_accessor")
	c.check(lifecycle.is_attempt_retired(), "retire.state_retired")
	c.check(not lifecycle.is_attempt_live(), "retire.not_live")

	var retired_ticks := race.race_ticks
	var blocked := lifecycle.advance_race({})
	c.refuses(blocked, SessionLifecycle.Refusal.ATTEMPT_RETIRED, "retire.advance_after_retire_refused")
	c.equal(race.race_ticks, retired_ticks, "retire.race_ticks_unchanged_after_retire")

	var again := lifecycle.retire_attempt("again")
	c.refuses(again, SessionLifecycle.Refusal.NO_LIVE_ATTEMPT, "retire.second_retire_refused")

	c.accepts(lifecycle.start_attempt(), "retire.new_attempt")
	c.equal(lifecycle.attempt_sequence(), 2, "retire.new_attempt_sequence")
	c.equal(lifecycle.retirement_reason(), "", "retire.new_attempt_clears_reason")
	var advanced_again := lifecycle.advance_race({})
	c.accepts(advanced_again, "retire.advance_after_new_attempt")
	c.equal(race.race_ticks, retired_ticks + 1, "retire.race_ticks_after_new_attempt")

	# An empty reason is refused and leaves the live attempt untouched.
	var live_before := lifecycle.is_attempt_live()
	var empty := lifecycle.retire_attempt("   ")
	c.refuses(empty, SessionLifecycle.Refusal.INVALID_REASON, "retire.empty_reason_refused")
	c.equal(lifecycle.is_attempt_live(), live_before, "retire.empty_reason_keeps_attempt")

	var telemetry := lifecycle.telemetry()
	c.equal(telemetry["attempts_started"], 2, "retire.telemetry_started")
	c.equal(telemetry["attempts_retired"], 1, "retire.telemetry_retired")
	return c.result()


func _case_per_slot_retirement_returns_participant() -> Dictionary:
	var c := Case.new()
	c.name = "per_slot_retirement_returns_participant"
	var roster := _roster_with_keyboard()
	roster.join(PlayerRosterScript.Device.gamepad(0, "lab-guid-a"))
	roster.join(PlayerRosterScript.Device.gamepad(1, "lab-guid-b"))
	var race := _race_state(["a", "b", "c", "cpu"], ["cpu"])
	if race == null:
		c.check(false, "slot_retire.race_state_builds")
		return c.result()
	var lifecycle := SessionLifecycle.new(roster, race)

	c.refuses(lifecycle.bind_participant(0, " "), SessionLifecycle.Refusal.INVALID_PARTICIPANT, "slot_retire.bind_empty_refused")
	c.refuses(lifecycle.bind_participant(0, "nobody"), SessionLifecycle.Refusal.INVALID_PARTICIPANT, "slot_retire.bind_unknown_refused")
	c.refuses(lifecycle.bind_participant(0, "cpu"), SessionLifecycle.Refusal.INVALID_PARTICIPANT, "slot_retire.bind_ai_refused", "not human")
	c.refuses(lifecycle.bind_participant(3, "a"), SessionLifecycle.Refusal.EMPTY_SLOT, "slot_retire.bind_empty_slot_refused")
	c.accepts(lifecycle.bind_participant(0, "a"), "slot_retire.bind_a")
	c.accepts(lifecycle.bind_participant(1, "b"), "slot_retire.bind_b")
	var rebind := lifecycle.bind_participant(0, "a")
	c.accepts(rebind, "slot_retire.rebind_same_noop")
	c.equal(rebind["changed"], false, "slot_retire.rebind_unchanged")
	c.refuses(lifecycle.bind_participant(2, "a"), SessionLifecycle.Refusal.PARTICIPANT_ALREADY_BOUND, "slot_retire.participant_taken")
	c.refuses(lifecycle.bind_participant(0, "c"), SessionLifecycle.Refusal.PARTICIPANT_ALREADY_BOUND, "slot_retire.slot_taken")

	c.refuses(lifecycle.retire_slot(1, "early"), SessionLifecycle.Refusal.NO_LIVE_ATTEMPT, "slot_retire.needs_attempt")
	c.accepts(lifecycle.start_attempt(), "slot_retire.start")
	c.accepts(lifecycle.advance_race({}), "slot_retire.advance")
	c.refuses(lifecycle.retire_slot(2, "unbound"), SessionLifecycle.Refusal.NO_PARTICIPANT, "slot_retire.unbound_refused")
	c.refuses(lifecycle.retire_slot(1, "  "), SessionLifecycle.Refusal.INVALID_REASON, "slot_retire.empty_reason_refused")
	c.refuses(lifecycle.retire_slot(3, "x"), SessionLifecycle.Refusal.EMPTY_SLOT, "slot_retire.empty_slot_refused")

	var retired := lifecycle.retire_slot(1, "player_withdrew")
	c.accepts(retired, "slot_retire.retire")
	c.equal(retired["participant_id"], "b", "slot_retire.returns_participant_id")
	c.equal(retired["retirement_reason"], "player_withdrew", "slot_retire.reason")
	c.equal(retired["slot"], 1, "slot_retire.slot")
	c.equal(retired["host_changed"], false, "slot_retire.non_host_keeps_host")

	# The returned id is exactly what RaceState.withdraw() needs.
	var withdrawn: Dictionary = race.withdraw(String(retired["participant_id"]))
	c.check(bool(withdrawn.get("ok", false)), "slot_retire.race_withdraw_ok")
	var participant: RaceState.RaceParticipant = race.participant("b")
	c.check(
		participant != null and participant.status == RaceState.ParticipantStatus.WITHDRAWN,
		"slot_retire.race_participant_withdrawn"
	)

	c.check(lifecycle.is_slot_retired(1), "slot_retire.slot_retired")
	c.equal(lifecycle.input_decision(1)["reason"], "slot_retired", "slot_retire.input_gate")
	c.refuses(
		lifecycle.sample_input(1, OneSlotControlsScript.new(), 0.0, 1.0, 0.0, 0.0, false, DT),
		SessionLifecycle.Refusal.SLOT_RETIRED,
		"slot_retire.sample_refused"
	)
	c.equal(lifecycle.input_decision(0)["reason"], "allowed", "slot_retire.others_keep_driving")
	c.check(lifecycle.is_attempt_live(), "slot_retire.attempt_stays_live")
	c.check(not lifecycle.is_attempt_retired(), "slot_retire.attempt_not_retired")
	c.accepts(lifecycle.advance_race({}), "slot_retire.race_continues")
	c.refuses(lifecycle.retire_slot(1, "again"), SessionLifecycle.Refusal.SLOT_RETIRED, "slot_retire.double_refused")
	c.equal(lifecycle.telemetry()["slot_retirements"], 1, "slot_retire.telemetry")

	c.accepts(lifecycle.retire_attempt("event_over"), "slot_retire.attempt_end")
	c.accepts(lifecycle.start_attempt(), "slot_retire.next_attempt")
	c.check(not lifecycle.is_slot_retired(1), "slot_retire.cleared_next_attempt")
	c.equal(lifecycle.input_decision(1)["reason"], "allowed", "slot_retire.drives_next_attempt")
	return c.result()


func _case_host_lowest_slot_succession() -> Dictionary:
	var c := Case.new()
	c.name = "host_lowest_slot_succession"
	var pad0 := PlayerRosterScript.Device.gamepad(0, "lab-guid-a")
	var pad1 := PlayerRosterScript.Device.gamepad(1, "lab-guid-b")
	var pad2 := PlayerRosterScript.Device.gamepad(2, "lab-guid-c")
	var roster := PlayerRosterScript.new()
	roster.join(pad0)
	roster.join(PlayerRosterScript.Device.keyboard())
	roster.join(pad1)
	roster.join(pad2)
	c.equal(roster.host_slot(), 0, "host.initiating_slot")
	var lifecycle := SessionLifecycle.new(roster)
	for index in range(4):
		lifecycle.bind_participant(index, "p%d" % index)
	c.accepts(lifecycle.start_attempt(), "host.start")

	# A disconnect keeps hosting: ownership is retained until a choice.
	c.accepts(lifecycle.on_device_disconnected(pad0), "host.host_disconnect")
	c.equal(lifecycle.host_slot(), 0, "host.disconnect_keeps_host")
	c.accepts(lifecycle.on_device_reconnected(pad0), "host.host_reconnect")

	var first := lifecycle.retire_slot(0, "host_withdrew")
	c.accepts(first, "host.host_retires")
	c.equal(first["host_changed"], true, "host.first_transfer")
	c.equal(first["previous_host_slot"], 0, "host.previous")
	c.equal(first["host_slot"], 1, "host.lowest_active_human")
	c.equal(roster.host_slot(), 1, "host.roster_updated")
	c.equal_str(first["active_human_slots"], [1, 2, 3], "host.active_after_first")

	# The lowest remaining slot is disconnected, so authority skips it.
	c.accepts(lifecycle.on_device_disconnected(pad1), "host.slot2_disconnect")
	var second := lifecycle.retire_slot(1, "host_withdrew")
	c.accepts(second, "host.second_host_retires")
	c.equal(second["host_slot"], 3, "host.skips_disconnected_slot")

	var last := lifecycle.retire_slot(3, "host_withdrew")
	c.accepts(last, "host.last_active_retires")
	c.equal(last["no_active_humans"], true, "host.no_active_humans_reported")
	c.equal(last["host_changed"], false, "host.no_successor")
	c.equal(roster.host_slot(), 3, "host.unchanged_without_successor")

	# Conversion to AI at the event boundary also passes hosting on.
	var cup_roster := _roster_with_keyboard()
	cup_roster.join(pad0)
	cup_roster.join(pad1)
	c.equal(cup_roster.transfer_host(2), PlayerRosterScript.Refusal.NONE, "host.explicit_transfer")
	var cup := SessionLifecycle.new(cup_roster)
	c.accepts(cup.withdraw_to_ai(2), "host.cup_withdraw_host")
	c.accepts(cup.withdraw_to_ai(0), "host.cup_withdraw_other")
	c.equal(cup_roster.host_slot(), 2, "host.pending_withdrawal_keeps_host")
	var boundary := cup.apply_event_boundary()
	c.accepts(boundary, "host.cup_boundary")
	c.equal_str(boundary["converted_slots"], [0, 2], "host.cup_converted")
	c.equal(boundary["host_slot"], 1, "host.cup_successor")
	c.equal(boundary["host_changed"], true, "host.cup_changed")
	c.accepts(cup.withdraw_to_ai(1), "host.cup_last_withdraw")
	var final_boundary := cup.apply_event_boundary()
	c.equal(final_boundary["no_active_humans"], true, "host.cup_last_human_left")
	c.equal(cup_roster.host_slot(), 1, "host.cup_host_unchanged_without_successor")
	c.equal(lifecycle.telemetry()["host_transfers"] + cup.telemetry()["host_transfers"], 3, "host.telemetry_transfers")
	return c.result()


func _case_deferred_host_succession() -> Dictionary:
	var c := Case.new()
	c.name = "deferred_host_succession"
	var host := PlayerRosterScript.Device.gamepad(0, "deferred-host-guid")
	var survivor := PlayerRosterScript.Device.gamepad(2, "deferred-survivor-guid")
	for resolution in ["reconnect", "replace"]:
		var roster := PlayerRosterScript.new()
		roster.join(host)
		roster.join(survivor)
		var lifecycle := SessionLifecycle.new(roster)
		lifecycle.bind_participant(0, "p0")
		lifecycle.bind_participant(1, "p1")
		c.accepts(lifecycle.start_attempt(), resolution + ".start")
		c.accepts(lifecycle.on_device_disconnected(survivor), resolution + ".disconnect")
		c.check(lifecycle.is_attempt_live() and lifecycle.snapshot()["paused"], resolution + ".attempt_live_and_paused")
		var retired := lifecycle.retire_slot(0, "local_cup_withdrawal")
		c.accepts(retired, resolution + ".retire_host")
		c.equal(retired["host_changed"], false, resolution + ".no_immediate_successor")
		c.equal(lifecycle.host_slot(), 0, resolution + ".retired_host_waits")
		c.equal_str(lifecycle.active_human_slots(), [], resolution + ".no_active_human")
		c.check(roster.device_at(0) != null and roster.device_at(1) != null, resolution + ".devices_retained")
		var availability: Dictionary
		if resolution == "reconnect":
			availability = lifecycle.on_device_reconnected(survivor)
		else:
			availability = lifecycle.replace_device(1, PlayerRosterScript.Device.gamepad(3, "deferred-replacement-guid"))
		c.accepts(availability, resolution + ".resolve_disconnect")
		c.equal(availability.get("host_changed"), true, resolution + ".succession_reported")
		c.equal(availability.get("previous_host_slot"), 0, resolution + ".previous_host")
		c.equal(availability.get("host_slot"), 1, resolution + ".survivor_becomes_host")
		c.equal(lifecycle.host_slot(), 1, resolution + ".roster_host_updated")
		c.equal_str(lifecycle.active_human_slots(), [1], resolution + ".survivor_active")
		c.check(lifecycle.is_attempt_live() and lifecycle.snapshot()["paused"], resolution + ".no_auto_resume_or_retire")
		c.check(lifecycle.is_slot_retired(0), resolution + ".old_host_stays_retired")
		c.equal(lifecycle.telemetry()["host_transfers"], 1, resolution + ".one_transfer")
	return c.result()


func _case_withdrawal_to_ai_at_boundary() -> Dictionary:
	var c := Case.new()
	c.name = "withdrawal_to_ai_at_boundary"
	var roster := PlayerRosterScript.new()
	var pad0 := PlayerRosterScript.Device.gamepad(0)
	roster.join(pad0)
	var lifecycle := SessionLifecycle.new(roster)

	c.equal(lifecycle.slot_mode(0), "human", "withdraw.initial_mode")
	c.check(lifecycle.can_sample_input(0), "withdraw.initial_input_allowed")

	var withdrawn := lifecycle.withdraw_to_ai(0)
	c.accepts(withdrawn, "withdraw.request")
	c.equal(withdrawn["decision"], "withdraw_to_ai", "withdraw.decision_name")
	c.equal(withdrawn["converted"], false, "withdraw.not_converted_immediately")
	c.equal(withdrawn["pending"], true, "withdraw.pending")
	c.equal(lifecycle.slot_mode(0), "human", "withdraw.mode_unchanged_before_boundary")
	c.check(lifecycle.can_sample_input(0), "withdraw.input_still_allowed_before_boundary")
	c.equal(roster.slot_index_for_device(pad0), 0, "withdraw.roster_identity_kept")
	c.refuses(lifecycle.withdraw_to_ai(0), SessionLifecycle.Refusal.WITHDRAWAL_ALREADY_PENDING, "withdraw.pending_twice_refused")

	var boundary := lifecycle.apply_event_boundary()
	c.accepts(boundary, "withdraw.boundary")
	c.equal_str(boundary["converted_slots"], [0], "withdraw.converted_slots")
	c.equal(lifecycle.slot_mode(0), "ai", "withdraw.mode_ai_after_boundary")
	c.check(lifecycle.is_slot_ai(0), "withdraw.is_slot_ai")
	c.equal(lifecycle.input_decision(0)["reason"], "slot_ai", "withdraw.input_suppressed_after_boundary")
	c.check(not lifecycle.can_sample_input(0), "withdraw.can_sample_false_after_boundary")
	c.equal(roster.slot_index_for_device(pad0), 0, "withdraw.roster_identity_after_boundary")
	c.check(roster.device_at(0) != null, "withdraw.slot_still_occupied")

	var second := lifecycle.apply_event_boundary()
	c.accepts(second, "withdraw.second_boundary")
	c.equal_str(second["converted_slots"], [], "withdraw.second_boundary_converts_nothing")
	c.equal(second["changed"], false, "withdraw.second_boundary_unchanged")
	c.equal(lifecycle.event_boundary_count(), 2, "withdraw.boundary_count")

	var again := lifecycle.withdraw_to_ai(0)
	c.refuses(again, SessionLifecycle.Refusal.SLOT_NOT_HUMAN, "withdraw.double_withdraw_refused")
	c.refuses(lifecycle.withdraw_to_ai(99), SessionLifecycle.Refusal.INVALID_SLOT, "withdraw.invalid_slot_refused")
	c.refuses(lifecycle.withdraw_to_ai(1), SessionLifecycle.Refusal.EMPTY_SLOT, "withdraw.empty_slot_refused")
	c.equal(lifecycle.telemetry()["withdrawals_requested"], 1, "withdraw.telemetry_requested")
	c.equal(lifecycle.telemetry()["withdrawals_converted"], 1, "withdraw.telemetry_converted")

	# A pending withdrawal follows its device across a lobby reassignment.
	var other_roster := PlayerRosterScript.new()
	var other_pad := PlayerRosterScript.Device.gamepad(1)
	other_roster.join(other_pad)
	var other := SessionLifecycle.new(other_roster)
	c.accepts(other.withdraw_to_ai(0), "withdraw.other_request")
	c.accepts(other.reassign_device(other_pad, 2), "withdraw.other_reassign")
	var other_boundary := other.apply_event_boundary()
	c.equal_str(other_boundary["converted_slots"], [2], "withdraw.other_converted_new_slot")
	return c.result()


# --- Gates, atomicity, replay, independence -----------------------------------


func _case_input_sampling_gate() -> Dictionary:
	var c := Case.new()
	c.name = "input_sampling_gate"
	var roster := PlayerRosterScript.new()
	roster.join(PlayerRosterScript.Device.keyboard())
	var lifecycle := SessionLifecycle.new(roster)
	var controls := OneSlotControlsScript.new()

	var sampled := lifecycle.sample_input(
		0, controls, 0.0, 1.0, 0.0, 0.0, false, DT
	)
	c.accepts(sampled, "sampling.allowed")
	c.equal(sampled["decision"], "sample_input", "sampling.decision_name")
	c.equal(sampled["slot"], 0, "sampling.slot")
	c.check(sampled["command"] != null, "sampling.command_present")
	if sampled["command"] != null:
		c.close(sampled["command"].throttle, 1.0, TOLERANCE, "sampling.throttle")

	var invalid_slot := lifecycle.sample_input(
		9, controls, 0.0, 0.0, 0.0, 0.0, false, DT
	)
	c.refuses(invalid_slot, SessionLifecycle.Refusal.INVALID_SLOT, "sampling.invalid_slot_refused")
	var empty_slot := lifecycle.sample_input(
		2, controls, 0.0, 0.0, 0.0, 0.0, false, DT
	)
	c.refuses(empty_slot, SessionLifecycle.Refusal.EMPTY_SLOT, "sampling.empty_slot_refused")
	var null_controls := lifecycle.sample_input(
		0, null, 0.0, 0.0, 0.0, 0.0, false, DT
	)
	c.refuses(null_controls, SessionLifecycle.Refusal.INVALID_CONTROLS, "sampling.null_controls_refused")

	# A suppressed sample must not advance the controls' stored state. The
	# probe suppresses through a per-slot retirement because a pause now
	# clears held input by design (pause_clears_held_input covers that).
	var gated := SessionLifecycle.new(_roster_with_keyboard())
	gated.bind_participant(0, "solo")
	gated.start_attempt()
	var left_controls := OneSlotControlsScript.new()
	var right_controls := OneSlotControlsScript.new()
	gated.sample_input(0, left_controls, 0.0, 0.0, 0.0, 0.0, false, DT, false, true)
	gated.sample_input(0, right_controls, 0.0, 0.0, 0.0, 0.0, false, DT, false, true)
	c.accepts(gated.retire_slot(0, "probe"), "sampling.retire_slot")
	for tick in range(3):
		var suppressed := gated.sample_input(
			0, left_controls, 0.0, 0.0, 0.0, 0.0, false, DT, false, true
		)
		c.refuses(suppressed, SessionLifecycle.Refusal.SLOT_RETIRED, "sampling.suppressed_refused_%d" % tick)
	c.accepts(gated.retire_attempt("probe_end"), "sampling.retire_attempt")
	c.accepts(gated.start_attempt(), "sampling.next_attempt")
	var left_after := gated.sample_input(
		0, left_controls, 0.0, 0.0, 0.0, 0.0, false, DT, false, true
	)
	var right_after := gated.sample_input(
		0, right_controls, 0.0, 0.0, 0.0, 0.0, false, DT, false, true
	)
	c.accepts(left_after, "sampling.left_after")
	c.accepts(right_after, "sampling.right_after")
	if left_after["command"] != null and right_after["command"] != null:
		c.close(
			left_after["command"].steer,
			right_after["command"].steer,
			TOLERANCE,
			"sampling.suppressed_call_did_not_advance_controls"
		)
	return c.result()


func _case_refusals_are_atomic() -> Dictionary:
	var c := Case.new()
	c.name = "refusals_are_atomic"
	var roster := PlayerRosterScript.new()
	var keyboard := PlayerRosterScript.Device.keyboard()
	var pad0 := PlayerRosterScript.Device.gamepad(0, "lab-guid-a")
	roster.join(keyboard)
	roster.join(pad0)
	var race := _race_state(["a", "b"])
	if race == null:
		c.check(false, "atomic.race_state_builds")
		return c.result()
	var lifecycle := SessionLifecycle.new(roster, race)
	var controls := OneSlotControlsScript.new()
	lifecycle.bind_participant(0, "a")
	lifecycle.start_attempt()
	lifecycle.on_device_disconnected(pad0)

	var phases := [
		[
			{"label": "pause_while_paused", "call": func(): return lifecycle.request_pause()},
			{"label": "resume_with_disconnect", "call": func(): return lifecycle.request_resume()},
			{"label": "retire_empty_reason", "call": func(): return lifecycle.retire_attempt("   ")},
			{"label": "reconnect_available", "call": func(): return lifecycle.on_device_reconnected(keyboard)},
			{"label": "reconnect_wrong_guid", "call": func(): return lifecycle.on_device_reconnected(PlayerRosterScript.Device.gamepad(0, "lab-guid-z"))},
			{"label": "disconnect_twice", "call": func(): return lifecycle.on_device_disconnected(pad0)},
			{"label": "replace_with_owned", "call": func(): return lifecycle.replace_device(1, keyboard)},
			{"label": "reassign_live", "call": func(): return lifecycle.reassign_device(keyboard, 3)},
			{"label": "withdraw_invalid_slot", "call": func(): return lifecycle.withdraw_to_ai(99)},
			{"label": "bind_taken_participant", "call": func(): return lifecycle.bind_participant(1, "a")},
			{"label": "bind_unknown_participant", "call": func(): return lifecycle.bind_participant(1, "nobody")},
			{"label": "retire_unbound_slot", "call": func(): return lifecycle.retire_slot(1, "x")},
			{"label": "start_while_live", "call": func(): return lifecycle.start_attempt()},
			{"label": "advance_while_paused", "call": func(): return lifecycle.advance_race({})},
		],
		[
			{"label": "resume_without_focus", "call": func(): return lifecycle.request_resume()},
			{"label": "focus_lost_twice", "call": func(): return lifecycle.on_focus_lost()},
		],
		[
			{"label": "sample_not_neutral", "call": func(): return lifecycle.sample_input(1, controls, 0.0, 1.0, 0.0, 0.0, false, DT)},
			{"label": "replace_unpaused_live", "call": func(): return lifecycle.replace_device(1, PlayerRosterScript.Device.gamepad(2))},
			{"label": "retire_slot_empty_reason", "call": func(): return lifecycle.retire_slot(0, " ")},
		],
	]
	var probe_count := 0
	for phase_index in range(phases.size()):
		# Successful transitions between phases: reconnect then lose focus,
		# then regain focus and resume with the slot awaiting neutral input.
		if phase_index == 1:
			c.accepts(lifecycle.on_device_reconnected(pad0), "atomic.phase_reconnect")
			c.accepts(lifecycle.on_focus_lost(), "atomic.phase_focus_lost")
		elif phase_index == 2:
			c.accepts(lifecycle.on_focus_gained(), "atomic.phase_focus_gained")
			c.accepts(lifecycle.request_resume(), "atomic.phase_resume")
		for probe in phases[phase_index]:
			var before := _state_signature(lifecycle)
			var race_before := race.snapshot()
			var refusals_before := int(lifecycle.telemetry()["refusals"])
			var outcome: Dictionary = probe["call"].call()
			c.check(not bool(outcome.get("ok", true)), "atomic.%s_is_refused" % probe["label"])
			c.equal_str(_state_signature(lifecycle), before, "atomic.%s_keeps_state" % probe["label"])
			c.equal_str(race.snapshot(), race_before, "atomic.%s_keeps_race" % probe["label"])
			c.equal(int(lifecycle.telemetry()["refusals"]), refusals_before + 1, "atomic.%s_counted" % probe["label"])
			probe_count += 1
	c.equal(int(lifecycle.telemetry()["refusals"]), probe_count, "atomic.refusal_total")
	c.measurements["probes"] = probe_count
	return c.result()


func _case_deterministic_replay() -> Dictionary:
	var c := Case.new()
	c.name = "deterministic_replay"
	var first := _replay_pair()
	var second := _replay_pair()
	if first.is_empty() or second.is_empty():
		c.check(false, "replay.pair_builds")
		return c.result()
	var first_outcomes := _replay_script(first)
	var second_outcomes := _replay_script(second)
	c.equal_str(first_outcomes, second_outcomes, "replay.outcomes_match")
	c.equal_str(first["lifecycle"].snapshot(), second["lifecycle"].snapshot(), "replay.snapshots_match")
	c.equal_str(first["lifecycle"].telemetry(), second["lifecycle"].telemetry(), "replay.telemetry_matches")
	c.equal_str(first["lifecycle"].decisions(), second["lifecycle"].decisions(), "replay.decisions_match")
	c.equal_str(first["race"].snapshot(), second["race"].snapshot(), "replay.race_snapshots_match")
	c.equal_str(first["roster"].snapshot(), second["roster"].snapshot(), "replay.roster_snapshots_match")
	# The script exercises every rule; spot-check that it actually did.
	var telemetry: Dictionary = first["lifecycle"].telemetry()
	for key in [
		"focus_losses", "disconnects", "reconnects", "replacements", "reassignments",
		"slot_retirements", "neutral_confirmations", "withdrawals_converted", "host_transfers",
	]:
		c.check(int(telemetry[key]) > 0, "replay.exercised_%s" % key)
	c.check(int(telemetry["refusals"]) > 0, "replay.exercised_refusals")
	c.measurements["decision_count"] = first["lifecycle"].decision_count()
	c.measurements["refusals"] = int(telemetry["refusals"])
	return c.result()


func _case_instance_independence() -> Dictionary:
	var c := Case.new()
	c.name = "instance_independence"
	var left_roster := PlayerRosterScript.new()
	left_roster.join(PlayerRosterScript.Device.keyboard())
	left_roster.join(PlayerRosterScript.Device.gamepad(0, "lab-guid-a"))
	var right_roster := PlayerRosterScript.new()
	right_roster.join(PlayerRosterScript.Device.keyboard())
	right_roster.join(PlayerRosterScript.Device.gamepad(0, "lab-guid-a"))
	var left := SessionLifecycle.new(left_roster)
	var right := SessionLifecycle.new(right_roster)
	var right_before := _state_signature(right)

	left.request_pause()
	left.start_attempt()
	left.on_focus_lost()
	left.on_device_disconnected(PlayerRosterScript.Device.gamepad(0, "lab-guid-a"))
	left.replace_device(1, PlayerRosterScript.Device.gamepad(1, "lab-guid-b"))
	left.withdraw_to_ai(0)
	left.apply_event_boundary()

	c.equal_str(_state_signature(right), right_before, "independence.right_unchanged")
	c.check(right.is_paused() == false, "independence.right_unpaused")
	c.check(right.is_attempt_live() == false, "independence.right_no_attempt")
	c.equal(right.slot_mode(0), "human", "independence.right_still_human")
	c.equal(right.telemetry()["refusals"], 0, "independence.right_no_refusals")
	c.equal(right_roster.device_at(1).guid, "lab-guid-a", "independence.right_roster_untouched")
	return c.result()


func _case_roster_integration_boundaries() -> Dictionary:
	var c := Case.new()
	c.name = "roster_integration_boundaries"
	var roster := PlayerRosterScript.new()
	var keyboard := PlayerRosterScript.Device.keyboard()
	var pad0 := PlayerRosterScript.Device.gamepad(0)
	roster.join(keyboard)
	roster.join(pad0)
	var lifecycle := SessionLifecycle.new(roster)

	# A disconnected slot keeps roster ownership and a refused reconnect does
	# not clear the unavailable marker.
	lifecycle.on_device_disconnected(keyboard)
	var refused_reconnect := lifecycle.on_device_reconnected(PlayerRosterScript.Device.gamepad(1))
	c.refuses(refused_reconnect, SessionLifecycle.Refusal.DEVICE_NOT_OWNED, "boundary.refused_reconnect")
	c.check(lifecycle.is_slot_unavailable(0), "boundary.marker_kept_after_refusal")
	c.equal(roster.slot_index_for_device(keyboard), 0, "boundary.ownership_kept")

	# Reassignment preserves the device's stored preference.
	roster.set_preference(pad0, PlayerRosterScript.ControlPreference.built_in(PlayerRosterScript.GAMEPAD_DEFAULT, 0.4))
	lifecycle.reassign_device(pad0, 2)
	var preference := roster.preference_for(pad0)
	c.check(preference != null, "boundary.preference_present")
	if preference != null:
		c.close(preference.deadzone, 0.4, TOLERANCE, "boundary.preference_follows_device")

	# A withdrawal never removes roster ownership.
	lifecycle.withdraw_to_ai(2)
	lifecycle.apply_event_boundary()
	c.equal(roster.slot_index_for_device(pad0), 2, "boundary.withdrawal_keeps_ownership")
	c.equal(roster.player_count(), 2, "boundary.player_count_unchanged")
	c.equal(lifecycle.slot_mode(2), "ai", "boundary.withdrawal_mode")

	# A change made directly on the roster makes the lifecycle's slot state
	# stale, so a new occupant never inherits it.
	roster.leave(pad0)
	roster.join(PlayerRosterScript.Device.gamepad(3), 2)
	c.equal(lifecycle.slot_mode(2), "human", "boundary.new_occupant_not_ai")
	c.check(not lifecycle.snapshot()["slot_records"].has("2"), "boundary.stale_record_hidden")
	roster.leave(keyboard)
	c.check(not lifecycle.is_slot_unavailable(0), "boundary.left_slot_not_disconnected")
	c.equal_str(lifecycle.unresolved_disconnect_slots(), [], "boundary.no_stale_blockers")
	c.accepts(lifecycle.start_attempt(), "boundary.start_after_lobby_leave")
	return c.result()


# --- Helpers -----------------------------------------------------------------


func _roster_with_keyboard() -> PlayerRosterScript:
	var roster := PlayerRosterScript.new()
	roster.join(PlayerRosterScript.Device.keyboard())
	return roster


static func _race_state(p_ids: Array, p_ai_ids: Array = []) -> RaceState:
	var result: Dictionary = RaceState.build_state(
		_race_progress(),
		_race_participants(p_ids, p_ai_ids),
		{
			RaceState.OPTION_LAPS: 1,
			RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
			RaceState.OPTION_SAFETY_CAP_SECONDS: null,
		}
	)
	if not bool(result.get("ok", false)):
		return null
	var state: RaceState = result["state"]
	state.begin_countdown()
	return state


static func _race_progress() -> Dictionary:
	var gates := [
		{"station_s": 0.0, "role": "start", "gate_index": 0},
		{"station_s": 200.0, "role": "finish", "gate_index": 1},
	]
	return {
		"lap_length_m": 200.0,
		"gates": gates,
		"closed": true,
		"course_id": "lab.session_lifecycle",
		"revision": "0.1.0",
	}


static func _race_participants(p_ids: Array, p_ai_ids: Array) -> Array:
	var participants := []
	for index in range(p_ids.size()):
		participants.append(
			{
				"participant_id": str(p_ids[index]),
				"display_name": str(p_ids[index]),
				"is_human": not p_ai_ids.has(p_ids[index]),
				"grid_slot": index,
			}
		)
	return participants


func _replay_pair() -> Dictionary:
	var roster := PlayerRosterScript.new()
	roster.join(PlayerRosterScript.Device.keyboard())
	roster.join(PlayerRosterScript.Device.gamepad(0, "replay-guid-a", "Replay Pad A"))
	roster.join(PlayerRosterScript.Device.gamepad(1, "replay-guid-b", "Replay Pad B"))
	var race := _race_state(["a", "b", "c"])
	if race == null:
		return {}
	return {
		"lifecycle": SessionLifecycle.new(roster, race),
		"race": race,
		"roster": roster,
		"controls": [OneSlotControlsScript.new(), OneSlotControlsScript.new(), OneSlotControlsScript.new(), OneSlotControlsScript.new()],
	}


## Applies one recorded operation script covering every lifecycle rule and
## returns the per-step outcome codes.
func _replay_script(p_pair: Dictionary) -> Array:
	var lifecycle: SessionLifecycle = p_pair["lifecycle"]
	var race: RaceState = p_pair["race"]
	var controls: Array = p_pair["controls"]
	var keyboard := PlayerRosterScript.Device.keyboard()
	var pad_a := PlayerRosterScript.Device.gamepad(0, "replay-guid-a", "Replay Pad A")
	var pad_b := PlayerRosterScript.Device.gamepad(1, "replay-guid-b", "Replay Pad B")
	var pad_c := PlayerRosterScript.Device.gamepad(2, "replay-guid-c", "Replay Pad C")
	var outcomes: Array = []
	var record := func(p_result: Dictionary) -> void:
		outcomes.append(str(p_result.get("code_name", "")))

	record.call(lifecycle.bind_participant(0, "a"))
	record.call(lifecycle.bind_participant(1, "b"))
	record.call(lifecycle.bind_participant(2, "c"))
	record.call(lifecycle.request_pause(0))
	record.call(lifecycle.request_pause())
	record.call(lifecycle.request_resume())
	record.call(lifecycle.start_attempt())
	record.call(lifecycle.on_focus_lost())
	record.call(lifecycle.request_resume())
	record.call(lifecycle.on_focus_gained())
	record.call(lifecycle.request_resume())
	record.call(lifecycle.advance_race({}))
	record.call(lifecycle.sample_input(0, controls[0], 0.2, 1.0, 0.0, 0.0, false, DT))
	record.call(lifecycle.on_device_disconnected(pad_a))
	record.call(lifecycle.request_resume())
	record.call(lifecycle.on_device_reconnected(PlayerRosterScript.Device.gamepad(0, "replay-guid-x")))
	record.call(lifecycle.replace_device(1, pad_c))
	record.call(lifecycle.request_resume())
	record.call(lifecycle.sample_input(1, controls[1], 0.0, 1.0, 0.0, 0.0, false, DT))
	record.call(lifecycle.sample_input(1, controls[1], 0.0, 0.0, 0.0, 0.0, false, DT))
	record.call(lifecycle.advance_race({}))
	var retired := lifecycle.retire_slot(1, "replay_withdrawal")
	record.call(retired)
	outcomes.append(str(race.withdraw(String(retired.get("participant_id", ""))).get("ok", false)))
	record.call(lifecycle.withdraw_to_ai(2))
	record.call(lifecycle.on_device_disconnected(pad_b))
	record.call(lifecycle.request_resume())
	record.call(lifecycle.retire_slot(2, "replay_disconnect"))
	record.call(lifecycle.request_resume())
	record.call(lifecycle.retire_attempt("replay_end"))
	record.call(lifecycle.apply_event_boundary())
	record.call(lifecycle.on_device_reconnected(pad_b))
	record.call(lifecycle.reassign_device(keyboard, 3))
	record.call(lifecycle.start_attempt())
	record.call(lifecycle.retire_slot(3, "replay_host_withdrawal"))
	record.call(lifecycle.sample_input(3, controls[3], 0.0, 1.0, 0.0, 0.0, false, DT))
	return outcomes


static func _state_signature(p_lifecycle: SessionLifecycle) -> Dictionary:
	var snapshot := p_lifecycle.snapshot()
	snapshot.erase("telemetry")
	var roster := p_lifecycle.roster()
	return {
		"lifecycle": snapshot,
		"roster": roster.snapshot() if roster != null else {},
	}
