extends SceneTree
## Jolt profile laboratory entry point. Measurement only.
##
## Runs the recipe matrix (Riviera at every collision chunk size plus the flat
## HandlingLab control; start span and bend; 1 and 8 cars; four variants),
## the kinematic RaceSimulation comparison and the frame-access
## micro-measurements, then prints one JSON row per run and a summary.
##
## Checks fail the run when a measurement cannot be trusted: an adapter
## refusal, a missing physics frame, a fresh-world digest mismatch, a mirror
## that no longer matches the committed adapter, or a kinematic loop that no
## longer matches `RaceSimulation.run()`. Whether a variant meets the 4 ms
## budget is a reported measurement, not a check.
##
## User arguments (after `--`): an optional capture path, and `--quick` for a
## development smoke run (only the largest chunk size plus the flat control,
## every check still applied). A quick run is marked in the summary and is not
## acceptance evidence because it omits chunk sizes.

const Lab := preload("res://tools/jolt_profile_lab/jolt_profile_lab.gd")
const Kinematic := preload("res://tools/jolt_profile_lab/kinematic_profile.gd")
const FullRaceLab := preload("res://tools/jolt_full_race_lab/jolt_full_race_lab.gd")
## Ticks timed on the committed one-car full-race lab (after 30 warmup ticks).
const EXISTING_LAB_TICKS := 300
const RoadSource := preload("res://src/course/road_source.gd")
const ArcSampler := preload("res://src/course/road_arc_sampler.gd")
const TransportFrame := preload("res://src/course/road_transport_frame.gd")
const Progress := preload("res://src/course/course_progress.gd")
const RECIPE_PATH := "res://tools/jolt_profile_lab/recipe.json"
const SCHEMA := "roadstorm.jolt_profile_lab.recipe.v1"
const ENGINE_PIN := "4.7.2.stable.official.ed1daf0bf"
const SOURCES := [
	"src/simulation/motor_body_adapter.gd", "src/simulation/arcade_motor.gd",
	"src/course/road_transport_frame.gd", "src/course/course_scene_baker.gd",
	"src/course/course_scene_instance.gd", "src/course/road_strip_baker.gd",
	"src/course/course_progress.gd", "src/race/race_simulation.gd",
	"src/laboratory/handling_lab_builder.gd", "content/courses/riviera_run.json",
	"tools/jolt_profile_lab/jolt_profile_lab.gd", "tools/jolt_profile_lab/profiled_adapter.gd",
	"tools/jolt_profile_lab/kinematic_profile.gd", "tools/jolt_profile_lab/run_profile.gd",
	"tools/jolt_profile_lab/recipe.json", "tools/jolt_full_race_lab/jolt_full_race_lab.gd",
]

var checks := 0
var failures: Array[String] = []
var recipe: Dictionary = {}
var quick := false
var capture_path := ""
var rows: Array[Dictionary] = []
var raw: Array[Dictionary] = []
var kinematic: Dictionary = {}
var micro: Dictionary = {}
var existing_lab: Dictionary = {}
var started_ms := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)


## "major.minor.patch.status.build.hash9", the form the toolchain pin uses.
static func engine_identity() -> String:
	var info := Engine.get_version_info()
	return "%d.%d.%d.%s.%s.%s" % [
		int(info.major), int(info.minor), int(info.patch), str(info.status),
		str(info.build), str(info.hash).left(9)]


