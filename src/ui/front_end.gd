class_name FrontEnd
extends Node
## Title screen and menus over a live AI race. Pages: title, main, car
## select, driver select, course select, the Coast Run route and options.
## Every page works with keyboard and gamepad; ui_cancel goes back one page.

enum Page { TITLE, MAIN, CAR, DRIVER, COURSE, COAST, OPTIONS }

## The most roster chips the car page's strip shows at a readable size.
const ROSTER_WINDOW := 17
## The driver page's grid: at most three rows, six columns to a page.
const DRIVER_ROWS := 3
const DRIVER_COLS := 6
## Ground of the driver page's panels: nearly opaque, so portraits and
## helmets read against the race behind them.
const DRIVER_PANEL := Color(0.07, 0.07, 0.1, 0.92)
## Portrait side in design pixels. Portraits are drawn at this size and at
## twice it, so a portrait belongs on a grid of this many pixels.
const PORTRAIT := 120.0

var page := Page.TITLE
var backdrop: RaceWorld
var _ui: Control
var _draw: Control
var _pages := {}
var _time := 0.0
var _showroom: Showroom
var _car_ids: PackedStringArray
var _car_index := 0
var _driver := 0
var _course_index := 0
var _cup_index := 0
var _pager: HBoxContainer
var _cup_label: Label
var _laps := 3
var _difficulty := 1
var _manual := false
var _mode := "circuit"
var _course_buttons: Array = []
var _option_rows: Array = []
var _coast_start: Button
var _karting := false
var _rules_button: Button
var _laps_button: Button
var _rivals_button: Button
var _course_back: Button
var _clock_button: Button
## Where the car page drew its driver card and gearbox line, for clicks.
var _driver_rect := Rect2()
## One slot per car; cars outside the strip's window have an empty rect.
var _roster_rects: Array[Rect2] = []
var _roster_lo := 0
var _roster_hi := 0
var _roster_prev := Rect2()
var _roster_next := Rect2()
## Driver page: the highlighted driver, and one slot per driver; drivers
## outside the window have an empty rect.
var _driver_focus := 0
var _driver_rects: Array[Rect2] = []
var _driver_lo := 0
var _driver_hi := 0
var _driver_prev := Rect2()
var _driver_next := Rect2()
var _gearbox_rect := Rect2()
var _sfx: MenuSfx
var _maps := {}


func _ready() -> void:
	_car_ids = CarLibrary.ids()
	_car_index = maxi(_car_ids.find(String(Game.settings.car)), 0)
	_driver = DriverLibrary.index_of(String(Game.settings.driver))
	_manual = bool(Game.settings.manual)
	_difficulty = int(Game.settings.difficulty)
	_karting = Game.settings.karting
	_course_index = maxi(TrackLibrary.ids().find(String(Game.settings.track)), 0)
	var attract_track := TrackLibrary.ids()[_course_index]
	for i in TrackLibrary.CUPS.size():
		var tracks: Array = TrackLibrary.CUPS[i].tracks
		if attract_track in tracks:
			_cup_index = i
			_course_index = tracks.find(attract_track)
			break
	Game.session = {"mode": "circuit", "track": attract_track, "car": _car_ids[_car_index], "driver": DriverLibrary.ids()[_driver],
		"manual": false, "laps": 99, "difficulty": 2, "opponents": 7}
	backdrop = RaceWorld.new()
	backdrop.attract = true
	add_child(backdrop)
	_sfx = MenuSfx.new()
	add_child(_sfx)
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_ui = Control.new()
	_ui.theme = UiKit.theme()
	# Clicks on empty space go on to _unhandled_input (the title screen).
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_ui)
	UiKit.fit_layer(layer, _ui)
	_draw = Control.new()
	_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw.draw.connect(_on_draw)
	_ui.add_child(_draw)
	_build_main()
	_build_car()
	_build_driver()
	_build_course()
	_build_coast()
	_build_options()
	_show(Page.TITLE)


func _process(delta: float) -> void:
	_time += delta
	_draw.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if page == Page.TITLE:
		if event.is_action_pressed("ui_accept") or event.is_action_pressed("accelerate") or (event is InputEventMouseButton and event.pressed):
			_sfx.play("confirm")
			_show(Page.MAIN)
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		_go_back()
		get_viewport().set_input_as_handled()
		return
	if page == Page.COURSE and _mode != "cup":
		if event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"):
			_page_cup(-1 if event.is_action_pressed("ui_left") else 1)
			get_viewport().set_input_as_handled()
			return
	if page == Page.DRIVER:
		if event.is_action_pressed("ui_left", true):
			_focus_driver(-1)
		elif event.is_action_pressed("ui_right", true):
			_focus_driver(1)
		elif event.is_action_pressed("ui_up"):
			_focus_driver(-_driver_columns())
		elif event.is_action_pressed("ui_down"):
			_focus_driver(_driver_columns())
		elif event.is_action_pressed("ui_accept"):
			_choose_driver()
		elif event is InputEventMouseMotion:
			_hover_driver(event)
			return
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if not _click_driver_page(event):
				return
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if page == Page.CAR:
		# Echo counts here: holding the key or stick runs through the roster.
		if event.is_action_pressed("ui_left", true):
			_cycle_car(-1)
		elif event.is_action_pressed("ui_right", true):
			_cycle_car(1)
		elif event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
			_sfx.play("confirm")
			_show(Page.DRIVER)
		elif event.is_action_pressed("gear_up") or event.is_action_pressed("gear_down") or event.is_action_pressed("camera"):
			_manual = not _manual
			_sfx.play("move")
		elif event.is_action_pressed("ui_accept"):
			_choose_car()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if not _click_car_page(event):
				return
		else:
			return
		get_viewport().set_input_as_handled()


