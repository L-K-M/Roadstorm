extends SceneTree
## Lab-registry entry for the course catalog lab (`course_catalog` in
## tools/ci/labs.list). It runs the committed CourseCatalog loader over the
## committed catalog in the full project and over the negative controls that
## run_validation.py stages, built here from the committed catalog so no
## Python stage is needed. The standard-library Python gate runs separately
## (run_tests.sh, the workflow's contract-suites job).
##
## Also records the catalog's current claims: every entry is `provisional` and
## not `release_included` (see README.md "Status and release inclusion"). A
## deliberate change to those claims must update this lab with its evidence.
##
## Prints COURSE_CATALOG_LAB_RESULT {...} and CHECKS_TOTAL=<n> CHECKS_FAILED=<k>;
## exits 0 only when every check passes.

const CourseCatalog := preload("res://src/course/course_catalog.gd")
const CATALOG_PATH := "res://content/courses/catalog.json"
const SOURCE_ROOT := "res://"

var _checks := 0
var _failures: Array[String] = []
var _cases: Array[Dictionary] = []


func _initialize() -> void:
	var text := FileAccess.get_file_as_string(CATALOG_PATH)
	var committed: Variant = JSON.parse_string(text)
	_check(committed is Dictionary, "committed catalog is a JSON object")
	if committed is Dictionary:
		_committed_cases(text, committed)
		_negative_cases(text, committed)
	var summary := {
		"checks": _checks, "failed": _failures.size(), "failures": _failures,
		"cases": _cases, "catalog_sha256": FileAccess.get_sha256(CATALOG_PATH),
	}
	print("COURSE_CATALOG_LAB_RESULT ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _committed_cases(text: String, committed: Dictionary) -> void:
	var result := CourseCatalog.load_catalog(text, SOURCE_ROOT)
	_check(bool(result["ok"]), "committed catalog loads: %s %s" % [result["code"], result["error"]])
	if not bool(result["ok"]):
		return
	var ids: Array[String] = []
	for entry: Dictionary in result["entries"]:
		ids.append(str(entry["course_id"]))
		var course_id := str(entry["course_id"])
		# Source bytes, identity and revision are checked by the loader itself;
		# these record what the committed catalog currently claims.
		_check(entry["status"] == CourseCatalog.STATUS_PROVISIONAL, course_id + ": status is provisional")
		_check(entry["release_included"] == false, course_id + ": release_included is false")
		_check(not str(entry["display_name"]).is_empty(), course_id + ": display name")
	_check(ids == CourseCatalog.CURRENT_IDS, "declared order is the six current course IDs: " + str(ids))
	_check(CourseCatalog.entry_by_id(result["entries"], "course.canyon_voltage").get("display_name") == "Canyon Voltage",
		"lookup by ID")
	_check(CourseCatalog.entry_by_id(result["entries"], "course.absent").is_empty(), "absent ID is empty")
	_check(CourseCatalog.load_catalog(text, SOURCE_ROOT) == result, "repeated load is identical")
	# Order is declared, not sorted: a reversed catalog stays valid and keeps its order.
	var reversed: Dictionary = committed.duplicate(true)
	reversed["entries"].reverse()
	var reordered := CourseCatalog.load_catalog(JSON.stringify(reversed), SOURCE_ROOT)
	var reversed_ids: Array[String] = CourseCatalog.CURRENT_IDS.duplicate()
	reversed_ids.reverse()
	var reordered_ids: Array[String] = []
	for entry: Dictionary in reordered["entries"]:
		reordered_ids.append(str(entry["course_id"]))
	_check(bool(reordered["ok"]) and reordered_ids == reversed_ids, "reordered catalog keeps its declared order")
	_cases.append({"name": "committed-catalog", "ok": result["ok"], "entries": ids.size()})


func _negative_cases(text: String, committed: Dictionary) -> void:
	_refused("duplicate-id", _mutated(committed, func(d: Dictionary) -> void: d["entries"].append(d["entries"][0].duplicate(true))), "duplicate-id")
	_refused("stale-hash", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["file_sha256"] = "0".repeat(64)), "stale-hash")
	_refused("path-traversal", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["source_path"] = "content/courses/../PLAN.md"), "source-path")
	_refused("missing-entry", _mutated(committed, func(d: Dictionary) -> void: d["entries"].pop_back()), "catalog-cohort")
	_refused("unknown-status", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["status"] = "approved"), "status")
	_refused("release-included-provisional", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["release_included"] = true), "release-included")
	_refused("extra-field", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["art"] = "final"), "entry-fields")
	_refused("missing-field", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0].erase("revision")), "entry-fields")
	var compact := JSON.stringify(committed)
	var first_revision := "\"revision\":\"%s\"" % committed["entries"][0]["revision"]
	_check(compact.contains(first_revision), "nonfinite control finds the first revision")
	_refused("nonfinite", compact.replace(first_revision, "\"revision\":NaN"), "invalid-json")
	_check(text.contains("\"schema\":"), "duplicate-key control finds the schema key")
	_refused("duplicate-json-key", text.replace("\"schema\":", "\"schema\": \"%s\",\n  \"schema\":" % CourseCatalog.SCHEMA), "invalid-json")


func _mutated(committed: Dictionary, mutate: Callable) -> String:
	var document: Dictionary = committed.duplicate(true)
	mutate.call(document)
	return JSON.stringify(document)


func _refused(name: String, text: String, code: String) -> void:
	var result := CourseCatalog.load_catalog(text, SOURCE_ROOT)
	var passed: bool = not bool(result["ok"]) and result["code"] == code and not str(result["error"]).is_empty() \
		and (result["entries"] as Array).is_empty()
	_check(passed, "%s refused with %s (got ok=%s code=%s)" % [name, code, result["ok"], result["code"]])
	_cases.append({"name": name, "ok": result["ok"], "code": result["code"]})


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
