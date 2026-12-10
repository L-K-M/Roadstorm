extends Node
## Lays out every Coast Run stage in the pyramid (paths only, no meshes) and
## checks the joins between a stage and the two roads that leave its fork:
## the branch surface must continue the parent surface across every lane,
## and an open road must not report a bend at its ends that it does not have.
## A step at a join turns into a vertical launch when the car crosses it.
##
## It also checks the roads that share the scene: the two roads out of a fork
## must stay apart, and no road may come back across itself or its parent.
## Each road's terrain stops halfway to any road near it, so a crossing
## leaves holes beside the road once the other road is unloaded.

const LANES := [-6.0, -3.0, 0.0, 3.0, 6.0]
const MAX_STEP := 0.05
const MAX_END_CURVATURE := 0.01
## Closest the centrelines of two roads (or two far-apart parts of one road)
## may come, and how far along a road two parts must be to count as far apart.
const MIN_GAP := 150.0
const SAME_ROAD_SPAN := 900.0
## Length of a branch that starts beside its parent and the sibling.
const JOIN_SPAN := 360.0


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
	var self_gap := _gap(path, 0.0, path, SAME_ROAD_SPAN)
	if self_gap < MIN_GAP:
		print("FAIL %s: comes back within %.0f m of itself" % [name, self_gap])
		failures += 1
	if level + 1 >= StageGenerator.MAP.size():
		return failures

	var end := path.end_transform()
	var pair: Array[RoadPath] = []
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
		var parent_gap := _gap(branch, JOIN_SPAN, path, -JOIN_SPAN)
		if parent_gap < MIN_GAP:
			print("FAIL %s: comes back within %.0f m of %s" % [
				StageGenerator.stage_name(level + 1, b_index), parent_gap, name])
			failures += 1
		pair.push_back(branch)
		failures += _check(level + 1, b_index, s, b_start)
	var sibling_gap := _gap(pair[0], JOIN_SPAN, pair[1], 0.0)
	if sibling_gap < MIN_GAP:
		print("FAIL %s / %s: the roads out of the fork come within %.0f m" % [
			StageGenerator.stage_name(level + 1, index), StageGenerator.stage_name(level + 1, index + 1), sibling_gap])
		failures += 1
	return failures


## Closest horizontal distance between road `a` beyond `a_from` metres and
## road `b`. A negative `b_from` means "b up to that many metres before its
## end". When `a` and `b` are the same road, only parts more than `b_from`
## apart along it count.
static func _gap(a: RoadPath, a_from: float, b: RoadPath, b_from: float) -> float:
	var stride := 4
	var best := INF
	var i0 := int(a_from / RoadPath.STEP)
	for i in range(i0, a.count, stride):
		var j0 := 0
		var j1 := b.count
		if a == b:
			j0 = i + int(b_from / RoadPath.STEP)
		elif b_from < 0.0:
			j1 = b.count + int(b_from / RoadPath.STEP)
		for j in range(j0, j1, stride):
			var d := Vector2(a.pos[i].x - b.pos[j].x, a.pos[i].z - b.pos[j].z).length()
			best = minf(best, d)
	return best
