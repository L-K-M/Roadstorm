class_name SeededRaceLab
extends RefCounted
## Headless bounded seeded matrix over the committed Riviera Run route.

const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const RaceSimulation := preload("res://src/race/race_simulation.gd")

const CAR_IDS := ["car.sparrow", "car.comet", "car.slidewinder"]
const DIFFICULTIES := ["rookie", "racer", "expert"]
const MIN_MECHANICAL_FINISH_RATE := 0.99


static func load_course(p_spacing_m: float = 4.0, p_slice_length_m: float = 1000.0) -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "committed route parse failed"}
	var sampled := RoadSampler.build_uniform_table(parsed["document"], p_spacing_m)
	if not bool(sampled.get("ok", false)):
		return sampled
	var closed := RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(closed.get("ok", false)):
		return closed
	var source: RoadFrames.FrameTable = closed["frame_table"]
	var frames: Array = []
	for frame in source.frames:
		if float(frame["s"]) > p_slice_length_m:
			break
		frames.append(frame.duplicate(true))
	if frames.is_empty() or absf(float(frames.back()["s"]) - p_slice_length_m) > 1.0e-6:
		return {"ok": false, "error": "slice endpoint is not a committed frame station"}
	var slice := RoadFrames.FrameTable.make(
		source.course_id, "seeded_race_lab.riviera_slice_1000m",
		source.sample_spacing_m, p_slice_length_m, source.source_summary, frames, false
	)
	# Frames already carry committed transported poses; CourseProgress validates
	# the open slice table and derives its own samples, gates and grid.
	var course := CourseProgress.build_progress(slice, {"gate_spacing_m": 100.0})
	if not bool(course.get("ok", false)):
		return course
	return {"ok": true, "progress": course["progress"], "table": slice}


## RaceWorld's closed Riviera path: 8 m sampling and authored gates every 80 m,
## including the explicit final seam gate. No slice or synthetic finish row.
static func load_full_course() -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "committed route parse failed"}
	var sampled := RoadSampler.build_uniform_table(parsed["document"], 8.0)
	if not bool(sampled.get("ok", false)):
		return sampled
	var closed := RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(closed.get("ok", false)):
		return closed
	var table: RoadFrames.FrameTable = closed["frame_table"]
	var stations: Array[float] = [0.0]
	var station := 80.0
	while station < table.total_length_m - 80.0:
		stations.append(station)
		station += 80.0
	if table.total_length_m - stations[-1] > 100.0:
		stations.append((stations[-1] + table.total_length_m) * 0.5)
	stations.append(table.total_length_m)
	var course := CourseProgress.build_progress(table, {CourseProgress.OPTION_GATE_STATIONS_M: stations})
	if not bool(course.get("ok", false)):
		return course
	var full: CourseProgress.Progress = course["progress"]
	return {"ok": true, "progress": full, "identity": {
		"course_id": full.course_id, "closed": full.closed,
		"lap_length_m": full.lap_length_m, "gate_count": full.gate_count,
		"sample_spacing_m": table.sample_spacing_m, "source_summary": table.source_summary,
	}}


static func load_recipes() -> Dictionary:
	var recipes: Dictionary = {}
	var tuning: Dictionary = {}
	for id in CAR_IDS:
		var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % id.trim_prefix("car.")))
		if typeof(recipe) != TYPE_DICTIONARY or not str(recipe.get("car_id", "")).begins_with("car.") or not recipe.has("handling"):
			return {"ok": false, "error": "invalid committed recipe %s" % id}
		recipes[id] = recipe
		var handling: Dictionary = recipe["handling"]
		var curve: Array = []
		for point in handling["acceleration_curve"]:
			curve.append(ArcadeMotor.SpeedAccelerationPoint.make(float(point["speed_m_s"]), float(point["acceleration_m_s2"])))
		tuning[id] = ArcadeMotor.MotorTuning.make(
			curve,
			float(handling["braking_acceleration_m_s2"]),
			float(handling["drag"]["aerodynamic"]),
			float(handling["drag"]["rolling"]),
			float(handling["yaw_gain"]["grip"]),
			float(handling["max_yaw_rate_rad_s"]),
			float(handling["lateral_damping"]["grip_per_s"]),
			float(handling["reverse_trigger_speed_m_s"]),
			float(handling["reverse_hold_time_s"]),
			float(handling["reverse_acceleration_m_s2"]),
			float(handling["reverse_top_speed_m_s"]),
			float(handling["yaw_gain"]["drift"]),
			float(handling["lateral_damping"]["drift_per_s"])
		)
	var field_tuning: Dictionary = {}
	for slot in range(8):
		var id: String = CAR_IDS[slot % CAR_IDS.size()]
		field_tuning["%s.%d" % [id.trim_prefix("car."), slot / CAR_IDS.size()]] = tuning[id]
	return {"ok": true, "recipes": recipes, "tuning": field_tuning}


