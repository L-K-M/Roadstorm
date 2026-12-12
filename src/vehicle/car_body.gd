class_name CarBody
extends RefCounted
## Arcade car simulation, stepped at a fixed rate.
##
## The model is deliberately not a rigid body. Heading and velocity are
## separate: steering turns the heading at a speed-limited yaw rate, and tyre
## grip pulls the velocity back in line with the heading at a limited lateral
## acceleration. Plenty of grip means the car carves; reduced grip (drifting,
## sand) lets the velocity lag and the car slides. The road surface supplies
## height and tilt; barriers at the edge of the drivable area push the car
## back and scrub speed according to the impact angle.

enum Surface { ROAD, KERB, SHOULDER, OFFROAD }

const BOOST_SECONDS := 4.0
const GRAVITY := 22.0
const KERB_WIDTH := 1.3
const AIR_THRESHOLD := 0.14
## How much faster than the surface slope implies the car may rise or sink
## while following the ground. A seam or step in the surface is absorbed by
## the snap instead of becoming a launch.
const GROUND_VY_MARGIN := 3.0
const REVERSE_DELAY := 0.3
const REVERSE_MAX := 9.0
const IDLE_RPM := 900.0
const REDLINE_RPM := 7600.0
const SHIFT_TIME := 0.16
## Yaw correction per radian of slip while gripping, 1/s.
const GRIP_STABILITY := 3.0
## Minimum sustained change of travel direction to earn exit acceleration.
const DRIFT_CHARGE_ARC := deg_to_rad(30.0)
const EXIT_DRIVE_TIME := 0.75

class Controls:
	extends RefCounted
	var steer := 0.0
	var throttle := 0.0
	var brake := 0.0
	var handbrake := false
	var hold_stop := false
	var boost := false
	var shift_up := false
	var shift_down := false
	## Steering already smoothed by the input source (analog sticks, AI).
	var analog := false

	func clear() -> void:
		steer = 0.0
		throttle = 0.0
		brake = 0.0
		handbrake = false
		hold_stop = false
		boost = false
		shift_up = false
		shift_down = false


## Per-tick forces supplied by an optional race ruleset. The base car
## and the car's resource (shared with its opponents) stay unchanged.
class Modifiers:
	var thrust := 0.0
	var grip := 1.0
	var gravity := 1.0
	var all_terrain := false
	var glide := false
	var phase := false

	func reset() -> void:
		thrust = 0.0
		grip = 1.0
		gravity = 1.0
		all_terrain = false
		glide = false
		phase = false


var modifiers: Modifiers
var spec: CarSpec
var manual := false

var pos := Vector3.ZERO
var heading := 0.0
var vel := Vector3.ZERO
var yaw_rate := 0.0
var grounded := true
var gear := 1
var rpm := IDLE_RPM
var steer := 0.0
var throttle := 0.0
var brake := 0.0
var drifting := false
var drift_dir := 0.0
var drift_charge := 0.0
var exit_drive := 0.0
var slip := 0.0
var boost := 0.0
var boosting := false
var _depleted := false
var jumping := false
var surface := Surface.ROAD
var up := Vector3.UP
var road_index := -1
var hit := RoadPath.Hit.new()
## Strength of the latest barrier impact (m/s into the wall), cleared each tick.
var impact := 0.0
## Includes glancing overlaps that separate without a closing-speed impulse.
var vehicle_contact := false
var impact_point := Vector3.ZERO
## 0..1 while scraping along a barrier.
var scraping := 0.0
var landing := 0.0
var wheel_spin := 0.0
var body_roll := 0.0
var body_pitch := 0.0
var shift_timer := 0.0
var air_time := 0.0
var speed := 0.0
var forward_speed := 0.0
var lateral_speed := 0.0
## Seconds the car has been nearly stopped against something.
var stuck_time := 0.0
## Whether braking into a turn starts a drift. Off for AI and
## traffic, whose braking in corners is not meant as a drift request.
var brake_drift := true

var _stop_time := 0.0
var _brake_drift_used := false
var _drift_calm := 0.0
var _drift_age := 0.0
var _vy := 0.0


