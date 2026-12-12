extends Node
## Clicks through the front end with the mouse: the title screen, the mode
## buttons, the car page (driver card, roster chips, gearbox, arrows, choose),
## the driver page (tiles, keyboard, back), the course and
## Coast Run pages, which share one difficulty setting and hide what a time
## trial does not use, and a BACK button on every page. In arcade pixels
## mode (a 640x360 screen) every page must still fit on the screen.


func run(_args: PackedStringArray) -> int:
	# Start from the normal screen whatever the saved settings say.
	Game._apply_pixels(false)
	Game.settings.karting = false
	var fe := FrontEnd.new()
	add_child(fe)
	await _frames(3)
	var failures := 0

	_click(_on_screen(fe._draw, fe._draw.size * 0.5))
	await _frames(1)
	failures += _expect(fe.page == FrontEnd.Page.MAIN, "a click on the title opens the main menu")

	failures += await _press(fe, FrontEnd.Page.MAIN, "CIRCUIT RACE")
	failures += _expect(fe.page == FrontEnd.Page.CAR and fe._mode == "circuit", "CIRCUIT RACE opens the car page")
	failures += await _press(fe, FrontEnd.Page.CAR, "BACK")
	failures += _expect(fe.page == FrontEnd.Page.MAIN, "BACK on the car page returns to the main menu")
	failures += await _press(fe, FrontEnd.Page.MAIN, "CIRCUIT RACE")
	await _frames(1)
	var car0 := fe._car_index
	failures += _expect(fe._driver_rect.size.x > 0.0, "the car page lays out the driver card")
	# The headless screen is square, taller than 16:9: the artwork must keep
	# the design scale of the controls (the card 136 px tall).
	failures += _expect(absf(fe._driver_rect.size.y - 136.0) < 0.5,
		"menu artwork keeps the design scale on a screen taller than 16:9 (driver card %.0f px)" % fe._driver_rect.size.y)
	_click(_on_screen(fe._draw, fe._driver_rect.get_center()))
	await _frames(1)
	failures += _expect(fe.page == FrontEnd.Page.DRIVER, "a click on the driver card opens the driver page")
	failures += _expect(fe._driver_rects.size() == DriverLibrary.count(), "the driver page keeps one slot per driver")
	if DriverLibrary.count() > 1:
		var pick := (fe._driver + 1) % DriverLibrary.count()
		_click(_on_screen(fe._draw, fe._driver_rects[pick].get_center()))
		await _frames(1)
		failures += _expect(fe.page == FrontEnd.Page.CAR and fe._driver == pick, "a click on a driver tile chooses that driver")
		# Keyboard: up or down opens the page on the current driver, the
		# arrows move, Esc backs out and Enter chooses.
		_key(KEY_UP)
		await _frames(1)
		failures += _expect(fe.page == FrontEnd.Page.DRIVER and fe._driver_focus == pick, "UP on the car page opens the driver page on the current driver")
		_key(KEY_RIGHT)
		await _frames(1)
		failures += _expect(fe._driver_focus == (pick + 1) % DriverLibrary.count(), "RIGHT moves to the next driver")
		_key(KEY_ESCAPE)
		await _frames(1)
		failures += _expect(fe.page == FrontEnd.Page.CAR and fe._driver == pick, "ESC returns to the car page without changing the driver")
		_key(KEY_DOWN)
		await _frames(1)
		_key(KEY_RIGHT)
		await _frames(1)
		_key(KEY_ENTER)
		await _frames(1)
		failures += _expect(fe.page == FrontEnd.Page.CAR and fe._driver == (pick + 1) % DriverLibrary.count(), "ENTER chooses the highlighted driver")
		fe._driver = 0
		_key(KEY_UP)
		await _frames(1)
		failures += await _press(fe, FrontEnd.Page.DRIVER, "BACK")
		failures += _expect(fe.page == FrontEnd.Page.CAR and fe._driver == 0, "BACK on the driver page returns to the car page without changing the driver")
	failures += _expect(fe._roster_rects.size() == fe._car_ids.size(), "the car page keeps one roster slot per car")
	if fe._roster_rects.size() == fe._car_ids.size():
		var last := fe._roster_rects.size() - 1
		# Each click moves the window on by half a page, so allow one per car.
		for _step in fe._car_ids.size():
			if fe._roster_hi >= fe._car_ids.size():
				break
			_click(_on_screen(fe._draw, fe._roster_next.get_center()))
			await _frames(1)
		failures += _expect(fe._roster_hi == fe._car_ids.size() and fe._roster_rects[last].size.x > 0.0, "the roster's > pages on to the end of the roster")
		_click(_on_screen(fe._draw, fe._roster_rects[last].get_center()))
		await _frames(1)
		failures += _expect(fe._car_index == last, "a click on the last roster chip shows that car")
		for _step in fe._car_ids.size():
			if fe._roster_lo <= 0:
				break
			_click(_on_screen(fe._draw, fe._roster_prev.get_center()))
			await _frames(1)
		failures += _expect(fe._roster_lo == 0 and fe._roster_rects[0].size.x > 0.0, "the roster's < pages back to the start of the roster")
		_click(_on_screen(fe._draw, fe._roster_rects[0].get_center()))
		await _frames(1)
		failures += _expect(fe._car_index == 0, "a click on the first roster chip goes back to the first car")
	var manual := fe._manual
	_click(_on_screen(fe._draw, fe._gearbox_rect.get_center()))
	await _frames(1)
	failures += _expect(fe._manual != manual, "a click on the gearbox line switches the gearbox")
	failures += await _press(fe, FrontEnd.Page.CAR, ">")
	failures += _expect(fe._car_index == (car0 + 1) % fe._car_ids.size(), "the > button shows the next car")
	await _frames(1)
	failures += _expect(fe._roster_lo <= fe._car_index and fe._car_index < fe._roster_hi, "the roster window follows the selected car")
	failures += await _press(fe, FrontEnd.Page.CAR, "CHOOSE CAR")
	failures += _expect(fe.page == FrontEnd.Page.COURSE, "CHOOSE CAR opens the course page")
	failures += _expect(fe._laps_button.visible and fe._rivals_button.visible, "a circuit race shows laps and rivals")
	failures += _expect(fe._course_buttons[0].pressed.is_connected(fe._start_race), "a course button starts the race")

	failures += _expect(fe._rules_button.visible and not fe._karting, "new drivers start with Pure Racing")
	failures += await _press(fe, FrontEnd.Page.COURSE, "RULES   PURE RACING")
	failures += _expect(fe._karting and fe._rules_button.text == "RULES   KARTING", "switch to Karting")
	failures += _expect(fe.backdrop.kart == null, "no items in attract mode")
	var cup := fe._cup_index
	for key in [KEY_RIGHT, KEY_LEFT]:
		for down in [true, false]:
			var ev := InputEventKey.new()
			ev.keycode = key
			ev.pressed = down
			get_viewport().push_input(ev, true)
		await _frames(1)
		var offset := 1 if key == KEY_RIGHT else 0
		failures += _expect(fe._cup_index == (cup + offset) % 4, "arrow key pages between cups")
	for i in 4:
		failures += await _press(fe, FrontEnd.Page.COURSE, ">")
		var index := (cup + i + 1) % 4
		var tracks: Array = TrackLibrary.CUPS[index].tracks
		for j in 4:
			failures += _expect(fe._course_buttons[j].text == String(tracks[j]).capitalize().to_upper(), "select " + tracks[j])

	fe._difficulty = 0
	_click(_on_screen(fe._rivals_button, fe._rivals_button.size * 0.5))
	await _frames(1)
	failures += await _press(fe, FrontEnd.Page.COURSE, "BACK")
	failures += _expect(fe.page == FrontEnd.Page.CAR, "BACK on the course page returns to the car page")
	failures += await _press(fe, FrontEnd.Page.CAR, "BACK")
	failures += await _press(fe, FrontEnd.Page.MAIN, "COAST RUN")
	failures += await _press(fe, FrontEnd.Page.CAR, "CHOOSE CAR")
	failures += _expect(fe.page == FrontEnd.Page.COAST, "COAST RUN and CHOOSE CAR open the Coast Run page")
	failures += _expect(fe._clock_button.text.ends_with("NORMAL"), "the Coast Run clock label follows RIVALS (%s)" % fe._clock_button.text)
	failures += _expect(fe._coast_start.pressed.is_connected(fe._start_coast), "START RUN starts the run")
	failures += await _press(fe, FrontEnd.Page.COAST, "BACK")
	failures += _expect(fe.page == FrontEnd.Page.CAR, "BACK on the Coast Run page returns to the car page")

	failures += await _press(fe, FrontEnd.Page.CAR, "BACK")
	failures += await _press(fe, FrontEnd.Page.MAIN, "CUP RACE")
	failures += await _press(fe, FrontEnd.Page.CAR, "CHOOSE CAR")
	failures += _expect(fe._mode == "cup" and fe.page == FrontEnd.Page.COURSE, "choose a cup after a car")
	failures += _expect(not fe._pager.visible and not fe._laps_button.visible and fe._rivals_button.visible,
		"cups use fixed laps and adjustable difficulty")
	failures += _expect(fe._karting and fe._rules_button.visible, "same rules for cups")
	failures += await _press(fe, FrontEnd.Page.COURSE, "RULES   KARTING")
	failures += _expect(not fe._karting, "switch cup back to Pure Racing")
	failures += await _press(fe, FrontEnd.Page.COURSE, "RULES   PURE RACING")
	for i in 4:
		var label := String(TrackLibrary.CUPS[i].name).to_upper() + " CUP"
		var option := _button(fe, fe.page, label)
		if option != null:
			option.grab_focus()
		failures += _expect(option != null and fe._cup_index == i, "select " + label)
	failures += await _press(fe, FrontEnd.Page.COURSE, "BACK")
	failures += await _press(fe, FrontEnd.Page.CAR, "BACK")
	failures += await _press(fe, FrontEnd.Page.MAIN, "TIME TRIAL")
	failures += await _press(fe, FrontEnd.Page.CAR, "CHOOSE CAR")
	failures += _expect(fe.page == FrontEnd.Page.COURSE and fe._mode == "time_trial", "TIME TRIAL and CHOOSE CAR open the course page")
	failures += _expect(not fe._laps_button.visible and not fe._rivals_button.visible, "a time trial hides laps and rivals")
	failures += _expect(not fe._rules_button.visible, "time trial hides Karting even after a Karting cup")

	# A 16:9 screen whatever the shape of the (headless) window.
	var root := get_tree().root
	var aspect := root.content_scale_aspect
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	Game._apply_pixels(true)
	await _frames(2)
	var screen := get_viewport().get_visible_rect()
	failures += _expect(screen.size.is_equal_approx(Vector2(640, 360)), "arcade pixels shrink the screen to 640x360 (%s)" % screen.size)
	for p: int in [FrontEnd.Page.MAIN, FrontEnd.Page.CAR, FrontEnd.Page.DRIVER, FrontEnd.Page.COURSE, FrontEnd.Page.COAST, FrontEnd.Page.OPTIONS]:
		fe._show(p)
		await _frames(1)
		var off := _off_screen(fe, p, screen)
		failures += _expect(off.is_empty(), "page %d fits the arcade pixels screen%s" % [p, "" if off.is_empty() else " (off: %s)" % ", ".join(off)])
		if p == FrontEnd.Page.CAR:
			var strip := Rect2(fe._roster_rects[fe._roster_lo].position, Vector2.ZERO).expand(fe._roster_rects[fe._roster_hi - 1].end)
			strip = strip.expand(fe._roster_prev.position).expand(fe._roster_next.end)
			strip = fe._draw.get_global_transform_with_canvas() * strip
			failures += _expect(screen.grow(0.5).encloses(strip), "the roster strip fits the arcade pixels screen (%s)" % strip)
		if p == FrontEnd.Page.DRIVER and not fe._driver_rects.is_empty():
			var tiles := Rect2(fe._driver_rects[0].position, Vector2.ZERO)
			for r in fe._driver_rects:
				tiles = tiles.expand(r.end)
			tiles = fe._draw.get_global_transform_with_canvas() * tiles
			failures += _expect(screen.grow(0.5).encloses(tiles), "the driver tiles fit the arcade pixels screen (%s)" % tiles)
	for mode in ["cup", "circuit"]:
		fe._mode = mode
		fe._show(FrontEnd.Page.COURSE)
		await _frames(2)
		failures += _expect(_off_screen(fe, fe.page, screen).is_empty(), mode + " selection fits in arcade pixels")
	Game._apply_pixels(bool(Game.settings.get("retro_pixels", false)))
	root.content_scale_aspect = aspect

	fe.queue_free()
	await _frames(1)
	return failures


