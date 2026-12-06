extends SceneTree
## ci-timeout: 300
## LOD switching for course scenery and authored landmark cull distances, and
## bridge pier batching in the MultiMesh path.
##
## Headless, so nothing is rendered. The checks read the visibility-range
## properties written on every render node and evaluate them with a model of
## Godot's instant-switch hysteresis (fade disabled: a hidden node uses the
## margins inverted). docs/evidence/lod-visibility-20261206.md has the windowed
## GL Compatibility evidence. Pass `-- inject-failure` to prove a failing
## check exits nonzero.

const CourseInstance := preload("res://src/course/course_scene_instance.gd")
const CourseBaker := preload("res://src/course/course_scene_baker.gd")
const CourseLook := preload("res://src/course/course_look.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")

const CATALOG_PATH := "res://content/courses/catalog.json"
const SCENERY_DIR := "res://content/courses/scenery/"
## Courses whose scenery is instantiated in both modes. Landmarks are checked
## on every catalogued course that has a scenery recipe.
const SCENE_COURSES: Array[String] = ["course.riviera_run", "course.canyon_voltage"]
const RACE_SAMPLE_SPACING_M := 8.0
## The band rule exposed by CourseSceneInstance and the values it must give
## for the shared generator default (120 m switch, 400 m cull).
const BANDS_METHOD := "lod_bands"
const APPLY_METHOD := "apply_lod_band"
const DEFAULT_SWITCHES: Array[float] = [120.0, 400.0]
## Off-grid sweep steps, so no sample lands exactly on a boundary.
const SWEEP_STEP_M := 0.3713
const SWEEP_OFFSET_M := 0.0517
const MIN_CHECKS := 400
## Elements that hold up another one. Bridge piers carry the deck, so they must
## draw wherever it draws; barrier posts do not carry the wall.
const HOLDS_UP := {"bridge_piers": "bridge_deck"}
## Builds one merged cell mesh; called dynamically like the band rule.
const MERGED_METHOD := "_merged_cell_mesh"

## Untyped handle so the band rule is called dynamically and a source without
## it fails checks instead of failing to parse.
var _instance_script: Script = load("res://src/course/course_scene_instance.gd")
var _checks := 0
var _failures: Array[String] = []
var _inject_failure := false
var _landmarks_authored := 0
var _landmarks_built := 0


func _initialize() -> void:
	_inject_failure = OS.get_cmdline_user_args().has("inject-failure")
	_run.call_deferred()


func _run() -> void:
	_check_band_rule()
	_check_merged_winding()
	for course_id in SCENE_COURSES:
		var scene: Variant = _bake(course_id)
		_check(scene != null, "%s bakes" % course_id)
		if scene == null:
			continue
		_check_scene(course_id, scene, false)
		_check_scene(course_id, scene, true)
		if course_id == "course.riviera_run":
			_check_look_carry(scene)
			_check_distance_disagreement_refused(scene)
	_check_landmarks()
	_check_landmark_refusals()
	if _inject_failure:
		_check(false, "deliberate failure probe")
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	# Repeated per-group failures are reported once with their count.
	var counts := {}
	for failure in _failures:
		counts[failure] = int(counts.get(failure, 0)) + 1
	var distinct: Array[String] = []
	for failure in counts:
		distinct.append(failure if int(counts[failure]) == 1 else "%s (x%d)" % [failure, counts[failure]])
	print("COURSE_LOD_VISIBILITY ", JSON.stringify({
		"pass": passed, "checks": _checks, "failed": _failures.size(),
		"landmarks_authored": _landmarks_authored, "landmarks_built": _landmarks_built,
		"failures": distinct.slice(0, 120),
	}))
	quit(0 if passed else 1)


# --- Band rule ----------------------------------------------------------------


func _check_band_rule() -> void:
	var available := _has_static(CourseInstance, BANDS_METHOD) and _has_static(CourseInstance, APPLY_METHOD)
	_check(available, "CourseSceneInstance exposes lod_bands() and apply_lod_band()")
	if not available:
		return
	var planned: Dictionary = _bands(DEFAULT_SWITCHES)
	_check(bool(planned.get("ok", false)), "default generator distances give bands")
	var bands: Array = planned.get("bands", [])
	_check(bands.size() == 2, "one band per LOD level")
	if bands.size() == 2:
		_check(float(bands[0]["begin_m"]) == 0.0 and float(bands[0]["end_m"]) == 120.0, "LOD 0 covers [0, 120)")
		_check(float(bands[1]["begin_m"]) == 120.0 and float(bands[1]["end_m"]) == 400.0, "LOD 1 covers [120, 400)")
	_check_bands_shape(bands, DEFAULT_SWITCHES, "default")
	var landmark_like: Array[float] = [180.0, 600.0, 2400.0]
	var three: Dictionary = _bands(landmark_like)
	_check(bool(three.get("ok", false)), "three-level landmark distances give bands")
	_check_bands_shape(three.get("bands", []), landmark_like, "landmark")
	var close: Array[float] = [100.0, 104.0, 110.0]
	var tight: Dictionary = _bands(close)
	_check(bool(tight.get("ok", false)), "closely spaced distances give bands")
	_check_bands_shape(tight.get("bands", []), close, "tight")
	for bad in [[], [0.0], [120.0, 120.0], [400.0, 120.0], [NAN], [INF, 500.0], ["120"], [-5.0, 10.0], [120, null]]:
		var refused: Dictionary = _bands(bad)
		_check(not bool(refused.get("ok", true)) and (refused.get("bands", [0]) as Array).is_empty()
			and not str(refused.get("error", "")).is_empty(), "bad LOD distances refused: %s" % str(bad))


