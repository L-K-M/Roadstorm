class_name AttractCamera
extends RefCounted
## Television-style shots of an AI race for the title and menu backdrop:
## trackside cameras the cars sweep past, low chase shots, helicopter orbits
## and head-on tracking shots. Cuts every few seconds to another car.

enum Shot { TRACKSIDE, LOW_CHASE, HELI, HEAD_ON }

var world: RaceWorld
var camera: Camera3D
var _shot := Shot.TRACKSIDE
var _target: RaceWorld.Entrant
var _time := 0.0
var _length := 6.0
var _fixed := Vector3.ZERO
var _orbit := 0.0
var _cut := 0


func update(delta: float) -> void:
	if _target == null or _time >= _length:
		_next_shot()
	_time += delta
	var xf := _target.node.global_transform
	var car := xf.origin
	var fwd := -xf.basis.z
	var flat := Vector3(fwd.x, 0.0, fwd.z).normalized()
	var eye := car
	var look := car + Vector3.UP * 0.8
	match _shot:
		Shot.TRACKSIDE:
			eye = _fixed
			camera.fov = lerpf(camera.fov, clampf(60.0 - (car.distance_to(_fixed) - 30.0) * 0.12, 26.0, 60.0), 0.08)
			if world.path.delta_s(_target.body.hit.s, world.path.nearest_index(_fixed, -1) * RoadPath.STEP) < -40.0:
				_time = _length
		Shot.LOW_CHASE:
			eye = car - flat * 6.5 + Vector3.UP * 0.9 + xf.basis.x * 1.6
			look = car + flat * 8.0 + Vector3.UP * 0.6
			camera.fov = 62.0
		Shot.HELI:
			_orbit += delta * 0.25
			eye = car + Vector3(cos(_orbit) * 34.0, 22.0, sin(_orbit) * 34.0)
			camera.fov = 50.0
		Shot.HEAD_ON:
			eye = car + flat * 14.0 + Vector3.UP * 1.6 - xf.basis.x * 2.0
			look = car + Vector3.UP * 0.7
			camera.fov = 48.0
	var dir := look - eye
	if dir.length_squared() > 1e-4:
		camera.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), eye)


func _next_shot() -> void:
	_cut += 1
	_time = 0.0
	var n := world.entrants.size()
	_target = world.entrants[(_cut * 3) % n]
	_shot = [Shot.TRACKSIDE, Shot.LOW_CHASE, Shot.HELI, Shot.TRACKSIDE, Shot.HEAD_ON][_cut % 5]
	_length = 6.5
	if _shot == Shot.TRACKSIDE:
		var s := _target.body.hit.s + 110.0 + float(_cut % 3) * 20.0
		var i := world.path.sample_index_at(s)
		var side := -1.0 if _cut % 2 == 0 else 1.0
		var wall := world.path.wall_l[i] if side < 0.0 else world.path.wall_r[i]
		_fixed = world.path.point_at(s, side * (wall + 4.0), 3.2)
		_length = 9.0
