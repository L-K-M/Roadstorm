extends SceneTree

const Checks := preload("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_checks.gd")

var _summary_out := ""
var _work_dir := ""


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--summary-out="):
			_summary_out = argument.trim_prefix("--summary-out=")
		elif argument.begins_with("--work-dir="):
			_work_dir = argument.trim_prefix("--work-dir=")
	var info := Engine.get_version_info()
	if info.major != 4 or info.minor != 7 or info.patch != 2 or info.status != "stable" or not String(info.hash).begins_with("ed1daf0bf"):
		push_error("Unexpected engine: %s" % str(info))
		quit(2)
		return
	if _work_dir.is_empty():
		_work_dir = "res://work/cosmetic_damage_visual_lab"
	var error := DirAccess.make_dir_recursive_absolute(_work_dir)
	if error != OK:
		push_error("Cannot create lab work directory: " + error_string(error))
		quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	var lab_root := Node3D.new()
	lab_root.name = "CosmeticDamageVisualLab"
	root.add_child(lab_root)
	var checks := Checks.new()
	var summary: Dictionary = checks.run_all(lab_root, _work_dir)
	print("COSMETIC_VISUAL_LAB_SUMMARY ", JSON.stringify({
		"pass": summary["pass"],
		"cases": summary["cases"],
		"cases_passed": summary["cases_passed"],
		"checks": summary["checks"],
		"checks_failed": summary["checks_failed"],
	}))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])
	if not _summary_out.is_empty():
		var file := FileAccess.open(_summary_out, FileAccess.WRITE)
		if file == null:
			push_error("Cannot write summary: " + _summary_out)
			lab_root.free()
			quit(1)
			return
		file.store_string(JSON.stringify(summary, "  ", false, true))
		file.close()
		print("COSMETIC_VISUAL_SUMMARY_WRITTEN ", _summary_out)
	lab_root.free()
	quit(0 if bool(summary["pass"]) else 1)
