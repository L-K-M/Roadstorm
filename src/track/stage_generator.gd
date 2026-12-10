class_name StageGenerator
extends RefCounted
## The Coast Run map and its stage layouts.
##
## Five levels of stages form a pyramid: the run starts on stage (0, 0) and
## every stage ends at a fork. The left road leads to (level + 1, index), the
## right road to (level + 1, index + 1). The five stages on the last level
## each end at a goal.
##
## Layouts are generated from a fixed seed per stage, so a stage is the same
## road every time, but they are built in place at whatever position and
## heading the previous stage ended.

const LEVELS := 5
const FORK_OFFSET := 9.5
const ROAD_WIDTH := 15.0
## Shoulder between a fork road and its barrier on the side facing its
## sibling, metres. The two inner barriers start 2 m apart at the fork.
const FORK_INNER_SHOULDER := 1.0
## Length of the divider that runs up the middle of the fork flare to the
## start of the two inner barriers, metres. It widens from a blunt, striped
## front (NOSE_TIP_HALF each side of the middle) to meet them, so a car is
## steered off its sides onto one road or the other.
const NOSE_LENGTH := 40.0
const NOSE_TIP_HALF := 0.5
## The two roads out of a fork stay at least this far to their own side of
## the fork's axis (centreline, measured sideways from where the fork
## points), so they never cross or crowd each other. Each road's terrain
## stops halfway to its sibling, so a crossing would leave holes beside the
## road once the sibling is gone.
const SIBLING_CLEARANCE := 70.0
## Angle and radius of the bend each fork road starts with to peel away
## from its sibling; it then turns back by the same angle.
const PEEL_ANGLE := 28.0
const PEEL_RADIUS := 360.0
## A fork road wanders around the westward heading nearest to it that
## still points this many degrees (min..max) away from its sibling.
const BRANCH_BEARING_MIN := 10.0
const BRANCH_BEARING_MAX := 40.0

const MAP := [
	[["Sunrise Shore", "coast", "day", "coast"]],
	[["Green Valley", "farmland", "day", "hills"], ["Metro Dusk", "metro", "golden", "city"]],
	[["Autumn Ridge", "autumn", "golden", "hills"], ["Red Canyon", "canyon", "day", "canyon"], ["Neon Night", "night", "night", "city"]],
	[["Alpine Pass", "alpine", "day", "mountain"], ["Harvest Road", "farmland", "dusk", "hills"], ["Mesa Run", "canyon", "golden", "canyon"], ["Midnight Freeway", "metro", "night", "city"]],
	[["Summit Snow", "alpine", "golden", "mountain"], ["Lakeside Glow", "autumn", "dusk", "hills"], ["Sunset Bay", "sunset", "day", "coast"], ["Desert Moon", "canyon", "night", "canyon"], ["Harbor Lights", "coast", "night", "coast"]],
]

## Style: [min_radius, max_radius, max_angle, rise_amp, min_y, max_y, straight_min, straight_max]
const STYLE := {
	"coast": [190.0, 520.0, 70.0, 7.0, 5.0, 28.0, 90.0, 300.0],
	"hills": [170.0, 480.0, 80.0, 12.0, 8.0, 48.0, 70.0, 260.0],
	"canyon": [150.0, 420.0, 85.0, 9.0, 8.0, 40.0, 60.0, 220.0],
	"mountain": [125.0, 360.0, 110.0, 16.0, 12.0, 90.0, 50.0, 200.0],
	"city": [170.0, 360.0, 85.0, 4.0, 8.0, 16.0, 120.0, 380.0],
}


static func stage_name(level: int, index: int) -> String:
	return MAP[level][index][0]


static func stage_theme(level: int, index: int) -> Dictionary:
	var row: Array = MAP[level][index]
	var t := Themes.with_time(Themes.get_theme(row[1]), row[2])
	t.name = row[0]
	return t


static func is_final(level: int) -> bool:
	return level >= LEVELS - 1


