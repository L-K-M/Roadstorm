class_name RaceRules
extends RefCounted

const CourseProgress := preload("res://src/course/course_progress.gd")
const CarState := preload("res://src/simulation/car_state.gd")
const RaceState := preload("res://src/race/race_state.gd")

## Pure, deterministic race-rule decisions for the M4.4 rules slice.
##
## This component consumes a committed `CourseProgress.Progress` (or the
## documented equivalent dictionary), a committed `RaceState` (or the
## documented phase/progress dictionary) and one committed `CarState` per
## participant. It produces wrong-way warnings, stuck detection, shortcut
## refusal/penalty decisions and respawn-immunity state. It owns no scene,
## body, physics server, clock, RNG, file or network, and it never writes the
## authoritative car or race state: every decision is a returned record.
##
## Tick model. The caller advances the rules one logical tick at a time with
## `advance_tick`, supplying the committed state for that tick and the tick
## duration. The rules keep only their own derived per-car state (progress
## history, evidence accumulators, off-corridor state, immunity timer and a
## latched shortcut refusal). The same initial state and the same input
## sequence always produce the same decision sequence.
##
## Coordinate policy. `CarState` is a road-plane record: x is lateral right,
## y is longitudinal forward. Course frames are Godot world axes with +Y up
## and world forward -Z. A course axis therefore projects into the CarState
## road plane as `(axis.x, -axis.z)`, matching the fixed body-lab mapping
## (CarState x -> world +X, CarState y -> world -Z). The local route forward
## and right vectors are the nearest committed frame's axes under that
## projection. A banked or tightly curved course can rotate the support plane
## relative to the route frame; that residual is a documented limitation of a
## 2D record, not a hidden heuristic.
##
## Wrong way. A car is wrong-way evidence when it is grounded, moving at or
## above `wrong_way_min_speed_m_s`, facing at or beyond
## `wrong_way_heading_cos_threshold` away from the local route forward, and its
## committed total progress is decreasing. Evidence accumulates travel
## distance and time; the warning activates once either threshold is reached
## and clears only after forward travel or a quiet interval, so a stationary
## or lateral car is never flagged. Grid and countdown phases are excluded.
##
## Stuck. While running, a grounded car is a stuck candidate when its speed is
## at or below `stuck_max_speed_m_s` and its progress is not advancing beyond
## `stuck_max_progress_delta_m`. The candidate timer must hold for
## `stuck_time_s`; a moving interval must hold for `stuck_clear_time_s`
## before the accumulated time is discarded. Grid/countdown cars and airborne
## cars are excluded.
##
## Shortcut protection. The ordered gate stations and reset anchors produce a
## deterministic ladder. A committed progress beyond the next required gate
## without that gate accepted is a missed gate: a warning beyond
## `missed_gate_warning_m` (10 m by default), a reset refusal beyond
## `missed_gate_reset_m` (30 m) or `missed_gate_reset_s` (2 s), matching
## docs/GAME_DESIGN.md. A single-tick progress jump beyond
## `shortcut_max_jump_m` is a `progress_jump` refusal. Leaving the road
## corridor and re-entering ahead of the leaving point is an
## `off_corridor_reentry` refusal; remaining off-corridor beyond
## `off_corridor_reset_s` is an `off_corridor_timeout` refusal. A reset refusal
## latches until `clear_shortcut()` or a respawn, and names the reset anchor at
## or behind the relevant legal progress.
##
## Respawn immunity. `note_respawn()` or a per-tick `respawned` flag starts a
## per-car timer (1.5 s by default, docs/GAME_DESIGN.md). The timer decays by
## exactly the supplied tick duration each tick. `is_immune()` is true while
## the timer is above `immunity_epsilon_s`. The component never writes
## `CarState.contact_immunity_s`; that seam stays owned by the integrator.
##
## Output policy. `build()` and `advance_tick()` return a result dictionary
## with `ok`, `code`, `code_name`, `error`, `diagnostic` and, on success, the
## `rules` object or `decisions`. Every refusal is atomic: a bad course,
## options, race input or car record mutates no rule state.

const DECISION_SCHEMA := "roadstorm.race_rules.decision.v1"
const RESULT_SCHEMA := "roadstorm.race_rules.result.v1"


const DEFAULT_TICK_RATE_HZ := 60.0
const DEFAULT_IMMUNITY_S := 1.5
const DEFAULT_IMMUNITY_EPSILON_S := 1.0e-6

const DEFAULT_WRONG_WAY_MIN_SPEED_M_S := 1.0
const DEFAULT_WRONG_WAY_HEADING_COS_THRESHOLD := -0.5
const DEFAULT_WRONG_WAY_PROGRESS_EPSILON_M := 1.0e-4
const DEFAULT_WRONG_WAY_DISTANCE_M := 5.0
const DEFAULT_WRONG_WAY_TIME_S := 1.0
const DEFAULT_WRONG_WAY_CLEAR_DISTANCE_M := 2.0
const DEFAULT_WRONG_WAY_CLEAR_TIME_S := 0.5

const DEFAULT_STUCK_MAX_SPEED_M_S := 0.5
const DEFAULT_STUCK_MAX_PROGRESS_DELTA_M := 0.05
const DEFAULT_STUCK_TIME_S := 3.0
const DEFAULT_STUCK_CLEAR_TIME_S := 0.5

const DEFAULT_SHORTCUT_MAX_JUMP_M := 10.0
const DEFAULT_MISSED_GATE_TOLERANCE_M := 0.5
const DEFAULT_MISSED_GATE_WARNING_M := 10.0
const DEFAULT_MISSED_GATE_RESET_M := 30.0
const DEFAULT_MISSED_GATE_RESET_S := 2.0
const DEFAULT_OFF_CORRIDOR_MIN_GAIN_M := 2.0
const DEFAULT_OFF_CORRIDOR_RESET_S := 2.0
const DEFAULT_OFF_CORRIDOR_HYSTERESIS_M := 0.5
const DEFAULT_CORRIDOR_RUNOFF_M := 0.0

const PROGRESS_TOLERANCE_M := 1.0e-3
const STATION_TOLERANCE_M := 1.0e-6
## Absorbs repeated float addition at an exact time threshold (for example
## 180 ticks of 1/60 s summing to 2.99999999999999). Distance thresholds are
## not compared through this epsilon because their additions are exact at the
## lab scale.
const TIME_THRESHOLD_EPSILON_S := 1.0e-9

const OPTION_TICK_RATE_HZ := "tick_rate_hz"
const OPTION_IMMUNITY_S := "immunity_s"
const OPTION_IMMUNITY_EPSILON_S := "immunity_epsilon_s"
const OPTION_WRONG_WAY_MIN_SPEED_M_S := "wrong_way_min_speed_m_s"
const OPTION_WRONG_WAY_HEADING_COS_THRESHOLD := "wrong_way_heading_cos_threshold"
const OPTION_WRONG_WAY_PROGRESS_EPSILON_M := "wrong_way_progress_epsilon_m"
const OPTION_WRONG_WAY_DISTANCE_M := "wrong_way_distance_m"
const OPTION_WRONG_WAY_TIME_S := "wrong_way_time_s"
const OPTION_WRONG_WAY_CLEAR_DISTANCE_M := "wrong_way_clear_distance_m"
const OPTION_WRONG_WAY_CLEAR_TIME_S := "wrong_way_clear_time_s"
const OPTION_STUCK_MAX_SPEED_M_S := "stuck_max_speed_m_s"
const OPTION_STUCK_MAX_PROGRESS_DELTA_M := "stuck_max_progress_delta_m"
const OPTION_STUCK_TIME_S := "stuck_time_s"
const OPTION_STUCK_CLEAR_TIME_S := "stuck_clear_time_s"
const OPTION_SHORTCUT_MAX_JUMP_M := "shortcut_max_jump_m"
const OPTION_MISSED_GATE_TOLERANCE_M := "missed_gate_tolerance_m"
const OPTION_MISSED_GATE_WARNING_M := "missed_gate_warning_m"
const OPTION_MISSED_GATE_RESET_M := "missed_gate_reset_m"
const OPTION_MISSED_GATE_RESET_S := "missed_gate_reset_s"
const OPTION_OFF_CORRIDOR_MIN_GAIN_M := "off_corridor_min_gain_m"
const OPTION_OFF_CORRIDOR_RESET_S := "off_corridor_reset_s"
const OPTION_OFF_CORRIDOR_HYSTERESIS_M := "off_corridor_hysteresis_m"
const OPTION_CORRIDOR_HALF_WIDTH_M := "corridor_half_width_m"
const OPTION_CORRIDOR_RUNOFF_M := "corridor_runoff_m"
const OPTION_KEYS: Array = [
	OPTION_TICK_RATE_HZ,
	OPTION_IMMUNITY_S,
	OPTION_IMMUNITY_EPSILON_S,
	OPTION_WRONG_WAY_MIN_SPEED_M_S,
	OPTION_WRONG_WAY_HEADING_COS_THRESHOLD,
	OPTION_WRONG_WAY_PROGRESS_EPSILON_M,
	OPTION_WRONG_WAY_DISTANCE_M,
	OPTION_WRONG_WAY_TIME_S,
	OPTION_WRONG_WAY_CLEAR_DISTANCE_M,
	OPTION_WRONG_WAY_CLEAR_TIME_S,
	OPTION_STUCK_MAX_SPEED_M_S,
	OPTION_STUCK_MAX_PROGRESS_DELTA_M,
	OPTION_STUCK_TIME_S,
	OPTION_STUCK_CLEAR_TIME_S,
	OPTION_SHORTCUT_MAX_JUMP_M,
	OPTION_MISSED_GATE_TOLERANCE_M,
	OPTION_MISSED_GATE_WARNING_M,
	OPTION_MISSED_GATE_RESET_M,
	OPTION_MISSED_GATE_RESET_S,
	OPTION_OFF_CORRIDOR_MIN_GAIN_M,
	OPTION_OFF_CORRIDOR_RESET_S,
	OPTION_OFF_CORRIDOR_HYSTERESIS_M,
	OPTION_CORRIDOR_HALF_WIDTH_M,
	OPTION_CORRIDOR_RUNOFF_M,
]

