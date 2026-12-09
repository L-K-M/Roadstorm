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
	# The run as a whole travels west (heading -PI/2); stages wander around it.
	var bearing := -PI * 0.5
	if level == 0:
		segs.push_back(["S", 160.0, {}])
		length += 160.0
	else:
		# Peel away from the sibling road, then straighten up.
		var inner := {"shoulder_r" if side < 0 else "shoulder_l": 1.0}
		var turn := "L" if side < 0 else "R"
		var back := "R" if side < 0 else "L"
		segs.push_back([turn, 28.0, 360.0, inner])
		segs.push_back([back, 28.0, 360.0, {}])
		length += 2.0 * deg_to_rad(28.0) * 360.0
	var target := 2500.0 + float(level) * 160.0
	var want_tunnel: bool = row[3] in ["mountain", "canyon"] or (row[3] == "city" and rng.randf() < 0.5)
	var want_bridge: bool = row[3] in ["coast", "canyon"] or rng.randf() < 0.3
	var tunnel_at := target * rng.randf_range(0.35, 0.6)
	var bridge_at := target * rng.randf_range(0.2, 0.75)
	if absf(bridge_at - tunnel_at) < 500.0:
		bridge_at = fposmod(tunnel_at + 900.0, target * 0.8) + 200.0
	var last_dir := 0
	var min_r: float = style[0] - float(level) * 6.0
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
			opts["rise"] = (y_target - y) * clampf(l / 250.0, 0.3, 1.0)
			y += float(opts.rise)
			segs.push_back(["S", l, opts])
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
		var arc := deg_to_rad(ang) * radius
		opts["rise"] = (y_target - y) * clampf(arc / 250.0, 0.3, 1.0)
		y += float(opts.rise)
		segs.push_back(["R" if dir > 0 else "L", ang, radius, opts])
		heading += deg_to_rad(ang) * float(dir)
		length += arc
		last_dir = dir if rng.randf() < 0.7 else 2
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
	if level == 0:
		landmarks.push_back({"at": 70.0, "kind": "gantry", "label": "START"})
	if row[3] in ["coast", "city"]:
		landmarks.push_back({"at": length * 0.45, "kind": "overhead_sign"})
	return {
		"level": level, "index": index, "side": side,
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


## Start transform of the branch on `side` of a stage that ended at `end`.
static func branch_start(end: Transform3D, side: int) -> Transform3D:
	var right := end.basis.x
	var origin := end.origin + right * (FORK_OFFSET * float(side))
	return Transform3D(end.basis, origin)
