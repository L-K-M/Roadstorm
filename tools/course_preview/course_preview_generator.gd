class_name CoursePreviewGenerator
extends RefCounted
## Generates the bounded course-preview artifact set for the lab.
##
## It builds the input frame tables and strip bakes from the committed lab
## fixtures, then runs the pure preview components and writes deterministic
## JSON and PNG files. It returns the artifact/source records the manifest
## fragment and the checks consume. It makes no claim about M2.6 acceptance.

const CoursePreviewLabData := preload(
	"res://tools/course_preview/course_preview_lab_data.gd"
)
const CoursePreviewFlythrough := preload(
	"res://tools/course_preview/course_preview_flythrough.gd"
)
const CoursePreviewMinimap := preload(
	"res://tools/course_preview/course_preview_minimap.gd"
)
const CoursePreviewTurntable := preload(
	"res://tools/course_preview/course_preview_turntable.gd"
)
const CoursePreviewRaster := preload(
	"res://tools/course_preview/course_preview_raster.gd"
)
const CoursePreviewManifest := preload(
	"res://tools/course_preview/course_preview_manifest.gd"
)
const CoursePreviewUtil := preload("res://tools/course_preview/course_preview_util.gd")

const CAR_DEFINITION_PATH := "res://tools/course_preview/fixtures/preview_car_placeholder.json"

const FLYTHROUGH_OPTIONS := {CoursePreviewFlythrough.OPTION_POSE_COUNT: 32}
const MINIMAP_OPTIONS := {
	CoursePreviewMinimap.OPTION_IMAGE_WIDTH: 512,
	CoursePreviewMinimap.OPTION_IMAGE_HEIGHT: 512,
	CoursePreviewMinimap.OPTION_POINT_COUNT: 256,
	CoursePreviewMinimap.OPTION_GATE_TICK_LENGTH_PX: 16,
}
const FRAME_OPTIONS := {
	CoursePreviewRaster.OPTION_WIDTH: 640,
	CoursePreviewRaster.OPTION_HEIGHT: 360,
	CoursePreviewRaster.OPTION_MAX_FRAMES: 6,
}
const CONTACT_OPTIONS := {
	CoursePreviewRaster.CONTACT_OPTION_COLUMNS: 3,
	CoursePreviewRaster.CONTACT_OPTION_CELL_WIDTH: 320,
	CoursePreviewRaster.CONTACT_OPTION_CELL_HEIGHT: 180,
}


