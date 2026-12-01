extends SceneTree
## Headless entry point. It never adds the instantiated root to this SceneTree.

const Checks := preload("res://tools/course_scene_instance_lab/course_scene_instance_checks.gd")

func _initialize() -> void:
	var summary: Dictionary = Checks.new().run_all()
	print("COURSE_SCENE_INSTANCE_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--summary-out=") and bool(summary["pass"]):
			var file := FileAccess.open(arg.substr("--summary-out=".length()), FileAccess.WRITE)
			if file != null:
				file.store_string(JSON.stringify(summary, "  ", false, true))
				file.close()
	quit(0 if bool(summary["pass"]) else 1)
