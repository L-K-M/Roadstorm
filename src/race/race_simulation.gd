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
##
## Stability assist. A human participant record may carry `stability_assist`
## (`standard` or `strong`, PlayerRoster's slot levels); it selects that car's
## drift tuning through RaceDriftPhase and nothing else. AI participants are
## refused anything but Standard. The field appears in `initial_state()` only
## when it is not Standard, so default captures are unchanged; RaceReplay's
## fixed participant shape therefore refuses a Strong capture.
##
## Route coordinates. `distance_m` is the signed, continuous race distance from
## the start line (gate 0) and is never rebased. Grid slots sit behind the line,
## so every car starts with a negative distance: `slot.station_s -
## grid_line_station_s + GRID_STATION_OFFSET_M`. `station_m` is the physical
## course station used for frames and rendering: the distance wrapped into
## `[0, lap_length)` on a closed loop, and the distance itself on an open table
## (negative on the off-table grid). The progress committed to RaceState and
## RaceRules is the in-lap progress `distance - lap_index * lap_length`,
## clamped to `[0, lap_length]`, so a car behind the line reports 0 until it
## crosses gate 0. Gate crossings are detected on `distance_m` against
## `lap_index * lap_length + gate.station_s`.
##
## Recovery never moves a car ahead of its committed distance. A stuck car
## recovers in place, realigned with the route and with its lateral offset kept
## on the legal road. A shortcut reset returns to the rules' reset anchor in the
## car's current lap when that anchor is behind the car, otherwise in place.
##
## Manual reset. `request_manual_reset()` asks for one human car's reset on the
## next running tick. That tick takes the same `_recover()` path as a stuck
## car, on both backends, instead of the car's proposed motion, so a manual
## reset is never ahead of the committed position and never skips a gate. AI
## participants are refused. A request is runtime input only: it is not part
## of `run()` overrides, so a simulation that used one reports
## `has_replay_telemetry()` false.
##
## Frames. RaceRules reads car records in the world road plane (x = world +X,
## y = world -Z). The motor integrates in the route-local tangent frame, so
## heading, velocity and position are rotated by the route yaw at the car's own
## station before they reach the rules. ClassicPlanner observations carry road
## curvature in 1/m; `_curvature_at()` keeps the observation-record unit of
## signed curvature x 100 m used by feature index 17.

