class_name TrackShapes
extends RefCounted
## Converts a filleted polygon into RoadPath turtle segments.
##
## Circuits are easiest to design as a polygon of corner points, each with a
## bend radius. The road runs straight between corners and follows a circular
## arc tangent to both edges at each corner, so the result always closes and
## always turns exactly one revolution.
##
## points: Array of [x, z, radius, arc_opts?, edge_opts?]. edge_opts apply to
## the straight that leaves that corner. The start line is the middle of the
## edge from point 0 to point 1, heading toward point 1.


static func from_polygon(points: Array, y0: float = 0.0) -> Dictionary:
	var n := points.size()
	var v: Array[Vector2] = []
	for p in points:
		v.push_back(Vector2(float(p[0]), float(p[1])))
	# Exterior turn and tangent length at each corner.
	var turn := PackedFloat32Array()
	var tangent := PackedFloat32Array()
	turn.resize(n)
	tangent.resize(n)
	for i in n:
		var a := (v[i] - v[(i - 1 + n) % n]).normalized()
		var b := (v[(i + 1) % n] - v[i]).normalized()
		# Positive = right turn. In (x, z) with z south, right turn means the
		# 2D cross product a.x*b.y - a.y*b.x is positive.
		var ang := atan2(a.x * b.y - a.y * b.x, a.dot(b))
		turn[i] = ang
		tangent[i] = float(points[i][2]) * tan(absf(ang) * 0.5)
	var segs: Array = []
	var first_edge_len := (v[1] - v[0]).length()
	var half := first_edge_len * 0.5
	# From the start line to corner 1.
	var e0_opts: Dictionary = _opt(points[0], 4)
	var e0_half := _scaled_opts(e0_opts, 0.5)
	segs.push_back(["S", half - tangent[1], e0_half])
	for k in range(1, n + 1):
		var i := k % n
		var radius := float(points[i][2])
		var arc_opts: Dictionary = _opt(points[i], 3)
		var deg := rad_to_deg(absf(turn[i]))
		segs.push_back(["R" if turn[i] > 0.0 else "L", deg, radius, arc_opts])
		var j := (i + 1) % n
		var edge_len := (v[j] - v[i]).length()
		var edge_opts: Dictionary = _opt(points[i], 4)
		if i == 0:
			segs.push_back(["S", edge_len * 0.5 - tangent[0], e0_half])
			break
		var straight := edge_len - tangent[i] - tangent[j]
		if straight < 0.0:
			push_warning("TrackShapes: corners %d and %d overlap by %.1f m" % [i, j, -straight])
			straight = 1.0
		segs.push_back(["S", straight, edge_opts])
	var start_dir := (v[1] - v[0]).normalized()
	var start_pos := (v[0] + v[1]) * 0.5
	var fw := Vector3(start_dir.x, 0.0, start_dir.y)
	var basis := Basis.looking_at(fw, Vector3.UP)
	return {
		"segments": segs,
		"start": Transform3D(basis, Vector3(start_pos.x, y0, start_pos.y)),
	}


static func _opt(p: Array, idx: int) -> Dictionary:
	if p.size() > idx and p[idx] is Dictionary:
		return p[idx]
	return {}


static func _scaled_opts(opts: Dictionary, f: float) -> Dictionary:
	var out := opts.duplicate()
	if out.has("rise"):
		out["rise"] = float(out["rise"]) * f
	return out
