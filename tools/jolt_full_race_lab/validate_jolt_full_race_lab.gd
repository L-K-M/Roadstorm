extends SceneTree
## Isolated pinned-Jolt full-Riviera one-car validator. A required full-lap
## failure remains a failure even when the laboratory's negative controls pass.

const Lab := preload("res://tools/jolt_full_race_lab/jolt_full_race_lab.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const ArcSampler := preload("res://src/course/road_arc_sampler.gd")
const TransportFrame := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Progress := preload("res://src/course/course_progress.gd")
const SOURCES := [
	"src/course/road_source.gd", "src/course/road_arc_sampler.gd",
	"src/course/road_transport_frame.gd", "src/course/course_scene_baker.gd",
	"src/course/course_scene_instance.gd", "src/course/course_progress.gd",
	"src/simulation/arcade_motor.gd", "src/simulation/motor_body_adapter.gd",
	"src/simulation/car_car_impact_producer.gd", "src/simulation/impact_event.gd",
	"src/simulation/driver_command.gd", "src/simulation/car_state.gd",
	"content/courses/riviera_run.json",
	"tools/jolt_full_race_lab/jolt_full_race_lab.gd",
	"tools/jolt_full_race_lab/validate_jolt_full_race_lab.gd",
	"tools/jolt_full_race_lab/failure_probe.gd",
	"tools/jolt_full_race_lab/run_validation.sh",
	"tools/jolt_full_race_lab/recipe.json",
]
var checks := 0
var failures: Array[String] = []
var results: Array[Dictionary] = []
var recipe: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)


static func validate_recipe(value: Dictionary) -> String:
	var required := [
		"schema", "engine_pin", "backend", "dt_s", "cars_per_world", "hull_m",
		"course", "course_sampling_spacing_m", "adapter_calls_per_car_per_tick",
		"course_collision_max_segments_per_chunk", "max_ticks_per_scenario", "car_ids", "scenarios", "limits",
		"logical_steps_per_physics_frame",
	]
	for key in required:
		if not value.has(key):
			return "missing recipe key: " + key
	if value.schema != "roadstorm.jolt_full_race.recipe.v1":
		return "invalid recipe schema"
	if value.engine_pin != "4.7.2.stable.official.ed1daf0bf":
		return "invalid engine pin"
	if value.backend != "Jolt Physics":
		return "invalid backend"
	if absf(float(value.dt_s) - Lab.DT) > 1e-12:
		return "invalid dt"
	if int(value.cars_per_world) != Lab.CAR_COUNT:
		return "invalid car count"
	if int(value.adapter_calls_per_car_per_tick) != 1:
		return "invalid adapter call count"
	if int(value.max_ticks_per_scenario) != Lab.MAX_TICKS:
		return "invalid tick bound"
	if int(value.logical_steps_per_physics_frame) < 1 or int(value.logical_steps_per_physics_frame) > 8:
		return "invalid logical steps per physics frame"
	if value.course != "content/courses/riviera_run.json":
		return "invalid course"
	if absf(float(value.course_sampling_spacing_m) - 2.0) > 1e-12:
		return "invalid sampling spacing"
	if int(value.course_collision_max_segments_per_chunk) != 1024:
		return "invalid collision chunk size"
	var ids: Array = value.car_ids
	if ids.size() != Lab.CAR_COUNT:
		return "invalid car id count"
	var unique := {}
	for id in ids:
		if str(id).is_empty() or unique.has(id):
			return "invalid or duplicate car id"
		unique[id] = true
	var hull: Array = value.hull_m
	if hull.size() != 3:
		return "invalid hull"
	var expected_hull := [Lab.HULL.x, Lab.HULL.y, Lab.HULL.z]
	for index in range(3):
		if absf(float(hull[index]) - float(expected_hull[index])) > 1e-6:
			return "hull disagrees with adapter"
	var scenarios: Array = value.scenarios
	if scenarios.size() != 2:
		return "invalid scenario count"
	for scenario in scenarios:
		if int(scenario.ticks) <= 0 or int(scenario.ticks) > Lab.MAX_TICKS:
			return "invalid scenario tick bound"
		if str(scenario.id).is_empty():
			return "empty scenario id"
	return ""