const PHASE_GRID := "grid"
const PHASE_COUNTDOWN := "countdown"
const PHASE_RUNNING := "running"
const PHASE_FINISHED := "finished"
# Integer phase values follow RaceState.Phase (GRID, COUNTDOWN, RUNNING,
# FINISHED). Kept as literals so this slice does not depend on the enum's
# declaration order.
const PHASE_NAMES := {
	0: PHASE_GRID,
	1: PHASE_COUNTDOWN,
	2: PHASE_RUNNING,
	3: PHASE_FINISHED,
}

const REASON_NONE := ""
const REASON_PROGRESS_JUMP := "progress_jump"
const REASON_OFF_CORRIDOR_REENTRY := "off_corridor_reentry"
const REASON_OFF_CORRIDOR_TIMEOUT := "off_corridor_timeout"
const REASON_MISSED_GATE := "missed_gate"

const PENALTY_NONE := "none"
const PENALTY_WARNING := "warning"
const PENALTY_RESET := "reset"

enum Refusal {
	NONE = 0,
	BAD_COURSE,
	BAD_OPTIONS,
	BAD_RACE,
	BAD_CARS,
	UNKNOWN_PARTICIPANT,
	BAD_TICK,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_COURSE: "bad_course",
	Refusal.BAD_OPTIONS: "bad_options",
	Refusal.BAD_RACE: "bad_race",
	Refusal.BAD_CARS: "bad_cars",
	Refusal.UNKNOWN_PARTICIPANT: "unknown_participant",
	Refusal.BAD_TICK: "bad_tick",
}


# --- Result containers -------------------------------------------------------


## One per-car decision and telemetry record. Plain fields; consumers must
## treat a returned record as read-only and copy what they retain.
class Decision extends RefCounted:
	var schema := DECISION_SCHEMA
	var participant_id := ""
	var tick_index := 0
	var phase := ""
	var wrong_way := false
	var wrong_way_distance_m := 0.0
	var wrong_way_time_s := 0.0
	var stuck := false
	var stuck_time_s := 0.0
	var shortcut := false
	var shortcut_reason := REASON_NONE
	var shortcut_penalty := PENALTY_NONE
	var shortcut_refused := false
	var reset_anchor_index := -1
	var reset_anchor_station_s := 0.0
	var immune := false
	var immunity_s := 0.0
	var progress_m := 0.0
	var total_progress_m := 0.0
	var progress_delta_m := 0.0
	var speed_m_s := 0.0
	var lateral_offset_m := 0.0
	var on_corridor := true
	var grounded := true

	func to_dictionary() -> Dictionary:
		return {
			"schema": schema,
			"participant_id": participant_id,
			"tick_index": tick_index,
			"phase": phase,
			"wrong_way": wrong_way,
			"wrong_way_distance_m": wrong_way_distance_m,
			"wrong_way_time_s": wrong_way_time_s,
			"stuck": stuck,
			"stuck_time_s": stuck_time_s,
			"shortcut": shortcut,
			"shortcut_reason": shortcut_reason,
			"shortcut_penalty": shortcut_penalty,
			"shortcut_refused": shortcut_refused,
			"reset_anchor_index": reset_anchor_index,
			"reset_anchor_station_s": reset_anchor_station_s,
			"immune": immune,
			"immunity_s": immunity_s,
			"progress_m": progress_m,
			"total_progress_m": total_progress_m,
			"progress_delta_m": progress_delta_m,
			"speed_m_s": speed_m_s,
			"lateral_offset_m": lateral_offset_m,
			"on_corridor": on_corridor,
			"grounded": grounded,
		}


## Derived per-car rule state. Owned by RaceRules; never returned live.
class CarRuleState extends RefCounted:
	var participant_id := ""
	var has_last_progress := false
	var last_total_progress_m := 0.0
	var last_progress_in_lap_m := 0.0
	var last_lap_index := -1

	var wrong_way_active := false
	var wrong_way_distance_m := 0.0
	var wrong_way_time_s := 0.0
	var wrong_way_clear_distance_m := 0.0
	var wrong_way_clear_time_s := 0.0

	var stuck_active := false
	var stuck_time_s := 0.0
	var stuck_clear_time_s := 0.0

	var immunity_s := 0.0

	var off_corridor := false
	var off_corridor_start_progress_m := 0.0
	var off_corridor_time_s := 0.0

	var missed_gate_index := -1
	var missed_gate_time_s := 0.0

	var shortcut_detected := false
	var shortcut_latched := false
	var shortcut_reason := REASON_NONE
	var shortcut_penalty := PENALTY_NONE
	var reset_anchor_index := -1
	var reset_anchor_station_s := 0.0

	func assign_from(other: CarRuleState) -> void:
		participant_id = other.participant_id
		has_last_progress = other.has_last_progress
		last_total_progress_m = other.last_total_progress_m
		last_progress_in_lap_m = other.last_progress_in_lap_m
		last_lap_index = other.last_lap_index
		wrong_way_active = other.wrong_way_active
		wrong_way_distance_m = other.wrong_way_distance_m
		wrong_way_time_s = other.wrong_way_time_s
		wrong_way_clear_distance_m = other.wrong_way_clear_distance_m
		wrong_way_clear_time_s = other.wrong_way_clear_time_s
		stuck_active = other.stuck_active
		stuck_time_s = other.stuck_time_s
		stuck_clear_time_s = other.stuck_clear_time_s
		immunity_s = other.immunity_s
		off_corridor = other.off_corridor
		off_corridor_start_progress_m = other.off_corridor_start_progress_m
		off_corridor_time_s = other.off_corridor_time_s
		missed_gate_index = other.missed_gate_index
		missed_gate_time_s = other.missed_gate_time_s
		shortcut_detected = other.shortcut_detected
		shortcut_latched = other.shortcut_latched
		shortcut_reason = other.shortcut_reason
		shortcut_penalty = other.shortcut_penalty
		reset_anchor_index = other.reset_anchor_index
		reset_anchor_station_s = other.reset_anchor_station_s


## Reusable snapshot of mutable rule data until the race tick commits.
class TickCheckpoint extends RefCounted:
	var state_refs: Dictionary = {}
	var state_values: Dictionary = {}
	var last_decisions: Dictionary = {}


# --- Live state --------------------------------------------------------------


var _lap_length_m := 0.0
var _closed := false
var _gates: Array[Dictionary] = []
var _samples: Array[Dictionary] = []
var _anchors: Array[Dictionary] = []

var _tick_rate_hz := DEFAULT_TICK_RATE_HZ
var _immunity_s := DEFAULT_IMMUNITY_S
var _immunity_epsilon_s := DEFAULT_IMMUNITY_EPSILON_S

var _wrong_way_min_speed_m_s := DEFAULT_WRONG_WAY_MIN_SPEED_M_S
var _wrong_way_heading_cos_threshold := DEFAULT_WRONG_WAY_HEADING_COS_THRESHOLD
var _wrong_way_progress_epsilon_m := DEFAULT_WRONG_WAY_PROGRESS_EPSILON_M
var _wrong_way_distance_m := DEFAULT_WRONG_WAY_DISTANCE_M
var _wrong_way_time_s := DEFAULT_WRONG_WAY_TIME_S
var _wrong_way_clear_distance_m := DEFAULT_WRONG_WAY_CLEAR_DISTANCE_M
var _wrong_way_clear_time_s := DEFAULT_WRONG_WAY_CLEAR_TIME_S

var _stuck_max_speed_m_s := DEFAULT_STUCK_MAX_SPEED_M_S
var _stuck_max_progress_delta_m := DEFAULT_STUCK_MAX_PROGRESS_DELTA_M
var _stuck_time_s := DEFAULT_STUCK_TIME_S
var _stuck_clear_time_s := DEFAULT_STUCK_CLEAR_TIME_S

var _shortcut_max_jump_m := DEFAULT_SHORTCUT_MAX_JUMP_M
var _missed_gate_tolerance_m := DEFAULT_MISSED_GATE_TOLERANCE_M
var _missed_gate_warning_m := DEFAULT_MISSED_GATE_WARNING_M
var _missed_gate_reset_m := DEFAULT_MISSED_GATE_RESET_M
var _missed_gate_reset_s := DEFAULT_MISSED_GATE_RESET_S
var _off_corridor_min_gain_m := DEFAULT_OFF_CORRIDOR_MIN_GAIN_M
var _off_corridor_reset_s := DEFAULT_OFF_CORRIDOR_RESET_S
var _off_corridor_hysteresis_m := DEFAULT_OFF_CORRIDOR_HYSTERESIS_M
var _corridor_half_width_m := 0.0
var _corridor_runoff_m := DEFAULT_CORRIDOR_RUNOFF_M

var _car_states: Dictionary = {}
var _last_decisions: Dictionary = {}

var lap_length_m: float: get = _get_lap_length_m
var closed: bool: get = _get_closed
var gate_count: int: get = _get_gate_count
var sample_count: int: get = _get_sample_count
var reset_anchor_count: int: get = _get_reset_anchor_count
var tick_rate_hz: float: get = _get_tick_rate_hz
var immunity_s: float: get = _get_immunity_s

func _get_lap_length_m() -> float:
	return _lap_length_m

func _get_closed() -> bool:
	return _closed

func _get_gate_count() -> int:
	return _gates.size()

func _get_sample_count() -> int:
	return _samples.size()

func _get_reset_anchor_count() -> int:
	return _anchors.size()

func _get_tick_rate_hz() -> float:
	return _tick_rate_hz

func _get_immunity_s() -> float:
	return _immunity_s


# --- Construction ------------------------------------------------------------


