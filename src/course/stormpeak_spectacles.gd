class_name StormpeakSpectacles
extends CourseSpectacleView

## Stormpeak Finale's two continuous spectacles, posed from the shared state
## (see CourseSpectacleView for the shared rules):
## - `stormpeak_finale.sp.spillway`: foam streaks slide down the dam's three
##   spillway lanes, FLOW_CYCLES times per authored period.
## - `stormpeak_finale.sp.turbines`: the three rotors the landmark builder
##   mounts on the turbine ridge, one turn per authored period.
## No text or marks.

const COURSE_ID := "course.stormpeak_finale"
const ROOT_NAME := "StormpeakSpectacles"
const SPILLWAY_ID := "stormpeak_finale.sp.spillway"
const TURBINES_ID := "stormpeak_finale.sp.turbines"
const DAM_LANDMARK_ID := "stormpeak_finale.lm.dam"
## Kind, mode and side each visual is built for; anything else is refused.
const EXPECTED := {
	SPILLWAY_ID: ["waterfall", "continuous", "left"],
	TURBINES_ID: ["turbines", "continuous", "left"],
}
const FLOW_CYCLES := 2.0

var _turbines: StormpeakTurbineAnimation = null
var _turbines_index := -1


## Builds the view from the Stormpeak resolution and frames, the landmark
## root (for the dam's spillway lanes) and the landmark-built turbine rotors.
static func build(p_resolution: Variant, p_frames: Variant, p_landmark_root: Variant, p_turbines: Variant) -> Dictionary:
	var input := _course_input(COURSE_ID, p_resolution, p_frames)
	if not bool(input["ok"]):
		return _refuse(str(input["error"]))
	var records := _expected_records(input["resolution"], EXPECTED)
	if not bool(records["ok"]):
		return _refuse(str(records["error"]))
	if not p_turbines is StormpeakTurbineAnimation:
		return _refuse("missing the landmark-built turbine rotors")
	var view := StormpeakSpectacles.new()
	view.name = ROOT_NAME
	var flow := view._build_flow(_landmark_group(p_landmark_root, DAM_LANDMARK_ID), FLOW_CYCLES)
	if not bool(flow["ok"]):
		view.free()
		return _refuse("%s: %s" % [SPILLWAY_ID, str(flow["error"])])
	view._turbines = p_turbines
	view._drive(view._turbines)
	flow.erase("ok")
	flow["spectacle_id"] = SPILLWAY_ID
	var summary := {"course_id": COURSE_ID, "spectacles": [flow,
		{"spectacle_id": TURBINES_ID, "rotors": view._turbines.get_child_count(), "landmark_built": true}]}
	view.set_meta(&"visual_only", true)
	view.set_meta(&"course_spectacle_summary", summary)
	return {"ok": true, "root": view, "summary": summary, "error": ""}


func _bind_subjects(p_state: CourseSpectacleState) -> Dictionary:
	_flow_index = p_state.subject_index(SPILLWAY_ID)
	_turbines_index = p_state.subject_index(TURBINES_ID)
	if _flow_index < 0 or _turbines_index < 0:
		return {"ok": false, "error": "spectacle state lacks a Stormpeak subject"}
	return {"ok": true, "error": ""}


func present(p_offset_s: float = 0.0) -> void:
	if _state == null:
		return
	_present_flow(_state.phase_at(_flow_index, p_offset_s))
	_turbines.present(_state.phase_at(_turbines_index, p_offset_s))


func turbines() -> StormpeakTurbineAnimation:
	return _turbines
