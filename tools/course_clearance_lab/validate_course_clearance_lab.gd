extends SceneTree
## Headless entry point. Exits 0 only when every clearance lab case passes.

const Checks := preload("res://tools/course_clearance_lab/course_clearance_checks.gd")


func _initialize() -> void:
	var checks := Checks.new()
	var summary: Dictionary = checks.run_all()
	print("COURSE_CLEARANCE_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--summary-out="):
			var file := FileAccess.open(arg.substr("--summary-out=".length()), FileAccess.WRITE)
			if file != null:
				file.store_string(JSON.stringify(summary, "  ", false, true))
				file.close()
	quit(0 if bool(summary["pass"]) else 1)
