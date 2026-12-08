extends SceneTree
## Headless proof of actual RaceWorld Riviera landmark integration. The beach
## and sea vista also get vertex-level footprint, corridor, cull, view-range
## and rebuild-determinism checks, and the CourseHorizon ground and sea get
## corridor, landmark-support, sea-level, open-water, collider, cull and
## rebuild-determinism checks.

const RaceScene := preload("res://scenes/race.tscn")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const Geometry := preload("res://tools/course_landmarks_common/landmark_geometry_checks.gd")
const RivieraGeometry := preload("res://src/course/riviera_landmark_geometry.gd")
const CourseHorizon := preload("res://src/course/course_horizon.gd")
const CourseLook := preload("res://src/course/course_look.gd")
const HorizonChecks := preload("res://tools/course_landmarks_common/horizon_checks.gd")
const LookCommon := preload("res://tools/course_look_lab/course_look_lab_common.gd")
const EXPECTED_IDS := [
	"riviera.lm.beach",
	"riviera.lm.marina",
	"riviera.lm.village_terraces",
	"riviera.lm.cliff_tunnel_portal",
	"riviera.lm.sea_vista",
]
const BEACH_ID := "riviera.lm.beach"
const SEA_ID := "riviera.lm.sea_vista"
## Chase camera height above the road (CameraRig chase offset plus car origin).
const EYE_HEIGHT_M := 3.3
## Landmarks the horizon ground must stay under.
const GROUNDED_IDS := ["riviera.lm.beach", "riviera.lm.marina", "riviera.lm.sea_vista"]
## Driving-corridor samples reach this far past the road edge; the 2 m
## analytic road may sag 0.1 m below the 8 m ribbon chords the ground follows.
const HORIZON_CORRIDOR_MARGIN_M := 3.0
const HORIZON_CORRIDOR_CLEARANCE_M := 0.5
## Open-water probes sit this far past the vista's ends and far edge.
const OPEN_WATER_PROBE_M := 40.0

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
	root.add_child(world)
	# Only after add_child: NOTIFICATION_READY enables physics processing for a
	# script that overrides _physics_process, so an earlier call has no effect
	# (docs/evidence/lab-pacing-nan-gate-20261208.md).
	world.set_physics_process(false)
	current_scene = world
	print("RIVIERA_RACE_SETUP_MS ", float(Time.get_ticks_usec() - started) / 1000.0)
	await process_frame
	await process_frame
	check(world.setup_error.is_empty(), "RaceWorld setup: " + world.setup_error)
	check(world._ticks_advanced == 0, "settle frames advance no race tick")
	if world.setup_error.is_empty():
		var group: Node3D = world.course_root.get_node_or_null(Landmarks.ROOT_NAME)
		check(group != null, "authored landmark root is inside real RaceWorld course")
		if group != null:
			var summary: Dictionary = group.get_meta(&"course_landmark_summary", {})
			check(summary.get("landmarks", []).size() == EXPECTED_IDS.size(), "all five authored landmarks are built")
			var ids: Array[String] = []
			for record in summary.get("landmarks", []):
				ids.append(str(record["landmark_id"]))
				check(int(record["mesh_instances"]) == 1, "one merged mesh: " + str(record["landmark_id"]))
				check(int(record["surfaces"]) > 0 and int(record["surfaces"]) < int(record["primitive_count"]),
					"material batches reduce draw submissions: " + str(record["landmark_id"]))
				check(group.get_node_or_null(str(record["landmark_id"]).replace(".", "_")) != null, "unique authored scene node: " + str(record["landmark_id"]))
			check(ids == EXPECTED_IDS, "authored station identities")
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
					if placement["kind"] not in ["beach", "marina", "village", "sea_vista"]:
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
				var portal_summary: Dictionary = summary["landmarks"][EXPECTED_IDS.find("riviera.lm.cliff_tunnel_portal")]
				var portal_frame: Dictionary = transported["frame_table"].frame(int(portal_summary["anchor_s"] / Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M))
				var clearance := (portal_summary["position"] as Vector3).dot(portal_frame["up"]) - (portal_frame["position"] as Vector3).dot(portal_frame["up"])
				print("RIVIERA_PORTAL_CLEARANCE ", clearance)
				check(absf(clearance - 7.0) < 0.001, "portal underside preserves authored 7 m clearance")
				var placements: Dictionary = {}
				for placement: Dictionary in authored:
					placements[str(placement["landmark_id"])] = placement
				var table: Frames.FrameTable = transported["frame_table"]
				var frames: Array = table.frames
				var recipe_landmarks: Array = resolved["recipe"].to_dictionary()["landmarks"]
				for landmark_id: String in [BEACH_ID, SEA_ID]:
					_check_side_landmark(group, landmark_id, placements[landmark_id], _authored(recipe_landmarks, landmark_id), table, frames)
				var rebuilt := Landmarks.build(resolved["resolution"], transported["frame_table"], resolved["recipe"].to_dictionary()["landmarks"])
				check(bool(rebuilt["ok"]), "detached rebuild succeeds")
				if bool(rebuilt["ok"]):
					_check_horizon(world.course_root, group, rebuilt["root"], placements[SEA_ID], frames)
					for landmark_id: String in [BEACH_ID, SEA_ID]:
						var node_name := landmark_id.replace(".", "_")
						var first := Geometry.geometry_digest(group.get_node(node_name))
						var second := Geometry.geometry_digest(rebuilt["root"].get_node(node_name))
						print("RIVIERA_GEOMETRY_DIGEST ", JSON.stringify({"id": landmark_id, "race_world": first, "rebuild": second}))
						check(first == second, "two independent builds are identical: " + landmark_id)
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

