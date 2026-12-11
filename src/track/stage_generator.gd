class_name StageGenerator
extends RefCounted
## The Coast Run map and its stage layouts.
##
## Five levels of stages form a pyramid: the run starts on stage (0, 0) and
## every stage ends at a fork. The left road leads to (level + 1, index), the
## right road to (level + 1, index + 1). The five stages on the last level
## each end at a goal.
##
## Each stage has a score of target headings. Mirror it at left forks so the
## first bend takes the driver away from the sibling. Every score returns to
## the fork heading, with a straight approach to the next decision.

const LEVELS := 5
const GOAL_TO_END := 660.0  # 60 m past the gantry, then 600 m of run-off.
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
const PEEL_ANGLE := 28.0
const PEEL_RADIUS := 360.0

const MAP := [
	[["Sunrise Shore", "coast", "day", "coast"]],
	[["Green Valley", "farmland", "day", "hills"], ["Metro Dusk", "metro", "golden", "city"]],
	[["Autumn Ridge", "autumn", "golden", "hills"], ["Red Canyon", "canyon", "day", "canyon"], ["Neon Night", "night", "night", "city"]],
	[["Alpine Pass", "alpine", "day", "mountain"], ["Harvest Road", "farmland", "dusk", "hills"], ["Mesa Run", "canyon", "golden", "canyon"], ["Midnight Freeway", "metro", "night", "city"]],
	[["Summit Snow", "alpine", "golden", "mountain"], ["Lakeside Glow", "autumn", "dusk", "hills"], ["Sunset Bay", "sunset", "day", "coast"], ["Desert Moon", "canyon", "night", "canyon"], ["Harbor Lights", "coast", "night", "coast"]],
]

# Three linked sequences per stage. Angles are headings relative to the
# entrance, not turns: 65 followed by -60 is a 125 degree switchback.
const LINES := {
	"Sunrise Shore": [32, -18, 46, 0,  -36, 38, -28, 0,  64, -32, 24, 0],
	"Green Valley": [48, 12, 60, 0,  -48, 40, -18, 0,  32, -40, 62, 0],
	"Metro Dusk": [55, -42, 30, 0,  68, -20, 42, 0,  -56, 36, -24, 0],
	"Autumn Ridge": [38, -25, 68, 0,  32, -62, 48, 0,  -26, 46, -52, 0],
	"Red Canyon": [65, -36, 16, 0,  -24, 56, -58, 0,  45, 12, 72, 0],
	"Neon Night": [28, 74, -38, 0,  -56, 24, -35, 0,  26, -32, 68, 0],
	"Alpine Pass": [58, -36, 68, 0,  -72, 60, -32, 0,  36, -70, 58, 0],
	"Harvest Road": [45, -24, 32, 0,  58, -66, 50, 0,  -40, 26, 74, 0],
	"Mesa Run": [64, -16, 54, 0,  36, -54, 24, 0,  -68, 64, -36, 0],
	"Midnight Freeway": [72, -48, 20, 0,  25, -38, 60, 0,  52, -34, 66, 0],
	"Summit Snow": [44, -35, 78, 0,  -74, 72, -52, 0,  60, -74, 48, 0],
	"Lakeside Glow": [66, -44, 28, 0,  -34, 68, -62, 0,  40, -30, 74, 0],
	"Sunset Bay": [40, -32, 66, 0,  -55, 30, -36, 0,  64, -68, 32, 0],
	"Desert Moon": [72, -56, 38, 0,  24, -62, 72, 0,  -42, 54, -66, 0],
	"Harbor Lights": [58, -42, 76, 0,  -36, 48, -70, 0,  72, -42, 26, 0],
}

# Minimum radius, crest elevation, low point, road width at the apex.
const STYLE := {
	"coast": [155, 32, 5, 16],
	"hills": [144, 56, 9, 14],
	"canyon": [128, 64, 8, 14],
	"mountain": [118, 88, 16, 13],
	"city": [135, 38, 8, 17],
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
static func make(level: int, index: int, side: int, start: Transform3D) -> Dictionary:
	var row: Array = MAP[level][index]
	var style: Array = STYLE[row[3]]
	var segs: Array = []
	var y := start.origin.y
	if level == 0:
		segs.push_back(["S", 180.0, {}])
	else:
		var inner := {"shoulder_r" if side < 0 else "shoulder_l": FORK_INNER_SHOULDER}
		segs.push_back(["L" if side < 0 else "R", PEEL_ANGLE, PEEL_RADIUS, inner])
		segs.push_back(["R" if side < 0 else "L", PEEL_ANGLE, PEEL_RADIUS, {}])

	var line: Array = LINES[row[0]]
	var heading := 0
	for i in line.size():
		var turn := int(line[i]) - heading
		heading = line[i]
		if side < 0:
			turn = -turn
		var radius := float(style[0]) - level * 6.0 + maxf(80 - abs(turn), 0) * 1.45
		var arc := deg_to_rad(absf(turn)) * radius
		var high := (i + index) % 6 < 3
		var rise := clampf(float(style[1 if high else 2]) - y, -arc * 0.115, arc * 0.115)
		var opts := {"rise": rise, "width": style[3], "bank": signi(turn) * (3 if high else 1)}
		segs.push_back(["R" if turn > 0 else "L", abs(turn), radius, opts])
		y += rise
		if i == 3 or i == 7:
			var crossing := (i == 3) == (index % 2 == 0)
			segs.push_back(["S", 260.0 if crossing else 212.0,
				{"bridge": crossing, "tunnel": not crossing, "width": 17.0}])
		elif (i + index) % 3 == 1 and i < 11:
			segs.push_back(["S", 84.0 + 12.0 * level, {"width": 18.0}])

	# Match RoadPath rounding so signs and the fork divider land on their rings.
	var length := 0.0
	for seg: Array in segs:
		var metres := float(seg[1]) if seg[0] == "S" else deg_to_rad(float(seg[1])) * float(seg[2])
		length += roundf(metres / RoadPath.STEP) * RoadPath.STEP
	# Level the road out and finish with a fork flare or a goal straight.
	var landmarks: Array = []
	var level_out := clampf(16.0 - y, -36.0, 36.0)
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
		"goal_s": length - GOAL_TO_END if is_final(level) else -1.0,
	}


## RoadPath for a stage starting at `start` (Transform3D, -z forward).
static func make_path(def: Dictionary, start: Transform3D) -> RoadPath:
	return RoadPath.build({
		"segments": def.segments,
		"start": start,
		"course": def.name,
		"closed": false,
		"width": ROAD_WIDTH,
		"shoulder": 4.0,
	})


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
