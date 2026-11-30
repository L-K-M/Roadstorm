class_name RivieraLabChecks
extends RefCounted
## Riviera Run graybox route laboratory.
##
## This laboratory parses the authored `roadstorm.road_source.v1` document at
## `content/courses/riviera_run.json`, builds it through the committed
## `RoadSourceDocument -> RoadArcSampler -> RoadTransportFrame -> RoadStripBaker`
## pipeline, runs `CourseProgress` and `CourseValidator`, and reports the
## measured lap length, closure, gate count, sector partition, anchor count,
## route-feature measurements and a deterministic stock reference lap band
## estimate.
##
## It owns no scene, physics, clock, RNG, database, socket or file beyond the
## one authored source.  It runs no car, times no measured reference lap, and
## claims neither M2.5 nor milestone acceptance.  The lap band is a simple
## curvature-and-powertrain estimate, not a measured CalibrationDriver record.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const RoadStripBaker := preload("res://src/course/road_strip_baker.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const CourseValidator := preload("res://src/course/course_validator.gd")
const AdapterScript := preload("res://src/simulation/motor_body_adapter.gd")

const OVERPASS_FIXTURE_PATH := "res://tools/riviera_lab/fixtures/overpass_fixture.json"
const OVERPASS_FIXTURE_SCHEMA := "roadstorm.riviera_lab.overpass_fixture.v1"
const BLOCKED_ANCHOR_FIXTURE_PATH := "res://tools/riviera_lab/fixtures/blocked_anchor_fixture.json"
const BLOCKED_ANCHOR_FIXTURE_SCHEMA := "roadstorm.riviera_lab.blocked_anchor_fixture.v1"

const SOURCE_PATH := "res://content/courses/riviera_run.json"
const SAMPLE_SPACING_M := 2.0
const BAKE_MAX_SEGMENTS_PER_CHUNK := 64
const GATE_SPACING_M := 100.0
const SECTOR_COUNT := 4
const RESET_ANCHOR_SPACING_M := 50.0
const GRID_COLUMNS := 2
const GRID_ROWS := 4
const GRID_MAX_SLOTS := 8

const STATION_TOLERANCE_M := 1.0e-6
const SEAM_POSITION_TOLERANCE_M := RoadTransportFrame.CLOSURE_POSITION_TOLERANCE_M
const SEAM_TANGENT_TOLERANCE_RAD := RoadTransportFrame.CLOSURE_TANGENT_TOLERANCE_RAD
const FRAME_AXIS_TOLERANCE := RoadTransportFrame.FRAME_COHERENCE_TOLERANCE

## Balanced starter (Comet) provisional stock parameters, from
## `content/cars/starter/comet.json`.  The lap band is an estimate that uses
## these authored values; it is not a measured reference record.
const STOCK_TOP_SPEED_M_S := 61.666666666666664  # 222 km/h
const STOCK_BRAKING_M_S2 := 9.0
const STOCK_GRAVITY_M_S2 := 9.81
const STOCK_LATENT_CONSERVATIVE_M_S2 := 7.5
const STOCK_LATENT_AGGRESSIVE_M_S2 := 10.5
const STOCK_ACCELERATION_CURVE := [
	{"speed_m_s": 0.0, "acceleration_m_s2": 8.0},
	{"speed_m_s": 20.0, "acceleration_m_s2": 5.5},
	{"speed_m_s": 50.0, "acceleration_m_s2": 2.0},
]

const SUMMARY_SCHEMA := "roadstorm.riviera_lab.summary.v1"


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


var cases_run := 0
var total_checks := 0
var total_failures := 0
var case_results: Array[Dictionary] = []

var source_document: RoadSourceDocument = null
var source_dictionary: Dictionary = {}
var arc_table: RoadArcSampler.Table = null
var frame_table: RoadTransportFrame.FrameTable = null
var bake: RoadStripBaker.Bake = null
var progress: CourseProgress.Progress = null
var validation: CourseValidator.Validation = null


