class_name CourseSpectacleView
extends Node3D

## Per-world visuals of one course's authored spectacles, posed only from the
## shared CourseSpectacleState. Each course has one subclass, built by
## CourseSpectacleViews; RaceWorld knows only this interface.
##
## One view per race world. RaceWorld calls `present()` once per committed
## tick and once per rendered frame; every split-screen viewport renders the
## same nodes, so all cameras see the same event. Visual only: no collision,
## physics, audio, input or road ownership, nothing reads a camera, and
## nothing flows back into the simulation. Meshes are built once; presenting
## only moves cached instances.
##
## Engine physics interpolation is off for the view and for every landmark
## node it drives (`_drive`). The view interpolates itself: its per-frame
## `present(p_offset_s)` already poses the frame between the last two
## committed ticks, like RaceWorld's car poses and the camera rigs (which turn
## it off for the same reason). Left inherited from the project setting, the
## engine would interpolate those per-frame poses a second time, and a
## MultiMesh written from `_process` (Riviera's flags) makes Godot report
## "MultiMesh interpolation is being triggered from outside physics process".

const Scenery := preload("res://src/course/course_scenery_source.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")

## Landmark group meta naming its falling water sheets (see `_build_flow`).
const WATER_SHEETS_META := &"water_sheets"
## Water flow: foam streaks per sheet column and their length as a fraction
## of the sheet height; splash puffs per sheet at its foot.
const FLOW_STREAK_ROWS := 3
const FLOW_STREAK_LENGTH := 0.28
const FLOW_SPLASHES := 3
const FOAM := Color("#eef8fb")

var _state: CourseSpectacleState = null
var _driven: Array[Node3D] = []
var _flow: MultiMeshInstance3D = null
var _flow_sheets: Array[Dictionary] = []
var _flow_index := -1
var _flow_cycles := 1.0


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


## Resolves subject indexes once and poses the view at the current tick.
## Subclasses resolve their own subjects in `_bind_subjects`.
func bind(p_state: CourseSpectacleState) -> Dictionary:
	if p_state == null:
		return {"ok": false, "error": "missing spectacle state"}
	var bound := _bind_subjects(p_state)
	if not bool(bound.get("ok", false)):
		return {"ok": false, "error": str(bound.get("error", "bind failed"))}
	_state = p_state
	present(0.0)
	return {"ok": true, "error": ""}


## Poses every visual from the shared state. `p_offset_s` (zero or up to one
## tick negative) interpolates inside the last committed tick; it is the same
## for every camera because this runs once per world.
func present(_p_offset_s: float = 0.0) -> void:
	pass


## The landmark nodes this view poses besides its own children, for tests.
func driven_nodes() -> Array[Node3D]:
	return _driven.duplicate()


## The water flow streaks, or null on a course without falling water.
func flow_node() -> MultiMeshInstance3D:
	return _flow


func _bind_subjects(_p_state: CourseSpectacleState) -> Dictionary:
	return {"ok": true, "error": ""}


## Takes over posing a node the landmark builder made (cable cars, rotors).
func _drive(p_node: Node3D) -> void:
	p_node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_driven.append(p_node)


## Base position and uniform scale (x, y, z, scale) of every baked tree, from
## the CourseSceneBaker scene RaceWorld instantiates.
static func tree_obstacles(p_scene: CourseSceneBaker.SceneDescription) -> Array[Vector4]:
	var out: Array[Vector4] = []
	if p_scene == null:
		return out
	var element: CourseGeneratorElement = p_scene.elements.get(CourseSceneBaker.ELEMENT_KEY_TREE)
	if element == null:
		return out
	for instance: Dictionary in element.instances:
		var transform: Transform3D = instance["transform"]
		out.append(Vector4(transform.origin.x, transform.origin.y, transform.origin.z, transform.basis.get_scale().x))
	return out


## Pose sample at a station: position, horizontal forward and horizontal left.
static func frame_at(p_frames: Frames.FrameTable, p_station_s: float) -> Dictionary:
	var spacing := p_frames.sample_spacing_m
	var index := clampi(int(floor(p_station_s / spacing)), 0, p_frames.frame_count - 2)
	var a := p_frames.frame(index)
	var b := p_frames.frame(index + 1)
	var t := clampf((p_station_s - float(a["s"])) / (float(b["s"]) - float(a["s"])), 0.0, 1.0)
	var forward: Vector3 = (a["forward"] as Vector3).lerp(b["forward"], t)
	var flat := Vector3(forward.x, 0.0, forward.z).normalized()
	return {
		"position": (a["position"] as Vector3).lerp(b["position"], t),
		"forward": flat,
		"left": Vector3.UP.cross(flat),
		"width_m": lerpf(float(a["width_m"]), float(b["width_m"]), t),
	}


