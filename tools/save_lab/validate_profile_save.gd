extends SceneTree
## Entry point for the pinned headless profile save lab.

const Checks = preload("res://tools/save_lab/profile_save_checks.gd")


func _initialize() -> void:
	var intentional_failure := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional_failure = true
		else:
			push_error("unknown profile save lab argument: " + argument)
			quit(2)
			return
	var checks := Checks.new()
	var summary := checks.run_all(intentional_failure)
	quit(0 if summary["pass"] else 1)