## Builds a validated rules component for a committed course.
## `p_course` is a `CourseProgress.Progress` or the documented equivalent
## dictionary (`lap_length_m`, ordered `gates`, optional `progress_samples`,
## `reset_anchors`, `closed`, `course_id`, `revision`). On success returns
## `{"ok":true, ..., "rules": RaceRules}`; on failure `rules` is null and no
## partial state exists.
static func build(p_course: Variant, p_options: Variant = {}) -> Dictionary:
	var course_result := _resolve_course(p_course)
	if not bool(course_result["ok"]):
		return course_result["refusal"]

	var options_result := _resolve_options(p_options)
	if not bool(options_result["ok"]):
		return options_result["refusal"]

	var rules := RaceRules.new()
	rules._lap_length_m = float(course_result["course"]["lap_length_m"])
	rules._closed = bool(course_result["course"]["closed"])
	rules._gates = course_result["course"]["gates"]
	rules._samples = course_result["course"]["samples"]
	rules._anchors = course_result["course"]["anchors"]
	rules._tick_rate_hz = float(options_result["options"][OPTION_TICK_RATE_HZ])
	rules._immunity_s = float(options_result["options"][OPTION_IMMUNITY_S])
	rules._immunity_epsilon_s = float(options_result["options"][OPTION_IMMUNITY_EPSILON_S])
	rules._wrong_way_min_speed_m_s = float(
		options_result["options"][OPTION_WRONG_WAY_MIN_SPEED_M_S]
	)
	rules._wrong_way_heading_cos_threshold = float(
		options_result["options"][OPTION_WRONG_WAY_HEADING_COS_THRESHOLD]
	)
	rules._wrong_way_progress_epsilon_m = float(
		options_result["options"][OPTION_WRONG_WAY_PROGRESS_EPSILON_M]
	)
	rules._wrong_way_distance_m = float(options_result["options"][OPTION_WRONG_WAY_DISTANCE_M])
	rules._wrong_way_time_s = float(options_result["options"][OPTION_WRONG_WAY_TIME_S])
	rules._wrong_way_clear_distance_m = float(
		options_result["options"][OPTION_WRONG_WAY_CLEAR_DISTANCE_M]
	)
	rules._wrong_way_clear_time_s = float(
		options_result["options"][OPTION_WRONG_WAY_CLEAR_TIME_S]
	)
	rules._stuck_max_speed_m_s = float(options_result["options"][OPTION_STUCK_MAX_SPEED_M_S])
	rules._stuck_max_progress_delta_m = float(
		options_result["options"][OPTION_STUCK_MAX_PROGRESS_DELTA_M]
	)
	rules._stuck_time_s = float(options_result["options"][OPTION_STUCK_TIME_S])
	rules._stuck_clear_time_s = float(options_result["options"][OPTION_STUCK_CLEAR_TIME_S])
	rules._shortcut_max_jump_m = float(options_result["options"][OPTION_SHORTCUT_MAX_JUMP_M])
	rules._missed_gate_tolerance_m = float(
		options_result["options"][OPTION_MISSED_GATE_TOLERANCE_M]
	)
	rules._missed_gate_warning_m = float(
		options_result["options"][OPTION_MISSED_GATE_WARNING_M]
	)
	rules._missed_gate_reset_m = float(options_result["options"][OPTION_MISSED_GATE_RESET_M])
	rules._missed_gate_reset_s = float(options_result["options"][OPTION_MISSED_GATE_RESET_S])
	rules._off_corridor_min_gain_m = float(
		options_result["options"][OPTION_OFF_CORRIDOR_MIN_GAIN_M]
	)
	rules._off_corridor_reset_s = float(
		options_result["options"][OPTION_OFF_CORRIDOR_RESET_S]
	)
	rules._off_corridor_hysteresis_m = float(
		options_result["options"][OPTION_OFF_CORRIDOR_HYSTERESIS_M]
	)
	rules._corridor_half_width_m = float(
		options_result["options"][OPTION_CORRIDOR_HALF_WIDTH_M]
	)
	rules._corridor_runoff_m = float(options_result["options"][OPTION_CORRIDOR_RUNOFF_M])
	return {
		"schema": RESULT_SCHEMA,
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": {
			"lap_length_m": rules._lap_length_m,
			"closed": rules._closed,
			"gate_count": rules._gates.size(),
			"sample_count": rules._samples.size(),
			"reset_anchor_count": rules._anchors.size(),
		},
		"rules": rules,
	}


## Advances the rules one tick. `p_race` is a `RaceState` or a dictionary with
## `phase` (name or RaceState phase int), optional `tick_index` and optional
## `participants` (dictionary or array). `p_cars` maps participant ID to a
## `CarState`, or to a dictionary carrying the car fields plus optional
## per-tick overrides (`progress_m`, `lap_index`, `next_gate_index`,
## `crossed_gate_indices`, `respawned`, `lateral_offset_m`). `p_dt_s` is the
## tick duration; a negative value uses `1 / tick_rate_hz`.
func advance_tick(p_race: Variant, p_cars: Variant, p_dt_s: float = -1.0) -> Dictionary:
	var race_result := _resolve_race(p_race)
	if not bool(race_result["ok"]):
		return race_result["refusal"]
	var race: Dictionary = race_result["race"]

	var dt := _resolve_dt(p_dt_s)
	if not dt["ok"]:
		return dt["refusal"]

	var cars_result := _resolve_cars(p_cars, race)
	if not bool(cars_result["ok"]):
		return cars_result["refusal"]
	var cars: Array = cars_result["cars"]

	var phase := str(race["phase"])
	var tick_index := int(race["tick_index"])
	var is_prego := phase == PHASE_GRID or phase == PHASE_COUNTDOWN
	var decisions: Dictionary = {}
	var decision_dicts: Dictionary = {}
	var evaluated: Array = []

	# Sorted IDs keep the decision dictionary order deterministic regardless of
	# the caller's container order.
	var ids: Array = []
	for car in cars:
		ids.append(str(car["participant_id"]))
	ids.sort()

	for id in ids:
		var record: Dictionary = _find_car(cars, id)
		var state := _get_or_create_state(id)
		var decision := _apply_car(
			state, record, phase, tick_index, dt["dt_s"], is_prego
		)
		decisions[id] = decision
		decision_dicts[id] = decision.to_dictionary()
		evaluated.append(id)

	_last_decisions = decisions
	return {
		"schema": RESULT_SCHEMA,
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": {
			"tick_index": tick_index,
			"phase": phase,
			"evaluated": evaluated,
			"missing_cars": cars_result["missing_cars"],
		},
		"tick_index": tick_index,
		"phase": phase,
		"decisions": decisions,
		"decision_dicts": decision_dicts,
	}


## True while the participant's respawn-immunity timer is above the epsilon.
func is_immune(p_participant_id: String) -> bool:
	var state := _find_state(p_participant_id)
	if state == null:
		return false
	return state.immunity_s > _immunity_epsilon_s


## Remaining respawn immunity in seconds, or 0 for an unknown participant.
func immunity_remaining_s(p_participant_id: String) -> float:
	var state := _find_state(p_participant_id)
	if state == null:
		return 0.0
	return state.immunity_s


## Snapshot mutable rule state before the enclosing race tick is committed.
func checkpoint_tick(target: TickCheckpoint) -> void:
	target.state_refs.clear()
	for id in _car_states:
		var current: CarRuleState = _car_states[id]
		var values: CarRuleState = target.state_values.get(id)
		if values == null:
			values = CarRuleState.new()
			target.state_values[id] = values
		values.assign_from(current)
		target.state_refs[id] = current
	target.last_decisions = _last_decisions


func restore_tick(saved: TickCheckpoint) -> void:
	_car_states.clear()
	for id in saved.state_refs:
		var original: CarRuleState = saved.state_refs[id]
		original.assign_from(saved.state_values[id])
		_car_states[id] = original
	_last_decisions = saved.last_decisions


## Starts a respawn-immunity timer without touching authoritative car state.
## A non-positive `p_immunity_s` uses the configured default; a nonfinite value
## is refused and mutates nothing.
func note_respawn(p_participant_id: String, p_immunity_s: float = -1.0) -> Dictionary:
	if p_participant_id.is_empty():
		return _refuse(Refusal.BAD_TICK, "respawn names an empty participant", {})
	if not is_finite(p_immunity_s):
		return _refuse(
			Refusal.BAD_TICK,
			"respawn immunity must be finite",
			{"received": str(p_immunity_s)}
		)
	var state := _get_or_create_state(p_participant_id)
	_reset_car_transients(state)
	state.immunity_s = p_immunity_s if p_immunity_s >= 0.0 else _immunity_s
	state.has_last_progress = false
	return _ok(
		{
			"participant_id": p_participant_id,
			"immunity_s": state.immunity_s,
		}
	)


## Clears the latched shortcut refusal for one participant.
func clear_shortcut(p_participant_id: String) -> void:
	var state := _find_state(p_participant_id)
	if state == null:
		return
	state.shortcut_latched = false
	state.shortcut_detected = false
	state.shortcut_reason = REASON_NONE
	state.shortcut_penalty = PENALTY_NONE
	state.reset_anchor_index = -1
	state.reset_anchor_station_s = 0.0


## Clears every latched shortcut refusal, for example on a race restart.
func clear_shortcuts() -> void:
	for id in _car_states:
		clear_shortcut(str(id))


## Clears all derived per-car state. A race restart or a new event must call
## this so stale progress history from the previous attempt cannot influence
## the next one.
func reset() -> void:
	_car_states.clear()
	_last_decisions.clear()


## The most recent decision for a participant, or null before its first tick.
func decision_for(p_participant_id: String) -> Decision:
	if not _last_decisions.has(p_participant_id):
		return null
	return _last_decisions[p_participant_id]


static func refusal_name(p_code: int) -> String:
	if REFUSAL_NAMES.has(p_code):
		return str(REFUSAL_NAMES[p_code])
	return "unknown_code_%d" % p_code


# --- Tick application --------------------------------------------------------


