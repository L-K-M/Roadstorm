class_name RaceState
extends RefCounted

const CourseProgress := preload("res://src/course/course_progress.gd")

## Pure, deterministic race state for a field of participants.
##
## This is the M4.1 race-state slice. It consumes an ordered gate model (a
## committed `CourseProgress.Progress` or the documented equivalent dictionary),
## a roster and per-tick committed progress plus accepted gate crossings, and
## produces the countdown/grid state, running state, validated laps, ranking,
## finish deadlines, DNF/withdrawal classification and results. It owns no
## scene, physics, clock, RNG, database, socket or file; the same inputs always
## produce the same state.
##
## Tick model. The caller advances the state one logical tick at a time with
## `advance_tick`. During `COUNTDOWN` a tick only decrements the countdown. At
## GO the phase becomes `RUNNING` with `race_ticks == 0`; the first running tick
## is tick 0. Per-participant progress is `progress_m` within the current lap
## (0..lap_length_m). Gate crossings are authoritative: only an accepted,
## ordered crossing advances a lap. A repeated gate is ignored as a duplicate,
## a gate ahead of the next required gate is refused as a skipped gate, and a
## gate behind the next required gate that was not already crossed is refused
## as a reversed gate. A finish crossing is detected in the tick it is
## reported, including a tick that also carries the last checkpoint.
##
## Laps. Gates are ordered and unique. Gate 0 is the start line, the last gate
## is the finish line, and the intermediate gates are checkpoints. The first
## lap requires gates 1..N-1 in order. Crossing the finish gate completes a
## lap; a multi-lap race then requires gates 1..N-1 again. A single-lap race
## finishes the participant at the finish gate. An open course is accepted only
## for a single lap because it has no defined second-lap route.
##
## Ranking and results. Finishers rank by exact finish tick, then exact finish
## microseconds, then participant ID; unfinished entries rank by completed
## laps, next required gate, committed progress and participant ID. Display
## times are rounded independently and equal display times are a close finish,
## never a shared place. `results()` exposes close-finish pairs and exact
## internal tie groups. A withdrawal is a voluntary retirement and is distinct
## from a deadline or safety-cap DNF.
##
## Output policy. Construction and mutating methods return a result dictionary
## with `ok`, `code`, `code_name`, `error`, `diagnostic` and, for construction,
## `state`. Read accessors expose immutable-ish objects with read-only
## properties; `results()` and `snapshot()` return plain mutable copies. Every
## refusal is atomic: a bad tick or withdrawal never partially mutates state.

const RESULT_SCHEMA := "roadstorm.race_state.v1"
const SNAPSHOT_SCHEMA := "roadstorm.race_state.snapshot.v1"
const RESULTS_SCHEMA := "roadstorm.race_state.results.v1"

const DEFAULT_LAPS := 3
const DEFAULT_TICK_RATE_HZ := 60.0
const DEFAULT_COUNTDOWN_SECONDS := 3.0
const DEFAULT_STANDARD_DEADLINE_SECONDS := 45.0
const DEFAULT_WAIT_FOR_HUMANS_DEADLINE_SECONDS := 300.0
const DEFAULT_SAFETY_CAP_SECONDS := 600.0
const DEFAULT_DISPLAY_TIME_DECIMALS := 3

const MIN_PARTICIPANTS := 1
const MAX_PARTICIPANTS := 64
const MIN_LAPS := 1
const MAX_LAPS := 1000
const MIN_GATES := 2
const MAX_GATES := 100000
const MIN_TICK_RATE_HZ := 1.0e-6
const MAX_TICK_RATE_HZ := 1.0e6
const MAX_DEADLINE_SECONDS := 1.0e9
const MAX_DISPLAY_TIME_DECIMALS := 6

## Endpoint tolerance absorbs float32 station roundoff; the duplicate
## tolerance is exact at millimetre scale, matching the course-progress gate
## model.
const GATE_STATION_TOLERANCE_M := 1.0e-9
const GATE_DUPLICATE_TOLERANCE_M := 1.0e-9

const OPTION_LAPS := "laps"
const OPTION_TICK_RATE_HZ := "tick_rate_hz"
const OPTION_COUNTDOWN_SECONDS := "countdown_seconds"
const OPTION_FINISH_POLICY := "finish_policy"
const OPTION_STANDARD_DEADLINE_SECONDS := "standard_finish_deadline_seconds"
const OPTION_WAIT_FOR_HUMANS_DEADLINE_SECONDS := "wait_for_humans_deadline_seconds"
const OPTION_SAFETY_CAP_SECONDS := "safety_cap_seconds"
const OPTION_REFERENCE_EVENT_SECONDS := "reference_event_seconds"
const OPTION_MIN_PARTICIPATING_SLOTS := "min_participating_slots"
const OPTION_DISPLAY_TIME_DECIMALS := "display_time_decimals"
const OPTION_KEYS: Array = [
	OPTION_LAPS,
	OPTION_TICK_RATE_HZ,
	OPTION_COUNTDOWN_SECONDS,
	OPTION_FINISH_POLICY,
	OPTION_STANDARD_DEADLINE_SECONDS,
	OPTION_WAIT_FOR_HUMANS_DEADLINE_SECONDS,
	OPTION_SAFETY_CAP_SECONDS,
	OPTION_REFERENCE_EVENT_SECONDS,
	OPTION_MIN_PARTICIPATING_SLOTS,
	OPTION_DISPLAY_TIME_DECIMALS,
]

const INPUT_LAP_LENGTH_M := "lap_length_m"
const INPUT_GATES := "gates"
const INPUT_CLOSED := "closed"
const INPUT_COURSE_ID := "course_id"
const INPUT_REVISION := "revision"
const INPUT_KEYS: Array = [
	INPUT_LAP_LENGTH_M,
	INPUT_GATES,
	INPUT_CLOSED,
	INPUT_COURSE_ID,
	INPUT_REVISION,
]

const GATE_STATION_S := "station_s"
const GATE_ROLE := "role"
const GATE_INDEX := "gate_index"
const GATE_SEAM := "seam"
const GATE_KEYS: Array = [GATE_STATION_S, GATE_ROLE, GATE_INDEX, GATE_SEAM]

const PARTICIPANT_ID := "participant_id"
const DISPLAY_NAME := "display_name"
const IS_HUMAN := "is_human"
const GRID_SLOT := "grid_slot"
const PARTICIPANT_KEYS: Array = [PARTICIPANT_ID, DISPLAY_NAME, IS_HUMAN, GRID_SLOT]

const TICK_PROGRESS_M := "progress_m"
const TICK_GATE_INDICES := "gate_indices"

const ROLE_START := "start"
const ROLE_CHECKPOINT := "checkpoint"
const ROLE_FINISH := "finish"

const FINISH_POLICY_STANDARD := "standard"
const FINISH_POLICY_WAIT_FOR_HUMANS := "wait_for_humans"
const FINISH_POLICY_NONE := "none"
const FINISH_POLICY_FREE_RUN := "free_run"
const FINISH_POLICY_NAMES_MAP := {
	FinishPolicy.STANDARD: FINISH_POLICY_STANDARD,
	FinishPolicy.WAIT_FOR_HUMANS: FINISH_POLICY_WAIT_FOR_HUMANS,
	FinishPolicy.NONE: FINISH_POLICY_NONE,
	FinishPolicy.FREE_RUN: FINISH_POLICY_FREE_RUN,
}

enum Phase { GRID, COUNTDOWN, RUNNING, FINISHED }

enum ParticipantStatus { ACTIVE, FINISHED, DNF, WITHDRAWN, UNCLASSIFIED }

enum FinishPolicy { STANDARD, WAIT_FOR_HUMANS, NONE, FREE_RUN }

enum Refusal {
	NONE = 0,
	BAD_INPUT,
	BAD_PROGRESS,
	BAD_GATES,
	BAD_PARTICIPANTS,
	BAD_OPTIONS,
	INVALID_TRANSITION,
	UNKNOWN_PARTICIPANT,
	BAD_TICK,
	BAD_SNAPSHOT,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_INPUT: "bad_input",
	Refusal.BAD_PROGRESS: "bad_progress",
	Refusal.BAD_GATES: "bad_gates",
	Refusal.BAD_PARTICIPANTS: "bad_participants",
	Refusal.BAD_OPTIONS: "bad_options",
	Refusal.INVALID_TRANSITION: "invalid_transition",
	Refusal.UNKNOWN_PARTICIPANT: "unknown_participant",
	Refusal.BAD_TICK: "bad_tick",
	Refusal.BAD_SNAPSHOT: "bad_snapshot",
}

const PHASE_NAMES := {
	Phase.GRID: "grid",
	Phase.COUNTDOWN: "countdown",
	Phase.RUNNING: "running",
	Phase.FINISHED: "finished",
}

const STATUS_NAMES := {
	ParticipantStatus.ACTIVE: "active",
	ParticipantStatus.FINISHED: "finished",
	ParticipantStatus.DNF: "dnf",
	ParticipantStatus.WITHDRAWN: "withdrawn",
	ParticipantStatus.UNCLASSIFIED: "unclassified",
}

const SNAPSHOT_KEYS: Array = [
	"schema",
	"phase",
	"race_ticks",
	"countdown_ticks",
	"countdown_ticks_remaining",
	"laps",
	"tick_rate_hz",
	"finish_policy",
	"standard_deadline_ticks",
	"wait_for_humans_deadline_ticks",
	"safety_cap_tick",
	"min_participating_slots",
	"display_time_decimals",
	"lap_length_m",
	"closed",
	"course_id",
	"revision",
	"gates",
	"participants",
	"first_finish_tick",
	"last_human_finish_tick",
	"deadline_tick",
	"deadline_reason",
	"end_reason",
	"finish_count",
	"grid_order",
]


# --- Result containers -------------------------------------------------------


