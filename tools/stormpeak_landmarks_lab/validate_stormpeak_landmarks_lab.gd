extends SceneTree
## Headless proof for the five Stormpeak Finale landmarks in the real
## Practice RaceWorld. Uses canonical 2 m road frames and the true forward
## tangent for every reported fixed camera target.

const RaceScene := preload("res://scenes/race.tscn")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const RoadSource := preload("res://src/course/road_source.gd")

const COURSE_ID := "course.stormpeak_finale"
const ROOT_NAME := "StormpeakAuthoredLandmarks"
const EXPECTED_IDS := [
	"stormpeak_finale.lm.dam",
	"stormpeak_finale.lm.tunnel_portal",
	"stormpeak_finale.lm.storm_vista",
	"stormpeak_finale.lm.turbine_ridge",
	"stormpeak_finale.lm.summit",
]
const APPROACH_DISTANCES := [420.0, 300.0, 220.0, 160.0, 110.0, 70.0]

var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)

func _vector(value: Vector3) -> Array:
	return [snappedf(value.x, 0.001), snappedf(value.y, 0.001), snappedf(value.z, 0.001)]

func _frame_at(table: Frames.FrameTable, station: float) -> Dictionary:
	var index := clampi(int(round(station / table.sample_spacing_m)), 0, table.frame_count - 1)
	return table.frame(index)

