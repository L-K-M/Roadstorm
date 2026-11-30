extends SceneTree
## Deliberate failure probe for the M1.7 handling-comparison laboratory.
##
## This is a harness control, not a measurement. It loads one authored starter
## recipe, maps it through the committed HandlingRecipeMapper, builds the real
## ArcadeMotor.MotorTuning, and then records deliberately false assertions about
## the authored coefficients and about the committed motor's pure lateral-grip
## response. A green runner must not be able to hide a red check: this probe must
## exit nonzero with "pass": false.
##
## The former useful-slip-band assertion was retired when the drift lateral
## damping was tuned: the committed motor can now develop a large slip under a
## sustained full-lock command. The probe keeps a deterministic deliberate
## failure by asserting the false claim that the mean absolute slip stays below
## the 12 degree band.


const HandlingMapperScript := preload("res://src/data/handling_recipe_mapper.gd")
const MotorScript := preload("res://src/simulation/arcade_motor.gd")
const DriverCommandScript := preload("res://src/simulation/driver_command.gd")

const RECIPE_PATH := "res://content/cars/starter/comet.json"
## Pure-motor slip probe length. Long enough for the constant-lock slip to
## settle; the motor refuses nothing here.
const SLIP_PROBE_TICKS := 120
## Sustained full-lock command used to exercise the lateral-grip path.
const SLIP_PROBE_STEER := -0.6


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
				# Deliberate false assertion: the tuned drift lateral damping is
				# positive, never 0.0.
				checks += 1
				if not is_equal_approx(float(tuning.lateral_damping_drift_per_s), 0.0):
					failures.append(
						"probe.deliberate_damping_failure (lateral_damping_drift_per_s=%s is not 0.0)"
							% str(float(tuning.lateral_damping_drift_per_s))
					)

	# Pure-motor slip probe. A sustained full-lock command exercises the
	# committed lateral-grip path from a zero-slip state; the tuned drift
	# damping lets the slip grow well past the useful band.
	if tuning != null and tuning.is_valid():
		var slip_checks := 0
		var slip_failures: Array[String] = []
		var command := DriverCommandScript.create(
			SLIP_PROBE_STEER, 1.0, 0.0, 0.0, false, false
		)
		var car_state := CarState.new()
		car_state.position_m = Vector2(0.0, 0.0)
		car_state.heading_rad = 0.0
		car_state.velocity_m_s = Vector2(0.0, 30.0)
		car_state.grounded = true
		var max_abs_slip := 0.0
		var slip_sum := 0.0
		var slip_count := 0
		for _tick in range(SLIP_PROBE_TICKS):
			slip_checks += 1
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
			"steer": SLIP_PROBE_STEER,
			"ticks": slip_count,
			"max_abs_slip_deg": max_abs_slip,
			"mean_abs_slip_deg": mean_abs_slip,
		}
		# Deliberate false assertion: the pure motor does not stay below the
		# useful-slip band under a sustained full-lock command.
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
