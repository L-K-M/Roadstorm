extends SceneTree
## Focused headless checks for signed TRAVEL-only station deltas.
##
## Uses synthetic open and closed CourseProgress fixtures. It does not execute
## Jolt, the race backend, scoring, or a training episode.

const CourseProgress := preload("res://src/course/course_progress.gd")
const RaceRouteMotion := preload("res://src/race/race_route_motion.gd")

const EPSILON := 1.0e-4
const OPEN_LAP_LENGTH_M := 40.0
const CLOSED_LAP_LENGTH_M := 40.0

var checks_total := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	var config := _make_config()
	var open_route := RaceRouteMotion.new(_make_open_progress(), config)
	_case_forward_and_reverse_travel(open_route)
	_case_gate_endpoint(open_route)
	_case_corrections_before_and_between_travel(open_route)
	_case_cancelled_travel(open_route)
	_case_stationary_following_correction(open_route)
	_case_rejected_and_partial_sweeps(open_route)
	_case_empty_sweep(open_route)

	var closed_route := RaceRouteMotion.new(_make_closed_progress(), config)
	_case_closed_loop_seam(closed_route)

	var summary := {
		"schema": "roadstorm.route_travel_delta_lab.summary.v1",
		"pass": failures.is_empty(),
		"checks": checks_total,
		"checks_failed": failures.size(),
		"failures": failures.duplicate(),
		"backend_executed": false,
		"scoring_executed": false,
	}
	print("ROUTE_TRAVEL_DELTA_SUMMARY ", JSON.stringify(summary))
	quit(0 if failures.is_empty() else 1)


func _case_forward_and_reverse_travel(route: RaceRouteMotion) -> void:
	var forward_segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(8.0), _open_position(9.0)),
		RaceRouteMotion.AcceptedSegment.make(_open_position(9.0), _open_position(11.0)),
		RaceRouteMotion.AcceptedSegment.make(_open_position(11.0), _open_position(12.0)),
	]
	var forward: RaceRouteMotion.TickResult = route.sweep(8.0, forward_segments, 0, 0)
	_check("forward_travel_sweep_succeeds", forward.get_ok(), forward.error)
	_close("forward_travel_sums_segment_deltas", forward.travel_station_delta_m, 4.0)
	_close("forward_travel_keeps_final_projection", _projection_station(forward), 12.0)
	_check("forward_travel_preserves_gate_crossing", forward.crossings.size() == 1)
	if forward.crossings.size() == 1:
		var crossing: RaceRouteMotion.GateCrossing = forward.crossings[0]
		_check("forward_travel_crosses_expected_gate", crossing.gate_index == 0)
		_close("forward_travel_crossing_station", crossing.station_s, 10.0)

	var reverse_segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(12.0), _open_position(8.0)),
	]
	var reverse: RaceRouteMotion.TickResult = route.sweep(12.0, reverse_segments, 0, 0)
	_check("reverse_travel_sweep_succeeds", reverse.get_ok(), reverse.error)
	_close("reverse_travel_delta_is_signed_negative", reverse.travel_station_delta_m, -4.0)
	_close("reverse_travel_keeps_final_projection", _projection_station(reverse), 8.0)
	_check("reverse_travel_earns_no_gate", reverse.crossings.is_empty())


func _case_gate_endpoint(route: RaceRouteMotion) -> void:
	var ends_on_gate: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(8.0), _open_position(10.0)),
	]
	var first: RaceRouteMotion.TickResult = route.sweep(8.0, ends_on_gate, 0, 0)
	_check("travel_ending_on_gate_succeeds", first.get_ok(), first.error)
	_check("travel_ending_on_gate_crosses_once", first.crossings.size() == 1)
	var leaves_gate: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(10.0), _open_position(11.0)),
	]
	var second: RaceRouteMotion.TickResult = route.sweep(10.0, leaves_gate, 0, 0)
	_check("travel_starting_on_gate_succeeds", second.get_ok(), second.error)
	_check("travel_starting_on_gate_does_not_repeat", second.crossings.is_empty())


