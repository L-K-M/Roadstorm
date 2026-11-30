class_name CoursePreviewManifest
extends RefCounted
## Asset-manifest fragment for generated course-preview artifacts.
##
## The fragment follows the field groups of `provenance/MANIFEST_CONTRACT.md`
## (identity, origin, generation, technical, review, lineage) without
## claiming to be the shipped `assets/manifest.json`. It records each
## generated artifact's SHA-256 and the SHA-256 of the source fixtures and
## frame-table digests that produced it. It never invents an author, license
## or review result: unknown fields stay explicit and the fragment is a
## development preview record, not a rights dedication.

const CoursePreviewUtil := preload("res://tools/course_preview/course_preview_util.gd")

const RESULT_SCHEMA := "roadstorm.course_preview_manifest_fragment.v1"
const FRAGMENT_VERSION := "1.0.0"

const OPTION_GENERATOR_ID := "generator_id"
const OPTION_ENGINE_VERSION := "engine_version"
const OPTION_DETERMINISM_CLASS := "determinism_class"
const OPTION_LIMITATIONS := "limitations"
const OPTION_BASE_DIR := "base_dir"
const OPTION_KEYS: Array = [
	OPTION_GENERATOR_ID,
	OPTION_ENGINE_VERSION,
	OPTION_DETERMINISM_CLASS,
	OPTION_LIMITATIONS,
	OPTION_BASE_DIR,
]

const DEFAULT_GENERATOR_ID := "tools/course_preview"
const DEFAULT_DETERMINISM_CLASS := "canonical_deterministic"
const VALID_DETERMINISM_CLASSES := [
	"canonical_deterministic",
	"statistical_training",
	"frozen_service_output",
]

const REFUSAL_NAMES := {
	0: "none",
	1: "bad_sources",
	2: "bad_artifacts",
	3: "artifact_missing",
	4: "bad_options",
}

const FRAGMENT_POLICY := (
	"every artifact is hashed from its written bytes; every source fixture and "
	+ "frame-table digest is hashed; the fragment is a development preview "
	+ "record and does not claim shipped rights or release review"
)
const PATH_POLICY := (
	"artifact and frame-table source paths are stored relative to the fragment; "
	+ "res:// and absolute paths are stored as-is; the fragment is "
	+ "byte-identical wherever the artifact directory is copied"
)


enum Refusal {
	NONE = 0,
	BAD_SOURCES,
	BAD_ARTIFACTS,
	ARTIFACT_MISSING,
	BAD_OPTIONS,
}


static func refusal_name(p_code: int) -> String:
	return str(REFUSAL_NAMES.get(p_code, "unknown_code_%d" % p_code))


