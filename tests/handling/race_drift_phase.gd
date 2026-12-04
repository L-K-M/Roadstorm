extends SceneTree
## Focused normal-RaceSimulation drift/revision regression. Run with:
## godot --headless --path <checkout> --script tests/handling/race_drift_phase.gd

const Simulation := preload("res://src/race/race_simulation.gd")
const Replay := preload("res://src/race/race_replay.gd")
const Lab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const Command := preload("res://src/simulation/driver_command.gd")
const State := preload("res://src/race/race_state.gd")
const Phase := preload("res://src/simulation/drift_phase_model.gd")
const Loadout := preload("res://src/progression/loadout.gd")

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
	var options := {"max_ticks": 1000, "countdown_seconds": 0.0, "finish_policy": "standard", "safety_cap_seconds": 100.0}
	var old := build_sim(progress, participants, tuning, options)
	var current := build_sim(progress, participants, tuning, merged(options, {"drift_phase_revision": 1}))
	if not old["ok"] or not current["ok"]:
		print(old, current)
		quit(1)
		return
	var legacy: RaceSimulation = old["simulation"]
	var race: RaceSimulation = current["simulation"]
	check(legacy.drift_phase_revision == 0 and race.drift_phase_revision == 1, "missing revision reserves legacy path")
	check(not legacy.initial_state()["options"].has("drift_phase_revision"), "legacy capture shape unchanged")
	start_fast(legacy)
	start_fast(race)
	var overrides := drift_overrides(90)
	var old_drift := false
	var old_trajectory_differs := false
	for tick in range(90):
		var a := legacy._step_tick(overrides[tick])
		var b := race._step_tick(overrides[tick])
		check(bool(a.get("ok", false)) and bool(b.get("ok", false)), "drift tick %d accepted" % tick)
		var row: Dictionary = race.telemetry[-1]["cars"]["sparrow.0"]
		old_drift = old_drift or float(row.get("drift_blend", 0.0)) > 0.0
		old_trajectory_differs = old_trajectory_differs or not legacy.cars["sparrow.0"].car.velocity_m_s.is_equal_approx(race.cars["sparrow.0"].car.velocity_m_s)
	check(old_drift, "normal runtime handbrake reaches drift phase")
	check(old_trajectory_differs, "old code fails the same runtime drift trajectory check")
	var old_row: Dictionary = legacy.telemetry[-1]["cars"]["sparrow.0"]
	check(float(old_row.get("drift_blend", 0.0)) == 0.0, "old code fails normal runtime drift check (zero influence)")
	check(race.cars["sparrow.0"].drift_phase != Phase.Phase.GRIP, "committed runtime phase leaves grip")
	# Identical command histories must give identical per-car dynamics regardless
	# of another participant's grid station.
	var pair := build_sim(progress, [participants[0], {"participant_id": "sparrow.1", "grid_slot": 1}], tuning, merged(options, {"drift_phase_revision": 1}))
	check(bool(pair["ok"]), "two-participant revision build")
	if pair["ok"]:
		var sim: RaceSimulation = pair["simulation"]
		if sim.state.phase == State.Phase.GRID:
			sim.state.begin_countdown()
		for id in sim.cars:
			start_fast_car(sim.cars[id])
		var identical := true
		for tick in range(90):
			var result := sim._step_tick(drift_overrides(90)[tick])
			identical = identical and bool(result.get("ok", false))
			var a: RaceSimulation.CarRuntime = sim.cars["sparrow.0"]
			var b: RaceSimulation.CarRuntime = sim.cars["sparrow.1"]
			identical = identical and a.car.velocity_m_s.is_equal_approx(b.car.velocity_m_s) and is_equal_approx(a.car.heading_rad, b.car.heading_rad)
		check(identical, "same commands preserve same dynamics for both participants")
		var runtime: RaceSimulation.CarRuntime = sim.cars["sparrow.0"]
		runtime.drift_contact = true
		var contact_result := sim._step_tick({})
		check(bool(contact_result.get("ok", false)), "contact tick accepted")
		check(runtime.drift_phase == Phase.Phase.GRIP and runtime.drift_blend == 0.0, "contact commits safe grip setback")
		sim._reset_drift(runtime)
		check(runtime.drift_phase == Phase.Phase.GRIP and runtime.drift_blend == 0.0, "reset commits safe grip setback")
	# Analog values below the tap threshold must not create a drift entry.
	var analog := build_sim(progress, participants, tuning, merged(options, {"drift_phase_revision": 1}))
	if analog["ok"]:
		var sim: RaceSimulation = analog["simulation"]
		start_fast(sim)
		for tick in range(30):
			check(bool(sim._step_tick({"sparrow.0": {"throttle": 1.0, "steer": 0.8, "handbrake": 0.4}}).get("ok", false)), "analog tick %d" % tick)
		check(sim.cars["sparrow.0"].drift_phase == Phase.Phase.GRIP, "sub-threshold analog handbrake stays grip")
	# Ordinary grip trajectory must be bit-identical between revisions.
	var grip_old := build_sim(progress, participants, tuning, options)
	var grip_new := build_sim(progress, participants, tuning, merged(options, {"drift_phase_revision": 1}))
	if grip_old["ok"] and grip_new["ok"]:
		var a: RaceSimulation = grip_old["simulation"]
		var b: RaceSimulation = grip_new["simulation"]
		start_fast(a)
		start_fast(b)
		var same := true
		for tick in range(120):
			var command := {"sparrow.0": {"throttle": 1.0, "steer": 0.7, "brake": 0.0, "handbrake": 0.0}}
			same = same and bool(a._step_tick(command).get("ok", false)) and bool(b._step_tick(command).get("ok", false))
			same = same and a.cars["sparrow.0"].car.velocity_m_s == b.cars["sparrow.0"].car.velocity_m_s
			same = same and a.cars["sparrow.0"].car.heading_rad == b.cars["sparrow.0"].car.heading_rad
			same = same and a.cars["sparrow.0"].distance_m == b.cars["sparrow.0"].distance_m
		check(same, "ordinary grip dynamics unchanged under revision")
		var finished := a.state.phase == State.Phase.FINISHED
		check(not finished, "bounded grip probe remains a tick probe")
	# Legacy replay capture/restore must retain its exact shape and digest.
	var replay_options := merged(options, {"max_ticks": 150})
	var replay_built := build_sim(progress, participants, tuning, replay_options)
	if replay_built["ok"]:
		var replay_sim: RaceSimulation = replay_built["simulation"]
		var replay_overrides := {}
		for tick in range(120):
			replay_overrides[tick] = {"sparrow.0": {"throttle": 1.0, "steer": 0.7, "brake": 0.0, "handbrake": 0.0}}
		var initial_capture := replay_sim.initial_state()
		var result := replay_sim.run(replay_overrides)
		var captured := Replay.capture(replay_sim, result, replay_overrides,
			{"lab": "race_drift_phase"}, {"sparrow.0": {"recipe_id": "car.sparrow"}})
		check(bool(captured.get("ok", false)), "legacy replay captures")
		if captured["ok"]:
			var restored := Replay.restore_record(captured["record"], progress, tuning,
				{"lab": "race_drift_phase"}, {"sparrow.0": {"recipe_id": "car.sparrow"}})
			check(bool(restored.get("ok", false)), "legacy replay restores")
			if restored["ok"]:
				var rerun: Dictionary = restored["result"]
				check(bool(rerun.get("ok", false)) and rerun["digest"] == result["digest"], "legacy replay digest invariant")
		var restored_initial := Simulation.restore_initial(initial_capture, progress, tuning)
		check(bool(restored_initial.get("ok", false)), "legacy initial snapshot restores")
	var modern := build_sim(progress, participants, tuning, merged(options, {"max_ticks": 330, "drift_phase_revision": 1}))
	check(bool(modern["ok"]), "current replay drift revision builds")
	if modern["ok"]:
		var modern_sim: RaceSimulation = modern["simulation"]
		var commands := {}
		for tick in range(300):
			var tap := tick >= 220 and tick <= 235
			commands[tick] = {"sparrow.0": {"throttle": 1.0, "steer": 0.7 if tap else 0.0,
				"brake": 0.0, "handbrake": 0.9 if tap else 0.0}}
		var result := modern_sim.run(commands)
		var drift_visible := false
		for tick: Dictionary in modern_sim.telemetry:
			drift_visible = drift_visible or float(tick["cars"]["sparrow.0"].get("drift_blend", 0.0)) > 0.0
		check(drift_visible, "replay fixture records actual drift")
		var source := {"lab": "race_drift_phase"}
		var recipes_id := {"sparrow.0": {"recipe_id": "car.sparrow"}}
		var capture := Replay.capture(modern_sim, result, commands, source, recipes_id)
		check(bool(capture["ok"]), "current drift replay captures")
		if capture["ok"]:
			var encoded := Replay.serialize(capture["record"])
			check(bool(encoded["ok"]), "current drift replay serializes")
			if encoded["ok"]:
				var decoded := Replay.deserialize(encoded["text"])
				check(bool(decoded["ok"]), "current drift replay deserializes")
				if decoded["ok"]:
					var restored := Replay.restore_record(decoded["record"], progress, tuning, source, recipes_id)
					check(bool(restored["ok"]) and restored["result"]["digest"] == result["digest"],
						"drift replay digest survives the serialized restore")
	# Tires must change the committed per-car recovery clock without changing
	# stock drift-state damping or another participant's timing.
	var tire_levels := {"engine": 0, "tires": 2, "chassis": 0}
	var tire_applied := Loadout.apply_to_motor(tuning["sparrow.0"], tire_levels)
	check(bool(tire_applied.ok), "Tires loadout applies to the race recipe")
	if tire_applied.ok:
		var tire_tuning := {"sparrow.0": tire_applied.motor}
		var stock_recovery := build_sim(progress, participants, tuning, merged(options, {"drift_phase_revision": 1}))
		var tire_recovery := build_sim(progress, participants, tire_tuning, merged(options, {"drift_phase_revision": 1}))
		check(stock_recovery.ok and tire_recovery.ok, "stock and Tires recovery simulations build")
		if stock_recovery.ok and tire_recovery.ok:
			var a: RaceSimulation = stock_recovery["simulation"]
			var b: RaceSimulation = tire_recovery["simulation"]
			var recovery_blends: Array[float] = []
			for sim in [a, b]:
				if sim.state.phase == State.Phase.GRID:
					sim.state.begin_countdown()
				start_fast(sim)
				var runtime: RaceSimulation.CarRuntime = sim.cars["sparrow.0"]
				runtime.drift_phase_state = Phase.State.new()
				runtime.drift_phase_state.phase = Phase.Phase.RECOVERY
				runtime.drift_phase_state.drift_blend = 1.0
				runtime.drift_phase_state.recovery_start_blend = 1.0
				var idle := Command.create(0.0, 0.0, 0.0, 0.0)
				var proposed: Dictionary = sim._propose_drift(runtime, idle)
				check(bool(proposed["ok"]), "recovery proposal accepted")
				check(sim.tuning_by_id["sparrow.0"].lateral_damping_drift_per_s == tuning["sparrow.0"].lateral_damping_drift_per_s, "Tires preserve drift damping")
				recovery_blends.append(float(proposed["blend"]) if proposed.has("blend") else -1.0)
			var stock_t: float = Phase.DT / a.tuning_by_id["sparrow.0"].drift_exit_blend_time_s
			var tire_t: float = Phase.DT / b.tuning_by_id["sparrow.0"].drift_exit_blend_time_s
			check(is_equal_approx(recovery_blends[0], 1.0 - stock_t * stock_t * (3.0 - 2.0 * stock_t)), "stock recovery arithmetic is unchanged")
			check(is_equal_approx(recovery_blends[1], 1.0 - tire_t * tire_t * (3.0 - 2.0 * tire_t)), "Tires recovery uses its per-car divisor")
			check(recovery_blends[1] < recovery_blends[0], "Tires restores grip faster than stock")
		var replay_tires := build_sim(progress, participants, tire_tuning, merged(options, {"max_ticks": 150, "drift_phase_revision": 1}))
		if replay_tires.ok:
			var replay_sim: RaceSimulation = replay_tires["simulation"]
			var commands := {}
			for tick in range(120):
				commands[tick] = {"sparrow.0": {"throttle": 1.0, "steer": 0.7, "brake": 0.0, "handbrake": 0.0}}
			var result := replay_sim.run(commands)
			var source := {"lab": "race_drift_phase_tires"}
			var recipes_id := {"sparrow.0": {"recipe_id": "car.sparrow"}}
			var capture := Replay.capture(replay_sim, result, commands, source, recipes_id)
			check(bool(capture["ok"]), "Tires replay captures")
			if capture.ok:
				check(capture.record["tuning"]["identity"]["sparrow.0"].has("drift_exit_blend_time_s"), "Tires replay records the changed exit time")
				var restored := Replay.restore_record(capture.record, progress, tire_tuning, source, recipes_id)
				check(bool(restored["ok"]) and restored["result"]["digest"] == result["digest"], "Tires replay digest survives restore")
	var bad_revision := build_sim(progress, participants, tuning, merged(options, {"drift_phase_revision": 2}))
	check(not bool(bad_revision["ok"]), "unknown rule revision refused")
	var bad_rate := build_sim(progress, participants, tuning, merged(options, {"drift_phase_revision": 1, "tick_rate_hz": 30.0}))
	check(not bool(bad_rate["ok"]), "non-60 Hz drift revision refused")
	print("RACE_DRIFT_PHASE_FAILURES=", failures)
	quit(1 if failures != 0 else 0)

