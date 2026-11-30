extends Node
## Headless M3.4 eight-car physics stress validator.
##
## Runs eight real DriveLab cars through the committed adapter on three
## authored handling-lab scenarios (a closing straight grid, a straight
## free-running control, and a sweeper bend free-running control), repeats the
## contact scenario for a same-host determinism comparison, and prints one
## machine-readable `EIGHT_CAR_STRESS_RESULT <json>` per case plus a final
## `EIGHT_CAR_STRESS_SUMMARY`.
##
## Scope: simulation budget and contact/seam behaviour only. No rendering,
## viewport, audio mixing, scenery trigger, per-tick safety or physical
## controller verification is exercised, and no M3.4 or M3.5 acceptance is
## claimed.

const LabScript = preload(
	"res://tools/eight_car_stress_lab/eight_car_stress_lab.gd"
)
const ChecksScript = preload(
	"res://tools/eight_car_stress_lab/eight_car_stress_lab_checks.gd"
)

## Committed BENCHMARKS.md initial physics budget: p99 <= 4 ms per 60 Hz tick.
const TARGET_P99_US := 4000
## A measured p99 above this is reported as missing the committed target.
const DOMINANT_COST := (
	"eight real DriveLab.step_once() calls per tick, each running the "
	+ "MotorBodyAdapter swept prediction/commit against the shared "
	+ "handling-lab colliders; host preemption adds tail latency"
)

var _results: Array[Dictionary] = []
var _scenarios: Array[EightCarStressLab.Scenario] = []
var _first_contact_result: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


