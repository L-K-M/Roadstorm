extends SceneTree
## Safety cap probe from the M6.6 economy simulation. RaceWorld passes
## `_active_event.safety_cap_seconds()` to RaceState, and the menu sets the
## event's reference duration with EventConfig.apply_reference_duration().
## Before that fix nothing set it, so every event got a flat 600 s and
## reference-pace entrants in five-lap races on long courses were DNF'd.
##
## For every course and offered Quick Race lap count this asks the production
## path (Model.production_safety_cap) for the reference and cap, and compares
## the cap with the model's reference race time from the measured scripted
## Comet laps (standing lap + (laps - 1) flying laps). Prints
## `SAFETY_CAP_PROBE {json}`. Exit 0 when every offered race has a production
## reference and fits its cap at reference pace and every duration source is
## current; exit 1 otherwise. This is a configuration check; it does not drive
## a race. The regression test is tests/progression/test_event_safety_cap.gd.

const Model := preload("res://tools/economy_pacing_lab/economy_model.gd")
const Rewards := preload("res://src/progression/reward_rules.gd")


func _initialize() -> void:
	var sources := Model.duration_sources()
	var stale := Model.freshness_failures(sources)
	var rows: Array = []
	var impossible: Array[String] = []
	var unreferenced: Array[String] = []
	for course_id: String in sources:
		var source: Dictionary = sources[course_id]
		for laps: int in Rewards.QUICK_RACE_LAPS:
			var reference := Model.reference_race_seconds(source, laps)
			var production := Model.production_safety_cap(course_id, laps)
			var cap := float(production["cap_s"])
			rows.append({"course": course_id, "laps": laps, "model_reference_s": snappedf(reference, 0.1),
				"production_reference_s": snappedf(float(production["reference_s"]), 0.1),
				"production_reference_code": production["code"], "production_cap_s": snappedf(cap, 0.1),
				"max_finishing_pace": snappedf(cap / reference, 0.001)})
			if not bool(production["ok"]):
				unreferenced.append("%s/%d: %s" % [course_id, laps, production["code"]])
			if reference >= cap:
				impossible.append("%s/%d" % [course_id, laps])
	var code := 0 if impossible.is_empty() and unreferenced.is_empty() and stale.is_empty() else 1
	print("SAFETY_CAP_PROBE ", JSON.stringify({"exit": code, "impossible_at_reference_pace": impossible,
		"without_production_reference": unreferenced, "stale_sources": stale, "rows": rows}))
	quit(code)
