extends Node
## Exercise local setup through dispatched events, then drive actual shared
## races. Synthetic pad numbers need not be consecutive or start at zero.

var _failures := 0


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", label)


func _key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		key.keycode = code
		key.pressed = down
		get_viewport().push_input(key, true)


func _pad(device: int, button: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = device
		event.button_index = button
		event.pressed = down
		get_viewport().push_input(event, true)


func run(_args: PackedStringArray) -> int:
	var menu := FrontEnd.new()
	add_child(menu)
	await get_tree().process_frame
	_key(KEY_ENTER)
	_key(KEY_DOWN)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	await get_tree().process_frame
	_check(menu.page == FrontEnd.Page.LOCAL, "SPLIT SCREEN opens from main menu")
	var lobby := menu._lobby
	var grid := lobby.grid
	_key(KEY_SPACE)
	_check(grid.seats.size() == 1 and menu.page == FrontEnd.Page.LOCAL, "one driver cannot start")
	_key(KEY_F)
	_key(KEY_F)
	_pad(5, JOY_BUTTON_A)
	_pad(1, JOY_BUTTON_A)
	_pad(6, JOY_BUTTON_A)
	_check(grid.seats.size() == 4 and grid.index_of(6) < 0, "four unique inputs")
	if grid.seats.size() != 4:
		menu.free()
		return _failures + 1
	_pad(6, JOY_BUTTON_B)
	_check(menu.page == FrontEnd.Page.LOCAL, "an unjoined pad cannot dismiss the lineup")
	_key(KEY_DOWN)
	_key(KEY_E)
	_pad(5, JOY_BUTTON_DPAD_RIGHT)
	_check(grid.seats[0].livery == 1 and grid.seats[1].manual and grid.seats[2].car == "spectre"
		and grid.seats[3].livery == 0, "pick independently")
	_pad(1, JOY_BUTTON_B)
	_pad(5, JOY_BUTTON_START)
	_check(menu.page == FrontEnd.Page.COURSE and grid.seats.size() == 3, "three-player course selection")
	_key(KEY_ESCAPE)
	_check(menu.page == FrontEnd.Page.LOCAL and grid.seats[1].manual, "return without losing choices")
	_key(KEY_SPACE)
	menu._pad_changed(5, false)
	_check(menu.page == FrontEnd.Page.LOCAL and grid.seats.size() == 2, "handle pad loss during course selection")
	menu.free()
	await get_tree().process_frame
	for n in range(2, 5):
		await _race(n)
	await _through_menu()
	return _failures


func _race(n: int) -> void:
	var grid := LocalGrid.new()
	for i in n:
		grid.join(i + 1)
	Game.session = {"mode": "split", "grid": grid, "track": "palm_bay", "laps": 1,
		"difficulty": 1, "opponents": 8 - n if n == 3 else 0}
	var world := RaceWorld.new()
	world.autopilot = true
	world.set_physics_process(false)
	add_child(world)
	await get_tree().process_frame
	var split := world.split
	_check(world.drivers.size() == n and split.views.size() == n, "one camera per player")
	_check((split._board != null) == (n == 3), "spare space belongs to the live map")
	for i in n:
		var view := split.views[i]
		var e := world.drivers[i]
		_check(view.find_world_3d() == world.get_world_3d() and view.get_camera_3d() == e.camera,
			"one world and a dedicated camera")
		_check(e.hud.driver == e and e.hud.get_viewport() == view, "per-driver instruments")
		for j in i:
			_check(not split._panels[i].get_rect().intersects(split._panels[j].get_rect()), "views never overlap")
	var before := world.player.camera.view
	_pad(2, JOY_BUTTON_Y)
	_check(world.drivers[1].camera.view != before and world.player.camera.view == before,
		"view change affects only that driver")
	if n == 4:
		world._menu._pad_changed(1, false)
		_check(get_tree().paused and world._menu._resume.disabled, "stop for missing pad")
		_pad(7, JOY_BUTTON_A)
		_check(world.grid.seats[0].device == 7 and world.player.local_input.device == 7
			and not world._menu._resume.disabled, "replacement pad takes over one driver")
		world._menu.close_pause()
	var first := false
	for tick in 9000:
		world.step_simulation()
		if world.phase == RaceWorld.Phase.FINISHED:
			break
		if not world.finish_order.is_empty():
			first = true
	_check(first and world.phase == RaceWorld.Phase.FINISHED, "race continues beyond first finish")
	for e in world.drivers:
		_check(e.finished and e.finish_time > 0 and e.place == world.finish_order.find(e) + 1, "every player ranked")
	world._menu._show_results()
	await get_tree().process_frame
	await get_tree().process_frame
	for b: Button in world._menu._results.find_children("*", "Button", true, false):
		var rect := b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size)
		_check(get_viewport().get_visible_rect().encloses(rect), "%s fits the results screen %s" % [b.text, rect])
	if n == 4:
		world._menu._pad_changed(2, false)
		_check(world._menu._restart.disabled, "no rematch with a missing pad")
		_pad(9, JOY_BUTTON_A)
		_check(not world._menu._restart.disabled and world.grid.seats[1].device == 9
			and world._menu._restart.has_focus(), "recover pad at results and focus rematch")
	world.free()
	await get_tree().process_frame


func _through_menu() -> void:
	# Use real scene changes. On a headless host both players can race on keys.
	var menu := FrontEnd.new()
	Game.show_node(menu)
	await get_tree().process_frame
	await get_tree().process_frame
	_key(KEY_ENTER)
	_key(KEY_DOWN)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_key(KEY_F)
	_key(KEY_SPACE)
	_key(KEY_ENTER)
	await _transition()
	var world := Game._current as RaceWorld
	if world == null or world.grid == null:
		_check(false, "enter local race directly from course selection")
		return
	_check(world.drivers.size() == 2 and world.entrants.size() == 2, "no CPU by default")
	world.set_physics_process(false)
	var gas := InputEventKey.new()
	gas.physical_keycode = KEY_W
	gas.keycode = KEY_W
	gas.pressed = true
	Input.parse_input_event(gas)
	Input.flush_buffered_events()
	for tick in 245:
		world.step_simulation()
	gas = gas.duplicate()
	gas.pressed = false
	Input.parse_input_event(gas)
	Input.flush_buffered_events()
	_check(world.player.body.speed < 0.1 and world.drivers[1].body.speed > 1, "only WASD car moves")
	_key(KEY_ESCAPE)
	_check(get_tree().paused, "pause during shared race")
	_key(KEY_DOWN)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	await _transition()
	var restored := Game._current as FrontEnd
	_check(restored != null and restored.page == FrontEnd.Page.LOCAL
		and restored._lobby.grid.seats.size() == 2 and not get_tree().paused, "return to lineup with both seats")
	Game._current.queue_free()
	await get_tree().process_frame


func _transition() -> void:
	for i in 300:
		await get_tree().process_frame
		if not Game._busy:
			return
	_check(false, "screen change timed out")
