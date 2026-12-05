extends SceneTree
## Headless entry point for the deterministic open-grid approach checks.
## Also performs a real downward Jolt ray when the project physics engine runs.

const Checks := preload("res://tools/open_grid_geometry_lab/open_grid_geometry_checks.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var summary: Dictionary = await Checks.new().run_all(self)
	print("OPEN_GRID_GEOMETRY_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["checks_failed"])
	quit(0 if bool(summary["pass"]) else 1)
