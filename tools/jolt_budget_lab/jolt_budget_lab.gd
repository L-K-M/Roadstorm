extends SceneTree
## Eight-car Jolt race budget lab on the real RaceWorld scene.
##
## One process runs one course: the race scene opts into the Jolt backend, the
## countdown runs, then a fixed number of sequential running ticks are driven
## through `RaceWorld.advance_fixed_tick()` with the scripted human command of
## the race backend runtime lab. Every tick is timed. With `--profile` the lab
## attaches the development RaceTickProfiler, when the source provides it, and
## reports per-phase statistics for the backend step.
##
## A trace hash covers every car's committed pose, route state, commands and
## recoveries on every tick, plus a final digest of race results and retained
## telemetry. Timing never enters the trace, so profiled, unprofiled, baseline
## and candidate runs of the same source behavior must report the same hash.
##
## Usage (headless, fixed 60 FPS):
##   --script res://tools/jolt_budget_lab/jolt_budget_lab.gd -- \
##     [--course=course.riviera_run] [--ticks=1500] [--profile] \
##     [--trace-out=/absolute/trace.jsonl] [--label=name]

const RACE_PATH := "res://scenes/race.tscn"
const PROFILER_PATH := "res://src/race/race_tick_profiler.gd"
const WorldScript := preload("res://src/presentation/race_world.gd")
const FlowScene := preload("res://src/presentation/flow_scene.gd")
const Simulation := preload("res://src/race/race_simulation.gd")

const DEFAULT_COURSE := "course.riviera_run"
const DEFAULT_TICKS := 1500
const COUNTDOWN_TICKS := 181
const P99_BUDGET_MS := 4.0
# Share of slowest backend ticks whose phase composition is reported.
const TAIL_FRACTION := 0.05

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		printerr("JOLT_BUDGET_FAIL ", label)


func _options() -> Dictionary:
	var options := {"course": DEFAULT_COURSE, "ticks": DEFAULT_TICKS, "profile": false,
		"trace_out": "", "label": ""}
	for raw in OS.get_cmdline_user_args():
		var argument := str(raw)
		if argument == "--profile":
			options["profile"] = true
		elif argument.begins_with("--course="):
			options["course"] = argument.trim_prefix("--course=")
		elif argument.begins_with("--ticks="):
			options["ticks"] = int(argument.trim_prefix("--ticks="))
		elif argument.begins_with("--trace-out="):
			options["trace_out"] = argument.trim_prefix("--trace-out=")
		elif argument.begins_with("--label="):
			options["label"] = argument.trim_prefix("--label=")
		else:
			options["error"] = "unknown argument " + argument
	if int(options["ticks"]) < 1:
		options["error"] = "--ticks must be positive"
	return options


# The race backend runtime lab's scripted human: full throttle with fixed
# steering windows that reach walls and off-road recovery on Riviera.
static func _human_command(p_tick: int) -> DriverCommand:
	var steer := 0.0
	var throttle := 1.0
	if p_tick >= 240 and p_tick < 360:
		steer = 1.0
	elif p_tick >= 720 and p_tick < 960:
		steer = 1.0
	elif p_tick >= 960 and p_tick < 1020:
		steer = -1.0
		throttle = 0.7
	elif p_tick >= 1020:
		throttle = 0.8
	return DriverCommand.create(steer, throttle)


