extends Node
## Edge cases around the end of a Coast Run stage, driven on autopilot:
## the clock running out on the tick the car reaches a fork or the goal,
## the clock running out before a fork, a car driven at the divider in the
## middle of a fork, and the sky blend between stage looks.

const TICK := RaceWorld.TICK
const MAX_TICKS := 60 * 60 * 8
## Furthest a car may move in a tick beyond what its speed carries it:
## anything more is a jump, not driving.
const MAX_JUMP := 0.5

var _finished := 0
var _checkpoints := 0
## Largest per-tick move beyond the car's speed seen by _step().
var _jump := 0.0


func run(_args: PackedStringArray) -> int:
	var failures := _blend()
	failures += _traffic_passes()
	failures += _time_up_on_fork_tick()
	failures += _time_up_before_fork()
	failures += _time_up_centred()
	failures += _nose_head_on()
	failures += _nose_glance()
	failures += _traffic_at_divider()
	failures += _time_up_on_goal_tick()
	print("coast_edges: %s" % ("PASS" if failures == 0 else "%d failures" % failures))
	return failures


## Mountain seed and band count select a shape: a blend must switch them, not
## pass through every value in between.
func _blend() -> int:
	var a := StageGenerator.stage_theme(0, 0)
	for level in StageGenerator.LEVELS:
		for index in level + 1:
			var b := StageGenerator.stage_theme(level, index)
			if b.sky.seed == a.sky.seed:
				continue
			var early := WorldLook.mix_themes(a, b, 0.3)
			var late := WorldLook.mix_themes(a, b, 0.7)
			if early.sky.seed != a.sky.seed or late.sky.seed != b.sky.seed:
				print("FAIL blend: mountain seed %.2f at 0.3 and %.2f at 0.7 (from %.0f to %.0f)" % [
					early.sky.seed, late.sky.seed, a.sky.seed, b.sky.seed])
				return 1
			print("blend: mountain seed switches from %.0f to %.0f" % [a.sky.seed, b.sky.seed])
			return 0
	print("FAIL blend: no two stages with different mountain seeds")
	return 1


## The clock hits zero on the tick the car crosses into a fork: the
## checkpoint counts and the run goes on.
func _time_up_on_fork_tick() -> int:
	var run := _new_run("LLLL")
	var ok := _drive_until(run, func() -> bool:
		return _crosses_this_tick(run, run.stage.path.length - 0.6))
	if not ok:
		return _fail(run, "fork tick: never reached the fork")
	var stages := run.route.size()
	run.time_left = TICK * 0.5
	run.step_simulation()
	var failures := 0
	if run.time_up or run.route.size() != stages + 1 or _finished != 0:
		print("FAIL fork tick: time_up %s, route %d -> %d stages, %d finishes" % [
			run.time_up, stages, run.route.size(), _finished])
		failures += 1
	else:
		print("fork tick: checkpoint counted, %.1f s on the clock" % run.time_left)
	run.queue_free()
	return failures


## The clock runs out 40 m before a fork at full speed: the car coasts on into
## the branch and stops on the road, not past the end of the stage.
func _time_up_before_fork() -> int:
	var run := _new_run("RRRR")
	var ok := _drive_until(run, func() -> bool: return run.to_stage_end() < 40.0)
	if not ok:
		return _fail(run, "before fork: never reached the fork")
	var speed := run.player.body.speed
	var failures := _coast_down(run, "before fork")
	if failures == 0:
		var b := run.player.body
		print("before fork: time up at %.0f m/s, stopped on '%s' at s %.0f, lat %.1f" % [
			speed, run.stage.def.name, b.hit.s, b.hit.lat])
	run.queue_free()
	return failures


## The clock runs out with the car in the middle of the road 200 m before a
## fork: it coasts past the divider onto a branch without jumping sideways.
func _time_up_centred() -> int:
	var run := _new_run("LLLL")
	var ok := _drive_until(run, func() -> bool: return run.to_stage_end() < 400.0)
	if not ok:
		return _fail(run, "centred: never reached the fork")
	_place(run, 200.0, 0.0, 50.0)
	var failures := _coast_down(run, "centred")
	if failures == 0:
		var b := run.player.body
		print("centred: coasted past the divider onto '%s', stopped at s %.0f, lat %.1f" % [
			run.stage.def.name, b.hit.s, b.hit.lat])
	run.queue_free()
	return failures


