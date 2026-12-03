extends SceneTree
## Headless entry point for the CourseLook contract checks. It never adds an
## instantiated root to this SceneTree.

const Checks := preload("res://tools/course_look_lab/course_look_checks.gd")


func _initialize() -> void:
	var summary: Dictionary = Checks.new().run_all()
	print("COURSE_LOOK_LAB_SUMMARY ", JSON.stringify({
		"schema": summary["schema"], "pass": summary["pass"], "cases": summary["cases"],
		"cases_passed": summary["cases_passed"], "checks": summary["checks"],
		"checks_failed": summary["checks_failed"],
	}))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--summary-out="):
			var file := FileAccess.open(arg.substr("--summary-out=".length()), FileAccess.WRITE)
			if file != null:
				file.store_string(JSON.stringify(summary, "  ", false, true))
				file.close()
	quit(0 if bool(summary["pass"]) else 1)