func setup(p_spec: CarSpec, transform: Transform3D, path: RoadPath) -> void:
	spec = p_spec
	pos = transform.origin
	var f := -transform.basis.z
	heading = atan2(f.x, -f.z)
	vel = Vector3.ZERO
	grounded = true
	jumping = false
	air_time = 0.0
	_vy = 0.0
	yaw_rate = 0.0
	steer = 0.0
	boost = 0.0
	boosting = false
	_depleted = false
	scraping = 0.0
	road_index = path.project(pos, -1, hit)
	pos.y = hit.height
	up = hit.up
	gear = 1
	rpm = IDLE_RPM


func forward() -> Vector3:
	return Vector3(sin(heading), 0.0, -cos(heading))


func right() -> Vector3:
	return Vector3(cos(heading), 0.0, sin(heading))


func max_gear() -> int:
	return spec.gears


## Speed at which gear `g` hits the limiter.
func gear_top(g: int) -> float:
	var n := float(spec.gears)
	return spec.top_speed * 1.04 * pow(float(g) / n, 0.78)


func jump(lift: float) -> void:
	_vy = _surface_vy() + lift
	grounded = false
	jumping = true
	drifting = false
	air_time = 0.0


## Change the road frame without resetting the drivetrain or the boost tank.
## RaceWorld still sees the old last_s, including when a fold crosses the line.
func fold_to(path: RoadPath, s: float, lat: float) -> void:
	pos = path.point_at(s, lat)
	road_index = path.project(pos, path.sample_index_at(s), hit)
	var dir := hit.fwd
	heading = atan2(dir.x, -dir.z)
	up = hit.up
	vel = forward() * speed
	forward_speed = speed
	pos.y = hit.height
	grounded = true
	jumping = false
	drifting = false
	slip = 0.0
	lateral_speed = 0.0
	yaw_rate = 0.0
	air_time = 0.0
	_vy = _surface_vy()


