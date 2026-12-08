class_name CourseTreeGenerator
extends RefCounted

## Deterministic instanced tree generator for an open or closed
## `RoadTransportFrame.FrameTable`.
##
## This is the bounded M2.4 tree slice. It places low-poly trees beside the
## road at exact multiples of `tree_spacing_m` from s=0, on one or both sides,
## with a deterministic per-station lateral jitter, yaw, uniform scale and
## integer variation. It emits one `CourseGeneratorElement` with a medium and a
## low mesh level and one instance transform per tree. Optional clearings keep
## station spans free of trees on one side or both, for example where scenery
## behind the row must be seen from the road. It builds no `ArrayMesh`,
## collision, materials, scene nodes, clock or RNG, and it does not claim M2.4
## or milestone acceptance.
##
## Placement. A tree base sits at `position + right * lateral - up *
## tree_ground_sink_m`, where `lateral` is the side sign times
## `width_m/2 + tree_lateral_offset_m + tree_lateral_jitter_m * h`. The jitter,
## yaw, scale and variation come from a small integer hash of the station index
## and side, so the placement is reproducible without a random generator. A
## tree whose station lies inside a clearing on its side is left out; the
## others keep their exact placement, because the hash never depends on which
## trees were left out. A
## closed table excludes the station at `total_length_m` because it coincides
## with s=0; an open table includes it when it lands exactly on the final
## station. The pose is linearly interpolated between the bracketing frame rows
## and re-orthonormalized.
##
## Meshes. The medium trunk is a tapered `tree_medium_trunk_segments`-gon and
## the medium canopy is a three-band low-poly lathe. The low trunk uses
## `tree_low_trunk_segments` and the low canopy is a single cone band. Both
## levels carry `tree_trunk` and `tree_canopy` surfaces.
##
## Bridge ground. With `bridge_ground` (see `CourseBridgeGround`, set by
## `CourseSceneBaker`), a tree beside a bridge stands on the ground under it
## instead of in the air beside the deck: its base comes down to
## `tree_ground_sink_m` below the plane the piers stand on, blended between
## rows exactly as the terrain ribbon is, so trees near a deck end stand on
## the ribbon's slope. The default is no spans.

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")
const CourseBridgeGround := preload("res://src/course/generators/course_bridge_ground.gd")

const RESULT_SCHEMA := "roadstorm.course_tree.v1"

const OPTION_TREE_SPACING_M := "tree_spacing_m"
const OPTION_TREE_LATERAL_OFFSET_M := "tree_lateral_offset_m"
const OPTION_TREE_LATERAL_JITTER_M := "tree_lateral_jitter_m"
const OPTION_TREE_SIDES := "tree_sides"
const OPTION_TREE_GROUND_SINK_M := "tree_ground_sink_m"
const OPTION_TREE_TRUNK_HEIGHT_M := "tree_trunk_height_m"
const OPTION_TREE_TRUNK_RADIUS_M := "tree_trunk_radius_m"
const OPTION_TREE_CANOPY_RADIUS_M := "tree_canopy_radius_m"
const OPTION_TREE_CANOPY_HEIGHT_M := "tree_canopy_height_m"
const OPTION_TREE_MEDIUM_TRUNK_SEGMENTS := "tree_medium_trunk_segments"
const OPTION_TREE_MEDIUM_CANOPY_SEGMENTS := "tree_medium_canopy_segments"
const OPTION_TREE_LOW_TRUNK_SEGMENTS := "tree_low_trunk_segments"
const OPTION_TREE_LOW_CANOPY_SEGMENTS := "tree_low_canopy_segments"
const OPTION_TREE_HEIGHT_SCALE_MIN := "tree_height_scale_min"
const OPTION_TREE_HEIGHT_SCALE_MAX := "tree_height_scale_max"
const OPTION_TREE_VARIATION_COUNT := "tree_variation_count"
const OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M := "medium_lod_switch_distance_m"
const OPTION_MAX_DRAW_DISTANCE_M := "max_draw_distance_m"
## Array of {"from_s": float, "to_s": float, "side": "left" | "right" | "both"}
## with 0 <= from_s < to_s <= the table length. Inclusive station spans.
const OPTION_TREE_CLEARINGS := "tree_clearings"
const OPTION_BRIDGE_GROUND := CourseBridgeGround.OPTION_KEY
const CLEARING_KEYS: Array = ["from_s", "to_s", "side"]
const OPTION_KEYS: Array = [
	OPTION_TREE_SPACING_M,
	OPTION_TREE_LATERAL_OFFSET_M,
	OPTION_TREE_LATERAL_JITTER_M,
	OPTION_TREE_SIDES,
	OPTION_TREE_GROUND_SINK_M,
	OPTION_TREE_TRUNK_HEIGHT_M,
	OPTION_TREE_TRUNK_RADIUS_M,
	OPTION_TREE_CANOPY_RADIUS_M,
	OPTION_TREE_CANOPY_HEIGHT_M,
	OPTION_TREE_MEDIUM_TRUNK_SEGMENTS,
	OPTION_TREE_MEDIUM_CANOPY_SEGMENTS,
	OPTION_TREE_LOW_TRUNK_SEGMENTS,
	OPTION_TREE_LOW_CANOPY_SEGMENTS,
	OPTION_TREE_HEIGHT_SCALE_MIN,
	OPTION_TREE_HEIGHT_SCALE_MAX,
	OPTION_TREE_VARIATION_COUNT,
	OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M,
	OPTION_MAX_DRAW_DISTANCE_M,
	OPTION_TREE_CLEARINGS,
	OPTION_BRIDGE_GROUND,
]