## Contiguous, non-overlapping bands that cover [0, last distance], with equal
## margins on both sides of each shared boundary and a nonempty interior.
func _check_bands_shape(p_bands: Array, p_distances: Array, p_label: String) -> void:
	_check(p_bands.size() == p_distances.size(), "%s: band count" % p_label)
	if p_bands.size() != p_distances.size() or p_bands.is_empty():
		return
	_check(float(p_bands[0]["begin_m"]) == 0.0 and float(p_bands[0]["begin_margin_m"]) == 0.0, "%s: first band starts at the camera" % p_label)
	_check(float(p_bands[-1]["end_m"]) == float(p_distances[-1]), "%s: last band ends at the cull distance" % p_label)
	for index in p_bands.size():
		var band: Dictionary = p_bands[index]
		_check(int(band["level"]) == index, "%s: band %d level" % [p_label, index])
		_check(float(band["end_m"]) == float(p_distances[index]), "%s: band %d ends at its switch distance" % [p_label, index])
		_check(float(band["begin_m"]) + float(band["begin_margin_m"]) < float(band["end_m"]) - float(band["end_margin_m"]),
			"%s: band %d interior survives hysteresis" % [p_label, index])
		_check(float(band["end_margin_m"]) > 0.0, "%s: band %d has hysteresis" % [p_label, index])
		if index + 1 < p_bands.size():
			var next: Dictionary = p_bands[index + 1]
			_check(float(next["begin_m"]) == float(band["end_m"]), "%s: bands %d/%d share a boundary" % [p_label, index, index + 1])
			_check(float(next["begin_margin_m"]) == float(band["end_margin_m"]), "%s: boundary %d margins match" % [p_label, index])
	# Apply the bands to real nodes exactly as the instantiator does, then
	# sweep and teleport the camera with the engine's visibility model.
	var holder := Node3D.new()
	var chain: Array[GeometryInstance3D] = []
	for band in p_bands:
		var group := Node3D.new()
		group.name = "LOD_%d" % int(band["level"])
		var geometry := MeshInstance3D.new()
		geometry.name = "Probe"
		group.add_child(geometry)
		holder.add_child(group)
		chain.append(geometry)
	for index in chain.size():
		var next := NodePath() if index + 1 == chain.size() else NodePath("../../LOD_%d/Probe" % (index + 1))
		_instance_script.call(APPLY_METHOD, chain[index], p_bands[index], next)
	_check_chain(chain, "%s bands" % p_label)
	holder.free()


# --- Instantiated scenery ------------------------------------------------------


func _check_scene(p_course_id: String, p_scene: CourseBaker.SceneDescription, p_multimesh: bool) -> void:
	var mode := "multimesh" if p_multimesh else "individual"
	var label := "%s/%s" % [p_course_id, mode]
	var built: Dictionary = CourseInstance.instantiate_with_scenery_multimeshes(p_scene) if p_multimesh \
		else CourseInstance.instantiate(p_scene)
	_check(bool(built["ok"]), "%s instantiates: %s" % [label, str(built.get("error", ""))])
	if not bool(built["ok"]):
		return
	var root: Node3D = built["root"]
	var nodes := _described(root)
	var banded_keys: Array[String] = []
	var unbanded_keys: Array[String] = []
	for described in p_scene.nodes:
		if described.node_kind != "mesh" or not p_scene.elements.has(str(described.mesh_ref.get("element_key", ""))):
			continue
		var element: CourseBaker.CourseGeneratorElement = p_scene.elements[str(described.mesh_ref["element_key"])]
		var node: Node3D = nodes.get(described.name)
		_check(node != null, "%s: node %s exists" % [label, described.name])
		if node == null:
			continue
		var key := str(described.mesh_ref["element_key"])
		var held: String = HOLDS_UP.get(key, "")
		var expect_banded := _compact(element) and (held.is_empty() or not p_scene.elements.has(held) or _compact(p_scene.elements[held]))
		(banded_keys if expect_banded else unbanded_keys).append(key)
		if expect_banded:
			_check_banded(label, described, element, node)
		else:
			_check_unbanded(label, described, element, node)
	_check(banded_keys.has("tree"), "%s: repeated trees use distance bands" % label)
	_check(unbanded_keys.has("terrain"), "%s: course-spanning terrain keeps LOD 0 unbanded" % label)
	_check(banded_keys.has("barrier_posts"), "%s: barrier posts are expected to keep their distance band" % label)
	_check(unbanded_keys.has("bridge_piers"), "%s: bridge piers are expected unbanded under the course-spanning deck" % label)
	var deck: Node3D = nodes.get("Bridge/Deck")
	var piers: Node3D = nodes.get("Bridge/Piers")
	_check(deck != null and piers != null, "%s: the course has a bridge deck and piers" % label)
	if deck != null and piers != null:
		_check(_reach(piers) >= _reach(deck), "%s: bridge piers draw wherever the deck draws (piers %.0f m, deck %.0f m)" % [label, _reach(piers), _reach(deck)])
	if piers != null:
		_check_pier_render_nodes(label, p_scene, piers, p_multimesh, built["summary"])
	var report: Variant = built["summary"].get("lod_visibility")
	_check(report is Dictionary, "%s: summary reports LOD visibility" % label)
	if report is Dictionary:
		var reported_banded: Array[String] = []
		for record in (report as Dictionary).get("elements", []):
			if bool(record.get("banded", false)):
				reported_banded.append(str(record["element_key"]))
		reported_banded.sort()
		banded_keys.sort()
		_check(reported_banded == banded_keys, "%s: reported banded elements match the tree" % label)
	root.free()


