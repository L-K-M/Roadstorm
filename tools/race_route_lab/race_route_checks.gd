class_name RaceRouteLabChecks
extends RefCounted
## Headless J24 route-projection and accepted-sweep checks.

const RaceRouteMotion := preload("res://src/race/race_route_motion.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")

const SOURCE_PATH := "res://content/courses/riviera_run.json"
const SAMPLE_SPACING_M := 2.0
const EPSILON := 1.0e-4

class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func close(actual: float, expected: float, tolerance: float, message: String) -> void:
		checks += 1
		if absf(actual - expected) > tolerance:
			failures.append("%s (got %.9f expected %.9f tol %.9f)" % [message, actual, expected, tolerance])

	func measure(key: String, value: Variant) -> void:
		measurements[key] = value

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}

var fail_case := ""
var cases_run := 0
var total_checks := 0
var total_failures := 0
var case_results: Array[Dictionary] = []
var riviera: CourseProgress.Progress
var route: RaceRouteMotion
var route_config: RaceRouteMotion.Config


func run_all() -> Dictionary:
	for call in [
		Callable(self, "_case_riviera_forward_and_time"),
		Callable(self, "_case_riviera_reverse_width_height_skipped"),
		Callable(self, "_case_riviera_correction_and_reset"),
		Callable(self, "_case_riviera_seam_and_projection"),
		Callable(self, "_case_bounds_and_required_limits"),
		Callable(self, "_case_synthetic_overpass_hairpin"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print("ROUTE_LAB_CASE ", JSON.stringify({
			"case": result["case"],
			"checks": result["checks"],
			"checks_failed": result["checks_failed"],
			"pass": result["pass"],
		}))
	return {
		"schema": "roadstorm.race_route_lab.summary.v1",
		"slice": "j24-route-projection-and-gates",
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"course_id": riviera.course_id if riviera != null else "",
		"lap_length_m": riviera.lap_length_m if riviera != null else 0.0,
		"case_results": case_results.duplicate(),
	}


func _failed_case_count() -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


func _case_riviera_forward_and_time() -> Dictionary:
	var c := Case.new()
	c.name = "riviera_forward_and_time"
	var gate := riviera.gate(1)
	var segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(
			gate.position - gate.forward,
			gate.position + gate.forward,
			RaceRouteMotion.MotionKind.TRAVEL,
			1_000_000,
			1_020_000
		),
	]
	var result: RaceRouteMotion.TickResult = route.sweep(gate.station_s - 1.0, segments, 0, 1)
	c.check(result.get_ok(), "forward legal sweep succeeds: " + result.error)
	c.check(result.crossings.size() == 1, "forward legal sweep emits one expected gate")
	if result.crossings.size() == 1:
		var crossing: RaceRouteMotion.GateCrossing = result.crossings[0]
		c.check(crossing.gate_index == 1, "crossing names the expected gate")
		c.close(crossing.within_segment_fraction, 0.5, EPSILON, "signed plane interpolation preserves fraction")
		c.check(crossing.crossing_time_us == 1_010_000, "fraction preserves exact microsecond crossing time")
		c.close(crossing.station_s, gate.station_s, EPSILON, "crossing station matches gate")
	c.measure("gate_station_m", gate.station_s)
	c.measure("crossing_time_us", result.crossings[0].crossing_time_us if result.crossings.size() == 1 else -1)
	if fail_case == c.name:
		c.check(false, "deliberate failure control")
	return c.result()


func _case_riviera_reverse_width_height_skipped() -> Dictionary:
	var c := Case.new()
	c.name = "riviera_reverse_width_height_skipped"
	var gate := riviera.gate(1)
	var reverse: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(gate.position + gate.forward, gate.position - gate.forward),
	]
	c.check(route.sweep(gate.station_s - 1.0, reverse, 0, 1).crossings.is_empty(), "negative reverse earns no gate")

	var half_width := route_config.half_width_for(gate)
	var outside := gate.position + gate.right * (half_width + 0.5)
	var out_width: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(outside - gate.forward, outside + gate.forward),
	]
	var out_result: RaceRouteMotion.TickResult = route.sweep(gate.station_s - 1.0, out_width, 0, 1)
	c.check(out_result.get_ok(), "out-of-width sweep still projects locally")
	c.check(out_result.crossings.is_empty(), "outside road plus declared runoff earns no gate")

	var high := gate.position + gate.up * (route_config.max_height_m + 0.5)
	var off_height: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(high - gate.forward, high + gate.forward),
	]
	var height_result: RaceRouteMotion.TickResult = route.sweep(gate.station_s - 1.0, off_height, 0, 1)
	c.check(height_result.get_ok(), "bounded high branch still projects locally")
	c.check(height_result.crossings.is_empty(), "outside declared gate height earns no gate")

	var skipped: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(gate.position - gate.forward, gate.position + gate.forward),
	]
	c.check(route.sweep(gate.station_s - 1.0, skipped, 0, 2).crossings.is_empty(), "crossing a non-expected gate is skipped")
	c.measure("declared_half_width_m", half_width)
	if fail_case == c.name:
		c.check(false, "deliberate failure control")
	return c.result()


