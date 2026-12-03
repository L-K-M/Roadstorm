extends RefCounted
## Checks for the course rhythm and tag contract (`CourseRhythmContract`).
##
## Exercises the pure component against the committed Riviera source, three
## deliberately broken fixtures (a straight tagged tight, a convex oval tagged
## as esses, a grid in a bend), the six catalog courses against the recorded
## expectations, refusals, option handling, purity, determinism and agreement
## with the `CourseProgress` start grid. It builds no scene, drives no car and
## claims no milestone acceptance.

const RoadSource := preload("res://src/course/road_source.gd")
const ArcSampler := preload("res://src/course/road_arc_sampler.gd")
const TransportFrame := preload("res://src/course/road_transport_frame.gd")
const ProgressBuilder := preload("res://src/course/course_progress.gd")
const RhythmContract := preload("res://src/course/course_rhythm_contract.gd")

const CATALOG_PATH := "res://content/courses/catalog.json"
const RIVIERA_PATH := "res://content/courses/riviera_run.json"
const EXPECTATIONS_PATH := "res://tools/course_rhythm_lab/expectations.json"
const EXPECTATIONS_SCHEMA := "roadstorm.course_rhythm_lab.expectations.v1"
const SUMMARY_SCHEMA := "roadstorm.course_rhythm_lab.summary.v1"

## Authored arcs from tools/riviera_lab/generate_riviera_run.py: section id,
## radius (m) and sweep (degrees, generator convention: positive = right).
## The measurement must recover them independently of the generator.
const RIVIERA_AUTHORED_ARCS := [
	["riviera.02_coast_sweeper_west", 130.0, 90.0],
	["riviera.04_village_right", 60.0, 45.0],
	["riviera.05_village_tight_left", 35.0, -90.0],
	["riviera.06_village_right_exit", 55.0, 45.0],
	["riviera.08_cliff_sweeper_south", 110.0, 90.0],
	["riviera.11_cliff_sweeper_north", 140.0, 90.0],
	["riviera.13_cliffside_left", 50.0, -60.0],
	["riviera.14_cliffside_tight_right", 32.0, 120.0],
	["riviera.15_cliffside_right_exit", 55.0, -60.0],
	["riviera.17_return_sweeper_north", 120.0, 90.0],
]
## A single cubic approximates a circular arc to within this radius fraction
## for the authored sweeps (worst case: the 120-degree cliffside hairpin).
const ARC_RADIUS_TOLERANCE_FRACTION := 0.03
## Signed turning telescopes over exact authored end tangents.
const TURN_TOLERANCE_DEG := 0.05

const OVAL_CORNER_RADIUS_M := 60.0
const QUARTER_CIRCLE_HANDLE := 0.5522847498307936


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
			failures.append("%s (got %.6f expected %.6f tol %.6f)" % [message, actual, expected, tolerance])

	func accepts(result: Dictionary, message: String) -> Dictionary:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append("%s: expected a report, got %s (%s)" % [
				message, str(result.get("code_name", "?")), str(result.get("error", "?")),
			])
			return {}
		return result["report"]

	func refuses(result: Dictionary, expected_code_name: String, message: String) -> void:
		checks += 1
		if bool(result.get("ok", true)):
			failures.append(message + ": expected a refusal, got a report")
			return
		checks += 1
		if str(result.get("code_name", "")) != expected_code_name:
			failures.append("%s: expected %s, got %s (%s)" % [
				message, expected_code_name, str(result.get("code_name", "")), str(result.get("error", "")),
			])
		checks += 1
		if result.get("report", "missing") != null:
			failures.append(message + ": a refusal must carry report:null")

	func to_dictionary() -> Dictionary:
		return {
			"name": name,
			"checks": checks,
			"failures": failures.duplicate(),
			"pass": failures.is_empty(),
			"measurements": measurements.duplicate(true),
		}


var _cases: Array = []


func run_all() -> Dictionary:
	var riviera_source := _load_source_dictionary(RIVIERA_PATH)
	var riviera_report := _evaluate_dictionary(riviera_source, {})

	_cases.append(_case_riviera_passes(riviera_report))
	_cases.append(_case_riviera_measurement(riviera_report))
	var straight := _case_straight_tagged_tight(riviera_source)
	_cases.append(straight["case"])
	var oval := _case_convex_oval_tagged_esses()
	_cases.append(oval["case"])
	var grid := _case_grid_in_bend(riviera_source)
	_cases.append(grid["case"])
	var six := _case_six_courses()
	_cases.append(six["case"])
	_cases.append(_case_determinism(six["reports"]))
	_cases.append(_case_refusals(riviera_source))
	_cases.append(_case_options(riviera_source))
	_cases.append(_case_purity())
	_cases.append(_case_grid_matches_course_progress(riviera_report))

	var total := 0
	var failed := 0
	var case_dicts: Array = []
	for item in _cases:
		var lab_case: Case = item
		total += lab_case.checks
		failed += lab_case.failures.size()
		case_dicts.append(lab_case.to_dictionary())
	var six_course_summary := summarize_courses(six["reports"])
	return {
		"schema": SUMMARY_SCHEMA,
		"contract_schema": RhythmContract.RESULT_SCHEMA,
		"threshold_revision": RhythmContract.THRESHOLD_REVISION,
		"checks": total,
		"checks_failed": failed,
		"pass": failed == 0,
		"cases": case_dicts,
		"six_course_summary": six_course_summary,
		"six_course_summary_sha256": _canonical_hash(six_course_summary),
		"six_course_reports_sha256": _canonical_hash(six["reports"]),
		"fixture_reports": {
			"straight_tagged_tight": straight["report"],
			"convex_oval_tagged_esses": oval["report"],
			"grid_in_bend": grid["report"],
		},
		"six_course_reports": six["reports"],
	}