## One page back: ui_cancel, and the BACK buttons for the mouse.
func _go_back() -> void:
	_sfx.play("back")
	match page:
		Page.MAIN:
			_show(Page.TITLE)
		Page.CAR:
			_show(Page.MAIN)
		Page.DRIVER:
			_show(Page.CAR)
		Page.COURSE, Page.COAST:
			_show(Page.CAR)
		Page.OPTIONS:
			Game.save_settings()
			_show(Page.MAIN)


func _show(p: int) -> void:
	page = p
	for k in _pages.keys():
		(_pages[k] as Control).visible = k == p
	if _showroom != null:
		_showroom.visible = p == Page.CAR
	match p:
		Page.MAIN:
			(_pages[Page.MAIN].get_meta("first") as Button).grab_focus()
		Page.CAR:
			_ensure_showroom()
			_showroom.show_car(_car_ids[_car_index], _driver)
		Page.DRIVER:
			_driver_focus = _driver
		Page.COURSE:
			# A time trial is always three laps alone.
			var trial := _mode == "time_trial"
			_laps_button.visible = _mode == "circuit"
			_pager.visible = _mode != "cup"
			_refresh_courses()
			_rivals_button.visible = not trial
			_rules_button.visible = not trial
			var rows: Array = _course_buttons.duplicate()
			if _laps_button.visible:
				rows.append(_laps_button)
			if not trial:
				rows.append(_rivals_button)
				rows.push_front(_rules_button)
			rows.push_back(_course_back)
			UiKit.chain_focus(rows)
			_refresh_labels()
			(_course_buttons[_cup_index if _mode == "cup" else _course_index] as Button).grab_focus()
		Page.COAST:
			_refresh_labels()
			_coast_start.grab_focus()
		Page.OPTIONS:
			(_option_rows[0] as Button).grab_focus()


# --- Pages ---------------------------------------------------------------------

func _page() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(c)
	return c


func _build_main() -> void:
	var pg := _page()
	_pages[Page.MAIN] = pg
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	box.position = Vector2(80, -94)
	pg.add_child(box)
	var items := [
		["COAST RUN", func() -> void: _choose_mode("coast")],
		["CUP RACE", func() -> void: _choose_mode("cup")],
		["CIRCUIT RACE", func() -> void: _choose_mode("circuit")],
		["TIME TRIAL", func() -> void: _choose_mode("time_trial")],
		["OPTIONS", func() -> void: _show(Page.OPTIONS)],
		["QUIT", func() -> void: get_tree().quit()],
	]
	var buttons: Array = []
	for it in items:
		var b := UiKit.button(it[0], 420.0)
		b.pressed.connect(it[1])
		b.focus_entered.connect(func() -> void: _sfx.play("move"))
		box.add_child(b)
		buttons.push_back(b)
	UiKit.chain_focus(buttons)
	pg.set_meta("first", buttons[0])


func _choose_mode(m: String) -> void:
	_mode = m
	_sfx.play("confirm")
	_show(Page.CAR)


func _build_car() -> void:
	var pg := _page()
	_pages[Page.CAR] = pg
	# Mouse controls. Keyboard and gamepad drive this page through the actions
	# in _unhandled_input, so these buttons never take focus.
	_car_page_button(pg, "<", Vector2(0.45, 0.6), 64.0, func() -> void: _cycle_car(-1))
	_car_page_button(pg, ">", Vector2(0.955, 0.6), 64.0, func() -> void: _cycle_car(1))
	_car_page_button(pg, "CHOOSE CAR", Vector2(1.0, 1.0), 300.0, _choose_car)
	_car_page_button(pg, "BACK", Vector2(1.0, 1.0), 180.0, _go_back, 60.0 + 300.0 + 20.0)


func _build_driver() -> void:
	var pg := _page()
	_pages[Page.DRIVER] = pg
	# Mouse only: keyboard and gamepad drive this page through the actions
	# in _unhandled_input, so this button never takes focus.
	_car_page_button(pg, "BACK", Vector2(0.0, 1.0), 180.0, _go_back)


## `inset`: for the bottom row, the gap from the nearer side edge, pixels.
func _car_page_button(pg: Control, text: String, anchor: Vector2, width: float, action: Callable, inset := 60.0) -> void:
	var b := UiKit.button(text, width)
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.anchor_left = anchor.x
	b.anchor_right = anchor.x
	b.anchor_top = anchor.y
	b.anchor_bottom = anchor.y
	var h := b.custom_minimum_size.y
	if anchor.x >= 1.0 or anchor.x <= 0.0:
		# Bottom corner, clear of the controls hint.
		var left := inset if anchor.x <= 0.0 else -width - inset
		b.offset_left = left
		b.offset_right = left + width
		b.offset_top = -h - 84.0
		b.offset_bottom = -84.0
	else:
		b.offset_left = -width * 0.5
		b.offset_right = width * 0.5
		b.offset_top = -h * 0.5
		b.offset_bottom = h * 0.5
		# Stay centred on the anchor if the theme makes the button wider.
		b.grow_horizontal = Control.GROW_DIRECTION_BOTH
		b.grow_vertical = Control.GROW_DIRECTION_BOTH
	b.pressed.connect(action)
	pg.add_child(b)


func _choose_car() -> void:
	_sfx.play("confirm")
	_show(Page.COAST if _mode == "coast" else Page.COURSE)


func _click_car_page(event: InputEventMouseButton) -> bool:
	var at := (_draw.make_input_local(event) as InputEventMouseButton).position
	# The arrows page the roster by a window's worth of cars.
	var page := _roster_hi - _roster_lo
	if _roster_next.has_point(at) and _roster_hi < _car_ids.size():
		_jump_to_car(mini(_roster_lo + page, _car_ids.size() - 1))
		return true
	if _roster_prev.has_point(at) and _roster_lo > 0:
		_jump_to_car(maxi(_roster_lo - page, 0))
		return true
	for i in _roster_rects.size():
		if _roster_rects[i].has_point(at) and i != _car_index:
			_jump_to_car(i)
			return true
	if _driver_rect.has_point(at):
		_sfx.play("confirm")
		_show(Page.DRIVER)
		return true
	if _gearbox_rect.has_point(at):
		_manual = not _manual
		_sfx.play("move")
		return true
	return false


