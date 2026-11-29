extends Node
## M1.7 handling-comparison laboratory: three stock starters through the
## authored sweeper and hairpin fixtures.
##
## Scope and honesty. This lab measures the real DriveLab motion path with the
## real ArcadeMotor/Jolt commit chain. It maps each authored starter handling
## block to ArcadeMotor.MotorTuning through the committed HandlingRecipeMapper,
## then drives the committed CalibrationDriver for the grip schedule and a
## deterministic scripted drift schedule (HandlingDriftSchedule) for the drift
## schedule over the authored fixture geometry.
##
## It is a first grip-and-drift measurement, not M1.7 acceptance. DriveLab owns
## one DriftPhaseModel state and forwards its blend/stability factor to the
## motor; this lab records the resulting phase, blend, slip and transition
## telemetry. The authored drift yaw/damping coefficients are mapped through
## HandlingDefinition into MotorTuning, and each drift cell also runs the same
## scripted schedule with a grip-copied-tuning control whose drift slots equal
## the grip slots, isolating the motor response from the steering schedule. No
## car coefficient is tuned. The documented 5% sweeper aim remains a target,
## not a result claimed by this lab.
##
## The existing calibration path sources carry provisional constant target
## speeds (12 m/s sweeper, 18 m/s hairpin). The authored fixtures specify a
## 30 m/s sweeper entry and an 18 m/s hairpin entry. To honour the fixture entry
## condition and avoid deliberately slowing a car below its authored entry, the
## default profile substitutes the fixture entry speed as the controller's
## constant target. This is a controller profile input, not a car coefficient;
## `--provisional-profile` restores the existing path sources' target speeds.

const ChecksScript := preload(
	"res://tools/handling_comparison/handling_comparison_checks.gd"
)
const HandlingMapperScript := preload("res://src/data/handling_recipe_mapper.gd")
const MotorScript := preload("res://src/simulation/arcade_motor.gd")
const AdapterScript := preload("res://src/simulation/motor_body_adapter.gd")
const DriveLabScript := preload("res://src/laboratory/drive_lab.gd")
const DriverScript := preload("res://src/calibration/calibration_driver.gd")
const SweeperSourceScript := preload(
	"res://tools/calibration_path_lab/calibration_path_source.gd"
)
const HairpinSourceScript := preload(
	"res://tools/calibration_hairpin_path_lab/calibration_hairpin_path_source.gd"
)
const DriftPhaseModelScript := preload("res://src/simulation/drift_phase_model.gd")
const CarStateScript := preload("res://src/simulation/car_state.gd")
const DriverCommandScript := preload("res://src/simulation/driver_command.gd")
const DriftScheduleScript := preload(
	"res://tools/handling_comparison/drift_schedule.gd"
)

const DRIVE_LAB_SCENE_PATH := "res://scenes/laboratory/drive_lab.tscn"
const CAR_RECIPE_DIR := "res://content/cars/starter/"
const CAR_FILES: Array = ["comet.json", "sparrow.json", "slidewinder.json"]
const CAR_IDS: Array = ["car.balanced_starter", "car.sparrow", "car.slidewinder"]

## Fixture contracts from fixtures/handling/{sweeper,hairpin}.json. The entry
## speed is the authored rolling start; the measured section is station 0 to
## the authored finish station. Corner-entry and corner-exit stations come from
## the authored path sources and drive the deterministic drift window.
const FIXTURES := {
	"sweeper": {
		"fixture_id": "fixture.handling.sweeper",
		"entry_speed_m_s": 30.0,
		"road_half_width_m": 6.0,
		"max_ticks": 6000,
		"corner_entry_station_m": SweeperSourceScript.EXPECTED_APPROACH_LENGTH_M,
		"corner_exit_station_m": (
			SweeperSourceScript.EXPECTED_APPROACH_LENGTH_M
			+ SweeperSourceScript.EXPECTED_ARC_LENGTH_M
		),
		"arc_length_m": SweeperSourceScript.EXPECTED_ARC_LENGTH_M,
		"source_expected_origin": Vector3(0.0, 0.0, 60.0),
	},
	"hairpin": {
		"fixture_id": "fixture.handling.hairpin",
		"entry_speed_m_s": 18.0,
		"road_half_width_m": 6.0,
		"max_ticks": 4000,
		"corner_entry_station_m": HairpinSourceScript.EXPECTED_APPROACH_LENGTH_M,
		"corner_exit_station_m": (
			HairpinSourceScript.EXPECTED_APPROACH_LENGTH_M
			+ HairpinSourceScript.EXPECTED_ARC_LENGTH_M
		),
		"arc_length_m": HairpinSourceScript.EXPECTED_ARC_LENGTH_M,
		"source_expected_origin": Vector3(240.0, 0.0, 60.0),
	},
}

## One real run uses the ordinary calibration follower (grip and the
## drift-disabled control), the scripted drift schedule with the authored
## tuning, or the same schedule with a grip-copied-tuning control.
enum RunMode { GRIP, DRIFT, DRIFT_CONTROL, DRIFT_GRIP_TUNING }
const FIXTURE_ORDER: Array = ["sweeper", "hairpin"]

const DEFAULT_RUNS_PER_CELL := 10
## Motor-level coefficient probe operating point. The real fixtures run far
## above the authored yaw-rate caps, where both grip and drift gains saturate;
## this low-speed, laterally moving state keeps the yaw demand below every
## stock cap so the authored coefficients can act.
const MOTOR_PROBE_FORWARD_SPEED_M_S := 1.5
const MOTOR_PROBE_LATERAL_SPEED_M_S := 1.0
const MOTOR_PROBE_STEER := 0.6
const MOTOR_PROBE_YAW_TARGET_RAD := 0.5
const MOTOR_PROBE_MAX_TICKS := 600
const SETTLE_FRAMES := 10
const CLEANUP_FRAMES := 8
## Ordered-progress search half-window. The hairpin approach and exit legs are
## 60 m apart, so a 12 m window cannot select the wrong leg while the car stays
## on the road.
const STATION_WINDOW_M := 12.0
const STATION_MONOTONIC_TOLERANCE_M := 0.01
const PATH_PROBE_TOLERANCE_M := 1e-3
## Same-host repeat tolerance for independently recorded numeric metrics.
const REPEAT_TOLERANCE := 1e-6
const HULL_REST_CLEARANCE_M := 0.02
const SUMMARY_SCHEMA := "roadstorm.handling_comparison.summary.v1"

var _holder: Node3D = null
var _case_results: Array = []
var _total_checks := 0
var _total_failures := 0
var _cars: Array = []
var _fixture_results: Dictionary = {}
var _driver_tuning: DriverScript.Tuning = null
var _runs_per_cell := DEFAULT_RUNS_PER_CELL
var _use_provisional_profile := false
var _drift_fixture_results: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_holder = Node3D.new()
	_holder.name = "HandlingComparisonLabHolder"
	add_child(_holder)
	_parse_user_args()
	_run()


func _parse_user_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--runs="):
			var value := int(arg.substr("--runs=".length()))
			if value > 0:
				_runs_per_cell = value
		elif arg == "--provisional-profile":
			_use_provisional_profile = true


# --- Orchestration --------------------------------------------------------


func _run() -> void:
	_driver_tuning = DriverScript.Tuning.make()

	var cars_case := ChecksScript.Case.new()
	cars_case.name = "authored_car_mapping"
	_cars = _case_authored_car_mapping(cars_case)
	_record_case(cars_case)

	var motor_probe_case := ChecksScript.Case.new()
	motor_probe_case.name = "motor_drift_coefficient_probe"
	_case_motor_drift_coefficient_probe(motor_probe_case)
	_record_case(motor_probe_case)

	for fixture_id in FIXTURE_ORDER:
		var fixture_case := ChecksScript.Case.new()
		fixture_case.name = fixture_id + "_grip_comparison"
		await _case_fixture_comparison(fixture_case, fixture_id)
		_record_case(fixture_case)

	for fixture_id in FIXTURE_ORDER:
		var drift_case := ChecksScript.Case.new()
		drift_case.name = fixture_id + "_drift_comparison"
		await _case_fixture_drift_comparison(drift_case, fixture_id)
		_record_case(drift_case)

	var spread_case := ChecksScript.Case.new()
	spread_case.name = "stock_spread_report"
	_case_stock_spread(spread_case)
	_record_case(spread_case)

	var refusal_case := ChecksScript.Case.new()
	refusal_case.name = "mapping_refusal_control"
	_case_mapping_refusal(refusal_case)
	_record_case(refusal_case)

	var failed_cases := 0
	for result in _case_results:
		if not bool(result["pass"]):
			failed_cases += 1
	var cars_summary := []
	for car in _cars:
		var entry: Dictionary = car.duplicate(true)
		entry["tuning"] = "<ArcadeMotor.MotorTuning>"
		cars_summary.append(entry)
	var summary := {
		"schema": SUMMARY_SCHEMA,
		"status": "first_grip_and_drift_measurement_not_m1_7_acceptance",
		"scope": (
			"three stock starters through the authored sweeper and hairpin "
			+ "fixtures on the real DriveLab motor/gearbox/MotorBodyAdapter path, "
			+ "with grip and scripted-drift schedules"
		),
		"controller": {
			"grip": "calibration_driver",
			"grip_version": DriverScript.DRIVER_VERSION,
			"drift": HandlingDriftSchedule.SCHEDULE_ID,
			"drift_version": HandlingDriftSchedule.SCHEDULE_VERSION,
			"drift_disabled_control": "calibration_driver",
		},
		"profile_policy": (
			"provisional_path_source_target_speeds"
			if _use_provisional_profile
			else "fixture_entry_speed_as_constant_target"
		),
		"runs_per_cell": _runs_per_cell,
		"backend": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"engine_version": Engine.get_version_info(),
		"cases": _case_results.size(),
		"cases_passed": _case_results.size() - failed_cases,
		"checks": _total_checks,
		"checks_failed": _total_failures,
		"pass": failed_cases == 0,
		"cars": cars_summary,
		"fixtures": _fixture_results.duplicate(true),
		"drift_fixtures": _drift_fixture_results.duplicate(true),
		"case_results": _case_results.duplicate(true),
	}
	print("HANDLING_COMPARISON_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", _total_checks, " CHECKS_FAILED=", _total_failures)
	_write_summary_if_requested(summary)
	get_tree().quit(0 if failed_cases == 0 else 1)


