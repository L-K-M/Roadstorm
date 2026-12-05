extends SceneTree

const Backend := preload("res://src/race/race_jolt_backend.gd")
const Motion := preload("res://src/race/race_motion_tick.gd")

class FaultBackend extends Backend:
	var recovery_calls: Array[String] = []
	func _recover_invalid_world(id: String) -> String:
		recovery_calls.append(id)
		if recovery_calls.size() == 2:
			var damaged := body_for(id).body.global_transform
			damaged.origin.x += 123.0
			body_for(id).body.global_transform = damaged
			return "injected second recovery failure"
		return super._recover_invalid_world(id)

class RecoverThenRefuseMotion extends Motion:
	var target_id := ""
	var calls := 0
	func tick(_cars: Array[Motion.CarInput], _tick_index: int, _probe_override: CarContactWorldProbe = null) -> Motion.Result:
		calls += 1
		var result := Motion.Result.new()
		if calls == 1:
			result.status = Motion.Status.REFUSED_STATIC_PLAN
			result.reason = target_id + ": injected plan failure"
		else:
			result.status = Motion.Status.REFUSED_INVALID_INPUT
			result.reason = "injected failure after recovery"
		return result


class RefusingMotion extends Motion:
	func tick(_cars: Array[Motion.CarInput], _tick_index: int, _probe_override: CarContactWorldProbe = null) -> Motion.Result:
		var result := Motion.Result.new()
		result.status = Motion.Status.REFUSED_INVALID_INPUT
		result.reason = "injected coordinated motion refusal"
		return result

var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures.append(label)
		printerr("RECOVERY_ROLLBACK_FAIL ", label)

func _run() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "real Jolt world initializes")
		_finish()
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	check(sim.state.phase == sim.RaceState.Phase.RUNNING, "race reaches running")
	var original = sim.jolt_backend
	var faulty := FaultBackend.new(sim)
	faulty.bodies = original.bodies
	faulty.route = original.route
	faulty.motion = original.motion
	faulty.impact_feed = original.impact_feed
	faulty.last_impact_report = original.last_impact_report
	faulty.setup_error = original.setup_error
	sim.jolt_backend = faulty
	var ranking: Array = sim.state.ranking()
	var first: String = ranking[0]
	var second: String = ranking[1]
	for index in range(2):
		var item = faulty.body_for(str(ranking[index]))
		var displaced: Transform3D = item.body.global_transform
		displaced.origin = Vector3(10000.0 + float(index) * 10.0, 5.0, 10000.0)
		item.body.global_transform = displaced
	var item = faulty.body_for(first)
	var second_before: Transform3D = faulty.body_for(second).body.global_transform
	var runtime = sim.cars[first]
	runtime.car.velocity_m_s = Vector2(2.0, -3.0)
	runtime.planner.state.last_decision_tick = 42
	runtime.planner._follow_offset = 1.25
	runtime.last_planner_telemetry = {"preserve": 73}
	item.intent = {"preserve": 91}
	item.support.air_velocity_world_m_s = Vector3(2.0, -4.0, 3.0)
	faulty.invalid_world_recoveries = 17
	faulty.last_invalid_world_recoveries.assign(["previous.tick"])
	sim.rules.note_respawn(first, 2.5)
	var rule_state = sim.rules._car_states[first]
	rule_state.wrong_way_active = true
	rule_state.stuck_time_s = 3.0
	var before_car = runtime.car
	var before_command = runtime.command
	var before_executed = runtime.executed_command
	var before_planner_state = runtime.planner.state
	var before_intent: Dictionary = item.intent.duplicate(true)
	var before_telemetry: Dictionary = runtime.last_planner_telemetry.duplicate(true)
	var before_projection: float = item.projection_station_s
	var before_projection_valid: bool = item.projection_valid
	var before_hold: int = item.recovery_hold_ticks
	var before_transform: Transform3D = item.body.global_transform
	var before_safe: Transform3D = item.last_safe_transform
	var before_station: float = runtime.station_m
	var before_distance: float = runtime.distance_m
	var before_lateral: float = runtime.lateral_m
	var before_recovery_count: int = runtime.recovery_count
	var before_tick: int = sim.state.race_ticks
	var result: Dictionary = faulty.step({})
	check(not bool(result.get("ok", false)), "second recovery failure refuses tick")
	check(faulty.recovery_calls.size() == 2 and faulty.recovery_calls[0] == first and faulty.recovery_calls[1] == second, "both requested recoveries reached")
	check(sim.state.race_ticks == before_tick, "refused tick does not advance clock")
	check(item.body.global_transform == before_transform, "first body restored after later failure")
	check(item.last_safe_transform == before_safe, "first safe anchor restored after later failure")
	check(runtime.station_m == before_station and runtime.distance_m == before_distance and runtime.lateral_m == before_lateral, "first route state restored")
	check(runtime.recovery_count == before_recovery_count, "first recovery count restored")
	check(faulty.body_for(second).body.global_transform == second_before, "failed second body restored")
	check(runtime.car == before_car and runtime.car.velocity_m_s == Vector2(2.0, -3.0), "first car object and velocity restored")
	check(runtime.command == before_command and runtime.executed_command == before_executed, "first commands restored")
	check(runtime.planner.state == before_planner_state and runtime.planner.state.last_decision_tick == 42 and runtime.planner._follow_offset == 1.25, "first planner history and follower restored")
	check(sim.rules._car_states[first] == rule_state and rule_state.wrong_way_active and rule_state.stuck_time_s == 3.0 and rule_state.immunity_s == 2.5, "first rules state and immunity preserved")
	check(item.intent == before_intent and runtime.last_planner_telemetry == before_telemetry, "first intent and planner telemetry restored")
	check(item.projection_station_s == before_projection and item.projection_valid == before_projection_valid and item.recovery_hold_ticks == before_hold, "first projection and hold restored")
	check(item.support.air_velocity_world_m_s == Vector3(2.0, -4.0, 3.0), "first air velocity restored")
	check(faulty.invalid_world_recoveries == 17 and faulty.last_invalid_world_recoveries == ["previous.tick"], "recovery telemetry restored")
	print("RECOVERY_ROLLBACK_DIAGNOSTIC ", JSON.stringify({"result": result, "calls": faulty.recovery_calls, "body_before": str(before_transform.origin), "body_after": str(item.body.global_position), "recovery_before": before_recovery_count, "recovery_after": runtime.recovery_count}))
	faulty.shutdown()
	world.simulation = null
	world.queue_free()
	await process_frame
	await _motion_failure_case()
	await _held_failure_case()
	await _planning_failure_case()
	await _follower_failure_case()
	await _planned_recovery_failure_case()
	_finish()

