extends SceneTree
## Bounded real-Jolt regression for the pre-advance participant-ranking reuse.
##
## This lab is not RaceWorld, not a full race, and not a performance claim. It
## builds the committed Riviera collision scene, attaches the production Jolt
## backend to a real RaceSimulation, and compares:
##   * baseline: the historical per-observation `state.ranking()` read;
##   * candidate: one pre-advance ranking shared by proposals and observations;
##   * control: the same candidate with the ranking deliberately reversed.
##
## It checks exact trace parity, proposal order, observation neighbor order and
## values against an independently constructed pre-tick oracle, replan ticks,
## a real invalid-world recovery, and changed participant ordering.
##
## This script is intended to run only against the isolated instrumented
## overlay built by run_validation.sh. The production race files contain no
## ranking switches, overrides, trace buffers, or trace allocations.

const RaceSimulation := preload("res://src/race/race_simulation.gd")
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
const RECOVERY_HOLD_TICKS := 12
const IDS := [
	"rankreuse.car_0", "rankreuse.car_1", "rankreuse.car_2",
	"rankreuse.car_3", "rankreuse.car_4", "rankreuse.car_5",
]
const RECIPES := ["sparrow", "comet", "slidewinder"]

var checks := 0
var failures: Array[String] = []
var metrics: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("JOLT_RANKING_FAIL ", label)


func _run() -> void:
	var course := _build_course()
	if not bool(course.get("ok", false)):
		check(false, "real Riviera course build: " + str(course.get("error", "")))
		_finish()
		return
	var scene: Baker.SceneDescription = course["scene"]
	check(scene.course_id == "course.riviera_run", "lab uses the real committed Riviera course")
	check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics",
		"pinned Jolt project setting")

	var baseline: Dictionary = await _run_case(scene, false, false)
	if not bool(baseline.get("ok", false)):
		check(false, "baseline case: " + str(baseline.get("error", "")))
		_finish()
		return
	var candidate: Dictionary = await _run_case(scene, true, false)
	if not bool(candidate.get("ok", false)):
		check(false, "candidate case: " + str(candidate.get("error", "")))
		_finish()
		return
	var control: Dictionary = await _run_case(scene, true, true)
	if not bool(control.get("ok", false)):
		check(false, "altered-ranking control case: " + str(control.get("error", "")))
		_finish()
		return

	var baseline_trace: Array = baseline["trace"]
	var candidate_trace: Array = candidate["trace"]
	var control_trace: Array = control["trace"]
	var expected: Array = candidate["expected"]

	check(baseline_trace.size() == MAX_TICKS, "baseline captured every scripted tick")
	check(candidate_trace.size() == MAX_TICKS, "candidate captured every scripted tick")
	check(control_trace.size() == MAX_TICKS, "control captured every scripted tick")

	var baseline_json := JSON.stringify(baseline_trace, "", true, true)
	var candidate_json := JSON.stringify(candidate_trace, "", true, true)
	var control_json := JSON.stringify(control_trace, "", true, true)
	check(baseline_json == candidate_json, "baseline and candidate traces are exactly equal")
	metrics["baseline_trace_sha256"] = _sha256(baseline_json)
	metrics["candidate_trace_sha256"] = _sha256(candidate_json)
	metrics["control_trace_sha256"] = _sha256(control_json)
	metrics["trace_parity"] = baseline_json == candidate_json

	var oracle_errors: Array = _oracle_errors(candidate_trace, expected)
	check(oracle_errors.is_empty(), "candidate observations match the independent pre-tick oracle")
	metrics["oracle_errors"] = oracle_errors.size()
	if not oracle_errors.is_empty():
		metrics["first_oracle_error"] = oracle_errors[0]
		metrics["first_oracle_detail"] = _first_observation_detail(candidate_trace, expected)

	var replan_ticks := _ticks_with(candidate_trace, "replan")
	check(replan_ticks.has(0), "first tick replans")
	check(replan_ticks.has(12) and replan_ticks.has(24) and replan_ticks.has(36),
		"periodic replan ticks are present")
	metrics["replan_ticks"] = replan_ticks

	var recovery_ticks := _ticks_with(candidate_trace, "recovered")
	check(recovery_ticks.has(INJECT_TICK), "injected off-route car uses invalid-world recovery")
	check(candidate["invalid_world_recoveries"] >= 1, "real Jolt invalid-world recovery count is nonzero")
	metrics["recovery_ticks"] = recovery_ticks
	metrics["invalid_world_recoveries"] = candidate["invalid_world_recoveries"]

	var orders := _proposal_orders(candidate_trace)
	check(orders.size() >= 2, "participant proposal order changes during the case")
	check(_has_order_change(orders), "at least one tick changes the participant order")
	metrics["distinct_proposal_orders"] = orders.size()
	metrics["proposal_order_changes"] = _order_changes(orders)
	metrics["ranking_samples"] = _ranking_samples(candidate_trace)

	var multi_neighbor := _max_neighbors(candidate_trace)
	check(multi_neighbor >= 2, "at least one observation has multiple ordered neighbors")
	metrics["max_neighbors"] = multi_neighbor
	check(_all_neighbor_orders_match_ranking(candidate_trace),
		"every observation neighbor order follows the recorded ranking order")

	var control_diff := _first_difference(candidate_trace, control_trace)
	check(not control_diff.is_empty(), "altered-ranking control is detected by the trace checks")
	if not control_trace.is_empty() and not candidate_trace.is_empty():
		var expected_reversed: Array = (candidate_trace[0]["ranking"] as Array).duplicate()
		expected_reversed.reverse()
		check(control_trace[0]["ranking"] == expected_reversed,
			"control actually reverses the first-tick ranking")
		check(control_trace[0]["proposal_order"] == expected_reversed,
			"control reverses the first-tick proposal order")
	metrics["control_first_difference"] = control_diff

	var altered := candidate_trace.duplicate(true)
	if altered.size() > 5:
		var tick_record: Dictionary = altered[5]
		tick_record["ranking"] = (tick_record["ranking"] as Array).duplicate()
		(tick_record["ranking"] as Array).reverse()
		tick_record["proposal_order"] = (tick_record["proposal_order"] as Array).duplicate()
		(tick_record["proposal_order"] as Array).reverse()
		for observation: Dictionary in tick_record["observations"]:
			observation["neighbors"] = (observation["neighbors"] as Array).duplicate()
			(observation["neighbors"] as Array).reverse()
	check(not _first_difference(candidate_trace, altered).is_empty(),
		"checker detects an altered ranking in a copied trace")

	check(candidate["commands"] == baseline["commands"], "executed commands are exactly equal")
	check(candidate["final_digest"] == baseline["final_digest"], "final race digest is exactly equal")
	metrics["final_digest"] = candidate["final_digest"]

	_finish()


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
	viewport.name = "RankingReuseViewport"
	viewport.world_3d = World3D.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var host := Node3D.new()
	host.name = "RankingReuseHost"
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


