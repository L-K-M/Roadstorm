extends SceneTree

const Checks = preload("res://tools/pending_result_reconcile_lab/pending_result_reconcile_checks.gd")


func _initialize() -> void:
	var intentional_failure := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional_failure = true
		else:
			push_error("unknown pending result reconcile argument: " + argument)
			quit(2)
			return
	var summary := Checks.new().run(intentional_failure)
	quit(0 if summary["pass"] else 1)