const DEFAULT_TREE_SPACING_M := 12.0
const DEFAULT_TREE_LATERAL_OFFSET_M := 3.0
const DEFAULT_TREE_LATERAL_JITTER_M := 1.5
const DEFAULT_TREE_SIDES := "both"
const DEFAULT_TREE_GROUND_SINK_M := 0.1
const DEFAULT_TREE_TRUNK_HEIGHT_M := 2.4
const DEFAULT_TREE_TRUNK_RADIUS_M := 0.28
const DEFAULT_TREE_CANOPY_RADIUS_M := 1.8
const DEFAULT_TREE_CANOPY_HEIGHT_M := 3.2
const DEFAULT_TREE_MEDIUM_TRUNK_SEGMENTS := 8
const DEFAULT_TREE_MEDIUM_CANOPY_SEGMENTS := 8
const DEFAULT_TREE_LOW_TRUNK_SEGMENTS := 5
const DEFAULT_TREE_LOW_CANOPY_SEGMENTS := 4
const DEFAULT_TREE_HEIGHT_SCALE_MIN := 0.8
const DEFAULT_TREE_HEIGHT_SCALE_MAX := 1.25
const DEFAULT_TREE_VARIATION_COUNT := 4
const DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M := 120.0
const DEFAULT_MAX_DRAW_DISTANCE_M := 400.0

const MIN_SEGMENTS := 3
const TRUNK_TOP_RADIUS_SCALE := 0.7
const STATION_EPSILON_M := 1.0e-9
const SIDES := ["both", "left", "right"]


