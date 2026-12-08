class_name CourseSceneBaker
extends RefCounted

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const RoadStripBaker := preload("res://src/course/road_strip_baker.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")
const CourseTerrainGenerator := preload("res://src/course/generators/course_terrain_generator.gd")
const CourseTunnelGenerator := preload("res://src/course/generators/course_tunnel_generator.gd")
const CourseBarrierGenerator := preload("res://src/course/generators/course_barrier_generator.gd")
const CourseBridgeGenerator := preload("res://src/course/generators/course_bridge_generator.gd")
const CourseTreeGenerator := preload("res://src/course/generators/course_tree_generator.gd")
const CourseCliffGenerator := preload("res://src/course/generators/course_cliff_generator.gd")
const CourseSignGenerator := preload("res://src/course/generators/course_sign_generator.gd")
const CourseBridgeGround := preload("res://src/course/generators/course_bridge_ground.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")

## Deterministic course scene description baker for an open or closed
## `RoadTransportFrame.FrameTable` (`roadstorm.road_frame_table.v1`).
##
## This is a bounded M2.1/M2.4 assembly slice. It consumes one validated frame
## table and produces a complete, scene-free course scene description: the
## committed `RoadStripBaker` driving strip, derived shoulder ribbons, the
## committed terrain, tunnel, barrier, bridge, tree, cliff and sign generator
## elements, and the `CourseProgress` start grid, checkpoint gates, sector
## boundaries and reset anchors. The description carries named nodes,
## transforms, mesh references, LOD levels, instancing descriptors and explicit
## collision ownership so an integrator can build a scene tree without
## re-deriving any geometry.
##
## Purity and ownership. The baker owns no scene, physics server, file, clock,
## RNG or network. It calls each committed generator once and stores the
## returned element references unchanged; it never regenerates, mutates or
## re-derives a generator's meshes or instance transforms. The only geometry it
## derives itself is the shoulder ribbon, which no committed generator owns.
## The same table and options always produce the same description and digest;
## the digest covers the road strip mesh, every referenced element, node,
## marker, owner, bound and policy.
##
## Collision ownership. Every drivable/blocking node declares exactly one owner
## category: `road` (strip chunks), `shoulder` (the derived ribbon), `barrier`
## (wall and posts) and `terrain` (the ground ribbon). Each owner names a shape
## source: a strip chunk shape, a scene-owned `ConcavePolygonShape3D`, or a
## generator mesh/instanced mesh for the integrator to shape. Visual-only
## elements (tunnel shells, bridge decks/piers, trees, cliffs, signs) carry no
## collision owner. A course scene must declare at least one collision owner;
## requesting none is refused.
##
## Bridge ground. The bridge generator runs first. Its runs and its terrain
## reference plane (where its piers stand) become the `bridge_ground` option
## of the terrain, cliff and tree generators, so the drawn ground ribbon, rock
## faces and trees beside and under a bridge come down to the ground instead
## of following the deck. The terrain collision shape is built from the
## terrain generator's `collision_mesh`, which still follows the road, so no
## collision surface changes. The baker owns that option: a caller that sets
## it in one of those namespaces is refused.
##
## Output policy. Success returns `{ok:true, code:0, code_name:"none",
## error:"", diagnostic:<scene summary>, scene:SceneDescription}`. Every
## refusal returns a stable `code`, `code_name`, a readable `error`, a
## machine-readable `diagnostic`, `scene:null` and no partial description. As
## with the sibling slices, GDScript's `Object.set` private-member escape is a
## documented residual rather than part of the API.

const RESULT_SCHEMA := "roadstorm.course_scene.v1"

const OPTION_STRIP := "strip"
const OPTION_PROGRESS := "progress"
const OPTION_TERRAIN := "terrain"
const OPTION_TUNNEL := "tunnel"
const OPTION_BARRIER := "barrier"
const OPTION_BRIDGE := "bridge"
const OPTION_TREE := "tree"
const OPTION_CLIFF := "cliff"
const OPTION_SIGN := "sign"
const OPTION_SHOULDER := "shoulder"
const OPTION_COLLISION_OWNERS := "collision_owners"
const OPTION_KEYS: Array = [
	OPTION_STRIP,
	OPTION_PROGRESS,
	OPTION_TERRAIN,
	OPTION_TUNNEL,
	OPTION_BARRIER,
	OPTION_BRIDGE,
	OPTION_TREE,
	OPTION_CLIFF,
	OPTION_SIGN,
	OPTION_SHOULDER,
	OPTION_COLLISION_OWNERS,
]
## Generator namespaces that receive the baker-derived `bridge_ground`.
const BRIDGE_GROUND_CONSUMERS: Array = [OPTION_TERRAIN, OPTION_CLIFF, OPTION_TREE]

const OPEN_GRID_MESH_ID := "open_grid_approach"
const OPEN_GRID_NODE_NAME := "Road/OpenGridApproach"

const SHOULDER_OPTION_WIDTH_M := "width_m"
const SHOULDER_OPTION_DROP_M := "drop_m"
const SHOULDER_OPTION_MAX_DRAW_DISTANCE_M := "max_draw_distance_m"
const SHOULDER_OPTION_KEYS: Array = [
	SHOULDER_OPTION_WIDTH_M,
	SHOULDER_OPTION_DROP_M,
	SHOULDER_OPTION_MAX_DRAW_DISTANCE_M,
]
const DEFAULT_SHOULDER_WIDTH_M := 2.0
const DEFAULT_SHOULDER_DROP_M := 0.05
const DEFAULT_SHOULDER_MAX_DRAW_DISTANCE_M := 400.0

const COLLISION_OWNER_ROAD := "road"
const COLLISION_OWNER_SHOULDER := "shoulder"
const COLLISION_OWNER_BARRIER := "barrier"
const COLLISION_OWNER_TERRAIN := "terrain"
const COLLISION_OWNER_KEYS: Array = [
	COLLISION_OWNER_ROAD,
	COLLISION_OWNER_SHOULDER,
	COLLISION_OWNER_BARRIER,
	COLLISION_OWNER_TERRAIN,
]
const DEFAULT_COLLISION_OWNERS: Array = [
	COLLISION_OWNER_ROAD,
	COLLISION_OWNER_SHOULDER,
	COLLISION_OWNER_BARRIER,
	COLLISION_OWNER_TERRAIN,
]

const ELEMENT_KEY_SHOULDER := "shoulder"
const ELEMENT_KEY_TERRAIN := "terrain"
const ELEMENT_KEY_TUNNEL := "tunnel"
const ELEMENT_KEY_BARRIER_WALL := "barrier_wall"
const ELEMENT_KEY_BARRIER_POSTS := "barrier_posts"
const ELEMENT_KEY_BRIDGE_DECK := "bridge_deck"
const ELEMENT_KEY_BRIDGE_PIERS := "bridge_piers"
const ELEMENT_KEY_TREE := "tree"
const ELEMENT_KEY_CLIFF := "cliff"
const ELEMENT_KEY_SIGN := "sign"

const ROOT_NODE_NAME := "Course"
const ROAD_GROUP_NAME := "Road"
const SHOULDER_GROUP_NAME := "Shoulders"
const TERRAIN_GROUP_NAME := "Terrain"
const TUNNEL_GROUP_NAME := "Tunnel"
const BARRIER_GROUP_NAME := "Barriers"
const BRIDGE_GROUP_NAME := "Bridge"
const SCENERY_GROUP_NAME := "Scenery"
const GRID_GROUP_NAME := "Grid"
const GATE_GROUP_NAME := "Gates"
const ANCHOR_GROUP_NAME := "Anchors"

const COLLISION_POLICY := (
	"road owns the RoadStripBaker chunk shapes; shoulder owns the derived "
	+ "shoulder ribbon; barrier owns the barrier wall shape and the instanced "
	+ "post mesh; terrain owns the terrain ribbon shape. Tunnel shells, bridge "
	+ "decks/piers and scenery elements are visual-only and declare no owner. "
	+ "A scene must declare at least one collision owner."
)
const SHOULDER_POLICY := (
	"two shoulder ribbons span [half_width, half_width + width_m] on each "
	+ "side at road elevation minus drop_m; the stored vertex normal is the "
	+ "frame up and, under Godot's clockwise front-face convention, the "
	+ "triangle geometric normal is its negation so the top is the front "
	+ "collision face, matching RoadStripBaker; closed tables lay the unique "
	+ "rows out cyclically"
)
const MARKER_POLICY := (
	"start-grid slots, checkpoint gates and reset anchors are copied from "
	+ "CourseProgress with their transported poses; marker transforms use "
	+ "Basis(right, up, -forward)"
)
const ELEMENT_POLICY := (
	"generator elements are stored by reference exactly as the committed "
	+ "generators returned them; the scene node copies their instance "
	+ "transforms and LOD metadata but never mutates the element"
)

const OPEN_GRID_COLLISION_POLICY := COLLISION_POLICY + " Open grids also own the approach road shape."

