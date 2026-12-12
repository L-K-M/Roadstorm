class_name TrackBuilder
extends RefCounted
## Turns a RoadPath and a theme into chunked, flat-shaded meshes: road with
## markings, shoulders, barriers, terrain strips, tunnels, bridges and props.
##
## Geometry is generated in rings every RING_STRIDE samples. Each ring holds a
## cross-section from the far left terrain to the far right terrain. Rings are
## grouped into chunks so the renderer can cull what is behind the camera or
## beyond the fog.

const RING_STRIDE := 2
const CHUNK_RINGS := 40
const KERB_CURVATURE := 1.0 / 260.0
const KERB_WIDTH := 1.3
const EDGE_LINE := 0.35
const CENTER_LINE := 0.13
const TUNNEL_HEIGHT := 7.2
const GRID_CELL := 40.0
const END_TAPER := 180.0
const LARGE_PROPS := ["mesa", "villa", "chalet", "barn", "beach_hut", "lifeguard_tower", "hotel",
	"church", "apartment_block", "tower", "lighthouse", "gas_station", "water_tower"]

var path: RoadPath
var theme: Dictionary
var base_level := 0.0
var sea_level := -1000.0
var seed := 1
var rng := RandomNumberGenerator.new()
var chunks: Array[MeshBuilder] = []
var ring_samples := PackedInt32Array()
var ring_count := 0
## Per ring: lateral offsets and heights of the left and right terrain
## profiles, outermost last, measured from the centreline.
var prof_l: Array = []
var prof_r: Array = []
var ext_l := PackedFloat32Array()
var ext_r := PackedFloat32Array()
var tunnel_amt := PackedFloat32Array()
var grid := {}
var landmarks: Array = []
var obstacles: Array = []
var night := false
var _want_start_line := true
var _want_ground := true
var _ground_mb: MeshBuilder
## Positions of obstacle road samples by grid cell.
var _obstacle_grid := {}
## Conservative XZ bounds of short pieces of pavement, indexed by cell.
var _pavement := {}


## Builds and instantiates in one go (main thread).
func build(p_path: RoadPath, p_theme: Dictionary, options: Dictionary = {}) -> Node3D:
	generate(p_path, p_theme, options)
	return instantiate()


## Generates all geometry into MeshBuilders. Touches no scene nodes or
## materials, so it can run on a worker thread.
## Options: seed, landmarks, obstacles (other RoadPaths whose ground must be
## left alone), start_line (bool), base_level (float), ground (bool).
func generate(p_path: RoadPath, p_theme: Dictionary, options: Dictionary = {}) -> void:
	path = p_path
	theme = p_theme
	seed = options.get("seed", 1)
	landmarks = options.get("landmarks", [])
	obstacles = options.get("obstacles", [])
	_want_start_line = options.get("start_line", path.closed)
	_want_ground = options.get("ground", true)
	night = theme.get("night", false)
	rng.seed = seed
	var min_y := INF
	for v in path.pos:
		min_y = minf(min_y, v.y)
	if theme.sea != null:
		sea_level = theme.sea.level
		base_level = sea_level
	else:
		base_level = min_y - 6.0
	if options.has("base_level"):
		base_level = options.base_level

	_make_rings()
	_build_grid()
	_compute_extents()
	_compute_tunnel_amounts()
	_compute_profiles()

	var n_chunks := int(ceil(float(ring_count) / float(CHUNK_RINGS)))
	chunks.clear()
	for c in n_chunks:
		chunks.push_back(MeshBuilder.new())

	var segs := ring_count if path.closed else ring_count - 1
	for r in segs:
		var mb := chunks[r / CHUNK_RINGS]
		_emit_road(mb, r)
		_emit_side(mb, r, -1)
		_emit_side(mb, r, 1)
		if _is_tunnel(r):
			_emit_tunnel(mb, r)
		if _is_bridge(r):
			_emit_bridge(mb, r)
	_emit_tunnel_portals()
	if _want_start_line:
		_emit_start_line()
	_place_scenery()
	_place_chevrons()
	_place_landmarks()
	if _want_ground:
		_ground_mb = _make_ground()


## Creates the scene nodes for generated geometry (main thread).
func instantiate() -> Node3D:
	var root := begin_instantiate()
	while not instantiate_next(root, 64):
		pass
	return root


var _next_chunk := 0


## Starts creating scene nodes; follow with `instantiate_next` until it
## returns true. Uploading a stage in slices keeps a drive free of hitches.
func begin_instantiate() -> Node3D:
	var root := Node3D.new()
	root.name = "Track"
	_next_chunk = 0
	return root


## Adds up to `count` geometry chunks to `root`; returns true when done.
## The ground plane comes last, as a child named "Ground".
func instantiate_next(root: Node3D, count: int) -> bool:
	var mat := WorldLook.world_material()
	var fog_far: float = theme.light.fog_far
	var made := 0
	while _next_chunk < chunks.size() and made < count:
		var c := _next_chunk
		_next_chunk += 1
		if chunks[c].is_empty():
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Chunk%d" % c
		mi.mesh = chunks[c].commit()
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = fog_far + 600.0
		root.add_child(mi)
		made += 1
	if _next_chunk < chunks.size():
		return false
	if _ground_mb != null:
		var g := MeshInstance3D.new()
		g.name = "Ground"
		g.mesh = _ground_mb.commit()
		g.material_override = mat
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(g)
		_ground_mb = null
	if not path.course.is_empty():
		var show := CourseShow.new()
		show.name = "Show"
		show.setup(self)
		root.add_child(show)
	chunks.clear()
	return true


# --- Rings -----------------------------------------------------------------

func _make_rings() -> void:
	ring_samples.clear()
	var i := 0
	while i < path.count:
		ring_samples.push_back(i)
		i += RING_STRIDE
	if not path.closed and ring_samples[ring_samples.size() - 1] != path.count - 1:
		ring_samples.push_back(path.count - 1)
	ring_count = ring_samples.size()


func _ring_next(r: int) -> int:
	return (r + 1) % ring_count if path.closed else mini(r + 1, ring_count - 1)


func _ring_s(r: int) -> float:
	return float(ring_samples[r]) * RoadPath.STEP


func _sample(r: int) -> int:
	return ring_samples[r]


func _is_tunnel(r: int) -> bool:
	return (path.flags[_sample(r)] & RoadPath.Flag.TUNNEL) != 0 and (path.flags[_sample(_ring_next(r))] & RoadPath.Flag.TUNNEL) != 0


func _is_bridge(r: int) -> bool:
	return (path.flags[_sample(r)] & RoadPath.Flag.BRIDGE) != 0 or (path.flags[_sample(_ring_next(r))] & RoadPath.Flag.BRIDGE) != 0


# --- Spatial grid of samples (for keeping terrain and props off other road) --

func _cell(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / GRID_CELL), floori(z / GRID_CELL))


func _build_grid() -> void:
	_pavement.clear()
	_index_pavement(path)
	for road: RoadPath in obstacles:
		_index_pavement(road)
	_obstacle_grid.clear()
	for op: RoadPath in obstacles:
		var j := 0
		while j < op.count:
			var q := op.pos[j]
			var oc := _cell(q.x, q.z)
			if not _obstacle_grid.has(oc):
				_obstacle_grid[oc] = PackedVector3Array()
			var arr2: PackedVector3Array = _obstacle_grid[oc]
			arr2.push_back(q)
			_obstacle_grid[oc] = arr2
			j += 4
	grid.clear()
	var i := 0
	while i < path.count:
		var p := path.pos[i]
		var c := _cell(p.x, p.z)
		if not grid.has(c):
			grid[c] = PackedInt32Array()
		var arr: PackedInt32Array = grid[c]
		arr.push_back(i)
		grid[c] = arr
		i += 4