func _case_corrections_before_and_between_travel(route: RaceRouteMotion) -> void:
	var segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(
			_open_position(8.0), _open_position(9.0), RaceRouteMotion.MotionKind.CORRECTION),
		RaceRouteMotion.AcceptedSegment.make(_open_position(9.0), _open_position(11.0)),
		RaceRouteMotion.AcceptedSegment.make(
			_open_position(11.0), _open_position(12.0), RaceRouteMotion.MotionKind.CORRECTION),
		RaceRouteMotion.AcceptedSegment.make(_open_position(12.0), _open_position(13.0)),
	]
	var result: RaceRouteMotion.TickResult = route.sweep(8.0, segments, 0, 0)
	_check("mixed_sweep_succeeds", result.get_ok(), result.error)
	_close("corrections_contribute_zero_to_travel_delta", result.travel_station_delta_m, 3.0)
	_close("corrections_still_update_projection_continuity", _projection_station(result), 13.0)
	_check("mixed_sweep_preserves_travel_gate", result.crossings.size() == 1)

	for kind in [
		RaceRouteMotion.MotionKind.CORRECTION,
		RaceRouteMotion.MotionKind.TELEPORT,
		RaceRouteMotion.MotionKind.RESET,
	]:
		var non_travel: Array[RaceRouteMotion.AcceptedSegment] = [
			RaceRouteMotion.AcceptedSegment.make(
				_open_position(8.0), _open_position(9.0), kind),
		]
		var non_travel_result: RaceRouteMotion.TickResult = route.sweep(8.0, non_travel, 0, 0)
		_check("non_travel_%d_sweep_succeeds" % kind, non_travel_result.get_ok(), non_travel_result.error)
		_close("non_travel_%d_contributes_zero" % kind, non_travel_result.travel_station_delta_m, 0.0)
		_close("non_travel_%d_updates_projection" % kind, _projection_station(non_travel_result), 9.0)
		_check("non_travel_%d_earns_no_gate" % kind, non_travel_result.crossings.is_empty())


func _case_cancelled_travel(route: RaceRouteMotion) -> void:
	var segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(8.0), _open_position(9.0)),
		RaceRouteMotion.AcceptedSegment.make(_open_position(9.0), _open_position(8.0), RaceRouteMotion.MotionKind.CORRECTION),
	]
	var result: RaceRouteMotion.TickResult = route.sweep(8.0, segments, 0, 0)
	_check("cancelled_travel_sweep_succeeds", result.get_ok(), result.error)
	_close("cancelled_travel_reports_travel", result.travel_station_delta_m, 1.0)
	_close("cancelled_travel_earns_no_progress", result.credited_station_delta_m, 0.0)
	_close("cancelled_travel_returns_to_start", _projection_station(result), 8.0)
	var backward: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(9.0), _open_position(8.0), RaceRouteMotion.MotionKind.CORRECTION),
	]
	var backward_result: RaceRouteMotion.TickResult = route.sweep(9.0, backward, 0, 0)
	_check("backward_correction_succeeds", backward_result.get_ok(), backward_result.error)
	_close("backward_correction_reduces_credit", backward_result.credited_station_delta_m, -1.0)


func _case_stationary_following_correction(route: RaceRouteMotion) -> void:
	var travel_segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(8.0), _open_position(11.0)),
	]
	var travel: RaceRouteMotion.TickResult = route.sweep(8.0, travel_segments, 0, 0)
	_check("stationary_case_prior_travel_succeeds", travel.get_ok(), travel.error)
	_close("stationary_case_prior_travel_delta", travel.travel_station_delta_m, 3.0)

	var stationary_segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(
			_open_position(11.0), _open_position(11.0), RaceRouteMotion.MotionKind.CORRECTION),
	]
	var stationary: RaceRouteMotion.TickResult = route.sweep(11.0, stationary_segments, 0, 0)
	_check("stationary_following_correction_succeeds", stationary.get_ok(), stationary.error)
	_close("stationary_following_correction_delta_zero", stationary.travel_station_delta_m, 0.0)
	_close("stationary_following_correction_projection", _projection_station(stationary), 11.0)
	_check("stationary_following_correction_earns_no_gate", stationary.crossings.is_empty())