## One ordered, unique race gate copied from the course-progress model.
class RaceGate extends RefCounted:
	var _gate_index := 0
	var _station_s := 0.0
	var _role := ""
	var _seam := false

	var gate_index: int: get = _get_gate_index
	var station_s: float: get = _get_station_s
	var role: String: get = _get_role
	var seam: bool: get = _get_seam

	static func make(
		p_gate_index: int,
		p_station_s: float,
		p_role: String,
		p_seam: bool
	) -> RaceGate:
		var gate := RaceGate.new()
		gate._gate_index = p_gate_index
		gate._station_s = p_station_s
		gate._role = p_role
		gate._seam = p_seam
		return gate

	func _get_gate_index() -> int:
		return _gate_index

	func _get_station_s() -> float:
		return _station_s

	func _get_role() -> String:
		return _role

	func _get_seam() -> bool:
		return _seam

	func to_dictionary() -> Dictionary:
		return {
			"gate_index": _gate_index,
			"station_s": _station_s,
			"role": _role,
			"seam": _seam,
		}


## One participant's live race state. Properties are read-only; RaceState owns
## the mutations.
class RaceParticipant extends RefCounted:
	var _participant_id := ""
	var _display_name := ""
	var _is_human := false
	var _grid_slot := 0
	var _status := ParticipantStatus.ACTIVE
	var _lap_index := 0
	var _next_gate_index := 1
	var _crossed_gates: Dictionary = {}
	var _progress_m := 0.0
	var _lap_start_tick := 0
	var _lap_times_us: Array = []
	var _finish_tick := -1
	var _finish_time_us := -1
	var _finish_sequence := 0
	var _dnf_reason := ""
	var _withdrawn_tick := -1
	var _gate_refusal_count := 0

	var participant_id: String: get = _get_participant_id
	var display_name: String: get = _get_display_name
	var is_human: bool: get = _get_is_human
	var grid_slot: int: get = _get_grid_slot
	var status: int: get = _get_status
	var lap_index: int: get = _get_lap_index
	var next_gate_index: int: get = _get_next_gate_index
	var progress_m: float: get = _get_progress_m
	var lap_start_tick: int: get = _get_lap_start_tick
	var lap_times_us: Array: get = _get_lap_times_us
	var finish_tick: int: get = _get_finish_tick
	var finish_time_us: int: get = _get_finish_time_us
	var finish_sequence: int: get = _get_finish_sequence
	var dnf_reason: String: get = _get_dnf_reason
	var withdrawn_tick: int: get = _get_withdrawn_tick
	var gate_refusal_count: int: get = _get_gate_refusal_count
	var crossed_gate_count: int: get = _get_crossed_gate_count
	var crossed_gate_indices: Array: get = _get_crossed_gate_indices

	static func make(
		p_participant_id: String,
		p_display_name: String,
		p_is_human: bool,
		p_grid_slot: int
	) -> RaceParticipant:
		var participant := RaceParticipant.new()
		participant._participant_id = p_participant_id
		participant._display_name = p_display_name
		participant._is_human = p_is_human
		participant._grid_slot = p_grid_slot
		participant._crossed_gates = {0: true}
		return participant

	func _get_participant_id() -> String:
		return _participant_id

	func _get_display_name() -> String:
		return _display_name

	func _get_is_human() -> bool:
		return _is_human

	func _get_grid_slot() -> int:
		return _grid_slot

	func _get_status() -> int:
		return _status

	func _get_lap_index() -> int:
		return _lap_index

	func _get_next_gate_index() -> int:
		return _next_gate_index

	func _get_progress_m() -> float:
		return _progress_m

	func _get_lap_start_tick() -> int:
		return _lap_start_tick

	func _get_lap_times_us() -> Array:
		return _lap_times_us.duplicate()

	func _get_finish_tick() -> int:
		return _finish_tick

	func _get_finish_time_us() -> int:
		return _finish_time_us

	func _get_finish_sequence() -> int:
		return _finish_sequence

	func _get_dnf_reason() -> String:
		return _dnf_reason

	func _get_withdrawn_tick() -> int:
		return _withdrawn_tick

	func _get_gate_refusal_count() -> int:
		return _gate_refusal_count

	func _get_crossed_gate_count() -> int:
		return _crossed_gates.size()

	func _get_crossed_gate_indices() -> Array:
		var indices: Array = []
		for key in _crossed_gates:
			indices.append(int(key))
		indices.sort()
		return indices

	func has_crossed_gate(p_gate_index: int) -> bool:
		return _crossed_gates.has(p_gate_index)

	func reset() -> void:
		_status = ParticipantStatus.ACTIVE
		_lap_index = 0
		_next_gate_index = 1
		_crossed_gates = {0: true}
		_progress_m = 0.0
		_lap_start_tick = 0
		_lap_times_us = []
		_finish_tick = -1
		_finish_time_us = -1
		_finish_sequence = 0
		_dnf_reason = ""
		_withdrawn_tick = -1
		_gate_refusal_count = 0

	func restore(p_dict: Dictionary) -> void:
		_participant_id = str(p_dict[PARTICIPANT_ID])
		_display_name = str(p_dict[DISPLAY_NAME])
		_is_human = bool(p_dict[IS_HUMAN])
		_grid_slot = int(p_dict[GRID_SLOT])
		_status = int(p_dict["status"])
		_lap_index = int(p_dict["lap_index"])
		_next_gate_index = int(p_dict["next_gate_index"])
		_crossed_gates = {}
		for value in p_dict["crossed_gate_indices"]:
			_crossed_gates[int(value)] = true
		_progress_m = float(p_dict["progress_m"])
		_lap_start_tick = int(p_dict["lap_start_tick"])
		_lap_times_us = []
		for value in p_dict["lap_times_us"]:
			_lap_times_us.append(int(value))
		_finish_tick = int(p_dict["finish_tick"])
		_finish_time_us = int(p_dict["finish_time_us"])
		_finish_sequence = int(p_dict["finish_sequence"])
		_dnf_reason = str(p_dict["dnf_reason"])
		_withdrawn_tick = int(p_dict["withdrawn_tick"])
		_gate_refusal_count = int(p_dict["gate_refusal_count"])

	func to_dictionary() -> Dictionary:
		return {
			PARTICIPANT_ID: _participant_id,
			DISPLAY_NAME: _display_name,
			IS_HUMAN: _is_human,
			GRID_SLOT: _grid_slot,
			"status": _status,
			"lap_index": _lap_index,
			"next_gate_index": _next_gate_index,
			"crossed_gate_indices": crossed_gate_indices,
			"progress_m": _progress_m,
			"lap_start_tick": _lap_start_tick,
			"lap_times_us": _lap_times_us.duplicate(),
			"finish_tick": _finish_tick,
			"finish_time_us": _finish_time_us,
			"finish_sequence": _finish_sequence,
			"dnf_reason": _dnf_reason,
			"withdrawn_tick": _withdrawn_tick,
			"gate_refusal_count": _gate_refusal_count,
		}


# --- Live state --------------------------------------------------------------


var _gates: Array = []
var _participants: Array = []
var _lap_length_m := 0.0
var _closed := false
var _course_id := ""
var _revision := ""
var _laps := DEFAULT_LAPS
var _tick_rate_hz := DEFAULT_TICK_RATE_HZ
var _countdown_ticks := 0
var _countdown_ticks_remaining := 0
var _finish_policy := FinishPolicy.STANDARD
var _standard_deadline_ticks := 0
var _wait_for_humans_deadline_ticks := 0
var _safety_cap_tick := -1
var _min_participating_slots := 0
var _display_time_decimals := DEFAULT_DISPLAY_TIME_DECIMALS
var _phase := Phase.GRID
var _race_ticks := 0
var _first_finish_tick := -1
var _last_human_finish_tick := -1
var _deadline_tick := -1
var _deadline_reason := ""
var _end_reason := ""
var _finish_count := 0
var _grid_order: Array = []

var phase: int: get = _get_phase
var phase_name: String: get = _get_phase_name
var race_ticks: int: get = _get_race_ticks
var countdown_ticks: int: get = _get_countdown_ticks
var countdown_ticks_remaining: int: get = _get_countdown_ticks_remaining
var laps: int: get = _get_laps
var tick_rate_hz: float: get = _get_tick_rate_hz
var finish_policy: int: get = _get_finish_policy
var finish_policy_name: String: get = _get_finish_policy_name
var lap_length_m: float: get = _get_lap_length_m
var closed: bool: get = _get_closed
var course_id: String: get = _get_course_id
var revision: String: get = _get_revision
var gates: Array: get = _get_gates
var participants: Array: get = _get_participants
var participant_count: int: get = _get_participant_count
var first_finish_tick: int: get = _get_first_finish_tick
var last_human_finish_tick: int: get = _get_last_human_finish_tick
var deadline_tick: int: get = _get_deadline_tick
var deadline_reason: String: get = _get_deadline_reason
var safety_cap_tick: int: get = _get_safety_cap_tick
var safety_cap_ticks_remaining: int: get = _get_safety_cap_ticks_remaining
var end_reason: String: get = _get_end_reason
var is_finished: bool: get = _get_is_finished

func _get_phase() -> int:
	return _phase

func _get_phase_name() -> String:
	return phase_name_for(_phase)

func _get_race_ticks() -> int:
	return _race_ticks

func _get_countdown_ticks() -> int:
	return _countdown_ticks

func _get_countdown_ticks_remaining() -> int:
	return _countdown_ticks_remaining

func _get_laps() -> int:
	return _laps

func _get_tick_rate_hz() -> float:
	return _tick_rate_hz

func _get_finish_policy() -> int:
	return _finish_policy

func _get_finish_policy_name() -> String:
	return finish_policy_name_for(_finish_policy)

func _get_lap_length_m() -> float:
	return _lap_length_m

func _get_closed() -> bool:
	return _closed

func _get_course_id() -> String:
	return _course_id

func _get_revision() -> String:
	return _revision

func _get_gates() -> Array:
	return _gates.duplicate()

func _get_participants() -> Array:
	return _participants.duplicate()

func _get_participant_count() -> int:
	return _participants.size()