func _run() -> void:
	var options := _options()
	if options.has("error"):
		_check(false, str(options["error"]))
		_finish({})
		return
	FlowScene.selected_course_id = str(options["course"])
	var world := load(RACE_PATH).instantiate() as WorldScript
	world.backend_mode = WorldScript.BackendMode.JOLT
	root.add_child(world)
	world.set_physics_process(false)
	await process_frame
	await physics_frame
	await physics_frame
	var backend = world.simulation.jolt_backend if world.simulation != null else null
	var setup_ok: bool = world._initialized and backend != null and backend.setup_error.is_empty()
	_check(setup_ok, "Jolt race scene initialized on %s: %s %s" % [options["course"], world.setup_error,
		backend.setup_error if backend != null else "no backend"])
	if not setup_ok:
		_shutdown(world)
		_finish({"course": options["course"]})
		return
	var sim = world.simulation
	_check(sim.cars.size() == 8, "eight racers")
	for _i in range(COUNTDOWN_TICKS):
		world.advance_fixed_tick()
	_check(sim.state.phase == Simulation.RaceState.Phase.RUNNING, "countdown reached running")

	var profiler: RefCounted = null
	var profiler_script: Script = null
	if bool(options["profile"]):
		if not ResourceLoader.exists(PROFILER_PATH) or not backend.has_method("set_tick_profiler"):
			_check(false, "--profile requires the development tick profiler in this source")
			_shutdown(world)
			_finish({"course": options["course"]})
			return
		profiler_script = load(PROFILER_PATH)
		profiler = profiler_script.new()
		backend.set_tick_profiler(profiler)

	var trace_file: FileAccess = null
	if not str(options["trace_out"]).is_empty():
		trace_file = FileAccess.open(str(options["trace_out"]), FileAccess.WRITE)
		_check(trace_file != null, "trace output opens")
	var trace_hash := HashingContext.new()
	trace_hash.start(HashingContext.HASH_SHA256)
	var ids: Array = sim.cars.keys()
	ids.sort()
	var durations_us := PackedInt64Array()
	var stopped := ""
	var requested := int(options["ticks"])
	for tick in range(requested):
		if sim.state.is_finished:
			stopped = "race finished at running tick %d" % tick
			break
		var before_ticks: int = sim.state.race_ticks
		var command := _human_command(tick)
		var started_us := Time.get_ticks_usec()
		world.advance_fixed_tick(command)
		durations_us.append(Time.get_ticks_usec() - started_us)
		if not world.last_step_error.is_empty():
			stopped = "tick %d: %s" % [tick, world.last_step_error]
			break
		if sim.state.race_ticks != before_ticks + 1:
			stopped = "tick %d did not advance the race clock" % tick
			break
		var line := JSON.stringify(_trace_record(sim, backend, ids), "", true, true)
		trace_hash.update(line.to_utf8_buffer())
		if trace_file != null:
			trace_file.store_line(line)
	if profiler != null:
		backend.set_tick_profiler(null)
	_check(stopped.is_empty(), "all requested running ticks completed: " + stopped)
	var final_digest: String = Simulation.digest({"results": sim.state.results(),
		"telemetry": sim.telemetry, "initial": sim._initial})
	trace_hash.update(final_digest.to_utf8_buffer())
	if trace_file != null:
		trace_file.store_line(JSON.stringify({"final_digest": final_digest}))
		trace_file.close()
	var active := 0
	var minimum_distance := INF
	var recoveries := 0
	for id in ids:
		if sim.state.participant(id).status == Simulation.RaceState.ParticipantStatus.ACTIVE:
			active += 1
		minimum_distance = minf(minimum_distance, sim.cars[id].distance_m)
		recoveries += int(sim.cars[id].recovery_count)
	_check(active == 8, "eight racers remain active")
	var summary := {
		"label": options["label"], "course": options["course"], "profiled": profiler != null,
		"ticks": durations_us.size(), "trace_sha256": trace_hash.finish().hex_encode(),
		"final_digest": final_digest, "invalid_world_recoveries": backend.invalid_world_recoveries,
		"rules_recoveries": recoveries, "minimum_distance_m": minimum_distance,
		"advance_ms": _stats_ms(durations_us), "budget_ms": P99_BUDGET_MS,
	}
	if profiler != null:
		summary["backend"] = _profile_summary(profiler, profiler_script)
		# Running ticks map one to one onto profiled backend steps, so the
		# advance durations can be split by whether planners ran that tick.
		var replans: PackedByteArray = profiler.replan_flags()
		if replans.size() == durations_us.size():
			var steady := PackedInt64Array()
			for index in range(durations_us.size()):
				if replans[index] == 0:
					steady.append(durations_us[index])
			summary["advance_without_replan_ms"] = _stats_ms(steady)
	_shutdown(world)
	await process_frame
	await process_frame
	_finish(summary)


