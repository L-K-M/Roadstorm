extends SceneTree
## ci-timeout: 900
## Local race controls on the real eight-car grid, through the router frame
## seam (`advance_fixed_tick(null, samples)`) for both seats and
## `Input.parse_input_event` for the keyboard host's menu keys. Design
## defaults (docs/GAME_DESIGN.md:9): pad X / keyboard C change only that
## seat's camera, RB / Shift hold only that seat's rear view, and a
## one-second Y / R hold resets only that seat's car, never another seat or an
## AI car, and never ahead. A hold carried through the countdown times from
## GO, as in a solo race. Any seat pauses with Start / Escape; the host
## resumes with its own pause key, and a pause cancels a hold in progress.
## A pause key still held after the resume (after a guest's pause or a focus
## loss) does not pause again until it is released and pressed.
## Run with: godot --headless --path <checkout> --script tests/input/test_race_controls_local.gd
##
## Only APIs that exist on debfeaa are used, so the unmodified tree fails on
## behaviour rather than on a parse error.

const RACE := preload("res://scenes/race.tscn")
const HOLD_TICKS := 60
const PAST_GO_TICKS := 200
const DRIVE_TICKS := 120
## The guest starts its hold this many ticks after the host.
const GUEST_DELAY_TICKS := 30
const PAD_THROTTLE := 0.8
const AUDIO_SETTLE_S := 0.5
## Ticks a pause key stays held after the resume it caused.
const HELD_TICKS := 10
const HOST := 0
const GUEST := 2

var checks := 0
var failures: Array[String] = []
var world: RaceWorld
var host_id := ""
var guest_id := ""


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	if await _start() and _countdown_hold():
		_cameras_and_rear_view()
		_per_seat_reset()
		_pause_and_hold()
		_resume_while_held()
	key(KEY_ESCAPE, false)
	await _close()
	if await _start(true):
		_pad_host_resume_while_held()
	await _close()
	await create_timer(AUDIO_SETTLE_S).timeout
	print("RACE_CONTROLS_LOCAL_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func player(slot: int, device: PlayerRoster.Device, car_revision: String) -> Dictionary:
	var kind := "keyboard" if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad"
	return {
		"slot": slot, "device_id": device.id(), "device_kind": kind,
		"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
		"car_id": "car.sparrow", "car_revision": car_revision, "ready": true,
		"settings": PlayerRoster.SlotSettings.new().to_dictionary(),
		"binding_preset": BindingPreset.for_device(device.kind).to_dictionary(),
		"control_preference": {"mapping_id": device.default_mapping_id(), "deadzone": 0.15},
	}


func _close() -> void:
	current_scene = null
	if is_instance_valid(world):
		world.queue_free()
	await process_frame


## The keyboard host in slot 0 and a pad guest in slot 2, or the reverse.
func _start(p_pad_host := false) -> bool:
	FlowScene.profile_snapshot = {}
	var course_revision := ""
	for entry: Dictionary in CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")["entries"]:
		if entry["course_id"] == "course.riviera_run":
			course_revision = entry["revision"]
	var car_revision := ""
	for entry: Dictionary in CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")["entries"]:
		if entry["car_id"] == "car.sparrow":
			car_revision = entry["revision"]
	var pad := PlayerRoster.Device.gamepad(1, "controls-guid", "Controls Pad")
	var keyboard := PlayerRoster.Device.keyboard()
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run", "course_revision": course_revision,
		"host_slot": HOST, "players": [player(HOST, pad if p_pad_host else keyboard, car_revision),
			player(GUEST, keyboard if p_pad_host else pad, car_revision)],
		"stock_loaners": true, "career_rewards": false,
	})
	check(checked.ok, "local lineup validates: " + checked.message)
	if not checked.ok:
		return false
	world = RACE.instantiate() as RaceWorld
	world.local_config = checked.config
	root.add_child(world)
	current_scene = world
	await process_frame
	await process_frame
	check(world._initialized, "local race initializes: " + world.setup_error)
	if not world._initialized:
		return false
	world.set_physics_process(false)
	# As in the local exhibition lab: the headless window starts the shared
	# race paused, and the host resumes it.
	if world.paused:
		world.toggle_pause()
	host_id = world._participant_for_slot[HOST]
	guest_id = world._participant_for_slot[GUEST]
	return true


