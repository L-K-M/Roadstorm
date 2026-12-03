extends SceneTree
## Deliberate failure control: valid capture plus a visibly wrong expected time
## must fail. The runner requires exit 3 and at least one failed check.

const Ghost := preload("res://src/modes/time_attack_ghost.gd")
const IDENTITY := {
	"mode": "time_attack",
	"course_id": "course.fixture",
	"course_revision": "course-r1",
	"car_id": "car.balanced_starter",
	"configuration": "stock",
	"configuration_hash": "stock-000",
	"assists": "standard",
	"handling_revision": "handling-r1",
	"engine_revision": "engine-r1",
}

var _checks := 0
var _failures := 0


func _initialize() -> void:
	var captured := Ghost.capture(IDENTITY, 60, [Transform3D.IDENTITY, Transform3D.IDENTITY])
	_check(bool(captured.get("ok", false)), "failure-control capture succeeds")
	if bool(captured.get("ok", false)):
		var first: Dictionary = captured["record"]["samples"][0]
		_check(int(first["frame"]) == 60, "failure-control frame is retained")
		_check(int(first["time_us"]) == 2_999_999, "deliberately wrong 20 Hz timestamp expectation fails")
	print("TIME_ATTACK_GHOST_FAILURE_PROBE ", JSON.stringify({
		"pass": _failures == 0,
		"checks": _checks,
		"failed": _failures,
	}))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures)
	quit(3 if _failures > 0 else 1)


func _check(p_condition: bool, p_label: String) -> void:
	_checks += 1
	if not p_condition:
		_failures += 1
		printerr("EXPECTED_FAILURE_CONTROL: " + p_label)
