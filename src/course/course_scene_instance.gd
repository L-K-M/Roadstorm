class_name CourseSceneInstance
extends RefCounted

## Deterministic, scene-free scene-tree consumer for CourseSceneBaker.
##
## The returned root is detached. The caller owns it and must free it when
## finished. Neither entry point adds it to a SceneTree, renders it, or contacts
## a physics server. Collision bodies and shapes are ordinary off-tree resources;
## later integration is responsible for their registration and lifecycle.
##
## Description names such as "Road/Chunk_000" are logical identifiers, not valid
## Godot node names. The tree uses the final path component ("Chunk_000") under
## the explicitly described parent and preserves the full identifier in the
## `course_description_name` metadata. Thus no name is guessed or re-parented.
##
## Every described node is represented once by a Node3D (MeshInstance3D and
## StaticBody3D are Node3D subclasses). Mesh nodes are Node3D containers with one
## child render group per LOD, containing one MeshInstance3D per described
## instance. Instance transforms and variation metadata are preserved on the
## child nodes.
##
## LOD switching. Godot measures a visibility range from the camera to the
## centre of each render node's AABB. When every instance of a generator
## element is compact (see `LOD_REFERENCE_RADIUS_FRACTION`), every level is
## visible and draws inside its `lod_bands()` band. The last level carries the
## band's near limit and the cull distance; each nearer level keeps only its
## near limit and names the same instance's next level as its Godot
## `visibility_parent`, so it draws exactly while that node is hidden for
## being too close. One node therefore decides each handover: two levels
## never draw together, and no instance or MultiMesh cell nearer than the cull
## distance minus its margin is left without a level, including on the first
## frame after a camera cut. A cut must call `reset_physics_interpolation()` on
## the camera; otherwise the interpolated camera passes through intermediate
## distances and can show their levels for a frame.
## Course-spanning single instances (terrain, walls,
## decks, cliffs, tunnels, shoulders) are hundreds of metres across: their
## centre distance does not describe the distance to their geometry, so they
## keep only LOD 0 visible with no range, as before. So do compact elements
## that hold up an unbanded one (`LOD_HOLDS_UP`: bridge piers under a
## course-spanning deck), so they draw wherever it draws.
## `summary.lod_visibility` records the decision per element.
## In the MultiMesh path the piers are still batched: each spatial cell draws
## its piers as one pre-transformed mesh (`MERGED_ELEMENT_KEYS`), one draw
## call with no range, culled only against the camera frustum by bounds that
## enclose every pier in it.
##
## Collision owners get a StaticBody3D child with the described shape source.
## Instanced collision uses one CollisionShape3D per instance, never a
## regenerated aggregate.
##
## Materials. `instantiate(description)` assigns no material, exactly as
## before. `instantiate(description, look)` builds the identical tree and
## summary (same digest, same vertex/normal/UV/index arrays and collision) and
## additionally sets `material_override` on every MeshInstance3D from a
## `CourseLook.Binding`: road chunks reuse the baker's meshes with the road
## shader; generator element meshes gain only a per-vertex colour array taken
## from the look. `instantiate_with_look(description, course_id)` is the
## one-call integration hook: it loads the course look (the `default` look
## when `course_id` is empty), instantiates with it and returns detached
## `environment` (WorldEnvironment) and `sun` (DirectionalLight3D) nodes that
## the caller adds to its scene and owns.

const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseLook := preload("res://src/course/course_look.gd")

const DESCRIPTION_NAME_META := &"course_description_name"
const NODE_KIND_META := &"course_node_kind"
const OWNER_META := &"course_collision_owner"
const LOD_LEVEL_META := &"course_lod_level"
const LOOK_PALETTE_META := &"course_look_palette_id"
const LOOK_DIGEST_META := &"course_look_digest"
const SCENERY_GENERATORS := ["tree", "barrier", "sign"]
## Repeated elements that the MultiMesh path batches as one merged mesh per
## spatial cell instead of a MultiMesh. Bridge piers stay unbanded under the
## course-spanning deck (`LOD_HOLDS_UP`), so drawn one by one they cost a draw
## call each at any distance. They scale a shared-corner unit box (averaged
## corner normals) only vertically, and Godot 4.7 transforms MultiMesh normals
## by the instance basis rather than its inverse transpose, which tilts those
## normals towards the vertical and visibly changes the piers' lighting. A
## merged cell is transformed on the CPU the way a MeshInstance3D's normal
## matrix transforms it on the GPU (`_merged_cell_mesh`).
const MERGED_ELEMENT_KEYS := [CourseSceneBaker.ELEMENT_KEY_BRIDGE_PIERS]
const SCENERY_CELL_SIZE_M := 64.0
const LOD_VISIBILITY_SCHEMA := "roadstorm.course_lod_visibility.v1"
## Hysteresis margin at each LOD boundary, as a fraction of its distance. GL
## Compatibility cannot fade visibility ranges (Godot treats both fade modes
## there as instant switching without hysteresis), so instant switching with
## hysteresis is used: moving out, a boundary d switches at d + m; moving in,
## at d - m.
const LOD_HYSTERESIS_FRACTION := 0.05
## A margin never exceeds this fraction of either adjacent band, so each band
## keeps a nonempty interior under hysteresis.
const LOD_MARGIN_BAND_FRACTION := 0.25
## Distance bands apply only when every instance's bounding radius (over all
## LOD meshes) is at most this fraction of the element's first switch
## distance, so the AABB-centre distance differs from the distance to the
## instance's geometry by at most half that switch distance. A MultiMesh cell
## is measured from the cell centre instead; its radius is reported per group.
const LOD_REFERENCE_RADIUS_FRACTION := 0.5
## Elements that hold up another element. Such an element is banded only when
## the element it holds up is banded too: bridge piers carry the deck, and a
## course-spanning deck is unbanded, so culling the piers would leave the deck
## floating. Barrier posts are not listed: the wall stands on the ground by
## itself and the posts only stand out slightly above it.
const LOD_HOLDS_UP := {
	CourseSceneBaker.ELEMENT_KEY_BRIDGE_PIERS: CourseSceneBaker.ELEMENT_KEY_BRIDGE_DECK,
}

enum SceneryMode { INDIVIDUAL, MULTIMESH }

## How the MultiMesh path draws one described node: per instance, one
## MultiMesh per spatial cell, or one merged mesh per spatial cell.
enum SceneryBatch { NONE, MULTIMESH, MERGED_MESH }

