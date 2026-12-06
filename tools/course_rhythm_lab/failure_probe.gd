extends SceneTree
## Deliberate-failure probe for the course rhythm laboratory. It evaluates
## Metro Sunset (which still fails, see expectations.json) with the real
## contract and asserts, falsely, that it passes. Exit code 3 means the failing assertion was detected; exit 0 would
## mean the lab cannot detect a failing check and must be treated as broken.

const ChecksScript := preload("res://tools/course_rhythm_lab/course_rhythm_checks.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RhythmContract := preload("res://src/course/course_rhythm_contract.gd")

const METRO_PATH := "res://content/courses/metro_sunset.json"


func _initialize() -> void:
	var probe := ChecksScript.Case.new()
	probe.name = "deliberate_failure"
	var parsed := RoadSource.parse_json(FileAccess.get_file_as_string(METRO_PATH))
	probe.check(bool(parsed["ok"]), "control: Metro parses")
	var verdict := "missing"
	if bool(parsed["ok"]):
		var result := RhythmContract.evaluate(parsed["document"])
		probe.check(bool(result["ok"]), "control: Metro evaluates")
		if bool(result["ok"]):
			verdict = str((result["report"] as Dictionary)["verdict"])
	probe.equal(verdict, RhythmContract.VERDICT_PASS, "deliberate failure: Metro must pass the rhythm contract")
	var report := {
		"schema": "roadstorm.course_rhythm_lab.failure_probe.v1",
		"checks": probe.checks,
		"failures": probe.failures.duplicate(),
		"metro_verdict": verdict,
	}
	print("COURSE_RHYTHM_FAILURE_PROBE ", JSON.stringify(report, "", true))
	print("CHECKS_TOTAL=", probe.checks, " CHECKS_FAILED=", probe.failures.size())
	# Detection works only when exactly the deliberate assertion failed.
	var detected := probe.failures.size() == 1 and verdict == RhythmContract.VERDICT_FAIL
	quit(3 if detected else 0)
