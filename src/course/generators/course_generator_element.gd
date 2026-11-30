class_name CourseGeneratorElement
extends RefCounted

## Shared instancing/LOD descriptor for the M2.4 course generators.
##
## One element names a repeatable piece of course geometry: a small ordered set
## of mesh levels (index 0 is the most detailed) and a list of instance
## transforms. A consumer picks a level by distance and draws the mesh at each
## transform. The descriptor owns no `Node`, `MultiMesh`, scene, physics body,
## clock or RNG, so it can be built and inspected headlessly.
##
## LOD distances. `lod_switch_distances[i]` is the camera distance at or beyond
## which level `i` is replaced by level `i+1`; the last entry is the maximum
## draw distance, at or beyond which the element is not drawn. Distances are
## strictly increasing and non-negative. A single-level element has one entry.
##
## Instances. Each instance is a `Transform3D` plus an integer `variation` a
## consumer can use to select a material or mesh variant. The transform's
## origin is the element's placement point in world units; its basis carries
## the element's orientation. The barrier posts use the frame basis
## (`Basis(right, up, -forward)`) and the post base as the origin.
##
## `bounds_for_lod()` transforms every mesh vertex by every instance and
## returns the exact world-space union, so a consumer can cull or chunk the
## element without a scene. Construction is pure and deterministic; `make()`
## validates and returns null on an inconsistent input without logging.

var _key := ""
var _surface_id := ""
var _lods: Array[CourseGeneratorMesh] = []
var _lod_names: Array[String] = []
var _lod_switch_distances: Array[float] = []
var _max_draw_distance_m := 0.0
var _instances: Array[Dictionary] = []

var key: String: get = _get_key
var surface_id: String: get = _get_surface_id
var lod_count: int: get = _get_lod_count
var lod_names: Array[String]: get = _get_lod_names
var lod_switch_distances: Array[float]: get = _get_lod_switch_distances
var max_draw_distance_m: float: get = _get_max_draw_distance_m
var instance_count: int: get = _get_instance_count
var instances: Array[Dictionary]: get = _get_instances


static func make(
	p_key: String,
	p_surface_id: String,
	p_lods: Array,
	p_lod_names: Array[String],
	p_lod_switch_distances: Array[float],
	p_max_draw_distance_m: float,
	p_instances: Array[Dictionary]
) -> CourseGeneratorElement:
	var element := CourseGeneratorElement.new()
	if not element._adopt(
		p_key,
		p_surface_id,
		p_lods,
		p_lod_names,
		p_lod_switch_distances,
		p_max_draw_distance_m,
		p_instances
	):
		return null
	return element


func _adopt(
	p_key: String,
	p_surface_id: String,
	p_lods: Array,
	p_lod_names: Array[String],
	p_lod_switch_distances: Array[float],
	p_max_draw_distance_m: float,
	p_instances: Array[Dictionary]
) -> bool:
	var key := str(p_key)
	if key.strip_edges().is_empty():
		return false
	if p_lods.is_empty():
		return false
	if p_lod_names.size() != p_lods.size():
		return false
	if p_lod_switch_distances.size() != p_lods.size():
		return false
	var seen := {}
	for name in p_lod_names:
		var text := str(name)
		if text.strip_edges().is_empty() or seen.has(text):
			return false
		seen[text] = true
	var previous := -1.0
	for distance in p_lod_switch_distances:
		if not is_finite(distance) or distance < 0.0 or distance <= previous:
			return false
		previous = distance
	if not is_finite(p_max_draw_distance_m) or p_max_draw_distance_m <= 0.0:
		return false
	if p_max_draw_distance_m != float(p_lod_switch_distances[p_lod_switch_distances.size() - 1]):
		return false
	for lod in p_lods:
		if typeof(lod) != TYPE_OBJECT or not (lod is CourseGeneratorMesh):
			return false
	for instance in p_instances:
		if typeof(instance) != TYPE_DICTIONARY:
			return false
		if not instance.has("transform"):
			return false
		var transform: Transform3D = instance["transform"]
		if not _finite_basis(transform.basis) or not _finite_vector3(transform.origin):
			return false
		if instance.has("variation") and typeof(instance["variation"]) != TYPE_INT:
			return false

	_key = key
	_surface_id = str(p_surface_id)
	_lods = []
	for lod in p_lods:
		_lods.append(lod)
	_lod_names = []
	for name in p_lod_names:
		_lod_names.append(str(name))
	_lod_switch_distances = []
	for distance in p_lod_switch_distances:
		_lod_switch_distances.append(float(distance))
	_max_draw_distance_m = float(p_max_draw_distance_m)
	_instances = []
	for instance in p_instances:
		_instances.append({
			"transform": (instance["transform"] as Transform3D),
			"variation": int(instance.get("variation", 0)),
		})
	return true