func _write_summary_if_requested(summary: Dictionary) -> void:
	var out_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--summary-out="):
			out_path = arg.substr("--summary-out=".length())
			break
	if out_path.is_empty():
		return
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write handling comparison summary to %s" % out_path)
		return
	file.store_string(JSON.stringify(summary, "  ", false, true))
	file.close()
	print("HANDLING_COMPARISON_SUMMARY_WRITTEN ", out_path)


func _record_case(c) -> void:
	var result: Dictionary = c.result()
	_case_results.append(result)
	_total_checks += int(result["checks"])
	_total_failures += int(result["checks_failed"])
	print(
		"HANDLING_COMPARISON_CASE ",
		JSON.stringify({
			"case": result["case"],
			"checks": result["checks"],
			"checks_failed": result["checks_failed"],
			"pass": result["pass"],
		})
	)


# --- Case 1: authored car mapping -----------------------------------------


func _case_authored_car_mapping(c) -> Array:
	var cars: Array = []
	c.equal(CAR_FILES.size(), 3, "mapping.three_starter_recipes_declared")
	for index in range(CAR_FILES.size()):
		var file_name := String(CAR_FILES[index])
		var recipe_path := CAR_RECIPE_DIR + file_name
		var label := "mapping." + file_name
		if not FileAccess.file_exists(recipe_path):
			c.check(false, label + ".recipe_present")
			continue
		var text := FileAccess.get_file_as_string(recipe_path)
		var parsed: Variant = JSON.parse_string(text)
		if typeof(parsed) != TYPE_DICTIONARY:
			c.check(false, label + ".recipe_parses")
			continue
		var recipe: Dictionary = parsed
		var result = HandlingMapperScript.map_handling(recipe)
		c.check(bool(result.ok), label + ".handling_mapper_accepts")
		if not bool(result.ok):
			c.measurements[label + "_diagnostics"] = result.diagnostics.duplicate(true)
			continue
		var handling = result.handling
		c.check(handling != null, label + ".handling_present")
		if handling == null:
			continue
		c.equal(String(handling.definition_id), String(CAR_IDS[index]) + ".handling", label + ".definition_id")
		c.equal(int(handling.status), 0, label + ".status_provisional")
		c.check(String(handling.revision) == String(recipe.get("revision", "")), label + ".revision_matches_recipe")
		# The mapper copies the authored drift coefficients unchanged; check the
		# typed values against the source recipe, not only against the mapping.
		var recipe_handling: Dictionary = recipe["handling"]
		var recipe_yaw_gain: Dictionary = recipe_handling["yaw_gain"]
		var recipe_lateral_damping: Dictionary = recipe_handling["lateral_damping"]
		c.close(
			float(handling.yaw_gain_drift),
			float(recipe_yaw_gain["drift"]),
			0.0,
			label + ".yaw_gain_drift_matches_recipe"
		)
		c.close(
			float(handling.lateral_damping_drift_per_s),
			float(recipe_lateral_damping["drift_per_s"]),
			0.0,
			label + ".lateral_damping_drift_matches_recipe"
		)

		var curve: Array = []
		for point in handling.get_acceleration_points():
			curve.append(
				MotorScript.SpeedAccelerationPoint.make(
					float(point.speed_m_s), float(point.acceleration_m_s2)
				)
			)
		var tuning := MotorScript.MotorTuning.make(
			curve,
			float(handling.braking_acceleration_m_s2),
			float(handling.drag_aerodynamic),
			float(handling.drag_rolling),
			float(handling.yaw_gain_grip),
			float(handling.max_yaw_rate_rad_s),
			float(handling.lateral_damping_grip_per_s),
			float(handling.reverse_trigger_speed_m_s),
			float(handling.reverse_hold_time_s),
			float(handling.reverse_acceleration_m_s2),
			float(handling.reverse_top_speed_m_s),
			float(handling.yaw_gain_drift),
			float(handling.lateral_damping_drift_per_s),
		)
		c.check(tuning != null and tuning.is_valid(), label + ".motor_tuning_valid")
		if tuning == null or not tuning.is_valid():
			c.measurements[label + "_tuning_invalid"] = true
			continue

		# The mapped MotorTuning must carry the authored values exactly. This is
		# the lab's evidence that no coefficient was substituted or tuned.
		c.equal(tuning.acceleration_curve.size(), curve.size(), label + ".curve_point_count")
		var curve_matches := tuning.acceleration_curve.size() == curve.size()
		for point_index in range(mini(tuning.acceleration_curve.size(), curve.size())):
			var mapped_point = tuning.acceleration_curve[point_index]
			var authored_point = curve[point_index]
			if (
				absf(float(mapped_point.speed_m_s) - float(authored_point.speed_m_s)) > 0.0
				or absf(float(mapped_point.acceleration_m_s2) - float(authored_point.acceleration_m_s2)) > 0.0
			):
				curve_matches = false
		c.check(curve_matches, label + ".curve_exact")
		c.close(float(tuning.braking_acceleration_m_s2), float(handling.braking_acceleration_m_s2), 0.0, label + ".braking_exact")
		c.close(float(tuning.drag_aerodynamic), float(handling.drag_aerodynamic), 0.0, label + ".drag_aero_exact")
		c.close(float(tuning.drag_rolling), float(handling.drag_rolling), 0.0, label + ".drag_rolling_exact")
		c.close(float(tuning.yaw_gain_grip), float(handling.yaw_gain_grip), 0.0, label + ".yaw_gain_grip_exact")
		c.close(float(tuning.max_yaw_rate_rad_s), float(handling.max_yaw_rate_rad_s), 0.0, label + ".max_yaw_rate_exact")
		c.close(float(tuning.lateral_damping_grip_per_s), float(handling.lateral_damping_grip_per_s), 0.0, label + ".lateral_damping_exact")
		c.close(float(tuning.yaw_gain_drift), float(handling.yaw_gain_drift), 0.0, label + ".yaw_gain_drift_exact")
		c.close(
			float(tuning.lateral_damping_drift_per_s),
			float(handling.lateral_damping_drift_per_s),
			0.0,
			label + ".lateral_damping_drift_exact"
		)
		c.close(float(tuning.reverse_trigger_speed_m_s), float(handling.reverse_trigger_speed_m_s), 0.0, label + ".reverse_trigger_exact")
		c.close(float(tuning.reverse_hold_time_s), float(handling.reverse_hold_time_s), 0.0, label + ".reverse_hold_exact")
		c.close(float(tuning.reverse_acceleration_m_s2), float(handling.reverse_acceleration_m_s2), 0.0, label + ".reverse_accel_exact")
		c.close(float(tuning.reverse_top_speed_m_s), float(handling.reverse_top_speed_m_s), 0.0, label + ".reverse_top_exact")

		var car := {
			"file": file_name,
			"car_id": String(recipe.get("car_id", "")),
			"display_name": String(recipe.get("display_name", "")),
			"revision": String(recipe.get("revision", "")),
			"status": String(recipe.get("status", "")),
			"handling_definition_id": String(handling.definition_id),
			"tuning": tuning,
			"coefficients": {
				"acceleration_curve_speeds_m_s": handling.acceleration_curve_speeds_m_s.duplicate(),
				"acceleration_curve_accelerations_m_s2": handling.acceleration_curve_accelerations_m_s2.duplicate(),
				"braking_acceleration_m_s2": float(handling.braking_acceleration_m_s2),
				"drag_aerodynamic": float(handling.drag_aerodynamic),
				"drag_rolling": float(handling.drag_rolling),
				"yaw_gain_grip": float(handling.yaw_gain_grip),
				"yaw_gain_drift": float(handling.yaw_gain_drift),
				"max_yaw_rate_rad_s": float(handling.max_yaw_rate_rad_s),
				"lateral_damping_grip_per_s": float(handling.lateral_damping_grip_per_s),
				"lateral_damping_drift_per_s": float(handling.lateral_damping_drift_per_s),
				"reverse_trigger_speed_m_s": float(handling.reverse_trigger_speed_m_s),
				"reverse_hold_time_s": float(handling.reverse_hold_time_s),
				"reverse_acceleration_m_s2": float(handling.reverse_acceleration_m_s2),
				"reverse_top_speed_m_s": float(handling.reverse_top_speed_m_s),
			},
		}
		c.measurements[label + "_coefficients"] = car["coefficients"].duplicate(true)
		cars.append(car)
	c.equal(cars.size(), 3, "mapping.three_cars_mapped")
	return cars


# --- Motor-level drift coefficient probe ----------------------------------


