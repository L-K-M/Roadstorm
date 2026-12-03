extends RefCounted
## Assertion collector and independent geometry for the car-car resolver
## laboratory.
##
## The overlap measure here deliberately does not reuse the resolver's radius
## formula: it projects the four world vertices of each hull onto each of the
## four edge normals and measures interval overlap, in engine `Vector2` math.
## Wall clearance is measured per vertex. Momentum and severity are recomputed
## from the committed outcomes.

var checks := 0
var failures: Array[String] = []


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func check_close(actual: float, expected: float, tolerance: float, message: String) -> void:
	checks += 1
	if not is_finite(actual) or absf(actual - expected) > tolerance:
		failures.append("%s (actual=%s expected=%s tol=%s)" % [message, actual, expected, tolerance])


func check_at_most(actual: float, limit: float, message: String) -> void:
	checks += 1
	if not is_finite(actual) or actual > limit:
		failures.append("%s (actual=%s limit=%s)" % [message, actual, limit])


func check_at_least(actual: float, limit: float, message: String) -> void:
	checks += 1
	if not is_finite(actual) or actual < limit:
		failures.append("%s (actual=%s limit=%s)" % [message, actual, limit])


func check_equal(actual: Variant, expected: Variant, message: String) -> void:
	checks += 1
	if actual != expected:
		failures.append("%s (actual=%s expected=%s)" % [message, actual, expected])


## World XZ vertices of a hull centred at `origin` with `heading_rad`.
static func hull_vertices(origin: Vector3, heading_rad: float, hull: Vector3) -> PackedVector2Array:
	var forward := Vector2(sin(heading_rad), -cos(heading_rad))
	var right := Vector2(cos(heading_rad), sin(heading_rad))
	var centre := Vector2(origin.x, origin.z)
	var half_forward := forward * (hull.z * 0.5)
	var half_right := right * (hull.x * 0.5)
	return PackedVector2Array([
		centre + half_forward + half_right,
		centre + half_forward - half_right,
		centre - half_forward - half_right,
		centre - half_forward + half_right,
	])


## Independent planar penetration depth of two hulls (0 when separated),
## ignoring hulls on separate vertical levels.
static func overlap_depth(
	origin_a: Vector3, heading_a: float, hull_a: Vector3,
	origin_b: Vector3, heading_b: float, hull_b: Vector3
) -> float:
	if absf(origin_a.y - origin_b.y) >= (hull_a.y + hull_b.y) * 0.5:
		return 0.0
	var vertices_a := hull_vertices(origin_a, heading_a, hull_a)
	var vertices_b := hull_vertices(origin_b, heading_b, hull_b)
	var depth := INF
	for polygon in [vertices_a, vertices_b]:
		for edge in range(4):
			var p0: Vector2 = polygon[edge]
			var p1: Vector2 = polygon[(edge + 1) % 4]
			var axis := (p1 - p0).orthogonal().normalized()
			var low_a := INF
			var high_a := -INF
			var low_b := INF
			var high_b := -INF
			for vertex in vertices_a:
				low_a = minf(low_a, vertex.dot(axis))
				high_a = maxf(high_a, vertex.dot(axis))
			for vertex in vertices_b:
				low_b = minf(low_b, vertex.dot(axis))
				high_b = maxf(high_b, vertex.dot(axis))
			var overlap := minf(high_a, high_b) - maxf(low_a, low_b)
			if overlap <= 0.0:
				return 0.0
			depth = minf(depth, overlap)
	return depth


static func finite3(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)
