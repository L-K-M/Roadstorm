class_name RaceSimulation
extends RefCounted
## Deterministic, scene-free integration of the committed M4 race components.
##
## This is a route-local kinematic harness, not a Jolt body simulation. The
## committed ArcadeMotor advances a CarState in the local tangent frame; its
## displacement advances course station and lateral offset. ClassicPlanner runs
## at 5 Hz, RaceState owns ordered gates/laps/ranking, and RaceRules owns wrong
## way/stuck/shortcut decisions and recovery. Neighbour proximity is reported
## only. There are no collision impulses, force fidelity or rendering claims.
## The caller supplies committed recipes already resolved to MotorTuning.

const CourseProgress := preload("res://src/course/course_progress.gd")
const RaceState := preload("res://src/race/race_state.gd")
const RaceRules := preload("res://src/race/race_rules.gd")
const ClassicPlanner := preload("res://src/race/classic_planner.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const CarState := preload("res://src/simulation/car_state.gd")
const DriverCommand := preload("res://src/simulation/driver_command.gd")

const SCHEMA := "roadstorm.race_simulation.v1"
const DEFAULT_MAX_TICKS := 36000
const GRID_STATION_OFFSET_M := 0.5
const RECOVERY_SPEED_M_S := 2.0
const CONTACT_DISTANCE_M := 3.8

enum Refusal { NONE, BAD_COURSE, BAD_PARTICIPANTS, BAD_TUNING, BAD_OPTIONS, TICK_REFUSED }

class CarRuntime extends RefCounted:
	var car := CarState.new()
	var planner := ClassicPlanner.new()
	var command := DriverCommand.create()
	var station_m := 0.0
	var lateral_m := 0.0
	var distance_m := 0.0
	var recovery_count := 0
	var last_planner_telemetry: Dictionary = {}
	var last_rules: Dictionary = {}
	var proximity_ticks := 0

var progress: CourseProgress.Progress
var state: RaceState
var rules: RaceRules
var cars: Dictionary = {}
var tuning_by_id: Dictionary = {}
var difficulty := "rookie"
var personality := ClassicPlanner.Personality.BALANCED
var seed_value := 0
var max_ticks := DEFAULT_MAX_TICKS
var telemetry: Array[Dictionary] = []
var diagnostic := ""
var last_refusal: Dictionary = {}
var _frame_index := 0
var _initial: Dictionary = {}


static func build(
	p_progress: CourseProgress.Progress,
	p_participants: Array,
	p_tuning_by_id: Dictionary,
	p_options: Dictionary = {}
) -> Dictionary:
	if p_progress == null:
		return _refuse(Refusal.BAD_COURSE, "progress must be a CourseProgress.Progress")
	if typeof(p_participants) != TYPE_ARRAY or p_participants.is_empty():
		return _refuse(Refusal.BAD_PARTICIPANTS, "participants must be a non-empty array")
	for key in p_options:
		if not ["seed", "laps", "max_ticks", "tick_rate_hz", "countdown_seconds", "difficulty", "personality", "standard_deadline_seconds", "safety_cap_seconds"].has(key):
			return _refuse(Refusal.BAD_OPTIONS, "unknown option '%s'" % key)
	var difficulty_label := str(p_options.get("difficulty", "rookie"))
	if difficulty_label not in ["rookie", "racer", "expert"]:
		return _refuse(Refusal.BAD_OPTIONS, "difficulty must be rookie, racer or expert")
	var sim := RaceSimulation.new()
	sim.progress = p_progress
	sim.difficulty = difficulty_label
	sim.seed_value = int(p_options.get("seed", 0))
	sim.max_ticks = int(p_options.get("max_ticks", DEFAULT_MAX_TICKS))
	sim.personality = int(p_options.get("personality", ClassicPlanner.Personality.BALANCED))
	if sim.max_ticks < 1 or sim.max_ticks > 1000000:
		return _refuse(Refusal.BAD_OPTIONS, "max_ticks must be in 1..1000000")
	for raw in p_participants:
		if typeof(raw) != TYPE_DICTIONARY:
			return _refuse(Refusal.BAD_PARTICIPANTS, "participant must be a dictionary")
		var record: Dictionary = raw
		var id := str(record.get("participant_id", ""))
		if id.is_empty() or sim.cars.has(id):
			return _refuse(Refusal.BAD_PARTICIPANTS, "participant ids must be non-empty and unique")
		if not p_tuning_by_id.has(id) or not (p_tuning_by_id[id] is ArcadeMotor.MotorTuning):
			return _refuse(Refusal.BAD_TUNING, "missing MotorTuning for '%s'" % id)
		var tuning: ArcadeMotor.MotorTuning = p_tuning_by_id[id]
		if not tuning.is_valid():
			return _refuse(Refusal.BAD_TUNING, "invalid MotorTuning for '%s'" % id)
		var top_speed := float(tuning.acceleration_curve[tuning.acceleration_curve.size() - 1].speed_m_s)
		if top_speed <= 0.0:
			return _refuse(Refusal.BAD_TUNING, "recipe '%s' has no positive top speed" % id)
		var runtime := CarRuntime.new()
		runtime.car.surface_id = record.get("surface_id", &"asphalt")
		var grid_slot := int(record.get("grid_slot", -1))
		if grid_slot < 0 or grid_slot >= p_progress.start_grid.slot_count:
			return _refuse(Refusal.BAD_PARTICIPANTS, "grid_slot outside committed grid")
		runtime.station_m = p_progress.start_grid.slots[grid_slot].station_s + GRID_STATION_OFFSET_M
		runtime.distance_m = runtime.station_m
		runtime.lateral_m = p_progress.start_grid.slots[grid_slot].lateral_m
		runtime.car.position_m = Vector2(runtime.lateral_m, runtime.station_m)
		sim.cars[id] = runtime
		sim.tuning_by_id[id] = tuning
	var built_state := RaceState.build_state(p_progress, p_participants, {
		"laps": int(p_options.get("laps", 1)),
		"tick_rate_hz": float(p_options.get("tick_rate_hz", 60.0)),
		"countdown_seconds": float(p_options.get("countdown_seconds", 3.0)),
		"standard_finish_deadline_seconds": float(p_options.get("standard_deadline_seconds", 120.0)),
		"safety_cap_seconds": float(p_options.get("safety_cap_seconds", 600.0)),
	})
	if not bool(built_state["ok"]):
		return built_state
	sim.state = built_state["state"]
	var built_rules := RaceRules.build(p_progress, {"tick_rate_hz": sim.state.tick_rate_hz})
	if not bool(built_rules["ok"]):
		return built_rules["refusal"]
	sim.rules = built_rules["rules"]
	sim._initial = sim.initial_state()
	return {"ok": true, "simulation": sim}


## Restores only the diagnostic initial state, never a mid-race state. Planner
## history, rules history and all car/runtime fields therefore start empty.
static func restore_initial(
	p_initial: Dictionary, p_progress: CourseProgress.Progress, p_tuning_by_id: Dictionary
) -> Dictionary:
	if typeof(p_initial) != TYPE_DICTIONARY or p_initial.get("schema", "") != SCHEMA:
		return _refuse(Refusal.BAD_OPTIONS, "invalid initial-state schema")
	# Godot objects are intentionally not serialized. The capture records the
	# exact recipe identities; callers retain the committed Progress and resolved
	# tuning objects alongside it.
	var rebuilt := build(p_progress, p_initial["participants"], p_tuning_by_id, p_initial["options"])
	if not bool(rebuilt["ok"]):
		return rebuilt
	var sim: RaceSimulation = rebuilt["simulation"]
	if sim.initial_state() != p_initial:
		return _refuse(Refusal.BAD_OPTIONS, "initial-state capture does not reproduce")
	return rebuilt


func initial_state() -> Dictionary:
	var tuning_identity: Dictionary = {}
	for id in tuning_by_id:
		var recipe_id := str(id)
		tuning_identity[id] = {"recipe_id": recipe_id, "curve_points": tuning_by_id[id].acceleration_curve.size()}
	return {
		"schema": SCHEMA,
		"seed": seed_value,
		"difficulty": difficulty,
		"personality": personality,
		"participants": _participant_records(),
		"options": {
			"seed": seed_value, "laps": state.laps, "max_ticks": max_ticks,
			"tick_rate_hz": state.tick_rate_hz, "difficulty": difficulty,
			"personality": personality, "countdown_seconds": float(state.countdown_ticks) / state.tick_rate_hz,
			"standard_deadline_seconds": float(state.snapshot()["standard_deadline_ticks"]) / state.tick_rate_hz,
			"safety_cap_seconds": float(state.safety_cap_tick) / state.tick_rate_hz,
		},
		"tuning_identity": tuning_identity,
		"course": progress.summary(),
		"grid": _grid_state(),
	}


func _participant_records() -> Array:
	var records: Array = []
	for participant in state.participants:
		records.append({
			"participant_id": participant.participant_id,
			"display_name": participant.display_name,
			"is_human": participant.is_human,
			"grid_slot": participant.grid_slot,
		})
	return records


func _grid_state() -> Dictionary:
	var out := {}
	for id in cars:
		var runtime: CarRuntime = cars[id]
		out[id] = {"station_m": runtime.station_m, "lateral_m": runtime.lateral_m, "distance_m": runtime.distance_m}
	return out


## Runs to completion or the explicit tick cap. Optional per-tick command
## overrides are a replayable input sequence keyed by logical tick, then by
## participant ID; an omitted entry uses the planner. A malformed override
## refuses atomically before the countdown starts.
func run(p_overrides: Dictionary = {}) -> Dictionary:
	if state.phase != RaceState.Phase.GRID and not state.is_finished:
		return _refuse(Refusal.TICK_REFUSED, "simulation has already started")
	var validated := _validate_overrides(p_overrides)
	if not bool(validated["ok"]):
		return validated
	var started := state.begin_countdown()
	if not bool(started["ok"]):
		return started
	while not state.is_finished and _logical_ticks() < max_ticks:
		var tick := _logical_ticks()
		var result := _step_tick(p_overrides.get(tick, {}))
		if not bool(result["ok"]):
			return result
	return _result(not state.is_finished)


func _logical_ticks() -> int:
	return state.countdown_ticks + state.race_ticks


## Validate the complete replay input before countdown or tick mutation. The
## execution path repeats the per-car check defensively for direct callers.
func _validate_overrides(p_overrides: Dictionary) -> Dictionary:
	if typeof(p_overrides) != TYPE_DICTIONARY:
		return _refuse(Refusal.TICK_REFUSED, "overrides must be a dictionary keyed by logical tick")
	for raw_tick in p_overrides:
		if typeof(raw_tick) != TYPE_INT or raw_tick < 0:
			return _refuse(Refusal.TICK_REFUSED, "override tick must be a non-negative integer")
		var tick_overrides: Dictionary = p_overrides[raw_tick]
		if typeof(tick_overrides) != TYPE_DICTIONARY:
			return _refuse(Refusal.TICK_REFUSED, "overrides for tick %d must be a dictionary" % raw_tick)
		for id in tick_overrides:
			if not cars.has(id):
				return _refuse(Refusal.TICK_REFUSED, "unknown override participant '%s'" % id)
			if typeof(tick_overrides[id]) != TYPE_DICTIONARY:
				return _refuse(Refusal.TICK_REFUSED, "override for '%s' must be a dictionary" % id)
			var override: Dictionary = tick_overrides[id]
			if typeof(override) != TYPE_DICTIONARY:
				return _refuse(Refusal.TICK_REFUSED, "override for '%s' must be a dictionary" % id)
			for key in override:
				if not ["steer", "throttle", "brake", "handbrake"].has(key):
					return _refuse(Refusal.TICK_REFUSED, "unknown override field '%s' for '%s'" % [key, id])
			var command := DriverCommand.create(
				override.get("steer", 0.0), override.get("throttle", 0.0),
				override.get("brake", 0.0), override.get("handbrake", 0.0)
			)
			if command == null:
				return _refuse(Refusal.TICK_REFUSED, "invalid command override for '%s' at tick %d" % [id, raw_tick])
	return {"ok": true}


func _step_tick(p_overrides: Dictionary) -> Dictionary:
	var tick_inputs: Dictionary = {}
	var rules_input: Dictionary = {}
	var proposed: Dictionary = {}
	var active_ids: Array = state.ranking()
	for id in active_ids:
		var participant: RaceState.RaceParticipant = state.participant(id)
		if participant.status != RaceState.ParticipantStatus.ACTIVE:
			continue
		var runtime: CarRuntime = cars[id]
		if state.phase == RaceState.Phase.RUNNING:
			if _needs_replan(state.race_ticks, runtime):
				var observation := _observation(participant, runtime)
				var plan := runtime.planner.plan(observation, personality)
				if plan.command == null:
					return _refuse(Refusal.TICK_REFUSED, "planner failed for '%s'" % id)
				runtime.command = plan.command
				runtime.last_planner_telemetry = plan.telemetry.duplicate(true)
			var command := runtime.command
			if p_overrides.has(id):
				var override: Dictionary = p_overrides[id]
				if typeof(override) != TYPE_DICTIONARY:
					return _refuse(Refusal.TICK_REFUSED, "invalid command override for '%s'" % id)
				command = DriverCommand.create(
					float(override.get("steer", command.steer)),
					float(override.get("throttle", command.throttle)),
					float(override.get("brake", command.brake)),
					float(override.get("handbrake", command.handbrake))
				)
				if command == null:
					return _refuse(Refusal.TICK_REFUSED, "invalid command override for '%s'" % id)
			var proposal := ArcadeMotor.propose(runtime.car, command, tuning_by_id[id])
			if proposal == null:
				return _refuse(Refusal.TICK_REFUSED, "motor refused '%s'" % id)
			var next_distance := maxf(0.0, runtime.distance_m + proposal.displacement_m.y)
			var next_station := fmod(next_distance, progress.lap_length_m)
			var next_lateral := runtime.lateral_m + proposal.displacement_m.x
			var candidate := proposal.state.copy()
			candidate.position_m = Vector2(next_lateral, next_station)
			proposed[id] = {"state": candidate, "station": next_station, "lateral": next_lateral, "distance": next_distance, "advance": proposal.displacement_m.y}
			rules_input[id] = _car_record(participant, candidate, next_lateral)
		else:
			rules_input[id] = _car_record(participant, runtime.car, runtime.lateral_m)
	var rule_result := rules.advance_tick(state, rules_input)
	if not bool(rule_result["ok"]):
		return rule_result
	for id in active_ids:
		var participant: RaceState.RaceParticipant = state.participant(id)
		if participant.status != RaceState.ParticipantStatus.ACTIVE or state.phase != RaceState.Phase.RUNNING:
			continue
		var runtime: CarRuntime = cars[id]
		var decision: RaceRules.Decision = rule_result["decisions"][id]
		runtime.last_rules = decision.to_dictionary()
		if decision.shortcut_penalty == RaceRules.PENALTY_RESET or decision.stuck:
			_recover(participant, runtime, decision)
			tick_inputs[id] = {"progress_m": runtime.station_m, "gate_indices": []}
			continue
		var next_station: float = proposed[id]["station"]
		var old_station := runtime.station_m
		runtime.station_m = next_station
		runtime.lateral_m = float(proposed[id]["lateral"])
		runtime.distance_m = float(proposed[id]["distance"])
		runtime.car = proposed[id]["state"]
		runtime.car.valid_progress_m = runtime.distance_m
		tick_inputs[id] = {"progress_m": next_station, "gate_indices": _crossed_gates(old_station, next_station, participant.next_gate_index)}
	var advanced := state.advance_tick(tick_inputs)
	if not bool(advanced["ok"]):
		return advanced
	# A recovery must rewind the rules' progress as well as the runtime car.
	# Otherwise the next tick sees the pre-recovery overshoot and resets again.
	for id in tick_inputs:
		var participant: RaceState.RaceParticipant = state.participant(id)
		var runtime: CarRuntime = cars[id]
		assert(participant.progress_m == runtime.station_m,
			"participant/runtime progress diverged after tick commit")
	var tick_record := {
		"tick": state.race_ticks,
		"phase_before": "running" if not proposed.is_empty() else "countdown",
		"cars": _tick_car_telemetry(),
		"events": advanced["events"].duplicate(true),
		"proximity_pairs": _proximity_pairs(),
	}
	telemetry.append(tick_record)
	return {"ok": true}


func _needs_replan(p_tick: int, p_runtime: CarRuntime) -> bool:
	return p_runtime.last_planner_telemetry.is_empty() or p_tick % ClassicPlanner.PERIOD_TICKS == 0


func _observation(p_participant: RaceState.RaceParticipant, p_runtime: CarRuntime) -> ClassicPlanner.ClassicObservation:
	var observation := ClassicPlanner.ClassicObservation.new()
	observation.observation_id = "%s.t%06d" % [p_participant.participant_id, state.race_ticks]
	observation.participant_id = p_participant.participant_id
	observation.difficulty = difficulty
	observation.sampled_tick = state.race_ticks
	observation.traffic_snapshot_tick = state.race_ticks
	observation.road_width_m = _frame_at(p_runtime.station_m)["width_m"]
	observation.car_width_m = 1.8
	observation.top_speed_m_s = float(tuning_by_id[p_participant.participant_id].acceleration_curve.back().speed_m_s)
	observation.usable_half_width_m = observation.road_width_m * 0.5
	observation.ego_speed_m_s = p_runtime.car.forward_speed_m_s()
	observation.ego_lateral_speed_m_s = p_runtime.car.lateral_speed_m_s()
	observation.ego_heading_error_rad = p_runtime.car.heading_rad
	observation.ego_slip_rad = deg_to_rad(p_runtime.car.drift_slip_deg)
	observation.ego_lane_offset_m = p_runtime.lateral_m
	observation.ego_grounded = p_runtime.car.grounded
	observation.road_curvature_50m = _curvature_at(p_runtime.station_m + 50.0)
	observation.road_width_20m = _frame_at(p_runtime.station_m + 20.0)["width_m"]
	observation.history_previous_pass_side = p_runtime.planner.state.previous_pass_side
	observation.history_seconds_since_attempt = float(state.race_ticks - p_runtime.planner.state.last_decision_tick) / state.tick_rate_hz if p_runtime.planner.state.last_decision_tick >= 0 else 0.0
	observation.history_recent_contact = p_runtime.proximity_ticks > 0
	observation.reset_generation = p_runtime.recovery_count
	for other_id in state.ranking():
		if other_id == p_participant.participant_id:
			continue
		var other: CarRuntime = cars[other_id]
		var gap := other.distance_m - p_runtime.distance_m
		if absf(gap) > ClassicPlanner.NEIGHBOR_AHEAD_M:
			continue
		var neighbour := ClassicPlanner.Neighbor.new()
		neighbour.participant_id = other_id
		neighbour.route_gap_m = gap
		neighbour.lateral_gap_m = other.lateral_m - p_runtime.lateral_m
		neighbour.rel_forward_speed_m_s = other.car.forward_speed_m_s() - p_runtime.car.forward_speed_m_s()
		neighbour.rel_lateral_speed_m_s = other.car.lateral_speed_m_s() - p_runtime.car.lateral_speed_m_s()
		observation.neighbors.append(neighbour)
	return observation


func _car_record(p_participant: RaceState.RaceParticipant, p_car: CarState, p_lateral: float) -> Dictionary:
	return {
		"participant_id": p_participant.participant_id,
		"position_m": p_car.position_m,
		"velocity_m_s": p_car.velocity_m_s,
		"heading_rad": p_car.heading_rad,
		"grounded": p_car.grounded,
		"progress_m": p_participant.progress_m,
		"lap_index": p_participant.lap_index,
		"next_gate_index": p_participant.next_gate_index,
		"lateral_offset_m": p_lateral,
	}


func _crossed_gates(p_old: float, p_new: float, p_next: int) -> Array:
	var indices: Array = []
	var gate: CourseProgress.Gate = progress.gate(p_next)
	if gate == null:
		return indices
	if p_old < gate.station_s and (p_new >= gate.station_s or p_new < p_old):
		indices.append(p_next)
	return indices


func _recover(p_participant: RaceState.RaceParticipant, p_runtime: CarRuntime, p_decision: RaceRules.Decision) -> void:
	var gate_index := maxi(1, p_participant.next_gate_index - 1)
	var gate: CourseProgress.Gate = progress.gate(gate_index)
	p_runtime.station_m = maxf(0.5, gate.station_s - 1.0)
	p_runtime.lateral_m = 0.0
	p_runtime.car.position_m = Vector2(p_runtime.lateral_m, p_runtime.station_m)
	p_runtime.car.velocity_m_s = Vector2(0.0, RECOVERY_SPEED_M_S)
	p_runtime.car.heading_rad = 0.0
	p_runtime.distance_m = float(p_participant.lap_index) * progress.lap_length_m + p_runtime.station_m
	p_runtime.car.valid_progress_m = p_runtime.distance_m
	p_runtime.recovery_count += 1
	p_runtime.planner.reset()
	p_runtime.last_planner_telemetry = {}
	rules.note_respawn(p_participant.participant_id)


func _frame_at(p_station: float) -> Dictionary:
	var station := clampf(p_station, 0.0, progress.lap_length_m)
	var lo := 0
	var hi := progress.progress_samples.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if progress.progress_samples[mid].station_s <= station:
			lo = mid
		else:
			hi = mid - 1
	var sample: CourseProgress.ProgressSample = progress.progress_samples[lo]
	return {"width_m": sample.width_m, "forward": sample.forward, "right": sample.right}


## Signed curvature in percent, derived from neighbouring frame headings.
## Exact samples retain the centred neighbour-span estimate; arbitrary stations
## interpolate the two adjacent segment curvatures by station distance.
func _curvature_at(p_station: float) -> float:
	var samples := progress.progress_samples
	if samples.size() < 2 or not is_finite(p_station):
		return 0.0
	var station := clampf(p_station, 0.0, progress.lap_length_m)
	var lo := 0
	var hi := samples.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if samples[mid].station_s <= station:
			lo = mid
		else:
			hi = mid - 1
	if lo == samples.size() - 1 or absf(samples[lo].station_s - station) <= 1.0e-6:
		return _segment_curvature(samples[maxi(0, lo - 1)], samples[lo])
	var first := _segment_curvature(samples[lo], samples[lo + 1])
	var second := _segment_curvature(samples[lo], samples[mini(samples.size() - 1, lo + 2)])
	var start_station: float = samples[lo].station_s
	var next_station: float = samples[lo + 1].station_s
	var span: float = next_station - start_station
	if span <= 0.0:
		return first
	var weight := clampf((station - start_station) / span, 0.0, 1.0)
	return lerpf(first, second, weight)


func _segment_curvature(p_first: CourseProgress.ProgressSample, p_second: CourseProgress.ProgressSample) -> float:
	var span := p_second.station_s - p_first.station_s
	if span <= 0.0:
		return 0.0
	return clampf(p_first.forward.signed_angle_to(p_second.forward, Vector3.UP) / span * 100.0, -1.0, 1.0)


func _tick_car_telemetry() -> Dictionary:
	var out := {}
	for id in cars:
		var runtime: CarRuntime = cars[id]
		var participant: RaceState.RaceParticipant = state.participant(id)
		out[id] = {
			"station_m": runtime.station_m, "lateral_m": runtime.lateral_m,
			"distance_m": runtime.distance_m, "progress_m": participant.progress_m,
			"speed_m_s": runtime.car.speed_m_s(), "recovery_count": runtime.recovery_count,
			"planner": runtime.last_planner_telemetry.duplicate(true),
			"rules": runtime.last_rules.duplicate(true),
			"command": {"steer": runtime.command.steer, "throttle": runtime.command.throttle, "brake": runtime.command.brake},
		}
	return out


func _proximity_pairs() -> Array:
	var pairs: Array = []
	var ids := state.ranking()
	for first in range(ids.size()):
		for second in range(first + 1, ids.size()):
			var a: CarRuntime = cars[ids[first]]
			var b: CarRuntime = cars[ids[second]]
			if absf(a.distance_m - b.distance_m) <= CONTACT_DISTANCE_M and absf(a.lateral_m - b.lateral_m) <= CONTACT_DISTANCE_M:
				a.proximity_ticks += 1
				b.proximity_ticks += 1
				pairs.append([ids[first], ids[second]])
	return pairs


func _result(p_capped: bool) -> Dictionary:
	var payload := {"results": state.results(), "telemetry": telemetry, "initial": _initial, "capped": p_capped}
	return {
		"ok": true, "completed": not p_capped, "capped": p_capped,
		"deadlocked": p_capped,
		"seed": seed_value, "difficulty": difficulty,
		"finish_count": state.results()["finish_count"],
		"dnf_count": state.results()["dnf_count"],
		"digest": digest(payload), "results": state.results(),
		"initial_state": _initial, "telemetry": telemetry,
	}


static func digest(p_value: Variant) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(JSON.stringify(p_value, "", true, true).to_utf8_buffer())
	return context.finish().hex_encode()


static func _refuse(p_code: int, p_error: String) -> Dictionary:
	return {"ok": false, "code": p_code, "error": p_error}
