class_name SessionLifecycle
extends RefCounted
## Pure, deterministic session lifecycle for one local race session (M3.3 slice).
##
## This component consumes a committed `PlayerRoster`, an optional committed
## `RaceState` and per-slot `OneSlotControls` instances, and produces the M3.3
## session decisions of docs/GAME_DESIGN.md:228-234 and
## docs/TECHNICAL_DESIGN.md:139: global pause, focus loss, disconnect,
## reconnect, explicit device replacement, lobby reassignment, current-attempt
## and per-slot retirement, explicit withdrawal to AI at the next event
## boundary, and host succession. It owns no scene, body, physics server,
## clock, RNG, file or network, and it performs no device enumeration or
## hotplug: the caller reports devices, focus and event boundaries. The same
## input sequence applied to two fresh instances produces identical decisions,
## snapshots and telemetry.
##
## ## Global pause
##
## Pause is one shared latch. `request_pause(slot)` lets any human slot (or
## the host shell, with `NO_SLOT`) open it; focus loss and a disconnect during a
## live attempt also open it. The decision records the opening cause and slot
## so the UI can name the affected slot. While paused, race advancement and
## human input sampling are suppressed. Opening a pause clears held input: every
## occupied slot is reported in `input_cleared_slots` and its controls are
## cleared (`OneSlotControls.clear_lifecycle_state()`) before its next sample.
## Only `request_resume()` closes the latch, and it is gated: it refuses while
## focus is lost (`FOCUS_LOST`) or while a human slot has an unresolved
## disconnect (`DISCONNECT_UNRESOLVED`, naming the slots). Regaining focus or
## resolving a disconnect never resumes by itself.
##
## ## Focus loss
##
## `on_focus_lost()` opens the pause (or keeps an open one) and clears held
## input for every occupied slot. It never retires the attempt: the earlier
## slice retired the live attempt with reason `focus_loss`, which contradicted
## "Focus loss pauses and releases held input" (docs/GAME_DESIGN.md:234).
## `on_focus_gained()` clears the lost-focus flag; the session stays paused
## until an explicit resume.
##
## ## Disconnect, reconnect and replacement
##
## `on_device_disconnected()` marks the device's slot disconnected without
## touching roster ownership, remembers the owner's fingerprint and stored
## preference, and clears that slot's held input. During a live attempt a
## disconnect of a human slot that has not retired opens the global pause with
## cause `disconnect` and names the slot; in the lobby it only marks and names
## the slot, and `start_attempt()` refuses until it is resolved. A disconnect
## stays unresolved until one explicit choice is made: reconnect, replacement,
## per-slot retirement of the current attempt, or a withdrawal to AI that has
## taken effect at an event boundary. Ownership is retained meanwhile.
##
## `on_device_reconnected()` accepts only the recorded controller: a device
## presenting the slot's routing key with a different GUID is a reused index
## and is refused as `FINGERPRINT_MISMATCH`. `replace_device(slot, device)` is
## the explicit alternative: an unowned controller, including one that reused
## the disconnected index, takes the slot through `PlayerRoster.replace_device()`
## and keeps the slot's settings, participant binding and host status. During a
## live attempt replacement is only accepted while paused, so a controller is
## never attached mid-race without the pause menu. Both paths require fresh
## neutral input before the slot drives again: `sample_input()` refuses with
## `NEUTRAL_INPUT_REQUIRED` until one sample has every pedal at rest, the
## analog stick inside the slot's deadzone and no button held. That neutral
## sample is accepted and releases the slot.
##
## `reassign_device()` is the lobby move through `PlayerRoster.reassign()`; it
## is refused during a live attempt. Per-slot lifecycle state moves with the
## device to its new slot.
##
## ## Retirement
##
## `start_attempt()` opens an attempt; `retire_attempt(reason)` retires the
## whole attempt. `advance_race(inputs)` is the only progress application seam
## and forwards to the bound `RaceState.advance_tick()` only when the lifecycle
## allows it; a gated call returns a refusal and leaves the race state
## untouched.
##
## `bind_participant(slot, participant_id)` names the race participant a slot
## drives. `retire_slot(slot, reason)` retires that slot's current attempt and
## returns the bound `participant_id` for the caller to pass to
## `RaceState.withdraw()`; the lifecycle does not withdraw it itself. A retired
## slot refuses input until the next `start_attempt()`, and a retirement
## resolves that slot's disconnect for the rest of the attempt.
##
## ## Withdrawal to AI
##
## `withdraw_to_ai(slot)` records an explicit Local Cup withdrawal. The slot
## keeps its roster identity and is converted to AI-driven only by the next
## `apply_event_boundary()`, which reports the converted slots in sorted order.
## A withdrawal does not retire the current attempt; an in-race withdrawal pairs
## it with `retire_slot()`. An AI-driven slot refuses human input sampling.
##
## ## Host succession
##
## The roster's host slot holds menu authority. When the host slot retires its
## attempt or converts to AI, authority passes to the lowest active human slot:
## occupied, not AI, not disconnected and not retired from the live attempt. If
## no active human remains, the host is unchanged and the decision reports
## `no_active_humans` so the caller can end the event (docs/GAME_DESIGN.md:228).
## A disconnect does not move hosting; ownership is retained until a choice.
##
## ## Per-slot state ownership
##
## Lifecycle per-slot state (participant binding, disconnect, neutral-input
## requirement, retirement, withdrawal and AI mode) is keyed by slot and stamped
## with the roster's `slot_generation()`. Changes made through this component
## carry the state forward; a change made directly on the roster (a lobby
## leave or join) makes the old state stale, and stale state is ignored.
##
## ## Decisions and telemetry
##
## Every decision returns a result dictionary with `schema`, `ok`, `code`,
## `code_name`, `error`, `decision`, `changed`, the current lifecycle state and
## a structured `diagnostic`. `telemetry()`, `snapshot()`, `pause_notice()` and
## `decisions()` expose small records for a future scene integrator. A refusal
## never mutates lifecycle or roster state; it is only appended to the decision
## log and counted.
##
## Scope limits: no real device enumeration or hotplug, no scene/UI wiring, no
## keyboard/gamepad event routing, no clock, no RNG, no persistence, no AI
## command production and no RaceState construction or withdrawal. The
## component does not claim M3.3 acceptance; device enumeration, hotplug,
## scene/UI wiring and physical controller verification remain separate.

const DECISION_SCHEMA := "roadstorm.session_lifecycle.decision.v2"
const TELEMETRY_SCHEMA := "roadstorm.session_lifecycle.telemetry.v2"
const SNAPSHOT_SCHEMA := "roadstorm.session_lifecycle.snapshot.v2"

## Slot argument meaning "no particular slot" (a host-shell pause).
const NO_SLOT := -1

## Retained decision-log length. A live race samples every human seat once per
## fixed tick, and the lobby samples between Local Cup rounds, so an unbounded
## log grew by one record (about 0.9 KB) per seat per tick. Older records are
## dropped; `decision_count()` and telemetry still count every decision.
const MAX_DECISION_LOG := 256

