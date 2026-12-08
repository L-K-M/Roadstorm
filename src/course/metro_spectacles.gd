class_name MetroSpectacles
extends CourseSpectacleView

## Metro Sunset's continuous spectacle, posed from the shared state (see
## CourseSpectacleView for the shared rules):
## - `metro_sunset.sp.cargo_ship`: a sister of the ship berthed at the
##   container docks, built by the same MetroLandmarkGeometry.cargo_ship and
##   drawn as one vertex-coloured surface, sails a loop around the bay once
##   per authored period, its hull SHIP_DRAUGHT_M deep in the harbour water
##   (MetroLandmarkGeometry.HARBOUR_WATER_BELOW_DATUM_M under the docks road).
##
## Where it sails. The recipe stages the ship 200 m left of the ship approach
## section, but CourseHorizon's harbour sea only lies beside and beyond the
## docks sections: 200 m left of most of the approach is dry land. The loop
## is therefore laid out in the docks landmark's frame, in the open bay on
## the far side of the quay, with both legs parallel to it.
## tests/presentation/test_course_spectacles_world.gd checks, all the way
## round and for the whole hull with its raked bow, that it stays in water
## deep enough for its draught and at least DOCK_CLEARANCE_M from every
## mesh of the docks group.

const COURSE_ID := "course.metro_sunset"
const ROOT_NAME := "MetroSpectacles"
const SHIP_ID := "metro_sunset.sp.cargo_ship"
const DOCKS_LANDMARK_ID := "metro_sunset.lm.container_cranes"
## Kind, mode and side each visual is built for; anything else is refused.
const EXPECTED := {
	SHIP_ID: ["ship", "continuous", "left"],
}
## The loop in the docks landmark's local units (local X faces the road, so
## the quay and the bay beyond it lie towards -X; Z runs along the docks):
## the inner leg runs from LEG_START to LEG_END, the outer leg lies
## LANE_SPACING_M to its left (seaward), and the turns are half circles.
## The quay's water side is at local X -20. Round 1 ran a diagonal inner
## leg from (-34, -27) to (-79, -197), and its last turn swung the bow up to
## 9 m into the quay.
const LEG_START := Vector3(-60.0, 0.0, 0.0)
const LEG_END := Vector3(-60.0, 0.0, -140.0)
const LANE_SPACING_M := 100.0
## Least distance, in metres, between the hull (bow included) and the
## bounding box of any docks mesh, anywhere on the loop.
const DOCK_CLEARANCE_M := 15.0
## Gentle roll and pitch, as fractions of a turn of the loop phase.
const ROLL_DEG := 1.2
const PITCH_DEG := 0.4
const SWELLS_PER_LOOP := 12.0

var _ship: MeshInstance3D = null
var _ship_index := -1
var _docks := Transform3D.IDENTITY
var _waterline_y := 0.0
var _loop_m := 0.0


## Builds the view from the Metro resolution and frames and the landmark
## root (the docks the loop is laid out from).
static func build(p_resolution: Variant, p_frames: Variant, p_landmark_root: Variant) -> Dictionary:
	var input := _course_input(COURSE_ID, p_resolution, p_frames)
	if not bool(input["ok"]):
		return _refuse(str(input["error"]))
	var records := _expected_records(input["resolution"], EXPECTED)
	if not bool(records["ok"]):
		return _refuse(str(records["error"]))
	var docks := _landmark_group(p_landmark_root, DOCKS_LANDMARK_ID)
	var placement := _landmark_record(input["resolution"], DOCKS_LANDMARK_ID)
	if docks == null or placement.is_empty():
		return _refuse("%s: missing the container docks" % SHIP_ID)
	var view := MetroSpectacles.new()
	view.name = ROOT_NAME
	var ship := view._build_ship(docks, placement, (records["records"] as Dictionary)[SHIP_ID])
	var summary := {"course_id": COURSE_ID, "spectacles": [ship]}
	view.set_meta(&"visual_only", true)
	view.set_meta(&"course_spectacle_summary", summary)
	return {"ok": true, "root": view, "summary": summary, "error": ""}


func _bind_subjects(p_state: CourseSpectacleState) -> Dictionary:
	_ship_index = p_state.subject_index(SHIP_ID)
	if _ship_index < 0:
		return {"ok": false, "error": "spectacle state lacks the Metro ship"}
	return {"ok": true, "error": ""}


