extends Node
## M1.7 hairpin sustained physical laboratory case.
##
## Ownership: tools/calibration_hairpin_physical_lab/** (tracked lab). The case
## instantiates the committed scenes/laboratory/drive_lab.tscn unchanged and
## drives its committed ArcadeMotor / AutomaticGearbox / MotorBodyAdapter commit
## path through the authored HandlingLab hairpin bay. It installs one stock
## product car recipe (the balanced starter, Comet) by mapping
## content/cars/starter/comet.json through the committed HandlingRecipeMapper
## into an ArcadeMotor.MotorTuning, then installs that tuning through
## DriveLab.configure(). No product coefficient is tuned, scaled or substituted.
## The tuning is the complete Practice projection (`DriveLab.apply_selected_car`:
## `RaceRecipeTuning.from_handling` with the J07 friction group and the stock
## top speed as surge cap), not a hand-picked subset of fields.
##
## Two matched lines share one start pose, one ordered station stream and one
## real 60 Hz tick loop:
##   * drift: the committed J39 drift controller
##     (tools/grip_drift_comparison/style_controller.gd 1.0.0) on the authored
##     centerline with the speed-profile parameter J39 selected for stock Comet
##     on this hairpin. It taps the handbrake with full steer into the turn
##     0.2 s before the corner, holds the nose 25 degrees inside the travel
##     direction while the drift model is in ENTRY or SUSTAINED, and unwinds
##     at the corner's exit heading. The line previously used the handling
##     comparison's slip schedule, whose sustained speed setpoint (drift
##     lateral damping times corner radius) relied on the pre-J07 motor
##     rotating the travel direction at exactly the drift damping rate; J07
##     (docs/evidence/m1-handling-model-decision-20261203.md) replaced that
##     model and e9729b2 recalibrated the recipes, so from then on the
##     setpoint was 90 m/s and the drift line left the road.
##   * grip: the ordinary CalibrationDriver follower only; no handbrake tap, so
##     the committed DriftPhaseModel never leaves GRIP.
## The drift line runs a second time and must commit an identical trace.
##
## No-handbrake controls (they replace the retired handling comparison's
## `DRIFT_CONTROL` cells on the product tuning): each starter, installed by
## `DriveLab.apply_selected_car`, drives the J39 sweeper and hairpin tracks in
## their DriveLab bays with the J39 grip controller at J39's stock grip
## selection and no handbrake. Each must finish clean (whole hull on the road,
## grounded, no contact) with the drift model never leaving GRIP: no entry
## event, no ENTRY or SUSTAINED tick, peak blend exactly zero. A forced twin
## per control drives the same car and start with the J39 drift controller;
## it must sustain a full-blend drift and the same predicate must reject it.
##
## Progress is caller-ordered. The committed hairpin source refuses a nearest
## point route lookup because the exit leg runs back parallel to the approach;
## this case tracks the ordered station by searching only a bounded window
## around the previous station, exactly like the committed handling comparison.
##
## This is a bounded physical diagnostic, not a turn, lap-time, pace, fixture
## performance or M1.7 acceptance test. One pinned local engine; no cross-host
## determinism claim.

const SourceScript := preload(
	"res://tools/calibration_hairpin_path_lab/calibration_hairpin_path_source.gd"
)
const DriverScript := preload("res://src/calibration/calibration_driver.gd")
const AdapterScript := preload("res://src/simulation/motor_body_adapter.gd")
const DriveLabScript := preload("res://src/laboratory/drive_lab.gd")
const HandlingMapperScript := preload("res://src/data/handling_recipe_mapper.gd")
const RecipeTuningScript := preload("res://src/race/race_recipe_tuning.gd")
const DriftPhaseModelScript := preload("res://src/simulation/drift_phase_model.gd")
const TrackFactoryScript := preload("res://tools/grip_drift_comparison/track_factory.gd")
const LineScript := preload("res://tools/grip_drift_comparison/limit_line.gd")
const ControllerScript := preload("res://tools/grip_drift_comparison/style_controller.gd")
const FixtureRunnerScript := preload("res://tools/grip_drift_comparison/fixture_runner.gd")
const CarSetupScript := preload("res://tools/grip_drift_comparison/car_setup.gd")

const DRIVE_LAB_SCENE_PATH := "res://scenes/laboratory/drive_lab.tscn"
const CAR_RECIPE_PATH := "res://content/cars/starter/comet.json"
const HAIRPIN_BAY_ID := "hairpin"
## J39 selection for stock Comet on the hairpin: drift line usage 0 (the
## authored centerline) and speed-profile parameter a = 8.25 m/s^2
## (docs/evidence/grip-drift-comparison-20261206.md, hairpin Comet stock row).
const DRIFT_CONTROLLER_VERSION := "1.0.0"
const DRIFT_LINE_USAGE := 0.0
const DRIFT_PROFILE_A_M_S2 := 8.25

## Authored rolling-start speed from fixtures/handling/hairpin.json.
const ENTRY_SPEED_M_S := 18.0
const ROAD_HALF_WIDTH_M := 6.0
## Ordered-progress search half-window. The approach and exit legs are 60 m
## apart, so a 12 m window cannot select the wrong parallel leg while the car
## stays on the road.
const STATION_WINDOW_M := 12.0
const STATION_MONOTONIC_TOLERANCE_M := 0.01
const PATH_PROBE_TOLERANCE_M := 1e-3
const SETTLE_FRAMES := 10
const CLEANUP_FRAMES := 8
## Mirrors DriveLab.HULL_REST_CLEARANCE_M (0.02 m).
const HULL_REST_CLEARANCE_M := 0.02
## Hard bound for one line. The authored course is ~154 m; both lines need
## under 600 committed ticks.
const RUN_TICK_BUDGET := 2400
## Stop this far before the authored finish sample so the final committed state
## is still on the authored exit straight.
const FINISH_STOP_MARGIN_M := 0.5
## Useful slip band from docs/GAME_DESIGN.md:24 and fixtures/handling/hairpin.json.
const SLIP_BAND_MIN_DEG := 12.0
const SLIP_BAND_MAX_DEG := 40.0
## Minimum sustained length for a useful drift (half a second).
const MIN_SUSTAINED_TICKS := 30
## Minimum fraction of sustained ticks that must stay inside the useful band.
const MIN_SUSTAINED_BAND_FRACTION := 0.9
## A retained exit speed must keep at least this fraction of the corner-entry
## speed. It is a reporting bound, not a tuning target.
const MIN_EXIT_SPEED_FRACTION := 0.5
## A sustained drift must reach full drift influence (the retired handling
## comparison's `peak_blend_at_sustained` bound).
const MIN_SUSTAINED_PEAK_BLEND := 0.99

## No-handbrake controls: every starter through the Practice projection on the
## J39 sweeper and hairpin tracks, driven by the committed J39 grip controller
## at the grip selection J39 recorded for that stock car and fixture (line
## usage 0.5 and speed-profile parameter a in m/s^2). Each forced-drift twin
## uses the committed J39 drift controller at J39's drift selection (line usage
## 0). Both from docs/evidence/grip-drift-comparison-20261206.md, stock rows.
const CONTROL_FIXTURES: Array = ["sweeper", "hairpin"]
const CONTROL_GRIP_LINE_USAGE := 0.5
const CONTROL_GRIP_A_M_S2 := {
	"sweeper": {"car.balanced_starter": 14.25, "car.sparrow": 15.5, "car.slidewinder": 16.5},
	"hairpin": {"car.balanced_starter": 13.5, "car.sparrow": 14.0, "car.slidewinder": 13.25},
}
const FORCED_DRIFT_LINE_USAGE := 0.0
const FORCED_DRIFT_A_M_S2 := {
	"sweeper": {"car.balanced_starter": 9.0, "car.sparrow": 9.75, "car.slidewinder": 8.25},
	"hairpin": {"car.balanced_starter": 8.25, "car.sparrow": 9.0, "car.slidewinder": 7.5},
}

const SUMMARY_SCHEMA := "roadstorm.m17_hairpin_sustained_run.summary.v1"

var _holder: Node3D = null
var _case_results: Array = []
var _total_checks := 0
var _total_failures := 0


class SustainedCase extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual, expected, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append(
				"%s (got %s expected %s)" % [message, str(actual), str(expected)]
			)

	func close(
		actual: float, expected: float, tolerance: float, message: String
	) -> void:
		checks += 1
		if is_nan(actual) or is_inf(actual) or absf(actual - expected) > tolerance:
			failures.append(
				"%s (got %s expected %s tol %s)"
					% [message, str(actual), str(expected), str(tolerance)]
			)

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(true),
		}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_holder = Node3D.new()
	_holder.name = "HairpinSustainedRunHolder"
	add_child(_holder)
	await get_tree().process_frame
	await _run()
	get_tree().quit(0 if _total_failures == 0 else 1)