func step(dt: float, c: Controls, path: RoadPath, draft: float = 0.0, cover: Vector3 = Vector3.ZERO) -> void:
	impact = 0.0
	vehicle_contact = false
	landing = 0.0
	scraping = maxf(scraping - dt * 4.0, 0.0)
	var fwd := forward()
	var rgt := right()
	var v_f := vel.x * fwd.x + vel.z * fwd.z
	var v_l := vel.x * rgt.x + vel.z * rgt.z
	speed = Vector2(vel.x, vel.z).length()

	# Steering: digital input ramps in, and centres faster than it turns.
	var target := clampf(c.steer, -1.0, 1.0)
	if c.analog:
		steer = move_toward(steer, target, dt * 8.0)
	else:
		var ramp := lerpf(3.4, 2.1, clampf(speed / 60.0, 0.0, 1.0))
		if absf(target) < absf(steer) or signf(target) != signf(steer):
			ramp = 6.0
		steer = move_toward(steer, target, ramp * dt)
	throttle = c.throttle
	brake = c.brake

	# Surface under the car.
	road_index = path.project(pos, road_index, hit)
	var alat := absf(hit.lat)
	var grip_mul := 1.0
	var drag_extra := 0.0
	var on_cut := hit.flags & RoadPath.Flag.CUT and hit.lat * path.cut_side > hit.half_width + KERB_WIDTH
	if on_cut or (hit.flags & RoadPath.Flag.DIRT and alat <= hit.half_width):
		surface = Surface.OFFROAD
		grip_mul = 0.91
		drag_extra = 0.8
	elif alat <= hit.half_width + 0.3:
		surface = Surface.ROAD
	elif alat <= hit.half_width + KERB_WIDTH:
		surface = Surface.KERB
		grip_mul = 0.95
	else:
		surface = Surface.SHOULDER
		grip_mul = 0.72
		drag_extra = 0.035 * speed + 1.5

	if grounded and surface <= Surface.KERB:
		grip_mul *= RaceWeather.grip(cover, hit)
	if grounded and hit.flags & RoadPath.Flag.FORD:
		drag_extra += speed * 0.09
		grip_mul *= 0.94

	var glide := modifiers != null and modifiers.glide
	if modifiers != null:
		if modifiers.all_terrain:
			drag_extra = 0.0
			grip_mul = 1.0
		grip_mul *= modifiers.grip

	_update_gearbox(dt, c, v_f)
	if not c.boost:
		_depleted = false
	boosting = c.boost and not _depleted and boost > 0.0 and throttle > 0.4 and brake < 0.1 and gear > 0 \
		and not c.handbrake and v_f > 2.0 and scraping <= 0.0

	# Longitudinal forces.
	var a := 0.0
	if gear > 0:
		var drive_speed := speed if drifting else v_f
		a += throttle * (_drive_accel(drive_speed) + _resistance(v_f))
		# Reduced drag in a rival's wake lets a car close even on a flat-out
		# straight. The overspeed bleeds off progressively after pulling out.
		if draft > 0.0 and c.brake == 0.0 and (not manual or speed < gear_top(gear)):
			a += throttle * 5.5 * draft
		if modifiers != null and brake < 0.1 and not c.handbrake:
			a += modifiers.thrust * throttle * (1.0 - smoothstep(spec.top_speed + 14.0, spec.top_speed + 32.0, speed))
		if boosting:
			var burn := minf(dt, boost * BOOST_SECONDS)
			boost = maxf(0.0, boost - burn / BOOST_SECONDS)
			_depleted = boost <= 0.0
			a += 19.0 * burn / dt
		a -= maxf(speed - spec.top_speed, 0.0) * 0.8
		if exit_drive > 0.0:
			if surface > Surface.KERB or brake > 0.1 or c.handbrake or not grounded:
				exit_drive = 0.0
			else:
				var limit := minf(spec.top_speed, gear_top(gear)) if manual else spec.top_speed
				a += throttle * minf(9.0, maxf(limit - speed, 0.0) / dt)
				exit_drive = maxf(exit_drive - dt, 0.0)
		if brake > 0.0 and v_f > 0.2:
			a -= brake * spec.brake
	else:
		# Reverse: the brake pedal drives backwards, throttle stops.
		if brake > 0.0 and v_f > -REVERSE_MAX:
			a -= brake * 5.0
		if throttle > 0.0 and v_f < -0.2:
			a += throttle * spec.brake
	if c.handbrake and absf(v_f) > 0.5:
		a -= signf(v_f) * 4.0
	# Air drag and rolling resistance. Full throttle cancels them (see
	# _drive_accel), so top speed is exactly spec.top_speed on the flat.
	a -= _resistance(v_f)
	a -= signf(v_f) * drag_extra
	# Gravity along the slope (horizontal approximation).
	if grounded and absf(hit.up.y) > 0.3:
		var dh := -(hit.up.x * fwd.x + hit.up.z * fwd.z) / hit.up.y
		a -= GRAVITY * 0.45 * dh
	var new_vf := v_f + a * dt
	# Hold a parked car on a grade without engaging reverse.
	if grounded and c.hold_stop and speed < 0.8:
		new_vf = 0.0
	# Braking and drag never reverse the direction of travel by themselves.
	if gear > 0 and v_f >= 0.0 and new_vf < 0.0 and throttle <= 0.0:
		new_vf = 0.0
	if gear < 0 and v_f <= 0.0 and new_vf > 0.0:
		new_vf = 0.0
	v_f = new_vf

	# Yaw. Full lock asks for slightly more than the tyres can give at speed,
	# so steering stays proportional at every speed instead of saturating.
	var a_lat := spec.grip * grip_mul
	var speed_ref := maxf(absf(v_f), 6.0)
	var kin_max := absf(v_f) * tan(deg_to_rad(spec.steer_low)) / spec.wheelbase
	var authority := minf(kin_max, a_lat * 1.25 / speed_ref)
	var yaw_target := steer * authority * signf(v_f)
	var yaw_limit := a_lat * 1.12 / speed_ref
	var response := spec.yaw_response
	var nose := atan2(-v_l, maxf(absf(v_f), 1.0))
	_update_drift(dt, c, v_f, nose)
	var drift_turn := 0.0
	if drifting:
		var into := steer * drift_dir
		# Rotate the travel vector around the bend independently of the nose.
		# Easing the stick opens the radius while the body unwinds.
		var commitment := clampf(into, 0.0, 1.0)
		drift_turn = drift_dir * a_lat * spec.drift_grip * 1.85 * commitment / maxf(speed, 8.0)
		var desired := drift_dir * deg_to_rad(spec.drift_angle) * commitment
		yaw_target = drift_turn + 6.0 * (desired - nose)
		if grounded and surface <= Surface.KERB and throttle > 0.4:
			drift_charge = minf(1.0, drift_charge + absf(drift_turn) * dt / DRIFT_CHARGE_ARC)
		else:
			drift_charge = 0.0
		response *= 0.9
	else:
		yaw_target = clampf(yaw_target, -yaw_limit, yaw_limit)
		# Gripping: the nose leads the velocity by a few degrees at the
		# limit; this keeps that slip angle bounded instead of building up.
		yaw_target -= nose * GRIP_STABILITY
	if not grounded and not glide:
		yaw_target = yaw_rate
	yaw_rate = lerpf(yaw_rate, yaw_target, 1.0 - exp(-response * dt))
	# World velocity before the car rotates: the body turns, the velocity
	# does not, and only the tyres pull it back in line below.
	var hv := fwd * v_f + rgt * v_l
	heading = wrapf(heading + yaw_rate * dt, -PI, PI)

	fwd = forward()
	rgt = right()
	if grounded and drifting:
		var travel := vel.normalized().rotated(Vector3.UP, -drift_turn * dt)
		var scrub := absf(drift_turn) * speed * (1.0 - spec.drift_carry) * 0.13
		hv = travel * maxf(speed + (a - scrub) * dt, 0.0)
	v_f = hv.dot(fwd)
	v_l = hv.dot(rgt)
	if (grounded or glide) and not drifting:
		var lat_grip := a_lat
		if c.handbrake:
			lat_grip *= 0.6
		v_l = move_toward(v_l, 0.0, lat_grip * dt)
		# Tyre scrub while sliding.
		v_f -= signf(v_f) * absf(v_l) * 0.25 * dt
	vel = Vector3(fwd.x * v_f + rgt.x * v_l, 0.0, fwd.z * v_f + rgt.z * v_l)
	forward_speed = v_f
	lateral_speed = v_l
	slip = atan2(-v_l, maxf(absf(v_f), 1.0))

	# Move horizontally, then settle onto the surface.
	var old_y := pos.y
	var old_s := hit.s
	pos.x += vel.x * dt
	pos.z += vel.z * dt
	road_index = path.project(pos, road_index, hit)
	var ground := hit.height
	var y_pred := old_y + _vy * dt - GRAVITY * dt * dt
	if grounded:
		if old_s < path.jump_s and hit.s >= path.jump_s and absf(hit.lat - path.jump_lat) <= RoadPath.PAD_HALF_WIDTH \
				and vel.dot(hit.fwd) >= 24.0:
			_vy = _surface_vy() + clampf(speed * 0.18, 7.0, 12.0)
			grounded = false
			jumping = true
			air_time = 0.0
		elif y_pred > ground + AIR_THRESHOLD and _vy > 2.0:
			grounded = false
			air_time = 0.0
		else:
			pos.y = ground
			var slope_vy := _surface_vy()
			_vy = clampf((ground - old_y) / dt, slope_vy - GROUND_VY_MARGIN, slope_vy + GROUND_VY_MARGIN)
	if not grounded:
		_vy -= GRAVITY * dt * (modifiers.gravity if glide else 1.0)
		pos.y = old_y + _vy * dt
		# Leave room for the car and follow camera under tunnel roofs.
		if glide and pos.y > ground + 3.8:
			pos.y = ground + 3.8
			_vy = minf(_vy, _surface_vy())
		air_time += dt
		if pos.y <= ground:
			jumping = false
			landing = clampf(-_vy / 12.0, 0.0, 1.0)
			pos.y = ground
			grounded = true
			_vy = 0.0
	up = up.lerp(hit.up, 1.0 - exp(-12.0 * dt)).normalized() if grounded else up

	_resolve_barriers()

	# Visual body motion.
	var roll_target := clampf(-yaw_rate * speed * 0.0042 - v_l * 0.012, -0.12, 0.12)
	var pitch_target := clampf(a * -0.006, -0.07, 0.07)
	if jumping:
		pitch_target = clampf(_vy / 65.0, -0.18, 0.18)
	body_roll = lerpf(body_roll, roll_target, 1.0 - exp(-8.0 * dt))
	body_pitch = lerpf(body_pitch, pitch_target, 1.0 - exp(-6.0 * dt))
	wheel_spin = wrapf(wheel_spin + v_f / 0.34 * dt, -TAU * 100.0, TAU * 100.0)
	speed = Vector2(vel.x, vel.z).length()
	if speed < 1.0 and (throttle > 0.5 or brake > 0.5):
		stuck_time += dt
	else:
		stuck_time = 0.0


