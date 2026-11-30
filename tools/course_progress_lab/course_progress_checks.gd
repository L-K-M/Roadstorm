class_name CourseProgressLabChecks
extends RefCounted
## Focused checks for the bounded M2.2 course-progress slice. The fixtures are
## original lab data. These checks exercise progress samples, checkpoint
## gates, sector partitions, reset anchors and the start-grid ordering only;
## they do not build meshes, run physics, time a race, or claim M2.2 acceptance.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")

const FIXTURE_DIR := "res://tools/course_progress_lab/fixtures"
const OPEN_STRAIGHT_PATH := FIXTURE_DIR + "/course_progress_open_straight.json"
const OPEN_BEND_PATH := FIXTURE_DIR + "/course_progress_open_bend.json"
const CLOSED_ROUNDED_PATH := FIXTURE_DIR + "/course_progress_closed_rounded.json"

const STATION_TOLERANCE := 1.0e-6
const PROGRESS_FRACTION_TOLERANCE := 1.0e-9
const SECTOR_SUM_TOLERANCE := 1.0e-6
const FRAME_UNIT_TOLERANCE := 0.0001
const SEAM_POSITION_TOLERANCE := RoadTransportFrame.CLOSURE_POSITION_TOLERANCE_M
const SEAM_TANGENT_TOLERANCE := RoadTransportFrame.CLOSURE_TANGENT_TOLERANCE_RAD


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

	func accepts_arc_table(result: Dictionary, message: String) -> RoadArcSampler.Table:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected arc-table acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing_code")),
					str(result.get("error", "missing error")),
				]
			)
			return null
		checks += 1
		if result.get("table", null) == null:
			failures.append(message + ": arc-table acceptance returned no table")
			return null
		return result["table"]

	func accepts_frame_table(result: Dictionary, message: String) -> RoadTransportFrame.FrameTable:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected frame-table acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing_code")),
					str(result.get("error", "missing error")),
				]
			)
			return null
		checks += 1
		if result.get("frame_table", null) == null:
			failures.append(message + ": frame-table acceptance returned no frame table")
			return null
		return result["frame_table"]

	func accepts_progress(result: Dictionary, message: String) -> CourseProgress.Progress:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected progress acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing_code")),
					str(result.get("error", "missing error")),
				]
			)
			return null
		checks += 1
		if result.get("progress", null) == null:
			failures.append(message + ": progress acceptance returned no progress result")
			return null
		return result["progress"]

	func refuses_progress(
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
		if result.get("progress", null) != null:
			failures.append(message + ": refusal returned a partial progress result")
		checks += 1
		if str(result.get("error", "")).strip_edges().is_empty():
			failures.append(message + ": refusal carried no readable diagnostic")
		checks += 1
		if typeof(result.get("diagnostic", null)) != TYPE_DICTIONARY:
			failures.append(message + ": refusal carried no structured diagnostic dictionary")
		checks += 1
		if int(result.get("code", -1)) != expected_code:
			failures.append(
				"%s: expected code %s, got %s (%s)" % [
					message,
					CourseProgress.refusal_name(expected_code),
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
		Callable(self, "_case_open_progress_gates_sectors_anchors_grid"),
		Callable(self, "_case_closed_wrap_once_and_seam"),
		Callable(self, "_case_authored_gate_order_and_duplicates"),
		Callable(self, "_case_sector_partition_and_anchor_placement"),
		Callable(self, "_case_gate_generation_spacing_and_endpoints"),
		Callable(self, "_case_malformed_input_refusals"),
		Callable(self, "_case_deterministic_repeat_and_copy_safety"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"COURSE_PROGRESS_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": "roadstorm.course_progress_lab.summary.v1",
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"fixtures": [
			OPEN_STRAIGHT_PATH,
			OPEN_BEND_PATH,
			CLOSED_ROUNDED_PATH,
		],
		"case_results": case_results.duplicate(),
	}


func _failed_case_count() -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


# --- Fixture and construction helpers -----------------------------------------


static func read_fixture_text(p_path: String) -> String:
	if not FileAccess.file_exists(p_path):
		return ""
	return FileAccess.get_file_as_string(p_path)


static func load_fixture(p_path: String) -> Dictionary:
	var text := read_fixture_text(p_path)
	if text.is_empty():
		return {"ok": false, "error": "fixture missing or empty: " + p_path, "doc": {}}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "fixture is not a JSON object: " + p_path, "doc": {}}
	return {"ok": true, "error": "", "doc": parsed}


static func parse_fixture_document(c: Case, p_path: String, label: String) -> RoadSourceDocument:
	var loaded := load_fixture(p_path)
	c.check(bool(loaded["ok"]), label + " fixture loads: " + str(loaded["error"]))
	if not bool(loaded["ok"]):
		return null
	return parse_control_source(c, loaded["doc"], label)


static func parse_control_source(c: Case, source: Dictionary, label: String) -> RoadSourceDocument:
	var parsed := RoadSourceDocument.parse_document(source)
	c.check(bool(parsed["ok"]), label + " source parses: " + str(parsed["error"]))
	if not bool(parsed["ok"]):
		return null
	return parsed["document"]


static func build_arc_table(
	c: Case,
	document: RoadSourceDocument,
	spacing: float,
	label: String
) -> RoadArcSampler.Table:
	return c.accepts_arc_table(
		RoadArcSampler.build_uniform_table(document, spacing),
		label
	)


static func build_open_frame_table(
	c: Case,
	arc_table: RoadArcSampler.Table,
	label: String
) -> RoadTransportFrame.FrameTable:
	return c.accepts_frame_table(
		RoadTransportFrame.build_open_frame_table(arc_table),
		label
	)


static func build_closed_frame_table(
	c: Case,
	arc_table: RoadArcSampler.Table,
	label: String
) -> RoadTransportFrame.FrameTable:
	return c.accepts_frame_table(
		RoadTransportFrame.build_closed_frame_table(arc_table),
		label
	)


static func build_open_progress(
	c: Case,
	path: String,
	spacing: float,
	options: Dictionary,
	label: String
) -> CourseProgress.Progress:
	var document := parse_fixture_document(c, path, label)
	if document == null:
		return null
	var arc_table := build_arc_table(c, document, spacing, label + " arc table builds")
	if arc_table == null:
		return null
	var frame_table := build_open_frame_table(c, arc_table, label + " frame table builds")
	if frame_table == null:
		return null
	return c.accepts_progress(
		CourseProgress.build_progress(frame_table, options),
		label + " progress builds"
	)


static func build_closed_progress(
	c: Case,
	path: String,
	spacing: float,
	options: Dictionary,
	label: String
) -> CourseProgress.Progress:
	var document := parse_fixture_document(c, path, label)
	if document == null:
		return null
	var arc_table := build_arc_table(c, document, spacing, label + " arc table builds")
	if arc_table == null:
		return null
	var frame_table := build_closed_frame_table(c, arc_table, label + " frame table builds")
	if frame_table == null:
		return null
	return c.accepts_progress(
		CourseProgress.build_progress(frame_table, options),
		label + " progress builds"
	)


static func fresh_open_frame_table(
	c: Case,
	path: String,
	spacing: float,
	label: String
) -> RoadTransportFrame.FrameTable:
	var document := parse_fixture_document(c, path, label)
	if document == null:
		return null
	var arc_table := build_arc_table(c, document, spacing, label + " arc table builds")
	if arc_table == null:
		return null
	return build_open_frame_table(c, arc_table, label + " frame table builds")


static func fresh_closed_frame_table(
	c: Case,
	path: String,
	spacing: float,
	label: String
) -> RoadTransportFrame.FrameTable:
	var document := parse_fixture_document(c, path, label)
	if document == null:
		return null
	var arc_table := build_arc_table(c, document, spacing, label + " arc table builds")
	if arc_table == null:
		return null
	return build_closed_frame_table(c, arc_table, label + " frame table builds")


static func replace_frames(
	table: RoadTransportFrame.FrameTable,
	frames: Array
) -> RoadTransportFrame.FrameTable:
	table.set("_frames", frames)
	return table


static func normalized_variant(value: Variant) -> Variant:
	match typeof(value):
		TYPE_VECTOR3:
			var vector: Vector3 = value
			return ["Vector3", vector.x, vector.y, vector.z]
		TYPE_DICTIONARY:
			var input: Dictionary = value
			var keys := input.keys()
			keys.sort()
			var out := {}
			for key in keys:
				out[str(key)] = normalized_variant(input[key])
			return out
		TYPE_ARRAY:
			var input_array: Array = value
			var out_array := []
			for item in input_array:
				out_array.append(normalized_variant(item))
			return out_array
	return value


static func canonical_progress_text(progress: CourseProgress.Progress) -> String:
	return JSON.stringify(normalized_variant(progress.to_dictionary()), "", false, true)


# --- Shared assertions ---------------------------------------------------------


static func check_progress_samples(
	c: Case,
	progress: CourseProgress.Progress,
	label: String
) -> void:
	var samples := progress.progress_samples
	c.equal(samples.size(), progress.progress_sample_count, label + " sample count accessor")
	c.check(samples.size() >= 2, label + " has at least two progress samples")
	var previous_station := -INF
	var previous_progress := -INF
	var previous_fraction := -INF
	for index in range(samples.size()):
		var sample: CourseProgress.ProgressSample = samples[index]
		c.equal(sample.index, index, label + " sample index at %d" % index)
		c.equal(sample.frame_index, index, label + " frame index at %d" % index)
		c.equal(sample.lap_offset_m, 0.0, label + " first-lap offset at %d" % index)
		c.check(is_finite(sample.station_s), label + " station finite at %d" % index)
		c.check(sample.station_s > previous_station, label + " stations strictly increase at %d" % index)
		c.check(sample.progress_m > previous_progress, label + " progress strictly increases at %d" % index)
		c.check(sample.progress_fraction > previous_fraction, label + " progress fraction strictly increases at %d" % index)
		c.close(sample.progress_m, sample.station_s, 0.0, label + " progress equals station at %d" % index)
		c.close(
			sample.progress_fraction,
			sample.station_s / progress.lap_length_m,
			PROGRESS_FRACTION_TOLERANCE,
			label + " progress fraction at %d" % index
		)
		c.vector_close(sample.forward, sample.forward.normalized(), FRAME_UNIT_TOLERANCE, label + " sample forward unit at %d" % index)
		c.vector_close(sample.right, sample.right.normalized(), FRAME_UNIT_TOLERANCE, label + " sample right unit at %d" % index)
		c.vector_close(sample.up, sample.up.normalized(), FRAME_UNIT_TOLERANCE, label + " sample up unit at %d" % index)
		previous_station = sample.station_s
		previous_progress = sample.progress_m
		previous_fraction = sample.progress_fraction
	c.close(float((samples[0] as CourseProgress.ProgressSample).station_s), 0.0, STATION_TOLERANCE, label + " first station is zero")
	c.close(
		float((samples[samples.size() - 1] as CourseProgress.ProgressSample).station_s),
		progress.lap_length_m,
		STATION_TOLERANCE,
		label + " last station is the course length"
	)
	c.close(
		float((samples[samples.size() - 1] as CourseProgress.ProgressSample).progress_m),
		progress.lap_length_m,
		STATION_TOLERANCE,
		label + " last progress is one lap"
	)


static func check_sample_frame_preservation(
	c: Case,
	progress: CourseProgress.Progress,
	frame_table: RoadTransportFrame.FrameTable,
	label: String
) -> void:
	var samples := progress.progress_samples
	var frames := frame_table.frames
	c.equal(samples.size(), frames.size(), label + " sample count matches frame count")
	var count: int = mini(samples.size(), frames.size())
	for index in range(count):
		var sample: CourseProgress.ProgressSample = samples[index]
		var frame: Dictionary = frames[index]
		c.close(sample.station_s, float(frame["s"]), 0.0, label + " station preserved at %d" % index)
		c.vector_close(sample.position, frame["position"], 0.0, label + " position preserved at %d" % index)
		c.vector_close(sample.forward, frame["forward"], 0.0, label + " forward preserved at %d" % index)
		c.vector_close(sample.right, frame["right"], 0.0, label + " right preserved at %d" % index)
		c.vector_close(sample.up, frame["up"], 0.0, label + " up preserved at %d" % index)
		c.close(sample.width_m, float(frame["width_m"]), 0.0, label + " width preserved at %d" % index)
		c.close(sample.bank_deg, float(frame["bank_deg"]), 0.0, label + " bank preserved at %d" % index)
		c.close(sample.grade_dy_ds, float(frame["grade_dy_ds"]), 0.0, label + " grade preserved at %d" % index)
		c.equal(sample.section_id, frame["section_id"], label + " section preserved at %d" % index)
		c.equal(sample.surface_id, frame["surface_id"], label + " surface preserved at %d" % index)
		c.equal(sample.sample_role, frame["sample_role"], label + " role preserved at %d" % index)


static func check_gates_ordered_unique(
	c: Case,
	progress: CourseProgress.Progress,
	label: String
) -> void:
	var gates := progress.gates
	c.check(gates.size() >= 2, label + " has at least start and finish gates")
	var previous := -INF
	var seen := {}
	for index in range(gates.size()):
		var gate: CourseProgress.Gate = gates[index]
		c.equal(gate.gate_index, index, label + " gate index at %d" % index)
		c.equal(gate.gate_id, "gate.%03d" % index, label + " gate id at %d" % index)
		c.check(gate.station_s > previous, label + " gate stations strictly increase at %d" % index)
		c.check(not seen.has(gate.station_s), label + " gate station unique at %d" % index)
		seen[gate.station_s] = true
		c.close(gate.progress_m, gate.station_s, 0.0, label + " gate progress equals station at %d" % index)
		c.close(
			gate.progress_fraction,
			gate.station_s / progress.lap_length_m,
			PROGRESS_FRACTION_TOLERANCE,
			label + " gate progress fraction at %d" % index
		)
		c.check(
			gate.frame_index >= 0 and gate.frame_index < progress.progress_sample_count,
			label + " gate frame index in range at %d" % index
		)
		if gate.frame_index >= 0 and gate.frame_index < progress.progress_sample_count:
			var sample: CourseProgress.ProgressSample = progress.progress_samples[gate.frame_index]
			c.vector_close(gate.position, sample.position, 0.0, label + " gate position matches frame at %d" % index)
			c.vector_close(gate.forward, sample.forward, 0.0, label + " gate forward matches frame at %d" % index)
		previous = gate.station_s
	c.close(float((gates[0] as CourseProgress.Gate).station_s), 0.0, STATION_TOLERANCE, label + " first gate is the start line")
	c.close(
		float((gates[gates.size() - 1] as CourseProgress.Gate).station_s),
		progress.lap_length_m,
		STATION_TOLERANCE,
		label + " last gate is the course end"
	)
	c.equal((gates[0] as CourseProgress.Gate).role, "start", label + " first gate role")
	c.equal((gates[gates.size() - 1] as CourseProgress.Gate).role, "finish", label + " last gate role")


static func check_sectors_partition(
	c: Case,
	progress: CourseProgress.Progress,
	label: String
) -> void:
	var sectors := progress.sectors
	var total := progress.lap_length_m
	c.equal(sectors.size(), int(progress.options["sector_count"]), label + " sector count matches option")
	c.check(sectors.size() >= 1, label + " has at least one sector")
	var previous_end := 0.0
	var length_sum := 0.0
	for index in range(sectors.size()):
		var sector: CourseProgress.Sector = sectors[index]
		c.equal(sector.sector_index, index, label + " sector index at %d" % index)
		c.close(sector.start_s, previous_end, STATION_TOLERANCE, label + " sector start is previous end at %d" % index)
		c.close(
			sector.start_s,
			total * float(index) / float(sectors.size()),
			STATION_TOLERANCE,
			label + " sector start is the equal partition boundary at %d" % index
		)
		c.close(
			sector.end_s,
			total * float(index + 1) / float(sectors.size()),
			STATION_TOLERANCE,
			label + " sector end is the equal partition boundary at %d" % index
		)
		c.check(sector.end_s > sector.start_s, label + " sector length positive at %d" % index)
		c.close(sector.length_m, sector.end_s - sector.start_s, STATION_TOLERANCE, label + " sector length at %d" % index)
		c.close(
			sector.progress_fraction_start,
			sector.start_s / total,
			PROGRESS_FRACTION_TOLERANCE,
			label + " sector fraction start at %d" % index
		)
		c.close(
			sector.progress_fraction_end,
			sector.end_s / total,
			PROGRESS_FRACTION_TOLERANCE,
			label + " sector fraction end at %d" % index
		)
		length_sum += sector.length_m
		previous_end = sector.end_s
	c.close(previous_end, total, STATION_TOLERANCE, label + " sectors end at the course length")
	c.close(length_sum, total, SECTOR_SUM_TOLERANCE, label + " sector lengths sum to the course length")

	var boundaries := progress.sector_boundaries
	c.equal(boundaries.size(), sectors.size() + 1, label + " boundary count is sector count plus one")
	var previous_boundary := -INF
	for index in range(boundaries.size()):
		var boundary: Dictionary = boundaries[index]
		c.equal(int(boundary["boundary_index"]), index, label + " boundary index at %d" % index)
		var expected_station := total * float(index) / float(sectors.size())
		c.close(
			float(boundary["station_s"]),
			expected_station,
			STATION_TOLERANCE,
			label + " boundary station at %d" % index
		)
		c.close(
			float(boundary["progress_fraction"]),
			expected_station / total,
			PROGRESS_FRACTION_TOLERANCE,
			label + " boundary fraction at %d" % index
		)
		c.check(float(boundary["station_s"]) > previous_boundary, label + " boundaries strictly increase at %d" % index)
		previous_boundary = float(boundary["station_s"])
	c.close(float((boundaries[0] as Dictionary)["station_s"]), 0.0, STATION_TOLERANCE, label + " first boundary is the start line")
	c.close(
		float((boundaries[boundaries.size() - 1] as Dictionary)["station_s"]),
		total,
		STATION_TOLERANCE,
		label + " last boundary is the course end"
	)


static func check_anchors_on_road(
	c: Case,
	progress: CourseProgress.Progress,
	label: String
) -> void:
	var anchors := progress.reset_anchors
	c.check(anchors.size() >= 1, label + " has at least one reset anchor")
	var previous_station := -INF
	var seen := {}
	for index in range(anchors.size()):
		var anchor: CourseProgress.ResetAnchor = anchors[index]
		c.equal(anchor.anchor_index, index, label + " anchor index at %d" % index)
		c.equal(anchor.anchor_id, "anchor.%03d" % index, label + " anchor id at %d" % index)
		c.check(anchor.station_s > previous_station, label + " anchor stations strictly increase at %d" % index)
		c.check(not seen.has(anchor.station_s), label + " anchor station unique at %d" % index)
		seen[anchor.station_s] = true
		c.check(
			anchor.station_s >= 0.0 and anchor.station_s <= progress.lap_length_m + STATION_TOLERANCE,
			label + " anchor station inside the course at %d" % index
		)
		c.close(anchor.lateral_m, 0.0, 0.0, label + " anchor is on the centreline at %d" % index)
		c.close(
			anchor.edge_clearance_m,
			anchor.width_m * 0.5 - absf(anchor.lateral_m),
			STATION_TOLERANCE,
			label + " anchor edge clearance at %d" % index
		)
		c.check(
			anchor.edge_clearance_m >= CourseProgress.MIN_ANCHOR_EDGE_CLEARANCE_M - STATION_TOLERANCE,
			label + " anchor edge clearance meets the floor at %d" % index
		)
		c.equal(anchor.recovery_direction, "backward", label + " anchor recovery direction at %d" % index)
		c.close(
			anchor.search_backward_m,
			float(progress.options["reset_anchor_spacing_m"]),
			0.0,
			label + " anchor search distance at %d" % index
		)
		c.check(
			anchor.frame_index >= 0 and anchor.frame_index < progress.progress_sample_count,
			label + " anchor frame index in range at %d" % index
		)
		if anchor.frame_index >= 0 and anchor.frame_index < progress.progress_sample_count:
			var sample: CourseProgress.ProgressSample = progress.progress_samples[anchor.frame_index]
			c.vector_close(anchor.position, sample.position, 0.0, label + " anchor position on the road at %d" % index)
			c.vector_close(anchor.forward, sample.forward, 0.0, label + " anchor forward at %d" % index)
			c.vector_close(anchor.right, sample.right, 0.0, label + " anchor right at %d" % index)
			c.vector_close(anchor.up, sample.up, 0.0, label + " anchor up at %d" % index)
			c.close(anchor.width_m, sample.width_m, 0.0, label + " anchor width at %d" % index)
		previous_station = anchor.station_s


static func check_start_grid(
	c: Case,
	progress: CourseProgress.Progress,
	label: String
) -> void:
	var grid: CourseProgress.StartGrid = progress.start_grid
	c.check(grid != null, label + " has a start grid")
	if grid == null:
		return
	c.equal(grid.slot_count, grid.slots.size(), label + " grid slot count accessor")
	c.equal(grid.columns, int(progress.options["grid_columns"]), label + " grid columns")
	c.equal(grid.rows, int(progress.options["grid_rows"]), label + " grid rows")
	c.equal(grid.participant_order.size(), grid.slot_count, label + " participant order covers every slot")
	var order_seen := {}
	for index in range(grid.slot_count):
		c.equal(grid.participant_order[index], index, label + " deterministic pole-first order at %d" % index)
		order_seen[index] = true
		var slot: CourseProgress.GridSlot = grid.slots[index]
		c.equal(slot.slot_index, index, label + " slot index at %d" % index)
		c.equal(slot.row, index / grid.columns, label + " slot row at %d" % index)
		c.equal(slot.column, index % grid.columns, label + " slot column at %d" % index)
		c.close(
			slot.lateral_m,
			(float(slot.column) - float(grid.columns - 1) * 0.5) * grid.column_spacing_m,
			STATION_TOLERANCE,
			label + " slot lateral offset at %d" % index
		)
		c.close(
			slot.edge_clearance_m,
			slot.width_m * 0.5 - absf(slot.lateral_m),
			STATION_TOLERANCE,
			label + " slot edge clearance at %d" % index
		)
		c.check(
			slot.edge_clearance_m >= CourseProgress.MIN_GRID_EDGE_CLEARANCE_M - STATION_TOLERANCE,
			label + " slot edge clearance meets the floor at %d" % index
		)
		c.check(
			slot.frame_index >= 0 and slot.frame_index < progress.progress_sample_count,
			label + " slot frame index in range at %d" % index
		)
		if slot.frame_index >= 0 and slot.frame_index < progress.progress_sample_count:
			var sample: CourseProgress.ProgressSample = progress.progress_samples[slot.frame_index]
			c.vector_close(slot.forward, sample.forward, 0.0, label + " slot forward at %d" % index)
			c.vector_close(slot.right, sample.right, 0.0, label + " slot right at %d" % index)
			c.vector_close(slot.up, sample.up, 0.0, label + " slot up at %d" % index)
			c.close(slot.width_m, sample.width_m, 0.0, label + " slot width at %d" % index)
	c.equal(grid.grid_rule_revision, "roadstorm.start_grid.v1", label + " grid rule revision")


# --- Positive cases -------------------------------------------------------------


func _case_open_progress_gates_sectors_anchors_grid() -> Dictionary:
	var c := Case.new()
	c.name = "open_progress_gates_sectors_anchors_grid"
	var progress := build_open_progress(c, OPEN_STRAIGHT_PATH, 5.0, {}, "open straight")
	if progress == null:
		return c.result()
	var frame_table := fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "open straight control")
	if frame_table == null:
		return c.result()

	c.equal(progress.schema, CourseProgress.RESULT_SCHEMA, "open straight progress schema")
	c.equal(progress.frame_table_schema, CourseProgress.FRAME_TABLE_SCHEMA, "open straight frame table schema")
	c.equal(progress.course_id, "lab.progress.open_straight", "open straight course id")
	c.equal(progress.closed, false, "open straight is not closed")
	c.equal(progress.wrap_count, 0, "open straight does not wrap")
	c.close(progress.lap_length_m, 40.0, STATION_TOLERANCE, "open straight lap length")
	c.check(progress.progress_policy.contains("strictly increasing"), "progress policy documents monotonic progress")
	c.check(progress.gate_policy.contains("unique"), "gate policy documents gate uniqueness")
	c.check(progress.sector_policy.contains("partition"), "sector policy documents the partition")
	c.check(progress.reset_anchor_policy.contains("never moves a car"), "reset anchor policy documents no teleportation")
	c.check(progress.start_grid_policy.contains("pole"), "start grid policy documents pole-first order")

	check_progress_samples(c, progress, "open straight")
	check_sample_frame_preservation(c, progress, frame_table, "open straight")
	check_gates_ordered_unique(c, progress, "open straight")
	check_sectors_partition(c, progress, "open straight")
	check_anchors_on_road(c, progress, "open straight")
	check_start_grid(c, progress, "open straight")

	var gates := progress.gates
	c.equal(gates.size(), 2, "open straight default gate spacing yields start and finish only")
	c.equal((gates[0] as CourseProgress.Gate).source, "generated", "open straight gate source")
	c.equal((gates[1] as CourseProgress.Gate).source, "generated", "open straight finish gate source")
	c.equal((gates[0] as CourseProgress.Gate).frame_index, 0, "open straight start gate uses frame 0")
	c.equal(
		(gates[gates.size() - 1] as CourseProgress.Gate).frame_index,
		progress.progress_sample_count - 1,
		"open straight finish gate uses the last frame"
	)

	var anchors := progress.reset_anchors
	c.equal(anchors.size(), 2, "open straight anchors at the start and finish")
	c.close(float((anchors[0] as CourseProgress.ResetAnchor).station_s), 0.0, 0.0, "open straight first anchor station")
	c.close(
		float((anchors[anchors.size() - 1] as CourseProgress.ResetAnchor).station_s),
		40.0,
		STATION_TOLERANCE,
		"open straight last anchor station"
	)

	var grid: CourseProgress.StartGrid = progress.start_grid
	c.equal(grid.slot_count, 8, "open straight grid slot count")
	c.equal(grid.columns, 2, "open straight grid columns")
	c.equal(grid.rows, 4, "open straight grid rows")
	c.close(grid.grid_line_station_s, 0.0, 0.0, "open straight grid line station")
	for index in range(grid.slot_count):
		var slot: CourseProgress.GridSlot = grid.slots[index]
		c.equal(slot.on_table, false, "open straight grid slot is behind the table at %d" % index)
		c.close(
			slot.station_s,
			-float(slot.row + 1) * grid.row_spacing_m,
			STATION_TOLERANCE,
			"open straight grid slot station at %d" % index
		)

	c.measurements["open_total_length_m"] = progress.lap_length_m
	c.measurements["open_sample_count"] = progress.progress_sample_count
	c.measurements["open_gate_count"] = progress.gate_count
	c.measurements["open_sector_count"] = progress.sector_count
	c.measurements["open_anchor_count"] = progress.reset_anchor_count
	return c.result()


func _case_closed_wrap_once_and_seam() -> Dictionary:
	var c := Case.new()
	c.name = "closed_wrap_once_and_seam"
	var progress := build_closed_progress(c, CLOSED_ROUNDED_PATH, 8.0, {}, "closed rounded")
	if progress == null:
		return c.result()
	var frame_table := fresh_closed_frame_table(c, CLOSED_ROUNDED_PATH, 8.0, "closed rounded control")
	if frame_table == null:
		return c.result()

	c.equal(progress.closed, true, "closed rounded progress is closed")
	c.equal(progress.wrap_count, 1, "closed rounded wraps exactly once")
	c.equal(progress.course_id, "lab.progress.closed_rounded", "closed rounded course id")
	c.check(progress.gate_policy.contains("exactly once") or progress.progress_policy.contains("wraps exactly once"), "closed wrap policy is documented")
	var seam: Dictionary = progress.seam
	c.equal(bool(seam.get("closed", false)), true, "closed seam record is closed")
	c.equal(int(seam.get("wrap_count", -1)), 1, "closed seam wrap count is one")
	c.close(float(seam.get("lap_length_m", -1.0)), progress.lap_length_m, 0.0, "closed seam lap length")
	c.close(float(seam.get("wrap_station_m", -1.0)), progress.lap_length_m, 0.0, "closed seam wrap station is the lap length")
	c.equal(int(seam.get("start_sample_index", -1)), 0, "closed seam start sample index")
	c.equal(
		int(seam.get("end_sample_index", -1)),
		progress.progress_sample_count - 1,
		"closed seam end sample index"
	)
	c.close(float(seam.get("start_s", -1.0)), 0.0, 0.0, "closed seam start station")
	c.close(float(seam.get("end_s", -1.0)), progress.lap_length_m, 0.0, "closed seam end station")
	c.close(
		float(seam.get("position_error_m", -1.0)),
		0.0,
		SEAM_POSITION_TOLERANCE,
		"closed seam position error within transport tolerance"
	)
	c.close(
		float(seam.get("tangent_error_rad", -1.0)),
		0.0,
		SEAM_TANGENT_TOLERANCE,
		"closed seam tangent error within transport tolerance"
	)

	check_progress_samples(c, progress, "closed rounded")
	check_sample_frame_preservation(c, progress, frame_table, "closed rounded")
	check_gates_ordered_unique(c, progress, "closed rounded")
	check_sectors_partition(c, progress, "closed rounded")
	check_anchors_on_road(c, progress, "closed rounded")
	check_start_grid(c, progress, "closed rounded")

	var frames := frame_table.frames
	var first: Dictionary = frames[0]
	var last: Dictionary = frames[frames.size() - 1]
	c.close(
		(first["position"] as Vector3).distance_to(last["position"] as Vector3),
		0.0,
		SEAM_POSITION_TOLERANCE,
		"closed seam frame positions coincide"
	)
	c.close(
		angle_between(first["forward"] as Vector3, last["forward"] as Vector3),
		0.0,
		SEAM_TANGENT_TOLERANCE,
		"closed seam frame tangents coincide"
	)

	var gates := progress.gates
	c.equal(gates.size(), 3, "closed rounded default gates are start, 100 m and finish")
	c.equal((gates[0] as CourseProgress.Gate).role, "start", "closed first gate role")
	c.equal((gates[1] as CourseProgress.Gate).role, "checkpoint", "closed middle gate role")
	c.equal((gates[2] as CourseProgress.Gate).role, "finish", "closed last gate role")
	c.equal((gates[0] as CourseProgress.Gate).seam, true, "closed start gate is on the seam")
	c.equal((gates[2] as CourseProgress.Gate).seam, true, "closed finish gate is on the seam")
	c.close(
		float((gates[2] as CourseProgress.Gate).station_s) - float((gates[0] as CourseProgress.Gate).station_s),
		progress.lap_length_m,
		STATION_TOLERANCE,
		"closed gates span exactly one lap"
	)
	c.close(
		float((gates[1] as CourseProgress.Gate).station_s),
		100.0,
		STATION_TOLERANCE,
		"closed generated middle gate station"
	)
	c.check(
		float((gates[2] as CourseProgress.Gate).station_s) - float((gates[1] as CourseProgress.Gate).station_s)
		<= float(progress.options["gate_spacing_m"]) + STATION_TOLERANCE,
		"closed last gate gap respects the gate spacing"
	)

	var grid: CourseProgress.StartGrid = progress.start_grid
	c.equal(grid.slot_count, 8, "closed grid slot count")
	c.close(grid.grid_line_station_s, progress.lap_length_m, 0.0, "closed grid line is the seam")
	for index in range(grid.slot_count):
		var slot: CourseProgress.GridSlot = grid.slots[index]
		c.equal(slot.on_table, true, "closed grid slot is on the table at %d" % index)
		c.close(
			slot.station_s,
			progress.lap_length_m - float(slot.row + 1) * grid.row_spacing_m,
			STATION_TOLERANCE,
			"closed grid slot station at %d" % index
		)

	c.measurements["closed_total_length_m"] = progress.lap_length_m
	c.measurements["closed_sample_count"] = progress.progress_sample_count
	c.measurements["closed_gate_count"] = progress.gate_count
	c.measurements["closed_sector_count"] = progress.sector_count
	c.measurements["closed_anchor_count"] = progress.reset_anchor_count
	return c.result()


func _case_authored_gate_order_and_duplicates() -> Dictionary:
	var c := Case.new()
	c.name = "authored_gate_order_and_duplicates"

	var valid := build_open_progress(
		c, OPEN_STRAIGHT_PATH, 5.0,
		{CourseProgress.OPTION_GATE_STATIONS_M: [0.0, 10.0, 20.0, 30.0, 40.0]},
		"authored valid"
	)
	if valid == null:
		return c.result()
	c.equal(valid.gate_count, 5, "authored valid gate count")
	c.equal((valid.gates[0] as CourseProgress.Gate).source, "authored", "authored valid gate source")
	for index in range(valid.gate_count):
		c.close(
			(valid.gates[index] as CourseProgress.Gate).station_s,
			float(index) * 10.0,
			STATION_TOLERANCE,
			"authored valid gate station at %d" % index
		)
	c.equal((valid.gates[0] as CourseProgress.Gate).role, "start", "authored valid start role")
	c.equal((valid.gates[4] as CourseProgress.Gate).role, "finish", "authored valid finish role")
	c.equal((valid.gates[1] as CourseProgress.Gate).role, "checkpoint", "authored valid checkpoint role")

	var reversed_result := CourseProgress.build_progress(
		fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "reversed control"),
		{CourseProgress.OPTION_GATE_STATIONS_M: [0.0, 30.0, 20.0, 40.0]}
	)
	c.refuses_progress(
		reversed_result,
		CourseProgress.Refusal.GATE_ORDER_INVALID,
		"reversed authored gate order is refused",
		"strictly increasing"
	)

	var duplicate_result := CourseProgress.build_progress(
		fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "duplicate control"),
		{CourseProgress.OPTION_GATE_STATIONS_M: [0.0, 20.0, 20.0, 40.0]}
	)
	c.refuses_progress(
		duplicate_result,
		CourseProgress.Refusal.DUPLICATE_GATE,
		"duplicate authored gate order is refused",
		"duplicate"
	)

	var duplicate_last_result := CourseProgress.build_progress(
		fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "duplicate last control"),
		{CourseProgress.OPTION_GATE_STATIONS_M: [0.0, 20.0, 40.0, 40.0]}
	)
	c.refuses_progress(
		duplicate_last_result,
		CourseProgress.Refusal.DUPLICATE_GATE,
		"duplicate finish gate is refused",
		"duplicate"
	)

	var out_of_range_result := CourseProgress.build_progress(
		fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "out of range control"),
		{CourseProgress.OPTION_GATE_STATIONS_M: [0.0, 41.0]}
	)
	c.refuses_progress(
		out_of_range_result,
		CourseProgress.Refusal.BAD_GATE,
		"out-of-range authored gate is refused",
		"outside the course"
	)

	var missing_finish_result := CourseProgress.build_progress(
		fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "missing finish control"),
		{CourseProgress.OPTION_GATE_STATIONS_M: [0.0, 20.0, 30.0]}
	)
	c.refuses_progress(
		missing_finish_result,
		CourseProgress.Refusal.BAD_GATE,
		"authored gates without the finish are refused",
		"course end"
	)

	var nonfinite_result := CourseProgress.build_progress(
		fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "nonfinite control"),
		{CourseProgress.OPTION_GATE_STATIONS_M: [0.0, NAN, 40.0]}
	)
	c.refuses_progress(
		nonfinite_result,
		CourseProgress.Refusal.BAD_GATE,
		"nonfinite authored gate is refused",
		"nonfinite"
	)

	var single_result := CourseProgress.build_progress(
		fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "single gate control"),
		{CourseProgress.OPTION_GATE_STATIONS_M: [0.0]}
	)
	c.refuses_progress(
		single_result,
		CourseProgress.Refusal.BAD_GATE,
		"single authored gate is refused",
		"at least"
	)

	var closed_control := fresh_closed_frame_table(c, CLOSED_ROUNDED_PATH, 8.0, "closed authored control")
	if closed_control == null:
		return c.result()
	var closed_valid := c.accepts_progress(
		CourseProgress.build_progress(
			closed_control,
			{
				CourseProgress.OPTION_GATE_STATIONS_M: [
					0.0,
					closed_control.total_length_m * 0.5,
					closed_control.total_length_m,
				]
			}
		),
		"closed authored valid"
	)
	if closed_valid == null:
		return c.result()
	c.equal(closed_valid.gate_count, 3, "closed authored valid gate count")
	c.equal((closed_valid.gates[0] as CourseProgress.Gate).seam, true, "closed authored start gate is on the seam")
	c.equal((closed_valid.gates[2] as CourseProgress.Gate).seam, true, "closed authored finish gate is on the seam")
	c.close(
		float((closed_valid.gates[2] as CourseProgress.Gate).station_s)
		- float((closed_valid.gates[0] as CourseProgress.Gate).station_s),
		closed_valid.lap_length_m,
		STATION_TOLERANCE,
		"closed authored gates span exactly one lap"
	)
	return c.result()


