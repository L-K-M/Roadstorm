class_name CourseSceneryLabChecks
extends CourseGeneratorsLabChecks
## Focused checks for the bounded M2.4 bridge, tree, cliff and sign generator
## slice. It extends the committed terrain/tunnel/barrier checks so the shared
## `Case`, table loader and serialization helpers are reused, and adds one case
## per generator plus negative controls and determinism. These checks prove plain
## mesh/scenery data only: counts, bounds, LOD reduction, placement, surface
## names and deterministic rebuilds. They build no scene, run no physics, time
## no clock, use no RNG and claim neither M2.4 nor milestone acceptance.

const CourseBridgeGenerator := preload("res://src/course/generators/course_bridge_generator.gd")
const CourseTreeGenerator := preload("res://src/course/generators/course_tree_generator.gd")
const CourseCliffGenerator := preload("res://src/course/generators/course_cliff_generator.gd")
const CourseSignGenerator := preload("res://src/course/generators/course_sign_generator.gd")

const OPEN_CLIFF_PATH := "res://tools/course_generators_lab/fixtures/course_generators_open_cliff.json"
const OPEN_BRIDGE_PATH := "res://tools/course_generators_lab/fixtures/course_generators_open_bridge.json"

const DEFAULT_TERRAIN_REFERENCE_Y_M := 0.0
const DEFAULT_BRIDGE_MIN_CLEARANCE_M := 8.0
const DEFAULT_PIER_SPACING_M := 24.0
const DEFAULT_CLIFF_MIN_GRADE := 0.10
const DEFAULT_CLIFF_SIDES := "both"
const DEFAULT_TREE_SPACING_M := 12.0
const DEFAULT_TREE_SIDES := "both"
const DEFAULT_SIGN_SIDE := "right"

var scenery_case_results: Array[Dictionary] = []
var scenery_checks := 0
var scenery_failures := 0


func run_scenery_all() -> Dictionary:
	for call in [
		Callable(self, "_case_riviera_bridge"),
		Callable(self, "_case_open_tree_field"),
		Callable(self, "_case_open_cliff_face"),
		Callable(self, "_case_open_sign_line"),
		Callable(self, "_case_scenery_negative_controls"),
		Callable(self, "_case_scenery_determinism_and_copy_safety"),
	]:
		var result: Dictionary = call.call()
		scenery_case_results.append(result)
		scenery_checks += int(result["checks"])
		scenery_failures += int(result["checks_failed"])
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
		"pass": scenery_failures == 0,
		"cases": scenery_case_results.size(),
		"cases_passed": scenery_case_results.size() - _scenery_failed_case_count(),
		"checks": scenery_checks,
		"checks_failed": scenery_failures,
		"inputs": [RIVIERA_PATH, OPEN_STRAIGHT_PATH, OPEN_CLIFF_PATH, OPEN_BRIDGE_PATH],
		"case_results": scenery_case_results.duplicate(),
	}


func _scenery_failed_case_count() -> int:
	var failed := 0
	for result in scenery_case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


# --- Case 1: Riviera closed bridge --------------------------------------------