## Resolve contacts first. Continuous skills only refill between burns.
func earn_boost(dt: float, draft: float) -> void:
	if boosting or vehicle_contact or scraping > 0.0 or vel.dot(hit.fwd) < 16.0:
		return
	var rate := 0.0
	if jumping:
		rate = 0.32
	elif grounded and surface != Surface.SHOULDER:
		if drifting and absf(slip) > 0.15 and throttle > 0.4:
			rate = 0.24 * absf(steer)
		else:
			rate = draft * 0.22
	boost = minf(1.0, boost + dt * rate)


func _resistance(v_f: float) -> float:
	return 0.0004 * v_f * absf(v_f) + signf(v_f) * 0.25


func _drive_accel(v_f: float) -> float:
	var x := clampf(v_f / spec.top_speed, 0.0, 1.2)
	var base := spec.accel * maxf(1.0 - pow(x, spec.accel_curve), 0.0)
	if shift_timer > 0.0:
		base *= 0.25
	if manual:
		# Lugging in too high a gear, and the limiter in too low a gear.
		var top := gear_top(gear)
		var r := clampf(absf(v_f) / top, 0.0, 1.0)
		if r > 0.995:
			return 0.0
		if gear > 1 and r < 0.42:
			base *= lerpf(0.35, 1.0, r / 0.42)
		elif r > 0.6:
			# Revving out in a lower gear pulls a little harder.
			base *= 1.0 + (r - 0.6) * 0.15 * float(spec.gears - gear)
	return base