func _case_sector_partition_and_anchor_placement() -> Dictionary:
	var c := Case.new()
	c.name = "sector_partition_and_anchor_placement"
	var options := {
		CourseProgress.OPTION_SECTOR_COUNT: 3,
		CourseProgress.OPTION_GATE_SPACING_M: 10.0,
		CourseProgress.OPTION_RESET_ANCHOR_SPACING_M: 7.5,
		CourseProgress.OPTION_GRID_COLUMNS: 2,
		CourseProgress.OPTION_GRID_ROWS: 3,
		CourseProgress.OPTION_GRID_MAX_SLOTS: 6,
	}
	var progress := build_open_progress(c, OPEN_BEND_PATH, 2.5, options, "open bend")
	if progress == null:
		return c.result()

	check_progress_samples(c, progress, "open bend")
	check_gates_ordered_unique(c, progress, "open bend")
	check_sectors_partition(c, progress, "open bend")
	check_anchors_on_road(c, progress, "open bend")
	check_start_grid(c, progress, "open bend")

	c.equal(progress.sector_count, 3, "open bend sector count")
	c.equal(progress.gate_count, int(ceil(progress.lap_length_m / 10.0)) + 1, "open bend generated gate count")
	var gates := progress.gates
	for index in range(1, gates.size()):
		c.check(
			float((gates[index] as CourseProgress.Gate).station_s)
			- float((gates[index - 1] as CourseProgress.Gate).station_s)
			<= 10.0 + STATION_TOLERANCE,
			"open bend gate gap respects the spacing at %d" % index
		)
	c.equal(progress.reset_anchor_count, int(ceil(progress.lap_length_m / 7.5)) + 1, "open bend anchor count")
	c.equal(progress.start_grid.slot_count, 6, "open bend grid slot count")
	c.equal(progress.start_grid.rows, 3, "open bend grid rows")
	c.measurements["bend_total_length_m"] = progress.lap_length_m
	c.measurements["bend_gate_count"] = progress.gate_count
	c.measurements["bend_anchor_count"] = progress.reset_anchor_count
	return c.result()