## An element is compact when each instance's bounding radius over all LOD
## meshes is at most half its first switch distance. It is distance-banded when
## it is compact and does not hold up an element that is not (`HOLDS_UP`).
func _compact(p_element: CourseBaker.CourseGeneratorElement) -> bool:
	var reference := _reference_aabb(p_element)
	var limit := 0.5 * float(p_element.lod_switch_distances[0])
	for index in p_element.instance_count:
		var transform: Transform3D = p_element.instance(index)["transform"]
		if (transform * reference).size.length() * 0.5 > limit:
			return false
	return true


## Farthest camera distance at which any shown render node of a described node
## can draw: INF for a node with no far limit and no handover. A nearer level
## that hands over is covered by its next level's limit.
func _reach(p_node: Node3D) -> float:
	var reach := 0.0
	for child in p_node.find_children("*", "GeometryInstance3D", true, false):
		var geometry := child as GeometryInstance3D
		if not _shown(geometry):
			continue
		if geometry.visibility_range_end == 0.0:
			if geometry.visibility_parent.is_empty():
				return INF
			continue
		reach = maxf(reach, geometry.visibility_range_end + geometry.visibility_range_end_margin)
	return reach


func _reference_aabb(p_element: CourseBaker.CourseGeneratorElement) -> AABB:
	var reference: AABB = p_element.lod(0).bounds
	for level in range(1, p_element.lod_count):
		reference = reference.merge(p_element.lod(level).bounds)
	return reference


func _check_banded(p_label: String, p_described: CourseBaker.SceneNode, p_element: CourseBaker.CourseGeneratorElement, p_node: Node3D) -> void:
	var name := "%s %s" % [p_label, p_described.name]
	# Effective bands follow from the descriptor alone; margins come from the
	# band rule, so a source without it still reports which levels draw.
	var switches := p_element.lod_switch_distances
	var margins_known := _has_static(CourseInstance, BANDS_METHOD)
	var planned: Array = _bands(switches)["bands"] if margins_known else []
	var last := p_element.lod_count - 1
	# Group render nodes by instance index (individual) or cell (MultiMesh).
	var groups := {}
	for level in p_element.lod_count:
		var lod := p_node.get_node_or_null("LOD_%d" % level) as Node3D
		_check(lod != null and lod.visible, "%s: LOD %d group is visible so its band can draw" % [name, level])
		if lod == null:
			continue
		var begin := 0.0 if level == 0 else switches[level - 1]
		var render_count := 0
		var near_ok := true
		var far_ok := true
		var margin_ok := true
		var parent_ok := true
		for child in lod.get_children():
			var geometry := child as GeometryInstance3D
			if geometry == null:
				continue
			render_count += 1
			near_ok = near_ok and geometry.visible and geometry.visibility_range_begin == begin
			if level == last:
				# The last level owns the cull distance.
				far_ok = far_ok and geometry.visibility_range_end == switches[level] and geometry.visibility_parent.is_empty()
			else:
				# Nearer levels hand over through the next level of the same
				# instance or cell.
				var next := geometry.get_node_or_null(geometry.visibility_parent) as GeometryInstance3D
				parent_ok = parent_ok and next != null and next.get_parent().name == "LOD_%d" % (level + 1) \
					and next.name == geometry.name and geometry.visibility_range_end == 0.0
			if margins_known:
				var band: Dictionary = planned[level]
				margin_ok = margin_ok and geometry.visibility_range_begin_margin == float(band["begin_margin_m"]) \
					and geometry.visibility_range_end_margin == (float(band["end_margin_m"]) if level == last else 0.0) \
					and geometry.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			else:
				margin_ok = false
			# Spatial cells (MultiMesh or merged mesh) group by cell.
			var key: Variant = geometry.get_meta(&"course_scenery_cell") if geometry.has_meta(&"course_scenery_cell") \
				else geometry.get_meta(&"course_instance_index", -1)
			if not groups.has(key):
				groups[key] = []
			groups[key].append(geometry)
		_check(render_count > 0, "%s: LOD %d has render nodes" % [name, level])
		_check(near_ok, "%s: LOD %d render nodes start at %.1f m" % [name, level, begin])
		if level == last:
			_check(far_ok, "%s: LOD %d render nodes cull at %.1f m" % [name, level, switches[level]])
		else:
			_check(parent_ok, "%s: LOD %d render nodes hand over to the same instance at LOD %d" % [name, level, level + 1])
		_check(margin_ok, "%s: LOD %d render nodes use the band rule's hysteresis without fade" % [name, level])
	var complete := not groups.is_empty()
	var swept := 0
	for key in groups:
		var chain: Array[GeometryInstance3D] = []
		chain.assign(groups[key])
		complete = complete and chain.size() == p_element.lod_count
		# Model a bounded sample; every group has the same layout.
		if swept < 12 and chain.size() == p_element.lod_count:
			_check_chain(chain, "%s sampled groups" % name)
			swept += 1
	_check(complete, "%s: every instance/cell has one node per LOD" % name)


func _check_unbanded(p_label: String, p_described: CourseBaker.SceneNode, p_element: CourseBaker.CourseGeneratorElement, p_node: Node3D) -> void:
	var name := "%s %s" % [p_label, p_described.name]
	for level in p_element.lod_count:
		var lod := p_node.get_node_or_null("LOD_%d" % level) as Node3D
		_check(lod != null and lod.visible == (level == 0), "%s: only LOD 0 of a course-spanning element draws" % name)
		if lod == null:
			continue
		var unranged := true
		for child in lod.get_children():
			var geometry := child as GeometryInstance3D
			if geometry != null:
				unranged = unranged and geometry.visibility_range_begin == 0.0 and geometry.visibility_range_end == 0.0
		_check(unranged, "%s: LOD %d has no distance band (centre distance is meaningless)" % [name, level])


