class_name StormpeakLandmarkGeometry
extends RefCounted

## Original Stormpeak Finale silhouettes. The meshes have no collision, audio
## or road ownership. Turbine supports stay static; one visual owner holds
## the three rotors, which StormpeakSpectacles turns from the shared race
## clock. Local dimensions are metres.
## Side landmarks face the road along +X.

const SLATE := Color("#465368")
const DEEP_SLATE := Color("#29364c")
const PALE_SLATE := Color("#718099")
const GOLD := Color("#d8ad55")
const PALE_GOLD := Color("#f1d58b")
const BLUE := Color("#1769b0")
const STORM_BLUE := Color("#234f86")
const WATER := Color("#2c83bd")
const TurbineAnimation := preload("res://src/course/stormpeak_turbine_animation.gd")

static func generate(parent: Node3D, kind: String, placement: Dictionary) -> StormpeakTurbineAnimation:
	match kind:
		"dam":
			_dam(parent, placement)
		"tunnel_portal":
			_portal(parent, placement)
		"storm_vista":
			_storm_vista(parent, placement)
		"turbine_ridge":
			return _turbine_ridge(parent, placement)
		"summit":
			_summit(parent, placement)
	return null

static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.96
	if color in [GOLD, PALE_GOLD, WATER, STORM_BLUE]:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.16 if color != PALE_GOLD else 0.28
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

static func _cylinder(parent: Node3D, bottom: float, top: float, height: float, at: Vector3, color: Color, segments: int = 6) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = height
	mesh.radial_segments = segments
	return _mesh(parent, mesh, at, color)

