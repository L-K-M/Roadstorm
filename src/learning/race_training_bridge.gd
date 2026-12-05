class_name RaceTrainingBridge
extends RefCounted
## Local-only, synchronous training seam over the committed RaceSimulation.
##
## The caller owns progress, tuning and initial participants. reset() rebuilds
## the simulation from its exact initial-state capture, so it restores cars,
## gates, timers, planner/rules history, contact/recovery, events and counters.
## No frame, timer, thread or process advances state between step() calls.

const RaceSimulation := preload("res://src/race/race_simulation.gd")
const RaceState := preload("res://src/race/race_state.gd")
const RaceRules := preload("res://src/race/race_rules.gd")
const DriverCommand := preload("res://src/simulation/driver_command.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const RoadstormerIntent := preload("res://src/learning/roadstormer_intent.gd")
const RaceMotionTick := preload("res://src/race/race_motion_tick.gd")
const ImpactEvent := preload("res://src/simulation/impact_event.gd")

const PROTOCOL_VERSION := "roadstorm.training_bridge.v1"
const OBSERVATION_SCHEMA := "1.0.0"
const OBSERVATION_LAYOUT := "ai_shared_v1"
const NORMALIZATION_REVISION := "ai_shared_v1_norm"
const REWARD_REVISION := "roadstorm.reward.m4b2_spike.v1"
const OBSERVATION_LAYOUT_V2 := "ai_shared_v2"
const NORMALIZATION_REVISION_V2 := "ai_shared_v2_norm"
const REWARD_REVISION_V2 := "roadstorm.reward.m4b3_conditioned.v1"
const REWARD_COMPONENTS_V2 := ["progress", "clean_pass", "recovery", "off_road_decision",
	"no_progress", "valid_finish", "contact", "heavy_contact", "lane_reversal", "surge_bonus", "switch_bonus"]
const REWARD_UNAVAILABLE_V2 := ["contact", "heavy_contact", "lane_reversal"]
## Plan section 7 no-progress window. A qualifying decision ends below 2 m/s
## with under 0.5 m of valid forward progress, outside the 12-tick
## post-recovery grace. Each qualifying decision pays -0.02 until ten have been
## charged in the current contiguous window, then zero, so the window total is
## capped at -0.20. Only >=0.5 m of valid progress, reset or termination ends
## the window; grace and non-qualifying stalls neither charge nor reset it.
const NO_PROGRESS_PENALTY := -0.02
const NO_PROGRESS_WINDOW_CHARGES := 10
const NO_PROGRESS_MAX_FINAL_SPEED_M_S := 2.0
const NO_PROGRESS_MIN_FORWARD_M := 0.5
const NO_PROGRESS_RECOVERY_GRACE_TICKS := 12
const ACTION_NAMES := ["steer", "throttle", "brake", "handbrake"]
const INTENT_ACTION_NAMES := ["lateral_target", "desired_speed_fraction", "commitment", "drift_preference"]
const TICK_RATE_HZ := 60.0
const DECISION_TICKS := 12
const DECISION_IMPACT_SCHEMA := "roadstorm.jolt_decision_impact.v1"
const MAX_EPISODE_TICKS := 1000000
const TRAFFIC_AGES := {"rookie": 18, "racer": 12, "expert": 7}
const TRAFFIC_HISTORY_TICKS := 180

## M4B.2 feasibility reward, deliberately limited to committed signals.
## Positive valid progress /10 m, clipped to [-1,1.5]; one clean realized pass
## +0.5; proximity is diagnostic and pays zero (coefficient 0.0); off-road
## decision -0.2;
## each recovery -3; terminal valid finish +2. Heavy contacts, lane reversals
## and style bonuses are unavailable in this route-local simulation and pay 0.
const REWARD_COEFFICIENTS := {
	"progress_per_m": 0.1,
	"progress_min": -1.0,
	"progress_max": 1.5,
	"clean_pass": 0.5,
	"proximity_contact": 0.0,
	"off_road_decision": -0.2,
	"recovery": -3.0,
	"valid_finish": 2.0,
}

var progress: CourseProgress.Progress
var tuning_by_id: Dictionary
var base_participants: Array
var base_options: Dictionary = {}
var training_id := ""
var simulation: RaceSimulation
var initial_capture: Dictionary = {}
var episode_steps := 0
var elapsed_ticks := 0
var terminal := false
var truncated := false
var termination_reason := ""
var last_error := ""
var _traffic_history: Array[Dictionary] = []
var _last_reward: Dictionary = {}
var _last_observation: Dictionary = {}
var _last_command: DriverCommand
var _paid_passes: Dictionary = {}
var _paid_surge: Dictionary = {}
var _paid_switch: Dictionary = {}
var _off_road_paid := false
var _reset_generation := 0
var _episode_id := ""
var _episode_namespace := ""
var observation_layout_revision := OBSERVATION_LAYOUT
var normalization_revision := NORMALIZATION_REVISION
var reward_revision := REWARD_REVISION
var _last_attempt_tick := -1
var _distance_window: Array[Dictionary] = []
var _no_progress_decisions := 0
var _last_recovery_tick := -1000000
var _executed_history: Array[Dictionary] = []
var _history_recovery_count := 0
var _recovery_events: Array[Dictionary] = []
var action_decode_revision := ""
var style := "none"
var _intent := RoadstormerIntent.new()
var _last_intent_telemetry: Dictionary = {}
var _decision_impact_enabled := false
var _decision_impact: Dictionary = {}


## Explicit, local-only Jolt decision diagnostic. Disabled by default and
## excluded from observations, rewards, protocol responses when disabled,
## state digests and lifecycle behavior. Enabling/clearing never ticks state.
func set_decision_impact_diagnostic(p_enabled: bool) -> void:
	_decision_impact_enabled = p_enabled
	_decision_impact.clear()


## A deep copy of the most recent attempted decision, or {} when disabled.
func decision_impact_diagnostic() -> Dictionary:
	return _decision_impact.duplicate(true) if _decision_impact_enabled else {}


static func _valid_episode_namespace(p_value: Variant) -> bool:
	if typeof(p_value) != TYPE_STRING or p_value.length() > 64:
		return false
	var allowed := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"
	for character in p_value:
		if not allowed.contains(character):
			return false
	return true


static func configure(
	p_progress: CourseProgress.Progress,
	p_participants: Array,
	p_tuning_by_id: Dictionary,
	p_training_id: String,
	p_options: Dictionary = {}
) -> Dictionary:
	if p_progress == null or typeof(p_participants) != TYPE_ARRAY or p_participants.is_empty():
		return _error("invalid_course_or_participants", "course and non-empty participants are required")
	if p_training_id.is_empty():
		return _error("invalid_participant", "training_id is required")
	var found_training_id := false
	for record in p_participants:
		if str(record.get("participant_id", "")) == p_training_id:
			found_training_id = true
			break
	if not found_training_id:
		return _error("unknown_participant", "training_id is not in the roster")
	var episode_namespace: Variant = p_options.get("episode_namespace", "")
	if not _valid_episode_namespace(episode_namespace):
		return _error("invalid_episode_namespace", "episode namespace must contain at most 64 ASCII letters, digits, underscores or hyphens")
	var bridge: RefCounted = load("res://src/learning/race_training_bridge.gd").new()
	bridge._episode_namespace = episode_namespace
	bridge.progress = p_progress
	bridge.base_participants = p_participants.duplicate(true)
	bridge.tuning_by_id = p_tuning_by_id.duplicate()
	bridge.training_id = p_training_id
	bridge.base_options = p_options.duplicate()
	bridge.observation_layout_revision = str(p_options.get("observation_layout_revision", OBSERVATION_LAYOUT))
	bridge.normalization_revision = str(p_options.get("normalization_revision",
		NORMALIZATION_REVISION_V2 if bridge.observation_layout_revision == OBSERVATION_LAYOUT_V2 else NORMALIZATION_REVISION))
	bridge.reward_revision = str(p_options.get("reward_revision",
		REWARD_REVISION_V2 if bridge.observation_layout_revision == OBSERVATION_LAYOUT_V2 else REWARD_REVISION))
	if bridge.observation_layout_revision not in [OBSERVATION_LAYOUT, OBSERVATION_LAYOUT_V2]:
		return _error("unknown_observation_layout", "unsupported observation layout")
	if bridge.normalization_revision not in [NORMALIZATION_REVISION, NORMALIZATION_REVISION_V2]:
		return _error("unknown_normalization_revision", "unsupported normalization revision")
	if bridge.reward_revision not in [REWARD_REVISION, REWARD_REVISION_V2]:
		return _error("unknown_reward_revision", "unsupported reward revision")
	var v2_layout: bool = bridge.observation_layout_revision == OBSERVATION_LAYOUT_V2
	if v2_layout != (bridge.normalization_revision == NORMALIZATION_REVISION_V2) \
			or v2_layout != (bridge.reward_revision == REWARD_REVISION_V2):
		return _error("inconsistent_revisions", "layout, normalization and reward revisions must match")
	var reset_result: Dictionary = bridge.reset(0)
	if not bool(reset_result["ok"]):
		return reset_result
	return {"ok": true, "bridge": bridge}


func reset(p_seed: int = 0, p_difficulty: String = "") -> Dictionary:
	# The host owns Jolt bodies and must detach them before replacing a simulation.
	if simulation != null and simulation.jolt_backend != null:
		return _error("jolt_backend_attached", "detach the Jolt backend and its bodies before reset")
	var options := base_options.duplicate()
	if not p_difficulty.is_empty():
		if not p_difficulty in ["rookie", "racer", "expert"]:
			return _error("invalid_difficulty", "unknown scenario difficulty")
		base_options["difficulty"] = p_difficulty
		options["difficulty"] = p_difficulty
	options["seed"] = p_seed
	# Bridge contract selectors are not RaceSimulation recipe options.
	options.erase("observation_layout_revision")
	options.erase("normalization_revision")
	options.erase("reward_revision")
	options.erase("episode_namespace")
	var restored := RaceSimulation.restore_initial(initial_capture, progress, tuning_by_id) if not initial_capture.is_empty() else {}
	if restored.is_empty():
		var built := RaceSimulation.build(progress, base_participants, tuning_by_id, options)
		if not bool(built["ok"]):
			return _error("reset_build_failed", str(built.get("error", "simulation build failed")))
		simulation = built["simulation"]
		initial_capture = simulation.initial_state()
	elif bool(restored.get("ok", false)):
		if int(initial_capture["seed"]) != p_seed or str(initial_capture.get("options", {}).get("difficulty", "racer")) != str(options.get("difficulty", "racer")):
			# A new seed is a new deterministic initial scenario, not a mid-race
			# restore. Rebuild all participants and capture the new baseline.
			var seeded := RaceSimulation.build(progress, base_participants, tuning_by_id, options)
			if not bool(seeded.get("ok", false)):
				return _error("reset_build_failed", str(seeded.get("error", "seed build failed")))
			simulation = seeded["simulation"]
			initial_capture = simulation.initial_state()
		else:
			simulation = restored["simulation"]
	else:
		return _error("reset_restore_failed", str(restored.get("error", "restore failed")))
	episode_steps = 0
	elapsed_ticks = 0
	terminal = false
	truncated = false
	termination_reason = ""
	last_error = ""
	_decision_impact.clear()
	_reset_generation += 1
	# The generation makes every v2 episode in one bridge lifetime (one run)
	# distinct, including repeated resets of the same seed. It stays
	# deterministic, so fresh bridges built the same way replay equal digests.
	_episode_id = "%s:%d:%s:%d" % [training_id, p_seed, simulation.difficulty, _reset_generation] \
		if observation_layout_revision == OBSERVATION_LAYOUT_V2 else "%d:%d" % [p_seed, _reset_generation]
	if not _episode_namespace.is_empty():
		_episode_id += ":" + _episode_namespace
	_intent.reset()
	_last_intent_telemetry = {}
	_last_attempt_tick = -1
	_distance_window.clear()
	_no_progress_decisions = 0
	_last_recovery_tick = -1000000
	_traffic_history.clear()
	_executed_history.clear()
	_history_recovery_count = 0
	_recovery_events.clear()
	_record_traffic()
	_paid_passes.clear()
	_paid_surge.clear()
	_paid_switch.clear()
	_off_road_paid = false
	_distance_window.append({"tick": simulation.state.race_ticks, "delta": 0.0})
	_last_reward = {}
	_last_observation = observation()
	var response := {"ok": true, "observation": _last_observation.duplicate(true), "reward": 0.0,
		"terminated": false, "truncated": false, "elapsed_ticks": 0, "episode_steps": 0,
		"termination_reason": "", "state_digest": state_digest(), "initial_digest": RaceSimulation.digest(initial_capture),
		"scenario_family": "", "scenario_difficulty": simulation.difficulty,
		"recovery_events": _recovery_events.duplicate(true) if observation_layout_revision == OBSERVATION_LAYOUT_V2 else []}
	if reward_revision == REWARD_REVISION_V2:
		response["reward_details"] = reset_reward_details()
		response["reward_revision"] = reward_revision
		response["episode_id"] = _episode_id
	return response


## Zero-valued v2 reward contract for reset responses: the exact preregistered
## component key set and revision, so consumers validate one shape everywhere.
func reset_reward_details() -> Dictionary:
	var components := {}
	for name in REWARD_COMPONENTS_V2:
		components[name] = 0.0
	return {"total": 0.0, "components": components, "revision": REWARD_REVISION_V2,
		"unavailable": REWARD_UNAVAILABLE_V2.duplicate(), "episode_id": _episode_id}


## Applies one continuous four-value command for exactly twelve logical ticks,
## or stops on the first terminal/capped tick. Terminal observations are
## assembled after the ending tick has been committed.
func step(p_action: Array) -> Dictionary:
	if not action_decode_revision.is_empty():
		return _error("mixed_action_mode", "raw step is unavailable in an intent episode")
	if not _valid_action(p_action):
		return _error("invalid_action", "action must be four finite numbers in [-1,1]")
	# Steer is bipolar. Throttle/brake/handbrake use the documented bipolar
	# transport encoding and decode to DriverCommand's [0,1] channels.
	var command := DriverCommand.create(p_action[0], (p_action[1] + 1.0) * 0.5,
		(p_action[2] + 1.0) * 0.5, (p_action[3] + 1.0) * 0.5)
	if command == null:
		return _error("invalid_action", "DriverCommand refused the action")
	return _step_command(command, float(p_action[0]))


## Explicit v2 intent action entry point. No raw-control fallback is allowed.
## The returned executed_command and intent_telemetry come from the same decode;
## callers must not decode separately for instrumentation.
func step_intent(p_action: Array) -> Dictionary:
	if action_decode_revision != RoadstormerIntent.ACTION_REVISION:
		return _error("unknown_action_contract", "step_intent requires roadstorm.intent_action.v2")
	if observation_layout_revision == OBSERVATION_LAYOUT_V2 and style not in ["surge", "switch"]:
		return _error("invalid_style", "v2 intent requires an explicit Surge or Switch one-hot")
	if not _valid_action(p_action):
		return _error("invalid_action", "intent action must be four finite numbers in [-1,1]")
	if simulation == null:
		return _error("not_reset", "reset must succeed before step")
	if terminal:
		return _error("episode_done", "terminal episode requires reset")
	var observation := observation()
	var decoded := _intent.decode(observation, p_action, decode_context())
	if not bool(decoded.get("ok", false)):
		last_error = str(decoded.get("error", "intent decode refused"))
		return _error("intent_refused", last_error)
	_last_intent_telemetry = _intent.telemetry()
	var result := _step_command(decoded["command"], decoded["command"].steer)
	if not bool(result.get("ok", false)):
		return result
	result["executed_command"] = {"steer": decoded["command"].steer,
		"throttle": decoded["command"].throttle, "brake": decoded["command"].brake,
		"handbrake": decoded["command"].handbrake}
	result["intent_telemetry"] = _last_intent_telemetry.duplicate(true)
	return result


func decode_context() -> Dictionary:
	if simulation == null:
		return {}
	var runtime: RaceSimulation.CarRuntime = simulation.cars[training_id]
	return {"road_width_m": float(simulation._frame_at(runtime.station_m)["width_m"]),
		"car_width_m": 1.8,
		"top_speed_m_s": float(simulation.tuning_by_id[training_id].acceleration_curve.back().speed_m_s)}


func _step_command(command: DriverCommand, executed_steer: float) -> Dictionary:
	if simulation == null:
		return _error("not_reset", "reset must succeed before step")
	if terminal:
		return _error("episode_done", "terminal episode requires reset")
	_last_command = command
	if simulation.state.phase == RaceState.Phase.GRID:
		var started := simulation.state.begin_countdown()
		if not bool(started["ok"]):
			return _error("countdown_failed", str(started.get("error", "countdown failed")))
	var telemetry_start := simulation.telemetry.size()
	if observation_layout_revision == OBSERVATION_LAYOUT_V2:
		_note_realized_attempt(executed_steer)
	var before := _training_record(simulation._logical_ticks())
	var start_ticks := simulation._logical_ticks()
	var target_ticks := start_ticks + DECISION_TICKS
	var cap := int(simulation.max_ticks)
	var consumed := 0
	var tick_failure := ""
	_begin_decision_impact(start_ticks)
	var participant: RaceState.RaceParticipant = simulation.state.participant(training_id)
	while simulation._logical_ticks() < target_ticks:
		if participant.status == RaceState.ParticipantStatus.FINISHED or simulation.state.is_finished or simulation._logical_ticks() >= cap:
			break
		var expected_logical := simulation._logical_ticks()
		# The phase and race clock must come from before the tick. The final
		# countdown tick can leave RUNNING state with race_ticks == 0, and the
		# logical clock does not advance during countdown at all.
		var pre_phase := simulation.state.phase
		var pre_race_tick := simulation.state.race_ticks
		var result := simulation._step_tick({training_id: {
			"steer": command.steer, "throttle": command.throttle,
			"brake": command.brake, "handbrake": command.handbrake,
		}})
		if not bool(result["ok"]):
			tick_failure = str(result.get("error", "tick failed"))
			last_error = tick_failure
			_record_decision_impact_failure(expected_logical, pre_phase, pre_race_tick, tick_failure)
			break
		consumed += 1
		# Copy before the next synchronous tick replaces last_result/report.
		_capture_decision_impact(expected_logical, pre_phase, pre_race_tick)
		# Capture immediately after each commit, while runtimes still belong
		# to the tick reported by this telemetry record.
		_record_traffic()
		participant = simulation.state.participant(training_id)
		if int(simulation.cars[training_id].recovery_count) != _history_recovery_count:
			# Recovery invalidates history once. The newly executed target is
			# fresh post-reset evidence, not a continuation of the old episode.
			_executed_history.clear()
			var new_recoveries: int = int(simulation.cars[training_id].recovery_count) - _history_recovery_count
			_history_recovery_count = int(simulation.cars[training_id].recovery_count)
			_last_attempt_tick = -1
			_distance_window.clear()
			_last_recovery_tick = simulation.state.race_ticks
			if observation_layout_revision == OBSERVATION_LAYOUT_V2:
				var runtime: RaceSimulation.CarRuntime = simulation.cars[training_id]
				# Open-table grids can sit behind station zero. Recovery bins cover the route.
				var event_station_m := clampf(runtime.station_m, 0.0, progress.lap_length_m)
				for recovery_index in range(new_recoveries):
					_recovery_events.append({"episode_id": _episode_id, "participant_id": training_id,
						"recovery_count": _history_recovery_count - new_recoveries + recovery_index + 1,
						"tick": simulation._logical_ticks(),
						"lap_index": participant.lap_index,
						"station_m": event_station_m,
						"route_bin": int(floor(event_station_m / 100.0)),
						"course_revision": progress.revision, "difficulty": simulation.difficulty})
	# One executed normalized target per decision, not per physics tick.
	_executed_history.append({"tick": simulation.state.race_ticks, "steer": executed_steer})
	while not _executed_history.is_empty() and simulation.state.race_ticks - int(_executed_history[0]["tick"]) > 180:
		_executed_history.pop_front()
	elapsed_ticks = simulation._logical_ticks() - start_ticks
	episode_steps += 1
	var ticks: Array = simulation.telemetry.slice(telemetry_start)
	_last_observation = observation()
	_last_reward = reward_for(ticks, before) if reward_revision == REWARD_REVISION else reward_for_v2(ticks, before)
	truncated = simulation._logical_ticks() >= cap and not simulation.state.is_finished
	terminal = participant.status == RaceState.ParticipantStatus.FINISHED or simulation.state.is_finished or truncated or not tick_failure.is_empty()
	if not tick_failure.is_empty():
		termination_reason = "environment_error"
	elif participant.status == RaceState.ParticipantStatus.FINISHED:
		termination_reason = "participant_finished"
	elif simulation.state.is_finished:
		termination_reason = str(simulation.state.end_reason)
	elif truncated:
		termination_reason = "tick_limit"
	else:
		termination_reason = ""
	if terminal and reward_revision == REWARD_REVISION_V2:
		# Termination closes the no-progress window after the ending decision
		# has been charged under the ordinary rule.
		_no_progress_decisions = 0
	var response := _response()
	_finish_decision_impact()
	if _decision_impact_enabled:
		response["decision_impact_diagnostic"] = decision_impact_diagnostic()
	response["consumed_ticks"] = consumed
	if not tick_failure.is_empty():
		response["ok"] = false
		response["error"] = "environment_error"
		response["detail"] = tick_failure
	return response


func _begin_decision_impact(p_start_tick: int) -> void:
	if not _decision_impact_enabled:
		return
	_decision_impact = {"schema": DECISION_IMPACT_SCHEMA, "enabled": true,
		"episode_steps": episode_steps + 1, "start_logical_tick": p_start_tick,
		"end_logical_tick": p_start_tick, "records": [], "complete": false,
		"committed_tick_count": 0, "unavailable_tick_count": 0,
		"refusal_tick_count": 0, "failed_tick_count": 0,
		"countdown_tick_count": 0, "overflow_tick_count": 0}


func _capture_decision_impact(p_logical_tick: int, p_pre_phase: int, p_pre_race_tick: int) -> void:
	if not _decision_impact_enabled:
		return
	var record := _decision_tick_record(p_logical_tick, p_pre_phase, p_pre_race_tick)
	if p_pre_phase != RaceState.Phase.RUNNING:
		# The final countdown tick leaves RUNNING state, so the post-step phase
		# cannot decide whether this tick had running motion attribution.
		record["status"] = "countdown" if p_pre_phase == RaceState.Phase.COUNTDOWN else "not_running"
		record["attribution"] = "unavailable"
		record["reason"] = "pre-step phase has no running motion attribution"
		_append_decision_tick(record)
		return
	var backend := simulation.jolt_backend
	if backend == null:
		record["attribution"] = "unavailable"
		record["reason"] = "Jolt backend unavailable"
		_append_decision_tick(record)
		return
	var motion_tick := p_pre_race_tick
	var post_phase := simulation.state.phase
	if (post_phase != RaceState.Phase.RUNNING and post_phase != RaceState.Phase.FINISHED) \
			or simulation.state.race_ticks != motion_tick + 1:
		record["attribution"] = "unavailable"
		record["reason"] = "post-step race tick did not advance once from the captured running tick"
		_append_decision_tick(record)
		return
	var result := backend.last_result
	if result == null:
		record["attribution"] = "unavailable"
		record["reason"] = "null motion result"
		_append_decision_tick(record)
		return
	record["result_tick"] = result.tick_index
	record["result_status"] = result.status
	if not result.ok or result.status != RaceMotionTick.Status.COMMITTED or result.rolled_back \
			or result.tick_index != motion_tick:
		record["attribution"] = "unavailable"
		record["reason"] = "motion result is not a matching committed running tick"
		_append_decision_tick(record)
		return
	record["status"] = "committed"
	if backend.impact_feed == null or backend.impact_feed.last_report_tick() != motion_tick:
		record["attribution"] = "unavailable"
		record["reason"] = "impact report is not bound to the committed tick"
		_append_decision_tick(record)
		return
	record["report_tick"] = backend.impact_feed.last_report_tick()
	var report := backend.last_impact_report
	if report == null:
		var refusal := backend.impact_feed.last_refusal()
		if refusal.is_empty():
			# The production feed intentionally allocates no report for clean ticks.
			record["attribution"] = "no_contact"
		else:
			# A null refusal has no report array; capture only the available string.
			record["attribution"] = "refused"
			record["reason"] = refusal
			record["refused"] = [refusal]
		_append_decision_tick(record)
		return
	record["refused"] = report.refused.duplicate()
	record["coalesced"] = report.coalesced
	var event_ids := {}
	var capacity := backend.impact_feed.ledger.per_tick_capacity()
	for event in report.published:
		if event == null or not event.committed or not event.is_valid() or event.tick_index != motion_tick:
			record["attribution"] = "unavailable"
			record["reason"] = "published event is not valid and committed at this tick"
			record["published"] = []
			_append_decision_tick(record)
			return
		if event_ids.has(event.event_id):
			record["attribution"] = "unavailable"
			record["reason"] = "duplicate published event identity"
			record["published"] = []
			_append_decision_tick(record)
			return
		event_ids[event.event_id] = true
		record["published"].append(_decision_event_record(event))
	if record["published"].size() > capacity:
		record["attribution"] = "unavailable"
		record["reason"] = "published report exceeds the feed per-tick limit"
		record["published"] = []
	elif not report.refused.is_empty():
		record["attribution"] = "refused"
	elif not record["published"].is_empty():
		record["attribution"] = "published"
	elif report.coalesced > 0:
		# An empty published list with coalescing is sustained contact that the
		# feed deliberately did not republish, not an absence of contact.
		record["attribution"] = "coalesced"
		record["reason"] = "sustained contact coalesced; no new event published"
	else:
		record["attribution"] = "no_contact"
	_append_decision_tick(record)


func _decision_tick_record(p_logical_tick: int, p_pre_phase: int, p_pre_race_tick: int) -> Dictionary:
	return {"logical_tick": p_logical_tick, "race_tick": p_pre_race_tick,
		"phase": RaceState.PHASE_NAMES.get(p_pre_phase, "unknown_phase_%d" % p_pre_phase),
		"status": "successful", "attribution": "unavailable", "result_tick": null,
		"result_status": null, "report_tick": null, "published": [], "refused": [],
		"coalesced": 0, "reason": ""}


## One step can execute the full configured countdown and then twelve running
## ticks because countdown_ticks is constant and the logical clock does not
## move until race ticks begin. Successful countdown calls have no running
## motion attribution: they are counted in countdown_tick_count and never
## consume a record. Running and failed ticks keep at most DECISION_TICKS
## records in commit order; any later tick increments overflow_tick_count so a
## bound breach is visible instead of silently truncating late impacts.
## complete means every running tick was committed with an attributable
## report, no tick failed, refused or became unavailable, and no record
## overflowed. Countdown calls are excluded from attribution by design.
func _append_decision_tick(p_record: Dictionary) -> void:
	if not _decision_impact_enabled:
		return
	if p_record["status"] == "countdown":
		_decision_impact["countdown_tick_count"] = int(_decision_impact["countdown_tick_count"]) + 1
	else:
		var records: Array = _decision_impact["records"]
		if records.size() < DECISION_TICKS:
			records.append(p_record)
		else:
			_decision_impact["overflow_tick_count"] = int(_decision_impact["overflow_tick_count"]) + 1
	_decision_impact["end_logical_tick"] = simulation._logical_ticks()


func _record_decision_impact_failure(p_logical_tick: int, p_pre_phase: int, p_pre_race_tick: int, p_reason: String) -> void:
	if not _decision_impact_enabled:
		return
	var record := _decision_tick_record(p_logical_tick, p_pre_phase, p_pre_race_tick)
	record["status"] = "failed"
	record["attribution"] = "failed"
	record["reason"] = p_reason
	_append_decision_tick(record)


func _finish_decision_impact() -> void:
	if not _decision_impact_enabled:
		return
	var records: Array = _decision_impact["records"]
	var overflow := int(_decision_impact["overflow_tick_count"])
	var committed := 0
	var unavailable := 0
	var refused := 0
	var failed := 0
	for record in records:
		if record["status"] == "committed":
			committed += 1
		if record["attribution"] in ["unavailable", "failed"]:
			unavailable += 1
		if record["attribution"] == "refused":
			refused += 1
		if record["status"] == "failed":
			failed += 1
	_decision_impact["committed_tick_count"] = committed
	_decision_impact["unavailable_tick_count"] = unavailable
	_decision_impact["refusal_tick_count"] = refused
	_decision_impact["failed_tick_count"] = failed
	_decision_impact["complete"] = failed == 0 and unavailable == 0 and refused == 0 \
		and overflow == 0 and records.size() == elapsed_ticks and elapsed_ticks <= DECISION_TICKS


func _decision_event_record(p_event: ImpactEvent) -> Dictionary:
	return {"event_id": p_event.event_id, "contact_id": p_event.contact_id,
		"tick_index": p_event.tick_index, "primary_car_id": p_event.primary_car_id,
		"other_car_id": p_event.other_car_id, "region": p_event.region_name(),
		"severity_m_s": p_event.severity_m_s, "committed": p_event.committed,
		"contact_point_world_m": [p_event.contact_point_world_m.x, p_event.contact_point_world_m.y, p_event.contact_point_world_m.z],
		"contact_point_local_m": [p_event.contact_point_local_m.x, p_event.contact_point_local_m.y, p_event.contact_point_local_m.z],
		"contact_normal_world_m": [p_event.contact_normal_world_m.x, p_event.contact_normal_world_m.y, p_event.contact_normal_world_m.z],
		"post_contact_velocity_world_m_s": [p_event.post_contact_velocity_world_m_s.x, p_event.post_contact_velocity_world_m_s.y, p_event.post_contact_velocity_world_m_s.z],
		"imparted_motion_m": [p_event.imparted_motion_m.x, p_event.imparted_motion_m.y, p_event.imparted_motion_m.z]}


func observation() -> Dictionary:
	if simulation == null:
		return {}
	var runtime: RaceSimulation.CarRuntime = simulation.cars[training_id]
	var participant := simulation.state.participant(training_id)
	var sampled_tick := simulation.state.race_ticks
	var age := mini(int(TRAFFIC_AGES.get(simulation.difficulty, 18)), sampled_tick)
	var snapshot := _snapshot_at(sampled_tick - age)
	var delayed_ego: Dictionary = snapshot.get(training_id, {})
	var current := _ego_snapshot(runtime)
	var road_width := float(simulation._frame_at(runtime.station_m)["width_m"])
	var top_speed := float(simulation.tuning_by_id[training_id].acceleration_curve.back().speed_m_s)
	var usable_half_width := road_width * 0.5
	if observation_layout_revision == OBSERVATION_LAYOUT_V2:
		usable_half_width = (road_width - 1.8) * 0.5 - 0.5
	var features: Array[float] = []
	features.resize(64)
	features[0] = _clip(current.get("speed", 0.0) / maxf(top_speed, 0.001))
	features[1] = _clip(current.get("lateral_speed", 0.0) / 20.0)
	features[2] = _clip(current.get("heading", 0.0) / PI)
	features[3] = _clip(current.get("slip", 0.0) / PI)
	features[4] = 0.0 if usable_half_width <= 0.0 else _clip(runtime.lateral_m / usable_half_width)
	features[5] = 0.0 # yaw rate is not retained by the committed simulation
	features[6] = float(runtime.car.grounded)
	features[7] = float(runtime.car.drift_active)
	features[8] = float(simulation.rules.is_immune(training_id))
	features[9] = _clip(runtime.car.surge_cooldown_s / 2.0)
	features[10] = _clip(1.0)
	features[11] = 1.0
	var road_lookaheads := [20.0, 50.0, 100.0]
	for lookahead_index in range(road_lookaheads.size()):
		var lookahead: float = road_lookaheads[lookahead_index]
		# Schema road_ahead is first_index 12, count 15: 20 m at 12-16,
		# 50 m at 17-21 and 100 m at 22-26. The previous value-derived offset
		# placed 100 m at 32-36, overlapping the delayed neighbour block 27-50.
		var base := 12 + lookahead_index * 5
		var frame := simulation._frame_at(runtime.station_m + lookahead)
		features[base] = _clip(simulation._curvature_at(runtime.station_m + lookahead))
		features[base + 1] = 0.0 # grade unavailable in the committed progress samples
		features[base + 2] = _clip(float(frame["width_m"]) / 20.0)
		features[base + 3] = 0.0 # bank unavailable
		features[base + 4] = _clip(0.5)
	var neighbor_ids: Array = []
	var masks: Array = []
	var candidates: Array = []
	for id in snapshot:
		if id == training_id:
			continue
		var record: Dictionary = snapshot[id]
		if delayed_ego.is_empty():
			continue
		var gap := _traffic_distance(record) - _traffic_distance(delayed_ego)
		if gap > 70.0 or gap < -35.0:
			continue
		candidates.append({"id": id, "record": record, "gap": gap})
	candidates.sort_custom(func(a, b):
		if absf(float(a["gap"])) == absf(float(b["gap"])):
			return str(a["id"]) < str(b["id"])
		return absf(float(a["gap"])) < absf(float(b["gap"]))
	)
	for slot in range(4):
		var feature_base := 27 + slot * 6
		if slot >= candidates.size():
			masks.append(0.0)
			continue
		var candidate: Dictionary = candidates[slot]
		var other: Dictionary = candidate["record"]
		features[feature_base] = _clip(float(candidate["gap"]) / 70.0)
		features[feature_base + 1] = _clip((float(other["lateral"]) - float(delayed_ego["lateral"])) / 10.0)
		features[feature_base + 2] = _clip((float(other["speed"]) - float(delayed_ego["speed"])) / 40.0)
		features[feature_base + 3] = _clip((float(other["lateral_speed"]) - float(delayed_ego["lateral_speed"])) / 20.0)
		features[feature_base + 4] = _clip(1.8 / 3.0)
		features[feature_base + 5] = 1.0
		masks.append(1.0)
		neighbor_ids.append(str(candidate["id"]))
	features[51] = _executed_steer_at(sampled_tick - 12)
	features[52] = _executed_steer_at(sampled_tick - 36)
	features[53] = float(runtime.planner.state.previous_pass_side)
	if observation_layout_revision == OBSERVATION_LAYOUT_V2:
		features[54] = 1.0 if _last_attempt_tick < 0 else _clip(float(sampled_tick - _last_attempt_tick) / (3.0 * TICK_RATE_HZ))
		var distance_sum := 0.0
		for sample in _distance_window:
			if int(sample["tick"]) > sampled_tick - TRAFFIC_HISTORY_TICKS and _finite(float(sample["delta"])) and float(sample["delta"]) >= 0.0 and float(sample["delta"]) <= 25.0:
				distance_sum += float(sample["delta"])
		features[55] = _clip(distance_sum / 195.0)
	else:
		var decision_age := sampled_tick - runtime.planner.state.last_decision_tick
		features[54] = _clip(maxf(0.0, float(decision_age) / TICK_RATE_HZ) / 3.0)
		features[55] = _clip(maxf(0.0, runtime.distance_m - float(snapshot.get(training_id, current)["distance"])) / 195.0)
	features[56] = _recent_contact(sampled_tick - age)
	features[57 + ["rookie", "racer", "expert"].find(simulation.difficulty)] = 1.0
	features[60] = 1.0 if style == "surge" else 0.0
	features[61] = 1.0 if style == "switch" else 0.0
	features[62] = _occupancy(candidates, float(delayed_ego.get("lateral", runtime.lateral_m)), -1.0, road_width)
	features[63] = _occupancy(candidates, float(delayed_ego.get("lateral", runtime.lateral_m)), 1.0, road_width)
	var has_history_0_2s := _has_executed_steer_at(sampled_tick - 12)
	var has_history_0_6s := _has_executed_steer_at(sampled_tick - 36)
	var history_valid := has_history_0_2s and has_history_0_6s
	var defaults_applied: Array[String] = []
	if not has_history_0_2s:
		defaults_applied.append("history_0.2s")
	if not has_history_0_6s:
		defaults_applied.append("history_0.6s")
	var raw_inputs := {
		"0": float(current["speed"]), "1": float(current["lateral_speed"]),
		"2": float(current["heading"]), "3": float(current["slip"]), "4": runtime.lateral_m,
		"14": float(simulation._frame_at(runtime.station_m + 20.0)["width_m"]),
		"17": simulation._curvature_at(runtime.station_m + 50.0),
		"19": float(simulation._frame_at(runtime.station_m + 50.0)["width_m"]),
		"24": float(simulation._frame_at(runtime.station_m + 100.0)["width_m"]),
	}
	var result := {
		"schema_version": OBSERVATION_SCHEMA, "observation_layout_revision": observation_layout_revision,
		"feature_count": 64, "observation_id": "%s.t%06d" % [training_id, sampled_tick],
		"participant_id": training_id, "difficulty": simulation.difficulty, "style": style,
		"action_decode_revision": action_decode_revision,
		"road_frame": {"forward": "route_forward_tangent", "right": "route_right_lateral", "up": "route_up_normal"},
		"sampling": {"tactical_rate_hz": 5, "period_ticks": DECISION_TICKS, "period_s": 0.2},
		"sampled_tick": sampled_tick, "traffic_snapshot_tick": maxi(0, sampled_tick - age),
		"traffic_age_ticks": age, "traffic_snapshot_trailing_ticks": 120, "feature_vector": features, "raw_inputs": raw_inputs,
		"neighbor_ids": neighbor_ids,
		"masks": {"neighbor_slots": masks, "history_valid": int(history_valid)},
		"reset": {"reset_generation": runtime.recovery_count,
			"post_reset_defaults_applied": not defaults_applied.is_empty(),
			"defaults_applied": defaults_applied},
		"normalization": {"clip_min": -1, "clip_max": 1, "coefficients_revision": normalization_revision,
			"legal_corridor_half_width_m": usable_half_width, "legal_corridor_valid": usable_half_width > 0.0},
		"fallback": {"active": false},
		"occupancy_encounter_gap_m": null,
	}
	if observation_layout_revision == OBSERVATION_LAYOUT_V2:
		# The v2 contract carries the style one-hot in the nested observation at
		# reset and at every step, mirroring feature slots 60/61 exactly.
		result["style_inputs"] = [features[60], features[61]]
	return result


func reward_for(p_ticks: Array, p_before: Dictionary) -> Dictionary:
	return _reward_for_v1(p_ticks, p_before)


func _reward_for_v1(p_ticks: Array, p_before: Dictionary) -> Dictionary:
	var components := {"progress": 0.0, "clean_pass": 0.0, "proximity_contact": 0.0,
		"off_road_decision": 0.0, "recovery": 0.0, "valid_finish": 0.0}
	var before_distance := float(p_before.get("distance", 0.0))
	var after_distance := float(_training_record(simulation._logical_ticks()).get("distance", before_distance))
	components["progress"] = clampf((after_distance - before_distance) * 0.1, -1.0, 1.5)
	for id in simulation.cars:
		if id == training_id:
			continue
		var key := "%s|%s" % [training_id, id]
		var old_gap := float(p_before["field_distances"].get(training_id, before_distance)) - float(p_before["field_distances"].get(id, 0.0))
		var new_gap := after_distance - float(_training_record(simulation._logical_ticks())["field_distances"].get(id, 0.0))
		if old_gap <= 0.0 and new_gap > 0.0 and not bool(_paid_passes.get(key, false)):
			components["clean_pass"] += 0.5
			_paid_passes[key] = true
	for tick in p_ticks:
		if float((tick["cars"].get(training_id, {})).get("recovery_count", 0.0)) > float(p_before.get("recovery_count", 0.0)):
			components["recovery"] -= 3.0
			p_before["recovery_count"] = int((tick["cars"][training_id])["recovery_count"])
		if not bool((tick["cars"].get(training_id, {})).get("rules", {}).get("on_corridor", true)):
			_off_road_paid = true
	if _off_road_paid:
		components["off_road_decision"] = -0.2
		_off_road_paid = false
	# Proximity is diagnostic, not a committed physical contact. This
	# route-local simulation has no contact impulse/severity channel, so the
	# contact component stays zero rather than farming penalties from grid
	# neighbours that never touched.
	if simulation.state.participant(training_id).status == RaceState.ParticipantStatus.FINISHED:
		components["valid_finish"] = 2.0
	var total := 0.0
	for value in components.values():
		total += float(value)
	return {"total": total, "components": components, "revision": REWARD_REVISION,
		"unavailable": ["contact", "heavy_contact", "lane_reversal", "style_bonus"]}


func reward_for_v2(p_ticks: Array, p_before: Dictionary, p_components: Array = []) -> Dictionary:
	for name in p_components:
		if not str(name) in REWARD_COMPONENTS_V2:
			return {"ok": false, "error": "unknown_reward_component", "component": str(name)}
	var components := {}
	for name in REWARD_COMPONENTS_V2:
		components[name] = 0.0
	var before_ego := _reward_snapshot(p_before, training_id)
	var previous := before_ego
	var previous_distances: Dictionary = p_before.get("field_distances", {})
	var previous_recoveries: Dictionary = p_before.get("field_recovery_counts", {})
	var crossing_states: Array[Dictionary] = []
	for raw_tick in p_ticks:
		var tick: Dictionary = raw_tick
		var cars: Dictionary = tick.get("cars", {})
		var current := _reward_snapshot(cars, training_id)
		var delta := float(current.get("distance", NAN)) - float(previous.get("distance", NAN))
		var recovery_changed := int(current.get("recovery_count", 0)) != int(previous.get("recovery_count", 0))
		if _finite(delta) and not recovery_changed and delta >= -25.0 and delta <= 25.0:
			components["progress"] += delta
		if not bool(current.get("on_corridor", true)):
			components["off_road_decision"] = -0.2
		var ego_recovery := int(current.get("recovery_count", 0)) - int(previous.get("recovery_count", 0))
		if ego_recovery > 0:
			components["recovery"] -= 5.0 * float(ego_recovery)
			_last_recovery_tick = int(tick.get("tick", simulation.state.race_ticks))
		for id in simulation.cars:
			if id == training_id:
				continue
			var old_gap := float(previous.get("distance", NAN)) - float(previous_distances.get(id, NAN))
			var new_gap := float(current.get("distance", NAN)) - float(cars.get(id, {}).get("distance_m", NAN))
			if old_gap <= 0.0 and new_gap > 0.0:
				var previous_cars := _previous_tick_cars(p_ticks, tick)
				crossing_states.append({"opponent_id": id, "tick": int(tick.get("tick", simulation.state.race_ticks)),
					"previous": previous.duplicate(true), "current": current.duplicate(true),
					"previous_distances": previous_distances.duplicate(), "distances": _tick_distances(cars),
					"previous_cars": previous_cars, "cars": cars.duplicate(true),
					"previous_other_recovery": int(previous_cars.get(id, {}).get("recovery_count", previous_recoveries.get(id, 0))),
					"before_cars": p_before.get("cars", {})})
		previous = current
		previous_distances = _tick_distances(cars)
		previous_recoveries = _tick_recoveries(cars)
	components["progress"] = clampf(components["progress"] * 0.1, -1.0, 1.5)
	var valid_forward := _valid_forward_progress(p_ticks, before_ego)
	var final_speed := float(simulation.cars[training_id].car.forward_speed_m_s())
	if not p_ticks.is_empty():
		var final_cars: Dictionary = p_ticks.back().get("cars", {})
		if final_cars.has(training_id):
			final_speed = float(final_cars[training_id].get("speed_m_s", final_speed))
	# _no_progress_decisions counts decisions charged in the current window.
	# Each charge is the incremental -0.02, never the running window total.
	var in_grace := simulation.state.race_ticks - _last_recovery_tick < NO_PROGRESS_RECOVERY_GRACE_TICKS
	if valid_forward >= NO_PROGRESS_MIN_FORWARD_M:
		_no_progress_decisions = 0
	elif final_speed < NO_PROGRESS_MAX_FINAL_SPEED_M_S and not in_grace \
			and _no_progress_decisions < NO_PROGRESS_WINDOW_CHARGES:
		_no_progress_decisions += 1
		components["no_progress"] = NO_PROGRESS_PENALTY
	for crossing in crossing_states:
		if not _clean_crossing(crossing):
			continue
		var opponent := str(crossing["opponent_id"])
		var key := _payment_key(opponent, int(crossing["current"].get("lap_index", 0)))
		if bool(_paid_passes.get(key, false)):
			continue
		_paid_passes[key] = true
		components["clean_pass"] += 0.5
		if style == "surge" and _surge_window_qualifies(int(crossing["tick"]), opponent):
			_paid_surge[key] = true
			components["surge_bonus"] += 0.5
		if style == "switch" and _switch_window_qualifies(int(crossing["tick"]), opponent):
			_paid_switch[key] = true
			components["switch_bonus"] += 0.5
	if simulation.state.participant(training_id).status == RaceState.ParticipantStatus.FINISHED:
		components["valid_finish"] = 2.0
	var total := 0.0
	for value in components.values():
		total += float(value)
	return {"total": total, "components": components, "revision": REWARD_REVISION_V2,
		"unavailable": REWARD_UNAVAILABLE_V2.duplicate(), "episode_id": _episode_id}


func state_digest() -> String:
	if simulation == null:
		return ""
	var runtimes := {}
	for id in simulation.cars:
		var runtime: RaceSimulation.CarRuntime = simulation.cars[id]
		runtimes[id] = {
			"car": _car_digest(runtime.car), "station": runtime.station_m, "lateral": runtime.lateral_m,
			"distance": runtime.distance_m, "recovery": runtime.recovery_count,
			"proximity": runtime.proximity_ticks, "planner": _planner_digest(runtime.planner.state),
			"command": [runtime.command.steer, runtime.command.throttle, runtime.command.brake, runtime.command.handbrake],
			"rules": runtime.last_rules, "telemetry": runtime.last_planner_telemetry,
		}
	var state := {"initial": initial_capture, "race": simulation.state.snapshot(),
		"runtimes": runtimes, "telemetry_count": simulation.telemetry.size(), "steps": episode_steps,
		"elapsed": elapsed_ticks, "executed_history": _executed_history}
	if observation_layout_revision == OBSERVATION_LAYOUT_V2 or reward_revision == REWARD_REVISION_V2:
		state["learning_v2"] = {"episode_id": _episode_id, "paid_passes": _paid_passes,
			"paid_surge": _paid_surge, "paid_switch": _paid_switch, "attempt_tick": _last_attempt_tick,
			"distance_window": _distance_window, "no_progress_decisions": _no_progress_decisions,
			"traffic_history": _traffic_history, "last_recovery_tick": _last_recovery_tick,
			"recovery_events": _recovery_events, "history_recovery_count": _history_recovery_count,
			"observation_layout": observation_layout_revision, "reward_revision": reward_revision}
	return RaceSimulation.digest(state)


func _response() -> Dictionary:
	return {"ok": true, "observation": _last_observation.duplicate(true), "reward": float(_last_reward.get("total", 0.0)),
		"reward_details": _last_reward.duplicate(true), "reward_revision": reward_revision,
		"terminated": terminal, "truncated": truncated,
		"participant_finished": simulation.state.participant(training_id).status == RaceState.ParticipantStatus.FINISHED,
		"elapsed_ticks": elapsed_ticks, "episode_steps": episode_steps,
		"termination_reason": termination_reason, "state_digest": state_digest(),
		"logical_ticks": simulation._logical_ticks(), "race_ticks": simulation.state.race_ticks,
		"phase": simulation.state.phase_name,
		"command": _command_dictionary(_last_command),
		"action_decode_revision": action_decode_revision,
		"intent_telemetry": _last_intent_telemetry.duplicate(true),
		"recovery_events": _recovery_events.duplicate(true) if observation_layout_revision == OBSERVATION_LAYOUT_V2 else []}


func _command_dictionary(p_command) -> Dictionary:
	if p_command == null:
		return {}
	return {"steer": p_command.steer, "throttle": p_command.throttle,
		"brake": p_command.brake, "handbrake": p_command.handbrake}


func _training_record(_p_ticks: int) -> Dictionary:
	var runtime: RaceSimulation.CarRuntime = simulation.cars[training_id]
	var distances := {}
	for id in simulation.cars:
		distances[id] = float(simulation.cars[id].distance_m)
	return {"distance": runtime.distance_m, "recovery_count": runtime.recovery_count,
		"lateral": runtime.lateral_m, "speed": runtime.car.forward_speed_m_s(),
		"lap_index": simulation.state.participant(training_id).lap_index,
		"on_corridor": bool(runtime.last_rules.get("on_corridor", true)),
		"field_distances": distances, "field_recovery_counts": _current_recoveries()}


func _record_traffic() -> void:
	var tick := simulation.state.race_ticks
	var previous_proximity := 0
	if not _traffic_history.is_empty():
		previous_proximity = int(_traffic_history.back()["snapshot"].get(training_id, {}).get("proximity", 0))
	if not _traffic_history.is_empty() and int(_traffic_history.back()["tick"]) == tick:
		# Countdown commits can share race tick zero. Replace that unchanged
		# snapshot so ring offsets remain contiguous by race tick.
		_traffic_history.pop_back()
	var snapshot := _snapshot_now()
	if not _traffic_history.is_empty():
		var old_distance := float(_traffic_history.back()["snapshot"].get(training_id, {}).get("distance", NAN))
		var new_distance := float(snapshot[training_id]["distance"])
		var delta := new_distance - old_distance
		var recovered := int(_traffic_history.back()["snapshot"].get(training_id, {}).get("recovery_count", 0)) != int(snapshot[training_id]["recovery_count"])
		_distance_window.append({"tick": tick, "delta": delta if _finite(delta) and not recovered and delta >= 0.0 and delta <= 25.0 else 0.0})
		while _distance_window.size() > TRAFFIC_HISTORY_TICKS:
			_distance_window.pop_front()
	snapshot[training_id]["proximity_delta"] = int(snapshot[training_id]["proximity"]) - previous_proximity
	_traffic_history.append({"tick": tick, "snapshot": snapshot})
	while _traffic_history.size() > TRAFFIC_HISTORY_TICKS:
		_traffic_history.pop_front()


func _snapshot_at(p_tick: int) -> Dictionary:
	if simulation == null:
		return {}
	if _traffic_history.is_empty():
		return _snapshot_now()
	var target := clampi(p_tick, 0, simulation.state.race_ticks)
	var first_tick := int(_traffic_history.front()["tick"])
	var index := target - first_tick
	if index < 0 or index >= _traffic_history.size():
		return {}
	var entry: Dictionary = _traffic_history[index]
	if int(entry["tick"]) != target:
		return {}
	return entry["snapshot"]


func _executed_steer_at(p_tick: int) -> float:
	for sample in _executed_history:
		if int(sample["tick"]) == p_tick:
			return _clip(float(sample["steer"]))
	return 0.0


func _has_executed_steer_at(p_tick: int) -> bool:
	for sample in _executed_history:
		if int(sample["tick"]) == p_tick:
			return true
	return false


func _recent_contact(p_trailing_tick: int) -> float:
	var found := false
	for entry in _traffic_history:
		if int(entry["tick"]) > p_trailing_tick:
			break
		if int(entry["tick"]) >= p_trailing_tick - 120 and int(entry["snapshot"].get(training_id, {}).get("proximity_delta", 0)) > 0:
			found = true
	return float(found)


func _snapshot_now() -> Dictionary:
	var snapshot := {}
	for id in simulation.cars:
		var runtime: RaceSimulation.CarRuntime = simulation.cars[id]
		snapshot[id] = {"distance": runtime.distance_m, "lateral": runtime.lateral_m,
			"speed": runtime.car.forward_speed_m_s(), "lateral_speed": runtime.car.lateral_speed_m_s(),
			"proximity": runtime.proximity_ticks, "proximity_delta": 0,
			"recovery_count": runtime.recovery_count,
			"lap_index": simulation.state.participant(id).lap_index,
			"on_corridor": bool(runtime.last_rules.get("on_corridor", true)),
			"executed_label": str(runtime.last_planner_telemetry.get("commitment", {}).get("executed_label", "")),
			"commit_started": int(runtime.last_planner_telemetry.get("commitment", {}).get("commit_started_tick", -1)) >= 0,
			"steer": runtime.command.steer}
		if simulation.jolt_backend != null:
			snapshot[id]["physical_distance"] = simulation._traffic_distance(str(id))
	return snapshot


func _ego_snapshot(p_runtime: RaceSimulation.CarRuntime) -> Dictionary:
	var snapshot := {"distance": p_runtime.distance_m, "lateral": p_runtime.lateral_m,
		"speed": p_runtime.car.forward_speed_m_s(), "lateral_speed": p_runtime.car.lateral_speed_m_s(),
		"heading": p_runtime.car.heading_rad, "slip": deg_to_rad(p_runtime.car.slip_deg())}
	if simulation.jolt_backend != null:
		snapshot["physical_distance"] = simulation._traffic_distance(training_id)
	return snapshot


func _traffic_distance(p_snapshot: Dictionary) -> float:
	return float(p_snapshot.get("physical_distance", p_snapshot.get("distance", NAN)))


func _occupancy(p_candidates: Array, p_lateral: float, p_side: float, p_road_width: float) -> float:
	if p_candidates.is_empty():
		return 0.0
	var blocked := 0
	for candidate in p_candidates:
		var offset := float(candidate["record"]["lateral"])
		if (offset - p_lateral) * p_side < 0.0 and absf(offset) <= p_road_width * 0.5:
			blocked += 1
	return _clip(float(blocked) / float(p_candidates.size()))


func _note_realized_attempt(p_steer: float) -> void:
	var sampled := int(simulation.state.race_ticks)
	var age := mini(int(TRAFFIC_AGES.get(simulation.difficulty, 18)), sampled)
	var snapshot := _snapshot_at(sampled - age)
	if snapshot.is_empty():
		return
	var ego: Dictionary = snapshot.get(training_id, {})
	var nearest := ""
	var nearest_gap := INF
	for id in snapshot:
		if id == training_id:
			continue
		var gap := _traffic_distance(snapshot[id]) - _traffic_distance(ego)
		if gap >= 0.0 and gap <= 25.0 and gap < nearest_gap:
			nearest = id
			nearest_gap = gap
	if nearest.is_empty() or absf(p_steer) < 0.15:
		return
	var lateral_gap := float(snapshot[nearest]["lateral"]) - float(ego.get("lateral", 0.0))
	if absf(lateral_gap) <= 2.5 and lateral_gap * p_steer > 0.0:
		_last_attempt_tick = sampled


func _current_recoveries() -> Dictionary:
	var out := {}
	for id in simulation.cars:
		out[id] = int(simulation.cars[id].recovery_count)
	return out


func _tick_distances(p_cars: Dictionary) -> Dictionary:
	var out := {}
	for id in p_cars:
		out[id] = float(p_cars[id].get("distance_m", NAN))
	return out


func _tick_recoveries(p_cars: Dictionary) -> Dictionary:
	var out := {}
	for id in p_cars:
		out[id] = int(p_cars[id].get("recovery_count", 0))
	return out


func _reward_snapshot(p_source: Dictionary, p_id: String) -> Dictionary:
	var record: Dictionary = p_source.get(p_id, {})
	if record.is_empty() and p_source.has("distance"):
		record = p_source
	return {"distance": float(record.get("distance_m", record.get("distance", NAN))),
		"speed": float(record.get("speed_m_s", record.get("speed", NAN))),
		"recovery_count": int(record.get("recovery_count", 0)),
		"lap_index": int(record.get("lap_index", 0)),
		"on_corridor": bool(record.get("on_corridor", record.get("rules", {}).get("on_corridor", true)))}


func _previous_tick_cars(p_ticks: Array, p_tick: Dictionary) -> Dictionary:
	for index in range(p_ticks.size()):
		if p_ticks[index] == p_tick and index > 0:
			return p_ticks[index - 1].get("cars", {})
	var snapshot := _snapshot_at(int(p_tick.get("tick", 0)) - 1) if int(p_tick.get("tick", 0)) <= simulation.state.race_ticks else {}
	var cars := {}
	for id in snapshot:
		cars[id] = {"distance_m": snapshot[id].get("distance", NAN),
			"speed_m_s": snapshot[id].get("speed", NAN),
			"recovery_count": snapshot[id].get("recovery_count", 0)}
	return cars


func _valid_forward_progress(p_ticks: Array, p_before: Dictionary) -> float:
	var previous := p_before
	var total := 0.0
	for tick in p_ticks:
		var current := _reward_snapshot(tick.get("cars", {}), training_id)
		var delta := float(current["distance"]) - float(previous["distance"])
		if _finite(delta) and int(current["recovery_count"]) == int(previous["recovery_count"]) and delta >= -25.0 and delta <= 25.0:
			total += maxf(0.0, delta)
		previous = current
	return total


func _clean_crossing(p_crossing: Dictionary) -> bool:
	var id := str(p_crossing["opponent_id"])
	var previous: Dictionary = p_crossing["previous"]
	var current: Dictionary = p_crossing["current"]
	if not _valid_crossing_side(previous, p_crossing["previous_distances"].get(id), previous.get("recovery_count", 0), p_crossing["previous_distances"].get(training_id)):
		return false
	if not _valid_crossing_side(current, p_crossing["distances"].get(id), current.get("recovery_count", 0), current.get("distance", NAN)):
		return false
	var previous_cars: Dictionary = p_crossing["previous_cars"]
	if previous_cars.is_empty():
		previous_cars = p_crossing.get("before_cars", {})
	var previous_other := _reward_snapshot(previous_cars, id)
	var current_other := _reward_snapshot(p_crossing["cars"], id)
	# Telemetry callers normally provide the previous tick's opponent record.
	# Fall back to the crossing's saved distance/recovery pair when the first
	# tick of a decision has no predecessor in this batch.
	if previous_other["distance"] != previous_other["distance"]:
		previous_other = {"distance": float(p_crossing["previous_distances"].get(id, NAN)),
			"speed": NAN, "recovery_count": int(p_crossing.get("previous_other_recovery", 0))}
	for record in [previous, current, previous_other, current_other]:
		if not _finite(float(record.get("distance", NAN))) or not _finite(float(record.get("speed", NAN))):
			return false
	if int(previous["recovery_count"]) != int(current["recovery_count"]) or int(previous_other["recovery_count"]) != int(current_other["recovery_count"]):
		return false
	return _forward_delta(float(previous["distance"]), float(current["distance"])) and _forward_delta(float(previous_other["distance"]), float(current_other["distance"]))


func _valid_crossing_side(p_snapshot: Dictionary, p_other_distance: float, p_recovery: int, p_ego_distance: float) -> bool:
	if not _finite(p_other_distance) or not _finite(float(p_snapshot.get("distance", NAN))) or not _finite(float(p_snapshot.get("speed", NAN))) or not _finite(p_ego_distance):
		return false
	return int(p_snapshot.get("recovery_count", 0)) == p_recovery


func _forward_delta(p_old: float, p_new: float) -> bool:
	var delta := p_new - p_old
	return _finite(delta) and delta >= 0.0 and delta <= 25.0


func _payment_key(p_opponent: String, p_lap: int) -> String:
	return "%s|%s|%s|%d" % [_episode_id, training_id, p_opponent, p_lap]


func _window_entries(p_cross_tick: int) -> Array:
	var out: Array = []
	for entry in _traffic_history:
		if int(entry["tick"]) >= p_cross_tick - TRAFFIC_HISTORY_TICKS and int(entry["tick"]) < p_cross_tick:
			out.append(entry)
	return out


func _window_continuous(p_entries: Array, p_opponent: String) -> bool:
	if p_entries.size() < 36:
		return false
	for entry in p_entries:
		var snapshot: Dictionary = entry["snapshot"]
		var ego: Dictionary = snapshot.get(training_id, {})
		var other: Dictionary = snapshot.get(p_opponent, {})
		if ego.is_empty() or other.is_empty() or not bool(ego.get("on_corridor", true)) or not bool(other.get("on_corridor", true)):
			return false
		for id in [training_id, p_opponent]:
			var record: Dictionary = snapshot[id]
			if not _finite(float(record.get("distance", NAN))) or not _finite(float(record.get("speed", NAN))):
				return false
			var index := p_entries.find(entry)
			if index > 0:
				var prior: Dictionary = p_entries[index - 1]["snapshot"][id]
				var delta := float(record["distance"]) - float(prior.get("distance", NAN))
				if not _finite(delta) or delta < 0.0 or delta > 25.0 or int(record.get("recovery_count", 0)) != int(prior.get("recovery_count", 0)):
					return false
	return true


func _surge_window_qualifies(p_cross_tick: int, p_opponent: String) -> bool:
	var entries := _window_entries(p_cross_tick)
	if not _window_continuous(entries, p_opponent):
		return false
	var run := 0
	var best := 0
	for entry in entries:
		var snapshot: Dictionary = entry["snapshot"]
		var ego: Dictionary = snapshot[training_id]
		var other: Dictionary = snapshot[p_opponent]
		var gap := _traffic_distance(other) - _traffic_distance(ego)
		if gap >= 0.0 and gap <= 25.0 and float(ego["speed"]) - float(other["speed"]) >= 0.5:
			run += 1
			best = maxi(best, run)
		else:
			run = 0
	return best >= 36


func _switch_window_qualifies(p_cross_tick: int, p_opponent: String) -> bool:
	var entries := _window_entries(p_cross_tick)
	if not _window_continuous(entries, p_opponent):
		return false
	var wait := 0
	var best_wait := 0
	var crossing := false
	var crossing_lateral := 0.0
	var crossing_opponent_lateral := 0.0
	var from_negative := false
	var from_positive := false
	for entry in entries:
		var snapshot: Dictionary = entry["snapshot"]
		var ego: Dictionary = snapshot[training_id]
		var other: Dictionary = snapshot[p_opponent]
		var gap := _traffic_distance(other) - _traffic_distance(ego)
		var label := str(ego.get("executed_label", ""))
		var defended := gap >= 0.0 and gap <= 25.0 and absf(float(other["lateral"]) - float(ego["lateral"])) <= 2.5 and label in ["wait", "follow"] and not bool(ego.get("commit_started", false))
		wait = wait + 1 if defended else 0
		best_wait = maxi(best_wait, wait)
		var steer := float(ego.get("steer", 0.0))
		var crossed := false
		if steer <= -0.15:
			if from_positive:
				crossed = true
			from_positive = false
			from_negative = true
		elif steer >= 0.15:
			if from_negative:
				crossed = true
			from_negative = false
			from_positive = true
		if crossed and not crossing:
			crossing = true
			crossing_lateral = float(ego["lateral"])
			crossing_opponent_lateral = float(other["lateral"])
	if best_wait < 36 or not crossing:
		return false
	var last: Dictionary = entries.back()["snapshot"]
	var direction := signf(crossing_opponent_lateral - crossing_lateral)
	return direction * (float(last[training_id]["lateral"]) - crossing_lateral) >= 0.5


func _finite(p_value: float) -> bool:
	return is_finite(p_value)


func _car_digest(p_car) -> String:
	var values := [p_car.position_m.x, p_car.position_m.y, p_car.velocity_m_s.x, p_car.velocity_m_s.y,
		p_car.heading_rad, p_car.reverse_hold_s, p_car.drift_timer_s, p_car.drift_slip_deg,
		p_car.surge_cooldown_s, p_car.contact_immunity_s, p_car.valid_progress_m, p_car.gear_index,
		float(p_car.grounded), float(p_car.drift_active), float(p_car.reverse_engaged)]
	return RaceSimulation.digest(values)


func _planner_digest(p_state) -> String:
	return RaceSimulation.digest([p_state.reset_generation, p_state.history_valid, p_state.post_reset_defaults_applied,
		p_state.executed_drift_preference, p_state.executed_label, p_state.commit_started_tick,
		p_state.interrupted, p_state.interruption_reason, p_state.pass_opportunity_decisions,
		p_state.last_decision_tick, p_state.previous_pass_side])


static func _valid_action(p_action: Array) -> bool:
	if p_action.size() != 4:
		return false
	for value in p_action:
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
			return false
		if not is_finite(float(value)) or float(value) < -1.0 or float(value) > 1.0:
			return false
	return true


static func _clip(p_value: float) -> float:
	return clampf(p_value, -1.0, 1.0)


static func _error(p_code: String, p_detail: String) -> Dictionary:
	return {"ok": false, "error": p_code, "detail": p_detail}
