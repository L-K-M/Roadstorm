extends SceneTree
## Deliberate contract failure: the showcase must have exactly three real cars.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := load("res://scenes/car_showcase.tscn") as PackedScene
	var showcase := scene.instantiate()
	root.add_child(showcase)
	await process_frame
	if showcase.cars.size() != 4:
		printerr("EXPECTED_FAILURE car count=", showcase.cars.size())
		quit(3)
		return
	printerr("FAILURE_PROBE_DID_NOT_FAIL")
	quit(1)
