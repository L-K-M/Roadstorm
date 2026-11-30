extends SceneTree
## Headless entry point for the bounded M2.2 course-progress laboratory.
##
## Prints COURSE_PROGRESS_LAB_CASE per case, COURSE_PROGRESS_LAB_SUMMARY and
## CHECKS_TOTAL/CHECKS_FAILED, then exits 0/1. This validates only the
## progress/checkpoint/sector/anchor/grid slice; it is not M2.2 acceptance.

const ChecksScript = preload(
	"res://tools/course_progress_lab/course_progress_checks.gd"
)


func _initialize() -> void:
	var checks := ChecksScript.new()
	var summary: Dictionary = checks.run_all()

	print("COURSE_PROGRESS_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])

	var out_path := _summary_out_path()
	if not out_path.is_empty() and bool(summary["pass"]):
		_write_summary(out_path, summary)

	quit(0 if bool(summary["pass"]) else 1)


func _summary_out_path() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--summary-out="):
			return arg.substr("--summary-out=".length())
	return ""


func _write_summary(path: String, summary: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write course progress summary to %s" % path)
		return
	file.store_string(JSON.stringify(summary, "  ", false, true))
	file.close()
	print("COURSE_PROGRESS_SUMMARY_WRITTEN ", path)
