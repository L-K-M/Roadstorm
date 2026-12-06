extends RefCounted
## Shared line family and speed profile for both J39 controller styles.
##
## A line is a lateral offset `d(s)` from the centerline, limited to
## `usage * usable_half_width`. `usage = 0` is the centerline. Larger usage
## lets a discrete minimum-curvature relaxation move the line toward the
## classic outside-inside-outside path inside that band. The line starts on
## the authored entry line (offset 0, authored heading). It reads no car
## coefficient.
##
## The speed profile is `v(s) = sqrt(a / |kappa_line(s)|)`, capped, followed by
## a backward braking pass at `PROFILE_BRAKE_M_S2`. `a` is the single searched
## limit parameter of each style; the braking value is a fixed controller
## constant below every stock starter's authored braking (8.0/8.5/9.0 m/s^2).

const DriverScript := preload("res://src/calibration/calibration_driver.gd")

## Car half width (DriveLab hull 1.8 m) plus a 0.3 m line margin.
const LINE_EDGE_MARGIN_M := 1.2
const RELAX_SPANS: Array = [32, 16, 8, 4, 2, 1]
const RELAX_PASSES := 120
const CURVATURE_SPAN := 3
const PROFILE_SPEED_CAP_M_S := 90.0
const PROFILE_BRAKE_M_S2 := 7.5
const PATH_STRIDE := 2

var usage := 0.0
var offset := PackedFloat64Array()
var lx := PackedFloat64Array()
var ly := PackedFloat64Array()
var kappa := PackedFloat64Array()
## Line arclength at each centerline sample.
var line_s := PackedFloat64Array()
var path: DriverScript.CalibrationPath = null


func build(track, p_usage: float) -> void:
	usage = p_usage
	var n: int = track.count()
	offset.resize(n)
	offset.fill(0.0)
	var limits := PackedFloat64Array()
	limits.resize(n)
	for i in n:
		limits[i] = maxf(0.0, float(track.half_width[i]) - LINE_EDGE_MARGIN_M) * usage
	if usage > 0.0:
		var cx: PackedFloat64Array = track.px
		var cy: PackedFloat64Array = track.py
		var nx := PackedFloat64Array()
		var ny := PackedFloat64Array()
		nx.resize(n)
		ny.resize(n)
		for i in n:
			nx[i] = cos(track.heading[i])
			ny[i] = -sin(track.heading[i])
		# Minimise sum |second difference|^2 (a discrete curvature energy) by
		# projected Gauss-Seidel at shrinking spans. The optimum of one point
		# given its neighbours at span k is (4(P[i-k]+P[i+k]) - P[i-2k] -
		# P[i+2k]) / 6. Samples 0 and 1 stay on the entry line, so the line
		# leaves the start along the authored heading; the far runoff end is
		# free (its last two samples copy their inner neighbour).
		for span in RELAX_SPANS:
			for _pass in RELAX_PASSES:
				for i in range(2, n - 2):
					var a := maxi(0, i - 2 * span)
					var b := maxi(0, i - span)
					var c := mini(n - 1, i + span)
					var d := mini(n - 1, i + 2 * span)
					var tx := (4.0 * (cx[b] + nx[b] * offset[b] + cx[c] + nx[c] * offset[c]) - (cx[a] + nx[a] * offset[a]) - (cx[d] + nx[d] * offset[d])) / 6.0
					var ty := (4.0 * (cy[b] + ny[b] * offset[b] + cy[c] + ny[c] * offset[c]) - (cy[a] + ny[a] * offset[a]) - (cy[d] + ny[d] * offset[d])) / 6.0
					offset[i] = clampf((tx - cx[i]) * nx[i] + (ty - cy[i]) * ny[i], -limits[i], limits[i])
				offset[n - 2] = offset[n - 3]
				offset[n - 1] = offset[n - 3]
	lx.resize(n)
	ly.resize(n)
	for i in n:
		lx[i] = track.px[i] + cos(track.heading[i]) * offset[i]
		ly[i] = track.py[i] - sin(track.heading[i]) * offset[i]
	line_s.resize(n)
	line_s[0] = 0.0
	for i in range(1, n):
		line_s[i] = line_s[i - 1] + Vector2(lx[i] - lx[i - 1], ly[i] - ly[i - 1]).length()
	kappa.resize(n)
	for i in n:
		var a := maxi(0, i - CURVATURE_SPAN)
		var c := mini(n - 1, i + CURVATURE_SPAN)
		if a == i or c == i:
			kappa[i] = 0.0
			continue
		kappa[i] = _signed_curvature(
			Vector2(lx[a], ly[a]), Vector2(lx[i], ly[i]), Vector2(lx[c], ly[c])
		)
	var stations := []
	var positions := []
	var speeds := []
	var i := 0
	while i < n:
		stations.append(line_s[i])
		positions.append(Vector2(lx[i], ly[i]))
		speeds.append(0.0)
		if i == n - 1:
			break
		i = mini(n - 1, i + PATH_STRIDE)
	path = DriverScript.CalibrationPath.from_arrays(stations, positions, speeds, "j39_limit_line.v1")


## Signed curvature through three points; positive turns right.
static func _signed_curvature(a: Vector2, b: Vector2, c: Vector2) -> float:
	var ab := b - a
	var bc := c - b
	var ac := c - a
	var cross := ab.x * bc.y - ab.y * bc.x
	var denom := ab.length() * bc.length() * ac.length()
	if denom <= 1e-12:
		return 0.0
	# A clockwise turn (to the right in this +X right, +Y forward frame) has a
	# negative z cross product.
	return -2.0 * cross / denom


## Line progress (arclength) at a centerline station.
func line_progress(track, p_s: float) -> float:
	var i: int = track.index_at(p_s)
	if i >= track.count() - 1:
		return line_s[i]
	var t := (p_s - float(track.s[i])) / maxf(float(track.s[i + 1]) - float(track.s[i]), 1e-9)
	return line_s[i] + (line_s[i + 1] - line_s[i]) * t


## Speed profile for the lateral parameter `a` (m/s^2), indexed like the track.
func speed_profile(a: float) -> PackedFloat64Array:
	var n := kappa.size()
	var v := PackedFloat64Array()
	v.resize(n)
	for i in n:
		var k := absf(kappa[i])
		v[i] = PROFILE_SPEED_CAP_M_S if k < 1e-6 else minf(PROFILE_SPEED_CAP_M_S, sqrt(a / k))
	for i in range(n - 2, -1, -1):
		var ds := line_s[i + 1] - line_s[i]
		v[i] = minf(v[i], sqrt(v[i + 1] * v[i + 1] + 2.0 * PROFILE_BRAKE_M_S2 * ds))
	return v


func max_abs_offset() -> float:
	var m := 0.0
	for d in offset:
		m = maxf(m, absf(d))
	return m
