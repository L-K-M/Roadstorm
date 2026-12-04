class_name AlpineCableCarAnimation
extends Node3D

## One deterministic visual owner for the two authored cable-car cabins.
## No queries, collision, physics or input: cached meshes move on a local clock.

const CABIN_HALF_WIDTH := 2.2
const TOWER_SPAN_FRACTION := 0.42
const CABLE_Z := 2.2
const PERIOD_S := 40.0

var _cabins: Array[MeshInstance3D] = []
var _elapsed_s := 0.0
var _period_s := PERIOD_S
var _travel_half_span := 0.0
var _paused := false

func configure(across_m: float, period_s: float) -> void:
	_period_s = maxf(0.001, period_s)
	_travel_half_span = maxf(0.0, across_m * TOWER_SPAN_FRACTION - CABIN_HALF_WIDTH)
	var cabin_mesh := _cabin_mesh()
	for index in range(2):
		var cabin := MeshInstance3D.new()
		cabin.name = "Cabin%d" % (index + 1)
		cabin.mesh = cabin_mesh
		add_child(cabin)
		_cabins.append(cabin)
	set_meta(&"travel_half_span_m", _travel_half_span)
	advance(0.0)

func _process(delta: float) -> void:
	if not _paused:
		advance(delta)

## Shared by the render loop and deterministic labs. The cosine turnaround keeps
## cabins at their stops without a velocity discontinuity; opposing phases pass
## on the separate return cable.
func advance(delta_s: float) -> void:
	if delta_s < 0.0:
		return
	_elapsed_s = fmod(_elapsed_s + delta_s, _period_s)
	for index in range(_cabins.size()):
		var phase := fmod(_elapsed_s / _period_s + float(index) * 0.5, 1.0)
		var travel := -cos(phase * TAU)
		_cabins[index].position = Vector3(travel * _travel_half_span, 0.0, CABLE_Z * (1.0 if index == 0 else -1.0))

func set_scenic_paused(value: bool) -> void:
	_paused = value

func reset() -> void:
	_elapsed_s = 0.0
	advance(0.0)

func is_scenic_paused() -> bool:
	return _paused

func cabin_positions() -> Array[Vector3]:
	var positions: Array[Vector3] = []
	for cabin in _cabins:
		positions.append(cabin.position)
	return positions

static func _cabin_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var colors := [Color("#c9473f"), Color("#dde8ee"), Color("#2559a8")]
	var sizes := [Vector3(4.2, 3.2, 3.2), Vector3(4.4, 0.35, 3.4), Vector3(3.4, 1.0, 0.1)]
	var centers := [Vector3(0, -11.5, 0), Vector3(0, -25.5, 0), Vector3(0, -23.55, 0), Vector3(0, -24.9, 1.65)]
	var hanger_surface := SurfaceTool.new()
	hanger_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hanger := CylinderMesh.new()
	hanger.bottom_radius = 0.12
	hanger.top_radius = 0.12
	hanger.height = 23.0
	hanger.radial_segments = 8
	hanger_surface.append_from(hanger, 0, Transform3D(Basis.IDENTITY, centers[0]))
	var hanger_material := StandardMaterial3D.new()
	hanger_material.albedo_color = Color("#173f38")
	hanger_material.roughness = 0.92
	hanger_surface.set_material(hanger_material)
	hanger_surface.commit(mesh)
	for index in range(3):
		var cabin_surface := SurfaceTool.new()
		cabin_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		var box := BoxMesh.new()
		box.size = sizes[index]
		cabin_surface.append_from(box, 0, Transform3D(Basis.IDENTITY, centers[index + 1]))
		var material := StandardMaterial3D.new()
		material.albedo_color = colors[index]
		material.roughness = 0.92
		cabin_surface.set_material(material)
		cabin_surface.commit(mesh)
	return mesh
