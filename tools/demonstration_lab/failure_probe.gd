extends SceneTree
## Deliberate negative control: an eleven-tick expectation must fail.

const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")


func _init() -> void:
	var made := Fixture.make_bridge(1000.0, {"max_ticks": 36000, "countdown_seconds": 0.0})
	if not bool(made.get("ok", false)):
		quit(1)
		return
	var bridge: RaceTrainingBridge = made["bridge"]
	bridge.reset(1101)
	var result := bridge.step([0.0, 1.0, -1.0, -1.0])
	var expected_incorrectly := 11
	var probe_pass := false
	if bool(result.get("ok", false)):
		probe_pass = int(result["consumed_ticks"]) == expected_incorrectly
	print("DEMONSTRATION_FAILURE_PROBE " + JSON.stringify({"pass": probe_pass,
		"expected_incorrectly": expected_incorrectly, "actual_consumed_ticks": result.get("consumed_ticks", -1),
		"bridge_decision_ticks": RaceTrainingBridge.DECISION_TICKS,
		"expected_exit_code": 73}))
	quit(73)