func _apply_car(
	p_state: CarRuleState,
	p_record: Dictionary,
	p_phase: String,
	p_tick_index: int,
	p_dt: float,
	p_is_prego: bool
) -> Decision:
	var participant_id := str(p_record["participant_id"])
	var position: Vector2 = p_record["position_m"]
	var velocity: Vector2 = p_record["velocity_m_s"]
	var heading := float(p_record["heading_rad"])
	var grounded := bool(p_record["grounded"])
	var progress_m := float(p_record["progress_m"])
	var lap_index := int(p_record["lap_index"])
	var progress_in_lap := clampf(progress_m, 0.0, _lap_length_m)
	var total_progress := float(lap_index) * _lap_length_m + progress_m
	if p_state.has_last_progress and lap_index != p_state.last_lap_index:
		# RaceState advances lap_index on the finish tick while leaving the
		# committed progress at the finish-line value. The lap boundary, not
		# lap_index * lap_length + progress_m, is the true total distance there.
		total_progress = float(lap_index) * _lap_length_m
	p_state.last_lap_index = lap_index
	var delta := 0.0
	if p_state.has_last_progress:
		delta = total_progress - p_state.last_total_progress_m

	if p_record.has("respawned") and bool(p_record["respawned"]):
		_reset_car_transients(p_state)
		p_state.immunity_s = _immunity_s
		p_state.has_last_progress = false
		delta = 0.0
	else:
		p_state.immunity_s = maxf(0.0, p_state.immunity_s - p_dt)

	var frame := _route_frame_at(progress_in_lap)
	var route_forward := _normalize2(_axis_to_road_plane(frame["forward"]))
	var route_right := _normalize2(_axis_to_road_plane(frame["right"]))
	if _is_zero2(route_forward):
		route_forward = Vector2(0.0, 1.0)
	if _is_zero2(route_right):
		route_right = Vector2(1.0, 0.0)

	if p_is_prego:
		_reset_wrong_way(p_state)
	else:
		_evaluate_wrong_way(p_state, velocity, heading, delta, route_forward, grounded, p_dt)

	if p_is_prego or not grounded:
		_reset_stuck(p_state)
	else:
		_evaluate_stuck(p_state, velocity, delta, p_dt)

	var lateral := 0.0
	if p_record.has("lateral_offset_m"):
		lateral = float(p_record["lateral_offset_m"])
	else:
		var frame_position := frame["position"] as Vector3
		var sample_2d := Vector2(frame_position.x, -frame_position.z)
		lateral = (position - sample_2d).dot(route_right)

	if p_is_prego:
		_reset_shortcut_transients(p_state)
		p_state.shortcut_detected = p_state.shortcut_latched
	else:
		_evaluate_shortcut(
			p_state,
			p_record,
			progress_in_lap,
			total_progress,
			delta,
			lateral,
			frame,
			p_dt
		)

	p_state.last_total_progress_m = total_progress
	p_state.last_progress_in_lap_m = progress_in_lap
	p_state.has_last_progress = true

	var decision := Decision.new()
	decision.participant_id = participant_id
	decision.tick_index = p_tick_index
	decision.phase = p_phase
	decision.wrong_way = p_state.wrong_way_active
	decision.wrong_way_distance_m = p_state.wrong_way_distance_m
	decision.wrong_way_time_s = p_state.wrong_way_time_s
	decision.stuck = p_state.stuck_active
	decision.stuck_time_s = p_state.stuck_time_s
	decision.shortcut = p_state.shortcut_detected
	decision.shortcut_reason = p_state.shortcut_reason
	decision.shortcut_penalty = p_state.shortcut_penalty
	decision.shortcut_refused = p_state.shortcut_latched
	decision.reset_anchor_index = p_state.reset_anchor_index
	decision.reset_anchor_station_s = p_state.reset_anchor_station_s
	decision.immune = p_state.immunity_s > _immunity_epsilon_s
	decision.immunity_s = p_state.immunity_s
	decision.progress_m = progress_in_lap
	decision.total_progress_m = total_progress
	decision.progress_delta_m = delta
	decision.speed_m_s = velocity.length()
	decision.lateral_offset_m = lateral
	decision.on_corridor = not p_state.off_corridor
	decision.grounded = grounded
	return decision


func _evaluate_wrong_way(
	p_state: CarRuleState,
	p_velocity: Vector2,
	p_heading: float,
	p_delta: float,
	p_route_forward: Vector2,
	p_grounded: bool,
	p_dt: float
) -> void:
	var car_forward := Vector2(sin(p_heading), cos(p_heading))
	var heading_dot := car_forward.dot(p_route_forward)
	var speed := p_velocity.length()
	var moving := p_grounded and speed >= _wrong_way_min_speed_m_s
	var facing_backward := heading_dot <= _wrong_way_heading_cos_threshold
	var reversing := p_delta < -_wrong_way_progress_epsilon_m
	var evidence := moving and facing_backward and reversing

	if evidence:
		p_state.wrong_way_time_s += p_dt
		p_state.wrong_way_distance_m += maxf(0.0, -p_delta)
		p_state.wrong_way_clear_time_s = 0.0
		p_state.wrong_way_clear_distance_m = 0.0
	else:
		p_state.wrong_way_clear_time_s += p_dt
		p_state.wrong_way_clear_distance_m += maxf(0.0, p_delta)

	if not p_state.wrong_way_active:
		if (
			p_state.wrong_way_distance_m >= _wrong_way_distance_m
			or p_state.wrong_way_time_s >= _wrong_way_time_s - TIME_THRESHOLD_EPSILON_S
		):
			p_state.wrong_way_active = true
		return

	if (
			p_state.wrong_way_clear_distance_m >= _wrong_way_clear_distance_m
			or p_state.wrong_way_clear_time_s >= _wrong_way_clear_time_s - TIME_THRESHOLD_EPSILON_S
		):
		p_state.wrong_way_active = false
		p_state.wrong_way_distance_m = 0.0
		p_state.wrong_way_time_s = 0.0
		p_state.wrong_way_clear_distance_m = 0.0
		p_state.wrong_way_clear_time_s = 0.0


func _evaluate_stuck(
	p_state: CarRuleState,
	p_velocity: Vector2,
	p_delta: float,
	p_dt: float
) -> void:
	var speed := p_velocity.length()
	var making_progress := p_delta > _stuck_max_progress_delta_m
	var stationary := speed <= _stuck_max_speed_m_s
	if stationary and not making_progress:
		p_state.stuck_time_s += p_dt
		p_state.stuck_clear_time_s = 0.0
	else:
		p_state.stuck_clear_time_s += p_dt
		if p_state.stuck_clear_time_s >= _stuck_clear_time_s:
			p_state.stuck_time_s = 0.0
			p_state.stuck_active = false
	if p_state.stuck_time_s >= _stuck_time_s - TIME_THRESHOLD_EPSILON_S:
		p_state.stuck_active = true


func _evaluate_shortcut(
	p_state: CarRuleState,
	p_record: Dictionary,
	p_progress_in_lap: float,
	p_total_progress: float,
	p_delta: float,
	p_lateral: float,
	p_frame: Dictionary,
	p_dt: float
) -> void:
	var detected_reason := REASON_NONE
	var detected_penalty := PENALTY_NONE
	var anchor_index := -1
	var anchor_station := 0.0

	# Missed required gate. The next required gate comes from the authoritative
	# accepted-gate state; progress beyond its station without acceptance is a
	# skipped gate. The ladder follows docs/GAME_DESIGN.md: 10 m warning,
	# 30 m or 2 s reset.
	var next_gate := int(p_record["next_gate_index"])
	if next_gate >= 0 and next_gate < _gates.size():
		var gate: Dictionary = _gates[next_gate]
		var overshoot := p_progress_in_lap - float(gate["station_s"])
		if overshoot > _missed_gate_tolerance_m:
			p_state.missed_gate_index = next_gate
			p_state.missed_gate_time_s += p_dt
			if (
				overshoot > _missed_gate_reset_m
				or p_state.missed_gate_time_s >= _missed_gate_reset_s - TIME_THRESHOLD_EPSILON_S
			):
				detected_reason = REASON_MISSED_GATE
				detected_penalty = PENALTY_RESET
			elif overshoot > _missed_gate_warning_m:
				detected_reason = REASON_MISSED_GATE
				detected_penalty = PENALTY_WARNING
			var anchor := _find_anchor_at_or_before(
				float(gate["station_s"]) - _missed_gate_tolerance_m
			)
			anchor_index = int(anchor["index"])
			anchor_station = float(anchor["station_s"])
		else:
			p_state.missed_gate_index = -1
			p_state.missed_gate_time_s = 0.0
	else:
		p_state.missed_gate_index = -1
		p_state.missed_gate_time_s = 0.0

	# Impossible single-tick forward jump, even between gates.
	if p_state.has_last_progress and p_delta > _shortcut_max_jump_m:
		detected_reason = REASON_PROGRESS_JUMP
		detected_penalty = PENALTY_RESET
		var jump_anchor := _find_anchor_at_or_before(p_state.last_total_progress_m)
		anchor_index = int(jump_anchor["index"])
		anchor_station = float(jump_anchor["station_s"])

	# Off-corridor departure and re-entry ahead of the departure point.
	var local_half_width := float(p_frame["width_m"]) * 0.5 + _corridor_runoff_m
	if _corridor_half_width_m > 0.0:
		local_half_width = _corridor_half_width_m
	var off_threshold := local_half_width + _off_corridor_hysteresis_m
	var on_threshold := local_half_width
	var abs_lateral := absf(p_lateral)
	var off_reason := REASON_NONE
	if not p_state.off_corridor:
		if abs_lateral > off_threshold:
			p_state.off_corridor = true
			p_state.off_corridor_start_progress_m = p_total_progress
			p_state.off_corridor_time_s = 0.0
		else:
			p_state.off_corridor_time_s = 0.0
	elif abs_lateral <= on_threshold:
		var gain := p_total_progress - p_state.off_corridor_start_progress_m
		if gain > _off_corridor_min_gain_m:
			off_reason = REASON_OFF_CORRIDOR_REENTRY
			var reentry_anchor := _find_anchor_at_or_before(
				p_state.off_corridor_start_progress_m - STATION_TOLERANCE_M
			)
			anchor_index = int(reentry_anchor["index"])
			anchor_station = float(reentry_anchor["station_s"])
		p_state.off_corridor = false
		p_state.off_corridor_time_s = 0.0
	else:
		p_state.off_corridor_time_s += p_dt
		if p_state.off_corridor_time_s >= _off_corridor_reset_s - TIME_THRESHOLD_EPSILON_S:
			off_reason = REASON_OFF_CORRIDOR_TIMEOUT
			var timeout_anchor := _find_anchor_at_or_before(
				p_state.off_corridor_start_progress_m - STATION_TOLERANCE_M
			)
			anchor_index = int(timeout_anchor["index"])
			anchor_station = float(timeout_anchor["station_s"])

	# Deterministic precedence when more than one condition is present.
	if off_reason != REASON_NONE:
		detected_reason = off_reason
		detected_penalty = PENALTY_RESET

	if detected_penalty == PENALTY_RESET:
		p_state.shortcut_latched = true
		p_state.shortcut_detected = true
		p_state.shortcut_reason = detected_reason
		p_state.shortcut_penalty = PENALTY_RESET
		p_state.reset_anchor_index = anchor_index
		p_state.reset_anchor_station_s = anchor_station
		return

	if p_state.shortcut_latched:
		# A latched refusal persists until cleared or a respawn; keep reporting
		# the original reason and anchor.
		p_state.shortcut_detected = true
		return

	if detected_penalty == PENALTY_WARNING:
		p_state.shortcut_detected = true
		p_state.shortcut_reason = detected_reason
		p_state.shortcut_penalty = PENALTY_WARNING
		p_state.reset_anchor_index = anchor_index
		p_state.reset_anchor_station_s = anchor_station
		return

	p_state.shortcut_detected = false
	p_state.shortcut_reason = REASON_NONE
	p_state.shortcut_penalty = PENALTY_NONE
	p_state.reset_anchor_index = -1
	p_state.reset_anchor_station_s = 0.0


