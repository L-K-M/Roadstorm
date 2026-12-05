extends RefCounted
## Focused deterministic checks for the bounded single-player game-flow slice.

const FlowScript = preload("res://src/presentation/game_flow.gd")
const GameFlow = FlowScript

const SELECTION := {"profile_id": "profile.local.1", "car_id": "car.starter"}
const RESULT := {
	"attempt_id": 1,
	"outcome": GameFlow.Outcome.COMPLETED,
	"elapsed_ms": 65432,
	"finish_position": 1,
}


class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual: Variant, expected: Variant, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func accepts(result: Dictionary, message: String) -> bool:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append("%s: expected acceptance, got %s (%s)" % [
				message, str(result.get("code_name", "missing")), str(result.get("error", ""))
			])
			return false
		checks += 1
		if not bool(result.get("changed", false)):
			failures.append(message + ": accepted event must report changed")
		return true

	func refuses_atomic(flow: GameFlow, event: int, code: int, message: String, payload: Dictionary = {}) -> void:
		var before := flow.snapshot()
		var result := flow.apply_event(event, payload)
		checks += 1
		if bool(result.get("ok", true)):
			failures.append(message + ": expected refusal, got acceptance")
		checks += 1
		if int(result.get("code", -1)) != code:
			failures.append("%s: expected %s, got %s" % [
				message, GameFlow.refusal_name(code), str(result.get("code_name", "missing"))
			])
		checks += 1
		if bool(result.get("changed", true)):
			failures.append(message + ": refusal must report changed=false")
		checks += 1
		if str(result.get("error", "")).strip_edges().is_empty():
			failures.append(message + ": refusal needs an actionable error")
		checks += 1
		if flow.snapshot() != before:
			failures.append(message + ": refusal mutated the snapshot")

	func report() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
		}


var case_results: Array[Dictionary] = []


func run_all() -> Dictionary:
	for call in [
		Callable(self, "_case_positive_flow"),
		Callable(self, "_case_menu_and_join_refusals"),
		Callable(self, "_case_selection_validation"),
		Callable(self, "_case_readiness_and_start_validation"),
		Callable(self, "_case_result_validation"),
		Callable(self, "_case_modes_and_rewards"),
		Callable(self, "_case_profile_persistence"),
		Callable(self, "_case_result_integrity"),
		Callable(self, "_case_cancellation"),
		Callable(self, "_case_abandonment"),
		Callable(self, "_case_rematch"),
		Callable(self, "_case_dnf_result"),
		Callable(self, "_case_return_to_menu"),
		Callable(self, "_case_out_of_order_events"),
		Callable(self, "_case_deterministic_replay"),
		Callable(self, "_case_event_matrix"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		print("GAME_FLOW_LAB_CASE ", JSON.stringify(result))
	var checks := 0
	var failures := 0
	for result in case_results:
		checks += int(result["checks"])
		failures += int(result["checks_failed"])
	return {
		"schema": "roadstorm.game_flow_lab.summary.v1",
		"pass": failures == 0,
		"cases": case_results.size(),
		"checks": checks,
		"checks_failed": failures,
	}


func _ready_flow() -> GameFlow:
	var flow := GameFlow.new()
	flow.apply_event(GameFlow.Event.JOIN)
	flow.apply_event(GameFlow.Event.SELECT_PROFILE, SELECTION)
	flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
	return flow


func _ready_flow_with_persistence(persistence: int, profile_id: String, attempt_mode: int) -> GameFlow:
	var flow := GameFlow.new(attempt_mode, persistence)
	flow.apply_event(GameFlow.Event.JOIN)
	flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": profile_id, "car_id": SELECTION["car_id"]})
	flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
	return flow


func _finished_flow() -> GameFlow:
	var flow := _ready_flow()
	flow.apply_event(GameFlow.Event.START_RACE)
	flow.apply_event(GameFlow.Event.SUBMIT_RESULT, RESULT)
	return flow


func _case_positive_flow() -> Dictionary:
	var c := Case.new()
	c.name = "positive_menu_join_select_race_results"
	var flow := GameFlow.new()
	c.equal(flow.snapshot()["state"], GameFlow.State.MENU, "initial menu")
	c.accepts(flow.apply_event(GameFlow.Event.JOIN), "join")
	c.equal(flow.snapshot()["state"], GameFlow.State.JOIN, "join state")
	c.accepts(flow.apply_event(GameFlow.Event.SELECT_PROFILE, SELECTION), "select")
	c.equal(flow.snapshot()["ready_state"], GameFlow.ReadyState.NOT_READY, "selection resets readiness")
	c.accepts(flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY}), "ready")
	c.accepts(flow.apply_event(GameFlow.Event.START_RACE), "start")
	c.equal(flow.snapshot()["attempt_id"], 1, "first attempt identity")
	c.accepts(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, RESULT), "submit result")
	c.equal(flow.snapshot()["state"], GameFlow.State.RESULTS, "results state")
	c.equal(flow.snapshot()["outcome"], GameFlow.Outcome.COMPLETED, "completed outcome")
	c.equal(flow.accepted_result()["completion_awarded"], true, "completion is awarded once")
	c.accepts(flow.apply_event(GameFlow.Event.REMATCH), "rematch")
	c.equal(flow.snapshot()["attempt_id"], 2, "fresh rematch identity")
	return c.report()


