extends SceneTree

const LabScript := preload("res://tools/race_motion_tick_lab/wall_slide_lab.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "WallSlideLab"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
