extends "res://tools/race_world_lab/validate_race_world_lab.gd"
## The first case deliberately requests Garage without a bound profile. Its
## RaceWorld setup error is expected; it must still become a failed lab case.


func _run() -> void:
	await _configured_event_case("garage")
	var failed_case: bool = results.size() == 1 and not results[0]["pass"] \
		and results[0]["checks_failed"] == 1 \
		and str(results[0]["failures"][0]).contains("Solo Garage")
	results.clear()
	await _configured_event_case()
	var valid_case: bool = results.size() == 1 and results[0]["pass"] \
		and results[0]["checks"] == 12
	var passed: bool = failed_case and valid_case
	print("CONFIGURED_ENTRY_PROBE ", JSON.stringify({
		"pass": passed, "failed_setup_recorded": failed_case,
		"valid_stock_case_passed": valid_case,
	}))
	quit(0 if passed else 1)
