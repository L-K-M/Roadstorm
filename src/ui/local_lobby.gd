class_name LocalLobby
extends Control
## Each input operates its own part of the starting grid. No shared cursor
## until the group moves on to choosing a course.

signal choose_course
signal back

var grid := LocalGrid.new()
var sfx: MenuSfx
var _rooms: Array[Showroom] = []
var _next: Button
var _sticks := {}
var _notice := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = GROW_DIRECTION_BOTH
	grow_vertical = GROW_DIRECTION_BOTH
	custom_minimum_size = Game.BASE_SIZE
	mouse_filter = MOUSE_FILTER_IGNORE
	var exit := _button("BACK", 184, 58)
	exit.pressed.connect(back.emit)
	_next = _button("SELECT COURSE", 362, 860)
	_next.pressed.connect(choose_course.emit)
	refresh()


func _button(title: String, width: float, x: float) -> Button:
	var button := UiKit.button(title, width)
	button.focus_mode = FOCUS_NONE
	button.position = Vector2(x, 630)
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(button)
	return button


func refresh(notice := "") -> void:
	_notice = notice
	# Instantiate turntables only for occupied seats.
	while _rooms.size() < grid.seats.size():
		var room := Showroom.new()
		room.compact = true
		add_child(room)
		room.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		room.position = _origin(_rooms.size()) + Vector2(300, 0)
		room.size = Vector2(264, 157)
		_rooms.append(room)
	for i in _rooms.size():
		var room := _rooms[i]
		room.visible = i < grid.seats.size()
		if room.visible:
			var seat := grid.seats[i]
			room.show_car(seat.car, seat.livery, i + 1)
	_next.disabled = grid.seats.size() < 2
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_A:
				_join(event.device)
			JOY_BUTTON_B:
				_leave(event.device)
			JOY_BUTTON_START:
				_proceed()
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
				_select(event.device, -1 if event.button_index == JOY_BUTTON_DPAD_LEFT else 1, 0)
			JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN:
				_select(event.device, 0, -1 if event.button_index == JOY_BUTTON_DPAD_UP else 1)
			JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
				_select(event.device, 0, 0)
	elif event is InputEventJoypadMotion:
		_stick(event)
	elif event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		match key:
			KEY_ESCAPE:
				back.emit()
			KEY_SPACE:
				_proceed()
			KEY_ENTER, KEY_KP_ENTER:
				_join(LocalInput.ARROWS)
			KEY_F:
				_join(LocalInput.WASD)
			KEY_BACKSPACE:
				_leave(LocalInput.ARROWS)
			KEY_Q:
				_leave(LocalInput.WASD)
			KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_O:
				_select(LocalInput.ARROWS, int(key == KEY_RIGHT) - int(key == KEY_LEFT),
					int(key == KEY_DOWN) - int(key == KEY_UP))
			KEY_A, KEY_D, KEY_W, KEY_S, KEY_E:
				_select(LocalInput.WASD, int(key == KEY_D) - int(key == KEY_A),
					int(key == KEY_S) - int(key == KEY_W))
	else:
		return
	get_viewport().set_input_as_handled()


func _stick(event: InputEventJoypadMotion) -> void:
	if event.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		return
	var id := Vector2i(event.device, event.axis)
	if absf(event.axis_value) < 0.35:
		_sticks.erase(id)
	elif absf(event.axis_value) > 0.65 and not _sticks.has(id):
		_sticks[id] = true
		var dir := int(signf(event.axis_value))
		if event.axis == JOY_AXIS_LEFT_X:
			_select(event.device, dir, 0)
		else:
			_select(event.device, 0, dir)


func _proceed() -> void:
	if _next.disabled:
		refresh("JOIN WITH AT LEAST TWO PLAYERS")
		return
	choose_course.emit()


func _join(device: int) -> void:
	if grid.join(device):
		sfx.play("confirm")
		refresh()
	elif grid.index_of(device) == -1:
		refresh("ALL FOUR PLACES ARE TAKEN")
	elif not _next.disabled:
		refresh("PRESS START OR SPACE TO CHOOSE A COURSE")


func _leave(device: int) -> void:
	if grid.leave(device):
		sfx.play("back")
		refresh()
	elif device >= 0 or grid.seats.is_empty():
		back.emit()


