class_name SplitScreen
extends CanvasLayer
## One simulation and one World3D. Only the camera, lens pass and instruments
## are rendered separately. Three players share a track map in the fourth quadrant.

var world: RaceWorld
var views: Array[SubViewport] = []
var _panels: Array[TextureRect] = []
var _board: Control
var _map: MiniMap


func _ready() -> void:
	layer = 1
	var root := get_viewport()
	for e in world.drivers:
		var view := SubViewport.new()
		view.gui_disable_input = true
		view.msaa_3d = root.msaa_3d
		view.world_3d = world.get_world_3d()
		view.audio_listener_enable_3d = true
		add_child(view)
		views.append(view)
		e.camera = ChaseCamera.new()
		e.camera.view = int(Game.settings.camera)
		view.add_child(e.camera)
		e.camera.make_current()
		var panel := TextureRect.new()
		panel.texture = view.get_texture()
		panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)
		_panels.append(panel)
	if views.size() == 3:
		_board = Control.new()
		_board.draw.connect(_draw_board)
		add_child(_board)
		_map = MiniMap.new()
		_map.world = world
		_board.add_child(_map)
	root.size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var size := get_viewport().get_visible_rect().size.round()
	var halves := views.size() == 2
	var wide := size.x > size.y * 2.0
	var cols := 1 if halves and not wide else 2
	var rows := 1 if halves and wide else 2
	var gap := 2 if size.y < 600 else 4
	var cell := ((size + Vector2.ONE * gap) / Vector2(cols, rows)).floor()
	for i in rows * cols:
		var at := Vector2(i % cols, i / cols) * cell
		var extent := (at + cell - Vector2.ONE * gap).min(size) - at
		if i % cols == cols - 1:
			extent.x = size.x - at.x
		if i / cols == rows - 1:
			extent.y = size.y - at.y
		if i == views.size():
			_board.position = at
			_board.size = extent
			_map.size = Vector2.ONE * minf(extent.x * 0.52, extent.y * 0.77)
			_map.position = Vector2(0, (extent.y * 1.12 - _map.size.y) * 0.5)
			continue
		_panels[i].position = at
		_panels[i].size = extent
		views[i].size = Vector2i(extent)
		world.drivers[i].camera.panoramic = cols == 1


func change_view(event: InputEvent) -> void:
	var device: int
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_C:
				device = LocalInput.WASD
			KEY_I:
				device = LocalInput.ARROWS
			_:
				return
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y:
		device = event.device
	else:
		return
	var i := world.grid.index_of(device)
	if i >= 0:
		world.drivers[i].camera.cycle_view()


func _process(_delta: float) -> void:
	if _board != null:
		_map.queue_redraw()
		_board.queue_redraw()


func _draw_board() -> void:
	var c := _board
	var size := c.size
	var u := minf(size.x / 640.0, size.y / 360.0)
	c.draw_rect(Rect2(Vector2.ZERO, size), UiKit.ASPHALT)
	var x := size.x * 0.54
	var mid := size.y * 0.56
	UiKit.draw_slant(c, Rect2(0, 12 * u, size.x * 0.51, 48 * u), UiKit.KERB)
	UiKit.draw_text(c, Vector2(20, 48) * u, String(world.track_def.name).to_upper(), roundi(32 * u), UiKit.INK)
	UiKit.draw_text(c, Vector2(size.x - 22 * u, 48 * u), UiKit.format_time(world.race_time), roundi(32 * u), UiKit.SIGNAL, 2)
	var order := world.drivers.duplicate()
	order.sort_custom(func(a: RaceWorld.Entrant, b: RaceWorld.Entrant) -> bool: return a.place < b.place)
	for i in order.size():
		var e: RaceWorld.Entrant = order[i]
		var y := mid + (i - 1) * 80 * u
		var col: Color = LocalGrid.COLOURS[e.number - 1]
		UiKit.draw_text(c, Vector2(x, y), "%d%s" % [e.place, UiKit.ordinal(e.place)], roundi(32 * u), UiKit.INK)
		UiKit.draw_text(c, Vector2(x + 96 * u, y), e.name, roundi(32 * u), col)
		var detail := "LAP %d/%d" % [clampi(e.lap + 1, 1, world.laps), world.laps]
		if e.finished:
			detail = UiKit.format_time(e.finish_time)
		else:
			var gap := roundi(order[0].progress - e.progress)
			if i > 0 and not order[0].finished:
				detail += "   +%d M" % gap
		UiKit.draw_text(c, Vector2(x, y + 28 * u), detail, roundi(22 * u), UiKit.INK, 0, UiKit.text_font())