func _update_gearbox(dt: float, c: Controls, v_f: float) -> void:
	shift_timer = maxf(shift_timer - dt, 0.0)
	# Reverse engagement: hold the brake while stopped.
	if gear > 0:
		if absf(v_f) < 0.6 and c.brake > 0.5 and c.throttle < 0.1:
			_stop_time += dt
			if _stop_time > REVERSE_DELAY:
				gear = -1
				_stop_time = 0.0
		else:
			_stop_time = 0.0
	elif c.throttle > 0.1 and v_f > -1.0:
		gear = 1
	if gear > 0:
		if manual:
			if c.shift_up and gear < spec.gears:
				gear += 1
				shift_timer = SHIFT_TIME
			elif c.shift_down and gear > 1:
				gear -= 1
				shift_timer = SHIFT_TIME * 0.5
		else:
			var r := absf(v_f) / gear_top(gear)
			if r > 0.93 and gear < spec.gears and shift_timer <= 0.0:
				gear += 1
				shift_timer = SHIFT_TIME
			elif gear > 1 and absf(v_f) / gear_top(gear - 1) < 0.72 and shift_timer <= 0.0:
				gear -= 1
				shift_timer = SHIFT_TIME * 0.5
	var ratio := 0.0
	if gear > 0:
		ratio = clampf(absf(v_f) / gear_top(gear), 0.0, 1.0)
	else:
		ratio = clampf(absf(v_f) / REVERSE_MAX, 0.0, 1.0)
	var target_rpm := lerpf(IDLE_RPM + 900.0, REDLINE_RPM, ratio)
	if absf(v_f) < 2.0:
		target_rpm = lerpf(IDLE_RPM, 4200.0, throttle)
	if not grounded:
		target_rpm = lerpf(target_rpm, REDLINE_RPM, throttle * 0.6)
	if drifting and throttle > 0.5:
		target_rpm = minf(target_rpm + 900.0, REDLINE_RPM)
	rpm = lerpf(rpm, target_rpm, 1.0 - exp(-14.0 * dt))


