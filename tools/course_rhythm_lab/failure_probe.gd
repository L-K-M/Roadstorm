extends SceneTree
## Deliberate-failure probe for the course rhythm laboratory. Every catalog
## course now passes, so the probe adds a false `tight_corner` tag to Metro
## Sunset's 280 m expressway straight, evaluates that copy with the real
## contract and asserts, falsely, that it passes. Exit code 3 means the failing
## assertion was detected; exit 0 would mean the lab cannot detect a failing
## check and must be treated as broken.

const ChecksScript := preload("res://tools/course_rhythm_lab/course_rhythm_checks.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RhythmContract := preload("res://src/course/course_rhythm_contract.gd")

const METRO_PATH := "res://content/courses/metro_sunset.json"
const FALSE_TAG_SECTION := "metro_sunset.02_expressway"


func _initialize() -> void:
	var probe := ChecksScript.Case.new()
	probe.name = "deliberate_failure"
	var parsed := RoadSource.parse_json(FileAccess.get_file_as_string(METRO_PATH))
	probe.check(bool(parsed["ok"]), "control: Metro parses")
	var verdict := "missing"
	var mutated_verdict := "missing"
	if bool(parsed["ok"]):
		var result := RhythmContract.evaluate(parsed["document"])
		probe.check(bool(result["ok"]), "control: Metro evaluates")
		if bool(result["ok"]):
			verdict = str((result["report"] as Dictionary)["verdict"])
		probe.equal(verdict, RhythmContract.VERDICT_PASS, "control: committed Metro passes")
		var source: Dictionary = (parsed["document"] as RoadSourceDocument).to_dictionary()
		var mutated := ChecksScript._with_tag(source, FALSE_TAG_SECTION, RhythmContract.TAG_TIGHT_CORNER, true)
		var report: Dictionary = ChecksScript._evaluate_dictionary(mutated, {})
		probe.check(not report.is_empty(), "control: Metro with a false tight tag evaluates")
		if not report.is_empty():
			mutated_verdict = str(report["verdict"])
	probe.equal(mutated_verdict, RhythmContract.VERDICT_PASS,
		"deliberate failure: Metro with a straight tagged tight must pass the rhythm contract")
	var summary := {
		"schema": "roadstorm.course_rhythm_lab.failure_probe.v1",
		"checks": probe.checks,
		"failures": probe.failures.duplicate(),
		"metro_verdict": verdict,
		"mutated_section_id": FALSE_TAG_SECTION,
		"mutated_verdict": mutated_verdict,
	}
	print("COURSE_RHYTHM_FAILURE_PROBE ", JSON.stringify(summary, "", true))
	print("CHECKS_TOTAL=", probe.checks, " CHECKS_FAILED=", probe.failures.size())
	# Detection works only when exactly the deliberate assertion failed.
	var detected := probe.failures.size() == 1 and verdict == RhythmContract.VERDICT_PASS \
		and mutated_verdict == RhythmContract.VERDICT_FAIL
	quit(3 if detected else 0)
