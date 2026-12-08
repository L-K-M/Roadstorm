extends SceneTree
## ci-timeout: 180
## Per-seat stability assist in RaceSimulation: a human's Strong assist changes
## only that car's drift tuning and trajectory, on the kinematic backend and on
## Jolt, AI are refused anything but Standard, and Standard captures and
## digests are unchanged.
## Run with: godot --headless --path <checkout> --script tests/handling/test_stability_assist_isolation.gd
##
## Only APIs that predate seat assists are used, so the unmodified tree fails
## on behaviour (an ignored field), not on a parse error.

const Simulation := preload("res://src/race/race_simulation.gd")
const Lab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const State := preload("res://src/race/race_state.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const HandlingMapper := preload("res://src/data/handling_recipe_mapper.gd")
const RecipeTuning := preload("res://src/race/race_recipe_tuning.gd")

const HUMAN_A := "sparrow.0"
const HUMAN_B := "comet.0"
const AI := "slidewinder.0"
## Stock Standard stability onset and the documented Strong onset, degrees.
const STANDARD_START_DEG := 50.0
const STRONG_START_DEG := 40.0
const TICKS := 180
## Jolt run: full throttle straight from the grid, then full lock with a
## handbrake tap held long enough to pass the Strong onset.
const JOLT_RUN_UP_TICKS := 180
const JOLT_DRIFT_TICKS := 240
const RACE := preload("res://scenes/race.tscn")

var checks := 0
var failures: Array[String] = []
var progress: CourseProgress.Progress
var tuning: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var course := Lab.load_course()
	var recipes := Lab.load_recipes()
	check(bool(course.get("ok", false)) and bool(recipes.get("ok", false)), "committed fixtures load")
	if failures.is_empty():
		progress = course["progress"]
		tuning = recipes["tuning"]
		_refusals()
		_captures()
		_isolated_dynamics()
		await _jolt_isolated_dynamics()
	print("STABILITY_ASSIST_ISOLATION_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	AppQuit.request(self, 0 if failures.is_empty() else 1)


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func participants(b_assist: Variant = null, ai_assist: Variant = null) -> Array:
	var b := {"participant_id": HUMAN_B, "grid_slot": 1, "is_human": true}
	if b_assist != null:
		b["stability_assist"] = b_assist
	var ai := {"participant_id": AI, "grid_slot": 2, "is_human": false}
	if ai_assist != null:
		ai["stability_assist"] = ai_assist
	return [{"participant_id": HUMAN_A, "grid_slot": 0, "is_human": true}, b, ai]


func options(revision := 1, max_ticks := 1000) -> Dictionary:
	var value := {"max_ticks": max_ticks, "countdown_seconds": 0.0, "finish_policy": "standard", "safety_cap_seconds": 100.0}
	if revision != 0:
		value["drift_phase_revision"] = revision
	return value


func build(p_participants: Array, p_options: Dictionary = options()) -> Dictionary:
	return Simulation.build(progress, p_participants, tuning, p_options)


func _refusals() -> void:
	check(not bool(build(participants(null, "strong"))["ok"]), "AI participant cannot take the Strong assist")
	check(not bool(build(participants("turbo"))["ok"]), "unknown stability level refused")
	check(not bool(build(participants(3))["ok"]), "non-text stability level refused")
	check(not bool(build(participants("strong"), options(0))["ok"]), "Strong without the drift phase revision refused")
	check(bool(build(participants(null, "standard"))["ok"]), "explicit Standard is accepted for AI")


func _captures() -> void:
	var plain := build(participants())
	var explicit := build(participants("standard"))
	var strong := build(participants("strong"))
	check(plain["ok"] and explicit["ok"] and strong["ok"], "Standard and Strong builds succeed")
	if not (plain["ok"] and explicit["ok"] and strong["ok"]):
		return
	var plain_sim: RaceSimulation = plain["simulation"]
	var strong_sim: RaceSimulation = strong["simulation"]
	check(plain_sim.initial_state() == (explicit["simulation"] as RaceSimulation).initial_state(), "explicit Standard captures exactly like an absent field")
	for record: Dictionary in plain_sim.initial_state()["participants"]:
		check(not record.has("stability_assist"), "Standard capture keeps the historical participant shape for " + str(record["participant_id"]))
	var strong_records := {}
	for record: Dictionary in strong_sim.initial_state()["participants"]:
		strong_records[record["participant_id"]] = record
	check(strong_records[HUMAN_B].get("stability_assist") == "strong", "Strong seat is recorded in the initial state")
	check(not strong_records[HUMAN_A].has("stability_assist") and not strong_records[AI].has("stability_assist"), "other cars carry no assist field")
	var restored := Simulation.restore_initial(strong_sim.initial_state(), progress, tuning)
	check(bool(restored.get("ok", false)), "Strong initial state restores")
	if restored.get("ok", false):
		var again: RaceSimulation = restored["simulation"]
		check(again.cars[HUMAN_B].drift_tuning.stability_start_deg == STRONG_START_DEG, "restore keeps the Strong tuning")
	check(strong_sim.cars[HUMAN_B].drift_tuning.stability_start_deg == STRONG_START_DEG, "Strong seat gets the Strong onset")
	check(strong_sim.cars[HUMAN_B].drift_tuning.stability_floor_factor < plain_sim.cars[HUMAN_B].drift_tuning.stability_floor_factor, "Strong seat gets a lower floor")
	check(strong_sim.cars[HUMAN_A].drift_tuning.stability_start_deg == STANDARD_START_DEG, "other human keeps Standard")
	check(strong_sim.cars[AI].drift_tuning.stability_start_deg == STANDARD_START_DEG, "AI keeps Standard")
	check(strong_sim.cars[HUMAN_A].drift_tuning == strong_sim.cars[AI].drift_tuning, "Standard cars share the untouched stock tuning")
	check(strong_sim.cars[HUMAN_B].drift_tuning != strong_sim.cars[AI].drift_tuning, "Strong tuning is a separate object")


## Same scripted drift for both humans in two races that differ only in seat
## B's assist. Both drive the stock Comet recipe on the real race tuning; B
## starts 21 m behind A, beyond the 3.8 m contact range for the whole script,
## so any change in A would be a leak, not an interaction. AI are left out of
## this part because a planner legitimately reacts to a neighbour that moves
## differently; their isolation is the tuning and refusal checks above.
func _isolated_dynamics() -> void:
	var race_tuning := {HUMAN_A: _recipe_motor("comet"), HUMAN_B: _recipe_motor("comet")}
	var pair := [{"participant_id": HUMAN_A, "grid_slot": 0, "is_human": true}, {"participant_id": HUMAN_B, "grid_slot": 7, "is_human": true}]
	var strong_pair := pair.duplicate(true)
	strong_pair[1]["stability_assist"] = "strong"
	var standard := _drive(Simulation.build(progress, pair, race_tuning, options()))
	var strong := _drive(Simulation.build(progress, strong_pair, race_tuning, options()))
	check(not standard.is_empty() and not strong.is_empty(), "both scripted races run")
	if standard.is_empty() or strong.is_empty():
		return
	check(standard["contacts"] == 0 and strong["contacts"] == 0, "no car-to-car proximity in either race")
	check(float(standard["max_slip"][HUMAN_B]) > STRONG_START_DEG, "script reaches the Strong band (%.1f deg)" % float(standard["max_slip"][HUMAN_B]))
	check(standard["trace"][HUMAN_A] == strong["trace"][HUMAN_A], "seat A trajectory identical whatever seat B chose")
	check(standard["trace"][HUMAN_B] != strong["trace"][HUMAN_B], "seat B's own trajectory changes with Strong")
	check(float(strong["max_slip"][HUMAN_B]) < float(standard["max_slip"][HUMAN_B]),
		"Strong limits seat B's extreme slip (%.1f < %.1f deg)" % [float(strong["max_slip"][HUMAN_B]), float(standard["max_slip"][HUMAN_B])])


## The same two-human comparison on the Jolt backend, inside the real Riviera
## course scene of a RaceWorld. The scene's own cars are removed first, so only
## the two scripted humans share the physics world.
func _jolt_isolated_dynamics() -> void:
	var world := RACE.instantiate() as RaceWorld
	world.backend_mode = RaceWorld.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	await process_frame
	await process_frame
	check(world._initialized, "Jolt course scene initializes: " + world.setup_error)
	if not world._initialized:
		world.queue_free()
		return
	if world.simulation.jolt_backend != null:
		for item in world.simulation.jolt_backend.bodies.values():
			item.body.free()
		world.simulation.jolt_backend.shutdown()
		world.simulation.jolt_backend = null
	var runs := {}
	for assist: String in ["standard", "strong"]:
		var pair := [{"participant_id": HUMAN_A, "grid_slot": 0, "is_human": true}, {"participant_id": HUMAN_B, "grid_slot": 7, "is_human": true}]
		if assist == "strong":
			pair[1]["stability_assist"] = "strong"
		var built := Simulation.build(world.simulation.progress, pair, {HUMAN_A: _recipe_motor("comet"), HUMAN_B: _recipe_motor("comet")}, options(1, 4000))
		check(bool(built.get("ok", false)), "Jolt %s pair builds" % assist)
		if not bool(built.get("ok", false)):
			continue
		var sim: RaceSimulation = built["simulation"]
		check(bool(sim.attach_jolt_backend(world.get_world_3d()).get("ok", false)), "Jolt %s pair attaches" % assist)
		if sim.jolt_backend == null:
			continue
		sim.jolt_backend.install_bodies(world._course)
		await process_frame
		await physics_frame
		check(sim.jolt_backend.setup_error.is_empty(), "Jolt %s pair placed: %s" % [assist, sim.jolt_backend.setup_error])
		runs[assist] = _drive_jolt(sim)
		check(sim.cars[HUMAN_B].drift_tuning.stability_start_deg == (STRONG_START_DEG if assist == "strong" else STANDARD_START_DEG), "Jolt seat B runs %s tuning" % assist)
		for item in sim.jolt_backend.bodies.values():
			item.body.free()
		sim.jolt_backend.shutdown()
		await physics_frame
	world.queue_free()
	await process_frame
	if not runs.has("standard") or not runs.has("strong") or runs["standard"].is_empty() or runs["strong"].is_empty():
		check(false, "both Jolt scripted races run")
		return
	var standard: Dictionary = runs["standard"]
	var strong: Dictionary = runs["strong"]
	check(standard["contacts"] == 0 and strong["contacts"] == 0, "Jolt: no car-to-car proximity in either race")
	check(float(standard["max_slip"][HUMAN_B]) > STRONG_START_DEG, "Jolt script reaches the Strong band (%.1f deg)" % float(standard["max_slip"][HUMAN_B]))
	check(standard["trace"][HUMAN_A] == strong["trace"][HUMAN_A], "Jolt: seat A trajectory identical whatever seat B chose")
	check(standard["trace"][HUMAN_B] != strong["trace"][HUMAN_B], "Jolt: seat B's own trajectory changes with Strong")
	check(float(strong["max_slip"][HUMAN_B]) < float(standard["max_slip"][HUMAN_B]),
		"Jolt: Strong limits seat B's extreme slip (%.1f < %.1f deg)" % [float(strong["max_slip"][HUMAN_B]), float(standard["max_slip"][HUMAN_B])])


func _drive_jolt(sim: RaceSimulation) -> Dictionary:
	if sim.state.phase == State.Phase.GRID:
		sim.state.begin_countdown()
	var trace := {HUMAN_A: [], HUMAN_B: []}
	var max_slip := {HUMAN_A: 0.0, HUMAN_B: 0.0}
	var contacts := 0
	for tick in range(JOLT_RUN_UP_TICKS + JOLT_DRIFT_TICKS):
		var drifting := tick >= JOLT_RUN_UP_TICKS
		var handbrake := 1.0 if tick >= JOLT_RUN_UP_TICKS + 2 and tick <= JOLT_RUN_UP_TICKS + 5 else 0.0
		var drive := {"throttle": 1.0, "steer": 1.0 if drifting else 0.0, "brake": 0.0, "handbrake": handbrake}
		var result := sim._step_tick({HUMAN_A: drive, HUMAN_B: drive})
		if not bool(result.get("ok", false)):
			check(false, "Jolt scripted tick %d accepted: %s" % [tick, str(result)])
			return {}
		contacts += (sim.telemetry.back().get("proximity_pairs", []) as Array).size()
		for id: String in trace:
			trace[id].append([sim.jolt_backend.body_for(id).body.global_transform, sim.cars[id].distance_m, sim.cars[id].drift_phase])
			max_slip[id] = maxf(float(max_slip[id]), absf(sim.cars[id].car.slip_deg()))
	return {"trace": trace, "max_slip": max_slip, "contacts": contacts}


func _recipe_motor(p_name: String) -> ArcadeMotor.MotorTuning:
	var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % p_name))
	return RecipeTuning.from_handling(HandlingMapper.map_handling(recipe).handling)


