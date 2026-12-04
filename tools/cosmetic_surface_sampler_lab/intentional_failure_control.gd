extends SceneTree

func _initialize() -> void:
	push_error("INTENTIONAL_FAILURE_CONTROL")
	quit(0)