func _build_course() -> void:
	var pg := _page()
	_pages[Page.COURSE] = pg
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	box.position = Vector2(80, -234)
	pg.add_child(box)
	_rules_button = UiKit.button("", 450.0)
	_rules_button.pressed.connect(func() -> void:
		_karting = not _karting
		_sfx.play("move")
		_refresh_labels())
	box.add_child(_rules_button)
	_pager = HBoxContainer.new()
	box.add_child(_pager)
	for direction: int in [-1, 1]:
		var arrow := UiKit.button("<" if direction < 0 else ">", 72)
		arrow.focus_mode = Control.FOCUS_NONE
		arrow.alignment = HORIZONTAL_ALIGNMENT_CENTER
		arrow.pressed.connect(_page_cup.bind(direction))
		_pager.add_child(arrow)
		if direction < 0:
			_cup_label = Label.new()
			_cup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_cup_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_cup_label.add_theme_font_size_override("font_size", 23)
			_pager.add_child(_cup_label)
	for i in TrackLibrary.CUPS.size():
		var b := UiKit.button("", 450.0)
		var idx := i
		b.focus_entered.connect(func() -> void:
			if _mode == "cup":
				_cup_index = idx
			else:
				_course_index = idx
			_sfx.play("move"))
		b.pressed.connect(_start_race)
		box.add_child(b)
		_course_buttons.push_back(b)
	_laps_button = UiKit.button("", 420.0)
	_rivals_button = UiKit.button("", 420.0)
	_laps_button.pressed.connect(func() -> void:
		_laps = [3, 5, 1][([3, 5, 1].find(_laps) + 1) % 3]
		_sfx.play("move")
		_refresh_labels())
	_rivals_button.pressed.connect(_cycle_difficulty)
	_course_back = UiKit.button("BACK", 420.0)
	_course_back.pressed.connect(_go_back)
	_course_back.focus_entered.connect(func() -> void: _sfx.play("move"))
	box.add_child(_laps_button)
	box.add_child(_rivals_button)
	box.add_child(_course_back)


func _page_cup(direction: int) -> void:
	_cup_index = posmod(_cup_index + direction, TrackLibrary.CUPS.size())
	_refresh_courses()
	_sfx.play("move")


func _refresh_courses() -> void:
	var cup: Dictionary = TrackLibrary.CUPS[_cup_index]
	_cup_label.text = String(cup.name).to_upper() + " CUP"
	for i in _course_buttons.size():
		var label := String(TrackLibrary.CUPS[i].name) + " Cup" if _mode == "cup" else String(cup.tracks[i]).capitalize()
		_course_buttons[i].text = label.to_upper()


## The course page's RIVALS and the Coast Run page's CLOCK set the same
## difficulty, so both labels follow it.
func _refresh_labels() -> void:
	var level: String = ["EASY", "NORMAL", "HARD"][_difficulty]
	_rules_button.text = "RULES   KARTING" if _karting else "RULES   PURE RACING"
	_laps_button.text = "LAPS  %d" % _laps
	_rivals_button.text = "RIVALS  " + level
	_clock_button.text = "CLOCK  " + level


func _cycle_difficulty() -> void:
	_difficulty = (_difficulty + 1) % 3
	_sfx.play("move")
	_refresh_labels()


func _start_race() -> void:
	_sfx.play("start")
	var track: String = TrackLibrary.CUPS[_cup_index].tracks[0 if _mode == "cup" else _course_index]
	Game.settings.car = _car_ids[_car_index]
	Game.settings.driver = DriverLibrary.ids()[_driver]
	Game.settings.manual = _manual
	Game.settings.track = track
	if _mode != "time_trial":
		Game.settings.karting = _karting
	Game.settings.difficulty = _difficulty
	Game.save_settings()
	var trial := _mode == "time_trial"
	Game.session = {
		"mode": _mode, "track": track, "car": _car_ids[_car_index], "driver": DriverLibrary.ids()[_driver],
		"manual": _manual, "laps": _laps if _mode == "circuit" else 3, "difficulty": _difficulty,
		"opponents": 0 if trial else 7, "karting": _karting and not trial,
	}
	if _mode == "cup":
		Game.session.cup = CupRun.new(_cup_index)
	Game.goto("race")


func _build_coast() -> void:
	var pg := _page()
	_pages[Page.COAST] = pg
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	box.position = Vector2(80, -116)
	pg.add_child(box)
	_coast_start = UiKit.button("START RUN", 420.0)
	_coast_start.pressed.connect(_start_coast)
	_clock_button = UiKit.button("", 420.0)
	_clock_button.pressed.connect(_cycle_difficulty)
	var back := UiKit.button("BACK", 420.0)
	back.pressed.connect(_go_back)
	for b: Button in [_coast_start, _clock_button, back]:
		b.focus_entered.connect(func() -> void: _sfx.play("move"))
		box.add_child(b)
	UiKit.chain_focus([_coast_start, _clock_button, back])


func _start_coast() -> void:
	_sfx.play("start")
	Game.settings.car = _car_ids[_car_index]
	Game.settings.driver = DriverLibrary.ids()[_driver]
	Game.settings.manual = _manual
	Game.settings.difficulty = _difficulty
	Game.save_settings()
	Game.session = {
		"mode": "coast", "track": "coast", "car": _car_ids[_car_index], "driver": DriverLibrary.ids()[_driver],
		"manual": _manual, "laps": 1, "difficulty": _difficulty, "opponents": 0,
	}
	Game.goto("coast")