## Pure recipe validation shared with the failure probe.
static func validate_recipe(value: Variant) -> String:
	if typeof(value) != TYPE_DICTIONARY:
		return "recipe is not an object"
	var r: Dictionary = value
	for key in ["schema", "engine_pin", "backend", "dt_s", "hull_m", "support_clearance_m",
			"course", "course_sampling_spacing_m", "collision_chunk_sizes", "car_counts", "spans",
			"riviera_bend", "flat_bays", "grid", "controller", "warmup_ticks", "measured_ticks",
			"ticks_per_physics_frame", "low_processor_sleep_usec", "variants", "budget_p99_ms",
			"kinematic", "micro", "limits"]:
		if not r.has(key):
			return "missing recipe key: " + key
	if r.schema != SCHEMA:
		return "invalid recipe schema"
	if r.engine_pin != ENGINE_PIN:
		return "invalid engine pin"
	if r.backend != "Jolt Physics":
		return "invalid backend"
	if absf(float(r.dt_s) - Lab.DT) > 1e-12:
		return "invalid dt"
	var hull: Array = r.hull_m
	if hull.size() != 3 or Vector3(float(hull[0]), float(hull[1]), float(hull[2])) != Lab.HULL:
		return "hull disagrees with the lab"
	if absf(float(r.support_clearance_m) - Lab.REST_CLEARANCE_M) > 1e-12:
		return "support clearance disagrees with the lab"
	if r.course != "content/courses/riviera_run.json":
		return "invalid course"
	var chunks: Array = r.collision_chunk_sizes
	if chunks.size() < 3:
		return "at least three collision chunk sizes are required"
	var seen := {}
	for chunk in chunks:
		if int(chunk) < 1 or int(chunk) > 1024 or seen.has(int(chunk)):
			return "collision chunk sizes must be unique and in 1..1024"
		seen[int(chunk)] = true
	var counts: Array = []
	for count in r.car_counts:
		counts.append(int(count))
	counts.sort()
	if counts != [1, 8]:
		return "car counts must be exactly 1 and 8"
	if r.spans != ["start", "bend"]:
		return "spans must be start and bend"
	var warmup := int(r.warmup_ticks)
	var measured := int(r.measured_ticks)
	if warmup < 0 or measured < 100 or warmup + measured > Lab.MAX_TICKS:
		return "tick counts out of range (measured >= 100, total <= %d)" % Lab.MAX_TICKS
	if int(r.grid.contact_car_index) != Lab.CONTACT_CAR_INDEX:
		return "contact car index disagrees with the lab"
	if float(r.grid.contact_target_speed_m_s) <= float(r.controller.target_speed_m_s):
		return "contact car must target a higher speed than the pack"
	if int(r.ticks_per_physics_frame) != 1:
		return "one logical tick per physics frame is required"
	if float(r.budget_p99_ms) != 4.0:
		return "budget must be the BENCHMARKS 4 ms p99"
	var ids := []
	for variant in r.variants:
		ids.append(str(variant.id))
	if ids != ["mirror_cached", "mirror_cached_repeat", "committed_cached", "mirror_per_query"]:
		return "variants must be mirror_cached, mirror_cached_repeat, committed_cached, mirror_per_query"
	if int(r.kinematic.cars) != 8 or int(r.kinematic.max_ticks) < 1:
		return "kinematic comparison must run eight cars"
	return ""


func _run() -> void:
	started_ms = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg == "--quick":
			quick = true
		elif capture_path.is_empty():
			capture_path = arg
	var engine := engine_identity()
	check(engine == ENGINE_PIN, "engine.pinned:" + engine)
	check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics", "engine.jolt_backend")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECIPE_PATH))
	var recipe_error := validate_recipe(parsed)
	check(recipe_error.is_empty(), "recipe.valid:" + recipe_error)
	if not recipe_error.is_empty():
		_finish()
		return
	recipe = parsed
	var original_sleep := OS.low_processor_usage_mode_sleep_usec
	# Headless frames otherwise sleep up to this many microseconds each, which
	# would land inside the measured engine-step window. Process-local only.
	OS.low_processor_usage_mode_sleep_usec = int(recipe.low_processor_sleep_usec)
	_micro()
	var chunk_sizes: Array = recipe.collision_chunk_sizes
	var measured := int(recipe.measured_ticks)
	if quick:
		chunk_sizes = [chunk_sizes[chunk_sizes.size() - 1]]
	var courses: Array = []
	for chunk in chunk_sizes:
		courses.append(int(chunk))
	courses.append(-1)
	for entry in courses:
		var course: Lab.Course = _prepare(int(entry))
		check(course.failure.is_empty(), "course.%s.prepared:%s" % [course.id, course.failure])
		if not course.failure.is_empty():
			continue
		if course.chunk == 1024:
			await _existing_full_race_lab(course)
		for span_id in recipe.spans:
			for cars in recipe.car_counts:
				await _run_group(course, str(span_id), int(cars), measured)
	await _kinematic()
	OS.low_processor_usage_mode_sleep_usec = original_sleep
	_finish()


func _prepare(chunk: int) -> Lab.Course:
	var grid: Dictionary = recipe.grid
	if chunk < 0:
		return Lab.prepare_flat(
			str(recipe.flat_bays.start), str(recipe.flat_bays.bend),
			float(recipe.flat_bays.front_row_station_m), float(grid.row_spacing_m),
			float(grid.lane_m), float(grid.rolling_speed_m_s))
	return Lab.prepare_riviera(
		chunk, float(recipe.course_sampling_spacing_m),
		str(recipe.riviera_bend.section_id), float(recipe.riviera_bend.front_row_before_section_m),
		float(grid.row_spacing_m), float(grid.lane_m), float(grid.rolling_speed_m_s))


