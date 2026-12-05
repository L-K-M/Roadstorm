class_name GameFlow
extends RefCounted
## Pure deterministic single-player menu-to-rematch flow controller (M5.3 slice).
##
## The caller owns UI, input, profile storage and race simulation. This class
## accepts validated intents through `apply_event()` and returns an atomic
## decision. It owns no scene, clock, RNG, file or network. A refusal leaves the
## complete observable snapshot unchanged.
##
## Flow: MENU -> JOIN -> SELECT -> RACING -> RESULTS. SET_READY gates race start.
## CANCEL is available before racing; ABANDON is available only after racing.
## REMATCH preserves the selected profile/car and starts a new deterministic
## attempt identity. Accepted results are copied on write and read and cannot be
## replaced. Cancellation and abandonment are terminal menu exits, never
## completions or rewards. A DNF result is a classified race result that reaches
## RESULTS (so rematch is available) but is never a completion or reward.

const DECISION_SCHEMA := "roadstorm.game_flow.decision.v1"
const SNAPSHOT_SCHEMA := "roadstorm.game_flow.snapshot.v1"

## Explicit readiness replaces a boolean so an unset answer differs from NO.
enum ReadyState {
	UNSET,
	NOT_READY,
	READY,
}

enum State {
	MENU,
	JOIN,
	SELECT,
	RACING,
	RESULTS,
}

enum Event {
	JOIN,
	SELECT_PROFILE,
	SET_READY,
	CANCEL,
	START_RACE,
	SUBMIT_RESULT,
	ABANDON,
	REMATCH,
	RETURN_TO_MENU,
	RESTART_PRACTICE,
}

## Result modes from GAME_DESIGN. LOCAL_CUP is distinct from solo Career:
## only the latter is assumed reward-eligible here. J21 owns final award rules.
enum Mode {
	QUICK_RACE,
	PRACTICE,
	TIME_ATTACK,
	ARCADE_RUSH,
	CAREER,
	LOCAL_CUP,
	LOCAL_EXHIBITION,
}

enum ProfilePersistence {
	SAVED,
	MEMORY_ONLY,
}

enum Outcome {
	NONE,
	COMPLETED,
	CANCELLED,
	ABANDONED,
	## Classified but not finished (deadline or safety cap). Appended last so
	## earlier serialized enum values keep their meaning.
	DNF,
}

enum Refusal {
	NONE = 0,
	INVALID_EVENT,
	INVALID_PAYLOAD,
	WRONG_STATE,
	INVALID_PROFILE,
	INVALID_CAR,
	INVALID_READY_STATE,
	ALREADY_READY,
	NOT_READY,
	NO_SELECTION,
	INVALID_ATTEMPT_ID,
	ATTEMPT_MISMATCH,
	INVALID_RESULT_OUTCOME,
	INVALID_ELAPSED_MS,
	INVALID_FINISH_POSITION,
	RESULT_ALREADY_ACCEPTED,
	INVALID_DNF_REASON,
	INVALID_MODE,
	INVALID_REWARD_ELIGIBILITY,
	INVALID_PROFILE_PERSISTENCE,
}