## Direct kernel probe that the authored drift slots change motor response.
## The full-speed fixture schedules stay above the authored yaw-rate caps (and
## the kernel preserves body-frame velocity, so no lateral speed is generated),
## which masks the coefficients there. This probe uses the real mapped car
## tunings at a low-speed state below every stock cap, with an initial lateral
## speed so both yaw gain and lateral damping act, and measures the resulting
## heading/velocity and time-to-yaw difference between the authored tuning and
## a grip-copied control.
func _case_motor_drift_coefficient_probe(c) -> void:
	for car in _cars:
		var car_id := String(car["car_id"])
		var label := "motor_probe." + car_id
		var authored: MotorScript.MotorTuning = car["tuning"]
		var grip_copy: MotorScript.MotorTuning = _mode_tuning(car, RunMode.DRIFT_GRIP_TUNING)
		c.check(authored != null and grip_copy != null, label + ".tunings_present")
		if authored == null or grip_copy == null:
			continue
		c.close(
			float(grip_copy.yaw_gain_drift),
			float(authored.yaw_gain_grip),
			0.0,
			label + ".grip_copy_yaw_slot_equals_grip"
		)
		c.close(
			float(grip_copy.lateral_damping_drift_per_s),
			float(authored.lateral_damping_grip_per_s),
			0.0,
			label + ".grip_copy_damping_slot_equals_grip"
		)

		var forward := Vector2(0.0, 1.0)
		var right := Vector2(1.0, 0.0)
		var state := CarStateScript.new()
		state.heading_rad = 0.0
		state.grounded = true
		state.velocity_m_s = (
			forward * MOTOR_PROBE_FORWARD_SPEED_M_S
			+ right * MOTOR_PROBE_LATERAL_SPEED_M_S
		)
		var command := DriverCommandScript.create(MOTOR_PROBE_STEER, 0.0, 0.0, 0.0)
		c.check(command != null, label + ".command_valid")
		if command == null:
			continue

		var drift_proposal := MotorScript.propose(
			state, command, authored, MotorScript.DT, 1.0, 1.0
		)
		var copy_proposal := MotorScript.propose(
			state, command, grip_copy, MotorScript.DT, 1.0, 1.0
		)
		var blend_zero := MotorScript.propose(
			state, command, authored, MotorScript.DT, 0.0, 1.0
		)
		c.check(
			drift_proposal != null and copy_proposal != null and blend_zero != null,
			label + ".proposals_present"
		)
		if drift_proposal == null or copy_proposal == null or blend_zero == null:
			continue

		# Blend 0 on the authored tuning must reproduce the grip-copied result
		# exactly; only blend 1 exposes the authored drift slots.
		c.check(
			blend_zero.yaw_delta_rad == copy_proposal.yaw_delta_rad
			and blend_zero.state.velocity_m_s == copy_proposal.state.velocity_m_s,
			label + ".blend_zero_equals_grip_copy"
		)
		var yaw_reduction := absf(copy_proposal.yaw_delta_rad) - absf(
			drift_proposal.yaw_delta_rad
		)
		c.check(yaw_reduction > 1e-6, label + ".authored_drift_yaw_gain_reduces_yaw")
		c.close(
			absf(drift_proposal.yaw_delta_rad)
			/ absf(copy_proposal.yaw_delta_rad),
			float(authored.yaw_gain_drift) / float(authored.yaw_gain_grip),
			1e-9,
			label + ".yaw_delta_ratio_matches_authored_gain_ratio"
		)
		c.check(
			drift_proposal.state.lateral_speed_m_s()
			> copy_proposal.state.lateral_speed_m_s(),
			label + ".authored_drift_damping_retains_lateral_speed"
		)

		var drift_ticks := _ticks_to_heading_change(
			authored, state, command, MOTOR_PROBE_YAW_TARGET_RAD
		)
		var copy_ticks := _ticks_to_heading_change(
			grip_copy, state, command, MOTOR_PROBE_YAW_TARGET_RAD
		)
		c.check(
			drift_ticks > 0 and copy_ticks > 0,
			label + ".time_to_yaw_reached_for_both_tunings"
		)
		if drift_ticks > 0 and copy_ticks > 0:
			var time_ratio := float(drift_ticks) / float(copy_ticks)
			var tick_noise := 1.0 / float(copy_ticks)
			c.check(
			absf(time_ratio - 1.0) > tick_noise,
			label + ".elapsed_ratio_beyond_tick_noise"
			)
			c.measurements[label + "_drift_ticks"] = drift_ticks
			c.measurements[label + "_grip_copy_ticks"] = copy_ticks
			c.measurements[label + "_drift_grip_time_ratio"] = time_ratio
			c.measurements[label + "_tick_noise"] = tick_noise

		c.measurements[label + "_yaw_reduction_rad"] = yaw_reduction
		c.measurements[label + "_lateral_speed_drift_m_s"] = drift_proposal.state.lateral_speed_m_s()
		c.measurements[label + "_lateral_speed_grip_copy_m_s"] = (
			copy_proposal.state.lateral_speed_m_s()
		)


## Count committed pure-motor ticks until the wrapped absolute heading change
## from `state` reaches `target_rad`. Returns -1 if the target is never reached
## or a proposal is refused.
func _ticks_to_heading_change(
	tuning: MotorScript.MotorTuning,
	state,
	command,
	target_rad: float
) -> int:
	var current: CarStateScript = state.copy()
	var start_heading: float = current.heading_rad
	for tick in range(MOTOR_PROBE_MAX_TICKS):
		var proposal := MotorScript.propose(
			current, command, tuning, MotorScript.DT, 1.0, 1.0
		)
		if proposal == null:
			return -1
		current = proposal.state
		var delta := absf(
			fposmod(current.heading_rad - start_heading + PI, TAU) - PI
		)
		if delta >= target_rad:
			return tick + 1
	return -1


# --- Case 2/3: fixture comparison -----------------------------------------


func _case_fixture_comparison(c, fixture_id: String) -> void:
	var fixture: Dictionary = FIXTURES[fixture_id]
	var path = _build_fixture_path(fixture_id)
	c.check(path != null and path.is_valid(), fixture_id + ".path_valid")
	if path == null or not path.is_valid():
		c.measurements[fixture_id + "_path_error"] = "missing or invalid path"
		return
	var path_summary := _path_summary(path, fixture_id)
	c.measurements[fixture_id + "_path"] = path_summary
	c.equal(String(path_summary["fixture_id"]), String(fixture["fixture_id"]), fixture_id + ".fixture_id")
	c.close(float(path_summary["length_m"]), float(path_summary["expected_length_m"]), 1e-4, fixture_id + ".path_length")
	c.equal(int(path_summary["sample_count"]), int(path_summary["expected_sample_count"]), fixture_id + ".sample_count")

	var per_car: Dictionary = {}
	for car in _cars:
		var car_id := String(car["car_id"])
		var car_runs: Array = []
		for run_index in range(_runs_per_cell):
			var run: Dictionary = await _run_one(fixture_id, car, path, float(fixture["entry_speed_m_s"]), run_index)
			car_runs.append(run)
			await _settle()
		var clean_runs := 0
		var elapsed_values: Array = []
		var worst_repeat_diff := 0.0
		var worst_repeat_metric_diff := 0.0
		var repeat_metric_mismatches := 0
		var repeat_fields: Array = [
			"ticks", "grounded_ticks", "contact_ticks", "wall_contact_ticks",
			"max_abs_lateral_error_m", "max_nearest_distance_m",
			"min_speed_m_s", "max_speed_m_s", "final_station_m",
			"final_speed_m_s",
		]
		for run_index in range(car_runs.size()):
			var run: Dictionary = car_runs[run_index]
			if bool(run.get("clean", false)):
				clean_runs += 1
			elapsed_values.append(float(run.get("elapsed_time_s", NAN)))
			if run_index > 0:
				worst_repeat_diff = maxf(
					worst_repeat_diff,
					absf(float(run.get("elapsed_time_s", NAN)) - float(car_runs[0].get("elapsed_time_s", NAN)))
				)
				for field in repeat_fields:
					var diff := absf(
						float(run.get(field, NAN)) - float(car_runs[0].get(field, NAN))
					)
					if is_finite(diff):
						worst_repeat_metric_diff = maxf(worst_repeat_metric_diff, diff)
					else:
						repeat_metric_mismatches += 1
		var median_elapsed := _median(elapsed_values)
		per_car[car_id] = {
			"display_name": car["display_name"],
			"runs": car_runs,
			"runs_completed": car_runs.size(),
			"runs_clean": clean_runs,
			"median_elapsed_time_s": median_elapsed,
			"elapsed_time_values_s": elapsed_values.duplicate(),
			"worst_repeat_time_diff_s": worst_repeat_diff,
			"worst_repeat_metric_diff": worst_repeat_metric_diff,
			"repeat_compared_fields": repeat_fields.duplicate(),
		}
		c.equal(car_runs.size(), _runs_per_cell, fixture_id + "." + car_id + ".runs_completed")
		c.check(clean_runs == _runs_per_cell, fixture_id + "." + car_id + ".all_runs_clean")
		c.check(worst_repeat_diff <= REPEAT_TOLERANCE, fixture_id + "." + car_id + ".repeat_within_tolerance")
		c.equal(repeat_metric_mismatches, 0, fixture_id + "." + car_id + ".repeat_metrics_all_finite")
		c.check(
			worst_repeat_metric_diff <= REPEAT_TOLERANCE,
			fixture_id + "." + car_id + ".repeat_metrics_within_tolerance"
		)
		c.measurements[fixture_id + "_" + car_id + "_median_elapsed_time_s"] = median_elapsed
		c.measurements[fixture_id + "_" + car_id + "_runs_clean"] = clean_runs
		c.measurements[fixture_id + "_" + car_id + "_worst_repeat_metric_diff"] = worst_repeat_metric_diff

	var spread := _spread(per_car)
	c.measurements[fixture_id + "_stock_spread"] = spread
	c.check(is_finite(float(spread)), fixture_id + ".stock_spread_finite")
	_fixture_results[fixture_id] = {
		"fixture_id": fixture["fixture_id"],
		"entry_speed_m_s": float(fixture["entry_speed_m_s"]),
		"road_half_width_m": float(fixture["road_half_width_m"]),
		"path": path_summary,
		"profile_policy": "provisional" if _use_provisional_profile else "fixture_entry",
		"controller": "calibration_driver",
		"runs_per_cell": _runs_per_cell,
		"per_car": per_car,
		"stock_spread": spread,
		"grip_runs_per_car": _runs_per_cell,
		"drift_case": fixture_id + "_drift_comparison",
	}


func _build_fixture_path(fixture_id: String):
	if fixture_id == "sweeper":
		var built: Dictionary = SweeperSourceScript.build()
		if not bool(built.get("ok", false)):
			return null
		var path = built["path"]
		if _use_provisional_profile:
			return path
		return _with_target_speed(
			path,
			float(FIXTURES["sweeper"]["entry_speed_m_s"]),
			String(path.version) + "+fixture_entry_speed"
		)
	if fixture_id == "hairpin":
		var built: Dictionary = HairpinSourceScript.build()
		if not bool(built.get("ok", false)):
			return null
		var path = built["path"]
		if _use_provisional_profile:
			return path
		return _with_target_speed(
			path,
			float(FIXTURES["hairpin"]["entry_speed_m_s"]),
			String(path.version) + "+fixture_entry_speed"
		)
	return null


