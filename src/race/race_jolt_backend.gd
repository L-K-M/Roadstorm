class_name RaceJoltBackend
extends RefCounted
## Explicit production Jolt backend for RaceSimulation.
##
## One coordinator owns the 60 Hz logical clock. This object senses support and
## runs ArcadeMotor proposals from captured tick-start poses, then submits every
## car together to RaceMotionTick. Only committed travel reaches RaceRouteMotion
## and RaceState. The historical route-local backend remains the default.
## Forward witnesses are published only for RaceState gate_accepted events
## after commit. forward_witnesses() is the passive accessor; every step clears
## it first, so refusal/countdown/finish cannot expose stale time.
## Complete collinear contact-free travel may span cast substeps. Partial,
## bent, clamped, corrected and commit-discrepant crossings keep time -1.

const RaceState := preload("res://src/race/race_state.gd")
const RaceRules := preload("res://src/race/race_rules.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const MotionTick := preload("res://src/race/race_motion_tick.gd")
const RouteMotion := preload("res://src/race/race_route_motion.gd")
const WorldPhysics := preload("res://src/race/race_world_physics.gd")
const MotionProbe := preload("res://src/race/race_motion_probe.gd")
const SupportProbe := preload("res://src/simulation/ground_support_probe.gd")
const MotorBody := preload("res://src/simulation/motor_body_adapter.gd")
const Motor := preload("res://src/simulation/arcade_motor.gd")
const Command := preload("res://src/simulation/driver_command.gd")
const ImpactFeed := preload("res://src/race/race_impact_feed.gd")
const TickProfiler := preload("res://src/race/race_tick_profiler.gd")

const BACKEND_ID := "roadstorm.race_jolt.v1"
const STATIC_MASK := 1
const RACER_LAYER := 2
const GROUND_CLEARANCE_M := 0.05
const MAX_FOOTPRINT_RISE_M := 0.36
# Open roads can carry simultaneous bank and grade under an upright hull.
const MAX_OPEN_FOOTPRINT_RISE_M := 0.8
const SUPPORT_CLEARANCE_MARGIN_M := 0.4
const MAX_INVALID_WORLD_RECOVERIES_PER_TICK := 8
# A blocked recovery anchor is retried this far back along the route, in
# ANCHOR_SETBACK_STEPS steps, before the last committed pose is used.
const ANCHOR_SETBACK_M := 0.5
const ANCHOR_SETBACK_STEPS := 4
# Key of the refused-attempt result naming cars the rules found stuck after
# their own motion; step() repeats the attempt without that motion.
const STUCK_AFTER_MOTION_KEY := "stuck_after_motion"

## Only trusted host setup may preserve its already validated initial offsets.
## All normal grid placement and later recovery retain the historical clamp.
enum InitialPlacement { CLAMPED, PRESERVE_PREPARED }

# Reused per car so ordinary ticks do not allocate a fresh rollback record.
class PreparationCheckpoint extends RefCounted:
	var id := ""
	var car: CarState
	var car_values := CarState.new()
	var body_transform := Transform3D()
	var anchor := Transform3D()
	var projection_station := 0.0
	var projection_valid := false
	var last_result: MotionTick.CarResult
	var station := 0.0
	var distance := 0.0
	var lateral := 0.0
	var recovery_count := 0
	var hold_ticks := 0
	var last_rules: Dictionary
	var had_physics := false
	var previous_physics: Variant
	var drift_state: Variant
	var drift_phase := 0
	var drift_event := 0
	var drift_blend := 0.0
	var previous_forward_speed := 0.0
	var drift_contact := false
	var command: DriverCommand
	var executed_command: DriverCommand
	var planner_telemetry: Dictionary
	var intent: Dictionary
	var planner := ClassicPlanner.PrecommitCheckpoint.new()
	var support_normal := Vector3.ZERO
	var air_velocity := Vector3.ZERO
	var support_distance := 0.0
	var cached_support: SupportProbe.Result
	var support_transform := Transform3D()
	var cached_support_distance := NAN
	var collision_mask := 0


class CarBody extends RefCounted:
	var body: CharacterBody3D
	var shape: BoxShape3D
	var support: MotorBody.SupportContext
	var intent: Dictionary = {}
	var last_result: MotionTick.CarResult
	var last_safe_transform := Transform3D()
	var support_transform := Transform3D()
	var cached_support: SupportProbe.Result
	var cached_support_distance_m := NAN
	var projection_valid := false
	# Unwrapped physical route cursor; runtime.distance_m is credited travel.
	var projection_station_s := 0.0
	var recovery_hold_ticks := 0
	var preparation := PreparationCheckpoint.new()

class TrackedProbe extends MotionProbe:
	var fault_ids: Array[String] = []

	func cast_hull(participant_id: String, hull_size_m: Vector3, from: Transform3D, motion_m: Vector3):
		var hit := super.cast_hull(participant_id, hull_size_m, from, motion_m)
		if hit == null and not fault_ids.has(participant_id):
			fault_ids.append(participant_id)
		return hit

var _simulation_ref: WeakRef
var bodies: Dictionary = {}
var route: RouteMotion
var motion: MotionTick
var last_result: MotionTick.Result
var impact_feed: ImpactFeed
var last_impact_report: ImpactFeed.Report
# Forward witnesses from the latest successful RaceState advancement.
var _last_forward_witnesses: Array[Dictionary] = []
# Explicit opt-in launch-seam witness: pre-increment tick of the last successful
# running commit. A refusal restores last_result but cannot restore this marker.
var _forward_start_seam_committed_tick := -1
var setup_error := ""
var invalid_world_recoveries := 0
var last_invalid_world_recoveries: Array[String] = []
# Optional, private lab witness. Unset during normal racing.
var _yaw_retry_observer := Callable()
# Tick side effects remain provisional until race-state advancement succeeds.
var _recovery_journal: Dictionary = {}
var _held_tick_journal: Dictionary = {}
var _tick_car_journal: Array[CarBody] = []
var _tick_provisional := false
var _rules_checkpoint := RaceRules.TickCheckpoint.new()
var _rules_checkpoint_active := false
# Development-only phase timing. Null in normal races; see set_tick_profiler().
var _profiler: TickProfiler = null

## Attach or detach (null) development phase timing for running ticks. The
## profiler only reads the clock, so attaching it never changes race results.
func set_tick_profiler(p_profiler: TickProfiler) -> void:
	_profiler = p_profiler

func owner_simulation():
	return _simulation_ref.get_ref() if _simulation_ref != null else null

func _init(p_simulation) -> void:
	_simulation_ref = weakref(p_simulation)

func shutdown() -> void:
	# Cancel deferred placement and release every engine/model reference before
	# the owning course tree frees its racer bodies.
	setup_error = "superseded"
	_simulation_ref = null
	bodies.clear()
	last_result = null
	impact_feed = null
	last_impact_report = null
	_last_forward_witnesses.clear()
	_forward_start_seam_committed_tick = -1
	_yaw_retry_observer = Callable()
	_recovery_journal.clear()
	_held_tick_journal.clear()
	_tick_car_journal.clear()
	_tick_provisional = false
	_rules_checkpoint_active = false
	route = null
	motion = null

func setup(p_world: World3D) -> String:
	if p_world == null or owner_simulation() == null or owner_simulation().state == null:
		return "Jolt backend requires a built simulation and World3D"
	if ProjectSettings.get_setting("physics/3d/physics_engine") != "Jolt Physics":
		return "explicit Jolt backend requires the Jolt Physics engine"
	var route_config := RouteMotion.Config.new()
	route_config.runoff_m = 2.0
	route_config.min_height_m = -0.75
	route_config.max_height_m = 2.5
	var progress: CourseProgress.Progress = owner_simulation().progress
	var widest_road_m := 0.0
	for index in progress.progress_sample_count:
		widest_road_m = maxf(widest_road_m, progress.progress_sample(index).width_m)
	# Include the road edge, legal runoff and a hull center above the frame.
	var lateral_bound := widest_road_m * 0.5 + route_config.runoff_m
	route_config.max_projection_distance_m = Vector2(lateral_bound, route_config.max_height_m).length()
	route = RouteMotion.new(owner_simulation().progress, route_config)
	var world_config := WorldPhysics.Config.new()
	world_config.static_collision_mask = STATIC_MASK
	motion = MotionTick.new(world_config)
	# Every accepted result has a strictly larger race tick, so the feed does
	# not need to digest results for same-tick retry comparison.
	impact_feed = ImpactFeed.new(
		ImpactEvent.Ledger.DEFAULT_PER_TICK_CAPACITY,
		ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS,
		world_config.hull_size_m,
		ImpactFeed.RetryPolicy.MONOTONIC
	)
	last_impact_report = null
	for raw in owner_simulation().cars:
		var id := str(raw)
		var runtime = owner_simulation().cars[id]
		var item := CarBody.new()
		item.projection_station_s = runtime.distance_m
		item.body = CharacterBody3D.new()
		item.body.name = "JoltRacer_" + id
		item.body.collision_layer = RACER_LAYER
		item.body.collision_mask = 0
		item.body.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
		item.body.up_direction = Vector3.UP
		item.body.floor_snap_length = 0.0
		item.body.floor_max_angle = 0.0
		item.shape = BoxShape3D.new()
		item.shape.size = world_config.hull_size_m
		var collision := CollisionShape3D.new()
		collision.shape = item.shape
		item.body.add_child(collision)
		var pose = _route_transform(runtime.station_m, runtime.lateral_m, _route_heading(runtime.station_m))
		item.body.global_transform = pose
		runtime.car.grounded = true
		item.support = MotorBody.SupportContext.new()
		item.support.support_config = SupportProbe.Config.new()
		item.support.support_config.hull_size_m = item.shape.size
		item.support.support_config.ray_length_m = 2.0
		item.support.support_config.max_support_distance_m = 0.95
		item.support.support_config.footprint_inset_fraction = 0.0
		bodies[id] = item
		# Add every body before probing: support masks stay static-only.
		# The world owner adds these nodes to the actual CourseSceneInstance tree.
	owner_simulation()._initial = owner_simulation().initial_state()
	return ""

func install_bodies(p_parent: Node, p_placement: InitialPlacement = InitialPlacement.CLAMPED) -> void:
	if p_placement not in [InitialPlacement.CLAMPED, InitialPlacement.PRESERVE_PREPARED]:
		setup_error = "invalid initial placement mode"
		return
	for id in bodies:
		var item: CarBody = bodies[id]
		p_parent.add_child(item.body)
	# Placement is deferred until Jolt has synchronized the newly added static
	# world. No tick can run until setup_error is cleared by the scene caller.
	_place_all.call_deferred(p_placement)

func _place_all(p_placement: InitialPlacement = InitialPlacement.CLAMPED) -> void:
	if not setup_error.is_empty() or owner_simulation() == null:
		return
	for id in bodies:
		var runtime = owner_simulation().cars[id]
		var error := _place_initial_or_recovery(str(id), runtime.station_m, runtime.lateral_m, p_placement)
		if not error.is_empty():
			setup_error = error
			return

func place_on_route(id: String, station: float, lateral: float) -> String:
	_last_forward_witnesses.clear()
	_forward_start_seam_committed_tick = -1
	# Public relocation and recovery always retain the normal road clamp.
	var item := body_for(id)
	if item == null:
		return "unknown Jolt racer " + id
	if not is_instance_valid(item.body):
		return "Jolt racer body was freed: " + id
	var previous_pose := item.body.global_transform
	var previous_anchor := item.last_safe_transform
	var previous_cursor := item.projection_station_s
	var error := _place_initial_or_recovery(id, station, lateral, InitialPlacement.CLAMPED)
	if not error.is_empty():
		item.body.global_transform = previous_pose
		item.last_safe_transform = previous_anchor
		return error
	var runtime = owner_simulation().cars[id]
	var continuous_station := station
	if owner_simulation().progress.closed:
		var lap_length: float = owner_simulation().progress.lap_length_m
		continuous_station += roundf((runtime.distance_m - station) / lap_length) * lap_length
	# Placement may have fallen back to an older safe anchor. Derive the cursor
	# from the accepted body, not the requested position.
	var projection := route.project(continuous_station, item.body.global_position)
	if not projection.get_ok():
		projection = route.project(previous_cursor, item.body.global_position)
	if not projection.get_ok():
		item.body.global_transform = previous_pose
		item.last_safe_transform = previous_anchor
		return "placed Jolt body could not be projected onto the route"
	item.projection_station_s = projection.station_s
	item.projection_valid = false
	# A backward relocation cannot make already credited route earnable twice.
	runtime.distance_m = minf(runtime.distance_m, projection.station_s)
	runtime.station_m = owner_simulation()._station_for(owner_simulation().progress, projection.station_s)
	runtime.lateral_m = projection.lateral_m
	runtime.car.position_m = Vector2(runtime.lateral_m, runtime.station_m)
	runtime.car.valid_progress_m = runtime.distance_m
	return ""


func _place_initial_or_recovery(id: String, station: float, lateral: float, p_placement: InitialPlacement) -> String:
	if p_placement not in [InitialPlacement.CLAMPED, InitialPlacement.PRESERVE_PREPARED]:
		return "invalid initial placement mode"
	var item := body_for(id)
	if item == null:
		return "unknown Jolt racer " + id
	if not is_instance_valid(item.body):
		return "Jolt racer body was freed: " + id
	var legal_lateral: float = lateral if p_placement == InitialPlacement.PRESERVE_PREPARED else owner_simulation()._road_lateral(station, lateral)
	var pose: Variant = _route_anchor(item, station, legal_lateral)
	if pose == null:
		return "no static road beneath racer " + id
	if _install_safe_anchor(item, pose):
		return ""
	if item.last_safe_transform == Transform3D():
		return "no static-safe anchor for racer " + id
	# A route anchor can be blocked even when the road ray hits. The road
	# collision creases at progress samples, and a hull placed on the slope
	# just before a crease can touch the next face: on Alpine Switchback and
	# Canyon Voltage the centre anchor is blocked in bands up to 0.75 m long
	# that end at a sample. Try the anchor a little further back first: the
	# last committed pose below can be one the car cannot leave (beside a
	# wall, where its next move overlapped), and recovering there again and
	# again kept a car from finishing. Behind the requested station the car
	# never gains progress; place_on_route() credits the accepted pose.
	for step in range(1, ANCHOR_SETBACK_STEPS + 1):
		var back := station - float(step) * ANCHOR_SETBACK_M
		if back < 0.0 and not owner_simulation().progress.closed:
			break
		var back_lateral: float = lateral if p_placement == InitialPlacement.PRESERVE_PREPARED else owner_simulation()._road_lateral(back, lateral)
		var back_pose: Variant = _route_anchor(item, back, back_lateral)
		if back_pose != null and _install_safe_anchor(item, back_pose):
			return ""
	# Fall back to the last committed static-safe pose without changing progress.
	if _install_safe_anchor(item, item.last_safe_transform):
		return ""
	return "no static-safe anchor for racer " + id

# The route pose at (station, lateral) dropped onto the static road below it,
# or null when no road is beneath it. Moves the body.
func _route_anchor(item: CarBody, station: float, lateral: float) -> Variant:
	var pose = _route_transform(station, lateral, _route_heading(station))
	pose.origin.y += 3.0
	item.body.global_transform = pose
	var space := item.body.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	query.from = pose.origin
	query.to = pose.origin + Vector3.DOWN * 5.0
	query.collision_mask = STATIC_MASK
	query.collide_with_areas = false
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return null
	pose.origin = hit["position"] + Vector3.UP * (0.5 * item.shape.size.y + GROUND_CLEARANCE_M)
	pose.origin.y += _planar_footprint_rise(item, pose.basis, hit["normal"])
	return pose

func _install_safe_anchor(item: CarBody, pose: Transform3D) -> bool:
	item.body.global_transform = pose
	var session := WorldPhysics.Session.new(item.body, item.shape, motion.world_config)
	var check := session.plan(pose)
	if check.status != WorldPhysics.Status.PLANNED:
		return false
	item.last_safe_transform = pose
	return true

func body_for(id: String) -> CarBody:
	return bodies.get(id) as CarBody

func _zero_input(id: String, item: CarBody, start: Transform3D) -> MotionTick.CarInput:
	var input := MotionTick.CarInput.new()
	input.id = id
	input.body = item.body
	input.hull_shape = item.shape
	input.tick_start_transform = start
	input.proposed_transform = start
	input.proposed_velocity_m_s = Vector3.ZERO
	input.mass_kg = 1200.0
	input.start_heading_rad = _body_heading(start)
	input.proposed_heading_rad = input.start_heading_rad
	input.respawn_immune = true
	return input

func visual_transform(id: String) -> Transform3D:
	var item := body_for(id)
	return item.body.global_transform if item != null else Transform3D()

func step(p_overrides: Dictionary) -> Dictionary:
	_last_forward_witnesses.clear()
	_forward_start_seam_committed_tick = -1
	if setup_error != "":
		return _refuse(setup_error)
	if owner_simulation().state.phase != RaceState.Phase.RUNNING:
		return _step_countdown()
	if _profiler != null:
		_profiler.begin_tick()
	# A car the rules find stuck after its own motion must not recover from
	# that motion, which could place it ahead of where it stuck. The attempt
	# is rolled back and repeated with each such car proposing no motion, so
	# it recovers from its committed pose, as the kinematic backend recovers
	# from the committed pre-tick state. Every repeat adds at least one car,
	# so a tick makes at most one attempt more than it has active cars.
	var stuck_resets: Dictionary = {}
	var result := _attempt_running(p_overrides, stuck_resets)
	while result.has(STUCK_AFTER_MOTION_KEY):
		for id in result[STUCK_AFTER_MOTION_KEY]:
			stuck_resets[id] = true
		result = _attempt_running(p_overrides, stuck_resets)
	if _profiler != null:
		_profiler.end_tick()
	return result

# One transactional attempt at a running tick. A refused attempt, including
# one returned for a stuck car, restores every car, rules and recovery
# record it touched.
func _attempt_running(p_overrides: Dictionary, p_stuck_resets: Dictionary) -> Dictionary:
	_forward_start_seam_committed_tick = -1
	var previous_recovery_count := invalid_world_recoveries
	var previous_recoveries: Array[String] = last_invalid_world_recoveries.duplicate()
	var previous_motion_result := last_result
	_recovery_journal.clear()
	_held_tick_journal.clear()
	_tick_car_journal.clear()
	_tick_provisional = true
	_rules_checkpoint_active = false
	var result := _step_running(p_overrides, p_stuck_resets)
	# Plan reuse is scoped to this tick's submissions, including refusals.
	if motion != null:
		motion.set_initial_plan_reuse(false)
	if not bool(result.get("ok", false)) and _tick_provisional:
		if _rules_checkpoint_active:
			owner_simulation().rules.restore_tick(_rules_checkpoint)
			last_result = previous_motion_result
		_restore_prepared_recoveries()
		_restore_tick_cars()
		for id in _held_tick_journal:
			body_for(str(id)).recovery_hold_ticks = _held_tick_journal[id]
		invalid_world_recoveries = previous_recovery_count
		last_invalid_world_recoveries = previous_recoveries
	_recovery_journal.clear()
	_held_tick_journal.clear()
	_tick_car_journal.clear()
	_tick_provisional = false
	_rules_checkpoint_active = false
	return result

func _step_running(p_overrides: Dictionary, p_stuck_resets: Dictionary) -> Dictionary:
	# The caller holds the simulation for the whole step; resolve it once.
	var sim = owner_simulation()
	last_invalid_world_recoveries = []
	var proposals: Array[MotionTick.CarInput] = []
	var rules_input: Dictionary = {}
	var crossings_by_id: Dictionary = {}
	var motor_states: Dictionary = {}
	var drift_states: Dictionary = {}
	var sensed_by_id: Dictionary = {}
	var recovered: Dictionary = {}
	var tick_duration_s: float = 1.0 / sim.state.tick_rate_hz
	# One pre-advance ranking is shared by the proposal loop and every
	# observation in this loop. No participant status/lap/gate/progress field is
	# written between this read and the last `_observation` call below;
	# `_recover_invalid_world` only changes body/runtime/rules state. The first
	# `state.advance_tick` of the tick is later, so the next step recomputes it.
	var ranked_ids: Array = sim.state.ranking()
	if _profiler != null:
		_profiler.lap(TickProfiler.Phase.RANKING)
	for id in ranked_ids:
		var participant = sim.state.participant(id)
		if participant.status != RaceState.ParticipantStatus.ACTIVE:
			continue
		var runtime = sim.cars[id]
		var item := body_for(id)
		if item == null:
			return _refuse("missing Jolt body " + str(id))
		var start := item.body.global_transform
		var will_plan: bool = sim._needs_replan(sim.state.race_ticks, runtime)
		_capture_tick_car(str(id), item, runtime, will_plan)
		if item.recovery_hold_ticks > 0:
			_held_tick_journal[id] = item.recovery_hold_ticks
			# A held racer must remain at its validated static-safe anchor. If an
			# outside move displaced it, revalidate placement before a zero-motion
			# proposal can commit an overlapping hull.
			if start != item.last_safe_transform:
				var hold_error := _prepare_invalid_world_recovery(id)
				if not hold_error.is_empty():
					# Anchor probing can move the body even when it refuses.
					item.body.global_transform = start
					return _refuse("Jolt held-body recovery refused: " + hold_error)
				last_invalid_world_recoveries.append(id)
				invalid_world_recoveries += 1
				start = item.body.global_transform
			item.recovery_hold_ticks -= 1
			recovered[id] = true
			proposals.append(_zero_input(str(id), item, start))
			continue
		var known_route_pose := item.projection_valid and item.last_result != null and item.last_result.final_transform == start
		if not known_route_pose and not route.project(item.projection_station_s, start.origin).get_ok():
			var projection_error := _prepare_invalid_world_recovery(id)
			if not projection_error.is_empty():
				return _refuse("Jolt projection recovery refused: " + projection_error)
			recovered[id] = true
			last_invalid_world_recoveries.append(id)
			invalid_world_recoveries += 1
			start = item.body.global_transform
			proposals.append(_zero_input(str(id), item, start))
			continue
		if sim.has_manual_reset_request(str(id)) or p_stuck_resets.has(id):
			# A manual reset recovers from the committed pre-tick progress and
			# pose, as on the kinematic backend: the car proposes no motion this
			# tick, so like a held car it gains no distance or crossing, and the
			# rule recovery below places it from there. A car the rules found
			# stuck after its motion in an earlier attempt at this tick (see
			# step()) recovers the same way.
			recovered[id] = true
			proposals.append(_zero_input(str(id), item, start))
			continue
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.CAPTURE)
		# One route pose supplies both the heading and the motor frame below;
		# the car's station does not change before the frame is used.
		var frame := _route_frame(runtime.station_m)
		var route_heading: float = frame["heading"]
		var start_heading := _body_heading(start)
		# Planning and the motor must read the same committed body heading.
		# Route tangent is subtracted only to present the existing local API.
		runtime.car.heading_rad = wrapf(start_heading - route_heading, -PI, PI)
		var sensed := _sense(item, start)
		if sensed.status != SupportProbe.Status.OK:
			return _refuse("support failed for %s: %s" % [id, sensed.rejection_reason])
		sensed_by_id[id] = sensed
		runtime.car.grounded = sensed.grounded
		item.support.last_support_normal = sensed.support_normal if sensed.support_is_grounding_witness else item.support.last_support_normal
		var command = runtime.command
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.SUPPORT)
		var observation: ClassicPlanner.ClassicObservation = sim._observation(
			participant, runtime, ranked_ids)
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.OBSERVATION)
		var accepted_grounded_follow := false
		if will_plan:
			var plan = runtime.planner.plan(observation, runtime.personality)
			if plan.command == null:
				return _refuse("planner failed for " + str(id))
			# The plan result is discarded after this tick, the planner keeps no
			# reference to its intent and its telemetry shares no records with
			# the intent, so neither needs a copy.
			item.intent = plan.intent
			runtime.last_planner_telemetry = plan.telemetry
			command = plan.command
			# An accepted plan already followed this same intent and observation.
			accepted_grounded_follow = plan.accepted and sensed.grounded
			if _profiler != null:
				_profiler.lap(TickProfiler.Phase.PLANNER)
				_profiler.note_replan()
		if not accepted_grounded_follow:
			# Airborne AI uses the bounded emergency stop. Human overrides still
			# take precedence over the follower's command.
			var follower = runtime.planner.follow(item.intent, observation, not sensed.grounded)
			if not follower.accepted:
				return _refuse("follower failed for %s: %s" % [id, follower.refusal_detail])
			if not participant.is_human:
				command = follower.command
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.FOLLOWER)
		if p_overrides.has(id):
			var commanded: Variant = p_overrides[id]
			if not commanded is Dictionary:
				return _refuse("invalid command override for " + str(id))
			command = Command.create(float(commanded.get("steer", command.steer)),
				float(commanded.get("throttle", command.throttle)), float(commanded.get("brake", command.brake)),
				float(commanded.get("handbrake", command.handbrake)))
		if command == null:
			return _refuse("invalid command for " + str(id))
		runtime.command = command
		runtime.executed_command = command
		var drift: Dictionary = {}
		var motor: ArcadeMotor.MotorProposal = null
		if sim.drift_phase_revision != 0:
			drift = sim._propose_drift(runtime, command)
			if not bool(drift.get("ok", false)):
				return _refuse(str(drift.get("error", "drift phase refused")))
			drift_states[id] = drift
			motor = Motor.propose(runtime.car, command, sim.tuning_by_id[id],
				tick_duration_s, drift["blend"], drift["stability"])
		else:
			motor = Motor.propose(runtime.car, command, sim.tuning_by_id[id], tick_duration_s)
		if motor == null:
			return _refuse("motor refused " + str(id))
		motor_states[id] = motor.state
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.MOTOR)
		var displacement = (frame["right"] * motor.displacement_m.x + frame["forward"] * motor.displacement_m.y)
		if sensed.grounded:
			var normal := sensed.support_normal
			var support_height := -normal.dot(displacement) / normal.y
			var footprint_rise := _planar_footprint_rise(item, start.basis, normal)
			for corner: Dictionary in sensed.probes:
				if bool(corner["valid"]):
					var point: Vector3 = corner["position"]
					footprint_rise = maxf(footprint_rise, point.y - sensed.support_point.y)
			var clearance := GROUND_CLEARANCE_M + minf(footprint_rise, _footprint_rise_limit())
			var clearance_error := sensed.support_distance_m - (0.5 * item.shape.size.y + clearance)
			displacement.y = support_height - clampf(clearance_error, -0.15, 0.15)
		else:
			item.support.air_velocity_world_m_s.y = maxf(-45.0, item.support.air_velocity_world_m_s.y - 18.0 * tick_duration_s)
			displacement.y += item.support.air_velocity_world_m_s.y * tick_duration_s
		if sensed.grounded:
			item.support.air_velocity_world_m_s = Vector3.ZERO
		var input := MotionTick.CarInput.new()
		input.id = str(id)
		input.body = item.body
		input.hull_shape = item.shape
		input.tick_start_transform = start
		input.proposed_transform = Transform3D(MotorBody.basis_from_heading(route_heading + motor.state.heading_rad), start.origin + displacement)
		input.proposed_velocity_m_s = frame["right"] * motor.state.velocity_m_s.x + frame["forward"] * motor.state.velocity_m_s.y
		input.mass_kg = 1200.0
		input.start_heading_rad = start_heading
		input.proposed_heading_rad = route_heading + motor.state.heading_rad
		input.respawn_immune = sim.rules.is_immune(str(id))
		proposals.append(input)
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.PROPOSAL)
	# Static geometry does not change between this tick's submissions; only
	# a retried or recovered car needs a new initial plan.
	motion.set_initial_plan_reuse(true)
	var probe := TrackedProbe.new()
	probe.configure(proposals, motion.world_config)
	# Only the first submission is split into motion phases; resubmissions
	# below are charged to RETRY as a whole.
	if _profiler != null:
		motion.set_tick_profiler(_profiler)
	last_result = motion.tick(proposals, sim.state.race_ticks, probe)
	if _profiler != null:
		motion.set_tick_profiler(null)
		_profiler.lap(TickProfiler.Phase.BODY_COMMIT)
	# Each car may first retry a blocked yaw, then require safe recovery.
	var yaw_retry_attempted := {}
	var invalid_recovery_attempts := 0
	for _attempt in range(MAX_INVALID_WORLD_RECOVERIES_PER_TICK * 2):
		if last_result.ok or not _invalid_world_refusal(last_result):
			break
		var failed_id := ""
		if last_result.status == MotionTick.Status.REFUSED_PROBE:
			for candidate in probe.fault_ids:
				if not recovered.has(candidate):
					failed_id = candidate
					break
		else:
			failed_id = _failed_car_id(last_result.reason)
		if failed_id.is_empty() or recovered.has(failed_id):
			break
		# Translation was swept with the start basis, but a requested yaw can
		# put a corner into the wall at its endpoint. Retry that car once with
		# its start heading; the full tick still has to pass every world and
		# car-contact check. A blocked retry takes the existing recovery path.
		if last_result.status == MotionTick.Status.REFUSED_STATIC_PLAN \
				and last_result.reason == failed_id + ": " + WorldPhysics.ENDPOINT_HULL_OVERLAP_REASON \
				and not yaw_retry_attempted.has(failed_id):
			yaw_retry_attempted[failed_id] = true
			var retry_heading := false
			for input in proposals:
				if input.id != failed_id or input.proposed_transform.basis == input.tick_start_transform.basis:
					continue
				var retry_runtime = sim.cars[failed_id]
				var original_command = retry_runtime.executed_command
				var neutral = Command.create(0.0, original_command.throttle, original_command.brake,
					original_command.handbrake, original_command.reset_requested, original_command.reset_held)
				var retry_motor: ArcadeMotor.MotorProposal = null
				if sim.drift_phase_revision != 0:
					var drift: Dictionary = drift_states[failed_id]
					retry_motor = Motor.propose(retry_runtime.car, neutral, sim.tuning_by_id[failed_id],
						tick_duration_s, drift["blend"], drift["stability"])
				else:
					retry_motor = Motor.propose(retry_runtime.car, neutral,
						sim.tuning_by_id[failed_id], tick_duration_s)
				if retry_motor == null:
					break
				var retry_frame := _frame_at_station(retry_runtime.station_m)
				var retry_displacement: Vector3 = retry_frame["right"] * retry_motor.displacement_m.x \
					+ retry_frame["forward"] * retry_motor.displacement_m.y
				var sensed = sensed_by_id[failed_id]
				if sensed.grounded:
					var normal: Vector3 = sensed.support_normal
					var support_height := -normal.dot(retry_displacement) / normal.y
					var item := body_for(failed_id)
					var footprint_rise := _planar_footprint_rise(item, input.tick_start_transform.basis, normal)
					for corner: Dictionary in sensed.probes:
						if bool(corner["valid"]):
							var point: Vector3 = corner["position"]
							footprint_rise = maxf(footprint_rise, point.y - sensed.support_point.y)
					var clearance := GROUND_CLEARANCE_M + minf(footprint_rise, _footprint_rise_limit())
					var clearance_error: float = sensed.support_distance_m - (0.5 * item.shape.size.y + clearance)
					retry_displacement.y = support_height - clampf(clearance_error, -0.15, 0.15)
				else:
					# Gravity was already integrated for this tick; do not integrate it twice.
					retry_displacement.y = input.proposed_transform.origin.y - input.tick_start_transform.origin.y
				input.proposed_transform = Transform3D(input.tick_start_transform.basis,
					input.tick_start_transform.origin + retry_displacement)
				input.proposed_heading_rad = input.start_heading_rad
				input.proposed_velocity_m_s = retry_frame["right"] * retry_motor.state.velocity_m_s.x \
					+ retry_frame["forward"] * retry_motor.state.velocity_m_s.y
				motor_states[failed_id] = retry_motor.state
				if _yaw_retry_observer.is_valid():
					var drift_data: Dictionary = drift_states.get(failed_id, {})
					_yaw_retry_observer.call({
						"id": failed_id, "start_transform": input.tick_start_transform,
						"proposed_transform": input.proposed_transform,
						"velocity_world": input.proposed_velocity_m_s,
						"state": retry_runtime.car.copy(), "command": original_command.copy(),
						"blend": float(drift_data.get("blend", 0.0)),
						"stability": float(drift_data.get("stability", 1.0)),
						"duration_s": tick_duration_s, "frame": retry_frame.duplicate(true),
					})
				retry_heading = true
				break
			if retry_heading:
				if _profiler != null:
					_profiler.note_resubmission(last_result.status, true)
				probe = TrackedProbe.new()
				probe.configure(proposals, motion.world_config)
				last_result = motion.tick(proposals, sim.state.race_ticks, probe)
				continue
		if invalid_recovery_attempts >= MAX_INVALID_WORLD_RECOVERIES_PER_TICK:
			break
		invalid_recovery_attempts += 1
		var error := _prepare_invalid_world_recovery(failed_id)
		if not error.is_empty():
			return _refuse("Jolt invalid-world recovery refused: " + error)
		if _profiler != null:
			_profiler.note_resubmission(last_result.status, false)
		recovered[failed_id] = true
		last_invalid_world_recoveries.append(failed_id)
		invalid_world_recoveries += 1
		for input in proposals:
			if input.id != failed_id:
				continue
			var item := body_for(failed_id)
			var safe_heading := _body_heading(item.body.global_transform)
			input.tick_start_transform = item.body.global_transform
			input.proposed_transform = input.tick_start_transform
			input.proposed_velocity_m_s = Vector3.ZERO
			input.start_heading_rad = safe_heading
			input.proposed_heading_rad = safe_heading
			input.respawn_immune = true
		probe = TrackedProbe.new()
		probe.configure(proposals, motion.world_config)
		last_result = motion.tick(proposals, sim.state.race_ticks, probe)
	if _profiler != null:
		_profiler.lap(TickProfiler.Phase.RETRY)
	if not last_result.ok:
		return _refuse("Jolt tick refused: " + last_result.reason)
	# Motion is provisional until rules and race-state advancement succeed.
	# Rules can mutate respawn and per-car history before that boundary.
	sim.rules.checkpoint_tick(_rules_checkpoint)
	_rules_checkpoint_active = true
	for id in _recovery_journal:
		sim.cars[id].planner.reset()
		sim.rules.note_respawn(str(id))
	var tick_inputs: Dictionary = {}
	var style_move: Dictionary = {}
	for input in proposals:
		var id := input.id
		var participant = sim.state.participant(id)
		var runtime = sim.cars[id]
		var item := body_for(id)
		var result := last_result.car_for(id)
		item.last_result = result
		if not recovered.has(id):
			item.last_safe_transform = result.final_transform
		var segments := _accepted_segments(result)
		var swept := route.sweep(item.projection_station_s, segments, participant.lap_index, participant.next_gate_index)
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.ROUTE_SWEEP)
		item.projection_valid = not recovered.has(id) and swept.get_ok() and swept.projection != null
		if id == sim._style_driver_id:
			# Score the lap that owned this travel, even when its last gate
			# advances the lap at the commit point.
			style_move = {"lap": participant.lap_index, "drift": drift_states.get(id, {}),
				"advance": swept.credited_station_delta_m if item.projection_valid else 0.0}
		var next_distance: float = runtime.distance_m
		var next_station: float = runtime.station_m
		var next_lateral: float = runtime.lateral_m
		var frame: Dictionary
		if recovered.has(id):
			# Safe-anchor recovery is positional only. Even route projection of
			# the anchor cannot manufacture a crossing or forward gain.
			crossings_by_id[id] = []
			result = null
		elif swept.get_ok() and swept.projection != null:
			item.projection_station_s = swept.projection.station_s
			next_distance += swept.credited_station_delta_m
			next_station = sim._station_for(sim.progress, item.projection_station_s)
			next_lateral = swept.projection.lateral_m
			frame = _route_frame(next_station)
			crossings_by_id[id] = swept.crossings
		else:
			# Keep off-corridor cars available to RaceRules recovery. Their last
			# valid station is retained and no crossing or forward gain is made.
			frame = _route_frame(next_station)
			crossings_by_id[id] = []
			var pose_now = sim._route_pose_at(runtime.station_m)
			var centre := Vector3(pose_now["position"].x, result.final_transform.origin.y, -pose_now["position"].y)
			next_lateral = (result.final_transform.origin - centre).dot(frame["right"])
		runtime.station_m = next_station
		runtime.lateral_m = next_lateral
		runtime.distance_m = next_distance
		runtime.car.position_m = Vector2(next_lateral, next_station)
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.COMMIT_STATE)
		# Support sensing reads only the committed body and its support cache,
		# none of the runtime car fields published below.
		var grounded := _grounded(item)
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.SUPPORT)
		if result != null:
			runtime.car = motor_states[id]
			if sim.drift_phase_revision != 0:
				sim._commit_drift(runtime, drift_states[id])
				runtime.drift_contact = result.commit_result.has_wall_contact
			runtime.car.position_m = Vector2(next_lateral, next_station)
			var body_forward := -result.final_transform.basis.z
			runtime.car.heading_rad = wrapf(atan2(body_forward.x, -body_forward.z) - float(frame["heading"]), -PI, PI)
			runtime.car.velocity_m_s = Vector2(result.final_velocity_m_s.dot(frame["right"]), result.final_velocity_m_s.dot(frame["forward"]))
			runtime.car.grounded = grounded
			runtime.last_rules["physics"] = _physics_telemetry(result, last_result)
		else:
			runtime.car.heading_rad = 0.0
			runtime.car.velocity_m_s = Vector2.ZERO
			runtime.car.grounded = grounded
			runtime.last_rules["physics"] = {"safe_anchor_recovery": true}
			if sim.drift_phase_revision != 0:
				sim._reset_drift(runtime)
		runtime.car.valid_progress_m = next_distance
		rules_input[id] = _world_record(participant, runtime, result)
		if _profiler != null:
			_profiler.lap(TickProfiler.Phase.COMMIT_STATE)
	var rule_result = sim.rules.advance_tick(sim.state, rules_input)
	if _profiler != null:
		_profiler.lap(TickProfiler.Phase.RULES)
	if not bool(rule_result.get("ok", false)):
		return rule_result
	var stuck_after_motion: Array[String] = []
	for id in rules_input:
		if rule_result["decisions"][id].stuck and not recovered.has(id):
			stuck_after_motion.append(str(id))
	if not stuck_after_motion.is_empty():
		return {"ok": false, STUCK_AFTER_MOTION_KEY: stuck_after_motion}
	# RaceRules also returns each decision's dictionary. The result is
	# discarded after this loop, so the dictionary is used without rebuilding.
	var decision_dicts: Dictionary = rule_result.get("decision_dicts", {})
	var manual_resets := 0
	for id in rules_input:
		var participant = sim.state.participant(id)
		var runtime = sim.cars[id]
		var decision = rule_result["decisions"][id]
		runtime.last_rules = decision_dicts[id] if decision_dicts.has(id) else decision.to_dictionary()
		# A manual reset is the same rule recovery (RaceSimulation header).
		var manual: bool = sim.has_manual_reset_request(str(id))
		if decision.shortcut_penalty == RaceRules.PENALTY_RESET or decision.stuck or manual or p_stuck_resets.has(id):
			recovered[id] = true
			manual_resets += int(manual)
			sim._recover(participant, runtime, decision)
			var error := place_on_route(str(id), runtime.station_m, runtime.lateral_m)
			if not error.is_empty():
				return _refuse(error)
			body_for(str(id)).recovery_hold_ticks = 12
			tick_inputs[id] = {"progress_m": sim._lap_progress(runtime.distance_m, participant.lap_index), "gate_indices": []}
		else:
			var indices: Array = []
			for crossing in crossings_by_id[id]:
				indices.append(crossing.gate_index)
			tick_inputs[id] = {"progress_m": sim._lap_progress(runtime.distance_m, participant.lap_index), "gate_indices": indices}
	if _profiler != null:
		_profiler.lap(TickProfiler.Phase.RULE_DECISIONS)
	# RaceState validates running-tick inputs before it mutates participants.
	# A successful advancement is the logical commit point for this backend.
	var advanced = sim.state.advance_tick(tick_inputs)
	if _profiler != null:
		_profiler.lap(TickProfiler.Phase.STATE_ADVANCE)
	if not bool(advanced.get("ok", false)):
		return advanced
	_forward_start_seam_committed_tick = sim.state.race_ticks - 1
	# Only actual accepted events cross the publication boundary. Geometric
	# crossings and requested gate indices alone are not witnesses.
	if not advanced["events"].is_empty():
		_last_forward_witnesses = _committed_forward_witnesses(
			advanced["events"], crossings_by_id, last_result, sim.state.tick_rate_hz)
	if sim.drift_phase_revision != 0:
		# These contacts belong to the committed motion, so they affect the
		# next drift proposal. A racer recovered this tick starts fresh.
		for witness in last_result.pair_witnesses:
			var contact := witness.contact
			if not recovered.has(contact.id_a):
				sim.cars[contact.id_a].drift_contact = true
			if not recovered.has(contact.id_b):
				sim.cars[contact.id_b].drift_contact = true
	sim._finish_manual_resets(manual_resets)
	if not style_move.is_empty():
		sim._commit_style(sim.cars[sim._style_driver_id], style_move)
	sim._commit_gears()
	_recovery_journal.clear()
	_held_tick_journal.clear()
	_tick_car_journal.clear()
	_tick_provisional = false
	_rules_checkpoint_active = false
	_commit_record(advanced["events"])
	if impact_feed != null:
		last_impact_report = impact_feed.accept(last_result, false)
	return {"ok": true}