## Pause causes recorded when the shared pause latch opens.
const PAUSE_CAUSE_PLAYER := "player"
const PAUSE_CAUSE_FOCUS_LOSS := "focus_loss"
const PAUSE_CAUSE_DISCONNECT := "disconnect"

## Provisional largest absolute throttle, brake or handbrake value that still
## counts as released when confirming fresh neutral input. Keyboard values are
## exactly 0 or 1; the margin tolerates resting trigger noise.
const NEUTRAL_PEDAL_THRESHOLD := 0.05

## Stable refusal codes returned by every mutating or gating method.
enum Refusal {
	NONE = 0,
	## No roster was supplied; ownership decisions are unavailable.
	NO_ROSTER,
	## No RaceState is bound; progress application is unavailable.
	NO_RACE_STATE,
	## The session is paused (a pause request while paused, or a gated call).
	ALREADY_PAUSED,
	## The session is not paused.
	NOT_PAUSED,
	## No attempt is live.
	NO_LIVE_ATTEMPT,
	## An attempt is already live.
	ATTEMPT_ALREADY_LIVE,
	## The current attempt is retired; start a new attempt first.
	ATTEMPT_RETIRED,
	## Focus is already lost.
	ALREADY_FOCUS_LOST,
	## Resume refused: the window has no focus.
	FOCUS_LOST,
	## A human slot's device is disconnected and no choice has resolved it.
	DISCONNECT_UNRESOLVED,
	## The retirement reason is empty.
	INVALID_REASON,
	## The slot index is outside the roster's slot range.
	INVALID_SLOT,
	## The slot is valid but empty.
	EMPTY_SLOT,
	## The device identity is not in the roster's known-device universe.
	UNKNOWN_DEVICE,
	## The device does not currently own a slot.
	DEVICE_NOT_OWNED,
	## The device presents an owned routing key with a different GUID.
	FINGERPRINT_MISMATCH,
	## The device's slot is not marked disconnected.
	DEVICE_ALREADY_AVAILABLE,
	## The device's slot is already marked disconnected.
	DEVICE_ALREADY_UNAVAILABLE,
	## The slot's device is disconnected.
	SLOT_UNAVAILABLE,
	## The slot is already AI-driven.
	SLOT_NOT_HUMAN,
	## The slot already retired from the current attempt.
	SLOT_RETIRED,
	## The slot must present fresh neutral input before it drives again.
	NEUTRAL_INPUT_REQUIRED,
	## A withdrawal for this slot is already pending the next boundary.
	WITHDRAWAL_ALREADY_PENDING,
	## The slot has no bound race participant.
	NO_PARTICIPANT,
	## The participant id is empty, unknown to the bound RaceState or not human.
	INVALID_PARTICIPANT,
	## The slot or the participant id is already bound to a different partner.
	PARTICIPANT_ALREADY_BOUND,
	## The operation is only available while no attempt is live.
	LOBBY_ONLY,
	## The roster refused a preference write, reassignment or replacement.
	ROSTER_REFUSAL,
	## The supplied per-slot controls object is null.
	INVALID_CONTROLS,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.NO_ROSTER: "no_roster",
	Refusal.NO_RACE_STATE: "no_race_state",
	Refusal.ALREADY_PAUSED: "already_paused",
	Refusal.NOT_PAUSED: "not_paused",
	Refusal.NO_LIVE_ATTEMPT: "no_live_attempt",
	Refusal.ATTEMPT_ALREADY_LIVE: "attempt_already_live",
	Refusal.ATTEMPT_RETIRED: "attempt_retired",
	Refusal.ALREADY_FOCUS_LOST: "already_focus_lost",
	Refusal.FOCUS_LOST: "focus_lost",
	Refusal.DISCONNECT_UNRESOLVED: "disconnect_unresolved",
	Refusal.INVALID_REASON: "invalid_reason",
	Refusal.INVALID_SLOT: "invalid_slot",
	Refusal.EMPTY_SLOT: "empty_slot",
	Refusal.UNKNOWN_DEVICE: "unknown_device",
	Refusal.DEVICE_NOT_OWNED: "device_not_owned",
	Refusal.FINGERPRINT_MISMATCH: "fingerprint_mismatch",
	Refusal.DEVICE_ALREADY_AVAILABLE: "device_already_available",
	Refusal.DEVICE_ALREADY_UNAVAILABLE: "device_already_unavailable",
	Refusal.SLOT_UNAVAILABLE: "slot_unavailable",
	Refusal.SLOT_NOT_HUMAN: "slot_not_human",
	Refusal.SLOT_RETIRED: "slot_retired",
	Refusal.NEUTRAL_INPUT_REQUIRED: "neutral_input_required",
	Refusal.WITHDRAWAL_ALREADY_PENDING: "withdrawal_already_pending",
	Refusal.NO_PARTICIPANT: "no_participant",
	Refusal.INVALID_PARTICIPANT: "invalid_participant",
	Refusal.PARTICIPANT_ALREADY_BOUND: "participant_already_bound",
	Refusal.LOBBY_ONLY: "lobby_only",
	Refusal.ROSTER_REFUSAL: "roster_refusal",
	Refusal.INVALID_CONTROLS: "invalid_controls",
}


## Lifecycle state for one roster slot, valid while the roster's slot
## generation equals `generation`.
class SlotRecord extends RefCounted:
	var generation := -1
	var participant_id := ""
	var disconnected := false
	var disconnected_fingerprint: Dictionary = {}
	var stored_preference: PlayerRoster.ControlPreference = null
	var neutral_required := false
	var retired := false
	var retirement_reason := ""
	var withdrawal_pending := false
	var ai := false

	func to_dictionary() -> Dictionary:
		return {
			"participant_id": participant_id,
			"disconnected": disconnected,
			"disconnected_fingerprint": disconnected_fingerprint.duplicate(),
			"stored_preference": (
				stored_preference.to_dictionary() if stored_preference != null else {}
			),
			"neutral_required": neutral_required,
			"retired": retired,
			"retirement_reason": retirement_reason,
			"withdrawal_pending": withdrawal_pending,
			"ai": ai,
		}


var _roster: PlayerRoster = null
var _race_state: RaceState = null
var _paused := false
var _pause_cause := ""
var _pause_slot := NO_SLOT
var _focus_lost := false
var _attempt_live := false
var _attempt_retired := false
var _retirement_reason := ""
var _attempt_sequence := 0
# slot index -> SlotRecord. Records whose generation no longer matches the
# roster slot are stale and ignored.
var _slot_records: Dictionary = {}
# slot index -> true when that slot's controls must be cleared before its next
# accepted sample. Not generation-stamped: a spurious clear is harmless.
var _input_clear_pending: Dictionary = {}
var _event_boundaries := 0
var _decision_sequence := 0
var _decisions: Array[Dictionary] = []
var _telemetry := {
	"pause_requests": 0,
	"resume_requests": 0,
	"focus_losses": 0,
	"focus_gains": 0,
	"attempts_started": 0,
	"attempts_retired": 0,
	"slot_retirements": 0,
	"participants_bound": 0,
	"disconnects": 0,
	"reconnects": 0,
	"replacements": 0,
	"reassignments": 0,
	"neutral_confirmations": 0,
	"withdrawals_requested": 0,
	"withdrawals_converted": 0,
	"host_transfers": 0,
	"event_boundaries": 0,
	"refusals": 0,
}


