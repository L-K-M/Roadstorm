extends Node
## Edge cases around the end of a Coast Run stage, driven on autopilot:
## the clock running out on the tick the car reaches a fork or the goal,
## the clock running out just before a fork, and the sky blend between
## stage looks.

const TICK := RaceWorld.TICK
const MAX_TICKS := 60 * 60 * 8

var _finished := 0


func run(_args: PackedStringArray) -> int:
	var failures := _blend()
	failures += _time_up_on_fork_tick()
	failures += _time_up_before_fork()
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
	run.time_left = 0.001
	for i in 60 * 30:
		run.step_simulation()
	var b := run.player.body
	var failures := 0
	var on_road := absf(b.hit.lat) <= b.hit.half_width and b.hit.s < run.stage.path.length - 1.0
	if _finished != 1 or not on_road or b.speed > 0.5:
		print("FAIL before fork: %d finishes, stopped at s %.0f of %.0f, lat %.1f (road half width %.1f), speed %.1f" % [
			_finished, b.hit.s, run.stage.path.length, b.hit.lat, b.hit.half_width, b.speed])
		failures += 1
	else:
		print("before fork: time up at %.0f m/s, stopped on '%s' at s %.0f, lat %.1f" % [
			speed, run.stage.def.name, b.hit.s, b.hit.lat])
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


func _new_run(route: String) -> CoastRun:
	Game.session = {"mode": "coast", "car": "tempest", "livery": 0, "manual": false, "difficulty": 1}
	var run := CoastRun.new()
	run.autopilot = true
	run.autopilot_route = route
	run.set_physics_process(false)
	run.set_process(false)
	add_child(run)
	_finished = 0
	run.player_finished.connect(func(_place: int) -> void: _finished += 1)
	return run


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