const STATE_NAMES := {
	State.MENU: "menu",
	State.JOIN: "join",
	State.SELECT: "select",
	State.RACING: "racing",
	State.RESULTS: "results",
}
const EVENT_NAMES := {
	Event.JOIN: "join",
	Event.SELECT_PROFILE: "select_profile",
	Event.SET_READY: "set_ready",
	Event.CANCEL: "cancel",
	Event.START_RACE: "start_race",
	Event.SUBMIT_RESULT: "submit_result",
	Event.ABANDON: "abandon",
	Event.REMATCH: "rematch",
	Event.RETURN_TO_MENU: "return_to_menu",
	Event.RESTART_PRACTICE: "restart_practice",
}
const READY_NAMES := {
	ReadyState.UNSET: "unset",
	ReadyState.NOT_READY: "not_ready",
	ReadyState.READY: "ready",
}
const MODE_NAMES := {
	Mode.QUICK_RACE: "quick_race",
	Mode.PRACTICE: "practice",
	Mode.TIME_ATTACK: "time_attack",
	Mode.ARCADE_RUSH: "arcade_rush",
	Mode.CAREER: "career",
	Mode.LOCAL_CUP: "local_cup",
	Mode.LOCAL_EXHIBITION: "local_exhibition",
}
const PROFILE_PERSISTENCE_NAMES := {
	ProfilePersistence.SAVED: "saved",
	ProfilePersistence.MEMORY_ONLY: "memory_only",
}
const OUTCOME_NAMES := {
	Outcome.NONE: "none",
	Outcome.COMPLETED: "completed",
	Outcome.CANCELLED: "cancelled",
	Outcome.ABANDONED: "abandoned",
	Outcome.DNF: "dnf",
}
const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.INVALID_EVENT: "invalid_event",
	Refusal.INVALID_PAYLOAD: "invalid_payload",
	Refusal.WRONG_STATE: "wrong_state",
	Refusal.INVALID_PROFILE: "invalid_profile",
	Refusal.INVALID_CAR: "invalid_car",
	Refusal.INVALID_READY_STATE: "invalid_ready_state",
	Refusal.ALREADY_READY: "already_ready",
	Refusal.NOT_READY: "not_ready",
	Refusal.NO_SELECTION: "no_selection",
	Refusal.INVALID_ATTEMPT_ID: "invalid_attempt_id",
	Refusal.ATTEMPT_MISMATCH: "attempt_mismatch",
	Refusal.INVALID_RESULT_OUTCOME: "invalid_result_outcome",
	Refusal.INVALID_ELAPSED_MS: "invalid_elapsed_ms",
	Refusal.INVALID_FINISH_POSITION: "invalid_finish_position",
	Refusal.RESULT_ALREADY_ACCEPTED: "result_already_accepted",
	Refusal.INVALID_DNF_REASON: "invalid_dnf_reason",
	Refusal.INVALID_MODE: "invalid_mode",
	Refusal.INVALID_REWARD_ELIGIBILITY: "invalid_reward_eligibility",
	Refusal.INVALID_PROFILE_PERSISTENCE: "invalid_profile_persistence",
}

var _state: State = State.MENU
var _ready_state: ReadyState = ReadyState.UNSET
var _profile_id := ""
var _car_id := ""
var _attempt_sequence := 0
var _attempt_id := 0
var _outcome: Outcome = Outcome.NONE
var _accepted_result: Dictionary = {}
var _attempt_mode: Mode
var _profile_persistence: ProfilePersistence


func _init(attempt_mode: Mode = Mode.QUICK_RACE, profile_persistence: ProfilePersistence = ProfilePersistence.SAVED) -> void:
	_attempt_mode = attempt_mode
	_profile_persistence = profile_persistence


static func state_name(value: int) -> String:
	return String(STATE_NAMES.get(value, "unknown"))


static func event_name(value: int) -> String:
	return String(EVENT_NAMES.get(value, "unknown"))


static func ready_name(value: int) -> String:
	return String(READY_NAMES.get(value, "unknown"))


static func mode_name(value: int) -> String:
	return String(MODE_NAMES.get(value, "unknown"))


static func profile_persistence_name(value: int) -> String:
	return String(PROFILE_PERSISTENCE_NAMES.get(value, "unknown"))


## True only for a completed solo Quick Race or Career finish. This is
## eligibility, not an award transaction; J21 applies amounts and idempotency.
static func mode_allows_rewards(value: int) -> bool:
	return value in [Mode.QUICK_RACE, Mode.CAREER]


static func outcome_name(value: int) -> String:
	return String(OUTCOME_NAMES.get(value, "unknown"))


static func refusal_name(value: int) -> String:
	return String(REFUSAL_NAMES.get(value, "unknown"))


