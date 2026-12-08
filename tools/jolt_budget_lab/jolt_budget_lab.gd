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
## `--attribute-world` drives the running ticks through a step-by-step replica
## of RaceWorld.advance_fixed_tick() and times each part; see
## `_attributed_tick()`. It is a measurement aid, not the production path.
##
## Usage (headless, fixed 60 FPS):
##   --script res://tools/jolt_budget_lab/jolt_budget_lab.gd -- \
##     [--course=course.riviera_run] [--ticks=1500] [--profile] \
##     [--attribute-world] [--trace-out=/absolute/trace.jsonl] [--label=name]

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
# CarCarResolver defaults used by the diagnostic tick classification below.
const SPECULATIVE_MARGIN_M := 0.1
# RaceWorld members the attribution replica calls. A missing one means
# race_world.gd changed and the replica must be updated before use.
const WORLD_METHODS := ["_command_record", "_snapshot_poses", "_snap_recovered_poses",
	"_advance_spectacles", "_refresh_cosmetic_event_view", "_sync_cosmetic_event_poses",
	"_consume_committed_cosmetic_impacts", "_sync_cosmetic_recovery_state", "_update_minimap",
	"_update_audio_from_simulation", "_sync_cosmetic_damage_transforms", "_drift_cue",
	"_speed_unit", "_update_status", "_update_local_status", "_update_ghost",
	"_advance_cosmetic_damage"]
# Attribution segments in execution order.
const WORLD_SEGMENTS := ["guard", "inputs", "backend_step", "pose_copy", "pose_snapshot",
	"pose_recovery_snap", "spectacles", "cosmetic", "minimap", "audio", "present_cars",
	"present_camera", "present_hud", "present_status", "present_ghost_cosmetic"]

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
		"trace_out": "", "label": "", "attribute_world": false}
	for raw in OS.get_cmdline_user_args():
		var argument := str(raw)
		if argument == "--profile":
			options["profile"] = true
		elif argument == "--attribute-world":
			options["attribute_world"] = true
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
	if bool(options["attribute_world"]):
		var missing: Array[String] = []
		for method in WORLD_METHODS:
			if not world.has_method(method):
				missing.append(method)
		_check(missing.is_empty() and world._local_controls == null and world._local_view == null,
			"attribution replica matches this RaceWorld: missing %s" % [missing])
		if not missing.is_empty():
			_shutdown(world)
			_finish({"course": options["course"]})
			return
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
	# Per running tick: resolver contacts (0/1) and whether any enabled car
	# pair was a resolver candidate (see _tick_classes()).
	var contact_ticks := PackedByteArray()
	var candidate_ticks := PackedByteArray()
	var segments_us: Array[PackedInt64Array] = []
	for _segment in WORLD_SEGMENTS:
		segments_us.append(PackedInt64Array())
	var stopped := ""
	var requested := int(options["ticks"])
	for tick in range(requested):
		if sim.state.is_finished:
			stopped = "race finished at running tick %d" % tick
			break
		var before_ticks: int = sim.state.race_ticks
		var command := _human_command(tick)
		var started_us := Time.get_ticks_usec()
		if bool(options["attribute_world"]):
			_attributed_tick(world, command, segments_us)
		else:
			world.advance_fixed_tick(command)
		durations_us.append(Time.get_ticks_usec() - started_us)
		if not world.last_step_error.is_empty():
			stopped = "tick %d: %s" % [tick, world.last_step_error]
			break
		if sim.state.race_ticks != before_ticks + 1:
			stopped = "tick %d did not advance the race clock" % tick
			break
		if profiler != null:
			var classes := _tick_classes(backend)
			contact_ticks.append(classes[0])
			candidate_ticks.append(classes[1])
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
		"attribute_world": bool(options["attribute_world"]),
		"ticks": durations_us.size(), "trace_sha256": trace_hash.finish().hex_encode(),
		"final_digest": final_digest, "invalid_world_recoveries": backend.invalid_world_recoveries,
		"rules_recoveries": recoveries, "minimum_distance_m": minimum_distance,
		"advance_ms": _stats_ms(durations_us), "budget_ms": P99_BUDGET_MS,
	}
	if bool(options["attribute_world"]):
		var world_segments := {}
		for index in range(WORLD_SEGMENTS.size()):
			world_segments[WORLD_SEGMENTS[index]] = _stats_ms(segments_us[index])
		summary["world_segments_ms"] = world_segments
	if profiler != null:
		summary["backend"] = _profile_summary(profiler, profiler_script)
		if profiler.has_method("replan_counts"):
			var histogram := {}
			for count in profiler.replan_counts():
				histogram[str(count)] = int(histogram.get(str(count), 0)) + 1
			summary["replans_per_tick"] = histogram
		if profiler.has_method("resubmission_kinds"):
			var kinds := {}
			var status_names: Array = Simulation.JoltBackend.MotionTick.Status.keys()
			var raw_kinds: Dictionary = profiler.resubmission_kinds()
			for key in raw_kinds:
				var parts := str(key).split(":")
				kinds[status_names[int(parts[0])].to_lower() + ":" + parts[1]] = raw_kinds[key]
			summary["resubmissions"] = kinds
		summary["tick_classes"] = _class_summary(profiler, profiler_script, durations_us, contact_ticks, candidate_ticks)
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


