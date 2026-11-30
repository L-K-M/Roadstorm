class_name SessionLifecycle
extends RefCounted
## Pure, deterministic session lifecycle for one local race session (M3.3 slice).
##
## This component consumes a committed `PlayerRoster`, an optional committed
## `RaceState` and per-slot `OneSlotControls` instances, and produces the M3.3
## session decisions: global pause, focus loss and acknowledgement,
## disconnect/reconnect/reassignment, current-attempt retirement and explicit
## withdrawal to AI at the next event boundary. It owns no scene, body,
## physics server, clock, RNG, file or network, and it performs no device
## enumeration or hotplug: the caller reports devices, focus and event
## boundaries. The same input sequence applied to two fresh instances produces
## identical decisions, snapshots and telemetry.
##
## Global pause
##
## `request_pause()` toggles a session-wide paused state. While paused, race
## advancement and human input sampling are suppressed. `request_resume()`
## clears it. A second pause while already paused is refused as
## `ALREADY_PAUSED`; a resume while not paused is refused as `NOT_PAUSED`.
## Pause is independent of focus state: a focus loss that retired the current
## attempt does not itself toggle the pause flag.
##
## ## Focus loss
##
## `on_focus_lost()` while an attempt is live retires that attempt with the
## deterministic reason `focus_loss` and suppresses human input until focus
## returns and the host acknowledges. `on_focus_gained()` only clears the
## lost-focus flag; input stays suppressed while `_awaiting_focus_ack` is true.
## `acknowledge_focus_loss()` is the host acknowledgement that releases input.
## A focus-gained event with no focus loss pending is a successful no-op.
##
## ## Disconnect, reconnect and reassignment
##
## `on_device_disconnected()` marks the device's slot unavailable without
## touching roster ownership, and remembers the slot and stored preference.
## `on_device_reconnected()` clears the unavailable marker and re-applies the
## remembered preference through `PlayerRoster.set_preference()`. A reconnect
## of a device that is not unavailable is refused. `reassign_device()` moves
## the device through `PlayerRoster.reassign()`; a refused roster move leaves
## lifecycle state unchanged, and an unavailable marker follows the device to
## its new slot. No method silently attaches a device to a new slot.
##
## ## Current-attempt retirement
##
## `start_attempt()` opens an attempt; `retire_attempt(reason)` records a
## non-empty reason and prevents `advance_race()` from applying progress until
## a new attempt is started. `advance_race(inputs)` is the only progress
## application seam and forwards to the bound `RaceState.advance_tick()` only
## when the lifecycle allows it; a gated call returns a refusal and leaves the
## race state untouched.
##
## ## Withdrawal to AI
##
## `withdraw_to_ai(slot)` records an explicit human-slot withdrawal. The slot
## keeps its roster identity but is not converted immediately: the conversion
## happens in `apply_event_boundary()`, which converts every pending withdrawal
## to AI-driven and reports the converted slots. This is distinct from a
## disconnect, which only marks the slot unavailable and never changes its
## mode. An AI-driven slot refuses human input sampling.
##
## ## Decisions and telemetry
##
## Every decision returns a result dictionary with `schema`, `ok`, `code`,
## `code_name`, `error`, `decision`, `changed`, the current lifecycle state and
## a structured `diagnostic`. `telemetry()`, `snapshot()` and `decisions()`
## expose a small record for a future scene integrator. A refusal never
## mutates lifecycle state.
##
## Scope limits: no real device enumeration or hotplug, no scene/UI wiring, no
## keyboard/gamepad event routing, no clock, no RNG, no persistence, no AI
## command production and no RaceState construction. The component does not
## claim M3.3 acceptance; device enumeration, hotplug, scene/UI wiring and
## physical controller verification remain separate.

const DECISION_SCHEMA := "roadstorm.session_lifecycle.decision.v1"
const TELEMETRY_SCHEMA := "roadstorm.session_lifecycle.telemetry.v1"
const SNAPSHOT_SCHEMA := "roadstorm.session_lifecycle.snapshot.v1"

## Deterministic retirement reason recorded when focus loss retires an attempt.
const FOCUS_LOSS_REASON := "focus_loss"