func _case_rejected_and_partial_sweeps(route: RaceRouteMotion) -> void:
	var discontinuous: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(8.0), _open_position(9.0)),
		RaceRouteMotion.AcceptedSegment.make(_open_position(9.5), _open_position(10.5)),
	]
	var discontinuous_result: RaceRouteMotion.TickResult = route.sweep(8.0, discontinuous, 0, 0)
	_check(
		"partial_discontinuous_sweep_is_rejected",
		discontinuous_result.status == RaceRouteMotion.Status.INVALID_INPUT,
		discontinuous_result.error
	)
	_close("partial_discontinuous_sweep_publishes_zero", discontinuous_result.travel_station_delta_m, 0.0)

	var projection_failure: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(8.0), _open_position(9.0)),
		RaceRouteMotion.AcceptedSegment.make(_open_position(9.0), _open_position(10.0) + Vector3.RIGHT),
	]
	var projection_result: RaceRouteMotion.TickResult = route.sweep(8.0, projection_failure, 0, 0)
	_check(
		"partial_projection_failure_is_rejected",
		projection_result.status == RaceRouteMotion.Status.OUTSIDE_SEARCH_BOUNDS,
		projection_result.error
	)
	_close("partial_projection_failure_publishes_zero", projection_result.travel_station_delta_m, 0.0)

	var overlong: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(_open_position(8.0), _open_position(9.0)),
		RaceRouteMotion.AcceptedSegment.make(_open_position(9.0), _open_position(14.0)),
	]
	var overlong_result: RaceRouteMotion.TickResult = route.sweep(8.0, overlong, 0, 0)
	_check(
		"partial_overlong_sweep_is_rejected",
		overlong_result.status == RaceRouteMotion.Status.SEGMENT_TOO_LONG,
		overlong_result.error
	)
	_close("partial_overlong_sweep_publishes_zero", overlong_result.travel_station_delta_m, 0.0)


func _case_empty_sweep(route: RaceRouteMotion) -> void:
	var empty: Array[RaceRouteMotion.AcceptedSegment] = []
	var result: RaceRouteMotion.TickResult = route.sweep(8.0, empty, 0, 0)
	_check("empty_sweep_succeeds", result.get_ok(), result.error)
	_close("empty_sweep_delta_zero", result.travel_station_delta_m, 0.0)
	_check("empty_sweep_has_no_projection", result.projection == null)
	_check("empty_sweep_has_no_crossings", result.crossings.is_empty())


func _case_closed_loop_seam(route: RaceRouteMotion) -> void:
	var forward_segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(
			Vector3(0.5, 0.0, 0.0), Vector3(0.0, 0.0, -0.5)),
	]
	var forward: RaceRouteMotion.TickResult = route.sweep(39.5, forward_segments, 0, 0)
	_check("closed_forward_seam_succeeds", forward.get_ok(), forward.error)
	_close("closed_forward_seam_delta", forward.travel_station_delta_m, 1.0)
	_close("closed_forward_seam_projection", _projection_station(forward), 40.5)
	_check("closed_forward_seam_earns_no_gate", forward.crossings.is_empty())
	if forward.projection != null:
		_close("closed_forward_seam_canonical_station", forward.projection.canonical_station_s, 0.5)

	var reverse_segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(
			Vector3(0.0, 0.0, -0.5), Vector3(0.5, 0.0, 0.0)),
	]
	var reverse: RaceRouteMotion.TickResult = route.sweep(40.5, reverse_segments, 0, 0)
	_check("closed_reverse_seam_succeeds", reverse.get_ok(), reverse.error)
	_close("closed_reverse_seam_delta", reverse.travel_station_delta_m, -1.0)
	_close("closed_reverse_seam_projection", _projection_station(reverse), 39.5)
	_check("closed_reverse_seam_earns_no_gate", reverse.crossings.is_empty())

	var correction_segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(
			Vector3(0.5, 0.0, 0.0), Vector3(0.0, 0.0, -0.5),
			RaceRouteMotion.MotionKind.CORRECTION),
	]
	var correction: RaceRouteMotion.TickResult = route.sweep(39.5, correction_segments, 0, 0)
	_check("closed_correction_seam_succeeds", correction.get_ok(), correction.error)
	_close("closed_correction_seam_delta_zero", correction.travel_station_delta_m, 0.0)
	_close("closed_correction_seam_projection", _projection_station(correction), 40.5)
	_check("closed_correction_seam_earns_no_gate", correction.crossings.is_empty())


