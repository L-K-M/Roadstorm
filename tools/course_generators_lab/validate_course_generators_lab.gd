extends SceneTree
## Headless entry point for the bounded M2.4 terrain/tunnel/barrier generator
## laboratory.
##
## Prints COURSE_GENERATORS_LAB_CASE per case, COURSE_GENERATORS_LAB_SUMMARY
## and CHECKS_TOTAL/CHECKS_FAILED, then exits 0/1. This validates only plain
## generator mesh/scenery data; it is not M2.4 or milestone acceptance.

const ChecksScript = preload(
	"res://tools/course_generators_lab/course_generators_checks.gd"
)


func _initialize() -> void:
	var checks := ChecksScript.new()
	var summary: Dictionary = checks.run_all()

	print("COURSE_GENERATORS_LAB_SUMMARY ", JSON.stringify(summary))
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
		push_error("cannot write course generators summary to %s" % path)
		return
	file.store_string(JSON.stringify(summary, "  ", false, true))
	file.close()
	print("COURSE_GENERATORS_SUMMARY_WRITTEN ", path)
