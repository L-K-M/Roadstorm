extends SceneTree

const LabScript := preload("res://tools/race_motion_tick_lab/race_motion_tick_lab.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "RaceMotionTickLab"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