# Passive read of the latest committed tick. The copy happens only on access.
func forward_witnesses() -> Array[Dictionary]:
	return _last_forward_witnesses.duplicate(true)

# Optional mode-only witness for the initial station-zero seam. This never
# changes RaceState or normal gate publication, and never adds a sweep to step().
func forward_start_seam_witness(id: String, previous_station_m: float, tick_index: int) -> Dictionary:
	if not is_finite(previous_station_m) or previous_station_m >= 0.0 or tick_index < 0 \
			or tick_index != _forward_start_seam_committed_tick:
		return {}
	var sim = owner_simulation()
	if sim == null or sim.state == null or sim.state.phase != RaceState.Phase.RUNNING \
			or sim.state.race_ticks != tick_index + 1 or route == null or last_result == null:
		return {}
	var participant: RaceState.RaceParticipant = sim.state.participant(id)
	var runtime: Variant = sim.cars.get(id)
	var item := body_for(id)
	if participant == null or runtime == null or item == null \
			or participant.status != RaceState.ParticipantStatus.ACTIVE \
			or not participant.is_human or participant.lap_index != 0 or participant.next_gate_index != 1 \
			or not item.projection_valid or not is_finite(runtime.distance_m) or runtime.distance_m < 0.0:
		return {}
	var result := last_result.car_for(id)
	if result == null or item.body.global_transform.origin.distance_to(result.final_transform.origin) > RaceWorldPhysics.MIN_SEGMENT_LENGTH_M:
		return {}
	var swept := route.sweep(previous_station_m, _accepted_segments(result), participant.lap_index, 0)
	if not swept.get_ok() or swept.crossings.size() != 1:
		return {}
	var crossing: RouteMotion.GateCrossing = swept.crossings[0]
	if crossing.gate_index != 0:
		return {}
	var tick_start_us := roundi(float(tick_index) * 1_000_000.0 / sim.state.tick_rate_hz)
	var tick_end_us := roundi(float(tick_index + 1) * 1_000_000.0 / sim.state.tick_rate_hz)
	return {
		"participant_id": id, "tick_index": tick_index, "gate_index": crossing.gate_index,
		"segment_index": crossing.segment_index,
		"within_segment_fraction": crossing.within_segment_fraction,
		"crossing_time_us": _crossing_time_us(result, crossing, tick_start_us, tick_end_us,
			not last_result.pair_witnesses.is_empty()),
		"lateral_m": crossing.lateral_m,
	}