func _run() -> void:
	var factory := ChecksScript.new()
	_scenarios = factory.make_scenarios()
	await _case_scenario(ChecksScript.STRAIGHT_CONTACT)
	await _case_scenario(ChecksScript.STRAIGHT_CONTROL)
	await _case_scenario(ChecksScript.SWEEPER_CONTROL)
	await _case_repeat(ChecksScript.STRAIGHT_CONTACT)
	for case_result in _results:
		print("EIGHT_CAR_STRESS_RESULT ", JSON.stringify(case_result))
	var summary := _summary()
	print("EIGHT_CAR_STRESS_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])
	get_tree().quit(0 if bool(summary["pass"]) else 1)


# --- Cases ------------------------------------------------------------------


func _case_scenario(label: String) -> void:
	var checks := ChecksScript.new()
	var scenario := _find(label)
	if scenario == null:
		checks.check(false, "scenario.%s.defined" % label)
		_results.append(_case_result(label, {}, checks))
		return
	var entry := await _execute(scenario)
	var result: Dictionary = entry["result"]
	if label == ChecksScript.STRAIGHT_CONTACT:
		_first_contact_result = result
	_check_scenario(checks, scenario, result)
	_results.append(_case_result(label, result, checks))
	await _teardown(entry)


func _case_repeat(label: String) -> void:
	var checks := ChecksScript.new()
	var scenario := _find(label)
	if scenario == null:
		checks.check(false, "repeat.%s.defined" % label)
		_results.append(_case_result("repeat_" + label, {}, checks))
		return
	var entry := await _execute(scenario)
	var result: Dictionary = entry["result"]
	if _first_contact_result.is_empty():
		checks.check(false, "repeat.first_contact_result_available")
	else:
		checks.check(
			result["final_digest"] == _first_contact_result["final_digest"],
			"repeat.identical_final_state_digest"
		)
		checks.check(
			int(result["ticks"]) == int(_first_contact_result["ticks"]),
			"repeat.identical_tick_count"
		)
		checks.check(
			int(result["contact_car_ticks"])
				== int(_first_contact_result["contact_car_ticks"]),
			"repeat.identical_contact_car_ticks"
		)
		checks.check(
			int(result["wall_contact_car_ticks"])
				== int(_first_contact_result["wall_contact_car_ticks"]),
			"repeat.identical_wall_contact_car_ticks"
		)
		checks.check(
			int(result["refusal_ticks"])
				== int(_first_contact_result["refusal_ticks"]),
			"repeat.identical_refusal_ticks"
		)
		checks.check(
			int(result["nonfinite_state_ticks"])
				== int(_first_contact_result["nonfinite_state_ticks"]),
			"repeat.identical_nonfinite_ticks"
		)
		var first_cars: Array = _first_contact_result["cars"]
		var second_cars: Array = result["cars"]
		var same_counters := true
		for index in range(mini(first_cars.size(), second_cars.size())):
			var first_row: Dictionary = first_cars[index]
			var second_row: Dictionary = second_cars[index]
			if int(first_row["ticks_committed"]) != int(second_row["ticks_committed"]) \
					or int(first_row["contact_ticks"]) != int(second_row["contact_ticks"]) \
					or int(first_row["wall_contact_ticks"]) != int(second_row["wall_contact_ticks"]):
				same_counters = false
		checks.check(same_counters, "repeat.identical_per_car_counters")
	_results.append(_case_result("repeat_" + label, result, checks))
	await _teardown(entry)


# --- Shared assertions ------------------------------------------------------


func _check_scenario(
	checks: EightCarStressLabChecks,
	scenario: EightCarStressLab.Scenario,
	result: Dictionary
) -> void:
	var prefix := scenario.label
	checks.check(
		result.get("failure_reason", "").is_empty(),
		prefix + ".no_failure_reason"
	)
	checks.check(
		int(result.get("ticks", 0)) == int(scenario.max_ticks),
		prefix + ".ran_the_authored_tick_budget"
	)
	checks.check(
		int(result.get("refusal_ticks", 0)) == 0,
		prefix + ".no_adapter_refusals"
	)
	checks.check(
		int(result.get("nonfinite_state_ticks", 0)) == 0,
		prefix + ".no_nonfinite_state_ticks"
	)
	checks.check(
		(result.get("failed_cars", []) as Array).is_empty(),
		prefix + ".no_failed_cars"
	)
	checks.check(
		(result.get("halted_cars", []) as Array).is_empty(),
		prefix + ".no_halted_cars"
	)
	checks.check(
		(result.get("stuck_cars", []) as Array).is_empty(),
		prefix + ".no_stuck_cars"
	)
	var cars: Array = result.get("cars", [])
	checks.check(cars.size() == LabScript.CAR_COUNT, prefix + ".eight_car_rows")
	var expected_steps := int(scenario.max_ticks) + int(scenario.warmup_ticks)
	var all_committed := true
	for row in cars:
		var row_dict: Dictionary = row
		if int(row_dict["steps_called"]) != expected_steps \
				or int(row_dict["ticks_committed"]) != expected_steps:
			all_committed = false
	checks.check(all_committed, prefix + ".every_car_committed_every_tick")
	if scenario.expect_contact:
		checks.check(
			int(result.get("ticks_with_contact", 0)) > 0,
			prefix + ".contact_ticks_present"
		)
		checks.check(
			int(result.get("contact_car_ticks", 0)) > 0,
			prefix + ".contact_car_ticks_positive"
		)
		checks.check(
			float(result.get("min_pair_distance_m", INF)) < 4.0,
			prefix + ".cars_closed_to_contact_range"
		)
	else:
		checks.check(
			int(result.get("ticks_with_contact", 0)) == 0,
			prefix + ".control_has_no_contact"
		)
		checks.check(
			int(result.get("contact_car_ticks", 0)) == 0,
			prefix + ".control_contact_car_ticks_zero"
		)
	checks.check(
		not String(result.get("final_digest", "")).is_empty(),
		prefix + ".final_digest_present"
	)
	var samples: Array = result.get("step_samples_us", [])
	checks.check(samples.size() == int(scenario.max_ticks), prefix + ".one_sample_per_tick")
	checks.check(
		int(result.get("step_time_total_us", 0)) > 0,
		prefix + ".step_time_total_positive"
	)
	checks.check(
		int(result.get("run_wall_time_us", 0))
			>= int(result.get("step_time_total_us", 0)),
		prefix + ".run_wall_time_covers_step_time"
	)
	var finite_samples := true
	for sample in samples:
		if not is_finite(float(sample)) or float(sample) < 0.0:
			finite_samples = false
	checks.check(finite_samples, prefix + ".step_samples_nonnegative_finite")
	if scenario.label == ChecksScript.SWEEPER_CONTROL:
		var all_grounded := true
		var max_heading_change := 0.0
		for row in cars:
			var row_dict: Dictionary = row
			if not bool(row_dict["grounded"]):
				all_grounded = false
			max_heading_change = maxf(
				max_heading_change, absf(float(row_dict["heading_rad"]))
			)
		checks.check(all_grounded, prefix + ".cars_remained_grounded")
		checks.check(max_heading_change > 0.3, prefix + ".cars_cornered")
		result["max_heading_change_rad"] = max_heading_change


# --- Execution helpers ------------------------------------------------------


func _find(label: String) -> EightCarStressLab.Scenario:
	for scenario in _scenarios:
		if scenario.label == label:
			return scenario
	return null


func _execute(scenario: EightCarStressLab.Scenario) -> Dictionary:
	var holder := Node3D.new()
	holder.name = "EightCarStressHolder_" + scenario.label
	add_child(holder)
	var lab = LabScript.new()
	if not await lab.setup(holder):
		var failed := {
			"label": scenario.label,
			"description": scenario.description,
			"bay_id": scenario.bay_id,
			"pass": false,
			"ticks": 0,
			"warmup_ticks": scenario.warmup_ticks,
			"step_samples_us": [],
			"per_car_samples_us": [],
			"step_time_total_us": 0,
			"run_wall_time_us": 0,
			"p50_us": 0,
			"p95_us": 0,
			"p99_us": 0,
			"max_us": 0,
			"mean_us": 0,
			"per_car_mean_us": 0.0,
			"contact_car_ticks": 0,
			"wall_contact_car_ticks": 0,
			"ticks_with_contact": 0,
			"ticks_with_wall_contact": 0,
			"refusal_ticks": 0,
			"refusal_reasons": [],
			"nonfinite_state_ticks": 0,
			"min_pair_distance_m": INF,
			"max_heading_change_rad": 0.0,
			"halted_cars": [],
			"failed_cars": [],
			"stuck_cars": [],
			"cars": [],
			"final_digest": "",
			"failure_reason": "laboratory setup failed: %s" % lab.diagnostic,
			"diagnostic": lab.diagnostic,
		}
		holder.free()
		return {"result": failed, "lab": null, "holder": null}
	var result: Dictionary = await lab.run_scenario(scenario)
	return {"result": result, "lab": lab, "holder": holder}


func _teardown(entry: Dictionary) -> void:
	var holder = entry.get("holder")
	if holder != null and is_instance_valid(holder):
		holder.free()
	await get_tree().process_frame


func _case_result(
	label: String, result: Dictionary, checks: EightCarStressLabChecks
) -> Dictionary:
	return {
		"case": label,
		"pass": checks.failures.is_empty(),
		"checks": checks.checks,
		"checks_failed": checks.failures.size(),
		"failures": checks.failures.duplicate(),
		"measurements": {
			"scenario": result.get("label", label),
			"description": result.get("description", ""),
			"bay_id": result.get("bay_id", ""),
			"ticks": result.get("ticks", 0),
			"warmup_ticks": result.get("warmup_ticks", 0),
			"p50_us": result.get("p50_us", 0),
			"p95_us": result.get("p95_us", 0),
			"p99_us": result.get("p99_us", 0),
			"max_us": result.get("max_us", 0),
			"mean_us": result.get("mean_us", 0),
			"per_car_mean_us": result.get("per_car_mean_us", 0.0),
			"step_time_total_us": result.get("step_time_total_us", 0),
			"run_wall_time_us": result.get("run_wall_time_us", 0),
			"contact_car_ticks": result.get("contact_car_ticks", 0),
			"wall_contact_car_ticks": result.get("wall_contact_car_ticks", 0),
			"ticks_with_contact": result.get("ticks_with_contact", 0),
			"ticks_with_wall_contact": result.get("ticks_with_wall_contact", 0),
			"refusal_ticks": result.get("refusal_ticks", 0),
			"refusal_reasons": result.get("refusal_reasons", []),
			"nonfinite_state_ticks": result.get("nonfinite_state_ticks", 0),
			"min_pair_distance_m": result.get("min_pair_distance_m", INF),
			"max_heading_change_rad": result.get("max_heading_change_rad", 0.0),
			"halted_cars": result.get("halted_cars", []),
			"failed_cars": result.get("failed_cars", []),
			"stuck_cars": result.get("stuck_cars", []),
			"final_digest": result.get("final_digest", ""),
			"failure_reason": result.get("failure_reason", ""),
			"diagnostic": result.get("diagnostic", ""),
		},
		"cars": result.get("cars", []),
	}


func _summary() -> Dictionary:
	var total_checks := 0
	var total_failures := 0
	var failed_cases := 0
	var scenario_rows: Array = []
	var worst_p99 := 0
	for case_result in _results:
		total_checks += int(case_result["checks"])
		total_failures += int(case_result["checks_failed"])
		if not bool(case_result["pass"]):
			failed_cases += 1
		var measurements: Dictionary = case_result["measurements"]
		var p99 := int(measurements.get("p99_us", 0))
		if measurements.get("bay_id", "") != "" and not String(measurements.get("scenario", "")).begins_with("repeat_"):
			worst_p99 = maxi(worst_p99, p99)
			scenario_rows.append({
				"case": case_result["case"],
				"scenario": measurements.get("scenario", case_result["case"]),
				"ticks": measurements.get("ticks", 0),
				"p50_us": measurements.get("p50_us", 0),
				"p95_us": measurements.get("p95_us", 0),
				"p99_us": p99,
				"max_us": measurements.get("max_us", 0),
				"mean_us": measurements.get("mean_us", 0),
				"per_car_mean_us": measurements.get("per_car_mean_us", 0.0),
				"step_time_total_us": measurements.get("step_time_total_us", 0),
				"run_wall_time_us": measurements.get("run_wall_time_us", 0),
				"contact_car_ticks": measurements.get("contact_car_ticks", 0),
				"wall_contact_car_ticks": measurements.get("wall_contact_car_ticks", 0),
				"ticks_with_contact": measurements.get("ticks_with_contact", 0),
				"refusal_ticks": measurements.get("refusal_ticks", 0),
				"nonfinite_state_ticks": measurements.get("nonfinite_state_ticks", 0),
				"min_pair_distance_m": measurements.get("min_pair_distance_m", INF),
				"max_heading_change_rad": measurements.get("max_heading_change_rad", 0.0),
				"meets_p99_target": p99 <= TARGET_P99_US,
			})
	return {
		"schema": "roadstorm.eight_car_stress.summary.v1",
		"cases": _results.size(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"failed_cases": failed_cases,
		"pass": failed_cases == 0,
		"target_p99_us": TARGET_P99_US,
		"worst_p99_us": worst_p99,
		"meets_p99_target": worst_p99 <= TARGET_P99_US,
		"dominant_cost": DOMINANT_COST,
		"scenarios": scenario_rows,
		"witness_sources": ["real_drive_lab_adapter"],
		"synthetic_witnesses": false,
		"rendering_evidenced": false,
		"audio_mix_evidenced": false,
		"controller_verification": false,
		"m3_4_acceptance": false,
		"m3_5_acceptance": false,
	}