func _with_target_speed(path, speed_m_s: float, version: String):
	var stations: Array = []
	var positions: Array = []
	var speeds: Array = []
	for sample in path.samples:
		stations.append(float(sample.s_m))
		positions.append(sample.position_m)
		speeds.append(speed_m_s)
	return DriverScript.CalibrationPath.from_arrays(stations, positions, speeds, version)


func _path_summary(path, fixture_id: String) -> Dictionary:
	var stations: Array = []
	var positions: Array = []
	for sample in path.samples:
		stations.append(float(sample.s_m))
		positions.append([float(sample.position_m.x), float(sample.position_m.y)])
	var is_sweeper := fixture_id == "sweeper"
	return {
		"path_version": String(path.version),
		"sample_count": path.samples.size(),
		"expected_sample_count": 290 if is_sweeper else 156,
		"length_m": float(path.length_m()),
		"expected_length_m": (
			float(SweeperSourceScript.EXPECTED_TOTAL_LENGTH_M)
			if is_sweeper
			else float(HairpinSourceScript.EXPECTED_TOTAL_LENGTH_M)
		),
		"first_station_m": float(path.first_s_m()),
		"last_station_m": float(path.last_s_m()),
		"fixture_id": (
			SweeperSourceScript.EXPECTED_FIXTURE_ID
			if is_sweeper
			else HairpinSourceScript.EXPECTED_FIXTURE_ID
		),
		"stations_m": stations.duplicate(),
		"positions_xy_m": positions.duplicate(true),
	}


# --- Drift-leg comparison -------------------------------------------------


func _case_fixture_drift_comparison(c, fixture_id: String) -> void:
	var fixture: Dictionary = FIXTURES[fixture_id]
	var path = _build_fixture_path(fixture_id)
	c.check(path != null and path.is_valid(), fixture_id + ".drift.path_valid")
	if path == null or not path.is_valid():
		c.measurements[fixture_id + "_drift_path_error"] = "missing or invalid path"
		return
	var corner_entry := float(fixture["corner_entry_station_m"])
	var corner_exit := float(fixture["corner_exit_station_m"])
	c.close(
		corner_exit - corner_entry,
		float(fixture["arc_length_m"]),
		1e-4,
		fixture_id + ".drift.authored_arc_stations"
	)
	var plan: Dictionary = DriftScheduleScript.make_plan(path, corner_entry, corner_exit)
	c.measurements[fixture_id + "_drift_plan"] = plan.duplicate(true)

	# The drift leg is only meaningful because the kernel carries the optional
	# drift coefficients and DriveLab forwards the phase blend to the motor.
	# Record both wiring facts here instead of a separate unavailable-gap case.
	var tuning := MotorScript.MotorTuning.make()
	var property_names := []
	for property in tuning.get_property_list():
		property_names.append(String(property.get("name", "")))
	c.check(property_names.has("yaw_gain_drift"), fixture_id + ".drift.motor_yaw_field_present")
	c.check(
		property_names.has("lateral_damping_drift_per_s"),
		fixture_id + ".drift.motor_damping_field_present"
	)
	c.measurements[fixture_id + "_motor_tuning_properties"] = property_names.duplicate()

	var grip_result: Dictionary = _fixture_results.get(fixture_id, {})
	var per_car: Dictionary = {}
	for car in _cars:
		var car_id := String(car["car_id"])
		var runs: Array = []
		for run_index in range(_runs_per_cell):
			var run: Dictionary = await _run_one(
				fixture_id, car, path, float(fixture["entry_speed_m_s"]),
				run_index, RunMode.DRIFT
			)
			runs.append(run)
			await _settle()
		var control: Dictionary = await _run_one(
			fixture_id, car, path, float(fixture["entry_speed_m_s"]),
			0, RunMode.DRIFT_CONTROL
		)
		await _settle()
		# Same scripted drift schedule with a grip-copied tuning isolates the
		# motor response from the steering schedule: the commands, path, start,
		# phase model and blend trace are identical except that the drift slots
		# equal the grip values.
		var grip_tuning_run: Dictionary = await _run_one(
			fixture_id, car, path, float(fixture["entry_speed_m_s"]),
			0, RunMode.DRIFT_GRIP_TUNING
		)
		await _settle()
		var aggregate := _aggregate_drift_runs(c, runs, control, fixture_id, car_id)
		per_car[car_id] = aggregate["report"]
		per_car[car_id]["display_name"] = car["display_name"]
		for key in aggregate["measurements"]:
			c.measurements[key] = aggregate["measurements"][key]
		var grip_car: Dictionary = grip_result.get("per_car", {}).get(car_id, {})
		var grip_median := float(grip_car.get("median_elapsed_time_s", NAN))
		var drift_median := float(aggregate["report"]["median_elapsed_time_s"])
		c.check(is_finite(grip_median), fixture_id + "." + car_id + ".drift.grip_pair_median_finite")
		c.check(
			is_finite(drift_median) and drift_median > 0.0,
			fixture_id + "." + car_id + ".drift.median_finite"
		)
		if is_finite(grip_median) and is_finite(drift_median) and grip_median > 0.0:
			var ratio := drift_median / grip_median
			c.check(is_finite(ratio) and ratio > 0.0, fixture_id + "." + car_id + ".drift.elapsed_ratio_finite")
			c.measurements[fixture_id + "_" + car_id + "_drift_grip_elapsed_ratio"] = ratio
			aggregate["report"]["drift_grip_elapsed_ratio"] = ratio
			# One 60 Hz tick in either median is the tick-level time noise; a
			# mapped drift response must move the ratio beyond it.
			var tick_noise := (1.0 / 60.0) / maxf(grip_median, drift_median)
			c.measurements[
				fixture_id + "_" + car_id + "_elapsed_ratio_tick_noise"
			] = tick_noise
			c.measurements[
				fixture_id + "_" + car_id + "_elapsed_ratio_deviation"
			] = absf(ratio - 1.0)
		else:
			c.check(false, fixture_id + "." + car_id + ".drift.elapsed_ratio_finite")

		var coefficient_deltas := _final_state_deltas(runs[0], grip_tuning_run)
		var coefficient_heading := float(coefficient_deltas["heading_delta_rad"])
		var coefficient_velocity := float(coefficient_deltas["velocity_delta_m_s"])
		c.check(
			bool(grip_tuning_run.get("clean", false)),
			fixture_id + "." + car_id + ".drift.grip_tuning_control_clean"
		)
		var grip_tuning_drift: Dictionary = grip_tuning_run.get("drift", {})
		c.measurements[
			fixture_id + "_" + car_id + "_grip_tuning_control_peak_blend"
		] = float(grip_tuning_drift.get("peak_blend", NAN))
		c.measurements[
			fixture_id + "_" + car_id + "_grip_tuning_control_sustained_ticks"
		] = int(grip_tuning_drift.get("sustained_ticks", -1))
		# The grip-copied control must be a real drift run, not an accidental
		# follower: it has to reach sustained full blend under the same schedule.
		c.check(
			float(grip_tuning_drift.get("peak_blend", 0.0)) >= 0.99,
			fixture_id + "." + car_id + ".drift.grip_tuning_control_reaches_sustained_blend"
		)
		c.check(
			is_finite(coefficient_heading) and is_finite(coefficient_velocity)
			and (
				coefficient_heading > REPEAT_TOLERANCE
				or coefficient_velocity > REPEAT_TOLERANCE
			),
			fixture_id + "." + car_id + ".drift.coefficient_response_beyond_schedule"
		)
		c.measurements[
			fixture_id + "_" + car_id + "_coefficient_heading_delta_rad"
		] = coefficient_heading
		c.measurements[
			fixture_id + "_" + car_id + "_coefficient_velocity_delta_m_s"
		] = coefficient_velocity
		# Steering-schedule-only difference: grip tuning under the scripted drift
		# schedule versus grip tuning under the ordinary follower.
		var grip_runs: Array = grip_car.get("runs", [])
		if not grip_runs.is_empty():
			var steering_deltas := _final_state_deltas(
				grip_tuning_run, grip_runs[0]
			)
			c.measurements[
				fixture_id + "_" + car_id + "_steering_heading_delta_rad"
			] = float(steering_deltas["heading_delta_rad"])
			c.measurements[
				fixture_id + "_" + car_id + "_steering_velocity_delta_m_s"
			] = float(steering_deltas["velocity_delta_m_s"])
			# Total committed-state difference at the end of the drift window
			# between the authored-tuning drift schedule and the ordinary grip
			# schedule; it combines the steering schedule and the coefficients.
			var total_corner := _corner_exit_state_deltas(runs[0], grip_runs[0])
			c.measurements[
				fixture_id + "_" + car_id + "_total_corner_heading_delta_rad"
			] = float(total_corner["heading_delta_rad"])
			c.measurements[
				fixture_id + "_" + car_id + "_total_corner_velocity_delta_m_s"
			] = float(total_corner["velocity_delta_m_s"])
			# Steering-schedule-only difference at the corner exit: the scripted
			# schedule with grip-copied slots versus the ordinary follower, both
			# effectively on grip coefficients.
			var steering_corner := _corner_exit_state_deltas(
				grip_tuning_run, grip_runs[0]
			)
			c.measurements[
				fixture_id + "_" + car_id + "_steering_corner_heading_delta_rad"
			] = float(steering_corner["heading_delta_rad"])
			c.measurements[
				fixture_id + "_" + car_id + "_steering_corner_velocity_delta_m_s"
			] = float(steering_corner["velocity_delta_m_s"])
		aggregate["report"]["coefficient_heading_delta_rad"] = coefficient_heading
		aggregate["report"]["coefficient_velocity_delta_m_s"] = coefficient_velocity

		# The finish-line state reconverges after grip restore; the end of the
		# drift window is where the motor coefficients are still acting on the
		# committed trajectory. The recorded deltas are small because the yaw-rate
		# cap binds throughout the high-speed drift and the kernel preserves
		# body-frame velocity (no lateral velocity is generated); they are
		# evidence that the two tunings differ, not a claimed large effect.
		var corner_deltas := _corner_exit_state_deltas(runs[0], grip_tuning_run)
		var corner_heading := float(corner_deltas["heading_delta_rad"])
		var corner_velocity := float(corner_deltas["velocity_delta_m_s"])
		c.measurements[
			fixture_id + "_" + car_id + "_coefficient_corner_heading_delta_rad"
		] = corner_heading
		c.measurements[
			fixture_id + "_" + car_id + "_coefficient_corner_velocity_delta_m_s"
		] = corner_velocity
		aggregate["report"]["coefficient_corner_heading_delta_rad"] = corner_heading
		aggregate["report"]["coefficient_corner_velocity_delta_m_s"] = corner_velocity

		var drift_exit_tick := int(runs[0].get("corner_exit_tick", -1))
		var control_exit_tick := int(grip_tuning_run.get("corner_exit_tick", -1))
		c.measurements[
			fixture_id + "_" + car_id + "_coefficient_corner_exit_ticks"
		] = [drift_exit_tick, control_exit_tick]
		if drift_exit_tick > 0 and control_exit_tick > 0:
			var corner_ratio := float(drift_exit_tick) / float(control_exit_tick)
			c.measurements[
				fixture_id + "_" + car_id + "_coefficient_corner_elapsed_ratio"
			] = corner_ratio
			aggregate["report"]["coefficient_corner_elapsed_ratio"] = corner_ratio

		# Sub-tick comparison of the same scripted schedule with authored versus
		# grip-copied drift slots. Both runs are bit-deterministic (worst repeat
		# difference 0.0), so the noise floor is the lab's repeat tolerance;
		# interpolating inside the crossing tick resolves the response below one
		# tick.
		var target_station := float(fixture["corner_exit_station_m"])
		var drift_corner_time := _interpolated_crossing_time_s(
			runs[0], "corner_exit", target_station
		)
		var control_corner_time := _interpolated_crossing_time_s(
			grip_tuning_run, "corner_exit", target_station
		)
		if (
			is_finite(drift_corner_time)
			and is_finite(control_corner_time)
			and drift_corner_time > 0.0
			and control_corner_time > 0.0
		):
			var corner_time_ratio := drift_corner_time / control_corner_time
			var corner_time_noise := REPEAT_TOLERANCE / maxf(
				drift_corner_time, control_corner_time
			)
			c.measurements[
				fixture_id + "_" + car_id + "_coefficient_corner_time_ratio"
			] = corner_time_ratio
			c.measurements[
				fixture_id + "_" + car_id + "_coefficient_corner_time_ratio_deviation"
			] = absf(corner_time_ratio - 1.0)
			c.measurements[
				fixture_id + "_" + car_id + "_coefficient_corner_time_ratio_noise"
			] = corner_time_noise
			aggregate["report"]["coefficient_corner_time_ratio"] = corner_time_ratio
			aggregate["report"]["coefficient_corner_time_ratio_deviation"] = absf(
				corner_time_ratio - 1.0
			)

		# Additional committed checkpoints across the drift/recovery phase.
		for checkpoint in ["corner_exit", "window_exit", "recovery_onset"]:
			var checkpoint_deltas := _state_deltas(
				runs[0], grip_tuning_run, checkpoint
			)
			c.measurements[
				fixture_id + "_" + car_id + "_coefficient_" + checkpoint + "_heading_delta_rad"
			] = float(checkpoint_deltas["heading_delta_rad"])
			c.measurements[
				fixture_id + "_" + car_id + "_coefficient_" + checkpoint + "_velocity_delta_m_s"
			] = float(checkpoint_deltas["velocity_delta_m_s"])
			c.measurements[
				fixture_id + "_" + car_id + "_coefficient_" + checkpoint + "_ticks"
			] = [
				int(runs[0].get(checkpoint + "_tick", -1)),
				int(grip_tuning_run.get(checkpoint + "_tick", -1)),
			]
			aggregate["report"]["coefficient_" + checkpoint + "_heading_delta_rad"] = float(
				checkpoint_deltas["heading_delta_rad"]
			)
			aggregate["report"]["coefficient_" + checkpoint + "_velocity_delta_m_s"] = float(
				checkpoint_deltas["velocity_delta_m_s"]
			)

	var spread := _spread(per_car)
	c.measurements[fixture_id + "_drift_stock_spread"] = spread
	c.check(is_finite(float(spread)), fixture_id + ".drift.stock_spread_finite")

	var paired_completed := _runs_per_cell
	for car in _cars:
		var car_id := String(car["car_id"])
		var grip_car: Dictionary = grip_result.get("per_car", {}).get(car_id, {})
		var drift_car: Dictionary = per_car.get(car_id, {})
		paired_completed = mini(
			paired_completed,
			mini(
				int(grip_car.get("runs_clean", 0)),
				int(drift_car.get("runs_clean", 0))
			)
		)
	c.check(
		paired_completed >= _runs_per_cell,
		fixture_id + ".drift.ten_clean_paired_runs"
	)
	_drift_fixture_results[fixture_id] = {
		"fixture_id": fixture["fixture_id"],
		"controller": HandlingDriftSchedule.SCHEDULE_ID,
		"controller_version": HandlingDriftSchedule.SCHEDULE_VERSION,
		"plan": plan.duplicate(true),
		"runs_per_cell": _runs_per_cell,
		"paired_runs_completed": paired_completed,
		"per_car": per_car,
		"stock_spread": spread,
	}


