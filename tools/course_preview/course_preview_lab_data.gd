class_name CoursePreviewLabData
extends RefCounted
## Fixture loading and road-pipeline construction for the course-preview lab.
##
## The lab uses the committed original road-source fixtures under
## `tools/road_frame_lab/fixtures/` and the existing read-only pipeline
## (`RoadSourceDocument` -> `RoadArcSampler` -> `RoadTransportFrame` ->
## `RoadStripBaker` -> `CourseProgress`) to produce the frame tables and strip
## bakes the preview tooling consumes. It never modifies those components.

const RoadSourceScript := preload("res://src/course/road_source.gd")
const RoadArcSamplerScript := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrameScript := preload("res://src/course/road_transport_frame.gd")
const RoadStripBakerScript := preload("res://src/course/road_strip_baker.gd")
const CourseProgressScript := preload("res://src/course/course_progress.gd")
const CoursePreviewUtil := preload("res://tools/course_preview/course_preview_util.gd")

const FIXTURE_DIR := "res://tools/road_frame_lab/fixtures"
const OPEN_STRAIGHT_PATH := FIXTURE_DIR + "/road_frame_open_straight.json"
const OPEN_BANKED_BEND_PATH := FIXTURE_DIR + "/road_frame_open_banked_bend.json"
const CLOSED_ROUNDED_PATH := FIXTURE_DIR + "/road_frame_closed_loop_rounded.json"

const OPEN_STRAIGHT_SPACING_M := 2.0
const OPEN_BANKED_BEND_SPACING_M := 2.0
const CLOSED_ROUNDED_SPACING_M := 8.0
const OPEN_GATE_SPACING_M := 20.0
const CLOSED_GATE_SPACING_M := 100.0
const OPEN_CHUNK_SEGMENTS := 4


class CourseCase extends RefCounted:
	var case_id := ""
	var fixture_path := ""
	var spacing_m := 0.0
	var closed := false
	var document: RoadSourceDocument = null
	var arc_table: RoadArcSampler.Table = null
	var frame_table: RoadTransportFrame.FrameTable = null
	var bake: RoadStripBaker.Bake = null
	var progress: CourseProgress.Progress = null
	var frame_table_sha256 := ""

	func summary() -> Dictionary:
		return {
			"case_id": case_id,
			"fixture_path": fixture_path,
			"spacing_m": spacing_m,
			"closed": closed,
			"course_id": frame_table.course_id if frame_table != null else "",
			"revision": frame_table.revision if frame_table != null else "",
			"frame_count": frame_table.frame_count if frame_table != null else 0,
			"total_length_m": frame_table.total_length_m if frame_table != null else 0.0,
			"chunk_count": bake.chunk_count if bake != null else 0,
			"triangle_count": bake.triangle_count() if bake != null else 0,
			"gate_count": progress.gate_count if progress != null else 0,
			"frame_table_sha256": frame_table_sha256,
		}


static func case_specs() -> Array:
	return [
		{
			"case_id": "open_straight",
			"fixture_path": OPEN_STRAIGHT_PATH,
			"spacing_m": OPEN_STRAIGHT_SPACING_M,
			"gate_spacing_m": OPEN_GATE_SPACING_M,
			"closed": false,
		},
		{
			"case_id": "open_banked_bend",
			"fixture_path": OPEN_BANKED_BEND_PATH,
			"spacing_m": OPEN_BANKED_BEND_SPACING_M,
			"gate_spacing_m": OPEN_GATE_SPACING_M,
			"closed": false,
		},
		{
			"case_id": "closed_rounded",
			"fixture_path": CLOSED_ROUNDED_PATH,
			"spacing_m": CLOSED_ROUNDED_SPACING_M,
			"gate_spacing_m": CLOSED_GATE_SPACING_M,
			"closed": true,
		},
	]


static func build_case(p_spec: Dictionary) -> Dictionary:
	var case_id := str(p_spec["case_id"])
	var fixture_path := str(p_spec["fixture_path"])
	var spacing := float(p_spec["spacing_m"])
	var closed := bool(p_spec["closed"])
	var gate_spacing := float(p_spec["gate_spacing_m"])

	var course_case := CourseCase.new()
	course_case.case_id = case_id
	course_case.fixture_path = fixture_path
	course_case.spacing_m = spacing
	course_case.closed = closed

	if not FileAccess.file_exists(fixture_path):
		return {"ok": false, "stage": "fixture", "error": "fixture missing: %s" % fixture_path}
	var text := FileAccess.get_file_as_string(fixture_path)
	if text.is_empty():
		return {"ok": false, "stage": "fixture", "error": "fixture empty: %s" % fixture_path}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "stage": "fixture", "error": "fixture is not a JSON object"}
	var document_result: Dictionary = RoadSourceScript.parse_document(parsed)
	if not document_result["ok"]:
		return {
			"ok": false,
			"stage": "source",
			"error": str(document_result["error"]),
			"diagnostic": document_result["diagnostic"],
		}
	var document: RoadSourceDocument = document_result["document"]
	course_case.document = document

	var arc_result := RoadArcSamplerScript.build_uniform_table(document, spacing)
	if not arc_result["ok"]:
		return {
			"ok": false,
			"stage": "arc_table",
			"error": str(arc_result["error"]),
			"diagnostic": arc_result["diagnostic"],
		}
	course_case.arc_table = arc_result["table"]

	var frame_result: Dictionary
	if closed:
		frame_result = RoadTransportFrameScript.build_closed_frame_table(course_case.arc_table)
	else:
		frame_result = RoadTransportFrameScript.build_open_frame_table(course_case.arc_table)
	if not frame_result["ok"]:
		return {
			"ok": false,
			"stage": "frame_table",
			"error": str(frame_result["error"]),
			"diagnostic": frame_result["diagnostic"],
		}
	course_case.frame_table = frame_result["frame_table"]
	course_case.frame_table_sha256 = CoursePreviewUtil.sha256_bytes(
		JSON.stringify(course_case.frame_table.summary()).to_utf8_buffer()
	)

	var bake_options := {RoadStripBakerScript.OPTION_MAX_SEGMENTS_PER_CHUNK: OPEN_CHUNK_SEGMENTS}
	var bake_result: Dictionary
	if closed:
		bake_result = RoadStripBakerScript.bake_closed_strip(course_case.frame_table, bake_options)
	else:
		bake_result = RoadStripBakerScript.bake_open_strip(course_case.frame_table, bake_options)
	if not bake_result["ok"]:
		return {
			"ok": false,
			"stage": "strip_bake",
			"error": str(bake_result["error"]),
			"diagnostic": bake_result["diagnostic"],
		}
	course_case.bake = bake_result["bake"]

	var progress_result := CourseProgressScript.build_progress(
		course_case.frame_table, {CourseProgressScript.OPTION_GATE_SPACING_M: gate_spacing}
	)
	if not progress_result["ok"]:
		return {
			"ok": false,
			"stage": "progress",
			"error": str(progress_result["error"]),
			"diagnostic": progress_result["diagnostic"],
		}
	course_case.progress = progress_result["progress"]
	return {"ok": true, "case": course_case}


static func build_all() -> Dictionary:
	var cases: Array = []
	for spec in case_specs():
		var built := build_case(spec)
		if not built["ok"]:
			return built
		cases.append(built["case"])
	return {"ok": true, "cases": cases}