static func _accepted_segments(result: MotionTick.CarResult) -> Array[RouteMotion.AcceptedSegment]:
	var segments: Array[RouteMotion.AcceptedSegment] = []
	for segment in result.ordered_segments:
		segments.append(RouteMotion.AcceptedSegment.make(segment.from_transform.origin,
			segment.to_transform.origin, RouteMotion.MotionKind.TRAVEL if segment.phase == MotionTick.PHASE_TRAVEL else RouteMotion.MotionKind.CORRECTION))
	return segments

# Time a geometric crossing from the accepted committed path. This runs only
# after sweep() found a crossing, never eagerly for ordinary travel. Complete
# collinear cast substeps share the tick by cumulative traveled distance. Any
# partial, bent, contact, positional-correction or commit-discrepancy evidence
# withholds timing (-1). A zero-length yaw-only correction Plan is harmless.
static func _committed_forward_witnesses(
	events: Array, crossings_by_id: Dictionary, tick_result: MotionTick.Result,
	tick_rate_hz: float
) -> Array[Dictionary]:
	var published: Array[Dictionary] = []
	for event in events:
		if event.get("type") != "gate_accepted":
			continue
		var id := str(event.get("participant_id", ""))
		var crossing: RouteMotion.GateCrossing = null
		for candidate in crossings_by_id.get(id, []):
			if candidate.gate_index == int(event.get("gate_index", -1)):
				crossing = candidate
				break
		if crossing == null:
			continue
		var tick: int = event["tick"]
		var tick_start_us := roundi(float(tick) * 1_000_000.0 / tick_rate_hz)
		var tick_end_us := roundi(float(tick + 1) * 1_000_000.0 / tick_rate_hz)
		var time_us := _crossing_time_us(tick_result.car_for(id), crossing,
			tick_start_us, tick_end_us, not tick_result.pair_witnesses.is_empty())
		published.append({
			"participant_id": id, "tick_index": tick,
			"gate_index": crossing.gate_index, "segment_index": crossing.segment_index,
			"within_segment_fraction": crossing.within_segment_fraction,
			"crossing_time_us": time_us,
			"lateral_m": crossing.lateral_m,
		})
	return published

