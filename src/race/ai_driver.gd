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

## Clearance kept beside a car being passed, beyond both half widths.
const PASS_MARGIN := 0.9
## Seconds a pass keeps its side after the blocker drops out of view.
const PASS_HOLD := 0.9
## How fast (per second, 0..1) the car moves from its line to the pass
## position; a sudden full swerve at speed slides the car into the wall.
const PASS_EASE := 2.5

## Lateral position to pass at, and how far (0..1) the car has moved from its
## line toward it.
var _avoid_lat := 0.0
var _avoid_mix := 0.0
## Side of the blocker the car passes on (-1 left, 1 right, 0 none).
var _avoid_side := 0.0
var _avoid_hold := 0.0
## The car being passed last tick, and how long the pass side has been
## blocked.
var _block: CarBody
var _side_blocked := 0.0
## A passing position must be clear of cars from this far behind the car
## (alongside it) to this far beyond the blocker, metres.
const SLOT_BEHIND := 6.0
const SLOT_AHEAD := 15.0
## Seconds the pass side must stay blocked before the car tries the other
## side; switching at once made it weave behind two cars side by side. A car
## free to cross that could not stop for a car ahead in its lane does not
## wait.
const SIDE_SWITCH_DELAY := 0.4
## How far (m/s) below a blocker's speed a car level with it slows when its
## pass side is taken. The other side lies across that car, so it must fall
## behind first. think() brakes only above its target speed plus 1.5 m/s,
## so a smaller drop can leave it level.
const LEVEL_DROP_BACK := 3.5
## Bumper room (m) a car needs behind a blocker before it may cross that
## car's tail to the far side; with less it counts as level and drops back,
## except beside the blocker's line when it could not stop for a car ahead
## in its own lane. At equal speeds a crossing from 0.6 m clipped the
## blocker and one from 1.6 m cleared it by 0.24 m.
const CROSS_ROOM := 2.5
## Share of its full braking the AI counts on when judging whether it can
## still sit behind a slower car.
const BRAKE_MARGIN := 0.7
## Speed of a blocker that cannot be passed on either side, else INF.
var _follow_speed := INF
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

	# Recover when pinned against a barrier: after 1.6 s below 2 m/s, back out
	# for 1.1 s.
	if _reverse_time > 0.0:
		_reverse_time -= dt
		c.brake = 1.0
		var lat := car.hit.lat
		c.steer = clampf(lat * 0.3, -1.0, 1.0)
		return c
	_update_avoidance(car, others, dt)
	# A car held behind a blocker it cannot pass (a finite follow speed) is
	# queueing, not stuck: backing out would only drift it into cars behind.
	if absf(v) < 2.0 and is_inf(_follow_speed):
		_stuck += dt
		if _stuck > 1.6:
			_stuck = 0.0
			_reverse_time = 1.1
	else:
		_stuck = 0.0

	_wobble += dt
	var look := clampf(absf(v) * 0.42 + 7.0, 9.0, 34.0)
	var target_s := s + look
	var hw := path.half_width[path.sample_index_at(target_s)]
	var line_lat := line.offset_at(target_s) + lane_bias
	var lat_target := lerpf(line_lat, _avoid_lat, _avoid_mix) + sin(_wobble * 0.37 + _phase) * 0.4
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

	var want := minf(line.min_speed_ahead(s, maxf(v * 0.6, 10.0)) * skill * catch_up, _follow_speed)
	if v < want - 1.0:
		c.throttle = 1.0
	elif v > want + 1.5:
		c.brake = clampf((v - want) / 6.0, 0.2, 1.0)
	elif _follow_speed > 0.0:
		# Hold speed. Behind a stopped car (follow speed 0) the car coasts
		# instead, as this throttle would creep it into that car.
		c.throttle = 0.55
	# Off the racing surface: ease off so the car does not plough sideways.
	if absf(car.hit.lat) > car.hit.half_width + 1.0 and v > 30.0:
		c.throttle *= 0.6
	return c


