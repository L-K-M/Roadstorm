class_name RaceMenu
extends CanvasLayer
## Pause menu and the results board shown after the player finishes.

var world: RaceWorld
var _root: Control
var _pause: Control
var _results: Control
var _board: Control
var _results_shown := false
var _new_record := false
var _missing: Array[int] = []
var _notes: Label
var _resume: Button
var _restart: Button
var _lineup: Button
var _bindings: Control


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.theme = UiKit.theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	UiKit.fit_layer(self, _root)
	_build_pause()
	world.player_finished.connect(_on_player_finished)
	if world.grid != null and not world.autopilot:
		Input.joy_connection_changed.connect(_pad_changed)
		for seat in world.grid.seats:
			if seat.device >= 0 and not Input.get_connected_joypads().has(seat.device):
				_pad_changed(seat.device, false)


func _build_pause() -> void:
	_pause = Control.new()
	_pause.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.visible = false
	_root.add_child(_pause)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.06, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(shade)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	box.position = Vector2(90, -150)
	_pause.add_child(box)
	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 64)
	box.add_child(title)
	var resume := UiKit.button("RESUME")
	var restart := UiKit.button("RESTART RUN" if world is CoastRun else "RESTART RACE")
	_resume = resume
	_restart = restart
	var view := UiKit.button("CHANGE LINEUP" if world.grid != null else "CHANGE VIEW")
	var quit := UiKit.button("QUIT TO MENU")
	for b in [resume, restart, view, quit]:
		box.add_child(b)
	var notes := Label.new()
	notes.text = "CORNER EXIT\n\nTurn and tap Space / B to drift.\nSteer into the bend to tighten your line.\nAt UNWIND, centre the steering\nand accelerate out."
	notes.position = Vector2(630.0, 245.0)
	notes.add_theme_font_size_override("font_size", 26)
	notes.add_theme_constant_override("outline_size", 5)
	_pause.add_child(notes)
	_notes = notes
	if world.grid != null:
		_lineup = view
		_notes.add_theme_font_override("font", UiKit.text_font())
		_notes.add_theme_font_size_override("font_size", 24)
		_bindings = Control.new()
		_bindings.set_anchors_preset(Control.PRESET_FULL_RECT)
		_bindings.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pause.add_child(_bindings)
		_bindings.draw.connect(_draw_local_controls)
		_local_notes()
	UiKit.chain_focus([resume, restart, view, quit])
	resume.pressed.connect(close_pause)
	restart.pressed.connect(func() -> void: world.restart())
	view.pressed.connect(world.change_lineup if world.grid != null else world.cycle_view)
	quit.pressed.connect(func() -> void: world.quit_to_menu())
	_pause.set_meta("first", resume)


func _local_notes() -> void:
	_notes.visible = not _missing.is_empty()
	if _notes.visible:
		_notes.text = "P%d   PAD DISCONNECTED\n\nPress A on a free pad to take over.\nOr choose CHANGE LINEUP." % (_missing[0] + 1)
	_bindings.visible = not _notes.visible
	_bindings.queue_redraw()


func _draw_local_controls() -> void:
	var c := _bindings
	var x := [570, 790, 910, 1030, 1130]
	var titles := ["PLAYER", "DRIFT", "BOOST", "VIEW", "GEARS"]
	UiKit.draw_slant(c, Rect2(508, 218, 704, 70 + world.drivers.size() * 56), UiKit.ASPHALT, 0.09)
	for j in titles.size():
		UiKit.draw_text(c, Vector2(x[j], 260), titles[j], 22, UiKit.INK)
	for i in world.grid.seats.size():
		var seat := world.grid.seats[i]
		var keys := ["B", "A", "Y", "LB/RB"]
		if seat.device == LocalInput.ARROWS:
			keys = ["K", "L", "I", "U/O"]
		elif seat.device == LocalInput.WASD:
			keys = ["SPACE", "F", "C", "Q/E"]
		var y := 314 + i * 56
		UiKit.draw_text(c, Vector2(x[0], y), "P%d  %s" % [i + 1, seat.label()], 24, LocalGrid.COLOURS[i])
		for j in keys.size():
			UiKit.draw_text(c, Vector2(x[j + 1], y), keys[j], 22, UiKit.INK, 0, UiKit.text_font())


func _pad_changed(device: int, connected: bool) -> void:
	var i := world.grid.index_of(device)
	if connected or i == -1 or i in _missing:
		return
	_missing.append(i)
	if _results_shown:
		_restart.disabled = true
		_lineup.grab_focus()
		return
	if world.phase == RaceWorld.Phase.FINISHED:
		return
	if not _pause.visible:
		open_pause()
	_resume.disabled = true
	_restart.disabled = true
	_lineup.grab_focus()
	_local_notes()