## Stable refusal codes. Every refusal also carries `code_name`, a readable
## `error`, a machine-readable `diagnostic`, `scene:null`.
enum Refusal {
	NONE = 0,
	BAD_TABLE,
	TABLE_INCONSISTENT,
	BAD_OPTIONS,
	MISSING_COLLISION_OWNER,
	STRIP_REFUSED,
	GENERATOR_REFUSED,
	PROGRESS_REFUSED,
	NONFINITE_DERIVED_STATE,
	DEGENERATE_GEOMETRY,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_TABLE: "bad_table",
	Refusal.TABLE_INCONSISTENT: "table_inconsistent",
	Refusal.BAD_OPTIONS: "bad_options",
	Refusal.MISSING_COLLISION_OWNER: "missing_collision_owner",
	Refusal.STRIP_REFUSED: "strip_refused",
	Refusal.GENERATOR_REFUSED: "generator_refused",
	Refusal.PROGRESS_REFUSED: "progress_refused",
	Refusal.NONFINITE_DERIVED_STATE: "nonfinite_derived_state",
	Refusal.DEGENERATE_GEOMETRY: "degenerate_geometry",
}


# --- Result containers -------------------------------------------------------


## One named node in the course scene description. Geometry is world-space;
## `transform` is the node's local transform (identity for world-baked
## geometry). `mesh_ref` names the mesh source, `lod` carries the LOD levels,
## `instances` carries the instancing descriptor and `collision` carries the
## explicit collision ownership. All containers handed out by `to_dictionary()`
## are copies.
class SceneNode extends RefCounted:
	var _name := ""
	var _parent := ""
	var _node_kind := "mesh"
	var _transform := Transform3D()
	var _mesh_ref: Dictionary = {}
	var _lod: Dictionary = {}
	var _instances: Array[Dictionary] = []
	var _collision: Dictionary = {}
	var _surface_ids: Array[String] = []
	var _metadata: Dictionary = {}

	var name: String: get = _get_name
	var parent: String: get = _get_parent
	var node_kind: String: get = _get_node_kind
	var transform: Transform3D: get = _get_transform
	var mesh_ref: Dictionary: get = _get_mesh_ref
	var lod: Dictionary: get = _get_lod
	var instances: Array[Dictionary]: get = _get_instances
	var collision: Dictionary: get = _get_collision
	var surface_ids: Array[String]: get = _get_surface_ids
	var metadata: Dictionary: get = _get_metadata

	static func make(
		p_name: String,
		p_parent: String,
		p_node_kind: String,
		p_transform: Transform3D,
		p_mesh_ref: Dictionary,
		p_lod: Dictionary,
		p_instances: Array[Dictionary],
		p_collision: Dictionary,
		p_surface_ids: Array[String],
		p_metadata: Dictionary
	) -> CourseSceneBaker.SceneNode:
		var node := CourseSceneBaker.SceneNode.new()
		node._name = str(p_name)
		node._parent = str(p_parent)
		node._node_kind = str(p_node_kind)
		node._transform = p_transform
		node._mesh_ref = p_mesh_ref.duplicate(true)
		node._lod = p_lod.duplicate(true)
		node._instances = _copy_instances(p_instances)
		node._collision = p_collision.duplicate(true)
		node._surface_ids = []
		for surface in p_surface_ids:
			node._surface_ids.append(str(surface))
		node._metadata = p_metadata.duplicate(true)
		return node

	func _get_name() -> String:
		return _name

	func _get_parent() -> String:
		return _parent

	func _get_node_kind() -> String:
		return _node_kind

	func _get_transform() -> Transform3D:
		return _transform

	func _get_mesh_ref() -> Dictionary:
		return _mesh_ref.duplicate(true)

	func _get_lod() -> Dictionary:
		return _lod.duplicate(true)

	func _get_instances() -> Array[Dictionary]:
		return _copy_instances(_instances)

	func _get_collision() -> Dictionary:
		return _collision.duplicate(true)

	func _get_surface_ids() -> Array[String]:
		return _surface_ids.duplicate()

	func _get_metadata() -> Dictionary:
		return _metadata.duplicate(true)

	func to_dictionary() -> Dictionary:
		return {
			"name": _name,
			"parent": _parent,
			"node_kind": _node_kind,
			"transform": CourseSceneBaker.transform_to_dictionary(_transform),
			"mesh_ref": _mesh_ref.duplicate(true),
			"lod": _lod.duplicate(true),
			"instances": _copy_instances(_instances),
			"collision": _collision.duplicate(true),
			"surface_ids": _surface_ids.duplicate(),
			"metadata": _metadata.duplicate(true),
		}

	static func _copy_instances(p_instances: Array[Dictionary]) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for instance in p_instances:
			var transform: Variant = instance.get("transform", Transform3D())
			var transform_dictionary: Dictionary
			if typeof(transform) == TYPE_DICTIONARY:
				transform_dictionary = (transform as Dictionary).duplicate(true)
			else:
				transform_dictionary = CourseSceneBaker.transform_to_dictionary(
					transform as Transform3D
				)
			out.append({
				"transform": transform_dictionary,
				"variation": int(instance.get("variation", 0)),
			})
		return out


## A complete course scene description. The node list, markers, collision
## ownership and bounds are plain data. `strip_bake`, `progress`,
## `generator_results`, `elements` and `shapes` hold references to the committed
## component outputs so an integrator can build the tree without re-deriving
## geometry. Construction is pure and deterministic.
class SceneDescription extends RefCounted:
	var _course_id := ""
	var _revision := ""
	var _closed := false
	var _source: Dictionary = {}
	var _nodes: Array[CourseSceneBaker.SceneNode] = []
	var _collision: Dictionary = {}
	var _markers: Dictionary = {}
	var _bounds := AABB()
	var _elements: Dictionary = {}
	var _shapes: Dictionary = {}
	var _meshes: Dictionary = {}
	var _strip_bake: CourseSceneBaker.RoadStripBaker.Bake = null
	var _progress: CourseSceneBaker.CourseProgress.Progress = null
	var _generator_results: Dictionary = {}
	var _policies: Dictionary = {}
	var _digest := ""

	var schema: String: get = _get_schema
	var course_id: String: get = _get_course_id
	var revision: String: get = _get_revision
	var closed: bool: get = _get_closed
	var source: Dictionary: get = _get_source
	var nodes: Array[CourseSceneBaker.SceneNode]: get = _get_nodes
	var node_count: int: get = _get_node_count
	var collision_owners: Array[String]: get = _get_collision_owners
	var nodes_by_owner: Dictionary: get = _get_nodes_by_owner
	var markers: Dictionary: get = _get_markers
	var bounds: AABB: get = _get_bounds
	var elements: Dictionary: get = _get_elements
	var shapes: Dictionary: get = _get_shapes
	var meshes: Dictionary: get = _get_meshes
	var strip_bake: CourseSceneBaker.RoadStripBaker.Bake: get = _get_strip_bake
	var strip_digest: String: get = _get_strip_digest
	var progress: CourseSceneBaker.CourseProgress.Progress: get = _get_progress
	var generator_results: Dictionary: get = _get_generator_results
	var digest: String: get = _get_digest

	static func make(
		p_course_id: String,
		p_revision: String,
		p_closed: bool,
		p_source: Dictionary,
		p_nodes: Array[CourseSceneBaker.SceneNode],
		p_collision: Dictionary,
		p_markers: Dictionary,
		p_bounds: AABB,
		p_elements: Dictionary,
		p_shapes: Dictionary,
		p_strip_bake: CourseSceneBaker.RoadStripBaker.Bake,
		p_progress: CourseSceneBaker.CourseProgress.Progress,
		p_generator_results: Dictionary,
		p_policies: Dictionary,
		p_meshes: Dictionary = {}
	) -> SceneDescription:
		var scene := SceneDescription.new()
		scene._course_id = str(p_course_id)
		scene._revision = str(p_revision)
		scene._closed = bool(p_closed)
		scene._source = p_source.duplicate(true)
		scene._nodes = []
		for node in p_nodes:
			scene._nodes.append(node)
		scene._collision = p_collision.duplicate(true)
		scene._markers = p_markers.duplicate(true)
		scene._bounds = p_bounds
		scene._elements = p_elements.duplicate(true)
		scene._shapes = p_shapes.duplicate(true)
		scene._meshes = p_meshes.duplicate(true)
		scene._strip_bake = p_strip_bake
		scene._progress = p_progress
		scene._generator_results = p_generator_results.duplicate(true)
		scene._policies = p_policies.duplicate(true)
		return scene

	func _get_schema() -> String:
		return RESULT_SCHEMA

	func _get_course_id() -> String:
		return _course_id

	func _get_revision() -> String:
		return _revision

	func _get_closed() -> bool:
		return _closed

	func _get_source() -> Dictionary:
		return _source.duplicate(true)

	func _get_nodes() -> Array[CourseSceneBaker.SceneNode]:
		return _nodes.duplicate()

	func _get_node_count() -> int:
		return _nodes.size()

	func _get_collision_owners() -> Array[String]:
		var out: Array[String] = []
		for owner in _collision.get("owners", []):
			out.append(str(owner))
		return out

	func _get_nodes_by_owner() -> Dictionary:
		return _collision.get("nodes_by_owner", {}).duplicate(true)

	func _get_markers() -> Dictionary:
		return _markers.duplicate(true)

	func _get_bounds() -> AABB:
		return _bounds

	func _get_elements() -> Dictionary:
		return _elements.duplicate(true)

	func _get_shapes() -> Dictionary:
		return _shapes.duplicate(true)

	func _get_meshes() -> Dictionary:
		return _meshes.duplicate(true)

	func _get_strip_bake() -> CourseSceneBaker.RoadStripBaker.Bake:
		return _strip_bake

	func _get_strip_digest() -> String:
		if _strip_bake == null:
			return ""
		return CourseSceneBaker.strip_digest(_strip_bake)

	func _get_progress() -> CourseSceneBaker.CourseProgress.Progress:
		return _progress

	func _get_generator_results() -> Dictionary:
		return _generator_results.duplicate(true)

	func node(p_name: String) -> CourseSceneBaker.SceneNode:
		for node in _nodes:
			if node.name == p_name:
				return node
		return null

	func nodes_with_owner(p_owner: String) -> Array[String]:
		var out: Array[String] = []
		var grouped: Dictionary = _collision.get("nodes_by_owner", {})
		for name in grouped.get(p_owner, []):
			out.append(str(name))
		return out

	func marker_counts() -> Dictionary:
		return (_markers.get("counts", {}) as Dictionary).duplicate(true)

	## The deterministic scene digest: SHA-256 over the canonical JSON form of
	## `to_dictionary()`. It covers the road strip digest, every node, marker,
	## collision owner, bound, element digest and policy, so a rebuild with
	## different geometry or transforms produces a different digest.
	func _get_digest() -> String:
		if _digest.is_empty():
			_digest = CourseSceneBaker.sha256_hex(JSON.stringify(to_dictionary()))
		return _digest

	func to_dictionary() -> Dictionary:
		var node_dicts: Array = []
		for node in _nodes:
			node_dicts.append(node.to_dictionary())
		var element_summaries: Dictionary = {}
		for key in _elements:
			var element: CourseSceneBaker.CourseGeneratorElement = _elements[key]
			element_summaries[str(key)] = (
				CourseSceneBaker.element_summary(element) if element != null else null
			)
		var mesh_descriptions: Dictionary = {}
		for key in _meshes:
			var mesh: CourseGeneratorMesh = _meshes[key]
			mesh_descriptions[str(key)] = mesh.to_dictionary() if mesh != null else null
		var result := {
			"schema": RESULT_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"frame_table_schema": RoadTransportFrame.RESULT_SCHEMA,
			"source": _source.duplicate(true),
			"node_count": _nodes.size(),
			"nodes": node_dicts,
			"collision": _collision.duplicate(true),
			"markers": _markers.duplicate(true),
			"bounds": CourseSceneBaker.bounds_to_dictionary(_bounds),
			"strip_digest": _get_strip_digest(),
			"elements": element_summaries,
			"policies": _policies.duplicate(true),
		}
		if not mesh_descriptions.is_empty():
			result["scene_meshes"] = mesh_descriptions
		return result

	func summary() -> Dictionary:
		return {
			"schema": RESULT_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"frame_count": int(_source.get("frame_count", 0)),
			"total_length_m": float(_source.get("total_length_m", 0.0)),
			"node_count": _nodes.size(),
			"mesh_node_count": _count_node_kind("mesh"),
			"marker_node_count": _count_node_kind("marker"),
			"group_node_count": _count_node_kind("group"),
			"collision_owners": _collision.get("owners", []).duplicate(),
			"nodes_by_owner": _collision.get("nodes_by_owner", {}).duplicate(true),
			"marker_counts": marker_counts(),
			"bounds": CourseSceneBaker.bounds_to_dictionary(_bounds),
			"strip_digest": _get_strip_digest(),
			"element_keys": _elements.keys().duplicate(),
			"digest": digest,
			"policies": _policies.duplicate(true),
		}

	func _count_node_kind(p_kind: String) -> int:
		var count := 0
		for node in _nodes:
			if node.node_kind == p_kind:
				count += 1
		return count