func _update_drift(dt: float, c: Controls, v_f: float, nose: float) -> void:
	var spd := v_f
	# Let steering build under braking, but don't retrigger after a hard stop
	# or countersteer until the driver releases the pedal.
	var braking := c.brake > 0.5
	if not braking:
		_brake_drift_used = false
	elif drifting:
		_brake_drift_used = true

	if not drifting:
		var brake_entry := braking and brake_drift and not _brake_drift_used
		if c.handbrake and spd > 12.0 and absf(c.steer) > 0.2 and grounded:
			_start_drift(signf(c.steer))
		elif brake_entry and grounded and spd > 26.0 and absf(steer) > 0.45 and steer * c.steer > 0.0:
			_brake_drift_used = true
			_start_drift(signf(steer))
		return

	_drift_age += dt
	var angle_deg := rad_to_deg(nose * drift_dir)
	var counter := steer * drift_dir < -0.5
	if absf(c.steer) < 0.12 and angle_deg < 6.0 and _drift_age > 0.4:
		_drift_calm += dt
	else:
		_drift_calm = 0.0
	if _drift_calm > 0.16 and absf(nose) < deg_to_rad(8.0) and not c.handbrake:
		if drift_charge >= 1.0 and spd > 16.0 and grounded and surface <= Surface.KERB and c.brake < 0.1 and c.throttle > 0.4:
			exit_drive = EXIT_DRIVE_TIME
		drifting = false
	elif spd < 11.0 or counter or angle_deg < -10.0:
		drifting = false
	elif c.brake > 0.7 and c.throttle < 0.1 and _drift_age > 0.5:
		drifting = false


func _start_drift(dir: float) -> void:
	if dir == 0.0:
		return
	drifting = true
	drift_charge = 0.0
	exit_drive = 0.0
	drift_dir = dir
	_drift_age = 0.0
	_drift_calm = 0.0
	yaw_rate += dir * 0.6


## Vertical speed of a point moving with the car's horizontal velocity over
## the (banked, sloped) surface plane under it.
func _surface_vy() -> float:
	var n := hit.up
	if n.y < 0.2:
		return 0.0
	return -(n.x * vel.x + n.z * vel.z) / n.y


func _resolve_barriers() -> void:
	var half := spec.width * 0.5
	var lim_r := hit.wall_r - half
	var lim_l := -(hit.wall_l - half)
	var n := Vector3.ZERO
	var pen := 0.0
	if hit.lat > lim_r:
		n = hit.right_h
		pen = hit.lat - lim_r
	elif hit.lat < lim_l:
		n = -hit.right_h
		pen = lim_l - hit.lat
	else:
		return
	barrier_contact(n, pen, hit.fwd)


## Answers a barrier hit: moves the car `pen` metres back out along `n` (the
## horizontal direction into the barrier), bounces and scrubs the speed into
## it, and turns the nose toward `along` (the barrier's direction). A zero
## `along` is a head-on hit on the end of a barrier: the car stops against
## it, without a bounce, and keeps its heading.
func barrier_contact(n: Vector3, pen: float, along: Vector3) -> void:
	drift_charge = 0.0
	exit_drive = 0.0
	pos -= n * pen
	# A widening divider can scrape the flank even with no normal speed.
	scraping = 1.0
	impact_point = pos + n * spec.width * 0.5
	var vn := vel.dot(n)
	if vn <= 0.0:
		return
	var spd := maxf(Vector2(vel.x, vel.z).length(), 0.1)
	var angle := vn / spd
	# Remove the normal component with a small bounce, and scrub along the wall.
	vel -= n * vn * (1.0 if along == Vector3.ZERO else 1.3)
	var scrub := clampf(angle * 1.1, 0.02, 0.85)
	vel *= 1.0 - scrub
	impact = vn
	# The point of the body's outline that meets the barrier.
	var reach := absf(n.dot(forward())) * spec.length * 0.5 + absf(n.dot(right())) * spec.width * 0.5
	impact_point = pos + n * reach
	if along == Vector3.ZERO:
		yaw_rate *= 0.5
		return
	# Turn the nose to run along the barrier.
	var along_h := atan2(along.x, -along.z)
	var fwd_dot := forward().dot(Vector3(along.x, 0.0, along.z).normalized())
	if fwd_dot < 0.0:
		along_h = wrapf(along_h + PI, -PI, PI)
	var diff := wrapf(along_h - heading, -PI, PI)
	heading = wrapf(heading + diff * clampf(angle * 1.4, 0.05, 0.6), -PI, PI)
	yaw_rate *= 0.5
	if vn > 7.0:
		drifting = false