# --- Orchestration ---------------------------------------------------------


func _run() -> void:
	var identity_case := SustainedCase.new()
	identity_case.name = "authored_hairpin_and_product_coefficients"
	var prepared := await _case_identity(identity_case)
	_record_case(identity_case)
	if prepared.is_empty():
		_finish_summary()
		return

	var drift_case := SustainedCase.new()
	drift_case.name = "sustained_drift_physical_run"
	var drift_run := await _run_line(drift_case, "drift", prepared, true)

	var grip_case := SustainedCase.new()
	grip_case.name = "grip_line_comparison"
	var grip_run := await _run_line(grip_case, "grip", prepared, false)

	_compare_lines(drift_case, drift_run, grip_run)
	_record_case(drift_case)
	_record_case(grip_case)

	var repeat_case := SustainedCase.new()
	repeat_case.name = "drift_repeat_agreement"
	var repeat_run := await _run_line(repeat_case, "drift_repeat", prepared, true)
	_check_repeat(repeat_case, drift_run, repeat_run)
	_record_case(repeat_case)

	var control_case := SustainedCase.new()
	control_case.name = "no_handbrake_controls"
	await _case_no_handbrake_controls(control_case)
	_record_case(control_case)
	_finish_summary()


func _record_case(c: SustainedCase) -> void:
	var result: Dictionary = c.result()
	_case_results.append(result)
	_total_checks += int(result["checks"])
	_total_failures += int(result["checks_failed"])
	print(
		"M17_HAIRPIN_SUSTAINED_CASE ",
		JSON.stringify({
			"case": result["case"],
			"checks": result["checks"],
			"checks_failed": result["checks_failed"],
			"pass": result["pass"],
		})
	)


func _finish_summary() -> void:
	var failed_cases := 0
	for result in _case_results:
		if not bool(result["pass"]):
			failed_cases += 1
	var summary := {
		"schema": SUMMARY_SCHEMA,
		"status": "provisional_physical_evidence_not_acceptance",
		"scope": (
			"one real DriveLab car through the authored HandlingLab hairpin bay "
			+ "with the committed product drift coefficients and DriftPhaseModel; "
			+ "drift, drift repeat and grip lines, plus no-handbrake controls and "
			+ "forced-drift twins for the three starters on the sweeper and hairpin bays"
		),
		"car": "car.balanced_starter",
		"bay_id": HAIRPIN_BAY_ID,
		"entry_speed_m_s": ENTRY_SPEED_M_S,
		"backend": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"engine_version": Engine.get_version_info(),
		"tick_budget_per_line": RUN_TICK_BUDGET,
		"cases": _case_results.size(),
		"cases_passed": _case_results.size() - failed_cases,
		"checks": _total_checks,
		"checks_failed": _total_failures,
		"pass": failed_cases == 0,
		"case_results": _json_safe(_case_results),
	}
	print("M17_HAIRPIN_SUSTAINED_RUN ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", _total_checks, " CHECKS_FAILED=", _total_failures)


# --- Case 1: authored identity and product coefficients --------------------


func _case_identity(c: SustainedCase) -> Dictionary:
	var built: Dictionary = SourceScript.build()
	c.check(bool(built.get("ok", false)), "identity.hairpin_source_built")
	if not bool(built.get("ok", false)):
		c.measurements["hairpin_source_error"] = String(built.get("error", ""))
		return {}
	var path = built["path"]
	var source_summary: Dictionary = built["summary"]
	c.equal(String(source_summary.get("bay_id", "")), HAIRPIN_BAY_ID, "identity.bay_id")
	c.equal(
		String(source_summary.get("fixture_id", "")),
		SourceScript.EXPECTED_FIXTURE_ID,
		"identity.fixture_id"
	)
	c.equal(
		int(source_summary.get("sample_count", -1)),
		SourceScript.EXPECTED_UNIQUE_SAMPLE_COUNT,
		"identity.unique_sample_count"
	)
	c.close(
		float(source_summary.get("length_m", NAN)),
		SourceScript.EXPECTED_TOTAL_LENGTH_M,
		1e-4,
		"identity.path_length"
	)
	c.close(
		float(source_summary.get("target_speed_m_s", NAN)),
		SourceScript.PROVISIONAL_TARGET_SPEED_M_S,
		0.0,
		"identity.provisional_target_speed"
	)
	c.check(
		String(source_summary.get("target_speed_provenance", "")).contains(
			"not_measured_or_tuned"
		),
		"identity.target_speed_marked_provisional"
	)
	var nearest_refusal: Dictionary = SourceScript.resolve_progress_by_nearest_point(Vector2.ZERO)
	c.check(not bool(nearest_refusal.get("ok", true)), "identity.nearest_point_route_lookup_refused")
	c.check(
		String(nearest_refusal.get("error", "")).contains("prohibited"),
		"identity.nearest_point_refusal_explains_parallel_legs"
	)
	c.check(
		SourceScript.progress_policy().contains("nearest_point_route_lookup_prohibited"),
		"identity.progress_policy_is_ordered_only"
	)
	c.measurements["path_station_first_m"] = float(path.first_s_m())
	c.measurements["path_station_last_m"] = float(path.last_s_m())
	c.measurements["path_sample_count"] = int(path.samples.size())
	c.measurements["corner_entry_station_m"] = SourceScript.EXPECTED_APPROACH_LENGTH_M
	c.measurements["corner_exit_station_m"] = (
		SourceScript.EXPECTED_APPROACH_LENGTH_M + SourceScript.EXPECTED_ARC_LENGTH_M
	)

	# Product coefficients: map the balanced starter recipe through the
	# committed mapper and assert the exact authored drift values survive.
	if not FileAccess.file_exists(CAR_RECIPE_PATH):
		c.check(false, "identity.car_recipe_present")
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CAR_RECIPE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		c.check(false, "identity.car_recipe_parses")
		return {}
	var recipe: Dictionary = parsed
	var mapped = HandlingMapperScript.map_handling(recipe)
	c.check(bool(mapped.ok), "identity.handling_mapper_accepts_recipe")
	if not mapped.ok:
		c.measurements["mapper_diagnostics"] = mapped.diagnostics.duplicate(true)
		return {}
	var handling = mapped.handling
	var recipe_handling: Dictionary = recipe["handling"]
	var recipe_yaw_gain: Dictionary = recipe_handling["yaw_gain"]
	var recipe_lateral_damping: Dictionary = recipe_handling["lateral_damping"]
	var authored_yaw_gain_grip := float(recipe_yaw_gain["grip"])
	var authored_yaw_gain_drift := float(recipe_yaw_gain["drift"])
	var authored_lateral_grip := float(recipe_lateral_damping["grip_per_s"])
	var authored_lateral_drift := float(recipe_lateral_damping["drift_per_s"])
	c.close(
		float(handling.yaw_gain_grip), authored_yaw_gain_grip, 0.0,
		"identity.recipe_yaw_gain_grip_exact"
	)
	c.close(
		float(handling.yaw_gain_drift), authored_yaw_gain_drift, 0.0,
		"identity.recipe_yaw_gain_drift_exact"
	)
	c.close(
		float(handling.lateral_damping_grip_per_s), authored_lateral_grip, 0.0,
		"identity.recipe_lateral_damping_grip_exact"
	)
	c.close(
		float(handling.lateral_damping_drift_per_s), authored_lateral_drift, 0.0,
		"identity.recipe_lateral_damping_drift_exact"
	)
	c.close(
		float(handling.max_yaw_rate_rad_s),
		float(recipe_handling["max_yaw_rate_rad_s"]),
		0.0,
		"identity.recipe_max_yaw_rate_exact"
	)

	# The Practice projection (DriveLab.apply_selected_car): every motor field
	# of the typed handling, including the J07 friction group, plus the stock
	# top speed as surge cap.
	var tuning = RecipeTuningScript.from_handling(handling)
	c.check(tuning != null and tuning.is_valid(), "identity.motor_tuning_valid")
	if tuning == null or not tuning.is_valid():
		return {}
	var top_speed_m_s := float(recipe["engine"]["top_speed_kmh"]) / 3.6
	tuning.surge_speed_cap_m_s = top_speed_m_s
	var projected: Dictionary = handling.to_motor_tuning_fields()
	projected.erase("acceleration_curve")
	for field in projected:
		c.close(
			float(tuning.get(field)), float(projected[field]), 0.0,
			"identity.motor_%s_matches_handling" % field
		)
	c.close(
		float(tuning.yaw_gain_grip), authored_yaw_gain_grip, 0.0,
		"identity.motor_yaw_gain_grip_matches_recipe"
	)
	c.close(
		float(tuning.yaw_gain_drift), authored_yaw_gain_drift, 0.0,
		"identity.motor_yaw_gain_drift_matches_recipe"
	)
	c.close(
		float(tuning.lateral_damping_grip_per_s), authored_lateral_grip, 0.0,
		"identity.motor_lateral_damping_grip_matches_recipe"
	)
	c.close(
		float(tuning.lateral_damping_drift_per_s), authored_lateral_drift, 0.0,
		"identity.motor_lateral_damping_drift_matches_recipe"
	)
	var recipe_friction: Dictionary = recipe_handling["lateral_grip"]
	c.close(
		float(tuning.lateral_accel_grip_m_s2), float(recipe_friction["grip_m_s2"]), 0.0,
		"identity.motor_lateral_accel_grip_matches_recipe"
	)
	c.close(
		float(tuning.lateral_accel_drift_m_s2), float(recipe_friction["drift_m_s2"]), 0.0,
		"identity.motor_lateral_accel_drift_matches_recipe"
	)
	c.check(tuning.has_lateral_limits(), "identity.motor_friction_model_active")

	# The drift line: the committed J39 controller on the J39 hairpin track,
	# which samples the same authored fixture at 1 m in the bay's frame.
	var built_track: Dictionary = TrackFactoryScript.build(HAIRPIN_BAY_ID)
	c.check(bool(built_track.get("ok", false)), "identity.drift_track_built")
	if not bool(built_track.get("ok", false)):
		return {}
	var track = built_track["track"]
	var track_origin: Vector2 = TrackFactoryScript.drive_lab_origin(HAIRPIN_BAY_ID)
	c.close(
		track_origin.distance_to(AdapterScript.world_vector_to_road(SourceScript.EXPECTED_ORIGIN)),
		0.0, 1e-9, "identity.drift_track_origin_is_hairpin_spawn"
	)
	c.close(
		float(track.finish_s_m), SourceScript.EXPECTED_TOTAL_LENGTH_M, 1e-3,
		"identity.drift_track_length_matches_path"
	)
	c.equal(int(track.corners.size()), 1, "identity.drift_track_has_one_corner")
	var line = LineScript.new()
	line.build(track, DRIFT_LINE_USAGE)
	c.equal(
		String(ControllerScript.VERSION), DRIFT_CONTROLLER_VERSION,
		"identity.drift_controller_version"
	)
	c.check(
		ControllerScript.TARGET_SLIP_DEG >= SLIP_BAND_MIN_DEG
			and ControllerScript.TARGET_SLIP_DEG <= SLIP_BAND_MAX_DEG,
		"identity.drift_controller_slip_target_inside_useful_band"
	)

	c.measurements["car_id"] = String(recipe.get("car_id", ""))
	c.measurements["display_name"] = String(recipe.get("display_name", ""))
	c.measurements["recipe_revision"] = String(recipe.get("revision", ""))
	c.measurements["coefficients"] = {
		"yaw_gain_grip": authored_yaw_gain_grip,
		"yaw_gain_drift": authored_yaw_gain_drift,
		"lateral_damping_grip_per_s": authored_lateral_grip,
		"lateral_damping_drift_per_s": authored_lateral_drift,
		"max_yaw_rate_rad_s": float(handling.max_yaw_rate_rad_s),
	}
	c.measurements["friction"] = {
		"lateral_accel_grip_m_s2": float(tuning.lateral_accel_grip_m_s2),
		"lateral_accel_drift_m_s2": float(tuning.lateral_accel_drift_m_s2),
		"understeer_scrub_m_s2": float(tuning.understeer_scrub_m_s2),
		"drift_rotation_base": float(tuning.drift_rotation_base),
		"stability_slip_ceiling_deg": float(tuning.stability_slip_ceiling_deg),
		"surge_speed_cap_m_s": float(tuning.surge_speed_cap_m_s),
	}
	c.measurements["drift_controller"] = {
		"version": DRIFT_CONTROLLER_VERSION,
		"line_usage": DRIFT_LINE_USAGE,
		"profile_a_m_s2": DRIFT_PROFILE_A_M_S2,
		"target_slip_deg": ControllerScript.TARGET_SLIP_DEG,
	}
	return {
		"path": path, "tuning": tuning, "track": track, "line": line,
		"track_origin": track_origin,
	}


