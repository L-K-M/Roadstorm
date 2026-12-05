extends SceneTree
## Pure route-coordinate checks for the bounded open-grid development slice.
## Builds the real committed open-straight scene description, but creates no
## scene nodes, World3D, Jolt bodies or race ticks.

const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const RaceSimulation := preload("res://src/race/race_simulation.gd")
const RaceJoltBackend := preload("res://src/race/race_jolt_backend.gd")
const RaceRouteMotion := preload("res://src/race/race_route_motion.gd")
const MotorBody := preload("res://src/simulation/motor_body_adapter.gd")

const OPEN_FIXTURE := "res://tools/course_progress_lab/fixtures/course_progress_open_straight.json"
const CLOSED_FIXTURE := "res://tools/course_progress_lab/fixtures/course_progress_closed_rounded.json"
const EPSILON := 1.0e-4

var checks_total := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	var open_scene := _build_scene(OPEN_FIXTURE, false)
	if open_scene == null:
		_finish()
		return
	var open_progress: CourseProgress.Progress = open_scene.progress
	var open_sim := RaceSimulation.new()
	open_sim.progress = open_progress
	var open_backend := RaceJoltBackend.new(open_sim)
	var open_route := RaceRouteMotion.new(open_progress, _make_config())
	_case_real_open_grid(open_progress, open_sim, open_backend, open_route)
	_case_start_line_transition(open_backend, open_route)
	_case_open_refusals(open_progress, open_route)
	_case_grid_absent_preserves_route_behavior()
	_case_open_bend_behind_start_tangent(open_progress.start_grid)
	var sloped_scene := _build_scene("res://tools/open_grid_route_lab/sloped_banked.json", false)
	_check("sloped_banked_scene_builds", sloped_scene != null)
	if sloped_scene != null:
		var sloped_progress: CourseProgress.Progress = sloped_scene.progress
		var sloped_first := sloped_progress.progress_sample(0)
		_check("sloped_banked_fixture_has_grade", absf(sloped_first.forward.y) > 0.05)
		_check("sloped_banked_fixture_has_bank", absf(sloped_first.right.y) > 0.05)
		var sloped_sim := RaceSimulation.new()
		sloped_sim.progress = sloped_progress
		var sloped_backend := RaceJoltBackend.new(sloped_sim)
		var sloped_route := RaceRouteMotion.new(sloped_progress, _make_config())
		_case_real_open_grid(sloped_progress, sloped_sim, sloped_backend, sloped_route)
		_case_start_line_transition(sloped_backend, sloped_route)

	var closed_table = _build_frame_table(CLOSED_FIXTURE, true)
	if closed_table == null:
		_finish()
		return
	var closed_result := CourseProgress.build_progress(closed_table, {
		"grid_columns": 3,
		"grid_rows": 2,
		"grid_column_spacing_m": 2.5,
		"grid_row_spacing_m": 3.0,
		"grid_max_slots": 6,
	})
	_check("closed_progress_builds", bool(closed_result.get("ok", false)), str(closed_result.get("error", "")))
	if bool(closed_result.get("ok", false)):
		_case_closed_parity(closed_result["progress"])
	_finish()


