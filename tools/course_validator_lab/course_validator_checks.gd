class_name CourseValidatorLabChecks
extends RefCounted
## Focused checks for the bounded M2.3 pure course-validation slice. The
## fixtures are original lab data. These checks exercise station monotonicity,
## closed seam closure, bake/table agreement, gate and runoff legality, road
## and overhead clearance, and reset-anchor placement only; they build no
## scene, run no physics, time no race, and claim neither M2.3 nor milestone
## acceptance.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const RoadStripBaker := preload("res://src/course/road_strip_baker.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const CourseValidator := preload("res://src/course/course_validator.gd")

const FIXTURE_DIR := "res://tools/course_validator_lab/fixtures"
const OPEN_STRAIGHT_PATH := FIXTURE_DIR + "/course_validator_open_straight.json"
const OPEN_BEND_PATH := FIXTURE_DIR + "/course_validator_open_bend.json"
const CLOSED_LOOP_PATH := FIXTURE_DIR + "/course_validator_closed_loop.json"

const STATION_TOLERANCE := 1.0e-6
const SEAM_POSITION_TOLERANCE := RoadTransportFrame.CLOSURE_POSITION_TOLERANCE_M
const SEAM_TANGENT_TOLERANCE := RoadTransportFrame.CLOSURE_TANGENT_TOLERANCE_RAD
const FRAME_AXIS_TOLERANCE := RoadTransportFrame.FRAME_COHERENCE_TOLERANCE

