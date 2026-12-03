extends SceneTree
## Deliberate nonzero exit proves the lab's failure channel is live.

func _initialize() -> void:
	print("SAVE_RECOVERY_FAILURE_PROBE deliberate failure rc=3")
	quit(3)