func _case_real_open_grid(
	progress: CourseProgress.Progress,
	sim: RaceSimulation,
	backend: RaceJoltBackend,
	route: RaceRouteMotion
) -> void:
	_check("open_fixture_is_open", not progress.closed)
	_check("open_fixture_has_six_grid_slots", progress.start_grid.slot_count == 6)
	var first := progress.progress_sample(0)
	var minimum_grid_station := INF
	for raw in progress.start_grid.slots:
		var slot := raw as CourseProgress.GridSlot
		minimum_grid_station = minf(minimum_grid_station, slot.station_s)
		var runtime_station := slot.station_s + RaceSimulation.GRID_STATION_OFFSET_M
		var heading := backend._route_heading(runtime_station)
		var transform := backend._route_transform(runtime_station, slot.lateral_m, heading)
		var expected := slot.position + slot.forward * RaceSimulation.GRID_STATION_OFFSET_M
		_check("grid_slot_%d_uses_full_first_frame_axes" % slot.slot_index,
			_vector_close(transform.origin, expected),
			"got %s expected %s" % [transform.origin, expected])
		_check("grid_slot_%d_hull_remains_upright" % slot.slot_index,
			absf(transform.basis.x.y) <= EPSILON and absf(transform.basis.z.y) <= EPSILON)
		var projection := route.project(runtime_station, transform.origin)
		_check("grid_slot_%d_projects" % slot.slot_index, projection.get_ok(), projection.error)
		if projection.get_ok():
			_close("grid_slot_%d_signed_station" % slot.slot_index, projection.station_s, runtime_station)
			_close("grid_slot_%d_lateral" % slot.slot_index, projection.lateral_m, slot.lateral_m)
			_check("grid_slot_%d_uses_virtual_segment" % slot.slot_index, projection.sample_index == -1)
			_check("grid_slot_%d_stays_negative" % slot.slot_index, projection.station_s < 0.0)
	_close("open_grid_min_station_is_bounded", minimum_grid_station, -6.0)

	var before_seam := backend._route_transform(-0.0001, 1.25, backend._route_heading(-0.0001))
	var after_seam := backend._route_transform(0.0001, 1.25, backend._route_heading(0.0001))
	_check("open_route_transform_is_continuous_across_start", before_seam.origin.distance_to(after_seam.origin) < 0.001)
	var nonnegative_station := 2.0
	var heading := backend._route_heading(nonnegative_station)
	var actual := backend._route_transform(nonnegative_station, 1.25, heading)
	var nonnegative_projection := route.project(nonnegative_station, actual.origin)
	_check("nonnegative_open_transform_projects", nonnegative_projection.get_ok(), nonnegative_projection.error)
	if nonnegative_projection.get_ok():
		_check("nonnegative_open_transform_station_matches", absf(nonnegative_projection.station_s - nonnegative_station) < 0.02)
		_check("nonnegative_open_transform_lateral_matches", absf(nonnegative_projection.lateral_m - 1.25) < 0.02)
	_check("nonnegative_transform_keeps_heading",
		_transform_close(actual, Transform3D(MotorBody.basis_from_heading(heading), actual.origin)))
	_close("first_open_sample_is_start_line", first.station_s, 0.0)


func _case_start_line_transition(
	backend: RaceJoltBackend,
	route: RaceRouteMotion
) -> void:
	var start := backend._route_transform(0.0, 1.25, backend._route_heading(0.0))
	var from_grid := route.project(-2.5, start.origin)
	_check("start_line_projects_from_negative_branch", from_grid.get_ok(), from_grid.error)
	if from_grid.get_ok():
		_close("start_line_station_is_zero", from_grid.station_s, 0.0)
		_close("start_line_lateral_is_preserved", from_grid.lateral_m, 1.25)
	var on_route := route.project(0.0, start.origin)
	_check("start_line_projects_from_zero_branch", on_route.get_ok(), on_route.error)
	if on_route.get_ok():
		_close("start_line_zero_branch_station", on_route.station_s, 0.0)

	var positions: Array[Vector3] = []
	for station in [-5.5, -3.5, -0.5, 0.5]:
		positions.append(backend._route_transform(station, 0.0, backend._route_heading(station)).origin)
	var segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(positions[0], positions[1]),
		RaceRouteMotion.AcceptedSegment.make(positions[1], positions[2]),
		RaceRouteMotion.AcceptedSegment.make(positions[2], positions[3]),
	]
	var swept := route.sweep(-5.5, segments, 0, 0)
	_check("sweep_crosses_from_grid_to_route", swept.get_ok(), swept.error)
	if swept.get_ok():
		_close("grid_to_route_signed_delta", swept.travel_station_delta_m, 6.0)
		_close("grid_to_route_final_station", swept.projection.station_s, 0.5)
		_check("grid_to_route_crosses_start_gate_once", swept.crossings.size() == 1)
		if swept.crossings.size() == 1:
			_close("grid_to_route_crossing_station", swept.crossings[0].station_s, 0.0)


