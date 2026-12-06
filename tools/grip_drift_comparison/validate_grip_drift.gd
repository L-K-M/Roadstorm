extends SceneTree
## Headless entry point for the J39 grip/drift comparison laboratory.
##
##   godot --headless --fixed-fps 60 --path <project> \
##     --script res://tools/grip_drift_comparison/validate_grip_drift.gd \
##     -- --mode=quick|full [--proposals] [--no-jolt] [--summary-out=<path>]
##     [--intentional-failure]
##
## Prints one GRIP_DRIFT_CASE line per case, GRIP_DRIFT_CELL lines per
## comparison cell and `GRIP_DRIFT_SUMMARY {"checks":N,"failed":M,...}`, then
## exits 0 when every check passed and 1 otherwise. The intentional-failure
## path always exits 1.


func _initialize() -> void:
	var lab := Node.new()
	lab.name = "GripDriftLab"
	lab.set_script(preload("res://tools/grip_drift_comparison/grip_drift_lab.gd"))
	root.add_child.call_deferred(lab)
