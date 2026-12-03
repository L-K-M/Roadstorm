extends SceneTree

## Headless acceptance checks for the committed CourseCatalog GDScript loader.
const CourseCatalog := preload("res://src/course/course_catalog.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var manifest_path := ""
	var result_path := ""
	for arg in args:
		if arg.begins_with("--manifest="):
			manifest_path = arg.trim_prefix("--manifest=")
		elif arg.begins_with("--result="):
			result_path = arg.trim_prefix("--result=")
	if manifest_path.is_empty() or result_path.is_empty():
		push_error("course-catalog-lab: manifest and result arguments required")
		quit(2)
		return
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	var cases: Array = manifest["cases"]
	var records: Array = []
	var failures: Array = []
	for item in cases:
		var result := CourseCatalog.load_catalog(item["text"], item["source_root"])
		var passed: bool = result["ok"] == item["valid"]
		if not item["valid"]:
			passed = passed and result["code"] == item["code"] and not result["error"].is_empty()
		else:
			var ids: Array[String] = []
			for entry in result["entries"]:
				ids.append(entry["course_id"])
			passed = passed and ids == item["expected_ids"]
			passed = passed and CourseCatalog.entry_by_id(result["entries"], "course.canyon_voltage")["display_name"] == "Canyon Voltage"
			passed = passed and CourseCatalog.entry_by_id(result["entries"], "course.absent").is_empty()
			passed = passed and CourseCatalog.load_catalog(item["text"], item["source_root"]) == result
		if not passed:
			failures.append(item["name"])
		records.append({"name": item["name"], "pass": passed, "ok": result["ok"],
			"code": result["code"], "error": result["error"]})
	# Order is declared, not sorted; reversing entries remains valid and lookups agree.
	var original: Dictionary = manifest["catalog"]
	var reversed := original.duplicate(true)
	reversed["entries"].reverse()
	var reordered := CourseCatalog.load_catalog(JSON.stringify(reversed), manifest["source_root"])
	var reverse_ok: bool = reordered["ok"] and reordered["entries"][0]["course_id"] == "course.stormpeak_finale"
	reverse_ok = reverse_ok and CourseCatalog.entry_by_id(reordered["entries"], "course.riviera_run")["display_name"] == "Riviera Run"
	if not reverse_ok:
		failures.append("reordered-valid-lookup")
	var summary := {"pass": failures.is_empty(), "failed": failures.size(),
		"checks": records.size() + 1, "cases": records,
		"reordered_valid_lookup": reverse_ok}
	FileAccess.open(result_path, FileAccess.WRITE).store_string(JSON.stringify(summary, "\t") + "\n")
	print("COURSE_CATALOADER_PASS" if summary["pass"] else "COURSE_CATALOADER_FAIL " + JSON.stringify(failures))
	quit(0 if summary["pass"] else 1)