static func _crossing_time_us(
	result: MotionTick.CarResult, crossing: RouteMotion.GateCrossing,
	tick_start_us: int, tick_end_us: int, has_car_contact: bool
) -> int:
	if result == null or tick_start_us < 0 or tick_end_us <= tick_start_us \
			or has_car_contact or not result.contact_enabled \
			or result.travel_plans.size() != 1 or result.resolver_outcome.world_clamped \
			or not result.wall_witnesses.is_empty() or result.commit_result == null \
			or result.commit_result.prediction_commit_discrepancy_m > RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M \
			or result.commit_result.prediction_commit_difference_m.length() > RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M \
			or crossing.segment_index < 0 or crossing.segment_index >= result.ordered_segments.size():
		return -1
	# One complete, contact-free travel plan uses a straight translation.
	# Sum segment lengths in world space. Inferring turns by comparing the
	# directions of rounded world-space endpoints rejects short substeps.
	var distance := 0.0
	var crossing_distance := -1.0
	for index in result.ordered_segments.size():
		var segment := result.ordered_segments[index]
		var length := segment.to_transform.origin.distance_to(segment.from_transform.origin)
		if segment.phase != MotionTick.PHASE_TRAVEL:
			# A yaw-only postphase changes orientation without moving.
			if length > RaceWorldPhysics.MIN_SEGMENT_LENGTH_M:
				return -1
			continue
		if segment.fraction < 1.0 or segment.contact:
			return -1
		if index == crossing.segment_index and length > RaceWorldPhysics.MIN_SEGMENT_LENGTH_M:
			crossing_distance = distance + length * crossing.within_segment_fraction
		distance += length
	if crossing_distance < 0.0 or distance <= RaceWorldPhysics.MIN_SEGMENT_LENGTH_M:
		return -1
	var fraction := clampf(crossing_distance / distance, 0.0, 1.0)
	return tick_start_us + roundi(float(tick_end_us - tick_start_us) * fraction)


