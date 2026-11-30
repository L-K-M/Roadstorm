class_name CourseGeneratorMesh
extends RefCounted

## Plain, scene-free triangle mesh data for the M2.4 course generators.
##
## A mesh is an explicit triangle soup: a vertex array with matching normal and
## UV arrays, an index array whose length is a multiple of three, and a
## per-vertex surface id into a small name table. It owns no `ArrayMesh`,
## `Resource`, `Node`, physics body, clock or RNG. A consumer can turn it into
## an `ArrayMesh` or an instanced batch without a running scene.
##
## Positions use Godot world units (metres) with +Y up and world forward -Z,
## the same frame as the road pipeline. Normals are unit vectors. UVs are
## `(lateral, station)` for swept geometry: `uv.y` is the station `s` in
## metres, unscaled.
##
## Winding policy. Godot renders a clockwise triangle as the front face for
## `CULL_BACK` materials, so the right-hand-rule normal of a front triangle
## points opposite the outward surface normal. `Builder.add_quad()` orients
## every quad so the stored outward normal is the front-face side. The
## generators supply that outward normal explicitly; the laboratory verifies
## it per triangle.
##
## Surface ids. Each vertex names one surface (`terrain`, `tunnel_interior`,
## `tunnel_exterior`, `tunnel_springline`, `tunnel_entrance_cap`,
## `tunnel_exit_cap`, `barrier_top`, `barrier_inner`, `barrier_outer`,
## `barrier_post`). Surface names are unique and stable; the laboratory counts
## vertices per surface and checks tunnel caps and interior normals by name.
##
## Construction is pure and deterministic. `make()` validates the arrays and
## returns null on an inconsistent input without logging, so a generator can
## convert that into its own structured refusal. The laboratory is the
## authoritative check of the emitted data.

const SURFACE_DEFAULT := "geometry"

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _uvs := PackedVector2Array()
var _indices := PackedInt32Array()
var _surface_ids := PackedInt32Array()
var _surface_names: Array[String] = []
var _bounds := AABB()
var _surface_vertex_counts: Array[int] = []

var vertex_count: int: get = _get_vertex_count
var triangle_count: int: get = _get_triangle_count
var surface_count: int: get = _get_surface_count
var surface_names: Array[String]: get = _get_surface_names
var bounds: AABB: get = _get_bounds


static func make(
	p_vertices: PackedVector3Array,
	p_normals: PackedVector3Array,
	p_uvs: PackedVector2Array,
	p_indices: PackedInt32Array,
	p_surface_ids: PackedInt32Array,
	p_surface_names: Array[String]
) -> CourseGeneratorMesh:
	var mesh := CourseGeneratorMesh.new()
	if not mesh._adopt(
		p_vertices, p_normals, p_uvs, p_indices, p_surface_ids, p_surface_names
	):
		return null
	return mesh


func _adopt(
	p_vertices: PackedVector3Array,
	p_normals: PackedVector3Array,
	p_uvs: PackedVector2Array,
	p_indices: PackedInt32Array,
	p_surface_ids: PackedInt32Array,
	p_surface_names: Array[String]
) -> bool:
	if p_vertices.is_empty():
		return false
	if p_normals.size() != p_vertices.size():
		return false
	if p_uvs.size() != p_vertices.size():
		return false
	if p_surface_ids.size() != p_vertices.size():
		return false
	if p_indices.size() % 3 != 0:
		return false
	if p_surface_names.is_empty():
		return false
	var seen := {}
	for name in p_surface_names:
		var key := str(name)
		if key.strip_edges().is_empty():
			return false
		if seen.has(key):
			return false
		seen[key] = true

	for vector in p_vertices:
		if not _finite_vector3(vector):
			return false
	for vector in p_normals:
		if not _finite_vector3(vector):
			return false
	for uv in p_uvs:
		if not is_finite(uv.x) or not is_finite(uv.y):
			return false
	for index in p_indices:
		if index < 0 or index >= p_vertices.size():
			return false
	for surface in p_surface_ids:
		if surface < 0 or surface >= p_surface_names.size():
			return false

	_vertices = p_vertices.duplicate()
	_normals = p_normals.duplicate()
	_uvs = p_uvs.duplicate()
	_indices = p_indices.duplicate()
	_surface_ids = p_surface_ids.duplicate()
	_surface_names = []
	for name in p_surface_names:
		_surface_names.append(str(name))
	_recompute_bounds()
	return true


func _get_vertex_count() -> int:
	return _vertices.size()


func _get_triangle_count() -> int:
	return _indices.size() / 3


func _get_surface_count() -> int:
	return _surface_names.size()


func _get_surface_names() -> Array[String]:
	return _surface_names.duplicate()


func _get_bounds() -> AABB:
	return _bounds


func vertex(p_index: int) -> Vector3:
	if p_index < 0 or p_index >= _vertices.size():
		return Vector3.ZERO
	return _vertices[p_index]


func normal(p_index: int) -> Vector3:
	if p_index < 0 or p_index >= _normals.size():
		return Vector3.ZERO
	return _normals[p_index]


func uv(p_index: int) -> Vector2:
	if p_index < 0 or p_index >= _uvs.size():
		return Vector2.ZERO
	return _uvs[p_index]


func index(p_index: int) -> int:
	if p_index < 0 or p_index >= _indices.size():
		return -1
	return _indices[p_index]


