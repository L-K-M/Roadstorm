class_name CourseHorizon
extends RefCounted

## Presentation-only ground, and on Riviera the open sea, beyond the terrain
## ribbon, so that no racing view looks past the ribbon edge into the sky's
## ground colour. No collision, animation, audio, culling distance or road
## ownership. The baked scene description is only read, so no course scene
## digest changes; RaceWorld attaches the root under the course root after the
## digest is taken, as it does the landmarks.
##
## Land. One vertex-coloured heightfield on an axis-aligned grid: CELL_M
## cells over the ribbon's bounds, then cells growing by GROWTH out to
## EXTENT_M, so the ground reaches the 4000 m default camera far plane from
## every point of the course. Each vertex that touches a cell under the
## terrain ribbon sits TERRAIN_DROP_M below the lowest ribbon point over the
## cells around it. Every ribbon triangle is binned into the cells its
## horizontal bounds overlap, and an apron triangle is a convex combination
## of its corners, so the apron stays at least TERRAIN_DROP_M below every
## ribbon point above it, and the road sits above the ribbon. Upward-facing
## landmark faces bind the apron in the same way (LANDMARK_CLEARANCE_M), so a
## landmark surface below the road datum (the Riviera beach's wet sand) is
## never covered. Side and bottom faces do not bind: posts, piers and rock
## bases stand in the ground instead of above a pit.
##
## Away from the ribbon the ground is the course's terrain reference plane,
## the plane the bridge generator stands its piers on (y = 0 by default). It
## meets the ribbon edge with a slope over FALL_M and dips under roads that run
## below the plane. Under a bridge the baked ribbon already lies on that plane
## (CourseSceneBaker hands the bridge spans to the terrain generator), so the
## land under it, bound to the ribbon like everywhere else, lets the piers
## reach the ground. Beyond RISE_START_M it rises towards the highest ribbon
## point plus RISE_ABOVE_M, so the far ground edge is not below a camera's eye
## line.
##
## Sea (profiles with a `sea` entry). A flat sea at the profile's level. It
## is the course's only water surface: Riviera's beach, marina and sea vista
## stand in it and draw none. The coast follows the road: on the coast side of
## the listed station ranges the land falls into the sea past the range's
## shore offset, and the offset grows by SHORE_RAMP metres per metre of
## station beyond a range, so the coastline turns away from the road where
## the coast ends. Land past the shoreline is wet; the sea covers every cell
## with a wet corner. Land below the sea level anywhere else (inside a banked
## curve, say) stays dry ground. No coast-side land vertex lies within
## SEA_CLEARANCE_M of the sea level, so land and water never share a plane.
## Sand colours the land near the shoreline and low above the sea.
##
## Cost. At most two meshes of one surface each, no shadow casting and no
## visibility range: like the course-spanning terrain, both are kilometres
## across, so a range measured to their bounds centre would not describe the
## distance to their geometry. Pure: no scene tree, file, clock or RNG.

