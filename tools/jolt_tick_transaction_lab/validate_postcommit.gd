extends SceneTree

const Rules := preload("res://src/race/race_rules.gd")
const Backend := preload("res://src/race/race_jolt_backend.gd")
const State := preload("res://src/race/race_state.gd")

class RefusingRules extends Rules:
	var calls := 0
	var backend
	var target_id := ""
	var saw_committed_motion := false
	func advance_tick(_race: Variant, _cars: Variant, _dt_s: float = -1.0) -> Dictionary:
		calls += 1
		saw_committed_motion = backend.last_result != null and backend.last_result.ok
		var state = _car_states[target_id]
		state.wrong_way_active = false
		state.stuck_time_s = 0.0
		state.immunity_s = 0.0
		_get_or_create_state("injected.extra")
		_last_decisions = {"injected": true}
		return {"ok": false, "code": 999, "error": "injected rules failure"}

class ForceRecoveryRules extends Rules:
	var target_id := ""
	var backend
	var saw_committed_motion := false
	func advance_tick(_race: Variant, cars: Variant, _dt_s: float = -1.0) -> Dictionary:
		saw_committed_motion = backend.last_result != null and backend.last_result.ok
		var decisions := {}
		for id in cars:
			var decision := Rules.Decision.new()
			decision.participant_id = str(id)
			decision.stuck = str(id) == target_id
			decisions[id] = decision
		_get_or_create_state(target_id).stuck_time_s = 9.0
		return {"ok": true, "decisions": decisions}


class MultiRecoveryRules extends Rules:
	var targets: Array[String] = []
	var backend
	var saw_committed_motion := false
	func advance_tick(_race: Variant, cars: Variant, _dt_s: float = -1.0) -> Dictionary:
		saw_committed_motion = backend.last_result != null and backend.last_result.ok
		var decisions := {}
		for id in cars:
			var decision := Rules.Decision.new()
			decision.participant_id = str(id)
			decision.stuck = targets.has(str(id))
			decisions[id] = decision
		for id in targets:
			_get_or_create_state(id).stuck_time_s = 9.0
		return {"ok": true, "decisions": decisions}


class FailingPlacementBackend extends Backend:
	var target_id := ""
	var placement_calls := 0
	var successful_ids: Array[String] = []
	func place_on_route(id: String, _station: float, _lateral: float) -> String:
		if id == target_id:
			placement_calls += 1
			var displaced := body_for(id).body.global_transform
			displaced.origin.x += 123.0
			body_for(id).body.global_transform = displaced
			return "injected post-motion placement failure"
		var result := super.place_on_route(id, _station, _lateral)
		if result.is_empty():
			successful_ids.append(id)
		return result