## Checks a resolution and frame table for this course and returns the
## resolution as a dictionary, or an error.
static func _course_input(p_course_id: String, p_resolution: Variant, p_frames: Variant) -> Dictionary:
	if not p_resolution is Scenery.Resolution:
		return {"ok": false, "error": "expected CourseScenerySource.Resolution"}
	if not p_frames is Frames.FrameTable:
		return {"ok": false, "error": "expected RoadTransportFrame.FrameTable"}
	var resolution: Dictionary = (p_resolution as Scenery.Resolution).to_dictionary()
	if str(resolution["course_id"]) != p_course_id or (p_frames as Frames.FrameTable).course_id != p_course_id:
		return {"ok": false, "error": "needs the %s resolution and frames" % p_course_id}
	return {"ok": true, "resolution": resolution}


## The resolved record of each expected spectacle, checked against its kind,
## mode and side (`p_expected`: id -> [kind, mode, side]); unknown or missing
## spectacles are refused.
static func _expected_records(p_resolution: Dictionary, p_expected: Dictionary) -> Dictionary:
	var records := {}
	for record: Dictionary in p_resolution["spectacles"]:
		var id := str(record["spectacle_id"])
		if not p_expected.has(id):
			return {"ok": false, "error": "no visual for spectacle " + id}
		var expected: Array = p_expected[id]
		if [str(record["kind"]), str(record["mode"]), str(record["side"])] != expected:
			return {"ok": false, "error": "%s must be %s" % [id, str(expected)]}
		records[id] = record
	for id: String in p_expected:
		if not records.has(id):
			return {"ok": false, "error": "missing spectacle " + id}
	return {"ok": true, "records": records}


## The resolved landmark record with this ID, or an empty dictionary.
static func _landmark_record(p_resolution: Dictionary, p_id: String) -> Dictionary:
	for record: Dictionary in p_resolution["landmarks"]:
		if str(record["landmark_id"]) == p_id:
			return record
	return {}


## The landmark builder's group for a landmark ID under its root, or null.
static func _landmark_group(p_root: Variant, p_id: String) -> Node3D:
	if not p_root is Node3D:
		return null
	for child in (p_root as Node3D).get_children():
		if child is Node3D and str(child.get_meta(&"authored_landmark_id", "")) == p_id:
			return child
	return null


## Builds the foam streaks of a landmark's falling water sheets as one
## MultiMesh in front of them, and binds it to a continuous subject. The
## landmark geometry lists its sheets in the group's WATER_SHEETS_META, in
## local metres with the road-facing side along +X: `bottom` (Vector3, the
## foot of the streak plane, centred across the sheet), `height`, `width`
## (along local Z) and `columns`. Streaks slide down `p_cycles` times per
## authored period and shrink to nothing at the top and foot of the sheet, so
## a streak never jumps where it wraps.
func _build_flow(p_group: Node3D, p_cycles: float) -> Dictionary:
	if p_group == null or not p_group.has_meta(WATER_SHEETS_META):
		return {"ok": false, "error": "the landmark lists no water sheets"}
	var sheets: Array[Dictionary] = []
	var count := 0
	for sheet: Dictionary in p_group.get_meta(WATER_SHEETS_META):
		sheets.append(sheet)
		count += int(sheet["columns"]) * FLOW_STREAK_ROWS + FLOW_SPLASHES
	if sheets.is_empty():
		return {"ok": false, "error": "the landmark lists no water sheets"}
	var colors: Array[Color] = []
	colors.resize(count)
	colors.fill(FOAM)
	_flow = _multimesh_instance("WaterFlow", _unit_box_mesh(), colors)
	_flow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flow.transform = p_group.transform
	_flow_sheets = sheets
	_flow_cycles = p_cycles
	_present_flow(0.0)
	return {"ok": true, "sheets": sheets.size(), "streaks": count,
		"triangles": _triangles(_flow.multimesh.mesh) * count}


