extends Node
## Physical reference-lap driver for the committed Riviera Run graybox route.
##
## This driver builds the route through the committed
## `RoadSourceDocument -> RoadArcSampler -> RoadTransportFrame -> RoadStripBaker`
## pipeline, derives an open centreline path in the road plane, derives a
## deterministic target-speed profile from the committed balanced-starter
## (`car.balanced_starter` / Comet) mapping, and drives one full flying lap with
## the committed `CalibrationDriver` through the ordinary `DriveLab`
## motor/gearbox/`MotorBodyAdapter` integration path.  It records the measured
## lap time, sector splits, gate crossings, minimum edge clearance and any
## contact/wall ticks.
##
## The physical drive is planar: the committed `MotorBodyAdapter` integrates a
## flat support plane, so the route's plan-view centreline and width are driven
## while grade is represented in the controller's target-speed profile.  This is
## a measured reference lap of the route geometry and the real DriveLab motor
## path, not a claim about the full 3D scene, elevation physics or M2.7
## acceptance.

const ChecksScript := preload("res://tools/riviera_lab/riviera_lab_checks.gd")
const DriveLabScript := preload("res://src/laboratory/drive_lab.gd")
const AdapterScript := preload("res://src/simulation/motor_body_adapter.gd")
const MotorScript := preload("res://src/simulation/arcade_motor.gd")
const DriverScript := preload("res://src/calibration/calibration_driver.gd")
const HandlingRecipeMapper := preload("res://src/data/handling_recipe_mapper.gd")

const DRIVE_LAB_SCENE_PATH := "res://scenes/laboratory/drive_lab.tscn"
const CAR_RECIPE_PATH := "res://content/cars/starter/comet.json"
const SUMMARY_SCHEMA := "roadstorm.riviera_reference_lap.summary.v1"
const PATH_VERSION := "roadstorm.riviera_reference_lap.path.v1"

const SAMPLE_SPACING_M := 2.0
const SECTOR_COUNT := 4

const SETTLE_FRAMES := 10
const CLEANUP_FRAMES := 8
## Hard bound for one lap at 60 Hz (200 s).  The measured laps are far below it.
const LAP_TICK_BUDGET := 12000
## Extra path beyond the finish line so the follower always has a lookahead
## target after crossing the start/finish line.
const RUNOFF_M := 30.0
const WALL_HEIGHT_M := 2.5
const WALL_BASE_Y_M := 0.0
const DT := 1.0 / 60.0

const GRAVITY_M_S2 := 9.81
const LATERAL_CONSERVATIVE_M_S2 := 7.5
const LATERAL_AGGRESSIVE_M_S2 := 10.5
const DESIGN_AIM_S := [75.0, 95.0]

## Controller tuning.  These are deterministic follower values, not car
## coefficients: the only car data consumed below is the committed
## balanced-starter recipe.
const CONTROLLER_LOOKAHEAD_BASE_M := 4.0
const CONTROLLER_LOOKAHEAD_SPEED_GAIN_S := 0.25
const CONTROLLER_LOOKAHEAD_MAX_M := 12.0
const CONTROLLER_STEER_GAIN_PER_RAD := 2.0
const CONTROLLER_MAX_STEER := 1.0
const CONTROLLER_THROTTLE_GAIN_PER_M_S := 0.5
const CONTROLLER_BRAKE_GAIN_PER_M_S := 1.0
const CONTROLLER_SPEED_DEADBAND_M_S := 0.2

const CONTACT_SAMPLE_LIMIT := 16
const TRACE_SAMPLE_INTERVAL := 60
const REPEAT_TOLERANCE := 1.0e-6

var _holder: Node3D = null
var _case_results: Array = []
var _total_checks := 0
var _total_failures := 0

var _checks = null
var _pipeline: Dictionary = {}
var _frame_table = null
var _progress = null
var _handling = null
var _motor_tuning = null
var _adapter_config = null
var _top_speed_m_s := 0.0
var _braking_m_s2 := 0.0
var _drag_aerodynamic := 0.0
var _drag_rolling := 0.0
var _curve_speeds: Array = []
var _curve_accelerations: Array = []

var _path_s: Array = []
var _path_pos: Array = []
var _path_width: Array = []
var _path_grade: Array = []
var _path_count := 0
var _path_unique := 0
var _path_runoff_count := 0
var _base_curvature: Array = []
var _total_length_m := 0.0
var _course_id := ""
var _lap_runs: Array = []
var _sector_stations: Array = []
var _gate_stations: Array = []
var _section_ranges: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_holder = Node3D.new()
	_holder.name = "RivieraReferenceLapHolder"
	add_child(_holder)
	_run()


func _record_case(c) -> void:
	var result: Dictionary = c.result()
	_case_results.append(result)
	_total_checks += int(result["checks"])
	_total_failures += int(result["checks_failed"])
	print(
		"RIVIERA_REFERENCE_LAP_CASE ",
		JSON.stringify({
			"case": result["case"],
			"checks": result["checks"],
			"checks_failed": result["checks_failed"],
			"pass": result["pass"],
		})
	)


