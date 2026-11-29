extends SceneTree
## Deliberate failure probe for the M1.7 handling-comparison laboratory.
##
## This is a harness control, not a measurement. It loads one authored starter
## recipe, maps it through the committed HandlingRecipeMapper, builds the real
## ArcadeMotor.MotorTuning, and then records one deliberately false assertion
## about the authored yaw gain. A green runner must not be able to hide a red
## check: this probe must exit nonzero with "pass": false.


const HandlingMapperScript := preload("res://src/data/handling_recipe_mapper.gd")
const MotorScript := preload("res://src/simulation/arcade_motor.gd")

const RECIPE_PATH := "res://content/cars/starter/comet.json"


func _initialize() -> void:
	var checks := 0
	var failures: Array[String] = []
	var measurements := {}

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
