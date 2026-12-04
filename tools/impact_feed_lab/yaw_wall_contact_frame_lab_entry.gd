extends SceneTree

const LabScript := preload("res://tools/impact_feed_lab/yaw_wall_contact_frame_lab.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "YawWallContactFrameLab"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
