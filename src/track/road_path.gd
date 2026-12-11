class_name RoadPath
extends RefCounted
## Sampled road centreline built from turtle-style segments.
##
## A track is authored as a list of straights and arcs with optional rise,
## width, bank and feature options. Curvature, height, width and bank are
## smoothed so the road never has a sudden change of direction or slope, and
## closed circuits are corrected so the last sample meets the first one.
##
## Lateral offsets are horizontal distances, positive to the right of the
## direction of travel. Positive curvature is a right-hand bend.

const STEP := 2.0
## Distance over which an open road's bank eases out to level at each end.
## Stages start from a level transform and hand over to a level fork, so a
## banked end would leave a step at the join.
const OPEN_END_BANK_EASE := 60.0

enum Flag {
	TUNNEL = 1,
	BRIDGE = 2,
	START = 4,
	NO_SCENERY = 8,
	CITY = 16,
	PIT = 32,
	FORD = 64,
	DIRT = 128,
	CUT = 256,
}

class Hit:
	extends RefCounted
	var index := 0
	var t := 0.0
	var s := 0.0
	var lat := 0.0
	var height := 0.0
	var center := Vector3.ZERO
	var up := Vector3.UP
	var fwd := Vector3.FORWARD
	var right_h := Vector3.RIGHT
	var half_width := 7.0
	var wall_l := 10.0
	var wall_r := 10.0
	var curvature := 0.0
	var flags := 0


const PAD_HALF_WIDTH := 2.65
const CUT_HALF_LENGTH := 106.0
var course := ""
var jump_s := -1.0
var jump_lat := 0.0
var cut_s := -1.0
var cut_side := 0
var ford_s := -1.0
var dirt_s := -1.0

var closed := true
var length := 0.0
var count := 0
var pos := PackedVector3Array()
var fwd := PackedVector3Array()
var up := PackedVector3Array()
var right_h := PackedVector3Array()
var curv := PackedFloat32Array()
var bank := PackedFloat32Array()
var half_width := PackedFloat32Array()
var wall_l := PackedFloat32Array()
var wall_r := PackedFloat32Array()
var flags := PackedInt32Array()
## Authored segment index per sample, for scenery rules and debugging.
var segment := PackedInt32Array()
## Per-sample option dictionaries, indexed by `segment`.
var segment_opts: Array = []


## Builds a path. `spec` keys: segments (Array), closed (bool), width (float,
## full road width), shoulder (float), bank_scale (float), start (Transform3D).
static func build(spec: Dictionary) -> RoadPath:
	var p := RoadPath.new()
	p._build(spec)
	p.course = spec.get("course", "")
	if not p.course.is_empty():
		p._lay_out_stunts()
	return p


