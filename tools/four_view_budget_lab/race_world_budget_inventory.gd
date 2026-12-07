class_name RaceWorldBudgetInventory
extends RefCounted
## View-independent content counts of a built RaceWorld (PLAN M3.5).
##
## The frozen four-view ceilings were measured on particular content. These
## counts describe that content without a renderer, so the headless guard
## (`race_world_budget_inventory_check.gd`) can tell when it has grown past
## what was measured, and can catch duplicated per-view scene work: one
## WorldEnvironment, one sun and one camera per panel are expected.
##
## Every GeometryInstance3D in the tree is counted, visible or not: content
## that starts hidden and appears during a race (Riviera's aircraft crossing)
## is drawn in the measured laps too. Hidden instances, and MultiMesh
## instances beyond `visible_instance_count`, are also reported separately.
## Content a race creates later (nodes added after setup) is not in a setup
## inventory; the windowed lab records one at the end of each lap as well.
##
## Triangles are index count / 3 (vertex count / 3 for unindexed surfaces) per
## surface, times the instance count for MultiMesh nodes. Every LOD level
## that exists as a node is counted, whether or not a view would draw it.
## "Draw units" are surfaces per MeshInstance3D and per MultiMeshInstance3D.
## Geometry this cannot count in triangles (particles, sprites, labels, CSG)
## is counted as `unmeasured_geometry_instances`.
##
## Transparency follows what Godot 4.7's renderers key on, not keywords.
## Per the spatial shader reference, ALPHA "If read from or written to, the
## material will go to the transparent pipeline", and `blend_mix` is the
## default blend mode. The Compatibility renderer
## (drivers/gles3/storage/material_storage.cpp, SceneShaderData) treats a
## shader as transparent when it uses ALPHA without ALPHA_SCISSOR_THRESHOLD
## or ALPHA_HASH_SCALE, reads the screen, depth or normal-roughness texture,
## or blends with add, sub or mul. `material_pass()` applies those rules to
## shader code (comments stripped) and to BaseMaterial3D's equivalent flags,
## counts premultiplied-alpha blending and code it cannot see (#include) as
## transparent, and also follows next passes, overlays and the instance's
## own `transparency` and visibility-range fade.

enum Pass { OPAQUE, ALPHA_CLIP, TRANSPARENT }

const SCHEMA := "roadstorm.race_world_budget.inventory.v2"
const SCREEN_READ_HINTS := ["hint_screen_texture", "hint_depth_texture", "hint_normal_roughness_texture"]
const BLENDING_RENDER_MODES := ["blend_add", "blend_sub", "blend_mul", "blend_premul_alpha"]


static func measure(p_race: RaceWorld) -> Dictionary:
	var counts := {
		"geometry_instances": 0, "draw_units": 0, "triangles": 0,
		"shadow_caster_instances": 0, "shadow_caster_triangles": 0, "unranged_triangles": 0,
		"multimesh_instances": 0, "hidden_geometry_instances": 0, "hidden_triangles": 0,
		"transparent_surfaces": 0, "alpha_clip_surfaces": 0, "unmeasured_geometry_instances": 0,
	}
	for node in p_race.find_children("*", "GeometryInstance3D", true, false):
		_count_geometry(node as GeometryInstance3D, counts)
	var suns := p_race.find_children("*", "DirectionalLight3D", true, false)
	var sun := suns[0] as DirectionalLight3D if not suns.is_empty() else null
	var cameras := p_race.find_children("*", "Camera3D", true, false)
	var current_cameras := 0
	for camera: Camera3D in cameras:
		if camera.current:
			current_cameras += 1
	counts.merge({
		"schema": SCHEMA,
		"world_environments": p_race.find_children("*", "WorldEnvironment", true, false).size(),
		"directional_lights": suns.size(),
		"omni_and_spot_lights": p_race.find_children("*", "OmniLight3D", true, false).size() + p_race.find_children("*", "SpotLight3D", true, false).size(),
		"cameras": cameras.size(), "current_cameras": current_cameras,
		"sub_viewports": p_race.find_children("*", "SubViewport", true, false).size(),
		"root_viewport_3d_camera": p_race.get_viewport().get_camera_3d() != null,
		"sun_shadow_enabled": sun.shadow_enabled if sun != null else false,
		"sun_shadow_splits": [1, 2, 4][sun.directional_shadow_mode] if sun != null else 0,
		"sun_shadow_max_distance_m": sun.directional_shadow_max_distance if sun != null else 0.0,
	})
	return counts


