extends SceneTree
## Isolated pinned-Jolt Riviera eight-car integration validator.

const Lab := preload("res://tools/jolt_eight_car_lab/jolt_eight_car_lab.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const ArcSampler := preload("res://src/course/road_arc_sampler.gd")
const TransportFrame := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const SOURCES := [
	"src/course/road_source.gd", "src/course/road_arc_sampler.gd",
	"src/course/road_transport_frame.gd", "src/course/course_scene_baker.gd",
	"src/course/course_scene_instance.gd", "src/simulation/arcade_motor.gd",
	"src/simulation/motor_body_adapter.gd", "src/simulation/car_car_impact_producer.gd",
	"src/simulation/impact_event.gd", "src/simulation/driver_command.gd",
	"src/simulation/car_state.gd", "content/courses/riviera_run.json",
	"tools/jolt_eight_car_lab/jolt_eight_car_lab.gd",
	"tools/jolt_eight_car_lab/validate_jolt_eight_car_lab.gd",
	"tools/jolt_eight_car_lab/run_validation.sh",
	"tools/jolt_eight_car_lab/recipe.json",
]
var checks := 0
var failures: Array[String] = []
var results: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)


func _run() -> void:
	check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics", "pinned Jolt backend")
	var course_data = _course()
	if course_data.is_empty():
		_finish()
		return
	var scenarios := _scenarios()
	var first_runs: Dictionary = {}
	for scenario in scenarios:
		var lab = Lab.build(self, course_data.table, course_data.scene)
		if not lab.failure.is_empty():
			check(false, lab.failure)
			lab.root.free()
			continue
		var result: Dictionary = await lab.run(self, scenario)
		results.append(result)
		first_runs[scenario.id] = result
		_check(lab, scenario, result)
		lab.root.free()
		await physics_frame
	for scenario in scenarios:
		var lab = Lab.build(self, course_data.table, course_data.scene)
		var replay: Dictionary = await lab.run(self, scenario)
		var first: Dictionary = first_runs[scenario.id]
		check(bool(replay.pass), scenario.id + ".replay_pass")
		check(replay.events == first.events, scenario.id + ".replay_events_exact")
		check(replay.poses == first.poses, scenario.id + ".replay_poses_exact")
		check(replay.ledger_digest == first.ledger_digest, scenario.id + ".replay_ledger_exact")
		check(replay.event_digest == first.event_digest, scenario.id + ".replay_event_digest_exact")
		check(replay.pose_digest == first.pose_digest, scenario.id + ".replay_pose_digest_exact")
		lab.root.free()
		await physics_frame
	var order_control := Lab.Scenario.new()
	order_control.id = "rear_end"
	order_control.max_ticks = 60
	order_control.sweep_reverse = false
	var order_lab = Lab.build(self, course_data.table, course_data.scene)
	var order_result: Dictionary = await order_lab.run(self, order_control)
	var rear_reference: Dictionary = first_runs["rear_end"]
	check(bool(order_result.pass), "sweep_order_control.pass")
	check(order_result.events == rear_reference.events, "sweep_order_control.events_independent")
	check(order_result.poses == rear_reference.poses, "sweep_order_control.poses_independent")
	check(order_result.ledger_digest == rear_reference.ledger_digest, "sweep_order_control.ledger_independent")
	order_lab.root.free()
	await physics_frame
	_write_capture()
	_finish()


func _course():
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		check(false, "Riviera parse")
		return null
	var sampled: Dictionary = ArcSampler.build_uniform_table(parsed.document, 2.0)
	if not bool(sampled.get("ok", false)):
		check(false, "Riviera arc sample")
		return null
	var built: Dictionary = TransportFrame.build_closed_frame_table(sampled.table)
	if not bool(built.get("ok", false)):
		check(false, "Riviera transported frame table")
		return null
	var baked: Dictionary = Baker.bake(built.frame_table)
	if not bool(baked.get("ok", false)):
		check(false, "Riviera bake")
		return null
	check(built.frame_table.closed, "Riviera closed course retained")
	return {"table": built.frame_table, "scene": baked.scene}


func _scenarios() -> Array:
	var rear = Lab.Scenario.new()
	rear.id = "rear_end"
	rear.max_ticks = 60
	var repeated = Lab.Scenario.new()
	repeated.id = "separated_recontact"
	repeated.max_ticks = 120
	# Car 0 moves backward toward the follower for the first rear contact. Both
	# then coast apart, before car 1 drives forward into recontact.
	for tick in range(1, 11):
		repeated.throttle_schedule["0:%d" % tick] = 0.0
	for tick in range(11, 31):
		repeated.throttle_schedule["0:%d" % tick] = 1.0
		repeated.throttle_schedule["1:%d" % tick] = 0.0
	for tick in range(31, 36):
		repeated.brake_schedule["0:%d" % tick] = 1.0
		repeated.brake_schedule["1:%d" % tick] = 1.0
		repeated.throttle_schedule["0:%d" % tick] = 1.0
		repeated.throttle_schedule["1:%d" % tick] = 1.0
	for tick in range(36, 121):
		repeated.throttle_schedule["0:%d" % tick] = 0.0
		repeated.brake_schedule["0:%d" % tick] = 1.0
	var negative = Lab.Scenario.new()
	negative.id = "separated_negative"
	negative.max_ticks = 60
	negative.expect_contact = false
	negative.grid = rear.grid.duplicate(true)
	negative.grid[0] = [0.0, 30.0, 0.0]
	negative.grid[1] = [0.0, 18.0, 4.0]
	return [rear, repeated, negative]


