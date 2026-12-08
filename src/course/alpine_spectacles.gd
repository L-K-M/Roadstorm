class_name AlpineSpectacles
extends CourseSpectacleView

## Alpine Switchback's two continuous spectacles, posed from the shared state
## (see CourseSpectacleView for the shared rules):
## - `alpine_switchback.sp.waterfall_flow`: foam streaks slide down the
##   waterfall landmark's water sheet, FLOW_CYCLES times per authored period.
## - `alpine_switchback.sp.cable_cars`: the two cabins the landmark builder
##   hangs on the cable line, one round trip per authored period. They keep
##   the clearance the builder checked over their whole travel.
## Nothing is added over the road; no text or marks.

const COURSE_ID := "course.alpine_switchback"
const ROOT_NAME := "AlpineSpectacles"
const WATERFALL_ID := "alpine_switchback.sp.waterfall_flow"
const CABLE_CARS_ID := "alpine_switchback.sp.cable_cars"
const WATERFALL_LANDMARK_ID := "alpine_switchback.lm.waterfall"
## Kind, mode and side each visual is built for; anything else is refused.
const EXPECTED := {
	WATERFALL_ID: ["waterfall", "continuous", "left"],
	CABLE_CARS_ID: ["cable_car", "continuous", "overhead"],
}
const FLOW_CYCLES := 2.0

var _cable_cars: AlpineCableCarAnimation = null
var _cable_cars_index := -1


## Builds the view from the Alpine resolution and frames, the landmark root
## (for the waterfall's water sheet) and the landmark-built cable cars.
static func build(p_resolution: Variant, p_frames: Variant, p_landmark_root: Variant, p_cable_cars: Variant) -> Dictionary:
	var input := _course_input(COURSE_ID, p_resolution, p_frames)
	if not bool(input["ok"]):
		return _refuse(str(input["error"]))
	var records := _expected_records(input["resolution"], EXPECTED)
	if not bool(records["ok"]):
		return _refuse(str(records["error"]))
	if not p_cable_cars is AlpineCableCarAnimation:
		return _refuse("missing the landmark-built cable cars")
	var view := AlpineSpectacles.new()
	view.name = ROOT_NAME
	var flow := view._build_flow(_landmark_group(p_landmark_root, WATERFALL_LANDMARK_ID), FLOW_CYCLES)
	if not bool(flow["ok"]):
		view.free()
		return _refuse("%s: %s" % [WATERFALL_ID, str(flow["error"])])
	view._cable_cars = p_cable_cars
	view._drive(view._cable_cars)
	flow.erase("ok")
	flow["spectacle_id"] = WATERFALL_ID
	var summary := {"course_id": COURSE_ID, "spectacles": [flow,
		{"spectacle_id": CABLE_CARS_ID, "cabins": view._cable_cars.cabin_positions().size(), "landmark_built": true}]}
	view.set_meta(&"visual_only", true)
	view.set_meta(&"course_spectacle_summary", summary)
	return {"ok": true, "root": view, "summary": summary, "error": ""}


func _bind_subjects(p_state: CourseSpectacleState) -> Dictionary:
	_flow_index = p_state.subject_index(WATERFALL_ID)
	_cable_cars_index = p_state.subject_index(CABLE_CARS_ID)
	if _flow_index < 0 or _cable_cars_index < 0:
		return {"ok": false, "error": "spectacle state lacks an Alpine subject"}
	return {"ok": true, "error": ""}


func present(p_offset_s: float = 0.0) -> void:
	if _state == null:
		return
	_present_flow(_state.phase_at(_flow_index, p_offset_s))
	_cable_cars.present(_state.phase_at(_cable_cars_index, p_offset_s))


func cable_cars() -> AlpineCableCarAnimation:
	return _cable_cars