## Bridge piers stay unbanded while the deck they hold up is course-spanning.
## In the MultiMesh path (RaceWorld's) they are batched by the deterministic
## spatial cells trees and posts use, one merged mesh per cell with no
## distance range. Each cell's bounds hold every vertex of its piers, so
## culling a cell against the camera frustum never drops a visible pier. The
## merged normals follow each pier's inverse transpose, as a MeshInstance3D
## draws them; a MultiMesh would apply the pier's vertically scaled basis to
## the averaged corner normals and light the piers differently. The
## individual-instance path keeps one MeshInstance3D per pier.
func _check_pier_render_nodes(p_label: String, p_scene: CourseBaker.SceneDescription, p_piers: Node3D,
		p_multimesh: bool, p_summary: Dictionary) -> void:
	var name := "%s Bridge/Piers" % p_label
	var described: CourseBaker.SceneNode = null
	for node in p_scene.nodes:
		if node.name == "Bridge/Piers":
			described = node
	var element: CourseBaker.CourseGeneratorElement = p_scene.elements.get("bridge_piers")
	_check(described != null and element != null and element.lod_count == 1
		and described.instances.size() == element.instance_count and element.instance_count > 1,
		"%s: one-level repeated pier element is described" % name)
	if described == null or element == null or element.lod_count != 1:
		return
	var lod := p_piers.get_node_or_null("LOD_0") as Node3D
	_check(lod != null and _shown(lod), "%s: LOD 0 group is shown" % name)
	if lod == null:
		return
	var per_pier := 0
	var cells: Array[MeshInstance3D] = []
	for child in lod.get_children():
		if child is MeshInstance3D and child.has_meta(&"course_scenery_cell"):
			cells.append(child)
		elif child is MeshInstance3D:
			per_pier += 1
	var multimeshes := p_piers.find_children("*", "MultiMeshInstance3D", true, false).size()
	if not p_multimesh:
		_check(cells.is_empty() and multimeshes == 0 and per_pier == element.instance_count,
			"%s: individual mode keeps one MeshInstance3D per pier" % name)
		return
	_check(per_pier == 0 and multimeshes == 0 and not cells.is_empty() and cells.size() < element.instance_count,
		"%s: piers are batched into merged cell meshes (%d cells, %d per-pier nodes, %d MultiMeshes, %d piers)"
		% [name, cells.size(), per_pier, multimeshes, element.instance_count])
	var cell_size := float(CourseInstance.SCENERY_CELL_SIZE_M)
	var source := element.lod(0)
	var source_vertices := source.vertices()
	var source_normals := source.normals()
	var source_indices := source.indices()
	var seen := {}
	var keys: Array[String] = []
	var assigned := not cells.is_empty()
	var unculled := not cells.is_empty()
	var contained := not cells.is_empty()
	var placed := not cells.is_empty()
	var lit := not cells.is_empty()
	for cell in cells:
		var key: Variant = cell.get_meta(&"course_scenery_cell", null)
		var indices: Array = cell.get_meta(&"course_instance_indices", [])
		var retained: Array = cell.get_meta(&"course_instance_transforms", [])
		var bounds := cell.custom_aabb
		keys.append("%d,%d,%d" % [key.x, key.y, key.z] if key is Vector3i else "")
		unculled = unculled and cell.visible and cell.visibility_range_begin == 0.0 and cell.visibility_range_end == 0.0 \
			and cell.visibility_range_begin_margin == 0.0 and cell.visibility_range_end_margin == 0.0 \
			and cell.visibility_parent.is_empty()
		var arrays: Array = cell.mesh.surface_get_arrays(0) if cell.mesh != null and cell.mesh.get_surface_count() == 1 else []
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] if not arrays.is_empty() else PackedVector3Array()
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if not arrays.is_empty() else PackedVector3Array()
		var triangles: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if not arrays.is_empty() else PackedInt32Array()
		placed = placed and cell.transform == Transform3D() and retained.size() == indices.size() \
			and vertices.size() == indices.size() * source_vertices.size() \
			and normals.size() == vertices.size() and triangles.size() == indices.size() * source_indices.size()
		# A cell is culled as one unit by this box, so it must be set and hold
		# every pier vertex.
		contained = contained and bounds.size.x > 0.0 and bounds.size.y > 0.0 and bounds.size.z > 0.0
		for local in indices.size():
			var index := int(indices[local])
			var expected: Transform3D = element.instance(index)["transform"]
			seen[index] = int(seen.get(index, 0)) + 1
			var origin := expected.origin
			assigned = assigned and key == Vector3i(floori(origin.x / cell_size), floori(origin.y / cell_size), floori(origin.z / cell_size)) \
				and (local == 0 or index > int(indices[local - 1]))
			placed = placed and local < retained.size() and (retained[local] as Transform3D).is_equal_approx(expected)
			var normal_basis := expected.basis.inverse().transposed()
			var offset := local * source_vertices.size()
			for vertex_index in source_vertices.size():
				var world := expected * source_vertices[vertex_index]
				contained = contained and bounds.grow(1.0e-3).has_point(world)
				if offset + vertex_index < vertices.size():
					placed = placed and vertices[offset + vertex_index].distance_to(world) <= 1.0e-3
					lit = lit and normals[offset + vertex_index].distance_to((normal_basis * source_normals[vertex_index]).normalized()) <= 2.0e-3
			for corner in source_indices.size():
				if local * source_indices.size() + corner < triangles.size():
					placed = placed and triangles[local * source_indices.size() + corner] == offset + source_indices[corner]
	var once := seen.size() == element.instance_count
	for index in seen:
		once = once and int(seen[index]) == 1
	_check(once, "%s: every pier is in exactly one cell" % name)
	var sorted_keys := keys.duplicate()
	sorted_keys.sort()
	_check(assigned and keys == sorted_keys and not keys.has(""),
		"%s: cells follow the floor(origin / %.0f m) rule in sorted order, piers in descriptor order" % [name, cell_size])
	_check(unculled, "%s: pier cells have no distance range or visibility parent" % name)
	_check(placed, "%s: each cell mesh is its piers' mesh placed by their descriptor transforms, winding kept" % name)
	_check(lit, "%s: cell normals follow each pier's inverse transpose, as a MeshInstance3D draws them" % name)
	_check(contained, "%s: every cell's bounds contain every vertex of its piers" % name)
	var reported := 0
	var reported_unbanded := true
	var report: Dictionary = p_summary.get("scenery_multimeshes", {})
	for group in report.get("merged_groups", []):
		if str(group.get("description_name", "")) == "Bridge/Piers":
			reported += int(group.get("count", 0))
			reported_unbanded = reported_unbanded and (group.get("visibility_band", {"x": 0}) as Dictionary).is_empty()
	for group in report.get("groups", []):
		reported_unbanded = reported_unbanded and str(group.get("description_name", "")) != "Bridge/Piers"
	_check(reported == element.instance_count and reported_unbanded,
		"%s: summary reports every pier once in an unbanded merged cell (%d of %d)" % [name, reported, element.instance_count])