func _motion_failure_case() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "motion-refusal world initializes")
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var backend = sim.jolt_backend
	var id: String = sim.state.ranking()[0]
	var item = backend.body_for(id)
	var runtime = sim.cars[id]
	var displaced: Transform3D = item.body.global_transform
	displaced.origin = Vector3(12000.0, 5.0, 12000.0)
	item.body.global_transform = displaced
	var before_anchor: Transform3D = item.last_safe_transform
	var before_car = runtime.car
	var before_station: float = runtime.station_m
	var before_distance: float = runtime.distance_m
	var before_count: int = runtime.recovery_count
	var before_tick: int = sim.state.race_ticks
	var original_motion = backend.motion
	backend.motion = RefusingMotion.new(original_motion.world_config, original_motion.resolver_config)
	var outcome: Dictionary = backend.step({})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected coordinated motion refusal"),
		"injected coordinated motion failure refuses the tick")
	check(sim.state.race_ticks == before_tick, "motion refusal leaves the clock unchanged")
	check(item.body.global_transform == displaced and item.last_safe_transform == before_anchor,
		"motion refusal restores prepared body and anchor")
	check(runtime.car == before_car and runtime.station_m == before_station and runtime.distance_m == before_distance
		and runtime.recovery_count == before_count, "motion refusal restores prepared runtime")
	backend.shutdown()
	world.simulation = null
	world.queue_free()

