extends SceneTree
## ci-timeout: 300
## The free-floating HUD text overlays (solo RaceStatus/Results and each
## split-screen seat status) carry the same dark translucent panel as the
## SpeedHud and minimap, so text stays readable over bright scenery. The solo
## status line is rebuilt every rendered frame, so it must still update on
## state changes while repeated updates of an unchanged state are idempotent.
## Run with: godot --headless --path <checkout> --script tests/presentation/test_hud_overlay_backdrop.gd

const RACE := preload("res://scenes/race.tscn")
const COURSE_ID := "course.riviera_run"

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
	await _solo_backdrops_and_status()
	await _local_seat_backdrop()
	FlowScene.profile_snapshot = {}
	print("HUD_OVERLAY_BACKDROP_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	AppQuit.request(self, 0 if failures.is_empty() else 1)


func solo_config() -> EventConfig.Config:
	var config := EventConfig.default_config()
	# Quick Race's running status line carries POS/LAP; Time Attack's does not.
	config.mode = "quick_race"
	config.course_id = COURSE_ID
	config.car_id = "car.balanced_starter"
	config.participant_count = 8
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


func _is_backdrop(label: Label) -> bool:
	var box := label.get_theme_stylebox("normal")
	return box is StyleBoxFlat and (box as StyleBoxFlat).bg_color.a >= 0.5


func _solo_backdrops_and_status() -> void:
	FlowScene.profile_snapshot = {}
	var world := RACE.instantiate() as RaceWorld
	world.event_config = solo_config()
	world.bind_solo_profile(null, ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile)
	if not await start(world):
		await finish(world)
		return
	check(_is_backdrop(world._status), "solo status label has a dark translucent backdrop")
	check(_is_backdrop(world._results), "solo results label has a dark translucent backdrop")
	world.advance_fixed_tick()
	world._update_status()
	var first := world._status.text
	world._update_status()
	check(world._status.text == first, "repeated status updates of an unchanged state are idempotent")
	for tick in range(200):
		world.advance_fixed_tick()
	world._update_status()
	check(world._status.text != first and world._status.text.contains("POS"),
		"status text updates once the race is running")
	world.toggle_pause()
	world._update_status()
	check(world._status.text == "PAUSED", "pause state reaches the status line")
	world.toggle_pause()
	await finish(world)


func player(slot: int, device: PlayerRoster.Device, car_revision: String) -> Dictionary:
	var kind := "keyboard" if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad"
	return {
		"slot": slot, "device_id": device.id(), "device_kind": kind,
		"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
		"car_id": "car.sparrow", "car_revision": car_revision, "ready": true, "settings": PlayerRoster.SlotSettings.new().to_dictionary(),
		"binding_preset": BindingPreset.for_device(device.kind).to_dictionary(),
		"control_preference": {"mapping_id": device.default_mapping_id(), "deadzone": 0.15},
	}


func _local_seat_backdrop() -> void:
	FlowScene.profile_snapshot = {}
	var course_revision := ""
	for entry: Dictionary in CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")["entries"]:
		if entry["course_id"] == COURSE_ID:
			course_revision = entry["revision"]
	var car_revision := ""
	for entry: Dictionary in CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")["entries"]:
		if entry["car_id"] == "car.sparrow":
			car_revision = entry["revision"]
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": COURSE_ID, "course_revision": course_revision,
		"host_slot": 0, "players": [player(0, PlayerRoster.Device.keyboard(), car_revision), player(2, PlayerRoster.Device.gamepad(1, "seat-guid", "Seat Pad"), car_revision)],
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
	var label := world._local_view._hud_layers[0].get_node("Status") as Label
	check(_is_backdrop(label), "split-screen seat status has a dark translucent backdrop")
	var changed := world._local_view.set_seat_status(0, "P1   POS 1/2")
	check(changed and label.text == "P1   POS 1/2", "seat status accepts a new label")
	check(world._local_view.set_seat_status(0, "P1   POS 1/2"), "repeated seat status assignment stays accepted")
	await finish(world)
