class_name LearningBridgeFixture
extends RefCounted
## Small committed-route fixture; contains no training-library dependency.

const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const RaceSimulation := preload("res://src/race/race_simulation.gd")

const CAR_IDS := ["car.sparrow", "car.comet", "car.slidewinder"]


static func load_course(p_length_m: float = 1000.0) -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "committed route parse failed"}
	var sampled := RoadSampler.build_uniform_table(parsed["document"], 4.0)
	if not bool(sampled.get("ok", false)):
		return sampled
	var closed := RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(closed.get("ok", false)):
		return closed
	var source: RoadFrames.FrameTable = closed["frame_table"]
	var frames: Array = []
	for frame in source.frames:
		if float(frame["s"]) > p_length_m:
			break
		frames.append(frame.duplicate(true))
	if frames.is_empty() or absf(float(frames.back()["s"]) - p_length_m) > 1.0e-6:
		return {"ok": false, "error": "slice endpoint is not a committed frame station"}
	var slice := RoadFrames.FrameTable.make(source.course_id, "learning_bridge_lab.slice_%dm" % int(p_length_m),
		source.sample_spacing_m, p_length_m, source.source_summary, frames, false)
	var course := CourseProgress.build_progress(slice, {"gate_spacing_m": 100.0})
	if not bool(course.get("ok", false)):
		return course
	return {"ok": true, "progress": course["progress"]}


static func load_tuning() -> Dictionary:
	var by_car := {}
	for id in CAR_IDS:
		var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % id.trim_prefix("car.")))
		if typeof(recipe) != TYPE_DICTIONARY:
			return {"ok": false, "error": "invalid recipe"}
		var handling: Dictionary = recipe["handling"]
		var curve: Array = []
		for point in handling["acceleration_curve"]:
			curve.append(ArcadeMotor.SpeedAccelerationPoint.make(float(point["speed_m_s"]), float(point["acceleration_m_s2"])))
		by_car[id] = ArcadeMotor.MotorTuning.make(curve,
			float(handling["braking_acceleration_m_s2"]), float(handling["drag"]["aerodynamic"]),
			float(handling["drag"]["rolling"]), float(handling["yaw_gain"]["grip"]),
			float(handling["max_yaw_rate_rad_s"]), float(handling["lateral_damping"]["grip_per_s"]),
			float(handling["reverse_trigger_speed_m_s"]), float(handling["reverse_hold_time_s"]),
			float(handling["reverse_acceleration_m_s2"]), float(handling["reverse_top_speed_m_s"]),
			float(handling["yaw_gain"]["drift"]), float(handling["lateral_damping"]["drift_per_s"]))
	var tuning := {}
	for slot in range(8):
		var id: String = CAR_IDS[slot % CAR_IDS.size()]
		tuning["%s.%d" % [id.trim_prefix("car."), slot / CAR_IDS.size()]] = by_car[id]
	return {"ok": true, "tuning": tuning}


static func participants() -> Array:
	var out: Array = []
	for slot in range(8):
		var id: String = CAR_IDS[slot % CAR_IDS.size()]
		out.append({"participant_id": "%s.%d" % [id.trim_prefix("car."), slot / CAR_IDS.size()],
			"display_name": id.trim_prefix("car."), "is_human": false, "grid_slot": slot})
	return out


static func make_bridge(p_length_m: float = 1000.0, p_options: Dictionary = {}) -> Dictionary:
	var course := load_course(p_length_m)
	if not bool(course.get("ok", false)):
		return course
	var recipes := load_tuning()
	if not bool(recipes.get("ok", false)):
		return recipes
	var options := {"laps": 1, "difficulty": "racer", "max_ticks": 36000,
		"countdown_seconds": 0.0, "safety_cap_seconds": 600.0}
	options.merge(p_options, true)
	return RaceTrainingBridge.configure(course["progress"], participants(), recipes["tuning"],
		"sparrow.0", options)