const DEFAULT_ENVELOPE := {"length": 4.8, "width": 2.2, "height": 1.8}
const DEFAULT_MARGIN := 1.0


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

	func accepts_validation(result: Dictionary, message: String) -> CourseValidator.Validation:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected validation acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing_code")),
					str(result.get("error", "missing error")),
				]
			)
			return null
		checks += 1
		if result.get("validation", null) == null:
			failures.append(message + ": validation acceptance returned no Validation")
			return null
		return result["validation"]

	func refuses_validation(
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
		if result.get("validation", null) != null:
			failures.append(message + ": refusal returned a partial Validation")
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
					CourseValidator.refusal_name(expected_code),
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
		Callable(self, "_case_open_straight_positive"),
		Callable(self, "_case_closed_loop_positive"),
		Callable(self, "_case_authored_gates_and_grid"),
		Callable(self, "_case_negative_controls"),
		Callable(self, "_case_determinism_and_copy_safety"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"COURSE_VALIDATOR_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": "roadstorm.course_validator_lab.summary.v1",
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"fixtures": [
			OPEN_STRAIGHT_PATH,
			OPEN_BEND_PATH,
			CLOSED_LOOP_PATH,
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


static func load_fixture(p_path: String) -> Dictionary:
	if not FileAccess.file_exists(p_path):
		return {"ok": false, "error": "fixture missing: " + p_path, "doc": {}}
	var text := FileAccess.get_file_as_string(p_path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "fixture is not a JSON object: " + p_path, "doc": {}}
	return {"ok": true, "error": "", "doc": parsed}


static func parse_control_source(c: Case, source: Dictionary, label: String) -> RoadSourceDocument:
	var parsed := RoadSourceDocument.parse_document(source)
	c.check(bool(parsed["ok"]), label + " source parses: " + str(parsed["error"]))
	if not bool(parsed["ok"]):
		return null
	return parsed["document"]


static func fixture_document(c: Case, path: String, label: String) -> Dictionary:
	var loaded := load_fixture(path)
	c.check(bool(loaded["ok"]), label + " fixture loads: " + str(loaded["error"]))
	if not bool(loaded["ok"]):
		return {}
	return loaded["doc"]


static func build_arc_table(
	c: Case,
	document: RoadSourceDocument,
	spacing: float,
	label: String
) -> RoadArcSampler.Table:
	var result := RoadArcSampler.build_uniform_table(document, spacing)
	c.check(bool(result.get("ok", false)), label + " arc table builds: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["table"]


static func build_open_frame_table(
	c: Case,
	arc_table: RoadArcSampler.Table,
	label: String
) -> RoadTransportFrame.FrameTable:
	var result := RoadTransportFrame.build_open_frame_table(arc_table)
	c.check(bool(result.get("ok", false)), label + " frame table builds: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["frame_table"]


static func build_closed_frame_table(
	c: Case,
	arc_table: RoadArcSampler.Table,
	label: String
) -> RoadTransportFrame.FrameTable:
	var result := RoadTransportFrame.build_closed_frame_table(arc_table)
	c.check(bool(result.get("ok", false)), label + " closed frame table builds: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["frame_table"]


static func build_open_bake(
	c: Case,
	table: RoadTransportFrame.FrameTable,
	max_segments: int,
	label: String
) -> RoadStripBaker.Bake:
	var result := RoadStripBaker.bake_open_strip(
		table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: max_segments}
	)
	c.check(bool(result.get("ok", false)), label + " open bake builds: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["bake"]


static func build_closed_bake(
	c: Case,
	table: RoadTransportFrame.FrameTable,
	max_segments: int,
	label: String
) -> RoadStripBaker.Bake:
	var result := RoadStripBaker.bake_closed_strip(
		table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: max_segments}
	)
	c.check(bool(result.get("ok", false)), label + " closed bake builds: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["bake"]


static func build_open_pair(
	c: Case,
	path: String,
	spacing: float,
	max_segments: int,
	label: String
) -> Array:
	var document := parse_control_source(c, fixture_document(c, path, label), label)
	if document == null:
		return []
	var arc_table := build_arc_table(c, document, spacing, label)
	if arc_table == null:
		return []
	var table := build_open_frame_table(c, arc_table, label)
	if table == null:
		return []
	var bake := build_open_bake(c, table, max_segments, label)
	if bake == null:
		return []
	return [table, bake]


static func build_closed_pair(
	c: Case,
	path: String,
	spacing: float,
	max_segments: int,
	label: String
) -> Array:
	var document := parse_control_source(c, fixture_document(c, path, label), label)
	if document == null:
		return []
	var arc_table := build_arc_table(c, document, spacing, label)
	if arc_table == null:
		return []
	var table := build_closed_frame_table(c, arc_table, label)
	if table == null:
		return []
	var bake := build_closed_bake(c, table, max_segments, label)
	if bake == null:
		return []
	return [table, bake]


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


static func canonical_validation_text(validation: CourseValidator.Validation) -> String:
	return JSON.stringify(normalized_variant(validation.to_dictionary()), "", false, true)


# --- Shared assertions ---------------------------------------------------------


static func check_common_result(
	c: Case,
	validation: CourseValidator.Validation,
	table: RoadTransportFrame.FrameTable,
	bake: RoadStripBaker.Bake,
	label: String
) -> void:
	c.equal(validation.schema, CourseValidator.RESULT_SCHEMA, label + " schema")
	c.equal(validation.frame_table_schema, CourseValidator.FRAME_TABLE_SCHEMA, label + " frame table schema")
	c.equal(validation.bake_schema, CourseValidator.BAKE_SCHEMA, label + " bake schema")
	c.equal(validation.course_id, table.course_id, label + " course id")
	c.equal(validation.revision, table.revision, label + " revision")
	c.equal(validation.closed, table.closed, label + " closed flag")
	c.equal(validation.table_frame_count, table.frame_count, label + " table frame count")
	c.equal(validation.bake_chunk_count, bake.chunk_count, label + " bake chunk count")
	c.equal(validation.bake_segment_count, bake.segment_count, label + " bake segment count")
	c.equal(validation.contract_ids.size(), CourseValidator.CONTRACT_IDS.size(), label + " contract id count")
	c.equal(validation.findings.size(), 0, label + " has no aggregated findings")
	c.check(validation.unchecked.size() >= 5, label + " reports what cannot be checked")
	c.equal(
		int(validation.options[CourseValidator.OPTION_CAR_ENVELOPE_M]["width"]),
		2,
		label + " default envelope width key present"
	)
	for contract_id in CourseValidator.CONTRACT_IDS:
		var contract: CourseValidator.ContractResult = validation.contract(contract_id)
		c.check(contract != null, label + " exposes contract " + contract_id)
		if contract == null:
			continue
		c.equal(contract.contract_id, contract_id, label + " contract id " + contract_id)
		c.equal(contract.passed, true, label + " contract passes: " + contract_id)
		c.check(not contract.policy.is_empty(), label + " contract policy present: " + contract_id)
		c.check(not contract.measurements.is_empty(), label + " contract measurements present: " + contract_id)
		# The clone accessor must not expose the stored object.
		contract.add_finding("mutated", "accessor mutation probe")
		var stored: CourseValidator.ContractResult = validation.contract(contract_id)
		c.equal(stored.findings.size(), 0, label + " contract accessor returns a copy: " + contract_id)


static func check_gate_contract(
	c: Case,
	validation: CourseValidator.Validation,
	expected_count: int,
	label: String
) -> void:
	var contract: CourseValidator.ContractResult = validation.contract(CourseValidator.CONTRACT_GATES)
	c.equal(int(contract.measurements["gate_count"]), expected_count, label + " gate count")
	c.check(
		float(contract.measurements["maximum_gate_gap_m"]) > 0.0,
		label + " measures a positive maximum gate gap"
	)


# --- Positive cases -------------------------------------------------------------


func _case_open_straight_positive() -> Dictionary:
	var c := Case.new()
	c.name = "open_straight_positive"
	var pair := build_open_pair(c, OPEN_STRAIGHT_PATH, 5.0, 3, "open straight")
	if pair.is_empty():
		return c.result()
	var table: RoadTransportFrame.FrameTable = pair[0]
	var bake: RoadStripBaker.Bake = pair[1]

	var validation := c.accepts_validation(
		CourseValidator.validate(table, bake), "open straight validates"
	)
	if validation == null:
		return c.result()

	check_common_result(c, validation, table, bake, "open straight")
	c.equal(validation.table_frame_count, 9, "open straight frame count")
	c.equal(validation.bake_chunk_count, 3, "open straight chunk count at k=3")
	c.equal(validation.bake_segment_count, 8, "open straight segment count")
	c.equal(validation.gate_count, 2, "open straight default gates are start and finish")
	c.equal(validation.sector_count, 4, "open straight sector count")
	c.equal(validation.anchor_count, 2, "open straight anchor count")
	c.equal(validation.progress.wrap_count, 0, "open straight wrap count")

	var stations: CourseValidator.ContractResult = validation.contract(CourseValidator.CONTRACT_STATIONS)
	c.close(float(stations.measurements["first_s"]), 0.0, STATION_TOLERANCE, "open straight first station")
	c.close(float(stations.measurements["last_s"]), 40.0, STATION_TOLERANCE, "open straight last station")

	var seam: CourseValidator.ContractResult = validation.contract(CourseValidator.CONTRACT_SEAM_CLOSURE)
	c.equal(bool(seam.measurements["closed"]), false, "open straight seam contract reports an open table")

	var clearance: CourseValidator.ContractResult = validation.contract(
		CourseValidator.CONTRACT_ROAD_CLEARANCE
	)
	c.close(
		float(clearance.measurements["minimum_edge_clearance_m"]),
		12.0 * 0.5 - 2.2 * 0.5,
		STATION_TOLERANCE,
		"open straight minimum edge clearance"
	)
	c.close(
		float(clearance.measurements["required_half_width_m"]),
		2.2 * 0.5 + 1.0,
		STATION_TOLERANCE,
		"open straight required half width"
	)

	var overhead: CourseValidator.ContractResult = validation.contract(
		CourseValidator.CONTRACT_OVERHEAD_CLEARANCE
	)
	c.close(
		float(overhead.measurements["minimum_up_y"]),
		1.0,
		FRAME_AXIS_TOLERANCE,
		"open straight minimum up y"
	)

	var bake_contract: CourseValidator.ContractResult = validation.contract(
		CourseValidator.CONTRACT_BAKE_INTEGRITY
	)
	c.equal(int(bake_contract.measurements["chunk_count"]), 3, "open straight bake contract chunks")
	c.equal(int(bake_contract.measurements["segment_count"]), 8, "open straight bake contract segments")
	c.check(
		int(bake_contract.measurements["baked_vertex_count"]) > 0,
		"open straight bake contract counts baked vertices"
	)
	c.check(
		int(bake_contract.measurements["collision_triangle_count"])
		>= int(bake.triangle_count()),
		"open straight collision triangles cover the visual triangles"
	)

	var runoff: CourseValidator.ContractResult = validation.contract(CourseValidator.CONTRACT_RUNOFF)
	c.close(float(runoff.measurements["available_runoff_m"]), 0.0, STATION_TOLERANCE, "open straight available runoff")
	c.close(float(runoff.measurements["required_runoff_m"]), 0.0, STATION_TOLERANCE, "open straight required runoff")
	c.close(float(runoff.measurements["table_extension_m"]), 0.0, STATION_TOLERANCE, "open straight table extension")
	c.close(float(runoff.measurements["closed_loop_wrap_m"]), 0.0, STATION_TOLERANCE, "open straight closed wrap")
	c.check(
		"|".join(validation.unchecked).contains("open_table_runoff"),
		"open straight reports that off-table runoff is unchecked"
	)

	var anchors: CourseValidator.ContractResult = validation.contract(
		CourseValidator.CONTRACT_RESET_ANCHORS
	)
	c.equal(int(anchors.measurements["anchor_count"]), 2, "open straight anchor contract count")
	c.close(
		float(anchors.measurements["minimum_edge_clearance_m"]),
		12.0 * 0.5,
		STATION_TOLERANCE,
		"open straight anchor edge clearance"
	)
	check_gate_contract(c, validation, 2, "open straight")

	c.measurements["open_total_length_m"] = validation.progress.lap_length_m
	c.measurements["open_frame_count"] = validation.table_frame_count
	c.measurements["open_chunk_count"] = validation.bake_chunk_count
	c.measurements["open_minimum_edge_clearance_m"] = clearance.measurements[
		"minimum_edge_clearance_m"
	]
	return c.result()


func _case_closed_loop_positive() -> Dictionary:
	var c := Case.new()
	c.name = "closed_loop_positive"
	var pair := build_closed_pair(c, CLOSED_LOOP_PATH, 8.0, 5, "closed loop")
	if pair.is_empty():
		return c.result()
	var table: RoadTransportFrame.FrameTable = pair[0]
	var bake: RoadStripBaker.Bake = pair[1]
	var lap_length := table.total_length_m

	var validation := c.accepts_validation(
		CourseValidator.validate(table, bake), "closed loop validates"
	)
	if validation == null:
		return c.result()

	check_common_result(c, validation, table, bake, "closed loop")
	c.equal(validation.closed, true, "closed loop is closed")
	c.equal(validation.progress.wrap_count, 1, "closed loop wraps exactly once")
	c.equal(
		validation.bake_segment_count,
		validation.table_frame_count - 1,
		"closed loop segment count equals unique rows"
	)
	c.check(
		validation.bake_chunk_count >= 2,
		"closed loop uses multiple chunks to exercise cyclic coverage"
	)

	var seam: CourseValidator.ContractResult = validation.contract(CourseValidator.CONTRACT_SEAM_CLOSURE)
	c.close(
		float(seam.measurements["position_error_m"]),
		0.0,
		SEAM_POSITION_TOLERANCE,
		"closed loop seam position error"
	)
	c.close(
		float(seam.measurements["tangent_error_rad"]),
		0.0,
		SEAM_TANGENT_TOLERANCE,
		"closed loop seam tangent error"
	)
	c.close(
		float(seam.measurements["width_error_m"]),
		0.0,
		RoadTransportFrame.CLOSURE_WIDTH_TOLERANCE_M,
		"closed loop seam width error"
	)
	c.close(
		float(seam.measurements["bank_error_deg"]),
		0.0,
		RoadTransportFrame.CLOSURE_BANK_TOLERANCE_DEG,
		"closed loop seam bank error"
	)

	var bake_contract: CourseValidator.ContractResult = validation.contract(
		CourseValidator.CONTRACT_BAKE_INTEGRITY
	)
	c.equal(
		int(bake_contract.measurements["segment_count"]),
		table.frame_count - 1,
		"closed loop bake contract unique-row segments"
	)

	var runoff: CourseValidator.ContractResult = validation.contract(CourseValidator.CONTRACT_RUNOFF)
	c.close(
		float(runoff.measurements["available_runoff_m"]),
		lap_length,
		STATION_TOLERANCE,
		"closed loop wraps one lap of runoff"
	)
	c.close(
		float(runoff.measurements["closed_loop_wrap_m"]),
		lap_length,
		STATION_TOLERANCE,
		"closed loop wrap measurement"
	)

	check_gate_contract(c, validation, validation.gate_count, "closed loop")
	c.check(validation.gate_count >= 2, "closed loop has start and finish gates")

	var anchors: CourseValidator.ContractResult = validation.contract(
		CourseValidator.CONTRACT_RESET_ANCHORS
	)
	c.check(
		int(anchors.measurements["anchor_count"]) >= 1,
		"closed loop has reset anchors"
	)

	c.measurements["closed_lap_length_m"] = lap_length
	c.measurements["closed_frame_count"] = validation.table_frame_count
	c.measurements["closed_unique_rows"] = validation.bake_segment_count
	c.measurements["closed_chunk_count"] = validation.bake_chunk_count
	c.measurements["closed_gate_count"] = validation.gate_count
	c.measurements["closed_anchor_count"] = validation.anchor_count
	return c.result()


func _case_authored_gates_and_grid() -> Dictionary:
	var c := Case.new()
	c.name = "authored_gates_and_grid"

	var bend_pair := build_open_pair(c, OPEN_BEND_PATH, 2.5, 4, "authored bend")
	if bend_pair.is_empty():
		return c.result()
	var bend_table: RoadTransportFrame.FrameTable = bend_pair[0]
	var bend_bake: RoadStripBaker.Bake = bend_pair[1]
	var bend_length := bend_table.total_length_m
	var authored := [0.0, bend_length * 0.25, bend_length * 0.5, bend_length * 0.75, bend_length]
	var valid := c.accepts_validation(
		CourseValidator.validate(
			bend_table, bend_bake, {CourseProgress.OPTION_GATE_STATIONS_M: authored}
		),
		"authored gate list validates"
	)
	if valid == null:
		return c.result()
	c.equal(valid.gate_count, authored.size(), "authored gate count")
	for index in range(valid.gate_count):
		c.close(
			(valid.progress.gates[index] as CourseProgress.Gate).station_s,
			float(authored[index]),
			STATION_TOLERANCE,
			"authored gate station at %d" % index
		)
	c.equal(
		(valid.progress.gates[0] as CourseProgress.Gate).source,
		"authored",
		"authored gate source"
	)

	var reversed_list: Array = authored.duplicate()
	reversed_list[1] = float(authored[3])
	c.refuses_validation(
		CourseValidator.validate(
			bend_table, bend_bake, {CourseProgress.OPTION_GATE_STATIONS_M: reversed_list}
		),
		CourseValidator.Refusal.GATE_ORDER_INVALID,
		"reversed authored gates are refused",
		"strictly increasing"
	)

	var duplicate_list: Array = authored.duplicate()
	duplicate_list[2] = float(authored[1])
	c.refuses_validation(
		CourseValidator.validate(
			bend_table, bend_bake, {CourseProgress.OPTION_GATE_STATIONS_M: duplicate_list}
		),
		CourseValidator.Refusal.DUPLICATE_GATE,
		"duplicate authored gates are refused",
		"duplicate"
	)

	var out_of_range: Array = [0.0, bend_length + 1.0]
	c.refuses_validation(
		CourseValidator.validate(
			bend_table, bend_bake, {CourseProgress.OPTION_GATE_STATIONS_M: out_of_range}
		),
		CourseValidator.Refusal.BAD_GATE,
		"out-of-range authored gate is refused",
		"outside the course"
	)

	var closed_pair := build_closed_pair(c, CLOSED_LOOP_PATH, 8.0, 5, "grid closed control")
	if closed_pair.is_empty():
		return c.result()
	var closed_table: RoadTransportFrame.FrameTable = closed_pair[0]
	var closed_bake: RoadStripBaker.Bake = closed_pair[1]
	var closed_length := closed_table.total_length_m
	c.refuses_validation(
		CourseValidator.validate(
			closed_table,
			closed_bake,
			{
				CourseProgress.OPTION_GATE_STATIONS_M: [
					0.0,
					closed_length - 7.0,
					closed_length,
				]
			}
		),
		CourseValidator.Refusal.GATE_IN_GRID,
		"a gate inside the closed start grid is refused",
		"start-grid"
	)
	var outside_grid := c.accepts_validation(
		CourseValidator.validate(
			closed_table,
			closed_bake,
			{
				CourseProgress.OPTION_GATE_STATIONS_M: [
					0.0,
					closed_length - 2.0,
					closed_length,
				]
			}
		),
		"a gate just ahead of the closed start grid validates"
	)
	if outside_grid != null:
		c.equal(outside_grid.gate_count, 3, "gate ahead of the grid gate count")
	return c.result()


# --- Negative controls ------------------------------------------------------------


func _case_negative_controls() -> Dictionary:
	var c := Case.new()
	c.name = "negative_controls"

	c.refuses_validation(
		CourseValidator.validate(null, null),
		CourseValidator.Refusal.BAD_TABLE,
		"null table input"
	)
	c.refuses_validation(
		CourseValidator.validate(RefCounted.new(), RefCounted.new()),
		CourseValidator.Refusal.BAD_TABLE,
		"wrong object table input"
	)

	var straight_pair := build_open_pair(c, OPEN_STRAIGHT_PATH, 5.0, 3, "negative open control")
	if straight_pair.is_empty():
		return c.result()
	var table: RoadTransportFrame.FrameTable = straight_pair[0]
	var bake: RoadStripBaker.Bake = straight_pair[1]

	c.refuses_validation(
		CourseValidator.validate(table, null),
		CourseValidator.Refusal.BAD_BAKE,
		"null bake input"
	)
	c.refuses_validation(
		CourseValidator.validate(table, RefCounted.new()),
		CourseValidator.Refusal.BAD_BAKE,
		"wrong object bake input"
	)
	c.refuses_validation(
		CourseValidator.validate(table, bake, {"unknown_option": 1.0}),
		CourseValidator.Refusal.BAD_OPTIONS,
		"unknown option"
	)
	c.refuses_validation(
		CourseValidator.validate(table, bake, {CourseValidator.OPTION_CLEARANCE_MARGIN_M: -1.0}),
		CourseValidator.Refusal.BAD_OPTIONS,
		"negative clearance margin"
	)
	c.refuses_validation(
		CourseValidator.validate(
			table,
			bake,
			{CourseValidator.OPTION_CAR_ENVELOPE_M: {"length": 4.8, "width": 0.0, "height": 1.8}}
		),
		CourseValidator.Refusal.BAD_OPTIONS,
		"zero car envelope width"
	)
	c.refuses_validation(
		CourseValidator.validate(
			table,
			bake,
			{CourseValidator.OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M: -1.0}
		),
		CourseValidator.Refusal.BAD_OPTIONS,
		"negative required runoff"
	)

	# A bake from a different course is not this table's strip.
	var other_pair := build_open_pair(c, OPEN_BEND_PATH, 2.5, 4, "other course control")
	if other_pair.is_empty():
		return c.result()
	c.refuses_validation(
		CourseValidator.validate(table, other_pair[1]),
		CourseValidator.Refusal.BAKE_MISMATCH,
		"bake from another course is refused"
	)

	# A chunk whose segment record no longer matches its frame is not this
	# table's strip.
	var metadata_pair := build_open_pair(c, OPEN_STRAIGHT_PATH, 5.0, 3, "bake metadata control")
	if metadata_pair.is_empty():
		return c.result()
	var metadata_bake: RoadStripBaker.Bake = metadata_pair[1]
	var metadata_chunk: RoadStripBaker.Chunk = metadata_bake.chunks[0]
	var mutated_records: Array = metadata_chunk.segments()
	(mutated_records[0] as Dictionary)["s_end"] = 999.0
	metadata_chunk.set("_segments", mutated_records)
	c.refuses_validation(
		CourseValidator.validate(metadata_pair[0], metadata_bake),
		CourseValidator.Refusal.BAKE_INCONSISTENT,
		"a mutated bake segment record is refused",
		"segment station interval"
	)

	# A chunk mesh that no longer matches the frame rows is not this table's
	# strip either.
	var geometry_pair := build_open_pair(c, OPEN_STRAIGHT_PATH, 5.0, 3, "bake geometry control")
	if geometry_pair.is_empty():
		return c.result()
	var geometry_bake: RoadStripBaker.Bake = geometry_pair[1]
	var geometry_chunk: RoadStripBaker.Chunk = geometry_bake.chunks[0]
	var bad_mesh := ArrayMesh.new()
	var bad_arrays: Array = []
	bad_arrays.resize(Mesh.ARRAY_MAX)
	bad_arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(1000.0, 0.0, 0.0),
		Vector3(1000.0, 0.0, 0.0),
		Vector3(1000.0, 0.0, 0.0),
		Vector3(1000.0, 0.0, 0.0),
		Vector3(1000.0, 0.0, 0.0),
		Vector3(1000.0, 0.0, 0.0),
		Vector3(1000.0, 0.0, 0.0),
		Vector3(1000.0, 0.0, 0.0),
	])
	bad_arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([
		Vector3.UP,
		Vector3.UP,
		Vector3.UP,
		Vector3.UP,
		Vector3.UP,
		Vector3.UP,
		Vector3.UP,
		Vector3.UP,
	])
	bad_arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(1.0, 0.0),
		Vector2(0.0, 5.0),
		Vector2(1.0, 5.0),
		Vector2(0.0, 10.0),
		Vector2(1.0, 10.0),
		Vector2(0.0, 15.0),
		Vector2(1.0, 15.0),
	])
	var bad_indices := PackedInt32Array()
	for segment_index in range(3):
		var base := segment_index * 2
		bad_indices.append(base)
		bad_indices.append(base + 2)
		bad_indices.append(base + 1)
		bad_indices.append(base + 1)
		bad_indices.append(base + 2)
		bad_indices.append(base + 3)
	bad_arrays[Mesh.ARRAY_INDEX] = bad_indices
	bad_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bad_arrays)
	geometry_chunk.set("_mesh", bad_mesh)
	c.refuses_validation(
		CourseValidator.validate(geometry_pair[0], geometry_bake),
		CourseValidator.Refusal.BAKE_INCONSISTENT,
		"a mutated bake mesh row is refused",
		"row vertices"
	)

	# Narrow road controls. The clearance check runs before CourseProgress so
	# both widths report narrow_road rather than an anchor/grid refusal.
	var narrow_4 := fresh_open_table(c, OPEN_STRAIGHT_PATH, 5.0, "narrow 4 control")
	if narrow_4 != null:
		var narrow_frames: Array = narrow_4.frames
		for frame in narrow_frames:
			(frame as Dictionary)["width_m"] = 4.0
		replace_frames(narrow_4, narrow_frames)
		c.refuses_validation(
			CourseValidator.validate(narrow_4, bake),
			CourseValidator.Refusal.NARROW_ROAD,
			"narrow 4 m road is refused",
			"clearance margin"
		)
	var narrow_09 := fresh_open_table(c, OPEN_STRAIGHT_PATH, 5.0, "narrow 0.9 control")
	if narrow_09 != null:
		var very_narrow_frames: Array = narrow_09.frames
		for frame in very_narrow_frames:
			(frame as Dictionary)["width_m"] = 0.9
		replace_frames(narrow_09, very_narrow_frames)
		c.refuses_validation(
			CourseValidator.validate(narrow_09, bake),
			CourseValidator.Refusal.NARROW_ROAD,
			"sub-envelope road is refused as narrow rather than as an anchor failure"
		)

	# Inverted road frame: right-handed but with up pointing down.
	var inverted := fresh_open_table(c, OPEN_STRAIGHT_PATH, 5.0, "inverted control")
	if inverted != null:
		var inverted_frames: Array = inverted.frames
		(inverted_frames[0] as Dictionary)["right"] = Vector3(-1.0, 0.0, 0.0)
		(inverted_frames[0] as Dictionary)["up"] = Vector3(0.0, -1.0, 0.0)
		replace_frames(inverted, inverted_frames)
		c.refuses_validation(
			CourseValidator.validate(inverted, bake),
			CourseValidator.Refusal.OVERHEAD_CLEARANCE_VIOLATION,
			"downward frame up is refused",
			"downward"
		)

	var nonmonotonic := fresh_open_table(c, OPEN_STRAIGHT_PATH, 5.0, "nonmonotonic control")
	if nonmonotonic != null:
		var frames_copy: Array = nonmonotonic.frames
		(frames_copy[1] as Dictionary)["s"] = float((frames_copy[0] as Dictionary)["s"])
		replace_frames(nonmonotonic, frames_copy)
		c.refuses_validation(
			CourseValidator.validate(nonmonotonic, bake),
			CourseValidator.Refusal.NONMONOTONIC_STATIONS,
			"nonmonotonic stations are refused"
		)

	var bad_start := fresh_open_table(c, OPEN_STRAIGHT_PATH, 5.0, "bad start control")
	if bad_start != null:
		var start_frames: Array = bad_start.frames
		(start_frames[0] as Dictionary)["s"] = 1.0
		replace_frames(bad_start, start_frames)
		c.refuses_validation(
			CourseValidator.validate(bad_start, bake),
			CourseValidator.Refusal.TABLE_INCONSISTENT,
			"non-zero first station is refused"
		)

	var missing_key := fresh_open_table(c, OPEN_STRAIGHT_PATH, 5.0, "missing key control")
	if missing_key != null:
		var missing_frames: Array = missing_key.frames
		(missing_frames[0] as Dictionary).erase("surface_id")
		replace_frames(missing_key, missing_frames)
		c.refuses_validation(
			CourseValidator.validate(missing_key, bake),
			CourseValidator.Refusal.BAD_FRAME,
			"missing frame key is refused"
		)

	var bad_axis := fresh_open_table(c, OPEN_STRAIGHT_PATH, 5.0, "bad axis control")
	if bad_axis != null:
		var axis_frames: Array = bad_axis.frames
		(axis_frames[0] as Dictionary)["forward"] = Vector3.ZERO
		replace_frames(bad_axis, axis_frames)
		c.refuses_validation(
			CourseValidator.validate(bad_axis, bake),
			CourseValidator.Refusal.BAD_FRAME,
			"non-unit frame forward is refused"
		)

	var nonfinite := fresh_open_table(c, OPEN_STRAIGHT_PATH, 5.0, "nonfinite control")
	if nonfinite != null:
		var finite_frames: Array = nonfinite.frames
		(finite_frames[0] as Dictionary)["position"] = Vector3(NAN, 0.0, 0.0)
		replace_frames(nonfinite, finite_frames)
		c.refuses_validation(
			CourseValidator.validate(nonfinite, bake),
			CourseValidator.Refusal.NONFINITE_DERIVED_STATE,
			"nonfinite frame position is refused"
		)

	# Open table asked to prove post-finish runoff it cannot contain.
	c.refuses_validation(
		CourseValidator.validate(
			table, bake, {CourseValidator.OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M: 10.0}
		),
		CourseValidator.Refusal.RUNOFF_MISSING,
		"open table cannot prove required post-finish runoff",
		"runoff"
	)

	# Broken closed seam control.
	var closed_pair := build_closed_pair(c, CLOSED_LOOP_PATH, 8.0, 5, "broken seam control")
	if closed_pair.is_empty():
		return c.result()
	var closed_table: RoadTransportFrame.FrameTable = closed_pair[0]
	var closed_bake: RoadStripBaker.Bake = closed_pair[1]
	var broken_frames: Array = closed_table.frames
	(broken_frames[broken_frames.size() - 1] as Dictionary)["position"] = Vector3(1000.0, 0.0, 0.0)
	replace_frames(closed_table, broken_frames)
	c.refuses_validation(
		CourseValidator.validate(closed_table, closed_bake),
		CourseValidator.Refusal.CLOSED_SEAM_MISMATCH,
		"broken closed seam is refused",
		"seam"
	)

	# Closed loop can meet a modest post-finish runoff requirement by wrapping.
	var fresh_closed := _build_fresh_closed_table(c, "wrapped runoff control")
	if fresh_closed == null:
		return c.result()
	var wrapped := c.accepts_validation(
		CourseValidator.validate(
			fresh_closed,
			closed_bake,
			{CourseValidator.OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M: 10.0}
		),
		"closed loop meets a required post-finish runoff"
	)
	if wrapped != null:
		var runoff: CourseValidator.ContractResult = wrapped.contract(CourseValidator.CONTRACT_RUNOFF)
		c.close(
			float(runoff.measurements["available_runoff_m"]),
			wrapped.progress.lap_length_m,
			STATION_TOLERANCE,
			"closed loop required runoff measurement"
		)
	return c.result()


# --- Determinism and copy safety ----------------------------------------------------


func _case_determinism_and_copy_safety() -> Dictionary:
	var c := Case.new()
	c.name = "determinism_and_copy_safety"
	var pair := build_open_pair(c, OPEN_BEND_PATH, 2.5, 4, "determinism pair")
	if pair.is_empty():
		return c.result()
	var table: RoadTransportFrame.FrameTable = pair[0]
	var bake: RoadStripBaker.Bake = pair[1]
	var options := {
		CourseValidator.OPTION_CLEARANCE_MARGIN_M: 1.5,
		CourseProgress.OPTION_SECTOR_COUNT: 3,
	}

	var first := c.accepts_validation(
		CourseValidator.validate(table, bake, options), "determinism first"
	)
	var second := c.accepts_validation(
		CourseValidator.validate(table, bake, options), "determinism second"
	)
	if first == null or second == null:
		return c.result()
	c.equal(
		canonical_validation_text(first) == canonical_validation_text(second),
		true,
		"repeated validations serialize identically"
	)
	c.equal(first.contract_ids, second.contract_ids, "repeat contract ids identical")
	c.equal(first.gate_count, second.gate_count, "repeat gate count identical")

	# Accessors must hand out copies.
	var contracts_copy: Dictionary = first.contracts
	contracts_copy.erase(CourseValidator.CONTRACT_STATIONS)
	c.equal(first.contract_ids.size(), CourseValidator.CONTRACT_IDS.size(), "erasing a copied contract dictionary cannot rewrite the result")
	var fetched: CourseValidator.ContractResult = first.contract(CourseValidator.CONTRACT_STATIONS)
	c.check(fetched != null, "contract accessor returns a contract")
	if fetched != null:
		fetched.add_finding("mutated", "copy safety probe")
		c.equal(
			first.contract(CourseValidator.CONTRACT_STATIONS).findings.size(),
			0,
			"mutating a fetched contract cannot rewrite the stored result"
		)
	var unchecked_copy: Array = first.unchecked
	unchecked_copy.append("mutated")
	c.check(
		not first.unchecked.has("mutated"),
		"mutating a copied unchecked list cannot rewrite the stored result"
	)
	var options_copy: Dictionary = first.options
	options_copy.erase(CourseValidator.OPTION_CAR_ENVELOPE_M)
	c.check(
		first.options.has(CourseValidator.OPTION_CAR_ENVELOPE_M),
		"mutating a copied options dictionary cannot rewrite the stored result"
	)

	# Later input mutation cannot rewrite the completed result.
	var stored_width: float = first.progress.progress_samples[0].width_m
	var mutated_frames: Array = table.frames
	(mutated_frames[0] as Dictionary)["width_m"] = 0.9
	replace_frames(table, mutated_frames)
	c.close(
		first.progress.progress_samples[0].width_m,
		stored_width,
		0.0,
		"later input frame mutation cannot rewrite the completed validation"
	)

	c.measurements["canonical_validation_byte_count"] = canonical_validation_text(first).length()
	c.measurements["canonical_validation_text_hash"] = hash(canonical_validation_text(first))
	return c.result()


# --- Local helpers -------------------------------------------------------------------


static func fresh_open_table(
	c: Case,
	path: String,
	spacing: float,
	label: String
) -> RoadTransportFrame.FrameTable:
	var document := parse_control_source(c, fixture_document(c, path, label), label)
	if document == null:
		return null
	var arc_table := build_arc_table(c, document, spacing, label)
	if arc_table == null:
		return null
	return build_open_frame_table(c, arc_table, label)


func _build_fresh_closed_table(c: Case, label: String) -> RoadTransportFrame.FrameTable:
	var document := parse_control_source(c, fixture_document(c, CLOSED_LOOP_PATH, label), label)
	if document == null:
		return null
	var arc_table := build_arc_table(c, document, 8.0, label)
	if arc_table == null:
		return null
	return build_closed_frame_table(c, arc_table, label)