## The seed selects a reproducible grid permutation, so equal participant
## recipes start in genuinely different scenarios without changing their tuning.
static func participants(p_seed: int = 0) -> Array:
	var out: Array = []
	for slot in range(8):
		var id: String = CAR_IDS[slot % CAR_IDS.size()]
		out.append({"participant_id": "%s.%d" % [id.trim_prefix("car."), slot / CAR_IDS.size()], "display_name": id.trim_prefix("car."), "is_human": false, "grid_slot": slot})
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	for index in range(out.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var slot := int(out[index]["grid_slot"])
		out[index]["grid_slot"] = out[other]["grid_slot"]
		out[other]["grid_slot"] = slot
	return out


## Full-loop field. Requested slots rotate personalities with both seat and seed;
## RaceSimulation applies its seeded grid permutation on top of that request.
static func full_participants(p_seed: int) -> Array:
	var out: Array = []
	var names := ["cautious", "balanced", "assertive"]
	for slot in range(8):
		var id: String = CAR_IDS[slot % CAR_IDS.size()]
		var personality: String = names[(slot + p_seed) % names.size()]
		out.append({
			"participant_id": "%s.%d" % [id.trim_prefix("car."), slot / CAR_IDS.size()],
			"display_name": "%s.%d" % [personality, slot], "is_human": false,
			"grid_slot": slot, "personality": personality,
		})
	return out


## Mechanical completion gate, not M4.5 acceptance. Every bounded race must
## finish, every race must have a finisher, and at least 99% of entries finish.
static func mechanical_pass(p_row: Dictionary) -> bool:
	var seeds := int(p_row.get("seeds", 0))
	if seeds <= 0 or int(p_row.get("completed", 0)) != seeds or int(p_row.get("deadlocks", 0)) != 0:
		return false
	if int(p_row.get("finishers", 0)) < 1:
		return false
	return float(p_row.get("finish_rate", -1.0)) >= MIN_MECHANICAL_FINISH_RATE


static func run_batch(p_progress: CourseProgress.Progress, p_tuning: Dictionary, p_seeds: int) -> Dictionary:
	var by_difficulty: Array = []
	for difficulty in DIFFICULTIES:
		var counts := {"difficulty": difficulty, "seeds": p_seeds, "completed": 0, "deadlocks": 0, "dnf_races": 0, "dnf_cars": 0, "finishers": 0, "finish_rate": 0.0}
		var deadlock_seeds: Array = []
		for seed in range(p_seeds):
			var built := RaceSimulation.build(p_progress, participants(seed), p_tuning, {"seed": seed, "difficulty": difficulty, "laps": 1, "max_ticks": 6000, "standard_deadline_seconds": 1000000000.0, "safety_cap_seconds": 100.0})
			if not bool(built["ok"]):
				return {"ok": false, "error": str(built.get("error", "build failed"))}
			var result: Dictionary = built["simulation"].run()
			if not bool(result["ok"]):
				return result
			if result["completed"]:
				counts["completed"] += 1
			else:
				counts["deadlocks"] += 1
				deadlock_seeds.append(seed)
			if int(result["dnf_count"]) > 0:
				counts["dnf_races"] += 1
			counts["dnf_cars"] += int(result["dnf_count"])
			counts["finishers"] += int(result["finish_count"])
		counts["finish_rate"] = float(counts["finishers"]) / float(p_seeds * 8)
		counts["deadlock_seeds"] = deadlock_seeds
		counts["mechanical_pass"] = mechanical_pass(counts)
		by_difficulty.append(counts)
	return {"ok": true, "mechanical_pass": not by_difficulty.is_empty() and by_difficulty.all(func(row: Dictionary) -> bool: return bool(row["mechanical_pass"])), "difficulties": by_difficulty}