## The merged cell mesh keeps each triangle facing the way its normals point,
## also under a mirroring transform (Godot flips a mirrored MeshInstance3D's
## winding; a merged mesh must reverse its triangles instead).
func _check_merged_winding() -> void:
	var available := _has_static(CourseInstance, MERGED_METHOD)
	_check(available, "CourseSceneInstance exposes %s()" % MERGED_METHOD)
	if not available:
		return
	var box := BoxMesh.new()
	var source: Array = box.get_mesh_arrays()
	var transforms: Array[Transform3D] = [
		Transform3D(Basis.from_scale(Vector3(1.0, 30.0, 1.0)).rotated(Vector3.UP, 0.7), Vector3(10.0, -4.0, 3.0)),
		Transform3D(Basis.from_scale(Vector3(-1.0, 2.0, 1.0)), Vector3(-5.0, 0.0, 0.0)),
	]
	var mesh: ArrayMesh = _instance_script.call(MERGED_METHOD, source, transforms)
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var triangles: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var source_vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var source_normals: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
	var source_triangles: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	var agrees := triangles.size() == source_triangles.size() * transforms.size() and vertices.size() == source_vertices.size() * transforms.size()
	for copy in transforms.size():
		for corner in range(0, source_triangles.size(), 3):
			if not agrees:
				break
			var a := source_triangles[corner]
			var b := source_triangles[corner + 1]
			var c := source_triangles[corner + 2]
			var before := (source_vertices[b] - source_vertices[a]).cross(source_vertices[c] - source_vertices[a]).dot(source_normals[a])
			var t := copy * source_triangles.size() + corner
			var p := vertices[triangles[t]]
			var after := (vertices[triangles[t + 1]] - p).cross(vertices[triangles[t + 2]] - p).dot(normals[triangles[t]])
			agrees = agrees and signf(before) == signf(after) and before != 0.0
	_check(agrees, "merged cell triangles face their normals, also under a mirroring transform")


## Reads one instance's render nodes (ordered by level) into the visibility
## model and checks continuous sweeps out and back, and camera cuts from every
## sampled previous distance: at most one level ever draws, exactly one draws
## inside the cull distance, and none beyond it.
func _check_chain(p_chain: Array[GeometryInstance3D], p_label: String) -> void:
	var nodes: Array = []
	var cull := 0.0
	var cull_margin := 0.0
	for geometry in p_chain:
		var parent := -1
		if not geometry.visibility_parent.is_empty():
			parent = p_chain.find(geometry.get_node_or_null(geometry.visibility_parent))
		var node := {"begin": geometry.visibility_range_begin, "end": geometry.visibility_range_end,
			"begin_margin": geometry.visibility_range_begin_margin, "end_margin": geometry.visibility_range_end_margin,
			"shown": _shown(geometry), "parent": parent, "named_parent": not geometry.visibility_parent.is_empty()}
		nodes.append(node)
		if bool(node["shown"]) and float(node["end"]) >= cull:
			cull = float(node["end"])
			cull_margin = float(node["end_margin"])
	if cull <= 0.0:
		_check(false, "%s: no cull distance" % p_label)
		return
	var broken_parent := false
	for node in nodes:
		broken_parent = broken_parent or (bool(node["named_parent"]) and int(node["parent"]) < 0)
	_check(not broken_parent, "%s: every visibility parent resolves" % p_label)
	var limit := cull + cull_margin + 10.0
	var overlap := false
	var gap := false
	var beyond := false
	var states := _fresh(nodes.size())
	for direction in [1, -1]:
		var steps := int(limit / SWEEP_STEP_M)
		for step in steps + 1:
			var distance := SWEEP_OFFSET_M + float(step) * SWEEP_STEP_M if direction == 1 \
				else limit - SWEEP_OFFSET_M - float(step) * SWEEP_STEP_M
			var drawn := _evaluate(nodes, states, distance)
			overlap = overlap or drawn > 1
			gap = gap or (distance < cull - cull_margin and drawn != 1)
			beyond = beyond or (distance > cull + cull_margin and drawn != 0)
	_check(not overlap, "%s: never two levels at once" % p_label)
	_check(not gap, "%s: exactly one level inside the cull distance" % p_label)
	_check(not beyond, "%s: nothing drawn beyond the cull distance" % p_label)
	var cut_overlap := false
	var cut_gap := false
	var samples := 48
	for from_index in samples + 1:
		var from := limit * float(from_index) / float(samples) + SWEEP_OFFSET_M
		for to_index in samples + 1:
			var to := limit * float(to_index) / float(samples) + 2.0 * SWEEP_OFFSET_M
			var cut := _fresh(nodes.size())
			if from_index < samples:
				_evaluate(nodes, cut, from)
			var drawn := _evaluate(nodes, cut, to)
			cut_overlap = cut_overlap or drawn > 1
			cut_gap = cut_gap or (to < cull - cull_margin and drawn != 1)
	_check(not cut_overlap, "%s: a camera cut never draws two levels" % p_label)
	_check(not cut_gap, "%s: a camera cut (or first frame) inside the cull distance draws one level" % p_label)


