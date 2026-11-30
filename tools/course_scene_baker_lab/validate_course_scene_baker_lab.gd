extends SceneTree
## Headless entry point for the course scene baker laboratory.
##
## It runs the Riviera closed primary case, the open straight case, the
## negative controls and the determinism/copy-safety case in one cohort, prints
## one COURSE_SCENE_BAKER_LAB_CASE line per case, then
## COURSE_SCENE_BAKER_LAB_SUMMARY and CHECKS_TOTAL/CHECKS_FAILED, and exits
## 0/1. This validates a scene description only: no scene tree, physics,
## material, collision query, clearance or drivability claim.

const Checks := preload("res://tools/course_scene_baker_lab/course_scene_baker_checks.gd")


func _initialize() -> void:
	var checks := Checks.new()
	var summary: Dictionary = checks.run_all()

	print("COURSE_SCENE_BAKER_LAB_SUMMARY ", JSON.stringify(summary))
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
		push_error("cannot write course scene baker summary to %s" % path)
		return
	file.store_string(JSON.stringify(summary, "  ", false, true))
	file.close()
	print("COURSE_SCENE_BAKER_SUMMARY_WRITTEN ", path)
