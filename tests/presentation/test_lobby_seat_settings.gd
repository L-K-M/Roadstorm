extends SceneTree
## ci-timeout: 120
## Lobby seat settings: the host starts from the profile's saved host settings
## and saves changes through ProfileSession; a guest starts from defaults, can
## change only its own settings with its own device, and is never saved.
## Gamepad and keyboard navigation use synthetic frames; no controller
## hardware is involved.
## Run with: godot --headless --path <checkout> --script tests/presentation/test_lobby_seat_settings.gd
##
## APIs added with seat assists are reached through `call()`, so the
## unmodified tree fails these checks on behaviour instead of a parse error.

const LOBBY := preload("res://scenes/lobby.tscn")
const DT := 1.0 / 60.0

var checks := 0
var failures: Array[String] = []
var courses: Array = []
var cars: Array = []
var folder := ""


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	courses = CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")["entries"]
	cars = CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")["entries"]
	folder = "user://seat-settings-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	_model_host_saved_guest_not()
	_model_without_saved_profile()
	await _screen_navigation()
	await _native_gui_ownership()
	await _host_controls_ownership()
	_remove_folder()
	print("LOBBY_SEAT_SETTINGS_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func frame(buttons := 0, keys: Array = []) -> Dictionary:
	var value := InputRouter.neutral_frame()
	value["buttons"] = buttons
	value["keys"] = keys
	return value


func join(lobby: LocalLobbyScreen, device: PlayerRoster.Device) -> void:
	var press := frame(1 << JOY_BUTTON_A) if device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD else frame(0, [KEY_ENTER])
	lobby.poll(DT, {device.id(): press})
	lobby.poll(DT, {device.id(): frame()})


func saved_profile(primary: String) -> Dictionary:
	var profile := ProfileSchemaV2.default_profile()
	profile["slot_preferences"][0]["settings"]["camera_mode"] = PlayerRoster.CAMERA_HOOD
	profile["slot_preferences"][0]["settings"]["fov_deg"] = 90.0
	# Entry 1 is not a guest preset: a guest must ignore it.
	profile["slot_preferences"][1]["settings"]["camera_mode"] = PlayerRoster.CAMERA_HOOD
	profile["slot_preferences"][1]["settings"]["stability_assist"] = PlayerRoster.STABILITY_STRONG
	var sealed := ProfileSchemaV2.seal(profile)
	check(sealed.ok, "fixture profile seals")
	var session := ProfileSession.new(primary, primary + ".bak", "player_one", "seat-settings-fixture")
	var written := session.save(sealed.profile)
	check(written.ok, "fixture profile written: " + written.message)
	return written.profile


func disk_profile(primary: String) -> Dictionary:
	var loaded := ProfileSession.new(primary, primary + ".bak", "player_one", "seat-settings-reader").load()
	check(loaded.ok, "profile reloads from disk: " + loaded.message)
	return loaded.profile


func _model_host_saved_guest_not() -> void:
	var primary := folder.path_join("profile.json")
	var profile := saved_profile(primary)
	var session := ProfileSession.new(primary, primary + ".bak", "player_one", "seat-settings-lobby")
	check(session.load().ok, "lobby session holds the saved baseline")
	var lobby := LocalLobbyScreen.new()
	check(lobby.initialize_model(profile, courses, cars, true), "lobby model initializes")
	lobby.call("initialize_model", profile, courses, cars, true, session)
	var keyboard := PlayerRoster.Device.keyboard()
	var pad := PlayerRoster.Device.gamepad(0, "guest-guid", "Guest Pad")
	check(lobby.attach_device(keyboard)["ok"] and lobby.attach_device(pad)["ok"], "devices attach")
	join(lobby, keyboard)
	join(lobby, pad)
	var roster := lobby.router.roster()
	check(roster.host_slot() == 0 and roster.slot_index_for_device(pad) == 1, "keyboard hosts slot 0, pad is guest slot 1")
	check(roster.slot_settings(0).camera_mode == PlayerRoster.CAMERA_HOOD and roster.slot_settings(0).fov_deg == 90.0, "host starts from the saved host settings")
	check(roster.slot_settings(1).to_dictionary() == PlayerRoster.SlotSettings.new().to_dictionary(), "guest starts from defaults, not profile entry 1")
	var generation := int(profile["generation"])

	var host := roster.slot_settings(0)
	host.stability_assist = PlayerRoster.STABILITY_STRONG
	host.auto_accelerate = true
	var hosted: Variant = lobby.call("set_slot_settings", 0, host)
	check(hosted is Dictionary and hosted.get("ok", false) and hosted.get("saved", false), "host change saved: " + str(hosted))
	var on_disk := disk_profile(primary)
	var stored: Dictionary = on_disk.get("slot_preferences", [{}])[0].get("settings", {})
	check(stored.get("stability_assist") == PlayerRoster.STABILITY_STRONG and stored.get("auto_accelerate") == true and stored.get("camera_mode") == PlayerRoster.CAMERA_HOOD, "host settings written to profile entry 0")
	check(int(on_disk.get("generation", 0)) == generation + 1, "host save advances one generation")
	check(FlowScene.profile_snapshot.get("generation") == generation + 1, "menu snapshot follows the saved profile")

	var guest := roster.slot_settings(1)
	guest.steering_smoothing = 1.0
	guest.camera_mode = PlayerRoster.CAMERA_NEAR_CHASE
	var guested: Variant = lobby.call("set_slot_settings", 1, guest)
	check(guested is Dictionary and guested.get("ok", false) and not guested.get("saved", true), "guest change applies but is not saved: " + str(guested))
	check(roster.slot_settings(1).camera_mode == PlayerRoster.CAMERA_NEAR_CHASE, "guest setting stored for its seat")
	check(lobby.router.controls_for(1).get_digital_ramp_per_second() == 1.0, "guest smoothing reaches the guest normalizer at once")
	check(lobby.router.controls_for(0).get_digital_ramp_per_second() == 4.0, "guest smoothing leaves the host normalizer")
	check(roster.slot_settings(0).stability_assist == PlayerRoster.STABILITY_STRONG and roster.slot_settings(0).camera_mode == PlayerRoster.CAMERA_HOOD, "guest change leaves the host seat alone")
	on_disk = disk_profile(primary)
	check(int(on_disk.get("generation", 0)) == generation + 1, "guest change writes nothing")
	check(on_disk.get("slot_preferences", [{}, {}])[1]["settings"]["camera_mode"] == PlayerRoster.CAMERA_HOOD, "guest change never touches profile entry 1")

	var unchanged: Variant = lobby.call("set_slot_settings", 0, roster.slot_settings(0))
	check(unchanged is Dictionary and unchanged.get("saved", false) and int(disk_profile(primary).get("generation", 0)) == generation + 1, "unchanged host settings need no write")

	# A race result waiting to be saved blocks the host save; nothing is written.
	var frozen := PendingResultStore.freeze(PendingResultStore.MODE_QUICK_RACE, session, disk_profile(primary), {"event_id": "event-000000000001"}, {})
	var held := PendingResultStore.register(frozen.record, "test_hold", "seat settings test") if frozen.ok else null
	check(held != null and held.ok and PendingResultStore.has_pending(), "a pending result is held")
	var pending_host := roster.slot_settings(0)
	pending_host.hud_scale = 1.2
	var blocked: Variant = lobby.call("set_slot_settings", 0, pending_host)
	check(blocked is Dictionary and blocked.get("ok", false) and not blocked.get("saved", true) and str(blocked.get("message", "")).contains("waiting to be saved"),
		"a pending result blocks the host save and says so: " + str(blocked))
	check(roster.slot_settings(0).hud_scale == 1.2, "the blocked host setting still applies in the lobby")
	check(int(disk_profile(primary).get("generation", 0)) == generation + 1, "pending result: nothing written")
	if PendingResultStore.has_pending():
		PendingResultStore.discard(PendingResultStore.pending_digest())
	check(not PendingResultStore.has_pending(), "pending result discarded")
	var resumed: Variant = lobby.call("set_slot_settings", 0, roster.slot_settings(0))
	check(resumed is Dictionary and resumed.get("saved", false) and int(disk_profile(primary).get("generation", 0)) == generation + 2, "with no pending result the host change saves")

	# Host succession: the new host's change saves to entry 0, the old host's
	# change is now a guest change and writes nothing.
	check(lobby.transfer_host(1, 0)["ok"] and roster.host_slot() == 1, "hosting moves to the pad seat")
	var new_host := roster.slot_settings(1)
	new_host.fov_deg = 100.0
	var succeeded: Variant = lobby.call("set_slot_settings", 1, new_host)
	on_disk = disk_profile(primary)
	check(succeeded is Dictionary and succeeded.get("saved", false) and int(on_disk.get("generation", 0)) == generation + 3, "the new host's change saves: " + str(succeeded))
	check(on_disk["slot_preferences"][0]["settings"] == roster.slot_settings(1).to_dictionary(), "entry 0 now holds the new host's settings")
	var old_host := roster.slot_settings(0)
	old_host.fov_deg = 60.0
	var demoted: Variant = lobby.call("set_slot_settings", 0, old_host)
	check(demoted is Dictionary and demoted.get("ok", false) and not demoted.get("saved", true), "the former host's change is not saved")
	check(int(disk_profile(primary).get("generation", 0)) == generation + 3, "former host's change writes nothing")

	# A later lobby with the saved profile gives the host the saved settings.
	var again := LocalLobbyScreen.new()
	check(again.initialize_model(disk_profile(primary), courses, cars, true), "second lobby initializes")
	check(again.attach_device(pad)["ok"], "pad attaches to the second lobby")
	join(again, pad)
	check(again.router.roster().slot_settings(0).fov_deg == 100.0 and again.router.roster().slot_settings(0).camera_mode == PlayerRoster.CAMERA_NEAR_CHASE,
		"first joiner hosts with the last saved host settings")
	lobby.free()
	again.free()


func _model_without_saved_profile() -> void:
	var lobby := LocalLobbyScreen.new()
	check(lobby.initialize_model(ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile, courses, cars, false), "unsaved lobby initializes")
	var pad := PlayerRoster.Device.gamepad(1, "solo-guid", "Solo Pad")
	lobby.attach_device(pad)
	join(lobby, pad)
	var settings := lobby.router.roster().slot_settings(0)
	settings.hud_scale = 1.5
	var result: Variant = lobby.call("set_slot_settings", 0, settings)
	check(result is Dictionary and result.get("ok", false) and not result.get("saved", true), "host without a saved profile applies but does not save")
	check(lobby.router.roster().slot_settings(0).hud_scale == 1.5, "unsaved host setting still applies")
	var bad := lobby.router.roster().slot_settings(0)
	bad.fov_deg = 10.0
	result = lobby.call("set_slot_settings", 0, bad)
	check(result is Dictionary and not result.get("ok", true), "out-of-range setting refused")
	result = lobby.call("set_slot_settings", 3, PlayerRoster.SlotSettings.new())
	check(result is Dictionary and not result.get("ok", true), "empty seat refused")
	lobby.free()


## The real lobby screen with synthetic gamepad and keyboard frames.
func _screen_navigation() -> void:
	FlowScene.profile_snapshot = ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
	FlowScene.has_valid_profile = false
	var screen := LOBBY.instantiate() as LocalLobbyScreen
	root.add_child(screen)
	current_scene = screen
	await process_frame
	check(screen.model != null, "lobby screen loads")
	if screen.model == null:
		return
	screen._test_emit_only = true
	var keyboard := PlayerRoster.Device.keyboard()
	var pad := PlayerRoster.Device.gamepad(2, "nav-guid", "Nav Pad")
	screen.attach_test_device(keyboard)
	screen.attach_test_device(pad)
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER]))
	screen.submit_test_frame(keyboard.id(), frame())
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_A))
	screen.submit_test_frame(pad.id(), frame())
	await process_frame
	var roster: PlayerRoster = screen.model.router.roster()
	check(roster.host_slot() == 0 and roster.slot_index_for_device(pad) == 1, "keyboard host and pad guest joined on screen")
	check(_find_action({"kind": "setting", "field": "stability_assist", "slot": 1}) == null, "seat settings start folded")
	# The pad walks down its own seat to its settings toggle and opens it.
	check(_walk(pad, frame(1 << JOY_BUTTON_DPAD_DOWN), {"kind": "settings_toggle", "slot": 1}), "pad D-pad reaches its own settings toggle")
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER]))
	screen.submit_test_frame(keyboard.id(), frame())
	await process_frame
	check(_find_action({"kind": "setting", "field": "stability_assist", "slot": 1}) == null, "keyboard cannot open the guest's settings")
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_A))
	screen.submit_test_frame(pad.id(), frame())
	await process_frame
	check(_find_action({"kind": "setting", "field": "stability_assist", "slot": 1}) != null, "pad A opens its own settings")
	check(_find_action({"kind": "setting", "field": "stability_assist", "slot": 0}) == null, "opening the guest's settings leaves the host's folded")
	# The pad walks on down its own seat until it reaches its stability option.
	var reached := false
	for _step in 12:
		screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_DPAD_DOWN))
		screen.submit_test_frame(pad.id(), frame())
		var meta: Dictionary = root.gui_get_focus_owner().get_meta("lobby_action", {}) if root.gui_get_focus_owner() != null else {}
		check(meta.is_empty() or int(meta.get("slot", -1)) == 1, "pad focus stays on its own seat")
		if meta.get("kind") == "setting" and meta.get("field") == "stability_assist":
			reached = true
			break
	check(reached, "pad D-pad reaches its own stability setting")
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_DPAD_RIGHT))
	screen.submit_test_frame(pad.id(), frame())
	check(roster.slot_settings(1).stability_assist == PlayerRoster.STABILITY_STRONG, "pad D-pad right changes its own assist")
	check(roster.slot_settings(0).stability_assist == PlayerRoster.STABILITY_STANDARD, "pad change leaves the host seat")
	# The keyboard cannot change the guest's focused option.
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_RIGHT]))
	screen.submit_test_frame(keyboard.id(), frame())
	check(roster.slot_settings(1).stability_assist == PlayerRoster.STABILITY_STRONG, "keyboard cannot change the guest's option")
	# The keyboard opens its own section, then walks to the field of view.
	check(_walk(keyboard, frame(0, [KEY_DOWN]), {"kind": "settings_toggle", "slot": 0}), "keyboard arrows reach the host's settings toggle")
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER]))
	screen.submit_test_frame(keyboard.id(), frame())
	await process_frame
	check(_find_action({"kind": "setting", "field": "fov_deg", "slot": 0}) != null, "Enter opens the host's settings")
	reached = false
	for _step in 14:
		screen.submit_test_frame(keyboard.id(), frame(0, [KEY_DOWN]))
		screen.submit_test_frame(keyboard.id(), frame())
		var meta: Dictionary = root.gui_get_focus_owner().get_meta("lobby_action", {}) if root.gui_get_focus_owner() != null else {}
		if meta.get("kind") == "setting" and meta.get("field") == "fov_deg" and int(meta.get("slot", -1)) == 0:
			reached = true
			break
	check(reached, "keyboard arrows reach the host's field of view")
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_RIGHT]))
	screen.submit_test_frame(keyboard.id(), frame())
	check(roster.slot_settings(0).fov_deg == PlayerRoster.DEFAULT_FOV_DEG + 5.0, "keyboard right raises the host FOV one step")
	check(roster.slot_settings(1).fov_deg == PlayerRoster.DEFAULT_FOV_DEG, "host FOV change leaves the guest")
	check(screen._notice.text.contains("not saved") or screen._notice.text.contains("nothing was saved"), "unsaved host change says it was not saved")
	# Both sections open: nothing may overflow sideways at 100% or 150%.
	for scale: float in [1.0, 1.5]:
		root.content_scale_factor = scale
		await process_frame
		await process_frame
		check(_inside_horizontally(screen, screen.get_viewport_rect().size.x), "open seat settings fit the width at %d%%" % roundi(scale * 100.0))
	root.content_scale_factor = 1.0
	# Ready, then build the lineup: each seat carries its own settings.
	screen.model.set_ready(0, true)
	screen.model.set_ready(1, true)
	check(screen.model.build_config()["ok"], "lineup builds")
	if screen.model.validated_config() != null:
		for player: Dictionary in screen.model.validated_config().players:
			var expected := PlayerRoster.STABILITY_STRONG if int(player["slot"]) == 1 else PlayerRoster.STABILITY_STANDARD
			check(player["settings"]["stability_assist"] == expected, "lineup carries seat %d's own assist" % int(player["slot"]))
	current_scene = null
	screen.queue_free()
	await process_frame


