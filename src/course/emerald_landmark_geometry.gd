class_name EmeraldLandmarkGeometry
extends RefCounted

## Authored visual silhouettes for Emerald Rally. Static only: no process
## owner, collision or mutation of the road, gates or grid. The cascade lists
## its water sheets for EmeraldSpectacles, which slides foam down them.

const EMERALD := Color("#176b52")
const DEEP_EMERALD := Color("#0d4438")
const AMBER := Color("#d99535")
const PALE_AMBER := Color("#f0c46a")
const LAKE_BLUE := Color("#278aa3")
const FOAM := Color("#bde7df")
const ROCK := Color("#596b5c")
const TIMBER_SHADOW := Color("#75532d")

static func generate(parent: Node3D, kind: String, placement: Dictionary) -> void:
	parent.set_meta(&"emerald_palette", [EMERALD, AMBER, LAKE_BLUE])
	match kind:
		"timber_bridge":
			_timber_bridge(parent, placement)
		"forest_opening":
			_forest_opening(parent, placement)
		"cascade":
			_cascade(parent, placement)

static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.94
	if color == LAKE_BLUE or color == FOAM:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.32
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

static func _cylinder(parent: Node3D, bottom_radius: float, top_radius: float, height: float, at: Vector3, color: Color, segments: int = 6) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom_radius
	mesh.top_radius = top_radius
	mesh.height = height
	mesh.radial_segments = segments
	return _mesh(parent, mesh, at, color)

static func _timber_bridge(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var clearance := float(placement["clearance_m"])
	var top := float(placement["height_m"]) - clearance
	var x_side := across * 0.5 - 1.4
	var z_end := along * 0.5 - 3.0
	var foot := -clearance - 1.7
	var post_height := top - foot
	for x in [-x_side, x_side]:
		for z in [-z_end, z_end]:
			_box(parent, Vector3(1.05, post_height, 1.05), Vector3(x, foot + post_height * 0.5, z), AMBER)
			_box(parent, Vector3(1.9, 2.1, 1.9), Vector3(x, -clearance - 0.3, z), ROCK)
			_box(parent, Vector3(1.42, 0.45, 1.42), Vector3(x, top - 0.225, z), PALE_AMBER)
		_box(parent, Vector3(0.8, 0.7, 2.0 * z_end), Vector3(x, top - 0.35, 0), AMBER)
		for z in [-z_end * 0.55, z_end * 0.55]:
			var brace := _box(parent, Vector3(0.58, 10.0, 0.58), Vector3(x, top - 2.8, z), PALE_AMBER)
			brace.rotation.x = 1.10 if z < 0.0 else -1.10
	_box(parent, Vector3(x_side * 2.0, 0.35, 2.0 * z_end + 0.9),
		Vector3(0, top - 0.175, 0), TIMBER_SHADOW)
	for z in [-z_end, z_end]:
		_box(parent, Vector3(x_side * 2.0, 0.80, 0.95), Vector3(0, top - 0.40, z), AMBER)
		_box(parent, Vector3(3.0, 0.55, 0.22), Vector3(0, top - 0.9, z + signf(z) * 0.55), LAKE_BLUE)


static func _forest_opening(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var height := float(placement["height_m"])
	_box(parent, Vector3(across * 0.94, 0.12, along * 0.96), Vector3(0, 0.06, 0), AMBER)
	for side in [-1.0, 1.0]:
		var bank := _box(parent, Vector3(across * 0.18, height * 0.28, along * 0.88), Vector3(side * across * 0.37, height * 0.14, 0), EMERALD)
		bank.rotation.y = side * 0.035
		for z in [-along * 0.36, along * 0.34]:
			var x := float(side) * across * 0.32
			_cylinder(parent, 0.45, 0.31, height * 0.6, Vector3(x, height * 0.30, z), AMBER, 6)
			_cylinder(parent, 3.8, 0.0, height * 0.73, Vector3(x, height * 0.63, z), DEEP_EMERALD, 5)
	for i in range(5):
		var z := -along * 0.36 + float(i) * along * 0.18
		var x := sin(float(i) * 1.7) * across * 0.08
		_box(parent, Vector3(across * 0.23, 0.1, along * 0.16), Vector3(x, 0.16, z), PALE_AMBER)
	var pool := _cylinder(parent, across * 0.13, across * 0.13, 0.12, Vector3(across * 0.12, 0.18, along * 0.18), LAKE_BLUE, 9)
	pool.scale.z = 1.7

static func _cascade(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var height := float(placement["height_m"])
	var face_x := across * 0.5 - 3.0
	# The broad waterfall sheets sit on the +X face, toward the nearby road.
	var main_cliff := _cylinder(parent, across * 0.46, across * 0.36, height * 0.89,
		Vector3(-across * 0.065, height * 0.445, -along * 0.07), ROCK, 7)
	main_cliff.rotation.y = 0.19
	main_cliff.scale.z = 1.11
	var low_cliff := _cylinder(parent, across * 0.31, across * 0.17, height * 0.53,
		Vector3(-across * 0.04, height * 0.265, along * 0.23), EMERALD, 6)
	low_cliff.rotation.y = -0.23
	var ridge := _cylinder(parent, across * 0.23, across * 0.17, height * 0.63,
		Vector3(-across * 0.16, height * 0.315, -along * 0.26), DEEP_EMERALD, 5)
	ridge.rotation.y = 0.41
	_box(parent, Vector3(across * 0.26, 0.55, along * 0.21),
		Vector3(across * 0.23, height * 0.76, 0), LAKE_BLUE)
	# Foam slides down each tier just in front of its foam strip; the lowest
	# tier's starts on the pool's foam (0.81 m).
	var sheets: Array[Dictionary] = []
	for tier in range(3):
		var tier_height: float = height * float([0.27, 0.24, 0.22][tier])
		var bottom: float = height * float([0.0, 0.24, 0.50][tier])
		var z: float = float([-along * 0.025, along * 0.018, -along * 0.01][tier])
		_box(parent, Vector3(1.0, tier_height, along * 0.16), Vector3(face_x + float(tier), bottom + tier_height * 0.5, z), LAKE_BLUE)
		_box(parent, Vector3(0.22, tier_height * 0.92, along * 0.025), Vector3(face_x + 0.62 + float(tier), bottom + tier_height * 0.48, z - along * 0.025), FOAM)
		var foot := maxf(bottom, 0.81)
		sheets.append({"bottom": Vector3(face_x + 1.0 + float(tier), foot, z), "height": bottom + tier_height - foot,
			"width": along * 0.16 * 0.9, "columns": 4})
	parent.set_meta(CourseSpectacleView.WATER_SHEETS_META, sheets)
	_box(parent, Vector3(across * 0.22, 0.7, along * 0.38), Vector3(face_x + 2.0, 0.35, 0), LAKE_BLUE)
	_box(parent, Vector3(across * 0.12, 0.18, along * 0.28), Vector3(face_x + 3.5, 0.72, 0), FOAM)
	for side in [-1.0, 1.0]:
		for i in range(3):
			var tree_height := height * (0.18 + float(i) * 0.035)
			var x := -across * 0.22 + float(i) * across * 0.12
			var z: float = float(side) * along * (0.30 + float(i % 2) * 0.05)
			_cylinder(parent, 0.8, 0.55, tree_height * 0.35, Vector3(x, tree_height * 0.175, z), AMBER, 5)
			_cylinder(parent, tree_height * 0.22, 0.0, tree_height * 0.75, Vector3(x, tree_height * 0.675, z), EMERALD, 6)