func _index_pavement(road: RoadPath) -> void:
	var sections := road.count if road.closed else road.count - 1
	var prev := _pavement_edge(road, 0)
	for i in range(0, sections, RING_STRIDE):
		var next := _pavement_edge(road, road.wrap_index(mini(i + RING_STRIDE, sections)))
		var rect := prev.merge(next)
		var first := _cell(rect.position.x, rect.position.y)
		var last := _cell(rect.end.x, rect.end.y)
		for x in range(first.x, last.x + 1):
			for z in range(first.y, last.y + 1):
				var cell := Vector2i(x, z)
				if not _pavement.has(cell):
					_pavement[cell] = []
				_pavement[cell].append(rect)
		prev = next


static func _pavement_edge(road: RoadPath, i: int) -> Rect2:
	var center := Vector2(road.pos[i].x, road.pos[i].z)
	var right := Vector2(road.right_h[i].x, road.right_h[i].z)
	return Rect2(center - right * road.wall_l[i], right * (road.wall_l[i] + road.wall_r[i])).abs()


func _covers_pavement(bounds: Rect2) -> bool:
	var first := _cell(bounds.position.x, bounds.position.y)
	var last := _cell(bounds.end.x, bounds.end.y)
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			for piece: Rect2 in _pavement.get(Vector2i(x, z), []):
				if bounds.intersects(piece, true):
					return true
	return false


## A landmark can span several grid cells, including on the sibling stage.
func clear_site(p: Vector3, s: float, radius: float) -> bool:
	var reach := radius + 14.0
	var first := _cell(p.x - reach, p.z - reach)
	var last := _cell(p.x + reach, p.z + reach)
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			for q: Vector3 in _obstacle_grid.get(Vector2i(x, z), []):
				if Vector2(q.x - p.x, q.z - p.z).length() < reach:
					return false
	return _distance_to_other_road(p, path.sample_index_at(s), 45, reach) > radius + 4.0


func _distance_to_obstacle(p: Vector3) -> float:
	var best := INF
	var c := _cell(p.x, p.z)
	for cx in range(c.x - 1, c.x + 2):
		for cz in range(c.y - 1, c.y + 2):
			var key := Vector2i(cx, cz)
			if not _obstacle_grid.has(key):
				continue
			for q: Vector3 in _obstacle_grid[key]:
				best = minf(best, Vector2(q.x - p.x, q.z - p.z).length())
	return best


## Distance (horizontal) from `p` to the nearest road sample that is more
## than `exclude` samples away (along the road) from sample `near_i`.
func _distance_to_other_road(p: Vector3, near_i: int, exclude: int, radius: float) -> float:
	var best := INF
	var c0 := _cell(p.x - radius, p.z - radius)
	var c1 := _cell(p.x + radius, p.z + radius)
	for cx in range(c0.x, c1.x + 1):
		for cz in range(c0.y, c1.y + 1):
			var key := Vector2i(cx, cz)
			if not grid.has(key):
				continue
			for j in grid[key]:
				var di := absi(j - near_i)
				if path.closed:
					di = mini(di, path.count - di)
				if di <= exclude:
					continue
				var q := path.pos[j]
				var d := Vector2(q.x - p.x, q.z - p.z).length() - path.half_width[j]
				best = minf(best, d)
	return best


func _compute_extents() -> void:
	_build_owner_raster()
	ext_l.resize(ring_count)
	ext_r.resize(ring_count)
	var far_l: float = _profile_far(theme.left)
	var far_r: float = _profile_far(theme.right)
	for r in ring_count:
		var i := _sample(r)
		var el := path.wall_l[i] + far_l
		var er := path.wall_r[i] + far_r
		# Inside of a long bend: stop before the strips fold over.
		var k := _wide_curvature(i)
		if k > 1e-5:
			er = minf(er, 0.9 / k)
		elif k < -1e-5:
			el = minf(el, 0.9 / -k)
		# Stop where another part of the circuit owns the ground.
		el = minf(el, _owner_limit(i, -1, el))
		er = minf(er, _owner_limit(i, 1, er))
		ext_l[r] = maxf(el, path.wall_l[i] + 1.0)
		ext_r[r] = maxf(er, path.wall_r[i] + 1.0)
	ext_l = _min_then_smooth(ext_l, 3, 3)
	ext_r = _min_then_smooth(ext_r, 3, 3)


# --- Ownership raster ---------------------------------------------------------
# Every ground cell belongs to the road sample nearest to it (approximately,
# by multi-source flood fill). Terrain strips and props stay inside the cells
# their own stretch of road owns, so neighbouring parts of a circuit never
# build terrain over each other.

const OWNER_CELL := 10.0
var _own_origin := Vector2.ZERO
var _own_w := 0
var _own_h := 0
var _owner := PackedInt32Array()


func _build_owner_raster() -> void:
	var margin := maxf(_profile_far(theme.left), _profile_far(theme.right)) + 60.0
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for v in path.pos:
		mn = Vector2(minf(mn.x, v.x), minf(mn.y, v.z))
		mx = Vector2(maxf(mx.x, v.x), maxf(mx.y, v.z))
	_own_origin = mn - Vector2(margin, margin)
	_own_w = int(ceil((mx.x - mn.x + 2.0 * margin) / OWNER_CELL)) + 1
	_own_h = int(ceil((mx.y - mn.y + 2.0 * margin) / OWNER_CELL)) + 1
	_owner.resize(_own_w * _own_h)
	_owner.fill(-1)
	var queue := PackedInt32Array()
	queue.resize(_own_w * _own_h)
	var tail := 0
	for i in range(0, path.count, 2):
		var c := _own_index(path.pos[i].x, path.pos[i].z)
		if c >= 0 and _owner[c] == -1:
			_owner[c] = i
			queue[tail] = c
			tail += 1
	# Other roads claim their ground too (marked with negative owners).
	for k in obstacles.size():
		var op: RoadPath = obstacles[k]
		for i in range(0, op.count, 2):
			var c := _own_index(op.pos[i].x, op.pos[i].z)
			if c >= 0 and _owner[c] == -1:
				_owner[c] = -2 - k
				queue[tail] = c
				tail += 1
	var head := 0
	while head < tail:
		var c := queue[head]
		head += 1
		var o := _owner[c]
		var cx := c % _own_w
		var cy := c / _own_w
		if cx > 0 and _owner[c - 1] == -1:
			_owner[c - 1] = o
			queue[tail] = c - 1
			tail += 1
		if cx < _own_w - 1 and _owner[c + 1] == -1:
			_owner[c + 1] = o
			queue[tail] = c + 1
			tail += 1
		if cy > 0 and _owner[c - _own_w] == -1:
			_owner[c - _own_w] = o
			queue[tail] = c - _own_w
			tail += 1
		if cy < _own_h - 1 and _owner[c + _own_w] == -1:
			_owner[c + _own_w] = o
			queue[tail] = c + _own_w
			tail += 1


func _own_index(x: float, z: float) -> int:
	var cx := int(floor((x - _own_origin.x) / OWNER_CELL))
	var cy := int(floor((z - _own_origin.y) / OWNER_CELL))
	if cx < 0 or cy < 0 or cx >= _own_w or cy >= _own_h:
		return -1
	return cy * _own_w + cx