func _init(p_roster: PlayerRoster = null, p_race_state: RaceState = null) -> void:
	_roster = p_roster
	_race_state = p_race_state


## Stable readable name for a refusal code.
static func refusal_name(p_refusal: int) -> String:
	return String(REFUSAL_NAMES.get(p_refusal, "unknown"))


# --- Bindings and read access ----------------------------------------------


func roster() -> PlayerRoster:
	return _roster


func race_state() -> RaceState:
	return _race_state


## Bind or replace the RaceState that `advance_race()` applies progress to and
## that `bind_participant()` validates against.
func bind_race_state(p_race_state: RaceState) -> void:
	_race_state = p_race_state


func is_paused() -> bool:
	return _paused


## The cause that opened the current pause, or "" when not paused.
func pause_cause() -> String:
	return _pause_cause


func is_focus_lost() -> bool:
	return _focus_lost


func is_attempt_live() -> bool:
	return _attempt_live


func is_attempt_retired() -> bool:
	return _attempt_retired


func retirement_reason() -> String:
	return _retirement_reason


func attempt_sequence() -> int:
	return _attempt_sequence


func event_boundary_count() -> int:
	return _event_boundaries


## The roster's host slot, or `PlayerRoster.NO_HOST` without a roster.
func host_slot() -> int:
	return _roster.host_slot() if _roster != null else PlayerRoster.NO_HOST


## True when the slot is occupied and AI-driven.
func is_slot_ai(p_slot_index: int) -> bool:
	var record := _record(p_slot_index)
	return record != null and record.ai


## `"human"`, `"ai"` or `"empty"` for one roster slot.
func slot_mode(p_slot_index: int) -> String:
	if _roster == null or _roster.device_at(p_slot_index) == null:
		return "empty"
	return "ai" if is_slot_ai(p_slot_index) else "human"


## True when the slot's device is marked disconnected.
func is_slot_unavailable(p_slot_index: int) -> bool:
	var record := _record(p_slot_index)
	return record != null and record.disconnected


## True when the slot retired from the live attempt.
func is_slot_retired(p_slot_index: int) -> bool:
	var record := _record(p_slot_index)
	return _attempt_live and record != null and record.retired


## True when the slot must present fresh neutral input before it drives again.
func is_neutral_required(p_slot_index: int) -> bool:
	var record := _record(p_slot_index)
	return record != null and record.neutral_required


## The participant id bound to the slot, or "".
func participant_for_slot(p_slot_index: int) -> String:
	var record := _record(p_slot_index)
	return record.participant_id if record != null else ""


## Disconnected human slots that block resume and the next attempt, sorted.
func unresolved_disconnect_slots() -> Array[int]:
	var slots: Array[int] = []
	if _roster == null:
		return slots
	for index in range(_roster.slot_count()):
		var record := _record(index)
		if record == null or not record.disconnected or record.ai:
			continue
		if _attempt_live and record.retired:
			continue
		slots.append(index)
	return slots


## Slots that can act as humans right now, sorted: occupied, not AI, not
## disconnected and not retired from the live attempt.
func active_human_slots() -> Array[int]:
	var slots: Array[int] = []
	if _roster == null:
		return slots
	for index in range(_roster.slot_count()):
		if _roster.device_at(index) == null:
			continue
		var record := _record(index)
		if record != null and (record.ai or record.disconnected):
			continue
		if record != null and _attempt_live and record.retired:
			continue
		slots.append(index)
	return slots


## The current pause notice: whether the session is paused, the opening cause
## and slot, the slots to name, and what still blocks resume.
func pause_notice() -> Dictionary:
	var blockers: Array[String] = []
	if _focus_lost:
		blockers.append(PAUSE_CAUSE_FOCUS_LOSS)
	var disconnected := unresolved_disconnect_slots()
	if not disconnected.is_empty():
		blockers.append(PAUSE_CAUSE_DISCONNECT)
	return {
		"paused": _paused,
		"cause": _pause_cause,
		"cause_slot": _pause_slot,
		"disconnected_slots": disconnected,
		"focus_lost": _focus_lost,
		"resume_blockers": blockers,
		"can_resume": _paused and blockers.is_empty(),
	}


# --- Global pause ----------------------------------------------------------


## Open the shared pause. `p_slot_index` names the human slot that asked, or
## `NO_SLOT` for the host shell. Refuses when already paused, and refuses an
## invalid, empty or AI-driven requesting slot. Clears held input for every
## occupied slot.
func request_pause(p_slot_index: int = NO_SLOT) -> Dictionary:
	if _paused:
		return _refuse(
			Refusal.ALREADY_PAUSED,
			"the session is already paused",
			{"decision": "pause", "slot": p_slot_index}
		)
	if p_slot_index != NO_SLOT:
		var slot_refusal := _human_slot_refusal(p_slot_index, "pause")
		if not slot_refusal.is_empty():
			return slot_refusal
	var cleared := _open_pause(PAUSE_CAUSE_PLAYER, p_slot_index)
	_telemetry["pause_requests"] += 1
	return _ok(
		"pause",
		{"changed": true, "slot": p_slot_index, "input_cleared_slots": cleared}
	)


## Close the shared pause. Refuses when not paused, while focus is lost, and
## while any human slot has an unresolved disconnect. A refusal changes nothing.
func request_resume() -> Dictionary:
	if not _paused:
		return _refuse(
			Refusal.NOT_PAUSED,
			"the session is not paused",
			{"decision": "resume"}
		)
	if _focus_lost:
		return _refuse(
			Refusal.FOCUS_LOST,
			"focus is lost; resume after the window regains focus",
			{"decision": "resume", "diagnostic": pause_notice()}
		)
	var unresolved := unresolved_disconnect_slots()
	if not unresolved.is_empty():
		return _refuse(
			Refusal.DISCONNECT_UNRESOLVED,
			"slot(s) %s are disconnected; reconnect, replace or retire first" % str(unresolved),
			{
				"decision": "resume",
				"disconnected_slots": unresolved,
				"diagnostic": pause_notice(),
			}
		)
	_paused = false
	_pause_cause = ""
	_pause_slot = NO_SLOT
	_telemetry["resume_requests"] += 1
	return _ok("resume", {"changed": true})


# --- Focus loss ------------------------------------------------------------


