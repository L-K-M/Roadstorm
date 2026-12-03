extends SceneTree
## Proves the profile lab's guards can fail. Passes (exit 0) only when every
## tampering below is detected:
##   * recipes with two chunk sizes, one car count, a missing per-query
##     variant or a wrong engine pin are refused by `validate_recipe`;
##   * two short flat-bay runs whose controller differs produce different pose
##     digests, so the profile's fresh-world and parity equality checks would
##     catch a perturbed run, while an identical rerun keeps the digest.

const Runner := preload("res://tools/jolt_profile_lab/run_profile.gd")
const Lab := preload("res://tools/jolt_profile_lab/jolt_profile_lab.gd")

var detected: Array[String] = []
var missed: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, name: String) -> void:
	if ok:
		detected.append(name)
	else:
		missed.append(name)


func _run() -> void:
	var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Runner.RECIPE_PATH))
	_expect(Runner.validate_recipe(recipe).is_empty(), "committed_recipe_accepted")
	var two_chunks := recipe.duplicate(true)
	two_chunks.collision_chunk_sizes = [32, 1024]
	_expect(not Runner.validate_recipe(two_chunks).is_empty(), "two_chunk_sizes_refused")
	var one_count := recipe.duplicate(true)
	one_count.car_counts = [8]
	_expect(not Runner.validate_recipe(one_count).is_empty(), "single_car_count_refused")
	var no_per_query := recipe.duplicate(true)
	no_per_query.variants = no_per_query.variants.slice(0, 3)
	_expect(not Runner.validate_recipe(no_per_query).is_empty(), "missing_per_query_variant_refused")
	var wrong_pin := recipe.duplicate(true)
	wrong_pin.engine_pin = "4.7.1.stable.official.000000000"
	_expect(not Runner.validate_recipe(wrong_pin).is_empty(), "wrong_engine_pin_refused")

	var course: Lab.Course = Lab.prepare_flat("straight", "sweeper", 30.0, 7.0, 1.6, 10.0)
	_expect(course.failure.is_empty(), "flat_course_prepared")
	var digests: Array[String] = []
	for lookahead in [12.0, 12.0, 6.0]:
		var spec := Lab.RunSpec.new()
		spec.course = course
		spec.span_id = "bend"
		spec.cars = 1
		spec.label = "probe.lookahead_%.0f" % lookahead
		spec.warmup_ticks = 5
		spec.measured_ticks = 120
		spec.lookahead_m = lookahead
		var lab = Lab.new()
		lab.setup(self, spec)
		var result: Dictionary = await lab.run(self)
		lab.free_world()
		await physics_frame
		digests.append(str(result.get("pose_digest", "")))
	_expect(digests[0] == digests[1], "identical_rerun_digest_equal")
	_expect(digests[0] != digests[2], "perturbed_run_digest_differs")
	var passed := missed.is_empty()
	print("JOLT_PROFILE_FAILURE_PROBE ", JSON.stringify({
		"pass": passed, "detected": detected, "missed": missed,
	}))
	quit(0 if passed else 1)