## Generates the instanced tree element. On success returns
## `{ok:true, code:0, code_name:"none", error:"", diagnostic:<summary>,
## tree:TreeResult}`. `tree.element` is null only when the table has no
## stations, which cannot happen for a validated table with positive spacing.
## On failure returns a structured refusal with `tree:null` and no partial
## mesh.
static func generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary:
	var table_error := CourseGeneratorContract.validate_frame_table(p_table)
	if not table_error.is_empty():
		table_error["tree"] = null
		return table_error
	var table: RoadTransportFrame.FrameTable = p_table

	var options_result := CourseGeneratorContract.resolve_options(
		p_options, OPTION_KEYS, _default_options()
	)
	if not bool(options_result["ok"]):
		options_result["tree"] = null
		return options_result
	var options: Dictionary = options_result["options"]

	var spacing_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_TREE_SPACING_M], OPTION_TREE_SPACING_M
	)
	if not bool(spacing_result["ok"]):
		return _option_refusal(spacing_result, OPTION_TREE_SPACING_M)
	var spacing := float(spacing_result["value"])

	var lateral_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_TREE_LATERAL_OFFSET_M], OPTION_TREE_LATERAL_OFFSET_M
	)
	if not bool(lateral_result["ok"]):
		return _option_refusal(lateral_result, OPTION_TREE_LATERAL_OFFSET_M)
	var lateral_offset := float(lateral_result["value"])

	var jitter_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_TREE_LATERAL_JITTER_M], OPTION_TREE_LATERAL_JITTER_M
	)
	if not bool(jitter_result["ok"]):
		return _option_refusal(jitter_result, OPTION_TREE_LATERAL_JITTER_M)
	var jitter := float(jitter_result["value"])

	var sides_result := _read_choice(
		options[OPTION_TREE_SIDES], OPTION_TREE_SIDES, SIDES
	)
	if not bool(sides_result["ok"]):
		return _option_refusal(sides_result, OPTION_TREE_SIDES)
	var sides: String = sides_result["value"]

	var sink_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_TREE_GROUND_SINK_M], OPTION_TREE_GROUND_SINK_M
	)
	if not bool(sink_result["ok"]):
		return _option_refusal(sink_result, OPTION_TREE_GROUND_SINK_M)
	var sink := float(sink_result["value"])

	var trunk_height_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_TREE_TRUNK_HEIGHT_M], OPTION_TREE_TRUNK_HEIGHT_M
	)
	if not bool(trunk_height_result["ok"]):
		return _option_refusal(trunk_height_result, OPTION_TREE_TRUNK_HEIGHT_M)
	var trunk_height := float(trunk_height_result["value"])

	var trunk_radius_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_TREE_TRUNK_RADIUS_M], OPTION_TREE_TRUNK_RADIUS_M
	)
	if not bool(trunk_radius_result["ok"]):
		return _option_refusal(trunk_radius_result, OPTION_TREE_TRUNK_RADIUS_M)
	var trunk_radius := float(trunk_radius_result["value"])

	var canopy_radius_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_TREE_CANOPY_RADIUS_M], OPTION_TREE_CANOPY_RADIUS_M
	)
	if not bool(canopy_radius_result["ok"]):
		return _option_refusal(canopy_radius_result, OPTION_TREE_CANOPY_RADIUS_M)
	var canopy_radius := float(canopy_radius_result["value"])

	var canopy_height_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_TREE_CANOPY_HEIGHT_M], OPTION_TREE_CANOPY_HEIGHT_M
	)
	if not bool(canopy_height_result["ok"]):
		return _option_refusal(canopy_height_result, OPTION_TREE_CANOPY_HEIGHT_M)
	var canopy_height := float(canopy_height_result["value"])

	var medium_trunk_result := CourseGeneratorContract.read_positive_int(
		options[OPTION_TREE_MEDIUM_TRUNK_SEGMENTS], OPTION_TREE_MEDIUM_TRUNK_SEGMENTS
	)
	if not bool(medium_trunk_result["ok"]):
		return _option_refusal(medium_trunk_result, OPTION_TREE_MEDIUM_TRUNK_SEGMENTS)
	var medium_trunk_segments := int(medium_trunk_result["value"])

	var medium_canopy_result := CourseGeneratorContract.read_positive_int(
		options[OPTION_TREE_MEDIUM_CANOPY_SEGMENTS], OPTION_TREE_MEDIUM_CANOPY_SEGMENTS
	)
	if not bool(medium_canopy_result["ok"]):
		return _option_refusal(medium_canopy_result, OPTION_TREE_MEDIUM_CANOPY_SEGMENTS)
	var medium_canopy_segments := int(medium_canopy_result["value"])

	var low_trunk_result := CourseGeneratorContract.read_positive_int(
		options[OPTION_TREE_LOW_TRUNK_SEGMENTS], OPTION_TREE_LOW_TRUNK_SEGMENTS
	)
	if not bool(low_trunk_result["ok"]):
		return _option_refusal(low_trunk_result, OPTION_TREE_LOW_TRUNK_SEGMENTS)
	var low_trunk_segments := int(low_trunk_result["value"])

	var low_canopy_result := CourseGeneratorContract.read_positive_int(
		options[OPTION_TREE_LOW_CANOPY_SEGMENTS], OPTION_TREE_LOW_CANOPY_SEGMENTS
	)
	if not bool(low_canopy_result["ok"]	):
		return _option_refusal(low_canopy_result, OPTION_TREE_LOW_CANOPY_SEGMENTS)
	var low_canopy_segments := int(low_canopy_result["value"])

	if medium_trunk_segments < MIN_SEGMENTS or medium_canopy_segments < MIN_SEGMENTS \
			or low_trunk_segments < MIN_SEGMENTS or low_canopy_segments < MIN_SEGMENTS:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"tree segment counts must be at least %d" % MIN_SEGMENTS,
			{"minimum": MIN_SEGMENTS},
			"tree"
		)
	if low_trunk_segments > medium_trunk_segments \
			or low_canopy_segments > medium_canopy_segments:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"low tree segment counts must not exceed the medium counts",
			{
				"low_trunk_segments": low_trunk_segments,
				"medium_trunk_segments": medium_trunk_segments,
				"low_canopy_segments": low_canopy_segments,
				"medium_canopy_segments": medium_canopy_segments,
			},
			"tree"
		)

	var scale_min_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_TREE_HEIGHT_SCALE_MIN], OPTION_TREE_HEIGHT_SCALE_MIN
	)
	if not bool(scale_min_result["ok"]):
		return _option_refusal(scale_min_result, OPTION_TREE_HEIGHT_SCALE_MIN)
	var scale_min := float(scale_min_result["value"])

	var scale_max_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_TREE_HEIGHT_SCALE_MAX], OPTION_TREE_HEIGHT_SCALE_MAX
	)
	if not bool(scale_max_result["ok"]):
		return _option_refusal(scale_max_result, OPTION_TREE_HEIGHT_SCALE_MAX)
	var scale_max := float(scale_max_result["value"])
	if scale_max < scale_min:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be at least %s" % [
				OPTION_TREE_HEIGHT_SCALE_MAX, OPTION_TREE_HEIGHT_SCALE_MIN
			],
			{"received": scale_max, "minimum": scale_min},
			"tree"
		)

	var variation_result := CourseGeneratorContract.read_positive_int(
		options[OPTION_TREE_VARIATION_COUNT], OPTION_TREE_VARIATION_COUNT
	)
	if not bool(variation_result["ok"]):
		return _option_refusal(variation_result, OPTION_TREE_VARIATION_COUNT)
	var variation_count := int(variation_result["value"])

	var switch_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M], OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M
	)
	if not bool(switch_result["ok"]):
		return _option_refusal(switch_result, OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M)
	var switch_distance := float(switch_result["value"])

	var max_draw_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_MAX_DRAW_DISTANCE_M], OPTION_MAX_DRAW_DISTANCE_M
	)
	if not bool(max_draw_result["ok"]):
		return _option_refusal(max_draw_result, OPTION_MAX_DRAW_DISTANCE_M)
	var max_draw := float(max_draw_result["value"])
	if max_draw <= switch_distance:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be greater than %s" % [
				OPTION_MAX_DRAW_DISTANCE_M, OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M
			],
			{"max_draw_distance_m": max_draw, "medium_lod_switch_distance_m": switch_distance},
			"tree"
		)

	var clearings_result := _read_clearings(options[OPTION_TREE_CLEARINGS], table.total_length_m)
	if not bool(clearings_result["ok"]):
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			str(clearings_result["error"]),
			{"option": OPTION_TREE_CLEARINGS},
			"tree"
		)
	var clearings: Array = clearings_result["value"]

	var ground_result := CourseBridgeGround.read(
		options[OPTION_BRIDGE_GROUND], table.total_length_m, table.closed
	)
	if not bool(ground_result["ok"]):
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			str(ground_result["error"]),
			{"option": OPTION_BRIDGE_GROUND},
			"tree"
		)
	var ground: CourseBridgeGround.Ground = ground_result["ground"]

	var medium_mesh := _build_tree_mesh(
		medium_trunk_segments,
		medium_canopy_segments,
		trunk_height,
		trunk_radius,
		canopy_radius,
		canopy_height,
		true
	)
	if medium_mesh == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the medium tree mesh produced invalid mesh data",
			{},
			"tree"
		)
	var low_mesh := _build_tree_mesh(
		low_trunk_segments,
		low_canopy_segments,
		trunk_height,
		trunk_radius,
		canopy_radius,
		canopy_height,
		false
	)
	if low_mesh == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the low tree mesh produced invalid mesh data",
			{},
			"tree"
		)

	var stations := _tree_stations(table, spacing)
	var instances: Array[Dictionary] = []
	var side_counts := {"left": 0, "right": 0}
	var cleared_count := 0
	var grounded_count := 0
	for station_index in range(stations.size()):
		var station := float(stations[station_index])
		var pose := _pose_at_station(table, station)
		if pose.is_empty():
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"a tree station could not be interpolated",
				{"station_s": station},
				"tree"
			)
		var ground_weight := _ground_weight(table, ground, station)
		var side_signs := _side_signs(sides, station_index)
		for side in side_signs:
			var side_value := float(side)
			if _in_clearing(clearings, station, side_value):
				cleared_count += 1
				continue
			var jitter_h := _hash01(station_index, int(side_value), 1)
			var yaw_h := _hash01(station_index, int(side_value), 2)
			var scale_h := _hash01(station_index, int(side_value), 3)
			var variation_h := _hash01(station_index, int(side_value), 4)
			var lateral := side_value * (
				float(pose["half_width"]) + lateral_offset + jitter * jitter_h
			)
			var base: Vector3 = (pose["position"] as Vector3) \
				+ (pose["right"] as Vector3) * lateral \
				- (pose["up"] as Vector3) * sink
			if ground_weight > 0.0:
				base.y = ground.lower(base.y, ground_weight, sink)
				grounded_count += 1
			var yaw := TAU * yaw_h
			var scale := lerpf(scale_min, scale_max, scale_h)
			var variation := int(clampi(int(variation_h * float(variation_count)), 0, variation_count - 1))
			var basis := Basis(pose["up"] as Vector3, yaw) \
				* Basis(pose["right"] as Vector3, pose["up"] as Vector3, -(pose["forward"] as Vector3))
			basis = Basis(
				(basis.x as Vector3) * scale,
				(basis.y as Vector3) * scale,
				(basis.z as Vector3) * scale
			)
			instances.append({
				"transform": Transform3D(basis, base),
				"variation": variation,
			})
			if side_value < 0.0:
				side_counts["left"] += 1
			else:
				side_counts["right"] += 1

	var element := CourseGeneratorElement.make(
		"trees",
		"tree",
		[medium_mesh, low_mesh],
		["medium", "low"],
		[switch_distance, max_draw],
		max_draw,
		instances
	)
	if element == null:
		return _refuse(
			CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
			"the tree element descriptor is inconsistent",
			{"instance_count": instances.size()},
			"tree"
		)

	var result := TreeResult.new()
	result._element = element
	result._stations = stations
	result._instance_count = instances.size()
	result._side_counts = side_counts.duplicate()
	result._cleared_count = cleared_count
	result._grounded_count = grounded_count
	result._bridge_ground = ground.summary()
	result._spacing_m = spacing
	result._lateral_offset_m = lateral_offset
	result._lateral_jitter_m = jitter
	result._sides = sides
	result._ground_sink_m = sink
	result._trunk_height_m = trunk_height
	result._trunk_radius_m = trunk_radius
	result._canopy_radius_m = canopy_radius
	result._canopy_height_m = canopy_height
	result._medium_trunk_segments = medium_trunk_segments
	result._medium_canopy_segments = medium_canopy_segments
	result._low_trunk_segments = low_trunk_segments
	result._low_canopy_segments = low_canopy_segments
	result._height_scale_min = scale_min
	result._height_scale_max = scale_max
	result._variation_count = variation_count
	result._frame_count = table.frame_count
	result._closed = table.closed
	return {
		"ok": true,
		"code": CourseGeneratorContract.Refusal.NONE,
		"code_name": CourseGeneratorContract.refusal_name(CourseGeneratorContract.Refusal.NONE),
		"error": "",
		"diagnostic": result.summary(),
		"tree": result,
	}


