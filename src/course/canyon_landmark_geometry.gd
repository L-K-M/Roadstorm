class_name CanyonLandmarkGeometry
extends RefCounted

## Canyon Voltage silhouettes. No process owner, collision, terrain mutation
## or road/progress ownership. Dimensions are local metres. Two parts serve
## CanyonSpectacles: the wind farm's rotors are one separate MultiMesh it
## turns from the shared race clock (`add_wind_farm_rotors`), and the rail
## bridge carries an open track, with a freight shed at each end, that its
## freight train runs along (FREIGHT_TRACK_META).

const OCHRE := Color("#c98a45")
const RED_ROCK := Color("#a94f38")
const CREAM := Color("#f2d6a8")
const TEAL := Color("#20b8ad")
const DARK := Color("#28545a")
## Rotor MultiMesh meta: each rotor's hub pose at its fixed phase, in the
## wind farm group's local metres; spinning turns it about its local Z.
const ROTOR_HUBS_META := &"rotor_hubs"
const BLADE_LENGTH_M := 22.0
## Rail bridge group meta: the track CanyonSpectacles runs its train on.
const FREIGHT_TRACK_META := &"freight_track"
## The deck's top surface, the track, in the bridge's local metres.
const DECK_TOP_Y_M := 5.5
## Portal frames and freight sheds stand this far either side of the track
## centre; the train is at most 3.4 m wide and the parapets 4.6 m apart.
const TRACK_SIDE_CLEAR_M := 3.3
const SHED_LENGTH_M := 24.0
const SHED_HEIGHT_M := 7.0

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
	# Two rows and five columns read as a bank rather than one repeated prop.
	for tower in _wind_farm_towers(placement):
		var x: float = tower["x"]
		var z: float = tower["z"]
		var tower_height: float = tower["height"]
		_cylinder(parent, 1.3, tower_height, Vector3(x, tower_height * 0.5, z), CREAM)
		_box(parent, Vector3(7.0, 1.0, 7.0), Vector3(x, 0.5, z), OCHRE)
		_box(parent, Vector3(3.4, 2.0, 3.4), Vector3(x, tower_height, z), TEAL)
		_box(parent, Vector3(5.2, 0.8, 4.2), Vector3(x + 5.2, 1.0, z - 3.0), RED_ROCK)


## Tower positions, heights and rotor hub poses of the wind farm bank.
static func _wind_farm_towers(placement: Dictionary) -> Array[Dictionary]:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var towers: Array[Dictionary] = []
	for row in range(2):
		for column in range(5):
			var x := -across * 0.30 + float(row) * across * 0.58
			var z := -along * 0.37 + float(column) * along * 0.185
			var tower_height := 48.0 + float((column + row) % 3) * 3.0
			# Face the rotor discs toward the road so the blades read from the
			# approach; columns start out of step so the bank never turns as one.
			var rotor_basis := Basis(Vector3.UP, deg_to_rad(58.0 + float(row) * 7.0))
			var hub := Vector3(x, tower_height, z) + rotor_basis.z * 1.8
			var start := float(row) * 0.3 + float(column) * 0.7
			towers.append({"x": x, "z": z, "height": tower_height,
				"hub": Transform3D(rotor_basis * Basis(Vector3(0, 0, 1), start), hub)})
	return towers


## The wind farm's ten three-blade rotors as one MultiMesh, posed at their
## fixed phases. The caller gives it the wind farm group's transform;
## CanyonSpectacles turns each rotor about its hub's local Z.
static func add_wind_farm_rotors(parent: Node3D, placement: Dictionary) -> MultiMeshInstance3D:
	var blade := BoxMesh.new()
	blade.size = Vector3(1.55, BLADE_LENGTH_M, 0.45)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(3):
		var arm := Basis(Vector3(0, 0, 1), float(index) * TAU / 3.0)
		surface.append_from(blade, 0, Transform3D(arm, arm.y * BLADE_LENGTH_M * 0.5))
	surface.set_material(_material(CREAM))
	var hubs: Array[Transform3D] = []
	for tower in _wind_farm_towers(placement):
		hubs.append(tower["hub"])
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = surface.commit()
	multimesh.instance_count = hubs.size()
	for index in range(hubs.size()):
		multimesh.set_instance_transform(index, hubs[index])
	var rotors := MultiMeshInstance3D.new()
	rotors.name = "WindFarmRotors"
	rotors.multimesh = multimesh
	rotors.set_meta(ROTOR_HUBS_META, hubs)
	parent.add_child(rotors)
	return rotors

