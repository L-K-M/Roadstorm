extends SceneTree
## Probe lab for the registry runner's own checks (`ci.sh labs`).
##
## Modes (`-- --mode=<mode>`):
##   user-dir      print `LABS_USER_DIR <OS.get_user_data_dir()>` and exit 0.
##                 The runner starts each lab with a private user:// directory
##                 and checks with this mode, before any lab runs, that two labs
##                 see different directories and neither is the default one.
##   hang          print a passing summary line, then never quit. The runner's
##                 watchdog must stop it, and the stopped run must be judged a
##                 failure whatever exit status a registry entry names.
##   engine-error  print a passing summary line, raise one engine error and
##                 exit 0. The run must be judged a failure for the error line.
##   allowed-errors
##                 print a passing summary line, raise two different
##                 deliberate engine errors and exit 0. The runner judges it
##                 against error allowances that name both lines, only one,
##                 one line too many, or one line twice.
##
## Usage:
##   godot --headless --path <project> --script res://tools/ci/scripts/labs_judge_probe.gd -- --mode=user-dir


func _initialize() -> void:
	var mode := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--mode="):
			mode = argument.trim_prefix("--mode=")
	match mode:
		"user-dir":
			print("LABS_USER_DIR ", OS.get_user_data_dir())
			quit(0)
		"hang":
			print("CHECKS_TOTAL=1 CHECKS_FAILED=0")
		"engine-error":
			print("CHECKS_TOTAL=1 CHECKS_FAILED=0")
			push_error("labs judge probe: deliberate engine error")
			quit(0)
		"allowed-errors":
			print("CHECKS_TOTAL=1 CHECKS_FAILED=0")
			push_error("labs judge probe: deliberate allowed error A")
			push_error("labs judge probe: deliberate allowed error B 42")
			quit(0)
		_:
			printerr("labs judge probe: --mode=user-dir|hang|engine-error|allowed-errors is required")
			quit(2)
