extends SceneTree
## Pinned-engine entry for J27 controlled MotorBodyAdapter support cases.
const Driver = preload("res://tools/support_lab/ground_adapter_driver.gd")

func _initialize() -> void:
	var driver := Node.new()
	driver.name = "GroundAdapterDriver"
	driver.set_script(Driver)
	root.add_child.call_deferred(driver)
