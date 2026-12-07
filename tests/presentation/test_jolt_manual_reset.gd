extends SceneTree
## ci-timeout: 600
## A manual reset on the Jolt backend recovers from the car's committed
## pre-tick progress and pose, as on the kinematic backend: a moving human car
## is never placed ahead of where it was when the reset applied, keeps its lap
## and gate, and no AI car resets (docs/GAME_DESIGN.md:49, 51, 125).
## Run with: godot --headless --path <checkout> --script tests/presentation/test_jolt_manual_reset.gd
##
## The reset API is reached through `call()`, so the unmodified tree fails on
## behaviour (no such API) rather than on a parse error.

const RACE := preload("res://scenes/race.tscn")
const PAST_GO_TICKS := 200
const DRIVE_TICKS := 240
const AFTER_TICKS := 120
const MOVING_SPEED_M_S := 1.0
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
	var world := RACE.instantiate() as RaceWorld
	world.backend_mode = RaceWorld.BackendMode.JOLT
	root.add_child(world)
	current_scene = world
	world.set_physics_process(false)
	await process_frame
	await process_frame
	check(world._initialized and world.simulation.jolt_backend != null, "the Jolt race initializes: " + world.setup_error)
	if world._initialized and world.simulation.jolt_backend != null:
		_reset(world)
	current_scene = null
	world.queue_free()
	await process_frame
	await create_timer(AUDIO_SETTLE_S).timeout
	print("JOLT_MANUAL_RESET_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func _reset(world: RaceWorld) -> void:
	if world.paused:
		world.toggle_pause()
	for _tick in PAST_GO_TICKS:
		world.advance_fixed_tick()
	world.set_lab_driver(true)
	for _tick in DRIVE_TICKS:
		world.advance_fixed_tick()
	var sim := world.simulation
	var human: RaceSimulation.CarRuntime = sim.cars[RaceWorld.HUMAN_ID]
	check(sim.state.phase == RaceState.Phase.RUNNING and human.car.speed_m_s() > MOVING_SPEED_M_S,
		"the human car is racing and moving (%.2f m/s)" % human.car.speed_m_s())
	check(sim.has_method("request_manual_reset"), "the simulation offers a manual reset")
	if not sim.has_method("request_manual_reset"):
		return
	var ai_id := ""
	for id: String in sim.cars:
		if id != RaceWorld.HUMAN_ID:
			ai_id = id
			break
	check(not bool((sim.call("request_manual_reset", ai_id) as Dictionary)["ok"]), "an AI car's reset is refused")
	var counts := {}
	for id: String in sim.cars:
		counts[id] = sim.cars[id].recovery_count
	var participant := sim.state.participant(RaceWorld.HUMAN_ID)
	var lap := participant.lap_index
	var next_gate := participant.next_gate_index
	var progress := participant.progress_m
	var distance := human.distance_m
	check(bool((sim.call("request_manual_reset", RaceWorld.HUMAN_ID) as Dictionary)["ok"]), "the human car's reset is accepted")
	world.advance_fixed_tick()
	check(world.last_step_error.is_empty(), "the reset tick commits: " + world.last_step_error)
	check(human.recovery_count == counts[RaceWorld.HUMAN_ID] + 1, "the human car resets once")
	check(human.distance_m <= distance, "the Jolt reset is never ahead: %.3f m after %.3f m" % [human.distance_m, distance])
	participant = sim.state.participant(RaceWorld.HUMAN_ID)
	check(participant.progress_m <= progress, "race progress does not advance: %.3f after %.3f" % [participant.progress_m, progress])
	check(participant.lap_index == lap and participant.next_gate_index == next_gate, "lap and gate are kept")
	var changed: Array[String] = []
	for id: String in sim.cars:
		if sim.cars[id].recovery_count != counts[id] and id != RaceWorld.HUMAN_ID:
			changed.append(id)
	check(changed.is_empty(), "no AI car resets: %s" % [changed])
	check(int(sim.get("manual_reset_count")) == 1 and not bool(sim.call("has_manual_reset_request", RaceWorld.HUMAN_ID)),
		"one reset is applied and the request clears")
	check(not sim.has_replay_telemetry(), "a race with a manual reset is not offered as a replay")
	for _tick in AFTER_TICKS:
		world.advance_fixed_tick()
	check(world.last_step_error.is_empty() and human.recovery_count == counts[RaceWorld.HUMAN_ID] + 1,
		"the race runs on after the reset: " + world.last_step_error)