func _case_gate_generation_spacing_and_endpoints() -> Dictionary:
	var c := Case.new()
	c.name = "gate_generation_spacing_and_endpoints"

	var fine := build_open_progress(
		c, OPEN_STRAIGHT_PATH, 5.0,
		{CourseProgress.OPTION_GATE_SPACING_M: 15.0},
		"fine gates"
	)
	if fine == null:
		return c.result()
	c.equal(fine.gate_count, 4, "fine gate count")
	var expected := [0.0, 15.0, 30.0, 40.0]
	for index in range(fine.gate_count):
		c.close(
			(fine.gates[index] as CourseProgress.Gate).station_s,
			float(expected[index]),
			STATION_TOLERANCE,
			"fine gate station at %d" % index
		)

	var coarse := build_open_progress(
		c, OPEN_STRAIGHT_PATH, 5.0,
		{CourseProgress.OPTION_GATE_SPACING_M: 1000.0},
		"coarse gates"
	)
	if coarse == null:
		return c.result()
	c.equal(coarse.gate_count, 2, "coarse gate count")
	c.close(float((coarse.gates[0] as CourseProgress.Gate).station_s), 0.0, 0.0, "coarse start gate")
	c.close(float((coarse.gates[1] as CourseProgress.Gate).station_s), 40.0, STATION_TOLERANCE, "coarse finish gate")

	var closed := build_closed_progress(
		c, CLOSED_ROUNDED_PATH, 8.0,
		{
			CourseProgress.OPTION_GATE_SPACING_M: 20.0,
			CourseProgress.OPTION_GRID_MAX_SLOTS: 1,
		},
		"closed fine gates"
	)
	if closed == null:
		return c.result()
	c.check(closed.gate_count >= 2, "closed fine gate count")
	var previous := -INF
	var seen := {}
	for index in range(closed.gate_count):
		var station := float((closed.gates[index] as CourseProgress.Gate).station_s)
		c.check(station > previous, "closed fine gate order at %d" % index)
		c.check(not seen.has(station), "closed fine gate uniqueness at %d" % index)
		seen[station] = true
		if index > 0:
			c.check(station - previous <= 20.0 + STATION_TOLERANCE, "closed fine gate gap at %d" % index)
		previous = station
	c.close(
		float((closed.gates[closed.gate_count - 1] as CourseProgress.Gate).station_s)
		- float((closed.gates[0] as CourseProgress.Gate).station_s),
		closed.lap_length_m,
		STATION_TOLERANCE,
		"closed fine gates span exactly one lap"
	)
	c.equal(
		(closed.gates[0] as CourseProgress.Gate).role,
		"start",
		"closed fine first gate role"
	)
	c.equal(
		(closed.gates[closed.gate_count - 1] as CourseProgress.Gate).role,
		"finish",
		"closed fine last gate role"
	)
	c.measurements["closed_fine_gate_count"] = closed.gate_count
	return c.result()


