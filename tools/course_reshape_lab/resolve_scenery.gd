extends SceneTree
## Author aid: resolve each named course's scenery recipe against its road and
## build its authored landmarks, printing a compact RESHAPE_SCENERY line per
## course. Usage after `--`: course slugs (for example `alpine_switchback`).
## Exits 0 only when every recipe resolves and every landmark builds.
## Laboratory aid only; the committed evidence lives in the course labs.

const Scenery := preload("res://src/course/course_scenery_source.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const LandmarkBuilder := preload("res://src/course/course_landmark_builder.gd")


func _initialize() -> void:
	var all_ok := true
	for slug in OS.get_cmdline_user_args():
		var scenery_text := FileAccess.get_file_as_string("res://content/courses/scenery/%s.json" % slug)
		var road_text := FileAccess.get_file_as_string("res://content/courses/%s.json" % slug)
		var resolved := Scenery.load_course(scenery_text, road_text)
		if not bool(resolved["ok"]):
			all_ok = false
			print("RESHAPE_SCENERY ", JSON.stringify({"slug": slug, "ok": false, "error": str(resolved["error"]),
				"diagnostic": resolved.get("diagnostic", {})}))
			continue
		var resolution: Dictionary = resolved["resolution"].to_dictionary()
		var landmarks: Array = []
		for landmark in resolution["landmarks"]:
			landmarks.append({"id": landmark["landmark_id"], "anchor_s": snappedf(float(landmark["anchor_s"]), 0.1),
				"center_xz": [snappedf(float(landmark["center_xz"][0]), 0.1), snappedf(float(landmark["center_xz"][1]), 0.1)],
				"heading_deg": snappedf(float(landmark["heading_deg"]), 0.1)})
		var road: RoadSourceDocument = RoadSource.parse_json(road_text)["document"]
		var built := LandmarkBuilder.build_for_course(scenery_text, road)
		if not bool(built["ok"]):
			all_ok = false
		elif built["root"] != null:
			(built["root"] as Node).free()
		print("RESHAPE_SCENERY ", JSON.stringify({
			"slug": slug, "ok": true, "warnings": resolution["warnings"], "landmarks": landmarks,
			"signs": (resolution["signs"] as Array).map(func(sign): return [sign["decision_id"], snappedf(float(sign["decision_s"]), 0.1), sign["direction"], snappedf(float(sign["heading_change_deg"]), 0.1)]),
			"gates": (resolution["race_layout"]["gate_stations_m"] as Array).size(),
			"landmarks_built": bool(built["ok"]), "landmark_error": str(built.get("error", "")),
		}))
	quit(0 if all_ok else 1)