const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")
const CourseLook := preload("res://src/course/course_look.gd")
const CourseBridgeGenerator := preload("res://src/course/generators/course_bridge_generator.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const RivieraGeometry := preload("res://src/course/riviera_landmark_geometry.gd")
const MetroGeometry := preload("res://src/course/metro_landmark_geometry.gd")

const SCHEMA := "roadstorm.course_horizon.v1"
const ROOT_NAME := "CourseHorizon"
const SUMMARY_META := &"course_horizon_summary"
## Near-field cell size. Every ribbon triangle edge must fit inside one cell
## (checked); the 8 m RaceWorld ribbon has edges of about 13 m.
const CELL_M := 24.0
const GROWTH := 1.6
## Ground beyond the ribbon bounds. The default camera far plane is 4000 m.
const EXTENT_M := 4200.0
const TERRAIN_DROP_M := 0.6
const LANDMARK_CLEARANCE_M := 0.6
## Faces whose mean vertex normal has at least this Y component bind the land.
const UPWARD_NORMAL_Y := 0.3
const SMOOTHING_PASSES := 24
## Clear of the ribbon the ground settles to the course's terrain reference
## plane (the bridge generator's documented pier base) within this distance.
const FALL_M := 150.0
## Clear of the course the ground rises to the highest ribbon point plus
## RISE_ABOVE_M between these distances from the ribbon bounds.
const RISE_START_M := 1500.0
const RISE_END_M := 2800.0
const RISE_ABOVE_M := 6.0
## Coast-side land vertices closer than this to the sea level, above or
## below, go this far under it.
const SEA_CLEARANCE_M := 0.3
## Land past the shore falls at this slope down to this depth below the sea.
const COAST_SLOPE := 0.3
const SEABED_DEPTH_M := 6.0
const SHORE_RAMP := 4.0
## Nearest-frame search buckets for the coast.
const FRAME_BUCKET_M := 64.0
const FAR_RINGS := 4
const FAR_FRAME_STRIDE := 4
## Land triangles wholly this far under the sea are hidden and not emitted.
const SUBMERGED_CULL_M := 0.5
## On the coast side, land within SHORE_SAND_M inland of the shoreline and
## SHORE_HEIGHT_M above the sea is shore-coloured. It blends to the terrain
## colour over the next SHORE_SAND_BLEND_M inland or SHORE_BLEND_M higher.
const SHORE_SAND_M := 12.0
const SHORE_SAND_BLEND_M := 24.0
const SHORE_HEIGHT_M := 2.5
const SHORE_BLEND_M := 1.5
## Sea colour bands by distance past the shore, in metres.
const SEA_SHALLOW_END_M := 35.0
const SEA_MID_START_M := 50.0
const SEA_MID_END_M := 130.0
const SEA_DEEP_START_M := 160.0
const SEA_ROUGHNESS := 0.9

## Per-course additions to the shared land. A sea's level is either a world
## height (`level_y`) or a depth under a built landmark's datum
## (`landmark_id`, `below_datum_m`). Riviera's sea is at the one Riviera sea
## level its landmarks are built to; its coast is the left side of the
## sea-view, start, beach and marina sections. Metro Sunset's harbour water
## lies under the container docks, which run 22.6 m below the city: its coast
## is the left side of the docks, so the harbour stands in water at its own
## height and the bay opens to the east.
const PROFILES := {
	"course.riviera_run": {
		"sea": {
			"level_y": RivieraGeometry.SEA_LEVEL_Y_M,
			"side": "left",
			# Ranges run forward along the loop from `from` to `to`, each a
			# [section id, fraction] pair. The tunnel's western half runs along
			# the coast, so open water passes the sea vista's eastern end, 75 m
			# out. Along the start straight the shore is the beach waterline
			# (16 m offset + 50 m across - 10 m), and along the marina sweeper
			# it is just inside the quay's outer face (22 m + 40 m - 23.2 m).
			"coasts": [
				{"from": ["riviera.12_cliff_tunnel", 0.5], "to": ["riviera.17_return_sweeper_north", 1.0], "shore_m": 72.0},
				{"from": ["riviera.18_start_return", 0.0], "to": ["riviera.01_start", 1.0], "shore_m": 56.0},
				{"from": ["riviera.02_coast_sweeper_west", 0.0], "to": ["riviera.02_coast_sweeper_west", 1.0], "shore_m": 37.0},
			],
			"shallows": RivieraGeometry.SHALLOWS,
			"sea": RivieraGeometry.SEA,
			"deep": RivieraGeometry.DEEP_SEA,
			"shore": RivieraGeometry.SAND,
			"seabed": RivieraGeometry.WET_SAND,
		},
	},
	"course.metro_sunset": {
		"sea": {
			"landmark_id": "metro_sunset.lm.container_cranes",
			"below_datum_m": MetroGeometry.HARBOUR_WATER_BELOW_DATUM_M,
			"side": "left",
			# Just inside the harbour footprint's road-side edge (25 m out).
			"coasts": [
				{"from": ["metro_sunset.06_docks_entry", 0.0], "to": ["metro_sunset.09_docks_exit", 1.0], "shore_m": 24.0},
			],
			"shallows": MetroGeometry.HARBOUR_SHALLOWS,
			"sea": MetroGeometry.WATER,
			"deep": MetroGeometry.HARBOUR_DEEP,
			"shore": MetroGeometry.HARBOUR_SHORE,
			"seabed": MetroGeometry.DEEP_VIOLET,
		},
	},
}


## Builds the horizon for one course. `p_frames` is the closed frame table
## the description was baked from, `p_look` the course look (its terrain
## colour is the land colour) and `p_landmark_root` the built landmark root
## or null. Returns {ok, error, root, summary}; the caller owns the root.
static func build(p_frames: Variant, p_description: Variant, p_look: Variant, p_landmark_root: Variant = null) -> Dictionary:
	if typeof(p_frames) != TYPE_OBJECT or not p_frames is Frames.FrameTable:
		return _refuse("expected RoadTransportFrame.FrameTable")
	if typeof(p_description) != TYPE_OBJECT or not p_description is CourseSceneBaker.SceneDescription:
		return _refuse("expected CourseSceneBaker.SceneDescription")
	if typeof(p_look) != TYPE_OBJECT or not p_look is CourseLook.Look:
		return _refuse("expected CourseLook.Look")
	if p_landmark_root != null and (typeof(p_landmark_root) != TYPE_OBJECT or not p_landmark_root is Node3D):
		return _refuse("landmark root must be null or a Node3D")
	var description: CourseSceneBaker.SceneDescription = p_description
	var frames: Frames.FrameTable = p_frames
	if frames.course_id != description.course_id:
		return _refuse("frame table and scene description belong to different courses")
	var terrain: CourseSceneBaker.CourseGeneratorElement = description.elements.get(CourseSceneBaker.ELEMENT_KEY_TERRAIN)
	if terrain == null or terrain.lod(0) == null or terrain.lod(0).triangle_count == 0:
		return _refuse("scene description has no terrain ribbon")
	var ribbon := _element_triangles(description, CourseSceneBaker.ELEMENT_KEY_TERRAIN)
	var bridge: Variant = (description.generator_results.get("bridge", {}) as Dictionary).get("bridge")
	if not bridge is CourseBridgeGenerator.BridgeResult:
		return _refuse("scene description has no bridge result to give the terrain reference plane")
	var reference := float((bridge as CourseBridgeGenerator.BridgeResult).summary()["terrain_reference_y_m"])
	var ribbon_bounds := _bounds_xz(ribbon)
	var max_edge := _max_horizontal_edge(ribbon)
	if max_edge > CELL_M:
		return _refuse("terrain ribbon edge %.1f m is longer than the %.0f m horizon cell" % [max_edge, CELL_M])
	var profile: Dictionary = PROFILES.get(description.course_id, {})
	var sea_level := NAN
	if profile.has("sea"):
		sea_level = _sea_level(profile["sea"], p_landmark_root)
		if is_nan(sea_level):
			return _refuse("%s needs the built %s to set its sea level" % [description.course_id, str(profile["sea"].get("landmark_id", ""))])

	var grid := Grid.new(_lines(ribbon_bounds.position.x, ribbon_bounds.end.x), _lines(ribbon_bounds.position.y, ribbon_bounds.end.y))
	var ribbon_cells := grid.bin_minimum(ribbon)
	var landmark_cells := grid.bin_minimum(_landmark_upward_triangles(p_landmark_root))
	var heights := _land_heights(grid, ribbon_cells, reference, ribbon_bounds, _max_y(ribbon))
	var bound_vertices := 0
	for index in grid.vertex_count():
		var ribbon_limit := grid.vertex_minimum(ribbon_cells, index)
		if is_finite(ribbon_limit):
			bound_vertices += 1
		var landmark_limit := grid.vertex_minimum(landmark_cells, index)
		if is_finite(landmark_limit):
			heights[index] = minf(heights[index], landmark_limit - LANDMARK_CLEARANCE_M)
	var shore_distance := PackedFloat64Array()
	if not is_nan(sea_level):
		var shores := _shore_distances(grid, frames, profile["sea"])
		if not bool(shores["ok"]):
			return _refuse(str(shores["error"]))
		shore_distance = shores["distances"]
		for index in grid.vertex_count():
			var past := shore_distance[index]
			if not is_finite(past):
				continue
			heights[index] = minf(heights[index], maxf(sea_level - COAST_SLOPE * past, sea_level - SEABED_DEPTH_M))
			if absf(heights[index] - sea_level) < SEA_CLEARANCE_M:
				heights[index] = sea_level - SEA_CLEARANCE_M

	var root := Node3D.new()
	root.name = ROOT_NAME
	root.set_meta(&"visual_only", true)
	var land_color: Color = p_look.color(CourseSceneBaker.ELEMENT_KEY_TERRAIN, "terrain")
	var land := _land_mesh(grid, heights, shore_distance, land_color, sea_level, profile.get("sea", {}))
	var land_instance := _instance("Land", land, _land_material())
	root.add_child(land_instance)
	var summary := {
		"schema": SCHEMA, "course_id": description.course_id,
		"cell_m": CELL_M, "extent_m": EXTENT_M, "terrain_drop_m": TERRAIN_DROP_M,
		"landmark_clearance_m": LANDMARK_CLEARANCE_M,
		"grid_lines": [grid.xs.size(), grid.zs.size()],
		"land_vertices": grid.vertex_count(), "ribbon_bound_vertices": bound_vertices,
		"land_triangles": _triangle_count(land),
		"land_y": [_min_value(heights), _max_value(heights)],
		"land_color": "#" + land_color.to_html(false),
		"sea": {}, "collision_bodies": 0, "visibility_range": "none", "cast_shadow": false,
	}
	if not is_nan(sea_level):
		var sea := _sea_mesh(grid, heights, shore_distance, sea_level, profile["sea"])
		root.add_child(_instance("Sea", sea, _sea_material()))
		summary["sea"] = {"level_y": sea_level, "triangles": _triangle_count(sea)}
	summary["surfaces"] = root.get_child_count()
	summary["triangles"] = int(summary["land_triangles"]) + int((summary["sea"] as Dictionary).get("triangles", 0))
	root.set_meta(SUMMARY_META, summary)
	return {"ok": true, "error": "", "root": root, "summary": summary}


## Axis-aligned grid of `xs` by `zs` lines; vertex (i, j) is j * xs + i and
## cell (i, j) spans lines i..i+1 and j..j+1.
class Grid extends RefCounted:
	var xs: PackedFloat64Array
	var zs: PackedFloat64Array

	func _init(p_xs: PackedFloat64Array, p_zs: PackedFloat64Array) -> void:
		xs = p_xs
		zs = p_zs

	func vertex_count() -> int:
		return xs.size() * zs.size()

	@warning_ignore("integer_division")
	func vertex(p_index: int) -> Vector2:
		return Vector2(xs[p_index % xs.size()], zs[p_index / xs.size()])

	## The lowest Y of every triangle whose horizontal bounds overlap a cell,
	## per cell (INF where none does).
	func bin_minimum(p_triangles: PackedVector3Array) -> PackedFloat64Array:
		var cells := PackedFloat64Array()
		cells.resize((xs.size() - 1) * (zs.size() - 1))
		cells.fill(INF)
		for start in range(0, p_triangles.size(), 3):
			var a := p_triangles[start]
			var b := p_triangles[start + 1]
			var c := p_triangles[start + 2]
			var low := minf(a.y, minf(b.y, c.y))
			var i0 := _cell(xs, minf(a.x, minf(b.x, c.x)), true)
			var i1 := _cell(xs, maxf(a.x, maxf(b.x, c.x)), false)
			var j0 := _cell(zs, minf(a.z, minf(b.z, c.z)), true)
			var j1 := _cell(zs, maxf(a.z, maxf(b.z, c.z)), false)
			for j in range(j0, j1 + 1):
				for i in range(i0, i1 + 1):
					var cell := j * (xs.size() - 1) + i
					cells[cell] = minf(cells[cell], low)
		return cells

	## The lowest binned value over the up to four cells around a vertex.
	@warning_ignore("integer_division")
	func vertex_minimum(p_cells: PackedFloat64Array, p_index: int) -> float:
		var i := p_index % xs.size()
		var j := p_index / xs.size()
		var low := INF
		for cj in [j - 1, j]:
			for ci in [i - 1, i]:
				if ci >= 0 and cj >= 0 and ci < xs.size() - 1 and cj < zs.size() - 1:
					low = minf(low, p_cells[cj * (xs.size() - 1) + ci])
		return low

	## The cell holding a value. A value on a line belongs to both cells it
	## separates: `p_low` picks the lower one, otherwise the upper one, so a
	## closed interval reaches every cell it touches.
	static func _cell(p_lines: PackedFloat64Array, p_value: float, p_low: bool) -> int:
		return clampi(p_lines.bsearch(p_value, p_low) - 1, 0, p_lines.size() - 2)


## Fine lines every CELL_M over the bounds plus two cells, aligned to world
## multiples of CELL_M, then lines GROWTH times further apart out to EXTENT_M.
static func _lines(p_low: float, p_high: float) -> PackedFloat64Array:
	var first := floorf(p_low / CELL_M) * CELL_M - 2.0 * CELL_M
	var last := ceilf(p_high / CELL_M) * CELL_M + 2.0 * CELL_M
	var near: Array[float] = []
	var value := first
	while value <= last + 0.5:
		near.append(value)
		value += CELL_M
	var below: Array[float] = []
	var step := CELL_M
	value = first
	while value > p_low - EXTENT_M:
		step *= GROWTH
		value = maxf(value - step, p_low - EXTENT_M)
		below.push_front(value)
	var above: Array[float] = []
	step = CELL_M
	value = near[-1]
	while value < p_high + EXTENT_M:
		step *= GROWTH
		value = minf(value + step, p_high + EXTENT_M)
		above.append(value)
	var lines := PackedFloat64Array(below)
	lines.append_array(PackedFloat64Array(near))
	lines.append_array(PackedFloat64Array(above))
	return lines


## Ribbon-bound vertices sit TERRAIN_DROP_M under the ribbon. Every other
## vertex starts at its nearest bound vertex
## (grid steps), is smoothed with the bound vertices fixed, settles to the
## reference plane within FALL_M of that vertex, then rises towards the
## horizon height.
static func _land_heights(p_grid: Grid, p_ribbon_cells: PackedFloat64Array,
	p_reference: float, p_bounds: Rect2, p_ribbon_top: float) -> PackedFloat64Array:
	var count := p_grid.vertex_count()
	var width := p_grid.xs.size()
	var heights := PackedFloat64Array()
	heights.resize(count)
	var fixed := PackedByteArray()
	fixed.resize(count)
	var source := PackedInt32Array()
	source.resize(count)
	source.fill(-1)
	var queue := PackedInt32Array()
	for index in count:
		var limit := p_grid.vertex_minimum(p_ribbon_cells, index)
		if is_finite(limit):
			heights[index] = limit - TERRAIN_DROP_M
			fixed[index] = 1
			source[index] = index
			queue.append(index)
		else:
			heights[index] = NAN
	var head := 0
	while head < queue.size():
		var index := queue[head]
		head += 1
		for next in _neighbours(index, width, count):
			if source[next] < 0:
				heights[next] = heights[index]
				source[next] = source[index]
				queue.append(next)
	for pass_index in SMOOTHING_PASSES:
		var previous := heights.duplicate()
		for index in count:
			if fixed[index] == 1:
				continue
			var total := 0.0
			var neighbours := _neighbours(index, width, count)
			for next in neighbours:
				total += previous[next]
			heights[index] = total / float(neighbours.size())
	var horizon := maxf(p_ribbon_top, p_reference) + RISE_ABOVE_M
	for index in count:
		if fixed[index] == 1:
			continue
		var point := p_grid.vertex(index)
		var settle := smoothstep(0.0, FALL_M, point.distance_to(p_grid.vertex(source[index])))
		heights[index] = lerpf(heights[index], p_reference, settle)
		var outside := Vector2(maxf(0.0, maxf(p_bounds.position.x - point.x, point.x - p_bounds.end.x)),
			maxf(0.0, maxf(p_bounds.position.y - point.y, point.y - p_bounds.end.y))).length()
		var rise := smoothstep(RISE_START_M, RISE_END_M, outside)
		heights[index] = lerpf(heights[index], maxf(heights[index], horizon), rise)
	return heights


static func _neighbours(p_index: int, p_width: int, p_count: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var i := p_index % p_width
	if i > 0:
		out.append(p_index - 1)
	if i < p_width - 1:
		out.append(p_index + 1)
	if p_index >= p_width:
		out.append(p_index - p_width)
	if p_index + p_width < p_count:
		out.append(p_index + p_width)
	return out


## Signed distance past the shore, per vertex, from the nearest frame of the
## course (INF where that frame has no coast or the vertex is on its other
## side). Frames carry their shore offset, ramped along the loop.
static func _shore_distances(p_grid: Grid, p_frames: Frames.FrameTable, p_sea: Dictionary) -> Dictionary:
	var frames: Array = p_frames.frames
	if p_frames.closed and frames.size() > 1:
		frames.pop_back()
	var count := frames.size()
	var positions := PackedVector2Array()
	var lefts := PackedVector2Array()
	var stations := PackedFloat64Array()
	var shores := PackedFloat64Array()
	var side := -1.0 if str(p_sea["side"]) == "left" else 1.0
	var section_spans := {}
	for frame: Dictionary in frames:
		var id := str(frame["section_id"])
		var span: Vector2 = section_spans.get(id, Vector2(INF, -INF))
		section_spans[id] = Vector2(minf(span.x, float(frame["s"])), maxf(span.y, float(frame["s"])))
	var ranges: Array = []
	for coast: Dictionary in p_sea["coasts"]:
		for end_key in ["from", "to"]:
			if not section_spans.has(str(coast[end_key][0])):
				return {"ok": false, "error": "coast section %s is not on the course" % str(coast[end_key][0])}
		ranges.append([_station(section_spans, coast["from"]), _station(section_spans, coast["to"]), float(coast["shore_m"])])
	for frame: Dictionary in frames:
		var position: Vector3 = frame["position"]
		var right: Vector3 = frame["right"]
		positions.append(Vector2(position.x, position.z))
		lefts.append(Vector2(right.x, right.z).normalized() * side)
		var s := float(frame["s"])
		stations.append(s)
		var shore := INF
		for range_record: Array in ranges:
			var start := float(range_record[0])
			var end := float(range_record[1])
			var inside := (s >= start and s <= end) if start <= end else (s >= start or s <= end)
			if inside:
				shore = minf(shore, float(range_record[2]))
		shores.append(shore)
	# Two passes each way around the loop: shore_i = min_j(shore_j + ramp * |s_i - s_j|).
	var total := p_frames.total_length_m
	for direction in [1, -1]:
		for step in range(1, count * 2):
			var i := posmod(step * direction, count)
			var j := posmod((step - 1) * direction, count)
			var gap := absf(stations[i] - stations[j])
			if gap > total * 0.5:
				gap = total - gap
			shores[i] = minf(shores[i], shores[j] + SHORE_RAMP * gap)
	var buckets := {}
	var low := Vector2i(1 << 30, 1 << 30)
	var high := -low
	for frame_index in count:
		var key := Vector2i((positions[frame_index] / FRAME_BUCKET_M).floor())
		low = low.min(key)
		high = high.max(key)
		if not buckets.has(key):
			buckets[key] = []
		(buckets[key] as Array).append(frame_index)
	var distances := PackedFloat64Array()
	distances.resize(p_grid.vertex_count())
	for index in p_grid.vertex_count():
		var point := p_grid.vertex(index)
		var nearest := _nearest_frame(point, positions, buckets, low, high)
		var across := (point - positions[nearest]).dot(lefts[nearest])
		distances[index] = across - shores[nearest] if across > 0.0 and is_finite(shores[nearest]) else INF
	return {"ok": true, "distances": distances}


## Station of a [section id, fraction] pair on a known section.
static func _station(p_spans: Dictionary, p_at: Array) -> float:
	var span: Vector2 = p_spans[str(p_at[0])]
	return lerpf(span.x, span.y, clampf(float(p_at[1]), 0.0, 1.0))


## Nearest frame. Near the course a ring search over FRAME_BUCKET_M buckets
## is exact: a bucket r rings out holds nothing nearer than r - 1 buckets.
## Points more than FAR_RINGS buckets from every bucket scan every
## FAR_FRAME_STRIDE-th frame instead; the shore offset there is hundreds of
## metres, so a frame a few metres along the road from the nearest one gives
## the same coast.
static func _nearest_frame(p_point: Vector2, p_positions: PackedVector2Array, p_buckets: Dictionary, p_low: Vector2i, p_high: Vector2i) -> int:
	var centre := Vector2i((p_point / FRAME_BUCKET_M).floor())
	var outside := maxi(maxi(p_low.x - centre.x, centre.x - p_high.x), maxi(p_low.y - centre.y, centre.y - p_high.y))
	var nearest := -1
	var best := INF
	# Every bucket lies within this many rings of any point the ring search takes.
	var last_ring := maxi(0, outside) + maxi(p_high.x - p_low.x, p_high.y - p_low.y) + 2
	if outside > FAR_RINGS:
		for frame_index in range(0, p_positions.size(), FAR_FRAME_STRIDE):
			var d := p_point.distance_squared_to(p_positions[frame_index])
			if d < best:
				best = d
				nearest = frame_index
		return nearest
	var ring := maxi(0, outside)
	while ring <= last_ring:
		if nearest >= 0 and best < pow(float(ring - 1) * FRAME_BUCKET_M, 2.0):
			return nearest
		for dz in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dz)) != ring:
					continue
				var key := centre + Vector2i(dx, dz)
				if not p_buckets.has(key):
					continue
				for frame_index: int in p_buckets[key]:
					var d := p_point.distance_squared_to(p_positions[frame_index])
					if d < best:
						best = d
						nearest = frame_index
		ring += 1
	return nearest