enum Refusal {
	NONE = 0,
	BAD_DESCRIPTION,
	INVALID_NODE_TREE,
	BAD_MESH_REFERENCE,
	BAD_COLLISION_REFERENCE,
	BAD_LOOK,
	LOOK_REFUSED,
	BAD_SCENERY_OPTIONS,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_DESCRIPTION: "bad_description",
	Refusal.INVALID_NODE_TREE: "invalid_node_tree",
	Refusal.BAD_MESH_REFERENCE: "bad_mesh_reference",
	Refusal.BAD_COLLISION_REFERENCE: "bad_collision_reference",
	Refusal.BAD_LOOK: "bad_look",
	Refusal.LOOK_REFUSED: "look_refused",
	Refusal.BAD_SCENERY_OPTIONS: "bad_scenery_options",
}

## Returns {ok, code, code_name, error, diagnostic, root, summary, look}.
## Refusals free every partial node and return root:null, summary:{} and
## look:{}. `p_look` is null (no materials) or a `CourseLook.Look`; `look` is
## the binding report when a look was applied and {} otherwise. The summary,
## including its digest, never depends on the look.
static func instantiate(p_description: Variant, p_look: Variant = null) -> Dictionary:
	return _instantiate(p_description, p_look, false, {})


## Opt-in rendering path. `cell_size_m` spatially bounds deterministic
## MultiMeshes for repeated tree, barrier-post and sign generator elements, and
## merged cell meshes for bridge piers (`MERGED_ELEMENT_KEYS`). Other nodes
## keep the exact individual-instance representation. Cells use the same LOD
## bands as individual instances, measured from the cell centre; cells of an
## unbanded element carry no range, exactly like its individual instances.
static func instantiate_with_scenery_multimeshes(
	p_description: Variant, p_look: Variant = null, p_options: Variant = {}
) -> Dictionary:
	if typeof(p_options) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_SCENERY_OPTIONS, "scenery options must be a Dictionary", {})
	if not p_options.keys().all(func(key: Variant) -> bool: return key == "cell_size_m"):
		return _refuse(Refusal.BAD_SCENERY_OPTIONS, "unknown scenery option", {"allowed": ["cell_size_m"]})
	var raw_size: Variant = p_options.get("cell_size_m", SCENERY_CELL_SIZE_M)
	if not raw_size is float and not raw_size is int:
		return _refuse(Refusal.BAD_SCENERY_OPTIONS, "cell_size_m must be numeric", {})
	var cell_size := float(raw_size)
	if not is_finite(cell_size) or cell_size < 1.0:
		return _refuse(Refusal.BAD_SCENERY_OPTIONS, "cell_size_m must be finite and at least 1", {"cell_size_m": cell_size})
	return _instantiate(p_description, p_look, true, {"cell_size_m": cell_size})


static func _instantiate(
	p_description: Variant, p_look: Variant, p_scenery_multimeshes: bool, p_options: Dictionary
) -> Dictionary:
	if typeof(p_description) != TYPE_OBJECT or not (
		p_description is CourseSceneBaker.SceneDescription
	):
		return _refuse(
			Refusal.BAD_DESCRIPTION,
			"input must be a CourseSceneBaker.SceneDescription",
			{"received_type": type_string(typeof(p_description))}
		)
	var description: CourseSceneBaker.SceneDescription = p_description
	var tree_error := _validate_tree(description)
	if not str(tree_error["error"]).is_empty():
		return tree_error
	var binding: CourseLook.Binding = null
	if p_look != null:
		if typeof(p_look) != TYPE_OBJECT or not (p_look is CourseLook.Look):
			return _refuse(
				Refusal.BAD_LOOK,
				"look must be null or a CourseLook.Look",
				{"received_type": type_string(typeof(p_look))}
			)
		var bound := CourseLook.bind(p_look, description)
		if not bool(bound["ok"]):
			return _refuse(
				Refusal.LOOK_REFUSED,
				"course look could not be bound: %s" % str(bound["error"]),
				{"look_code": bound["code_name"], "look_diagnostic": bound["diagnostic"]}
			)
		binding = bound["binding"]

	var root: Node3D = null
	var described_nodes: Dictionary = {}
	var nodes_by_role := {}
	var bodies_by_owner := {}
	for owner in CourseSceneBaker.COLLISION_OWNER_KEYS:
		bodies_by_owner[owner] = 0
	var records: Array[Dictionary] = []
	var allocated_nodes: Array[Node3D] = []
	var mesh_nodes := 0
	var mesh_instances := 0
	var scenery_report := {"enabled": p_scenery_multimeshes, "groups": [], "multimesh_count": 0, "instance_count": 0, "individual_fallback_count": 0,
		"merged_groups": [], "merged_mesh_count": 0, "merged_instance_count": 0}
	var lod_elements: Array = []
	var collision_shapes := 0
	for described in description.nodes:
		var node := _make_described_node(described)
		if node == null:
			_free_nodes(allocated_nodes)
			return _refuse(
				Refusal.BAD_MESH_REFERENCE,
				"could not build described mesh node '%s'" % described.name,
				{"node": described.name}
			)
		described_nodes[described.name] = node
		allocated_nodes.append(node)
		nodes_by_role[described.node_kind] = int(nodes_by_role.get(described.node_kind, 0)) + 1
		records.append(_node_record(described, node))
		if described.node_kind == "mesh":
			mesh_nodes += 1
			var mesh_result := _attach_meshes(node, described, description, binding, p_scenery_multimeshes, p_options, scenery_report, lod_elements)
			if not bool(mesh_result["ok"]):
				_free_nodes(allocated_nodes)
				return mesh_result
			mesh_instances += int(mesh_result["instances"])
		if not described.collision.is_empty():
			var collision_result := _attach_collision(node, described, description)
			if not bool(collision_result["ok"]):
				_free_nodes(allocated_nodes)
				return collision_result
			collision_shapes += int(collision_result["shapes"])
			var owner := str(described.collision["owner"])
			bodies_by_owner[owner] = int(bodies_by_owner.get(owner, 0)) + 1

	for described in description.nodes:
		var node: Node3D = described_nodes[described.name]
		if described.parent.is_empty():
			if root != null:
				root.free()
				return _refuse(
					Refusal.INVALID_NODE_TREE,
					"description has more than one root",
					{"node": described.name}
				)
			root = node
		else:
			(described_nodes[described.parent] as Node3D).add_child(node)

	var bounds := description.bounds
	if not _finite_aabb(bounds):
		if root != null:
			root.free()
		return _refuse(
			Refusal.BAD_DESCRIPTION,
			"description bounds must be finite",
			{"bounds": CourseSceneBaker.bounds_to_dictionary(bounds)}
		)
	var digest := CourseSceneBaker.sha256_hex(JSON.stringify({
		"description_digest": description.digest,
		"nodes": records,
		"bounds": CourseSceneBaker.bounds_to_dictionary(bounds),
	}))
	var summary := {
		"schema": "roadstorm.course_scene_instance.summary.v1",
		"description_digest": description.digest,
		"node_count": records.size(),
		"nodes_by_role": nodes_by_role,
		"mesh_node_count": mesh_nodes,
		"mesh_instance_count": mesh_instances,
		"collision_body_count": _body_count(bodies_by_owner),
		"collision_bodies_by_owner": bodies_by_owner,
		"collision_shape_count": collision_shapes,
		"bounds": CourseSceneBaker.bounds_to_dictionary(bounds),
		"digest": digest,
		"root_detached": root.get_parent() == null,
		# Reported beside, not inside, the digest: the digest covers the
		# description, and the bands are derived from it.
		"lod_visibility": {
			"schema": LOD_VISIBILITY_SCHEMA,
			"fade_mode": "disabled",
			"handover": "visibility_parent",
			"hysteresis_fraction": LOD_HYSTERESIS_FRACTION,
			"reference_radius_fraction": LOD_REFERENCE_RADIUS_FRACTION,
			"elements": lod_elements,
		},
	}
	if p_scenery_multimeshes:
		summary["scenery_multimeshes"] = scenery_report
		digest = CourseSceneBaker.sha256_hex(JSON.stringify({
			"description_digest": description.digest,
			"nodes": records,
			"bounds": CourseSceneBaker.bounds_to_dictionary(bounds),
			"scenery_multimeshes": scenery_report,
		}))
	var look_report := {}
	if binding != null:
		look_report = binding.report()
		root.set_meta(LOOK_PALETTE_META, look_report["palette_id"])
		root.set_meta(LOOK_DIGEST_META, look_report["look_digest"])
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": "none",
		"error": "",
		"diagnostic": summary.duplicate(true),
		"root": root,
		"summary": summary,
		"look": look_report,
	}


