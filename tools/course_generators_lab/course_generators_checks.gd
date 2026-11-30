class_name CourseGeneratorsLabChecks
extends RefCounted
## Focused checks for the bounded M2.4 terrain, tunnel and barrier generator
## slice. The Riviera Run route is the primary input; the other fixtures are
## original lab data. These checks prove plain mesh/scenery data only: counts,
## bounds, LOD reduction, tunnel caps and barrier spacing. They build no scene,
## run no physics, time no clock, use no RNG and claim neither M2.4 nor
## milestone acceptance.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseTerrainGenerator := preload("res://src/course/generators/course_terrain_generator.gd")
const CourseTunnelGenerator := preload("res://src/course/generators/course_tunnel_generator.gd")
const CourseBarrierGenerator := preload("res://src/course/generators/course_barrier_generator.gd")

const RIVIERA_PATH := "res://content/courses/riviera_run.json"
const OPEN_STRAIGHT_PATH := "res://tools/course_generators_lab/fixtures/course_generators_open_straight.json"
const OPEN_TUNNEL_PATH := "res://tools/course_generators_lab/fixtures/course_generators_open_tunnel.json"

const RIVIERA_SPACING_M := 2.0
const OPEN_SPACING_M := 2.0
const FRAME_AXIS_TOLERANCE := RoadTransportFrame.FRAME_COHERENCE_TOLERANCE
const DEFAULT_MARGIN_M := 24.0
const DEFAULT_SINK_M := 0.08
const DEFAULT_MEDIUM_CROSS_SECTION_COUNT := 7
const DEFAULT_LOW_CROSS_SECTION_COUNT := 3
const DEFAULT_LOW_FRAME_STRIDE := 4
const DEFAULT_WALL_CLEARANCE_M := 1.0
const DEFAULT_WALL_THICKNESS_M := 0.6
const DEFAULT_ARCH_SEGMENTS := 12
const DEFAULT_EDGE_OFFSET_M := 1.0
const DEFAULT_WALL_WIDTH_M := 0.4
const DEFAULT_WALL_HEIGHT_M := 0.9
const DEFAULT_POST_WIDTH_M := 0.3
const DEFAULT_POST_HEIGHT_M := 1.05
const DEFAULT_POST_SPACING_M := 6.0
const BOUNDS_TOLERANCE_M := 0.01
const ELEVATION_TOLERANCE_M := 0.2


class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual: Variant, expected: Variant, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func close(actual: float, expected: float, tolerance: float, message: String) -> void:
		checks += 1
		if absf(actual - expected) > tolerance:
			failures.append(
				"%s (got %.9f expected %.9f tol %.9f)" % [message, actual, expected, tolerance]
			)

	func vector_close(actual: Vector3, expected: Vector3, tolerance: float, message: String) -> void:
		checks += 1
		if actual.distance_to(expected) > tolerance:
			failures.append(
				"%s (got %s expected %s tol %.9f)" % [message, str(actual), str(expected), tolerance]
			)

	func accepts_terrain(result: Dictionary, message: String) -> CourseTerrainGenerator.TerrainResult:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected terrain acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing_code")),
					str(result.get("error", "missing error")),
				]
			)
			return null
		checks += 1
		if result.get("terrain", null) == null:
			failures.append(message + ": terrain acceptance returned no TerrainResult")
			return null
		return result["terrain"]

	func accepts_tunnel(result: Dictionary, message: String) -> CourseTunnelGenerator.TunnelResult:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected tunnel acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing_code")),
					str(result.get("error", "missing error")),
				]
			)
			return null
		checks += 1
		if result.get("tunnel", null) == null:
			failures.append(message + ": tunnel acceptance returned no TunnelResult")
			return null
		return result["tunnel"]

	func accepts_barrier(result: Dictionary, message: String) -> CourseBarrierGenerator.BarrierResult:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected barrier acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing_code")),
					str(result.get("error", "missing error")),
				]
			)
			return null
		checks += 1
		if result.get("barrier", null) == null:
			failures.append(message + ": barrier acceptance returned no BarrierResult")
			return null
		return result["barrier"]

	func refuses(
		result: Dictionary,
		expected_code: int,
		message: String,
		expected_substring: String = ""
	) -> void:
		checks += 1
		if bool(result.get("ok", true)):
			failures.append(message + ": expected a refusal, got ok")
			return
		checks += 1
		if result.get("error", "") == null or str(result.get("error", "")).strip_edges().is_empty():
			failures.append(message + ": refusal carried no readable diagnostic")
		checks += 1
		if typeof(result.get("diagnostic", null)) != TYPE_DICTIONARY:
			failures.append(message + ": refusal carried no structured diagnostic dictionary")
		checks += 1
		if int(result.get("code", -1)) != expected_code:
			failures.append(
				"%s: expected code %s, got %s (%s)" % [
					message,
					CourseGeneratorContract.refusal_name(expected_code),
					str(result.get("code_name", "missing")),
					str(result.get("error", "")),
				]
			)
		if not expected_substring.is_empty():
			checks += 1
			if not str(result.get("error", "")).contains(expected_substring):
				failures.append(
					"%s: diagnostic %s does not mention %s" % [
						message, str(result.get("error", "")), expected_substring
					]
				)

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}


var cases_run := 0
var total_checks := 0
var total_failures := 0
var case_results: Array[Dictionary] = []


