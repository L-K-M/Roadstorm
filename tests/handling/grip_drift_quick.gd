extends SceneTree
## ci-timeout: 180
## Quick J39 grip/drift comparison slice: Comet stock on the authored sweeper,
## motor path, equal reduced search budget, three paired runs, surge legs and
## the route-local kinematic probe; then the lab's intentional-failure path as a
## standalone child process, which must exit nonzero.
## Run with:
## godot --headless --fixed-fps 60 --path <checkout> --script tests/handling/grip_drift_quick.gd

const LabScript := preload("res://tools/grip_drift_comparison/grip_drift_lab.gd")

var checks := 0
var failures: Array[String] = []


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		print("FAIL: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var quick: Dictionary = await _run_lab()
	check(bool(quick.get("pass", false)), "quick lab passes every check")
	check(int(quick.get("checks", 0)) >= 60, "quick lab ran its checks")
	check(str(quick.get("mode", "")) == "quick", "quick mode selected")
	var cells: Array = quick.get("cells", [])
	check(cells.size() == 1, "one quick comparison cell")
	if cells.size() == 1:
		var cell: Dictionary = cells[0]
		var grip: Dictionary = cell["grip_search"]
		var drift: Dictionary = cell["drift_search"]
		check(int(grip["evaluations"]) == int(drift["evaluations"]), "equal search budget for both styles")
		check(not (grip["selected"] as Dictionary).is_empty() and not (drift["selected"] as Dictionary).is_empty(), "both searches selected a clean candidate")
		var pairs: Dictionary = cell.get("pairs", {})
		check(int(pairs.get("clean_pairs", 0)) == 3, "three clean equal-entry pairs")
		var delta = pairs.get("delta_pct_median")
		check(delta != null and is_finite(float(delta)), "grip/drift delta is measured")
		check(bool(pairs.get("drift_band_held", false)), "drift holds the 12-40 degree band")
		var surge: Dictionary = cell.get("surge", {})
		check(surge.has("0.0") and surge.has("1.5"), "surge legs recorded")
		if surge.has("0.0") and surge.has("1.0"):
			check(float(surge["1.0"]["elapsed_median_s"]) < float(surge["0.0"]["elapsed_median_s"]), "1.0 m/s surge shortens the drift run")
	var kinematic: Dictionary = (quick.get("findings", {}) as Dictionary).get("route_local_kinematic", {})
	check(not kinematic.is_empty() and float(kinematic.get("max_abs_lateral_m", 1.0)) == 0.0, "route-local probe recorded")
	var output: Array = []
	var exit_code := OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/grip_drift_comparison/validate_grip_drift.gd", "--", "--intentional-failure",
	], output, true)
	var text := "\n".join(PackedStringArray(output))
	check(exit_code == 1, "standalone intentional-failure run exits 1 (got %d)" % exit_code)
	check(text.contains("GRIP_DRIFT_SUMMARY") and text.contains("\"pass\":false"), "standalone intentional-failure run reports pass false")
	print("GRIP_DRIFT_TEST {\"checks\":%d,\"failed\":%d}" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)


func _run_lab() -> Dictionary:
	var lab: Node = LabScript.new()
	lab.mode_override = "quick"
	lab.quit_on_finish = false
	root.add_child(lab)
	var summary: Dictionary = await lab.finished
	lab.queue_free()
	await process_frame
	return summary