func _held_failure_case() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "held-motion-refusal world initializes")
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var backend = sim.jolt_backend
	var id: String = sim.state.ranking()[0]
	var item = backend.body_for(id)
	item.recovery_hold_ticks = 2
	backend.last_invalid_world_recoveries.assign(["previous.tick"])
	var original_motion = backend.motion
	backend.motion = RefusingMotion.new(original_motion.world_config, original_motion.resolver_config)
	var outcome: Dictionary = backend.step({})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected coordinated motion refusal"),
		"held car with injected motion failure refuses tick")
	check(item.recovery_hold_ticks == 2, "motion refusal does not consume a held tick")
	check(backend.last_invalid_world_recoveries == ["previous.tick"], "held motion refusal preserves previous recovery telemetry")
	backend.shutdown()
	world.simulation = null
	world.queue_free()

func _planning_failure_case() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "planning-refusal world initializes")
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var backend = sim.jolt_backend
	var id: String = sim.state.ranking()[0]
	var item = backend.body_for(id)
	var runtime = sim.cars[id]
	runtime.car.grounded = false
	runtime.car.heading_rad = 0.5
	runtime.recovery_count = 4
	runtime.planner.state.reset_generation = 3
	runtime.planner.state.history_valid = false
	runtime.planner.state.post_reset_defaults_applied = true
	runtime.planner.state.executed_label = "commit_pass"
	runtime.planner.state.commit_started_tick = 17
	runtime.planner.state.last_decision_tick = 42
	runtime.planner.state.executed_drift_preference = "drift"
	runtime.planner.state.interrupted = true
	runtime.planner.state.interruption_reason = "fixture"
	runtime.planner.state.pass_opportunity_decisions = 3
	runtime.planner.state.previous_pass_side = 1
	runtime.last_planner_telemetry = {}
	item.intent = {"preserve": 91}
	item.cached_support = null
	item.cached_support_distance_m = 0.77
	item.support.support_config.max_support_distance_m = 0.85
	item.body.collision_mask = 4
	item.support.air_velocity_world_m_s = Vector3(2.0, -4.0, 3.0)
	var before_intent = item.intent
	var before_telemetry = runtime.last_planner_telemetry
	var before_car = runtime.car
	var before_command = runtime.command
	var before_executed = runtime.executed_command
	var before_planner = runtime.planner.state
	var before_decision: String = before_planner.executed_label
	var before_support_transform: Transform3D = item.support_transform
	var before_normal: Vector3 = item.support.last_support_normal
	var before_tick: int = sim.state.race_ticks
	var original_motion = backend.motion
	backend.motion = RefusingMotion.new(original_motion.world_config, original_motion.resolver_config)
	var outcome: Dictionary = backend.step({})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected coordinated motion refusal"),
		"ordinary planning with injected motion failure refuses tick")
	check(sim.state.race_ticks == before_tick, "planning refusal leaves clock unchanged")
	check(runtime.car == before_car and not runtime.car.grounded and runtime.car.heading_rad == 0.5,
		"planning refusal restores car heading and grounded state")
	check(runtime.planner.state == before_planner and before_planner.last_decision_tick == 42 and before_planner.executed_label == before_decision
		and before_planner.reset_generation == 3 and not before_planner.history_valid and before_planner.post_reset_defaults_applied
		and before_planner.executed_drift_preference == "drift" and before_planner.commit_started_tick == 17
		and before_planner.interrupted and before_planner.interruption_reason == "fixture"
		and before_planner.pass_opportunity_decisions == 3 and before_planner.previous_pass_side == 1,
		"planning refusal restores every planner state field")
	check(is_same(runtime.command, before_command) and is_same(runtime.executed_command, before_executed)
		and is_same(runtime.last_planner_telemetry, before_telemetry), "planning refusal restores commands and planner telemetry")
	check(is_same(item.intent, before_intent), "planning refusal restores intent identity")
	check(item.cached_support == null and item.support_transform == before_support_transform
		and item.cached_support_distance_m == 0.77 and item.support.support_config.max_support_distance_m == 0.85
		and item.body.collision_mask == 4 and item.support.last_support_normal == before_normal
		and item.support.air_velocity_world_m_s == Vector3(2.0, -4.0, 3.0),
		"planning refusal restores support state, cache and collision mask")
	backend.shutdown()
	world.simulation = null
	world.queue_free()