func _authored(p_records: Array, p_id: String) -> Dictionary:
	for record: Dictionary in p_records:
		if str(record["landmark_id"]) == p_id:
			return record
	return {}

## Beach and sea vista: inside their station range and on the left, every
## vertex inside the resolved footprint and outside the whole-course driving
## corridor, culled at the authored distance, and (for the open sea) never
## culled from anywhere on the racing line.
func _check_side_landmark(group: Node3D, landmark_id: String, placement: Dictionary, authored: Dictionary,
	table: Frames.FrameTable, frames: Array) -> void:
	var node: Node3D = group.get_node_or_null(landmark_id.replace(".", "_"))
	check(node != null, "landmark group exists: " + landmark_id)
	if node == null:
		return
	var anchor := float(placement["anchor_s"])
	check(anchor >= float(placement["from_s"]) and anchor <= float(placement["to_s"]), "anchor inside the authored station range: " + landmark_id)
	var anchor_frame: Dictionary = table.frame(int(round(anchor / table.sample_spacing_m)))
	var parent := group.global_transform
	var center := parent * node.position
	var right: Vector3 = anchor_frame["right"]
	var lateral := (center - (anchor_frame["position"] as Vector3)).dot(Vector3(right.x, 0.0, right.z).normalized())
	var expected := -(float(authored["lateral_offset_m"]) + float(placement["across_m"]) * 0.5)
	check(str(placement["side"]) == "left" and absf(lateral - expected) < 0.05,
		"centre sits %.2f m left of the anchor (expected %.2f): %s" % [-lateral, -expected, landmark_id])
	var vertices := Geometry.world_vertices(node, parent)
	check(vertices.size() > 0, "merged geometry has vertices: " + landmark_id)
	if vertices.is_empty():
		return
	var bounds := Geometry.pose_bounds(node, vertices, parent)
	var half_across := float(placement["across_m"]) * 0.5
	var half_along := float(placement["along_m"]) * 0.5
	check(bounds.position.x >= -half_across - 0.001 and bounds.end.x <= half_across + 0.001
		and bounds.position.z >= -half_along - 0.001 and bounds.end.z <= half_along + 0.001
		and bounds.end.y <= float(placement["height_m"]) + 0.001, "every vertex inside the resolved footprint and height: " + landmark_id)
	var corridor := Geometry.corridor_report(vertices, frames, table.sample_spacing_m)
	check(int(corridor["inside"]) == 0, "no vertex enters the course driving corridor plus margin: " + landmark_id)
	var distances: Array = placement["lod_distances_m"]
	check(Geometry.cull_applied(node, distances), "every mesh culls at the authored %.0f m: %s" % [float(distances[2]), landmark_id])
	var view := Geometry.farthest_view(node, frames, EYE_HEIGHT_M, parent)
	# A drawn node hides beyond cull + margin; a hidden one returns only
	# inside cull - margin, so that is the distance that must never be reached.
	var shown_within := 2.0 * float(distances[2]) - float(view["hides_beyond_m"])
	var record := {
		"id": landmark_id, "anchor_s": anchor, "centre_left_m": snappedf(-lateral, 0.001),
		"pose_bounds": [snappedf(bounds.position.x, 0.001), snappedf(bounds.position.y, 0.001), snappedf(bounds.position.z, 0.001),
			snappedf(bounds.end.x, 0.001), snappedf(bounds.end.y, 0.001), snappedf(bounds.end.z, 0.001)],
		"vertices": corridor["vertices"], "corridor_samples_near": corridor["samples_near"],
		"min_corridor_plan_margin_m": snappedf(float(corridor["min_plan_margin_m"]), 0.001),
		"farthest_aabb_centre_from_racing_line_m": snappedf(float(view["farthest_center_m"]), 0.1),
		"cull_m": float(distances[2]), "shown_within_m": shown_within, "hidden_beyond_m": float(view["hides_beyond_m"]),
	}
	if landmark_id == SEA_ID:
		# Godot ranges are measured to the AABB centre. The open sea must stay
		# drawn from every point of the racing line, not just near its anchor.
		check(float(view["farthest_center_m"]) < shown_within,
			"open sea is never culled from the racing line (%.0f m < %.0f m)" % [float(view["farthest_center_m"]), shown_within])
		var sea_y := RivieraGeometry.SEA_LEVEL_Y_M
		var lowest_road := INF
		for frame: Dictionary in frames:
			var position: Vector3 = frame["position"]
			if Vector2(position.x - center.x, position.z - center.z).length() < Vector2(half_across, half_along).length() + 200.0:
				lowest_road = minf(lowest_road, position.y)
		check(sea_y < lowest_road - 1.0, "sea surface sits over 1 m below every nearby road sample (%.2f m < %.2f m)" % [sea_y, lowest_road])
		check(bounds.position.y >= sea_y - center.y - 1.0 - 0.001, "sea vista geometry stays within 1 m below the sea level")
		record["sea_level_y"] = snappedf(sea_y, 0.001)
		record["lowest_nearby_road_y"] = snappedf(lowest_road, 0.001)
	else:
		check(bounds.position.y >= RivieraGeometry.SEA_LEVEL_Y_M - center.y - 1.0 - 0.001,
			"beach ground layers stay within 1 m below the sea level")
	print("RIVIERA_SIDE_LANDMARK ", JSON.stringify(record))