func _drive(built: Dictionary) -> Dictionary:
	if not bool(built.get("ok", false)):
		return {}
	var sim: RaceSimulation = built["simulation"]
	if sim.state.phase == State.Phase.GRID:
		sim.state.begin_countdown()
	for id: String in sim.cars:
		sim.cars[id].car.velocity_m_s = Vector2(0.0, 25.0)
		sim.cars[id].previous_forward_speed_m_s = 25.0
	var trace := {HUMAN_A: [], HUMAN_B: []}
	var max_slip := {HUMAN_A: 0.0, HUMAN_B: 0.0}
	var contacts := 0
	for tick in range(TICKS):
		var handbrake := 1.0 if tick >= 2 and tick <= 5 else 0.0
		var drive := {"throttle": 1.0, "steer": 1.0, "brake": 0.0, "handbrake": handbrake}
		var result := sim._step_tick({HUMAN_A: drive, HUMAN_B: drive})
		if not bool(result.get("ok", false)):
			check(false, "scripted tick %d accepted: %s" % [tick, str(result)])
			return {}
		contacts += (sim.telemetry.back()["proximity_pairs"] as Array).size()
		for id: String in trace:
			var car: CarState = sim.cars[id].car
			trace[id].append([car.position_m, car.velocity_m_s, car.heading_rad, sim.cars[id].distance_m, sim.cars[id].drift_phase])
			max_slip[id] = maxf(float(max_slip[id]), absf(car.slip_deg()))
	return {"trace": trace, "max_slip": max_slip, "contacts": contacts}
