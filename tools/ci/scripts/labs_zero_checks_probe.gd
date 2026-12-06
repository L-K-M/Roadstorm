extends SceneTree
## Deliberately vacuous lab for the registry runner's proof (`ci.sh labs`).
##
## It exits 0 and reports that it ran zero checks, which is how a drifted lab
## can look healthy when only its exit status is read. `ci.sh labs` requires
## each registered lab's summary marker, and its proof runs this script against
## the usual `CHECKS_TOTAL=<positive> CHECKS_FAILED=0` marker to show that such
## a run is judged a failure. A second, positive control requires the zero
## count it does print, so the proof cannot pass by failing everything.
##
## Usage:
##   godot --headless --path <project> --script res://tools/ci/scripts/labs_zero_checks_probe.gd
##   echo $?   # 0, and the log says CHECKS_TOTAL=0


func _initialize() -> void:
	print("CHECKS_TOTAL=0 CHECKS_FAILED=0")
	quit(0)
