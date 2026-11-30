extends SceneTree
## Deliberately wrong assertion: the runner must observe a nonzero exit.

const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const PROBE_FAILURE_EXIT_CODE := 73


func _init() -> void:
	var made := Fixture.make_bridge()
	if not bool(made.get("ok", false)):
		quit(2)
		return
	var bridge = made["bridge"]
	bridge.reset(1)
	var result: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
	var expected_full_budget := int(result.get("elapsed_ticks", 0)) != 12
	print("LEARNING_BRIDGE_PROBE_RESULT {\"pass\":%s,\"expected_full_budget\":%s,\"actual_ticks\":%d}" % [
		str(expected_full_budget).to_lower(), str(expected_full_budget).to_lower(), int(result["elapsed_ticks"])])
	quit(0 if expected_full_budget else PROBE_FAILURE_EXIT_CODE)
