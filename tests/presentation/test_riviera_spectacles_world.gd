extends SceneTree
## ci-timeout: 300
## RaceWorld-level check of the shared spectacle state on Riviera Run, through
## the real race scene and committed simulation ticks:
## - solo (one view): AI cars cross the aircraft trigger while the human waits
##   on the grid and nothing starts; the human's valid entry then starts the
##   aircraft on its crossing tick; a real reset into the trigger zone, and a
##   real reset back before it followed by a second valid crossing in the same
##   lap, request nothing;
## - the finish spectators are in the open: from a chase-camera eye at their
##   trigger, every head is in sight past the baked roadside trees;
## - local four-view race: one aircraft node lives in the world every panel
##   viewport shares, player 2 (not player 1) starts it, and its pose a fixed
##   number of ticks into the run equals the solo pose;
## - the state advances exactly once per committed tick in both races.
## Simulation recoveries only move a car back, so a real reset cannot carry a
## car forward across a trigger start; that case is isolated in
## tests/course/test_course_spectacle_state.gd. Pass `--intentional-failure`
## to add one failing check; the run must then exit 1.
##
## Every committed tick here goes through `_step`, which lets one engine frame
## pass after at most `Engine.max_physics_steps_per_frame` ticks, the most a
## real race commits in one frame. The race's audio sets player volumes on
## every tick, and Godot settles those writes only in its next frames, at a
## cost that grows with the square of the backlog: thousands of ticks in one
## frame made the next two frames take about 25 s each. Race physics and
## process callbacks stay off, so these frames never advance the race.

const RaceScene := preload("res://scenes/race.tscn")
const Rules := preload("res://src/race/race_rules.gd")
const AIRCRAFT := "riviera.sp.aircraft_crossing"
const SPECTATORS := "riviera.sp.finish_spectators"
## A chase camera sits about this far behind and above the car.
const CHASE_BACK_M := 6.0
const CHASE_HEIGHT_M := 2.5
## Head height above a spectator's standing place.
const HEAD_HEIGHT_M := 1.6
const GRID_TICKS := 181
const MAX_TICKS := 6000
## Aircraft poses are compared this many ticks into a run.
const TRACK_TICKS := 90
const MIN_CHECKS := 35

var _checks := 0
var _steps := 0
var _failures: Array[String] = []
var _summary := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var intentional := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional = true
		else:
			printerr("unknown spectacle world test argument: " + argument)
			quit(2)
			return
	var started := Time.get_ticks_msec()
	var solo_pose: Variant = await _solo_race()
	_summary["solo_ms"] = Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	var local_pose: Variant = await _local_race()
	_summary["local_ms"] = Time.get_ticks_msec() - started
	_check(solo_pose is Transform3D and local_pose is Transform3D and (solo_pose as Transform3D).is_equal_approx(local_pose),
		"the aircraft pose %d ticks into a run is the same with one view and four views" % TRACK_TICKS)
	if intentional:
		_check(false, "deliberate failure probe")
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("RIVIERA_SPECTACLES_WORLD_TEST ", JSON.stringify({"pass": passed, "checks": _checks, "min_checks": MIN_CHECKS,
		"failed": _failures.size(), "failures": _failures, "summary": _summary}))
	quit(0 if passed else 1)