func build_sim(p_progress: CourseProgress.Progress, p_participants: Array, p_tuning: Dictionary, p_options: Dictionary) -> Dictionary:
	return Simulation.build(p_progress, p_participants, p_tuning, p_options)

func merged(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := a.duplicate()
	out.merge(b)
	return out

func start_fast(sim: RaceSimulation) -> void:
	if sim.state.phase == State.Phase.GRID:
		sim.state.begin_countdown()
	for id in sim.cars:
		start_fast_car(sim.cars[id])

func start_fast_car(runtime: RaceSimulation.CarRuntime) -> void:
	runtime.distance_m = 0.5
	runtime.station_m = 0.5
	runtime.lateral_m = 0.0
	runtime.car.position_m = Vector2(0.0, 0.5)
	runtime.car.velocity_m_s = Vector2(0.0, 25.0)
	runtime.previous_forward_speed_m_s = 25.0

func drift_overrides(ticks: int) -> Array:
	var out: Array = []
	for tick in range(ticks):
		var handbrake := 0.0
		if tick == 0 or tick == 1:
			handbrake = 0.4
		elif tick == 2 or tick == 3:
			handbrake = 0.8
		out.append({"sparrow.0": {"throttle": 1.0, "steer": 0.8, "brake": 0.0, "handbrake": handbrake}, "sparrow.1": {"throttle": 1.0, "steer": 0.8, "brake": 0.0, "handbrake": handbrake}})
	return out