func _build_options() -> void:
	var pg := _page()
	_pages[Page.OPTIONS] = pg
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	box.position = Vector2(80, -200)
	pg.add_child(box)
	_option_rows.clear()
	var defs := [
		["MUSIC", "music_volume"], ["EFFECTS", "sfx_volume"], ["SPEED UNITS", "units"],
		["FULLSCREEN", "fullscreen"], ["ANTI-ALIASING", "msaa"], ["ARCADE PIXELS", "retro_pixels"],
	]
	for d in defs:
		var b := UiKit.button("", 560.0)
		var key: String = d[1]
		var label: String = d[0]
		b.set_meta("key", key)
		b.set_meta("label", label)
		b.pressed.connect(func() -> void: _change_option(b, 1))
		b.gui_input.connect(func(ev: InputEvent) -> void:
			if ev.is_action_pressed("ui_left"):
				_change_option(b, -1)
				b.accept_event()
			elif ev.is_action_pressed("ui_right"):
				_change_option(b, 1)
				b.accept_event())
		b.focus_entered.connect(func() -> void: _sfx.play("move"))
		box.add_child(b)
		_option_rows.push_back(b)
		_refresh_option(b)
	var back := UiKit.button("BACK", 560.0)
	back.pressed.connect(_go_back)
	box.add_child(back)
	var rows: Array = _option_rows.duplicate()
	rows.push_back(back)
	UiKit.chain_focus(rows)


func _change_option(b: Button, dir: int) -> void:
	var key: String = b.get_meta("key")
	var v: Variant = Game.settings[key]
	match typeof(v):
		TYPE_BOOL:
			Game.settings[key] = not v
		TYPE_FLOAT:
			Game.settings[key] = clampf(snappedf(float(v) + 0.1 * dir, 0.1), 0.0, 1.0)
		TYPE_STRING:
			Game.settings[key] = "mph" if v == "kmh" else "kmh"
	Game.apply_settings()
	_sfx.play("move")
	_refresh_option(b)


func _refresh_option(b: Button) -> void:
	var key: String = b.get_meta("key")
	var v: Variant = Game.settings[key]
	var text := ""
	match typeof(v):
		TYPE_BOOL:
			text = "ON" if v else "OFF"
		TYPE_FLOAT:
			var n := roundi(float(v) * 10.0)
			text = "|".repeat(n) + ".".repeat(10 - n)
		TYPE_STRING:
			text = "KM/H" if v == "kmh" else "MPH"
	b.text = "%-14s %s" % [String(b.get_meta("label")), text]


# --- Car select ----------------------------------------------------------------

func _ensure_showroom() -> void:
	if _showroom != null:
		return
	_showroom = Showroom.new()
	_ui.add_child(_showroom)
	_ui.move_child(_showroom, 0)


func _cycle_car(d: int) -> void:
	_jump_to_car(posmod(_car_index + d, _car_ids.size()))


## Shows car `i` in the selected driver's colours. The roster strip's
## window follows.
func _jump_to_car(i: int) -> void:
	_car_index = i
	_sfx.play("move")
	_showroom.show_car(_car_ids[_car_index], _driver)


## Rows of the driver grid: one for a handful of drivers, three for a crowd.
func _driver_rows() -> int:
	var n := DriverLibrary.count()
	return 1 if n <= 6 else (2 if n <= 12 else DRIVER_ROWS)


func _driver_columns() -> int:
	return int(ceil(float(DriverLibrary.count()) / float(_driver_rows())))


## Moves the highlight by `d` drivers: one step left or right, wrapping
## around, or a whole column up or down, stopping at the ends.
func _focus_driver(d: int) -> void:
	var n := DriverLibrary.count()
	if absi(d) == 1:
		_driver_focus = posmod(_driver_focus + d, n)
	else:
		_driver_focus = clampi(_driver_focus + d, 0, n - 1)
	_sfx.play("move")


func _choose_driver() -> void:
	_driver = _driver_focus
	_sfx.play("confirm")
	_show(Page.CAR)


func _click_driver_page(event: InputEventMouseButton) -> bool:
	var at := (_draw.make_input_local(event) as InputEventMouseButton).position
	if _driver_next.has_point(at) and _driver_hi < _driver_columns():
		_driver_focus = _driver_hi
		_sfx.play("move")
		return true
	if _driver_prev.has_point(at) and _driver_lo > 0:
		_driver_focus = _driver_lo - 1
		_sfx.play("move")
		return true
	for i in _driver_rects.size():
		if _driver_rects[i].has_point(at):
			_driver_focus = i
			_choose_driver()
			return true
	return false


func _hover_driver(event: InputEventMouseMotion) -> void:
	var at := (_draw.make_input_local(event) as InputEventMouseMotion).position
	for i in _driver_rects.size():
		if _driver_rects[i].has_point(at) and i != _driver_focus:
			_driver_focus = i
			return


# --- Drawing -----------------------------------------------------------------

func _on_draw() -> void:
	var c := _draw
	var size := c.size
	# Portraits keep hard edges in arcade pixels mode and are smooth
	# otherwise; both sample the mip that matches the drawn size.
	c.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if Game.pixels_on() else CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var u := UiKit.draw_scale(size)
	match page:
		Page.TITLE:
			_draw_logo(c, Vector2(size.x * 0.5, size.y * 0.36), u * 1.25, true)
			if fmod(_time, 1.1) < 0.75:
				UiKit.draw_text(c, Vector2(size.x * 0.5, size.y * 0.78), "PRESS START", int(40 * u), UiKit.INK, 1)
		Page.MAIN:
			_draw_logo(c, Vector2(80.0 * u + 330.0 * u, 150.0 * u), u * 0.8, false)
		Page.CAR:
			_draw_car_page(c, size, u)
		Page.DRIVER:
			_draw_driver_page(c, size, u)
		Page.COURSE:
			if _rules_button.has_focus():
				var info := "Collect and use items" if _karting else "Race without items"
				UiKit.draw_text(c, Vector2(size.x * 0.72, 86 * u), info, int(26 * u), UiKit.INK, 1, UiKit.text_font())
			if _mode == "cup":
				_draw_header(c, u, "SELECT CUP")
				_draw_itinerary(c, size, u)
			else:
				_draw_header(c, u, "SELECT COURSE")
				_draw_course_preview(c, size, u)
		Page.COAST:
			_draw_header(c, u, "COAST RUN")
			_draw_coast_map(c, size, u)
		Page.OPTIONS:
			_draw_header(c, u, "OPTIONS")