## Builds a manifest fragment from source records and artifact records.
## `p_sources` entries: {path, role}; `p_artifacts` entries:
## {artifact_id, path, kind, source_paths, width?, height?, frame_count?,
##  description?}. On success returns
## {"ok":true,"code":0,"code_name":"none","error":"","diagnostic":{},
## "fragment":Dictionary}. On failure `fragment` is null.
static func build_fragment(
	p_course_id: String,
	p_revision: String,
	p_sources: Variant,
	p_artifacts: Variant,
	p_options: Variant = {}
) -> Dictionary:
	if typeof(p_sources) != TYPE_ARRAY:
		return _refuse(
			Refusal.BAD_SOURCES,
			"sources must be an array",
			{"received_type": type_string(typeof(p_sources))},
		)
	if typeof(p_artifacts) != TYPE_ARRAY or (p_artifacts as Array).is_empty():
		return _refuse(
			Refusal.BAD_ARTIFACTS,
			"artifacts must be a non-empty array",
			{"received_type": type_string(typeof(p_artifacts))},
		)
	if typeof(p_options) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"options must be a dictionary",
			{"received_type": type_string(typeof(p_options))},
		)
	var options: Dictionary = p_options
	var unknown := CoursePreviewUtil.reject_unknown_options(
		options, OPTION_KEYS, Refusal.BAD_OPTIONS, refusal_name(Refusal.BAD_OPTIONS)
	)
	if not unknown["ok"]:
		return _refuse(
			Refusal.BAD_OPTIONS,
			unknown["refusal"]["error"],
			unknown["refusal"]["diagnostic"],
		)

	var generator_id := str(options.get(OPTION_GENERATOR_ID, DEFAULT_GENERATOR_ID))
	if generator_id.strip_edges().is_empty():
		return _refuse(
			Refusal.BAD_OPTIONS,
			"generator_id must be a non-empty string",
			{},
		)
	var base_dir := str(options.get(OPTION_BASE_DIR, ""))
	if not base_dir.is_empty() and not DirAccess.dir_exists_absolute(base_dir):
		return _refuse(
			Refusal.BAD_OPTIONS,
			"base_dir is not an existing absolute directory",
			{"base_dir": base_dir},
		)
	var engine_version := str(options.get(OPTION_ENGINE_VERSION, ""))
	var determinism_class := str(
		options.get(OPTION_DETERMINISM_CLASS, DEFAULT_DETERMINISM_CLASS)
	)
	if not VALID_DETERMINISM_CLASSES.has(determinism_class):
		return _refuse(
			Refusal.BAD_OPTIONS,
			"determinism_class is not a known reproducibility class",
			{"received": determinism_class, "known": VALID_DETERMINISM_CLASSES.duplicate()},
		)
	var limitations: Array = []
	if options.has(OPTION_LIMITATIONS):
		if typeof(options[OPTION_LIMITATIONS]) != TYPE_ARRAY:
			return _refuse(
				Refusal.BAD_OPTIONS,
				"limitations must be an array of strings",
				{},
			)
		for entry in options[OPTION_LIMITATIONS]:
			limitations.append(str(entry))

	var source_records: Array = []
	var source_by_path := {}
	for index in range((p_sources as Array).size()):
		var entry: Variant = (p_sources as Array)[index]
		if typeof(entry) != TYPE_DICTIONARY:
			return _refuse(
				Refusal.BAD_SOURCES,
				"source entry must be a dictionary",
				{"source_index": index},
			)
		var record: Dictionary = entry
		if not record.has("path") or str(record["path"]).strip_edges().is_empty():
			return _refuse(
				Refusal.BAD_SOURCES,
				"source entry needs a non-empty path",
				{"source_index": index},
			)
		var path := str(record["path"])
		var resolved := CoursePreviewUtil.resolve_path(path, base_dir)
		if not CoursePreviewUtil.file_exists(resolved):
			return _refuse(
				Refusal.ARTIFACT_MISSING,
				"source file does not exist: %s" % resolved,
				{"source_index": index, "path": path},
			)
		var sha := CoursePreviewUtil.sha256_file(resolved)
		if sha.is_empty():
			return _refuse(
				Refusal.BAD_SOURCES,
				"could not hash source file: %s" % resolved,
				{"source_index": index, "path": path},
			)
		var role := str(record.get("role", "source"))
		var source_record := {
			"path": path,
			"role": role,
			"sha256": sha,
			"byte_count": CoursePreviewUtil.byte_count(resolved),
		}
		source_records.append(source_record)
		source_by_path[path] = source_record

	var artifact_records: Array = []
	var artifact_ids := {}
	for index in range((p_artifacts as Array).size()):
		var entry: Variant = (p_artifacts as Array)[index]
		if typeof(entry) != TYPE_DICTIONARY:
			return _refuse(
				Refusal.BAD_ARTIFACTS,
				"artifact entry must be a dictionary",
				{"artifact_index": index},
			)
		var record: Dictionary = entry
		for key in ["artifact_id", "path", "kind"]:
			if not record.has(key) or str(record[key]).strip_edges().is_empty():
				return _refuse(
					Refusal.BAD_ARTIFACTS,
					"artifact entry needs a non-empty %s" % key,
					{"artifact_index": index},
				)
		var artifact_id := str(record["artifact_id"])
		if artifact_ids.has(artifact_id):
			return _refuse(
				Refusal.BAD_ARTIFACTS,
				"duplicate artifact_id '%s'" % artifact_id,
				{"artifact_index": index},
			)
		artifact_ids[artifact_id] = true
		var path := str(record["path"])
		var resolved := CoursePreviewUtil.resolve_path(path, base_dir)
		if not CoursePreviewUtil.file_exists(resolved):
			return _refuse(
				Refusal.ARTIFACT_MISSING,
				"artifact file does not exist: %s" % resolved,
				{"artifact_id": artifact_id, "path": path},
			)
		var sha := CoursePreviewUtil.sha256_file(resolved)
		if sha.is_empty():
			return _refuse(
				Refusal.BAD_ARTIFACTS,
				"could not hash artifact file: %s" % resolved,
				{"artifact_id": artifact_id, "path": path},
			)

		var source_paths: Array = []
		if record.has("source_paths"):
			if typeof(record["source_paths"]) != TYPE_ARRAY:
				return _refuse(
					Refusal.BAD_ARTIFACTS,
					"artifact source_paths must be an array",
					{"artifact_id": artifact_id},
				)
			for source_path in record["source_paths"]:
				var source_path_string := str(source_path)
				if not source_by_path.has(source_path_string):
					return _refuse(
						Refusal.BAD_ARTIFACTS,
						"artifact source path is not in the source list: %s" % source_path_string,
						{"artifact_id": artifact_id, "path": source_path_string},
					)
				source_paths.append(source_path_string)

		var artifact_record := {
			"artifact_id": artifact_id,
			"path": path,
			"kind": str(record["kind"]),
			"sha256": sha,
			"byte_count": CoursePreviewUtil.byte_count(resolved),
			"source_paths": source_paths.duplicate(),
			"sources": [],
		}
		for source_path in source_paths:
			var source_record: Dictionary = source_by_path[source_path]
			artifact_record["sources"].append({
				"path": source_record["path"],
				"role": source_record["role"],
				"sha256": source_record["sha256"],
			})
		if record.has("width"):
			artifact_record["width"] = int(record["width"])
		if record.has("height"):
			artifact_record["height"] = int(record["height"])
		if record.has("frame_count"):
			artifact_record["frame_count"] = int(record["frame_count"])
		if record.has("description"):
			artifact_record["description"] = str(record["description"])
		artifact_records.append(artifact_record)

	var fragment := {
		"schema": RESULT_SCHEMA,
		"fragment_version": FRAGMENT_VERSION,
		"course_id": str(p_course_id),
		"revision": str(p_revision),
		"generator": {
			"tool": generator_id,
			"engine_version": engine_version,
			"determinism_class": determinism_class,
		},
		"base_dir": ".",
		"fragment_policy": FRAGMENT_POLICY,
		"path_policy": PATH_POLICY,
		"sources": source_records,
		"artifacts": artifact_records,
		"counts": {
			"source_count": source_records.size(),
			"artifact_count": artifact_records.size(),
		},
		"limitations": limitations.duplicate(),
	}
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": fragment["counts"],
		"fragment": fragment,
	}


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"fragment": null,
	}