func surface_id(p_index: int) -> int:
	if p_index < 0 or p_index >= _surface_ids.size():
		return -1
	return _surface_ids[p_index]


func surface_name(p_surface: int) -> String:
	if p_surface < 0 or p_surface >= _surface_names.size():
		return ""
	return _surface_names[p_surface]


func surface_vertex_count(p_surface: int) -> int:
	if p_surface < 0 or p_surface >= _surface_vertex_counts.size():
		return 0
	return _surface_vertex_counts[p_surface]


## A fresh copy of the vertex array. Mutating it cannot reach the stored mesh.
func vertices() -> PackedVector3Array:
	return _vertices.duplicate()


## A fresh copy of the normal array.
func normals() -> PackedVector3Array:
	return _normals.duplicate()


## A fresh copy of the UV array.
func uvs() -> PackedVector2Array:
	return _uvs.duplicate()


## A fresh copy of the index array.
func indices() -> PackedInt32Array:
	return _indices.duplicate()


## A fresh copy of the per-vertex surface id array.
func surface_ids() -> PackedInt32Array:
	return _surface_ids.duplicate()


func summary() -> Dictionary:
	var counts := {}
	for name in _surface_names:
		counts[name] = 0
	for surface in _surface_ids:
		counts[_surface_names[surface]] += 1
	return {
		"vertex_count": _vertices.size(),
		"triangle_count": _indices.size() / 3,
		"surface_count": _surface_names.size(),
		"surface_names": _surface_names.duplicate(),
		"surface_vertex_counts": counts,
		"bounds": bounds_to_dictionary(_bounds),
	}


func to_dictionary() -> Dictionary:
	var vertices := []
	for vector in _vertices:
		vertices.append([vector.x, vector.y, vector.z])
	var normals := []
	for vector in _normals:
		normals.append([vector.x, vector.y, vector.z])
	var uvs := []
	for uv in _uvs:
		uvs.append([uv.x, uv.y])
	var indices := []
	for index in _indices:
		indices.append(index)
	var surface_ids := []
	for surface in _surface_ids:
		surface_ids.append(surface)
	return {
		"vertex_count": _vertices.size(),
		"triangle_count": _indices.size() / 3,
		"surface_names": _surface_names.duplicate(),
		"vertices": vertices,
		"normals": normals,
		"uvs": uvs,
		"indices": indices,
		"surface_ids": surface_ids,
		"bounds": bounds_to_dictionary(_bounds),
	}


static func bounds_to_dictionary(p_bounds: AABB) -> Dictionary:
	return {
		"position": [p_bounds.position.x, p_bounds.position.y, p_bounds.position.z],
		"size": [p_bounds.size.x, p_bounds.size.y, p_bounds.size.z],
	}


func _recompute_bounds() -> void:
	if _vertices.is_empty():
		_bounds = AABB()
		_surface_vertex_counts = []
		for _index in range(_surface_names.size()):
			_surface_vertex_counts.append(0)
		return
	var bounds := AABB(_vertices[0], Vector3.ZERO)
	for index in range(1, _vertices.size()):
		bounds = bounds.merge(AABB(_vertices[index], Vector3.ZERO))
	_bounds = bounds
	_surface_vertex_counts = []
	for _index in range(_surface_names.size()):
		_surface_vertex_counts.append(0)
	for surface in _surface_ids:
		_surface_vertex_counts[surface] += 1


static func _finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)


## Accumulates vertices and triangles for one `CourseGeneratorMesh`.
##
## `add_quad()` takes the four corner vertex indices in perimeter order and the
## desired outward surface normal. It splits along the p0-p2 diagonal and flips
## the triangle order when necessary, so the front face (Godot's clockwise
## winding) points along the outward normal. The generator supplies the normal;
## the mesh stores it per vertex.
class Builder extends RefCounted:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var surface_ids := PackedInt32Array()
	var surface_names: Array[String] = []
	var _surface_lookup: Dictionary = {}


	func add_surface(p_name: String) -> int:
		var name := str(p_name)
		if _surface_lookup.has(name):
			return int(_surface_lookup[name])
		var id := surface_names.size()
		surface_names.append(name)
		_surface_lookup[name] = id
		return id


	func add_vertex(
		p_position: Vector3,
		p_normal: Vector3,
		p_uv: Vector2,
		p_surface: int
	) -> int:
		vertices.append(p_position)
		normals.append(p_normal)
		uvs.append(p_uv)
		surface_ids.append(p_surface)
		return vertices.size() - 1


	func add_quad(
		p_i0: int,
		p_i1: int,
		p_i2: int,
		p_i3: int,
		p_outward_normal: Vector3
	) -> void:
		var a := vertices[p_i0]
		var b := vertices[p_i1]
		var c := vertices[p_i2]
		var rhs := (b - a).cross(c - a)
		if rhs.dot(p_outward_normal) > 0.0:
			indices.append_array(PackedInt32Array([p_i0, p_i2, p_i1, p_i0, p_i3, p_i2]))
		else:
			indices.append_array(PackedInt32Array([p_i0, p_i1, p_i2, p_i0, p_i2, p_i3]))


	func build() -> CourseGeneratorMesh:
		return CourseGeneratorMesh.make(
			vertices, normals, uvs, indices, surface_ids, surface_names
		)