## Report that the window lost focus. Opens the shared pause unless one is
## already open and clears held input for every occupied slot. Never retires
## the attempt. Refuses when focus is already lost.
func on_focus_lost() -> Dictionary:
	if _focus_lost:
		return _refuse(
			Refusal.ALREADY_FOCUS_LOST,
			"focus is already lost",
			{"decision": "focus_lost"}
		)
	_focus_lost = true
	var paused_now := not _paused
	var cleared: Array[int] = []
	if paused_now:
		cleared = _open_pause(PAUSE_CAUSE_FOCUS_LOSS, NO_SLOT)
	else:
		cleared = _clear_all_input()
	_telemetry["focus_losses"] += 1
	return _ok(
		"focus_lost",
		{"changed": true, "paused_now": paused_now, "input_cleared_slots": cleared}
	)


## Report that the window regained focus. Clears the lost-focus flag only; the
## session stays paused until `request_resume()`. A focus-gained event with no
## focus loss pending is a successful no-op.
func on_focus_gained() -> Dictionary:
	if not _focus_lost:
		return _ok("focus_gained", {"changed": false})
	_focus_lost = false
	_telemetry["focus_gains"] += 1
	return _ok("focus_gained", {"changed": true})


# --- Attempts and retirement -----------------------------------------------


## Open a new current attempt and clear every slot's retirement. Refuses while
## an attempt is live or while a human slot has an unresolved disconnect.
func start_attempt() -> Dictionary:
	if _attempt_live:
		return _refuse(
			Refusal.ATTEMPT_ALREADY_LIVE,
			"an attempt is already live",
			{"decision": "start_attempt"}
		)
	var unresolved := unresolved_disconnect_slots()
	if not unresolved.is_empty():
		return _refuse(
			Refusal.DISCONNECT_UNRESOLVED,
			"slot(s) %s are disconnected; resolve them before the attempt" % str(unresolved),
			{"decision": "start_attempt", "disconnected_slots": unresolved}
		)
	for index in _current_record_slots():
		var record: SlotRecord = _slot_records[index]
		record.retired = false
		record.retirement_reason = ""
	_attempt_live = true
	_attempt_retired = false
	_retirement_reason = ""
	_attempt_sequence += 1
	_telemetry["attempts_started"] += 1
	return _ok("start_attempt", {"changed": true})


## Retire the whole live attempt with a non-empty deterministic reason. Refuses
## when no attempt is live or the reason is empty. A refusal changes nothing.
func retire_attempt(p_reason: String) -> Dictionary:
	if not _attempt_live:
		return _refuse(
			Refusal.NO_LIVE_ATTEMPT,
			"no live attempt to retire",
			{"decision": "retire_attempt"}
		)
	var reason := String(p_reason).strip_edges()
	if reason.is_empty():
		return _refuse(
			Refusal.INVALID_REASON,
			"a retirement reason is required",
			{"decision": "retire_attempt"}
		)
	_attempt_live = false
	_attempt_retired = true
	_retirement_reason = reason
	_telemetry["attempts_retired"] += 1
	return _ok("retire_attempt", {"changed": true, "retirement_reason": reason})


func complete_attempt() -> Dictionary:
	if not _attempt_live:
		return _refuse(Refusal.NO_LIVE_ATTEMPT, "no live attempt to complete")
	if _race_state == null or not _race_state.is_finished:
		return _refuse(Refusal.INVALID_REASON, "the race has not finished")
	_attempt_live = false
	return _ok("complete_attempt", {"changed": true})


## Name the race participant that human slot `p_slot_index` drives. With a
## RaceState bound, the participant must exist there and be human. Binding the
## same pair again is a successful no-op. Refuses an empty id, a slot already
## bound to another participant and a participant bound to another slot.
func bind_participant(p_slot_index: int, p_participant_id: String) -> Dictionary:
	var slot_refusal := _occupied_slot_refusal(p_slot_index, "bind_participant")
	if not slot_refusal.is_empty():
		return slot_refusal
	var extra := {"decision": "bind_participant", "slot": p_slot_index, "participant_id": p_participant_id}
	if p_participant_id.strip_edges().is_empty():
		return _refuse(Refusal.INVALID_PARTICIPANT, "a participant id is required", extra)
	if _race_state != null:
		var participant: RaceState.RaceParticipant = _race_state.participant(p_participant_id)
		if participant == null:
			return _refuse(
				Refusal.INVALID_PARTICIPANT,
				"the bound RaceState has no participant %s" % p_participant_id,
				extra
			)
		if not participant.is_human:
			return _refuse(
				Refusal.INVALID_PARTICIPANT,
				"participant %s is not human" % p_participant_id,
				extra
			)
	for index in _current_record_slots():
		if index != p_slot_index and (_slot_records[index] as SlotRecord).participant_id == p_participant_id:
			return _refuse(
				Refusal.PARTICIPANT_ALREADY_BOUND,
				"participant %s is already bound to slot %d" % [p_participant_id, index],
				extra
			)
	var current := participant_for_slot(p_slot_index)
	if current == p_participant_id:
		return _ok("bind_participant", {"changed": false, "slot": p_slot_index, "participant_id": p_participant_id})
	if not current.is_empty():
		return _refuse(
			Refusal.PARTICIPANT_ALREADY_BOUND,
			"slot %d is already bound to participant %s" % [p_slot_index, current],
			extra
		)
	_record_for_write(p_slot_index).participant_id = p_participant_id
	_telemetry["participants_bound"] += 1
	return _ok("bind_participant", {"changed": true, "slot": p_slot_index, "participant_id": p_participant_id})


## Retire one human slot from the live attempt and return its bound
## `participant_id` for `RaceState.withdraw()`. A retired slot refuses input
## until the next attempt and no longer blocks resume if disconnected. Hosting
## passes to the lowest active human when the host retires. Refuses without a
## live attempt, for an invalid, empty, AI-driven, already retired or unbound
## slot, and for an empty reason.
func retire_slot(p_slot_index: int, p_reason: String) -> Dictionary:
	if not _attempt_live:
		return _refuse(
			Refusal.NO_LIVE_ATTEMPT,
			"no live attempt to retire from",
			{"decision": "retire_slot", "slot": p_slot_index}
		)
	var slot_refusal := _human_slot_refusal(p_slot_index, "retire_slot")
	if not slot_refusal.is_empty():
		return slot_refusal
	var record := _record(p_slot_index)
	if record != null and record.retired:
		return _refuse(
			Refusal.SLOT_RETIRED,
			"slot %d already retired from this attempt" % p_slot_index,
			{"decision": "retire_slot", "slot": p_slot_index}
		)
	if record == null or record.participant_id.is_empty():
		return _refuse(
			Refusal.NO_PARTICIPANT,
			"slot %d has no bound participant" % p_slot_index,
			{"decision": "retire_slot", "slot": p_slot_index}
		)
	var reason := String(p_reason).strip_edges()
	if reason.is_empty():
		return _refuse(
			Refusal.INVALID_REASON,
			"a retirement reason is required",
			{"decision": "retire_slot", "slot": p_slot_index}
		)
	record.retired = true
	record.retirement_reason = reason
	_telemetry["slot_retirements"] += 1
	var result := {
		"changed": true,
		"slot": p_slot_index,
		"device": _device_id_at(p_slot_index),
		"participant_id": record.participant_id,
		"retirement_reason": reason,
		"resolved_disconnect": record.disconnected,
	}
	var lost: Array[int] = [p_slot_index]
	result.merge(_succeed_host_after_loss(lost))
	return _ok("retire_slot", result)


