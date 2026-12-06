extends RefCounted
## Committed car, loadout, drift and surface inputs for the J39 comparison.
##
## Stock tuning follows the Practice/DriveLab selected-car path exactly:
## recipe -> `HandlingRecipeMapper` -> `RaceRecipeTuning.from_handling` with
## the surge cap at the declared stock top speed. The maximum loadout applies
## the committed `GarageLoadout.apply_to_motor` rules. Chassis stays refused by
## those rules, so the maximum representable loadout is Engine 2 / Tires 2 /
## Chassis 0; the refusal itself is recorded. The drift-phase tuning is the
## DriveLab laboratory tuning, with the recovery blend taken from the motor
## tuning's `drift_exit_blend_time_s` as `RaceSimulation` does, so the Tires
## upgrade reaches it.

const MapperScript := preload("res://src/data/handling_recipe_mapper.gd")
const RecipeTuningScript := preload("res://src/race/race_recipe_tuning.gd")
const LoadoutScript := preload("res://src/progression/loadout.gd")
const DriveLabScript := preload("res://src/laboratory/drive_lab.gd")
const PhaseScript := preload("res://src/simulation/drift_phase_model.gd")

const CAR_FILES := {
	"car.balanced_starter": "res://content/cars/starter/comet.json",
	"car.sparrow": "res://content/cars/starter/sparrow.json",
	"car.slidewinder": "res://content/cars/starter/slidewinder.json",
}
const CAR_ORDER: Array = ["car.balanced_starter", "car.sparrow", "car.slidewinder"]
const CAR_NAMES := {
	"car.balanced_starter": "Comet", "car.sparrow": "Sparrow", "car.slidewinder": "Slidewinder",
}
const MAX_LEVELS := {"engine": 2, "tires": 2, "chassis": 0}
const FULL_LEVELS := {"engine": 2, "tires": 2, "chassis": 2}
## J07 section 6 provisional surface table: `(lateral_grip_multiplier,
## rolling_drag_add_m_s2)`. The starter recipes declare no per-car surface
## modifier (`handling.surfaces` is empty), so the car factor is 1.
const SURFACE_TABLE := {
	&"asphalt": Vector2(1.0, 0.0),
	&"gravel": Vector2(0.85, 0.4),
}
const SURFACE_SOURCE := "docs/evidence/m1-handling-model-decision-20261203.md section 6"


## Returns `{ok, cars: {car_id: {stock, max, top_speed_m_s, recipe_revision,
## chassis_refusal}}, error}`.
static func load_cars() -> Dictionary:
	var out := {}
	for car_id in CAR_ORDER:
		var text := FileAccess.get_file_as_string(String(CAR_FILES[car_id]))
		var recipe: Variant = JSON.parse_string(text)
		if not recipe is Dictionary:
			return {"ok": false, "error": "recipe did not parse: " + car_id}
		var mapped = MapperScript.map_handling(recipe)
		if not mapped.ok:
			return {"ok": false, "error": "recipe did not map: " + car_id}
		var stock = RecipeTuningScript.from_handling(mapped.handling)
		if stock == null or not stock.is_valid():
			return {"ok": false, "error": "stock tuning invalid: " + car_id}
		var top_speed := float(recipe["engine"]["top_speed_kmh"]) / 3.6
		stock.surge_speed_cap_m_s = top_speed
		var max_result = LoadoutScript.apply_to_motor(stock, MAX_LEVELS, top_speed)
		if not max_result.ok:
			return {"ok": false, "error": "max loadout refused: " + car_id + " " + max_result.message}
		var full_result = LoadoutScript.apply_to_motor(stock, FULL_LEVELS, top_speed)
		out[car_id] = {
			"car_id": car_id, "name": CAR_NAMES[car_id],
			"recipe_revision": recipe.get("revision", ""),
			"stock": stock, "max": max_result.motor, "top_speed_m_s": top_speed,
			"chassis_refusal": {
				"ok": full_result.ok, "code": full_result.code, "message": full_result.message,
			},
		}
	return {"ok": true, "cars": out}


static func drift_tuning_for(tuning) -> PhaseScript.Tuning:
	var lab = DriveLabScript.new()
	var drift: PhaseScript.Tuning = lab.make_laboratory_drift_tuning()
	lab.free()
	drift.recovery_blend_time_s = tuning.drift_exit_blend_time_s
	return drift


static func describe_tuning(tuning) -> Dictionary:
	return {
		"yaw_gain_grip": tuning.yaw_gain_grip, "yaw_gain_drift": tuning.yaw_gain_drift,
		"max_yaw_rate_rad_s": tuning.max_yaw_rate_rad_s,
		"lateral_damping_grip_per_s": tuning.lateral_damping_grip_per_s,
		"lateral_damping_drift_per_s": tuning.lateral_damping_drift_per_s,
		"lateral_accel_grip_m_s2": tuning.lateral_accel_grip_m_s2,
		"lateral_accel_drift_m_s2": tuning.lateral_accel_drift_m_s2,
		"understeer_scrub_m_s2": tuning.understeer_scrub_m_s2,
		"drift_rotation_base": tuning.drift_rotation_base,
		"drift_rotation_steer_gain": tuning.drift_rotation_steer_gain,
		"drift_rotation_throttle_gain": tuning.drift_rotation_throttle_gain,
		"drift_rotation_min": tuning.drift_rotation_min,
		"stability_slip_ceiling_deg": tuning.stability_slip_ceiling_deg,
		"drift_exit_blend_time_s": tuning.drift_exit_blend_time_s,
		"ordinary_speed_cap_m_s": tuning.ordinary_speed_cap_m_s,
		"surge_speed_cap_m_s": tuning.surge_speed_cap_m_s,
		"braking_acceleration_m_s2": tuning.braking_acceleration_m_s2,
		"acceleration_curve": tuning.acceleration_curve.map(func(p): return [p.speed_m_s, p.acceleration_m_s2]),
	}
