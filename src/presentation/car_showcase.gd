extends Node3D
## Standalone presentation-only starter-car showcase.
##
## Loads the committed OBJ imports directly. There are deliberately no collision
## shapes, physics bodies, handling queries or game-scene dependencies here.

const CAR_ORDER: Array[String] = ["comet", "slidewinder", "sparrow"]
const DISPLAY_NAMES: Array[String] = ["Comet", "Slidewinder", "Sparrow"]
const STAND_SPACING := 6.0
const TURN_SECONDS := 24.0
const BOUNDS_COLOR := Color(0.25, 0.9, 1.0)

var cars: Array[Dictionary] = []
var selected_lod := 0
var elapsed_seconds := 0.0
var auto_rotate := true
var show_bounds := true
var title_label: Label
var bounds_label: Label
var lod_label: Label
var help_label: Label


func _ready() -> void:
	_build_environment()
	_build_cars()
	_build_interface()
	set_lod(0)


func _process(delta: float) -> void:
	if auto_rotate:
		elapsed_seconds = fposmod(elapsed_seconds + delta, TURN_SECONDS)
		_apply_rotation()


## Pure pose mapping used by both interactive playback and deterministic checks.
func rotation_at(seconds: float) -> float:
	return fposmod(seconds, TURN_SECONDS) / TURN_SECONDS * TAU


func set_rotation_seconds(seconds: float) -> void:
	elapsed_seconds = fposmod(seconds, TURN_SECONDS)
	_apply_rotation()


func _apply_rotation() -> void:
	for index in cars.size():
		cars[index]["pivot"].rotation.y = rotation_at(elapsed_seconds + float(index) * 0.35)


func set_lod(lod: int) -> void:
	selected_lod = clampi(lod, 0, 2)
	for car in cars:
		for index in 3:
			car["meshes"][index].visible = index == selected_lod
		_draw_bounds(car)
	_update_telemetry()


func toggle_bounds() -> void:
	show_bounds = not show_bounds
	for car in cars:
		car["bounds"].visible = show_bounds


func set_auto_rotate(enabled: bool) -> void:
	auto_rotate = enabled


func _build_environment() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.035, 0.045, 0.065)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.65, 0.72, 0.85)
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = environment
	add_child(world)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	key.light_color = Color(1.0, 0.91, 0.78)
	key.light_energy = 1.5
	key.shadow_enabled = true
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25.0, 135.0, 0.0)
	fill.light_color = Color(0.55, 0.7, 1.0)
	fill.light_energy = 0.45
	add_child(fill)

	var camera := Camera3D.new()
	camera.name = "ShowcaseCamera"
	camera.position = Vector3(0.0, 7.2, 15.5)
	camera.fov = 48.0
	camera.current = true
	add_child(camera)
	camera.look_at(Vector3(0.0, 0.8, 0.0), Vector3.UP)

	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(30.0, 18.0)
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.055, 0.065, 0.085)
	floor_material.roughness = 0.9
	floor_mesh.material = floor_material
	var floor_node := MeshInstance3D.new()
	floor_node.name = "Floor"
	floor_node.mesh = floor_mesh
	add_child(floor_node)


func _build_cars() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cars/starter/manifest.json"))
	if not manifest is Dictionary or not manifest.get("cars") is Array:
		push_error("Starter-car manifest is missing or malformed")
		return
	for index in CAR_ORDER.size():
		var car_id: String = CAR_ORDER[index]
		var record: Dictionary = {}
		for candidate in manifest["cars"]:
			if String(candidate.get("handling_recipe", {}).get("path")).contains("/%s.json" % car_id):
				record = candidate
				break
		if record.is_empty():
			push_error("No manifest record for %s" % car_id)
			continue

		var stand := Node3D.new()
		stand.name = "%sStand" % DISPLAY_NAMES[index]
		stand.position = Vector3((float(index) - 1.0) * STAND_SPACING, 0.0, 0.0)
		add_child(stand)

		var base_mesh := CylinderMesh.new()
		base_mesh.top_radius = 2.45
		base_mesh.bottom_radius = 2.6
		base_mesh.height = 0.22
		base_mesh.radial_segments = 64
		var base_material := StandardMaterial3D.new()
		base_material.albedo_color = Color(0.12, 0.15, 0.2)
		base_material.metallic = 0.45
		base_material.roughness = 0.5
		base_mesh.material = base_material
		var base := MeshInstance3D.new()
		base.name = "DisplayStand"
		base.mesh = base_mesh
		base.position.y = 0.11
		stand.add_child(base)

		var ring_mesh := TorusMesh.new()
		ring_mesh.inner_radius = 2.28
		ring_mesh.outer_radius = 2.34
		ring_mesh.rings = 64
		ring_mesh.ring_segments = 8
		var ring_material := StandardMaterial3D.new()
		ring_material.albedo_color = Color(0.85, 0.55, 0.15)
		ring_material.emission_enabled = true
		ring_material.emission = Color(0.45, 0.22, 0.04)
		ring_mesh.material = ring_material
		var ring := MeshInstance3D.new()
		ring.mesh = ring_mesh
		ring.position.y = 0.225
		stand.add_child(ring)

		var pivot := Node3D.new()
		pivot.name = "Turntable"
		pivot.position.y = 0.23
		stand.add_child(pivot)
		var meshes: Array[MeshInstance3D] = []
		for lod in 3:
			var source: Dictionary = record["lods"][lod]
			var mesh := MeshInstance3D.new()
			mesh.name = "%sLOD%d" % [DISPLAY_NAMES[index], lod]
			mesh.mesh = load("res://" + String(source["path"])) as ArrayMesh
			if mesh.mesh == null:
				push_error("Cannot load real imported mesh: %s" % source["path"])
			pivot.add_child(mesh)
			meshes.append(mesh)

		var bounds := MeshInstance3D.new()
		bounds.name = "VisibleBounds"
		var bounds_material := StandardMaterial3D.new()
		bounds_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bounds_material.albedo_color = BOUNDS_COLOR
		bounds_material.emission_enabled = true
		bounds_material.emission = BOUNDS_COLOR * 0.6
		bounds.material_override = bounds_material
		pivot.add_child(bounds)
		cars.append({"stand": stand, "pivot": pivot, "meshes": meshes, "bounds": bounds, "record": record})