static func _trestle(parent: Node3D, placement: Dictionary) -> void:
	var across := float(placement["across_m"])
	var along := float(placement["along_m"])
	var pier_x := across * 0.5 - 18.0
	# The lowest traffic-zone surface is local Y=1: 23 m above the resolved
	# road origin, exceeding the declared 22 m envelope. There are no braces,
	# hangers or cables below that plane.
	_box(parent, Vector3(across, 4.0, along * 0.55), Vector3(0, 3.0, 0), RED_ROCK)
	_box(parent, Vector3(across, 0.5, along * 0.58), Vector3(0, DECK_TOP_Y_M - 0.25, 0), CREAM)
	for z in [-along * 0.18, along * 0.18]:
		_box(parent, Vector3(across, 0.35, 0.35), Vector3(0, 5.75, z), DARK)
		_box(parent, Vector3(across, 0.8, 0.45), Vector3(0, 6.4, z), TEAL)
	for x in [-pier_x, pier_x]:
		# Full-height outside-corridor piers terminate in broad red-rock mesas.
		# Their feet are buried below the surrounding canyon, not suspended.
		_box(parent, Vector3(7.0, 61.0, 9.0), Vector3(x, -25.0, 0), CREAM)
		# The pier cap stops at the deck top so the track runs over it.
		_box(parent, Vector3(18.0, 6.0, 13.5), Vector3(x, DECK_TOP_Y_M - 3.0, 0), OCHRE)
		_box(parent, Vector3(24.0, 12.0, 13.0), Vector3(x, -52.0, 0), RED_ROCK)
		_box(parent, Vector3(32.0, 8.0, 13.5), Vector3(x, -61.0, 0), RED_ROCK)
		_box(parent, Vector3(3.0, 11.0, 0.6), Vector3(x, 7.5, along * 0.31), TEAL)
	# Three portal frames straddle the track and carry the upper chord, an
	# open freight silhouette with no lane braces. The train passes under.
	for x in [-pier_x * 0.55, 0.0, pier_x * 0.55]:
		for z in [-TRACK_SIDE_CLEAR_M, TRACK_SIDE_CLEAR_M]:
			_box(parent, Vector3(1.4, 8.5, 1.0), Vector3(x, DECK_TOP_Y_M + 4.25, z), TEAL)
		_box(parent, Vector3(2.0, 1.0, TRACK_SIDE_CLEAR_M * 2.0 + 1.0), Vector3(x, 13.5, 0), TEAL)
	_box(parent, Vector3(pier_x * 1.15, 1.5, 2.0), Vector3(0, 14.5, 0), TEAL)
	# A freight shed over each end of the track, closed at the bridge end, so
	# the train comes out of one and goes into the other.
	var half := across * 0.5
	for side in [-1.0, 1.0]:
		var center_x: float = side * (half - SHED_LENGTH_M * 0.5)
		for z in [-TRACK_SIDE_CLEAR_M, TRACK_SIDE_CLEAR_M]:
			_box(parent, Vector3(SHED_LENGTH_M, SHED_HEIGHT_M, 0.6), Vector3(center_x, DECK_TOP_Y_M + SHED_HEIGHT_M * 0.5, z), RED_ROCK)
		_box(parent, Vector3(0.8, SHED_HEIGHT_M, TRACK_SIDE_CLEAR_M * 2.0 + 0.6),
			Vector3(side * (half - 0.4), DECK_TOP_Y_M + SHED_HEIGHT_M * 0.5, 0), RED_ROCK)
		# The roof stops at the bridge end, inside the authored footprint.
		_box(parent, Vector3(SHED_LENGTH_M + 0.5, 0.8, TRACK_SIDE_CLEAR_M * 2.0 + 1.2),
			Vector3(center_x - side * 0.25, DECK_TOP_Y_M + SHED_HEIGHT_M + 0.4, 0), CREAM)
		_box(parent, Vector3(0.8, 1.2, TRACK_SIDE_CLEAR_M * 2.0 + 1.2),
			Vector3(side * (half - SHED_LENGTH_M), DECK_TOP_Y_M + SHED_HEIGHT_M - 0.6, 0), TEAL)
	parent.set_meta(FREIGHT_TRACK_META, {"deck_top_y": DECK_TOP_Y_M, "half_length": half,
		"open_half_length": half - SHED_LENGTH_M, "side_clear": TRACK_SIDE_CLEAR_M})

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
