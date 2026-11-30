extends SceneTree
## Headless entry point for the extended M2.4 course-generator laboratory.
##
## It runs the committed terrain/tunnel/barrier cases and the bridge/tree/cliff/
## sign cases in one cohort, prints one COURSE_GENERATORS_LAB_CASE line per
## case, then COURSE_GENERATORS_LAB_SUMMARY and CHECKS_TOTAL/CHECKS_FAILED, and
## exits 0/1. This validates only plain generator mesh/scenery data; it is not
## M2.4 or milestone acceptance.

const BaseChecks = preload("res://tools/course_generators_lab/course_generators_checks.gd")
const SceneryChecks = preload("res://tools/course_generators_lab/course_scenery_checks.gd")


func _initialize() -> void:
	var base := BaseChecks.new()
	var base_summary: Dictionary = base.run_all()
	var scenery := SceneryChecks.new()
	var scenery_summary: Dictionary = scenery.run_scenery_all()

	var merged := {
		"schema": "roadstorm.course_generators_lab.summary.v1",
		"pass": bool(base_summary["pass"]) and bool(scenery_summary["pass"]),
		"cases": int(base_summary["cases"]) + int(scenery_summary["cases"]),
		"cases_passed": int(base_summary["cases_passed"]) + int(scenery_summary["cases_passed"]),
		"checks": int(base_summary["checks"]) + int(scenery_summary["checks"]),
		"checks_failed": int(base_summary["checks_failed"]) + int(scenery_summary["checks_failed"]),
		"inputs": (base_summary["inputs"] as Array) + (scenery_summary["inputs"] as Array),
		"case_results": (base_summary["case_results"] as Array) + (scenery_summary["case_results"] as Array),
	}

	print("COURSE_GENERATORS_LAB_SUMMARY ", JSON.stringify(merged))
	print("CHECKS_TOTAL=", merged["checks"], " CHECKS_FAILED=", merged["checks_failed"])

	var out_path := _summary_out_path()
	if not out_path.is_empty() and bool(merged["pass"]):
		_write_summary(out_path, merged)

	quit(0 if bool(merged["pass"]) else 1)


func _summary_out_path() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--summary-out="):
			return arg.substr("--summary-out=".length())
	return ""


func _write_summary(path: String, summary: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write course generators summary to %s" % path)
		return
	file.store_string(JSON.stringify(summary, "  ", false, true))
	file.close()
	print("COURSE_GENERATORS_SUMMARY_WRITTEN ", path)
