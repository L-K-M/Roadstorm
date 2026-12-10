extends Node
## Rules a race must keep whatever the driving: a lap counts once however
## often a car backs over the line, two overlapping cars always separate, and
## an AI car never passes into a place another car holds.


func run(_args: PackedStringArray) -> int:
	Game.session = {"mode": "time_trial", "track": "palm_bay", "car": "tempest", "livery": 0,
		"manual": false, "laps": 3, "difficulty": 1, "opponents": 0, "skip_intro": true}
	var world := RaceWorld.new()
	# Autopilot keeps the test from writing lap records.
	world.autopilot = true
	world.set_physics_process(false)
	world.set_process(false)
	add_child(world)
	var failures := _lap_once(world) + _deep_overlap(world) + _pass_slots(world)
	var pack := RaceWorld.new()
	pack.path = world.path
	failures += _slipstream(pack)
	pack.free()
	world.queue_free()
	print("race_rules: %s" % ("PASS" if failures == 0 else "%d failures" % failures))
	return failures


## Crosses the line, laps once, then backs over the line and crosses it
## again: still one lap, and its time is the real one.
func _lap_once(world: RaceWorld) -> int:
	var e := world.player
	var laps: Array[float] = []
	world.lap_completed.connect(func(_who: RaceWorld.Entrant, t: float, _best: bool) -> void: laps.push_back(t))
	var length := world.path.length
	var steps := [[5.0, 1.0], [length * 0.5, 30.0], [length - 5.0, 60.0], [5.0, 61.0],
		[length - 5.0, 63.0], [5.0, 65.0]]
	for st: Array in steps:
		e.body.hit.s = st[0]
		world.race_time = st[1]
		world._update_progress(e)
	if laps.size() != 1 or absf(laps[0] - 60.0) > 0.01 or e.lap != 1:
		print("FAIL laps: completed %s, lap counter %d (expected one lap of 60 s)" % [laps, e.lap])
		return 1
	print("laps: backing over the line and recrossing it adds no lap")
	return 0


## Two cars placed in a T with crossing centre lines must be pushed apart.
func _deep_overlap(world: RaceWorld) -> int:
	var spec := CarLibrary.get_spec("tempest")
	var a := CarBody.new()
	var b := CarBody.new()
	var xf := world.path.frame_at(200.0, 0.0)
	a.setup(spec, xf, world.path)
	var crossed := Transform3D(xf.basis.rotated(xf.basis.y, PI * 0.5), xf.origin - xf.basis.z * 0.3)
	b.setup(spec, crossed, world.path)
	var before := Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length()
	a.collide(b)
	var after := Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length()
	if after <= before + 0.5:
		print("FAIL overlap: centres %.2f m apart before and %.2f m after a collision" % [before, after])
		return 1
	print("overlap: crossed cars pushed from %.2f to %.2f m apart" % [before, after])
	return 0