func _get_first_finish_tick() -> int:
	return _first_finish_tick

func _get_last_human_finish_tick() -> int:
	return _last_human_finish_tick

func _get_deadline_tick() -> int:
	return _deadline_tick

func _get_deadline_reason() -> String:
	return _deadline_reason

func _get_safety_cap_tick() -> int:
	return _safety_cap_tick

func _get_safety_cap_ticks_remaining() -> int:
	if _safety_cap_tick < 0:
		return -1
	return maxi(0, _safety_cap_tick - _race_ticks)

func _get_end_reason() -> String:
	return _end_reason

func _get_is_finished() -> bool:
	return _phase == Phase.FINISHED


# --- Construction ------------------------------------------------------------


static func build_state(
	p_input: Variant,
	p_participants: Variant,
	p_options: Variant = {}
) -> Dictionary:
	var input_result := _resolve_input(p_input)
	if not bool(input_result["ok"]):
		return input_result["refusal"]
	var gates: Array = input_result["gates"]
	var lap_length := float(input_result["lap_length_m"])
	var closed := bool(input_result["closed"])

	var options_result := _resolve_options(p_options)
	if not bool(options_result["ok"]):
		return options_result["refusal"]
	var options: Dictionary = options_result["options"]

	if not closed and int(options[OPTION_LAPS]) > 1:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"an open course cannot run more than one lap",
			{
				"closed": false,
				"laps": int(options[OPTION_LAPS]),
			}
		)

	var roster_result := _resolve_participants(p_participants)
	if not bool(roster_result["ok"]):
		return roster_result["refusal"]
	var participants: Array = roster_result["participants"]

	var state := RaceState.new()
	state._gates = gates
	state._participants = participants
	state._lap_length_m = lap_length
	state._closed = closed
	state._course_id = str(input_result["course_id"])
	state._revision = str(input_result["revision"])
	state._laps = int(options[OPTION_LAPS])
	state._tick_rate_hz = float(options[OPTION_TICK_RATE_HZ])
	state._countdown_ticks = int(options["countdown_ticks"])
	state._countdown_ticks_remaining = state._countdown_ticks
	state._finish_policy = int(options["finish_policy"])
	state._standard_deadline_ticks = int(options["standard_deadline_ticks"])
	state._wait_for_humans_deadline_ticks = int(options["wait_for_humans_deadline_ticks"])
	state._safety_cap_tick = int(options["safety_cap_tick"])
	state._min_participating_slots = int(options[OPTION_MIN_PARTICIPATING_SLOTS])
	state._display_time_decimals = int(options[OPTION_DISPLAY_TIME_DECIMALS])
	state._phase = Phase.GRID
	state._grid_order = []
	for participant in participants:
		state._grid_order.append((participant as RaceParticipant).participant_id)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": {},
		"state": state,
	}


static func restore(p_snapshot: Variant) -> Dictionary:
	if typeof(p_snapshot) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot must be a dictionary",
			{"received_type": type_string(typeof(p_snapshot))}
		)
	var snapshot: Dictionary = p_snapshot
	if str(snapshot.get("schema", "")) != SNAPSHOT_SCHEMA:
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot schema is not the race-state snapshot schema",
			{"schema": str(snapshot.get("schema", ""))}
		)
	for key in SNAPSHOT_KEYS:
		if not snapshot.has(key):
			return _refuse(
				Refusal.BAD_SNAPSHOT,
				"snapshot is missing required key '%s'" % str(key),
				{"missing_key": str(key)}
			)

	var phase := int(snapshot["phase"])
	if not PHASE_NAMES.has(phase):
		return _refuse(Refusal.BAD_SNAPSHOT, "snapshot phase is unknown", {"phase": phase})
	var finish_policy := int(snapshot["finish_policy"])
	if not FINISH_POLICY_NAMES_MAP.has(finish_policy):
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot finish policy is unknown",
			{"finish_policy": finish_policy}
		)
	var lap_length := float(snapshot["lap_length_m"])
	if not is_finite(lap_length) or lap_length <= 0.0:
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot lap length is not positive and finite",
			{"lap_length_m": lap_length}
		)
	var tick_rate := float(snapshot["tick_rate_hz"])
	if not is_finite(tick_rate) or tick_rate < MIN_TICK_RATE_HZ or tick_rate > MAX_TICK_RATE_HZ:
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot tick rate is outside the permitted range",
			{"tick_rate_hz": tick_rate}
		)

	var gates: Array = []
	if typeof(snapshot["gates"]) != TYPE_ARRAY:
		return _refuse(Refusal.BAD_SNAPSHOT, "snapshot gates must be an array", {})
	for raw_gate in snapshot["gates"]:
		if typeof(raw_gate) != TYPE_DICTIONARY:
			return _refuse(Refusal.BAD_SNAPSHOT, "snapshot gate must be a dictionary", {})
		var gate_dict: Dictionary = raw_gate
		for key in [GATE_STATION_S, GATE_ROLE, GATE_INDEX, GATE_SEAM]:
			if not gate_dict.has(key):
				return _refuse(
					Refusal.BAD_SNAPSHOT,
					"snapshot gate is missing required key '%s'" % str(key),
					{"gate_index": int(gate_dict.get(GATE_INDEX, -1))}
				)
		if not _is_finite_number(gate_dict[GATE_STATION_S]):
			return _refuse(Refusal.BAD_SNAPSHOT, "snapshot gate station is not finite", {})
		gates.append(
			RaceGate.make(
				int(gate_dict[GATE_INDEX]),
				float(gate_dict[GATE_STATION_S]),
				str(gate_dict[GATE_ROLE]),
				bool(gate_dict[GATE_SEAM])
			)
		)
	var gate_error := _validate_gate_objects(gates, lap_length)
	if not gate_error.is_empty():
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot gate model is invalid: %s" % str(gate_error.get("error", "")),
			gate_error.get("diagnostic", {})
		)

	if typeof(snapshot["participants"]) != TYPE_ARRAY:
		return _refuse(Refusal.BAD_SNAPSHOT, "snapshot participants must be an array", {})
	var participants: Array = []
	var seen_ids := {}
	var seen_slots := {}
	for raw_participant in snapshot["participants"]:
		if typeof(raw_participant) != TYPE_DICTIONARY:
			return _refuse(Refusal.BAD_SNAPSHOT, "snapshot participant must be a dictionary", {})
		var participant_dict: Dictionary = raw_participant
		var required := [
			PARTICIPANT_ID,
			DISPLAY_NAME,
			IS_HUMAN,
			GRID_SLOT,
			"status",
			"lap_index",
			"next_gate_index",
			"crossed_gate_indices",
			"progress_m",
			"lap_start_tick",
			"lap_times_us",
			"finish_tick",
			"finish_time_us",
			"finish_sequence",
			"dnf_reason",
			"withdrawn_tick",
			"gate_refusal_count",
		]
		for key in required:
			if not participant_dict.has(key):
				return _refuse(
					Refusal.BAD_SNAPSHOT,
					"snapshot participant is missing required key '%s'" % str(key),
					{"participant_id": str(participant_dict.get(PARTICIPANT_ID, ""))}
				)
		var participant_id := str(participant_dict[PARTICIPANT_ID])
		if participant_id.is_empty() or seen_ids.has(participant_id):
			return _refuse(
				Refusal.BAD_SNAPSHOT,
				"snapshot participant ids must be non-empty and unique",
				{"participant_id": participant_id}
			)
		seen_ids[participant_id] = true
		var grid_slot := int(participant_dict[GRID_SLOT])
		if grid_slot < 0 or seen_slots.has(grid_slot):
			return _refuse(
				Refusal.BAD_SNAPSHOT,
				"snapshot grid slots must be non-negative and unique",
				{"participant_id": participant_id, "grid_slot": grid_slot}
			)
		seen_slots[grid_slot] = true
		var status := int(participant_dict["status"])
		if not STATUS_NAMES.has(status):
			return _refuse(
				Refusal.BAD_SNAPSHOT,
				"snapshot participant status is unknown",
				{"participant_id": participant_id, "status": status}
			)
		var participant := RaceParticipant.make(
			participant_id,
			str(participant_dict[DISPLAY_NAME]),
			bool(participant_dict[IS_HUMAN]),
			grid_slot
		)
		participant.restore(participant_dict)
		participants.append(participant)
	if participants.size() < MIN_PARTICIPANTS or participants.size() > MAX_PARTICIPANTS:
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot participant count is outside the permitted range",
			{"participant_count": participants.size()}
		)
	participants.sort_custom(_participant_order_compare)

	var state := RaceState.new()
	state._gates = gates
	state._participants = participants
	state._lap_length_m = lap_length
	state._closed = bool(snapshot["closed"])
	state._course_id = str(snapshot["course_id"])
	state._revision = str(snapshot["revision"])
	state._laps = int(snapshot["laps"])
	state._tick_rate_hz = tick_rate
	state._countdown_ticks = int(snapshot["countdown_ticks"])
	state._countdown_ticks_remaining = int(snapshot["countdown_ticks_remaining"])
	state._finish_policy = finish_policy
	state._standard_deadline_ticks = int(snapshot["standard_deadline_ticks"])
	state._wait_for_humans_deadline_ticks = int(snapshot["wait_for_humans_deadline_ticks"])
	state._safety_cap_tick = int(snapshot["safety_cap_tick"])
	state._min_participating_slots = int(snapshot["min_participating_slots"])
	state._display_time_decimals = int(snapshot["display_time_decimals"])
	state._phase = phase
	state._race_ticks = int(snapshot["race_ticks"])
	state._first_finish_tick = int(snapshot["first_finish_tick"])
	state._last_human_finish_tick = int(snapshot["last_human_finish_tick"])
	state._deadline_tick = int(snapshot["deadline_tick"])
	state._deadline_reason = str(snapshot["deadline_reason"])
	state._end_reason = str(snapshot["end_reason"])
	state._finish_count = int(snapshot["finish_count"])
	state._grid_order = []
	for value in snapshot["grid_order"]:
		state._grid_order.append(str(value))

	var invariant_error := state._validate_invariants()
	if not invariant_error.is_empty():
		return invariant_error
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": {},
		"state": state,
	}