# --- Cases --------------------------------------------------------------------


func _case_riviera_passes(p_report: Dictionary) -> Case:
	var lab_case := Case.new()
	lab_case.name = "riviera_passes"
	lab_case.check(not p_report.is_empty(), "Riviera evaluates to a report")
	if p_report.is_empty():
		return lab_case
	lab_case.equal(str(p_report["verdict"]), RhythmContract.VERDICT_PASS, "Riviera passes the rhythm contract")
	lab_case.equal(int(p_report["failure_count"]), 0, "Riviera has no failure findings")
	lab_case.equal(int(p_report["section_count"]), 18, "Riviera has 18 sections")
	var requirement_ids: Array = []
	for requirement in p_report["requirements"]:
		requirement_ids.append(str(requirement["id"]))
		lab_case.check(bool(requirement["met"]), "Riviera meets %s" % str(requirement["id"]))
		lab_case.check(
			int(requirement["verified_count"]) >= int(requirement["required"]),
			"Riviera %s verified count reaches the requirement" % str(requirement["id"])
		)
	var expected_ids: Array = []
	for requirement_id in RhythmContract.REQUIREMENT_IDS:
		expected_ids.append(requirement_id)
	lab_case.equal(requirement_ids, expected_ids, "every contract requirement is reported in order")
	for finding in p_report["findings"]:
		lab_case.equal(str(finding["severity"]), RhythmContract.SEVERITY_ADVISORY, "Riviera findings are advisory only")
		lab_case.check(
			RhythmContract.tag_class(str(finding["tag"])) in [RhythmContract.TAG_CLASS_PROFILE, RhythmContract.TAG_CLASS_DESCRIPTIVE],
			"Riviera advisory %s concerns a profile or descriptive tag" % str(finding["tag"])
		)
	var grid: Dictionary = p_report["grid"]
	lab_case.check(bool(grid["straight"]), "Riviera grid zone is straight")
	lab_case.check(float(grid["min_width_m"]) >= float(grid["required_width_m"]), "Riviera grid zone is wide enough")
	lab_case.check(not bool((p_report["plan_overview"] as Dictionary)["single_direction_loop"]), "Riviera alternates turn direction")
	var advisories: Array = []
	for finding in p_report["findings"]:
		advisories.append("%s:%s" % [str(finding["tag"]), ",".join(finding["section_ids"])])
	lab_case.measurements["advisories"] = advisories
	lab_case.measurements["requirements"] = _requirement_counts(p_report)
	return lab_case


func _case_riviera_measurement(p_report: Dictionary) -> Case:
	var lab_case := Case.new()
	lab_case.name = "riviera_measurement_matches_authored_arcs"
	if p_report.is_empty():
		lab_case.check(false, "Riviera report missing")
		return lab_case
	var sections := _sections_by_id(p_report)
	var rows: Array = []
	for arc in RIVIERA_AUTHORED_ARCS:
		var section_id := str(arc[0])
		var radius := float(arc[1])
		var sweep := float(arc[2])
		lab_case.check(sections.has(section_id), "Riviera has %s" % section_id)
		if not sections.has(section_id):
			continue
		var plan: Dictionary = (sections[section_id] as Dictionary)["plan"]
		lab_case.close(float(plan["min_radius_m"]), radius, radius * ARC_RADIUS_TOLERANCE_FRACTION, "%s minimum plan radius" % section_id)
		lab_case.close(float(plan["signed_turn_deg"]), -sweep, TURN_TOLERANCE_DEG, "%s signed turn (left positive)" % section_id)
		rows.append([section_id, plan["min_radius_m"], plan["signed_turn_deg"]])
	var straight: Dictionary = (sections["riviera.07_acceleration_straight"] as Dictionary)["plan"]
	lab_case.close(float(straight["signed_turn_deg"]), 0.0, TURN_TOLERANCE_DEG, "acceleration straight does not turn")
	lab_case.check(float(straight["longest_straight_m"]) >= 550.0, "acceleration straight measures its full 563.5 m as straight")
	var climb: Dictionary = (sections["riviera.09_cliff_climb"] as Dictionary)["profile"]
	lab_case.close(float(climb["net_rise_m"]), 30.0, 0.01, "cliff climb rises 30 m")
	var crest: Dictionary = (sections["riviera.10_cliff_crest"] as Dictionary)["profile"]
	var crest_curves: Array = crest["vertical_curves"]
	lab_case.check(not crest_curves.is_empty() and str(crest_curves[0]["kind"]) == RhythmContract.TAG_CREST, "cliff crest holds a crest")
	if not crest_curves.is_empty():
		lab_case.close(float(crest_curves[0]["grade_change_pct"]), -12.0, 0.6, "cliff crest grade falls about 12 points (+9% to -3%)")
	lab_case.measurements["arcs"] = rows
	return lab_case


