extends SceneTree
## Pinned-Godot headless entry point for the pure M5.3 game-flow lab.

const ChecksScript = preload("res://tools/game_flow_lab/game_flow_checks.gd")


func _initialize() -> void:
	var expected := {
		"major": 4,
		"minor": 7,
		"patch": 2,
		"status": "stable",
		"build": "official",
	}
	var version := Engine.get_version_info()
	if not str(version.get("hash", "")).begins_with("ed1daf0bf"):
		push_error("engine hash does not start with ed1daf0bf: %s" % str(version.get("hash", "")))
		quit(2)
		return
	for key in expected:
		if str(version.get(key, "")) != str(expected[key]):
			push_error("engine mismatch: %s=%s expected=%s" % [key, str(version.get(key, "")), str(expected[key])])
			quit(2)
			return
	print("GAME_FLOW_ENGINE ", JSON.stringify(version))
	var checks := ChecksScript.new()
	var summary: Dictionary = checks.run_all()
	var deliberate_failure := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--expect-failure":
			deliberate_failure = true
	if deliberate_failure:
		var failure_case := ChecksScript.Case.new()
		failure_case.name = "deliberate_failure_control"
		failure_case.check(true, "control check passes")
		failure_case.check(false, "deliberate failure: a failing assertion must fail the run")
		var failure_report := failure_case.report()
		print("GAME_FLOW_FAILURE_PROBE ", JSON.stringify(failure_report))
		summary["pass"] = false
		summary["checks"] += int(failure_report["checks"])
		summary["checks_failed"] += int(failure_report["checks_failed"])
		summary["cases"] += 1
	print("GAME_FLOW_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])
	quit(0 if bool(summary["pass"]) else 1)