func _reset_car_transients(p_state: CarRuleState) -> void:
	_reset_wrong_way(p_state)
	_reset_stuck(p_state)
	_reset_shortcut_transients(p_state)
	clear_shortcut_for_state(p_state)
	p_state.has_last_progress = false


func _reset_wrong_way(p_state: CarRuleState) -> void:
	p_state.wrong_way_active = false
	p_state.wrong_way_distance_m = 0.0
	p_state.wrong_way_time_s = 0.0
	p_state.wrong_way_clear_distance_m = 0.0
	p_state.wrong_way_clear_time_s = 0.0


func _reset_stuck(p_state: CarRuleState) -> void:
	p_state.stuck_active = false
	p_state.stuck_time_s = 0.0
	p_state.stuck_clear_time_s = 0.0


func _reset_shortcut_transients(p_state: CarRuleState) -> void:
	p_state.off_corridor = false
	p_state.off_corridor_start_progress_m = 0.0
	p_state.off_corridor_time_s = 0.0
	p_state.missed_gate_index = -1
	p_state.missed_gate_time_s = 0.0


# --- Lookups -----------------------------------------------------------------


func _get_or_create_state(p_participant_id: String) -> CarRuleState:
	if _car_states.has(p_participant_id):
		return _car_states[p_participant_id]
	var state := CarRuleState.new()
	state.participant_id = p_participant_id
	_car_states[p_participant_id] = state
	return state


func _find_state(p_participant_id: String) -> CarRuleState:
	if _car_states.has(p_participant_id):
		return _car_states[p_participant_id]
	return null


func clear_shortcut_for_state(p_state: CarRuleState) -> void:
	p_state.shortcut_latched = false
	p_state.shortcut_detected = false
	p_state.shortcut_reason = REASON_NONE
	p_state.shortcut_penalty = PENALTY_NONE
	p_state.reset_anchor_index = -1
	p_state.reset_anchor_station_s = 0.0


func _find_car(p_cars: Array, p_participant_id: String) -> Dictionary:
	for car in p_cars:
		if str(car["participant_id"]) == p_participant_id:
			return car
	return {}


# --- Frame and anchor lookups -------------------------------------------------


func _route_frame_at(p_progress_in_lap: float) -> Dictionary:
	if _samples.size() > 0:
		var index := _nearest_index(_samples, p_progress_in_lap)
		return _samples[index]
	if _gates.size() > 0:
		var gate_index := _nearest_index(_gates, p_progress_in_lap)
		var gate: Dictionary = _gates[gate_index]
		return {
			"station_s": gate["station_s"],
			"position": gate["position"],
			"forward": gate["forward"],
			"right": gate["right"],
			"width_m": gate["width_m"],
		}
	return {
		"station_s": 0.0,
		"position": Vector3.ZERO,
		"forward": Vector3(0.0, 0.0, -1.0),
		"right": Vector3(1.0, 0.0, 0.0),
		"width_m": 0.0,
	}


func _nearest_index(p_records: Array, p_station: float) -> int:
	if p_records.is_empty():
		return -1
	var lo := 0
	var hi := p_records.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if float(p_records[mid]["station_s"]) <= p_station:
			lo = mid
		else:
			hi = mid - 1
	if lo >= p_records.size() - 1:
		return lo
	var lo_station := float(p_records[lo]["station_s"])
	var hi_station := float(p_records[lo + 1]["station_s"])
	if absf(p_station - lo_station) <= absf(hi_station - p_station):
		return lo
	return lo + 1


func _find_anchor_at_or_before(p_target: float) -> Dictionary:
	if _anchors.is_empty():
		return {"index": -1, "station_s": 0.0}
	var lo := 0
	var hi := _anchors.size() - 1
	var found := -1
	while lo <= hi:
		var mid := (lo + hi) / 2
		if float(_anchors[mid]["station_s"]) <= p_target:
			found = mid
			lo = mid + 1
		else:
			hi = mid - 1
	if found < 0:
		return {"index": -1, "station_s": 0.0}
	return {
		"index": found,
		"station_s": float(_anchors[found]["station_s"]),
	}


static func _axis_to_road_plane(p_axis: Vector3) -> Vector2:
	return Vector2(p_axis.x, -p_axis.z)


static func _normalize2(p_value: Vector2) -> Vector2:
	var length := p_value.length()
	if length <= 1.0e-12:
		return Vector2.ZERO
	return p_value / length


static func _is_zero2(p_value: Vector2) -> bool:
	return absf(p_value.x) <= 1.0e-12 and absf(p_value.y) <= 1.0e-12


# --- Input resolution --------------------------------------------------------


static func _resolve_course(p_course: Variant) -> Dictionary:
	if typeof(p_course) == TYPE_OBJECT and p_course is CourseProgress.Progress:
		return _course_from_progress(p_course)
	if typeof(p_course) == TYPE_DICTIONARY:
		return _course_from_dictionary(p_course)
	return {
		"ok": false,
		"refusal": _refuse(
			Refusal.BAD_COURSE,
			"course must be a CourseProgress.Progress or the documented equivalent dictionary",
			{"received_type": type_string(typeof(p_course))}
		),
	}


static func _course_from_progress(p_progress: CourseProgress.Progress) -> Dictionary:
	var gates: Array[Dictionary] = []
	for gate in p_progress.gates:
		var record := {
			"station_s": float(gate.station_s),
			"role": str(gate.role),
			"gate_index": int(gate.gate_index),
			"position": gate.position,
			"forward": gate.forward,
			"right": gate.right,
			"width_m": float(gate.width_m),
		}
		gates.append(record)
	var samples: Array[Dictionary] = []
	for sample in p_progress.progress_samples:
		samples.append(
			{
				"station_s": float(sample.station_s),
				"position": sample.position,
				"forward": sample.forward,
				"right": sample.right,
				"width_m": float(sample.width_m),
			}
		)
	var anchors: Array[Dictionary] = []
	for anchor in p_progress.reset_anchors:
		anchors.append(
			{
				"station_s": float(anchor.station_s),
				"anchor_index": int(anchor.anchor_index),
				"position": anchor.position,
				"forward": anchor.forward,
				"right": anchor.right,
				"width_m": float(anchor.width_m),
				"edge_clearance_m": float(anchor.edge_clearance_m),
			}
		)
	return _finish_course(p_progress.lap_length_m, p_progress.closed, gates, samples, anchors)


static func _course_from_dictionary(p_course: Dictionary) -> Dictionary:
	for key in p_course:
		if not ["lap_length_m", "gates", "progress_samples", "reset_anchors", "closed", "course_id", "revision"].has(key):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"unknown course key '%s'" % str(key),
					{"unknown_key": str(key)}
				),
			}
	if not p_course.has("lap_length_m"):
		return {
			"ok": false,
			"refusal": _refuse(Refusal.BAD_COURSE, "course is missing lap_length_m", {}),
		}
	if not _is_finite_number(p_course["lap_length_m"]) or float(p_course["lap_length_m"]) <= 0.0:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_COURSE,
				"lap_length_m must be positive and finite",
				{"received": str(p_course["lap_length_m"])}
			),
		}
	if not p_course.has("gates") or typeof(p_course["gates"]) != TYPE_ARRAY:
		return {
			"ok": false,
			"refusal": _refuse(Refusal.BAD_COURSE, "course gates must be an array", {}),
		}
	var closed := false
	if p_course.has("closed"):
		if typeof(p_course["closed"]) != TYPE_BOOL:
			return {
				"ok": false,
				"refusal": _refuse(Refusal.BAD_COURSE, "closed must be a boolean", {}),
			}
		closed = bool(p_course["closed"])

	var gates: Array[Dictionary] = []
	for index in range((p_course["gates"] as Array).size()):
		var raw: Variant = (p_course["gates"] as Array)[index]
		var record := _read_gate_record(raw, index)
		if record.is_empty():
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"gate %d is neither a CourseProgress.Gate nor a gate dictionary" % index,
					{"gate_index": index}
				),
			}
		gates.append(record)

	var samples: Array[Dictionary] = []
	if p_course.has("progress_samples"):
		if typeof(p_course["progress_samples"]) != TYPE_ARRAY:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"progress_samples must be an array",
					{}
				),
			}
		for index in range((p_course["progress_samples"] as Array).size()):
			var raw_sample: Variant = (p_course["progress_samples"] as Array)[index]
			var sample := _read_sample_record(raw_sample, index)
			if sample.is_empty():
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_COURSE,
						"progress sample %d is neither a CourseProgress.ProgressSample nor a dictionary" % index,
						{"sample_index": index}
					),
				}
			samples.append(sample)

	var anchors: Array[Dictionary] = []
	if p_course.has("reset_anchors"):
		if typeof(p_course["reset_anchors"]) != TYPE_ARRAY:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"reset_anchors must be an array",
					{}
				),
			}
		for index in range((p_course["reset_anchors"] as Array).size()):
			var raw_anchor: Variant = (p_course["reset_anchors"] as Array)[index]
			var anchor := _read_anchor_record(raw_anchor, index)
			if anchor.is_empty():
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_COURSE,
						"reset anchor %d is neither a CourseProgress.ResetAnchor nor a dictionary" % index,
						{"anchor_index": index}
					),
				}
			anchors.append(anchor)

	return _finish_course(float(p_course["lap_length_m"]), closed, gates, samples, anchors)