func _solo_race() -> Variant:
	_phase("solo setup")
	var race := RaceScene.instantiate() as RaceWorld
	root.add_child(race)
	# Godot enables physics and process callbacks on entering the tree; the
	# test commits every tick itself, so none may run in between.
	race.set_physics_process(false)
	race.set_process(false)
	current_scene = race
	await process_frame
	await process_frame
	_check(race._initialized and race.setup_error.is_empty(), "solo Riviera race opens: " + race.setup_error)
	if not race._initialized:
		return null
	var state: CourseSpectacleState = race._spectacle_state
	var view: RivieraSpectacles = race._spectacle_view
	_check(state != null and view != null and view.get_parent() == race.course_root, "the course owns one spectacle view and state")
	_check(_views(race).size() == 1 and _aircraft_nodes(root).size() == 1, "one spectacle view and one aircraft in the world")
	_check(view.find_children("*", "CollisionObject3D", true, false).is_empty()
		and view.find_children("*", "CollisionShape3D", true, false).is_empty(), "spectacles own no collision")
	_check_spectators_in_sight(race, view)
	var aircraft := view.aircraft_node()
	_check(not aircraft.visible and state.sample(AIRCRAFT)["run_index"] == 0, "the aircraft is idle and hidden before the race")
	var trigger := _trigger()
	for _tick in range(GRID_TICKS):
		await _step(race)
	_check(race.simulation.state.phase == RaceSimulation.RaceState.Phase.RUNNING, "the countdown ends")
	var human: String = race.HUMAN_ID
	# AI cars drive through the aircraft trigger while the human waits.
	_phase("solo AI drive")
	var ai_crossings := 0
	var previous := _progress(race)
	var guard := 0
	while guard < MAX_TICKS and _max_ai_progress(race) < float(trigger["to"]) + 40.0:
		await _step(race)
		var now := _progress(race)
		for id: String in now:
			if id != human and float(previous[id]) < float(trigger["from"]) and float(now[id]) >= float(trigger["from"]):
				ai_crossings += 1
		previous = now
		guard += 1
	_check(race.last_step_error.is_empty(), "AI phase steps cleanly: " + race.last_step_error)
	_check(ai_crossings >= 1, "AI cars crossed the aircraft trigger (%d)" % ai_crossings)
	_check(float(_progress(race)[human]) < float(trigger["from"]), "the human has not reached the trigger")
	_check(state.sample(AIRCRAFT)["run_index"] == 0 and not aircraft.visible and _aircraft_events(state).is_empty(),
		"AI crossings start no aircraft run")
	_check(state.tick() == race._ticks_advanced, "the state advanced once per committed tick (%d, %d)" % [state.tick(), race._ticks_advanced])
	_summary["solo_ai_crossings"] = ai_crossings
	# The human drives through the trigger with the lab driver.
	_phase("solo human drive")
	race.set_lab_driver(true)
	var crossing_tick := -1
	guard = 0
	while guard < MAX_TICKS and int(state.sample(AIRCRAFT)["run_index"]) == 0 and float(_progress(race)[human]) < float(trigger["to"]) + 20.0:
		var before := float(_progress(race)[human])
		await _step(race)
		if crossing_tick < 0 and before < float(trigger["from"]) and float(_progress(race)[human]) >= float(trigger["from"]):
			crossing_tick = state.tick()
		guard += 1
	var starts := _aircraft_events(state, "start")
	_check(starts.size() == 1 and starts[0]["participant_id"] == human, "the human's valid entry starts the aircraft (%s)" % str(starts))
	_check(starts.size() == 1 and int(starts[0]["tick"]) == crossing_tick, "it starts on the human's crossing tick (%d)" % crossing_tick)
	_check(aircraft.visible and aircraft.global_position.is_equal_approx(view.aircraft_path()[0]), "the aircraft appears at the start of its path")
	for _tick in range(TRACK_TICKS):
		await _step(race)
	var pose := aircraft.global_transform
	_check(is_equal_approx(float(state.sample(AIRCRAFT)["elapsed_s"]), float(TRACK_TICKS) / 60.0), "run time follows committed ticks")
	_summary["solo_start_tick"] = crossing_tick
	_summary["solo_pose"] = str(pose.origin)
	# A real reset landing inside the trigger zone requests nothing.
	_phase("solo resets")
	guard = 0
	while guard < MAX_TICKS and float(_progress(race)[human]) < float(trigger["to"]) + 30.0:
		await _step(race)
		guard += 1
	var requests := _requests(state)
	var runtime: RaceSimulation.CarRuntime = race.simulation.cars[human]
	var recoveries := runtime.recovery_count
	_reset(race, human, (float(trigger["from"]) + float(trigger["to"])) * 0.5)
	await _step(race)
	var landed := float(_progress(race)[human])
	_check(runtime.recovery_count == recoveries + 1 and landed >= float(trigger["from"]) and landed <= float(trigger["to"]),
		"a real shortcut reset puts the human inside the trigger zone (%.1f m)" % landed)
	for _tick in range(120):
		await _step(race)
	_check(_requests(state) == requests, "the reset into the zone and driving on request nothing")
	# A real reset back before the trigger, then a second valid crossing in
	# the same lap. Were it accepted it would at least queue a replay.
	_reset(race, human, float(trigger["from"]) - 40.0)
	await _step(race)
	var lap: int = race.simulation.state.participant(human).lap_index
	var crossed_again := false
	guard = 0
	while guard < MAX_TICKS and float(_progress(race)[human]) < float(trigger["to"]) + 10.0:
		var before := float(_progress(race)[human])
		await _step(race)
		crossed_again = crossed_again or (before < float(trigger["from"]) and float(_progress(race)[human]) >= float(trigger["from"]))
		guard += 1
	_check(crossed_again and race.simulation.state.participant(human).lap_index == lap, "the human crossed the trigger again in the same lap")
	_check(_requests(state) == requests and state.sample(AIRCRAFT)["run_index"] == 1, "a second crossing in the same lap requests nothing")
	_check(state.tick() == race._ticks_advanced and race.last_step_error.is_empty(), "the state still matches the committed tick count")
	_summary["solo_timeline_sha256"] = state.timeline_sha256()
	_summary["solo_ticks"] = state.tick()
	await _close(race)
	return pose