# --- Refusal and determinism cases ----------------------------------------------


func _case_malformed_input_refusals() -> Dictionary:
	var c := Case.new()
	c.name = "malformed_input_refusals"

	c.refuses_progress(
		CourseProgress.build_progress(null),
		CourseProgress.Refusal.BAD_TABLE,
		"null input"
	)
	c.refuses_progress(
		CourseProgress.build_progress(RefCounted.new()),
		CourseProgress.Refusal.BAD_TABLE,
		"wrong object input"
	)

	var straight := fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "refusal control")
	if straight == null:
		return c.result()

	c.refuses_progress(
		CourseProgress.build_progress(straight, {"unknown_option": 1.0}),
		CourseProgress.Refusal.BAD_OPTIONS,
		"unknown option"
	)
	c.refuses_progress(
		CourseProgress.build_progress(straight, {CourseProgress.OPTION_GATE_SPACING_M: 0.0}),
		CourseProgress.Refusal.BAD_OPTIONS,
		"zero gate spacing"
	)
	c.refuses_progress(
		CourseProgress.build_progress(straight, {CourseProgress.OPTION_RESET_ANCHOR_SPACING_M: -1.0}),
		CourseProgress.Refusal.BAD_OPTIONS,
		"negative anchor spacing"
	)
	c.refuses_progress(
		CourseProgress.build_progress(straight, {CourseProgress.OPTION_SECTOR_COUNT: 0}),
		CourseProgress.Refusal.BAD_SECTOR_COUNT,
		"zero sector count"
	)
	c.refuses_progress(
		CourseProgress.build_progress(straight, {CourseProgress.OPTION_SECTOR_COUNT: 65}),
		CourseProgress.Refusal.BAD_SECTOR_COUNT,
		"excessive sector count"
	)
	c.refuses_progress(
		CourseProgress.build_progress(straight, {CourseProgress.OPTION_GRID_COLUMNS: 0}),
		CourseProgress.Refusal.BAD_GRID,
		"zero grid columns"
	)
	c.refuses_progress(
		CourseProgress.build_progress(straight, {CourseProgress.OPTION_GRID_ROWS: 9}),
		CourseProgress.Refusal.BAD_GRID,
		"excessive grid rows"
	)
	c.refuses_progress(
		CourseProgress.build_progress(straight, {CourseProgress.OPTION_GRID_ROW_SPACING_M: 2.0}),
		CourseProgress.Refusal.GATE_IN_GRID,
		"start gate inside the grid car span"
	)

	var nonmonotonic_frames := straight.frames
	(nonmonotonic_frames[1] as Dictionary)["s"] = float((nonmonotonic_frames[0] as Dictionary)["s"])
	c.refuses_progress(
		CourseProgress.build_progress(replace_frames(straight, nonmonotonic_frames), {}),
		CourseProgress.Refusal.NONMONOTONIC_STATIONS,
		"nonmonotonic frame stations"
	)

	var single_frame_table := fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "single frame control")
	if single_frame_table != null:
		var single_frames := [single_frame_table.frames[0]]
		c.refuses_progress(
			CourseProgress.build_progress(replace_frames(single_frame_table, single_frames), {}),
			CourseProgress.Refusal.TOO_FEW_FRAMES,
			"single frame table"
		)

	var missing_key_frames := straight.frames
	(missing_key_frames[0] as Dictionary).erase("surface_id")
	c.refuses_progress(
		CourseProgress.build_progress(replace_frames(straight, missing_key_frames), {}),
		CourseProgress.Refusal.BAD_FRAME,
		"missing frame key"
	)

	var nonfinite_table := fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "nonfinite control")
	if nonfinite_table != null:
		var nonfinite_frames := nonfinite_table.frames
		(nonfinite_frames[0] as Dictionary)["position"] = Vector3(NAN, 0.0, 0.0)
		c.refuses_progress(
			CourseProgress.build_progress(replace_frames(nonfinite_table, nonfinite_frames), {}),
			CourseProgress.Refusal.NONFINITE_DERIVED_STATE,
			"nonfinite frame position"
		)

	var bad_axis_table := fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "bad axis control")
	if bad_axis_table != null:
		var bad_axis_frames := bad_axis_table.frames
		(bad_axis_frames[0] as Dictionary)["forward"] = Vector3.ZERO
		c.refuses_progress(
			CourseProgress.build_progress(replace_frames(bad_axis_table, bad_axis_frames), {}),
			CourseProgress.Refusal.BAD_FRAME,
			"non-unit frame forward"
		)

	var narrow_table := fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "narrow anchor control")
	if narrow_table != null:
		var narrow_frames := narrow_table.frames
		(narrow_frames[0] as Dictionary)["width_m"] = 0.9
		c.refuses_progress(
			CourseProgress.build_progress(replace_frames(narrow_table, narrow_frames), {}),
			CourseProgress.Refusal.RESET_ANCHOR_OFF_ROAD,
			"narrow road refuses an on-road anchor"
		)

	var narrow_grid_table := fresh_open_frame_table(c, OPEN_STRAIGHT_PATH, 5.0, "narrow grid control")
	if narrow_grid_table != null:
		var narrow_grid_frames := narrow_grid_table.frames
		(narrow_grid_frames[0] as Dictionary)["width_m"] = 1.0
		c.refuses_progress(
			CourseProgress.build_progress(replace_frames(narrow_grid_table, narrow_grid_frames), {}),
			CourseProgress.Refusal.BAD_GRID,
		"narrow road refuses the grid edge clearance"
		)

	var closed := fresh_closed_frame_table(c, CLOSED_ROUNDED_PATH, 8.0, "closed refusal control")
	if closed == null:
		return c.result()
	var broken_seam_frames := closed.frames
	(broken_seam_frames[broken_seam_frames.size() - 1] as Dictionary)["position"] = Vector3(1000.0, 0.0, 0.0)
	c.refuses_progress(
		CourseProgress.build_progress(replace_frames(closed, broken_seam_frames), {}),
		CourseProgress.Refusal.CLOSED_SEAM_MISMATCH,
		"broken closed seam"
	)
	return c.result()