func _update_avoidance(car: CarBody, others: Array, dt: float) -> void:
	_avoid_hold -= dt
	var best_gap := INF
	var block: CarBody = null
	# Everything a passing position must be clear of: cars beside this one
	# and ahead of it, in any lane.
	var near: Array[CarBody] = []
	var gaps: Array[float] = []
	for o: CarBody in others:
		if o == car or (o.modifiers != null and o.modifiers.phase) or (car.modifiers != null and car.modifiers.phase):
			continue
		var gap := path.delta_s(car.hit.s, o.hit.s)
		var closing := car.forward_speed - o.forward_speed
		# Look further ahead when closing fast (slow traffic in Coast Run).
		var reach := maxf(26.0, closing * 1.6)
		if gap < -SLOT_BEHIND or gap > reach + SLOT_AHEAD:
			continue
		near.push_back(o)
		gaps.push_back(gap)
		if gap <= 0.0 or gap > reach:
			continue
		var dlat := o.hit.lat - car.hit.lat
		if absf(dlat) > (car.spec.width + o.spec.width) * 0.5 + 0.7:
			continue
		# Hysteresis for the car already being passed, so a blocker that is
		# barely closing does not drop in and out from tick to tick.
		var keep := o == _block
		if closing < (-0.5 if keep else 0.5) and gap > (12.0 if keep else 8.0):
			continue
		if gap < best_gap:
			best_gap = gap
			block = o
	_follow_speed = INF
	_block = block
	if block == null:
		_side_blocked = 0.0
		if _avoid_hold <= 0.0:
			_avoid_mix = move_toward(_avoid_mix, 0.0, dt * 0.5)
			if _avoid_mix == 0.0:
				_avoid_side = 0.0
		return
	# Bumper room behind the blocker. Without CROSS_ROOM the car is level with
	# it or too close to cross its tail, so only the near side is open. One
	# exception: still behind the blocker but already beside its line, with a
	# car ahead in its own lane it could not stop for, it crosses, as holding
	# hits that car harder than glancing the blocker's tail. Straight behind
	# the blocker it brakes instead: crossing would not miss that car.
	var room := best_gap - (car.spec.length + block.spec.length) * 0.5
	var clear_behind := room > CROSS_ROOM
	var hold_ok := _can_hold_lane(car, near, gaps)
	var can_cross := clear_behind or (room > 0.0 and not hold_ok and not _in_lane(car, block))
	# Pass beside the blocker on the side nearer the car (the smaller swerve)
	# unless only the other side is free, and keep that side for the rest of
	# the pass so the car does not weave.
	if _avoid_side == 0.0:
		_avoid_side = 1.0 if car.hit.lat > block.hit.lat else -1.0
		_side_blocked = 0.0
		if can_cross and is_nan(_pass_slot(car, block, _avoid_side, best_gap, near, gaps)) \
				and not is_nan(_pass_slot(car, block, -_avoid_side, best_gap, near, gaps)):
			_avoid_side = -_avoid_side
	var lat := _pass_slot(car, block, _avoid_side, best_gap, near, gaps)
	if is_nan(lat):
		_side_blocked += dt
		if can_cross and (_side_blocked >= SIDE_SWITCH_DELAY or not hold_ok):
			lat = _pass_slot(car, block, -_avoid_side, best_gap, near, gaps)
			if not is_nan(lat):
				_avoid_side = -_avoid_side
				_side_blocked = 0.0
	else:
		_side_blocked = 0.0
	if is_nan(lat):
		# No side free (the road edge or other cars): hold the lane and sit
		# behind the blocker until one opens, dropping back first when level.
		lat = car.hit.lat
		_follow_speed = maxf(block.forward_speed - (1.0 if clear_behind else LEVEL_DROP_BACK), 0.0)
	_avoid_lat = lat
	_avoid_mix = move_toward(_avoid_mix, 1.0, dt * PASS_EASE)
	_avoid_hold = PASS_HOLD


## True when the car can hold its lane through SIDE_SWITCH_DELAY: with
## BRAKE_MARGIN of its braking it can still slow to the speed of each car
## ahead in that lane (of `near`, at `gaps` metres) in the room behind it.
func _can_hold_lane(car: CarBody, near: Array[CarBody], gaps: Array[float]) -> bool:
	for i in near.size():
		var o := near[i]
		if gaps[i] <= 0.0 or not _in_lane(car, o):
			continue
		var closing := car.forward_speed - o.forward_speed
		var room := gaps[i] - (car.spec.length + o.spec.length) * 0.5
		if closing > 0.0 and closing * closing / (2.0 * car.spec.brake * BRAKE_MARGIN) >= room:
			return false
	return true


## True when `o` overlaps the lane `car` holds, with the clearance a pass
## slot keeps.
func _in_lane(car: CarBody, o: CarBody) -> bool:
	return absf(o.hit.lat - car.hit.lat) < (car.spec.width + o.spec.width) * 0.5 + 0.5


## Lateral position beside `block` on `side`, or NAN when it is off the road
## or another car (`near`, at `gaps` metres ahead) is in the way there.
func _pass_slot(car: CarBody, block: CarBody, side: float, block_gap: float, near: Array[CarBody], gaps: Array[float]) -> float:
	var lat := block.hit.lat + side * ((car.spec.width + block.spec.width) * 0.5 + PASS_MARGIN)
	if absf(lat) > car.hit.half_width - 1.3:
		return NAN
	for i in near.size():
		var o := near[i]
		if o == block or gaps[i] > block_gap + SLOT_AHEAD:
			continue
		if absf(o.hit.lat - lat) < (car.spec.width + o.spec.width) * 0.5 + 0.5:
			return NAN
	return lat