# --- Mutations ---------------------------------------------------------------


func begin_countdown() -> Dictionary:
	if _phase != Phase.GRID:
		return _refuse(
			Refusal.INVALID_TRANSITION,
			"countdown can only begin from the grid",
			{"phase": phase_name}
		)
	_phase = Phase.COUNTDOWN
	_countdown_ticks_remaining = _countdown_ticks
	var events: Array = [{"type": "countdown_started", "countdown_ticks": _countdown_ticks}]
	if _countdown_ticks <= 0:
		_phase = Phase.RUNNING
		_race_ticks = 0
		events.append({"type": "race_started", "tick": 0})
	return _ok(events)


func advance_tick(p_inputs: Variant = {}) -> Dictionary:
	match _phase:
		Phase.GRID:
			return _refuse(
				Refusal.INVALID_TRANSITION,
				"the race has not left the grid",
				{"phase": phase_name}
			)
		Phase.FINISHED:
			return _refuse(
				Refusal.INVALID_TRANSITION,
				"the race is finished",
				{"phase": phase_name}
			)
		Phase.COUNTDOWN:
			_countdown_ticks_remaining -= 1
			if _countdown_ticks_remaining <= 0:
				_countdown_ticks_remaining = 0
				_phase = Phase.RUNNING
				_race_ticks = 0
				return _ok([{"type": "race_started", "tick": 0}])
			return _ok(
				[{
					"type": "countdown_tick",
					"countdown_ticks_remaining": _countdown_ticks_remaining,
				}]
			)
		Phase.RUNNING:
			var known_ids := {}
			for participant in _participants:
				known_ids[(participant as RaceParticipant).participant_id] = true
			var validated := _validate_tick_inputs(p_inputs, known_ids, _gates.size())
			if not bool(validated["ok"]):
				return validated["refusal"]
			var inputs: Dictionary = validated["inputs"]
			var events: Array = []
			var current_tick := _race_ticks
			for participant in _participants:
				var p: RaceParticipant = participant
				if p.status != ParticipantStatus.ACTIVE:
					continue
				if not inputs.has(p.participant_id):
					continue
				var record: Dictionary = inputs[p.participant_id]
				if record.has(TICK_PROGRESS_M):
					p._progress_m = float(record[TICK_PROGRESS_M])
				for gate_index in record.get(TICK_GATE_INDICES, []):
					_process_gate(p, int(gate_index), current_tick, events)
			_race_ticks += 1
			_evaluate_end(events)
			return _ok(events)
	return _refuse(Refusal.INVALID_TRANSITION, "unknown race phase", {"phase": _phase})


func withdraw(p_participant_id: String) -> Dictionary:
	if _phase != Phase.RUNNING:
		return _refuse(
			Refusal.INVALID_TRANSITION,
			"withdrawal is only available while the race is running",
			{"phase": phase_name}
		)
	var participant := _find_participant(p_participant_id)
	if participant == null:
		return _refuse(
			Refusal.UNKNOWN_PARTICIPANT,
			"withdrawal names an unknown participant",
			{"participant_id": p_participant_id}
		)
	if participant.status != ParticipantStatus.ACTIVE:
		return _refuse(
			Refusal.INVALID_TRANSITION,
			"only an active participant can withdraw",
			{"participant_id": p_participant_id, "status": status_name(participant.status)}
		)
	participant._status = ParticipantStatus.WITHDRAWN
	participant._withdrawn_tick = _race_ticks
	participant._dnf_reason = ""
	var events: Array = [
		{
			"type": "withdrawn",
			"participant_id": p_participant_id,
			"tick": _race_ticks,
		}
	]
	_recompute_human_deadline()
	if _min_participating_slots > 0 and _participating_count() < _min_participating_slots:
		for other in _participants:
			if other.status == ParticipantStatus.ACTIVE:
				other._status = ParticipantStatus.UNCLASSIFIED
				other._dnf_reason = "exhibition_ended"
				events.append(
					{
						"type": "unclassified",
						"participant_id": other.participant_id,
						"reason": "exhibition_ended",
					}
				)
		_finish_race("insufficient_participants", events)
		return _ok(events)
	if _active_participants().is_empty():
		_finish_race("all_terminal", events)
	return _ok(events)


func restart() -> Dictionary:
	_phase = Phase.GRID
	_race_ticks = 0
	_countdown_ticks_remaining = _countdown_ticks
	_first_finish_tick = -1
	_last_human_finish_tick = -1
	_deadline_tick = -1
	_deadline_reason = ""
	_end_reason = ""
	_finish_count = 0
	for participant in _participants:
		participant.reset()
	return _ok([{"type": "restarted"}])


# --- Read access -------------------------------------------------------------


func participant(p_participant_id: String) -> RaceParticipant:
	return _find_participant(p_participant_id)


func ranking() -> Array:
	var ranked := _ranked_participants()
	var ids: Array = []
	for participant in ranked:
		ids.append((participant as RaceParticipant).participant_id)
	return ids


func results() -> Dictionary:
	var ranked := _ranked_participants()
	var ranking: Array = []
	var entries: Array = []
	var place := 1
	for participant in ranked:
		var p: RaceParticipant = participant
		ranking.append(p.participant_id)
		entries.append(_result_entry(p, place))
		place += 1

	var finish_count := 0
	var dnf_count := 0
	var withdrawn_count := 0
	var unclassified_count := 0
	for participant in _participants:
		match (participant as RaceParticipant).status:
			ParticipantStatus.FINISHED:
				finish_count += 1
			ParticipantStatus.DNF:
				dnf_count += 1
			ParticipantStatus.WITHDRAWN:
				withdrawn_count += 1
			ParticipantStatus.UNCLASSIFIED:
				unclassified_count += 1

	return {
		"schema": RESULTS_SCHEMA,
		"phase": phase_name,
		"end_reason": _end_reason,
		"race_ticks": _race_ticks,
		"laps": _laps,
		"finish_policy": finish_policy_name,
		"ranking": ranking,
		"entries": entries,
		"finish_count": finish_count,
		"dnf_count": dnf_count,
		"withdrawn_count": withdrawn_count,
		"unclassified_count": unclassified_count,
		"close_finish_pairs": _close_finish_pairs(ranked),
		"exact_tie_groups": _exact_tie_groups(ranked),
		"first_finish_tick": _first_finish_tick,
		"last_human_finish_tick": _last_human_finish_tick,
		"deadline_tick": _deadline_tick,
		"deadline_reason": _deadline_reason,
		"safety_cap_tick": _safety_cap_tick,
	}


func snapshot() -> Dictionary:
	var gate_dicts: Array = []
	for gate in _gates:
		gate_dicts.append((gate as RaceGate).to_dictionary())
	var participant_dicts: Array = []
	for participant in _participants:
		participant_dicts.append((participant as RaceParticipant).to_dictionary())
	return {
		"schema": SNAPSHOT_SCHEMA,
		"phase": _phase,
		"race_ticks": _race_ticks,
		"countdown_ticks": _countdown_ticks,
		"countdown_ticks_remaining": _countdown_ticks_remaining,
		"laps": _laps,
		"tick_rate_hz": _tick_rate_hz,
		"finish_policy": _finish_policy,
		"standard_deadline_ticks": _standard_deadline_ticks,
		"wait_for_humans_deadline_ticks": _wait_for_humans_deadline_ticks,
		"safety_cap_tick": _safety_cap_tick,
		"min_participating_slots": _min_participating_slots,
		"display_time_decimals": _display_time_decimals,
		"lap_length_m": _lap_length_m,
		"closed": _closed,
		"course_id": _course_id,
		"revision": _revision,
		"gates": gate_dicts,
		"participants": participant_dicts,
		"first_finish_tick": _first_finish_tick,
		"last_human_finish_tick": _last_human_finish_tick,
		"deadline_tick": _deadline_tick,
		"deadline_reason": _deadline_reason,
		"end_reason": _end_reason,
		"finish_count": _finish_count,
		"grid_order": _grid_order.duplicate(),
	}


static func refusal_name(p_code: int) -> String:
	if REFUSAL_NAMES.has(p_code):
		return str(REFUSAL_NAMES[p_code])
	return "unknown_code_%d" % p_code


static func phase_name_for(p_phase: int) -> String:
	if PHASE_NAMES.has(p_phase):
		return str(PHASE_NAMES[p_phase])
	return "unknown_phase_%d" % p_phase


static func status_name(p_status: int) -> String:
	if STATUS_NAMES.has(p_status):
		return str(STATUS_NAMES[p_status])
	return "unknown_status_%d" % p_status


static func finish_policy_name_for(p_policy: int) -> String:
	if FINISH_POLICY_NAMES_MAP.has(p_policy):
		return str(FINISH_POLICY_NAMES_MAP[p_policy])
	return "unknown_policy_%d" % p_policy


# --- Tick processing ---------------------------------------------------------


func _process_gate(
	p_participant: RaceParticipant,
	p_gate_index: int,
	p_tick: int,
	p_events: Array
) -> void:
	var expected := p_participant._next_gate_index
	if p_gate_index == expected:
		p_participant._crossed_gates[p_gate_index] = true
		p_participant._next_gate_index = expected + 1
		p_events.append(
			{
				"type": "gate_accepted",
				"participant_id": p_participant._participant_id,
				"gate_index": p_gate_index,
				"tick": p_tick,
			}
		)
		if p_gate_index == _gates.size() - 1:
			_complete_lap(p_participant, p_tick, p_events)
		return
	if p_gate_index < expected:
		var reason := "duplicate" if p_participant._crossed_gates.has(p_gate_index) else "reversed"
		p_participant._gate_refusal_count += 1
		p_events.append(
			{
				"type": "gate_refused",
				"participant_id": p_participant._participant_id,
				"gate_index": p_gate_index,
				"reason": reason,
				"expected_gate_index": expected,
				"tick": p_tick,
			}
		)
		return
	p_participant._gate_refusal_count += 1
	p_events.append(
		{
			"type": "gate_refused",
			"participant_id": p_participant._participant_id,
			"gate_index": p_gate_index,
			"reason": "skipped",
			"expected_gate_index": expected,
			"tick": p_tick,
		}
	)


