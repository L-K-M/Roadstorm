extends SceneTree
## Deliberate failure proof. It claims that winning only the final Storm Tour
## race awards Thunderbrick, which the standings rules must reject. A passing
## probe means the check gate is broken. The runner requires exit 3 with
## exactly one failed check.

const Catalog := preload("res://src/progression/cup_catalog.gd")
const Standings := preload("res://src/progression/cup_standings.gd")


func _initialize() -> void:
	var checks := 1
	var failures := 0
	var loaded := Catalog.load_default()
	var roster := ["human.p1", "ai.rival", "ai.c1", "ai.c2", "ai.c3", "ai.c4", "ai.c5", "ai.c6"]
	var others := ["ai.c1", "ai.c2", "ai.c3", "ai.c4", "ai.c5", "ai.c6"]
	var events: Array = []
	for _event in range(5):
		events.append({"finish_order": ["ai.rival", "human.p1"] + others, "dnf": []})
	events.append({"finish_order": ["human.p1", "ai.rival"] + others, "dnf": []})
	var granted: Array = []
	if loaded["ok"]:
		var outcome := Standings.career_outcome(loaded["catalog"], "cup.storm_tour", roster, "human.p1", events)
		if outcome["ok"]:
			granted = Catalog.apply_cup_awards(loaded["catalog"], "cup.storm_tour", outcome["cup_place"],
				Catalog.walk_career(loaded["catalog"], {"cup.storm_tour": 8}, 8)["unlocked"])["granted"]
	if not granted.has("car.thunderbrick"):
		failures += 1
		printerr("deliberate failure detected: a final-race-only win does not award Thunderbrick")
	print("CUP_RULES_FAILURE_PROBE ", JSON.stringify({
		"schema": "roadstorm.cup_rules_lab.failure_probe.v1",
		"checks": checks, "failures": failures, "pass": failures == 0,
		"expected": "pass=false with one failed check",
	}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures)
	quit(3)