func _fresh(p_count: int) -> Array:
	var states: Array = []
	for _index in p_count:
		states.append({"in_view": false, "flag": "far"})
	return states


## Mirrors RendererSceneCull::_visibility_cull and _visibility_range_check
## with fade disabled, for one viewport. A windowed probe matched this model on
## the first frame after each camera cut once the cut reset the camera's
## physics interpolation. A node whose visibility parent is not
## hidden for being too close is hidden without updating its own state. A zero
## begin or end disables that side; margins invert while a node is hidden.
## Parents have higher indices, so they are evaluated first. Returns the
## number of levels drawn.
func _evaluate(p_nodes: Array, p_states: Array, p_distance: float) -> int:
	var drawn := 0
	for index in range(p_nodes.size() - 1, -1, -1):
		var node: Dictionary = p_nodes[index]
		var state: Dictionary = p_states[index]
		var parent := int(node["parent"])
		if parent >= 0 and str(p_states[parent]["flag"]) != "close":
			state["flag"] = "far"
			continue
		var begin_offset := -float(node["begin_margin"])
		var end_offset := float(node["end_margin"])
		if not bool(state["in_view"]):
			begin_offset = -begin_offset
			end_offset = -end_offset
		if float(node["end"]) > 0.0 and p_distance > float(node["end"]) + end_offset:
			state["in_view"] = false
			state["flag"] = "far"
		elif float(node["begin"]) > 0.0 and p_distance < float(node["begin"]) + begin_offset:
			state["in_view"] = false
			state["flag"] = "close"
		else:
			state["in_view"] = true
			state["flag"] = "visible"
		if str(state["flag"]) == "visible" and bool(node["shown"]):
			drawn += 1
	return drawn


## `visible` on the node and every ancestor; the detached tree is not in a
## SceneTree, so `is_visible_in_tree()` cannot be used.
func _shown(p_node: Node) -> bool:
	var node := p_node
	while node != null:
		if node is Node3D and not (node as Node3D).visible:
			return false
		node = node.get_parent()
	return true


# --- Look material and colour carry --------------------------------------------


## The MultiMesh path must carry the look's element material and per-vertex
## colours for every LOD now that LOD 1 draws.
func _check_look_carry(p_scene: CourseBaker.SceneDescription) -> void:
	var loaded := CourseLook.load_look(p_scene.course_id)
	_check(bool(loaded["ok"]), "look loads for colour carry")
	if not bool(loaded["ok"]):
		return
	var bound := CourseLook.bind(loaded["look"], p_scene)
	_check(bool(bound["ok"]), "look binds for colour carry")
	var built := CourseInstance.instantiate_with_scenery_multimeshes(p_scene, loaded["look"])
	_check(bool(built["ok"]), "looked MultiMesh build succeeds")
	if not bool(built["ok"]) or not bool(bound["ok"]):
		return
	var binding: CourseLook.Binding = bound["binding"]
	var cells := 0
	var carried := true
	var materials := {}
	for node in (built["root"] as Node).find_children("*", "MultiMeshInstance3D", true, false):
		var multi := node as MultiMeshInstance3D
		var described := str(multi.get_parent().get_parent().get_meta(&"course_description_name", ""))
		var key := ""
		for scene_node in p_scene.nodes:
			if scene_node.name == described:
				key = str(scene_node.mesh_ref.get("element_key", ""))
		var level := int(multi.get_meta(&"course_lod_level", -1))
		var arrays: Array = multi.multimesh.mesh.surface_get_arrays(0)
		var colors: Variant = arrays[Mesh.ARRAY_COLOR]
		carried = carried and multi.material_override != null \
			and (multi.material_override as BaseMaterial3D).vertex_color_use_as_albedo \
			and colors is PackedColorArray and colors == binding.vertex_colors(key, level) \
			and not multi.multimesh.use_colors
		if not materials.has(key):
			materials[key] = multi.material_override
		carried = carried and materials[key] == multi.material_override
		cells += 1
	_check(cells > 0, "looked build has MultiMesh cells")
	_check_merged_look_carry(p_scene, built["root"], binding)
	_check(carried, "every MultiMesh cell carries the element material and its LOD's vertex colours")
	(built["root"] as Node).free()


