extends RefCounted
## Shared vertex-level checks for the course landmark labs. They read the
## merged meshes CourseLandmarkBuilder leaves under each landmark group and
## compare them with the canonical 2 m road frames, independently of the
## builder's own footprint fit and clearance measurement.

const Scenery := preload("res://src/course/course_scenery_source.gd")
const SceneInstance := preload("res://src/course/course_scene_instance.gd")


## World-space vertices of the meshes directly under `p_group`. A detached
## group is placed by `p_parent`, the transform of its landmark root.
static func world_vertices(p_group: Node3D, p_parent := Transform3D.IDENTITY) -> PackedVector3Array:
	var out := PackedVector3Array()
	for child in p_group.get_children():
		var visual := child as MeshInstance3D
		if visual == null:
			continue
		var to_world := p_parent * p_group.transform * visual.transform
		for surface in range(visual.mesh.get_surface_count()):
			var vertices: PackedVector3Array = visual.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				out.append(to_world * vertex)
	return out


## Vertex bounds in the landmark's unscaled pose frame: X across (+X toward
## the road for side landmarks, right for overhead ones), Y up, Z along.
static func pose_bounds(p_group: Node3D, p_vertices: PackedVector3Array, p_parent := Transform3D.IDENTITY) -> AABB:
	var pose := p_parent * Transform3D(p_group.basis.orthonormalized(), p_group.position)
	var to_pose := pose.affine_inverse()
	var bounds := AABB(to_pose * p_vertices[0], Vector3.ZERO)
	for vertex in p_vertices:
		bounds = bounds.expand(to_pose * vertex)
	return bounds


## Plan-view corridor test with the CourseScenerySource rule: every 2 m road
## sample owns a box of half length spacing/2 * 1.1 and half width road/2 plus
## CORRIDOR_MARGIN_M. Reports how many vertices fall inside any box, their
## lowest height above the road plane of a box containing them, and the
## smallest lateral margin seen for vertices beside a sample.
static func corridor_report(p_vertices: PackedVector3Array, p_frames: Array, p_spacing_m: float) -> Dictionary:
	var half_length := p_spacing_m * 0.5 * Scenery.CORRIDOR_SAMPLE_OVERLAP
	var lo := p_vertices[0]
	var hi := p_vertices[0]
	for vertex in p_vertices:
		lo = lo.min(vertex)
		hi = hi.max(vertex)
	var center := (lo + hi) * 0.5
	var radius := Vector2(hi.x - lo.x, hi.z - lo.z).length() * 0.5
	var near: Array = []
	for frame: Dictionary in p_frames:
		var position: Vector3 = frame["position"]
		var reach := radius + float(frame["width_m"]) * 0.5 + Scenery.CORRIDOR_MARGIN_M + half_length
		if Vector2(position.x - center.x, position.z - center.z).length() <= reach:
			var forward: Vector3 = frame["forward"]
			var plan := Vector2(forward.x, forward.z).normalized()
			near.append({"p": position, "f": plan, "r": Vector2(-plan.y, plan.x), "up": frame["up"],
				"half": float(frame["width_m"]) * 0.5 + Scenery.CORRIDOR_MARGIN_M})
	var inside := 0
	var lowest_inside := INF
	var min_margin := INF
	for vertex in p_vertices:
		var vertex_inside := false
		for sample: Dictionary in near:
			var offset := Vector2(vertex.x - sample["p"].x, vertex.z - sample["p"].z)
			if absf(offset.dot(sample["f"])) > half_length:
				continue
			var margin := absf(offset.dot(sample["r"])) - float(sample["half"])
			min_margin = minf(min_margin, margin)
			if margin < 0.0:
				vertex_inside = true
				lowest_inside = minf(lowest_inside, (vertex - (sample["p"] as Vector3)).dot(sample["up"]))
		if vertex_inside:
			inside += 1
	return {"vertices": p_vertices.size(), "samples_near": near.size(), "inside": inside,
		"lowest_inside_above_road_m": lowest_inside, "min_plan_margin_m": min_margin}


## Every render node of the landmark culls at the third authored distance
## with the margin lod_bands() gives that boundary, from 0 m, without fade.
static func cull_applied(p_group: Node, p_distances: Array) -> bool:
	var planned := SceneInstance.lod_bands(p_distances)
	if not bool(planned["ok"]):
		return false
	var margin := float((planned["bands"] as Array)[-1]["end_margin_m"])
	var nodes := p_group.find_children("*", "GeometryInstance3D", true, false)
	if nodes.is_empty():
		return false
	for node in nodes:
		var geometry := node as GeometryInstance3D
		if geometry.visibility_range_begin != 0.0 or geometry.visibility_range_end != float(p_distances[2]) \
			or geometry.visibility_range_end_margin != margin \
			or geometry.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED:
			return false
	return true


## Godot measures a visibility range to the centre of the render node's AABB.
## Returns the farthest that centre gets from a camera `p_eye_height_m` above
## any road sample, and the distance at which an already drawn landmark hides.
static func farthest_view(p_group: Node3D, p_frames: Array, p_eye_height_m: float, p_parent := Transform3D.IDENTITY) -> Dictionary:
	var farthest := 0.0
	var hides_at := INF
	for child in p_group.get_children():
		var visual := child as MeshInstance3D
		if visual == null:
			continue
		var center := (p_parent * p_group.transform * visual.transform * visual.get_aabb()).get_center()
		hides_at = minf(hides_at, visual.visibility_range_end + visual.visibility_range_end_margin)
		for frame: Dictionary in p_frames:
			var eye: Vector3 = frame["position"] + (frame["up"] as Vector3) * p_eye_height_m
			farthest = maxf(farthest, eye.distance_to(center))
	return {"farthest_center_m": farthest, "hides_beyond_m": hides_at}


## SHA-256 over the group pose and every merged surface (arrays and material
## colour), so two independent builds can be compared exactly.
static func geometry_digest(p_group: Node3D) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes([p_group.name, p_group.transform]))
	for child in p_group.get_children():
		var visual := child as MeshInstance3D
		if visual == null:
			continue
		context.update(var_to_bytes([visual.name, visual.transform, visual.mesh.get_surface_count()]))
		for surface in range(visual.mesh.get_surface_count()):
			var material := visual.mesh.surface_get_material(surface) as StandardMaterial3D
			context.update(var_to_bytes(visual.mesh.surface_get_arrays(surface)))
			context.update(var_to_bytes([material.albedo_color, material.roughness, material.emission_enabled]))
	return context.finish().hex_encode()
