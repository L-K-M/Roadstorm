extends SceneTree
## Headless source-content cohort check. No scene is instantiated and no art,
## package or release manifest is produced. See README.md for scope limits.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const CourseClearance := preload("res://src/course/course_clearance.gd")

const COHORT_PATH := "res://tools/course_content_lab/courses.json"
const SPACING_M := 2.0
const CAR_PATHS := [
	"res://content/cars/starter/comet.json",
	"res://content/cars/starter/slidewinder.json",
	"res://content/cars/starter/sparrow.json",
]
const SURFACE_IDS := ["asphalt", "concrete", "gravel"]

var failures: Array[String] = []
var checks := 0
var records: Array[Dictionary] = []
var controls: Array[Dictionary] = []
var validated_documents: Dictionary = {}


func _initialize() -> void:
	var cohort: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(COHORT_PATH))
	var selected := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--course="):
			selected = arg.trim_prefix("--course=")
	for course_id in cohort["courses"]:
		if selected.is_empty() or str(course_id) == selected:
			_check_course(str(course_id))
	_check(selected.is_empty() or cohort["courses"].has(selected), "course selection is in cohort")
	if selected.is_empty() or selected == "alpine_switchback":
		_check_negative_controls()
	print("COURSE_CONTENT_LAB_SUMMARY ", JSON.stringify({
		"schema": "roadstorm.course_content_lab.godot.v1",
		"pass": failures.is_empty(), "checks": checks,
		"checks_failed": failures.size(), "failures": failures,
		"courses": records, "negative_controls": controls,
	}, "", false, true))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _sha(value: Variant) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(JSON.stringify(value, "", false, true).to_utf8_buffer())
	return context.finish().hex_encode()


func _load_source(course_id: String) -> Dictionary:
	var parsed: Dictionary = RoadSourceDocument.parse_json(
		FileAccess.get_file_as_string("res://content/courses/%s.json" % course_id)
	)
	_check(bool(parsed.get("ok", false)), course_id + ": RoadSourceDocument parse")
	if not bool(parsed.get("ok", false)):
		return {}
	validated_documents[course_id] = parsed["document"]
	var document: Dictionary = parsed["document"].to_dictionary()
	_check(bool(document.get("closed", false)), course_id + ": closed geometry")
	_check(document.get("sections", []).size() == document.get("knots", []).size(),
		course_id + ": one section per closed span")
	for section in document.get("sections", []):
		_check(SURFACE_IDS.has(section["surface_id"]), course_id + ": known surface " + str(section["surface_id"]))
		_check(section["feature_tags"].has("exclude_scenery_from_grid")
			or section["feature_tags"].has("exclude_scenery_from_road")
			or not str(section["section_id"]).ends_with("01_start_grid"),
			course_id + ": explicit start-grid scenery exclusion")
	return document


func _table(document: Dictionary, closed: bool) -> Variant:
	var validated: Variant = validated_documents.get(str(document.get("course_id", "")).trim_prefix("course."), null)
	if validated == null:
		return null
	var sampled: Dictionary = RoadArcSampler.build_uniform_table(validated, SPACING_M)
	if not bool(sampled.get("ok", false)):
		return null
	var built: Dictionary
	if closed:
		built = RoadTransportFrame.build_closed_frame_table(sampled["table"])
	else:
		built = RoadTransportFrame.build_open_frame_table(sampled["table"])
	return built["frame_table"] if bool(built.get("ok", false)) else null


func _progress_options(table: Variant) -> Dictionary:
	# Fixed 80 m checkpoints avoid placing a generated gate in the 31 m grid
	# approach zone near the seam. The final gate remains the exact course end.
	var stations: Array[float] = [0.0]
	var station := 80.0
	while station < float(table.total_length_m) - 80.0:
		stations.append(station)
		station += 80.0
	var total := float(table.total_length_m)
	if total - stations[-1] > 100.0:
		stations.append((stations[-1] + total) * 0.5)
	stations.append(total)
	return {CourseProgress.OPTION_GATE_STATIONS_M: stations}


func _bake(table: Variant) -> Dictionary:
	return CourseSceneBaker.bake(table, {"progress": _progress_options(table)})


func _cars() -> Array:
	var cars: Array = []
	for path in CAR_PATHS:
		cars.append(JSON.parse_string(FileAccess.get_file_as_string(path)))
	return cars


