extends SceneTree
## Actual Metro Sunset Practice checks with pinned Godot. Numeric framing only;
## capture rendering and GUI remain with the coordinator. The sign gantry also
## gets vertex-level clearance, cull, refusal and rebuild-determinism checks.

const RaceScene := preload("res://scenes/race.tscn")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const Geometry := preload("res://tools/course_landmarks_common/landmark_geometry_checks.gd")
const MetroGeometry := preload("res://src/course/metro_landmark_geometry.gd")
const COURSE_ID := "course.metro_sunset"
const ROOT_NAME := "MetroAuthoredLandmarks"
const EXPECTED_IDS := [
	"metro_sunset.lm.container_cranes",
	"metro_sunset.lm.suspension_towers",
	"metro_sunset.lm.skyline",
	"metro_sunset.lm.sign_gantry",
]
## The gantry follows a corner, so it is framed from nearer stations.
const FRAMING_DISTANCES := {"metro_sunset.lm.sign_gantry": [60.0, 90.0, 120.0, 180.0]}
const CAPTURE_OFFSETS := {
	"metro_sunset.lm.container_cranes": [-420.0, -180.0],
	"metro_sunset.lm.suspension_towers": [-600.0, -180.0],
	"metro_sunset.lm.skyline": [-840.0, -420.0],
	"metro_sunset.lm.sign_gantry": [-150.0, -60.0],
}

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