## Stable refusal codes returned by every mutating or gating method.
enum Refusal {
	NONE = 0,
	## No roster was supplied; ownership decisions are unavailable.
	NO_ROSTER,
	## No RaceState is bound; progress application is unavailable.
	NO_RACE_STATE,
	## The session is already paused.
	ALREADY_PAUSED,
	## The session is not paused.
	NOT_PAUSED,
	## No attempt is live.
	NO_LIVE_ATTEMPT,
	## An attempt is already live.
	ATTEMPT_ALREADY_LIVE,
	## The current attempt is retired; start a new attempt first.
	ATTEMPT_RETIRED,
	## Focus is lost and the host has not acknowledged yet.
	FOCUS_UNACKNOWLEDGED,
	## No focus loss is awaiting acknowledgement.
	NOT_AWAITING_ACK,
	## Focus is already lost.
	ALREADY_FOCUS_LOST,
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
	## The device is not marked unavailable.
	DEVICE_ALREADY_AVAILABLE,
	## The device's slot is already marked unavailable.
	DEVICE_ALREADY_UNAVAILABLE,
	## The slot's player is marked unavailable.
	SLOT_UNAVAILABLE,
	## The slot is already AI-driven (or not human-driven).
	SLOT_NOT_HUMAN,
	## A withdrawal for this device is already pending the next boundary.
	WITHDRAWAL_ALREADY_PENDING,
	## The roster refused a reconnect preference write or a reassignment.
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
	Refusal.FOCUS_UNACKNOWLEDGED: "focus_unacknowledged",
	Refusal.NOT_AWAITING_ACK: "not_awaiting_ack",
	Refusal.ALREADY_FOCUS_LOST: "already_focus_lost",
	Refusal.INVALID_REASON: "invalid_reason",
	Refusal.INVALID_SLOT: "invalid_slot",
	Refusal.EMPTY_SLOT: "empty_slot",
	Refusal.UNKNOWN_DEVICE: "unknown_device",
	Refusal.DEVICE_NOT_OWNED: "device_not_owned",
	Refusal.DEVICE_ALREADY_AVAILABLE: "device_already_available",
	Refusal.DEVICE_ALREADY_UNAVAILABLE: "device_already_unavailable",
	Refusal.SLOT_UNAVAILABLE: "slot_unavailable",
	Refusal.SLOT_NOT_HUMAN: "slot_not_human",
	Refusal.WITHDRAWAL_ALREADY_PENDING: "withdrawal_already_pending",
	Refusal.ROSTER_REFUSAL: "roster_refusal",
	Refusal.INVALID_CONTROLS: "invalid_controls",
}