func _complete_lap(
	p_participant: RaceParticipant,
	p_tick: int,
	p_events: Array
) -> void:
	var lap_ticks := p_tick - p_participant._lap_start_tick
	if lap_ticks < 0:
		lap_ticks = 0
	var lap_us := _ticks_to_microseconds(lap_ticks)
	if _finish_policy == FinishPolicy.FREE_RUN:
		# Keep the ordered gate cycle coherent without retaining an unbounded
		# lap-time history or turning Practice into a timed event.
		p_participant._lap_index += 1
		p_participant._lap_start_tick = p_tick
		p_participant._next_gate_index = 1
		p_participant._crossed_gates = {0: true}
		p_events.append({"type": "lap_completed", "participant_id": p_participant._participant_id,
			"lap_index": p_participant._lap_index, "lap_time_us": lap_us, "tick": p_tick})
		return
	p_participant._lap_times_us.append(lap_us)
	p_participant._lap_index += 1
	if p_participant._lap_index >= _laps:
		p_participant._status = ParticipantStatus.FINISHED
		p_participant._finish_tick = p_tick
		p_participant._finish_time_us = _ticks_to_microseconds(p_tick)
		_finish_count += 1
		p_participant._finish_sequence = _finish_count
		p_events.append(
			{
				"type": "finished",
				"participant_id": p_participant._participant_id,
				"finish_tick": p_tick,
				"finish_time_us": p_participant._finish_time_us,
				"finish_sequence": _finish_count,
			}
		)
		if _first_finish_tick < 0:
			_first_finish_tick = p_tick
			_configure_deadline()
		if p_participant._is_human:
			_last_human_finish_tick = p_tick
			_recompute_human_deadline()
		return
	p_participant._lap_start_tick = p_tick
	p_participant._next_gate_index = 1
	p_participant._crossed_gates = {0: true}
	p_events.append(
		{
			"type": "lap_completed",
			"participant_id": p_participant._participant_id,
			"lap_index": p_participant._lap_index,
			"lap_time_us": lap_us,
			"tick": p_tick,
		}
	)


func _configure_deadline() -> void:
	if _finish_policy in [FinishPolicy.NONE, FinishPolicy.FREE_RUN]:
		_deadline_tick = -1
		_deadline_reason = ""
		return
	if _finish_policy == FinishPolicy.STANDARD:
		_deadline_tick = _first_finish_tick + _standard_deadline_ticks
		_deadline_reason = "standard_deadline"
		return
	if _active_human_count() > 0:
		_deadline_tick = _first_finish_tick + _wait_for_humans_deadline_ticks
	else:
		_deadline_tick = _first_finish_tick + _standard_deadline_ticks
		if _last_human_finish_tick > _deadline_tick:
			_deadline_tick = _last_human_finish_tick
	_deadline_reason = "wait_for_humans_deadline"


func _recompute_human_deadline() -> void:
	if _finish_policy != FinishPolicy.WAIT_FOR_HUMANS:
		return
	if _first_finish_tick < 0:
		return
	if _active_human_count() > 0:
		return
	var base_tick := _first_finish_tick + _standard_deadline_ticks
	if _last_human_finish_tick > base_tick:
		base_tick = _last_human_finish_tick
	_deadline_tick = base_tick
	_deadline_reason = "wait_for_humans_deadline"


func _evaluate_end(p_events: Array) -> void:
	if _phase == Phase.FINISHED:
		return
	if _active_participants().is_empty():
		_finish_race("all_terminal", p_events)
		return
	if _safety_cap_tick >= 0 and _race_ticks >= _safety_cap_tick:
		_dnf_active("safety_cap", p_events)
		_finish_race("safety_cap", p_events)
		return
	if _deadline_tick >= 0 and _race_ticks > _deadline_tick:
		_dnf_active("deadline", p_events)
		var reason := _deadline_reason if _deadline_reason != "" else "deadline"
		_finish_race(reason, p_events)


func _dnf_active(p_reason: String, p_events: Array) -> void:
	for participant in _participants:
		if (participant as RaceParticipant).status == ParticipantStatus.ACTIVE:
			participant._status = ParticipantStatus.DNF
			participant._dnf_reason = p_reason
			p_events.append(
				{
					"type": "dnf",
					"participant_id": participant.participant_id,
					"reason": p_reason,
					"tick": _race_ticks,
				}
			)


func _finish_race(p_reason: String, p_events: Array) -> void:
	if _phase == Phase.FINISHED:
		return
	_phase = Phase.FINISHED
	_end_reason = p_reason
	p_events.append(
		{
			"type": "race_finished",
			"end_reason": p_reason,
			"race_ticks": _race_ticks,
		}
	)


# --- Ranking and results -----------------------------------------------------


func _ranked_participants() -> Array:
	var ranked := _participants.duplicate()
	ranked.sort_custom(_rank_compare)
	return ranked


func _rank_compare(p_a: RaceParticipant, p_b: RaceParticipant) -> bool:
	var a_finished := p_a.status == ParticipantStatus.FINISHED
	var b_finished := p_b.status == ParticipantStatus.FINISHED
	if a_finished and not b_finished:
		return true
	if not a_finished and b_finished:
		return false
	if a_finished and b_finished:
		if p_a.finish_tick != p_b.finish_tick:
			return p_a.finish_tick < p_b.finish_tick
		if p_a.finish_time_us != p_b.finish_time_us:
			return p_a.finish_time_us < p_b.finish_time_us
		return p_a.participant_id < p_b.participant_id
	if p_a.lap_index != p_b.lap_index:
		return p_a.lap_index > p_b.lap_index
	if p_a.next_gate_index != p_b.next_gate_index:
		return p_a.next_gate_index > p_b.next_gate_index
	if not is_equal_approx(p_a.progress_m, p_b.progress_m):
		return p_a.progress_m > p_b.progress_m
	return p_a.participant_id < p_b.participant_id


func _result_entry(p_participant: RaceParticipant, p_place: int) -> Dictionary:
	var display_time: Variant = null
	var finish_time_s: Variant = null
	if p_participant.status == ParticipantStatus.FINISHED:
		display_time = _display_time(p_participant.finish_tick)
		finish_time_s = float(p_participant.finish_time_us) / 1_000_000.0
	return {
		"place": p_place,
		"participant_id": p_participant.participant_id,
		"display_name": p_participant.display_name,
		"is_human": p_participant.is_human,
		"grid_slot": p_participant.grid_slot,
		"status": status_name(p_participant.status),
		"lap_index": p_participant.lap_index,
		"next_gate_index": p_participant.next_gate_index,
		"progress_m": p_participant.progress_m,
		"finish_tick": p_participant.finish_tick,
		"finish_time_us": p_participant.finish_time_us,
		"finish_time_s": finish_time_s,
		"display_time_s": display_time,
		"lap_times_us": p_participant.lap_times_us.duplicate(),
		"dnf_reason": p_participant.dnf_reason,
		"withdrawn_tick": p_participant.withdrawn_tick,
		"gate_refusal_count": p_participant.gate_refusal_count,
	}


func _close_finish_pairs(p_ranked: Array) -> Array:
	var finishers: Array = []
	for participant in p_ranked:
		if (participant as RaceParticipant).status == ParticipantStatus.FINISHED:
			finishers.append(participant)
	var pairs: Array = []
	for index in range(finishers.size()):
		for other in range(index + 1, finishers.size()):
			var a: RaceParticipant = finishers[index]
			var b: RaceParticipant = finishers[other]
			if a.finish_tick == b.finish_tick:
				continue
			if is_equal_approx(_display_time(a.finish_tick), _display_time(b.finish_tick)):
				pairs.append(
					{
						"participant_ids": [a.participant_id, b.participant_id],
						"display_time_s": _display_time(a.finish_tick),
					}
				)
	return pairs


func _exact_tie_groups(p_ranked: Array) -> Array:
	var by_tick: Dictionary = {}
	for participant in p_ranked:
		var p: RaceParticipant = participant
		if p.status != ParticipantStatus.FINISHED:
			continue
		if not by_tick.has(p.finish_tick):
			by_tick[p.finish_tick] = []
		(by_tick[p.finish_tick] as Array).append(p.participant_id)
	var groups: Array = []
	var ticks: Array = []
	for tick in by_tick:
		ticks.append(int(tick))
	ticks.sort()
	for tick in ticks:
		var ids: Array = (by_tick[tick] as Array).duplicate()
		ids.sort()
		if ids.size() > 1:
			groups.append({"finish_tick": tick, "participant_ids": ids})
	return groups


func _display_time(p_tick: int) -> float:
	var scale := pow(10.0, float(_display_time_decimals))
	return roundf(float(p_tick) / _tick_rate_hz * scale) / scale


# --- Counts and lookups ------------------------------------------------------


func _active_participants() -> Array:
	var active: Array = []
	for participant in _participants:
		if (participant as RaceParticipant).status == ParticipantStatus.ACTIVE:
			active.append(participant)
	return active


func _active_human_count() -> int:
	var count := 0
	for participant in _participants:
		if (participant as RaceParticipant).is_human \
				and (participant as RaceParticipant).status == ParticipantStatus.ACTIVE:
			count += 1
	return count


func _participating_count() -> int:
	var count := 0
	for participant in _participants:
		var status := (participant as RaceParticipant).status
		if status == ParticipantStatus.ACTIVE or status == ParticipantStatus.FINISHED:
			count += 1
	return count


func _find_participant(p_participant_id: String) -> RaceParticipant:
	for participant in _participants:
		if (participant as RaceParticipant).participant_id == p_participant_id:
			return participant
	return null


