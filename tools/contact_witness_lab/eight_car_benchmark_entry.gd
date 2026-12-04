extends SceneTree

const LabScript := preload("res://tools/contact_witness_lab/eight_car_benchmark.gd")

func _initialize() -> void:
	var lab := Node.new()
	lab.name = "EightCarBenchmark"
	lab.set_script(LabScript)
	root.add_child.call_deferred(lab)