## One-call integration hook. Loads the look for `p_course_id` (the default
## look when empty), checks that a non-empty id matches the description's
## course, instantiates with the look and builds the course environment.
## Returns the `instantiate()` result plus `environment` (detached
## WorldEnvironment) and `sun` (detached DirectionalLight3D); the caller owns
## root, environment and sun. Refusals return all three as null.
static func instantiate_with_look(
	p_description: Variant, p_course_id: String = "", p_scenery: SceneryMode = SceneryMode.INDIVIDUAL
) -> Dictionary:
	if typeof(p_description) == TYPE_OBJECT and p_description is CourseSceneBaker.SceneDescription \
			and not p_course_id.is_empty() \
			and (p_description as CourseSceneBaker.SceneDescription).course_id != p_course_id:
		return _with_environment(_refuse(
			Refusal.LOOK_REFUSED,
			"requested course id does not match the scene description",
			{
				"course_id": p_course_id,
				"description_course_id": (p_description as CourseSceneBaker.SceneDescription).course_id,
			}
		), null)
	var loaded := CourseLook.load_look(p_course_id)
	if not bool(loaded["ok"]):
		return _with_environment(_refuse(
			Refusal.LOOK_REFUSED,
			"course look could not be loaded: %s" % str(loaded["error"]),
			{"look_code": loaded["code_name"], "look_diagnostic": loaded["diagnostic"]}
		), null)
	var built := instantiate_with_scenery_multimeshes(p_description, loaded["look"]) \
		if p_scenery == SceneryMode.MULTIMESH else instantiate(p_description, loaded["look"])
	if not bool(built["ok"]):
		return _with_environment(built, null)
	return _with_environment(built, loaded["look"])


## Pure LOD band rule, shared with the landmark builder. `p_distances_m[i]` is
## the camera distance at which level i hands over to level i+1; the last entry
## is the cull distance (the `CourseGeneratorElement.lod_switch_distances`
## convention). Returns {ok, error, bands}. Band i is
## {level, begin_m, end_m, begin_margin_m, end_margin_m}: level 0 begins at 0
## (Godot's "no near limit"), each later level begins where the previous one
## ends, and both sides of a shared boundary use the same margin. Distances must
## be finite, positive and strictly increasing; a zero would read as "no
## limit" to Godot, so it is refused rather than silently inverted.
static func lod_bands(p_distances_m: Array) -> Dictionary:
	if p_distances_m.is_empty():
		return _bad_bands("LOD distances are empty")
	var distances: Array[float] = []
	var previous := 0.0
	for value in p_distances_m:
		if not (value is float or value is int):
			return _bad_bands("LOD distance is not a number")
		var distance := float(value)
		if not is_finite(distance) or distance <= previous:
			return _bad_bands("LOD distances must be finite, positive and strictly increasing")
		distances.append(distance)
		previous = distance
	var margins: Array[float] = []
	for index in distances.size():
		var below := distances[index] - (distances[index - 1] if index > 0 else 0.0)
		var margin := minf(distances[index] * LOD_HYSTERESIS_FRACTION, below * LOD_MARGIN_BAND_FRACTION)
		if index + 1 < distances.size():
			margin = minf(margin, (distances[index + 1] - distances[index]) * LOD_MARGIN_BAND_FRACTION)
		margins.append(margin)
	var bands: Array = []
	for level in distances.size():
		bands.append({
			"level": level,
			"begin_m": 0.0 if level == 0 else distances[level - 1],
			"end_m": distances[level],
			"begin_margin_m": 0.0 if level == 0 else margins[level - 1],
			"end_margin_m": margins[level],
		})
	return {"ok": true, "error": "", "bands": bands}


## Writes one `lod_bands()` band on a render node with fade disabled, so the
## margins act as hysteresis on every renderer. A level below the last passes
## `p_next_level`, the path from this node to the same instance's next level:
## it then keeps only its near limit and draws while that node is hidden for
## being too close. Two independent ranges sharing a boundary with margins
## would both stay hidden while the camera stays inside the margin window
## after appearing there (Godot starts every instance hidden), which this
## avoids.
static func apply_lod_band(
	p_geometry: GeometryInstance3D, p_band: Dictionary, p_next_level: NodePath = NodePath()
) -> void:
	var handed_over := not p_next_level.is_empty()
	p_geometry.visibility_range_begin = float(p_band["begin_m"])
	p_geometry.visibility_range_begin_margin = float(p_band["begin_margin_m"])
	p_geometry.visibility_range_end = 0.0 if handed_over else float(p_band["end_m"])
	p_geometry.visibility_range_end_margin = 0.0 if handed_over else float(p_band["end_margin_m"])
	p_geometry.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	p_geometry.visibility_parent = p_next_level


## Path from a level's render node to the same instance or cell at the next
## level; both are named alike under sibling `LOD_<n>` groups.
static func _next_level_path(p_level: int, p_lod_count: int, p_name: String) -> NodePath:
	if p_level + 1 >= p_lod_count:
		return NodePath()
	return NodePath("../../LOD_%d/%s" % [p_level + 1, p_name])