func _run_group(course: Lab.Course, span_id: String, cars: int, measured: int) -> void:
	var digests := {}
	for variant in recipe.variants:
		if bool(variant.get("riviera_only", false)) and course.kind != "riviera":
			continue
		var spec := Lab.RunSpec.new()
		spec.course = course
		spec.span_id = span_id
		spec.cars = cars
		spec.label = "%s.%s.%dcar.%s" % [course.id, span_id, cars, str(variant.id)]
		spec.frame_access = Lab.FrameAccess.PER_QUERY if str(variant.frame_access) == "per_query" else Lab.FrameAccess.CACHED
		spec.adapter_path = Lab.AdapterPath.COMMITTED if str(variant.adapter_path) == "committed" else Lab.AdapterPath.MIRROR
		spec.warmup_ticks = int(recipe.warmup_ticks)
		spec.measured_ticks = measured
		spec.target_speed_m_s = float(recipe.controller.target_speed_m_s)
		spec.lookahead_m = float(recipe.controller.lookahead_m)
		spec.steer_gain = float(recipe.controller.steer_gain)
		spec.contact_target_speed_m_s = float(recipe.grid.contact_target_speed_m_s)
		spec.attribute = str(variant.id) == "mirror_cached" and cars == 8 and span_id == "start"
		var lab = Lab.new()
		lab.setup(self, spec)
		var result: Dictionary = await lab.run(self)
		lab.free_world()
		await physics_frame
		var row := _summarize(result, str(variant.id))
		rows.append(row)
		print("JOLT_PROFILE_RUN ", JSON.stringify(row))
		check(bool(result.get("pass", false)), spec.label + ".no_refusal:" + str(result.get("failure", "")))
		if not bool(result.get("pass", false)):
			continue
		check(int(result.measured_ticks) == measured, spec.label + ".measured_ticks")
		check(int(result.counters.physics_frames) == int(result.ticks), spec.label + ".one_physics_frame_per_tick")
		if cars == 8 and span_id == "start":
			check(int(result.counters.contact_car_ticks) > 0, spec.label + ".contact_path_exercised")
		digests[str(variant.id)] = str(result.pose_digest)
		raw.append({"label": spec.label, "tick_total_us": result.per_tick.tick_total,
			"tick_work_us": result.per_tick.tick_work, "engine_step_us": result.per_tick.engine_step})
	var prefix := "%s.%s.%dcar" % [course.id, span_id, cars]
	var reference := str(digests.get("mirror_cached", ""))
	check(not reference.is_empty(), prefix + ".reference_digest")
	check(digests.get("mirror_cached_repeat", "") == reference, prefix + ".fresh_world_repeat_digest_equal")
	check(digests.get("committed_cached", "") == reference, prefix + ".mirror_matches_committed_adapter")
	if course.kind == "riviera":
		check(digests.get("mirror_per_query", "") == reference, prefix + ".per_query_frame_access_same_digest")


func _summarize(result: Dictionary, variant: String) -> Dictionary:
	var row := {
		"label": result.get("label", ""), "variant": variant, "pass": result.get("pass", false),
		"failure": result.get("failure", ""),
	}
	if not result.has("per_tick"):
		return row
	for key in ["course", "kind", "chunk", "span", "cars", "frame_access", "adapter_path",
			"ticks", "warmup_ticks", "measured_ticks", "pose_digest", "wall_ms", "frame_count",
			"static_bodies", "counters", "attribution", "span_description"]:
		row[key] = result[key]
	var tick := {}
	for phase in result.per_tick:
		tick[phase] = stats(result.per_tick[phase])
	var car := {}
	for phase in result.per_car:
		car[phase] = stats(result.per_car[phase])
	row["per_tick_us"] = tick
	row["per_car_us"] = car
	var budget_us := float(recipe.budget_p99_ms) * 1000.0
	row["tick_total_p99_ms"] = float(tick.tick_total.p99) / 1000.0
	row["tick_work_p99_ms"] = float(tick.tick_work.p99) / 1000.0
	row["meets_budget_p99"] = float(tick.tick_total.p99) <= budget_us
	return row