func _run_case(scene: Baker.SceneDescription, reuse: bool, reverse: bool) -> Dictionary:
	var built := _build_sim(scene.progress)
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "sim_build:" + str(built.get("error", ""))}
	var sim: RaceSimulation = built["simulation"]
	var world := _make_world(scene)
	if not bool(world.get("ok", false)):
		return {"ok": false, "error": str(world.get("error", ""))}
	var attached: Dictionary = sim.attach_jolt_backend(world["world"])
	if not bool(attached.get("ok", false)):
		return {"ok": false, "error": "attach:" + str(attached.get("error", ""))}
	var backend: RaceJoltBackend = attached["backend"]
	backend.ranking_reuse_enabled = reuse
	backend.ranking_reverse = reverse
	backend.ranking_trace_enabled = true
	backend.install_bodies(world["host"])
	await process_frame
	await physics_frame
	await physics_frame
	await physics_frame
	if not backend.setup_error.is_empty():
		backend.shutdown()
		world["viewport"].queue_free()
		await process_frame
		return {"ok": false, "error": "placement:" + backend.setup_error}
	var started: Dictionary = sim.state.begin_countdown()
	if not bool(started.get("ok", false)):
		backend.shutdown()
		world["viewport"].queue_free()
		await process_frame
		return {"ok": false, "error": "countdown:" + str(started.get("error", ""))}

	var expected: Array = []
	var commands: Array = []
	for tick in range(MAX_TICKS):
		if sim.state.is_finished:
			break
		var ranking: Array = sim.state.ranking()
		var active_order: Array = []
		for id: String in ranking:
			if sim.state.participant(id).status == RaceState.ParticipantStatus.ACTIVE:
				active_order.append(id)
		expected.append({
			"tick": tick,
			"ranking": ranking.duplicate(),
			"proposal_order": active_order,
			"observations": _expected_observations(sim, ranking, tick),
		})
		if tick == INJECT_TICK:
			_inject_off_route(backend, IDS[2])
		var result: Dictionary = sim._step_tick(_overrides(tick))
		if not bool(result.get("ok", false)):
			backend.shutdown()
			world["viewport"].queue_free()
			await process_frame
			return {"ok": false, "error": "tick %d: %s" % [tick, str(result.get("error", ""))]}
		commands.append(_commands_at(sim))
	var trace: Array = backend.ranking_trace.duplicate(true)
	var invalid_recoveries: int = backend.invalid_world_recoveries
	var final_digest: String = RaceSimulation.digest({
		"results": sim.state.results(),
		"telemetry": sim.telemetry,
		"initial": sim._initial,
		"capped": false,
	})
	backend.shutdown()
	world["viewport"].queue_free()
	await process_frame
	return {
		"ok": true,
		"trace": trace,
		"expected": expected,
		"commands": commands,
		"invalid_world_recoveries": invalid_recoveries,
		"final_digest": final_digest,
	}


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