func _case_straight_tagged_tight(p_riviera: Dictionary) -> Dictionary:
	var lab_case := Case.new()
	lab_case.name = "broken_fixture_straight_tagged_tight"
	var target := "riviera.09_cliff_climb"
	var source := _with_tag(p_riviera, target, RhythmContract.TAG_TIGHT_CORNER, true)
	var report := _evaluate_dictionary(source, {})
	lab_case.check(not report.is_empty(), "mutated Riviera evaluates")
	if report.is_empty():
		return {"case": lab_case, "report": {}}
	lab_case.equal(str(report["verdict"]), RhythmContract.VERDICT_FAIL, "a straight tagged tight fails the contract")
	var failures := _failures(report)
	lab_case.equal(failures.size(), 1, "the false tight tag is the only failure")
	if failures.size() == 1:
		var finding: Dictionary = failures[0]
		lab_case.equal(str(finding["code"]), RhythmContract.FINDING_PLAN_TAG_UNSUPPORTED, "finding code")
		lab_case.equal(str(finding["tag"]), RhythmContract.TAG_TIGHT_CORNER, "finding tag")
		lab_case.equal(finding["section_ids"], [target], "finding names the straight")
		lab_case.check(str(finding["hint"]).contains("47.5"), "hint states the tight radius bound")
		lab_case.measurements["hint"] = str(finding["hint"])
	for requirement in report["requirements"]:
		lab_case.check(bool(requirement["met"]), "requirement %s is unaffected" % str(requirement["id"]))
	return {"case": lab_case, "report": report}


func _case_convex_oval_tagged_esses() -> Dictionary:
	var lab_case := Case.new()
	lab_case.name = "broken_fixture_convex_oval_tagged_esses"
	var parsed := RoadSource.parse_document(convex_oval_source())
	lab_case.check(bool(parsed["ok"]), "convex oval fixture parses: %s" % str(parsed.get("error", "")))
	if not bool(parsed["ok"]):
		return {"case": lab_case, "report": {}}
	var report := lab_case.accepts(RhythmContract.evaluate(parsed["document"]), "convex oval evaluates")
	if report.is_empty():
		return {"case": lab_case, "report": {}}
	lab_case.equal(str(report["verdict"]), RhythmContract.VERDICT_FAIL, "a convex oval tagged as esses fails")
	var overview: Dictionary = report["plan_overview"]
	lab_case.check(bool(overview["single_direction_loop"]), "the oval is a single-direction loop")
	lab_case.equal(int(overview["left_turns"]), 4, "the oval has four left corners")
	lab_case.equal(int(overview["right_turns"]), 0, "the oval has no right corner")
	var sequence_findings: Array = []
	var other_plan_failures: Array = []
	for finding in _failures(report):
		if str(finding["code"]) != RhythmContract.FINDING_PLAN_TAG_UNSUPPORTED:
			continue
		if str(finding["tag"]) == RhythmContract.TAG_TIGHT_MEDIUM_SEQUENCE:
			sequence_findings.append(finding)
		else:
			other_plan_failures.append(finding)
	lab_case.equal(sequence_findings.size(), 3, "each esses-tagged oval section is flagged")
	lab_case.equal(other_plan_failures.size(), 0, "the oval's medium corners and straight tags are true")
	for finding in sequence_findings:
		var measured: Dictionary = finding["measured"]
		lab_case.equal(int(measured["direction_alternations"]), 0, "esses run has no direction alternation")
		lab_case.equal(int(measured["tight_medium_corners"]), 2, "esses run holds two same-direction medium corners")
	var sections := _sections_by_id(report)
	for corner in ["oval.02_corner_1", "oval.04_corner_2", "oval.06_corner_3", "oval.08_corner_4"]:
		var plan: Dictionary = (sections[corner] as Dictionary)["plan"]
		lab_case.close(float(plan["min_radius_m"]), OVAL_CORNER_RADIUS_M, 0.5, "%s radius" % corner)
		lab_case.close(float(plan["signed_turn_deg"]), 90.0, TURN_TOLERANCE_DEG, "%s turns left 90 degrees" % corner)
	lab_case.check((report["grid"] as Dictionary)["straight"], "oval grid lies on its straight")
	if not sequence_findings.is_empty():
		lab_case.measurements["hint"] = str(sequence_findings[0]["hint"])
	return {"case": lab_case, "report": report}