# --- Cases 2 and 3: the two matched physical lines -------------------------


func _run_line(
	c: SustainedCase, label: String, prepared: Dictionary, drift_enabled: bool
) -> Dictionary:
	var out := {
		"label": label,
		"drift_enabled": drift_enabled,
		"completed": false,
		"ticks": 0,
		"trace": [],
		"stop_reason": "",
		"lab_failed": false,
		"lab_halted": false,
		"failure_reason": "",
		"halt_reason": "",
	}
	var path = prepared["path"]
	var tuning = prepared["tuning"]
	var controller = null
	var track_origin: Vector2 = prepared["track_origin"]
	if drift_enabled:
		controller = ControllerScript.new()
		controller.setup(
			ControllerScript.Style.DRIFT, prepared["track"], prepared["line"],
			DRIFT_PROFILE_A_M_S2
		)
	out["schedule"] = "j39_drift_controller" if drift_enabled else "calibration_driver"

	var packed: PackedScene = load(DRIVE_LAB_SCENE_PATH)
	c.check(packed != null, label + ".drive_lab_scene_loaded")
	if packed == null:
		return out
	var lab = packed.instantiate()
	c.check(lab != null, label + ".drive_lab_scene_instantiated")
	if lab == null:
		return out
	var configured: bool = lab.configure(tuning, lab.make_laboratory_config(), [])
	c.check(configured, label + ".product_tuning_configuration_accepted")
	if not configured:
		lab.free()
		return out
	_holder.add_child(lab)
	await _settle()
	lab.set_auto_tick(false)
	c.check(not lab.is_auto_tick(), label + ".auto_tick_disabled")
	c.check(not lab.failed, label + ".laboratory_not_failed_after_settle")
	c.check(not lab.halted, label + ".laboratory_not_halted_after_settle")
	c.equal(int(lab.steps_called), 0, label + ".settle_made_no_adapter_calls")
	if lab.failed or lab.halted or lab.state == null or not lab.state.is_finite():
		c.check(false, label + ".initial_committed_state_finite")
		await _teardown(lab)
		return out

	if not _place_at_hairpin_start(lab):
		c.check(false, label + ".placed_on_authored_hairpin_start")
		await _teardown(lab)
		return out

	var initial_speed := float(lab.state.speed_m_s())
	c.close(
		initial_speed, ENTRY_SPEED_M_S, 1e-6,
		label + ".initial_speed_is_authored_entry"
	)
	c.measurements["initial_speed_m_s"] = initial_speed
	out["initial_speed_m_s"] = initial_speed

	var start_ground := _ray_ground(lab.body, lab.body.global_transform.origin + Vector3.UP * 2.0)
	c.equal(String(start_ground.get("bay_id", "")), HAIRPIN_BAY_ID, label + ".start_ground_is_hairpin")

	var driver_tuning := DriverScript.Tuning.make()
	c.check(driver_tuning != null and driver_tuning.is_valid(), label + ".driver_tuning_valid")

	var corner_entry := float(SourceScript.EXPECTED_APPROACH_LENGTH_M)
	var corner_exit := float(
		SourceScript.EXPECTED_APPROACH_LENGTH_M + SourceScript.EXPECTED_ARC_LENGTH_M
	)
	var finish := float(path.last_s_m())
	var station := 0.0
	var previous_heading: float = lab.state.heading_rad
	var ticks := 0
	var accepted_decisions := 0
	var physical_commits := 0
	var finite_states := 0
	var validated_stations := 0
	var exclusivity_violations := 0
	var normalization_violations := 0
	var step_count_mismatches := 0
	var grounded_ticks := 0
	var contact_ticks := 0
	var wall_contact_ticks := 0
	var max_abs_lateral := 0.0
	var max_nearest := 0.0
	var min_station_delta := INF
	var min_speed := INF
	var max_speed := 0.0
	var entry_checkpoint := {}
	var exit_checkpoint := {}
	var apex_record := {}
	var grip_restored_tick := -1
	var recovery_onset_tick := -1
	var stop_reason := "budget_exhausted"
	var trace: Array = []
	var start_ms := Time.get_ticks_msec()
	var end_ms := start_ms

	for _tick in range(RUN_TICK_BUDGET):
		end_ms = Time.get_ticks_msec()
		if lab.failed or lab.halted:
			c.check(false, label + ".laboratory_alive_at_tick_%d" % ticks)
			stop_reason = "laboratory_stopped"
			break
		var state = lab.state
		if state == null or not state.is_finite():
			c.check(false, label + ".finite_committed_input_state_tick_%d" % ticks)
			stop_reason = "nonfinite_input_state"
			break

		var before := _ordered_station(path, state.position_m, station)
		var before_station := float(before["station_m"])
		var before_lateral := float(before["lateral_error_m"])
		var before_distance := float(before["distance_m"])
		if not (
			is_finite(before_station)
			and is_finite(before_lateral)
			and is_finite(before_distance)
			and before_distance <= ROAD_HALF_WIDTH_M + PATH_PROBE_TOLERANCE_M
		):
			c.check(false, label + ".validated_hairpin_station_tick_%d" % ticks)
			stop_reason = "off_path_before_tick"
			break
		validated_stations += 1

		var decision: DriverScript.Decision = DriverScript.decide(
			state, path, before_station, driver_tuning
		)
		if not decision.accepted or decision.command == null:
			c.check(false, label + ".decision_accepted_tick_%d" % ticks)
			stop_reason = "driver_refused"
			break
		accepted_decisions += 1
		var command = decision.command
		if drift_enabled and controller != null:
			# The controller works in the J39 track frame, the bay frame
			# translated to the hairpin spawn.
			var local_state = state.copy()
			local_state.position_m -= track_origin
			var scheduled = controller.decide(
				local_state, before_station, int(lab.drift_phase), ticks
			)
			if scheduled == null:
				c.check(false, label + ".drift_schedule_command_tick_%d" % ticks)
				stop_reason = "drift_schedule_refused"
				break
			command = scheduled
		if not command.is_normalized():
			normalization_violations += 1
		if command.throttle > 0.0 and command.brake > 0.0:
			exclusivity_violations += 1

		var steps_before := int(lab.steps_called)
		var commits_before := int(lab.ticks_committed)
		var result: AdapterScript.Result = lab.step_once(command)
		if result == null:
			c.check(false, label + ".physical_result_present_tick_%d" % ticks)
			stop_reason = "missing_physical_result"
			break
		if int(result.status) != int(AdapterScript.Status.COMMITTED):
			c.check(false, label + ".physical_commit_tick_%d" % ticks)
			stop_reason = "physical_refusal"
			break
		physical_commits += 1
		if int(lab.steps_called) != steps_before + 1:
			step_count_mismatches += 1
		if int(lab.ticks_committed) != commits_before + 1:
			step_count_mismatches += 1

		var post = lab.state
		if post == null or not post.is_finite():
			c.check(false, label + ".finite_committed_output_state_tick_%d" % ticks)
			stop_reason = "nonfinite_output_state"
			break
		finite_states += 1
		ticks += 1

		var after := _ordered_station(path, post.position_m, before_station)
		var after_station := float(after["station_m"])
		var after_lateral := float(after["lateral_error_m"])
		var after_distance := float(after["distance_m"])
		if not (is_finite(after_station) and is_finite(after_lateral) and is_finite(after_distance)):
			c.check(false, label + ".finite_station_projection_tick_%d" % ticks)
			stop_reason = "nonfinite_station_projection"
			break
		station = after_station
		min_station_delta = minf(min_station_delta, after_station - before_station)
		max_abs_lateral = maxf(max_abs_lateral, absf(after_lateral))
		max_nearest = maxf(max_nearest, after_distance)
		min_speed = minf(min_speed, post.speed_m_s())
		max_speed = maxf(max_speed, post.speed_m_s())
		if post.grounded:
			grounded_ticks += 1
		if result.contact:
			contact_ticks += 1
		if result.wall_contact:
			wall_contact_ticks += 1

		var yaw_rate := _wrapped_angle_rad(post.heading_rad - previous_heading) * 60.0
		previous_heading = post.heading_rad

		var ground := _ray_ground(lab.body, lab.body.global_transform.origin + Vector3.UP * 2.0)
		var drift_entry: Dictionary = {}
		if lab.drift_log.size() > 0:
			drift_entry = lab.drift_log.back()
		var world: Vector3 = lab.body.global_transform.origin
		trace.append({
			"tick": ticks - 1,
			"station_m": after_station,
			"speed_m_s": post.speed_m_s(),
			"forward_speed_m_s": post.forward_speed_m_s(),
			"slip_deg": post.slip_deg(),
			"drift_phase": int(drift_entry.get("phase", DriftPhaseModelScript.Phase.GRIP)),
			"drift_phase_name": String(drift_entry.get("phase_name", "GRIP")),
			"drift_blend": float(drift_entry.get("blend", 0.0)),
			"stability_factor": float(drift_entry.get("stability_factor", 1.0)),
			"drift_event": int(drift_entry.get("event", DriftPhaseModelScript.Event.NONE)),
			"drift_event_name": String(drift_entry.get("event_name", "NONE")),
			"yaw_rate_rad_s": yaw_rate,
			"grounded": post.grounded,
			"contact": result.contact,
			"wall_contact": result.wall_contact,
			"ground_bay_id": String(ground.get("bay_id", "")),
			"ground_collision_role": String(ground.get("collision_role", "")),
			"lateral_error_m": after_lateral,
			"nearest_distance_m": after_distance,
			"position_x_m": post.position_m.x,
			"position_y_m": post.position_m.y,
			"world_x_m": world.x,
			"world_z_m": world.z,
			"heading_rad": post.heading_rad,
			"steer": command.steer,
			"throttle": command.throttle,
			"brake": command.brake,
			"handbrake": command.handbrake,
			"gear_index": int(post.gear_index),
		})

		if entry_checkpoint.is_empty() and after_station >= corner_entry:
			entry_checkpoint = _checkpoint(ticks, before_station, after_station, post)
		if exit_checkpoint.is_empty() and after_station >= corner_exit:
			exit_checkpoint = _checkpoint(ticks, before_station, after_station, post)
		if recovery_onset_tick < 0 and int(lab.drift_phase) == DriftPhaseModelScript.Phase.RECOVERY:
			recovery_onset_tick = ticks
		if grip_restored_tick < 0 and int(drift_entry.get("event", DriftPhaseModelScript.Event.NONE)) == DriftPhaseModelScript.Event.GRIP_RESTORED:
			grip_restored_tick = ticks
		if (
			not entry_checkpoint.is_empty()
			and exit_checkpoint.is_empty()
			and (apex_record.is_empty() or post.speed_m_s() < float(apex_record["speed_m_s"]))
		):
			apex_record = {
				"tick": ticks - 1,
				"station_m": after_station,
				"speed_m_s": post.speed_m_s(),
				"forward_speed_m_s": post.forward_speed_m_s(),
				"slip_deg": post.slip_deg(),
			}

		await get_tree().physics_frame
		if after_station >= finish - FINISH_STOP_MARGIN_M:
			stop_reason = "finish_reached"
			break

	await get_tree().physics_frame
	var final_ground := _ray_ground(lab.body, lab.body.global_transform.origin + Vector3.UP * 2.0)

	# Structural gates shared by both lines.
	c.equal(accepted_decisions, ticks, label + ".every_recorded_tick_had_one_accepted_decision")
	c.equal(physical_commits, ticks, label + ".every_recorded_tick_physically_committed")
	c.equal(finite_states, ticks, label + ".all_committed_states_finite")
	c.equal(validated_stations, ticks, label + ".all_stations_externally_validated")
	c.equal(exclusivity_violations, 0, label + ".throttle_brake_mutually_exclusive")
	c.equal(normalization_violations, 0, label + ".commands_normalized")
	c.equal(step_count_mismatches, 0, label + ".exactly_one_adapter_step_and_commit_per_tick")
	c.equal(int(lab.steps_called), ticks, label + ".adapter_steps_equal_recorded_ticks")
	c.equal(int(lab.ticks_committed), ticks, label + ".committed_ticks_equal_recorded_ticks")
	c.equal(grounded_ticks, ticks, label + ".grounded_on_every_tick")
	c.equal(contact_ticks, 0, label + ".no_contacts")
	c.equal(wall_contact_ticks, 0, label + ".no_wall_contacts")
	c.check(max_abs_lateral <= ROAD_HALF_WIDTH_M, label + ".lateral_error_within_road_half_width")
	c.check(
		max_nearest <= ROAD_HALF_WIDTH_M + PATH_PROBE_TOLERANCE_M,
		label + ".nearest_distance_within_road"
	)
	c.check(
		min_station_delta >= -STATION_MONOTONIC_TOLERANCE_M,
		label + ".external_station_monotonic"
	)
	c.check(not entry_checkpoint.is_empty(), label + ".corner_entry_crossed")
	c.check(not exit_checkpoint.is_empty(), label + ".corner_exit_crossed")
	c.equal(stop_reason, "finish_reached", label + ".reached_authored_finish_runoff")
	c.equal(String(final_ground.get("bay_id", "")), HAIRPIN_BAY_ID, label + ".final_ground_is_hairpin")
	c.check(not lab.failed, label + ".laboratory_not_failed_after_run")
	c.check(not lab.halted, label + ".laboratory_not_halted_after_run")

	var phase_counts := _phase_counts(lab)
	var drift_stats := _summarize_drift(lab)
	c.measurements["phase_tick_counts"] = phase_counts.duplicate(true)
	c.measurements["drift_stats"] = drift_stats.duplicate(true)
	c.measurements["entry_checkpoint"] = entry_checkpoint.duplicate(true)
	c.measurements["exit_checkpoint"] = exit_checkpoint.duplicate(true)
	c.measurements["apex"] = apex_record.duplicate(true)
	c.measurements["recovery_onset_tick"] = recovery_onset_tick
	c.measurements["grip_restored_tick"] = grip_restored_tick
	c.measurements["max_abs_lateral_error_m"] = max_abs_lateral
	c.measurements["max_nearest_distance_m"] = max_nearest
	c.measurements["min_station_delta_m"] = 0.0 if min_station_delta == INF else min_station_delta
	c.measurements["min_speed_m_s"] = 0.0 if min_speed == INF else min_speed
	c.measurements["max_speed_m_s"] = max_speed
	c.measurements["grounded_ticks"] = grounded_ticks
	c.measurements["contact_ticks"] = contact_ticks
	c.measurements["wall_contact_ticks"] = wall_contact_ticks
	c.measurements["logical_drive_time_s"] = float(ticks) / 60.0
	c.measurements["wall_drive_time_s"] = float(end_ms - start_ms) / 1000.0
	c.measurements["steps_called"] = int(lab.steps_called)
	c.measurements["ticks_committed"] = int(lab.ticks_committed)
	c.measurements["drift_refusals"] = int(lab.drift_refusals)
	c.measurements["final_phase"] = int(lab.drift_phase)
	c.measurements["final_phase_name"] = String(lab.get_drift_telemetry()["phase_name"])
	c.measurements["final_drift_blend"] = float(lab.drift_blend)
	c.measurements["final_slip_deg"] = float(lab.state.slip_deg())

	if drift_enabled:
		_check_drift_line(c, label, drift_stats, entry_checkpoint, exit_checkpoint, apex_record)
	else:
		_check_grip_line(c, label, drift_stats)

	out["completed"] = stop_reason == "finish_reached" \
		and accepted_decisions == ticks \
		and physical_commits == ticks \
		and finite_states == ticks \
		and validated_stations == ticks \
		and exclusivity_violations == 0 \
		and normalization_violations == 0 \
		and step_count_mismatches == 0 \
		and grounded_ticks == ticks \
		and contact_ticks == 0 \
		and wall_contact_ticks == 0 \
		and max_abs_lateral <= ROAD_HALF_WIDTH_M \
		and max_nearest <= ROAD_HALF_WIDTH_M + PATH_PROBE_TOLERANCE_M \
		and min_station_delta >= -STATION_MONOTONIC_TOLERANCE_M \
		and not entry_checkpoint.is_empty() \
		and not exit_checkpoint.is_empty() \
		and not lab.failed \
		and not lab.halted
	out["stop_reason"] = stop_reason
	out["ticks"] = ticks
	out["trace"] = trace
	out["phase_counts"] = phase_counts
	out["drift_stats"] = drift_stats
	out["entry_checkpoint"] = entry_checkpoint
	out["exit_checkpoint"] = exit_checkpoint
	out["apex"] = apex_record
	out["min_speed_m_s"] = 0.0 if min_speed == INF else min_speed
	out["max_speed_m_s"] = max_speed
	out["contact_ticks"] = contact_ticks
	out["wall_contact_ticks"] = wall_contact_ticks
	out["max_abs_lateral_error_m"] = max_abs_lateral
	out["max_nearest_distance_m"] = max_nearest
	out["final_station_m"] = station
	out["final_speed_m_s"] = lab.state.speed_m_s() if lab.state != null else NAN
	out["logical_drive_time_s"] = float(ticks) / 60.0
	out["lab_failed"] = bool(lab.failed)
	out["lab_halted"] = bool(lab.halted)
	out["failure_reason"] = String(lab.failure_reason)
	out["halt_reason"] = String(lab.halt_reason)
	c.measurements["trace"] = trace.duplicate(true)
	c.measurements["line"] = label
	await _teardown(lab)
	return out