func run_all() -> Dictionary:
	for call in [
		Callable(self, "_case_riviera_closed_primary"),
		Callable(self, "_case_open_straight"),
		Callable(self, "_case_open_tunnel_caps"),
		Callable(self, "_case_negative_controls"),
		Callable(self, "_case_determinism_and_copy_safety"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"COURSE_GENERATORS_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": "roadstorm.course_generators_lab.summary.v1",
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"inputs": [RIVIERA_PATH, OPEN_STRAIGHT_PATH, OPEN_TUNNEL_PATH],
		"case_results": case_results.duplicate(),
	}


func _failed_case_count() -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


# --- Case 1: Riviera Run closed primary input ---------------------------------


func _case_riviera_closed_primary() -> Dictionary:
	var case := Case.new()
	case.name = "riviera_closed_primary"
	var table := _load_table(RIVIERA_PATH, RIVIERA_SPACING_M, true)
	case.check(table != null, "riviera builds a closed frame table")
	if table == null:
		return case.result()
	case.check(table.closed, "riviera table is closed")
	case.check(table.frame_count > 1000, "riviera frame count is plausible")
	var unique_rows: int = table.frame_count - 1
	var road_bounds := _frame_bounds(table)

	var terrain: CourseTerrainGenerator.TerrainResult = case.accepts_terrain(
		CourseTerrainGenerator.generate(table), "riviera terrain"
	)
	if terrain != null:
		var element := terrain.element
		case.check(element != null, "riviera terrain element exists")
		if element != null:
			case.equal(element.lod_count, 2, "riviera terrain has two LOD levels")
			case.equal(element.lod_names, ["medium", "low"], "riviera terrain LOD names")
			var medium: CourseGeneratorMesh = element.lod(0)
			var low: CourseGeneratorMesh = element.lod(1)
			case.check(medium != null and low != null, "riviera terrain LOD meshes exist")
			if medium != null and low != null:
				case.equal(
					medium.vertex_count,
					unique_rows * DEFAULT_MEDIUM_CROSS_SECTION_COUNT,
					"riviera terrain medium vertex count"
				)
				case.equal(
					medium.triangle_count,
					unique_rows * (DEFAULT_MEDIUM_CROSS_SECTION_COUNT - 1) * 2,
					"riviera terrain medium triangle count"
				)
				var low_row_count := _strided_row_count(unique_rows, DEFAULT_LOW_FRAME_STRIDE)
				case.equal(
					low.vertex_count,
					low_row_count * DEFAULT_LOW_CROSS_SECTION_COUNT,
					"riviera terrain low vertex count"
				)
				case.equal(
					low.triangle_count,
					low_row_count * (DEFAULT_LOW_CROSS_SECTION_COUNT - 1) * 2,
					"riviera terrain low triangle count"
				)
				case.check(
					low.vertex_count < medium.vertex_count,
					"riviera terrain low vertex count is a reduction"
				)
				case.check(
					low.triangle_count < medium.triangle_count,
					"riviera terrain low triangle count is a reduction"
				)
				case.measurements["terrain_medium_vertices"] = medium.vertex_count
				case.measurements["terrain_medium_triangles"] = medium.triangle_count
				case.measurements["terrain_low_vertices"] = low.vertex_count
				case.measurements["terrain_low_triangles"] = low.triangle_count
				case.check(_aabb_finite(medium.bounds), "riviera terrain medium bounds are finite")
				case.check(
					_bounds_contain(medium.bounds, road_bounds, BOUNDS_TOLERANCE_M),
					"riviera terrain bounds contain the road corridor"
				)
				var terrain_y := _terrain_y_range(table, DEFAULT_MARGIN_M, DEFAULT_SINK_M)
				case.check(
					medium.bounds.position.y >= terrain_y["min_y"] - BOUNDS_TOLERANCE_M,
					"riviera terrain lower y bound follows the frame elevation minus sink"
				)
				case.check(
					medium.bounds.position.y + medium.bounds.size.y
						<= terrain_y["max_y"] + BOUNDS_TOLERANCE_M,
					"riviera terrain upper y bound follows the frame elevation minus sink"
				)
				_check_mesh_winding(case, medium, 64)
				_check_terrain_elevation(case, table, medium, 64)

	var tunnel: CourseTunnelGenerator.TunnelResult = case.accepts_tunnel(
		CourseTunnelGenerator.generate(table), "riviera tunnel"
	)
	if tunnel != null:
		case.equal(tunnel.run_count, 1, "riviera has one tunnel run")
		case.check(tunnel.element != null, "riviera tunnel element exists")
		if tunnel.element != null:
			var mesh: CourseGeneratorMesh = tunnel.element.lod(0)
			case.check(mesh != null, "riviera tunnel mesh exists")
			if mesh != null:
				for surface_name in [
					"tunnel_interior",
					"tunnel_exterior",
					"tunnel_springline",
					"tunnel_entrance_cap",
					"tunnel_exit_cap",
				]:
					case.check(
						mesh.surface_names.has(surface_name),
						"riviera tunnel mesh has surface %s" % surface_name
					)
				if tunnel.runs.size() == 1:
					var run: CourseTunnelGenerator.TunnelRun = tunnel.runs[0]
					case.check(
						run.section_ids.has("riviera.12_cliff_tunnel"),
						"riviera tunnel run names the authored tunnel section"
					)
					case.equal(
						run.cap_triangle_count,
						4 * DEFAULT_ARCH_SEGMENTS,
						"riviera tunnel cap triangle count"
					)
					_check_tunnel_caps(case, table, mesh, run)
					_check_tunnel_interior(case, table, mesh, 32)
				case.check(
					_bounds_contain(mesh.bounds, _frames_bounds(table, tunnel), BOUNDS_TOLERANCE_M),
					"riviera tunnel bounds contain the tunnel corridor"
				)
				case.measurements["tunnel_runs"] = tunnel.run_count
				case.measurements["tunnel_vertices"] = mesh.vertex_count
				case.measurements["tunnel_triangles"] = mesh.triangle_count

	var barrier: CourseBarrierGenerator.BarrierResult = case.accepts_barrier(
		CourseBarrierGenerator.generate(table), "riviera barrier"
	)
	if barrier != null:
		case.equal(barrier.wall.lod_count, 2, "riviera barrier wall has two LOD levels")
		var expected_posts := _expected_post_count(
			table.total_length_m, DEFAULT_POST_SPACING_M, true
		)
		case.equal(
			barrier.posts.instance_count,
			expected_posts * 2,
			"riviera barrier post instance count"
		)
		case.equal(
			barrier.post_stations.size(),
			expected_posts,
			"riviera barrier post station count"
		)
		for index in range(1, barrier.post_stations.size()):
			case.close(
				float(barrier.post_stations[index]) - float(barrier.post_stations[index - 1]),
				DEFAULT_POST_SPACING_M,
				1.0e-6,
				"riviera barrier post spacing is fixed"
			)
		var wall_mesh: CourseGeneratorMesh = barrier.wall.lod(0)
		case.equal(
			wall_mesh.vertex_count,
			unique_rows * 12,
			"riviera barrier medium wall vertex count"
		)
		case.equal(
			wall_mesh.triangle_count,
			unique_rows * 12,
			"riviera barrier medium wall triangle count"
		)
		var inner_surface := wall_mesh.surface_names.find("barrier_inner")
		var outer_surface := wall_mesh.surface_names.find("barrier_outer")
		case.check(
			inner_surface >= 0 and outer_surface >= 0,
			"barrier wall has named inner and outer surfaces"
		)
		if inner_surface >= 0 and outer_surface >= 0:
			var inner_checked := 0
			var outer_checked := 0
			for index in range(wall_mesh.vertex_count):
				if inner_checked >= 64 and outer_checked >= 64:
					break
				var surface_id := wall_mesh.surface_id(index)
				if surface_id != inner_surface and surface_id != outer_surface:
					continue
				var frame := _nearest_frame(table, wall_mesh.vertex(index))
				if frame.is_empty():
					continue
				var lateral: float = (
					(wall_mesh.vertex(index) - (frame["position"] as Vector3))
					).dot(frame["right"] as Vector3)
				if absf(lateral) < 0.5:
					continue
				var side_sign := signf(lateral)
				var normal_dot: float = (
					wall_mesh.normal(index).dot(frame["right"] as Vector3)
				)
				if surface_id == inner_surface and inner_checked < 64:
					case.check(
						normal_dot * -side_sign > 0.9,
						"barrier inner face normal points toward the road"
					)
					inner_checked += 1
				elif surface_id == outer_surface and outer_checked < 64:
					case.check(
						normal_dot * side_sign > 0.9,
						"barrier outer face normal points away from the road"
					)
					outer_checked += 1
			case.check(
				inner_checked > 0 and outer_checked > 0,
				"barrier inner/outer normal sample is non-empty"
			)
		var post_mesh: CourseGeneratorMesh = barrier.posts.lod(0)
		case.equal(post_mesh.vertex_count, 8, "barrier post mesh vertex count")
		case.equal(post_mesh.triangle_count, 10, "barrier post mesh triangle count")
		case.check(
			_bounds_contain(wall_mesh.bounds, road_bounds, BOUNDS_TOLERANCE_M),
			"riviera barrier wall bounds contain the road corridor"
		)
		var wall_y := _barrier_wall_y_range(
			table, DEFAULT_EDGE_OFFSET_M, DEFAULT_WALL_WIDTH_M, DEFAULT_WALL_HEIGHT_M
		)
		case.check(
			wall_mesh.bounds.position.y >= wall_y["min_y"] - BOUNDS_TOLERANCE_M,
			"riviera barrier wall base follows the frame elevation"
		)
		case.check(
			wall_mesh.bounds.position.y + wall_mesh.bounds.size.y
				<= wall_y["max_y"] + BOUNDS_TOLERANCE_M,
			"riviera barrier wall top is one wall height above the frame elevation"
		)
		case.measurements["barrier_wall_medium_vertices"] = wall_mesh.vertex_count
		case.measurements["barrier_wall_medium_triangles"] = wall_mesh.triangle_count
		case.measurements["barrier_post_instances"] = barrier.posts.instance_count
		case.measurements["barrier_post_mesh_vertices"] = post_mesh.vertex_count
		case.measurements["barrier_post_mesh_triangles"] = post_mesh.triangle_count
		_check_barrier_posts(case, table, barrier, 32)

	var terrain_again: Dictionary = CourseTerrainGenerator.generate(table)
	case.check(terrain_again.get("ok", false), "riviera terrain is deterministic on rebuild")
	if terrain_again.get("ok", false) and terrain != null and terrain.element != null:
		var again_element: CourseTerrainGenerator.TerrainResult = terrain_again["terrain"]
		case.equal(
			_element_checksum(again_element.element),
			_element_checksum(terrain.element),
			"riviera terrain checksum is deterministic"
		)
	return case.result()


# --- Case 2: open straight ----------------------------------------------------


func _case_open_straight() -> Dictionary:
	var case := Case.new()
	case.name = "open_straight"
	var table := _load_table(OPEN_STRAIGHT_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "open straight builds a frame table")
	if table == null:
		return case.result()
	case.check(not table.closed, "open straight table is open")
	case.equal(table.frame_count, 21, "open straight frame count at 2 m spacing")
	case.equal(table.total_length_m, 40.0, "open straight total length")

	var terrain: CourseTerrainGenerator.TerrainResult = case.accepts_terrain(
		CourseTerrainGenerator.generate(table), "open straight terrain"
	)
	if terrain != null and terrain.element != null:
		var medium: CourseGeneratorMesh = terrain.element.lod(0)
		var low: CourseGeneratorMesh = terrain.element.lod(1)
		case.equal(medium.vertex_count, 21 * 7, "open straight terrain medium vertex count")
		case.equal(medium.triangle_count, 20 * 6 * 2, "open straight terrain medium triangle count")
		var low_row_count := _strided_row_count(21, DEFAULT_LOW_FRAME_STRIDE)
		case.equal(low.vertex_count, low_row_count * 3, "open straight terrain low vertex count")
		case.equal(low.triangle_count, (low_row_count - 1) * 2 * 2, "open straight terrain low triangle count")
		case.check(low.vertex_count < medium.vertex_count, "open straight terrain LOD reduction")
		_check_mesh_winding(case, medium, 32)
		_check_terrain_elevation(case, table, medium, 32)

	var tunnel: CourseTunnelGenerator.TunnelResult = case.accepts_tunnel(
		CourseTunnelGenerator.generate(table), "open straight tunnel"
	)
	if tunnel != null:
		case.equal(tunnel.run_count, 0, "open straight has no tunnel run")
		case.check(tunnel.element == null, "open straight tunnel element is null")

	var barrier: CourseBarrierGenerator.BarrierResult = case.accepts_barrier(
		CourseBarrierGenerator.generate(table), "open straight barrier"
	)
	if barrier != null:
		var expected_posts := _expected_post_count(40.0, DEFAULT_POST_SPACING_M, false)
		case.equal(expected_posts, 7, "open straight expected post count")
		case.equal(barrier.post_stations.size(), expected_posts, "open straight post station count")
		case.close(float(barrier.post_stations[0]), 0.0, 1.0e-9, "open straight first post at s=0")
		_check_barrier_posts(case, table, barrier, 16)
	return case.result()


# --- Case 3: open tunnel caps -------------------------------------------------


func _case_open_tunnel_caps() -> Dictionary:
	var case := Case.new()
	case.name = "open_tunnel_caps"
	var table := _load_table(OPEN_TUNNEL_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "open tunnel builds a frame table")
	if table == null:
		return case.result()
	case.equal(table.total_length_m, 120.0, "open tunnel total length")
	case.equal(table.frame_count, 61, "open tunnel frame count at 2 m spacing")

	var tunnel: CourseTunnelGenerator.TunnelResult = case.accepts_tunnel(
		CourseTunnelGenerator.generate(table), "open tunnel"
	)
	if tunnel != null:
		case.equal(tunnel.run_count, 1, "open tunnel has one run")
		case.check(tunnel.element != null, "open tunnel element exists")
		if tunnel.element != null and tunnel.runs.size() == 1:
			var run: CourseTunnelGenerator.TunnelRun = tunnel.runs[0]
			case.equal(run.start_frame_index, 30, "open tunnel run starts at the section boundary")
			case.equal(run.end_frame_index, 60, "open tunnel run ends at the final frame")
			case.close(run.start_s, 60.0, 1.0e-6, "open tunnel run start station")
			case.close(run.end_s, 120.0, 1.0e-6, "open tunnel run end station")
			case.equal(run.section_ids, ["lab.generators.open_tunnel"], "open tunnel run section ids")
			case.equal(run.cap_triangle_count, 4 * DEFAULT_ARCH_SEGMENTS, "open tunnel cap triangle count")
			var mesh: CourseGeneratorMesh = tunnel.element.lod(0)
			_check_tunnel_caps(case, table, mesh, run)
			_check_tunnel_interior(case, table, mesh, 32)
	return case.result()


# --- Case 4: negative controls ------------------------------------------------


func _case_negative_controls() -> Dictionary:
	var case := Case.new()
	case.name = "negative_controls"
	var table := _load_table(OPEN_STRAIGHT_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "negative controls have a valid open table")
	if table == null:
		return case.result()

	case.refuses(
		CourseTerrainGenerator.generate(null),
		CourseGeneratorContract.Refusal.BAD_TABLE,
		"null table refused by terrain"
	)
	case.refuses(
		CourseTunnelGenerator.generate(null),
		CourseGeneratorContract.Refusal.BAD_TABLE,
		"null table refused by tunnel"
	)
	case.refuses(
		CourseBarrierGenerator.generate(null),
		CourseGeneratorContract.Refusal.BAD_TABLE,
		"null table refused by barrier"
	)
	case.refuses(
		CourseTerrainGenerator.generate(table, {"margin_m": -1.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"negative terrain margin refused"
	)
	case.refuses(
		CourseTerrainGenerator.generate(table, {"unknown_option": 1}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"unknown terrain option refused"
	)
	case.refuses(
		CourseTerrainGenerator.generate(table, {"medium_cross_section_count": 2}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"too-coarse terrain cross-section refused"
	)
	case.refuses(
		CourseTerrainGenerator.generate(table, {"low_cross_section_count": 9}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"low cross-section above medium refused"
	)
	case.refuses(
		CourseTerrainGenerator.generate(table, {"low_frame_stride": 1}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"terrain stride 1 refused"
	)
	case.refuses(
		CourseTerrainGenerator.generate(table, {"max_draw_distance_m": 50.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"terrain max draw below switch refused"
	)
	case.refuses(
		CourseTunnelGenerator.generate(table, {"wall_thickness_m": 0.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"zero tunnel wall thickness refused"
	)
	case.refuses(
		CourseTunnelGenerator.generate(table, {"arch_segments": 2}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"too-coarse tunnel arch refused"
	)
	case.refuses(
		CourseTunnelGenerator.generate(table, {"tunnel_section_ids": "lab"}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"non-array tunnel section ids refused"
	)
	case.refuses(
		CourseBarrierGenerator.generate(table, {"post_spacing_m": 0.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"zero post spacing refused"
	)
	case.refuses(
		CourseBarrierGenerator.generate(table, {"low_frame_stride": 1}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"barrier stride 1 refused"
	)

	# Malformed frame tables, built through the real FrameTable container.
	var frames: Array = table.frames

	var missing: Array = frames.duplicate(true)
	(missing[0] as Dictionary).erase("position")
	case.refuses(
		CourseTerrainGenerator.generate(_remake_table(table, missing)),
		CourseGeneratorContract.Refusal.BAD_FRAME,
		"missing frame key refused"
	)

	var nonfinite: Array = frames.duplicate(true)
	(nonfinite[0] as Dictionary)["position"] = Vector3(NAN, 0.0, 0.0)
	case.refuses(
		CourseTerrainGenerator.generate(_remake_table(table, nonfinite)),
		CourseGeneratorContract.Refusal.BAD_FRAME,
		"nonfinite frame position refused"
	)

	var zero_axis: Array = frames.duplicate(true)
	(zero_axis[0] as Dictionary)["forward"] = Vector3.ZERO
	case.refuses(
		CourseTerrainGenerator.generate(_remake_table(table, zero_axis)),
		CourseGeneratorContract.Refusal.BAD_FRAME_AXES,
		"degenerate frame forward refused"
	)

	var zero_width: Array = frames.duplicate(true)
	(zero_width[0] as Dictionary)["width_m"] = 0.0
	case.refuses(
		CourseBarrierGenerator.generate(_remake_table(table, zero_width)),
		CourseGeneratorContract.Refusal.BAD_WIDTH,
		"zero frame width refused"
	)

	var nonmonotonic: Array = frames.duplicate(true)
	(nonmonotonic[1] as Dictionary)["s"] = 0.0
	case.refuses(
		CourseTunnelGenerator.generate(_remake_table(table, nonmonotonic)),
		CourseGeneratorContract.Refusal.NONMONOTONIC_STATIONS,
		"nonmonotonic frame stations refused"
	)

	var empty_id: Array = frames.duplicate(true)
	(empty_id[0] as Dictionary)["section_id"] = ""
	case.refuses(
		CourseTerrainGenerator.generate(_remake_table(table, empty_id)),
		CourseGeneratorContract.Refusal.BAD_ID,
		"empty frame section id refused"
	)

	# Closed seam mismatch.
	var closed_table := _load_table(RIVIERA_PATH, RIVIERA_SPACING_M, true)
	case.check(closed_table != null, "riviera closed table for the seam control")
	if closed_table != null:
		var closed_frames: Array = closed_table.frames.duplicate(true)
		(closed_frames[closed_frames.size() - 1] as Dictionary)["position"] = (
			(closed_frames[closed_frames.size() - 1] as Dictionary)["position"] as Vector3
		) + Vector3(10.0, 0.0, 0.0)
		case.refuses(
			CourseTerrainGenerator.generate(_remake_table(closed_table, closed_frames)),
			CourseGeneratorContract.Refusal.CLOSED_SEAM_MISMATCH,
			"broken closed seam refused"
		)

	# A single-frame tunnel run is degenerate.
	var short_frames := [
		_make_manual_frame(0, 0.0, 0.0, "lab.approach", 10.0),
		_make_manual_frame(1, 1.0, -1.0, "lab.tunnel", 10.0),
		_make_manual_frame(2, 2.0, -2.0, "lab.approach", 10.0),
	]
	var short_table := RoadTransportFrame.FrameTable.make(
		"lab.generators.negative",
		"0.1.0",
		1.0,
		2.0,
		{},
		short_frames,
		false,
		{}
	)
	case.refuses(
		CourseTunnelGenerator.generate(short_table),
		CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
		"single-frame tunnel run refused",
		"at least two frames"
	)

	# The mesh container itself fails loudly on inconsistent data.
	case.check(
		CourseGeneratorMesh.make(
			PackedVector3Array(),
			PackedVector3Array(),
			PackedVector2Array(),
			PackedInt32Array(),
			PackedInt32Array(),
			["geometry"]
		) == null,
		"empty mesh data is refused"
	)
	case.check(
		CourseGeneratorMesh.make(
			PackedVector3Array([Vector3.ZERO]),
			PackedVector3Array([Vector3.UP]),
			PackedVector2Array([Vector2.ZERO]),
			PackedInt32Array([0, 0, 0]),
			PackedInt32Array([0]),
			["geometry"]
		) != null,
		"a minimal valid triangle mesh is accepted"
	)
	return case.result()


# --- Case 5: determinism and copy safety --------------------------------------


func _case_determinism_and_copy_safety() -> Dictionary:
	var case := Case.new()
	case.name = "determinism_and_copy_safety"
	var table := _load_table(OPEN_STRAIGHT_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "determinism case has a valid open table")
	if table == null:
		return case.result()

	var first: CourseTerrainGenerator.TerrainResult = case.accepts_terrain(
		CourseTerrainGenerator.generate(table), "first terrain"
	)
	var second: CourseTerrainGenerator.TerrainResult = case.accepts_terrain(
		CourseTerrainGenerator.generate(table), "second terrain"
	)
	if first != null and second != null and first.element != null and second.element != null:
		case.equal(
			_element_checksum(first.element),
			_element_checksum(second.element),
			"open terrain checksum is deterministic"
		)
		case.equal(
			JSON.stringify(first.element.to_dictionary()),
			JSON.stringify(second.element.to_dictionary()),
			"open terrain serialization is deterministic"
		)
		var stolen_vertices := first.element.lod(0).vertices()
		stolen_vertices[0] = Vector3(12345.0, 67890.0, -1.0)
		case.vector_close(
			first.element.lod(0).vertex(0),
			second.element.lod(0).vertex(0),
			0.0,
			"mutating a returned vertex copy cannot rewrite the stored mesh"
		)
		var stolen_instances := first.element.instances
		stolen_instances.append({"transform": Transform3D(), "variation": 99})
		case.equal(
			first.element.instance_count,
			second.element.instance_count,
			"mutating a returned instance copy cannot rewrite the stored element"
		)

	var frames: Array = table.frames
	frames[0]["position"] = Vector3(999.0, 999.0, 999.0)
	var after_mutation: CourseTerrainGenerator.TerrainResult = case.accepts_terrain(
		CourseTerrainGenerator.generate(table), "terrain after local frame copy mutation"
	)
	if after_mutation != null and after_mutation.element != null and first != null and first.element != null:
		case.equal(
			_element_checksum(after_mutation.element),
			_element_checksum(first.element),
			"mutating a local frame copy cannot change a later generation"
		)

	var tunnel_table := _load_table(OPEN_TUNNEL_PATH, OPEN_SPACING_M, false)
	case.check(tunnel_table != null, "determinism case has a valid tunnel table")
	if tunnel_table != null:
		var tunnel_first: CourseTunnelGenerator.TunnelResult = case.accepts_tunnel(
			CourseTunnelGenerator.generate(tunnel_table), "first tunnel"
		)
		var tunnel_second: CourseTunnelGenerator.TunnelResult = case.accepts_tunnel(
			CourseTunnelGenerator.generate(tunnel_table), "second tunnel"
		)
		if tunnel_first != null and tunnel_second != null \
				and tunnel_first.element != null and tunnel_second.element != null:
			case.equal(
				_element_checksum(tunnel_first.element),
				_element_checksum(tunnel_second.element),
				"open tunnel checksum is deterministic"
			)
		var barrier_first: CourseBarrierGenerator.BarrierResult = case.accepts_barrier(
			CourseBarrierGenerator.generate(tunnel_table), "first barrier"
		)
		var barrier_second: CourseBarrierGenerator.BarrierResult = case.accepts_barrier(
			CourseBarrierGenerator.generate(tunnel_table), "second barrier"
		)
		if barrier_first != null and barrier_second != null:
			case.equal(
				_element_checksum(barrier_first.wall),
				_element_checksum(barrier_second.wall),
				"open barrier wall checksum is deterministic"
			)
			case.equal(
				_element_checksum(barrier_first.posts),
				_element_checksum(barrier_second.posts),
				"open barrier posts checksum is deterministic"
			)
	return case.result()


# --- Shared check helpers -----------------------------------------------------


func _check_mesh_winding(p_case: Case, p_mesh: CourseGeneratorMesh, p_samples: int) -> void:
	if p_mesh == null or p_mesh.triangle_count == 0:
		p_case.check(false, "mesh winding sample needs triangles")
		return
	var step := maxi(1, p_mesh.triangle_count / maxi(1, p_samples))
	var checked := 0
	for triangle in range(0, p_mesh.triangle_count, step):
		var i0 := p_mesh.index(triangle * 3)
		var i1 := p_mesh.index(triangle * 3 + 1)
		var i2 := p_mesh.index(triangle * 3 + 2)
		var v0 := p_mesh.vertex(i0)
		var v1 := p_mesh.vertex(i1)
		var v2 := p_mesh.vertex(i2)
		var rhs := (v1 - v0).cross(v2 - v0)
		var normal := (
			(p_mesh.normal(i0) + p_mesh.normal(i1) + p_mesh.normal(i2)) as Vector3
		)
		if normal.length_squared() <= 0.0:
			p_case.check(false, "mesh winding sample has a zero stored normal")
			return
		p_case.check(
			rhs.dot(normal.normalized()) < 0.0,
			"mesh triangle front face points along the stored outward normal"
		)
		checked += 1
	p_case.check(checked > 0, "mesh winding sample is non-empty")


func _check_terrain_elevation(
	p_case: Case,
	p_table: RoadTransportFrame.FrameTable,
	p_mesh: CourseGeneratorMesh,
	p_samples: int
) -> void:
	if p_mesh == null or p_mesh.vertex_count == 0:
		p_case.check(false, "terrain elevation sample needs vertices")
		return
	var step := maxi(1, p_mesh.vertex_count / maxi(1, p_samples))
	var checked := 0
	for index in range(0, p_mesh.vertex_count, step):
		var vertex := p_mesh.vertex(index)
		var frame := _nearest_frame(p_table, vertex)
		if frame.is_empty():
			p_case.check(false, "terrain elevation sample found no nearest frame")
			return
		var height: float = (vertex - (frame["position"] as Vector3)).dot(frame["up"] as Vector3)
		p_case.close(
			height,
			-DEFAULT_SINK_M,
			ELEVATION_TOLERANCE_M,
			"terrain sample follows the frame elevation minus the documented sink"
		)
		checked += 1
	p_case.check(checked > 0, "terrain elevation sample is non-empty")


func _check_tunnel_caps(
	p_case: Case,
	p_table: RoadTransportFrame.FrameTable,
	p_mesh: CourseGeneratorMesh,
	p_run: CourseTunnelGenerator.TunnelRun
) -> void:
	if p_mesh == null:
		p_case.check(false, "tunnel cap check needs a mesh")
		return
	var first: Dictionary = p_table.frame(p_run.start_frame_index)
	var last: Dictionary = p_table.frame(p_run.end_frame_index)
	var entrance_surface := p_mesh.surface_names.find("tunnel_entrance_cap")
	var exit_surface := p_mesh.surface_names.find("tunnel_exit_cap")
	if entrance_surface < 0 or exit_surface < 0:
		p_case.check(false, "tunnel cap surfaces are present")
		return
	var entrance_count := 0
	var exit_count := 0
	for index in range(p_mesh.vertex_count):
		var surface := p_mesh.surface_id(index)
		var vertex := p_mesh.vertex(index)
		if surface == entrance_surface:
			p_case.close(
				(vertex - first["position"]).dot(first["forward"]),
				0.0,
				BOUNDS_TOLERANCE_M,
				"entrance cap vertex lies on the first tunnel frame plane"
			)
			p_case.vector_close(
				p_mesh.normal(index),
				-first["forward"],
				0.01,
				"entrance cap normal faces out of the tunnel"
			)
			entrance_count += 1
		elif surface == exit_surface:
			p_case.close(
				(vertex - last["position"]).dot(last["forward"]),
				0.0,
				BOUNDS_TOLERANCE_M,
				"exit cap vertex lies on the last tunnel frame plane"
			)
			p_case.vector_close(
				p_mesh.normal(index),
				last["forward"],
				0.01,
				"exit cap normal faces out of the tunnel"
			)
			exit_count += 1
	p_case.equal(entrance_count, 2 * (DEFAULT_ARCH_SEGMENTS + 1), "entrance cap vertex count")
	p_case.equal(exit_count, 2 * (DEFAULT_ARCH_SEGMENTS + 1), "exit cap vertex count")


func _check_tunnel_interior(
	p_case: Case,
	p_table: RoadTransportFrame.FrameTable,
	p_mesh: CourseGeneratorMesh,
	p_samples: int
) -> void:
	if p_mesh == null:
		p_case.check(false, "tunnel interior check needs a mesh")
		return
	var surface := p_mesh.surface_names.find("tunnel_interior")
	if surface < 0:
		p_case.check(false, "tunnel interior surface is present")
		return
	var step := maxi(1, p_mesh.vertex_count / maxi(1, p_samples))
	var checked := 0
	for index in range(0, p_mesh.vertex_count, step):
		if p_mesh.surface_id(index) != surface:
			continue
		var vertex := p_mesh.vertex(index)
		var frame := _nearest_frame(p_table, vertex)
		if frame.is_empty():
			continue
		var radial: Vector3 = vertex - (frame["position"] as Vector3)
		if radial.length_squared() <= 1.0e-6:
			continue
		p_case.check(
			p_mesh.normal(index).dot(radial.normalized()) < 0.0,
			"tunnel interior normal points toward the road centre"
		)
		checked += 1
	p_case.check(checked > 0, "tunnel interior sample is non-empty")


func _check_barrier_posts(
	p_case: Case,
	p_table: RoadTransportFrame.FrameTable,
	p_barrier: CourseBarrierGenerator.BarrierResult,
	p_samples: int
) -> void:
	if p_barrier == null or p_barrier.posts == null:
		p_case.check(false, "barrier post check needs a posts element")
		return
	var stations: Array = p_barrier.post_stations
	if stations.is_empty():
		p_case.check(false, "barrier post check needs stations")
		return
	var step := maxi(1, stations.size() / maxi(1, p_samples))
	var checked := 0
	for station_index in range(0, stations.size(), step):
		var pose := _pose_at_station(p_table, float(stations[station_index]))
		if pose.is_empty():
			p_case.check(false, "barrier post pose interpolation succeeded")
			return
		for side_index in range(2):
			var instance_index := station_index * 2 + side_index
			if instance_index >= p_barrier.posts.instance_count:
				p_case.check(false, "barrier post instance index is in range")
				return
			var instance: Dictionary = p_barrier.posts.instance(instance_index)
			var base: Vector3 = instance["transform"].origin
			var side := -1.0 if side_index == 0 else 1.0
			p_case.close(
				(base - pose["position"]).dot(pose["right"]),
				side * (float(pose["half_width"]) + DEFAULT_EDGE_OFFSET_M),
				0.01,
				"barrier post base is on its barrier line"
			)
			p_case.close(
				(base - pose["position"]).dot(pose["up"]),
				0.0,
				0.01,
				"barrier post base sits on the frame elevation"
			)
		checked += 1
	p_case.check(checked > 0, "barrier post sample is non-empty")


# --- Construction and serialization helpers ----------------------------------


func _load_table(p_path: String, p_spacing: float, p_closed: bool) -> RoadTransportFrame.FrameTable:
	if not FileAccess.file_exists(p_path):
		return null
	var text := FileAccess.get_file_as_string(p_path)
	if text.strip_edges().is_empty():
		return null
	var parsed: Dictionary = RoadSourceDocument.parse_json(text)
	if not bool(parsed.get("ok", false)):
		return null
	var sampled: Dictionary = RoadArcSampler.build_uniform_table(parsed["document"], p_spacing)
	if not bool(sampled.get("ok", false)):
		return null
	var built: Dictionary
	if p_closed:
		built = RoadTransportFrame.build_closed_frame_table(sampled["table"])
	else:
		built = RoadTransportFrame.build_open_frame_table(sampled["table"])
	if not bool(built.get("ok", false)):
		return null
	return built["frame_table"]


func _remake_table(
	p_table: RoadTransportFrame.FrameTable,
	p_frames: Array
) -> RoadTransportFrame.FrameTable:
	return RoadTransportFrame.FrameTable.make(
		p_table.course_id,
		p_table.revision,
		p_table.sample_spacing_m,
		p_table.total_length_m,
		p_table.source_summary,
		p_frames,
		p_table.closed,
		p_table.closed_seam
	)


func _make_manual_frame(
	p_index: int,
	p_s: float,
	p_z: float,
	p_section_id: String,
	p_width: float
) -> Dictionary:
	var forward := Vector3(0.0, 0.0, -1.0)
	var right := Vector3(1.0, 0.0, 0.0)
	var up := Vector3(0.0, 1.0, 0.0)
	var role := "interior"
	if p_index == 0:
		role = "open_start"
	elif p_index == 2:
		role = "open_end"
	return {
		"index": p_index,
		"s": p_s,
		"position": Vector3(0.0, 0.0, p_z),
		"forward": forward,
		"right": right,
		"up": up,
		"basis": Basis(right, up, -forward),
		"width_m": p_width,
		"bank_deg": 0.0,
		"grade_dy_ds": 0.0,
		"span_index": 0,
		"span_t": 0.0,
		"section_id": p_section_id,
		"surface_id": "asphalt",
		"sample_role": role,
	}


func _nearest_frame(p_table: RoadTransportFrame.FrameTable, p_vertex: Vector3) -> Dictionary:
	var frames: Array = p_table.frames
	if frames.is_empty():
		return {}
	var best: Dictionary = frames[0]
	var best_distance := (p_vertex - (best["position"] as Vector3)).length_squared()
	for index in range(1, frames.size()):
		var frame: Dictionary = frames[index]
		var distance := (p_vertex - (frame["position"] as Vector3)).length_squared()
		if distance < best_distance:
			best_distance = distance
			best = frame
	return best


func _pose_at_station(p_table: RoadTransportFrame.FrameTable, p_s: float) -> Dictionary:
	var frames: Array = p_table.frames
	if frames.is_empty():
		return {}
	var count := frames.size()
	if p_s <= float(frames[0]["s"]):
		return _normalized_pose(frames[0])
	if p_s >= float(frames[count - 1]["s"]):
		return _normalized_pose(frames[count - 1])
	var index := 0
	while index < count - 2 and float(frames[index + 1]["s"]) < p_s:
		index += 1
	var a: Dictionary = frames[index]
	var b: Dictionary = frames[index + 1]
	var span := float(b["s"]) - float(a["s"])
	var t := 0.0 if span <= 0.0 else (p_s - float(a["s"])) / span
	var forward: Vector3 = (a["forward"] as Vector3).lerp(b["forward"], t)
	if forward.length_squared() <= 1.0e-12:
		return {}
	forward = forward.normalized()
	var right_guess: Vector3 = (a["right"] as Vector3).lerp(b["right"], t)
	var right := right_guess - forward * right_guess.dot(forward)
	if right.length_squared() <= 1.0e-12:
		return {}
	right = right.normalized()
	var up := right.cross(forward).normalized()
	return {
		"position": (a["position"] as Vector3).lerp(b["position"], t),
		"forward": forward,
		"right": right,
		"up": up,
		"half_width": lerpf(float(a["width_m"]), float(b["width_m"]), t) * 0.5,
	}


func _normalized_pose(p_frame: Dictionary) -> Dictionary:
	return {
		"position": p_frame["position"],
		"forward": p_frame["forward"],
		"right": p_frame["right"],
		"up": p_frame["up"],
		"half_width": float(p_frame["width_m"]) * 0.5,
	}


func _terrain_y_range(p_table: RoadTransportFrame.FrameTable, p_margin: float, p_sink: float) -> Dictionary:
	var frames: Array = p_table.frames
	var min_y := INF
	var max_y := -INF
	for frame in frames:
		var half := float(frame["width_m"]) * 0.5 + p_margin
		var center_y := (frame["position"] as Vector3).y - (frame["up"] as Vector3).y * p_sink
		var swing := absf((frame["right"] as Vector3).y) * half
		min_y = minf(min_y, center_y - swing)
		max_y = maxf(max_y, center_y + swing)
	return {"min_y": min_y, "max_y": max_y}


func _barrier_wall_y_range(
	p_table: RoadTransportFrame.FrameTable,
	p_edge_offset: float,
	p_wall_width: float,
	p_wall_height: float
) -> Dictionary:
	var frames: Array = p_table.frames
	var min_y := INF
	var max_y := -INF
	for frame in frames:
		var half := float(frame["width_m"]) * 0.5
		var center := half + p_edge_offset
		var lateral_min := -center - p_wall_width * 0.5
		var lateral_max := center + p_wall_width * 0.5
		var right_y := (frame["right"] as Vector3).y
		var base_min := (frame["position"] as Vector3).y + right_y * lateral_min
		var base_max := (frame["position"] as Vector3).y + right_y * lateral_max
		var up_y := (frame["up"] as Vector3).y
		min_y = minf(min_y, minf(base_min, base_max))
		max_y = maxf(max_y, maxf(base_min, base_max) + up_y * p_wall_height)
	return {"min_y": min_y, "max_y": max_y}


func _frame_bounds(p_table: RoadTransportFrame.FrameTable) -> Dictionary:
	var frames: Array = p_table.frames
	var min_vector: Vector3 = frames[0]["position"]
	var max_vector: Vector3 = frames[0]["position"]
	for index in range(1, frames.size()):
		var position: Vector3 = frames[index]["position"]
		min_vector = min_vector.min(position)
		max_vector = max_vector.max(position)
	return {
		"min": min_vector,
		"max": max_vector,
		"min_x": min_vector.x,
		"max_x": max_vector.x,
		"min_y": min_vector.y,
		"max_y": max_vector.y,
		"min_z": min_vector.z,
		"max_z": max_vector.z,
	}


func _frames_bounds(
	p_table: RoadTransportFrame.FrameTable,
	p_tunnel: CourseTunnelGenerator.TunnelResult
) -> Dictionary:
	if p_tunnel == null or p_tunnel.runs.is_empty():
		return _frame_bounds(p_table)
	var first_index: int = p_tunnel.runs[0].start_frame_index
	var last_index: int = p_tunnel.runs[p_tunnel.runs.size() - 1].end_frame_index
	var min_vector: Vector3 = p_table.frame(first_index)["position"]
	var max_vector: Vector3 = p_table.frame(first_index)["position"]
	for index in range(first_index, last_index + 1):
		var position: Vector3 = p_table.frame(index)["position"]
		min_vector = min_vector.min(position)
		max_vector = max_vector.max(position)
	return {"min": min_vector, "max": max_vector}


func _bounds_contain(p_bounds: AABB, p_other: Dictionary, p_tolerance: float) -> bool:
	if not _aabb_finite(p_bounds):
		return false
	var other_min: Vector3 = p_other["min"]
	var other_max: Vector3 = p_other["max"]
	return (
		p_bounds.position.x <= other_min.x + p_tolerance
		and p_bounds.position.y <= other_min.y + p_tolerance
		and p_bounds.position.z <= other_min.z + p_tolerance
		and p_bounds.position.x + p_bounds.size.x >= other_max.x - p_tolerance
		and p_bounds.position.y + p_bounds.size.y >= other_max.y - p_tolerance
		and p_bounds.position.z + p_bounds.size.z >= other_max.z - p_tolerance
	)


func _aabb_finite(p_bounds: AABB) -> bool:
	return (
		is_finite(p_bounds.position.x)
		and is_finite(p_bounds.position.y)
		and is_finite(p_bounds.position.z)
		and is_finite(p_bounds.size.x)
		and is_finite(p_bounds.size.y)
		and is_finite(p_bounds.size.z)
	)


func _strided_row_count(p_row_count: int, p_stride: int) -> int:
	if p_stride <= 1:
		return p_row_count
	var count := (p_row_count + p_stride - 1) / p_stride
	if (count - 1) * p_stride < p_row_count - 1:
		count += 1
	return count


func _expected_post_count(p_total: float, p_spacing: float, p_closed: bool) -> int:
	var count := 0
	var index := 0
	while true:
		var station := float(index) * p_spacing
		if station > p_total + 1.0e-9:
			break
		if p_closed and station >= p_total - 1.0e-9:
			break
		count += 1
		index += 1
	return count


func _element_checksum(p_element) -> float:
	if p_element == null:
		return 0.0
	var sum := 0.0
	for level in range(p_element.lod_count):
		var mesh: CourseGeneratorMesh = p_element.lod(level)
		if mesh == null:
			continue
		for index in range(mesh.vertex_count):
			var vertex := mesh.vertex(index)
			sum = fmod(
				sum + absf(vertex.x) * 1.0 + absf(vertex.y) * 2.0 + absf(vertex.z) * 3.0,
				1.0e12
			)
		for index in range(mesh.triangle_count):
			sum = fmod(sum + float(mesh.index(index * 3)) * 0.5, 1.0e12)
	for index in range(p_element.instance_count):
		var instance: Dictionary = p_element.instance(index)
		var transform: Transform3D = instance["transform"]
		sum = fmod(
			sum + absf(transform.origin.x) * 1.0 + absf(transform.origin.y) * 2.0
			+ absf(transform.origin.z) * 3.0,
			1.0e12
		)
	return sum
