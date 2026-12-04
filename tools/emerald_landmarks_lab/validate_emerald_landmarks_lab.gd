extends SceneTree
## Headless proof of the real Emerald RaceWorld, canonical resolved anchors,
## generated geometry bounds and cascade road-facing line of sight.

const RaceScene := preload("res://scenes/race.tscn")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const RoadSource := preload("res://src/course/road_source.gd")

const COURSE_ID := "course.emerald_rally"
const ROOT_NAME := "EmeraldAuthoredLandmarks"
const EXPECTED_IDS := [
	"emerald_rally.lm.timber_bridge",
	"emerald_rally.lm.forest_opening",
	"emerald_rally.lm.cascade",
]
const CAPTURE_OFFSETS := {
	"emerald_rally.lm.timber_bridge": [-90.0, -30.0],
	"emerald_rally.lm.forest_opening": [-140.0, -60.0],
	"emerald_rally.lm.cascade": [-240.0, -120.0],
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
		var child_bounds := scale * visual.transform * visual.mesh.get_aabb()
		bounds = child_bounds if first else bounds.merge(child_bounds)
		first = false
	return bounds

func _world_bounds(node: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	for visual: MeshInstance3D in node.get_children():
		var child_bounds := node.global_transform * visual.transform * visual.mesh.get_aabb()
		bounds = child_bounds if first else bounds.merge(child_bounds)
		first = false
	return bounds

func _frame_at(table: Frames.FrameTable, station: float) -> Dictionary:
	var index := clampi(int(round(station / table.sample_spacing_m)), 0, table.frame_count - 1)
	return table.frame(index)

func _vector_record(value: Vector3) -> Array:
	return [snappedf(value.x, 0.001), snappedf(value.y, 0.001), snappedf(value.z, 0.001)]

func _segment_hits_aabb(from: Vector3, to: Vector3, bounds: AABB) -> bool:
	var direction := to - from
	var t_min := 0.0
	var t_max := 1.0
	for axis in range(3):
		var origin := from[axis]
		var delta := direction[axis]
		if absf(delta) < 0.000001:
			if origin < bounds.position[axis] or origin > bounds.end[axis]:
				return false
			continue
		var a := (bounds.position[axis] - origin) / delta
		var b := (bounds.end[axis] - origin) / delta
		if a > b:
			var swap := a
			a = b
			b = swap
		t_min = maxf(t_min, a)
		t_max = minf(t_max, b)
		if t_min > t_max:
			return false
	return true

func _run() -> void:
	var started := Time.get_ticks_usec()
	var world := RaceScene.instantiate() as RaceWorld
	world.set_physics_process(false)
	world.event_config = EventConfig.default_config()
	world.event_config.course_id = COURSE_ID
	world.event_config.mode = "practice"
	world.event_config.participant_count = 1
	world.event_config.finish_policy = "free_run"
	root.add_child(world)
	current_scene = world
	print("EMERALD_RACE_SETUP_MS ", float(Time.get_ticks_usec() - started) / 1000.0)
	await process_frame
	await process_frame
	check(world.setup_error.is_empty(), "real Emerald RaceWorld setup: " + world.setup_error)
	if world.setup_error.is_empty():
		var group: Node3D = world.course_root.get_node_or_null(ROOT_NAME)
		check(group != null, "Emerald landmark root is owned by RaceWorld course")
		if group != null:
			var summary: Dictionary = group.get_meta(&"course_landmark_summary", {})
			var records: Array = summary.get("landmarks", [])
			check(records.size() == 3, "three resolved Emerald landmarks")
			var ids: Array[String] = []
			for record in records:
				ids.append(str(record["landmark_id"]))
				check(int(record["mesh_instances"]) == 1, "one merged mesh: " + str(record["landmark_id"]))
				check(int(record["surfaces"]) > 0 and int(record["surfaces"]) < int(record["primitive_count"]), "material batches reduce submissions: " + str(record["landmark_id"]))
				check(int(record["collision_bodies"]) == 0, "no landmark collision: " + str(record["landmark_id"]))
			check(ids == EXPECTED_IDS, "actual authored anchor IDs")
			check(group.find_children("*", "CollisionShape3D", true, false).is_empty(), "landmarks own no collision shapes")
			check(group.find_children("*", "StaticBody3D", true, false).is_empty(), "landmarks own no physics bodies")
			check(group.find_children("*", "AnimationPlayer", true, false).is_empty(), "landmarks introduce no animation owner")
			check(group.find_children("*", "GPUParticles3D", true, false).is_empty(), "landmarks introduce no particle clutter")
			print("EMERALD_LANDMARK_SUMMARY ", JSON.stringify(summary))
			var resolved := Scenery.load_course(
				FileAccess.get_file_as_string("res://content/courses/scenery/emerald_rally.json"),
				FileAccess.get_file_as_string("res://content/courses/emerald_rally.json"), Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
			check(bool(resolved["ok"]), "canonical Emerald scenery resolves: " + str(resolved.get("error", "")))
			if bool(resolved["ok"]):
				var road: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/emerald_rally.json"))
				check(bool(road["ok"]), "committed Emerald road source parses")
				var sampled := Sampler.build_uniform_table(road["document"], Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
				var transported := Frames.build_closed_frame_table(sampled["table"])
				check(bool(sampled["ok"]) and bool(transported["ok"]), "canonical 2 m sampling and transport")
				check(is_equal_approx(transported["frame_table"].sample_spacing_m, 2.0), "canonical landmark spacing is exactly 2 m")
				var anchors: Dictionary = {}
				for placement: Dictionary in resolved["resolution"].to_dictionary()["landmarks"]:
					var landmark_id := str(placement["landmark_id"])
					anchors[landmark_id] = float(placement["anchor_s"])
					var node: Node3D = group.get_node(String(landmark_id).replace(".", "_"))
					var box := _local_bounds(node)
					var along := maxf(absf(box.position.z), absf(box.end.z))
					var across := maxf(absf(box.position.x), absf(box.end.x))
					var height := box.end.y
					var bounds_record := {
						"landmark_id": landmark_id,
						"along_m": snappedf(along, 0.001),
						"across_m": snappedf(across, 0.001),
						"height_m": snappedf(height, 0.001),
						"limit_along_m": float(placement["along_m"]),
						"limit_across_m": float(placement["across_m"]),
						"limit_height_m": float(placement["height_m"]),
						"world_min": _vector_record(_world_bounds(node).position),
						"world_max": _vector_record(_world_bounds(node).end),
					}
					print("EMERALD_GEOMETRY_BOUNDS ", JSON.stringify(bounds_record))
					check(along <= float(placement["along_m"]) * 0.5 + 0.001 and across <= float(placement["across_m"]) * 0.5 + 0.001
						and height <= float(placement["height_m"]) + 0.001, "rendered geometry inside resolved footprint/height: " + landmark_id)
					if placement["side"] == "overhead":
						var frame := _frame_at(transported["frame_table"], float(placement["anchor_s"]))
						var underside := (node.transform * box.position).dot(frame["up"])
						var road_height := (frame["position"] as Vector3).dot(frame["up"])
						var clearance := underside - road_height
						print("EMERALD_BRIDGE_CLEARANCE ", snappedf(clearance, 0.001))
						var corridor: float = node.get_meta(&"bridge_corridor_clearance_m", 0.0)
						check(corridor >= 6.0, "bridge beams clear the road and shoulder envelope")
						check(clearance < 0.0, "bridge support posts extend into the terrain")
						print("EMERALD_BRIDGE_CORRIDOR ", snappedf(corridor, 0.001))
				var cascade: Node3D = group.get_node("emerald_rally_lm_cascade")
				var cascade_anchor := float(anchors["emerald_rally.lm.cascade"])
				var cascade_frame := _frame_at(transported["frame_table"], cascade_anchor)
				var road_eye: Vector3 = cascade_frame["position"] + cascade_frame["up"] * 1.7
				var approach_frame := _frame_at(transported["frame_table"], cascade_anchor - 120.0)
				var eye: Vector3 = approach_frame["position"] + approach_frame["up"] * 1.7
				var face_target: Vector3 = cascade.to_global(Vector3(26.0, 31.5, 0.0))
				var face_normal: Vector3 = cascade.global_basis.x.normalized()
				var to_face := road_eye - face_target
				to_face.y = 0.0
				to_face = to_face.normalized()
				var facing_dot := face_normal.dot(to_face)
				var road_forward: Vector3 = approach_frame["forward"]
				var view_offset := rad_to_deg(road_forward.angle_to((face_target - eye).normalized()))
				var los := {
					"road_eye": _vector_record(road_eye),
					"approach_eye": _vector_record(eye),
					"cascade_face": _vector_record(face_target),
					"face_normal": _vector_record(face_normal),
					"facing_dot": snappedf(facing_dot, 0.0001),
					"road_forward": _vector_record(road_forward),
					"horizontal_view_offset_deg": snappedf(view_offset, 0.1),
					"distance_m": snappedf(eye.distance_to(face_target), 0.001),
				}
				print("EMERALD_CASCADE_LOS ", JSON.stringify(los))
				check(facing_dot > 0.99, "cascade water face points at the nearby anchor road")
				check(view_offset < 42.0, "cascade face is visible from the fixed approach eye")
				var occluded := false
				for other_id in EXPECTED_IDS:
					if other_id == "emerald_rally.lm.cascade":
						continue
					var other: Node3D = group.get_node(String(other_id).replace(".", "_"))
					if _segment_hits_aabb(eye, face_target, _world_bounds(other)):
						occluded = true
				check(not occluded, "no other Emerald landmark bounds occlude the cascade face")
				var captures: Array = []
				for landmark_id in EXPECTED_IDS:
					var anchor := float(anchors[landmark_id])
					for offset: float in CAPTURE_OFFSETS[landmark_id]:
						var station := wrapf(anchor + offset, 0.0, transported["frame_table"].total_length_m)
						var frame := _frame_at(transported["frame_table"], station)
						var capture_eye: Vector3 = frame["position"] + frame["up"] * 1.7
						captures.append({
							"landmark_id": landmark_id,
							"station_m": snappedf(station, 0.001),
							"eye": _vector_record(capture_eye),
							"forward": _vector_record(frame["forward"]),
						})
				print("EMERALD_CAPTURE_EYES ", JSON.stringify(captures))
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
				print("EMERALD_RECIPE_IDENTITY ", JSON.stringify({
					"recipe": resolved["recipe"].canonical_sha256,
					"resolution": resolved["resolution"].canonical_sha256,
					"road_revision": resolved["resolution"].to_dictionary()["road_revision"],
					"anchors": anchors,
				}))
	if world.setup_error.is_empty():
		world.return_to_menu()
	else:
		world.queue_free()
	for frame in 120:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == "res://scenes/main_menu.tscn":
			break
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)
