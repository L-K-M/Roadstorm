extends RefCounted
## Shared helpers for the course scenery source lab. No rendering or physics.

const Scenery := preload("res://src/course/course_scenery_source.gd")
const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")

const SLUGS: Array = [
	"riviera_run", "alpine_switchback", "emerald_rally",
	"canyon_voltage", "metro_sunset", "stormpeak_finale",
]
const SCHEMA_PATH := "res://schemas/course/course_scenery.schema.json"


class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func _init(p_name: String) -> void:
		name = p_name

	func check(p_condition: bool, p_message: String) -> void:
		checks += 1
		if not p_condition:
			failures.append(p_message)

	func equal(p_actual: Variant, p_expected: Variant, p_message: String) -> void:
		check(p_actual == p_expected, "%s (got %s, expected %s)" % [p_message, str(p_actual), str(p_expected)])

	func result() -> Dictionary:
		return {
			"case": name, "pass": failures.is_empty(), "checks": checks,
			"checks_failed": failures.size(), "failures": failures.duplicate(),
			"measurements": measurements.duplicate(true),
		}


static func recipe_text(p_slug: String) -> String:
	return FileAccess.get_file_as_string("res://content/courses/scenery/%s.json" % p_slug)


static func road_text(p_slug: String) -> String:
	return FileAccess.get_file_as_string("res://content/courses/%s.json" % p_slug)


static func decode(p_text: String) -> Dictionary:
	var value: Variant = JSON.parse_string(p_text)
	assert(typeof(value) == TYPE_DICTIONARY, "lab input must decode to an object")
	return value


## Road document and sampled table from an already decoded road dictionary.
static func road_from_dictionary(p_road: Dictionary, p_spacing_m: float = 2.0) -> Dictionary:
	var parsed := RoadSourceDocument.parse_document(p_road)
	if not bool(parsed["ok"]):
		return {"ok": false, "error": "road refused: " + str(parsed["error"])}
	var sampled := RoadArcSampler.build_uniform_table(parsed["document"], p_spacing_m)
	if not bool(sampled["ok"]):
		return {"ok": false, "error": "sampling refused: " + str(sampled["error"])}
	return {"ok": true, "document": parsed["document"], "table": sampled["table"]}


## Structural parse followed by resolution against a prepared road.
static func run_document(p_recipe: Variant, p_road: Dictionary) -> Dictionary:
	var parsed := Scenery.parse_document(p_recipe)
	if not bool(parsed["ok"]):
		return parsed
	return Scenery.resolve(parsed["recipe"], p_road["document"], p_road["table"])
