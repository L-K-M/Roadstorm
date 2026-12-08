class_name CourseLandmarkBuilder
extends RefCounted

## Builds visual landmarks and their animations from transported road frames.
## Landmarks add no collision.
##
## Each landmark is built at one level of detail. Its authored
## `lod_distances_m` (LOD0 to LOD1, LOD1 to LOD2, cull) go through
## `CourseSceneInstance.lod_bands()`; with only one level built, that level
## spans every band up to the cull distance, so every mesh of the landmark,
## animated parts included, gets the cull distance and its hysteresis margin.
## The two switch distances are recorded for when reduced levels exist.

const Scenery := preload("res://src/course/course_scenery_source.gd")
const SceneInstance := preload("res://src/course/course_scene_instance.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const AlpineGeometry := preload("res://src/course/alpine_landmark_geometry.gd")
const EmeraldGeometry := preload("res://src/course/emerald_landmark_geometry.gd")
const CanyonGeometry := preload("res://src/course/canyon_landmark_geometry.gd")
const MetroGeometry := preload("res://src/course/metro_landmark_geometry.gd")
const StormpeakGeometry := preload("res://src/course/stormpeak_landmark_geometry.gd")
const RivieraGeometry := preload("res://src/course/riviera_landmark_geometry.gd")
const BRIDGE_VERGE_ALLOWANCE_M := 2.5
## `lod_distances_m` holds LOD0 to LOD1, LOD1 to LOD2 and the cull distance.
const AUTHORED_LOD_DISTANCE_COUNT := 3
const BUILT_LOD_LEVELS := 1
const COURSE_ID := "course.riviera_run"
const ROOT_NAME := "RivieraAuthoredLandmarks"
const KINDS := ["beach", "marina", "village", "tunnel_portal", "sea_vista"]
const PROFILES := {
	COURSE_ID: {"root": ROOT_NAME, "kinds": KINDS},
	"course.alpine_switchback": {
		"root": "AlpineAuthoredLandmarks",
		"kinds": ["waterfall", "cable_car_line", "snow_peaks"],
	},
	"course.emerald_rally": {
		"root": "EmeraldAuthoredLandmarks",
		"kinds": ["timber_bridge", "forest_opening", "cascade"],
	},
	"course.canyon_voltage": {
		"root": "CanyonAuthoredLandmarks",
		"kinds": ["wind_farm", "rail_bridge", "canyon_overlook"],
	},
	"course.metro_sunset": {
		"root": "MetroAuthoredLandmarks",
		"kinds": ["container_cranes", "suspension_bridge", "skyline", "sign_gantry"],
	},
	"course.stormpeak_finale": {
		"root": "StormpeakAuthoredLandmarks",
		"kinds": ["dam", "tunnel_portal", "storm_vista", "turbine_ridge", "summit"],
	},
}

## Resolve and pose against the same 2 m corridor table.
static func build_for_course(p_scenery_text: String, p_road: RoadSourceDocument) -> Dictionary:
	var parsed := Scenery.parse_json(p_scenery_text)
	if not parsed["ok"]:
		return _refuse(parsed["error"])
	var sampled := Sampler.build_uniform_table(p_road, Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
	if not sampled["ok"]:
		return _refuse("canonical road sampling failed")
	var resolved := Scenery.resolve(parsed["recipe"], p_road, sampled["table"])
	if not resolved["ok"]:
		return _refuse(resolved["error"])
	var transported := Frames.build_closed_frame_table(sampled["table"])
	if not transported["ok"]:
		return _refuse("canonical frame transport failed")
	var recipe: Dictionary = parsed["recipe"].to_dictionary()
	var built := build(resolved["resolution"], transported["frame_table"], recipe["landmarks"])
	# RaceWorld stages spectacles from this same resolution and frame table.
	built["resolution"] = resolved["resolution"]
	built["frame_table"] = transported["frame_table"]
	built["recipe_spectacles"] = recipe["spectacles"]
	return built

static func build(p_resolution: Variant, p_frames: Variant, p_authored_landmarks: Array) -> Dictionary:
	if typeof(p_resolution) != TYPE_OBJECT or not p_resolution is Scenery.Resolution:
		return _refuse("expected CourseScenerySource.Resolution")
	if typeof(p_frames) != TYPE_OBJECT or not p_frames is Frames.FrameTable:
		return _refuse("expected RoadTransportFrame.FrameTable")
	var profile: Dictionary = PROFILES.get(str(p_resolution.course_id), {})
	if profile.is_empty() or str(p_frames.course_id) != str(p_resolution.course_id):
		return {"ok": true, "root": null, "summary": {"course_id": str(p_resolution.course_id), "landmarks": []}}
	var root := Node3D.new()
	root.name = str(profile["root"])
	var records: Array = []
	var triangles := 0
	var animation_owner: Node3D
	var resolution: Dictionary = p_resolution.to_dictionary()
	for landmark in resolution["landmarks"]:
		if not (profile["kinds"] as Array).has(str(landmark["kind"])):
			continue
		var authored := _authored_landmark(p_authored_landmarks, str(landmark["landmark_id"]))
		if authored.is_empty():
			root.free()
			return _refuse("missing authored landmark " + str(landmark["landmark_id"]))
		var placement := authored.duplicate()
		placement.merge(landmark, true)
		var cull := _cull_band(landmark.get("lod_distances_m"))
		if not bool(cull["ok"]):
			root.free()
			return _refuse("landmark %s has invalid LOD distances: %s" % [str(landmark["landmark_id"]), str(cull["error"])])
		if placement["kind"] == "tunnel_portal" and (float(placement["across_m"]) <= 7.0
			or float(placement["height_m"]) - float(placement["clearance_m"]) <= 0.5):
			root.free()
			return _refuse("portal dimensions leave no room for the lintel")
		var pose := _pose(p_frames, float(landmark["anchor_s"]), placement)
		if pose.is_empty():
			root.free()
			return _refuse("cannot pose " + str(landmark["landmark_id"]))
		var group := Node3D.new()
		group.name = str(landmark["landmark_id"]).replace(".", "_")
		group.transform = pose["transform"]
		group.set_meta(&"authored_landmark_id", str(landmark["landmark_id"]))
		group.set_meta(&"authored_anchor_s", float(landmark["anchor_s"]))
		group.set_meta(&"visual_only", true)
		root.add_child(group)
		var kind := str(landmark["kind"])
		var stormpeak_portal := kind == "tunnel_portal" and str(p_resolution.course_id) == "course.stormpeak_finale"
		match kind:
			"beach", "sea_vista":
				RivieraGeometry.generate(group, kind, placement, RivieraGeometry.SEA_LEVEL_Y_M - group.position.y)
			"marina":
				_marina(group, RivieraGeometry.SEA_LEVEL_Y_M - group.position.y)
			"village":
				_village(group)
			"tunnel_portal":
				if stormpeak_portal:
					StormpeakGeometry.generate(group, kind, placement)
				else:
					_portal(group, placement)
			"snow_peaks":
				AlpineGeometry.generate(group, "snow_peaks", placement)
			"waterfall":
				AlpineGeometry.generate(group, "waterfall", placement)
			"cable_car_line":
				AlpineGeometry.generate(group, "cable_car_line", placement)
			"timber_bridge":
				EmeraldGeometry.generate(group, "timber_bridge", placement)
			"forest_opening":
				EmeraldGeometry.generate(group, "forest_opening", placement)
			"cascade":
				EmeraldGeometry.generate(group, "cascade", placement)
			"wind_farm", "rail_bridge", "canyon_overlook":
				CanyonGeometry.generate(group, str(landmark["kind"]), placement)
			"container_cranes", "suspension_bridge", "skyline", "sign_gantry":
				MetroGeometry.generate(group, str(landmark["kind"]), placement)
			"dam", "storm_vista", "summit":
				StormpeakGeometry.generate(group, kind, placement)
			"turbine_ridge":
				animation_owner = StormpeakGeometry.generate(group, kind, placement)
		var primitive_count := group.find_children("*", "MeshInstance3D", true, false).size()
		if placement["side"] != "overhead":
			_fit_side_footprint(group, float(landmark["across_m"]), float(landmark["along_m"]), float(landmark["height_m"]))
		elif stormpeak_portal or kind in ["timber_bridge", "rail_bridge", "suspension_bridge", "sign_gantry"]:
			var required_clearance := 6.0 if placement["kind"] == "timber_bridge" else float(placement["clearance_m"])
			if not _check_bridge_clearance(group, p_frames, placement, required_clearance):
				root.free()
				return _refuse("%s geometry enters the road clearance envelope" % str(placement["kind"]).replace("_", " "))
		else:
			var underside := _bounds(group).position.y
			var clearance := float(placement.get("clearance_m", 0.0))
			if str(p_resolution.course_id) == "course.alpine_switchback" and underside < -clearance + 6.0:
				root.free()
				return _refuse("overhead geometry leaves less than 6 m road clearance: " + str(landmark["landmark_id"]))
			if str(p_resolution.course_id) == "course.alpine_switchback":
				var bounds := _bounds(group)
				group.scale = Vector3(
					minf(1.0, float(placement["across_m"]) * 0.5 / maxf(absf(bounds.position.x), absf(bounds.end.x))),
					minf(1.0, float(placement["height_m"]) / bounds.end.y),
					minf(1.0, float(placement["along_m"]) * 0.5 / maxf(absf(bounds.position.z), absf(bounds.end.z)))
				)
		# Triangles of landmark parts kept outside the batched group that still
		# belong to this landmark's record.
		var unbatched_triangles := 0
		if kind == "wind_farm":
			# Rotors stay out of the batched group so CanyonSpectacles can turn them.
			var rotors := CanyonGeometry.add_wind_farm_rotors(root, placement)
			rotors.transform = group.transform
			animation_owner = rotors
			unbatched_triangles = _triangle_count_of(rotors.multimesh.mesh) * rotors.multimesh.instance_count
			_apply_cull_band(rotors, cull["band"])
		if kind == "cable_car_line":
			var cable_car := AlpineGeometry.add_cable_car_animation(root, placement)
			animation_owner = cable_car
			cable_car.transform = group.transform
			var travel := float(cable_car.get_meta(&"travel_half_span_m"))
			if not _check_bridge_clearance(cable_car, p_frames, placement, 6.0, travel * 2.0):
				root.free()
				return _refuse("cable car travel enters the road clearance envelope")
			triangles += _triangle_count(cable_car)
			_apply_cull_band(cable_car, cull["band"])
		var mesh_triangles := _triangle_count(group)
		var surface_count := _batch_by_material(group)
		_apply_cull_band(group, cull["band"])
		var record := {
			"landmark_id": str(landmark["landmark_id"]), "kind": str(landmark["kind"]),
			"anchor_s": float(landmark["anchor_s"]), "position": pose["position"],
			"heading_deg": float(landmark["heading_deg"]), "mesh_instances": group.find_children("*", "MeshInstance3D", true, false).size(),
			"primitive_count": primitive_count, "surfaces": surface_count,
			"collision_bodies": 0, "triangles": mesh_triangles + unbatched_triangles,
			"lod_distances_m": (landmark["lod_distances_m"] as Array).duplicate(),
			"lod_levels_built": BUILT_LOD_LEVELS, "visibility_range": cull["band"],
		}
		if kind == "turbine_ridge":
			record["animated_surfaces"] = animation_owner.find_children("*", "MeshInstance3D", true, false).size()
		records.append(record)
		triangles += mesh_triangles + unbatched_triangles
	root.set_meta(&"course_scenery_resolution_sha256", p_resolution.canonical_sha256)
	root.set_meta(&"course_landmark_summary", {
		"recipe_sha256": p_resolution.to_dictionary()["recipe_sha256"],
		"resolution_sha256": p_resolution.canonical_sha256,
		"triangles": triangles, "landmarks": records,
	})
	return {"ok": true, "root": root, "summary": root.get_meta(&"course_landmark_summary"), "animation_owner": animation_owner}

## The single built level spans every authored band up to the cull distance
## and keeps the last boundary's hysteresis margin.
static func _cull_band(p_distances: Variant) -> Dictionary:
	if not p_distances is Array or (p_distances as Array).size() != AUTHORED_LOD_DISTANCE_COUNT:
		return {"ok": false, "error": "expected [LOD0 to LOD1, LOD1 to LOD2, cull] distances"}
	var planned := SceneInstance.lod_bands(p_distances)
	if not bool(planned["ok"]):
		return {"ok": false, "error": str(planned["error"])}
	var last: Dictionary = (planned["bands"] as Array)[-1]
	return {"ok": true, "band": {
		"level": 0, "begin_m": 0.0, "begin_margin_m": 0.0,
		"end_m": float(last["end_m"]), "end_margin_m": float(last["end_margin_m"]),
	}}


static func _apply_cull_band(p_node: Node, p_band: Dictionary) -> void:
	for node in p_node.find_children("*", "GeometryInstance3D", true, false):
		SceneInstance.apply_lod_band(node as GeometryInstance3D, p_band)


static func _pose(p_frames: Frames.FrameTable, station: float, landmark: Dictionary) -> Dictionary:
	var frames := p_frames.frames
	var index := clampi(int(floor(station / p_frames.sample_spacing_m)), 0, frames.size() - 2)
	var a: Dictionary = frames[index]
	var b: Dictionary = frames[index + 1]
	var t := clampf((station - float(a["s"])) / (float(b["s"]) - float(a["s"])), 0.0, 1.0)
	var road_position: Vector3 = (a["position"] as Vector3).lerp(b["position"], t)
	var position := road_position if str(landmark["side"]) == "overhead" else Vector3(float(landmark["center_xz"][0]), road_position.y, float(landmark["center_xz"][1]))
	if str(landmark["side"]) != "overhead":
		var heading := deg_to_rad(float(landmark["heading_deg"]))
		return {"transform": Transform3D(Basis(Vector3.UP, heading), position), "position": position}
	var right: Vector3 = (a["right"] as Vector3).lerp(b["right"], t).normalized()
	var up: Vector3 = (a["up"] as Vector3).lerp(b["up"], t).normalized()
	var forward: Vector3 = (a["forward"] as Vector3).lerp(b["forward"], t).normalized()
	position += up * float(landmark["clearance_m"])
	return {"transform": Transform3D(Basis(right, up, -forward).orthonormalized(), position), "position": position}


## Measure the rendered beam and post bounds against the local road and
## shoulder envelope. Posts outside that envelope can extend into the ground.
static func _check_bridge_clearance(
	group: Node3D, table: Frames.FrameTable, placement: Dictionary, required_clearance_m: float, travel_m := 0.0
) -> bool:
	var station := float(placement["anchor_s"])
	var span := float(placement["along_m"]) * 0.5 + table.sample_spacing_m
	var to_bridge := group.transform.affine_inverse()
	var left := INF
	var right := -INF
	var high_point := -INF
	for frame: Dictionary in table.frames:
		if absf(float(frame["s"]) - station) > span:
			continue
		var half_width := float(frame["width_m"]) * 0.5 + BRIDGE_VERGE_ALLOWANCE_M
		var offset: Vector3 = frame["right"] * half_width
		for edge: Vector3 in [frame["position"] - offset, frame["position"] + offset]:
			var point := to_bridge * edge
			left = minf(left, point.x)
			right = maxf(right, point.x)
			high_point = maxf(high_point, point.y)
	if left >= right:
		return false
	var clearance := INF
	for piece: MeshInstance3D in group.get_children():
		var bounds := piece.transform * piece.mesh.get_aabb()
		if bounds.position.x - travel_m <= right and bounds.end.x + travel_m >= left:
			clearance = minf(clearance, bounds.position.y - high_point)
	group.set_meta(&"bridge_corridor_clearance_m", clearance)
	return is_finite(clearance) and clearance >= required_clearance_m


static func _authored_landmark(records: Array, id: String) -> Dictionary:
	for record in records:
		if str(record["landmark_id"]) == id:
			return record
	return {}

static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material

static func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(color)
	instance.position = at
	parent.add_child(instance)
	return instance

static func _cylinder(parent: Node3D, radius: float, height: float, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius
	mesh.height = height
	mesh.radial_segments = 6
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(color)
	instance.position = at
	parent.add_child(instance)
	return instance

const CREAM := Color("#f3dfb5")
const CORAL := Color("#e46f5c")
const TURQUOISE := Color("#238483")
const STONE := Color("#b9a98d")
const DARK := Color("#285b68")
## The marina basin is Riviera's sea (CourseHorizon draws the water at
## `p_sea_y`, local metres). The road-side quay wall stands from under the
## water to 0.77 m above the road datum; pontoons, moored boats and the
## clubhouse plinth sit on the water.
static func _marina(parent: Node3D, p_sea_y: float) -> void:
	var quay_bottom := p_sea_y - 1.0
	_box(parent, Vector3(8, 0.77 - quay_bottom, 68), Vector3(27.2, (0.77 + quay_bottom) * 0.5, 0), STONE)
	for z in [-24.0, 0.0, 24.0]:
		_box(parent, Vector3(58, 0.8, 3), Vector3(0, p_sea_y + 0.25, z), CREAM)
		for x in [-18.0, 18.0]:
			_cylinder(parent, 0.35, 14.0 - p_sea_y, Vector3(x, (14.0 + p_sea_y) * 0.5, z), DARK)
	# Hulls draw 0.2 m; masts and sails keep their height above the hull.
	var hull_y := p_sea_y + 0.4
	for x in [-22.0, 0.0, 22.0]:
		for z in [-14.0, 14.0]:
			_box(parent, Vector3(4, 1.2, 8), Vector3(x, hull_y, z), CORAL)
			_cylinder(parent, 0.12, 9, Vector3(x, hull_y + 4.2, z), CREAM)
			var sail := _box(parent, Vector3(0.12, 4.5, 3.2), Vector3(x + 0.3, hull_y + 5.7, z), CREAM)
			sail.rotation.z = -0.18
	_box(parent, Vector3(20, -p_sea_y + 0.5, 12), Vector3(0, (p_sea_y - 0.5) * 0.5, -30), STONE)
	_box(parent, Vector3(18, 5, 10), Vector3(0, 2.5, -30), CREAM)
	_box(parent, Vector3(20, 1, 12), Vector3(0, 5.5, -30), TURQUOISE)

static func _village(parent: Node3D) -> void:
	for terrace in range(3):
		var y := float(terrace) * 3.4
		var z := -float(terrace) * 7.0
		_box(parent, Vector3(54, 3.2, 8), Vector3(0, y - 1.6, z), STONE)
		for x in [-19.0, -6.0, 7.0, 20.0]:
			var house_height := 4.5 + float((int(x) + 19 + terrace) % 3)
			_box(parent, Vector3(8, house_height, 6), Vector3(x, y + house_height * 0.5, z), CREAM if terrace != 1 else CORAL)
			var roof_mesh := PrismMesh.new()
			roof_mesh.size = Vector3(8.8, 2.4, 6.8)
			var roof := MeshInstance3D.new()
			roof.mesh = roof_mesh
			roof.material_override = _material(TURQUOISE)
			roof.position = Vector3(x, y + house_height + 1.15, z)
			parent.add_child(roof)
			_box(parent, Vector3(1.4, 2.2, 0.15), Vector3(x - 1.5, y + 2.0, z + 3.05), DARK)

static func _portal(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var clearance := float(placement["clearance_m"])
	var rock_height := float(placement["height_m"])
	var wall_width := 3.5
	var pier_x := across * 0.5 - wall_width * 0.5
	var lintel_height := minf(3.0, rock_height - clearance)
	var pier_height := clearance + lintel_height
	for sign in [-1.0, 1.0]:
		_box(parent, Vector3(wall_width, pier_height, along), Vector3(sign * pier_x, pier_height * 0.5 - clearance, 0), STONE)
		_box(parent, Vector3(1.4, 2.2, 0.25), Vector3(sign * pier_x, 1.3, along * 0.5 - 0.125), CREAM)
	_box(parent, Vector3(across, lintel_height, along * 0.6), Vector3(0, lintel_height * 0.5, 0), STONE)
	_box(parent, Vector3(across, 0.45, along * 0.65), Vector3(0, lintel_height - 0.3, 0), CORAL)

static func _bounds(parent: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	for child: Node in parent.get_children():
		if not child is Node3D:
			continue
		var local: AABB = child.mesh.get_aabb() if child is MeshInstance3D else _bounds(child)
		if local.size.is_zero_approx():
			continue
		var child_bounds: AABB = child.transform * local
		bounds = child_bounds if first else bounds.merge(child_bounds)
		first = false
	return bounds


static func _fit_side_footprint(parent: Node3D, across: float, along: float, height: float) -> void:
	var bounds := _bounds(parent)
	# Keep generated corners inside the already validated oriented footprint.
	# Only geometry rising above the authored height is squashed; a landmark
	# that lies mostly below the road datum (the sea vista) is never flipped.
	var extent_x := maxf(absf(bounds.position.x), absf(bounds.end.x))
	var extent_z := maxf(absf(bounds.position.z), absf(bounds.end.z))
	parent.scale = Vector3(
		minf(1.0, across * 0.5 / extent_x),
		height / bounds.end.y if bounds.end.y > height else 1.0,
		minf(1.0, along * 0.5 / extent_z)
	)

# Keep each landmark independently culled while submitting one surface per color.
static func _batch_by_material(parent: Node3D) -> int:
	var tools: Dictionary = {}
	var materials: Dictionary = {}
	for node: Node in parent.get_children():
		var child := node as MeshInstance3D
		if child == null:
			continue
		var material := child.material_override as StandardMaterial3D
		var color := material.albedo_color
		if not tools.has(color):
			var new_surface := SurfaceTool.new()
			new_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[color] = new_surface
			materials[color] = material
		var surface: SurfaceTool = tools[color]
		surface.append_from(child.mesh, 0, child.transform)
		child.free()
	var mesh := ArrayMesh.new()
	for color: Color in tools:
		var surface: SurfaceTool = tools[color]
		surface.set_material(materials[color])
		surface.commit(mesh)
	var instance := MeshInstance3D.new()
	instance.name = "Geometry"
	instance.mesh = mesh
	parent.add_child(instance)
	return mesh.get_surface_count()

static func _triangle_count(parent: Node3D) -> int:
	var total := 0
	for child: MeshInstance3D in parent.find_children("*", "MeshInstance3D", true, false):
		total += _triangle_count_of(child.mesh)
	return total

static func _triangle_count_of(mesh: Mesh) -> int:
	var total := 0
	for surface_index in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(surface_index)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var count: int = arrays[Mesh.ARRAY_VERTEX].size() if indices.is_empty() else indices.size()
		total += count / 3
	return total

static func _refuse(error: String) -> Dictionary:
	return {"ok": false, "error": error, "root": null, "summary": {}}