## The guest holds Y from early in the countdown. A reset cannot apply before
## GO, so the hold times from GO and resets exactly one second after it.
func _countdown_hold() -> bool:
	# The resume asks every seat for neutral input first.
	tick()
	var before: int = world.simulation.cars[guest_id].recovery_count
	var running := 0
	var reset_at := -1
	for _tick in PAST_GO_TICKS + HOLD_TICKS:
		var racing := world.simulation.state.phase == RaceState.Phase.RUNNING
		tick({}, pad_frame([JOY_BUTTON_Y]))
		if not racing:
			continue
		running += 1
		if reset_at == -1 and world.simulation.cars[guest_id].recovery_count > before:
			reset_at = running
		if running == HOLD_TICKS:
			break
	check(world.simulation.state.phase == RaceState.Phase.RUNNING and world.last_step_error.is_empty(), "local race reaches GO: " + world.last_step_error)
	check(reset_at == HOLD_TICKS, "a hold carried through GO resets one second after GO (running tick %d)" % reset_at)
	check(world.simulation.cars[guest_id].recovery_count == before + 1, "the countdown hold resets once")
	tick()
	return world.simulation.state.phase == RaceState.Phase.RUNNING


func keyboard_frame(keys: Array = []) -> Dictionary:
	var value := InputRouter.neutral_frame()
	value["keys"] = keys
	return value


func pad_frame(buttons: Array = [], throttle := 0.0) -> Dictionary:
	var value := InputRouter.neutral_frame()
	var bits := 0
	for button: int in buttons:
		bits |= 1 << button
	value["buttons"] = bits
	value["throttle"] = throttle
	return value


func tick(host_frame: Dictionary = {}, guest_frame: Dictionary = {}) -> void:
	world.advance_fixed_tick(null, {
		HOST: host_frame if not host_frame.is_empty() else keyboard_frame(),
		GUEST: guest_frame if not guest_frame.is_empty() else pad_frame(),
	})


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tap(code: Key) -> void:
	key(code, true)
	key(code, false)


func recoveries() -> Dictionary:
	var counts := {}
	for id: String in world.simulation.cars:
		counts[id] = world.simulation.cars[id].recovery_count
	return counts


func others(counts: Dictionary, excluded: Array) -> Dictionary:
	var kept := counts.duplicate()
	for id: String in excluded:
		kept.erase(id)
	return kept


func _cameras_and_rear_view() -> void:
	var host_mode := world._local_camera(HOST).get_mode()
	var guest_mode := world._local_camera(GUEST).get_mode()
	tick({}, pad_frame([JOY_BUTTON_X]))
	tick()
	check(world._local_camera(GUEST).get_mode() != guest_mode, "pad X changes the guest's camera")
	check(world._local_camera(HOST).get_mode() == host_mode, "pad X leaves the host's camera")
	guest_mode = world._local_camera(GUEST).get_mode()
	tick(keyboard_frame([KEY_C]))
	tick()
	check(world._local_camera(HOST).get_mode() != host_mode, "C changes the host's camera")
	check(world._local_camera(GUEST).get_mode() == guest_mode, "C leaves the guest's camera")
	tick({}, pad_frame([JOY_BUTTON_Y]))
	tick()
	check(world._local_camera(GUEST).get_mode() == guest_mode, "pad Y is not a camera button")

	tick({}, pad_frame([JOY_BUTTON_RIGHT_SHOULDER]))
	check(world._local_camera(GUEST).is_rear_held() and not world._local_camera(HOST).is_rear_held(), "RB holds only the guest's rear view")
	tick(keyboard_frame([KEY_SHIFT]))
	check(world._local_camera(HOST).is_rear_held() and not world._local_camera(GUEST).is_rear_held(), "Shift holds only the host's rear view")
	tick()
	check(not world._local_camera(HOST).is_rear_held() and not world._local_camera(GUEST).is_rear_held(), "releasing ends both rear views")


func _per_seat_reset() -> void:
	for _tick in DRIVE_TICKS:
		tick(keyboard_frame([KEY_W]), pad_frame([], PAD_THROTTLE))
	var before := recoveries()
	var host_ok := true
	var guest_ok := true
	var host_behind := false
	var guest_behind := false
	var moving := false
	var ticks := HOLD_TICKS + GUEST_DELAY_TICKS
	for step in range(1, ticks + 1):
		var host_keys: Array = [KEY_W, KEY_R] if step <= HOLD_TICKS else [KEY_W]
		var guest_buttons: Array = [JOY_BUTTON_Y] if step > GUEST_DELAY_TICKS else []
		var host_pre: float = world.simulation.cars[host_id].distance_m
		var guest_pre: float = world.simulation.cars[guest_id].distance_m
		if step == HOLD_TICKS:
			moving = world.simulation.cars[host_id].car.speed_m_s() > 1.0
		tick(keyboard_frame(host_keys), pad_frame(guest_buttons, PAD_THROTTLE))
		if step == HOLD_TICKS:
			host_behind = world.simulation.cars[host_id].distance_m <= host_pre
		if step == ticks:
			guest_behind = world.simulation.cars[guest_id].distance_m <= guest_pre
		var now := recoveries()
		var host_expected: int = before[host_id] + (1 if step >= HOLD_TICKS else 0)
		var guest_expected: int = before[guest_id] + (1 if step >= ticks else 0)
		host_ok = host_ok and now[host_id] == host_expected
		guest_ok = guest_ok and now[guest_id] == guest_expected
	check(host_ok, "the host's R resets its car exactly when held for one second")
	check(guest_ok, "the guest's Y resets its car exactly when held for one second, on its own clock")
	check(moving and host_behind, "the host reset of a moving car is never ahead")
	check(guest_behind, "the guest reset is never ahead")
	check(others(recoveries(), [host_id, guest_id]) == others(before, [host_id, guest_id]), "no AI car resets with the seats")
	check(world.simulation.state.participant(host_id).status == RaceState.ParticipantStatus.ACTIVE \
		and world.simulation.state.participant(guest_id).status == RaceState.ParticipantStatus.ACTIVE, "both reset seats keep racing")
	for _tick in HOLD_TICKS:
		tick({}, pad_frame([JOY_BUTTON_Y]))
	check(recoveries()[guest_id] == before[guest_id] + 1, "holding on does not repeat the guest reset")