func _case_riviera_correction_and_reset() -> Dictionary:
	var c := Case.new()
	c.name = "riviera_correction_and_reset"
	var gate := riviera.gate(1)
	for kind in [RaceRouteMotion.MotionKind.CORRECTION, RaceRouteMotion.MotionKind.TELEPORT, RaceRouteMotion.MotionKind.RESET]:
		var segments: Array[RaceRouteMotion.AcceptedSegment] = [
			RaceRouteMotion.AcceptedSegment.make(gate.position - gate.forward, gate.position + gate.forward, kind),
		]
		var result: RaceRouteMotion.TickResult = route.sweep(gate.station_s - 1.0, segments, 0, 1)
		c.check(result.get_ok(), "non-travel segment %d remains a valid projection" % kind)
		c.check(result.crossings.is_empty(), "non-travel segment %d earns no gate" % kind)
	if fail_case == c.name:
		c.check(false, "deliberate failure control")
	return c.result()


func _case_riviera_seam_and_projection() -> Dictionary:
	var c := Case.new()
	c.name = "riviera_seam_and_projection"
	var first := riviera.progress_sample(0)
	var after_seam := first.position + first.forward * 0.25
	var projection: RaceRouteMotion.RouteProjection = route.project(riviera.lap_length_m - 0.25, after_seam)
	c.check(projection.get_ok(), "closed seam projects locally")
	c.close(projection.station_s, riviera.lap_length_m + 0.25, EPSILON, "station remains branch-continuous through seam")
	c.close(projection.canonical_station_s, 0.25, EPSILON, "canonical station wraps at seam")
	var last := riviera.progress_sample(riviera.progress_sample_count - 1)
	var prior := riviera.progress_sample(riviera.progress_sample_count - 2)
	var final_midpoint := (last.station_s + prior.station_s) * 0.5
	var before_seam := last.position.lerp(prior.position, 0.5)
	var backed_up := route.project(riviera.lap_length_m + 0.25, before_seam)
	c.check(backed_up.get_ok(), "reverse seam projects locally")
	c.close(backed_up.station_s, final_midpoint, EPSILON, "reverse seam retains the final segment")


	var finish := riviera.gate(riviera.gate_count - 1)
	var forward: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(finish.position - finish.forward, finish.position + finish.forward),
	]
	var result: RaceRouteMotion.TickResult = route.sweep(riviera.lap_length_m - 1.0, forward, 0, riviera.gate_count - 1)
	c.check(result.crossings.size() == 1, "legal finish seam sweep emits finish gate")
	if result.crossings.size() == 1:
		c.close(result.crossings[0].station_s, riviera.lap_length_m, EPSILON, "finish crossing uses unwrapped lap-end station")
	var reverse: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(finish.position + finish.forward, finish.position - finish.forward),
	]
	c.check(route.sweep(riviera.lap_length_m - 1.0, reverse, 0, riviera.gate_count - 1).crossings.is_empty(), "reverse seam sweep earns no finish")

	var sample := riviera.progress_sample(riviera.progress_sample_count / 2)
	var offset := sample.position + sample.right * 3.0 + sample.up * 1.25
	var lateral_projection: RaceRouteMotion.RouteProjection = route.project(sample.station_s, offset)
	c.check(lateral_projection.get_ok(), "real Riviera lateral/height point projects")
	c.close(lateral_projection.lateral_m, 3.0, EPSILON, "signed lateral uses transported right axis")
	c.close(lateral_projection.height_m, 1.25, EPSILON, "signed height uses transported up axis")
	c.measure("seam_station_m", projection.station_s)
	if fail_case == c.name:
		c.check(false, "deliberate failure control")
	return c.result()