func _ticks_to_microseconds(p_ticks: int) -> int:
	if p_ticks <= 0:
		return 0
	return int(roundi(float(p_ticks) * 1_000_000.0 / _tick_rate_hz))


# --- Validation and normalization --------------------------------------------


static func _resolve_input(p_input: Variant) -> Dictionary:
	var lap_length := 0.0
	var closed := false
	var course_id := ""
	var revision := ""
	var raw_gates: Array = []

	if typeof(p_input) == TYPE_OBJECT and p_input is CourseProgress.Progress:
		var progress: CourseProgress.Progress = p_input
		lap_length = float(progress.lap_length_m)
		closed = progress.closed
		course_id = progress.course_id
		revision = progress.revision
		raw_gates = progress.gates
	elif typeof(p_input) == TYPE_DICTIONARY:
		var raw: Dictionary = p_input
		for key in raw:
			if not INPUT_KEYS.has(key):
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_PROGRESS,
						"unknown race-state input key '%s'" % str(key),
						{"unknown_key": str(key), "allowed_keys": INPUT_KEYS.duplicate()}
					),
				}
		if not raw.has(INPUT_LAP_LENGTH_M):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PROGRESS,
					"race-state input is missing lap_length_m",
					{"missing_key": INPUT_LAP_LENGTH_M}
				),
			}
		if not raw.has(INPUT_GATES):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PROGRESS,
					"race-state input is missing gates",
					{"missing_key": INPUT_GATES}
				),
			}
		if not _is_finite_number(raw[INPUT_LAP_LENGTH_M]) or float(raw[INPUT_LAP_LENGTH_M]) <= 0.0:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PROGRESS,
					"lap_length_m must be positive and finite",
					{"received": str(raw[INPUT_LAP_LENGTH_M])}
				),
			}
		lap_length = float(raw[INPUT_LAP_LENGTH_M])
		if raw.has(INPUT_CLOSED) and typeof(raw[INPUT_CLOSED]) != TYPE_BOOL:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PROGRESS,
					"closed must be a boolean",
					{"received": str(raw[INPUT_CLOSED])}
				),
			}
		if raw.has(INPUT_COURSE_ID) and typeof(raw[INPUT_COURSE_ID]) != TYPE_STRING:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PROGRESS,
					"course_id must be a string",
					{"received": str(raw[INPUT_COURSE_ID])}
				),
			}
		if raw.has(INPUT_REVISION) and typeof(raw[INPUT_REVISION]) != TYPE_STRING:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PROGRESS,
					"revision must be a string",
					{"received": str(raw[INPUT_REVISION])}
				),
			}
		closed = bool(raw.get(INPUT_CLOSED, false))
		course_id = str(raw.get(INPUT_COURSE_ID, ""))
		revision = str(raw.get(INPUT_REVISION, ""))
		if typeof(raw[INPUT_GATES]) != TYPE_ARRAY:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_GATES,
					"gates must be an array of ordered gate records",
					{"received_type": type_string(typeof(raw[INPUT_GATES]))}
				),
			}
		raw_gates = raw[INPUT_GATES]
	else:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_INPUT,
				"race-state input must be a CourseProgress.Progress or the documented equivalent dictionary",
				{"received_type": type_string(typeof(p_input))}
			),
		}

	if not is_finite(lap_length) or lap_length <= 0.0:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_PROGRESS,
				"lap_length_m must be positive and finite",
				{"lap_length_m": lap_length}
			),
		}
	if raw_gates.size() < MIN_GATES:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_GATES,
				"a race needs at least a start and a finish gate",
				{"gate_count": raw_gates.size()}
			),
		}
	if raw_gates.size() > MAX_GATES:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_GATES,
				"the gate list is too long",
				{"gate_count": raw_gates.size(), "maximum": MAX_GATES}
			),
		}

	var gates: Array = []
	for index in range(raw_gates.size()):
		var raw_gate: Variant = raw_gates[index]
		var station := 0.0
		var role := ""
		var gate_index := index
		var seam := false
		if typeof(raw_gate) == TYPE_OBJECT and raw_gate is CourseProgress.Gate:
			var gate: CourseProgress.Gate = raw_gate
			if not _is_finite_number(gate.station_s):
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_GATES,
						"course-progress gate station is not finite",
						{"gate_index": index}
					),
				}
			station = float(gate.station_s)
			role = gate.role
			gate_index = gate.gate_index
			seam = gate.seam
		elif typeof(raw_gate) == TYPE_DICTIONARY:
			var gate_dict: Dictionary = raw_gate
			for key in gate_dict:
				if not GATE_KEYS.has(key):
					return {
						"ok": false,
						"refusal": _refuse(
							Refusal.BAD_GATES,
							"unknown gate key '%s'" % str(key),
							{"gate_index": index, "unknown_key": str(key)}
						),
					}
			if not gate_dict.has(GATE_STATION_S):
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_GATES,
						"gate is missing station_s",
						{"gate_index": index}
					),
				}
			if not _is_finite_number(gate_dict[GATE_STATION_S]):
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_GATES,
						"gate station is not finite",
						{"gate_index": index, "received": str(gate_dict[GATE_STATION_S])}
					),
				}
			station = float(gate_dict[GATE_STATION_S])
			if gate_dict.has(GATE_ROLE):
				if typeof(gate_dict[GATE_ROLE]) != TYPE_STRING:
					return {
						"ok": false,
						"refusal": _refuse(
							Refusal.BAD_GATES,
							"gate role must be a string",
							{"gate_index": index}
						),
					}
				role = str(gate_dict[GATE_ROLE])
			if gate_dict.has(GATE_INDEX):
				if typeof(gate_dict[GATE_INDEX]) != TYPE_INT:
					return {
						"ok": false,
						"refusal": _refuse(
							Refusal.BAD_GATES,
							"gate_index must be an integer",
							{"gate_index": index}
						),
					}
				gate_index = int(gate_dict[GATE_INDEX])
			if gate_dict.has(GATE_SEAM):
				if typeof(gate_dict[GATE_SEAM]) != TYPE_BOOL:
					return {
						"ok": false,
						"refusal": _refuse(
							Refusal.BAD_GATES,
							"gate seam must be a boolean",
							{"gate_index": index}
						),
					}
				seam = bool(gate_dict[GATE_SEAM])
		else:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_GATES,
					"gate must be a CourseProgress.Gate or a gate dictionary",
					{"gate_index": index, "received_type": type_string(typeof(raw_gate))}
				),
			}
		if gate_index != index:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_GATES,
					"gate_index does not match the ordered gate position",
					{"position": index, "gate_index": gate_index}
				),
			}
		var derived_role := _derived_gate_role(index, raw_gates.size())
		if role.is_empty():
			role = derived_role
		elif role != derived_role:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_GATES,
					"gate role does not match its ordered position",
					{"gate_index": index, "role": role, "expected_role": derived_role}
				),
			}
		gates.append(RaceGate.make(index, station, role, seam))

	var gate_error := _validate_gate_objects(gates, lap_length)
	if not gate_error.is_empty():
		return {"ok": false, "refusal": gate_error}
	return {
		"ok": true,
		"gates": gates,
		"lap_length_m": lap_length,
		"closed": closed,
		"course_id": course_id,
		"revision": revision,
	}


static func _validate_gate_objects(p_gates: Array, p_lap_length_m: float) -> Dictionary:
	if p_gates.size() < MIN_GATES or p_gates.size() > MAX_GATES:
		return _refuse(
			Refusal.BAD_GATES,
			"gate count is outside the permitted range",
			{"gate_count": p_gates.size()}
		)
	var previous_station := -INF
	for index in range(p_gates.size()):
		var gate: RaceGate = p_gates[index]
		if gate.gate_index != index:
			return _refuse(
				Refusal.BAD_GATES,
				"gate_index does not match the ordered gate position",
				{"position": index, "gate_index": gate.gate_index}
			)
		if not is_finite(gate.station_s):
			return _refuse(
				Refusal.BAD_GATES,
				"gate station is not finite",
				{"gate_index": index}
			)
		if index == 0:
			if absf(gate.station_s) > GATE_STATION_TOLERANCE_M:
				return _refuse(
					Refusal.BAD_GATES,
					"the first gate must be the start line at station 0",
					{"station_s": gate.station_s}
				)
		elif index == p_gates.size() - 1:
			if absf(gate.station_s - p_lap_length_m) > GATE_STATION_TOLERANCE_M:
				return _refuse(
					Refusal.BAD_GATES,
					"the last gate must be the finish line at lap_length_m",
					{"station_s": gate.station_s, "lap_length_m": p_lap_length_m}
				)
		if index > 0:
			if absf(gate.station_s - previous_station) <= GATE_DUPLICATE_TOLERANCE_M:
				return _refuse(
					Refusal.BAD_GATES,
					"gate stations contain a duplicate station",
					{"gate_index": index, "station_s": gate.station_s}
				)
			if gate.station_s <= previous_station:
				return _refuse(
					Refusal.BAD_GATES,
					"gate stations are not strictly increasing",
					{"gate_index": index, "station_s": gate.station_s, "previous_s": previous_station}
				)
		var derived_role := _derived_gate_role(index, p_gates.size())
		if gate.role != derived_role:
			return _refuse(
				Refusal.BAD_GATES,
				"gate role does not match its ordered position",
				{"gate_index": index, "role": gate.role, "expected_role": derived_role}
			)
		previous_station = gate.station_s
	return {}


static func _derived_gate_role(p_index: int, p_gate_count: int) -> String:
	if p_index == 0:
		return ROLE_START
	if p_index == p_gate_count - 1:
		return ROLE_FINISH
	return ROLE_CHECKPOINT


