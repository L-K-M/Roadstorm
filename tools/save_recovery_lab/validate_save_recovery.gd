extends SceneTree

const Checks = preload("res://tools/save_recovery_lab/recovery_checks.gd")

func _initialize() -> void:
	var intentional_failure := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional_failure = true
		else:
			push_error("unknown save recovery argument: " + argument)
			quit(2)
			return
	var summary := Checks.new().run_all(intentional_failure)
	quit(0 if summary["pass"] else 1)