## Owner sample of the ground at (x, z), or -1 outside the raster.
func owner_at(x: float, z: float) -> int:
	var c := _own_index(x, z)
	return -1 if c < 0 else _owner[c]


func _index_gap(a: int, b: int) -> int:
	var d := absi(a - b)
	if path.closed:
		d = mini(d, path.count - d)
	return d


func _owner_limit(i: int, side: int, max_d: float) -> float:
	var p := path.pos[i]
	var dir := path.right_h[i] * float(side)
	var wall := path.wall_l[i] if side < 0 else path.wall_r[i]
	var d := wall + 4.0
	while d < max_d:
		var q := p + dir * d
		var o := owner_at(q.x, q.z)
		if o <= -2 or (o >= 0 and _index_gap(o, i) > 45):
			return maxf(d - OWNER_CELL, wall + 1.0)
		d += OWNER_CELL * 0.8
	return max_d


func _wide_curvature(i: int) -> float:
	var acc := 0.0
	var n := 0
	for k in range(-30, 31, 3):
		acc += path.curv[path.wrap_index(i + k)]
		n += 1
	return acc / float(n)


func _min_then_smooth(src: PackedFloat32Array, radius: int, passes: int) -> PackedFloat32Array:
	var n := src.size()
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var m := src[i]
		for k in range(-radius * 2, radius * 2 + 1):
			m = minf(m, src[_ring_wrap(i + k)])
		out[i] = m
	for _p in passes:
		var nxt := PackedFloat32Array()
		nxt.resize(n)
		for i in n:
			var acc := 0.0
			for k in range(-radius, radius + 1):
				acc += out[_ring_wrap(i + k)]
			nxt[i] = minf(acc / float(2 * radius + 1), src[i])
		out = nxt
	return out


func _ring_wrap(r: int) -> int:
	if path.closed:
		return posmod(r, ring_count)
	return clampi(r, 0, ring_count - 1)


func _compute_tunnel_amounts() -> void:
	tunnel_amt.resize(ring_count)
	var raw := PackedFloat32Array()
	raw.resize(ring_count)
	for r in ring_count:
		raw[r] = 1.0 if (path.flags[_sample(r)] & RoadPath.Flag.TUNNEL) != 0 else 0.0
	# Widen with a max filter, then soften, so hills rise before the portal.
	for r in ring_count:
		var m := 0.0
		for k in range(-10, 11):
			var w := 1.0 - absf(float(k)) / 11.0
			m = maxf(m, raw[_ring_wrap(r + k)] * w)
		tunnel_amt[r] = m


static func _profile_far(profile: Array) -> float:
	if profile.is_empty():
		return 0.0
	return float(profile[profile.size() - 1][0])


func _noise(key: float, s: float, scale: float) -> float:
	var x := s / scale
	var i := floorf(x)
	var t := x - i
	t = t * t * (3.0 - 2.0 * t)
	var a := _hash(key, i)
	var b := _hash(key, i + 1.0)
	return lerpf(a, b, t) * 2.0 - 1.0


func _hash(key: float, i: float) -> float:
	var h := sin(i * 127.1 + key * 311.7 + float(seed) * 74.7) * 43758.5453
	return h - floorf(h)


## Per ring, the terrain cross-section on each side: Array of [lat_abs, y, colour_key].
func _compute_profiles() -> void:
	prof_l.resize(ring_count)
	prof_r.resize(ring_count)
	for r in ring_count:
		prof_l[r] = _profile_for(r, -1)
		prof_r[r] = _profile_for(r, 1)


func _profile_for(r: int, side: int) -> Array:
	var i := _sample(r)
	var s := _ring_s(r)
	var profile: Array = theme.left if side < 0 else theme.right
	var wall := path.wall_l[i] if side < 0 else path.wall_r[i]
	var ext := ext_l[r] if side < 0 else ext_r[r]
	var avail := ext - wall
	var far := _profile_far(profile)
	var f := 1.0
	if far > 0.0 and avail < far:
		f = clampf(avail / far, 0.02, 1.0)
	var edge_y := path.point_at(s, float(side) * wall).y
	var site := float(CircuitScenery.SITES.get(path.course, 0.0))
	var opening := 0.0
	if signf(site) == side:
		# Lower the foreground bank along the sightline to a monument.
		var approach := path.delta_s(s, absf(site))
		opening = smoothstep(-96, -34, approach) * (1.0 - smoothstep(125, 210, approach))
	var ta := tunnel_amt[r]
	# Open roads (Coast Run stages) flatten out toward both ends, so a stage
	# and the branches after its fork meet level instead of at a cut face.
	var taper := 1.0
	if not path.closed:
		taper = smoothstep(0.0, END_TAPER, s) * smoothstep(0.0, END_TAPER, path.length - s)
	var out: Array = []
	for k in profile.size():
		var pt: Array = profile[k]
		var d: float = pt[0]
		if k >= 2:
			d *= f
		# Never past the ground this road owns: the minimum squeeze above
		# would otherwise reach 2% of a 900 m profile (18 m) over a road
		# beside it.
		d = minf(d, maxf(avail, 0.0))
		var rel: float = pt[1]
		if k >= 2:
			# A squeezed profile (inside of a bend, next to other road) keeps
			# its slope instead of turning into a thin, tall fin.
			rel *= f
		var absh: float = pt[2]
		rel *= taper
		var blend: float = pt[3] * f * taper
		var amp: float = pt[5] * taper
		var y := lerpf(edge_y + rel, base_level + absh, blend)
		if amp > 0.0:
			y += _noise(float(k * 13 + (7 if side > 0 else 0)), s, 46.0 + float(k) * 22.0) * amp
		var key: String = pt[4]
		if theme.has("circuit") and k >= 2:
			# The same noise amplitude on a compressed hillside would put
			# a full ridge between the kerb and the first row of trees.
			y = lerpf(edge_y, y, smoothstep(0.0, 42.0, d) * (0.48 + 0.52 * f))
		if opening > 0 and k > 0:
			y = lerpf(y, edge_y + minf(d * 0.024, 2.0), opening * (1.0 - smoothstep(85, 150, d)))
		if ta > 0.0:
			# Hills over and around tunnels.
			var hill: float = edge_y + lerpf(TUNNEL_HEIGHT + 2.6, 26.0, clampf(d / 60.0, 0.0, 1.0)) if k <= 3 else y
			y = lerpf(y, maxf(y, hill), ta)
			if k <= 3 and ta > 0.5:
				key = "rock" if theme.colors.has("rock") else key
		out.push_back([float(side) * (wall + d), y, key])
	return out


# --- Road surface ----------------------------------------------------------

func _road_breaks(i: int) -> Array:
	var hw := path.half_width[i]
	var wl := path.wall_l[i]
	var wr := path.wall_r[i]
	var lane := hw * 0.5
	return [
		-wl, -hw - KERB_WIDTH, -hw, -hw + EDGE_LINE,
		-lane - CENTER_LINE, -lane + CENTER_LINE, -CENTER_LINE, CENTER_LINE,
		lane - CENTER_LINE, lane + CENTER_LINE, hw - EDGE_LINE, hw, hw + KERB_WIDTH, wr,
	]