func _case_grid_in_bend(p_riviera: Dictionary) -> Dictionary:
	var lab_case := Case.new()
	lab_case.name = "broken_fixture_grid_in_bend"
	# Rotate the loop so the start/finish line sits at the exit of the return
	# sweeper, and move the start_grid tags with it. Geometry is unchanged.
	var source := _rotated(p_riviera, 17)
	source = _with_tag(source, "riviera.01_start", RhythmContract.TAG_START_GRID, false)
	source = _with_tag(source, "riviera.17_return_sweeper_north", RhythmContract.TAG_START_GRID, true)
	var report := _evaluate_dictionary(source, {})
	lab_case.check(not report.is_empty(), "rotated Riviera evaluates")
	if report.is_empty():
		return {"case": lab_case, "report": {}}
	lab_case.equal(str(report["verdict"]), RhythmContract.VERDICT_FAIL, "a grid in a bend fails the contract")
	var failures := _failures(report)
	lab_case.equal(failures.size(), 1, "the bent grid zone is the only failure")
	if failures.size() == 1:
		var finding: Dictionary = failures[0]
		lab_case.equal(str(finding["code"]), RhythmContract.FINDING_GRID_ZONE_NOT_STRAIGHT, "finding code")
		var measured: Dictionary = finding["measured"]
		lab_case.close(float(measured["min_radius_m"]), 120.0, 3.6, "grid zone radius is the 120 m sweeper")
		lab_case.equal(str(measured["min_radius_section_id"]), "riviera.17_return_sweeper_north", "grid bend section")
		lab_case.measurements["hint"] = str(finding["hint"])
	var grid: Dictionary = report["grid"]
	lab_case.check(not bool(grid["straight"]), "grid zone reports not straight")
	for requirement in report["requirements"]:
		var expected := str(requirement["id"]) != RhythmContract.REQ_START_GRID_ON_STRAIGHT
		lab_case.equal(bool(requirement["met"]), expected, "requirement %s" % str(requirement["id"]))
	return {"case": lab_case, "report": report}


func _case_six_courses() -> Dictionary:
	var lab_case := Case.new()
	lab_case.name = "six_course_expectations"
	var reports := {}
	var expectations := _load_json(EXPECTATIONS_PATH)
	lab_case.equal(str(expectations.get("schema", "")), EXPECTATIONS_SCHEMA, "expectations schema")
	var expected_courses: Dictionary = expectations.get("courses", {})
	var catalog := _load_json(CATALOG_PATH)
	var entries: Array = catalog.get("entries", [])
	lab_case.equal(entries.size(), 6, "the catalog lists six courses")
	var catalog_ids: Array = []
	for entry in entries:
		var course_id := str(entry["course_id"])
		catalog_ids.append(course_id)
		var source := _load_source_dictionary("res://" + str(entry["source_path"]))
		var report := _evaluate_dictionary(source, {})
		lab_case.check(not report.is_empty(), "%s evaluates" % course_id)
		if report.is_empty():
			continue
		reports[course_id] = report
		lab_case.check(expected_courses.has(course_id), "%s has a recorded expectation" % course_id)
		if not expected_courses.has(course_id):
			continue
		var expected: Dictionary = expected_courses[course_id]
		lab_case.equal(str(report["verdict"]), str(expected["verdict"]), "%s verdict" % course_id)
		if expected.has("single_direction_loop"):
			lab_case.equal(
				bool((report["plan_overview"] as Dictionary)["single_direction_loop"]),
				bool(expected["single_direction_loop"]),
				"%s single-direction loop" % course_id
			)
		for required in expected.get("required_findings", []):
			lab_case.check(_has_finding(report, required), "%s reports %s" % [course_id, JSON.stringify(required)])
	for course_id in expected_courses:
		lab_case.check(catalog_ids.has(course_id), "expectation %s is in the catalog" % str(course_id))
	var verdicts := {}
	for course_id in reports:
		verdicts[course_id] = str((reports[course_id] as Dictionary)["verdict"])
	lab_case.measurements["verdicts"] = verdicts
	return {"case": lab_case, "reports": reports}


func _case_determinism(p_reports: Dictionary) -> Case:
	var lab_case := Case.new()
	lab_case.name = "deterministic_reports"
	var catalog := _load_json(CATALOG_PATH)
	var hashes := {}
	for entry in catalog.get("entries", []):
		var course_id := str(entry["course_id"])
		var source := _load_source_dictionary("res://" + str(entry["source_path"]))
		var again := _evaluate_dictionary(source, {})
		var first_hash := _canonical_hash(p_reports.get(course_id, {}))
		var second_hash := _canonical_hash(again)
		lab_case.equal(second_hash, first_hash, "%s re-evaluates to an identical report" % course_id)
		hashes[course_id] = first_hash
	lab_case.measurements["report_sha256"] = hashes
	return lab_case


