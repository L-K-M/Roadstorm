extends SceneTree
## Headless entry point for the Riviera Run physical reference-lap laboratory.
## Prints RIVIERA_REFERENCE_LAP_CASE per case, RIVIERA_REFERENCE_LAP_SUMMARY
## and CHECKS_TOTAL/CHECKS_FAILED, then exits 0/1.  With
## `-- --summary-out=<path>` it writes the full summary JSON.


func _initialize() -> void:
	var driver := Node.new()
	driver.name = "RivieraReferenceLapDriver"
	driver.set_script(
		preload("res://tools/riviera_lab/riviera_reference_lap_driver.gd")
	)
	root.add_child.call_deferred(driver)
