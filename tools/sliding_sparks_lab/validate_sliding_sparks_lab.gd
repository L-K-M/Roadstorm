extends SceneTree
## Headless entry point for the sliding sparks lab.

const ChecksScript := preload("res://tools/sliding_sparks_lab/sliding_sparks_lab_checks.gd")

func _initialize() -> void:
	var info := Engine.get_version_info()
	if info.major != 4 or info.minor != 7 or info.patch != 2 or info.status != "stable" or not String(info.hash).begins_with("ed1daf0bf"):
		push_error("Unexpected engine: %s" % str(info))
		quit(2)
		return
	call_deferred("_run")

func _run() -> void:
	var lab_root := Node3D.new()
	lab_root.name = "SlidingSparksLab"
	root.add_child(lab_root)
	var checks := ChecksScript.new()
	var summary: Dictionary = checks.run_all(lab_root)
	print("SLIDING_SPARKS_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])
	var out_path := _summary_out_path()
	if not out_path.is_empty():
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file == null:
			push_error("cannot write summary to %s" % out_path)
		else:
			file.store_string(JSON.stringify(summary, "  ", false, true))
			file.close()
			print("SLIDING_SPARKS_SUMMARY_WRITTEN ", out_path)
	lab_root.free()
	quit(0 if bool(summary["pass"]) else 1)

func _summary_out_path() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--summary-out="):
			return arg.substr("--summary-out=".length())
	return ""