func _make_config() -> RaceRouteMotion.Config:
	var config := RaceRouteMotion.Config.new()
	config.search_radius_m = 4.0
	config.max_projection_distance_m = 0.25
	config.max_segment_length_m = 4.0
	config.runoff_m = 2.0
	config.min_height_m = -0.75
	config.max_height_m = 2.5
	return config


func _make_open_progress() -> CourseProgress.Progress:
	var positions: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -10.0),
		Vector3(0.0, 0.0, -20.0),
		Vector3(0.0, 0.0, -30.0),
		Vector3(0.0, 0.0, -40.0),
	]
	var stations: Array[float] = [0.0, 10.0, 20.0, 30.0, 40.0]
	var samples := _make_samples(positions, stations, OPEN_LAP_LENGTH_M)
	var gate := CourseProgress.Gate.make(
		0, "synthetic.open.checkpoint", 10.0, 10.0, 0.25, 1,
		Vector3(0.0, 0.0, -10.0), Vector3(0.0, 0.0, -1.0), Vector3.RIGHT, Vector3.UP,
		10.0, "checkpoint", "synthetic", false
	)
	return CourseProgress.Progress.make(
		"course.route_travel_delta.open", "1", false, OPEN_LAP_LENGTH_M, 0,
		{}, samples, [gate], [], [], null, {}
	)


func _make_closed_progress() -> CourseProgress.Progress:
	var positions: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -10.0),
		Vector3(10.0, 0.0, -10.0),
		Vector3(10.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.0),
	]
	var forwards: Array[Vector3] = [
		Vector3(0.0, 0.0, -1.0),
		Vector3(1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 1.0),
		Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -1.0),
	]
	var stations: Array[float] = [0.0, 10.0, 20.0, 30.0, 40.0]
	var samples := _make_samples(positions, stations, CLOSED_LAP_LENGTH_M, forwards)
	var gate := CourseProgress.Gate.make(
		0, "synthetic.closed.seam", 0.0, 0.0, 0.0, 1,
		Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0), Vector3.RIGHT, Vector3.UP,
		10.0, "checkpoint", "synthetic", false
	)
	return CourseProgress.Progress.make(
		"course.route_travel_delta.closed", "1", true, CLOSED_LAP_LENGTH_M, 1,
		{}, samples, [gate], [], [], null, {}
	)


func _make_samples(
	positions: Array[Vector3],
	stations: Array[float],
	lap_length_m: float,
	forwards: Array[Vector3] = []
) -> Array[CourseProgress.ProgressSample]:
	var samples: Array[CourseProgress.ProgressSample] = []
	for index in range(positions.size()):
		var forward := Vector3(0.0, 0.0, -1.0) if forwards.is_empty() else forwards[index]
		var right := forward.cross(Vector3.UP).normalized()
		var up := right.cross(forward).normalized()
		samples.append(CourseProgress.ProgressSample.make(
			index, index, stations[index], 0.0, stations[index], stations[index] / lap_length_m,
			positions[index], forward, right, up, 10.0, 0.0, 0.0,
			"synthetic", "asphalt", "regular"
		))
	return samples


func _open_position(station_s: float) -> Vector3:
	return Vector3(0.0, 0.0, -station_s)


func _projection_station(result: RaceRouteMotion.TickResult) -> float:
	return result.projection.station_s if result.projection != null else NAN


func _check(name: String, condition: bool, details: String = "") -> void:
	checks_total += 1
	if condition:
		print("ROUTE_TRAVEL_DELTA_CHECK PASS ", name)
		return
	var failure := name if details.is_empty() else "%s: %s" % [name, details]
	failures.append(failure)
	print("ROUTE_TRAVEL_DELTA_CHECK FAIL ", failure)


func _close(name: String, actual: float, expected: float) -> void:
	_check(
		name,
		is_finite(actual) and absf(actual - expected) <= EPSILON,
		"got %.9f expected %.9f tol %.9f" % [actual, expected, EPSILON]
	)