static func generate(p_out_dir: String) -> Dictionary:
	var out_dir := p_out_dir
	if out_dir.is_empty():
		return {"ok": false, "error": "output directory is empty"}
	if not DirAccess.dir_exists_absolute(out_dir):
		if DirAccess.make_dir_recursive_absolute(out_dir) != OK:
			return {"ok": false, "error": "cannot create output directory: %s" % out_dir}

	var lab := CoursePreviewLabData.build_all()
	if not lab["ok"]:
		return {"ok": false, "error": "lab data build failed: %s" % str(lab.get("error", ""))}
	var cases: Array = lab["cases"]

	var failures: Array = []
	var sources: Array = []
	var artifacts: Array = []
	var files: Array = []
	var case_results: Array = []

	for case_index in range(cases.size()):
		var course_case: CoursePreviewLabData.CourseCase = cases[case_index]
		var case_id := course_case.case_id
		var fixture_path := course_case.fixture_path

		var frame_table_path := out_dir.path_join("frame_table_%s.json" % case_id)
		var frame_table_json := {
			"fixture_path": fixture_path,
			"spacing_m": course_case.spacing_m,
			"closed": course_case.closed,
			"frame_table_sha256": course_case.frame_table_sha256,
			"summary": course_case.frame_table.summary(),
		}
		var frame_table_write := CoursePreviewUtil.write_json(frame_table_path, frame_table_json)
		if not frame_table_write["ok"]:
			failures.append("%s: frame table write failed: %s" % [case_id, frame_table_write["error"]])
			continue
		sources.append({"path": fixture_path, "role": "road_source_fixture"})
		sources.append({"path": frame_table_path, "role": "frame_table_summary"})
		files.append(_file_record(frame_table_path, "frame_table_json"))
		artifacts.append({
			"artifact_id": "course_preview.%s.frame_table" % case_id,
			"path": frame_table_path,
			"kind": "frame_table_summary_json",
			"source_paths": [fixture_path],
			"description": "transported frame table summary and digest for %s" % case_id,
		})

		var path_result := CoursePreviewFlythrough.build_path(
			course_case.frame_table, FLYTHROUGH_OPTIONS
		)
		if not path_result["ok"]:
			failures.append("%s: flythrough path refused: %s" % [case_id, path_result["error"]])
			continue
		var path = path_result["path"]
		var path_path := out_dir.path_join("flythrough_%s.json" % case_id)
		var path_write := CoursePreviewUtil.write_json(path_path, path.to_dictionary())
		if not path_write["ok"]:
			failures.append("%s: flythrough write failed: %s" % [case_id, path_write["error"]])
			continue
		files.append(_file_record(path_path, "flythrough_json"))
		artifacts.append({
			"artifact_id": "course_preview.%s.flythrough_path" % case_id,
			"path": path_path,
			"kind": "flythrough_path_json",
			"source_paths": [fixture_path, frame_table_path],
			"description": "camera path poses for %s" % case_id,
		})

		var minimap_result := CoursePreviewMinimap.build_minimap(
			course_case.frame_table, course_case.progress, MINIMAP_OPTIONS
		)
		if not minimap_result["ok"]:
			failures.append("%s: minimap refused: %s" % [case_id, minimap_result["error"]])
			continue
		var minimap = minimap_result["minimap"]
		var minimap_path := out_dir.path_join("minimap_%s.json" % case_id)
		var minimap_write := CoursePreviewUtil.write_json(minimap_path, minimap.to_dictionary())
		if not minimap_write["ok"]:
			failures.append("%s: minimap write failed: %s" % [case_id, minimap_write["error"]])
			continue
		files.append(_file_record(minimap_path, "minimap_json"))
		artifacts.append({
			"artifact_id": "course_preview.%s.minimap" % case_id,
			"path": minimap_path,
			"kind": "minimap_json",
			"source_paths": [fixture_path, frame_table_path],
			"description": "top-down centreline and gate projection for %s" % case_id,
		})

		var frames_result := CoursePreviewRaster.render_flythrough(
			course_case.bake, path, FRAME_OPTIONS
		)
		if not frames_result["ok"]:
			failures.append("%s: flythrough render refused: %s" % [case_id, frames_result["error"]])
			continue
		var rendered = frames_result["rendered"]
		for frame_index in range(rendered.frame_count):
			var frame_path := out_dir.path_join(
				"flythrough_%s_frame_%03d.png" % [case_id, frame_index]
			)
			var frame_write := CoursePreviewUtil.save_image_png(
				rendered.frames[frame_index], frame_path
			)
			if not frame_write["ok"]:
				failures.append("%s: frame write failed: %s" % [case_id, frame_write["error"]])
				continue
			files.append(_file_record(frame_path, "flythrough_frame_png"))
			artifacts.append({
				"artifact_id": "course_preview.%s.flythrough_frame_%03d" % [case_id, frame_index],
				"path": frame_path,
				"kind": "flythrough_frame_png",
				"source_paths": [fixture_path, frame_table_path],
				"width": rendered.width,
				"height": rendered.height,
				"description": "flythrough frame %d for %s" % [frame_index, case_id],
			})

		var sheet_result := CoursePreviewRaster.render_contact_sheet(
			rendered.frames, CONTACT_OPTIONS
		)
		if not sheet_result["ok"]:
			failures.append("%s: contact sheet refused: %s" % [case_id, sheet_result["error"]])
			continue
		var sheet_path := out_dir.path_join("contact_sheet_%s.png" % case_id)
		var sheet_write := CoursePreviewUtil.save_image_png(sheet_result["image"], sheet_path)
		if not sheet_write["ok"]:
			failures.append("%s: contact sheet write failed: %s" % [case_id, sheet_write["error"]])
			continue
		files.append(_file_record(sheet_path, "contact_sheet_png"))
		artifacts.append({
			"artifact_id": "course_preview.%s.contact_sheet" % case_id,
			"path": sheet_path,
			"kind": "contact_sheet_png",
			"source_paths": [fixture_path, frame_table_path],
			"width": sheet_result["image"].get_width(),
			"height": sheet_result["image"].get_height(),
			"frame_count": rendered.frame_count,
			"description": "contact sheet for %s" % case_id,
		})

		var minimap_image_result := CoursePreviewRaster.render_minimap_image(minimap, {})
		if not minimap_image_result["ok"]:
			failures.append(
				"%s: minimap render refused: %s" % [case_id, minimap_image_result["error"]]
			)
			continue
		var minimap_image_path := out_dir.path_join("minimap_%s.png" % case_id)
		var minimap_image_write := CoursePreviewUtil.save_image_png(
			minimap_image_result["image"], minimap_image_path
		)
		if minimap_image_write["ok"]:
			files.append(_file_record(minimap_image_path, "minimap_png"))
			artifacts.append({
				"artifact_id": "course_preview.%s.minimap_png" % case_id,
				"path": minimap_image_path,
				"kind": "minimap_png",
				"source_paths": [fixture_path, frame_table_path],
				"width": minimap.image_width,
				"height": minimap.image_height,
				"description": "top-down minimap PNG for %s" % case_id,
			})
		else:
			failures.append(
				"%s: minimap PNG write failed: %s" % [case_id, minimap_image_write["error"]]
			)

		case_results.append({
			"case_id": case_id,
			"fixture_path": fixture_path,
			"course_id": course_case.frame_table.course_id,
			"closed": course_case.closed,
			"frame_count": course_case.frame_table.frame_count,
			"total_length_m": course_case.frame_table.total_length_m,
			"chunk_count": course_case.bake.chunk_count,
			"triangle_count": course_case.bake.triangle_count(),
			"gate_count": course_case.progress.gate_count,
			"pose_count": path.pose_count,
			"rendered_frame_count": rendered.frame_count,
			"frame_table_sha256": course_case.frame_table_sha256,
		})

	var car_definition := _load_car_definition()
	if not car_definition["ok"]:
		failures.append("car definition failed: %s" % str(car_definition["error"]))
	else:
		var turntable_result := CoursePreviewTurntable.build_turntable(
			car_definition["definition"], {}
		)
		if not turntable_result["ok"]:
			failures.append("turntable refused: %s" % turntable_result["error"])
		else:
			var turntable = turntable_result["turntable"]
			var turntable_path := out_dir.path_join(
				"turntable_%s.json" % turntable.car_id.replace(".", "_")
			)
			var turntable_write := CoursePreviewUtil.write_json(
				turntable_path, turntable.to_dictionary()
			)
			if turntable_write["ok"]:
				files.append(_file_record(turntable_path, "turntable_json"))
				sources.append({"path": CAR_DEFINITION_PATH, "role": "car_definition_fixture"})
				artifacts.append({
					"artifact_id": "course_preview.%s.turntable" % turntable.car_id,
					"path": turntable_path,
					"kind": "turntable_json",
					"source_paths": [CAR_DEFINITION_PATH],
					"description": "bounded turntable pose sequence for %s" % turntable.car_id,
				})
			else:
				failures.append("turntable write failed: %s" % turntable_write["error"])

	var unique_sources := _deduplicate_sources(sources)
	var manifest_sources: Array = []
	for source in unique_sources:
		manifest_sources.append({
			"path": _relative_to_out(str(source["path"]), out_dir),
			"role": str(source["role"]),
		})
	var manifest_artifacts: Array = []
	for artifact in artifacts:
		var record: Dictionary = artifact.duplicate(true)
		record["path"] = _relative_to_out(str(record["path"]), out_dir)
		var relative_sources: Array = []
		for source_path in record["source_paths"]:
			relative_sources.append(_relative_to_out(str(source_path), out_dir))
		record["source_paths"] = relative_sources
		manifest_artifacts.append(record)
	var manifest_result := CoursePreviewManifest.build_fragment(
		"course_preview_lab",
		"0.1.0",
		manifest_sources,
		manifest_artifacts,
		{
			CoursePreviewManifest.OPTION_GENERATOR_ID: "tools/course_preview",
			CoursePreviewManifest.OPTION_ENGINE_VERSION: "",
			CoursePreviewManifest.OPTION_DETERMINISM_CLASS: "canonical_deterministic",
			CoursePreviewManifest.OPTION_BASE_DIR: out_dir,
			CoursePreviewManifest.OPTION_LIMITATIONS: [
				"development preview data only; not M2.6 acceptance",
				"no shipped car mesh, material, paint or lighting is produced here",
				"the software rasterizer is a flat-shaded preview, not the GL renderer",
				"no rights, license or release review claim is made by this fragment",
			],
		},
	)
	if not manifest_result["ok"]:
		failures.append("manifest refused: %s" % manifest_result["error"])
		return {
			"ok": false,
			"error": "generation failed",
			"failures": failures,
			"case_results": case_results,
		}
	var manifest_fragment: Dictionary = manifest_result["fragment"]
	var manifest_path := out_dir.path_join("manifest_fragment.json")
	var manifest_write := CoursePreviewUtil.write_json(manifest_path, manifest_fragment)
	if not manifest_write["ok"]:
		failures.append("manifest write failed: %s" % manifest_write["error"])
	else:
		files.append(_file_record(manifest_path, "manifest_fragment_json"))

	return {
		"ok": failures.is_empty(),
		"error": "" if failures.is_empty() else "%d generation failure(s)" % failures.size(),
		"failures": failures,
		"out_dir": out_dir,
		"sources": unique_sources,
		"artifacts": artifacts,
		"files": files,
		"manifest_fragment": manifest_fragment,
		"manifest_path": manifest_path,
		"case_results": case_results,
	}