func transform() -> Transform3D:
	var fwd := forward()
	var u := up
	var r := fwd.cross(u).normalized()
	var f := u.cross(r).normalized()
	var b := Basis(r, u, -f)
	b = b * Basis(Vector3.FORWARD, body_roll) * Basis(Vector3.RIGHT, body_pitch)
	return Transform3D(b, pos)


## Fraction of the rev range, for gauges and sound.
func rpm_ratio() -> float:
	return clampf((rpm - IDLE_RPM) / (REDLINE_RPM - IDLE_RPM), 0.0, 1.0)


## Pushes this car and `other` apart and exchanges momentum.
## Resolves contact with another vehicle. Each body is a capsule along its
## heading (radius half the width, ends at the bumpers), so long trucks and
## short hatchbacks both collide where they look solid. Returns the closing
## speed of the impact (0 without contact).
func collide(other: CarBody) -> float:
	if (modifiers != null and modifiers.phase) or (other.modifiers != null and other.modifiers.phase):
		return 0.0
	var d := other.pos - pos
	var reach := (spec.length + other.spec.length) * 0.5 + 0.5
	if jumping or other.jumping:
		if absf((pos.y - hit.height) - (other.pos.y - other.hit.height)) > 2.8:
			return 0.0
	if d.x * d.x + d.z * d.z > reach * reach:
		return 0.0
	var ra := spec.width * 0.5
	var rb := other.spec.width * 0.5
	var fa := forward() * maxf(spec.length * 0.5 - ra, 0.0)
	var fb := other.forward() * maxf(other.spec.length * 0.5 - rb, 0.0)
	var pair := _closest_on_segments(
		Vector2(pos.x - fa.x, pos.z - fa.z), Vector2(pos.x + fa.x, pos.z + fa.z),
		Vector2(other.pos.x - fb.x, other.pos.z - fb.z), Vector2(other.pos.x + fb.x, other.pos.z + fb.z))
	var delta: Vector2 = pair[1] - pair[0]
	var sep := delta.length()
	var r := ra + rb
	if sep >= r:
		return 0.0
	var nrm := Vector3(delta.x, 0.0, delta.y)
	if sep > 1e-4:
		nrm /= sep
	else:
		# The centre lines cross (a deep overlap, or a car placed on another):
		# push apart along the line between the centres.
		nrm = Vector3(d.x, 0.0, d.z)
		nrm = nrm.normalized() if nrm.length_squared() > 1e-6 else right()
	drift_charge = 0.0
	exit_drive = 0.0
	vehicle_contact = true
	other.vehicle_contact = true
	other.drift_charge = 0.0
	other.exit_drive = 0.0
	var overlap := r - sep
	var wa := other.spec.mass / (spec.mass + other.spec.mass)
	var wb := 1.0 - wa
	pos -= nrm * overlap * wa
	other.pos += nrm * overlap * wb
	var rel := (other.vel - vel).dot(nrm)
	if rel >= 0.0:
		return 0.0
	var j := -rel * 1.25
	vel -= nrm * j * wa
	other.vel += nrm * j * wb
	# A small spin, so bumps feel physical.
	var side_a := right().dot(nrm)
	var side_b := other.right().dot(-nrm)
	yaw_rate -= side_a * j * wa * 0.05
	other.yaw_rate -= side_b * j * wb * 0.05
	return -rel


## Closest points between segments p1-q1 and p2-q2 (Ericson, Real-Time
## Collision Detection 5.1.9). Returns [point on first, point on second].
static func _closest_on_segments(p1: Vector2, q1: Vector2, p2: Vector2, q2: Vector2) -> Array:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-6 and e <= 1e-6:
		return [p1, p2]
	if a <= 1e-6:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-6:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			if denom > 1e-6:
				s = clampf((b * f - c * e) / denom, 0.0, 1.0)
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return [p1 + d1 * s, p2 + d2 * t]
