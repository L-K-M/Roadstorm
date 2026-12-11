extends Node
## Handling checks for every car on a wide, flat test pad: acceleration and
## top speed, steering that stays proportional at speed (no saturation),
## turning circle, drift entry, hold and exit, settling after a turn and
## straight-line stability. Prints the measurements and fails on any check
## outside its range.

const DT := 1.0 / 60.0

var _failures := 0
var _pad: RoadPath


func run(_args: PackedStringArray) -> int:
	_pad = RoadPath.build({
		"segments": [["S", 8000.0, {}]],
		"start": Transform3D.IDENTITY,
		"closed": false,
		"width": 1600.0,
		"shoulder": 10.0,
	})
	for id in CarLibrary.ids():
		print("== %s" % id)
		_acceleration(id)
		_steering(id)
		_turning_circle(id)
		_drift(id)
		_brake_drift(id)
		_corner_advantage(id)
		_exit_drive(id)
		_straight(id)
	return _failures


func _car(id: String, speed: float) -> CarBody:
	var b := CarBody.new()
	b.setup(CarLibrary.get_spec(id), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -100.0)), _pad)
	b.vel = b.forward() * speed
	if speed > 0.0:
		# Start in the gear that suits the speed.
		for g in range(1, b.max_gear() + 1):
			b.gear = g
			if b.gear_top(g) > speed * 1.1:
				break
	return b


func _controls(throttle: float, steer: float, brake: float = 0.0, handbrake: bool = false) -> CarBody.Controls:
	var c := CarBody.Controls.new()
	c.throttle = throttle
	c.steer = steer
	c.brake = brake
	c.handbrake = handbrake
	c.analog = true
	return c


func _check(label: String, value: float, lo: float, hi: float, fmt: String = "%.2f") -> void:
	var ok := value >= lo and value <= hi
	if not ok:
		_failures += 1
	print(("  %-34s " + fmt + "  [%s .. %s] %s") % [label, value, str(lo), str(hi), "ok" if ok else "FAIL"])


func _acceleration(id: String) -> void:
	var b := _car(id, 0.0)
	var c := _controls(1.0, 0.0)
	var t := 0.0
	var t100 := -1.0
	while t < 70.0:
		b.step(DT, c, _pad)
		t += DT
		if t100 < 0.0 and b.forward_speed >= 100.0 / 3.6:
			t100 = t
	_check("0-100 km/h, s", t100, 2.0, 6.5)
	_check("speed after 70 s / top speed", b.forward_speed / b.spec.top_speed, 0.96, 1.01)


func _yaw_rate_at(id: String, speed: float, steer: float) -> float:
	var b := _car(id, speed)
	var c := _controls(0.6, steer)
	for i in 60:
		b.step(DT, c, _pad)
		# Hold the speed so the measurement is at the speed asked for.
		b.vel = b.vel.normalized() * speed
	return absf(b.yaw_rate)


func _steering(id: String) -> void:
	for speed: float in [25.0, 55.0]:
		var half := _yaw_rate_at(id, speed, 0.5)
		var full := _yaw_rate_at(id, speed, 1.0)
		_check("half/full lock yaw at %d m/s" % int(speed), half / maxf(full, 1e-4), 0.4, 0.65)
		# Full lock at speed stays within what the tyres can hold.
		var a_lat := full * speed
		_check("full lock lateral g at %d m/s" % int(speed), a_lat / 9.81, 0.8, 3.2)


func _turning_circle(id: String) -> void:
	var b := _car(id, 8.0)
	var c := _controls(0.3, 1.0)
	for i in 180:
		b.step(DT, c, _pad)
	var r := absf(b.forward_speed / maxf(absf(b.yaw_rate), 1e-4))
	_check("turning radius at full lock, m", r, 3.5, 14.0, "%.1f")


func _drift(id: String) -> void:
	var b := _car(id, 42.0)
	# Turn in, then a handbrake tap.
	for i in 20:
		b.step(DT, _controls(1.0, 1.0), _pad)
	for i in 10:
		b.step(DT, _controls(1.0, 1.0, 0.0, true), _pad)
	var entered := b.drifting
	var max_angle := 0.0
	# Reference: the same car driving straight from the same speed and gear.
	var ref := _car(id, b.speed)
	ref.gear = b.gear
	for i in 120:
		b.step(DT, _controls(1.0, 0.7), _pad)
		ref.step(DT, _controls(1.0, 0.0), _pad)
		max_angle = maxf(max_angle, absf(rad_to_deg(b.slip)))
	_check("drift entered by handbrake tap", 1.0 if entered else 0.0, 1.0, 1.0, "%.0f")
	_check("drift angle while held, deg", max_angle, 12.0, 45.0, "%.1f")
	_check("2 s drift speed / straight speed", b.speed / ref.speed, 0.8, 1.0)
	# Straighten up: the drift ends and the car settles without spinning.
	var t := 0.0
	while b.drifting and t < 3.0:
		b.step(DT, _controls(0.6, 0.0), _pad)
		t += DT
	_check("drift exit after straightening, s", t, 0.0, 2.0)
	for i in 60:
		b.step(DT, _controls(0.6, 0.0), _pad)
	_check("slip 1 s after exit, deg", absf(rad_to_deg(b.slip)), 0.0, 4.0, "%.1f")