# --- Placement ---------------------------------------------------------------


static func _tree_stations(p_table: RoadTransportFrame.FrameTable, p_spacing: float) -> Array:
	var stations := []
	var total := p_table.total_length_m
	var index := 0
	while true:
		var station := float(index) * p_spacing
		if station > total + STATION_EPSILON_M:
			break
		if p_table.closed and station >= total - STATION_EPSILON_M:
			break
		stations.append(station)
		index += 1
	return stations


static func _side_signs(p_sides: String, p_station_index: int) -> Array:
	if p_sides == "left":
		return [-1.0]
	if p_sides == "right":
		return [1.0]
	return [-1.0, 1.0]


static func _pose_at_station(p_table: RoadTransportFrame.FrameTable, p_s: float) -> Dictionary:
	var frames: Array = p_table.frames
	if frames.is_empty():
		return {}
	var count := frames.size()
	if p_s <= float(frames[0]["s"]):
		return _pose_from_frame(frames[0])
	if p_s >= float(frames[count - 1]["s"]):
		return _pose_from_frame(frames[count - 1])
	var index := 0
	while index < count - 2 and float(frames[index + 1]["s"]) < p_s:
		index += 1
	var a: Dictionary = frames[index]
	var b: Dictionary = frames[index + 1]
	var span := float(b["s"]) - float(a["s"])
	var t := 0.0 if span <= 0.0 else (p_s - float(a["s"])) / span
	var forward: Vector3 = (a["forward"] as Vector3).lerp(b["forward"], t)
	if forward.length_squared() <= 1.0e-12:
		return {}
	forward = forward.normalized()
	var right_guess: Vector3 = (a["right"] as Vector3).lerp(b["right"], t)
	var right := right_guess - forward * right_guess.dot(forward)
	if right.length_squared() <= 1.0e-12:
		return {}
	right = right.normalized()
	var up := right.cross(forward).normalized()
	right = forward.cross(up).normalized()
	return {
		"position": (a["position"] as Vector3).lerp(b["position"], t),
		"forward": forward,
		"right": right,
		"up": up,
		"half_width": lerpf(float(a["width_m"]), float(b["width_m"]), t) * 0.5,
	}