func _case_refusals(p_riviera: Dictionary) -> Case:
	var lab_case := Case.new()
	lab_case.name = "refusals"
	lab_case.refuses(RhythmContract.evaluate(p_riviera), "bad_document", "a raw dictionary is refused")
	lab_case.refuses(RhythmContract.evaluate(null), "bad_document", "null is refused")
	var open_source := p_riviera.duplicate(true)
	open_source["closed"] = false
	(open_source["sections"] as Array).pop_back()
	var parsed := RoadSource.parse_document(open_source)
	lab_case.check(bool(parsed["ok"]), "an open Riviera variant parses")
	if bool(parsed["ok"]):
		lab_case.refuses(RhythmContract.evaluate(parsed["document"]), "open_route_unsupported", "an open route is refused")
	var document = _document(p_riviera)
	lab_case.refuses(RhythmContract.evaluate(document, {"no_such_option": 1.0}), "bad_options", "an unknown option is refused")
	lab_case.refuses(RhythmContract.evaluate(document, {"tight_max_radius_m": -1.0}), "bad_options", "a negative radius is refused")
	lab_case.refuses(RhythmContract.evaluate(document, {"tight_max_radius_m": INF}), "bad_options", "an infinite radius is refused")
	lab_case.refuses(RhythmContract.evaluate(document, {"grid_rows": 2.5}), "bad_options", "a fractional count is refused")
	lab_case.refuses(RhythmContract.evaluate(document, {"tight_max_radius_m": 100.0}), "bad_options", "tight above medium is refused")
	lab_case.refuses(RhythmContract.evaluate(document, {"sample_spacing_m": "1"}), "bad_options", "a string option is refused")
	lab_case.refuses(RhythmContract.evaluate(document, []), "bad_options", "non-dictionary options are refused")
	lab_case.refuses(RhythmContract.evaluate(document, {"sample_spacing_m": 8.0}), "bad_options", "a window below two samples is refused")
	return lab_case


func _case_options(p_riviera: Dictionary) -> Case:
	var lab_case := Case.new()
	lab_case.name = "options_are_honoured"
	var document = _document(p_riviera)
	var strict := lab_case.accepts(
		RhythmContract.evaluate(document, {"required_broad_sweepers": 5}), "Riviera with five sweepers required"
	)
	if not strict.is_empty():
		lab_case.equal(str(strict["verdict"]), RhythmContract.VERDICT_FAIL, "raising the sweeper count fails Riviera")
		var unmet: Array = []
		for finding in _failures(strict):
			if str(finding["code"]) == RhythmContract.FINDING_REQUIREMENT_UNMET:
				unmet.append(str(finding["requirement"]))
		lab_case.equal(unmet, [RhythmContract.REQ_BROAD_SWEEPERS], "only the sweeper requirement is unmet")
		lab_case.equal(int((strict["thresholds"] as Dictionary)["required_broad_sweepers"]), 5, "the override is recorded")
	var coarse := lab_case.accepts(
		RhythmContract.evaluate(document, {"sample_spacing_m": 2.0}), "Riviera at 2 m spacing"
	)
	if not coarse.is_empty():
		lab_case.equal(str(coarse["verdict"]), RhythmContract.VERDICT_PASS, "Riviera still passes at the 2 m validator spacing")
	return lab_case


func _case_purity() -> Case:
	var lab_case := Case.new()
	lab_case.name = "purity"
	var text := FileAccess.get_file_as_string(RIVIERA_PATH)
	var parsed := RoadSource.parse_json(text)
	lab_case.check(bool(parsed["ok"]), "Riviera parses")
	if not bool(parsed["ok"]):
		return lab_case
	var document = parsed["document"]
	var before := _canonical_hash(document.to_dictionary())
	var first := lab_case.accepts(RhythmContract.evaluate(document), "first evaluation")
	if first.is_empty():
		return lab_case
	(first["sections"] as Array).clear()
	(first["thresholds"] as Dictionary)["tight_max_radius_m"] = 999.0
	var second := lab_case.accepts(RhythmContract.evaluate(document), "second evaluation")
	lab_case.equal(_canonical_hash(document.to_dictionary()), before, "evaluation does not alter the document")
	if not second.is_empty():
		lab_case.equal((second["sections"] as Array).size(), 18, "mutating one report does not leak into the next")
		lab_case.equal(
			float((second["thresholds"] as Dictionary)["tight_max_radius_m"]),
			float(RhythmContract.DEFAULT_THRESHOLDS["tight_max_radius_m"]),
			"default thresholds are not shared mutable state"
		)
	return lab_case