## Labels of the buttons showing on `page` that reach outside `screen`.
func _off_screen(fe: FrontEnd, page: int, screen: Rect2) -> Array[String]:
	var off: Array[String] = []
	for b: Button in (fe._pages[page] as Control).find_children("*", "Button", true, false):
		if not b.is_visible_in_tree():
			continue
		var r := b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size)
		if not screen.grow(0.5).encloses(r):
			off.push_back(b.text)
	return off


func _click(at: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = at
		ev.global_position = at
		get_viewport().push_input(ev, true)


func _key(code: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.pressed = down
		get_viewport().push_input(ev, true)


## Clicks the button labelled `text` on `page`, which must be showing.
## Returns 1 when it is not there to click.
func _press(fe: FrontEnd, page: int, text: String) -> int:
	var b := _button(fe, page, text)
	if b == null or not b.is_visible_in_tree():
		print("FAIL: no %s button showing on page %d" % [text, page])
		return 1
	_click(_on_screen(b, b.size * 0.5))
	await _frames(1)
	return 0


## Where `local` (a point in `c`'s own coordinates) appears on the screen,
## through any scaled menu layer.
static func _on_screen(c: Control, local: Vector2) -> Vector2:
	return c.get_global_transform_with_canvas() * local


func _button(fe: FrontEnd, page: int, text: String) -> Button:
	for b in (fe._pages[page] as Control).find_children("*", "Button", true, false):
		if (b as Button).text == text:
			return b
	return null


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _expect(ok: bool, what: String) -> int:
	print(("ok: " if ok else "FAIL: ") + what)
	return 0 if ok else 1
