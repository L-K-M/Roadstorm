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
	var view := UiKit.button("CHANGE VIEW")
	var quit := UiKit.button("QUIT TO MENU")
	for b in [resume, restart, view, quit]:
		box.add_child(b)
	var notes := Label.new()
	notes.text = "CORNER EXIT\n\nTurn and tap Space / B to drift.\nSteer into the bend to tighten your line.\nAt UNWIND, centre the steering\nand accelerate out."
	if world.kart != null:
		notes.text += "\n\nKARTING     R / RS" + ("" if world.player.body.manual else " / LB")
		notes.text += "\nBlue crystals give a random item.\nGold gives " + KartItems.title(world.kart.special) + "."
	notes.position = Vector2(605, 156 if world.kart != null else 245)
	notes.add_theme_font_size_override("font_size", 26)
	notes.add_theme_constant_override("outline_size", 5)
	_pause.add_child(notes)
	UiKit.chain_focus([resume, restart, view, quit])
	resume.pressed.connect(close_pause)
	restart.pressed.connect(func() -> void: world.restart())
	view.pressed.connect(world.cycle_view)
	quit.pressed.connect(func() -> void: world.quit_to_menu())
	_pause.set_meta("first", resume)


func open_pause() -> void:
	if _results_shown:
		return
	if _pause.visible:
		close_pause()
		return
	get_tree().paused = true
	_pause.visible = true
	(_pause.get_meta("first") as Button).grab_focus()


func close_pause() -> void:
	_pause.visible = false
	get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if _pause.visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		close_pause()
		get_viewport().set_input_as_handled()


func _on_player_finished(_place: int) -> void:
	var p := world.player
	if world is CoastRun:
		_new_record = (world as CoastRun).new_record
	elif not world.autopilot:
		_new_record = Game.submit_time(Game.record_key(world.track_def.id, p.body.spec.id, world.kart != null, world.laps), p.finish_time)
	await get_tree().create_timer(3.2, false).timeout
	_show_results()


func _show_results() -> void:
	if _results_shown:
		return
	_results_shown = true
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
	box.position = Vector2(-380, -110)
	_results.add_child(box)
	var retry := UiKit.button("DRIVE AGAIN" if world is CoastRun else "RACE AGAIN", 330.0)
	var menu := UiKit.button("MAIN MENU", 330.0)
	box.add_child(retry)
	box.add_child(menu)
	retry.focus_neighbor_right = retry.get_path_to(menu)
	menu.focus_neighbor_left = menu.get_path_to(retry)
	if world.cup != null:
		world.hud.hide()
		retry.text = "NEXT RACE" if not world.cup.track(1).is_empty() else "REPLAY CUP"
		retry.pressed.connect(_next_race)
	else:
		retry.pressed.connect(func() -> void: world.restart())
	menu.pressed.connect(func() -> void: world.quit_to_menu())
	retry.grab_focus()