func _emit_road(mb: MeshBuilder, r: int) -> void:
	var r2 := _ring_next(r)
	var i0 := _sample(r)
	var i1 := _sample(r2)
	var s0 := _ring_s(r)
	var s1 := s0 + float(i1 - i0 if i1 > i0 else path.count - i0 + i1) * RoadPath.STEP
	var b0 := _road_breaks(i0)
	var b1 := _road_breaks(i1)
	var rc: Dictionary = theme.road
	var cc: Dictionary = theme.colors
	var band := (r / 2) % 2 == 0
	var dash := (r / 3) % 2 == 0
	var k := path.curv[i0]
	var kerb_l := k < -KERB_CURVATURE or (k > KERB_CURVATURE * 1.6)
	var kerb_r := k > KERB_CURVATURE or (k < -KERB_CURVATURE * 1.6)
	var kerb_col: Color = rc.kerb_a if r % 2 == 0 else rc.kerb_b
	var shoulder: Color = cc.shoulder if band else cc.shoulder_alt
	var asphalt: Color = rc.asphalt if band else rc.asphalt_alt
	var lanes := path.half_width[i0] >= 7.5
	var bridge := _is_bridge(r)
	if bridge:
		shoulder = theme.bridge.deck
	var cols := [
		shoulder,
		kerb_col if kerb_l else shoulder,
		rc.line,
		asphalt,
		(rc.line if dash else asphalt) if lanes else asphalt,
		asphalt,
		rc.line if dash else asphalt,
		asphalt,
		(rc.line if dash else asphalt) if lanes else asphalt,
		asphalt,
		rc.line,
		kerb_col if kerb_r else shoulder,
		shoulder,
	]
	var flags := path.flags[i0]
	if flags & RoadPath.Flag.DIRT:
		for b in range(3, 10):
			cols[b] = Color("d39151") if band else Color("c58549")
			if b in [4, 8]:
				cols[b] = Color("98623f")
	elif flags & RoadPath.Flag.FORD:
		var liquid: Color = theme.get("cascade", Color("37b3cd"))
		for b in cols.size():
			cols[b] = liquid if band else liquid.darkened(0.08)
			if b in [2, 10] or (r + b * 7) % 11 == 0:
				cols[b] = liquid.lightened(0.56)
	elif flags & RoadPath.Flag.CUT:
		var edge := 0 if path.cut_side < 0 else 12
		cols[edge] = Color("f2b759") if band else Color("df9c44")
		cols[1 if edge == 0 else 11] = Color("84422e")
	elif flags & RoadPath.Flag.TUNNEL:
		for b in cols.size():
			cols[b] = Color(cols[b]).darkened(0.48).lerp(_tube_color(r), 0.09)
	if s0 == path.jump_s:
		_emit_jump_pad(mb, s0)
	for b in cols.size():
		var la: float = b0[b]
		var lb: float = b0[b + 1]
		var la1: float = b1[b]
		var lb1: float = b1[b + 1]
		var p00 := path.point_at(s0, la)
		var p01 := path.point_at(s0, lb)
		var p10 := path.point_at(s1, la1)
		var p11 := path.point_at(s1, lb1)
		# Seen from above, travelling toward -z: left-near, left-far, right-far, right-near.
		if flags & (RoadPath.Flag.TUNNEL | RoadPath.Flag.FORD | RoadPath.Flag.DIRT):
			mb.quad_raw(p00, p10, p11, p01, cols[b])
		else:
			mb.surface_quad(p00, p10, p11, p01, cols[b],
				Vector2(la / path.half_width[i0], s0 + 1.0), Vector2(la1 / path.half_width[i1], s1 + 1.0),
				Vector2(lb1 / path.half_width[i1], s1 + 1.0), Vector2(lb / path.half_width[i0], s0 + 1.0))


# A spring pad flush with the deck. Its arrows point to the takeoff line.
func _emit_jump_pad(mb: MeshBuilder, s: float) -> void:
	var x := path.jump_lat
	var w := RoadPath.PAD_HALF_WIDTH
	var light := MeshBuilder.emissive(Color("ffda29"))
	for j in 4:
		var a := s - (4 - j) * 4.0
		mb.quad_raw(path.point_at(a, x-w, 0.055), path.point_at(a+4, x-w, 0.055),
			path.point_at(a+4, x+w, 0.055), path.point_at(a, x+w, 0.055), Color("212340"))
		for side: int in [-1, 1]:
			var edge := x + w * side
			mb.quad_raw(path.point_at(a, edge, 0.09), path.point_at(a+1.8, x, 0.09),
				path.point_at(a+3.4, x, 0.09), path.point_at(a+1.6, edge, 0.09), light)
			mb.quad_raw(path.point_at(a, edge, 0.1), path.point_at(a+4, edge, 0.1),
				path.point_at(a+4, edge + side * 0.27, 0.1), path.point_at(a, edge + side * 0.27, 0.1),
				MeshBuilder.emissive(Color("ff4432")))


static func _tube_color(r: int) -> Color:
	return [Color("15eaff"), Color("ff378d"), Color("ffab26")][(r / 14) % 3]


# --- Terrain and barriers ------------------------------------------------------

func _emit_side(mb: MeshBuilder, r: int, side: int) -> void:
	var r2 := _ring_next(r)
	var i0 := _sample(r)
	var s0 := _ring_s(r)
	var i1 := _sample(r2)
	var s1 := s0 + float(i1 - i0 if i1 > i0 else path.count - i0 + i1) * RoadPath.STEP
	var bridge := _is_bridge(r)
	if not bridge:
		var pa: Array = prof_l[r] if side < 0 else prof_r[r]
		var pb: Array = prof_l[r2] if side < 0 else prof_r[r2]
		var band := (r / 2) % 2 == 0
		for k in range(pa.size() - 1):
			var key: String = pa[k][2]
			var col: Color = theme.colors.get(key, theme.colors.grass)
			if k == 0:
				var alt_key := key + "_alt"
				if theme.colors.has(alt_key) and not band:
					col = theme.colors[alt_key]
			col = _tint(col, r, k + side * 17)
			var a0 := _terrain_point(s0, pa[k])
			var a1 := _terrain_point(s0, pa[k + 1])
			var c0 := _terrain_point(s1, pb[k])
			var c1 := _terrain_point(s1, pb[k + 1])
			if side < 0:
				mb.surface_quad(a1, c1, c0, a0, col, Vector2.UP, Vector2.UP, Vector2.UP, Vector2.UP)
			else:
				mb.surface_quad(a0, c0, c1, a1, col, Vector2.UP, Vector2.UP, Vector2.UP, Vector2.UP)
	if not _is_tunnel(r):
		_emit_barrier(mb, r, side, s0, s1, bridge)


func _terrain_point(s: float, pt: Array) -> Vector3:
	var lat: float = pt[0]
	var p := path.point_at(s, lat)
	p.y = pt[1]
	return p


func _tint(c: Color, r: int, k: int) -> Color:
	var h := _hash(float(k) * 3.7, float(r))
	return c.lightened((h - 0.5) * 0.06) if h > 0.5 else c.darkened((0.5 - h) * 0.06)