func reset_impact_feed() -> void:
	if impact_feed != null:
		impact_feed.reset()
	last_impact_report = null

func result_for(id: String) -> MotionTick.CarResult:
	return last_result.car_for(id) if last_result != null else null

func _step_countdown() -> Dictionary:
	_last_forward_witnesses.clear()
	_forward_start_seam_committed_tick = -1
	reset_impact_feed()
	var inputs: Dictionary = {}
	for id in owner_simulation().cars:
		inputs[id] = {"progress_m": owner_simulation().state.participant(id).progress_m, "gate_indices": []}
	var advanced = owner_simulation().state.advance_tick(inputs)
	if not bool(advanced.get("ok", false)):
		return advanced
	_commit_record(advanced["events"])
	return {"ok": true}

func _commit_record(p_events: Array) -> void:
	owner_simulation()._append_telemetry({
		"tick": owner_simulation().state.race_ticks,
		"phase_before": "running" if owner_simulation().state.phase == RaceState.Phase.RUNNING else "countdown",
		"backend": BACKEND_ID,
		"cars": owner_simulation()._tick_car_telemetry(),
		"physics": {"status": last_result.status if last_result != null else -1,
			"pairs": last_result.pair_witnesses.size() if last_result != null else 0,
			"walls": last_result.wall_witnesses.size() if last_result != null else 0,
			"probe_faults": last_result.probe_faults if last_result != null else 0,
			"invalid_world_recoveries": last_invalid_world_recoveries.duplicate()},
		"events": p_events.duplicate(true), "proximity_pairs": owner_simulation()._proximity_pairs(),
	})