static func _bad_bands(p_error: String) -> Dictionary:
	return {"ok": false, "error": p_error, "bands": []}


static func _with_environment(p_result: Dictionary, p_look: CourseLook.Look) -> Dictionary:
	var result := p_result
	result["environment"] = null
	result["sun"] = null
	if p_look != null and bool(result["ok"]):
		var nodes := CourseLook.make_environment_nodes(p_look)
		result["environment"] = nodes["world_environment"]
		result["sun"] = nodes["sun"]
	return result


static func _free_nodes(p_nodes: Array[Node3D]) -> void:
	for node in p_nodes:
		if is_instance_valid(node) and node.get_parent() == null:
			node.free()


static func _body_count(p_counts: Dictionary) -> int:
	var total := 0
	for count in p_counts.values():
		total += int(count)
	return total


static func _validate_tree(p_description: CourseSceneBaker.SceneDescription) -> Dictionary:
	var nodes := p_description.nodes
	if nodes.is_empty():
		return _refuse(Refusal.INVALID_NODE_TREE, "description has no nodes", {})
	var names := {}
	var sibling_names := {}
	var root_count := 0
	for node in nodes:
		if node.name.is_empty() or node.name.get_file().is_empty() \
				or node.name.get_file().begins_with(".") \
				or node.name.get_file().contains(":") or node.name.get_file().contains("/"):
			return _refuse(
				Refusal.INVALID_NODE_TREE,
				"node '%s' has no usable Godot name component" % node.name,
				{"node": node.name}
			)
		if names.has(node.name):
			return _refuse(
				Refusal.INVALID_NODE_TREE,
				"duplicate described node '%s'" % node.name,
				{"node": node.name}
			)
		names[node.name] = true
		var sibling_key := "%s/%s" % [node.parent, node.name.get_file()]
		if sibling_names.has(sibling_key):
			return _refuse(
				Refusal.INVALID_NODE_TREE,
				"nodes '%s' and '%s' share a Godot sibling name" % [sibling_names[sibling_key], node.name],
				{"parent": node.parent, "name": node.name.get_file()}
			)
		sibling_names[sibling_key] = node.name
		if node.parent.is_empty():
			root_count += 1
		elif not names.has(node.parent):
			return _refuse(
				Refusal.INVALID_NODE_TREE,
				"node '%s' does not follow its parent '%s'" % [node.name, node.parent],
				{"node": node.name, "parent": node.parent}
			)
		if node.node_kind not in ["group", "mesh", "marker"]:
			return _refuse(
				Refusal.INVALID_NODE_TREE,
				"node '%s' has unknown role '%s'" % [node.name, node.node_kind],
				{"node": node.name, "node_kind": node.node_kind}
			)
		if node.node_kind != "mesh" and (not node.mesh_ref.is_empty() or not node.instances.is_empty()):
			return _refuse(
				Refusal.INVALID_NODE_TREE,
				"non-mesh node '%s' carries mesh data" % node.name,
				{"node": node.name}
			)
		if not _finite_transform(node.transform):
			return _refuse(
				Refusal.INVALID_NODE_TREE,
				"node '%s' has a nonfinite transform" % node.name,
				{"node": node.name}
			)
		if node.collision.is_empty() and node.mesh_ref.get("kind") == CourseSceneBaker.OPEN_GRID_MESH_ID:
			return _refuse(Refusal.BAD_COLLISION_REFERENCE, "open-grid approach must own collision", {"node": node.name})
		if not node.collision.is_empty():
			var owner := str(node.collision.get("owner", ""))
			if not CourseSceneBaker.COLLISION_OWNER_KEYS.has(owner):
				return _refuse(
					Refusal.BAD_COLLISION_REFERENCE,
					"node '%s' has unknown collision owner '%s'" % [node.name, owner],
					{"node": node.name, "owner": owner}
				)
		if node.mesh_ref.get("kind") == CourseSceneBaker.OPEN_GRID_MESH_ID:
			var approach := _validated_open_grid_mesh(node, p_description)
			if not bool(approach["ok"]):
				return _refuse(Refusal.BAD_MESH_REFERENCE, str(approach["error"]), {"node": node.name})
	if root_count != 1:
		return _refuse(
			Refusal.INVALID_NODE_TREE,
			"description must have exactly one root",
			{"root_count": root_count}
		)
	return {"error": ""}


static func _make_described_node(p_node: CourseSceneBaker.SceneNode) -> Node3D:
	var node := Node3D.new()
	node.name = p_node.name.get_file()
	node.transform = p_node.transform
	node.set_meta(DESCRIPTION_NAME_META, p_node.name)
	node.set_meta(NODE_KIND_META, p_node.node_kind)
	for key in p_node.metadata:
		if typeof(key) == TYPE_STRING:
			node.set_meta(StringName(key), p_node.metadata[key])
	return node