static func _land_mesh(p_grid: Grid, p_heights: PackedFloat64Array, p_shore_distance: PackedFloat64Array,
	p_color: Color, p_sea_level: float, p_sea: Dictionary) -> ArrayMesh:
	var width := p_grid.xs.size()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for index in p_grid.vertex_count():
		var point := p_grid.vertex(index)
		vertices.append(Vector3(point.x, p_heights[index], point.y))
		normals.append(_normal(p_grid, p_heights, index))
		var color := p_color
		if not is_nan(p_sea_level):
			var above := p_heights[index] - p_sea_level
			var past := p_shore_distance[index]
			if above < 0.0 and is_finite(past) and past > -(SHORE_SAND_M + SHORE_SAND_BLEND_M):
				color = p_sea["seabed"]
			elif is_finite(past):
				var inland := clampf((-past - SHORE_SAND_M) / SHORE_SAND_BLEND_M, 0.0, 1.0)
				var higher := clampf((above - SHORE_HEIGHT_M) / SHORE_BLEND_M, 0.0, 1.0)
				color = (p_sea["shore"] as Color).lerp(p_color, maxf(inland, higher))
		colors.append(color)
	var indices := PackedInt32Array()
	for j in p_grid.zs.size() - 1:
		for i in width - 1:
			var a := j * width + i
			for triangle in [[a, a + 1, a + width], [a + 1, a + width + 1, a + width]]:
				if not is_nan(p_sea_level) and triangle.all(func(v: int) -> bool:
						return _wet(p_shore_distance, v) and p_heights[v] < p_sea_level - SUBMERGED_CULL_M):
					continue
				indices.append_array(PackedInt32Array(triangle))
	return _array_mesh(vertices, normals, colors, indices)


