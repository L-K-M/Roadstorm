extends SceneTree
## Headless entry point for the bounded M3.3 session-lifecycle laboratory.
##
## Prints SESSION_LIFECYCLE_LAB_CASE per case, SESSION_LIFECYCLE_LAB_SUMMARY
## and CHECKS_TOTAL/CHECKS_FAILED, then exits 0/1. This validates only the
## pure session-lifecycle slice; it is not M3.3 acceptance.

const ChecksScript = preload(
	"res://tools/session_lifecycle_lab/session_lifecycle_checks.gd"
)


func _initialize() -> void:
	var checks := ChecksScript.new()
	var summary: Dictionary = checks.run_all()

	print("SESSION_LIFECYCLE_LAB_SUMMARY ", JSON.stringify(summary))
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
		push_error("cannot write session lifecycle summary to %s" % path)
		return
	file.store_string(JSON.stringify(summary, "  ", false, true))
	file.close()
	print("SESSION_LIFECYCLE_SUMMARY_WRITTEN ", path)