func _build(spec: Dictionary) -> void:
	closed = spec.get("closed", true)
	var default_width: float = spec.get("width", 14.0)
	var default_shoulder: float = spec.get("shoulder", 4.0)
	var bank_scale: float = spec.get("bank_scale", 1.0)
	var start: Transform3D = spec.get("start", Transform3D.IDENTITY)
	var segs: Array = spec["segments"]

	var raw_k := PackedFloat32Array()
	var raw_grade := PackedFloat32Array()
	var raw_hw := PackedFloat32Array()
	var raw_wl := PackedFloat32Array()
	var raw_wr := PackedFloat32Array()
	var raw_bank := PackedFloat32Array()
	var raw_flags := PackedInt32Array()
	segment_opts.clear()

	for si in segs.size():
		var seg: Array = segs[si]
		var kind: String = seg[0]
		var opts: Dictionary = {}
		var seg_len := 0.0
		var k := 0.0
		match kind:
			"S":
				seg_len = float(seg[1])
				if seg.size() > 2:
					opts = seg[2]
			"L", "R":
				var ang := deg_to_rad(float(seg[1]))
				var radius := float(seg[2])
				seg_len = ang * radius
				k = 1.0 / radius
				if kind == "L":
					k = -k
				if seg.size() > 3:
					opts = seg[3]
			_:
				push_error("RoadPath: unknown segment kind %s" % kind)
				continue
		segment_opts.push_back(opts)
		var n := maxi(1, roundi(seg_len / STEP))
		var grade: float = float(opts.get("rise", 0.0)) / (float(n) * STEP)
		var w: float = opts.get("width", default_width)
		var sh: float = opts.get("shoulder", default_shoulder)
		var shl: float = opts.get("shoulder_l", sh)
		var shr: float = opts.get("shoulder_r", sh)
		var b: float = deg_to_rad(float(opts.get("bank", 0.0)))
		var f := 0
		if opts.get("tunnel", false):
			f |= Flag.TUNNEL
		if opts.get("bridge", false):
			f |= Flag.BRIDGE
		if opts.get("no_scenery", false):
			f |= Flag.NO_SCENERY
		if opts.get("city", false):
			f |= Flag.CITY
		for _i in n:
			raw_k.push_back(k)
			raw_grade.push_back(grade)
			raw_hw.push_back(w * 0.5)
			raw_wl.push_back(w * 0.5 + shl)
			raw_wr.push_back(w * 0.5 + shr)
			raw_bank.push_back(b)
			raw_flags.push_back(f)
			segment.push_back(si)

	count = raw_k.size()
	var k_s := _smooth(raw_k, 8, 3)

	# Heading. Closed circuits must turn exactly one full revolution.
	var h0 := _heading_of(-start.basis.z)
	var heading := PackedFloat32Array()
	heading.resize(count + 1)
	heading[0] = h0
	for i in count:
		heading[i + 1] = heading[i] + k_s[i] * STEP
	if closed:
		var total := heading[count] - heading[0]
		var target := TAU * signf(total) if absf(total) > 0.1 else 0.0
		var dk := (target - total) / (float(count) * STEP)
		for i in count:
			k_s[i] += dk
		for i in count:
			heading[i + 1] = heading[i] + k_s[i] * STEP

	# Horizontal positions with midpoint headings.
	var xz := PackedVector2Array()
	xz.resize(count + 1)
	xz[0] = Vector2(start.origin.x, start.origin.z)
	for i in count:
		var hm := (heading[i] + heading[i + 1]) * 0.5
		xz[i + 1] = xz[i] + Vector2(sin(hm), -cos(hm)) * STEP
	if closed:
		var err := xz[count] - xz[0]
		for i in count + 1:
			xz[i] -= err * (float(i) / float(count))

	# Heights.
	var y := PackedFloat32Array()
	y.resize(count + 1)
	y[0] = start.origin.y
	for i in count:
		y[i + 1] = y[i] + raw_grade[i] * STEP
	if closed:
		var ey := y[count] - y[0]
		for i in count + 1:
			y[i] -= ey * (float(i) / float(count))
	y.resize(count)
	y = _smooth(y, 12, 3)

	half_width = _smooth(raw_hw, 10, 2)
	wall_l = _smooth(raw_wl, 10, 2)
	wall_r = _smooth(raw_wr, 10, 2)
	flags = raw_flags

	pos.resize(count)
	for i in count:
		pos[i] = Vector3(xz[i].x, y[i], xz[i].y)

	# Recompute curvature from the final positions, then derive banking. An
	# open road has no sample beyond its ends, so the end samples copy their
	# neighbours instead of measuring a turn against a zero-length step.
	curv.resize(count)
	for i in count:
		var a := _heading_of(_at(i + 1) - _at(i))
		var b := _heading_of(_at(i) - _at(i - 1))
		curv[i] = wrapf(a - b, -PI, PI) / STEP
	if not closed:
		curv[0] = curv[1]
		curv[count - 1] = curv[count - 2]
	curv = _smooth(curv, 6, 2)
	var auto_bank := PackedFloat32Array()
	auto_bank.resize(count)
	for i in count:
		auto_bank[i] = clampf(curv[i] * 420.0 * bank_scale, -1.0, 1.0) * deg_to_rad(7.0) + raw_bank[i]
	bank = _smooth(auto_bank, 12, 2)
	if not closed:
		var ease_n := int(OPEN_END_BANK_EASE / STEP)
		for i in count:
			var d := mini(i, count - 1 - i)
			if d < ease_n:
				bank[i] *= smoothstep(0.0, 1.0, float(d) / float(ease_n))

	fwd.resize(count)
	up.resize(count)
	right_h.resize(count)
	for i in count:
		var f := (_at(i + 1) - _at(i - 1)).normalized()
		fwd[i] = f
		var rh := Vector3(-f.z, 0.0, f.x).normalized()
		right_h[i] = rh
		# Up perpendicular to the slope, then rolled toward the inside of the bend.
		var up0 := rh.cross(f).normalized()
		up[i] = (up0 * cos(bank[i]) + rh * sin(bank[i])).normalized()

	length = float(count) * STEP if closed else float(count - 1) * STEP


