extends SceneTree
## Author aid: print the rhythm and tag contract report for road sources.
## Usage: godot --headless --path <tree> --script
##   res://tools/course_reshape_lab/evaluate_rhythm.gd -- <source.json>...
## Each argument is a res:// or absolute path to a roadstorm.road_source.v1
## document. Prints the per-section author report and a RESHAPE_RHYTHM line
## per course, then exits 0 only when every course passes the contract.
## Laboratory aid only; the committed verdicts live in tools/course_rhythm_lab.

const RoadSource := preload("res://src/course/road_source.gd")
const RhythmContract := preload("res://src/course/course_rhythm_contract.gd")
const Checks := preload("res://tools/course_rhythm_lab/course_rhythm_checks.gd")


func _initialize() -> void:
	var all_pass := true
	var paths := OS.get_cmdline_user_args()
	if paths.is_empty():
		push_error("pass at least one road source path after --")
		quit(2)
		return
	for path in paths:
		var parsed := RoadSource.parse_json(FileAccess.get_file_as_string(path))
		if not bool(parsed["ok"]):
			print("RESHAPE_RHYTHM ", JSON.stringify({"path": path, "ok": false, "error": str(parsed["error"])}))
			all_pass = false
			continue
		var result := RhythmContract.evaluate(parsed["document"])
		if not bool(result["ok"]):
			print("RESHAPE_RHYTHM ", JSON.stringify({"path": path, "ok": false, "error": str(result["error"])}))
			all_pass = false
			continue
		var report: Dictionary = result["report"]
		for line in Checks.format_report_text(report):
			print(line)
		var verdict := str(report["verdict"])
		all_pass = all_pass and verdict == RhythmContract.VERDICT_PASS
		print("RESHAPE_RHYTHM ", JSON.stringify({
			"path": path, "ok": true, "course_id": report["course_id"], "verdict": verdict,
			"failures": report["failure_count"], "advisories": report["advisory_count"],
			"length_m": report["total_length_m"],
		}))
	quit(0 if all_pass else 1)
