extends Node
## Drives through Coast Run forks (uploading stages a few chunks per tick, as
## the game does) and checks that nothing from the stage behind or the road
## not taken lies over the chosen road: no terrain, barrier or road surface
## above its lanes for the first stretch after the fork.

const ROUTES := ["LR", "RL"]
const LANES := [-6.0, -2.0, 2.0, 6.0]
const CHECK_TO := 300.0
const CHECK_STEP := 15.0
const TOLERANCE := 0.15


func run(_args: PackedStringArray) -> int:
	var failures := _metro_buildings()
	for route: String in ROUTES:
		failures += await _drive(route)
	print("fork_ground: %s" % ("PASS" if failures == 0 else "%d failures" % failures))
	return failures


## Capture only vertices the normal placement path actually appended.
class BuildingProbe extends TrackBuilder:
	var footprints: Array[PackedVector2Array] = []

	func _try_place(rule: Dictionary, s: float, side: int, prng: RandomNumberGenerator) -> void:
		var i := path.sample_index_at(path.wrap_s(s))
		var chunk := chunks[clampi(i / RING_STRIDE, 0, ring_count - 1) / CHUNK_RINGS]
		var first := chunk.verts.size()
		super._try_place(rule, s, side, prng)
		if rule.kind != "tower" or first == chunk.verts.size():
			return
		var corners := PackedVector2Array()
		for n in range(first, chunk.verts.size()):
			var v := chunk.verts[n]
			corners.append(Vector2(v.x, v.z))
		footprints.append(Geometry2D.convex_hull(corners))


## Reproduce the first right fork, where several rotated towers reached
## across lanes despite their origins being well outside the barrier.
func _metro_buildings() -> int:
	var start := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.0, 10.0, 0.0))
	var parent := StageGenerator.make_path(StageGenerator.make(0, 0, 0, start), start)
	var roads: Array[RoadPath] = []
	for side in [-1, 1]:
		var xf := StageGenerator.branch_start(parent.end_transform(), side)
		var def := StageGenerator.make(1, 0 if side < 0 else 1, side, xf)
		roads.append(StageGenerator.make_path(def, xf))
	var probe := BuildingProbe.new()
	probe.generate(roads[1], StageGenerator.stage_theme(1, 1),
		{"seed": 7038, "obstacles": [parent, roads[0]], "base_level": 0.0})
	if probe.footprints.is_empty():
		print("FAIL Metro Dusk: no skyline left")
		return 1
	for footprint in probe.footprints:
		var bounds := Rect2(footprint[0], Vector2.ZERO)
		for p in footprint:
			bounds = bounds.expand(p)
		for road: RoadPath in [parent, roads[0], roads[1]]:
			for i in range(0, road.count, 2):
				var center := Vector2(road.pos[i].x, road.pos[i].z)
				var reach := road.half_width[i]
				if not bounds.grow(reach).has_point(center):
					continue
				var side := Vector2(road.right_h[i].x, road.right_h[i].z) * reach
				for point: Vector2 in [center, center - side, center + side]:
					if Geometry2D.is_point_in_polygon(point, footprint):
						print("FAIL Metro Dusk: tower overlaps pavement at %.0f m" % (i * RoadPath.STEP))
						return 1
	print("Metro Dusk: %d towers clear of all three roads" % probe.footprints.size())
	return 0


func _drive(route: String) -> int:
	Game.session = {"mode": "coast", "car": "tempest", "livery": 0, "manual": false, "difficulty": 1}
	var run := CoastRun.new()
	run.autopilot = true
	run.autopilot_route = route
	run.set_physics_process(false)
	run.set_process(false)
	add_child(run)
	var failures := 0
	var level := 0
	for i in 60 * 60 * 3:
		run.step_simulation()
		run._poll_branches()
		if run.stage.level != level:
			level = run.stage.level
			failures += _check(run)
			if level >= route.length():
				break
	if level < route.length():
		print("FAIL %s: reached level %d of %d in the time allowed" % [route, level, route.length()])
		failures += 1
	run.queue_free()
	return failures


func _check(run: CoastRun) -> int:
	var others: Array = []
	for st: CoastRun.Stage in [run.passed, run.previous]:
		if st != null and st.root != null:
			for m in st.root.find_children("*", "MeshInstance3D", true, false):
				others.push_back([st.def.name, m])
	var failures := 0
	var s := 10.0
	while s <= CHECK_TO:
		for lat: float in LANES:
			var p := run.path.point_at(s, lat)
			for o: Array in others:
				var top := _surface_above(o[1], p)
				if top > p.y + TOLERANCE:
					print("FAIL %s: %s lies %.2f m over the road at s %.0f lat %.0f" % [
						run.stage.def.name, o[0], top - p.y, s, lat])
					failures += 1
		s += CHECK_STEP
	if failures == 0:
		print("%s: clear of %s" % [run.stage.def.name, ", ".join(others.map(func(o: Array) -> String: return o[0]).reduce(
			func(acc: Array, n: String) -> Array: return acc if n in acc else acc + [n], []))])
	return mini(failures, 1)


## Highest surface of `m` straight above or below `p`, or -INF.
static func _surface_above(m: MeshInstance3D, p: Vector3) -> float:
	if m.mesh == null or not m.is_visible_in_tree():
		return -INF
	var box := m.global_transform * m.mesh.get_aabb()
	if p.x < box.position.x or p.x > box.end.x or p.z < box.position.z or p.z > box.end.z:
		return -INF
	var q := m.global_transform.affine_inverse() * p
	var best := -INF
	for si in m.mesh.get_surface_count():
		var arr := m.mesh.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var n := idx.size() if idx.size() > 0 else v.size()
		for t in range(0, n, 3):
			var a := v[idx[t]] if idx.size() > 0 else v[t]
			var b := v[idx[t + 1]] if idx.size() > 0 else v[t + 1]
			var c := v[idx[t + 2]] if idx.size() > 0 else v[t + 2]
			var h := _tri_height(a, b, c, q.x, q.z)
			if not is_nan(h):
				best = maxf(best, (m.global_transform * Vector3(q.x, h, q.z)).y)
	return best


static func _tri_height(a: Vector3, b: Vector3, c: Vector3, x: float, z: float) -> float:
	var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
	if absf(d) < 1e-9:
		return NAN
	var w1 := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
	var w2 := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
	var w3 := 1.0 - w1 - w2
	if w1 < 0.0 or w2 < 0.0 or w3 < 0.0:
		return NAN
	return w1 * a.y + w2 * b.y + w3 * c.y
