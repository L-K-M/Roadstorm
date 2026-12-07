extends SceneTree
## Frozen-source mapper and handling-envelope probe for the twelve-recipe lab.

const HandlingMapper = preload("res://src/data/handling_recipe_mapper.gd")
const CarMapper = preload("res://src/data/car_recipe_mapper.gd")
const MOTOR_FIELDS := [
	"acceleration_curve", "braking_acceleration_m_s2", "drag_aerodynamic",
	"drag_rolling", "yaw_gain_grip", "yaw_gain_drift", "max_yaw_rate_rad_s",
	"lateral_damping_grip_per_s", "lateral_damping_drift_per_s",
	"reverse_trigger_speed_m_s", "reverse_hold_time_s",
	"reverse_acceleration_m_s2", "reverse_top_speed_m_s",
	# J07 opt-in friction group, added to the projection by e9729b2
	# (docs/evidence/wave3-j25-20261203.md, "Units and mapping").
	"lateral_accel_grip_m_s2", "lateral_accel_drift_m_s2",
	"understeer_scrub_m_s2", "drift_rotation_base",
	"drift_rotation_steer_gain", "drift_rotation_throttle_gain",
	"drift_rotation_min", "stability_slip_ceiling_deg",
]
## Inert values a recipe that omits `lateral_grip` and `drift.rotation` must
## keep, so its prior motor behaviour is preserved (wave3-j25 evidence).
const LEGACY_FRICTION_FIELDS := {
	"lateral_accel_grip_m_s2": INF,
	"lateral_accel_drift_m_s2": INF,
	"understeer_scrub_m_s2": 0.0,
	"drift_rotation_base": 1.0,
	"drift_rotation_steer_gain": 0.0,
	"drift_rotation_throttle_gain": 0.0,
	"drift_rotation_min": 1.0,
	"stability_slip_ceiling_deg": 180.0,
}

var checks := 0
var failed := 0
var mapped: Array[Dictionary] = []

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failed += 1
		printerr("CHECK_FAILED " + label)