func _check_drift_line(
	c: SustainedCase,
	label: String,
	stats: Dictionary,
	entry_checkpoint: Dictionary,
	exit_checkpoint: Dictionary,
	apex_record: Dictionary
) -> void:
	c.equal(
		int(stats["entry_event"]), DriftPhaseModelScript.Event.DRIFT_ENTRY_HANDBRAKE,
		label + ".drift_entry_was_handbrake"
	)
	c.check(entry_checkpoint.has("speed_m_s"), label + ".entry_checkpoint_recorded")
	c.check(exit_checkpoint.has("speed_m_s"), label + ".exit_checkpoint_recorded")
	c.check(apex_record.has("speed_m_s"), label + ".apex_minimum_recorded")
	c.check(bool(stats["sustained_reached"]), label + ".sustained_drift_reached")
	c.check(
		int(stats["sustained_ticks"]) >= MIN_SUSTAINED_TICKS,
		label + ".sustained_at_least_half_second"
	)
	c.check(
		int(stats["sustained_useful_slip_ticks"]) >= MIN_SUSTAINED_TICKS,
		label + ".useful_slip_at_least_half_second"
	)
	var sustained_ticks := int(stats["sustained_ticks"])
	var useful_fraction := (
		float(stats["sustained_useful_slip_ticks"]) / float(sustained_ticks)
		if sustained_ticks > 0 else 0.0
	)
	c.check(
		useful_fraction >= MIN_SUSTAINED_BAND_FRACTION,
		label + ".sustained_slip_stays_in_useful_band"
	)
	c.check(
		is_finite(float(stats["sustained_abs_slip_median_deg"]))
		and float(stats["sustained_abs_slip_median_deg"]) >= SLIP_BAND_MIN_DEG
		and float(stats["sustained_abs_slip_median_deg"]) <= SLIP_BAND_MAX_DEG,
		label + ".median_sustained_slip_in_useful_band"
	)
	c.check(
		is_finite(float(stats["peak_abs_slip_deg"])) and float(stats["peak_abs_slip_deg"]) > 0.0,
		label + ".peak_sustained_slip_positive"
	)
	c.check(
		float(stats["peak_blend"]) >= MIN_SUSTAINED_PEAK_BLEND,
		label + ".peak_blend_full_at_sustained"
	)
	c.check(bool(stats["grip_restored"]), label + ".grip_restored_after_drift")
	c.equal(
		int(stats["final_phase"]), DriftPhaseModelScript.Phase.GRIP,
		label + ".final_phase_is_grip"
	)
	c.close(
		absf(float(stats["final_slip_deg"])), 0.0, 10.0,
		label + ".final_slip_realigned_after_recovery"
	)
	var entry_speed := float(entry_checkpoint.get("speed_m_s", 0.0))
	var exit_speed := float(exit_checkpoint.get("speed_m_s", 0.0))
	c.check(
		is_finite(entry_speed) and entry_speed > 0.0,
		label + ".entry_speed_positive"
	)
	c.check(
		is_finite(exit_speed) and exit_speed >= MIN_EXIT_SPEED_FRACTION * entry_speed,
		label + ".exit_speed_retained"
	)
	c.equal(int(stats["refusals"]), 0, label + ".no_drift_refusals")
	c.measurements["entry_speed_m_s"] = entry_speed
	c.measurements["exit_speed_m_s"] = exit_speed
	c.measurements["apex_min_speed_m_s"] = float(apex_record.get("speed_m_s", NAN))
	c.measurements["peak_sustained_abs_slip_deg"] = float(stats["peak_abs_slip_deg"])
	c.measurements["median_sustained_abs_slip_deg"] = float(
		stats["sustained_abs_slip_median_deg"]
	)
	c.measurements["sustained_band_fraction"] = useful_fraction