# [contact, candidate] for the committed tick: contact when the resolver
# reported a contact, candidate when some enabled pair passed either of the
# resolver's cheap bounding-circle rejections (swept start poses, or the
# proposed end poses at overlapping heights). Diagnostic only.
static func _tick_classes(backend) -> PackedByteArray:
	var classes := PackedByteArray([0, 0])
	var result = backend.last_result
	if result == null or result.resolver_result == null:
		return classes
	classes[0] = 1 if not result.resolver_result.contacts.is_empty() else 0
	var outcomes: Array = result.resolver_result.outcomes
	for i in range(outcomes.size()):
		var a = outcomes[i]
		var car_a = result.car_for(a.id)
		if car_a == null or not car_a.contact_enabled:
			continue
		for j in range(i + 1, outcomes.size()):
			var b = outcomes[j]
			var car_b = result.car_for(b.id)
			if car_b == null or not car_b.contact_enabled:
				continue
			var reach := _reach(a.hull_size_m) + _reach(b.hull_size_m)
			var gap := Vector2(b.start_origin_m.x - a.start_origin_m.x, b.start_origin_m.z - a.start_origin_m.z)
			var rel := Vector2(b.proposed_displacement_m.x - a.proposed_displacement_m.x,
				b.proposed_displacement_m.z - a.proposed_displacement_m.z)
			if gap.length() <= reach + rel.length() + SPECULATIVE_MARGIN_M:
				classes[1] = 1
				return classes
			var end_a: Vector3 = a.start_origin_m + a.proposed_displacement_m
			var end_b: Vector3 = b.start_origin_m + b.proposed_displacement_m
			if absf(end_b.y - end_a.y) < 0.5 * (a.hull_size_m.y + b.hull_size_m.y) \
					and Vector2(end_b.x - end_a.x, end_b.z - end_a.z).length() < reach:
				classes[1] = 1
				return classes
	return classes


static func _reach(hull: Vector3) -> float:
	return Vector2(hull.x * 0.5, hull.z * 0.5).length()


# Whole-tick and pair-resolver statistics by tick class, plus the classes of
# the 1% slowest ticks (the ticks at and above p99).
func _class_summary(profiler, profiler_script: Script, durations_us: PackedInt64Array,
		contacts: PackedByteArray, candidates: PackedByteArray) -> Dictionary:
	if contacts.size() != durations_us.size():
		return {}
	var pair_phase := -1
	var retry_phase := -1
	for phase in range(int(profiler_script.PHASE_COUNT)):
		if profiler_script.phase_name(phase) == "pair_resolver":
			pair_phase = phase
		elif profiler_script.phase_name(phase) == "retry":
			retry_phase = phase
	var pair: PackedInt64Array = profiler.phase_samples_us(pair_phase)
	var retry: PackedInt64Array = profiler.phase_samples_us(retry_phase)
	var replans: PackedByteArray = profiler.replan_counts() if profiler.has_method("replan_counts") \
		else profiler.replan_flags()
	var resubmitted: PackedByteArray = profiler.resubmission_counts() if profiler.has_method("resubmission_counts") \
		else PackedByteArray()
	var groups := {"contact": PackedInt64Array(), "candidate_no_contact": PackedInt64Array(),
		"no_candidate": PackedInt64Array()}
	var pair_groups := {"contact": PackedInt64Array(), "candidate_no_contact": PackedInt64Array(),
		"no_candidate": PackedInt64Array()}
	for index in range(durations_us.size()):
		var key := "contact" if contacts[index] == 1 else ("candidate_no_contact" if candidates[index] == 1 else "no_candidate")
		groups[key].append(durations_us[index])
		pair_groups[key].append(pair[index])
	var order: Array[int] = []
	for index in range(durations_us.size()):
		order.append(index)
	order.sort_custom(func(a: int, b: int) -> bool: return durations_us[a] > durations_us[b] or (durations_us[a] == durations_us[b] and a < b))
	var slow_count := maxi(1, durations_us.size() - int(ceil(durations_us.size() * 0.99)) + 1)
	var slow := {"ticks": slow_count, "contact": 0, "candidate_no_contact": 0, "resubmitted": 0,
		"retry_phase_us": 0, "planners": 0}
	for rank in range(slow_count):
		var index := order[rank]
		if contacts[index] == 1:
			slow["contact"] += 1
		elif candidates[index] == 1:
			slow["candidate_no_contact"] += 1
		if not resubmitted.is_empty() and resubmitted[index] > 0:
			slow["resubmitted"] += 1
		slow["retry_phase_us"] += retry[index]
		slow["planners"] += replans[index]
	var out := {"slowest_ticks": slow}
	for key in groups:
		out[key] = {"ticks": groups[key].size(), "advance_ms": _stats_ms(groups[key]),
			"pair_resolver_ms": _stats_ms(pair_groups[key])}
	return out