## A sea profile's level: its world height, or its depth under the datum of
## its built landmark (NAN if that landmark is not built).
static func _sea_level(p_sea: Dictionary, p_landmark_root: Variant) -> float:
	if p_sea.has("level_y"):
		return float(p_sea["level_y"])
	if p_landmark_root == null:
		return NAN
	for child in (p_landmark_root as Node3D).get_children():
		if child is Node3D and str(child.get_meta(&"authored_landmark_id", "")) == str(p_sea["landmark_id"]):
			return (child as Node3D).transform.origin.y - float(p_sea["below_datum_m"])
	return NAN


## Whether a land vertex lies past the shoreline on the coast side.
static func _wet(p_shore_distance: PackedFloat64Array, p_index: int) -> bool:
	return is_finite(p_shore_distance[p_index]) and p_shore_distance[p_index] >= 0.0


## Sea cells wherever any corner of the land is wet.
static func _sea_mesh(p_grid: Grid, p_heights: PackedFloat64Array, p_shore_distance: PackedFloat64Array, p_level: float, p_sea: Dictionary) -> ArrayMesh:
	var width := p_grid.xs.size()
	var remap := PackedInt32Array()
	remap.resize(p_grid.vertex_count())
	remap.fill(-1)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for j in p_grid.zs.size() - 1:
		for i in width - 1:
			var a := j * width + i
			var corners := [a, a + 1, a + width, a + width + 1]
			if not corners.any(func(v: int) -> bool: return _wet(p_shore_distance, v)):
				continue
			for corner: int in corners:
				if remap[corner] >= 0:
					continue
				remap[corner] = vertices.size()
				var point := p_grid.vertex(corner)
				vertices.append(Vector3(point.x, p_level, point.y))
				normals.append(Vector3.UP)
				# Where no coast applies, depth under the sea stands in for distance.
				var past := p_shore_distance[corner]
				if not is_finite(past):
					past = maxf(0.0, p_level - p_heights[corner]) / COAST_SLOPE
				colors.append(_sea_color(past, p_sea))
			for triangle in [[a, a + 1, a + width], [a + 1, a + width + 1, a + width]]:
				for v: int in triangle:
					indices.append(remap[v])
	return _array_mesh(vertices, normals, colors, indices)