# --- Progress application and input sampling gates -------------------------


## Why race advancement is or is not allowed right now.
func race_advancement_decision() -> Dictionary:
	if _paused:
		return _gate(false, "paused")
	if not _attempt_live:
		return _gate(false, "attempt_retired" if _attempt_retired else "no_live_attempt")
	return _gate(true, "allowed")


## True when `advance_race()` would forward to the bound RaceState.
func can_advance_race() -> bool:
	return bool(race_advancement_decision()["allowed"])


## Apply one race tick through the bound RaceState. Refuses without calling the
## race state when paused, when no attempt is live or when the attempt is
## retired. Also refuses when no RaceState is bound.
func advance_race(p_inputs: Dictionary = {}) -> Dictionary:
	var gate := race_advancement_decision()
	if not bool(gate["allowed"]):
		return _refuse(
			_gate_refusal_for_reason(String(gate["reason"])),
			"race advancement is suppressed: %s" % String(gate["reason"]),
			{"decision": "advance_race", "diagnostic": gate}
		)
	if _race_state == null:
		return _refuse(
			Refusal.NO_RACE_STATE,
			"no RaceState is bound",
			{"decision": "advance_race", "diagnostic": gate}
		)
	var race_result: Dictionary = _race_state.advance_tick(p_inputs)
	return _ok("advance_race", {"changed": true, "race_result": race_result})


## Why human input sampling for one slot is or is not allowed right now. A
## `neutral_required` gate is passed by a neutral `sample_input()` call.
func input_decision(p_slot_index: int) -> Dictionary:
	if _paused:
		return _gate(false, "paused")
	if _roster == null:
		return _gate(false, "no_roster")
	if not _roster.is_slot_index_valid(p_slot_index):
		return _gate(false, "invalid_slot")
	if _roster.device_at(p_slot_index) == null:
		return _gate(false, "empty_slot")
	var record := _record(p_slot_index)
	if record != null:
		if record.disconnected:
			return _gate(false, "slot_unavailable")
		if record.ai:
			return _gate(false, "slot_ai")
		if _attempt_live and record.retired:
			return _gate(false, "slot_retired")
		if record.neutral_required:
			return _gate(false, "neutral_required")
	return _gate(true, "allowed")


## True when the slot's human input would drive its car right now.
func can_sample_input(p_slot_index: int) -> bool:
	return bool(input_decision(p_slot_index)["allowed"])


## Sample one slot's human input through its `OneSlotControls`. A suppressed
## call refuses without touching the controls. A slot that needs fresh neutral
## input refuses non-neutral raw values with `NEUTRAL_INPUT_REQUIRED`, again
## without touching the controls; a neutral sample is accepted and releases the
## requirement. A pending input clear is applied to the controls before the
## sample. An accepted call returns the fresh command, which is null only when
## the controls reject the raw values (pending clear and neutral requirement
## then stay in force).
func sample_input(
	p_slot_index: int,
	p_controls: OneSlotControls,
	p_steer: float,
	p_throttle: float,
	p_brake: float,
	p_handbrake: float,
	p_reset_pressed: bool,
	p_dt: float,
	p_steer_left: bool = false,
	p_steer_right: bool = false
) -> Dictionary:
	var gate := input_decision(p_slot_index)
	var neutral_gate := String(gate["reason"]) == "neutral_required"
	if not bool(gate["allowed"]) and not neutral_gate:
		return _refuse(
			_gate_refusal_for_reason(String(gate["reason"])),
			"input sampling is suppressed: %s" % String(gate["reason"]),
			{"decision": "sample_input", "slot": p_slot_index, "diagnostic": gate}
		)
	if p_controls == null:
		return _refuse(
			Refusal.INVALID_CONTROLS,
			"the slot's OneSlotControls is null",
			{"decision": "sample_input", "slot": p_slot_index, "diagnostic": gate}
		)
	if neutral_gate and not _is_neutral(
		p_controls, p_steer, p_throttle, p_brake, p_handbrake,
		p_reset_pressed, p_steer_left, p_steer_right
	):
		return _refuse(
			Refusal.NEUTRAL_INPUT_REQUIRED,
			"slot %d must release every control before it drives again" % p_slot_index,
			{"decision": "sample_input", "slot": p_slot_index, "diagnostic": gate}
		)
	var clear_pending := _input_clear_pending.has(p_slot_index)
	if clear_pending:
		p_controls.clear_lifecycle_state()
	var command: DriverCommand = p_controls.sample(
		p_steer,
		p_throttle,
		p_brake,
		p_handbrake,
		p_reset_pressed,
		p_dt,
		p_steer_left,
		p_steer_right
	)
	var confirmed := false
	if command != null:
		_input_clear_pending.erase(p_slot_index)
		if neutral_gate:
			_record(p_slot_index).neutral_required = false
			_telemetry["neutral_confirmations"] += 1
			confirmed = true
	return _ok(
		"sample_input",
		{
			"changed": true,
			"slot": p_slot_index,
			"command": command,
			"input_cleared": clear_pending,
			"neutral_confirmed": confirmed,
		}
	)


# --- Disconnect, reconnect, replacement and reassignment -------------------


## Mark a connected device's slot disconnected without destroying roster
## ownership, remembering the owner's fingerprint and stored preference. During
## a live attempt a blocking disconnect opens the shared pause and names the
## slot. Refuses an unknown or unowned device, a reused index presented with a
## different GUID, and a slot that is already disconnected.
func on_device_disconnected(p_device: PlayerRoster.Device) -> Dictionary:
	var owned := _owned_device_refusal(p_device, "disconnect")
	if not owned.is_empty():
		return owned
	var slot := _roster.slot_index_for_device(p_device)
	if is_slot_unavailable(slot):
		return _refuse(
			Refusal.DEVICE_ALREADY_UNAVAILABLE,
			"the device's slot is already disconnected",
			{"decision": "disconnect", "slot": slot, "device": p_device.id()}
		)
	var owner := _roster.device_at(slot)
	var record := _record_for_write(slot)
	record.disconnected = true
	record.disconnected_fingerprint = owner.fingerprint()
	record.stored_preference = _roster.preference_for(owner)
	_input_clear_pending[slot] = true
	var blocking := unresolved_disconnect_slots().has(slot)
	var paused_now := _attempt_live and blocking and not _paused
	var cleared: Array[int] = [slot]
	if paused_now:
		cleared = _open_pause(PAUSE_CAUSE_DISCONNECT, slot)
	_telemetry["disconnects"] += 1
	return _ok(
		"disconnect",
		{
			"changed": true,
			"slot": slot,
			"device": owner.id(),
			"fingerprint": owner.fingerprint(),
			"available": false,
			"blocking": blocking,
			"paused_now": paused_now,
			"disconnected_slots": unresolved_disconnect_slots(),
			"input_cleared_slots": cleared,
		}
	)


