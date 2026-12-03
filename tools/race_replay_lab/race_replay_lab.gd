class_name RaceReplayLab
extends RefCounted
## Shared input and identity helpers for the pinned headless replay laboratory.

const SeededRaceLab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const HandlingMapper := preload("res://src/data/handling_recipe_mapper.gd")
const RecipeTuning := preload("res://src/race/race_recipe_tuning.gd")
const Replay := preload("res://src/race/race_replay.gd")


static func load_inputs() -> Dictionary:
	var course := SeededRaceLab.load_course()
	if not bool(course.get("ok", false)):
		return course
	var recipes := SeededRaceLab.load_recipes()
	if not bool(recipes.get("ok", false)):
		return recipes
	var source_text := FileAccess.get_file_as_string("res://content/courses/riviera_run.json")
	var source_parsed: Dictionary = RoadSource.parse_json(source_text)
	if not bool(source_parsed.get("ok", false)):
		return {"ok": false, "error": "committed source identity parse failed"}
	var source_document: Dictionary = source_parsed["document"].to_dictionary()
	var source_identity := {
		"kind": "roadstorm.committed_course_source",
		"schema": str(source_document.get("schema", "")),
		"course_id": str(source_document.get("course_id", "")),
		"revision": str(source_document.get("revision", "")),
		"content_sha256": Replay.content_digest(source_document),
		"simulation_schema": "roadstorm.race_simulation.v1",
		"engine": "4.7.2.stable.official.ed1daf0bf",
		"simulation_scope": "route_local_kinematic",
	}
	var tuning_by_car := {}
	for car_id in recipes["recipes"]:
		var mapped := HandlingMapper.map_handling(recipes["recipes"][car_id])
		if not mapped.is_ok():
			return {"ok": false, "error": "replay handling recipe refused: %s" % car_id}
		var tuning := RecipeTuning.from_handling(mapped.handling)
		if tuning == null:
			return {"ok": false, "error": "replay motor tuning refused: %s" % car_id}
		tuning_by_car[car_id] = tuning
	var tuning_by_id := {}
	var recipe_identities := {}
	for participant in SeededRaceLab.participants(42):
		var participant_id := str(participant["participant_id"])
		var car_id := "car.%s" % participant_id.get_slice(".", 0)
		var recipe: Dictionary = recipes["recipes"][car_id]
		tuning_by_id[participant_id] = tuning_by_car[car_id]
		recipe_identities[participant_id] = {
			"car_id": str(recipe["car_id"]),
			"revision": str(recipe["revision"]),
			"schema_version": str(recipe["schema_version"]),
			"content_sha256": Replay.content_digest(recipe),
		}
	return {
		"ok": true,
		"progress": course["progress"],
		"tuning": tuning_by_id,
		"source_identity": source_identity,
		"recipe_identities": recipe_identities,
	}
