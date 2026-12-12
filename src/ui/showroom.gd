class_name Showroom
extends SubViewportContainer
## Turntable view of the selected car, rendered in its own small 3D world
## with a transparent background so the live race shows behind it.

var _vp := SubViewport.new()
var _pivot := Node3D.new()
var _car: CarNode
var _cam := Camera3D.new()
var _angle := 0.6
var _shown := ""


func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.42
	anchor_right = 1.0
	anchor_top = 0.1
	anchor_bottom = 0.95
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	add_child(_vp)
	get_viewport().size_changed.connect(_fit_resolution)
	_fit_resolution()
	_vp.add_child(_pivot)
	var disc := MeshBuilder.new()
	var n := 24
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var c := Color("26262e") if i % 2 == 0 else Color("1e1e26")
		disc.tri(Vector3.ZERO, Vector3(cos(a0), 0, sin(a0)) * 4.2, Vector3(cos(a1), 0, sin(a1)) * 4.2, c)
		disc.quad(Vector3(cos(a0), 0, sin(a0)) * 4.2, Vector3(cos(a0), -0.25, sin(a0)) * 4.3, Vector3(cos(a1), -0.25, sin(a1)) * 4.3, Vector3(cos(a1), 0, sin(a1)) * 4.2, MeshBuilder.emissive(UiKit.SIGNAL if i % 2 == 0 else UiKit.KERB))
	var mi := MeshInstance3D.new()
	mi.mesh = disc.commit()
	mi.material_override = WorldLook.world_material()
	_vp.add_child(mi)
	_cam.fov = 34.0
	_vp.add_child(_cam)
	_cam.look_at_from_position(Vector3(0.0, 3.0, 11.5), Vector3(0.0, 0.55, 0.0), Vector3.UP)
	_cam.current = true


## Shows car `id` in the colours, number and helmet of driver `driver`.
func show_car(id: String, driver: int) -> void:
	var key := "%s|%d" % [id, driver]
	if key == _shown:
		return
	_shown = key
	if _car != null:
		_car.queue_free()
	var spec := CarLibrary.get_spec(id)
	var body := CarBody.new()
	body.spec = spec
	_car = CarNode.new()
	_pivot.add_child(_car)
	_car.setup(body, DriverLibrary.livery(driver), int(DriverLibrary.get_driver(driver).number), DriverLibrary.helmet(driver))


func _process(delta: float) -> void:
	if not visible:
		return
	_angle += delta * 0.6
	_pivot.rotation.y = _angle


## One texel per screen pixel: in arcade pixels mode the menu layer is
## scaled down, so the car renders at the reduced size too instead of being
## drawn at full size and shrunk.
func _fit_resolution() -> void:
	var k := get_global_transform_with_canvas().get_scale().y
	stretch_shrink = maxi(1, roundi(1.0 / maxf(k, 0.01)))