## Resolve the scene-owned approach only after checking its explicit course
## descriptor against both the authoritative progress and every mesh array.
static func _validated_open_grid_mesh(
	p_node: CourseSceneBaker.SceneNode,
	p_description: CourseSceneBaker.SceneDescription
) -> Dictionary:
	var mesh_ref: Dictionary = p_node.mesh_ref
	var raw: Variant = p_node.metadata.get("open_grid_approach", null)
	if typeof(raw) != TYPE_DICTIONARY or p_description.closed or p_description.progress == null \
			or p_description.progress.progress_sample_count == 0 \
			or p_description.progress.start_grid == null \
			or p_description.progress.start_grid.slots.is_empty():
		return {"ok": false, "error": "open-grid approach descriptor or progress is missing"}
	var d: Dictionary = raw
	for key in ["kind", "mesh_id"]:
		if str(d.get(key, "")) != CourseSceneBaker.OPEN_GRID_MESH_ID \
				or str(mesh_ref.get("mesh_id", "")) != CourseSceneBaker.OPEN_GRID_MESH_ID:
			return {"ok": false, "error": "open-grid approach reference does not match its descriptor"}
	for key in ["sample_position", "forward", "right", "up"]:
		if typeof(d.get(key)) != TYPE_VECTOR3:
			return {"ok": false, "error": "open-grid approach descriptor vector is invalid"}
	for key in ["width_m", "seam_station_s", "rear_station_s"]:
		if typeof(d.get(key)) != TYPE_FLOAT and typeof(d.get(key)) != TYPE_INT:
			return {"ok": false, "error": "open-grid approach descriptor number is invalid"}
	var sample: CourseSceneBaker.CourseProgress.ProgressSample = p_description.progress.progress_sample(0)
	var rear_station := INF
	for slot in p_description.progress.start_grid.slots:
		rear_station = minf(rear_station, float(slot.station_s))
	rear_station -= CourseProgress.OPEN_GRID_REAR_MARGIN_M
	if d["sample_position"] != sample.position or float(d["seam_station_s"]) != sample.station_s \
			or float(d["rear_station_s"]) != rear_station or float(d["width_m"]) != sample.width_m \
			or int(d.get("vertex_count", -1)) != 4 or int(d.get("triangle_count", -1)) != 2:
		return {"ok": false, "error": "open-grid approach descriptor disagrees with progress"}
	# The baker stores normalized axes and builds vertices from those exact
	# values. Normalizing again can change float bits and reject its own mesh.
	var forward: Vector3 = d["forward"]
	var right: Vector3 = d["right"]
	var up: Vector3 = d["up"]
	if not _finite_vector3(forward) or not _finite_vector3(right) or not _finite_vector3(up) \
			or forward.length_squared() < 0.5 or right.length_squared() < 0.5 or up.length_squared() < 0.5 \
			or not forward.is_equal_approx(sample.forward.normalized()) \
			or not right.is_equal_approx(sample.right.normalized()) or not up.is_equal_approx(sample.up.normalized()):
		return {"ok": false, "error": "open-grid approach frame disagrees with progress"}
	if not p_description.meshes.has(CourseSceneBaker.OPEN_GRID_MESH_ID):
		return {"ok": false, "error": "open-grid approach mesh is missing"}
	var mesh: CourseSceneBaker.CourseGeneratorMesh = p_description.meshes[CourseSceneBaker.OPEN_GRID_MESH_ID]
	if mesh == null or mesh.vertex_count != 4 or mesh.triangle_count != 2:
		return {"ok": false, "error": "open-grid approach mesh must have four vertices and two triangles"}
	var half_width := sample.width_m * 0.5
	var front_left := sample.position - right * half_width
	var front_right := sample.position + right * half_width
	var expected := PackedVector3Array([
		front_left - forward * (sample.station_s - rear_station),
		front_right - forward * (sample.station_s - rear_station),
		front_left, front_right,
	])
	if mesh.vertices() != expected:
		return {"ok": false, "error": "open-grid approach vertices disagree with its course descriptor"}
	for index in range(4):
		if mesh.normal(index) != up:
			return {"ok": false, "error": "open-grid approach normal disagrees with its course descriptor"}
	# This fixed winding covers the rectangle without overlap and matches the
	# road-facing triangles produced by the scene baker.
	if mesh.indices() != PackedInt32Array([0, 3, 1, 0, 2, 3]):
		return {"ok": false, "error": "open-grid approach triangle topology is invalid"}
	var shape: Variant = p_description.shapes.get(CourseSceneBaker.OPEN_GRID_MESH_ID, null)
	if shape is not ConcavePolygonShape3D or shape.get_faces() != _mesh_faces(mesh):
		return {"ok": false, "error": "open-grid approach collision differs from visible vertices"}
	return {"ok": true, "mesh": mesh}


static func _mesh_faces(p_mesh: CourseSceneBaker.CourseGeneratorMesh) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for triangle in range(p_mesh.triangle_count):
		for corner in range(3):
			faces.append(p_mesh.vertex(p_mesh.index(triangle * 3 + corner)))
	return faces