func _run() -> void:
	var pipeline_case := ChecksScript.Case.new()
	pipeline_case.name = "reference_pipeline"
	_build_pipeline(pipeline_case)
	_record_case(pipeline_case)
	if not bool(_pipeline.get("ok", false)):
		_finish(1)
		return

	var recipe_case := ChecksScript.Case.new()
	recipe_case.name = "balanced_starter_mapping"
	_build_recipe(recipe_case)
	_record_case(recipe_case)
	if _motor_tuning == null or _adapter_config == null:
		_finish(1)
		return

	var path_case := ChecksScript.Case.new()
	path_case.name = "reference_path_and_profiles"
	_build_path_and_profiles(path_case)
	_record_case(path_case)
	if _path_count < 2:
		_finish(1)
		return

	var lab = _make_lab()
	if lab == null:
		var failed_case := ChecksScript.Case.new()
		failed_case.name = "drive_lab_scene"
		failed_case.check(false, "DriveLab scene instantiates and configures")
		_record_case(failed_case)
		_finish(1)
		return

	await _settle()
	var handling_child: Node = lab.get_node_or_null("HandlingLab")
	if handling_child != null:
		handling_child.queue_free()
		for _index in range(CLEANUP_FRAMES):
			await get_tree().physics_frame
	_build_walls()

	var conservative := _run_lap(lab, LATERAL_CONSERVATIVE_M_S2, "conservative")
	var aggressive := _run_lap(lab, LATERAL_AGGRESSIVE_M_S2, "aggressive")
	var repeat := _run_lap(lab, LATERAL_CONSERVATIVE_M_S2, "conservative_repeat")
	_lap_runs = [_compact_run(conservative), _compact_run(aggressive), _compact_run(repeat)]

	var run_case := ChecksScript.Case.new()
	run_case.name = "reference_lap_measurements"
	_check_lap_measurements(run_case, conservative, aggressive, repeat)
	_record_case(run_case)

	await _teardown_lab(lab)
	_finish(0 if _total_failures == 0 else 1)


func _finish(p_exit_code: int) -> void:
	var summary := _summary()
	print("RIVIERA_REFERENCE_LAP_SUMMARY ", JSON.stringify(summary))
	var failed_cases := 0
	for result in _case_results:
		if not bool(result["pass"]):
			failed_cases += 1
	var conservative_value := 0.0
	var aggressive_value := 0.0
	var limiting_section := ""
	var limiting_speed := 0.0
	for run in _lap_runs:
		if String(run.get("label", "")) == "conservative":
			conservative_value = float(run.get("lap_time_s", 0.0))
		elif String(run.get("label", "")) == "aggressive":
			aggressive_value = float(run.get("lap_time_s", 0.0))
		var section: Dictionary = run.get("limiting_section", {})
		if not section.is_empty():
			limiting_section = String(section.get("section_id", ""))
			limiting_speed = float(section.get("average_speed_m_s", 0.0))
	print(
		"RIVIERA_REFERENCE_LAP_COHORT cases=",
		_case_results.size(),
		" cases_passed=",
		_case_results.size() - failed_cases,
		" checks=",
		_total_checks,
		" checks_failed=",
		_total_failures
	)
	print(
		"RIVIERA_REFERENCE_LAP_BAND aggressive=%.9f conservative=%.9f" % [
			aggressive_value, conservative_value
		]
	)
	print(
		"RIVIERA_REFERENCE_LAP_LIMITING section=",
		limiting_section,
		" average_speed_m_s=%.9f" % limiting_speed
	)
	print("CHECKS_TOTAL=", _total_checks, " CHECKS_FAILED=", _total_failures)
	var out_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--summary-out="):
			out_path = arg.substr("--summary-out=".length())
			break
	if not out_path.is_empty():
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(summary, "  ", false, true))
			file.close()
			print("RIVIERA_REFERENCE_LAP_SUMMARY_WRITTEN ", out_path)
	get_tree().quit(p_exit_code)


# --- Pipeline and balanced-starter mapping ---------------------------------


func _build_pipeline(c) -> void:
	_checks = ChecksScript.new()
	var pipeline: Dictionary = _checks.build_pipeline()
	var case_result: Dictionary = pipeline.get("case", {})
	for failure in case_result.get("failures", []):
		c.check(false, "pipeline: " + String(failure))
	c.check(bool(pipeline.get("ok", false)), "committed Riviera pipeline builds: " + str(pipeline.get("error", "")))
	if not bool(pipeline.get("ok", false)):
		return
	_pipeline = pipeline
	_frame_table = pipeline["frame_table"]
	_progress = pipeline["progress"]
	_course_id = String(pipeline["document"].course_id)
	_total_length_m = float(_frame_table.total_length_m)
	_sector_stations = []
	for boundary in _progress.sector_boundaries:
		_sector_stations.append(float(boundary["station_s"]))
	_gate_stations = []
	for gate in _progress.gates:
		_gate_stations.append(float(gate.station_s))
	_section_ranges = _build_section_ranges()
	c.measure("pipeline_checks", int(case_result.get("checks", 0)))
	c.measure("pipeline_cases", 1)


