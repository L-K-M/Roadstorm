extends SceneTree
## Deliberate-failure probe. It runs one real negative control, then records a
## deliberately false assertion so the runner can prove a failed check makes
## the lab fail. Exit 3 means the probe ran and reported its failure; any other
## exit code means the probe itself is broken.

const Support := preload("res://tools/course_scenery_source_lab/scenery_lab_support.gd")
const Scenery := preload("res://src/course/course_scenery_source.gd")


func _initialize() -> void:
	var case := Support.Case.new("deliberate_failure")
	var document := Support.decode(Support.recipe_text("riviera_run"))
	document["landmarks"][0]["lateral_offset_m"] = 2.0
	var road := Support.road_from_dictionary(Support.decode(Support.road_text("riviera_run")))
	var result := Support.run_document(document, road)
	case.equal(str(result.get("code_name", "none")), "landmark_in_corridor", "an in-corridor landmark is refused")
	case.check(false, "deliberate failure: a failed assertion must fail the lab")
	var report := case.result()
	report["schema"] = "roadstorm.course_scenery_source_lab.failure_probe.v1"
	print("COURSE_SCENERY_SOURCE_FAILURE_PROBE ", JSON.stringify(report))
	print("CHECKS_TOTAL=", report["checks"], " CHECKS_FAILED=", report["checks_failed"])
	quit(3)
