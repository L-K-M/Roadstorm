extends SceneTree
## ci-timeout: 300
## RaceWorld applies slot settings per seat: the solo human takes the host
## settings saved in its profile (assists, smoothing, camera, FOV, HUD scale,
## Time Attack and Arcade Rush identity), each local seat takes its own lobby
## settings, AI stay on Standard, and default settings change nothing.
## Run with: godot --headless --path <checkout> --script tests/presentation/test_race_world_seat_settings.gd
##
## Only APIs that predate seat assists are used, so the unmodified tree fails
## on behaviour, not on a parse error.

const RACE := preload("res://scenes/race.tscn")
const STANDARD_START_DEG := 50.0
const STRONG_START_DEG := 40.0
## Stock digital ramp and the ramp at maximum steering smoothing.
const STOCK_RAMP := 4.0
const SMOOTHEST_RAMP := 1.0
## PlayerRoster's default slot FOV, written out so a change shows here.
const SLOT_DEFAULT_FOV_DEG := 75.0
## Countdown ticks plus margin, so commands reach the running race.
const PAST_GO_TICKS := 200
## Record label of the assisted profile below: Strong plus auto-accelerate at
## assist tuning revision 1 (pinned in tests/modes/test_assist_record_identity.gd).
const ASSISTED_LABEL := "strong+auto_accelerate.r1"
const PINNED_STANDARD_TA_KEY := "ta1.d41eced5f4880f285c1e561f3708bab1bb19403c6e88dcea56840b123826c30c"

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	await _solo_time_attack()
	await _solo_arcade_rush()
	await _solo_defaults()
	await _local_seats()
	FlowScene.profile_snapshot = {}
	print("RACE_WORLD_SEAT_SETTINGS_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	AppQuit.request(self, 0 if failures.is_empty() else 1)


func assisted_profile() -> Dictionary:
	var profile := ProfileSchemaV2.default_profile()
	profile["slot_preferences"][0]["settings"] = {
		"stability_assist": PlayerRoster.STABILITY_STRONG, "auto_accelerate": true,
		"steering_smoothing": 1.0, "camera_mode": PlayerRoster.CAMERA_HOOD,
		"fov_deg": 90.0, "hud_scale": 1.3,
	}
	return ProfileSchemaV2.seal(profile).profile


func solo_config(mode: String) -> EventConfig.Config:
	var config := EventConfig.default_config()
	config.mode = mode
	config.course_id = "course.riviera_run"
	config.car_id = "car.balanced_starter"
	config.participant_count = 1 if mode in ["time_attack", "arcade_rush"] else 8
	config.seeded_grid = false
	return config


func start(world: RaceWorld) -> bool:
	root.add_child(world)
	current_scene = world
	await process_frame
	await process_frame
	check(world._initialized, "race initializes: " + world.setup_error)
	if world._initialized:
		world.set_physics_process(false)
	return world._initialized


func finish(world: RaceWorld) -> void:
	current_scene = null
	world.queue_free()
	await process_frame


func _solo_time_attack() -> void:
	FlowScene.profile_snapshot = {}
	var world := RACE.instantiate() as RaceWorld
	world.event_config = solo_config("time_attack")
	world.bind_solo_profile(null, assisted_profile())
	if not await start(world):
		await finish(world)
		return
	var human: RaceSimulation.CarRuntime = world.simulation.cars[RaceWorld.HUMAN_ID]
	check(human.drift_tuning.stability_start_deg == STRONG_START_DEG, "saved Strong assist reaches the solo car")
	check(world._time_attack_identity()["assists"] == ASSISTED_LABEL, "Time Attack identity records the assists used and their revision")
	check(world._time_attack.session.snapshot()["medal_status"] == "ineligible", "assisted Time Attack is not a Standard medal run")
	check(world.camera_rig.get_mode() == CameraRig.Mode.HOOD, "saved hood camera applies")
	check(is_equal_approx(world.camera_rig.get_camera().fov, 90.0), "saved FOV applies")
	check(is_equal_approx(world.speed_hud.get_hud_scale(), 1.3), "saved HUD scale applies")
	check(world._keyboard_slot.get_digital_ramp_per_second() == SMOOTHEST_RAMP, "saved steering smoothing applies to the keyboard ramp")
	for _tick in PAST_GO_TICKS:
		world.advance_fixed_tick()
	check(world.last_step_error.is_empty(), "assisted solo race steps: " + world.last_step_error)
	check(world.simulation.state.phase == RaceState.Phase.RUNNING, "assisted solo race reached GO")
	check(world.simulation.cars[RaceWorld.HUMAN_ID].executed_command.throttle == 1.0, "auto-accelerate drives without throttle input")
	await finish(world)


func _solo_arcade_rush() -> void:
	FlowScene.profile_snapshot = assisted_profile()
	var world := RACE.instantiate() as RaceWorld
	world.event_config = solo_config("arcade_rush")
	if not await start(world):
		await finish(world)
		return
	check(world._rush_reference["binding"]["assists"] == ASSISTED_LABEL, "Arcade Rush binding records the assists used and their revision")
	check(world.simulation.cars[RaceWorld.HUMAN_ID].drift_tuning.stability_start_deg == STRONG_START_DEG, "Arcade Rush car uses the saved assist")
	await finish(world)


func _solo_defaults() -> void:
	FlowScene.profile_snapshot = {}
	var world := RACE.instantiate() as RaceWorld
	world.event_config = solo_config("time_attack")
	if not await start(world):
		await finish(world)
		return
	check(world._time_attack_identity()["assists"] == "standard", "default Time Attack identity stays standard")
	check(TimeAttackRecords.key_for_validated_identity(world._time_attack_identity()) == PINNED_STANDARD_TA_KEY, "default Time Attack key is the pre-assist key")
	check(world._time_attack.session.snapshot()["medal_status"] == "ready", "default stock Comet keeps Standard medals")
	await finish(world)
	world = RACE.instantiate() as RaceWorld
	world.event_config = solo_config("quick_race")
	if not await start(world):
		await finish(world)
		return
	for id: String in world.simulation.cars:
		check(world.simulation.cars[id].drift_tuning.stability_start_deg == STANDARD_START_DEG, "%s uses Standard by default" % id)
	for record: Dictionary in world.simulation.initial_state()["participants"]:
		check(not record.has("stability_assist"), "default capture shape unchanged for " + str(record["participant_id"]))
	check(world.camera_rig.get_mode() == CameraRig.Mode.CHASE, "default solo camera is chase")
	# The one visible default change: solo used the rig's 70 degrees before.
	check(is_equal_approx(world.camera_rig.get_camera().fov, SLOT_DEFAULT_FOV_DEG), "default solo FOV is the slot default 75")
	for mode in range(CameraRig.MODE_COUNT):
		check(is_equal_approx(world.camera_rig.get_fov_preference(mode), SLOT_DEFAULT_FOV_DEG), "default solo FOV covers camera mode %d" % mode)
	check(world.speed_hud.get_hud_scale() == 1.0, "default HUD scale is 100%")
	check(world._keyboard_slot.get_digital_ramp_per_second() == STOCK_RAMP, "default keyboard ramp is stock")
	for _tick in PAST_GO_TICKS:
		world.advance_fixed_tick()
	check(world.simulation.state.phase == RaceState.Phase.RUNNING, "default solo race reached GO")
	check(world.simulation.cars[RaceWorld.HUMAN_ID].executed_command.throttle == 0.0, "no throttle without input by default")
	await finish(world)


func player(slot: int, device: PlayerRoster.Device, settings: Dictionary, car_revision: String) -> Dictionary:
	var kind := "keyboard" if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad"
	return {
		"slot": slot, "device_id": device.id(), "device_kind": kind,
		"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
		"car_id": "car.sparrow", "car_revision": car_revision, "ready": true, "settings": settings,
		"binding_preset": BindingPreset.for_device(device.kind).to_dictionary(),
		"control_preference": {"mapping_id": device.default_mapping_id(), "deadzone": 0.15},
	}


## Two lobby seats with different settings on the real eight-car grid.
func _local_seats() -> void:
	FlowScene.profile_snapshot = assisted_profile()
	var course_revision := ""
	for entry: Dictionary in CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")["entries"]:
		if entry["course_id"] == "course.riviera_run":
			course_revision = entry["revision"]
	var car_revision := ""
	for entry: Dictionary in CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")["entries"]:
		if entry["car_id"] == "car.sparrow":
			car_revision = entry["revision"]
	var host := PlayerRoster.SlotSettings.new().to_dictionary()
	host["stability_assist"] = PlayerRoster.STABILITY_STRONG
	host["camera_mode"] = PlayerRoster.CAMERA_HOOD
	var guest := PlayerRoster.SlotSettings.new().to_dictionary()
	guest["auto_accelerate"] = true
	guest["camera_mode"] = PlayerRoster.CAMERA_NEAR_CHASE
	guest["fov_deg"] = 100.0
	var pad := PlayerRoster.Device.gamepad(1, "seat-guid", "Seat Pad")
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run", "course_revision": course_revision,
		"host_slot": 0, "players": [player(0, PlayerRoster.Device.keyboard(), host, car_revision), player(2, pad, guest, car_revision)],
		"stock_loaners": true, "career_rewards": false,
	})
	check(checked.ok, "local lineup validates: " + checked.message)
	if not checked.ok:
		return
	var world := RACE.instantiate() as RaceWorld
	world.local_config = checked.config
	if not await start(world):
		await finish(world)
		return
	var host_id: String = world._participant_for_slot[0]
	var guest_id: String = world._participant_for_slot[2]
	check(world.simulation.cars[host_id].drift_tuning.stability_start_deg == STRONG_START_DEG, "host seat gets its Strong assist")
	check(world.simulation.cars[guest_id].drift_tuning.stability_start_deg == STANDARD_START_DEG, "guest seat keeps its Standard assist")
	for id: String in world.simulation.cars:
		if id != host_id and id != guest_id:
			check(world.simulation.cars[id].drift_tuning.stability_start_deg == STANDARD_START_DEG, "AI %s stays Standard" % id)
	check(world._local_camera(0).get_mode() == CameraRig.Mode.HOOD and world._local_camera(2).get_mode() == CameraRig.Mode.NEAR_CHASE, "each seat keeps its own camera")
	check(is_equal_approx(world._local_camera(2).get_camera().fov, 100.0) and is_equal_approx(world._local_camera(0).get_camera().fov, PlayerRoster.DEFAULT_FOV_DEG), "each seat keeps its own FOV")
	# As in the local exhibition lab: the headless window starts the shared
	# race paused, and the host resumes it.
	if world.paused:
		world.toggle_pause()
	check(not world.paused and world.simulation.state.phase != RaceState.Phase.FINISHED, "local race runs")
	var samples := {0: InputRouter.neutral_frame(), 2: InputRouter.neutral_frame()}
	for _tick in PAST_GO_TICKS:
		world.advance_fixed_tick(null, samples)
	check(world.last_step_error.is_empty(), "local race steps: " + world.last_step_error)
	check(world.simulation.cars[guest_id].executed_command.throttle == 1.0, "guest auto-accelerate drives its own car")
	check(world.simulation.state.phase == RaceState.Phase.RUNNING, "local race reached GO")
	check(world.simulation.cars[host_id].executed_command.throttle == 0.0, "host seat gets no auto-accelerate")
	await finish(world)