static func _resolve_options(p_options: Variant) -> Dictionary:
	if typeof(p_options) != TYPE_DICTIONARY:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_OPTIONS,
				"options must be a dictionary with only documented keys",
				{"received_type": type_string(typeof(p_options))}
			),
		}
	var raw: Dictionary = p_options
	for key in raw:
		if not OPTION_KEYS.has(key):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"unknown option '%s'" % str(key),
					{"unknown_key": str(key), "allowed_keys": OPTION_KEYS.duplicate()}
				),
			}

	var laps := DEFAULT_LAPS
	if raw.has(OPTION_LAPS):
		if typeof(raw[OPTION_LAPS]) != TYPE_INT:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"laps must be an integer",
					{"received": str(raw[OPTION_LAPS])}
				),
			}
		laps = int(raw[OPTION_LAPS])
		if laps < MIN_LAPS or laps > MAX_LAPS:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"laps is outside the permitted range",
					{"received": laps, "minimum": MIN_LAPS, "maximum": MAX_LAPS}
				),
			}

	var tick_rate := DEFAULT_TICK_RATE_HZ
	if raw.has(OPTION_TICK_RATE_HZ):
		var rate := _read_bounded_number(
			raw[OPTION_TICK_RATE_HZ], OPTION_TICK_RATE_HZ, MIN_TICK_RATE_HZ, MAX_TICK_RATE_HZ
		)
		if not bool(rate["ok"]):
			return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, str(rate["error"]), {"received": str(raw[OPTION_TICK_RATE_HZ])})}
		tick_rate = float(rate["value"])

	var countdown_seconds := DEFAULT_COUNTDOWN_SECONDS
	if raw.has(OPTION_COUNTDOWN_SECONDS):
		var countdown := _read_bounded_number(raw[OPTION_COUNTDOWN_SECONDS], OPTION_COUNTDOWN_SECONDS, 0.0, MAX_DEADLINE_SECONDS)
		if not bool(countdown["ok"]):
			return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, str(countdown["error"]), {"received": str(raw[OPTION_COUNTDOWN_SECONDS])})}
		countdown_seconds = float(countdown["value"])

	var finish_policy := FinishPolicy.STANDARD
	if raw.has(OPTION_FINISH_POLICY):
		var policy_result := _resolve_finish_policy(raw[OPTION_FINISH_POLICY])
		if not bool(policy_result["ok"]):
			return {"ok": false, "refusal": policy_result["refusal"]}
		finish_policy = int(policy_result["policy"])

	var standard_deadline_seconds := DEFAULT_STANDARD_DEADLINE_SECONDS
	if raw.has(OPTION_STANDARD_DEADLINE_SECONDS):
		var standard := _read_bounded_number(
			raw[OPTION_STANDARD_DEADLINE_SECONDS], OPTION_STANDARD_DEADLINE_SECONDS,
			0.0, MAX_DEADLINE_SECONDS
		)
		if not bool(standard["ok"]):
			return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, str(standard["error"]), {"received": str(raw[OPTION_STANDARD_DEADLINE_SECONDS])})}
		standard_deadline_seconds = float(standard["value"])

	var wait_for_humans_deadline_seconds := DEFAULT_WAIT_FOR_HUMANS_DEADLINE_SECONDS
	if raw.has(OPTION_WAIT_FOR_HUMANS_DEADLINE_SECONDS):
		var wait := _read_bounded_number(
			raw[OPTION_WAIT_FOR_HUMANS_DEADLINE_SECONDS], OPTION_WAIT_FOR_HUMANS_DEADLINE_SECONDS,
			0.0, MAX_DEADLINE_SECONDS
		)
		if not bool(wait["ok"]):
			return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, str(wait["error"]), {"received": str(raw[OPTION_WAIT_FOR_HUMANS_DEADLINE_SECONDS])})}
		wait_for_humans_deadline_seconds = float(wait["value"])

	var safety_cap_seconds := DEFAULT_SAFETY_CAP_SECONDS
	if raw.has(OPTION_REFERENCE_EVENT_SECONDS):
		var reference := _read_bounded_number(
			raw[OPTION_REFERENCE_EVENT_SECONDS], OPTION_REFERENCE_EVENT_SECONDS,
			0.0, MAX_DEADLINE_SECONDS
		)
		if not bool(reference["ok"]):
			return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, str(reference["error"]), {"received": str(raw[OPTION_REFERENCE_EVENT_SECONDS])})}
		safety_cap_seconds = maxf(DEFAULT_SAFETY_CAP_SECONDS, 3.0 * float(reference["value"]))
	var safety_cap_tick := _seconds_to_ticks(safety_cap_seconds, tick_rate)
	if raw.has(OPTION_SAFETY_CAP_SECONDS):
		if raw[OPTION_SAFETY_CAP_SECONDS] == null:
			safety_cap_tick = -1
		else:
			var cap := _read_bounded_number(raw[OPTION_SAFETY_CAP_SECONDS], OPTION_SAFETY_CAP_SECONDS, 0.0, MAX_DEADLINE_SECONDS)
			if not bool(cap["ok"]):
				return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, str(cap["error"]), {"received": str(raw[OPTION_SAFETY_CAP_SECONDS])})}
			safety_cap_tick = _seconds_to_ticks(float(cap["value"]), tick_rate)
	if finish_policy == FinishPolicy.FREE_RUN:
		safety_cap_tick = -1

	var min_participating_slots := 0
	if raw.has(OPTION_MIN_PARTICIPATING_SLOTS):
		if typeof(raw[OPTION_MIN_PARTICIPATING_SLOTS]) != TYPE_INT:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"min_participating_slots must be an integer",
					{"received": str(raw[OPTION_MIN_PARTICIPATING_SLOTS])}
				),
			}
		min_participating_slots = int(raw[OPTION_MIN_PARTICIPATING_SLOTS])
		if min_participating_slots < 0 or min_participating_slots > MAX_PARTICIPANTS:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"min_participating_slots is outside the permitted range",
					{"received": min_participating_slots, "maximum": MAX_PARTICIPANTS}
				),
			}

	var display_time_decimals := DEFAULT_DISPLAY_TIME_DECIMALS
	if raw.has(OPTION_DISPLAY_TIME_DECIMALS):
		if typeof(raw[OPTION_DISPLAY_TIME_DECIMALS]) != TYPE_INT:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"display_time_decimals must be an integer",
					{"received": str(raw[OPTION_DISPLAY_TIME_DECIMALS])}
				),
			}
		display_time_decimals = int(raw[OPTION_DISPLAY_TIME_DECIMALS])
		if display_time_decimals < 0 or display_time_decimals > MAX_DISPLAY_TIME_DECIMALS:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"display_time_decimals is outside the permitted range",
					{"received": display_time_decimals, "maximum": MAX_DISPLAY_TIME_DECIMALS}
				),
			}

	return {
		"ok": true,
		"options": {
			OPTION_LAPS: laps,
			OPTION_TICK_RATE_HZ: tick_rate,
			"countdown_ticks": _seconds_to_ticks(countdown_seconds, tick_rate),
			"finish_policy": finish_policy,
			"standard_deadline_ticks": _seconds_to_ticks(standard_deadline_seconds, tick_rate),
			"wait_for_humans_deadline_ticks": _seconds_to_ticks(wait_for_humans_deadline_seconds, tick_rate),
			"safety_cap_tick": safety_cap_tick,
			OPTION_MIN_PARTICIPATING_SLOTS: min_participating_slots,
			OPTION_DISPLAY_TIME_DECIMALS: display_time_decimals,
		},
	}


static func _resolve_finish_policy(p_value: Variant) -> Dictionary:
	if typeof(p_value) == TYPE_INT:
		if FINISH_POLICY_NAMES_MAP.has(int(p_value)):
			return {"ok": true, "policy": int(p_value)}
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_OPTIONS,
				"finish_policy integer is unknown",
				{"received": int(p_value)}
			),
		}
	if typeof(p_value) == TYPE_STRING:
		var name := str(p_value)
		for policy in FINISH_POLICY_NAMES_MAP:
			if str(FINISH_POLICY_NAMES_MAP[policy]) == name:
				return {"ok": true, "policy": int(policy)}
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_OPTIONS,
				"finish_policy name is unknown",
				{"received": name, "allowed": [FINISH_POLICY_STANDARD, FINISH_POLICY_WAIT_FOR_HUMANS, FINISH_POLICY_NONE]}
			),
		}
	return {
		"ok": false,
		"refusal": _refuse(
			Refusal.BAD_OPTIONS,
			"finish_policy must be a string or integer",
			{"received_type": type_string(typeof(p_value))}
		),
	}


