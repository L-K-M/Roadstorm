class_name CanyonSpectacles
extends CourseSpectacleView

## Canyon Voltage's two spectacles, posed from the shared state (see
## CourseSpectacleView for the shared rules):
## - `canyon_voltage.sp.turbines` (continuous): the wind farm's ten rotors,
##   which the landmark builder keeps as one MultiMesh, turn once per
##   authored period about their hubs.
## - `canyon_voltage.sp.freight_train` (zone_event): a locomotive and six
##   container wagons cross the rail bridge's open track from the right-hand
##   freight shed into the left-hand one, at a constant speed that spans the
##   authored run. The trigger zone ends about 400 m before the bridge on a
##   straight that points at it, so the driver who triggered it sees the whole
##   crossing ahead. A car is drawn while it lies wholly on the bridge, sheds
##   included, so cars come out of one shed and go into the other and vanish
##   behind the sheds' closed outer ends. Hidden between runs. The track is
##   about 24.8 m over the road, above the authored clearance.
## Original procedural geometry; no text, logos or marks.

const COURSE_ID := "course.canyon_voltage"
const ROOT_NAME := "CanyonSpectacles"
const TURBINES_ID := "canyon_voltage.sp.turbines"
const TRAIN_ID := "canyon_voltage.sp.freight_train"
const BRIDGE_LANDMARK_ID := "canyon_voltage.lm.rail_bridge"
## Kind, mode and side each visual is built for; anything else is refused.
const EXPECTED := {
	TURBINES_ID: ["turbines", "continuous", "left"],
	TRAIN_ID: ["train", "zone_event", "overhead"],
}

const LOCOMOTIVE_LENGTH_M := 15.0
const WAGON_LENGTH_M := 13.0
const COUPLING_GAP_M := 1.0
const WAGONS := 6
const OCHRE := Color("#c98a45")
const RED_ROCK := Color("#a94f38")
const CREAM := Color("#f2d6a8")
const TEAL := Color("#20b8ad")
const DARK := Color("#28545a")
const STEEL := Color("#5b6670")
const CONTAINER_COLORS: Array[Color] = [Color("#20b8ad"), Color("#e46f5c"), Color("#f2d6a8"), Color("#e9b44c"), Color("#4f86c6"), Color("#a94f38")]

var _rotors: MultiMeshInstance3D = null
var _rotor_hubs: Array[Transform3D] = []
var _turbines_index := -1

var _train_index := -1
var _locomotive: MeshInstance3D = null
var _wagons: MultiMeshInstance3D = null
## Bridge group transform, the deck height and the track's open and full
## half lengths, in the bridge's local metres.
var _bridge := Transform3D.IDENTITY
var _deck_top_y := 0.0
var _open_half := 0.0
var _track_half := 0.0


## Builds the view from the Canyon resolution and frames, the landmark root
## (for the rail bridge's track) and the landmark-built rotor MultiMesh.
static func build(p_resolution: Variant, p_frames: Variant, p_landmark_root: Variant, p_rotors: Variant) -> Dictionary:
	var input := _course_input(COURSE_ID, p_resolution, p_frames)
	if not bool(input["ok"]):
		return _refuse(str(input["error"]))
	var records := _expected_records(input["resolution"], EXPECTED)
	if not bool(records["ok"]):
		return _refuse(str(records["error"]))
	if not p_rotors is MultiMeshInstance3D or not (p_rotors as Node).has_meta(CanyonLandmarkGeometry.ROTOR_HUBS_META):
		return _refuse("missing the landmark-built wind farm rotors")
	var bridge := _landmark_group(p_landmark_root, BRIDGE_LANDMARK_ID)
	if bridge == null or not bridge.has_meta(CanyonLandmarkGeometry.FREIGHT_TRACK_META):
		return _refuse("%s: the rail bridge has no freight track" % TRAIN_ID)
	var view := CanyonSpectacles.new()
	view.name = ROOT_NAME
	view._rotors = p_rotors
	view._rotor_hubs.assign(view._rotors.get_meta(CanyonLandmarkGeometry.ROTOR_HUBS_META))
	view._drive(view._rotors)
	var anchor := frame_at(p_frames, float(_landmark_record(input["resolution"], BRIDGE_LANDMARK_ID).get("anchor_s", 0.0)))
	var train := view._build_train(bridge, (records["records"] as Dictionary)[TRAIN_ID], anchor)
	if not bool(train["ok"]):
		view.free()
		return _refuse("%s: %s" % [TRAIN_ID, str(train["error"])])
	train.erase("ok")
	train["spectacle_id"] = TRAIN_ID
	var summary := {"course_id": COURSE_ID, "spectacles": [
		{"spectacle_id": TURBINES_ID, "rotors": view._rotor_hubs.size(), "landmark_built": true}, train]}
	view.set_meta(&"visual_only", true)
	view.set_meta(&"course_spectacle_summary", summary)
	return {"ok": true, "root": view, "summary": summary, "error": ""}


