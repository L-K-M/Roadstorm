class_name SessionLifecycleLabChecks
extends RefCounted
## Focused checks for the bounded M3.3 session-lifecycle slice. The fixtures
## are original lab data. These checks exercise global pause, focus loss and
## acknowledgement, disconnect/reconnect/reassignment, current-attempt
## retirement, withdrawal to AI at the event boundary, the RaceState progress
## gate and the OneSlotControls input gate. They do not integrate a scene, do
## real device enumeration or hotplug, do not produce AI commands and do not
## claim M3.3 acceptance.

const PlayerRosterScript := preload("res://src/input/player_roster.gd")
const OneSlotControlsScript := preload("res://src/input/one_slot_controls.gd")
const RaceStateScript := preload("res://src/race/race_state.gd")

const DT := 1.0 / 60.0
const TOLERANCE := 1.0e-9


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
		Callable(self, "_case_focus_loss_during_live_attempt"),
		Callable(self, "_case_focus_gain_without_focus_loss"),
		Callable(self, "_case_disconnect_and_reconnect"),
		Callable(self, "_case_reassign"),
		Callable(self, "_case_retirement_then_new_attempt"),
		Callable(self, "_case_withdrawal_to_ai_at_boundary"),
		Callable(self, "_case_input_sampling_gate"),
		Callable(self, "_case_refusals_are_atomic"),
		Callable(self, "_case_deterministic_replay"),
		Callable(self, "_case_instance_independence"),
		Callable(self, "_case_roster_integration_boundaries"),
	]:
		var result: Dictionary = call.call()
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


# --- Cases -------------------------------------------------------------------


func _case_pause_and_resume() -> Dictionary:
	var c := Case.new()
	c.name = "pause_and_resume"
	var lifecycle := SessionLifecycle.new(_roster_with_keyboard())

	c.check(not lifecycle.is_paused(), "pause.initial_state_is_unpaused")
	c.equal(lifecycle.race_advancement_decision()["reason"], "no_live_attempt", "pause.initial_advance_reason")

	var pause := lifecycle.request_pause()
	c.accepts(pause, "pause.request")
	c.equal(pause["decision"], "pause", "pause.decision_name")
	c.equal(pause["changed"], true, "pause.changed")
	c.check(lifecycle.is_paused(), "pause.state_is_paused")
	c.equal(lifecycle.race_advancement_decision()["reason"], "paused", "pause.advance_suppressed")
	c.check(not lifecycle.can_advance_race(), "pause.can_advance_false")
	c.equal(lifecycle.input_decision(0)["reason"], "paused", "pause.input_suppressed")
	c.check(not lifecycle.can_sample_input(0), "pause.can_sample_false")

	var resume := lifecycle.request_resume()
	c.accepts(resume, "pause.resume")
	c.equal(resume["decision"], "resume", "pause.resume_decision_name")
	c.check(not lifecycle.is_paused(), "pause.state_is_resumed")
	c.equal(lifecycle.race_advancement_decision()["reason"], "no_live_attempt", "pause.resume_advance_reason")
	c.equal(lifecycle.input_decision(0)["reason"], "allowed", "pause.resume_input_allowed")
	c.check(lifecycle.can_sample_input(0), "pause.resume_can_sample")
	c.equal(lifecycle.telemetry()["pause_requests"], 1, "pause.telemetry_pause_count")
	c.equal(lifecycle.telemetry()["resume_requests"], 1, "pause.telemetry_resume_count")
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

	var telemetry := lifecycle.telemetry()
	c.equal(telemetry["pause_requests"], 1, "pause_refusal.telemetry_pause_unchanged")
	c.equal(telemetry["resume_requests"], 1, "pause_refusal.telemetry_resume_unchanged")
	c.equal(telemetry["refusals"], 2, "pause_refusal.telemetry_refusal_count")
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