## Stage definition: segments, landmarks and metadata. `side` is the fork
## branch this stage starts from (-1 left, 1 right, 0 for the first stage).
## `start` is where the stage begins (its heading and height shape the layout:
## the run trends west and every style keeps the road inside its height band).
static func make(level: int, index: int, side: int, start: Transform3D) -> Dictionary:
	var row: Array = MAP[level][index]
	var style: Array = STYLE[row[3]]
	var rng := RandomNumberGenerator.new()
	rng.seed = 9100 + level * 37 + index * 101
	var segs: Array = []
	var length := 0.0
	var fwd := -start.basis.z
	var heading := atan2(fwd.x, -fwd.z)
	var y := start.origin.y
	var pos := Vector2(start.origin.x, start.origin.z)
	var min_r: float = style[0] - float(level) * 6.0
	var guard := SideGuard.new(pos, heading, side, min_r) if side != 0 else null
	# The run as a whole travels west (heading -PI/2); stages wander around it.
	var bearing := -PI * 0.5
	if guard != null:
		var west_away := rad_to_deg(float(side) * wrapf(bearing - heading, -PI, PI))
		bearing = heading + float(side) * deg_to_rad(clampf(west_away, BRANCH_BEARING_MIN, BRANCH_BEARING_MAX))
	if level == 0:
		segs.push_back(["S", 160.0, {}])
		length += 160.0
	else:
		# Peel away from the sibling road, then straighten up.
		var inner := {"shoulder_r" if side < 0 else "shoulder_l": FORK_INNER_SHOULDER}
		var turn := "L" if side < 0 else "R"
		var back := "R" if side < 0 else "L"
		segs.push_back([turn, PEEL_ANGLE, PEEL_RADIUS, inner])
		segs.push_back([back, PEEL_ANGLE, PEEL_RADIUS, {}])
		length += 2.0 * deg_to_rad(PEEL_ANGLE) * PEEL_RADIUS
		pos = _arc_end(pos, heading, side, deg_to_rad(PEEL_ANGLE), PEEL_RADIUS)
		heading += deg_to_rad(PEEL_ANGLE) * float(side)
		pos = _arc_end(pos, heading, -side, deg_to_rad(PEEL_ANGLE), PEEL_RADIUS)
		heading -= deg_to_rad(PEEL_ANGLE) * float(side)
	var target := 2500.0 + float(level) * 160.0
	var want_tunnel: bool = row[3] in ["mountain", "canyon"] or (row[3] == "city" and rng.randf() < 0.5)
	var want_bridge: bool = row[3] in ["coast", "canyon"] or rng.randf() < 0.3
	var tunnel_at := target * rng.randf_range(0.35, 0.6)
	var bridge_at := target * rng.randf_range(0.2, 0.75)
	if absf(bridge_at - tunnel_at) < 500.0:
		bridge_at = fposmod(tunnel_at + 900.0, target * 0.8) + 200.0
	var last_dir := 0
	while length < target:
		var opts := {}
		var y_target := clampf(y + rng.randf_range(-1.0, 1.0) * float(style[3]) * 1.8, float(style[4]), float(style[5]))
		if want_tunnel and length > tunnel_at:
			opts["tunnel"] = true
			want_tunnel = false
		elif want_bridge and length > bridge_at:
			opts["bridge"] = true
			want_bridge = false
		var straight := opts.has("bridge") or rng.randf() < 0.42 or last_dir == 2
		if straight:
			var l := rng.randf_range(float(style[6]), float(style[7]))
			if opts.has("tunnel"):
				l = rng.randf_range(160.0, 280.0)
			if opts.has("bridge"):
				l = rng.randf_range(160.0, 260.0)
			if guard != null and not guard.straight_ok(pos, heading, l):
				# Turn away first; the tunnel or bridge waits for the next straight.
				want_tunnel = want_tunnel or opts.has("tunnel")
				want_bridge = want_bridge or opts.has("bridge")
				var away := guard.recovery(heading, rng)
				var away_arc := deg_to_rad(away[0]) * min_r
				var rec_rise := (y_target - y) * clampf(away_arc / 250.0, 0.3, 1.0)
				y += rec_rise
				segs.push_back(["R" if side > 0 else "L", away[0], min_r, {"rise": rec_rise}])
				pos = _arc_end(pos, heading, side, deg_to_rad(away[0]), min_r)
				heading += deg_to_rad(away[0]) * float(side)
				length += away_arc
				last_dir = side
				continue
			opts["rise"] = (y_target - y) * clampf(l / 250.0, 0.3, 1.0)
			y += float(opts.rise)
			segs.push_back(["S", l, opts])
			pos += _forward(heading) * l
			length += l
			last_dir = 0
			continue
		var rel := wrapf(heading - bearing, -PI, PI)
		var dir := 1 if rng.randf() < 0.5 else -1
		if rel > deg_to_rad(40.0):
			dir = -1
		elif rel < deg_to_rad(-40.0):
			dir = 1
		elif last_dir != 0 and rng.randf() < 0.55:
			dir = -last_dir
		var ang := rng.randf_range(22.0, float(style[2]))
		var radius := rng.randf_range(min_r, float(style[1]))
		if ang > 80.0:
			radius = rng.randf_range(min_r, min_r * 1.5)
		if guard != null and not guard.arc_ok(pos, heading, dir, deg_to_rad(ang), radius):
			dir = -dir
			if not guard.arc_ok(pos, heading, dir, deg_to_rad(ang), radius):
				dir = side
				ang = guard.recovery(heading, rng)[0]
				radius = min_r
		var arc := deg_to_rad(ang) * radius
		opts["rise"] = (y_target - y) * clampf(arc / 250.0, 0.3, 1.0)
		y += float(opts.rise)
		segs.push_back(["R" if dir > 0 else "L", ang, radius, opts])
		pos = _arc_end(pos, heading, dir, deg_to_rad(ang), radius)
		heading += deg_to_rad(ang) * float(dir)
		length += arc
		last_dir = dir if rng.randf() < 0.7 else 2
	# The closing straights run on at the last heading; turn away first if
	# they would cross toward the sibling.
	var closing := 1000.0 if is_final(level) else 580.0
	if guard != null and not guard.straight_ok(pos, heading, closing):
		var away := guard.recovery(heading, rng)
		segs.push_back(["R" if side > 0 else "L", away[0], min_r, {}])
		length += deg_to_rad(away[0]) * min_r
	# Level the road out and finish with a fork flare or a goal straight.
	var landmarks: Array = []
	var level_out := (float(style[4]) + float(style[5])) * 0.5 - y
	level_out *= 0.5
	if is_final(level):
		segs.push_back(["S", 240.0, {"rise": level_out}])
		segs.push_back(["S", 160.0, {"width": 22.0}])
		length += 400.0
		landmarks.push_back({"at": length - 60.0, "kind": "gantry", "label": "GOAL"})
		segs.push_back(["S", 600.0, {"width": 22.0, "no_scenery": false}])
		length += 600.0
	else:
		segs.push_back(["S", 200.0, {"rise": level_out}])
		segs.push_back(["S", 110.0, {"width": 22.0}])
		segs.push_back(["S", 110.0, {"width": 30.0}])
		segs.push_back(["S", 160.0, {"width": 2.0 * (FORK_OFFSET + ROAD_WIDTH * 0.5), "shoulder": 3.0}])
		length += 580.0
		landmarks.push_back({"at": length - 250.0, "kind": "fork_sign",
			"left": stage_name(level + 1, index), "right": stage_name(level + 1, index + 1)})
		landmarks.push_back({"at": length - 40.0, "kind": "gantry", "label": "CHECKPOINT"})
		landmarks.push_back({"at": length - NOSE_LENGTH, "kind": "fork_nose"})
	if level == 0:
		landmarks.push_back({"at": 70.0, "kind": "gantry", "label": "START"})
	if row[3] in ["coast", "city"]:
		landmarks.push_back({"at": length * 0.45, "kind": "overhead_sign"})
	var bends := 0
	for segment: Array in segs:
		if segment[0] == "L" or segment[0] == "R":
			bends += 1
	return {
		"bends": bends, "level": level, "index": index, "side": side,
		"name": row[0], "theme_id": row[1], "time": row[2], "style": row[3],
		"segments": segs, "landmarks": landmarks,
		"goal_s": length - 660.0 if is_final(level) else -1.0,
	}


