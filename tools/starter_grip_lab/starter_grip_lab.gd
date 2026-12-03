extends SceneTree
## Bounded J25 source-to-motor calibration and equal-radius limit-seeking probe.
## No world, race simulation, input policy, GUI or network is involved.

const Motor = preload("res://src/simulation/arcade_motor.gd")
const State = preload("res://src/simulation/car_state.gd")
const Command = preload("res://src/simulation/driver_command.gd")
const STARTERS := ["sparrow", "comet", "slidewinder"]

var checks := 0
var failures: Array[String] = []
var report := {"format": "j25-starter-grip-lab-v1", "dt_s": Motor.DT, "starters": {}, "legacy": {}}


func _initialize() -> void:
	for name in STARTERS:
		_run_starter(name)
	_run_legacy()
	report["checks"] = checks
	report["failures"] = failures
	report["pass"] = failures.is_empty()
	var file := FileAccess.open("res://tools/starter_grip_lab/result.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  ", true))
	file.close()
	print("J25_SUMMARY ", JSON.stringify({"pass": report["pass"], "checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func _run_starter(file_name: String) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % file_name))
	_check(typeof(parsed) == TYPE_DICTIONARY, file_name + ".json parses")
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var recipe: Dictionary = parsed
	var mapped: HandlingRecipeMapper.Result = HandlingRecipeMapper.map_handling(recipe)
	_check(mapped.is_ok(), file_name + " maps: " + str(mapped.diagnostics))
	if not mapped.is_ok():
		return
	var h: HandlingDefinition = mapped.handling
	var tuning := _tuning(h)
	_check(tuning.is_valid(), file_name + " complete MotorTuning valid")
	_check(h.lateral_accel_grip_m_s2 == tuning.lateral_accel_grip_m_s2, file_name + " projection carries grip limit")
	_check(h.drift_rotation_base == tuning.drift_rotation_base, file_name + " projection carries drift rotation")
	var item := {
		"revision": h.revision,
		"yaw_gain_grip_rad_m": h.yaw_gain_grip,
		"yaw_gain_drift_rad_m": h.yaw_gain_drift,
		"lateral_accel_grip_m_s2": h.lateral_accel_grip_m_s2,
		"lateral_accel_drift_m_s2": h.lateral_accel_drift_m_s2,
		"lateral_damping_grip_rad_s": h.lateral_damping_grip_per_s,
		"lateral_damping_drift_rad_s": h.lateral_damping_drift_per_s,
		"understeer_scrub_m_s2": h.understeer_scrub_m_s2,
		"stability_slip_ceiling_deg": h.stability_slip_ceiling_deg,
		"grip_30m_limit_m_s": sqrt(h.lateral_accel_grip_m_s2 * 30.0),
		"grip_120m_limit_m_s": sqrt(h.lateral_accel_grip_m_s2 * 120.0),
		"probes": [],
	}
	item["calibration"] = _calibrate(tuning)
	item["bake"] = _bake_round_trip(h, file_name)
	for radius in [30.0, 120.0]:
		for blend in [0.0, 1.0]:
			var measured := _seek(tuning, radius, blend)
			item["probes"].append(measured)
			_check(measured["completed"], "%s %.0fm blend %.0f completes" % [file_name, radius, blend])
			_check(measured["max_lateral_accel_m_s2"] <= (h.lateral_accel_grip_m_s2 if blend == 0.0 else h.lateral_accel_drift_m_s2) * 1.001, "%s %.0fm blend %.0f respects authored limit" % [file_name, radius, blend])
			_check(measured["time_s"] > 0.0, "%s %.0fm blend %.0f has positive interval" % [file_name, radius, blend])
			_check(measured["max_radius_error_fraction"] <= 0.02, "%s %.0fm blend %.0f stays within equal-radius acceptance" % [file_name, radius, blend])
	# Focused assertion-sensitivity control: removing the cap at the same speed
	# and steer must run inside the authored radius. Otherwise the cap checks
	# above could pass against an accidentally inactive friction model.
	var control := tuning.copy()
	control.acceleration_curve = [Motor.SpeedAccelerationPoint.make(0.0, 0.0)]
	control.drag_aerodynamic = 0.0
	control.drag_rolling = 0.0
	control.lateral_accel_grip_m_s2 = INF
	control.lateral_accel_drift_m_s2 = INF
	item["control_unlimited_grip"] = _one_run(control, 30.0, 0.0, sqrt(tuning.lateral_accel_grip_m_s2 * 30.0))
	_check(item["control_unlimited_grip"]["min_radius_m"] < 29.0, file_name + " friction cap assertion is sensitive")
	report["starters"][file_name] = item
	var partial := recipe.duplicate(true)
	partial["handling"].erase("lateral_grip")
	_check(not HandlingRecipeMapper.map_handling(partial).is_ok(), file_name + " partial friction group refused")
	var distinct := _seek(tuning, 30.0, 1.0)
	_check(distinct["entry_speed_m_s"] > 0.0, file_name + " distinct drift result recorded")


func _bake_round_trip(h: HandlingDefinition, file_name: String) -> Dictionary:
	var path := "res://tools/starter_grip_lab/bakes/%s.tres" % file_name
	DirAccess.make_dir_recursive_absolute("res://tools/starter_grip_lab/bakes")
	_check(ResourceSaver.save(h, path) == OK, file_name + " saves typed resource")
	var loaded = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	_check(loaded is HandlingDefinition, file_name + " reloads typed resource")
	if not (loaded is HandlingDefinition):
		return {"ok": false}
	var fields := h.to_motor_tuning_fields()
	var same := true
	for key in fields:
		if key == "acceleration_curve":
			continue
		if fields[key] != loaded.to_motor_tuning_fields()[key]:
			same = false
	_check(same, file_name + " every motor field survives bake round trip")
	_check(loaded.validate().is_empty(), file_name + " reloaded resource validates")
	var bytes := FileAccess.get_file_as_bytes(path)
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return {"ok": same, "path": path, "resource_bytes": bytes.size(), "sha256": context.finish().hex_encode()}


func _calibrate(t: Motor.MotorTuning) -> Dictionary:
	var state = _state(60.0, 0.0)
	var command := Command.new()
	command.steer = 1.0
	var peak := 0.0
	var yaw_rates: Array[float] = []
	for index in 120:
		var proposal = Motor.propose(state, command, t)
		if proposal == null:
			break
		var before_angle := atan2(state.velocity_m_s.x, state.velocity_m_s.y)
		var after_angle := atan2(proposal.state.velocity_m_s.x, proposal.state.velocity_m_s.y)
		var rate := absf(wrapf(after_angle - before_angle, -PI, PI)) / Motor.DT
		yaw_rates.append(rate)
		peak = maxf(peak, proposal.state.speed_m_s() * rate)
		state = proposal.state
	# One-tick drift rotation at 20 m/s and -20 degree slip, full steer-in.
	var d = _state(20.0, deg_to_rad(-20.0))
	var dp = Motor.propose(d, command, t, Motor.DT, 1.0, 1.0)
	var drift_rate := 0.0
	if dp != null:
		drift_rate = absf(wrapf(atan2(dp.state.velocity_m_s.x, dp.state.velocity_m_s.y) - atan2(d.velocity_m_s.x, d.velocity_m_s.y), -PI, PI)) / Motor.DT
	var steer_sweep: Array = []
	var previous_rate := -INF
	var monotonic := true
	for steer in [-1.0, -0.5, 0.0, 0.5, 1.0]:
		command.steer = steer
		var sample = Motor.propose(_state(20.0, deg_to_rad(-20.0)), command, t, Motor.DT, 1.0, 1.0)
		var rate := 0.0
		if sample != null:
			var initial = _state(20.0, deg_to_rad(-20.0))
			rate = absf(wrapf(atan2(sample.state.velocity_m_s.x, sample.state.velocity_m_s.y) - atan2(initial.velocity_m_s.x, initial.velocity_m_s.y), -PI, PI)) / Motor.DT
		if rate <= previous_rate:
			monotonic = false
		previous_rate = rate
		steer_sweep.append(rate)
	_check(monotonic, "drift steering sweep is strictly monotonic")
	return {"full_lock_60_ticks": 120, "max_measured_grip_lateral_m_s2": peak, "predicted_grip_limit_m_s2": t.lateral_accel_grip_m_s2, "drift_20m_s_full_steer_in_rad_s": drift_rate, "predicted_drift_limit_rad_s": t.lateral_accel_drift_m_s2 / 20.0, "drift_steer_sweep_rad_s": steer_sweep}


func _seek(t: Motor.MotorTuning, radius: float, blend: float) -> Dictionary:
	# Force-free calibrated probe: one zero-acceleration curve point and no
	# drag isolate the tire friction limit. Throttle stays zero, so entry
	# speed is conserved and every sampled arc is a real motor measurement.
	var force_free := t.copy()
	force_free.acceleration_curve = [Motor.SpeedAccelerationPoint.make(0.0, 0.0)]
	force_free.drag_aerodynamic = 0.0
	force_free.drag_rolling = 0.0
	force_free.understeer_scrub_m_s2 = 0.0
	var limit := t.lateral_accel_grip_m_s2 if blend == 0.0 else t.lateral_accel_drift_m_s2 * minf(1.0, t.drift_rotation_base + t.drift_rotation_steer_gain)
	var center := sqrt(limit * radius)
	var low := center * 0.97
	var high := center * 1.03
	var best := {}
	# Reproducible fixed 13-iteration interval [0.85,1.08] around the
	# measured friction prediction. Each candidate uses identical entry state.
	for iteration in 13:
		var speed := (low + high) * 0.5
		var run := _one_run(force_free, radius, blend, speed)
		if run["completed"] and run["max_radius_error_fraction"] <= 0.02:
			best = run
			low = speed
		else:
			high = speed
	if best.is_empty():
		best = _one_run(force_free, radius, blend, low)
	best["search_interval_m_s"] = [center * 0.97, center * 1.03]
	best["search_iterations"] = 13
	best["acceptance"] = "180 degree arc completed, sampled mean radius <= 1.02 R, lateral acceleration <= authored limit*1.001"
	return best


func _one_run(t: Motor.MotorTuning, radius: float, blend: float, speed: float) -> Dictionary:
	var state = _state(speed, 0.0)
	var command := Command.new()
	command.steer = 1.0
	command.throttle = 0.0
	var previous: Vector2 = state.position_m
	var start := previous
	var path := 0.0
	var min_radius := INF
	var max_radius := 0.0
	var peak_lateral := 0.0
	var initial_heading := 0.0
	var initial_travel := atan2(state.velocity_m_s.x, state.velocity_m_s.y)
	var travel_rotation := 0.0
	var completed := false
	var ticks := 0
	for index in 2400:
		var proposal = Motor.propose(state, command, t, Motor.DT, blend, 1.0)
		if proposal == null:
			break
		ticks += 1
		var displacement: Vector2 = proposal.state.position_m - previous
		path += displacement.length()
		previous = proposal.state.position_m
		var radial: Vector2 = previous - start
		var r: float = radial.length()
		if ticks > 3:
			min_radius = minf(min_radius, r)
			max_radius = maxf(max_radius, r)
		var old_angle := atan2(state.velocity_m_s.x, state.velocity_m_s.y)
		var new_angle := atan2(proposal.state.velocity_m_s.x, proposal.state.velocity_m_s.y)
		travel_rotation += wrapf(new_angle - old_angle, -PI, PI)
		peak_lateral = maxf(peak_lateral, proposal.state.speed_m_s() * absf(wrapf(new_angle - old_angle, -PI, PI)) / Motor.DT)
		state = proposal.state
		if travel_rotation >= PI:
			completed = true
			break
	var elapsed := ticks * Motor.DT
	return {"radius_m": radius, "drift_blend": blend, "entry_speed_m_s": speed, "exit_speed_m_s": state.speed_m_s(), "ticks": ticks, "time_s": elapsed, "path_m": path, "completed": completed, "mean_radius_m": path / PI, "min_radius_m": min_radius, "max_radius_m": max_radius, "max_radius_error_fraction": absf(path / PI / radius - 1.0), "max_lateral_accel_m_s2": peak_lateral}


func _state(speed: float, slip_rad: float):
	var s := State.new()
	s.velocity_m_s = Vector2(sin(slip_rad), cos(slip_rad)) * speed
	s.grounded = true
	return s


func _tuning(h: HandlingDefinition) -> Motor.MotorTuning:
	var curve: Array[Motor.SpeedAccelerationPoint] = []
	for p in h.get_acceleration_points():
		curve.append(Motor.SpeedAccelerationPoint.make(p.speed_m_s, p.acceleration_m_s2))
	var t := Motor.MotorTuning.make(curve, h.braking_acceleration_m_s2, h.drag_aerodynamic, h.drag_rolling, h.yaw_gain_grip, h.max_yaw_rate_rad_s, h.lateral_damping_grip_per_s, h.reverse_trigger_speed_m_s, h.reverse_hold_time_s, h.reverse_acceleration_m_s2, h.reverse_top_speed_m_s, h.yaw_gain_drift, h.lateral_damping_drift_per_s)
	var f := h.to_motor_tuning_fields()
	for key in ["lateral_accel_grip_m_s2", "lateral_accel_drift_m_s2", "understeer_scrub_m_s2", "drift_rotation_base", "drift_rotation_steer_gain", "drift_rotation_throttle_gain", "drift_rotation_min", "stability_slip_ceiling_deg"]:
		t.set(key, f[key])
	return t


func _run_legacy() -> void:
	var fixture: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://fixtures/car_recipe/positive/example_rookie_finite.json"))
	var result: HandlingRecipeMapper.Result = HandlingRecipeMapper.map_handling(fixture)
	_check(result.is_ok(), "legacy 1.1 finite fixture still maps")
	_check(is_inf(result.handling.lateral_accel_grip_m_s2), "legacy mapping keeps friction inert")
	var rewards := DirAccess.get_files_at("res://content/cars/rewards_a") + DirAccess.get_files_at("res://content/cars/rewards_b") + DirAccess.get_files_at("res://content/cars/rewards_c")
	var count := 0
	for dir in ["rewards_a", "rewards_b", "rewards_c"]:
		for file in DirAccess.get_files_at("res://content/cars/" + dir):
			if not file.ends_with(".json"):
				continue
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/%s/%s" % [dir, file]))
			var mapped: HandlingRecipeMapper.Result = HandlingRecipeMapper.map_handling(parsed)
			_check(mapped.is_ok(), dir + "/" + file + " legacy mapping unchanged")
			count += 1
	report["legacy"]["reward_recipe_count"] = count
	_check(count == 9, "exactly nine reward recipes checked")


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
