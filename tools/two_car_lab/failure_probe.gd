extends SceneTree
## Deliberate failing-check proof for the two-car laboratory runner.
##
## The isolated runner executes this probe and requires a nonzero exit code
## plus `"pass":false`, proving that a failing assertion cannot be reported as
## a success. Exit code 3 is deliberately distinctive.

const ChecksScript := preload("res://tools/two_car_lab/two_car_lab_checks.gd")


func _initialize() -> void:
	var checks := ChecksScript.new()
	checks.check(true, "control check passes")
	checks.check(false, "deliberate failure: a failing assertion must fail the run")
	var report := {
		"schema": "roadstorm.two_car_lab.failure_probe.v1",
		"checks": checks.checks,
		"failures": checks.failures.duplicate(),
		"pass": checks.failures.is_empty(),
	}
	print("TWO_CAR_PROBE_RESULT ", JSON.stringify(report))
	print("CHECKS_TOTAL=", checks.checks, " CHECKS_FAILED=", checks.failures.size())
	quit(3)