func _initialize() -> void:
	var paths: Array[String] = []
	for name in ["comet", "slidewinder", "sparrow"]:
		paths.append("res://content/cars/starter/%s.json" % name)
	for name in [
		"sunvale_balanced", "kitsune_drift", "aerion_gt", "bramble_rally",
		"ironbellow_v8", "vexar_exotic", "solace_touring", "nightjar_rally",
		"solstice_exotic",
	]:
		paths.append("res://content/cars/%s.json" % name)
	check(paths.size() == 12, "exactly twelve recipes")
	var ids := {}
	for path in paths:
		var document = JSON.parse_string(FileAccess.get_file_as_string(path))
		check(document is Dictionary, path + " parses as object")
		if not document is Dictionary:
			continue
		var car_id: String = document["car_id"]
		check(not ids.has(car_id), path + " unique car_id")
		ids[car_id] = true
		var handling_result = HandlingMapper.map_handling(document)
		check(handling_result.ok, path + " handling mapper")
		if not handling_result.ok:
			printerr("  " + str(handling_result.diagnostics))
			continue
		var handling: HandlingDefinition = handling_result.handling
		check(handling.validate().is_empty(), path + " typed handling envelope")
		var fields := handling.to_motor_tuning_fields()
		check(fields.size() == MOTOR_FIELDS.size(), path + " motor field count")
		for field in MOTOR_FIELDS:
			check(fields.has(field), path + " motor field " + field)
		for field in [
			"braking_acceleration_m_s2", "drag_aerodynamic", "drag_rolling",
			"yaw_gain_grip", "yaw_gain_drift", "max_yaw_rate_rad_s",
			"lateral_damping_grip_per_s", "lateral_damping_drift_per_s",
			"reverse_trigger_speed_m_s", "reverse_hold_time_s",
			"reverse_acceleration_m_s2", "reverse_top_speed_m_s",
		]:
			check(is_finite(float(fields[field])), path + " finite " + field)
		_check_friction_fields(path, document["handling"], fields)
		var draft_result = CarMapper.map_draft(document, handling)
		check(draft_result.ok, path + " car draft mapper")
		if not draft_result.ok:
			printerr("  " + str(draft_result.diagnostics))
			continue
		var car: CarDefinition = draft_result.car
		check(car.validate().is_empty(), path + " typed car envelope")
		check(car.definition_id == car_id, path + " draft identity")
		check(car.handling.definition_id == car_id + ".handling", path + " handling identity")
		mapped.append({"path": path, "car_id": car_id})

	# Negative controls call the actual mapper, not a parallel implementation.
	var source = JSON.parse_string(FileAccess.get_file_as_string(paths[0]))
	var missing = source.duplicate(true)
	missing["handling"].erase("reverse_trigger_speed_m_s")
	var missing_result = HandlingMapper.map_handling(missing)
	check(not missing_result.ok, "negative missing handling metadata refused")
	check(str(missing_result.diagnostics).contains("reverse_trigger_speed_m_s"), "negative missing path diagnostic")

	var nonfinite = source.duplicate(true)
	nonfinite["handling"]["braking_acceleration_m_s2"] = NAN
	var nonfinite_result = HandlingMapper.map_handling(nonfinite)
	check(not nonfinite_result.ok, "negative NaN handling refused")
	check(str(nonfinite_result.diagnostics).contains("non-finite"), "negative NaN path diagnostic")

	var curve = source.duplicate(true)
	curve["handling"]["acceleration_curve"][1]["speed_m_s"] = 0.0
	var curve_result = HandlingMapper.map_handling(curve)
	check(not curve_result.ok, "negative unordered curve refused")
	check(str(curve_result.diagnostics).contains("motor-input-order"), "negative curve order diagnostic")

	var half_group = source.duplicate(true)
	half_group["handling"]["drift"].erase("rotation")
	var half_group_result = HandlingMapper.map_handling(half_group)
	check(not half_group_result.ok, "negative half friction group refused")
	check(str(half_group_result.diagnostics).contains("missing-friction-group"), "negative half friction group diagnostic")

	var wrong_envelope = source.duplicate(true)
	wrong_envelope["dimensions"]["length_m"] = 5.0
	var wrong_handling = HandlingMapper.map_handling(wrong_envelope)
	var envelope_result = CarMapper.map_draft(wrong_envelope, wrong_handling.handling)
	check(not envelope_result.ok, "negative out-of-envelope car refused")

	var summary := {"pass": failed == 0 and mapped.size() == 12, "checks": checks,
		"failed": failed, "mapped": mapped}
	var output := FileAccess.open("res://mapping-summary.json", FileAccess.WRITE)
	output.store_string(JSON.stringify(summary, "  "))
	output.close()
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d MAPPED=%d" % [checks, failed, mapped.size()])
	quit(0 if failed == 0 and mapped.size() == 12 else 1)


## A recipe that authors the friction group must reach the motor projection
## exactly and finitely; one that omits it must keep the inert legacy values.
func _check_friction_fields(path: String, handling: Dictionary, fields: Dictionary) -> void:
	if not handling.has("lateral_grip"):
		for field in LEGACY_FRICTION_FIELDS:
			check(float(fields[field]) == float(LEGACY_FRICTION_FIELDS[field]),
				path + " legacy inert " + field)
		return

	var limits: Dictionary = handling["lateral_grip"]
	var drift: Dictionary = handling["drift"]
	var rotation: Dictionary = drift["rotation"]
	var authored := {
		"lateral_accel_grip_m_s2": limits["grip_m_s2"],
		"lateral_accel_drift_m_s2": limits["drift_m_s2"],
		"understeer_scrub_m_s2": limits["understeer_scrub_m_s2"],
		"drift_rotation_base": rotation["base"],
		"drift_rotation_steer_gain": rotation["steer_gain"],
		"drift_rotation_throttle_gain": rotation["throttle_gain"],
		"drift_rotation_min": rotation["min"],
		"stability_slip_ceiling_deg": drift["stability_assist_max_slip_deg"],
	}
	for field in authored:
		check(is_finite(float(fields[field])), path + " finite " + field)
		check(float(fields[field]) == float(authored[field]), path + " authored " + field)
