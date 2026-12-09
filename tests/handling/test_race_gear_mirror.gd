extends SceneTree
## Race-integration regression for the committed gear mirror: every active
## CarRuntime owns an AutomaticGearbox proposed once per accepted tick, and the
## committed CarState.gear_index tracks it (upshifts on acceleration, R while
## reversed) on the kinematic backend. The mirror is presentation-only, so tick
## telemetry shape and replay digests are unchanged.
## Run with: godot --headless --path <checkout> --script tests/handling/test_race_gear_mirror.gd

const Simulation := preload("res://src/race/race_simulation.gd")
const Replay := preload("res://src/race/race_replay.gd")
const Lab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const State := preload("res://src/race/race_state.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")

var failures := 0

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("FAIL: ", label)
	else:
		print("PASS: ", label)

func _initialize() -> void:
	var course = Lab.load_course()
	var recipes = Lab.load_recipes()
	check(bool(course.get("ok", false)) and bool(recipes.get("ok", false)), "committed fixtures load")
	if failures != 0:
		quit(1)
		return
	var progress: CourseProgress.Progress = course["progress"]
	var tuning: Dictionary = recipes["tuning"]
	var participants := [{"participant_id": "sparrow.0", "grid_slot": 0, "is_human": true}]
	var options := {"max_ticks": 2000, "countdown_seconds": 0.0, "finish_policy": "standard", "safety_cap_seconds": 300.0}
	var built := Simulation.build(progress, participants, tuning, options)
	check(bool(built.get("ok", false)), "race simulation builds")
	if not bool(built.get("ok", false)):
		print(built)
		quit(1)
		return
	var sim: RaceSimulation = built["simulation"]
	var runtime: RaceSimulation.CarRuntime = sim.cars["sparrow.0"]
	check(runtime.gearbox != null, "runtime owns a canonical gearbox")
	check(runtime.car.gear_index == 1, "gear mirror starts at 1")
	if sim.state.phase == State.Phase.GRID:
		sim.state.begin_countdown()
	var ticks_ok := true
	var max_gear := 1
	var saw_reverse := false
	for tick in range(1500):
		var command: Dictionary
		if tick < 600:
			command = {"throttle": 1.0, "steer": 0.0, "brake": 0.0, "handbrake": 0.0}
		else:
			command = {"throttle": 0.0, "steer": 0.0, "brake": 1.0, "handbrake": 0.0}
		var result := sim._step_tick({"sparrow.0": command})
		ticks_ok = ticks_ok and bool(result.get("ok", false))
		max_gear = maxi(max_gear, int(runtime.car.gear_index))
		saw_reverse = saw_reverse or int(runtime.car.gear_index) == -1
	check(ticks_ok, "all driven ticks accepted")
	check(max_gear > 1, "acceleration upshifts the committed gear mirror (max %d)" % max_gear)
	check(saw_reverse, "held brake at standstill engages reverse (gear -1)")
	check(not sim.telemetry.is_empty() and not sim.telemetry[-1]["cars"]["sparrow.0"].has("gear_index"),
		"gear mirror stays out of tick telemetry")
	# The same command history must reproduce the same committed digest, and a
	# captured replay must restore to that digest: the mirror changes neither.
	# Fresh simulations: the driven one above has consumed its tick budget.
	var fresh_a := Simulation.build(progress, participants, tuning, options)
	var rerun_built := Simulation.build(progress, participants, tuning, options)
	check(bool(fresh_a.get("ok", false)) and bool(rerun_built.get("ok", false)), "second simulation builds")
	if bool(fresh_a.get("ok", false)) and bool(rerun_built.get("ok", false)):
		var first_sim: RaceSimulation = fresh_a["simulation"]
		var rerun: RaceSimulation = rerun_built["simulation"]
		# run() owns begin_countdown; a pre-started sim is refused.
		var commands := {}
		for tick in range(300):
			commands[tick] = {"sparrow.0": {"throttle": 1.0, "steer": 0.7, "brake": 0.0, "handbrake": 0.0}}
		var first := first_sim.run(commands)
		var second := rerun.run(commands)
		check(bool(first.get("ok", false)) and bool(second.get("ok", false)), "batch runs complete")
		if bool(first.get("ok", false)) and bool(second.get("ok", false)):
			check(first["digest"] == second["digest"], "gear mirror keeps runs deterministic")
			var captured := Replay.capture(rerun, second, commands, {"lab": "test_race_gear_mirror"},
				{"sparrow.0": {"recipe_id": "car.sparrow"}})
			check(bool(captured.get("ok", false)), "replay captures with the gear mirror active")
			if bool(captured.get("ok", false)):
				var restored := Replay.restore_record(captured["record"], progress, tuning,
					{"lab": "test_race_gear_mirror"}, {"sparrow.0": {"recipe_id": "car.sparrow"}})
				check(bool(restored.get("ok", false)) and restored["result"]["digest"] == second["digest"],
					"replay digest invariant holds with the gear mirror active")
	print("RACE_GEAR_MIRROR_FAILURES=", failures)
	quit(1 if failures != 0 else 0)
