class_name CanyonLandmarkGeometry
extends RefCounted

## Static Canyon Voltage silhouettes. No process owner, animation, collision,
## terrain mutation or road/progress ownership. Dimensions are local metres.

const OCHRE := Color("#c98a45")
const RED_ROCK := Color("#a94f38")
const CREAM := Color("#f2d6a8")
const TEAL := Color("#20b8ad")
const DARK := Color("#28545a")

static func generate(parent: Node3D, kind: String, placement: Dictionary) -> void:
	match kind:
		"wind_farm":
			_wind_farm(parent, placement)
		"rail_bridge":
			parent.set_meta(&"support_bottom_y_m", -65.0)
			parent.set_meta(&"traffic_underside_y_m", 1.0)
			_trestle(parent, placement)
		"canyon_overlook":
			_overlook(parent, placement)

static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.94
	return material

static func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(color)
	instance.position = at
	parent.add_child(instance)
	return instance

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

static func _wind_farm(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	# Two rows and five columns read as a bank rather than one repeated prop.
	for row in range(2):
		for column in range(5):
			var x := -across * 0.30 + float(row) * across * 0.58
			var z := -along * 0.37 + float(column) * along * 0.185
			var tower_height := 48.0 + float((column + row) % 3) * 3.0
			_cylinder(parent, 1.3, tower_height, Vector3(x, tower_height * 0.5, z), CREAM)
			_box(parent, Vector3(7.0, 1.0, 7.0), Vector3(x, 0.5, z), OCHRE)
			_box(parent, Vector3(3.4, 2.0, 3.4), Vector3(x, tower_height, z), TEAL)
			# Face the rotor discs toward the road so the blades read from the approach.
			var rotor_basis := Basis(Vector3.UP, deg_to_rad(58.0 + float(row) * 7.0))
			var hub := Vector3(x, tower_height, z) + rotor_basis.z * 1.8
			for blade in range(3):
				var angle := float(blade) * TAU / 3.0 + float(row) * 0.3
				var arm_basis := rotor_basis * Basis(Vector3(0, 0, 1), angle)
				var arm := _box(parent, Vector3(1.55, 22.0, 0.45), hub + arm_basis.y * 11.0, CREAM)
				arm.basis = arm_basis
			_box(parent, Vector3(5.2, 0.8, 4.2), Vector3(x + 5.2, 1.0, z - 3.0), RED_ROCK)

static func _trestle(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var pier_x := across * 0.5 - 18.0
	# The lowest traffic-zone surface is local Y=1: 23 m above the resolved
	# road origin, exceeding the declared 22 m envelope. There are no braces,
	# hangers or cables below that plane.
	_box(parent, Vector3(across, 4.0, along * 0.55), Vector3(0, 3.0, 0), RED_ROCK)
	_box(parent, Vector3(across, 0.5, along * 0.58), Vector3(0, 5.25, 0), CREAM)
	for z in [-along * 0.18, along * 0.18]:
		_box(parent, Vector3(across, 0.35, 0.35), Vector3(0, 5.75, z), DARK)
		_box(parent, Vector3(across, 0.8, 0.45), Vector3(0, 6.4, z), TEAL)
	for x in [-pier_x, pier_x]:
		# Full-height outside-corridor piers terminate in broad red-rock mesas.
		# Their feet are buried below the surrounding canyon, not suspended.
		_box(parent, Vector3(7.0, 61.0, 9.0), Vector3(x, -25.0, 0), CREAM)
		_box(parent, Vector3(18.0, 7.0, 13.5), Vector3(x, 3.0, 0), OCHRE)
		_box(parent, Vector3(24.0, 12.0, 13.0), Vector3(x, -52.0, 0), RED_ROCK)
		_box(parent, Vector3(32.0, 8.0, 13.5), Vector3(x, -61.0, 0), RED_ROCK)
		_box(parent, Vector3(3.0, 11.0, 0.6), Vector3(x, 7.5, along * 0.31), TEAL)
	# Three short upper chords form an open freight silhouette, never lane braces.
	for x in [-pier_x * 0.55, 0.0, pier_x * 0.55]:
		_box(parent, Vector3(2.0, 8.0, 2.0), Vector3(x, 10.0, 0), TEAL)
	_box(parent, Vector3(pier_x * 1.15, 1.5, 2.0), Vector3(0, 14.5, 0), TEAL)
	# Parked freight cars are static scenery, not the recipe's moving spectacle.
	for x in [-pier_x * 0.58, -pier_x * 0.22, pier_x * 0.30]:
		_box(parent, Vector3(12.0, 4.0, 4.2), Vector3(x, 8.1, 0), TEAL)
		_box(parent, Vector3(12.6, 0.5, 4.6), Vector3(x, 10.3, 0), CREAM)

static func _overlook(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var height := float(placement["height_m"])
	# Tapered mesas with exposed strata form the distant silhouette.
	var ground := -6.0
	for layer in range(4):
		var radius := across * (0.15 - float(layer) * 0.0175)
		var x := -across * 0.27 + float(layer) * across * 0.105
		var z := -along * 0.30 + float(layer) * along * 0.18
		var rise := height * (0.43 - float(layer) * 0.052)
		var mesa_height := rise - ground
		var mesa := _cylinder(parent, radius, mesa_height, Vector3(x, ground + mesa_height * 0.5, z),
			OCHRE if layer % 2 == 0 else RED_ROCK)
		var rock := mesa.mesh as CylinderMesh
		rock.top_radius = radius * (0.74 + float(layer % 2) * 0.12)
		mesa.scale.z = along * 0.13 / radius
		mesa.rotation.y = 0.14 * float(layer)
		var ledge := _cylinder(parent, rock.top_radius * 1.02, 2.2, Vector3(x, rise, z),
			CREAM if layer == 0 else RED_ROCK)
		ledge.scale = mesa.scale
		ledge.rotation = mesa.rotation
	# Electric-teal parapet and overlook pads provide a readable near cue.
	var near_x := -across * 0.115
	_box(parent, Vector3(across * 0.18, 2.0, along * 0.22), Vector3(near_x, height * 0.35, 0), RED_ROCK)
	_box(parent, Vector3(across * 0.185, 0.8, along * 0.225), Vector3(near_x, height * 0.35 + 1.4, 0), TEAL)
	for z in [-along * 0.08, along * 0.08]:
		_cylinder(parent, 1.0, 13.0, Vector3(near_x - across * 0.04, height * 0.35 + 8.0, z), CREAM)
		_box(parent, Vector3(8.0, 1.0, 8.0), Vector3(near_x - across * 0.04, height * 0.35 + 14.5, z), TEAL)
