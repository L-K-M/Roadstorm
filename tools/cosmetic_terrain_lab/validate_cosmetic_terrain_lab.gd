extends SceneTree

const Checks := preload("res://tools/cosmetic_terrain_lab/cosmetic_terrain_lab_checks.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var checks := Checks.new()
	var summary: Dictionary = await checks.run_all()
	if int(summary["checks"]) == 0:
		summary["pass"] = false
	print("COSMETIC_TERRAIN_SUMMARY ", JSON.stringify(summary))
	quit(0 if bool(summary["pass"]) else 1)