# --- Public baking -----------------------------------------------------------


## Bakes a complete course scene description for an open or closed frame
## table. Options are namespaced dictionaries forwarded unchanged to the
## committed components: `strip`, `progress`, `terrain`, `tunnel`, `barrier`,
## `bridge`, `tree`, `cliff`, `sign`; `shoulder` accepts `width_m`, `drop_m`
## and `max_draw_distance_m`; `collision_owners` names the owner categories the
## caller requires (default road/shoulder/barrier/terrain). On success returns
## `{ok:true, code:0, code_name:"none", error:"", diagnostic:<summary>,
## scene:SceneDescription}`. On failure `scene` is null and no partial
## description is returned.
static func bake(p_table: Variant, p_options: Variant = {}) -> Dictionary:
	var table_error := CourseGeneratorContract.validate_frame_table(p_table)
	if not table_error.is_empty():
		var upstream_code := int(table_error.get("code", -1))
		var code := (
			Refusal.BAD_TABLE
			if upstream_code == CourseGeneratorContract.Refusal.BAD_TABLE
			else Refusal.TABLE_INCONSISTENT
		)
		return _refuse(
			code,
			str(table_error.get("error", "frame table is not acceptable")),
			{"upstream": table_error.duplicate(true)}
		)
	var table: RoadTransportFrame.FrameTable = p_table

	var options_result := _resolve_options(p_options)
	if not bool(options_result["ok"]):
		return options_result
	var options: Dictionary = options_result["options"]

	var strip_result: Dictionary
	if table.closed:
		strip_result = RoadStripBaker.bake_closed_strip(
			table, options[OPTION_STRIP] as Dictionary
		)
	else:
		strip_result = RoadStripBaker.bake_open_strip(
			table, options[OPTION_STRIP] as Dictionary
		)
	if not bool(strip_result.get("ok", false)):
		return _refuse(
			Refusal.STRIP_REFUSED,
			str(strip_result.get("error", "road strip bake failed")),
			{"upstream": strip_result.duplicate(true)}
		)
	var strip_bake: RoadStripBaker.Bake = strip_result["bake"]

	var bridge_result := _generate(
		CourseBridgeGenerator, OPTION_BRIDGE, "bridge", table, options
	)
	if not bool(bridge_result["ok"]):
		return bridge_result
	var bridge: CourseBridgeGenerator.BridgeResult = bridge_result["result"]
	var bridge_ground := bridge_ground_option(bridge, table)
	for key in BRIDGE_GROUND_CONSUMERS:
		(options[key] as Dictionary)[CourseBridgeGround.OPTION_KEY] = bridge_ground

	var terrain_result := _generate(
		CourseTerrainGenerator, OPTION_TERRAIN, "terrain", table, options
	)
	if not bool(terrain_result["ok"]):
		return terrain_result
	var terrain: CourseTerrainGenerator.TerrainResult = terrain_result["result"]

	var tunnel_result := _generate(
		CourseTunnelGenerator, OPTION_TUNNEL, "tunnel", table, options
	)
	if not bool(tunnel_result["ok"]):
		return tunnel_result
	var tunnel: CourseTunnelGenerator.TunnelResult = tunnel_result["result"]

	var barrier_result := _generate(
		CourseBarrierGenerator, OPTION_BARRIER, "barrier", table, options
	)
	if not bool(barrier_result["ok"]):
		return barrier_result
	var barrier: CourseBarrierGenerator.BarrierResult = barrier_result["result"]

	var tree_result := _generate(
		CourseTreeGenerator, OPTION_TREE, "tree", table, options
	)
	if not bool(tree_result["ok"]):
		return tree_result
	var tree: CourseTreeGenerator.TreeResult = tree_result["result"]

	var cliff_result := _generate(
		CourseCliffGenerator, OPTION_CLIFF, "cliff", table, options
	)
	if not bool(cliff_result["ok"]):
		return cliff_result
	var cliff: CourseCliffGenerator.CliffResult = cliff_result["result"]

	var sign_result := _generate(
		CourseSignGenerator, OPTION_SIGN, "sign", table, options
	)
	if not bool(sign_result["ok"]):
		return sign_result
	var sign: CourseSignGenerator.SignResult = sign_result["result"]

	var progress_result: Dictionary = CourseProgress.build_progress(
		table, options[OPTION_PROGRESS] as Dictionary
	)
	if not bool(progress_result.get("ok", false)):
		return _refuse(
			Refusal.PROGRESS_REFUSED,
			str(progress_result.get("error", "course progress build failed")),
			{"upstream": progress_result.duplicate(true)}
		)
	var progress: CourseProgress.Progress = progress_result["progress"]

	var shoulder_options: Dictionary = options[OPTION_SHOULDER]
	var shoulder_element := _build_shoulder_element(
		table,
		float(shoulder_options[SHOULDER_OPTION_WIDTH_M]),
		float(shoulder_options[SHOULDER_OPTION_DROP_M]),
		float(shoulder_options[SHOULDER_OPTION_MAX_DRAW_DISTANCE_M])
	)
	if shoulder_element == null:
		return _refuse(
			Refusal.DEGENERATE_GEOMETRY,
			"the derived shoulder ribbon is degenerate",
			{"course_id": table.course_id}
		)

	var elements: Dictionary = {
		ELEMENT_KEY_SHOULDER: shoulder_element,
		ELEMENT_KEY_TERRAIN: terrain.element,
		ELEMENT_KEY_TUNNEL: tunnel.element,
		ELEMENT_KEY_BARRIER_WALL: barrier.wall,
		ELEMENT_KEY_BARRIER_POSTS: barrier.posts,
		ELEMENT_KEY_BRIDGE_DECK: bridge.deck,
		ELEMENT_KEY_BRIDGE_PIERS: bridge.piers,
		ELEMENT_KEY_TREE: tree.element,
		ELEMENT_KEY_CLIFF: cliff.element,
		ELEMENT_KEY_SIGN: sign.element,
	}

	var shapes: Dictionary = {
		ELEMENT_KEY_SHOULDER: _shape_from_mesh(shoulder_element.lod(0)),
		ELEMENT_KEY_BARRIER_WALL: _shape_from_mesh(barrier.wall.lod(0)),
		ELEMENT_KEY_TERRAIN: _shape_from_mesh(terrain.collision_mesh),
	}

	var open_grid := _build_open_grid_approach(progress)
	if open_grid.has("error"):
		return _refuse(Refusal.DEGENERATE_GEOMETRY, str(open_grid["error"]), {"course_id": table.course_id})
	if not open_grid.is_empty():
		shapes[OPEN_GRID_MESH_ID] = _shape_from_mesh(open_grid["mesh"])
	var builder := _SceneBuilder.new()
	builder.build(
		table,
		strip_bake,
		progress,
		elements,
		open_grid,
		options[OPTION_COLLISION_OWNERS] as Array
	)
	if not builder.ok:
		return _refuse(builder.code, builder.error, builder.diagnostic)

	var scene := SceneDescription.make(
		table.course_id,
		table.revision,
		table.closed,
		{
			"frame_count": table.frame_count,
			"sample_spacing_m": table.sample_spacing_m,
			"total_length_m": table.total_length_m,
		},
		builder.nodes,
		builder.collision,
		builder.markers,
		builder.bounds,
		elements,
		shapes,
		strip_bake,
		progress,
		{
			"terrain": terrain_result["raw"],
			"tunnel": tunnel_result["raw"],
			"barrier": barrier_result["raw"],
			"bridge": bridge_result["raw"],
			"tree": tree_result["raw"],
			"cliff": cliff_result["raw"],
			"sign": sign_result["raw"],
		},
		{
			"collision": COLLISION_POLICY if open_grid.is_empty() else OPEN_GRID_COLLISION_POLICY,
			"shoulder": SHOULDER_POLICY,
			"markers": MARKER_POLICY,
			"elements": ELEMENT_POLICY,
		},
		builder.meshes
	)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": scene.summary(),
		"scene": scene,
	}