func _case_menu_and_join_refusals() -> Dictionary:
	var c := Case.new()
	c.name = "menu_and_join_refusals"
	var flow := GameFlow.new()
	c.refuses_atomic(flow, GameFlow.Event.JOIN + 1000, GameFlow.Refusal.INVALID_EVENT, "unknown event")
	c.refuses_atomic(flow, GameFlow.Event.SELECT_PROFILE, GameFlow.Refusal.WRONG_STATE, "select from menu", SELECTION)
	c.refuses_atomic(flow, GameFlow.Event.CANCEL, GameFlow.Refusal.WRONG_STATE, "cancel from menu")
	c.refuses_atomic(flow, GameFlow.Event.START_RACE, GameFlow.Refusal.WRONG_STATE, "start from menu")
	c.refuses_atomic(flow, GameFlow.Event.SUBMIT_RESULT, GameFlow.Refusal.WRONG_STATE, "result from menu", RESULT)
	c.accepts(flow.apply_event(GameFlow.Event.JOIN), "join")
	c.refuses_atomic(flow, GameFlow.Event.JOIN, GameFlow.Refusal.WRONG_STATE, "duplicate join")
	c.refuses_atomic(flow, GameFlow.Event.REMATCH, GameFlow.Refusal.WRONG_STATE, "rematch without results")
	return c.report()


func _case_selection_validation() -> Dictionary:
	var c := Case.new()
	c.name = "selection_validation"
	var flow := GameFlow.new()
	flow.apply_event(GameFlow.Event.JOIN)
	c.refuses_atomic(flow, GameFlow.Event.SELECT_PROFILE, GameFlow.Refusal.INVALID_PROFILE, "empty profile", {"profile_id": "  ", "car_id": "car"})
	c.refuses_atomic(flow, GameFlow.Event.SELECT_PROFILE, GameFlow.Refusal.INVALID_CAR, "empty car", {"profile_id": "p", "car_id": ""})
	c.refuses_atomic(flow, GameFlow.Event.SELECT_PROFILE, GameFlow.Refusal.INVALID_PROFILE, "missing fields")
	c.refuses_atomic(flow, GameFlow.Event.SELECT_PROFILE, GameFlow.Refusal.INVALID_PROFILE, "non-string profile", {"profile_id": 7, "car_id": "car"})
	c.refuses_atomic(flow, GameFlow.Event.SELECT_PROFILE, GameFlow.Refusal.INVALID_CAR, "non-string car", {"profile_id": "profile", "car_id": 7})
	c.accepts(flow.apply_event(GameFlow.Event.SELECT_PROFILE, SELECTION), "valid selection")
	c.accepts(flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "p2", "car_id": "car2"}), "change unready selection")
	c.equal(flow.snapshot()["profile_id"], "p2", "new profile")
	c.equal(flow.snapshot()["car_id"], "car2", "new car")
	return c.report()


func _case_readiness_and_start_validation() -> Dictionary:
	var c := Case.new()
	c.name = "readiness_and_start_validation"
	var flow := GameFlow.new()
	flow.apply_event(GameFlow.Event.JOIN)
	flow.apply_event(GameFlow.Event.SELECT_PROFILE, SELECTION)
	c.refuses_atomic(flow, GameFlow.Event.START_RACE, GameFlow.Refusal.NOT_READY, "start while not ready")
	c.refuses_atomic(flow, GameFlow.Event.SET_READY, GameFlow.Refusal.INVALID_READY_STATE, "boolean readiness", {"ready_state": true})
	c.refuses_atomic(flow, GameFlow.Event.SET_READY, GameFlow.Refusal.INVALID_READY_STATE, "unset readiness", {"ready_state": GameFlow.ReadyState.UNSET})
	c.refuses_atomic(flow, GameFlow.Event.SET_READY, GameFlow.Refusal.INVALID_READY_STATE, "unknown readiness", {"ready_state": 99})
	c.accepts(flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY}), "ready")
	c.refuses_atomic(flow, GameFlow.Event.SELECT_PROFILE, GameFlow.Refusal.ALREADY_READY, "change ready selection", SELECTION)
	c.accepts(flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.NOT_READY}), "revoke ready")
	c.refuses_atomic(flow, GameFlow.Event.START_RACE, GameFlow.Refusal.NOT_READY, "start after revoke")
	return c.report()


