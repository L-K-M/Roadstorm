extends SceneTree
## Deliberate failing-check proof for the car-car resolver lab runner.
##
## It exercises the real comparison the validator relies on: the physical
## digest of a three-car pile-up is compared with the digest of the same
## pile-up after one car's mass changes by one kilogram, and equality is
## asserted. That assertion must fail, and the probe must then exit nonzero
## with `"pass":false`, proving that a symmetry or fresh-world mismatch cannot
## be reported as a success. Exit code 3 is deliberately distinctive.

const WorldScript := preload("res://tools/car_car_resolver_lab/resolver_lab_world.gd")
const ChecksScript := preload("res://tools/car_car_resolver_lab/resolver_lab_checks.gd")


func _initialize() -> void:
	var checks := ChecksScript.new()
	var baseline := _pileup_digest(1200.0)
	var perturbed := _pileup_digest(1201.0)
	checks.check(not baseline.is_empty(), "control: baseline digest exists")
	checks.check_equal(_pileup_digest(1200.0), baseline, "control: identical rerun matches")
	checks.check_equal(perturbed, baseline, "deliberate failure: a perturbed pile-up must not match the baseline digest")
	var report := {
		"schema": "roadstorm.car_car_resolver_lab.failure_probe.v1",
		"checks": checks.checks,
		"failures": checks.failures.duplicate(),
		"pass": checks.failures.is_empty(),
	}
	print("CAR_CAR_RESOLVER_PROBE_RESULT ", JSON.stringify(report))
	print("CHECKS_TOTAL=", checks.checks, " CHECKS_FAILED=", checks.failures.size())
	quit(3 if not checks.failures.is_empty() else 0)


func _pileup_digest(middle_mass_kg: float) -> String:
	var scenario := WorldScript.Scenario.new()
	scenario.id = "failure_probe_pileup"
	scenario.ticks = 30
	scenario.add_car("p0", Vector3(0, 0.5, 0), 0.0, Vector3(0, 0, -32), Vector3(0, 0, -32))
	scenario.add_car("p1", Vector3(0, 0.5, -4.58), 0.0, Vector3(0, 0, -12), Vector3(0, 0, -12), middle_mass_kg)
	scenario.add_car("p2", Vector3(0, 0.5, -8.4), 0.0, Vector3(0, 0, -12), Vector3(0, 0, -12))
	var world := WorldScript.new()
	world.setup(scenario, CarCarResolver.WorldProbe.new(), {"p0": "car.00", "p1": "car.01", "p2": "car.02"}, false)
	world.run()
	return world.physical_digest() if world.failure.is_empty() else ""
