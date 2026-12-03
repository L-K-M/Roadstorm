extends SceneTree
## Focused headless checks of the real race scene, using the scene's explicit
## fixed-step entry point rather than waiting for wall-clock animation.

const RaceScene := preload("res://scenes/race.tscn")
const Simulation := preload("res://src/race/race_simulation.gd")

class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)
	func equal(actual: Variant, expected: Variant, message: String) -> void:
		check(actual == expected, "%s (got %s expected %s)" % [message, str(actual), str(expected)])
	func result() -> Dictionary:
		return {"case": name, "pass": failures.is_empty(), "checks": checks, "checks_failed": failures.size(), "failures": failures.duplicate()}

var world: RaceWorld
var results: Array[Dictionary] = []
var final_ownership: Dictionary = {}
var menu_transition_expected := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	world = RaceScene.instantiate() as RaceWorld
	world.set_physics_process(false)
	root.add_child(world)
	current_scene = world
	await process_frame
	await process_frame
	world.set_physics_process(false)
	var restored: Dictionary = Simulation.restore_initial(world.simulation.initial_state(),
		world.progress, world.simulation.tuning_by_id)
	if not bool(restored.get("ok", false)):
		push_error("race world lab could not restore the grid: " + str(restored.get("error", "")))
		quit(2)
		return
	world.simulation = restored["simulation"]
	world._ticks_advanced = 0
	world._previous_poses = world._snapshot_poses()
	world._current_poses = world._snapshot_poses()
	world._update_presentation(0.0)
	if world.setup_error.is_empty():
		results.append(_ownership())
		results.append(_countdown_and_parity())
		results.append(_pause_and_focus())
		results.append(_finish_rematch())
		if menu_transition_expected:
			results.append(await _menu_scene_transition())
	else:
		var c := Case.new()
		c.name = "scene_setup"
		c.check(false, world.setup_error)
		results.append(c.result())
	var checks := 0
	var failures := 0
	for result in results:
		print("RACE_WORLD_LAB_CASE ", JSON.stringify(result))
		checks += int(result["checks"])
		failures += int(result["checks_failed"])
	var summary := {"schema": "roadstorm.race_world_lab.summary.v1", "pass": failures == 0,
		"cases": results.size(), "cases_passed": results.filter(func(row: Dictionary) -> bool: return bool(row["pass"])).size(),
		"checks": checks, "checks_failed": failures, "ownership": final_ownership,
		"source_sha": OS.get_environment("RACEWORLD_SOURCE_SHA"), "case_results": results}
	print("RACE_WORLD_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures)
	var out := _argument("--summary-out=")
	if not out.is_empty():
		var file := FileAccess.open(out, FileAccess.WRITE)
		if file == null:
			push_error("cannot write race world summary " + out)
			quit(2)
			return
		file.store_string(JSON.stringify(summary, "  ", false, true))
		file.close()
	quit(0 if failures == 0 else 1)


func _argument(prefix: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix)
	return ""


func _ownership() -> Dictionary:
	var c := Case.new()
	c.name = "ownership_and_grid"
	var report := world.ownership_report()
	c.check(bool(report["initialized"]), "scene initializes")
	c.equal(report["course_instances"], 1, "exactly one owned CourseSceneInstance")
	c.equal(report["course_description_name"], "Course", "course root keeps baker ownership metadata")
	c.equal(report["course_id"], "course.riviera_run", "course identity is Riviera Run")
	c.check(not str(report["course_revision"]).is_empty(), "course revision is recorded")
	c.equal(str(report["course_scene_digest"]).length(), 64, "course scene digest is recorded")
	c.equal(report["simulations"], 1, "exactly one RaceSimulation")
	c.equal(report["cars"], 8, "eight visible car roots")
	c.equal(report["unique_ids"], 8, "eight unique participant IDs")
	c.equal(report["cameras"], 1, "exactly one camera node")
	c.equal(report["current_cameras"], 1, "exactly one active camera")
	c.equal(report["physics_objects"], 0, "no car or course physics objects")
	c.equal(world.simulation.cars.size(), 8, "simulation has eight cars")
	c.equal(world.simulation.state.participants.size(), 8, "race state has eight participants")
	var ids: Array = world.simulation.cars.keys()
	c.equal(ids.size(), world._car_nodes.keys().size(), "mesh and simulation ID sets match")
	for id in ids:
		c.check(world._car_nodes.has(id), "visual exists for " + str(id))
		c.check(is_instance_valid(world._car_nodes[id]) and (world._car_nodes[id] as MeshInstance3D).mesh != null, "real mesh for " + str(id))
		c.check(not world._car_nodes[id] is CollisionObject3D, "car visual is not a physics body " + str(id))
	var human := world.simulation.state.participant(world.HUMAN_ID)
	c.check(bool(human.is_human), "slot zero is human")
	c.equal(human.grid_slot, 0, "human uses grid slot zero")
	var recipes := {}
	for id in ids:
		var recipe_name: String = world._recipe_for_id[id]
		recipes[recipe_name] = int(recipes.get(recipe_name, 0)) + 1
	c.equal(recipes.size(), 3, "all three starter recipes represented")
	c.equal(world.camera_rig.get_target_node(), world._car_nodes[world.HUMAN_ID], "camera targets human")
	c.equal(world.camera_rig.get_target_state(), world.camera_rig.TargetState.OK, "camera accepts the visual target")
	c.check(world.speed_hud != null, "SpeedHud scene exists")
	var action_counts := {}
	for action in ["race_left", "race_right", "race_throttle", "race_brake", "race_handbrake", "race_pause", "race_menu", "race_rematch"]:
		action_counts[action] = InputMap.action_get_events(action).size()
	world._ensure_input_actions()
	for action in action_counts:
		c.equal(InputMap.action_get_events(action).size(), int(action_counts[action]), "InputMap binding is idempotent: " + str(action))
	c.check(world.last_step_error.is_empty(), "no setup/step error")
	return c.result()


func _countdown_and_parity() -> Dictionary:
	var c := Case.new()
	c.name = "countdown_transforms_camera_hud"
	world.set_lab_driver(true)
	var initial_distance: float = world.simulation.cars[world.HUMAN_ID].distance_m
	world.advance_fixed_tick()
	c.equal(world.simulation.state.phase, Simulation.RaceState.Phase.COUNTDOWN, "first step enters countdown")
	c.equal(world._ticks_advanced, 1, "one fixed step advanced")
	for tick in range(180):
		world.advance_fixed_tick()
	c.equal(world.simulation.state.phase, Simulation.RaceState.Phase.RUNNING, "countdown reaches running")
	for tick in range(120):
		world.advance_fixed_tick()
	world.snap_presentation()
	var advanced_progress: float = world.simulation.state.participant(world.HUMAN_ID).progress_m
	c.check(advanced_progress > 1.0,
		"race advances committed station (wrapped distance=%.3f progress=%.3f)" % [
			world.simulation.cars[world.HUMAN_ID].distance_m, advanced_progress])
	var pose_checks := 0
	for id in world.simulation.cars:
		var actual: Transform3D = (world._car_nodes[id] as Node3D).global_transform
		var expected: Transform3D = world.visual_pose_for(id)
		c.check(actual.origin.distance_to(expected.origin) < 1.0e-6, "visual origin parity " + str(id))
		c.check(actual.basis.is_equal_approx(expected.basis), "visual basis parity " + str(id))
		pose_checks += 2
	c.check(pose_checks == 16, "eight cars checked in both translation and rotation")
	c.check(world._car_nodes[world.HUMAN_ID].global_transform.origin.distance_to(world.camera_rig.get_camera().global_transform.origin) > 2.0, "camera follows behind human")
	var speed_text: String = world.speed_hud.get_node("Contents/SpeedLabel").text
	c.check(speed_text.is_valid_int() and int(speed_text) > 0, "HUD speed is committed positive readout")
	var status: String = world._status.text
	c.check(status.begins_with("POS ") and status.contains("LAP ") and status.contains("ATTEMPT 1"), "HUD position/lap/attempt")
	c.equal(world.attempt_id, 1, "first attempt identity")
	c.check(world.ownership_report()["frame_updates"] > 0, "presentation updates run")
	return c.result()


func _pause_and_focus() -> Dictionary:
	var c := Case.new()
	c.name = "pause_and_focus_input_isolation"
	world.toggle_pause()
	c.check(bool(world.ownership_report()["paused"]), "pause active")
	var ticks: int = world._ticks_advanced
	var distance: float = world.simulation.cars[world.HUMAN_ID].distance_m
	world._held = world._lab_command()
	c.check(world._held.throttle > 0.0, "held throttle established before pause")
	for tick in range(10):
		world.advance_fixed_tick()
	c.equal(world._ticks_advanced, ticks, "paused ticks do not advance")
	c.equal(world.simulation.cars[world.HUMAN_ID].distance_m, distance, "paused station unchanged")
	world.toggle_pause()
	c.check(not bool(world.ownership_report()["paused"]), "resume accepted")
	c.equal(world._held.throttle, 0.0, "pause clears held command")
	world._held = world._lab_command()
	world._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	c.equal(world._held.throttle, 0.0, "focus loss clears held throttle")
	c.equal(world._held.steer, 0.0, "focus loss clears steering")
	var before: int = world._ticks_advanced
	world.advance_fixed_tick()
	c.equal(world._ticks_advanced, before + 1, "resume advances exactly once")
	return c.result()


func _finish_rematch() -> Dictionary:
	var c := Case.new()
	c.name = "finish_results_rematch_menu"
	world.set_lab_driver(true)
	var guard := 0
	while not world.simulation.state.is_finished and guard < 18000:
		world.advance_fixed_tick()
		guard += 1
	c.check(guard < 18000, "bounded automated race finishes")
	c.check(world.simulation.state.is_finished, "RaceState reaches finished")
	c.check(world.last_step_error.is_empty(), "finish has no step error")
	c.equal(world.flow.snapshot()["state_name"], "results", "GameFlow reaches results")
	c.equal(int(world.flow.snapshot()["attempt_id"]), 1, "results attempt is one")
	var accepted: Dictionary = world.flow.accepted_result()
	var result_entries: Array = world.simulation.state.results()["entries"]
	var human_entry: Dictionary = {}
	for entry in result_entries:
		if bool(entry["is_human"]):
			human_entry = entry
			break
	c.check(human_entry.has("place") and human_entry.has("finish_time_s") and human_entry.has("display_time_s"), "RaceState result field names match presentation contract")
	c.equal(str(human_entry.get("status", "")), "finished", "human result is finished")
	c.equal(int(accepted.get("attempt_id", 0)), 1, "accepted result attempt is one")
	c.equal(int(accepted.get("finish_position", 0)), int(human_entry.get("place", 0)), "accepted position matches RaceState place")
	c.check(int(accepted.get("finish_position", 0)) >= 1 and int(accepted.get("finish_position", 0)) <= 8, "finish position in roster")
	var finish_time_s: Variant = human_entry.get("finish_time_s")
	if finish_time_s is float or finish_time_s is int:
		c.equal(int(accepted.get("elapsed_ms", -1)), int(round(float(finish_time_s) * 1000.0)), "accepted elapsed time matches RaceState finish_time_s")
	else:
		c.check(false, "finished human result has a numeric finish_time_s")
	c.check(int(accepted.get("elapsed_ms", -1)) > 0, "committed finish time submitted")
	c.check(world._results.visible, "results panel visible")
	c.check(world._results.text.contains("RIVIERA RUN - RESULTS"), "results text rendered")
	var old_id: int = world.attempt_id
	var old_sim: RefCounted = world.simulation
	c.check(world.rematch(), "rematch accepted")
	c.equal(world.attempt_id, old_id + 1, "rematch creates new attempt identity")
	c.check(world.simulation != old_sim, "rematch restores a fresh simulation")
	c.equal(world.simulation.state.phase, Simulation.RaceState.Phase.GRID, "rematch starts on grid")
	c.equal(world.simulation.state.race_ticks, 0, "rematch race clock reset")
	c.check(not world.paused, "rematch unpaused")
	c.check(not bool(world.flow.accepted_result().get("completion_awarded", false)), "old result cleared")
	c.check(not world._results.visible, "results panel hidden on rematch")
	c.check(world.return_to_menu(), "return to menu accepted")
	c.equal(world.flow.snapshot()["state_name"], "menu", "GameFlow returns to menu before scene change")
	c.check(bool(world.ownership_report()["paused"]), "menu stops simulation")
	c.check(bool(world.ownership_report()["menu_transition_pending"]), "real menu scene change is deferred")
	final_ownership = world.ownership_report()
	menu_transition_expected = true
	return c.result()


func _menu_scene_transition() -> Dictionary:
	var c := Case.new()
	c.name = "real_menu_scene_transition"
	await process_frame
	await process_frame
	c.check(is_instance_valid(current_scene), "menu scene is current after deferred transition")
	if is_instance_valid(current_scene):
		c.equal(current_scene.scene_file_path, "res://scenes/main_menu.tscn", "real main menu scene loaded")
	return c.result()