func _case_result_validation() -> Dictionary:
	var c := Case.new()
	c.name = "result_validation"
	var bad_results := [
		[{}, GameFlow.Refusal.INVALID_ATTEMPT_ID],
		[{"attempt_id": 0, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1, "finish_position": 1}, GameFlow.Refusal.INVALID_ATTEMPT_ID],
		[{"attempt_id": 2, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1, "finish_position": 1}, GameFlow.Refusal.ATTEMPT_MISMATCH],
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.ABANDONED, "elapsed_ms": 1, "finish_position": 1}, GameFlow.Refusal.INVALID_RESULT_OUTCOME],
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": -1, "finish_position": 1}, GameFlow.Refusal.INVALID_ELAPSED_MS],
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1, "finish_position": 0}, GameFlow.Refusal.INVALID_FINISH_POSITION],
	]
	for index in range(bad_results.size()):
		var flow := _ready_flow()
		flow.apply_event(GameFlow.Event.START_RACE)
		c.refuses_atomic(flow, GameFlow.Event.SUBMIT_RESULT, bad_results[index][1], "bad result %d" % index, bad_results[index][0])
		c.accepts(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, RESULT), "valid result after refusal %d" % index)
		c.refuses_atomic(flow, GameFlow.Event.SUBMIT_RESULT, GameFlow.Refusal.WRONG_STATE, "duplicate result %d" % index, RESULT)
	return c.report()


func _case_modes_and_rewards() -> Dictionary:
	var c := Case.new()
	c.name = "mode_tagged_results_and_reward_eligibility"
	# J03's exact payload remains valid and receives explicit mode metadata.
	var legacy := _ready_flow()
	legacy.apply_event(GameFlow.Event.START_RACE)
	c.accepts(legacy.apply_event(GameFlow.Event.SUBMIT_RESULT, RESULT), "J03 payload without mode")
	c.equal(legacy.accepted_result()["mode"], GameFlow.Mode.QUICK_RACE, "legacy defaults to quick race")
	c.equal(legacy.accepted_result()["mode_name"], "quick_race", "mode name")
	c.equal(legacy.accepted_result()["reward_eligible"], true, "completed solo quick race eligible")
	for mode in [GameFlow.Mode.PRACTICE, GameFlow.Mode.TIME_ATTACK, GameFlow.Mode.ARCADE_RUSH, GameFlow.Mode.LOCAL_CUP, GameFlow.Mode.LOCAL_EXHIBITION]:
		var flow := _ready_flow()
		flow.apply_event(GameFlow.Event.START_RACE)
		var payload := RESULT.duplicate(true)
		payload["mode"] = mode
		payload["reward_eligible"] = false
		c.accepts(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, payload), "nonreward mode %s" % GameFlow.mode_name(mode))
		c.equal(flow.accepted_result()["reward_eligible"], false, "no reward %s" % GameFlow.mode_name(mode))
		c.equal(flow.accepted_result()["mode"], mode, "mode retained")
	var career := _ready_flow()
	career.apply_event(GameFlow.Event.START_RACE)
	var career_payload := RESULT.duplicate(true)
	career_payload["mode"] = GameFlow.Mode.CAREER
	c.accepts(career.apply_event(GameFlow.Event.SUBMIT_RESULT, career_payload), "career eligible")
	c.equal(career.accepted_result()["reward_eligible"], true, "career reward eligibility")
	for mode in [GameFlow.Mode.QUICK_RACE, GameFlow.Mode.CAREER, GameFlow.Mode.PRACTICE]:
		var flow := _ready_flow()
		flow.apply_event(GameFlow.Event.START_RACE)
		var dnf := {"attempt_id": 1, "mode": mode, "outcome": GameFlow.Outcome.DNF,
			"elapsed_ms": 1000, "finish_position": 8, "dnf_reason": "deadline"}
		c.accepts(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, dnf), "dnf %s" % GameFlow.mode_name(mode))
		c.equal(flow.accepted_result()["reward_eligible"], false, "dnf never eligible %s" % GameFlow.mode_name(mode))
	var flow := _ready_flow()
	flow.apply_event(GameFlow.Event.START_RACE)
	for bad in [
		[{"mode": 99, "reward_eligible": false}, GameFlow.Refusal.INVALID_MODE],
		[{"mode": "practice", "reward_eligible": false}, GameFlow.Refusal.INVALID_MODE],
		[{"mode": GameFlow.Mode.PRACTICE, "reward_eligible": true}, GameFlow.Refusal.INVALID_REWARD_ELIGIBILITY],
		[{"mode": GameFlow.Mode.PRACTICE, "reward_eligible": 0}, GameFlow.Refusal.INVALID_REWARD_ELIGIBILITY],
	]:
		var payload := RESULT.duplicate(true)
		payload.merge(bad[0])
		c.refuses_atomic(flow, GameFlow.Event.SUBMIT_RESULT, bad[1], "invalid mode/reward metadata", payload)
	return c.report()