func _remove_folder() -> void:
	var path := ProjectSettings.globalize_path(folder)
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


## Real InputEvents pushed through the viewport, not lobby frames: a mouse, or
## any keyboard or pad acting through Godot's native GUI actions, must not
## change a seat's controls. A plain probe button in the same scene shows the
## same events do reach ordinary controls.
func _native_gui_ownership() -> void:
	FlowScene.profile_snapshot = ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
	FlowScene.has_valid_profile = false
	var screen := LOBBY.instantiate() as LocalLobbyScreen
	root.add_child(screen)
	current_scene = screen
	await process_frame
	check(screen.model != null, "native-input lobby loads")
	if screen.model == null:
		return
	screen._test_emit_only = true
	var keyboard := PlayerRoster.Device.keyboard()
	var pad := PlayerRoster.Device.gamepad(0, "native-guid", "Native Pad")
	screen.attach_test_device(keyboard)
	screen.attach_test_device(pad)
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER]))
	screen.submit_test_frame(keyboard.id(), frame())
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_A))
	screen.submit_test_frame(pad.id(), frame())
	await process_frame
	var roster: PlayerRoster = screen.model.router.roster()
	check(roster.host_slot() == 0 and roster.slot_index_for_device(pad) == 1, "native-input lobby: keyboard host and pad guest")
	# Controls: the same events reach plain buttons. In this engine build
	# ui_accept has no pad button, but the D-pad drives ui_up/down/left/right.
	var presses := [0]
	var probe := Button.new()
	probe.text = "Probe"
	probe.position = Vector2(24.0, screen.get_viewport_rect().size.y - 120.0)
	probe.size = Vector2(160.0, 40.0)
	probe.pressed.connect(func() -> void: presses[0] += 1)
	# Outside the lobby, whose guard covers every control inside it.
	root.add_child(probe)
	var below := Button.new()
	below.text = "Below"
	below.position = Vector2(24.0, screen.get_viewport_rect().size.y - 64.0)
	below.size = Vector2(160.0, 40.0)
	root.add_child(below)
	probe.focus_neighbor_bottom = probe.get_path_to(below)
	await process_frame
	_click(probe)
	probe.grab_focus()
	_key(KEY_ENTER)
	check(presses[0] == 2, "control: a mouse click and Enter press a plain button (%d of 2)" % presses[0])
	_pad_button(JOY_BUTTON_DPAD_DOWN)
	check(root.gui_get_focus_owner() == below, "control: pad D-pad down moves native focus between plain buttons")
	below.release_focus()
	probe.queue_free()
	below.queue_free()
	await process_frame

	# Mouse clicks on another seat's, or any seat's, controls do nothing.
	_click(_find_action({"kind": "settings_toggle", "slot": 1}))
	_click(_find_action({"kind": "settings_toggle", "slot": 0}))
	await process_frame
	check(_find_action({"kind": "setting", "field": "stability_assist", "slot": 1}) == null and _find_action({"kind": "setting", "field": "stability_assist", "slot": 0}) == null,
		"mouse clicks open no seat's settings")
	_click(_find_action({"kind": "ready", "slot": 1}))
	await process_frame
	check(not roster.is_ready(1), "mouse click cannot ready the guest")
	var guest_car := _find_action({"kind": "car", "slot": 1}) as OptionButton
	var car_before: String = screen.model.selected_car(1)
	_click(guest_car)
	var car_list_opened := guest_car != null and guest_car.get_popup().visible
	await process_frame
	check(guest_car != null and not car_list_opened and screen.model.selected_car(1) == car_before, "mouse click cannot open the guest's car list")
	_close_lists()

	# Native GUI actions from a keyboard or pad on the focused seat control.
	var guest_ready := _find_action({"kind": "ready", "slot": 1})
	var ready_before := roster.is_ready(1)
	guest_ready.grab_focus()
	_key(KEY_ENTER)
	_pad_button(JOY_BUTTON_A)
	await process_frame
	check(roster.is_ready(1) == ready_before, "native Enter or pad A on the focused guest Ready does nothing")
	guest_car = _find_action({"kind": "car", "slot": 1}) as OptionButton
	guest_car.grab_focus()
	_key(KEY_ENTER)
	_key(KEY_RIGHT)
	await process_frame
	check(not guest_car.get_popup().visible and screen.model.selected_car(1) == car_before, "native Enter or Right cannot change the guest's car")
	_close_lists()
	check(_walk(pad, frame(1 << JOY_BUTTON_DPAD_DOWN), {"kind": "settings_toggle", "slot": 1}), "guest pad reaches its toggle by lobby frames")
	# Open it unless a leaked click above already did, so the checks below run.
	if _find_action({"kind": "setting", "field": "stability_assist", "slot": 1}) == null:
		screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_A))
		screen.submit_test_frame(pad.id(), frame())
		await process_frame
	var stability := _find_action({"kind": "setting", "field": "stability_assist", "slot": 1}) as OptionButton
	check(stability != null, "guest settings are open for the native checks")
	if stability == null:
		current_scene = null
		screen.queue_free()
		await process_frame
		return
	stability.grab_focus()
	_key(KEY_ENTER)
	_key(KEY_RIGHT)
	_pad_button(JOY_BUTTON_DPAD_RIGHT)
	_pad_button(JOY_BUTTON_A)
	await process_frame
	check(not stability.get_popup().visible and roster.slot_settings(1).stability_assist == PlayerRoster.STABILITY_STANDARD,
		"native Enter, Right, D-pad or A cannot change a focused seat setting")
	_close_lists()
	stability.grab_focus()
	_key(KEY_DOWN)
	_pad_button(JOY_BUTTON_DPAD_DOWN)
	_key(KEY_TAB)
	check(root.gui_get_focus_owner() == stability, "native Down, D-pad down and Tab focus moves are consumed on a seat control")
	_click(stability)
	var list_opened := stability.get_popup().visible
	await process_frame
	check(not list_opened and roster.slot_settings(1).stability_assist == PlayerRoster.STABILITY_STANDARD, "mouse click cannot open or change a seat setting")
	_close_lists()
	stability.grab_focus()
	# The owning pad still changes it through its lobby frames.
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_DPAD_RIGHT))
	screen.submit_test_frame(pad.id(), frame())
	check(roster.slot_settings(1).stability_assist == PlayerRoster.STABILITY_STRONG, "the owning pad still changes its setting by lobby frames")
	current_scene = null
	screen.queue_free()
	await process_frame