## The bridge-ground lowering weight at a station, linear between the two
## frame rows around it as the terrain ribbon is.
static func _ground_weight(
	p_table: RoadTransportFrame.FrameTable, p_ground: CourseBridgeGround.Ground, p_s: float
) -> float:
	if p_ground.span_count == 0:
		return 0.0
	var frames: Array = p_table.frames
	var count := frames.size()
	if p_s <= float(frames[0]["s"]):
		return 1.0 if p_ground.lowers(float(frames[0]["s"])) else 0.0
	if p_s >= float(frames[count - 1]["s"]):
		return 1.0 if p_ground.lowers(float(frames[count - 1]["s"])) else 0.0
	# Rows are evenly spaced apart from a shorter last interval.
	var index := clampi(int(p_s / p_table.sample_spacing_m), 0, count - 2)
	while index > 0 and float(frames[index]["s"]) > p_s:
		index -= 1
	while index < count - 2 and float(frames[index + 1]["s"]) < p_s:
		index += 1
	return p_ground.weight(float(frames[index]["s"]), float(frames[index + 1]["s"]), p_s)


static func _pose_from_frame(p_frame: Dictionary) -> Dictionary:
	return {
		"position": p_frame["position"],
		"forward": p_frame["forward"],
		"right": p_frame["right"],
		"up": p_frame["up"],
		"half_width": float(p_frame["width_m"]) * 0.5,
	}