static func _dam(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var height := float(placement["height_m"])
	var face_x := across * 0.16
	# A broad battered wall reads at speed without becoming a roadside billboard.
	var wall := _box(parent, Vector3(across * 0.30, height * 0.78, along * 0.88),
		Vector3(-across * 0.08, height * 0.39, 0), SLATE)
	wall.rotation.z = -0.055
	_box(parent, Vector3(across * 0.36, height * 0.055, along * 0.90),
		Vector3(-across * 0.065, height * 0.79, 0), PALE_SLATE)
	# Spillway sheets are coarse gold/blue planes; StormpeakSpectacles slides
	# foam down each lane just in front of its gold strip, from the apron's top
	# to the top of the sheet.
	var sheets: Array[Dictionary] = []
	for lane in range(3):
		var z := -along * 0.27 + float(lane) * along * 0.27
		_box(parent, Vector3(2.0, height * 0.62, along * 0.105),
			Vector3(face_x, height * 0.32, z), WATER)
		_box(parent, Vector3(0.45, height * 0.58, along * 0.018),
			Vector3(face_x + 1.2, height * 0.31, z - along * 0.038), PALE_GOLD)
		_box(parent, Vector3(4.2, height * 0.65, along * 0.018),
			Vector3(face_x + 0.6, height * 0.325, z - along * 0.065), DEEP_SLATE)
		_box(parent, Vector3(4.2, height * 0.65, along * 0.018),
			Vector3(face_x + 0.6, height * 0.325, z + along * 0.065), DEEP_SLATE)
		_box(parent, Vector3(across * 0.25, height * 0.045, along * 0.13),
			Vector3(face_x + 1.0, height * 0.025, z), GOLD)
		var apron_top := height * (0.025 + 0.0225)
		sheets.append({"bottom": Vector3(face_x + 2.0, apron_top, z), "height": height * 0.63 - apron_top,
			"width": along * 0.105 * 0.9, "columns": 6})
	parent.set_meta(CourseSpectacleView.WATER_SHEETS_META, sheets)
	# Buttresses and footings deliberately continue below the road datum.
	for index in range(7):
		var z := -along * 0.38 + float(index) * along * 0.127
		_box(parent, Vector3(across * 0.19, height * 0.70, along * 0.025),
			Vector3(-across * 0.19, height * 0.35, z), DEEP_SLATE)
		_box(parent, Vector3(across * 0.34, height * 0.10, along * 0.045),
			Vector3(-across * 0.11, -height * 0.05, z), SLATE)
	_box(parent, Vector3(across * 0.58, height * 0.10, along * 0.96),
		Vector3(-across * 0.12, -height * 0.05, 0), DEEP_SLATE)
	parent.set_meta(&"support_bottom_y_m", -height * 0.10)

static func _portal(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var clearance := float(placement["clearance_m"])
	var height := float(placement["height_m"])
	var pier_width := across * 0.17
	var pier_x := across * 0.5 - pier_width * 0.5
	var lintel_height := minf(4.2, height * 0.24)
	var pier_bottom := -clearance - 1.6
	var pier_top := height - 1.6
	var pier_height := pier_top - pier_bottom
	var pier_center := (pier_top + pier_bottom) * 0.5
	# The local origin is the declared clearance plane. Nothing occupies the
	# central aperture below local Y=0, preserving 7.5 m above the true road.
	for side in [-1.0, 1.0]:
		_box(parent, Vector3(pier_width, pier_height, along),
			Vector3(side * pier_x, pier_center, 0), SLATE)
		_box(parent, Vector3(0.7, clearance + 1.0, along * 0.82),
			Vector3(side * (across * 0.5 - pier_width - 0.35), clearance * 0.5, 0), GOLD)
		_box(parent, Vector3(0.35, 2.0, 1.2),
			Vector3(side * (across * 0.5 - pier_width - 0.72), 3.1, along * 0.30), BLUE)
	_box(parent, Vector3(across, lintel_height, along * 0.72),
		Vector3(0, lintel_height * 0.5, 0), DEEP_SLATE)
	_box(parent, Vector3(across, 0.45, along * 0.76),
		Vector3(0, lintel_height + 0.225, 0), GOLD)
	# Coarse crown masses stay outside the aperture and below the height limit.
	for index in range(5):
		var crown := _cylinder(parent, across * 0.10, across * 0.045,
			height * 0.36, Vector3(-across * 0.32 + float(index) * across * 0.16,
			lintel_height + height * 0.20, -along * 0.05), SLATE if index % 2 == 0 else DEEP_SLATE, 5)
		crown.scale.z = 0.62
	# The transported portal plane follows road pitch and bank. A small local
	# lift keeps the authored 7.5 m minimum true across the full 10 m shell.
	for child in parent.get_children():
		(child as Node3D).position.y += 1.6
	parent.set_meta(&"traffic_underside_y_m", 1.6)
	parent.set_meta(&"support_bottom_y_m", -clearance + 1.6)

static func _storm_vista(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var height := float(placement["height_m"])
	# Layered low-poly ridges make a calm storm-light backdrop after the tunnel.
	for layer in range(4):
		var count := 4 - layer
		for index in range(count):
			var x := -across * 0.36 + float(index) * across * 0.24 + float(layer) * across * 0.035
			var z := -along * 0.36 + float(index) * along * 0.23 - float(layer) * along * 0.045
			var peak_height := height * (0.34 + float((index + layer) % 3) * 0.12)
			var radius := across * (0.15 - float(layer) * 0.012)
			var peak := _cylinder(parent, radius, radius * 0.08, peak_height,
				Vector3(x, peak_height * 0.5 - height * 0.035, z),
				[STORM_BLUE, SLATE, DEEP_SLATE, PALE_SLATE][layer], 5)
			peak.scale.z = 1.45
			peak.rotation.y = 0.17 * float(index - layer)
	# Overlapping flattened forms keep the cloud edges faceted at a distance.
	var cloud := SphereMesh.new()
	cloud.radius = 0.5
	cloud.height = 1.0
	cloud.radial_segments = 8
	cloud.rings = 3
	for bank in range(3):
		for layer in range(2):
			var center := Vector3(-across * 0.04 + layer * across * 0.07,
				height * (0.70 + float(bank) * 0.06 + float(layer) * 0.05),
				-along * 0.26 + float(bank) * along * 0.25 + float(layer) * along * 0.08)
			var silhouette := _mesh(parent, cloud, center, SLATE if layer == 0 else DEEP_SLATE)
			silhouette.scale = Vector3(across * (0.72 - layer * 0.13), height * (0.07 + layer * 0.025), along * (0.42 - layer * 0.09))
	parent.set_meta(&"support_bottom_y_m", -height * 0.04)

static func _turbine(parent: Node3D, owner: StormpeakTurbineAnimation, at: Vector3, tower_height: float, phase: float, color: Color, rotor_mesh: ArrayMesh) -> void:
	_cylinder(parent, tower_height * 0.035, tower_height * 0.018, tower_height,
		at + Vector3.UP * tower_height * 0.5, color, 6)
	_box(parent, Vector3(tower_height * 0.16, tower_height * 0.035, tower_height * 0.16),
		at + Vector3.UP * tower_height * 0.018, DEEP_SLATE)
	var hub := at + Vector3(tower_height * 0.025, tower_height, 0)
	var nacelle := _cylinder(parent, tower_height * 0.035, tower_height * 0.035, tower_height * 0.10,
		hub, PALE_SLATE, 6)
	nacelle.rotation.z = PI * 0.5
	# Rotor children keep the authored blade transforms. The pivot starts at
	# the same fixed phase, so the static silhouette is unchanged at time zero.
	var pivot := Node3D.new()
	pivot.name = "Rotor"
	pivot.position = hub
	owner.add_rotor(pivot, rad_to_deg(phase))
	var rotor := MeshInstance3D.new()
	rotor.mesh = rotor_mesh
	rotor.scale = Vector3.ONE * tower_height
	pivot.add_child(rotor)


static func _rotor_mesh() -> ArrayMesh:
	var blade := BoxMesh.new()
	blade.size = Vector3(0.016, 0.43, 0.028)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(_material(PALE_SLATE))
	for index in range(3):
		var angle := float(index) * TAU / 3.0
		var center := Vector3(0.0, cos(angle), sin(angle)) * blade.size.y * 0.5
		surface.append_from(blade, 0, Transform3D(Basis(Vector3.RIGHT, angle), center))
	return surface.commit()


static func _turbine_ridge(parent: Node3D, placement: Dictionary) -> StormpeakTurbineAnimation:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var height := float(placement["height_m"])
	_box(parent, Vector3(across * 0.78, height * 0.13, along * 0.90),
		Vector3(-across * 0.05, -height * 0.065, 0), DEEP_SLATE)
	_box(parent, Vector3(across * 0.66, height * 0.055, along * 0.82),
		Vector3(-across * 0.04, height * 0.025, 0), SLATE)
	var owner := TurbineAnimation.new()
	owner.name = "TurbineAnimation"
	parent.add_child(owner)
	var rotor_mesh := _rotor_mesh()
	for index in range(3):
		var tower_height := height * (0.57 + float(index % 2) * 0.07)
		var at := Vector3(-across * 0.20 + float(index) * across * 0.17,
			height * 0.055, -along * 0.28 + float(index) * along * 0.28)
		_turbine(parent, owner, at, tower_height, 0.34 + float(index) * 0.47, GOLD if index == 1 else PALE_SLATE, rotor_mesh)
	parent.set_meta(&"support_bottom_y_m", -height * 0.13)
	return owner

static func _summit(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var height := float(placement["height_m"])
	for layer in range(3):
		var radius := across * (0.34 - float(layer) * 0.075)
		var peak_height := height * (0.62 - float(layer) * 0.10)
		var peak := _cylinder(parent, radius, radius * 0.05, peak_height,
			Vector3(-across * 0.20 + float(layer) * across * 0.14,
			peak_height * 0.5 - height * 0.025,
			-along * 0.13 + float(layer) * along * 0.15),
			[STORM_BLUE, SLATE, STORM_BLUE][layer], 5)
		peak.scale.z = 1.15
		peak.rotation.y = 0.22 * float(layer)
	parent.set_meta(&"support_bottom_y_m", -height * 0.025)
