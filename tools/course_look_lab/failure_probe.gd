extends SceneTree
## Deliberate failure control: rc 3 proves that a failed check is detectable.

const CourseLook := preload("res://src/course/course_look.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	var refused := CourseLook.load_look("course.no_such_course")
	_check(not bool(refused["ok"]), "unknown course must refuse")
	_check(not refused.has("look"), "refusal must not return a look")
	_check(false, "deliberate failing-check sentinel")
	print("COURSE_LOOK_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.course_look_lab.failure_probe.v1",
		"pass": failures == 0, "checks": checks, "checks_failed": failures,
		"deliberate_failure": "failing-check sentinel",
	}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures)
	quit(3)


func _check(p_condition: bool, p_label: String) -> void:
	checks += 1
	if not p_condition:
		failures += 1
		print("PROBE_FAIL ", p_label)
