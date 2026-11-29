extends SceneTree
## Headless black-box runner for the M1.3/M1.7 drafting slice.
##
## Run from an isolated project copy (tools/drafting_lab/run_validation.sh
## stages one and imports first):
##   godot --headless --fixed-fps 60 --path <project> \
##       --script res://tools/drafting_lab/validate_drafting_lab.gd
##
## Optional `--case=<id>` selects one case; the default runs every case.
## `--case=intentional_failure` always exits nonzero to prove the harness
## detects a failing check. Each case prints its own machine-readable result;
## the runner prints one DRAFTING_LAB_RESULT line, one CHECKS_TOTAL line and
## calls `quit` on every path.
##
## The pure cases consume explicit scripted `CarState` records. The
## `two_car_measurement` case drives two real `drive_lab.tscn` cars through
## the real `MotorBodyAdapter`/`ArcadeMotor` path. Neither is an M1.3/M1.7
## acceptance claim.

const DriverScript = preload("res://tools/drafting_lab/drafting_lab_driver.gd")
const MeasurementScript = preload("res://tools/drafting_lab/drafting_measurement.gd")
const DraftingModel = preload("res://src/simulation/drafting_model.gd")

const CASE_IDS := [
	"geometry_gap_window",
	"geometry_cone_and_lateral",
	"timing_eligibility",
	"timing_fade",
	"cap_and_no_stacking",
	"tuning_validation",
	"invalid_input_atomicity",
	"deterministic_replay",
	"content_recipe_mapping",
	"two_car_measurement",
]

## Minimum closing-distance advantage over the drafting-off control that the
## lab treats as measurable. The simulation is deterministic; the control's
## residual is float32 position rounding (about 0.06 mm over the straight), so
## a 1 mm threshold is far above the numerical noise and still honest at the
## 5 m boundary, where the follower leaves the window almost immediately.
const CLOSING_ADVANTAGE_MIN_M := 0.001
## Tolerance for the drafting-off control's closing distance. The control is
## not bit-identical to a zero-change run because the two cars' positions round
## differently in float32; the observed residual is well below 1 mm.
const CONTROL_TOLERANCE_M := 0.001
## Tolerance for a pair of runs that must be identical.
const MATCHED_TOLERANCE_M := 1e-6
## Minimum fraction of ticks with full drafting active at a sustained gap.
const ACTIVE_FRACTION_MIN := 0.2

const MEASUREMENT_CONFIGS := [
	{"name": "gap_4", "gap_m": 4.0, "lateral_m": 0.0, "eligible": false, "sustained": false},
	{"name": "gap_5", "gap_m": 5.0, "lateral_m": 0.0, "eligible": true, "sustained": false},
	{"name": "gap_10", "gap_m": 10.0, "lateral_m": 0.0, "eligible": true, "sustained": true},
	{"name": "gap_20", "gap_m": 20.0, "lateral_m": 0.0, "eligible": true, "sustained": true},
	{"name": "gap_21", "gap_m": 21.0, "lateral_m": 0.0, "eligible": false, "sustained": false},
	{"name": "outside_cone", "gap_m": 10.0, "lateral_m": 2.0, "eligible": false, "sustained": false},
	{"name": "outside_lateral", "gap_m": 10.0, "lateral_m": 1.6, "eligible": false, "sustained": false},
]

var _checks := 0
var _failures: Array[String] = []
var _measured: Dictionary = {}
var _finished := false


func _initialize() -> void:
	_run()


func _run() -> void:
	# Let the SceneTree finish initialization before adding laboratory nodes.
	# During `_initialize` the root window is not yet inside the tree, so an
	# immediate `add_child` leaves `Node.get_tree()` null and defers `_ready`.
	await process_frame
	var requested := _requested_case()
	if requested == "intentional_failure":
		_finish(_run_intentional_failure(), 1)
		return
	var case_ids: Array = []
	if requested == "all":
		case_ids = CASE_IDS.duplicate()
	elif CASE_IDS.has(requested):
		case_ids = [requested]
	else:
		printerr(
			"unknown case '%s'; use all, one of %s, or intentional_failure"
			% [requested, str(CASE_IDS)]
		)
		quit(2)
		return
	var results := []
	for case_id in case_ids:
		results.append(await _run_case(str(case_id)))
	var failed_cases := 0
	for result in results:
		if not bool(result["pass"]):
			failed_cases += 1
	var report := {
		"schema": "roadstorm.drafting_lab.validation.v1",
		"engine_version": Engine.get_version_info(),
		"cases": results.size(),
		"checks_total": _checks,
		"checks_failed": _failures.size(),
		"failed_cases": failed_cases,
		"case_results": results,
		"measured": _measured,
		"limitations": LIMITATIONS,
	}
	_finish(report)