## The `bridge_ground` option value for a bridge result: its runs as station
## spans and its terrain reference plane. On a closed table, a run that ends
## at the seam and one that starts at station 0 are one bridge, so they merge
## into a span running past the table length.
static func bridge_ground_option(
	p_bridge: CourseBridgeGenerator.BridgeResult, p_table: RoadTransportFrame.FrameTable
) -> Dictionary:
	var spans: Array = []
	for span in p_bridge.spans:
		spans.append({"from_s": span.start_s, "to_s": span.end_s})
	var total := p_table.total_length_m
	if p_table.closed and spans.size() > 1 and float(spans[0]["from_s"]) <= 0.0 \
			and float(spans[-1]["to_s"]) >= total:
		var first: Dictionary = spans.pop_front()
		spans[-1]["to_s"] = total + float(first["to_s"])
	return {
		CourseBridgeGround.KEY_GROUND_Y_M: float(p_bridge.summary()["terrain_reference_y_m"]),
		CourseBridgeGround.KEY_SPANS: spans,
	}


static func refusal_name(p_code: int) -> String:
	if REFUSAL_NAMES.has(p_code):
		return str(REFUSAL_NAMES[p_code])
	return "unknown_code_%d" % p_code


# --- Option resolution -------------------------------------------------------


static func _resolve_options(p_options: Variant) -> Dictionary:
	if typeof(p_options) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"options must be a dictionary",
			{"received_type": type_string(typeof(p_options))}
		)
	var raw: Dictionary = p_options
	for key in raw:
		if not OPTION_KEYS.has(key):
			return _refuse(
				Refusal.BAD_OPTIONS,
				"unknown option '%s'" % str(key),
				{"unknown_key": str(key), "allowed_keys": OPTION_KEYS.duplicate()}
			)

	var namespaces := {}
	for key in [
		OPTION_STRIP,
		OPTION_PROGRESS,
		OPTION_TERRAIN,
		OPTION_TUNNEL,
		OPTION_BARRIER,
		OPTION_BRIDGE,
		OPTION_TREE,
		OPTION_CLIFF,
		OPTION_SIGN,
	]:
		if raw.has(key):
			if typeof(raw[key]) != TYPE_DICTIONARY:
				return _refuse(
					Refusal.BAD_OPTIONS,
					"%s must be a dictionary" % str(key),
					{"received_type": type_string(typeof(raw[key]))}
				)
			namespaces[key] = (raw[key] as Dictionary).duplicate(true)
			if BRIDGE_GROUND_CONSUMERS.has(key) and namespaces[key].has(CourseBridgeGround.OPTION_KEY):
				return _refuse(
					Refusal.BAD_OPTIONS,
					"%s.%s is derived from the bridge generator by the baker" % [
						str(key), CourseBridgeGround.OPTION_KEY
					],
					{"namespace": str(key), "option": CourseBridgeGround.OPTION_KEY}
				)
		else:
			namespaces[key] = {}

	var shoulder := _shoulder_options(raw)
	if not bool(shoulder["ok"]):
		return shoulder

	var owners := DEFAULT_COLLISION_OWNERS.duplicate()
	if raw.has(OPTION_COLLISION_OWNERS):
		var owners_result := _collision_owners(raw[OPTION_COLLISION_OWNERS])
		if not bool(owners_result["ok"]):
			return owners_result
		owners = owners_result["owners"]

	return {
		"ok": true,
		"options": {
			OPTION_STRIP: namespaces[OPTION_STRIP],
			OPTION_PROGRESS: namespaces[OPTION_PROGRESS],
			OPTION_TERRAIN: namespaces[OPTION_TERRAIN],
			OPTION_TUNNEL: namespaces[OPTION_TUNNEL],
			OPTION_BARRIER: namespaces[OPTION_BARRIER],
			OPTION_BRIDGE: namespaces[OPTION_BRIDGE],
			OPTION_TREE: namespaces[OPTION_TREE],
			OPTION_CLIFF: namespaces[OPTION_CLIFF],
			OPTION_SIGN: namespaces[OPTION_SIGN],
			OPTION_SHOULDER: shoulder["options"],
			OPTION_COLLISION_OWNERS: owners,
		},
	}


static func _shoulder_options(p_raw: Dictionary) -> Dictionary:
	var raw := {}
	if p_raw.has(OPTION_SHOULDER):
		if typeof(p_raw[OPTION_SHOULDER]) != TYPE_DICTIONARY:
			return _refuse(
				Refusal.BAD_OPTIONS,
				"%s must be a dictionary" % OPTION_SHOULDER,
				{"received_type": type_string(typeof(p_raw[OPTION_SHOULDER]))}
			)
		raw = p_raw[OPTION_SHOULDER] as Dictionary
	for key in raw:
		if not SHOULDER_OPTION_KEYS.has(key):
			return _refuse(
				Refusal.BAD_OPTIONS,
				"unknown shoulder option '%s'" % str(key),
				{"unknown_key": str(key), "allowed_keys": SHOULDER_OPTION_KEYS.duplicate()}
			)
	var options := {
		SHOULDER_OPTION_WIDTH_M: DEFAULT_SHOULDER_WIDTH_M,
		SHOULDER_OPTION_DROP_M: DEFAULT_SHOULDER_DROP_M,
		SHOULDER_OPTION_MAX_DRAW_DISTANCE_M: DEFAULT_SHOULDER_MAX_DRAW_DISTANCE_M,
	}
	if raw.has(SHOULDER_OPTION_WIDTH_M):
		var width := _read_positive_finite(
			raw[SHOULDER_OPTION_WIDTH_M], SHOULDER_OPTION_WIDTH_M
		)
		if not bool(width["ok"]):
			return width
		options[SHOULDER_OPTION_WIDTH_M] = width["value"]
	if raw.has(SHOULDER_OPTION_DROP_M):
		var drop := _read_nonnegative_finite(
			raw[SHOULDER_OPTION_DROP_M], SHOULDER_OPTION_DROP_M
		)
		if not bool(drop["ok"]):
			return drop
		options[SHOULDER_OPTION_DROP_M] = drop["value"]
	if raw.has(SHOULDER_OPTION_MAX_DRAW_DISTANCE_M):
		var max_draw := _read_positive_finite(
			raw[SHOULDER_OPTION_MAX_DRAW_DISTANCE_M],
			SHOULDER_OPTION_MAX_DRAW_DISTANCE_M
		)
		if not bool(max_draw["ok"]):
			return max_draw
		options[SHOULDER_OPTION_MAX_DRAW_DISTANCE_M] = max_draw["value"]
	return {"ok": true, "options": options}


static func _collision_owners(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_ARRAY:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"%s must be an array of owner names" % OPTION_COLLISION_OWNERS,
			{"received_type": type_string(typeof(p_value))}
		)
	var raw: Array = p_value
	if raw.is_empty():
		return _refuse(
			Refusal.MISSING_COLLISION_OWNER,
			"a course scene must declare at least one collision owner",
			{"option": OPTION_COLLISION_OWNERS, "received": []}
		)
	var owners: Array = []
	for entry in raw:
		if typeof(entry) != TYPE_STRING or str(entry).strip_edges().is_empty():
			return _refuse(
				Refusal.BAD_OPTIONS,
				"%s entries must be non-empty strings" % OPTION_COLLISION_OWNERS,
				{"received": str(entry)}
			)
		var owner := str(entry)
		if not COLLISION_OWNER_KEYS.has(owner):
			return _refuse(
				Refusal.BAD_OPTIONS,
				"unknown collision owner '%s'" % owner,
				{"owner": owner, "allowed_owners": COLLISION_OWNER_KEYS.duplicate()}
			)
		if not owners.has(owner):
			owners.append(owner)
	if owners.is_empty():
		return _refuse(
			Refusal.MISSING_COLLISION_OWNER,
			"a course scene must declare at least one collision owner",
			{"option": OPTION_COLLISION_OWNERS, "received": []}
		)
	return {"ok": true, "owners": owners}