## Apply one event and payload. All validation happens before mutation.
## SUBMIT_RESULT requires `attempt_id`, `outcome` (`Outcome.COMPLETED` or
## `Outcome.DNF`), a nonnegative integer `elapsed_ms` and a positive integer
## `finish_position` (the classified place). DNF also requires a nonempty
## string `dnf_reason`; COMPLETED accepts only an absent or empty reason. For a
## DNF, `elapsed_ms` is the race clock at classification, not a finish time.
## `mode` defaults to QUICK_RACE so the committed J03 RaceWorld payload stays
## valid. `reward_eligible` is derived, never trusted: if supplied it must be
## a boolean equal to the derived value. Only completed saved-profile Quick
## Race and Career results are eligible. Memory-only profiles and DNF results
## are never eligible; supplied persistence must match the bound value.
func apply_event(event: int, payload: Dictionary = {}) -> Dictionary:
	if not EVENT_NAMES.has(event):
		return _refuse(Refusal.INVALID_EVENT, "Unknown flow event %s." % event, event)
	if typeof(payload) != TYPE_DICTIONARY:
		return _refuse(Refusal.INVALID_PAYLOAD, "Event payload must be a dictionary.", event)

	match event:
		Event.JOIN:
			return _join(event)
		Event.SELECT_PROFILE:
			return _select_profile(event, payload)
		Event.SET_READY:
			return _set_ready(event, payload)
		Event.CANCEL:
			return _cancel(event)
		Event.START_RACE:
			return _start_race(event)
		Event.SUBMIT_RESULT:
			return _submit_result(event, payload)
		Event.ABANDON:
			return _abandon(event)
		Event.REMATCH:
			return _rematch(event)
		Event.RESTART_PRACTICE:
			return _restart_practice(event)
		Event.RETURN_TO_MENU:
			return _return_to_menu(event)
	return _refuse(Refusal.INVALID_EVENT, "Unsupported flow event.", event)


func _join(event: Event) -> Dictionary:
	if _state != State.MENU:
		return _refuse(Refusal.WRONG_STATE, "JOIN is accepted only from MENU.", event)
	_reset_selection()
	_outcome = Outcome.NONE
	_state = State.JOIN
	return _accept(event, "join")


func _select_profile(event: Event, payload: Dictionary) -> Dictionary:
	if _state not in [State.JOIN, State.SELECT]:
		return _refuse(Refusal.WRONG_STATE, "Profile selection requires JOIN or SELECT.", event)
	if _ready_state == ReadyState.READY:
		return _refuse(Refusal.ALREADY_READY, "Revoke readiness before changing selection.", event)
	var profile_value: Variant = payload.get("profile_id", "")
	var car_value: Variant = payload.get("car_id", "")
	if typeof(profile_value) != TYPE_STRING or str(profile_value).strip_edges().is_empty():
		return _refuse(Refusal.INVALID_PROFILE, "profile_id must be a nonempty string.", event)
	if typeof(car_value) != TYPE_STRING or str(car_value).strip_edges().is_empty():
		return _refuse(Refusal.INVALID_CAR, "car_id must be a nonempty string.", event)
	var profile_id := str(profile_value)
	var car_id := str(car_value)
	_profile_id = profile_id
	_car_id = car_id
	_ready_state = ReadyState.NOT_READY
	_state = State.SELECT
	return _accept(event, "select_profile")


func _set_ready(event: Event, payload: Dictionary) -> Dictionary:
	if _state != State.SELECT:
		return _refuse(Refusal.WRONG_STATE, "Readiness requires SELECT.", event)
	var ready: Variant = payload.get("ready_state", ReadyState.UNSET)
	if typeof(ready) != TYPE_INT or not READY_NAMES.has(ready):
		return _refuse(Refusal.INVALID_READY_STATE, "ready_state must be a ReadyState enum value.", event)
	if ready == ReadyState.UNSET:
		return _refuse(Refusal.INVALID_READY_STATE, "UNSET is not an explicit readiness answer.", event)
	_ready_state = ready
	return _accept(event, "set_ready")


func _cancel(event: Event) -> Dictionary:
	if _state not in [State.JOIN, State.SELECT]:
		return _refuse(Refusal.WRONG_STATE, "CANCEL is accepted only before race start.", event)
	_reset_selection()
	_attempt_id = 0
	_outcome = Outcome.CANCELLED
	_state = State.MENU
	return _accept(event, "cancel")