func _aggregate_drift_runs(
	c, runs: Array, control: Dictionary, fixture_id: String, car_id: String
) -> Dictionary:
	var prefix := fixture_id + "." + car_id + ".drift."
	var clean_runs := 0
	var sustained_runs := 0
	var entry_runs := 0
	var exit_runs := 0
	var refusal_free_runs := 0
	var peak_blends: Array = []
	var sustained_counts: Array = []
	var entry_ticks: Array = []
	var exit_ticks: Array = []
	var elapsed_values: Array = []
	var worst_repeat_diff := 0.0
	var worst_refusals := 0
	var worst_slip_deg := 0.0
	var events_seen := {}
	for run_index in range(runs.size()):
		var run: Dictionary = runs[run_index]
		var drift: Dictionary = run.get("drift", {})
		if bool(run.get("clean", false)):
			clean_runs += 1
		if bool(drift.get("sustained_reached", false)):
			sustained_runs += 1
		if int(drift.get("entry_event", 0)) == DriftPhaseModelScript.Event.DRIFT_ENTRY_HANDBRAKE:
			entry_runs += 1
		if (
			int(drift.get("exit_event", 0)) != DriftPhaseModelScript.Event.NONE
			and bool(drift.get("grip_restored", false))
		):
			exit_runs += 1
		if int(drift.get("refusals", 0)) == 0:
			refusal_free_runs += 1
		worst_refusals = maxi(worst_refusals, int(drift.get("refusals", 0)))
		worst_slip_deg = maxf(
			worst_slip_deg, float(drift.get("peak_abs_slip_deg", 0.0))
		)
		peak_blends.append(float(drift.get("peak_blend", 0.0)))
		sustained_counts.append(int(drift.get("sustained_ticks", 0)))
		entry_ticks.append(int(drift.get("entry_tick", -1)))
		exit_ticks.append(int(drift.get("exit_tick", -1)))
		elapsed_values.append(float(run.get("elapsed_time_s", NAN)))
		for event_name in drift.get("events_seen_names", []):
			events_seen[event_name] = true
		if run_index > 0:
			worst_repeat_diff = maxf(
				worst_repeat_diff,
				absf(float(run.get("elapsed_time_s", NAN)) - float(elapsed_values[0]))
			)

	var control_drift: Dictionary = control.get("drift", {})
	var control_sustained := bool(control_drift.get("sustained_reached", false))
	var control_peak := float(control_drift.get("peak_blend", 0.0))
	var control_final_phase := int(control_drift.get("final_phase", DriftPhaseModelScript.Phase.GRIP))

	c.equal(runs.size(), _runs_per_cell, prefix + "runs_completed")
	c.check(clean_runs == runs.size(), prefix + "all_runs_clean")
	c.check(sustained_runs == runs.size(), prefix + "all_runs_reach_sustained")
	c.check(entry_runs == runs.size(), prefix + "all_runs_handbrake_entry")
	c.check(exit_runs == runs.size(), prefix + "all_runs_recover_and_restore_grip")
	c.check(refusal_free_runs == runs.size() and worst_refusals == 0, prefix + "no_drift_refusals")
	var peak_ok := true
	for value in peak_blends:
		if not (float(value) >= 0.99):
			peak_ok = false
			break
	c.check(peak_ok, prefix + "peak_blend_at_sustained")
	var min_sustained := -1
	for value in sustained_counts:
		var candidate := int(value)
		min_sustained = candidate if min_sustained < 0 else mini(min_sustained, candidate)
	c.check(min_sustained >= 30, prefix + "sustained_at_least_half_second_each_run")
	c.check(worst_repeat_diff <= REPEAT_TOLERANCE, prefix + "repeat_within_tolerance")

	c.check(bool(control.get("clean", false)), prefix + "control_clean")
	c.check(not control_sustained, prefix + "control_shows_no_sustained_drift")
	c.check(control_peak == 0.0, prefix + "control_peak_blend_zero")
	c.check(
		control_final_phase == DriftPhaseModelScript.Phase.GRIP,
		prefix + "control_stays_in_grip"
	)

	var report := {
		"display_name": "",
		"runs_completed": runs.size(),
		"runs_clean": clean_runs,
		"sustained_runs": sustained_runs,
		"median_elapsed_time_s": _median(elapsed_values),
		"elapsed_time_values_s": elapsed_values.duplicate(),
		"worst_repeat_time_diff_s": worst_repeat_diff,
		"median_peak_blend": _median(peak_blends),
		"min_sustained_ticks": min_sustained,
		"median_sustained_ticks": _median(sustained_counts),
		"entry_runs": entry_runs,
		"median_entry_tick": _median(entry_ticks),
		"exit_runs": exit_runs,
		"median_exit_tick": _median(exit_ticks),
		"events_seen": events_seen.keys(),
		"drift_refusals_worst": worst_refusals,
		"max_peak_abs_slip_deg": worst_slip_deg,
		"control_clean": bool(control.get("clean", false)),
		"control_sustained_reached": control_sustained,
		"control_peak_blend": control_peak,
		"control_final_phase": _drift_phase_name(control_final_phase),
	}
	var measurements := {
		prefix + "median_elapsed_time_s": report["median_elapsed_time_s"],
		prefix + "median_peak_blend": report["median_peak_blend"],
		prefix + "min_sustained_ticks": report["min_sustained_ticks"],
		prefix + "median_sustained_ticks": report["median_sustained_ticks"],
		prefix + "median_entry_tick": report["median_entry_tick"],
		prefix + "median_exit_tick": report["median_exit_tick"],
		prefix + "control_peak_blend": control_peak,
		prefix + "control_sustained_ticks": int(control_drift.get("sustained_ticks", 0)),
		prefix + "max_peak_abs_slip_deg": worst_slip_deg,
	}
	return {"report": report, "measurements": measurements}