func _case_grid_matches_course_progress(p_report: Dictionary) -> Case:
	var lab_case := Case.new()
	lab_case.name = "grid_matches_course_progress"
	var thresholds: Dictionary = RhythmContract.DEFAULT_THRESHOLDS
	lab_case.equal(int(thresholds["grid_columns"]), ProgressBuilder.DEFAULT_GRID_COLUMNS, "grid columns match CourseProgress")
	lab_case.equal(int(thresholds["grid_rows"]), ProgressBuilder.DEFAULT_GRID_ROWS, "grid rows match CourseProgress")
	lab_case.close(float(thresholds["grid_column_spacing_m"]), ProgressBuilder.DEFAULT_GRID_COLUMN_SPACING_M, 0.0, "column spacing matches")
	lab_case.close(float(thresholds["grid_row_spacing_m"]), ProgressBuilder.DEFAULT_GRID_ROW_SPACING_M, 0.0, "row spacing matches")
	lab_case.close(float(thresholds["car_length_m"]), 2.0 * ProgressBuilder.CAR_HALF_LENGTH_M, 0.0, "car length matches")
	if p_report.is_empty():
		lab_case.check(false, "Riviera report missing")
		return lab_case
	var text := FileAccess.get_file_as_string(RIVIERA_PATH)
	var document = RoadSource.parse_json(text)["document"]
	var sampled := ArcSampler.build_uniform_table(document, 1.0)
	lab_case.check(bool(sampled["ok"]), "Riviera samples at 1 m")
	var framed := TransportFrame.build_closed_frame_table(sampled["table"])
	lab_case.check(bool(framed["ok"]), "Riviera transports a closed frame table")
	if not bool(framed["ok"]):
		return lab_case
	var progress := ProgressBuilder.build_progress(framed["frame_table"], {})
	lab_case.check(bool(progress["ok"]), "CourseProgress builds Riviera progress: %s" % str(progress.get("error", "")))
	if not bool(progress["ok"]):
		return lab_case
	var grid = progress["progress"].start_grid
	var grid_report: Dictionary = p_report["grid"]
	var zone_start := float(grid_report["zone_start_s"])
	var line := float(grid_report["grid_line_s"])
	var half_car := ProgressBuilder.CAR_HALF_LENGTH_M
	var rows: Array = grid_report["slot_row_stations_s"]
	lab_case.equal(int(grid.slot_count), 8, "CourseProgress places eight slots")
	for slot in grid.slots:
		var station := float(slot.station_s)
		lab_case.check(
			station - half_car >= zone_start - 1.0e-6 and station + half_car <= line + 1.0e-6,
			"slot %d car span lies inside the measured grid zone" % int(slot.slot_index)
		)
		# The report rounds stations to 1 mm.
		lab_case.close(station, float(rows[int(slot.row)]), 0.001, "slot %d row station matches" % int(slot.slot_index))
	return lab_case


# --- Fixtures -----------------------------------------------------------------


## Original convex rounded-rectangle loop: four 90-degree left corners of
## 60 m radius joined by 300 m and 60 m straights, flat, 12 m wide. Corners 1
## and 2 with the short straight between them are tagged as a tight/medium
## sequence (esses) although both corners turn the same way.
static func convex_oval_source() -> Dictionary:
	var k := OVAL_CORNER_RADIUS_M * QUARTER_CIRCLE_HANDLE
	var knots := [
		_knot(Vector3(0, 0, 0), Vector3(0, 0, 50), Vector3(0, 0, -50)),
		_knot(Vector3(0, 0, -150), Vector3(0, 0, -100), Vector3(0, 0, -150 - k)),
		_knot(Vector3(-60, 0, -210), Vector3(-60 + k, 0, -210), Vector3(-80, 0, -210)),
		_knot(Vector3(-120, 0, -210), Vector3(-100, 0, -210), Vector3(-120 - k, 0, -210)),
		_knot(Vector3(-180, 0, -150), Vector3(-180, 0, -150 - k), Vector3(-180, 0, -50)),
		_knot(Vector3(-180, 0, 150), Vector3(-180, 0, 50), Vector3(-180, 0, 150 + k)),
		_knot(Vector3(-120, 0, 210), Vector3(-120 - k, 0, 210), Vector3(-100, 0, 210)),
		_knot(Vector3(-60, 0, 210), Vector3(-80, 0, 210), Vector3(-60 + k, 0, 210)),
		_knot(Vector3(0, 0, 150), Vector3(0, 0, 150 + k), Vector3(0, 0, 100)),
	]
	var sections := [
		_section("oval.01_start", ["start_grid", "speed_straight"]),
		_section("oval.02_corner_1", ["medium_corner", "tight_medium_sequence"]),
		_section("oval.03_short_straight", ["tight_medium_sequence"]),
		_section("oval.04_corner_2", ["medium_corner", "tight_medium_sequence"]),
		_section("oval.05_back_straight", ["acceleration_straight", "speed_straight"]),
		_section("oval.06_corner_3", ["medium_corner"]),
		_section("oval.07_short_straight", []),
		_section("oval.08_corner_4", ["medium_corner"]),
		_section("oval.09_start_return", ["start_grid"]),
	]
	return {
		"schema": RoadSource.SCHEMA,
		"course_id": "lab.rhythm.convex_oval",
		"revision": "0.1.0",
		"closed": true,
		"knots": knots,
		"sections": sections,
	}


static func _knot(p_anchor: Vector3, p_in: Vector3, p_out: Vector3) -> Dictionary:
	return {
		"anchor": [p_anchor.x, p_anchor.y, p_anchor.z],
		"handle_in": [p_in.x, p_in.y, p_in.z],
		"handle_out": [p_out.x, p_out.y, p_out.z],
		"width_m": 12.0,
		"bank_deg": 0.0,
	}