func _case_profile_persistence() -> Dictionary:
	var c := Case.new()
	c.name = "profile_persistence_guest_results_and_saved_controls"
	var guest := _ready_flow_with_persistence(GameFlow.ProfilePersistence.MEMORY_ONLY, "guest", GameFlow.Mode.QUICK_RACE)
	guest.apply_event(GameFlow.Event.START_RACE)
	var guest_payload := RESULT.duplicate(true)
	guest_payload["profile_persistence"] = GameFlow.ProfilePersistence.MEMORY_ONLY
	guest_payload["reward_eligible"] = false
	c.accepts(guest.apply_event(GameFlow.Event.SUBMIT_RESULT, guest_payload), "memory-only Quick Race completion")
	var accepted := guest.accepted_result()
	c.equal(accepted["mode"], GameFlow.Mode.QUICK_RACE, "Guest retains the real Quick Race mode")
	c.equal(accepted["profile_persistence"], GameFlow.ProfilePersistence.MEMORY_ONLY, "Guest result is explicitly memory-only")
	c.equal(accepted["profile_persistence_name"], "memory_only", "Guest persistence name is stable")
	c.equal(accepted["reward_eligible"], false, "Guest completion never earns profile rewards")
	c.equal(accepted["completion_awarded"], true, "Guest completion remains a classified completion")
	c.equal(guest.snapshot()["profile_persistence_name"], "memory_only", "snapshot carries bound persistence")
	c.accepts(guest.apply_event(GameFlow.Event.REMATCH), "Guest rematch")
	c.equal(guest.snapshot()["attempt_id"], 2, "Guest rematch has a fresh deterministic attempt")
	c.equal(guest.snapshot()["profile_persistence"], GameFlow.ProfilePersistence.MEMORY_ONLY, "Guest rematch preserves persistence")
	c.equal(guest.accepted_result(), {}, "Guest rematch clears the prior result")
	var second_payload := RESULT.duplicate(true)
	second_payload["attempt_id"] = 2
	second_payload["profile_persistence"] = GameFlow.ProfilePersistence.MEMORY_ONLY
	second_payload["reward_eligible"] = false
	c.accepts(guest.apply_event(GameFlow.Event.SUBMIT_RESULT, second_payload), "second Guest completion")
	c.equal(guest.accepted_result()["reward_eligible"], false, "second Guest completion remains non-rewarding")
	var invalid := _ready_flow_with_persistence(GameFlow.ProfilePersistence.MEMORY_ONLY, "guest", GameFlow.Mode.QUICK_RACE)
	invalid.apply_event(GameFlow.Event.START_RACE)
	var bad_persistence := RESULT.duplicate(true)
	bad_persistence["profile_persistence"] = GameFlow.ProfilePersistence.SAVED
	c.refuses_atomic(invalid, GameFlow.Event.SUBMIT_RESULT, GameFlow.Refusal.INVALID_PROFILE_PERSISTENCE, "result cannot promote Guest to saved", bad_persistence)
	bad_persistence = RESULT.duplicate(true)
	bad_persistence["profile_persistence"] = "memory_only"
	c.refuses_atomic(invalid, GameFlow.Event.SUBMIT_RESULT, GameFlow.Refusal.INVALID_PROFILE_PERSISTENCE, "persistence requires an enum value", bad_persistence)
	var guest_mode := RESULT.duplicate(true)
	guest_mode["mode"] = "guest"
	c.refuses_atomic(invalid, GameFlow.Event.SUBMIT_RESULT, GameFlow.Refusal.INVALID_MODE, "Guest is not an arbitrary result mode", guest_mode)
	var guest_reward := RESULT.duplicate(true)
	guest_reward["reward_eligible"] = true
	c.refuses_atomic(invalid, GameFlow.Event.SUBMIT_RESULT, GameFlow.Refusal.INVALID_REWARD_ELIGIBILITY, "Guest cannot claim reward eligibility", guest_reward)
	for mode in [GameFlow.Mode.QUICK_RACE, GameFlow.Mode.CAREER]:
		var saved := _ready_flow_with_persistence(GameFlow.ProfilePersistence.SAVED, "guest", mode)
		saved.apply_event(GameFlow.Event.START_RACE)
		var saved_payload := RESULT.duplicate(true)
		saved_payload["mode"] = mode
		saved_payload["profile_persistence"] = GameFlow.ProfilePersistence.SAVED
		saved_payload["reward_eligible"] = true
		c.accepts(saved.apply_event(GameFlow.Event.SUBMIT_RESULT, saved_payload), "saved %s control remains eligible" % GameFlow.mode_name(mode))
		c.equal(saved.accepted_result()["profile_persistence"], GameFlow.ProfilePersistence.SAVED, "saved control keeps saved persistence")
		c.equal(saved.accepted_result()["reward_eligible"], true, "saved %s control keeps rewards" % GameFlow.mode_name(mode))
	var exhibition := _ready_flow_with_persistence(GameFlow.ProfilePersistence.SAVED, SELECTION["profile_id"], GameFlow.Mode.QUICK_RACE)
	exhibition.apply_event(GameFlow.Event.START_RACE)
	var exhibition_payload := RESULT.duplicate(true)
	exhibition_payload["mode"] = GameFlow.Mode.LOCAL_EXHIBITION
	exhibition_payload["profile_persistence"] = GameFlow.ProfilePersistence.SAVED
	exhibition_payload["reward_eligible"] = false
	c.accepts(exhibition.apply_event(GameFlow.Event.SUBMIT_RESULT, exhibition_payload), "non-reward mode remains a saved-profile result")
	c.equal(exhibition.accepted_result()["profile_persistence"], GameFlow.ProfilePersistence.SAVED, "mode cannot impersonate Guest persistence")
	c.equal(exhibition.accepted_result()["reward_eligible"], false, "mode still controls its own reward rules")
	var selection := GameFlow.new(GameFlow.Mode.QUICK_RACE, GameFlow.ProfilePersistence.SAVED)
	selection.apply_event(GameFlow.Event.JOIN)
	selection.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "guest", "car_id": SELECTION["car_id"], "profile_persistence": GameFlow.ProfilePersistence.MEMORY_ONLY})
	c.equal(selection.snapshot()["profile_persistence"], GameFlow.ProfilePersistence.SAVED, "selection payload cannot impersonate Guest persistence")
	c.equal(GameFlow.refusal_name(GameFlow.Refusal.INVALID_PROFILE_PERSISTENCE), "invalid_profile_persistence", "new refusal name is stable")
	return c.report()