## Restore a disconnected slot when its recorded controller returns: the
## remembered preference is re-applied and the slot then needs fresh neutral
## input. The session stays paused until an explicit resume. Refuses an unknown
## or unowned device, a reused index presented with a different GUID (use
## `replace_device()` for that controller), and a slot that is not
## disconnected.
func on_device_reconnected(p_device: PlayerRoster.Device) -> Dictionary:
	var owned := _owned_device_refusal(p_device, "reconnect")
	if not owned.is_empty():
		return owned
	var slot := _roster.slot_index_for_device(p_device)
	if not is_slot_unavailable(slot):
		return _refuse(
			Refusal.DEVICE_ALREADY_AVAILABLE,
			"the device's slot is not disconnected",
			{"decision": "reconnect", "slot": slot, "device": p_device.id()}
		)
	var record := _record(slot)
	var restored := false
	if record.stored_preference != null:
		var roster_refusal: int = _roster.set_preference(
			_roster.device_at(slot), record.stored_preference
		)
		if roster_refusal != PlayerRoster.Refusal.NONE:
			return _roster_refusal(
				roster_refusal,
				"the roster refused to restore the stored preference",
				{"decision": "reconnect", "slot": slot, "device": p_device.id()}
			)
		restored = true
	record.disconnected = false
	record.disconnected_fingerprint = {}
	record.stored_preference = null
	record.neutral_required = true
	_input_clear_pending[slot] = true
	_telemetry["reconnects"] += 1
	var result := {
		"changed": true,
		"slot": slot,
		"device": p_device.id(),
		"available": true,
		"preference_restored": restored,
		"neutral_required": true,
		"disconnected_slots": unresolved_disconnect_slots(),
	}
	result.merge(_succeed_inactive_host())
	return _ok("reconnect", result)


## Explicitly put unowned controller `p_device` into human slot `p_slot_index`
## through `PlayerRoster.replace_device()`. The slot keeps its settings,
## participant binding and host status, a disconnect on it is resolved, and it
## then needs fresh neutral input. During a live attempt the session must be
## paused. A refused roster replacement leaves every state unchanged.
func replace_device(
	p_slot_index: int,
	p_device: PlayerRoster.Device
) -> Dictionary:
	var slot_refusal := _human_slot_refusal(p_slot_index, "replace_device")
	if not slot_refusal.is_empty():
		return slot_refusal
	if p_device == null or not p_device.is_valid():
		return _refuse(
			Refusal.UNKNOWN_DEVICE,
			"the replacement device is not a known device",
			{"decision": "replace_device", "slot": p_slot_index}
		)
	if _attempt_live and not _paused:
		return _refuse(
			Refusal.NOT_PAUSED,
			"replace a device during a live attempt from the pause menu",
			{"decision": "replace_device", "slot": p_slot_index, "device": p_device.id()}
		)
	var previous := _roster.device_at(p_slot_index)
	var record := _record(p_slot_index)
	var roster_refusal: int = _roster.replace_device(p_slot_index, p_device)
	if roster_refusal != PlayerRoster.Refusal.NONE:
		return _roster_refusal(
			roster_refusal,
			"the roster refused the replacement",
			{
				"decision": "replace_device",
				"slot": p_slot_index,
				"device": p_device.id(),
				"previous_device": previous.id(),
			}
		)
	var resolved := record != null and record.disconnected
	if record == null:
		record = SlotRecord.new()
		_slot_records[p_slot_index] = record
	record.generation = _roster.slot_generation(p_slot_index)
	record.disconnected = false
	record.disconnected_fingerprint = {}
	record.stored_preference = null
	record.neutral_required = true
	_input_clear_pending[p_slot_index] = true
	_telemetry["replacements"] += 1
	var result := {
		"changed": true,
		"slot": p_slot_index,
		"device": p_device.id(),
		"fingerprint": p_device.fingerprint(),
		"previous_device": previous.id(),
		"previous_fingerprint": previous.fingerprint(),
		"resolved_disconnect": resolved,
		"neutral_required": true,
		"disconnected_slots": unresolved_disconnect_slots(),
	}
	result.merge(_succeed_inactive_host())
	return _ok("replace_device", result)


## Lobby move of an owned device to another slot through
## `PlayerRoster.reassign()`. Refused during a live attempt. Per-slot lifecycle
## state follows the device and the destination's held input is cleared. A
## refused roster move leaves every state unchanged. Moving to the current slot
## is a successful no-op.
func reassign_device(
	p_device: PlayerRoster.Device,
	p_target_slot: int
) -> Dictionary:
	var owned := _owned_device_refusal(p_device, "reassign")
	if not owned.is_empty():
		return owned
	var from_slot := _roster.slot_index_for_device(p_device)
	var extra := {
		"decision": "reassign",
		"device": p_device.id(),
		"from_slot": from_slot,
		"to_slot": p_target_slot,
	}
	if _attempt_live:
		return _refuse(
			Refusal.LOBBY_ONLY,
			"devices move between slots only in the lobby",
			extra
		)
	if not _roster.is_slot_index_valid(p_target_slot):
		return _refuse(Refusal.INVALID_SLOT, "the reassignment target slot is invalid", extra)
	if p_target_slot == from_slot:
		return _ok("reassign", {"changed": false, "device": p_device.id(), "from_slot": from_slot, "to_slot": p_target_slot})
	var record := _record(from_slot)
	var roster_refusal: int = _roster.reassign(p_device, p_target_slot)
	if roster_refusal != PlayerRoster.Refusal.NONE:
		return _roster_refusal(roster_refusal, "the roster refused the reassignment", extra)
	_slot_records.erase(from_slot)
	_slot_records.erase(p_target_slot)
	if record != null:
		record.generation = _roster.slot_generation(p_target_slot)
		_slot_records[p_target_slot] = record
	_input_clear_pending.erase(from_slot)
	_input_clear_pending[p_target_slot] = true
	_telemetry["reassignments"] += 1
	return _ok(
		"reassign",
		{
			"changed": true,
			"device": p_device.id(),
			"from_slot": from_slot,
			"to_slot": p_target_slot,
			"host_slot": host_slot(),
		}
	)


# --- Withdrawal to AI ------------------------------------------------------