# --- Generator dispatch ------------------------------------------------------


static func _generate(
	p_generator: GDScript,
	p_option_key: String,
	p_result_key: String,
	p_table: RoadTransportFrame.FrameTable,
	p_options: Dictionary
) -> Dictionary:
	var raw: Dictionary = p_generator.generate(
		p_table, p_options[p_option_key] as Dictionary
	)
	if not bool(raw.get("ok", false)):
		return _refuse(
			Refusal.GENERATOR_REFUSED,
			str(raw.get("error", "%s generator failed" % p_option_key)),
			{
				"generator": p_option_key,
				"upstream_code_name": str(raw.get("code_name", "unknown")),
				"upstream": raw.duplicate(true),
			}
		)
	var result: Variant = raw.get(p_result_key, null)
	if result == null:
		return _refuse(
			Refusal.GENERATOR_REFUSED,
			"%s generator returned no '%s' result object" % [p_option_key, p_result_key],
			{"generator": p_option_key, "result_key": p_result_key}
		)
	return {"ok": true, "result": result, "raw": raw}


# --- Shoulder ribbon ---------------------------------------------------------


## Builds the derived shoulder ribbon element: two ribbons spanning
## `[half_width, half_width + width_m]` on each side at road elevation minus
## `drop_m`, with the frame up as the stored top normal and as the triangle
## geometric normal. A closed table is laid out cyclically over its unique
## rows. The element has one LOD and one identity instance; its mesh is plain
## `CourseGeneratorMesh` data.
static func _build_shoulder_element(
	p_table: RoadTransportFrame.FrameTable,
	p_width_m: float,
	p_drop_m: float,
	p_max_draw_distance_m: float
) -> CourseGeneratorElement:
	var frames: Array = p_table.frames
	var unique_count := frames.size() - 1 if p_table.closed else frames.size()
	if unique_count < 2:
		return null

	var builder := CourseGeneratorMesh.Builder.new()
	var left_surface := builder.add_surface("shoulder_left")
	var right_surface := builder.add_surface("shoulder_right")

	var grid: Array = []
	for index in range(unique_count):
		var frame: Dictionary = frames[index]
		var position: Vector3 = frame["position"]
		var right: Vector3 = frame["right"]
		var up: Vector3 = frame["up"]
		var half_width := float(frame["width_m"]) * 0.5
		var station := float(frame["s"])
		var left_outer := position - right * (half_width + p_width_m) - up * p_drop_m
		var left_inner := position - right * half_width - up * p_drop_m
		var right_inner := position + right * half_width - up * p_drop_m
		var right_outer := position + right * (half_width + p_width_m) - up * p_drop_m
		if not _finite_vector3(left_outer) or not _finite_vector3(left_inner) \
				or not _finite_vector3(right_inner) or not _finite_vector3(right_outer):
			return null
		var row := [
			builder.add_vertex(left_outer, up, Vector2(0.0, station), left_surface),
			builder.add_vertex(left_inner, up, Vector2(1.0, station), left_surface),
			builder.add_vertex(right_inner, up, Vector2(0.0, station), right_surface),
			builder.add_vertex(right_outer, up, Vector2(1.0, station), right_surface),
		]
		grid.append(row)

	var row_count := grid.size()
	var segment_count := row_count if p_table.closed else row_count - 1
	for index in range(segment_count):
		var next_index := (index + 1) % row_count
		var up_axis: Vector3 = (
			(frames[index]["up"] as Vector3) + (frames[next_index]["up"] as Vector3)
		)
		if up_axis.length_squared() <= 0.0:
			up_axis = frames[index]["up"] as Vector3
		if not _finite_vector3(up_axis):
			return null
		up_axis = up_axis.normalized()
		var a: Array = grid[index]
		var b: Array = grid[next_index]
		# Left ribbon: outer -> inner. Right ribbon: inner -> outer.
		# `CourseGeneratorMesh.Builder.add_quad()` points the front face along
		# its supplied normal, so the stored cross product is the negated
		# argument. Godot's clockwise front face is the top, so supply the route
		# up to make each shoulder triangle's front face (and top collision
		# surface) face up, matching `RoadStripBaker` and the terrain generator.
		var front_face_normal := up_axis
		builder.add_quad(int(a[0]), int(a[1]), int(b[1]), int(b[0]), front_face_normal)
		builder.add_quad(int(a[2]), int(a[3]), int(b[3]), int(b[2]), front_face_normal)

	var mesh := builder.build()
	if mesh == null:
		return null
	return CourseGeneratorElement.make(
		ELEMENT_KEY_SHOULDER,
		"shoulder",
		[mesh],
		["medium"],
		[p_max_draw_distance_m],
		p_max_draw_distance_m,
		[{"transform": Transform3D(), "variation": 0}]
	)


# --- Open-grid approach ------------------------------------------------------


## The first progress sample is the frame-0 seam. Grid slots are behind it;
## the rear edge adds the documented hull margin to the rearmost slot.
static func _build_open_grid_approach(
	p_progress: CourseProgress.Progress
) -> Dictionary:
	if p_progress.closed:
		return {}
	if p_progress.progress_sample_count == 0 or p_progress.start_grid == null \
			or p_progress.start_grid.slots.is_empty():
		return {"error": "the open-grid approach requires progress samples and grid slots"}
	var sample: CourseProgress.ProgressSample = p_progress.progress_sample(0)
	var rear_station := INF
	for slot in p_progress.start_grid.slots:
		rear_station = minf(rear_station, float(slot.station_s))
	rear_station -= CourseProgress.OPEN_GRID_REAR_MARGIN_M
	var forward: Vector3 = sample.forward.normalized()
	var right: Vector3 = sample.right.normalized()
	var up: Vector3 = sample.up.normalized()
	var width := sample.width_m
	if not _finite_vector3(forward) or not _finite_vector3(right) \
			or not _finite_vector3(up) or not is_finite(rear_station) \
			or not is_finite(width) or width <= 0.0 \
			or forward.length_squared() < 0.5 or right.length_squared() < 0.5 \
			or up.length_squared() < 0.5:
		return {"error": "the open-grid approach frame is invalid"}
	var half_width := width * 0.5
	var front_left := sample.position - right * half_width
	var front_right := sample.position + right * half_width
	var rear_left := front_left - forward * (sample.station_s - rear_station)
	var rear_right := front_right - forward * (sample.station_s - rear_station)
	var vertices := PackedVector3Array([rear_left, rear_right, front_left, front_right])
	var builder := CourseGeneratorMesh.Builder.new()
	var surface := builder.add_surface("road")
	var normals := PackedVector3Array([up, up, up, up])
	var uvs := PackedVector2Array([
		Vector2(0.0, rear_station), Vector2(1.0, rear_station),
		Vector2(0.0, sample.station_s), Vector2(1.0, sample.station_s),
	])
	for index in range(4):
		builder.add_vertex(vertices[index], normals[index], uvs[index], surface)
	builder.add_quad(0, 1, 3, 2, up)
	var mesh := builder.build()
	if mesh == null or mesh.triangle_count != 2 or not _finite_aabb(mesh.bounds):
		return {"error": "the open-grid approach mesh is degenerate"}
	var descriptor := {
		"kind": OPEN_GRID_MESH_ID,
		"mesh_id": OPEN_GRID_MESH_ID,
		"sample_position": sample.position,
		"forward": forward,
		"right": right,
		"up": up,
		"width_m": width,
		"seam_station_s": sample.station_s,
		"rear_station_s": rear_station,
		"vertex_count": 4,
		"triangle_count": 2,
	}
	return {"mesh": mesh, "descriptor": descriptor}


# --- Scene assembly ----------------------------------------------------------