static func _attach_meshes(
	p_node: Node3D,
	p_described: CourseSceneBaker.SceneNode,
	p_description: CourseSceneBaker.SceneDescription,
	p_binding: CourseLook.Binding,
	p_scenery_multimeshes: bool = false,
	p_options: Dictionary = {},
	p_report: Dictionary = {},
	p_lod_report: Array = []
) -> Dictionary:
	var mesh_ref: Dictionary = p_described.mesh_ref
	if mesh_ref.get("kind") == CourseSceneBaker.OPEN_GRID_MESH_ID:
		var approach := _validated_open_grid_mesh(p_described, p_description)
		if not bool(approach["ok"]):
			return _collision_or_mesh_refusal(Refusal.BAD_MESH_REFERENCE, p_described, str(approach["error"]))
		var lod_node := Node3D.new()
		lod_node.name = "LOD_0"
		lod_node.set_meta(LOD_LEVEL_META, 0)
		var road := MeshInstance3D.new()
		road.name = "Instance_0000"
		road.mesh = _array_mesh(approach["mesh"], PackedColorArray())
		if p_binding != null:
			road.material_override = p_binding.road_material(0)
		lod_node.add_child(road)
		p_node.add_child(lod_node)
		return {"ok": true, "instances": 1}
	if mesh_ref.get("kind") == "strip_chunk":
		var chunk_index := int(mesh_ref.get("chunk_index", -1))
		var bake := p_description.strip_bake
		if bake == null or chunk_index < 0 or chunk_index >= bake.chunk_count:
			return _collision_or_mesh_refusal(
				Refusal.BAD_MESH_REFERENCE, p_described, "strip chunk index is out of range"
			)
		var chunk: CourseSceneBaker.RoadStripBaker.Chunk = bake.chunks[chunk_index]
		var lod_node := Node3D.new()
		lod_node.name = "LOD_0"
		lod_node.set_meta(LOD_LEVEL_META, 0)
		var road := MeshInstance3D.new()
		road.name = "Instance_0000"
		road.mesh = chunk.mesh
		if p_binding != null:
			road.material_override = p_binding.road_material(chunk_index)
		lod_node.add_child(road)
		p_node.add_child(lod_node)
		return {"ok": true, "instances": 1}
	var lod_count := int(p_described.lod.get("lod_count", 0))
	if lod_count < 1:
		return _collision_or_mesh_refusal(Refusal.BAD_MESH_REFERENCE, p_described, "missing LOD count")
	var element: CourseSceneBaker.CourseGeneratorElement = null
	if not p_description.elements.has(str(mesh_ref.get("element_key", ""))):
		return _collision_or_mesh_refusal(
			Refusal.BAD_MESH_REFERENCE, p_described, "unknown element key"
		)
	element = p_description.elements[str(mesh_ref["element_key"])]
	if element == null or element.lod_count != lod_count:
		return _collision_or_mesh_refusal(
			Refusal.BAD_MESH_REFERENCE, p_described, "element LOD count disagrees with description"
		)
	if p_described.instances.size() != element.instance_count:
		return _collision_or_mesh_refusal(
			Refusal.BAD_MESH_REFERENCE, p_described, "instance count disagrees with element"
		)
	for index in range(p_described.instances.size()):
		var expected: Dictionary = element.instance(index)
		if not _transforms_close(_read_transform(p_described.instances[index]), expected["transform"]):
			return _collision_or_mesh_refusal(
				Refusal.BAD_MESH_REFERENCE, p_described, "instance transform disagrees with element"
			)
	if not _described_distances_match(p_described, element):
		return _collision_or_mesh_refusal(
			Refusal.BAD_MESH_REFERENCE, p_described, "element LOD distances disagree with description"
		)
	var planned := lod_bands(element.lod_switch_distances)
	if not bool(planned["ok"]):
		return _collision_or_mesh_refusal(
			Refusal.BAD_MESH_REFERENCE, p_described, "invalid element LOD distances: " + str(planned["error"])
		)
	var element_key := str(mesh_ref["element_key"])
	var meshes: Array[ArrayMesh] = []
	var reference := AABB()
	for level in range(lod_count):
		var mesh_data: CourseGeneratorMesh = element.lod(level)
		if mesh_data == null:
			return _collision_or_mesh_refusal(
				Refusal.BAD_MESH_REFERENCE, p_described, "element LOD is missing"
			)
		var colors := PackedColorArray()
		if p_binding != null:
			colors = p_binding.vertex_colors(element_key, level)
		var level_mesh := _array_mesh(mesh_data, colors)
		reference = level_mesh.get_aabb() if level == 0 else reference.merge(level_mesh.get_aabb())
		meshes.append(level_mesh)
	var material: Material = p_binding.element_material(element_key) if p_binding != null else null
	var bands: Array = planned["bands"]
	var radius := _max_instance_radius(p_described, reference)
	var radius_limit := float(bands[0]["end_m"]) * LOD_REFERENCE_RADIUS_FRACTION
	var compact := radius <= radius_limit
	var holds_up := str(LOD_HOLDS_UP.get(element_key, ""))
	var banded := compact and (holds_up.is_empty() or _element_compact(p_description, holds_up))
	p_lod_report.append({
		"description_name": p_described.name,
		"element_key": element_key,
		"lod_count": lod_count,
		"lod_switch_distances_m": element.lod_switch_distances,
		"instance_count": element.instance_count,
		"max_instance_radius_m": radius,
		"radius_limit_m": radius_limit,
		"compact": compact,
		"holds_up": holds_up,
		"banded": banded,
		"bands": bands if banded else [],
	})
	var batch := _scenery_batch(p_described) if p_scenery_multimeshes else SceneryBatch.NONE
	var batched := batch != SceneryBatch.NONE \
		and _finite_transform(p_described.transform) and p_described.transform.is_equal_approx(Transform3D())
	if batch != SceneryBatch.NONE and not batched:
		p_report["individual_fallback_count"] = int(p_report.get("individual_fallback_count", 0)) + 1
	var cells: Array = []
	if batched:
		cells = _scenery_cells(p_described, reference, float(p_options.get("cell_size_m", SCENERY_CELL_SIZE_M)))
	for level in range(lod_count):
		var lod_node := Node3D.new()
		lod_node.name = "LOD_%d" % level
		# Unbanded elements keep the original single visible LOD 0.
		lod_node.visible = banded or level == 0
		lod_node.set_meta(LOD_LEVEL_META, level)
		var band: Dictionary = bands[level] if banded else {}
		var mesh := meshes[level]
		if batched:
			_attach_scenery_cells(lod_node, level, batch, mesh, material, band, cells, p_described, element, p_options, p_report)
			p_node.add_child(lod_node)
			continue
		for index in range(element.instance_count):
			var descriptor: Dictionary = element.instance(index)
			var instance_node := MeshInstance3D.new()
			instance_node.name = "Instance_%04d" % index
			instance_node.mesh = mesh
			instance_node.transform = _read_transform(p_described.instances[index])
			instance_node.set_meta(&"course_instance_index", index)
			instance_node.set_meta(&"course_instance_variation", int(descriptor["variation"]))
			if material != null:
				instance_node.material_override = material
			if banded:
				apply_lod_band(instance_node, band, _next_level_path(level, lod_count, instance_node.name))
			lod_node.add_child(instance_node)
		p_node.add_child(lod_node)
	return {"ok": true, "instances": element.instance_count}


## The node's LOD dictionary is copied from the element by the baker. A
## mismatch means the description was edited after baking.
static func _described_distances_match(
	p_described: CourseSceneBaker.SceneNode, p_element: CourseSceneBaker.CourseGeneratorElement
) -> bool:
	var described: Variant = p_described.lod.get("lod_switch_distances", null)
	if not described is Array:
		return false
	var expected := p_element.lod_switch_distances
	if (described as Array).size() != expected.size():
		return false
	for index in expected.size():
		var value: Variant = described[index]
		if not (value is float or value is int) or float(value) != expected[index]:
			return false
	return true


## Compactness of the element `p_key` as described in `p_description`, from its
## generator meshes' bounds; true when the description has no node for it. Used
## for an element listed in `LOD_HOLDS_UP`, which itself holds nothing up.
static func _element_compact(p_description: CourseSceneBaker.SceneDescription, p_key: String) -> bool:
	var element: CourseSceneBaker.CourseGeneratorElement = p_description.elements.get(p_key)
	for described in p_description.nodes:
		if described.node_kind != "mesh" or str(described.mesh_ref.get("element_key", "")) != p_key:
			continue
		if element == null or element.lod_count < 1 or element.lod_switch_distances.is_empty():
			return false
		var reference: AABB = element.lod(0).bounds
		for level in range(1, element.lod_count):
			reference = reference.merge(element.lod(level).bounds)
		var limit := element.lod_switch_distances[0] * LOD_REFERENCE_RADIUS_FRACTION
		return _max_instance_radius(described, reference) <= limit
	return true


## Largest half-diagonal of an instance's world AABB over all LOD meshes.
static func _max_instance_radius(p_described: CourseSceneBaker.SceneNode, p_reference: AABB) -> float:
	var radius := 0.0
	for instance in p_described.instances:
		var bounds := p_described.transform * _read_transform(instance) * p_reference
		radius = maxf(radius, bounds.size.length() * 0.5)
	return radius


static func _is_repeated_scenery(p_described: CourseSceneBaker.SceneNode) -> bool:
	return p_described.instances.size() > 1 \
		and SCENERY_GENERATORS.has(str(p_described.mesh_ref.get("generator", "")))


static func _scenery_batch(p_described: CourseSceneBaker.SceneNode) -> SceneryBatch:
	if p_described.instances.size() > 1 \
			and MERGED_ELEMENT_KEYS.has(str(p_described.mesh_ref.get("element_key", ""))):
		return SceneryBatch.MERGED_MESH
	return SceneryBatch.MULTIMESH if _is_repeated_scenery(p_described) else SceneryBatch.NONE