func _local_race() -> Variant:
	_phase("four-view setup")
	var race := RaceScene.instantiate() as RaceWorld
	race.local_config = _local_config(4)
	root.add_child(race)
	race.set_physics_process(false)
	race.set_process(false)
	current_scene = race
	await process_frame
	await process_frame
	_check(race._initialized and race.setup_error.is_empty() and not race.paused,
		"four-player local Riviera race opens unpaused: " + race.setup_error + race._local_notice)
	if not race._initialized:
		return null
	var state: CourseSpectacleState = race._spectacle_state
	var view: RivieraSpectacles = race._spectacle_view
	var viewports: Array[SubViewport] = race._local_view.rig.viewports
	_check(viewports.size() == 4, "four panel viewports")
	var shared := true
	for viewport in viewports:
		shared = shared and viewport.world_3d == race.get_world_3d() and not viewport.own_world_3d
	_check(shared, "every panel viewport renders the race world")
	var aircraft_nodes := _aircraft_nodes(root)
	_check(_views(race).size() == 1 and aircraft_nodes.size() == 1, "one spectacle view and one aircraft for four views")
	_check(aircraft_nodes.size() == 1 and aircraft_nodes[0] == view.aircraft_node()
		and view.aircraft_node().get_world_3d() == race.get_world_3d(), "the one aircraft lives in the shared world")
	var trigger := _trigger()
	var samples := {}
	for slot in range(4):
		samples[slot] = InputRouter.neutral_frame()
	for _tick in range(GRID_TICKS):
		await _step(race, samples)
	var player_two: String = race._participant_for_slot[1]
	var player_one: String = race._participant_for_slot[0]
	samples[1]["throttle"] = 1.0
	var crossing_tick := -1
	var guard := 0
	while guard < MAX_TICKS and int(state.sample(AIRCRAFT)["run_index"]) == 0 and float(_progress(race)[player_two]) < float(trigger["to"]) + 20.0:
		var before := float(_progress(race)[player_two])
		await _step(race, samples)
		if crossing_tick < 0 and before < float(trigger["from"]) and float(_progress(race)[player_two]) >= float(trigger["from"]):
			crossing_tick = state.tick()
		guard += 1
	_check(race.last_step_error.is_empty(), "local race steps cleanly: " + race.last_step_error)
	var starts := _aircraft_events(state, "start")
	_check(starts.size() == 1 and starts[0]["participant_id"] == player_two and player_two != player_one,
		"player 2 starts the aircraft, not player 1 (%s)" % str(starts))
	_check(starts.size() == 1 and int(starts[0]["tick"]) == crossing_tick, "it starts on player 2's crossing tick")
	_check(float(_progress(race)[player_one]) < float(trigger["from"]), "player 1 stayed behind the trigger")
	for _tick in range(TRACK_TICKS):
		await _step(race, samples)
	var pose := view.aircraft_node().global_transform
	race.snap_presentation()
	_check(view.aircraft_node().global_transform == pose, "presenting again for the views does not move the aircraft")
	_check(state.tick() == race._ticks_advanced, "the four-view state advanced once per committed tick (%d, %d)" % [state.tick(), race._ticks_advanced])
	_summary["local_start_participant"] = player_two
	_summary["local_ticks"] = state.tick()
	_summary["local_start_tick"] = crossing_tick
	_summary["local_pose"] = str(pose.origin)
	await _close(race)
	return pose