func _sense(item: CarBody, frame: Transform3D) -> SupportProbe.Result:
	# Match the support envelope to the expected hull clearance on open road.
	# Flat roads retain the original 0.95 m threshold; the extra distance on
	# banked grades compensates only for the upright hull's raised footprint.
	if not owner_simulation().progress.closed:
		var progress: CourseProgress.Progress = owner_simulation().progress
		var station := maxf(0.0, item.projection_station_s)
		var lo := 0
		var hi := progress.progress_sample_count - 1
		while lo < hi:
			var mid := (lo + hi + 1) / 2
			if progress.progress_sample(mid).station_s <= station:
				lo = mid
			else:
				hi = mid - 1
		var road_normal: Vector3 = progress.progress_sample(lo).up
		var rise := _planar_footprint_rise(item, frame.basis, road_normal)
		item.support.support_config.max_support_distance_m = minf(item.support.support_config.ray_length_m,
			maxf(0.95, 0.5 * item.shape.size.y + GROUND_CLEARANCE_M + rise + SUPPORT_CLEARANCE_MARGIN_M))
	# A route change can alter the open-course support envelope even when the
	# body pose is unchanged, so the threshold is part of the cache key.
	var support_distance := item.support.support_config.max_support_distance_m
	if item.cached_support != null and frame == item.support_transform and item.cached_support_distance_m == support_distance:
		return item.cached_support
	item.body.collision_mask = STATIC_MASK
	var result := SupportProbe.probe(item.body, item.shape, item.support.support_config, frame)
	item.body.collision_mask = 0
	if result.status == SupportProbe.Status.OK:
		item.cached_support = result
		item.support_transform = frame
		item.cached_support_distance_m = support_distance
	return result

