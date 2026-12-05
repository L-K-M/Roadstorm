extends SceneTree
## Exact uninstrumented runtime trace for the final production race files.
##
## This lab deliberately does not read or set any ranking diagnostic switch,
## override, trace buffer, or test-only field. It records only runtime state
## that exists in the production backend/simulation: the pre-tick ranking,
## executed commands, the committed Jolt result summary, invalid-world recovery
## witnesses, and the final race digest. run_validation.sh runs it once against
## the exact production stage and once against a baseline-only overlay, then
## compares the two JSON files byte for byte.

const RaceSimulation := preload("res://src/race/race_simulation.gd")
const MotionTick := preload("res://src/race/race_motion_tick.gd")
const ClassicPlanner := preload("res://src/race/classic_planner.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")

const SEED := 20261206
const CAR_COUNT := 6
const MAX_TICKS := 120
const INJECT_TICK := 30
const IDS := [
	"rankreuse.car_0", "rankreuse.car_1", "rankreuse.car_2",
	"rankreuse.car_3", "rankreuse.car_4", "rankreuse.car_5",
]
const RECIPES := ["sparrow", "comet", "slidewinder"]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var out_path := OS.get_environment("JOLT_RUNTIME_TRACE_OUT")
	if out_path.is_empty():
		printerr("JOLT_RUNTIME_TRACE_FAIL missing JOLT_RUNTIME_TRACE_OUT")
		quit(2)
		return
	var course := _build_course()
	if not bool(course.get("ok", false)):
		printerr("JOLT_RUNTIME_TRACE_FAIL course: ", str(course.get("error", "")))
		quit(1)
		return
	var scene: Baker.SceneDescription = course["scene"]
	var built := _build_sim(scene.progress)
	if not bool(built.get("ok", false)):
		printerr("JOLT_RUNTIME_TRACE_FAIL sim: ", str(built.get("error", "")))
		quit(1)
		return
	var sim: RaceSimulation = built["simulation"]
	var world := _make_world(scene)
	if not bool(world.get("ok", false)):
		printerr("JOLT_RUNTIME_TRACE_FAIL world: ", str(world.get("error", "")))
		quit(1)
		return
	var attached: Dictionary = sim.attach_jolt_backend(world["world"])
	if not bool(attached.get("ok", false)):
		printerr("JOLT_RUNTIME_TRACE_FAIL attach: ", str(attached.get("error", "")))
		quit(1)
		return
	var backend: RaceJoltBackend = attached["backend"]
	backend.install_bodies(world["host"])
	await process_frame
	await physics_frame
	await physics_frame
	await physics_frame
	if not backend.setup_error.is_empty():
		backend.shutdown()
		world["viewport"].queue_free()
		await process_frame
		printerr("JOLT_RUNTIME_TRACE_FAIL placement: ", backend.setup_error)
		quit(1)
		return
	var started: Dictionary = sim.state.begin_countdown()
	if not bool(started.get("ok", false)):
		backend.shutdown()
		world["viewport"].queue_free()
		await process_frame
		printerr("JOLT_RUNTIME_TRACE_FAIL countdown: ", str(started.get("error", "")))
		quit(1)
		return

	var trace: Array = []
	for tick in range(MAX_TICKS):
		if sim.state.is_finished:
			break
		var ranking: Array = sim.state.ranking()
		if tick == INJECT_TICK:
			_inject_off_route(backend, IDS[2])
		var result: Dictionary = sim._step_tick(_overrides(tick))
		if not bool(result.get("ok", false)):
			backend.shutdown()
			world["viewport"].queue_free()
			await process_frame
			printerr("JOLT_RUNTIME_TRACE_FAIL tick ", tick, ": ", str(result.get("error", "")))
			quit(1)
			return
		trace.append({
			"tick": tick,
			"ranking": ranking.duplicate(),
			"commands": _commands_at(sim, ranking),
			"invalid_recoveries": (backend.last_invalid_world_recoveries as Array).duplicate(),
			"result": _result_summary(backend.last_result),
		})
	var final_digest: String = RaceSimulation.digest({
		"results": sim.state.results(),
		"telemetry": sim.telemetry,
		"initial": sim._initial,
		"capped": false,
	})
	var payload := {
		"schema": "roadstorm.jolt_ranking_reuse.runtime_trace.v1",
		"engine": Engine.get_version_info().get("string", ""),
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"trace": trace,
		"invalid_world_recoveries": backend.invalid_world_recoveries,
		"final_digest": final_digest,
	}
	var encoded := JSON.stringify(payload, "", true, true)
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		printerr("JOLT_RUNTIME_TRACE_FAIL open: ", out_path)
		backend.shutdown()
		world["viewport"].queue_free()
		await process_frame
		quit(1)
		return
	file.store_string(encoded)
	file.close()
	backend.shutdown()
	world["viewport"].queue_free()
	await process_frame
	print("JOLT_RUNTIME_TRACE_SUMMARY ", JSON.stringify({
		"ok": true,
		"ticks": trace.size(),
		"invalid_world_recoveries": backend.invalid_world_recoveries,
		"final_digest": final_digest,
		"out": out_path,
	}))
	quit(0)


