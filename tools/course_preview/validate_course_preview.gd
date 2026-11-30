extends SceneTree
## Headless entry point for the bounded course-preview laboratory.
##
## Prints one COURSE_PREVIEW_CASE line per case, then COURSE_PREVIEW_SUMMARY and
## CHECKS_TOTAL/CHECKS_FAILED, and exits 0/1. It generates the preview data and
## PNG artifacts under --out-dir and writes the structured summary to
## --summary-out when the run passes. It validates the preview/minimap slice
## only; it is not M2.6 acceptance.

const ChecksScript = preload("res://tools/course_preview/course_preview_checks.gd")
const CoursePreviewUtil = preload("res://tools/course_preview/course_preview_util.gd")


func _initialize() -> void:
	var out_dir := _user_arg("--out-dir")
	if out_dir.is_empty():
		out_dir = "user://course_preview_out"
	var checks := ChecksScript.new()
	var summary: Dictionary = checks.run_all(out_dir)

	for record in summary.get("cases_detail", []):
		print("COURSE_PREVIEW_CASE ", JSON.stringify(record))
	print("COURSE_PREVIEW_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])

	var summary_out := _user_arg("--summary-out")
	if not summary_out.is_empty() and bool(summary["pass"]):
		var written := CoursePreviewUtil.write_json(summary_out, summary)
		if written["ok"]:
			print("COURSE_PREVIEW_SUMMARY_WRITTEN ", summary_out)
		else:
			push_error("cannot write course preview summary: %s" % str(written["error"]))

	quit(0 if bool(summary["pass"]) else 1)


func _user_arg(p_name: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(p_name + "="):
			return arg.substr((p_name + "=").length())
	return ""