func run_all() -> Dictionary:
	for call in [
		Callable(self, "_case_source_contract"),
		Callable(self, "_case_arc_table"),
		Callable(self, "_case_frame_transport"),
		Callable(self, "_case_strip_bake"),
		Callable(self, "_case_course_progress"),
		Callable(self, "_case_course_validation"),
		Callable(self, "_case_route_features"),
		Callable(self, "_case_lap_band_estimate"),
		Callable(self, "_case_overpass_fixture"),
		Callable(self, "_case_blocked_anchor_fixture"),
		Callable(self, "_case_determinism_and_copy_safety"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"RIVIERA_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": SUMMARY_SCHEMA,
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"course_id": source_dictionary.get("course_id", ""),
		"revision": source_dictionary.get("revision", ""),
		"closed": bool(source_dictionary.get("closed", false)),
		"source": {
			"path": SOURCE_PATH,
			"knot_count": source_dictionary.get("knot_count", 0),
			"section_count": source_dictionary.get("section_count", 0),
			"span_count": source_dictionary.get("span_count", 0),
			"width_range_m": source_dictionary.get("width_range_m", []),
			"bank_range_deg": source_dictionary.get("bank_range_deg", []),
		},
		"lap": {
			"total_length_m": arc_table.total_length_m if arc_table != null else 0.0,
			"sample_spacing_m": arc_table.sample_spacing_m if arc_table != null else 0.0,
			"sample_count": arc_table.sample_count if arc_table != null else 0,
			"length_error_estimate_m": (
				arc_table.length_error_estimate_m if arc_table != null else 0.0
			),
			"seam": frame_table.closed_seam if frame_table != null else {},
		},
		"progress": {
			"gate_count": progress.gate_count if progress != null else 0,
			"sector_count": progress.sector_count if progress != null else 0,
			"sector_boundaries": _sector_dictionaries(),
			"reset_anchor_count": progress.reset_anchor_count if progress != null else 0,
			"start_grid": (
				_json_safe(progress.start_grid.to_dictionary()) if progress != null else {}
			),
			"wrap_count": progress.wrap_count if progress != null else 0,
		},
		"bake": {
			"chunk_count": bake.chunk_count if bake != null else 0,
			"segment_count": bake.segment_count if bake != null else 0,
			"triangle_count": bake.triangle_count() if bake != null else 0,
			"shared_boundary_count": bake.shared_boundary_count if bake != null else 0,
		},
		"validation": {
			"contract_count": validation.contract_ids.size() if validation != null else 0,
			"contracts": (
				validation.summary().get("contracts", {}) if validation != null else {}
			),
			"findings": _json_safe(validation.findings) if validation != null else [],
			"unchecked_count": validation.unchecked.size() if validation != null else 0,
		},
		"features": _feature_summary(),
		"lap_band_s": _lap_band_summary(),
		"metadata": _metadata_summary(),
		"case_results": _json_safe(case_results.duplicate()),
	}


func _failed_case_count() -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


func _sector_dictionaries() -> Array:
	var out: Array = []
	if progress == null:
		return out
	for sector_object in progress.sectors:
		out.append(sector_object.to_dictionary())
	return out


func _json_safe(value: Variant) -> Variant:
	match typeof(value):
		TYPE_VECTOR3:
			var vector: Vector3 = value
			return [vector.x, vector.y, vector.z]
		TYPE_DICTIONARY:
			var input: Dictionary = value
			var output := {}
			for key in input:
				output[str(key)] = _json_safe(input[key])
			return output
		TYPE_ARRAY:
			var input_array: Array = value
			var output_array := []
			for item in input_array:
				output_array.append(_json_safe(item))
			return output_array
	return value


# --- Construction helpers -----------------------------------------------------


func _load_source(c: Case) -> Dictionary:
	if not FileAccess.file_exists(SOURCE_PATH):
		c.check(false, "authored Riviera source exists at " + SOURCE_PATH)
		return {}
	var text := FileAccess.get_file_as_string(SOURCE_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		c.check(false, "authored Riviera source is a JSON object")
		return {}
	c.check(true, "authored Riviera source exists and is a JSON object")
	return parsed


func _parse_source(c: Case) -> RoadSourceDocument:
	var text := FileAccess.get_file_as_string(SOURCE_PATH)
	var parsed := RoadSourceDocument.parse_json(text)
	c.check(bool(parsed["ok"]), "source parses through roadstorm.road_source.v1: " + str(parsed["error"]))
	if not bool(parsed["ok"]):
		return null
	var document: RoadSourceDocument = parsed["document"]
	source_dictionary = {
		"knot_count": document.knot_count,
		"section_count": document.section_count,
		"span_count": document.span_count,
		"width_range_m": document.summary()["width_range_m"],
		"bank_range_deg": document.summary()["bank_range_deg"],
		"course_id": document.course_id,
		"revision": document.revision,
		"closed": document.closed,
	}
	return document


func _build_arc_table(c: Case, document: RoadSourceDocument) -> RoadArcSampler.Table:
	var result := RoadArcSampler.build_uniform_table(document, SAMPLE_SPACING_M)
	c.check(bool(result.get("ok", false)), "closed arc table builds: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["table"]


func _build_frame_table(c: Case, table: RoadArcSampler.Table) -> RoadTransportFrame.FrameTable:
	var result := RoadTransportFrame.build_closed_frame_table(table)
	c.check(bool(result.get("ok", false)), "closed frame table builds: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["frame_table"]


func _build_bake(c: Case, table: RoadTransportFrame.FrameTable) -> RoadStripBaker.Bake:
	var result := RoadStripBaker.bake_closed_strip(
		table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: BAKE_MAX_SEGMENTS_PER_CHUNK}
	)
	c.check(bool(result.get("ok", false)), "closed strip bake builds: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["bake"]


func _build_progress(c: Case, table: RoadTransportFrame.FrameTable) -> CourseProgress.Progress:
	var options := {
		CourseProgress.OPTION_GATE_SPACING_M: GATE_SPACING_M,
		CourseProgress.OPTION_SECTOR_COUNT: SECTOR_COUNT,
		CourseProgress.OPTION_RESET_ANCHOR_SPACING_M: RESET_ANCHOR_SPACING_M,
		CourseProgress.OPTION_GRID_COLUMNS: GRID_COLUMNS,
		CourseProgress.OPTION_GRID_ROWS: GRID_ROWS,
		CourseProgress.OPTION_GRID_MAX_SLOTS: GRID_MAX_SLOTS,
	}
	var result := CourseProgress.build_progress(table, options)
	c.check(bool(result.get("ok", false)), "course progress builds: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["progress"]


func _build_validation(
	c: Case,
	table: RoadTransportFrame.FrameTable,
	strip_bake: RoadStripBaker.Bake
) -> CourseValidator.Validation:
	var options := {
		CourseValidator.OPTION_CAR_ENVELOPE_M: {"length": 4.8, "width": 2.2, "height": 1.8},
		CourseValidator.OPTION_CLEARANCE_MARGIN_M: 1.0,
		CourseValidator.OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M: 0.0,
		CourseProgress.OPTION_GATE_SPACING_M: GATE_SPACING_M,
		CourseProgress.OPTION_SECTOR_COUNT: SECTOR_COUNT,
		CourseProgress.OPTION_RESET_ANCHOR_SPACING_M: RESET_ANCHOR_SPACING_M,
		CourseProgress.OPTION_GRID_COLUMNS: GRID_COLUMNS,
		CourseProgress.OPTION_GRID_ROWS: GRID_ROWS,
		CourseProgress.OPTION_GRID_MAX_SLOTS: GRID_MAX_SLOTS,
	}
	var result := CourseValidator.validate(table, strip_bake, options)
	c.check(bool(result.get("ok", false)), "course validator accepts the route: " + str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return null
	return result["validation"]


# --- Cases --------------------------------------------------------------------

## Build the committed Riviera pipeline once for a consumer that needs the
## live objects (the reference-lap driver and the fixture cases).  The checks
## recorded here are the same construction gates the case helpers apply; the
## returned dictionary carries the built objects and the case result.
func build_pipeline() -> Dictionary:
	var c := Case.new()
	c.name = "reference_pipeline"
	var document := _parse_source(c)
	if document == null:
		return {"ok": false, "error": "source parse refused", "case": c.result()}
	var arc_table := _build_arc_table(c, document)
	if arc_table == null:
		return {"ok": false, "error": "arc table build refused", "case": c.result()}
	var frame_table := _build_frame_table(c, arc_table)
	if frame_table == null:
		return {"ok": false, "error": "frame table build refused", "case": c.result()}
	var strip_bake := _build_bake(c, frame_table)
	if strip_bake == null:
		return {"ok": false, "error": "strip bake refused", "case": c.result()}
	var course_progress := _build_progress(c, frame_table)
	if course_progress == null:
		return {"ok": false, "error": "course progress refused", "case": c.result()}
	var course_validation := _build_validation(c, frame_table, strip_bake)
	if course_validation == null:
		return {"ok": false, "error": "course validation refused", "case": c.result()}
	return {
		"ok": true,
		"error": "",
		"document": document,
		"arc_table": arc_table,
		"frame_table": frame_table,
		"bake": strip_bake,
		"progress": course_progress,
		"validation": course_validation,
		"case": c.result(),
	}


func _case_source_contract() -> Dictionary:
	var c := Case.new()
	c.name = "source_contract"
	var raw := _load_source(c)
	if raw.is_empty():
		return c.result()
	var parsed := RoadSourceDocument.parse_document(raw)
	c.check(bool(parsed["ok"]), "raw source parses as a document: " + str(parsed["error"]))
	if not bool(parsed["ok"]):
		return c.result()
	var document: RoadSourceDocument = parsed["document"]
	source_document = document
	source_dictionary = {
		"knot_count": document.knot_count,
		"section_count": document.section_count,
		"span_count": document.span_count,
		"width_range_m": document.summary()["width_range_m"],
		"bank_range_deg": document.summary()["bank_range_deg"],
		"course_id": document.course_id,
		"revision": document.revision,
		"closed": document.closed,
	}
	c.equal(document.schema, RoadSourceDocument.SCHEMA, "source schema")
	c.equal(document.course_id, "course.riviera_run", "course id")
	c.equal(document.revision, "0.1.0", "revision")
	c.check(document.closed, "source is a closed loop")
	c.equal(document.knot_count, 18, "knot count")
	c.equal(document.section_count, 18, "section count")
	c.equal(document.span_count, 18, "span count")
	c.check(document.knot_count >= RoadSourceDocument.MIN_KNOTS_CLOSED, "closed minimum knots")
	c.check(document.section_count == document.span_count, "one section per span")
	var summary: Dictionary = document.summary()
	var width_range: Array = summary["width_range_m"]
	var bank_range: Array = summary["bank_range_deg"]
	c.check(float(width_range[0]) >= 9.0, "authored minimum width is at least the 9 m design floor")
	c.check(float(width_range[1]) <= 20.0, "authored maximum width is within the 20 m design band")
	c.check(absf(float(bank_range[0])) <= 12.0 and absf(float(bank_range[1])) <= 12.0, "bank stays within the approximately +/-12 degree target")
	c.measure("width_range_m", width_range)
	c.measure("bank_range_deg", bank_range)
	# Required metadata tags for the three landmark zones and the start/gate,
	# recovery, line, speed and scenery sections.
	var all_tags := {}
	for section_object in document.sections:
		for tag in section_object.feature_tags:
			all_tags[str(tag)] = true
	for required in [
		"landmark_beach_marina",
		"landmark_aircraft_crossing",
		"landmark_cliff_tunnel",
		"start_grid",
		"gate_start",
		"gate_finish",
		"recovery",
		"racing_line",
		"speed_straight",
		"scenery_beach",
		"scenery_village",
		"scenery_cliff",
		"scenery_tunnel",
		"scenery_sea",
	]:
		c.check(all_tags.has(required), "source metadata carries '%s'" % required)
	# Unique section ids are enforced by the parser; verify stability by
	# re-serializing and reparsing.
	var reserialized := RoadSourceDocument.parse_json(JSON.stringify(document.to_dictionary()))
	c.check(bool(reserialized["ok"]), "canonical re-serialization reparses")
	c.measure("section_ids", document.summary()["spans"].map(func(span): return span["section_id"]))
	var metadata := _metadata_summary()
	c.check(metadata.has("landmarks") and (metadata["landmarks"] as Dictionary).size() >= 3, "metadata carries at least three landmark zones")
	c.check((metadata["start_grid"] as Array).size() >= 1, "metadata carries start-grid sections")
	c.check((metadata["gates"] as Array).size() >= 2, "metadata carries start and finish gate sections")
	c.check((metadata["recovery"] as Array).size() >= 1, "metadata carries recovery sections")
	c.check((metadata["line"] as Array).size() >= 1, "metadata carries racing-line sections")
	c.check((metadata["speed"] as Array).size() >= 1, "metadata carries speed sections")
	c.check((metadata["scenery"] as Dictionary).size() >= 1, "metadata carries scenery sections")
	return c.result()


func _case_arc_table() -> Dictionary:
	var c := Case.new()
	c.name = "arc_table"
	var document := _parse_source(c)
	if document == null:
		return c.result()
	var table := _build_arc_table(c, document)
	if table == null:
		return c.result()
	arc_table = table
	c.equal(table.schema, RoadArcSampler.RESULT_SCHEMA, "arc table schema")
	c.equal(table.course_id, document.course_id, "arc table course id")
	c.equal(table.revision, document.revision, "arc table revision")
	c.check(table.closed, "arc table is closed")
	c.close(table.sample_spacing_m, SAMPLE_SPACING_M, STATION_TOLERANCE_M, "sample spacing")
	c.check(table.sample_count >= 1000, "arc table has enough samples for a 3.6 km route")
	c.check(table.total_length_m > 3400.0 and table.total_length_m < 3800.0, "measured lap length is about 3.6 km")
	c.check(table.length_error_estimate_m < 0.01, "arc length error estimate is small")
	var samples := table.samples
	var previous := -INF
	var monotonic := true
	for index in range(samples.size()):
		var station := float((samples[index] as Dictionary)["s"])
		if station <= previous:
			monotonic = false
			break
		previous = station
	c.check(monotonic, "arc table stations are strictly increasing")
	c.close(float(samples[0]["s"]), 0.0, STATION_TOLERANCE_M, "first station is zero")
	c.close(float(samples[samples.size() - 1]["s"]), table.total_length_m, STATION_TOLERANCE_M, "last station is the total length")
	var seam := table.closed_seam()
	c.check(not seam.is_empty(), "closed table exposes an ordered seam pair")
	c.equal(int(seam.get("start_sample_index", -1)), 0, "seam start sample index")
	c.equal(int(seam.get("end_sample_index", -1)), samples.size() - 1, "seam end sample index")
	c.close(float(seam.get("start_s", -1.0)), 0.0, STATION_TOLERANCE_M, "seam start station")
	c.close(float(seam.get("end_s", -1.0)), table.total_length_m, STATION_TOLERANCE_M, "seam end station")
	c.measure("total_length_m", table.total_length_m)
	c.measure("sample_count", table.sample_count)
	c.measure("length_error_estimate_m", table.length_error_estimate_m)
	c.measure("span_tables", table.span_tables.map(func(span): return {
		"span_index": span["span_index"],
		"section_id": span["section_id"],
		"start_s": span["start_s"],
		"end_s": span["end_s"],
		"length_m": span["length_m"],
	}))
	return c.result()


func _case_frame_transport() -> Dictionary:
	var c := Case.new()
	c.name = "frame_transport"
	if arc_table == null:
		c.check(false, "arc table is available")
		return c.result()
	var table := _build_frame_table(c, arc_table)
	if table == null:
		return c.result()
	frame_table = table
	c.equal(table.schema, RoadTransportFrame.RESULT_SCHEMA, "frame table schema")
	c.equal(table.source_table_schema, RoadArcSampler.RESULT_SCHEMA, "frame table source schema")
	c.check(table.closed, "frame table is closed")
	c.equal(table.frame_count, arc_table.sample_count, "one frame per arc sample")
	c.close(table.total_length_m, arc_table.total_length_m, STATION_TOLERANCE_M, "frame table length matches arc table")
	var seam := table.closed_seam
	c.check(not seam.is_empty(), "closed frame table exposes seam measurements")
	c.close(float(seam["position_error_m"]), 0.0, SEAM_POSITION_TOLERANCE_M, "seam position closure")
	c.close(float(seam["tangent_error_rad"]), 0.0, SEAM_TANGENT_TOLERANCE_RAD, "seam tangent closure")
	c.close(float(seam["width_error_m"]), 0.0, RoadTransportFrame.CLOSURE_WIDTH_TOLERANCE_M, "seam width closure")
	c.close(float(seam["bank_error_deg"]), 0.0, RoadTransportFrame.CLOSURE_BANK_TOLERANCE_DEG, "seam bank closure")
	c.check(float(seam["post_correction_roll_error_rad"]) <= RoadTransportFrame.CLOSURE_RESIDUAL_ROLL_TOLERANCE_RAD, "residual roll closure correction resolves")
	var frames := table.frames
	var previous := -INF
	var monotonic := true
	var min_width := INF
	var max_width := -INF
	var max_bank := 0.0
	var min_up_y := INF
	for index in range(frames.size()):
		var frame: Dictionary = frames[index]
		var station := float(frame["s"])
		if station <= previous:
			monotonic = false
		previous = station
		min_width = minf(min_width, float(frame["width_m"]))
		max_width = maxf(max_width, float(frame["width_m"]))
		max_bank = maxf(max_bank, absf(float(frame["bank_deg"])))
		min_up_y = minf(min_up_y, float((frame["up"] as Vector3).y))
	c.check(monotonic, "frame stations are strictly increasing")
	c.check(min_width >= 9.0, "frame widths stay within the authored design band")
	c.check(max_width <= 20.0, "frame widths stay within the authored design band")
	c.check(max_bank <= 12.0, "frame bank stays within the design target")
	c.check(min_up_y > 0.0, "frame up vectors never point downward")
	c.measure("seam", seam)
	c.measure("min_width_m", min_width)
	c.measure("max_width_m", max_width)
	c.measure("max_abs_bank_deg", max_bank)
	c.measure("min_up_y", min_up_y)
	return c.result()


func _case_strip_bake() -> Dictionary:
	var c := Case.new()
	c.name = "strip_bake"
	if frame_table == null:
		c.check(false, "frame table is available")
		return c.result()
	var strip_bake := _build_bake(c, frame_table)
	if strip_bake == null:
		return c.result()
	bake = strip_bake
	c.equal(strip_bake.schema, RoadStripBaker.RESULT_SCHEMA, "bake schema")
	c.equal(strip_bake.course_id, frame_table.course_id, "bake course id")
	c.equal(strip_bake.revision, frame_table.revision, "bake revision")
	c.check(strip_bake.closed, "bake is closed")
	c.equal(strip_bake.source_frame_count, frame_table.frame_count, "closed bake source frame count")
	c.equal(strip_bake.segment_count, frame_table.frame_count - 1, "closed bake unique segment count")
	c.check(strip_bake.chunk_count >= 1, "bake has chunks")
	c.check(strip_bake.triangle_count() == strip_bake.segment_count * 2, "bake visual triangle count")
	c.check(strip_bake.shared_boundary_count == strip_bake.chunk_count, "closed bake shared boundary count")
	var expected_chunks := ceili(float(strip_bake.segment_count) / float(BAKE_MAX_SEGMENTS_PER_CHUNK))
	c.equal(strip_bake.chunk_count, expected_chunks, "bake chunk count partitions the segments")
	var collision_extra := 0
	for chunk_object in strip_bake.chunks:
		var chunk: RoadStripBaker.Chunk = chunk_object
		collision_extra += chunk.collision_triangle_count() - chunk.triangle_count()
	c.check(collision_extra >= 0, "collision soup repeats the visual triangles and may add slivers")
	c.measure("chunk_count", strip_bake.chunk_count)
	c.measure("segment_count", strip_bake.segment_count)
	c.measure("triangle_count", strip_bake.triangle_count())
	c.measure("shared_boundary_count", strip_bake.shared_boundary_count)
	c.measure("collision_extra_triangles", collision_extra)
	return c.result()


func _case_course_progress() -> Dictionary:
	var c := Case.new()
	c.name = "course_progress"
	if frame_table == null:
		c.check(false, "frame table is available")
		return c.result()
	var course_progress := _build_progress(c, frame_table)
	if course_progress == null:
		return c.result()
	progress = course_progress
	c.equal(course_progress.schema, CourseProgress.RESULT_SCHEMA, "progress schema")
	c.equal(course_progress.frame_table_schema, RoadTransportFrame.RESULT_SCHEMA, "progress frame table schema")
	c.check(course_progress.closed, "progress is closed")
	c.equal(course_progress.wrap_count, 1, "closed table wraps exactly once")
	c.close(course_progress.lap_length_m, arc_table.total_length_m, STATION_TOLERANCE_M, "progress lap length")
	c.equal(course_progress.progress_sample_count, frame_table.frame_count, "one progress sample per frame")
	var expected_gates := int(floor(arc_table.total_length_m / GATE_SPACING_M)) + 2
	if fmod(arc_table.total_length_m, GATE_SPACING_M) <= STATION_TOLERANCE_M:
		expected_gates = int(arc_table.total_length_m / GATE_SPACING_M) + 1
	c.check(
		course_progress.gate_count == expected_gates,
		"generated gate count is the start line, every 100 m and the course end"
	)
	c.equal(course_progress.sector_count, SECTOR_COUNT, "sector count")
	c.check(course_progress.reset_anchor_count >= 40, "reset anchors cover the lap")
	var gates := course_progress.gates
	c.check(gates.size() >= 2, "at least start and finish gates")
	if gates.size() >= 2:
		c.close(float(gates[0].station_s), 0.0, STATION_TOLERANCE_M, "first gate is the start line")
		c.close(float(gates[gates.size() - 1].station_s), arc_table.total_length_m, STATION_TOLERANCE_M, "last gate is the course end")
		var max_gap := 0.0
		for index in range(1, gates.size()):
			max_gap = maxf(max_gap, float(gates[index].station_s - gates[index - 1].station_s))
		c.check(max_gap <= GATE_SPACING_M + STATION_TOLERANCE_M, "gate spacing respects the 100 m rule")
		c.measure("max_gate_gap_m", max_gap)
	var sectors := course_progress.sectors
	var expected_sector_length := arc_table.total_length_m / float(SECTOR_COUNT)
	var sector_lengths: Array = []
	for sector_object in sectors:
		sector_lengths.append(float(sector_object.length_m))
		c.close(
			float(sector_object.length_m),
			expected_sector_length,
			1.0e-3,
			"sector %d length" % int(sector_object.sector_index)
		)
	c.measure("sector_lengths_m", sector_lengths)
	c.measure("sector_boundaries", course_progress.sector_boundaries)
	var anchors := course_progress.reset_anchors
	var min_clearance := INF
	for anchor_object in anchors:
		min_clearance = minf(min_clearance, float(anchor_object.edge_clearance_m))
		c.check(absf(float(anchor_object.lateral_m)) <= 1.0e-6, "anchor %d is on the centreline" % int(anchor_object.anchor_index))
		c.check(anchor_object.recovery_direction == "backward", "anchor %d reports backward recovery" % int(anchor_object.anchor_index))
	c.check(min_clearance >= CourseProgress.MIN_ANCHOR_EDGE_CLEARANCE_M, "anchors carry the documented edge clearance")
	c.measure("min_anchor_edge_clearance_m", min_clearance)
	var grid := course_progress.start_grid
	c.equal(grid.slot_count, GRID_COLUMNS * GRID_ROWS, "start grid slot count")
	c.equal(grid.columns, GRID_COLUMNS, "start grid columns")
	c.equal(grid.rows, GRID_ROWS, "start grid rows")
	var grid_line := float(grid.grid_line_station_s)
	var grid_line_ok := absf(grid_line) <= STATION_TOLERANCE_M \
		or absf(grid_line - arc_table.total_length_m) <= STATION_TOLERANCE_M
	c.check(grid_line_ok, "start grid line is the seam at station 0 / total length")
	var all_on_table := true
	for slot_object in grid.slots:
		if not bool(slot_object.on_table):
			all_on_table = false
	c.check(all_on_table, "every start-grid slot is on the table")
	c.measure("start_grid_slots", grid.slots.map(func(slot): return {
		"slot_index": slot.slot_index,
		"row": slot.row,
		"column": slot.column,
			"station_s": slot.station_s,
		"lateral_m": slot.lateral_m,
		}))
	return c.result()


func _case_course_validation() -> Dictionary:
	var c := Case.new()
	c.name = "course_validation"
	if frame_table == null or bake == null:
		c.check(false, "frame table and bake are available")
		return c.result()
	var course_validation := _build_validation(c, frame_table, bake)
	if course_validation == null:
		return c.result()
	validation = course_validation
	c.equal(course_validation.schema, CourseValidator.RESULT_SCHEMA, "validation schema")
	c.equal(course_validation.frame_table_schema, RoadTransportFrame.RESULT_SCHEMA, "validation frame table schema")
	c.equal(course_validation.bake_schema, RoadStripBaker.RESULT_SCHEMA, "validation bake schema")
	c.equal(course_validation.course_id, frame_table.course_id, "validation course id")
	c.equal(course_validation.revision, frame_table.revision, "validation revision")
	c.check(course_validation.closed, "validation is closed")
	c.equal(course_validation.table_frame_count, frame_table.frame_count, "validation frame count")
	c.equal(course_validation.bake_chunk_count, bake.chunk_count, "validation bake chunk count")
	c.equal(course_validation.bake_segment_count, bake.segment_count, "validation bake segment count")
	c.equal(course_validation.gate_count, progress.gate_count, "validation gate count")
	c.equal(course_validation.sector_count, progress.sector_count, "validation sector count")
	c.equal(course_validation.anchor_count, progress.reset_anchor_count, "validation anchor count")
	for contract_id in course_validation.contract_ids:
		var contract := course_validation.contract(contract_id)
		c.check(contract.passed, "contract '%s' passes" % contract_id)
		if not contract.passed:
			for finding in contract.findings:
				c.check(false, "contract '%s' finding '%s': %s" % [contract_id, finding.code, finding.detail])
	c.check(course_validation.findings.is_empty(), "validation reports no aggregated findings")
	c.check(course_validation.unchecked.size() > 0, "validation reports its unchecked contracts explicitly")
	c.measure("contracts", course_validation.summary()["contracts"])
	c.measure("findings", course_validation.findings)
	c.measure("unchecked", course_validation.unchecked)
	return c.result()


func _case_route_features() -> Dictionary:
	var c := Case.new()
	c.name = "route_features"
	if frame_table == null or source_document == null:
		c.check(false, "frame table and source document are available")
		return c.result()
	var frames := frame_table.frames
	var curvatures := _frame_curvatures(frames)
	# Group frame indices by section id, preserving table order.
	var section_ranges := {}
	var order: Array = []
	for index in range(frames.size()):
		var section_id := str((frames[index] as Dictionary)["section_id"])
		if not section_ranges.has(section_id):
			section_ranges[section_id] = {"first": index, "last": index, "max_curvature": 0.0}
			order.append(section_id)
		var record: Dictionary = section_ranges[section_id]
		record["last"] = index
		record["max_curvature"] = maxf(float(record["max_curvature"]), absf(curvatures[index]))
	var sections := source_document.sections
	var tag_by_section := {}
	for section_object in sections:
		tag_by_section[str(section_object.section_id)] = section_object.feature_tags
	var broad_sweepers: Array = []
	var tight_medium: Array = []
	var landmark_zones := {}
	var acceleration_straight := {}
	var compression_sections: Array = []
	for section_id in order:
		var record: Dictionary = section_ranges[section_id]
		var tags: Array = tag_by_section.get(section_id, [])
		var radius := INF if float(record["max_curvature"]) <= 1.0e-9 else 1.0 / float(record["max_curvature"])
		var start_s := float((frames[int(record["first"])] as Dictionary)["s"])
		var end_s := float((frames[int(record["last"])] as Dictionary)["s"])
		var length := end_s - start_s
		for tag in tags:
			var tag_text := str(tag)
			if tag_text.begins_with("landmark_"):
				if not landmark_zones.has(tag_text):
					landmark_zones[tag_text] = []
				landmark_zones[tag_text].append({
					"section_id": section_id,
					"start_s": start_s,
					"end_s": end_s,
				})
			if tag_text == "compression":
				compression_sections.append(section_id)
		if "broad_sweeper" in tags:
			broad_sweepers.append({"section_id": section_id, "min_radius_m": radius, "length_m": length})
			c.check(radius >= 80.0, "broad sweeper '%s' has a measured radius of at least 80 m" % section_id)
		if "tight_corner" in tags or "medium_corner" in tags:
			tight_medium.append({"section_id": section_id, "min_radius_m": radius, "length_m": length})
			c.check(radius >= 20.0, "tight/medium corner '%s' keeps a measured radius of at least 20 m" % section_id)
			c.check(radius < 80.0, "tight/medium corner '%s' is not a broad sweeper" % section_id)
		if "acceleration_straight" in tags:
			acceleration_straight = {"section_id": section_id, "length_m": length}
			var max_grade := 0.0
			for index in range(int(record["first"]), int(record["last"]) + 1):
				max_grade = maxf(max_grade, absf(float((frames[index] as Dictionary)["grade_dy_ds"])))
			c.check(length >= 400.0, "acceleration straight is at least 400 m")
			c.check(max_grade <= 0.01, "acceleration straight is flat")
	c.check(broad_sweepers.size() >= 2, "route has at least two broad sweepers")
	c.check(tight_medium.size() >= 4, "route has at least two tight/medium turning sequences")
	for required in ["landmark_beach_marina", "landmark_aircraft_crossing", "landmark_cliff_tunnel"]:
		c.check(landmark_zones.has(required), "landmark zone '%s' is present" % required)
		if landmark_zones.has(required):
			var total := 0.0
			for zone in landmark_zones[required]:
				total += float(zone["end_s"]) - float(zone["start_s"])
			c.check(total > 0.0, "landmark zone '%s' covers route distance" % required)
	c.check(not acceleration_straight.is_empty(), "acceleration straight is present")
	c.check(compression_sections.size() >= 1, "a compression or crest section is present")

	# Width transitions across the authored knots.
	var knots := source_document.knots
	var width_transitions := 0
	for index in range(knots.size()):
		var current: RoadSourceDocument.Knot = knots[index]
		var next: RoadSourceDocument.Knot = knots[(index + 1) % knots.size()]
		if absf(next.width_m - current.width_m) >= 2.0:
			width_transitions += 1
	c.check(width_transitions >= 2, "route has at least two meaningful width transitions")

	# Grade profile: sustained climb/descent and a crest.
	var max_grade := -INF
	var min_grade := INF
	var max_grade_station := 0.0
	var min_grade_station := 0.0
	for index in range(frames.size()):
		var grade := float((frames[index] as Dictionary)["grade_dy_ds"])
		if grade > max_grade:
			max_grade = grade
			max_grade_station = float((frames[index] as Dictionary)["s"])
		if grade < min_grade:
			min_grade = grade
			min_grade_station = float((frames[index] as Dictionary)["s"])
	c.check(max_grade >= 0.04, "route has a sustained climb of at least 4 percent")
	c.check(min_grade <= -0.03, "route has a sustained descent of at least 3 percent")
	c.check(max_grade <= 0.12, "maximum grade stays within the 12 percent design target")
	c.check(absf(min_grade) <= 0.12, "minimum grade stays within the 12 percent design target")
	var climb_run := _longest_grade_run(frames, 0.03, true)
	var descent_run := _longest_grade_run(frames, -0.02, false)
	c.check(climb_run >= 200.0, "climb is sustained over at least 200 m")
	c.check(descent_run >= 200.0, "descent is sustained over at least 200 m")
	var crest_found := false
	for index in range(1, frames.size()):
		var previous_grade := float((frames[index - 1] as Dictionary)["grade_dy_ds"])
		var grade := float((frames[index] as Dictionary)["grade_dy_ds"])
		if previous_grade > 0.0 and grade < 0.0:
			crest_found = true
			break
	c.check(crest_found, "route has a crest where the grade changes sign")
	c.measure("broad_sweepers", broad_sweepers)
	c.measure("tight_medium_corners", tight_medium)
	c.measure("landmark_zones", landmark_zones)
	c.measure("acceleration_straight", acceleration_straight)
	c.measure("width_transition_count", width_transitions)
	c.measure("max_grade", max_grade)
	c.measure("max_grade_station_s", max_grade_station)
	c.measure("min_grade", min_grade)
	c.measure("min_grade_station_s", min_grade_station)
	c.measure("climb_run_m", climb_run)
	c.measure("descent_run_m", descent_run)
	c.measure("crest_found", crest_found)
	return c.result()


func _case_lap_band_estimate() -> Dictionary:
	var c := Case.new()
	c.name = "lap_band_estimate"
	if frame_table == null:
		c.check(false, "frame table is available")
		return c.result()
	var frames := frame_table.frames
	var total := frame_table.total_length_m
	var physical_lower_bound := total / STOCK_TOP_SPEED_M_S
	var conservative := _estimate_lap_time(frames, STOCK_LATENT_CONSERVATIVE_M_S2)
	var aggressive := _estimate_lap_time(frames, STOCK_LATENT_AGGRESSIVE_M_S2)
	c.check(conservative > physical_lower_bound, "conservative estimate beats the physical lower bound")
	c.check(aggressive > physical_lower_bound, "aggressive estimate beats the physical lower bound")
	c.check(aggressive <= conservative, "aggressive estimate is not slower than the conservative estimate")
	c.check(conservative < 180.0, "conservative estimate stays inside a plausible arcade lap band")
	c.check(aggressive > 45.0, "aggressive estimate stays above a plausible arcade floor")
	c.measure("physical_lower_bound_s", physical_lower_bound)
	c.measure("conservative_s", conservative)
	c.measure("aggressive_s", aggressive)
	c.measure("band_s", [aggressive, conservative])
	c.measure(
		"assumptions",
		{
			"top_speed_m_s": STOCK_TOP_SPEED_M_S,
			"braking_m_s2": STOCK_BRAKING_M_S2,
			"lateral_conservative_m_s2": STOCK_LATENT_CONSERVATIVE_M_S2,
			"lateral_aggressive_m_s2": STOCK_LATENT_AGGRESSIVE_M_S2,
			"note": "curvature-limited point-mass estimate with the provisional stock acceleration curve; not a measured CalibrationDriver reference",
		}
	)
	return c.result()


func _case_overpass_fixture() -> Dictionary:
	var c := Case.new()
	c.name = "overpass_fixture"
	if frame_table == null or validation == null:
		c.check(false, "frame table and validation are available")
		return c.result()
	var fixture := _load_json(OVERPASS_FIXTURE_PATH)
	if fixture.is_empty():
		c.check(false, "overpass fixture loads: " + OVERPASS_FIXTURE_PATH)
		return c.result()
	c.equal(String(fixture.get("schema", "")), OVERPASS_FIXTURE_SCHEMA, "overpass fixture schema")
	c.equal(String(fixture.get("course_id", "")), source_dictionary.get("course_id", ""), "overpass fixture course id")
	var car_envelope: Dictionary = fixture.get("car_envelope_m", {})
	var car_height := float(car_envelope.get("height", 0.0))
	var margin := float(fixture.get("clearance_margin_m", 0.0))
	c.check(car_height > 0.0, "overpass fixture car height is positive")
	c.check(margin >= 0.0, "overpass fixture clearance margin is non-negative")

	# The pure validator can only report the frame up-vector/envelope sanity and
	# must explicitly leave scene overhead obstructions unchecked.  Prove that
	# limitation is reported rather than silently claimed.
	var overhead: CourseValidator.ContractResult = validation.contract(
		CourseValidator.CONTRACT_OVERHEAD_CLEARANCE
	)
	c.check(overhead != null and overhead.passed, "validator overhead contract passes the frame sanity checks")
	var unchecked_text := " ".join(validation.unchecked)
	c.check(unchecked_text.contains("overhead_obstructions"), "validator reports overhead obstructions as unchecked")
	c.check(unchecked_text.contains("scene geometry"), "validator states the scene-geometry limitation")

	var spans: Array = fixture.get("spans", [])
	c.check(spans.size() >= 1, "overpass fixture carries at least one span")
	var span_reports: Array = []
	for span in spans:
		var span_dict: Dictionary = span
		var span_id := String(span_dict.get("span_id", ""))
		var station := float(span_dict.get("station_s", NAN))
		var soffit := float(span_dict.get("soffit_height_above_road_m", NAN))
		var deck_width := float(span_dict.get("deck_width_m", NAN))
		var expected_clearance := float(span_dict.get("expected_clearance_m", NAN))
		var expected_pass := bool(span_dict.get("expected_pass", false))
		var label := "overpass " + span_id
		c.check(is_finite(station) and station >= 0.0 and station <= frame_table.total_length_m, label + " station lies on the route")
		c.check(is_finite(soffit) and soffit > 0.0, label + " soffit height is positive")
		c.check(is_finite(deck_width) and deck_width > 0.0, label + " deck width is positive")
		if not (is_finite(station) and is_finite(soffit) and is_finite(deck_width)):
			continue
		var road_width := _frame_width_at_station(frame_table, station)
		c.check(is_finite(road_width) and road_width > 0.0, label + " road width is measurable")
		if not is_finite(road_width):
			continue
		c.check(deck_width >= road_width, label + " deck spans the road width")
		var clearance := soffit - car_height - margin
		c.close(clearance, expected_clearance, 1.0e-6, label + " clearance matches the fixture")
		c.check((clearance >= 0.0) == expected_pass, label + " pass/fail matches the fixture")
		span_reports.append({
			"span_id": span_id,
			"station_s": station,
			"road_width_m": road_width,
			"deck_width_m": deck_width,
			"soffit_height_above_road_m": soffit,
			"car_height_m": car_height,
			"clearance_margin_m": margin,
			"clearance_m": clearance,
			"pass": clearance >= 0.0,
		})
		c.measure("overpass_" + span_id + "_clearance_m", clearance)
		c.measure("overpass_" + span_id + "_pass", clearance >= 0.0)
	c.measure("overpass_spans", span_reports)
	c.measure("validator_overhead_unchecked_reported", unchecked_text.contains("overhead_obstructions"))
	return c.result()


func _case_blocked_anchor_fixture() -> Dictionary:
	var c := Case.new()
	c.name = "blocked_anchor_fixture"
	if progress == null or frame_table == null or validation == null:
		c.check(false, "progress, frame table and validation are available")
		return c.result()
	var fixture := _load_json(BLOCKED_ANCHOR_FIXTURE_PATH)
	if fixture.is_empty():
		c.check(false, "blocked-anchor fixture loads: " + BLOCKED_ANCHOR_FIXTURE_PATH)
		return c.result()
	c.equal(String(fixture.get("schema", "")), BLOCKED_ANCHOR_FIXTURE_SCHEMA, "blocked-anchor fixture schema")
	c.equal(String(fixture.get("course_id", "")), source_dictionary.get("course_id", ""), "blocked-anchor fixture course id")
	var anchors := progress.reset_anchors
	var anchor_index := int(fixture.get("anchor_index", -1))
	c.check(anchor_index >= 0 and anchor_index < anchors.size(), "fixture anchor index selects a committed reset anchor")
	if anchor_index < 0 or anchor_index >= anchors.size():
		return c.result()
	var anchor: CourseProgress.ResetAnchor = anchors[anchor_index]
	c.close(float(anchor.lateral_m), 0.0, 1.0e-6, "anchor is on the centreline")
	c.equal(anchor.recovery_direction, "backward", "anchor recovery direction is backward")
	c.check(float(anchor.edge_clearance_m) >= CourseProgress.MIN_ANCHOR_EDGE_CLEARANCE_M, "anchor carries the documented edge clearance")

	var anchor_envelope: Dictionary = fixture.get("anchor_car_envelope_m", {})
	var anchor_length := float(anchor_envelope.get("length", 0.0))
	var anchor_width := float(anchor_envelope.get("width", 0.0))
	c.check(anchor_length > 0.0 and anchor_width > 0.0, "anchor recovery envelope is positive")
	var proxy: Dictionary = fixture.get("proxy_car", {})
	var proxy_envelope: Dictionary = proxy.get("envelope_m", {})
	var proxy_length := float(proxy_envelope.get("length", 0.0))
	var proxy_width := float(proxy_envelope.get("width", 0.0))
	c.check(proxy_length > 0.0 and proxy_width > 0.0, "proxy car envelope is positive")

	var anchor_center := AdapterScript.world_vector_to_road(anchor.position)
	var anchor_forward3: Vector3 = anchor.forward
	var anchor_forward := Vector2(anchor_forward3.x, -anchor_forward3.z)
	if anchor_forward.length_squared() < 1.0e-12:
		c.check(false, "anchor forward is measurable")
		return c.result()
	anchor_forward = anchor_forward.normalized()

	# The pure validator checks static anchor placement only; runtime occupancy
	# must be reported as unchecked rather than silently passed.
	var anchor_contract: CourseValidator.ContractResult = validation.contract(
		CourseValidator.CONTRACT_RESET_ANCHORS
	)
	c.check(anchor_contract != null and anchor_contract.passed, "validator reset-anchor contract passes the static placement")
	var unchecked_text := " ".join(validation.unchecked)
	c.check(unchecked_text.contains("runtime_reset_anchor_occupancy"), "validator reports runtime anchor occupancy as unchecked")
	c.check(unchecked_text.contains("live static and car occupancy"), "validator states the live-occupancy limitation")

	var cases: Array = fixture.get("cases", [])
	c.check(cases.size() >= 1, "blocked-anchor fixture carries at least one proxy case")
	var case_reports: Array = []
	for proxy_case in cases:
		var case_dict: Dictionary = proxy_case
		var label := String(case_dict.get("label", ""))
		var lateral := float(case_dict.get("lateral_offset_m", 0.0))
		var longitudinal := float(case_dict.get("longitudinal_offset_m", 0.0))
		var heading_offset := deg_to_rad(float(case_dict.get("heading_offset_deg", 0.0)))
		var expected_blocked := bool(case_dict.get("expected_blocked", false))
		var right := Vector2(anchor_forward.y, -anchor_forward.x)
		var proxy_center := anchor_center + right * lateral + anchor_forward * longitudinal
		var proxy_heading := anchor_forward.rotated(heading_offset)
		var blocked := _oriented_rects_overlap(
			anchor_center, anchor_forward, anchor_length, anchor_width,
			proxy_center, proxy_heading, proxy_length, proxy_width
		)
		c.equal(blocked, expected_blocked, "anchor '" + label + "' occupancy matches the fixture")
		case_reports.append({
			"label": label,
			"lateral_offset_m": lateral,
			"longitudinal_offset_m": longitudinal,
			"heading_offset_deg": rad_to_deg(heading_offset),
			"blocked": blocked,
			"expected_blocked": expected_blocked,
		})
		c.measure("anchor_" + label + "_blocked", blocked)
		c.measure("anchor_" + label + "_expected_blocked", expected_blocked)
		c.measure("anchor_station_s", float(anchor.station_s))
		c.measure("anchor_id", String(anchor.anchor_id))
		c.measure("anchor_cases", case_reports)
	c.measure("validator_anchor_occupancy_unchecked_reported", unchecked_text.contains("runtime_reset_anchor_occupancy"))
	return c.result()


func _case_determinism_and_copy_safety() -> Dictionary:
	var c := Case.new()
	c.name = "determinism_and_copy_safety"
	if source_document == null:
		c.check(false, "source document is available")
		return c.result()
	var first_table := _build_arc_table(c, source_document)
	if first_table == null:
		return c.result()
	var second_table := _build_arc_table(c, source_document)
	if second_table == null:
		return c.result()
	var first_summary := JSON.stringify(first_table.summary())
	var second_summary := JSON.stringify(second_table.summary())
	c.equal(first_summary, second_summary, "repeated arc tables serialize identically")
	var first_frames := _build_frame_table(c, first_table)
	var second_frames := _build_frame_table(c, second_table)
	if first_frames == null or second_frames == null:
		return c.result()
	c.equal(
		JSON.stringify(first_frames.summary()),
		JSON.stringify(second_frames.summary()),
		"repeated frame tables serialize identically"
	)
	var first_bake := _build_bake(c, first_frames)
	var second_bake := _build_bake(c, second_frames)
	if first_bake == null or second_bake == null:
		return c.result()
	c.equal(
		JSON.stringify(first_bake.summary()),
		JSON.stringify(second_bake.summary()),
		"repeated bakes serialize identically"
	)
	# Copy safety: mutating a returned sample copy must not change the table.
	var samples_copy: Array = first_table.samples
	if samples_copy.size() > 0:
		samples_copy[0]["s"] = -1.0
		c.close(float(first_table.samples[0]["s"]), 0.0, STATION_TOLERANCE_M, "sample copy cannot rewrite the stored table")
	else:
		c.check(false, "arc table exposed no samples to copy-check")
	return c.result()


# --- Measurement helpers ------------------------------------------------------


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


func _frame_width_at_station(table: RoadTransportFrame.FrameTable, station: float) -> float:
	var frames := table.frames
	if frames.is_empty():
		return NAN
	for index in range(frames.size() - 1):
		var low: Dictionary = frames[index]
		var high: Dictionary = frames[index + 1]
		var low_s := float(low["s"])
		var high_s := float(high["s"])
		if station >= low_s and station <= high_s:
			var blend := 0.0 if high_s <= low_s else (station - low_s) / (high_s - low_s)
			return lerpf(float(low["width_m"]), float(high["width_m"]), blend)
	return float((frames[frames.size() - 1] as Dictionary)["width_m"])


static func _rect_corners(
	center: Vector2, forward: Vector2, length: float, width: float
) -> Array:
	var right := Vector2(forward.y, -forward.x)
	var half_length := length * 0.5
	var half_width := width * 0.5
	return [
		center + forward * half_length + right * half_width,
		center + forward * half_length - right * half_width,
		center - forward * half_length - right * half_width,
		center - forward * half_length + right * half_width,
	]


static func _project_rect(corners: Array, axis: Vector2) -> Array:
	var minimum := INF
	var maximum := -INF
	for corner in corners:
		var projection: float = (corner as Vector2).dot(axis)
		minimum = minf(minimum, projection)
		maximum = maxf(maximum, projection)
	return [minimum, maximum]


## Separating-axis overlap test for two oriented rectangles in the road plane.
## `forward` must be a unit vector; the rectangle's length runs along it.
static func _oriented_rects_overlap(
	p_center: Vector2, p_forward: Vector2, p_length: float, p_width: float,
	q_center: Vector2, q_forward: Vector2, q_length: float, q_width: float
) -> bool:
	var p_corners := _rect_corners(p_center, p_forward, p_length, p_width)
	var q_corners := _rect_corners(q_center, q_forward, q_length, q_width)
	var p_right := Vector2(p_forward.y, -p_forward.x)
	var q_right := Vector2(q_forward.y, -q_forward.x)
	for axis in [p_forward, p_right, q_forward, q_right]:
		var p_projection := _project_rect(p_corners, axis)
		var q_projection := _project_rect(q_corners, axis)
		if p_projection[1] < q_projection[0] or q_projection[1] < p_projection[0]:
			return false
	return true


func _frame_curvatures(frames: Array) -> Array:
	## Signed horizontal yaw curvature per frame, using a symmetric window.
	var count := frames.size()
	var unique := count - 1  # the seam pair duplicates the closure row
	if unique < 5:
		return []
	var window := 2
	var curvatures: Array = []
	for index in range(count):
		var unique_index := index % unique
		var before := (unique_index - window + unique) % unique
		var after := (unique_index + window) % unique
		var first: Vector3 = frames[before]["forward"]
		var last: Vector3 = frames[after]["forward"]
		var first_flat := Vector3(first.x, 0.0, first.z).normalized()
		var last_flat := Vector3(last.x, 0.0, last.z).normalized()
		var angle := first_flat.angle_to(last_flat)
		var station_before := _unique_station(frames, before, unique)
		var station_after := _unique_station(frames, after, unique)
		var distance := station_after - station_before
		if distance <= 0.0:
			distance += frame_table.total_length_m
		curvatures.append(angle / maxf(distance, 1.0e-6))
	return curvatures


func _unique_station(frames: Array, unique_index: int, unique_count: int) -> float:
	if unique_index < unique_count:
		return float((frames[unique_index] as Dictionary)["s"])
	return float((frames[unique_index % unique_count] as Dictionary)["s"])


func _longest_grade_run(frames: Array, threshold: float, positive: bool) -> float:
	var longest := 0.0
	var run_start := 0.0
	var in_run := false
	for index in range(frames.size()):
		var grade := float((frames[index] as Dictionary)["grade_dy_ds"])
		var qualifies := grade >= threshold if positive else grade <= threshold
		var station := float((frames[index] as Dictionary)["s"])
		if qualifies:
			if not in_run:
				run_start = station
				in_run = true
			longest = maxf(longest, station - run_start)
		else:
			in_run = false
	return longest


func _acceleration_at_speed(speed: float) -> float:
	if speed <= 0.0:
		return float(STOCK_ACCELERATION_CURVE[0]["acceleration_m_s2"])
	if speed < 20.0:
		var t := speed / 20.0
		return lerpf(8.0, 5.5, t)
	if speed < 50.0:
		var t := (speed - 20.0) / 30.0
		return lerpf(5.5, 2.0, t)
	var t := (speed - 50.0) / (STOCK_TOP_SPEED_M_S - 50.0)
	return maxf(0.0, 2.0 * (1.0 - t))


func _estimate_lap_time(frames: Array, lateral_acceleration: float) -> float:
	## Deterministic point-mass estimate: curvature-limited corner speeds,
	## forward acceleration and backward braking passes, then trapezoid time.
	var count := frames.size()
	var unique := count - 1
	if unique < 2:
		return INF
	var stations: Array = []
	var grades: Array = []
	for index in range(unique):
		stations.append(float((frames[index] as Dictionary)["s"]))
		grades.append(float((frames[index] as Dictionary)["grade_dy_ds"]))
	var total := frame_table.total_length_m
	var segment_lengths: Array = []
	for index in range(unique):
		var next_station := float((frames[(index + 1) % count] as Dictionary)["s"])
		if index == unique - 1:
			next_station = total
		segment_lengths.append(next_station - stations[index])
	var curvatures := _frame_curvatures(frames)
	var corner_speed: Array = []
	for index in range(unique):
		var curvature := absf(curvatures[index])
		var limit := STOCK_TOP_SPEED_M_S
		if curvature > 1.0e-6:
			limit = minf(limit, sqrt(lateral_acceleration / curvature))
		corner_speed.append(limit)
	var speed: Array = corner_speed.duplicate()
	for iteration in range(8):
		# Forward pass: acceleration limit.
		for index in range(unique):
			var next := (index + 1) % unique
			var distance := float(segment_lengths[index])
			var grade := 0.5 * (float(grades[index]) + float(grades[next]))
			var acceleration := maxf(0.5, _acceleration_at_speed(float(speed[index])) - STOCK_GRAVITY_M_S2 * grade)
			var allowed := sqrt(float(speed[index]) * float(speed[index]) + 2.0 * acceleration * distance)
			if allowed < float(speed[next]):
				speed[next] = allowed
		# Backward pass: braking limit.
		for index in range(unique - 1, -1, -1):
			var next := (index + 1) % unique
			var distance := float(segment_lengths[index])
			var grade := 0.5 * (float(grades[index]) + float(grades[next]))
			var braking := maxf(0.5, STOCK_BRAKING_M_S2 + STOCK_GRAVITY_M_S2 * grade)
			var allowed := sqrt(float(speed[next]) * float(speed[next]) + 2.0 * braking * distance)
			if allowed < float(speed[index]):
				speed[index] = allowed
		# Corner limit is absolute.
		for index in range(unique):
			speed[index] = minf(float(speed[index]), float(corner_speed[index]))
	var time := 0.0
	for index in range(unique):
		var next := (index + 1) % unique
		var distance := float(segment_lengths[index])
		var mean_speed := 0.5 * (float(speed[index]) + float(speed[next]))
		if mean_speed > 1.0e-6:
			time += distance / mean_speed
	return time


# --- Summary helpers ----------------------------------------------------------


func _metadata_summary() -> Dictionary:
	## Group the authored section feature tags into the route-metadata
	## categories the design asks track sources to carry: the three landmark
	## zones, start grid, gates, recovery, racing line, speed and scenery.
	if source_document == null:
		return {}
	var out := {
		"landmarks": {},
		"start_grid": [],
		"gates": [],
		"recovery": [],
	"line": [],
	"speed": [],
		"scenery": {},
	}
	for section_object in source_document.sections:
		var section_id := str(section_object.section_id)
		for tag in section_object.feature_tags:
			var tag_text := str(tag)
			if tag_text.begins_with("landmark_"):
				if not out["landmarks"].has(tag_text):
					out["landmarks"][tag_text] = []
				out["landmarks"][tag_text].append(section_id)
			elif tag_text == "start_grid":
				out["start_grid"].append(section_id)
			elif tag_text == "gate_start" or tag_text == "gate_finish":
				out["gates"].append(section_id)
			elif tag_text == "recovery":
				out["recovery"].append(section_id)
			elif tag_text == "racing_line":
				out["line"].append(section_id)
			elif tag_text.begins_with("speed_"):
				out["speed"].append(section_id)
			elif tag_text.begins_with("scenery_"):
				if not out["scenery"].has(tag_text):
					out["scenery"][tag_text] = []
				out["scenery"][tag_text].append(section_id)
	return out


func _feature_summary() -> Dictionary:
	if frame_table == null or source_document == null:
		return {}
	var frames := frame_table.frames
	var curvatures := _frame_curvatures(frames)
	var max_grade := -INF
	var min_grade := INF
	for index in range(frames.size()):
		var grade := float((frames[index] as Dictionary)["grade_dy_ds"])
		max_grade = maxf(max_grade, grade)
		min_grade = minf(min_grade, grade)
	var section_stats := {}
	for index in range(frames.size()):
		var section_id := str((frames[index] as Dictionary)["section_id"])
		if not section_stats.has(section_id):
			section_stats[section_id] = {"max_curvature": 0.0, "start_s": float((frames[index] as Dictionary)["s"])}
		var record: Dictionary = section_stats[section_id]
		record["max_curvature"] = maxf(float(record["max_curvature"]), absf(curvatures[index]))
		record["end_s"] = float((frames[index] as Dictionary)["s"])
	var min_radius_by_section := {}
	for section_id in section_stats:
		var record: Dictionary = section_stats[section_id]
		min_radius_by_section[section_id] = (
			INF if float(record["max_curvature"]) <= 1.0e-9 else 1.0 / float(record["max_curvature"])
		)
	return {
		"max_grade": max_grade,
		"min_grade": min_grade,
		"min_radius_by_section_m": min_radius_by_section,
		"section_station_ranges": section_stats,
	}


func _lap_band_summary() -> Dictionary:
	if frame_table == null:
		return {}
	var total := frame_table.total_length_m
	var conservative := _estimate_lap_time(frame_table.frames, STOCK_LATENT_CONSERVATIVE_M_S2)
	var aggressive := _estimate_lap_time(frame_table.frames, STOCK_LATENT_AGGRESSIVE_M_S2)
	return {
		"physical_lower_bound_s": total / STOCK_TOP_SPEED_M_S,
		"conservative_s": conservative,
		"aggressive_s": aggressive,
		"band_s": [aggressive, conservative],
		"note": "deterministic curvature-and-powertrain estimate, not a measured reference lap",
	}