static func _resolve_participants(p_participants: Variant) -> Dictionary:
	if typeof(p_participants) != TYPE_ARRAY:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_PARTICIPANTS,
				"participants must be an array of roster dictionaries",
				{"received_type": type_string(typeof(p_participants))}
			),
		}
	var raw: Array = p_participants
	if raw.size() < MIN_PARTICIPANTS or raw.size() > MAX_PARTICIPANTS:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_PARTICIPANTS,
				"participant count is outside the permitted range",
				{"participant_count": raw.size(), "minimum": MIN_PARTICIPANTS, "maximum": MAX_PARTICIPANTS}
			),
		}
	var seen_ids := {}
	var seen_slots := {}
	var participants: Array = []
	for index in range(raw.size()):
		var entry: Variant = raw[index]
		if typeof(entry) != TYPE_DICTIONARY:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PARTICIPANTS,
					"participant must be a dictionary",
					{"index": index, "received_type": type_string(typeof(entry))}
				),
			}
		var entry_dict: Dictionary = entry
		for key in entry_dict:
			if not PARTICIPANT_KEYS.has(key):
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_PARTICIPANTS,
						"unknown participant key '%s'" % str(key),
						{"index": index, "unknown_key": str(key)}
					),
				}
		if not entry_dict.has(PARTICIPANT_ID):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PARTICIPANTS,
					"participant is missing participant_id",
					{"index": index}
				),
			}
		if typeof(entry_dict[PARTICIPANT_ID]) != TYPE_STRING or str(entry_dict[PARTICIPANT_ID]).is_empty():
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PARTICIPANTS,
					"participant_id must be a non-empty string",
					{"index": index, "received": str(entry_dict[PARTICIPANT_ID])}
				),
			}
		var participant_id := str(entry_dict[PARTICIPANT_ID])
		if seen_ids.has(participant_id):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_PARTICIPANTS,
					"participant_id is duplicated",
					{"participant_id": participant_id}
				),
			}
		seen_ids[participant_id] = true

		var display_name := participant_id
		if entry_dict.has(DISPLAY_NAME):
			if typeof(entry_dict[DISPLAY_NAME]) != TYPE_STRING:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_PARTICIPANTS,
						"display_name must be a string",
						{"participant_id": participant_id}
					),
				}
			display_name = str(entry_dict[DISPLAY_NAME])

		var is_human := false
		if entry_dict.has(IS_HUMAN):
			if typeof(entry_dict[IS_HUMAN]) != TYPE_BOOL:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_PARTICIPANTS,
						"is_human must be a boolean",
						{"participant_id": participant_id}
					),
				}
			is_human = bool(entry_dict[IS_HUMAN])

		var grid_slot := index
		if entry_dict.has(GRID_SLOT):
			if typeof(entry_dict[GRID_SLOT]) != TYPE_INT:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_PARTICIPANTS,
						"grid_slot must be an integer",
						{"participant_id": participant_id}
					),
				}
			grid_slot = int(entry_dict[GRID_SLOT])
			if grid_slot < 0:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_PARTICIPANTS,
						"grid_slot must be non-negative",
						{"participant_id": participant_id, "grid_slot": grid_slot}
					),
				}
			if seen_slots.has(grid_slot):
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_PARTICIPANTS,
						"grid_slot is duplicated",
						{"participant_id": participant_id, "grid_slot": grid_slot}
					),
				}
			seen_slots[grid_slot] = true

		participants.append(
			RaceParticipant.make(participant_id, display_name, is_human, grid_slot)
		)
	participants.sort_custom(_participant_order_compare)
	return {"ok": true, "participants": participants}


static func _participant_order_compare(p_a: RaceParticipant, p_b: RaceParticipant) -> bool:
	if p_a.grid_slot != p_b.grid_slot:
		return p_a.grid_slot < p_b.grid_slot
	return p_a.participant_id < p_b.participant_id


static func _validate_tick_inputs(
	p_inputs: Variant,
	p_known_ids: Dictionary,
	p_gate_count: int
) -> Dictionary:
	if p_inputs == null:
		return {"ok": true, "inputs": {}}
	if typeof(p_inputs) != TYPE_DICTIONARY:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_TICK,
				"tick inputs must be a dictionary keyed by participant id",
				{"received_type": type_string(typeof(p_inputs))}
			),
		}
	var normalized: Dictionary = {}
	for key in p_inputs:
		if typeof(key) != TYPE_STRING:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_TICK,
					"tick input keys must be participant id strings",
					{"received_type": type_string(typeof(key))}
				),
			}
		var participant_id := str(key)
		if not p_known_ids.has(participant_id):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.UNKNOWN_PARTICIPANT,
					"tick input names an unknown participant",
					{"participant_id": participant_id}
				),
			}
		var record: Variant = p_inputs[key]
		if typeof(record) != TYPE_DICTIONARY:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_TICK,
					"participant tick input must be a dictionary",
					{"participant_id": participant_id}
				),
			}
		for field in record:
			if field != TICK_PROGRESS_M and field != TICK_GATE_INDICES:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_TICK,
						"unknown participant tick field '%s'" % str(field),
						{"participant_id": participant_id, "unknown_field": str(field)}
					),
				}
		var out: Dictionary = {}
		if record.has(TICK_PROGRESS_M):
			var progress: Variant = record[TICK_PROGRESS_M]
			if not _is_finite_number(progress) or float(progress) < 0.0:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_TICK,
						"progress_m must be a finite non-negative number",
						{"participant_id": participant_id, "received": str(progress)}
					),
				}
			out[TICK_PROGRESS_M] = float(progress)
		if record.has(TICK_GATE_INDICES):
			var raw_indices: Variant = record[TICK_GATE_INDICES]
			if typeof(raw_indices) != TYPE_ARRAY:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_TICK,
						"gate_indices must be an array of integers",
						{"participant_id": participant_id}
					),
				}
			var indices: Array = []
			for value in raw_indices:
				if typeof(value) != TYPE_INT:
					return {
						"ok": false,
						"refusal": _refuse(
							Refusal.BAD_TICK,
							"gate indices must be integers",
							{"participant_id": participant_id, "received": str(value)}
						),
					}
				var gate_index := int(value)
				if gate_index < 0 or gate_index >= p_gate_count:
					return {
						"ok": false,
						"refusal": _refuse(
							Refusal.BAD_TICK,
							"gate index is outside the gate list",
							{
								"participant_id": participant_id,
								"gate_index": gate_index,
								"gate_count": p_gate_count,
							}
						),
					}
				indices.append(gate_index)
			out[TICK_GATE_INDICES] = indices
		normalized[participant_id] = out
	return {"ok": true, "inputs": normalized}


func _validate_invariants() -> Dictionary:
	if _laps < MIN_LAPS or _laps > MAX_LAPS:
		return _refuse(Refusal.BAD_SNAPSHOT, "snapshot laps is outside the permitted range", {"laps": _laps})
	if _phase == Phase.FINISHED and _end_reason.is_empty():
		return _refuse(Refusal.BAD_SNAPSHOT, "a finished snapshot carries no end reason", {})
	if _race_ticks < 0:
		return _refuse(Refusal.BAD_SNAPSHOT, "snapshot race ticks is negative", {})
	if _countdown_ticks_remaining < 0 or _countdown_ticks_remaining > _countdown_ticks:
		return _refuse(Refusal.BAD_SNAPSHOT, "snapshot countdown remainder is invalid", {})
	if _finish_count < 0:
		return _refuse(Refusal.BAD_SNAPSHOT, "snapshot finish count is negative", {})
	for participant in _participants:
		var p: RaceParticipant = participant
		if p.lap_index < 0 or (_finish_policy != FinishPolicy.FREE_RUN and p.lap_index > _laps):
			return _refuse(
				Refusal.BAD_SNAPSHOT,
				"snapshot lap index is outside the permitted range",
				{"participant_id": p.participant_id, "lap_index": p.lap_index}
			)
		var maximum_next_gate := _gates.size() - 1
		if p.status == ParticipantStatus.FINISHED:
			maximum_next_gate = _gates.size()
		if p.next_gate_index < 1 or p.next_gate_index > maximum_next_gate:
			return _refuse(
				Refusal.BAD_SNAPSHOT,
				"snapshot next gate index is outside the permitted range",
				{"participant_id": p.participant_id, "next_gate_index": p.next_gate_index}
			)
		if p.status == ParticipantStatus.FINISHED:
			if p.finish_tick < 0 or p.finish_time_us < 0:
				return _refuse(
					Refusal.BAD_SNAPSHOT,
					"a finished participant carries no finish time",
					{"participant_id": p.participant_id}
				)
			if p.lap_index != _laps:
				return _refuse(
					Refusal.BAD_SNAPSHOT,
					"a finished participant has not completed every lap",
					{"participant_id": p.participant_id, "lap_index": p.lap_index, "laps": _laps}
				)
		elif p.finish_tick >= 0:
			return _refuse(
				Refusal.BAD_SNAPSHOT,
				"a non-finished participant carries a finish time",
				{"participant_id": p.participant_id}
			)
		if p.status == ParticipantStatus.DNF and p.dnf_reason.is_empty():
			return _refuse(
				Refusal.BAD_SNAPSHOT,
				"a DNF participant carries no DNF reason",
				{"participant_id": p.participant_id}
			)
	var finished_count := 0
	var first_finish := -1
	for participant in _participants:
		var p: RaceParticipant = participant
		if p.status == ParticipantStatus.FINISHED:
			finished_count += 1
			if first_finish < 0 or p.finish_tick < first_finish:
				first_finish = p.finish_tick
	if _finish_count != finished_count:
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot finish count does not match its finishers",
			{"finish_count": _finish_count, "finished_count": finished_count}
		)
	if _first_finish_tick != first_finish:
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot first finish tick does not match its finishers",
			{"first_finish_tick": _first_finish_tick, "earliest_finish_tick": first_finish}
		)
	if _deadline_tick >= 0 and _deadline_reason.is_empty():
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot carries a deadline without a deadline reason",
			{}
		)
	var grid_ids := {}
	for participant in _participants:
		grid_ids[(participant as RaceParticipant).participant_id] = true
	if _grid_order.size() != _participants.size():
		return _refuse(
			Refusal.BAD_SNAPSHOT,
			"snapshot grid order does not match the participant count",
			{"grid_order_size": _grid_order.size(), "participant_count": _participants.size()}
		)
	for value in _grid_order:
		if not grid_ids.has(str(value)):
			return _refuse(
				Refusal.BAD_SNAPSHOT,
				"snapshot grid order names an unknown participant",
				{"participant_id": str(value)}
			)
	return {}


# --- Small utilities ----------------------------------------------------------


static func _seconds_to_ticks(p_seconds: float, p_tick_rate_hz: float) -> int:
	if p_seconds <= 0.0:
		return 0
	return int(roundi(p_seconds * p_tick_rate_hz))


static func _read_bounded_number(
	p_value: Variant,
	p_label: String,
	p_minimum: float,
	p_maximum: float
) -> Dictionary:
	if not _is_finite_number(p_value):
		return {"ok": false, "error": "%s must be a finite number" % p_label}
	var value := float(p_value)
	if value < p_minimum or value > p_maximum:
		return {
			"ok": false,
			"error": "%s is outside the permitted range" % p_label,
		}
	return {"ok": true, "value": value}


static func _is_finite_number(p_value: Variant) -> bool:
	if typeof(p_value) != TYPE_FLOAT and typeof(p_value) != TYPE_INT:
		return false
	return is_finite(float(p_value))


static func _ok(p_events: Array) -> Dictionary:
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": {},
		"events": p_events.duplicate(),
	}


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"state": null,
	}