## A slower car ahead with another car beside it: the AI passes on the free
## side, sits behind the slower car when both sides are taken, keeps its
## side while that side is only briefly taken instead of weaving, never
## crosses to the far side while level with the slower car or too close
## behind it but drops back, waits behind a stopped car without creeping or
## backing out, and switches at once when it could not stop in its lane
## (close behind, only from beside the slower car's line).
func _pass_slots(world: RaceWorld) -> int:
	var failures := 0
	var car := _body_at(world, 200.0, 0.6, 50.0)
	var block := _body_at(world, 215.0, 0.0, 30.0)
	var right := _body_at(world, 217.0, 3.0, 30.0)
	var ai := AIDriver.new(world.line, 1.0, 0.0, 0.0)
	ai.think(car, [car, block, right], RaceWorld.TICK)
	if ai._avoid_side > 0.0 or ai._avoid_lat > block.hit.lat - 2.0:
		print("FAIL pass: aimed at lateral %.2f beside a car at %.2f, with a car at %.2f on that side" % [ai._avoid_lat, block.hit.lat, right.hit.lat])
		failures += 1
	var left := _body_at(world, 217.0, -3.0, 30.0)
	ai = AIDriver.new(world.line, 1.0, 0.0, 0.0)
	ai.think(car, [car, block, right, left], RaceWorld.TICK)
	if is_inf(ai._follow_speed) or absf(ai._avoid_lat - car.hit.lat) > 0.01:
		print("FAIL pass: with both sides taken it aimed at %.2f (follow speed %.1f) instead of sitting behind" % [ai._avoid_lat, ai._follow_speed])
		failures += 1
	# Closing slowly: it could sit behind the slower car, so it holds its side.
	var from_left := _body_at(world, 200.0, -0.6, 35.0)
	ai = AIDriver.new(world.line, 1.0, 0.0, 0.0)
	ai.think(from_left, [from_left, block], RaceWorld.TICK)
	var side := ai._avoid_side
	var in_slot := _body_at(world, 216.0, -3.0, 30.0)
	ai.think(from_left, [from_left, block, in_slot], RaceWorld.TICK)
	if side >= 0.0 or ai._avoid_side != side or is_inf(ai._follow_speed):
		print("FAIL pass: side %.0f became %.0f (follow speed %.1f) the tick its side was taken" % [side, ai._avoid_side, ai._follow_speed])
		failures += 1
	for i in roundi(AIDriver.SIDE_SWITCH_DELAY / RaceWorld.TICK) + 1:
		ai.think(from_left, [from_left, block, in_slot], RaceWorld.TICK)
	if ai._avoid_side != -side:
		print("FAIL pass: still on side %.0f after its side stayed taken for %.1f s" % [ai._avoid_side, AIDriver.SIDE_SWITCH_DELAY])
		failures += 1
	# Already level with the slower car: braking cannot put it behind, and
	# the other side lies across that car, so it holds its side and waits.
	var level := _body_at(world, 212.0, -0.6, 31.0)
	ai = AIDriver.new(world.line, 1.0, 0.0, 0.0)
	ai.think(level, [level, block], RaceWorld.TICK)
	var level_side := ai._avoid_side
	ai.think(level, [level, block, in_slot], RaceWorld.TICK)
	if level_side >= 0.0 or ai._avoid_side != level_side or is_inf(ai._follow_speed):
		print("FAIL pass: level with the car it passes, side %.0f became %.0f (follow speed %.1f) the tick its side was taken" % [level_side, ai._avoid_side, ai._follow_speed])
		failures += 1
	# Waiting does not change that: it keeps its side past SIDE_SWITCH_DELAY,
	# and at the slower car's own speed it brakes to fall behind that car.
	for i in roundi(AIDriver.SIDE_SWITCH_DELAY / RaceWorld.TICK) + 1:
		ai.think(level, [level, block, in_slot], RaceWorld.TICK)
	level.forward_speed = block.forward_speed
	var held := ai.think(level, [level, block, in_slot], RaceWorld.TICK)
	if ai._avoid_side != level_side or held.brake <= 0.0:
		print("FAIL pass: level with the car it passes, side %.0f became %.0f and brake %.2f after its side stayed taken for %.1f s" % [level_side, ai._avoid_side, held.brake, AIDriver.SIDE_SWITCH_DELAY])
		failures += 1
	# Just behind the slower car, with too little room to cross its tail, it
	# also drops back instead of cutting across once the delay runs out.
	var tight := _body_at(world, 215.0 - block.spec.length - 0.5, -0.6, 30.0)
	ai = AIDriver.new(world.line, 1.0, 0.0, 0.0)
	ai.think(tight, [tight, block], RaceWorld.TICK)
	var tight_side := ai._avoid_side
	for i in roundi(AIDriver.SIDE_SWITCH_DELAY / RaceWorld.TICK) + 2:
		held = ai.think(tight, [tight, block, in_slot], RaceWorld.TICK)
	if tight_side >= 0.0 or ai._avoid_side != tight_side or held.brake <= 0.0:
		print("FAIL pass: 0.5 m behind the car it passes, side %.0f became %.0f and brake %.2f after its side stayed taken for %.1f s" % [tight_side, ai._avoid_side, held.brake, AIDriver.SIDE_SWITCH_DELAY])
		failures += 1
	# Behind a stopped car with both sides taken it waits without creeping on.
	var stopped := _body_at(world, 215.0, 0.0, 0.0)
	var waiting := _body_at(world, 215.0 - stopped.spec.length - 1.0, 0.3, 0.0)
	var walls := [_body_at(world, 217.0, 3.0, 0.0), _body_at(world, 217.0, -3.0, 0.0)]
	ai = AIDriver.new(world.line, 1.0, 0.0, 0.0)
	# It is queueing, not stuck, so it does not reverse out either.
	var pushed := 0.0
	for i in roundi(2.5 / RaceWorld.TICK):
		var wait := ai.think(waiting, [waiting, stopped] + walls, RaceWorld.TICK)
		pushed = maxf(pushed, maxf(wait.throttle, wait.brake))
	if pushed > 0.0:
		print("FAIL pass: stopped behind a stopped car it cannot pass for 2.5 s, throttle or brake %.2f" % pushed)
		failures += 1
	# A car stopped with nothing ahead is stuck, so it still backs out.
	var pinned := _body_at(world, 215.0, 0.0, 0.0)
	ai = AIDriver.new(world.line, 1.0, 0.0, 0.0)
	var reversed := false
	for i in roundi(2.0 / RaceWorld.TICK):
		reversed = reversed or ai.think(pinned, [pinned], RaceWorld.TICK).brake > 0.0
	if not reversed:
		print("FAIL pass: stuck for 2 s with nothing ahead, it never reversed")
		failures += 1
	# 1.6 m behind, closing at 20 m/s, already beside the slower car's line,
	# with a car ahead in its own lane that it cannot stop for: it glances
	# the slower car's tail onto the free far side instead of hitting that car.
	var tail_s := 215.0 - block.spec.length - 1.6
	var beside := _body_at(world, tail_s, -2.45, 50.0)
	ai = AIDriver.new(world.line, 1.0, 0.0, 0.0)
	ai.think(beside, [beside, block, _body_at(world, 223.0, -2.9, 30.0)], RaceWorld.TICK)
	if ai._avoid_side <= 0.0:
		print("FAIL pass: 1.6 m back beside the slower car's line at 20 m/s closing, it kept side %.0f into the car ahead in its lane" % ai._avoid_side)
		failures += 1
	# Straight behind the slower car, crossing would not miss it, so it brakes
	# in its lane.
	var behind := _body_at(world, tail_s, -0.6, 50.0)
	ai = AIDriver.new(world.line, 1.0, 0.0, 0.0)
	held = ai.think(behind, [behind, block, in_slot], RaceWorld.TICK)
	if ai._avoid_side >= 0.0 or held.brake <= 0.0:
		print("FAIL pass: 1.6 m straight behind the slower car at 20 m/s closing, side %.0f and brake %.2f" % [ai._avoid_side, held.brake])
		failures += 1
	# Closing fast on slow traffic: the side it chose is taken late, and it
	# could not stop behind in time, so it takes the other side at once.
	var fast := _body_at(world, 160.0, -0.6, 70.0)
	var slow := _body_at(world, 200.0, 0.0, 25.0)
	ai = AIDriver.new(world.line, 1.0, 0.0, 0.0)
	ai.think(fast, [fast, slow], RaceWorld.TICK)
	var fast_side := ai._avoid_side
	var late := _body_at(world, 201.0, -3.0, 25.0)
	ai.think(fast, [fast, slow, late], RaceWorld.TICK)
	if fast_side >= 0.0 or ai._avoid_side != -fast_side:
		print("FAIL pass: at 45 m/s closing, 40 m back, it stayed on side %.0f when that side was taken" % ai._avoid_side)
		failures += 1
	if failures == 0:
		print("pass: takes the free side, follows when both sides are taken, keeps its side through a brief block, and switches at once when it must")
	return failures