func _bind_subjects(p_state: CourseSpectacleState) -> Dictionary:
	_turbines_index = p_state.subject_index(TURBINES_ID)
	_train_index = p_state.subject_index(TRAIN_ID)
	if _turbines_index < 0 or _train_index < 0:
		return {"ok": false, "error": "spectacle state lacks a Canyon subject"}
	return {"ok": true, "error": ""}


func present(p_offset_s: float = 0.0) -> void:
	if _state == null:
		return
	_present_rotors(_state.phase_at(_turbines_index, p_offset_s))
	_present_train(_state.run_elapsed_s(_train_index, p_offset_s), _state.run_duration_s(_train_index))


func rotors() -> MultiMeshInstance3D:
	return _rotors


func locomotive() -> MeshInstance3D:
	return _locomotive


func wagons() -> MultiMeshInstance3D:
	return _wagons


## Total train length, front of the locomotive to the back of the last wagon.
static func train_length_m() -> float:
	return LOCOMOTIVE_LENGTH_M + float(WAGONS) * (WAGON_LENGTH_M + COUPLING_GAP_M)


## Bridge-local X of the locomotive's nose at a fraction of the run: it
## leaves the right-hand shed's opening at the start and the last wagon
## enters the left-hand one at the end.
func nose_x_at(p_fraction: float) -> float:
	return lerpf(_open_half, -_open_half - train_length_m(), clampf(p_fraction, 0.0, 1.0))


## Each car's centre in bridge-local X for a nose position, locomotive first.
static func car_centres(p_nose_x: float) -> Array[float]:
	var centres: Array[float] = [p_nose_x + LOCOMOTIVE_LENGTH_M * 0.5]
	var back := p_nose_x + LOCOMOTIVE_LENGTH_M
	for wagon in range(WAGONS):
		centres.append(back + COUPLING_GAP_M + WAGON_LENGTH_M * 0.5)
		back += COUPLING_GAP_M + WAGON_LENGTH_M
	return centres


func _present_rotors(p_phase: float) -> void:
	var spin := Basis(Vector3(0, 0, 1), TAU * fposmod(p_phase, 1.0))
	for index in range(_rotor_hubs.size()):
		var hub := _rotor_hubs[index]
		_rotors.multimesh.set_instance_transform(index, Transform3D(hub.basis * spin, hub.origin))


## `p_anchor` is the road frame under the bridge's anchor (`frame_at`); the
## track must clear the road there by at least the spectacle's authored
## clearance across the road's width.
func _build_train(p_bridge: Node3D, p_record: Dictionary, p_anchor: Dictionary) -> Dictionary:
	var track: Dictionary = p_bridge.get_meta(CanyonLandmarkGeometry.FREIGHT_TRACK_META)
	_bridge = p_bridge.transform
	_deck_top_y = float(track["deck_top_y"])
	_open_half = float(track["open_half_length"])
	_track_half = float(track["half_length"])
	if _open_half <= LOCOMOTIVE_LENGTH_M:
		return {"ok": false, "error": "the bridge leaves no open track"}
	# The track points straight over the road's centre and edges, through
	# the bridge's own transform, so a tilted bridge is measured as built.
	var road: Vector3 = p_anchor["position"]
	var over_road := _bridge.affine_inverse() * road
	var track_above_road := INF
	for offset in [-0.5, 0.0, 0.5]:
		var track_point := _bridge * Vector3(over_road.x + float(offset) * float(p_anchor["width_m"]), _deck_top_y, 0.0)
		track_above_road = minf(track_above_road, track_point.y - road.y)
	if track_above_road < float(p_record["clearance_m"]):
		return {"ok": false, "error": "the track is %.1f m over the road, under the %s m clearance" % [track_above_road, str(p_record["clearance_m"])]}
	_locomotive = MeshInstance3D.new()
	_locomotive.name = "FreightLocomotive"
	_locomotive.mesh = _locomotive_mesh()
	_locomotive.set_meta(&"spectacle_id", TRAIN_ID)
	_locomotive.visible = false
	add_child(_locomotive)
	var colors: Array[Color] = []
	for wagon in range(WAGONS):
		colors.append(CONTAINER_COLORS[wagon % CONTAINER_COLORS.size()])
	_wagons = _multimesh_instance("FreightWagons", _wagon_mesh(), colors)
	_wagons.visible = false
	var duration := float(p_record["duration_s"])
	var travel := _open_half * 2.0 + train_length_m()
	return {"ok": true, "cars": WAGONS + 1, "train_length_m": train_length_m(), "travel_m": travel,
		"speed_m_s": travel / duration, "track_above_road_m": track_above_road,
		"triangles": _triangles(_locomotive.mesh) + _triangles(_wagons.multimesh.mesh) * WAGONS}


