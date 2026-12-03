extends SceneTree
## Deliberate failure control: accepted input plus a visibly wrong expectation
## must fail. The runner requires rc 3 and CHECKS_FAILED > 0.

const Fixture := preload("res://tools/time_attack_lab/fixture.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	var session := Fixture.make_session()
	var result := session.consume_tick([Fixture.crossing(41, 7_000)], 7_000)
	_check(result["state"] == "running", "failure control setup reaches running")
	_check(result["lap_start_us"] == -1, "deliberately wrong start-time expectation fails")
	print("TIME_ATTACK_FAILURE_PROBE ", JSON.stringify({"pass": _failures == 0, "checks": _checks, "failed": _failures}))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures)
	quit(3 if _failures > 0 else 1)


func _check(p_condition: bool, _p_label: String) -> void:
	_checks += 1
	if not p_condition:
		_failures += 1
		printerr("EXPECTED_FAILURE_CONTROL: " + _p_label)