## Host-only controls (course, Exhibition, Local Cup, cup, garage, transfer
## hosting, Confirm lineup, Back). The mouse and native GUI actions from any
## device, and a guest's lobby frames, cannot operate them or take hosting.
## The host keyboard still can, driven end to end by real key events through
## Input and the lobby's own polling; the pad, with no hardware, uses frames.
func _host_controls_ownership() -> void:
	FlowScene.profile_snapshot = ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
	FlowScene.has_valid_profile = false
	var screen := LOBBY.instantiate() as LocalLobbyScreen
	root.add_child(screen)
	current_scene = screen
	await process_frame
	check(screen.model != null, "host-control lobby loads")
	if screen.model == null:
		return
	screen._test_emit_only = true
	check(screen._back_button.mouse_filter == Control.MOUSE_FILTER_STOP, "with nobody joined anyone may click Back")
	var keyboard := PlayerRoster.Device.keyboard()
	var pad := PlayerRoster.Device.gamepad(0, "host-guid", "Host Pad")
	screen.attach_test_device(keyboard)
	screen.attach_test_device(pad)
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER]))
	screen.submit_test_frame(keyboard.id(), frame())
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_A))
	screen.submit_test_frame(pad.id(), frame())
	await process_frame
	var roster: PlayerRoster = screen.model.router.roster()
	check(roster.host_slot() == 0 and roster.slot_index_for_device(pad) == 1, "host-control lobby: keyboard host, pad guest")
	check(screen._back_button.mouse_filter == Control.MOUSE_FILTER_IGNORE, "once a seat joins, Back ignores the mouse")
	screen.model.set_ready(0, true)
	screen.model.set_ready(1, true)
	screen._refresh()
	check(not screen._start_button.disabled, "Confirm lineup is enabled for the guard checks")
	# A leaked Confirm press must not leave the lobby; the counters still see it.
	screen._race_pending = true
	var host_only: Array[BaseButton] = [screen._course_option, screen._exhibition_button, screen._cup_button, screen._cup_option,
		screen._transfer_option, screen._start_button]
	var hits := {}
	for control: BaseButton in host_only + [screen._garage_option, screen._back_button]:
		var counter := [0]
		hits[control] = counter
		control.pressed.connect(func() -> void: counter[0] += 1)
		if control is OptionButton:
			(control as OptionButton).item_selected.connect(func(_index: int) -> void: counter[0] += 1)
	var cup_mode: bool = screen._cup_mode

	for control: BaseButton in host_only:
		_click(control)
		var opened := control is OptionButton and (control as OptionButton).get_popup().visible
		check(not opened and hits[control][0] == 0, "mouse cannot operate host-only %s" % control.text)
		_close_lists()
	for control: BaseButton in host_only:
		control.grab_focus()
		for key: Key in [KEY_ENTER, KEY_SPACE, KEY_RIGHT]:
			_key(key)
		_pad_button(JOY_BUTTON_DPAD_RIGHT)
		_pad_button(JOY_BUTTON_Y)
		var opened := control is OptionButton and (control as OptionButton).get_popup().visible
		# Focus moves last, so a leak cannot press whatever focus reaches.
		_key(KEY_DOWN)
		_key(KEY_TAB)
		_pad_button(JOY_BUTTON_DPAD_DOWN)
		check(not opened and hits[control][0] == 0 and root.gui_get_focus_owner() == control,
			"native keys and pad actions cannot operate or leave host-only %s" % control.text)
		_close_lists()
	await process_frame
	check(roster.host_slot() == 0 and screen._cup_mode == cup_mode, "no mouse or native action changed hosting or the mode")

	# The guest pad's own lobby frames: refused on host-only controls.
	screen._transfer_option.grab_focus()
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_DPAD_RIGHT))
	screen.submit_test_frame(pad.id(), frame())
	screen._cup_button.grab_focus()
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_A))
	screen.submit_test_frame(pad.id(), frame())
	check(roster.host_slot() == 0 and screen._cup_mode == cup_mode and hits[screen._transfer_option][0] == 0 and hits[screen._cup_button][0] == 0,
		"guest pad frames cannot take hosting or change the mode")
	var reached_host_only := false
	for _step in 12:
		screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_DPAD_DOWN))
		screen.submit_test_frame(pad.id(), frame())
		reached_host_only = reached_host_only or root.gui_get_focus_owner() in host_only
	check(not reached_host_only, "guest pad navigation never lands on a host-only control")

	# The host keyboard, end to end through Input: Right on the focused
	# transfer option hands hosting to the pad seat.
	screen._test_emit_only = false
	screen._transfer_option.grab_focus()
	await _real_key(KEY_RIGHT)
	check(roster.host_slot() == 1, "the host keyboard's real Right key transfers hosting (host now slot %d)" % (roster.host_slot() + 1))
	# Now a guest, the same keyboard cannot take hosting back or change the mode.
	screen._transfer_option.grab_focus()
	await _real_key(KEY_LEFT)
	await _real_key(KEY_RIGHT)
	screen._cup_button.grab_focus()
	await _real_key(KEY_ENTER)
	check(roster.host_slot() == 1 and screen._cup_mode == cup_mode, "the keyboard, now a guest, cannot take hosting back or change the mode")
	screen._test_emit_only = true
	# The new host pad still operates host-only controls by its frames.
	screen._cup_button.grab_focus()
	screen.submit_test_frame(pad.id(), frame(1 << JOY_BUTTON_A))
	screen.submit_test_frame(pad.id(), frame())
	check(screen._cup_mode, "the new host pad switches to Local Cup")
	await process_frame
	check(screen._garage_option.is_visible_in_tree(), "garage choice shown in Local Cup mode")
	var garage_mode: String = screen._cup_garage_mode
	_click(screen._garage_option)
	var garage_opened := screen._garage_option.get_popup().visible
	_close_lists()
	screen._garage_option.grab_focus()
	_key(KEY_ENTER)
	_key(KEY_RIGHT)
	screen._test_emit_only = false
	await _real_key(KEY_RIGHT)
	screen._test_emit_only = true
	check(not garage_opened and not screen._garage_option.get_popup().visible and screen._cup_garage_mode == garage_mode and hits[screen._garage_option][0] == 0,
		"mouse, native keys and the guest keyboard cannot change the garage choice")
	_close_lists()

	# Back last: a leak would leave the lobby.
	_click(screen._back_button)
	screen._back_button.grab_focus()
	_key(KEY_ENTER)
	_key(KEY_SPACE)
	screen.submit_test_frame(keyboard.id(), frame(0, [KEY_ENTER]))
	screen.submit_test_frame(keyboard.id(), frame())
	check(hits[screen._back_button][0] == 0, "mouse, native keys and the guest keyboard cannot press Back")
	await process_frame
	if is_instance_valid(screen):
		current_scene = null
		screen.queue_free()
	await process_frame