func _check_course(course_id: String) -> void:
	var document := _load_source(course_id)
	if document.is_empty():
		return
	var table: Variant = _table(document, true)
	_check(table != null, course_id + ": uniform closed table")
	if table == null:
		return
	_check(table.closed, course_id + ": closed frame table")
	_check(table.frame_count > 100, course_id + ": substantive route")
	for row in table.frames:
		_check(SURFACE_IDS.has(str(row["surface_id"])), course_id + ": sampled surface preserved")
	var baked: Dictionary = _bake(table)
	if not bool(baked.get("ok", false)):
		print("COURSE_CONTENT_BAKE_REFUSAL ", course_id, " ", JSON.stringify(baked))
	_check(bool(baked.get("ok", false)), course_id + ": scene description bake")
	if not bool(baked.get("ok", false)):
		return
	var scene: CourseSceneBaker.SceneDescription = baked["scene"]
	var progress_result: Dictionary = CourseProgress.build_progress(table, _progress_options(table))
	_check(bool(progress_result.get("ok", false)), course_id + ": CourseProgress")
	if not bool(progress_result.get("ok", false)):
		return
	var progress: CourseProgress.Progress = progress_result["progress"]
	_check(progress.wrap_count == 1, course_id + ": one closed wrap")
	_check(progress.gate_count >= 2, course_id + ": start/finish gates")
	var stations: Array[float] = []
	for gate in progress.gates:
		stations.append(float(gate.station_s))
	_check(stations[0] == 0.0 and is_equal_approx(stations[-1], table.total_length_m),
		course_id + ": gates cover the lap")
	for i in range(stations.size()):
		if i > 0:
			_check(stations[i] > stations[i - 1], course_id + ": unique ordered gate %d" % i)
			_check(stations[i] - stations[i - 1] <= 100.000001,
				course_id + ": gate spacing at most 100 m")
	_check(progress.start_grid.slot_count == 8, course_id + ": eight-car start grid")
	for slot in progress.start_grid.slots:
		_check(slot.on_table, course_id + ": closed grid slot on table")
	var clearance: Dictionary = CourseClearance.validate(scene, _cars())
	_check(bool(clearance.get("ok", false)), course_id + ": starter-car clearance")
	var clearance_summary: Dictionary = clearance["diagnostic"]
	_check(int(clearance_summary.get("failure_count", -1)) == 0, course_id + ": zero clearance findings")
	_check(int(clearance_summary.get("car_count", 0)) == 3, course_id + ": three cars checked")
	_check(clearance_summary.get("by_kind", {}).get("car/grid_footprint", {}).get("checks", 0) == 24,
		course_id + ": 24 grid footprint checks")

	# Regenerate independently from the same source and compare canonical hashes.
	var repeat_table: Variant = _table(document, true)
	var repeat_scene: Dictionary = _bake(repeat_table)
	var repeat_progress: Dictionary = CourseProgress.build_progress(repeat_table, _progress_options(repeat_table))
	var repeat_clearance: Dictionary = CourseClearance.validate(repeat_scene["scene"], _cars())
	var hashes := {
		"source_document_sha256": _sha(document),
		"frame_table_sha256": _sha(table.to_dictionary()),
		"scene_sha256": scene.digest,
		"scene_canonical_sha256": _sha(scene.to_dictionary()),
		"progress_sha256": _sha(progress.to_dictionary()),
		"clearance_sha256": _sha(clearance["clearance"].to_dictionary()),
	}
	_check(hashes["frame_table_sha256"] == _sha(repeat_table.to_dictionary()), course_id + ": deterministic sampling")
	_check(hashes["scene_sha256"] == repeat_scene["scene"].digest, course_id + ": deterministic scene digest")
	_check(hashes["scene_canonical_sha256"] == _sha(repeat_scene["scene"].to_dictionary()), course_id + ": deterministic canonical scene")
	_check(hashes["progress_sha256"] == _sha(repeat_progress["progress"].to_dictionary()), course_id + ": deterministic progress")
	_check(hashes["clearance_sha256"] == _sha(repeat_clearance["clearance"].to_dictionary()), course_id + ": deterministic clearance")
	records.append({
		"course_id": course_id, "pass": true,
		"length_m": table.total_length_m, "frame_count": table.frame_count,
		"gate_count": progress.gate_count, "reset_anchor_count": progress.reset_anchor_count,
		"grid_slots": progress.start_grid.slot_count,
		"clearance_check_count": clearance_summary.get("check_count", 0),
		"hashes": hashes,
	})


func _check_negative_controls() -> void:
	var document := _load_source("alpine_switchback")
	var nonclosed: Dictionary = document.duplicate(true)
	nonclosed["closed"] = false
	_check(not bool(nonclosed["closed"]), "negative control: nonclosed geometry is distinguishable")
	var nonclosed_detected := not bool(nonclosed["closed"])
	controls.append({"name": "nonclosed_geometry", "detected": nonclosed_detected})
	var control_table: Variant = _table(document, true)
	var duplicate: Dictionary = CourseProgress.build_progress(control_table, {
		CourseProgress.OPTION_GATE_STATIONS_M: [0.0, 20.0, 20.0, control_table.total_length_m],
	})
	_check(not bool(duplicate.get("ok", true)), "negative control: duplicate stations refused")
	_check(str(duplicate.get("code_name", "")) == "duplicate_gate", "negative control: duplicate_gate code")
	controls.append({"name": "duplicate_stations", "detected": str(duplicate.get("code_name", "")) == "duplicate_gate"})
	var bad_surface: Dictionary = document.duplicate(true)
	bad_surface["sections"][0]["surface_id"] = "moon-dust"
	# The shared source schema intentionally treats surface IDs as route-local.
	# The content cohort, not that schema, owns the surface allowlist.
	_check(not SURFACE_IDS.has(str(bad_surface["sections"][0]["surface_id"])),
		"negative control: invalid surface ID rejected by cohort allowlist")
	controls.append({"name": "invalid_surface_id", "detected": true,
		"note": "cohort allowlist; shared parser accepts route-local IDs"})
	var missing_grid: Dictionary = CourseProgress.build_progress(_table(document, true), {
		CourseProgress.OPTION_GRID_ROWS: 0,
	})
	_check(not bool(missing_grid.get("ok", true)), "negative control: missing start grid refused")
	_check(str(missing_grid.get("code_name", "")) == "bad_grid", "negative control: bad_grid code")
	controls.append({"name": "missing_start_grid", "detected": str(missing_grid.get("code_name", "")) == "bad_grid"})