func _present_train(p_elapsed_s: float, p_duration_s: float) -> void:
	var running := p_elapsed_s >= 0.0
	_locomotive.visible = running
	_wagons.visible = running
	if not running:
		return
	var centres := car_centres(nose_x_at(p_elapsed_s / p_duration_s))
	# A car is drawn while it lies wholly on the bridge, inside a shed or on
	# the open deck; past the bridge ends it is hidden behind the sheds'
	# closed outer ends.
	var heading := Basis(Vector3.UP, PI)
	var locomotive_x := centres[0]
	_locomotive.visible = absf(locomotive_x) <= _track_half - LOCOMOTIVE_LENGTH_M * 0.5
	_locomotive.transform = _bridge * Transform3D(heading, Vector3(locomotive_x, _deck_top_y, 0.0))
	for wagon in range(WAGONS):
		var x := centres[wagon + 1]
		var basis := heading if absf(x) <= _track_half - WAGON_LENGTH_M * 0.5 else heading.scaled(Vector3.ZERO)
		_wagons.multimesh.set_instance_transform(wagon, _bridge * Transform3D(basis, Vector3(x, _deck_top_y, 0.0)))


## Original diesel locomotive, 15 m long, nose along local +X before the
## view turns it to travel towards bridge -X; bottom at local Y 0.
static func _locomotive_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := LOCOMOTIVE_LENGTH_M * 0.5
	for x in [-half + 2.6, half - 2.6]:
		_append(tool, _box(Vector3(3.2, 0.8, 2.4)), Transform3D(Basis.IDENTITY, Vector3(x, 0.4, 0)), DARK)
	_append(tool, _box(Vector3(LOCOMOTIVE_LENGTH_M, 0.5, 3.1)), Transform3D(Basis.IDENTITY, Vector3(0, 1.05, 0)), STEEL)
	_append(tool, _box(Vector3(LOCOMOTIVE_LENGTH_M - 4.0, 3.0, 2.8)), Transform3D(Basis.IDENTITY, Vector3(-1.4, 2.8, 0)), OCHRE)
	_append(tool, _box(Vector3(LOCOMOTIVE_LENGTH_M - 4.2, 0.35, 2.9)), Transform3D(Basis.IDENTITY, Vector3(-1.4, 4.45, 0)), RED_ROCK)
	_append(tool, _box(Vector3(3.6, 3.6, 3.1)), Transform3D(Basis.IDENTITY, Vector3(half - 2.0, 3.1, 0)), OCHRE)
	_append(tool, _box(Vector3(3.7, 0.9, 3.15)), Transform3D(Basis.IDENTITY, Vector3(half - 2.0, 4.0, 0)), DARK)
	_append(tool, _box(Vector3(3.8, 0.3, 3.3)), Transform3D(Basis.IDENTITY, Vector3(half - 2.0, 5.05, 0)), RED_ROCK)
	_append(tool, _box(Vector3(LOCOMOTIVE_LENGTH_M - 0.4, 0.5, 3.2)), Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 0)), TEAL)
	tool.set_material(_tinted_material())
	return tool.commit()


## One flat wagon with a container, 13 m long; the container is white and
## takes the instance colour, the frame stays dark under any tint.
static func _wagon_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := WAGON_LENGTH_M * 0.5
	for x in [-half + 2.0, half - 2.0]:
		_append(tool, _box(Vector3(2.6, 0.8, 2.3)), Transform3D(Basis.IDENTITY, Vector3(x, 0.4, 0)), DARK)
	_append(tool, _box(Vector3(WAGON_LENGTH_M, 0.45, 2.9)), Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0)), DARK)
	_append(tool, _box(Vector3(WAGON_LENGTH_M - 0.8, 2.7, 2.6)), Transform3D(Basis.IDENTITY, Vector3(0, 2.6, 0)), Color.WHITE)
	_append(tool, _box(Vector3(WAGON_LENGTH_M - 0.7, 0.2, 2.7)), Transform3D(Basis.IDENTITY, Vector3(0, 4.0, 0)), Color(0.85, 0.85, 0.85))
	tool.set_material(_tinted_material())
	return tool.commit()