func _local_bounds(node: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	var scale := Transform3D(Basis.from_scale(node.scale), Vector3.ZERO)
	for visual: MeshInstance3D in node.get_children():
		var child_box := scale * visual.transform * visual.mesh.get_aabb()
		bounds = child_box if first else bounds.merge(child_box)
		first = false
	return bounds

func _world_bounds(node: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	for visual: MeshInstance3D in node.get_children():
		var child_box := node.global_transform * visual.transform * visual.mesh.get_aabb()
		bounds = child_box if first else bounds.merge(child_box)
		first = false
	return bounds

func _frame_at(table: Frames.FrameTable, station: float) -> Dictionary:
	var wrapped := wrapf(station, 0.0, table.total_length_m)
	var index := clampi(int(round(wrapped / table.sample_spacing_m)), 0, table.frame_count - 1)
	return table.frame(index)

func _vector_record(value: Vector3) -> Array:
	return [snappedf(value.x, 0.001), snappedf(value.y, 0.001), snappedf(value.z, 0.001)]

func _target(node: Node3D, landmark_id: String) -> Vector3:
	if landmark_id == EXPECTED_IDS[0]:
		return node.to_global(Vector3(8.0, 18.0, 0.0))
	if landmark_id == EXPECTED_IDS[1]:
		return node.to_global(Vector3(0.0, 28.0, 0.0))
	if landmark_id == EXPECTED_IDS[3]:
		return node.to_global(Vector3(0.0, 1.65, 0.9))
	return node.to_global(Vector3(150.0, 100.0, 0.0))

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
	check(world.setup_error.is_empty(), "actual Metro Practice setup: " + world.setup_error)
	check(world._active_event.mode == "practice" and world._active_event.participant_count == 1, "solo Practice configuration")
	if world.setup_error.is_empty():
		var group: Node3D = world.course_root.get_node_or_null(ROOT_NAME)
		check(group != null, "RaceWorld owns Metro landmark root")
		if group != null:
			var summary: Dictionary = group.get_meta(&"course_landmark_summary", {})
			var records: Array = summary.get("landmarks", [])
			var ids: Array[String] = []
			for record in records:
				ids.append(str(record["landmark_id"]))
				check(int(record["mesh_instances"]) == 1, "one merged scene mesh: " + str(record["landmark_id"]))
				check(int(record["surfaces"]) > 0 and int(record["surfaces"]) < int(record["primitive_count"]), "material batching: " + str(record["landmark_id"]))
				check(int(record["collision_bodies"]) == 0, "no landmark collision: " + str(record["landmark_id"]))
			check(ids == EXPECTED_IDS, "exactly the four intended static authored landmarks")
			check(group.find_children("*", "CollisionShape3D", true, false).is_empty(), "no collision shapes")
			check(group.find_children("*", "StaticBody3D", true, false).is_empty(), "no physics bodies")
			check(group.find_children("*", "AnimationPlayer", true, false).is_empty(), "no runtime animation owner")
			check(group.find_children("*", "GPUParticles3D", true, false).is_empty(), "no particle clutter")
			check(int(summary.get("triangles", 0)) > 0 and int(summary.get("triangles", 0)) <= 9000, "proportionate static triangle bank")
			print("METRO_LANDMARK_SUMMARY " + JSON.stringify(summary))
			var resolved := Scenery.load_course(
				FileAccess.get_file_as_string("res://content/courses/scenery/metro_sunset.json"),
				FileAccess.get_file_as_string("res://content/courses/metro_sunset.json"), Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
			check(bool(resolved["ok"]), "canonical Metro recipe resolves: " + str(resolved.get("error", "")))
			if bool(resolved["ok"]):
				var road: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/metro_sunset.json"))
				check(bool(road["ok"]), "committed Metro road source parses")
				var sampled := Sampler.build_uniform_table(road["document"], Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
				var transported := Frames.build_closed_frame_table(sampled["table"])
				check(bool(sampled["ok"]) and bool(transported["ok"]), "canonical 2 m road sampling/transport")
				var anchors: Dictionary = {}
				var placements: Dictionary = {}
				for placement: Dictionary in resolved["resolution"].to_dictionary()["landmarks"]:
					var landmark_id := str(placement["landmark_id"])
					anchors[landmark_id] = float(placement["anchor_s"])
					placements[landmark_id] = placement
				for landmark_id in EXPECTED_IDS:
					var node: Node3D = group.get_node(String(landmark_id).replace(".", "_"))
					var placement: Dictionary = placements[landmark_id]
					var box := _local_bounds(node)
					var along := maxf(absf(box.position.z), absf(box.end.z))
					var across := maxf(absf(box.position.x), absf(box.end.x))
					var height := box.end.y
					print("METRO_GEOMETRY_BOUNDS " + JSON.stringify({
						"id": landmark_id, "along_m": snappedf(along, 0.001), "across_m": snappedf(across, 0.001),
						"height_m": snappedf(height, 0.001), "limit_along_m": float(placement["along_m"]),
						"limit_across_m": float(placement["across_m"]), "limit_height_m": float(placement["height_m"]),
						"world_min": _vector_record(_world_bounds(node).position), "world_max": _vector_record(_world_bounds(node).end),
					}))
					check(along <= float(placement["along_m"]) * 0.5 + 0.001 and across <= float(placement["across_m"]) * 0.5 + 0.001
						and height <= float(placement["height_m"]) + 0.001, "rendered bounds inside authored footprint/height: " + landmark_id)
					if landmark_id == EXPECTED_IDS[0]:
						check(box.position.y >= -MetroGeometry.HARBOUR_WATER_BELOW_DATUM_M - 1.001,
							"quay wall and ship hull reach at most 1 m under the harbour water")
						check(is_equal_approx(float(node.get_meta(&"support_bottom_y_m", 1.0)), -14.0) == false, "harbour has no buried bridge supports")
					if landmark_id == EXPECTED_IDS[1]:
						var clearance: float = node.get_meta(&"bridge_corridor_clearance_m", -1.0)
						print("METRO_BRIDGE_CLEARANCE ", snappedf(clearance, 0.001))
						check(clearance >= 12.0 - 0.001, "each bridge geometry piece clears the individual road/shoulder envelope")
						check(is_equal_approx(float(node.get_meta(&"support_bottom_y_m", 0.0)), -14.0), "bridge tower feet terminate below the road plane")
						check(is_equal_approx(float(node.get_meta(&"traffic_underside_y_m", -1.0)), 0.3), "lowest traffic surface preserves a 0.3 m local margin")
						check(height - float(node.get_meta(&"support_bottom_y_m", 0.0)) <= float(placement["height_m"]) + 0.001, "ground-to-crown height respects authored 80 m")
					if landmark_id == EXPECTED_IDS[2]:
						check(box.position.y >= -2.001, "skyline ground slab is grounded with a buried base")
					if landmark_id == EXPECTED_IDS[3]:
						_check_gantry(group, node, placement, _authored(resolved["recipe"].to_dictionary()["landmarks"], landmark_id),
							transported["frame_table"], resolved["resolution"], resolved["recipe"].to_dictionary()["landmarks"])
				var camera := world.get_viewport().get_camera_3d()
				check(camera != null, "actual Practice chase camera available")
				if camera != null:
					var original := camera.global_transform
					for landmark_id in EXPECTED_IDS:
						var node: Node3D = group.get_node(String(landmark_id).replace(".", "_"))
						var anchor := float(anchors[landmark_id])
						var target := _target(node, landmark_id)
						var visible := false
						var view_offset := INF
						for distance: float in FRAMING_DISTANCES.get(landmark_id, [180.0, 300.0, 420.0, 600.0, 900.0, 1200.0]):
							var frame := _frame_at(transported["frame_table"], anchor - distance)
							var eye: Vector3 = frame["position"] + frame["up"] * 1.7
							var tangent: Vector3 = frame["forward"]
							camera.global_position = eye
							camera.look_at(eye + tangent, Vector3.UP)
							var projected := camera.unproject_position(target)
							view_offset = rad_to_deg(tangent.angle_to((target - eye).normalized()))
							if not camera.is_position_behind(target) and camera.get_viewport().get_visible_rect().has_point(projected):
								visible = true
								print("METRO_ROAD_FORWARD " + JSON.stringify({"id": landmark_id, "station_m": snappedf(float(frame["s"]), 0.001),
									"tangent": _vector_record(tangent), "view_angle_deg": snappedf(view_offset, 0.1), "distance_m": snappedf(eye.distance_to(target), 0.001)}))
								break
						check(visible, "landmark is in frame along the measured road tangent: " + landmark_id)
						check(view_offset < 65.0, "road-tangent view angle is readable: " + landmark_id)
					camera.global_transform = original
				var captures: Array = []
				for landmark_id in EXPECTED_IDS:
					for offset: float in CAPTURE_OFFSETS[landmark_id]:
						var station := wrapf(float(anchors[landmark_id]) + offset, 0.0, transported["frame_table"].total_length_m)
						var frame := _frame_at(transported["frame_table"], station)
						var eye: Vector3 = frame["position"] + frame["up"] * 1.7
						var right: Vector3 = (frame["right"] as Vector3).normalized()
						var up: Vector3 = (frame["up"] as Vector3).normalized()
						var forward: Vector3 = (frame["forward"] as Vector3).normalized()
						var basis := Basis(right, up, -forward).orthonormalized()
						captures.append({"id": landmark_id, "station_m": snappedf(station, 0.001), "eye": _vector_record(eye),
							"forward": _vector_record(forward), "up": _vector_record(up), "fixed_basis_columns": [_vector_record(basis.x), _vector_record(basis.y), _vector_record(basis.z)]})
				print("METRO_CAPTURE_DIRECTIONS " + JSON.stringify(captures))
				var before: Array = _bodies(world.course_root)
				var gates := world.progress.gates.size()
				var grid := world.progress.start_grid.grid_line_station_s
				var rebuilt := Landmarks.build(resolved["resolution"], transported["frame_table"], resolved["recipe"].to_dictionary()["landmarks"])
				check(bool(rebuilt["ok"]), "detached canonical rebuild")
				if bool(rebuilt["ok"]):
					world.course_root.add_child(rebuilt["root"])
					check(_bodies(world.course_root) == before, "road bodies, shapes, transforms and masks unchanged")
					check(world.progress.gates.size() == gates, "gate/progression count unchanged")
					check(is_equal_approx(world.progress.start_grid.grid_line_station_s, grid), "start grid unchanged")
					rebuilt["root"].free()
				print("METRO_RECIPE_IDENTITY " + JSON.stringify({"recipe": resolved["recipe"].canonical_sha256,
					"resolution": resolved["resolution"].canonical_sha256, "anchors": anchors}))
	if world.setup_error.is_empty():
		world.return_to_menu()
	else:
		world.queue_free()
	await create_timer(0.12).timeout
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)

func _authored(p_records: Array, p_id: String) -> Dictionary:
	for record: Dictionary in p_records:
		if str(record["landmark_id"]) == p_id:
			return record
	return {}

## The gantry spans the road at its anchor, keeps every vertex over the
## driving corridor (road plus 3 m margin) at least the authored clearance
## above that sample's road plane, stands its posts outside the corridor on
## both sides, culls at its authored distance, rebuilds identically, and is
## refused when its posts would stand in the road envelope.
func _check_gantry(group: Node3D, node: Node3D, placement: Dictionary, authored: Dictionary,
	table: Frames.FrameTable, resolution: Scenery.Resolution, recipe_landmarks: Array) -> void:
	var landmark_id := str(placement["landmark_id"])
	var clearance := float(authored["clearance_m"])
	var anchor := float(placement["anchor_s"])
	check(str(placement["side"]) == "overhead" and anchor >= float(placement["from_s"]) and anchor <= float(placement["to_s"]),
		"gantry anchor is overhead inside its authored station range")
	var frame: Dictionary = table.frame(int(round(anchor / table.sample_spacing_m)))
	var parent := group.global_transform
	var origin := parent * node.position
	var offset := origin - (frame["position"] as Vector3)
	check(absf(offset.dot(frame["right"])) < 0.01 and absf(offset.dot(frame["up"]) - clearance) < 0.01,
		"gantry clearance plane is centred %.1f m above the anchor road" % clearance)
	var measured: float = node.get_meta(&"bridge_corridor_clearance_m", -1.0)
	check(measured >= clearance - 0.001, "builder measures every gantry piece over the road and verge at least %.1f m up (%.3f m)" % [clearance, measured])
	check(is_equal_approx(float(node.get_meta(&"traffic_underside_y_m", -1.0)), MetroGeometry.GANTRY_UNDERSIDE_Y_M),
		"lowest panel edge keeps its local margin above the clearance plane")
	check(is_equal_approx(float(node.get_meta(&"support_bottom_y_m", 0.0)), -clearance - MetroGeometry.GANTRY_POST_BURY_M),
		"gantry posts terminate below the road datum")
	var vertices := Geometry.world_vertices(node, parent)
	var bounds := Geometry.pose_bounds(node, vertices, parent)
	check(bounds.position.x >= -float(placement["across_m"]) * 0.5 - 0.001 and bounds.end.x <= float(placement["across_m"]) * 0.5 + 0.001
		and bounds.position.z >= -float(placement["along_m"]) * 0.5 - 0.001 and bounds.end.z <= float(placement["along_m"]) * 0.5 + 0.001
		and bounds.end.y <= float(placement["height_m"]) + 0.001
		and bounds.position.y >= -clearance - MetroGeometry.GANTRY_POST_BURY_M - 0.001,
		"every gantry vertex inside the footprint, its height above the clearance plane and its post feet")
	var frames: Array = table.frames
	var corridor := Geometry.corridor_report(vertices, frames, table.sample_spacing_m)
	var lowest := float(corridor["lowest_inside_above_road_m"])
	check(int(corridor["inside"]) > 0 and lowest >= clearance - 0.001,
		"every gantry vertex over the driving corridor is at least %.1f m above the road (%.3f m)" % [clearance, lowest])
	var corridor_half := float(frame["width_m"]) * 0.5 + Scenery.CORRIDOR_MARGIN_M
	check(bounds.position.x < -corridor_half and bounds.end.x > corridor_half, "posts stand outside the corridor on both sides")
	var distances: Array = placement["lod_distances_m"]
	check(Geometry.cull_applied(node, distances), "every gantry mesh culls at the authored %.0f m" % float(distances[2]))
	var rebuilt := Landmarks.build(resolution, table, recipe_landmarks)
	var digest := Geometry.geometry_digest(node)
	var rebuilt_digest := ""
	if bool(rebuilt["ok"]):
		rebuilt_digest = Geometry.geometry_digest(rebuilt["root"].get_node(landmark_id.replace(".", "_")))
		rebuilt["root"].free()
	check(digest == rebuilt_digest, "two independent gantry builds are identical")
	# Narrowing the resolved footprint moves the posts into the road envelope.
	var data := resolution.to_dictionary()
	for landmark: Dictionary in data["landmarks"]:
		if str(landmark["landmark_id"]) == landmark_id:
			landmark["across_m"] = 20.0
	var narrowed := Landmarks.build(Scenery.Resolution.make(data, resolution.canonical_sha256), table, recipe_landmarks)
	check(not bool(narrowed["ok"]) and narrowed["root"] == null
		and str(narrowed.get("error", "")) == "sign gantry geometry enters the road clearance envelope",
		"a gantry with posts in the road envelope is refused: " + str(narrowed.get("error", "")))
	if bool(narrowed["ok"]) and narrowed["root"] != null:
		narrowed["root"].free()
	print("METRO_GANTRY " + JSON.stringify({"id": landmark_id, "anchor_s": anchor, "builder_clearance_m": snappedf(measured, 0.001),
		"vertices": corridor["vertices"], "vertices_over_corridor": corridor["inside"],
		"lowest_over_corridor_above_road_m": snappedf(lowest, 0.001), "corridor_half_width_m": snappedf(corridor_half, 0.001),
		"pose_bounds": [snappedf(bounds.position.x, 0.001), snappedf(bounds.position.y, 0.001), snappedf(bounds.position.z, 0.001),
			snappedf(bounds.end.x, 0.001), snappedf(bounds.end.y, 0.001), snappedf(bounds.end.z, 0.001)],
		"cull_m": float(distances[2]), "geometry_sha256": digest}))
