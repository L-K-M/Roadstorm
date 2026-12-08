extends SceneTree
## Lab-registry entry for the car catalog lab (`car_catalog` in
## tools/ci/labs.list). It runs the committed CarCatalog loader over the
## committed catalog in the full project and over the negative controls that
## run_validation.py stages, built here from the committed catalog so no
## Python stage is needed. The standard-library Python gate runs separately
## (run_tests.sh, the workflow's contract-suites job).
##
## Also records the catalog's current claims: every entry is `provisional` and
## not `release_included` (see tools/course_catalog_lab/README.md "Status and
## release inclusion"). A deliberate change to those claims must update this
## lab with its evidence.
##
## The nonfinite-source control copies the twelve sources into this lab's own
## user:// directory (the lab runner gives every lab a private one) and alters
## one copy there; committed files are never written.
##
## Prints CAR_CATALOG_LAB_RESULT {...} and CHECKS_TOTAL=<n> CHECKS_FAILED=<k>;
## exits 0 only when every check passes.

const CarCatalog := preload("res://src/data/car_catalog.gd")
const CATALOG_PATH := "res://content/cars/catalog.json"
const SOURCE_ROOT := "res://"
const STAGE_ROOT := "user://car_catalog_lab_stage"

var _checks := 0
var _failures: Array[String] = []
var _cases: Array[Dictionary] = []


func _initialize() -> void:
	var text := FileAccess.get_file_as_string(CATALOG_PATH)
	var committed: Variant = JSON.parse_string(text)
	_check(committed is Dictionary, "committed catalog is a JSON object")
	if committed is Dictionary:
		_committed_cases(text)
		_negative_cases(text, committed)
		_nonfinite_source_case(committed)
	var summary := {
		"checks": _checks, "failed": _failures.size(), "failures": _failures,
		"cases": _cases, "catalog_sha256": FileAccess.get_sha256(CATALOG_PATH),
	}
	print("CAR_CATALOG_LAB_RESULT ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _committed_cases(text: String) -> void:
	var result := CarCatalog.load_catalog(text, SOURCE_ROOT)
	_check(bool(result["ok"]), "committed catalog loads: %s %s" % [result["code"], result["error"]])
	if not bool(result["ok"]):
		return
	var ids: Array[String] = []
	for entry: Dictionary in result["entries"]:
		var car_id := str(entry["car_id"])
		ids.append(car_id)
		# Source bytes, identity, roles and revision are checked by the loader
		# itself; these record what the committed catalog currently claims.
		_check(entry["status"] == CarCatalog.STATUS_PROVISIONAL, car_id + ": status is provisional")
		_check(entry["release_included"] == false, car_id + ": release_included is false")
	_check(ids == CarCatalog.CURRENT_IDS, "declared order is the twelve launch car IDs: " + str(ids))
	var entries: Array = result["entries"]
	_check(CarCatalog.entry_by_id(entries, "car.longshot").get("display_name") == "Longshot", "lookup by ID")
	_check(CarCatalog.entry_by_id(entries, "car.longshot").get("role") == "muscle", "muscle role")
	_check(CarCatalog.entry_by_id(entries, "car.trailbox").get("role") == "rally", "rally role")
	_check(CarCatalog.entry_by_id(entries, "car.balanced_starter").get("role") == "starter", "starter role")
	_check(CarCatalog.entry_by_id(entries, "car.absent").is_empty(), "absent ID is empty")
	_check(CarCatalog.entry_by_id(entries, "car.aerion_gt").is_empty(), "extra provisional recipe is not a member")
	_check(CarCatalog.load_catalog(text, SOURCE_ROOT) == result, "repeated load is identical")
	_cases.append({"name": "committed-catalog", "ok": result["ok"], "entries": ids.size()})


func _negative_cases(text: String, committed: Dictionary) -> void:
	_refused("reordered-catalog", _mutated(committed, func(d: Dictionary) -> void: d["entries"].reverse()), "catalog-order")
	_refused("duplicate-id", _mutated(committed, func(d: Dictionary) -> void: d["entries"][1]["car_id"] = d["entries"][0]["car_id"]), "duplicate-id")
	_refused("stale-hash", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["file_sha256"] = "0".repeat(64)), "stale-hash")
	_refused("path-traversal", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["source_path"] = "content/cars/../PLAN.md"), "source-path")
	_refused("missing-entry", _mutated(committed, func(d: Dictionary) -> void: d["entries"].pop_back()), "catalog-cohort")
	_refused("unknown-status", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["status"] = "approved"), "status")
	_refused("release-included-provisional", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["release_included"] = true), "release-included")
	_refused("duplicate-path", _mutated(committed, func(d: Dictionary) -> void: d["entries"][1]["source_path"] = d["entries"][0]["source_path"]), "duplicate-path")
	_refused("extra-field", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["art"] = "final"), "entry-fields")
	_refused("missing-field", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0].erase("revision")), "entry-fields")
	_refused("unknown-role", _mutated(committed, func(d: Dictionary) -> void: d["entries"][0]["role"] = "hero"), "role")
	_refused("wrong-launch-role", _mutated(committed, func(d: Dictionary) -> void: d["entries"][3]["role"] = "balanced"), "role")
	var compact := JSON.stringify(committed)
	var first_revision := "\"revision\":\"%s\"" % committed["entries"][0]["revision"]
	_check(compact.contains(first_revision), "nonfinite control finds the first revision")
	_refused("nonfinite-NaN", compact.replace(first_revision, "\"revision\":NaN"), "invalid-json")
	# run_validation.py's nonfinite-overflow control (1e999) stays with the
	# Python gate: the engine's number parser prints an "Exponent too high"
	# warning for it, which `ci.sh labs --strict-warnings` would fail on.
	_check(text.contains("\"schema\":"), "duplicate-key control finds the schema key")
	_refused("duplicate-json-key", text.replace("\"schema\":", "\"schema\": \"%s\",\n  \"schema\":" % CarCatalog.SCHEMA), "invalid-json")


