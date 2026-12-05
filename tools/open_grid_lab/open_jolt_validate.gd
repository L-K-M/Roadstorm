extends "res://tools/open_grid_lab/open_jolt_probe.gd"
## Real eight-car Jolt start on the default-spaced open-course grid.
const GRID_IDS := ["open.car_0", "open.car_1", "open.car_2", "open.car_3",
	"open.car_4", "open.car_5", "open.car_6", "open.car_7"]
var checks := 0
var failures: Array[String] = []

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		printerr("OPEN_JOLT_FAIL ", message)

func _build_course() -> Dictionary:
	var fixture := "res://tools/course_progress_lab/fixtures/course_progress_open_straight.json"
	if OS.get_cmdline_user_args().has("--banked"):
		fixture = "res://tools/open_grid_route_lab/sloped_banked.json"
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string(fixture))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "course_parse"}
	var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "course_sample"}
	var framed: Dictionary = RoadFrames.build_open_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return {"ok": false, "error": "course_frames"}
	var baked: Dictionary = Baker.bake(framed["frame_table"], {
		"strip": {"max_segments_per_chunk": 1024},
		"progress": {"grid_columns": 2, "grid_rows": 4, "grid_column_spacing_m": 3.2,
			"grid_row_spacing_m": 7.0, "grid_max_slots": 8},
	})
	if not bool(baked.get("ok", false)):
		return {"ok": false, "error": "course_bake: " + str(baked.get("error", ""))}
	return {"ok": true, "scene": baked["scene"]}

func _build_sim(progress) -> Dictionary:
	var loaded := _load_tuning()
	if not bool(loaded.get("ok", false)):
		return loaded
	var participants: Array = []
	var tuning := {}
	for slot in range(GRID_IDS.size()):
		var id: String = GRID_IDS[slot]
		participants.append({"participant_id": id, "display_name": id, "is_human": false, "grid_slot": slot})
		tuning[id] = loaded["tuning"][IDS[slot % IDS.size()]]
	return RaceSimulation.build(progress, participants, tuning, {"seed": SEED, "laps": 1,
		"max_ticks": 1000, "tick_rate_hz": 60.0, "countdown_seconds": 0.0,
		"difficulty": "racer", "safety_cap_seconds": 600.0})