func _grounded(item: CarBody) -> bool:
	return _sense(item, item.body.global_transform).grounded

func _footprint_rise_limit() -> float:
	return MAX_FOOTPRINT_RISE_M if owner_simulation().progress.closed else MAX_OPEN_FOOTPRINT_RISE_M

func _planar_footprint_rise(item: CarBody, basis: Basis, normal: Vector3) -> float:
	if normal.y <= 0.0:
		return 0.0
	var across := absf(normal.dot(basis.x)) * item.shape.size.x * 0.5
	var along := absf(normal.dot(basis.z)) * item.shape.size.z * 0.5
	return minf((across + along) / normal.y, _footprint_rise_limit())

func _world_record(participant: RaceState.RaceParticipant, runtime, result: MotionTick.CarResult) -> Dictionary:
	var item := body_for(participant.participant_id)
	# Rules use accepted travel, not motor velocity that can remain high when a
	# wall prevents motion. Correction displacement is not driven travel.
	var velocity := Vector3.ZERO
	if result != null:
		velocity = result.accepted_travel_m * owner_simulation().state.tick_rate_hz
	return {"participant_id": participant.participant_id,
		"position_m": Vector2(item.body.global_position.x, -item.body.global_position.z),
		"velocity_m_s": Vector2(velocity.x, -velocity.z),
		"heading_rad": _body_heading(item.body.global_transform),
		"grounded": runtime.car.grounded, "progress_m": participant.progress_m,
		"lap_index": participant.lap_index, "next_gate_index": participant.next_gate_index,
		"lateral_offset_m": runtime.lateral_m}

func _physics_telemetry(result: MotionTick.CarResult, tick_result: MotionTick.Result) -> Dictionary:
	return {"accepted_travel_m": result.accepted_travel_m.length(), "accepted_correction_m": result.accepted_correction_m.length(),
		"segments": result.ordered_segments.size(), "wall_witnesses": result.wall_witnesses.size(),
		"pairs": tick_result.pair_witnesses.size(), "probe_calls": tick_result.probe_calls,
		"probe_faults": tick_result.probe_faults, "discrepancy_m": tick_result.prediction_commit_discrepancy_m}

func _body_heading(frame: Transform3D) -> float:
	return atan2(-frame.basis.z.x, frame.basis.z.z)

func _invalid_world_refusal(result: MotionTick.Result) -> bool:
	return result.status in [MotionTick.Status.REFUSED_STATIC_PLAN, MotionTick.Status.REFUSED_FINAL_PLAN,
		MotionTick.Status.REFUSED_PROBE, MotionTick.Status.REFUSED_OVERLAPPING_COMMIT_START]

func _failed_car_id(reason: String) -> String:
	var prefix := reason.split(":", false, 1)[0].strip_edges()
	return prefix if bodies.has(prefix) else ""

# Save the car, body and planner state touched before the race clock commits.
# The per-car record and planner checkpoint are reused across committed ticks.
func _capture_tick_car(id: String, item: CarBody, runtime, will_plan: bool) -> void:
	var saved := item.preparation
	saved.id = id
	saved.car = runtime.car
	saved.car_values.assign_from(runtime.car)
	saved.body_transform = item.body.global_transform
	saved.anchor = item.last_safe_transform
	saved.projection_station = item.projection_station_s
	saved.projection_valid = item.projection_valid
	saved.last_result = item.last_result
	saved.station = runtime.station_m
	saved.distance = runtime.distance_m
	saved.lateral = runtime.lateral_m
	saved.recovery_count = runtime.recovery_count
	saved.hold_ticks = item.recovery_hold_ticks
	saved.last_rules = runtime.last_rules
	saved.had_physics = runtime.last_rules.has("physics")
	saved.previous_physics = runtime.last_rules.get("physics")
	saved.drift_state = runtime.drift_phase_state
	saved.drift_phase = runtime.drift_phase
	saved.drift_event = runtime.drift_event
	saved.drift_blend = runtime.drift_blend
	saved.previous_forward_speed = runtime.previous_forward_speed_m_s
	saved.drift_contact = runtime.drift_contact
	saved.command = runtime.command
	saved.executed_command = runtime.executed_command
	saved.planner_telemetry = runtime.last_planner_telemetry
	saved.intent = item.intent
	runtime.planner.checkpoint_precommit(saved.planner, will_plan)
	saved.support_normal = item.support.last_support_normal
	saved.air_velocity = item.support.air_velocity_world_m_s
	saved.support_distance = item.support.support_config.max_support_distance_m
	saved.cached_support = item.cached_support
	saved.support_transform = item.support_transform
	saved.cached_support_distance = item.cached_support_distance_m
	saved.collision_mask = item.body.collision_mask
	_tick_car_journal.append(item)


