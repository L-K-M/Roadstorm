extends RefCounted
## Static-world probes for the car-car resolver laboratory.
##
## Each class implements the backend seam `CarContactWorldProbe`, so the
## same resolver runs against an analytic barrier world (the shape a kinematic
## route-local backend would supply) and against real pinned-Jolt static
## bodies queried through `PhysicsDirectSpaceState3D.cast_motion()` (the shape
## a Jolt backend would supply). Neither probe registers a car body; car-car
## response belongs to the resolver.


## Probe contract shared by both implementations: only motion that approaches
## a surface can be blocked. Parallel or separating motion is clear even from a
## touching pose, so a car pressed against a barrier can still slide along it.
## Approach below this many metres per cast counts as parallel.
const APPROACH_EPSILON_M := 1e-7


## Infinite vertical barrier planes. A wall is `{normal (x, z), offset}` and
## the free side is `p . normal >= offset`. The cast is exact for an oriented
## box translating against a plane.
class AnalyticWallProbe extends CarContactWorldProbe:
	var walls: Array[PackedFloat64Array] = []
	var calls := 0

	func add_wall(normal_x: float, normal_z: float, offset: float) -> void:
		walls.append(PackedFloat64Array([normal_x, normal_z, offset]))

	func cast_hull(
		_participant_id: String,
		hull_size_m: Vector3,
		from: Transform3D,
		motion_m: Vector3
	) -> CarContactWorldProbe.WorldHit:
		calls += 1
		var hit := CarContactWorldProbe.WorldHit.new()
		var right := from.basis.x
		var forward := -from.basis.z
		var half_width := hull_size_m.x * 0.5
		var half_length := hull_size_m.z * 0.5
		for wall in walls:
			var nx := wall[0]
			var nz := wall[1]
			var radius := (
				half_width * absf(right.x * nx + right.z * nz)
				+ half_length * absf(forward.x * nx + forward.z * nz)
			)
			var clearance := from.origin.x * nx + from.origin.z * nz - wall[2] - radius
			var toward := motion_m.x * nx + motion_m.z * nz
			if toward >= -APPROACH_EPSILON_M:
				continue
			var fraction := 0.0 if clearance <= 0.0 else clearance / -toward
			if fraction < hit.fraction:
				hit.fraction = maxf(fraction, 0.0)
				hit.normal_world = Vector3(nx, 0.0, nz)
		return hit

	## Smallest signed hull-vertex clearance against every wall (independent
	## vertex method used by the checks, not by the cast).
	func min_clearance(origin: Vector3, heading_rad: float, hull_size_m: Vector3) -> float:
		var smallest := INF
		var basis := MotorBodyAdapter.basis_from_heading(heading_rad)
		for wall in walls:
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var vertex: Vector3 = origin + basis.x * (hull_size_m.x * 0.5 * sx) \
						+ basis.z * (hull_size_m.z * 0.5 * sz)
					smallest = minf(smallest, vertex.x * wall[0] + vertex.z * wall[1] - wall[2])
		return smallest