func _trace_record(sim, backend, ids: Array) -> Dictionary:
	var cars := []
	for id in ids:
		var runtime = sim.cars[id]
		var participant = sim.state.participant(id)
		var origin: Vector3 = backend.body_for(id).body.global_position
		var forward: Vector3 = -backend.body_for(id).body.global_basis.z
		cars.append([id, origin.x, origin.y, origin.z, atan2(forward.x, -forward.z),
			runtime.distance_m, runtime.station_m, runtime.lateral_m, runtime.car.speed_m_s(),
			runtime.car.grounded, runtime.recovery_count, participant.lap_index, participant.next_gate_index,
			runtime.executed_command.steer, runtime.executed_command.throttle,
			runtime.executed_command.brake, runtime.executed_command.handbrake])
	return {"tick": sim.state.race_ticks, "cars": cars,
		"invalid": (backend.last_invalid_world_recoveries as Array).duplicate(),
		"ranking": sim.state.ranking()}


static func _percentile(sorted_values: PackedInt64Array, q: float) -> int:
	if sorted_values.is_empty():
		return 0
	return sorted_values[clampi(int(ceil(sorted_values.size() * q)) - 1, 0, sorted_values.size() - 1)]


static func _stats_ms(values: PackedInt64Array) -> Dictionary:
	var sorted_values := values.duplicate()
	sorted_values.sort()
	var total := 0
	for value in values:
		total += value
	var count := maxi(1, values.size())
	return {"mean": float(total) / count / 1000.0, "p50": _percentile(sorted_values, 0.5) / 1000.0,
		"p95": _percentile(sorted_values, 0.95) / 1000.0, "p99": _percentile(sorted_values, 0.99) / 1000.0,
		"max": (sorted_values[-1] if not sorted_values.is_empty() else 0) / 1000.0}


func _profile_summary(profiler, profiler_script: Script) -> Dictionary:
	var totals: PackedInt64Array = profiler.totals_us()
	var replans: PackedByteArray = profiler.replan_flags()
	var order: Array[int] = []
	for index in range(totals.size()):
		order.append(index)
	order.sort_custom(func(a: int, b: int) -> bool: return totals[a] > totals[b] or (totals[a] == totals[b] and a < b))
	var tail_count := maxi(1, int(ceil(totals.size() * TAIL_FRACTION)))
	var replan_count := 0
	var tail_replans := 0
	for index in range(totals.size()):
		replan_count += replans[index]
	for rank in range(tail_count):
		tail_replans += replans[order[rank]]
	var phases := {}
	for phase in range(int(profiler_script.PHASE_COUNT)):
		var samples: PackedInt64Array = profiler.phase_samples_us(phase)
		var tail_total := 0
		for rank in range(tail_count):
			tail_total += samples[order[rank]]
		var replan_total := 0
		for index in range(samples.size()):
			if replans[index] == 1:
				replan_total += samples[index]
		var stats := _stats_ms(samples)
		stats["tail_mean"] = float(tail_total) / tail_count / 1000.0
		stats["replan_mean"] = float(replan_total) / maxi(1, replan_count) / 1000.0
		phases[profiler_script.phase_name(phase)] = stats
	var steady_totals := PackedInt64Array()
	for index in range(totals.size()):
		if replans[index] == 0:
			steady_totals.append(totals[index])
	return {"ticks": totals.size(), "replan_ticks": replan_count, "tail_ticks": tail_count,
		"tail_replan_ticks": tail_replans, "total_ms": _stats_ms(totals),
		"total_without_replan_ms": _stats_ms(steady_totals), "phases_ms": phases}


func _shutdown(world: WorldScript) -> void:
	if world == null:
		return
	if world.simulation != null and world.simulation.jolt_backend != null:
		world.simulation.jolt_backend.shutdown()
		world.simulation.jolt_backend = null
	world.simulation = null
	if is_instance_valid(world.camera_rig):
		world.camera_rig.clear_target()
	world.queue_free()


func _finish(summary: Dictionary) -> void:
	summary["checks"] = _checks
	summary["failed"] = _failures.size()
	summary["pass"] = _failures.is_empty()
	summary["performance_claim"] = false
	print("JOLT_BUDGET_SUMMARY ", JSON.stringify(summary))
	quit(0 if _failures.is_empty() else 1)
