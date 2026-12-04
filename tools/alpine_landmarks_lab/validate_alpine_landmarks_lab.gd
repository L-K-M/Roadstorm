extends SceneTree
## Headless proof of the real Alpine RaceWorld and canonical resolved anchors.
## Run with the pinned Godot binary from a frozen scratch project; see README.

const RaceScene := preload("res://scenes/race.tscn")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const RoadSource := preload("res://src/course/road_source.gd")

var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)

func _bodies(root: Node) -> Array:
	var records: Array = []
	for node in root.find_children("*", "StaticBody3D", true, false):
		var shapes: Array = []
		for child in node.get_children():
			if child is CollisionShape3D:
				shapes.append([child.shape.get_instance_id(), child.transform, child.disabled])
		records.append([node.get_instance_id(), node.collision_layer, node.collision_mask, shapes])
	return records

func _run() -> void:
	var started := Time.get_ticks_usec()
	var world := RaceScene.instantiate() as RaceWorld
	world.set_physics_process(false)
	world.event_config = EventConfig.default_config()
	world.event_config.course_id = "course.alpine_switchback"
	world.event_config.mode = "practice"
	world.event_config.participant_count = 1
	world.event_config.finish_policy = "free_run"
	root.add_child(world)
	current_scene = world
	print("ALPINE_RACE_SETUP_MS ", float(Time.get_ticks_usec() - started) / 1000.0)
	await process_frame
	await process_frame
	check(world.setup_error.is_empty(), "real RaceWorld setup: " + world.setup_error)
	if world.setup_error.is_empty():
		var group: Node3D = world.course_root.get_node_or_null("AlpineAuthoredLandmarks")
		check(group != null, "Alpine landmark root is owned by RaceWorld course")
		if group != null:
			var summary: Dictionary = group.get_meta(&"course_landmark_summary", {})
			var records: Array = summary.get("landmarks", [])
			check(records.size() == 3, "three resolved Alpine landmarks")
			var ids: Array[String] = []
			for record in records:
				ids.append(str(record["landmark_id"]))
				check(int(record["mesh_instances"]) == 1, "one merged mesh: " + str(record["landmark_id"]))
				check(int(record["surfaces"]) > 0 and int(record["surfaces"]) < int(record["primitive_count"]), "material batches reduce submissions")
				check(int(record["collision_bodies"]) == 0, "no landmark collision")
			check(ids == ["alpine_switchback.lm.waterfall", "alpine_switchback.lm.cable_car_line", "alpine_switchback.lm.snow_peaks"], "actual authored anchor IDs")
			check(group.find_children("*", "CollisionShape3D", true, false).is_empty(), "no landmark collision shapes")
			check(group.find_children("*", "StaticBody3D", true, false).is_empty(), "no landmark physics bodies")
			print("ALPINE_LANDMARK_SUMMARY ", JSON.stringify(summary))
			var resolved := Scenery.load_course(
				FileAccess.get_file_as_string("res://content/courses/scenery/alpine_switchback.json"),
				FileAccess.get_file_as_string("res://content/courses/alpine_switchback.json"), Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
			check(bool(resolved["ok"]), "canonical scenery resolves: " + str(resolved.get("error", "")))
			if bool(resolved["ok"]):
				var parsed := RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/alpine_switchback.json"))
				check(bool(parsed["ok"]), "committed road source parses")
				var sampled := Sampler.build_uniform_table(parsed["document"], Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
				var transported := Frames.build_closed_frame_table(sampled["table"])
				check(bool(sampled["ok"]) and bool(transported["ok"]), "canonical 2 m sampling and transport")
				for placement: Dictionary in resolved["resolution"].to_dictionary()["landmarks"]:
					var node: Node3D = group.get_node(String(placement["landmark_id"]).replace(".", "_"))
					var box := AABB()
					var first := true
					for visual: MeshInstance3D in node.get_children():
						var child_box := visual.transform * visual.mesh.get_aabb()
						box = child_box if first else box.merge(child_box)
						first = false
					var along := maxf(absf(box.position.z), absf(box.end.z)) * node.scale.z
					var across := maxf(absf(box.position.x), absf(box.end.x)) * node.scale.x
					var height := box.end.y * node.scale.y
					check(along <= float(placement["along_m"]) / 2.0 + 0.001 and across <= float(placement["across_m"]) / 2.0 + 0.001
						and height <= float(placement["height_m"]) + 0.001, "rendered geometry inside resolved footprint/height: %s (%s,%s,%s)" % [str(placement["landmark_id"]), str(along), str(across), str(height)])
					if placement["side"] == "overhead":
						var local_min := box.position.y * node.scale.y
						check(local_min >= -35.0 + 6.0, "cable line retains at least 6 m overhead clearance")
				var before: Array = _bodies(world.course_root)
				var gate_count := world.progress.gates.size()
				var grid_station: float = world.progress.start_grid.grid_line_station_s
				var rebuilt := Landmarks.build(resolved["resolution"], transported["frame_table"], resolved["recipe"].to_dictionary()["landmarks"])
				check(bool(rebuilt["ok"]), "detached canonical rebuild succeeds")
				if bool(rebuilt["ok"]):
					world.course_root.add_child(rebuilt["root"])
					check(_bodies(world.course_root) == before, "existing body/shape identities, transforms and masks unchanged")
					check(world.progress.gates.size() == gate_count, "gate count unchanged")
					check(is_equal_approx(world.progress.start_grid.grid_line_station_s, grid_station), "grid station unchanged")
					rebuilt["root"].free()
				print("ALPINE_RECIPE_IDENTITY ", JSON.stringify({"recipe": resolved["recipe"].canonical_sha256, "resolution": resolved["resolution"].canonical_sha256}))
	world.return_to_menu()
	for frame in 120:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == "res://scenes/main_menu.tscn":
			break
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)