func present(p_offset_s: float = 0.0) -> void:
	if _state == null:
		return
	_present_ship(_state.phase_at(_ship_index, p_offset_s))


func ship_node() -> MeshInstance3D:
	return _ship


## World waterline height of the harbour the ship sails in.
func waterline_y() -> float:
	return _waterline_y


## Position (world, at the waterline) and horizontal heading on the loop at a
## fraction of one lap.
func loop_pose(p_fraction: float) -> Dictionary:
	var local := loop_local_pose(LEG_START, LEG_END, LANE_SPACING_M, p_fraction)
	var world := _docks * (local["position"] as Vector3)
	world.y = _waterline_y
	var flat := _docks.basis * (local["heading"] as Vector3)
	return {"position": world, "heading": Vector3(flat.x, 0.0, flat.z).normalized()}


## Position and heading, in the docks' local units, at a fraction of one lap
## of a loop whose inner leg runs from `p_start` to `p_end`, with the outer
## leg `p_spacing` to its left and half-circle turns.
static func loop_local_pose(p_start: Vector3, p_end: Vector3, p_spacing: float, p_fraction: float) -> Dictionary:
	var radius := p_spacing * 0.5
	var leg := p_start.distance_to(p_end)
	var direction := (p_end - p_start).normalized()
	var seaward := Vector3.UP.cross(direction)
	var along := fposmod(p_fraction, 1.0) * (2.0 * leg + PI * p_spacing)
	if along < leg:
		return {"position": p_start + direction * along, "heading": direction}
	if along < leg + PI * radius:
		var angle := (along - leg) / radius
		var center := p_end + seaward * radius
		return {"position": center - seaward * radius * cos(angle) + direction * radius * sin(angle),
			"heading": seaward * sin(angle) + direction * cos(angle)}
	if along < 2.0 * leg + PI * radius:
		return {"position": p_end + seaward * p_spacing - direction * (along - leg - PI * radius), "heading": -direction}
	var angle := (along - 2.0 * leg - PI * radius) / radius
	var center := p_start + seaward * radius
	return {"position": center + seaward * radius * cos(angle) - direction * radius * sin(angle),
		"heading": -seaward * sin(angle) - direction * cos(angle)}


func _build_ship(p_docks: Node3D, p_placement: Dictionary, p_record: Dictionary) -> Dictionary:
	var across := float(p_placement["across_m"])
	var along := float(p_placement["along_m"])
	_docks = p_docks.transform
	# The docks group stands at its road datum; the harbour water lies under it.
	_waterline_y = _docks.origin.y - MetroLandmarkGeometry.HARBOUR_WATER_BELOW_DATUM_M
	_loop_m = 2.0 * LEG_START.distance_to(LEG_END) + PI * LANE_SPACING_M
	var scratch := Node3D.new()
	MetroLandmarkGeometry.cargo_ship(scratch, 0.0, Vector3(0.0, 0.9 - MetroLandmarkGeometry.SHIP_DRAUGHT_M, 0.0), across, along)
	_ship = MeshInstance3D.new()
	_ship.name = "CargoShip"
	_ship.mesh = _merged_mesh(scratch)
	_ship.set_meta(&"spectacle_id", SHIP_ID)
	add_child(_ship)
	_present_ship(0.0)
	return {"spectacle_id": SHIP_ID, "loop_m": _loop_m, "speed_m_s": _loop_m / float(p_record["period_s"]),
		"waterline_y": _waterline_y, "draught_m": MetroLandmarkGeometry.SHIP_DRAUGHT_M,
		"hull_length_m": along * 0.58, "triangles": _triangles(_ship.mesh)}


func _present_ship(p_phase: float) -> void:
	var pose := loop_pose(p_phase)
	var heading: Vector3 = pose["heading"]
	# The mesh's bow is local +Z.
	var swell := TAU * p_phase * SWELLS_PER_LOOP
	var basis := Basis.looking_at(-heading, Vector3.UP) * Basis(Vector3.BACK, deg_to_rad(ROLL_DEG) * sin(swell)) \
		* Basis(Vector3.RIGHT, deg_to_rad(PITCH_DEG) * sin(swell * 0.7))
	_ship.transform = Transform3D(basis, pose["position"])
