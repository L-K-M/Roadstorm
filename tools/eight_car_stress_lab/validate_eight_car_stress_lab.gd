extends SceneTree
## Headless entry point for the M3.4 eight-car physics stress laboratory.
##
## Run from an isolated scratch project copy after a headless import:
##   godot --headless --fixed-fps 60 --path <scratch> \
##       --script res://tools/eight_car_stress_lab/validate_eight_car_stress_lab.gd
##
## Prints `EIGHT_CAR_STRESS_RESULT` per case and a final
## `EIGHT_CAR_STRESS_SUMMARY` line. Exit code 0 means every case passed; 1
## means at least one failed.


func _initialize() -> void:
	var driver := Node.new()
	driver.name = "EightCarStressDriver"
	driver.set_script(
		preload("res://tools/eight_car_stress_lab/eight_car_stress_lab_driver.gd")
	)
	# The root is still setting up children during _initialize(); defer the add.
	root.add_child.call_deferred(driver)
