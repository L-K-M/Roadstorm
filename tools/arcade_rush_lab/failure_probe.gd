extends SceneTree
## Deliberate red check: exact-expiry success must be rejected by this probe.
## The runner requires exit 3 and exactly one failed check.

const Fixture := preload("res://tools/arcade_rush_lab/fixture.gd")


func _initialize() -> void:
	var timer := Fixture.make_timer()
	var budgets: Array[int] = timer.budgets_ms
	var total := 0
	for value in budgets:
		total += value * 1000
	var result := timer.consume_tick([
		Fixture.crossing(0, 0), Fixture.crossing(1, 0),
		Fixture.crossing(2, 0), Fixture.crossing(3, total),
	], total)
	var failures := 0
	if result["state"] != "failed":
		failures += 1
		printerr("deliberate failure detected: exact-expiry finish incorrectly succeeded")
	print("ARCADE_RUSH_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.arcade_rush_lab.failure_probe.v1",
		"checks": 1, "failures": failures, "pass": failures == 0,
		"expected": "pass=false with exactly one failed check",
	}))
	print("CHECKS_TOTAL=1 CHECKS_FAILED=", failures)
	quit(3)