func _body_at(world: RaceWorld, s: float, lat: float, speed: float) -> CarBody:
	var b := CarBody.new()
	b.setup(CarLibrary.get_spec("tempest"), world.path.frame_at(s, lat), world.path)
	b.vel = b.forward() * speed
	b.forward_speed = speed
	return b

func _slipstream(world: RaceWorld) -> int:
	var follower := RaceWorld.Entrant.new()
	world.entrants.append(follower)
	var lead := RaceWorld.Entrant.new()
	# A flat-out run crossing the timing line, starting 15 m apart.
	follower.body = _body_at(world, world.path.length - 10.0, 0.0, 79.0)
	lead.body = _body_at(world, 5.0, 0.0, 79.0)
	world.entrants.append(lead)
	var solo := _body_at(world, world.path.length - 10.0, 0.0, 79.0)
	var throttle := CarBody.Controls.new()
	throttle.throttle = 1.0
	for i in 75:
		world._update_drafts(RaceWorld.TICK)
		follower.body.step(RaceWorld.TICK, throttle, world.path, follower.draft)
		lead.body.step(RaceWorld.TICK, throttle, world.path, lead.draft)
		solo.step(RaceWorld.TICK, throttle, world.path)
	var gain := follower.body.speed - solo.speed
	if gain < 1.5 or lead.draft > 0.0:
		print("FAIL slipstream: gain %.2f m/s, leader wake %.2f" % [gain, lead.draft])
		return 1
	lead.body.hit.lat += 4.0
	world._update_drafts(RaceWorld.TICK)
	if follower.draft != 0.0:
		print("FAIL slipstream: still drafting outside the wake")
		return 1
	lead.body.hit.lat -= 4.0
	lead.body.vel *= -1.0
	world._update_drafts(RaceWorld.TICK)
	if follower.draft != 0.0:
		print("FAIL slipstream: received a tow from an oncoming car")
		return 1
	print("slipstream: %.1f km/h gained across the timing line" % (gain * 3.6))
	return 0