func _emit_barrier(mb: MeshBuilder, r: int, side: int, s0: float, s1: float, bridge: bool) -> void:
	var i0 := _sample(r)
	var w: Dictionary = theme.wall
	var kind: String = w.type
	if bridge:
		kind = "bridge"
	var lat0 := float(side) * path.wall_l[i0] if side < 0 else path.wall_r[i0]
	var i1 := _sample(_ring_next(r))
	var lat1 := float(side) * path.wall_l[i1] if side < 0 else path.wall_r[i1]
	var p0 := path.point_at(s0, lat0)
	var p1 := path.point_at(s1, lat1)
	var out := path.right_h[i0] * float(side)
	var out1 := path.right_h[i1] * float(side)
	match kind:
		"concrete":
			var h := 1.05
			var t := 0.55
			var col: Color = w.a if (r / 2) % 2 == 0 else w.b
			var top := Vector3(0.0, h, 0.0)
			mb.quad_raw(p0, p0 + top, p1 + top, p1, col)
			mb.quad_raw(p0 + top, p0 + top + out * t, p1 + top + out1 * t, p1 + top, Color(w.a).darkened(0.1))
			mb.quad_raw(p0 + out * t, p1 + out1 * t, p1 + top + out1 * t, p0 + top + out * t, Color(w.a).darkened(0.25))
		"rail", "bridge":
			var post: Color = w.post if kind == "rail" else theme.bridge.rail
			var rail_a: Color = w.a if kind == "rail" else theme.bridge.rail
			var y0 := Vector3(0.0, 0.42, 0.0)
			var y1 := Vector3(0.0, 0.82, 0.0)
			if kind == "bridge":
				y1 = Vector3(0.0, 1.1, 0.0)
			mb.quad_raw(p0 + y0, p0 + y1, p1 + y1, p1 + y0, rail_a)
			mb.quad_raw(p0 + y1, p0 + y1 + out * 0.12, p1 + y1 + out1 * 0.12, p1 + y1, rail_a.darkened(0.1))
			mb.xform = Transform3D(Basis.IDENTITY, p0 + out * 0.15)
			mb.box(Vector3(0.0, 0.45, 0.0), Vector3(0.14, 0.9 if kind == "rail" else 1.15, 0.14), post)
			mb.xform = Transform3D.IDENTITY
		_:
			pass


# --- Tunnels and bridges ------------------------------------------------------

func _emit_tunnel(mb: MeshBuilder, r: int) -> void:
	var r2 := _ring_next(r)
	var i0 := _sample(r)
	var i1 := _sample(r2)
	var s0 := _ring_s(r)
	var s1 := s0 + float(i1 - i0 if i1 > i0 else path.count - i0 + i1) * RoadPath.STEP
	var tc: Dictionary = theme.tunnel
	var wl0 := path.wall_l[i0]
	var wr0 := path.wall_r[i0]
	var wl1 := path.wall_l[i1]
	var wr1 := path.wall_r[i1]
	var h := TUNNEL_HEIGHT
	var cham := 2.2
	var pts0 := [
		path.point_at(s0, -wl0), path.point_at(s0, -wl0, h - cham), path.point_at(s0, -wl0 + cham, h),
		path.point_at(s0, wr0 - cham, h), path.point_at(s0, wr0, h - cham), path.point_at(s0, wr0),
	]
	var pts1 := [
		path.point_at(s1, -wl1), path.point_at(s1, -wl1, h - cham), path.point_at(s1, -wl1 + cham, h),
		path.point_at(s1, wr1 - cham, h), path.point_at(s1, wr1, h - cham), path.point_at(s1, wr1),
	]
	var stripe := (r / 2) % 2 == 0
	var cols := [tc.wall if stripe else tc.wall_alt, tc.ceiling, tc.ceiling, tc.ceiling, tc.wall if stripe else tc.wall_alt]
	for k in 5:
		mb.quad_raw(pts0[k], pts1[k], pts1[k + 1], pts0[k + 1], cols[k])
	# Continuous side strips and luminous ribs chase around the bore.
	var glow := MeshBuilder.emissive(_tube_color(r))
	for side: int in [-1, 1]:
		var x0 := (-wl0 if side < 0 else wr0) - side * 0.12
		var x1 := (-wl1 if side < 0 else wr1) - side * 0.12
		mb.quad_raw(path.point_at(s0, x0, 1.2), path.point_at(s1, x1, 1.2),
			path.point_at(s1, x1, 1.52), path.point_at(s0, x0, 1.52), glow)
	if r % 4 == 0:
		for k in 5:
			var a: Vector3 = pts0[k].lerp(path.pos[i0], 0.02)
			var b: Vector3 = pts0[k + 1].lerp(path.pos[i0], 0.02)
			var offset := path.fwd[i0] * 0.65
			mb.quad_raw(a, b, b + offset, a + offset, glow)
	# Lamps along both upper chamfers.
	if r % 3 == 0:
		var lamp := MeshBuilder.emissive(tc.lamp)
		for side in [-1.0, 1.0]:
			var lat: float = side * ((wl0 if side < 0.0 else wr0) - 1.2)
			var c := path.point_at(s0, lat, h - 1.0)
			mb.xform = Transform3D(Basis.IDENTITY, c)
			mb.box(Vector3.ZERO, Vector3(0.5, 0.25, 1.6), lamp)
			mb.xform = Transform3D.IDENTITY
	# Roof cap so the tunnel reads as part of the hill from outside.
	var rock: Color = theme.colors.get("rock", theme.colors.hill)
	var lift := 2.6
	mb.quad_raw(path.point_at(s0, -wl0, h + lift), path.point_at(s1, -wl1, h + lift), path.point_at(s1, wr1, h + lift), path.point_at(s0, wr0, h + lift), _tint(rock, r, 5))


func _emit_tunnel_portals() -> void:
	var segs := ring_count if path.closed else ring_count - 1
	for r in segs:
		var t0 := (path.flags[_sample(r)] & RoadPath.Flag.TUNNEL) != 0
		var t1 := (path.flags[_sample(_ring_next(r))] & RoadPath.Flag.TUNNEL) != 0
		if t0 == t1:
			continue
		var at_r := _ring_next(r) if t1 else r
		var i := _sample(at_r)
		var s := _ring_s(at_r)
		var mb := chunks[at_r / CHUNK_RINGS]
		var frame := path.flat_frame_at(s)
		var wl := path.wall_l[i]
		var wr := path.wall_r[i]
		var col: Color = theme.tunnel.portal
		var depth := 1.6
		mb.xform = frame
		var hcap := TUNNEL_HEIGHT + 3.2
		mb.box(Vector3(-wl - 2.0, hcap * 0.5 - 1.0, 0.0), Vector3(4.0, hcap + 2.0, depth), col)
		mb.box(Vector3(wr + 2.0, hcap * 0.5 - 1.0, 0.0), Vector3(4.0, hcap + 2.0, depth), col)
		mb.box(Vector3((wr - wl) * 0.5, TUNNEL_HEIGHT + 1.6, 0.0), Vector3(wl + wr + 8.0, 3.2, depth), col.darkened(0.08))
		mb.box(Vector3((wr - wl) * 0.5, TUNNEL_HEIGHT + 0.35, 0.0), Vector3(wl + wr, 0.7, depth + 0.1), Color("f2c230"))
		mb.xform = Transform3D.IDENTITY