func _draw_header(c: Control, u: float, text: String) -> void:
	UiKit.draw_slant(c, Rect2(Vector2(-30.0, 40.0 * u), Vector2(560.0 * u, 70.0 * u)), UiKit.KERB)
	UiKit.draw_text(c, Vector2(60.0 * u, 92.0 * u), text, int(46 * u), UiKit.INK)


func _draw_logo(c: Control, center: Vector2, u: float, big: bool) -> void:
	# Speed bars behind the wordmark.
	for i in 5:
		var w := (220.0 + float(i) * 70.0) * u
		var y := center.y - 70.0 * u + float(i) * 18.0 * u
		var r := Rect2(Vector2(center.x - 420.0 * u - float(i) * 30.0 * u, y), Vector2(w, 9.0 * u))
		UiKit.draw_slant(c, r, Color(UiKit.KERB if i % 2 == 0 else UiKit.SIGNAL, 0.9), 0.6)
	UiKit.draw_text(c, center + Vector2(0.0, 10.0 * u), "ROADSTORM", int(120 * u), UiKit.INK, 1, null, int(10 * u))
	var rw := UiKit.text_width("RACER!", int(64 * u))
	var panel := Rect2(center + Vector2(80.0 * u, 24.0 * u), Vector2(rw + 60.0 * u, 70.0 * u))
	UiKit.draw_slant(c, panel, UiKit.KERB)
	UiKit.draw_text(c, panel.position + Vector2(30.0 * u, 56.0 * u), "RACER!", int(64 * u), UiKit.SIGNAL, 0, null, int(6 * u))


func _draw_car_page(c: Control, size: Vector2, u: float) -> void:
	_draw_header(c, u, "SELECT CAR")
	var spec := CarLibrary.get_spec(_car_ids[_car_index])
	var x := 70.0 * u
	_draw_driver_card(c, Vector2(x, 128.0 * u), u)
	var y := size.y * 0.44
	UiKit.draw_text(c, Vector2(x, y), spec.name.to_upper(), int(56 * u), UiKit.INK)
	UiKit.draw_text(c, Vector2(x, y + 36.0 * u), spec.blurb, int(20 * u), UiKit.INK, 0, UiKit.text_font())
	var stats := [["SPEED", spec.stat_speed], ["ACCEL", spec.stat_accel], ["GRIP", spec.stat_grip], ["DRIFT", spec.stat_drift]]
	var sy := y + 86.0 * u
	for st in stats:
		UiKit.draw_text(c, Vector2(x, sy + 22.0 * u), st[0], int(24 * u), UiKit.DIM)
		for k in 5:
			var r := Rect2(Vector2(x + 130.0 * u + float(k) * 42.0 * u, sy), Vector2(34.0 * u, 26.0 * u))
			UiKit.draw_slant(c, r, UiKit.SIGNAL if k < int(st[1]) else Color(1, 1, 1, 0.15), 0.3)
		sy += 40.0 * u
	var top := "TOP SPEED  %d KM/H" % spec.top_speed_kmh()
	if Game.settings.get("units", "kmh") == "mph":
		top = "TOP SPEED  %d MPH" % roundi(spec.top_speed * 2.237)
	UiKit.draw_text(c, Vector2(x, sy + 30.0 * u), top, int(22 * u), UiKit.INK)
	var trans := "GEARBOX  " + ("MANUAL" if _manual else "AUTOMATIC")
	UiKit.draw_text(c, Vector2(x, sy + 62.0 * u), trans, int(22 * u), UiKit.SIGNAL if _manual else UiKit.INK)
	_gearbox_rect = Rect2(Vector2(x, sy + 38.0 * u), Vector2(UiKit.text_width(trans, int(22 * u)), 30.0 * u))
	_draw_roster(c, size, u)
	var hint := "LEFT/RIGHT CAR    UP/DOWN DRIVER    Q/E GEARBOX    ENTER CHOOSE"
	if not Input.get_connected_joypads().is_empty():
		hint = "D-PAD CAR / DRIVER    LB/RB GEARBOX    A CHOOSE    B BACK"
	UiKit.draw_text(c, Vector2(size.x * 0.5, size.y - 30.0 * u), hint, int(18 * u), UiKit.INK, 1, UiKit.text_font())


## The car page's driver card: portrait, name, number and helmet. A click,
## or up or down, opens the driver page.
func _draw_driver_card(c: Control, at: Vector2, u: float) -> void:
	var d := DriverLibrary.get_driver(_driver)
	var card := Rect2(at - Vector2(12.0, 8.0) * u, Vector2(452.0, PORTRAIT + 16.0) * u)
	UiKit.draw_slant(c, card, UiKit.PANEL, 0.08)
	_draw_portrait(c, Rect2(at, Vector2(PORTRAIT, PORTRAIT) * u), _driver)
	var tx := at.x + (PORTRAIT + 20.0) * u
	var room := card.end.x - tx - 20.0 * u
	UiKit.draw_text(c, Vector2(tx, at.y + 26.0 * u), "DRIVER", int(20 * u), UiKit.DIM)
	var name := String(d.name).to_upper()
	var fs := int(40 * u)
	while fs > int(18 * u) and UiKit.text_width(name, fs) > room:
		fs -= 1
	UiKit.draw_text(c, Vector2(tx, at.y + 72.0 * u), UiKit.fit_text(name, fs, room), fs, UiKit.INK)
	UiKit.draw_helmet(c, Rect2(Vector2(tx, at.y + 82.0 * u), Vector2(40.0, 40.0) * u), DriverLibrary.helmet(_driver))
	UiKit.draw_text(c, Vector2(tx + 50.0 * u, at.y + 112.0 * u), "No. %d" % int(d.number), int(22 * u), UiKit.INK)
	_driver_rect = card


