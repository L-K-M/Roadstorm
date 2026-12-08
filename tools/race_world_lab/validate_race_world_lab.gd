extends SceneTree
## Focused headless checks of the real race scene, using the scene's explicit
## fixed-step entry point rather than waiting for wall-clock animation.

const RaceScene := preload("res://scenes/race.tscn")
const Simulation := preload("res://src/race/race_simulation.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const Presentation := preload("res://src/presentation/flow_scene.gd")
const MENU_SCENE := "res://scenes/main_menu.tscn"
const FramePacer := preload("res://tools/race_lab_common/race_frame_pacer.gd")
## A catalog car with no starter mesh, so RaceWorld builds a dimension graybox.
const REWARD_CAR_ID := "car.thunderbrick"
const RACING_BUTTONS := ["Pause / Resume (Esc)", "Return to Menu"]
const RESULTS_BUTTONS := ["Rematch (R)", "Return to Menu (Esc)"]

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
var fresh: RaceWorld
var results: Array[Dictionary] = []
var final_ownership: Dictionary = {}
var menu_transition_expected := false
var initial_buttons: Array[String] = []
## Hands the engine a frame during long tick loops; see race_frame_pacer.gd.
var pacer: FramePacer
## One check per RaceWorld the lab creates; see _check_settled().
var settle_case := Case.new()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	settle_case.name = "settle_frames_run_no_tick"
	world = RaceScene.instantiate() as RaceWorld
	root.add_child(world)
	# Only after add_child: NOTIFICATION_READY enables physics processing for a
	# script that overrides _physics_process, so an earlier call has no effect
	# and the settle frames would advance the race by a pacing-dependent number
	# of ticks (docs/evidence/lab-pacing-nan-gate-20261208.md).
	world.set_physics_process(false)
	current_scene = world
	await process_frame
	await process_frame
	_check_settled(world, "main world")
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
	pacer = FramePacer.new(self)
	pacer.watch(world)
	if world.setup_error.is_empty():
		results.append(_ownership())
		results.append(await _countdown_and_parity())
		results.append(_pause_and_focus())
		results.append(_keyboard_steer_ramp())
		results.append(_hud_units_and_slip())
		results.append(await _finish_rematch())
		if menu_transition_expected:
			results.append(await _menu_scene_transition())
		await _fresh_world_cases()
		results.append(settle_case.result())
		results.append(_ticks_paced())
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


## Each world must still be on the grid after its settle frames: the lab
## advances every race tick itself.
func _check_settled(target: RaceWorld, label: String) -> void:
	settle_case.equal(target._ticks_advanced, 0, label + " settle frames advance no race tick")


## Regression guard for the hosted Linux timeouts: no frame may carry more
## than FramePacer.CHECK_LIMIT ticks (docs/evidence/hosted-hang-20261207.md).
func _ticks_paced() -> Dictionary:
	var c := Case.new()
	c.name = "lab_ticks_paced"
	var most := pacer.max_ticks_between_frames()
	c.check(most <= FramePacer.CHECK_LIMIT,
		"at most %d ticks between engine frames (got %d)" % [FramePacer.CHECK_LIMIT, most])
	return c.result()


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
	c.equal(report["course_scene_digest"].length(), 64, "course scene digest is recorded")
	c.equal(str(report["course_look_palette_id"]), "riviera_run", "J04 selected-course palette is applied")
	var unstyled_meshes := 0
	for node in world.find_children("*", "MeshInstance3D", true, false):
		if (node as MeshInstance3D).get_active_material(0) == null:
			unstyled_meshes += 1
	c.equal(unstyled_meshes, 0, "all visible mesh instances have an applied material")
	c.equal(report["event_config"]["course_id"], "course.riviera_run", "validated event selects Riviera")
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
	for action in ["race_left", "race_right", "race_throttle", "race_brake", "race_handbrake", "race_pause", "race_reset", "race_camera", "race_rear_view", "race_rematch"]:
		action_counts[action] = InputMap.action_get_events(action).size()
	world._ensure_input_actions()
	for action in action_counts:
		c.equal(InputMap.action_get_events(action).size(), int(action_counts[action]), "InputMap binding is idempotent: " + str(action))
	c.check(world.last_step_error.is_empty(), "no setup/step error")
	initial_buttons = _button_texts(world)
	c.equal(initial_buttons, RACING_BUTTONS, "initial flow buttons are the racing set")
	return c.result()


## Visible flow buttons, read from the node tree so the same probe works on
## any RaceWorld revision. Buttons already queued for deletion are excluded.
func _button_texts(target: RaceWorld) -> Array[String]:
	var texts: Array[String] = []
	for child in target._buttons.get_children():
		if child is Button and not child.is_queued_for_deletion():
			texts.append((child as Button).text)
	return texts


## Normalizes a paused live race before a case so one regression cannot
## cascade into unrelated cases. A no-op when the race is already running.
func _ensure_running(target: RaceWorld) -> void:
	if target.paused and target.flow.snapshot()["state_name"] == "racing":
		target.toggle_pause()


func _key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = true
	Input.parse_input_event(event)
	await process_frame
	var release := InputEventKey.new()
	release.physical_keycode = keycode
	release.keycode = keycode
	release.pressed = false
	Input.parse_input_event(release)
	await process_frame


static func _race_time(seconds: float) -> String:
	var total_ms := maxi(0, roundi(seconds * 1000.0))
	var minutes := floori(total_ms / 60000.0)
	var secs := floori((total_ms - minutes * 60000) / 1000.0)
	return "%02d:%02d.%03d" % [minutes, secs, total_ms - minutes * 60000 - secs * 1000]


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
		await pacer.after_tick()
	c.equal(world.simulation.state.phase, Simulation.RaceState.Phase.RUNNING, "countdown reaches running")
	for tick in range(120):
		world.advance_fixed_tick()
		await pacer.after_tick()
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
	# J03 regression: focus loss pauses the simulation and it stays paused,
	# even after focus returns, until the player resumes explicitly.
	var before: int = world._ticks_advanced
	c.check(world.paused, "focus loss pauses the race")
	world.advance_fixed_tick()
	c.equal(world._ticks_advanced, before, "focus loss refuses simulation ticks")
	world._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	c.check(world.paused, "focus regain does not auto-resume")
	world.advance_fixed_tick()
	c.equal(world._ticks_advanced, before, "still paused after focus regain")
	world.toggle_pause()
	c.check(not world.paused, "explicit resume after focus loss")
	world.advance_fixed_tick()
	c.equal(world._ticks_advanced, before + 1, "resume advances exactly once")
	return c.result()


## J03 regression: digital keyboard steering ramps through OneSlotControls.
func _keyboard_steer_ramp() -> Dictionary:
	var c := Case.new()
	c.name = "keyboard_steer_ramp"
	_ensure_running(world)
	world.set_lab_driver(false)
	c.equal(world.simulation.state.phase, Simulation.RaceState.Phase.RUNNING, "race is running")
	Input.action_press("race_right")
	world.advance_fixed_tick()
	var first: float = world._held.steer
	c.check(first > 0.0 and first < 1.0, "keyboard steer is below full lock on the first tick (got %.4f)" % first)
	var ticks := 1
	while world._held.steer < 1.0 and ticks < 60:
		world.advance_fixed_tick()
		ticks += 1
	c.equal(world._held.steer, 1.0, "held keyboard steer reaches full lock")
	c.check(ticks > 1 and ticks <= 16, "ramp reaches full lock in about 0.25 s (%d ticks)" % ticks)
	Input.action_release("race_right")
	world.advance_fixed_tick()
	c.check(world._held.steer > 0.0 and world._held.steer < 1.0, "release ramps back toward center (got %.4f)" % world._held.steer)
	world.toggle_pause()
	world.toggle_pause()
	world.advance_fixed_tick()
	c.equal(world._held.steer, 0.0, "pause discards the keyboard ramp")
	c.check(world.last_step_error.is_empty(), "ramped steering has no step error")
	return c.result()


## J03 regression: Units preference and degree-valued drift slip.
func _hud_units_and_slip() -> Dictionary:
	var c := Case.new()
	c.name = "hud_units_and_drift_slip"
	_ensure_running(world)
	var saved_profile: Dictionary = Presentation.profile_snapshot.duplicate(true)
	var unit_label := world.speed_hud.get_node("Contents/UnitLabel") as Label
	var speed_label := world.speed_hud.get_node("Contents/SpeedLabel") as Label
	var drift_label := world.speed_hud.get_node("Contents/DriftLabel") as Label
	var car: CarState = world.simulation.cars[world.HUMAN_ID].car
	Presentation.profile_snapshot = {"settings": {"effects_volume": 0.5, "music_volume": 0.75, "units": "imperial"}}
	world._update_presentation(0.0)
	c.equal(unit_label.text, "mph", "imperial preference shows mph")
	c.equal(speed_label.text, str(int(round(car.speed_m_s() * SpeedHud.MPH_PER_M_S))), "imperial speed uses the mph conversion")
	Presentation.profile_snapshot["settings"]["units"] = "metric"
	world._update_presentation(0.0)
	c.equal(unit_label.text, "km/h", "metric preference shows km/h")
	Presentation.profile_snapshot = saved_profile
	car.drift_slip_deg = 10.0
	world._update_presentation(0.0)
	c.check(drift_label.text.ends_with(" 10°"), "drift_slip_deg=10 shows 10 degrees (got %s)" % drift_label.text)
	var mix: Dictionary = world._committed_audio_mix(0.5)
	c.equal(mix.cars[0].slip_deg, 10.0, "audio record carries 10 degrees for the human")
	c.check(world.update_audio_mix(mix.listener, mix.cars), "audio mix accepts drift_slip_deg=10 (%s)" % world._audio_error)
	car.drift_slip_deg = 20.0
	world._update_presentation(0.0)
	c.equal(drift_label.text, "SUSTAINED DRIFT 20°", "useful-band slip reads as sustained drift")
	car.drift_slip_deg = 0.0
	world._update_presentation(0.0)
	c.equal(drift_label.text, "GRIP", "zero slip reads as grip")
	return c.result()


func _finish_rematch() -> Dictionary:
	var c := Case.new()
	c.name = "finish_results_rematch_menu"
	_ensure_running(world)
	world.set_lab_driver(true)
	var guard := 0
	var lap_pattern := RegEx.create_from_string("LAP (\\d+) / (\\d+)")
	var lap_violations := 0
	var post_finish_running := 0
	var deadline_visible_after_human := false
	var last_running_status := ""
	while not world.simulation.state.is_finished and guard < 18000:
		world.advance_fixed_tick()
		guard += 1
		await pacer.after_tick()
		if world.simulation.state.phase != Simulation.RaceState.Phase.RUNNING:
			continue
		last_running_status = world._status.text
		var lap_match := lap_pattern.search(last_running_status)
		if lap_match != null and int(lap_match.get_string(1)) > int(lap_match.get_string(2)):
			lap_violations += 1
		if int(world.simulation.state.participant(world.HUMAN_ID).status) == Simulation.RaceState.ParticipantStatus.FINISHED:
			post_finish_running += 1
			deadline_visible_after_human = deadline_visible_after_human or last_running_status.contains("DEADLINE ")
	c.check(guard < 18000, "bounded automated race finishes")
	# J03 regression: the lap counter is clamped to LAP n/N.
	c.check(post_finish_running > 0, "human finished while the race kept running (%d ticks)" % post_finish_running)
	c.check(deadline_visible_after_human, "finish deadline countdown is visible after the human finishes")
	c.equal(lap_violations, 0, "lap counter never exceeds LAP N/N (last: %s)" % last_running_status)
	c.check(last_running_status.contains("LAP 1 / 1"), "finished human reads LAP 1 / 1 (got %s)" % last_running_status)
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
	# J03 regression: rows show mm:ss.mmm or STATUS (reason), never <null>.
	c.check(not world._results.text.contains("<null>"), "results rows never print <null>")
	var lines := world._results.text.split("\n")
	var footer := "Credits could not be saved for this profile."
	c.equal(lines.size(), result_entries.size() + 2, "one header, one row per racer and one credit status")
	c.equal(lines[-1], footer, "fixture without a bound profile shows the credit refusal")
	var row_mismatches: Array[String] = []
	for index in range(mini(result_entries.size(), lines.size() - 1)):
		var entry: Dictionary = result_entries[index]
		var expected := ""
		if str(entry["status"]) == "finished":
			expected = _race_time(float(entry["display_time_s"]))
		else:
			expected = "%s (%s)" % [str(entry["status"]).to_upper(), str(entry["dnf_reason"])]
		var expected_row := "%d  %s  %s" % [int(entry["place"]), str(entry["display_name"]), expected]
		if lines[index + 1] != expected_row:
			row_mismatches.append("%s != %s" % [lines[index + 1], expected_row])
	c.check(row_mismatches.is_empty(), "rows show mm:ss.mmm or STATUS (reason): " + str(row_mismatches))
	c.equal(_button_texts(world), RESULTS_BUTTONS, "results offer rematch and menu")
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
	# J03 regression: a rematch restores the initial button set.
	c.equal(_button_texts(world), initial_buttons, "post-rematch buttons equal the initial set")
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


## Fresh RaceWorld with a reward car, including visual orientation, a forced
## DNF and rematch, and the Esc abandon confirmation.
func _fresh_world_cases() -> void:
	if is_instance_valid(current_scene):
		current_scene.free()
	var saved_car := Presentation.selected_car_id
	Presentation.selected_car_id = REWARD_CAR_ID
	fresh = RaceScene.instantiate() as RaceWorld
	root.add_child(fresh)
	fresh.set_physics_process(false) # After add_child; see _run().
	current_scene = fresh
	pacer.watch(fresh)
	await process_frame
	await process_frame
	Presentation.selected_car_id = saved_car
	_check_settled(fresh, "reward car world")
	if not fresh.setup_error.is_empty():
		var setup := Case.new()
		setup.name = "fresh_reward_car_world_setup"
		setup.check(false, fresh.setup_error)
		results.append(setup.result())
		return
	results.append(_reward_car_orientation())
	results.append(await _forced_dnf_results())
	results.append(await _esc_abandon_confirm())
	await _configured_event_case()


## The imported reward car must keep its declared length along local -Z.
func _reward_car_orientation() -> Dictionary:
	var c := Case.new()
	c.name = "reward_car_long_axis_forward"
	var report := fresh.ownership_report()
	c.equal(report["human_visual_kind"], "starter_lod", "selected car uses a production LOD")
	var human := fresh._car_nodes[fresh.HUMAN_ID] as MeshInstance3D
	var mesh := human.mesh as ArrayMesh
	c.check(mesh != null, "reward car has an imported ArrayMesh")
	if mesh == null:
		return c.result()
	fresh.snap_presentation()
	var dims: Dictionary = report["human_visual_dimensions"]
	var length := float(dims["length_m"])
	var width := float(dims["width_m"])
	c.check(length > width, "recipe length exceeds width")
	var size := mesh.get_aabb().size
	var tolerance_m := 0.01 # Fleet visual manifest bounds tolerance.
	c.check(absf(size.y - float(dims["height_m"])) <= tolerance_m, "mesh height matches recipe")
	var local_long := Vector3.FORWARD if size.z >= size.x else Vector3.RIGHT
	var long_world := (human.global_basis * local_long).normalized()
	# Road forward comes from committed course progress, independent of the mesh.
	var station: float = fresh.simulation.cars[fresh.HUMAN_ID].station_m
	var road_forward := Vector3.ZERO
	for sample in fresh.progress.progress_samples:
		if sample.station_s > station:
			break
		road_forward = sample.forward
	c.check(road_forward.length() > 0.5, "road forward found at the human station")
	var alignment := absf(long_world.dot(road_forward.normalized()))
	c.check(alignment > 0.99, "mesh long axis lies along forward (|dot|=%.4f)" % alignment)
	c.check(absf(size.z - length) <= tolerance_m and absf(size.x - width) <= tolerance_m, "Mesh Z is length and X is width (got %s)" % str(size))
	return c.result()


## J03 regression: a forced human DNF reaches RESULTS with rematch.
func _forced_dnf_results() -> Dictionary:
	var c := Case.new()
	c.name = "forced_human_dnf_results_rematch"
	var fresh_initial_buttons := _button_texts(fresh)
	c.equal(fresh_initial_buttons, RACING_BUTTONS, "fresh world starts with the racing buttons")
	# A bounded safety cap forces DNF classification without a full race. The
	# standard capture is kept by RaceWorld and restored on rematch.
	var capture: Dictionary = fresh.simulation.initial_state()
	capture["options"]["safety_cap_seconds"] = 4.0
	var restored: Dictionary = Simulation.restore_initial(capture, fresh.progress, fresh.simulation.tuning_by_id)
	c.check(bool(restored.get("ok", false)), "short-cap scenario restores")
	if not bool(restored.get("ok", false)):
		return c.result()
	fresh.simulation = restored["simulation"]
	fresh.set_lab_driver(false)
	var guard := 0
	while not fresh.simulation.state.is_finished and guard < 2000:
		fresh.advance_fixed_tick()
		guard += 1
		await pacer.after_tick()
	c.check(fresh.simulation.state.is_finished, "short-cap race finishes")
	var human: Dictionary = {}
	for entry in fresh.simulation.state.results()["entries"]:
		if bool(entry["is_human"]):
			human = entry
	c.equal(str(human.get("status", "")), "dnf", "idle human is classified DNF")
	c.check(fresh.last_step_error.is_empty(), "DNF submission has no error (%s)" % fresh.last_step_error)
	c.equal(fresh.flow.snapshot()["state_name"], "results", "forced human DNF reaches results")
	c.equal(fresh.flow.snapshot()["outcome_name"], "dnf", "flow outcome is DNF")
	var accepted: Dictionary = fresh.flow.accepted_result()
	c.equal(accepted.get("completion_awarded", null), false, "DNF is never a completion")
	c.equal(accepted.get("mode_name", ""), "quick_race", "configured mode reaches results")
	c.equal(accepted.get("reward_eligible", null), false, "DNF never earns a reward")
	c.equal(accepted.get("dnf_reason", ""), str(human.get("dnf_reason", "")), "DNF reason recorded")
	c.equal(accepted.get("finish_position", 0), int(human.get("place", -1)), "DNF classified place recorded")
	var text := fresh._results.text
	c.check(fresh._results.visible, "DNF results panel visible")
	c.check(not text.contains("<null>"), "DNF results never print <null>")
	c.check(text.contains("DNF (%s)" % str(human.get("dnf_reason", ""))), "DNF rows show DNF (reason)")
	c.equal(_button_texts(fresh), RESULTS_BUTTONS, "DNF results offer rematch")
	c.check(fresh.rematch(), "rematch accepted after DNF")
	c.equal(fresh.attempt_id, 2, "DNF rematch is a fresh attempt")
	c.equal(float(fresh.simulation.initial_state()["options"]["safety_cap_seconds"]), 600.0, "rematch restores the GAME_DESIGN safety cap")
	c.equal(_button_texts(fresh), fresh_initial_buttons, "post-rematch buttons equal the initial set")
	return c.result()


## J10: the supported pre-tree EventConfig entry point must drive the real
## scene and preserve the selected profile identity for GameFlow.
func _configured_event_case(p_configuration := "stock") -> void:
	if is_instance_valid(current_scene):
		current_scene.free()
	var saved_profile: Dictionary = Presentation.profile_snapshot.duplicate(true)
	Presentation.profile_snapshot = {"profile_id": "profile.j10.lab", "settings": {"effects_volume": 0.0, "music_volume": 0.0}}
	# This entry-point fixture has no bound save; garage loadouts require one.
	var built := EventConfig.from_dictionary({"course_id": "course.riviera_run", "car_id": REWARD_CAR_ID,
		"laps": 3, "difficulty": "expert", "configuration": p_configuration, "seed": 77,
		"finish_policy": "wait_for_humans"})
	var c := Case.new()
	c.name = "configured_event_entry_point"
	c.check(bool(built.get("ok", false)), "explicit event config validates")
	if not bool(built.get("ok", false)):
		results.append(c.result())
		Presentation.profile_snapshot = saved_profile
		return
	fresh = RaceScene.instantiate() as RaceWorld
	fresh.event_config = built["config"]
	root.add_child(fresh)
	fresh.set_physics_process(false) # After add_child; see _run().
	current_scene = fresh
	await process_frame
	await process_frame
	Presentation.profile_snapshot = saved_profile
	_check_settled(fresh, "configured event world")
	c.check(fresh.setup_error.is_empty(), "configured scene initializes (%s)" % fresh.setup_error)
	if not fresh.setup_error.is_empty():
		results.append(c.result())
		return
	var report := fresh.ownership_report()
	c.equal(report["event_config"]["laps"], 3, "scene receives three laps")
	c.equal(report["event_config"]["seed"], 77, "scene receives explicit seed")
	c.equal(report["event_config"]["finish_policy"], "wait_for_humans", "scene receives finish policy")
	c.equal(report["cars"], 8, "scene fills the standard eight-car field")
	c.equal(report["human_car_id"], REWARD_CAR_ID, "scene receives selected car")
	c.equal(str(fresh.flow.snapshot()["profile_id"]), "profile.j10.lab", "GameFlow receives real selected profile id")
	c.equal(str(fresh.flow.snapshot()["car_id"]), REWARD_CAR_ID, "GameFlow receives selected catalog car id")
	c.equal(str(report["course_look_palette_id"]), "riviera_run", "configured course keeps selected look")
	c.equal(fresh.simulation.state.laps, 3, "RaceState receives configured laps")
	c.equal(fresh.simulation.state.finish_policy_name, "wait_for_humans", "RaceState receives configured finish policy")
	results.append(c.result())


## J03 regression: leaving a RACING race asks first and never abandons on one
## key. Escape pauses (docs/GAME_DESIGN.md:9); the pause menu's Return to
## Menu opens the confirm.
func _esc_abandon_confirm() -> Dictionary:
	var c := Case.new()
	c.name = "esc_pauses_menu_confirms"
	_ensure_running(fresh)
	var ticks: int = fresh._ticks_advanced
	await _key(KEY_ESCAPE)
	var racing: bool = is_instance_valid(fresh) and fresh.flow.snapshot()["state_name"] == "racing"
	c.check(racing, "Esc during RACING does not abandon")
	c.check(racing and fresh.paused and not bool(fresh.ownership_report().get("abandon_confirm_open", false)), "Esc during RACING pauses")
	var open := false
	if racing:
		fresh._on_button("menu")
		open = bool(fresh.ownership_report().get("abandon_confirm_open", false))
	c.check(open, "the pause menu's Return to Menu opens a confirm")
	if open:
		c.check(fresh.paused, "confirm keeps the race paused")
		fresh.advance_fixed_tick()
		c.equal(fresh._ticks_advanced, ticks, "confirm refuses simulation ticks")
		fresh.toggle_pause()
		c.check(fresh.paused, "pause toggle cannot resume behind the confirm")
		await _key(KEY_ESCAPE)
		c.check(not bool(fresh.ownership_report()["abandon_confirm_open"]) and fresh.paused, "Esc on the confirm returns to the pause menu")
		await _key(KEY_ESCAPE)
		c.check(not fresh.paused, "Esc resumes a running race")
		fresh._on_button("menu")
		c.check(bool(fresh.ownership_report()["abandon_confirm_open"]), "menu button asks first while racing")
		fresh._on_button("confirm_keep")
		c.check(not bool(fresh.ownership_report()["abandon_confirm_open"]) and not fresh.paused, "Keep Racing closes the confirm")
		fresh._on_button("menu")
		fresh._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		fresh._on_button("confirm_keep")
		c.check(fresh.paused, "focus loss while confirming keeps the race paused")
		fresh._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		fresh._on_button("menu")
		c.check(bool(fresh.ownership_report()["abandon_confirm_open"]), "menu button on a paused race asks first")
		fresh._on_button("confirm_abandon")
		c.equal(fresh.flow.snapshot()["state_name"], "menu", "confirmed abandon returns to menu")
		c.equal(fresh.flow.snapshot()["outcome_name"], "abandoned", "confirmed abandon is an abandonment")
		c.check(bool(fresh.ownership_report()["menu_transition_pending"]), "confirmed abandon requests the menu scene")
	await process_frame
	await process_frame
	c.check(is_instance_valid(current_scene) and current_scene.scene_file_path == MENU_SCENE, "real main menu loaded after abandon")
	return c.result()
