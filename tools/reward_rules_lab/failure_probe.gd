extends SceneTree
## Deliberate failure proof. It asserts the one-lap payout is the unscaled
## three-lap 850, which the rules must reject. A passing probe means the check
## gate is broken. The runner requires exit 3 with exactly one failed check.

const Rules := preload("res://src/progression/reward_rules.gd")


func _initialize() -> void:
	var checks := 1
	var failures := 0
	var one_lap := Rules.race_credits(Rules.Mode.QUICK_RACE_SOLO, Rules.Outcome.FINISHED, 8, 1, 500.0)
	if int(one_lap["credits"]) != 850:
		failures += 1
		printerr("deliberate failure detected: one-lap payout is %d, not the unscaled 850" % int(one_lap["credits"]))
	print("REWARD_RULES_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.reward_rules_lab.failure_probe.v1",
		"checks": checks, "failures": failures, "pass": failures == 0,
		"expected": "pass=false with one failed check",
	}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures)
	quit(3)
