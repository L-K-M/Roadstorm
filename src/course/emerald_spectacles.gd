class_name EmeraldSpectacles
extends CourseSpectacleView

## Emerald Rally's two spectacles, posed from the shared state (see
## CourseSpectacleView for the shared rules):
## - `emerald_rally.sp.helicopter` (tracking): an original light helicopter
##   leads the human the state tracks (the leading human in its zone), flying
##   LEAD_M ahead of that car along the road at the authored clearance, kept
##   inside the spectacle range. It flies in from above and to the left when
##   the state engages, hovers at the last target's place while the state
##   holds, and climbs away when it releases. Hidden while idle.
## - `emerald_rally.sp.cascade_flow` (continuous): foam streaks slide down
##   the cascade landmark's three tiers, FLOW_CYCLES times per authored period.
##
## The helicopter's follow motion is stepped once per committed tick from the
## state's samples and nothing else, so every camera and every replay of the
## same ticks sees the same flight; frames interpolate between the last two
## ticks. No text, registration or marks.

const COURSE_ID := "course.emerald_rally"
const ROOT_NAME := "EmeraldSpectacles"
const HELICOPTER_ID := "emerald_rally.sp.helicopter"
const CASCADE_ID := "emerald_rally.sp.cascade_flow"
const CASCADE_LANDMARK_ID := "emerald_rally.lm.cascade"
## Kind, mode and side each visual is built for; anything else is refused.
const EXPECTED := {
	HELICOPTER_ID: ["helicopter", "tracking", "overhead"],
	CASCADE_ID: ["waterfall", "continuous", "left"],
}
const FLOW_CYCLES := 2.0

## The helicopter flies this far ahead of its target along the road, so a
## chase camera sees it about 15 degrees above the horizon.
const LEAD_M := 100.0
## Fastest it moves along the road to keep its lead or reach a new target.
const MAX_SPEED_M_S := 90.0
## Seconds to fly in after the state engages, and to leave after release.
const ARRIVE_S := 2.0
const LEAVE_S := 3.0
## Where it arrives from and leaves to, relative to its place over the road.
const AWAY_LEFT_M := 120.0
const AWAY_RISE_M := 90.0
const HELICOPTER_SCALE := 1.4
## Local Y of the skids' underside, below the origin (unscaled).
const HELICOPTER_UNDERSIDE_M := 1.75
const ROTOR_TURNS_PER_S := 5.0
const NOSE_DOWN_DEG := 7.0
## A long gap in presented ticks (a test committing many ticks before one
## present) is stepped at most this many ticks; the rest only advance time.
const MAX_CATCH_UP_TICKS := 600

const AMBER := Color("#d99535")
const PALE_AMBER := Color("#f0c46a")
const DEEP_EMERALD := Color("#0d4438")
const GLASS := Color("#1f3d4a")
const DARK := Color("#2a3140")

var _helicopter_index := -1
var _helicopter: Node3D = null
var _rotor: MeshInstance3D = null
var _frames: Frames.FrameTable = null
var _from_s := 0.0
var _to_s := 0.0
var _clearance_m := 0.0
## Follow state, stepped once per committed tick.
var _tick := 0
var _station_m := 0.0
var _presence := 0.0
var _previous_pose := Transform3D.IDENTITY
var _pose := Transform3D.IDENTITY
var _previous_presence := 0.0


## Builds the view from the Emerald resolution and frames and the landmark
## root (for the cascade's water sheets).
static func build(p_resolution: Variant, p_frames: Variant, p_landmark_root: Variant) -> Dictionary:
	var input := _course_input(COURSE_ID, p_resolution, p_frames)
	if not bool(input["ok"]):
		return _refuse(str(input["error"]))
	var records := _expected_records(input["resolution"], EXPECTED)
	if not bool(records["ok"]):
		return _refuse(str(records["error"]))
	var view := EmeraldSpectacles.new()
	view.name = ROOT_NAME
	var flow := view._build_flow(_landmark_group(p_landmark_root, CASCADE_LANDMARK_ID), FLOW_CYCLES)
	if not bool(flow["ok"]):
		view.free()
		return _refuse("%s: %s" % [CASCADE_ID, str(flow["error"])])
	var helicopter := view._build_helicopter((records["records"] as Dictionary)[HELICOPTER_ID], p_frames)
	flow.erase("ok")
	flow["spectacle_id"] = CASCADE_ID
	var summary := {"course_id": COURSE_ID, "spectacles": [helicopter, flow]}
	view.set_meta(&"visual_only", true)
	view.set_meta(&"course_spectacle_summary", summary)
	return {"ok": true, "root": view, "summary": summary, "error": ""}