# Step-by-step replica of the running-tick path of
# RaceWorld.advance_fixed_tick() at 4c1fccf for a scene without local
# controls or local views, driven by a command override. Each part is timed
# into `segments_us` in WORLD_SEGMENTS order. The replica calls the same
# RaceWorld members in the same order, so the race trace must equal the
# production path's; summed segments are compared with production runs in
# the evidence. Modes (Time Attack, Arcade Rush) and results are not active
# in the 1,500 measured ticks and are omitted.
func _attributed_tick(world: WorldScript, command: DriverCommand, segments_us: Array[PackedInt64Array]) -> void:
	var mark := Time.get_ticks_usec()
	var times := PackedInt64Array()
	times.resize(WORLD_SEGMENTS.size())
	if not world._initialized or world.paused or world.flow.snapshot()["state"] != WorldScript.Flow.State.RACING \
			or world.simulation.state.is_finished:
		world.last_step_error = "attribution replica reached a non-racing state"
		return
	var phase_before: int = world.simulation.state.phase
	mark = _lap(times, 0, mark)
	var inputs: Dictionary = {}
	if phase_before == Simulation.RaceState.Phase.RUNNING:
		world._held = command
		inputs[WorldScript.HUMAN_ID] = world._command_record(world._held)
	mark = _lap(times, 1, mark)
	var step: Dictionary = world.simulation._step_tick(inputs)
	mark = _lap(times, 2, mark)
	if not bool(step.get("ok", false)):
		world.last_step_error = str(step.get("error", "step refused"))
		return
	world._ticks_advanced += 1
	world._previous_poses = world._current_poses.duplicate(true)
	mark = _lap(times, 3, mark)
	world._current_poses = world._snapshot_poses()
	mark = _lap(times, 4, mark)
	world._snap_recovered_poses()
	mark = _lap(times, 5, mark)
	world._advance_spectacles()
	mark = _lap(times, 6, mark)
	world._refresh_cosmetic_event_view()
	world._sync_cosmetic_event_poses()
	world._consume_committed_cosmetic_impacts()
	world._sync_cosmetic_recovery_state()
	if world._cosmetic_damage_controller != null and world._cosmetic_damage_controller.terrain_aware_enabled():
		world._cosmetic_damage_controller.advance_physics_visuals(WorldScript.FIXED_DT)
	mark = _lap(times, 7, mark)
	if world._time_attack != null or world._arcade_rush != null or world.simulation.state.is_finished:
		world.last_step_error = "attribution replica does not cover modes or results"
		return
	if world._ticks_advanced % WorldScript.MINIMAP_TICK_INTERVAL == 0:
		world._update_minimap()
	mark = _lap(times, 8, mark)
	world._update_audio_from_simulation()
	mark = _lap(times, 9, mark)
	# RaceWorld._update_presentation(0.0) for a single-view scene.
	if world._initialized and world.is_inside_tree():
		var alpha := Engine.get_physics_interpolation_fraction()
		for id in world._car_nodes:
			var node := world._car_nodes[id] as Node3D
			node.global_transform = (world._previous_poses[id] as Transform3D).interpolate_with(world._current_poses[id], alpha)
		world._sync_cosmetic_damage_transforms()
		world._frame_updates += 1
		mark = _lap(times, 10, mark)
		var runtime = world.simulation.cars[WorldScript.HUMAN_ID]
		var cue := world._drift_cue(runtime, WorldScript.HUMAN_ID)
		world._update_drift_look(world.camera_rig, runtime, cue)
		world.camera_rig.update_target_pose(0.0)
		mark = _lap(times, 11, mark)
		world.speed_hud.update(runtime.car, cue, world._speed_unit())
		mark = _lap(times, 12, mark)
		world._update_status()
		world._update_local_status()
		mark = _lap(times, 13, mark)
		world._update_ghost()
		world._advance_cosmetic_damage(0.0)
		mark = _lap(times, 14, mark)
	for index in range(times.size()):
		segments_us[index].append(times[index])


static func _lap(times: PackedInt64Array, index: int, mark: int) -> int:
	var now := Time.get_ticks_usec()
	times[index] += now - mark
	return now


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