func _case_result_integrity() -> Dictionary:
	var c := Case.new()
	c.name = "accepted_result_is_immutable"
	var flow := _finished_flow()
	var original := flow.accepted_result()
	var alias := flow.accepted_result()
	alias["elapsed_ms"] = -99
	alias["nested"] = {"changed": true}
	var decision_alias := flow.snapshot()
	decision_alias["accepted_result"]["finish_position"] = 99
	c.equal(flow.accepted_result(), original, "caller mutation cannot rewrite accepted result")
	c.refuses_atomic(flow, GameFlow.Event.START_RACE, GameFlow.Refusal.WRONG_STATE, "cannot replace accepted attempt")
	c.refuses_atomic(flow, GameFlow.Event.ABANDON, GameFlow.Refusal.WRONG_STATE, "cannot abandon accepted results")
	c.equal(flow.accepted_result()["completion_awarded"], true, "accepted completion retained")
	return c.report()


func _case_cancellation() -> Dictionary:
	var c := Case.new()
	c.name = "cancellation_before_race"
	for stage in [GameFlow.State.JOIN, GameFlow.State.SELECT]:
		var flow := GameFlow.new()
		flow.apply_event(GameFlow.Event.JOIN)
		if stage == GameFlow.State.SELECT:
			flow.apply_event(GameFlow.Event.SELECT_PROFILE, SELECTION)
			flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
		c.accepts(flow.apply_event(GameFlow.Event.CANCEL), "cancel from %s" % GameFlow.state_name(stage))
		var snap := flow.snapshot()
		c.equal(snap["state"], GameFlow.State.MENU, "cancel returns menu")
		c.equal(snap["outcome"], GameFlow.Outcome.CANCELLED, "explicit cancelled outcome")
		c.equal(snap["profile_id"], "", "cancel clears profile")
		c.equal(snap["car_id"], "", "cancel clears car")
		c.equal(snap["attempt_id"], 0, "cancel creates no attempt")
		c.equal(snap["accepted_result"], {}, "cancel has no completion result")
		c.refuses_atomic(flow, GameFlow.Event.SUBMIT_RESULT, GameFlow.Refusal.WRONG_STATE, "cancel cannot submit result", RESULT)
	return c.report()


