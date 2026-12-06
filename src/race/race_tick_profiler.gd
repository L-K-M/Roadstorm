class_name RaceTickProfiler
extends RefCounted
## Development-only wall-clock phase timing for running Jolt race ticks.
##
## The backend and motion tick hold a null profiler by default and skip every
## timing call, so ordinary races pay one null check per phase boundary. A lab
## attaches an instance explicitly. Timing only reads the monotonic clock and
## writes this object; it never reads or changes simulation state, so profiled
## and unprofiled races must produce identical traces.
##
## Phases are chained laps: `lap(phase)` charges the time since the previous
## boundary to `phase`. Per-tick phase totals therefore sum exactly to the
## measured tick total, with microsecond resolution per boundary.

enum Phase {
	RANKING, ## Pre-advance ranking read.
	CAPTURE, ## Per-car rollback checkpoint and held/projection checks.
	SUPPORT, ## Ground-support sensing (five ray queries on a cache miss).
	OBSERVATION, ## ClassicPlanner observation assembly.
	PLANNER, ## 5 Hz ClassicPlanner plan, including its own follow call.
	FOLLOWER, ## Per-tick intent following.
	MOTOR, ## Drift phase and ArcadeMotor proposal.
	PROPOSAL, ## Route frame, support height and motion input assembly.
	STATIC_PLAN, ## Initial static sweeps and endpoint overlap checks.
	PAIR_RESOLVER, ## CarCarResolver solve, including its static probes.
	FINAL_PLAN, ## Post-resolver travel and correction replanning.
	BODY_COMMIT, ## Body writes through move_and_collide and result checks.
	RETRY, ## Yaw retries and invalid-world recovery resubmissions.
	ROUTE_SWEEP, ## Route projection sweep and gate crossings.
	COMMIT_STATE, ## Runtime car/state publication and grounded refresh.
	RULES, ## RaceRules.advance_tick.
	RULE_DECISIONS, ## Rules decisions, rules recovery and tick inputs.
	STATE_ADVANCE, ## RaceState.advance_tick.
	TELEMETRY, ## Telemetry record, proximity pairs and impact feed.
}

const PHASE_COUNT := 19

var _mark_us := 0
var _tick_start_us := 0
var _current := PackedInt64Array()
var _active := false
# One PackedInt64Array per phase; element i belongs to recorded tick i.
var _samples: Array[PackedInt64Array] = []
var _totals := PackedInt64Array()
var _replan_ticks := PackedByteArray()
var _current_replan := false


func _init() -> void:
	assert(Phase.size() == PHASE_COUNT)
	_current.resize(PHASE_COUNT)
	for _phase in range(PHASE_COUNT):
		_samples.append(PackedInt64Array())


static func phase_name(p_phase: int) -> String:
	return Phase.keys()[p_phase].to_lower()


func begin_tick() -> void:
	_current.fill(0)
	_current_replan = false
	_active = true
	_tick_start_us = Time.get_ticks_usec()
	_mark_us = _tick_start_us


## Charge the time since the previous boundary to `p_phase`.
func lap(p_phase: int) -> void:
	var now := Time.get_ticks_usec()
	_current[p_phase] += now - _mark_us
	_mark_us = now


func note_replan() -> void:
	_current_replan = true


## Records a completed or refused tick. Unattributed time after the last
## boundary is charged to telemetry, the final phase of a running tick.
func end_tick() -> void:
	if not _active:
		return
	lap(Phase.TELEMETRY)
	_active = false
	for phase in range(PHASE_COUNT):
		_samples[phase].append(_current[phase])
	_totals.append(_mark_us - _tick_start_us)
	_replan_ticks.append(1 if _current_replan else 0)


func tick_count() -> int:
	return _totals.size()


func totals_us() -> PackedInt64Array:
	return _totals


func phase_samples_us(p_phase: int) -> PackedInt64Array:
	return _samples[p_phase]


func replan_flags() -> PackedByteArray:
	return _replan_ticks