func _brake_drift(id: String) -> void:
	var b := _car(id, 48.0)
	var braking := _controls(0.0, -1.0, 1.0)
	braking.analog = false
	for i in 24:
		b.step(DT, braking, _pad)
	_check("drift before brake release", float(b.drifting), 1.0, 1.0)
	_check("off-throttle left slide, deg", -rad_to_deg(b.slip), 8.0, 45.0)
	for i in 30:
		b.step(DT, _controls(0.0, -1.0), _pad)
	_check("coasting drift after release", float(b.drifting), 1.0, 1.0)
	_check("unpowered drift charge", b.drift_charge, 0.0, 0.0)

	# A sustained hard stop should end the slide without starting another.
	var stop := _car(id, 60.0)
	for i in 60:
		stop.step(DT, braking, _pad)
	_check("held brake ends drift", float(stop.drifting), 0.0, 0.0)
	stop.step(DT, _controls(0.0, -1.0), _pad)
	stop.step(DT, braking, _pad)
	_check("fresh brake press starts drift", float(stop.drifting), 1.0, 1.0)

	var slow := _car(id, 25.0)
	var gentle := _car(id, 48.0)
	var ai := _car(id, 48.0)
	ai.brake_drift = false
	for i in 24:
		slow.step(DT, braking, _pad)
		gentle.step(DT, _controls(0.0, 0.3, 1.0), _pad)
		ai.step(DT, braking, _pad)
	_check("slow braking drift", float(slow.drifting), 0.0, 0.0)
	_check("gentle turn braking drift", float(gentle.drifting), 0.0, 0.0)
	_check("AI braking drift", float(ai.drifting), 0.0, 0.0)


func _straight(id: String) -> void:
	var b := _car(id, 30.0)
	var h0 := b.heading
	for i in 600:
		b.step(DT, _controls(1.0, 0.0), _pad)
	_check("heading change over 10 s straight, deg", absf(rad_to_deg(wrapf(b.heading - h0, -PI, PI))), 0.0, 0.5, "%.2f")
	# After a full-lock turn at speed, letting go settles the yaw quickly.
	var t := _car(id, 40.0)
	for i in 60:
		t.step(DT, _controls(0.6, 1.0), _pad)
	var settle := 0.0
	while absf(t.yaw_rate) > 0.05 and settle < 2.0:
		t.step(DT, _controls(0.6, 0.0), _pad)
		settle += DT
	_check("yaw settles after release, s", settle, 0.0, 0.8)


## Compare the direction of travel, not the angle of the bodywork.
func _corner_advantage(id: String) -> void:
	var grip := _car(id, 48.0)
	var slide := _car(id, 48.0)
	for i in 90:
		grip.step(DT, _controls(1.0, 1.0), _pad)
		slide.step(DT, _controls(1.0, 1.0, 0.0, i < 12), _pad)
	var grip_arc := Vector3.FORWARD.angle_to(grip.vel)
	var slide_arc := Vector3.FORWARD.angle_to(slide.vel)
	_check("drift/grip travel angle at turn exit", slide_arc / grip_arc, 1.15, 1.85)
	_check("drift/grip speed at turn exit", slide.speed / grip.speed, 0.90, 1.02)


func _exit_drive(id: String) -> void:
	for clean_exit in [true, false]:
		var b := _car(id, 40.0)
		# Use the brake-stab entry and a left turn to complement the
		# keyboard right-turn handbrake test in input_drive.
		for i in 12:
			b.step(DT, _controls(1.0, -1.0, 0.8), _pad)
		for i in 62:
			b.step(DT, _controls(1.0, -1.0), _pad)
		_check("brake-stab drift charged", b.drift_charge, 1.0, 1.0)
		if not clean_exit:
			b.barrier_contact(b.forward(), 0.1, Vector3.ZERO)
		var boost_time := 0.0
		for i in 100:
			b.step(DT, _controls(1.0, 0.0), _pad)
			if b.exit_drive > 0.0:
				boost_time += DT
		if clean_exit:
			_check("clean exit acceleration, s", boost_time, 0.7, 0.8)
		else:
			_check("wall contact exit acceleration, s", boost_time, 0.0, 0.0)