## Small deterministic integer hash in [0,1). It uses only 32-bit integer
## operations so the same table and options produce the same placement on every
## host; it is not a random generator.
static func _hash01(p_a: int, p_b: int, p_salt: int) -> float:
	var h := int(p_a & 0xFFFFFFFF)
	h = (h * 0x9E3779B1) & 0xFFFFFFFF
	h = (h ^ int(p_b & 0xFFFFFFFF)) & 0xFFFFFFFF
	h = (h * 0x85EBCA6B) & 0xFFFFFFFF
	h = (h ^ int(p_salt & 0xFFFFFFFF)) & 0xFFFFFFFF
	h = (h * 0xC2B2AE35) & 0xFFFFFFFF
	h = (h ^ (h >> 15)) & 0xFFFFFFFF
	return float(h) / 4294967296.0


# --- Mesh --------------------------------------------------------------------


## Builds one tree mesh in local space with its base at y=0. The medium level
## uses a three-band canopy; the low level uses a single cone band. Both levels
## share the same trunk and canopy dimensions so the instance scale stays valid.
static func _build_tree_mesh(
	p_trunk_segments: int,
	p_canopy_segments: int,
	p_trunk_height: float,
	p_trunk_radius: float,
	p_canopy_radius: float,
	p_canopy_height: float,
	p_medium: bool
) -> CourseGeneratorMesh:
	var builder := CourseGeneratorMesh.Builder.new()
	var surface_trunk := builder.add_surface("tree_trunk")
	var surface_canopy := builder.add_surface("tree_canopy")
	if not _add_band(
		builder, 0.0, p_trunk_radius, p_trunk_height, p_trunk_radius * TRUNK_TOP_RADIUS_SCALE,
		p_trunk_segments, surface_trunk, 0.0, 1.0
	):
		return null
	var apex_radius := maxf(p_canopy_radius * 0.03, 0.02)
	if p_medium:
		# Three tapering bands give the canopy a low-poly tiered silhouette.
		# The final band ends in a near-pointed apex ring.
		if not _add_band(
			builder, p_trunk_height, p_canopy_radius,
			p_trunk_height + p_canopy_height * 0.45, p_canopy_radius * 0.75,
			p_canopy_segments, surface_canopy, 0.0, 0.45
		):
			return null
		if not _add_band(
			builder, p_trunk_height + p_canopy_height * 0.45, p_canopy_radius * 0.75,
			p_trunk_height + p_canopy_height * 0.8, p_canopy_radius * 0.4,
			p_canopy_segments, surface_canopy, 0.45, 0.8
		):
			return null
		if not _add_band(
			builder, p_trunk_height + p_canopy_height * 0.8, p_canopy_radius * 0.4,
			p_trunk_height + p_canopy_height, apex_radius,
			p_canopy_segments, surface_canopy, 0.8, 1.0
		):
			return null
	else:
		if not _add_band(
			builder, p_trunk_height, p_canopy_radius,
			p_trunk_height + p_canopy_height, apex_radius,
			p_canopy_segments, surface_canopy, 0.0, 1.0
		):
			return null
	return builder.build()


## Adds one frustum band between two rings. The top ring may have zero radius,
## in which case its vertices are distinct coincident points forming a closed
## point. Returns false when a band cannot be written.
static func _add_band(
	p_builder: CourseGeneratorMesh.Builder,
	p_y0: float,
	p_r0: float,
	p_y1: float,
	p_r1: float,
	p_segments: int,
	p_surface: int,
	p_uv0: float,
	p_uv1: float
) -> bool:
	if p_segments < MIN_SEGMENTS or p_y1 <= p_y0:
		return false
	if not is_finite(p_r0) or not is_finite(p_r1) or p_r0 < 0.0 or p_r1 < 0.0:
		return false
	var slope := (p_r0 - p_r1) / (p_y1 - p_y0)
	var ring0 := []
	var ring1 := []
	for index in range(p_segments):
		var angle := TAU * float(index) / float(p_segments)
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var normal := Vector3(radial.x, slope, radial.z).normalized()
		ring0.append(p_builder.add_vertex(
			radial * p_r0 + Vector3(0.0, p_y0, 0.0), normal,
			Vector2(float(index) / float(p_segments), p_uv0), p_surface
		))
		ring1.append(p_builder.add_vertex(
			radial * p_r1 + Vector3(0.0, p_y1, 0.0), normal,
			Vector2(float(index) / float(p_segments), p_uv1), p_surface
		))
	for index in range(p_segments):
		var next_index := (index + 1) % p_segments
		var mid_angle := TAU * (float(index) + 0.5) / float(p_segments)
		var mid_radial := Vector3(cos(mid_angle), 0.0, sin(mid_angle))
		var mid_normal := Vector3(mid_radial.x, slope, mid_radial.z).normalized()
		p_builder.add_quad(
			ring0[index], ring0[next_index], ring1[next_index], ring1[index], mid_normal
		)
	return true


