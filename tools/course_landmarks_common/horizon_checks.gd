extends RefCounted
## Independent checks for the CourseHorizon ground and sea. They read the
## built meshes only and compare them with the baked terrain ribbon, road
## strip, canonical road frames and landmark meshes, without the builder's own
## binning. Sampling checks, not proofs: the builder's comment carries the
## argument for every point.

const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")


## Point heights of one horizon mesh. The meshes are axis-aligned grids of
## triangles, so each triangle is filed under the grid cell of its lowest
## corner coordinates, recovered from the mesh's own vertex positions.
class HeightField extends RefCounted:
	var xs := PackedFloat64Array()
	var zs := PackedFloat64Array()
	var vertices := PackedVector3Array()
	var cells := {}
	var bounds := Rect2()

	func _init(p_instance: MeshInstance3D) -> void:
		if p_instance == null or p_instance.mesh == null or p_instance.mesh.get_surface_count() == 0:
			return
		var arrays := p_instance.mesh.surface_get_arrays(0)
		for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			vertices.append(p_instance.transform * vertex)
		var x_set := {}
		var z_set := {}
		for vertex in vertices:
			x_set[vertex.x] = true
			z_set[vertex.z] = true
		var x_values: Array = x_set.keys()
		var z_values: Array = z_set.keys()
		x_values.sort()
		z_values.sort()
		xs = PackedFloat64Array(x_values)
		zs = PackedFloat64Array(z_values)
		bounds = Rect2(xs[0], zs[0], xs[-1] - xs[0], zs[-1] - zs[0])
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for start in range(0, indices.size(), 3):
			var a := vertices[indices[start]]
			var b := vertices[indices[start + 1]]
			var c := vertices[indices[start + 2]]
			var key := Vector2i(xs.bsearch(minf(a.x, minf(b.x, c.x))), zs.bsearch(minf(a.z, minf(b.z, c.z))))
			if not cells.has(key):
				cells[key] = []
			(cells[key] as Array).append([a, b, c])

	## Surface height at a plan point, or NAN where no triangle covers it.
	func height(p_x: float, p_z: float) -> float:
		if xs.is_empty() or p_x < xs[0] or p_x > xs[-1] or p_z < zs[0] or p_z > zs[-1]:
			return NAN
		var i := clampi(xs.bsearch(p_x, false) - 1, 0, xs.size() - 2)
		var j := clampi(zs.bsearch(p_z, false) - 1, 0, zs.size() - 2)
		for triangle: Array in cells.get(Vector2i(i, j), []):
			var weights := _barycentric(Vector2(p_x, p_z), triangle[0], triangle[1], triangle[2])
			if weights.x >= -1.0e-6 and weights.y >= -1.0e-6 and weights.z >= -1.0e-6:
				return weights.x * triangle[0].y + weights.y * triangle[1].y + weights.z * triangle[2].y
		return NAN

	static func _barycentric(p: Vector2, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
		var v0 := Vector2(b.x - a.x, b.z - a.z)
		var v1 := Vector2(c.x - a.x, c.z - a.z)
		var v2 := p - Vector2(a.x, a.z)
		var denominator := v0.x * v1.y - v1.x * v0.y
		if absf(denominator) < 1.0e-12:
			return Vector3(-1, -1, -1)
		var u := (v2.x * v1.y - v1.x * v2.y) / denominator
		var v := (v0.x * v2.y - v2.x * v0.y) / denominator
		return Vector3(1.0 - u - v, u, v)


## Smallest clearance below a set of points of the highest of the given
## surfaces, over the points any of them covers.
## {covered, points, min_clearance_m, worst}.
static func clearance_below(p_fields: Array, p_points: PackedVector3Array) -> Dictionary:
	var covered := 0
	var lowest := INF
	var worst := Vector3.ZERO
	for point in p_points:
		var ground := NAN
		for field: HeightField in p_fields:
			var height := field.height(point.x, point.z)
			if not is_nan(height):
				ground = height if is_nan(ground) else maxf(ground, height)
		if is_nan(ground):
			continue
		covered += 1
		var clearance := point.y - ground
		if clearance < lowest:
			lowest = clearance
			worst = point
	return {"covered": covered, "points": p_points.size(), "min_clearance_m": lowest, "worst": worst}


## Ribbon (terrain LOD 0) and road strip points: every vertex plus every
## triangle centroid and edge midpoint.
static func ribbon_points(p_description: CourseSceneBaker.SceneDescription) -> PackedVector3Array:
	var element: CourseSceneBaker.CourseGeneratorElement = p_description.elements.get(CourseSceneBaker.ELEMENT_KEY_TERRAIN)
	return _surface_points(element.lod(0).vertices(), element.lod(0).indices())


static func road_points(p_description: CourseSceneBaker.SceneDescription) -> PackedVector3Array:
	var out := PackedVector3Array()
	for chunk in p_description.strip_bake.chunks:
		var arrays: Array = (chunk.mesh as ArrayMesh).surface_get_arrays(0)
		out.append_array(_surface_points(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX]))
	return out