class RefusingState extends State:
	var calls := 0
	var rules: Rules
	var saw_rules_mutation := false
	func advance_tick(_inputs: Variant = {}) -> Dictionary:
		calls += 1
		saw_rules_mutation = not rules._car_states.is_empty()
		return {"ok": false, "code": 998, "error": "injected race-state failure"}

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures.append(label)
		printerr("POSTCOMMIT_FAIL ", label)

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
	check(sim.state.phase == sim.RaceState.Phase.RUNNING, "race enters running phase")
	var backend = sim.jolt_backend
	var id: String = world.HUMAN_ID
	var item = backend.body_for(id)
	var runtime = sim.cars[id]
	runtime.car.velocity_m_s = Vector2(0.0, 12.0)
	var body_before: Transform3D = item.body.global_transform
	var anchor_before: Transform3D = item.last_safe_transform
	var car_before = runtime.car
	var station_before: float = runtime.station_m
	var distance_before: float = runtime.distance_m
	var lateral_before: float = runtime.lateral_m
	var tick_before: int = sim.state.race_ticks
	var all_before := {}
	for raw_id in sim.state.ranking():
		var other = backend.body_for(str(raw_id))
		var other_runtime = sim.cars[raw_id]
		all_before[raw_id] = {"body": other.body.global_transform, "anchor": other.last_safe_transform,
			"car": other_runtime.car, "position": other_runtime.car.position_m,
			"velocity": other_runtime.car.velocity_m_s, "heading": other_runtime.car.heading_rad,
			"station": other_runtime.station_m, "distance": other_runtime.distance_m}
	var telemetry_before: int = sim.telemetry.size()
	var impact_before = backend.last_impact_report
	var motion_result_before = backend.last_result
	var planner_before = runtime.planner.state
	var planner_tick_before: int = planner_before.last_decision_tick
	var support_before = item.cached_support
	var support_transform_before: Transform3D = item.support_transform
	var intent_before = item.intent
	runtime.last_rules = {"physics": {"marker": 41}, "marker": 17}
	var last_rules_before = runtime.last_rules
	var physics_before = runtime.last_rules["physics"]
	var drift_before = runtime.drift_phase_state
	var drift_phase_before: int = runtime.drift_phase
	var drift_blend_before: float = runtime.drift_blend
	var rules := RefusingRules.new()
	rules.backend = backend
	rules.target_id = id
	rules.note_respawn(id, 2.5)
	var rule_state = rules._car_states[id]
	rule_state.wrong_way_active = true
	rule_state.stuck_time_s = 3.0
	rules._last_decisions = {"previous": 7}
	var decisions_before = rules._last_decisions
	sim.rules = rules
	var outcome: Dictionary = sim._step_tick({id: {"steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected rules failure") and rules.calls == 1, "injected rules failure refuses tick")
	check(rules.saw_committed_motion, "physics committed before rules refusal")
	check(sim.state.race_ticks == tick_before, "refused tick does not advance the race clock")
	check(item.body.global_transform == body_before, "body returns to pre-tick pose")
	check(item.last_safe_transform == anchor_before, "safe anchor returns to pre-tick pose")
	check(runtime.car == car_before and runtime.car.velocity_m_s == Vector2(0.0, 12.0), "car state returns to pre-tick object and velocity")
	check(runtime.station_m == station_before and runtime.distance_m == distance_before and runtime.lateral_m == lateral_before, "route state returns to pre-tick values")
	check(backend.last_result == motion_result_before, "published motion result returns to previous tick")
	check(runtime.planner.state == planner_before and planner_before.last_decision_tick == planner_tick_before and is_same(item.intent, intent_before), "planner and intent return to pre-tick values")
	check(item.cached_support == support_before and item.support_transform == support_transform_before, "support cache returns to pre-tick values")
	check(is_same(runtime.last_rules, last_rules_before) and is_same(runtime.last_rules["physics"], physics_before), "rules telemetry identity and physics field return to pre-tick values")
	check(runtime.drift_phase_state == drift_before and runtime.drift_phase == drift_phase_before and runtime.drift_blend == drift_blend_before, "drift state returns to pre-tick values")
	check(rules._car_states.has(id) and rules._car_states[id] == rule_state and rule_state.wrong_way_active and rule_state.stuck_time_s == 3.0 and rule_state.immunity_s == 2.5,
		"rules history and immunity return to pre-tick values")
	check(not rules._car_states.has("injected.extra") and is_same(rules._last_decisions, decisions_before), "rules membership and prior decisions are restored")
	check(sim.telemetry.size() == telemetry_before and backend.last_impact_report == impact_before,
		"refused tick publishes no telemetry or impact report")
	for raw_id in all_before:
		var saved: Dictionary = all_before[raw_id]
		var other = backend.body_for(str(raw_id))
		var other_runtime = sim.cars[raw_id]
		check(other.body.global_transform == saved["body"] and other.last_safe_transform == saved["anchor"],
			str(raw_id) + " body and anchor return to pre-tick values")
		check(other_runtime.car == saved["car"] and other_runtime.car.position_m == saved["position"]
			and other_runtime.car.velocity_m_s == saved["velocity"] and other_runtime.car.heading_rad == saved["heading"]
			and other_runtime.station_m == saved["station"] and other_runtime.distance_m == saved["distance"],
			str(raw_id) + " car and route return to pre-tick values")
	print("POSTCOMMIT_DIAGNOSTIC ", JSON.stringify({"outcome": outcome, "calls": rules.calls, "motion_ok": rules.saw_committed_motion, "body_before": str(body_before.origin), "body_after": str(item.body.global_position), "tick_before": tick_before, "tick_after": sim.state.race_ticks}))
	backend.shutdown()
	world.simulation = null
	world.queue_free()
	await process_frame
	await _placement_failure_case()
	await process_frame
	await _state_failure_case()
	await process_frame
	await _prepared_recovery_rules_failure_case()
	await process_frame
	await _multi_recovery_failure_case()
	_finish()


func _placement_failure_case() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "placement-failure world initializes")
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var original = sim.jolt_backend
	var backend := FailingPlacementBackend.new(sim)
	backend.bodies = original.bodies
	backend.route = original.route
	backend.motion = original.motion
	backend.impact_feed = original.impact_feed
	backend.last_impact_report = original.last_impact_report
	backend.setup_error = original.setup_error
	sim.jolt_backend = backend
	var id: String = world.HUMAN_ID
	backend.target_id = id
	var item = backend.body_for(id)
	var runtime = sim.cars[id]
	runtime.car.velocity_m_s = Vector2(0.0, 12.0)
	var body_before: Transform3D = item.body.global_transform
	var anchor_before: Transform3D = item.last_safe_transform
	var car_before = runtime.car
	var station_before: float = runtime.station_m
	var distance_before: float = runtime.distance_m
	var recovery_before: int = runtime.recovery_count
	var tick_before: int = sim.state.race_ticks
	var rules := ForceRecoveryRules.new()
	rules.target_id = id
	rules.backend = backend
	rules.note_respawn(id, 2.5)
	var rule_state = rules._car_states[id]
	rule_state.stuck_time_s = 3.0
	sim.rules = rules
	var outcome: Dictionary = sim._step_tick({id: {"steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected post-motion placement failure")
		and backend.placement_calls == 1 and rules.saw_committed_motion, "post-motion recovery placement failure is exercised")
	check(sim.state.race_ticks == tick_before and item.body.global_transform == body_before and item.last_safe_transform == anchor_before,
		"failed post-motion recovery restores clock, body and anchor")
	check(runtime.car == car_before and runtime.car.velocity_m_s == Vector2(0.0, 12.0)
		and runtime.station_m == station_before and runtime.distance_m == distance_before and runtime.recovery_count == recovery_before,
		"failed post-motion recovery restores car, route and count")
	check(rules._car_states[id] == rule_state and rule_state.stuck_time_s == 3.0 and rule_state.immunity_s == 2.5,
		"failed post-motion recovery restores rules history and immunity")
	backend.shutdown()
	world.simulation = null
	world.queue_free()


func _state_failure_case() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "race-state-failure world initializes")
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var backend = sim.jolt_backend
	var id: String = world.HUMAN_ID
	var item = backend.body_for(id)
	var runtime = sim.cars[id]
	runtime.car.velocity_m_s = Vector2(0.0, 12.0)
	var body_before: Transform3D = item.body.global_transform
	var anchor_before: Transform3D = item.last_safe_transform
	var car_before = runtime.car
	var station_before: float = runtime.station_m
	var distance_before: float = runtime.distance_m
	var rules = sim.rules
	rules.note_respawn(id, 2.5)
	var rule_state = rules._car_states[id]
	rule_state.stuck_time_s = 3.0
	var rules_count_before: int = rules._car_states.size()
	var decisions_before = rules._last_decisions
	var original_state = sim.state
	var injected := RefusingState.new()
	for property in original_state.get_property_list():
		var name := str(property["name"])
		if name.begins_with("_") and (int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			injected.set(name, original_state.get(name))
	injected.rules = rules
	sim.state = injected
	var tick_before: int = injected.race_ticks
	var outcome: Dictionary = sim._step_tick({id: {"steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected race-state failure")
		and injected.calls == 1 and injected.saw_rules_mutation, "race-state refusal after rules is exercised")
	check(injected.race_ticks == tick_before and item.body.global_transform == body_before and item.last_safe_transform == anchor_before,
		"race-state refusal restores clock, body and anchor")
	check(runtime.car == car_before and runtime.car.velocity_m_s == Vector2(0.0, 12.0)
		and runtime.station_m == station_before and runtime.distance_m == distance_before,
		"race-state refusal restores car and route")
	check(rules._car_states.size() == rules_count_before and rules._car_states[id] == rule_state
		and rule_state.stuck_time_s == 3.0 and rule_state.immunity_s == 2.5 and is_same(rules._last_decisions, decisions_before),
		"race-state refusal restores rules history, membership and decisions")
	backend.shutdown()
	world.simulation = null
	world.queue_free()

func _prepared_recovery_rules_failure_case() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "prepared-recovery-rules-failure world initializes")
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var backend = sim.jolt_backend
	var id: String = world.HUMAN_ID
	var item = backend.body_for(id)
	var runtime = sim.cars[id]
	var displaced: Transform3D = item.body.global_transform
	displaced.origin = Vector3(10000.0, 5.0, 10000.0)
	item.body.global_transform = displaced
	runtime.car.velocity_m_s = Vector2(0.0, 12.0)
	runtime.planner.state.last_decision_tick = 42
	backend.invalid_world_recoveries = 17
	backend.last_invalid_world_recoveries.assign(["previous.tick"])
	var anchor_before: Transform3D = item.last_safe_transform
	var car_before = runtime.car
	var planner_before = runtime.planner.state
	var station_before: float = runtime.station_m
	var distance_before: float = runtime.distance_m
	var recovery_before: int = runtime.recovery_count
	var hold_before: int = item.recovery_hold_ticks
	var tick_before: int = sim.state.race_ticks
	var rules := RefusingRules.new()
	rules.backend = backend
	rules.target_id = id
	rules.note_respawn(id, 2.5)
	var rule_state = rules._car_states[id]
	rule_state.wrong_way_active = true
	rule_state.stuck_time_s = 3.0
	sim.rules = rules
	var outcome: Dictionary = sim._step_tick({})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected rules failure")
		and rules.calls == 1 and rules.saw_committed_motion, "prepared recovery followed by rules refusal is exercised")
	check(sim.state.race_ticks == tick_before and item.body.global_transform == displaced and item.last_safe_transform == anchor_before,
		"prepared recovery and rules refusal restore pre-recovery body and anchor")
	check(runtime.car == car_before and runtime.car.velocity_m_s == Vector2(0.0, 12.0) and runtime.station_m == station_before
		and runtime.distance_m == distance_before and runtime.recovery_count == recovery_before and item.recovery_hold_ticks == hold_before,
		"prepared recovery and rules refusal restore car, route, count and hold")
	check(runtime.planner.state == planner_before and planner_before.last_decision_tick == 42,
		"prepared recovery and rules refusal restore planner identity and history")
	check(rules._car_states[id] == rule_state and rule_state.wrong_way_active and rule_state.stuck_time_s == 3.0 and rule_state.immunity_s == 2.5,
		"prepared recovery and rules refusal restore rules history and immunity")
	check(backend.invalid_world_recoveries == 17 and backend.last_invalid_world_recoveries == ["previous.tick"],
		"prepared recovery and rules refusal restore recovery telemetry")
	backend.shutdown()
	world.simulation = null
	world.queue_free()