static func _finish_course(
	p_lap_length_m: float,
	p_closed: bool,
	p_gates: Array,
	p_samples: Array,
	p_anchors: Array
) -> Dictionary:
	if not is_finite(p_lap_length_m) or p_lap_length_m <= 0.0:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_COURSE,
				"lap_length_m must be positive and finite",
				{"lap_length_m": p_lap_length_m}
			),
		}
	if p_gates.size() < 2:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_COURSE,
				"a course needs at least a start and a finish gate",
				{"gate_count": p_gates.size()}
			),
		}
	var previous_station := -INF
	for index in range(p_gates.size()):
		var gate: Dictionary = p_gates[index]
		var station := float(gate["station_s"])
		if not is_finite(station):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"gate station is not finite",
					{"gate_index": index}
				),
			}
		if station < previous_station - STATION_TOLERANCE_M:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"gate stations are not non-decreasing",
					{"gate_index": index, "station_s": station, "previous_s": previous_station}
				),
			}
		if absf(station - previous_station) <= STATION_TOLERANCE_M and index > 0:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"gate stations contain a duplicate",
					{"gate_index": index, "station_s": station}
				),
			}
		if station < -STATION_TOLERANCE_M or station > p_lap_length_m + STATION_TOLERANCE_M:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"gate station is outside the course",
					{"gate_index": index, "station_s": station}
				),
			}
		previous_station = station
	if absf(float(p_gates[0]["station_s"])) > STATION_TOLERANCE_M:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_COURSE,
				"the first gate must be the start line at station 0",
				{"first_station_s": float(p_gates[0]["station_s"])}
			),
		}
	if absf(float(p_gates[p_gates.size() - 1]["station_s"]) - p_lap_length_m) > STATION_TOLERANCE_M:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_COURSE,
				"the last gate must be the finish line at lap_length_m",
				{
					"last_station_s": float(p_gates[p_gates.size() - 1]["station_s"]),
					"lap_length_m": p_lap_length_m,
				}
			),
		}

	var previous_sample := -INF
	for index in range(p_samples.size()):
		var sample: Dictionary = p_samples[index]
		var station := float(sample["station_s"])
		if not is_finite(station):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"progress sample station is not finite",
					{"sample_index": index}
				),
			}
		if station <= previous_sample:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"progress sample stations are not strictly increasing",
					{"sample_index": index, "station_s": station, "previous_s": previous_sample}
				),
			}
		if station < -STATION_TOLERANCE_M or station > p_lap_length_m + STATION_TOLERANCE_M:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"progress sample station is outside the course",
					{"sample_index": index, "station_s": station}
				),
			}
		previous_sample = station

	var previous_anchor := -INF
	for index in range(p_anchors.size()):
		var anchor: Dictionary = p_anchors[index]
		var station := float(anchor["station_s"])
		if not is_finite(station):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"reset anchor station is not finite",
					{"anchor_index": index}
				),
			}
		if station <= previous_anchor:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"reset anchor stations are not strictly increasing",
					{"anchor_index": index, "station_s": station, "previous_s": previous_anchor}
				),
			}
		if station < -STATION_TOLERANCE_M or station > p_lap_length_m + STATION_TOLERANCE_M:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_COURSE,
					"reset anchor station is outside the course",
					{"anchor_index": index, "station_s": station}
				),
			}
		previous_anchor = station

	return {
		"ok": true,
		"course": {
			"lap_length_m": p_lap_length_m,
			"closed": p_closed,
			"gates": p_gates,
			"samples": p_samples,
			"anchors": p_anchors,
		},
	}


static func _read_gate_record(p_raw: Variant, p_index: int) -> Dictionary:
	if typeof(p_raw) == TYPE_OBJECT and p_raw is CourseProgress.Gate:
		var gate: CourseProgress.Gate = p_raw
		return {
			"station_s": float(gate.station_s),
			"role": str(gate.role),
			"gate_index": int(gate.gate_index),
			"position": gate.position,
			"forward": gate.forward,
			"right": gate.right,
			"width_m": float(gate.width_m),
		}
	if typeof(p_raw) == TYPE_DICTIONARY:
		var raw: Dictionary = p_raw
		if not raw.has("station_s"):
			return {}
		if not _is_finite_number(raw["station_s"]):
			return {}
		var position := Vector3.ZERO
		var forward := Vector3(0.0, 0.0, -1.0)
		var right := Vector3(1.0, 0.0, 0.0)
		var width := 0.0
		if raw.has("position"):
			if typeof(raw["position"]) != TYPE_VECTOR3:
				return {}
			position = raw["position"]
		if raw.has("forward"):
			if typeof(raw["forward"]) != TYPE_VECTOR3:
				return {}
			forward = raw["forward"]
		if raw.has("right"):
			if typeof(raw["right"]) != TYPE_VECTOR3:
				return {}
			right = raw["right"]
		if raw.has("width_m"):
			if not _is_finite_number(raw["width_m"]):
				return {}
			width = float(raw["width_m"])
		return {
			"station_s": float(raw["station_s"]),
			"role": str(raw.get("role", "")),
			"gate_index": int(raw.get("gate_index", p_index)),
			"position": position,
			"forward": forward,
			"right": right,
			"width_m": width,
		}
	return {}


static func _read_sample_record(p_raw: Variant, p_index: int) -> Dictionary:
	if typeof(p_raw) == TYPE_OBJECT and p_raw is CourseProgress.ProgressSample:
		var sample: CourseProgress.ProgressSample = p_raw
		return {
			"station_s": float(sample.station_s),
			"position": sample.position,
			"forward": sample.forward,
			"right": sample.right,
			"width_m": float(sample.width_m),
		}
	if typeof(p_raw) == TYPE_DICTIONARY:
		var raw: Dictionary = p_raw
		if not raw.has("station_s") or not _is_finite_number(raw["station_s"]):
			return {}
		var position := Vector3.ZERO
		var forward := Vector3(0.0, 0.0, -1.0)
		var right := Vector3(1.0, 0.0, 0.0)
		var width := 0.0
		if raw.has("position"):
			if typeof(raw["position"]) != TYPE_VECTOR3:
				return {}
			position = raw["position"]
		if raw.has("forward"):
			if typeof(raw["forward"]) != TYPE_VECTOR3:
				return {}
			forward = raw["forward"]
		if raw.has("right"):
			if typeof(raw["right"]) != TYPE_VECTOR3:
				return {}
			right = raw["right"]
		if raw.has("width_m"):
			if not _is_finite_number(raw["width_m"]):
				return {}
			width = float(raw["width_m"])
		return {
			"station_s": float(raw["station_s"]),
			"position": position,
			"forward": forward,
			"right": right,
			"width_m": width,
		}
	return {}