func _check_grip_line(c: SustainedCase, label: String, stats: Dictionary) -> void:
	c.equal(
		int(stats["final_phase"]), DriftPhaseModelScript.Phase.GRIP,
		label + ".grip_line_stays_in_grip"
	)
	c.equal(int(stats["sustained_ticks"]), 0, label + ".grip_line_has_no_sustained_drift")
	c.check(float(stats["peak_blend"]) == 0.0, label + ".grip_line_peak_blend_zero")
	c.equal(
		int(stats["entry_event"]), DriftPhaseModelScript.Event.NONE,
		label + ".grip_line_has_no_drift_entry_event"
	)
	c.equal(int(stats["refusals"]), 0, label + ".grip_line_no_drift_refusals")


# --- Comparison ------------------------------------------------------------


func _compare_lines(c: SustainedCase, drift_run: Dictionary, grip_run: Dictionary) -> void:
	var drift_elapsed := float(drift_run.get("logical_drive_time_s", NAN))
	var grip_elapsed := float(grip_run.get("logical_drive_time_s", NAN))
	var drift_entry := float(drift_run.get("entry_checkpoint", {}).get("speed_m_s", NAN))
	var grip_entry := float(grip_run.get("entry_checkpoint", {}).get("speed_m_s", NAN))
	var drift_exit := float(drift_run.get("exit_checkpoint", {}).get("speed_m_s", NAN))
	var grip_exit := float(grip_run.get("exit_checkpoint", {}).get("speed_m_s", NAN))
	var elapsed_delta := drift_elapsed - grip_elapsed
	var elapsed_ratio := drift_elapsed / grip_elapsed if grip_elapsed > 0.0 else NAN
	c.check(is_finite(elapsed_delta), "comparison.elapsed_delta_finite")
	c.check(is_finite(drift_entry) and is_finite(grip_entry), "comparison.entry_speeds_finite")
	c.check(is_finite(drift_exit) and is_finite(grip_exit), "comparison.exit_speeds_finite")
	c.measurements["elapsed_time_delta_s"] = elapsed_delta
	c.measurements["elapsed_time_ratio"] = elapsed_ratio
	c.measurements["entry_speed_delta_m_s"] = drift_entry - grip_entry
	c.measurements["exit_speed_delta_m_s"] = drift_exit - grip_exit
	c.measurements["drift_elapsed_time_s"] = drift_elapsed
	c.measurements["grip_elapsed_time_s"] = grip_elapsed
	c.measurements["drift_exit_speed_m_s"] = drift_exit
	c.measurements["grip_exit_speed_m_s"] = grip_exit
	c.measurements["drift_line_stayed_on_road"] = (
		float(drift_run.get("max_abs_lateral_error_m", INF)) <= ROAD_HALF_WIDTH_M
		and int(drift_run.get("wall_contact_ticks", -1)) == 0
	)
	c.measurements["grip_line_stayed_on_road"] = (
		float(grip_run.get("max_abs_lateral_error_m", INF)) <= ROAD_HALF_WIDTH_M
		and int(grip_run.get("wall_contact_ticks", -1)) == 0
	)