func _build_course() -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(
		FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "course_parse"}
	var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "course_sample"}
	var framed: Dictionary = RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return {"ok": false, "error": "course_frames"}
	var baked: Dictionary = Baker.bake(framed["frame_table"], {
		"strip": {"max_segments_per_chunk": 1024},
		"progress": {
			"grid_columns": 3,
			"grid_rows": 2,
			"grid_column_spacing_m": 2.5,
			"grid_row_spacing_m": 3.0,
			"grid_max_slots": 6,
		},
	})
	if not bool(baked.get("ok", false)):
		return {"ok": false, "error": "course_bake:" + str(baked.get("error", ""))}
	return {"ok": true, "scene": baked["scene"]}


func _load_tuning() -> Dictionary:
	var by_recipe := {}
	for recipe_id: String in RECIPES:
		var recipe: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % recipe_id))
		if typeof(recipe) != TYPE_DICTIONARY:
			return {"ok": false, "error": "invalid recipe " + recipe_id}
		var handling: Dictionary = recipe["handling"]
		var curve: Array = []
		for point: Dictionary in handling["acceleration_curve"]:
			curve.append(ArcadeMotor.SpeedAccelerationPoint.make(
				float(point["speed_m_s"]), float(point["acceleration_m_s2"])))
		by_recipe[recipe_id] = ArcadeMotor.MotorTuning.make(curve,
			float(handling["braking_acceleration_m_s2"]), float(handling["drag"]["aerodynamic"]),
			float(handling["drag"]["rolling"]), float(handling["yaw_gain"]["grip"]),
			float(handling["max_yaw_rate_rad_s"]), float(handling["lateral_damping"]["grip_per_s"]),
			float(handling["reverse_trigger_speed_m_s"]), float(handling["reverse_hold_time_s"]),
			float(handling["reverse_acceleration_m_s2"]), float(handling["reverse_top_speed_m_s"]),
			float(handling["yaw_gain"]["drift"]), float(handling["lateral_damping"]["drift_per_s"]))
	var tuning := {}
	for slot in range(CAR_COUNT):
		tuning[IDS[slot]] = by_recipe[RECIPES[slot % RECIPES.size()]]
	return {"ok": true, "tuning": tuning}


func _build_sim(progress) -> Dictionary:
	var loaded := _load_tuning()
	if not bool(loaded.get("ok", false)):
		return loaded
	var participants: Array = []
	for slot in range(CAR_COUNT):
		participants.append({
			"participant_id": IDS[slot],
			"display_name": IDS[slot],
			"is_human": false,
			"grid_slot": slot,
		})
	return RaceSimulation.build(progress, participants, loaded["tuning"], {
		"seed": SEED,
		"laps": 1,
		"max_ticks": 1000,
		"tick_rate_hz": 60.0,
		"countdown_seconds": 0.0,
		"difficulty": "racer",
		"safety_cap_seconds": 600.0,
	})


func _make_world(scene: Baker.SceneDescription) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.name = "RankingReuseRuntimeViewport"
	viewport.world_3d = World3D.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var host := Node3D.new()
	host.name = "RankingReuseRuntimeHost"
	host.set_physics_process(false)
	host.set_process(false)
	viewport.add_child(host)
	var built: Dictionary = Instance.instantiate(scene)
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "course_instantiate:" + str(built.get("error", ""))}
	host.add_child(built["root"])
	for node: Node in built["root"].find_children("*", "StaticBody3D", true, false):
		(node as StaticBody3D).collision_layer = 1
	return {"ok": true, "viewport": viewport, "host": host, "world": host.get_world_3d()}


func _inject_off_route(backend: RaceJoltBackend, id: String) -> void:
	var item: RaceJoltBackend.CarBody = backend.body_for(id)
	var pose := item.body.global_transform
	pose.origin = pose.origin + Vector3(0.0, 80.0, 0.0)
	item.body.global_transform = pose
	item.projection_valid = false


func _overrides(tick: int) -> Dictionary:
	var out := {}
	for slot in range(CAR_COUNT):
		var throttle := 1.0
		match slot:
			0: throttle = 0.35
			1: throttle = 0.6
			2: throttle = 0.8
			3: throttle = 1.0
			4: throttle = 0.5
			5: throttle = 1.0
		out[IDS[slot]] = {"steer": 0.0, "throttle": throttle, "brake": 0.0, "handbrake": 0.0}
	return out


func _commands_at(sim: RaceSimulation, order: Array) -> Array:
	var out: Array = []
	for id: String in order:
		var command = sim.cars[id].executed_command
		out.append([id, command.steer, command.throttle, command.brake, command.handbrake])
	return out


func _result_summary(result: MotionTick.Result) -> Dictionary:
	if result == null:
		return {}
	var segment_count := 0
	for car_result: MotionTick.CarResult in result.cars:
		segment_count += car_result.ordered_segments.size()
	return {
		"ok": result.ok,
		"status": result.status,
		"segments": segment_count,
		"walls": result.wall_witnesses.size(),
		"pairs": result.pair_witnesses.size(),
		"probe_calls": result.probe_calls,
		"probe_faults": result.probe_faults,
		"discrepancy_m": result.prediction_commit_discrepancy_m,
	}