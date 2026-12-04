extends SceneTree

const LabScript := preload("res://tools/impact_feed_lab/validate_impact_feed_lab.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "ImpactFeedLab"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