## A real key press and release through Input, so both the native GUI and the
## lobby's own device polling see it.
func _real_key(p_keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = p_keycode
		event.physical_keycode = p_keycode
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await process_frame
		await process_frame


## Closes any option list a leaked event opened, so each check stands alone
## (only an unguarded tree opens one).
func _close_lists() -> void:
	var lobby := current_scene as LocalLobbyScreen
	if lobby == null:
		return
	for control: Control in lobby._focusables():
		if control is OptionButton:
			(control as OptionButton).get_popup().hide()


func _click(p_control: Control) -> void:
	if p_control == null:
		check(false, "click target exists")
		return
	var at := p_control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	root.push_input(motion, true)
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = at
		click.global_position = at
		root.push_input(click, true)


func _key(p_keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = p_keycode
		event.physical_keycode = p_keycode
		event.pressed = pressed
		root.push_input(event, true)


func _pad_button(p_button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = 0
		event.button_index = p_button
		event.pressed = pressed
		root.push_input(event, true)


func _find_action(p_meta: Dictionary) -> Control:
	for control: Control in (current_scene as LocalLobbyScreen)._focusables():
		if control.get_meta("lobby_action", {}) == p_meta:
			return control
	return null


func _walk(p_device: PlayerRoster.Device, p_press: Dictionary, p_target: Dictionary) -> bool:
	var screen := current_scene as LocalLobbyScreen
	for _step in 16:
		screen.submit_test_frame(p_device.id(), p_press)
		screen.submit_test_frame(p_device.id(), frame())
		var focus := root.gui_get_focus_owner()
		if focus != null and focus.get_meta("lobby_action", {}) == p_target:
			return true
	return false


func _inside_horizontally(p_node: Node, p_width: float) -> bool:
	var inside := true
	for child in p_node.get_children():
		if child is Control and child.is_visible_in_tree():
			var rect: Rect2 = child.get_global_rect()
			if rect.position.x < -1.0 or rect.end.x > p_width + 1.0:
				inside = false
		inside = _inside_horizontally(child, p_width) and inside
	return inside
