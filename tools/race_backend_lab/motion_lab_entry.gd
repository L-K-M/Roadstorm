extends SceneTree

const DriverScript = preload("res://tools/race_backend_lab/motion_lab_driver.gd")

func _initialize() -> void:
	var driver := Node.new()
	driver.name = "MotionLabDriver"
	driver.set_script(DriverScript)
	root.add_child.call_deferred(driver)