func _check(lab, scenario, result: Dictionary) -> void:
	var prefix: String = scenario.id
	check(bool(result.pass), prefix + ".pass:" + str(result.failure))
	check(lab.bodies.size() == 8, prefix + ".exactly_eight_hulls")
	check(int(result.steps) == int(result.ticks) * 8, prefix + ".one_adapter_call_per_car_per_tick")
	check(int(result.ticks) == scenario.max_ticks, prefix + ".fixed_tick_bound")
	check(result.course_digest.length() == 64, prefix + ".course_digest")
	check(int(result.course.collision_body_count) > 0, prefix + ".course_collision_retained")
	var events: Array = result.events
	check(events.size() <= 4, prefix + ".bounded_events")
	var ids := {}
	for event in events:
		check(event.event_id != "", prefix + ".event_identity")
		check(event.committed, prefix + ".source_committed")
		check(is_finite(float(event.severity_m_s)), prefix + ".finite_severity")
		check(_finite_array(event.post_contact_velocity_world_m_s), prefix + ".finite_velocity")
		check(_finite_array(event.contact_normal_world_m), prefix + ".finite_normal")
		ids[event.contact_id] = int(ids.get(event.contact_id, 0)) + 1
	for contact_id in ids:
		check(int(ids[contact_id]) == 2, prefix + ".paired_contact")
		check(events.any(func(e): return e.contact_id == contact_id and e.primary_car_id == "jolt_eight.car_0"), prefix + ".scripted_pair")
		check(events.any(func(e): return e.contact_id == contact_id and e.primary_car_id == "jolt_eight.car_1"), prefix + ".scripted_pair")
	if scenario.id == "rear_end":
		check(events.size() == 2, prefix + ".one_rear_end_pair")
		if events.size() == 2:
			var regions := {}
			for event in events:
				regions[event.primary_car_id] = event.region
			check(str(regions.get("jolt_eight.car_0", "")) == "rear", prefix + ".lead_rear_region")
			check(str(regions.get("jolt_eight.car_1", "")) == "front", prefix + ".follower_front_region")
		check(int(result.contacts[0].tick) < 60 if not result.contacts.is_empty() else false, prefix + ".early_real_contact")
	if scenario.id == "separated_recontact":
		check(events.size() == 4, prefix + ".two_contact_epochs")
		check(ids.size() == 2, prefix + ".distinct_contact_ids")
		if result.contacts.size() >= 2:
			check(int(result.contacts[1].tick) > int(result.contacts[0].tick) + 3, prefix + ".separated_then_recontact")
		var max_gap := 0.0
		for tick in range(int(result.contacts[0].tick), int(result.contacts[1].tick)):
			var pose: Array = result.poses[tick]
			var a: Array = pose[0]
			var b: Array = pose[1]
			max_gap = maxf(max_gap, Vector2(float(a[0]) - float(b[0]), float(a[2]) - float(b[2])).length())
		check(max_gap > Lab.HULL.z + 0.5, prefix + ".observed_physical_separation")
	if scenario.id == "separated_negative":
		check(events.is_empty() and result.contacts.is_empty(), prefix + ".no_fabricated_events")
	for pose in result.poses:
		check(pose.size() == 8, prefix + ".eight_pose_samples")
		for car in pose:
			for value in car:
				check(is_finite(float(value)), prefix + ".finite_pose")


func _write_capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return
	var path := ProjectSettings.globalize_path(args[0])
	var file := FileAccess.open(path, FileAccess.WRITE)
	check(file != null, "capture.file_opened")
	if file == null:
		return
	file.store_string(JSON.stringify({"schema": "roadstorm.jolt_eight_car.capture.v1", "results": results}, "\t"))
	file.close()
	check(FileAccess.get_file_as_bytes(path).size() <= 1048576, "capture.bounded_1m")

func _finite_array(value) -> bool:
	for item in value:
		if not is_finite(float(item)):
			return false
	return true


func _finish() -> void:
	var hashes := {}
	for path in SOURCES:
		hashes[path] = FileAccess.get_sha256("res://" + path)
	var summary := {
		"schema": "roadstorm.jolt_eight_car.summary.v1",
		"pass": failures.is_empty(), "checks": checks, "checks_failed": failures.size(),
		"engine": Engine.get_version_info()["string"],
		"backend": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"cars": 8, "worlds_per_run": 1, "cases": results.size(), "replayed_cases": results.size(),
		"max_ticks": Lab.MAX_TICKS, "sources_sha256": hashes,
		"production_integration": false, "m1_8_acceptance": false, "m4_5_acceptance": false,
		"cross_platform_determinism": false,
	}
	print("JOLT_EIGHT_SUMMARY ", JSON.stringify(summary))
	for result in results:
		print("JOLT_EIGHT_RESULT ", JSON.stringify({
			"id": result.id, "pass": result.pass, "failure": result.failure,
			"ticks": result.ticks, "steps": result.steps, "events": result.events.size(),
			"contacts": result.contacts, "ledger_digest": result.ledger_digest,
			"event_digest": result.event_digest, "pose_digest": result.pose_digest,
			"course_digest": result.course_digest,
			"witness_debug": result.witness_debug.filter(func(w): return not w.ids.is_empty() and w.ids.any(func(i): return i >= 0)),
		}))
	print("JOLT_EIGHT_FAILURES ", JSON.stringify(failures))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)
