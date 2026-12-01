extends SceneTree
## Deliberate failure control: rc 3 proves that a failed check is detectable.

const CourseSceneInstance := preload("res://src/course/course_scene_instance.gd")

var checks := 0
var failures := 0

func _initialize() -> void:
	var bad := CourseSceneInstance.instantiate(null)
	_check(not bool(bad["ok"]), "invalid description must refuse")
	_check(bad["root"] == null, "refusal must not leak a root")
	_check(false, "deliberate failing-check sentinel")
	print("COURSE_SCENE_INSTANCE_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.course_scene_instance_lab.failure_probe.v1",
		"pass": failures == 0, "checks": checks, "checks_failed": failures,
		"deliberate_failure": "failing-check sentinel",
	}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures)
	quit(3)

func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		print("PROBE_FAIL ", label)