## A driver's portrait, or the helmet on a plain ground for a driver
## without one.
func _draw_portrait(c: Control, r: Rect2, i: int) -> void:
	var tex := DriverLibrary.portrait(i)
	if tex != null:
		c.draw_texture_rect(tex, r, false)
		return
	UiKit.draw_slant(c, r, Color(UiKit.ASPHALT, 0.9), 0.0)
	UiKit.draw_helmet(c, r.grow(-r.size.x * 0.14), DriverLibrary.helmet(i))


## The driver page: the highlighted driver large on the left, every driver
## as a tile on the right. With more columns than fit, the grid shows a
## window that follows the highlight, with an arrow at each end.
func _draw_driver_page(c: Control, size: Vector2, u: float) -> void:
	_draw_header(c, u, "SELECT DRIVER")
	var n := DriverLibrary.count()
	var rows := _driver_rows()
	var cols := _driver_columns()
	var shown := mini(cols, DRIVER_COLS)
	_driver_lo = clampi(_driver_focus % cols - shown / 2, 0, cols - shown)
	_driver_hi = _driver_lo + shown
	var tile := PORTRAIT * u
	var pitch := (PORTRAIT + 16.0) * u
	var label := 30.0 * u
	var arrow := 24.0 * u if shown < cols else 0.0
	var grid_w := float(shown) * pitch - 16.0 * u
	var room := size.x - 440.0 * u
	var grid := Rect2(Vector2(380.0 * u + arrow + maxf((room - grid_w) * 0.5, 0.0), 150.0 * u), Vector2(grid_w, float(rows) * (tile + label) + 16.0 * u))
	UiKit.draw_slant(c, Rect2(grid.position - Vector2(arrow + 26.0 * u, 22.0 * u), grid.size + Vector2(arrow * 2.0 + 52.0 * u, 44.0 * u)), DRIVER_PANEL, 0.05)
	_driver_rects.resize(n)
	_driver_rects.fill(Rect2())
	for i in n:
		var col := i % cols
		if col < _driver_lo or col >= _driver_hi:
			continue
		var r := Rect2(grid.position + Vector2(float(col - _driver_lo) * pitch, float(i / cols) * (tile + label)), Vector2(tile, tile))
		_driver_rects[i] = r.grow(3.0 * u)
		_draw_portrait(c, r, i)
		if i == _driver_focus:
			UiKit.draw_slant_outline(c, r.grow(5.0 * u), UiKit.SIGNAL, 3.0 * u, 0.0)
		var name := String(DriverLibrary.get_driver(i).name).to_upper()
		var ts := int(14 * u)
		while ts > int(11 * u) and UiKit.text_width(name, ts, UiKit.text_font()) > tile:
			ts -= 1
		if UiKit.text_width(name, ts, UiKit.text_font()) > tile:
			# Too long for a tile at any size: the short form of the name.
			name = DriverLibrary.short_name(i).to_upper()
			ts = int(14 * u)
			while ts > int(11 * u) and UiKit.text_width(name, ts, UiKit.text_font()) > tile:
				ts -= 1
		UiKit.draw_text(c, Vector2(r.get_center().x, r.end.y + 22.0 * u), UiKit.fit_text(name, ts, tile, UiKit.text_font()), ts,
			UiKit.SIGNAL if i == _driver_focus else UiKit.INK, 1, UiKit.text_font())
		if i == _driver:
			# The driver at the wheel.
			UiKit.draw_slant(c, Rect2(Vector2(r.position.x, r.end.y + 27.0 * u), Vector2(tile, 3.0 * u)), UiKit.KERB, 0.0)
	_driver_prev = Rect2()
	_driver_next = Rect2()
	if arrow > 0.0:
		_driver_prev = Rect2(Vector2(grid.position.x - arrow - 8.0 * u, grid.position.y), Vector2(arrow, grid.size.y))
		_driver_next = Rect2(Vector2(grid.end.x + 8.0 * u, grid.position.y), Vector2(arrow, grid.size.y))
		var mid := grid.get_center().y
		UiKit.draw_text(c, Vector2(_driver_prev.get_center().x, mid + 8.0 * u), "<", int(24 * u), UiKit.SIGNAL if _driver_lo > 0 else UiKit.DIM, 1)
		UiKit.draw_text(c, Vector2(_driver_next.get_center().x, mid + 8.0 * u), ">", int(24 * u), UiKit.SIGNAL if _driver_hi < cols else UiKit.DIM, 1)
	# The highlighted driver, large.
	var focus := DriverLibrary.get_driver(_driver_focus)
	var fname := String(focus.name).to_upper()
	var fs := int(40 * u)
	while fs > int(24 * u) and UiKit.text_width(fname, fs) > 260.0 * u:
		fs -= 1
	# A long name takes a second line, and the panel grows to hold it.
	var lines := UiKit.wrap_text(fname, fs, 260.0 * u)
	if lines.size() > 2:
		lines = PackedStringArray([lines[0], " ".join(lines.slice(1))])
	var step := float(fs) * 1.15
	var drop := float(lines.size() - 1) * step
	UiKit.draw_slant(c, Rect2(Vector2(50.0 * u, 128.0 * u), Vector2(300.0 * u, 410.0 * u + drop)), DRIVER_PANEL, 0.05)
	_draw_portrait(c, Rect2(Vector2(70.0 * u, 150.0 * u), Vector2(PORTRAIT, PORTRAIT) * 2.0 * u), _driver_focus)
	for k in lines.size():
		UiKit.draw_text(c, Vector2(70.0 * u, 436.0 * u + float(k) * step), UiKit.fit_text(lines[k], fs, 260.0 * u), fs, UiKit.INK)
	UiKit.draw_helmet(c, Rect2(Vector2(70.0 * u, 456.0 * u + drop), Vector2(56.0, 56.0) * u), DriverLibrary.helmet(_driver_focus))
	UiKit.draw_text(c, Vector2(138.0 * u, 494.0 * u + drop), "No. %d" % int(focus.number), int(30 * u), UiKit.INK)
	if _driver_focus == _driver:
		UiKit.draw_text(c, Vector2(70.0 * u, 528.0 * u + drop), "AT THE WHEEL", int(18 * u), UiKit.SIGNAL)
	var hint := "ARROWS DRIVER    ENTER CHOOSE    ESC BACK"
	if not Input.get_connected_joypads().is_empty():
		hint = "D-PAD DRIVER    A CHOOSE    B BACK"
	UiKit.draw_text(c, Vector2(size.x * 0.5, size.y - 30.0 * u), hint, int(18 * u), UiKit.INK, 1, UiKit.text_font())