## Record an explicit Local Cup withdrawal by a human slot. The slot keeps its
## roster identity and converts to AI-driven only at the next
## `apply_event_boundary()`. Refuses an invalid or empty slot, an AI-driven
## slot and a slot that already has a pending withdrawal.
func withdraw_to_ai(p_slot_index: int) -> Dictionary:
	var slot_refusal := _human_slot_refusal(p_slot_index, "withdraw_to_ai")
	if not slot_refusal.is_empty():
		return slot_refusal
	var record := _record(p_slot_index)
	if record != null and record.withdrawal_pending:
		return _refuse(
			Refusal.WITHDRAWAL_ALREADY_PENDING,
			"the slot already has a withdrawal pending the next boundary",
			{"decision": "withdraw_to_ai", "slot": p_slot_index, "device": _device_id_at(p_slot_index)}
		)
	record = _record_for_write(p_slot_index)
	record.withdrawal_pending = true
	_telemetry["withdrawals_requested"] += 1
	return _ok(
		"withdraw_to_ai",
		{
			"changed": true,
			"slot": p_slot_index,
			"device": _device_id_at(p_slot_index),
			"participant_id": record.participant_id,
			"converted": false,
			"pending": true,
		}
	)


## Convert every pending withdrawal to AI-driven and report the converted
## slots in sorted order. When the host converts, hosting passes to the lowest
## active human. Idempotent: a boundary with no pending withdrawals converts
## nothing and still counts as a boundary.
func apply_event_boundary() -> Dictionary:
	_event_boundaries += 1
	_telemetry["event_boundaries"] = _event_boundaries
	var converted: Array[int] = []
	for index in _current_record_slots():
		var record: SlotRecord = _slot_records[index]
		if not record.withdrawal_pending:
			continue
		record.withdrawal_pending = false
		record.ai = true
		record.neutral_required = false
		converted.append(index)
		_telemetry["withdrawals_converted"] += 1
	var result := {
		"changed": not converted.is_empty(),
		"converted_slots": converted,
		"event_boundary": _event_boundaries,
	}
	result.merge(_succeed_host_after_loss(converted))
	return _ok("event_boundary", result)


# --- Telemetry and serialization -------------------------------------------


## A small deterministic telemetry record for a future scene integrator.
func telemetry() -> Dictionary:
	var record := {"schema": TELEMETRY_SCHEMA}
	for key in _telemetry:
		record[key] = int(_telemetry[key])
	record["decisions"] = _decision_sequence
	record["paused"] = _paused
	record["pause_cause"] = _pause_cause
	record["focus_lost"] = _focus_lost
	record["attempt_live"] = _attempt_live
	record["attempt_retired"] = _attempt_retired
	record["retirement_reason"] = _retirement_reason
	record["attempt"] = _attempt_sequence
	return record


## A deterministic snapshot of lifecycle state, including telemetry. Only
## current (non-stale) slot records appear.
func snapshot() -> Dictionary:
	var records := {}
	for index in _current_record_slots():
		records[str(index)] = (_slot_records[index] as SlotRecord).to_dictionary()
	var clear_pending: Array = _input_clear_pending.keys()
	clear_pending.sort()
	return {
		"schema": SNAPSHOT_SCHEMA,
		"paused": _paused,
		"pause_cause": _pause_cause,
		"pause_slot": _pause_slot,
		"focus_lost": _focus_lost,
		"attempt_live": _attempt_live,
		"attempt_retired": _attempt_retired,
		"retirement_reason": _retirement_reason,
		"attempt": _attempt_sequence,
		"slot_records": records,
		"unresolved_disconnect_slots": unresolved_disconnect_slots(),
		"active_human_slots": active_human_slots(),
		"input_clear_pending": clear_pending,
		"host_slot": host_slot(),
		"event_boundaries": _event_boundaries,
		"telemetry": telemetry(),
	}


## The most recent `MAX_DECISION_LOG` decisions, oldest first. Each entry is a
## small record with the decision sequence, name, outcome, code and affected
## slot/device; a gap in `sequence` marks dropped older records.
func decisions() -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	for record in _decisions:
		copy.append(record.duplicate())
	return copy


## Every decision recorded since construction, including dropped ones.
func decision_count() -> int:
	return _decision_sequence


# --- Internals --------------------------------------------------------------


## The current record for a slot, or null when absent or stale.
func _record(p_slot_index: int) -> SlotRecord:
	if _roster == null or not _slot_records.has(p_slot_index):
		return null
	var record: SlotRecord = _slot_records[p_slot_index]
	if record.generation != _roster.slot_generation(p_slot_index):
		return null
	return record


## The current record for a slot, replacing an absent or stale one with a fresh
## record. Call only after every refusal check has passed.
func _record_for_write(p_slot_index: int) -> SlotRecord:
	var record := _record(p_slot_index)
	if record != null:
		return record
	record = SlotRecord.new()
	record.generation = _roster.slot_generation(p_slot_index)
	_slot_records[p_slot_index] = record
	return record


## Sorted slot indices with a current record.
func _current_record_slots() -> Array[int]:
	var slots: Array[int] = []
	var keys: Array = _slot_records.keys()
	keys.sort()
	for key in keys:
		if _record(int(key)) != null:
			slots.append(int(key))
	return slots


func _open_pause(p_cause: String, p_slot_index: int) -> Array[int]:
	_paused = true
	_pause_cause = p_cause
	_pause_slot = p_slot_index
	return _clear_all_input()


## Mark every occupied slot's held input for clearing; returns the slots.
func _clear_all_input() -> Array[int]:
	var cleared: Array[int] = []
	if _roster == null:
		return cleared
	for index in range(_roster.slot_count()):
		if _roster.device_at(index) != null:
			_input_clear_pending[index] = true
			cleared.append(index)
	return cleared


## After availability changes, a host that already retired or converted to
## AI must yield to a surviving active human. A merely disconnected host
## retains authority; with no successor the existing host stays.
func _succeed_inactive_host() -> Dictionary:
	var previous := host_slot()
	if is_slot_retired(previous) or is_slot_ai(previous):
		return _succeed_host_after_loss([previous])
	return _succeed_host_after_loss([])


## After `p_lost_slots` stopped being active humans, pass hosting to the lowest
## active human if the host was among them. Returns the host fields merged into
## the decision.
func _succeed_host_after_loss(p_lost_slots: Array[int]) -> Dictionary:
	var previous := host_slot()
	var active := active_human_slots()
	var result := {
		"host_slot": previous,
		"previous_host_slot": previous,
		"host_changed": false,
		"active_human_slots": active,
		"no_active_humans": active.is_empty(),
	}
	if not p_lost_slots.has(previous) or active.is_empty():
		return result
	var transfer: int = _roster.transfer_host(active[0])
	assert(transfer == PlayerRoster.Refusal.NONE, "an active human slot is occupied")
	_telemetry["host_transfers"] += 1
	result["host_slot"] = active[0]
	result["host_changed"] = true
	return result


