extends SceneTree
## ci-timeout: 300
## RaceWorld keeps the solo HUD neighbours clear of the SpeedHud widget at
## both supported HUD scales. At 1.0 the RaceStatus, Results, AbandonConfirm
## and FlowButtons keep the original base positions; at 1.5 they move with the
## scaled SpeedHud content rect so the enlarged widget no longer overlaps the
## status line, the confirm panel or the pause controls. A local split-screen
## race keeps the base positions because it never applies a solo HUD scale.
## Run with: godot --headless --path <checkout> --script tests/presentation/test_race_world_solo_hud_layout.gd
##
## The geometry checks use the SpeedHud base metrics written out below, so the
## unmodified tree fails on behaviour (the overlays stay at the 1.0 positions
## under the 1.5 widget), not on a missing API.

const RACE := preload("res://scenes/race.tscn")
## SpeedHud base content rect at HUD scale 1.0, from speed_hud.gd's
## BASE_MARGIN and BASE_CONTENT_SIZE; a layout change there shows here.
const BASE_CONTENT_RECT := Rect2(16, 16, 360, 172)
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
	await _solo_base_layout()
	await _solo_scaled_layout()
	await _local_layout_unchanged()
	FlowScene.profile_snapshot = {}
	print("RACE_WORLD_SOLO_HUD_LAYOUT_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	AppQuit.request(self, 0 if failures.is_empty() else 1)


func profile_with_hud_scale(scale: float) -> Dictionary:
	var profile := ProfileSchemaV2.default_profile()
	profile["slot_preferences"][0]["settings"]["hud_scale"] = scale
	return ProfileSchemaV2.seal(profile).profile


func solo_config() -> EventConfig.Config:
	var config := EventConfig.default_config()
	config.mode = "time_attack"
	config.course_id = COURSE_ID
	config.car_id = "car.balanced_starter"
	config.participant_count = 1
	config.seeded_grid = false
	return config


## Lobby seat record in the LocalRaceConfig wire shape, as the seat-settings
## test builds it.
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


func _solo_base_layout() -> void:
	FlowScene.profile_snapshot = {}
	var world := RACE.instantiate() as RaceWorld
	world.event_config = solo_config()
	world.bind_solo_profile(null, profile_with_hud_scale(1.0))
	if not await start(world):
		await finish(world)
		return
	check(world.speed_hud.get_hud_scale() == 1.0, "solo HUD scale is 1.0")
	if world.speed_hud.has_method("get_contents_rect"):
		check(world.speed_hud.get_contents_rect() == BASE_CONTENT_RECT,
			"1.0 content rect is the base 360x172 at (16, 16)")
	check(world._status.position == Vector2(420, 18), "RaceStatus keeps the base position at 1.0")
	check(world._results.position == Vector2(420, 90), "Results keeps the base position at 1.0")
	check(world._confirm.position == Vector2(420, 200), "AbandonConfirm keeps the base position at 1.0")
	check(world._buttons.position == Vector2(20, 220), "FlowButtons keep the base position at 1.0")
	_check_start_signal(world)
	await finish(world)


func _solo_scaled_layout() -> void:
	FlowScene.profile_snapshot = {}
	var world := RACE.instantiate() as RaceWorld
	world.event_config = solo_config()
	world.bind_solo_profile(null, profile_with_hud_scale(1.5))
	if not await start(world):
		await finish(world)
		return
	var hud_rect := Rect2(BASE_CONTENT_RECT.position * 1.5, BASE_CONTENT_RECT.size * 1.5)
	check(is_equal_approx(world.speed_hud.get_hud_scale(), 1.5), "solo HUD scale is 1.5")
	if world.speed_hud.has_method("get_contents_rect"):
		check(world.speed_hud.get_contents_rect() == hud_rect,
			"the bounds API reports the scaled base metrics")
	check(world._status.position.x >= hud_rect.end.x, "RaceStatus clears the scaled widget")
	check(world._results.position.x >= hud_rect.end.x, "Results clears the scaled widget")
	check(world._confirm.position.x >= hud_rect.end.x, "AbandonConfirm clears the scaled widget")
	check(world._buttons.position.y >= hud_rect.end.y, "FlowButtons clear the scaled widget")
	var start_label := world.get_node_or_null("RaceHud/StartSignal") as Label
	check(start_label != null and start_label.position.y >= hud_rect.end.y,
		"start signal clears the scaled speed widget")
	await finish(world)


func _local_layout_unchanged() -> void:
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
	check(world._status.position == Vector2(420, 18), "local RaceStatus keeps the base position")
	check(world._results.position == Vector2(420, 90), "local Results keeps the base position")
	check(world._confirm.position == Vector2(420, 200), "local AbandonConfirm keeps the base position")
	check(world._buttons.position == Vector2(20, 220), "local FlowButtons keep the base position")
	var start_label := world.get_node_or_null("RaceHud/StartSignal") as Label
	check(start_label != null and start_label.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"split-screen has one shared signal that does not capture clicks")
	await finish(world)


func _check_start_signal(world: RaceWorld) -> void:
	var start_label := world.get_node_or_null("RaceHud/StartSignal") as Label
	check(start_label != null, "race has a start signal")
	if start_label == null:
		return
	var signal_texts: Array[String] = []
	for tick in range(185):
		world.advance_fixed_tick()
		world._update_status()
		if start_label.visible and not signal_texts.has(start_label.text):
			signal_texts.append(start_label.text)
		if start_label.text == "GO":
			break
	check(signal_texts == ["3", "2", "1", "GO"], "start cue follows committed countdown ticks")
	world.toggle_pause()
	check(not start_label.visible, "pause hides the start signal")
	world.toggle_pause()
	check(start_label.visible and start_label.text == "GO", "resume restores the current signal")
	for tick in range(36):
		world.advance_fixed_tick()
	world._update_status()
	check(not start_label.visible, "start signal clears once the race is under way")