func _mesh_aabb(mesh_instance: MeshInstance3D) -> AABB:
	var result := AABB()
	for surface in mesh_instance.mesh.get_surface_count():
		var arrays: Array = mesh_instance.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		var local := AABB(vertices[0], Vector3.ZERO)
		for vertex in vertices:
			local = local.expand(vertex)
		result = result.merge(local)
	return result


func _draw_bounds(car: Dictionary) -> void:
	var immediate := ImmediateMesh.new()
	immediate.surface_begin(Mesh.PRIMITIVE_LINES)
	var box := _mesh_aabb(car["meshes"][selected_lod]).grow(0.035)
	for point_a in [box.position, Vector3(box.end.x, box.position.y, box.position.z), Vector3(box.position.x, box.end.y, box.position.z), Vector3(box.position.x, box.position.y, box.end.z)]:
		var point_b: Vector3 = box.end - (point_a - box.position)
		immediate.surface_add_vertex(point_a)
		immediate.surface_add_vertex(point_b)
	for y in [box.position.y, box.end.y]:
		for z in [box.position.z, box.end.z]:
			immediate.surface_add_vertex(Vector3(box.position.x, y, z))
			immediate.surface_add_vertex(Vector3(box.end.x, y, z))
	for x in [box.position.x, box.end.x]:
		for z in [box.position.z, box.end.z]:
			immediate.surface_add_vertex(Vector3(x, box.position.y, z))
			immediate.surface_add_vertex(Vector3(x, box.end.y, z))
	for x in [box.position.x, box.end.x]:
		for y in [box.position.y, box.end.y]:
			immediate.surface_add_vertex(Vector3(x, y, box.position.z))
			immediate.surface_add_vertex(Vector3(x, y, box.end.z))
	immediate.surface_end()
	car["bounds"].mesh = immediate


func _build_interface() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ShowcaseUI"
	add_child(layer)
	title_label = Label.new()
	title_label.name = "ShowcaseTitle"
	title_label.position = Vector2(28, 20)
	title_label.add_theme_font_size_override("font_size", 22)
	title_label.text = "Real imported OBJ meshes"
	layer.add_child(title_label)
	bounds_label = Label.new()
	bounds_label.name = "CarBounds"
	bounds_label.position = Vector2(28, 64)
	bounds_label.add_theme_font_size_override("font_size", 18)
	layer.add_child(bounds_label)
	lod_label = Label.new()
	lod_label.name = "LODStatus"
	lod_label.position = Vector2(28, 200)
	lod_label.add_theme_font_size_override("font_size", 28)
	layer.add_child(lod_label)
	help_label = Label.new()
	help_label.name = "ShowcaseControls"
	help_label.position = Vector2(28, 256)
	help_label.add_theme_font_size_override("font_size", 18)
	help_label.text = "1 / 2 / 3: LOD0 / LOD1 / LOD2    B: bounds    Space: pause    R: reset"
	layer.add_child(help_label)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_1:
			set_lod(0)
		KEY_2:
			set_lod(1)
		KEY_3:
			set_lod(2)
		KEY_B:
			toggle_bounds()
		KEY_SPACE:
			set_auto_rotate(not auto_rotate)
		KEY_R:
			set_rotation_seconds(0.0)


func _update_telemetry() -> void:
	var triangles := 0
	var node_count := 0
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		node_count += 1
		stack.append_array(node.get_children())
	for car in cars:
		var visible: MeshInstance3D = car["meshes"][selected_lod]
		for surface in visible.mesh.get_surface_count():
			var arrays: Array = visible.mesh.surface_get_arrays(surface)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			triangles += indices.size() / 3 if not indices.is_empty() else arrays[Mesh.ARRAY_VERTEX].size() / 3
	if lod_label == null:
		return
	lod_label.text = "LOD%d  |  %d visible triangles  |  %d nodes" % [selected_lod, triangles, node_count]
	if bounds_label == null:
		return
	bounds_label.text = "Visible mesh bounds (metres):"
	for index in cars.size():
		var box := _mesh_aabb(cars[index]["meshes"][selected_lod])
		bounds_label.text += "\n%s: min %s  max %s" % [DISPLAY_NAMES[index], box.position.round(), box.end.round()]