func _case_bounds_and_required_limits() -> Dictionary:
	var c := Case.new()
	c.name = "bounds_and_required_limits"
	var gate := riviera.gate(1)
	var long_segment: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(gate.position - gate.forward * 2.05, gate.position + gate.forward * 2.05),
	]
	var long_result: RaceRouteMotion.TickResult = route.sweep(gate.station_s - 2.0, long_segment, 0, 1)
	c.check(long_result.status == RaceRouteMotion.Status.SEGMENT_TOO_LONG, "segment beyond reviewed 4 m envelope fails closed")
	c.check(long_result.crossings.is_empty(), "over-envelope segment earns no gate")

	var missing := RaceRouteMotion.Config.new()
	var invalid_route := RaceRouteMotion.new(riviera, missing)
	var segments: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(gate.position - gate.forward, gate.position + gate.forward),
	]
	c.check(not invalid_route.sweep(gate.station_s - 1.0, segments, 0, 1).get_ok(), "missing declared cross-section is refused")
	if fail_case == c.name:
		c.check(false, "deliberate failure control")
	return c.result()


func _case_synthetic_overpass_hairpin() -> Dictionary:
	var c := Case.new()
	c.name = "synthetic_overpass_hairpin"
	var synthetic := _make_synthetic_overpass()
	var config := _make_config()
	var local := RaceRouteMotion.new(synthetic, config)
	var lower := Vector3(0.0, 0.0, -20.0)
	var upper := Vector3(1.5, 1.0, -20.0)
	var lower_projection: RaceRouteMotion.RouteProjection = local.project(19.0, lower)
	c.check(lower_projection.get_ok(), "lower overpass branch projects")
	c.close(lower_projection.station_s, 20.0, EPSILON, "lower branch keeps its continuous station")
	var wrong_branch: RaceRouteMotion.RouteProjection = local.project(19.0, upper)
	c.check(wrong_branch.get_ok(), "nearby upper point is within geometric projection bound")
	c.check(absf(wrong_branch.station_s - 20.0) < 1.0, "local search cannot teleport from lower hairpin to upper branch")
	var upper_projection: RaceRouteMotion.RouteProjection = local.project(29.0, upper)
	c.check(upper_projection.get_ok(), "upper overpass branch projects from its own history")
	c.close(upper_projection.station_s, 29.5, EPSILON, "upper branch keeps its own continuous station")

	var gate := synthetic.gate(0)
	var legal: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(lower - gate.forward, lower + gate.forward),
	]
	c.check(local.sweep(19.0, legal, 0, 0).crossings.size() == 1, "synthetic lower branch crosses its ordered gate")
	var upper_reverse: Array[RaceRouteMotion.AcceptedSegment] = [
		RaceRouteMotion.AcceptedSegment.make(upper + Vector3(0.0, 0.0, -1.0), upper + Vector3(0.0, 0.0, 1.0)),
	]
	c.check(local.sweep(28.5, upper_reverse, 0, 0).crossings.is_empty(), "upper branch cannot earn lower ordered gate")
	c.measure("lower_station_m", lower_projection.station_s)
	c.measure("wrong_branch_station_m", wrong_branch.station_s)
	c.measure("upper_station_m", upper_projection.station_s)
	if fail_case == c.name:
		c.check(false, "deliberate failure control")
	return c.result()


