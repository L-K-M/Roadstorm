class_name ChaseCamera
extends Camera3D
## Follows a car from one of four views. Runs every rendered frame from the
## car's interpolated transform; all smoothing is frame-rate independent.

enum View { CHASE, NEAR, BUMPER, HIGH }

const VIEW_NAMES := ["CHASE", "NEAR", "BUMPER", "HIGH"]
const SETTINGS := {
	View.CHASE: {"dist": 7.4, "height": 2.35, "look": 1.1, "ahead": 6.0, "fov": 64.0},
	View.NEAR: {"dist": 5.4, "height": 1.75, "look": 1.0, "ahead": 5.0, "fov": 66.0},
	View.BUMPER: {"dist": -0.6, "height": 1.02, "look": 1.0, "ahead": 20.0, "fov": 70.0},
	View.HIGH: {"dist": 13.5, "height": 6.2, "look": 0.5, "ahead": 10.0, "fov": 58.0},
}

var view := View.CHASE
var target: CarNode
var panoramic := false
var shake := 0.0
var _yaw := 0.0
var _pos := Vector3.ZERO
var _look := Vector3.ZERO
var _up := Vector3.UP
var _fresh := true
var _t := 0.0


func _init() -> void:
	near = 0.2
	far = 2400.0
	fov = 64.0


func set_view(v: int) -> void:
	view = v
	_fresh = true


func cycle_view() -> void:
	set_view((view + 1) % 4)


func reset() -> void:
	_fresh = true


func add_shake(amount: float) -> void:
	shake = minf(shake + amount, 1.2)


func update_camera(xf: Transform3D, speed: float, dt: float, slip: float = 0.0, boosting: bool = false) -> void:
	_t += dt
	var cfg: Dictionary = SETTINGS[view]
	var fwd := -xf.basis.z
	var flat := Vector3(fwd.x, 0.0, fwd.z)
	if flat.length_squared() < 1e-6:
		flat = Vector3.FORWARD
	flat = flat.normalized()
	var car_yaw := atan2(flat.x, -flat.z)
	# Frame the exit through the windscreen while showing the rear stepping
	# out. The bumper view follows the physical mounting on the car.
	if view != View.BUMPER:
		car_yaw -= clampf(slip, -0.7, 0.7) * 0.8
	if _fresh:
		_yaw = car_yaw
	# Lagging yaw shows the car's drift angle; a bumper camera is rigid.
	var lag := 7.5 if view != View.BUMPER else 40.0
	_yaw = _yaw + wrapf(car_yaw - _yaw, -PI, PI) * (1.0 - exp(-lag * dt))
	var cam_fwd := Vector3(sin(_yaw), 0.0, -cos(_yaw))
	var origin := xf.origin
	var road_up := xf.basis.y
	var desired_pos: Vector3
	var desired_look: Vector3
	if view == View.BUMPER:
		desired_pos = origin + road_up * float(cfg.height) + fwd * 0.6
		desired_look = desired_pos + fwd * float(cfg.ahead) + road_up * 0.1
	else:
		desired_pos = origin - cam_fwd * float(cfg.dist) + Vector3.UP * float(cfg.height)
		desired_look = origin + cam_fwd * float(cfg.ahead) + Vector3.UP * float(cfg.look)
	if _fresh:
		_pos = desired_pos
		_look = desired_look
		_up = road_up
		_fresh = false
	var follow := 18.0 if view != View.BUMPER else 60.0
	var k := 1.0 - exp(-follow * dt)
	_pos = _pos.lerp(desired_pos, k)
	# Never trail so far that the car shrinks on a fast straight.
	if view != View.BUMPER:
		var off := _pos - origin
		var max_d := float(cfg.dist) * 1.25 + float(cfg.height)
		if off.length() > max_d:
			_pos = origin + off.normalized() * max_d
	_look = _look.lerp(desired_look, 1.0 - exp(-24.0 * dt))
	_up = _up.lerp(road_up.lerp(Vector3.UP, 0.6), 1.0 - exp(-5.0 * dt)).normalized()
	var p := _pos
	if shake > 0.001:
		var s := shake * shake * 0.35
		p += Vector3(sin(_t * 61.0) * s, sin(_t * 47.0 + 1.3) * s, 0.0)
		shake = maxf(shake - dt * 2.2, 0.0)
	var dir := _look - p
	if dir.length_squared() < 1e-6:
		return
	global_transform = Transform3D(Basis.looking_at(dir, _up), p)
	var target_fov := float(cfg.fov) + clampf(speed / 80.0, 0.0, 1.0) * 9.0
	# Two stacked views have twice the usual horizontal field of view.
	if panoramic:
		target_fov *= 0.79
	if boosting:
		target_fov += 8.0
	fov = lerpf(fov, target_fov, 1.0 - exp(-3.0 * dt))