func _input(event: InputEvent) -> void:
	if _missing.is_empty() or not (_pause.visible or _results_shown):
		return
	if not event is InputEventJoypadButton or not event.pressed or event.button_index != JOY_BUTTON_A:
		return
	var seat := world.grid.index_of(event.device)
	if seat < 0 or seat in _missing:
		if seat < 0:
			seat = _missing[0]
		_missing.erase(seat)
		world.grid.seats[seat].device = event.device
		world.drivers[seat].local_input = LocalInput.new(event.device)
		_local_notes()
		_resume.disabled = not _missing.is_empty()
		_restart.disabled = _resume.disabled
		if _missing.is_empty():
			var first := _restart if _results_shown else _resume
			first.grab_focus()
		get_viewport().set_input_as_handled()


func open_pause() -> void:
	if _results_shown:
		return
	if _pause.visible:
		close_pause()
		return
	get_tree().paused = true
	_pause.visible = true
	if world.grid != null:
		for e in world.drivers:
			e.hud.hide()
	(_pause.get_meta("first") as Button).grab_focus()


func close_pause() -> void:
	if not _missing.is_empty():
		return
	_pause.visible = false
	if world.grid != null:
		for e in world.drivers:
			e.hud.show()
	get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if _pause.visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		close_pause()
		get_viewport().set_input_as_handled()


func _on_player_finished(_place: int) -> void:
	var p := world.player
	if world is CoastRun:
		_new_record = (world as CoastRun).new_record
	elif world.grid == null and not world.autopilot:
		_new_record = Game.submit_time("race|%s|%s|%d" % [world.track_def.id, p.body.spec.id, world.laps], p.finish_time)
	await get_tree().create_timer(3.2, false).timeout
	_show_results()


func _show_results() -> void:
	if _results_shown:
		return
	_results_shown = true
	if world.grid != null:
		for e in world.drivers:
			e.hud.hide()
	_results = Control.new()
	_results.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_results)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.06, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_results.add_child(shade)
	_board = Control.new()
	_board.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.draw.connect(_draw_board)
	_results.add_child(_board)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 24)
	box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	box.position = Vector2(-539 if world.grid != null else -380, -110)
	_results.add_child(box)
	var retry := UiKit.button("DRIVE AGAIN" if world is CoastRun else "RACE AGAIN", 330.0)
	var menu := UiKit.button("MAIN MENU", 330.0)
	box.add_child(retry)
	var middle := retry
	if world.grid != null:
		middle = UiKit.button("CHANGE LINEUP", 370)
		box.add_child(middle)
		middle.pressed.connect(world.change_lineup)
		retry.focus_neighbor_right = retry.get_path_to(middle)
		middle.focus_neighbor_left = middle.get_path_to(retry)
		_lineup = middle
		_restart = retry
		retry.disabled = not _missing.is_empty()
	box.add_child(menu)
	middle.focus_neighbor_right = middle.get_path_to(menu)
	menu.focus_neighbor_left = menu.get_path_to(middle)
	retry.pressed.connect(func() -> void: world.restart())
	menu.pressed.connect(func() -> void: world.quit_to_menu())
	if retry.disabled:
		middle.grab_focus()
	else:
		retry.grab_focus()


func _process(_delta: float) -> void:
	if _board != null:
		_board.queue_redraw()