## Internal mutable assembly state. It writes nodes, markers, collision
## ownership and bounds, and refuses on a nonfinite derived bound or a missing
## required collision owner.
class _SceneBuilder extends RefCounted:
	var ok := true
	var code := CourseSceneBaker.Refusal.NONE
	var error := ""
	var diagnostic: Dictionary = {}
	var nodes: Array[CourseSceneBaker.SceneNode] = []
	var collision: Dictionary = {}
	var markers: Dictionary = {}
	var bounds := AABB()
	var _bounds_min := Vector3.ZERO
	var _bounds_max := Vector3.ZERO
	var _bounds_has := false
	var _names := {}
	var _owners: Array[String] = []
	var _nodes_by_owner: Dictionary = {}
	var meshes: Dictionary = {}

	func build(
		p_table: RoadTransportFrame.FrameTable,
		p_strip_bake: CourseSceneBaker.RoadStripBaker.Bake,
		p_progress: CourseSceneBaker.CourseProgress.Progress,
		p_elements: Dictionary,
		p_open_grid: Dictionary,
		p_required_owners: Array
	) -> void:
		_owners = []
		for owner in p_required_owners:
			_owners.append(str(owner))

		# The route frame positions seed the bounds so they always contain the
		# course centreline, even before any derived geometry is added.
		for index in range(p_table.frame_count):
			_expand_point(p_table.frame(index)["position"])

		_add_group(CourseSceneBaker.ROOT_NODE_NAME, "")
		_add_road_nodes(p_strip_bake)
		if not p_open_grid.is_empty():
			_add_open_grid_node(p_open_grid)
		_add_element_nodes(p_elements)
		_add_progress_markers(p_progress)

		if not _bounds_has:
			_fail(
				CourseSceneBaker.Refusal.NONFINITE_DERIVED_STATE,
				"the scene bounds are empty",
				{}
			)
			return
		var bounds := AABB(_bounds_min, _bounds_max - _bounds_min)
		if not CourseSceneBaker._finite_aabb(bounds):
			_fail(
				CourseSceneBaker.Refusal.NONFINITE_DERIVED_STATE,
				"the scene bounds are nonfinite",
				{"bounds": CourseSceneBaker.bounds_to_dictionary(bounds)}
			)
			return
		self.bounds = bounds

		_nodes_by_owner = {}
		for owner in CourseSceneBaker.COLLISION_OWNER_KEYS:
			_nodes_by_owner[owner] = []
		for node in nodes:
			var owner := str(node.collision.get("owner", ""))
			if not owner.is_empty():
				if not _nodes_by_owner.has(owner):
					_nodes_by_owner[owner] = []
				(_nodes_by_owner[owner] as Array).append(node.name)
		for owner in _owners:
			if not _nodes_by_owner.has(owner) or (_nodes_by_owner[owner] as Array).is_empty():
				_fail(
					CourseSceneBaker.Refusal.MISSING_COLLISION_OWNER,
					"required collision owner '%s' has no owning node" % owner,
					{"owner": owner, "owners_present": _nodes_by_owner.keys().duplicate()}
				)
				return
		var present_owners: Array[String] = []
		for owner in CourseSceneBaker.COLLISION_OWNER_KEYS:
			if not (_nodes_by_owner[owner] as Array).is_empty():
				present_owners.append(owner)
		collision = {
			"owners": present_owners,
			"required_owners": _owners.duplicate(),
			"nodes_by_owner": _nodes_by_owner.duplicate(true),
			"policy": CourseSceneBaker.COLLISION_POLICY if p_open_grid.is_empty() else CourseSceneBaker.OPEN_GRID_COLLISION_POLICY,
		}

	func _fail(p_code: int, p_error: String, p_diagnostic: Dictionary) -> void:
		ok = false
		code = p_code
		error = p_error
		diagnostic = p_diagnostic.duplicate(true)

	func _add_group(p_name: String, p_parent: String) -> void:
		_register_node(
			CourseSceneBaker.SceneNode.make(
				p_name,
				p_parent,
				"group",
				Transform3D(),
				{},
				{},
				[],
				{},
				[],
				{}
			)
		)

	func _register_node(p_node: CourseSceneBaker.SceneNode) -> void:
		if _names.has(p_node.name):
			_fail(
				CourseSceneBaker.Refusal.DEGENERATE_GEOMETRY,
				"duplicate scene node name '%s'" % p_node.name,
				{"node": p_node.name}
			)
			return
		_names[p_node.name] = true
		nodes.append(p_node)

	func _add_road_nodes(p_strip_bake: CourseSceneBaker.RoadStripBaker.Bake) -> void:
		_add_group(CourseSceneBaker.ROAD_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)
		var chunks: Array = p_strip_bake.chunks
		for chunk_index in range(chunks.size()):
			var chunk: CourseSceneBaker.RoadStripBaker.Chunk = chunks[chunk_index]
			var mesh_aabb := chunk.mesh.get_aabb()
			if not CourseSceneBaker._aabb_is_empty(mesh_aabb):
				_expand_aabb(mesh_aabb)
			var section_ids: Array[String] = []
			var surface_ids: Array[String] = []
			for segment in chunk.segments():
				var section_id := str(segment["section_id"])
				var surface_id := str(segment["surface_id"])
				if not section_ids.has(section_id):
					section_ids.append(section_id)
				if not surface_ids.has(surface_id):
					surface_ids.append(surface_id)
			_register_node(
				CourseSceneBaker.SceneNode.make(
					"%s/Chunk_%03d" % [CourseSceneBaker.ROAD_GROUP_NAME, chunk_index],
					CourseSceneBaker.ROAD_GROUP_NAME,
					"mesh",
					Transform3D(),
					{"kind": "strip_chunk", "chunk_index": chunk_index},
					{},
					[],
					{
						"owner": CourseSceneBaker.COLLISION_OWNER_ROAD,
						"shape_ref": {
							"kind": "strip_chunk_shape",
							"chunk_index": chunk_index,
						},
						"shape_kind": "concave_polygon",
					},
					surface_ids,
					{
						"chunk_index": chunk_index,
						"first_frame_index": chunk.first_frame_index,
						"last_frame_index": chunk.last_frame_index,
						"s_start": chunk.s_start,
						"s_end": chunk.s_end,
						"vertex_count": chunk.vertex_count(),
						"triangle_count": chunk.triangle_count(),
						"collision_triangle_count": chunk.collision_triangle_count(),
						"section_ids": section_ids,
						"surface_ids": surface_ids,
					}
				)
			)

	func _add_open_grid_node(p_open_grid: Dictionary) -> void:
		var mesh: CourseGeneratorMesh = p_open_grid["mesh"]
		meshes[CourseSceneBaker.OPEN_GRID_MESH_ID] = mesh
		# A flat road has a zero-thickness AABB, so expand its vertices directly.
		for vertex in mesh.vertices():
			_expand_point(vertex)
		_register_node(
			CourseSceneBaker.SceneNode.make(
				CourseSceneBaker.OPEN_GRID_NODE_NAME,
				CourseSceneBaker.ROAD_GROUP_NAME,
				"mesh",
				Transform3D(),
				{"kind": CourseSceneBaker.OPEN_GRID_MESH_ID, "mesh_id": CourseSceneBaker.OPEN_GRID_MESH_ID},
				{"lod_count": 1},
				[],
				{
					"owner": CourseSceneBaker.COLLISION_OWNER_ROAD,
					"shape_ref": {"kind": "scene_shape", "shape_id": CourseSceneBaker.OPEN_GRID_MESH_ID},
					"shape_kind": "concave_polygon",
				},
				["road"],
				{"open_grid_approach": p_open_grid["descriptor"].duplicate(true)}
			)
		)

	func _add_element_nodes(p_elements: Dictionary) -> void:
		_add_group(CourseSceneBaker.SHOULDER_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)
		_add_group(CourseSceneBaker.TERRAIN_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)
		_add_group(CourseSceneBaker.TUNNEL_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)
		_add_group(CourseSceneBaker.BARRIER_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)
		_add_group(CourseSceneBaker.BRIDGE_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)
		_add_group(CourseSceneBaker.SCENERY_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)

		var shoulder: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_SHOULDER]
		_add_element_node(
			"%s/Ribbon" % CourseSceneBaker.SHOULDER_GROUP_NAME,
			CourseSceneBaker.SHOULDER_GROUP_NAME,
			{"kind": "scene_element", "element_key": CourseSceneBaker.ELEMENT_KEY_SHOULDER},
			shoulder,
			{
				"owner": CourseSceneBaker.COLLISION_OWNER_SHOULDER,
				"shape_ref": {"kind": "scene_shape", "shape_id": CourseSceneBaker.ELEMENT_KEY_SHOULDER},
				"shape_kind": "concave_polygon",
			}
		)

		var terrain: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_TERRAIN]
		_add_element_node(
			"%s/Ribbon" % CourseSceneBaker.TERRAIN_GROUP_NAME,
			CourseSceneBaker.TERRAIN_GROUP_NAME,
			{"kind": "generator_element", "generator": "terrain", "element_key": CourseSceneBaker.ELEMENT_KEY_TERRAIN},
			terrain,
			{
				"owner": CourseSceneBaker.COLLISION_OWNER_TERRAIN,
				"shape_ref": {"kind": "scene_shape", "shape_id": CourseSceneBaker.ELEMENT_KEY_TERRAIN},
				"shape_kind": "concave_polygon",
			}
		)

		var tunnel: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_TUNNEL]
		if tunnel != null:
			_add_element_node(
				"%s/Shell" % CourseSceneBaker.TUNNEL_GROUP_NAME,
				CourseSceneBaker.TUNNEL_GROUP_NAME,
				{"kind": "generator_element", "generator": "tunnel", "element_key": CourseSceneBaker.ELEMENT_KEY_TUNNEL},
				tunnel,
				{}
			)

		var barrier_wall: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_BARRIER_WALL]
		_add_element_node(
			"%s/Wall" % CourseSceneBaker.BARRIER_GROUP_NAME,
			CourseSceneBaker.BARRIER_GROUP_NAME,
			{"kind": "generator_element", "generator": "barrier", "element_key": CourseSceneBaker.ELEMENT_KEY_BARRIER_WALL},
			barrier_wall,
			{
				"owner": CourseSceneBaker.COLLISION_OWNER_BARRIER,
				"shape_ref": {"kind": "scene_shape", "shape_id": CourseSceneBaker.ELEMENT_KEY_BARRIER_WALL},
				"shape_kind": "concave_polygon",
			}
		)
		var barrier_posts: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_BARRIER_POSTS]
		_add_element_node(
			"%s/Posts" % CourseSceneBaker.BARRIER_GROUP_NAME,
			CourseSceneBaker.BARRIER_GROUP_NAME,
			{"kind": "generator_element", "generator": "barrier", "element_key": CourseSceneBaker.ELEMENT_KEY_BARRIER_POSTS},
			barrier_posts,
			{
				"owner": CourseSceneBaker.COLLISION_OWNER_BARRIER,
				"shape_ref": {
					"kind": "generator_element_instances",
					"generator": "barrier",
					"element_key": CourseSceneBaker.ELEMENT_KEY_BARRIER_POSTS,
					"lod_level": 0,
				},
				"shape_kind": "instanced_concave_polygon",
			}
		)

		var deck: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_BRIDGE_DECK]
		if deck != null:
			_add_element_node(
				"%s/Deck" % CourseSceneBaker.BRIDGE_GROUP_NAME,
				CourseSceneBaker.BRIDGE_GROUP_NAME,
				{"kind": "generator_element", "generator": "bridge", "element_key": CourseSceneBaker.ELEMENT_KEY_BRIDGE_DECK},
				deck,
				{}
			)
		var piers: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_BRIDGE_PIERS]
		if piers != null:
			_add_element_node(
				"%s/Piers" % CourseSceneBaker.BRIDGE_GROUP_NAME,
				CourseSceneBaker.BRIDGE_GROUP_NAME,
				{"kind": "generator_element", "generator": "bridge", "element_key": CourseSceneBaker.ELEMENT_KEY_BRIDGE_PIERS},
				piers,
				{}
			)

		var tree: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_TREE]
		if tree != null:
			_add_element_node(
				"%s/Trees" % CourseSceneBaker.SCENERY_GROUP_NAME,
				CourseSceneBaker.SCENERY_GROUP_NAME,
				{"kind": "generator_element", "generator": "tree", "element_key": CourseSceneBaker.ELEMENT_KEY_TREE},
				tree,
				{}
			)
		var cliff: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_CLIFF]
		if cliff != null:
			_add_element_node(
				"%s/Cliffs" % CourseSceneBaker.SCENERY_GROUP_NAME,
				CourseSceneBaker.SCENERY_GROUP_NAME,
				{"kind": "generator_element", "generator": "cliff", "element_key": CourseSceneBaker.ELEMENT_KEY_CLIFF},
				cliff,
				{}
			)
		var sign: CourseSceneBaker.CourseGeneratorElement = p_elements[CourseSceneBaker.ELEMENT_KEY_SIGN]
		if sign != null:
			_add_element_node(
				"%s/Signs" % CourseSceneBaker.SCENERY_GROUP_NAME,
				CourseSceneBaker.SCENERY_GROUP_NAME,
				{"kind": "generator_element", "generator": "sign", "element_key": CourseSceneBaker.ELEMENT_KEY_SIGN},
				sign,
				{}
			)

	func _add_element_node(
		p_name: String,
		p_parent: String,
		p_mesh_ref: Dictionary,
		p_element: CourseSceneBaker.CourseGeneratorElement,
		p_collision: Dictionary
	) -> void:
		if p_element == null:
			return
		var lod := CourseSceneBaker._lod_summary(p_element)
		var instances: Array[Dictionary] = []
		for index in range(p_element.instance_count):
			var instance: Dictionary = p_element.instance(index)
			instances.append({
				"transform": instance["transform"],
				"variation": int(instance["variation"]),
			})
		var surface_ids: Array[String] = []
		if not p_element.surface_id.is_empty():
			surface_ids.append(p_element.surface_id)
		var lod_summaries: Array = []
		for level in range(p_element.lod_count):
			var mesh: CourseSceneBaker.CourseGeneratorMesh = p_element.lod(level)
			for name in mesh.surface_names:
				if not surface_ids.has(name):
					surface_ids.append(name)
			lod_summaries.append(
				{
					"level": level,
					"name": lod["lod_names"][level],
					"vertex_count": mesh.vertex_count,
					"triangle_count": mesh.triangle_count,
					"surface_names": mesh.surface_names,
				}
			)
		var metadata := {
			"element_key": p_element.key,
			"surface_id": p_element.surface_id,
			"lod_count": p_element.lod_count,
			"lod_names": p_element.lod_names,
			"instance_count": p_element.instance_count,
			"element_digest": CourseSceneBaker.element_digest(p_element),
			"lod_summaries": lod_summaries,
			"bounds": CourseSceneBaker.bounds_to_dictionary(p_element.bounds_for_lod(0)),
		}
		var bounds := p_element.bounds_for_lod(0)
		if not CourseSceneBaker._aabb_is_empty(bounds):
			_expand_aabb(bounds)
		_register_node(
			CourseSceneBaker.SceneNode.make(
				p_name,
				p_parent,
				"mesh",
				Transform3D(),
				p_mesh_ref,
				lod,
				instances,
				p_collision,
				surface_ids,
				metadata
			)
		)

	func _add_progress_markers(p_progress: CourseSceneBaker.CourseProgress.Progress) -> void:
		_add_group(CourseSceneBaker.GRID_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)
		_add_group(CourseSceneBaker.GATE_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)
		_add_group(CourseSceneBaker.ANCHOR_GROUP_NAME, CourseSceneBaker.ROOT_NODE_NAME)

		var grid_slots: Array = []
		var grid: CourseSceneBaker.CourseProgress.StartGrid = p_progress.start_grid
		for index in range(grid.slot_count):
			var slot: CourseSceneBaker.CourseProgress.GridSlot = grid.slots[index]
			var transform := CourseSceneBaker._pose_transform(slot.position, slot.forward, slot.right, slot.up)
			_expand_point(slot.position)
			_register_node(
				CourseSceneBaker.SceneNode.make(
					"%s/Slot_%02d" % [CourseSceneBaker.GRID_GROUP_NAME, index],
					CourseSceneBaker.GRID_GROUP_NAME,
					"marker",
					transform,
					{},
					{},
					[],
					{},
					[],
					{
						"marker_kind": "grid_slot",
						"slot_index": slot.slot_index,
						"row": slot.row,
						"column": slot.column,
						"station_s": slot.station_s,
						"lateral_m": slot.lateral_m,
						"edge_clearance_m": slot.edge_clearance_m,
						"participant_order": grid.participant_order,
					}
				)
			)
			grid_slots.append(
				{
					"marker_kind": "grid_slot",
					"slot_index": slot.slot_index,
					"row": slot.row,
					"column": slot.column,
					"station_s": slot.station_s,
					"lateral_m": slot.lateral_m,
					"edge_clearance_m": slot.edge_clearance_m,
					"position": CourseSceneBaker._vector_to_array(slot.position),
					"forward": CourseSceneBaker._vector_to_array(slot.forward),
					"right": CourseSceneBaker._vector_to_array(slot.right),
					"up": CourseSceneBaker._vector_to_array(slot.up),
				}
			)

		var gate_dicts: Array = []
		for index in range(p_progress.gate_count):
			var gate: CourseSceneBaker.CourseProgress.Gate = p_progress.gates[index]
			var transform := CourseSceneBaker._pose_transform(gate.position, gate.forward, gate.right, gate.up)
			_expand_point(gate.position)
			_register_node(
				CourseSceneBaker.SceneNode.make(
					"%s/Gate_%03d" % [CourseSceneBaker.GATE_GROUP_NAME, index],
					CourseSceneBaker.GATE_GROUP_NAME,
					"marker",
					transform,
					{},
					{},
					[],
					{},
					[],
					{
						"marker_kind": "gate",
						"gate_index": gate.gate_index,
						"gate_id": gate.gate_id,
						"station_s": gate.station_s,
						"role": gate.role,
						"source": gate.source,
						"seam": gate.seam,
					}
				)
			)
			gate_dicts.append(
				{
					"marker_kind": "gate",
					"gate_index": gate.gate_index,
					"gate_id": gate.gate_id,
					"station_s": gate.station_s,
					"progress_m": gate.progress_m,
					"role": gate.role,
					"source": gate.source,
					"seam": gate.seam,
					"position": CourseSceneBaker._vector_to_array(gate.position),
					"forward": CourseSceneBaker._vector_to_array(gate.forward),
					"right": CourseSceneBaker._vector_to_array(gate.right),
					"up": CourseSceneBaker._vector_to_array(gate.up),
				}
			)

		var anchor_dicts: Array = []
		for index in range(p_progress.reset_anchor_count):
			var anchor: CourseSceneBaker.CourseProgress.ResetAnchor = p_progress.reset_anchors[index]
			var transform := CourseSceneBaker._pose_transform(
				anchor.position, anchor.forward, anchor.right, anchor.up
			)
			_expand_point(anchor.position)
			_register_node(
				CourseSceneBaker.SceneNode.make(
					"%s/Anchor_%03d" % [CourseSceneBaker.ANCHOR_GROUP_NAME, index],
					CourseSceneBaker.ANCHOR_GROUP_NAME,
					"marker",
					transform,
					{},
					{},
					[],
					{},
					[],
					{
						"marker_kind": "reset_anchor",
						"anchor_index": anchor.anchor_index,
						"anchor_id": anchor.anchor_id,
						"station_s": anchor.station_s,
						"lateral_m": anchor.lateral_m,
						"edge_clearance_m": anchor.edge_clearance_m,
						"recovery_direction": anchor.recovery_direction,
					}
				)
			)
			anchor_dicts.append(
				{
					"marker_kind": "reset_anchor",
					"anchor_index": anchor.anchor_index,
					"anchor_id": anchor.anchor_id,
					"station_s": anchor.station_s,
					"lateral_m": anchor.lateral_m,
					"edge_clearance_m": anchor.edge_clearance_m,
					"recovery_direction": anchor.recovery_direction,
					"position": CourseSceneBaker._vector_to_array(anchor.position),
					"forward": CourseSceneBaker._vector_to_array(anchor.forward),
					"right": CourseSceneBaker._vector_to_array(anchor.right),
					"up": CourseSceneBaker._vector_to_array(anchor.up),
				}
			)

		var sector_dicts: Array = []
		for index in range(p_progress.sector_count):
			var sector: CourseSceneBaker.CourseProgress.Sector = p_progress.sectors[index]
			sector_dicts.append(sector.to_dictionary())

		markers = {
			"start_grid": {
				"slot_count": grid.slot_count,
				"columns": grid.columns,
				"rows": grid.rows,
				"column_spacing_m": grid.column_spacing_m,
				"row_spacing_m": grid.row_spacing_m,
				"grid_line_station_s": grid.grid_line_station_s,
				"participant_order": grid.participant_order.duplicate(),
				"grid_rule_revision": grid.grid_rule_revision,
				"slots": grid_slots,
			},
			"gates": gate_dicts,
			"reset_anchors": anchor_dicts,
			"sectors": sector_dicts,
			"counts": {
				"grid_slots": grid.slot_count,
				"gates": p_progress.gate_count,
				"reset_anchors": p_progress.reset_anchor_count,
				"sectors": p_progress.sector_count,
			},
		}

	func _expand_point(p_point: Vector3) -> void:
		if not CourseSceneBaker._finite_vector3(p_point):
			return
		if not _bounds_has:
			_bounds_min = p_point
			_bounds_max = p_point
			_bounds_has = true
			return
		_bounds_min = _bounds_min.min(p_point)
		_bounds_max = _bounds_max.max(p_point)

	func _expand_aabb(p_bounds: AABB) -> void:
		if CourseSceneBaker._aabb_is_empty(p_bounds):
			return
		_expand_point(p_bounds.position)
		_expand_point(p_bounds.position + p_bounds.size)