func _select(device: int, car: int, paint: int) -> void:
	var i := grid.index_of(device)
	if i == -1:
		return
	var seat := grid.seats[i]
	if car != 0:
		var cars := CarLibrary.ids()
		seat.car = cars[posmod(cars.find(seat.car) + car, cars.size())]
		seat.livery = 0
	elif paint != 0:
		var choices := CarLibrary.get_spec(seat.car).liveries
		seat.livery = posmod(seat.livery + paint, choices.size())
	else:
		seat.manual = not seat.manual
	sfx.play("move")
	refresh()


static func _origin(i: int) -> Vector2:
	return Vector2(58 + (i % 2) * 592, 126 + (i / 2) * 219)


func _draw() -> void:
	UiKit.draw_slant(self, Rect2(-30, 28, 485, 68), UiKit.KERB)
	UiKit.draw_text(self, Vector2(58, 79), "SPLIT SCREEN", 46, UiKit.INK)
	var n := grid.seats.size()
	var join := PackedStringArray()
	if n < LocalGrid.MAX_PLAYERS:
		join.append("A ON A PAD")
		if grid.index_of(LocalInput.ARROWS) < 0:
			join.append("ENTER FOR ARROWS")
		if grid.index_of(LocalInput.WASD) < 0:
			join.append("F FOR WASD")
		UiKit.draw_text(self, Vector2(1222, 52), "PRESS TO JOIN", 24, UiKit.SIGNAL, 2)
		UiKit.draw_text(self, Vector2(1222, 88), "   /   ".join(join), 22, UiKit.INK, 2, UiKit.text_font())
	else:
		UiKit.draw_text(self, Vector2(1222, 78), "4 PLAYERS", 36, UiKit.INK, 2)
	for i in LocalGrid.MAX_PLAYERS:
		_draw_slot(i)
	var hint := "LEFT / RIGHT   CAR         UP / DOWN   COLOUR"
	if n == 0:
		hint = "SHARE A KEYBOARD OR USE UP TO FOUR PADS"
	if _notice != "":
		hint = _notice
	UiKit.draw_text(self, Vector2(640, 592), hint, 24, UiKit.INK, 1, UiKit.text_font())
	var action := "2 TO 4 PLAYERS" if n < 2 else "START / SPACE"
	UiKit.draw_text(self, Vector2(832, 670), action, 28, UiKit.SIGNAL, 2)


func _draw_slot(i: int) -> void:
	var at := _origin(i)
	var col: Color = LocalGrid.COLOURS[i]
	var joined := i < grid.seats.size()
	UiKit.draw_slant(self, Rect2(at, Vector2(560, 200)), Color(UiKit.ASPHALT, 0.93 if joined else 0.68), 0.08)
	UiKit.draw_slant(self, Rect2(at + Vector2(10, 0), Vector2(88, 54)), col)
	UiKit.draw_text(self, at + Vector2(30, 41), "P%d" % (i + 1), 36, UiKit.ASPHALT, 0, null, 0)
	if not joined:
		var text := "JOIN TO RACE" if i == grid.seats.size() else "OPEN"
		UiKit.draw_text(self, at + Vector2(282, 118), text, 34, UiKit.INK if i == grid.seats.size() else UiKit.DIM, 1)
		return
	var seat := grid.seats[i]
	var spec := CarLibrary.get_spec(seat.car)
	UiKit.draw_text(self, at + Vector2(124, 40), seat.label(), 26, col)
	UiKit.draw_text(self, at + Vector2(28, 98), spec.name.to_upper(), 26, UiKit.INK)
	for j in spec.liveries.size():
		var r := Rect2(at + Vector2(30 + 51 * j, 119), Vector2(36, 19))
		UiKit.draw_slant(self, r, spec.liveries[j][0])
		if j == seat.livery:
			UiKit.draw_slant_outline(self, r.grow(4), UiKit.INK, 2)
	var change := "Y"
	var leave := "B"
	if seat.device == LocalInput.ARROWS:
		change = "O"
		leave = "BACKSPACE"
	elif seat.device == LocalInput.WASD:
		change = "E"
		leave = "Q"
	var gearbox := "MANUAL" if seat.manual else "AUTO"
	UiKit.draw_text(self, at + Vector2(25, 181), change + "  GEARBOX  " + gearbox, 22, UiKit.INK, 0, UiKit.text_font())
	UiKit.draw_text(self, at + Vector2(542, 181), leave + "  LEAVE", 20, UiKit.INK, 2, UiKit.text_font())
