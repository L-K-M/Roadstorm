extends SceneTree
## ci-timeout: 180
## The next drift proposal receives only the preceding committed Jolt
## contacts. This real race witnesses wall, pair and recovery behavior.

const RACE := preload("res://scenes/race.tscn")
const BudgetDriver := preload("res://tools/jolt_budget_lab/jolt_budget_lab.gd")
const COUNTDOWN_TICKS := 181
const RUNNING_TICKS := 1500


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	FlowScene.selected_course_id = "course.riviera_run"
	var world := RACE.instantiate() as RaceWorld
	world.backend_mode = RaceWorld.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await physics_frame
	await physics_frame
	var sim := world.simulation
	if sim == null or sim.jolt_backend == null or sim.drift_phase_revision == 0:
		printerr("JOLT_DRIFT_CONTACT_FAIL Jolt race with live drift setup refused: ", world.setup_error)
		quit(1)
		return
	for _tick in range(COUNTDOWN_TICKS):
		world.advance_fixed_tick()

	var backend := sim.jolt_backend
	var wall_contacts := 0
	var pair_contacts := 0
	var recoveries := 0
	var mismatches := 0
	var completed := 0
	for tick in range(RUNNING_TICKS):
		var recovering := {}
		for id in sim.cars:
			var runtime: RaceSimulation.CarRuntime = sim.cars[id]
			recovering[id] = [runtime.recovery_count, backend.body_for(id).recovery_hold_ticks]
		var before := sim.state.race_ticks
		world.advance_fixed_tick(BudgetDriver._human_command(tick))
		if not world.last_step_error.is_empty() or sim.state.race_ticks != before + 1:
			printerr("JOLT_DRIFT_CONTACT_FAIL tick ", tick, ": ", world.last_step_error)
			break
		completed += 1
		var contact_ids := {}
		for car in backend.last_result.cars:
			if car.commit_result.has_wall_contact:
				wall_contacts += 1
				contact_ids[car.id] = true
		for witness in backend.last_result.pair_witnesses:
			pair_contacts += 1
			contact_ids[witness.contact.id_a] = true
			contact_ids[witness.contact.id_b] = true
		for id in sim.cars:
			var runtime: RaceSimulation.CarRuntime = sim.cars[id]
			var recovered: bool = runtime.recovery_count != recovering[id][0]
			recoveries += int(recovered)
			var expected: bool = contact_ids.has(id) and not recovered and recovering[id][1] == 0
			mismatches += int(runtime.drift_contact != expected)

	var passed := completed == RUNNING_TICKS and wall_contacts > 0 and pair_contacts > 0 \
		and recoveries > 0 and mismatches == 0
	print("JOLT_DRIFT_CONTACT_SUMMARY ", JSON.stringify({"completed": completed,
		"wall_contacts": wall_contacts, "pair_contacts": pair_contacts, "recoveries": recoveries,
		"mismatches": mismatches, "pass": passed}))
	world.queue_free()
	await create_timer(0.5).timeout
	quit(0 if passed else 1)