# --- One real DriveLab run -------------------------------------------------


func _run_one(
	fixture_id: String, car: Dictionary, path, entry_speed_m_s: float,
	run_index: int, mode: int = RunMode.GRIP
) -> Dictionary:
	var out := {
		"run_index": run_index,
		"mode": _run_mode_name(mode),
		"completed": false,
		"clean": false,
		"stop_reason": "",
		"ticks": 0,
		"elapsed_ticks": 0,
		"elapsed_time_s": NAN,
		"crossing_station_m": NAN,
		"grounded_ticks": 0,
		"contact_ticks": 0,
		"wall_contact_ticks": 0,
		"max_abs_lateral_error_m": 0.0,
		"max_nearest_distance_m": 0.0,
		"min_station_delta_m": 0.0,
		"min_speed_m_s": NAN,
		"max_speed_m_s": 0.0,
		"final_station_m": NAN,
		"final_speed_m_s": NAN,
		"final_heading_rad": NAN,
		"final_velocity_x_m_s": NAN,
		"final_velocity_y_m_s": NAN,
		"corner_exit_tick": -1,
		"corner_exit_station_m": NAN,
		"corner_exit_prev_station_m": NAN,
		"corner_exit_heading_rad": NAN,
		"corner_exit_velocity_x_m_s": NAN,
		"corner_exit_velocity_y_m_s": NAN,
		"corner_exit_speed_m_s": NAN,
		"window_exit_tick": -1,
		"window_exit_station_m": NAN,
		"window_exit_prev_station_m": NAN,
		"window_exit_heading_rad": NAN,
		"window_exit_velocity_x_m_s": NAN,
		"window_exit_velocity_y_m_s": NAN,
		"window_exit_speed_m_s": NAN,
		"recovery_onset_tick": -1,
		"recovery_onset_station_m": NAN,
		"recovery_onset_prev_station_m": NAN,
		"recovery_onset_heading_rad": NAN,
		"recovery_onset_velocity_x_m_s": NAN,
		"recovery_onset_velocity_y_m_s": NAN,
		"recovery_onset_speed_m_s": NAN,
		"entry_speed_m_s": entry_speed_m_s,
		"start_ground": {},
		"final_ground": {},
		"gear_indices_seen": [],
	}
	var fixture: Dictionary = FIXTURES[fixture_id]
	var label := (
		fixture_id + "_" + String(car["car_id"]) + "_"
		+ _run_mode_name(mode) + "_run" + str(run_index)
	)
	var lab = _make_lab(car, label, _mode_tuning(car, mode))
	if lab == null:
		out["stop_reason"] = "lab_construction_failed"
		return out
	await _settle()
	lab.set_auto_tick(false)
	if not _place_at_fixture_start(lab, fixture_id, entry_speed_m_s, label):
		out["stop_reason"] = "placement_failed"
		await _teardown_lab(lab)
		return out
	out["start_ground"] = _probe_ground(lab)
	var schedule = null
	var drift_exit_station := NAN
	if mode == RunMode.DRIFT or mode == RunMode.DRIFT_GRIP_TUNING:
		var plan: Dictionary = DriftScheduleScript.make_plan(
			path,
			float(fixture["corner_entry_station_m"]),
			float(fixture["corner_exit_station_m"])
		)
		schedule = DriftScheduleScript.new(plan)
		drift_exit_station = float(plan.get("exit_station_m", NAN))

	var station := 0.0
	var finish_station := float(path.last_s_m())
	var ticks := 0
	var crossed := false
	var crossing_tick := -1
	var crossing_station := NAN
	var max_abs_lateral := 0.0
	var max_nearest := 0.0
	var min_station_delta := INF
	var min_speed := INF
	var max_speed := 0.0
	var grounded_ticks := 0
	var contact_ticks := 0
	var wall_ticks := 0
	var gear_indices: Array = []
	var stop_reason := "budget_exhausted"

	for _tick in range(int(fixture["max_ticks"])):
		if lab.failed or lab.halted:
			stop_reason = "laboratory_failed"
			break
		var state = lab.state
		if state == null or not state.is_finite():
			stop_reason = "nonfinite_committed_state"
			break
		var before := _ordered_station(path, state.position_m, station)
		var before_station := float(before["station_m"])
		var before_lateral := float(before["lateral_error_m"])
		var before_distance := float(before["distance_m"])
		if not (
			is_finite(before_station)
			and is_finite(before_lateral)
			and is_finite(before_distance)
			and before_distance <= float(fixture["road_half_width_m"]) + PATH_PROBE_TOLERANCE_M
		):
			stop_reason = "off_path_before_tick"
			break
		station = before_station

		var decision: DriverScript.Decision = DriverScript.decide(
			state, path, station, _driver_tuning
		)
		if not decision.accepted or decision.command == null:
			stop_reason = "driver_refused"
			break
		var command = decision.command
		if (mode == RunMode.DRIFT or mode == RunMode.DRIFT_GRIP_TUNING) and schedule != null:
			var scheduled = schedule.command_from_decision(decision, station)
			if scheduled == null:
				stop_reason = "drift_schedule_refused"
				break
			command = scheduled

		var result = lab.step_once(command)
		if result == null:
			stop_reason = "null_physical_result"
			break
		if int(result.status) != int(AdapterScript.Status.COMMITTED):
			stop_reason = "physical_refusal"
			break
		ticks += 1
		var post = lab.state
		if post == null or not post.is_finite():
			stop_reason = "nonfinite_committed_output"
			break
		var after := _ordered_station(path, post.position_m, station)
		var after_station := float(after["station_m"])
		var after_lateral := float(after["lateral_error_m"])
		var after_distance := float(after["distance_m"])
		if not (
			is_finite(after_station)
			and is_finite(after_lateral)
			and is_finite(after_distance)
		):
			stop_reason = "nonfinite_station_projection"
			break
		min_station_delta = minf(min_station_delta, after_station - station)
		max_abs_lateral = maxf(max_abs_lateral, absf(after_lateral))
		max_nearest = maxf(max_nearest, after_distance)
		min_speed = minf(min_speed, post.speed_m_s())
		max_speed = maxf(max_speed, post.speed_m_s())
		if post.grounded:
			grounded_ticks += 1
		if result.contact:
			contact_ticks += 1
		if result.wall_contact:
			wall_ticks += 1
		var gear := int(post.gear_index)
		if not gear_indices.has(gear):
			gear_indices.append(gear)
		if (
			int(out["corner_exit_tick"]) < 0
			and after_station >= float(fixture["corner_exit_station_m"])
		):
			_record_checkpoint(out, "corner_exit", ticks, station, after_station, post)
		if (
			is_finite(drift_exit_station)
			and int(out["window_exit_tick"]) < 0
			and after_station >= drift_exit_station
		):
			_record_checkpoint(out, "window_exit", ticks, station, after_station, post)
		if (
			int(out["recovery_onset_tick"]) < 0
			and int(lab.drift_phase) == DriftPhaseModelScript.Phase.RECOVERY
		):
			_record_checkpoint(out, "recovery_onset", ticks, station, after_station, post)
		station = after_station
		if not crossed and after_station >= finish_station:
			crossed = true
			crossing_tick = ticks
			crossing_station = after_station
			stop_reason = "finish_reached"
			break
		await get_tree().physics_frame

	gear_indices.sort()
	# Flush the last committed body transform so the final ground probe sees
	# the same pose the physics server will publish.
	await get_tree().physics_frame
	out["final_ground"] = _probe_ground(lab, 0.5)
	out["drift"] = _summarize_drift_log(lab)
	var start_ground_bay := String(out["start_ground"].get("bay_id", ""))
	var final_ground_bay := String(out["final_ground"].get("bay_id", ""))
	var clean := (
		crossed
		and stop_reason == "finish_reached"
		and contact_ticks == 0
		and wall_ticks == 0
		and grounded_ticks == ticks
		and max_abs_lateral <= float(fixture["road_half_width_m"])
		and max_nearest <= float(fixture["road_half_width_m"]) + PATH_PROBE_TOLERANCE_M
		and min_station_delta >= -STATION_MONOTONIC_TOLERANCE_M
		and start_ground_bay == fixture_id
		and final_ground_bay == fixture_id
	)
	out["completed"] = crossed
	out["clean"] = clean
	out["stop_reason"] = stop_reason
	out["ticks"] = ticks
	out["elapsed_ticks"] = crossing_tick if crossing_tick > 0 else 0
	out["elapsed_time_s"] = (float(crossing_tick) / 60.0) if crossing_tick > 0 else NAN
	out["crossing_station_m"] = crossing_station
	out["grounded_ticks"] = grounded_ticks
	out["contact_ticks"] = contact_ticks
	out["wall_contact_ticks"] = wall_ticks
	out["max_abs_lateral_error_m"] = max_abs_lateral
	out["max_nearest_distance_m"] = max_nearest
	out["min_station_delta_m"] = 0.0 if min_station_delta == INF else min_station_delta
	out["min_speed_m_s"] = 0.0 if min_speed == INF else min_speed
	out["max_speed_m_s"] = max_speed
	out["final_station_m"] = station
	out["final_speed_m_s"] = lab.state.speed_m_s() if lab.state != null else NAN
	out["final_heading_rad"] = lab.state.heading_rad if lab.state != null else NAN
	if lab.state != null:
		out["final_velocity_x_m_s"] = lab.state.velocity_m_s.x
		out["final_velocity_y_m_s"] = lab.state.velocity_m_s.y
	out["gear_indices_seen"] = gear_indices.duplicate()
	out["lab_failed"] = bool(lab.failed)
	out["lab_halted"] = bool(lab.halted)
	out["failure_reason"] = String(lab.failure_reason)
	out["halt_reason"] = String(lab.halt_reason)
	await _teardown_lab(lab)
	return out