static func stats(values: Array) -> Dictionary:
	if values.is_empty():
		return {"n": 0}
	var sorted := values.duplicate()
	sorted.sort()
	var total := 0.0
	for value in sorted:
		total += float(value)
	return {
		"n": sorted.size(), "mean": total / sorted.size(),
		"p50": _rank(sorted, 50.0), "p95": _rank(sorted, 95.0), "p99": _rank(sorted, 99.0),
		"max": float(sorted[sorted.size() - 1]),
	}


static func _rank(sorted: Array, percentile: float) -> float:
	var rank := int(ceil(percentile / 100.0 * sorted.size()))
	return float(sorted[clampi(rank - 1, 0, sorted.size() - 1)])


## Times the committed `JoltFullRaceLab._step_and_keep()` unchanged, one
## car on the same 1,024-segment Riviera bake that lab uses. This is the code
## path behind the original throughput observation; the matrix above splits
## it into phases.
func _existing_full_race_lab(course: Lab.Course) -> void:
	var lab = FullRaceLab.build(self, course.table, course.scene, course.progress, "jolt_profile_lab")
	check(lab.failure.is_empty(), "existing_full_race_lab.built:" + str(lab.failure))
	if not lab.failure.is_empty():
		lab.root.free()
		return
	var scenario := FullRaceLab.Scenario.new()
	scenario.max_ticks = EXISTING_LAB_TICKS + 30
	scenario.target_speed_m_s = float(recipe.controller.target_speed_m_s)
	scenario.lookahead_m = float(recipe.controller.lookahead_m)
	scenario.expect_contact = false
	check(lab.place(scenario), "existing_full_race_lab.placed")
	for _settle in range(5):
		await physics_frame
	var step_us: Array = []
	var engine_us: Array = []
	for tick in range(EXISTING_LAB_TICKS + 30):
		var t0 := Time.get_ticks_usec()
		var ok: bool = lab._step_and_keep()
		var t1 := Time.get_ticks_usec()
		await physics_frame
		var t2 := Time.get_ticks_usec()
		if not ok:
			check(false, "existing_full_race_lab.step:" + str(lab.failure))
			break
		if tick >= 30:
			step_us.append(t1 - t0)
			engine_us.append(t2 - t1)
	lab.root.free()
	await physics_frame
	existing_lab = {
		"lab": "tools/jolt_full_race_lab JoltFullRaceLab._step_and_keep()", "cars": 1,
		"chunk": course.chunk, "measured_ticks": step_us.size(),
		"step_us": stats(step_us), "engine_step_us": stats(engine_us),
	}
	check(step_us.size() == EXISTING_LAB_TICKS, "existing_full_race_lab.measured_ticks")
	print("JOLT_PROFILE_EXISTING_LAB ", JSON.stringify(existing_lab))


func _kinematic() -> void:
	var settings: Dictionary = recipe.kinematic
	var prepared := Kinematic.prepare(float(settings.course_sampling_spacing_m))
	check(bool(prepared.get("ok", false)), "kinematic.prepared:" + str(prepared.get("error", "")))
	if not bool(prepared.get("ok", false)):
		return
	var max_ticks := int(settings.max_ticks)
	var first := Kinematic.run_timed(prepared, max_ticks)
	await process_frame
	var second := Kinematic.run_timed(prepared, max_ticks)
	await process_frame
	var reference := Kinematic.run_reference(prepared, max_ticks)
	check(bool(first.get("pass", false)), "kinematic.first:" + str(first.get("failure", "")))
	check(bool(second.get("pass", false)), "kinematic.second:" + str(second.get("failure", "")))
	check(bool(reference.get("pass", false)), "kinematic.reference_run")
	check(first.get("digest", "a") == second.get("digest", "b"), "kinematic.fresh_sim_repeat_digest_equal")
	check(first.get("digest", "a") == reference.get("digest", "c"), "kinematic.loop_matches_run_digest")
	var budget_us := float(recipe.budget_p99_ms) * 1000.0
	kinematic = {
		"cars": 8, "course_sampling_spacing_m": settings.course_sampling_spacing_m,
		"frame_count": prepared.frame_count, "max_ticks": max_ticks,
		"runs": [],
		"reference_digest": reference.get("digest", ""), "reference_wall_ms": reference.get("wall_ms", 0),
	}
	for run in [first, second]:
		var entry := {
			"pass": run.get("pass", false), "finished": run.get("finished", false),
			"capped": run.get("capped", false), "logical_ticks": run.get("logical_ticks", 0),
			"race_ticks": run.get("race_ticks", 0), "finish_count": run.get("finish_count", 0),
			"dnf_count": run.get("dnf_count", 0), "digest": run.get("digest", ""),
			"countdown_us": stats(run.get("countdown_us", [])),
			"running_us": stats(run.get("running_us", [])),
			"replan_us": stats(run.get("replan_us", [])),
			"steady_us": stats(run.get("steady_us", [])),
		}
		entry["running_p99_ms"] = float(entry.running_us.get("p99", 0.0)) / 1000.0
		entry["meets_budget_p99"] = float(entry.running_us.get("p99", INF)) <= budget_us
		kinematic.runs.append(entry)
	print("JOLT_PROFILE_KINEMATIC ", JSON.stringify(kinematic))