static func _load_car_definition() -> Dictionary:
	if not FileAccess.file_exists(CAR_DEFINITION_PATH):
		return {"ok": false, "error": "car definition fixture missing"}
	var text := FileAccess.get_file_as_string(CAR_DEFINITION_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "car definition fixture is not a JSON object"}
	var source: Dictionary = parsed
	var definition := {}
	for key in CoursePreviewTurntable.DEFINITION_KEYS:
		if source.has(key):
			definition[key] = source[key]
	return {"ok": true, "definition": definition}


static func _file_record(p_path: String, p_kind: String) -> Dictionary:
	return {
		"path": p_path,
		"kind": p_kind,
		"sha256": CoursePreviewUtil.sha256_file(p_path),
		"byte_count": CoursePreviewUtil.byte_count(p_path),
	}


static func _deduplicate_sources(p_sources: Array) -> Array:
	var seen := {}
	var out: Array = []
	for entry in p_sources:
		var path := str(entry["path"])
		if seen.has(path):
			continue
		seen[path] = true
		out.append({"path": path, "role": str(entry.get("role", "source"))})
	return out


static func _relative_to_out(p_path: String, p_out_dir: String) -> String:
	var prefix := p_out_dir + "/"
	if p_path.begins_with(prefix):
		return p_path.substr(prefix.length())
	return p_path