## Runs the clock out and coasts for 30 s. The car must roll on into the
## branch and stop on its road, without a checkpoint, time, route entry or
## split, with the distance frozen at TIME UP and without jumping sideways.
func _coast_down(run: CoastRun, what: String) -> int:
	var level := run.stage.level
	var route := run.route.size()
	var splits := run.splits.size()
	run.time_left = 0.001
	_step(run)
	var dist := run.distance()
	var parked_at := Vector3.ZERO
	for i in 60 * 30:
		_step(run)
		if i == 60 * 25:
			parked_at = run.player.body.pos
	var b := run.player.body
	var on_road := absf(b.hit.lat) <= b.hit.half_width and b.hit.s < run.stage.path.length - 1.0
	var problems: Array[String] = []
	if _finished != 1:
		problems.push_back("%d finishes" % _finished)
	if run.stage.level != level + 1:
		problems.push_back("on level %d, not rolled on from %d" % [run.stage.level, level])
	if b.pos.distance_to(parked_at) > 0.1:
		problems.push_back("rolled %.2f m in the last five seconds" % b.pos.distance_to(parked_at))
	if not on_road or b.speed > 0.5:
		problems.push_back("stopped at s %.0f of %.0f, lat %.1f (half width %.1f), speed %.1f" % [
			b.hit.s, run.stage.path.length, b.hit.lat, b.hit.half_width, b.speed])
	if _checkpoints != 0 or run.time_left != 0.0 or run.route.size() != route or run.splits.size() != splits:
		problems.push_back("%d checkpoints, %.1f s left, route %d -> %d, splits %d -> %d after TIME UP" % [
			_checkpoints, run.time_left, route, run.route.size(), splits, run.splits.size()])
	if absf(run.distance() - dist) > 0.01:
		problems.push_back("distance went from %.1f to %.1f m after TIME UP" % [dist, run.distance()])
	if _jump > MAX_JUMP:
		problems.push_back("jumped %.2f m in one tick" % _jump)
	if problems.is_empty():
		return 0
	print("FAIL %s: %s" % [what, ", ".join(problems)])
	return 1


## Driven square at the front of the fork divider: the car stops against it,
## still on the stage, without jumping sideways onto a branch or rolling
## back.
func _nose_head_on() -> int:
	var run := _new_run("LLLL")
	var ok := _drive_until(run, func() -> bool: return run.to_stage_end() < 300.0)
	if not ok:
		return _fail(run, "head-on: never reached the fork")
	var level := run.stage.level
	_place(run, StageGenerator.NOSE_LENGTH + 60.0, 0.0, 40.0)
	for i in 60 * 4:
		_step(run)
	var b := run.player.body
	var tip := run.stage.path.length - StageGenerator.NOSE_LENGTH
	# Gap between the front of the car and the front of the divider.
	var short := tip - (b.hit.s + b.spec.length * 0.5)
	var failures := 0
	if run.stage.level != level or short < -0.1 or short > 1.0 or b.speed > 0.5 or _jump > MAX_JUMP:
		print("FAIL head-on: level %d -> %d, front of the car %.1f m short of the divider, speed %.1f, jumped %.2f m" % [
			level, run.stage.level, short, b.speed, _jump])
		failures += 1
	else:
		print("head-on: stopped against the divider, %.2f m short" % short)
	run.queue_free()
	return failures


## Driven just off the middle, clipping the divider's front: the car slides
## along the widening divider, which pushes it out to the right-hand road
## before the fork, and goes through the checkpoint without a jump.
func _nose_glance() -> int:
	var run := _new_run("LLLL")
	var ok := _drive_until(run, func() -> bool: return run.to_stage_end() < 300.0)
	if not ok:
		return _fail(run, "glance: never reached the fork")
	var level := run.stage.level
	var route := run.route.size()
	_place(run, StageGenerator.NOSE_LENGTH + 60.0, 1.2, 40.0)
	var b := run.player.body
	var touched := false
	var last_lat := 0.0
	for i in 60 * 4:
		_step(run)
		if run.stage.level == level:
			touched = touched or b.scraping >= 1.0
			last_lat = b.hit.lat
	var inside := b.hit.lat >= -(b.hit.wall_l - b.spec.width * 0.5) - 0.01 and b.hit.lat <= b.hit.wall_r - b.spec.width * 0.5 + 0.01
	var failures := 0
	var pushed := last_lat >= StageGenerator.nose_half_width(StageGenerator.NOSE_LENGTH) + b.spec.width * 0.5 - 0.05
	if not touched or not pushed or run.stage.level != level + 1 or run.stage.side != 1 or run.route.size() != route + 1 \
			or not inside or _jump > MAX_JUMP:
		print("FAIL glance: touched %s, lat %.2f at the fork, level %d -> %d (side %d), route %d -> %d, lat %.2f, jumped %.2f m" % [
			touched, last_lat, level, run.stage.level, run.stage.side, route, run.route.size(), b.hit.lat, _jump])
		failures += 1
	else:
		print("glance: slid off the divider onto the right road, largest move beyond speed %.2f m" % _jump)
	run.queue_free()
	return failures


## The clock hits zero on the tick the car crosses the goal line: one finish,
## and it is a goal.
func _time_up_on_goal_tick() -> int:
	var run := _new_run("LLLL")
	var ok := _drive_until(run, func() -> bool:
		return StageGenerator.is_final(run.stage.level) and _crosses_this_tick(run, float(run.stage.def.goal_s)))
	if not ok:
		return _fail(run, "goal tick: never reached the goal")
	run.time_left = TICK * 0.5
	for i in 60:
		run.step_simulation()
	var failures := 0
	if _finished != 1 or not run.reached_goal or run.time_up:
		print("FAIL goal tick: %d finishes, goal %s, time up %s" % [_finished, run.reached_goal, run.time_up])
		failures += 1
	else:
		print("goal tick: one finish, goal reached")
	run.queue_free()
	return failures


