extends SceneTree
## Deliberate failure proof. A passing probe means the check gate is broken.

const Lab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")


func _initialize() -> void:
	var checks := 1
	var failures := 0
	if not Lab.participants().size() == 7:
		failures += 1
		printerr("deliberate failure detected: eight-car field assertion is false")
	print("SEEDED_RACE_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.seeded_race_lab.failure_probe.v1",
		"checks": checks, "failures": failures, "pass": failures == 0,
		"expected": "pass=false with one failed check",
	}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures)
	quit(3)