# --- Placement and construction --------------------------------------------


func _make_lab(car: Dictionary, label: String, tuning_override = null):
	var packed: PackedScene = load(DRIVE_LAB_SCENE_PATH)
	if packed == null:
		return null
	var lab = packed.instantiate()
	if lab == null:
		return null
	var tuning = car["tuning"] if tuning_override == null else tuning_override
	var configured: bool = lab.configure(
		tuning, lab.make_laboratory_config(), []
	)
	if not configured:
		lab.free()
		return null
	_holder.add_child(lab)
	return lab


func _place_at_fixture_start(lab, fixture_id: String, entry_speed_m_s: float, label: String) -> bool:
	var handling := lab.get_node_or_null("HandlingLab") as Node3D
	if handling == null:
		return false
	var bay_node := handling.get_node_or_null("Bay_" + fixture_id) as Node3D
	if bay_node == null:
		return false
	var marker := bay_node.get_node_or_null("Spawn_" + fixture_id) as Marker3D
	if marker == null:
		return false
	var spawn_world: Vector3 = marker.global_position
	var expected_origin: Vector3 = FIXTURES[fixture_id]["source_expected_origin"]
	if spawn_world.distance_to(expected_origin) > 1e-6:
		return false
	var builder_yaw := deg_to_rad(float(marker.get_meta("heading_deg")))
	var heading := DriveLabScript.builder_heading_to_state(builder_yaw)
	var support_y: float = lab.hull_shape.size.y * 0.5 + HULL_REST_CLEARANCE_M
	lab.state.position_m = AdapterScript.world_vector_to_road(spawn_world)
	lab.state.heading_rad = heading
	lab.state.velocity_m_s = lab.state.forward_vector() * entry_speed_m_s
	lab.state.grounded = true
	lab.state.reverse_engaged = false
	lab.state.reverse_hold_s = 0.0
	lab.start_position_m = lab.state.position_m
	lab.body.global_transform = Transform3D(
		AdapterScript.basis_from_heading(heading),
		Vector3(spawn_world.x, support_y, spawn_world.z)
	)
	var mapped: Vector2 = AdapterScript.world_vector_to_road(lab.body.global_transform.origin)
	return mapped.distance_to(lab.state.position_m) <= 1e-9


## Nearest projection of a road-plane position onto the ordered path, searched
## only within STATION_WINDOW_M of `current_station`. The hairpin approach and
## exit legs run 60 m apart, so this window keeps the ordered progress
## unambiguous without a global nearest-point query.
func _ordered_station(path, position_m: Vector2, current_station: float) -> Dictionary:
	var samples: Array = path.samples
	var best_distance := INF
	var best_station := current_station
	var best_lateral := 0.0
	var lower := current_station - STATION_WINDOW_M
	var upper := current_station + STATION_WINDOW_M
	for index in range(samples.size() - 1):
		var low = samples[index]
		var high = samples[index + 1]
		if float(high.s_m) < lower:
			continue
		if float(low.s_m) > upper:
			break
		var segment: Vector2 = high.position_m - low.position_m
		var length_sq := segment.length_squared()
		var blend := 0.0
		if length_sq > 1e-12:
			blend = clampf((position_m - low.position_m).dot(segment) / length_sq, 0.0, 1.0)
		var projected: Vector2 = low.position_m + segment * blend
		var offset: Vector2 = position_m - projected
		var distance: float = offset.length()
		if distance < best_distance:
			best_distance = distance
			best_station = lerpf(float(low.s_m), float(high.s_m), blend)
			var tangent := segment.normalized() if length_sq > 1e-12 else Vector2(0.0, 1.0)
			var right := Vector2(tangent.y, -tangent.x)
			best_lateral = offset.dot(right)
	if samples.size() >= 2:
		var last = samples[samples.size() - 1]
		if absf(float(last.s_m) - current_station) <= STATION_WINDOW_M:
			var tail := position_m.distance_to(last.position_m)
			if tail < best_distance:
				best_distance = tail
				best_station = float(last.s_m)
				var previous = samples[samples.size() - 2]
				var tangent: Vector2 = last.position_m - previous.position_m
				tangent = tangent.normalized() if tangent.length_squared() > 1e-12 else Vector2(0.0, 1.0)
				var right := Vector2(tangent.y, -tangent.x)
				best_lateral = (position_m - last.position_m).dot(right)
	return {
		"station_m": best_station,
		"distance_m": best_distance,
		"lateral_error_m": best_lateral,
	}


# --- Derived reports -------------------------------------------------------


func _case_stock_spread(c) -> void:
	c.check(_fixture_results.size() == FIXTURE_ORDER.size(), "spread.all_fixtures_present")
	var combined_elapsed: Dictionary = {}
	for car in _cars:
		combined_elapsed[String(car["car_id"])] = []
	for fixture_id in FIXTURE_ORDER:
		var fixture_result: Dictionary = _fixture_results.get(fixture_id, {})
		var per_car: Dictionary = fixture_result.get("per_car", {})
		var medians: Array = []
		for car in _cars:
			var car_id := String(car["car_id"])
			var car_result: Dictionary = per_car.get(car_id, {})
			var median := float(car_result.get("median_elapsed_time_s", NAN))
			c.check(is_finite(median), "spread." + fixture_id + "." + car_id + ".median_finite")
			medians.append(median)
			combined_elapsed[car_id].append(median)
		if medians.size() == 3 and is_finite(float(medians[0])) and is_finite(float(medians[1])) and is_finite(float(medians[2])):
			var fastest := minf(minf(float(medians[0]), float(medians[1])), float(medians[2]))
			var slowest := maxf(maxf(float(medians[0]), float(medians[1])), float(medians[2]))
			c.close(float(fixture_result.get("stock_spread", NAN)), (slowest - fastest) / fastest, 1e-9, "spread." + fixture_id + ".matches_definition")
			c.measurements["spread_" + fixture_id] = {
				"fastest_median_s": fastest,
				"slowest_median_s": slowest,
				"spread": (slowest - fastest) / fastest,
				"within_documented_5_percent": ((slowest - fastest) / fastest) <= 0.05,
			}
	var combined_medians: Array = []
	for car in _cars:
		var values: Array = combined_elapsed[String(car["car_id"])]
		var sum := 0.0
		for value in values:
			sum += float(value)
		var mean := sum / maxf(float(values.size()), 1.0)
		combined_medians.append(mean)
		c.measurements["combined_mean_elapsed_" + String(car["car_id"])] = mean
	var combined_finite := combined_medians.size() == 3
	if combined_finite:
		for value in combined_medians:
			if not is_finite(float(value)):
				combined_finite = false
	if combined_finite:
		var fastest := minf(minf(float(combined_medians[0]), float(combined_medians[1])), float(combined_medians[2]))
		var slowest := maxf(maxf(float(combined_medians[0]), float(combined_medians[1])), float(combined_medians[2]))
		var spread := (slowest - fastest) / fastest
		c.measurements["combined_stock_spread"] = {
			"fastest_mean_s": fastest,
			"slowest_mean_s": slowest,
			"spread": spread,
			"within_documented_5_percent": spread <= 0.05,
			"weighting": "equal_weight_mean_of_sweeper_and_hairpin_medians",
		}
		_fixture_results["combined_stock_spread"] = spread
	else:
		c.check(false, "spread.combined_medians_finite")


func _case_mapping_refusal(c) -> void:
	# Negative control: a corrupted authored recipe must be refused by the
	# committed mapper, not silently defaulted.
	var corrupted := {
		"schema_version": "1.0.0",
		"car_id": "car.balanced_starter",
		"display_name": "Comet",
		"revision": "0.1.0",
		"status": "provisional",
		"units": {"length": "m", "mass": "kg", "time": "s", "angle": "deg"},
		"handling": {},
	}
	var result = HandlingMapperScript.map_handling(corrupted)
	c.check(not bool(result.ok), "refusal.corrupted_recipe_refused")
	c.check(result.handling == null, "refusal.corrupted_recipe_returns_no_handling")
	c.check(not result.diagnostics.is_empty(), "refusal.corrupted_recipe_diagnostic_present")
	c.measurements["refusal_diagnostics"] = result.diagnostics.duplicate(true)


# --- Helpers ---------------------------------------------------------------


func _run_mode_name(mode: int) -> String:
	match mode:
		RunMode.GRIP:
			return "grip"
		RunMode.DRIFT:
			return "drift"
		RunMode.DRIFT_CONTROL:
			return "drift_control"
		RunMode.DRIFT_GRIP_TUNING:
			return "drift_grip_tuning"
	return "unknown"


## Tuning used for one run mode. The authored drift tuning runs unchanged; the
## grip-copied control rebuilds an equivalent MotorTuning with its drift slots
## set to the grip values, reproducing the pre-mapping `MotorTuning.make()`
## default. Same scripted schedule plus a different tuning isolates the motor
## response from the steering schedule.
func _mode_tuning(car: Dictionary, mode: int):
	if mode != RunMode.DRIFT_GRIP_TUNING:
		return null
	var base: MotorScript.MotorTuning = car["tuning"]
	return MotorScript.MotorTuning.make(
		base.acceleration_curve,
		base.braking_acceleration_m_s2,
		base.drag_aerodynamic,
		base.drag_rolling,
		base.yaw_gain_grip,
		base.max_yaw_rate_rad_s,
		base.lateral_damping_grip_per_s,
		base.reverse_trigger_speed_m_s,
		base.reverse_hold_time_s,
		base.reverse_acceleration_m_s2,
		base.reverse_top_speed_m_s,
	)


func _drift_phase_name(phase: int) -> String:
	match phase:
		DriftPhaseModelScript.Phase.GRIP:
			return "GRIP"
		DriftPhaseModelScript.Phase.ENTRY:
			return "ENTRY"
		DriftPhaseModelScript.Phase.SUSTAINED:
			return "SUSTAINED"
		DriftPhaseModelScript.Phase.RECOVERY:
			return "RECOVERY"
		DriftPhaseModelScript.Phase.AIRBORNE:
			return "AIRBORNE"
	return "UNKNOWN"