## A traffic car shoved into the middle of the flare stops against the
## divider like the player's, instead of driving through it.
func _traffic_at_divider() -> int:
	var run := _new_run("LLLL")
	var ok := _drive_until(run, func() -> bool: return run.to_stage_end() < 300.0)
	if not ok:
		return _fail(run, "traffic: never reached the fork")
	_place(run, StageGenerator.NOSE_LENGTH + 80.0, -6.0, 0.0)
	var v: CoastRun.Vehicle = run.traffic[0]
	var p := run.stage.path
	v.stage = run.stage
	v.node.visible = true
	v.body.setup(v.body.spec, p.frame_at(p.length - StageGenerator.NOSE_LENGTH - 30.0, 0.0), p)
	v.body.vel = v.body.forward() * 25.0
	v.driver.path = p
	v.driver.lane = 0.0
	v.driver.cruise = 25.0
	for i in 60 * 4:
		run.step_simulation()
	var tip := p.length - StageGenerator.NOSE_LENGTH
	var front := v.body.hit.s + v.body.spec.length * 0.5
	var failures := 0
	if v.stage != run.stage or front > tip + 0.1:
		print("FAIL traffic: %s, front at s %.1f (divider front at %.1f)" % [
			"still on the stage" if v.stage == run.stage else "carried off the stage", front, tip])
		failures += 1
	else:
		print("traffic: a car in the middle stopped %.2f m short of the divider" % (tip - front))
	run.queue_free()
	return failures


func _new_run(route: String) -> CoastRun:
	Game.session = {"mode": "coast", "car": "tempest", "livery": 0, "manual": false, "difficulty": 1}
	var run := CoastRun.new()
	run.autopilot = true
	run.autopilot_route = route
	run.set_physics_process(false)
	run.set_process(false)
	add_child(run)
	_finished = 0
	_checkpoints = 0
	_jump = 0.0
	run.player_finished.connect(func(_place: int) -> void: _finished += 1)
	run.checkpoint_reached.connect(func(_ext: float) -> void: _checkpoints += 1)
	return run


## Puts the player `before_end` metres before the end of the stage at `lat`,
## pointing down the road at `speed`, with nobody driving (no input).
static func _place(run: CoastRun, before_end: float, lat: float, speed: float) -> void:
	var b := run.player.body
	var p := run.stage.path
	b.setup(b.spec, p.frame_at(p.length - before_end, lat), p)
	b.vel = b.forward() * speed
	b.yaw_rate = 0.0
	b.gear = b.max_gear()
	run.player.ai = null


## One tick, tracking the largest move beyond what the car's speed covers.
func _step(run: CoastRun) -> void:
	var b := run.player.body
	var before := Vector2(b.pos.x, b.pos.z)
	var reach := Vector2(b.vel.x, b.vel.z).length() * TICK
	run.step_simulation()
	_jump = maxf(_jump, (Vector2(b.pos.x, b.pos.z) - before).length() - reach)


func _drive_until(run: CoastRun, cond: Callable) -> bool:
	for i in MAX_TICKS:
		if cond.call():
			return true
		run.step_simulation()
	return false


## True when the player's next tick takes it past `s` on the current stage.
static func _crosses_this_tick(run: CoastRun, s: float) -> bool:
	var b := run.player.body
	return run.phase == RaceWorld.Phase.RACING and b.hit.s < s and b.hit.s + b.forward_speed * TICK * 1.05 >= s


func _fail(run: CoastRun, msg: String) -> int:
	print("FAIL " + msg)
	run.queue_free()
	return 1

## Drive the same straight approach alongside, into, and well clear of a
## moving car. Only a complete, close, contact-free pass earns time.
func _traffic_passes() -> int:
	var run := _new_run("LLLL")
	run.phase = RaceWorld.Phase.RACING
	for v in run.traffic:
		run._park(v)
	var target := run.traffic[0]
	var failures := 0
	for clearance: float in [0.8, -0.3, 4.0]:
		var side := (target.body.spec.width + run.player.body.spec.width) * 0.5 + clearance
		_place(run, run.path.length - 85.0, side, 42.0)
		run._place(target, run.stage, 97.0)
		target.body.setup(target.body.spec, run.path.frame_at(97.0), run.path)
		target.body.vel = target.body.forward() * 18.0
		target.driver.lane = 0.0
		target.driver.cruise = 18.0
		var start := run.time_left
		for i in 105:
			run.step_simulation()
		var bonus := run.time_left - start + 105 * TICK
		print("pass clearance %.1f m: time earned %.1f s" % [clearance, bonus])
		if not is_equal_approx(run.player.body.boost, 0.28 if clearance == 0.8 else 0.0):
			failures += 1
		if not is_equal_approx(bonus, 1.0 if clearance == 0.8 else 0.0):
			failures += 1
	run.queue_free()
	return failures
