extends SceneTree
## Deliberate failure proof: a passing probe means the laboratory gate is broken.

const Replay := preload("res://src/race/race_replay.gd")


func _initialize() -> void:
	var checks := 1
	var failures := 0
	if Replay.VERSION != 999:
		failures += 1
		printerr("deliberate failure detected: replay version assertion is false")
	print("RACE_REPLAY_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.race_replay_lab.failure_probe.v1",
		"checks": checks, "failures": failures, "pass": failures == 0,
		"expected": "pass=false with one failed check",
	}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures)
	quit(3)
