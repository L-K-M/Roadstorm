class_name CarNode
extends Node3D
## Visual car: body, spinning and steering wheels, brake lamps and a blob
## shadow. The simulation runs at a fixed tick; `capture()` records each tick
## and `render()` interpolates between the last two, so motion stays smooth
## at any display refresh rate.

const LAMP_SHADER := preload("res://src/render/lamp.gdshader")
const SHADOW_SHADER := preload("res://src/render/shadow.gdshader")
const LAMP_OFF := Color("6a1010")
const LAMP_ON := Color("ff3030")
const LAMP_TAIL := Color("b01818")

static var _body_cache := {}
static var _wheel_mesh: ArrayMesh
static var _shadow_mesh: ArrayMesh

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
var _shadow_scale := Vector3.ONE


func setup(p_body: CarBody, livery: Array, number: int) -> void:
	body = p_body
	var model := body.spec.model
	add_child(visual_root)
	var key := "%s|%s|%d" % [model, str(livery), number]
	if not _body_cache.has(key):
		_body_cache[key] = CarModel.build_body(model, livery, number).commit()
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

	if _wheel_mesh == null:
		_wheel_mesh = CarModel.build_wheel().commit()
	wheel_offsets = CarModel.wheel_positions(model)
	_wheel_scale = CarModel.wheel_radius(model) / CarModel.WHEEL_RADIUS
	_shadow_scale = Vector3(body.spec.width / 1.9, 1.0, body.spec.length / 4.4)
	for off in wheel_offsets:
		var w := MeshInstance3D.new()
		w.mesh = _wheel_mesh
		w.material_override = WorldLook.world_material()
		w.position = off
		visual_root.add_child(w)
		wheels.push_back(w)

	if _shadow_mesh == null:
		_shadow_mesh = _make_shadow_mesh()
	shadow.mesh = _shadow_mesh
	var sm := ShaderMaterial.new()
	sm.shader = SHADOW_SHADER
	shadow.material_override = sm
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shadow)
	shadow.top_level = true
	snap()


static func _make_shadow_mesh() -> ArrayMesh:
	# Octagon with an opaque core fading to a transparent rim.
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var n := 10
	var inner := Vector2(0.85, 2.05)
	var outer := Vector2(1.25, 2.6)
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var i0 := Vector3(cos(a0) * inner.x, 0.0, sin(a0) * inner.y)
		var i1 := Vector3(cos(a1) * inner.x, 0.0, sin(a1) * inner.y)
		var o0 := Vector3(cos(a0) * outer.x, 0.0, sin(a0) * outer.y)
		var o1 := Vector3(cos(a1) * outer.x, 0.0, sin(a1) * outer.y)
		for v in [Vector3.ZERO, i0, i1]:
			verts.push_back(v)
			cols.push_back(Color(0, 0, 0, 1))
		for v in [i0, o0, o1, i0, o1, i1]:
			verts.push_back(v)
		cols.push_back(Color(0, 0, 0, 1))
		cols.push_back(Color(0, 0, 0, 0))
		cols.push_back(Color(0, 0, 0, 0))
		cols.push_back(Color(0, 0, 0, 1))
		cols.push_back(Color(0, 0, 0, 0))
		cols.push_back(Color(0, 0, 0, 1))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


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
		wheels[i].basis = Basis(Vector3.UP, steer_yaw) * Basis(Vector3.RIGHT, -spin) * Basis.from_scale(Vector3.ONE * _wheel_scale)
	var lamp := LAMP_ON if _braking else (LAMP_TAIL if lights_on else LAMP_OFF)
	if body.gear < 0:
		lamp = Color("f4f4f4")
	lamp_mat.set_shader_parameter("color", lamp)
