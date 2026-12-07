class_name CarShadowProxy
extends RefCounted
## One shadow draw per car instead of one per material surface (PLAN M3.5).
##
## A starter car mesh has four material surfaces (body, glass, tire, trim).
## The course sun's shadow passes draw every caster surface separately, so a
## car costs four draw calls in every directional shadow split of every view:
## with four splits and four local panels, up to 64 shadow draws per car per
## frame. The depth a car writes into a shadow map does not depend on its
## materials, so the same triangles merged into one surface cast the same
## shadow.
##
## `attach()` gives a car visual one shadow-only child that draws the merged
## surfaces, and stops the visual itself from casting. The visual keeps its
## mesh, materials, transform and visibility; the child follows them. Merged
## meshes are shared per source mesh path, so cars of one model share one
## shadow mesh.
##
## A visual is left unchanged (and keeps casting) when any surface material is
## not an opaque `BaseMaterial3D`, when the surfaces disagree on cull mode,
## when it has a material override, or when the mesh is not an indexed
## `ArrayMesh`: in those cases one merged surface could cast a different
## shadow.
##
## Cache lifetime: `_merged_by_key` is process-wide and never cleared. It holds
## one merged mesh per source mesh path and cull mode for the life of the
## process, so later races reuse the merge, and the meshes are freed at exit.
## A starter car's merged mesh stores 133 to 144 KB, 1.6 MB for all twelve
## (tests/presentation/test_car_shadow_proxy.gd reports the sizes). A mesh
## reimported at the same path while the game runs keeps casting the old
## merged shadow until the process restarts.

const PROXY_NAME := "ShadowProxy"
const PROXY_META := &"car_shadow_proxy"

static var _merged_by_key: Dictionary = {}


## Returns the proxy, or null when the visual was left casting by itself.
static func attach(p_visual: MeshInstance3D, p_cache_key: String) -> MeshInstance3D:
	if p_visual == null or not p_visual.mesh is ArrayMesh or p_visual.material_override != null:
		return null
	var mesh := p_visual.mesh as ArrayMesh
	var cull_mode := -1
	for surface in mesh.get_surface_count():
		var material := p_visual.get_active_material(surface) as BaseMaterial3D
		if material == null or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return null
		if cull_mode >= 0 and material.cull_mode != cull_mode:
			return null
		cull_mode = material.cull_mode
	var key := "%s#%d" % [p_cache_key, cull_mode]
	var merged: ArrayMesh = _merged_by_key.get(key)
	if merged == null:
		merged = merged_mesh(mesh, cull_mode)
		if merged == null:
			return null
		_merged_by_key[key] = merged
	var proxy := MeshInstance3D.new()
	proxy.name = PROXY_NAME
	proxy.mesh = merged
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	proxy.set_meta(PROXY_META, true)
	p_visual.add_child(proxy)
	p_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return proxy


## All triangles of every surface in one surface with one opaque material of
## the given cull mode. Positions, normals and winding are copied unchanged.
##
## The imported car surfaces carry automatic LOD index lists, which the
## renderer also uses in shadow passes. The merged surface gets one LOD level
## at every threshold any source surface uses, built from each surface's own
## level for that threshold. Godot picks a surface's last level whose
## threshold the instance's distance metric reaches, and that metric is the
## same for every surface of an instance, so the merged surface draws exactly
## the triangles the separate surfaces drew at every distance. Returns null
## when a surface is not an indexed triangle list or its levels are not in
## ascending threshold order.
static func merged_mesh(p_mesh: ArrayMesh, p_cull_mode: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var surface_levels: Array[Dictionary] = []
	var thresholds: Array[float] = []
	for surface in p_mesh.get_surface_count():
		if p_mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return null
		var arrays := p_mesh.surface_get_arrays(surface)
		var surface_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var surface_normals: Variant = arrays[Mesh.ARRAY_NORMAL]
		var surface_indices: Variant = arrays[Mesh.ARRAY_INDEX]
		if not surface_indices is PackedInt32Array or (surface_indices as PackedInt32Array).is_empty():
			return null
		if not surface_normals is PackedVector3Array or (surface_normals as PackedVector3Array).size() != surface_vertices.size():
			return null
		var base := vertices.size()
		vertices.append_array(surface_vertices)
		normals.append_array(surface_normals)
		var full := _offset(surface_indices, base)
		indices.append_array(full)
		var levels: Array[Dictionary] = []
		var stored: Dictionary = RenderingServer.mesh_get_surface(p_mesh.get_rid(), surface)
		for lod: Dictionary in stored.get("lods", []):
			var edge := float(lod["edge_length"])
			if not levels.is_empty() and edge <= float(levels[-1]["edge"]):
				return null
			var lod_indices := _decode_indices(lod["index_data"], surface_vertices.size())
			if lod_indices.is_empty():
				return null
			levels.append({"edge": edge, "indices": _offset(lod_indices, base)})
			if not thresholds.has(edge):
				thresholds.append(edge)
		surface_levels.append({"full": full, "levels": levels})
	thresholds.sort()
	var lods := {}
	for threshold in thresholds:
		var level := PackedInt32Array()
		for surface: Dictionary in surface_levels:
			var chosen: PackedInt32Array = surface["full"]
			for candidate: Dictionary in surface["levels"]:
				if float(candidate["edge"]) <= threshold:
					chosen = candidate["indices"]
			level.append_array(chosen)
		lods[threshold] = level
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var merged := ArrayMesh.new()
	merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	var material := StandardMaterial3D.new()
	material.resource_name = "CarShadowProxy"
	material.cull_mode = p_cull_mode as BaseMaterial3D.CullMode
	merged.surface_set_material(0, material)
	merged.resource_name = "CarShadowProxyMesh"
	return merged


static func _offset(p_indices: PackedInt32Array, p_base: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(p_indices.size())
	for position in p_indices.size():
		out[position] = p_indices[position] + p_base
	return out


## Godot stores 16-bit indices for surfaces of at most 65536 vertices and
## 32-bit indices otherwise.
static func _decode_indices(p_bytes: PackedByteArray, p_vertex_count: int) -> PackedInt32Array:
	if p_vertex_count > 65536:
		return p_bytes.to_int32_array()
	var out := PackedInt32Array()
	out.resize(p_bytes.size() / 2)
	for position in out.size():
		out[position] = p_bytes.decode_u16(position * 2)
	return out