func _case_abandonment() -> Dictionary:
	var c := Case.new()
	c.name = "abandonment_after_race"
	var flow := _ready_flow()
	flow.apply_event(GameFlow.Event.START_RACE)
	c.accepts(flow.apply_event(GameFlow.Event.ABANDON), "abandon")
	var snap := flow.snapshot()
	c.equal(snap["state"], GameFlow.State.MENU, "abandon returns menu")
	c.equal(snap["outcome"], GameFlow.Outcome.ABANDONED, "explicit abandoned outcome")
	c.equal(snap["attempt_sequence"], 1, "abandoned attempt remains in sequence")
	c.equal(snap["attempt_id"], 0, "no live attempt after abandon")
	c.equal(snap["accepted_result"], {}, "abandon has no accepted result")
	c.equal(snap["profile_id"], SELECTION["profile_id"], "abandon retains selected profile")
	c.refuses_atomic(flow, GameFlow.Event.REMATCH, GameFlow.Refusal.WRONG_STATE, "abandon cannot rematch as result")
	c.accepts(flow.apply_event(GameFlow.Event.JOIN), "join after abandon")
	c.refuses_atomic(flow, GameFlow.Event.SUBMIT_RESULT, GameFlow.Refusal.WRONG_STATE, "abandon cannot submit late result", RESULT)
	return c.report()