func _local_config(p_players: int) -> LocalRaceConfig:
	var course_revision := ""
	for entry: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://content/courses/catalog.json"))["entries"]:
		if entry["course_id"] == "course.riviera_run":
			course_revision = str(entry["revision"])
	var car_revision := ""
	for entry: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/catalog.json"))["entries"]:
		if entry["car_id"] == "car.sparrow":
			car_revision = str(entry["revision"])
	var players: Array = []
	for slot in range(p_players):
		var device := PlayerRoster.Device.gamepad(slot, "spectacle-test-%d" % slot, "Test Pad %d" % slot)
		players.append({
			"slot": slot, "device_id": device.id(), "device_kind": "gamepad",
			"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
			"car_id": "car.sparrow", "car_revision": car_revision, "ready": true,
			"settings": {
				"stability_assist": PlayerRoster.STABILITY_STRONG, "auto_accelerate": false,
				"steering_smoothing": 0.25, "camera_mode": PlayerRoster.CAMERA_CHASE,
				"fov_deg": 70.0, "hud_scale": 1.0,
			},
			"binding_preset": BindingPreset.for_device(device.kind).to_dictionary(),
			"control_preference": {"mapping_id": device.default_mapping_id(), "deadzone": 0.15},
		})
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run", "course_revision": course_revision,
		"host_slot": 0, "players": players, "stock_loaners": true, "career_rewards": false,
	})
	_check(checked.ok, "local fixture validates: " + checked.message)
	return checked.config


func _reset(p_race: RaceWorld, p_id: String, p_anchor_station_m: float) -> void:
	var decision := Rules.Decision.new()
	decision.shortcut_penalty = Rules.PENALTY_RESET
	decision.reset_anchor_index = 0
	decision.reset_anchor_station_s = p_anchor_station_m
	p_race.simulation._recover(p_race.simulation.state.participant(p_id), p_race.simulation.cars[p_id], decision)


## The finish spectators stand behind the roadside tree row, which RaceWorld
## clears in front of them. Seen from a chase-camera eye at their trigger,
## every head must clear each baked tree's trunk and canopy (the tree
## generator's default proportions times the tree's scale).
func _check_spectators_in_sight(p_race: RaceWorld, p_view: RivieraSpectacles) -> void:
	var stand: Dictionary = {}
	for entry: Dictionary in p_view.get_meta(&"riviera_spectacle_summary", {}).get("spectacles", []):
		if entry["spectacle_id"] == SPECTATORS:
			stand = entry
	_check(int(stand.get("places_left_out_for_trees", -1)) == 0, "no spectator place is left out for a tree (%s)" % str(stand))
	var pose: Dictionary = p_race.simulation._route_pose_at(float(_trigger(SPECTATORS)["from"]) - CHASE_BACK_M)
	var plan: Vector2 = pose["position"]
	var eye := Vector3(plan.x, float(pose["height_m"]) + CHASE_HEIGHT_M, -plan.y)
	var bases := p_view.spectator_bases()
	var trees := p_view.trees()
	var in_sight := 0
	for base in bases:
		if _in_sight(eye, base.origin + Vector3.UP * HEAD_HEIGHT_M, trees):
			in_sight += 1
	_summary["spectators_in_sight"] = "%d/%d" % [in_sight, bases.size()]
	_check(not bases.is_empty() and in_sight == bases.size(),
		"every finish spectator is in sight from a chase eye at the trigger (%d of %d)" % [in_sight, bases.size()])


