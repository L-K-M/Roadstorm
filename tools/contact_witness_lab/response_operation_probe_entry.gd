extends SceneTree

const LabScript := preload("res://tools/contact_witness_lab/response_operation_probe.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "ResponseOperationProbe"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