func _case_rematch() -> Dictionary:
	var c := Case.new()
	c.name = "rematch_identity_and_selection"
	var flow := _finished_flow()
	c.accepts(flow.apply_event(GameFlow.Event.REMATCH), "first rematch")
	c.equal(flow.snapshot()["attempt_id"], 2, "fresh attempt")
	c.equal(flow.snapshot()["profile_id"], SELECTION["profile_id"], "profile retained")
	c.equal(flow.snapshot()["car_id"], SELECTION["car_id"], "car retained")
	c.equal(flow.accepted_result(), {}, "previous result not attached to new attempt")
	c.equal(flow.snapshot()["outcome"], GameFlow.Outcome.NONE, "rematch not pre-completed")
	c.accepts(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": 2, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 60000, "finish_position": 2}), "second result")
	c.accepts(flow.apply_event(GameFlow.Event.REMATCH), "second rematch")
	c.equal(flow.snapshot()["attempt_id"], 3, "monotonic fresh attempt")
	return c.report()


## A classified DNF reaches RESULTS with rematch, but is never a completion.
func _case_dnf_result() -> Dictionary:
	var c := Case.new()
	c.name = "dnf_result_reaches_results_with_rematch"
	var dnf := {"attempt_id": 1, "outcome": GameFlow.Outcome.DNF, "elapsed_ms": 241000,
		"finish_position": 8, "dnf_reason": "deadline"}
	var bad_results := [
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.DNF, "elapsed_ms": 1, "finish_position": 8}, GameFlow.Refusal.INVALID_DNF_REASON],
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.DNF, "elapsed_ms": 1, "finish_position": 8, "dnf_reason": "  "}, GameFlow.Refusal.INVALID_DNF_REASON],
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.DNF, "elapsed_ms": 1, "finish_position": 8, "dnf_reason": 7}, GameFlow.Refusal.INVALID_DNF_REASON],
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 1, "finish_position": 1, "dnf_reason": "deadline"}, GameFlow.Refusal.INVALID_DNF_REASON],
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.DNF, "elapsed_ms": -1, "finish_position": 8, "dnf_reason": "deadline"}, GameFlow.Refusal.INVALID_ELAPSED_MS],
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.DNF, "elapsed_ms": 1, "finish_position": 0, "dnf_reason": "deadline"}, GameFlow.Refusal.INVALID_FINISH_POSITION],
		[{"attempt_id": 1, "outcome": GameFlow.Outcome.CANCELLED, "elapsed_ms": 1, "finish_position": 8, "dnf_reason": "deadline"}, GameFlow.Refusal.INVALID_RESULT_OUTCOME],
	]
	var flow := _ready_flow()
	flow.apply_event(GameFlow.Event.START_RACE)
	for index in range(bad_results.size()):
		c.refuses_atomic(flow, GameFlow.Event.SUBMIT_RESULT, bad_results[index][1], "bad dnf result %d" % index, bad_results[index][0])
	c.accepts(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, dnf), "dnf result")
	var snap := flow.snapshot()
	c.equal(snap["state"], GameFlow.State.RESULTS, "dnf reaches results")
	c.equal(snap["outcome"], GameFlow.Outcome.DNF, "explicit dnf outcome")
	c.equal(snap["outcome_name"], "dnf", "dnf outcome name")
	var accepted := flow.accepted_result()
	c.equal(accepted.get("outcome"), GameFlow.Outcome.DNF, "accepted dnf outcome")
	c.equal(accepted.get("completion_awarded"), false, "dnf is never a completion")
	c.equal(accepted.get("dnf_reason"), "deadline", "dnf reason retained")
	c.equal(accepted.get("finish_position"), 8, "dnf classified place retained")
	c.equal(accepted.get("elapsed_ms"), 241000, "dnf classification clock retained")
	c.refuses_atomic(flow, GameFlow.Event.SUBMIT_RESULT, GameFlow.Refusal.WRONG_STATE, "dnf cannot be replaced", RESULT)
	c.accepts(flow.apply_event(GameFlow.Event.REMATCH), "rematch after dnf")
	c.equal(flow.snapshot()["attempt_id"], 2, "dnf rematch is a fresh attempt")
	c.equal(flow.accepted_result(), {}, "dnf result not attached to rematch")
	c.accepts(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": 2, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 60000, "finish_position": 1, "dnf_reason": ""}), "completed result with empty reason")
	c.equal(flow.accepted_result().get("completion_awarded"), true, "completion after dnf rematch")
	c.equal(flow.accepted_result().get("dnf_reason"), "", "completed result has no dnf reason")
	c.equal(GameFlow.outcome_name(GameFlow.Outcome.ABANDONED), "abandoned", "existing outcome values keep their names")
	c.equal(GameFlow.refusal_name(GameFlow.Refusal.RESULT_ALREADY_ACCEPTED), "result_already_accepted", "existing refusal values keep their names")
	return c.report()


func _case_return_to_menu() -> Dictionary:
	var c := Case.new()
	c.name = "return_to_menu_after_results"
	var flow := _finished_flow()
	c.accepts(flow.apply_event(GameFlow.Event.RETURN_TO_MENU), "return menu")
	var snap := flow.snapshot()
	c.equal(snap["state"], GameFlow.State.MENU, "menu state")
	c.equal(snap["outcome"], GameFlow.Outcome.COMPLETED, "last outcome remains explicit")
	c.equal(snap["accepted_result"], {}, "result no longer active")
	c.equal(snap["profile_id"], "", "selection cleared")
	c.accepts(flow.apply_event(GameFlow.Event.JOIN), "new flow")
	c.refuses_atomic(flow, GameFlow.Event.START_RACE, GameFlow.Refusal.WRONG_STATE, "cannot start from join")
	return c.report()


func _case_out_of_order_events() -> Dictionary:
	var c := Case.new()
	c.name = "out_of_order_refusals_are_atomic"
	var flow := _ready_flow()
	for event in [GameFlow.Event.SUBMIT_RESULT, GameFlow.Event.ABANDON, GameFlow.Event.REMATCH, GameFlow.Event.RETURN_TO_MENU]:
		c.refuses_atomic(flow, event, GameFlow.Refusal.WRONG_STATE, "out of order %s" % GameFlow.event_name(event), RESULT)
	flow.apply_event(GameFlow.Event.START_RACE)
	for event in [GameFlow.Event.CANCEL, GameFlow.Event.REMATCH, GameFlow.Event.RETURN_TO_MENU]:
		c.refuses_atomic(flow, event, GameFlow.Refusal.WRONG_STATE, "racing refusal %s" % GameFlow.event_name(event))
	return c.report()


func _run_replay_script(flow: GameFlow) -> Array:
	var decisions: Array = []
	decisions.append(flow.apply_event(GameFlow.Event.JOIN))
	decisions.append(flow.apply_event(GameFlow.Event.SELECT_PROFILE, SELECTION))
	decisions.append(flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY}))
	decisions.append(flow.apply_event(GameFlow.Event.START_RACE))
	decisions.append(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, RESULT))
	decisions.append(flow.apply_event(GameFlow.Event.REMATCH))
	decisions.append(flow.apply_event(GameFlow.Event.ABANDON))
	return decisions