func _draw_board() -> void:
	var c := _board
	var size := c.size
	var u := UiKit.draw_scale(size)
	if world is CoastRun:
		_draw_coast_board(c, size, u, world as CoastRun)
		return
	var p := world.finish_order[0] if world.grid != null else world.player
	var cx := size.x * 0.5
	var top := 70.0 * u
	var head := "%d%s PLACE" % [p.place, UiKit.ordinal(p.place)]
	if world.grid != null:
		head = "%s WINS" % p.name
	UiKit.draw_text(c, Vector2(cx, top + 40.0 * u), head, int(64 * u), UiKit.SIGNAL if p.place <= 3 else UiKit.INK, 1)
	var sub := "TIME " + UiKit.format_time(p.finish_time) + "    BEST LAP " + UiKit.format_time(p.best_lap)
	UiKit.draw_text(c, Vector2(cx, top + 76.0 * u), sub, int(24 * u), UiKit.INK, 1)
	if _new_record:
		UiKit.draw_text(c, Vector2(cx, top + 104.0 * u), "NEW COURSE RECORD", int(22 * u), UiKit.SIGNAL, 1)
	if not _missing.is_empty():
		var message := "P%d DISCONNECTED    PRESS A ON A FREE PAD TO REJOIN" % (_missing[0] + 1)
		UiKit.draw_text(c, Vector2(cx, size.y - 148.0 * u), message, int(24 * u), UiKit.SIGNAL, 1)
	var order := world.entrants.duplicate()
	order.sort_custom(func(a: RaceWorld.Entrant, b: RaceWorld.Entrant) -> bool: return a.place < b.place)
	var row_h := 36.0 * u
	var w := 640.0 * u
	var x0 := cx - w * 0.5
	var y := top + 130.0 * u
	var leader_time := 0.0
	for e: RaceWorld.Entrant in order:
		var r := Rect2(Vector2(x0, y), Vector2(w, row_h - 4.0 * u))
		var accent := UiKit.SIGNAL
		if world.grid != null and e.is_player:
			accent = LocalGrid.COLOURS[e.number - 1]
		UiKit.draw_slant(c, r, Color(accent, 0.92) if e.is_player else UiKit.PANEL, 0.18)
		var col := UiKit.ASPHALT if e.is_player else UiKit.INK
		var base := y + row_h * 0.72
		UiKit.draw_text(c, Vector2(x0 + 22.0 * u, base), str(e.place), int(24 * u), col, 0, null, 0 if e.is_player else -1)
		UiKit.draw_text(c, Vector2(x0 + 70.0 * u, base), e.name, int(24 * u), col, 0, null, 0 if e.is_player else -1)
		UiKit.draw_text(c, Vector2(x0 + 230.0 * u, base), e.body.spec.name.to_upper(), int(18 * u), col, 0, UiKit.text_font(), 0 if e.is_player else -1)
		var t := ""
		if e.finished:
			if leader_time <= 0.0:
				leader_time = e.finish_time
				t = UiKit.format_time(e.finish_time)
			else:
				t = "+%.2f" % (e.finish_time - leader_time)
		else:
			t = "RUNNING"
		UiKit.draw_text(c, Vector2(x0 + w - 20.0 * u, base), t, int(22 * u), col, 2, null, 0 if e.is_player else -1)
		y += row_h


## Coast Run results: goal or time up, the total, and each stage driven
## with its time.
func _draw_coast_board(c: Control, size: Vector2, u: float, run: CoastRun) -> void:
	var cx := size.x * 0.5
	var top := 70.0 * u
	var head := "GOAL!" if run.reached_goal else "TIME UP"
	UiKit.draw_text(c, Vector2(cx, top + 40.0 * u), head, int(64 * u), UiKit.SIGNAL if run.reached_goal else UiKit.KERB, 1)
	var km := run.distance() / 1000.0
	var sub := "TOTAL %s    %.1f KM" % [UiKit.format_time(run.player.finish_time), km]
	if Game.settings.get("units", "kmh") == "mph":
		sub = "TOTAL %s    %.1f MI" % [UiKit.format_time(run.player.finish_time), km / 1.60934]
	UiKit.draw_text(c, Vector2(cx, top + 76.0 * u), sub, int(24 * u), UiKit.INK, 1)
	if _new_record:
		UiKit.draw_text(c, Vector2(cx, top + 104.0 * u), "NEW RECORD FOR THIS GOAL", int(22 * u), UiKit.SIGNAL, 1)
	var row_h := 40.0 * u
	var w := 640.0 * u
	var x0 := cx - w * 0.5
	var y := top + 130.0 * u
	for k in run.route.size():
		var lv: int = run.route[k][0]
		var idx: int = run.route[k][1]
		var last := k == run.route.size() - 1
		var r := Rect2(Vector2(x0, y), Vector2(w, row_h - 4.0 * u))
		UiKit.draw_slant(c, r, UiKit.PANEL, 0.18)
		var base := y + row_h * 0.7
		UiKit.draw_text(c, Vector2(x0 + 22.0 * u, base), str(lv + 1), int(24 * u), UiKit.DIM)
		UiKit.draw_text(c, Vector2(x0 + 70.0 * u, base), StageGenerator.stage_name(lv, idx).to_upper(), int(24 * u), UiKit.INK)
		var t := ""
		var col := UiKit.INK
		if k < run.splits.size():
			var start := run.splits[k - 1] if k > 0 else 0.0
			t = UiKit.format_time(run.splits[k] - start)
		elif last:
			t = "TIME UP"
			col = UiKit.KERB
		UiKit.draw_text(c, Vector2(x0 + w - 20.0 * u, base), t, int(22 * u), col, 2)
		y += row_h