## Merged pier cells carry the pier material (one shared material with the
## look binding's settings; the build binds its own copy) and, per pier, the
## look's vertex colours.
func _check_merged_look_carry(p_scene: CourseBaker.SceneDescription, p_root: Node, p_binding: CourseLook.Binding) -> void:
	var colors := p_binding.vertex_colors("bridge_piers", 0)
	var bound := p_binding.element_material("bridge_piers") as BaseMaterial3D
	var cells := 0
	var colored := not colors.is_empty()
	var materials := {}
	var same_settings := bound != null
	for node in p_root.find_children("SceneryCell_*", "MeshInstance3D", true, false):
		var cell := node as MeshInstance3D
		if str(cell.get_parent().get_parent().get_meta(&"course_description_name", "")) != "Bridge/Piers":
			continue
		var count := (cell.get_meta(&"course_instance_indices", []) as Array).size()
		var expected := PackedColorArray()
		for _copy in count:
			expected.append_array(colors)
		var actual: Variant = cell.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		colored = colored and actual is PackedColorArray and actual == expected
		var material := cell.material_override as BaseMaterial3D
		materials[material] = true
		same_settings = same_settings and material != null and bound != null \
			and material.get_class() == bound.get_class() and material.vertex_color_use_as_albedo and bound.vertex_color_use_as_albedo \
			and material.albedo_color == bound.albedo_color and material.roughness == bound.roughness
		cells += 1
	_check(cells > 0 and colored, "%s: merged pier cells carry every pier's look colours (%d cells)" % [p_scene.course_id, cells])
	_check(cells > 0 and materials.size() == 1 and same_settings, "%s: merged pier cells share the look's pier material" % p_scene.course_id)


func _check_distance_disagreement_refused(p_scene: CourseBaker.SceneDescription) -> void:
	var nodes: Array[CourseBaker.SceneNode] = []
	var changed := false
	for described in p_scene.nodes:
		if described.name == "Scenery/Trees":
			var lod: Dictionary = described.lod.duplicate(true)
			lod["lod_switch_distances"] = [100.0, 400.0]
			described = CourseBaker.SceneNode.make(described.name, described.parent, described.node_kind,
				described.transform, described.mesh_ref, lod, described.instances, described.collision,
				described.surface_ids, described.metadata)
			changed = true
		nodes.append(described)
	_check(changed, "Riviera has a tree node to disagree with")
	var dictionary := p_scene.to_dictionary()
	var mismatched := CourseBaker.SceneDescription.make(p_scene.course_id, p_scene.revision, p_scene.closed,
		p_scene.source, nodes, dictionary["collision"], p_scene.markers, p_scene.bounds, p_scene.elements,
		p_scene.shapes, p_scene.strip_bake, p_scene.progress, p_scene.generator_results, dictionary["policies"])
	for multimesh in [false, true]:
		var refused: Dictionary = CourseInstance.instantiate_with_scenery_multimeshes(mismatched) if multimesh \
			else CourseInstance.instantiate(mismatched)
		_check(not bool(refused["ok"]) and str(refused["code_name"]) == "bad_mesh_reference" and refused["root"] == null,
			"description LOD distances that disagree with the element are refused (multimesh=%s)" % str(multimesh))
		if bool(refused["ok"]):
			(refused["root"] as Node).free()


# --- Landmarks ------------------------------------------------------------------


func _check_landmarks() -> void:
	var courses := 0
	for entry in _catalog():
		var course_id := str(entry["course_id"])
		var path := SCENERY_DIR + course_id.trim_prefix("course.") + ".json"
		if not FileAccess.file_exists(path):
			continue
		var document: Variant = _road_document(entry)
		_check(document != null, "%s road parses" % course_id)
		if document == null:
			continue
		var text := FileAccess.get_file_as_string(path)
		var authored := {}
		for record in (Scenery.parse_json(text)["recipe"].to_dictionary() as Dictionary)["landmarks"]:
			authored[str(record["landmark_id"])] = record["lod_distances_m"]
		_landmarks_authored += authored.size()
		var built := Landmarks.build_for_course(text, document)
		_check(bool(built["ok"]), "%s landmarks build: %s" % [course_id, str(built.get("error", ""))])
		if not bool(built["ok"]) or built["root"] == null:
			continue
		courses += 1
		var root: Node3D = built["root"]
		var records: Array = built["summary"]["landmarks"]
		_check(not records.is_empty(), "%s has built landmarks" % course_id)
		# Every authored landmark is built, in recipe order; none is skipped
		# for want of geometry, so every one of them gets its cull distance.
		var built_ids: Array = records.map(func(record: Dictionary) -> String: return str(record["landmark_id"]))
		_landmarks_built += built_ids.size()
		_check(built_ids == authored.keys(), "%s builds every authored landmark: built %s, authored %s"
			% [course_id, str(built_ids), str(authored.keys())])
		for record in records:
			var id := str(record["landmark_id"])
			var distances: Array = authored.get(id, [])
			_check(distances.size() == 3, "%s: authored distances found" % id)
			if distances.size() != 3:
				continue
			_check(record.get("lod_distances_m", []) == distances, "%s: summary records the authored LOD distances" % id)
			var cull := float(distances[2])
			var expected_margin := -1.0
			if _has_static(CourseInstance, BANDS_METHOD):
				var planned: Dictionary = _bands(distances)
				if bool(planned["ok"]):
					expected_margin = float(planned["bands"][-1]["end_margin_m"])
			var geometry_nodes: Array = []
			var group := root.get_node_or_null(id.replace(".", "_"))
			_check(group != null, "%s: landmark node exists" % id)
			if group != null:
				geometry_nodes.append_array(group.find_children("*", "GeometryInstance3D", true, false))
			if str(record["kind"]) == "cable_car_line":
				for child in root.get_children():
					if child != group and child.has_meta(&"travel_half_span_m"):
						geometry_nodes.append_array(child.find_children("*", "GeometryInstance3D", true, false))
			var applied := not geometry_nodes.is_empty()
			for node in geometry_nodes:
				var geometry := node as GeometryInstance3D
				applied = applied and geometry.visibility_range_begin == 0.0 \
					and geometry.visibility_range_end == cull \
					and geometry.visibility_range_end_margin == expected_margin \
					and geometry.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			_check(applied, "%s: every landmark mesh culls at its authored %.0f m" % [id, cull])
			var band: Variant = record.get("visibility_range")
			_check(band is Dictionary and float(band.get("end_m", -1.0)) == cull and float(band.get("begin_m", -1.0)) == 0.0,
				"%s: summary records the applied cull band" % id)
		root.free()
	_check(courses >= 5, "landmarks checked on at least five courses (%d)" % courses)
	_check(_landmarks_authored > 0 and _landmarks_built == _landmarks_authored,
		"all authored landmarks are built (%d authored, %d built)" % [_landmarks_authored, _landmarks_built])


