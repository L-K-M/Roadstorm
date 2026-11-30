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
##
## Surge measurement (M1.7 bounded slice): the same scripted drift schedule runs
## with `lab.surge_tuning.delta_m_s` set to 0.0 (off), the laboratory default
## 1.0 (on) and the remaining authored candidates 0.5/1.5. Each run records the
## clean drift-exit tick from the DriveLab drift/surge telemetry, the committed
## speed at 0.5/1/2 s after that exit, and the elapsed time over the next 100 m
## of travel since the exit station. Both compact authored fixtures end before
## 100 m past the drift exit, so a surge-measurement run appends a temporary
## lab-owned straight asphalt runoff along the authored exit tangent and
## re-bases the laboratory straight axis on that tangent at the exit. The
## authored fixture segment still produces the drift and the trigger; the
## runoff only carries the post-exit measurement. No car coefficient is tuned
## and no M1.7 acceptance is claimed.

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
const SlipScheduleScript := preload(
	"res://tools/handling_comparison/slip_schedule.gd"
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
		"corner_radius_m": SweeperSourceScript.EXPECTED_ARC_RADIUS_M,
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
		"corner_radius_m": HairpinSourceScript.EXPECTED_ARC_RADIUS_M,
		"source_expected_origin": Vector3(240.0, 0.0, 60.0),
	},
}

## One real run uses the ordinary calibration follower (grip and the
## drift-disabled control), the scripted drift schedule with the authored
## tuning, or the same schedule with a grip-copied-tuning control.
enum RunMode { GRIP, DRIFT, DRIFT_CONTROL, DRIFT_GRIP_TUNING, SLIP, SLIP_CONTROL }
const FIXTURE_ORDER: Array = ["sweeper", "hairpin"]

