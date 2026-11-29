extends SceneTree
## Deliberate failure probe for the M1.7 handling-comparison laboratory.
##
## This is a harness control, not a measurement. It loads one authored starter
## recipe, maps it through the committed HandlingRecipeMapper, builds the real
## ArcadeMotor.MotorTuning, and then records deliberately false assertions about
## the authored yaw gain and about the committed motor's ability to hold the
## authored useful-slip band. A green runner must not be able to hide a red
## check: this probe must exit nonzero with "pass": false.


const HandlingMapperScript := preload("res://src/data/handling_recipe_mapper.gd")
const MotorScript := preload("res://src/simulation/arcade_motor.gd")
const SlipScheduleScript := preload(
	"res://tools/handling_comparison/slip_schedule.gd"
)
const DriverCommandScript := preload("res://src/simulation/driver_command.gd")
const CalibrationDriverScript := preload(
	"res://src/calibration/calibration_driver.gd"
)

const RECIPE_PATH := "res://content/cars/starter/comet.json"
## Pure-motor slip probe length. Long enough for the schedule's establish and
## hold phases to act; the motor refuses nothing here.
const SLIP_PROBE_TICKS := 120


func _initialize() -> void:
	var checks := 0
	var failures: Array[String] = []
	var measurements := {}
	var tuning = null

	if not FileAccess.file_exists(RECIPE_PATH):
		checks += 1
		failures.append("probe.recipe_present")
	else:
		var text := FileAccess.get_file_as_string(RECIPE_PATH)
		var parsed: Variant = JSON.parse_string(text)
		checks += 1
		if typeof(parsed) != TYPE_DICTIONARY:
			failures.append("probe.recipe_parses")
		else:
			var result = HandlingMapperScript.map_handling(parsed)
			checks += 1
			if not bool(result.ok):
				failures.append("probe.mapper_accepts")
			else:
				var handling = result.handling
				var curve: Array = []
				for point in handling.get_acceleration_points():
					curve.append(
						MotorScript.SpeedAccelerationPoint.make(
							float(point.speed_m_s), float(point.acceleration_m_s2)
						)
					)
				tuning = MotorScript.MotorTuning.make(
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
				measurements["authored_yaw_gain_grip"] = float(handling.yaw_gain_grip)
				measurements["mapped_yaw_gain_grip"] = float(tuning.yaw_gain_grip)
				measurements["authored_yaw_gain_drift"] = float(handling.yaw_gain_drift)
				measurements["mapped_yaw_gain_drift"] = float(tuning.yaw_gain_drift)
				measurements["authored_lateral_damping_drift_per_s"] = float(
					handling.lateral_damping_drift_per_s
				)
				measurements["mapped_lateral_damping_drift_per_s"] = float(
					tuning.lateral_damping_drift_per_s
				)
				# Deliberate false assertion: Comet's authored grip yaw gain is
				# 2.4, never 0.0. This proves the harness detects a failing
				# check instead of trusting a green exit code.
				checks += 1
				if not is_equal_approx(float(tuning.yaw_gain_grip), 0.0):
					failures.append(
						"probe.deliberate_failure (yaw_gain_grip=%s is not 0.0)"
							% str(float(tuning.yaw_gain_grip))
					)

	# Slip-band deliberate failure. The committed pure motor rotates the
	# velocity vector rigidly with the heading, so a zero-slip start cannot
	# develop slip under steering. This probe commands the new slip schedule
	# from a zero-slip state and deliberately asserts the authored useful-slip
	# band is held; the assertion is false, proving the slip-band check bites.
	if tuning != null and tuning.is_valid():
		var slip_checks := 0
		var slip_failures: Array[String] = []
		var path := CalibrationDriverScript.CalibrationPath.from_arrays(
			[0.0, 1.0, 2.0, 3.0],
			[
				Vector2(0.0, 0.0), Vector2(0.0, 1.0),
				Vector2(0.0, 2.0), Vector2(0.0, 3.0)
			],
			[30.0, 30.0, 30.0, 30.0],
			"slip_probe_straight"
		)
		var plan: Dictionary = SlipScheduleScript.make_plan(path, 1.0, 2.0)
		var schedule = SlipScheduleScript.new(plan)
		var decision := CalibrationDriverScript.Decision.new()
		decision.accepted = true
		decision.command = DriverCommandScript.create(
			0.0, 1.0, 0.0, 0.0, false, false
		)
		decision.telemetry.bearing_rad = 0.0
		var car_state := CarState.new()
		car_state.position_m = Vector2(0.0, 0.0)
		car_state.heading_rad = 0.0
		car_state.velocity_m_s = Vector2(0.0, 30.0)
		car_state.grounded = true
		var max_abs_slip := 0.0
		var slip_sum := 0.0
		var slip_count := 0
		for _tick in range(SLIP_PROBE_TICKS):
			var command = schedule.command_from_state(car_state, decision, 1.0)
			slip_checks += 1
			if command == null:
				slip_failures.append("probe.slip_command_refused")
				break
			var proposal := MotorScript.propose(
				car_state, command, tuning, MotorScript.DT, 1.0, 1.0
			)
			if proposal == null:
				slip_failures.append("probe.slip_motor_refused")
				break
			car_state = proposal.state
			var slip_abs := absf(car_state.slip_deg())
			max_abs_slip = maxf(max_abs_slip, slip_abs)
			slip_sum += slip_abs
			slip_count += 1
		var mean_abs_slip := slip_sum / maxf(float(slip_count), 1.0)
		measurements["slip_probe"] = {
			"target_slip_deg": float(plan.get("target_slip_deg", 0.0)),
			"ticks": slip_count,
			"max_abs_slip_deg": max_abs_slip,
			"mean_abs_slip_deg": mean_abs_slip,
		}
		# Deliberate false assertion: the pure motor holds the useful band.
		slip_checks += 1
		if mean_abs_slip < 12.0:
			slip_failures.append(
				"probe.deliberate_slip_failure (mean |slip|=%s deg is below the 12 deg band)"
					% str(mean_abs_slip)
			)
		checks += slip_checks
		failures.append_array(slip_failures)

	var report := {
		"schema": "roadstorm.handling_comparison.failure_probe.v1",
		"pass": failures.is_empty(),
		"checks": checks,
		"checks_failed": failures.size(),
		"failures": failures.duplicate(),
		"measurements": measurements.duplicate(true),
	}
	print("HANDLING_COMPARISON_FAILURE_PROBE ", JSON.stringify(report))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(3 if not failures.is_empty() else 0)