func _requested_case() -> String:
	for argument in OS.get_cmdline_args():
		if argument.begins_with("--case="):
			return argument.substr(7)
	var from_environment := OS.get_environment("DRAFTING_LAB_CASE")
	if from_environment != "":
		return from_environment
	return "all"


func _run_case(case_id: String) -> Dictionary:
	var driver := DriverScript.new()
	var lab_case: DraftingLabDriver.Case = driver.new_case(case_id)
	match case_id:
		"geometry_gap_window":
			driver.run_geometry_gap_window(lab_case)
		"geometry_cone_and_lateral":
			driver.run_geometry_cone_and_lateral(lab_case)
		"timing_eligibility":
			driver.run_timing_eligibility(lab_case)
		"timing_fade":
			driver.run_timing_fade(lab_case)
		"cap_and_no_stacking":
			driver.run_cap_and_no_stacking(lab_case)
		"tuning_validation":
			driver.run_tuning_validation(lab_case)
		"invalid_input_atomicity":
			driver.run_invalid_input_atomicity(lab_case)
		"deterministic_replay":
			driver.run_deterministic_replay(lab_case)
		"content_recipe_mapping":
			driver.run_content_recipe_mapping(lab_case)
		"two_car_measurement":
			await _run_two_car_measurement(lab_case)
	_checks += lab_case.checks
	for failure in lab_case.failures:
		_failures.append("%s: %s" % [case_id, failure])
	_measured[case_id] = lab_case.measurements
	print(
		"DRAFTING_LAB_CASE ",
		JSON.stringify({
			"case": lab_case.name,
			"checks": lab_case.checks,
			"checks_failed": lab_case.failures.size(),
			"pass": lab_case.failures.is_empty(),
		})
	)
	return lab_case.result()


# --- Two-car measurement ----------------------------------------------------


func _run_two_car_measurement(lab_case: DraftingLabDriver.Case) -> void:
	var recipe := _load_recipe("res://content/cars/starter/comet.json")
	if recipe.is_empty():
		lab_case.check(false, "two_car_measurement: stock recipe could not be loaded")
		return
	var helper := DriverScript.new()
	var motor_tuning: ArcadeMotor.MotorTuning = helper.motor_tuning_from_recipe(recipe)
	lab_case.check(motor_tuning.is_valid(), "two_car_measurement: stock motor tuning is valid")
	var draft_block: Dictionary = recipe.get("handling", {}).get("drafting", {})
	var draft_tuning := helper.tuning_from_drafting_block(draft_block)
	lab_case.check(draft_tuning.is_valid(), "two_car_measurement: stock drafting tuning is valid")
	lab_case.measure("stock_motor_tuning", {
		"drag_aerodynamic": motor_tuning.drag_aerodynamic,
		"drag_rolling": motor_tuning.drag_rolling,
		"braking_acceleration_m_s2": motor_tuning.braking_acceleration_m_s2,
		"max_drag_reduction": draft_tuning.max_drag_reduction,
	})

	var holder := Node.new()
	holder.name = "DraftingLabHolder"
	root.add_child(holder)
	var measurement := MeasurementScript.new()

	for config in MEASUREMENT_CONFIGS:
		var name := str(config["name"])
		var eligible := bool(config["eligible"])
		var sustained := bool(config["sustained"])
		var on_result: Dictionary = await measurement.run(
			lab_case, holder, name + "_on", float(config["gap_m"]),
			float(config["lateral_m"]), true, motor_tuning, draft_tuning
		)
		var off_result: Dictionary = await measurement.run(
			lab_case, holder, name + "_off", float(config["gap_m"]),
			float(config["lateral_m"]), false, motor_tuning, draft_tuning
		)
		lab_case.measure(name + "_on", on_result)
		lab_case.measure(name + "_off", off_result)
		lab_case.check(on_result["completed"], "%s: drafting-on run completed" % name)
		lab_case.check(off_result["completed"], "%s: drafting-off run completed" % name)
		lab_case.check(
			str(on_result["failure_reason"]).is_empty(),
			"%s: drafting-on failure reason empty" % name
		)
		lab_case.check(
			str(off_result["failure_reason"]).is_empty(),
			"%s: drafting-off failure reason empty" % name
		)
		lab_case.check(
			on_result["ticks"] > 0 and off_result["ticks"] > 0,
			"%s: both runs committed ticks" % name
		)
		lab_case.check(
			absf(float(off_result["closing_distance_m"])) <= CONTROL_TOLERANCE_M,
			"%s: drafting-off control shows no closing advantage" % name
		)
		lab_case.check(
			int(off_result["drafting_active_ticks"]) == 0,
			"%s: drafting-off control never applies drafting" % name
		)
		if eligible:
			lab_case.check(
				float(on_result["closing_distance_m"])
				> float(off_result["closing_distance_m"]) + CLOSING_ADVANTAGE_MIN_M,
				"%s: drafting-on closes measurably more than drafting-off" % name
			)
			lab_case.check(
				float(on_result["closing_distance_m"]) > 0.0,
				"%s: drafting-on closes a positive distance" % name
			)
			lab_case.check(
				float(on_result["max_closing_rate_m_s"]) > 0.0,
				"%s: drafting-on reaches a positive closing rate" % name
			)
			lab_case.check(
				int(on_result["drafting_active_ticks"]) > 0,
				"%s: drafting activates at an eligible gap" % name
			)
			if sustained:
				lab_case.check(
					float(on_result["drafting_active_fraction"]) > ACTIVE_FRACTION_MIN,
					"%s: drafting is active for a substantial fraction" % name
				)
			lab_case.check_close(
				float(on_result["max_drag_reduction"]),
				float(draft_tuning.max_drag_reduction),
				1e-9,
				"%s: observed max drag reduction matches tuning" % name
			)
		else:
			lab_case.check(
				absf(
					float(on_result["closing_distance_m"])
					- float(off_result["closing_distance_m"])
				) <= MATCHED_TOLERANCE_M,
				"%s: ineligible drafting-on matches drafting-off" % name
			)
			lab_case.check(
				int(on_result["drafting_active_ticks"]) == 0,
				"%s: ineligible case never activates drafting" % name
			)
			lab_case.check_close(
				float(on_result["max_drag_reduction"]),
				0.0,
				1e-12,
				"%s: ineligible case applies no reduction" % name
			)
			lab_case.check(
				absf(float(on_result["closing_rate_m_s"])) <= 1e-6,
				"%s: ineligible case has no closing rate" % name
			)

		lab_case.measure(name + "_closing_advantage_m", {
			"on": on_result["closing_distance_m"],
			"off": off_result["closing_distance_m"],
			"overtake_on": on_result["overtake"],
			"overtake_station_m": on_result["overtake_station_m"],
			"projected_catch_time_s": on_result["projected_catch_time_s"],
			"projected_catch_leader_station_m": on_result["projected_catch_leader_station_m"],
		})

	if holder.is_inside_tree():
		holder.get_parent().remove_child(holder)
	holder.free()