func _run() -> void:
	var course := _build_course()
	_check(bool(course.get("ok", false)), "open course builds: " + str(course.get("error", "")))
	if not bool(course.get("ok", false)):
		_finish()
		return
	var scene: Baker.SceneDescription = course["scene"]
	_check(scene.node("Road/OpenGridApproach") != null, "visible collidable approach is described")
	var built := _build_sim(scene.progress)
	_check(bool(built.get("ok", false)), "eight-car simulation builds: " + str(built.get("error", "")))
	if not bool(built.get("ok", false)):
		_finish()
		return
	var sim: RaceSimulation = built["simulation"]
	var world := _make_world(scene)
	_check(bool(world.get("ok", false)), "open course world instantiates")
	if not bool(world.get("ok", false)):
		_finish()
		return
	var attached: Dictionary = sim.attach_jolt_backend(world["world"])
	_check(bool(attached.get("ok", false)), "Jolt backend attaches")
	if not bool(attached.get("ok", false)):
		world["viewport"].queue_free()
		_finish()
		return
	var backend: RaceJoltBackend = attached["backend"]
	backend.install_bodies(world["host"])
	await process_frame
	await physics_frame
	await physics_frame
	await physics_frame
	_check(backend.setup_error.is_empty(), "all eight Jolt bodies place: " + backend.setup_error)
	if not backend.setup_error.is_empty():
		var item: RaceJoltBackend.CarBody = backend.body_for(GRID_IDS[0])
		var sensed = backend._sense(item, item.body.global_transform)
		var session := RaceWorldPhysics.Session.new(item.body, item.shape, backend.motion.world_config)
		var plan := session.plan(item.body.global_transform)
		var n: Vector3 = sensed.support_normal
		var exact_rise := (absf(n.dot(item.body.global_basis.x)) * item.shape.size.x * 0.5 + absf(n.dot(item.body.global_basis.z)) * item.shape.size.z * 0.5) / n.y if n.y > 0.0 else -1.0
		print("OPEN_JOLT_FAILED_ANCHOR ", JSON.stringify({"plan_status": plan.status, "plan_reason": plan.reason,
			"support_status": sensed.status, "grounded": sensed.grounded, "support_count": sensed.support_count,
			"normal": [n.x, n.y, n.z], "required_footprint_rise_m": exact_rise,
			"applied_rise_m": backend._planar_footprint_rise(item, item.body.global_basis, n)}))
	if backend.setup_error.is_empty():
		var forward: Vector3 = scene.progress.progress_sample(0).forward.normalized()
		var right: Vector3 = scene.progress.progress_sample(0).right.normalized()
		for slot in range(GRID_IDS.size()):
			var id: String = GRID_IDS[slot]
			var item: RaceJoltBackend.CarBody = backend.body_for(id)
			var projection = backend.route.project(item.projection_station_s, item.body.global_position)
			_check(projection.get_ok(), id + " has a valid start projection")
			if projection.get_ok():
				# Projection is three-dimensional: an upright hull raised above a
				# grade projects slightly forward of the authored road-plane slot.
				# Credited progress must still begin at that original slot.
				var grid_slot = scene.progress.start_grid.slots[slot]
				_check(projection.station_s < 0.0 and absf(projection.station_s - sim.cars[id].distance_m) < 0.5
					and absf(sim.cars[id].distance_m - (grid_slot.station_s + RaceSimulation.GRID_STATION_OFFSET_M)) < 0.001,
					id + " starts behind the line with unmodified credited progress")
			var support = backend._sense(item, item.body.global_transform)
			_check(support.status == GroundSupportProbe.Status.OK and support.grounded, id + " is grounded")
			var collider = instance_from_id(support.support_collider_id)
			_check(collider is StaticBody3D and collider.get_meta(&"course_description_name", "") == "Road/OpenGridApproach",
				id + " is supported by the approach road")
			if slot % 2 == 1:
				var previous: RaceJoltBackend.CarBody = backend.body_for(GRID_IDS[slot - 1])
				_check(absf(absf((item.body.global_position - previous.body.global_position).dot(right)) - 3.2) < 0.02,
					id + " preserves column spacing")
			if slot >= 2:
				var previous_row: RaceJoltBackend.CarBody = backend.body_for(GRID_IDS[slot - 2])
				_check(absf(absf((item.body.global_position - previous_row.body.global_position).dot(forward)) - 7.0) < 0.02,
					id + " preserves row spacing")
		# Support threshold must retain an airborne gap on both flat and
		# banked surfaces, despite the raised upright footprint on a grade.
		var lead: RaceJoltBackend.CarBody = backend.body_for(GRID_IDS[0])
		var airborne_pose := lead.body.global_transform
		airborne_pose.origin.y += 0.6
		var airborne = backend._sense(lead, airborne_pose)
		_check(airborne.status == GroundSupportProbe.Status.OK and not airborne.grounded,
			"raised car is airborne rather than held by the support envelope")
		if OS.get_cmdline_user_args().has("--banked"):
			# A route change at the exact same body pose must invalidate a cached
			# support decision if the new road frame changes its threshold.
			var raised_pose := lead.body.global_transform
			raised_pose.origin.y += 0.25
			var banked_support = backend._sense(lead, raised_pose)
			_check(banked_support.grounded, "banked support cache control is grounded")
			var old_cursor := lead.projection_station_s
			var other_sample = scene.progress.progress_sample(1)
			var old_up: Vector3 = other_sample.up
			other_sample._up = Vector3.UP
			lead.projection_station_s = other_sample.station_s
			var flat_support = backend._sense(lead, raised_pose)
			_check(not flat_support.grounded, "support cache follows the new route threshold")
			other_sample._up = old_up
			lead.projection_station_s = old_cursor
		var started: Dictionary = sim.state.begin_countdown()
		_check(bool(started.get("ok", false)), "countdown starts")
		var commands := {}
		var initial_distances := {}
		for id in GRID_IDS:
			initial_distances[id] = sim.cars[id].distance_m
			commands[id] = {"steer": 0.0, "throttle": 0.0, "brake": 0.0, "handbrake": 0.0}
		var idle_result: Dictionary = sim._step_tick(commands)
		_check(bool(idle_result.get("ok", false)), "stationary first tick advances")
		for id in GRID_IDS:
			_check(absf(sim.cars[id].distance_m - initial_distances[id]) < 0.001,
				id + " receives no initial projection credit while stationary")
			commands[id]["throttle"] = 1.0
		# A car at terminal speed must continue descending on subsequent ticks.
		var lead_pose := lead.body.global_transform
		lead_pose.origin.y += 2.0
		lead.body.global_transform = lead_pose
		lead.support.air_velocity_world_m_s = Vector3(0.0, -45.0, 0.0)
		var terminal_start_y := lead.body.global_position.y
		for id in GRID_IDS:
			commands[id]["throttle"] = 0.0
		var fall_result: Dictionary = sim._step_tick(commands)
		for id in GRID_IDS:
			commands[id]["throttle"] = 1.0
		_check(bool(fall_result.get("ok", false)), "terminal-speed airborne tick advances")
		_check(lead.body.global_position.y < terminal_start_y - 0.5, "terminal-speed car continues falling")
		var reset_error := backend.place_on_route(GRID_IDS[0], sim.cars[GRID_IDS[0]].station_m, sim.cars[GRID_IDS[0]].lateral_m)
		_check(reset_error.is_empty(), "airborne test returns to a valid route pose")
		lead.support.air_velocity_world_m_s = Vector3.ZERO
		var steps := 0
		for tick in range(360):
			if sim.state.is_finished:
				break
			var result: Dictionary = sim._step_tick(commands)
			if not bool(result.get("ok", false)):
				_check(false, "race tick %d advances: %s" % [tick, str(result.get("error", ""))])
				break
			steps += 1
		_check(steps >= 120, "open race advances at least 120 ticks")
		var front = sim.cars[GRID_IDS[0]]
		_check(front.distance_m > 0.0, "front racer advances through the start line")
		_check(backend.invalid_world_recoveries == 0, "normal grid start needs no invalid-world recovery")
		print("OPEN_JOLT_METRICS ", JSON.stringify({"steps": steps, "front_distance_m": front.distance_m,
			"invalid_world_recoveries": backend.invalid_world_recoveries, "bodies": backend.bodies.size()}))
	backend.shutdown()
	world["viewport"].queue_free()
	await process_frame
	_finish()

func _finish() -> void:
	print("OPEN_JOLT_SUMMARY ", JSON.stringify({"pass": failures.is_empty(), "checks": checks,
		"failed": failures.size(), "failures": failures, "real_jolt_world": true}))
	quit(0 if failures.is_empty() else 1)