## A source whose bytes match its catalog hash but hold a nonfinite number:
## only strict source parsing can refuse it.
func _nonfinite_source_case(committed: Dictionary) -> void:
	var stage := ProjectSettings.globalize_path(STAGE_ROOT)
	var altered_entry := 0
	var altered_sha := ""
	for index in CarCatalog.CURRENT_PATHS.size():
		var relative: String = CarCatalog.CURRENT_PATHS[index]
		var bytes := FileAccess.get_file_as_bytes(SOURCE_ROOT.path_join(relative))
		if index == altered_entry:
			var pattern := RegEx.create_from_string("\"mass_kg\": [0-9]+")
			var source := bytes.get_string_from_utf8()
			var found := pattern.search(source)
			_check(found != null, "nonfinite-source control finds mass_kg")
			if found == null:
				return
			source = source.substr(0, found.get_start()) + "\"mass_kg\": NaN" + source.substr(found.get_end())
			bytes = source.to_utf8_buffer()
			altered_sha = _sha256(bytes)
		DirAccess.make_dir_recursive_absolute(stage.path_join(relative.get_base_dir()))
		var file := FileAccess.open(stage.path_join(relative), FileAccess.WRITE)
		_check(file != null, "stage copy writable: " + relative)
		if file == null:
			return
		file.store_buffer(bytes)
		file.close()
	var document: Dictionary = committed.duplicate(true)
	document["entries"][altered_entry]["file_sha256"] = altered_sha
	var stage_root := stage
	var result := CarCatalog.load_catalog(JSON.stringify(document), stage_root)
	var passed: bool = not bool(result["ok"]) and result["code"] == "source-invalid"
	_check(passed, "nonfinite-source-NaN refused with source-invalid (got ok=%s code=%s)" % [result["ok"], result["code"]])
	_cases.append({"name": "nonfinite-source-NaN", "ok": result["ok"], "code": result["code"]})
	# The committed sources still load from the same stage once restored.
	var restored := FileAccess.open(stage.path_join(CarCatalog.CURRENT_PATHS[altered_entry]), FileAccess.WRITE)
	restored.store_buffer(FileAccess.get_file_as_bytes(SOURCE_ROOT.path_join(CarCatalog.CURRENT_PATHS[altered_entry])))
	restored.close()
	_check(bool(CarCatalog.load_catalog(JSON.stringify(committed), stage_root)["ok"]), "restored stage loads the committed catalog")


func _mutated(committed: Dictionary, mutate: Callable) -> String:
	var document: Dictionary = committed.duplicate(true)
	mutate.call(document)
	return JSON.stringify(document)


func _refused(name: String, text: String, code: String) -> void:
	var result := CarCatalog.load_catalog(text, SOURCE_ROOT)
	var passed: bool = not bool(result["ok"]) and result["code"] == code and not str(result["error"]).is_empty() \
		and (result["entries"] as Array).is_empty()
	_check(passed, "%s refused with %s (got ok=%s code=%s)" % [name, code, result["ok"], result["code"]])
	_cases.append({"name": name, "ok": result["ok"], "code": result["code"]})


func _sha256(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