func _get_key() -> String:
	return _key


func _get_surface_id() -> String:
	return _surface_id


func _get_lod_count() -> int:
	return _lods.size()


func _get_lod_names() -> Array[String]:
	return _lod_names.duplicate()


func _get_lod_switch_distances() -> Array[float]:
	return _lod_switch_distances.duplicate()


func _get_max_draw_distance_m() -> float:
	return _max_draw_distance_m


func _get_instance_count() -> int:
	return _instances.size()


## A fresh mutable copy of the instance list. Mutating it cannot reach the
## stored descriptor.
func _get_instances() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for instance in _instances:
		out.append({
			"transform": instance["transform"],
			"variation": int(instance["variation"]),
		})
	return out


func lod(p_level: int) -> CourseGeneratorMesh:
	if p_level < 0 or p_level >= _lods.size():
		return null
	return _lods[p_level]


func instance(p_index: int) -> Dictionary:
	if p_index < 0 or p_index >= _instances.size():
		return {}
	return {
		"transform": _instances[p_index]["transform"],
		"variation": int(_instances[p_index]["variation"]),
	}


## Exact world-space union of the mesh vertices transformed by every instance,
## for one LOD level. Returns an empty `AABB` when the level or instance list
## is empty.
func bounds_for_lod(p_level: int) -> AABB:
	var mesh := lod(p_level)
	if mesh == null or _instances.is_empty():
		return AABB()
	var mesh_vertices := mesh.vertices()
	var bounds := AABB()
	for instance in _instances:
		var transform: Transform3D = instance["transform"]
		for vertex in mesh_vertices:
			var world := transform * vertex
			bounds = bounds.merge(AABB(world, Vector3.ZERO))
	return bounds


func summary() -> Dictionary:
	var lod_summaries := []
	for mesh in _lods:
		lod_summaries.append(mesh.summary())
	return {
		"key": _key,
		"surface_id": _surface_id,
		"lod_count": _lods.size(),
		"lod_names": _lod_names.duplicate(),
		"lod_switch_distances": _lod_switch_distances.duplicate(),
		"max_draw_distance_m": _max_draw_distance_m,
		"instance_count": _instances.size(),
		"lod_summaries": lod_summaries,
		"bounds": CourseGeneratorMesh.bounds_to_dictionary(bounds_for_lod(0)),
	}


func to_dictionary() -> Dictionary:
	var lods := []
	for mesh in _lods:
		lods.append(mesh.to_dictionary())
	var instances := []
	for instance in _instances:
		var transform: Transform3D = instance["transform"]
		var basis := transform.basis
		instances.append({
			"transform": {
				"basis": [
					[basis.x.x, basis.x.y, basis.x.z],
					[basis.y.x, basis.y.y, basis.y.z],
					[basis.z.x, basis.z.y, basis.z.z],
				],
				"origin": [transform.origin.x, transform.origin.y, transform.origin.z],
			},
			"variation": int(instance["variation"]),
		})
	return {
		"key": _key,
		"surface_id": _surface_id,
		"lod_names": _lod_names.duplicate(),
		"lod_switch_distances": _lod_switch_distances.duplicate(),
		"max_draw_distance_m": _max_draw_distance_m,
		"lods": lods,
		"instances": instances,
	}


static func _finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)


static func _finite_basis(p_basis: Basis) -> bool:
	return (
		_finite_vector3(p_basis.x)
		and _finite_vector3(p_basis.y)
		and _finite_vector3(p_basis.z)
	)
