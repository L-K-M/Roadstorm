extends SceneTree
## Development-only measured lap lab. Real RaceSimulation/ArcadeMotor/RaceRules
## and production gate sessions; no rendered/scene or Jolt fidelity claim.

const Sim := preload("res://src/race/race_simulation.gd")
const Course := preload("res://src/course/course_progress.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const Handling := preload("res://src/data/handling_recipe_mapper.gd")
const Recipe := preload("res://src/race/race_recipe_tuning.gd")
const Timed := preload("res://src/modes/time_attack_race.gd")
const Arcade := preload("res://src/modes/arcade_rush_timer.gd")
const ArcadeDrive := preload("res://src/modes/arcade_rush_race.gd")
const ID := "reference.human"
const DEFAULT_CARS := ["car.balanced_starter", "car.sparrow"]
const DEFAULT_COURSE := "course.riviera_run"
const POLICY := "reference-lap-lab.route-local.v2"
const ASSISTS := "standard"
const ATTEMPTS := 5
const MAX_TICKS := 54000
const CALIBRATION_POLICY := "reference-lap-lab.route-local.v2+mistake.brake-steer.v1"
const MISTAKE_DELAY_FRACTION := 0.25
const MISTAKE_TICKS := 30

var failures: Array[String] = []
var output_dir := ""
var course_id := DEFAULT_COURSE

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr("REFERENCE_LAP_FAIL ", message)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or args.size() > 4:
		printerr("Reference lap lab requires output directory, then optional course and car IDs.")
		quit(2)
		return
	output_dir = args[0]
	course_id = args[1] if args.size() > 1 else DEFAULT_COURSE
	if args.size() > 1 and args[-1] == "--rush-calibration":
		args.remove_at(args.size() - 1)
		_run_calibration(args)
		return
	var cars: Array = [args[2]] if args.size() > 2 else DEFAULT_CARS
	var source_sha := FileAccess.get_file_as_string("res://../source-sha.txt").strip_edges()
	var engine := OS.get_processor_count()
	var result := {
		"schema": "roadstorm.reference_lap_lab.development.v1", "status": "development_only",
		"source_sha": source_sha, "engine": Engine.get_version_info()["string"],
		"backend": "kinematic ArcadeMotor; not Jolt", "renderer": "headless, no rendering",
		"physics_hz": 60, "drift_phase_revision": RaceDriftPhase.RULE_REVISION, "platform": OS.get_name(), "processor_count": engine,
		"course_id": course_id, "cars_requested": cars, "policy": POLICY, "assists": ASSISTS,
		"configuration": "stock 0/0/0", "countdown_seconds": 3.0,
		"attempts_requested_per_mode_car": ATTEMPTS, "settings": {
			"lateral_gain": 0.14, "heading_gain": 0.8, "lateral_speed_gain": 0.09,
			"max_steer": 1.0, "lateral_accel_m_s2": 4.5,
			"braking_m_s2": 6.0, "preview_m": 120.0, "preview_step_m": 10.0,
			"straight_speed_cap_m_s": 46.0, "minimum_corner_speed_m_s": 10.0,
			"handbrake": false, "difficulty_planner": "unused; human override every tick",
			"start": {"time_attack": "90 m run-up, flying", "arcade_rush": "0 m seam, standing"},
			"timer": "ArcadeRushTimer, fixed development-only allowance; development timeout only",
			"timing_gates": "Time Attack: every ordered validation gate; Arcade Rush: quarter distances plus finish",
		},
		"attempts": [], "warmups": [], "series": [], "failure_probes": [], "limitations": [
			"Development reference only; not a frozen BENCHMARKS calibration record.",
			"Kinematic scene-free simulation, not Jolt collision physics or a rendered game run.",
			"Arcade Rush is measured through the production timer and race simulation; EventConfig has no arcade mode.",
			"Five attempts use the same disclosed fixed seed and are deterministic repeats, not statistical independent samples.",
			"Standard is disclosed metadata; MotorTuning contains no switchable assist parameter and no human assist comparison is claimed.",
			"Sector gates are lab-selected quarters, not authored final production timing gates.",
			"Aborts and misses are retained and excluded from clean medians, never deleted or replaced.",
		],
	}
	var progress = _load_course()
	if progress == null:
		printerr("Unknown or invalid closed course: " + course_id)
		quit(2)
		return
	for car_id in cars:
		var recipe_path := _recipe_path(car_id)
		var tuning = _load_tuning(recipe_path)
		if tuning == null:
			printerr("Unknown or invalid stock car: " + str(car_id))
			quit(2)
			return
		var recipe_sha := FileAccess.get_sha256(recipe_path)
		for mode in ["time_attack", "arcade_rush"]:
			result["warmups"].append(_attempt(mode, progress, tuning, car_id, recipe_sha, source_sha, 0))
			var clean: Array = []
			for attempt in range(1, ATTEMPTS + 1):
				var record := _attempt(mode, progress, tuning, car_id, recipe_sha, source_sha, attempt)
				result["attempts"].append(record)
				if bool(record["clean"]):
					clean.append(record)
			var times: Array = clean.map(func(x): return float(x["elapsed_us"]))
			times.sort()
			var summary := {"car_id": car_id, "mode": mode, "requested": ATTEMPTS,
				"clean": clean.size(), "aborted": ATTEMPTS - clean.size(),
				"clean_attempt_ids": clean.map(func(x): return int(x["attempt"])),
				"policy": POLICY, "assists": ASSISTS, "recipe_sha256": recipe_sha}
			if not times.is_empty():
				summary["median_us"] = int(times[times.size() / 2]) if times.size() % 2 == 1 else int(round((float(times[times.size()/2-1]) + float(times[times.size()/2])) / 2.0))
				summary["min_us"] = int(times[0])
				summary["max_us"] = int(times[-1])
				summary["clean_elapsed_us"] = times
				summary["clean_sector_us"] = clean.map(func(x): return x["sector_us"])
			result["series"].append(summary)
	var probe_car: String = cars[0]
	var probe_recipe := _recipe_path(probe_car)
	var probe_tuning = _load_tuning(probe_recipe)
	for mode in ["time_attack", "arcade_rush"]:
		result["failure_probes"].append(_attempt(mode, progress, probe_tuning, probe_car,
			FileAccess.get_sha256(probe_recipe), source_sha, 1, true))
	var file := FileAccess.open(output_dir.path_join("measurements.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(result, "\t") + "\n")
	file.close()
	print("REFERENCE_LAP_RESULT ", JSON.stringify({"failures": failures, "clean": result["series"], "output": output_dir}))
	quit(0 if failures.is_empty() else 1)

func _run_calibration(args: Array) -> void:
	output_dir = args[0]
	course_id = args[1] if args.size() > 1 else DEFAULT_COURSE
	var cars: Array = [args[2]] if args.size() > 2 else [DEFAULT_CARS[0]]
	var source_sha := FileAccess.get_file_as_string("res://../source-sha.txt").strip_edges()
	var result := _base_result(source_sha, cars)
	result["schema"] = "roadstorm.arcade_rush_calibration.development.v1"
	result["policy"] = CALIBRATION_POLICY
	result["attempts_requested_per_car"] = ATTEMPTS + 4
	result["mistake_model"] = {
		"id": "brake-steer.v1", "ordinary_proxy": true, "human_observation": false,
		"description": "Once per lap, 0.5 s after entering a sector's inner 75%, release throttle, apply 0.60 brake and add 0.45 steer for 30 racing ticks, then restore the clean controller.",
		"delay_fraction_of_sector": MISTAKE_DELAY_FRACTION, "duration_ticks": MISTAKE_TICKS,
		"throttle": 0.0, "brake": 0.6, "steer_add": 0.45,
		"selection": "One sector per attempt, sectors 0 through 3; same clean command immediately before and after."
	}
	var progress = _load_course()
	if progress == null:
		printerr("Unknown or invalid closed course: " + course_id)
		quit(2)
		return
	for car_id in cars:
		var recipe_path := _recipe_path(car_id)
		var tuning = _load_tuning(recipe_path)
		if tuning == null:
			printerr("Unknown or invalid stock car: " + str(car_id))
			quit(2)
			return
		var recipe_sha := FileAccess.get_sha256(recipe_path)
		result["warmups"].append(_attempt("arcade_rush", progress, tuning, car_id, recipe_sha, source_sha, 0))
		var clean: Array = []
		for attempt in range(1, ATTEMPTS + 1):
			var record := _attempt("arcade_rush", progress, tuning, car_id, recipe_sha, source_sha, attempt)
			result["attempts"].append(record)
			if bool(record["clean"]):
				clean.append(record)
		var mistakes: Array = []
		for sector in range(4):
			var record := _attempt("arcade_rush", progress, tuning, car_id, recipe_sha, source_sha, sector + 1, false, sector)
			result["attempts"].append(record)
			mistakes.append(record)
		var summary := _summarize_calibration(car_id, clean, mistakes)
		result["series"].append(summary)
		if clean.size() != ATTEMPTS or mistakes.any(func(x): return not bool(x.get("clean", false)) or not bool(x.get("mistake_applied", false))):
			_check(false, "calibration requires five clean laps and four completed ordinary-mistake laps for " + car_id)
	var file := FileAccess.open(output_dir.path_join("measurements.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(result, "\t") + "\n")
	file.close()
	print("REFERENCE_LAP_RESULT ", JSON.stringify({"failures": failures, "clean": result["series"], "output": output_dir}))
	quit(0 if failures.is_empty() else 1)

func _base_result(source_sha: String, cars: Array) -> Dictionary:
	return {
		"source_sha": source_sha, "source_revision": FileAccess.get_file_as_string("res://../source-revision.txt").strip_edges(),
		"engine": Engine.get_version_info()["string"],
		"backend": "kinematic ArcadeMotor; not Jolt", "renderer": "headless, no rendering",
		"physics_hz": 60, "drift_phase_revision": RaceDriftPhase.RULE_REVISION, "platform": OS.get_name(), "processor_count": OS.get_processor_count(),
		"course_id": course_id, "cars_requested": cars, "policy": POLICY, "assists": ASSISTS,
		"configuration": "stock 0/0/0", "countdown_seconds": 3.0,
		"attempts": [], "warmups": [], "series": [], "failure_probes": [],
		"limitations": [
			"Development kinematic measurement, not Jolt, rendered gameplay, human review or release calibration.",
			"The mistake is a reproducible ordinary-control proxy, not a measured human error distribution.",
			"Five clean repeats share one fixed seed; Expert variation is observed controller repeatability, not player variance.",
			"Lab quarter sectors follow ArcadeRushRace; they are not authored final production timing gates.",
			"Aborts and misses remain explicit and are never replaced with successful runs."
		],
	}

func _summarize_calibration(car_id: String, clean: Array, mistakes: Array) -> Dictionary:
	var sector_times: Array = []
	for index in range(4):
		var values: Array = clean.map(func(x): return int(x["sector_us"][index]))
		values.sort()
		sector_times.append(values)
	var reference: Array[int] = []
	var rookie_margin: Array[int] = []
	var expert_variation: Array[int] = []
	for index in range(4):
		var values: Array[int] = []
		for value in sector_times[index]:
			values.append(int(value))
		reference.append(values[2])
		var measured_loss := int(mistakes[index]["sector_us"][index]) - values[2]
		rookie_margin.append(maxi(0, measured_loss))
		expert_variation.append(values[-1] - values[0])
	return {
		"car_id": car_id, "mode": "arcade_rush", "requested": 5, "clean": clean.size(),
		"aborted": 5 - clean.size(), "clean_attempt_ids": clean.map(func(x): return int(x["attempt"])),
		"policy": CALIBRATION_POLICY, "assists": ASSISTS,
		"recipe_sha256": clean[0]["recipe_sha256"] if not clean.is_empty() else "",
		"reference_sector_us": reference, "clean_sector_us": clean.map(func(x): return x["sector_us"]),
		"measured_rookie_mistake_margin_us": rookie_margin,
		"measured_expert_variation_us": expert_variation,
		"derivation": {
			"reference": "Median of five clean standing-start sector times, microseconds.",
			"rookie": "max(0, completed brake-steer mistake sector time - clean median sector time).",
			"expert": "max(clean sector time) - min(clean sector time) across the same five clean repeats.",
			"rounding": "Timer production rule: round_half_up((factor * reference_us + margin_us) / 1000) to milliseconds; Rookie factor 1.20, Expert 1.02."
		},
		"mistake_attempt_ids": mistakes.map(func(x): return int(x["attempt"])),
		"mistake_sector_us": mistakes.map(func(x): return x["sector_us"]),
		"mistake_deltas_us": mistakes.map(func(x): return int(x["sector_us"][int(x["mistake_sector"])]) - reference[int(x["mistake_sector"])]),
		"candidate_budgets_ms": {
			"rookie": _budgets(reference, rookie_margin, 1.20),
			"expert": _budgets(reference, expert_variation, 1.02)
		}
	}

func _budgets(reference: Array[int], margins: Array[int], factor: float) -> Array[int]:
	var budgets: Array[int] = []
	for index in range(4):
		budgets.append(int(floor((factor * float(reference[index]) + float(margins[index])) / 1000.0 + 0.5)))
	return budgets

func _load_course():
	var catalog = JSON.parse_string(FileAccess.get_file_as_string("res://content/courses/catalog.json"))
	var entry
	for candidate in catalog["entries"]:
		if candidate["course_id"] == course_id:
			entry = candidate
	if entry == null:
		return null
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://" + entry["source_path"]))
	if not parsed.get("ok", false):
		return null
	var sampled: Dictionary = Sampler.build_uniform_table(parsed["document"], 8.0)
	if not sampled.get("ok", false):
		return null
	var frames: Dictionary = Frames.build_closed_frame_table(sampled["table"])
	if not frames.get("ok", false):
		return null
	var stations: Array[float] = [0.0]
	var station := 80.0
	var total: float = frames["frame_table"].total_length_m
	while station < total - 80.0:
		stations.append(station)
		station += 80.0
	if total - stations[-1] > 100.0:
		stations.append((stations[-1] + total) * 0.5)
	stations.append(total)
	var built: Dictionary = Course.build_progress(frames["frame_table"], {Course.OPTION_GATE_STATIONS_M: stations})
	if not built.get("ok", false):
		return null
	var p: Course.Progress = built["progress"]
	p.set_meta(&"course_revision", entry["revision"])
	p.set_meta(&"course_source_sha256", entry["file_sha256"])
	p.set_meta(&"course_lap_length_m", total)
	return p

func _recipe_path(car_id: String) -> String:
	var root := "res://"
	var catalog := CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), root)
	if not catalog.get("ok", false):
		return ""
	var entry := CarCatalog.entry_by_id(catalog["entries"], car_id)
	return root.path_join(entry["source_path"]) if not entry.is_empty() else ""


func _load_tuning(recipe_path: String):
	if recipe_path.is_empty():
		return null
	var recipe: Variant = JSON.parse_string(FileAccess.get_file_as_string(recipe_path))
	if not recipe is Dictionary:
		return null
	var mapped = Handling.map_handling(recipe)
	if not mapped.is_ok():
		return null
	return Recipe.from_handling(mapped.handling)

func _attempt(mode: String, progress, tuning, car_id: String, recipe_sha: String, source_sha: String, attempt: int, failure_probe := false, mistake_sector := -1) -> Dictionary:
	var built: Dictionary = Sim.build(progress, [{"participant_id": ID, "is_human": true, "grid_slot": 0}], {ID: tuning}, {
		"seed": 20261203, "laps": 1, "tick_rate_hz": 60.0, "countdown_seconds": 3.0,
		"drift_phase_revision": RaceDriftPhase.RULE_REVISION,
		"max_ticks": MAX_TICKS, "finish_policy": "wait_for_humans", "seeded_grid": false,
		"standard_finish_deadline_seconds": 45.0, "wait_for_humans_deadline_seconds": 900.0,
		"safety_cap_seconds": 900.0,
	})
	if not built.get("ok", false):
		return {"mode": mode, "car_id": car_id, "attempt": attempt, "clean": false, "abort_reason": "simulation_build"}
	var sim: Sim = built["simulation"]
	var record := {"schema": "roadstorm.reference_lap_lab.attempt.v1", "status": "development_only",
		"mode": mode, "car_id": car_id, "attempt": attempt, "seed": 20261203,
		"source_sha": source_sha, "recipe_sha256": recipe_sha, "policy": CALIBRATION_POLICY if mistake_sector >= 0 else POLICY,
		"configuration_hash": JSON.stringify({"engine": 0, "tires": 0, "chassis": 0}).sha256_text(),
		"course_revision": progress.get_meta(&"course_revision"), "course_source_sha256": progress.get_meta(&"course_source_sha256"),
		"bindings": {
			"event_config_revision": "absent: ArcadeRushRace adapter; EventConfig has no arcade mode",
			"race_simulation_sha256": FileAccess.get_sha256("res://src/race/race_simulation.gd"),
			"motor_sha256": FileAccess.get_sha256("res://src/simulation/arcade_motor.gd"),
			"motor_adapter_sha256": FileAccess.get_sha256("res://src/simulation/motor_body_adapter.gd"),
			"handling_mapper_sha256": FileAccess.get_sha256("res://src/data/handling_recipe_mapper.gd"),
			"timer_sha256": FileAccess.get_sha256("res://src/modes/arcade_rush_timer.gd"),
			"rush_adapter_sha256": FileAccess.get_sha256("res://src/modes/arcade_rush_race.gd")
		},
		"clean": false, "abort_reason": "", "crossings": [], "recovery_count": 0,
		"off_corridor_ticks": 0, "wrong_way_ticks": 0, "numerical_error": false,
		"start_distance_m": 0.0, "start_lateral_m": 0.0, "start_speed_m_s": 0.0,
		"failure_probe": failure_probe, "mistake_sector": mistake_sector,
		"mistake_applied": false, "mistake_applied_ticks": 0, "mistake_start_station_m": -1.0,
		"mistake_commands": [], "finish_distance_m": 0.0, "elapsed_us": 0, "sector_us": [],
		"speed_samples_m_s": [], "max_abs_lateral_m": 0.0}
	var rush: ArcadeRushRace
	var timed = null
	var crossing_indices: Array[int] = []
	var total: float = progress.lap_length_m
	if mode == "time_attack":
		var started: Dictionary = Timed.start(sim, ID, {
			"mode": "time_attack", "car_id": car_id, "configuration": "stock", "configuration_hash": record["configuration_hash"],
			"assists": ASSISTS, "course_id": course_id, "course_revision": record["course_revision"],
			"handling_revision": recipe_sha, "engine_revision": "ArcadeMotor-current",
		})
		if not started.get("ok", false):
			record["abort_reason"] = "time_attack_start"
			record["setup_error"] = started.get("error", "")
			return record
		timed = started["drive"]
		crossing_indices = [0]
		for gate_index in range(1, progress.gates.size() - 1):
			crossing_indices.append(gate_index)
		crossing_indices.append(0)
	else:
		# Adapter-level standing-start Arcade Rush. EventConfig has no arcade mode.
		# Four deliberately generous fixed sectors are measured without using their values as a pace target.
		var reference := {"schema": Arcade.REFERENCE_SCHEMA, "revision": "development-lab-fixed-budgets.v1",
			"provenance": "Reference lap lab; fixed non-calibration development timer", "binding": {
				"mode": "arcade_rush", "course_id": course_id, "car_id": car_id, "laps": 1,
				"configuration": "stock", "difficulty": "rookie", "start": "standing", "assists": ASSISTS,
				"engine_revision": "ArcadeMotor-current", "handling_revision": recipe_sha,
				"course_revision": record["course_revision"], "reference_driver_revision": POLICY,
			}, "sector_us": [1000000, 1000000, 1000000, 1000000], "mistake_margin_us": [0, 0, 0, 0]}
		# 1200 s per sector; explicit development-only timeout.
		for i in range(4):
			reference["sector_us"][i] = 1000000000
		var opened := ArcadeDrive.start(sim, ID, reference["binding"], reference)
		if not opened.get("ok", false):
			record["abort_reason"] = "arcade_timer_start"
			return record
		rush = opened["drive"]
	var runtime: Sim.CarRuntime = sim.cars[ID]
	record["start_distance_m"] = runtime.distance_m
	record["start_lateral_m"] = runtime.lateral_m
	record["start_speed_m_s"] = runtime.car.forward_speed_m_s()
	var previous_distance := runtime.distance_m
	var previous_lateral := runtime.lateral_m
	var previous_recovery := runtime.recovery_count
	var terminal: Dictionary = {}
	var started_running := false
	var last_tick_end_us := 0
	for tick in range(MAX_TICKS + 240):
		if sim.state.phase == Sim.RaceState.Phase.GRID:
			sim.state.begin_countdown()
			continue
		if sim.state.is_finished:
			break
		started_running = true
		var command := _command(sim, runtime, tuning)
		if failure_probe:
			command = DriverCommand.create(1.0, 1.0, 0.0, false, false)
		if mistake_sector >= 0:
			var sector_length: float = progress.lap_length_m / 4.0
			var trigger: float = sector_length * (float(mistake_sector) + MISTAKE_DELAY_FRACTION)
			if not record["mistake_applied"] and runtime.distance_m >= trigger:
				record["mistake_applied"] = true
				record["mistake_start_station_m"] = trigger
				record["mistake_start_tick"] = sim.state.race_ticks
				record["mistake_observed_start_distance_m"] = runtime.distance_m
			if record["mistake_applied"] and record["mistake_applied_ticks"] < MISTAKE_TICKS:
				command = DriverCommand.create(clampf(command.steer + 0.45, -1.0, 1.0), 0.0, 0.6, false, false)
				record["mistake_applied_ticks"] += 1
				record["mistake_commands"].append({"tick": sim.state.race_ticks, "steer": command.steer, "throttle": command.throttle, "brake": command.brake})
		var stepped: Dictionary = sim._step_tick({ID: {"steer": command.steer, "throttle": command.throttle, "brake": command.brake, "handbrake": command.handbrake}})
		if not stepped.get("ok", false):
			record["abort_reason"] = "step_refused"
			record["step_error"] = stepped.get("error", "")
			break
		var tick_start_us := roundi(float(sim.state.race_ticks - 1) * 1000000.0 / sim.state.tick_rate_hz)
		var tick_end_us := roundi(float(sim.state.race_ticks) * 1000000.0 / sim.state.tick_rate_hz)
		var crossings: Array[Dictionary] = []
		if rush != null:
			terminal = rush.consume_committed_tick()
			crossings = rush.last_crossings
		elif runtime.recovery_count != previous_recovery:
			crossings.append({"gate_index": 0, "crossing_time_us": tick_end_us, "motion_kind": 1})
		elif runtime.distance_m > previous_distance:
			var targets: Array = crossing_indices.duplicate()
			for ordinal in targets.size():
				var gate_index: int = targets[ordinal]
				var gate_index_physical := 0 if gate_index == 0 else gate_index
				var gate: Course.Gate = progress.gate(gate_index_physical)
				var target: float = gate.station_s
				if ordinal == crossing_indices.size() - 1:
					target = total
				if previous_distance < target and runtime.distance_m >= target:
					var fraction := (target - previous_distance) / (runtime.distance_m - previous_distance)
					var lateral := lerpf(previous_lateral, runtime.lateral_m, fraction)
					var sample := {"gate_index": 0 if mode == "time_attack" and gate_index == 0 else ordinal,
						"crossing_time_us": tick_start_us + roundi(float(tick_end_us - tick_start_us) * fraction),
						"motion_kind": 0}
					var width: float = gate.width_m
					if absf(lateral) > width * 0.5:
						record["abort_reason"] = "missed_gate_width"
					else:
						crossings.append(sample)
		if timed != null:
			terminal = timed.consume_committed_tick()
		if terminal.get("ok", true) == false:
			record["abort_reason"] = "timing_tick_refused"
			record["step_error"] = terminal.get("error", "")
			break
		for sample in crossings:
			if sample.get("motion_kind", 0) == 0:
				record["crossings"].append(sample)
		record["recovery_count"] = runtime.recovery_count
		if not runtime.last_rules.is_empty():
			record["off_corridor_ticks"] += 0 if runtime.last_rules["on_corridor"] else 1
			record["wrong_way_ticks"] += 1 if runtime.last_rules["wrong_way"] else 0
		record["max_abs_lateral_m"] = maxf(record["max_abs_lateral_m"], absf(runtime.lateral_m))
		record["speed_samples_m_s"].append(snappedf(runtime.car.forward_speed_m_s(), 0.001))
		if not runtime.car.is_finite() or not is_finite(runtime.distance_m) or not is_finite(runtime.lateral_m):
			record["numerical_error"] = true
			record["abort_reason"] = "nonfinite_state"
			break
		last_tick_end_us = tick_end_us
		previous_distance = runtime.distance_m
		previous_lateral = runtime.lateral_m
		previous_recovery = runtime.recovery_count
		if failure_probe and tick >= 600:
			record["abort_reason"] = "forced_full_lock_probe"
			break
		if not terminal.is_empty() and terminal.get("state", "") in ["completed", "invalid", "succeeded", "failed"]:
			break
		if runtime.recovery_count > 0:
			record["abort_reason"] = "reset_or_recovery"
			break
		if record["off_corridor_ticks"] > 0 or record["wrong_way_ticks"] > 0:
			record["abort_reason"] = "off_corridor_or_wrong_way"
			break
	record["finish_distance_m"] = runtime.distance_m
	record["race_ticks"] = sim.state.race_ticks
	record["terminal"] = terminal
	var state := str(terminal.get("state", ""))
	if mode == "time_attack":
		record["clean"] = state == "completed" and record["recovery_count"] == 0 and record["off_corridor_ticks"] == 0 and record["wrong_way_ticks"] == 0
		record["elapsed_us"] = int(terminal.get("lap_time_us", 0))
	else:
		record["clean"] = state == "succeeded" and record["recovery_count"] == 0 and record["off_corridor_ticks"] == 0 and record["wrong_way_ticks"] == 0 and record["crossings"].size() == 4
		record["elapsed_us"] = int(record["crossings"][-1]["crossing_time_us"]) if record["crossings"].size() == 4 else last_tick_end_us
	if record["clean"]:
		# Deduplicate any coincident seam records without discarding distinct evidence.
		var unique_crossings: Array = []
		for crossing in record["crossings"]:
			if unique_crossings.is_empty() or unique_crossings.back() != crossing:
				unique_crossings.append(crossing)
		record["crossings"] = unique_crossings
		var previous := int(record["crossings"][0]["crossing_time_us"]) if mode == "time_attack" else 0
		var sector_crossings: Array = record["crossings"] if mode == "arcade_rush" else record["crossings"].slice(1)
		for crossing in sector_crossings:
			var value := int(crossing["crossing_time_us"])
			record["sector_us"].append(value - previous)
			previous = value
	else:
		if record["abort_reason"].is_empty():
			record["abort_reason"] = "timeout" if state.is_empty() or state == "running" else state
	_check(not record["numerical_error"], "%s %s attempt %d finite" % [mode, car_id, attempt])
	return record

func _command(sim: Sim, runtime: Sim.CarRuntime, tuning) -> DriverCommand:
	# RaceSimulation transports the local road frame as station increases.
	# Correct lateral and heading errors in that frame. Applying a world
	# lookahead bearing here would also steer through corners already
	# represented by the moving frame.
	var car := runtime.car
	var steer := clampf(-0.14 * runtime.lateral_m - 0.8 * car.heading_rad
		- 0.09 * car.lateral_speed_m_s(), -1.0, 1.0)
	var cap := minf(46.0, float(tuning.acceleration_curve.back().speed_m_s))
	var allowed := cap
	for ahead in range(0, 121, 10):
		var curvature := absf(sim._curvature_at(runtime.station_m + ahead)) / Sim.CURVATURE_SCALE_M
		var corner := sqrt(4.5 / curvature) if curvature > 0.00001 else cap
		corner = clampf(corner, 10.0, cap)
		allowed = minf(allowed, sqrt(corner * corner + 12.0 * float(ahead)))
	var error := allowed - car.forward_speed_m_s()
	return DriverCommand.create(steer, clampf(error * 0.6, 0.0, 1.0),
		clampf(-error, 0.0, 1.0), 0.0)
