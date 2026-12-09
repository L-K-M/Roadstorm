class_name AIDriver
extends RefCounted
## Drives a CarBody along a RacingLine with pure-pursuit steering, a speed
## target from the line's profile, simple overtaking and stuck recovery.

var line: RacingLine
var path: RoadPath
## Multiplies the target speed. 1.0 drives the line at the reference grip.
var skill := 1.0
## Set by the race each tick to keep the pack close to the player.
var catch_up := 1.0
## Personal lateral preference, metres.
var lane_bias := 0.0
var controls := CarBody.Controls.new()

var _avoid := 0.0
var _avoid_hold := 0.0
var _stuck := 0.0
var _reverse_time := 0.0
var _wobble := 0.0
var _phase := 0.0


func _init(p_line: RacingLine, p_skill: float, p_bias: float, seed_phase: float) -> void:
	line = p_line
	path = p_line.path
	skill = p_skill
	lane_bias = p_bias
	_phase = seed_phase


func think(car: CarBody, others: Array, dt: float) -> CarBody.Controls:
	var c := controls
	c.clear()
	c.analog = true
	var v := car.forward_speed
	var s := car.hit.s

	# Recover when pinned against a barrier.
	if _reverse_time > 0.0:
		_reverse_time -= dt
		c.brake = 1.0
		var lat := car.hit.lat
		c.steer = clampf(lat * 0.3, -1.0, 1.0)
		return c
	if absf(v) < 2.0:
		_stuck += dt
		if _stuck > 1.6:
			_stuck = 0.0
			_reverse_time = 1.1
	else:
		_stuck = 0.0

	_update_avoidance(car, others, dt)
	_wobble += dt
	var look := clampf(absf(v) * 0.42 + 7.0, 9.0, 34.0)
	var target_s := s + look
	var hw := path.half_width[path.sample_index_at(target_s)]
	var lat_target := line.offset_at(target_s) + lane_bias + _avoid + sin(_wobble * 0.37 + _phase) * 0.4
	lat_target = clampf(lat_target, -hw + 1.3, hw - 1.3)
	var target := path.point_at(target_s, lat_target)
	var to := target - car.pos
	var fwd := car.forward()
	var rgt := car.right()
	var x := to.x * rgt.x + to.z * rgt.z
	var z := to.x * fwd.x + to.z * fwd.z
	var dist := maxf(Vector2(x, z).length(), 1.0)
	var alpha := atan2(x, maxf(z, 0.1))
	var k := 2.0 * sin(alpha) / dist
	var spd := maxf(absf(v), 6.0)
	var kin_max := absf(v) * tan(deg_to_rad(car.spec.steer_low)) / car.spec.wheelbase
	var authority := maxf(minf(kin_max, car.spec.grip * 1.25 / spd), 0.05)
	c.steer = clampf(spd * k / authority, -1.0, 1.0)

	var want := line.min_speed_ahead(s, maxf(v * 0.6, 10.0)) * skill * catch_up
	if v < want - 1.0:
		c.throttle = 1.0
	elif v > want + 1.5:
		c.brake = clampf((v - want) / 6.0, 0.2, 1.0)
	else:
		c.throttle = 0.55
	# Off the racing surface: ease off so the car does not plough sideways.
	if absf(car.hit.lat) > car.hit.half_width + 1.0 and v > 30.0:
		c.throttle *= 0.6
	return c


func _update_avoidance(car: CarBody, others: Array, dt: float) -> void:
	_avoid_hold -= dt
	var best_gap := INF
	var block_lat := 0.0
	for o: CarBody in others:
		if o == car:
			continue
		var gap := path.delta_s(car.hit.s, o.hit.s)
		var closing := car.forward_speed - o.forward_speed
		# Look further ahead when closing fast (slow traffic in Coast Run).
		if gap <= 0.0 or gap > maxf(26.0, closing * 1.6):
			continue
		var dlat := o.hit.lat - (car.hit.lat)
		if absf(dlat) > (car.spec.width + o.spec.width) * 0.5 + 0.7:
			continue
		if closing < 0.5 and gap > 8.0:
			continue
		if gap < best_gap:
			best_gap = gap
			block_lat = o.hit.lat
	if best_gap < INF:
		var hw := car.hit.half_width
		var room_left := block_lat + hw
		var room_right := hw - block_lat
		var want := 3.2 if room_right > room_left else -3.2
		if _avoid_hold <= 0.0 or signf(want) != signf(_avoid):
			_avoid = want
		_avoid_hold = 0.9
	elif _avoid_hold <= 0.0:
		_avoid = move_toward(_avoid, 0.0, dt * 1.5)
