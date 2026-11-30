extends SceneTree
## Deliberate failing-check control for the course-preview laboratory.
##
## Runs one real refusal assertion and one intentional failing check, prints
## COURSE_PREVIEW_FAILURE_PROBE and exits the distinctive rc 3. A zero exit
## would mean failing checks are not detectable.

const ChecksScript = preload("res://tools/course_preview/course_preview_checks.gd")
const CoursePreviewFlythrough = preload(
	"res://tools/course_preview/course_preview_flythrough.gd"
)


func _initialize() -> void:
	var probe := ChecksScript.Case.new()
	probe.name = "failure_probe"
	var refusal := CoursePreviewFlythroughRefusal()
	probe.check(
		not bool(refusal["ok"]) and str(refusal["code_name"]) == "bad_table",
		"a non-table flythrough input is refused as bad_table"
	)
	probe.check(false, "deliberate control failure")
	var result := probe.result()
	print("COURSE_PREVIEW_FAILURE_PROBE ", JSON.stringify(result))
	print("CHECKS_TOTAL=", result["checks"], " CHECKS_FAILED=", result["checks_failed"])
	quit(3)


func CoursePreviewFlythroughRefusal() -> Dictionary:
	# Kept as a function so the probe's deliberate failure cannot hide a real
	# refusal regression behind it.
	return CoursePreviewFlythrough.build_path({})
