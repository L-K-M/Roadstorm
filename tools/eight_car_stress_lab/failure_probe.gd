extends SceneTree
## Deliberate failing-check proof for the eight-car stress runner.
##
## The isolated runner executes this probe and requires a nonzero exit code
## plus `"pass":false`, proving that a failing assertion cannot be reported as
## a success. The probe also exercises one real negative control: a nonfinite
## driver command must be refused by the committed `DriverCommand` validator.
## Exit code 3 is deliberately distinctive.

const ChecksScript := preload(
	"res://tools/eight_car_stress_lab/eight_car_stress_lab_checks.gd"
)
const DriverCommandScript := preload("res://src/simulation/driver_command.gd")


func _initialize() -> void:
	var checks := ChecksScript.new()
	checks.check(true, "control check passes")
	var invalid_command = DriverCommandScript.create(0.0, 1.0 / 0.0, 0.0, 0.0)
	checks.check(invalid_command == null, "nonfinite command is refused")
	checks.check(false, "deliberate failure: a failing assertion must fail the run")
	var report := {
		"schema": "roadstorm.eight_car_stress.failure_probe.v1",
		"checks": checks.checks,
		"failures": checks.failures.duplicate(),
		"pass": checks.failures.is_empty(),
	}
	print("EIGHT_CAR_STRESS_PROBE_RESULT ", JSON.stringify(report))
	print("CHECKS_TOTAL=", checks.checks, " CHECKS_FAILED=", checks.failures.size())
	quit(3)