## Refusal for a slot that must be occupied, or {} when it is.
func _occupied_slot_refusal(p_slot_index: int, p_decision: String) -> Dictionary:
	if _roster == null:
		return _refuse(Refusal.NO_ROSTER, "no roster is bound", {"decision": p_decision, "slot": p_slot_index})
	if not _roster.is_slot_index_valid(p_slot_index):
		return _refuse(
			Refusal.INVALID_SLOT,
			"slot %d is invalid" % p_slot_index,
			{"decision": p_decision, "slot": p_slot_index}
		)
	if _roster.device_at(p_slot_index) == null:
		return _refuse(
			Refusal.EMPTY_SLOT,
			"slot %d is empty" % p_slot_index,
			{"decision": p_decision, "slot": p_slot_index}
		)
	return {}


## Refusal for a slot that must be occupied and human-driven, or {}.
func _human_slot_refusal(p_slot_index: int, p_decision: String) -> Dictionary:
	var occupied := _occupied_slot_refusal(p_slot_index, p_decision)
	if not occupied.is_empty():
		return occupied
	if is_slot_ai(p_slot_index):
		return _refuse(
			Refusal.SLOT_NOT_HUMAN,
			"slot %d is AI-driven" % p_slot_index,
			{"decision": p_decision, "slot": p_slot_index, "device": _device_id_at(p_slot_index)}
		)
	return {}


## Refusal for a device that must own a slot with a matching GUID, or {}.
func _owned_device_refusal(p_device: PlayerRoster.Device, p_decision: String) -> Dictionary:
	if _roster == null:
		return _refuse(Refusal.NO_ROSTER, "no roster is bound", {"decision": p_decision})
	if p_device == null or not p_device.is_valid():
		return _refuse(
			Refusal.UNKNOWN_DEVICE,
			"the device is not a known device",
			{"decision": p_decision}
		)
	var slot := _roster.slot_index_for_device(p_device)
	if slot == -1:
		return _refuse(
			Refusal.DEVICE_NOT_OWNED,
			"the device owns no slot",
			{"decision": p_decision, "device": p_device.id()}
		)
	var owner := _roster.device_at(slot)
	if not owner.matches(p_device):
		return _refuse(
			Refusal.FINGERPRINT_MISMATCH,
			"%s is owned by a controller with a different GUID; replace the device explicitly" % p_device.id(),
			{
				"decision": p_decision,
				"slot": slot,
				"device": p_device.id(),
				"diagnostic": {
					"owner_fingerprint": owner.fingerprint(),
					"presented_fingerprint": p_device.fingerprint(),
				},
			}
		)
	return {}


func _roster_refusal(p_roster_code: int, p_error: String, p_extra: Dictionary) -> Dictionary:
	var extra := p_extra.duplicate()
	extra["roster_code"] = p_roster_code
	extra["roster_code_name"] = PlayerRoster.refusal_name(p_roster_code)
	return _refuse(Refusal.ROSTER_REFUSAL, p_error, extra)


## True when every raw control is at rest: no button held, pedals within
## `NEUTRAL_PEDAL_THRESHOLD` and the analog stick inside the slot's deadzone.
static func _is_neutral(
	p_controls: OneSlotControls,
	p_steer: float,
	p_throttle: float,
	p_brake: float,
	p_handbrake: float,
	p_reset_pressed: bool,
	p_steer_left: bool,
	p_steer_right: bool
) -> bool:
	if p_reset_pressed or p_steer_left or p_steer_right:
		return false
	for pedal in [p_throttle, p_brake, p_handbrake]:
		if is_nan(pedal) or absf(pedal) > NEUTRAL_PEDAL_THRESHOLD:
			return false
	return not is_nan(p_steer) and absf(p_steer) <= p_controls.get_steer_deadzone()


func _device_id_at(p_slot_index: int) -> String:
	if _roster == null:
		return ""
	var device := _roster.device_at(p_slot_index)
	return device.id() if device != null else ""


func _gate(p_allowed: bool, p_reason: String) -> Dictionary:
	return {"allowed": p_allowed, "reason": p_reason}


static func _gate_refusal_for_reason(p_reason: String) -> int:
	match p_reason:
		"paused":
			return Refusal.ALREADY_PAUSED
		"no_live_attempt":
			return Refusal.NO_LIVE_ATTEMPT
		"attempt_retired":
			return Refusal.ATTEMPT_RETIRED
		"no_roster":
			return Refusal.NO_ROSTER
		"invalid_slot":
			return Refusal.INVALID_SLOT
		"empty_slot":
			return Refusal.EMPTY_SLOT
		"slot_unavailable":
			return Refusal.SLOT_UNAVAILABLE
		"slot_ai":
			return Refusal.SLOT_NOT_HUMAN
		"slot_retired":
			return Refusal.SLOT_RETIRED
		"neutral_required":
			return Refusal.NEUTRAL_INPUT_REQUIRED
	return Refusal.NONE


func _base_result() -> Dictionary:
	return {
		"schema": DECISION_SCHEMA,
		"ok": false,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"decision": "",
		"changed": false,
		"paused": _paused,
		"pause_cause": _pause_cause,
		"focus_lost": _focus_lost,
		"attempt_live": _attempt_live,
		"attempt_retired": _attempt_retired,
		"retirement_reason": _retirement_reason,
		"attempt": _attempt_sequence,
		"slot": -1,
		"device": "",
		"diagnostic": {},
	}


func _ok(p_decision: String, p_extra: Dictionary = {}) -> Dictionary:
	var result := _base_result()
	result["ok"] = true
	result["decision"] = p_decision
	result["changed"] = bool(p_extra.get("changed", true))
	for key in p_extra:
		if key != "changed":
			result[key] = p_extra[key]
	_record_decision(result)
	return result


func _refuse(
	p_code: int,
	p_error: String,
	p_extra: Dictionary = {}
) -> Dictionary:
	var result := _base_result()
	result["ok"] = false
	result["code"] = p_code
	result["code_name"] = refusal_name(p_code)
	result["error"] = p_error
	result["decision"] = String(p_extra.get("decision", "refused"))
	result["changed"] = false
	var diagnostic: Variant = p_extra.get("diagnostic", {})
	result["diagnostic"] = diagnostic.duplicate() if diagnostic is Dictionary else {}
	for key in p_extra:
		if key in ["decision", "diagnostic"]:
			continue
		result[key] = p_extra[key]
	_telemetry["refusals"] += 1
	_record_decision(result)
	return result


func _record_decision(p_result: Dictionary) -> void:
	_decision_sequence += 1
	var record := {
		"sequence": _decision_sequence,
		"decision": p_result["decision"],
		"ok": bool(p_result["ok"]),
		"code_name": p_result["code_name"],
		"error": p_result["error"],
		"changed": bool(p_result["changed"]),
		"slot": int(p_result["slot"]),
		"device": str(p_result["device"]),
	}
	if _decisions.size() >= MAX_DECISION_LOG:
		_decisions.pop_front()
	_decisions.append(record)
