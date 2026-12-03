extends SceneTree
## Deliberate full-loop gate and input-shape failure. Expected: exit 3, one failure.

const Lab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const Full := preload("res://tools/seeded_race_lab/full_loop_lab.gd")


func _initialize() -> void:
	var failures := 0
	var full := Lab.load_full_course()
	if not bool(full.get("ok", false)):
		printerr("full Riviera construction failed: ", full.get("error", ""))
		quit(2)
		return
	var course: CourseProgress.Progress = full["progress"]
	if not course.closed or absf(course.lap_length_m - 3600.0) > 1.0e-6:
		printerr("deliberate failure detected: Riviera is not the closed 3600 m route")
		failures += 1
	var field := Lab.full_participants(1000)
	if field.size() != 8 or str(field[0]["personality"]) != "cautious" or str(field[1]["personality"]) != "balanced" or str(field[2]["personality"]) != "assertive":
		printerr("deliberate failure detected: full field/personality rotation is broken")
		failures += 1
	var row := {
		"difficulties": [{"races": 100, "completed": 100, "deadlocks": 0, "finishers": 799,
		"finish_rate": 0.99875, "mean_resets_per_car": 0.0, "hotspot_rate_of_entries": 0.0}],
		"total_entries": 800,
	}
	if Full.mechanical_gate(row):
		printerr("deliberate failure detected: missing difficulties passed aggregate gate")
		failures += 1
	if Full.cap_gate({"difficulties": [{"races": 1, "deadlocks": 0, "safety_cap_dnfs": 1, "deadlock_cars": 0}]}):
		printerr("deliberate failure detected: safety-cap DNF passed cap gate")
		failures += 1
	var short := Full.summarize([], 1, "both", 1000, "probe", full["identity"])
	if bool(short.get("acceptance_pass", true)):
		printerr("deliberate failure detected: one-seed smoke was labelled acceptance")
		failures += 1
	print("FULL_LOOP_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.m45.full_loop.failure_probe.v1",
		"failures": failures, "pass": failures == 0, "expected": "pass=false with one failed check",
	}))
	print("CHECKS_TOTAL=1 CHECKS_FAILED=", failures)
	quit(3)