func _next_race() -> void:
	var next := world.cup.advance(world.standings)
	Game.session.cup = next
	Game.session.track = next.track()
	Game.start_race()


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
	if world.cup != null:
		_draw_standings(c, size, u)
		return
	var p := world.player
	var cx := size.x * 0.5
	var top := 70.0 * u
	var head := "%d%s PLACE" % [p.place, UiKit.ordinal(p.place)]
	if world.kart != null:
		UiKit.draw_text(c, Vector2(cx, top - 24 * u), "KARTING", int(23 * u), KartMesh.CYAN, 1)
	UiKit.draw_text(c, Vector2(cx, top + 40.0 * u), head, int(64 * u), UiKit.SIGNAL if p.place <= 3 else UiKit.INK, 1)
	var sub := "TIME " + UiKit.format_time(p.finish_time) + "    BEST LAP " + UiKit.format_time(p.best_lap)
	UiKit.draw_text(c, Vector2(cx, top + 76.0 * u), sub, int(24 * u), UiKit.INK, 1)
	if _new_record:
		UiKit.draw_text(c, Vector2(cx, top + 104.0 * u), "NEW COURSE RECORD", int(22 * u), UiKit.SIGNAL, 1)
	var order := world.entrants.duplicate()
	order.sort_custom(func(a: RaceWorld.Entrant, b: RaceWorld.Entrant) -> bool: return a.place < b.place)
	var row_h := 36.0 * u
	var w := 640.0 * u
	var x0 := cx - w * 0.5
	var y := top + 130.0 * u
	var leader_time := 0.0
	for e: RaceWorld.Entrant in order:
		var r := Rect2(Vector2(x0, y), Vector2(w, row_h - 4.0 * u))
		UiKit.draw_slant(c, r, Color(UiKit.SIGNAL, 0.92) if e.is_player else UiKit.PANEL, 0.18)
		var col := UiKit.ASPHALT if e.is_player else UiKit.INK
		var base := y + row_h * 0.72
		UiKit.draw_text(c, Vector2(x0 + 22.0 * u, base), str(e.place), int(24 * u), col, 0, null, 0 if e.is_player else -1)
		# A long name goes by its short form, then shrinks, to keep clear of the car.
		var nm := e.name
		if UiKit.text_width(nm, int(24 * u)) > 180.0 * u and e.driver >= 0:
			nm = DriverLibrary.short_name(e.driver).to_upper()
		var ns := int(24 * u)
		while ns > int(18 * u) and UiKit.text_width(nm, ns) > 180.0 * u:
			ns -= 1
		UiKit.draw_text(c, Vector2(x0 + 70.0 * u, base), nm, ns, col, 0, null, 0 if e.is_player else -1)
		UiKit.draw_text(c, Vector2(x0 + 260.0 * u, base), e.body.spec.name.to_upper(), int(18 * u), col, 0, UiKit.text_font(), 0 if e.is_player else -1)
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


func _draw_standings(c: Control, size: Vector2, u: float) -> void:
	var cup := world.cup
	var next := cup.track(1)
	var x := size.x * 0.5
	var rank := 0
	for i in world.standings.size():
		if world.standings[i].player:
			rank = i + 1
	var heading := "%s    %d%s" % [cup.title(), rank, UiKit.ordinal(rank)]
	if next.is_empty() and rank == 1:
		heading = cup.title() + " WINNER"
	UiKit.draw_text(c, Vector2(x, 86 * u), heading, int(52 * u), UiKit.SIGNAL, 1)
	var line := "RACE %d/4    %s    %s" % [cup.stage + 1, String(world.track_def.name).to_upper(),
		UiKit.format_time(world.player.finish_time)]
	UiKit.draw_text(c, Vector2(x, 126 * u), line, int(25 * u), UiKit.INK, 1)
	var columns := [-332, -252, 72, 190, 320]
	var labels := ["CUP", "DRIVER", "RACE", "PTS", "TOTAL"]
	for j in columns.size():
		UiKit.draw_text(c, Vector2(x + columns[j] * u, 179 * u), labels[j], int(21 * u), UiKit.INK, 2 if j > 1 else 0)
	for i in world.standings.size():
		var row := world.standings[i]
		var y := (193 + 42 * i) * u
		var r := Rect2(x - 358 * u, y, 716 * u, 38 * u)
		UiKit.draw_slant(c, r, UiKit.SIGNAL if row.player else UiKit.PANEL)
		var values := [str(i + 1), row.name, str(row.place), "+" + str(row.earned), str(row.total)]
		# The driver's name shrinks to stay inside its column.
		var ns := int(26 * u)
		while ns > int(20 * u) and UiKit.text_width(String(row.name), ns) > 300.0 * u:
			ns -= 1
		for j in columns.size():
			UiKit.draw_text(c, Vector2(x + columns[j] * u, y + 28 * u), values[j], ns if j == 1 else int(26 * u),
				UiKit.ASPHALT if row.player else UiKit.INK, 2 if j > 1 else 0, null, 0 if row.player else -1)
	var footer := "FINAL STANDINGS" if next.is_empty() else "NEXT   " + next.capitalize().to_upper()
	UiKit.draw_text(c, Vector2(x, 571 * u), footer, int(28 * u), UiKit.INK, 1)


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
