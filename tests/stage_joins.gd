extends Node
## Lays out every Coast Run stage in the pyramid (paths only, no meshes) and
## checks the joins between a stage and the two roads that leave its fork:
## the branch surface must continue the parent surface across every lane,
## and an open road must not report a bend at its ends that it does not have.
## A step at a join turns into a vertical launch when the car crosses it.

const LANES := [-6.0, -3.0, 0.0, 3.0, 6.0]
const MAX_STEP := 0.05
const MAX_END_CURVATURE := 0.01


func run(_args: PackedStringArray) -> int:
	var start := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.0, 10.0, 0.0))
	var failures := _check(0, 0, 0, start)
	print("stage_joins: %s" % ("PASS" if failures == 0 else "%d failures" % failures))
	return failures


func _check(level: int, index: int, side: int, start: Transform3D) -> int:
	var def := StageGenerator.make(level, index, side, start)
	var path := StageGenerator.make_path(def, start)
	var name := StageGenerator.stage_name(level, index)
	var failures := 0
	for i in [0, path.count - 1]:
		if absf(path.curv[i]) > MAX_END_CURVATURE:
			print("FAIL %s: curvature %.4f at sample %d of an open road" % [name, path.curv[i], i])
			failures += 1
	if level + 1 >= StageGenerator.MAP.size():
		return failures

	var end := path.end_transform()
	for s: int in [-1, 1]:
		var b_start := StageGenerator.branch_start(end, s)
		var b_index := index + (0 if s < 0 else 1)
		var b_def := StageGenerator.make(level + 1, b_index, s, b_start)
		var branch := StageGenerator.make_path(b_def, b_start)
		var worst := 0.0
		for lane: float in LANES:
			var here := path.point_at(path.length, StageGenerator.FORK_OFFSET * s + lane)
			var there := branch.point_at(0.0, lane)
			worst = maxf(worst, absf(there.y - here.y))
		if worst > MAX_STEP:
			print("FAIL %s -> %s: surface step %.2f m at the join" % [name,
				StageGenerator.stage_name(level + 1, b_index), worst])
			failures += 1
		failures += _check(level + 1, b_index, s, b_start)
	return failures