static func _read_anchor_record(p_raw: Variant, p_index: int) -> Dictionary:
	if typeof(p_raw) == TYPE_OBJECT and p_raw is CourseProgress.ResetAnchor:
		var anchor: CourseProgress.ResetAnchor = p_raw
		return {
			"station_s": float(anchor.station_s),
			"anchor_index": int(anchor.anchor_index),
			"position": anchor.position,
			"forward": anchor.forward,
			"right": anchor.right,
			"width_m": float(anchor.width_m),
			"edge_clearance_m": float(anchor.edge_clearance_m),
		}
	if typeof(p_raw) == TYPE_DICTIONARY:
		var raw: Dictionary = p_raw
		if not raw.has("station_s") or not _is_finite_number(raw["station_s"]):
			return {}
		var position := Vector3.ZERO
		var forward := Vector3(0.0, 0.0, -1.0)
		var right := Vector3(1.0, 0.0, 0.0)
		var width := 0.0
		var clearance := 0.0
		if raw.has("position"):
			if typeof(raw["position"]) != TYPE_VECTOR3:
				return {}
			position = raw["position"]
		if raw.has("forward"):
			if typeof(raw["forward"]) != TYPE_VECTOR3:
				return {}
			forward = raw["forward"]
		if raw.has("right"):
			if typeof(raw["right"]) != TYPE_VECTOR3:
				return {}
			right = raw["right"]
		if raw.has("width_m"):
			if not _is_finite_number(raw["width_m"]):
				return {}
			width = float(raw["width_m"])
		if raw.has("edge_clearance_m"):
			if not _is_finite_number(raw["edge_clearance_m"]):
				return {}
			clearance = float(raw["edge_clearance_m"])
		return {
			"station_s": float(raw["station_s"]),
			"anchor_index": int(raw.get("anchor_index", p_index)),
			"position": position,
			"forward": forward,
			"right": right,
			"width_m": width,
			"edge_clearance_m": clearance,
		}
	return {}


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

	var resolved := {
		OPTION_TICK_RATE_HZ: DEFAULT_TICK_RATE_HZ,
		OPTION_IMMUNITY_S: DEFAULT_IMMUNITY_S,
		OPTION_IMMUNITY_EPSILON_S: DEFAULT_IMMUNITY_EPSILON_S,
		OPTION_WRONG_WAY_MIN_SPEED_M_S: DEFAULT_WRONG_WAY_MIN_SPEED_M_S,
		OPTION_WRONG_WAY_HEADING_COS_THRESHOLD: DEFAULT_WRONG_WAY_HEADING_COS_THRESHOLD,
		OPTION_WRONG_WAY_PROGRESS_EPSILON_M: DEFAULT_WRONG_WAY_PROGRESS_EPSILON_M,
		OPTION_WRONG_WAY_DISTANCE_M: DEFAULT_WRONG_WAY_DISTANCE_M,
		OPTION_WRONG_WAY_TIME_S: DEFAULT_WRONG_WAY_TIME_S,
		OPTION_WRONG_WAY_CLEAR_DISTANCE_M: DEFAULT_WRONG_WAY_CLEAR_DISTANCE_M,
		OPTION_WRONG_WAY_CLEAR_TIME_S: DEFAULT_WRONG_WAY_CLEAR_TIME_S,
		OPTION_STUCK_MAX_SPEED_M_S: DEFAULT_STUCK_MAX_SPEED_M_S,
		OPTION_STUCK_MAX_PROGRESS_DELTA_M: DEFAULT_STUCK_MAX_PROGRESS_DELTA_M,
		OPTION_STUCK_TIME_S: DEFAULT_STUCK_TIME_S,
		OPTION_STUCK_CLEAR_TIME_S: DEFAULT_STUCK_CLEAR_TIME_S,
		OPTION_SHORTCUT_MAX_JUMP_M: DEFAULT_SHORTCUT_MAX_JUMP_M,
		OPTION_MISSED_GATE_TOLERANCE_M: DEFAULT_MISSED_GATE_TOLERANCE_M,
		OPTION_MISSED_GATE_WARNING_M: DEFAULT_MISSED_GATE_WARNING_M,
		OPTION_MISSED_GATE_RESET_M: DEFAULT_MISSED_GATE_RESET_M,
		OPTION_MISSED_GATE_RESET_S: DEFAULT_MISSED_GATE_RESET_S,
		OPTION_OFF_CORRIDOR_MIN_GAIN_M: DEFAULT_OFF_CORRIDOR_MIN_GAIN_M,
		OPTION_OFF_CORRIDOR_RESET_S: DEFAULT_OFF_CORRIDOR_RESET_S,
		OPTION_OFF_CORRIDOR_HYSTERESIS_M: DEFAULT_OFF_CORRIDOR_HYSTERESIS_M,
		OPTION_CORRIDOR_HALF_WIDTH_M: 0.0,
		OPTION_CORRIDOR_RUNOFF_M: DEFAULT_CORRIDOR_RUNOFF_M,
	}

	for key in raw:
		if not _is_number(raw[key]):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"option '%s' is not numeric" % str(key),
					{"option": str(key), "received": str(raw[key])}
				),
			}
		var value := float(raw[key])
		if not is_finite(value):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"option '%s' is not finite" % str(key),
					{"option": str(key), "received": str(raw[key])}
				),
			}
		resolved[key] = value

	if float(resolved[OPTION_TICK_RATE_HZ]) < 1.0e-6 or float(resolved[OPTION_TICK_RATE_HZ]) > 1.0e6:
		return _bad_option(OPTION_TICK_RATE_HZ, "tick rate is outside the permitted range")
	if float(resolved[OPTION_IMMUNITY_S]) < 0.0:
		return _bad_option(OPTION_IMMUNITY_S, "immunity cannot be negative")
	if float(resolved[OPTION_IMMUNITY_EPSILON_S]) < 0.0:
		return _bad_option(OPTION_IMMUNITY_EPSILON_S, "immunity epsilon cannot be negative")
	if float(resolved[OPTION_WRONG_WAY_MIN_SPEED_M_S]) < 0.0:
		return _bad_option(OPTION_WRONG_WAY_MIN_SPEED_M_S, "minimum speed cannot be negative")
	if (
		float(resolved[OPTION_WRONG_WAY_HEADING_COS_THRESHOLD]) < -1.0
		or float(resolved[OPTION_WRONG_WAY_HEADING_COS_THRESHOLD]) > 1.0
	):
		return _bad_option(
			OPTION_WRONG_WAY_HEADING_COS_THRESHOLD,
			"heading cosine threshold must be within [-1, 1]"
		)
	if float(resolved[OPTION_WRONG_WAY_PROGRESS_EPSILON_M]) < 0.0:
		return _bad_option(
			OPTION_WRONG_WAY_PROGRESS_EPSILON_M,
			"progress epsilon cannot be negative"
		)
	if float(resolved[OPTION_WRONG_WAY_DISTANCE_M]) < 0.0:
		return _bad_option(OPTION_WRONG_WAY_DISTANCE_M, "distance threshold cannot be negative")
	if float(resolved[OPTION_WRONG_WAY_TIME_S]) < 0.0:
		return _bad_option(OPTION_WRONG_WAY_TIME_S, "time threshold cannot be negative")
	if float(resolved[OPTION_WRONG_WAY_CLEAR_DISTANCE_M]) < 0.0:
		return _bad_option(
			OPTION_WRONG_WAY_CLEAR_DISTANCE_M,
			"clear distance cannot be negative"
		)
	if float(resolved[OPTION_WRONG_WAY_CLEAR_TIME_S]) < 0.0:
		return _bad_option(OPTION_WRONG_WAY_CLEAR_TIME_S, "clear time cannot be negative")
	if float(resolved[OPTION_STUCK_MAX_SPEED_M_S]) < 0.0:
		return _bad_option(OPTION_STUCK_MAX_SPEED_M_S, "maximum speed cannot be negative")
	if float(resolved[OPTION_STUCK_MAX_PROGRESS_DELTA_M]) < 0.0:
		return _bad_option(
			OPTION_STUCK_MAX_PROGRESS_DELTA_M,
			"progress delta cannot be negative"
		)
	if float(resolved[OPTION_STUCK_TIME_S]) < 0.0:
		return _bad_option(OPTION_STUCK_TIME_S, "stuck time cannot be negative")
	if float(resolved[OPTION_STUCK_CLEAR_TIME_S]) < 0.0:
		return _bad_option(OPTION_STUCK_CLEAR_TIME_S, "stuck clear time cannot be negative")
	if float(resolved[OPTION_SHORTCUT_MAX_JUMP_M]) < 0.0:
		return _bad_option(OPTION_SHORTCUT_MAX_JUMP_M, "jump threshold cannot be negative")
	if float(resolved[OPTION_MISSED_GATE_TOLERANCE_M]) < 0.0:
		return _bad_option(
			OPTION_MISSED_GATE_TOLERANCE_M,
			"missed-gate tolerance cannot be negative"
		)
	if float(resolved[OPTION_MISSED_GATE_WARNING_M]) < 0.0:
		return _bad_option(
			OPTION_MISSED_GATE_WARNING_M,
			"missed-gate warning distance cannot be negative"
		)
	if float(resolved[OPTION_MISSED_GATE_RESET_M]) < 0.0:
		return _bad_option(
			OPTION_MISSED_GATE_RESET_M,
			"missed-gate reset distance cannot be negative"
		)
	if float(resolved[OPTION_MISSED_GATE_RESET_S]) < 0.0:
		return _bad_option(
			OPTION_MISSED_GATE_RESET_S,
			"missed-gate reset time cannot be negative"
		)
	if float(resolved[OPTION_OFF_CORRIDOR_MIN_GAIN_M]) < 0.0:
		return _bad_option(
			OPTION_OFF_CORRIDOR_MIN_GAIN_M,
			"off-corridor minimum gain cannot be negative"
		)
	if float(resolved[OPTION_OFF_CORRIDOR_RESET_S]) < 0.0:
		return _bad_option(
			OPTION_OFF_CORRIDOR_RESET_S,
			"off-corridor reset time cannot be negative"
		)
	if float(resolved[OPTION_OFF_CORRIDOR_HYSTERESIS_M]) < 0.0:
		return _bad_option(
			OPTION_OFF_CORRIDOR_HYSTERESIS_M,
			"off-corridor hysteresis cannot be negative"
		)
	if float(resolved[OPTION_CORRIDOR_HALF_WIDTH_M]) < 0.0:
		return _bad_option(
			OPTION_CORRIDOR_HALF_WIDTH_M,
			"corridor half-width cannot be negative"
		)
	if float(resolved[OPTION_CORRIDOR_RUNOFF_M]) < 0.0:
		return _bad_option(OPTION_CORRIDOR_RUNOFF_M, "corridor runoff cannot be negative")

	if float(resolved[OPTION_MISSED_GATE_WARNING_M]) < float(resolved[OPTION_MISSED_GATE_TOLERANCE_M]):
		return _bad_option(
			OPTION_MISSED_GATE_WARNING_M,
			"warning distance must be at least the missed-gate tolerance"
		)
	if float(resolved[OPTION_MISSED_GATE_RESET_M]) < float(resolved[OPTION_MISSED_GATE_WARNING_M]):
		return _bad_option(
			OPTION_MISSED_GATE_RESET_M,
			"reset distance must be at least the warning distance"
		)
	return {"ok": true, "options": resolved}


static func _bad_option(p_key: String, p_message: String) -> Dictionary:
	return {
		"ok": false,
		"refusal": _refuse(
			Refusal.BAD_OPTIONS,
			p_message,
			{"option": p_key}
		),
	}


func _resolve_dt(p_dt_s: float) -> Dictionary:
	if p_dt_s < 0.0:
		return {"ok": true, "dt_s": 1.0 / _tick_rate_hz}
	if not is_finite(p_dt_s) or p_dt_s <= 0.0:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_TICK,
				"tick duration must be positive and finite (or negative for the default)",
				{"received": str(p_dt_s)}
			),
		}
	return {"ok": true, "dt_s": p_dt_s}


static func _resolve_race(p_race: Variant) -> Dictionary:
	if typeof(p_race) == TYPE_OBJECT and p_race is RaceState:
		var state: RaceState = p_race
		var participants := {}
		for participant in state.participants:
			var p = participant
			participants[p.participant_id] = {
				"progress_m": float(p.progress_m),
				"lap_index": int(p.lap_index),
				"next_gate_index": int(p.next_gate_index),
				"crossed_gate_indices": p.crossed_gate_indices.duplicate(),
			}
		return {
			"ok": true,
			"race": {
				"phase": state.phase_name,
				"tick_index": int(state.race_ticks),
				"participants": participants,
				"is_race_state": true,
			},
		}
	if typeof(p_race) == TYPE_DICTIONARY:
		var raw: Dictionary = p_race
		if not raw.has("phase"):
			return {
				"ok": false,
				"refusal": _refuse(Refusal.BAD_RACE, "race input is missing phase", {}),
			}
		var phase := phase_name_for(raw["phase"])
		if phase.is_empty():
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_RACE,
					"race phase is unknown",
					{"received": str(raw["phase"])}
				),
			}
		var tick_index := 0
		if raw.has("tick_index"):
			if not _is_finite_number(raw["tick_index"]):
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_RACE,
						"tick_index is not numeric",
						{}
					),
				}
			tick_index = int(raw["tick_index"])
			if tick_index < 0:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_RACE,
						"tick_index cannot be negative",
						{"tick_index": tick_index}
					),
				}
		var participants := {}
		if raw.has("participants"):
			var resolved := _resolve_race_participants(raw["participants"])
			if not bool(resolved["ok"]):
				return resolved
			participants = resolved["participants"]
		return {
			"ok": true,
			"race": {
				"phase": phase,
				"tick_index": tick_index,
				"participants": participants,
				"is_race_state": false,
			},
		}
	return {
		"ok": false,
		"refusal": _refuse(
			Refusal.BAD_RACE,
			"race input must be a RaceState or the documented equivalent dictionary",
			{"received_type": type_string(typeof(p_race))}
		),
	}


static func _resolve_race_participants(p_value: Variant) -> Dictionary:
	var participants := {}
	if typeof(p_value) == TYPE_DICTIONARY:
		for id in p_value:
			var record: Dictionary = p_value[id]
			if typeof(record) != TYPE_DICTIONARY:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_RACE,
						"race participant '%s' must be a dictionary" % str(id),
						{"participant_id": str(id)}
					),
				}
			var parsed := _parse_participant_record(record)
			if not bool(parsed["ok"]):
				return parsed
			participants[str(id)] = parsed["record"]
		return {"ok": true, "participants": participants}
	if typeof(p_value) == TYPE_ARRAY:
		for record in p_value:
			if typeof(record) != TYPE_DICTIONARY:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_RACE,
						"race participant record must be a dictionary",
						{}
					),
				}
			if not record.has("participant_id") or typeof(record["participant_id"]) != TYPE_STRING:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_RACE,
						"race participant record is missing a string participant_id",
						{}
					),
				}
			var parsed := _parse_participant_record(record)
			if not bool(parsed["ok"]):
				return parsed
			participants[str(record["participant_id"])] = parsed["record"]
		return {"ok": true, "participants": participants}
	return {
		"ok": false,
		"refusal": _refuse(
			Refusal.BAD_RACE,
			"race participants must be a dictionary or an array",
			{"received_type": type_string(typeof(p_value))}
		),
	}