func _make_config() -> RaceRouteMotion.Config:
	var config := RaceRouteMotion.Config.new()
	config.search_radius_m = 4.0
	config.max_projection_distance_m = 4.0
	config.max_segment_length_m = 4.0
	config.runoff_m = 2.0
	config.min_height_m = -0.75
	config.max_height_m = 2.5
	# Exact declared test span keeps the out-of-width witness inside the 4 m
	# projection bound while still proving that road width alone is not used.
	config.limits_by_gate_index[1] = 2.0
	return config


func _build_riviera() -> CourseProgress.Progress:
	var text := FileAccess.get_file_as_string(SOURCE_PATH)
	var parsed := RoadSourceDocument.parse_json(text)
	if not bool(parsed.get("ok", false)):
		return null
	var arc := RoadArcSampler.build_uniform_table(parsed["document"], SAMPLE_SPACING_M)
	if not bool(arc.get("ok", false)):
		return null
	var frames := RoadTransportFrame.build_closed_frame_table(arc["table"])
	if not bool(frames.get("ok", false)):
		return null
	var built := CourseProgress.build_progress(frames["frame_table"], {
		CourseProgress.OPTION_GATE_SPACING_M: 100.0,
		CourseProgress.OPTION_SECTOR_COUNT: 4,
		CourseProgress.OPTION_RESET_ANCHOR_SPACING_M: 50.0,
		CourseProgress.OPTION_GRID_COLUMNS: 2,
		CourseProgress.OPTION_GRID_ROWS: 4,
		CourseProgress.OPTION_GRID_MAX_SLOTS: 8,
	})
	return built["progress"] if bool(built.get("ok", false)) else null


func _make_synthetic_overpass() -> CourseProgress.Progress:
	var positions := [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -10.0),
		Vector3(0.0, 0.0, -20.0),
		Vector3(1.5, 0.0, -24.0),
		Vector3(1.5, 1.0, -20.0),
		Vector3(1.5, 1.0, -10.0),
		Vector3(1.5, 1.0, 0.0),
		Vector3(0.0, 1.0, 0.0),
		Vector3(0.0, 1.0, 10.0),
	]
	var stations := [0.0, 10.0, 20.0, 24.5, 29.5, 39.5, 49.5, 51.0, 61.0]
	var samples: Array[CourseProgress.ProgressSample] = []
	for index in range(positions.size()):
		var forward := Vector3(0.0, 0.0, -1.0)
		if index >= 4 and index <= 6:
			forward = Vector3(0.0, 0.0, 1.0)
		elif index == 3:
			forward = Vector3(1.5, 1.0, -4.0).normalized()
		elif index == 7:
			forward = Vector3(-1.5, 0.0, 0.0).normalized()
		elif index == 8:
			forward = Vector3(0.0, 0.0, 1.0)
		var right := forward.cross(Vector3.UP).normalized()
		var up := right.cross(forward).normalized()
		samples.append(CourseProgress.ProgressSample.make(
			index, index, stations[index], 0.0, stations[index], stations[index] / 61.0,
			positions[index], forward, right, up, 10.0, 0.0, 0.0, "synthetic", "asphalt", "regular"
		))
	var gate := CourseProgress.Gate.make(
		0, "synthetic.lower", 20.0, 20.0, 20.0 / 61.0, 2,
		Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, -1.0), Vector3.RIGHT, Vector3.UP,
		10.0, "checkpoint", "synthetic", false
	)
	return CourseProgress.Progress.make(
		"course.synthetic_overpass", "1", false, 61.0, 0, {}, samples, [gate], [], [], null, {}
	)


func configure(p_fail_case: String) -> void:
	fail_case = p_fail_case
	riviera = _build_riviera()
	route_config = _make_config()
	route = RaceRouteMotion.new(riviera, route_config)