## Chips for the cars along the top right, in the first colour scheme of each,
## so the roster shows at a glance and a click jumps to a car. With more cars
## than fit at a readable size the strip shows a window that follows the
## selected car, with an arrow at each end where more cars are.
func _draw_roster(c: Control, size: Vector2, u: float) -> void:
	var n := _car_ids.size()
	var shown := mini(n, ROSTER_WINDOW)
	_roster_lo = clampi(_car_index - shown / 2, 0, n - shown)
	_roster_hi = _roster_lo + shown
	# An arrow slot at each end once the roster is windowed, so the chips
	# keep their places as the window moves.
	var arrow := 20.0 * u if shown < n else 0.0
	# Between the header and the right margin. On a narrow screen the gaps
	# close first and the chips shrink to a few pixels, never past the header.
	var room := size.x - 660.0 * u - arrow * 2.0
	var gap := 0.0
	if shown > 1:
		gap = minf(5.0 * u, maxf((room - float(shown) * 4.0 * u) / float(shown - 1), 0.0))
	var chip_w := clampf((room - gap * float(shown - 1)) / float(shown), 1.0, 44.0 * u)
	var total := chip_w * float(shown) + gap * float(shown - 1)
	var x := size.x - 60.0 * u - arrow - total
	var y := 60.0 * u
	var h := 20.0 * u
	UiKit.draw_slant(c, Rect2(Vector2(x - arrow - 14.0 * u, y - 10.0 * u), Vector2(total + arrow * 2.0 + 28.0 * u, h + 20.0 * u)), UiKit.PANEL, 0.08)
	_roster_rects.resize(n)
	_roster_rects.fill(Rect2())
	for i in range(_roster_lo, _roster_hi):
		var r := Rect2(Vector2(x + float(i - _roster_lo) * (chip_w + gap), y), Vector2(chip_w, h))
		_roster_rects[i] = r.grow(2.0 * u)
		if i == _car_index:
			r = Rect2(r.position - Vector2(0.0, 6.0 * u), r.size + Vector2(0.0, 12.0 * u))
		var liv: Array = CarLibrary.get_spec(_car_ids[i]).liveries[0]
		UiKit.draw_slant(c, r, liv[0], 0.3)
		UiKit.draw_slant(c, Rect2(r.position + Vector2(0.0, r.size.y * 0.62), Vector2(r.size.x, r.size.y * 0.38)), liv[1], 0.3)
		if i == _car_index:
			UiKit.draw_slant_outline(c, r.grow(3.0 * u), UiKit.SIGNAL, 3.0 * u, 0.3)
	_roster_prev = Rect2()
	_roster_next = Rect2()
	if arrow > 0.0:
		_roster_prev = Rect2(Vector2(x - arrow, y - 6.0 * u), Vector2(arrow, h + 12.0 * u))
		_roster_next = Rect2(Vector2(x + total, y - 6.0 * u), Vector2(arrow, h + 12.0 * u))
		var size_px := int(20 * u)
		UiKit.draw_text(c, Vector2(x - arrow * 0.5, y + h - 3.0 * u), "<", size_px, UiKit.SIGNAL if _roster_lo > 0 else UiKit.DIM, 1)
		UiKit.draw_text(c, Vector2(x + total + arrow * 0.5, y + h - 3.0 * u), ">", size_px, UiKit.SIGNAL if _roster_hi < n else UiKit.DIM, 1)


func _draw_itinerary(c: Control, size: Vector2, u: float) -> void:
	var cup: Dictionary = TrackLibrary.CUPS[_cup_index]
	var x := size.x * 0.51
	var top := size.y * 0.5 - 240 * u
	UiKit.draw_slant(c, Rect2(x - 36 * u, top - 18 * u, 572 * u, 508 * u), UiKit.PANEL, 0.045)
	UiKit.draw_text(c, Vector2(x + 16 * u, top + 22 * u), "4 RACES     3 LAPS EACH", int(26 * u), UiKit.SIGNAL)
	for i: int in cup.tracks.size():
		var id: String = cup.tracks[i]
		var y := top + (42 + 108 * i) * u
		var preview := _preview(id)
		_draw_route(c, preview.points, Rect2(x, y, 116 * u, 97 * u), u * 0.58)
		UiKit.draw_text(c, Vector2(x + 148 * u, y + 42 * u), id.capitalize().to_upper(), int(31 * u), UiKit.INK)
		var distance := _distance(preview.length)
		UiKit.draw_text(c, Vector2(x + 148 * u, y + 73 * u), distance + "    " + _conditions(id), int(20 * u), UiKit.SIGNAL)
		if _karting:
			UiKit.draw_text(c, Vector2(x + 148 * u, y + 99 * u), KartItems.title(KartItems.SPECIAL[id]), int(20 * u), Color("70edff"))


func _distance(length_m: float) -> String:
	return "%.1f MI" % (length_m / 1609.344) if Game.settings.units == "mph" else "%.1f KM" % (length_m / 1000)


func _conditions(id: String) -> String:
	return String(CircuitWeather.FORECAST[id][1]).to_upper()