## Work in sample space after smoothing, so collision and mesh generation
## agree on the exact lip, apex and edges, including mirrored fork stages.
func _lay_out_stunts() -> void:
	var end := length - (160.0 if closed else 1000.0)
	var best := -INF
	# A straight with enough clear road to land at full boost.
	for i in range(40, int(end / STEP) - 60, 2):
		if flags[i] & Flag.TUNNEL or flags[i + 60] & Flag.TUNNEL:
			continue
		var bend := 0.0
		for j in range(i - 8, i + 61, 4):
			bend = maxf(bend, absf(curv[j]))
		var score := -bend * 5000.0 - absf(i * STEP / end - 0.48)
		if score > best:
			best = score
			jump_s = i * STEP
	jump_lat = 3.7 if hash(course) % 2 == 0 else -3.7
	# Carve a dirt chord into the inside of a sustained bend. Leave the
	# centreline and its distance coordinate intact for timing and AI.
	best = 0.0
	for i in range(90 if closed else 240, int(end / STEP) - 55, 2):
		if absf(i * STEP - jump_s) < 250.0:
			continue
		var sweep := 0.0
		for j in range(i - 54, i + 55):
			if flags[j] & (Flag.TUNNEL | Flag.BRIDGE):
				sweep = 0.0
				break
			sweep += curv[j]
		if absf(sweep) > best:
			best = absf(sweep)
			cut_s = i * STEP
			cut_side = 1 if sweep > 0.0 else -1
	if cut_side != 0:
		for i in range(int((cut_s - CUT_HALF_LENGTH) / STEP), int((cut_s + CUT_HALF_LENGTH) / STEP) + 1):
			var t := absf(i * STEP - cut_s) / CUT_HALF_LENGTH
			var extra := 12.0 * (1.0 - smoothstep(0.25, 1.0, t))
			if cut_side < 0:
				wall_l[i] += extra
			else:
				wall_r[i] += extra
			flags[i] |= Flag.CUT
	var early := hash(course) % 3 == 0
	ford_s = _surface_section(Flag.FORD, end * (0.24 if early else 0.74), end, 38)
	dirt_s = _surface_section(Flag.DIRT, end * (0.8 if early else 0.28), end, 94)


func _surface_section(flag: int, target: float, end: float, half: int) -> float:
	var best := -1
	var distance := INF
	for i in range(90 if closed else 225, int((end - half) / STEP), 2):
		var s := i * STEP
		if absf(s - target) >= distance or absf(s - jump_s) < half + 130.0:
			continue
		var free := true
		for j in range(i - half / 2, i + half / 2 + 1):
			if flags[j] & (Flag.CUT | Flag.TUNNEL | Flag.BRIDGE | Flag.FORD):
				free = false
				break
		if free:
			best = i
			distance = absf(s - target)
	if best < 0:
		return -1.0
	for j in range(best - half / 2, best + half / 2):
		flags[j] |= flag
	return best * STEP


static func _heading_of(v: Vector3) -> float:
	return atan2(v.x, -v.z)


func _at(i: int) -> Vector3:
	if closed:
		return pos[posmod(i, count)]
	return pos[clampi(i, 0, count - 1)]


func wrap_index(i: int) -> int:
	if closed:
		return posmod(i, count)
	return clampi(i, 0, count - 1)


func _smooth(src: PackedFloat32Array, radius: int, passes: int) -> PackedFloat32Array:
	var n := src.size()
	var cur := src
	for _p in passes:
		var out := PackedFloat32Array()
		out.resize(n)
		var win := 2 * radius + 1
		var acc := 0.0
		for j in range(-radius, radius + 1):
			acc += cur[_wrap_src(j, n)]
		for i in n:
			out[i] = acc / float(win)
			acc -= cur[_wrap_src(i - radius, n)]
			acc += cur[_wrap_src(i + radius + 1, n)]
		cur = out
	return cur


func _wrap_src(i: int, n: int) -> int:
	if closed:
		return posmod(i, n)
	return clampi(i, 0, n - 1)


## Index of the sample nearest to `p` (horizontally). Walks from `hint` when it
## is valid; otherwise scans every sample.
func nearest_index(p: Vector3, hint: int = -1) -> int:
	if hint < 0 or hint >= count:
		var best := 0
		var best_d := INF
		for i in count:
			var d := _dist2(p, pos[i])
			if d < best_d:
				best_d = d
				best = i
		return best
	var i := hint
	var d := _dist2(p, pos[i])
	for _guard in 400:
		var nf := wrap_index(i + 1)
		var nb := wrap_index(i - 1)
		var df := _dist2(p, pos[nf])
		var db := _dist2(p, pos[nb])
		if df < d and nf != i:
			i = nf
			d = df
		elif db < d and nb != i:
			i = nb
			d = db
		else:
			break
	return i


static func _dist2(a: Vector3, b: Vector3) -> float:
	var dx := a.x - b.x
	var dz := a.z - b.z
	return dx * dx + dz * dz