func _case_open_refusals(progress: CourseProgress.Progress, route: RaceRouteMotion) -> void:
	var first := progress.progress_sample(0)
	var minimum_station := INF
	for raw in progress.start_grid.slots:
		minimum_station = minf(minimum_station, (raw as CourseProgress.GridSlot).station_s)
	var before_grid := first.position + first.forward * (minimum_station - CourseProgress.OPEN_GRID_REAR_MARGIN_M - 0.25)
	var before := route.project(minimum_station, before_grid)
	_check("position_before_bounded_grid_is_refused",
		before.status == RaceRouteMotion.Status.OUTSIDE_SEARCH_BOUNDS, before.error)
	var before_from_near_line := route.project(-2.5, before_grid)
	_check("position_before_grid_cannot_clamp_to_start_line",
		before_from_near_line.status == RaceRouteMotion.Status.OUTSIDE_SEARCH_BOUNDS,
		before_from_near_line.error)
	var permissive_config := _make_config()
	permissive_config.max_projection_distance_m = 10.0
	var permissive_route := RaceRouteMotion.new(progress, permissive_config)
	var permissive_before := permissive_route.project(-2.5, before_grid)
	_check("bounded_grid_refusal_does_not_depend_on_distance_clamp",
		permissive_before.status == RaceRouteMotion.Status.OUTSIDE_SEARCH_BOUNDS,
		permissive_before.error)

	var at_grid := first.position + first.forward * minimum_station
	var far_inside_grid := first.position + first.forward * (minimum_station + 0.5)
	var far_jump := route.project(-0.5, far_inside_grid)
	_check("distant_position_inside_virtual_grid_is_refused",
		far_jump.status == RaceRouteMotion.Status.OUTSIDE_SEARCH_BOUNDS, far_jump.error)
	var far_from_course := route.project(0.5, far_inside_grid)
	_check("positive_cursor_cannot_jump_to_distant_virtual_grid",
		far_from_course.status == RaceRouteMotion.Status.OUTSIDE_SEARCH_BOUNDS, far_from_course.error)
	var permissive_jump := permissive_route.project(0.5, far_inside_grid)
	_check("positive_cursor_keeps_local_bound_with_permissive_projection_distance",
		not permissive_jump.get_ok() or absf(permissive_jump.station_s - 0.5) <= permissive_config.search_radius_m + 0.0001,
		"projected station %s" % str(permissive_jump.station_s))
	var outside_search := route.project(minimum_station - 10.0, at_grid)
	_check("position_outside_local_search_is_refused",
		outside_search.status == RaceRouteMotion.Status.OUTSIDE_SEARCH_BOUNDS, outside_search.error)

	var too_lateral := at_grid + first.right * 4.0
	var lateral := route.project(minimum_station, too_lateral)
	_check("position_outside_projection_distance_is_refused",
		lateral.status == RaceRouteMotion.Status.OUTSIDE_SEARCH_BOUNDS, lateral.error)

	var closest_point := first.position + first.forward * -3.0 + first.right * 0.1
	var closest := route.project(-3.0, closest_point)
	_check("virtual_segment_keeps_closest_point_projection", closest.get_ok(), closest.error)
	if closest.get_ok():
		_close("virtual_closest_point_station", closest.station_s, -3.0)
		_close("virtual_closest_point_lateral", closest.lateral_m, 0.1)
		_close("virtual_closest_point_distance", closest.distance_m, 0.1)


func _case_open_bend_behind_start_tangent(grid: CourseProgress.StartGrid) -> void:
	# A later hairpin may lie behind the first tangent even though it is on
	# the authored course. A grid boundary must not reject that segment.
	var positions: Array[Vector3] = [Vector3.ZERO, Vector3(0, 0, -1),
		Vector3(1, 0, -1), Vector3(1, 0, 1)]
	var stations: Array[float] = [0.0, 1.0, 2.0, 4.0]
	var samples: Array[CourseProgress.ProgressSample] = []
	for index in range(positions.size()):
		var forward := Vector3.FORWARD if index == 0 else Vector3.BACK
		var right := Vector3.RIGHT if index == 0 else Vector3.LEFT
		samples.append(CourseProgress.ProgressSample.make(index, index, stations[index],
			0.0, stations[index], stations[index] / 4.0, positions[index], forward,
			right, Vector3.UP, 10.0, 0.0, 0.0, "synthetic", "asphalt", "regular"))
	var progress := CourseProgress.Progress.make("lab.open_grid_route.hairpin", "1",
		false, 4.0, 0, {}, samples, [], [], [], grid, {})
	var route := RaceRouteMotion.new(progress, _make_config())
	var result := route.project(3.8, Vector3(1, 0, 0.9))
	_check("later_open_bend_behind_start_tangent_projects", result.get_ok(), result.error)
	if result.get_ok():
		_close("later_open_bend_station", result.station_s, 3.9)


func _case_grid_absent_preserves_route_behavior() -> void:
	var positions: Array[Vector3] = [Vector3.ZERO, Vector3(0.0, 0.0, -10.0)]
	var stations: Array[float] = [0.0, 10.0]
	var samples: Array[CourseProgress.ProgressSample] = []
	for index in range(positions.size()):
		var forward := Vector3(0.0, 0.0, -1.0)
		var right := Vector3.RIGHT
		samples.append(CourseProgress.ProgressSample.make(
			index, index, stations[index], 0.0, stations[index], stations[index] / 10.0,
			positions[index], forward, right, Vector3.UP, 10.0, 0.0, 0.0,
			"synthetic", "asphalt", "regular"
		))
	var progress := CourseProgress.Progress.make(
		"lab.open_grid_route.no_grid", "1", false, 10.0, 0,
		{}, samples, [], [], [], null, {}
	)
	var route := RaceRouteMotion.new(progress, _make_config())
	var projection := route.project(-6.5, Vector3(0.0, 0.0, 6.5))
	_check("synthetic_grid_absence_keeps_negative_projection_refusal",
		projection.status == RaceRouteMotion.Status.OUTSIDE_SEARCH_BOUNDS, projection.error)


