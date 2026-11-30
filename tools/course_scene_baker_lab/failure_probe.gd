extends SceneTree
## Deliberate failing-check proof for the course scene baker laboratory.
## Exit code 3 is deliberately distinctive: a passing run of this probe would
## mean the lab cannot detect a failing check.
##
## The first two checks are real negative controls: a null table is refused as
## bad_table and a scene with no collision owner is refused as
## missing_collision_owner. The final check is an intentional failure.

const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")
const Checks := preload("res://tools/course_scene_baker_lab/course_scene_baker_checks.gd")


func _initialize() -> void:
	var probe_case := Checks.Case.new()
	probe_case.name = "deliberate_failure"
	probe_case.check(true, "control check passes")

	var null_result: Dictionary = CourseSceneBaker.bake(null)
	probe_case.check(
		not bool(null_result.get("ok", true))
		and str(null_result.get("code_name", "")) == "bad_table",
		"a null table is refused as bad_table"
	)

	var table := Checks.load_table(
		Checks.OPEN_STRAIGHT_PATH, Checks.OPEN_SPACING_M, false
	)
	var no_collision: Dictionary = CourseSceneBaker.bake(table, {"collision_owners": []})
	probe_case.check(
		not bool(no_collision.get("ok", true))
		and str(no_collision.get("code_name", "")) == "missing_collision_owner",
		"a scene with no collision owner is refused as missing_collision_owner"
	)

	probe_case.check(false, "deliberate failure: a failing assertion must fail the run")

	var report := {
		"schema": "roadstorm.course_scene_baker_lab.failure_probe.v1",
		"checks": probe_case.checks,
		"failures": probe_case.failures.duplicate(),
		"pass": probe_case.failures.is_empty(),
	}
	print("COURSE_SCENE_BAKER_FAILURE_PROBE ", JSON.stringify(report))
	print("CHECKS_TOTAL=", probe_case.checks, " CHECKS_FAILED=", probe_case.failures.size())
	quit(3)
