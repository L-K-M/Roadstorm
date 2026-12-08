extends SceneTree
## ci-timeout: 600
## An automatic stuck recovery starts from the car's committed pre-tick
## progress and pose on both backends: the recovery tick proposes no motion
## for the stuck car, so it is never placed ahead of where it was when the
## rules found it stuck, and it keeps its lap and gate.
## Run with: godot --headless --path <checkout> --script tests/presentation/test_jolt_stuck_recovery.gd
##
## The rules decide "stuck" after a car's motion for the tick. A real stuck
## car moves at most 0.5 m/s in that tick, so the human car's stuck timer is
## set to the threshold, with its clear timer restarted, while it drives at
## speed: the decision is the production one, and the motion it must not
## keep is large enough to see.

const RACE := preload("res://scenes/race.tscn")
const DriftPhase := preload("res://src/simulation/drift_phase_model.gd")
const PAST_GO_TICKS := 200
const DRIVE_TICKS := 240
const AFTER_TICKS := 120
const MOVING_SPEED_M_S := 5.0
const AUDIO_SETTLE_S := 0.5

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	for mode in [RaceWorld.BackendMode.KINEMATIC, RaceWorld.BackendMode.JOLT]:
		await _backend_case(mode)
	await create_timer(AUDIO_SETTLE_S).timeout
	print("JOLT_STUCK_RECOVERY_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func _backend_case(p_mode: RaceWorld.BackendMode) -> void:
	var label := "jolt" if p_mode == RaceWorld.BackendMode.JOLT else "kinematic"
	var world := RACE.instantiate() as RaceWorld
	world.backend_mode = p_mode
	root.add_child(world)
	current_scene = world
	world.set_physics_process(false)
	await process_frame
	await process_frame
	var jolt := p_mode == RaceWorld.BackendMode.JOLT
	var initialized := world._initialized and (world.simulation.jolt_backend != null) == jolt
	check(initialized, "%s: the race initializes: %s" % [label, world.setup_error])
	if initialized:
		_stuck_tick(world, label)
	current_scene = null
	world.queue_free()
	await process_frame


func _stuck_tick(world: RaceWorld, label: String) -> void:
	if world.paused:
		world.toggle_pause()
	for _tick in PAST_GO_TICKS:
		world.advance_fixed_tick()
	world.set_lab_driver(true)
	for _tick in DRIVE_TICKS:
		world.advance_fixed_tick()
	var sim := world.simulation
	var id := RaceWorld.HUMAN_ID
	var human: RaceSimulation.CarRuntime = sim.cars[id]
	check(sim.state.phase == RaceState.Phase.RUNNING and human.car.speed_m_s() > MOVING_SPEED_M_S,
		"%s: the human car is racing and moving (%.2f m/s)" % [label, human.car.speed_m_s()])
	var counts := {}
	for car_id: String in sim.cars:
		counts[car_id] = sim.cars[car_id].recovery_count
	var participant := sim.state.participant(id)
	var lap := participant.lap_index
	var next_gate := participant.next_gate_index
	var progress := participant.progress_m
	var distance := human.distance_m
	var start := Transform3D()
	if sim.jolt_backend != null:
		start = sim.jolt_backend.body_for(id).body.global_transform
	# A moving car's clear timer has long passed its 0.5 s, which would
	# discard the stuck time on this evaluation.
	var rule_state: RaceRules.CarRuleState = sim.rules._car_states[id]
	rule_state.stuck_time_s = 3.0
	rule_state.stuck_clear_time_s = 0.0

	world.advance_fixed_tick()
	check(world.last_step_error.is_empty(), "%s: the stuck tick commits: %s" % [label, world.last_step_error])
	check(human.recovery_count == counts[id] + 1, "%s: the human car recovers once" % label)
	var event = human.get("drift_event")
	check(typeof(event) == TYPE_INT and int(event) == DriftPhase.Event.NONE and human.drift_phase == DriftPhase.Phase.GRIP,
		"%s: recovery publishes grip and clears the committed drift event" % label)
	check(human.distance_m <= distance,
		"%s: the stuck recovery is never ahead: %.4f m after %.4f m" % [label, human.distance_m, distance])
	participant = sim.state.participant(id)
	check(participant.progress_m <= progress,
		"%s: race progress does not advance: %.4f after %.4f" % [label, participant.progress_m, progress])
	check(participant.lap_index == lap and participant.next_gate_index == next_gate, "%s: lap and gate are kept" % label)
	if sim.jolt_backend != null:
		var result := sim.jolt_backend.result_for(id)
		check(result != null and result.start_transform == start and result.proposed_transform == start
			and result.final_transform == start,
			"jolt: the stuck car proposes and commits no motion in the recovery tick")
	var changed: Array[String] = []
	for car_id: String in sim.cars:
		if car_id != id and sim.cars[car_id].recovery_count != counts[car_id]:
			changed.append(car_id)
	check(changed.is_empty(), "%s: no other car recovers: %s" % [label, changed])
	for _tick in AFTER_TICKS:
		world.advance_fixed_tick()
	check(world.last_step_error.is_empty() and human.recovery_count == counts[id] + 1,
		"%s: the race runs on after the recovery: %s" % [label, world.last_step_error])