## Real Jolt static slabs, queried with the hull shape. The wall slabs live in
## their own `Node3D`; the caller frees it after the case.
class JoltWallProbe extends CarContactWorldProbe:
	const WALL_LAYER := 1
	## Margin for the rest-info normal query at the unsafe pose.
	const NORMAL_QUERY_MARGIN_M := 0.01
	var root: Node3D = null
	var calls := 0
	var normal_misses := 0
	var parallel_clears := 0
	var starting_overlaps := 0
	var _shapes := {}

	static func build(parent: Node, slabs: Array[AABB]) -> JoltWallProbe:
		var probe := JoltWallProbe.new()
		probe.root = Node3D.new()
		probe.root.name = "ResolverLabJoltWalls"
		parent.add_child(probe.root)
		for index in range(slabs.size()):
			var slab := slabs[index]
			var body := StaticBody3D.new()
			body.name = "Wall%d" % index
			body.collision_layer = WALL_LAYER
			body.collision_mask = 0
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = slab.size
			shape.shape = box
			body.add_child(shape)
			body.position = slab.get_center()
			probe.root.add_child(body)
		return probe

	func cast_hull(
		_participant_id: String,
		hull_size_m: Vector3,
		from: Transform3D,
		motion_m: Vector3
	) -> CarContactWorldProbe.WorldHit:
		calls += 1
		var hit := CarContactWorldProbe.WorldHit.new()
		if motion_m == Vector3.ZERO:
			return hit
		var space := root.get_world_3d().direct_space_state
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = _shape(hull_size_m)
		query.transform = from
		query.motion = motion_m
		query.margin = 0.0
		query.collision_mask = WALL_LAYER
		query.collide_with_bodies = true
		query.collide_with_areas = false
		# A hull that already penetrates a slab may not move further into it,
		# matching the analytic probe's `clearance <= 0` rule; a shape cast
		# alone does not guarantee that for a starting overlap.
		var start_query := PhysicsShapeQueryParameters3D.new()
		start_query.shape = query.shape
		start_query.transform = from
		start_query.margin = 0.0
		start_query.collision_mask = WALL_LAYER
		start_query.collide_with_bodies = true
		start_query.collide_with_areas = false
		var start_info := space.get_rest_info(start_query)
		if start_info.has("normal"):
			var start_normal: Vector3 = start_info["normal"]
			if motion_m.dot(start_normal) < -APPROACH_EPSILON_M:
				starting_overlaps += 1
				hit.normal_world = start_normal
				return hit_with_fraction(hit, 0.0)
		var fractions := space.cast_motion(query)
		if fractions.size() < 2 or float(fractions[0]) >= 1.0:
			return hit
		var touch := PhysicsShapeQueryParameters3D.new()
		touch.shape = query.shape
		touch.transform = Transform3D(
			from.basis, from.origin + motion_m * float(fractions[1])
		)
		touch.margin = NORMAL_QUERY_MARGIN_M
		touch.collision_mask = WALL_LAYER
		touch.collide_with_bodies = true
		touch.collide_with_areas = false
		var info := space.get_rest_info(touch)
		if not info.has("normal"):
			normal_misses += 1
			return hit_with_fraction(hit, float(fractions[0]))
		var normal: Vector3 = info["normal"]
		if motion_m.dot(normal) >= -APPROACH_EPSILON_M:
			# Touching but sliding or separating: not blocked (probe contract).
			parallel_clears += 1
			return hit
		hit.normal_world = normal
		return hit_with_fraction(hit, float(fractions[0]))

	static func hit_with_fraction(hit: CarContactWorldProbe.WorldHit, fraction: float) -> CarContactWorldProbe.WorldHit:
		hit.fraction = clampf(fraction, 0.0, 1.0)
		return hit

	## Whether the real hull, shrunk by `tolerance_m` on every side, overlaps
	## a wall slab at this pose.
	func overlaps(origin: Vector3, heading_rad: float, hull_size_m: Vector3, tolerance_m: float) -> bool:
		var shape := BoxShape3D.new()
		shape.size = hull_size_m - Vector3.ONE * (2.0 * tolerance_m)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape
		query.transform = Transform3D(MotorBodyAdapter.basis_from_heading(heading_rad), origin)
		query.margin = 0.0
		query.collision_mask = WALL_LAYER
		query.collide_with_bodies = true
		query.collide_with_areas = false
		return not root.get_world_3d().direct_space_state.intersect_shape(query, 4).is_empty()

	func _shape(hull_size_m: Vector3) -> BoxShape3D:
		var key := var_to_str(hull_size_m)
		if not _shapes.has(key):
			var box := BoxShape3D.new()
			box.size = hull_size_m
			_shapes[key] = box
		return _shapes[key]


## Deliberately faulty backend: every answer is nonfinite. The resolver must
## treat it as fully blocked and count the faults.
class FaultProbe extends CarContactWorldProbe:
	func cast_hull(
		_participant_id: String,
		_hull_size_m: Vector3,
		_from: Transform3D,
		_motion_m: Vector3
	) -> CarContactWorldProbe.WorldHit:
		var hit := CarContactWorldProbe.WorldHit.new()
		hit.fraction = NAN
		return hit