const DEFAULT_RUNS_PER_CELL := 10
## BENCHMARKS surge record: exit speed at 0.5/1/2 s and elapsed time over the
## next 100 m after the drift exit (docs/BENCHMARKS.md:34). The sample offsets
## are exact 60 Hz ticks from the committed exit tick.
const SURGE_MEASUREMENT_DISTANCE_M := 100.0
const SURGE_SAMPLE_OFFSETS_S: Array = [0.5, 1.0, 2.0]
## Laboratory-default surge delta (the design's initial candidate) and the two
## other authored candidates compared by this slice.
const SURGE_ON_DELTA_M_S := 1.0
const SURGE_OFF_DELTA_M_S := 0.0
const SURGE_CANDIDATE_DELTAS_M_S: Array = [0.5, 1.5]
## A positive surge-on time gain must exceed this to count as measurable. It
## is far above the deterministic same-host noise floor and well below one
## 60 Hz tick, so it rejects only zero/numerically-equal results.
const SURGE_MIN_TIME_GAIN_S := 1e-4
## Temporary lab-owned runoff appended past the authored finish for the
## post-exit measurement. It overlaps the authored road so there is no seam.
const SURGE_RUNOFF_LENGTH_M := 160.0
const SURGE_RUNOFF_OVERLAP_M := 2.0
## Extra committed ticks allowed past each fixture's authored tick budget for
## the surge continuation (100 m plus the 2 s sample horizon).
const SURGE_CONTINUATION_TICK_BUDGET := 900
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
## M1.3 slip-band measurement constants. The band is the authored useful slip
## range from docs/GAME_DESIGN.md:24 and docs/BENCHMARKS.md; the minimum
## sustained length is a half second, matching the drift leg's sustain gate.
const SLIP_BAND_MIN_DEG := 12.0
const SLIP_BAND_MAX_DEG := 40.0
const SLIP_MIN_SUSTAINED_TICKS := 30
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
var _surge_fixture_results: Dictionary = {}
var _slip_fixture_results: Dictionary = {}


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

	for fixture_id in FIXTURE_ORDER:
		var slip_case := ChecksScript.Case.new()
		slip_case.name = fixture_id + "_slip_comparison"
		await _case_fixture_slip_comparison(slip_case, fixture_id)
		_record_case(slip_case)

	for fixture_id in FIXTURE_ORDER:
		var surge_case := ChecksScript.Case.new()
		surge_case.name = fixture_id + "_surge_comparison"
		await _case_fixture_surge_comparison(surge_case, fixture_id)
		_record_case(surge_case)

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
		"status": "first_grip_drift_slip_and_surge_measurement_not_m1_7_acceptance",
		"scope": (
			"three stock starters through the authored sweeper and hairpin "
			+ "fixtures on the real DriveLab motor/gearbox/MotorBodyAdapter path, "
			+ "with grip, scripted-drift, slip-holding and paired surge on/off "
			+ "schedules"
		),
		"controller": {
			"grip": "calibration_driver",
			"grip_version": DriverScript.DRIVER_VERSION,
			"drift": HandlingDriftSchedule.SCHEDULE_ID,
			"drift_version": HandlingDriftSchedule.SCHEDULE_VERSION,
			"drift_disabled_control": "calibration_driver",
			"slip": HandlingSlipSchedule.SCHEDULE_ID,
			"slip_version": HandlingSlipSchedule.SCHEDULE_VERSION,
			"slip_disabled_control": "calibration_driver",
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
		"surge_fixtures": _surge_fixture_results.duplicate(true),
		"slip_fixtures": _slip_fixture_results.duplicate(true),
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
			# The authored drift yaw gain is lower than grip, so the drift
			# tuning cannot reach the yaw target faster. The exact deviation is
			# recorded as a measurement; the motor-response proof is the yaw
			# reduction and the retained lateral speed above.
			c.check(time_ratio >= 1.0, label + ".drift_yaw_not_faster_than_grip")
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
		var drift_speed := (
			float(car["coefficients"]["lateral_damping_drift_per_s"])
			* float(fixture["corner_radius_m"])
		)
		c.measurements[fixture_id + "_" + car_id + "_drift_target_speed_m_s"] = drift_speed
		var runs: Array = []
		for run_index in range(_runs_per_cell):
			var run: Dictionary = await _run_one(
				fixture_id, car, path, float(fixture["entry_speed_m_s"]),
				run_index, RunMode.DRIFT, NAN, true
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
			0, RunMode.DRIFT_GRIP_TUNING, NAN, true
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


# --- Slip-holding comparison ----------------------------------------------


func _case_fixture_slip_comparison(c, fixture_id: String) -> void:
	var fixture: Dictionary = FIXTURES[fixture_id]
	var path = _build_fixture_path(fixture_id)
	c.check(path != null and path.is_valid(), fixture_id + ".slip.path_valid")
	if path == null or not path.is_valid():
		c.measurements[fixture_id + "_slip_path_error"] = "missing or invalid path"
		return
	var corner_entry := float(fixture["corner_entry_station_m"])
	var corner_exit := float(fixture["corner_exit_station_m"])
	var plan: Dictionary = SlipScheduleScript.make_plan(path, corner_entry, corner_exit)
	c.measurements[fixture_id + "_slip_plan"] = plan.duplicate(true)
	c.equal(
		String(plan.get("schedule_id", "")),
		String(SlipScheduleScript.SCHEDULE_ID),
		fixture_id + ".slip.schedule_id"
	)
	c.close(
		absf(float(plan.get("target_slip_deg", 0.0))),
		SlipScheduleScript.TARGET_SLIP_DEG,
		0.0,
		fixture_id + ".slip.target_inside_useful_band"
	)
	c.close(
		float(plan.get("target_slip_deg", 0.0)) * float(plan.get("initial_steer_sign", 1)),
		-SlipScheduleScript.TARGET_SLIP_DEG,
		0.0,
		fixture_id + ".slip.target_matches_turn_direction"
	)

	var per_car: Dictionary = {}
	for car in _cars:
		var car_id := String(car["car_id"])
		var slip_speed := (
			float(car["coefficients"]["lateral_damping_drift_per_s"])
			* float(fixture["corner_radius_m"])
		)
		c.measurements[fixture_id + "_" + car_id + "_slip_target_speed_m_s"] = slip_speed
		var runs: Array = []
		for run_index in range(_runs_per_cell):
			var run: Dictionary = await _run_one(
				fixture_id, car, path, float(fixture["entry_speed_m_s"]),
				run_index, RunMode.SLIP, NAN, true
			)
			runs.append(run)
			await _settle()
		var control: Dictionary = await _run_one(
			fixture_id, car, path, float(fixture["entry_speed_m_s"]),
			0, RunMode.SLIP_CONTROL
		)
		await _settle()
		var aggregate := _aggregate_slip_runs(c, runs, control, fixture_id, car_id)
		per_car[car_id] = aggregate["report"]
		per_car[car_id]["display_name"] = car["display_name"]
		for key in aggregate["measurements"]:
			c.measurements[key] = aggregate["measurements"][key]

	var spread := _spread(per_car)
	c.measurements[fixture_id + "_slip_stock_spread"] = spread
	c.check(is_finite(float(spread)), fixture_id + ".slip.stock_spread_finite")
	_slip_fixture_results[fixture_id] = {
		"fixture_id": fixture["fixture_id"],
		"controller": HandlingSlipSchedule.SCHEDULE_ID,
		"controller_version": HandlingSlipSchedule.SCHEDULE_VERSION,
		"plan": plan.duplicate(true),
		"runs_per_cell": _runs_per_cell,
		"per_car": per_car,
		"stock_spread": spread,
	}


func _aggregate_slip_runs(
	c, runs: Array, control: Dictionary, fixture_id: String, car_id: String
) -> Dictionary:
	var prefix := fixture_id + "." + car_id + ".slip."
	var clean_runs := 0
	var sustained_runs := 0
	var entry_runs := 0
	var exit_runs := 0
	var refusal_free_runs := 0
	var worst_refusals := 0
	var worst_repeat_diff := 0.0
	var elapsed_values: Array = []
	var sustained_tick_values: Array = []
	var entry_tick_values: Array = []
	var exit_tick_values: Array = []
	var slip_min_values: Array = []
	var slip_median_values: Array = []
	var slip_max_values: Array = []
	var abs_slip_min_values: Array = []
	var abs_slip_median_values: Array = []
	var abs_slip_max_values: Array = []
	var useful_tick_values: Array = []
	var sustained_useful_values: Array = []
	var grounded_values: Array = []
	var contact_values: Array = []
	var wall_values: Array = []
	for run_index in range(runs.size()):
		var run: Dictionary = runs[run_index]
		var drift: Dictionary = run.get("drift", {})
		if bool(run.get("clean", false)):
			clean_runs += 1
		if bool(drift.get("sustained_reached", false)):
			sustained_runs += 1
		if (
			int(drift.get("entry_event", 0))
			== DriftPhaseModelScript.Event.DRIFT_ENTRY_HANDBRAKE
		):
			entry_runs += 1
		if (
			int(drift.get("exit_event", 0)) != DriftPhaseModelScript.Event.NONE
			and bool(drift.get("grip_restored", false))
		):
			exit_runs += 1
		if int(drift.get("refusals", 0)) == 0:
			refusal_free_runs += 1
		worst_refusals = maxi(worst_refusals, int(drift.get("refusals", 0)))
		elapsed_values.append(float(run.get("elapsed_time_s", NAN)))
		sustained_tick_values.append(int(drift.get("sustained_ticks", -1)))
		entry_tick_values.append(int(drift.get("entry_tick", -1)))
		exit_tick_values.append(int(drift.get("exit_tick", -1)))
		slip_min_values.append(float(drift.get("sustained_slip_min_deg", NAN)))
		slip_median_values.append(float(drift.get("sustained_slip_median_deg", NAN)))
		slip_max_values.append(float(drift.get("sustained_slip_max_deg", NAN)))
		abs_slip_min_values.append(float(drift.get("sustained_abs_slip_min_deg", NAN)))
		abs_slip_median_values.append(
			float(drift.get("sustained_abs_slip_median_deg", NAN))
		)
		abs_slip_max_values.append(float(drift.get("sustained_abs_slip_max_deg", NAN)))
		useful_tick_values.append(int(drift.get("useful_slip_ticks", -1)))
		sustained_useful_values.append(
			int(drift.get("sustained_useful_slip_ticks", -1))
		)
		grounded_values.append(int(run.get("grounded_ticks", -1)))
		contact_values.append(int(run.get("contact_ticks", -1)))
		wall_values.append(int(run.get("wall_contact_ticks", -1)))
		if run_index > 0:
			worst_repeat_diff = maxf(
				worst_repeat_diff,
				absf(
					float(run.get("elapsed_time_s", NAN))
					- float(elapsed_values[0])
				)
			)

	var control_drift: Dictionary = control.get("drift", {})
	var control_sustained := bool(control_drift.get("sustained_reached", false))
	var control_peak := float(control_drift.get("peak_blend", 0.0))
	var control_final_phase := int(
		control_drift.get("final_phase", DriftPhaseModelScript.Phase.GRIP)
	)
	var control_band_held := _slip_band_held(
		float(control_drift.get("sustained_abs_slip_median_deg", NAN)),
		int(control_drift.get("sustained_ticks", 0))
	)

	c.equal(runs.size(), _runs_per_cell, prefix + "runs_completed")
	c.check(clean_runs == runs.size(), prefix + "all_runs_clean")
	c.check(sustained_runs == runs.size(), prefix + "all_runs_reach_sustained")
	c.check(entry_runs == runs.size(), prefix + "all_runs_handbrake_entry")
	c.check(
		exit_runs == runs.size(),
		prefix + "all_runs_recover_and_restore_grip"
	)
	c.check(
		refusal_free_runs == runs.size() and worst_refusals == 0,
		prefix + "no_drift_refusals"
	)
	c.check(
		worst_repeat_diff <= REPEAT_TOLERANCE,
		prefix + "repeat_within_tolerance"
	)

	var slip_stats_finite := true
	for value in abs_slip_median_values:
		if not is_finite(float(value)):
			slip_stats_finite = false
	c.check(slip_stats_finite, prefix + "slip_stats_finite")
	var useful_counts_nonnegative := true
	for value in useful_tick_values:
		if int(value) < 0:
			useful_counts_nonnegative = false
	c.check(
		useful_counts_nonnegative,
		prefix + "useful_slip_counts_nonnegative"
	)

	var median_abs_slip := _median(abs_slip_median_values)
	var median_sustained_ticks := _median(sustained_tick_values)
	var band_held := _slip_band_held(median_abs_slip, median_sustained_ticks)
	c.equal(
		band_held,
		(
			is_finite(median_abs_slip)
			and median_abs_slip >= SLIP_BAND_MIN_DEG
			and median_abs_slip <= SLIP_BAND_MAX_DEG
			and int(median_sustained_ticks) >= SLIP_MIN_SUSTAINED_TICKS
		),
		prefix + "band_held_flag_matches_measurement"
	)

	c.check(bool(control.get("clean", false)), prefix + "control_clean")
	c.check(not control_sustained, prefix + "control_shows_no_sustained_drift")
	c.check(control_peak == 0.0, prefix + "control_peak_blend_zero")
	c.check(
		control_final_phase == DriftPhaseModelScript.Phase.GRIP,
		prefix + "control_stays_in_grip"
	)
	c.check(not control_band_held, prefix + "control_band_not_held")

	var min_sustained := -1
	for value in sustained_tick_values:
		var candidate := int(value)
		min_sustained = candidate if min_sustained < 0 else mini(min_sustained, candidate)
	var report := {
		"display_name": "",
		"runs_completed": runs.size(),
		"runs_clean": clean_runs,
		"sustained_runs": sustained_runs,
		"median_elapsed_time_s": _median(elapsed_values),
		"elapsed_time_values_s": elapsed_values.duplicate(),
		"worst_repeat_time_diff_s": worst_repeat_diff,
		"median_sustained_ticks": median_sustained_ticks,
		"min_sustained_ticks": min_sustained,
		"median_entry_tick": _median(entry_tick_values),
		"median_exit_tick": _median(exit_tick_values),
		"sustained_slip_min_deg": _median(slip_min_values),
		"sustained_slip_median_deg": _median(slip_median_values),
		"sustained_slip_max_deg": _median(slip_max_values),
		"sustained_abs_slip_min_deg": _median(abs_slip_min_values),
		"sustained_abs_slip_median_deg": median_abs_slip,
		"sustained_abs_slip_max_deg": _median(abs_slip_max_values),
		"useful_slip_ticks": _median(useful_tick_values),
		"sustained_useful_slip_ticks": _median(sustained_useful_values),
		"median_grounded_ticks": _median(grounded_values),
		"median_contact_ticks": _median(contact_values),
		"median_wall_contact_ticks": _median(wall_values),
		"band_held": band_held,
		"control_clean": bool(control.get("clean", false)),
		"control_sustained_reached": control_sustained,
		"control_peak_blend": control_peak,
		"control_final_phase": _drift_phase_name(control_final_phase),
		"control_band_held": control_band_held,
	}
	var measurements := {
		prefix + "median_elapsed_time_s": report["median_elapsed_time_s"],
		prefix + "median_sustained_ticks": report["median_sustained_ticks"],
		prefix + "min_sustained_ticks": report["min_sustained_ticks"],
		prefix + "median_entry_tick": report["median_entry_tick"],
		prefix + "median_exit_tick": report["median_exit_tick"],
		prefix + "sustained_slip_min_deg": report["sustained_slip_min_deg"],
		prefix + "sustained_slip_median_deg": report["sustained_slip_median_deg"],
		prefix + "sustained_slip_max_deg": report["sustained_slip_max_deg"],
		prefix + "sustained_abs_slip_min_deg": report["sustained_abs_slip_min_deg"],
		prefix + "sustained_abs_slip_median_deg": report["sustained_abs_slip_median_deg"],
		prefix + "sustained_abs_slip_max_deg": report["sustained_abs_slip_max_deg"],
		prefix + "useful_slip_ticks": report["useful_slip_ticks"],
		prefix + "sustained_useful_slip_ticks": report["sustained_useful_slip_ticks"],
		prefix + "median_grounded_ticks": report["median_grounded_ticks"],
		prefix + "median_contact_ticks": report["median_contact_ticks"],
		prefix + "median_wall_contact_ticks": report["median_wall_contact_ticks"],
		prefix + "band_held": report["band_held"],
		prefix + "control_band_held": report["control_band_held"],
	}
	return {"report": report, "measurements": measurements}


## The authored useful-slip band is held only when the median absolute slip
## over the sustained phase is inside the band and the sustain lasted at least
## the half-second minimum. A nonfinite median never holds the band.
func _slip_band_held(abs_slip_median_deg: float, sustained_ticks: float) -> bool:
	if not is_finite(abs_slip_median_deg):
		return false
	return (
		int(sustained_ticks) >= SLIP_MIN_SUSTAINED_TICKS
		and abs_slip_median_deg >= SLIP_BAND_MIN_DEG
		and abs_slip_median_deg <= SLIP_BAND_MAX_DEG
	)


# --- Surge on/off comparison ----------------------------------------------


func _case_fixture_surge_comparison(c, fixture_id: String) -> void:
	var fixture: Dictionary = FIXTURES[fixture_id]
	var path = _build_fixture_path(fixture_id)
	c.check(path != null and path.is_valid(), fixture_id + ".surge.path_valid")
	if path == null or not path.is_valid():
		c.measurements[fixture_id + "_surge_path_error"] = "missing or invalid path"
		return
	var plan: Dictionary = DriftScheduleScript.make_plan(
		path,
		float(fixture["corner_entry_station_m"]),
		float(fixture["corner_exit_station_m"])
	)
	c.measurements[fixture_id + "_surge_plan"] = plan.duplicate(true)

	# Off, then the two bounded candidates, then the laboratory-default on leg.
	var deltas: Array = [SURGE_OFF_DELTA_M_S]
	for candidate in SURGE_CANDIDATE_DELTAS_M_S:
		deltas.append(float(candidate))
	deltas.append(SURGE_ON_DELTA_M_S)
	var seen_deltas := {}
	var ordered_deltas: Array = []
	for delta in deltas:
		var key := _surge_numeric_key(float(delta))
		if not seen_deltas.has(key):
			seen_deltas[key] = true
			ordered_deltas.append(float(delta))

	var per_car: Dictionary = {}
	var any_faster := false
	var all_clean := true
	var off_triggers_total := 0
	var on_leg_medians: Array = []
	for car in _cars:
		var car_id := String(car["car_id"])
		var legs: Dictionary = {}
		for delta in ordered_deltas:
			var runs: Array = []
			for run_index in range(_runs_per_cell):
				var run: Dictionary = await _run_one(
					fixture_id, car, path, float(fixture["entry_speed_m_s"]),
					run_index, RunMode.DRIFT, float(delta)
				)
				runs.append(run)
				await _settle()
			var aggregate := _aggregate_surge_runs(
				c, runs, float(delta), fixture_id, car_id
			)
			legs[_surge_numeric_key(float(delta))] = aggregate["report"]
			for key in aggregate["measurements"]:
				c.measurements[key] = aggregate["measurements"][key]
		var off_key := _surge_numeric_key(SURGE_OFF_DELTA_M_S)
		var on_key := _surge_numeric_key(SURGE_ON_DELTA_M_S)
		var off_leg: Dictionary = legs[off_key]
		var on_leg: Dictionary = legs[on_key]
		off_triggers_total += int(off_leg.get("worst_surge_triggers", -1))
		for key in legs:
			all_clean = all_clean and bool(legs[key].get("all_runs_clean", false))
		var off_time := float(off_leg.get("median_next_100m_time_s", NAN))
		var on_time := float(on_leg.get("median_next_100m_time_s", NAN))
		var time_gain := off_time - on_time
		c.check(is_finite(time_gain), fixture_id + "." + car_id + ".surge.time_gain_finite")
		c.measurements[
			fixture_id + "_" + car_id + "_surge_off_next_100m_time_s"
		] = off_time
		c.measurements[
			fixture_id + "_" + car_id + "_surge_on_next_100m_time_s"
		] = on_time
		c.measurements[
			fixture_id + "_" + car_id + "_surge_next_100m_time_gain_s"
		] = time_gain
		var car_faster := is_finite(time_gain) and time_gain > SURGE_MIN_TIME_GAIN_S
		any_faster = any_faster or car_faster
		for offset in SURGE_SAMPLE_OFFSETS_S:
			var sample_key := _surge_numeric_key(float(offset))
			var off_speed := float(off_leg.get("median_speed_at_" + sample_key + "_s_m_s", NAN))
			var on_speed := float(on_leg.get("median_speed_at_" + sample_key + "_s_m_s", NAN))
			c.measurements[
				fixture_id + "_" + car_id + "_surge_off_speed_at_" + sample_key + "_s_m_s"
			] = off_speed
			c.measurements[
				fixture_id + "_" + car_id + "_surge_on_speed_at_" + sample_key + "_s_m_s"
			] = on_speed
			c.measurements[
				fixture_id + "_" + car_id + "_surge_speed_gain_at_" + sample_key + "_s_m_s"
			] = on_speed - off_speed
		for candidate in SURGE_CANDIDATE_DELTAS_M_S:
			var candidate_key := _surge_numeric_key(float(candidate))
			var candidate_leg: Dictionary = legs[candidate_key]
			var candidate_time := float(candidate_leg.get("median_next_100m_time_s", NAN))
			c.measurements[
				fixture_id + "_" + car_id + "_surge_candidate_" + candidate_key
				+ "_next_100m_time_s"
			] = candidate_time
			c.measurements[
				fixture_id + "_" + car_id + "_surge_candidate_" + candidate_key
				+ "_next_100m_time_gain_s"
			] = off_time - candidate_time
		on_leg_medians.append(on_time)
		per_car[car_id] = {
			"display_name": car["display_name"],
			"legs": legs,
			"next_100m_time_gain_s": time_gain,
			"on_faster_than_off": car_faster,
		}

	var spread := _surge_spread(on_leg_medians)
	c.measurements[fixture_id + "_surge_on_stock_spread"] = spread
	c.check(is_finite(float(spread)), fixture_id + ".surge.on_stock_spread_finite")
	c.check(all_clean, fixture_id + ".surge.all_runs_clean")
	c.check(
		off_triggers_total == 0,
		fixture_id + ".surge.zero_delta_control_has_no_triggers"
	)
	c.check(
		any_faster,
		fixture_id + ".surge.on_faster_over_100m_for_at_least_one_car"
	)
	_surge_fixture_results[fixture_id] = {
		"fixture_id": fixture["fixture_id"],
		"controller": HandlingDriftSchedule.SCHEDULE_ID,
		"controller_version": HandlingDriftSchedule.SCHEDULE_VERSION,
		"plan": plan.duplicate(true),
		"runs_per_cell": _runs_per_cell,
		"deltas_m_s": ordered_deltas.duplicate(),
		"per_car": per_car,
		"surge_on_stock_spread": spread,
		"measurement_distance_m": SURGE_MEASUREMENT_DISTANCE_M,
		"sample_offsets_s": SURGE_SAMPLE_OFFSETS_S.duplicate(),
		"runoff": {
			"length_m": SURGE_RUNOFF_LENGTH_M,
			"overlap_m": SURGE_RUNOFF_OVERLAP_M,
			"note": (
				"temporary lab-owned straight asphalt runoff along the authored "
				+ "exit tangent; both compact fixtures end before 100 m past the "
				+ "drift exit"
			),
		},
	}


func _aggregate_surge_runs(
	c, runs: Array, delta: float, fixture_id: String, car_id: String
) -> Dictionary:
	var prefix := fixture_id + "." + car_id + ".surge." + _surge_numeric_key(delta) + "."
	var clean_runs := 0
	var trigger_values: Array = []
	var exit_ticks: Array = []
	var telemetry_exit_ticks: Array = []
	var next_times: Array = []
	var speed_samples: Dictionary = {}
	var cumulative_samples: Dictionary = {}
	for offset in SURGE_SAMPLE_OFFSETS_S:
		var sample_key := _surge_numeric_key(float(offset))
		speed_samples[sample_key] = []
		cumulative_samples[sample_key] = []
	var worst_repeat_time := 0.0
	var worst_refusals := 0
	for run_index in range(runs.size()):
		var run: Dictionary = runs[run_index]
		if bool(run.get("clean", false)):
			clean_runs += 1
		trigger_values.append(int(run.get("surge_triggers", -1)))
		exit_ticks.append(int(run.get("surge_exit_tick", -1)))
		telemetry_exit_ticks.append(int(run.get("drift", {}).get("exit_tick", -1)))
		next_times.append(float(run.get("next_100m_time_s", NAN)))
		for sample_key in speed_samples.keys():
			speed_samples[sample_key].append(
				float(run.get("speed_at_" + sample_key + "_s_m_s", NAN))
			)
			cumulative_samples[sample_key].append(
				float(run.get("surge_cumulative_grant_at_" + sample_key + "_s_m_s", NAN))
			)
		worst_refusals = maxi(worst_refusals, int(run.get("drift", {}).get("refusals", 0)))
		if run_index > 0:
			worst_repeat_time = maxf(
				worst_repeat_time,
				absf(float(run.get("next_100m_time_s", NAN)) - float(next_times[0]))
			)

	c.equal(runs.size(), _runs_per_cell, prefix + "runs_completed")
	c.check(clean_runs == runs.size(), prefix + "all_runs_clean")
	var expects_trigger := delta > 0.0
	var triggers_ok := true
	for value in trigger_values:
		if expects_trigger and value < 1:
			triggers_ok = false
		if not expects_trigger and value != 0:
			triggers_ok = false
	c.check(
		triggers_ok,
		prefix + ("triggers_present" if expects_trigger else "zero_delta_no_triggers")
	)
	c.check(worst_refusals == 0, prefix + "no_drift_refusals")
	var exit_matches_log := true
	for index in range(runs.size()):
		if int(exit_ticks[index]) != int(telemetry_exit_ticks[index]):
			exit_matches_log = false
	c.check(
		exit_matches_log,
		prefix + "measurement_exit_tick_matches_drift_log"
	)
	c.check(worst_repeat_time <= REPEAT_TOLERANCE, prefix + "repeat_within_tolerance")
	if expects_trigger:
		var grant_key := _surge_numeric_key(2.0)
		var median_grant := _median(cumulative_samples[grant_key])
		c.close(
			median_grant, delta, 1e-6,
			prefix + "cumulative_grant_reaches_delta_by_two_seconds"
		)

	var median_exit_tick := _median(exit_ticks)
	var median_next_time := _median(next_times)
	var min_triggers := -1
	var max_triggers := -1
	for value in trigger_values:
		var candidate := int(value)
		min_triggers = candidate if min_triggers < 0 else mini(min_triggers, candidate)
		max_triggers = candidate if max_triggers < 0 else maxi(max_triggers, candidate)
	var report := {
		"delta_m_s": delta,
		"runs_completed": runs.size(),
		"runs_clean": clean_runs,
		"all_runs_clean": clean_runs == runs.size(),
		"median_exit_tick": median_exit_tick,
		"median_next_100m_time_s": median_next_time,
		"median_next_100m_time_values_s": next_times.duplicate(),
		"min_surge_triggers": min_triggers,
		"worst_surge_triggers": max_triggers,
		"worst_drift_refusals": worst_refusals,
		"worst_repeat_time_diff_s": worst_repeat_time,
	}
	var measurements := {
		prefix + "runs_clean": clean_runs,
		prefix + "median_exit_tick": median_exit_tick,
		prefix + "median_next_100m_time_s": median_next_time,
		prefix + "worst_surge_triggers": max_triggers,
	}
	for offset in SURGE_SAMPLE_OFFSETS_S:
		var sample_key := _surge_numeric_key(float(offset))
		var median_speed := _median(speed_samples[sample_key])
		report["median_speed_at_" + sample_key + "_s_m_s"] = median_speed
		measurements[prefix + "median_speed_at_" + sample_key + "_s_m_s"] = median_speed
		var median_cumulative := _median(cumulative_samples[sample_key])
		report["median_cumulative_grant_at_" + sample_key + "_s_m_s"] = median_cumulative
		measurements[
			prefix + "median_cumulative_grant_at_" + sample_key + "_s_m_s"
		] = median_cumulative
	return {"report": report, "measurements": measurements}


func _surge_spread(values: Array) -> float:
	if values.size() != 3:
		return NAN
	for value in values:
		if not is_finite(float(value)) or float(value) <= 0.0:
			return NAN
	var fastest := minf(minf(float(values[0]), float(values[1])), float(values[2]))
	var slowest := maxf(maxf(float(values[0]), float(values[1])), float(values[2]))
	return (slowest - fastest) / fastest


# --- One real DriveLab run -------------------------------------------------


func _run_one(
	fixture_id: String, car: Dictionary, path, entry_speed_m_s: float,
	run_index: int, mode: int = RunMode.GRIP,
	surge_delta_m_s: float = NAN,
	disable_surge: bool = false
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
	if disable_surge:
		# The drift/grip elapsed comparison isolates the drift response; the
		# surge is measured separately by the surge leg. Disabling it here
		# keeps the two mechanics from confounding each other.
		lab.surge_tuning.delta_m_s = 0.0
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
		# The authored-tuning drift leg holds a sustained cornering rate equal
		# to the drift lateral damping, so it targets v = damping * R. The
		# grip-copied control keeps the ordinary follower speed because its
		# drift slots equal the grip values and its velocity follows the nose.
		var drift_speed := NAN
		if mode == RunMode.DRIFT:
			drift_speed = (
				float(car["coefficients"]["lateral_damping_drift_per_s"])
				* float(fixture["corner_radius_m"])
			)
		var plan: Dictionary = DriftScheduleScript.make_plan(
			path,
			float(fixture["corner_entry_station_m"]),
			float(fixture["corner_exit_station_m"]),
			drift_speed
		)
		schedule = DriftScheduleScript.new(plan)
		drift_exit_station = float(plan.get("exit_station_m", NAN))
	elif mode == RunMode.SLIP:
		# Sustained-slip cornering rate equals the authored drift lateral
		# damping (the motor rotates the travel direction at grip_rate rad/s),
		# so the slip leg holds the band at v = damping * R. Supply that speed
		# setpoint to the coefficient-free schedule.
		var slip_speed := (
			float(car["coefficients"]["lateral_damping_drift_per_s"])
			* float(fixture["corner_radius_m"])
		)
		var slip_plan: Dictionary = SlipScheduleScript.make_plan(
			path,
			float(fixture["corner_entry_station_m"]),
			float(fixture["corner_exit_station_m"]),
			slip_speed
		)
		schedule = SlipScheduleScript.new(slip_plan)
		drift_exit_station = float(slip_plan.get("exit_station_m", NAN))

	var measurement := is_finite(surge_delta_m_s)
	var active_path = path
	if measurement:
		lab.surge_tuning.delta_m_s = float(surge_delta_m_s)
		if _add_measurement_runoff(lab, path, fixture_id) == null:
			out["stop_reason"] = "runoff_construction_failed"
			await _teardown_lab(lab)
			return out
		# The driver follows the authored centerline through the finish and a
		# straight lab-owned continuation past it; without the appended samples
		# the clamped lookahead target would pull the car back toward the last
		# authored point once it passes the finish.
		active_path = _measurement_path(path, entry_speed_m_s)
		if active_path == null or not active_path.is_valid():
			out["stop_reason"] = "measurement_path_build_failed"
			await _teardown_lab(lab)
			return out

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
	# Surge post-exit measurement state. `speeds_by_tick` is indexed by
	# committed tick minus one; the exit tick is the committed tick whose drift
	# phase became RECOVERY (the same clean-exit transition that triggers the
	# laboratory surge episode).
	var speeds_by_tick: Array = []
	var surge_cumulative_by_tick: Array = []
	var exit_tick := -1
	var exit_station := NAN
	var exit_speed := NAN
	var distance_since_exit := 0.0
	var prev_position: Vector2 = lab.state.position_m
	var next_100m_time := NAN
	var next_100m_tick := -1
	var tick_budget := int(fixture["max_ticks"])
	if measurement:
		tick_budget += SURGE_CONTINUATION_TICK_BUDGET

	for _tick in range(tick_budget):
		if lab.failed or lab.halted:
			stop_reason = "laboratory_failed"
			break
		var state = lab.state
		if state == null or not state.is_finite():
			stop_reason = "nonfinite_committed_state"
			break
		var before := _ordered_station(active_path, state.position_m, station)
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
			state, active_path, station, _driver_tuning
		)
		if not decision.accepted or decision.command == null:
			stop_reason = "driver_refused"
			break
		var command = decision.command
		if (
			mode == RunMode.DRIFT
			or mode == RunMode.DRIFT_GRIP_TUNING
			or mode == RunMode.SLIP
		) and schedule != null:
			var scheduled = null
			scheduled = schedule.command_from_state(state, decision, station)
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
		var after := _ordered_station(active_path, post.position_m, station)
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
			if measurement:
				exit_tick = ticks
				exit_station = after_station
				exit_speed = post.speed_m_s()
				# The compact authored fixtures end before 100 m past the exit.
				# Re-base the DriveLab straight axis on the authored exit tangent so
				# its course envelope follows the measurement continuation rather
				# than the spawn heading.
				lab.set_measurement_axis(post.forward_vector(), post.position_m)
				distance_since_exit = 0.0
				prev_position = post.position_m
		station = after_station
		speeds_by_tick.append(post.speed_m_s())
		surge_cumulative_by_tick.append(
			float(lab.get_surge_telemetry()["cumulative_grant_m_s"])
		)
		if exit_tick > 0:
			var step_distance: float = (post.position_m - prev_position).length()
			prev_position = post.position_m
			if is_finite(step_distance):
				var prior_distance := distance_since_exit
				distance_since_exit += step_distance
				if (
					next_100m_tick < 0
					and distance_since_exit >= SURGE_MEASUREMENT_DISTANCE_M
					and step_distance > 1e-12
				):
					var blend := clampf(
						(SURGE_MEASUREMENT_DISTANCE_M - prior_distance) / step_distance,
						0.0, 1.0
					)
					next_100m_tick = ticks
					next_100m_time = (float(ticks - exit_tick - 1) + blend) / 60.0
		if not crossed and after_station >= finish_station:
			crossed = true
			crossing_tick = ticks
			crossing_station = after_station
			stop_reason = "finish_reached"
			if not measurement:
				break
		if (
			measurement
			and next_100m_tick > 0
			and ticks >= exit_tick + int(
				SURGE_SAMPLE_OFFSETS_S[SURGE_SAMPLE_OFFSETS_S.size() - 1] * 60.0
			)
		):
			stop_reason = "surge_measurement_complete"
			break
		await get_tree().physics_frame

	gear_indices.sort()
	# Flush the last committed body transform so the final ground probe sees
	# the same pose the physics server will publish.
	await get_tree().physics_frame
	out["final_ground"] = _probe_finish_ground(lab)
	out["drift"] = _summarize_drift_log(lab)
	var start_ground_bay := String(out["start_ground"].get("bay_id", ""))
	var final_ground_bay := String(out["final_ground"].get("bay_id", ""))
	var measurement_ok := true
	if measurement:
		measurement_ok = (
			exit_tick > 0
			and is_finite(exit_speed)
			and next_100m_tick > 0
			and is_finite(next_100m_time)
			and is_finite(_surge_sample_speed(speeds_by_tick, exit_tick, 0.5))
			and is_finite(_surge_sample_speed(speeds_by_tick, exit_tick, 1.0))
			and is_finite(_surge_sample_speed(speeds_by_tick, exit_tick, 2.0))
		)
	var clean := (
		crossed
		and (
			stop_reason == "finish_reached"
			or (measurement and stop_reason == "surge_measurement_complete")
		)
		and contact_ticks == 0
		and wall_ticks == 0
		and grounded_ticks == ticks
		and max_abs_lateral <= float(fixture["road_half_width_m"])
		and max_nearest <= float(fixture["road_half_width_m"]) + PATH_PROBE_TOLERANCE_M
		and min_station_delta >= -STATION_MONOTONIC_TOLERANCE_M
		and start_ground_bay == fixture_id
		and (final_ground_bay == fixture_id or measurement)
		and (not measurement or measurement_ok)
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
	if measurement:
		var surge_telemetry: Dictionary = lab.get_surge_telemetry()
		out["surge_measurement"] = true
		out["surge_delta_m_s"] = float(surge_delta_m_s)
		out["surge_triggers"] = int(surge_telemetry["triggers"])
		out["surge_cumulative_grant_m_s"] = float(
			surge_telemetry["cumulative_grant_m_s"]
		)
		out["surge_active_final"] = bool(surge_telemetry["active"])
		out["surge_exit_tick"] = exit_tick
		out["surge_exit_station_m"] = exit_station
		out["surge_exit_time_s"] = (float(exit_tick) / 60.0) if exit_tick > 0 else NAN
		out["surge_exit_speed_m_s"] = exit_speed
		out["next_100m_time_s"] = next_100m_time
		out["next_100m_tick"] = next_100m_tick
		out["next_100m_distance_m"] = (
			SURGE_MEASUREMENT_DISTANCE_M if next_100m_tick > 0 else NAN
		)
		out["speed_at_0_5_s_m_s"] = _surge_sample_speed(speeds_by_tick, exit_tick, 0.5)
		out["speed_at_1_0_s_m_s"] = _surge_sample_speed(speeds_by_tick, exit_tick, 1.0)
		out["speed_at_2_0_s_m_s"] = _surge_sample_speed(speeds_by_tick, exit_tick, 2.0)
		out["surge_cumulative_grant_at_0_5_s_m_s"] = _surge_sample_float(
			surge_cumulative_by_tick, exit_tick, 0.5
		)
		out["surge_cumulative_grant_at_1_0_s_m_s"] = _surge_sample_float(
			surge_cumulative_by_tick, exit_tick, 1.0
		)
		out["surge_cumulative_grant_at_2_0_s_m_s"] = _surge_sample_float(
			surge_cumulative_by_tick, exit_tick, 2.0
		)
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


## Straight measurement continuation of one authored path: the authored
## samples unchanged, plus evenly spaced samples along the final tangent with
## the fixture entry speed. The committed CalibrationDriver then tracks a
## straight line past the finish instead of steering back toward the last
## authored point. The matching physical runoff is `_add_measurement_runoff`.
func _measurement_path(path, entry_speed_m_s: float):
	var samples: Array = path.samples
	if samples.size() < 2:
		return null
	var stations: Array = []
	var positions: Array = []
	var speeds: Array = []
	for sample in samples:
		stations.append(float(sample.s_m))
		positions.append(sample.position_m)
		speeds.append(float(sample.target_speed_m_s))
	var tangent := _path_end_tangent(path)
	var end_position: Vector2 = samples[samples.size() - 1].position_m
	var end_station := float(path.last_s_m())
	var step_m := 1.0
	var extra_count := int(ceil(SURGE_RUNOFF_LENGTH_M / step_m)) + 1
	for index in range(1, extra_count + 1):
		var offset := float(index) * step_m
		stations.append(end_station + offset)
		positions.append(end_position + tangent * offset)
		speeds.append(entry_speed_m_s)
	return DriverScript.CalibrationPath.from_arrays(
		stations, positions, speeds, String(path.version) + "+surge_measurement_runoff"
	)


## Road-plane unit tangent of the authored fixture at its final sample.
func _path_end_tangent(path) -> Vector2:
	var samples: Array = path.samples
	if samples.size() < 2:
		return Vector2(0.0, 1.0)
	var delta: Vector2 = (
		samples[samples.size() - 1].position_m - samples[samples.size() - 2].position_m
	)
	if delta.length_squared() <= 1e-12:
		return Vector2(0.0, 1.0)
	return delta.normalized()


## Temporary lab-owned asphalt runoff appended along the authored exit tangent.
## Both compact fixtures end before 100 m past the drift exit; the runoff lets
## the same real DriveLab physics measure the BENCHMARKS post-exit distance. It
## is plain test scaffolding, carries no bay/section metadata, overlaps the
## authored road by SURGE_RUNOFF_OVERLAP_M so there is no seam, and is freed
## with the laboratory. It changes no car or motor coefficient.
func _add_measurement_runoff(lab, path, fixture_id: String) -> StaticBody3D:
	var samples: Array = path.samples
	if samples.size() < 2:
		return null
	var end_world := AdapterScript.road_vector_to_world(samples[samples.size() - 1].position_m)
	var prev_world := AdapterScript.road_vector_to_world(samples[samples.size() - 2].position_m)
	var flat := Vector3(end_world.x - prev_world.x, 0.0, end_world.z - prev_world.z)
	if flat.length_squared() <= 1e-12:
		return null
	var direction := flat.normalized()
	var width := float(FIXTURES[fixture_id]["road_half_width_m"]) * 2.0 + 4.0
	var length := SURGE_RUNOFF_LENGTH_M
	var body := StaticBody3D.new()
	body.name = "SurgeMeasurementRunoff"
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, 1.0, length)
	shape_node.shape = shape
	body.add_child(shape_node)
	var z_axis := -direction
	var y_axis := Vector3.UP
	var x_axis := y_axis.cross(z_axis)
	var basis := Basis(x_axis, y_axis, z_axis)
	var center := end_world + direction * (length * 0.5 - SURGE_RUNOFF_OVERLAP_M)
	center.y = -0.5
	body.global_transform = Transform3D(basis, center)
	body.set_meta("collision_role", "lab_measurement_runoff")
	body.set_meta("surface_id", "asphalt")
	lab.add_child(body)
	return body


## Committed speed exactly `offset_s` after the exit tick, sampled from the
## per-tick record. Returns NaN when the run ended before that tick.
func _surge_sample_speed(speeds_by_tick: Array, exit_tick: int, offset_s: float) -> float:
	return _surge_sample_float(speeds_by_tick, exit_tick, offset_s)


## Generic per-tick float sample exactly `offset_s` after the exit tick.
func _surge_sample_float(values_by_tick: Array, exit_tick: int, offset_s: float) -> float:
	if exit_tick <= 0:
		return NAN
	var index := int(exit_tick + offset_s * 60.0) - 1
	if index < 0 or index >= values_by_tick.size():
		return NAN
	return float(values_by_tick[index])


## Stable measurement-key fragment for a surge delta or sample offset.
func _surge_numeric_key(value: float) -> String:
	return str(value).replace(".", "_")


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
		RunMode.SLIP:
			return "slip"
		RunMode.SLIP_CONTROL:
			return "slip_control"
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
		"sustained_slip_min_deg": NAN,
		"sustained_slip_median_deg": NAN,
		"sustained_slip_max_deg": NAN,
		"sustained_abs_slip_min_deg": NAN,
		"sustained_abs_slip_median_deg": NAN,
		"sustained_abs_slip_max_deg": NAN,
		"useful_slip_ticks": 0,
		"sustained_useful_slip_ticks": 0,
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
	var sustained_slips: Array = []
	var useful_ticks := 0
	var sustained_useful_ticks := 0
	for entry in lab.drift_log:
		var phase := int(entry.get("phase", DriftPhaseModelScript.Phase.GRIP))
		var event := int(entry.get("event", DriftPhaseModelScript.Event.NONE))
		var tick := int(entry.get("tick", 0))
		var blend := float(entry.get("blend", 0.0))
		var slip := float(entry.get("slip_deg", 0.0))
		var slip_abs := absf(slip)
		var slip_in_band := (
			slip_abs >= SLIP_BAND_MIN_DEG and slip_abs <= SLIP_BAND_MAX_DEG
		)
		if slip_in_band:
			useful_ticks += 1
		if phase == DriftPhaseModelScript.Phase.SUSTAINED:
			result["sustained_reached"] = true
			result["sustained_ticks"] = int(result["sustained_ticks"]) + 1
			sustained_slips.append(slip)
			if slip_in_band:
				sustained_useful_ticks += 1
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
	result["useful_slip_ticks"] = useful_ticks
	result["sustained_useful_slip_ticks"] = sustained_useful_ticks
	if not sustained_slips.is_empty():
		var abs_slips: Array = []
		for value in sustained_slips:
			abs_slips.append(absf(float(value)))
		result["sustained_slip_min_deg"] = sustained_slips.min()
		result["sustained_slip_median_deg"] = _median(sustained_slips)
		result["sustained_slip_max_deg"] = sustained_slips.max()
		result["sustained_abs_slip_min_deg"] = abs_slips.min()
		result["sustained_abs_slip_median_deg"] = _median(abs_slips)
		result["sustained_abs_slip_max_deg"] = abs_slips.max()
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


## Finish-line ground probe. A car that crosses the finish inside one 60 Hz
## tick can overshoot the authored road end by up to one tick of travel, so a
## single point at the hull centre or 0.5 m behind can land just past the last
## road collider. Probe a bounded set of points behind the hull and report the
## first authored-terrain hit; the run still must satisfy the lateral-error,
## station and contact gates, so this cannot mask a genuinely off-road finish.
func _probe_finish_ground(lab) -> Dictionary:
	for back_m in [0.0, 0.5, 1.0, 1.5]:
		var hit := _probe_ground(lab, float(back_m))
		if not hit.is_empty():
			return hit
	return {}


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