# --- Result container --------------------------------------------------------


## Successful tree result: the shared element descriptor, the station list and
## the placement options that produced it.
class TreeResult extends RefCounted:
	var _element: CourseGeneratorElement
	var _stations: Array = []
	var _instance_count := 0
	var _side_counts: Dictionary = {}
	var _cleared_count := 0
	var _grounded_count := 0
	var _bridge_ground := {}
	var _spacing_m := 0.0
	var _lateral_offset_m := 0.0
	var _lateral_jitter_m := 0.0
	var _sides := ""
	var _ground_sink_m := 0.0
	var _trunk_height_m := 0.0
	var _trunk_radius_m := 0.0
	var _canopy_radius_m := 0.0
	var _canopy_height_m := 0.0
	var _medium_trunk_segments := 0
	var _medium_canopy_segments := 0
	var _low_trunk_segments := 0
	var _low_canopy_segments := 0
	var _height_scale_min := 0.0
	var _height_scale_max := 0.0
	var _variation_count := 0
	var _frame_count := 0
	var _closed := false

	var element: CourseGeneratorElement: get = _get_element
	var station_count: int: get = _get_station_count
	var instance_count: int: get = _get_instance_count
	var side_counts: Dictionary: get = _get_side_counts
	## Trees left out because their station lies inside a clearing.
	var cleared_count: int: get = _get_cleared_count
	var variation_count: int: get = _get_variation_count


	func _get_element() -> CourseGeneratorElement:
		return _element

	func _get_station_count() -> int:
		return _stations.size()

	func _get_instance_count() -> int:
		return _instance_count

	func _get_side_counts() -> Dictionary:
		return _side_counts.duplicate()

	func _get_cleared_count() -> int:
		return _cleared_count

	func _get_variation_count() -> int:
		return _variation_count


	func summary() -> Dictionary:
		return {
			"schema": "roadstorm.course_tree.v1",
			"spacing_m": _spacing_m,
			"lateral_offset_m": _lateral_offset_m,
			"lateral_jitter_m": _lateral_jitter_m,
			"sides": _sides,
			"ground_sink_m": _ground_sink_m,
			"trunk_height_m": _trunk_height_m,
			"trunk_radius_m": _trunk_radius_m,
			"canopy_radius_m": _canopy_radius_m,
			"canopy_height_m": _canopy_height_m,
			"medium_trunk_segments": _medium_trunk_segments,
			"medium_canopy_segments": _medium_canopy_segments,
			"low_trunk_segments": _low_trunk_segments,
			"low_canopy_segments": _low_canopy_segments,
			"height_scale_min": _height_scale_min,
			"height_scale_max": _height_scale_max,
			"variation_count": _variation_count,
			"frame_count": _frame_count,
			"station_count": _stations.size(),
			"instance_count": _instance_count,
			"side_counts": _side_counts.duplicate(),
			"cleared_count": _cleared_count,
			"grounded_count": _grounded_count,
			"bridge_ground": _bridge_ground.duplicate(true),
			"closed": _closed,
			"element": _element.summary(),
		}


# --- Option and refusal helpers -----------------------------------------------