func _drift_event_name(event: int) -> String:
	match event:
		DriftPhaseModelScript.Event.NONE:
			return "NONE"
		DriftPhaseModelScript.Event.DRIFT_ENTRY_HANDBRAKE:
			return "DRIFT_ENTRY_HANDBRAKE"
		DriftPhaseModelScript.Event.DRIFT_ENTRY_ASSIST_BRAKE:
			return "DRIFT_ENTRY_ASSIST_BRAKE"
		DriftPhaseModelScript.Event.DRIFT_SUSTAINED:
			return "DRIFT_SUSTAINED"
		DriftPhaseModelScript.Event.STEERING_UNWIND_RECOVERY:
			return "STEERING_UNWIND_RECOVERY"
		DriftPhaseModelScript.Event.LOW_SPEED_RECOVERY:
			return "LOW_SPEED_RECOVERY"
		DriftPhaseModelScript.Event.MAJOR_IMPACT_RECOVERY:
			return "MAJOR_IMPACT_RECOVERY"
		DriftPhaseModelScript.Event.AIRBORNE:
			return "AIRBORNE"
		DriftPhaseModelScript.Event.LANDED_RECOVERY:
			return "LANDED_RECOVERY"
		DriftPhaseModelScript.Event.GRIP_RESTORED:
			return "GRIP_RESTORED"
	return "UNKNOWN"


## Aggregate one run's bounded per-tick drift telemetry into the run report.
## Only counts, extrema and first-transition ticks are retained; the full log
## never enters the summary.
func _summarize_drift_log(lab) -> Dictionary:
	var result := {
		"log_entries": 0,
		"log_dropped": int(lab.drift_log_dropped),
		"refusals": int(lab.drift_refusals),
		"sustained_reached": false,
		"sustained_ticks": 0,
		"peak_blend": 0.0,
		"peak_abs_slip_deg": 0.0,
		"entry_event": DriftPhaseModelScript.Event.NONE,
		"entry_event_name": "NONE",
		"entry_tick": -1,
		"exit_event": DriftPhaseModelScript.Event.NONE,
		"exit_event_name": "NONE",
		"exit_tick": -1,
		"grip_restored": false,
		"final_phase": int(lab.drift_phase),
		"final_phase_name": _drift_phase_name(int(lab.drift_phase)),
		"events_seen_names": [],
	}
	var seen := {}
	for entry in lab.drift_log:
		var phase := int(entry.get("phase", DriftPhaseModelScript.Phase.GRIP))
		var event := int(entry.get("event", DriftPhaseModelScript.Event.NONE))
		var tick := int(entry.get("tick", 0))
		var blend := float(entry.get("blend", 0.0))
		var slip_abs := absf(float(entry.get("slip_deg", 0.0)))
		if phase == DriftPhaseModelScript.Phase.SUSTAINED:
			result["sustained_reached"] = true
			result["sustained_ticks"] = int(result["sustained_ticks"]) + 1
		result["peak_blend"] = maxf(float(result["peak_blend"]), blend)
		result["peak_abs_slip_deg"] = maxf(
			float(result["peak_abs_slip_deg"]), slip_abs
		)
		if (
			int(result["entry_tick"]) < 0
			and (
				event == DriftPhaseModelScript.Event.DRIFT_ENTRY_HANDBRAKE
				or event == DriftPhaseModelScript.Event.DRIFT_ENTRY_ASSIST_BRAKE
			)
		):
			result["entry_event"] = event
			result["entry_event_name"] = _drift_event_name(event)
			result["entry_tick"] = tick
		if (
			bool(result["sustained_reached"])
			and int(result["exit_tick"]) < 0
			and (
				event == DriftPhaseModelScript.Event.STEERING_UNWIND_RECOVERY
				or event == DriftPhaseModelScript.Event.LOW_SPEED_RECOVERY
				or event == DriftPhaseModelScript.Event.MAJOR_IMPACT_RECOVERY
			)
		):
			result["exit_event"] = event
			result["exit_event_name"] = _drift_event_name(event)
			result["exit_tick"] = tick
		if event == DriftPhaseModelScript.Event.GRIP_RESTORED:
			result["grip_restored"] = true
		if (
			event != DriftPhaseModelScript.Event.NONE
			and not seen.has(event)
		):
			seen[event] = true
			result["events_seen_names"].append(_drift_event_name(event))
	result["log_entries"] = int(lab.drift_log.size())
	return result


## Wrapped absolute heading difference and velocity-vector length between two
## run reports' committed states at a named checkpoint (`final` or
## `corner_exit`). Nonfinite members yield NaN so callers can fail closed
## rather than compare a missing state.
func _state_deltas(a: Dictionary, b: Dictionary, prefix: String) -> Dictionary:
	var heading_a := float(a.get(prefix + "_heading_rad", NAN))
	var heading_b := float(b.get(prefix + "_heading_rad", NAN))
	var heading_delta := NAN
	if is_finite(heading_a) and is_finite(heading_b):
		heading_delta = absf(fposmod(heading_a - heading_b + PI, TAU) - PI)
	var ax := float(a.get(prefix + "_velocity_x_m_s", NAN))
	var ay := float(a.get(prefix + "_velocity_y_m_s", NAN))
	var bx := float(b.get(prefix + "_velocity_x_m_s", NAN))
	var by := float(b.get(prefix + "_velocity_y_m_s", NAN))
	var velocity_delta := NAN
	if is_finite(ax) and is_finite(ay) and is_finite(bx) and is_finite(by):
		velocity_delta = Vector2(ax - bx, ay - by).length()
	return {
		"heading_delta_rad": heading_delta,
		"velocity_delta_m_s": velocity_delta,
	}


## Store one committed-state checkpoint under `prefix` in a run report.
func _record_checkpoint(
	run: Dictionary,
	prefix: String,
	tick: int,
	previous_station_m: float,
	after_station_m: float,
	state
) -> void:
	run[prefix + "_tick"] = tick
	run[prefix + "_prev_station_m"] = previous_station_m
	run[prefix + "_station_m"] = after_station_m
	run[prefix + "_heading_rad"] = state.heading_rad
	run[prefix + "_velocity_x_m_s"] = state.velocity_m_s.x
	run[prefix + "_velocity_y_m_s"] = state.velocity_m_s.y
	run[prefix + "_speed_m_s"] = state.speed_m_s()


## Sub-tick crossing time for one checkpoint, linearly interpolating between
## the pre-step and post-step ordered stations inside the crossing 60 Hz tick.
## The commits themselves stay discrete; this only estimates where inside the
## tick the authored station was reached, so two deterministic runs can be
## compared below the tick granularity.
func _interpolated_crossing_time_s(
	run: Dictionary, prefix: String, target_station_m: float
) -> float:
	var tick := int(run.get(prefix + "_tick", -1))
	var previous := float(run.get(prefix + "_prev_station_m", NAN))
	var after := float(run.get(prefix + "_station_m", NAN))
	if tick <= 0 or not is_finite(previous) or not is_finite(after) or after <= previous:
		return NAN
	var blend := clampf((target_station_m - previous) / (after - previous), 0.0, 1.0)
	return (float(tick - 1) + blend) / 60.0


func _final_state_deltas(a: Dictionary, b: Dictionary) -> Dictionary:
	return _state_deltas(a, b, "final")


func _corner_exit_state_deltas(a: Dictionary, b: Dictionary) -> Dictionary:
	return _state_deltas(a, b, "corner_exit")


func _median(values: Array) -> float:
	if values.is_empty():
		return NAN
	var sorted := []
	for value in values:
		sorted.append(float(value))
	sorted.sort()
	var count := sorted.size()
	if count % 2 == 1:
		return float(sorted[count / 2])
	return (float(sorted[count / 2 - 1]) + float(sorted[count / 2])) * 0.5


func _spread(per_car: Dictionary) -> float:
	var medians: Array = []
	for car in _cars:
		var car_result: Dictionary = per_car.get(String(car["car_id"]), {})
		medians.append(float(car_result.get("median_elapsed_time_s", NAN)))
	if medians.size() != 3:
		return NAN
	for value in medians:
		if not is_finite(float(value)):
			return NAN
	var fastest := minf(minf(float(medians[0]), float(medians[1])), float(medians[2]))
	var slowest := maxf(maxf(float(medians[0]), float(medians[1])), float(medians[2]))
	if fastest <= 0.0:
		return NAN
	return (slowest - fastest) / fastest


## Downward world ray from just above the installed hull, excluding the car
## RID, reporting the authored terrain collider under the car. Used to prove
## the run starts and ends on the fixture's real collider rather than a
## synthetic floor.
func _probe_ground(lab, back_m: float = 0.0) -> Dictionary:
	var body = lab.body
	if body == null:
		return {}
	var world = body.get_world_3d()
	if world == null:
		return {}
	var origin: Vector3 = body.global_transform.origin
	if back_m > 0.0:
		# Probe slightly behind the hull so a car that overshot the final
		# centerline sample still reports the road it just drove off.
		origin -= -body.global_transform.basis.z * back_m
	var query := PhysicsRayQueryParameters3D.new()
	query.from = origin + Vector3.UP * 2.0
	query.to = origin + Vector3.DOWN * 8.0
	query.exclude = [body.get_rid()]
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	var collider: Object = hit.get("collider", null)
	if collider == null:
		return {}
	return {
		"bay_id": String(collider.get_meta("bay_id", "")),
		"section_id": String(collider.get_meta("section_id", "")),
		"collision_role": String(collider.get_meta("collision_role", "")),
		"point_y": float((hit.get("position", Vector3.ZERO) as Vector3).y),
	}


func _settle() -> void:
	for _index in range(SETTLE_FRAMES):
		await get_tree().physics_frame


func _teardown_lab(lab) -> void:
	if lab != null and is_instance_valid(lab):
		lab.queue_free()
	for _index in range(CLEANUP_FRAMES):
		await get_tree().physics_frame