func _world_bounds(node: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	for raw_visual in node.find_children("*", "MeshInstance3D", true, false):
		var visual := raw_visual as MeshInstance3D
		var box := visual.global_transform * visual.mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds

func _local_bounds(node: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	for raw_visual in node.find_children("*", "MeshInstance3D", true, false):
		var visual := raw_visual as MeshInstance3D
		var box := visual.transform * visual.mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds

func _bodies(root: Node) -> Array:
	var records: Array = []
	for node in root.find_children("*", "StaticBody3D", true, false):
		var shapes: Array = []
		for child in node.get_children():
			if child is CollisionShape3D:
				shapes.append([child.shape.get_instance_id(), child.transform, child.disabled])
		records.append([node.get_instance_id(), node.collision_layer, node.collision_mask, shapes])
	return records

func _contains(bounds: AABB, point: Vector3, margin: float = 0.0) -> bool:
	return point.x >= bounds.position.x - margin and point.x <= bounds.end.x + margin \
		and point.y >= bounds.position.y - margin and point.y <= bounds.end.y + margin \
		and point.z >= bounds.position.z - margin and point.z <= bounds.end.z + margin

func _lane_underside(node: Node3D) -> float:
	var lowest := INF
	for visual: MeshInstance3D in node.get_children():
		for surface_index in range(visual.mesh.get_surface_count()):
			var arrays: Array = visual.mesh.surface_get_arrays(surface_index)
			for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
				var point: Vector3 = visual.transform * vertex
				if absf(point.x) <= 10.25 and absf(point.z) <= 6.0:
					lowest = minf(lowest, point.y)
	return lowest

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var world := RaceScene.instantiate() as RaceWorld
	world.set_physics_process(false)
	world.event_config = EventConfig.default_config()
	world.event_config.course_id = COURSE_ID
	world.event_config.mode = "practice"
	world.event_config.participant_count = 1
	world.event_config.finish_policy = "free_run"
	root.add_child(world)
	current_scene = world
	await process_frame
	await process_frame
	check(world.setup_error.is_empty(), "Stormpeak Practice setup: " + world.setup_error)
	check(world._active_event.mode == "practice" and world._active_event.participant_count == 1, "solo Practice configuration")
	if world.setup_error.is_empty():
		var group: Node3D = world.course_root.get_node_or_null(ROOT_NAME)
		check(group != null, "RaceWorld owns Stormpeak landmark root")
		if group != null:
			var summary: Dictionary = group.get_meta(&"course_landmark_summary", {})
			var records: Array = summary.get("landmarks", [])
			var ids: Array[String] = []
			var surfaces := 0
			for record in records:
				ids.append(str(record["landmark_id"]))
				surfaces += int(record["surfaces"]) + int(record.get("animated_surfaces", 0))
				if record["kind"] == "turbine_ridge":
					check(int(record["mesh_instances"]) == 4, "one static mesh plus three rotor meshes")
				else:
					check(int(record["mesh_instances"]) == 1, "one merged mesh: " + str(record["landmark_id"]))
				check(int(record["surfaces"]) > 0 and int(record["surfaces"]) < int(record["primitive_count"]), "material batching: " + str(record["landmark_id"]))
				check(int(record["collision_bodies"]) == 0, "no landmark collision: " + str(record["landmark_id"]))
			check(ids == EXPECTED_IDS, "five actual authored anchor IDs")
			check(int(summary.get("triangles", 0)) > 0 and int(summary.get("triangles", 0)) <= 6000, "<=6000 triangle static bank")
			check(surfaces <= 34, "<=34 total static/animated material surfaces across five landmarks")
			check(group.find_children("*", "CollisionShape3D", true, false).is_empty(), "no collision shapes")
			check(group.find_children("*", "StaticBody3D", true, false).is_empty(), "no physics bodies")
			check(group.find_children("*", "StormpeakTurbineAnimation", true, false).size() == 1, "one turbine animation owner")
			check(group.find_children("*", "GPUParticles3D", true, false).is_empty(), "no particles")
			print("STORMPEAK_LANDMARK_SUMMARY " + JSON.stringify(summary))
			var resolved := Scenery.load_course(FileAccess.get_file_as_string("res://content/courses/scenery/stormpeak_finale.json"), FileAccess.get_file_as_string("res://content/courses/stormpeak_finale.json"), Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
			check(bool(resolved["ok"]), "canonical Stormpeak recipe resolves: " + str(resolved.get("error", "")))
			if bool(resolved["ok"]):
				var road: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/stormpeak_finale.json"))
				check(bool(road["ok"]), "Stormpeak road source parses")
				var sampled := Sampler.build_uniform_table(road["document"], Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
				var transported := Frames.build_closed_frame_table(sampled["table"])
				check(bool(sampled["ok"]) and bool(transported["ok"]), "canonical 2 m sampling and transport")
				var table: Frames.FrameTable = transported["frame_table"]
				var camera := world.get_viewport().get_camera_3d()
				check(camera != null, "actual Practice chase camera available")
				var captures: Array = []
				for placement: Dictionary in resolved["resolution"].to_dictionary()["landmarks"]:
					var landmark_id := str(placement["landmark_id"])
					var node: Node3D = group.get_node(String(landmark_id).replace(".", "_"))
					var box := _local_bounds(node)
					var along := maxf(absf(box.position.z), absf(box.end.z)) * node.scale.z
					var across := maxf(absf(box.position.x), absf(box.end.x)) * node.scale.x
					var height := box.end.y * node.scale.y
					print("STORMPEAK_GEOMETRY_BOUNDS " + JSON.stringify({
						"id": landmark_id, "along_m": snappedf(along, 0.001),
						"across_m": snappedf(across, 0.001), "height_m": snappedf(height, 0.001),
						"limit_along_m": placement["along_m"], "limit_across_m": placement["across_m"],
						"limit_height_m": placement["height_m"], "world_min": _vector(_world_bounds(node).position),
						"world_max": _vector(_world_bounds(node).end),
					}))
					check(along <= float(placement["along_m"]) * 0.5 + 0.001 and across <= float(placement["across_m"]) * 0.5 + 0.001 and height <= float(placement["height_m"]) + 0.001, "inside resolved footprint/height: " + landmark_id)
					if placement["side"] == "overhead":
						var underside := _lane_underside(node)
						print("STORMPEAK_PORTAL_CLEARANCE " + JSON.stringify({"local_underside_y": underside, "declared_clearance_m": 7.5, "corridor_clearance_m": node.get_meta(&"bridge_corridor_clearance_m", -1.0)}))
						check(underside >= -0.001, "portal aperture has no geometry below its clearance plane")
						check(float(node.get_meta(&"bridge_corridor_clearance_m", -1.0)) >= 7.5 - 0.001, "portal clears the sampled road and shoulder envelope")
					else:
						var bottom := float(node.get_meta(&"support_bottom_y_m", 0.0)) * node.scale.y
						check(bottom < -0.001, "side landmark has deliberately grounded support: " + landmark_id)
						# Adjacent terrain/corridor check: no landmark bounds may
						# contain the road, shoulder or 2.5 m verge sample points.
						var local_box := _local_bounds(node)
						var to_local := node.global_transform.affine_inverse()
						var intrusion := false
						var span := float(placement["along_m"]) * 0.5 + 8.0
						for frame: Dictionary in table.frames:
							if absf(float(frame["s"]) - float(placement["anchor_s"])) > span:
								continue
							var half_width := float(frame["width_m"]) * 0.5 + 2.5
							for edge: Vector3 in [frame["position"] - frame["right"] * half_width, frame["position"], frame["position"] + frame["right"] * half_width]:
								if _contains(local_box, to_local * edge, 0.01):
									intrusion = true
						check(not intrusion, "side landmark stays out of adjacent road/terrain corridor: " + landmark_id)
					var target: Vector3 = node.global_position + node.global_basis.y * minf(14.0, maxf(4.0, height * 0.20))
					var visible := false
					var chosen: Dictionary = {}
					for distance: float in APPROACH_DISTANCES:
						var station := wrapf(float(placement["anchor_s"]) - distance, 0.0, table.total_length_m)
						var frame := _frame_at(table, station)
						var eye: Vector3 = frame["position"] + frame["up"] * 2.2
						var forward: Vector3 = frame["forward"]
						if camera != null:
							camera.global_position = eye
							camera.look_at(eye + forward, Vector3.UP)
							var projected := camera.unproject_position(target)
							visible = not camera.is_position_behind(target) and camera.get_viewport().get_visible_rect().has_point(projected)
						chosen = {
							"id": landmark_id, "station_m": snappedf(station, 0.001),
							"eye": _vector(eye), "forward": _vector(forward),
							"fixed_camera_target": _vector(eye + forward), "landmark_target": _vector(target),
							"horizontal_view_offset_deg": snappedf(rad_to_deg(forward.angle_to((target - eye).normalized())), 0.1),
							"distance_m": snappedf(eye.distance_to(target), 0.001), "in_frame": visible,
						}
						if visible:
							break
					captures.append(chosen)
					print("STORMPEAK_ROAD_FORWARD " + JSON.stringify(chosen))
					check(visible, "true road-forward approach frames landmark: " + landmark_id)
				print("STORMPEAK_CAPTURE_TARGETS " + JSON.stringify(captures))
				var before: Array = _bodies(world.course_root)
				var gates := world.progress.gates.size()
				var grid := world.progress.start_grid.grid_line_station_s
				var rebuilt := Landmarks.build(resolved["resolution"], table, resolved["recipe"].to_dictionary()["landmarks"])
				check(bool(rebuilt["ok"]), "detached canonical rebuild succeeds")
				if bool(rebuilt["ok"]):
					world.course_root.add_child(rebuilt["root"])
					check(_bodies(world.course_root) == before, "road body/shape identities and masks unchanged")
					check(world.progress.gates.size() == gates and is_equal_approx(world.progress.start_grid.grid_line_station_s, grid), "gates and grid unchanged")
					rebuilt["root"].free()
				print("STORMPEAK_RECIPE_IDENTITY " + JSON.stringify({"recipe": resolved["recipe"].canonical_sha256, "resolution": resolved["resolution"].canonical_sha256, "road_revision": resolved["resolution"].to_dictionary()["road_revision"]}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	if world.setup_error.is_empty():
		if world.return_to_menu():
			await scene_changed
	else:
		world.queue_free()
	await create_timer(0.30).timeout
	quit(0 if failures.is_empty() else 1)