func _bind_subjects(p_state: CourseSpectacleState) -> Dictionary:
	_helicopter_index = p_state.subject_index(HELICOPTER_ID)
	_flow_index = p_state.subject_index(CASCADE_ID)
	if _helicopter_index < 0 or _flow_index < 0:
		return {"ok": false, "error": "spectacle state lacks an Emerald subject"}
	_reset_follow(p_state.tick())
	return {"ok": true, "error": ""}


func present(p_offset_s: float = 0.0) -> void:
	if _state == null:
		return
	_present_flow(_state.phase_at(_flow_index, p_offset_s))
	_advance_follow()
	_present_helicopter(p_offset_s)


func helicopter_node() -> Node3D:
	return _helicopter


## Committed follow state: station along the road, presence (0 away, 1 over
## the road) and the pose at the last committed tick.
func follow_state() -> Dictionary:
	return {"tick": _tick, "station_m": _station_m, "presence": _presence, "pose": _pose}


## Pose over the road at a station and presence, before interpolation.
func pose_at(p_station_m: float, p_presence: float) -> Transform3D:
	var frame := frame_at(_frames, p_station_m)
	var forward: Vector3 = frame["forward"]
	var over_road: Vector3 = frame["position"] + Vector3.UP * (_clearance_m + HELICOPTER_UNDERSIDE_M * HELICOPTER_SCALE)
	var away := over_road + (frame["left"] as Vector3) * AWAY_LEFT_M + Vector3.UP * AWAY_RISE_M
	var settle := smoothstep(0.0, 1.0, p_presence)
	var basis := Basis.looking_at(forward, Vector3.UP) * Basis(Vector3.RIGHT, -deg_to_rad(NOSE_DOWN_DEG) * settle)
	return Transform3D(basis.scaled(Vector3.ONE * HELICOPTER_SCALE), away.lerp(over_road, settle))


func _build_helicopter(p_record: Dictionary, p_frames: Frames.FrameTable) -> Dictionary:
	_frames = p_frames
	_from_s = float(p_record["from_s"])
	_to_s = float(p_record["to_s"])
	_clearance_m = float(p_record["clearance_m"])
	_helicopter = Node3D.new()
	_helicopter.name = "Helicopter"
	_helicopter.set_meta(&"spectacle_id", HELICOPTER_ID)
	_helicopter.visible = false
	add_child(_helicopter)
	var body := MeshInstance3D.new()
	body.name = "Airframe"
	body.mesh = _airframe_mesh()
	_helicopter.add_child(body)
	_rotor = MeshInstance3D.new()
	_rotor.name = "MainRotor"
	_rotor.mesh = _rotor_mesh()
	_rotor.position = Vector3(0.0, 1.55, 0.1)
	_helicopter.add_child(_rotor)
	_station_m = _from_s
	_pose = pose_at(_from_s, 0.0)
	_previous_pose = _pose
	return {"spectacle_id": HELICOPTER_ID, "lead_m": LEAD_M, "clearance_m": _clearance_m,
		"range_m": [_from_s, _to_s], "triangles": _triangles(body.mesh) + _triangles(_rotor.mesh)}


func _reset_follow(p_tick: int) -> void:
	_tick = p_tick
	_station_m = _from_s
	_presence = 0.0
	_previous_presence = 0.0
	_pose = pose_at(_station_m, 0.0)
	_previous_pose = _pose


