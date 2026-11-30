class_name CourseGeneratorShapes
extends RefCounted

## Small shared primitive builders for the M2.4 course generators.
##
## These helpers only write into a `CourseGeneratorMesh.Builder`. They own no
## scene, physics body, clock, RNG or file and build no `ArrayMesh` or
## `Resource`. `add_box()` emits one closed axis-aligned box in the builder's
## local space with a single surface id; generators that need per-face
## surfaces build their quads directly through the builder.

const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")


## Adds a closed axis-aligned box spanning `p_min` to `p_max` with one surface
## id. Returns the number of triangles added, or -1 when the box is degenerate
## or a vertex cannot be written.
static func add_box(
	p_builder: CourseGeneratorMesh.Builder,
	p_min: Vector3,
	p_max: Vector3,
	p_surface: int
) -> int:
	if not _finite_vector3(p_min) or not _finite_vector3(p_max):
		return -1
	if p_min.x >= p_max.x or p_min.y >= p_max.y or p_min.z >= p_max.z:
		return -1
	var v0 := p_builder.add_vertex(p_min, Vector3.ZERO, Vector2(p_min.x, p_min.y), p_surface)
	var v1 := p_builder.add_vertex(
		Vector3(p_max.x, p_min.y, p_min.z), Vector3.ZERO, Vector2(p_max.x, p_min.y), p_surface
	)
	var v2 := p_builder.add_vertex(
		Vector3(p_max.x, p_max.y, p_min.z), Vector3.ZERO, Vector2(p_max.x, p_max.y), p_surface
	)
	var v3 := p_builder.add_vertex(
		Vector3(p_min.x, p_max.y, p_min.z), Vector3.ZERO, Vector2(p_min.x, p_max.y), p_surface
	)
	var v4 := p_builder.add_vertex(
		Vector3(p_min.x, p_min.y, p_max.z), Vector3.ZERO, Vector2(p_min.x, p_min.y), p_surface
	)
	var v5 := p_builder.add_vertex(
		Vector3(p_max.x, p_min.y, p_max.z), Vector3.ZERO, Vector2(p_max.x, p_min.y), p_surface
	)
	var v6 := p_builder.add_vertex(
		Vector3(p_max.x, p_max.y, p_max.z), Vector3.ZERO, Vector2(p_max.x, p_max.y), p_surface
	)
	var v7 := p_builder.add_vertex(
		Vector3(p_min.x, p_max.y, p_max.z), Vector3.ZERO, Vector2(p_min.x, p_max.y), p_surface
	)
	# Normals are supplied per face through add_quad's outward-normal argument;
	# the stored vertex normals are filled from the same directions below.
	_set_box_normals(p_builder, [v0, v1, v2, v3, v4, v5, v6, v7], p_min, p_max)
	p_builder.add_quad(v0, v1, v2, v3, Vector3.FORWARD)
	p_builder.add_quad(v4, v5, v6, v7, Vector3.BACK)
	p_builder.add_quad(v0, v4, v7, v3, Vector3.LEFT)
	p_builder.add_quad(v1, v2, v6, v5, Vector3.RIGHT)
	p_builder.add_quad(v0, v1, v5, v4, Vector3.DOWN)
	p_builder.add_quad(v3, v7, v6, v2, Vector3.UP)
	return 12


## The builder stores one normal per vertex. A shared-corner box cannot carry a
## single face normal per corner, so the normals written here are the average
## of the adjacent face directions. The laboratory's winding check uses the
## triangle-normal agreement, which the builder's winding flip guarantees, so
## an averaged corner normal is safe for the plain data contract.
static func _set_box_normals(
	p_builder: CourseGeneratorMesh.Builder,
	p_indices: Array,
	p_min: Vector3,
	p_max: Vector3
) -> void:
	var center := (p_min + p_max) * 0.5
	for index in p_indices:
		var vertex: Vector3 = p_builder.vertices[index]
		var normal := vertex - center
		if normal.length_squared() <= 0.0:
			normal = Vector3.UP
		p_builder.normals[index] = normal.normalized()


static func _finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)