func _case_focus_loss_during_live_attempt() -> Dictionary:
	var c := Case.new()
	c.name = "focus_loss_during_live_attempt"
	var lifecycle := SessionLifecycle.new(_roster_with_keyboard())
	c.accepts(lifecycle.start_attempt(), "focus.start_attempt")
	c.check(lifecycle.is_attempt_live(), "focus.attempt_live_before_loss")

	var lost := lifecycle.on_focus_lost()
	c.accepts(lost, "focus.loss_accepted")
	c.equal(lost["decision"], "focus_lost", "focus.loss_decision_name")
	c.equal(lost["attempt_retired"], true, "focus.loss_retired_attempt")
	c.check(lifecycle.is_focus_lost(), "focus.state_focus_lost")
	c.check(lifecycle.is_awaiting_focus_ack(), "focus.state_awaiting_ack")
	c.check(not lifecycle.is_attempt_live(), "focus.attempt_not_live")
	c.check(lifecycle.is_attempt_retired(), "focus.attempt_retired")
	c.equal(lifecycle.retirement_reason(), SessionLifecycle.FOCUS_LOSS_REASON, "focus.retirement_reason")
	c.equal(lifecycle.race_advancement_decision()["reason"], "attempt_retired", "focus.advance_suppressed")
	c.check(not lifecycle.can_advance_race(), "focus.can_advance_false")
	c.equal(lifecycle.input_decision(0)["reason"], "focus_unacknowledged", "focus.input_suppressed")
	c.check(not lifecycle.can_sample_input(0), "focus.can_sample_false")

	var repeat_loss := lifecycle.on_focus_lost()
	c.refuses(repeat_loss, SessionLifecycle.Refusal.ALREADY_FOCUS_LOST, "focus.repeat_loss_refused")

	var gained := lifecycle.on_focus_gained()
	c.accepts(gained, "focus.gain_accepted")
	c.equal(gained["changed"], true, "focus.gain_clears_lost_flag")
	c.check(not lifecycle.is_focus_lost(), "focus.state_focus_returned")
	c.check(lifecycle.is_awaiting_focus_ack(), "focus.still_awaiting_ack")
	c.equal(lifecycle.input_decision(0)["reason"], "focus_unacknowledged", "focus.input_still_suppressed")
	c.check(not lifecycle.can_sample_input(0), "focus.can_sample_still_false")
	c.equal(lifecycle.race_advancement_decision()["reason"], "attempt_retired", "focus.advance_still_suppressed")

	var ack := lifecycle.acknowledge_focus_loss()
	c.accepts(ack, "focus.ack_accepted")
	c.check(not lifecycle.is_awaiting_focus_ack(), "focus.ack_clears_flag")
	c.equal(lifecycle.input_decision(0)["reason"], "allowed", "focus.input_released")
	c.check(lifecycle.can_sample_input(0), "focus.can_sample_true")
	c.equal(lifecycle.race_advancement_decision()["reason"], "attempt_retired", "focus.advance_needs_new_attempt")

	c.accepts(lifecycle.start_attempt(), "focus.new_attempt")
	c.equal(lifecycle.retirement_reason(), "", "focus.new_attempt_clears_reason")
	c.equal(lifecycle.race_advancement_decision()["reason"], "allowed", "focus.advance_allowed_after_new_attempt")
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
	c.check(not lifecycle.is_awaiting_focus_ack(), "focus_noop.not_awaiting_ack")

	var ack := lifecycle.acknowledge_focus_loss()
	c.refuses(ack, SessionLifecycle.Refusal.NOT_AWAITING_ACK, "focus_noop.ack_refused")
	c.equal(lifecycle.decision_count(), 2, "focus_noop.decision_count")
	return c.result()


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

	var disconnected := lifecycle.on_device_disconnected(keyboard)
	c.accepts(disconnected, "disconnect.event")
	c.equal(disconnected["slot"], 0, "disconnect.slot")
	c.equal(disconnected["device"], "keyboard", "disconnect.device")
	c.equal(disconnected["available"], false, "disconnect.available_false")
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
	c.check(not lifecycle.is_slot_unavailable(0), "disconnect.reconnect_clears_marker")
	c.check(lifecycle.can_sample_input(0), "disconnect.reconnect_input_allowed")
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

	# An unavailable marker follows the device to its new slot.
	c.accepts(lifecycle.on_device_disconnected(pad0), "reassign.disconnect")
	c.check(lifecycle.is_slot_unavailable(3), "reassign.marker_on_current_slot")
	c.accepts(lifecycle.reassign_device(pad0, 2), "reassign.move_unavailable")
	c.check(lifecycle.is_slot_unavailable(2), "reassign.marker_follows_device")
	c.check(not lifecycle.is_slot_unavailable(3), "reassign.old_marker_cleared")
	c.equal(roster.slot_index_for_device(pad0), 2, "reassign.roster_after_move")
	c.accepts(lifecycle.on_device_reconnected(pad0), "reassign.reconnect")
	c.check(not lifecycle.is_slot_unavailable(2), "reassign.reconnect_clears_marker")
	return c.result()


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

	# A pending withdrawal follows its device across a reassignment.
	var other_roster := PlayerRosterScript.new()
	var other_pad := PlayerRosterScript.Device.gamepad(1)
	other_roster.join(other_pad)
	var other := SessionLifecycle.new(other_roster)
	c.accepts(other.withdraw_to_ai(0), "withdraw.other_request")
	c.accepts(other.reassign_device(other_pad, 2), "withdraw.other_reassign")
	var other_boundary := other.apply_event_boundary()
	c.equal_str(other_boundary["converted_slots"], [2], "withdraw.other_converted_new_slot")
	return c.result()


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

	# A suppressed sample must not advance the controls' stored state.
	var left_controls := OneSlotControlsScript.new()
	var right_controls := OneSlotControlsScript.new()
	lifecycle.sample_input(0, left_controls, 0.0, 0.0, 0.0, 0.0, false, DT, false, true)
	lifecycle.sample_input(0, right_controls, 0.0, 0.0, 0.0, 0.0, false, DT, false, true)
	c.accepts(lifecycle.request_pause(), "sampling.pause")
	var suppressed := lifecycle.sample_input(
		0, left_controls, 0.0, 0.0, 0.0, 0.0, false, DT, false, true
	)
	c.refuses(suppressed, SessionLifecycle.Refusal.ALREADY_PAUSED, "sampling.suppressed_refused")
	c.accepts(lifecycle.request_resume(), "sampling.resume")
	var left_after := lifecycle.sample_input(
		0, left_controls, 0.0, 0.0, 0.0, 0.0, false, DT, false, true
	)
	var right_after := lifecycle.sample_input(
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
	roster.join(PlayerRosterScript.Device.keyboard())
	roster.join(PlayerRosterScript.Device.gamepad(0))
	var lifecycle := SessionLifecycle.new(roster)
	lifecycle.start_attempt()
	lifecycle.request_pause()

	var probes := [
		{"call": func(): return lifecycle.request_pause()},
		{"call": func(): return lifecycle.retire_attempt("   ")},
		{"call": func(): return lifecycle.on_device_reconnected(PlayerRosterScript.Device.keyboard())},
		{"call": func(): return lifecycle.reassign_device(PlayerRosterScript.Device.gamepad(0), 0)},
		{"call": func(): return lifecycle.withdraw_to_ai(99)},
		{"call": func(): return lifecycle.acknowledge_focus_loss()},
	]
	for index in range(probes.size()):
		var before := _state_signature(lifecycle)
		var outcome: Dictionary = probes[index]["call"].call()
		var after := _state_signature(lifecycle)
		c.equal_str(after, before, "atomic.refusal_%d_keeps_state" % index)
		c.check(not bool(outcome.get("ok", true)), "atomic.refusal_%d_is_refused" % index)
	c.equal(lifecycle.decision_count(), probes.size() + 2, "atomic.decision_count")
	return c.result()


func _case_deterministic_replay() -> Dictionary:
	var c := Case.new()
	c.name = "deterministic_replay"
	var first := _replay_pair()
	var second := _replay_pair()
	if first.is_empty() or second.is_empty():
		c.check(false, "replay.pair_builds")
		return c.result()
	_replay_script(first["lifecycle"], first["race"])
	_replay_script(second["lifecycle"], second["race"])
	c.equal_str(first["lifecycle"].snapshot(), second["lifecycle"].snapshot(), "replay.snapshots_match")
	c.equal_str(first["lifecycle"].telemetry(), second["lifecycle"].telemetry(), "replay.telemetry_matches")
	c.equal_str(first["lifecycle"].decisions(), second["lifecycle"].decisions(), "replay.decisions_match")
	c.equal_str(first["race"].snapshot(), second["race"].snapshot(), "replay.race_snapshots_match")
	c.measurements["decision_count"] = first["lifecycle"].decision_count()
	return c.result()


func _case_instance_independence() -> Dictionary:
	var c := Case.new()
	c.name = "instance_independence"
	var left_roster := PlayerRosterScript.new()
	left_roster.join(PlayerRosterScript.Device.keyboard())
	var right_roster := PlayerRosterScript.new()
	right_roster.join(PlayerRosterScript.Device.keyboard())
	var left := SessionLifecycle.new(left_roster)
	var right := SessionLifecycle.new(right_roster)

	left.request_pause()
	left.start_attempt()
	left.on_focus_lost()
	left.acknowledge_focus_loss()
	left.withdraw_to_ai(0)
	left.apply_event_boundary()

	c.equal_str(_state_signature(right), _state_signature(SessionLifecycle.new(right_roster)), "independence.right_unchanged")
	c.check(right.is_paused() == false, "independence.right_unpaused")
	c.check(right.is_attempt_live() == false, "independence.right_no_attempt")
	c.equal(right.slot_mode(0), "human", "independence.right_still_human")
	c.equal(right.telemetry()["refusals"], 0, "independence.right_no_refusals")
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
	return c.result()


# --- Helpers -----------------------------------------------------------------


func _roster_with_keyboard() -> PlayerRosterScript:
	var roster := PlayerRosterScript.new()
	roster.join(PlayerRosterScript.Device.keyboard())
	return roster


static func _race_state(p_ids: Array) -> RaceState:
	var result: Dictionary = RaceState.build_state(
		_race_progress(),
		_race_participants(p_ids),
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


static func _race_participants(p_ids: Array) -> Array:
	var participants := []
	for index in range(p_ids.size()):
		participants.append(
			{
				"participant_id": str(p_ids[index]),
				"display_name": str(p_ids[index]),
				"is_human": true,
				"grid_slot": index,
			}
		)
	return participants


func _replay_pair() -> Dictionary:
	var roster := PlayerRosterScript.new()
	roster.join(PlayerRosterScript.Device.keyboard())
	roster.join(PlayerRosterScript.Device.gamepad(0))
	roster.join(PlayerRosterScript.Device.gamepad(1))
	var race := _race_state(["a", "b"])
	if race == null:
		return {}
	return {
		"lifecycle": SessionLifecycle.new(roster, race),
		"race": race,
	}


func _replay_script(p_lifecycle: SessionLifecycle, p_race: RaceState) -> void:
	p_lifecycle.request_pause()
	p_lifecycle.request_pause()
	p_lifecycle.request_resume()
	p_lifecycle.start_attempt()
	p_lifecycle.on_focus_lost()
	p_lifecycle.on_focus_gained()
	p_lifecycle.acknowledge_focus_loss()
	p_lifecycle.advance_race({})
	p_lifecycle.retire_attempt("replay_reason")
	p_lifecycle.advance_race({})
	p_lifecycle.start_attempt()
	p_lifecycle.advance_race({})
	p_lifecycle.on_device_disconnected(PlayerRosterScript.Device.gamepad(0))
	p_lifecycle.on_device_reconnected(PlayerRosterScript.Device.gamepad(0))
	p_lifecycle.reassign_device(PlayerRosterScript.Device.gamepad(0), 3)
	p_lifecycle.withdraw_to_ai(3)
	p_lifecycle.apply_event_boundary()
	p_lifecycle.apply_event_boundary()
	p_lifecycle.on_device_disconnected(PlayerRosterScript.Device.gamepad(1))
	p_lifecycle.on_device_disconnected(PlayerRosterScript.Device.gamepad(1))
	p_lifecycle.on_device_reconnected(PlayerRosterScript.Device.gamepad(1))
	p_lifecycle.retire_attempt("second_retirement")


static func _state_signature(p_lifecycle: SessionLifecycle) -> Dictionary:
	var snapshot := p_lifecycle.snapshot()
	return {
		"paused": snapshot["paused"],
		"focus_lost": snapshot["focus_lost"],
		"awaiting_focus_ack": snapshot["awaiting_focus_ack"],
		"attempt_live": snapshot["attempt_live"],
		"attempt_retired": snapshot["attempt_retired"],
		"retirement_reason": snapshot["retirement_reason"],
		"unavailable_slots": snapshot["unavailable_slots"],
		"ai_devices": snapshot["ai_devices"],
		"pending_withdrawals": snapshot["pending_withdrawals"],
	}