static func _section(p_id: String, p_tags: Array) -> Dictionary:
	var out := {"section_id": p_id, "surface_id": "asphalt"}
	if not p_tags.is_empty():
		out["feature_tags"] = p_tags.duplicate()
	return out


static func _with_tag(p_source: Dictionary, p_section_id: String, p_tag: String, p_present: bool) -> Dictionary:
	var source := p_source.duplicate(true)
	for section in source["sections"]:
		if str(section["section_id"]) != p_section_id:
			continue
		var tags: Array = (section.get("feature_tags", []) as Array).duplicate()
		if p_present and not tags.has(p_tag):
			tags.append(p_tag)
		if not p_present:
			tags.erase(p_tag)
		section["feature_tags"] = tags
	return source


static func _rotated(p_source: Dictionary, p_offset: int) -> Dictionary:
	var source := p_source.duplicate(true)
	var knots: Array = source["knots"]
	var sections: Array = source["sections"]
	source["knots"] = knots.slice(p_offset) + knots.slice(0, p_offset)
	source["sections"] = sections.slice(p_offset) + sections.slice(0, p_offset)
	return source


# --- Six-course summary ---------------------------------------------------------


## Compact per-course summary for the course reshape jobs: verdict, plan
## overview, requirement counts, grid zone and every finding with its hint.
static func summarize_courses(p_reports: Dictionary) -> Dictionary:
	var ids := p_reports.keys()
	ids.sort()
	var courses := {}
	for course_id in ids:
		var report: Dictionary = p_reports[course_id]
		var requirements := {}
		for requirement in report["requirements"]:
			requirements[str(requirement["id"])] = {
				"met": bool(requirement["met"]),
				"verified": "%d/%d" % [int(requirement["verified_count"]), int(requirement["required"])],
				"verified_instances": requirement["verified_instances"],
				"untagged_candidates": requirement["untagged_candidates"],
			}
		var findings: Array = []
		for finding in report["findings"]:
			findings.append({
				"severity": str(finding["severity"]),
				"code": str(finding["code"]),
				"requirement": str(finding["requirement"]),
				"tag": str(finding["tag"]),
				"section_ids": finding["section_ids"],
				"hint": str(finding["hint"]),
			})
		courses[course_id] = {
			"revision": str(report["revision"]),
			"total_length_m": report["total_length_m"],
			"verdict": str(report["verdict"]),
			"failure_count": int(report["failure_count"]),
			"advisory_count": int(report["advisory_count"]),
			"plan_overview": report["plan_overview"],
			"grid": report["grid"],
			"requirements": requirements,
			"findings": findings,
		}
	return {
		"schema": "roadstorm.course_rhythm_lab.six_course_summary.v1",
		"contract_schema": RhythmContract.RESULT_SCHEMA,
		"threshold_revision": RhythmContract.THRESHOLD_REVISION,
		"courses": courses,
	}