## Deterministic spatial cells shared by every LOD of one element. Each cell's
## bounds enclose all LOD meshes of its instances, so every level's cell
## (MultiMesh or merged mesh) has the same AABB.
static func _scenery_cells(
	p_described: CourseSceneBaker.SceneNode, p_reference: AABB, p_cell_size: float
) -> Array:
	var buckets := {}
	var transforms: Array[Transform3D] = []
	var variations: Array[int] = []
	for index in range(p_described.instances.size()):
		var transform := _read_transform(p_described.instances[index])
		transforms.append(transform)
		variations.append(int(p_described.instances[index].get("variation", 0)))
		var cell := Vector3i(
			floori(transform.origin.x / p_cell_size),
			floori(transform.origin.y / p_cell_size),
			floori(transform.origin.z / p_cell_size)
		)
		var key := "%d,%d,%d" % [cell.x, cell.y, cell.z]
		if not buckets.has(key):
			buckets[key] = {"cell": cell, "indices": []}
		buckets[key]["indices"].append(index)
	var keys: Array = buckets.keys()
	keys.sort()
	var cells: Array = []
	for key in keys:
		var bucket: Dictionary = buckets[key]
		var indices: Array = bucket["indices"]
		var bounds := AABB()
		var first := true
		var cell_variations: Array[int] = []
		var cell_transforms: Array[Transform3D] = []
		for index in indices:
			var transformed := transforms[index] * p_reference
			bounds = transformed if first else bounds.merge(transformed)
			first = false
			cell_variations.append(variations[index])
			cell_transforms.append(transforms[index])
		cells.append({
			"cell": bucket["cell"], "indices": indices, "bounds": bounds,
			"variations": cell_variations, "transforms": cell_transforms,
		})
	return cells


## `p_band` is the level's `lod_bands()` band, or empty for an unbanded element.
## `p_batch` draws each cell as one MultiMesh or as one merged mesh
## (`_merged_cell_mesh`); both use the same cell, bounds, metadata and band.
static func _attach_scenery_cells(
	p_lod: Node3D,
	p_level: int,
	p_batch: SceneryBatch,
	p_mesh: ArrayMesh,
	p_material: Material,
	p_band: Dictionary,
	p_cells: Array,
	p_described: CourseSceneBaker.SceneNode,
	p_element: CourseSceneBaker.CourseGeneratorElement,
	p_options: Dictionary,
	p_report: Dictionary
) -> void:
	var cell_size := float(p_options.get("cell_size_m", SCENERY_CELL_SIZE_M))
	var merged := p_batch == SceneryBatch.MERGED_MESH
	# The individual instances' own arrays, so a merged cell draws exactly
	# what they draw (including look colours).
	var source: Array = p_mesh.surface_get_arrays(0) if merged else []
	for record in p_cells:
		# Each level keeps its own copies, as before the cells were shared.
		var indices: Array = (record["indices"] as Array).duplicate()
		var cell: Vector3i = record["cell"]
		var bounds: AABB = record["bounds"]
		var cell_variations: Array[int] = (record["variations"] as Array[int]).duplicate()
		var cell_transforms: Array[Transform3D] = (record["transforms"] as Array[Transform3D]).duplicate()
		var instance: GeometryInstance3D = null
		if merged:
			var merged_instance := MeshInstance3D.new()
			merged_instance.mesh = _merged_cell_mesh(source, cell_transforms)
			# Every level of a cell measures from the same box centre.
			merged_instance.custom_aabb = bounds
			instance = merged_instance
		else:
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.mesh = p_mesh
			multi.instance_count = indices.size()
			multi.visible_instance_count = indices.size()
			for local_index in range(indices.size()):
				multi.set_instance_transform(local_index, cell_transforms[local_index])
			multi.custom_aabb = bounds
			var multi_instance := MultiMeshInstance3D.new()
			multi_instance.multimesh = multi
			instance = multi_instance
		instance.name = "SceneryCell_%d_%d_%d" % [cell.x, cell.y, cell.z]
		if not p_band.is_empty():
			apply_lod_band(instance, p_band, _next_level_path(p_level, p_element.lod_count, instance.name))
		if p_material != null:
			instance.material_override = p_material
		instance.set_meta(&"course_lod_level", p_level)
		instance.set_meta(&"course_scenery_cell", cell)
		instance.set_meta(&"course_instance_indices", indices)
		instance.set_meta(&"course_instance_variations", cell_variations)
		instance.set_meta(&"course_instance_transforms", cell_transforms)
		p_lod.add_child(instance)
		var group := {
			"description_name": p_described.name, "lod_level": p_level,
			"cell": [cell.x, cell.y, cell.z], "cell_size_m": cell_size,
			"count": indices.size(), "indices": indices,
			"variations": cell_variations,
			"aabb": CourseSceneBaker.bounds_to_dictionary(bounds),
			"reference_radius_m": bounds.size.length() * 0.5,
			"max_draw_distance_m": p_element.max_draw_distance_m,
			"lod_switch_distances_m": p_element.lod_switch_distances,
			"visibility_band": p_band.duplicate(),
		}
		if merged:
			p_report["merged_mesh_count"] = int(p_report.get("merged_mesh_count", 0)) + 1
			p_report["merged_instance_count"] = int(p_report.get("merged_instance_count", 0)) + indices.size()
			p_report["merged_groups"].append(group)
		else:
			p_report["multimesh_count"] = int(p_report.get("multimesh_count", 0)) + 1
			p_report["instance_count"] = int(p_report.get("instance_count", 0)) + indices.size()
			p_report["groups"].append(group)


