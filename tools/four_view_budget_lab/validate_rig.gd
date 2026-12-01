extends SceneTree
## Structural one/three/four-player check. No frame is rendered or measured.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var rig := load("res://src/presentation/four_view_rig.gd").new() as FourViewRig
	holder.add_child(rig)
	var passed := true
	for count in [1, 3, 4]:
		if not rig.configure(Vector2(1920, 1080), count, 1.0, 1.0):
			passed = false
		if rig.viewports.size() != count or rig.camera_rigs.size() != count:
			passed = false
		if count == 3:
			passed = passed and rig.plan.has_spare and rig.plan.spare == Rect2(960, 540, 960, 540)
			passed = passed and not rig.snapshot()["spare_rendered"]
		if count == 4:
			passed = passed and not rig.plan.has_spare
			for rect in rig.plan.viewports:
				passed = passed and rect.size == Vector2(960, 540)
	if rig.configure(Vector2(100, 100), 4):
		passed = false
	print("FOUR_VIEW_RIG_STRUCTURAL " + JSON.stringify({"pass": passed, "real_renderer": false, "frames_rendered": 0}))
	quit(0 if passed else 1)