func _multi_recovery_failure_case() -> void:
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		check(false, "multiple-recovery-failure world initializes")
		return
	var sim = world.simulation
	for _i in range(181):
		world.advance_fixed_tick()
	var original = sim.jolt_backend
	var backend := FailingPlacementBackend.new(sim)
	backend.bodies = original.bodies
	backend.route = original.route
	backend.motion = original.motion
	backend.impact_feed = original.impact_feed
	backend.setup_error = original.setup_error
	sim.jolt_backend = backend
	var ranking: Array = sim.state.ranking()
	var first: String = ranking[0]
	var second: String = ranking[1]
	backend.target_id = second
	var rules := MultiRecoveryRules.new()
	rules.targets.assign([first, second])
	rules.backend = backend
	var before := {}
	for id in [first, second]:
		var item = backend.body_for(id)
		var runtime = sim.cars[id]
		var note = rules.note_respawn(id, 2.5)
		check(bool(note.get("ok", false)), id + " rules state seeds")
		var rule_state = rules._car_states[id]
		rule_state.stuck_time_s = 3.0
		before[id] = {"body": item.body.global_transform, "anchor": item.last_safe_transform,
			"car": runtime.car, "position": runtime.car.position_m, "velocity": runtime.car.velocity_m_s,
			"station": runtime.station_m, "distance": runtime.distance_m,
			"recovery_count": runtime.recovery_count, "hold": item.recovery_hold_ticks,
			"planner": runtime.planner.state, "rules": rule_state}
	sim.rules = rules
	var tick_before: int = sim.state.race_ticks
	var outcome: Dictionary = sim._step_tick({})
	check(not bool(outcome.get("ok", false)) and str(outcome.get("error", "")).contains("injected post-motion placement failure")
		and rules.saw_committed_motion and backend.placement_calls == 1 and backend.successful_ids.has(first),
		"second recovery fails after first placement succeeds")
	check(sim.state.race_ticks == tick_before, "multiple-recovery refusal leaves clock unchanged")
	for id in [first, second]:
		var saved: Dictionary = before[id]
		var item = backend.body_for(id)
		var runtime = sim.cars[id]
		var rule_state = rules._car_states[id]
		check(item.body.global_transform == saved["body"] and item.last_safe_transform == saved["anchor"]
			and item.recovery_hold_ticks == saved["hold"], id + " multi-recovery body, anchor and hold restored")
		check(runtime.car == saved["car"] and runtime.car.position_m == saved["position"] and runtime.car.velocity_m_s == saved["velocity"]
			and runtime.station_m == saved["station"] and runtime.distance_m == saved["distance"]
			and runtime.recovery_count == saved["recovery_count"] and runtime.planner.state == saved["planner"],
			id + " multi-recovery car, route, count and planner restored")
		check(rule_state == saved["rules"] and rule_state.stuck_time_s == 3.0 and rule_state.immunity_s == 2.5,
			id + " multi-recovery rules state restored")
	backend.shutdown()
	world.simulation = null
	world.queue_free()

func _finish() -> void:
	print("POSTCOMMIT_SUMMARY ", JSON.stringify({"checks": checks, "failed": failures.size(), "failures": failures, "pass": failures.is_empty()}))
	quit(0 if failures.is_empty() else 1)