func _run_guest_replay_script(flow: GameFlow) -> Array:
	var decisions: Array = []
	decisions.append(flow.apply_event(GameFlow.Event.JOIN))
	decisions.append(flow.apply_event(GameFlow.Event.SELECT_PROFILE, {"profile_id": "guest", "car_id": SELECTION["car_id"]}))
	decisions.append(flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY}))
	decisions.append(flow.apply_event(GameFlow.Event.START_RACE))
	decisions.append(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, RESULT))
	decisions.append(flow.apply_event(GameFlow.Event.REMATCH))
	decisions.append(flow.apply_event(GameFlow.Event.SUBMIT_RESULT, {"attempt_id": 2, "outcome": GameFlow.Outcome.COMPLETED, "elapsed_ms": 60000, "finish_position": 2}))
	decisions.append(flow.apply_event(GameFlow.Event.RETURN_TO_MENU))
	return decisions


func _case_deterministic_replay() -> Dictionary:
	var c := Case.new()
	c.name = "deterministic_replay_and_instance_independence"
	var left := GameFlow.new()
	var right := GameFlow.new()
	var left_decisions := _run_replay_script(left)
	var right_decisions := _run_replay_script(right)
	c.equal(left_decisions, right_decisions, "identical inputs produce identical decisions")
	c.equal(left.snapshot(), right.snapshot(), "identical inputs produce identical snapshots")
	var guest_left := GameFlow.new(GameFlow.Mode.QUICK_RACE, GameFlow.ProfilePersistence.MEMORY_ONLY)
	var guest_right := GameFlow.new(GameFlow.Mode.QUICK_RACE, GameFlow.ProfilePersistence.MEMORY_ONLY)
	var guest_left_decisions := _run_guest_replay_script(guest_left)
	var guest_right_decisions := _run_guest_replay_script(guest_right)
	c.equal(guest_left_decisions, guest_right_decisions, "identical Guest inputs produce identical decisions")
	c.equal(guest_left.snapshot(), guest_right.snapshot(), "identical Guest inputs produce identical snapshots")
	c.accepts(left.apply_event(GameFlow.Event.JOIN), "independent left instance")
	c.equal(right.snapshot()["state"], GameFlow.State.MENU, "right instance unaffected")
	return c.report()


func _case_event_matrix() -> Dictionary:
	var c := Case.new()
	c.name = "all_states_refuse_every_unsupported_event"
	var builders := [
		Callable(self, "_state_menu"),
		Callable(self, "_state_join"),
		Callable(self, "_state_select"),
		Callable(self, "_state_racing"),
		Callable(self, "_state_results"),
	]
	var allowed := {
		GameFlow.State.MENU: [GameFlow.Event.JOIN],
		GameFlow.State.JOIN: [GameFlow.Event.SELECT_PROFILE, GameFlow.Event.CANCEL],
		GameFlow.State.SELECT: [GameFlow.Event.SELECT_PROFILE, GameFlow.Event.SET_READY, GameFlow.Event.CANCEL, GameFlow.Event.START_RACE],
		GameFlow.State.RACING: [GameFlow.Event.SUBMIT_RESULT, GameFlow.Event.ABANDON],
		GameFlow.State.RESULTS: [GameFlow.Event.REMATCH, GameFlow.Event.RETURN_TO_MENU],
	}
	for builder in builders:
		var flow: GameFlow = builder.call()
		for event in GameFlow.Event.values():
			if event in allowed[flow.snapshot()["state"]]:
				continue
			var payload := SELECTION if event == GameFlow.Event.SELECT_PROFILE else RESULT
			c.refuses_atomic(flow, event, GameFlow.Refusal.WRONG_STATE, "matrix %s/%s" % [flow.snapshot()["state_name"], GameFlow.event_name(event)], payload)
	return c.report()


func _state_menu() -> GameFlow:
	return GameFlow.new()


func _state_join() -> GameFlow:
	var flow := GameFlow.new()
	flow.apply_event(GameFlow.Event.JOIN)
	return flow


func _state_select() -> GameFlow:
	var flow := GameFlow.new()
	flow.apply_event(GameFlow.Event.JOIN)
	flow.apply_event(GameFlow.Event.SELECT_PROFILE, SELECTION)
	return flow


func _state_racing() -> GameFlow:
	var flow := _ready_flow()
	flow.apply_event(GameFlow.Event.START_RACE)
	return flow


func _state_results() -> GameFlow:
	return _finished_flow()