const CourseProgress := preload("res://src/course/course_progress.gd")
const RaceState := preload("res://src/race/race_state.gd")
const RaceRules := preload("res://src/race/race_rules.gd")
const ClassicPlanner := preload("res://src/race/classic_planner.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const CarState := preload("res://src/simulation/car_state.gd")
const AutomaticGearbox := preload("res://src/simulation/automatic_gearbox.gd")
const DriverCommand := preload("res://src/simulation/driver_command.gd")
const JoltBackend := preload("res://src/race/race_jolt_backend.gd")
const DriftPhase := preload("res://src/race/race_drift_phase.gd")
const CourseDriftZones := preload("res://src/course/course_drift_zones.gd")
const DriftStyle := preload("res://src/simulation/drift_style_policy.gd")
const RouteSamples := preload("res://src/race/race_route_samples.gd")

const SCHEMA := "roadstorm.race_simulation.v1"
const DEFAULT_MAX_TICKS := 36000
const PRACTICE_TELEMETRY_LIMIT := 600
const GRID_STATION_OFFSET_M := 0.5
const RECOVERY_SPEED_M_S := 2.0
const CONTACT_DISTANCE_M := 3.8
## Observation-record curvature is signed curvature x 100 m (schema
## `road_curvature_scale_m`); ClassicPlanner consumes 1/m.
const CURVATURE_SCALE_M := 100.0
## Half of the 1.8 m planner car width; a recovered lateral keeps the whole car
## on the road surface.
const CAR_HALF_WIDTH_M := 0.9

enum Refusal { NONE, BAD_COURSE, BAD_PARTICIPANTS, BAD_TUNING, BAD_OPTIONS, TICK_REFUSED }

class CarRuntime extends RefCounted:
	var car := CarState.new()
	## Automatic-transmission indication for this car. It is advanced once per
	## committed running tick by `RaceSimulation._commit_gears()` and only
	## mirrors its selected gear into `car.gear_index`; it never feeds the
	## motor, so it cannot change committed motion, ranking or timing.
	var gearbox: AutomaticGearbox = null
	var planner := ClassicPlanner.new()
	var command := DriverCommand.create()
	var executed_command := DriverCommand.create()
	var personality := ClassicPlanner.Personality.BALANCED
	var personality_name := "balanced"
	var requested_grid_slot := -1
	var station_m := 0.0
	var lateral_m := 0.0
	var distance_m := 0.0
	var recovery_count := 0
	var last_planner_telemetry: Dictionary = {}
	var last_rules: Dictionary = {}
	var proximity_ticks := 0
	var drift_phase_state: DriftPhase.DriftPhaseModel.State
	var drift_phase: int = DriftPhase.DriftPhaseModel.Phase.GRIP
	## Event from the committed drift proposal, or NONE when grip resets.
	var drift_event: int = DriftPhase.DriftPhaseModel.Event.NONE
	var drift_blend := 0.0
	var drift_tuning: DriftPhase.DriftPhaseModel.Tuning
	## Slot stability level behind `drift_tuning`. Only a human participant
	## may differ from Standard.
	var stability_assist := PlayerRoster.STABILITY_STANDARD
	var previous_forward_speed_m_s := 0.0
	var drift_contact := false
	var style_state: DriftStyle.State
	var style_recovery_generation := 0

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
## Zero retains complete offline/replay history. Interactive scenes may opt
## into a recent diagnostic window without changing any committed race state.
var _telemetry_limit := 0
var _has_used_live_telemetry := false
var diagnostic := ""
var last_refusal: Dictionary = {}
var _frame_index := 0
var _initial: Dictionary = {}
var _seeded_grid := false
var _reference_event_seconds := 0.0
## Null preserves the historical kinematic regression backend. The playable
## scene opts into one explicit Jolt backend after creating its real World3D.
var jolt_backend: JoltBackend = null
var drift_phase_revision := 0
var _style_driver_id := ""
var _drift_style_zones: CourseDriftZones
# Packed copy of `progress` samples for per-tick route lookups; rebuilt if a
# caller replaces `progress`.
var _route_samples: RouteSamples = null
## Participant ids with a manual reset due on the next running tick.
var _manual_reset_requests: Dictionary = {}
## Manual resets committed so far, all participants together.
var manual_reset_count := 0

func attach_jolt_backend(p_world: World3D) -> Dictionary:
	if jolt_backend != null:
		return _refuse(Refusal.BAD_OPTIONS, "Jolt backend is already attached")
	if p_world == null or state == null:
		return _refuse(Refusal.BAD_OPTIONS, "Jolt backend requires a built simulation and world")
	var backend := JoltBackend.new(self)
	var error := backend.setup(p_world)
	if not error.is_empty():
		return _refuse(Refusal.BAD_OPTIONS, error)
	jolt_backend = backend
	return {"ok": true, "backend": backend}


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
		if not ["seed", "laps", "max_ticks", "tick_rate_hz", "countdown_seconds", "difficulty", "personality", "finish_policy", "standard_finish_deadline_seconds", "wait_for_humans_deadline_seconds", "reference_event_seconds", "standard_deadline_seconds", "safety_cap_seconds", "seeded_grid", "drift_phase_revision"].has(key):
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
	if not ClassicPlanner.PersonalityProfile.preset(sim.personality).label in ["cautious", "balanced", "assertive"]:
		return _refuse(Refusal.BAD_OPTIONS, "unknown personality")
	var seeded_grid := bool(p_options.get("seeded_grid", false))
	sim._seeded_grid = seeded_grid
	sim._reference_event_seconds = float(p_options.get("reference_event_seconds", 0.0))
	var drift_revision: Variant = p_options.get("drift_phase_revision", 0)
	if typeof(drift_revision) not in [TYPE_INT, TYPE_FLOAT] or drift_revision not in [0, DriftPhase.RULE_REVISION]:
		return _refuse(Refusal.BAD_OPTIONS, "unsupported drift_phase_revision")
	sim.drift_phase_revision = int(drift_revision)
	if sim.drift_phase_revision != 0 and not is_equal_approx(float(p_options.get("tick_rate_hz", 60.0)), DriftPhase.DriftPhaseModel.DT ** -1.0):
		return _refuse(Refusal.BAD_OPTIONS, "drift phase revision requires 60 Hz")
	var stock_drift_tuning := DriftPhase.tuning()
	var rng := RandomNumberGenerator.new()
	rng.seed = sim.seed_value
	var grid_permutation: Array[int] = []
	var requested_slots: Dictionary = {}
	for slot in range(p_progress.start_grid.slot_count):
		grid_permutation.append(slot)
	if seeded_grid and sim.seed_value != 0:
		for index in range(grid_permutation.size() - 1, 0, -1):
			var other := rng.randi_range(0, index)
			var swap := grid_permutation[index]
			grid_permutation[index] = grid_permutation[other]
			grid_permutation[other] = swap
	var state_participants: Array = []
	for raw in p_participants:
		if typeof(raw) != TYPE_DICTIONARY:
			return _refuse(Refusal.BAD_PARTICIPANTS, "participant must be a dictionary")
		var record: Dictionary = raw
		var id := str(record.get("participant_id", ""))
		if id.is_empty() or sim.cars.has(id):
			return _refuse(Refusal.BAD_PARTICIPANTS, "participant ids must be non-empty and unique")
		requested_slots[id] = int(record.get("requested_grid_slot", record.get("grid_slot", -1)))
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
		runtime.gearbox = AutomaticGearbox.create(AutomaticGearbox.GearboxConfig.new())
		if runtime.gearbox == null:
			return _refuse(Refusal.BAD_OPTIONS, "automatic gearbox refused its configuration")
		runtime.car.surface_id = record.get("surface_id", &"asphalt")
		runtime.drift_phase_state = DriftPhase.reset()
		var assist: Variant = record.get("stability_assist", PlayerRoster.STABILITY_STANDARD)
		var assist_tuning: DriftPhase.DriftPhaseModel.Tuning = DriftPhase.tuning_for_assist(assist) if assist is String else null
		if assist_tuning == null:
			return _refuse(Refusal.BAD_PARTICIPANTS, "unknown stability_assist for '%s'" % id)
		if assist != PlayerRoster.STABILITY_STANDARD:
			# AI and calibration drivers always use Standard.
			if not bool(record.get("is_human", false)):
				return _refuse(Refusal.BAD_PARTICIPANTS, "only a human participant may change its stability assist")
			if sim.drift_phase_revision == 0:
				return _refuse(Refusal.BAD_OPTIONS, "a stability assist requires the drift phase revision")
		runtime.stability_assist = assist
		runtime.drift_tuning = stock_drift_tuning if assist == PlayerRoster.STABILITY_STANDARD else assist_tuning
		if tuning.drift_exit_blend_time_s != runtime.drift_tuning.recovery_blend_time_s:
			runtime.drift_tuning = runtime.drift_tuning.copy()
			runtime.drift_tuning.recovery_blend_time_s = tuning.drift_exit_blend_time_s
		runtime.previous_forward_speed_m_s = runtime.car.forward_speed_m_s()
		var requested_slot := int(requested_slots[id])
		if requested_slot < 0 or requested_slot >= p_progress.start_grid.slot_count:
			return _refuse(Refusal.BAD_PARTICIPANTS, "grid_slot outside committed grid")
		if requested_slot >= grid_permutation.size():
			return _refuse(Refusal.BAD_PARTICIPANTS, "participant count exceeds committed grid")
		var grid_slot := grid_permutation[requested_slot] if seeded_grid else requested_slot
		runtime.requested_grid_slot = requested_slot
		runtime.personality = _participant_personality(record, sim.personality)
		if runtime.personality < 0:
			return _refuse(Refusal.BAD_PARTICIPANTS, "unknown personality for '%s'" % id)
		runtime.personality_name = ClassicPlanner.PersonalityProfile.preset(runtime.personality).label
		var slot: CourseProgress.GridSlot = p_progress.start_grid.slots[grid_slot]
		# The grid line is station L on a closed loop and 0 on an open table; both
		# are gate 0, so the slot's distance from the line is the race origin.
		runtime.distance_m = slot.station_s - p_progress.start_grid.grid_line_station_s + GRID_STATION_OFFSET_M
		runtime.station_m = _station_for(p_progress, runtime.distance_m)
		runtime.lateral_m = slot.lateral_m
		runtime.car.position_m = Vector2(runtime.lateral_m, runtime.station_m)
		sim.cars[id] = runtime
		sim.tuning_by_id[id] = tuning
		state_participants.append({"participant_id": id, "display_name": str(record.get("display_name", id)), "is_human": bool(record.get("is_human", false)), "grid_slot": grid_slot})
	var built_state := RaceState.build_state(p_progress, state_participants, {
		"laps": int(p_options.get("laps", 1)),
		"tick_rate_hz": float(p_options.get("tick_rate_hz", 60.0)),
		"countdown_seconds": float(p_options.get("countdown_seconds", 3.0)),
		"finish_policy": p_options.get("finish_policy", RaceState.FINISH_POLICY_STANDARD),
		"standard_finish_deadline_seconds": float(p_options.get("standard_finish_deadline_seconds", p_options.get("standard_deadline_seconds", 120.0))),
		"wait_for_humans_deadline_seconds": float(p_options.get("wait_for_humans_deadline_seconds", RaceState.DEFAULT_WAIT_FOR_HUMANS_DEADLINE_SECONDS)),
		"reference_event_seconds": float(p_options.get("reference_event_seconds", 0.0)),
		"safety_cap_seconds": p_options.get("safety_cap_seconds", 600.0),
	})
	if not bool(built_state["ok"]):
		return built_state
	sim.state = built_state["state"]
	if sim.state.finish_policy == RaceState.FinishPolicy.FREE_RUN:
		sim._telemetry_limit = PRACTICE_TELEMETRY_LIMIT
	var built_rules := RaceRules.build(p_progress, {"tick_rate_hz": sim.state.tick_rate_hz})
	if not bool(built_rules["ok"]):
		return built_rules["refusal"]
	sim.rules = built_rules["rules"]
	sim._initial = sim.initial_state()
	return {"ok": true, "simulation": sim}


static func _participant_personality(p_record: Dictionary, p_default: int) -> int:
	var raw: Variant = p_record.get("personality", p_default)
	if typeof(raw) == TYPE_STRING:
		match raw:
			"cautious": return ClassicPlanner.Personality.CAUTIOUS
			"assertive": return ClassicPlanner.Personality.ASSERTIVE
			"balanced": return ClassicPlanner.Personality.BALANCED
		return -1
	if typeof(raw) != TYPE_INT or int(raw) not in [ClassicPlanner.Personality.CAUTIOUS, ClassicPlanner.Personality.BALANCED, ClassicPlanner.Personality.ASSERTIVE]:
		return -1
	return int(raw)


## Presentation projection of the existing RaceState deadline API. Returns
## seconds remaining, or -1 when no finish deadline is active.
func deadline_seconds_remaining() -> float:
	if state.deadline_tick < 0:
		return -1.0
	return float(state.deadline_tick - state.race_ticks) / state.tick_rate_hz


func deadline_status() -> Dictionary:
	var remaining := deadline_seconds_remaining()
	return {
		"finish_policy": state.finish_policy_name,
		"deadline_tick": state.deadline_tick,
		"deadline_reason": state.deadline_reason,
		"seconds_remaining": remaining,
		"safety_cap_seconds_remaining": float(state.safety_cap_ticks_remaining) / state.tick_rate_hz if state.safety_cap_tick >= 0 else -1.0,
		"safety_warning": state.safety_cap_tick >= 0 and state.safety_cap_ticks_remaining <= 30 * int(state.tick_rate_hz),
	}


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
	var options := {
		"seed": seed_value, "laps": state.laps, "max_ticks": max_ticks,
		"tick_rate_hz": state.tick_rate_hz, "difficulty": difficulty,
		"personality": personality, "countdown_seconds": float(state.countdown_ticks) / state.tick_rate_hz,
		"finish_policy": state.finish_policy_name,
		"standard_finish_deadline_seconds": float(state.snapshot()["standard_deadline_ticks"]) / state.tick_rate_hz,
		"wait_for_humans_deadline_seconds": float(state.snapshot()["wait_for_humans_deadline_ticks"]) / state.tick_rate_hz,
		"reference_event_seconds": _reference_event_seconds,
		"seeded_grid": _seeded_grid,
		"safety_cap_seconds": null if state.safety_cap_tick < 0 else float(state.safety_cap_tick) / state.tick_rate_hz,
	}
	if drift_phase_revision != 0:
		options["drift_phase_revision"] = drift_phase_revision
	return {
		"schema": SCHEMA,
		"seed": seed_value,
		"difficulty": difficulty,
		"personality": personality,
		"finish_policy": state.finish_policy_name,
		"seeded_grid": _seeded_grid,
		"participants": _participant_records(),
		"options": options,
		"tuning_identity": tuning_identity,
		"course": progress.summary(),
		"grid": _grid_state(),
	}


func _participant_records() -> Array:
	var records: Array = []
	for participant in state.participants:
		var runtime: CarRuntime = cars[participant.participant_id]
		var record := {
			"participant_id": participant.participant_id,
			"display_name": participant.display_name,
			"is_human": participant.is_human,
			"grid_slot": participant.grid_slot,
			"requested_grid_slot": runtime.requested_grid_slot,
			"personality": runtime.personality,
		}
		# Present only when it differs from Standard, so default captures, their
		# digests and the replay shape stay exactly as before.
		if runtime.stability_assist != PlayerRoster.STABILITY_STANDARD:
			record["stability_assist"] = runtime.stability_assist
		records.append(record)
	return records


func _grid_state() -> Dictionary:
	var out := {}
	for id in cars:
		var runtime: CarRuntime = cars[id]
		out[id] = {"station_m": runtime.station_m, "lateral_m": runtime.lateral_m, "distance_m": runtime.distance_m, "grid_slot": state.participant(id).grid_slot, "personality": runtime.personality_name}
	return out


## Runtime-only interactive history bound. Zero restores complete recording;
## this is deliberately absent from initial-state/replay options and schemas.
func set_live_telemetry_limit(p_limit: int) -> bool:
	if p_limit < 0:
		return false
	_telemetry_limit = p_limit
	if _telemetry_limit > 0:
		_has_used_live_telemetry = true
		while telemetry.size() > _telemetry_limit:
			telemetry.pop_front()
	return true


## Live-only events and discarded diagnostics are absent when restoring the
## standalone replay schema, even if a caller later removes the live limit.
func has_replay_telemetry() -> bool:
	return not _has_used_live_telemetry and _style_driver_id.is_empty() and manual_reset_count == 0


## Queue one manual reset for a human participant that is still racing. It
## is applied on the next running tick through `_recover()`; a repeated
## request before then is the same single reset. Refused for unknown ids,
## AI participants and cars that are not racing.
func request_manual_reset(p_participant_id: String) -> Dictionary:
	if state == null or not cars.has(p_participant_id):
		return {"ok": false, "error": "unknown participant '%s'" % p_participant_id}
	var participant: RaceState.RaceParticipant = state.participant(p_participant_id)
	if participant == null or not participant.is_human:
		return {"ok": false, "error": "only a human driver can request a reset"}
	if state.phase != RaceState.Phase.RUNNING or participant.status != RaceState.ParticipantStatus.ACTIVE:
		return {"ok": false, "error": "the car is not racing"}
	_manual_reset_requests[p_participant_id] = true
	return {"ok": true}


func has_manual_reset_request(p_participant_id: String) -> bool:
	return _manual_reset_requests.has(p_participant_id)


## Called once a running tick has committed: every request was either applied
## in that tick or belongs to a car that stopped racing in it.
func _finish_manual_resets(p_applied: int) -> void:
	manual_reset_count += p_applied
	_manual_reset_requests.clear()


func _append_telemetry(p_record: Dictionary) -> void:
	if _telemetry_limit > 0 and telemetry.size() >= _telemetry_limit:
		telemetry.pop_front()
	telemetry.append(p_record)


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
	if jolt_backend != null:
		return jolt_backend.step(p_overrides)
	var manual_resets := 0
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
				var plan := runtime.planner.plan(observation, runtime.personality)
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
			var drift_proposal: Dictionary = {}
			if drift_phase_revision != 0:
				drift_proposal = _propose_drift(runtime, command)
				if not bool(drift_proposal.get("ok", false)):
					return _refuse(Refusal.TICK_REFUSED, drift_proposal["error"])
				proposal = ArcadeMotor.propose(runtime.car, command, tuning_by_id[id],
					ArcadeMotor.DT, drift_proposal["blend"], drift_proposal["stability"])
			var next_distance := runtime.distance_m + proposal.displacement_m.y
			var next_station := _station_for(progress, next_distance)
			var next_lateral := runtime.lateral_m + proposal.displacement_m.x
			var candidate := proposal.state.copy()
			candidate.position_m = Vector2(next_lateral, next_station)
			proposed[id] = {"state": candidate, "station": next_station, "lateral": next_lateral, "distance": next_distance,
				"advance": proposal.displacement_m.y, "command": command, "drift": drift_proposal}
			if id == _style_driver_id:
				proposed[id]["lap"] = participant.lap_index
			rules_input[id] = _car_record(participant, candidate, next_station, next_lateral)
		else:
			rules_input[id] = _car_record(participant, runtime.car, runtime.station_m, runtime.lateral_m)
	var rule_result := rules.advance_tick(state, rules_input)
	if not bool(rule_result["ok"]):
		return rule_result
	for id in active_ids:
		var participant: RaceState.RaceParticipant = state.participant(id)
		if participant.status != RaceState.ParticipantStatus.ACTIVE or state.phase != RaceState.Phase.RUNNING:
			continue
		var runtime: CarRuntime = cars[id]
		var decision: RaceRules.Decision = rule_result["decisions"][id]
		runtime.executed_command = proposed[id]["command"]
		if drift_phase_revision != 0:
			_commit_drift(runtime, proposed[id]["drift"])
		runtime.last_rules = decision.to_dictionary()
		var manual := _manual_reset_requests.has(id)
		if decision.shortcut_penalty == RaceRules.PENALTY_RESET or decision.stuck or manual:
			_recover(participant, runtime, decision)
			manual_resets += int(manual)
			tick_inputs[id] = {"progress_m": _lap_progress(runtime.distance_m, participant.lap_index), "gate_indices": []}
			continue
		var old_distance := runtime.distance_m
		runtime.station_m = float(proposed[id]["station"])
		runtime.lateral_m = float(proposed[id]["lateral"])
		runtime.distance_m = float(proposed[id]["distance"])
		runtime.car = proposed[id]["state"]
		runtime.car.valid_progress_m = runtime.distance_m
		tick_inputs[id] = {
			"progress_m": _lap_progress(runtime.distance_m, participant.lap_index),
			"gate_indices": _crossed_gates(old_distance, runtime.distance_m, participant),
		}
	var advanced := state.advance_tick(tick_inputs)
	if not bool(advanced["ok"]):
		return advanced
	_finish_manual_resets(manual_resets)
	var proximity := _proximity_pairs()
	if not _style_driver_id.is_empty() and tick_inputs.has(_style_driver_id):
		_commit_style(cars[_style_driver_id], proposed[_style_driver_id])
	# A recovery must rewind the rules' progress as well as the runtime car.
	# Otherwise the next tick sees the pre-recovery overshoot and resets again.
	for id in tick_inputs:
		var participant: RaceState.RaceParticipant = state.participant(id)
		assert(participant.progress_m == float(tick_inputs[id]["progress_m"]),
			"participant/runtime progress diverged after tick commit")
	if state.phase == RaceState.Phase.RUNNING:
		_commit_gears()
	var tick_record := {
		"tick": state.race_ticks,
		"phase_before": "running" if not proposed.is_empty() else "countdown",
		"cars": _tick_car_telemetry(),
		"events": advanced["events"].duplicate(true),
		"proximity_pairs": proximity,
	}
	_append_telemetry(tick_record)
	return {"ok": true}


func _needs_replan(p_tick: int, p_runtime: CarRuntime) -> bool:
	return p_runtime.last_planner_telemetry.is_empty() or p_tick % ClassicPlanner.PERIOD_TICKS == 0


# Traffic geometry follows physical route positions even when correction
# displacement is excluded from validated race progress.
func _traffic_distance(p_id: String) -> float:
	var runtime: CarRuntime = cars[p_id]
	if jolt_backend != null:
		var item = jolt_backend.body_for(p_id)
		if item != null:
			return item.projection_station_s
	return runtime.distance_m


func _observation(p_participant: RaceState.RaceParticipant, p_runtime: CarRuntime,
		p_ranking: Array = []) -> ClassicPlanner.ClassicObservation:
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
	observation.road_curvature_50m = _curvature_at(p_runtime.station_m + 50.0) / CURVATURE_SCALE_M
	observation.road_width_20m = _frame_at(p_runtime.station_m + 20.0)["width_m"]
	observation.history_previous_pass_side = p_runtime.planner.state.previous_pass_side
	observation.history_seconds_since_attempt = float(state.race_ticks - p_runtime.planner.state.last_decision_tick) / state.tick_rate_hz if p_runtime.planner.state.last_decision_tick >= 0 else 0.0
	observation.history_recent_contact = p_runtime.proximity_ticks > 0
	observation.reset_generation = p_runtime.recovery_count
	# An empty ranking keeps the historical per-caller `state.ranking()` read.
	# A non-empty ranking is a caller-owned pre-advance snapshot.
	var ranking: Array = p_ranking if not p_ranking.is_empty() else state.ranking()
	var ego_traffic_distance := _traffic_distance(p_participant.participant_id)
	for other_id in ranking:
		if other_id == p_participant.participant_id:
			continue
		var other: CarRuntime = cars[other_id]
		var gap := _traffic_distance(str(other_id)) - ego_traffic_distance
		if absf(gap) > ClassicPlanner.NEIGHBOR_AHEAD_M:
			continue
		var neighbour := ClassicPlanner.Neighbor.new()
		neighbour.participant_id = other_id
		neighbour.route_gap_m = gap
		neighbour.lateral_gap_m = other.lateral_m - p_runtime.lateral_m
		# Ego car state is unchanged while this observation is assembled.
		neighbour.rel_forward_speed_m_s = other.car.forward_speed_m_s() - observation.ego_speed_m_s
		neighbour.rel_lateral_speed_m_s = other.car.lateral_speed_m_s() - observation.ego_lateral_speed_m_s
		observation.neighbors.append(neighbour)
	return observation


## RaceRules consumes the world road plane, so the route-local car is rotated
## by the route yaw at its own station. `progress_m` stays the committed value;
## the rules derive their own per-tick delta from it.
func _car_record(p_participant: RaceState.RaceParticipant, p_car: CarState, p_station: float, p_lateral: float) -> Dictionary:
	var pose := _route_pose_at(p_station)
	var forward: Vector2 = pose["forward"]
	var right := Vector2(forward.y, -forward.x)
	var velocity := right * p_car.velocity_m_s.x + forward * p_car.velocity_m_s.y
	return {
		"participant_id": p_participant.participant_id,
		"position_m": (pose["position"] as Vector2) + right * p_lateral,
		"velocity_m_s": velocity,
		"heading_rad": p_car.heading_rad + atan2(forward.x, forward.y),
		"grounded": p_car.grounded,
		"progress_m": p_participant.progress_m,
		"lap_index": p_participant.lap_index,
		"next_gate_index": p_participant.next_gate_index,
		"lateral_offset_m": p_lateral,
	}


## The next required gate is crossed when the continuous race distance passes
## its distance in the participant's current lap. Backward travel never crosses.
func _crossed_gates(p_old_distance: float, p_new_distance: float, p_participant: RaceState.RaceParticipant) -> Array:
	var indices: Array = []
	var gate: CourseProgress.Gate = progress.gate(p_participant.next_gate_index)
	if gate == null:
		return indices
	var target := float(p_participant.lap_index) * progress.lap_length_m + gate.station_s
	if p_old_distance < target and p_new_distance >= target:
		indices.append(p_participant.next_gate_index)
	return indices


## In-lap progress for RaceState/RaceRules, which accept only [0, lap_length].
## Behind the start line (negative distance) or after reversing over a lap line
## the car reports 0. On the tick that crosses the finish line RaceState
## advances the lap with this crossing, so the overshoot past the line is
## reported as the new lap's progress.
func _lap_progress(p_distance: float, p_lap_index: int) -> float:
	if p_distance <= 0.0:
		return 0.0
	var in_lap := p_distance - float(p_lap_index) * progress.lap_length_m
	if in_lap >= progress.lap_length_m:
		in_lap = fmod(in_lap, progress.lap_length_m)
	return clampf(in_lap, 0.0, progress.lap_length_m)


## Physical course station for a race distance: wrapped on a closed loop, the
## distance itself on an open table (negative on its off-table grid).
static func _station_for(p_progress: CourseProgress.Progress, p_distance: float) -> float:
	if p_progress.closed:
		return fposmod(p_distance, p_progress.lap_length_m)
	return p_distance


## Recovery never moves a car ahead of its committed distance and never rebases
## it. A stuck car recovers in place: in this route-locked harness its committed
## route position is on the road, so the nearest legal position at or behind
## valid progress is the position itself. A shortcut reset returns to the rules'
## reset anchor in the current lap when that anchor is behind the car; an
## anchor at or ahead of the car (none found, or a total-progress anchor lookup
## beyond the first lap) falls back to the in-place position.
func _recover(p_participant: RaceState.RaceParticipant, p_runtime: CarRuntime, p_decision: RaceRules.Decision) -> void:
	var target := p_runtime.distance_m
	var lateral := _road_lateral(p_runtime.station_m, p_runtime.lateral_m)
	if p_decision.shortcut_penalty == RaceRules.PENALTY_RESET and p_decision.reset_anchor_index >= 0:
		var anchor_distance := float(p_participant.lap_index) * progress.lap_length_m + p_decision.reset_anchor_station_s
		if anchor_distance < target:
			target = anchor_distance
			lateral = 0.0
	p_runtime.distance_m = target
	p_runtime.station_m = _station_for(progress, target)
	p_runtime.lateral_m = lateral
	p_runtime.car.position_m = Vector2(p_runtime.lateral_m, p_runtime.station_m)
	p_runtime.car.velocity_m_s = Vector2(0.0, RECOVERY_SPEED_M_S)
	p_runtime.car.heading_rad = 0.0
	p_runtime.car.valid_progress_m = p_runtime.distance_m
	p_runtime.recovery_count += 1
	p_runtime.planner.reset()
	p_runtime.last_planner_telemetry = {}
	rules.note_respawn(p_participant.participant_id)
	if drift_phase_revision != 0:
		_reset_drift(p_runtime)
	if p_runtime.gearbox != null:
		# A recovery resets the car to a forward crawl; clear the indication
		# state so the recovered car starts from gear 1 with a fresh dwell.
		p_runtime.gearbox.reset()
		p_runtime.car.gear_index = 1


## Advance each active car's automatic-gear indication once for the committed
## running tick and mirror the selected gear into `CarState.gear_index` for the
## HUD. Called from both the kinematic and Jolt commit points after the tick's
## motion and rules are final, so it is indication-only: the motor never reads
## the gear, and this cannot change committed motion, ranking or timing.
func _commit_gears() -> void:
	for id in cars:
		var runtime: CarRuntime = cars[id]
		var participant: RaceState.RaceParticipant = state.participant(id)
		if participant.status != RaceState.ParticipantStatus.ACTIVE or runtime.gearbox == null:
			continue
		var proposal := runtime.gearbox.propose(runtime.car)
		if proposal == null:
			continue
		runtime.car.gear_index = proposal.gear_index


func _road_lateral(p_station: float, p_lateral: float) -> float:
	var half_width := maxf(0.0, float(_frame_at(p_station)["width_m"]) * 0.5 - CAR_HALF_WIDTH_M)
	return clampf(p_lateral, -half_width, half_width)


## Lookups wrap on a closed loop, so a car near the line sees the road ahead
## across the seam; an open table clamps to its ends.
func _lookup_station(p_station: float) -> float:
	if progress.closed:
		return fposmod(p_station, progress.lap_length_m)
	return clampf(p_station, 0.0, progress.lap_length_m)


func _samples() -> RouteSamples:
	if _route_samples == null or _route_samples.source != progress:
		_route_samples = RouteSamples.new(progress)
	return _route_samples


static func _table_lookup_station(p_table: RouteSamples, p_station: float) -> float:
	if p_table.closed:
		return fposmod(p_station, p_table.lap_length_m)
	return clampf(p_station, 0.0, p_table.lap_length_m)


## Interpolated route pose from the committed progress samples. Position
## remains the horizontal `(x, -z)` point for existing consumers; absolute
## world height and bank are exposed separately for vertical placement.
func _route_pose_at(p_station: float) -> Dictionary:
	# Packed sample access avoids a script getter call per sample field.
	var table := _samples()
	var station := _table_lookup_station(table, p_station)
	var lo := table.floor_index(station)
	var hi := mini(lo + 1, table.count - 1)
	var a_station: float = table.stations[lo]
	var span: float = table.stations[hi] - a_station
	var weight := clampf((station - a_station) / span, 0.0, 1.0) if span > 0.0 else 0.0
	var tangent := table.forwards[lo].lerp(table.forwards[hi], weight)
	var forward := Vector2(tangent.x, -tangent.z)
	forward = Vector2(0.0, 1.0) if forward.length() <= 1.0e-9 else forward.normalized()
	var point := table.positions[lo].lerp(table.positions[hi], weight)
	var banked_right_y := lerpf(table.rights[lo].y, table.rights[hi].y, weight)
	return {"forward": forward, "position": Vector2(point.x, -point.z),
		"height_m": point.y, "banked_right_y": banked_right_y}


func _frame_at(p_station: float) -> Dictionary:
	var table := _samples()
	var lo := table.floor_index(_table_lookup_station(table, p_station))
	return {"width_m": table.widths[lo], "forward": table.forwards[lo], "right": table.rights[lo]}


## Signed curvature in percent, derived from neighbouring frame headings.
## Exact samples retain the centred neighbour-span estimate; arbitrary stations
## interpolate the two adjacent segment curvatures by station distance.
func _curvature_at(p_station: float) -> float:
	var table := _samples()
	var count := table.count
	if count < 2 or not is_finite(p_station):
		return 0.0
	var station := _table_lookup_station(table, p_station)
	var lo := table.floor_index(station)
	if lo == count - 1 or absf(table.stations[lo] - station) <= 1.0e-6:
		return _table_segment_curvature(table, maxi(0, lo - 1), lo)
	var first := _table_segment_curvature(table, lo, lo + 1)
	var second := _table_segment_curvature(table, lo, mini(count - 1, lo + 2))
	var start_station: float = table.stations[lo]
	var next_station: float = table.stations[lo + 1]
	var span: float = next_station - start_station
	if span <= 0.0:
		return first
	var weight := clampf((station - start_station) / span, 0.0, 1.0)
	return lerpf(first, second, weight)


# Signed segment curvature between two packed samples, in percent.
static func _table_segment_curvature(p_table: RouteSamples, p_first: int, p_second: int) -> float:
	var span: float = p_table.stations[p_second] - p_table.stations[p_first]
	if span <= 0.0:
		return 0.0
	return clampf(p_table.forwards[p_first].signed_angle_to(p_table.forwards[p_second], Vector3.UP) / span * 100.0, -1.0, 1.0)


func _tick_car_telemetry() -> Dictionary:
	var out := {}
	for id in cars:
		var runtime: CarRuntime = cars[id]
		var participant: RaceState.RaceParticipant = state.participant(id)
		var command_record := {"steer": runtime.command.steer, "throttle": runtime.command.throttle, "brake": runtime.command.brake}
		if drift_phase_revision != 0:
			command_record["handbrake"] = runtime.command.handbrake
		var telemetry := {
			"station_m": runtime.station_m, "lateral_m": runtime.lateral_m,
			"distance_m": runtime.distance_m, "progress_m": participant.progress_m,
			"speed_m_s": runtime.car.speed_m_s(), "recovery_count": runtime.recovery_count,
			"personality": runtime.personality_name,
			"planner": runtime.last_planner_telemetry.duplicate(true),
			"rules": runtime.last_rules.duplicate(true),
			"command": command_record,
		}
		if drift_phase_revision != 0:
			telemetry["drift_phase_revision"] = drift_phase_revision
			telemetry["drift_phase"] = runtime.drift_phase
			telemetry["drift_blend"] = runtime.drift_blend
		if id == _style_driver_id:
			telemetry["style_rule_revision"] = DriftStyle.RULE_REVISION
			telemetry["style_points"] = style_points(id)
		out[id] = telemetry
	return out


## Scoring is an attempt-local side effect of eligible solo RaceWorld modes.
## Stock replay and learning builds never enable it.
func enable_style_scoring(p_human_id: String, p_zones: CourseDriftZones) -> bool:
	if state.phase != RaceState.Phase.GRID or drift_phase_revision == 0:
		return false
	if p_zones == null or p_zones.zones().is_empty():
		return false
	if p_zones.course_id() != progress.course_id or p_zones.road_revision() != progress.revision:
		return false
	var participant := state.participant(p_human_id)
	if participant == null or not participant.is_human or not _style_driver_id.is_empty():
		return false
	_style_driver_id = p_human_id
	_drift_style_zones = p_zones
	(cars[p_human_id] as CarRuntime).style_state = DriftStyle.State.new()
	return true


func _commit_style(p_runtime: CarRuntime, p_proposed: Dictionary) -> void:
	var recovered := p_runtime.recovery_count != p_runtime.style_recovery_generation
	var zone: CourseDriftZones.Zone = _drift_style_zones.lookup(p_runtime.station_m)
	var frame := _frame_at(p_runtime.station_m)
	# Style measures the turn traversed at each committed station.
	# The fixed progress samples are 8 m apart and sit between motor ticks.
	var tangent: Vector2 = _route_pose_at(p_runtime.station_m)["forward"]
	var heading := atan2(tangent.x, tangent.y)
	var last_rules := p_runtime.last_rules
	var on_corridor := bool(last_rules.get("on_corridor", false)) \
		and absf(p_runtime.lateral_m) <= float(frame["width_m"]) * 0.5 - CAR_HALF_WIDTH_M
	var invalid := bool(last_rules.get("shortcut", false)) or bool(last_rules.get("wrong_way", false))
	var drift: Dictionary = p_proposed.get("drift", {})
	var result := DriftStyle.evaluate(p_runtime.style_state, {
		"lap": int(p_proposed.get("lap", 0)), "turn_key": zone.turn_id if zone != null else "", "zone_sign": zone.turn_sign if zone != null else 0,
		"drift_sign": int(drift.get("drift_sign", 0)), "phase": int(drift.get("phase", -1)),
		"event": int(drift.get("event", -1)), "speed": p_runtime.car.speed_m_s(),
		"slip_deg": -p_runtime.car.slip_deg(), # Positive follows nose rotation.
		"forward_travel": float(p_proposed.get("advance", 0.0)), "course_heading": rad_to_deg(heading),
		"grounded": p_runtime.car.grounded, "contact": p_runtime.drift_contact,
		"reset": recovered,
		"immunity": rules.is_immune(_style_driver_id),
		"valid_travel": on_corridor and not invalid and not recovered,
	})
	if bool(result.get("ok", false)):
		p_runtime.style_state = result["state"]
	p_runtime.style_recovery_generation = p_runtime.recovery_count


## Returns the earned integer points for this attempt. Disabled style and
## unknown participants have no result allocation. Payout callers additionally
## require a classified finish; DNF/abandon cannot convert this state to credits.
func style_points(p_id: String) -> int:
	if p_id.is_empty() or p_id != _style_driver_id:
		return 0
	var runtime: CarRuntime = cars[p_id]
	if runtime.style_state == null:
		return 0
	return DriftStyle.total_points(runtime.style_state)


func _propose_drift(p_runtime: CarRuntime, p_command: DriverCommand) -> Dictionary:
	var result := DriftPhase.propose(p_runtime.car, p_command, p_runtime.drift_phase_state,
		p_runtime.previous_forward_speed_m_s, p_runtime.drift_contact, p_runtime.drift_tuning)
	if not bool(result.get("ok", false)):
		return result
	return {"ok": true, "state": result["state"], "blend": result["proposal"].drift_blend,
		"stability": result["proposal"].stability_factor, "phase": result["proposal"].phase,
		"event": result["proposal"].event, "drift_sign": result["proposal"].drift_sign}


func _commit_drift(p_runtime: CarRuntime, p_proposal: Dictionary) -> void:
	p_runtime.drift_phase_state = p_proposal["state"]
	p_runtime.drift_phase = p_proposal["phase"]
	p_runtime.drift_event = p_proposal["event"]
	p_runtime.drift_blend = p_proposal["blend"]
	p_runtime.previous_forward_speed_m_s = p_runtime.car.forward_speed_m_s()
	p_runtime.drift_contact = false


func _reset_drift(p_runtime: CarRuntime) -> void:
	p_runtime.drift_phase_state = DriftPhase.reset(p_runtime.executed_command.handbrake,
		p_runtime.executed_command.brake)
	p_runtime.drift_phase = DriftPhase.DriftPhaseModel.Phase.GRIP
	p_runtime.drift_event = DriftPhase.DriftPhaseModel.Event.NONE
	p_runtime.drift_contact = false
	p_runtime.drift_blend = 0.0
	p_runtime.previous_forward_speed_m_s = p_runtime.car.forward_speed_m_s()


func _proximity_pairs() -> Array:
	var pairs: Array = []
	var ids := state.ranking()
	if ids.size() < 2:
		return pairs
	var traffic_distances: Array[float] = []
	for id in ids:
		traffic_distances.append(_traffic_distance(str(id)))
	for first in range(ids.size()):
		for second in range(first + 1, ids.size()):
			var a: CarRuntime = cars[ids[first]]
			var b: CarRuntime = cars[ids[second]]
			if absf(traffic_distances[first] - traffic_distances[second]) <= CONTACT_DISTANCE_M and absf(a.lateral_m - b.lateral_m) <= CONTACT_DISTANCE_M:
				a.proximity_ticks += 1
				b.proximity_ticks += 1
				if drift_phase_revision != 0 and jolt_backend == null:
					a.drift_contact = true
					b.drift_contact = true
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
