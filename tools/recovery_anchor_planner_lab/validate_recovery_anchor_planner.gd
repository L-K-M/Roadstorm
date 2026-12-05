extends SceneTree

const ChecksScript = preload(
	"res://tools/recovery_anchor_planner_lab/recovery_anchor_planner_checks.gd"
)


func _initialize() -> void:
	var checks := ChecksScript.new()
	var summary: Dictionary = checks.run_all()
	print("RECOVERY_ANCHOR_PLANNER_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])
	quit(0 if bool(summary["pass"]) else 1)
