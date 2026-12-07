class_name FourViewBudgetLab
extends RefCounted
## Bounded real-renderer capture for eight committed cars and four views.
##
## Cars are real DriveLab scenes on one shared committed HandlingLab sweeper.
## Their automatic simulation and audio presentation are disabled: this is a
## rendering capture, not another physics or audio-mix measurement. The shared
## road is the only route section available to DriveLab at this revision.
##
## Course mode (`p_course_id` non-empty) renders a catalogued course instead,
## built from RaceWorld's course inputs: catalog source, 8 m sampling,
## RaceWorld gate stations, `CourseSceneInstance.instantiate_with_look(...,
## MULTIMESH)`, the course environment and sun, the authored landmarks and the
## horizon ground. It does not apply RaceWorld's course spectacles: on Riviera
## it keeps the 11 trees RaceWorld clears in front of the finish stands and
## shows no aircraft, flags, boats or spectators. Collision bodies are removed
## as in the course look lab. The sweeper world
## stays loaded but hidden because each DriveLab reads its straight spec from
## it. The four cameras chase car pairs at lap fractions 0, 1/4, 1/2 and 3/4
## so each view sees different scenery; the one-view control keeps lap
## fraction 0.

const DriveScene := preload("res://scenes/laboratory/drive_lab.tscn")
const HandlingScene := preload("res://scenes/laboratory/handling_lab.tscn")
const AdapterScript := preload("res://src/simulation/motor_body_adapter.gd")
const DriveScript := preload("res://src/laboratory/drive_lab.gd")
const RigScript := preload("res://src/presentation/four_view_rig.gd")
const CourseCommon := preload("res://tools/course_look_lab/course_look_lab_common.gd")
const CourseInstance := preload("res://src/course/course_scene_instance.gd")
const CourseLandmarks := preload("res://src/course/course_landmark_builder.gd")
const CourseHorizon := preload("res://src/course/course_horizon.gd")
const CourseLook := preload("res://src/course/course_look.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const COURSE_LAP_FRACTIONS: Array[float] = [0.0, 0.25, 0.5, 0.75]
const COURSE_CAMERA_BACK_M := 6.0
const COURSE_CAMERA_HEIGHT_M := 3.0
const COURSE_LOOK_AHEAD_M := 12.0
const COURSE_CAR_AHEAD_M := 10.0
const WINDOW_SIZE := Vector2(1920, 1080)
const WARMUP_FRAMES := 30
const DEFAULT_FRAMES := 120
const MAX_FRAMES := 600
const CAR_COUNT := 8
const CLEARANCE := 0.02
## BENCHMARKS.md commits no numeric rendering thresholds. These diagnostic
## ceilings deliberately exercise the 60 Hz frame target and make the failure
## probe meaningful; they are not an M3.5 rendering-budget freeze.
const PROVISIONAL_FRAME_BUDGET_MS := 1000.0 / 60.0
const PROVISIONAL_DRAW_BUDGET_PER_VIEW := 1000
const PROVISIONAL_TRIANGLE_BUDGET_PER_VIEW := 1000000

var holder: Node3D
var rig: FourViewRig
var cars: Array[DriveLab] = []
var frames: Array[float] = []
var samples: Array = []
var last_frame_us := 0
var warmup := WARMUP_FRAMES
var _warmup_remaining := WARMUP_FRAMES
var requested_frames := DEFAULT_FRAMES
var case_name := "four_view"
var expect_failure := false
var source_revision := ""
var course_id := ""
var course_record := {}
var error := ""


func setup(p_holder: Node3D, p_frames: int, p_case: String, p_expect_failure: bool, p_revision: String, p_course_id: String = "") -> bool:
	holder = p_holder
	requested_frames = clampi(p_frames, 1, MAX_FRAMES)
	case_name = p_case
	expect_failure = p_expect_failure
	source_revision = p_revision
	course_id = p_course_id
	if DisplayServer.get_name() == "headless":
		error = "no_real_renderer: headless uses the dummy renderer; rendering was not measured"
		return false
	var world := HandlingScene.instantiate() as Node3D
	world.name = "SharedHandlingLab"
	holder.add_child(world)
	for index in CAR_COUNT:
		var car := DriveScene.instantiate() as DriveLab
		if car == null:
			error = "DriveLab scene failed to instantiate"
			return false
		car.name = "BudgetCar%d" % index
		holder.add_child(car)
		var own_world := car.get_node_or_null("HandlingLab") as Node3D
		if own_world != null:
			car.remove_child(own_world)
			own_world.free()
		car.set("_lab", world)
		var spec_error: String = car._read_straight_spec()
		if not spec_error.is_empty():
			error = spec_error
			return false
		car.set_auto_tick(false)
		car.set_process(false)
		car.set_physics_process(false)
		# Audio is not mixed in this rendering capture; avoid idle voices and
		# dummy/windowed audio startup obscuring the render loop.
		if car.feedback_player != null:
			car.feedback_player.queue_free()
		cars.append(car)
	var marker := world.get_node_or_null("Bay_sweeper/Spawn_sweeper") as Marker3D
	if marker == null:
		error = "committed sweeper spawn marker is absent"
		return false
	var spawn: Vector3 = marker.global_position
	var count := 1 if case_name == "one_view" else 4
	rig = RigScript.new()
	rig.name = "FourViewRig"
	holder.add_child(rig)
	if not rig.configure(WINDOW_SIZE, count, 1.0, 1.0):
		error = "rig refused layout: " + rig.diagnostic
		return false
	if not course_id.is_empty():
		world.visible = false
		return _setup_course(count)
	for index in cars.size():
		_place_car(cars[index], spawn, index)
	for index in count:
		var station := 54.0 + index * 7.0
		var forward := _route_forward(station)
		var centre := spawn + _route_offset(station)
		var camera_position := centre - forward * 6.0 + Vector3.UP * 3.0 + _route_right(station) * (1.5 if index % 2 == 0 else -1.5)
		if not rig.set_camera_pose(index, camera_position, centre + forward * 12.0 + Vector3.UP * 1.0):
			error = "camera pose %d refused" % index
			return false
	return true


func _setup_course(p_view_count: int) -> bool:
	var built := CourseCommon.build_course(course_id)
	if not bool(built["ok"]):
		error = "course build failed: " + str(built["error"])
		return false
	var instantiated := CourseInstance.instantiate_with_look(
		built["scene"], course_id, CourseInstance.SceneryMode.MULTIMESH)
	if not bool(instantiated["ok"]):
		error = "course instantiation failed: " + str(instantiated["error"])
		return false
	var course_root: Node3D = instantiated["root"]
	var entry := CourseCommon.catalog_entry(course_id)
	var document: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://" + str(entry["source_path"])))
	var scenery_path := "res://content/courses/scenery/%s.json" % course_id.trim_prefix("course.")
	var landmark_count := 0
	var landmark_root: Node3D = null
	if FileAccess.file_exists(scenery_path) and bool(document.get("ok", false)):
		var landmarks := CourseLandmarks.build_for_course(FileAccess.get_file_as_string(scenery_path), document["document"])
		if not bool(landmarks["ok"]):
			course_root.free()
			instantiated["environment"].free()
			instantiated["sun"].free()
			error = "course landmarks failed: " + str(landmarks["error"])
			return false
		if landmarks["root"] != null:
			course_root.add_child(landmarks["root"])
			landmark_root = landmarks["root"]
			landmark_count = (landmarks["summary"].get("landmarks", []) as Array).size()
	var look := CourseLook.load_look(course_id)
	var horizon := CourseHorizon.build(built["table"], built["scene"], look.get("look"), landmark_root) \
		if bool(look.get("ok", false)) else {"ok": false, "error": "course look: " + str(look.get("error", ""))}
	if not bool(horizon["ok"]):
		course_root.free()
		instantiated["environment"].free()
		instantiated["sun"].free()
		error = "course horizon failed: " + str(horizon["error"])
		return false
	course_root.add_child(horizon["root"])
	for body in course_root.find_children("*", "StaticBody3D", true, false):
		body.get_parent().remove_child(body)
		body.free()
	holder.add_child(instantiated["environment"])
	holder.add_child(instantiated["sun"])
	holder.add_child(course_root)
	var table: Variant = built["table"]
	var length := float(built["length_m"])
	for index in cars.size():
		var view := index / 2
		var station := COURSE_LAP_FRACTIONS[view] * length + COURSE_CAR_AHEAD_M + float(index % 2) * 4.0
		var pose := _course_pose(table, station)
		var lateral := -2.0 if index % 2 == 0 else 2.0
		var position: Vector3 = pose["position"] + (pose["right"] as Vector3) * lateral
		var forward: Vector3 = pose["forward"]
		var heading := atan2(forward.x, -forward.z)
		_pose_car(cars[index], position, heading)
	var stations: Array = []
	for view in p_view_count:
		var base := COURSE_LAP_FRACTIONS[view] * length
		var eye := _course_pose(table, base - COURSE_CAMERA_BACK_M)
		var target := _course_pose(table, base + COURSE_LOOK_AHEAD_M)
		var camera_position: Vector3 = eye["position"] + (eye["up"] as Vector3) * COURSE_CAMERA_HEIGHT_M
		var look_target: Vector3 = target["position"] + (target["up"] as Vector3) * 1.0
		if not rig.set_camera_pose(view, camera_position, look_target):
			error = "course camera pose %d refused" % view
			return false
		stations.append(base)
	var summary: Dictionary = instantiated["summary"]
	course_record = {
		"course_id": course_id,
		"length_m": length,
		"scene_digest": str(summary["digest"]),
		"camera_stations_m": stations,
		"scenery_multimeshes": int(summary.get("scenery_multimeshes", {}).get("multimesh_count", 0)),
		"landmarks": landmark_count,
		"horizon_triangles": int(horizon["summary"]["triangles"]),
	}
	return true


## Interpolated route frame at a wrapped station of a closed table.
func _course_pose(p_table: Variant, p_station: float) -> Dictionary:
	var here := CourseCommon.pose_at(p_table, p_station)
	var behind := CourseCommon.pose_at(p_table, p_station - 1.0)
	var ahead := CourseCommon.pose_at(p_table, p_station + 1.0)
	var forward := ((ahead["position"] as Vector3) - (behind["position"] as Vector3)).normalized()
	var up: Vector3 = here["up"]
	return {"position": here["position"], "forward": forward, "up": up, "right": forward.cross(up).normalized()}


func _pose_car(car: DriveLab, position: Vector3, heading: float) -> void:
	car.start_position_m = Vector2(position.x, -position.z)
	car.set_measurement_axis(Vector2(sin(heading), cos(heading)), Vector2(position.x, -position.z))
	car.state.position_m = Vector2(position.x, -position.z)
	car.state.heading_rad = heading
	car.state.grounded = true
	car.body.collision_layer = 2
	car.body.collision_mask = 1 | 2
	car.body.global_transform = Transform3D(AdapterScript.basis_from_heading(heading), position + Vector3.UP * (car.hull_shape.size.y * 0.5 + CLEARANCE))
	car.body.force_update_transform()


func _route_forward(station: float) -> Vector3:
	if station <= 50.0:
		return Vector3(0, 0, -1)
	if station >= 170.0:
		return Vector3(-1, 0, 0)
	var angle := (station - 50.0) / 120.0 * PI * 0.5
	return Vector3(-sin(angle), 0, -cos(angle))


func _route_right(station: float) -> Vector3:
	return Vector3(-_route_forward(station).z, 0, _route_forward(station).x)


func _route_offset(station: float) -> Vector3:
	if station <= 50.0:
		return Vector3(0, 0, -station)
	if station >= 170.0:
		return Vector3(-(station - 50.0), 0, -170.0)
	var angle := (station - 50.0) / 120.0 * PI * 0.5
	return Vector3(-120.0 + 120.0 * cos(angle), 0, -50.0 - 120.0 * sin(angle))


func _place_car(car: DriveLab, spawn: Vector3, index: int) -> void:
	var station := 58.0 + (index / 2) * 5.0
	var lateral := -2.0 if index % 2 == 0 else 2.0
	var position := spawn + _route_offset(station) + _route_right(station) * lateral
	var heading := atan2(_route_forward(station).x, -_route_forward(station).z)
	car.start_position_m = Vector2(position.x, -position.z)
	car.set_measurement_axis(Vector2(sin(heading), cos(heading)), Vector2(spawn.x, -spawn.z))
	car.state.position_m = Vector2(position.x, -position.z)
	car.state.heading_rad = heading
	car.state.grounded = true
	car.body.collision_layer = 2
	car.body.collision_mask = 1 | 2
	car.body.global_transform = Transform3D(AdapterScript.basis_from_heading(heading), Vector3(position.x, car.hull_shape.size.y * 0.5 + CLEARANCE, position.z))
	car.body.force_update_transform()


## Caller awaits one process_frame per captured frame. Statistics are read
## after presentation, before the next frame, from each SubViewport.
func capture_frame() -> void:
	var now := Time.get_ticks_usec()
	if _warmup_remaining > 0:
		_warmup_remaining -= 1
		return
	if last_frame_us != 0:
		frames.append(float(now - last_frame_us) / 1000.0)
	last_frame_us = now
	if frames.is_empty():
		return
	samples.append({"frame": samples.size() + 1, "interval_ms": frames[-1], "render": rig.render_stats()})


func result() -> Dictionary:
	if not error.is_empty():
		return {
			"schema": "roadstorm.four_view_budget.result.v1", "case": case_name,
			"real_renderer": DisplayServer.get_name() != "headless", "pass": false,
			"diagnostic": error, "m3_4_acceptance": false, "m3_5_acceptance": false,
		}
	var measured: Array[float] = []
	for sample in samples:
		measured.append(float(sample["interval_ms"]))
	var worst: Array = []
	var peak_draws := 0
	var peak_triangles := 0
	for sample in samples:
		peak_draws = maxi(peak_draws, int(sample["render"]["draw_calls"]))
		peak_triangles = maxi(peak_triangles, int(sample["render"]["triangles"]))
		worst.append(sample["interval_ms"])
	var p50 := _percentile(measured, 0.50)
	var p95 := _percentile(measured, 0.95)
	var p99 := _percentile(measured, 0.99)
	var max_ms: float = measured.max() if not measured.is_empty() else 0.0
	var budget_results := {
		"provisional": true,
		"committed_numeric_render_budget_exists": false,
		"frame_p99_ms": {"value": p99, "limit": PROVISIONAL_FRAME_BUDGET_MS, "pass": p99 <= PROVISIONAL_FRAME_BUDGET_MS},
		"frame_max_ms": {"value": max_ms, "limit": PROVISIONAL_FRAME_BUDGET_MS, "pass": max_ms <= PROVISIONAL_FRAME_BUDGET_MS},
		"draw_calls_per_view": {"value": peak_draws / maxi(1, rig.viewports.size()), "limit": PROVISIONAL_DRAW_BUDGET_PER_VIEW, "pass": peak_draws <= PROVISIONAL_DRAW_BUDGET_PER_VIEW * rig.viewports.size()},
		"triangles_per_view": {"value": peak_triangles / maxi(1, rig.viewports.size()), "limit": PROVISIONAL_TRIANGLE_BUDGET_PER_VIEW, "pass": peak_triangles <= PROVISIONAL_TRIANGLE_BUDGET_PER_VIEW * rig.viewports.size()},
	}
	var probe_pass := false
	var probe_reason := ""
	if expect_failure:
		# Deterministic deliberate failure, independent of host speed: the same
		# captured frame is tested against a zero-millisecond ceiling.
		budget_results["frame_max_ms"] = {"value": max_ms, "limit": 0.0, "pass": max_ms <= 0.0, "deliberate_probe": true}
		probe_pass = max_ms <= 0.0
		probe_reason = "captured max frame time tested against deliberate 0 ms ceiling"
	else:
		probe_pass = true
		probe_reason = "control: no deliberate failure requested; provisional budgets reported separately"
	var budgets_pass := true
	for key in budget_results:
		if budget_results[key] is Dictionary and not budget_results[key].get("pass", true):
			budgets_pass = false
	return {
		"schema": "roadstorm.four_view_budget.result.v1",
		"case": case_name,
		"course": course_record,
		"real_renderer": true,
		"render_path": "windowed native GL Compatibility; process-frame intervals; per-SubViewport final render statistics",
		"render_path_limits": "No offscreen fallback. Intervals include host scheduling and presentation pacing; GPU timers, overdraw and separate shadow submissions are unavailable in Compatibility. Not a lap capture.",
		"source_revision": source_revision,
		"host": _host(),
		"layout": rig.snapshot(),
		"frames": {"warmup": WARMUP_FRAMES - _warmup_remaining, "measured": samples.size(), "requested": requested_frames, "samples_ms": measured},
		"percentiles_ms": {"p50": p50, "p95": p95, "p99": p99, "max": max_ms},
		"submissions": {"peak_draw_calls": peak_draws, "peak_triangles": peak_triangles, "per_frame": samples},
		"budgets": budget_results,
		"provisional_budgets_pass": budgets_pass,
		"failure_probe": {"requested": expect_failure, "pass": probe_pass, "reason": probe_reason},
		"pass": error.is_empty() and samples.size() == requested_frames and probe_pass,
		"diagnostic": error,
		"m3_4_acceptance": false,
		"m3_5_acceptance": false,
		"audio_mix_evidenced": false,
		"controller_verification": false,
	}


func _host() -> Dictionary:
	return {
		"os": OS.get_name(),
		"os_version": OS.get_version(),
		"processor": OS.get_processor_name(),
		"processor_count": OS.get_processor_count(),
		"hardware": OS.get_environment("ROADSTORM_HARDWARE"),
		"engine": Engine.get_version_info(),
		"renderer": RenderingServer.get_video_adapter_name(),
		"renderer_vendor": RenderingServer.get_video_adapter_vendor(),
		"renderer_api": RenderingServer.get_video_adapter_api_version(),
		"rendering_method": str(ProjectSettings.get_setting("rendering/renderer/rendering_method")),
		"display": str(DisplayServer.get_name()),
		"window_size": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
		"engine_max_fps": Engine.max_fps,
		"layout": "four-player 1080p, four 960x540 panels" if case_name != "one_view" else "one-player control, one 1920x1080 panel",
		"scale_3d": rig.viewports[0].scaling_3d_scale if not rig.viewports.is_empty() else 0.0,
		"active_views": rig.viewports.size(),
		"cars": cars.size(),
		"route": "committed HandlingLab sweeper: 50 m approach + 90-degree 120 m arc + 50 m exit; graybox static world" if course_id.is_empty() else "%s as RaceWorld builds it (MULTIMESH scenery, look, landmarks); sweeper hidden" % course_id,
		"car_presentation": "eight DriveLab graybox hulls; per-car cameras/HUD are outside the measured viewports; feedback disabled",
		"starter_recipe_manifest_sha256": FileAccess.get_sha256("res://content/cars/starter/manifest.json") if FileAccess.file_exists("res://content/cars/starter/manifest.json") else "absent",
		"riviera_course_sha256": FileAccess.get_sha256("res://content/courses/riviera_run.json"),
	}


static func _percentile(values: Array[float], fraction: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var rank := maxi(0, ceili(float(sorted.size()) * fraction) - 1)
	return float(sorted[rank])