## Corridor samples: for every frame, points across the road plus `p_margin_m`
## on each side, on the banked road plane.
static func corridor_points(p_frames: Array, p_margin_m: float, p_across := 9) -> PackedVector3Array:
	var out := PackedVector3Array()
	for frame: Dictionary in p_frames:
		var half := float(frame["width_m"]) * 0.5 + p_margin_m
		for step in p_across:
			var offset := lerpf(-half, half, float(step) / float(p_across - 1))
			out.append((frame["position"] as Vector3) + (frame["right"] as Vector3) * offset)
	return out


## Corners and centroids of every upward-facing landmark triangle (mean vertex
## normal Y at least `p_min_normal_y`), in course space.
static func landmark_upward_points(p_root: Node3D, p_min_normal_y: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	if p_root == null:
		return out
	for node in p_root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		var transform := instance.transform
		var parent := instance.get_parent()
		while parent != null and parent != p_root:
			transform = (parent as Node3D).transform * transform
			parent = parent.get_parent()
		var normal_basis := transform.basis.inverse().transposed()
		for surface in instance.mesh.get_surface_count():
			var arrays := instance.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if indices.is_empty():
				indices.resize(vertices.size())
				for index in vertices.size():
					indices[index] = index
			for start in range(0, indices.size() - 2, 3):
				var normal := normal_basis * (normals[indices[start]] + normals[indices[start + 1]] + normals[indices[start + 2]])
				if normal.normalized().y < p_min_normal_y:
					continue
				var a := transform * vertices[indices[start]]
				var b := transform * vertices[indices[start + 1]]
				var c := transform * vertices[indices[start + 2]]
				out.append_array(PackedVector3Array([a, b, c, (a + b + c) / 3.0]))
	return out


## SHA-256 over node names, transforms, mesh arrays and material settings.
static func digest(p_root: Node3D) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	for node in p_root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		context.update(var_to_bytes([instance.name, instance.transform, instance.mesh.get_surface_count()]))
		for surface in instance.mesh.get_surface_count():
			context.update(var_to_bytes(instance.mesh.surface_get_arrays(surface)))
		var material := instance.material_override as StandardMaterial3D
		context.update(var_to_bytes([material.albedo_color, material.roughness, material.metallic_specular,
			material.vertex_color_use_as_albedo, instance.cast_shadow]))
	return context.finish().hex_encode()


static func _surface_points(p_vertices: PackedVector3Array, p_indices: PackedInt32Array) -> PackedVector3Array:
	var out := p_vertices.duplicate()
	for start in range(0, p_indices.size() - 2, 3):
		var a := p_vertices[p_indices[start]]
		var b := p_vertices[p_indices[start + 1]]
		var c := p_vertices[p_indices[start + 2]]
		out.append_array(PackedVector3Array([(a + b + c) / 3.0, (a + b) * 0.5, (b + c) * 0.5, (c + a) * 0.5]))
	return out
