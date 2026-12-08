extends SceneTree
## ci-timeout: 180
## Check a real Jolt race tick with a qualifying drift already in progress.
## The fixture primes prior drift history, then observes live motion,
## a refused tick and a manual reset through the production paths.

const RaceScene := preload("res://scenes/race.tscn")

var _checks := 0
var _failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	FlowScene.selected_course_id = "course.riviera_run"
	var world := RaceScene.instantiate() as RaceWorld
	world.backend_mode = RaceWorld.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await physics_frame
	await physics_frame
	var sim := world.simulation
	var id := RaceWorld.HUMAN_ID
	_check(sim != null and sim.jolt_backend != null and sim._style_driver_id == id,
		"solo Quick Race activates the Jolt drift scorer")
	if not _failures.is_empty():
		_finish()
		return
	for _tick in 181:
		world.advance_fixed_tick()
	var runtime: RaceSimulation.CarRuntime = sim.cars[id]
	var zone: CourseDriftZones.Zone = world._drift_style_zones.zones()[0]
	var station := lerpf(zone.start_s, zone.end_s, 0.5)
	runtime.distance_m = station
	var error := sim.jolt_backend.place_on_route(id, station, 0.0)
	_check(error.is_empty(), "start on the authored sweeper: " + error)
	if not _failures.is_empty():
		_finish()
		return
	var participant := sim.state.participant(id)
	participant._progress_m = runtime.distance_m
	for gate in sim.progress.gates:
		if gate.station_s > runtime.distance_m:
			participant._next_gate_index = gate.gate_index
			break
		participant._crossed_gates[gate.gate_index] = true
	if sim.rules._car_states.has(id):
		sim.rules._car_states[id].has_last_progress = false
	var state := runtime.drift_phase_state
	state.phase = DriftPhaseModel.Phase.SUSTAINED
	state.phase_time_s = 0.3
	state.drift_sign = zone.turn_sign
	state.drift_blend = 1.0
	runtime.drift_contact = false
	runtime.car.velocity_m_s = Vector2(-5.0 * zone.turn_sign, 16.0)
	runtime.previous_forward_speed_m_s = 16.0
	var style := runtime.style_state
	style.qualified = true
	style.accrual_ticks = 2
	style.eligibility.lap = participant.lap_index
	style.eligibility.turn_key = zone.turn_id
	style.eligibility.suppressed = false
	style.eligibility.attempt_active = true
	style.eligibility.qualifying_time = 1.0
	style.eligibility.grounded_time = 1.0
	style.eligibility.progress = 20.0
	style.eligibility.heading_change = 12.0 * zone.turn_sign
	var heading: Vector2 = sim._route_pose_at(runtime.station_m)["forward"]
	style.eligibility.last_heading = rad_to_deg(atan2(heading.x, heading.y))
	var before := runtime.distance_m
	world.advance_fixed_tick(DriverCommand.create(0.45 * zone.turn_sign, 1.0))
	_check(world.last_step_error.is_empty() and runtime.distance_m > before,
		"eligible movement commits and credits forward travel")
	_check(runtime.car.grounded and not runtime.drift_contact and runtime.recovery_count == 0,
		"the witness tick has support, clear travel and no recovery")
	_check(sim.style_points(id) == 1 and runtime.style_state.qualified,
		"the committed drift earns one point in the existing scorer")

	var previous_style := runtime.style_state
	var previous_tick := sim.state.race_ticks
	var refused := sim._step_tick({id: true})
	_check(not refused["ok"] and sim.state.race_ticks == previous_tick
		and runtime.style_state == previous_style and sim.style_points(id) == 1,
		"a refused tick leaves style unchanged")

	_check(sim.request_manual_reset(id)["ok"], "the runtime accepts a manual reset")
	world.advance_fixed_tick(DriverCommand.create(0.45 * zone.turn_sign, 1.0))
	_check(world.last_step_error.is_empty() and runtime.recovery_count == 1
		and runtime.style_state.eligibility.suppressed and not runtime.style_state.qualified
		and sim.style_points(id) == 1, "recovery clears qualification and retains earned points")
	_finish()


func _check(condition: bool, detail: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(detail)
		printerr("JOLT_STYLE_FAIL ", detail)


func _finish() -> void:
	print("JOLT_STYLE_TEST ", JSON.stringify({"checks": _checks, "failures": _failures}))
	AppQuit.request(self, 0 if _failures.is_empty() else 1)
