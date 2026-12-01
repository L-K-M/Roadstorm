class_name CourseClearanceLabChecks
extends RefCounted
## Riviera clearance cohort and negative controls. No rendering or physics.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")
const CourseClearance := preload("res://src/course/course_clearance.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")

const RIVIERA_PATH := "res://content/courses/riviera_run.json"
const CAR_PATHS: Array = [
	"res://content/cars/starter/comet.json",
	"res://content/cars/starter/slidewinder.json",
	"res://content/cars/starter/sparrow.json",
]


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
		check(actual == expected, "%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func result() -> Dictionary:
		return {"case": name, "pass": failures.is_empty(), "checks": checks,
			"checks_failed": failures.size(), "failures": failures.duplicate(),
			"measurements": measurements.duplicate()}


var case_results: Array[Dictionary] = []
var total_checks := 0
var total_failures := 0


func run_all() -> Dictionary:
	for call in [
		Callable(self, "_case_riviera"), Callable(self, "_case_determinism"),
		Callable(self, "_case_over_wide"), Callable(self, "_case_scenery"),
		Callable(self, "_case_illegal_anchor"), Callable(self, "_case_bad_inputs"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print("COURSE_CLEARANCE_LAB_CASE ", JSON.stringify({
			"case": result["case"], "checks": result["checks"],
			"checks_failed": result["checks_failed"], "pass": result["pass"],
			"failures": result["failures"],
		}))
	return {
		"schema": "roadstorm.course_clearance_lab.summary.v1",
		"pass": total_failures == 0, "cases": case_results.size(),
		"cases_passed": case_results.size() - _failed_count(),
		"checks": total_checks, "checks_failed": total_failures,
		"case_results": case_results.duplicate(),
	}


func _failed_count() -> int:
	var count := 0
	for result in case_results:
		if not bool(result["pass"]):
			count += 1
	return count


static func load_cars() -> Array:
	var cars: Array = []
	for path in CAR_PATHS:
		var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			cars.append(parsed)
	return cars


func _case_riviera() -> Dictionary:
	var case := Case.new()
	case.name = "riviera_starter_cars"
	var table := _riviera_table()
	case.check(table != null, "Riviera frame table builds")
	if table == null:
		return case.result()
	var baked: Dictionary = CourseSceneBaker.bake(table)
	case.check(bool(baked.get("ok", false)), "Riviera scene description bakes")
	if not bool(baked.get("ok", false)):
		return case.result()
	var result: Dictionary = CourseClearance.validate(baked["scene"], load_cars())
	case.check(bool(result.get("ok", false)), "starter cars pass clearance: " + str(result.get("error", "")) + " " + JSON.stringify(result.get("diagnostic", {}).get("failures", [])))
	var report: CourseClearance.Clearance = result["clearance"]
	if report != null:
		var summary := report.summary()
		case.equal(summary["car_count"], 3, "three cars checked")
		case.equal(summary["by_kind"].get("car/grid_footprint", {}).get("checks", 0), 24, "8 grid slots per car")
		case.equal(summary["by_kind"].get("car/anchor_footprint", {}).get("checks", 0), 222, "74 anchors per car")
		case.equal(summary["by_kind"].get("car/anchor_recovery", {}).get("checks", 0), 222, "74 recovery checks per car")
		case.equal(summary["by_kind"].get("car/gate_corridor", {}).get("checks", 0), 114, "38 gates per car")
		case.equal(summary["check_count"], 584, "582 car checks plus 2 authored scenery checks")
		case.equal(summary["failure_count"], 0, "no clearance failures")
		case.measurements["summary"] = summary
	return case.result()


func _case_determinism() -> Dictionary:
	var case := Case.new()
	case.name = "determinism_and_copy_safety"
	var table := _riviera_table()
	if table == null:
		case.check(false, "table builds")
		return case.result()
	var scene: CourseSceneBaker.SceneDescription = CourseSceneBaker.bake(table)["scene"]
	var cars := load_cars()
	var first: Dictionary = CourseClearance.validate(scene, cars)
	var second: Dictionary = CourseClearance.validate(scene, cars)
	case.equal(JSON.stringify(first["diagnostic"]), JSON.stringify(second["diagnostic"]), "repeat summary is byte-identical")
	var copy: Array = first["clearance"].checks
	copy[0]["pass"] = false
	case.check(bool(first["clearance"].checks[0]["pass"]), "check copies cannot mutate the report")
	var report_copy: Dictionary = first["clearance"].to_dictionary()
	report_copy["checks"].clear()
	case.equal(first["clearance"].check_count, second["clearance"].check_count, "dictionary copies cannot mutate the report")
	return case.result()


func _case_over_wide() -> Dictionary:
	var case := Case.new()
	case.name = "negative_over_wide_car"
	var scene: CourseSceneBaker.SceneDescription = CourseSceneBaker.bake(_riviera_table())["scene"]
	var cars := load_cars()
	cars[0]["dimensions"]["width_m"] = 40.0
	var result: Dictionary = CourseClearance.validate(scene, cars)
	case.check(not bool(result.get("ok", true)), "over-wide car is refused")
	var summary: Dictionary = result["diagnostic"]
	case.check(int(summary.get("failure_count", 0)) >= 120, "over-wide car fails grid, anchor and gate checks")
	case.check(summary.get("failures_by_code", {}).has("grid_outside_corridor"), "stable grid failure code")
	case.check(summary.get("failures_by_code", {}).has("gate_outside_corridor"), "stable gate failure code")
	return case.result()


func _case_scenery() -> Dictionary:
	var case := Case.new()
	case.name = "negative_intruding_scenery_bound"
	var table := _riviera_table()
	var scene: CourseSceneBaker.SceneDescription = CourseSceneBaker.bake(table)["scene"]
	var frame: Dictionary = table.frame(0)
	# A world-space box around the first road centre, not a rendered object.
	var center: Vector3 = frame["position"]
	var corners := PackedVector3Array()
	for x in [-1.0, 1.0]:
		for y in [-1.0, 1.0]:
			for z in [-1.0, 1.0]:
				corners.append(center + Vector3(x, y, z))
	var indices := [0, 4, 6, 0, 6, 2, 1, 3, 7, 1, 7, 5, 0, 1, 5, 0, 5, 4,
		2, 6, 7, 2, 7, 3, 0, 2, 3, 0, 3, 1, 4, 5, 7, 4, 7, 6]
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var surface_ids := PackedInt32Array()
	for corner in corners:
		normals.append(Vector3.UP)
		uvs.append(Vector2.ZERO)
		surface_ids.append(0)
	var mesh := CourseGeneratorMesh.make(corners, normals, uvs, indices, surface_ids, ["intruder"])
	var intruder := CourseGeneratorElement.make("test_intruder", "test", [mesh],
		["near"], [100.0], 100.0, [{"transform": Transform3D(), "variation": 0}])
	var elements: Dictionary = scene.elements
	elements["sign"] = intruder
	# Reuse the committed scene container to replace one element without
	# changing the route, markers or any other geometry.
	var altered := CourseSceneBaker.SceneDescription.make(
		scene.course_id, scene.revision, scene.closed, scene.source, scene.nodes,
		scene.to_dictionary()["collision"], scene.markers, scene.bounds, elements, scene.shapes,
		scene.strip_bake, scene.progress, scene.generator_results, scene.to_dictionary()["policies"])
	var result: Dictionary = CourseClearance.validate(altered, load_cars())
	case.check(not bool(result.get("ok", true)), "intruding scenery is refused")
	case.equal(result["diagnostic"]["failures_by_code"].get("scenery_intrusion", 0), 1, "exactly one stable scenery intrusion")
	return case.result()


func _case_illegal_anchor() -> Dictionary:
	var case := Case.new()
	case.name = "negative_illegal_anchor"
	var scene: CourseSceneBaker.SceneDescription = CourseSceneBaker.bake(_riviera_table())["scene"]
	var result: Dictionary = CourseClearance.validate(scene, load_cars(), {
		CourseClearance.OPTION_ANCHOR_RECOVERY_OVERRIDES: {0: {"recovery_direction": "forward"}},
	})
	case.check(not bool(result.get("ok", true)), "illegal recovery direction is refused")
	case.equal(result["diagnostic"]["failures_by_code"].get("anchor_recovery_direction", 0), 3, "one illegal recovery check per car")
	return case.result()


func _case_bad_inputs() -> Dictionary:
	var case := Case.new()
	case.name = "invalid_inputs"
	case.equal(CourseClearance.validate(null, []).get("code_name"), "bad_scene", "null scene code")
	case.equal(CourseClearance.validate({}, []).get("code_name"), "bad_scene", "non-scene code")
	var table := _riviera_table()
	if table == null:
		case.check(false, "table builds")
		return case.result()
	var scene: CourseSceneBaker.SceneDescription = CourseSceneBaker.bake(table)["scene"]
	case.equal(CourseClearance.validate(scene, []).get("code_name"), "bad_cars", "empty cars code")
	var duplicate := load_cars()
	duplicate.append(duplicate[0])
	case.equal(CourseClearance.validate(scene, duplicate).get("code_name"), "bad_cars", "duplicate car id code")
	var invalid := load_cars()
	invalid[0]["dimensions"]["width_m"] = -1.0
	case.equal(CourseClearance.validate(scene, invalid).get("code_name"), "bad_cars", "invalid dimension code")
	case.equal(CourseClearance.validate(scene, load_cars(), {"typo": 1}).get("code_name"), "bad_options", "unknown option code")
	return case.result()


static func _riviera_table() -> RoadTransportFrame.FrameTable:
	var parsed: Dictionary = RoadSourceDocument.parse_json(FileAccess.get_file_as_string(RIVIERA_PATH))
	if not bool(parsed.get("ok", false)):
		return null
	var sampled: Dictionary = RoadArcSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return null
	var built: Dictionary = RoadTransportFrame.build_closed_frame_table(sampled["table"])
	return built["frame_table"] if bool(built.get("ok", false)) else null