## The CourseHorizon ground and sea inside the real RaceWorld course.
func _check_horizon(course_root: Node3D, group: Node3D, rebuilt_landmarks: Node3D, sea_placement: Dictionary, frames: Array) -> void:
	var horizon: Node3D = course_root.get_node_or_null(CourseHorizon.ROOT_NAME)
	check(horizon != null, "CourseHorizon is inside the real RaceWorld course")
	if horizon == null:
		return
	var summary: Dictionary = horizon.get_meta(CourseHorizon.SUMMARY_META, {})
	check(str(summary.get("schema", "")) == CourseHorizon.SCHEMA and str(summary.get("course_id", "")) == "course.riviera_run",
		"horizon summary names its schema and course")
	check(bool(horizon.get_meta(&"visual_only", false)) and horizon.find_children("*", "CollisionObject3D", true, false).is_empty()
		and horizon.find_children("*", "CollisionShape3D", true, false).is_empty(), "horizon is visual-only with no colliders")
	var meshes := horizon.find_children("*", "MeshInstance3D", true, false)
	var never_culled := meshes.size() == 2
	for node in meshes:
		var mesh := node as MeshInstance3D
		never_culled = never_culled and mesh.visibility_range_begin == 0.0 and mesh.visibility_range_end == 0.0 \
			and mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Course-spanning like the terrain ribbon: no range to pop at any distance.
	check(never_culled and str(summary.get("visibility_range", "")) == "none",
		"land and sea are never culled by distance and cast no shadows")

	var land := HorizonChecks.HeightField.new(horizon.get_node_or_null("Land") as MeshInstance3D)
	var sea := HorizonChecks.HeightField.new(horizon.get_node_or_null("Sea") as MeshInstance3D)
	check(not land.xs.is_empty() and not sea.xs.is_empty(), "horizon has land and sea meshes")
	if land.xs.is_empty() or sea.xs.is_empty():
		return
	var to_horizon := horizon.transform.affine_inverse() * group.transform
	var corridor := HorizonChecks.clearance_below([land, sea],
		horizon.transform.affine_inverse() * HorizonChecks.corridor_points(frames, HORIZON_CORRIDOR_MARGIN_M))
	check(int(corridor["covered"]) == int(corridor["points"]) and float(corridor["min_clearance_m"]) >= HORIZON_CORRIDOR_CLEARANCE_M,
		"ground stays %.1f m under the driving corridor plus %.0f m (min %.3f m)" % [
			HORIZON_CORRIDOR_CLEARANCE_M, HORIZON_CORRIDOR_MARGIN_M, float(corridor["min_clearance_m"])])
	var record := {"corridor_samples": corridor["points"], "corridor_min_clearance_m": snappedf(float(corridor["min_clearance_m"]), 0.001)}
	for landmark_id: String in GROUNDED_IDS:
		var node: Node3D = group.get_node(landmark_id.replace(".", "_"))
		var upward := HorizonChecks.landmark_upward_points(node, CourseHorizon.UPWARD_NORMAL_Y)
		var under := HorizonChecks.clearance_below([land], to_horizon * node.transform * upward)
		check(not upward.is_empty() and float(under["min_clearance_m"]) >= CourseHorizon.LANDMARK_CLEARANCE_M - 0.001,
			"land at least %.1f m under every upward face of %s (min %.3f m)" % [
				CourseHorizon.LANDMARK_CLEARANCE_M, landmark_id, float(under["min_clearance_m"])])
		record[landmark_id] = {"upward_samples": upward.size(), "covered": under["covered"],
			"min_clearance_m": snappedf(float(under["min_clearance_m"]), 0.001)}

	var vista: Node3D = group.get_node(SEA_ID.replace(".", "_"))
	var vista_pose := to_horizon * vista.transform.orthonormalized()
	var sea_y := INF
	var sea_top := -INF
	for vertex in sea.vertices:
		sea_y = minf(sea_y, vertex.y)
		sea_top = maxf(sea_top, vertex.y)
	var expected := RivieraGeometry.SEA_LEVEL_Y_M
	check(sea_top - sea_y < 0.001 and absf(sea_y - expected) < 0.001,
		"flat sea at the Riviera sea level (%.3f, expected %.3f)" % [sea_y, expected])
	var half_across := float(sea_placement["across_m"]) * 0.5
	var half_along := float(sea_placement["along_m"]) * 0.5
	var probes: Array[Vector2] = []
	for x in [half_across - 30.0, 0.0, -half_across + 30.0]:
		probes.append(Vector2(x, half_along + OPEN_WATER_PROBE_M))
		probes.append(Vector2(x, -half_along - OPEN_WATER_PROBE_M))
	for z in [-half_along * 0.5, 0.0, half_along * 0.5]:
		probes.append(Vector2(-half_across - OPEN_WATER_PROBE_M, z))
	var open_water := 0
	for probe in probes:
		var point := vista_pose * Vector3(probe.x, 0.0, probe.y)
		var ground := land.height(point.x, point.z)
		if not is_nan(sea.height(point.x, point.z)) and (is_nan(ground) or ground < sea_y):
			open_water += 1
	check(open_water == probes.size(), "open sea beyond both vista ends and its far edge (%d of %d)" % [open_water, probes.size()])
	record["sea_level_y"] = snappedf(sea_y, 0.001)
	record["open_water_probes"] = open_water

	var course := LookCommon.build_course("course.riviera_run")
	var look := CourseLook.load_look("course.riviera_run")
	check(bool(course["ok"]) and bool(look["ok"]), "detached course and look rebuild")
	if bool(course["ok"]) and bool(look["ok"]):
		var again := CourseHorizon.build(course["table"], course["scene"], look["look"], rebuilt_landmarks)
		check(bool(again["ok"]), "detached horizon rebuild succeeds: " + str(again.get("error", "")))
		if bool(again["ok"]):
			var first := HorizonChecks.digest(horizon)
			var second := HorizonChecks.digest(again["root"])
			record["digest"] = {"race_world": first, "rebuild": second}
			check(first == second, "two independent horizon builds are identical")
			(again["root"] as Node).free()
	record["triangles"] = summary.get("triangles")
	print("RIVIERA_HORIZON ", JSON.stringify(record))