func _start_race(event: Event) -> Dictionary:
	if _state != State.SELECT:
		return _refuse(Refusal.WRONG_STATE, "Race start requires SELECT.", event)
	if _profile_id.is_empty() or _car_id.is_empty():
		return _refuse(Refusal.NO_SELECTION, "Select a profile and car before racing.", event)
	if _ready_state != ReadyState.READY:
		return _refuse(Refusal.NOT_READY, "Explicit READY is required before race start.", event)
	_attempt_sequence += 1
	_attempt_id = _attempt_sequence
	_accepted_result.clear()
	_outcome = Outcome.NONE
	_state = State.RACING
	return _accept(event, "start_race")


func _submit_result(event: Event, payload: Dictionary) -> Dictionary:
	if _state != State.RACING:
		return _refuse(Refusal.WRONG_STATE, "Results require a live race attempt.", event)
	var attempt_id: Variant = payload.get("attempt_id", -1)
	if typeof(attempt_id) != TYPE_INT or attempt_id <= 0:
		return _refuse(Refusal.INVALID_ATTEMPT_ID, "attempt_id must be a positive integer.", event)
	if attempt_id != _attempt_id:
		return _refuse(Refusal.ATTEMPT_MISMATCH, "Result attempt_id is not the live attempt.", event)
	var result_outcome: Variant = payload.get("outcome", Outcome.NONE)
	if typeof(result_outcome) != TYPE_INT or result_outcome not in [Outcome.COMPLETED, Outcome.DNF]:
		return _refuse(Refusal.INVALID_RESULT_OUTCOME, "Only COMPLETED or DNF results can be submitted.", event)
	var elapsed_ms: Variant = payload.get("elapsed_ms", -1)
	if typeof(elapsed_ms) != TYPE_INT or elapsed_ms < 0:
		return _refuse(Refusal.INVALID_ELAPSED_MS, "elapsed_ms must be a nonnegative integer.", event)
	var finish_position: Variant = payload.get("finish_position", 0)
	if typeof(finish_position) != TYPE_INT or finish_position <= 0:
		return _refuse(Refusal.INVALID_FINISH_POSITION, "finish_position must be a positive integer.", event)
	var dnf_reason: Variant = payload.get("dnf_reason", "")
	if typeof(dnf_reason) != TYPE_STRING:
		return _refuse(Refusal.INVALID_DNF_REASON, "dnf_reason must be a string.", event)
	var has_reason := not str(dnf_reason).strip_edges().is_empty()
	if result_outcome == Outcome.DNF and not has_reason:
		return _refuse(Refusal.INVALID_DNF_REASON, "A DNF result requires a nonempty dnf_reason.", event)
	if result_outcome == Outcome.COMPLETED and has_reason:
		return _refuse(Refusal.INVALID_DNF_REASON, "A COMPLETED result cannot carry a dnf_reason.", event)
	var result_mode: Variant = payload.get("mode", Mode.QUICK_RACE)
	if typeof(result_mode) != TYPE_INT or not MODE_NAMES.has(result_mode):
		return _refuse(Refusal.INVALID_MODE, "mode must be a Mode enum value.", event)
	var supplied_persistence: Variant = payload.get("profile_persistence", _profile_persistence)
	if typeof(supplied_persistence) != TYPE_INT or int(supplied_persistence) != _profile_persistence:
		return _refuse(Refusal.INVALID_PROFILE_PERSISTENCE, "profile_persistence must match the bound profile persistence.", event)
	var completed: bool = result_outcome == Outcome.COMPLETED
	var reward_eligible := completed and _profile_persistence == ProfilePersistence.SAVED and mode_allows_rewards(result_mode)
	if payload.has("reward_eligible"):
		var supplied_eligibility: Variant = payload["reward_eligible"]
		if typeof(supplied_eligibility) != TYPE_BOOL or bool(supplied_eligibility) != reward_eligible:
			return _refuse(Refusal.INVALID_REWARD_ELIGIBILITY, "reward_eligible must match the profile persistence, mode and outcome.", event)
	_accepted_result = {
		"attempt_id": _attempt_id,
		"profile_id": _profile_id,
		"car_id": _car_id,
		"mode": result_mode,
		"mode_name": mode_name(result_mode),
		"profile_persistence": _profile_persistence,
		"profile_persistence_name": profile_persistence_name(_profile_persistence),
		"reward_eligible": reward_eligible,
		"outcome": result_outcome,
		"elapsed_ms": elapsed_ms,
		"finish_position": finish_position,
		"completion_awarded": completed,
		"dnf_reason": "" if completed else str(dnf_reason),
	}
	_outcome = result_outcome
	_state = State.RESULTS
	return _accept(event, "submit_result")


