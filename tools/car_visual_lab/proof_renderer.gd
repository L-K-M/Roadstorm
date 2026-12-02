extends RefCounted
## Small deterministic software renderer for proof images. It rasterizes the
## triangles returned by Godot's real OBJ importer, not generator-side data.

const BACKGROUND := Color(0.035, 0.045, 0.060, 1.0)
const LIGHT_DIRECTION := Vector3(-0.45, 0.82, -0.36)


static func render_mesh(
	mesh: ArrayMesh,
	material_colors: Dictionary,
	camera_position: Vector3,
	target: Vector3,
	image_size: Vector2i,
	yaw_radians: float = 0.0,
	margin_px: int = 18,
) -> Image:
	var triangles := _flatten_mesh(mesh, material_colors, yaw_radians)
	if triangles.is_empty():
		return Image.create(int(image_size.x), int(image_size.y), false, Image.FORMAT_RGBA8)
	var forward := (target - camera_position).normalized()
	var right := forward.cross(Vector3.UP).normalized()
	var up := right.cross(forward).normalized()
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	for triangle in triangles:
		for key in ["a", "b", "c"]:
			var point: Vector3 = triangle[key]
			var projected := _project(point, camera_position, right, up)
			minimum = minimum.min(projected)
			maximum = maximum.max(projected)
	var available := Vector2(image_size) - Vector2.ONE * float(margin_px * 2)
	var span := maximum - minimum
	var scale := minf(available.x / maxf(span.x, 0.001), available.y / maxf(span.y, 0.001))
	var offset := Vector2(image_size) * 0.5 - (minimum + maximum) * 0.5 * scale
	var image := Image.create(int(image_size.x), int(image_size.y), false, Image.FORMAT_RGBA8)
	image.fill(BACKGROUND)
	var depth_buffer := PackedFloat32Array()
	depth_buffer.resize(image_size.x * image_size.y)
	depth_buffer.fill(INF)
	for triangle in triangles:
		var points: Array[Vector3] = [triangle["a"], triangle["b"], triangle["c"]]
		var screen := PackedVector2Array()
		var depths := PackedFloat32Array()
		for point in points:
			var projected := _project(point, camera_position, right, up)
			screen.append(Vector2(projected.x * scale + offset.x, offset.y - projected.y * scale))
			depths.append((point - camera_position).dot(forward))
		var min_x := image_size.x
		var max_x := -1
		var min_y := image_size.y
		var max_y := -1
		for screen_point in screen:
			min_x = mini(min_x, int(floor(screen_point.x)))
			max_x = maxi(max_x, int(ceil(screen_point.x)))
			min_y = mini(min_y, int(floor(screen_point.y)))
			max_y = maxi(max_y, int(ceil(screen_point.y)))
		min_x = maxi(min_x, 0)
		max_x = mini(max_x, image_size.x - 1)
		min_y = maxi(min_y, 0)
		max_y = mini(max_y, image_size.y - 1)
		if min_x > max_x or min_y > max_y:
			continue
		var a := screen[0]
		var b := screen[1]
		var c := screen[2]
		var denominator := (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
		if absf(denominator) <= 0.000001:
			continue
		var color: Color = triangle["color"]
		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				var pixel := Vector2(float(x) + 0.5, float(y) + 0.5)
				var w0 := ((b.y - c.y) * (pixel.x - c.x) + (c.x - b.x) * (pixel.y - c.y)) / denominator
				var w1 := ((c.y - a.y) * (pixel.x - c.x) + (a.x - c.x) * (pixel.y - c.y)) / denominator
				var w2 := 1.0 - w0 - w1
				if w0 < -0.000001 or w1 < -0.000001 or w2 < -0.000001:
					continue
				var depth := w0 * depths[0] + w1 * depths[1] + w2 * depths[2]
				var buffer_index := y * image_size.x + x
				if depth >= depth_buffer[buffer_index]:
					continue
				depth_buffer[buffer_index] = depth
				image.set_pixel(x, y, color)
	return image


static func make_contact_sheet(images: Array[Image], columns: int, cell_size: Vector2i) -> Image:
	var rows := ceili(float(images.size()) / float(columns))
	var sheet := Image.create(columns * cell_size.x, rows * cell_size.y, false, Image.FORMAT_RGBA8)
	sheet.fill(BACKGROUND)
	for index in range(images.size()):
		var column := index % columns
		var row := floori(float(index) / float(columns))
		sheet.blit_rect(images[index], Rect2i(Vector2i.ZERO, cell_size), Vector2i(column * cell_size.x, row * cell_size.y))
	return sheet


static func _flatten_mesh(mesh: ArrayMesh, material_colors: Dictionary, yaw_radians: float) -> Array:
	var triangles := []
	var cosine := cos(yaw_radians)
	var sine := sin(yaw_radians)
	for surface in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var material_name := mesh.surface_get_name(surface)
		var base_color: Color = material_colors.get(material_name, Color(0.7, 0.7, 0.7))
		var triangle_count := indices.size() / 3 if not indices.is_empty() else vertices.size() / 3
		for triangle in range(triangle_count):
			var points: Array[Vector3] = []
			for corner in range(3):
				var vertex_index := indices[triangle * 3 + corner] if not indices.is_empty() else triangle * 3 + corner
				points.append(_rotate_y(vertices[vertex_index], cosine, sine))
			var geometric_cross := (points[1] - points[0]).cross(points[2] - points[0])
			if geometric_cross.length() <= 0.000001:
				continue
			# Imported Godot winding is clockwise; negate the cross for the
			# outward face normal used by this proof lighting model.
			var normal := -geometric_cross.normalized()
			var diffuse := maxf(normal.dot(LIGHT_DIRECTION.normalized()), 0.0)
			var shade := 0.42 + 0.58 * diffuse
			triangles.append({
				"a": points[0],
				"b": points[1],
				"c": points[2],
				"color": Color(base_color.r * shade, base_color.g * shade, base_color.b * shade, 1.0),
			})
	return triangles


static func _rotate_y(point: Vector3, cosine: float, sine: float) -> Vector3:
	return Vector3(point.x * cosine + point.z * sine, point.y, -point.x * sine + point.z * cosine)


static func _project(point: Vector3, camera_position: Vector3, right: Vector3, up: Vector3) -> Vector2:
	var relative := point - camera_position
	return Vector2(relative.dot(right), relative.dot(up))