static func _in_sight(p_eye: Vector3, p_target: Vector3, p_trees: Array[Vector4]) -> bool:
	var a := Vector2(p_eye.x, p_eye.z)
	var ab := Vector2(p_target.x, p_target.z) - a
	for tree in p_trees:
		var center := Vector2(tree.x, tree.z)
		var t := clampf((center - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var miss := (a + ab * t).distance_to(center)
		var height := lerpf(p_eye.y, p_target.y, t) - tree.y
		var trunk_top := CourseTreeGenerator.DEFAULT_TREE_TRUNK_HEIGHT_M * tree.w
		var canopy_top := trunk_top + CourseTreeGenerator.DEFAULT_TREE_CANOPY_HEIGHT_M * tree.w
		if miss < CourseTreeGenerator.DEFAULT_TREE_TRUNK_RADIUS_M * tree.w and height < trunk_top:
			return false
		if miss < CourseTreeGenerator.DEFAULT_TREE_CANOPY_RADIUS_M * tree.w and height >= trunk_top and height <= canopy_top:
			return false
	return true


static func _trigger(p_id: String = AIRCRAFT) -> Dictionary:
	var resolution: Dictionary = CourseScenerySource.load_course(
		FileAccess.get_file_as_string("res://content/courses/scenery/riviera_run.json"),
		FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))["resolution"].to_dictionary()
	for record: Dictionary in resolution["spectacles"]:
		if record["spectacle_id"] == p_id:
			return {"from": float(record["trigger_from_s"]), "to": float(record["trigger_to_s"])}
	return {"from": INF, "to": INF}


static func _progress(p_race: RaceWorld) -> Dictionary:
	var out := {}
	for id: String in p_race.simulation.cars:
		out[id] = p_race.simulation.state.participant(id).progress_m
	return out


static func _max_ai_progress(p_race: RaceWorld) -> float:
	var best := 0.0
	for id: String in p_race.simulation.cars:
		var participant: RaceSimulation.RaceState.RaceParticipant = p_race.simulation.state.participant(id)
		if not participant.is_human:
			best = maxf(best, participant.progress_m)
	return best


static func _aircraft_events(p_state: CourseSpectacleState, p_name: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in p_state.timeline():
		if event["spectacle_id"] == AIRCRAFT and (p_name.is_empty() or event["event"] == p_name):
			out.append(event)
	return out


## Every aircraft request outcome so far (start, coalesce, queue, merge).
static func _requests(p_state: CourseSpectacleState) -> int:
	var count := 0
	for event in _aircraft_events(p_state):
		if str(event["event"]) in ["start", "coalesce", "queue", "merge"]:
			count += 1
	return count


static func _views(p_race: RaceWorld) -> Array[Node]:
	var out: Array[Node] = []
	for node in p_race.find_children("*", "Node3D", true, false):
		if node is RivieraSpectacles:
			out.append(node)
	return out


static func _aircraft_nodes(p_root: Node) -> Array[Node]:
	var out: Array[Node] = []
	for node in p_root.find_children("*", "Node3D", true, false):
		if str(node.get_meta(&"spectacle_id", "")) == AIRCRAFT:
			out.append(node)
	return out


## Commits one tick, then lets an engine frame pass at the real-race bound
## (see the header).
func _step(p_race: RaceWorld, p_samples: Variant = null) -> void:
	p_race.advance_fixed_tick(null, p_samples)
	_steps += 1
	if _steps % Engine.max_physics_steps_per_frame == 0:
		await process_frame


## Marks progress in the log, so a run stopped by its time limit shows where.
func _phase(p_name: String) -> void:
	print("RIVIERA_SPECTACLES_WORLD_PHASE %s at %d ms" % [p_name, Time.get_ticks_msec()])


func _close(p_race: RaceWorld) -> void:
	p_race.queue_free()
	for _frame in range(8):
		await process_frame


func _check(p_condition: bool, p_message: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_message)
		printerr("FAIL: ", p_message)
