extends SceneTree

const LabScript := preload("res://tools/race_motion_tick_lab/final_reuse_lab.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "FinalReuseLab"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