func _commands_at(sim: RaceSimulation) -> Array:
	var out: Array = []
	for id: String in sim.state.ranking():
		var command = sim.cars[id].executed_command
		out.append([id, command.steer, command.throttle, command.brake, command.handbrake])
	return out


func _expected_observations(sim: RaceSimulation, ranking: Array, tick: int) -> Array:
	var out: Array = []
	var recovery_index: int = ranking.find(IDS[2])
	for index in range(ranking.size()):
		var id: String = ranking[index]
		if sim.state.participant(id).status != RaceState.ParticipantStatus.ACTIVE:
			continue
		# The injected car is recovered for the injection tick plus the full
		# 12-tick hold; it has no observation on those ticks.
		if id == IDS[2] and tick >= INJECT_TICK and tick <= INJECT_TICK + RECOVERY_HOLD_TICKS:
			continue
		var runtime: RaceSimulation.CarRuntime = sim.cars[id]
		var effective := _effective_car(sim, id)
		var neighbors: Array = []
		for other_id: String in ranking:
			if other_id == id:
				continue
			var other: RaceSimulation.CarRuntime = sim.cars[other_id]
			var other_effective := _effective_car(sim, other_id)
			var other_lateral: float = other.lateral_m
			# At the injection tick the recovery happens at car 2's turn in the
			# ranking, so only later observations see the zeroed runtime. From the
			# next tick the zeroed runtime is already present for every observer.
			var car2_recovered := tick > INJECT_TICK and tick <= INJECT_TICK + RECOVERY_HOLD_TICKS
			if tick == INJECT_TICK and index > recovery_index:
				car2_recovered = true
			if other_id == IDS[2] and car2_recovered:
				other_effective = other.car.copy()
				other_effective.heading_rad = 0.0
				other_effective.velocity_m_s = Vector2.ZERO
				other_lateral = 0.0
			var gap: float = other.distance_m - runtime.distance_m
			if absf(gap) > ClassicPlanner.NEIGHBOR_AHEAD_M:
				continue
			neighbors.append({
				"participant_id": other_id,
				"route_gap_m": gap,
				"lateral_gap_m": other_lateral - runtime.lateral_m,
				"rel_forward_speed_m_s": other_effective.forward_speed_m_s() - effective.forward_speed_m_s(),
				"rel_lateral_speed_m_s": other_effective.lateral_speed_m_s() - effective.lateral_speed_m_s(),
			})
		out.append({
			"participant_id": id,
			"ranking": ranking.duplicate(),
			"neighbors": neighbors,
		})
	return out


func _effective_car(sim: RaceSimulation, id: String) -> CarState:
	# The Jolt proposal loop writes `runtime.car.heading_rad` from the committed
	# body heading immediately before `_observation`; reproduce that read.
	var runtime: RaceSimulation.CarRuntime = sim.cars[id]
	var item: RaceJoltBackend.CarBody = sim.jolt_backend.body_for(id)
	var pose := item.body.global_transform
	var body_heading := atan2(-pose.basis.z.x, pose.basis.z.z)
	var route_pose: Dictionary = sim._route_pose_at(runtime.station_m)
	var forward: Vector2 = route_pose["forward"]
	var route_heading := atan2(forward.x, forward.y)
	var copy: CarState = runtime.car.copy()
	copy.heading_rad = wrapf(body_heading - route_heading, -PI, PI)
	return copy