func _case_deterministic_repeat_and_copy_safety() -> Dictionary:
	var c := Case.new()
	c.name = "deterministic_repeat_and_copy_safety"
	var options := {
		CourseProgress.OPTION_SECTOR_COUNT: 3,
		CourseProgress.OPTION_GATE_SPACING_M: 12.5,
		CourseProgress.OPTION_RESET_ANCHOR_SPACING_M: 9.0,
	}
	var first := build_open_progress(c, OPEN_BEND_PATH, 2.5, options, "determinism first")
	var second := build_open_progress(c, OPEN_BEND_PATH, 2.5, options, "determinism second")
	if first == null or second == null:
		return c.result()
	c.equal(
		canonical_progress_text(first) == canonical_progress_text(second),
		true,
		"repeated progress builds serialize identically"
	)
	c.equal(first.gate_count, second.gate_count, "repeat gate count identical")
	c.close(first.lap_length_m, second.lap_length_m, 0.0, "repeat lap length exactly identical")

	var gates := first.gates
	c.check(not gates.is_empty(), "gate copy is available")
	gates.append({"mutated": true})
	c.equal(first.gate_count, second.gate_count, "mutating a copied gate array cannot rewrite the stored result")

	var gate_dicts: Variant = first.to_dictionary()["gates"]
	c.check(gate_dicts is Array and not gate_dicts.is_empty(), "gate dictionary copy is available")
	if gate_dicts is Array and not gate_dicts.is_empty():
		var stored_station := (first.gates[0] as CourseProgress.Gate).station_s
		(gate_dicts[0] as Dictionary)["station_s"] = -999.0
		c.close(
			(first.gates[0] as CourseProgress.Gate).station_s,
			stored_station,
			0.0,
			"mutating a copied gate dictionary cannot rewrite the stored result"
		)

	var samples := first.progress_samples
	samples.append({"mutated": true})
	c.equal(first.progress_sample_count, second.progress_sample_count, "mutating a copied sample array cannot rewrite the stored result")

	var grid_slots := first.start_grid.slots
	grid_slots.append({"mutated": true})
	c.equal(first.start_grid.slot_count, second.start_grid.slot_count, "mutating a copied grid slot array cannot rewrite the stored result")

	var frame_table := fresh_open_frame_table(c, OPEN_BEND_PATH, 2.5, "determinism input control")
	if frame_table == null:
		return c.result()
	var built := c.accepts_progress(
		CourseProgress.build_progress(frame_table, options),
		"determinism input progress builds"
	)
	if built == null:
		return c.result()
	var stored_width := (built.progress_samples[0] as CourseProgress.ProgressSample).width_m
	var mutated_frames := frame_table.frames
	(mutated_frames[0] as Dictionary)["width_m"] = 0.9
	replace_frames(frame_table, mutated_frames)
	c.close(
		(built.progress_samples[0] as CourseProgress.ProgressSample).width_m,
		stored_width,
		0.0,
		"later input frame mutation cannot rewrite the completed progress result"
	)
	c.measurements["canonical_progress_byte_count"] = canonical_progress_text(first).length()
	c.measurements["canonical_progress_text_hash"] = hash(canonical_progress_text(first))
	return c.result()


static func angle_between(p_first: Vector3, p_second: Vector3) -> float:
	var dot := clampf(p_first.dot(p_second), -1.0, 1.0)
	return atan2(p_first.cross(p_second).length(), dot)