func _emit_bridge(mb: MeshBuilder, r: int) -> void:
	var r2 := _ring_next(r)
	var i0 := _sample(r)
	var i1 := _sample(r2)
	var s0 := _ring_s(r)
	var s1 := s0 + float(i1 - i0 if i1 > i0 else path.count - i0 + i1) * RoadPath.STEP
	var bc: Dictionary = theme.bridge
	var depth := 1.8
	var down := Vector3(0.0, -depth, 0.0)
	var l0 := path.point_at(s0, -path.wall_l[i0])
	var l1 := path.point_at(s1, -path.wall_l[i1])
	var r0 := path.point_at(s0, path.wall_r[i0])
	var r1 := path.point_at(s1, path.wall_r[i1])
	mb.quad_raw(l0, l0 + down, l1 + down, l1, bc.deck.darkened(0.1))
	mb.quad_raw(r1, r1 + down, r0 + down, r0, bc.deck.darkened(0.1))
	mb.quad_raw(l0 + down, r0 + down, r1 + down, l1 + down, bc.deck.darkened(0.35))
	if r % 7 == 0:
		var c := path.point_at(s0, 0.0)
		var bottom := sea_level if theme.sea != null else base_level
		var h := c.y - depth - bottom + 2.0
		if h > 1.0:
			var frame := path.flat_frame_at(s0)
			mb.xform = frame
			var span := path.wall_l[i0] + path.wall_r[i0]
			mb.box(Vector3((path.wall_r[i0] - path.wall_l[i0]) * 0.5, -depth - h * 0.5, 0.0), Vector3(span * 0.7, h, 2.6), bc.pillar)
			mb.xform = Transform3D.IDENTITY
	# Distinct silhouettes at a distance. The spillway occupies the cliff
	# side of the deck, cable stays fan out over the open water crossings.
	var dam := path.course in ["Red Rock", "Red Canyon", "Alpine Ring", "Alpine Pass", "Summit Snow", "Desert Moon"]
	if dam:
		var foot := Vector3.DOWN * 64.0
		var apron := path.right_h[i0] * 18.0
		var apron_end := path.right_h[i1] * 18.0
		mb.quad_raw(r0 + down, r0 + foot + apron, r1 + foot + apron_end, r1 + down, Color("99959b"))
		if r % 5 in [1, 2]:
			var lip := path.right_h[i0] * 1.6
			var lip_end := path.right_h[i1] * 1.6
			mb.quad_raw(r0 + down + lip, r0 + foot + apron + lip * 4,
				r1 + foot + apron_end + lip_end * 4, r1 + down + lip_end, Color("60cce1"))
		if r % 5 == 0:
			mb.xform = path.flat_frame_at(s0, path.wall_r[i0] + 1.3)
			mb.box(Vector3(0,-6,0), Vector3(2.4, 21, 3.8), Color("b3adb2"))
			mb.box(Vector3(0,4.7,0), Vector3(2.65,0.42,4), Color("e25632"))
			mb.box(Vector3(-1.24,3.1,0), Vector3(0.1,1.4,2.5), MeshBuilder.emissive(Color("ffda71")))
			mb.xform = Transform3D.IDENTITY
	if r % 24 == 12:
		_bridge_tower(mb, s0, dam)


func _bridge_tower(mb: MeshBuilder, s: float, dam: bool) -> void:
	var span := path.wall_r[path.sample_index_at(s)] + 1.6
	var h := 14.0 if dam else 34.0
	var paint := Color("9897a5") if dam else Color("e4462b")
	if theme.has("circuit"):
		paint = theme.bridge.rail
	var light := MeshBuilder.emissive(Color("ffce36") if dam else Color("fff5d9"))
	mb.xform = path.flat_frame_at(s)
	mb.box(Vector3(0, h - 3, 0), Vector3(span * 2, 2.4, 2), paint)
	mb.box(Vector3(0, h - 3, 1.1), Vector3(span * 2, 0.4, 0.3), light)
	for side: int in [-1, 1]:
		var x := side * span
		mb.box(Vector3(x, h * 0.5 - 2, 0), Vector3(2.3, h + 4, 3.6), paint)
		mb.box(Vector3(x, h + 0.3, 0), Vector3(2, 0.6, 2), light)
		if dam:
			continue
		for d: int in [-1, 1]:
			for j in range(1, 6):
				var top := mb.xform * Vector3(x, h - 2 * j, d * 1.72)
				var to := path.point_at(s + d * 8.0 * j, x, 0.25)
				var w := path.right_h[path.sample_index_at(s)] * 0.14
				mb.quad_raw(top - w, top + w, to + w, to - w, light)
	mb.xform = Transform3D.IDENTITY


# --- Start line ------------------------------------------------------------

func _emit_start_line() -> void:
	var mb := chunks[0]
	var hw := path.half_width[0]
	var cols := int(hw * 2.0 / 1.0)
	var cw := hw * 2.0 / float(cols)
	for row in 3:
		var s0 := float(row) * 0.9 + 1.0
		var s1 := s0 + 0.9
		for c in cols:
			var la := -hw + float(c) * cw
			var lb := la + cw
			var col := Color("f4f4f4") if (c + row) % 2 == 0 else Color("161616")
			mb.quad_raw(path.point_at(s0, la, 0.05), path.point_at(s1, la, 0.05), path.point_at(s1, lb, 0.05), path.point_at(s0, lb, 0.05), col)


# --- Scenery -----------------------------------------------------------------

func terrain_height(r: int, lat: float) -> float:
	var prof: Array = prof_l[r] if lat < 0.0 else prof_r[r]
	var a := absf(lat)
	for k in range(prof.size() - 1):
		var la := absf(float(prof[k][0]))
		var lb := absf(float(prof[k + 1][0]))
		if a >= la and a <= lb:
			var t := (a - la) / maxf(lb - la, 0.001)
			return lerpf(prof[k][1], prof[k + 1][1], t)
	return prof[prof.size() - 1][1]


func _place_scenery() -> void:
	var props: Array = theme.props
	var prng := RandomNumberGenerator.new()
	for rule_i in props.size():
		var rule: Dictionary = props[rule_i]
		prng.seed = seed * 1000 + rule_i * 77
		var spacing: float = rule.spacing
		var sides: Array = [-1, 1] if int(rule.side) == 0 else [int(rule.side)]
		var s := path.length * float(rule.get("start", 0.0)) + prng.randf() * spacing
		var limit := path.length * float(rule.get("end", 1.0)) - 1.0
		while s < limit:
			for side in sides:
				if prng.randf() > float(rule.chance):
					continue
				_try_place(rule, s + prng.randf_range(-0.3, 0.3) * spacing, side, prng)
			s += spacing