## Projects `p` onto the road and fills `hit`. Returns the nearest index, which
## callers keep as the hint for the next query.
func project(p: Vector3, hint: int, hit: Hit) -> int:
	var i := nearest_index(p, hint)
	# Choose the segment (i-1, i) or (i, i+1) that contains the projection.
	var a := i
	var b := wrap_index(i + 1)
	var ab := pos[b] - pos[a]
	var t := _proj_t(p, pos[a], ab)
	if t < 0.0 and (closed or i > 0):
		a = wrap_index(i - 1)
		b = i
		ab = pos[b] - pos[a]
		t = _proj_t(p, pos[a], ab)
	if not closed and b == a:
		t = 0.0
	t = clampf(t, 0.0, 1.0)
	var c := pos[a].lerp(pos[b], t)
	var rh := right_h[a].lerp(right_h[b], t).normalized()
	var u := up[a].lerp(up[b], t).normalized()
	var lat := (p.x - c.x) * rh.x + (p.z - c.z) * rh.z
	# Height of the banked plane at this lateral offset.
	var slope := 0.0
	if absf(u.y) > 0.2:
		slope = -(u.x * rh.x + u.z * rh.z) / u.y
	hit.index = a
	hit.t = t
	hit.s = (float(a) + t) * STEP
	hit.lat = lat
	hit.center = c
	hit.height = c.y + lat * slope
	hit.up = u
	hit.fwd = fwd[a].lerp(fwd[b], t).normalized()
	hit.right_h = rh
	hit.half_width = lerpf(half_width[a], half_width[b], t)
	hit.wall_l = lerpf(wall_l[a], wall_l[b], t)
	hit.wall_r = lerpf(wall_r[a], wall_r[b], t)
	hit.curvature = lerpf(curv[a], curv[b], t)
	hit.flags = flags[a] | flags[b]
	return i


static func _proj_t(p: Vector3, a: Vector3, ab: Vector3) -> float:
	var den := ab.x * ab.x + ab.z * ab.z
	if den < 1e-6:
		return 0.0
	return ((p.x - a.x) * ab.x + (p.z - a.z) * ab.z) / den


## World point at distance `s` along the road, `lat` metres to the right and
## `lift` metres above the banked surface.
func point_at(s: float, lat: float, lift: float = 0.0) -> Vector3:
	var f := s / STEP
	var i := floori(f)
	var t := f - float(i)
	var a := wrap_index(i)
	var b := wrap_index(i + 1)
	var c := pos[a].lerp(pos[b], t)
	var rh := right_h[a].lerp(right_h[b], t).normalized()
	var u := up[a].lerp(up[b], t).normalized()
	var slope := 0.0
	if absf(u.y) > 0.2:
		slope = -(u.x * rh.x + u.z * rh.z) / u.y
	return c + rh * lat + Vector3(0.0, lat * slope + lift, 0.0)


## Frame at `s`: basis x = right (banked), y = up, z = backward (Godot -z is
## forward), origin on the centreline.
func frame_at(s: float, lat: float = 0.0) -> Transform3D:
	var f := s / STEP
	var i := floori(f)
	var t := f - float(i)
	var a := wrap_index(i)
	var b := wrap_index(i + 1)
	var fw := fwd[a].lerp(fwd[b], t).normalized()
	var u := up[a].lerp(up[b], t).normalized()
	var r := fw.cross(u).normalized()
	u = r.cross(fw).normalized()
	return Transform3D(Basis(r, u, -fw), point_at(s, lat))


## Flat (unbanked) frame for placing scenery: y is world up.
func flat_frame_at(s: float, lat: float = 0.0) -> Transform3D:
	var f := s / STEP
	var i := floori(f)
	var t := f - float(i)
	var a := wrap_index(i)
	var b := wrap_index(i + 1)
	var rh := right_h[a].lerp(right_h[b], t).normalized()
	var fw := Vector3(rh.z, 0.0, -rh.x)
	return Transform3D(Basis(rh, Vector3.UP, -fw), point_at(s, lat))


func wrap_s(s: float) -> float:
	if closed:
		return fposmod(s, length)
	return clampf(s, 0.0, length)


## Signed distance from `a` to `b` along the road, wrapped for circuits.
func delta_s(a: float, b: float) -> float:
	var d := b - a
	if closed:
		d = wrapf(d, -length * 0.5, length * 0.5)
	return d


func sample_index_at(s: float) -> int:
	return wrap_index(roundi(s / STEP))


func curvature_at(s: float) -> float:
	return curv[sample_index_at(s)]


func end_transform() -> Transform3D:
	var i := count - 1
	var fw := fwd[i]
	var flat := Vector3(fw.x, 0.0, fw.z).normalized()
	return Transform3D(Basis.looking_at(flat, Vector3.UP), pos[i])
