extends SceneTree

const Rules := preload("res://src/race/race_rules.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const TICKS := 30

class RefusingRules extends Rules:
	func advance_tick(_race: Variant, _cars: Variant, _dt_s: float = -1.0) -> Dictionary:
		return {"ok": false, "code": 999, "error": "injected rules failure"}

func _initialize() -> void:
	call_deferred("_run")

func _make_world():
	var world = load("res://scenes/race.tscn").instantiate()
	world.backend_mode = world.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	if not world._initialized or world.simulation == null or world.simulation.jolt_backend == null:
		return null
	for _i in range(181):
		world.advance_fixed_tick()
	world.simulation.cars[world.HUMAN_ID].car.velocity_m_s = Vector2(0.0, 12.0)
	return world

func _snapshot(sim) -> Dictionary:
	var ids: Array = sim.state.ranking()
	ids.sort()
	var cars := []
	for id in ids:
		var runtime = sim.cars[id]
		var item = sim.jolt_backend.body_for(str(id))
		var pose: Transform3D = item.body.global_transform
		var rule_state = sim.rules._car_states.get(id)
		cars.append({
			"id": id, "origin": [pose.origin.x, pose.origin.y, pose.origin.z],
			"basis_x": [pose.basis.x.x, pose.basis.x.y, pose.basis.x.z],
			"basis_z": [pose.basis.z.x, pose.basis.z.y, pose.basis.z.z],
			"station": runtime.station_m, "distance": runtime.distance_m, "lateral": runtime.lateral_m,
			"velocity": [runtime.car.velocity_m_s.x, runtime.car.velocity_m_s.y],
			"heading": runtime.car.heading_rad, "grounded": runtime.car.grounded,
			"recoveries": runtime.recovery_count, "hold": item.recovery_hold_ticks,
			"planner_tick": runtime.planner.state.last_decision_tick,
			"planner_label": runtime.planner.state.executed_label,
			"rules_progress": rule_state.last_total_progress_m if rule_state != null else null,
			"rules_immunity": rule_state.immunity_s if rule_state != null else null,
		})
	return {"race": sim.state.snapshot(), "cars": cars, "telemetry": sim.telemetry}

func _exercise(world, inject: bool, displaced: bool) -> Dictionary:
	var sim = world.simulation
	var id: String = world.HUMAN_ID
	var controls := {id: {"steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}}
	if displaced:
		var item = sim.jolt_backend.body_for(id)
		var transform: Transform3D = item.body.global_transform
		transform.origin = Vector3(10000.0, 5.0, 10000.0)
		item.body.global_transform = transform
	if inject:
		var original_rules = sim.rules
		sim.rules = RefusingRules.new()
		var failed: Dictionary = sim._step_tick(controls)
		sim.rules = original_rules
		if bool(failed.get("ok", false)) or not str(failed.get("error", "")).contains("injected rules failure"):
			return {"ok": false, "error": "fault control did not refuse"}
	for tick in range(TICKS):
		var result: Dictionary = sim._step_tick(controls)
		if not bool(result.get("ok", false)):
			return {"ok": false, "error": "retry/control tick %d: %s" % [tick, str(result.get("error", ""))]}
	return {"ok": true, "snapshot": _snapshot(sim)}

func _case(displaced: bool) -> Dictionary:
	var retried = await _make_world()
	if retried == null:
		return {"pass": false, "error": "retry world initialization"}
	var retry_result := _exercise(retried, true, displaced)
	retried.simulation.jolt_backend.shutdown()
	retried.simulation = null
	retried.queue_free()
	await process_frame
	await physics_frame
	var control = await _make_world()
	if control == null:
		return {"pass": false, "error": "control world initialization"}
	var control_result := _exercise(control, false, displaced)
	control.simulation.jolt_backend.shutdown()
	control.simulation = null
	control.queue_free()
	var pass_result := bool(retry_result.get("ok", false)) and bool(control_result.get("ok", false))
	var retry_digest := Simulation.digest(retry_result.get("snapshot", {}))
	var control_digest := Simulation.digest(control_result.get("snapshot", {}))
	pass_result = pass_result and retry_digest == control_digest
	return {"pass": pass_result, "displaced": displaced, "retry_digest": retry_digest,
		"control_digest": control_digest, "retry_error": retry_result.get("error", ""),
		"control_error": control_result.get("error", "")}

func _run() -> void:
	var ordinary := await _case(false)
	var recovered := await _case(true)
	var pass_result := bool(ordinary.get("pass", false)) and bool(recovered.get("pass", false))
	if not pass_result:
		printerr("POSTCOMMIT_RETRY_FAIL retry differs from clean control")
	print("POSTCOMMIT_RETRY_SUMMARY ", JSON.stringify({"pass": pass_result, "ticks": TICKS,
		"ordinary": ordinary, "prepared_recovery": recovered}))
	quit(0 if pass_result else 1)
