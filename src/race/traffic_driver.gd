class_name TrafficDriver
extends RefCounted
## Drives a civilian vehicle in Coast Run: it keeps to its lane at a steady
## cruising speed, eases off for bends and brakes for anything slower in
## front of it. Traffic never races and never moves over to block.

## Lane width on the standard 15 m road. Lanes spread out where the road
## widens toward a fork so traffic follows the outer lanes onto each branch.
const STANDARD_HALF_WIDTH := 7.5
const FOLLOW_GAP := 14.0
const BEND_ACCEL := 7.0

var path: RoadPath
## Lateral offset of the lane, metres on a standard-width road.
var lane := 0.0
## Cruising speed, m/s. Zero parks the vehicle (after the goal).
var cruise := 25.0
var controls := CarBody.Controls.new()


func _init(p_path: RoadPath, p_lane: float, p_cruise: float) -> void:
	path = p_path
	lane = p_lane
	cruise = p_cruise


func think(car: CarBody, others: Array) -> CarBody.Controls:
	var c := controls
	c.clear()
	c.analog = true
	var v := car.forward_speed
	var s := car.hit.s
	var look := clampf(absf(v) * 0.5 + 8.0, 10.0, 30.0)
	var target_s := minf(s + look, path.length)
	var hw := path.half_width[path.sample_index_at(target_s)]
	var lat := lane * maxf(hw / STANDARD_HALF_WIDTH, 1.0)
	var target := path.point_at(target_s, lat)
	c.steer = _pursuit_steer(car, target, v)

	var want := cruise
	var k := absf(path.curvature_at(minf(s + look * 2.0, path.length)))
	if k > 1e-4:
		want = minf(want, sqrt(BEND_ACCEL / k))
	want = minf(want, _follow_speed(car, others))
	if v < want - 0.8:
		c.throttle = clampf((want - v) / 4.0, 0.35, 1.0)
	elif v > want + 0.8:
		c.brake = clampf((v - want) / 5.0, 0.15, 1.0)
	return c


## Pure pursuit toward `target`, scaled to the car's steering authority.
static func _pursuit_steer(car: CarBody, target: Vector3, v: float) -> float:
	var to := target - car.pos
	var fwd := car.forward()
	var rgt := car.right()
	var x := to.x * rgt.x + to.z * rgt.z
	var z := to.x * fwd.x + to.z * fwd.z
	var dist := maxf(Vector2(x, z).length(), 1.0)
	var k := 2.0 * sin(atan2(x, maxf(z, 0.1))) / dist
	var spd := maxf(absf(v), 6.0)
	var kin_max := absf(v) * tan(deg_to_rad(car.spec.steer_low)) / car.spec.wheelbase
	var authority := maxf(minf(kin_max, car.spec.grip * 1.25 / spd), 0.05)
	return clampf(spd * k / authority, -1.0, 1.0)


## Highest speed that keeps a safe gap to the nearest vehicle ahead in this
## lane. Works in world space, so vehicles on a neighbouring stage count too.
func _follow_speed(car: CarBody, others: Array) -> float:
	var fwd := car.forward()
	var rgt := car.right()
	var best := INF
	for o: CarBody in others:
		if o == car:
			continue
		var d := o.pos - car.pos
		var along := d.x * fwd.x + d.z * fwd.z
		var reach := (car.spec.length + o.spec.length) * 0.5
		if along <= 0.0 or along > reach + 45.0:
			continue
		var side := d.x * rgt.x + d.z * rgt.z
		if absf(side) > (car.spec.width + o.spec.width) * 0.5 + 0.6:
			continue
		var gap := along - reach
		var ahead_v := maxf(o.vel.dot(fwd), 0.0)
		best = minf(best, ahead_v + (gap - FOLLOW_GAP) * 0.6)
	return maxf(best, 0.0)