# --- Repeat agreement ------------------------------------------------------


## The drift line run a second time in the same process must commit the same
## per-tick trace (the retired handling comparison's repeat check, here exact).
func _check_repeat(c: SustainedCase, first: Dictionary, second: Dictionary) -> void:
	c.check(
		bool(first.get("completed", false)) and bool(second.get("completed", false)),
		"repeat.both_drift_runs_completed"
	)
	c.equal(int(second.get("ticks", -1)), int(first.get("ticks", -2)), "repeat.same_tick_count")
	var first_digest := _trace_digest(first.get("trace", []))
	var second_digest := _trace_digest(second.get("trace", []))
	c.equal(second_digest, first_digest, "repeat.identical_committed_trace")
	c.close(
		float(second.get("logical_drive_time_s", NAN)),
		float(first.get("logical_drive_time_s", NAN)),
		1e-6,
		"repeat.elapsed_time_within_tolerance"
	)
	c.measurements.erase("trace")
	c.measurements["first_trace_sha256"] = first_digest
	c.measurements["second_trace_sha256"] = second_digest


func _trace_digest(trace: Array) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(trace))
	return context.finish().hex_encode()


# --- No-handbrake controls -------------------------------------------------


## Replaces the retired handling comparison's `DRIFT_CONTROL` cells on the
## product tuning. Each starter, installed by the Practice path
## (`DriveLab.apply_selected_car`), drives the J39 sweeper and hairpin with the
## committed J39 grip controller and no handbrake. The control holds when the
## run is clean and the drift model never leaves GRIP: no entry event, no ENTRY
## or SUSTAINED tick, peak blend exactly zero, final phase GRIP, no refusal.
## A forced twin drives the same car, fixture and start with the committed J39
## drift controller (one handbrake tap with full steer into the corner, then a
## held drift); it must enter, sustain at least half a second at full blend and
## recover, and the same predicate must reject it, so a control cannot pass
## because it measures nothing.
func _case_no_handbrake_controls(c: SustainedCase) -> void:
	var loaded: Dictionary = CarSetupScript.load_cars()
	c.check(bool(loaded.get("ok", false)), "controls.starter_projections_loaded")
	if not bool(loaded.get("ok", false)):
		c.measurements["car_setup_error"] = String(loaded.get("error", ""))
		return
	var cars: Dictionary = loaded["cars"]
	var runs := {}
	for fixture_id in CONTROL_FIXTURES:
		var built: Dictionary = TrackFactoryScript.build(fixture_id)
		c.check(bool(built.get("ok", false)), "controls.%s.track_built" % fixture_id)
		if not bool(built.get("ok", false)):
			continue
		var track = built["track"]
		c.equal(int(track.corners.size()), 1, "controls.%s.track_has_one_corner" % fixture_id)
		var grip_line = LineScript.new()
		grip_line.build(track, CONTROL_GRIP_LINE_USAGE)
		var drift_line = LineScript.new()
		drift_line.build(track, FORCED_DRIFT_LINE_USAGE)
		for car_id in CarSetupScript.CAR_ORDER:
			var grip_a := float(CONTROL_GRIP_A_M_S2[fixture_id][car_id])
			var drift_a := float(FORCED_DRIFT_A_M_S2[fixture_id][car_id])
			var stock = cars[car_id]["stock"]
			var prefix := "controls.%s.%s." % [fixture_id, car_id]
			var control := await _run_control(
				c, prefix + "control.", fixture_id, car_id, stock, track,
				grip_line, grip_a, ControllerScript.Style.GRIP
			)
			_check_control(c, prefix + "control.", control)
			var forced := await _run_control(
				c, prefix + "forced.", fixture_id, car_id, stock, track,
				drift_line, drift_a, ControllerScript.Style.DRIFT
			)
			_check_forced_twin(c, prefix + "forced.", forced)
			runs["%s.%s" % [fixture_id, car_id]] = {
				"grip_line_usage": CONTROL_GRIP_LINE_USAGE, "grip_a_m_s2": grip_a,
				"drift_line_usage": FORCED_DRIFT_LINE_USAGE, "drift_a_m_s2": drift_a,
				"control": control, "forced": forced,
			}
	c.measurements["runs"] = runs


## Control predicate shared by the control and its forced twin.
func _control_holds(run: Dictionary) -> bool:
	return (
		bool(run.get("clean", false))
		and int(run.get("entry_event", -1)) == DriftPhaseModelScript.Event.NONE
		and int(run.get("entry_ticks", -1)) == 0
		and int(run.get("sustained_ticks", -1)) == 0
		and float(run.get("peak_blend", NAN)) == 0.0
		and int(run.get("final_phase", -1)) == DriftPhaseModelScript.Phase.GRIP
		and int(run.get("refusals", -1)) == 0
	)


func _check_control(c: SustainedCase, prefix: String, run: Dictionary) -> void:
	c.equal(int(run.get("handbrake_ticks", -1)), 0, prefix + "no_handbrake_input")
	c.equal(String(run.get("stop_reason", "")), "finish_reached", prefix + "reached_authored_finish")
	c.check(bool(run.get("grounded_every_tick", false)), prefix + "grounded_every_tick")
	c.equal(int(run.get("contact_ticks", -1)), 0, prefix + "no_contacts")
	c.equal(int(run.get("wall_contact_ticks", -1)), 0, prefix + "no_wall_contacts")
	c.check(float(run.get("min_hull_margin_m", NAN)) >= 0.0, prefix + "whole_hull_on_road")
	c.equal(
		int(run.get("entry_event", -1)), DriftPhaseModelScript.Event.NONE,
		prefix + "no_drift_entry_event"
	)
	c.equal(int(run.get("entry_ticks", -1)), 0, prefix + "never_in_drift_entry")
	c.equal(int(run.get("sustained_ticks", -1)), 0, prefix + "never_sustained")
	c.check(float(run.get("peak_blend", NAN)) == 0.0, prefix + "peak_blend_zero")
	c.equal(
		int(run.get("final_phase", -1)), DriftPhaseModelScript.Phase.GRIP,
		prefix + "final_phase_grip"
	)
	c.equal(int(run.get("refusals", -1)), 0, prefix + "no_drift_refusals")
	c.check(_control_holds(run), prefix + "control_predicate_holds")