func _present_flow(p_phase: float) -> void:
	var multimesh := _flow.multimesh
	var index := 0
	for sheet in _flow_sheets:
		var bottom: Vector3 = sheet["bottom"]
		var height := float(sheet["height"])
		var width := float(sheet["width"])
		var columns := int(sheet["columns"])
		var streak := height * FLOW_STREAK_LENGTH
		var column_width := width / float(columns)
		for column in range(columns):
			var z := -width * 0.5 + column_width * (float(column) + 0.5)
			for row in range(FLOW_STREAK_ROWS):
				# Columns start out of step so the face never moves as one block.
				var u := fposmod(p_phase * _flow_cycles + float(row) / float(FLOW_STREAK_ROWS) + float(column) * 0.37, 1.0)
				var length := streak * sin(PI * u)
				var center := bottom + Vector3(0.0, height - streak * 0.5 - u * (height - streak), z)
				var size := Vector3(0.5, maxf(0.001, length), column_width * 0.8)
				multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(size), center))
				index += 1
		for splash in range(FLOW_SPLASHES):
			var beat := sin(TAU * (p_phase * _flow_cycles * 2.0 + float(splash) / float(FLOW_SPLASHES)))
			var z := -width * 0.5 + width * (float(splash) + 0.5) / float(FLOW_SPLASHES)
			var size := Vector3(2.2 + 0.4 * beat, 0.6 + 0.25 * beat, width / float(FLOW_SPLASHES) * 0.9)
			multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(size), bottom + Vector3(0.6, 0.3, z)))
			index += 1


func _multimesh_instance(p_name: String, p_mesh: Mesh, p_colors: Array[Color]) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = p_mesh
	multimesh.instance_count = p_colors.size()
	for index in range(p_colors.size()):
		multimesh.set_instance_color(index, p_colors[index])
	var instance := MultiMeshInstance3D.new()
	instance.name = p_name
	instance.multimesh = multimesh
	add_child(instance)
	return instance


static func _material(p_color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = p_color
	material.roughness = 0.9
	return material


## White albedo tinted by vertex colour times MultiMesh instance colour.
static func _tinted_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.9
	return material


## Appends one primitive in a flat vertex colour.
static func _append(p_tool: SurfaceTool, p_mesh: PrimitiveMesh, p_transform: Transform3D, p_color: Color) -> void:
	var arrays := p_mesh.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normal_basis := p_transform.basis.inverse().transposed()
	for index in indices:
		p_tool.set_color(p_color)
		p_tool.set_normal((normal_basis * normals[index]).normalized())
		p_tool.add_vertex(p_transform * vertices[index])


## One vertex-coloured surface from the MeshInstance3D children of a scratch
## node, each in its material's albedo colour, so a part built with a
## landmark's own geometry code draws in one call. Frees the scratch node.
static func _merged_mesh(p_scratch: Node3D) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for node in p_scratch.get_children():
		var part := node as MeshInstance3D
		if part == null or not part.mesh is PrimitiveMesh:
			continue
		var material := part.material_override as StandardMaterial3D
		_append(tool, part.mesh as PrimitiveMesh, part.transform, material.albedo_color if material != null else Color.WHITE)
	p_scratch.free()
	tool.set_material(_tinted_material())
	return tool.commit()


static func _box(p_size: Vector3) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = p_size
	return box


static func _cone(p_bottom: float, p_top: float, p_height: float, p_segments: int = 8) -> CylinderMesh:
	var cone := CylinderMesh.new()
	cone.bottom_radius = p_bottom
	cone.top_radius = p_top
	cone.height = p_height
	cone.radial_segments = p_segments
	cone.rings = 0
	return cone


## A unit box tinted by its MultiMesh instance colour, scaled per instance.
static func _unit_box_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append(tool, _box(Vector3.ONE), Transform3D.IDENTITY, Color.WHITE)
	tool.set_material(_tinted_material())
	return tool.commit()


static func _authored(p_records: Array, p_id: String) -> Dictionary:
	for record: Dictionary in p_records:
		if str(record.get("spectacle_id", "")) == p_id:
			return record
	return {}


static func _triangles(p_mesh: Mesh) -> int:
	var total := 0
	for surface in range(p_mesh.get_surface_count()):
		var arrays := p_mesh.surface_get_arrays(surface)
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]
		var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() if indices == null \
			else (indices as PackedInt32Array).size()
		total += count / 3
	return total


static func _refuse(p_error: String) -> Dictionary:
	return {"ok": false, "root": null, "summary": {}, "error": p_error}