func _run() -> void:
	check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics", "pinned Jolt backend")
	var parsed_recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/jolt_full_race_lab/recipe.json"))
	var recipe_error := ""
	if parsed_recipe is Dictionary:
		recipe = parsed_recipe
		recipe_error = validate_recipe(recipe)
	else:
		recipe_error = "recipe is not an object"
	check(recipe_error.is_empty(), "recipe.valid:" + recipe_error)
	if not recipe_error.is_empty():
		_finish()
		return
	var course_data := _course()
	if course_data.is_empty():
		_finish()
		return
	var scenarios := _scenarios()
	var first_runs: Dictionary = {}
	for scenario in scenarios:
		var lab = Lab.build(self, course_data.table, course_data.scene, course_data.progress, FileAccess.get_sha256("res://tools/jolt_full_race_lab/recipe.json"))
		if not lab.failure.is_empty():
			check(false, lab.failure)
			lab.root.free()
			continue
		var result: Dictionary = await lab.run(self, scenario)
		results.append(result)
		first_runs[scenario.id] = result
		_check(lab, scenario, result, false)
		lab.root.free()
		await physics_frame
	for scenario in scenarios:
		var lab = Lab.build(self, course_data.table, course_data.scene, course_data.progress, FileAccess.get_sha256("res://tools/jolt_full_race_lab/recipe.json"))
		var replay: Dictionary = await lab.run(self, scenario)
		var first: Dictionary = first_runs[scenario.id]
		results.append(replay)
		_check(lab, scenario, replay, true)
		check(replay.events == first.events, scenario.id + ".replay_events_exact")
		check(replay.completion == first.completion, scenario.id + ".replay_completion_exact")
		check(replay.pose_samples == first.pose_samples, scenario.id + ".replay_pose_samples_exact")
		check(replay.pose_digest == first.pose_digest, scenario.id + ".replay_pose_digest_exact")
		check(replay.event_digest == first.event_digest, scenario.id + ".replay_event_digest_exact")
		check(replay.completion_digest == first.completion_digest, scenario.id + ".replay_completion_digest_exact")
		check(replay.ledger_digest == first.ledger_digest, scenario.id + ".replay_ledger_exact")
		check(replay.terminal_reason == first.terminal_reason, scenario.id + ".replay_terminal_exact")
		lab.root.free()
		await physics_frame
	_write_capture()
	_finish()


func _course() -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		check(false, "Riviera parse")
		return {}
	var sampled: Dictionary = ArcSampler.build_uniform_table(parsed.document, 2.0)
	if not bool(sampled.get("ok", false)):
		check(false, "Riviera arc sample")
		return {}
	var built: Dictionary = TransportFrame.build_closed_frame_table(sampled.table)
	if not bool(built.get("ok", false)):
		check(false, "Riviera transported frame table")
		return {}
	var baked: Dictionary = Baker.bake(built.frame_table, {
		"strip": {"max_segments_per_chunk": int(recipe.course_collision_max_segments_per_chunk)},
	})
	if not bool(baked.get("ok", false)):
		check(false, "Riviera bake")
		return {}
	var progress_result := Progress.build_progress(built.frame_table)
	if not bool(progress_result.get("ok", false)):
		check(false, "Riviera progress: " + str(progress_result.get("error", "")))
		return {}
	check(built.frame_table.closed, "Riviera closed course retained")
	return {"table": built.frame_table, "scene": baked.scene, "progress": progress_result.progress}


func _scenarios() -> Array:
	var output: Array = []
	for raw in recipe.scenarios:
		var scenario := Lab.Scenario.new()
		scenario.id = str(raw.id)
		scenario.max_ticks = int(raw.ticks)
		scenario.collision_enabled = bool(raw.collision_enabled)
		scenario.contact_demo = bool(raw.contact_demo)
		scenario.expect_contact = bool(raw.expect_contact)
		scenario.target_speed_m_s = float(recipe.target_speed_m_s)
		scenario.lookahead_m = float(recipe.lookahead_m)
		scenario.steps_per_frame = int(recipe.logical_steps_per_physics_frame)
		output.append(scenario)
	return output