static func _default_options() -> Dictionary:
	return {
		OPTION_TREE_SPACING_M: DEFAULT_TREE_SPACING_M,
		OPTION_TREE_LATERAL_OFFSET_M: DEFAULT_TREE_LATERAL_OFFSET_M,
		OPTION_TREE_LATERAL_JITTER_M: DEFAULT_TREE_LATERAL_JITTER_M,
		OPTION_TREE_SIDES: DEFAULT_TREE_SIDES,
		OPTION_TREE_GROUND_SINK_M: DEFAULT_TREE_GROUND_SINK_M,
		OPTION_TREE_TRUNK_HEIGHT_M: DEFAULT_TREE_TRUNK_HEIGHT_M,
		OPTION_TREE_TRUNK_RADIUS_M: DEFAULT_TREE_TRUNK_RADIUS_M,
		OPTION_TREE_CANOPY_RADIUS_M: DEFAULT_TREE_CANOPY_RADIUS_M,
		OPTION_TREE_CANOPY_HEIGHT_M: DEFAULT_TREE_CANOPY_HEIGHT_M,
		OPTION_TREE_MEDIUM_TRUNK_SEGMENTS: DEFAULT_TREE_MEDIUM_TRUNK_SEGMENTS,
		OPTION_TREE_MEDIUM_CANOPY_SEGMENTS: DEFAULT_TREE_MEDIUM_CANOPY_SEGMENTS,
		OPTION_TREE_LOW_TRUNK_SEGMENTS: DEFAULT_TREE_LOW_TRUNK_SEGMENTS,
		OPTION_TREE_LOW_CANOPY_SEGMENTS: DEFAULT_TREE_LOW_CANOPY_SEGMENTS,
		OPTION_TREE_HEIGHT_SCALE_MIN: DEFAULT_TREE_HEIGHT_SCALE_MIN,
		OPTION_TREE_HEIGHT_SCALE_MAX: DEFAULT_TREE_HEIGHT_SCALE_MAX,
		OPTION_TREE_VARIATION_COUNT: DEFAULT_TREE_VARIATION_COUNT,
		OPTION_MEDIUM_LOD_SWITCH_DISTANCE_M: DEFAULT_MEDIUM_LOD_SWITCH_DISTANCE_M,
		OPTION_MAX_DRAW_DISTANCE_M: DEFAULT_MAX_DRAW_DISTANCE_M,
		OPTION_TREE_CLEARINGS: [],
		OPTION_BRIDGE_GROUND: {},
	}


## Validates the clearing list. Returns {ok, value: Array of
## {from_s, to_s, left, right}} or {ok:false, error}.
static func _read_clearings(p_value: Variant, p_total_length_m: float) -> Dictionary:
	if typeof(p_value) != TYPE_ARRAY:
		return {"ok": false, "error": "%s must be an array" % OPTION_TREE_CLEARINGS}
	var out: Array = []
	for index in range((p_value as Array).size()):
		var entry: Variant = (p_value as Array)[index]
		var label := "%s[%d]" % [OPTION_TREE_CLEARINGS, index]
		if typeof(entry) != TYPE_DICTIONARY or (entry as Dictionary).size() != CLEARING_KEYS.size():
			return {"ok": false, "error": "%s must hold exactly %s" % [label, str(CLEARING_KEYS)]}
		for key in CLEARING_KEYS:
			if not (entry as Dictionary).has(key):
				return {"ok": false, "error": "%s must hold exactly %s" % [label, str(CLEARING_KEYS)]}
		var from_value: Variant = entry["from_s"]
		var to_value: Variant = entry["to_s"]
		if not (typeof(from_value) in [TYPE_INT, TYPE_FLOAT]) or not (typeof(to_value) in [TYPE_INT, TYPE_FLOAT]):
			return {"ok": false, "error": "%s stations must be numbers" % label}
		var from_s := float(from_value)
		var to_s := float(to_value)
		if not is_finite(from_s) or not is_finite(to_s) or from_s < 0.0 or from_s >= to_s \
				or to_s > p_total_length_m + STATION_EPSILON_M:
			return {"ok": false, "error": "%s needs 0 <= from_s < to_s <= %.3f" % [label, p_total_length_m]}
		var side := _read_choice(entry["side"], label + ".side", SIDES)
		if not bool(side["ok"]):
			return {"ok": false, "error": str(side["error"])}
		out.append({"from_s": from_s, "to_s": to_s,
			"left": side["value"] != "right", "right": side["value"] != "left"})
	return {"ok": true, "value": out}


static func _in_clearing(p_clearings: Array, p_station: float, p_side: float) -> bool:
	for clearing: Dictionary in p_clearings:
		if p_station < float(clearing["from_s"]) or p_station > float(clearing["to_s"]):
			continue
		if bool(clearing["left"] if p_side < 0.0 else clearing["right"]):
			return true
	return false


static func _read_choice(p_value: Variant, p_label: String, p_choices: Array) -> Dictionary:
	if typeof(p_value) != TYPE_STRING:
		return CourseGeneratorContract.refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be one of %s" % [p_label, str(p_choices)],
			{"received": str(p_value)}
		)
	var value := str(p_value)
	if not p_choices.has(value):
		return CourseGeneratorContract.refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be one of %s" % [p_label, str(p_choices)],
			{"received": value}
		)
	return {"ok": true, "value": value}


static func _option_refusal(p_result: Dictionary, p_label: String) -> Dictionary:
	var refusal := refuse(
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"%s is not a valid generator option" % p_label,
		{"option": p_label, "received": str(p_result.get("value", ""))}
	)
	refusal["tree"] = null
	return refusal


static func _refuse(
	p_code: int,
	p_error: String,
	p_diagnostic: Dictionary,
	p_result_key: String
) -> Dictionary:
	var refusal := refuse(p_code, p_error, p_diagnostic)
	refusal[p_result_key] = null
	return refusal


static func refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return CourseGeneratorContract.refuse(p_code, p_error, p_diagnostic)