static func _count_geometry(p_geometry: GeometryInstance3D, p_counts: Dictionary) -> void:
	var hidden := not p_geometry.is_visible_in_tree()
	var mesh: Mesh = null
	var copies := 1
	var hidden_copies := 0
	if p_geometry is MeshInstance3D:
		mesh = (p_geometry as MeshInstance3D).mesh
	elif p_geometry is MultiMeshInstance3D:
		var multimesh := (p_geometry as MultiMeshInstance3D).multimesh
		if multimesh != null:
			mesh = multimesh.mesh
			copies = multimesh.instance_count
			if multimesh.visible_instance_count >= 0:
				hidden_copies = copies - mini(copies, multimesh.visible_instance_count)
			p_counts["multimesh_instances"] += 1
	else:
		# Drawn content without a countable mesh. Sprites and labels without
		# an alpha cut are drawn in the transparent pass.
		p_counts["unmeasured_geometry_instances"] += 1
		var sprite_blend := (p_geometry is SpriteBase3D and (p_geometry as SpriteBase3D).alpha_cut == SpriteBase3D.ALPHA_CUT_DISABLED) \
			or (p_geometry is Label3D and (p_geometry as Label3D).alpha_cut == Label3D.ALPHA_CUT_DISABLED)
		if sprite_blend or instance_pass(p_geometry) == Pass.TRANSPARENT:
			p_counts["transparent_surfaces"] += 1
		return
	if mesh == null:
		# An empty MeshInstance3D or MultiMeshInstance3D draws nothing.
		return
	var mesh_triangles := mesh_triangle_count(mesh)
	var total := mesh_triangles * copies
	p_counts["geometry_instances"] += 1
	p_counts["draw_units"] += mesh.get_surface_count()
	p_counts["triangles"] += total
	if hidden:
		p_counts["hidden_geometry_instances"] += 1
		p_counts["hidden_triangles"] += total
	else:
		p_counts["hidden_triangles"] += mesh_triangles * hidden_copies
	if p_geometry.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		p_counts["shadow_caster_instances"] += 1
		p_counts["shadow_caster_triangles"] += total
	if p_geometry.visibility_range_end <= 0.0 and p_geometry.visibility_parent.is_empty():
		p_counts["unranged_triangles"] += total
	for surface in mesh.get_surface_count():
		var material: Material = p_geometry.material_override
		if material == null and p_geometry is MeshInstance3D:
			material = (p_geometry as MeshInstance3D).get_active_material(surface)
		if material == null:
			material = mesh.surface_get_material(surface)
		var surface_pass: int = [instance_pass(p_geometry), material_pass(material), material_pass(p_geometry.material_overlay)].max()
		if surface_pass == Pass.TRANSPARENT:
			p_counts["transparent_surfaces"] += 1
		elif surface_pass == Pass.ALPHA_CLIP:
			p_counts["alpha_clip_surfaces"] += 1


## Instance settings that draw every surface in the transparent pass: the
## per-instance `transparency` and a visibility-range fade.
static func instance_pass(p_geometry: GeometryInstance3D) -> Pass:
	if p_geometry.transparency > 0.0 or p_geometry.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED:
		return Pass.TRANSPARENT
	return Pass.OPAQUE


static func mesh_triangle_count(p_mesh: Mesh) -> int:
	var total := 0
	for surface in p_mesh.get_surface_count():
		var arrays := p_mesh.surface_get_arrays(surface)
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]
		if indices is PackedInt32Array and not (indices as PackedInt32Array).is_empty():
			total += (indices as PackedInt32Array).size() / 3
		else:
			total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total


## The pass a material and its next passes draw in: the most transparent of
## the chain. Null is Godot's default opaque material; a material type this
## does not know, and a chain longer than 16 materials, count as transparent.
static func material_pass(p_material: Material) -> Pass:
	var worst := Pass.OPAQUE
	var material := p_material
	var guard := 0
	while material != null and guard < 16:
		var current := Pass.TRANSPARENT
		if material is BaseMaterial3D:
			current = _base_material_pass(material as BaseMaterial3D)
		elif material is ShaderMaterial:
			current = shader_pass((material as ShaderMaterial).shader)
		if current > worst:
			worst = current
		material = material.next_pass
		guard += 1
	return Pass.TRANSPARENT if material != null else worst


static func _base_material_pass(p_material: BaseMaterial3D) -> Pass:
	if p_material.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS]:
		return Pass.TRANSPARENT
	if p_material.blend_mode != BaseMaterial3D.BLEND_MODE_MIX:
		return Pass.TRANSPARENT
	# Refraction reads the screen texture, proximity fade the depth texture,
	# and pixel-alpha distance fade writes ALPHA.
	if p_material.refraction_enabled or p_material.proximity_fade_enabled \
			or p_material.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA:
		return Pass.TRANSPARENT
	if p_material.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH]:
		return Pass.ALPHA_CLIP
	return Pass.OPAQUE


## Classifies spatial shader code by the renderer's rules (see the class
## documentation). Comments are removed first, so a commented-out ALPHA does
## not count.
static func shader_pass(p_shader: Shader) -> Pass:
	if p_shader == null:
		return Pass.OPAQUE
	var code := _strip_comments(p_shader.code)
	if code.contains("#include"):
		return Pass.TRANSPARENT
	for render_mode in _render_modes(code):
		if render_mode in BLENDING_RENDER_MODES:
			return Pass.TRANSPARENT
	for hint in SCREEN_READ_HINTS:
		if _has_word(code, hint):
			return Pass.TRANSPARENT
	if not _has_word(code, "ALPHA"):
		return Pass.OPAQUE
	if _has_word(code, "ALPHA_SCISSOR_THRESHOLD") or _has_word(code, "ALPHA_HASH_SCALE"):
		return Pass.ALPHA_CLIP
	return Pass.TRANSPARENT


static func _strip_comments(p_code: String) -> String:
	var block := RegEx.create_from_string("(?s)/\\*.*?\\*/")
	var line := RegEx.create_from_string("//[^\\n]*")
	return line.sub(block.sub(p_code, " ", true), "", true)


static func _render_modes(p_code: String) -> Array[String]:
	var out: Array[String] = []
	for found in RegEx.create_from_string("\\brender_mode\\s+([^;]*);").search_all(p_code):
		for item in found.get_string(1).split(",", false):
			out.append(item.strip_edges())
	return out


## True when `p_word` occurs as a whole identifier (ALPHA does not match
## ALPHA_SCISSOR_THRESHOLD).
static func _has_word(p_code: String, p_word: String) -> bool:
	return RegEx.create_from_string("\\b" + p_word + "\\b").search(p_code) != null