func _case_riviera_bridge() -> Dictionary:
	var case := Case.new()
	case.name = "riviera_bridge"
	var table := _load_table(RIVIERA_PATH, RIVIERA_SPACING_M, true)
	case.check(table != null, "riviera builds a closed frame table for the bridge case")
	if table == null:
		return case.result()
	case.check(table.closed, "riviera bridge table is closed")

	var result: Dictionary = CourseBridgeGenerator.generate(table)
	var bridge = _accepts(case, result, "bridge", "riviera bridge")
	if bridge != null:
		case.check(bridge.deck != null, "riviera bridge deck exists")
		case.check(bridge.piers != null, "riviera bridge piers exist")
		if bridge.deck != null and bridge.piers != null:
			var expected_runs := _expected_bridge_runs(
				table, [], DEFAULT_TERRAIN_REFERENCE_Y_M, DEFAULT_BRIDGE_MIN_CLEARANCE_M
			)
			case.equal(bridge.span_count, expected_runs.size(), "riviera bridge span count")
			if expected_runs.size() == 1 and bridge.spans.size() == 1:
				var run_frames: Array = expected_runs[0]
				var span: CourseBridgeGenerator.BridgeSpan = bridge.spans[0]
				case.equal(span.frame_count, run_frames.size(), "riviera bridge span frame count")
				case.equal(span.start_frame_index, int(run_frames[0]["index"]), "riviera bridge span start index")
				case.equal(span.end_frame_index, int(run_frames[run_frames.size() - 1]["index"]), "riviera bridge span end index")
				case.close(span.start_s, float(run_frames[0]["s"]), 1.0e-6, "riviera bridge span start station")
				case.close(span.end_s, float(run_frames[run_frames.size() - 1]["s"]), 1.0e-6, "riviera bridge span end station")
				var frame_count := run_frames.size()
				case.equal(
					bridge.deck.lod(0).vertex_count,
					8 * frame_count + 8,
					"riviera bridge deck medium vertex count"
				)
				case.equal(
					bridge.deck.lod(0).triangle_count,
					8 * frame_count - 4,
					"riviera bridge deck medium triangle count"
				)
				var low_rows := _strided_row_count(frame_count, 4)
				case.equal(
					bridge.deck.lod(1).vertex_count,
					8 * low_rows + 8,
					"riviera bridge deck low vertex count"
				)
				case.equal(
					bridge.deck.lod(1).triangle_count,
					8 * low_rows - 4,
					"riviera bridge deck low triangle count"
				)
				case.check(
					bridge.deck.lod(1).vertex_count < bridge.deck.lod(0).vertex_count,
					"riviera bridge deck low is a reduction"
				)
				for surface_name in [
					"bridge_deck_top",
					"bridge_deck_soffit",
					"bridge_deck_side",
					"bridge_deck_end",
				]:
					case.check(
						bridge.deck.lod(0).surface_names.has(surface_name),
						"riviera bridge deck has surface %s" % surface_name
					)
				case.check(
					_bounds_cover_xz(
						bridge.deck.lod(0).bounds,
						_frames_bounds_for_indices(table, run_frames),
						BOUNDS_TOLERANCE_M
					),
					"riviera bridge deck bounds cover the bridge corridor in XZ"
				)
				case.check(
					_aabb_finite(bridge.deck.lod(0).bounds),
					"riviera bridge deck bounds are finite"
				)
				case.equal(
					bridge.piers.lod(0).surface_names,
					["bridge_pier"],
					"riviera bridge pier surface name"
				)
				case.equal(
					bridge.piers.instance_count,
					2 * bridge.pier_station_count,
					"riviera bridge pier instances are two per station"
				)
				case.equal(
					bridge.pier_instance_count,
					bridge.piers.instance_count,
					"riviera bridge pier count agrees with the element"
				)
				case.check(
					bridge.pier_station_count > 0,
					"riviera bridge has pier stations"
				)
				_check_bridge_piers(case, table, bridge, DEFAULT_TERRAIN_REFERENCE_Y_M, 32)
				case.measurements["bridge_span_count"] = bridge.span_count
				case.measurements["bridge_deck_medium_vertices"] = bridge.deck.lod(0).vertex_count
				case.measurements["bridge_deck_medium_triangles"] = bridge.deck.lod(0).triangle_count
				case.measurements["bridge_deck_low_vertices"] = bridge.deck.lod(1).vertex_count
				case.measurements["bridge_deck_low_triangles"] = bridge.deck.lod(1).triangle_count
				case.measurements["bridge_pier_stations"] = bridge.pier_station_count
				case.measurements["bridge_pier_instances"] = bridge.piers.instance_count

	var tagged: Dictionary = CourseBridgeGenerator.generate(table, {
		"bridge_section_ids": ["riviera.12_cliff_tunnel"],
	})
	var tagged_bridge = _accepts(case, tagged, "bridge", "riviera tagged bridge")
	if tagged_bridge != null:
		case.equal(tagged_bridge.span_count, 1, "riviera tagged bridge has one span")
		if tagged_bridge.spans.size() == 1:
			case.check(
				tagged_bridge.spans[0].frame_count > 2,
				"riviera tagged bridge span has frames"
			)

	var none: Dictionary = CourseBridgeGenerator.generate(table, {
		"bridge_min_clearance_m": 1000.0,
	})
	var none_bridge = _accepts(case, none, "bridge", "riviera high-clearance bridge")
	if none_bridge != null:
		case.equal(none_bridge.span_count, 0, "riviera high clearance finds no span")
		case.check(none_bridge.deck == null, "riviera high clearance deck is null")
		case.check(none_bridge.piers == null, "riviera high clearance piers are null")
	return case.result()


# --- Case 2: open straight trees ---------------------------------------------