func _oracle_errors(trace: Array, expected: Array) -> Array:
	var errors: Array = []
	var count: int = mini(trace.size(), expected.size())
	for index in range(count):
		var actual: Dictionary = trace[index]
		var want: Dictionary = expected[index]
		if actual.get("tick", -1) != want["tick"]:
			errors.append("tick %d: tick mismatch" % index)
			continue
		if actual.get("ranking", []) != want["ranking"]:
			errors.append("tick %d: ranking mismatch" % want["tick"])
		if actual.get("proposal_order", []) != want["proposal_order"]:
			errors.append("tick %d: proposal order mismatch" % want["tick"])
		var actual_observations: Array = actual.get("observations", [])
		var want_observations: Array = want["observations"]
		if actual_observations.size() != want_observations.size():
			errors.append("tick %d: observation count %d != %d" % [
				want["tick"], actual_observations.size(), want_observations.size()])
			continue
		for obs_index in range(actual_observations.size()):
			if actual_observations[obs_index] != want_observations[obs_index]:
				errors.append("tick %d: observation %d mismatch" % [want["tick"], obs_index])
				break
	return errors


func _first_observation_detail(trace: Array, expected: Array) -> Dictionary:
	var count: int = mini(trace.size(), expected.size())
	for index in range(count):
		var actual: Dictionary = trace[index]
		var want: Dictionary = expected[index]
		var actual_observations: Array = actual.get("observations", [])
		var want_observations: Array = want["observations"]
		if actual_observations.size() != want_observations.size():
			return {"tick": want["tick"], "count": [actual_observations.size(), want_observations.size()]}
		for obs_index in range(actual_observations.size()):
			if actual_observations[obs_index] != want_observations[obs_index]:
				return {
					"tick": want["tick"],
					"observation": obs_index,
					"actual": actual_observations[obs_index],
					"want": want_observations[obs_index],
				}
	return {}


func _ranking_samples(trace: Array) -> Array:
	var out: Array = []
	for tick: int in [0, 30, 60, 90, 119]:
		if tick < trace.size():
			out.append({"tick": tick, "ranking": trace[tick].get("ranking", []),
				"proposal_order": trace[tick].get("proposal_order", [])})
	return out


func _ticks_with(trace: Array, key: String) -> Array:
	var out: Array = []
	for record: Dictionary in trace:
		if not (record.get(key, []) as Array).is_empty():
			out.append(int(record["tick"]))
	return out


func _proposal_orders(trace: Array) -> Array:
	var seen := {}
	for record: Dictionary in trace:
		var order: Array = record.get("proposal_order", [])
		seen[JSON.stringify(order)] = order
	return seen.values()


func _has_order_change(orders: Array) -> bool:
	for index in range(1, orders.size()):
		if orders[index] != orders[index - 1]:
			return true
	return false


func _order_changes(orders: Array) -> int:
	var changes := 0
	for index in range(1, orders.size()):
		if orders[index] != orders[index - 1]:
			changes += 1
	return changes


func _max_neighbors(trace: Array) -> int:
	var maximum := 0
	for record: Dictionary in trace:
		for observation: Dictionary in record.get("observations", []):
			maximum = maxi(maximum, (observation.get("neighbors", []) as Array).size())
	return maximum


func _all_neighbor_orders_match_ranking(trace: Array) -> bool:
	for record: Dictionary in trace:
		var ranking: Array = record.get("ranking", [])
		for observation: Dictionary in record.get("observations", []):
			var expected: Array = []
			for id: String in ranking:
				if id != observation["participant_id"]:
					expected.append(id)
			var actual: Array = []
			for neighbor: Dictionary in observation.get("neighbors", []):
				actual.append(neighbor["participant_id"])
			var expected_filtered: Array = []
			for id: String in expected:
				if actual.has(id):
					expected_filtered.append(id)
			if actual != expected_filtered:
				return false
	return true


func _first_difference(left: Array, right: Array) -> String:
	var count: int = mini(left.size(), right.size())
	for index in range(count):
		if JSON.stringify(left[index], "", true, true) != JSON.stringify(right[index], "", true, true):
			return "tick index %d" % index
	if left.size() != right.size():
		return "trace length %d != %d" % [left.size(), right.size()]
	return ""


func _sha256(value: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(value.to_utf8_buffer())
	return context.finish().hex_encode()


func _finish() -> void:
	print("JOLT_RANKING_SUMMARY ", JSON.stringify({
		"schema": "roadstorm.jolt_ranking_reuse.validator.v1",
		"checks": checks,
		"failed": failures.size(),
		"pass": failures.is_empty(),
		"failures": failures,
		"metrics": metrics,
		"performance_claim": false,
		"four_ms_claim": false,
	}))
	quit(0 if failures.is_empty() else 1)