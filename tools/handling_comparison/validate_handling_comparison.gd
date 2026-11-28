extends SceneTree
## Headless entry point for the M1.7 handling-comparison laboratory.
##
## Use tools/handling_comparison/run_validation.sh, which stages a private
## frozen project copy, imports it, serializes pinned Godot invocations on the
## shared coordinator lock and requires this validator plus the deliberate
## failure probe.
##
## Prints HANDLING_COMPARISON_CASE per case, HANDLING_COMPARISON_SUMMARY and
## CHECKS_TOTAL/CHECKS_FAILED, then exits 0/1. With
## `-- --summary-out=<path>` it writes the full summary JSON.


func _initialize() -> void:
	var driver := Node.new()
	driver.name = "HandlingComparisonLabDriver"
	driver.set_script(
		preload("res://tools/handling_comparison/handling_comparison_lab.gd")
	)
	root.add_child.call_deferred(driver)