## Steps the follow state once for every committed tick since the last
## present; a reset state (its tick went back) starts it over.
func _advance_follow() -> void:
	var tick := _state.tick()
	if tick < _tick:
		_reset_follow(tick)
		return
	var steps := mini(tick - _tick, MAX_CATCH_UP_TICKS)
	_tick = tick
	if steps <= 0:
		return
	var sample := _state.sample(HELICOPTER_ID)
	var dt := 1.0 / _state.tick_rate_hz()
	for _step in range(steps):
		_previous_presence = _presence
		_previous_pose = _pose
		if bool(sample["engaged"]):
			var goal := clampf(float(sample["target_progress_m"]) + LEAD_M, _from_s, _to_s)
			_station_m = goal if _presence <= 0.0 else move_toward(_station_m, goal, MAX_SPEED_M_S * dt)
			_presence = minf(1.0, _presence + dt / ARRIVE_S)
		else:
			_presence = maxf(0.0, _presence - dt / LEAVE_S)
		_pose = pose_at(_station_m, _presence)


func _present_helicopter(p_offset_s: float) -> void:
	_helicopter.visible = _presence > 0.0 or _previous_presence > 0.0
	if not _helicopter.visible:
		return
	var weight := clampf(1.0 + p_offset_s * _state.tick_rate_hz(), 0.0, 1.0)
	_helicopter.transform = _previous_pose.interpolate_with(_pose, weight)
	_rotor.rotation.y = fposmod((_state.clock_s() + p_offset_s) * ROTOR_TURNS_PER_S, 1.0) * TAU


## Original light helicopter, nose along local -Z, about 11 m long without
## the rotor; skids' underside at local Y -HELICOPTER_UNDERSIDE_M.
static func _airframe_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along_z := Basis(Vector3.RIGHT, PI * 0.5)
	_append(tool, _box(Vector3(2.1, 2.0, 4.2)), Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 0.2)), AMBER)
	_append(tool, _cone(1.05, 0.55, 1.6, 8), Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.0, -2.7)), GLASS)
	_append(tool, _box(Vector3(2.15, 0.5, 4.25)), Transform3D(Basis.IDENTITY, Vector3(0, -0.55, 0.2)), DEEP_EMERALD)
	_append(tool, _box(Vector3(1.4, 0.6, 2.2)), Transform3D(Basis.IDENTITY, Vector3(0, 1.3, 0.6)), PALE_AMBER)
	_append(tool, _cone(0.45, 0.18, 5.4, 6), Transform3D(along_z, Vector3(0, 0.45, 4.8)), AMBER)
	_append(tool, _box(Vector3(0.16, 1.7, 1.1)), Transform3D(Basis(Vector3.RIGHT, -0.3), Vector3(0, 1.05, 7.3)), DEEP_EMERALD)
	_append(tool, _box(Vector3(2.0, 0.12, 0.7)), Transform3D(Basis.IDENTITY, Vector3(0, 0.45, 6.8)), DEEP_EMERALD)
	_append(tool, _cone(0.75, 0.75, 0.08, 10), Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0.22, 1.2, 7.4)), DARK)
	for side in [-1.0, 1.0]:
		_append(tool, _box(Vector3(0.14, 0.14, 4.6)), Transform3D(Basis.IDENTITY, Vector3(side * 1.25, -1.68, 0.1)), DARK)
		for z in [-1.0, 1.2]:
			_append(tool, _box(Vector3(0.1, 0.9, 0.1)), Transform3D(Basis(Vector3.BACK, side * 0.35), Vector3(side * 1.1, -1.2, z)), DARK)
	tool.set_material(_tinted_material())
	return tool.commit()


## Hub, mast and two blades in the rotor disc (local XZ), spun about Y.
static func _rotor_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append(tool, _cone(0.22, 0.22, 0.6, 8), Transform3D(Basis.IDENTITY, Vector3(0, 0.0, 0)), DARK)
	_append(tool, _box(Vector3(11.0, 0.08, 0.36)), Transform3D(Basis.IDENTITY, Vector3(0, 0.3, 0)), DARK)
	_append(tool, _box(Vector3(0.6, 0.1, 0.4)), Transform3D(Basis.IDENTITY, Vector3(5.2, 0.32, 0)), PALE_AMBER)
	_append(tool, _box(Vector3(0.6, 0.1, 0.4)), Transform3D(Basis.IDENTITY, Vector3(-5.2, 0.32, 0)), PALE_AMBER)
	tool.set_material(_tinted_material())
	return tool.commit()
