extends SceneTree
## Headless proof of actual RaceWorld Riviera landmark integration.

const RaceScene := preload("res://scenes/race.tscn")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")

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
	root.add_child(world)
	current_scene = world
	print("RIVIERA_RACE_SETUP_MS ", float(Time.get_ticks_usec() - started) / 1000.0)
	await process_frame
	await process_frame
	check(world.setup_error.is_empty(), "RaceWorld setup: " + world.setup_error)
	if world.setup_error.is_empty():
		var group: Node3D = world.course_root.get_node_or_null(Landmarks.ROOT_NAME)
		check(group != null, "authored landmark root is inside real RaceWorld course")
		if group != null:
			var summary: Dictionary = group.get_meta(&"course_landmark_summary", {})
			check(summary.get("landmarks", []).size() == 3, "exactly three authored landmarks")
			var ids: Array[String] = []
			for record in summary.get("landmarks", []):
				ids.append(str(record["landmark_id"]))
				check(int(record["mesh_instances"]) == 1, "one merged mesh: " + str(record["landmark_id"]))
				check(int(record["surfaces"]) > 0 and int(record["surfaces"]) < int(record["primitive_count"]),
					"material batches reduce draw submissions: " + str(record["landmark_id"]))
				check(group.get_node_or_null(str(record["landmark_id"]).replace(".", "_")) != null, "unique authored scene node: " + str(record["landmark_id"]))
			check(ids == ["riviera.lm.marina", "riviera.lm.village_terraces", "riviera.lm.cliff_tunnel_portal"], "authored station identities")
			check(group.find_children("*", "CollisionShape3D", true, false).is_empty(), "landmarks own no collision shapes")
			check(group.find_children("*", "StaticBody3D", true, false).is_empty(), "landmarks own no physics bodies")
			print("RIVIERA_LANDMARK_SUMMARY ", JSON.stringify(summary))
			var before: Array = _bodies(world.course_root)
			var gate_count := world.progress.gates.size()
			var grid_station: float = world.progress.start_grid.grid_line_station_s
			var road: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
			check(bool(road["ok"]), "canonical scenery source parses")
			# Re-resolve through the same canonical 2 m corridor pipeline as RaceWorld.
			var resolved := Scenery.load_course(
				FileAccess.get_file_as_string("res://content/courses/scenery/riviera_run.json"),
				FileAccess.get_file_as_string("res://content/courses/riviera_run.json"), Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
			check(bool(resolved["ok"]), "canonical scenery resolves: " + str(resolved.get("error", "")))
			if bool(resolved["ok"]):
				var road_parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
				var sampled: Dictionary = Sampler.build_uniform_table(road_parsed["document"], Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
				# Resolution and landmark transport share canonical 2 m samples.
				var transported: Dictionary = Frames.build_closed_frame_table(sampled["table"])
				check(bool(sampled["ok"]) and bool(transported["ok"]), "canonical source and frame rebuild")
				var authored: Array = resolved["resolution"].to_dictionary()["landmarks"]
				for placement: Dictionary in authored:
					if placement["kind"] not in ["marina", "village"]:
						continue
					var node: Node3D = group.get_node(String(placement["landmark_id"]).replace(".", "_"))
					var box := AABB()
					for visual: MeshInstance3D in node.get_children():
						box = box.merge(visual.transform * visual.get_aabb())
					var along := maxf(absf(box.position.z), absf(box.end.z)) * node.scale.z
					var across := maxf(absf(box.position.x), absf(box.end.x)) * node.scale.x
					check(along <= float(placement["along_m"]) / 2.0 + 0.001
						and across <= float(placement["across_m"]) / 2.0 + 0.001,
						"rendered geometry stays in the resolved footprint for " + str(placement["landmark_id"]))
				var portal_summary: Dictionary = summary["landmarks"][2]
				var portal_frame: Dictionary = transported["frame_table"].frame(int(portal_summary["anchor_s"] / Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M))
				var clearance := (portal_summary["position"] as Vector3).dot(portal_frame["up"]) - (portal_frame["position"] as Vector3).dot(portal_frame["up"])
				print("RIVIERA_PORTAL_CLEARANCE ", clearance)
				check(absf(clearance - 7.0) < 0.001, "portal underside preserves authored 7 m clearance")
				var rebuilt := Landmarks.build(resolved["resolution"], transported["frame_table"], resolved["recipe"].to_dictionary()["landmarks"])
				check(bool(rebuilt["ok"]), "detached rebuild succeeds")
				if bool(rebuilt["ok"]):
					world.course_root.add_child(rebuilt["root"])
					check(_bodies(world.course_root) == before, "all existing body/shape identities, transforms and masks unchanged")
					check(world.progress.gates.size() == gate_count, "checkpoint count unchanged")
					check(is_equal_approx(world.progress.start_grid.grid_line_station_s, grid_station), "grid station unchanged")
					rebuilt["root"].free()
				print("RIVIERA_RECIPE_IDENTITY ", JSON.stringify({"recipe": resolved["recipe"].canonical_sha256, "resolution": resolved["resolution"].canonical_sha256, "road": resolved["resolution"].to_dictionary()["road_revision"]}))
	world.return_to_menu()
	for frame in 120:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == "res://scenes/main_menu.tscn":
			break
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)