## One mesh holding the surface arrays `p_source` once per transform, in
## order. Positions are transformed by each transform. Normals are
## transformed by the basis's cofactor matrix (its determinant times the
## inverse transpose, defined even for a singular basis), signed and
## normalised: the direction a MeshInstance3D's normal matrix gives, which a
## MultiMesh instance basis does not give under non-uniform scale. A mirroring
## basis reverses each triangle's winding, as Godot does for a mirrored
## MeshInstance3D.
static func _merged_cell_mesh(p_source: Array, p_transforms: Array[Transform3D]) -> ArrayMesh:
	var source_vertices: PackedVector3Array = p_source[Mesh.ARRAY_VERTEX]
	var source_normals: PackedVector3Array = p_source[Mesh.ARRAY_NORMAL]
	var source_uvs: Variant = p_source[Mesh.ARRAY_TEX_UV]
	var source_colors: Variant = p_source[Mesh.ARRAY_COLOR]
	var source_indices: PackedInt32Array = p_source[Mesh.ARRAY_INDEX]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for transform in p_transforms:
		var basis := transform.basis
		var cofactor := Basis(basis.y.cross(basis.z), basis.z.cross(basis.x), basis.x.cross(basis.y))
		var mirrored := basis.determinant() < 0.0
		var offset := vertices.size()
		for index in source_vertices.size():
			vertices.append(transform * source_vertices[index])
			var normal := (cofactor * source_normals[index]).normalized()
			normals.append(-normal if mirrored else normal)
		if source_uvs is PackedVector2Array:
			uvs.append_array(source_uvs)
		if source_colors is PackedColorArray:
			colors.append_array(source_colors)
		for corner in range(0, source_indices.size(), 3):
			indices.append(offset + source_indices[corner])
			indices.append(offset + source_indices[corner + (2 if mirrored else 1)])
			indices.append(offset + source_indices[corner + (1 if mirrored else 2)])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not uvs.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _attach_collision(
	p_node: Node3D,
	p_described: CourseSceneBaker.SceneNode,
	p_description: CourseSceneBaker.SceneDescription
) -> Dictionary:
	var collision: Dictionary = p_described.collision
	var shape_ref: Dictionary = collision.get("shape_ref", {})
	var kind := str(collision.get("shape_kind", ""))
	var owner := str(collision["owner"])
	var shape: Shape3D = null
	var instance_transforms: Array[Transform3D] = [Transform3D()]
	match str(shape_ref.get("kind", "")):
		"strip_chunk_shape":
			if kind != "concave_polygon" or p_description.strip_bake == null:
				return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, "invalid strip shape reference")
			var index := int(shape_ref.get("chunk_index", -1))
			if index < 0 or index >= p_description.strip_bake.chunk_count:
				return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, "strip shape index is out of range")
			shape = p_description.strip_bake.chunks[index].shape
		"scene_shape":
			if kind != "concave_polygon" or not p_description.shapes.has(str(shape_ref.get("shape_id", ""))):
				return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, "unknown scene shape")
			shape = p_description.shapes[str(shape_ref["shape_id"])]
			if str(shape_ref.get("shape_id", "")) == CourseSceneBaker.OPEN_GRID_MESH_ID:
				var approach := _validated_open_grid_mesh(p_described, p_description)
				if not bool(approach["ok"]):
					return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, str(approach["error"]))
				var expected := _mesh_faces(approach["mesh"])
				if shape is not ConcavePolygonShape3D or shape.get_faces() != expected:
					return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, "open-grid shape differs from visible mesh")
		"generator_element_instances":
			if kind != "instanced_concave_polygon" or not p_description.elements.has(str(shape_ref.get("element_key", ""))):
				return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, "unknown instanced collision element")
			var element: CourseSceneBaker.CourseGeneratorElement = p_description.elements[str(shape_ref["element_key"])]
			var level := int(shape_ref.get("lod_level", -1))
			if element == null or level < 0 or level >= element.lod_count:
				return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, "instanced collision LOD is missing")
			var mesh_data: CourseGeneratorMesh = element.lod(level)
			var faces := PackedVector3Array()
			for triangle in range(mesh_data.triangle_count):
				for corner in range(3):
					faces.append(mesh_data.vertex(mesh_data.index(triangle * 3 + corner)))
			shape = ConcavePolygonShape3D.new()
			(shape as ConcavePolygonShape3D).set_faces(faces)
			instance_transforms = []
			for instance in p_described.instances:
				instance_transforms.append(_read_transform(instance))
		_:
			return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, "unknown shape reference kind")
	if shape == null:
		return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, "shape reference resolved to null")
	var body := StaticBody3D.new()
	body.name = "Collision_%s" % owner
	body.set_meta(OWNER_META, owner)
	body.set_meta(DESCRIPTION_NAME_META, p_described.name)
	for transform in instance_transforms:
		if not _finite_transform(transform):
			body.free()
			return _collision_or_mesh_refusal(Refusal.BAD_COLLISION_REFERENCE, p_described, "nonfinite collision instance transform")
		var collision_node := CollisionShape3D.new()
		collision_node.shape = shape
		collision_node.transform = transform
		body.add_child(collision_node)
	p_node.add_child(body)
	return {"ok": true, "shapes": instance_transforms.size()}


## `p_colors` is empty (no colour array, the pre-look mesh) or one colour per
## vertex from a CourseLook binding. Geometry arrays are identical either way.
static func _array_mesh(p_mesh: CourseGeneratorMesh, p_colors: PackedColorArray) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = p_mesh.vertices()
	arrays[Mesh.ARRAY_NORMAL] = p_mesh.normals()
	arrays[Mesh.ARRAY_TEX_UV] = p_mesh.uvs()
	if not p_colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = p_colors
	arrays[Mesh.ARRAY_INDEX] = p_mesh.indices()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _node_record(p_described: CourseSceneBaker.SceneNode, p_node: Node3D) -> Dictionary:
	return {
		"description_name": p_described.name,
		"name": p_node.name,
		"class": p_node.get_class(),
		"parent": p_described.parent,
		"role": p_described.node_kind,
		"transform": CourseSceneBaker.transform_to_dictionary(p_node.transform),
		"mesh_ref": p_described.mesh_ref,
		"lod": p_described.lod,
		"instances": p_described.instances,
		"collision": p_described.collision,
		"metadata": p_described.metadata,
	}


static func _read_transform(p_instance: Dictionary) -> Transform3D:
	var value: Variant = p_instance.get("transform", Transform3D())
	if typeof(value) == TYPE_DICTIONARY:
		var basis_rows: Array = value.get("basis", [])
		var origin: Array = value.get("origin", [0, 0, 0])
		if basis_rows.size() != 3 or origin.size() != 3:
			return Transform3D(Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF)
		return Transform3D(
			Basis(Vector3(basis_rows[0][0], basis_rows[0][1], basis_rows[0][2]),
				Vector3(basis_rows[1][0], basis_rows[1][1], basis_rows[1][2]),
				Vector3(basis_rows[2][0], basis_rows[2][1], basis_rows[2][2])),
			Vector3(origin[0], origin[1], origin[2])
		)
	return value as Transform3D


static func _transforms_close(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_to(b.origin) <= 1.0e-6 \
		and a.basis.x.distance_to(b.basis.x) <= 1.0e-6 \
		and a.basis.y.distance_to(b.basis.y) <= 1.0e-6 \
		and a.basis.z.distance_to(b.basis.z) <= 1.0e-6


static func _finite_transform(p_transform: Transform3D) -> bool:
	return _finite_vector3(p_transform.origin) and _finite_vector3(p_transform.basis.x) \
		and _finite_vector3(p_transform.basis.y) and _finite_vector3(p_transform.basis.z)


static func _finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)


static func _finite_aabb(p_bounds: AABB) -> bool:
	return _finite_vector3(p_bounds.position) and _finite_vector3(p_bounds.size)


static func _collision_or_mesh_refusal(
	p_code: Refusal, p_node: CourseSceneBaker.SceneNode, p_error: String
) -> Dictionary:
	return _refuse(p_code, p_error, {"node": p_node.name})


static func _refuse(p_code: Refusal, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": REFUSAL_NAMES[p_code],
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"root": null,
		"summary": {},
		"look": {},
	}
