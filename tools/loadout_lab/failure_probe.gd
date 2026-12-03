extends SceneTree
## Deliberate failure: an acceleration claim of 9% must be rejected.

const Loadout := preload("res://src/progression/loadout.gd")


func _initialize() -> void:
	var checks := 1
	var failures := 0
	var result := Loadout.effect_summary({"engine": 2, "tires": 0, "chassis": 0})
	var acceleration := float(result.effects["engine"]["acceleration_multiplier"])
	if acceleration != 1.09:
		failures += 1
		printerr("deliberate failure detected: level 2 acceleration multiplier is %s, expected 1.09 for this false assertion" % acceleration)
	print("LOADOUT_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.loadout_lab.failure_probe.v1",
		"checks": checks, "failures": failures, "pass": failures == 0,
		"expected": "pass=false with one failed check",
	}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures)
	quit(3)
