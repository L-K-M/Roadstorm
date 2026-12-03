extends SceneTree

## Headless acceptance checks for the committed CarCatalog GDScript loader.
const CarCatalog := preload("res://src/data/car_catalog.gd")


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
		push_error("car-catalog-lab: manifest and result arguments required")
		quit(2)
		return
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	var cases: Array = manifest["cases"]
	var records: Array = []
	var failures: Array = []
	for item in cases:
		var result := CarCatalog.load_catalog(item["text"], item["source_root"])
		var passed: bool = result["ok"] == item["valid"]
		if not item["valid"]:
			passed = passed and result["code"] == item["code"] and not result["error"].is_empty()
		else:
			var ids: Array[String] = []
			for entry in result["entries"]:
				ids.append(entry["car_id"])
			passed = passed and ids == item["expected_ids"]
			passed = passed and CarCatalog.entry_by_id(result["entries"], "car.longshot")["display_name"] == "Longshot"
			passed = passed and CarCatalog.entry_by_id(result["entries"], "car.longshot")["role"] == "muscle"
			passed = passed and CarCatalog.entry_by_id(result["entries"], "car.trailbox")["role"] == "rally"
			passed = passed and CarCatalog.entry_by_id(result["entries"], "car.balanced_starter")["role"] == "starter"
			passed = passed and CarCatalog.entry_by_id(result["entries"], "car.absent").is_empty()
			passed = passed and CarCatalog.entry_by_id(result["entries"], "car.aerion_gt").is_empty()
			passed = passed and CarCatalog.load_catalog(item["text"], item["source_root"]) == result
		if not passed:
			failures.append(item["name"])
		records.append({"name": item["name"], "pass": passed, "ok": result["ok"],
			"code": result["code"], "error": result["error"]})
	var summary := {"pass": failures.is_empty(), "failed": failures.size(),
		"checks": records.size() + 7, "cases": records}
	FileAccess.open(result_path, FileAccess.WRITE).store_string(JSON.stringify(summary, "\t") + "\n")
	print("CAR_CATALOG_LOADER_PASS" if summary["pass"] else "CAR_CATALOG_LOADER_FAIL " + JSON.stringify(failures))
	quit(0 if summary["pass"] else 1)