# --- Element summaries and serialization -------------------------------------


static func _lod_summary(p_element: CourseGeneratorElement) -> Dictionary:
	return {
		"lod_count": p_element.lod_count,
		"lod_names": p_element.lod_names,
		"lod_switch_distances": p_element.lod_switch_distances,
		"max_draw_distance_m": p_element.max_draw_distance_m,
	}


## Compact deterministic summary of a generator element: LOD metadata, exact
## instance transforms, per-LOD counts and a content digest. The element's
## mesh data stays referenced by the `SceneDescription.elements` dictionary;
## the summary is what the scene digest covers.
static func element_summary(p_element: CourseGeneratorElement) -> Dictionary:
	var lods: Array = []
	for level in range(p_element.lod_count):
		var mesh: CourseGeneratorMesh = p_element.lod(level)
		lods.append(
			{
				"level": level,
				"vertex_count": mesh.vertex_count,
				"triangle_count": mesh.triangle_count,
				"surface_names": mesh.surface_names,
				"bounds": bounds_to_dictionary(mesh.bounds),
			}
		)
	var instances: Array = []
	for index in range(p_element.instance_count):
		var instance: Dictionary = p_element.instance(index)
		instances.append(
			{
				"transform": transform_to_dictionary(instance["transform"]),
				"variation": int(instance["variation"]),
			}
		)
	return {
		"key": p_element.key,
		"surface_id": p_element.surface_id,
		"lod_count": p_element.lod_count,
		"lod_names": p_element.lod_names,
		"lod_switch_distances": p_element.lod_switch_distances,
		"max_draw_distance_m": p_element.max_draw_distance_m,
		"instance_count": p_element.instance_count,
		"lods": lods,
		"instances": instances,
		"bounds": bounds_to_dictionary(p_element.bounds_for_lod(0)),
		"digest": element_digest(p_element),
	}


