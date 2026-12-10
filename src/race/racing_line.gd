class_name RacingLine
extends RefCounted
## A smooth line around the circuit and the fastest safe speed along it.
##
## The line is found by "pulling a string": each point moves toward the
## midpoint of its neighbours while staying on the road. The speed profile
## comes from the line's curvature (v = sqrt(a_lat / k)) and a backward pass
## that makes sure every corner can be reached by braking.

const STRIDE := 4

var path: RoadPath
var n := 0
var offset := PackedFloat32Array()
var curvature := PackedFloat32Array()
var speed := PackedFloat32Array()
var ds := 0.0


func build(p_path: RoadPath, margin: float = 2.2, a_lat: float = 20.0, a_brake: float = 13.0, top: float = 84.0) -> void:
	path = p_path
	n = path.count / STRIDE
	ds = float(STRIDE) * RoadPath.STEP
	offset.resize(n)
	offset.fill(0.0)
	var centers := PackedVector3Array()
	var rights := PackedVector3Array()
	var limits := PackedFloat32Array()
	centers.resize(n)
	rights.resize(n)
	limits.resize(n)
	for i in n:
		var si := i * STRIDE
		centers[i] = path.pos[si]
		rights[i] = path.right_h[si]
		limits[i] = maxf(path.half_width[si] - margin, 0.5)
	for _iter in 500:
		for i in n:
			var a := _wrap(i - 1)
			var b := _wrap(i + 1)
			var pa := centers[a] + rights[a] * offset[a]
			var pb := centers[b] + rights[b] * offset[b]
			var mid := (pa + pb) * 0.5
			var o := (mid - centers[i]).dot(rights[i])
			offset[i] = clampf(lerpf(offset[i], o, 0.6), -limits[i], limits[i])
	# Smooth the offsets slightly so the line has no kinks at the limits.
	for _p in 3:
		var sm := PackedFloat32Array()
		sm.resize(n)
		for i in n:
			sm[i] = clampf((offset[_wrap(i - 1)] + offset[i] * 2.0 + offset[_wrap(i + 1)]) * 0.25, -limits[i], limits[i])
		offset = sm
	curvature.resize(n)
	for i in n:
		var p0 := _point(_wrap(i - 2), centers, rights)
		var p1 := _point(i, centers, rights)
		var p2 := _point(_wrap(i + 2), centers, rights)
		curvature[i] = _menger(p0, p1, p2)
	speed.resize(n)
	for i in n:
		var k := maxf(absf(curvature[i]), 1e-5)
		speed[i] = minf(sqrt(a_lat / k), top)
	# Braking: twice around for circuits so the end connects to the start.
	var passes := 2 if path.closed else 1
	for _p in passes:
		for j in range(n - 1, -1, -1):
			var nxt := _wrap(j + 1)
			if not path.closed and j == n - 1:
				continue
			speed[j] = minf(speed[j], sqrt(speed[nxt] * speed[nxt] + 2.0 * a_brake * ds))


func _wrap(i: int) -> int:
	if path.closed:
		return posmod(i, n)
	return clampi(i, 0, n - 1)


func _point(i: int, centers: PackedVector3Array, rights: PackedVector3Array) -> Vector3:
	return centers[i] + rights[i] * offset[i]


static func _menger(a: Vector3, b: Vector3, c: Vector3) -> float:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var bc := Vector2(c.x - b.x, c.z - b.z)
	var ac := Vector2(c.x - a.x, c.z - a.z)
	var cross := ab.x * bc.y - ab.y * bc.x
	var den := ab.length() * bc.length() * ac.length()
	if den < 1e-6:
		return 0.0
	return 2.0 * cross / den


func _sample(arr: PackedFloat32Array, s: float) -> float:
	var f := path.wrap_s(s) / ds
	var i := floori(f)
	var t := f - float(i)
	return lerpf(arr[_wrap(i)], arr[_wrap(i + 1)], t)


func offset_at(s: float) -> float:
	return _sample(offset, s)


func speed_at(s: float) -> float:
	return _sample(speed, s)


## Lowest target speed over the next `distance` metres.
func min_speed_ahead(s: float, distance: float) -> float:
	var m := INF
	var d := 0.0
	while d <= distance:
		m = minf(m, speed_at(s + d))
		d += ds
	return m