## Frame-access costs that explain the per-query variant directly.
func _micro() -> void:
	var reps := int(recipe.micro.frames_copy_reps)
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	var tables := {}
	for spacing in recipe.micro.kinematic_frame_spacings_m:
		var sampled: Dictionary = ArcSampler.build_uniform_table(parsed.document, float(spacing))
		var built: Dictionary = TransportFrame.build_closed_frame_table(sampled.table)
		var table = built.frame_table
		var t0 := Time.get_ticks_usec()
		for _rep in range(reps):
			var _copy: Array = table.frames
		var frames_us := float(Time.get_ticks_usec() - t0) / reps
		var progress = Progress.build_progress(table).progress
		var t1 := Time.get_ticks_usec()
		for _rep in range(reps):
			var _samples: Array = progress.progress_samples
		var samples_us := float(Time.get_ticks_usec() - t1) / reps
		tables["%.0fm" % float(spacing)] = {
			"frame_count": table.frame_count,
			"frame_table_frames_getter_us": frames_us,
			"progress_samples_getter_us": samples_us,
			"progress_sample_count": progress.progress_sample_count,
		}
	var t2 := Time.get_ticks_usec()
	for _rep in range(200):
		var _tuning := Lab._make_tuning()
		var config := MotorBodyAdapter.Config.new()
		config.hull_size_m = Lab.HULL
	var tuning_us := float(Time.get_ticks_usec() - t2) / 200.0
	micro = {"reps": reps, "tables": tables, "tuning_and_config_rebuild_us": tuning_us,
		"existing_full_race_lab_frames_reads_per_car_tick": 5}
	print("JOLT_PROFILE_MICRO ", JSON.stringify(micro))


func _finish() -> void:
	var hashes := {}
	for path in SOURCES:
		hashes[path] = FileAccess.get_sha256("res://" + path)
	var verdict := []
	for row in rows:
		if int(row.get("cars", 0)) == 8 and row.has("tick_total_p99_ms"):
			verdict.append({"label": row.label, "tick_total_p99_ms": row.tick_total_p99_ms,
				"tick_work_p99_ms": row.tick_work_p99_ms, "meets_budget_p99": row.meets_budget_p99})
	var summary := {
		"schema": "roadstorm.jolt_profile_lab.summary.v1",
		"pass": failures.is_empty(), "checks": checks, "checks_failed": failures.size(),
		"quick": quick, "engine": engine_identity(),
		"backend": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"processor": OS.get_processor_name(), "processor_count": OS.get_processor_count(),
		"runs": rows.size(), "wall_s": (Time.get_ticks_msec() - started_ms) / 1000.0,
		"eight_car_budget": verdict, "sources_sha256": hashes,
		"production_integration": false, "src_changes": false,
	}
	print("JOLT_PROFILE_SUMMARY ", JSON.stringify(summary))
	print("JOLT_PROFILE_FAILURES ", JSON.stringify(failures))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	if not capture_path.is_empty():
		var path := ProjectSettings.globalize_path(capture_path)
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			failures.append("capture.open")
			print("CAPTURE_FAILED ", path)
		else:
			file.store_string(JSON.stringify({
				"schema": "roadstorm.jolt_profile_lab.capture.v1", "recipe": recipe,
				"summary": summary, "runs": rows, "raw_per_tick": raw,
				"kinematic": kinematic, "micro": micro, "existing_full_race_lab": existing_lab,
			}))
			file.close()
			var size := FileAccess.get_file_as_bytes(path).size()
			if size > int(recipe.get("limits", {}).get("capture_bytes", 4194304)):
				failures.append("capture.bounded")
			print("CAPTURE_BYTES=", size)
	quit(0 if failures.is_empty() else 1)