func _build_recipe(c) -> void:
	if not FileAccess.file_exists(CAR_RECIPE_PATH):
		c.check(false, "balanced-starter recipe exists at " + CAR_RECIPE_PATH)
		return
	var text := FileAccess.get_file_as_string(CAR_RECIPE_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		c.check(false, "balanced-starter recipe is a JSON object")
		return
	c.equal(String(parsed.get("car_id", "")), "car.balanced_starter", "balanced-starter car id")
	var result := HandlingRecipeMapper.map_handling(parsed)
	c.check(bool(result.ok), "balanced-starter recipe maps to motor fields: " + str(result.diagnostics))
	if not bool(result.ok):
		return
	_handling = result.handling
	var fields: Dictionary = _handling.to_motor_tuning_fields()
	var curve: Array = []
	for point in fields["acceleration_curve"]:
		curve.append(MotorScript.SpeedAccelerationPoint.make(point.speed_m_s, point.acceleration_m_s2))
	_motor_tuning = MotorScript.MotorTuning.make(
		curve,
		float(fields["braking_acceleration_m_s2"]),
		float(fields["drag_aerodynamic"]),
		float(fields["drag_rolling"]),
		float(fields["yaw_gain_grip"]),
		float(fields["max_yaw_rate_rad_s"]),
		float(fields["lateral_damping_grip_per_s"]),
		float(fields["reverse_trigger_speed_m_s"]),
		float(fields["reverse_hold_time_s"]),
		float(fields["reverse_acceleration_m_s2"]),
		float(fields["reverse_top_speed_m_s"]),
		float(fields["yaw_gain_drift"]),
		float(fields["lateral_damping_drift_per_s"]),
		0.0,
		0.0,
		0.0
	)
	c.check(_motor_tuning != null and _motor_tuning.is_valid(), "balanced-starter motor tuning is valid")
	if _motor_tuning == null or not _motor_tuning.is_valid():
		return
	_braking_m_s2 = float(fields["braking_acceleration_m_s2"])
	_drag_aerodynamic = float(fields["drag_aerodynamic"])
	_drag_rolling = float(fields["drag_rolling"])
	_curve_speeds = _handling.acceleration_curve_speeds_m_s.duplicate()
	_curve_accelerations = _handling.acceleration_curve_accelerations_m_s2.duplicate()
	var top_speed_kmh := float(parsed["engine"]["top_speed_kmh"])
	_top_speed_m_s = top_speed_kmh / 3.6
	c.check(_top_speed_m_s > 0.0 and is_finite(_top_speed_m_s), "balanced-starter top speed is positive and finite")

	var template := DriveLabScript.new()
	_adapter_config = template.make_laboratory_config()
	template.free()
	var dimensions: Dictionary = parsed["dimensions"]
	_adapter_config.hull_size_m = Vector3(
		float(dimensions["width_m"]),
		float(dimensions["height_m"]),
		float(dimensions["length_m"])
	)
	c.check(_adapter_config.is_valid(), "reference adapter config is valid")
	c.measure("top_speed_m_s", _top_speed_m_s)
	c.measure("braking_m_s2", _braking_m_s2)
	c.measure("drag_aerodynamic", _drag_aerodynamic)
	c.measure("drag_rolling", _drag_rolling)
	c.measure("hull_size_m", [_adapter_config.hull_size_m.x, _adapter_config.hull_size_m.y, _adapter_config.hull_size_m.z])
	c.measure("acceleration_curve", _curve_speeds.map(func(speed): return {
		"speed_m_s": speed,
		"acceleration_m_s2": _acceleration_at_speed(float(speed)),
	}))


# --- Path and target-speed profiles ----------------------------------------


func _build_path_and_profiles(c) -> void:
	if _frame_table == null:
		c.check(false, "frame table is available")
		return
	var frames: Array = _frame_table.frames
	var unique: int = frames.size() - 1
	if unique < 2:
		c.check(false, "frame table has enough unique rows")
		return
	var base_pos: Array = []
	var base_width: Array = []
	var base_grade: Array = []
	for index in range(unique):
		var frame: Dictionary = frames[index]
		base_pos.append(AdapterScript.world_vector_to_road(frame["position"]))
		base_width.append(float(frame["width_m"]))
		base_grade.append(float(frame["grade_dy_ds"]))
	var base_curvature := _base_curvatures(base_pos)
	_base_curvature = base_curvature

	_path_s = []
	_path_pos = []
	_path_width = []
	_path_grade = []
	for index in range(unique):
		_path_s.append(float((frames[index] as Dictionary)["s"]))
		_path_pos.append(base_pos[index])
		_path_width.append(base_width[index])
		_path_grade.append(base_grade[index])
	# Closure row at the total length, then a short runoff beyond the finish.
	_path_s.append(_total_length_m)
	_path_pos.append(base_pos[0])
	_path_width.append(base_width[0])
	_path_grade.append(base_grade[0])
	var runoff_count := int(ceili(RUNOFF_M / SAMPLE_SPACING_M))
	_path_unique = unique
	_path_runoff_count = runoff_count
	for index in range(1, runoff_count + 1):
		_path_s.append(_total_length_m + float((frames[index] as Dictionary)["s"]))
		_path_pos.append(base_pos[index])
		_path_width.append(base_width[index])
		_path_grade.append(base_grade[index])
	_path_count = _path_s.size()

	c.equal(_path_count, unique + 1 + runoff_count, "path sample count")
	c.close(float(_path_s[0]), 0.0, 1.0e-6, "path starts at station zero")
	c.close(float(_path_s[unique]), _total_length_m, 1.0e-6, "path closure station is the lap length")
	c.close(float(_path_s[_path_count - 1]), _total_length_m + RUNOFF_M, 0.01, "path runoff ends beyond the finish")
	var monotonic := true
	for index in range(_path_count - 1):
		if float(_path_s[index + 1]) <= float(_path_s[index]):
			monotonic = false
			break
	c.check(monotonic, "path stations are strictly increasing")

	var conservative := _build_speed_profile(
		LATERAL_CONSERVATIVE_M_S2, base_curvature, unique, runoff_count
	)
	var aggressive := _build_speed_profile(
		LATERAL_AGGRESSIVE_M_S2, base_curvature, unique, runoff_count
	)
	c.check(_speeds_valid(conservative), "conservative profile is finite and non-negative")
	c.check(_speeds_valid(aggressive), "aggressive profile is finite and non-negative")
	c.check(float(aggressive[0]) <= _top_speed_m_s + 1.0e-6, "aggressive start speed respects the top speed")
	c.check(float(conservative[0]) <= _top_speed_m_s + 1.0e-6, "conservative start speed respects the top speed")
	var conservative_lap := _estimate_profile_lap(conservative)
	var aggressive_lap := _estimate_profile_lap(aggressive)
	c.check(conservative_lap > 0.0 and is_finite(conservative_lap), "conservative profile lap estimate is positive")
	c.check(aggressive_lap > 0.0 and is_finite(aggressive_lap), "aggressive profile lap estimate is positive")
	c.check(aggressive_lap <= conservative_lap, "aggressive profile is not slower than conservative")
	c.measure("conservative_profile_lap_estimate_s", conservative_lap)
	c.measure("aggressive_profile_lap_estimate_s", aggressive_lap)
	c.measure("profile_top_speed_m_s", _top_speed_m_s)
	c.measure("profile_lateral_conservative_m_s2", LATERAL_CONSERVATIVE_M_S2)
	c.measure("profile_lateral_aggressive_m_s2", LATERAL_AGGRESSIVE_M_S2)
	c.measure("path_sample_count", _path_count)
	c.measure("path_runoff_m", RUNOFF_M)


func _base_curvatures(base_pos: Array) -> Array:
	var count := base_pos.size()
	var curvatures: Array = []
	for index in range(count):
		var previous: Vector2 = base_pos[(index - 1 + count) % count]
		var next: Vector2 = base_pos[(index + 1) % count]
		var current: Vector2 = base_pos[index]
		var incoming := current - previous
		var outgoing := next - current
		var distance := incoming.length() + outgoing.length()
		if distance <= 1.0e-9:
			curvatures.append(0.0)
			continue
		curvatures.append(absf(incoming.angle_to(outgoing)) / distance)
	return curvatures


func _build_speed_profile(
	p_lateral: float,
	base_curvature: Array,
	p_unique: int,
	p_runoff_count: int
) -> Array:
	var speeds: Array = []
	for index in range(_path_count):
		var curvature := _path_curvature_at(index, base_curvature, p_unique, p_runoff_count)
		var limit := _top_speed_m_s
		if curvature > 1.0e-6:
			limit = minf(limit, sqrt(p_lateral / curvature))
		speeds.append(limit)
	for _iteration in range(8):
		for index in range(_path_count - 1):
			var distance := float(_path_s[index + 1]) - float(_path_s[index])
			var grade := 0.5 * (float(_path_grade[index]) + float(_path_grade[index + 1]))
			var acceleration := _net_acceleration(float(speeds[index]), grade)
			var allowed := sqrt(float(speeds[index]) * float(speeds[index]) + 2.0 * maxf(0.0, acceleration) * distance)
			if allowed < float(speeds[index + 1]):
				speeds[index + 1] = allowed
		for index in range(_path_count - 2, -1, -1):
			var distance := float(_path_s[index + 1]) - float(_path_s[index])
			var grade := 0.5 * (float(_path_grade[index]) + float(_path_grade[index + 1]))
			var braking := maxf(0.5, _braking_m_s2 + GRAVITY_M_S2 * grade)
			var allowed := sqrt(float(speeds[index + 1]) * float(speeds[index + 1]) + 2.0 * braking * distance)
			if allowed < float(speeds[index]):
				speeds[index] = allowed
		for index in range(_path_count):
			var curvature := _path_curvature_at(index, base_curvature, p_unique, p_runoff_count)
			if curvature > 1.0e-6:
				speeds[index] = minf(float(speeds[index]), sqrt(p_lateral / curvature))
	return speeds


func _path_curvature_at(
	p_index: int, base_curvature: Array, p_unique: int, p_runoff_count: int
) -> float:
	if p_index < p_unique:
		return float(base_curvature[p_index])
	if p_index == p_unique:
		return float(base_curvature[0])
	var offset := p_index - p_unique
	if offset >= 1 and offset <= p_runoff_count:
		return float(base_curvature[offset])
	return float(base_curvature[0])


func _net_acceleration(p_speed: float, p_grade: float) -> float:
	var engine := _acceleration_at_speed(p_speed)
	var drag := _drag_aerodynamic * p_speed * p_speed + _drag_rolling
	return engine - drag - GRAVITY_M_S2 * p_grade


func _acceleration_at_speed(p_speed: float) -> float:
	if _curve_speeds.is_empty():
		return 0.0
	if p_speed <= float(_curve_speeds[0]):
		return float(_curve_accelerations[0])
	var last_index := _curve_speeds.size() - 1
	if p_speed >= float(_curve_speeds[last_index]):
		return float(_curve_accelerations[last_index])
	for index in range(last_index):
		var low := float(_curve_speeds[index])
		var high := float(_curve_speeds[index + 1])
		if p_speed >= low and p_speed <= high:
			var span := high - low
			if span <= 0.0:
				return float(_curve_accelerations[index + 1])
			var blend := (p_speed - low) / span
			return lerpf(float(_curve_accelerations[index]), float(_curve_accelerations[index + 1]), blend)
	return float(_curve_accelerations[last_index])


func _speeds_valid(p_speeds: Array) -> bool:
	for value in p_speeds:
		var speed := float(value)
		if not is_finite(speed) or speed < 0.0:
			return false
	return true


func _estimate_profile_lap(p_speeds: Array) -> float:
	var time := 0.0
	for index in range(_path_count - 1):
		var distance := float(_path_s[index + 1]) - float(_path_s[index])
		var mean_speed := 0.5 * (float(p_speeds[index]) + float(p_speeds[index + 1]))
		if mean_speed > 1.0e-6:
			time += distance / mean_speed
	return time


func _build_section_ranges() -> Array:
	var ranges: Array = []
	if _frame_table == null:
		return ranges
	var frames: Array = _frame_table.frames
	var unique: int = frames.size() - 1
	var current_section := ""
	var start_s := 0.0
	for index in range(unique):
		var section_id := str((frames[index] as Dictionary)["section_id"])
		var station := float((frames[index] as Dictionary)["s"])
		if section_id != current_section:
			if not current_section.is_empty():
				ranges.append({"section_id": current_section, "start_s": start_s, "end_s": station})
			current_section = section_id
			start_s = station
	if not current_section.is_empty():
		ranges.append({"section_id": current_section, "start_s": start_s, "end_s": _total_length_m})
	return ranges


func _section_at_station(p_station: float) -> String:
	for range_record in _section_ranges:
		if p_station >= float(range_record["start_s"]) and p_station < float(range_record["end_s"]):
			return String(range_record["section_id"])
	if _section_ranges.is_empty():
		return ""
	return String((_section_ranges[_section_ranges.size() - 1] as Dictionary)["section_id"])


# --- Physical scene --------------------------------------------------------


func _make_lab():
	var packed: PackedScene = load(DRIVE_LAB_SCENE_PATH)
	if packed == null:
		return null
	var lab = packed.instantiate()
	if lab == null:
		return null
	var configured: bool = lab.configure(_motor_tuning, _adapter_config, [])
	if not configured:
		lab.free()
		return null
	_holder.add_child(lab)
	return lab


func _build_walls() -> void:
	if _frame_table == null:
		return
	var frames: Array = _frame_table.frames
	var unique: int = frames.size() - 1
	var left: Array = []
	var right: Array = []
	for index in range(unique):
		var frame: Dictionary = frames[index]
		var position: Vector3 = frame["position"]
		var right3: Vector3 = frame["right"]
		var center := Vector2(position.x, -position.z)
		var right2 := Vector2(right3.x, -right3.z)
		if right2.length_squared() < 1.0e-12:
			right2 = Vector2(1.0, 0.0)
		right2 = right2.normalized()
		var half_width := float(frame["width_m"]) * 0.5
		left.append(center + right2 * half_width)
		right.append(center - right2 * half_width)
	var faces := PackedVector3Array()
	for index in range(unique):
		var next_index: int = (index + 1) % unique
		_append_wall_quad(faces, left[index], left[next_index])
		_append_wall_quad(faces, right[index], right[next_index])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var body := StaticBody3D.new()
	body.name = "RivieraPlanarWalls"
	var shape_node := CollisionShape3D.new()
	shape_node.name = "WallShape"
	shape_node.shape = shape
	body.add_child(shape_node)
	_holder.add_child(body)


func _append_wall_quad(p_faces: PackedVector3Array, p_a: Vector2, p_b: Vector2) -> void:
	var a := Vector3(p_a.x, WALL_BASE_Y_M, -p_a.y)
	var b := Vector3(p_b.x, WALL_BASE_Y_M, -p_b.y)
	var a_top := a + Vector3.UP * WALL_HEIGHT_M
	var b_top := b + Vector3.UP * WALL_HEIGHT_M
	p_faces.append(a)
	p_faces.append(b)
	p_faces.append(b_top)
	p_faces.append(a)
	p_faces.append(b_top)
	p_faces.append(a_top)


func _place_car(lab, p_path_pos: Vector2, p_forward: Vector2, p_speed: float) -> void:
	var heading := atan2(p_forward.x, p_forward.y)
	var support_y: float = lab.hull_shape.size.y * 0.5 + 0.02
	lab.state.position_m = p_path_pos
	lab.state.velocity_m_s = p_forward * p_speed
	lab.state.heading_rad = heading
	lab.state.grounded = true
	lab.start_position_m = p_path_pos
	lab.body.global_transform = Transform3D(
		AdapterScript.basis_from_heading(heading),
		Vector3(p_path_pos.x, support_y, -p_path_pos.y)
	)
	lab.set_measurement_axis(p_forward, p_path_pos)


# --- Lap driving -----------------------------------------------------------


func _run_lap(lab, p_lateral: float, p_label: String) -> Dictionary:
	var out := {
		"label": p_label,
		"lateral_m_s2": p_lateral,
		"completed": false,
		"lap_time_s": 0.0,
		"sector_splits_s": [],
		"gate_crossings": [],
		"min_edge_clearance_m": INF,
		"min_largest_envelope_clearance_m": INF,
		"max_abs_lateral_m": 0.0,
		"contact_ticks": 0,
		"wall_contact_ticks": 0,
		"contacts": [],
		"max_speed_m_s": 0.0,
		"final_speed_m_s": 0.0,
		"final_position_m": Vector2.ZERO,
		"ticks_committed": 0,
		"steps_called": 0,
		"limiting_section": {},
		"trace": [],
	}
	var path := DriverScript.CalibrationPath.from_arrays(
		_path_s.duplicate(),
		_path_pos.duplicate(),
		_build_speed_profile(
			p_lateral, _base_curvature, _path_unique, _path_runoff_count
		).duplicate(),
		PATH_VERSION
	)
	if path == null or not path.is_valid():
		out["error"] = "path is invalid: " + (path.validation_error() if path != null else "null")
		return out
	var tuning := DriverScript.Tuning.make(
		CONTROLLER_LOOKAHEAD_BASE_M,
		CONTROLLER_LOOKAHEAD_SPEED_GAIN_S,
		CONTROLLER_LOOKAHEAD_MAX_M,
		CONTROLLER_STEER_GAIN_PER_RAD,
		CONTROLLER_MAX_STEER,
		CONTROLLER_THROTTLE_GAIN_PER_M_S,
		CONTROLLER_BRAKE_GAIN_PER_M_S,
		CONTROLLER_SPEED_DEADBAND_M_S
	)
	if tuning == null or not tuning.is_valid():
		out["error"] = "controller tuning is invalid"
		return out

	lab.configure(_motor_tuning, _adapter_config, [])
	if lab.failed or lab.halted:
		out["error"] = "DriveLab refused the reference configuration: " + lab.failure_reason
		return out
	var start_forward := _tangent_at_index(0)
	_place_car(lab, _path_pos[0], start_forward, float(path.samples[0].target_speed_m_s))

	var last_index := 0
	var projection := _project(_path_pos[0], 0)
	var previous_station := float(projection["station"])
	var gate_index := 0
	var sector_index := 0
	var section_time := {}
	var section_distance := {}
	var sector_splits: Array = []
	var last_sector_time := 0.0
	var gate_crossings: Array = []
	var contacts: Array = []
	var min_edge := INF
	var min_largest_edge := INF
	var max_abs_lateral := 0.0
	var max_speed := 0.0
	var contact_ticks := 0
	var wall_contact_ticks := 0
	var finish_time := 0.0
	var finished := false
	var trace: Array = []

	for tick in range(LAP_TICK_BUDGET):
		if lab.failed or lab.halted:
			out["error"] = "DriveLab stopped: " + (lab.failure_reason if lab.failed else lab.halt_reason)
			break
		if not lab.state.is_finite():
			out["error"] = "nonfinite committed state"
			break
		# Keep DriveLab's fixed-axis course envelope benign: the external
		# projection below is the authoritative station.
		lab.set_measurement_axis(lab.state.forward_vector(), lab.state.position_m)
		var decision: DriverScript.Decision = DriverScript.decide(
			lab.state, path, previous_station, tuning
		)
		if not decision.accepted or decision.command == null:
			out["error"] = "controller refused a decision: " + decision.refusal_label
			break
		var command = decision.command
		var result: AdapterScript.Result = lab.step_once(command)
		if result == null:
			out["error"] = "adapter returned no result"
			break
		if int(result.status) != int(AdapterScript.Status.COMMITTED):
			out["error"] = "adapter refused the tick: " + result.rejection_reason
			break
		var post_projection := _project(lab.state.position_m, last_index)
		last_index = int(post_projection["index"])
		var post_station := float(post_projection["station"])
		var lateral := float(post_projection["lateral"])
		var half_width := float(post_projection["half_width"])
		var car_half_width: float = _adapter_config.hull_size_m.x * 0.5
		var largest_half_width: float = 2.2 * 0.5
		var edge_clearance: float = half_width - car_half_width - absf(lateral)
		var largest_edge_clearance: float = half_width - largest_half_width - absf(lateral)
		min_edge = minf(min_edge, edge_clearance)
		min_largest_edge = minf(min_largest_edge, largest_edge_clearance)
		max_abs_lateral = maxf(max_abs_lateral, absf(lateral))
		max_speed = maxf(max_speed, lab.state.speed_m_s())

		var section_id := _section_at_station(previous_station)
		var station_delta := post_station - previous_station
		if station_delta > 0.0:
			section_time[section_id] = float(section_time.get(section_id, 0.0)) + DT
			section_distance[section_id] = float(section_distance.get(section_id, 0.0)) + station_delta

		if result.contact:
			contact_ticks += 1
		if result.wall_contact:
			wall_contact_ticks += 1
		if result.contact or result.wall_contact:
			if contacts.size() < CONTACT_SAMPLE_LIMIT:
				contacts.append({
					"tick": tick,
					"station_s": post_station,
					"speed_m_s": lab.state.speed_m_s(),
					"lateral_m": lateral,
					"contact": result.contact,
					"wall_contact": result.wall_contact,
				})

		while gate_index < _gate_stations.size() and post_station >= float(_gate_stations[gate_index]):
			var gate_station := float(_gate_stations[gate_index])
			var fraction := 0.0
			if absf(post_station - previous_station) > 1.0e-9:
				fraction = clampf((gate_station - previous_station) / (post_station - previous_station), 0.0, 1.0)
			var crossing_time := float(tick) * DT + fraction * DT
			gate_crossings.append({
				"gate_index": gate_index,
				"station_s": gate_station,
				"time_s": crossing_time,
			})
			gate_index += 1
		while sector_index < _sector_stations.size() and post_station >= float(_sector_stations[sector_index]):
			var sector_station := float(_sector_stations[sector_index])
			if sector_index > 0:
				var sector_fraction := 0.0
				if absf(post_station - previous_station) > 1.0e-9:
					sector_fraction = clampf((sector_station - previous_station) / (post_station - previous_station), 0.0, 1.0)
				var sector_crossing := float(tick) * DT + sector_fraction * DT
				sector_splits.append(sector_crossing - last_sector_time)
				last_sector_time = sector_crossing
			sector_index += 1

		if tick % TRACE_SAMPLE_INTERVAL == 0:
			trace.append({
				"tick": tick,
				"station_s": post_station,
				"speed_m_s": lab.state.speed_m_s(),
				"lateral_m": lateral,
				"edge_clearance_m": edge_clearance,
				"contact": result.contact,
				"wall_contact": result.wall_contact,
			})

		previous_station = post_station
		if post_station >= _total_length_m:
			finished = true
			break

	if finished:
		for crossing in gate_crossings:
			if absf(float(crossing["station_s"]) - _total_length_m) <= 1.0e-6:
				finish_time = float(crossing["time_s"])
				break
		if finish_time <= 0.0:
				finish_time = float(LAP_TICK_BUDGET) * DT

	out["completed"] = finished
	out["lap_time_s"] = finish_time
	out["sector_splits_s"] = sector_splits
	out["gate_crossings"] = gate_crossings
	out["min_edge_clearance_m"] = min_edge
	out["min_largest_envelope_clearance_m"] = min_largest_edge
	out["max_abs_lateral_m"] = max_abs_lateral
	out["contact_ticks"] = contact_ticks
	out["wall_contact_ticks"] = wall_contact_ticks
	out["contacts"] = contacts
	out["max_speed_m_s"] = max_speed
	out["final_speed_m_s"] = lab.state.speed_m_s()
	out["final_position_m"] = lab.state.position_m
	out["ticks_committed"] = int(lab.ticks_committed)
	out["steps_called"] = int(lab.steps_called)
	out["limiting_section"] = _limiting_section(section_time, section_distance)
	out["trace"] = trace
	return out


func _tangent_at_index(p_index: int) -> Vector2:
	var next_index := p_index + 1
	if next_index >= _path_count:
		next_index = _path_count - 1
	var tangent: Vector2 = _path_pos[next_index] - _path_pos[p_index]
	if tangent.length_squared() < 1.0e-12:
		return Vector2(0.0, 1.0)
	return tangent.normalized()


func _project(p_position: Vector2, p_last_index: int) -> Dictionary:
	var low := maxi(0, p_last_index - 6)
	var high := mini(_path_count - 2, p_last_index + 40)
	var best := {
		"distance": INF,
		"station": 0.0,
		"lateral": 0.0,
		"index": 0,
		"half_width": 0.0,
	}
	for index in range(low, high + 1):
		var a: Vector2 = _path_pos[index]
		var b: Vector2 = _path_pos[index + 1]
		var segment := b - a
		var length_sq := segment.length_squared()
		var blend := 0.0
		if length_sq > 1.0e-12:
			blend = clampf((p_position - a).dot(segment) / length_sq, 0.0, 1.0)
		var projected := a + segment * blend
		var offset := p_position - projected
		var distance := offset.length()
		if distance < float(best["distance"]):
			var tangent := segment.normalized() if length_sq > 1.0e-12 else Vector2(0.0, 1.0)
			var right := Vector2(tangent.y, -tangent.x)
			best = {
				"distance": distance,
				"station": lerpf(float(_path_s[index]), float(_path_s[index + 1]), blend),
				"lateral": offset.dot(right),
				"index": index,
				"half_width": lerpf(float(_path_width[index]), float(_path_width[index + 1]), blend) * 0.5,
			}
	return best


func _compact_run(p_run: Dictionary) -> Dictionary:
	var position: Vector2 = p_run.get("final_position_m", Vector2.ZERO)
	return {
		"label": p_run.get("label", ""),
		"lateral_m_s2": p_run.get("lateral_m_s2", 0.0),
		"completed": p_run.get("completed", false),
		"lap_time_s": p_run.get("lap_time_s", 0.0),
		"sector_splits_s": p_run.get("sector_splits_s", []),
		"gate_crossings": p_run.get("gate_crossings", []),
		"min_edge_clearance_m": p_run.get("min_edge_clearance_m", 0.0),
		"min_largest_envelope_clearance_m": p_run.get("min_largest_envelope_clearance_m", 0.0),
		"max_abs_lateral_m": p_run.get("max_abs_lateral_m", 0.0),
		"contact_ticks": p_run.get("contact_ticks", 0),
		"wall_contact_ticks": p_run.get("wall_contact_ticks", 0),
		"contacts": p_run.get("contacts", []),
		"max_speed_m_s": p_run.get("max_speed_m_s", 0.0),
		"final_speed_m_s": p_run.get("final_speed_m_s", 0.0),
		"final_position_m": [position.x, position.y],
		"ticks_committed": p_run.get("ticks_committed", 0),
		"steps_called": p_run.get("steps_called", 0),
		"limiting_section": p_run.get("limiting_section", {}),
	}


func _limiting_section(p_section_time: Dictionary, p_section_distance: Dictionary) -> Dictionary:
	var slowest := {}
	var slowest_speed := INF
	for section_id in p_section_distance:
		var distance := float(p_section_distance[section_id])
		var time := float(p_section_time.get(section_id, 0.0))
		if distance <= 0.0 or time <= 0.0:
			continue
		var average := distance / time
		if average < slowest_speed:
			slowest_speed = average
			slowest = {
				"section_id": section_id,
				"average_speed_m_s": average,
				"distance_m": distance,
				"time_s": time,
			}
	if slowest.is_empty():
		return {"section_id": "", "average_speed_m_s": 0.0, "distance_m": 0.0, "time_s": 0.0}
	return slowest


# --- Measurement checks ----------------------------------------------------


func _check_lap_measurements(c, p_conservative: Dictionary, p_aggressive: Dictionary, p_repeat: Dictionary) -> void:
	c.check(bool(p_conservative.get("completed", false)), "conservative lap completed a full flying lap")
	c.check(bool(p_aggressive.get("completed", false)), "aggressive lap completed a full flying lap")
	c.check(bool(p_repeat.get("completed", false)), "repeat conservative lap completed a full flying lap")
	for label in ["conservative", "aggressive", "conservative_repeat"]:
		var run: Dictionary = p_conservative if label == "conservative" else (p_aggressive if label == "aggressive" else p_repeat)
		var prefix: String = "reference_lap_" + String(label)
		c.check(int(run.get("ticks_committed", 0)) > 0, prefix + " committed ticks")
		c.check(int(run.get("steps_called", 0)) == int(run.get("ticks_committed", 0)), prefix + " one adapter step per committed tick")
		c.check(is_finite(float(run.get("lap_time_s", NAN))), prefix + " lap time is finite")
		c.check(float(run.get("lap_time_s", 0.0)) > 0.0, prefix + " lap time is positive")
		c.check(float(run.get("max_speed_m_s", 0.0)) <= _top_speed_m_s + 1.0e-6, prefix + " speed respects the balanced-starter top speed")
		c.check(float(run.get("min_edge_clearance_m", INF)) > 0.0, prefix + " car stayed inside the road edge")
		c.check(int(run.get("contact_ticks", 0)) == 0, prefix + " recorded no contact ticks")
		c.check(int(run.get("wall_contact_ticks", 0)) == 0, prefix + " recorded no wall-contact ticks")
		c.check(int(run.get("gate_crossings", []).size()) == _gate_stations.size(), prefix + " crossed every ordered gate")
		c.check((run.get("sector_splits_s", []) as Array).size() == SECTOR_COUNT, prefix + " produced four sector splits")
		c.measure(prefix + "_lap_time_s", float(run.get("lap_time_s", 0.0)))
		c.measure(prefix + "_sector_splits_s", run.get("sector_splits_s", []))
		c.measure(prefix + "_min_edge_clearance_m", float(run.get("min_edge_clearance_m", INF)))
		c.measure(prefix + "_max_abs_lateral_m", float(run.get("max_abs_lateral_m", 0.0)))
		c.measure(prefix + "_contact_ticks", int(run.get("contact_ticks", 0)))
		c.measure(prefix + "_wall_contact_ticks", int(run.get("wall_contact_ticks", 0)))
		c.measure(prefix + "_max_speed_m_s", float(run.get("max_speed_m_s", 0.0)))
		c.measure(prefix + "_ticks_committed", int(run.get("ticks_committed", 0)))
		c.measure(prefix + "_limiting_section", run.get("limiting_section", {}))
		c.measure(prefix + "_gate_crossing_count", int((run.get("gate_crossings", []) as Array).size()))
		c.measure(prefix + "_gate_crossings", run.get("gate_crossings", []))
		c.measure(prefix + "_contacts", run.get("contacts", []))

	var conservative_lap := float(p_conservative.get("lap_time_s", 0.0))
	var aggressive_lap := float(p_aggressive.get("lap_time_s", 0.0))
	c.check(aggressive_lap <= conservative_lap, "aggressive measured lap is not slower than conservative")
	c.measure("measured_band_s", [aggressive_lap, conservative_lap])
	c.measure("design_aim_s", DESIGN_AIM_S)
	c.measure("band_within_design_aim", aggressive_lap >= DESIGN_AIM_S[0] and conservative_lap <= DESIGN_AIM_S[1])
	c.measure("band_overlaps_design_aim", aggressive_lap <= DESIGN_AIM_S[1] and conservative_lap >= DESIGN_AIM_S[0])

	# Same-host determinism of the repeated conservative lap.
	var repeat_lap := float(p_repeat.get("lap_time_s", 0.0))
	c.close(repeat_lap, conservative_lap, REPEAT_TOLERANCE, "repeat conservative lap time matches")
	var repeat_splits: Array = p_repeat.get("sector_splits_s", [])
	var first_splits: Array = p_conservative.get("sector_splits_s", [])
	c.equal(repeat_splits.size(), first_splits.size(), "repeat sector split count matches")
	for index in range(mini(repeat_splits.size(), first_splits.size())):
		c.close(float(repeat_splits[index]), float(first_splits[index]), REPEAT_TOLERANCE, "repeat sector split %d matches" % index)
	c.close(
		float(p_repeat.get("min_edge_clearance_m", NAN)),
		float(p_conservative.get("min_edge_clearance_m", NAN)),
		REPEAT_TOLERANCE,
		"repeat minimum edge clearance matches"
	)
	c.equal(int(p_repeat.get("contact_ticks", -1)), int(p_conservative.get("contact_ticks", -2)), "repeat contact count matches")
	c.equal(int(p_repeat.get("wall_contact_ticks", -1)), int(p_conservative.get("wall_contact_ticks", -2)), "repeat wall-contact count matches")
	c.close(
		float(p_repeat.get("final_speed_m_s", NAN)),
		float(p_conservative.get("final_speed_m_s", NAN)),
		REPEAT_TOLERANCE,
		"repeat final speed matches"
	)
	c.measure("repeat_max_sector_split_delta_s", _max_split_delta(first_splits, repeat_splits))


func _max_split_delta(p_a: Array, p_b: Array) -> float:
	var worst := 0.0
	for index in range(mini(p_a.size(), p_b.size())):
		worst = maxf(worst, absf(float(p_a[index]) - float(p_b[index])))
	return worst


# --- Summary ---------------------------------------------------------------


func _summary() -> Dictionary:
	var failed_cases := 0
	for result in _case_results:
		if not bool(result["pass"]):
			failed_cases += 1
	var measured_band: Array = []
	var band_within_aim := false
	var band_overlaps_aim := false
	var conservative_value := 0.0
	var aggressive_value := 0.0
	for run in _lap_runs:
		if String(run.get("label", "")) == "conservative":
			conservative_value = float(run.get("lap_time_s", 0.0))
		elif String(run.get("label", "")) == "aggressive":
			aggressive_value = float(run.get("lap_time_s", 0.0))
	measured_band = [aggressive_value, conservative_value]
	band_within_aim = aggressive_value >= DESIGN_AIM_S[0] and conservative_value <= DESIGN_AIM_S[1]
	band_overlaps_aim = aggressive_value <= DESIGN_AIM_S[1] and conservative_value >= DESIGN_AIM_S[0]
	return {
		"schema": SUMMARY_SCHEMA,
		"pass": _total_failures == 0,
		"cases": _case_results.size(),
		"cases_passed": _case_results.size() - failed_cases,
		"checks": _total_checks,
		"checks_failed": _total_failures,
		"course_id": _course_id,
		"lap_length_m": _total_length_m,
		"path_sample_count": _path_count,
		"sector_stations_s": _sector_stations,
		"gate_stations_s": _gate_stations,
		"design_aim_s": DESIGN_AIM_S,
		"measured_band_s": measured_band,
		"band_within_design_aim": band_within_aim,
		"band_overlaps_design_aim": band_overlaps_aim,
		"runs": _lap_runs,
		"case_results": _case_results.duplicate(true),
	}


func _settle() -> void:
	for _index in range(SETTLE_FRAMES):
		await get_tree().physics_frame


func _teardown_lab(lab) -> void:
	if lab != null and is_instance_valid(lab):
		lab.queue_free()
	for _index in range(CLEANUP_FRAMES):
		await get_tree().physics_frame