func _check_forced_twin(c: SustainedCase, prefix: String, run: Dictionary) -> void:
	c.check(int(run.get("tap_tick", -1)) >= 0, prefix + "handbrake_tap_issued")
	c.equal(int(run.get("handbrake_ticks", -1)), 1, prefix + "exactly_one_handbrake_tick")
	c.equal(
		int(run.get("entry_event", -1)), DriftPhaseModelScript.Event.DRIFT_ENTRY_HANDBRAKE,
		prefix + "entry_is_handbrake"
	)
	c.check(
		int(run.get("sustained_ticks", 0)) >= MIN_SUSTAINED_TICKS,
		prefix + "sustained_at_least_half_second"
	)
	c.check(
		float(run.get("peak_blend", 0.0)) >= MIN_SUSTAINED_PEAK_BLEND,
		prefix + "peak_blend_full_at_sustained"
	)
	c.equal(
		int(run.get("final_phase", -1)), DriftPhaseModelScript.Phase.GRIP,
		prefix + "recovered_to_grip"
	)
	c.check(not _control_holds(run), prefix + "control_predicate_rejects_forced_drift")


func _run_control(
	c: SustainedCase, prefix: String, fixture_id: String, car_id: String, stock,
	track, line, a_param: float, style: int
) -> Dictionary:
	var out := {
		"completed": false, "stop_reason": "not_started", "ticks": 0,
		"clean": false, "tap_tick": -1, "handbrake_ticks": 0,
		"entry_event": DriftPhaseModelScript.Event.NONE, "entry_ticks": 0,
		"sustained_ticks": 0, "peak_blend": 0.0,
		"final_phase": DriftPhaseModelScript.Phase.GRIP, "refusals": 0,
	}
	var packed: PackedScene = load(DRIVE_LAB_SCENE_PATH)
	var lab = packed.instantiate() if packed != null else null
	c.check(lab != null, prefix + "drive_lab_instantiated")
	if lab == null:
		return out
	var configured: bool = lab.configure(stock, lab.make_laboratory_config(), [])
	c.check(configured, prefix + "drive_lab_configured")
	if not configured:
		lab.free()
		return out
	_holder.add_child(lab)
	await _settle()
	lab.set_auto_tick(false)
	c.equal(int(lab.steps_called), 0, prefix + "settle_made_no_adapter_calls")
	# The Practice path itself installs the car; it must equal the projection
	# the J39 car setup builds (recipe, mapper, from_handling, surge cap).
	var selected: bool = lab.apply_selected_car(car_id)
	c.check(selected, prefix + "practice_selected_car_applied")
	c.check(
		selected and CarSetupScript.describe_tuning(lab.tuning) == CarSetupScript.describe_tuning(stock),
		prefix + "practice_tuning_equals_projection"
	)
	if not selected or lab.failed or lab.halted:
		await _teardown(lab)
		return out

	var origin: Vector2 = TrackFactoryScript.drive_lab_origin(fixture_id)
	var spec = FixtureRunnerScript.RunSpec.new()
	spec.track = track
	var local: CarState = FixtureRunnerScript.make_tick0_state(spec)
	var start_road: Vector2 = origin + local.position_m
	lab.state.position_m = start_road
	lab.state.heading_rad = local.heading_rad
	lab.state.velocity_m_s = local.velocity_m_s
	lab.state.grounded = true
	lab.state.reverse_engaged = false
	lab.state.reverse_hold_s = 0.0
	lab.start_position_m = start_road
	var support_y: float = lab.hull_shape.size.y * 0.5 + HULL_REST_CLEARANCE_M
	var world_start: Vector3 = AdapterScript.road_vector_to_world(start_road)
	lab.body.global_transform = Transform3D(
		AdapterScript.basis_from_heading(local.heading_rad),
		Vector3(world_start.x, support_y, world_start.z)
	)
	await get_tree().physics_frame
	var start_ground := _ray_ground(lab.body, lab.body.global_transform.origin + Vector3.UP * 2.0)
	c.equal(
		String(start_ground.get("bay_id", "")), String(TrackFactoryScript.DRIVE_LAB_BAYS[fixture_id]),
		prefix + "start_ground_is_fixture_bay"
	)

	var controller = ControllerScript.new()
	controller.setup(style, track, line, a_param)
	var station := 0.0
	var index := 0
	var ticks := 0
	var grounded_ticks := 0
	var contact_ticks := 0
	var wall_contact_ticks := 0
	var min_margin := INF
	var max_abs_lateral := 0.0
	var min_speed := INF
	var max_speed := 0.0
	var max_abs_slip := 0.0
	var assisted_brake_edges := 0
	var previous_brake := 0.0
	var stop_reason := "budget_exhausted"
	for tick in range(FixtureRunnerScript.tick_budget(spec)):
		if lab.failed or lab.halted:
			stop_reason = "laboratory_stopped"
			break
		var committed: CarState = lab.state.copy()
		committed.position_m -= origin
		var command: DriverCommand = controller.decide(committed, station, int(lab.drift_phase), tick)
		if command == null:
			stop_reason = "controller_refused"
			break
		if command.handbrake > 0.0:
			out["handbrake_ticks"] = int(out["handbrake_ticks"]) + 1
			if int(out["tap_tick"]) < 0:
				out["tap_tick"] = tick
		# Diagnostic only: Standard assist also enters on a rising brake edge
		# while steering, so a failed control can be traced to its input.
		if command.brake >= 0.5 and previous_brake < 0.5 and absf(command.steer) >= 0.5:
			assisted_brake_edges += 1
		previous_brake = command.brake
		lab.set_measurement_axis(lab.state.forward_vector(), lab.state.position_m)
		var result = lab.step_once(command)
		if result == null or int(result.status) != int(AdapterScript.Status.COMMITTED):
			stop_reason = "physical_refusal"
			break
		ticks += 1
		var post: CarState = lab.state.copy()
		post.position_m -= origin
		if not post.is_finite():
			stop_reason = "nonfinite_state"
			break
		var projected: Array = track.project(post.position_m, index)
		if not is_finite(float(projected[0])):
			stop_reason = "nonfinite_projection"
			break
		station = float(projected[0])
		var lateral := float(projected[1])
		index = int(projected[2])
		var relative := wrapf(post.heading_rad - float(track.heading_at(station)), -PI, PI)
		var extent := (
			FixtureRunnerScript.HULL_HALF_WIDTH_M * absf(cos(relative))
			+ FixtureRunnerScript.HULL_HALF_LENGTH_M * absf(sin(relative))
		)
		min_margin = minf(min_margin, float(track.half_width_at(station)) - absf(lateral) - extent)
		max_abs_lateral = maxf(max_abs_lateral, absf(lateral))
		min_speed = minf(min_speed, post.speed_m_s())
		max_speed = maxf(max_speed, post.speed_m_s())
		max_abs_slip = maxf(max_abs_slip, absf(post.slip_deg()))
		if post.grounded:
			grounded_ticks += 1
		if result.contact:
			contact_ticks += 1
		if result.wall_contact:
			wall_contact_ticks += 1
		var phase := int(lab.drift_phase)
		var event := int(lab.drift_event)
		out["peak_blend"] = maxf(float(out["peak_blend"]), float(lab.drift_blend))
		if phase == DriftPhaseModelScript.Phase.ENTRY:
			out["entry_ticks"] = int(out["entry_ticks"]) + 1
		if phase == DriftPhaseModelScript.Phase.SUSTAINED:
			out["sustained_ticks"] = int(out["sustained_ticks"]) + 1
		if (
			int(out["entry_event"]) == DriftPhaseModelScript.Event.NONE
			and (
				event == DriftPhaseModelScript.Event.DRIFT_ENTRY_HANDBRAKE
				or event == DriftPhaseModelScript.Event.DRIFT_ENTRY_ASSIST_BRAKE
			)
		):
			out["entry_event"] = event
		await get_tree().physics_frame
		if station >= float(track.finish_s_m):
			stop_reason = "finish_reached"
			break

	out["completed"] = stop_reason == "finish_reached"
	out["stop_reason"] = stop_reason
	out["ticks"] = ticks
	out["logical_drive_time_s"] = float(ticks) / 60.0
	out["grounded_every_tick"] = ticks > 0 and grounded_ticks == ticks
	out["contact_ticks"] = contact_ticks
	out["wall_contact_ticks"] = wall_contact_ticks
	out["min_hull_margin_m"] = min_margin if min_margin != INF else NAN
	out["max_abs_lateral_m"] = max_abs_lateral
	out["min_speed_m_s"] = min_speed if min_speed != INF else NAN
	out["max_speed_m_s"] = max_speed
	out["max_abs_slip_deg"] = max_abs_slip
	out["assisted_brake_edges"] = assisted_brake_edges
	out["final_phase"] = int(lab.drift_phase)
	out["refusals"] = int(lab.drift_refusals)
	out["assist_mode"] = int(lab.drift_tuning.assist_mode) if lab.drift_tuning != null else -1
	out["clean"] = (
		bool(out["completed"])
		and bool(out["grounded_every_tick"])
		and contact_ticks == 0
		and wall_contact_ticks == 0
		and min_margin >= 0.0
		and not lab.failed
		and not lab.halted
	)
	await _teardown(lab)
	return out


