class_name CarNode
extends Node3D
## Visual car: body, spinning and steering wheels, brake lamps and a blob
## shadow. The simulation runs at a fixed tick; `capture()` records each tick
## and `render()` interpolates between the last two, so motion stays smooth
## at any display refresh rate.

const LAMP_SHADER := preload("res://src/render/lamp.gdshader")
const LAMP_OFF := Color("6a1010")
const LAMP_ON := Color("ff3030")
const LAMP_TAIL := Color("b01818")

static var _body_cache := {}
static var _wheel_meshes := {}

var body: CarBody
var visual_root := Node3D.new()
var wheels: Array[MeshInstance3D] = []
var wheel_offsets: Array = []
var lamp_mat := ShaderMaterial.new()
var shadow := MeshInstance3D.new()
var lights_on := false

var _prev := Transform3D.IDENTITY
var _curr := Transform3D.IDENTITY
var _prev_shadow := Transform3D.IDENTITY
var _curr_shadow := Transform3D.IDENTITY
var _prev_spin := 0.0
var _curr_spin := 0.0
var _steer := 0.0
var _braking := false
var _wheel_scale := 1.0
var _wheel_width_scale := 1.0
var _shadow_scale := Vector3.ONE


func setup(p_body: CarBody, livery: Array, number: int, helmet: Dictionary = {}) -> void:
	body = p_body
	var model := body.spec.model
	add_child(visual_root)
	var key := "%s|%s|%d|%s" % [model, str(livery), number, str(helmet)]
	if not _body_cache.has(key):
		_body_cache[key] = CarModel.build_body(model, livery, number, helmet).commit()
	var body_mi := MeshInstance3D.new()
	body_mi.mesh = _body_cache[key]
	body_mi.material_override = WorldLook.world_material()
	body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual_root.add_child(body_mi)

	var lamp_key := "lamps|" + model
	if not _body_cache.has(lamp_key):
		_body_cache[lamp_key] = CarModel.build_lamps(model).commit()
	var lamp_mi := MeshInstance3D.new()
	lamp_mi.mesh = _body_cache[lamp_key]
	lamp_mat.shader = LAMP_SHADER
	lamp_mat.set_shader_parameter("color", LAMP_TAIL)
	lamp_mi.material_override = lamp_mat
	visual_root.add_child(lamp_mi)

	var style := CarModel.wheel_style(model)
	var hub := CarModel.wheel_color(model)
	var spokes := CarModel.wheel_spokes(model)
	var wheel_key := "%s|%s|%d" % [style, hub, spokes]
	if not _wheel_meshes.has(wheel_key):
		_wheel_meshes[wheel_key] = CarModel.build_wheel(style, hub, spokes).commit()
	wheel_offsets = CarModel.wheel_positions(model)
	_wheel_scale = CarModel.wheel_radius(model) / CarModel.WHEEL_RADIUS
	_wheel_width_scale = CarModel.wheel_width(model) / CarModel.WHEEL_WIDTH
	_shadow_scale = Vector3(body.spec.width / 1.9, 1.0, body.spec.length / 4.4)
	for off in wheel_offsets:
		var w := MeshInstance3D.new()
		w.mesh = _wheel_meshes[wheel_key]
		w.material_override = WorldLook.world_material()
		w.position = off
		visual_root.add_child(w)
		wheels.push_back(w)

	WorldLook.setup_shadow(shadow)
	add_child(shadow)
	shadow.top_level = true
	snap()


func _shadow_transform() -> Transform3D:
	var h := body.hit
	var u := h.up
	var f := body.forward()
	var r := f.cross(u).normalized()
	f = u.cross(r).normalized()
	var p := Vector3(body.pos.x, h.height + 0.06, body.pos.z)
	return Transform3D(Basis(r, u, -f), p)


## Records the state after a simulation tick.
func capture() -> void:
	_prev = _curr
	_prev_shadow = _curr_shadow
	_prev_spin = _curr_spin
	_curr = body.transform()
	_curr_shadow = _shadow_transform()
	_curr_spin = body.wheel_spin
	_steer = body.steer
	_braking = body.brake > 0.1 and body.forward_speed > 0.5


## Jumps to the current state without interpolation (spawns, resets).
func snap() -> void:
	_curr = body.transform()
	_prev = _curr
	_curr_shadow = _shadow_transform()
	_prev_shadow = _curr_shadow
	_curr_spin = body.wheel_spin
	_prev_spin = _curr_spin
	render(1.0)


func interpolated_transform(alpha: float) -> Transform3D:
	var q := _prev.basis.get_rotation_quaternion().slerp(_curr.basis.get_rotation_quaternion(), alpha)
	return Transform3D(Basis(q), _prev.origin.lerp(_curr.origin, alpha))


func render(alpha: float) -> void:
	global_transform = interpolated_transform(alpha)
	var sq := _prev_shadow.basis.get_rotation_quaternion().slerp(_curr_shadow.basis.get_rotation_quaternion(), alpha)
	shadow.global_transform = Transform3D(Basis(sq) * Basis.from_scale(_shadow_scale), _prev_shadow.origin.lerp(_curr_shadow.origin, alpha))
	var air := clampf((body.pos.y - body.hit.height) / 6.0, 0.0, 1.0)
	(shadow.material_override as ShaderMaterial).set_shader_parameter("strength", 0.42 * (1.0 - air * 0.7))
	var spin := lerpf(_prev_spin, _curr_spin, alpha)
	if absf(_curr_spin - _prev_spin) > PI:
		spin = _curr_spin
	for i in wheels.size():
		var steer_yaw := 0.0
		if i < 2:
			steer_yaw = -_steer * deg_to_rad(24.0)
		wheels[i].basis = Basis(Vector3.UP, steer_yaw) * Basis(Vector3.RIGHT, -spin) * Basis.from_scale(Vector3(_wheel_width_scale, _wheel_scale, _wheel_scale))
	var lamp := LAMP_ON if _braking else (LAMP_TAIL if lights_on else LAMP_OFF)
	if body.gear < 0:
		lamp = Color("f4f4f4")
	lamp_mat.set_shader_parameter("color", lamp)
