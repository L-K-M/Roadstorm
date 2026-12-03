extends SceneTree
## Deliberate failure proof for the race start laboratory. Each check asserts
## an acceptance property on synthetic data that reproduces a known defect, so
## every check must fail. Exit code 3 is distinctive; the runner requires
## pass=false and CHECKS_FAILED equal to CHECKS_TOTAL, which proves the lab's
## pure checks detect each defect rather than passing vacuously.

const Lab := preload("res://tools/race_start_lab/race_start_lab.gd")


func _initialize() -> void:
	var checks := 0
	var failures := 0
	var detected: Array = []

	# Recovery from 6.5 m behind the line to gate 1 - 1 m (79 m), collapsing
	# the 7 m gap to the car behind: the pre-fix closed-loop progress_jump reset.
	var ahead_event := {
		"id": "probe.car", "pre_route": -6.5, "post_route": 79.0,
		"neighbours": [{"id": "probe.behind", "pre_route": -13.5, "post_route": 79.0}],
	}
	checks += 1
	var recovery_problems := Lab.recovery_violations(ahead_event)
	if not recovery_problems.is_empty():
		failures += 1
		detected.append("recovery ahead: %s" % [recovery_problems])

	# The pre-fix open-table GO clamp puts a column of cars at station 0.
	var clamped_grid := {
		"probe.a": {"route": 0.0, "lateral": -1.6},
		"probe.b": {"route": 0.0, "lateral": -1.6},
		"probe.c": {"route": 0.0, "lateral": 1.6},
	}
	checks += 1
	var pairs := Lab.coincident_pairs(clamped_grid)
	if not pairs.is_empty():
		failures += 1
		detected.append("coincident grid: %s" % [pairs])

	# Stacked same-model cars tie to the tick.
	checks += 1
	var shared := Lab.unique_finish_violations({"probe.a": 6208, "probe.b": 6208, "probe.c": 6257})
	if not shared.is_empty():
		failures += 1
		detected.append("shared finish: %s" % [shared])

	for message in detected:
		printerr("deliberate failure detected: ", message)
	print("RACE_START_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.race_start_lab.failure_probe.v1",
		"checks": checks, "failures": failures, "pass": failures == 0,
		"expected": "pass=false with every check failing",
	}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures)
	quit(3)
