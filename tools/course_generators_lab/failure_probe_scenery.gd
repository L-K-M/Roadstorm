extends SceneTree
## Deliberate failing-check proof for the extended course-generators laboratory.
## Exit code 3 is deliberately distinctive: a passing run of this probe would
## mean the lab cannot detect a failing check.
##
## The first check is a real negative control (a null table must be refused by
## the tree generator), so the probe also proves the scenery refusal path is
## exercised. The second check is an intentional failure.

const CourseTreeGenerator := preload(
	"res://src/course/generators/course_tree_generator.gd"
)
const CourseGeneratorContract := preload(
	"res://src/course/generators/course_generator_contract.gd"
)
const BaseChecks = preload(
	"res://tools/course_generators_lab/course_generators_checks.gd"
)


func _initialize() -> void:
	var probe_case := BaseChecks.Case.new()
	probe_case.name = "deliberate_failure_scenery"
	probe_case.check(true, "control check passes")
	var refusal: Dictionary = CourseTreeGenerator.generate(null)
	probe_case.check(
		not bool(refusal.get("ok", true))
			and int(refusal.get("code", -1)) == CourseGeneratorContract.Refusal.BAD_TABLE,
		"a null table is refused as bad_table by the tree generator"
	)
	probe_case.check(false, "deliberate failure: a failing assertion must fail the run")
	var report := {
		"schema": "roadstorm.course_generators_lab.failure_probe.v1",
		"checks": probe_case.checks,
		"failures": probe_case.failures.duplicate(),
		"pass": probe_case.failures.is_empty(),
	}
	print("COURSE_GENERATORS_FAILURE_PROBE ", JSON.stringify(report))
	print(
		"CHECKS_TOTAL=",
		probe_case.checks,
		" CHECKS_FAILED=",
		probe_case.failures.size()
	)
	quit(3)