## Human-readable per-section report for course authors.
static func format_report_text(p_report: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var overview: Dictionary = p_report["plan_overview"]
	lines.append("== %s rev %s, %.1f m: %s (%d failures, %d advisories)" % [
		str(p_report["course_id"]), str(p_report["revision"]), float(p_report["total_length_m"]),
		str(p_report["verdict"]).to_upper(), int(p_report["failure_count"]), int(p_report["advisory_count"]),
	])
	var classes: Dictionary = overview["turns_by_class"]
	lines.append("plan: %d significant turns (%d left, %d right), %d direction alternations%s; tight %d, medium %d, sweeper %d; tightest %.1f m" % [
		int(overview["significant_turns"]), int(overview["left_turns"]), int(overview["right_turns"]),
		int(overview["direction_alternations"]),
		" (single-direction loop)" if bool(overview["single_direction_loop"]) else "",
		int(classes["tight"]), int(classes["medium"]), int(classes["sweeper"]), float(overview["min_turn_radius_m"]),
	])
	lines.append("requirements:")
	for requirement in p_report["requirements"]:
		var line := "  [%s] %s %d/%d" % [
			"ok" if bool(requirement["met"]) else "FAIL", str(requirement["id"]),
			int(requirement["verified_count"]), int(requirement["required"]),
		]
		if not (requirement["verified_instances"] as Array).is_empty():
			line += " verified: %s" % ", ".join(requirement["verified_instances"])
		if not (requirement["untagged_candidates"] as Array).is_empty():
			line += " | untagged candidates: %s" % ", ".join(requirement["untagged_candidates"])
		lines.append(line)
	var grid: Dictionary = p_report["grid"]
	if bool(grid.get("fits", false)):
		lines.append("grid: zone s %.1f -> line %.1f -> s %.1f in %s: %s (min radius %.1f m at s %.1f, heading %+.2f deg, min width %.1f m, max grade %.2f%%)" % [
			float(grid["zone_start_s"]), float(grid["grid_line_s"]), float(grid["launch_end_s"]),
			", ".join(grid["section_ids"]), "straight" if bool(grid["straight"]) else "NOT STRAIGHT",
			float(grid["min_radius_m"]), float(grid["min_radius_s"]), float(grid["heading_change_deg"]),
			float(grid["min_width_m"]), float(grid["max_abs_grade_pct"]),
		])
	else:
		lines.append("grid: does not fit")
	lines.append("sections:")
	for section in p_report["sections"]:
		var plan: Dictionary = section["plan"]
		var width: Dictionary = section["width"]
		var profile: Dictionary = section["profile"]
		var turns: Array = []
		for turn in plan["segments"]:
			turns.append("%s %.0f deg R%.0f (%s)" % [
				str(turn["direction"]), absf(float(turn["turn_deg"])), float(turn["min_radius_m"]), str(turn["corner_class"]),
			])
		var curves: Array = []
		for curve in profile["vertical_curves"]:
			curves.append("%s %+.1f pts R%.0f" % [str(curve["kind"]), float(curve["grade_change_pct"]), float(curve["min_vertical_radius_m"])])
		lines.append("  %s  s %.0f-%.0f (%.0f m) turn %+.1f deg, min R %.1f m, straight %.0f m, width %.1f->%.1f m, rise %+.2f m (%+.2f%%)%s%s" % [
			str(section["section_id"]), float(section["start_s"]), float(section["end_s"]), float(section["length_m"]),
			float(plan["signed_turn_deg"]), float(plan["min_radius_m"]), float(plan["longest_straight_m"]),
			float(width["start_m"]), float(width["end_m"]), float(profile["net_rise_m"]), float(profile["mean_grade_pct"]),
			" | turns: " + ", ".join(turns) if not turns.is_empty() else "",
			" | vertical: " + ", ".join(curves) if not curves.is_empty() else "",
		])
		lines.append("    tags: %s | geometry supports: %s" % [
			", ".join(section["feature_tags"]), ", ".join(section["supported_tags"]),
		])
		for check in section["tag_checks"]:
			if bool(check["verified"]) or str(check["hint"]).is_empty():
				continue
			var severity := "FAIL" if str(check["tag_class"]) in [RhythmContract.TAG_CLASS_PLAN, RhythmContract.TAG_CLASS_GRID] else "advisory"
			lines.append("    %s %s: %s" % [severity, str(check["tag"]), str(check["hint"])])
	var other: Array = []
	for finding in p_report["findings"]:
		if str(finding["code"]) in [RhythmContract.FINDING_PLAN_TAG_UNSUPPORTED, RhythmContract.FINDING_PROFILE_TAG_UNSUPPORTED]:
			continue
		other.append("  %s %s: %s" % [str(finding["severity"]).to_upper(), str(finding["code"]), str(finding["hint"])])
	if not other.is_empty():
		lines.append("course findings:")
		lines.append_array(PackedStringArray(other))
	return lines


# --- Helpers ------------------------------------------------------------------


static func _load_json(p_path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(p_path)
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {}
	return json.data


## Strictly parsed source as canonical plain data (RoadSourceDocument.to_dictionary).
static func _load_source_dictionary(p_path: String) -> Dictionary:
	var parsed := RoadSource.parse_json(FileAccess.get_file_as_string(p_path))
	if not bool(parsed["ok"]):
		push_error("cannot parse %s: %s" % [p_path, str(parsed["error"])])
		return {}
	return parsed["document"].to_dictionary()


static func _document(p_source: Dictionary) -> Variant:
	var parsed := RoadSource.parse_document(p_source)
	if not bool(parsed["ok"]):
		push_error("fixture refused: %s" % str(parsed["error"]))
		return null
	return parsed["document"]


static func _evaluate_dictionary(p_source: Dictionary, p_options: Dictionary) -> Dictionary:
	var document: Variant = _document(p_source)
	if document == null:
		return {}
	var result := RhythmContract.evaluate(document, p_options)
	if not bool(result["ok"]):
		push_error("rhythm evaluation refused: %s" % str(result["error"]))
		return {}
	return result["report"]


static func _failures(p_report: Dictionary) -> Array:
	var out: Array = []
	for finding in p_report["findings"]:
		if str(finding["severity"]) == RhythmContract.SEVERITY_FAILURE:
			out.append(finding)
	return out


static func _has_finding(p_report: Dictionary, p_required: Dictionary) -> bool:
	for finding in p_report["findings"]:
		var matched := true
		for key in p_required:
			if key == "section_id":
				if not (finding["section_ids"] as Array).has(p_required[key]):
					matched = false
			elif str(finding.get(key, "")) != str(p_required[key]):
				matched = false
		if matched:
			return true
	return false


static func _sections_by_id(p_report: Dictionary) -> Dictionary:
	var out := {}
	for section in p_report["sections"]:
		out[str(section["section_id"])] = section
	return out


static func _requirement_counts(p_report: Dictionary) -> Dictionary:
	var out := {}
	for requirement in p_report["requirements"]:
		out[str(requirement["id"])] = "%d/%d" % [int(requirement["verified_count"]), int(requirement["required"])]
	return out


static func _canonical_hash(p_value: Variant) -> String:
	return JSON.stringify(p_value, "", true, true).sha256_text()
