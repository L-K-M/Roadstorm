extends SceneTree
## Actual Canyon Voltage Practice checks in a frozen pinned-Godot scratch project.
## No renderer is used; numeric framing and geometry contracts only.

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

func _lane_underside(node: Node3D) -> float:
	var lowest := INF
	for visual: MeshInstance3D in node.get_children():
		for surface_index in range(visual.mesh.get_surface_count()):
			var arrays: Array = visual.mesh.surface_get_arrays(surface_index)
			for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
				var point: Vector3 = visual.transform * vertex * node.scale
				if absf(point.x) <= 12.0:
					lowest = minf(lowest, point.y)
	return lowest

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var world := RaceScene.instantiate() as RaceWorld
	world.set_physics_process(false)
	world.event_config = EventConfig.default_config()
	world.event_config.course_id = "course.canyon_voltage"
	world.event_config.mode = "practice"
	world.event_config.participant_count = 1
	world.event_config.finish_policy = "free_run"
	root.add_child(world)
	current_scene = world
	await process_frame
	await process_frame
	check(world.setup_error.is_empty(), "Canyon Practice setup: " + world.setup_error)
	check(world._active_event.mode == "practice" and world._active_event.participant_count == 1, "solo Practice configuration")
	if not world.setup_error.is_empty():
		print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
		quit(1)
		return
	if world.setup_error.is_empty():
		var group: Node3D = world.course_root.get_node_or_null("CanyonAuthoredLandmarks")
		check(group != null, "RaceWorld owns Canyon landmark root")
		if group != null:
			var summary: Dictionary = group.get_meta(&"course_landmark_summary", {})
			var records: Array = summary.get("landmarks", [])
			check(records.size() == 3, "three resolved landmarks")
			check(int(summary.get("triangles", 0)) > 0 and int(summary.get("triangles", 0)) <= 6000, "proportionate <=6000 triangle bank")
			var total_surfaces := 0
			var total_instances := 0
			for record in records:
				total_surfaces += int(record["surfaces"])
				total_instances += int(record["mesh_instances"])
				check(int(record["mesh_instances"]) == 1 and int(record["mesh_instances"]) == 1, "one scene mesh: " + str(record["landmark_id"]))
				check(int(record["surfaces"]) > 0 and int(record["surfaces"]) < int(record["primitive_count"]), "material batching: " + str(record["landmark_id"]))
				check(int(record["collision_bodies"]) == 0, "no landmark collision")
			check(total_surfaces <= 18 and total_instances == 3, "three scenes / at most 18 material surfaces")
			print("CANYON_LANDMARK_SUMMARY " + JSON.stringify(summary))
			check(group.find_children("*", "CollisionShape3D", true, false).is_empty(), "no collision shapes")
			check(group.find_children("*", "StaticBody3D", true, false).is_empty(), "no physics bodies")
			var bridge: Node3D = group.get_node("canyon_voltage_lm_rail_bridge")
			check(is_equal_approx(float(bridge.get_meta(&"traffic_underside_y_m", -1.0)), 1.0), "traffic underside is 23 m above road origin")
			check(float(bridge.get_meta(&"support_bottom_y_m", 0.0)) <= -60.0, "outside supports terminate in buried canyon footings")
			var resolved := Scenery.load_course(FileAccess.get_file_as_string("res://content/courses/scenery/canyon_voltage.json"), FileAccess.get_file_as_string("res://content/courses/canyon_voltage.json"), Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
			check(bool(resolved["ok"]), "canonical recipe resolves")
			if bool(resolved["ok"]):
				var parsed := RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/canyon_voltage.json"))
				var sampled := Sampler.build_uniform_table(parsed["document"], Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
				var transported := Frames.build_closed_frame_table(sampled["table"])
				check(bool(sampled["ok"]) and bool(transported["ok"]), "canonical road sampling/transport")
				var camera := world.get_viewport().get_camera_3d()
				check(camera != null, "actual chase camera available for numeric framing")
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
					check(along <= float(placement["along_m"]) * 0.5 + 0.001 and across <= float(placement["across_m"]) * 0.5 + 0.001 and height <= float(placement["height_m"]) + 0.001, "rendered footprint/height: %s (%s,%s,%s / %s,%s,%s)" % [str(placement["landmark_id"]), str(along), str(across), str(height), str(placement["along_m"]), str(placement["across_m"]), str(placement["height_m"])])
					if placement["side"] == "overhead":
						check(_lane_underside(bridge) >= 1.0 - 0.001, "cross span clear of lane safety envelope")
						check(float(node.get_meta(&"bridge_corridor_clearance_m", 0.0)) >= 22.0,
							"actual road envelope preserves the declared clearance")
					var table: Array = transported["frame_table"].frames
					var target: Vector3 = node.global_position + Vector3.UP * minf(12.0, height * 0.25)
					var visible := false
					if camera != null:
						for distance in [120.0, 180.0, 240.0, 320.0, 420.0]:
							var station := maxf(0.0, float(placement["anchor_s"]) - float(distance))
							var index := clampi(int(floor(station / transported["frame_table"].sample_spacing_m)), 0, table.size() - 2)
							var frame: Dictionary = table[index]
							var eye: Vector3 = frame["position"] + frame["up"] * 2.2
							var forward: Vector3 = frame["forward"]
							camera.global_position = eye
							camera.look_at(eye + forward, Vector3.UP)
							var projected := camera.unproject_position(target)
							visible = not camera.is_position_behind(target) \
								and camera.get_viewport().get_visible_rect().has_point(projected)
							if visible:
								print("CANYON_ROAD_FORWARD ", JSON.stringify({
									"id": placement["landmark_id"],
									"station_m": float(frame["s"]),
									"view_angle_deg": rad_to_deg(forward.angle_to((target - eye).normalized())),
								}))
								break
					check(visible, "actual road-forward approach has the landmark in frame: " + str(placement["landmark_id"]))
				var before: Array = _bodies(world.course_root)
				var gates := world.progress.gates.size()
				var grid := world.progress.start_grid.grid_line_station_s
				var rebuilt := Landmarks.build(resolved["resolution"], transported["frame_table"], resolved["recipe"].to_dictionary()["landmarks"])
				check(bool(rebuilt["ok"]), "detached canonical rebuild")
				if bool(rebuilt["ok"]):
					world.course_root.add_child(rebuilt["root"])
					check(_bodies(world.course_root) == before, "road bodies/shapes/masks unchanged")
					check(world.progress.gates.size() == gates and is_equal_approx(world.progress.start_grid.grid_line_station_s, grid), "road progress unchanged")
					rebuilt["root"].free()
				print("CANYON_RECIPE_IDENTITY " + JSON.stringify({"recipe": resolved["recipe"].canonical_sha256, "resolution": resolved["resolution"].canonical_sha256}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	world.return_to_menu()
	for frame in 120:
		await process_frame
	quit(0 if failures.is_empty() else 1)
