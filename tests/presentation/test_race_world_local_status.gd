extends SceneTree
## ci-timeout: 300
## A live local race hides the shared RaceStatus label, so RaceWorld skips the
## global solo status text (including the redundant RaceState.ranking() read)
## while the per-seat statuses carry the readout. The shared start signal,
## the local seat statuses and the global pause notice must still update.
## Run with: godot --headless --path <checkout> --script tests/presentation/test_race_world_local_status.gd

const RACE := preload("res://scenes/race.tscn")
## Mid-countdown and past-GO tick counts for the 3 s / 36-tick start window.
const COUNTDOWN_TICKS := 90
const PAST_GO_TICKS := 200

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
	FlowScene.profile_snapshot = {}
	await _local_status()
	FlowScene.profile_snapshot = {}
	print("RACE_WORLD_LOCAL_STATUS_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	AppQuit.request(self, 0 if failures.is_empty() else 1)


func player(slot: int, device: PlayerRoster.Device, car_revision: String) -> Dictionary:
	var kind := "keyboard" if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad"
	return {
		"slot": slot, "device_id": device.id(), "device_kind": kind,
		"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
		"car_id": "car.sparrow", "car_revision": car_revision, "ready": true, "settings": PlayerRoster.SlotSettings.new().to_dictionary(),
		"binding_preset": BindingPreset.for_device(device.kind).to_dictionary(),
		"control_preference": {"mapping_id": device.default_mapping_id(), "deadzone": 0.15},
	}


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


func seat_status_label(world: RaceWorld, slot: int) -> Label:
	var index: int = world._local_view.get_panel_index_for_slot(slot)
	if index < 0:
		return null
	return world._local_view._hud_layers[index].get_node_or_null("Status") as Label


func _local_status() -> void:
	var course_revision := ""
	for entry: Dictionary in CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")["entries"]:
		if entry["course_id"] == "course.riviera_run":
			course_revision = entry["revision"]
	var car_revision := ""
	for entry: Dictionary in CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")["entries"]:
		if entry["car_id"] == "car.sparrow":
			car_revision = entry["revision"]
	var pad := PlayerRoster.Device.gamepad(1, "seat-guid", "Seat Pad")
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run", "course_revision": course_revision,
		"host_slot": 0, "players": [player(0, PlayerRoster.Device.keyboard(), car_revision), player(2, pad, car_revision)],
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
	# As in the seat-settings test: the headless window starts the shared race
	# paused, and the host resumes it.
	if world.paused:
		world.toggle_pause()
	check(not world.paused, "local race resumed")
	var start_label := world.get_node_or_null("RaceHud/StartSignal") as Label
	check(start_label != null, "local race has the shared start signal")
	var samples := {0: InputRouter.neutral_frame(), 2: InputRouter.neutral_frame()}
	for _tick in COUNTDOWN_TICKS:
		world.advance_fixed_tick(null, samples)
	await process_frame
	await process_frame
	check(start_label != null and start_label.visible and not start_label.text.is_empty(),
		"shared start signal still counts down in a local race")
	for _tick in PAST_GO_TICKS - COUNTDOWN_TICKS:
		world.advance_fixed_tick(null, samples)
	await process_frame
	await process_frame
	check(world.simulation.state.phase == RaceState.Phase.RUNNING, "local race reached GO")
	check(world.last_step_error.is_empty(), "local race steps: " + world.last_step_error)
	check(not world._status.visible, "live local race keeps RaceStatus hidden")
	# The hidden label keeps its last written text; the running readout
	# ("POS ... LAP ... ATTEMPT ...") must never be formatted for it.
	check(not world._status.text.contains("POS"), "hidden RaceStatus is not reformatted while live")
	var seat_label := seat_status_label(world, 0)
	check(seat_label != null and seat_label.text.contains("POS") and seat_label.text.contains("LAP"),
		"host seat status carries the live readout")
	world.toggle_pause()
	await process_frame
	await process_frame
	check(world.paused and world._status.visible, "pause shows the global status label")
	check(world._status.text.begins_with("PAUSED"), "pause notice text is written")
	world.toggle_pause()
	await process_frame
	await process_frame
	check(not world.paused and not world._status.visible, "resume hides the global status label again")
	await finish(world)
