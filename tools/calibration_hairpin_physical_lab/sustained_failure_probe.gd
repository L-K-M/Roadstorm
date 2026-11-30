extends SceneTree
## Deliberate failing-check control for the hairpin sustained physical lab.
##
## This is a harness control, not a physics case: it proves that a failing
## assertion in this lab's sustained reporting path makes the engine exit
## nonzero, so a green runner cannot hide a red check. It touches real
## committed identities (the authored hairpin path conversion and the balanced
## starter product coefficients) and then records one deliberate failure. Exit
## code 3 is deliberately distinctive.
##
## Run by tools/calibration_hairpin_physical_lab/run_validation.sh after the
## sustained drift and grip lines have passed.

const SourceScript = preload(
	"res://tools/calibration_hairpin_path_lab/calibration_hairpin_path_source.gd"
)
const HandlingMapperScript = preload("res://src/data/handling_recipe_mapper.gd")

const CAR_RECIPE_PATH := "res://content/cars/starter/comet.json"
const SCHEMA := "roadstorm.calibration_hairpin_physical_lab.sustained_failure_probe.v1"


func _initialize() -> void:
	var checks := 0
	var failures: Array[String] = []

	var built: Dictionary = SourceScript.build()
	checks += 1
	if not bool(built.get("ok", false)):
		failures.append(
			"control check failed unexpectedly: committed hairpin path did not build"
		)
	else:
		var summary: Dictionary = built["summary"]
		checks += 1
		if String(summary.get("bay_id", "")) != "hairpin":
			failures.append(
				"control check failed unexpectedly: built bay_id is not hairpin"
			)

	var yaw_gain_drift := NAN
	if FileAccess.file_exists(CAR_RECIPE_PATH):
		var parsed: Variant = JSON.parse_string(
			FileAccess.get_file_as_string(CAR_RECIPE_PATH)
		)
		if typeof(parsed) == TYPE_DICTIONARY:
			var mapped = HandlingMapperScript.map_handling(parsed)
			checks += 1
			if not bool(mapped.ok):
				failures.append(
					"control check failed unexpectedly: product recipe mapping refused"
				)
			else:
				yaw_gain_drift = float(mapped.handling.yaw_gain_drift)

	checks += 1
	# Deliberate mismatch: the authored product drift yaw gain is nonzero,
	# so requiring exactly zero must fail.
	if is_finite(yaw_gain_drift) and yaw_gain_drift != 0.0:
		failures.append(
			"deliberate failure: product yaw_gain.drift is %s, not the required 0.0"
			% str(yaw_gain_drift)
		)

	var report := {
		"schema": SCHEMA,
		"pass": failures.is_empty(),
		"checks": checks,
		"failures": failures.duplicate(),
	}
	print("CALIBRATION_HAIRPIN_PHYSICAL_SUSTAINED_FAILURE_PROBE ", JSON.stringify(report))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(3 if not failures.is_empty() else 0)