func _pause_and_hold() -> void:
	tick()
	var before := recoveries()
	# Any seat pauses; the keyboard host resumes with Escape.
	tick({}, pad_frame([JOY_BUTTON_START]))
	check(world.paused, "the guest's Start pauses the shared race")
	tap(KEY_ESCAPE)
	check(not world.paused and not bool(world.ownership_report()["abandon_confirm_open"]), "the host's Escape resumes without the leave confirm")
	tick()
	tap(KEY_ESCAPE)
	check(world.paused and not bool(world.ownership_report()["abandon_confirm_open"]), "the host's Escape pauses")
	check(world._flow_button_texts().has("Return to Menu"), "leaving is in the pause menu: %s" % [world._flow_button_texts()])
	tap(KEY_ESCAPE)
	check(not world.paused, "and resumes")

	# A pause cancels a hold in progress.
	for _tick in HOLD_TICKS * 2 / 3:
		tick({}, pad_frame([JOY_BUTTON_Y]))
	tap(KEY_ESCAPE)
	tap(KEY_ESCAPE)
	for _tick in HOLD_TICKS * 2 / 3:
		tick({}, pad_frame([JOY_BUTTON_Y]))
	check(recoveries() == before, "a pause cancels a reset hold in progress")
	tick()
	for _tick in HOLD_TICKS:
		tick({}, pad_frame([JOY_BUTTON_Y]))
	check(recoveries()[guest_id] == before[guest_id] + 1, "a fresh hold after the pause resets")


## A pause key held across the resume it caused must not pause again: the
## race re-arms every seat on fresh neutral input after a pause. Covers a
## guest's pause (guest Start and host Escape both held) and a focus loss.
func _resume_while_held() -> void:
	tick()
	tick({}, pad_frame([JOY_BUTTON_START]))
	check(world.paused, "a guest's Start pauses")
	key(KEY_ESCAPE, true)
	check(not world.paused, "the host's Escape resumes the guest's pause")
	for _tick in HELD_TICKS:
		tick(keyboard_frame([KEY_ESCAPE]), pad_frame([JOY_BUTTON_START]))
	check(not world.paused, "Escape and Start held after the resume do not pause again")
	key(KEY_ESCAPE, false)
	tick()
	# Control: the frame path does see a fresh press once the key is released.
	tick(keyboard_frame([KEY_ESCAPE]))
	check(world.paused, "a fresh Escape press in the host's frame pauses")
	tap(KEY_ESCAPE)
	check(not world.paused, "and the host's Escape resumes")
	tick()

	world.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(world.paused, "a focus loss pauses")
	world.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	key(KEY_ESCAPE, true)
	check(not world.paused, "the host's Escape resumes after focus returns")
	for _tick in HELD_TICKS:
		tick(keyboard_frame([KEY_ESCAPE]))
	check(not world.paused, "Escape held after that resume does not pause again")
	key(KEY_ESCAPE, false)
	tick()
	check(not world.paused and world.last_step_error.is_empty(), "the race keeps running: " + world.last_step_error)


## A pad host's Start held across its resume does not pause again either.
## The resume is `toggle_pause()`, which the host's Start event calls: a
## synthetic pad event has no device GUID to match the seat's fingerprint.
func _pad_host_resume_while_held() -> void:
	tick()
	for _tick in PAST_GO_TICKS:
		tick()
	check(world.simulation.state.phase == RaceState.Phase.RUNNING, "the pad-host race reaches GO")
	tick({}, keyboard_frame([KEY_ESCAPE]))
	check(world.paused, "the keyboard guest's Escape pauses")
	world.toggle_pause()
	check(not world.paused, "the pad host resumes")
	for _tick in HELD_TICKS:
		tick(pad_frame([JOY_BUTTON_START]), keyboard_frame([KEY_ESCAPE]))
	check(not world.paused, "Start and Escape held after the pad host's resume do not pause again")
	tick()
	tick(pad_frame([JOY_BUTTON_START]))
	check(world.paused, "a fresh Start press in the pad host's frame pauses")