func _check(lab, scenario, result: Dictionary, replay: bool) -> void:
	var prefix: String = scenario.id + (".replay" if replay else "")
	check(lab.bodies.size() == Lab.CAR_COUNT, prefix + ".exactly_one_hull")
	var expected_steps := int(result.ticks) * Lab.CAR_COUNT
	check(int(result.steps) == expected_steps or (not bool(result.pass) and int(result.steps) == expected_steps + Lab.CAR_COUNT), prefix + ".one_adapter_call_per_car_per_tick")
	check(int(result.ticks) <= scenario.max_ticks, prefix + ".fixed_tick_bound")
	check(result.course_digest.length() == 64, prefix + ".course_digest")
	check(int(result.course.collision_body_count) > 0, prefix + ".course_collision_retained")
	check(int(result.course.collision_shape_count) > 0, prefix + ".course_collision_shapes_retained")
	check(int(result.pose_sample_count) <= ceili(float(result.ticks) / Lab.POSE_SAMPLE_STRIDE) + 1, prefix + ".bounded_pose_samples")
	check(int(result.pose_trace_bytes) <= 8 * 1024 * 1024, prefix + ".bounded_pose_trace")
	var events: Array = result.events
	check(events.size() <= Lab.MAX_EVENTS, prefix + ".bounded_events")
	var ids := {}
	for event in events:
		check(event.event_id != "", prefix + ".event_identity")
		check(event.source_committed, prefix + ".source_committed")
		check(is_finite(float(event.severity_m_s)), prefix + ".finite_severity")
		check(_finite_array(event.post_contact_velocity_world_m_s), prefix + ".finite_velocity")
		check(_finite_array(event.contact_normal_world_m), prefix + ".finite_normal")
		ids[event.contact_id] = int(ids.get(event.contact_id, 0)) + 1
	for contact_id in ids:
		check(int(ids[contact_id]) == 2, prefix + ".paired_contact")
	check(result.contacts.size() <= Lab.MAX_CONTACTS, prefix + ".bounded_contacts")
	check(not result.contacts.is_empty() if events.size() > 0 else true, prefix + ".events_have_witnesses")
	if scenario.id == "full_race":
		check(bool(result.pass), prefix + ".required_full_lap:" + str(result.failure) + ":" + str(result.terminal_reason))
		check(bool(result.human_finished), prefix + ".human_finished")
		check(int(result.completion[0].gates) == int(result.course_gate_count), prefix + ".ordered_gates")
		check(events.is_empty(), prefix + ".single_car_has_no_pair_events")
		if bool(result.human_finished):
			check(float(result.completion[0].furthest_progress_m) >= float(result.lap_length_m), prefix + ".full_lap_distance")
	else:
		check(events.is_empty() and result.contacts.is_empty(), prefix + ".no_fabricated_events")
	for entry in result.completion:
		check(entry.size() > 0, prefix + ".completion_record")
		check(is_finite(float(entry.furthest_progress_m)), prefix + ".finite_progress")


func _write_capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return
	var path := ProjectSettings.globalize_path(args[0])
	var file := FileAccess.open(path, FileAccess.WRITE)
	check(file != null, "capture.file_opened")
	if file == null:
		return
	file.store_string(JSON.stringify({"schema": "roadstorm.jolt_full_race.capture.v1", "recipe": recipe, "results": results}, "\t"))
	file.close()
	check(FileAccess.get_file_as_bytes(path).size() <= 524288, "capture.bounded_512k")


func _finite_array(value) -> bool:
	for item in value:
		if not is_finite(float(item)):
			return false
	return true


func _finish() -> void:
	var hashes := {}
	for path in SOURCES:
		hashes[path] = FileAccess.get_sha256("res://" + path)
	var human: Dictionary = {}
	if not results.is_empty() and not results[0].completion.is_empty():
		human = results[0].completion[0]
	var summary := {
		"schema": "roadstorm.jolt_full_race.summary.v1",
		"pass": failures.is_empty(), "checks": checks, "checks_failed": failures.size(),
		"engine": Engine.get_version_info()["string"],
		"backend": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"cars": Lab.CAR_COUNT, "worlds_per_scenario": 1, "cases": results.size() / 2,
		"replayed_cases": results.size() / 2, "max_ticks": Lab.MAX_TICKS,
		"human_finished": bool(human.get("finished", false)),
		"human_furthest_progress_m": float(human.get("furthest_progress_m", 0.0)),
		"sources_sha256": hashes, "production_integration": false,
		"m1_8_acceptance": false, "m4_5_acceptance": false,
		"cross_platform_determinism": false,
	}
	print("JOLT_FULL_SUMMARY ", JSON.stringify(summary))
	for result in results:
		print("JOLT_FULL_RESULT ", JSON.stringify({
			"id": result.id, "pass": result.pass, "failure": result.failure,
			"terminal_reason": result.terminal_reason, "ticks": result.ticks, "steps": result.steps,
			"events": result.events.size(), "contacts": result.contacts,
			"human_finished": result.human_finished,
			"human_furthest_progress_m": result.human_furthest_progress_m,
			"completion": result.completion, "ledger_digest": result.ledger_digest,
			"event_digest": result.event_digest, "completion_digest": result.completion_digest,
			"pose_digest": result.pose_digest, "course_digest": result.course_digest,
			"recipe_digest": result.recipe_digest, "elapsed_ms": result.elapsed_ms,
		}))
	print("JOLT_FULL_FAILURES ", JSON.stringify(failures))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)
