extends Node
## Rules a race must keep whatever the driving: a lap counts once however
## often a car backs over the line, and two overlapping cars always separate.


func run(_args: PackedStringArray) -> int:
	Game.session = {"mode": "time_trial", "track": "palm_bay", "car": "tempest", "livery": 0,
		"manual": false, "laps": 3, "difficulty": 1, "opponents": 0, "skip_intro": true}
	var world := RaceWorld.new()
	# Autopilot keeps the test from writing lap records.
	world.autopilot = true
	world.set_physics_process(false)
	world.set_process(false)
	add_child(world)
	var failures := _lap_once(world) + _deep_overlap(world)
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