var _roster: PlayerRoster = null
var _race_state: RaceState = null
var _paused := false
var _focus_lost := false
var _awaiting_focus_ack := false
var _attempt_live := false
var _attempt_retired := false
var _retirement_reason := ""
var _attempt_sequence := 0
# slot index -> device id, for slots whose player is disconnected/unavailable.
var _unavailable_slots: Dictionary = {}
# device id -> {"slot": int, "preference": PlayerRoster.ControlPreference}.
var _disconnected: Dictionary = {}
# device id -> true once an explicit withdrawal is pending the next boundary.
var _pending_withdrawals: Dictionary = {}
# device id -> true once the slot is AI-driven.
var _ai_devices: Dictionary = {}
var _event_boundaries := 0
var _decision_sequence := 0
var _decisions: Array[Dictionary] = []
var _telemetry := {
	"pause_requests": 0,
	"resume_requests": 0,
	"focus_losses": 0,
	"focus_gains": 0,
	"focus_acknowledgements": 0,
	"attempts_started": 0,
	"attempts_retired": 0,
	"disconnects": 0,
	"reconnects": 0,
	"reassignments": 0,
	"withdrawals_requested": 0,
	"withdrawals_converted": 0,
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


## Bind or replace the RaceState that `advance_race()` applies progress to.
func bind_race_state(p_race_state: RaceState) -> void:
	_race_state = p_race_state


func is_paused() -> bool:
	return _paused


func is_focus_lost() -> bool:
	return _focus_lost


func is_awaiting_focus_ack() -> bool:
	return _awaiting_focus_ack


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


## True when the slot is occupied by a device marked AI-driven.
func is_slot_ai(p_slot_index: int) -> bool:
	var identity := _device_id_at(p_slot_index)
	return not identity.is_empty() and _ai_devices.has(identity)


## `"human"`, `"ai"` or `"empty"` for one roster slot.
func slot_mode(p_slot_index: int) -> String:
	var identity := _device_id_at(p_slot_index)
	if identity.is_empty():
		return "empty"
	return "ai" if _ai_devices.has(identity) else "human"


## True when the slot's player is currently marked unavailable by a disconnect.
func is_slot_unavailable(p_slot_index: int) -> bool:
	return _unavailable_slots.has(p_slot_index)


# --- Global pause ----------------------------------------------------------


## Pause the session. Refuses when already paused; a refusal changes nothing.
func request_pause() -> Dictionary:
	if _paused:
		return _refuse(
			Refusal.ALREADY_PAUSED,
			"the session is already paused",
			{"decision": "pause"}
		)
	_paused = true
	_telemetry["pause_requests"] += 1
	return _ok("pause", {"changed": true})


## Resume the session. Refuses when not paused; a refusal changes nothing.
func request_resume() -> Dictionary:
	if not _paused:
		return _refuse(
			Refusal.NOT_PAUSED,
			"the session is not paused",
			{"decision": "resume"}
		)
	_paused = false
	_telemetry["resume_requests"] += 1
	return _ok("resume", {"changed": true})


# --- Focus loss ------------------------------------------------------------


## Report that the window lost focus. While an attempt is live this retires
## the attempt with reason `focus_loss` and suppresses input until focus
## returns and the host acknowledges. Refuses when focus is already lost.
func on_focus_lost() -> Dictionary:
	if _focus_lost:
		return _refuse(
			Refusal.ALREADY_FOCUS_LOST,
			"focus is already lost",
			{"decision": "focus_lost"}
		)
	_focus_lost = true
	_awaiting_focus_ack = true
	_telemetry["focus_losses"] += 1
	var retired := false
	if _attempt_live:
		_retire_attempt_internal(FOCUS_LOSS_REASON)
		retired = true
	return _ok(
		"focus_lost",
		{
			"changed": true,
			"attempt_retired": retired,
			"retirement_reason": _retirement_reason,
		}
	)


## Report that the window regained focus. Clears the lost-focus flag but does
## not release input while the host acknowledgement is still pending. A
## focus-gained event with no focus loss pending is a successful no-op.
func on_focus_gained() -> Dictionary:
	if not _focus_lost:
		return _ok("focus_gained", {"changed": false})
	_focus_lost = false
	_telemetry["focus_gains"] += 1
	return _ok("focus_gained", {"changed": true})


## Host acknowledgement that releases input after a focus loss. Refuses when
## no focus loss is awaiting acknowledgement.
func acknowledge_focus_loss() -> Dictionary:
	if not _awaiting_focus_ack:
		return _refuse(
			Refusal.NOT_AWAITING_ACK,
			"no focus loss is awaiting acknowledgement",
			{"decision": "acknowledge_focus"}
		)
	_awaiting_focus_ack = false
	_telemetry["focus_acknowledgements"] += 1
	return _ok("acknowledge_focus", {"changed": true})


# --- Current-attempt retirement --------------------------------------------


## Open a new current attempt. Refuses while an attempt is already live.
func start_attempt() -> Dictionary:
	if _attempt_live:
		return _refuse(
			Refusal.ATTEMPT_ALREADY_LIVE,
			"an attempt is already live",
			{"decision": "start_attempt"}
		)
	_attempt_live = true
	_attempt_retired = false
	_retirement_reason = ""
	_attempt_sequence += 1
	_telemetry["attempts_started"] += 1
	return _ok("start_attempt", {"changed": true})


## Retire the live attempt with a non-empty deterministic reason. Refuses when
## no attempt is live or the reason is empty. A refusal changes nothing.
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
	_retire_attempt_internal(reason)
	return _ok("retire_attempt", {"changed": true, "retirement_reason": reason})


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


## Why human input sampling for one slot is or is not allowed right now.
func input_decision(p_slot_index: int) -> Dictionary:
	if _paused:
		return _gate(false, "paused")
	if _awaiting_focus_ack:
		return _gate(false, "focus_unacknowledged")
	if _roster == null:
		return _gate(false, "no_roster")
	if not _roster.is_slot_index_valid(p_slot_index):
		return _gate(false, "invalid_slot")
	if _roster.device_at(p_slot_index) == null:
		return _gate(false, "empty_slot")
	if _unavailable_slots.has(p_slot_index):
		return _gate(false, "slot_unavailable")
	if is_slot_ai(p_slot_index):
		return _gate(false, "slot_ai")
	return _gate(true, "allowed")


## True when the slot's human input may be sampled right now.
func can_sample_input(p_slot_index: int) -> bool:
	return bool(input_decision(p_slot_index)["allowed"])


## Sample one slot's human input through its `OneSlotControls`. A suppressed
## call refuses without touching the controls; an allowed call returns the
## fresh command (which is null only when the controls reject the raw values).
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
	if not bool(gate["allowed"]):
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
	return _ok(
		"sample_input",
		{"changed": true, "slot": p_slot_index, "command": command}
	)


# --- Disconnect, reconnect and reassignment --------------------------------


## Mark a connected device's slot unavailable without destroying roster
## ownership. The prior slot and stored preference are remembered so a later
## reconnect can restore them. Refuses an unknown or unowned device and a
## device that is already unavailable.
func on_device_disconnected(p_device: PlayerRoster.Device) -> Dictionary:
	if _roster == null:
		return _refuse(Refusal.NO_ROSTER, "no roster is bound", {"decision": "disconnect"})
	if p_device == null or not p_device.is_valid():
		return _refuse(
			Refusal.UNKNOWN_DEVICE,
			"the disconnected device is not a known device",
			{"decision": "disconnect"}
		)
	var slot := _roster.slot_index_for_device(p_device)
	if slot == -1:
		return _refuse(
			Refusal.DEVICE_NOT_OWNED,
			"the disconnected device owns no slot",
			{"decision": "disconnect", "device": p_device.id()}
		)
	if _unavailable_slots.has(slot):
		return _refuse(
			Refusal.DEVICE_ALREADY_UNAVAILABLE,
			"the device's slot is already unavailable",
			{"decision": "disconnect", "slot": slot, "device": p_device.id()}
		)
	_unavailable_slots[slot] = p_device.id()
	_disconnected[p_device.id()] = {
		"slot": slot,
		"preference": _roster.preference_for(p_device),
	}
	_telemetry["disconnects"] += 1
	return _ok(
		"disconnect",
		{"changed": true, "slot": slot, "device": p_device.id(), "available": false}
	)


## Restore a disconnected device's prior slot and preference. Refuses an
## unknown or unowned device and a device that is not unavailable. A refusal
## changes nothing.
func on_device_reconnected(p_device: PlayerRoster.Device) -> Dictionary:
	if _roster == null:
		return _refuse(Refusal.NO_ROSTER, "no roster is bound", {"decision": "reconnect"})
	if p_device == null or not p_device.is_valid():
		return _refuse(
			Refusal.UNKNOWN_DEVICE,
			"the reconnected device is not a known device",
			{"decision": "reconnect"}
		)
	var slot := _roster.slot_index_for_device(p_device)
	if slot == -1:
		return _refuse(
			Refusal.DEVICE_NOT_OWNED,
			"the reconnected device owns no slot",
			{"decision": "reconnect", "device": p_device.id()}
		)
	if not _unavailable_slots.has(slot):
		return _refuse(
			Refusal.DEVICE_ALREADY_AVAILABLE,
			"the device's slot is not unavailable",
			{"decision": "reconnect", "slot": slot, "device": p_device.id()}
		)
	_unavailable_slots.erase(slot)
	var restored := false
	if _disconnected.has(p_device.id()):
		var record: Dictionary = _disconnected[p_device.id()]
		var preference: PlayerRoster.ControlPreference = record.get("preference", null)
		if preference != null:
			var roster_refusal: int = _roster.set_preference(p_device, preference)
			if roster_refusal != PlayerRoster.Refusal.NONE:
				_unavailable_slots[slot] = p_device.id()
				return _refuse(
					Refusal.ROSTER_REFUSAL,
					"the roster refused to restore the stored preference",
					{
						"decision": "reconnect",
						"slot": slot,
						"device": p_device.id(),
						"roster_code": roster_refusal,
						"roster_code_name": PlayerRoster.refusal_name(roster_refusal),
					}
				)
			restored = true
		_disconnected.erase(p_device.id())
	_telemetry["reconnects"] += 1
	return _ok(
		"reconnect",
		{
			"changed": true,
			"slot": slot,
			"device": p_device.id(),
			"available": true,
			"preference_restored": restored,
		}
	)


## Move a device to another slot through the roster's reassignment API. A
## refused roster move leaves lifecycle state unchanged. An unavailable marker
## follows the device to its new slot.
func reassign_device(
	p_device: PlayerRoster.Device,
	p_target_slot: int
) -> Dictionary:
	if _roster == null:
		return _refuse(Refusal.NO_ROSTER, "no roster is bound", {"decision": "reassign"})
	if p_device == null or not p_device.is_valid():
		return _refuse(
			Refusal.UNKNOWN_DEVICE,
			"the reassigned device is not a known device",
			{"decision": "reassign"}
		)
	var from_slot := _roster.slot_index_for_device(p_device)
	if from_slot == -1:
		return _refuse(
			Refusal.DEVICE_NOT_OWNED,
			"the reassigned device owns no slot",
			{"decision": "reassign", "device": p_device.id()}
		)
	if not _roster.is_slot_index_valid(p_target_slot):
		return _refuse(
			Refusal.INVALID_SLOT,
			"the reassignment target slot is invalid",
			{
				"decision": "reassign",
				"device": p_device.id(),
				"from_slot": from_slot,
				"to_slot": p_target_slot,
			}
		)
	var roster_refusal: int = _roster.reassign(p_device, p_target_slot)
	if roster_refusal != PlayerRoster.Refusal.NONE:
		return _refuse(
			Refusal.ROSTER_REFUSAL,
			"the roster refused the reassignment",
			{
				"decision": "reassign",
				"device": p_device.id(),
				"from_slot": from_slot,
				"to_slot": p_target_slot,
				"roster_code": roster_refusal,
				"roster_code_name": PlayerRoster.refusal_name(roster_refusal),
			}
		)
	if _unavailable_slots.has(from_slot):
		var identity: String = _unavailable_slots[from_slot]
		_unavailable_slots.erase(from_slot)
		_unavailable_slots[p_target_slot] = identity
	_telemetry["reassignments"] += 1
	return _ok(
		"reassign",
		{
			"changed": true,
			"device": p_device.id(),
			"from_slot": from_slot,
			"to_slot": p_target_slot,
		}
	)


# --- Withdrawal to AI ------------------------------------------------------


## Record an explicit withdrawal by a human slot. The slot keeps its roster
## identity and is converted to AI-driven only by the next
## `apply_event_boundary()`. Refuses an invalid or empty slot, an AI-driven
## slot and a device that already has a pending withdrawal.
func withdraw_to_ai(p_slot_index: int) -> Dictionary:
	if _roster == null:
		return _refuse(Refusal.NO_ROSTER, "no roster is bound", {"decision": "withdraw_to_ai"})
	if not _roster.is_slot_index_valid(p_slot_index):
		return _refuse(
			Refusal.INVALID_SLOT,
			"the withdrawal slot is invalid",
			{"decision": "withdraw_to_ai", "slot": p_slot_index}
		)
	var device := _roster.device_at(p_slot_index)
	if device == null:
		return _refuse(
			Refusal.EMPTY_SLOT,
			"the withdrawal slot is empty",
			{"decision": "withdraw_to_ai", "slot": p_slot_index}
		)
	if _ai_devices.has(device.id()):
		return _refuse(
			Refusal.SLOT_NOT_HUMAN,
			"the withdrawal slot is already AI-driven",
			{"decision": "withdraw_to_ai", "slot": p_slot_index, "device": device.id()}
		)
	if _pending_withdrawals.has(device.id()):
		return _refuse(
			Refusal.WITHDRAWAL_ALREADY_PENDING,
			"the device already has a withdrawal pending the next boundary",
			{"decision": "withdraw_to_ai", "slot": p_slot_index, "device": device.id()}
		)
	_pending_withdrawals[device.id()] = true
	_telemetry["withdrawals_requested"] += 1
	return _ok(
		"withdraw_to_ai",
		{
			"changed": true,
			"slot": p_slot_index,
			"device": device.id(),
			"converted": false,
			"pending": true,
		}
	)


## Convert every pending withdrawal to AI-driven and report the converted
## slots in sorted order. Idempotent: a boundary with no pending withdrawals
## converts nothing and still counts as a boundary.
func apply_event_boundary() -> Dictionary:
	_event_boundaries += 1
	_telemetry["event_boundaries"] = _event_boundaries
	var converted: Array[int] = []
	if _roster != null:
		var identities: Array = _pending_withdrawals.keys()
		identities.sort()
		for identity in identities:
			_pending_withdrawals.erase(identity)
			var slot := _slot_for_device_id(String(identity))
			if slot == -1:
				continue
			_ai_devices[String(identity)] = true
			converted.append(slot)
			_telemetry["withdrawals_converted"] += 1
	return _ok(
		"event_boundary",
		{
			"changed": not converted.is_empty(),
			"converted_slots": converted,
			"event_boundary": _event_boundaries,
		}
	)


# --- Telemetry and serialization -------------------------------------------


## A small deterministic telemetry record for a future scene integrator.
func telemetry() -> Dictionary:
	return {
		"schema": TELEMETRY_SCHEMA,
		"pause_requests": int(_telemetry["pause_requests"]),
		"resume_requests": int(_telemetry["resume_requests"]),
		"focus_losses": int(_telemetry["focus_losses"]),
		"focus_gains": int(_telemetry["focus_gains"]),
		"focus_acknowledgements": int(_telemetry["focus_acknowledgements"]),
		"attempts_started": int(_telemetry["attempts_started"]),
		"attempts_retired": int(_telemetry["attempts_retired"]),
		"disconnects": int(_telemetry["disconnects"]),
		"reconnects": int(_telemetry["reconnects"]),
		"reassignments": int(_telemetry["reassignments"]),
		"withdrawals_requested": int(_telemetry["withdrawals_requested"]),
		"withdrawals_converted": int(_telemetry["withdrawals_converted"]),
		"event_boundaries": int(_telemetry["event_boundaries"]),
		"refusals": int(_telemetry["refusals"]),
		"decisions": _decisions.size(),
		"paused": _paused,
		"focus_lost": _focus_lost,
		"awaiting_focus_ack": _awaiting_focus_ack,
		"attempt_live": _attempt_live,
		"attempt_retired": _attempt_retired,
		"retirement_reason": _retirement_reason,
		"attempt": _attempt_sequence,
	}


## A deterministic snapshot of lifecycle state, including telemetry.
func snapshot() -> Dictionary:
	var unavailable := {}
	var slot_keys: Array = _unavailable_slots.keys()
	slot_keys.sort()
	for key in slot_keys:
		unavailable[str(key)] = str(_unavailable_slots[key])
	var ai_devices: Array = _ai_devices.keys()
	ai_devices.sort()
	var pending: Array = _pending_withdrawals.keys()
	pending.sort()
	return {
		"schema": SNAPSHOT_SCHEMA,
		"paused": _paused,
		"focus_lost": _focus_lost,
		"awaiting_focus_ack": _awaiting_focus_ack,
		"attempt_live": _attempt_live,
		"attempt_retired": _attempt_retired,
		"retirement_reason": _retirement_reason,
		"attempt": _attempt_sequence,
		"unavailable_slots": unavailable,
		"ai_devices": ai_devices,
		"pending_withdrawals": pending,
		"event_boundaries": _event_boundaries,
		"telemetry": telemetry(),
	}


## The recorded decision log, oldest first. Each entry is a small record with
## the decision sequence, name, outcome, code and affected slot/device.
func decisions() -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	for record in _decisions:
		copy.append(record.duplicate())
	return copy


func decision_count() -> int:
	return _decisions.size()


# --- Internals --------------------------------------------------------------


func _retire_attempt_internal(p_reason: String) -> void:
	_attempt_live = false
	_attempt_retired = true
	_retirement_reason = p_reason
	_telemetry["attempts_retired"] += 1


func _device_id_at(p_slot_index: int) -> String:
	if _roster == null or not _roster.is_slot_index_valid(p_slot_index):
		return ""
	var device := _roster.device_at(p_slot_index)
	return device.id() if device != null else ""


func _slot_for_device_id(p_identity: String) -> int:
	if _roster == null:
		return -1
	for index in range(_roster.slot_count()):
		var device := _roster.device_at(index)
		if device != null and device.id() == p_identity:
			return index
	return -1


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
		"focus_unacknowledged":
			return Refusal.FOCUS_UNACKNOWLEDGED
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
		"focus_lost": _focus_lost,
		"awaiting_focus_ack": _awaiting_focus_ack,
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
	_decisions.append(record)
