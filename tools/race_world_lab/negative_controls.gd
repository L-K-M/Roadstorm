extends SceneTree
## Deliberate negative controls: each corruption must be detected.

const RaceScene := preload("res://scenes/race.tscn")

var failures: Array[String] = []
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _run() -> void:
	var world := RaceScene.instantiate() as RaceWorld
	root.add_child(world)
	await process_frame
	world.set_physics_process(false)
	world.set_lab_driver(true)
	world.advance_fixed_tick()
	# Corrupt one visual while leaving simulation authority intact.
	var human := world._car_nodes[world.HUMAN_ID] as Node3D
	human.global_position += Vector3(50, 0, 0)
	var expected: Transform3D = world.visual_pose_for(world.HUMAN_ID)
	check(human.global_position.distance_to(expected.origin) > 1.0, "transform parity detects displaced visual")
	human.global_transform = expected
	check(human.global_position.distance_to(world.visual_pose_for(world.HUMAN_ID).origin) < 1.0e-6, "restored transform passes parity")
	# Duplicate course ownership must be visible to the audit.
	var duplicate_course := world.course_root.duplicate() as Node3D
	world.add_child(duplicate_course)
	check(world.ownership_report()["course_instances"] == 2, "ownership audit detects duplicate course")
	duplicate_course.free()
	check(world.ownership_report()["course_instances"] == 1, "ownership audit recovers after removal")
	# A second camera must be detected, including only one being current.
	var extra_camera := Camera3D.new()
	world.add_child(extra_camera)
	check(world.ownership_report()["cameras"] == 2, "ownership audit detects second camera")
	check(world.ownership_report()["current_cameras"] == 1, "second camera is not current")
	extra_camera.free()
	# Pause isolation negative: retained input must not advance state.
	world.toggle_pause()
	world._held = world._lab_command()
	world._clear_held_input()
	var before: int = world._ticks_advanced
	world.advance_fixed_tick()
	check(world._ticks_advanced == before, "paused world refuses to advance")
	# Menu/rematch wrong-state refusals remain explicit.
	check(not world.rematch(), "rematch refused outside results")
	check(world.flow.snapshot()["state_name"] == "racing", "refused rematch preserves flow")
	var passed := failures.is_empty()
	print("RACE_WORLD_NEGATIVE_CONTROLS ", JSON.stringify({"pass": passed, "checks": checks, "checks_failed": failures.size(), "failures": failures}))
	quit(0 if passed else 1)
