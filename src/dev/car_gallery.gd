extends Node
## Contact sheets of the cars, six views each, for visual checks. Run with
##   godot --path . --resolution 1920x1080 -- --cars[=id,id] [--livery=N|--driver=N] [--out=DIR] [--overview]
## Without ids every playable and traffic car is rendered. One PNG per car is
## written to DIR/<id>.png (default: user://cars). Each view is lit from the
## camera's upper left, so no side is left in shadow. --overview also writes
## DIR/side.png and DIR/rear.png, the side and rear three-quarter view of
## every car in one grid, in menu order.

const COLS := 3
const ROWS := 2
const CELL := Vector2i(640, 540)
const OVERVIEW_COLS := 5
const OVERVIEW_CELL := Vector2i(384, 324)
## [camera position, look-at target, up]. The car faces -z.
const VIEWS := [
	[Vector3(-3.6, 1.8, -5.0), Vector3(0.0, 0.5, 0.0), Vector3.UP],
	[Vector3(8.0, 0.9, 0.0), Vector3(0.0, 0.6, 0.0), Vector3.UP],
	[Vector3(3.6, 1.8, 5.0), Vector3(0.0, 0.5, 0.0), Vector3.UP],
	[Vector3(0.0, 0.9, -5.4), Vector3(0.0, 0.6, 0.0), Vector3.UP],
	[Vector3(0.0, 1.6, 5.4), Vector3(0.0, 0.65, 0.0), Vector3.UP],
	[Vector3(0.0, 10.5, 0.0), Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0)],
]

var _ids := PackedStringArray()
var _livery := 0
## Driver whose livery, number and helmet the cars wear, or -1 for the
## factory colours of each car.
var _driver := -1
var _out := "user://cars"
var _overview := false
var _vp := SubViewport.new()
var _pivot := Node3D.new()
var _cam := Camera3D.new()
var _mat: ShaderMaterial


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--cars":
			_ids = CarLibrary.ids()
			_ids.append_array(CarLibrary.traffic_ids())
		elif a.begins_with("--cars="):
			_ids = PackedStringArray(a.get_slice("=", 1).split(","))
		elif a.begins_with("--livery="):
			_livery = int(a.get_slice("=", 1))
		elif a.begins_with("--driver="):
			_driver = int(a.get_slice("=", 1))
		elif a.begins_with("--out="):
			_out = a.get_slice("=", 1)
		elif a == "--overview":
			_overview = true
	# Everything lives in one off-screen viewport of a fixed pixel size, so
	# the sheet does not depend on the window, its scaling or the display.
	_vp.own_world_3d = true
	_vp.size = CELL
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	var theme := Themes.get_theme("coast")
	WorldLook.apply(theme)
	_mat = WorldLook.world_material()
	var we := WorldEnvironment.new()
	we.environment = WorldLook.make_environment(theme)
	_vp.add_child(we)
	_vp.add_child(_pivot)
	_build_ground()
	_cam.fov = 30.0
	_vp.add_child(_cam)
	_cam.current = true
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


## A one-metre checker, to judge the size of a car against the road.
func _build_ground() -> void:
	var mb := MeshBuilder.new()
	var n := 12
	for ix in n:
		for iz in n:
			var x := float(ix) - float(n) * 0.5
			var z := float(iz) - float(n) * 0.5
			var col := Color("5b5d66") if (ix + iz) % 2 == 0 else Color("55575f")
			mb.quad_raw(Vector3(x, 0.0, z), Vector3(x + 1.0, 0.0, z), Vector3(x + 1.0, 0.0, z + 1.0), Vector3(x, 0.0, z + 1.0), col)
	var mi := MeshInstance3D.new()
	mi.mesh = mb.commit()
	mi.material_override = _mat
	_vp.add_child(mi)


func _run() -> void:
	await _frames(2)
	var rows := int(ceil(float(_ids.size()) / float(OVERVIEW_COLS)))
	var side := Image.create(OVERVIEW_CELL.x * OVERVIEW_COLS, OVERVIEW_CELL.y * rows, false, Image.FORMAT_RGB8)
	var rear := Image.create(OVERVIEW_CELL.x * OVERVIEW_COLS, OVERVIEW_CELL.y * rows, false, Image.FORMAT_RGB8)
	for car_index in _ids.size():
		var id := _ids[car_index]
		var spec := CarLibrary.get_spec(id)
		var body := CarBody.new()
		body.spec = spec
		var car := CarNode.new()
		_pivot.add_child(car)
		if _driver >= 0:
			car.setup(body, DriverLibrary.livery(_driver), int(DriverLibrary.get_driver(_driver).number), DriverLibrary.helmet(_driver))
		else:
			car.setup(body, spec.liveries[_livery % spec.liveries.size()], 7)
		# Pull the camera back for vehicles longer or wider than a car.
		var reach := maxf(1.0, maxf(spec.length / 4.8, spec.width / 2.0))
		var tris := 0
		var each: Array = []
		for child in car.visual_root.get_children():
			if child is MeshInstance3D:
				var n: int = (child as MeshInstance3D).mesh.surface_get_array_len(0) / 3
				tris += n
				each.push_back(n)
		var sheet := Image.create(CELL.x * COLS, CELL.y * ROWS, false, Image.FORMAT_RGB8)
		for v in VIEWS.size():
			var target: Vector3 = VIEWS[v][1]
			_cam.look_at_from_position((VIEWS[v][0] as Vector3) * reach, target, VIEWS[v][2])
			var sun := ((_cam.position - target).normalized() * 0.55 + _cam.basis.y * 0.75 - _cam.basis.x * 0.45).normalized()
			_mat.set_shader_parameter("sun_direction", sun)
			await _frames(3)
			var shot := _vp.get_texture().get_image()
			shot.convert(Image.FORMAT_RGB8)
			var at := Vector2i((v % COLS) * CELL.x, (v / COLS) * CELL.y)
			sheet.blit_rect(shot, Rect2i(Vector2i.ZERO, CELL), at)
			if _overview and (v == 1 or v == 2):
				var small := shot.duplicate()
				small.resize(OVERVIEW_CELL.x, OVERVIEW_CELL.y, Image.INTERPOLATE_LANCZOS)
				var cell := Vector2i((car_index % OVERVIEW_COLS) * OVERVIEW_CELL.x, (car_index / OVERVIEW_COLS) * OVERVIEW_CELL.y)
				(side if v == 1 else rear).blit_rect(small, Rect2i(Vector2i.ZERO, OVERVIEW_CELL), cell)
		var path := _out.path_join("%s.png" % id)
		sheet.save_png(path)
		print("wrote %s (%d triangles: %s)" % [path, tris, str(each)])
		car.queue_free()
		await _frames(1)
	if _overview:
		side.save_png(_out.path_join("side.png"))
		rear.save_png(_out.path_join("rear.png"))
		print("wrote %s/side.png and %s/rear.png" % [_out, _out])
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