func _case_open_tree_field() -> Dictionary:
	var case := Case.new()
	case.name = "open_tree_field"
	var table := _load_table(OPEN_STRAIGHT_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "open straight builds a frame table for the tree case")
	if table == null:
		return case.result()

	var result: Dictionary = CourseTreeGenerator.generate(table, {
		"tree_spacing_m": 8.0,
		"tree_lateral_offset_m": 3.0,
		"tree_lateral_jitter_m": 0.0,
		"tree_sides": "both",
	})
	var tree = _accepts(case, result, "tree", "open straight trees")
	if tree != null and tree.element != null:
		var element = tree.element
		case.equal(element.lod_count, 2, "open tree element has two LOD levels")
		case.equal(element.lod_names, ["medium", "low"], "open tree LOD names")
		case.equal(tree.station_count, 6, "open tree station count")
		case.equal(tree.instance_count, 12, "open tree instance count")
		case.equal(tree.side_counts, {"left": 6, "right": 6}, "open tree side counts")
		case.equal(element.lod(0).vertex_count, 64, "open tree medium vertex count")
		case.equal(element.lod(0).triangle_count, 64, "open tree medium triangle count")
		case.equal(element.lod(1).vertex_count, 18, "open tree low vertex count")
		case.equal(element.lod(1).triangle_count, 18, "open tree low triangle count")
		case.check(
			element.lod(1).vertex_count < element.lod(0).vertex_count,
			"open tree low is a reduction"
		)
		for surface_name in ["tree_trunk", "tree_canopy"]:
			case.check(
				element.lod(0).surface_names.has(surface_name),
				"open tree mesh has surface %s" % surface_name
			)
		case.check(
			element.lod(0).surface_vertex_count(element.lod(0).surface_names.find("tree_trunk")) > 0,
			"open tree trunk surface has vertices"
		)
		case.check(
			element.lod(0).surface_vertex_count(element.lod(0).surface_names.find("tree_canopy")) > 0,
			"open tree canopy surface has vertices"
		)
		_check_tree_instances(case, table, tree, 3.0, 32)
		case.measurements["tree_stations"] = tree.station_count
		case.measurements["tree_instances"] = tree.instance_count
		case.measurements["tree_medium_vertices"] = element.lod(0).vertex_count
		case.measurements["tree_medium_triangles"] = element.lod(0).triangle_count
		case.measurements["tree_low_vertices"] = element.lod(1).vertex_count
		case.measurements["tree_low_triangles"] = element.lod(1).triangle_count

	var jittered: Dictionary = CourseTreeGenerator.generate(table, {
		"tree_spacing_m": 8.0,
		"tree_lateral_offset_m": 3.0,
		"tree_lateral_jitter_m": 1.5,
		"tree_sides": "both",
	})
	var jittered_tree = _accepts(case, jittered, "tree", "open straight jittered trees")
	if jittered_tree != null:
		_check_tree_instances(case, table, jittered_tree, 3.0, 32)

	var left: Dictionary = CourseTreeGenerator.generate(table, {
		"tree_spacing_m": 8.0,
		"tree_sides": "left",
	})
	var left_tree = _accepts(case, left, "tree", "open straight left trees")
	if left_tree != null:
		case.equal(left_tree.side_counts, {"left": 6, "right": 0}, "open left tree side counts")
		_check_tree_instances(case, table, left_tree, 3.0, 16)

	# A clearing leaves out only the trees on its side whose station lies
	# inside it (inclusive); every other tree keeps its exact placement.
	var cleared: Dictionary = CourseTreeGenerator.generate(table, {
		"tree_spacing_m": 8.0,
		"tree_lateral_offset_m": 3.0,
		"tree_lateral_jitter_m": 1.5,
		"tree_sides": "both",
		"tree_clearings": [{"from_s": 8.0, "to_s": 24.0, "side": "left"}],
	})
	var cleared_tree = _accepts(case, cleared, "tree", "open straight trees with a left clearing")
	if cleared_tree != null and jittered_tree != null:
		case.equal(cleared_tree.side_counts, {"left": 3, "right": 6}, "the clearing leaves out the left trees at 8, 16 and 24 m")
		case.equal(cleared_tree.cleared_count, 3, "the clearing reports three trees left out")
		var kept: Array = []
		for index in range(jittered_tree.element.instance_count):
			# Instances run station by station, left before right.
			var station_index: int = index / 2
			if index % 2 == 0 and station_index >= 1 and station_index <= 3:
				continue
			kept.append(jittered_tree.element.instance(index))
		var same: bool = cleared_tree.element.instance_count == kept.size()
		for index in range(mini(kept.size(), cleared_tree.element.instance_count)):
			var instance: Dictionary = cleared_tree.element.instance(index)
			same = same and instance["transform"] == kept[index]["transform"] \
				and int(instance["variation"]) == int(kept[index]["variation"])
		case.check(same, "the trees outside the clearing keep their exact placement")
	return case.result()


# --- Case 3: open cliff face --------------------------------------------------


func _case_open_cliff_face() -> Dictionary:
	var case := Case.new()
	case.name = "open_cliff_face"
	var table := _load_table(OPEN_CLIFF_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "open cliff builds a frame table")
	if table == null:
		return case.result()

	var result: Dictionary = CourseCliffGenerator.generate(table, {"cliff_sides": "both"})
	var cliff = _accepts(case, result, "cliff", "open cliff")
	if cliff != null and cliff.element != null:
		case.equal(cliff.span_count, 1, "open cliff span count")
		if cliff.spans.size() == 1:
			var span: CourseCliffGenerator.CliffSpan = cliff.spans[0]
			case.equal(span.frame_count, 45, "open cliff span frame count")
			case.equal(span.start_frame_index, 20, "open cliff span start index")
			case.equal(span.end_frame_index, table.frame_count - 1, "open cliff span end index")
			case.close(span.start_s, 40.0, 0.05, "open cliff span start station")
			case.equal(span.face_count, 2, "open cliff span face count")
		var medium: CourseGeneratorMesh = cliff.element.lod(0)
		var low: CourseGeneratorMesh = cliff.element.lod(1)
		case.equal(medium.vertex_count, 270, "open cliff medium vertex count")
		case.equal(medium.triangle_count, 352, "open cliff medium triangle count")
		case.equal(low.vertex_count, 72, "open cliff low vertex count")
		case.equal(low.triangle_count, 88, "open cliff low triangle count")
		case.check(low.vertex_count < medium.vertex_count, "open cliff low is a reduction")
		for surface_name in ["cliff_face", "cliff_crest"]:
			case.check(
				medium.surface_names.has(surface_name),
				"open cliff mesh has surface %s" % surface_name
			)
			case.check(
				medium.surface_vertex_count(medium.surface_names.find(surface_name)) > 0,
				"open cliff surface %s has vertices" % surface_name
			)
		_check_cliff_normals(case, table, medium, 64)
		case.measurements["cliff_span_count"] = cliff.span_count
		case.measurements["cliff_medium_vertices"] = medium.vertex_count
		case.measurements["cliff_medium_triangles"] = medium.triangle_count
		case.measurements["cliff_low_vertices"] = low.vertex_count
		case.measurements["cliff_low_triangles"] = low.triangle_count

	var left: Dictionary = CourseCliffGenerator.generate(table, {"cliff_sides": "left"})
	var left_cliff = _accepts(case, left, "cliff", "open left cliff")
	if left_cliff != null and left_cliff.element != null:
		case.equal(left_cliff.span_count, 1, "open left cliff span count")
		if left_cliff.spans.size() == 1:
			case.equal(left_cliff.spans[0].face_count, 1, "open left cliff face count")
		case.equal(left_cliff.element.lod(0).vertex_count, 135, "open left cliff medium vertex count")

	var tagged: Dictionary = CourseCliffGenerator.generate(table, {
		"cliff_section_ids": ["lab.generators.open_cliff_climb", "lab.generators.open_cliff_crest"],
	})
	var tagged_cliff = _accepts(case, tagged, "cliff", "open tagged cliff")
	if tagged_cliff != null:
		case.equal(tagged_cliff.span_count, 1, "open tagged cliff span count")
		if tagged_cliff.spans.size() == 1:
			case.equal(tagged_cliff.spans[0].frame_count, 45, "open tagged cliff frame count")

	return case.result()