## RoadPath for a stage starting at `start` (Transform3D, -z forward).
static func make_path(def: Dictionary, start: Transform3D) -> RoadPath:
	return RoadPath.build({
		"segments": def.segments,
		"start": start,
		"closed": false,
		"width": ROAD_WIDTH,
		"shoulder": 4.0,
	})


static func _forward(h: float) -> Vector2:
	return Vector2(sin(h), -cos(h))


static func _right(h: float) -> Vector2:
	return Vector2(cos(h), sin(h))


## End of an arc that starts at `p` heading `h` and turns `ang` radians
## (dir 1 right, -1 left) on radius `r`.
static func _arc_end(p: Vector2, h: float, dir: int, ang: float, r: float) -> Vector2:
	var centre := p + _right(h) * (float(dir) * r)
	return centre - _right(h + float(dir) * ang) * (float(dir) * r)


## Keeps a fork road on its own side of the fork: its centreline stays at
## least SIBLING_CLEARANCE out from the fork axis, and it never points back
## toward the sibling more steeply than a bend of `recover_r` can undo before
## reaching that line.
class SideGuard:
	var origin: Vector2
	var axis_heading: float
	var side: int
	var away: Vector2
	var recover_r: float

	func _init(p: Vector2, h: float, s: int, r: float) -> void:
		origin = p
		axis_heading = h
		side = s
		away = StageGenerator._right(h) * float(s)
		recover_r = r

	func lateral(p: Vector2) -> float:
		return (p - origin).dot(away)

	## Heading relative to the fork axis, positive when turned away from the
	## sibling.
	func angle_away(h: float) -> float:
		return float(side) * wrapf(h - axis_heading, -PI, PI)

	func end_ok(p: Vector2, h: float) -> bool:
		var a := angle_away(h)
		var margin := lateral(p) - SIBLING_CLEARANCE
		if a < 0.0:
			margin -= recover_r * (1.0 - cos(a))
		return margin >= 0.0

	func straight_ok(p: Vector2, h: float, l: float) -> bool:
		return end_ok(p + StageGenerator._forward(h) * l, h)

	func arc_ok(p: Vector2, h: float, dir: int, ang: float, r: float) -> bool:
		for k in range(1, 9):
			var e := StageGenerator._arc_end(p, h, dir, ang * float(k) / 8.0, r)
			if lateral(e) < SIBLING_CLEARANCE:
				return false
		return end_ok(StageGenerator._arc_end(p, h, dir, ang, r), h + float(dir) * ang)

	## [degrees] of a bend away from the sibling that leaves the road pointing
	## a little away from it.
	func recovery(h: float, rng: RandomNumberGenerator) -> Array:
		var a := rad_to_deg(angle_away(h))
		return [clampf(-a + rng.randf_range(8.0, 25.0), 22.0, 90.0)]


## Half width of the fork divider `into` metres past its front: NOSE_TIP_HALF
## at the front, and at the end of the stage as wide as the gap between the
## two inner barriers it meets.
static func nose_half_width(into: float) -> float:
	var full := FORK_OFFSET - ROAD_WIDTH * 0.5 - FORK_INNER_SHOULDER
	return lerpf(NOSE_TIP_HALF, full, clampf(into / NOSE_LENGTH, 0.0, 1.0))


## Start transform of the branch on `side` of a stage that ended at `end`.
static func branch_start(end: Transform3D, side: int) -> Transform3D:
	var right := end.basis.x
	var origin := end.origin + right * (FORK_OFFSET * float(side))
	return Transform3D(end.basis, origin)