func _try_place(rule: Dictionary, s: float, side: int, prng: RandomNumberGenerator) -> void:
	s = path.wrap_s(s)
	var i := path.sample_index_at(s)
	if CircuitScenery.SITES.has(path.course):
		var site := float(CircuitScenery.SITES[path.course])
		var distance := path.delta_s(absf(site), s)
		if side == signf(site) and distance > -146.0 and distance < 62.0:
			return
		# Leave a gap between the trees and towers for low crossings.
		for cue: Array in CircuitEvents.PROGRAM[path.course]:
			if absf(absf(cue[1]) - s) < 28.0:
				return
	if path.course == "Neon City" and absf(s - CourseShow.TOWER_S) < 44.0:
		return
	if side > 0 and absf(s - path.ford_s) < 36.0:
		return
	if side < 0 and path.course in CourseShow.TRAINS and s > path.jump_s - 126.0 and s < path.jump_s + 240.0:
		return
	if (path.flags[i] & (RoadPath.Flag.NO_SCENERY | RoadPath.Flag.TUNNEL | RoadPath.Flag.BRIDGE)) != 0:
		return
	if s < 40.0 or (path.closed and s > path.length - 40.0):
		return
	var r := clampi(i / RING_STRIDE, 0, ring_count - 1)
	var wall := path.wall_l[i] if side < 0 else path.wall_r[i]
	var lat_range: Array = rule.lat
	var lat := wall + prng.randf_range(float(lat_range[0]), float(lat_range[1]))
	var ext := ext_l[r] if side < 0 else ext_r[r]
	var island: bool = rule.kind == "cirrus_a"
	var floating: bool = rule.kind == "sailboat" or island
	if not floating and lat > ext - 3.0:
		return
	var p := path.point_at(s, float(side) * lat)
	var sc := prng.randf_range(float(rule.scale[0]), float(rule.scale[1]))
	var y := terrain_height(r, float(side) * lat) if lat <= ext else base_level
	if not floating and lat <= ext:
		# Seat the prop at the lowest ground under its footprint, so the
		# downhill side of a slope never shows a gap under it.
		var reach := 2.5 * sc
		var y_in := terrain_height(r, float(side) * maxf(lat - reach, wall))
		var y_out := terrain_height(r, float(side) * minf(lat + reach, ext))
		y = minf(y, minf(y_in, y_out))
	if island:
		y = path.pos[i].y + prng.randf_range(-4.0, 38.0)
	elif floating:
		if theme.sea == null or y > sea_level - 1.0:
			return
		y = sea_level
	elif theme.sea != null and y < sea_level + 0.3:
		return
	p.y = y - 0.15
	var o := owner_at(p.x, p.z)
	if o <= -2 or (o >= 0 and _index_gap(o, i) > 45):
		return
	if _distance_to_obstacle(p) < 12.0:
		return
	if _distance_to_other_road(p, i, 40, 60.0) < 7.0:
		return
	var rh := path.right_h[i]
	var fw := Vector3(rh.z, 0.0, -rh.x)
	var to_road := -rh * float(side)
	var z_axis := to_road
	var kind: String = rule.kind
	if kind == "billboard" or kind == "neon" or _destination_prop(kind):
		z_axis = (to_road + -fw * 0.9).normalized()
	elif kind in ["fence", "streetlight"]:
		z_axis = to_road
	else:
		var a := prng.randf() * TAU
		z_axis = Vector3(cos(a), 0.0, sin(a))
	var basis := Basis(Vector3.UP.cross(z_axis).normalized(), Vector3.UP, z_axis).scaled(Vector3(sc, sc, sc))
	if kind == "fence":
		# Rails run along the road.
		basis = Basis(Vector3.UP.cross(fw).normalized(), Vector3.UP, fw)
	var mb := chunks[r / CHUNK_RINGS]
	_place_prop(mb, kind, prng, Transform3D(basis, p))


func _destination_prop(kind: String) -> bool:
	return theme.has("circuit") and kind.begins_with(theme.circuit + "_")


func _place_prop(chunk: MeshBuilder, kind: String, prng: RandomNumberGenerator, xf: Transform3D) -> void:
	if kind not in LARGE_PROPS and not _destination_prop(kind):
		chunk.xform = xf
		_emit_prop(chunk, kind, prng)
		chunk.xform = Transform3D.IDENTITY
		return
	# Build once so clearance includes the actual seeded dimensions, roof
	# overhangs, rotation and scale. Rejected draws still consume their RNG.
	var building := MeshBuilder.new()
	building.xform = xf
	_emit_prop(building, kind, prng)
	var box := AABB(building.verts[0], Vector3.ZERO)
	for v in building.verts:
		box = box.expand(v)
	var footprint := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
	if not _covers_pavement(footprint) and not CourseShow.blocks_flight(path, box):
		chunk.append(building)


func _emit_prop(mb: MeshBuilder, kind: String, prng: RandomNumberGenerator) -> void:
	if _destination_prop(kind):
		CircuitScenery.populate(mb, theme.circuit, kind, prng)
		return
	match kind:
		"palm":
			Props.palm(mb, prng)
		"pine":
			Props.pine(mb, prng)
		"tree":
			Props.tree(mb, prng)
		"autumn_tree":
			Props.autumn_tree(mb, prng)
		"bush":
			Props.bush(mb, prng)
		"rock":
			Props.rock(mb, prng, theme.colors.get("rock", Color("9a8a78")))
		"cactus":
			Props.cactus(mb, prng)
		"mesa":
			Props.mesa(mb, prng)
		"villa":
			Props.villa(mb, prng)
		"umbrella":
			Props.umbrella(mb, prng)
		"billboard":
			Props.billboard(mb, prng)
		"sailboat":
			Props.sailboat(mb, prng)
		"chalet":
			Props.chalet(mb, prng)
		"barn":
			Props.barn(mb, prng)
		"tower":
			Props.tower(mb, prng, night)
		"streetlight":
			Props.streetlight(mb, prng, night)
		"neon":
			Props.neon(mb, prng)
		"windmill":
			Props.windmill(mb, prng)
		"fence":
			Props.fence(mb, prng)
		"lighthouse":
			Props.lighthouse(mb, prng)
		"beach_hut":
			PropsExtra.beach_hut(mb, prng)
		"lifeguard_tower":
			PropsExtra.lifeguard_tower(mb, prng)
		"hotel":
			PropsExtra.hotel(mb, prng)
		"rock_arch":
			PropsExtra.rock_arch(mb, prng)
		"water_tower":
			PropsExtra.water_tower(mb, prng)
		"gas_station":
			PropsExtra.gas_station(mb, prng)
		"windpump":
			PropsExtra.windpump(mb, prng)
		"snow_pine":
			PropsExtra.snow_pine(mb, prng)
		"church":
			PropsExtra.church(mb, prng)
		"cable_pylon":
			PropsExtra.cable_pylon(mb, prng)
		"radio_tower":
			PropsExtra.radio_tower(mb, prng)
		"overhead_sign":
			PropsExtra.overhead_sign(mb, prng)
		"apartment_block":
			PropsExtra.apartment_block(mb, prng)
		"hay_bales":
			PropsExtra.hay_bales(mb, prng)
		"cow":
			PropsExtra.cow(mb, prng)
		"hot_air_balloon":
			PropsExtra.hot_air_balloon(mb, prng)
		"ferris_wheel":
			PropsExtra.ferris_wheel(mb, prng)
		"palm_cluster":
			PropsExtra.palm_cluster(mb, prng)
		_:
			push_warning("TrackBuilder: unknown prop %s" % kind)


func _place_chevrons() -> void:
	var s := 60.0
	var limit := path.length - 30.0
	while s < limit:
		var i := path.sample_index_at(s)
		var k := path.curv[i]
		if absf(k) > 1.0 / 140.0 and (path.flags[i] & (RoadPath.Flag.TUNNEL | RoadPath.Flag.BRIDGE)) == 0:
			var dir := 1.0 if k > 0.0 else -1.0
			# Outside of the bend.
			var side := -dir
			var wall := path.wall_l[i] if side < 0.0 else path.wall_r[i]
			var p := path.point_at(s, side * (wall + 1.2))
			var rh := path.right_h[i]
			var fw := Vector3(rh.z, 0.0, -rh.x)
			var z_axis := (-fw + rh * side * 0.35).normalized()
			var basis := Basis(Vector3.UP.cross(z_axis).normalized(), Vector3.UP, z_axis).scaled(Vector3(1.4, 1.4, 1.4))
			var r := clampi(i / RING_STRIDE, 0, ring_count - 1)
			var mb := chunks[r / CHUNK_RINGS]
			mb.xform = Transform3D(basis, p)
			Props.chevron_sign(mb, dir)
			mb.xform = Transform3D.IDENTITY
			s += 18.0
		else:
			s += 6.0


