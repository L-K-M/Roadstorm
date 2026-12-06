extends SceneTree
## Windowed entry point. Refuses the headless dummy renderer before building.

const LabScript := preload("res://tools/four_view_budget_lab/four_view_budget_lab.gd")
var _lab: FourViewBudgetLab
var _holder: Node3D
var _frames := 120
var _case := "four_view"
var _expect_failure := false
var _revision := "unknown"
var _course := ""


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		_print_unavailable()
		quit(0)
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--frames="):
			_frames = int(argument.trim_prefix("--frames="))
		elif argument.begins_with("--case="):
			_case = argument.trim_prefix("--case=")
		elif argument == "--expect-failure":
			_expect_failure = true
		elif argument.begins_with("--revision="):
			_revision = argument.trim_prefix("--revision=")
		elif argument.begins_with("--course="):
			_course = argument.trim_prefix("--course=")
	if _case not in ["four_view", "one_view"]:
		push_error("unknown --case: " + _case)
		quit(2)
		return
	_lab = LabScript.new()
	_holder = Node3D.new()
	_holder.name = "FourViewBudgetLab"
	root.add_child.call_deferred(_holder)
	_run.call_deferred()


func _run() -> void:
	if not _lab.setup(_holder, _frames, _case, _expect_failure, _revision, _course):
		print("FOUR_VIEW_BUDGET_RESULT " + JSON.stringify(_lab.result()))
		quit(1)
		return
	_capture_loop.call_deferred()


func _capture_loop() -> void:
	while _lab.samples.size() < _lab.requested_frames:
		await process_frame
		_lab.capture_frame()
	var result := _lab.result()
	print("FOUR_VIEW_BUDGET_RESULT " + JSON.stringify(result))
	quit(0 if result["pass"] else 1)


func _print_unavailable() -> void:
	print("FOUR_VIEW_BUDGET_RESULT " + JSON.stringify({
		"schema": "roadstorm.four_view_budget.result.v1",
		"real_renderer": false,
		"render_path": "none",
		"diagnostic": "no_real_renderer: --headless uses Godot's dummy renderer; no frame time, draw calls or triangles were measured",
		"pass": false,
		"m3_4_acceptance": false,
		"m3_5_acceptance": false,
	}))