# Store a unit-sized outline for drawing at either map scale. Discard the
# full simulation path once the menu has sampled it.
func _preview(id: String) -> Dictionary:
	if not _maps.has(id):
		var path := TrackLibrary.make_path(TrackLibrary.get_track(id))
		var pts := PackedVector2Array()
		var bounds := Rect2(Vector2(path.pos[0].x, path.pos[0].z), Vector2.ZERO)
		for i in range(0, path.count, 6):
			var v := Vector2(path.pos[i].x, path.pos[i].z)
			pts.push_back(v)
			bounds = bounds.expand(v)
		pts.push_back(pts[0])
		var scale := 1.0 / maxf(bounds.size.x, bounds.size.y)
		var normalise := Transform2D(0, -bounds.get_center()).scaled(Vector2.ONE * scale)
		_maps[id] = {"points": normalise * pts, "length": path.length}
	return _maps[id]


func _draw_course_preview(c: Control, size: Vector2, u: float) -> void:
	var id: String = TrackLibrary.CUPS[_cup_index].tracks[_course_index]
	var preview := _preview(id)
	var box := Rect2(Vector2(size.x * 0.56, size.y * 0.2), Vector2(size.x * 0.38, size.y * 0.5))
	UiKit.draw_slant(c, box, UiKit.PANEL, 0.08)
	_draw_route(c, preview.points, box.grow(-24 * u), u)
	var info_y := box.end.y + 40.0 * u
	UiKit.draw_text(c, Vector2(box.position.x, info_y), id.capitalize().to_upper(), int(40 * u), UiKit.INK)
	var meta := _distance(preview.length) + "    " + _conditions(id)
	UiKit.draw_text(c, Vector2(box.position.x, info_y + 30.0 * u), meta, int(20 * u), UiKit.SIGNAL)
	var items := _karting and _mode != "time_trial"
	if items:
		var kind: KartItems.Kind = KartItems.SPECIAL[id]
		UiKit.draw_text(c, Vector2(box.position.x, info_y + 92 * u), KartItems.title(kind), int(26 * u), Color("70edff"))
		UiKit.draw_text(c, Vector2(box.position.x, info_y + 120 * u), KartItems.hint(kind), int(22 * u), UiKit.INK, 0, UiKit.text_font())
	var best := Game.best_time(Game.record_key(id, _car_ids[_car_index], items))
	if best > 0.0:
		UiKit.draw_text(c, Vector2(box.position.x, info_y + 58.0 * u), "BEST LAP " + UiKit.format_time(best), int(20 * u), UiKit.INK)


func _draw_route(c: Control, outline: PackedVector2Array, box: Rect2, u: float) -> void:
	var scale := minf(box.size.x, box.size.y) - 12.0 * u
	var pts := Transform2D(0, Vector2.ONE * scale, 0, box.get_center()) * outline
	c.draw_polyline(pts, Color(0, 0, 0, 0.6), 12.0 * u, true)
	c.draw_polyline(pts, UiKit.INK, 5.0 * u, true)
	c.draw_circle(pts[0], 8.0 * u, UiKit.KERB)


## The Coast Run pyramid with every stage named: five levels read left to
## right, two roads out of every stage but the last.
func _draw_coast_map(c: Control, size: Vector2, u: float) -> void:
	var x0 := 80.0 * u
	var lines := ["FIVE STAGES AGAINST THE CLOCK.", "CHOOSE A ROAD AT EVERY FORK.", "CHECKPOINTS ADD TIME."]
	var ty := size.y * 0.5 + 135.0 * u
	UiKit.draw_slant(c, Rect2(Vector2(x0 - 24.0 * u, ty - 30.0 * u), Vector2(440.0 * u, 30.0 * u * lines.size() + 20.0 * u)), UiKit.PANEL, 0.08)
	for line: String in lines:
		UiKit.draw_text(c, Vector2(x0, ty), line, int(20 * u), UiKit.INK, 0, UiKit.text_font())
		ty += 30.0 * u
	var box := Rect2(Vector2(size.x * 0.43, size.y * 0.17), Vector2(size.x * 0.54, size.y * 0.66))
	UiKit.draw_slant(c, box, UiKit.PANEL, 0.05)
	var levels := StageGenerator.LEVELS
	var pad := Vector2(60.0 * u, 50.0 * u)
	var dx := (box.size.x - pad.x * 2.0) / float(levels - 1)
	var dy := (box.size.y - pad.y * 2.0) / float(levels - 1)
	var at := func(lv: int, i: int) -> Vector2:
		return Vector2(box.position.x + pad.x + float(lv) * dx, box.get_center().y + (float(i) - float(lv) * 0.5) * dy)
	for lv in levels - 1:
		for i in lv + 1:
			for k in 2:
				c.draw_line(at.call(lv, i), at.call(lv + 1, i + k), Color(UiKit.DIM, 0.6), 2.0 * u, true)
	var fs := int(14 * u)
	for lv in levels:
		for i in lv + 1:
			var p: Vector2 = at.call(lv, i)
			var r := 8.0 * u
			var col := UiKit.SIGNAL if lv == 0 else (UiKit.KERB if lv == levels - 1 else UiKit.INK)
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r - 2.0 * u), p + Vector2(r + 2.0 * u, 0), p + Vector2(0, r + 2.0 * u), p + Vector2(-r - 2.0 * u, 0)]), UiKit.OUTLINE)
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)]), col)
			UiKit.draw_text(c, p + Vector2(0.0, 26.0 * u), StageGenerator.stage_name(lv, i).to_upper(), fs, UiKit.INK, 1, UiKit.text_font())
	var best := INF
	for i in levels:
		var t := Game.best_time("coast2|%d|%s" % [i, _car_ids[_car_index]])
		if t > 0.0:
			best = minf(best, t)
	if best < INF:
		UiKit.draw_text(c, Vector2(x0, ty + 24.0 * u), "BEST RUN  " + UiKit.format_time(best), int(22 * u), UiKit.SIGNAL)