func _abandon(event: Event) -> Dictionary:
	if _state != State.RACING:
		return _refuse(Refusal.WRONG_STATE, "ABANDON requires a live race attempt.", event)
	_accepted_result.clear()
	_attempt_id = 0
	_outcome = Outcome.ABANDONED
	_state = State.MENU
	return _accept(event, "abandon")


func _restart_practice(event: Event) -> Dictionary:
	if _state != State.RACING or _attempt_mode != Mode.PRACTICE:
		return _refuse(Refusal.WRONG_STATE, "Restart requires an active Practice attempt.", event)
	_attempt_sequence += 1
	_attempt_id = _attempt_sequence
	return _accept(event, "restart_practice")


func _rematch(event: Event) -> Dictionary:
	if _state != State.RESULTS:
		return _refuse(Refusal.WRONG_STATE, "REMATCH requires accepted results.", event)
	if _accepted_result.is_empty():
		return _refuse(Refusal.WRONG_STATE, "REMATCH requires an immutable accepted result.", event)
	# Selection and the monotonic attempt sequence intentionally survive.
	_ready_state = ReadyState.READY
	_attempt_sequence += 1
	_attempt_id = _attempt_sequence
	_accepted_result.clear()
	_outcome = Outcome.NONE
	_state = State.RACING
	return _accept(event, "rematch")


func _return_to_menu(event: Event) -> Dictionary:
	if _state != State.RESULTS:
		return _refuse(Refusal.WRONG_STATE, "RETURN_TO_MENU requires RESULTS.", event)
	_reset_selection()
	_attempt_id = 0
	_state = State.MENU
	return _accept(event, "return_to_menu")


func _reset_selection() -> void:
	_profile_id = ""
	_car_id = ""
	_ready_state = ReadyState.UNSET
	_accepted_result.clear()


func _accept(event: Event, decision: String) -> Dictionary:
	return {
		"schema": DECISION_SCHEMA,
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"event": event,
		"event_name": event_name(event),
		"decision": decision,
		"changed": true,
		"state": snapshot(),
	}


func _refuse(code: Refusal, error: String, event: int) -> Dictionary:
	return {
		"schema": DECISION_SCHEMA,
		"ok": false,
		"code": code,
		"code_name": refusal_name(code),
		"error": error,
		"event": event,
		"event_name": event_name(event),
		"decision": "refuse",
		"changed": false,
		"state": snapshot(),
	}


## Deep copy prevents callers from rewriting an accepted result through a
## dictionary returned by this accessor or by a decision/snapshot.
func accepted_result() -> Dictionary:
	return _accepted_result.duplicate(true)


func snapshot() -> Dictionary:
	return {
		"schema": SNAPSHOT_SCHEMA,
		"state": _state,
		"state_name": state_name(_state),
		"ready_state": _ready_state,
		"ready_name": ready_name(_ready_state),
		"profile_persistence": _profile_persistence,
		"profile_persistence_name": profile_persistence_name(_profile_persistence),
		"profile_id": _profile_id,
		"car_id": _car_id,
		"attempt_sequence": _attempt_sequence,
		"attempt_id": _attempt_id,
		"outcome": _outcome,
		"outcome_name": outcome_name(_outcome),
		"accepted_result": accepted_result(),
	}
