extends SceneTree

const LabScript := preload("res://tools/contact_witness_lab/trace_parity_probe.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "TraceParityProbe"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
