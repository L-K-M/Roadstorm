extends SceneTree
## Deliberate wrong-expectation control. The real validator must reject this
## invocation with rc 3; the shell runner treats any other result as a failure.

const ObjContract := preload("res://tools/car_visual_lab/obj_contract.gd")


func _initialize() -> void:
	var result := ObjContract.read_and_parse("res://assets/cars/starter/comet/comet_lod0.obj")
	if bool(result.get("ok", false)):
		print("CAR_VISUAL_FAILURE_PROBE expected_failure=true pass=false")
		quit(3)
	else:
		print("CAR_VISUAL_FAILURE_PROBE expected_failure=true pass=true")
		quit(0)
