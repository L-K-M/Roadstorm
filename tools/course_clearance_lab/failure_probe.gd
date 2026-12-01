extends SceneTree
## Deliberate failing-check proof. Exit 3 means the probe itself ran, not PASS.

const Checks := preload("res://tools/course_clearance_lab/course_clearance_checks.gd")
const CourseClearance := preload("res://src/course/course_clearance.gd")
const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")


func _initialize() -> void:
	var case := Checks.Case.new()
	case.name = "deliberate_failure"
	case.check(true, "control assertion passes")
	var scene: CourseSceneBaker.SceneDescription = CourseSceneBaker.bake(Checks._riviera_table())["scene"]
	var bad: Dictionary = CourseClearance.validate(scene, Checks.load_cars(), {
		CourseClearance.OPTION_ANCHOR_RECOVERY_OVERRIDES: {0: {"search_backward_m": 0.0}},
	})
	case.check(not bool(bad.get("ok", true)), "zero-length backward search is rejected")
	case.check(false, "deliberate failure: a failed assertion must fail the lab")
	var report := {
		"schema": "roadstorm.course_clearance_lab.failure_probe.v1",
		"checks": case.checks, "failures": case.failures.duplicate(),
		"pass": case.failures.is_empty(),
	}
	print("COURSE_CLEARANCE_FAILURE_PROBE ", JSON.stringify(report))
	print("CHECKS_TOTAL=", case.checks, " CHECKS_FAILED=", case.failures.size())
	quit(3)