static func _sea_color(p_past: float, p_sea: Dictionary) -> Color:
	var shallows: Color = p_sea["shallows"]
	var sea: Color = p_sea["sea"]
	var deep: Color = p_sea["deep"]
	if p_past < SEA_SHALLOW_END_M:
		return shallows
	if p_past < SEA_MID_START_M:
		return shallows.lerp(sea, (p_past - SEA_SHALLOW_END_M) / (SEA_MID_START_M - SEA_SHALLOW_END_M))
	if p_past < SEA_MID_END_M:
		return sea
	if p_past < SEA_DEEP_START_M:
		return sea.lerp(deep, (p_past - SEA_MID_END_M) / (SEA_DEEP_START_M - SEA_MID_END_M))
	return deep


@warning_ignore("integer_division")
static func _normal(p_grid: Grid, p_heights: PackedFloat64Array, p_index: int) -> Vector3:
	var width := p_grid.xs.size()
	var i := p_index % width
	var j := p_index / width
	var i0 := maxi(i - 1, 0)
	var i1 := mini(i + 1, width - 1)
	var j0 := maxi(j - 1, 0)
	var j1 := mini(j + 1, p_grid.zs.size() - 1)
	var dx := (p_heights[j * width + i1] - p_heights[j * width + i0]) / (p_grid.xs[i1] - p_grid.xs[i0])
	var dz := (p_heights[j1 * width + i] - p_heights[j0 * width + i]) / (p_grid.zs[j1] - p_grid.zs[j0])
	return Vector3(-dx, 1.0, -dz).normalized()