func _case_closed_parity(progress: CourseProgress.Progress) -> void:
	var sim := RaceSimulation.new()
	sim.progress = progress
	var backend := RaceJoltBackend.new(sim)
	var route := RaceRouteMotion.new(progress, _make_config())
	var negative_station := -0.5
	var wrapped_station := progress.lap_length_m + negative_station
	var negative := backend._route_transform(
		negative_station, 0.75, backend._route_heading(negative_station))
	var wrapped := backend._route_transform(
		wrapped_station, 0.75, backend._route_heading(wrapped_station))
	_check("closed_negative_transform_parity", _transform_close(negative, wrapped),
		"negative %s wrapped %s" % [negative, wrapped])
	var projection := route.project(negative_station, negative.origin)
	_check("closed_negative_station_still_projects", projection.get_ok(), projection.error)
	if projection.get_ok():
		_check("closed_negative_station_remains_near_seam", absf(projection.station_s - negative_station) < 0.02)
		_close("closed_negative_station_canonical_wrap", projection.canonical_station_s,
			fposmod(projection.station_s, progress.lap_length_m))
		_check("closed_negative_station_lateral_is_near_expected", absf(projection.lateral_m - 0.75) < 0.02)


func _build_scene(path: String, closed: bool) -> Baker.SceneDescription:
	var table = _build_frame_table(path, closed)
	if table == null:
		return null
	var baked := Baker.bake(table, {
		"strip": {"max_segments_per_chunk": 1024},
		"progress": {
			"grid_columns": 3,
			"grid_rows": 2,
			"grid_column_spacing_m": 2.5,
			"grid_row_spacing_m": 3.0,
			"grid_max_slots": 6,
		},
	})
	_check("scene_bake_%s" % path.get_file(), bool(baked.get("ok", false)), str(baked.get("error", "")))
	if not bool(baked.get("ok", false)):
		return null
	return baked["scene"] as Baker.SceneDescription


func _build_frame_table(path: String, closed: bool):
	var parsed := RoadSource.parse_json(FileAccess.get_file_as_string(path))
	_check("source_parse_%s" % path.get_file(), bool(parsed.get("ok", false)), str(parsed.get("error", "")))
	if not bool(parsed.get("ok", false)):
		return null
	var sampled := RoadSampler.build_uniform_table(parsed["document"], 2.0)
	_check("source_sample_%s" % path.get_file(), bool(sampled.get("ok", false)), str(sampled.get("error", "")))
	if not bool(sampled.get("ok", false)):
		return null
	var framed := RoadFrames.build_closed_frame_table(sampled["table"]) if closed else RoadFrames.build_open_frame_table(sampled["table"])
	_check("source_frames_%s" % path.get_file(), bool(framed.get("ok", false)), str(framed.get("error", "")))
	return framed.get("frame_table") if bool(framed.get("ok", false)) else null


func _make_config() -> RaceRouteMotion.Config:
	var config := RaceRouteMotion.Config.new()
	config.search_radius_m = 4.0
	config.max_projection_distance_m = 3.0
	config.max_segment_length_m = 4.0
	config.runoff_m = 2.0
	config.min_height_m = -0.75
	config.max_height_m = 2.5
	return config


func _vector_close(a: Vector3, b: Vector3) -> bool:
	return a.distance_to(b) <= EPSILON


func _transform_close(a: Transform3D, b: Transform3D) -> bool:
	return _vector_close(a.origin, b.origin) and a.basis.is_equal_approx(b.basis)


func _close(name: String, actual: float, expected: float) -> bool:
	var ok := is_finite(actual) and absf(actual - expected) <= EPSILON
	_check(name, ok, "got %.9f expected %.9f tol %.9f" % [actual, expected, EPSILON])
	return ok


func _check(name: String, condition: bool, details: String = "") -> void:
	checks_total += 1
	if condition:
		print("OPEN_GRID_ROUTE_CHECK PASS ", name)
		return
	var failure := name if details.is_empty() else "%s: %s" % [name, details]
	failures.append(failure)
	print("OPEN_GRID_ROUTE_CHECK FAIL ", failure)


func _finish() -> void:
	var summary := {
		"schema": "roadstorm.open_grid_route_lab.summary.v1",
		"pass": failures.is_empty(),
		"checks": checks_total,
		"checks_failed": failures.size(),
		"failures": failures.duplicate(),
		"real_baked_open_grid": true,
		"jolt_executed": false,
	}
	print("OPEN_GRID_ROUTE_SUMMARY ", JSON.stringify(summary))
	quit(0 if failures.is_empty() else 1)