func _load_recipe(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


# --- Deliberate failure proof ----------------------------------------------


func _run_intentional_failure() -> Dictionary:
	var driver := DriverScript.new()
	var tuning := driver.default_tuning()
	var leader := driver.make_leader(0.0)
	var follower := driver.make_follower(4.0)
	var state := driver.fresh_state()
	var proposal = null
	for _index in range(60):
		proposal = driver.advance(follower, leader, state, tuning)
		if proposal != null:
			state = proposal.state
	# Deliberately false expectation: 4 m is below the 5 m window, so drafting
	# must never activate. This assertion must fail and the process must exit
	# nonzero, proving the harness detects a failing check.
	var probe: DraftingLabDriver.Case = driver.new_case("intentional_failure")
	probe.check(
		proposal != null and proposal.active,
		"intentional failure probe: 4 m unexpectedly qualified for drafting"
	)
	var proof := {
		"schema": "roadstorm.drafting_lab.validation.v1",
		"proof": "intentional_failure",
		"expected_nonzero_exit": true,
		"observed_checks_failed": probe.failures.size(),
		"pass": probe.failures.is_empty(),
		"failures": probe.failures.duplicate(),
	}
	print("INTENTIONAL_FAILURE_PROOF " + JSON.stringify(proof))
	return proof


# --- Report -----------------------------------------------------------------


const LIMITATIONS := [
	"Pure drafting geometry/timing checks consume explicit scripted CarState records, not integrated physics.",
	"The two-car measurement uses two real DriveLab cars through MotorBodyAdapter and ArcadeMotor, but disables inter-car collision and runs only the flat 500 m straight; it is not a race, traffic or contact test.",
	"The drag reduction is applied by scaling a copy of the caller-supplied motor tuning's drag coefficients; ArcadeMotor.propose itself is unchanged. This is the equivalent committed seam, not a new motor input.",
	"The measurement reports closing distance, closing rate, overtake occurrence and a projected catch point. It does not establish that 2% is perceptible or choose a final game magnitude.",
	"Only one follower and one leader are evaluated. Multi-rival selection, cue presentation, AI/player use and surface/airborne interaction are out of scope.",
	"Default drafting values are the design's initial candidates from docs/GAME_DESIGN.md:65-69 and the starter car handling.drafting block, not frozen product handling.",
	"Headless engine dummy display/audio drivers; no platform, controller or gameplay claim and no M1.3/M1.7 acceptance claim.",
]


func _finish(report: Dictionary, forced_exit: int = -1) -> void:
	if _finished:
		return
	_finished = true
	var passed := _failures.is_empty() and int(report.get("failed_cases", 0)) == 0
	var code := forced_exit
	if code < 0:
		code = 0 if passed else 1
	print("DRAFTING_LAB_RESULT " + JSON.stringify(report))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_checks, _failures.size()])
	quit(code)
