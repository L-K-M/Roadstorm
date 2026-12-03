extends RefCounted
## Per-tick cost of the existing kinematic `RaceSimulation` for eight cars on
## Riviera, as the comparison point for the race-backend decision.
##
## Measurement only. The setup mirrors `RaceWorld._initialize()` at this
## revision: Riviera sampled at 8 m, gates every 80 m, the three starter
## recipes, eight participants and the same build options. Ticks are advanced
## the way `RaceWorld._physics_process()` advances them, one
## `_step_tick()` call per 60 Hz tick after `begin_countdown()`. Two
## differences are deliberate and reported: no human command override is
## supplied (the planner drives all eight cars, the costlier case), and slot 0
## uses the sparrow starter recipe instead of a catalog-mapped selection.

const RoadSource := preload("res://src/course/road_source.gd")
const ArcSampler := preload("res://src/course/road_arc_sampler.gd")
const TransportFrame := preload("res://src/course/road_transport_frame.gd")
const Progress := preload("res://src/course/course_progress.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const RECIPES := ["sparrow", "comet", "slidewinder"]
const HUMAN_ID := "sparrow.human"


static func prepare(spacing_m: float) -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "Riviera parse refused"}
	var sampled: Dictionary = ArcSampler.build_uniform_table(parsed.document, spacing_m)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "Riviera sampling refused"}
	var frames: Dictionary = TransportFrame.build_closed_frame_table(sampled.table)
	if not bool(frames.get("ok", false)):
		return {"ok": false, "error": "Riviera frame table refused"}
	var table = frames.frame_table
	var built := Progress.build_progress(table, _progress_options(table))
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "Riviera progress refused: " + str(built.get("error", ""))}
	var tuning := _load_tuning()
	if tuning.is_empty():
		return {"ok": false, "error": "starter recipe load refused"}
	var participants: Array = []
	var tuning_by_id: Dictionary = {}
	for slot in range(8):
		var is_human := slot == 0
		var recipe_name: String = "sparrow" if is_human else RECIPES[slot % RECIPES.size()]
		var id := HUMAN_ID if is_human else "%s.ai%d" % [recipe_name, (slot - 1) / RECIPES.size() + 1]
		participants.append({"participant_id": id, "display_name": id, "is_human": is_human, "grid_slot": slot})
		tuning_by_id[id] = tuning[recipe_name]
	return {"ok": true, "progress": built.progress, "participants": participants, "tuning": tuning_by_id, "frame_count": table.frame_count}


static func build_sim(prepared: Dictionary, max_ticks: int) -> Dictionary:
	return Simulation.build(prepared.progress, prepared.participants, prepared.tuning, {
		"seed": 20261203, "laps": 1, "tick_rate_hz": 60.0, "countdown_seconds": 3.0,
		"difficulty": "rookie", "standard_deadline_seconds": 180.0,
		"safety_cap_seconds": 300.0, "max_ticks": max_ticks,
	})


## Steps one fresh simulation tick by tick and times every `_step_tick()`.
static func run_timed(prepared: Dictionary, max_ticks: int) -> Dictionary:
	var built := build_sim(prepared, max_ticks)
	if not bool(built.get("ok", false)):
		return {"pass": false, "failure": "RaceSimulation build refused: " + str(built.get("error", ""))}
	var sim = built.simulation
	var started: Dictionary = sim.state.begin_countdown()
	if not bool(started.get("ok", false)):
		return {"pass": false, "failure": "countdown refused"}
	var countdown_us: Array = []
	var running_us: Array = []
	var replan_us: Array = []
	var steady_us: Array = []
	var failure := ""
	while not sim.state.is_finished and sim._logical_ticks() < max_ticks:
		var running: bool = sim.state.phase == Simulation.RaceState.Phase.RUNNING
		var replan: bool = running and sim.state.race_ticks % Simulation.ClassicPlanner.PERIOD_TICKS == 0
		var t0 := Time.get_ticks_usec()
		var step: Dictionary = sim._step_tick({})
		var elapsed := Time.get_ticks_usec() - t0
		if not bool(step.get("ok", false)):
			failure = "tick refused: " + str(step.get("error", ""))
			break
		if running:
			running_us.append(elapsed)
			if replan:
				replan_us.append(elapsed)
			else:
				steady_us.append(elapsed)
		else:
			countdown_us.append(elapsed)
	var result: Dictionary = sim._result(not sim.state.is_finished)
	return {
		"pass": failure.is_empty(), "failure": failure,
		"finished": sim.state.is_finished, "capped": bool(result.capped),
		"logical_ticks": sim._logical_ticks(), "race_ticks": sim.state.race_ticks,
		"finish_count": result.finish_count, "dnf_count": result.dnf_count,
		"digest": result.digest,
		"countdown_us": countdown_us, "running_us": running_us,
		"replan_us": replan_us, "steady_us": steady_us,
	}


## Production `run()` on a fresh simulation; its digest must equal the timed
## tick-by-tick loop, so the loop is the production tick sequence.
static func run_reference(prepared: Dictionary, max_ticks: int) -> Dictionary:
	var built := build_sim(prepared, max_ticks)
	if not bool(built.get("ok", false)):
		return {"pass": false, "failure": "RaceSimulation build refused"}
	var t0 := Time.get_ticks_msec()
	var result: Dictionary = built.simulation.run()
	return {"pass": bool(result.get("ok", false)), "digest": str(result.get("digest", "")), "wall_ms": Time.get_ticks_msec() - t0}


static func _progress_options(frame_table) -> Dictionary:
	var stations: Array[float] = [0.0]
	var station := 80.0
	var total := float(frame_table.total_length_m)
	while station < total - 80.0:
		stations.append(station)
		station += 80.0
	if total - stations[-1] > 100.0:
		stations.append((stations[-1] + total) * 0.5)
	stations.append(total)
	return {Progress.OPTION_GATE_STATIONS_M: stations}


static func _load_tuning() -> Dictionary:
	var tuning := {}
	for recipe_name in RECIPES:
		var recipe: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % recipe_name))
		if typeof(recipe) != TYPE_DICTIONARY or not recipe.has("handling"):
			return {}
		var h: Dictionary = recipe["handling"]
		var curve: Array = []
		for point in h["acceleration_curve"]:
			curve.append(ArcadeMotor.SpeedAccelerationPoint.make(float(point["speed_m_s"]), float(point["acceleration_m_s2"])))
		tuning[recipe_name] = ArcadeMotor.MotorTuning.make(curve,
			float(h["braking_acceleration_m_s2"]), float(h["drag"]["aerodynamic"]), float(h["drag"]["rolling"]),
			float(h["yaw_gain"]["grip"]), float(h["max_yaw_rate_rad_s"]), float(h["lateral_damping"]["grip_per_s"]),
			float(h["reverse_trigger_speed_m_s"]), float(h["reverse_hold_time_s"]), float(h["reverse_acceleration_m_s2"]),
			float(h["reverse_top_speed_m_s"]), float(h["yaw_gain"]["drift"]), float(h["lateral_damping"]["drift_per_s"]))
	return tuning