func _place_landmarks() -> void:
	var lrng := RandomNumberGenerator.new()
	lrng.seed = seed * 31 + 5
	if CircuitScenery.SITES.has(path.course):
		var site := absf(CircuitScenery.SITES[path.course])
		var piece := chunks[path.sample_index_at(site) / RING_STRIDE / CHUNK_RINGS]
		var id := path.course.to_lower().replace(" ", "_")
		piece.xform = CircuitScenery.monument(self)
		CircuitScenery.populate(piece, id, id + "_monument", lrng)
		piece.xform = Transform3D.IDENTITY
	for lm: Dictionary in landmarks:
		var s: float = path.wrap_s(float(lm.get("at", 0.0)))
		var i := path.sample_index_at(s)
		var r := clampi(i / RING_STRIDE, 0, ring_count - 1)
		var mb := chunks[r / CHUNK_RINGS]
		var kind: String = lm.kind
		var frame := path.flat_frame_at(s)
		match kind:
			"gantry":
				var wl := path.wall_l[i]
				var wr := path.wall_r[i]
				frame.origin = path.point_at(s, (wr - wl) * 0.5)
				# Face oncoming cars (local +z = backward along the road).
				mb.xform = frame
				Props.gantry(mb, wl + wr, String(lm.get("label", "ROADSTORM")))
			"overhead_sign":
				if (path.flags[i] & RoadPath.Flag.TUNNEL) != 0:
					continue
				var wl3 := path.wall_l[i]
				var wr3 := path.wall_r[i]
				frame.origin = path.point_at(s, (wr3 - wl3) * 0.5)
				# The sign spans 22 m; stretch it to the barriers.
				mb.xform = frame * Transform3D(Basis.from_scale(Vector3((wl3 + wr3) / 22.0, 1.0, 1.0)), Vector3.ZERO)
				PropsExtra.overhead_sign(mb, lrng)
			"fork_sign":
				var wl2 := path.wall_l[i]
				var wr2 := path.wall_r[i]
				frame.origin = path.point_at(s, (wr2 - wl2) * 0.5)
				mb.xform = frame
				Props.fork_sign(mb, wl2 + wr2 - 2.0, String(lm.get("left", "")), String(lm.get("right", "")))
			"fork_nose":
				_emit_fork_nose(mb)
			"grandstand":
				var side := float(lm.get("side", 1))
				var wall := path.wall_l[i] if side < 0.0 else path.wall_r[i]
				var p := path.point_at(s, side * (wall + 6.0))
				var to_road := -path.right_h[i] * side
				var basis := Basis(Vector3.UP.cross(to_road).normalized(), Vector3.UP, to_road)
				mb.xform = Transform3D(basis, p)
				Props.grandstand(mb, lrng, float(lm.get("length", 60.0)))
			_:
				var side := float(lm.get("side", 1))
				var wall := path.wall_l[i] if side < 0.0 else path.wall_r[i]
				var lat := wall + float(lm.get("lat", 20.0))
				var p := path.point_at(s, side * lat)
				p.y = terrain_height(r, side * lat)
				var to_road := -path.right_h[i] * side
				var sc := float(lm.get("scale", 1.0))
				var basis := Basis(Vector3.UP.cross(to_road).normalized(), Vector3.UP, to_road).scaled(Vector3(sc, sc, sc))
				_place_prop(mb, kind, lrng, Transform3D(basis, p))
		mb.xform = Transform3D.IDENTITY


## The divider up the middle of a fork flare (StageGenerator.NOSE_LENGTH up
## to the end of the stage): a concrete wedge from a blunt, striped front to
## the two inner barriers of the fork roads. CoastRun gives it its collision.
func _emit_fork_nose(mb: MeshBuilder) -> void:
	const H := 1.05
	const SECTIONS := 10
	const STRIPES := 4
	var hazard: Array[Color] = [Color("f8d020"), Color("1a1a1a")]
	var w: Dictionary = theme.wall
	var face: Color = w.a if w.type == "concrete" else Color("b4b0a6")
	var top := Vector3(0.0, H, 0.0)
	var tip_s := path.length - StageGenerator.NOSE_LENGTH
	var half := StageGenerator.NOSE_TIP_HALF
	for j in STRIPES:
		var a := path.point_at(tip_s, lerpf(-half, half, float(j) / float(STRIPES)))
		var b := path.point_at(tip_s, lerpf(-half, half, float(j + 1) / float(STRIPES)))
		mb.quad_raw(a, b, b + top, a + top, hazard[j % 2])
	for k in SECTIONS:
		var into0 := StageGenerator.NOSE_LENGTH * float(k) / float(SECTIONS)
		var into1 := StageGenerator.NOSE_LENGTH * float(k + 1) / float(SECTIONS)
		var w0 := StageGenerator.nose_half_width(into0)
		var w1 := StageGenerator.nose_half_width(into1)
		var l0 := path.point_at(tip_s + into0, -w0)
		var l1 := path.point_at(tip_s + into1, -w1)
		var r0 := path.point_at(tip_s + into0, w0)
		var r1 := path.point_at(tip_s + into1, w1)
		# Yellow and black bands on the first section warn of the point.
		var col := face
		if k == 0:
			for j in STRIPES:
				var a := float(j) / float(STRIPES)
				var b := float(j + 1) / float(STRIPES)
				var band := hazard[j % 2]
				var la := l0.lerp(l1, a)
				var lb := l0.lerp(l1, b)
				var ra := r0.lerp(r1, a)
				var rb := r0.lerp(r1, b)
				mb.quad_raw(la, la + top, lb + top, lb, band)
				mb.quad_raw(ra, rb, rb + top, ra + top, band)
		else:
			col = face if k % 2 == 0 else face.darkened(0.08)
			mb.quad_raw(l0, l0 + top, l1 + top, l1, col)
			mb.quad_raw(r0, r1, r1 + top, r0 + top, col)
		mb.quad_raw(l0 + top, r0 + top, r1 + top, l1 + top, face.darkened(0.1))


# --- Ground and sea ---------------------------------------------------------

func _make_ground() -> MeshBuilder:
	var mb := MeshBuilder.new()
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for v in path.pos:
		mn = Vector2(minf(mn.x, v.x), minf(mn.y, v.z))
		mx = Vector2(maxf(mx.x, v.x), maxf(mx.y, v.z))
	var c := (mn + mx) * 0.5
	var half := maxf(mx.x - mn.x, mx.y - mn.y) * 0.5 + 3500.0
	var cells := 24
	var y := base_level - 0.4
	var col: Color = theme.colors.far
	var sea_col: Color = Color.BLACK
	if theme.sea != null:
		y = sea_level
		col = theme.sea.color
		sea_col = theme.sea.alt
	for gx in cells:
		for gz in cells:
			var x0 := c.x - half + 2.0 * half * float(gx) / float(cells)
			var x1 := c.x - half + 2.0 * half * float(gx + 1) / float(cells)
			var z0 := c.y - half + 2.0 * half * float(gz) / float(cells)
			var z1 := c.y - half + 2.0 * half * float(gz + 1) / float(cells)
			var cc := col
			if theme.sea != null and (gx + gz) % 2 == 1:
				cc = sea_col
			mb.quad_raw(Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1), cc)
	return mb