static func _array_mesh(p_vertices: PackedVector3Array, p_normals: PackedVector3Array, p_colors: PackedColorArray, p_indices: PackedInt32Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = p_vertices
	arrays[Mesh.ARRAY_NORMAL] = p_normals
	arrays[Mesh.ARRAY_COLOR] = p_colors
	arrays[Mesh.ARRAY_INDEX] = p_indices
	var mesh := ArrayMesh.new()
	if not p_indices.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _instance(p_name: String, p_mesh: ArrayMesh, p_material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = p_name
	instance.mesh = p_mesh
	instance.material_override = p_material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## Matches CourseLook's terrain element material, so the ribbon edge shows no
## change of shading.
static func _land_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = "CourseHorizon_land"
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = float(CourseLook.ELEMENT_ROUGHNESS[CourseSceneBaker.ELEMENT_KEY_TERRAIN])
	material.metallic_specular = 0.3
	return material


## Matches the sea vista's water material apart from the vertex colours.
static func _sea_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = "CourseHorizon_sea"
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = SEA_ROUGHNESS
	return material


## World-space corners of upward-facing landmark triangles. The landmark root
## sits at the course origin, as RaceWorld attaches it.
static func _landmark_upward_triangles(p_root: Variant) -> PackedVector3Array:
	var out := PackedVector3Array()
	if p_root == null:
		return out
	var root: Node3D = p_root
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null:
			continue
		var transform := instance.transform
		var parent := instance.get_parent()
		while parent != null and parent != root:
			transform = (parent as Node3D).transform * transform
			parent = parent.get_parent()
		for surface in instance.mesh.get_surface_count():
			var arrays := instance.mesh.surface_get_arrays(surface)
			out.append_array(_triangles_from_arrays(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX],
				arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array(), transform))
	return out


## Flattens indexed (or plain) triangles into corner triples. With normals,
## only triangles whose mean normal points up are kept.
static func _triangles_from_arrays(p_vertices: PackedVector3Array, p_indices: Variant, p_normals: PackedVector3Array,
	p_transform: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var indices := PackedInt32Array()
	if p_indices is PackedInt32Array and not (p_indices as PackedInt32Array).is_empty():
		indices = p_indices
	else:
		indices.resize(p_vertices.size())
		for index in p_vertices.size():
			indices[index] = index
	var basis := p_transform.basis.inverse().transposed()
	for start in range(0, indices.size() - 2, 3):
		if not p_normals.is_empty():
			var normal := basis * (p_normals[indices[start]] + p_normals[indices[start + 1]] + p_normals[indices[start + 2]])
			if normal.normalized().y < UPWARD_NORMAL_Y:
				continue
		for corner in 3:
			out.append(p_transform * p_vertices[indices[start + corner]])
	return out


static func _element_triangles(p_description: CourseSceneBaker.SceneDescription, p_key: String) -> PackedVector3Array:
	var element: CourseSceneBaker.CourseGeneratorElement = p_description.elements.get(p_key)
	if element == null or element.lod(0) == null:
		return PackedVector3Array()
	return _triangles_from_arrays(element.lod(0).vertices(), element.lod(0).indices(), PackedVector3Array(), Transform3D())


static func _bounds_xz(p_points: PackedVector3Array) -> Rect2:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for point in p_points:
		low = low.min(Vector2(point.x, point.z))
		high = high.max(Vector2(point.x, point.z))
	return Rect2(low, high - low)


static func _max_horizontal_edge(p_triangles: PackedVector3Array) -> float:
	var longest := 0.0
	for start in range(0, p_triangles.size(), 3):
		for corner in 3:
			var a := p_triangles[start + corner]
			var b := p_triangles[start + (corner + 1) % 3]
			longest = maxf(longest, Vector2(a.x - b.x, a.z - b.z).length())
	return longest


static func _max_y(p_points: PackedVector3Array) -> float:
	var high := -INF
	for point in p_points:
		high = maxf(high, point.y)
	return high


static func _min_value(p_values: PackedFloat64Array) -> float:
	var low := INF
	for value in p_values:
		low = minf(low, value)
	return low


static func _max_value(p_values: PackedFloat64Array) -> float:
	var high := -INF
	for value in p_values:
		high = maxf(high, value)
	return high


static func _triangle_count(p_mesh: ArrayMesh) -> int:
	if p_mesh.get_surface_count() == 0:
		return 0
	return (p_mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


static func _refuse(p_error: String) -> Dictionary:
	return {"ok": false, "error": p_error, "root": null, "summary": {}}
