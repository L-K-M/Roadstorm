class_name AlpineLandmarkGeometry
extends RefCounted

## Authored visual silhouettes for Alpine Switchback. Cables/supports remain
## static; the two cabins have one separate visual owner that AlpineSpectacles
## poses from the shared race clock. Nothing here adds collision or mutates the
## generated viaduct deck/piers.

const CableCarAnimation := preload("res://src/course/alpine_cable_car_animation.gd")

const PINE := Color("#173f38")
const COBALT := Color("#2559a8")
const PALE_STONE := Color("#858f9b")
const SNOW := Color("#dde8ee")
const WATER := Color("#58b8d4")
const CABIN := Color("#c9473f")

static func generate(parent: Node3D, kind: String, placement: Dictionary) -> void:
	match kind:
		"waterfall":
			_waterfall(parent, placement)
		"cable_car_line":
			_cable_line(parent, placement)
		"snow_peaks":
			_peaks_and_viaduct(parent, placement)

static func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(color)
	instance.position = at
	parent.add_child(instance)
	return instance

static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	return material

static func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent, mesh, at, color)

static func _cylinder(parent: Node3D, radius: float, height: float, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	return _mesh(parent, mesh, at, color)

static func _waterfall(parent: Node3D, placement: Dictionary) -> void:
	var height := float(placement["height_m"]) * 0.74
	# Face the track on the positive-X side of the resolved landmark.
	for side in [-1.0, 1.0]:
		var rock := PrismMesh.new()
		rock.size = Vector3(18, height * (0.90 + 0.08 * side), 12)
		var instance := _mesh(parent, rock, Vector3(-2.0, rock.size.y * 0.5, side * 9.0), PALE_STONE)
		instance.rotation.y = -0.18 * side
	_box(parent, Vector3(9, height, 9), Vector3(-4.0, height * 0.5, 0), PALE_STONE)
	_box(parent, Vector3(2.2, height, 5.4), Vector3(3.3, height * 0.5, 0), WATER)
	_box(parent, Vector3(0.35, height * 0.92, 1.3), Vector3(4.5, height * 0.48, 1.15), SNOW)
	_box(parent, Vector3(12, 0.8, 15), Vector3(6, 0.2, 0), COBALT)
	# Where AlpineSpectacles slides its foam: just in front of the water and
	# foam strip, from the pool's top (0.6 m) to the top of the fall.
	parent.set_meta(CourseSpectacleView.WATER_SHEETS_META, [{"bottom": Vector3(5.0, 0.6, 0.0), "height": height - 0.6, "width": 5.0, "columns": 4}])
	for side in [-1.0, 1.0]:
		for offset in [-10.0, 8.0]:
			_cylinder(parent, 0.45, 8, Vector3(side * 10, 4, offset), PINE)
			var crown := CylinderMesh.new()
			crown.bottom_radius = 3.0
			crown.top_radius = 0.0
			crown.height = 10
			crown.radial_segments = 7
			_mesh(parent, crown, Vector3(side * 10, 11, offset), PINE)

static func _cable_line(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var height := float(placement["height_m"])
	# Towers rise above the resolved anchor; hanging cabins stay below
	# it but remain more than 6 m above the road surface.
	for x in [-across * 0.42, across * 0.42]:
		_box(parent, Vector3(1.2, height, 1.2), Vector3(x, height * 0.5, 0), COBALT)
		_box(parent, Vector3(8, 0.8, 1.4), Vector3(x, height - 0.4, 0), COBALT)
	for z in [-2.2, 2.2]:
		_box(parent, Vector3(across * 0.88, 0.22, 0.22), Vector3(0, -0.2, z), PINE)

static func add_cable_car_animation(parent: Node3D, placement: Dictionary) -> AlpineCableCarAnimation:
	var animation := CableCarAnimation.new()
	animation.name = "CableCarAnimation"
	parent.add_child(animation)
	animation.configure(float(placement["across_m"]))
	return animation

static func _peaks_and_viaduct(parent: Node3D, placement: Dictionary) -> void:
	var height := float(placement["height_m"])
	# Use faceted tapering ridges to keep the snow caps legible at distance.
	var peak_heights := [0.24, 0.33, 0.28, 0.37, 0.22]
	for i in range(5):
		var radius := 112.0 + float(i % 3) * 18.0
		var mountain_height := height * float(peak_heights[i])
		var snow_height := mountain_height * 0.29
		var x := -340.0 + float(i) * 170.0
		var z := -120.0 - float(i % 2) * 100.0
		var rock := CylinderMesh.new()
		rock.radial_segments = 5
		rock.bottom_radius = radius
		rock.top_radius = radius * 0.29
		rock.height = mountain_height - snow_height
		var base := _mesh(parent, rock, Vector3(x, rock.height * 0.5, z), PALE_STONE)
		base.rotation.y = float(i) * 0.41
		var snow := CylinderMesh.new()
		snow.radial_segments = 5
		snow.bottom_radius = rock.top_radius
		snow.top_radius = 0.0
		snow.height = snow_height
		var cap := _mesh(parent, snow, Vector3(x, rock.height + snow_height * 0.5, z), SNOW)
		cap.rotation.y = base.rotation.y
	_box(parent, Vector3(700, 12, 24), Vector3(0, 55, 90), PALE_STONE)
	for i in range(12):
		var x := -330.0 + float(i) * 60.0
		_box(parent, Vector3(10, 50, 20), Vector3(x, 25, 90), PALE_STONE)
		if i < 11:
			# Open spandrel/arch rhythm, not a solid wall.
			_box(parent, Vector3(50, 8, 20), Vector3(x + 30, 49, 90), PALE_STONE)
	for x in [-310.0, 310.0]:
		_cylinder(parent, 4, 28, Vector3(x, 14, 150), PINE)
		var crown := CylinderMesh.new()
		crown.bottom_radius = 15
		crown.top_radius = 0
		crown.height = 48
		crown.radial_segments = 7
		_mesh(parent, crown, Vector3(x, 50, 150), PINE)
