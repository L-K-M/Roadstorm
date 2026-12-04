extends SceneTree

const LabScript := preload("res://tools/attributed_impact_lab/validate_attributed_impact_lab.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "AttributedImpactLab"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
