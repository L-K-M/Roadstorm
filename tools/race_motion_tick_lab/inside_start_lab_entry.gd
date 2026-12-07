extends SceneTree

const LabScript := preload("res://tools/race_motion_tick_lab/inside_start_lab.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "InsideStartLab"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