# --- Telemetry helpers -----------------------------------------------------


func _phase_counts(lab) -> Dictionary:
	var counts := {
		"GRIP": 0, "ENTRY": 0, "SUSTAINED": 0, "RECOVERY": 0, "AIRBORNE": 0,
	}
	for entry in lab.drift_log:
		var name := String(entry.get("phase_name", "GRIP"))
		if counts.has(name):
			counts[name] = int(counts[name]) + 1
	return counts


func _summarize_drift(lab) -> Dictionary:
	var result := {
		"sustained_reached": false,
		"sustained_ticks": 0,
		"sustained_useful_slip_ticks": 0,
		"peak_blend": 0.0,
		"peak_abs_slip_deg": 0.0,
		"sustained_abs_slip_min_deg": NAN,
		"sustained_abs_slip_median_deg": NAN,
		"sustained_abs_slip_max_deg": NAN,
		"entry_event": DriftPhaseModelScript.Event.NONE,
		"exit_event": DriftPhaseModelScript.Event.NONE,
		"grip_restored": false,
		"final_phase": int(lab.drift_phase),
		"final_slip_deg": float(lab.state.slip_deg()) if lab.state != null else NAN,
		"refusals": int(lab.drift_refusals),
	}
	var sustained_abs: Array = []
	for entry in lab.drift_log:
		var phase := int(entry.get("phase", DriftPhaseModelScript.Phase.GRIP))
		var event := int(entry.get("event", DriftPhaseModelScript.Event.NONE))
		var slip_abs := absf(float(entry.get("slip_deg", 0.0)))
		result["peak_blend"] = maxf(float(result["peak_blend"]), float(entry.get("blend", 0.0)))
		result["peak_abs_slip_deg"] = maxf(float(result["peak_abs_slip_deg"]), slip_abs)
		if phase == DriftPhaseModelScript.Phase.SUSTAINED:
			result["sustained_reached"] = true
			result["sustained_ticks"] = int(result["sustained_ticks"]) + 1
			sustained_abs.append(slip_abs)
			if slip_abs >= SLIP_BAND_MIN_DEG and slip_abs <= SLIP_BAND_MAX_DEG:
				result["sustained_useful_slip_ticks"] = int(result["sustained_useful_slip_ticks"]) + 1
		if (
			int(result["entry_event"]) == DriftPhaseModelScript.Event.NONE
			and (
				event == DriftPhaseModelScript.Event.DRIFT_ENTRY_HANDBRAKE
				or event == DriftPhaseModelScript.Event.DRIFT_ENTRY_ASSIST_BRAKE
			)
		):
			result["entry_event"] = event
		if (
			bool(result["sustained_reached"])
			and int(result["exit_event"]) == DriftPhaseModelScript.Event.NONE
			and (
				event == DriftPhaseModelScript.Event.STEERING_UNWIND_RECOVERY
				or event == DriftPhaseModelScript.Event.LOW_SPEED_RECOVERY
				or event == DriftPhaseModelScript.Event.MAJOR_IMPACT_RECOVERY
			)
		):
			result["exit_event"] = event
		if event == DriftPhaseModelScript.Event.GRIP_RESTORED:
			result["grip_restored"] = true
	if not sustained_abs.is_empty():
		var sorted := sustained_abs.duplicate()
		sorted.sort()
		result["sustained_abs_slip_min_deg"] = float(sorted[0])
		result["sustained_abs_slip_max_deg"] = float(sorted[sorted.size() - 1])
		var count := sorted.size()
		if count % 2 == 1:
			result["sustained_abs_slip_median_deg"] = float(sorted[count / 2])
		else:
			result["sustained_abs_slip_median_deg"] = (
				float(sorted[count / 2 - 1]) + float(sorted[count / 2])
			) * 0.5
	return result


# --- Physical helpers ------------------------------------------------------


func _place_at_hairpin_start(lab) -> bool:
	var handling := lab.get_node_or_null("HandlingLab") as Node3D
	if handling == null:
		return false
	var bay_node := handling.get_node_or_null("Bay_" + HAIRPIN_BAY_ID) as Node3D
	if bay_node == null:
		return false
	var marker := bay_node.get_node_or_null("Spawn_" + HAIRPIN_BAY_ID) as Marker3D
	if marker == null:
		return false
	var spawn_world: Vector3 = marker.global_position
	if spawn_world.distance_to(SourceScript.EXPECTED_ORIGIN) > 1e-6:
		return false
	var builder_yaw := deg_to_rad(float(marker.get_meta("heading_deg")))
	var heading := DriveLabScript.builder_heading_to_state(builder_yaw)
	var support_y: float = lab.hull_shape.size.y * 0.5 + HULL_REST_CLEARANCE_M
	lab.state.position_m = AdapterScript.world_vector_to_road(spawn_world)
	lab.state.heading_rad = heading
	lab.state.velocity_m_s = lab.state.forward_vector() * ENTRY_SPEED_M_S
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


## Nearest projection onto the ordered path, searched only within
## STATION_WINDOW_M of `current_station`. This keeps ordered progress
## unambiguous where the exit leg runs back parallel to the approach; it is a
## progression tracker, not a global nearest-point route lookup.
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


## Downward world ray from just above the hull, excluding the car RID, so the
## reported support is the committed hairpin terrain collider.
func _ray_ground(body: CharacterBody3D, from: Vector3) -> Dictionary:
	var world := body.get_world_3d()
	if world == null:
		return {}
	var query := PhysicsRayQueryParameters3D.new()
	query.from = from
	query.to = from + Vector3.DOWN * 8.0
	query.exclude = [body.get_rid()]
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	var collider: Object = hit.get("collider", null)
	if collider == null:
		return hit
	return {
		"bay_id": String(collider.get_meta("bay_id", "")),
		"section_id": String(collider.get_meta("section_id", "")),
		"collision_role": String(collider.get_meta("collision_role", "")),
		"point_y": float((hit.get("position", Vector3.ZERO) as Vector3).y),
	}


func _checkpoint(tick: int, previous_station_m: float, station_m: float, state) -> Dictionary:
	return {
		"tick": tick,
		"previous_station_m": previous_station_m,
		"station_m": station_m,
		"speed_m_s": state.speed_m_s(),
		"forward_speed_m_s": state.forward_speed_m_s(),
		"heading_rad": state.heading_rad,
		"velocity_x_m_s": state.velocity_m_s.x,
		"velocity_y_m_s": state.velocity_m_s.y,
	}


func _wrapped_angle_rad(angle: float) -> float:
	return fposmod(angle + PI, TAU) - PI


## Recursively replace non-finite floats with null so the summary JSON stays
## valid without Godot's JSON.stringify NaN warning. Every other value is
## copied unchanged.
func _json_safe(value):
	match typeof(value):
		TYPE_FLOAT:
			return null if is_nan(value) or is_inf(value) else value
		TYPE_ARRAY:
			var array_out: Array = []
			for item in value:
				array_out.append(_json_safe(item))
			return array_out
		TYPE_DICTIONARY:
			var dict_out: Dictionary = {}
			for key in value:
				dict_out[key] = _json_safe(value[key])
			return dict_out
	return value


func _settle() -> void:
	for _index in range(SETTLE_FRAMES):
		await get_tree().physics_frame


func _teardown(lab) -> void:
	if lab != null and is_instance_valid(lab):
		lab.queue_free()
	for _index in range(CLEANUP_FRAMES):
		await get_tree().physics_frame