# --- Case 4: open sign line ---------------------------------------------------


func _case_open_sign_line() -> Dictionary:
	var case := Case.new()
	case.name = "open_sign_line"
	var table := _load_table(OPEN_STRAIGHT_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "open straight builds a frame table for the sign case")
	if table == null:
		return case.result()

	var result: Dictionary = CourseSignGenerator.generate(table, {
		"sign_stations": [10.0, 22.0, 34.0],
		"sign_side": "right",
		"sign_lateral_offset_m": 2.0,
	})
	var sign = _accepts(case, result, "sign", "open sign line")
	if sign != null and sign.element != null:
		var element = sign.element
		case.equal(element.lod_count, 1, "open sign element has one LOD level")
		case.equal(element.lod_names, ["medium"], "open sign LOD name")
		case.equal(sign.station_count, 3, "open sign station count")
		case.equal(sign.instance_count, 3, "open sign instance count")
		case.equal(sign.side_counts, {"left": 0, "right": 3}, "open sign side counts")
		var mesh: CourseGeneratorMesh = element.lod(0)
		case.equal(mesh.vertex_count, 32, "open sign mesh vertex count")
		case.equal(mesh.triangle_count, 24, "open sign mesh triangle count")
		for surface_name in [
			"sign_post",
			"sign_panel_text",
			"sign_panel_blank",
			"sign_panel_edge",
		]:
			case.check(
				mesh.surface_names.has(surface_name),
				"open sign mesh has surface %s" % surface_name
			)
			case.check(
				mesh.surface_vertex_count(mesh.surface_names.find(surface_name)) > 0,
				"open sign surface %s has vertices" % surface_name
			)
		case.check(
			mesh.surface_names.find("sign_panel_text") >= 0
				and mesh.surface_names.find("sign_panel_blank") >= 0,
			"open sign panel has distinct text and blank surfaces"
		)
		_check_sign_instances(case, table, sign, 0.05, true, 16)
		case.measurements["sign_stations"] = sign.station_count
		case.measurements["sign_instances"] = sign.instance_count
		case.measurements["sign_mesh_vertices"] = mesh.vertex_count
		case.measurements["sign_mesh_triangles"] = mesh.triangle_count

	var away: Dictionary = CourseSignGenerator.generate(table, {
		"sign_stations": [10.0, 22.0, 34.0],
		"sign_side": "right",
		"sign_face_toward_road": false,
	})
	var away_sign = _accepts(case, away, "sign", "open sign facing away")
	if away_sign != null and away_sign.element != null:
		_check_sign_instances(case, table, away_sign, 0.05, false, 16)

	var both: Dictionary = CourseSignGenerator.generate(table, {
		"sign_stations": [10.0, 22.0, 34.0],
		"sign_side": "both",
	})
	var both_sign = _accepts(case, both, "sign", "open both-side signs")
	if both_sign != null:
		case.equal(both_sign.instance_count, 6, "open both-side sign instance count")
		case.equal(both_sign.side_counts, {"left": 3, "right": 3}, "open both-side sign side counts")

	var empty: Dictionary = CourseSignGenerator.generate(table, {"sign_stations": []})
	var empty_sign = _accepts(case, empty, "sign", "open empty sign list")
	if empty_sign != null:
		case.equal(empty_sign.station_count, 0, "open empty sign station count")
		case.equal(empty_sign.instance_count, 0, "open empty sign instance count")
		case.check(empty_sign.element == null, "open empty sign element is null")

	var unsorted: Dictionary = CourseSignGenerator.generate(table, {
		"sign_stations": [34.0, 10.0, 10.0],
	})
	var unsorted_sign = _accepts(case, unsorted, "sign", "open unsorted sign list")
	if unsorted_sign != null:
		case.equal(unsorted_sign.station_count, 2, "open unsorted sign stations are sorted and deduplicated")
		case.equal(unsorted_sign.instance_count, 2, "open unsorted sign instance count")
	return case.result()


# --- Case 5: negative controls ------------------------------------------------


