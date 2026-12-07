extends SceneTree
## ci-timeout: 120
## Real keyboard input in an empty local lobby, where Back has focus. Keys go
## through `Input.parse_input_event`, so the native GUI and the lobby's own
## device polling both see them, as in the game; no synthetic lobby frames.
## Enter or Space must never leave the lobby while nobody has joined, a held
## Enter joins the keyboard as host (the help says "Join with A or Enter"),
## the host leaves its seat with Escape and the lobby with Enter on Back, and
## the mouse can still click Back while nobody has joined.
## Run with: godot --headless --path <checkout> --script tests/presentation/test_lobby_keyboard_join.gd
##
## Only APIs that predate seat assists are used, so older trees fail on
## behaviour rather than on a parse error.

const LOBBY := preload("res://scenes/lobby.tscn")
## Frames a held key stays down; the lobby polls devices once per frame.
const HOLD_FRAMES := 4
const SETTLE_FRAMES := 3

var checks := 0
var failures: Array[String] = []
## Outcomes recorded without a pass/fail expectation.
var observations: Array[String] = []
var _root_children: Array[Node] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	await _held_key(KEY_ENTER)
	await _held_key(KEY_SPACE)
	await _same_frame_tap(KEY_ENTER)
	await _same_frame_tap(KEY_SPACE)
	await _host_leaves_seat_then_lobby()
	await _mouse_back_while_empty()
	print("LOBBY_KEYBOARD_JOIN_OBSERVATIONS ", JSON.stringify(observations))
	print("LOBBY_KEYBOARD_JOIN_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


## A fresh lobby scene with nobody joined. Its own `_process` polls the real
## keyboard, as in the game. The profile is reset each time because a main
## menu opened by an earlier Back loads the saved profile into FlowScene.
func _open() -> LocalLobbyScreen:
	FlowScene.profile_snapshot = ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
	FlowScene.has_valid_profile = false
	_root_children = root.get_children()
	var screen := LOBBY.instantiate() as LocalLobbyScreen
	root.add_child(screen)
	current_scene = screen
	await process_frame
	await process_frame
	return screen


## Frees everything `_open` and the scenario added under the root: the lobby,
## or the main menu if Back fired, so the next scenario starts clean.
func _close() -> void:
	current_scene = null
	for child in root.get_children():
		if child not in _root_children:
			child.queue_free()
	await process_frame
	await process_frame


## Variant parameters: the lobby may already be freed by a scene change.
func _in_lobby(p_screen: Variant) -> bool:
	return is_instance_valid(p_screen) and (p_screen as Node).is_inside_tree() and current_scene == p_screen


func _count_back(p_screen: LocalLobbyScreen) -> Array:
	var presses := [0]
	p_screen._back_button.pressed.connect(func() -> void: presses[0] += 1)
	return presses


func _key(p_keycode: Key, p_pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = p_keycode
	event.physical_keycode = p_keycode
	event.pressed = p_pressed
	Input.parse_input_event(event)


## Press, hold for HOLD_FRAMES polled frames, release.
func _hold(p_keycode: Key) -> void:
	_key(p_keycode, true)
	Input.flush_buffered_events()
	for _frame in HOLD_FRAMES:
		await process_frame
	_key(p_keycode, false)
	Input.flush_buffered_events()
	for _frame in SETTLE_FRAMES:
		await process_frame


func _players(p_screen: Variant) -> int:
	if not is_instance_valid(p_screen) or (p_screen as LocalLobbyScreen).model == null:
		return -1
	return (p_screen as LocalLobbyScreen).model.router.roster().player_count()


func _keyboard_hosts(p_screen: Variant) -> bool:
	if _players(p_screen) != 1:
		return false
	var roster: PlayerRoster = (p_screen as LocalLobbyScreen).model.router.roster()
	var device: PlayerRoster.Device = roster.device_at(roster.host_slot())
	return device != null and device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD


## (a) Enter and (b) Space, held for several frames on the focused Back of an
## empty lobby.
func _held_key(p_keycode: Key) -> void:
	var name := OS.get_keycode_string(p_keycode)
	var screen := await _open()
	check(screen.model != null and _players(screen) == 0, "%s: lobby opens empty" % name)
	check(root.gui_get_focus_owner() == screen._back_button, "%s: Back has focus in the empty lobby" % name)
	var backs := _count_back(screen)
	_key(p_keycode, true)
	Input.flush_buffered_events()
	for _frame in HOLD_FRAMES:
		await process_frame
	var joined_while_held := _keyboard_hosts(screen)
	_key(p_keycode, false)
	Input.flush_buffered_events()
	for _frame in SETTLE_FRAMES:
		await process_frame
	var stayed := _in_lobby(screen)
	check(backs[0] == 0 and stayed, "%s held and released in an empty lobby does not press Back (presses %d, still in lobby %s)" % [name, backs[0], stayed])
	if p_keycode == KEY_ENTER:
		check(joined_while_held and stayed and _keyboard_hosts(screen), "held Enter joins the keyboard as host")
	else:
		# Space is not the join key; it must simply do nothing here.
		check(stayed and _players(screen) == 0, "held Space neither joins nor leaves")
	observations.append("%s held: joined=%s backs=%d in_lobby=%s" % [name, joined_while_held, backs[0], stayed])
	await _close()


## (c) Press and release delivered in the same frame: the poll never sees the
## key down. Must not leave the lobby; whether it joins is recorded.
func _same_frame_tap(p_keycode: Key) -> void:
	var name := OS.get_keycode_string(p_keycode)
	var screen := await _open()
	var backs := _count_back(screen)
	_key(p_keycode, true)
	_key(p_keycode, false)
	Input.flush_buffered_events()
	for _frame in SETTLE_FRAMES:
		await process_frame
	var stayed := _in_lobby(screen)
	check(backs[0] == 0 and stayed, "%s tapped within one frame in an empty lobby does not press Back (presses %d, still in lobby %s)" % [name, backs[0], stayed])
	observations.append("%s same-frame tap: joined=%s backs=%d in_lobby=%s" % [name, _keyboard_hosts(screen), backs[0], stayed])
	await _close()


## The keyboard-only way out: join, Escape leaves the seat, rejoin, then Enter
## on the focused Back as host leaves the lobby through the polled path.
func _host_leaves_seat_then_lobby() -> void:
	var screen := await _open()
	var backs := _count_back(screen)
	await _hold(KEY_ENTER)
	check(_keyboard_hosts(screen) and _in_lobby(screen), "keyboard joins as host before leaving")
	await _hold(KEY_ESCAPE)
	check(_in_lobby(screen) and _players(screen) == 0 and backs[0] == 0, "Escape while joined leaves the seat, not the lobby")
	await _hold(KEY_ENTER)
	check(_keyboard_hosts(screen) and _in_lobby(screen) and backs[0] == 0, "keyboard rejoins as host without pressing Back")
	check(_in_lobby(screen) and root.gui_get_focus_owner() == screen._back_button, "Back has focus after the join")
	await _hold(KEY_ENTER)
	check(backs[0] == 1 and not _in_lobby(screen), "the keyboard host leaves the lobby with Enter on Back (presses %d)" % backs[0])
	await _close()


## The mouse still clicks Back while nobody has joined.
func _mouse_back_while_empty() -> void:
	var screen := await _open()
	var backs := _count_back(screen)
	var at := screen._back_button.get_global_rect().get_center()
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
	for _frame in SETTLE_FRAMES:
		await process_frame
	check(backs[0] == 1 and not _in_lobby(screen), "the mouse clicks Back in an empty lobby (presses %d)" % backs[0])
	await _close()