## SHA-256 over every road strip chunk's mesh vertices and indices. The strip
## bake is referenced rather than regenerated, so this gives the scene digest
## direct coverage of the road geometry itself.
static func strip_digest(p_strip_bake: RoadStripBaker.Bake) -> String:
	var text := ""
	for chunk in p_strip_bake.chunks:
		text += "chunk:%d:v:%d:t:%d\n" % [
			chunk.chunk_index,
			chunk.vertex_count(),
			chunk.triangle_count(),
		]
		var arrays: Array = chunk.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for index in range(vertices.size()):
			text += "%.9f,%.9f,%.9f\n" % [
				vertices[index].x,
				vertices[index].y,
				vertices[index].z,
			]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for index in range(indices.size()):
			text += "%d," % indices[index]
		text += "\n"
	return sha256_hex(text)


## SHA-256 over the element's mesh vertices, triangles, surface names and
## instance transforms. It is a pure function of the committed generator
## output, so the scene digest changes when any referenced geometry changes.
static func element_digest(p_element: CourseGeneratorElement) -> String:
	var text := ""
	text += "key:%s\n" % p_element.key
	text += "surface:%s\n" % p_element.surface_id
	for level in range(p_element.lod_count):
		var mesh: CourseGeneratorMesh = p_element.lod(level)
		text += "lod:%d:v:%d:t:%d\n" % [level, mesh.vertex_count, mesh.triangle_count]
		var surface_names := ""
		for name in mesh.surface_names:
			surface_names += str(name) + ","
		text += "surfaces:%s\n" % surface_names
		for index in range(mesh.vertex_count):
			var vertex := mesh.vertex(index)
			text += "%.9f,%.9f,%.9f\n" % [vertex.x, vertex.y, vertex.z]
		for index in range(mesh.triangle_count):
			text += "%d,%d,%d\n" % [
				mesh.index(index * 3),
				mesh.index(index * 3 + 1),
				mesh.index(index * 3 + 2),
			]
	for index in range(p_element.instance_count):
		var instance: Dictionary = p_element.instance(index)
		var transform: Transform3D = instance["transform"]
		var basis := transform.basis
		text += "i:%.9f,%.9f,%.9f,%.9f,%.9f,%.9f,%.9f,%.9f,%.9f,%.9f,%.9f,%.9f,%d\n" % [
			basis.x.x, basis.x.y, basis.x.z,
			basis.y.x, basis.y.y, basis.y.z,
			basis.z.x, basis.z.y, basis.z.z,
			transform.origin.x, transform.origin.y, transform.origin.z,
			int(instance["variation"]),
		]
	return sha256_hex(text)


static func transform_to_dictionary(p_transform: Transform3D) -> Dictionary:
	var basis := p_transform.basis
	return {
		"basis": [
			[basis.x.x, basis.x.y, basis.x.z],
			[basis.y.x, basis.y.y, basis.y.z],
			[basis.z.x, basis.z.y, basis.z.z],
		],
		"origin": [
			p_transform.origin.x,
			p_transform.origin.y,
			p_transform.origin.z,
		],
	}


static func bounds_to_dictionary(p_bounds: AABB) -> Dictionary:
	return {
		"position": [
			p_bounds.position.x,
			p_bounds.position.y,
			p_bounds.position.z,
		],
		"size": [p_bounds.size.x, p_bounds.size.y, p_bounds.size.z],
	}


static func sha256_hex(p_text: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(p_text.to_utf8_buffer())
	return context.finish().hex_encode()


static func _vector_to_array(p_vector: Vector3) -> Array:
	return [p_vector.x, p_vector.y, p_vector.z]


static func _pose_transform(
	p_position: Vector3, p_forward: Vector3, p_right: Vector3, p_up: Vector3
) -> Transform3D:
	return Transform3D(Basis(p_right, p_up, -p_forward), p_position)


static func _shape_from_mesh(
	p_mesh: CourseGeneratorMesh
) -> ConcavePolygonShape3D:
	var faces := PackedVector3Array()
	for triangle in range(p_mesh.triangle_count):
		faces.append(p_mesh.vertex(p_mesh.index(triangle * 3)))
		faces.append(p_mesh.vertex(p_mesh.index(triangle * 3 + 1)))
		faces.append(p_mesh.vertex(p_mesh.index(triangle * 3 + 2)))
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	return shape


# --- Small utilities ---------------------------------------------------------


static func _read_positive_finite(p_value: Variant, p_label: String) -> Dictionary:
	if not _is_number(p_value):
		return _refuse(
			Refusal.BAD_OPTIONS,
			"%s must be a positive finite number" % p_label,
			{"received": str(p_value)}
		)
	var value := float(p_value)
	if not is_finite(value) or value <= 0.0:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"%s must be a positive finite number" % p_label,
			{"received": value}
		)
	return {"ok": true, "value": value}


static func _read_nonnegative_finite(p_value: Variant, p_label: String) -> Dictionary:
	if not _is_number(p_value):
		return _refuse(
			Refusal.BAD_OPTIONS,
			"%s must be a non-negative finite number" % p_label,
			{"received": str(p_value)}
		)
	var value := float(p_value)
	if not is_finite(value) or value < 0.0:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"%s must be a non-negative finite number" % p_label,
			{"received": value}
		)
	return {"ok": true, "value": value}


static func _is_number(p_value: Variant) -> bool:
	return typeof(p_value) == TYPE_FLOAT or typeof(p_value) == TYPE_INT


static func _finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)


static func _finite_aabb(p_bounds: AABB) -> bool:
	return (
		_finite_vector3(p_bounds.position)
		and _finite_vector3(p_bounds.size)
	)


static func _aabb_is_empty(p_bounds: AABB) -> bool:
	return p_bounds.size.x <= 0.0 or p_bounds.size.y <= 0.0 or p_bounds.size.z <= 0.0


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"scene": null,
	}
