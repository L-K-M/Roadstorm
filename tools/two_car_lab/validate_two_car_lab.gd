extends SceneTree
## Headless entry point for the M1.8 two-car integration laboratory.
##
## Run from an isolated scratch project copy after a headless import:
##   godot --headless --fixed-fps 60 --path <scratch> \
##       --script res://tools/two_car_lab/validate_two_car_lab.gd
##
## Prints `TWO_CAR_LAB_RESULT` per case and a final `TWO_CAR_LAB_SUMMARY`
## line. Exit code 0 means every case passed; 1 means at least one failed.


func _initialize() -> void:
	var driver := Node.new()
	driver.name = "TwoCarLabDriver"
	driver.set_script(
		preload("res://tools/two_car_lab/two_car_lab_driver.gd")
	)
	# The root is still setting up children during _initialize(); defer the add.
	root.add_child.call_deferred(driver)
