extends SceneTree
## Deliberate failure control: a valid first record with a wrong no-op
## expectation must fail. The runner requires rc 3 and a failed check count.

const Records := preload("res://src/modes/time_attack_records.gd")
const Fixture := preload("res://tools/time_attack_records_lab/fixture.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	var result := Records.record_attempt(Fixture.profile(), Fixture.complete(50_000), Fixture.event(1))
	_check(result.ok and result["disposition"] == "recorded", "failure control setup records")
	_check(result["disposition"] == "no_op", "deliberately wrong disposition expectation fails")
	print("TIME_ATTACK_RECORDS_FAILURE_PROBE ", JSON.stringify({"pass": _failures == 0, "checks": _checks, "failed": _failures}))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures)
	quit(3 if _failures > 0 else 1)


func _check(p_condition: bool, _p_label: String) -> void:
	_checks += 1
	if not p_condition:
		_failures += 1
		printerr("EXPECTED_FAILURE_CONTROL: " + _p_label)