func _case_scenery_negative_controls() -> Dictionary:
	var case := Case.new()
	case.name = "scenery_negative_controls"
	var table := _load_table(OPEN_STRAIGHT_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "scenery negative controls have a valid open table")
	if table == null:
		return case.result()

	case.refuses(
		CourseBridgeGenerator.generate(null),
		CourseGeneratorContract.Refusal.BAD_TABLE,
		"null table refused by bridge"
	)
	case.refuses(
		CourseTreeGenerator.generate(null),
		CourseGeneratorContract.Refusal.BAD_TABLE,
		"null table refused by tree"
	)
	case.refuses(
		CourseCliffGenerator.generate(null),
		CourseGeneratorContract.Refusal.BAD_TABLE,
		"null table refused by cliff"
	)
	case.refuses(
		CourseSignGenerator.generate(null),
		CourseGeneratorContract.Refusal.BAD_TABLE,
		"null table refused by sign"
	)

	case.refuses(
		CourseBridgeGenerator.generate(table, {"bridge_min_clearance_m": -1.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"negative bridge clearance refused"
	)
	case.refuses(
		CourseBridgeGenerator.generate(table, {"terrain_reference_y_m": "high"}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"non-numeric bridge reference refused"
	)
	case.refuses(
		CourseBridgeGenerator.generate(table, {"pier_spacing_m": 0.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"zero pier spacing refused"
	)
	case.refuses(
		CourseBridgeGenerator.generate(table, {"low_frame_stride": 1}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"bridge stride 1 refused"
	)
	case.refuses(
		CourseBridgeGenerator.generate(table, {"unknown_option": 1}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"unknown bridge option refused"
	)
	case.refuses(
		CourseTreeGenerator.generate(table, {"tree_spacing_m": 0.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"zero tree spacing refused"
	)
	case.refuses(
		CourseTreeGenerator.generate(table, {"tree_sides": "middle"}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"invalid tree side refused"
	)
	case.refuses(
		CourseTreeGenerator.generate(table, {"tree_medium_trunk_segments": 2}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"too-coarse tree trunk refused"
	)
	case.refuses(
		CourseTreeGenerator.generate(table, {"tree_low_trunk_segments": 9}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"low tree segments above medium refused"
	)
	case.refuses(
		CourseTreeGenerator.generate(table, {"tree_height_scale_max": 0.5}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"tree scale max below min refused"
	)
	for clearing_case in [
		[{"from_s": 0.0, "to_s": 8.0, "side": "left"}, "tree clearings that are not an array refused"],
		[[{"from_s": 16.0, "to_s": 8.0, "side": "left"}], "backward tree clearing refused"],
		[[{"from_s": 0.0, "to_s": 8.0, "side": "middle"}], "tree clearing side refused"],
		[[{"from_s": 0.0, "to_s": 8.0}], "incomplete tree clearing refused"],
		[[{"from_s": 0.0, "to_s": 8.0, "side": "left", "extra": 1}], "tree clearing with an unknown key refused"],
		[[{"from_s": 0.0, "to_s": 1.0e6, "side": "left"}], "tree clearing past the table end refused"],
	]:
		case.refuses(
			CourseTreeGenerator.generate(table, {"tree_clearings": clearing_case[0]}),
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			str(clearing_case[1])
		)
	case.refuses(
		CourseCliffGenerator.generate(table, {"cliff_min_grade": -1.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"negative cliff grade refused"
	)
	case.refuses(
		CourseCliffGenerator.generate(table, {"cliff_sides": "middle"}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"invalid cliff side refused"
	)
	case.refuses(
		CourseCliffGenerator.generate(table, {"cliff_jitter_m": -1.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"negative cliff jitter refused"
	)
	case.refuses(
		CourseCliffGenerator.generate(table, {"low_frame_stride": 1}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"cliff stride 1 refused"
	)
	case.refuses(
		CourseSignGenerator.generate(table, {"sign_stations": "10"}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"non-array sign stations refused"
	)
	case.refuses(
		CourseSignGenerator.generate(table, {"sign_stations": [10.0, -1.0]}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"negative sign station refused"
	)
	case.refuses(
		CourseSignGenerator.generate(table, {"sign_stations": [10.0, "x"]}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"non-numeric sign station refused"
	)
	case.refuses(
		CourseSignGenerator.generate(table, {"sign_side": "middle"}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"invalid sign side refused"
	)
	case.refuses(
		CourseSignGenerator.generate(table, {"sign_face_toward_road": "yes"}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"non-boolean sign facing refused"
	)
	case.refuses(
		CourseSignGenerator.generate(table, {"sign_panel_height_m": 3.0}),
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"oversized sign panel refused"
	)

	# The open straight fixture has no cliff/rock tag and zero grade, so a
	# grade-only cliff request finds no span.
	var cliff_none: Dictionary = CourseCliffGenerator.generate(table, {"cliff_min_grade": 1.0})
	var cliff_none_result = _accepts(case, cliff_none, "cliff", "open straight steep cliff")
	if cliff_none_result != null:
		case.equal(cliff_none_result.span_count, 0, "untagged flat table has no cliff span")
		case.check(cliff_none_result.element == null, "untagged flat cliff element is null")

	# Malformed frame tables, built through the real FrameTable container.
	var frames: Array = table.frames

	var missing: Array = frames.duplicate(true)
	(missing[0] as Dictionary).erase("position")
	case.refuses(
		CourseBridgeGenerator.generate(_remake_table(table, missing)),
		CourseGeneratorContract.Refusal.BAD_FRAME,
		"missing frame key refused by bridge"
	)
	case.refuses(
		CourseTreeGenerator.generate(_remake_table(table, missing)),
		CourseGeneratorContract.Refusal.BAD_FRAME,
		"missing frame key refused by tree"
	)

	var nonfinite: Array = frames.duplicate(true)
	(nonfinite[0] as Dictionary)["position"] = Vector3(NAN, 0.0, 0.0)
	case.refuses(
		CourseCliffGenerator.generate(_remake_table(table, nonfinite)),
		CourseGeneratorContract.Refusal.BAD_FRAME,
		"nonfinite frame position refused by cliff"
	)

	var zero_width: Array = frames.duplicate(true)
	(zero_width[0] as Dictionary)["width_m"] = 0.0
	case.refuses(
		CourseSignGenerator.generate(_remake_table(table, zero_width)),
		CourseGeneratorContract.Refusal.BAD_WIDTH,
		"zero frame width refused by sign"
	)

	var nonmonotonic: Array = frames.duplicate(true)
	(nonmonotonic[1] as Dictionary)["s"] = 0.0
	case.refuses(
		CourseBridgeGenerator.generate(_remake_table(table, nonmonotonic)),
		CourseGeneratorContract.Refusal.NONMONOTONIC_STATIONS,
		"nonmonotonic frame stations refused by bridge"
	)

	var closed_table := _load_table(RIVIERA_PATH, RIVIERA_SPACING_M, true)
	case.check(closed_table != null, "riviera closed table for the scenery seam control")
	if closed_table != null:
		var closed_frames: Array = closed_table.frames.duplicate(true)
		(closed_frames[closed_frames.size() - 1] as Dictionary)["position"] = (
			(closed_frames[closed_frames.size() - 1] as Dictionary)["position"] as Vector3
		) + Vector3(10.0, 0.0, 0.0)
		case.refuses(
			CourseTreeGenerator.generate(_remake_table(closed_table, closed_frames)),
			CourseGeneratorContract.Refusal.CLOSED_SEAM_MISMATCH,
			"broken closed seam refused by tree"
		)
	return case.result()


# --- Case 6: determinism and copy safety --------------------------------------


func _case_scenery_determinism_and_copy_safety() -> Dictionary:
	var case := Case.new()
	case.name = "scenery_determinism_and_copy_safety"
	var table := _load_table(OPEN_STRAIGHT_PATH, OPEN_SPACING_M, false)
	case.check(table != null, "scenery determinism has a valid open table")
	if table == null:
		return case.result()

	var bridge_table := _load_table(OPEN_BRIDGE_PATH, OPEN_SPACING_M, false)
	case.check(bridge_table != null, "scenery determinism has a valid bridge table")

	var tree_first = _accepts(case, CourseTreeGenerator.generate(table), "tree", "first tree")
	var tree_second = _accepts(case, CourseTreeGenerator.generate(table), "tree", "second tree")
	if tree_first != null and tree_second != null \
			and tree_first.element != null and tree_second.element != null:
		case.equal(
			_element_checksum(tree_first.element),
			_element_checksum(tree_second.element),
			"open tree checksum is deterministic"
		)
		case.equal(
			JSON.stringify(tree_first.element.to_dictionary()),
			JSON.stringify(tree_second.element.to_dictionary()),
			"open tree serialization is deterministic"
		)
		var stolen = tree_first.element.instances
		stolen.append({"transform": Transform3D(), "variation": 99})
		case.equal(
			tree_first.element.instance_count,
			tree_second.element.instance_count,
			"mutating a returned tree instance copy cannot rewrite the element"
		)
		var stolen_vertices = tree_first.element.lod(0).vertices()
		stolen_vertices[0] = Vector3(12345.0, 67890.0, -1.0)
		case.vector_close(
			tree_first.element.lod(0).vertex(0),
			tree_second.element.lod(0).vertex(0),
			0.0,
			"mutating a returned tree vertex copy cannot rewrite the mesh"
		)

	var sign_first = _accepts(
		case, CourseSignGenerator.generate(table, {"sign_stations": [10.0, 22.0, 34.0]}),
		"sign", "first sign"
	)
	var sign_second = _accepts(
		case, CourseSignGenerator.generate(table, {"sign_stations": [10.0, 22.0, 34.0]}),
		"sign", "second sign"
	)
	if sign_first != null and sign_second != null \
			and sign_first.element != null and sign_second.element != null:
		case.equal(
			_element_checksum(sign_first.element),
			_element_checksum(sign_second.element),
			"open sign checksum is deterministic"
		)
		case.equal(
			JSON.stringify(sign_first.element.to_dictionary()),
			JSON.stringify(sign_second.element.to_dictionary()),
			"open sign serialization is deterministic"
		)

	if bridge_table != null:
		var bridge_first = _accepts(case, CourseBridgeGenerator.generate(bridge_table), "bridge", "first bridge")
		var bridge_second = _accepts(case, CourseBridgeGenerator.generate(bridge_table), "bridge", "second bridge")
		if bridge_first != null and bridge_second != null \
				and bridge_first.deck != null and bridge_second.deck != null:
			case.equal(
				_element_checksum(bridge_first.deck),
				_element_checksum(bridge_second.deck),
				"open bridge deck checksum is deterministic"
			)
			case.equal(
				_element_checksum(bridge_first.piers),
				_element_checksum(bridge_second.piers),
				"open bridge piers checksum is deterministic"
			)

	var cliff_table := _load_table(OPEN_CLIFF_PATH, OPEN_SPACING_M, false)
	case.check(cliff_table != null, "scenery determinism has a valid cliff table")
	if cliff_table != null:
		var cliff_first = _accepts(case, CourseCliffGenerator.generate(cliff_table), "cliff", "first cliff")
		var cliff_second = _accepts(case, CourseCliffGenerator.generate(cliff_table), "cliff", "second cliff")
		if cliff_first != null and cliff_second != null \
				and cliff_first.element != null and cliff_second.element != null:
			case.equal(
				_element_checksum(cliff_first.element),
				_element_checksum(cliff_second.element),
				"open cliff checksum is deterministic"
			)

	var frames: Array = table.frames
	frames[0]["position"] = Vector3(999.0, 999.0, 999.0)
	var after_mutation = _accepts(
		case, CourseTreeGenerator.generate(table), "tree", "tree after local frame copy mutation"
	)
	if after_mutation != null and after_mutation.element != null and tree_first != null \
			and tree_first.element != null:
		case.equal(
			_element_checksum(after_mutation.element),
			_element_checksum(tree_first.element),
			"mutating a local frame copy cannot change a later tree generation"
		)
	return case.result()


# --- Shared scenery check helpers ---------------------------------------------


## Accepts a generator result and returns its result object, or null after
## recording the refusal.
func _accepts(p_case: Case, p_result: Dictionary, p_key: String, p_message: String) -> Variant:
	p_case.checks += 1
	if not bool(p_result.get("ok", false)):
		p_case.failures.append(
			"%s: expected acceptance, got %s (%s)" % [
				p_message,
				str(p_result.get("code_name", "missing_code")),
				str(p_result.get("error", "missing error")),
			]
		)
		return null
	p_case.checks += 1
	if p_result.get(p_key, null) == null:
		p_case.failures.append(p_message + ": acceptance returned no result object")
		return null
	return p_result[p_key]


func _expected_bridge_runs(
	p_table: RoadTransportFrame.FrameTable,
	p_section_ids: Array[String],
	p_reference_y: float,
	p_min_clearance: float
) -> Array:
	var runs: Array = []
	var current: Array = []
	for frame in p_table.frames:
		var selected := false
		if not p_section_ids.is_empty():
			selected = p_section_ids.has(str(frame["section_id"]))
		else:
			var section := str(frame["section_id"]).to_lower()
			var surface := str(frame["surface_id"]).to_lower()
			for token in ["bridge", "viaduct", "flyover"]:
				if section.contains(token) or surface.contains(token):
					selected = true
					break
			if not selected:
				selected = float((frame["position"] as Vector3).y) - p_reference_y >= p_min_clearance
		if selected:
			current.append(frame)
		elif not current.is_empty():
			runs.append(current)
			current = []
	if not current.is_empty():
		runs.append(current)
	return runs


func _bounds_cover_xz(p_bounds: AABB, p_other: Dictionary, p_tolerance: float) -> bool:
	if not _aabb_finite(p_bounds):
		return false
	var other_min: Vector3 = p_other["min"]
	var other_max: Vector3 = p_other["max"]
	return (
		p_bounds.position.x <= other_min.x + p_tolerance
		and p_bounds.position.z <= other_min.z + p_tolerance
		and p_bounds.position.x + p_bounds.size.x >= other_max.x - p_tolerance
		and p_bounds.position.z + p_bounds.size.z >= other_max.z - p_tolerance
	)


func _frames_bounds_for_indices(
	p_table: RoadTransportFrame.FrameTable,
	p_frames: Array
) -> Dictionary:
	if p_frames.is_empty():
		return {"min": Vector3.ZERO, "max": Vector3.ZERO}
	var min_vector: Vector3 = p_frames[0]["position"]
	var max_vector: Vector3 = p_frames[0]["position"]
	for index in range(1, p_frames.size()):
		var position: Vector3 = (p_frames[index] as Dictionary)["position"]
		min_vector = min_vector.min(position)
		max_vector = max_vector.max(position)
	return {"min": min_vector, "max": max_vector}


func _check_bridge_piers(
	p_case: Case,
	p_table: RoadTransportFrame.FrameTable,
	p_bridge: CourseBridgeGenerator.BridgeResult,
	p_reference_y: float,
	p_samples: int
) -> void:
	if p_bridge == null or p_bridge.piers == null:
		p_case.check(false, "bridge pier check needs a piers element")
		return
	var instances: Array = p_bridge.piers.instances
	if instances.is_empty():
		p_case.check(false, "bridge pier check needs instances")
		return
	var step := maxi(1, instances.size() / maxi(1, p_samples))
	var checked := 0
	for index in range(0, instances.size(), step):
		var instance: Dictionary = instances[index]
		var origin: Vector3 = instance["transform"].origin
		var nearest := _nearest_frame(p_table, origin)
		if nearest.is_empty():
			p_case.check(false, "bridge pier sample found a nearest frame")
			return
		var up: Vector3 = nearest["up"]
		if up.length_squared() <= 0.0:
			continue
		# The pier base must lie on the terrain reference plane.
		p_case.close(
			origin.y,
			p_reference_y,
			0.01,
			"bridge pier base lies on the terrain reference plane"
		)
		var height := (instance["transform"].basis.y as Vector3).length()
		p_case.check(
			height >= 0.5 - 1.0e-6 and is_finite(height),
			"bridge pier height is at least the documented minimum"
		)
		checked += 1
	p_case.check(checked > 0, "bridge pier sample is non-empty")


func _check_tree_instances(
	p_case: Case,
	p_table: RoadTransportFrame.FrameTable,
	p_tree: CourseTreeGenerator.TreeResult,
	p_offset: float,
	p_samples: int
) -> void:
	if p_tree == null or p_tree.element == null:
		p_case.check(false, "tree instance check needs an element")
		return
	var instances: Array = p_tree.element.instances
	if instances.is_empty():
		p_case.check(false, "tree instance check needs instances")
		return
	var step := maxi(1, instances.size() / maxi(1, p_samples))
	var checked := 0
	for index in range(0, instances.size(), step):
		var instance: Dictionary = instances[index]
		var origin: Vector3 = instance["transform"].origin
		var nearest := _nearest_frame(p_table, origin)
		if nearest.is_empty():
			p_case.check(false, "tree instance sample found a nearest frame")
			return
		var lateral: float = (origin - (nearest["position"] as Vector3)).dot(nearest["right"] as Vector3)
		var half_width := float(nearest["width_m"]) * 0.5
		var minimum_lateral := half_width + p_offset
		p_case.check(
			absf(lateral) >= minimum_lateral - BOUNDS_TOLERANCE_M,
			"tree instance sits beyond the road edge"
		)
		p_case.close(
			(origin - (nearest["position"] as Vector3)).dot(nearest["up"] as Vector3),
			-0.1,
			BOUNDS_TOLERANCE_M,
			"tree instance base follows the frame elevation minus the sink"
		)
		var variation := int(instance["variation"])
		p_case.check(
			variation >= 0 and variation < p_tree.variation_count,
			"tree instance variation is in range"
		)
		checked += 1
	p_case.check(checked > 0, "tree instance sample is non-empty")


func _check_cliff_normals(
	p_case: Case,
	p_table: RoadTransportFrame.FrameTable,
	p_mesh: CourseGeneratorMesh,
	p_samples: int
) -> void:
	if p_mesh == null or p_mesh.vertex_count == 0:
		p_case.check(false, "cliff normal check needs vertices")
		return
	var step := maxi(1, p_mesh.vertex_count / maxi(1, p_samples))
	var checked := 0
	for index in range(0, p_mesh.vertex_count, step):
		var vertex := p_mesh.vertex(index)
		var nearest := _nearest_frame(p_table, vertex)
		if nearest.is_empty():
			continue
		var lateral := (vertex - (nearest["position"] as Vector3)).dot(nearest["right"] as Vector3)
		if absf(lateral) < float(nearest["width_m"]) * 0.5:
			continue
		var side := signf(lateral)
		p_case.check(
			p_mesh.normal(index).dot(side * (nearest["right"] as Vector3)) > 0.9,
			"cliff face normal points away from the road"
		)
		checked += 1
	p_case.check(checked > 0, "cliff normal sample is non-empty")


func _check_sign_instances(
	p_case: Case,
	p_table: RoadTransportFrame.FrameTable,
	p_sign: CourseSignGenerator.SignResult,
	p_sink: float,
	p_face_toward_road: bool,
	p_samples: int
) -> void:
	if p_sign == null or p_sign.element == null:
		p_case.check(false, "sign instance check needs an element")
		return
	var instances: Array = p_sign.element.instances
	if instances.is_empty():
		p_case.check(false, "sign instance check needs instances")
		return
	var step := maxi(1, instances.size() / maxi(1, p_samples))
	var checked := 0
	for index in range(0, instances.size(), step):
		var instance: Dictionary = instances[index]
		var transform: Transform3D = instance["transform"]
		var nearest := _nearest_frame(p_table, transform.origin)
		if nearest.is_empty():
			p_case.check(false, "sign instance sample found a nearest frame")
			return
		var lateral := (transform.origin - (nearest["position"] as Vector3)).dot(nearest["right"] as Vector3)
		p_case.close(
			absf(lateral),
			float(nearest["width_m"]) * 0.5 + 2.0,
			0.01,
			"sign instance base is beside the road"
		)
		p_case.close(
			(transform.origin - (nearest["position"] as Vector3)).dot(nearest["up"] as Vector3),
			-p_sink,
			0.01,
			"sign instance base follows the frame elevation minus the sink"
		)
		# The panel text normal is local -Z. Transform it and check it faces the
		# road (or away when the option is disabled).
		var world_normal := (transform.basis * Vector3.FORWARD).normalized()
		var road_direction := -signf(lateral) * (nearest["right"] as Vector3)
		var expected := road_direction if p_face_toward_road else -road_direction
		p_case.check(
			world_normal.dot(expected) > 0.9,
			"sign panel text normal faces the expected direction"
		)
		checked += 1
	p_case.check(checked > 0, "sign instance sample is non-empty")