static func _parse_participant_record(p_record: Dictionary) -> Dictionary:
	var record := {}
	if p_record.has("progress_m"):
		if not _is_finite_number(p_record["progress_m"]):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_RACE,
					"participant progress_m is not numeric",
					{}
				),
			}
		record["progress_m"] = float(p_record["progress_m"])
	if p_record.has("lap_index"):
		if not _is_finite_number(p_record["lap_index"]):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_RACE,
					"participant lap_index is not numeric",
					{}
				),
			}
		record["lap_index"] = int(p_record["lap_index"])
	if p_record.has("next_gate_index"):
		if not _is_finite_number(p_record["next_gate_index"]):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_RACE,
					"participant next_gate_index is not numeric",
					{}
				),
			}
		record["next_gate_index"] = int(p_record["next_gate_index"])
	if p_record.has("crossed_gate_indices"):
		if typeof(p_record["crossed_gate_indices"]) != TYPE_ARRAY:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_RACE,
					"participant crossed_gate_indices must be an array",
					{}
				),
			}
		var crossed: Array = p_record["crossed_gate_indices"]
		record["crossed_gate_indices"] = crossed.duplicate()
	if p_record.has("respawned"):
		if typeof(p_record["respawned"]) != TYPE_BOOL:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_RACE,
					"participant respawned must be a boolean",
					{}
				),
			}
		record["respawned"] = bool(p_record["respawned"])
	return {"ok": true, "record": record}


func _resolve_cars(p_cars: Variant, p_race: Dictionary) -> Dictionary:
	if typeof(p_cars) != TYPE_DICTIONARY and typeof(p_cars) != TYPE_ARRAY:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_CARS,
				"cars must be a dictionary keyed by participant id or an array of records",
				{"received_type": type_string(typeof(p_cars))}
			),
		}
	var race_participants: Dictionary = p_race["participants"]
	var raw_records: Array = []
	if typeof(p_cars) == TYPE_DICTIONARY:
		for id in p_cars:
			raw_records.append([str(id), p_cars[id]])
	else:
		for record in p_cars:
			if typeof(record) != TYPE_DICTIONARY:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_CARS,
						"car record must be a dictionary",
						{}
					),
				}
			if not record.has("participant_id") or typeof(record["participant_id"]) != TYPE_STRING:
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_CARS,
						"car record is missing a string participant_id",
						{}
					),
				}
			raw_records.append([str(record["participant_id"]), record])

	var cars: Array = []
	var missing: Array = []
	for entry in raw_records:
		var id := str(entry[0])
		var value: Variant = entry[1]
		if race_participants.size() > 0 and not race_participants.has(id):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.UNKNOWN_PARTICIPANT,
					"car names a participant absent from the race",
					{"participant_id": id}
				),
			}
		var resolved := _resolve_car_record(id, value)
		if not bool(resolved["ok"]):
			return resolved
		var record: Dictionary = resolved["record"]
		if race_participants.has(id):
			var race_record: Dictionary = race_participants[id]
			for key in ["progress_m", "lap_index", "next_gate_index", "crossed_gate_indices", "respawned"]:
				if not record.has(key) and race_record.has(key):
					record[key] = race_record[key]
		var validated := _validate_merged_car(id, record)
		if not bool(validated["ok"]):
			return validated
		cars.append(validated["record"])

	for id in race_participants:
		var present := false
		for car in cars:
			if str(car["participant_id"]) == str(id):
				present = true
				break
		if not present:
			missing.append(str(id))

	return {"ok": true, "cars": cars, "missing_cars": missing}


static func _resolve_car_record(p_id: String, p_value: Variant) -> Dictionary:
	var record := {"participant_id": p_id}
	var car_source: Variant = p_value
	if typeof(p_value) == TYPE_DICTIONARY:
		# Per-tick overrides may sit beside the car fields (inline record) or
		# beside a nested `car` record; both are accepted.
		for key in ["progress_m", "lap_index", "next_gate_index", "crossed_gate_indices", "respawned", "lateral_offset_m"]:
			if p_value.has(key):
				record[key] = p_value[key]
		if p_value.has("car"):
			car_source = p_value["car"]

	if typeof(car_source) == TYPE_OBJECT and car_source is CarState:
		var car: CarState = car_source
		if not car.is_finite():
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_CARS,
					"committed CarState is not finite",
					{"participant_id": p_id}
				),
			}
		record["position_m"] = car.position_m
		record["velocity_m_s"] = car.velocity_m_s
		record["heading_rad"] = float(car.heading_rad)
		record["grounded"] = bool(car.grounded)
	elif typeof(car_source) == TYPE_DICTIONARY:
		var car: Dictionary = car_source
		for key in ["position_m", "velocity_m_s", "heading_rad", "grounded"]:
			if not car.has(key):
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_CARS,
						"car record is missing '%s'" % key,
						{"participant_id": p_id, "missing_key": key}
					),
				}
		if typeof(car["position_m"]) != TYPE_VECTOR2:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_CARS,
					"car position_m must be a Vector2",
					{"participant_id": p_id}
				),
			}
		if typeof(car["velocity_m_s"]) != TYPE_VECTOR2:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_CARS,
					"car velocity_m_s must be a Vector2",
					{"participant_id": p_id}
				),
			}
		if not _is_finite_number(car["heading_rad"]):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_CARS,
					"car heading_rad must be finite",
					{"participant_id": p_id}
				),
			}
		if typeof(car["grounded"]) != TYPE_BOOL:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_CARS,
					"car grounded must be a boolean",
					{"participant_id": p_id}
				),
			}
		record["position_m"] = car["position_m"]
		record["velocity_m_s"] = car["velocity_m_s"]
		record["heading_rad"] = float(car["heading_rad"])
		record["grounded"] = bool(car["grounded"])
	else:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_CARS,
				"car must be a CarState or a car dictionary",
				{"participant_id": p_id, "received_type": type_string(typeof(car_source))}
			),
		}

	if record.has("lateral_offset_m"):
		if not _is_finite_number(record["lateral_offset_m"]):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_CARS,
					"lateral_offset_m must be finite",
					{"participant_id": p_id}
				),
			}
		record["lateral_offset_m"] = float(record["lateral_offset_m"])
	if record.has("respawned") and typeof(record["respawned"]) != TYPE_BOOL:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_CARS,
				"respawned must be a boolean",
				{"participant_id": p_id}
			),
		}
	return {"ok": true, "record": record}


func _validate_merged_car(p_id: String, p_record: Dictionary) -> Dictionary:
	if not p_record.has("progress_m"):
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_TICK,
				"car has no committed progress_m",
				{"participant_id": p_id}
			),
		}
	var progress := float(p_record["progress_m"])
	if not is_finite(progress):
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_TICK,
				"car progress_m must be finite",
				{"participant_id": p_id}
			),
		}
	if progress < -PROGRESS_TOLERANCE_M or progress > _lap_length_m + PROGRESS_TOLERANCE_M:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_TICK,
				"car progress_m is outside the course",
				{"participant_id": p_id, "progress_m": progress, "lap_length_m": _lap_length_m}
			),
		}

	var lap_index := 0
	if p_record.has("lap_index"):
		lap_index = int(p_record["lap_index"])
		if lap_index < 0:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_TICK,
					"car lap_index cannot be negative",
					{"participant_id": p_id, "lap_index": lap_index}
				),
			}

	var next_gate_index := -1
	if p_record.has("next_gate_index"):
		next_gate_index = int(p_record["next_gate_index"])
		if next_gate_index < 0 or next_gate_index > _gates.size():
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_TICK,
					"car next_gate_index is outside the gate model",
					{
						"participant_id": p_id,
						"next_gate_index": next_gate_index,
						"gate_count": _gates.size(),
					}
				),
			}
	elif p_record.has("crossed_gate_indices"):
		if typeof(p_record["crossed_gate_indices"]) != TYPE_ARRAY:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_TICK,
					"car crossed_gate_indices must be an array",
					{"participant_id": p_id}
				),
			}
		var crossed := {}
		for value in p_record["crossed_gate_indices"]:
			if not _is_finite_number(value):
				return {
					"ok": false,
					"refusal": _refuse(
						Refusal.BAD_TICK,
						"car crossed gate index is not numeric",
						{"participant_id": p_id}
					),
				}
			crossed[int(value)] = true
		p_record["crossed_gate_indices"] = crossed
		next_gate_index = 0
		while crossed.has(next_gate_index):
			next_gate_index += 1
	else:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_TICK,
				"car has neither next_gate_index nor crossed_gate_indices",
				{"participant_id": p_id}
			),
		}
	p_record["next_gate_index"] = next_gate_index
	p_record["progress_m"] = progress
	p_record["lap_index"] = lap_index
	return {"ok": true, "record": p_record}


static func phase_name_for(p_phase: Variant) -> String:
	if typeof(p_phase) == TYPE_STRING:
		var name := (p_phase as String).to_lower()
		if name in [PHASE_GRID, PHASE_COUNTDOWN, PHASE_RUNNING, PHASE_FINISHED]:
			return name
		return ""
	if typeof(p_phase) == TYPE_INT and PHASE_NAMES.has(p_phase):
		return str(PHASE_NAMES[p_phase])
	return ""


static func _is_finite_number(p_value: Variant) -> bool:
	if typeof(p_value) != TYPE_FLOAT and typeof(p_value) != TYPE_INT:
		return false
	var value := float(p_value)
	return not is_nan(value) and not is_inf(value)


static func _is_number(p_value: Variant) -> bool:
	return typeof(p_value) == TYPE_FLOAT or typeof(p_value) == TYPE_INT


static func _ok(p_diagnostic: Dictionary = {}) -> Dictionary:
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": p_diagnostic,
	}


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic,
	}