func _restore_tick_cars() -> void:
	for item in _tick_car_journal:
		var saved := item.preparation
		var runtime = owner_simulation().cars[saved.id]
		runtime.car = saved.car
		runtime.car.assign_from(saved.car_values)
		item.body.global_transform = saved.body_transform
		item.last_safe_transform = saved.anchor
		item.projection_station_s = saved.projection_station
		item.projection_valid = saved.projection_valid
		item.last_result = saved.last_result
		runtime.station_m = saved.station
		runtime.distance_m = saved.distance
		runtime.lateral_m = saved.lateral
		runtime.recovery_count = saved.recovery_count
		item.recovery_hold_ticks = saved.hold_ticks
		runtime.last_rules = saved.last_rules
		if saved.had_physics:
			runtime.last_rules["physics"] = saved.previous_physics
		else:
			runtime.last_rules.erase("physics")
		runtime.drift_phase_state = saved.drift_state
		runtime.drift_phase = saved.drift_phase
		runtime.drift_event = saved.drift_event
		runtime.drift_blend = saved.drift_blend
		runtime.previous_forward_speed_m_s = saved.previous_forward_speed
		runtime.drift_contact = saved.drift_contact
		runtime.command = saved.command
		runtime.executed_command = saved.executed_command
		runtime.last_planner_telemetry = saved.planner_telemetry
		item.intent = saved.intent
		runtime.planner.restore_precommit(saved.planner)
		item.support.last_support_normal = saved.support_normal
		item.support.air_velocity_world_m_s = saved.air_velocity
		item.support.support_config.max_support_distance_m = saved.support_distance
		item.cached_support = saved.cached_support
		item.support_transform = saved.support_transform
		item.cached_support_distance_m = saved.cached_support_distance
		item.body.collision_mask = saved.collision_mask


# Isolate the car state and remember only fields recovery preparation can
# change. Planner reset and rules immunity are deferred until motion commits.
func _prepare_invalid_world_recovery(id: String) -> String:
	var item := body_for(id)
	if item == null or not is_instance_valid(item.body) or not owner_simulation().cars.has(id):
		return "cannot snapshot missing racer " + id
	var runtime = owner_simulation().cars[id]
	if not _recovery_journal.has(id):
		_recovery_journal[id] = {
			"body": item.body.global_transform, "anchor": item.last_safe_transform,
			"projection_station": item.projection_station_s, "projection_valid": item.projection_valid,
			"station": runtime.station_m, "distance": runtime.distance_m, "lateral": runtime.lateral_m,
			"car": runtime.car, "command": runtime.command, "executed_command": runtime.executed_command,
			"recovery_count": runtime.recovery_count, "planner_telemetry": runtime.last_planner_telemetry,
			"intent": item.intent, "hold": item.recovery_hold_ticks,
			"air_velocity": item.support.air_velocity_world_m_s,
		}
		runtime.car = runtime.car.copy()
	return _recover_invalid_world(id)


func _restore_prepared_recoveries() -> void:
	for id in _recovery_journal:
		var saved: Dictionary = _recovery_journal[id]
		var item := body_for(str(id))
		var runtime = owner_simulation().cars[id]
		item.body.global_transform = saved["body"]
		item.last_safe_transform = saved["anchor"]
		item.projection_station_s = saved["projection_station"]
		item.projection_valid = saved["projection_valid"]
		runtime.station_m = saved["station"]
		runtime.distance_m = saved["distance"]
		runtime.lateral_m = saved["lateral"]
		runtime.car = saved["car"]
		runtime.command = saved["command"]
		runtime.executed_command = saved["executed_command"]
		runtime.recovery_count = saved["recovery_count"]
		runtime.last_planner_telemetry = saved["planner_telemetry"]
		item.intent = saved["intent"]
		item.recovery_hold_ticks = saved["hold"]
		item.support.air_velocity_world_m_s = saved["air_velocity"]


func _recover_invalid_world(id: String) -> String:
	var runtime = owner_simulation().cars[id]
	var item := body_for(id)
	# Reanchor at credited progress, not a correction-displaced physical pose.
	var recovery_station: float = owner_simulation()._station_for(owner_simulation().progress, runtime.distance_m)
	var error := place_on_route(id, recovery_station, 0.0)
	if not error.is_empty():
		return error
	# place_on_route reconciled the actual accepted anchor and progress.
	runtime.car.heading_rad = 0.0
	runtime.car.velocity_m_s = Vector2.ZERO
	runtime.command = Command.create(0.0, 0.0, 1.0, 0.0)
	runtime.executed_command = runtime.command
	runtime.recovery_count += 1
	runtime.last_planner_telemetry = {}
	item.intent = {}
	item.recovery_hold_ticks = 12
	item.support.air_velocity_world_m_s = Vector3.ZERO
	return ""

func _route_heading(station: float) -> float:
	var pose = owner_simulation()._route_pose_at(station)
	return atan2(pose["forward"].x, pose["forward"].y)

func _route_transform(station: float, lateral: float, heading: float) -> Transform3D:
	var progress: CourseProgress.Progress = owner_simulation().progress
	if not progress.closed:
		# The off-table grid extends the first transported frame. Use the same
		# full road-plane right axis on the table to avoid a banked seam jump.
		var first := progress.progress_sample(0)
		if station < 0.0:
			var position := first.position + first.forward * station + first.right * lateral
			return Transform3D(MotorBody.basis_from_heading(heading), position)
		var lookup := clampf(station, 0.0, progress.lap_length_m)
		var lo := 0
		var hi := progress.progress_sample_count - 1
		while lo < hi:
			var mid := (lo + hi + 1) / 2
			if progress.progress_sample(mid).station_s <= lookup:
				lo = mid
			else:
				hi = mid - 1
		var a := progress.progress_sample(lo)
		var b := progress.progress_sample(mini(lo + 1, progress.progress_sample_count - 1))
		var span := b.station_s - a.station_s
		var weight := clampf((lookup - a.station_s) / span, 0.0, 1.0) if span > 0.0 else 0.0
		var centre := a.position.lerp(b.position, weight)
		var road_right := a.right.lerp(b.right, weight).normalized()
		return Transform3D(MotorBody.basis_from_heading(heading), centre + road_right * lateral)
	var pose = owner_simulation()._route_pose_at(station)
	var right := Vector3(pose["forward"].y, 0.0, pose["forward"].x)
	# Progress positions are absolute world-space samples. RouteProjection
	# height_m is relative to the support plane and cannot place an elevated
	# road from a ground-level ray. Bank only affects side offset height here;
	# the hull basis remains horizontal, as before.
	var height := float(pose["height_m"]) + float(pose["banked_right_y"]) * lateral
	var position := Vector3(pose["position"].x, height, -pose["position"].y) + right * lateral
	return Transform3D(MotorBody.basis_from_heading(heading), position)

func _frame_at_station(station: float) -> Dictionary:
	var pose = owner_simulation()._route_pose_at(station)
	var forward := Vector3(pose["forward"].x, 0.0, -pose["forward"].y)
	return {"right": Vector3(-forward.z, 0.0, forward.x), "forward": forward}

# _frame_at_station() plus _route_heading() from a single route pose lookup.
func _route_frame(station: float) -> Dictionary:
	var pose = owner_simulation()._route_pose_at(station)
	var forward := Vector3(pose["forward"].x, 0.0, -pose["forward"].y)
	return {"right": Vector3(-forward.z, 0.0, forward.x), "forward": forward,
		"heading": atan2(pose["forward"].x, pose["forward"].y)}

func _refuse(error: String) -> Dictionary:
	_last_forward_witnesses.clear()
	_forward_start_seam_committed_tick = -1
	return {"ok": false, "code": 5, "error": error}
