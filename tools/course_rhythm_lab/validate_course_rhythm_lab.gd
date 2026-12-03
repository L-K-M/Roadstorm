extends SceneTree
## Headless entry point for the course rhythm and tag contract laboratory.
## Prints COURSE_RHYTHM_LAB_CASE per case, a compact COURSE_RHYTHM_LAB_SUMMARY
## and CHECKS_TOTAL/CHECKS_FAILED, then exits 0 (all checks pass) or 1.
## Optional user arguments after `--`:
##   --summary-out=<path>  full JSON summary with every course report
##   --report-out=<path>   human-readable per-section report for authors
## This is laboratory evidence for the provisional rhythm contract only; it
## is not M2.7, T09 or milestone acceptance.

const ChecksScript := preload("res://tools/course_rhythm_lab/course_rhythm_checks.gd")


func _initialize() -> void:
	var checks := ChecksScript.new()
	var summary: Dictionary = checks.run_all()
	for lab_case in summary["cases"]:
		print("COURSE_RHYTHM_LAB_CASE ", JSON.stringify(lab_case, "", true))

	var compact := {
		"schema": summary["schema"],
		"contract_schema": summary["contract_schema"],
		"threshold_revision": summary["threshold_revision"],
		"checks": summary["checks"],
		"checks_failed": summary["checks_failed"],
		"pass": summary["pass"],
		"six_course_summary_sha256": summary["six_course_summary_sha256"],
		"six_course_reports_sha256": summary["six_course_reports_sha256"],
		"verdicts": _verdicts(summary),
	}
	print("COURSE_RHYTHM_LAB_SUMMARY ", JSON.stringify(compact, "", true))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])

	var write_failed := false
	var summary_out := _user_arg("--summary-out=")
	if not summary_out.is_empty():
		write_failed = not _write_text(summary_out, JSON.stringify(summary, "  ", true, true) + "\n") or write_failed
	var report_out := _user_arg("--report-out=")
	if not report_out.is_empty():
		write_failed = not _write_text(report_out, _text_report(summary)) or write_failed
	quit(0 if bool(summary["pass"]) and not write_failed else 1)


func _verdicts(p_summary: Dictionary) -> Dictionary:
	var out := {}
	var courses: Dictionary = (p_summary["six_course_summary"] as Dictionary)["courses"]
	for course_id in courses:
		out[course_id] = str((courses[course_id] as Dictionary)["verdict"])
	return out


func _text_report(p_summary: Dictionary) -> String:
	var lines := PackedStringArray()
	lines.append("Course rhythm and tag contract report (%s, %s)" % [
		str(p_summary["contract_schema"]), str(p_summary["threshold_revision"]),
	])
	var reports: Dictionary = p_summary["six_course_reports"]
	var ids := reports.keys()
	ids.sort()
	for course_id in ids:
		lines.append("")
		lines.append_array(ChecksScript.format_report_text(reports[course_id]))
	var fixtures: Dictionary = p_summary["fixture_reports"]
	var fixture_ids := fixtures.keys()
	fixture_ids.sort()
	for fixture_id in fixture_ids:
		if (fixtures[fixture_id] as Dictionary).is_empty():
			continue
		lines.append("")
		lines.append("-- broken fixture: %s" % str(fixture_id))
		lines.append_array(ChecksScript.format_report_text(fixtures[fixture_id]))
	return "\n".join(lines) + "\n"


func _user_arg(p_prefix: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(p_prefix):
			return arg.substr(p_prefix.length())
	return ""


func _write_text(p_path: String, p_text: String) -> bool:
	var file := FileAccess.open(p_path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write %s" % p_path)
		return false
	file.store_string(p_text)
	file.close()
	print("COURSE_RHYTHM_LAB_WRITTEN ", p_path)
	return true