func _follower_failure_case() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "follower-refusal world initializes")
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var backend = sim.jolt_backend
	var first_step: Dictionary = backend.step({})
	check(bool(first_step.get("ok", false)), "follower case starts with a committed plan")
	if not bool(first_step.get("ok", false)):
		backend.shutdown()
		world.simulation = null
		world.queue_free()
		return
	var id: String = sim.state.ranking()[0]
	var item = backend.body_for(id)
	var runtime = sim.cars[id]
	check(not sim._needs_replan(sim.state.race_ticks, runtime), "follower case uses a non-replan tick")
	var before_path = runtime.planner._follow_path
	var before_tuning = runtime.planner._follow_tuning
	var before_offset: float = runtime.planner._follow_offset
	var before_speed: float = runtime.planner._follow_speed
	check(before_path != null and before_tuning != null, "follower cache is populated")
	var edited_intent: Dictionary = item.intent.duplicate(true)
	edited_intent["lateral"]["decoded_offset_m"] = before_offset + 0.125
	item.intent = edited_intent
	var before_planner = runtime.planner.state
	var before_tick: int = sim.state.race_ticks
	var original_motion = backend.motion
	backend.motion = RefusingMotion.new(original_motion.world_config, original_motion.resolver_config)
	var outcome: Dictionary = backend.step({})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected coordinated motion refusal"),
		"follower cache change with motion failure refuses tick")
	check(sim.state.race_ticks == before_tick, "follower refusal leaves clock unchanged")
	check(runtime.planner.state == before_planner and runtime.planner._follow_path == before_path
		and runtime.planner._follow_tuning == before_tuning and runtime.planner._follow_offset == before_offset
		and runtime.planner._follow_speed == before_speed, "follower refusal restores cached path and tuning")
	check(is_same(item.intent, edited_intent), "follower refusal preserves pre-tick intent identity")
	backend.shutdown()
	world.simulation = null
	world.queue_free()

func _planned_recovery_failure_case() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "planned-recovery-refusal world initializes")
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var backend = sim.jolt_backend
	var id: String = sim.state.ranking()[0]
	var item = backend.body_for(id)
	var runtime = sim.cars[id]
	runtime.car.heading_rad = 0.5
	runtime.car.grounded = false
	runtime.planner.state.last_decision_tick = 42
	runtime.last_planner_telemetry = {}
	item.intent = {"before": 13}
	item.cached_support = null
	item.cached_support_distance_m = 0.77
	item.support.support_config.max_support_distance_m = 0.85
	item.body.collision_mask = 4
	var before_intent = item.intent
	var before_telemetry = runtime.last_planner_telemetry
	var before_command = runtime.command
	var before_executed = runtime.executed_command
	var before_car = runtime.car
	var before_body: Transform3D = item.body.global_transform
	var before_anchor: Transform3D = item.last_safe_transform
	var before_planner = runtime.planner.state
	var before_tick: int = sim.state.race_ticks
	var original_motion = backend.motion
	var injected := RecoverThenRefuseMotion.new(original_motion.world_config, original_motion.resolver_config)
	injected.target_id = id
	backend.motion = injected
	var outcome: Dictionary = backend.step({})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected failure after recovery") and injected.calls == 2,
		"planned car recovers then later motion refusal is observed")
	check(sim.state.race_ticks == before_tick and item.body.global_transform == before_body and item.last_safe_transform == before_anchor,
		"planned recovery refusal restores clock, body and anchor")
	check(runtime.car == before_car and runtime.car.heading_rad == 0.5 and not runtime.car.grounded,
		"planned recovery refusal restores pre-planning car state")
	check(runtime.planner.state == before_planner and before_planner.last_decision_tick == 42 and is_same(item.intent, before_intent),
		"planned recovery refusal restores pre-planning planner and intent")
	check(is_same(runtime.command, before_command) and is_same(runtime.executed_command, before_executed)
		and is_same(runtime.last_planner_telemetry, before_telemetry), "planned recovery refusal restores commands and telemetry")
	check(item.cached_support == null and item.cached_support_distance_m == 0.77
		and item.support.support_config.max_support_distance_m == 0.85 and item.body.collision_mask == 4,
		"planned recovery refusal restores support cache, configuration and mask")
	backend.shutdown()
	world.simulation = null
	world.queue_free()

func _finish() -> void:
	print("RECOVERY_ROLLBACK_SUMMARY ", JSON.stringify({"checks": checks, "failed": failures.size(), "failures": failures, "pass": failures.is_empty()}))
	quit(0 if failures.is_empty() else 1)