## Hand-edited resolutions bypass the recipe parser; the builder must refuse
## them rather than drop or invent a cull distance.
func _check_landmark_refusals() -> void:
	var entry := _catalog_entry("course.riviera_run")
	var document: Variant = _road_document(entry)
	var text := FileAccess.get_file_as_string(SCENERY_DIR + "riviera_run.json")
	var parsed := Scenery.parse_json(text)
	_check(document != null and bool(parsed["ok"]), "Riviera recipe parses for refusal probes")
	if document == null or not bool(parsed["ok"]):
		return
	var sampled := Sampler.build_uniform_table(document, Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
	var frames := Frames.build_closed_frame_table(sampled["table"])
	var recipe: Dictionary = parsed["recipe"].to_dictionary()
	for bad in [[600.0, 180.0, 2400.0], [180.0, 600.0], [180.0, 600.0, INF], [0.0, 600.0, 2400.0]]:
		var resolved := Scenery.resolve(parsed["recipe"], document, sampled["table"])
		_check(bool(resolved["ok"]), "Riviera resolves for refusal probe")
		if not bool(resolved["ok"]):
			continue
		var original: Scenery.Resolution = resolved["resolution"]
		var data := original.to_dictionary()
		for landmark in data["landmarks"]:
			landmark["lod_distances_m"] = bad
		var resolution := Scenery.Resolution.make(data, original.canonical_sha256)
		var built := Landmarks.build(resolution, frames["frame_table"], recipe["landmarks"], recipe["spectacles"])
		_check(not bool(built["ok"]) and built["root"] == null and str(built.get("error", "")).contains("LOD"),
			"landmark with LOD distances %s is refused" % str(bad))
		if bool(built["ok"]) and built["root"] != null:
			(built["root"] as Node).free()
	var reversed := text.replace("[180.0, 600.0, 2400.0]", "[600.0, 180.0, 2400.0]")
	_check(reversed != text, "refusal probe edits the authored marina distances")
	var refused := Landmarks.build_for_course(reversed, document)
	_check(not bool(refused["ok"]) and refused["root"] == null, "recipe with decreasing LOD distances is refused")


# --- Helpers --------------------------------------------------------------------


func _bake(p_course_id: String) -> Variant:
	var entry := _catalog_entry(p_course_id)
	var document: Variant = _road_document(entry)
	if document == null:
		return null
	var sampled := Sampler.build_uniform_table(document, RACE_SAMPLE_SPACING_M)
	if not bool(sampled["ok"]):
		return null
	var frames := Frames.build_closed_frame_table(sampled["table"])
	if not bool(frames["ok"]):
		return null
	var table: Frames.FrameTable = frames["frame_table"]
	# RaceWorld's gate stations: every 80 m, clear of the grid approach.
	var stations: Array[float] = [0.0]
	var station := 80.0
	var total := float(table.total_length_m)
	while station < total - 80.0:
		stations.append(station)
		station += 80.0
	if total - stations[-1] > 100.0:
		stations.append((stations[-1] + total) * 0.5)
	stations.append(total)
	var baked := CourseBaker.bake(table, {"progress": {CourseProgress.OPTION_GATE_STATIONS_M: stations}})
	return baked["scene"] if bool(baked["ok"]) else null


func _catalog() -> Array:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	return (parsed as Dictionary).get("entries", []) if parsed is Dictionary else []


func _catalog_entry(p_course_id: String) -> Dictionary:
	for entry in _catalog():
		if str(entry.get("course_id", "")) == p_course_id:
			return entry
	return {}


func _road_document(p_entry: Dictionary) -> Variant:
	if p_entry.is_empty():
		return null
	var parsed := RoadSource.parse_json(FileAccess.get_file_as_string("res://" + str(p_entry["source_path"])))
	return parsed["document"] if bool(parsed["ok"]) else null


func _described(p_root: Node) -> Dictionary:
	var out := {}
	if p_root.has_meta(&"course_description_name"):
		out[str(p_root.get_meta(&"course_description_name"))] = p_root
	for child in p_root.get_children():
		out.merge(_described(child))
	return out


func _bands(p_distances: Array) -> Dictionary:
	return _instance_script.call(BANDS_METHOD, p_distances)


func _has_static(p_script: Script, p_method: String) -> bool:
	for method in p_script.get_script_method_list():
		if str(method["name"]) == p_method:
			return true
	return false


func _check(p_condition: bool, p_message: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_message)
